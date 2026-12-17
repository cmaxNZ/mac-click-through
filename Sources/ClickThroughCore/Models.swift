// Models.swift — value types shared between Engine and Core (spec-code.md, Data Models).
// Foundation-only: no Apple frameworks (dependency rule, spec-code.md, Repository & Build Layout).

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Mouse button observed on a tap event (FR-ALL-BUTTONS).
public enum MouseButton: Equatable, Sendable {
    case left, right, other
}

/// Produced by EventTap on each observed mouse-down; O(1) copy.
public struct ClickObservation: Equatable, Sendable {
    /// Global screen coordinates (points, top-left origin as CG uses).
    public let location: CGPoint
    public let timestamp: Date
    public let button: MouseButton

    public init(location: CGPoint, timestamp: Date, button: MouseButton = .left) {
        self.location = location
        self.timestamp = timestamp
        self.button = button
    }
}

/// Snapshot of one on-screen window from CGWindowListCopyWindowInfo.
public struct WindowDescriptor: Equatable, Sendable {
    public let windowID: UInt32
    public let ownerPID: Int32
    public let layer: Int
    public let alpha: Double
    public let bounds: CGRect

    public init(windowID: UInt32, ownerPID: Int32, layer: Int, alpha: Double, bounds: CGRect) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }
}

/// Cursor shape mapped from the system cursor at click time.
public enum CursorKind: Equatable, Sendable {
    case resize, notAllowed, contextualMenu, closedHand, crosshair,
         dragOperation, unknown, normal
}

/// Facts resolved by the Engine for the click under evaluation.
/// All Apple-framework queries happen in Engine; Core sees plain values.
public struct TargetFacts: Equatable, Sendable {
    /// Topmost eligible window under the cursor (candidate raise target).
    public let targetWindow: WindowDescriptor?
    /// Topmost window at cursor for the covered-check (FR-DEFENSIVE-DEFAULTS layer rules).
    public let topWindowAtCursor: WindowDescriptor?
    public let frontmostWindowID: UInt32?
    public let frontmostIsFullscreen: Bool
    public let cursorKind: CursorKind
    /// AX role of the element under cursor, e.g. "AXMenuItem"; nil if none.
    public let axElementRole: String?
    /// True when the target's AX subrole is "AXDialog".
    public let targetIsDialog: Bool
    public let targetOwnerBundleID: String?
    /// Nil when window titles are unavailable (no Screen Recording TCC).
    public let targetWindowTitle: String?

    public init(
        targetWindow: WindowDescriptor? = nil,
        topWindowAtCursor: WindowDescriptor? = nil,
        frontmostWindowID: UInt32? = nil,
        frontmostIsFullscreen: Bool = false,
        cursorKind: CursorKind = .normal,
        axElementRole: String? = nil,
        targetIsDialog: Bool = false,
        targetOwnerBundleID: String? = nil,
        targetWindowTitle: String? = nil
    ) {
        self.targetWindow = targetWindow
        self.topWindowAtCursor = topWindowAtCursor
        self.frontmostWindowID = frontmostWindowID
        self.frontmostIsFullscreen = frontmostIsFullscreen
        self.cursorKind = cursorKind
        self.axElementRole = axElementRole
        self.targetIsDialog = targetIsDialog
        self.targetOwnerBundleID = targetOwnerBundleID
        self.targetWindowTitle = targetWindowTitle
    }
}

/// Why the evaluator declined to raise a window (spec-code.md, Policy Chain — SkipReason).
public enum SkipReason: Equatable, Sendable {
    case disabled, fullscreen, debounce, cursor(CursorKind),
         excludedApp, dialog, menuElement, coveredByPopup,
         specialWindowTitle(String), alreadyFocused, noTarget,
         buttonNotCaptured(MouseButton)
}

public enum PolicyDecision: Equatable, Sendable {
    case raiseWindow(pid: Int32, windowID: UInt32)
    case skip(SkipReason)
}