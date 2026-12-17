# Code-Level Spec: mac-click-through

[STATUS: CODE-LEVEL SPEC - APPROVED 2026-12-17]

Derived from `spec-high.md` (APPROVED 2026-12-17). Principles PR-PASS-THROUGH, PR-READ-ONLY-AX, PR-DEFENSIVE-DEFAULTS, PR-SEED-EXCLUSIONS, PR-LOW-LATENCY govern all contracts below. Requirements use stable semantic IDs (never renumbered); new ones are appended.

## 1. Repository & Build Layout

```
mac-click-through/
├── Package.swift                     # SPM: 3 targets + 1 test target
├── Sources/
│   ├── ClickThroughCore/             # Pure logic — NO Apple-UI/tap imports; headless-testable
│   │   ├── Models.swift              # ClickObservation, WindowDescriptor, PolicyDecision, ...
│   │   ├── PolicyConfig.swift        # Persisted user settings model + JSON codec
│   │   ├── ClickEvaluator.swift      # The policy chain (pure function, PR-DEFENSIVE-DEFAULTS)
│   │   ├── Debouncer.swift           # Rapid-click debounce (pure)
│   │   ├── CursorPolicy.swift        # Cursor-type skip list (pure)
│   │   └── ExclusionList.swift       # Excluded-app matching (pure)
│   ├── ClickThroughEngine/           # Platform glue (macOS SDK only)
│   │   ├── EventTap.swift            # Listen-only CGEventTap (PR-PASS-THROUGH, PR-LOW-LATENCY)
│   │   ├── WindowResolver.swift      # CGWindowList + AX queries (read-only)
│   │   ├── WindowRaiser.swift        # AXUIElementPerformAction(kAXRaiseAction) (PR-READ-ONLY-AX)
│   │   ├── PermissionManager.swift   # AXIsProcessTrusted / IOHIDCheckAccess
│   │   ├── ConfigStore.swift         # JSON load/save
│   │   └── LogStore.swift            # Ring buffer (UI) + file log
│   └── ClickThroughApp/              # SwiftUI menu-bar app
│       ├── MacClickThroughApp.swift  # @main, LSUIElement (no Dock icon)
│       ├── MenuBarView.swift         # Status + master Disable/Enable (WF-EXCEPTION-UI)
│       ├── SettingsView.swift        # Exclusions, toggles, log view
│       └── OnboardingView.swift      # Permission prompts (WF-FIRST-LAUNCH)
├── Tests/
│   └── ClickThroughCoreTests/        # Persistent test suite (headless)
├── Scripts/
│   ├── build_app.sh                  # Assemble .app + Info.plist + ad-hoc codesign (run on macOS host)
│   └── MANUAL_TEST_CHECKLIST.md      # Scarce-Mac-time validation script
```

Dependency rule: `Core` imports only Foundation. `Engine` imports Core + macOS frameworks. `App` imports Engine + SwiftUI. Core never links CoreGraphics/AX — platform facts enter Core as plain value types.

## 2. Data Models (ClickThroughCore/Models.swift)

```swift
enum MouseButton: Equatable {                 // PR-ALL-BUTTONS
    case left, right, other(number: Int32)   // other = auxiliary buttons (middle, etc.)
}

struct ClickObservation: Equatable {          // Produced by EventTap, O(1) copy
    let location: CGPoint                      // Global screen coords
    let timestamp: Date
    let button: MouseButton                    // Which button produced the down event
}

struct WindowDescriptor: Equatable {          // Snapshot from CGWindowListCopyWindowInfo
    let windowID: UInt32
    let ownerPID: Int32
    let layer: Int
    let alpha: Double
    let bounds: CGRect
}

enum CursorKind: Equatable {                  // Mapped from NSCursor/system cursor types
    case resize, notAllowed, contextualMenu, closedHand, crosshair,
         dragOperation, unknown, normal
}

struct TargetFacts: Equatable {               // Resolved by Engine, consumed by evaluator
    let targetWindow: WindowDescriptor?       // Window under cursor (topmost eligible)
    let topWindowAtCursor: WindowDescriptor?  // For covered-check (PR-DEFENSIVE-DEFAULTS layer rules)
    let frontmostWindowID: UInt32?
    let frontmostIsFullscreen: Bool
    let cursorKind: CursorKind
    let axElementRole: String?                // e.g. "AXMenuItem"; nil if none
    let targetIsDialog: Bool                  // AXSubrole == "AXDialog"
    let targetOwnerBundleID: String?
    let targetWindowTitle: String?
}

enum SkipReason: Equatable {
    case disabled, fullscreen, debounce, cursor(CursorKind),
         excludedApp, dialog, menuElement, coveredByPopup,
         specialWindowTitle(String), alreadyFocused, noTarget,
         buttonNotCaptured(MouseButton)        // PR-ALL-BUTTONS toggle off
}

enum PolicyDecision: Equatable {
    case raiseWindow(pid: Int32, windowID: UInt32)
    case skip(SkipReason)
}
```

## 3. Policy Chain (ClickThroughCore/ClickEvaluator.swift)

Single pure entry point; ordering encodes PR-DEFENSIVE-DEFAULTS and mirrors upstream `onClick`:

```swift
struct ClickEvaluator {
    var config: PolicyConfig
    var debouncer: Debouncer

    // Pure: no I/O, no Apple frameworks beyond Foundation/CoreGraphics types.
    func decide(_ obs: ClickObservation, _ facts: TargetFacts) -> PolicyDecision
}
```

Evaluation order (first match wins):
1. `config.masterEnabled == false` → `.skip(.disabled)`
2. `!config.captureAllMouseButtons && obs.button != .left` → `.skip(.buttonNotCaptured(obs.button))` (PR-ALL-BUTTONS; tap always listens to all buttons, filter is here so toggling never recreates the tap)
3. `facts.frontmostIsFullscreen && config.skipFullscreen` → `.skip(.fullscreen)`
4. `config.debounceEnabled && !debouncer.accept(obs.timestamp)` → `.skip(.debounce)` (interval default 50 ms)
5. `config.skipCursors && CursorPolicy.shouldSkip(facts.cursorKind)` → `.skip(.cursor(...))`
6. No target under cursor → `.skip(.noTarget)`
7. `ExclusionList.contains(facts.targetOwnerBundleID)` → `.skip(.excludedApp)`
8. `facts.axElementRole` in {AXMenu, AXMenuItem, AXMenuBar, AXMenuBarItem} && `config.skipMenus` → `.skip(.menuElement)`
9. `facts.targetIsDialog && config.skipDialogs` → `.skip(.dialog)`
10. `config.skipSpecialTitles && facts.targetWindowTitle` in default set {"Sharing Indicator"} → `.skip(.specialWindowTitle)`
11. `WindowLayerPolicy.isCovered(facts)` → `.skip(.coveredByPopup)` — topmost eligible window at cursor (layer 0...101, excluding Dock layer 20, alpha > 0) differs from `targetWindow`
12. `facts.targetWindow.windowID == facts.frontmostWindowID` → `.skip(.alreadyFocused)`
13. Otherwise → `.raiseWindow(pid:ownerPID, windowID:windowID)`

`Debouncer` is injectable (time via parameter) so tests are deterministic.

## 4. Config & Persistence

```swift
struct PolicyConfig: Codable, Equatable {
    var masterEnabled: Bool = true
    var captureAllMouseButtons: Bool = true    // PR-ALL-BUTTONS (user-directed)
    var excludedBundleIDs: [String] = ["com.valvesoftware.steam"]   // PR-SEED-EXCLUSIONS seed
    var skipFullscreen = true
    var skipDialogs = true
    var skipMenus = true
    var skipCursors = true
    var skipSpecialTitles = true
    var debounceEnabled = true
    var debounceIntervalMs: Int = 50
    var loggingEnabled = true
}
```
- Stored at `~/Library/Application Support/mac-click-through/config.json` (atomic write: tmp + rename). Includes `schemaVersion: Int` for future migration.
- Log file: `~/Library/Logs/mac-click-through/main.log` (upstream convention); `LogStore` keeps a 500-entry ring for the in-app view.

## 5. Engine Contracts (ClickThroughEngine)

```swift
final class EventTap {
    // PR-PASS-THROUGH + PR-LOW-LATENCY: .listenOnly tap on kCGEventLeftMouseDown only.
    // Callback body: build ClickObservation, append to lock-protected
    // buffer, dispatch one work item to a serial background queue, return.
    // Budget: < 100 µs (logged at DEBUG when exceeded).
    init(handler: @escaping (ClickObservation) -> Void)
    func start() throws            // throws .permissionMissing if TCC not granted
    func stop()                    // invalidates tap; used by master Disable
    // Watchdog: on .tapDisabledByTimeout/.tapDisabledByUserInput, re-enable
    // via CGEventTapEnable and log WARN (mirrors upstream 5s watchdog,
    // event-driven rather than polled).
}

struct WindowResolver {
    // All read-only. Never writes AX attributes (PR-READ-ONLY-AX).
    func resolve(_ obs: ClickObservation) -> TargetFacts
    // - CGWindowListCopyWindowInfo(.optionOnScreenOnly) for WindowDescriptors
    //   (window titles require Screen Recording TCC; title lookup is
    //   optional — null when unavailable, special-title check degrades gracefully)
    // - AXUIElementCreateSystemWide + CopyElementAtPosition for role/dialog facts
    // - AXParent walk (max depth 20, upstream parity) for window ancestor
}

struct WindowRaiser {
    // PR-READ-ONLY-AX: AXUIElementCreateApplication(pid) → window match → kAXRaiseAction.
    // Never sets AXFocused or any attribute.
    func raise(pid: Int32, windowID: UInt32)
}

enum PermissionManager {
    static var isAccessibilityTrusted: Bool { get }        // AXIsProcessTrusted()
    static var isInputMonitoringGranted: Bool { get }      // IOHIDCheckAccess(.mouse)
    static func prompt()                                    // one-time system prompt
    static func openSystemSettings() -> URL?               // deep link for onboarding
}
```

Flow: `EventTap` → serial queue → `WindowResolver.resolve` → `ClickEvaluator.decide` → `WindowRaiser.raise` / `LogStore.log`. Engine owns the `ClickEvaluator` instance and reloads `PolicyConfig` on every change notification from `ConfigStore` (live updates, WF-EXCEPTION-UI).

**Decision logging implements PR-LOG-DECISION-FORMAT** (spec-high.md §2): `EngineController.describe(_ facts: TargetFacts) -> String` composes the target portion of the line (app name via `NSWorkspace` best-effort with bundle-ID fallback, window ID + pid, state flags); `handle` prefixes the decision (`RAISE` at INFO / `SKIP <reason>` at DEBUG, or `no-target`). Same line flows to ring and file log via `LogStore`.

## 6. App Contracts (ClickThroughApp)

- `LSUIElement = true` (menu-bar only, no Dock icon — default Q1).
- `MenuBarExtra` with: status line (running/paused/needs-permission), **master Disable/Enable toggle** (persists `masterEnabled`), Settings…, Quit.
- **Launch at login:** `launchAtLogin` config field (default false — never presume) + Settings toggle backed by `SMAppService.mainApp` (macOS 13+; S12).
- `SettingsView`: excluded-apps list (add via bundle-ID text field or "capture frontmost" using `NSWorkspace.frontmostApplication.bundleIdentifier`), policy toggles bound to `PolicyConfig`, log list bound to `LogStore` ring.
- **Settings commit model (user-directed):** draft-then-commit, not live-save. All controls bind to a local `draft` copy of `PolicyConfig`; **Save** (⌘S, disabled when draft == persisted) writes the draft via `ConfigStore.save` (engine live-reloads via `onChange`) and applies launch-at-login registration; **Cancel** (⌘., always visible) closes the settings window discarding the draft — standard macOS Save/Cancel pairing.
- **Debounce tuning (UI-exposed):** `debounceEnabled` toggle plus a `debounceIntervalMs` stepper/slider in Settings, range **10–500 ms** (default 50). Rationale: real human double-click floor is ~80–100 ms (Card/Moran/Newell GOMS data; aggressive users ~80 ms), so 50 ms suppresses only machine artifacts (duplicate events, key repeat ~30 ms); the range lets users trade artifact-filtering against responsiveness without editing config. Values below 10 ms are rejected by the UI (clamped); the model accepts any Int and the engine clamps defensively.
- `OnboardingView`: shown while either permission missing; buttons → `PermissionManager.openSystemSettings()`.

## 7. Persistent Test Case (Tests/ClickThroughCoreTests)

Headless XCTest suite — runs locally on Linux with the mise Swift toolchain (no macOS needed):

1. **Policy chain order tests:** one fixture per `SkipReason` proving first-match-wins ordering (e.g. disabled-beats-fullscreen).
2. **Upstream bug regression fixtures** (each mirrors a documented issue):
   - `test_coveredByPopup_skips` (#27 dropdown)
   - `test_dialog_skips` (#3 modal)
   - `test_menuElement_skips` (#12 menu bar)
   - `test_excludedApp_steam_skips` (#6 Steam seed)
   - `test_debounce_suppresses_rapid_clicks` (#1 Dock flicker)
   - `test_cursor_resize_skips` (cursor list)
   - `test_fullscreen_skips` (#18)
   - `test_alreadyFocused_noop` (#13 Finder)
   - `test_specialWindowTitle_skips` (#2 Sharing Indicator)
   - `MouseButtonTests` (PR-ALL-BUTTONS): capture-all raises on right-click; toggle-off skips right/other but raises on left; `test_buttonFilter_beatsFullscreen` (ordering)
3. **Config round-trip:** `PolicyConfig` JSON encode/decode equality + seed defaults (incl. `captureAllMouseButtons` tolerant decode).
4. **Debouncer determinism:** injected timestamps, boundary at exactly 50 ms.
5. **Layer policy:** Dock (20) ignored, popup (101) counted, alpha 0 ignored.

Manual companion: `Scripts/MANUAL_TEST_CHECKLIST.md` — short scripted session (inactive window click, dropdown, modal, menu bar, master-disable during a game, permission onboarding) for scarce Mac time.

## 8. Build Pipeline (local dev + push-to-main CI)

- **Local dev on Linux:** `ClickThroughCore` compiles and its full test suite runs here (`mise exec swift@latest -- swift test`).
- **GitHub Actions CI (public repo — free):** `.github/workflows/ci.yml`, triggered **only** on `push` to `main` (no per-branch or PR triggers — user constraint: avoid wasted compute). Jobs: (1) Core tests on a Linux runner (cheapest); (2) macOS runner builds Engine + App and assembles `mac-click-through.app` via `Scripts/build_app.sh`, uploaded as an artifact. A `concurrency` group cancels superseded in-flight runs.
- **macOS artifact builds (manual fallback):** `Scripts/build_app.sh` can also be run on a macOS host (work Mac compile-only, or local VM).
- Note: ad-hoc signing means TCC must be re-granted after each rebuild unless a stable self-signed identity is used (backlog). CI artifacts are unsigned/ad-hoc, suitable for testing.

## 9. Apple Platform Conformance Standards (user-directed 2026-12-17)

All platform code (Engine + App) and the build pipeline must comply, enforced in review and by grep sweeps (`as!`, `try!`, `fatalError`, `unsafeBitCast`, `_silgen`, `noescape`). Rationale: apply the same standards the App Store enforces, even though we distribute ad-hoc — it keeps the codebase portable to a notarized distribution path later (backlog).

| ID | Standard | Concrete rule |
|---|---|---|
| QC-NO-PRIVATE-API | No private/underscored APIs | Never reference `_`-prefixed symbols (e.g. `_AXUIElementGetWindow`) or use `@_silgen_name` — the #1 App Store rejection cause and a silent-breakage risk. Where upstream used one, use a public-API equivalent (e.g. AX window matching by position/size ±2px). |
| QC-NO-FORCE-UNWRAP | No unguarded force unwraps/casts | No `try!`, `fatalError`, `unsafeBitCast`. `as!` permitted **only** immediately after an explicit `CFGetTypeID(...)` guard proving the type (CF bridging pattern); every such site carries a comment naming the guard. |
| QC-CF-TYPE-GUARD | CF values are type-guarded before use | `CFGetTypeID` checks before every bridge (`CFArray`, `AXUIElement`, `AXValue`, `CFBoolean`). Never assume `CFTypeRef` content. |
| QC-NO-DEPRECATED | No deprecated APIs | Includes `codesign --deep` (deprecated): sign executable first, then bundle, then `codesign --verify --strict`. |
| QC-STRICT-CONCURRENCY | Swift 6 strict-concurrency clean | No shared-mutable-global references (Swift 6 rejects `extern` global vars like `kAXTrustedCheckOptionPrompt` — bind their documented string values instead); tap closures capture only Sendable boxes; no unnecessary `nonisolated(unsafe)`. |
| QC-INFO-PLIST | Info.plist per Apple requirements | `CFBundleVersion` distinct from `CFBundleShortVersionString` (CI: `GITHUB_RUN_NUMBER`; local: timestamp fallback); `NSHumanReadableCopyright` present; no unneeded keys (`NSPrincipalClass` removed — not required for SwiftUI lifecycle apps). |
| QC-VERSION-ALIGN | Single deployment target | `Package.swift` platforms floor == `LSMinimumSystemVersion` (currently macOS 14.0); newer-API usage guarded with `#available` (e.g. `SMAppService` @ 13.0). |
| QC-ERROR-HANDLING | Explicit failure paths | Platform APIs checked via `guard ... == .success` / optional binding; failures degrade gracefully (skip/return) and are logged — never crash the tap or UI. |

## 10. Assumptions & Limitations

- Assumptions: menu-bar-only app; SwiftUI; in-app + file log; unsigned/ad-hoc build (recommended defaults, unchallenged at sign-off).
- `CGEventSourceButtonState`/cursor-type fidelity on all macOS versions: validate on device (WF-RESILIENCE checklist).
- Window titles may be unavailable without Screen Recording TCC; special-title skip degrades to no-op in that case.
- We do not replicate upstream's `hs.window.list()` ordering semantics exactly; CGWindowList back-to-front order is used directly.

## 11. Execution Context Log
- [2026-12-17] Code-level spec drafted from approved high-level spec (Status: CODE-LEVEL SPEC - PENDING APPROVAL).
- [2026-12-17] User constraint: no GitHub Actions (cost concern). §8 rewritten: Linux-local dev + tests, macOS host (work Mac compile-only or local VM) for .app assembly. Linux Swift 6.4.3 toolchain installed via mise and verified (Foundation/CGPoint/CGRect OK).
- [2026-12-17] Repo made public (github.com/cmaxNZ/mac-click-through) with MIT license, sole-owner policy (no external PRs), Issues disabled until release. CI decision reversed: public repo → Actions free; §8 updated to push-to-main-only CI (Core tests on Linux runner + macOS .app build, concurrency-canceled). User confirmed trigger scope: main only, no per-branch pushes.
- [2026-12-17] Code-level spec APPROVED by user. Status flag updated; plan.md created; execution begins.
- [2026-12-17] Requirements re-IDed per user preference: stable semantic IDs replace renumberable numbers (P1–P5 → PR-PASS-THROUGH/PR-READ-ONLY-AX/PR-DEFENSIVE-DEFAULTS/PR-SEED-EXCLUSIONS/PR-LOW-LATENCY; W1–W4 → WF-FIRST-LAUNCH/WF-NORMAL-CLICK/WF-EXCEPTION-UI/WF-RESILIENCE). Applied to both spec files; new requirement IDs are appended, never recycled.
- [2026-12-17] §6: settings commit model changed to draft-then-commit per user request — Save (⌘S) commits draft via ConfigStore, Cancel (⌘.) closes window discarding draft. Implemented in SettingsView.swift (S13 rev).
- [2026-12-17] LOG-DECISION-FORMAT added per user request: decision logs carry app name + bundle ID, window/pid, state flags, and RAISE/SKIP decision. Implemented in EngineController.describe(); also reflected in spec-high.md WF-EXCEPTION-UI step 5.
- [2026-12-17] Restructured per user request: decision-log requirement promoted to standalone **PR-LOG-DECISION-FORMAT** in spec-high.md §2; §5 now references it (implementation note only, no restatement). WF-EXCEPTION-UI step 5 points to the PR.
- [2026-12-17] §9 added per user directive ("apply Apple App Store standards here"): QC-NO-PRIVATE-API, QC-NO-FORCE-UNWRAP, QC-CF-TYPE-GUARD, QC-NO-DEPRECATED, QC-STRICT-CONCURRENCY, QC-INFO-PLIST, QC-VERSION-ALIGN, QC-ERROR-HANDLING. Full audit applied in commit 8f21f90 (dropped _AXUIElementGetWindow/@_silgen_name, guarded CFBoolean bridge, codesign exe-then-bundle + strict verify, distinct CFBundleVersion, NSHumanReadableCopyright, removed NSPrincipalClass). Old §9/§10 renumbered to §10/§11.