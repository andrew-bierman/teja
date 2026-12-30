-- Automatic updates for the copy of Teja inside an installed app (teja autoupdate on). Sparkle replaces the
-- whole app, Lua included; this starts the check and reloads Hammerspoon once the new files are in place.
-- init.lua runs this before the runtime, so a release with a broken runtime can still be updated.
return function(folder)
    local contents = folder:match("^(.*/Applications/[^/]+%.app/Contents/)Resources/teja/$")
    if not contents or not (hs and hs.timer and hs.task and hs.settings) then return nil end

    local helper = contents .. "MacOS/TejaSettings"
    local files = {"init", "update", "runtime", "layout", "rules", "session", "settings"}
    local updates, tasks = {}, {}

    local function version()
        local file = io.open(folder .. "VERSION")
        if not file then return nil end
        local text = file:read("*a")
        file:close()
        return text:match("%S+")
    end
    local loaded = version()

    function updates.automatic() return hs.settings.get("teja.autoUpdate") ~= false end

    local function start(argument)
        if tasks[argument] and tasks[argument]:isRunning() then return end
        tasks[argument] = hs.task.new(helper, function() end, {argument})
        if tasks[argument] then tasks[argument]:start() end
    end
    function updates.check() start("--check-updates") end
    function updates.setAutomatic(on)
        hs.settings.set("teja.autoUpdate", on)
        if on then start("--update") end
    end

    local function background()
        if updates.automatic() then start("--update") end
    end

    -- Reload only when the installed files are complete and compile, and nothing is being dragged.
    function updates.reloadIfUpdated()
        local current = version()
        if not current or current == loaded then return false end
        for _, name in ipairs(files) do
            if not loadfile(folder .. name .. ".lua") then return false end
        end
        if hs.eventtap and next(hs.eventtap.checkMouseButtons()) then return false end
        hs.reload()
        return true
    end

    updates.timers = {
        hs.timer.doAfter(60, background),
        hs.timer.doEvery(6 * 60 * 60, background),
        hs.timer.doEvery(30, updates.reloadIfUpdated),
    }
    return updates
end
