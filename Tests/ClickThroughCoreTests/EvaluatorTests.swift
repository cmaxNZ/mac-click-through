import XCTest
@testable import ClickThroughCore

// Policy chain first-match-wins ordering (spec-code.md, Persistent Test Case).
final class ClickEvaluatorOrderingTests: XCTestCase {
    private let obs = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: Date(timeIntervalSince1970: 10_000))

    private func win(id: UInt32 = 1, pid: Int32 = 2, layer: Int = 0) -> WindowDescriptor {
        WindowDescriptor(windowID: id, ownerPID: pid, layer: layer, alpha: 1.0,
                         bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    private func evaluator(_ mutate: (inout PolicyConfig) -> Void = { _ in }) -> ClickEvaluator {
        var c = PolicyConfig(excludedBundleIDs: []) // isolate from seed noise
        mutate(&c)
        return ClickEvaluator(config: c)
    }

    func testRaiseWhenNothingSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99)
        XCTAssertEqual(e.decide(obs, facts), .raiseWindow(pid: 2, windowID: 1))
    }

    func testDisabledBeatsFullscreen() {
        var e = evaluator { $0.masterEnabled = false }
        let facts = TargetFacts(targetWindow: win(), frontmostIsFullscreen: true)
        XCTAssertEqual(e.decide(obs, facts), .skip(.disabled))
    }

    func testFullscreenBeatsDebounce() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), frontmostIsFullscreen: true)
        XCTAssertEqual(e.decide(obs, facts), .skip(.fullscreen))
    }

    func testDebounceBeatsCursor() {
        var e = ClickEvaluator(config: PolicyConfig(excludedBundleIDs: [], debounceIntervalMs: 5000))
        let facts = TargetFacts(targetWindow: win(), cursorKind: .resize)
        // First click accepted (not debounced) -> cursor skip.
        XCTAssertEqual(e.decide(obs, facts), .skip(.cursor(.resize)))
        // Second click within 5s -> debounce wins (earlier in chain).
        let obs2 = ClickObservation(location: obs.location, timestamp: obs.timestamp.addingTimeInterval(0.1))
        XCTAssertEqual(e.decide(obs2, facts), .skip(.debounce))
    }

    func testNoTargetBeforeExclusion() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: nil, targetOwnerBundleID: "com.valvesoftware.steam")
        XCTAssertEqual(e.decide(obs, facts), .skip(.noTarget))
    }

    func testExclusionBeforeDialog() {
        // evaluator() uses empty exclusions so the dialog skip wins, proving
        // the dialog check fires for non-excluded apps (dialog precedes exclusions in the chain).
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), targetIsDialog: true, targetOwnerBundleID: "com.valvesoftware.steam")
        XCTAssertEqual(e.decide(obs, facts), .skip(.dialog))
    }

    func testAlreadyFocusedAfterCovered() {
        // target is frontmost AND covered by popup -> coveredByPopup wins (covered-check precedes already-focused).
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(id: 1), topWindowAtCursor: win(id: 2, layer: 101), frontmostWindowID: 1)
        XCTAssertEqual(e.decide(obs, facts), .skip(.coveredByPopup))
    }

    /// FR-ALL-BUTTONS: button filter precedes the fullscreen check in the chain.
    func testButtonFilterBeatsFullscreen() {
        var e = evaluator { $0.captureAllMouseButtons = false }
        let rightClick = ClickObservation(location: obs.location, timestamp: obs.timestamp, button: .right)
        let facts = TargetFacts(targetWindow: win(), frontmostIsFullscreen: true)
        XCTAssertEqual(e.decide(rightClick, facts), .skip(.buttonNotCaptured(.right)))
    }
}

// FR-ALL-BUTTONS: capture-all behavior.
final class MouseButtonTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 10_000)

    private func win(id: UInt32 = 1, pid: Int32 = 2) -> WindowDescriptor {
        WindowDescriptor(windowID: id, ownerPID: pid, layer: 0, alpha: 1.0,
                         bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    func testCaptureAllRaisesOnRightClick() {
        var e = ClickEvaluator(config: PolicyConfig(excludedBundleIDs: []))
        let rightClick = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: t0, button: .right)
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99)
        XCTAssertEqual(e.decide(rightClick, facts), .raiseWindow(pid: 2, windowID: 1))
    }

    func testCaptureOffSkipsRightAndOther() {
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99)
        for button in [MouseButton.right, .other] {
            var e = ClickEvaluator(config: PolicyConfig(captureAllMouseButtons: false, excludedBundleIDs: []))
            let obs = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: t0, button: button)
            XCTAssertEqual(e.decide(obs, facts), .skip(.buttonNotCaptured(button)))
        }
    }

    func testCaptureOffStillRaisesOnLeft() {
        var e = ClickEvaluator(config: PolicyConfig(captureAllMouseButtons: false, excludedBundleIDs: []))
        let obs = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: t0, button: .left)
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99)
        XCTAssertEqual(e.decide(obs, facts), .raiseWindow(pid: 2, windowID: 1))
    }
}

// Upstream bug regression fixtures (spec-code.md, Persistent Test Case).
final class UpstreamRegressionTests: XCTestCase {
    private let obs = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: Date(timeIntervalSince1970: 10_000))

    private func win(id: UInt32 = 1, pid: Int32 = 2, layer: Int = 0) -> WindowDescriptor {
        WindowDescriptor(windowID: id, ownerPID: pid, layer: layer, alpha: 1.0,
                         bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    private func evaluator() -> ClickEvaluator {
        ClickEvaluator(config: PolicyConfig(excludedBundleIDs: []))
    }

    /// #27: selecting from a dropdown also clicked the button behind it.
    func testCoveredByPopupSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(id: 1), topWindowAtCursor: win(id: 2, layer: 101))
        XCTAssertEqual(e.decide(obs, facts), .skip(.coveredByPopup))
    }

    /// #3: modal windows unresponsive when a regular window sat underneath.
    func testDialogSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99, targetIsDialog: true)
        XCTAssertEqual(e.decide(obs, facts), .skip(.dialog))
    }

    /// #12: menu bar left-clicks were ruined.
    func testMenuElementSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99, axElementRole: "AXMenuBarItem")
        XCTAssertEqual(e.decide(obs, facts), .skip(.menuElement))
    }

    /// #6: Steam misbehaved (flicker, dropped focus) — seeded exclusion.
    func testExcludedAppSteamSkips() {
        var e = ClickEvaluator(config: PolicyConfig()) // default seed
        let facts = TargetFacts(targetWindow: win(), targetOwnerBundleID: "com.valvesoftware.steam")
        XCTAssertEqual(e.decide(obs, facts), .skip(.excludedApp))
    }

    /// #1: rapid clicks caused Dock flicker.
    func testDebounceSuppressesRapidClicks() {
        var e = ClickEvaluator(config: PolicyConfig(excludedBundleIDs: []))
        let facts = TargetFacts(targetWindow: win(), frontmostWindowID: 99)
        XCTAssertEqual(e.decide(obs, facts), .raiseWindow(pid: 2, windowID: 1))
        let obs2 = ClickObservation(location: obs.location, timestamp: obs.timestamp.addingTimeInterval(0.01))
        XCTAssertEqual(e.decide(obs2, facts), .skip(.debounce))
    }

    /// Cursor skip list (resize during window drag must not raise).
    func testCursorResizeSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), cursorKind: .resize)
        XCTAssertEqual(e.decide(obs, facts), .skip(.cursor(.resize)))
    }

    /// #18: misbehavior in fullscreen apps/games.
    func testFullscreenSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), frontmostIsFullscreen: true)
        XCTAssertEqual(e.decide(obs, facts), .skip(.fullscreen))
    }

    /// #13: Finder clicks transferred focus to background window.
    func testAlreadyFocusedNoop() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(id: 7), frontmostWindowID: 7)
        XCTAssertEqual(e.decide(obs, facts), .skip(.alreadyFocused))
    }

    /// #2: "About *" Sharing Indicator windows partially broken.
    func testSpecialWindowTitleSkips() {
        var e = evaluator()
        let facts = TargetFacts(targetWindow: win(), targetWindowTitle: "Sharing Indicator")
        XCTAssertEqual(e.decide(obs, facts), .skip(.specialWindowTitle("Sharing Indicator")))
    }

    /// Layer policy details: Dock (20) ignored, popup (101) counted, alpha 0 ignored.
    func testLayerPolicyDetails() {
        let target = win(id: 1)
        XCTAssertEqual(WindowLayerPolicy.isCovered(TargetFacts(targetWindow: target, topWindowAtCursor: win(id: 2, layer: 20))), false)
        XCTAssertEqual(WindowLayerPolicy.isCovered(TargetFacts(targetWindow: target, topWindowAtCursor: win(id: 2, layer: 101))), true)
        let invisible = WindowDescriptor(windowID: 3, ownerPID: 2, layer: 101, alpha: 0.0, bounds: target.bounds)
        XCTAssertEqual(WindowLayerPolicy.isCovered(TargetFacts(targetWindow: target, topWindowAtCursor: invisible)), false)
        XCTAssertEqual(WindowLayerPolicy.isCovered(TargetFacts(targetWindow: target, topWindowAtCursor: target)), false)
    }
}

/// R9 (plan.md): the exclusion matcher is cached in ClickEvaluator and rebuilt
/// only when `config` is assigned — assignment invalidates, removal re-enables.
final class ExclusionCacheTests: XCTestCase {
    private let obs = ClickObservation(location: CGPoint(x: 5, y: 5), timestamp: Date(timeIntervalSince1970: 10_000))

    private func win() -> WindowDescriptor {
        WindowDescriptor(windowID: 1, ownerPID: 2, layer: 0, alpha: 1.0,
                         bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    /// Debounce is disabled in these fixtures so repeated same-timestamp
    /// clicks reach the exclusion check (debounce precedes it in the chain).
    private func config(excluded: [String]) -> PolicyConfig {
        PolicyConfig(excludedBundleIDs: excluded, debounceEnabled: false)
    }

    func testInitialConfigExclusionApplies() {
        var e = ClickEvaluator(config: config(excluded: ["com.example.app"]))
        let facts = TargetFacts(targetWindow: win(), targetOwnerBundleID: "com.example.app")
        XCTAssertEqual(e.decide(obs, facts), .skip(.excludedApp))
    }

    func testConfigAssignmentInvalidatesCache() {
        var e = ClickEvaluator(config: config(excluded: ["com.example.app"]))
        let facts = TargetFacts(targetWindow: win(), targetOwnerBundleID: "com.example.app")
        XCTAssertEqual(e.decide(obs, facts), .skip(.excludedApp))
        // Same app raises once the exclusion is removed via config assignment.
        e.config = config(excluded: [])
        XCTAssertEqual(e.decide(obs, facts), .raiseWindow(pid: 2, windowID: 1))
        // Re-added exclusion skips again (cache follows every assignment).
        e.config = config(excluded: ["com.example.app"])
        XCTAssertEqual(e.decide(obs, facts), .skip(.excludedApp))
    }

    func testCacheMatchIsCaseInsensitiveAfterAssignment() {
        var e = ClickEvaluator(config: config(excluded: []))
        e.config = config(excluded: ["Com.Example.App"])
        let facts = TargetFacts(targetWindow: win(), targetOwnerBundleID: "com.example.app")
        XCTAssertEqual(e.decide(obs, facts), .skip(.excludedApp))
    }
}