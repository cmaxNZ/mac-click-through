// AppKitSnapshot.swift — main-thread AppKit facts captured at tap-callback time
// (plan.md R1 / AUD-THREAD-APPKIT fix, Option B). NSWorkspace / NSCursor /
// NSRunningApplication are main-thread-only; the tap callback runs on the main
// run loop, so the plain value types are snapshotted here and handed to the
// background tap queue. No AppKit object ever crosses the thread boundary.
// Budget: in-process getters only (no IPC to target apps), so this cannot hang;
// the EventTap budget logger measures total callback cost against
// AC-TAP-CALLBACK-BUDGET.

#if os(macOS)
import AppKit
import ClickThroughCore

public struct AppKitSnapshot: Sendable {
    /// One running app: the two string facts the engine needs off-main
    /// (bundle ID for exclusion matching, name for FR-LOG-DECISION-FORMAT lines).
    public struct AppEntry: Sendable {
        public let pid: Int32
        public let bundleID: String?
        public let name: String?
    }

    /// PID of the frontmost app at click time (nil when unavailable).
    public let frontmostPID: Int32?
    /// Cursor shape at click time (mapped on main; the mapping is pure).
    public let cursorKind: CursorKind
    /// Running-app snapshot for off-main pid → bundleID/name lookups.
    public let apps: [AppEntry]

    /// Main-thread-only factory — call from the tap callback (main run loop).
    public static func capture() -> AppKitSnapshot {
        assert(Thread.isMainThread,
               "AppKitSnapshot.capture must run on the main thread (AUD-THREAD-APPKIT)")
        let workspace = NSWorkspace.shared
        let apps = workspace.runningApplications.map { app in
            AppEntry(pid: app.processIdentifier,
                     bundleID: app.bundleIdentifier,
                     name: app.localizedName)
        }
        // Cursor mapping is a pure string→CursorKind function (WindowResolver);
        // only the NSCursor read itself needs the main thread.
        let cursorKind = WindowResolver.cursorKind(
            named: String(describing: type(of: NSCursor.current)))
        return AppKitSnapshot(
            frontmostPID: workspace.frontmostApplication?.processIdentifier,
            cursorKind: cursorKind,
            apps: apps)
    }
}
#endif