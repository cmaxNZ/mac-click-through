import XCTest
@testable import ClickThroughCore

// ConfigStore atomic persistence + LogStore ring/file (Config & Persistence; Persistent Test Case).
final class StoreTests: XCTestCase {
    private var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("clickthrough-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    private func configURL() -> URL { tmpDir.appendingPathComponent("config.json") }

    func testSaveLoadRoundTrip() throws {
        let store = ConfigStore(fileURL: configURL())
        var c = PolicyConfig()
        c.excludedBundleIDs.append("com.apple.finder")
        c.debounceIntervalMs = 120
        try store.save(c)

        let store2 = ConfigStore(fileURL: configURL()) // fresh cache = disk read
        let loaded = store2.load()
        XCTAssertEqual(loaded, c)
    }

    func testMissingFileFallsBackToDefaults() {
        let store = ConfigStore(fileURL: tmpDir.appendingPathComponent("nope.json"))
        XCTAssertEqual(store.load(), PolicyConfig())
    }

    func testCorruptFileFallsBackToDefaults() throws {
        try Data("not json".utf8).write(to: configURL())
        let store = ConfigStore(fileURL: configURL())
        XCTAssertEqual(store.load(), PolicyConfig())
    }

    func testOnChangeNotifiedOnSave() throws {
        let store = ConfigStore(fileURL: configURL())
        var notified: PolicyConfig?
        store.onChange = { notified = $0 }
        var c = PolicyConfig()
        c.masterEnabled = false
        try store.save(c)
        XCTAssertEqual(notified, c)
    }

    func testNoTempFileLeftBehind() throws {
        let store = ConfigStore(fileURL: configURL())
        try store.save(PolicyConfig())
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path)
        XCTAssertEqual(leftovers, ["config.json"])
    }

    // MARK: LogStore

    func testRingCapsAt500KeepingNewest() {
        let logs = LogStore(fileURL: nil)
        for i in 0..<600 { logs.log(.info, "msg-\(i)") }
        let entries = logs.entries()
        XCTAssertEqual(entries.count, LogStore.ringCapacity)
        XCTAssertEqual(entries.first?.message, "msg-100")
        XCTAssertEqual(entries.last?.message, "msg-599")
    }

    func testDisabledLoggingSkipsFileWrite() throws {
        let url = tmpDir.appendingPathComponent("main.log")
        let logs = LogStore(fileURL: url, loggingEnabled: { false })
        logs.log(.info, "quiet")
        let content = (try? String(contentsOf: url)) ?? ""
        XCTAssertFalse(content.contains("quiet"))
        XCTAssertEqual(logs.entries().count, 1) // ring still records
    }

    func testLogLineFormat() {
        let e = LogEntry(timestamp: Date(timeIntervalSince1970: 0), level: .warn, message: "tap disabled")
        XCTAssertTrue(e.line.hasSuffix("[WARN] tap disabled"))
        XCTAssertTrue(e.line.hasPrefix("1970-01-01"))
    }
}