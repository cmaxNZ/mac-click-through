// WindowRaiser.swift — the only mutation in the system (spec-code.md §5).
// P2: AXUIElementPerformAction(kAXRaiseAction) ONLY. Never writes AXFocused
// or any attribute — upstream issue #8 (Full Keyboard Access corruption).

#if os(macOS)
import ApplicationServices
import AppKit
import Foundation
import ClickThroughCore

/// CG window number via _AXUIElementGetWindow (private-ish symbol, public in
/// HIServices). The SDK header does not expose it to Swift, so bind it directly
/// with @_silgen_name at link time.
@_silgen_name("_AXUIElementGetWindow")
private func axWindowNumber(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<UInt32>) -> AXError

public struct WindowRaiser {
    public init() {}

    public func raise(pid: Int32, windowID: UInt32) {
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
              CFGetTypeID(value) == CFArrayGetTypeID()
        else { return }
        let axWindows = value as! CFArray
        for i in 0..<CFArrayGetCount(axWindows) {
            let axWindow = unsafeBitCast(CFArrayGetValueAtIndex(axWindows, i), to: AXUIElement.self)
            if matchesWindowID(axWindow, windowID: windowID) {
                AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
                return
            }
        }
    }

    /// CG window number via _AXUIElementGetWindow (private-ish, public in HIServices).
    /// Declared explicitly because the SDK header does not expose it to Swift.
    private func matchesWindowID(_ axWindow: AXUIElement, windowID: UInt32) -> Bool {
        var cgID: UInt32 = 0
        let result = axWindowNumber(axWindow, &cgID)
        return result == .success && cgID == windowID
    }
}
#endif