// EngineController.swift — the Engine Contracts flow: EventTap → serial queue → WindowResolver
// → ClickEvaluator.decide → WindowRaiser / LogStore. Owns config live-reload.
// Threading model (plan.md R1–R3, Option B): the tap callback runs on the main
// run loop and captures main-thread-only AppKit facts (AppKitSnapshot); all
// AX/CG work and evaluation run on tapQueue. tapQueue is the single owner of
// `evaluator` — config reloads hop through it, so the hot click path needs no
// synchronization (queue-ownership, not a lock).

#if os(macOS)
import Foundation
import AppKit
import ClickThroughCore

public final class EngineController {
    /// Sendable: the value crosses the main-thread delivery hop in `state.didSet`
    /// (strict concurrency, AC-STRICT-CONCURRENCY).
    public enum State: Sendable { case stopped, running, needsPermission }

    public private(set) var state: State = .stopped {
        didSet {
            // AUD-STATE-OFFMAIN: deliver on main — consumers (menu/settings UI)
            // mutate @State, which is main-thread-only. The callback is @Sendable
            // and State is Sendable, so the hop is race-free under strict
            // concurrency (CI typecheck gate, 2026-12-18).
            let callback = onStateChange
            let newState = state
            DispatchQueue.main.async { callback?(newState) }
        }
    }
    /// @Sendable so the main-thread delivery hop above is strict-concurrency
    /// clean; UI subscribers capture main-thread-only wrappers (SwiftUI @State
    /// is Sendable), so this does not constrain any legitimate subscriber.
    public var onStateChange: (@Sendable (State) -> Void)?

    /// tapQueue-owned evaluator container (AUD-RACE-EVALUATOR, plan.md R2):
    /// click handling and config reloads touch this only on tapQueue, so no
    /// synchronization is needed on the hot click path (queue-ownership, not a
    /// lock). `@unchecked` because mutation is serialized by tapQueue ownership,
    /// not by an internal lock — the box itself adds no thread safety.
    private final class EvaluatorBox: @unchecked Sendable {
        var evaluator: ClickEvaluator
        init(_ evaluator: ClickEvaluator) { self.evaluator = evaluator }
    }

    private let configStore: ConfigStore
    private let logStore: LogStore
    private let resolver = WindowResolver()
    private let raiser = WindowRaiser()
    /// Single owner of `evaluator` (AUD-RACE-EVALUATOR, plan.md R2): click
    /// handling and config reloads both run here, so no synchronization is
    /// needed on the hot click path (queue-ownership, not a lock).
    private let tapQueue = DispatchQueue(label: "clickthrough.tap", qos: .userInitiated)
    private let evaluatorBox: EvaluatorBox
    private var tap: EventTap?

    public init(configStore: ConfigStore, logStore: LogStore) {
        self.configStore = configStore
        self.logStore = logStore
        self.evaluatorBox = EvaluatorBox(ClickEvaluator(config: configStore.load()))
        configStore.onChange = { [weak self] config in
            guard let self else { return }
            // AUD-RACE-EVALUATOR: ConfigStore invokes onChange on its own queue
            // (inside queue.sync), so the hop to tapQueue is mandatory — this
            // is the only writer of `evaluator.config` outside init. The
            // assignment's didSet rebuilds the cached ExclusionList (R9).
            // The tapQueue hop captures only Sendable values (box/queue/store),
            // never `self` — strict concurrency (CI typecheck gate, 2026-12-18).
            let box = self.evaluatorBox
            let queue = self.tapQueue
            let log = self.logStore
            queue.async { box.evaluator.config = config }
            log.log(.info, "config reloaded")
        }
    }

    deinit { stop() }

    /// Call on the main thread: EventTap attaches its run-loop source to the
    /// main run loop (AUD-TAP-TEARDOWN); EventTap.start asserts this.
    public func start() throws {
        guard state != .running else { return }
        guard PermissionManager.isAccessibilityTrusted else {
            state = .needsPermission
            throw EventTap.TapError.permissionMissing
        }
        let tap = EventTap(handler: { [weak self] obs, snapshot in self?.handle(obs, snapshot) },
                           queue: tapQueue,
                           budgetLogger: { [logStore] msg in logStore.log(.warn, msg) })
        try tap.start()
        self.tap = tap
        state = .running
        logStore.log(.info, "tap started (listen-only)")
    }

    public func stop() {
        // AUD-TAP-TEARDOWN: EventTap.stop() disables + detaches on the run loop
        // the source was added to (main) — no queue.sync here, so this is safe
        // from any thread (including deinit) and actually stops delivery.
        tap?.stop()
        tap = nil
        state = .stopped
        logStore.log(.info, "tap stopped")
    }

    // Runs on tapQueue — the single owner of evaluatorBox.evaluator
    // (AUD-RACE-EVALUATOR).
    private func handle(_ obs: ClickObservation, _ snapshot: AppKitSnapshot) {
        guard evaluatorBox.evaluator.config.masterEnabled else { return }
        let facts = resolver.resolve(obs, snapshot)
        let decision = evaluatorBox.evaluator.decide(obs, facts)
        let detail = describe(facts, snapshot)
        switch decision {
        case .raiseWindow(let pid, let windowID):
            raiser.raise(pid: pid, windowID: windowID)
            logStore.log(.info, "RAISE \(detail)")
        case .skip(let reason):
            logStore.log(.debug, "SKIP \(reason) — \(detail)")
        }
    }

    /// One-line target description for logs (FR-LOG-DECISION-FORMAT): app name +
    /// bundle ID, window ID, and state flags. Name/bundle ID come from the
    /// main-thread-captured snapshot — no NSWorkspace call in the log path
    /// (plan.md R1 refinement).
    private func describe(_ facts: TargetFacts, _ snapshot: AppKitSnapshot) -> String {
        var parts: [String] = []
        let name = facts.targetOwnerBundleID.flatMap { bundleID in
            snapshot.apps.first { $0.bundleID == bundleID }?.name
        }
        if let name {
            parts.append("\"\(name)\" (\(facts.targetOwnerBundleID ?? "?"))")
        } else if let bid = facts.targetOwnerBundleID {
            parts.append(bid)
        }
        if let w = facts.targetWindow {
            parts.append("window \(w.windowID) (pid \(w.ownerPID))")
        }
        var flags: [String] = []
        if facts.frontmostIsFullscreen { flags.append("fullscreen") }
        if facts.targetIsDialog { flags.append("dialog") }
        if let front = facts.frontmostWindowID, facts.targetWindow?.windowID == front {
            flags.append("frontmost")
        }
        if WindowLayerPolicy.isCovered(facts) { flags.append("covered") }
        if !flags.isEmpty { parts.append("[\(flags.joined(separator: ","))]") }
        return parts.isEmpty ? "no-target" : parts.joined(separator: " ")
    }
}
#endif