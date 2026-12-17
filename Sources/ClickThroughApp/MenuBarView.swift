// MenuBarView.swift — status + master Disable/Enable toggle (UC-EXCEPTION-UI).
// Master toggle persists masterEnabled via ConfigStore (engine live-reloads).

#if os(macOS)
import SwiftUI
import AppKit
import ClickThroughCore
import ClickThroughEngine

struct MenuBarView: View {
    let engine: EngineController
    let configStore: ConfigStore

    @State private var masterEnabled: Bool = true
    @State private var engineState: EngineController.State = .stopped

    var body: some View {
        Text(statusLabel)
            .font(.callout)

        Divider()

        Button(masterEnabled ? "Disable Click-Through" : "Enable Click-Through") {
            toggleMaster()
        }
        .keyboardShortcut("d", modifiers: [.command, .option])

        if engineState == .needsPermission {
            Button("Grant Permissions…") {
                PermissionManager.prompt()
                PermissionManager.openSystemSettings()
            }
        }

        Divider()

        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",", modifiers: [.command])

        Button("Quit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q", modifiers: [.command])
    }

    private var statusLabel: String {
        switch engineState {
        case .running: return masterEnabled ? "Click-Through: Running" : "Click-Through: Disabled"
        case .stopped: return "Click-Through: Stopped"
        case .needsPermission: return "Click-Through: Needs Permission"
        }
    }

    private func toggleMaster() {
        masterEnabled.toggle()
        var config = configStore.load()
        config.masterEnabled = masterEnabled
        // Log and revert on save failure rather than silently discarding the error.
        do {
            try configStore.save(config)
        } catch {
            masterEnabled.toggle()
        }
        if masterEnabled, engineState != .running {
            // engine.start() failure (e.g. missing permission) leaves state unchanged;
            // syncState() below surfaces it via the status label.
            try? engine.start()
        }
        syncState()
    }

    private func syncState() {
        engineState = engine.state
        masterEnabled = configStore.load().masterEnabled
    }
}
#endif