-- Stats: seeds a player's team rating from the game's Statistics (battlegrounds played / won).
-- Own character: GetStatistic. Others: achievement comparison (needs inspect range), out of combat only.
-- Statistic IDs checked in game on Forever 1.60.1 by PvP Stats & History.
local _, ns = ...
local S = ns.Secret

local Stats = {}
ns.Stats = Stats

Stats.BG_PLAYED, Stats.BG_WON = 839, 840
local REFRESH = 6 * 3600 -- re-read someone's statistics after this long
local TIMEOUT = 5
local GAP = 1.5

local pending      -- { key, guid, t }
local lastRequest = 0

--- "--" = 0, unreadable = nil
function Stats.Parse(v)
    if v == nil or S.Is(v) then return nil end
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    if v == "" or v:find("^%s*%-%-") then return 0 end
    return tonumber((v:gsub("[^%d]", "")))
end

local function store(key, played, won)
    if not key or not played then return end
    local r = ns.Store.Get(key, true)
    r.seedG, r.seedW, r.statT = played, math.min(won or 0, played), time()
    ns:Fire("ID_UPDATED", key)
end

function Stats.ReadSelf()
    if InCombatLockdown() or type(GetStatistic) ~= "function" then return end
    local ok1, p = S.Call(GetStatistic, Stats.BG_PLAYED)
    local ok2, w = S.Call(GetStatistic, Stats.BG_WON)
    if ok1 and ok2 then store(ns.Util.FullName("player"), Stats.Parse(p), Stats.Parse(w)) end
end

local function comparisonBusy()
    local f = _G.AchievementFrame
    return f and f.IsShown and f:IsShown()
end

function Stats.Request(unit)
    if InCombatLockdown() or type(SetAchievementComparisonUnit) ~= "function" then return end
    if not S.Bool(UnitIsPlayer(unit)) or S.Bool(UnitIsUnit(unit, "player")) then return end
    local now = GetTime()
    if pending and now - pending.t < TIMEOUT then return end
    if now - lastRequest < GAP or comparisonBusy() then return end
    if CanInspect and not S.Bool(CanInspect(unit)) then return end
    local key = ns.Util.FullName(unit)
    if not key then return end
    local r = ns.Store.Get(key)
    if r and r.statT and time() - r.statT < REFRESH then return end
    local guid = S.Str(UnitGUID(unit))
    pending, lastRequest = { key = key, guid = guid, t = now }, now
    if ClearAchievementComparisonUnit then ClearAchievementComparisonUnit() end
    S.Call(SetAchievementComparisonUnit, unit)
end

ns:On("INSPECT_ACHIEVEMENT_READY", function(guid)
    if not pending then return end
    local p = pending
    guid = S.Str(guid)
    if guid and p.guid and guid ~= p.guid then return end
    pending = nil
    local ok1, played = S.Call(GetComparisonStatistic, Stats.BG_PLAYED)
    local ok2, won = S.Call(GetComparisonStatistic, Stats.BG_WON)
    if ClearAchievementComparisonUnit then ClearAchievementComparisonUnit() end
    if ok1 and ok2 then store(p.key, Stats.Parse(played), Stats.Parse(won)) end
end)

ns:On("UPDATE_MOUSEOVER_UNIT", function() Stats.Request("mouseover") end)
ns:On("PLAYER_TARGET_CHANGED", function() if UnitExists("target") then Stats.Request("target") end end)
ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, Stats.ReadSelf) end)
ns:On("ID_MATCH", function() C_Timer.After(2, Stats.ReadSelf) end)
