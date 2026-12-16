-- Match: reads the battleground scoreboard when a match ends and feeds it to the rating.
-- Scoreboard numbers are readable once the match is complete (PvP Stats & History saw no secrets there);
-- anything secret is skipped through ns.Secret anyway.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local Match = {}
ns.Match = Match

local READS = { 1, 3, 6 } -- seconds after the end; the last read applies the best one
local KEEP = 60           -- remembered match ids (no double counting after /reload)

local function inBattleground()
    local _, t = IsInInstance()
    return t == "pvp"
end

local function sumStats(stats)
    local total = 0
    if type(stats) ~= "table" then return 0 end
    for _, st in ipairs(stats) do total = total + (S.Num(st.pvpStatValue) or 0) end
    return total
end

-- name from the scoreboard -> "Name-Surname"
local function keyOf(name)
    name = S.Str(name)
    if not name then return nil end
    if not name:find("-", 1, true) then
        local me = S.Str(UnitName("player"))
        if name == me then return ns.Util.FullName("player") end
    end
    return name
end

--- Reads the scoreboard into { dur, players = { {key, team, dmg, heal, kb, deaths, obj, class} } }.
function Match.Read()
    local n = S.Num((select(2, S.Call(GetNumBattlefieldScores)))) or 0
    local players, seen, secret = {}, {}, 0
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
                    obj = sumStats(s.stats), class = S.Str(s.classToken),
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
    if S.Num(evDuration) and evDuration > 0 then return evDuration end
    local m = PvPScoreCharDB.match
    return m and m.start and (time() - m.start) or 0
end

function Match.Apply(m, winner)
    local db = PvPScoreDB
    local cur = PvPScoreCharDB.match
    if cur and cur.done then return false end
    local id = string.format("%s:%d", tostring(cur and cur.map or "?"), cur and cur.start or time())
    for _, v in ipairs(db.matches) do if v == id then return false end end
    table.insert(db.matches, id)
    while #db.matches > KEEP do table.remove(db.matches, 1) end

    local function get(k)
        return ns.Store.Get(k, true)
    end
    local me = ns.Util.FullName("player")
    local before = me and db.players[me] and R.Final(db.players[me])
    R.ApplyMatch(m, winner, get)
    for _, p in ipairs(m.players) do
        local r = db.players[p.key]
        r.class = r.class or p.class
        r.t = time()
    end
    PvPScoreCharDB.match = { done = true, map = cur and cur.map, start = cur and cur.start }
    if me and db.players[me] then
        local after = R.Final(db.players[me])
        print(string.format("|cffffd100PvPScore|r match rated (%d players). You: |c%s%d|r (%+d)", #m.players,
            R.Hex(R.Color(after)), after + 0.5, after - (before or R.BASE) + 0.5))
    end
    ns:Fire("ID_MATCH", m)
    return true
end

local finishing
ns:On("PVP_MATCH_COMPLETE", function(evWinner, evDuration)
    if finishing then return end
    finishing = true
    local best
    for i, delay in ipairs(READS) do
        C_Timer.After(delay, function()
            if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
            local m = Match.Read()
            if not best or #m.players > #best.players then best = m end
            if i == #READS then
                finishing = false
                local winner = S.Num((select(2, S.Call(GetBattlefieldWinner)))) or S.Num(evWinner)
                if winner ~= 0 and winner ~= 1 then winner = nil end
                best.dur = duration(evDuration)
                if #best.players >= 2 then xpcall(function() Match.Apply(best, winner) end, ns.OnError) end
            end
        end)
    end
end)

-- remember when the match started (survives /reload)
ns:On("PLAYER_ENTERING_WORLD", function()
    if inBattleground() then
        local _, _, _, _, _, _, _, mapID = GetInstanceInfo()
        local m = PvPScoreCharDB.match
        if not m or m.map ~= mapID or time() - (m.start or 0) > 3 * 3600 then
            PvPScoreCharDB.match = { map = mapID, start = time() }
        end
    else
        PvPScoreCharDB.match = nil
    end
end)
