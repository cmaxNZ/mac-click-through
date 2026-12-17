// ClickEvaluator.swift — the policy chain (spec-code.md, Policy Chain).
// Pure function: no I/O, no Apple frameworks. First match wins.

import Foundation

public struct WindowLayerPolicy {
    /// Eligible window layers for the covered-check: 0...101 excluding the
    /// Dock layer (20); alpha must be > 0 (FR-DEFENSIVE-DEFAULTS; upstream #27).
    public static func isCovered(_ facts: TargetFacts) -> Bool {
        guard let target = facts.targetWindow else { return false }
        guard let top = facts.topWindowAtCursor else { return false }
        if top.windowID == target.windowID { return false }
        // Only popup-ish layers covering the target count as obstruction.
        guard top.layer >= 0, top.layer <= 101, top.layer != 20 else { return false }
        guard top.alpha > 0 else { return false }
        return true
    }
}

public struct ClickEvaluator {
    /// Cached case-insensitive exclusion matcher (R9 / plan.md): rebuilt only
    /// when `config` is assigned, so `decide()` no longer allocates a Set per
    /// click. The `didSet` observer on `config` is the sole rebuild point —
    /// no write path can leave the cache stale. Engine serializes config
    /// writes and `decide()` on one queue (AUD-RACE-EVALUATOR), so no
    /// synchronization is needed here.
    private var exclusions: ExclusionList

    public var config: PolicyConfig {
        didSet {
            exclusions = ExclusionList(bundleIDs: config.excludedBundleIDs)
        }
    }
    public var debouncer: Debouncer

    public init(config: PolicyConfig = PolicyConfig(), debouncer: Debouncer = Debouncer()) {
        // Property observers do not fire during initialization — seed the
        // cache first so it is never observed uninitialized.
        self.exclusions = ExclusionList(bundleIDs: config.excludedBundleIDs)
        self.config = config
        self.debouncer = debouncer
    }

    /// Menu roles skipped per upstream #12 (menu bar clicks).
    private static let menuRoles: Set<String> = ["AXMenu", "AXMenuItem", "AXMenuBar", "AXMenuBarItem"]

    /// Special window titles skipped per upstream #2 (Sharing Indicator).
    public static let specialTitles: Set<String> = ["Sharing Indicator"]

    /// Pure evaluation of one click observation against resolved facts.
    /// Mutating only in that it advances the debouncer's last-accepted timestamp.
    public mutating func decide(_ obs: ClickObservation, _ facts: TargetFacts) -> PolicyDecision {
        // Master disable (UC-EXCEPTION-UI).
        if !config.masterEnabled { return .skip(.disabled) }

        // Button capture filter (FR-ALL-BUTTONS). Tap always listens to all
        // buttons; when the toggle is off only left clicks proceed.
        if !config.captureAllMouseButtons && obs.button != .left {
            return .skip(.buttonNotCaptured(obs.button))
        }

        // Fullscreen frontmost app (upstream #18).
        if facts.frontmostIsFullscreen && config.skipFullscreen { return .skip(.fullscreen) }

        // Debounce rapid clicks (upstream #1).
        if config.debounceEnabled && !debouncer.accept(obs.timestamp, intervalMs: config.debounceIntervalMs) {
            return .skip(.debounce)
        }

        // Cursor-type skip list.
        if config.skipCursors && CursorPolicy.shouldSkip(facts.cursorKind) {
            return .skip(.cursor(facts.cursorKind))
        }

        // No target under cursor.
        guard let target = facts.targetWindow else { return .skip(.noTarget) }

        // Excluded app (FR-SEED-EXCLUSIONS seed: Steam, upstream #6).
        // Matcher cached at config-assignment time (R9) — no per-click rebuild.
        if exclusions.contains(bundleID: facts.targetOwnerBundleID) {
            return .skip(.excludedApp)
        }

        // Menu elements (upstream #12).
        if let role = facts.axElementRole, Self.menuRoles.contains(role), config.skipMenus {
            return .skip(.menuElement)
        }

        // Dialog windows (upstream #3).
        if facts.targetIsDialog && config.skipDialogs { return .skip(.dialog) }

        // Special window titles (upstream #2).
        if config.skipSpecialTitles,
           let title = facts.targetWindowTitle,
           Self.specialTitles.contains(title) {
            return .skip(.specialWindowTitle(title))
        }

        // Covered by popup/menu layer (FR-DEFENSIVE-DEFAULTS; upstream #27) — unconditional.
        if WindowLayerPolicy.isCovered(facts) { return .skip(.coveredByPopup) }

        // Already frontmost — nothing to raise (upstream #13).
        if let front = facts.frontmostWindowID, target.windowID == front {
            return .skip(.alreadyFocused)
        }

        // Raise the target window.
        return .raiseWindow(pid: target.ownerPID, windowID: target.windowID)
    }
}