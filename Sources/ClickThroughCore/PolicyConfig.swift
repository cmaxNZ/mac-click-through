// PolicyConfig.swift — persisted user settings (spec-code.md, Config & Persistence).

import Foundation

public struct PolicyConfig: Codable, Equatable, Sendable {
    /// Bumped on breaking shape changes; enables future migration (Config & Persistence).
    public var schemaVersion: Int = 1

    public var masterEnabled: Bool = true
    /// Capture all mouse buttons (FR-ALL-BUTTONS, user-directed). Tap always
    /// listens to every button; this toggle only filters in the policy chain.
    public var captureAllMouseButtons: Bool = true
    /// FR-SEED-EXCLUSIONS seed from upstream bug catalog (Steam, upstream issue #6).
    public var excludedBundleIDs: [String] = ["com.valvesoftware.steam"]

    public var skipFullscreen: Bool = true      // upstream #18
    public var skipDialogs: Bool = true         // upstream #3
    public var skipMenus: Bool = true           // upstream #12
    public var skipCursors: Bool = true
    public var skipSpecialTitles: Bool = true   // upstream #2
    public var debounceEnabled: Bool = true     // upstream #1
    public var debounceIntervalMs: Int = 50
    public var loggingEnabled: Bool = true
    /// macOS 13+ SMAppService registration; default false — never presume (App Contracts).
    public var launchAtLogin: Bool = false

    public init(
        schemaVersion: Int = 1,
        masterEnabled: Bool = true,
        captureAllMouseButtons: Bool = true,
        excludedBundleIDs: [String] = ["com.valvesoftware.steam"],
        skipFullscreen: Bool = true,
        skipDialogs: Bool = true,
        skipMenus: Bool = true,
        skipCursors: Bool = true,
        skipSpecialTitles: Bool = true,
        debounceEnabled: Bool = true,
        debounceIntervalMs: Int = 50,
        loggingEnabled: Bool = true,
        launchAtLogin: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.masterEnabled = masterEnabled
        self.captureAllMouseButtons = captureAllMouseButtons
        self.excludedBundleIDs = excludedBundleIDs
        self.skipFullscreen = skipFullscreen
        self.skipDialogs = skipDialogs
        self.skipMenus = skipMenus
        self.skipCursors = skipCursors
        self.skipSpecialTitles = skipSpecialTitles
        self.debounceEnabled = debounceEnabled
        self.debounceIntervalMs = debounceIntervalMs
        self.loggingEnabled = loggingEnabled
        self.launchAtLogin = launchAtLogin
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, masterEnabled, captureAllMouseButtons, excludedBundleIDs, skipFullscreen,
             skipDialogs, skipMenus, skipCursors, skipSpecialTitles,
             debounceEnabled, debounceIntervalMs, loggingEnabled, launchAtLogin
    }

    /// Tolerant decode: missing keys fall back to current defaults so old
    /// config files remain loadable after new fields are added.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PolicyConfig()
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? d.schemaVersion
        masterEnabled = try c.decodeIfPresent(Bool.self, forKey: .masterEnabled) ?? d.masterEnabled
        captureAllMouseButtons = try c.decodeIfPresent(Bool.self, forKey: .captureAllMouseButtons) ?? d.captureAllMouseButtons
        excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? d.excludedBundleIDs
        skipFullscreen = try c.decodeIfPresent(Bool.self, forKey: .skipFullscreen) ?? d.skipFullscreen
        skipDialogs = try c.decodeIfPresent(Bool.self, forKey: .skipDialogs) ?? d.skipDialogs
        skipMenus = try c.decodeIfPresent(Bool.self, forKey: .skipMenus) ?? d.skipMenus
        skipCursors = try c.decodeIfPresent(Bool.self, forKey: .skipCursors) ?? d.skipCursors
        skipSpecialTitles = try c.decodeIfPresent(Bool.self, forKey: .skipSpecialTitles) ?? d.skipSpecialTitles
        debounceEnabled = try c.decodeIfPresent(Bool.self, forKey: .debounceEnabled) ?? d.debounceEnabled
        debounceIntervalMs = try c.decodeIfPresent(Int.self, forKey: .debounceIntervalMs) ?? d.debounceIntervalMs
        loggingEnabled = try c.decodeIfPresent(Bool.self, forKey: .loggingEnabled) ?? d.loggingEnabled
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
    }
}