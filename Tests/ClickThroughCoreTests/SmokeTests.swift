import XCTest
@testable import ClickThroughCore

/// S1 smoke test: package scaffold compiles and value types behave.
final class SmokeTests: XCTestCase {
    func testClickObservationEquality() {
        let a = ClickObservation(location: CGPoint(x: 10, y: 20), timestamp: Date(timeIntervalSince1970: 1))
        let b = ClickObservation(location: CGPoint(x: 10, y: 20), timestamp: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(a, b)
    }

    func testWindowDescriptorCarriesFacts() {
        let w = WindowDescriptor(windowID: 42, ownerPID: 7, layer: 0, alpha: 1.0,
                                 bounds: CGRect(x: 0, y: 0, width: 100, height: 50))
        XCTAssertEqual(w.windowID, 42)
        XCTAssertEqual(w.bounds.width, 100)
    }
}