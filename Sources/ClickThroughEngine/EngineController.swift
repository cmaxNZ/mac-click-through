// EngineController.swift — the Engine Contracts flow: EventTap → serial queue → WindowResolver
// → ClickEvaluator.decide → WindowRaiser / LogStore. Owns config live-reload.

#if os(macOS)
import Foundation
import AppKit
import ClickThroughCore

public final class EngineController {
    public enum State { case stopped, running, needsPermission }

    public private(set) var state: State = .stopped {
        didSet { onStateChange?(state) }
    }
    public var onStateChange: ((State) -> Void)?

    private let configStore: ConfigStore
    private let logStore: LogStore
    private let resolver = WindowResolver()
    private let raiser = WindowRaiser()
    private var evaluator: ClickEvaluator
    private var tap: EventTap?

    public init(configStore: ConfigStore, logStore: LogStore) {
        self.configStore = configStore
        self.logStore = logStore
        self.evaluator = ClickEvaluator(config: configStore.load())
        configStore.onChange = { [weak self] config in
            guard let self else { return }
            self.evaluator.config = config
            self.logStore.log(.info, "config reloaded")
        }
    }

    deinit { stop() }

    public func start() throws {
        guard state != .running else { return }
        guard PermissionManager.isAccessibilityTrusted else {
            state = .needsPermission
            throw EventTap.TapError.permissionMissing
        }
        let tap = EventTap(handler: { [weak self] obs in self?.handle(obs) },
                           budgetLogger: { [logStore] msg in logStore.log(.warn, msg) })
        try tap.start()
        self.tap = tap
        state = .running
        logStore.log(.info, "tap started (listen-only)")
    }

    public func stop() {
        tap?.stop()
        tap = nil
        state = .stopped
        logStore.log(.info, "tap stopped")
    }

    // Runs on the tap's serial background queue (Engine Contracts).
    private func handle(_ obs: ClickObservation) {
        guard evaluator.config.masterEnabled else { return }
        let facts = resolver.resolve(obs)
        let decision = evaluator.decide(obs, facts)
        let detail = describe(facts)
        switch decision {
        case .raiseWindow(let pid, let windowID):
            raiser.raise(pid: pid, windowID: windowID)
            logStore.log(.info, "RAISE \(detail)")
        case .skip(let reason):
            logStore.log(.debug, "SKIP \(reason) — \(detail)")
        }
    }

    /// One-line target description for logs: app name + bundle ID, window ID,
    /// and state flags. App name is resolved best-effort (nil without NSWorkspace access).
    private func describe(_ facts: TargetFacts) -> String {
        var parts: [String] = []
        let name = facts.targetOwnerBundleID.flatMap { bundleID in
            NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }?.localizedName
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