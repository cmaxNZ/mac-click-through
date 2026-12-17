// Debouncer.swift — rapid-click suppression (upstream #1, Dock flicker).
// Pure: time is injected via parameters so tests are deterministic.

import Foundation

public struct Debouncer: Equatable, Sendable {
    private var lastAccepted: Date?

    public init() {}

    /// Returns true if the click should be processed; false if suppressed
    /// because it arrived less than `intervalMs` after the last accepted click.
    /// A gap of exactly `intervalMs` is accepted (upstream: clicks "< 0.05s apart" debounced).
    /// Epsilon (0.1 ms) absorbs platform Date precision loss (~0.05 ms observed on
    /// Linux swift-corelibs-foundation) so an exact 50 ms gap is not read as 49.95 ms.
    public mutating func accept(_ timestamp: Date, intervalMs: Int) -> Bool {
        if let last = lastAccepted,
           timestamp.timeIntervalSince(last) * 1000 < Double(intervalMs) - 0.1 {
            return false
        }
        lastAccepted = timestamp
        return true
    }

    /// Test/reset hook.
    public mutating func reset() { lastAccepted = nil }

    /// UI/engine defensive clamp: 10–500 ms (App Contracts). Below the human
    /// double-click floor (~80 ms), above key-repeat artifact territory (~30 ms).
    public static func clampInterval(_ ms: Int) -> Int { min(500, max(10, ms)) }
}