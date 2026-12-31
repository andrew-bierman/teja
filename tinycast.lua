-- Tinycast custom-command helpers: pure, no Hammerspoon required.
-- Tinycast has no subtitle for custom commands, so the current binding goes
-- in the command name, e.g. "Teja: Focus left  ⌥←". Managed entries get a
-- deterministic UUID per action id (fixed prefix 00000000-0000-4000-8000-)
-- so aliases, hotkeys and favourites survive resyncs.

local M = {}

local symbols = {
    ctrl = "⌃", alt = "⌥", shift = "⇧", cmd = "⌘",
    left = "←", right = "→", up = "↑", down = "↓", ["return"] = "↩",
}

function M.formatChord(chord)
    if type(chord) ~= "string" or chord == "" then return "" end
    local parts = {}
    for token in (chord:lower() .. "+"):gmatch("(.-)%+") do
        if token ~= "" then table.insert(parts, symbols[token] or token:upper()) end
    end
    return table.concat(parts)
end

function M.formatName(label, chord)
    local display = M.formatChord(chord)
    if display == "" then return "Teja: " .. label end
    return "Teja: " .. label .. "  " .. display
end

local function xor32(a, b)
    local result, place = 0, 1
    while a > 0 or b > 0 do
        local abit, bbit = a % 2, b % 2
        if abit ~= bbit then result = result + place end
        a = math.floor(a / 2); b = math.floor(b / 2); place = place * 2
    end
    return result
end

local function hash32(text, seed)
    local h = (2166136261 + seed) % 4294967296
    for i = 1, #text do
        h = xor32(h, text:byte(i))
        h = (h * 16777619) % 4294967296
    end
    return h
end

-- Deterministic UUID from the action id alone: same id, same UUID, forever.
-- Fixed prefix 00000000-0000-4000-8000- marks Teja-managed entries.
function M.uuidFor(id)
    local function hex(n, digits)
        local out = ""
        for _ = 1, digits do
            local v = n % 16
            out = ("0123456789abcdef"):sub(v + 1, v + 1) .. out
            n = math.floor(n / 16)
        end
        return out
    end
    return "00000000-0000-4000-8000-" .. hex(hash32(id, 0), 6) .. hex(hash32(id, 0x9e3779b9), 6)
end

-- actions: {id, label, defaultChord, fn}; extras: {id, label} (unbound).
-- bindings: effective chords by id (hs.settings "teja.shortcuts"), may be nil.
function M.desiredCommands(actions, bindings, extras)
    local result = {}
    local function add(id, label, defaultChord)
        local chord = (bindings and bindings[id]) or defaultChord or ""
        table.insert(result, {
            id = M.uuidFor(id),
            name = M.formatName(label, chord),
            command = "/usr/bin/open -g 'hammerspoon://teja-action?action=" .. id .. "'",
        })
    end
    for _, action in ipairs(actions or {}) do add(action[1], action[2], action[3]) end
    for _, extra in ipairs(extras or {}) do add(extra.id, extra.label, "") end
    return result
end

if not hs then
    assert(M.formatChord("ctrl+alt+shift+k") == "⌃⌥⇧K", M.formatChord("ctrl+alt+shift+k"))
    assert(M.formatChord("alt+left") == "⌥←")
    assert(M.formatChord("") == "")
    assert(M.formatName("Focus left", "alt+left") == "Teja: Focus left  ⌥←")
    assert(M.formatName("Switch to Desktop 1", "") == "Teja: Switch to Desktop 1")
    local seen = {}
    for _, id in ipairs({"focus_left", "focus_right", "snap_maximize", "preset_default", "tinycast_on"}) do
        local uuid = M.uuidFor(id)
        assert(uuid:match("^00000000%-0000%-4000%-8000%-" .. string.rep("[0-9a-f]", 12) .. "$"), "uuid prefix: " .. uuid)
        assert(not seen[uuid], "duplicate uuid for " .. id)
        seen[uuid] = true
        assert(M.uuidFor(id) == uuid, "uuidFor not deterministic for " .. id)
    end
    local desired = M.desiredCommands({{"focus_left", "Focus left", "alt+left"}}, {focus_left = "ctrl+alt+left"})
    assert(#desired == 1 and desired[1].name == "Teja: Focus left  ⌃⌥←", desired[1] and desired[1].name)
    assert(desired[1].command == "/usr/bin/open -g 'hammerspoon://teja-action?action=focus_left'")
    assert(desired[1].id == M.uuidFor("focus_left"))
end

return M
