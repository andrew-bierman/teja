local folder = debug.getinfo(1, "S").source:match("^@(.*[/])") or "./"
return dofile(folder .. "runtime.lua")
