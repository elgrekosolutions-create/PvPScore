-- Stats: the win rate from the game's Statistics (battlegrounds played / won, overall and per BG).
-- Own character: GetStatistic. Others: achievement comparison (needs inspect range), out of combat only.
-- Statistic IDs checked in game on Forever 1.60.1 by PvP Stats & History.
local _, ns = ...
local S = ns.Secret

local Stats = {}
ns.Stats = Stats

Stats.BG_PLAYED, Stats.BG_WON = 839, 840
Stats.PER_BG = {
    wsg = { played = 52, won = 105 },
    ab = { played = 55, won = 51 },
    av = { played = 53, won = 49 },
    di = { played = 64179, won = 64176 },
}
local REFRESH = 6 * 3600 -- re-read someone's statistics after this long
local TIMEOUT = 5
local GAP = 1.5

local pending      -- { key, guid, t, unit }
local bgStart      -- time() we entered the current battleground, nil outside one
local asked = {}   -- [key] = GetTime() of the last request: hovering someone again doesn't re-read them
Stats.RETRY = 60

--- Read recently enough not to ask again: good numbers younger than REFRESH, or anything read in this battleground.
function Stats.Recent(key)
    local st = key and BattleScoreDB.stats[key]
    if not st or st.src then return false end -- shared by someone else: still read it ourselves
    if st.bg and time() - (st.t or 0) < REFRESH then return true end
    return bgStart ~= nil and (st.t or 0) >= bgStart
end

ns:On("PLAYER_ENTERING_WORLD", function()
    local inside, kind = IsInInstance()
    if inside and kind == "pvp" then bgStart = bgStart or time() else bgStart = nil end
end)
local lastRequest = 0

--- "--" = 0, unreadable = nil
function Stats.Parse(v)
    if v == nil or S.Is(v) then return nil end
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    if v == "" or v:find("^%s*%-%-") then return 0 end
    return tonumber((v:gsub("[^%d]", "")))
end

--- Reads overall and per-BG numbers with reader(id). Returns played, won, bg table (nil if unreadable).
function Stats.ReadWith(reader)
    local function get(id)
        local ok, v = S.Call(reader, id)
        return ok and Stats.Parse(v) or nil
    end
    local played, won = get(Stats.BG_PLAYED), get(Stats.BG_WON)
    local bg = {}
    for key, ids in pairs(Stats.PER_BG) do
        local g, w = get(ids.played), get(ids.won)
        if g and g > 0 then bg[key] = { w = math.min(w or 0, g), g = g } end
    end
    return played, won, bg
end

local function store(key, played, won, bg, how, later)
    if not key then ns.Log("stats", "%s: no name, not stored", how); return end
    if not played then ns.Log("stats", "%s %s: Statistics unreadable", how, key); return end
    local parts = {}
    for k, b in pairs(bg) do parts[#parts + 1] = string.format("%s %d/%d", k, b.w, b.g) end
    ns.Log("stats", "%s %s: won %s of %s [%s]", how, key, won, played, table.concat(parts, ", "))
    ns.Store.SetStats(key, won, played, bg, later)
end

function Stats.ReadSelf()
    if InCombatLockdown() then ns.Log("stats", "own read skipped: in combat"); return end
    if type(GetStatistic) ~= "function" then ns.Log("stats", "GetStatistic missing"); return end
    local played, won, bg = Stats.ReadWith(GetStatistic)
    store(ns.Util.FullName("player"), played, won, bg, "own")
end

local function comparisonBusy()
    local f = _G.AchievementFrame
    return f and f.IsShown and f:IsShown()
end

--- Asks the game for unit's Statistics. why = event name, for the log.
function Stats.Request(unit, why)
    if InCombatLockdown() then return end
    if type(SetAchievementComparisonUnit) ~= "function" then ns.Log("stats", "SetAchievementComparisonUnit missing"); return end
    if not S.Bool(UnitIsPlayer(unit)) or S.Bool(UnitIsUnit(unit, "player")) then return end
    local key = ns.Util.FullName(unit)
    if not key then ns.Log("stats", "%s %s: name unreadable", why, unit); return end
    local _, class = UnitClass(unit)
    class = S.Str(class)
    local st = BattleScoreDB.stats[key]
    if st and class and st.class ~= class then ns.Store.SetClass(key, class) end
    if Stats.Recent(key) then return true end
    if GetTime() - (asked[key] or -1e9) < Stats.RETRY then return true end
    local now = GetTime()
    if pending and now - pending.t < TIMEOUT then
        ns.Log("stats", "%s %s: busy with %s", why, key, pending.key); return
    end
    if pending then ns.Log("stats", "timed out waiting for %s", pending.key) end
    if now - lastRequest < GAP then return end -- too soon after the last read: the caller may try again
    if comparisonBusy() then ns.Log("stats", "%s: achievement window open, skipped", key); return end
    if CanInspect and not S.Bool(CanInspect(unit)) then ns.Log("stats", "%s %s: out of inspect range", why, key); return end
    local guid = S.Str(UnitGUID(unit))
    pending, lastRequest = { key = key, guid = guid, t = now, unit = unit, why = why, class = class }, now
    asked[key] = now
    if ClearAchievementComparisonUnit then ClearAchievementComparisonUnit() end
    local ok, err = S.Call(SetAchievementComparisonUnit, unit)
    ns.Log("stats", "%s: requested Statistics for %s (%s)%s", why, key, unit, ok and "" or (" FAILED " .. tostring(err)))
    if not ok then pending = nil end
    return ok
end

ns:On("INSPECT_ACHIEVEMENT_READY", function(guid)
    if not pending then return end
    local p = pending
    guid = S.Str(guid)
    if guid and p.guid and guid ~= p.guid then
        ns.Log("stats", "comparison ready for another player (%s), still waiting for %s", guid, p.key)
        return
    end
    pending = nil
    local played, won, bg = Stats.ReadWith(GetComparisonStatistic)
    if ClearAchievementComparisonUnit then ClearAchievementComparisonUnit() end
    store(p.key, played, won, bg, "compared", true) -- recompute batched: reads can come every 1.5 s
    ns.Store.SetClass(p.key, p.class)
end)

ns:On("UPDATE_MOUSEOVER_UNIT", function() Stats.Request("mouseover", "mouseover") end)
ns:On("PLAYER_TARGET_CHANGED", function() if UnitExists("target") then Stats.Request("target", "target") end end)
ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, Stats.ReadSelf) end)
ns:On("ID_MATCH", function() C_Timer.After(2, Stats.ReadSelf) end)
