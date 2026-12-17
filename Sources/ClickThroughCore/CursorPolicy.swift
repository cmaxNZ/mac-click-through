// CursorPolicy.swift — cursor-type skip list (spec FR-DEFENSIVE-DEFAULTS; upstream #12 family).

import Foundation

public enum CursorPolicy {
    /// Cursor shapes where click-through raising is unhelpful or disruptive.
    /// `.normal` and `.unknown` are NOT skipped (conservative: act only on known-bad).
    public static func shouldSkip(_ kind: CursorKind) -> Bool {
        switch kind {
        case .resize, .notAllowed, .contextualMenu, .closedHand, .crosshair, .dragOperation:
            return true
        case .normal, .unknown:
            return false
        }
    }
}