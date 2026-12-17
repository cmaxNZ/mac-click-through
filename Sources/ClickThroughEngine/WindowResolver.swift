// WindowResolver.swift — read-only target resolution (spec-code.md, Engine Contracts).
// FR-READ-ONLY-AX: never writes AX attributes. CGWindowList for descriptors, system-wide AX
// for role/dialog facts, AXParent walk (depth ≤ 20, upstream parity) for the
// window ancestor matched back to a CG window by bounds (±2px, upstream).

#if os(macOS)
import ApplicationServices
import CoreGraphics
import Foundation
import ClickThroughCore

public struct WindowResolver {
    public init() {}

    /// Resolves everything ClickEvaluator needs for one click. All reads.
    /// `snapshot` carries the main-thread-captured AppKit facts (AUD-THREAD-APPKIT,
    /// plan.md R1): frontmost PID, cursor kind, and the running-app map for
    /// off-main lookups. No NSWorkspace/NSCursor/NSRunningApplication calls here —
    /// they are main-thread-only and crash the app when autoreleased off-main.
    public func resolve(_ obs: ClickObservation, _ snapshot: AppKitSnapshot) -> TargetFacts {
        let point = obs.location
        let windows = onScreenWindows()

        // Topmost window at cursor (covered-check, FR-DEFENSIVE-DEFAULTS).
        let topWindow = windows.first { $0.bounds.contains(point) }

        // System-wide AX element under cursor (role + dialog facts).
        let systemWide = AXUIElementCreateSystemWide()
        var axElement: AXUIElement?
        AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &axElement)
        let role = axElement.flatMap { stringAttribute($0, kAXRoleAttribute) }
        let isDialog = axElement.map { isDialogElement($0) } ?? false

        // Walk up to the AXWindow ancestor; match it to a CG window by bounds.
        let axWindow = axElement.flatMap { windowAncestor(of: $0) }
        let targetWindow = axWindow.flatMap { rectAttribute($0) }.flatMap {
            matchByBounds($0, in: windows)
        }
        let bundleID = targetWindow.flatMap { bundleIDForPID($0.ownerPID, in: snapshot) }

        // Title: optional (needs Screen Recording TCC); null degrades gracefully (Engine Contracts).
        let title = axWindow.flatMap { stringAttribute($0, kAXTitleAttribute) }

        return TargetFacts(
            targetWindow: targetWindow,
            topWindowAtCursor: topWindow,
            frontmostWindowID: frontmostWindowID(windows: windows, frontmostPID: snapshot.frontmostPID),
            frontmostIsFullscreen: frontmostIsFullscreen(frontmostPID: snapshot.frontmostPID),
            cursorKind: snapshot.cursorKind,
            axElementRole: role,
            targetIsDialog: isDialog,
            targetOwnerBundleID: bundleID,
            targetWindowTitle: title
        )
    }

    // MARK: - CGWindowList

    private func onScreenWindows() -> [WindowDescriptor] {
        let infos = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return infos.compactMap { info in
            // Keys are CFString constants — subscript directly, no `as String`.
            guard let number = info[kCGWindowNumber] as? Int,
                  let pid = info[kCGWindowOwnerPID] as? Int32,
                  let layer = info[kCGWindowLayer] as? Int,
                  let alpha = info[kCGWindowAlpha] as? Double,
                  let dict = info[kCGWindowBounds] as? [String: Any],
                  let x = dict["X"] as? Double, let y = dict["Y"] as? Double,
                  let w = dict["Width"] as? Double, let h = dict["Height"] as? Double
            else { return nil }
            return WindowDescriptor(
                windowID: UInt32(number), ownerPID: pid, layer: layer, alpha: alpha,
                bounds: CGRect(x: x, y: y, width: w, height: h))
        }
    }

    private func matchByBounds(_ rect: CGRect, in windows: [WindowDescriptor]) -> WindowDescriptor? {
        // CGWindowList is front-to-back, so first match is topmost.
        windows.first { abs($0.bounds.origin.x - rect.origin.x) <= 2
                     && abs($0.bounds.origin.y - rect.origin.y) <= 2
                     && abs($0.bounds.width - rect.width) <= 2
                     && abs($0.bounds.height - rect.height) <= 2 }
    }

    // MARK: - Read-only AX helpers

    private func stringAttribute(_ element: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func rectAttribute(_ element: AXUIElement) -> CGRect? {
        var posValue: CFTypeRef?; var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let posValue, CFGetTypeID(posValue) == AXValueGetTypeID(),
              let sizeValue, CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else { return nil }
        var pos = CGPoint.zero; var size = CGSize.zero
        // Type was verified by the CFGetTypeID guards above, so the force cast
        // cannot trap; the Boolean result is checked regardless.
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &pos),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: pos, size: size)
    }

    private func isDialogElement(_ element: AXUIElement) -> Bool {
        let subrole = stringAttribute(element, kAXSubroleAttribute)
        return subrole == (kAXDialogSubrole as String) || subrole == (kAXSystemDialogSubrole as String)
    }

    private func windowAncestor(of element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<20 { // upstream parity: max depth 20
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &value) == .success,
                  let parent = value, CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return nil }
            current = parent as! AXUIElement
            if stringAttribute(current, kAXRoleAttribute) == (kAXWindowRole as String) {
                return current
            }
        }
        return nil
    }

    // MARK: - Snapshot-backed lookups (AUD-THREAD-APPKIT: no AppKit off-main)

    private func bundleIDForPID(_ pid: Int32, in snapshot: AppKitSnapshot) -> String? {
        snapshot.apps.first { $0.pid == pid }?.bundleID
    }

    private func frontmostIsFullscreen(frontmostPID: Int32?) -> Bool {
        guard let pid = frontmostPID else { return false }
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, "AXFullScreen" as CFString, &value) == .success else {
            return false
        }
        // Guard the CF type before bridging — never force-cast CF values.
        guard let value, CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
        if let boolValue = value as? Bool { return boolValue }
        return CFBooleanGetValue((value as! CFBoolean))
    }

    private func frontmostWindowID(windows: [WindowDescriptor], frontmostPID: Int32?) -> UInt32? {
        guard let pid = frontmostPID else { return nil }
        return windows.first { $0.ownerPID == pid }?.windowID
    }

    /// Conservative cursor mapping: only known-bad shapes map to a skip kind;
    /// anything unrecognized is .unknown, which CursorPolicy does NOT skip.
    /// Pure string→kind mapping; `AppKitSnapshot.capture` reads NSCursor.current
    /// on the main thread and passes the name here (AUD-THREAD-APPKIT).
    public static func cursorKind(named name: String) -> CursorKind {
        switch name {
        case "NSResizeRightCursor", "NSResizeLeftCursor", "NSResizeUpCursor",
             "NSResizeDownCursor", "NSResizeRightAndLeftCursor", "NSResizeUpAndDownCursor",
             "NSResizeRightUpCursor", "NSResizeRightDownCursor",
             "NSResizeLeftUpCursor", "NSResizeLeftDownCursor":
            return .resize
        case "NSOperationNotAllowedCursor":
            return .notAllowed
        case "NSClosedHandCursor":
            return .closedHand
        case "NSCrosshairCursor":
            return .crosshair
        case "NSDraggingCursor":
            return .dragOperation
        case "NSArrowCursor":
            return .normal
        default:
            return .unknown
        }
    }
}
#endif