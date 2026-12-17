# High-Level Spec: mac-click-through

[STATUS: HIGH-LEVEL SPEC - APPROVED 2026-12-17]

## 1. Business Goals & User Value

Port the behavior of [dainank/apple-click-through](https://github.com/dainank/apple-click-through) (Lua/Hammerspoon) to a **standalone native macOS menu-bar app** with two improvements over upstream:

1. **No external runtime.** Ships as a self-contained `.app` bundle. Users install nothing but the app itself (no Homebrew, no Hammerspoon, no config file editing).
2. **UI-driven exception management.** Apps and policies that misbehave are managed through a settings window, not by editing Lua tables (upstream issue #22: users couldn't find the exclusion config; Steam issue #6 required manual exclusion).

**User value:** Click UI elements inside inactive windows without activating the window first, with the target window raised as needed — while guaranteeing the click itself always lands exactly as the OS would deliver it, unmodified.

## 2. Core Design Principles (derived from upstream bug history)

### FR-PASS-THROUGH — Clicks pass through, always, structurally
The event tap is **listen-only** (`.listenOnly` mode). The app *observes* `leftMouseDown` events and never modifies, swallows, or re-injects them. Window raising is performed separately via the Accessibility API (`AXRaiseAction`). This makes the upstream classes of bugs impossible by construction:
- #27 (dropdown selection also clicked the button behind it)
- #13 (Finder clicks transferred to background window)
- #12 (menu bar clicks ruined)
- #3 (modal windows unresponsive)

Upstream's handler returns `false` on every path today, but its default-tap architecture means a future bug *could* swallow an event. We remove that failure mode entirely.

### FR-READ-ONLY-AX — Read-only Accessibility
Never write `AXFocused` (or any AX attribute) on user-facing elements. Upstream issue #8: programmatic focus writes flipped macOS into Full Keyboard Access system-wide (Evernote + PDF case); persists across reboots of the setting. Window raising uses `AXRaiseAction` only.

### FR-DEFENSIVE-DEFAULTS — Known-problem defaults
Ship with defensive defaults covering the documented upstream problem cases, all overridable via UI:
- Fullscreen frontmost app → skip (upstream #18)
- Dialog windows (`AXDialog` subrole) → skip (upstream #3)
- Menu elements/roles → skip (upstream #12)
- Windows covered by popup/menu layers (CGWindowList layers 0–101, excluding Dock layer 20) → skip (upstream #27)
- Special window titles (e.g. "Sharing Indicator") → skip (upstream #2)
- Rapid-click debounce (~50 ms) (upstream #1 Dock flicker)
- Cursor-type skip list (resize cursors, not-allowed, crosshair, etc.)

### FR-SEED-EXCLUSIONS — Seed exclusion list
Default excluded apps seeded from the upstream bug catalog: **Steam** (`com.valvesoftware.steam`) as a known-bad example. Users add/remove via UI.

### NFR-LOW-LATENCY — Negligible input latency (game-safe)
- Listen-only tap: events are delivered to target apps independently of our callback, so the callback can never add latency to a click (unlike upstream's default-tap + synchronous Lua handler, which is why upstream needs a watchdog).
- The tap callback performs **only O(1) work**: enqueue the event's location/timestamp and return (~microseconds). All policy evaluation, AX queries (`AXUIElementCopyElementAtPosition` can block on a hung target app), and window raising run on a serial background queue.
- Stale enqueued events (older than the debounce window, or superseded) are dropped without processing.
- Master Disable (UC-EXCEPTION-UI) removes the tap entirely — zero callbacks while disabled.
- Handler enqueue time is logged (DEBUG) so regressions are observable; target: callback < 100 µs, no measurable click latency in games.

### FR-LOG-DECISION-FORMAT — Every click decision is self-describing in the log
Each click decision produces one log line (in-app ring and file log) containing:
- Target **app name** (best-effort resolution) **and bundle ID**
- Raise-target **window ID + pid**
- Relevant **window state flags**: `fullscreen`, `dialog`, `frontmost`, `covered` (only applicable ones shown)
- The **decision**: `RAISE` (INFO) or `SKIP <reason>` (DEBUG); no-target clicks log `no-target`

Rationale: diagnosing "why didn't my click raise window X?" must not require code reading or debugging — the log alone answers it. Referenced by the Engine decision-logging contract in spec-code.md.

### FR-ALL-BUTTONS — Capture every mouse button, toggleable
The tap observes mouse-down events for **all mouse buttons** (left, right, other/auxiliary), not just left — user-directed correction of the initial left-only assumption. Toggleable in Settings (`captureAllMouseButtons`, default **on**): when off, non-left clicks are ignored by the policy chain (`.skip(.buttonNotCaptured)`); the tap itself always listens to all buttons so toggling never recreates the tap. Scroll wheels and drags remain untouched (backlog).

## 3. Core Workflows

### UC-FIRST-LAUNCH — First launch
1. User opens the `.app`.
2. App detects missing Accessibility/Input Monitoring permission → shows onboarding window with a direct link to System Settings (and prompts on each launch until granted).
3. Once granted, tap starts; menu-bar item appears with enable/disable toggle.

### UC-NORMAL-CLICK — Normal operation
1. User left-clicks inside an inactive window.
2. Listen-only tap observes the event at its screen position.
3. App applies the policy chain (fullscreen → debounce → cursor type → exclusions → covered/window checks).
4. If the target window is not frontmost: raise it (`AXRaiseAction`). The click proceeds untouched throughout.

### UC-EXCEPTION-UI — Managing exceptions & quick disable via UI
1. User opens the menu-bar dropdown: shows live status (running / paused / needs permission) and a **master Disable/Enable toggle** — one click pauses click-through entirely (e.g. before playing a game), one click resumes. State persists across relaunches.
2. User opens Settings from the menu-bar item.
3. **Excluded apps list:** add by pasting a bundle ID, or "add frontmost app" capture; remove/toggle entries. Edits are made on a draft; **Save** commits them (applied immediately to the running engine, no reload), **Cancel** discards.
4. **Policy toggles:** fullscreen skip, dialog skip, cursor-type skip, debounce on/off, logging on/off.
5. **Log view:** in-app scrolling log (replaces `tail -f ~/Library/Logs/...`); content governed by FR-LOG-DECISION-FORMAT.

### UC-RESILIENCE — Resilience
- Tap watchdog: if macOS disables the tap (`CGEventTapDisabledByTimeout` / user-input timeout), re-enable automatically (upstream's 5s watchdog).
- Health state surfaced in the menu-bar item (running / paused / needs permission).

## 4. Boundary Conditions

- macOS only; target versions: current stable (macOS 14+) — upstream tested on 27/28 betas; we target what we can verify.
- Requires user-granted Accessibility + Input Monitoring permissions (unavoidable on modern macOS for any click interception).
- All mouse buttons captured (FR-ALL-BUTTONS, toggleable; left/right/other down events). Scroll and drags untouched.
- Multi-monitor, multi-Space behavior must match upstream (raise works across Spaces as the OS allows).
- No kernel extensions, no screen recording required.

## 5. Out of Scope / Backlog

- [ ] Porting upstream's exact Lua module structure (irrelevant for Swift)
- [x] ~~Right-click interception~~ — now in scope per FR-ALL-BUTTONS (user-directed, 2026-12-17)
- [ ] Scroll / drag interception (buttons covered by FR-ALL-BUTTONS; wheel/drags still deferred)
- [ ] Per-window (vs per-app) exclusion granularity
- [ ] Auto-update mechanism
- [ ] Code signing / notarization pipeline (build unsigned for personal use initially)
- [ ] Internationalization
- [ ] Windows/Linux equivalents
- [ ] Upstream bug #4 (clicking inside a text box in a non-focused window is buggy) — investigate during port; do not fix beyond parity
- [ ] Revisit whether `AXRaiseAction` alone is sufficient vs needing `NSRunningApplication.activate` on newer macOS versions (validate on device)
- [ ] TCC-free fallback mode (polling + CGWindowList + app activation) — degraded behavior, only if TCC grants unavailable

## 6. Open Questions (for sign-off)

1. **App shape:** menu-bar-only app (no Dock icon) — confirmed preference?
2. **UI framework:** SwiftUI settings window (native, no dependencies) — acceptable?
3. **Logging:** in-app log view only, or also keep a file log for debugging?
4. **Distribution:** unsigned local build + manual copy to /Applications, or do you want a signed/notarized build path in scope later?

## 7. Execution Context Log
- [2026-12-17] Initial high-level spec drafted (Status: HIGH-LEVEL SPEC - NOT APPROVED). Reference implementation cloned to `.reference-apple-click-through/` for study. Upstream issue catalog (#1, #2, #3, #6, #8, #12, #13, #18, #22, #27) incorporated into design principles FR-PASS-THROUGH, FR-READ-ONLY-AX, FR-DEFENSIVE-DEFAULTS, FR-SEED-EXCLUSIONS.
- [2026-12-17] User feedback: added explicit master Disable/Enable toggle in menu-bar dropdown (UC-EXCEPTION-UI) for quick pausing during games; state persists across relaunches.
- [2026-12-17] User feedback: added NFR-LOW-LATENCY performance requirement — listen-only tap + O(1) callback with background processing, to keep click latency negligible during games.
- [2026-12-17] TCC discussion: full feature requires Input Monitoring + Accessibility (no public API bypass); TCC-free fallback added to backlog. User has admin rights on work Mac for granting. **High-level spec approved — proceeding to code-level spec.**
- [2026-12-17] User-directed: decision-log content requirement added as standalone FR-LOG-DECISION-FORMAT; UC-EXCEPTION-UI (Log view) references it. Implemented in Engine (EngineController.describe).
- [2026-12-17] User correction: left-click-only was an unjustified assumption. Added FR-ALL-BUTTONS: capture all mouse buttons (left/right/other down), toggleable via `captureAllMouseButtons` (default on); Boundary Conditions and backlog updated (right-click promoted out of backlog; scroll/drags remain deferred).
- [2026-12-17] Requirements renumbered to stable semantic IDs (PR-*, WF-*) per user request.
- [2026-12-17] User feedback: Settings uses draft-then-commit (Save/Cancel) instead of live-save; UC-EXCEPTION-UI (Excluded apps list) updated.
- [2026-12-17] Reference-convention cleanup (user-directed): positional references ("step N", bare "§N", plan "S1x") replaced with stable requirement IDs or named sections; changelog sub-point references named. Prefix vocabulary standardized to FR/NFR/UC/AC (de-facto requirements-engineering convention). Code-side sweep logged in spec-code.md.