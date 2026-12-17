// PermissionManager.swift — TCC state + onboarding deep links (spec-code.md, Engine Contracts).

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
    /// The SDK enum member is `kIOHIDAccessTypeGranted` (Granted/Denied/Unknown);
    /// there is no `...Allowed` member.
    public static var isInputMonitoringGranted: Bool {
        let granted = kIOHIDAccessTypeGranted
        return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == granted
    }

    /// One-time system prompt for Accessibility.
    public static func prompt() {
        // The SDK declares kAXTrustedCheckOptionPrompt as a global `var`, which
        // Swift 6 strict concurrency refuses to let us reference from anywhere.
        // Use its documented string value instead (identical key, no concurrency issue).
        let promptKey = "AXTrustedCheckOptionPrompt"
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Deep link to the Privacy panes used by onboarding (UC-FIRST-LAUNCH).
    @discardableResult
    public static func openSystemSettings() -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}
#endif