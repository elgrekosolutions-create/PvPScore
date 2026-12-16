-- Log: ring buffer in BattleScoreDB.log (read it from the SavedVariables file after /reload), echoed to chat
-- on dev installs. Every argument goes through ns.Secret.Describe, so logging can never trip on a secret value.
--   ns.Log(cat, fmt, ...)    categories: error, load, tooltip, stats, match, comm, store, ui
--   /bscore log [n]            last n lines in chat     /bscore debug on|off|<category>   chat echo
local _, ns = ...

local MAX_DEV, MAX = 1500, 200
local buffer = {}          -- lines before the SavedVariables are loaded
local echo = {}            -- [cat] = true: echoed to chat
local throttle = {}        -- [cat..msg] = last time, so tooltip spam doesn't flood

local function describe(v)
    if ns.Secret then return ns.Secret.Describe(v) end
    return tostring(v)
end

local function store(line)
    local db = BattleScoreDB
    local log = db and db.log
    if not log then buffer[#buffer + 1] = line; return end
    log[#log + 1] = line
    local max = ns.devInstall and MAX_DEV or MAX
    while #log > max do table.remove(log, 1) end
end

function ns.Log(cat, fmt, ...)
    local n = select("#", ...)
    local args = { ... }
    for i = 1, n do args[i] = describe(args[i]) end
    local ok, msg = pcall(string.format, fmt, unpack(args, 1, n))
    if not ok then msg = fmt .. " <format error>" end
    local now = GetTime and GetTime() or 0
    local key = cat .. msg
    if throttle[key] and now - throttle[key] < 2 then return end
    throttle[key] = now
    local line = string.format("%s [%s] %s", date("%H:%M:%S"), cat, msg)
    store(line)
    if cat == "error" or (ns.devInstall and (echo.all or echo[cat])) then
        print("|cffffd100BattleScore|r |cff888888" .. cat .. "|r " .. msg)
    end
end

function ns.LogEcho(cat, on) echo[cat] = on or nil end
function ns.LogEchoing(cat) return echo[cat] or echo.all end

-- Errors from event handlers (Core's xpcall) end up here with a stack.
ns.OnError = function(err)
    ns.Log("error", "%s | %s", err, debugstack and debugstack(2, 4, 0) or "")
end

ns:On("ADDON_LOADED", function(name)
    if name ~= ns.name then return end
    BattleScoreDB = BattleScoreDB or {}
    BattleScoreDB.log = BattleScoreDB.log or {}
    for _, line in ipairs(buffer) do store(line) end
    buffer = {}
    if ns.devInstall then
        local saved = BattleScoreDB.logEcho
        if saved then for k, v in pairs(saved) do echo[k] = v end
        else echo.error, echo.load, echo.stats, echo.match, echo.comm, echo.tooltip = true, true, true, true, true, true end
    end
    ns.Log("load", "v%s build %s dev=%s client=%s", ns.version, ns.build, ns.devInstall and "yes" or "no",
        GetBuildInfo and select(4, GetBuildInfo()) or "?")
end)

-- Missing modules mean a file failed to load (those errors are silent unless scriptErrors is on).
ns:On("ID_LOADED", function()
    for _, m in ipairs({ "Secret", "Rating", "Store", "Stats", "Match", "Comm", "Display" }) do
        if not ns[m] then ns.Log("error", "module %s missing: its file failed to load", m) end
    end
    ns.Log("load", "TooltipDataProcessor=%s Enum.TooltipDataType.Unit=%s PaperDollFrame=%s",
        TooltipDataProcessor ~= nil, Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit, _G.PaperDollFrame ~= nil)
end)
