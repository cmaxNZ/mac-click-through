// PermissionManager.swift — TCC state + onboarding deep links (spec-code.md §5).

#if os(macOS)
import ApplicationServices
import AppKit
import IOKit.hid
import Foundation

public enum PermissionManager {
    /// Accessibility (AXIsProcessTrusted) — required for AX reads and AXRaise.
    public static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Input Monitoring (mouse) — required for CGEvent taps on modern macOS.
    public static var isInputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeAllowed
    }

    /// One-time system prompt for Accessibility.
    public static func prompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Deep link to the Privacy panes used by onboarding (S13).
    public static func openSystemSettings() -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}
#endif