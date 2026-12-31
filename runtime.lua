local folder = debug.getinfo(1, "S").source:match("^@(.*[/])") or "./"
local Layout = dofile(folder .. "layout.lua")
local Rules = dofile(folder .. "rules.lua")
local Session = dofile(folder .. "session.lua")
if not hs then return end

-- Carry settings saved before the rename from Tiles to Teja.
for _, name in ipairs({"preferences", "shortcuts", "session", "appOverrides", "titleOverrides", "popupSizes"}) do
    local legacy = hs.settings.get("tiles." .. name)
    if legacy ~= nil then
        if hs.settings.get("teja." .. name) == nil then hs.settings.set("teja." .. name, legacy) end
        hs.settings.clear("tiles." .. name)
    end
end

local defaultPreferences = {gap = 8, padding = 0, stacked = false, color = "#59b8ff", opacity = 20, preview = true, titleDelay = 650, retileNativeSnap = true, autoFloatManual = false, resizeNeighbors = true,
    fitOversize = true, floatOversize = true, restoreLayouts = true, retileOnDisplayChange = true, tileAllApps = true, diagnostics = false, animationMs = 0}
local preferences = {}
for key, value in pairs(defaultPreferences) do preferences[key] = value end
for key, value in pairs(hs.settings.get("teja.preferences") or {}) do preferences[key] = value end

-- Keys are opted-in bundle IDs. Values are case-insensitive title fragments to skip.
local apps = {
    ["com.apple.Terminal"] = {},
    ["com.mitchellh.ghostty"] = {},
    ["com.google.Chrome"] = {"Google Meet", "Meet - ", "Zoom Meeting", "Microsoft Teams -", "DevTools"},
}
local defaultFloatedApps = {
    ["com.apple.systempreferences"] = true,
    ["com.apple.calculator"] = true,
    ["com.apple.ActivityMonitor"] = true,
    ["com.apple.finder"] = true,
    ["com.1password.1password"] = true,
    ["com.microsoft.teams2"] = true,
    ["us.zoom.xos"] = true,
    ["com.granola.app"] = true,
    ["com.electron.wispr-flow"] = true,
    ["com.raycast.macos"] = true,
    ["com.abueammar.tinycast"] = true,
    ["org.hammerspoon.Hammerspoon"] = true,
    ["local.teja.settings"] = true,
}

-- Hammerspoon's window filter asks other apps for windows on the main thread.
local accessibility = hs.axuielement and hs.axuielement.systemWideElement()
if accessibility then accessibility:setTimeout(1) end
local floated, previous, order, placed = {}, {}, {}, {}
local nextOrder = 0
local trees, rendered = {}, {}
local appOverrides = hs.settings.get("teja.appOverrides") or {}
local function appEnabled(bundle)
    if not bundle or bundle == "org.hammerspoon.Hammerspoon" or bundle == "local.teja.settings" then
        return false
    end
    local override = appOverrides[bundle]
    if override ~= nil then return override end
    if preferences.tileAllApps then return not defaultFloatedApps[bundle] end
    return apps[bundle] ~= nil
end
local function isRegularApp(app)
    return not app.kind or app:kind() == 1
end
-- The window filter otherwise registers every running app and scans it over Accessibility.
local guiApp = hs.window.filter.isGuiApp
if guiApp then
    hs.window.filter.isGuiApp = function(name)
        if not name or not guiApp(name) then return false end
        local app = hs.application.get(name)
        local bundle = app and app:bundleID()
        if bundle then
            if preferences.tileAllApps and not isRegularApp(app) then return false end
            return appEnabled(bundle)
        end
        if hs.application.runningApplications then
            for _, running in ipairs(hs.application.runningApplications()) do
                if running:name() == name
                    and (not preferences.tileAllApps or isRegularApp(running))
                    and appEnabled(running:bundleID()) then
                    return true
                end
            end
        end
        return false
    end
end
local filter = hs.window.filter.new()
    :setOverrideFilter({currentSpace = true, visible = true, fullscreen = false})
-- filter:isWindowAllowed() is always false for a subscribed filter: Hammerspoon keys by object but looks up by id.
local function tracked(window)
    local id = window:id()
    for _, other in ipairs(filter:getWindows()) do
        if other:id() == id then return true end
    end
    return false
end
local titleOverrides = hs.settings.get("teja.titleOverrides") or {}
local popupSizes = hs.settings.get("teja.popupSizes") or {}
local firstSeen, openingSizes, snappedSides, minimumSizes = {}, {}, {}, {}
local admissionTimer

local function titleRules(bundle)
    return titleOverrides[bundle] or apps[bundle] or {}
end

local function saveTitleRules(bundle, rules)
    titleOverrides[bundle] = rules
    hs.settings.set("teja.titleOverrides", titleOverrides)
end

local function desktopKey(screen)
    local space = hs.spaces.activeSpaceOnScreen(screen)
    if space then return screen:id() .. ":" .. space end
end
local paused, pending, stacked = false, nil, preferences.stacked
local heldWindow, queuedReflow, settlingSnap
local lastPointerDrag, placementTimers = 0, {}
local selfMovedAt = {}
local trace, tracedStatus = {}, {}

local pid = hs.processInfo and hs.processInfo.processID
local restored = preferences.restoreLayouts and Session.restore(hs.settings.get("teja.session"), pid)
if pid then hs.settings.clear("teja.session") end
if restored then
    trees, nextOrder, paused = restored.trees, restored.nextOrder, restored.paused
    for _, saved in ipairs(restored.windows) do
        local id = saved.id
        placed[id], order[id], snappedSides[id] = saved, saved.order, saved.snap
        if saved.floating ~= "minimum" then floated[id] = saved.floating end
    end
end
local displayWatcher, spaceWatcher
local previousShutdown = hs.shutdownCallback
hs.shutdownCallback = function()
    if accessibility then accessibility:setTimeout(0) end
    if displayWatcher then displayWatcher:stop() end
    if spaceWatcher then spaceWatcher:stop() end
    if pid then
        if preferences.restoreLayouts then
            hs.settings.set("teja.session", Session.capture(pid, trees, placed, order, floated, snappedSides, nextOrder, paused))
        else
            hs.settings.clear("teja.session")
        end
    end
    if previousShutdown then previousShutdown() end
end

-- Native full screen is an Accessibility flag. Borderless full screen (games, non-native) only shows in the frame.
local function coversScreen(window)
    local screen = window:screen()
    if not screen then return false end
    local frame, full = window:frame(), screen:fullFrame()
    if Layout.frameChanged(frame, full) then return false end
    if Layout.frameChanged(screen:frame(), full) then return true end
    -- With the menu bar and Dock hidden a maximized tile looks the same, so it must have grown on its own.
    local last = placed[window:id()]
    return last ~= nil and Layout.frameChanged(last.frame, frame)
end

local schedule
-- leaving[id] holds a timer while macOS animates a window out of full screen.
local wasFullScreen, leaving = {}, {}
local function fullScreen(window)
    local id = window:id()
    if window:isFullScreen() or coversScreen(window) then
        if id then
            wasFullScreen[id] = true
            if leaving[id] then leaving[id]:stop(); leaving[id] = nil end
        end
        return true
    end
    if id and wasFullScreen[id] then
        wasFullScreen[id] = nil
        leaving[id] = hs.timer.doAfter(1, function()
            leaving[id], previous = nil, {}
            schedule()
        end)
    end
    return leaving[id] ~= nil
end

local function exclusion(window)
    local app = window:application()
    local bundle, id = app and app:bundleID(), window:id()
    if not id or not appEnabled(bundle) then return "App is set to float" end
    if fullScreen(window) then return "Full screen" end
    local popup = popupSizes[bundle]
    return Rules.exclusion({enabled=true, titles=titleRules(bundle), popup=popup}, {
        standard=window:isStandard(), title=window:title() or "",
        size=popup and (openingSizes[id] or window:frame()),
    })
end

local function eligible(window)
    return not exclusion(window)
end

local function protected(id)
    return floated[id] == true or floated[id] == "minimum"
end

-- Desktops paused one at a time. `paused` further down pauses all of them.
local pausedDesktops = hs.settings.get("teja.pausedDesktops") or {}

-- Space ids paused now. Matched by UUID on every call, so a renumbered Desktop stays paused.
local function pausedSpaces()
    if #pausedDesktops == 0 then return {} end
    local displays = hs.spaces.data_managedDisplaySpaces and hs.spaces.data_managedDisplaySpaces()
    return Session.pausedSpaces(pausedDesktops, displays)
end

local function desktopPaused(screen)
    local space = screen and hs.spaces.activeSpaceOnScreen(screen)
    return space ~= nil and pausedSpaces()[space] == true
end

local function onPausedDesktop(window)
    if #pausedDesktops == 0 then return false end
    -- The window's own Space, since the filter's window list can lag a Desktop switch.
    local spaces = hs.spaces.windowSpaces and hs.spaces.windowSpaces(window)
    if spaces and #spaces == 1 then return pausedSpaces()[spaces[1]] == true end
    return desktopPaused(window:screen())
end

-- Forget where Teja put a window, so resuming tiles it again. Explicit floats stay floated.
local function release(id)
    placed[id], snappedSides[id], minimumSizes[id] = nil, nil, nil
    if floated[id] ~= true then floated[id] = nil end
end

local function windowStatus(window)
    if not window then return "No focused window" end
    local reason = exclusion(window)
    if reason then return reason end
    if onPausedDesktop(window) then return "Tiling is paused on this Desktop" end
    local id = window:id()
    if snappedSides[id] == "placed" then return "Placed by another app" end
    if snappedSides[id] then return "Positioned by macOS snap" end
    if floated[id] == true then return "Floated for this window" end
    if floated[id] == "minimum" then return "Window did not fit the tile’s minimum size" end
    if floated[id] then return "Manually positioned" end
    if order[id] then return "Tiled" end
    return "Waiting for placement"
end

local function diagnose(message, window)
    if not preferences.diagnostics then return end
    if window then
        local app = window:application()
        message = ("%s #%s: %s"):format(app and app:name() or "Window", tostring(window:id()), message)
    end
    local entry = os.date("%H:%M:%S") .. " " .. message
    print("Teja: " .. entry)
    table.insert(trace, entry)
    if #trace > 80 then table.remove(trace, 1) end
end

local function diagnoseStatus(window, status)
    if not preferences.diagnostics then return end
    local id = window:id()
    if id and tracedStatus[id] ~= status then
        tracedStatus[id] = status
        diagnose(status:match("^Title matches") and "Title matches a float rule" or status, window)
    end
end

local function visibleDiagnostics()
    local lines, observed = {}, {}
    local frontmost = hs.application.frontmostApplication()
    local activeBundle = frontmost and frontmost:bundleID()
    local function watched(app)
        return app and (appEnabled(app:bundleID()) or app:bundleID() == activeBundle)
    end
    local function report(window, status)
        local app, id = window:application(), window:id()
        if not app or not id then return end
        if status:match("^Title matches") then status = "Title matches a float rule" end
        local frame = window:frame()
        table.insert(lines, ("%s #%s: %s (%d,%d %dx%d)"):format(app:name(), id, status,
            math.floor(frame.x), math.floor(frame.y), math.floor(frame.w), math.floor(frame.h)))
    end
    for _, window in ipairs(filter:getWindows()) do
        if window:id() then observed[window:id()] = true end
        local app = window:application()
        if watched(app) and window:isStandard() then report(window, windowStatus(window)) end
    end
    for _, window in ipairs(hs.window.visibleWindows()) do
        local app, id = window:application(), window:id()
        if id and not observed[id] and watched(app) and window:isStandard() then
            report(window, "Visible but absent from the active Desktop window filter")
        end
    end
    return table.concat(lines, "\n")
end

local function manuallyPlaced(window, screen)
    local last = placed[window:id()]
    return last and screen and last.screen == screen:id()
        and not Layout.frameChanged(last.area, screen:frame())
        and Layout.frameChanged(last.frame, window:frame())
end

local function remember(window, screen)
    local app = window:application()
    placed[window:id()] = {screen = screen:id(), area = screen:frame(), frame = window:frame(),
        owner = app and app:pid()}
end

local function placementDuration(before, after)
    if math.abs(before.w - after.w) <= 2 and math.abs(before.h - after.h) <= 2 then
        return preferences.animationMs / 1000
    end
    return 0
end

local function swapOrder(first, second, screen)
    order[first], order[second] = order[second], order[first]
    local key = desktopKey(screen)
    if trees[key] then
        trees[key] = Layout.mapTiles(trees[key], function(id)
            if id == first then return second end
            if id == second then return first end
            return id
        end)
    end
    previous[screen:id()] = nil
end

local function onFullScreenSpace(screen)
    local space = hs.spaces.spaceType and hs.spaces.activeSpaceOnScreen(screen)
    return space and hs.spaces.spaceType(space) == "fullscreen"
end

local function reflow()
    -- The timer that ends a full-screen exit schedules the next reflow.
    if next(leaving) then return end
    if settlingSnap or hs.eventtap.checkMouseButtons().left then
        queuedReflow = true
        return
    end
    queuedReflow = nil
    if admissionTimer then admissionTimer:stop(); admissionTimer = nil end
    local now = hs.timer.absoluteTime()
    local nextAdmission, rejected
    local displays, nextMembership, reserved = {}, {}, {}
    for _, window in ipairs(filter:getWindows(hs.window.filter.sortByCreated)) do
        local windowID, app = window:id(), window:application()
        local saved = windowID and placed[windowID]
        if saved and saved.owner and (not app or saved.owner ~= app:pid()) then
            placed[windowID], order[windowID], floated[windowID], snappedSides[windowID] = nil, nil, nil, nil
        end
        if windowID and not firstSeen[windowID] then firstSeen[windowID] = now end
        local reason = exclusion(window)
        if reason then
            if reason ~= "App is set to float" then diagnoseStatus(window, reason) end
        else
            local bundle = app and app:bundleID()
            local remaining = preferences.titleDelay - (now - firstSeen[windowID]) / 1000000
            local settle = not order[windowID] and (#titleRules(bundle) > 0 or popupSizes[bundle]) and remaining > 0
            local screen = window:screen()
            diagnoseStatus(window, settle and "Waiting for new-window grace"
                or (not screen and "No eligible display") or windowStatus(window))
            if settle then
                nextAdmission = math.min(nextAdmission or remaining, remaining)
            elseif screen and not openingSizes[windowID] then
                openingSizes[windowID] = window:frame()
            end
            if windowID and onPausedDesktop(window) then
                release(windowID)
            elseif not settle and screen and floated[windowID] then
                if not placed[windowID] then remember(window, screen) end
                local side, last = snappedSides[windowID], placed[windowID]
                if preferences.retileNativeSnap and side and last.screen == screen:id()
                    and not Layout.frameChanged(last.frame, window:frame()) then
                    local id = screen:id()
                    reserved[id] = reserved[id] or {}
                    table.insert(reserved[id], last.frame)
                end
            elseif not settle and preferences.autoFloatManual and manuallyPlaced(window, screen) then
                floated[windowID] = "manual"
                remember(window, screen)
            elseif not settle and screen then
                local id = screen:id()
                displays[id] = displays[id] or {screen = screen, windows = {}, ids = {}}
                local group = displays[id]
                table.insert(group.windows, window)
                if not order[windowID] then
                    nextOrder = nextOrder + 1
                    order[windowID] = nextOrder
                end
            end
        end
    end

    for id, group in pairs(displays) do
        -- The filter's cached window list can lag the switch to a full-screen Space.
        if onFullScreenSpace(group.screen) or desktopPaused(group.screen) then goto continue end
        table.sort(group.windows, function(a, b) return order[a:id()] < order[b:id()] end)
        for _, window in ipairs(group.windows) do table.insert(group.ids, window:id()) end
        local area = group.screen:frame()
        local key = desktopKey(group.screen)
        local padding = math.min(preferences.padding, math.floor((math.min(area.w, area.h) - 1) / 2))
        local inner = {x=area.x+padding, y=area.y+padding, w=area.w-2*padding, h=area.h-2*padding}
        local bounds = reserved[id]
        local regions = bounds and Layout.freeRegions(inner, bounds, preferences.gap) or {inner}
        local signatureParts = {key or id, table.concat(group.ids, ",")}
        for _, rect in ipairs(regions) do
            table.insert(signatureParts, table.concat({rect.x, rect.y, rect.w, rect.h}, ","))
        end
        local signature = table.concat(signatureParts, ":")
        nextMembership[id] = signature
        if previous[id] ~= signature and #regions > 0 then
            local renderTree = #regions == 1 and Layout.defaultTree(group.ids, stacked)
            local frames = Layout.regionFrames(regions, #group.windows, stacked, preferences.gap)
            inner = regions[1]
            if #regions == 1 and trees[key] then
                local byID, present = {}, {}
                for _, windowID in ipairs(group.ids) do present[windowID] = true end
                local canonical = trees[key]
                local tree = Layout.mapTiles(canonical, function(windowID)
                    if present[windowID] then
                        present[windowID] = nil
                        return windowID
                    end
                end)
                Layout.treeFrames(tree, inner, byID, preferences.gap)
                for _, windowID in ipairs(group.ids) do
                    if present[windowID] then
                        if tree then
                            local anchor
                            for i = #group.ids, 1, -1 do
                                if byID[group.ids[i]] then anchor = group.ids[i]; break end
                            end
                            local rect = byID[anchor]
                            local function insert(leaf)
                                if leaf == anchor then return {leaf, windowID, axis = rect.w >= rect.h and "x" or "y"} end
                                return leaf
                            end
                            tree = Layout.mapTiles(tree, insert)
                            canonical = Layout.mapTiles(canonical, insert)
                        else
                            tree = windowID
                            canonical = {canonical, windowID, axis = inner.w >= inner.h and "x" or "y"}
                        end
                        Layout.treeFrames(tree, inner, byID, preferences.gap)
                    end
                end
                renderTree = tree
                trees[key] = canonical
                for index, windowID in ipairs(group.ids) do frames[index] = byID[windowID] end
            end
            rendered[id] = renderTree and {key = key, tree = renderTree, area = inner} or nil
            for index, window in ipairs(group.windows) do
                local frame = frames[index]
                if frame and frame.h > 0 and frame.w > 0 then
                    local before = window:frame()
                    if Layout.frameChanged(before, frame) then
                        selfMovedAt[window:id()] = hs.timer.absoluteTime()
                        window:setFrame(frame, placementDuration(before, frame))
                    end
                    local actual = window:frame()
                    local tooWide, tooTall = actual.w > frame.w + 8, actual.h > frame.h + 8
                    if tooWide or tooTall then
                        local windowID = window:id()
                        local minimum = minimumSizes[windowID] or {w=0,h=0}
                        if tooWide then minimum.w = math.max(minimum.w, actual.w) end
                        if tooTall then minimum.h = math.max(minimum.h, actual.h) end
                        minimumSizes[windowID] = minimum
                        diagnose(("Rejected tile %dx%d; app returned %dx%d"):format(
                            math.floor(frame.w), math.floor(frame.h), math.floor(actual.w), math.floor(actual.h)), window)
                        local target = preferences.fitOversize and Layout.largerSlot(frames, index, minimum, function(other)
                            local otherID = group.ids[other]
                            return not floated[otherID] and Layout.fits(frame, minimumSizes[otherID])
                        end)
                        local fitted = not target and preferences.fitOversize and key and #regions == 1
                            and Layout.fitTree(group.ids, minimumSizes, inner, preferences.gap, stacked)
                        if target or fitted or preferences.floatOversize then
                            if Layout.frameChanged(before, actual) then window:setFrame(before, 0) end
                            rejected = true
                        end
                        if target or fitted then
                            if target then
                                swapOrder(windowID, group.ids[target], group.screen)
                            else
                                trees[key] = fitted
                            end
                            nextMembership[id] = nil
                            remember(window, group.screen)
                            diagnose(target and "Retrying in a larger tile" or "Resizing the grid to fit the window", window)
                            break
                        elseif preferences.floatOversize then
                            floated[windowID] = "minimum"
                        end
                    end
                    remember(window, group.screen)
                    diagnoseStatus(window, windowStatus(window))
                else
                    diagnoseStatus(window, "No usable tile in the remaining area")
                end
            end
        elseif #regions == 0 then
            for _, window in ipairs(group.windows) do diagnoseStatus(window, "macOS snap occupies the display") end
        end
        ::continue::
    end
    previous = nextMembership
    if nextAdmission or rejected then
        admissionTimer = hs.timer.doAfter(rejected and 0 or nextAdmission / 1000, function()
            admissionTimer = nil
            if not paused then reflow() end
        end)
    end
end

function schedule()
    if paused then return end
    if pending then pending:stop() end
    -- shortcut: 250 ms lets most titles settle, add an app-specific delay if needed.
    pending = hs.timer.doAfter(0.25, function()
        pending = nil
        reflow()
    end)
end

local menu = hs.menubar.new()
local function currentScreen()
    local window = hs.window.focusedWindow()
    return (window and window:isStandard() and window:screen())
        or (hs.screen and hs.screen.mainScreen and hs.screen.mainScreen())
        or (window and window:screen())
end

local function updateIndicator()
    if not menu then return end
    local here = not paused and desktopPaused(currentScreen())
    menu:setTitle((paused or here) and "Paused" or nil)
    menu:setTooltip(paused and "Teja (paused)" or here and "Teja (paused on this Desktop)" or "Teja")
end

local screenWatcher = hs.screen and hs.screen.watcher
if screenWatcher then
    -- The second form also reports focus moving to another display, with a true argument.
    displayWatcher = (screenWatcher.newWithActiveScreen or screenWatcher.new)(function(activeOnly)
        updateIndicator()
        if not activeOnly and preferences.retileOnDisplayChange then schedule() end
    end):start()
end
spaceWatcher = hs.spaces.watcher and hs.spaces.watcher.new(function()
    updateIndicator()
    schedule()
end):start()

local events = hs.window.filter
filter:subscribe({events.windowsChanged, events.windowTitleChanged}, schedule)
-- Track closes outside the current Desktop so a recycled window ID cannot stay floated.
local lifetime = hs.window.filter.new()
lifetime:subscribe(events.windowDestroyed, function(window)
    local id = window:id()
    if id then
        floated[id] = nil
        order[id] = nil
        placed[id] = nil
        firstSeen[id], openingSizes[id], snappedSides[id], tracedStatus[id], minimumSizes[id] = nil, nil, nil, nil, nil
        selfMovedAt[id], wasFullScreen[id] = nil, nil
        if leaving[id] then leaving[id]:stop(); leaving[id] = nil; schedule() end
        if placementTimers[id] then placementTimers[id]:stop(); placementTimers[id] = nil end
        for key, tree in pairs(trees) do
            trees[key] = Layout.mapTiles(tree, function(leaf) if leaf ~= id then return leaf end end)
        end
    end
end)

local function exchangeFrames(window, other, original, screen)
    floated[window:id()], floated[other:id()] = "manual", "manual"
    snappedSides[window:id()], snappedSides[other:id()] = nil, nil
    local target = other:frame()
    local now = hs.timer.absoluteTime()
    selfMovedAt[window:id()], selfMovedAt[other:id()] = now, now
    window:setFrame(target, placementDuration(window:frame(), target))
    other:setFrame(original, placementDuration(target, original))
    remember(window, screen)
    remember(other, screen)
end

local function dropTarget(window, point)
    if paused or not window or not eligible(window) or onPausedDesktop(window) then return end
    local id, screen = window:id(), window:screen()
    local last = placed[id]
    if floated[id] or not last or not manuallyPlaced(window, screen) then return end

    local current = window:frame()
    -- shortcut: only infer a drop well inside a tile, use a gesture if exact drops are needed.
    if not Layout.inside(screen:fullFrame(), point, 20) or not Layout.inside(current, point, 0)
        or Layout.inside(last.frame, point, 0)
        or (math.abs(current.x - last.frame.x) <= 8 and math.abs(current.y - last.frame.y) <= 8) then return end

    for _, other in ipairs(filter:getWindows()) do
        local otherID, otherScreen = other:id(), other:screen()
        if otherID ~= id and not protected(otherID) and otherScreen
            and otherScreen:id() == screen:id() and eligible(other)
            and Layout.inside(other:frame(), point, 12) then return other end
    end
end

local function splitDrop(window, other, screen, axis, first)
    local key = desktopKey(screen)
    local source, target = window:id(), other:id()
    local tree = trees[key]
    if not tree then
        local ids = {}
        for _, candidate in ipairs(filter:getWindows(hs.window.filter.sortByCreated)) do
            local id, candidateScreen = candidate:id(), candidate:screen()
            if candidateScreen and candidateScreen:id() == screen:id() and eligible(candidate)
                and id ~= source and (id == target or not floated[id]) then
                table.insert(ids, id)
            end
        end
        table.sort(ids, function(a, b) return (order[a] or math.huge) < (order[b] or math.huge) end)
        tree = Layout.defaultTree(ids, stacked)
    end

    local inserted = false
    tree = Layout.mapTiles(tree, function(id)
        if id == source then return end
        if id == target then
            inserted = true
            return {first and source or target, first and target or source, axis = axis}
        end
        return id
    end)
    if not inserted then return false end
    trees[key] = tree
    floated[source], floated[target] = nil, nil
    placed[source], placed[target] = nil, nil
    previous[screen:id()] = nil
    reflow()
    return true
end

local function finishMove(window, point)
    if paused or not eligible(window) then return end
    if onPausedDesktop(window) then
        schedule()
        return
    end
    local id, screen = window:id(), window:screen()
    local last = placed[id]
    if not screen or not last then return end
    local frame = window:frame()
    local full = screen:fullFrame()
    local edge = point and (not Layout.inside(full, point, 20)
        or not Layout.inside(screen:frame(), point, 20))
    if not edge and not Layout.frameChanged(last.frame, frame) then return end
    local oldSide = snappedSides[id]
    local other = dropTarget(window, point)
    local resized = math.abs(frame.w - last.frame.w) > 2 or math.abs(frame.h - last.frame.h) > 2
    -- A half-screen resize can settle after the pointer has left the snap zone.
    local side
    local sameOuterEdge = math.abs(frame.x - last.frame.x) <= 3
        or math.abs(frame.x + frame.w - last.frame.x - last.frame.w) <= 3
    if (resized or not other) and (edge or not resized or not sameOuterEdge or math.abs(frame.h - last.frame.h) > 3) then
        side = Layout.nativeSnap(frame, screen:frame(), 32, edge) or Layout.nativeSnap(frame, full, 32, edge)
    end
    snappedSides[id] = side
    if side then
        floated[id] = floated[id] or "manual"
        remember(window, screen)
        diagnose(("Accepted macOS %s snap at (%d, %d), %dx%d"):format(side,
            math.floor(frame.x), math.floor(frame.y), math.floor(frame.w), math.floor(frame.h)), window)
        if preferences.retileNativeSnap then reflow() end
        return
    end
    if floated[id] then
        remember(window, screen)
        if oldSide and preferences.retileNativeSnap then reflow() end
        return
    end
    local display = rendered[screen:id()]
    local key = desktopKey(screen)
    if preferences.resizeNeighbors and resized and not floated[id] and display and key and display.key == key then
        local tree = Layout.mapTiles(display.tree, function(leaf) return leaf end)
        if Layout.resizeTree(tree, id, display.area, last.frame, frame, preferences.gap) then
            trees[key] = tree
            previous[screen:id()] = nil
            remember(window, screen)
            reflow()
            return
        end
        if not preferences.autoFloatManual then
            previous[screen:id()] = nil
            remember(window, screen)
            reflow()
            return
        end
    end
    if other then
        local otherID = other:id()
        local axis, first = Layout.dropRegion(other:frame(), point)
        if axis and desktopKey(screen) and splitDrop(window, other, screen, axis, first) then return end
        if floated[id] or floated[otherID] or manuallyPlaced(other, screen) then
            exchangeFrames(window, other, placed[id].frame, screen)
        else
            swapOrder(id, otherID, screen)
            remember(window, screen)
            reflow()
        end
        return
    end
    if not oldSide and not manuallyPlaced(window, screen) then return end
    if not preferences.autoFloatManual and not oldSide and not floated[id] then
        previous[screen:id()] = nil
        remember(window, screen)
        reflow()
        return
    end
    floated[id] = "manual"
    remember(window, screen)
    if oldSide and preferences.retileNativeSnap then reflow() end
end

-- Tinycast, Rectangle and the Window menu move windows without a drag: keep their frame and tile around it.
local function honorPlacement(window)
    local id, screen = window:id(), window:screen()
    local last = id and placed[id]
    if paused or not screen or not last or not eligible(window) or onPausedDesktop(window) then return end
    local frame = window:frame()
    if not Layout.frameChanged(last.frame, frame) then return end
    snappedSides[id] = Layout.nativeSnap(frame, screen:frame(), 32, true)
        or Layout.nativeSnap(frame, screen:fullFrame(), 32, true) or "placed"
    floated[id] = floated[id] or "manual"
    remember(window, screen)
    diagnose(("Accepted %s placement at (%d, %d), %dx%d"):format(snappedSides[id],
        math.floor(frame.x), math.floor(frame.y), math.floor(frame.w), math.floor(frame.h)), window)
    if preferences.retileNativeSnap then reflow() end
end

filter:subscribe(events.windowMoved, function(window)
    if paused or not eligible(window) then return end
    if onPausedDesktop(window) then
        -- A tile dragged onto a paused Desktop leaves a gap behind it to close.
        if placed[window:id()] then
            if hs.eventtap.checkMouseButtons().left then queuedReflow = true else schedule() end
        end
        return
    end
    if hs.eventtap.checkMouseButtons().left then
        local id = window:id()
        if placed[id] and manuallyPlaced(window, window:screen()) then heldWindow = window end
        return
    end
    local id = window:id()
    local now = hs.timer.absoluteTime()
    local selfGrace = (preferences.animationMs + 350) * 1000000
    if placed[id] and now - lastPointerDrag > 1000000000 then
        if selfMovedAt[id] and now - selfMovedAt[id] <= selfGrace then return end
        -- Wait for the tool's move and resize to both land before reading the frame.
        -- Debounce per window: another window's move must not cancel this one's pending placement.
        if placementTimers[id] then placementTimers[id]:stop() end
        placementTimers[id] = hs.timer.doAfter(0.15, function()
            placementTimers[id] = nil
            honorPlacement(window)
        end)
        return
    end
    if settlingSnap == window:id() then return end
    if not placed[window:id()] then
        diagnoseStatus(window, "Move event before first placement; retrying")
        schedule()
    else
        finishMove(window, hs.mouse.absolutePosition())
    end
end)

local preview = hs.canvas.new({x = 0, y = 0, w = 1, h = 1})
    :level("floating"):clickActivating(false)
    :appendElements({
        type = "rectangle", action = "strokeAndFill", strokeWidth = 3,
        roundedRectRadii = {xRadius = 10, yRadius = 10},
        strokeColor = {red = 0.35, green = 0.72, blue = 1, alpha = 0.95},
        fillColor = {red = 0.2, green = 0.55, blue = 1, alpha = 0.20},
    })
local mouseEvents = hs.eventtap.event.types
local previewKey, previewScreen, lastPreview = nil, nil, 0
local hideTimer

local function hidePreview()
    if hideTimer then hideTimer:stop(); hideTimer = nil end
    if previewKey then preview:hide() end
    previewKey = nil
end

local previewTap = hs.eventtap.new({mouseEvents.leftMouseDragged, mouseEvents.leftMouseUp}, function(event)
    lastPointerDrag = hs.timer.absoluteTime()
    if event:getType() == mouseEvents.leftMouseUp then
        hidePreview()
        local window, point = heldWindow, event:location()
        heldWindow = nil
        if window or queuedReflow then
            local screen = window and window:screen()
            local edge = screen and not Layout.inside(screen:frame(), point, 20)
            if edge then
                settlingSnap = window:id()
                diagnose("Waiting for macOS screen-edge placement", window)
            end
            hs.timer.doAfter(edge and 0.55 or 0.05, function()
                if edge and settlingSnap ~= window:id() then return end
                if edge then settlingSnap = nil end
                if paused then return end
                if hs.eventtap.checkMouseButtons().left then
                    heldWindow = heldWindow or window
                    return
                end
                if window then finishMove(window, point) end
                if queuedReflow then reflow() end
            end)
        end
        return false
    end

    local now = hs.timer.absoluteTime()
    if now - lastPreview < 33000000 then return false end
    lastPreview = now
    local point = event:location()
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if window and onPausedDesktop(window) then
        hidePreview()
        return false
    end
    if window and eligible(window) and placed[window:id()] then
        heldWindow = window
        local last, frame = placed[window:id()].frame, window:frame()
        if preferences.resizeNeighbors and not floated[window:id()]
            and (math.abs(last.w - frame.w) > 2 or math.abs(last.h - frame.h) > 2) then
            hidePreview()
            return false
        end
    end
    if not preferences.preview then return false end
    if screen and not Layout.inside(screen:fullFrame(), point, 20) then
        hidePreview()
        return false
    end

    local target = dropTarget(window, point)
    if not target then
        if previewKey and not hideTimer then hideTimer = hs.timer.doAfter(0.10, hidePreview) end
        return false
    end
    if hideTimer then hideTimer:stop(); hideTimer = nil end

    local frame = target:frame()
    local axis, first = Layout.dropRegion(frame, point)
    if axis and desktopKey(screen) then
        local a, b = Layout.divide(frame, axis, nil, preferences.gap)
        frame = first and a or b
    end
    local key = table.concat({target:id(), frame.x, frame.y, frame.w, frame.h}, ":")
    if key ~= previewKey then
        local bounds = screen:fullFrame()
        if previewScreen ~= screen:id() or not previewKey then
            preview:frame(bounds)
            previewScreen = screen:id()
        end
        -- Keep the canvas window still while the highlight moves within it.
        preview[1].frame = {x = frame.x - bounds.x + 2, y = frame.y - bounds.y + 2,
            w = math.max(0, frame.w - 4), h = math.max(0, frame.h - 4)}
        if not previewKey then preview:show() end
        previewKey = key
    end
    return false
end):start()

local function toggleSplit()
    if paused then return end
    if desktopPaused(currentScreen()) then
        hs.alert.show("Tiling is paused on this Desktop")
        return
    end
    stacked = not stacked
    preferences.stacked = stacked
    hs.settings.set("teja.preferences", preferences)
    trees = {}
    previous = {}
    reflow()
    hs.alert.show(stacked and "Top / bottom split" or "Left / right split")
end

local function swapFocused()
    local window = hs.window.focusedWindow()
    if paused then
        hs.alert.show("Tiling is paused")
        return
    end
    if window and onPausedDesktop(window) then
        hs.alert.show("Tiling is paused on this Desktop")
        return
    end
    if not window or not eligible(window) then
        hs.alert.show("Focus a tiled window first")
        return
    end
    local id, screen = window:id(), window:screen()
    if not screen or not tracked(window) then
        hs.alert.show("Focus an eligible window first")
        return
    end
    local screenID = screen:id()

    local ids, windows = {}, {}
    for _, other in ipairs(filter:getWindows()) do
        local otherID = other:id()
        local otherScreen = other:screen()
        if otherScreen and otherScreen:id() == screenID and eligible(other) then
            table.insert(windows, other)
            if order[otherID] and not floated[otherID] and not manuallyPlaced(other, otherScreen) then
                table.insert(ids, otherID)
            end
        end
    end

    -- Preserve both native positions when either of the two windows is manually placed.
    if #windows == 2 and #ids < 2 then
        local other = windows[1]:id() == id and windows[2] or windows[1]
        exchangeFrames(window, other, window:frame(), screen)
        return
    end

    table.sort(ids, function(a, b) return order[a] < order[b] end)
    local target = Layout.nextTile(ids, id)
    if not target then
        hs.alert.show("Two eligible windows are needed to swap")
        return
    end
    swapOrder(id, target, screen)
    reflow()
end

local function toggleFloat()
    local window = hs.window.focusedWindow()
    if not window or not tracked(window) or not eligible(window) then return end
    local id = window:id()
    local isFloating = floated[id] or manuallyPlaced(window, window:screen())
    floated[id] = not isFloating or nil
    placed[id], snappedSides[id] = nil, nil
    if floated[id] and window:screen() then remember(window, window:screen()) end
    previous = {}
    hs.alert.show(floated[id] and "Window floating" or "Window tiled")
    schedule()
end

local function retile()
    if desktopPaused(currentScreen()) then hs.alert.show("Tiling is paused on this Desktop") end
    for _, window in ipairs(filter:getWindows()) do
        if eligible(window) and not onPausedDesktop(window) then release(window:id()) end
    end
    previous = {}
    if not paused then reflow() end
end

local function setPaused(value)
    if paused == value then return end
    paused = value
    if paused then
        previewTap:stop()
        heldWindow, queuedReflow, settlingSnap = nil, nil, nil
        hidePreview()
    else
        previewTap:start()
    end
    updateIndicator()
    if pending then pending:stop(); pending = nil end
    hs.alert.show(paused and "Tiling paused on all Desktops" or "Tiling resumed on all Desktops")
    if not paused then
        previous = {}
        schedule()
    end
end

local function setDesktopPaused(value, screen)
    screen = screen or currentScreen()
    local space = screen and hs.spaces.activeSpaceOnScreen(screen)
    if not space then
        hs.alert.show("Teja could not tell which Desktop this is")
        return
    end
    if desktopPaused(screen) == value then return end
    local displays = hs.spaces.data_managedDisplaySpaces and hs.spaces.data_managedDisplaySpaces()
    pausedDesktops = Session.setPaused(pausedDesktops, displays, space, value)
    hs.settings.set("teja.pausedDesktops", pausedDesktops)
    heldWindow, settlingSnap = nil, nil
    hidePreview()
    for _, window in ipairs(filter:getWindows()) do
        local id, other = window:id(), window:screen()
        if id and other and other:id() == screen:id() then release(id) end
    end
    previous = {}
    updateIndicator()
    hs.alert.show(value and "Tiling paused on this Desktop" or "Tiling resumed on this Desktop", screen)
    schedule()
end

-- Resuming a Desktop has to lift the pause on all Desktops too, or nothing would tile.
local function resumeDesktop(screen)
    setPaused(false)
    setDesktopPaused(false, screen)
end

local function togglePause(screen)
    screen = screen or currentScreen()
    if paused or desktopPaused(screen) then
        resumeDesktop(screen)
    else
        setDesktopPaused(true, screen)
    end
end

local function directional(direction, swap)
    if paused or (swap and hs.eventtap.checkMouseButtons().left) then return end
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if not screen or (swap and (not eligible(window) or protected(window:id())
        or not tracked(window) or onPausedDesktop(window))) then return end
    local origin, best, target = window:frame()
    for _, other in ipairs(filter:getWindows()) do
        local otherScreen = other:screen()
        if other:id() ~= window:id() and otherScreen and otherScreen:id() == screen:id()
            and eligible(other) and not protected(other:id()) then
            local score = Layout.directionScore(origin, other:frame(), direction)
            if score and (not best or score < best) then best, target = score, other end
        end
    end
    if not target then return end
    if not swap then
        target:focus()
    elseif floated[window:id()] or floated[target:id()] or manuallyPlaced(window, screen)
        or manuallyPlaced(target, screen) or not order[window:id()] or not order[target:id()] then
        exchangeFrames(window, target, origin, screen)
    else
        swapOrder(window:id(), target:id(), screen)
        reflow()
    end
end

local openSettings, openCheatsheet
local function userSpacesForScreen(screen)
    local all = hs.spaces.spacesForScreen and hs.spaces.spacesForScreen(screen)
    if not all then return {} end
    local spaces = {}
    for _, spaceId in ipairs(all) do
        if not hs.spaces.spaceType or hs.spaces.spaceType(spaceId) == "user" then
            table.insert(spaces, spaceId)
        end
    end
    return spaces
end

local function moveWindowToDesktop(mode)
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if not window or not screen or not hs.spaces.moveWindowToSpace then return end
    if fullScreen(window) then
        hs.alert.show("Leave full screen first")
        return
    end
    local targetSpace, label
    if mode == "new" then
        if not hs.spaces.addSpaceToScreen then
            hs.alert.show("Spaces creation is unavailable")
            return
        end
        local before = {}
        for _, spaceId in ipairs(userSpacesForScreen(screen)) do before[spaceId] = true end
        local ok = hs.spaces.addSpaceToScreen(screen, false)
        if ok == false then
            hs.alert.show("Could not create a new Desktop")
            return
        end
        local after = userSpacesForScreen(screen)
        for _, spaceId in ipairs(after) do
            if not before[spaceId] then targetSpace = spaceId; break end
        end
        targetSpace = targetSpace or after[#after]
        label = "Moved window to new Desktop"
    else
        local spaces = userSpacesForScreen(screen)
        local active = hs.spaces.activeSpaceOnScreen(screen)
        if type(mode) == "number" then
            targetSpace = spaces[mode]
            label = "Moved window to Desktop " .. mode
        else
            local currentIndex
            for index, spaceId in ipairs(spaces) do
                if spaceId == active then currentIndex = index; break end
            end
            if currentIndex then
                local nextIndex = mode == "prev" and (currentIndex - 1) or (currentIndex + 1)
                targetSpace = spaces[nextIndex]
                label = mode == "prev" and "Moved window to previous Desktop" or "Moved window to next Desktop"
            end
        end
    end
    if not targetSpace then
        hs.alert.show("No target Desktop available")
        return
    end
    local id = window:id()
    hs.spaces.moveWindowToSpace(window, targetSpace)
    if id then
        placed[id], snappedSides[id] = nil, nil
    end
    previous = {}
    if not paused then schedule() end
    if hs.spaces.gotoSpace then hs.spaces.gotoSpace(targetSpace) end
    hs.alert.show(label)
end

local function switchDesktop(index)
    local window = hs.window.focusedWindow()
    local screen = (window and window:screen()) or (hs.screen and hs.screen.mainScreen and hs.screen.mainScreen())
    if not screen or not hs.spaces.gotoSpace then return end
    local targetSpace = userSpacesForScreen(screen)[index]
    if not targetSpace then
        hs.alert.show("Desktop " .. index .. " does not exist")
        return
    end
    hs.spaces.gotoSpace(targetSpace)
end

local function snapWindow(position)
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if not window or not screen or not eligible(window) then return end
    local id = window:id()
    local frame, pad = screen:frame(), preferences.padding or 0
    local area = {x = frame.x + pad, y = frame.y + pad, w = frame.w - pad * 2, h = frame.h - pad * 2}
    local gap = preferences.gap or 0
    local halfW = math.floor((area.w - gap) / 2)
    local halfH = math.floor((area.h - gap) / 2)
    local target
    if position == "left" then
        target = {x = area.x, y = area.y, w = halfW, h = area.h}
    elseif position == "right" then
        target = {x = area.x + area.w - halfW, y = area.y, w = halfW, h = area.h}
    elseif position == "up" then
        target = {x = area.x, y = area.y, w = area.w, h = halfH}
    elseif position == "down" then
        target = {x = area.x, y = area.y + area.h - halfH, w = area.w, h = halfH}
    elseif position == "maximize" then
        target = {x = area.x, y = area.y, w = area.w, h = area.h}
    elseif position == "center" then
        local w, h = math.floor(area.w * 0.7), math.floor(area.h * 0.76)
        target = {x = area.x + math.floor((area.w - w) / 2), y = area.y + math.floor((area.h - h) / 2), w = w, h = h}
    end
    if not target then return end
    floated[id] = "manual"
    snappedSides[id] = (position == "left" or position == "right" or position == "up" or position == "down") and position or nil
    selfMovedAt[id] = hs.timer.absoluteTime()
    window:setFrame(target, placementDuration(window:frame(), target))
    remember(window, screen)
    previous[screen:id()] = nil
    if not paused then schedule() end
end

local function moveWindowToNextDisplay()
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if not window or not screen or not hs.screen or not hs.screen.allScreens then return end
    if fullScreen(window) then
        hs.alert.show("Leave full screen first")
        return
    end
    local screens = hs.screen.allScreens()
    if #screens < 2 then
        hs.alert.show("Only one display connected")
        return
    end
    local nextScreen
    for index, candidate in ipairs(screens) do
        if candidate:id() == screen:id() then
            nextScreen = screens[(index % #screens) + 1]
            break
        end
    end
    local id = window:id()
    if not nextScreen or not id then return end
    selfMovedAt[id] = hs.timer.absoluteTime()
    if window.moveToScreen then
        window:moveToScreen(nextScreen, false, true)
    else
        local frame, pad = nextScreen:frame(), preferences.padding or 0
        local area = {x = frame.x + pad, y = frame.y + pad, w = frame.w - pad * 2, h = frame.h - pad * 2}
        window:setFrame(area, placementDuration(window:frame(), area))
    end
    floated[id], placed[id], snappedSides[id] = nil, nil, nil
    previous = {}
    if not paused then schedule() end
end

local actions = {
    {"settings", "Open Settings", "ctrl+alt+shift+o", function() openSettings() end},
    {"cheatsheet", "Show shortcuts cheatsheet", "ctrl+alt+shift+k", function() if openCheatsheet then openCheatsheet() end end},
    {"swap", "Swap focused tile", "ctrl+alt+shift+s", swapFocused},
    {"float", "Float or tile focused window", "ctrl+alt+shift+f", toggleFloat},
    {"pause", "Pause or resume this Desktop", "ctrl+alt+shift+p", function() togglePause() end},
    {"retile", "Retile this Desktop", "ctrl+alt+shift+r", retile},
    {"split", "Toggle default split direction", "ctrl+alt+shift+d", toggleSplit},
    {"snap_left", "Snap window left half", "ctrl+alt+left", function() snapWindow("left") end},
    {"snap_right", "Snap window right half", "ctrl+alt+right", function() snapWindow("right") end},
    {"snap_up", "Snap window top half", "ctrl+alt+up", function() snapWindow("up") end},
    {"snap_down", "Snap window bottom half", "ctrl+alt+down", function() snapWindow("down") end},
    {"snap_maximize", "Maximize window", "ctrl+alt+return", function() snapWindow("maximize") end},
    {"snap_center", "Center window", "ctrl+alt+c", function() snapWindow("center") end},
    {"display_next", "Move window to next display", "ctrl+alt+shift+m", moveWindowToNextDisplay},
    {"space_new", "Send window to new Desktop", "ctrl+alt+shift+n", function() moveWindowToDesktop("new") end},
    {"space_prev", "Send window to previous Desktop", "ctrl+alt+cmd+left", function() moveWindowToDesktop("prev") end},
    {"space_next", "Send window to next Desktop", "ctrl+alt+cmd+right", function() moveWindowToDesktop("next") end},
}
for _, direction in ipairs({"left", "right", "up", "down"}) do
    table.insert(actions, {"focus_" .. direction, "Focus " .. direction, "alt+" .. direction,
        function() directional(direction, false) end, "ctrl+alt+" .. direction})
    table.insert(actions, {"swap_" .. direction, "Swap " .. direction, "alt+shift+" .. direction,
        function() directional(direction, true) end, "ctrl+alt+shift+" .. direction})
end
for index = 1, 5 do
    table.insert(actions, {"goto_space_" .. index, "Switch to Desktop " .. index, "",
        function() switchDesktop(index) end})
    table.insert(actions, {"space_" .. index, "Send window to Desktop " .. index, "alt+shift+" .. index,
        function() moveWindowToDesktop(index) end})
end

local function applyAppearance()
    local color = preferences.color
    local tint = {
        red = tonumber(color:sub(2, 3), 16) / 255,
        green = tonumber(color:sub(4, 5), 16) / 255,
        blue = tonumber(color:sub(6, 7), 16) / 255,
        alpha = preferences.opacity / 100,
    }
    preview[1].fillColor = tint
    tint.alpha = 0.95
    preview[1].strokeColor = tint
    if not preferences.preview then hidePreview() end
end

local function addTitleRule(bundle, text)
    local phrase = text and text:match("^%s*(.-)%s*$")
    if not phrase or phrase == "" then return false end
    local rules = {}
    for _, existing in ipairs(titleRules(bundle)) do
        if existing:lower() == phrase:lower() then return false end
        table.insert(rules, existing)
    end
    table.insert(rules, phrase)
    saveTitleRules(bundle, rules)
    if not paused then reflow() end
    return true
end

local function settingsRules()
    local builtinNames = {["com.apple.Terminal"] = "Terminal", ["com.mitchellh.ghostty"] = "Ghostty",
        ["com.google.Chrome"] = "Google Chrome", ["com.microsoft.teams2"] = "Microsoft Teams",
        ["us.zoom.xos"] = "Zoom", ["com.granola.app"] = "Granola", ["com.electron.wispr-flow"] = "Wispr Flow"}
    local defaultNames, names = {}, {}
    for id, name in pairs(builtinNames) do defaultNames[id], names[id] = name, name end
    for _, map in ipairs({appOverrides, titleOverrides, popupSizes}) do
        for id in pairs(map) do
            names[id] = names[id] or (hs.application.nameForBundleID and hs.application.nameForBundleID(id)) or id
        end
    end
    for _, app in ipairs(hs.application.runningApplications()) do
        local id = app:kind() == 1 and app:bundleID()
        if id and id ~= "org.hammerspoon.Hammerspoon" and id ~= "local.teja.settings" then
            defaultNames[id], names[id] = app:name(), app:name()
        end
    end
    local rows, defaultRows = {}, {}
    for id, name in pairs(names) do
        local popup = popupSizes[id]
        table.insert(rows, {id=id, name=name, enabled=appEnabled(id), titles=table.concat(titleRules(id), "\n"),
            small=popup ~= nil, width=popup and popup.w or 520, height=popup and popup.h or 400})
    end
    for id, name in pairs(defaultNames) do
        table.insert(defaultRows, {id=id, name=name, enabled=not defaultFloatedApps[id],
            titles=table.concat(apps[id] or {}, "\n"), small=false, width=520, height=400})
    end
    table.sort(rows, function(a,b) return a.name:lower() < b.name:lower() end)
    table.sort(defaultRows, function(a,b) return a.name:lower() < b.name:lower() end)
    local focused = hs.window.focusedWindow()
    local focusedApp = focused and focused:application()
    local focusedBundle = focusedApp and focusedApp:bundleID()
    local focusedTitle = focused and (focused:title() or ""):match("^%s*(.-)%s*$") or ""
    return rows, windowStatus(focused), focusedBundle, focusedTitle, defaultRows
end

local function parseTitleLines(text)
    local titles = {}
    for line in text:gmatch("[^\r\n]+") do
        local phrase = line:match("^%s*(.-)%s*$")
        if phrase ~= "" then table.insert(titles, phrase) end
    end
    return titles
end

local function updateRules(rows, initial, reset)
    if reset then
        appOverrides, titleOverrides, popupSizes = {}, {}, {}
    end
    local original, newlyTiled = {}, reset == true
    for _, row in ipairs(initial) do original[row.id] = row end
    for _, row in ipairs(rows) do
        local before = type(row) == "table" and original[row.id]
        if before then
            if type(row.enabled) == "boolean" and row.enabled ~= before.enabled then
                appOverrides[row.id] = row.enabled
                newlyTiled = newlyTiled or row.enabled
            end
            if type(row.titles) == "string" and row.titles ~= before.titles and #row.titles <= 4096 then
                titleOverrides[row.id] = parseTitleLines(row.titles)
            end
            if row.small == false and before.small then
                popupSizes[row.id] = nil
            elseif row.small == true and (not before.small or row.width ~= before.width or row.height ~= before.height)
                and type(row.width) == "number" and row.width >= 100 and row.width <= 3000
                and type(row.height) == "number" and row.height >= 100 and row.height <= 3000 then
                popupSizes[row.id] = {w=math.floor(row.width), h=math.floor(row.height)}
            end
        elseif type(row) == "table" and type(row.id) == "string" and row.id ~= "" then
            if type(row.enabled) == "boolean" then
                appOverrides[row.id] = row.enabled
                newlyTiled = newlyTiled or row.enabled
            end
            if type(row.titles) == "string" and #row.titles <= 4096 then
                local titles = parseTitleLines(row.titles)
                if #titles > 0 then titleOverrides[row.id] = titles end
            end
            if row.small == true
                and type(row.width) == "number" and row.width >= 100 and row.width <= 3000
                and type(row.height) == "number" and row.height >= 100 and row.height <= 3000 then
                popupSizes[row.id] = {w=math.floor(row.width), h=math.floor(row.height)}
            end
        end
    end
    hs.settings.set("teja.appOverrides", appOverrides)
    hs.settings.set("teja.titleOverrides", titleOverrides)
    hs.settings.set("teja.popupSizes", popupSizes)
    -- Apps register with the window filter at load, so a newly tiled app needs a reload.
    if newlyTiled and hs.reload then hs.timer.doAfter(0, hs.reload) end
end

local settingsItems
local tileAllApps = preferences.tileAllApps
local Tinycast = dofile(folder .. "tinycast.lua")
local tinycastExtras = {
    {id = "pause_on", label = "Pause tiling on this Desktop"},
    {id = "resume", label = "Resume tiling on this Desktop"},
    {id = "pause_all", label = "Pause tiling on all Desktops"},
    {id = "resume_all", label = "Resume tiling on all Desktops"},
    {id = "toggle_pause_all", label = "Toggle tiling pause on all Desktops"},
    {id = "reload", label = "Reload Hammerspoon"},
    {id = "preset_default", label = "Apply Default (Arrows) preset"},
    {id = "preset_omarchy", label = "Apply Omarchy preset"},
    {id = "preset_hyprland", label = "Apply Hyprland (h/j/k/l) preset"},
    {id = "tinycast_on", label = "Enable Tinycast commands"},
    {id = "tinycast_off", label = "Disable Tinycast commands"},
    {id = "tinycast_sync", label = "Sync Tinycast commands"},
}
local tinycastApplyPreset
local tinycastSyncInFlight = false
local tinycastPendingSync = nil
local function relaunchTinycast(attempts)
    local app = hs.application and hs.application.applicationForBundleID and hs.application.applicationForBundleID("com.abueammar.tinycast")
    if app and attempts > 0 then
        hs.timer.doAfter(0.1, function() relaunchTinycast(attempts - 1) end)
        return
    end
    if app then
        hs.alert.show("Tinycast did not exit; restart it to see updated Teja commands")
        return
    end
    local _, ok = hs.execute("/usr/bin/open -g -b com.abueammar.tinycast")
    if not ok then
        hs.alert.show("Failed to relaunch Tinycast")
    end
end
local function tinycastSync(enable, empty)
    if not hs.task or not hs.fs then return end
    if tinycastSyncInFlight then
        tinycastPendingSync = {enable = enable, empty = empty}
        return
    end
    local home = os.getenv("HOME") or ""
    local dir = home .. "/Library/Application Support/Teja"
    if not hs.fs.attributes(dir) then
        os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'")
    end
    local desired = empty and {} or Tinycast.desiredCommands(actions, hs.settings.get("teja.shortcuts") or {}, tinycastExtras)
    local desiredPath = dir .. "/tinycast-desired.json"
    local fh = io.open(desiredPath, "w")
    if not fh then return end
    -- hs.json.encode({}) emits "{}", which sync.js rejects; write "[]" for empty lists.
    fh:write((#desired == 0 and "[]" or hs.json.encode(desired)) .. "\n")
    fh:close()
    local domain = os.getenv("TEJA_TINYCAST_DOMAIN") or "com.abueammar.tinycast"
    local isRealDomain = domain == "com.abueammar.tinycast"
    local wasRunning = isRealDomain and hs.application and hs.application.applicationForBundleID and hs.application.applicationForBundleID("com.abueammar.tinycast") ~= nil
    tinycastSyncInFlight = true
    local task = hs.task.new("/usr/bin/osascript", function(exitCode, output)
        tinycastSyncInFlight = false
        local status = (output or ""):match("^%s*(.-)%s*$")
        if exitCode == 0 and wasRunning and status == "changed" then
            local app = hs.application.applicationForBundleID("com.abueammar.tinycast")
            if app then app:kill() end
            hs.timer.doAfter(0.1, function() relaunchTinycast(30) end)
        end
        if tinycastPendingSync then
            local nextSync = tinycastPendingSync
            tinycastPendingSync = nil
            tinycastSync(nextSync.enable, nextSync.empty)
        end
    end, {"-l", "JavaScript", folder .. "integrations/tinycast/sync.js", desiredPath, domain, dir, enable and "1" or "0"})
    if not task or not task:start() then
        tinycastSyncInFlight = false
    end
end
local function tinycastEnabled() return hs.settings.get("teja.tinycast") == true end
local function tinycastOn()
    if hs.fs and not hs.fs.attributes("/Applications/Tinycast.app") and not hs.fs.attributes("/System/Applications/Tinycast.app") then
        hs.alert.show("Tinycast is not installed")
        return
    end
    hs.settings.set("teja.tinycast", true)
    tinycastSync(true)
end
local function tinycastOff()
    hs.settings.set("teja.tinycast", false)
    tinycastSync(false, true)
end
local function tinycastResync()
    if tinycastEnabled() then tinycastSync(false) end
end
openSettings, settingsItems, openCheatsheet, tinycastApplyPreset = dofile(folder .. "settings.lua")(actions, preferences, function()
    local reloadNeeded = tileAllApps ~= preferences.tileAllApps
    tileAllApps = preferences.tileAllApps
    if stacked ~= preferences.stacked then trees = {} end
    stacked = preferences.stacked
    applyAppearance()
    if not preferences.floatOversize then
        for id, reason in pairs(floated) do
            if reason == "minimum" then floated[id], placed[id] = nil, nil end
        end
    end
    previous = {}
    if not paused then reflow() end
    if reloadNeeded and hs.reload then hs.timer.doAfter(0, hs.reload) end
end, folder:match("^(.*%.app/Contents/)Resources/teja/$") and folder .. "../../MacOS/TejaSettings"
    or folder .. ".build/Teja Settings.app/Contents/MacOS/TejaSettings", settingsRules, updateRules, defaultPreferences, tinycastResync)
if tinycastEnabled() then tinycastSync(false) end
applyAppearance()
if hs.urlevent then
    local commandActions = {
        pause_on = function() setDesktopPaused(true) end,
        resume = function() resumeDesktop() end,
        pause_all = function() setPaused(true) end,
        resume_all = function() setPaused(false) end,
        toggle_pause_all = function() setPaused(not paused) end,
        reload = function() if hs.reload then hs.timer.doAfter(0, hs.reload) end end,
        preset_default = function() if tinycastApplyPreset then tinycastApplyPreset("default") end end,
        preset_omarchy = function() if tinycastApplyPreset then tinycastApplyPreset("omarchy") end end,
        preset_hyprland = function() if tinycastApplyPreset then tinycastApplyPreset("hyprland") end end,
        tinycast_on = tinycastOn,
        tinycast_off = tinycastOff,
        tinycast_sync = function() tinycastResync() end,
    }
    for _, action in ipairs(actions) do commandActions[action[1]] = action[4] end
    hs.urlevent.bind("teja-settings", openSettings)
    hs.urlevent.bind("teja-action", function(_, params)
        local action = params and commandActions[params.action]
        if action then action() end
    end)
end
if menu then
    menu:setIcon([[ASCII:
................
.1....2.6.....7.
................
................
................
................
........9.....8.
................
................
........B.....C.
................
................
................
................
.4....3.E.....D.
................
]])
    updateIndicator()
    menu:setMenu(function()
        local app = hs.application.frontmostApplication()
        local bundle = app and app:bundleID()
        local optedIn = appEnabled(bundle)
        -- The menu belongs to the display it was opened on, which may not hold the focused window.
        local here = (hs.mouse.getCurrentScreen and hs.mouse.getCurrentScreen()) or currentScreen()
        local pausedHere = paused or desktopPaused(here)
        local items = {
            {title = "Float or tile focused window", fn = toggleFloat},
            {title = "Send window to new Desktop", fn = function() moveWindowToDesktop("new") end},
            {title = "Retile this Desktop", fn = retile, disabled = pausedHere},
            {title = pausedHere and "Resume tiling on this Desktop" or "Pause tiling on this Desktop",
                fn = function() togglePause(here) end},
            {title = "-"},
            {title = "Shortcuts cheatsheet", fn = openCheatsheet},
            {title = "Settings…", fn = openSettings},
        }
        local more = {
            {title = paused and "Resume all Desktops" or "Pause all Desktops", fn = function() setPaused(not paused) end},
            {title = "Swap focused tile", fn = swapFocused, disabled = pausedHere},
            {title = "Quick settings", menu = settingsItems()},
            {title = "Diagnostics", menu = {
                {title = "Show focused window status", fn = function()
                    hs.alert.show(windowStatus(hs.window.focusedWindow()))
                end},
                {title = "Log window decisions", checked = preferences.diagnostics, fn = function()
                    preferences.diagnostics = not preferences.diagnostics
                    tracedStatus = {}
                    hs.settings.set("teja.preferences", preferences)
                    if preferences.diagnostics and not paused then reflow() end
                end},
                {title = "Copy Teja diagnostics", fn = function()
                    local snapshot = visibleDiagnostics()
                    hs.pasteboard.setContents("Visible windows\n" .. snapshot .. "\n\nRecent Teja events\n" .. table.concat(trace, "\n"))
                    hs.alert.show("Teja diagnostics copied")
                end},
            }},
            {title = "Default split", menu = {
                {title = "Left / right", checked = not stacked, fn = function() if stacked then toggleSplit() end end},
                {title = "Top / bottom", checked = stacked, fn = function() if not stacked then toggleSplit() end end},
            }},
        }
        if bundle and bundle ~= "org.hammerspoon.Hammerspoon" then
            local focusedWindow = hs.window.focusedWindow()
            local focusedApp = focusedWindow and focusedWindow:application()
            local focusedTitle = focusedApp and focusedApp:bundleID() == bundle
                and (focusedWindow:title() or ""):match("^%s*(.-)%s*$") or ""
            local exclusions = {
                {title = "Add title phrase…", fn = function()
                    local button, text = hs.dialog.textPrompt("Float matching " .. app:name() .. " windows",
                        "Enter part of the window title, for example Google Meet.", focusedTitle, "Add", "Cancel")
                    if button ~= "Add" then return end
                    addTitleRule(bundle, text)
                end},
            }
            if focusedTitle ~= "" then
                local label = #focusedTitle > 40 and (focusedTitle:sub(1, 39) .. "…") or focusedTitle
                table.insert(exclusions, 1, {
                    title = "Always float “" .. label .. "”",
                    fn = function() addTitleRule(bundle, focusedTitle) end,
                })
            end
            for index, phrase in ipairs(titleRules(bundle)) do
                table.insert(exclusions, {title = "Remove “" .. phrase .. "”", fn = function()
                    local rules = {}
                    for i, existing in ipairs(titleRules(bundle)) do
                        if i ~= index then table.insert(rules, existing) end
                    end
                    saveTitleRules(bundle, rules)
                    if not paused then reflow() end
                end})
            end
            local limit = popupSizes[bundle]
            table.insert(exclusions, {
                title = limit and ("Small window limit: " .. limit.w .. " × " .. limit.h .. "…") or "Float small new windows…",
                fn = function()
                    local button, text = hs.dialog.textPrompt("Float small " .. app:name() .. " windows",
                        "Use width x height in points. Both limits must match the opening size. Leave blank to turn off.",
                        limit and (limit.w .. " x " .. limit.h) or "", "Save", "Cancel")
                    if button ~= "Save" then return end
                    local w, h = text:match("^%s*(%d+)%s*[xX]%s*(%d+)%s*$")
                    if text:match("^%s*$") then
                        popupSizes[bundle] = nil
                    elseif w and tonumber(w) > 0 and tonumber(h) > 0 then
                        popupSizes[bundle] = {w = tonumber(w), h = tonumber(h)}
                    else
                        hs.alert.show("Enter a size like 520 x 400")
                        return
                    end
                    hs.settings.set("teja.popupSizes", popupSizes)
                    if not paused then reflow() end
                end,
            })
            table.insert(exclusions, 1, {
                title = (optedIn and "Always float " or "Tile ") .. app:name(),
                fn = function()
                    appOverrides[bundle] = not optedIn
                    hs.settings.set("teja.appOverrides", appOverrides)
                    if not optedIn then hs.timer.doAfter(0, hs.reload) return end
                    if not paused then reflow() end
                end,
            })
            table.insert(items, {title = "Float rules for " .. app:name(), menu = exclusions})
        end
        if tejaUpdates then
            table.insert(more, {title = "Check for Updates…", fn = tejaUpdates.check})
            table.insert(more, {title = "Install updates automatically", checked = tejaUpdates.automatic(),
                fn = function() tejaUpdates.setAutomatic(not tejaUpdates.automatic()) end})
        else
            table.insert(more, {title = "Automatic updates: off (run teja autoupdate on)", disabled = true})
        end
        table.insert(items, {title = "More", menu = more})
        return items
    end)
end

if paused then previewTap:stop() else schedule() end
