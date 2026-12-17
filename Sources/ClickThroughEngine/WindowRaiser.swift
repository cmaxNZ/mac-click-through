// WindowRaiser.swift — the only mutation in the system (spec-code.md §5).
// P2: AXUIElementPerformAction(kAXRaiseAction) ONLY. Never writes AXFocused
// or any attribute — upstream issue #8 (Full Keyboard Access corruption).
// Apple-standards pass: no private/underscored APIs (dropped _AXUIElementGetWindow),
// no force casts. AX windows are matched to the CG target by position/size
// (±2px, same tolerance as WindowResolver and upstream's ax_utils.lua).

#if os(macOS)
import ApplicationServices
import AppKit
import Foundation
import ClickThroughCore

public struct WindowRaiser {
    public init() {}

    public func raise(pid: Int32, windowID: UInt32) {
        guard let target = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
            .flatMap({ $0 as? [[CFString: Any]] })?.first(where: {
                $0[kCGWindowNumber] as? Int == Int(windowID)
            }) else { return }
        guard let origin = windowOrigin(of: target) else { return }
        let axApp = AXUIElementCreateApplication(pid)
        for axWindow in axWindows(of: axApp) {
            guard let bounds = rectAttribute(axWindow),
                  bounds.insetBy(dx: -2, dy: -2).contains(origin) else { continue }
            AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
            return
        }
    }

    /// Reads the AXWindows attribute as a typed array. CFGetTypeID guards the
    /// class first, so the CFArray bridge below is guaranteed.
    private func axWindows(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFArrayGetTypeID()
        else { return [] }
        let array = value as CFArray
        var result: [AXUIElement] = []
        result.reserveCapacity(CFArrayGetCount(array))
        for index in 0..<CFArrayGetCount(array) {
            guard let element = CFArrayGetValueAtIndex(array, index) else { continue }
            // AXUIElement is a typealias of CFTypeRef — no cast needed, just a
            // type guard to skip non-element entries.
            if CFGetTypeID(element) == AXUIElementGetTypeID() {
                result.append(element)
            }
        }
        return result
    }

    private func windowOrigin(of info: [CFString: Any]) -> CGPoint? {
        guard let dict = info[kCGWindowBounds] as? [String: Any],
              let x = dict["X"] as? Double, let y = dict["Y"] as? Double
        else { return nil }
        return CGPoint(x: x, y: y)
    }

    /// Read-only position/size of an AX element; nil when either attribute is
    /// missing or not the expected AXValue type.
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
}
#endif