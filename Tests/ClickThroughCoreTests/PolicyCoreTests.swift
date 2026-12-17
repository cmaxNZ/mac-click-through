import XCTest
@testable import ClickThroughCore

// PolicyConfig round-trip + seed defaults (Config & Persistence; Persistent Test Case).
final class PolicyConfigTests: XCTestCase {
    func testRoundTripEquality() throws {
        let original = PolicyConfig()
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PolicyConfig.self, from: data)
        XCTAssertEqual(original, decoded)
    }

    func testSeedDefaults() {
        let c = PolicyConfig()
        XCTAssertEqual(c.excludedBundleIDs, ["com.valvesoftware.steam"]) // FR-SEED-EXCLUSIONS seed
        XCTAssertEqual(c.debounceIntervalMs, 50)
        XCTAssertTrue(c.masterEnabled)
        XCTAssertFalse(c.launchAtLogin) // never presume
        XCTAssertTrue(c.captureAllMouseButtons) // FR-ALL-BUTTONS default
        XCTAssertEqual(c.schemaVersion, 1)
    }

    func testCaptureAllMouseButtonsTolerantDecode() throws {
        // Old config without the key must default to true.
        let json = #"{"masterEnabled":false}"#.data(using: .utf8)!
        let c = try JSONDecoder().decode(PolicyConfig.self, from: json)
        XCTAssertTrue(c.captureAllMouseButtons)
        // Explicit false survives round-trip.
        var c2 = PolicyConfig()
        c2.captureAllMouseButtons = false
        let back = try JSONDecoder().decode(PolicyConfig.self, from: JSONEncoder().encode(c2))
        XCTAssertFalse(back.captureAllMouseButtons)
    }

    func testTolerantDecodeMissingKeys() throws {
        // Old config file with fewer fields must load with current defaults.
        let json = #"{"masterEnabled":false,"excludedBundleIDs":[]}"#.data(using: .utf8)!
        let c = try JSONDecoder().decode(PolicyConfig.self, from: json)
        XCTAssertFalse(c.masterEnabled)
        XCTAssertEqual(c.excludedBundleIDs, [])
        XCTAssertEqual(c.debounceIntervalMs, 50) // default applied
    }
}

// Debouncer determinism, boundary at exactly 50 ms (spec-code.md, Persistent Test Case).
final class DebouncerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    func testFirstClickAlwaysAccepted() {
        var d = Debouncer()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
    }

    func testRapidClickSuppressed() {
        var d = Debouncer()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
        XCTAssertFalse(d.accept(t0.addingTimeInterval(0.01), intervalMs: 50))
    }

    func testExactly50msAccepted() {
        var d = Debouncer()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
        XCTAssertTrue(d.accept(t0.addingTimeInterval(0.050), intervalMs: 50))
    }

    func testJustUnder50msSuppressed() {
        var d = Debouncer()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
        XCTAssertFalse(d.accept(t0.addingTimeInterval(0.049), intervalMs: 50))
    }

    func testResetClearsState() {
        var d = Debouncer()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
        d.reset()
        XCTAssertTrue(d.accept(t0, intervalMs: 50))
    }

    func testClampIntervalBounds() {
        XCTAssertEqual(Debouncer.clampInterval(50), 50)      // passes through
        XCTAssertEqual(Debouncer.clampInterval(1), 10)       // below floor
        XCTAssertEqual(Debouncer.clampInterval(9), 10)
        XCTAssertEqual(Debouncer.clampInterval(1000), 500)   // above ceiling
        XCTAssertEqual(Debouncer.clampInterval(-5), 10)
    }
}

// Cursor skip list (spec-code.md, Persistent Test Case cursor fixture).
final class CursorPolicyTests: XCTestCase {
    func testKnownBadCursorsSkip() {
        for kind in [CursorKind.resize, .notAllowed, .contextualMenu,
                     .closedHand, .crosshair, .dragOperation] {
            XCTAssertTrue(CursorPolicy.shouldSkip(kind), "\(kind) should skip")
        }
    }

    func testNormalAndUnknownDoNotSkip() {
        XCTAssertFalse(CursorPolicy.shouldSkip(.normal))
        XCTAssertFalse(CursorPolicy.shouldSkip(.unknown))
    }
}

// Exclusion matching (case-insensitive, nil-safe).
final class ExclusionListTests: XCTestCase {
    func testSeedExcludesSteam() {
        let list = ExclusionList(bundleIDs: PolicyConfig().excludedBundleIDs)
        XCTAssertTrue(list.contains(bundleID: "com.valvesoftware.steam"))
    }

    func testCaseInsensitive() {
        let list = ExclusionList(bundleIDs: ["Com.ValveSoftware.Steam"])
        XCTAssertTrue(list.contains(bundleID: "com.valvesoftware.steam"))
    }

    func testNilAndUnlistedDoNotMatch() {
        let list = ExclusionList(bundleIDs: ["com.valvesoftware.steam"])
        XCTAssertFalse(list.contains(bundleID: nil))
        XCTAssertFalse(list.contains(bundleID: "com.apple.finder"))
    }
}