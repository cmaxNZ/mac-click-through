// EventTap.swift — listen-only mouse-down tap (spec-code.md, Engine Contracts).
// FR-ALL-BUTTONS: tap always listens to left/right/other mouse-down; button
// filtering is a policy-chain concern (toggling the setting never recreates the tap).
// FR-PASS-THROUGH+NFR-LOW-LATENCY: never swallows events; callback body only
// captures the main-thread AppKit snapshot (AUD-THREAD-APPKIT) + buffers + dispatches.
// Budget: WARN above 1 ms (AC-TAP-CALLBACK-BUDGET).
// Watchdog: event-driven re-enable on .tapDisabledByTimeout/.tapDisabledByUserInput
// (mirrors upstream's 5s watchdog, but reactive instead of polled).

#if os(macOS)
import CoreGraphics
import Foundation
import ClickThroughCore

public final class EventTap {
    public enum TapError: Error { case permissionMissing, creationFailed }

    /// Sound @unchecked Sendable: `fn` is set once at init and only ever invoked
    /// from the serial queue. Boxes the handler so queue.async's @Sendable
    /// capture check passes without making the caller's closure @Sendable.
    private final class HandlerBox: @unchecked Sendable {
        let fn: (ClickObservation, AppKitSnapshot) -> Void
        init(_ fn: @escaping (ClickObservation, AppKitSnapshot) -> Void) { self.fn = fn }
    }

    private let handlerBox: HandlerBox
    private let queue: DispatchQueue
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let budgetLogger: (String) -> Void

    /// `queue` is injected by EngineController so click handling and config
    /// reloads share one serial owner of the ClickEvaluator (AUD-RACE-EVALUATOR,
    /// plan.md R2). `budgetLogger` receives WARN lines when the callback exceeds
    /// 1 ms (AC-TAP-CALLBACK-BUDGET).
    public init(handler: @escaping (ClickObservation, AppKitSnapshot) -> Void,
                queue: DispatchQueue,
                budgetLogger: @escaping (String) -> Void = { _ in }) {
        handlerBox = HandlerBox(handler)
        self.queue = queue
        self.budgetLogger = budgetLogger
    }

    /// Teardown safety (AUD-TAP-TEARDOWN): `stop()` no longer performs
    /// `queue.sync`, so deinit cannot deadlock when released on the tap queue.
    /// The run-loop source is detached from the main run loop before this
    /// object can deallocate, so the unretained refcon handed to CGEvent
    /// never dangles.
    deinit { stop() }

    public func start() throws {
        assert(Thread.isMainThread,
               "EventTap.start must run on the main thread (run-loop source attaches there)")
        guard tap == nil else { return }
        // FR-ALL-BUTTONS: listen to every mouse-down button, always.
        let mask = CGEventMask(
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)
        )
        // Self is passed as refcon; the closure is stored on this instance.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly, // FR-PASS-THROUGH: never modify or swallow
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
                // Watchdog: system disabled the tap (timeout/user input) — re-enable.
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    tap.reenableIfDisabled()
                    return Unmanaged.passUnretained(event)
                }
                tap.handle(event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            throw TapError.creationFailed // TCC not granted, or tap unavailable
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        // AUD-TAP-TEARDOWN: attach to the main run loop explicitly — stop()
        // detaches from the same loop. (The old CFRunLoopGetCurrent() inside
        // queue.sync resolved to the tap-queue thread, making removal a no-op.)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    public func stop() {
        // AUD-TAP-TEARDOWN: disable + detach synchronously on the run loop the
        // source was attached to (main). No queue.sync: that resolved
        // CFRunLoopGetCurrent() to the tap-queue thread (removal was a no-op)
        // and would deadlock when called from that thread (deinit path).
        // After source removal no further callbacks fire, so the unretained
        // refcon cannot outlive this object; pending queue work holds only
        // Sendable payloads and the weak handler reference.
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        runLoopSource = nil
    }

    // Called on the main run loop (the tap's callback thread). Keep O(1): no AX,
    // no CGWindowList. The AppKit facts (frontmost app, running-app map, cursor
    // kind) are captured here on the main thread — the only thread where they
    // are safe (AUD-THREAD-APPKIT) — and passed as Sendable value types.
    private func handle(_ event: CGEvent) {
        let start = DispatchTime.now()
        let location = event.location
        let button: MouseButton
        switch event.type {
        case .rightMouseDown: button = .right
        case .otherMouseDown: button = .other
        default: button = .left
        }
        let obs = ClickObservation(location: location, timestamp: Date(), button: button)
        let snapshot = AppKitSnapshot.capture()
        // Capture the box value directly (not `handlerBox.fn` through self) so
        // the @Sendable queue.async capture doesn't require explicit `self.`.
        let box = handlerBox
        queue.async { box.fn(obs, snapshot) }
        let elapsedUs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1000
        if elapsedUs > 1000 { budgetLogger("callback took \(Int(elapsedUs)) µs (> 1 ms budget, AC-TAP-CALLBACK-BUDGET)") }
    }

    /// Watchdog entry point: called by the app when the system disables the tap.
    /// In this design the tap callback also receives disable events via the same
    /// run-loop source; re-enabling is idempotent.
    public func reenableIfDisabled() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
        budgetLogger("tap re-enabled (watchdog)")
    }
}
#endif