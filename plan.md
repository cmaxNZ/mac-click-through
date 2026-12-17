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

## terminal-rule
See workspace rules: verify each step, append `--- DONE ---` marker to shell commands, human sign-off gate before test execution.