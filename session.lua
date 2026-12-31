-- A reload keeps the same Hammerspoon process. Window IDs are not durable across launches.
-- Paused Desktops are kept separately, in teja.pausedDesktops, and do outlive the process.
local function encodeTree(tree)
    if type(tree) ~= "table" then return tree end
    return {axis=tree.axis, ratio=tree.ratio, first=encodeTree(tree[1]), second=encodeTree(tree[2])}
end

local function decodeTree(tree)
    if type(tree) ~= "table" then return tree end
    return {decodeTree(tree.first), decodeTree(tree.second), axis=tree.axis, ratio=tree.ratio}
end

local function frame(rect)
    return {x=rect.x, y=rect.y, w=rect.w, h=rect.h}
end

local function capture(pid, trees, placed, order, floated, snapped, nextOrder, paused)
    local state = {pid=pid, trees={}, windows={}, nextOrder=nextOrder, paused=paused}
    for key, tree in pairs(trees) do state.trees[key] = encodeTree(tree) end
    for id, last in pairs(placed) do
        table.insert(state.windows, {id=id, screen=last.screen, area=frame(last.area), frame=frame(last.frame),
            owner=last.owner, order=order[id], floating=floated[id], snap=snapped[id]})
    end
    return state
end

local function restore(state, pid)
    if not state or not pid or state.pid ~= pid then return end
    for key, tree in pairs(state.trees) do state.trees[key] = decodeTree(tree) end
    return state
end

-- A Space's UUID outlives restarts and renumbering. The original Desktop's is empty, so its id stands in.
local function samePlace(record, space)
    if not record.uuid or not space.uuid or (record.uuid == "" and space.uuid == "") then
        return record.id == space.id
    end
    return record.uuid == space.uuid
end

local function spacesOf(displays)
    local spaces = {}
    for _, display in ipairs(displays or {}) do
        -- A collapsed display has no Spaces list.
        for _, space in ipairs(display.Spaces or {}) do
            table.insert(spaces, {id=space.ManagedSpaceID, uuid=space.uuid})
        end
    end
    return spaces
end

local function pausedSpaces(records, displays)
    local paused, spaces = {}, spacesOf(displays)
    for _, record in ipairs(records) do
        if #spaces == 0 then paused[record.id] = true end
        for _, space in ipairs(spaces) do
            if samePlace(record, space) then paused[space.id] = true end
        end
    end
    return paused
end

-- Returns the records with Space `id` added or removed.
local function setPaused(records, displays, id, value)
    local target = {id=id}
    for _, space in ipairs(spacesOf(displays)) do
        if space.id == id then target = space end
    end
    local kept = {}
    for _, record in ipairs(records) do
        if not samePlace(record, target) then table.insert(kept, record) end
    end
    if value then table.insert(kept, target) end
    return kept
end

if not hs then
    local function display(...) return {{Spaces={...}}, {["Collapsed Space"]={}}} end
    local first, second = {ManagedSpaceID=1, uuid=""}, {ManagedSpaceID=4, uuid="B"}
    local records = setPaused({}, display(first, second), 4, true)
    records = setPaused(records, display(first, second), 1, true)
    assert(pausedSpaces(records, display(first, second))[4])
    local renumbered = pausedSpaces(records, display(first, {ManagedSpaceID=9, uuid="B"}, {ManagedSpaceID=4, uuid="C"}))
    assert(renumbered[9] and renumbered[1] and not renumbered[4], "a pause follows the Desktop, not its number")
    assert(pausedSpaces(records, nil)[4], "without Space data the ids still apply")
    records = setPaused(records, display(first, {ManagedSpaceID=9, uuid="B"}), 9, false)
    assert(#records == 1 and records[1].id == 1)

    local saved = capture(41, {desktop={4, 7, axis="x", ratio=0.65}}, {}, {}, {}, {}, 7, true)
    assert(not restore(saved, 42))
    local restored = restore(saved, 41)
    assert(restored.paused and restored.trees.desktop[2] == 7 and restored.trees.desktop.ratio == 0.65)
end

return {capture=capture, restore=restore, pausedSpaces=pausedSpaces, setPaused=setPaused}
