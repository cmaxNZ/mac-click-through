// LogStore.swift — 500-entry ring buffer + optional file log (Config & Persistence).
// Pure Foundation: file URL injected; Engine passes ~/Library/Logs/mac-click-through/main.log.

import Foundation

public struct LogEntry: Equatable, Hashable, Sendable {
    public enum Level: String, Sendable { case debug, info, warn, error }
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(timestamp: Date = Date(), level: Level, message: String) {
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }

    /// Single-line format shared by the ring view and the file log.
    public var line: String {
        let f = Self.logFormat
        return "\(f.string(from: timestamp)) [\(level.rawValue.uppercased())] \(message)"
    }

    private static let logFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
}

public final class LogStore {
    public static let ringCapacity = 500

    private let queue = DispatchQueue(label: "logstore")
    private var ring: [LogEntry] = []
    private let fileURL: URL?
    private let fileHandle: FileHandle?
    public let loggingEnabled: () -> Bool

    /// `fileURL: nil` disables file logging (in-app ring only).
    public init(fileURL: URL? = nil, loggingEnabled: @escaping () -> Bool = { true }) {
        self.fileURL = fileURL
        self.loggingEnabled = loggingEnabled
        if let fileURL {
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            fileHandle = try? FileHandle(forWritingTo: fileURL)
            fileHandle?.seekToEndOfFile()
        } else {
            fileHandle = nil
        }
    }

    deinit { try? fileHandle?.close() }

    public func log(_ level: LogEntry.Level, _ message: String) {
        let entry = LogEntry(level: level, message: message)
        queue.sync {
            ring.append(entry)
            if ring.count > Self.ringCapacity { ring.removeFirst(ring.count - Self.ringCapacity) }
            guard loggingEnabled(), let fileHandle else { return }
            if let data = (entry.line + "\n").data(using: .utf8) {
                fileHandle.write(data)
            }
        }
    }

    /// Snapshot of the ring, oldest first.
    public func entries() -> [LogEntry] {
        queue.sync { ring }
    }
}