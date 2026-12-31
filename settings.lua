local function parseBinding(value)
    if type(value) ~= "string" then return end
    value = value:lower():gsub("%s+", "")
    if value == "" then return {}, "", "" end
    local modifiers, key = {}, nil
    for token in (value .. "+"):gmatch("(.-)%+") do
        if key then return end
        if token == "ctrl" or token == "alt" or token == "shift" or token == "cmd" then
            if modifiers[token] then return end
            modifiers[token] = true
        else
            if not token:match("^[%w_-]+$") then return end
            key = token
        end
    end
    local mods = {}
    for _, modifier in ipairs({"ctrl", "alt", "shift", "cmd"}) do
        if modifiers[modifier] then table.insert(mods, modifier) end
    end
    if not key or #mods == 0 then return end
    return mods, key, table.concat(mods, "+") .. "+" .. key
end

-- Shortcut presets, duplicated from TejaSettings.swift (tests/cli_alignment.lua
-- asserts they stay identical). Applied through bindAll, the same validated path.
local defaultPreset = {
    focus_left = "alt+left", focus_down = "alt+down", focus_up = "alt+up", focus_right = "alt+right",
    swap_left = "alt+shift+left", swap_down = "alt+shift+down", swap_up = "alt+shift+up", swap_right = "alt+shift+right",
    snap_left = "ctrl+alt+left", snap_down = "ctrl+alt+down", snap_up = "ctrl+alt+up", snap_right = "ctrl+alt+right",
    snap_maximize = "ctrl+alt+return", snap_center = "ctrl+alt+c",
    display_next = "ctrl+alt+shift+m", float = "ctrl+alt+shift+f", split = "ctrl+alt+shift+d",
    retile = "ctrl+alt+shift+r", pause = "ctrl+alt+shift+p", settings = "ctrl+alt+shift+o",
    swap = "ctrl+alt+shift+s", space_new = "ctrl+alt+shift+n",
    space_prev = "ctrl+alt+cmd+left", space_next = "ctrl+alt+cmd+right",
    cheatsheet = "ctrl+alt+shift+k",
    goto_space_1 = "", goto_space_2 = "", goto_space_3 = "", goto_space_4 = "", goto_space_5 = "",
    space_1 = "alt+shift+1", space_2 = "alt+shift+2", space_3 = "alt+shift+3", space_4 = "alt+shift+4", space_5 = "alt+shift+5",
}
local omarchyPreset = {
    focus_left = "alt+left", focus_down = "alt+down", focus_up = "alt+up", focus_right = "alt+right",
    swap_left = "alt+shift+left", swap_down = "alt+shift+down", swap_up = "alt+shift+up", swap_right = "alt+shift+right",
    snap_left = "ctrl+alt+left", snap_down = "ctrl+alt+down", snap_up = "ctrl+alt+up", snap_right = "ctrl+alt+right",
    snap_maximize = "alt+f", snap_center = "ctrl+alt+c",
    display_next = "alt+shift+m", float = "alt+t", split = "alt+j",
    retile = "ctrl+alt+shift+r", pause = "ctrl+alt+shift+p", settings = "ctrl+alt+shift+o",
    swap = "ctrl+alt+shift+s", space_new = "alt+shift+n",
    space_prev = "ctrl+alt+cmd+left", space_next = "ctrl+alt+cmd+right",
    cheatsheet = "alt+k",
    goto_space_1 = "alt+1", goto_space_2 = "alt+2", goto_space_3 = "alt+3", goto_space_4 = "alt+4", goto_space_5 = "alt+5",
    space_1 = "alt+shift+1", space_2 = "alt+shift+2", space_3 = "alt+shift+3", space_4 = "alt+shift+4", space_5 = "alt+shift+5",
}
local hyprlandPreset = {
    focus_left = "alt+h", focus_down = "alt+j", focus_up = "alt+k", focus_right = "alt+l",
    swap_left = "alt+shift+h", swap_down = "alt+shift+j", swap_up = "alt+shift+k", swap_right = "alt+shift+l",
    snap_left = "ctrl+alt+left", snap_down = "ctrl+alt+down", snap_up = "ctrl+alt+up", snap_right = "ctrl+alt+right",
    snap_maximize = "alt+f", snap_center = "ctrl+alt+c",
    display_next = "alt+shift+m", float = "alt+v", split = "alt+s",
    retile = "ctrl+alt+shift+r", pause = "ctrl+alt+shift+p", settings = "ctrl+alt+shift+o",
    swap = "ctrl+alt+shift+s", space_new = "alt+shift+n",
    space_prev = "ctrl+alt+cmd+h", space_next = "ctrl+alt+cmd+l",
    cheatsheet = "ctrl+alt+shift+k",
    goto_space_1 = "alt+1", goto_space_2 = "alt+2", goto_space_3 = "alt+3", goto_space_4 = "alt+4", goto_space_5 = "alt+5",
    space_1 = "alt+shift+1", space_2 = "alt+shift+2", space_3 = "alt+shift+3", space_4 = "alt+shift+4", space_5 = "alt+shift+5",
}
local presets = {default = defaultPreset, omarchy = omarchyPreset, hyprland = hyprlandPreset}

if not hs then
    local mods, key, chord = parseBinding("Shift + Ctrl + alt + Left")
    assert(#mods == 3 and key == "left" and chord == "ctrl+alt+shift+left")
    assert(select(2, parseBinding("")) == "")
    assert(not parseBinding("ctrl++left"))
    assert(not parseBinding("left"))
    assert(not parseBinding("ctrl+ctrl+left"))
    return
end

return function(actions, preferences, applyAppearance, helper, settingsRules, updateRules, defaultPreferences, onShortcutsChanged)
    local bindings = hs.settings.get("teja.shortcuts") or {}
    local function notifyShortcutsChanged() if onShortcutsChanged then onShortcutsChanged() end end
    local active = {}
    local popup

    local function bindAll(values, strict)
        local parsed, seen, nextActive = {}, {}, {}
        for index, action in ipairs(actions) do
            local mods, key, chord = parseBinding(values[action[1]] or action[3])
            if not mods or (key ~= "" and not hs.keycodes.map[key]) then
                return "Invalid shortcut for " .. action[2]
            end
            if key ~= "" then
                local signature = table.concat(mods, "+") .. ":" .. hs.keycodes.map[key]
                if seen[signature] then return "Duplicate shortcut for " .. action[2] end
                seen[signature] = true
            end
            parsed[index] = {mods, key, chord}
        end
        for index, action in ipairs(actions) do
            local entry = parsed[index]
            if entry[2] ~= "" then
                local handle = hs.hotkey.bind(entry[1], entry[2], action[4])
                if not handle and strict then
                    for _, bound in ipairs(nextActive) do bound:delete() end
                    return "macOS refused the shortcut for " .. action[2]
                end
                if handle then table.insert(nextActive, handle) end
            end
        end
        for _, handle in ipairs(active) do handle:delete() end
        active = nextActive
        for index, action in ipairs(actions) do values[action[1]] = parsed[index][3] end
    end

    local migrated, changed = {}, false
    for id, value in pairs(bindings) do migrated[id] = value end
    for _, action in ipairs(actions) do
        if action[5] and bindings[action[1]] == action[5] then
            migrated[action[1]], changed = action[3], true
        end
    end
    local migratedOK = false
    if changed then
        local err = bindAll(migrated, true)
        if err then
            hs.alert.show("Kept existing shortcuts: " .. err)
        else
            bindings, migratedOK = migrated, true
            hs.settings.set("teja.shortcuts", bindings)
            notifyShortcutsChanged()
        end
    end
    if not migratedOK and bindAll(bindings) then
        bindings = {}
        bindAll(bindings)
    end

    local function savePreference(key, value)
        preferences[key] = value
        hs.settings.set("teja.preferences", preferences)
        applyAppearance()
    end

    local function numberItem(label, key, maximum, units)
        return {
            title = ("%s: %d %s…"):format(label, preferences[key], units),
            fn = function()
                local button, text = hs.dialog.textPrompt(label, ("Enter 0–%d %s."):format(maximum, units),
                    tostring(preferences[key]), "Save", "Cancel")
                if button ~= "Save" then return end
                local value = tonumber(text)
                if not value or value < 0 or value > maximum or value ~= math.floor(value) then
                    hs.alert.show(("Enter a whole number from 0 to %d"):format(maximum))
                    return
                end
                savePreference(key, value)
            end,
        }
    end

    local function menuItems()
        local shortcuts = {}
        for _, action in ipairs(actions) do
            local id, label = action[1], action[2]
            local chord = bindings[id] or action[3]
            table.insert(shortcuts, {
                title = label .. ": " .. (chord ~= "" and chord or "Off") .. "…",
                fn = function()
                    local button, value = hs.dialog.textPrompt(label,
                        "Use a shortcut like ctrl+alt+left. Leave it blank to turn it off.",
                        chord, "Save", "Cancel")
                    if button ~= "Save" then return end
                    local updated = {}
                    for name, binding in pairs(bindings) do updated[name] = binding end
                    updated[id] = value
                    local err = bindAll(updated, true)
                    if err then hs.alert.show(err); return end
                    bindings = updated
                    hs.settings.set("teja.shortcuts", bindings)
                    notifyShortcutsChanged()
                end,
            })
        end
        return {
            {title = "Keyboard shortcuts", menu = shortcuts},
            {title = "Layout", menu = {
                {title = "Default: left / right", checked = not preferences.stacked,
                    fn = function() savePreference("stacked", false) end},
                {title = "Default: top / bottom", checked = preferences.stacked,
                    fn = function() savePreference("stacked", true) end},
                numberItem("Tile gap", "gap", 64, "pt"),
                numberItem("Screen padding", "padding", 100, "pt"),
                numberItem("Move animation duration", "animationMs", 280, "ms"),
                {title = "Retile around macOS snaps", checked = preferences.retileNativeSnap,
                    fn = function() savePreference("retileNativeSnap", not preferences.retileNativeSnap) end},
            }},
            {title = "Drag preview", menu = {
                {title = "Show preview", checked = preferences.preview,
                    fn = function() savePreference("preview", not preferences.preview) end},
                {title = "Highlight color: " .. preferences.color .. "…", fn = function()
                    local button, value = hs.dialog.textPrompt("Drag preview color", "Enter a hex color like #59b8ff.",
                        preferences.color, "Save", "Cancel")
                    if button ~= "Save" then return end
                    local color = value:match("^%s*(#?%x%x%x%x%x%x)%s*$")
                    if not color then hs.alert.show("Enter a six-digit hex color"); return end
                    savePreference("color", "#" .. color:gsub("^#", ""):lower())
                end},
                numberItem("Fill opacity", "opacity", 100, "%"),
            }},
            {title = "Window behavior", menu = {
                {title = "Tile all apps by default", checked = preferences.tileAllApps,
                    fn = function() savePreference("tileAllApps", not preferences.tileAllApps) end},
                {title = "Float manually moved windows", checked = preferences.autoFloatManual,
                    fn = function() savePreference("autoFloatManual", not preferences.autoFloatManual) end},
                {title = "Resize adjacent tiles", checked = preferences.resizeNeighbors,
                    fn = function() savePreference("resizeNeighbors", not preferences.resizeNeighbors) end},
                {title = "Try a larger tile when needed", checked = preferences.fitOversize,
                    fn = function() savePreference("fitOversize", not preferences.fitOversize) end},
                {title = "Float windows that cannot fit", checked = preferences.floatOversize,
                    fn = function() savePreference("floatOversize", not preferences.floatOversize) end},
                {title = "Retile when displays change", checked = preferences.retileOnDisplayChange,
                    fn = function() savePreference("retileOnDisplayChange", not preferences.retileOnDisplayChange) end},
                {title = "Restore layout on reload", checked = preferences.restoreLayouts,
                    fn = function() savePreference("restoreLayouts", not preferences.restoreLayouts) end},
                numberItem("New window grace", "titleDelay", 3000, "ms"),
            }},
            {title = "Reset all settings to defaults…", fn = function()
                if hs.dialog and hs.dialog.blockAlert and hs.dialog.blockAlert(
                    "Reset all settings to defaults?",
                    "Layout, shortcuts, and float rules will return to their defaults.",
                    "Reset", "Cancel"
                ) ~= "Reset" then return end
                if defaultPreferences then
                    for key, value in pairs(defaultPreferences) do preferences[key] = value end
                    hs.settings.set("teja.preferences", preferences)
                end
                bindings = {}
                hs.settings.set("teja.shortcuts", bindings)
                bindAll(bindings)
                notifyShortcutsChanged()
                local _, _, _, _, defaultRules = settingsRules()
                updateRules(defaultRules or {}, defaultRules or {}, true)
                applyAppearance()
            end},
        }
    end

    local task, cheatsheetTask
    local function openCheatsheet()
        local items = {}
        local lines = {}
        for _, action in ipairs(actions) do
            local chord = bindings[action[1]] or action[3]
            table.insert(items, {id = action[1], label = action[2], chord = chord})
            table.insert(lines, action[2] .. ": " .. (chord ~= "" and chord or "Off"))
        end
        if cheatsheetTask and cheatsheetTask:isRunning() then
            cheatsheetTask:terminate()
            cheatsheetTask = nil
            return
        end
        if helper and hs.fs and hs.fs.attributes(helper, "mode") == "file" and hs.task and hs.json then
            -- terminate() is asynchronous: a stale exit callback must not forget a newer task.
            local launched
            launched = hs.task.new(helper, function()
                if cheatsheetTask == launched then cheatsheetTask = nil end
            end, {"--cheatsheet"})
            cheatsheetTask = launched
            if launched and launched:setInput(hs.json.encode({shortcuts = items}) .. "\n"):start() then
                return
            end
            if cheatsheetTask == launched then cheatsheetTask = nil end
        end
        hs.alert.show(table.concat(lines, "\n"), 4)
    end

    local function openSettings()
        if helper and hs.fs.attributes(helper, "mode") == "file" then
            if task and task:isRunning() then
                local app = hs.application.applicationForPID(task:pid())
                if app then app:activate() end
                return
            end
            local rules, status, focusedApp, focusedTitle, defaultRules = settingsRules()
            local defaultShortcuts = {}
            for _, action in ipairs(actions) do
                table.insert(defaultShortcuts, {id = action[1], label = action[2], chord = action[3]})
            end
            local initial = {
                preferences = {}, shortcuts = {}, rules = rules,
                focusedStatus = status, focusedApp = focusedApp, focusedTitle = focusedTitle or "",
                resetDefaults = false,
            }
            if defaultPreferences then
                initial.defaults = {preferences = {}, shortcuts = defaultShortcuts, rules = defaultRules or rules}
                for key, value in pairs(defaultPreferences) do initial.defaults.preferences[key] = value end
            end
            for key, value in pairs(preferences) do initial.preferences[key] = value end
            for _, action in ipairs(actions) do
                table.insert(initial.shortcuts, {id = action[1], label = action[2], chord = bindings[action[1]] or action[3]})
            end
            local launched
            launched = hs.task.new(helper, function(code, output)
                if task == launched then task = nil end
                if code ~= 0 then hs.alert.show("Teja Settings could not open"); return end
                if output == "" then return end
                local ok, result = pcall(hs.json.decode, output)
                if not ok or type(result) ~= "table" or type(result.preferences) ~= "table"
                    or type(result.shortcuts) ~= "table" then
                    hs.alert.show("Teja Settings did not return valid settings")
                    return
                end
                local prefs = result.preferences
                for key, maximum in pairs({gap = 64, padding = 100, opacity = 100, titleDelay = 3000, animationMs = 280}) do
                    local value = prefs[key]
                    if type(value) ~= "number" or value < 0 or value > maximum or value ~= math.floor(value) then
                        hs.alert.show("Invalid Teja Settings value")
                        return
                    end
                end
                if type(prefs.color) ~= "string" or not prefs.color:match("^#%x%x%x%x%x%x$")
                    or type(prefs.preview) ~= "boolean" or type(prefs.stacked) ~= "boolean"
                    or type(prefs.retileNativeSnap) ~= "boolean" then
                    hs.alert.show("Invalid Teja Settings appearance")
                    return
                end
                for _, key in ipairs({"tileAllApps", "autoFloatManual", "resizeNeighbors", "fitOversize", "floatOversize", "restoreLayouts", "retileOnDisplayChange"}) do
                    if type(prefs[key]) ~= "boolean" then hs.alert.show("Invalid Teja window behavior"); return end
                end
                local edited = {}
                for _, row in ipairs(result.shortcuts) do
                    if type(row) == "table" and type(row.id) == "string" and type(row.chord) == "string" then
                        edited[row.id] = row.chord
                    end
                end
                local reset = result.resetDefaults == true
                local baseShortcuts = reset and defaultShortcuts or initial.shortcuts
                local updated, changed = {}, reset
                for _, row in ipairs(baseShortcuts) do
                    updated[row.id] = reset and row.chord or (bindings[row.id] or row.chord)
                    if edited[row.id] and edited[row.id] ~= row.chord then
                        updated[row.id], changed = edited[row.id], true
                    end
                end
                if changed then
                    local err = bindAll(updated, true)
                    if err then hs.alert.show(err); return end
                    bindings = updated
                    hs.settings.set("teja.shortcuts", bindings)
                    notifyShortcutsChanged()
                end
                if reset and defaultPreferences then
                    for key, value in pairs(defaultPreferences) do preferences[key] = value end
                end
                local basePreferences = (reset and defaultPreferences) or initial.preferences
                for key, old in pairs(basePreferences) do
                    if prefs[key] ~= nil and prefs[key] ~= old then preferences[key] = prefs[key] end
                end
                hs.settings.set("teja.preferences", preferences)
                if type(result.rules) == "table" then
                    updateRules(result.rules, (reset and (defaultRules or initial.rules)) or initial.rules, reset)
                elseif reset then
                    updateRules(defaultRules or initial.rules, defaultRules or initial.rules, true)
                end
                applyAppearance()
            end)
            task = launched
            if launched and launched:setInput(hs.json.encode(initial) .. "\n"):start() then return end
            if task == launched then task = nil end
        end
        if not popup then popup = hs.menubar.new(false):setMenu(menuItems) end
        popup:popupMenu(hs.mouse.absolutePosition())
    end

    local function applyPreset(name)
        local preset = presets[name]
        if not preset then hs.alert.show("Unknown Teja preset: " .. tostring(name)); return end
        local updated = {}
        for key, value in pairs(bindings) do updated[key] = value end
        for id, chord in pairs(preset) do updated[id] = chord end
        local err = bindAll(updated, true)
        if err then hs.alert.show(err); return end
        bindings = updated
        hs.settings.set("teja.shortcuts", bindings)
        notifyShortcutsChanged()
    end

    return openSettings, menuItems, openCheatsheet, applyPreset
end
