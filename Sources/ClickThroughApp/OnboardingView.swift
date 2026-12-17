// OnboardingView.swift — permission prompts while TCC grants are missing
// (UC-FIRST-LAUNCH). Shown from the menu bar when engine state is
// .needsPermission; also surfaced via MenuBarView's "Grant Permissions…".

#if os(macOS)
import SwiftUI
import AppKit
import ClickThroughEngine

struct OnboardingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("Permissions Required")
                .font(.title2.bold())

            Text("mac-click-through needs two permissions to observe clicks:\n\n" +
                 "•  Accessibility — reads window state and raises target windows\n" +
                 "•  Input Monitoring — observes mouse clicks")
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Text("After granting, relaunch the app (or use Enable in the menu bar).")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button("Open System Settings") {
                PermissionManager.prompt()
                if let url = PermissionManager.openSystemSettings() {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(width: 420)
    }
}
#endif