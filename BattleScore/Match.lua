-- Match: reads the battleground scoreboard when a match ends and stores it as a match record.
-- Scoreboard numbers are readable once the match is complete (PvP Stats & History saw no secrets there);
-- anything secret is skipped through ns.Secret anyway.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local Match = {}
ns.Match = Match

local READS = { 1, 3, 6 } -- seconds after the end; the last read stores the fullest one

local function inBattleground()
    local _, t = IsInInstance()
    return t == "pvp"
end

-- column id -> category ("assault", "defend", "cap", "ret", "other"), from the game's column names
local function columnCategories()
    local cats = {}
    if not C_PvP.GetMatchPVPStatColumns then return cats end
    local ok, cols = S.Call(C_PvP.GetMatchPVPStatColumns)
    if not ok or type(cols) ~= "table" then return cats end
    for _, col in ipairs(cols) do
        local id = S.Num(col.pvpStatID)
        if id then cats[id] = R.ObjCategory(S.Str(col.name)) end
    end
    return cats
end

local function objectives(stats, cats)
    local o = {}
    if type(stats) ~= "table" then return o end
    for _, st in ipairs(stats) do
        local id, v = S.Num(st.pvpStatID), S.Num(st.pvpStatValue)
        if id and v and v > 0 then
            local cat = cats[id] or "other"
            o[cat] = (o[cat] or 0) + v
        end
    end
    return o
end

-- name from the scoreboard -> "Name-Surname"
local function keyOf(name)
    name = ns.Util.NormName(S.Str(name))
    if not name or name == "" then return nil end
    if not name:find("-", 1, true) then
        local me = S.Str(UnitName("player"))
        if name == me then return ns.Util.FullName("player") end
    end
    return name
end

--- Reads the scoreboard: { players = { {key, team, dmg, heal, kb, deaths, o, class} }, secret = count }
function Match.Read()
    local n = S.Num((select(2, S.Call(GetNumBattlefieldScores)))) or 0
    local players, seen, secret = {}, {}, 0
    local cats = columnCategories()
    for i = 1, n do
        local ok, s = S.Call(C_PvP.GetScoreInfo, i)
        if ok and type(s) == "table" then
            local key = keyOf(s.name)
            local team = S.Num(s.faction)
            if key and not seen[key] and (team == 0 or team == 1) then
                seen[key] = true
                local dmg, heal = S.Num(s.damageDone), S.Num(s.healingDone)
                if not dmg or not heal then secret = secret + 1 end
                players[#players + 1] = {
                    key = key, team = team, dmg = dmg or 0, heal = heal or 0,
                    kb = S.Num(s.killingBlows) or 0, deaths = S.Num(s.deaths) or 0,
                    o = objectives(s.stats, cats), class = S.Str(s.classToken),
                }
            end
        end
    end
    return { players = players, secret = secret }
end

local function duration(evDuration)
    if C_PvP.GetActiveMatchDuration then
        local d = S.Num((select(2, S.Call(C_PvP.GetActiveMatchDuration))))
        if d and d > 0 then return d end
    end
    local e = S.Num(evDuration)
    if e and e > 0 then return e end
    local m = BattleScoreCharDB.match
    return m and m.start and (time() - m.start) or 0
end

function Match.Store(m, winner, dur)
    local cur = BattleScoreCharDB.match
    if cur and cur.done then ns.Log("match", "already stored this match"); return false end
    local rec = {
        t = GetServerTime and GetServerTime() or time(), map = cur and cur.map, name = cur and cur.name,
        dur = dur, winner = winner, players = m.players,
    }
    local me = ns.Util.FullName("player")
    local before = me and ns.Store.Get(me)
    before = before and before.final or R.BASE
    if not ns.Store.AddMatch(rec, "self") then return false end
    BattleScoreCharDB.match = { done = true, map = cur and cur.map, start = cur and cur.start }
    ns.Store.Recalc()
    local after = me and ns.Store.Get(me)
    if after then
        print(string.format("|cffffd100BattleScore|r match recorded (%d players). You: %s (%+d)", #m.players,
            R.Colored(after.final), math.floor(after.final - before + 0.5)))
    end
    ns:Fire("ID_MATCH", rec)
    return true
end

local finishing
ns:On("PVP_MATCH_COMPLETE", function(evWinner, evDuration)
    ns.Log("match", "PVP_MATCH_COMPLETE winner=%s duration=%s", evWinner, evDuration)
    if finishing then return end
    finishing = true
    local best
    for i, delay in ipairs(READS) do
        C_Timer.After(delay, function()
            if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
            local m = Match.Read()
            ns.Log("match", "scoreboard read %d: %d players, %d secret", i, #m.players, m.secret)
            if not best or #m.players > #best.players then best = m end
            if i == #READS then
                finishing = false
                local winner = S.Num((select(2, S.Call(GetBattlefieldWinner)))) or S.Num(evWinner)
                if winner ~= 0 and winner ~= 1 then winner = nil end
                local dur = duration(evDuration)
                ns.Log("match", "storing: winner=%s duration=%s players=%d", winner, dur, #best.players)
                if #best.players >= 2 then
                    xpcall(function() Match.Store(best, winner, dur) end, ns.OnError)
                end
            end
        end)
    end
end)

-- remember when the match started (survives /reload)
ns:On("PLAYER_ENTERING_WORLD", function()
    if inBattleground() then
        local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
        local m = BattleScoreCharDB.match
        if not m or m.map ~= mapID or time() - (m.start or 0) > 3 * 3600 then
            BattleScoreCharDB.match = { map = mapID, name = S.Str(name), start = time() }
            ns.Log("match", "entered %s (map %s)", name, mapID)
        end
    else
        BattleScoreCharDB.match = nil
    end
end)
