# mac-click-through

Click through to UI elements in inactive macOS windows — without activating them first. A native, standalone menu-bar app requiring no external runtime.

## Status

**WIP — pre-release.** The repository is public for visibility; issues and pull requests are not open yet. Development tracking happens in-repo via spec files.

## What it does

When you click on an element inside a window that isn't frontmost, this app raises that window so the interaction lands where you clicked — while the click itself is delivered by macOS, completely unmodified.

## Inspiration & credit

This project is a native Swift reimplementation, modeled on [dainank/apple-click-through](https://github.com/dainank/apple-click-through) (Lua/Hammerspoon) by Dainank — thank you for the original idea and for the detailed issue catalog. Our defensive defaults (fullscreen, dialog, menu, covered-window, and debounce skips) and seed exclusions are all derived from that project's documented bug reports (#1, #2, #3, #6, #8, #12, #13, #18, #22, #27).

## Repository policy

- **No external pull requests.** This repository is maintained solely by its owner; contribution requests will not be accepted.
- **Issues are disabled until release.** Once released, bug reports via GitHub Issues are welcome.
- Behavior is governed by two spec documents in this repo: `spec-high.md` (approved goals/principles) and `spec-code.md` (contracts and test plan).

## Requirements

- macOS (Apple Silicon or Intel)
- Built from source on macOS via `Scripts/build_app.sh` (no CI; see `spec-code.md` §8)

## License

MIT — see `LICENSE`.