// ExclusionList.swift — UI-managed excluded apps (spec FR-SEED-EXCLUSIONS).

import Foundation

public struct ExclusionList: Equatable, Sendable {
    private let bundleIDs: Set<String>

    /// Case-insensitive match set built from config bundle IDs.
    public init(bundleIDs: [String]) {
        self.bundleIDs = Set(bundleIDs.map { $0.lowercased() })
    }

    public func contains(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleIDs.contains(bundleID.lowercased())
    }
}