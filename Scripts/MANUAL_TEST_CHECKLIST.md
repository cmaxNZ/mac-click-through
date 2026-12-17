# MANUAL_TEST_CHECKLIST — mac-click-through

Run once on a Mac after installing the CI-built `.app`. One pass, top to bottom.
Each item: do the action, verify the expected result, tick the box.
Reference: spec-high.md (FR-*/NFR-*/UC-*/AC-*), spec-code.md (Policy Chain).

## 0. Install & first launch

- [ ] Unzip `MacClickThrough-<version>.zip`, drag `MacClickThrough.app` to Applications
- [ ] First launch: if Gatekeeper warns "unidentified developer" → right-click → **Open** (one-time; expected for ad-hoc signing)
- [ ] Onboarding window appears automatically (no Accessibility permission yet)
- [ ] "Open System Settings" button opens Privacy → Accessibility pane; grant **Click Through**
- [ ] Grant **Input Monitoring** as well when prompted (second pane)
- [ ] After granting: menu-bar icon appears; status reads running
- [ ] Relaunch app: onboarding does NOT reappear; state persists

## 1. Core behavior (UC-NORMAL-CLICK)

- [ ] Open two windows of different apps (e.g. TextEdit + Safari), Safari in back
- [ ] Click a UI element inside the back window → window raises/focuses; the click itself lands normally on the element (no double-activation, no swallowed click)
- [ ] Click inside the already-frontmost window → nothing changes (no flicker, no re-raise) — `SKIP already-focused`
- [ ] Click desktop / no window under cursor → nothing happens — `SKIP no-target`

## 2. Pass-through guarantees (FR-PASS-THROUGH — the click is never modified)

- [ ] Open a dropdown/menu in an app (e.g. Safari's bookmarks menu over another window) and select an item → **only** the menu item is activated; the window/button *behind* the dropdown is NOT clicked (upstream #27 regression)
- [ ] Open a modal dialog in app A while app B is frontmost → dialog behaves normally, app B is not stolen (upstream #3)
- [ ] Click the menu bar (any menu) → menus open normally, no ruined clicks (upstream #12)
- [ ] Drag a window by its title bar while another app is frontmost → window drags/resizes normally; no raise-on-resize-cursor misbehavior

## 3. Policy toggles & settings (UC-EXCEPTION-UI)

- [ ] Settings → General: toggle each policy off/on (fullscreen, dialogs, menus, cursors, special titles) → change takes effect only after **Save**; **Cancel** discards
- [ ] Debounce slider: set to 500 ms, Save, click two windows rapidly → second click ignored; set back to 50 ms
- [ ] Capture-all-buttons OFF, Save → right-click in a background window does NOT raise it; left-click still does (FR-ALL-BUTTONS)
- [ ] Capture-all-buttons ON, Save → right-click in a background window raises it
- [ ] Excluded apps: add frontmost app via "Add Frontmost" (e.g. the app you're testing from), Save → clicking into that app's background windows no longer raises them; Remove restores behavior
- [ ] Launch at login: enable, Save → app appears in System Settings → General → Login Items; disable to clean up

## 4. Fullscreen & cursor rules

- [ ] Enter fullscreen in one app (e.g. Safari ⛶) → clicks in background windows do NOT raise anything (upstream #18); exit fullscreen → raising resumes
- [ ] Hover a resize cursor on a window edge, click → no raise (`SKIP cursor`)

## 5. Master toggle & resilience (UC-RESILIENCE)

- [ ] Menu bar → Disable → status shows paused; clicks in background windows do nothing; re-enable → behavior resumes
- [ ] Quit and relaunch while disabled → stays disabled (persistence)
- [ ] (Optional) Trigger tap disable: run a heavy app that starves the event loop; verify the watchdog re-enables the tap without relaunch (check log for re-enable entry)

## 6. Logging (FR-LOG-DECISION-FORMAT)

- [ ] Settings → Log tab shows live entries while clicking around
- [ ] Each RAISE/SKIP line contains: target app name, bundle ID, window ID/pid, state flags, and the decision (e.g. `RAISE Safari [com.apple.Safari] win=101 pid=42`)
- [ ] Enable file logging, Save → `~/Library/Logs/mac-click-through/main.log` receives the same lines; disabling stops writes

## 7. Sign-off

- [ ] All of the above pass → mark the manual-validation task `[x]` in plan.md, proceed to spec finalization
- [ ] Any failure → record the step number + log line, file on `develop` as a fix, re-test only the failed section