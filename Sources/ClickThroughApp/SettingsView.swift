// SettingsView.swift — exclusions UI, policy toggles, debounce slider,
// launch-at-login, log view (spec-code.md, App Contracts; UC-EXCEPTION-UI).

#if os(macOS)
import SwiftUI
import ClickThroughCore
import ClickThroughEngine
import AppKit
import ServiceManagement

struct SettingsView: View {
    let engine: EngineController
    let configStore: ConfigStore
    let logStore: LogStore

    @State private var draft = PolicyConfig()
    @State private var newBundleID = ""
    @State private var logEntries: [LogEntry] = []
    @State private var savedMessage: String?
    @Environment(\.dismiss) private var dismiss

    /// Draft diverges from persisted config → Save enabled, Cancel shown.
    private var isDirty: Bool { draft != configStore.load() }

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "slider.horizontal.3") }
            exclusionsTab.tabItem { Label("Excluded Apps", systemImage: "nosign") }
            logTab.tabItem { Label("Log", systemImage: "text.alignleft") }
        }
        .frame(width: 480, height: 460)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let savedMessage {
                    Text(savedMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(".", modifiers: [.command])
                Button("Save") { save() }
                    .keyboardShortcut("s", modifiers: [.command])
                    .disabled(!isDirty)
            }
        }
        .onAppear(perform: reload)
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Section("Behavior") {
                Toggle("Capture all mouse buttons", isOn: $draft.captureAllMouseButtons)
                Toggle("Skip fullscreen apps", isOn: $draft.skipFullscreen)
                Toggle("Skip dialog windows", isOn: $draft.skipDialogs)
                Toggle("Skip menu elements", isOn: $draft.skipMenus)
                Toggle("Skip cursor types", isOn: $draft.skipCursors)
                Toggle("Skip special window titles", isOn: $draft.skipSpecialTitles)
            }
            Section("Debounce") {
                Toggle("Debounce rapid clicks", isOn: $draft.debounceEnabled)
                HStack {
                    Text("Interval")
                    Slider(
                        value: Binding(
                            get: { Double(draft.debounceIntervalMs) },
                            set: { draft.debounceIntervalMs = Int($0) }
                        ),
                        in: 10...500,
                        step: 5
                    )
                    Text("\(draft.debounceIntervalMs) ms").monospacedDigit()
                }
                .disabled(!draft.debounceEnabled)
            }
            Section("Misc") {
                Toggle("File logging", isOn: $draft.loggingEnabled)
                Toggle("Launch at login", isOn: $draft.launchAtLogin)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Excluded apps

    private var exclusionsTab: some View {
        VStack(spacing: 0) {
            List {
                ForEach(draft.excludedBundleIDs, id: \.self) { id in
                    HStack {
                        Text(id).font(.body.monospaced())
                        Spacer()
                        Button("Remove") { remove(id) }
                    }
                }
            }
            HStack {
                TextField("com.example.app", text: $newBundleID)
                    .onSubmit(add)
                Button("Add") { add() }
                Button("Add Frontmost") { addFrontmost() }
            }
            .padding()
        }
    }

    private func add() {
        let id = newBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !draft.excludedBundleIDs.contains(id) else { return }
        draft.excludedBundleIDs.append(id)
        newBundleID = ""
    }

    private func addFrontmost() {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              !draft.excludedBundleIDs.contains(id) else { return }
        draft.excludedBundleIDs.append(id)
    }

    private func remove(_ id: String) {
        draft.excludedBundleIDs.removeAll { $0 == id }
    }

    // MARK: Log

    private var logTab: some View {
        List(logEntries, id: \.self) { entry in
            Text(entry.line)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
        }
        .onAppear(perform: reloadLog)
    }

    // MARK: Actions

    private func reload() {
        draft = configStore.load()
        reloadLog()
    }

    private func reloadLog() {
        logEntries = logStore.entries()
    }

    /// Commits the draft: persists config (engine live-reloads via onChange)
    /// and applies launch-at-login registration.
    private func save() {
        do {
            try configStore.save(draft)
            setLaunchAtLogin(draft.launchAtLogin)
            savedMessage = "Saved"
        } catch {
            logStore.log(.error, "settings save failed: \(error)")
            savedMessage = nil
        }
    }

    /// Applies launch-at-login via SMAppService. System registration is
    /// immediate (cannot be deferred to Save); config persistence is draft-only.
    private func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                logStore.log(.error, "launch-at-login failed: \(error)")
            }
        }
    }
}
#endif