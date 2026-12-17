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
    /// The SDK enum member is `kIOHIDAccessTypeGranted` (Granted/Denied/Unknown);
    /// there is no `...Allowed` member. `nonisolated(unsafe)` silences the
    /// Swift 6 concurrency check on the import (the constant is read-only).
    public static var isInputMonitoringGranted: Bool {
        nonisolated(unsafe) let granted = kIOHIDAccessTypeGranted
        return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == granted
    }

    /// One-time system prompt for Accessibility.
    public static func prompt() {
        // SDK declares this as a global `var`; Swift 6 strict concurrency flags
        // the read, so bind it once via nonisolated(unsafe) to a String constant.
        nonisolated(unsafe) let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Deep link to the Privacy panes used by onboarding (S13).
    public static func openSystemSettings() -> URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}
#endif