-- Run from this directory with luajit update_test.lua.
local update = dofile("./update.lua")
local root = os.tmpname()
os.remove(root)
local folder = root .. "/Applications/Teja Settings.app/Contents/Resources/teja/"
assert(os.execute('mkdir -p "' .. folder .. '"'))
local function write(name, text)
    local file = assert(io.open(folder .. name, "w"))
    file:write(text)
    file:close()
end
write("VERSION", "1.0.0\n")
for _, name in ipairs({"init", "update", "runtime", "layout", "rules", "session", "settings"}) do
    write(name .. ".lua", "return true")
end

local stored, started, reloads, buttons = {}, {}, 0, {}
hs = {
    settings = {get = function(k) return stored[k] end, set = function(k, v) stored[k] = v end},
    timer = {doAfter = function(_, fn) return {fire = fn} end, doEvery = function(_, fn) return {fire = fn} end},
    task = {new = function(path, _, args)
        assert(path:match("Contents/MacOS/TejaSettings$"))
        return {start = function() table.insert(started, args[1]) end, isRunning = function() return false end}
    end},
    eventtap = {checkMouseButtons = function() return buttons end},
    reload = function() reloads = reloads + 1 end,
}

-- A git or Homebrew copy never updates itself.
assert(update("/opt/homebrew/opt/teja/libexec/") == nil)
assert(update("./") == nil)

local updates = assert(update(folder))
updates.timers[1].fire()
assert(started[1] == "--update")
updates.setAutomatic(false)
updates.timers[2].fire()
assert(#started == 1, "checked while off")
updates.check()
assert(started[2] == "--check-updates")

assert(not updates.reloadIfUpdated(), "reloaded without a new version")
write("VERSION", "1.1.0\n")
write("runtime.lua", "return (")
assert(not updates.reloadIfUpdated(), "reloaded broken files")
write("runtime.lua", "return true")
buttons = {left = true}
assert(not updates.reloadIfUpdated(), "reloaded during a drag")
buttons = {}
assert(updates.reloadIfUpdated() and reloads == 1)
os.execute('rm -rf "' .. root .. '"')
print("update: ok")
