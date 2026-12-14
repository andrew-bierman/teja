-- Keys are opted-in bundle IDs. Values are case-insensitive title fragments to skip.
local apps = {
    ["com.apple.Terminal"] = {},
    ["com.mitchellh.ghostty"] = {},
    ["com.google.Chrome"] = {"Google Meet", "Zoom Meeting"},
}

local function slots(area, count, gap)
    local frames = {}
    if count == 0 then return frames end

    local columnGap = math.min(gap, math.max(0, area.w - 2))
    local split = math.floor((area.w - columnGap) / 2)
    local rows = count - 1
    local rowGap = rows > 1 and math.min(gap, math.max(0, math.floor((area.h - rows) / (rows - 1)))) or 0
    local height = area.h - (rows - 1) * rowGap
    frames[1] = {x = area.x, y = area.y, w = count == 1 and area.w or split, h = area.h}
    for index = 2, count do
        local top = math.floor(height * (index - 2) / rows)
        local bottom = math.floor(height * (index - 1) / rows)
        frames[index] = {
            x = area.x + split + columnGap, y = area.y + top + (index - 2) * rowGap,
            w = area.w - split - columnGap, h = bottom - top,
        }
    end
    return frames
end

local function transpose(frame)
    return {x = frame.y, y = frame.x, w = frame.h, h = frame.w}
end

local function layout(area, count, stacked, gap)
    local frames = slots(stacked and transpose(area) or area, count, gap or 8)
    if stacked then
        for i, frame in ipairs(frames) do frames[i] = transpose(frame) end
    end
    return frames
end

local function nextTile(ids, focused)
    if #ids < 2 then return end
    for index, id in ipairs(ids) do
        if id == focused then return ids[index % #ids + 1] end
    end
end

local function frameChanged(before, after)
    -- Allow minor rounding differences in reported Accessibility frames.
    return math.abs(before.x - after.x) > 2 or math.abs(before.y - after.y) > 2
        or math.abs(before.w - after.w) > 2 or math.abs(before.h - after.h) > 2
end

local function inside(frame, point, inset)
    return point.x >= frame.x + inset and point.x < frame.x + frame.w - inset
        and point.y >= frame.y + inset and point.y < frame.y + frame.h - inset
end

local function mapTiles(node, leaf)
    if not node then return end
    if type(node) == "number" then return leaf(node) end
    local first, second = mapTiles(node[1], leaf), mapTiles(node[2], leaf)
    if not first or not second then return first or second end
    return {first, second, axis = node.axis, ratio = node.ratio}
end

local function divide(frame, axis, ratio, spacing)
    local a = {x = frame.x, y = frame.y, w = frame.w, h = frame.h}
    local b = {x = frame.x, y = frame.y, w = frame.w, h = frame.h}
    local size = axis == "x" and "w" or "h"
    local gap = math.min(spacing or 8, math.max(0, frame[size] - 2))
    local available = frame[size] - gap
    a[size] = math.floor(available * (ratio or 0.5))
    if available >= 2 then a[size] = math.max(1, math.min(a[size], available - 1)) end
    b[size] = available - a[size]
    b[axis] = frame[axis] + a[size] + gap
    return a, b
end

local function treeFrames(node, area, frames, gap)
    if type(node) == "number" then
        frames[node] = area
    elseif node then
        local a, b = divide(area, node.axis, node.ratio, gap)
        treeFrames(node[1], a, frames, gap)
        treeFrames(node[2], b, frames, gap)
    end
end

local function dropRegion(frame, point)
    local x, y = (point.x - frame.x) / frame.w, (point.y - frame.y) / frame.h
    local dx, dy = math.abs(x - 0.5), math.abs(y - 0.5)
    if math.max(dx, dy) < 0.27 then return end
    if dx > dy then return "x", x < 0.5 end
    return "y", y < 0.5
end

local function directionScore(origin, target, direction)
    local dx = target.x + target.w / 2 - origin.x - origin.w / 2
    local dy = target.y + target.h / 2 - origin.y - origin.h / 2
    local horizontal = direction == "left" or direction == "right"
    local forward = horizontal and dx or dy
    if direction == "left" or direction == "up" then forward = -forward end
    if forward <= 2 then return end
    local sideways = horizontal and dy or dx
    return forward + math.abs(sideways) * 2
end

local function nativeSnapSide(frame, area)
    local half = area.w / 2
    if math.abs(frame.w - half) > math.max(32, area.w * 0.12)
        or math.abs(frame.y - area.y) > 36
        or math.abs(frame.y + frame.h - area.y - area.h) > 36 then return end

    if math.abs(frame.x - area.x) <= 32 then return "left" end
    if math.abs(frame.x + frame.w - area.x - area.w) <= 32 then return "right" end
end

if not hs then
    local area = {x = -1000, y = 24, w = 1000, h = 701}
    assert(#slots(area, 0, 8) == 0)
    assert(slots(area, 1, 8)[1].w == 1000)
    assert(slots(area, 2, 8)[2].x == -496)
    local three = slots(area, 3, 8)
    assert(three[3].y == three[2].y + three[2].h + 8)
    assert(three[3].y + three[3].h == area.y + area.h)
    for _, stacked in ipairs({false, true}) do
        local small = {x = -20, y = 30, w = 20, h = 25}
        local packed = layout(small, 10, stacked, 64)
        for _, frame in ipairs(packed) do
            assert(frame.w > 0 and frame.h > 0)
            assert(frame.x >= small.x and frame.y >= small.y)
            assert(frame.x + frame.w <= small.x + small.w and frame.y + frame.h <= small.y + small.h)
        end
    end
    local smallA, smallB = divide({x=0,y=0,w=10,h=50}, "x", 0.1, 8)
    assert(smallA.w == 1 and smallB.w == 1)
    local stacked = layout(area, 2, true)
    assert(stacked[1].w == area.w and stacked[2].y == area.y + stacked[1].h + 8)
    assert(stacked[2].y + stacked[2].h == area.y + area.h)
    assert(nextTile({1, 2, 3}, 2) == 3)
    assert(nextTile({1, 2, 3}, 3) == 1)
    assert(nextTile({1}, 1) == nil)
    assert(directionScore(stacked[1], stacked[2], "down") > 0)
    assert(not directionScore(stacked[1], stacked[2], "up"))
    local root = {1, {2, 3, axis = "y"}, axis = "x"}
    local frames = {}
    treeFrames(root, area, frames)
    assert(frames[1].h == area.h and frames[2].x == frames[3].x and frames[3].y > frames[2].y)
    root = mapTiles(root, function(id) if id ~= 2 then return id end end)
    assert(root[1] == 1 and root[2] == 3)
    local axis, first = dropRegion({x=0,y=0,w=500,h=500}, {x=250,y=50})
    assert(axis == "y" and first)
    assert(not dropRegion({x=0,y=0,w=500,h=500}, {x=250,y=250}))
    assert(nextTile({1, 2}, 3) == nil)
    assert(not frameChanged(area, {x = -999, y = 24, w = 1000, h = 701}))
    assert(frameChanged(three[1], three[2]))
    assert(inside(three[2], {x = -250, y = 100}, 12))
    assert(not inside(area, {x = -999, y = 100}, 20))
    assert(nativeSnapSide(three[1], area) == "left")
    assert(not nativeSnapSide(three[2], area))
    assert(frameChanged(area, {x = -1000, y = 24, w = 500, h = 701}))
    return
end

local filter = hs.window.filter.new()
    :setOverrideFilter({currentSpace = true, visible = true, fullscreen = false})
local floated, previous, order, placed = {}, {}, {}, {}
local nextOrder = 0
local trees = {}
local appOverrides = hs.settings.get("tiles.appOverrides") or {}
local titleOverrides = hs.settings.get("tiles.titleOverrides") or {}
local popupSizes = hs.settings.get("tiles.popupSizes") or {}
local firstSeen, openingSizes, snappedSides = {}, {}, {}
local admissionTimer

local function titleRules(bundle)
    return titleOverrides[bundle] or apps[bundle] or {}
end

local function saveTitleRules(bundle, rules)
    titleOverrides[bundle] = rules
    hs.settings.set("tiles.titleOverrides", titleOverrides)
end

local function desktopKey(screen)
    local space = hs.spaces.activeSpaceOnScreen(screen)
    if space then return screen:id() .. ":" .. space end
end
local preferences = {gap = 8, padding = 0, stacked = false, color = "#59b8ff", opacity = 20, preview = true, titleDelay = 650, retileNativeSnap = true}
for key, value in pairs(hs.settings.get("tiles.preferences") or {}) do preferences[key] = value end
local paused, pending, stacked = false, nil, preferences.stacked
local heldWindow, queuedReflow

local function eligible(window)
    local app = window:application()
    local bundle = app and app:bundleID()
    local override = appOverrides[bundle]
    if override == false or (not override and not apps[bundle])
        or not window:isStandard() or not window:id() then return false end
    local rules = titleRules(bundle)
    local title = (window:title() or ""):lower()
    if title == "" and #rules > 0 then return false end
    local limit = popupSizes[bundle]
    if limit then
        local size = openingSizes[window:id()] or window:frame()
        if size.w <= limit.w and size.h <= limit.h then return false end
    end
    for _, fragment in ipairs(rules) do
        if title:find(fragment:lower(), 1, true) then return false end
    end
    return true
end

local function manuallyPlaced(window, screen)
    local last = placed[window:id()]
    return last and screen and last.screen == screen:id()
        and not frameChanged(last.area, screen:frame())
        and frameChanged(last.frame, window:frame())
end

local function remember(window, screen)
    placed[window:id()] = {screen = screen:id(), area = screen:frame(), frame = window:frame()}
end

local function reflow()
    if hs.eventtap.checkMouseButtons().left then
        queuedReflow = true
        return
    end
    queuedReflow = nil
    if admissionTimer then admissionTimer:stop(); admissionTimer = nil end
    local now = hs.timer.absoluteTime()
    local nextAdmission
    local displays, nextMembership, reserved = {}, {}, {}
    for _, window in ipairs(filter:getWindows(hs.window.filter.sortByCreated)) do
        local windowID, app = window:id(), window:application()
        if windowID and not firstSeen[windowID] then firstSeen[windowID] = now end
        if eligible(window) then
            local bundle = app and app:bundleID()
            local remaining = preferences.titleDelay - (now - firstSeen[windowID]) / 1000000
            local settle = not order[windowID] and (#titleRules(bundle) > 0 or popupSizes[bundle]) and remaining > 0
            local screen = window:screen()
            if settle then
                nextAdmission = math.min(nextAdmission or remaining, remaining)
            elseif screen and not openingSizes[windowID] then
                openingSizes[windowID] = window:frame()
            end
            if not settle and screen and floated[windowID] then
                if not placed[windowID] then remember(window, screen) end
                local side, last = snappedSides[windowID], placed[windowID]
                if preferences.retileNativeSnap and side and last.screen == screen:id()
                    and not frameChanged(last.frame, window:frame()) then
                    local id = screen:id()
                    local bounds = reserved[id] or {left = -math.huge, right = math.huge}
                    if side == "left" then bounds.left = math.max(bounds.left, last.frame.x + last.frame.w)
                    else bounds.right = math.min(bounds.right, last.frame.x) end
                    reserved[id] = bounds
                end
            elseif not settle and manuallyPlaced(window, screen) then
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
        table.sort(group.windows, function(a, b) return order[a:id()] < order[b:id()] end)
        for _, window in ipairs(group.windows) do table.insert(group.ids, window:id()) end
        local area = group.screen:frame()
        local key = desktopKey(group.screen)
        local padding = math.min(preferences.padding, math.floor((math.min(area.w, area.h) - 1) / 2))
        local left, right = area.x + padding, area.x + area.w - padding
        local bounds = reserved[id]
        if bounds then
            left = math.max(left, bounds.left + preferences.gap)
            right = math.min(right, bounds.right - preferences.gap)
        end
        local inner = {x = left, y = area.y + padding, w = right - left, h = area.h - 2 * padding}
        local signature = table.concat({key or id, left, inner.y, inner.w, inner.h, table.concat(group.ids, ",")}, ":")
        nextMembership[id] = signature
        if previous[id] ~= signature and inner.w > 0 and inner.h > 0 then
            local frames = layout(inner, #group.windows, stacked, preferences.gap)
            if trees[key] then
                local byID, present = {}, {}
                for _, windowID in ipairs(group.ids) do present[windowID] = true end
                local tree = mapTiles(trees[key], function(windowID)
                    if present[windowID] then
                        present[windowID] = nil
                        return windowID
                    end
                end)
                treeFrames(tree, inner, byID, preferences.gap)
                for _, windowID in ipairs(group.ids) do
                    if present[windowID] then
                        if tree then
                            local anchor
                            for i = #group.ids, 1, -1 do
                                if byID[group.ids[i]] then anchor = group.ids[i]; break end
                            end
                            local rect = byID[anchor]
                            tree = mapTiles(tree, function(leaf)
                                if leaf == anchor then return {leaf, windowID, axis = rect.w >= rect.h and "x" or "y"} end
                                return leaf
                            end)
                        else
                            tree = windowID
                        end
                        treeFrames(tree, inner, byID, preferences.gap)
                    end
                end
                if not bounds then trees[key] = tree end
                for index, windowID in ipairs(group.ids) do frames[index] = byID[windowID] end
            end
            for index, window in ipairs(group.windows) do
                local frame = frames[index]
                if frame.h > 0 and frame.w > 0 then
                    if frameChanged(window:frame(), frame) then window:setFrame(frame, 0) end
                    remember(window, group.screen)
                end
            end
        end
    end
    previous = nextMembership
    if nextAdmission then
        admissionTimer = hs.timer.doAfter(nextAdmission / 1000, function()
            admissionTimer = nil
            if not paused then reflow() end
        end)
    end
end

local function schedule()
    if paused then return end
    if pending then pending:stop() end
    -- shortcut: 250 ms lets most titles settle, add an app-specific delay if needed.
    pending = hs.timer.doAfter(0.25, function()
        pending = nil
        reflow()
    end)
end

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
        firstSeen[id], openingSizes[id], snappedSides[id] = nil, nil, nil
        for key, tree in pairs(trees) do
            trees[key] = mapTiles(tree, function(leaf) if leaf ~= id then return leaf end end)
        end
    end
end)

local function exchangeFrames(window, other, original, screen)
    floated[window:id()], floated[other:id()] = "manual", "manual"
    snappedSides[window:id()], snappedSides[other:id()] = nil, nil
    window:setFrame(other:frame(), 0)
    other:setFrame(original, 0)
    remember(window, screen)
    remember(other, screen)
end

local function dropTarget(window, point)
    if paused or not window or not eligible(window) then return end
    local id, screen = window:id(), window:screen()
    local last = placed[id]
    if floated[id] == true or not last or not manuallyPlaced(window, screen) then return end

    local current = window:frame()
    -- shortcut: only infer a drop well inside a tile, use a gesture if exact drops are needed.
    if not inside(screen:fullFrame(), point, 20) or not inside(current, point, 0)
        or inside(last.frame, point, 0)
        or (math.abs(current.x - last.frame.x) <= 8 and math.abs(current.y - last.frame.y) <= 8) then return end

    for _, other in ipairs(filter:getWindows()) do
        local otherID, otherScreen = other:id(), other:screen()
        if otherID ~= id and floated[otherID] ~= true and otherScreen
            and otherScreen:id() == screen:id() and eligible(other)
            and inside(other:frame(), point, 12) then return other end
    end
end

local function swapOrder(first, second, screen)
    order[first], order[second] = order[second], order[first]
    local key = desktopKey(screen)
    if trees[key] then
        trees[key] = mapTiles(trees[key], function(id)
            if id == first then return second end
            if id == second then return first end
            return id
        end)
    end
    previous[screen:id()] = nil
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
        local stack = ids[#ids]
        for i = #ids - 1, 2, -1 do
            stack = {ids[i], stack, axis = stacked and "x" or "y", ratio = 1 / (#ids - i + 1)}
        end
        tree = #ids > 1 and {ids[1], stack, axis = stacked and "y" or "x"} or ids[1]
    end

    local inserted = false
    tree = mapTiles(tree, function(id)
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
    local id, screen = window:id(), window:screen()
    local last = placed[id]
    if floated[id] == true or not screen or not last then return end
    local frame = window:frame()
    if not frameChanged(last.frame, frame) then return end
    local oldSide = snappedSides[id]
    local other = dropTarget(window, point)
    local resized = math.abs(frame.w - last.frame.w) > 2 or math.abs(frame.h - last.frame.h) > 2
    -- A half-screen resize can settle after the pointer has left the snap zone.
    local side
    if resized or not other then
        side = nativeSnapSide(frame, screen:frame()) or nativeSnapSide(frame, screen:fullFrame())
    end
    snappedSides[id] = side
    if side then
        floated[id] = "manual"
        remember(window, screen)
        if preferences.retileNativeSnap then reflow() end
        return
    end
    if other then
        local otherID = other:id()
        local axis, first = dropRegion(other:frame(), point)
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
    floated[id] = "manual"
    remember(window, screen)
    if oldSide and preferences.retileNativeSnap then reflow() end
end

filter:subscribe(events.windowMoved, function(window)
    if paused or not eligible(window) then return end
    if hs.eventtap.checkMouseButtons().left then
        local id = window:id()
        if floated[id] ~= true and manuallyPlaced(window, window:screen()) then heldWindow = window end
        return
    end
    if not order[window:id()] then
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
    if event:getType() == mouseEvents.leftMouseUp then
        hidePreview()
        local window, point = heldWindow, event:location()
        heldWindow = nil
        if window or queuedReflow then
            local screen = window and window:screen()
            local edge = screen and not inside(screen:fullFrame(), point, 20)
            hs.timer.doAfter(edge and 0.30 or 0.05, function()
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
    if window and eligible(window) and floated[window:id()] ~= true
        and manuallyPlaced(window, screen) then heldWindow = window end
    if not preferences.preview then return false end
    if screen and not inside(screen:fullFrame(), point, 20) then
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
    local axis, first = dropRegion(frame, point)
    if axis and desktopKey(screen) then
        local a, b = divide(frame, axis, nil, preferences.gap)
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
    stacked = not stacked
    preferences.stacked = stacked
    hs.settings.set("tiles.preferences", preferences)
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
    if not window or not eligible(window) then
        hs.alert.show("Focus a tiled window first")
        return
    end
    local id, screen = window:id(), window:screen()
    if not screen or not filter:isWindowAllowed(window) then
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
    local target = nextTile(ids, id)
    if not target then
        hs.alert.show("Two eligible windows are needed to swap")
        return
    end
    swapOrder(id, target, screen)
    reflow()
end

local function toggleFloat()
    local window = hs.window.focusedWindow()
    if not window or not filter:isWindowAllowed(window) or not eligible(window) then return end
    local id = window:id()
    local isFloating = floated[id] or manuallyPlaced(window, window:screen())
    floated[id] = not isFloating or nil
    placed[id], snappedSides[id] = nil, nil
    previous = {}
    hs.alert.show(floated[id] and "Window floating" or "Window tiled")
    schedule()
end

local function retile()
    for _, window in ipairs(filter:getWindows()) do
        local id = window:id()
        if eligible(window) and floated[id] ~= true then
            floated[id], placed[id], snappedSides[id] = nil, nil, nil
        end
    end
    previous = {}
    if not paused then reflow() end
end

local menu = hs.menubar.new()
local function togglePause()
    paused = not paused
    if paused then
        previewTap:stop()
        heldWindow, queuedReflow = nil, nil
        hidePreview()
    else
        previewTap:start()
    end
    if menu then menu:setTitle(paused and "Tiles (paused)" or "Tiles") end
    if pending then pending:stop(); pending = nil end
    hs.alert.show(paused and "Tiling paused" or "Tiling resumed")
    if not paused then
        previous = {}
        schedule()
    end
end

local function directional(direction, swap)
    if paused or (swap and hs.eventtap.checkMouseButtons().left) then return end
    local window = hs.window.focusedWindow()
    local screen = window and window:screen()
    if not screen or (swap and (not eligible(window) or floated[window:id()] == true
        or not filter:isWindowAllowed(window))) then return end
    local origin, best, target = window:frame()
    for _, other in ipairs(filter:getWindows()) do
        local otherScreen = other:screen()
        if other:id() ~= window:id() and otherScreen and otherScreen:id() == screen:id()
            and eligible(other) and floated[other:id()] ~= true then
            local score = directionScore(origin, other:frame(), direction)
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

local openSettings
local actions = {
    {"settings", "Open Settings", "ctrl+alt+shift+o", function() openSettings() end},
    {"swap", "Swap focused tile", "ctrl+alt+shift+s", swapFocused},
    {"float", "Float or tile focused window", "ctrl+alt+shift+f", toggleFloat},
    {"pause", "Pause or resume", "ctrl+alt+shift+p", togglePause},
    {"retile", "Retile this Desktop", "ctrl+alt+shift+r", retile},
    {"split", "Toggle default split direction", "ctrl+alt+shift+d", toggleSplit},
}
for _, direction in ipairs({"left", "right", "up", "down"}) do
    table.insert(actions, {"focus_" .. direction, "Focus " .. direction, "ctrl+alt+" .. direction,
        function() directional(direction, false) end})
    table.insert(actions, {"swap_" .. direction, "Swap " .. direction, "ctrl+alt+shift+" .. direction,
        function() directional(direction, true) end})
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

local folder = debug.getinfo(1, "S").source:match("^@(.*[/])")
local settingsItems
openSettings, settingsItems = dofile(folder .. "settings.lua")(actions, preferences, function()
    if stacked ~= preferences.stacked then trees = {} end
    stacked = preferences.stacked
    applyAppearance()
    previous = {}
    if not paused then reflow() end
end, folder .. ".build/Tiles Settings.app/Contents/MacOS/TilesSettings")
applyAppearance()
if hs.urlevent then hs.urlevent.bind("tiles-settings", openSettings) end
if menu then
    menu:setTitle("Tiles")
    menu:setMenu(function()
        local app = hs.application.frontmostApplication()
        local bundle = app and app:bundleID()
        local optedIn = appOverrides[bundle]
        if optedIn == nil then optedIn = apps[bundle] ~= nil end
        local items = {
            {title = "Settings…", fn = openSettings},
            {title = "Quick settings", menu = settingsItems()},
            {title = "-"},
            {title = paused and "Resume tiling" or "Pause tiling", fn = togglePause},
            {title = "Retile this Desktop", fn = retile, disabled = paused},
            {title = "Swap focused tile", fn = swapFocused, disabled = paused},
            {title = "Float or tile focused window", fn = toggleFloat},
            {title = "Default split", menu = {
                {title = "Left / right", checked = not stacked, fn = function() if stacked then toggleSplit() end end},
                {title = "Top / bottom", checked = stacked, fn = function() if not stacked then toggleSplit() end end},
            }},
        }
        if bundle and bundle ~= "org.hammerspoon.Hammerspoon" then
            local exclusions = {
                {title = "Add title phrase…", fn = function()
                    local button, text = hs.dialog.textPrompt("Float matching " .. app:name() .. " windows",
                        "Enter part of the window title, for example Google Meet.", "", "Add", "Cancel")
                    if button ~= "Add" then return end
                    local phrase = text:match("^%s*(.-)%s*$")
                    if phrase == "" then return end
                    local rules = {}
                    for _, existing in ipairs(titleRules(bundle)) do
                        if existing:lower() == phrase:lower() then return end
                        table.insert(rules, existing)
                    end
                    table.insert(rules, phrase)
                    saveTitleRules(bundle, rules)
                    if not paused then reflow() end
                end},
            }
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
                    hs.settings.set("tiles.popupSizes", popupSizes)
                    if not paused then reflow() end
                end,
            })
            table.insert(items, {title = "Float rules for " .. app:name(), menu = exclusions})
            table.insert(items, {
                title = (optedIn and "Always float " or "Tile ") .. app:name(),
                fn = function()
                    appOverrides[bundle] = not optedIn
                    hs.settings.set("tiles.appOverrides", appOverrides)
                    if not paused then reflow() end
                end,
            })
        end
        return items
    end)
end

schedule()
