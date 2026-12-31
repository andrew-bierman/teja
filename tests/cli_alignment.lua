-- Pure Lua/LuaJIT cross-surface alignment test (no Hammerspoon required).
-- Validates alignment across:
--   1. runtime.lua action definitions & IPC commandActions (read-only)
--   2. TejaSettings.swift shortcut presets, cheatsheet formatter & demo entries (read-only)
--   3. bin/teja --help, static dispatch, runtime dispatch, and error/suggestion UX
--   4. integrations/tinycast/*.sh Raycast/Tinycast script pack
--   5. README.md Default Shortcuts table and CLI & Tinycast documentation

local scriptPath = debug.getinfo(1, "S").source:match("^@(.*)$") or "tests/cli_alignment.lua"
local scriptDir = scriptPath:match("^(.*)[/]") or "."
local rootDir = scriptDir:gsub("[/]?tests$", "")
if rootDir == "" then rootDir = "." end

local function readFile(relPath)
    local full = rootDir .. "/" .. relPath
    local fh, err = io.open(full, "r")
    assert(fh, "Failed to open " .. full .. ": " .. tostring(err))
    local content = fh:read("*a")
    fh:close()
    return content
end

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function shellQuote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function sortedKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do table.insert(keys, k) end
    table.sort(keys)
    return keys
end

local function assertSetEquals(label, actual, expected)
    local missing, extra = {}, {}
    for k in pairs(expected) do
        if not actual[k] then table.insert(missing, k) end
    end
    for k in pairs(actual) do
        if not expected[k] then table.insert(extra, k) end
    end
    table.sort(missing)
    table.sort(extra)
    if #missing > 0 or #extra > 0 then
        local parts = {label .. " mismatch:"}
        if #missing > 0 then table.insert(parts, "  missing: " .. table.concat(missing, ", ")) end
        if #extra > 0 then table.insert(parts, "  extra:   " .. table.concat(extra, ", ")) end
        error(table.concat(parts, "\n"))
    end
end

local function runShellCapture(shellCmd)
    local pipe = assert(io.popen(shellCmd, "r"))
    local raw = pipe:read("*a")
    pipe:close()
    local body, code = raw:match("^(.*)\n__EXIT__=(%d+)\n?$")
    if not body then
        code = raw:match("^__EXIT__=(%d+)\n?$")
        body = ""
    end
    assert(code, "Failed to capture exit code from command: " .. shellCmd .. "\nOutput:\n" .. raw)
    return body, tonumber(code)
end

local cliPath = shellQuote(rootDir .. "/bin/teja")

local function runCLI(argList, envPrefix)
    local prefix = envPrefix and (envPrefix .. " ") or ""
    local args = {}
    for _, a in ipairs(argList or {}) do
        table.insert(args, shellQuote(a))
    end
    local argStr = table.concat(args, " ")
    local cmd = string.format(
        [[out=$(%s%s %s 2>/dev/null); code=$?; printf '%%s\n__EXIT__=%%d\n' "$out" "$code"]],
        prefix, cliPath, argStr
    )
    local errCmd = string.format(
        [[err=$(%s%s %s 2>&1 >/dev/null); code=$?; printf '%%s\n__EXIT__=%%d\n' "$err" "$code"]],
        prefix, cliPath, argStr
    )
    local stdout, code = runShellCapture(cmd)
    local stderr, errCode = runShellCapture(errCmd)
    assert(code == errCode, "Inconsistent exit code for bin/teja " .. argStr)
    return stdout, stderr, code
end

-- ============================================================================
-- 1. Parse TejaSettings.swift (presets, cheatsheet formatter, sampleShortcuts)
-- ============================================================================
local swiftSrc = readFile("TejaSettings.swift")

local function parseSwiftStringDict(source, name)
    local body = source:match("let%s+" .. name .. "%s*:%s*%[String:%s*String%]%s*=%s*%[(.-)%]")
    assert(body, "Could not parse Swift dictionary '" .. name .. "' from TejaSettings.swift")
    local map = {}
    local count = 0
    for k, v in body:gmatch('"([^"]+)"%s*:%s*"([^"]*)"') do
        assert(map[k] == nil, "Duplicate key '" .. k .. "' in Swift dictionary " .. name)
        map[k] = v
        count = count + 1
    end
    assert(count > 0, "Swift dictionary '" .. name .. "' parsed 0 entries")
    return map, count
end

local defaultPreset = parseSwiftStringDict(swiftSrc, "defaultPreset")
local omarchyPreset = parseSwiftStringDict(swiftSrc, "omarchyPreset")
local hyprlandPreset = parseSwiftStringDict(swiftSrc, "hyprlandPreset")
local chordSymbols = parseSwiftStringDict(swiftSrc, "symbols")

assertSetEquals("TejaSettings.swift omarchyPreset vs defaultPreset", omarchyPreset, defaultPreset)
assertSetEquals("TejaSettings.swift hyprlandPreset vs defaultPreset", hyprlandPreset, defaultPreset)

local validModifiers = {ctrl = true, alt = true, shift = true, cmd = true}

local function formatChordWithSwiftSymbols(chord)
    local cleaned = trim(chord):lower()
    if cleaned == "" then return "Off" end
    local out = {}
    for token in (cleaned .. "+"):gmatch("(.-)%+") do
        table.insert(out, chordSymbols[token] or token:upper())
    end
    return table.concat(out)
end

local function validatePreset(name, preset)
    local seenChords = {}
    for id, chord in pairs(preset) do
        if chord ~= "" then
            local mods, key = {}, nil
            for token in (chord .. "+"):gmatch("(.-)%+") do
                assert(key == nil, name .. "." .. id .. " has trailing tokens after key: " .. chord)
                if validModifiers[token] then
                    assert(not mods[token], name .. "." .. id .. " repeats modifier '" .. token .. "': " .. chord)
                    mods[token] = true
                    assert(chordSymbols[token], "CheatsheetView.formatChord missing symbol for modifier '" .. token .. "'")
                else
                    assert(token:match("^[%w_-]+$"), name .. "." .. id .. " invalid key token: " .. chord)
                    if #token > 1 then
                        assert(chordSymbols[token], "CheatsheetView.formatChord missing symbol for key '" .. token .. "'")
                    end
                    key = token
                end
            end
            assert(key and next(mods), name .. "." .. id .. " must have at least one modifier and one key: " .. chord)
            assert(not seenChords[chord], name .. " duplicate chord '" .. chord .. "' shared by '" .. tostring(seenChords[chord]) .. "' and '" .. id .. "'")
            seenChords[chord] = id
        end
    end
end

-- Lua presets in settings.lua must be identical to the Swift ones.
local function parseLuaPreset(source, name)
    local body = source:match("local%s+" .. name .. "%s*=%s*(%b{})")
    assert(body, "Could not parse Lua preset '" .. name .. "' from settings.lua")
    local map = {}
    for k, v in body:gmatch('([%w_]+)%s*=%s*"([^"]*)"') do
        assert(map[k] == nil, "Duplicate key '" .. k .. "' in Lua preset " .. name)
        map[k] = v
    end
    assert(next(map), "Lua preset '" .. name .. "' parsed 0 entries")
    return map
end
local luaPresets = {
    default = parseLuaPreset(readFile("settings.lua"), "defaultPreset"),
    omarchy = parseLuaPreset(readFile("settings.lua"), "omarchyPreset"),
    hyprland = parseLuaPreset(readFile("settings.lua"), "hyprlandPreset"),
}
assertSetEquals("settings.lua defaultPreset vs TejaSettings.swift defaultPreset", luaPresets.default, defaultPreset)
assertSetEquals("settings.lua omarchyPreset vs TejaSettings.swift omarchyPreset", luaPresets.omarchy, omarchyPreset)
assertSetEquals("settings.lua hyprlandPreset vs TejaSettings.swift hyprlandPreset", luaPresets.hyprland, hyprlandPreset)

validatePreset("defaultPreset", defaultPreset)
validatePreset("omarchyPreset", omarchyPreset)
validatePreset("hyprlandPreset", hyprlandPreset)

-- Parse DemoRenderer.sampleShortcuts (cheatsheet sample entries in TejaSettings.swift).
local sampleBlock = swiftSrc:match("let%s+sampleShortcuts:%s*%[Shortcut%]%s*=%s*%[(.-)%]")
assert(sampleBlock, "Could not parse DemoRenderer.sampleShortcuts from TejaSettings.swift")
local sampleShortcuts = {}
for id, label, chord in sampleBlock:gmatch('Shortcut%(%s*id:%s*"([^"]+)"%s*,%s*label:%s*"([^"]+)"%s*,%s*chord:%s*"([^"]*)"%s*%)') do
    table.insert(sampleShortcuts, {id = id, label = label, chord = chord})
end
assert(#sampleShortcuts >= 5, "Expected sampleShortcuts in TejaSettings.swift, found " .. #sampleShortcuts)
for _, sample in ipairs(sampleShortcuts) do
    assert(defaultPreset[sample.id] ~= nil, "DemoRenderer.sampleShortcuts references unknown id: " .. sample.id)
    assert(sample.label ~= "", "DemoRenderer.sampleShortcuts empty label for id: " .. sample.id)
end

-- ============================================================================
-- 2. Parse runtime.lua (actions & commandActions, read-only)
-- ============================================================================
local runtimeSrc = readFile("runtime.lua")

local actionsBlock = runtimeSrc:match("local%s+actions%s*=%s*(%b{})")
assert(actionsBlock, "Could not parse 'local actions = {...}' from runtime.lua")

local runtimeActions = {}
local runtimeLabels = {}
local runtimeDefaults = {}

for id, label, chord in actionsBlock:gmatch('{%s*"([^"]+)"%s*,%s*"([^"]+)"%s*,%s*"([^"]*)"') do
    assert(not runtimeActions[id], "Duplicate action id in runtime.lua: " .. id)
    runtimeActions[id] = true
    runtimeLabels[id] = label
    runtimeDefaults[id] = chord
end

-- Parse loop-generated focus_*/swap_* and goto_space_*/space_* entries from runtime.lua.
local postActions = runtimeSrc:match("local%s+actions%s*=%s*%b{}(.-)local%s+function%s+applyAppearance")
assert(postActions, "Could not parse dynamic action loops in runtime.lua")

local dirList = postActions:match('for%s+_,%s*direction%s+in%s+ipairs%(%s*(%b{})%s*%)')
assert(dirList, "Could not find directional action loop in runtime.lua")
for dir in dirList:gmatch('"([^"]+)"') do
    if postActions:find('"focus_" .. direction', 1, true) then
        local id = "focus_" .. dir
        runtimeActions[id] = true
        runtimeLabels[id] = "Focus " .. dir
        runtimeDefaults[id] = "alt+" .. dir
    end
    if postActions:find('"swap_" .. direction', 1, true) then
        local id = "swap_" .. dir
        runtimeActions[id] = true
        runtimeLabels[id] = "Swap " .. dir
        runtimeDefaults[id] = "alt+shift+" .. dir
    end
end

local spaceStart, spaceEnd = postActions:match("for%s+index%s*=%s*(%d+)%s*,%s*(%d+)%s+do")
assert(spaceStart and spaceEnd, "Could not find Desktop 1..5 action loop in runtime.lua")
for i = tonumber(spaceStart), tonumber(spaceEnd) do
    if postActions:find('"goto_space_" .. index', 1, true) then
        local id = "goto_space_" .. i
        runtimeActions[id] = true
        runtimeLabels[id] = "Switch to Desktop " .. i
        runtimeDefaults[id] = ""
    end
    if postActions:find('"space_" .. index', 1, true) then
        local id = "space_" .. i
        runtimeActions[id] = true
        runtimeLabels[id] = "Send window to Desktop " .. i
        runtimeDefaults[id] = "alt+shift+" .. i
    end
end

-- Cross-check runtime.lua shortcut actions vs TejaSettings.swift defaultPreset.
assertSetEquals("runtime.lua actions vs TejaSettings.swift defaultPreset", runtimeActions, defaultPreset)
for id, expectedChord in pairs(defaultPreset) do
    assert(runtimeDefaults[id] == expectedChord,
        string.format("Default chord drift for '%s': runtime.lua='%s' vs TejaSettings.swift='%s'",
            id, tostring(runtimeDefaults[id]), tostring(expectedChord)))
end
for _, sample in ipairs(sampleShortcuts) do
    assert(runtimeLabels[sample.id] == sample.label,
        string.format("DemoRenderer label drift for '%s': TejaSettings.swift='%s' vs runtime.lua='%s'",
            sample.id, sample.label, tostring(runtimeLabels[sample.id])))
end

-- Parse extra IPC-only commandActions in runtime.lua.
local cmdActionsBlock = runtimeSrc:match("local%s+commandActions%s*=%s*(%b{})")
assert(cmdActionsBlock, "Could not parse 'local commandActions = {...}' from runtime.lua")
local runtimeCommandActions = {}
for id in pairs(runtimeActions) do runtimeCommandActions[id] = true end
for id in cmdActionsBlock:gmatch("([%a_][%w_]*)%s*=%s*function") do
    runtimeCommandActions[id] = true
end
-- Non-function entries (tinycast_on/off/sync, presets) reference locals.
for id in cmdActionsBlock:gmatch("([%a_][%w_]*)%s*=%s*[a-z]") do
    runtimeCommandActions[id] = true
end

-- ============================================================================
-- 3. Parse and execute bin/teja (--help, dispatch, version, error/suggestions)
-- ============================================================================
local helpOut, helpErr, helpCode = runCLI({"--help"})
assert(helpCode == 0 and helpErr == "", "bin/teja --help failed: code=" .. helpCode .. " err=" .. helpErr)

for _, flag in ipairs({"-h", "help"}) do
    local out, err, code = runCLI({flag})
    assert(code == 0 and err == "" and out == helpOut, "bin/teja " .. flag .. " output diverged from --help")
end
do
    local out, err, code = runCLI({})
    assert(code == 0 and err == "" and out == helpOut, "bin/teja (no args) output diverged from --help")
end

-- Parse Commands: section from bin/teja --help.
local helpTopCommands = {}
local cliInvocations = {} -- list of {args = {...}, label = "..."}
local inCommands = false
for line in (helpOut .. "\n"):gmatch("(.-)\n") do
    if line:match("^Commands:%s*$") then
        inCommands = true
    elseif inCommands and line:match("^%s+%S") then
        local spec = line:match("^%s+(.-)%s%s+")
        assert(spec, "Could not parse command column from bin/teja --help line: " .. line)
        if spec:match("^help,") then
            helpTopCommands["help"] = true
        elseif spec:match("^version,") then
            helpTopCommands["--version"] = true
        else
            local cmd, bracket, choices = spec:match("^([%w-]+)%s+([%[{])([^%]}]+)[%]}]$")
            if cmd then
                helpTopCommands[cmd] = true
                if bracket == "[" then
                    table.insert(cliInvocations, {args = {cmd}, label = cmd})
                end
                for choice in (choices .. "|"):gmatch("(.-)|") do
                    table.insert(cliInvocations, {args = {cmd, choice}, label = cmd .. " " .. choice})
                end
            else
                local single = spec:match("^([%w-]+)$")
                assert(single, "Unrecognized command spec in bin/teja --help: " .. spec)
                helpTopCommands[single] = true
                table.insert(cliInvocations, {args = {single}, label = single})
            end
        end
    end
end
assert(#cliInvocations > 0, "Parsed 0 CLI command invocations from bin/teja --help")

-- Dynamically execute every documented CLI command using TEJA_OPEN_CMD=/bin/echo (no Hammerspoon!).
local cliDispatchedActions = {}
for _, inv in ipairs(cliInvocations) do
    if inv.args[1] == "autoupdate" then
        assert(io.open(rootDir .. "/bin/teja-autoupdate", "r"), "bin/teja-autoupdate missing")
    else
    local out, err, code = runCLI(inv.args, "TEJA_OPEN_CMD=/bin/echo")
    assert(code == 0 and err == "",
        string.format("bin/teja %s failed: code=%d err=%s", inv.label, code, err))
    local action = trim(out):match("^%-g hammerspoon://teja%-action%?action=([%w_]+)$")
    assert(action,
        string.format("bin/teja %s did not dispatch expected URL; got: %q", inv.label, out))
    assert(not cliDispatchedActions[action],
        string.format("Multiple bin/teja invocations dispatch identical action '%s'", action))
    cliDispatchedActions[action] = inv.label
    end
end

-- Cross-check bin/teja dispatched actions vs runtime.lua commandActions (1-to-1),
-- except the preset_* actions, which are Tinycast-only (no CLI verb).
local cliExpected = {}
for id in pairs(runtimeCommandActions) do
    if not id:match("^preset_") then cliExpected[id] = true end
end
assertSetEquals("bin/teja dispatched actions vs runtime.lua commandActions", cliDispatchedActions, cliExpected)
for id in pairs(defaultPreset) do
    assert(cliDispatchedActions[id], "TejaSettings.swift shortcut '" .. id .. "' is unreachable via bin/teja")
end

-- Static check: ensure bin/teja has no undocumented literal action= assignments outside tested dispatch.
local cliSrc = readFile("bin/teja")
for literal in cliSrc:gmatch("action=([%a_][%w_]*)") do
    assert(cliDispatchedActions[literal],
        "bin/teja assigns undocumented literal action='" .. literal .. "' not covered by --help")
end

-- Version flags check.
local expectedVersion = trim(readFile("VERSION"))
for _, flag in ipairs({"--version", "-v", "version"}) do
    local out, err, code = runCLI({flag})
    assert(code == 0 and err == "" and trim(out) == "teja " .. expectedVersion,
        "bin/teja " .. flag .. " mismatch: code=" .. code .. " out=" .. out .. " err=" .. err)
end

-- Per-command help check.
for _, cmd in ipairs({"focus", "swap", "snap", "space", "goto", "display-next", "cheatsheet"}) do
    local out1, err1, code1 = runCLI({"help", cmd})
    assert(code1 == 0 and err1 == "" and out1:find("teja " .. cmd, 1, true),
        "bin/teja help " .. cmd .. " failed: " .. out1 .. err1)
    local out2, err2, code2 = runCLI({cmd, "--help"})
    assert(code2 == 0 and err2 == "" and out2 == out1,
        "bin/teja " .. cmd .. " --help diverged from help " .. cmd)
end

-- Error & suggestion UX checks.
local function assertCLIError(args, expectedSnippets, forbiddenSnippets)
    local out, err, code = runCLI(args)
    local desc = "bin/teja " .. table.concat(args, " ")
    assert(code == 2, desc .. " expected exit code 2, got " .. tostring(code))
    assert(out == "", desc .. " expected empty stdout on error, got: " .. out)
    for _, snippet in ipairs(expectedSnippets or {}) do
        assert(err:find(snippet, 1, true),
            string.format("%s stderr missing %q; got:\n%s", desc, snippet, err))
    end
    for _, forbidden in ipairs(forbiddenSnippets or {}) do
        assert(not err:find(forbidden, 1, true),
            string.format("%s stderr should not contain %q; got:\n%s", desc, forbidden, err))
    end
end

assertCLIError({"focs"}, {"unknown command 'focs'", "Did you mean 'focus'?", "teja --help"})
assertCLIError({"snpa"}, {"unknown command 'snpa'", "Did you mean 'snap'?"})
assertCLIError({"retil"}, {"unknown command 'retil'", "Did you mean 'retile'?"})
assertCLIError({"cheatshet"}, {"unknown command 'cheatshet'", "Did you mean 'cheatsheet'?"})
assertCLIError({"dsplay-next"}, {"unknown command 'dsplay-next'", "Did you mean 'display-next'?"})
assertCLIError({"max"}, {"unknown command 'max'", "Did you mean 'snap maximize'?"})
assertCLIError({"center"}, {"unknown command 'center'", "Did you mean 'snap center'?"})
assertCLIError({"unpause"}, {"unknown command 'unpause'", "Did you mean 'resume'?"})
assertCLIError({"cheat"}, {"unknown command 'cheat'", "Did you mean 'cheatsheet'?"})
assertCLIError({"display"}, {"unknown command 'display'", "Did you mean 'display-next'?"})
assertCLIError({"-V"}, {"unknown command '-V'", "Did you mean '--version'?"})
assertCLIError({"--versin"}, {"unknown command '--versin'", "Did you mean '--version'?"})
assertCLIError({"--hlp"}, {"unknown command '--hlp'", "Did you mean '--help'?"})
assertCLIError({"help", "focus", "extra"}, {"unexpected argument 'extra' for 'help'"})
assertCLIError({"invalid-subcommand"}, {"unknown command 'invalid-subcommand'", "teja --help"}, {"Did you mean"})
assertCLIError({"help", "boguscmd"}, {"unknown command 'boguscmd'", "teja --help"})
assertCLIError({"snap"}, {"missing argument for 'snap'", "maximize", "center"})
assertCLIError({"focus"}, {"missing argument for 'focus'", "left, right, up, down"})
assertCLIError({"space"}, {"missing argument for 'space'", "1, 2, 3, 4, 5, new, prev, next"})
assertCLIError({"goto"}, {"missing argument for 'goto'", "1, 2, 3, 4, 5"})
assertCLIError({"snap", "max"}, {"unknown snap target 'max'", "Did you mean 'maximize'?"})
assertCLIError({"snap", "top"}, {"unknown snap target 'top'", "Did you mean 'up'?"})
assertCLIError({"snap", "bottom"}, {"unknown snap target 'bottom'", "Did you mean 'down'?"})
assertCLIError({"focus", "lft"}, {"unknown focus target 'lft'", "Did you mean 'left'?"})
assertCLIError({"swap", "rigth"}, {"unknown swap target 'rigth'", "Did you mean 'right'?"})
assertCLIError({"space", "previous"}, {"unknown space target 'previous'", "Did you mean 'prev'?"})
assertCLIError({"goto", "9"}, {"unknown goto target '9'", "Expected one of: 1, 2, 3, 4, 5"}, {"Did you mean"})
assertCLIError({"float", "extra"}, {"unexpected argument 'extra' for 'float'"})
assertCLIError({"focus", "left", "extra"}, {"unexpected argument 'extra' for 'focus'"})
assertCLIError({"--version", "extra"}, {"unexpected argument 'extra' for '--version'"})

-- ============================================================================
-- 4. Parse and validate integrations/tinycast/*.sh
-- ============================================================================
local tinycastListPipe = assert(io.popen("ls -1 " .. shellQuote(rootDir .. "/integrations/tinycast") .. "/*.sh", "r"))
local tinycastFiles = {}
for line in tinycastListPipe:lines() do
    table.insert(tinycastFiles, line)
end
tinycastListPipe:close()
assert(#tinycastFiles > 0, "No Tinycast scripts found in integrations/tinycast/")

local tinycastActions = {}
local tinycastTitles = {}

for _, fullPath in ipairs(tinycastFiles) do
    local base = fullPath:match("([^/]+)$")
    local _, execCode = runShellCapture("test -x " .. shellQuote(fullPath) .. "; printf '\\n__EXIT__=%d\\n' $?")
    assert(execCode == 0, "Tinycast script is not executable: integrations/tinycast/" .. base)

    local content = readFile("integrations/tinycast/" .. base)
    local lines = {}
    for line in (content .. "\n"):gmatch("(.-)\n") do
        table.insert(lines, line)
    end
    assert(lines[1] == "#!/bin/sh", base .. ": line 1 must be #!/bin/sh")
    assert(lines[2] == "# @raycast.schemaVersion 1", base .. ": line 2 must be '# @raycast.schemaVersion 1'")
    local title = lines[3] and lines[3]:match("^# @raycast%.title (.+)$")
    assert(title and trim(title) ~= "", base .. ": line 3 must define a non-empty '# @raycast.title'")
    assert(lines[4] == "# @raycast.mode silent", base .. ": line 4 must be '# @raycast.mode silent'")
    assert(lines[5] == "# @raycast.needsConfirmation false", base .. ": line 5 must be '# @raycast.needsConfirmation false'")
    assert(lines[6] == "", base .. ": line 6 must be blank before exec line")

    local action = lines[7] and lines[7]:match("^exec /usr/bin/open %-g 'hammerspoon://teja%-action%?action=([%w_]+)'$")
    assert(action, base .. ": line 7 must match exec /usr/bin/open -g 'hammerspoon://teja-action?action=<id>'")
    assert(#lines == 8 and lines[8] == "", base .. ": unexpected trailing lines after exec statement")

    assert(not tinycastTitles[title], "Duplicate @raycast.title '" .. title .. "' in " .. base .. " and " .. tostring(tinycastTitles[title]))
    tinycastTitles[title] = base

    assert(not tinycastActions[action], "Duplicate Tinycast action '" .. action .. "' in " .. base .. " and " .. tostring(tinycastActions[action]))
    tinycastActions[action] = base

    assert(runtimeCommandActions[action], base .. " targets unknown runtime action: " .. action)
    if not action:match("^preset_") then
        assert(cliDispatchedActions[action], base .. " targets action missing from bin/teja: " .. action)
    end
end

-- Every runtime command action (shortcuts, pause/resume, presets, tinycast
-- on/off/sync, reload) must have exactly one Tinycast script.
assertSetEquals("integrations/tinycast/*.sh actions vs runtime commandActions", tinycastActions, runtimeCommandActions)

-- tinycast.lua: stable UUIDs, name formatting, desired list shape.
local Tinycast = dofile(rootDir .. "/tinycast.lua")
local seenUuids = {}
for id in pairs(runtimeCommandActions) do
    local uuid = Tinycast.uuidFor(id)
    assert(uuid:match("^00000000%-0000%-4000%-8000%-[0-9a-f]+$"), "Bad managed UUID for " .. id .. ": " .. uuid)
    assert(not seenUuids[uuid], "Duplicate managed UUID " .. uuid)
    seenUuids[uuid] = id
end
assert(Tinycast.formatName("Focus left", "alt+left") == "Teja: Focus left  ⌥←")
assert(Tinycast.formatName("Switch to Desktop 1", "") == "Teja: Switch to Desktop 1")
local sampleActions = {{"focus_left", "Focus left", "alt+left"}, {"goto_space_1", "Switch to Desktop 1", ""}}
local desired = Tinycast.desiredCommands(sampleActions, {focus_left = "ctrl+alt+left"})
assert(#desired == 2 and desired[1].name == "Teja: Focus left  ⌃⌥←", "desiredCommands name drift")
assert(desired[1].id == Tinycast.uuidFor("focus_left"))
assert(desired[2].command == "/usr/bin/open -g 'hammerspoon://teja-action?action=goto_space_1'")

-- sync.js: JXA merge, domain overridable, preserves user fields.
local syncSrc = readFile("integrations/tinycast/sync.js")
assert(syncSrc:find("customCommands", 1, true), "sync.js must read customCommands")
assert(syncSrc:find("customCommandsEnabled", 1, true), "sync.js must set customCommandsEnabled")
assert(syncSrc:find("TEJA_TINYCAST_DOMAIN", 1, true), "sync.js domain must be overridable")
assert(syncSrc:find("00000000%-0000%-4000%-8000%-", 1, true) or syncSrc:find("00000000-0000-4000-8000-", 1, true), "sync.js must recognise managed UUID prefix")
assert(syncSrc:find("integrations\\/tinycast", 1, true) or syncSrc:find("integrations/tinycast", 1, true), "sync.js must drop old Raycast imports")
assert(syncSrc:find("OLD_IMPORT_RE", 1, true), "sync.js must match old Raycast imports strictly")
assert(syncSrc:find("isKindOfClass", 1, true), "sync.js must reject non-Data customCommands")
assert(syncSrc:find("fileHandleWithStandardOutput", 1, true), "sync.js must write status to stdout")
assert(syncSrc:find("canonicalStringify", 1, true), "sync.js must compare entries canonically")
assert(runtimeSrc:find('status == "changed"', 1, true), "runtime.lua must match exact 'changed' status")
assert(runtimeSrc:find('#desired == 0 and "[]"', 1, true), "runtime.lua must encode empty desired list as JSON array")

-- ============================================================================
-- 5. Parse and validate README.md (Default Shortcuts table & CLI/Tinycast section)
-- ============================================================================
local readmeSrc = readFile("README.md")

-- 5a. Default Shortcuts table alignment against TejaSettings.swift defaultPreset.
local shortcutsSection = readmeSrc:match("## Default Shortcuts(.-)\n## ")
assert(shortcutsSection, "Could not locate '## Default Shortcuts' section in README.md")

local readmeActiveChords = {}
local readmeOffDesktopSwitch = false

local function expandReadmeChordToken(token)
    local t = trim(token)
    local arrowPrefix = t:match("^(.+)%s+%+%s+Arrow$")
    if arrowPrefix then
        return {arrowPrefix .. "←", arrowPrefix .. "→", arrowPrefix .. "↑", arrowPrefix .. "↓"}
    end
    return {t}
end

for line in (shortcutsSection .. "\n"):gmatch("(.-)\n") do
    local actionCol, defaultCol = line:match("^|%s*(.-)%s*|%s*(.-)%s*|$")
    if actionCol and actionCol ~= "Action" and not actionCol:match("^%-+$") then
        if defaultCol:match("^Off") then
            if actionCol:find("Switch to Desktop 1", 1, true) then
                readmeOffDesktopSwitch = true
            end
        else
            -- Check numbered range like `⌥⇧1` – `⌥⇧5` (en-dash is multi-byte UTF-8, so match outside [...]).
            local rangePre, rStart, rangePre2, rEnd = defaultCol:match("`([^`]-)(%d)`%s*–%s*`([^`]-)(%d)`")
            if not rangePre then
                rangePre, rStart, rangePre2, rEnd = defaultCol:match("`([^`]-)(%d)`%s*%-%s*`([^`]-)(%d)`")
            end
            if rangePre and rangePre == rangePre2 then
                for i = tonumber(rStart), tonumber(rEnd) do
                    local chord = rangePre .. i
                    assert(not readmeActiveChords[chord], "Duplicate shortcut in README table: " .. chord)
                    readmeActiveChords[chord] = actionCol
                end
            else
                local found = 0
                for backticked in defaultCol:gmatch("`([^`]+)`") do
                    for _, expanded in ipairs(expandReadmeChordToken(backticked)) do
                        assert(not readmeActiveChords[expanded], "Duplicate shortcut in README table: " .. expanded)
                        readmeActiveChords[expanded] = actionCol
                        found = found + 1
                    end
                end
                assert(found > 0, "Could not parse any shortcut chord in README row: " .. line)
            end
        end
    end
end

local expectedActiveChords = {}
local expectedOffIds = {}
for id, chord in pairs(defaultPreset) do
    if chord == "" then
        expectedOffIds[id] = true
    else
        expectedActiveChords[formatChordWithSwiftSymbols(chord)] = id
    end
end

assertSetEquals("README.md Default Shortcuts chords vs TejaSettings.swift defaultPreset", readmeActiveChords, expectedActiveChords)
if next(expectedOffIds) then
    assert(readmeOffDesktopSwitch, "README.md Default Shortcuts table must document unassigned Switch to Desktop 1–5 (Off)")
end

-- Verify Omarchy highlights mentioned below the README shortcuts table match TejaSettings.swift omarchyPreset.
for i = 1, 5 do
    assert(formatChordWithSwiftSymbols(omarchyPreset["goto_space_" .. i]) == "⌥" .. i,
        "Omarchy goto_space_" .. i .. " diverged from README prose")
end
assert(shortcutsSection:find("`⌥1`–`⌥5`", 1, true), "README shortcuts prose missing Omarchy `⌥1`–`⌥5`")
assert(shortcutsSection:find("`" .. formatChordWithSwiftSymbols(omarchyPreset.snap_maximize) .. "` maximize", 1, true),
    "README shortcuts prose Omarchy maximize chord diverged from TejaSettings.swift")
assert(shortcutsSection:find("`" .. formatChordWithSwiftSymbols(omarchyPreset.float) .. "` float", 1, true),
    "README shortcuts prose Omarchy float chord diverged from TejaSettings.swift")
assert(shortcutsSection:find("`" .. formatChordWithSwiftSymbols(omarchyPreset.cheatsheet) .. "` cheatsheet", 1, true),
    "README shortcuts prose Omarchy cheatsheet chord diverged from TejaSettings.swift")

-- 5b. CLI & Tinycast section alignment against bin/teja --help and integrations/tinycast/*.sh.
local cliSection = readmeSrc:match("## CLI & Tinycast(.-)\n## ")
assert(cliSection, "Could not locate '## CLI & Tinycast' section in README.md")

local cliListText = cliSection:match("terminal actions %((.-)%)")
assert(cliListText, "Could not parse terminal actions list in README.md '## CLI & Tinycast'")
local readmeCliCommands = {}
for cmd in cliListText:gmatch("`([^`]+)`") do
    readmeCliCommands[cmd] = true
end
assertSetEquals("README.md CLI command list vs bin/teja --help", readmeCliCommands, helpTopCommands)

local verifiedTinycastMentions = 0
for bold in cliSection:gmatch("%*%*([^%*]+)%*%*") do
    if bold:match("^Teja ") or bold:match(" Teja$") then
        assert(tinycastTitles[bold],
            "README.md mentions Tinycast command '" .. bold .. "' that does not exist in integrations/tinycast/*.sh")
        verifiedTinycastMentions = verifiedTinycastMentions + 1
    end
end
assert(verifiedTinycastMentions >= 4, "Expected at least 4 verified Tinycast command titles in README.md")

-- Every Lua file Teja loads at runtime must be copied into the app bundle.
do
    local function read(path) local f = assert(io.open(path)); local s = f:read("*a"); f:close(); return s end
    local copied = assert(read("build-settings.sh"):match("\ncp %-R ([^\n]-) \"%$resources/teja/\""), "bundle copy line not found")
    copied = " " .. copied .. " "
    for _, source in ipairs({"init.lua", "runtime.lua", "settings.lua", "tinycast.lua"}) do
        for name in read(source):gmatch('dofile%(folder %.%. "([%w_]+%.lua)"%)') do
            assert(copied:find(" " .. name .. " ", 1, true), "build-settings.sh does not ship " .. name)
        end
    end
end
print(string.format(
    "CLI & launcher alignment passed: %d presets/runtime actions, %d CLI actions, %d Tinycast scripts, %d README shortcuts verified",
    #sortedKeys(defaultPreset), #sortedKeys(cliDispatchedActions), #tinycastFiles, #sortedKeys(readmeActiveChords)
))
