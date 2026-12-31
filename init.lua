local folder = debug.getinfo(1, "S").source:match("^@(.*[/])") or "./"
-- Held globally so its timers are not garbage collected.
tejaUpdates = dofile(folder .. "update.lua")(folder)
return dofile(folder .. "runtime.lua")
