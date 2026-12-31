# Changelog

All notable changes to Teja are documented in this file.

## v0.7.1 - 2026-12-30

First published release with the Tinycast super menu (v0.7.0 was tagged but not released).

### Fixed
- Tinycast restarts only after a real change, and `teja tinycast off` now removes Teja's commands.
- Safer Tinycast writes: back up before changing, stricter matching of old script imports, one sync at a time.

## v0.7.0 - 2026-12-30

### Added
- **Tinycast as super menu:** `teja tinycast on|off|sync` manages Tinycast custom commands for every Teja action, with the current key binding in each command name (Tinycast has no subtitle for custom commands). Managed entries use stable UUIDs, keep user toggles/icons, and resync on load and after shortcut changes; Tinycast restarts only when the list actually changes. Tinycast storage is not a public API, so the merge runs in JXA and backs up the previous value.
- **Shortcut presets from Tinycast:** `preset_default`, `preset_omarchy` and `preset_hyprland` actions apply the same mappings as the Settings app, unbound by default.
- **Expanded Tinycast launcher pack:** Added 21 Raycast/Tinycast script commands in `integrations/tinycast/` covering `snap` (`left`, `right`, `up`, `down`, `maximize`, `center`), `goto` (`1`–`5`), `space` (`1`–`5`, `new`, `prev`, `next`), `display-next`, and `cheatsheet`, plus scripts for pause-all/resume-all, presets, reload and `teja tinycast` itself.
- **Cross-surface alignment test:** Added `tests/cli_alignment.lua` (pure Lua/LuaJIT, no Hammerspoon required) to verify alignment across `bin/teja`, `runtime.lua`, `TejaSettings.swift` presets/cheatsheet metadata, `README.md` shortcuts/CLI docs, and `integrations/tinycast/*.sh` scripts.
- **Architecture documentation:** Added `docs/ARCHITECTURE.md` detailing the module map, tiling/IPC data flows, persistence keys, and extension points.

### Changed
- **CLI help & error ergonomics:** Improved `bin/teja --help` layout, added per-command help (`teja help <command>` / `teja <command> --help`), and added actionable non-zero error diagnostics with typo and alias suggestions for unknown commands or invalid targets.

## v0.6.0 - 2026-12-30

### Added
- **Pause tiling per Desktop:** Each macOS Desktop (Space) can be paused on its own. Windows there stay where they are and move freely while other Desktops and displays keep tiling; resuming tiles them again. Paused Desktops are remembered across Hammerspoon reloads and restarts.
- The menu bar shows **Paused** while the Desktop in use is paused.
- **Pause all Desktops** in **Teja → More**, and `teja pause all`, `teja resume all` and `teja toggle-pause all`.

### Changed
- `⌃⌥⇧P`, the menu item, `teja pause|resume|toggle-pause` and the Tinycast commands now act on the current Desktop instead of all of them.

## v0.5.0 - 2026-12-30

### Added
- **Automatic updates:** `teja autoupdate on` installs Teja, Lua included, as `~/Applications/Teja Settings.app` and keeps it current from GitHub releases with Sparkle. Hammerspoon reloads once an update is in place, keeping your layouts. Run it once; `teja autoupdate off` or **Teja → More → Install updates automatically** stops the checks.
- **Check for Updates…** in **Teja → More**.
- Releases now ship a universal app zip and a signed `appcast.xml`.

## v0.4.2 - 2026-12-30

### Fixed
- **Full-screen apps:** Teja no longer moves, resizes or counts full-screen windows. Entering full screen used to mark the window as manually placed, so it stayed floating after you left full screen, and snap, float, move-to-display and send-to-Desktop shortcuts acted on full-screen windows.
- **Borderless full screen:** Windows that cover the whole display without macOS full screen (games, non-native full screen) are left alone too.
- **Exiting full screen:** Teja waits a second for the macOS animation before it lays out windows again, and it does not tile on a full-screen Space.

## v0.4.1 - 2026-12-29

### Added
- **`teja-doctor` and `teja-uninstall`:** An install health check with a [troubleshooting guide](docs/TROUBLESHOOTING.md), and a safe uninstaller for the loader line, CLI link and saved settings.
- **Tinycast with Homebrew:** Documented where the installed script commands live (`$(brew --prefix teja)/libexec/integrations/tinycast`).

### Fixed
- **Homebrew install on macOS 27:** `Teja Settings.app` failed to compile with the Command Line Tools SDK, which lacks the plugin for the SwiftUI `@State` macro.
- **Headless installs:** `build-settings.sh` signs ad-hoc when the signing identity it found cannot be used, such as with a locked keychain.
- CI now compiles the app against the macOS 27 Command Line Tools and Xcode.

## v0.4.0 - 2026-12-19

### Added
- **Omarchy shortcuts preset:** Added a 1-click **Omarchy** preset in **Settings → Shortcuts** (including `⌥1`–`⌥5` Desktop switching, `⌥⇧1`–`⌥⇧5` send to Desktop, `⌥F` maximize, `⌥T` float, `⌥J` split toggle, `⌥K` cheatsheet, and `⌥⇧M` next display).
- **Window snap & display shortcuts:** Added half-screen snap, maximize, and center shortcuts (`⌃⌥ + Arrow`, `⌃⌥↩`, `⌃⌥C`), **Move window to next display** (`⌃⌥⇧M`), and matching `teja snap {left|right|up|down|maximize|center}` and `teja display-next` CLI commands.
- **Direct Desktop 1–5 switching & sending:** Added `⌥⇧1`–`⌥⇧5` to send windows to Desktop 1–5, configurable Desktop 1–5 switch shortcuts, and `teja space {1..5}` / `teja goto {1..5}` CLI commands.
- **Real SwiftUI screenshots:** Added `TejaSettings --render-demo` and updated `build-screenshots.sh` to generate real SwiftUI screenshots (`assets/teja-hero.jpg`, `assets/teja-settings.jpg`).

### Changed
- **Float Rules app list:** Clarified the per-app action button in **Settings → Float Rules** to **Remove** with a descriptive tooltip (`Stop ignoring <App> and tile it` / `Stop tiling <App>`).

### Fixed
- **Swap & float in real Hammerspoon:** Replaced `filter:isWindowAllowed(window)` (which always returns `false` on subscribed Hammerspoon window filters) with `tracked(window)` backed by `filter:getWindows()` so swap, directional swap, and float work reliably in live Hammerspoon; updated `test.lua` and `e2e.lua` mocks to match real Hammerspoon behavior.

## v0.3.0 - 2026-12-18

### Added
- **Send window to Desktop / new Desktop:** Added shortcuts (`⌃⌥⇧N` for new Desktop, `⌃⌥⌘←` / `⌃⌥⌘→` for previous / next Desktop), menu bar item, and `teja space {new|prev|next}` CLI commands powered by `hs.spaces`.
- **Omarchy-style Shortcuts Cheatsheet HUD:** Added `⌃⌥⇧K`, menu bar **Shortcuts cheatsheet**, and `teja cheatsheet` to open a searchable floating keybindings HUD (`TejaSettings --cheatsheet`) with `Esc` to dismiss.
- **Hyprland (`h/j/k/l`) shortcut preset:** Added 1-click **Default (Arrows)** and **Hyprland (h/j/k/l)** preset buttons in **Settings → Shortcuts**.
- **Reset to Defaults:** Added **Reset to Defaults** (with confirmation) in **Teja Settings.app** and the fallback menu to restore default preferences, shortcuts, and float rules.

### Fixed
- Menu bar per-app float status now uses `appEnabled(bundle)` so opt-out mode reflects the active tiling state.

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
