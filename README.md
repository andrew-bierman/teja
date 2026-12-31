<div align="center">
  <img src="assets/teja-icon.png" alt="Teja icon" width="84" />
  <h1>Teja</h1>
  <p>Dynamic macOS window tiler built on Hammerspoon and SwiftUI.</p>
  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/macOS-Hammerspoon%20%2B%20SwiftUI-orange.svg" alt="macOS Hammerspoon + SwiftUI" />
  </p>
</div>

Teja brings automatic tiling to macOS without replacing Spaces, disabling SIP, or fighting the apps you want left alone. Open **Teja → Settings…** for shortcuts, layout spacing, snap behavior, and float rules.

![Teja tiling layout](assets/teja-hero.jpg)

![Teja Settings](assets/teja-settings.jpg)

## Why Teja

- **Works with native macOS:** Uses standard macOS Desktops/Spaces and plays nicely with native macOS screen-edge snaps, Tinycast, Rectangle, and the Window menu.
- **Smart defaults & 1-click float rules:** Tiles regular apps by default with a built-in float denylist for utilities and meeting apps (System Settings, 1Password, Zoom, Teams, Granola, Wispr Flow, Raycast, Tinycast, Finder), excludes Chrome Google Meet / Zoom Meeting windows out of the box, and lets you switch to opt-in mode, add any `.app`, or float any focused window title in **Settings → Float Rules**.
- **Lightweight and native:** A small Lua engine inside Hammerspoon paired with a native SwiftUI settings window.

## Install

Requires [Hammerspoon](https://www.hammerspoon.org/) and macOS Command Line Tools (`xcode-select --install`).

### Homebrew (recommended)

```sh
brew install andrew-bierman/tap/teja
printf '\ndofile("%s/libexec/init.lua")\n' "$(brew --prefix teja)" >> ~/.hammerspoon/init.lua
```

### From source

```sh
git clone https://github.com/andrew-bierman/teja.git
cd teja
sh install.sh
```

`install.sh` builds and signs `Teja Settings.app`, links `~/.local/bin/teja`, and adds `dofile("/path/to/teja/init.lua")` to `~/.hammerspoon/init.lua` if it is not already there.

Grant Hammerspoon **Accessibility** permission in **System Settings → Privacy & Security → Accessibility**, then launch or reload Hammerspoon (`teja reload`).

### Automatic updates

After installing either way, run this once:

```sh
teja autoupdate on
brew uninstall teja   # only for a Homebrew install
```

It copies Teja, Lua included, to `~/Applications/Teja Settings.app`, replaces the loader line in your Hammerspoon config (saving a backup), links `~/.local/bin/teja`, and checks GitHub releases a minute after Hammerspoon loads and every six hours. [Sparkle](https://sparkle-project.org) verifies each update's signature and replaces the app; Teja then reloads Hammerspoon, keeping your layouts.

Homebrew and git copies never update themselves, and `brew upgrade` never touches the installed app. Put `~/.local/bin` on your `PATH` for the `teja` command. If you use the Tinycast scripts, import them again from `~/Applications/Teja Settings.app/Contents/Resources/teja/integrations/tinycast`.

`teja autoupdate status`, `check` and `off` show, check and stop it.

## Using Teja

- **Swap or split:** Drag a window into the center of another tile to swap, or drop near an edge of that tile to split it.
- **Resize:** Drag a shared boundary to resize both tiles when **Resize adjacent tiles** is enabled.
- **Native snaps & external placement:** Snap a window to a screen edge or corner with macOS, or place it with Tinycast, Rectangle, or the Window menu. Teja keeps that window where you put it and tiles the rest around it when **Retile around macOS snaps** is enabled.
- **Pause a Desktop:** Press `⌃⌥⇧P` or choose **Teja → Pause tiling on this Desktop**. Its windows stay put and move freely, the menu bar shows **Paused**, and other Desktops and displays keep tiling. Resuming tiles the Desktop again; windows you floated stay floated. The choice survives reloads and restarts. **Teja → More → Pause all Desktops** (`teja pause all`) stops everything. If **Displays have separate Spaces** is off in macOS, a Desktop spans every display and so does its pause.
- **Float exceptions:** Use **Float or tile focused window** for a single window, or **Retile this Desktop** to reclaim manually positioned windows. The menu shows why the focused window is floating.
- **Title & app rules:** Under **Teja → Float rules for \<App\>**, click **Always float “\<title\>”** to exclude the focused window's title in one click, or **Add title phrase…** (pre-filled with the current title) to match a substring. The same 1-click **Float windows with this title** button, **Tile all apps** / **Only chosen apps** mode switcher, **+ Ignore App…** / **Add App…** pickers, and popup size limits live in **Settings → Float Rules**. Turning on a new app or switching default modes reloads Hammerspoon so it updates watched apps.
- **Minimum window sizes:** If an app cannot shrink to fit its tile, Teja can try a larger slot, replan the grid, or float the window if it still cannot fit.
- **Diagnostics:** **Teja → More → Diagnostics** logs window decisions and copies a recent trace (with window titles omitted).

## Default Shortcuts

All shortcuts can be remapped or cleared in **Teja → Settings… → Shortcuts**.

| Action | Default |
| --- | --- |
| Focus left / right / up / down | `⌥ + Arrow` |
| Swap left / right / up / down | `⌥⇧ + Arrow` |
| Snap left / right / up / down | `⌃⌥ + Arrow` |
| Maximize / center window | `⌃⌥↩` / `⌃⌥C` |
| Move window to next display | `⌃⌥⇧M` |
| Switch to Desktop 1–5 | Off (Omarchy / Hyprland: `⌥1` – `⌥5`) |
| Send window to Desktop 1–5 | `⌥⇧1` – `⌥⇧5` |
| Send window to new Desktop | `⌃⌥⇧N` |
| Send window to prev / next Desktop | `⌃⌥⌘←` / `⌃⌥⌘→` |
| Shortcuts cheatsheet HUD | `⌃⌥⇧K` |
| Open Settings | `⌃⌥⇧O` |
| Float or tile focused window | `⌃⌥⇧F` |
| Retile this Desktop | `⌃⌥⇧R` |
| Pause or resume this Desktop | `⌃⌥⇧P` |
| Swap focused tile | `⌃⌥⇧S` |
| Toggle default split direction | `⌃⌥⇧D` |

Switch between **Default (Arrows)**, **Omarchy** (including `⌥1`–`⌥5` Desktop switching, `⌥F` maximize, `⌥T` float, `⌥K` cheatsheet), and **Hyprland (`h/j/k/l`)** presets or reset everything with **Reset to Defaults** in **Teja → Settings…**.

## CLI & Tinycast

Run `teja --help` (or `bin/teja --help`) for terminal actions (`autoupdate`, `focus`, `swap`, `snap`, `space`, `goto`, `display-next`, `float`, `retile`, `pause`, `resume`, `toggle-pause`, `split`, `settings`, `cheatsheet`, `reload`, `tinycast`, `help`, `--version`). Per-command help is available via `teja help <command>` or `teja <command> --help`.

Tinycast is Teja's super menu: every action above is searchable there with its current key binding shown in the command name (Tinycast has no subtitle for custom commands, so the binding goes in the name, e.g. `Teja: Focus left  ⌥←`; unbound actions get no suffix). Opt in with `teja tinycast on` (says so and does nothing if Tinycast is not installed), `teja tinycast off` removes only Teja-managed commands and stops managing, and `teja tinycast sync` resyncs. While on, Teja resyncs on load and after shortcut changes, and only restarts Tinycast when the command list actually changed. Tinycast stores custom commands in its UserDefaults domain, which is not a public API, so Teja writes them with a JXA script and backs up the previous value first.

The manual route still works: enable **Custom Commands**, then choose **Settings → Commands → Import Raycast Scripts** and select the script folder:

- **Homebrew:** `$(brew --prefix teja)/libexec/integrations/tinycast` (run `echo "$(brew --prefix teja)/libexec/integrations/tinycast"` to get the full path; in the folder picker press `⌘⇧G` and paste it). This `opt` path stays the same across upgrades.
- **From source:** [integrations/tinycast](integrations/tinycast) in your checkout.

The pack adds searchable actions including **Pause Teja on This Desktop**, **Resume Teja on This Desktop**, **Teja Snap Left Half**, **Teja Maximize Window**, **Teja Center Window**, **Teja Switch to Desktop 1**, **Teja Send Window to Desktop 1**, **Teja Send Window to New Desktop**, **Teja Move Window to Next Display**, **Teja Shortcuts Cheatsheet**, **Teja Toggle Focused Window Floating**, and **Teja Retile This Desktop**.

## Development

The icon generator and settings helper build with the macOS Swift toolchain:

```sh
sh build-icon.sh
sh build-settings.sh
luajit layout.lua
luajit rules.lua
luajit session.lua
luajit settings.lua
luajit tinycast.lua
luajit test.lua
luajit tests/cli_alignment.lua
luajit update_test.lua
luajit e2e.lua
sh tests/autoupdate_test.sh
```

To release, bump `VERSION`, add the `CHANGELOG.md` section, merge, then push an annotated `vX.Y.Z` tag; [release.yml](.github/workflows/release.yml) builds and publishes the app and appcast.

Run `./e2e-live.sh` on a Mac with Hammerspoon Accessibility enabled to exercise live Terminal tiling and drag-to-swap via `cua-driver`. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the module map, data flows, IPC contracts, and extension points.

- `layout.lua` — layout math and split trees
- `rules.lua` — window exclusion rules
- `session.lua` — layout state snapshots across Hammerspoon reloads (within the same process)
- `runtime.lua` — window observation, placement, and menu bar controls
- `settings.lua` — preference validation shared with `TejaSettings.swift`
- `TejaSettings.swift` — native SwiftUI settings window, shortcuts cheatsheet HUD, and demo screenshot renderer
- `TejaIcon.swift` — generates the foreground mark, app icon, and `.icns`

## Changelog & Roadmap

- [CHANGELOG.md](CHANGELOG.md) — release history and notable changes
- [ROADMAP.md](ROADMAP.md) — shipped milestones and upcoming release priorities

## Uninstall

1. Remove the `dofile(".../teja/init.lua")` line from `~/.hammerspoon/init.lua` and reload Hammerspoon.
2. Remove the CLI symlink: `rm -f ~/.local/bin/teja`.
3. Delete your cloned `teja` directory.

## License

[MIT](LICENSE)
