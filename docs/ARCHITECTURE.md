# Teja Architecture

Teja is a dynamic macOS window tiler built on [Hammerspoon](https://www.hammerspoon.org/) (Lua) and a native SwiftUI helper app (`Teja Settings.app`). It works directly with native macOS Spaces/Desktops, respects macOS screen-edge snaps and external window managers (Tinycast, Rectangle, Window menu), and requires neither SIP changes nor a replacement window server.

## Module Map

| Component | Path | Responsibility |
| --- | --- | --- |
| Entrypoint | `init.lua` | Resolves the checkout directory via `debug.getinfo` and loads `runtime.lua` from `~/.hammerspoon/init.lua`. |
| Runtime Coordinator | `runtime.lua` | Owns Hammerspoon lifecycle: `hs.window.filter` subscriptions, debounced `reflow()`, pointer drag & drop preview (`hs.eventtap` + `hs.canvas`), shared-edge resize, native snap / external placement reservation, `hs.spaces` Desktop moves, multi-display handling, menubar UI, diagnostics ring buffer, and `hs.urlevent` IPC. |
| Layout Engine | `layout.lua` | Pure Lua geometry and binary split-tree math (no `hs` dependency; self-testing via `luajit layout.lua`): master-stack `slots`/`layout`, split trees (`defaultTree`, `mapTiles`, `divide`, `treeFrames`, `resizeTree`), drop hit-testing (`inside`, `dropRegion`), directional focus scoring (`directionScore`), native snap detection (`nativeSnap`), reserved-area subtraction (`freeRegions`, `regionFrames`), and minimum-size fitting (`fits`, `largerSlot`, `fitTree`). |
| Exclusion Rules | `rules.lua` | Pure window filtering predicates (`exclusion`): app opt-in/opt-out, standard window check, case-insensitive title substring rules, empty-title settle wait, and opening-size popup thresholds (self-testing via `luajit rules.lua`). |
| Session Snapshot | `session.lua` | Serializes and restores layout trees, split ratios, tile order, float flags, snap reservations, and pause state across `hs.reload()` within the same Hammerspoon `processID` (self-testing via `luajit session.lua`). |
| Settings & Hotkeys Bridge | `settings.lua` | Parses shortcut chords (`parseBinding`), binds and migrates `hs.hotkey` handles (`bindAll`), renders the fallback Hammerspoon menubar Quick Settings menu, validates returned JSON payloads, and manages `hs.task` lifecycles for `Teja Settings.app` (Settings window and `--cheatsheet` HUD). |
| Native Settings & HUD App | `TejaSettings.swift`, `Settings-Info.plist`, `build-settings.sh` | Single-file SwiftUI accessory app (`LSUIElement = true`) providing the tabbed Settings window (Layout, Shortcuts with Default / Omarchy / Hyprland presets, Float Rules with `NSOpenPanel` `.app` picker), searchable Shortcuts Cheatsheet HUD (`--cheatsheet`), JSON round-trip self-check (`--check`), and SwiftUI demo screenshot renderer (`--render-demo`). |
| App Icon Generator | `TejaIcon.swift`, `build-icon.sh` | Generates the foreground mark (`assets/teja-mark.png`), app icon (`assets/teja-icon.png`), and `.icns` resource bundled into `.build/Teja Settings.app`. |
| CLI | `bin/teja` | POSIX `/bin/sh` CLI resolving `VERSION` across symlinks, offering structured `--help` / per-command help and typo-aware error suggestions, and dispatching actions to Hammerspoon via `hammerspoon://teja-action`. |
| Tinycast / Raycast Scripts | `integrations/tinycast/*.sh` | Raycast-schema shell commands (`@raycast.schemaVersion 1`, `mode silent`) exposing every tiling action as searchable launcher commands via the same `hammerspoon://teja-action` URL scheme. |
| Installer | `install.sh` | Idempotently builds and signs `Teja Settings.app`, symlinks `~/.local/bin/teja`, and appends `dofile(".../init.lua")` to `~/.hammerspoon/init.lua`. |
| Verification Suites | `test.lua`, `tests/cli_alignment.lua`, `e2e.lua`, `e2e-live.sh` | Mocked runtime integration tests (`test.lua`), pure cross-surface alignment checks (`tests/cli_alignment.lua`), runtime + compiled `TejaSettings --check` + CLI tests (`e2e.lua`), and live macOS UI verification (`e2e-live.sh`). |

## System Overview

```mermaid
flowchart LR
    User["Keyboard Hotkeys / Drag / Menubar"] --> Runtime["runtime.lua (Hammerspoon)"]
    CLI["bin/teja"] -- "open -g hammerspoon://teja-action" --> IPC["hs.urlevent"]
    Tinycast["integrations/tinycast/*.sh"] -- "open -g hammerspoon://teja-action" --> IPC
    IPC --> Runtime

    Runtime --> Layout["layout.lua (split trees & geometry)"]
    Runtime --> Rules["rules.lua (app/title/popup rules)"]
    Runtime --> Session["session.lua (reload state)"]
    Runtime --> SettingsLua["settings.lua (hotkeys & hs.task)"]

    SettingsLua <-- "JSON over stdin / stdout (hs.task)" --> SwiftApp["TejaSettings.swift (Settings & --cheatsheet HUD)"]
    Runtime --> MacOS["macOS Accessibility / hs.spaces / hs.screen"]
    Runtime --> Store["hs.settings (teja.*)"]
```

## Core Data Flows

### 1. Window Admission & Reflow Loop

1. **App scoping (`isGuiApp` override):** At load time, `runtime.lua` wraps `hs.window.filter.isGuiApp` so Hammerspoon's window filter only registers eligible regular applications (`kind() == 1` when `tileAllApps = true`, excluding `defaultFloatedApps` and overridden apps) instead of scanning every background process over Accessibility.
2. **Event coalescing:** `hs.window.filter` subscribes to `windowsChanged` and `windowTitleChanged`, and `hs.screen.watcher` watches display changes. Events trigger `schedule()`, which debounces for `250 ms` before running `reflow()`. A separate unscoped `lifetime` filter listens to `windowDestroyed` across all Desktops so closed window IDs are purged from `trees`, `placed`, `floated`, and `placementTimers`.
3. **Grace period & filtering:** For each window returned by `filter:getWindows(sortByCreated)`, `reflow()` checks `Rules.exclusion()` (app enabled, `isStandard()`, title phrases, opening popup size). Newly seen windows whose app has title or popup rules wait up to `preferences.titleDelay` (`650 ms` default) before admission so transient titles settle.
4. **Reserved space subtraction:** Floated windows marked as macOS snaps or external placements (`snappedSides[id]`) whose frame has not drifted are collected per display. When `retileNativeSnap` is enabled, `Layout.freeRegions()` carves those rectangles (plus `gap`) out of the padded display frame.
5. **Tree reconciliation & placement:** Each `(screenID:spaceID)` Desktop maintains a canonical binary split tree (`trees[key]`). `reflow()` prunes absent windows while preserving ratios, inserts newly admitted windows by splitting the most recently ordered visible tile along its longer axis, computes rectangles via `Layout.treeFrames()` (or `Layout.regionFrames()` when multiple free regions exist), and applies `window:setFrame()` while recording `selfMovedAt[id]`.
6. **Minimum-size feedback:** If macOS/the app returns a frame more than `8 pt` larger than requested, `runtime.lua` records `minimumSizes[id]` and attempts recovery in order:
   - `Layout.largerSlot()` swaps with an existing tile that fits both windows (`fitOversize`).
   - `Layout.fitTree()` searches for a ratio-adjusted binary tree satisfying known minimums (bounded to 64 attempts so crowded desktops cannot stall the event loop).
   - Falls back to marking `floated[id] = "minimum"` when `floatOversize` is enabled so remaining tiles reclaim the screen.

### 2. Pointer Drag, Shared-Edge Resize, Native Snaps & External Placement

- **Active drag (`hs.eventtap`):** While the left mouse button is held, `previewTap` throttles drag tracking (~30 Hz), suppresses drop previews when resizing a tile, and renders a floating `hs.canvas` highlight over the target swap zone (center) or split half (edge zones via `Layout.dropRegion()`).
- **Release (`finishMove`):** On `leftMouseUp`, Teja delays `50 ms` normally or `550 ms` (`settlingSnap`) when released near a screen edge so macOS native snap animations finish first. `finishMove()` then resolves in priority order:
  1. Native snap (`Layout.nativeSnap`) → reserve side and retile around it.
  2. Shared-edge resize (`Layout.resizeTree`) → update split tree ratios and reflow neighbors.
  3. Drop onto another tile → split edge (`splitDrop`) or swap (`swapOrder` / `exchangeFrames`).
  4. Manual drop elsewhere → float (`autoFloatManual`) or snap back to tile.
- **Non-drag external placement (`honorPlacement`):** When `windowMoved` fires with no recent pointer drag (`> 1 s`) and outside the `selfMovedAt` grace window (`animationMs + 350 ms`), Teja debounces per window (`150 ms` in `placementTimers[id]`) so move+resize pairs from Tinycast, Rectangle, or the macOS Window menu land together before reserving the frame and retiling remaining windows around it.
- **Subscribed filter caveat (`tracked(window)`):** In Hammerspoon, `filter:isWindowAllowed(window)` returns `false` once a window filter has subscribers. `runtime.lua` therefore checks membership via `tracked(window)` over `filter:getWindows()`.

### 3. CLI & Launcher ↔ Hammerspoon IPC

Both `bin/teja` and `integrations/tinycast/*.sh` communicate with Hammerspoon using macOS URL events (without foregrounding Hammerspoon via `/usr/bin/open -g`):

```text
hammerspoon://teja-action?action=<action_id>
hammerspoon://teja-settings
```

`runtime.lua` binds `hs.urlevent.bind("teja-action", ...)` to `commandActions`, which exposes every shortcut action plus CLI/launcher control actions:

| Category | CLI Syntax (`bin/teja`) | IPC `action` ID | Tinycast Script(s) |
| --- | --- | --- | --- |
| Focus | `teja focus {left\|right\|up\|down}` | `focus_left`, `focus_right`, `focus_up`, `focus_down` | `focus-{left,right,up,down}.sh` |
| Swap | `teja swap [left\|right\|up\|down]` | `swap`, `swap_left`, `swap_right`, `swap_up`, `swap_down` | `swap.sh`, `swap-{left,right,up,down}.sh` |
| Snap | `teja snap {left\|right\|up\|down\|maximize\|center}` | `snap_left`, `snap_right`, `snap_up`, `snap_down`, `snap_maximize`, `snap_center` | `snap-{left,right,up,down,maximize,center}.sh` |
| Send to Desktop | `teja space {1..5\|new\|prev\|next}` | `space_1`..`space_5`, `space_new`, `space_prev`, `space_next` | `space-{1..5,new,prev,next}.sh` |
| Switch Desktop | `teja goto {1..5}` | `goto_space_1`..`goto_space_5` | `goto-{1..5}.sh` |
| Display | `teja display-next` | `display_next` | `display-next.sh` |
| Tiling Control | `teja float`, `retile`, `split`, `pause`, `resume`, `toggle-pause` | `float`, `retile`, `split`, `pause_on`, `resume`, `pause` | `float.sh`, `retile.sh`, `split.sh`, `pause-on.sh`, `resume.sh`, `pause.sh` |
| UI & Lifecycle | `teja settings`, `cheatsheet`, `reload` | `settings`, `cheatsheet`, `reload` | `settings.sh`, `cheatsheet.sh` (`reload` is CLI-only) |

### 4. Hammerspoon ↔ `Teja Settings.app` JSON stdio IPC

`settings.lua` avoids persistent daemons or sockets by launching `.build/Teja Settings.app/Contents/MacOS/TejaSettings` on demand via `hs.task` with single-line JSON over stdin/stdout:

- **Settings mode (default):**
  - **Input (stdin):** `{ preferences, shortcuts, rules, focusedStatus, focusedApp, focusedTitle, defaults, resetDefaults }`.
  - **Output (stdout on Apply):** Updated `Settings` JSON object (Cancel writes nothing and exits `0`).
  - **Validation & apply:** `settings.lua` validates numeric bounds, hex color syntax, booleans, and shortcut chords (`bindAll(updated, true)` rejects invalid/duplicate chords before mutating state). Persists changed keys to `hs.settings`, updates rules via `updateRules()`, and schedules `hs.reload()` whenever `tileAllApps` flips or a new app becomes tiled so `hs.window.filter` registers it.
  - **Fallback:** If the compiled Swift helper is missing, `openSettings()` opens a native Hammerspoon popup menu (`menuItems()`).
- **Cheatsheet HUD mode (`--cheatsheet`):**
  - **Input (stdin):** `{ shortcuts: [{ id, label, chord }, ...] }`.
  - **Toggle & race guard:** Calling `openCheatsheet()` while `cheatsheetTask` is running calls `terminate()`. Because `terminate()` invokes the exit callback asynchronously, both `task` and `cheatsheetTask` compare identity (`if cheatsheetTask == launched`) so a stale exit callback never clears a newly launched instance.
- **Verification & demo modes:**
  - `--check` decodes and re-encodes stdin JSON to stdout and exits `0` (used by `e2e.lua` to verify schema compatibility).
  - `--render-demo <dir>` renders live SwiftUI views offscreen into `assets/teja-hero.jpg` and `assets/teja-settings.jpg`.

### 5. Reload Persistence

`hs.shutdownCallback` in `runtime.lua` calls `Session.capture()` and stores the snapshot under `teja.session` tagged with `hs.processInfo.processID`. On startup, `Session.restore()` loads the snapshot only if the PID matches (ignoring stale snapshots from previous Hammerspoon launches whose window IDs are no longer valid) and immediately clears `teja.session`.

## Persistence (`hs.settings`)

All persistent user configuration lives in Hammerspoon's `hs.settings` store (legacy `tiles.*` keys are automatically migrated on startup):

| Key | Type | Owner | Description |
| --- | --- | --- | --- |
| `teja.preferences` | Table | `runtime.lua`, `settings.lua` | Layout spacing, animation, preview styling, snap/resize/oversize/reload flags, `tileAllApps`, `diagnostics`. |
| `teja.shortcuts` | Map (`id -> chord`) | `settings.lua` | User overrides for registered hotkeys (empty string disables a shortcut). |
| `teja.appOverrides` | Map (`bundleID -> bool`) | `runtime.lua` | Explicit per-app tile (`true`) or float (`false`) overrides. |
| `teja.titleOverrides` | Map (`bundleID -> string[]`) | `runtime.lua` | Case-insensitive title substring float rules per bundle ID. |
| `teja.popupSizes` | Map (`bundleID -> {w, h}`) | `runtime.lua` | Maximum opening dimensions (`w` and `h`) that auto-float small popup windows. |
| `teja.session` | Snapshot table | `runtime.lua`, `session.lua` | Ephemeral reload snapshot (cleared immediately on restore). |

## Extension Points

### Adding a New Action / Command

To add a new action end-to-end and keep every surface aligned:

1. **Runtime (`runtime.lua`):** Implement the handler and add an entry to `actions` (if hotkey-bindable) or `commandActions` (if IPC/CLI-only).
2. **Presets (`TejaSettings.swift`):** Add the action ID and chord to `defaultPreset`, `omarchyPreset`, and `hyprlandPreset` in `SettingsView`.
3. **CLI (`bin/teja`):** Document the command in `usage()`, add `command_usage()`, add dispatch in the main `case` block, and add typo/alias suggestions if helpful.
4. **Tinycast (`integrations/tinycast/`):** Add an executable `.sh` script with `@raycast.schemaVersion 1`, `@raycast.title`, `@raycast.mode silent`, `@raycast.needsConfirmation false`, and `exec /usr/bin/open -g 'hammerspoon://teja-action?action=<id>'`.
5. **Docs (`README.md`):** Update the **Default Shortcuts** table and **CLI & Tinycast** command list.
6. **Verify alignment:** Run `luajit tests/cli_alignment.lua` (fast, pure Lua, no Hammerspoon required) to confirm all five surfaces match with zero drift.

### Adding a Preference

1. Add the key and default value to `defaultPreferences` in `runtime.lua`.
2. Add range/type validation and a Quick Settings menu item in `settings.lua`.
3. Add the `Codable` field to `Preferences`, a control in `SettingsView`, and a sample value in `DemoRenderer` in `TejaSettings.swift`.
4. Update `e2e.lua`'s `--check` JSON payloads to include the new field.

### Adding a Shortcut Preset

Add a new `[String: String]` dictionary on `SettingsView` in `TejaSettings.swift` covering every shortcut ID (no duplicate non-empty chords) and wire a preset button calling `applyShortcutPreset(...)`.

### Adding a Layout Algorithm or Window Rule

- **Layout:** Add pure functions and inline `if not hs then ... end` assertions to `layout.lua`, then invoke them from `runtime.lua`'s `reflow()` or interaction handlers.
- **Rules:** Extend `Rules.exclusion(profile, window)` in `rules.lua` with inline unit assertions, then pass the new field from `runtime.lua`'s `exclusion(window)`.

### Integrating Other Launchers or Status Bars

Any macOS tool (Raycast, Alfred, Keyboard Maestro, SketchyBar, BetterTouchTool, or shell scripts) can drive Teja either by invoking `teja <command>` or by opening `hammerspoon://teja-action?action=<id>` in the background (`open -g`).
