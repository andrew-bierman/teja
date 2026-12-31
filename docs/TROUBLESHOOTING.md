# Troubleshooting Teja

Start with `teja-doctor`. It checks the install, the Hammerspoon config, permissions, and the macOS settings that affect tiling, and prints a fix for each problem. It never changes anything.

From a source checkout:

```sh
bin/teja-doctor
```

From a Homebrew install that includes it (releases after 0.4.0):

```sh
"$(brew --prefix teja)/libexec/bin/teja-doctor"
```

| Option | Effect |
| --- | --- |
| `--quiet` | Print only warnings and failures |
| `--strict` | Exit 1 on warnings as well as failures |

It exits 0 when nothing failed, 1 when something did, and 2 for an unknown option. If `teja-doctor` finds nothing wrong, look up the symptom below.

## Teja does not start

There is no Teja icon in the menu bar and shortcuts do nothing.

- **Hammerspoon reads a different config.** Hammerspoon can use a custom config path, but `install.sh` always edits `~/.hammerspoon/init.lua`. Check the path with `defaults read org.hammerspoon.Hammerspoon MJConfigFile`. If it prints one, add the loader line to that file. If it prints an error, the default path is in use.
- **The loader line is missing.** The Hammerspoon config needs one line that loads Teja. From source it is `dofile("/path/to/teja/init.lua")`. For Homebrew, print it with:

  ```sh
  printf 'dofile("%s/libexec/init.lua")\n' "$(brew --prefix teja)"
  ```

- **The loader line points at a folder that moved.** The failed `dofile` stops the rest of your Hammerspoon config too, so your own shortcuts after it also disappear. Correct the path, or run `sh install.sh` from the new location and remove the old line.
- **Something else in the config fails first.** Open the Hammerspoon Console from its menu bar icon and read the first error.

Reload Hammerspoon after any change to its config.

## Shortcuts fire twice, or there are two Teja icons

The Hammerspoon config loads Teja more than once, often after moving from a source install to Homebrew. Keep one `dofile` line and reload Hammerspoon.

## Teja runs but windows do not move

1. Turn on Hammerspoon in **System Settings → Privacy & Security → Accessibility**. If it is already on and nothing moves, turn it off and on again.
2. Hover over the Teja icon. If it says **Teja (paused)** or **Teja (paused on this Desktop)**, choose **Resume tiling on this Desktop** from its menu.
3. Check why the window is not tiled, as described next.

## One window is not tiled

Focus the window and choose **Teja → More → Diagnostics → Show focused window status**. It shows one of these:

| Status | Meaning | What to do |
| --- | --- | --- |
| Tiled | Teja manages this window. | Nothing. |
| App is set to float | The app is on the ignore list, or **Only chosen apps** is on and the app is not chosen. Finder, System Settings, Zoom, Teams, 1Password, and some other utilities float by default. Hammerspoon and Teja Settings always float. | Choose **Teja → Float rules for \<App\> → Tile \<App\>**. |
| Dialog or utility window | macOS does not report it as a standard window. | Nothing. Teja does not tile these. |
| Waiting for window title | The app has title rules and this window has no title yet. | Wait for the title. If the window never gets one, remove the app's title phrases. |
| Title matches “…” | A title rule matches. | Choose **Remove “…”** under **Teja → Float rules for \<App\>**. |
| Opening size matches the small-window rule | The window opened within the app's small-window limit. | Change or clear **Small window limit** under **Teja → Float rules for \<App\>**. |
| Placed by another app | Tinycast, Rectangle, the Window menu, or another tool moved it, so Teja left it there. | Choose **Retile this Desktop** (`⌃⌥⇧R`). |
| Positioned by macOS snap | It was snapped to a screen edge or corner by macOS or a Teja snap shortcut. | Choose **Retile this Desktop**. |
| Manually positioned | You moved it with **Float manually moved windows** on, maximized or centered it with a Teja shortcut, or swapped it with a window that was not in a tile. | Choose **Retile this Desktop**. |
| Floated for this window | You floated this window. **Retile this Desktop** leaves it floating. | Choose **Float or tile focused window** (`⌃⌥⇧F`). |
| Window did not fit the tile’s minimum size | The app refused to shrink to its tile. | Make room by closing or moving a window, then choose **Retile this Desktop**. The **Try a larger tile when needed** and **Float windows that cannot fit** settings control this. |
| Waiting for placement | Teja has not placed the window yet. | Wait a moment. If it stays, choose **Retile this Desktop**, then check that Teja is not paused. |
| Tiling is paused on this Desktop | This Desktop was paused. | Press `⌃⌥⇧P`, or choose **Resume tiling on this Desktop**. |
| No focused window | macOS reports no focused window. | Click the window and try again. |

The shortcuts in this guide are the defaults. **Teja → Shortcuts cheatsheet** shows yours.

## Settings opens a plain menu instead of a window

The Teja Settings app is missing, so Teja falls back to a menu. Rebuild it from a source checkout with `sh build-settings.sh`, which needs the macOS Command Line Tools (`xcode-select --install`). For Homebrew, run `brew reinstall teja`.

## The terminal cannot find teja

`install.sh` links the command into `~/.local/bin`, which is not on `PATH` by default. Add this to your shell profile, such as `~/.zshrc`, and open a new terminal:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

The `teja` command sends each action to Hammerspoon and does not report whether it worked. If a command has no effect, check that Hammerspoon is running and Teja has loaded.

## Desktop numbers change or point at the wrong Desktop

Open **System Settings → Desktop & Dock** and check these under Mission Control:

- Turn off **Automatically rearrange Spaces based on most recent use**. While it is on, macOS reorders Desktops, so `teja goto 2` and `teja space 2` do not always mean the same one.
- Turn on **Displays have separate Spaces**, then log out and back in. Teja keeps a layout for each display and Desktop.

Desktop numbers count from the left on the display that has the focused window. Teja shows **Desktop N does not exist** if there are fewer Desktops than that.

## Tiled windows jump or shrink on their own

Turn off Stage Manager in **System Settings → Desktop & Dock**. It moves the same windows that Teja does.

## When a reload is needed

Teja reloads Hammerspoon by itself when you start tiling a new app, switch between **Tile all apps** and **Only chosen apps**, or reset to defaults, because Hammerspoon only registers the apps to watch when it loads.

Reload it yourself with `teja reload`, or **Reload Config** in the Hammerspoon menu, after you:

- install, update, or move Teja
- edit the Hammerspoon config

If Teja is not loaded, `teja reload` has nothing to talk to, so use the Hammerspoon menu. Layouts survive a reload while **Restore layout on reload** is on, but not quitting Hammerspoon.

## Report a problem

1. Turn on **Teja → More → Diagnostics → Log window decisions**.
2. Reproduce the problem.
3. Choose **Copy Teja diagnostics** in the same menu.
4. [Open an issue](https://github.com/andrew-bierman/teja/issues) with the copied text and the output of `teja-doctor`.

The copied text includes app names, window positions, and recent decisions, but not window titles. The `teja-doctor` output includes file paths, which usually contain your username.
