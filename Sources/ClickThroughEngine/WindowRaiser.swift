// WindowRaiser.swift — the only mutation in the system (spec-code.md §5).
// P2: AXUIElementPerformAction(kAXRaiseAction) ONLY. Never writes AXFocused
// or any attribute — upstream issue #8 (Full Keyboard Access corruption).

#if os(macOS)
import ApplicationServices
import AppKit
import Foundation
import ClickThroughCore

public struct WindowRaiser {
    public init() {}

    public func raise(pid: Int32, windowID: UInt32) {
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
              CFGetTypeID(value as CFType) == CFArrayGetTypeID()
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

    /// CG window number via the private-ish _AXUIElementGetWindow (public in HIServices).
    private func matchesWindowID(_ axWindow: AXUIElement, windowID: UInt32) -> Bool {
        var cgID: UInt32 = 0
        let result = _AXUIElementGetWindow(axWindow, &cgID)
        return result == .success && cgID == windowID
    }
}
#endif