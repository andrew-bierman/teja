-- A reload keeps the same Hammerspoon process. Window IDs are not durable across launches.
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

if not hs then
    local saved = capture(41, {desktop={4, 7, axis="x", ratio=0.65}}, {}, {}, {}, {}, 7, true)
    assert(not restore(saved, 42))
    local restored = restore(saved, 41)
    assert(restored.paused and restored.trees.desktop[2] == 7 and restored.trees.desktop.ratio == 0.65)
end

return {capture=capture, restore=restore}
