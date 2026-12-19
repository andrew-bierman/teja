# Teja Roadmap

Teja aims to be a fast, native macOS window tiler built on Hammerspoon and SwiftUI that works cleanly alongside macOS Spaces, native snaps, and existing launcher workflows.

## Shipped

### v0.1.0 — Core Tiling & Native Settings
- Dynamic split-tree tiler in Lua (`layout.lua`, `runtime.lua`, `rules.lua`, `session.lua`)
- Native SwiftUI `Teja Settings.app`, custom icon generator (`TejaIcon.swift`), and `bin/teja` CLI
- Drag-to-swap/split, shared-edge resize, native snap reservation, and 1-click title float rules

### v0.2.0 — Smart Defaults & Distribution Baseline
- Opt-out tiling by default (`tileAllApps = true`) with built-in utility/meeting float rules
- Two-mode **Settings → Float Rules** UI (**Tile all apps** vs **Only chosen apps**) and app picker
- Single-source `VERSION` metadata, Homebrew tap formula (`andrew-bierman/tap/teja`), and GitHub Actions macOS CI + E2E suites

### v0.3.0 — Desktop Moves, Presets & Cheatsheet HUD
- Send windows to previous, next, or new Desktop (`hs.spaces`) via hotkeys, menu bar, and CLI
- Searchable floating shortcuts cheatsheet HUD (`TejaSettings --cheatsheet`)
- **Hyprland (`h/j/k/l`)** shortcut preset and **Reset to Defaults**

### v0.4.0 — Omarchy Preset, Snaps & Live Hammerspoon Fixes (Current Release Prep)
- **Omarchy** shortcuts preset alongside **Default (Arrows)** and **Hyprland (`h/j/k/l`)**
- Half-screen / maximize / center window snap shortcuts, **Move window to next display**, and direct Desktop 1–5 switch/send actions + CLI commands (`teja snap`, `teja goto`, `teja space 1..5`, `teja display-next`)
- Real SwiftUI-rendered screenshots via `TejaSettings --render-demo`
- Clarified **Remove** action in Float Rules and fixed subscribed `hs.window.filter` tracking (`tracked(window)`) so swap and float work reliably in real Hammerspoon

## Next

### Release Automation & Homebrew Tap Sync ([#1](https://github.com/andrew-bierman/teja/issues/1))
- Cut and publish tagged GitHub Releases (`v0.4.0`+) from `VERSION` and `CHANGELOG.md`
- Add release automation that updates `Formula/teja.rb` in `andrew-bierman/homebrew-tap` automatically when a new release tag is published

### Launcher & CLI Ergonomics
- Expand `integrations/tinycast` scripts to cover new `snap`, `goto`, `space`, `display-next`, and `cheatsheet` actions
- Keep `bin/teja --help`, cheatsheet HUD entries, and README shortcuts aligned automatically in tests

### Multi-Display & Spaces Reliability
- Expand live macOS E2E coverage (`e2e-live.sh`) for snap reservation, float toggle, and Desktop moves
- Improve multi-display retile stability across display sleep/wake and hot-plug transitions
