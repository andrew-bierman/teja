# Teja

<p><img src="assets/teja-icon.png" alt="Teja icon" width="84" /></p>

Teja is an opt-in macOS tiler that uses Hammerspoon for window control and a SwiftUI window for preferences. Open **Teja → Settings** to manage shortcuts, layouts, snap behavior, and float rules.

![Teja tiling layout](assets/teja-hero.jpg)

![Teja Settings](assets/teja-settings.jpg)

## Quick Install

Requires [Hammerspoon](https://www.hammerspoon.org/) and macOS Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/andrew-bierman/teja.git
cd teja
sh install.sh
```

Grant Hammerspoon **Accessibility** permission in **System Settings → Privacy & Security → Accessibility**, then launch or reload Hammerspoon.

## Use Teja

- Drag into the center of another tile to swap. Drop near an edge of that tile to split it.
- Drag a shared boundary to resize both tiles when **Resize adjacent tiles** is enabled.
- Snap a window to a screen edge or corner with macOS. With **Retile around macOS snaps** enabled, the rest of the grid uses the available space.
- Place a window with Tinycast, Rectangle, or the Window menu and Teja keeps it there, tiling the rest around it the same way. **Retile this Desktop** brings it back into the grid.
- Use **Float or tile focused window** for an exception, and **Retile this Desktop** to reclaim manually positioned windows. The menu shows why the focused window is floating.
- If an app cannot fit in its tile, Teja can try an existing larger slot, replan the grid when needed, or float the window if it still cannot fit. Turn this behavior off in Layout settings if an app adjusts its size in a way you prefer.

**Teja → More → Diagnostics** can log window decisions and copy the recent trace. The trace leaves window titles out.

Default directional shortcuts are Option–Arrow to focus and Option–Shift–Arrow to swap. Remap them in **Shortcuts** if they interfere with text navigation. **Move animation** is optional and applies to same-size moves.

App participation, title excerpts, and popup dimensions are editable under **Float Rules**. The default opt-in apps are Terminal, Ghostty, and Chrome. Chrome’s default rules exclude Google Meet and Zoom Meeting titles. Teja only watches opted-in apps, so turning on a new app reloads Hammerspoon to start watching it.

## CLI and Tinycast

Run `teja --help` (or `bin/teja --help`) for terminal actions (`focus`, `swap`, `float`, `retile`, `pause`, `resume`, `split`, `settings`, `reload`). For Tinycast, enable **Custom Commands**, then choose **Settings → Commands → Import Raycast Scripts** and select [integrations/tinycast](integrations/tinycast). The pack adds searchable actions including **Pause Teja**, **Resume Teja**, **Teja Toggle Focused Window Floating**, and **Teja Retile This Desktop**. Shortcut assignment is optional. The commands use the running Teja engine and can be imported again to pick up new commands.

## Development

The settings helper builds with the installed macOS Swift toolchain.

```sh
sh build-icon.sh
sh build-settings.sh
luajit layout.lua
luajit rules.lua
luajit session.lua
luajit settings.lua
luajit test.lua
```

Hammerspoon needs Accessibility permission and a one-time `dofile("/path/to/teja/init.lua")` in its startup config. Once loaded, use the Teja menu for day-to-day controls. The SwiftUI helper runs when Settings is open. The quick settings menu works without a built helper.

`layout.lua` computes layouts and edits split trees. `rules.lua` classifies windows. `session.lua` snapshots layout state for a Hammerspoon config reload. `runtime.lua` owns window observation and placement. `settings.lua` validates and saves preferences shared with the SwiftUI helper.

Layout restoration covers reloads in the same Hammerspoon process. Window IDs are session-local.
