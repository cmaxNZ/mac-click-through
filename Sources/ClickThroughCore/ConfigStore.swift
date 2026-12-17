// ConfigStore.swift — JSON persistence with atomic write (spec-code.md, Config & Persistence).
// Pure Foundation: caller injects the storage directory; Engine passes
// ~/Library/Application Support/mac-click-through/config.json on macOS.

import Foundation

public enum ConfigStoreError: Error { case writeFailed(String) }

public final class ConfigStore {
    private let fileURL: URL
    private let queue = DispatchQueue(label: "configstore")
    /// Called on the store's queue after every successful save (engine live-reload, Engine Contracts).
    public var onChange: ((PolicyConfig) -> Void)?
    private var cached: PolicyConfig?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Loads from disk if present; falls back to defaults on missing/corrupt file.
    public func load() -> PolicyConfig {
        queue.sync {
            if let cached { return cached }
            let config: PolicyConfig
            if let data = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode(PolicyConfig.self, from: data) {
                config = decoded
            } else {
                config = PolicyConfig() // defaults; corrupt file is overwritten on next save
            }
            cached = config
            return config
        }
    }

    /// Atomic save: encode → write tmp → rename. Notifies onChange.
    @discardableResult
    public func save(_ config: PolicyConfig) throws -> PolicyConfig {
        try queue.sync {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let tmp = dir.appendingPathComponent(".\(fileURL.lastPathComponent).tmp")
            try data.write(to: tmp)
            do {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmp)
            } catch {
                // Target absent (first save) — plain rename.
                try FileManager.default.moveItem(at: tmp, to: fileURL)
            }
            cached = config
            onChange?(config)
            return config
        }
    }

    /// Test hook.
    func clearCache() { queue.sync { cached = nil } }
}