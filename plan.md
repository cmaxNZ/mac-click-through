# plan.md — mac-click-through

Session rules: spec-driven workflow per constitution. One atomic step at a time; human sign-off after each code change; run designated tests only after sign-off; mark `[x]` only after successful verification.

## Session governing rules
- **Status:** WIP
- **Requirements & Acceptance Criteria:** derived from approved `spec-high.md` (FR-*/NFR-*/UC-* requirements) and `spec-code.md`.
- **Implementation Steps:**

## Feature: ClickThroughCore (pure logic, headless-testable)
- [x] S1: Package.swift scaffold + Models.swift + smoke test — verify `swift test` passes
- [x] S2: PolicyConfig.swift (Codable, defaults, Steam seed, schemaVersion) + round-trip test
- [x] S3: Debouncer.swift (injected timestamps, 50 ms boundary) + determinism test
- [x] S4: CursorPolicy.swift (skip-list mapping) + tests
- [x] S5: ExclusionList.swift (bundle-ID matching) + tests
- [x] S6: ClickEvaluator.swift (12-step chain, first-match-wins) + ordering tests
- [x] S7: Upstream bug regression fixtures (#27, #3, #12, #6, #1, cursor, #18, #13, #2) + layer-policy test

## Feature: ClickThroughEngine (macOS SDK only — compile-verified on macOS/CI)
- [x] S8: ConfigStore.swift + LogStore.swift (JSON atomic write, ring buffer) — in Core for headless testability; Engine injects macOS paths
- [x] S9: EventTap.swift (listen-only tap, serial queue, event-driven watchdog) — Linux build green (os(macOS) guard); real compile verified on CI
- [x] S10: WindowResolver.swift (CGWindowList + read-only AX, depth-20 parent walk) — Linux build green; real compile on CI
- [x] S11: WindowRaiser.swift (kAXRaiseAction only) + PermissionManager.swift + EngineController.swift (Engine Contracts flow glue)

## Feature: ClickThroughApp (SwiftUI menu bar)
- [x] S12: MacClickThroughApp.swift + MenuBarView.swift (master Disable/Enable, UC-EXCEPTION-UI) — app target added to Package.swift; Linux no-op main; SwiftUI compiles on macOS/CI
- [x] S13: SettingsView.swift (exclusions UI, toggles, log view, debounce interval slider 10–500 ms, launch-at-login toggle) + OnboardingView.swift — Linux build green; SwiftUI compiles on macOS/CI. Rev: draft-then-commit with Save/Cancel buttons replace live-save (user request; documented in spec-code.md, App Contracts)

## Feature: Build & CI
- [x] S14: Scripts/build_app.sh (bundle + Info.plist + ad-hoc codesign) — bash -n verified on Linux; real run on macOS host/CI
- [x] S15: .github/workflows/ci.yml (push-to-main only; Linux Core tests + macOS .app artifact; concurrency cancel) — YAML verified
- [ ] S16: Scripts/MANUAL_TEST_CHECKLIST.md (written); push to main → CI green → user manual Mac validation pending
- [ ] S17: Finalize specs (status COMPLETE), wipe plan.md per teardown rule

## Feature: Manual-Verification Defect Remediation (S16 findings — 2026-12-18)
- **Status:** WIP — R1–R3 implemented (Option B, approved 2026-12-18); CI typecheck gate flagged strict-concurrency errors in EngineController (sending non-Sendable callback/state to main hop; self-capture in tapQueue hop) — fixed via `State: Sendable` + `@Sendable` callback + tapQueue-owned `EvaluatorBox`; pending CI re-run + manual verification. R9 DONE (approved 2026-12-18; suite 49/49 green incl. ExclusionCacheTests). R4–R8 still pending approval.
- **Context:** S16 manual Mac validation surfaced an app-wide crash (SIGSEGV in `objc_release` / `objc_autoreleasePoolPop` from `NSApplication run`, top frame `WindowResolver`) plus broken Log tab and overlapping toolbar text. Full-threading + unsafe-memory audit of all sources completed; findings below with stable IDs (`AUD-*`).

### Findings

- **AUD-THREAD-APPKIT (CRITICAL):** Main-thread-only AppKit APIs invoked on the background `clickthrough.tap` queue on every click: `NSWorkspace.frontmostApplication` (WindowResolver.swift:132 `frontmostIsFullscreen()`, :145 `frontmostWindowID(windows:)`), `NSCursor.current` (:152 `currentCursorKind()`), `NSWorkspace.runningApplications` (EngineController.swift:78 `describe(_:)`), `NSRunningApplication(processIdentifier:)` (:128 `bundleIDForPID(_:)` — thread-safety not guaranteed). Off-main autoreleased AppKit objects get drained by the main run loop → the captured `objc_release`/`objc_autoreleasePoolPop` crash. Matches NFR-LOW-LATENCY tension: AX/CG queries are intentionally off-main, but AppKit facts are not safe there.
- **AUD-RACE-EVALUATOR (CRITICAL):** `evaluator` (struct: `config` incl. `excludedBundleIDs` array + mutating `debouncer`) written on the configstore queue (EngineController.swift:30 via `ConfigStore.save` → `onChange` inside `queue.sync`, ConfigStore.swift:54) while read/mutated on the tap queue (EngineController.swift:60,62 `decide`). No synchronization → memory corruption / SIGTRAP candidate. Violates AC-STRICT-CONCURRENCY intent.
- **AUD-TAP-TEARDOWN (CRITICAL):** `EventTap.stop()` wraps `CFRunLoopRemoveSource` in `queue.sync` (EventTap.swift:76–79) so it targets the tap-queue thread, but the source was added to the **main** run loop (:71). Removal is a no-op → source never detached. Combined with unretained refcon (`passUnretained(self)` :64, `takeUnretainedValue` :55), a deallocated EventTap leaves a dangling refcon → use-after-free on the next mouse event. Secondary: `deinit { stop() }` (:37) calling `queue.sync` deadlocks if deinit ever runs on the tap-queue thread.
- **AUD-STATE-OFFMAIN (MEDIUM, latent):** `EngineController.onStateChange` fires from `state.didSet` on the calling thread; today nothing subscribes, so no `@State` is touched off-main — but any future wiring (e.g. to `MenuBarView`) must hop to main first. Design constraint for the threading fix.
- **AUD-AX-RETAIN-LEAK (LOW):** `AXUIElementCopyAttributeValue` returns caller-owned (+1) `CFTypeRef` never released: WindowResolver.swift:86 (string), :92–93 (position/size), :135 (fullscreen bool), and the up-to-20-parent `windowAncestor` walk (:113–117) — leaks per click (unbounded growth, not a crash). Force casts (:100,101,117,141) are all `CFGetTypeID`-guarded — fragile but not a current crash cause.
- **AUD-LOGFILE-DEAD-TOGGLE (Functional):** "File logging" toggle is dead: `LogStore` is constructed with default `loggingEnabled: { true }` (MacClickThroughApp.swift:42); the config flag never reaches the store.
- **AUD-LOGTAB-BROKEN (Functional):** Log tab list uses `List(logEntries, id: \.self)` (SettingsView.swift:128); `LogEntry` hashes on (timestamp, level, message) so duplicate rapid SKIP entries produce duplicate identities → broken/overlapping list rendering.
- **AUD-TOOLBAR-OVERLAP (Functional):** `savedMessage` text + Cancel + Save in `ToolbarItemGroup(placement: .primaryAction)` (SettingsView.swift:32–44) collide with the TabView tab strip (General / Excluded Apps / Log) at fixed 480pt width; buttons render chrome-less ("not proper buttons"). Matches user report exactly.
- **AUD-MENU-STALE-STATE (Functional):** `MenuBarView.engineState` initializes to `.stopped` (MenuBarView.swift:14–15), `syncState()` only runs after a toggle, and nothing subscribes to `engine.onStateChange` — menu shows "Stopped" while the engine actually runs ("doesn't appear enabled by default"). Also no auto-retry after permission grant (only relaunch re-checks).

### Proposed remediation (draft — pending approval)

- **Design decision (RESOLVED — Option B approved by user 2026-12-18):** where the click pipeline runs.
  - ~~Option A — main-thread processing~~ (rejected: AX on main can hang on a hung target app).
  - **Option B — capture-on-main, process-off-main (selected, preserves NFR-LOW-LATENCY):** EventTap's main-thread tap callback captures the AppKit facts (`AppKitSnapshot`: frontmost PID, cursor kind, running-app pid/bundleID/name map) and passes them through the handler payload; the background tap queue keeps all AX/CG queries and evaluation.
  - `NSWorkspace`/`NSCursor`/`NSRunningApplication` are now main-thread-only by construction; `onStateChange` delivery hops to main (AUD-STATE-OFFMAIN, implemented in EngineController `state.didSet`).
- [-] R1: Fix AUD-THREAD-APPKIT per Option B — **implemented, pending sign-off.** New `AppKitSnapshot.swift` (main-thread factory, Sendable value types); `EventTap` handler signature now `(ClickObservation, AppKitSnapshot)`; `WindowResolver.resolve(_:_)` takes the snapshot (no AppKit import); `WindowResolver.cursorKind(named:)` is a pure static mapping; `EngineController.describe()` builds log strings from snapshot names (no `NSWorkspace` in the log path).
- [-] R2: Fix AUD-RACE-EVALUATOR — **implemented, pending sign-off.** `tapQueue` injected into `EventTap` (single serial owner); `ConfigStore.onChange` hops config writes via `tapQueue.async`; zero synchronization on the hot click path (queue-ownership, not a lock).
- [-] R3: Fix AUD-TAP-TEARDOWN — **implemented, pending sign-off.** Run-loop source attached/detached explicitly on `CFRunLoopGetMain()`; `stop()` no longer uses `queue.sync` (removal was a no-op + deinit deadlock risk); `start()` asserts main thread; budget WARN threshold raised 100 µs → 1 ms (AC-TAP-CALLBACK-BUDGET).
- [ ] R4: [pending approval] Fix AUD-MENU-STALE-STATE — subscribe UI to engine state on appear (main-thread hop), initial sync, permission-grant auto-retry.
- [ ] R5: [pending approval] Fix AUD-TOOLBAR-OVERLAP — move Save/Cancel/"Saved" out of the toolbar into a bottom bar (standard macOS pane layout); width-safe.
- [ ] R6: [pending approval] Fix AUD-LOGTAB-BROKEN — unique per-entry identity for the log list (view-model level, not the pure `LogEntry`).
- [ ] R7: [pending approval] Fix AUD-LOGFILE-DEAD-TOGGLE — wire the config file-logging flag into `LogStore.loggingEnabled` (or document in-app-only and remove the toggle).
- [ ] R8: [pending approval] Fix AUD-AX-RETAIN-LEAK — release caller-owned `CFTypeRef`s (`takeRetainedValue`/`CFRelease`), including the parent walk.
- [x] R9: Fix ExclusionList per-click rebuild — **DONE 2026-12-18.** Cached matcher in `ClickEvaluator`, rebuilt only on config assignment (`didSet`); persistent `ExclusionCacheTests` (3 tests) added and passing — full suite 49/49 green.
- [ ] V-R: [pending approval] Verification — Linux Core tests where applicable; persistent test case(s) for headlessly-testable defects; manual checklist items for R1–R8 after CI green + per-step sign-off.

### Notes for holistic evaluation
- R1/R2/R3 are crash-class; R4–R7 are user-visible breakage; R8 is hygiene. The captured crash report confirms AUD-THREAD-APPKIT as the active crasher; AUD-RACE-EVALUATOR and AUD-TAP-TEARDOWN are independent latent crashers — fixing all three together avoids whack-a-mole.
- The R1/R2/R3 choice (Option A vs B) is the single gating decision; R4–R8 are independent of it.
- Per constitution, defects noticed outside this effort stay out of scope; `AUD-*` IDs above are the only approved references for this work.
- S16 remains open until manual Mac validation passes; S17 unchanged.

### Window-state caching — evaluated and rejected (2026-12-18, user question)
- **Rejected: caching CGWindowList/AX facts (TTL or event-invalidated).** Rationale: (a) the tap-callback budget (AC-TAP-CALLBACK-BUDGET) never touches window state — resolution cost lives off-main and cannot block UI/tap, so a cache improves a non-bottleneck; (b) AC-E2E-DECISION-BUDGET (p95 < 50 ms) has ~5–10x headroom over current resolution; (c) staleness silently breaks the core use case — clicks arrive immediately after window transitions, so a TTL cache is wrong exactly when it matters (missed raise target, stale covered-popup/alreadyFocused checks); (d) no public change-notification API for CGWindowList — invalidation would be polling (staleness) or partial (NSWorkspace app notifications only); (e) cached AXUIElement refs are +1 caller-owned — would worsen AUD-AX-RETAIN-LEAK.
- **Accepted: ExclusionList rebuild-per-click is wasted work** (ClickEvaluator.swift:64 constructs the lowercased bundle-ID Set on every decide). **R9 APPROVED by user ("yes, proceed", 2026-12-18) and implemented:** `ClickEvaluator` holds a cached `ExclusionList` rebuilt via `config`'s `didSet` observer (sole rebuild point — no write path can leave it stale); `decide()` reads the cache; persistent test `ExclusionCacheTests` covers initial seed, assignment invalidation/re-add, and case-insensitivity. — DONE pending test run
- **Deferred: AppKitSnapshot.apps event-invalidation** (NSWorkspace activate/launch/terminate notifications). Only revisit if AC-TAP-CALLBACK-BUDGET measurement shows the snapshot dominating — measure first, cache second.

### Latency evaluation criteria (governs R1–R3, per user goal: lightweight, non-blocking, lowest latency)
- Constraint: macOS disables an event tap whose callback is slow; callback runs on main → O(1)-callback is a survivability requirement. Budget: tap callback < ~1 ms (hard), fact resolution + decide off-main (ms-scale, hang-tolerant).
- **Option A eliminated:** AX on main blocks the run loop on a hung target → UI freeze + tap auto-disable. Opposite of non-blocking.
- **Option B selected (direction):** AppKit fact-gathering in the tap callback (fast in-process getters, no target-app IPC, ~<0.5–1 ms added); AX/CGWindowList stay off-main. Refinement: `describe()` log strings built from pre-captured owner names/bundle IDs — no extra `NSWorkspace` call in the log path.
- **R2 fix direction:** route config updates through `tapQueue.async` (zero hot-path cost; `decide()` already single-threaded on tap queue). A lock is rejected: per-click sync cost + priority-inversion risk.
- **R3:** no steady-state latency cost; correct detachment also makes menu Disable actually stop delivery (today `stop()` is a no-op removal).
- Proposed acceptance criteria (new AC IDs — **approved by user 2026-12-18**):
  - **AC-TAP-CALLBACK-BUDGET:** p99 main-thread tap-callback duration < 1 ms (os_signpost / LogStore phase timestamps).
  - **AC-E2E-DECISION-BUDGET:** p95 enqueue → raise-issued < 50 ms via synthetic click storm (`CGEventPost`, ~1000 events), manual macOS run (CI stays Linux-headless).
  - **AC-HANG-RESILIENCE:** with a SIGSTOP'd hung target app, UI stays responsive and the tap survives; memory stable across the click storm (also validates R8).

## terminal-rule
See workspace rules: verify each step, append `--- DONE ---` marker to shell commands, human sign-off gate before test execution.