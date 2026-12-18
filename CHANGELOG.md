# Changelog

All notable changes to Teja are documented in this file.

## v0.2.0 - 2026-12-18

### Added
- **Tile all regular apps by default (`tileAllApps = true`):** Automatically tiles regular Dock applications (`kind() == 1`) while keeping background helpers excluded and floating common utilities and meeting apps out of the box (`System Settings`, `Calculator`, `Activity Monitor`, `Finder`, `1Password`, `Microsoft Teams`, `Zoom`, `Granola`, `Wispr Flow`, `Raycast`, `Tinycast`).
- **Settings → Float Rules:** Added a two-mode segmented control (**Tile all apps** vs **Only chosen apps**) with an at-a-glance **Ignored apps** / **Tiled apps** list, quick `Tile` / `Float` toggles, and an **+ Ignore App…** / **+ Tile App…** sheet picker (`NSOpenPanel`) to configure any installed `.app`.
- **Homebrew tap & CLI version:** Added `VERSION` as the single source of truth for `Teja Settings.app` (`CFBundleShortVersionString` / `CFBundleVersion`), `teja --version`, and `andrew-bierman/tap/teja`.
- **CI & E2E suites:** Added GitHub Actions CI (`macos-15`), `e2e.lua` (Lua runtime + compiled `TejaSettings --check` + `bin/teja`), and `e2e-live.sh`.

### Fixed
- `updateRules` in `runtime.lua` now persists newly added app rows from Settings and triggers a reload when switching default modes or enabling new apps.

## v0.1.0 - 2026-12-17

### Added
- Initial open-source release of Teja: Hammerspoon dynamic window tiler + SwiftUI `Teja Settings.app`, drag-to-swap/split, shared-edge resize, native macOS snap / Tinycast external placement reservation, 1-click title float rules, custom app icon generator (`TejaIcon.swift`), and `bin/teja` CLI.
