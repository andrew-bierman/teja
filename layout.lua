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

local function fits(frame, minimum)
    return frame and (not minimum or (frame.w + 8 >= minimum.w and frame.h + 8 >= minimum.h))
end

local function largerSlot(frames, index, minimum, canExchange)
    local best, area
    for other, frame in pairs(frames) do
        if other ~= index and fits(frame, minimum) and canExchange(other) then
            local size = frame.w * frame.h
            if not area or size < area or (size == area and other < best) then best, area = other, size end
        end
    end
    return best
end

local function nativeSnap(frame, area, tolerance, allowFill)
    local function segment(start, size, origin, length)
        local ending, midpoint = start + size, origin + length / 2
        local first = math.abs(start - origin) <= 36
        local last = math.abs(ending - origin - length) <= 36
        if first and last then return "full" end
        if first and math.abs(ending - midpoint) <= tolerance then return "first" end
        if last and math.abs(start - midpoint) <= tolerance then return "last" end
    end
    local horizontal = segment(frame.x, frame.w, area.x, area.w)
    local vertical = segment(frame.y, frame.h, area.y, area.h)
    if not horizontal or not vertical then return end
    if horizontal == "full" and vertical == "full" then return allowFill and "full" or nil end
    local side = horizontal == "first" and "left" or "right"
    local row = vertical == "first" and "top" or "bottom"
    if horizontal == "full" then return row end
    if vertical == "full" then return side end
    return row .. "-" .. side
end

local function freeRegions(area, occupied, gap)
    local regions = {area}
    for _, window in ipairs(occupied) do
        local remaining = {}
        local function add(x, y, right, bottom)
            if right > x and bottom > y then table.insert(remaining, {x=x, y=y, w=right-x, h=bottom-y}) end
        end
        for _, region in ipairs(regions) do
            local right, bottom = region.x + region.w, region.y + region.h
            local x, y = math.max(region.x, window.x-gap), math.max(region.y, window.y-gap)
            local r, b = math.min(right, window.x+window.w+gap), math.min(bottom, window.y+window.h+gap)
            if x >= r or y >= b then
                table.insert(remaining, region)
            else
                add(region.x, region.y, right, y)
                add(region.x, b, right, bottom)
                add(region.x, y, x, b)
                add(r, y, right, b)
            end
        end
        regions = remaining
    end
    table.sort(regions, function(a,b)
        local aa, ba = a.w*a.h, b.w*b.h
        if aa ~= ba then return aa > ba end
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return regions
end

local function regionFrames(regions, count, stacked, gap)
    local assigned, frames = {}, {}
    for index = 1, count do
        local best, score
        for j, region in ipairs(regions) do
            local share = region.w * region.h / (#(assigned[j] or {}) + 1)
            if not score or share > score then best, score = j, share end
        end
        if best then
            assigned[best] = assigned[best] or {}
            table.insert(assigned[best], index)
        end
    end
    for j, indexes in pairs(assigned) do
        local region = layout(regions[j], #indexes, stacked, gap)
        for k, index in ipairs(indexes) do frames[index] = region[k] end
    end
    return frames
end

local function defaultTree(ids, stacked)
    local tail = ids[#ids]
    for i = #ids - 1, 2, -1 do
        tail = {ids[i], tail, axis = stacked and "x" or "y", ratio = 1 / (#ids - i + 1)}
    end
    return #ids > 1 and {ids[1], tail, axis = stacked and "y" or "x"} or ids[1]
end

local function fitTree(ids, minimums, area, gap, stacked)
    local ranked = {}
    for _, id in ipairs(ids) do table.insert(ranked, id) end
    local function weight(id)
        local size = minimums[id]
        return size and math.max(1, size.w) * math.max(1, size.h) or 0
    end
    table.sort(ranked, function(a,b)
        local wa, wb = weight(a), weight(b)
        if wa ~= wb then return wa > wb end
        return a < b
    end)

    -- shortcut: bound the search so crowded layouts cannot stall the event loop.
    local remainingAttempts = 64
    local function pack(index, room)
        remainingAttempts = remainingAttempts - 1
        if remainingAttempts < 0 then return end
        local id = ranked[index]
        if not fits(room, minimums[id]) then return end
        if index == #ranked then return id end
        local minimum = minimums[id]
        if not minimum then
            local remaining = {}
            for i = index, #ranked do table.insert(remaining, ranked[i]) end
            return defaultTree(remaining, stacked)
        end
        local xShare = minimum.w > 0 and minimum.w / room.w or math.huge
        local yShare = minimum.h > 0 and minimum.h / room.h or math.huge
        local axes = xShare <= yShare and {"x", "y"} or {"y", "x"}
        for _, axis in ipairs(axes) do
            local size = axis == "x" and "w" or "h"
            local available = room[size] - gap
            local needed = math.ceil(math.max(1, minimum[size]))
            if minimum[size] > 0 and needed < available then
                -- A small cushion avoids losing a point to floating-point rounding.
                local ratio = (needed + 0.01) / available
                local first, rest = divide(room, axis, ratio, gap)
                if fits(first, minimum) then
                    local tail = pack(index + 1, rest)
                    if tail then return {id, tail, axis=axis, ratio=ratio} end
                end
            end
        end
    end

    if #ranked > 0 and area.w > 1 and area.h > 1 then return pack(1, area) end
end

local function resizeTree(node, id, area, before, after, gap, adjusted)
    if type(node) ~= "table" then return false, node == id end
    adjusted = adjusted or {}
    local a, b = divide(area, node.axis, node.ratio, gap)
    local changed, first = resizeTree(node[1], id, a, before, after, gap, adjusted)
    local found = first
    if not first then changed, found = resizeTree(node[2], id, b, before, after, gap, adjusted) end

    local axis = node.axis
    if not found or adjusted[axis] then return changed, found end
    local size = axis == "x" and "w" or "h"
    local from, to, boundary
    if first and math.abs(before[axis] + before[size] - a[axis] - a[size]) <= 3
        and math.abs(after[axis] - before[axis]) <= 3 then
        from, to, boundary = before[axis] + before[size], after[axis] + after[size], a[axis] + a[size]
    elseif not first and math.abs(before[axis] - b[axis]) <= 3
        and math.abs(after[axis] + after[size] - before[axis] - before[size]) <= 3 then
        from, to, boundary = before[axis], after[axis], b[axis]
    end
    if from and math.abs(to - from) > 3 then
        node.ratio = math.max(0.1, math.min(0.9, (a[size] + to - boundary) / (a[size] + b[size])))
        adjusted[axis] = true
        return true, true
    end
    return changed, true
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
    assert(nativeSnap(three[1], area, 24) == "left")
    assert(nativeSnap(three[2], area, 24) == "top-right")
    assert(largerSlot(three, 2, {w=495,h=470}, function() return true end) == 1)
    assert(not largerSlot(three, 2, {w=495,h=470}, function(i) return i ~= 1 end))
    local regions = freeRegions(area, {three[2]}, 8)
    assert(#regions == 2)
    local available = regionFrames(regions, 2, false, 8)
    for _, frame in ipairs(available) do
        assert(frame.x + frame.w <= three[2].x or frame.y >= three[2].y + three[2].h)
    end
    local chrome = {w=626,h=469}
    local constrained = fitTree({1,2,3,4}, {[2]=chrome,[3]=chrome}, {x=0,y=0,w=1728,h=1084}, 8, false)
    local fitted = {}
    treeFrames(constrained, {x=0,y=0,w=1728,h=1084}, fitted, 8)
    assert(fitted[2].w >= 626 and fitted[2].h >= 469 and fitted[3].w >= 626 and fitted[3].h >= 469)
    assert(not fitTree({1,2}, {[1]={w=2000,h=100}}, area, 8, false))
    local pair = defaultTree({1, 2}, false)
    assert(resizeTree(pair, 1, area, three[1], {x=area.x,y=area.y,w=650,h=area.h}, 8))
    local resized = {}
    treeFrames(pair, area, resized, 8)
    assert(resized[1].w == 650 and resized[2].x == area.x + 658)
    local corner = {1, {2, 3, axis = "y"}, axis = "x"}
    assert(resizeTree(corner, 2, area, three[2], {x=-400,y=24,w=400,h=420}, 8))
    treeFrames(corner, area, resized, 8)
    assert(resized[1].w == 592 and resized[2].h == 420)
    assert(resized[2].x == -400 and resized[3].y == 452)
    assert(frameChanged(area, {x = -1000, y = 24, w = 500, h = 701}))
end

return {
    layout = layout,
    nextTile = nextTile,
    frameChanged = frameChanged,
    inside = inside,
    mapTiles = mapTiles,
    divide = divide,
    treeFrames = treeFrames,
    dropRegion = dropRegion,
    directionScore = directionScore,
    fits = fits,
    largerSlot = largerSlot,
    nativeSnap = nativeSnap,
    freeRegions = freeRegions,
    regionFrames = regionFrames,
    defaultTree = defaultTree,
    fitTree = fitTree,
    resizeTree = resizeTree,
}
