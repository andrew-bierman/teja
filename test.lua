-- Run from this directory with luajit test.lua.
local events, hotkeys, windows, urlEvents = {}, {}, {}, {}
local menuTitle
local pending, menu, tap, pointer, held, focused, alert
local stored, reloaded = {}, 0
local clock = 1000000000
local area = {x = 0, y = 0, w = 1000, h = 700}
local screen = {id = function() return 1 end, frame = function() return area end, fullFrame = function() return area end}
local app = {bundleID = function() return "com.mitchellh.ghostty" end, name = function() return "Ghostty" end, pid = function() return 100 end}

local function addWindow(id)
    local window = {rect = {x = 0, y = 0, w = 400, h = 300}, writes = 0}
    function window:id() return id end
    function window:application() return app end
    function window:isStandard() return true end
    function window:isFullScreen() return self.fullscreen == true end
    function window:title() return "Terminal" end
    function window:screen() return self.display or screen end
    function window:frame() return self.rect end
    function window:focus() focused = self end
    function window:setFrame(rect, duration)
        self.duration = duration
        self.rect = {x=rect.x,y=rect.y,w=math.max(rect.w, self.minWidth or 0),h=rect.h}
        self.writes = self.writes + 1
    end
    table.insert(windows, window)
    return window
end

local filter = {
    setOverrideFilter = function(self) return self end,
    -- Real Hammerspoon drops native full-screen windows, but still delivers that event's windowMoved.
    getWindows = function()
        local allowed = {}
        for i = 1, table.maxn(windows) do
            if windows[i] and not windows[i].fullscreen then table.insert(allowed, windows[i]) end
        end
        return allowed
    end,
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
    window = {filter = {new = function() return filter end, windowsChanged = "changed",
        windowMoved = "moved", windowDestroyed = "closed"}, focusedWindow = function() return focused end},
    mouse = {absolutePosition = function() return pointer end},
    spaces = {activeSpaceOnScreen = function() return 12 end},
    processInfo = {processID = 1001},
    urlevent = {bind = function(name, callback) urlEvents[name] = callback end},
    settings = {get = function(k) return stored[k] end, set = function(k,v) stored[k]=v end,
        clear = function(k) stored[k]=nil end},
    application = {frontmostApplication = function() return app end},
    timer = {absoluteTime = function() return clock end,
        doAfter = function(_, fn) pending = fn return {stop = function() end} end},
    hotkey = {bind = function(mods, key, fn)
        hotkeys[table.concat(mods, "+") .. "+" .. key] = fn
        return {delete = function() end}
    end},
    keycodes = {map = setmetatable({}, {__index = function(_, key) return key end})},
    canvas = {new = function() return canvas end},
    eventtap = {checkMouseButtons = function() return {left = held} end,
        event = {types = {leftMouseUp = 1, leftMouseDragged = 2}},
        new = function(_, fn) tap = fn return {start = function(self) return self end, stop = function() end} end},
    menubar = {new = function()
        return {setIcon = function() end, setTitle = function(_, text) menuTitle = text end, setTooltip = function() end, setMenu = function(_, fn) menu = fn end}
    end},
    webview = {usercontent = {new = function() return {setCallback = function(self) return self end} end}},
    alert = {show = function(message) alert = message end},
    reload = function() reloaded = reloaded + 1 end,
}

local function menuItem(items, title)
    for _, item in ipairs(items) do
        if item.title == title then return item end
    end
    error("Missing menu item: " .. title)
end

hs.window.filter.isGuiApp = function(name) return name ~= "loginwindow" end
local bundles = {
    Ghostty = {bundle = "com.mitchellh.ghostty", kind = 1},
    Slack = {bundle = "com.tinyspeck.slackmacgap", kind = 1},
    Zoom = {bundle = "us.zoom.xos", kind = 1},
    Helper = {bundle = "com.example.helper", kind = 0},
}
hs.application.get = function(name)
    local entry = bundles[name]
    return entry and {
        bundleID = function() return entry.bundle end,
        kind = function() return entry.kind end,
    }
end
hs.application.runningApplications = function()
    return {{
        kind = function() return 1 end,
        name = function() return "Google Chrome" end,
        bundleID = function() return "com.google.Chrome" end,
    }}
end
local a, b, c = addWindow(1), addWindow(2), addWindow(3)
focused = a
stored["tiles.titleOverrides"] = {legacy = {"Kept"}}
dofile("./init.lua")
pending()
assert(a.rect.x == 0 and b.rect.x == 504 and c.rect.y == 354)
-- Regular apps tile by default, while denylisted utilities/meeting apps and background helpers stay excluded.
assert(stored["teja.titleOverrides"].legacy[1] == "Kept" and stored["tiles.titleOverrides"] == nil,
    "settings saved under the old name must carry over")
assert(hs.window.filter.isGuiApp("Ghostty") and hs.window.filter.isGuiApp("Slack"),
    "regular apps should tile by default")
assert(hs.window.filter.isGuiApp("Google Chrome"), "opted-in app should match via runningApplications fallback")
assert(not hs.window.filter.isGuiApp("Zoom"), "default float denylist app must stay excluded")
assert(not hs.window.filter.isGuiApp("Helper"), "background helper (kind ~= 1) must stay excluded")
assert(not hs.window.filter.isGuiApp("loginwindow") and not hs.window.filter.isGuiApp("Unknown"))

-- Drop the bottom-right window onto the left edge of the top-right window.
pointer, held = {x = 530, y = 140}, true
c.rect = {x = 515, y = 100, w = 496, h = 346}
local writes = c.writes
events.moved(c)
events.changed()
pending()
assert(c.writes == writes and b.rect.x == 504, "windows moved before release")
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(c.rect.x == 504 and b.rect.x > c.rect.x and b.rect.y == c.rect.y)

-- Closing the split expands the sibling, and changing display width invalidates the layout.
windows[3] = nil
events.closed(c)
events.changed()
pending()
assert(b.rect.x == 504 and b.rect.w == 496 and b.rect.h == 700)
area = {x = 0, y = 0, w = 1200, h = 700}
events.changed()
pending()
assert(a.rect.w == 596 and b.rect.x == 604)

urlEvents["teja-action"]("teja-action", {action="focus_right"})
assert(focused == b)
urlEvents["teja-action"]("teja-action", {action="pause_on"})
urlEvents["teja-action"]("teja-action", {action="pause_on"})
menuItem(menu(), "Resume tiling on this Desktop")
assert(menuTitle == "Paused", "the menu bar must show a paused Desktop")
urlEvents["teja-action"]("teja-action", {action="resume"})
menuItem(menu(), "Pause tiling on this Desktop")
assert(menuTitle == nil)
urlEvents["teja-action"]("teja-action", {action="unknown"})
assert(focused == b)
hotkeys["alt+shift+left"]()
assert(b.rect.x == 0 and a.rect.x == 604)
assert(a.duration == 0 and b.duration == 0, "motion is off by default")
-- macOS posts the final frame after the pointer has moved away from the edge.
pointer = {x = 820, y = 300}
local nativeFrame = {x = 600, y = 0, w = 600, h = 700}
b.rect = nativeFrame
events.moved(b)
assert(b.rect == nativeFrame and a.rect.x == 0 and a.rect.w == 592, "native snap should reserve its half")
-- An edge release may arrive before the final native corner frame.
menuItem(menu(), "Retile this Desktop").fn()
local oldA = a.rect
held = true
b.rect = {x=595,y=345,w=b.rect.w,h=b.rect.h}
events.moved(b)
held = false
pointer = {x=1199,y=698}
tap({getType=function() return 1 end,location=function() return pointer end})
b.rect = {x=600,y=350,w=600,h=350}
events.moved(b)
assert(a.rect == oldA, "Teja moved the other window before macOS finished snapping")
pending()
assert(b.rect.x == 600 and b.rect.y == 350 and b.rect.w == 600 and b.rect.h == 350)
assert(a.rect.x+a.rect.w <= 600 or a.rect.y+a.rect.h <= 350, "remaining tile overlaps native quarter")

menuItem(menu(), "Retile this Desktop").fn()
assert(b.rect.x == 0 and a.rect.x == 604, "retile should rejoin the reserved window")
hotkeys["ctrl+alt+shift+f"]()
pending()
local floating = b.rect
events.changed()
pending()
assert(b.rect == floating and a.rect.w == 1200, "explicit float was moved")
pointer = {x=1199,y=300}
b.rect = {x=600,y=0,w=600,h=700}
events.moved(b)
assert(b.rect.x == 600 and a.rect.w == 592, "an explicitly floated native snap must reserve its space")
hotkeys["ctrl+alt+shift+f"]()
pending()
pointer = {x = 750, y = 250}
b.rect = {x = b.rect.x, y = b.rect.y, w = 760, h = b.rect.h}
events.moved(b)
assert(b.rect.w == 760 and a.rect.x == 768, "resizing a shared edge must resize the neighbor")
hs.shutdownCallback()
hs.shutdownCallback = nil
dofile("./init.lua")
pending()
assert(b.rect.w == 760 and a.rect.x == 768, "resize ratio must survive reload")

windows[2] = nil
events.changed()
pending()
assert(a.rect.w == 1200)
windows[2] = b
events.changed()
pending()
assert(b.rect.w == 760 and a.rect.x == 768, "temporarily hidden window should keep its split")

a.minWidth = 600
a.rect = {x=a.rect.x,y=a.rect.y,w=600,h=a.rect.h}
menuItem(menu(), "Retile this Desktop").fn()
pending()
assert(a.rect.w == 760 and b.rect.x == 768, "a larger slot should be tried before floating")
a.minWidth = 900
a.rect = {x=a.rect.x,y=a.rect.y,w=900,h=a.rect.h}
menuItem(menu(), "Retile this Desktop").fn()
pending()
assert(a.rect.w >= 900 and b.rect.x >= 900, "grid should enlarge a slot when no existing slot fits")
a.minWidth = 1400
a.rect = {x=a.rect.x,y=a.rect.y,w=1400,h=a.rect.h}
menuItem(menu(), "Retile this Desktop").fn()
pending()
assert(b.rect.w == 1200, "remaining tile should expand when the app is larger than the display")
focused = a
local diagnostics = menuItem(menuItem(menu(), "More").menu, "Diagnostics").menu
menuItem(diagnostics, "Show focused window status").fn()
assert(alert:find("minimum size", 1, true))
-- Position-only movement can animate while changes in size stay immediate.
stored["teja.preferences"] = {animationMs=160}
stored["teja.shortcuts"] = {focus_right="ctrl+alt+right", focus_up="cmd+alt+k"}
hs.shutdownCallback = nil
dofile("./init.lua")
pending()
a.minWidth = nil
menuItem(menu(), "Retile this Desktop").fn()
pending()
local quick = menuItem(menuItem(menu(), "More").menu, "Quick settings").menu
assert(quick[2].menu[5].title:find("160",1,true))
assert(stored["teja.shortcuts"].focus_right == "alt+right")
assert(stored["teja.shortcuts"].focus_up == "alt+cmd+k")
focused = a.rect.x < b.rect.x and a or b
hotkeys["alt+shift+right"]()
assert(a.duration == 0.16 and b.duration == 0.16, "same-size swaps should use the configured animation")
-- A windowMoved callback right after Teja places a window must not float it as an external placement.
clock = clock + 100000000
local settled = b.rect
b.rect = {x = settled.x, y = settled.y, w = settled.w - 4, h = settled.h}
events.moved(b)
if pending then pending() end
menuItem(menu(), "Retile this Desktop").fn()
assert(b.rect.w == settled.w, "self-move grace should prevent false external placement")
-- Tinycast-style placement: a move with no recent drag keeps its frame and the grid tiles around it.
clock = clock + 5000000000
local third = {x = 800, y = 0, w = 400, h = 700}
b.rect = third
events.moved(b)
pending()
assert(b.rect == third and a.rect.x + a.rect.w <= 800, "another app's placement must be kept and reserved")
-- Dragging a manual-floated window over a tile edge must keep it floating instead of splitting back in.
held = true
local free = {x = 40, y = 40, w = 400, h = 700}
b.rect = free
pointer = {x = 45, y = 350}
events.moved(b)
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(b.rect == free and a.rect.x == 0 and a.rect.w == 1200, "manual-floated window must not snap back into tiles")
-- Dragging an explicitly floated window immediately (and repeatedly) must keep it free.
menuItem(menu(), "Retile this Desktop").fn()
pending()
focused = b
hotkeys["ctrl+alt+shift+f"]()
held = true
local drag1 = {x = 120, y = 90, w = 320, h = 240}
b.rect = drag1
pointer = {x = 150, y = 100}
events.moved(b)
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(b.rect == drag1, "explicitly floated window must stay at first free drag")
held = true
local drag2 = {x = 240, y = 160, w = 320, h = 240}
b.rect = drag2
pointer = {x = 260, y = 170}
events.moved(b)
held = false
tap({getType = function() return 1 end, location = function() return pointer end})
pending()
assert(b.rect == drag2, "explicitly floated window must stay free on subsequent drags")
hotkeys["ctrl+alt+shift+f"]()
pending()
-- A window moved to a second display tiles there and its old neighbor fills the first.
menuItem(menu(), "Retile this Desktop").fn()
local side = {x = 1200, y = 0, w = 800, h = 600}
b.display = {id = function() return 2 end, frame = function() return side end, fullFrame = function() return side end}
b.rect = {x = 1300, y = 50, w = 400, h = 300}
events.changed()
pending()
assert(b.rect.x == 1200 and b.rect.w == 800 and b.rect.h == 600, "window should fill the second display")
assert(a.rect.x == 0 and a.rect.w == 1200, "first display should give its space back")
urlEvents["teja-action"]("teja-action", {action = "reload"})
pending()
assert(reloaded == 1, "teja reload action must trigger hs.reload")
local floatRules = menuItem(menu(), "Float rules for Ghostty").menu
local quickFloat = menuItem(floatRules, "Always float “Terminal”")
quickFloat.fn()
quickFloat.fn()
local ghosttyRules = stored["teja.titleOverrides"]["com.mitchellh.ghostty"]
assert(#ghosttyRules == 1 and ghosttyRules[1] == "Terminal", "one-click float must save title once without duplicates")

-- Settings round-trip: switching tileAllApps off switches to opt-in mode and triggers reload; adding a new app row saves its override.
local capturedInitial, nextDecoded
hs.fs = {attributes = function(_, mode) return mode == "mode" and "file" or nil end}
hs.json = {
    encode = function(value) capturedInitial = value; return "{}" end,
    decode = function() return nextDecoded end,
}
hs.task = {
    new = function(_, callback)
        return {
            setInput = function(self) return self end,
            start = function() callback(0, "{}") return true end,
        }
    end,
}
local function copySettings(src)
    local prefs, shortcuts, rules = {}, {}, {}
    for k, v in pairs(src.preferences) do prefs[k] = v end
    for i, s in ipairs(src.shortcuts) do shortcuts[i] = {id = s.id, label = s.label, chord = s.chord} end
    for i, r in ipairs(src.rules) do
        rules[i] = {id = r.id, name = r.name, enabled = r.enabled, titles = r.titles, small = r.small, width = r.width, height = r.height}
    end
    return {preferences = prefs, shortcuts = shortcuts, rules = rules}
end

nextDecoded = nil
urlEvents["teja-settings"]()
local optInPayload = copySettings(capturedInitial)
optInPayload.preferences.tileAllApps = false
nextDecoded = optInPayload
-- Re-open with optInPayload as the response from TejaSettings.
local prevReloaded = reloaded
urlEvents["teja-settings"]()
pending()
assert(reloaded == prevReloaded + 1, "toggling tileAllApps off must trigger reload")
assert(not hs.window.filter.isGuiApp("Slack") and hs.window.filter.isGuiApp("Ghostty"),
    "opt-in mode must exclude non-opted-in apps like Slack")

local addAppPayload = copySettings(capturedInitial)
addAppPayload.preferences.tileAllApps = true
table.insert(addAppPayload.rules, {
    id = "com.apple.Notes", name = "Notes", enabled = true,
    titles = "", small = false, width = 520, height = 400,
})
nextDecoded = addAppPayload
prevReloaded = reloaded
urlEvents["teja-settings"]()
pending()
assert(reloaded == prevReloaded + 1, "adding a newly tiled app must trigger reload")
assert(stored["teja.appOverrides"]["com.apple.Notes"] == true, "newly added app override must be saved")
assert(hs.window.filter.isGuiApp("Slack"), "restoring tileAllApps must tile regular apps again")

-- Reset to defaults via TejaSettings payload clears overrides and restores defaults.
local customPayload = copySettings(capturedInitial)
customPayload.preferences.gap = 24
customPayload.preferences.tileAllApps = false
nextDecoded = customPayload
urlEvents["teja-settings"]()
pending()
assert(stored["teja.preferences"].gap == 24, "custom gap should persist before reset")

local resetPayload = copySettings(capturedInitial.defaults)
resetPayload.resetDefaults = true
nextDecoded = resetPayload
prevReloaded = reloaded
urlEvents["teja-settings"]()
pending()
assert(reloaded == prevReloaded + 1, "reset to defaults must trigger reload")
assert(stored["teja.preferences"].gap == 8 and stored["teja.preferences"].tileAllApps == true,
    "reset to defaults must restore default preferences")
assert(next(stored["teja.appOverrides"]) == nil and next(stored["teja.titleOverrides"]) == nil,
    "reset to defaults must clear custom app and title overrides")

-- Send window to Desktop (new / next) and cheatsheet HUD launch.
local spaceList, movedSpace, gotoTarget, cheatsheetArgs = {12, 13}, nil, nil, nil
hs.spaces.spacesForScreen = function() return spaceList end
hs.spaces.spaceType = function() return "user" end
hs.spaces.addSpaceToScreen = function() table.insert(spaceList, 14) return true end
hs.spaces.moveWindowToSpace = function(_, id) movedSpace = id end
hs.spaces.gotoSpace = function(id) gotoTarget = id end
focused = a
urlEvents["teja-action"]("teja-action", {action = "space_next"})
assert(movedSpace == 13 and gotoTarget == 13, "space_next must move and focus next user space")
urlEvents["teja-action"]("teja-action", {action = "space_2"})
assert(movedSpace == 13 and gotoTarget == 13, "space_2 must move and focus Desktop 2")
urlEvents["teja-action"]("teja-action", {action = "goto_space_1"})
assert(gotoTarget == 12, "goto_space_1 must switch to Desktop 1")
urlEvents["teja-action"]("teja-action", {action = "space_new"})
assert(movedSpace == 14 and gotoTarget == 14, "space_new must create, move to, and focus new space")

-- Snap window left half / maximize and move window to next display.
a.display = screen
b.display = screen
focused = a
urlEvents["teja-action"]("teja-action", {action = "snap_left"})
pending()
assert(a.rect.x == 0 and a.rect.w < 700 and b.rect.x > a.rect.w,
    "snap_left must snap focused window to left half while remaining window tiles around it")
urlEvents["teja-action"]("teja-action", {action = "snap_maximize"})
pending()
assert(a.rect.w == area.w and a.rect.h == area.h, "snap_maximize must fill screen area")

local secondDisplay = {id = function() return 2 end, frame = function() return {x = 1200, y = 0, w = 800, h = 600} end,
    fullFrame = function() return {x = 1200, y = 0, w = 800, h = 600} end}
hs.screen = {allScreens = function() return {screen, secondDisplay} end, mainScreen = function() return screen end}
function a:moveToScreen(target) self.display = target end
urlEvents["teja-action"]("teja-action", {action = "display_next"})
pending()
assert(a.display == secondDisplay and a.rect.x == 1200 and a.rect.w == 800,
    "display_next must move focused window to next display and tile it there")

local origTaskNew = hs.task.new
hs.task.new = function(bin, cb, args)
    cheatsheetArgs = args
    return {setInput = function(self) return self end, start = function() return true end, isRunning = function() return false end}
end
urlEvents["teja-action"]("teja-action", {action = "cheatsheet"})
assert(cheatsheetArgs and cheatsheetArgs[1] == "--cheatsheet", "cheatsheet action must launch TejaSettings --cheatsheet")
hs.task.new = origTaskNew

-- Runtime audit regressions.
-- Stale task exit callbacks must not forget a newer helper process (terminate() completes asynchronously).
do
    local launches, tasks = 0, {}
    hs.task.new = function(_, cb)
        local task = {cb = cb, dead = false}
        function task:setInput() return self end
        function task:start() launches = launches + 1; tasks[launches] = self; return true end
        function task:isRunning() return not self.dead end
        function task:terminate() self.dead = true end
        function task:pid() return 4242 end
        return task
    end
    hs.application.applicationForPID = function() return {activate = function() end} end
    local function press() urlEvents["teja-action"]("teja-action", {action = "cheatsheet"}) end
    press(); assert(launches == 1)
    press(); assert(tasks[1].dead and launches == 1, "second press closes the cheatsheet")
    press(); assert(launches == 2, "third press opens a fresh cheatsheet")
    tasks[1].cb(0, "")
    press()
    assert(launches == 2 and tasks[2].dead, "stale exit callback must not make the live cheatsheet untracked")

    launches, tasks = 0, {}
    nextDecoded = nil
    urlEvents["teja-settings"](); assert(launches == 1)
    tasks[1].dead = true -- exited, callback not delivered yet
    urlEvents["teja-settings"](); assert(launches == 2)
    tasks[1].cb(0, "")
    urlEvents["teja-settings"]()
    assert(launches == 2, "stale settings exit callback must not allow a duplicate Settings window")
    hs.task.new = origTaskNew
end

-- Two externally placed windows inside one debounce window must both be honored.
do
    local timers = {}
    local realAfter = hs.timer.doAfter
    hs.timer.doAfter = function(_, fn)
        local timer = {fn = fn}
        function timer:stop() self.stopped = true end
        table.insert(timers, timer)
        return timer
    end
    held = false
    clock = clock + 10000000000
    b.display, c.display = screen, screen
    pending()
    b.rect = {x = 301, y = 37, w = 211, h = 173}
    c.rect = {x = 611, y = 301, w = 223, h = 181}
    local movedB, movedC = b.rect, c.rect
    events.moved(b)
    events.moved(c)
    for _, timer in ipairs(timers) do if not timer.stopped then timer.fn() end end
    assert(b.rect == movedB and c.rect == movedC, "both externally placed windows must keep their frames")
    -- A closed window must not leave a placement timer behind.
    timers = {}
    clock = clock + 10000000000
    events.moved(b)
    events.closed(b)
    assert(timers[1].stopped, "closing a window must cancel its pending placement")
    hs.timer.doAfter = realAfter
end

-- Full-screen windows are never moved, resized or counted.
do
    local realAfter = hs.timer.doAfter
    local timers = {}
    hs.timer.doAfter = function(delay, fn)
        local timer = {fn = fn, delay = delay}
        function timer:stop() self.stopped = true end
        table.insert(timers, timer)
        return timer
    end
    local function settle()
        while #timers > 0 do
            local timer = table.remove(timers, 1)
            if not timer.stopped then timer.fn() end
        end
    end
    local screenFrame = {x = 0, y = 25, w = 1200, h = 675}
    local fullFrame = {x = 0, y = 0, w = 1200, h = 700}
    local activeSpace, spaceTypes = 12, {[12] = "user", [99] = "fullscreen"}
    local realActive, realType = hs.spaces.activeSpaceOnScreen, hs.spaces.spaceType
    hs.spaces.activeSpaceOnScreen = function() return activeSpace end
    hs.spaces.spaceType = function(id) return spaceTypes[id] end
    local display = {id = function() return 1 end, frame = function() return screenFrame end,
        fullFrame = function() return fullFrame end}
    local function act(action) urlEvents["teja-action"]("teja-action", {action = action}) end
    for key in pairs(windows) do windows[key] = nil end
    held, pointer = false, {x = 600, y = 300}
    local first, second = addWindow(11), addWindow(12)
    first.display, second.display = display, display
    focused = second
    events.changed()
    clock = clock + 10000000000
    settle()
    local tiled, other = second.rect, first.rect
    assert(tiled.x > 0 and other.w < 700, "precondition: two tiles")

    local function assertUntouched(label, frame)
        local writes, moved = second.writes, false
        function second:moveToScreen() moved = true end
        for _, action in ipairs({"snap_left", "snap_maximize", "snap_center", "float", "swap",
            "swap_left", "display_next", "space_next", "space_new", "retile"}) do
            act(action)
            settle()
        end
        second.moveToScreen = nil
        assert(second.writes == writes and second.rect == frame and not moved, label .. " window was moved")
    end

    -- Native full screen (green button, browser video): its own Space, flag set, windowMoved still delivered.
    local movedToSpace
    hs.spaces.moveWindowToSpace = function(window) movedToSpace = window end
    second.fullscreen, second.rect, activeSpace = true, {x = 0, y = 0, w = 1200, h = 700}, 99
    local full, writes = second.rect, first.writes
    clock = clock + 5000000000
    events.moved(second)
    events.changed()
    settle()
    assert(first.writes == writes, "windows behind a full-screen Space were moved")
    assertUntouched("native full-screen", full)
    assert(not movedToSpace, "a full-screen window cannot be sent to another Desktop")

    -- Back on the Desktop while the other app stays full screen: it is not counted.
    activeSpace = 12
    events.changed()
    settle()
    assert(first.rect.w == 1200, "a full-screen window must not be counted in the layout")

    -- Leaving full screen: no writes until the animation settles, then the old tile comes back.
    second.fullscreen, second.rect = false, {x = 100, y = 80, w = 900, h = 500}
    local midway = second.rect
    writes = second.writes
    events.moved(second)
    act("snap_left")
    events.changed()
    assert(second.writes == writes and second.rect == midway, "window was moved during the exit transition")
    second.rect = tiled
    settle()
    assert(second.rect.x == tiled.x and second.rect.w == tiled.w,
        "leaving full screen must return the window to its tile")
    assert(first.rect.w == other.w, "the neighbour must make room again")

    -- Full screen and straight back: the neighbour must not expand and then shrink again mid-animation.
    second.fullscreen, second.rect, activeSpace = true, {x = 0, y = 0, w = 1200, h = 700}, 99
    events.moved(second)
    events.changed()
    settle()
    second.fullscreen, second.rect, activeSpace = false, tiled, 12
    writes = first.writes
    events.moved(second)
    events.changed()
    for _, timer in ipairs(timers) do
        if timer.delay < 1 and not timer.stopped then timer.stopped = true; timer.fn() end
    end
    assert(first.writes == writes, "the layout changed during the exit transition")
    settle()

    -- Borderless full screen (games, non-native full screen) reports isFullScreen=false.
    clock = clock + 5000000000
    second.rect = {x = 0, y = 0, w = 1200, h = 700}
    full = second.rect
    events.moved(second)
    events.changed()
    settle()
    assertUntouched("borderless full-screen", full)
    assert(first.rect.w == 1200, "a borderless full-screen window must not be counted")
    second.rect = tiled
    events.moved(second)
    events.changed()
    settle()
    assert(second.rect.x == tiled.x and first.rect.w == other.w, "borderless window must rejoin its tile")

    -- With menu bar and Dock hidden, a lone maximized tile has the same frame but is still tiled.
    screenFrame = fullFrame
    windows[2] = nil
    events.changed()
    settle()
    assert(first.rect.w == 1200 and first.rect.h == 700)
    windows[2] = second
    events.changed()
    settle()
    assert(first.rect.w < 700, "Teja's own maximized tile must not count as full screen")
    -- A tiled window that jumps to cover that screen is full screen.
    clock = clock + 5000000000
    second.rect = {x = 0, y = 0, w = 1200, h = 700}
    full, writes = second.rect, second.writes
    events.moved(second)
    events.changed()
    settle()
    assert(second.writes == writes and second.rect == full and first.rect.w == 1200)

    hs.spaces.activeSpaceOnScreen, hs.spaces.spaceType = realActive, realType
    hs.timer.doAfter = realAfter
end

-- display_next on a window without an Accessibility id must be a no-op, not a Lua error.
do
    local idless = {id = function() return nil end, isFullScreen = function() return false end, application = function() return app end,
        screen = function() return screen end, frame = function() return {x = 0, y = 0, w = 10, h = 10} end,
        moveToScreen = function() error("must not move") end}
    focused = idless
    assert(pcall(urlEvents["teja-action"], "teja-action", {action = "display_next"}))
end

-- Pausing is per Desktop: each display's Space is paused on its own and survives reloads.
do
    local realAfter, realGet = hs.timer.doAfter, filter.getWindows
    local timers = {}
    hs.timer.doAfter = function(_, fn)
        local timer = {fn = fn}
        function timer:stop() self.stopped = true end
        table.insert(timers, timer)
        return timer
    end
    local function settle()
        clock = clock + 10000000000
        while #timers > 0 do
            local timer = table.remove(timers, 1)
            if not timer.stopped then timer.fn() end
        end
    end
    local function display(id, x)
        local rect = {x = x, y = 0, w = 1000, h = 700}
        return {id = function() return id end, frame = function() return rect end, fullFrame = function() return rect end}
    end
    local left, right = display(1, 0), display(2, 1000)
    -- Desktop 1 has no UUID on a real Mac.
    local spaces = {[1] = {{ManagedSpaceID = 1, uuid = ""}, {ManagedSpaceID = 5, uuid = "FIVE"}},
        [2] = {{ManagedSpaceID = 30, uuid = "RIGHT"}}}
    local active, mouseScreen, switched = {[1] = 1, [2] = 30}, left, nil
    hs.spaces.activeSpaceOnScreen = function(target) return active[target:id()] end
    hs.spaces.windowSpaces = function(window) return {window.space} end
    hs.spaces.data_managedDisplaySpaces = function() return {{Spaces = spaces[1]}, {Spaces = spaces[2]}} end
    hs.spaces.watcher = {new = function(fn)
        switched = fn
        return {start = function(self) return self end, stop = function() end}
    end}
    hs.screen = {mainScreen = function() return focused.display end}
    hs.mouse.getCurrentScreen = function() return mouseScreen end
    filter.getWindows = function()
        local allowed = {}
        for _, window in pairs(windows) do
            if window.space == active[window.display:id()] then table.insert(allowed, window) end
        end
        table.sort(allowed, function(x, y) return x:id() < y:id() end)
        return allowed
    end
    local function place(id, target, space)
        local window = addWindow(id)
        window.display, window.space = target, space
        return window
    end
    local function act(action) urlEvents["teja-action"]("teja-action", {action = action}); settle() end
    local function drag(window, rect, point)
        held, window.rect, pointer = true, rect, point
        tap({getType = function() return 2 end, location = function() return point end})
        events.moved(window)
        held = false
        tap({getType = function() return 1 end, location = function() return point end})
        settle()
    end

    for key in pairs(windows) do windows[key] = nil end
    for key in pairs(stored) do stored[key] = nil end
    held = false
    local one, two = place(41, left, 1), place(42, left, 1)
    local far, farther = place(43, right, 30), place(44, right, 30)
    focused = one
    hs.shutdownCallback = nil
    dofile("./init.lua")
    settle()
    assert(one.rect.w < 600 and two.rect.x > one.rect.x and far.rect.w < 600, "precondition: both displays tiled")

    hotkeys["ctrl+alt+shift+p"]()
    settle()
    assert(menuTitle == "Paused" and #stored["teja.pausedDesktops"] == 1 and alert:find("this Desktop", 1, true))

    -- Windows on the paused Desktop move freely; a drop onto a neighbour does not swap them.
    local neighbour, free = two.rect, {x = 520, y = 200, w = 300, h = 250}
    drag(one, free, {x = 700, y = 215})
    assert(one.rect == free and two.rect == neighbour, "a paused window was moved")
    events.changed()
    settle()
    for _, action in ipairs({"retile", "swap", "swap_right", "split"}) do act(action) end
    assert(one.rect == free and two.rect == neighbour, "a tiling command moved a paused Desktop's window")
    local added = place(45, left, 1)
    added.rect = {x = 60, y = 60, w = 320, h = 240}
    local opened = added.rect
    events.changed()
    settle()
    assert(added.rect == opened, "a new window on a paused Desktop was tiled")

    -- The other display keeps tiling.
    windows[4] = nil
    events.closed(farther)
    events.changed()
    settle()
    assert(far.rect.w == 1000 and one.rect == free, "the other display must keep tiling")
    focused = far
    switched()
    assert(menuTitle == nil, "the indicator follows the display in use")
    mouseScreen = left
    menuItem(menu(), "Resume tiling on this Desktop")
    mouseScreen = right
    menuItem(menu(), "Pause tiling on this Desktop")
    focused = one
    switched()
    assert(menuTitle == "Paused")

    -- Another Desktop on the same display tiles, and switching back leaves the paused one alone.
    active[1] = 5
    local five = place(46, left, 5)
    focused = five
    switched()
    settle()
    assert(menuTitle == nil and five.rect.w == 1000 and one.rect == free)
    -- The window list can still hold the paused Desktop's windows right after a switch.
    local listed = filter.getWindows
    filter.getWindows = function() return {one, two, added, five} end
    events.changed()
    settle()
    assert(one.rect == free and added.rect == opened, "a lagging window list moved paused windows")
    filter.getWindows = listed
    active[1] = 1
    focused = one
    switched()
    settle()
    assert(menuTitle == "Paused" and one.rect == free and added.rect == opened)

    -- A reload restores the pause, even after macOS renumbers a Desktop.
    focused = five
    active[1] = 5
    switched()
    act("pause_on")
    local parked = {x = 30, y = 40, w = 500, h = 400}
    five.rect = parked
    hs.shutdownCallback()
    hs.shutdownCallback = nil
    spaces[1][2].ManagedSpaceID, active[1], five.space = 77, 77, 77
    dofile("./init.lua")
    settle()
    assert(menuTitle == "Paused" and five.rect == parked, "the pause must survive a reload and a new Space id")
    act("resume")
    assert(menuTitle == nil and five.rect.w == 1000, "resume must re-tile")

    active[1], focused = 1, one
    switched()
    settle()
    assert(one.rect == free, "Desktop 1 stays paused")
    act("pause")
    assert(one.rect ~= free and two.rect.w < 600 and added.rect ~= opened and menuTitle == nil,
        "toggling again must re-tile the Desktop, including windows opened while paused")

    -- The pause on all Desktops is separate, and resuming this Desktop lifts it.
    act("pause_all")
    assert(menuTitle == "Paused")
    act("resume_all")
    assert(menuTitle == nil)
    act("toggle_pause_all")
    act("resume")
    assert(menuTitle == nil)

    -- An explicit float stays floated through a pause.
    focused = one
    act("float")
    act("pause_on")
    local floating = {x = 90, y = 90, w = 260, h = 200}
    one.rect = floating
    act("resume")
    assert(one.rect == floating, "resume must not tile an explicitly floated window")

    hs.timer.doAfter, filter.getWindows = realAfter, realGet
end

print("Split, release, close, display resize, directional swap, native snap reservation, resize, reload, and minimum-size, external placement, multi-display, Desktop move, per-Desktop pause, cheatsheet, and settings rule checks passed")
