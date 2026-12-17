// MacClickThroughApp.swift — @main menu-bar app (LSUIElement, no Dock icon).
// Spec-code.md §6: MenuBarExtra with status + master toggle + Settings + Quit.

#if os(macOS)
import SwiftUI
import ClickThroughCore
import ClickThroughEngine
import AppKit
import ServiceManagement

@main
struct MacClickThroughApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(engine: appDelegate.engine, configStore: appDelegate.configStore)
        } label: {
            Image(systemName: appDelegate.engine.state == .running ? "cursorarrow.click" : "cursorarrow.click.badge.clockwork")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(engine: appDelegate.engine, configStore: appDelegate.configStore)
        }
    }
}

/// Owns the stores + engine; starts the tap on launch (WF-FIRST-LAUNCH:
/// permission prompts handled by OnboardingView surfaced from menu bar state).
final class AppDelegate: NSObject, NSApplicationDelegate {
    let configStore: ConfigStore
    let logStore: LogStore
    let engine: EngineController

    override init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        configStore = ConfigStore(fileURL: appSupport.appendingPathComponent("mac-click-through/config.json"))
        logStore = LogStore(fileURL: logs.appendingPathComponent("mac-click-through/main.log"))
        engine = EngineController(configStore: configStore, logStore: logStore)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try engine.start()
        } catch {
            // needsPermission state drives onboarding UI via MenuBarView.
            logStore.log(.warn, "start deferred: \(error)")
        }
    }
}

#else
// Linux placeholder: the app target must have a non-empty main entry point.
// The real app only exists on macOS (SwiftUI/MenuBarExtra).
@main
struct LinuxNoopMain {
    static func main() {
        print("mac-click-through: macOS only; run tests with `swift test`.")
    }
}
#endif