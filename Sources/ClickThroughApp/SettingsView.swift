// SettingsView.swift — exclusions UI, policy toggles, debounce slider,
// launch-at-login, log view (spec-code.md §6, WF-EXCEPTION-UI).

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

    @State private var config = PolicyConfig()
    @State private var newBundleID = ""
    @State private var logEntries: [LogEntry] = []

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "slider.horizontal.3") }
            exclusionsTab.tabItem { Label("Excluded Apps", systemImage: "nosign") }
            logTab.tabItem { Label("Log", systemImage: "text.alignleft") }
        }
        .frame(width: 480, height: 420)
        .onAppear(perform: reload)
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Section("Behavior") {
                Toggle("Skip fullscreen apps", isOn: $config.skipFullscreen)
                Toggle("Skip dialog windows", isOn: $config.skipDialogs)
                Toggle("Skip menu elements", isOn: $config.skipMenus)
                Toggle("Skip cursor types", isOn: $config.skipCursors)
                Toggle("Skip special window titles", isOn: $config.skipSpecialTitles)
            }
            Section("Debounce") {
                Toggle("Debounce rapid clicks", isOn: $config.debounceEnabled)
                HStack {
                    Text("Interval")
                    Slider(
                        value: Binding(
                            get: { Double(config.debounceIntervalMs) },
                            set: { config.debounceIntervalMs = Int($0) }
                        ),
                        in: 10...500,
                        step: 5
                    )
                    Text("\(config.debounceIntervalMs) ms").monospacedDigit()
                }
                .disabled(!config.debounceEnabled)
            }
            Section("Misc") {
                Toggle("File logging", isOn: $config.loggingEnabled)
                Toggle("Launch at login", isOn: Binding(
                    get: { config.launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
            }
        }
        .formStyle(.grouped)
        .onChange(of: config) { _, new in try? configStore.save(new) }
    }

    // MARK: Excluded apps

    private var exclusionsTab: some View {
        VStack(spacing: 0) {
            List {
                ForEach(config.excludedBundleIDs, id: \.self) { id in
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
        guard !id.isEmpty, !config.excludedBundleIDs.contains(id) else { return }
        config.excludedBundleIDs.append(id)
        newBundleID = ""
    }

    private func addFrontmost() {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              !config.excludedBundleIDs.contains(id) else { return }
        config.excludedBundleIDs.append(id)
    }

    private func remove(_ id: String) {
        config.excludedBundleIDs.removeAll { $0 == id }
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
        config = configStore.load()
        reloadLog()
    }

    private func reloadLog() {
        logEntries = logStore.entries()
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        config.launchAtLogin = enabled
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
        try? configStore.save(config)
    }
}
#endif