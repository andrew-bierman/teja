-- End-to-end verification suite: Lua runtime + real TejaSettings binary + bin/teja CLI.
local events, hotkeys, windows, urlEvents = {}, {}, {}, {}
local menuTitle
local pending, menu, tap, pointer, held, focused
local stored = {}
local clock = 1000000000
local area = {x = 0, y = 0, w = 1440, h = 900}
local mainScreen = {id = function() return 1 end, frame = function() return area end, fullFrame = function() return area end}

local function makeApp(bundle, name, pid)
    return {
        bundleID = function() return bundle end,
        name = function() return name end,
        pid = function() return pid end,
    }
end

local ghosttyApp = makeApp("com.mitchellh.ghostty", "Ghostty", 101)
local terminalApp = makeApp("com.apple.Terminal", "Terminal", 102)
local chromeApp = makeApp("com.google.Chrome", "Google Chrome", 103)

local function addWindow(id, app, title)
    local window = {rect = {x = 40, y = 40, w = 500, h = 360}, titleText = title, display = mainScreen}
    function window:id() return id end
    function window:application() return app end
    function window:isStandard() return true end
    function window:isFullScreen() return false end
    function window:title() return self.titleText end
    function window:screen() return self.display end
    function window:frame() return self.rect end
    function window:focus() focused = self end
    function window:setFrame(rect)
        self.rect = {x = rect.x, y = rect.y, w = rect.w, h = rect.h}
    end
    table.insert(windows, window)
    return window
end

local filter = {
    setOverrideFilter = function(self) return self end,
    getWindows = function() return windows end,
    -- Real Hammerspoon always answers false here once a filter has subscribers.
    isWindowAllowed = function() return false end,
    subscribe = function(_, event, callback)
        events[type(event) == "table" and "changed" or event] = callback
    end,
}
local canvas = {{}}
for _, method in ipairs({"level", "clickActivating", "appendElements", "frame", "show", "hide"}) do
    canvas[method] = function(self) return self end
end

hs = {
    window = {
        filter = {
            new = function() return filter end,
            windowsChanged = "changed",
            windowMoved = "moved",
            windowDestroyed = "closed",
            isGuiApp = function(name) return name ~= "loginwindow" end,
        },
        focusedWindow = function() return focused end,
    },
    mouse = {absolutePosition = function() return pointer end},
    spaces = {activeSpaceOnScreen = function() return 1 end},
    processInfo = {processID = 2001},
    urlevent = {bind = function(name, callback) urlEvents[name] = callback end},
    settings = {
        get = function(k) return stored[k] end,
        set = function(k, v) stored[k] = v end,
        clear = function(k) stored[k] = nil end,
    },
    application = {
        frontmostApplication = function() return focused and focused:application() or ghosttyApp end,
        get = function(name)
            if name == "Ghostty" then return ghosttyApp end
            if name == "Terminal" then return terminalApp end
        end,
        runningApplications = function()
            return {
                {kind = function() return 1 end, name = function() return "Google Chrome" end, bundleID = function() return "com.google.Chrome" end},
            }
        end,
    },
    timer = {
        absoluteTime = function() return clock end,
        doAfter = function(_, fn) pending = fn return {stop = function() end} end,
    },
    hotkey = {bind = function(mods, key, fn)
        hotkeys[table.concat(mods, "+") .. "+" .. key] = fn
        return {delete = function() end}
    end},
    keycodes = {map = setmetatable({}, {__index = function(_, key) return key end})},
    canvas = {new = function() return canvas end},
    eventtap = {
        checkMouseButtons = function() return {left = held} end,
        event = {types = {leftMouseUp = 1, leftMouseDragged = 2}},
        new = function(_, fn) tap = fn return {start = function(self) return self end, stop = function() end} end,
    },
    menubar = {new = function()
        return {setIcon = function() end, setTitle = function(_, text) menuTitle = text end, setTooltip = function() end, setMenu = function(_, fn) menu = fn end}
    end},
    webview = {usercontent = {new = function() return {setCallback = function(self) return self end} end}},
    alert = {show = function() end},
}

local function menuItem(items, title)
    for _, item in ipairs(items) do
        if item.title == title then return item end
    end
    error("Missing menu item: " .. title)
end

-- 1. Multi-app boot: Ghostty, Terminal, Chrome tile; Chrome Google Meet stays excluded.
local g1 = addWindow(1, ghosttyApp, "zsh")
local t1 = addWindow(2, terminalApp, "logs")
local c1 = addWindow(3, chromeApp, "Docs - Google Chrome")
local meet = addWindow(4, chromeApp, "Google Meet - Weekly Sync")
local meetInitial = {x = 900, y = 120, w = 420, h = 320}
meet.rect = meetInitial
focused = g1

dofile("./init.lua")
pending()
clock = clock + 700000000
pending() -- wait titleDelay for Chrome title rules
assert(g1.rect.x == 0 and g1.rect.w == 716 and g1.rect.h == 900, "Ghostty should take left master tile")
assert(t1.rect.x == 724 and c1.rect.x == 724 and t1.rect.y < c1.rect.y, "Terminal and Chrome should stack on right")
assert(meet.rect == meetInitial, "Chrome Google Meet window must stay excluded")

-- 2. Drag-to-swap via pointer release + shared-edge resize.
held = true
pointer = {x = 1000, y = 200}
g1.rect = {x = 760, y = 140, w = g1.rect.w, h = g1.rect.h}
events.moved(g1)
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(g1.rect.x == 724 and t1.rect.x == 0, "drag to center should swap Ghostty and Terminal")

-- 3. Explicit float + free drag across tiled windows.
focused = g1
hotkeys["ctrl+alt+shift+f"]()
held = true
local freePos = {x = 180, y = 120, w = 500, h = 400}
g1.rect = freePos
pointer = {x = 220, y = 135}
events.moved(g1)
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(g1.rect == freePos, "floated window must remain at free-dragged coordinates")
hotkeys["ctrl+alt+shift+f"]()
pending()

-- 4. External placement (Tinycast-style) + retile reclaim.
clock = clock + 5000000000
local ext = {x = 960, y = 0, w = 480, h = 900}
t1.rect = ext
events.moved(t1)
pending()
assert(t1.rect == ext and g1.rect.x + g1.rect.w <= 960 and c1.rect.x + c1.rect.w <= 960,
    "external placement should reserve space while remaining tiles share the rest")
urlEvents["teja-action"]("teja-action", {action = "retile"})
assert(t1.rect.w < 960 and (t1.rect.x == 0 or t1.rect.x == 724), "retile must reclaim external placement")

-- 5. One-click title float from menu bar.
focused = c1
local c1Rules = menuItem(menu(), "Float rules for Google Chrome").menu
menuItem(c1Rules, "Always float “Docs - Google Chrome”").fn()
assert(c1.rect.w > 0, "title rule saved")
local savedTitles = stored["teja.titleOverrides"]["com.google.Chrome"]
assert(savedTitles and savedTitles[#savedTitles] == "Docs - Google Chrome", "one-click float must persist title")

-- 6. Multi-display + reload persistence.
local side = {x = 1440, y = 0, w = 1080, h = 720}
t1.display = {id = function() return 2 end, frame = function() return side end, fullFrame = function() return side end}
events.changed()
pending()
assert(t1.rect.x == 1440 and t1.rect.w == 1080 and t1.rect.h == 720, "window moved to second display should fill it")

hs.shutdownCallback()
hs.shutdownCallback = nil
dofile("./init.lua")
pending()
assert(t1.rect.x == 1440 and t1.rect.w == 1080, "second display layout must survive reload")

-- 7. Real compiled TejaSettings Swift binary --check round-trip (omitted & explicit resetDefaults).
local payload = '{"preferences":{"gap":8,"padding":0,"animationMs":0,"stacked":false,"color":"#59b8ff","opacity":20,"preview":true,"titleDelay":650,"retileNativeSnap":true,"autoFloatManual":false,"resizeNeighbors":true,"fitOversize":true,"floatOversize":true,"restoreLayouts":true,"retileOnDisplayChange":true,"tileAllApps":true},"shortcuts":[{"id":"retile","label":"Retile this Desktop","chord":"ctrl+alt+shift+r"}],"rules":[{"id":"com.mitchellh.ghostty","name":"Ghostty","enabled":true,"titles":"","small":false,"width":520,"height":400}],"focusedStatus":"Tiled","focusedApp":"com.mitchellh.ghostty","focusedTitle":"zsh"}'
local cmd = [[printf '%s\n' ']] .. payload .. [[' | ".build/Teja Settings.app/Contents/MacOS/TejaSettings" --check]]
local pipe = assert(io.popen(cmd, "r"))
local out = pipe:read("*a")
local ok = pipe:close()
assert(ok, "TejaSettings --check failed")
assert(out:find('"focusedApp":"com.mitchellh.ghostty"', 1, true), "TejaSettings output missing focusedApp")
assert(out:find('"focusedTitle":"zsh"', 1, true), "TejaSettings output missing focusedTitle")
assert(out:find('"tileAllApps":true', 1, true), "TejaSettings output missing tileAllApps")

local payloadReset = '{"preferences":{"gap":8,"padding":0,"animationMs":0,"stacked":false,"color":"#59b8ff","opacity":20,"preview":true,"titleDelay":650,"retileNativeSnap":true,"autoFloatManual":false,"resizeNeighbors":true,"fitOversize":true,"floatOversize":true,"restoreLayouts":true,"retileOnDisplayChange":true,"tileAllApps":true},"shortcuts":[{"id":"retile","label":"Retile this Desktop","chord":"ctrl+alt+shift+r"}],"rules":[{"id":"com.mitchellh.ghostty","name":"Ghostty","enabled":true,"titles":"","small":false,"width":520,"height":400}],"focusedStatus":"Tiled","focusedApp":"com.mitchellh.ghostty","focusedTitle":"zsh","resetDefaults":false}'
local pipeReset = assert(io.popen([[printf '%s\n' ']] .. payloadReset .. [[' | ".build/Teja Settings.app/Contents/MacOS/TejaSettings" --check]], "r"))
local outReset = pipeReset:read("*a")
assert(pipeReset:close() and outReset:find('"resetDefaults":false', 1, true), "TejaSettings --check failed with resetDefaults")

local cheatsheetPayload = '{"shortcuts":[{"id":"cheatsheet","label":"Show shortcuts cheatsheet","chord":"ctrl+alt+shift+k"}]}'
local pipeCheat = assert(io.popen([[printf '%s\n' ']] .. cheatsheetPayload .. [[' | ".build/Teja Settings.app/Contents/MacOS/TejaSettings" --cheatsheet --check]], "r"))
local outCheat = pipeCheat:read("*a")
assert(pipeCheat:close() and outCheat:find('"ctrl+alt+shift+k"', 1, true), "TejaSettings --cheatsheet --check failed")

-- 8. Real bin/teja CLI & version metadata validation.
local expectedVersion = assert(io.open("VERSION", "r")):read("*a"):match("^%s*(.-)%s*$")
local helpPipe = assert(io.popen("./bin/teja --help", "r"))
local helpOut = helpPipe:read("*a")
assert(helpPipe:close() and helpOut:find("snap", 1, true) and helpOut:find("goto", 1, true),
    "bin/teja --help must list snap and goto")
local verPipe = assert(io.popen("./bin/teja --version", "r"))
local verOut = verPipe:read("*a"):match("^%s*(.-)%s*$")
assert(verPipe:close(), "bin/teja --version must exit 0")
assert(verOut == ("teja " .. expectedVersion), "bin/teja --version mismatch: " .. tostring(verOut))
local plistPipe = assert(io.popen('/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" ".build/Teja Settings.app/Contents/Info.plist"', "r"))
local plistVer = plistPipe:read("*a"):match("^%s*(.-)%s*$")
assert(plistPipe:close() and plistVer == expectedVersion, "Teja Settings.app CFBundleShortVersionString mismatch")
assert(os.execute("./bin/teja invalid-subcommand 2>/dev/null") ~= 0, "bin/teja invalid subcommand must exit non-zero")

print("E2E passed: tiling, swap, float drag, external placement, one-click title float, multi-display, reload, TejaSettings --check, and bin/teja CLI")
