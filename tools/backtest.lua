-- Backtest BattleScore on PvP Stats & History's saved matches, and write the dev seed.
-- Usage (repo root): tools\bin\lua5.1.exe tools\backtest.lua "<path to PvPStatsHistory.lua>" [data\BattleScore\DevSeed.lua]
-- The seed (match records + own Statistics) is appended to Build.lua by deploy.bat: dev installs only.
local src, out = arg[1], arg[2]
assert(src, "usage: backtest.lua <PvPStatsHistory.lua> [DevSeed.lua]")

local R = dofile("BattleScore/Rating.lua")
dofile(src)
local db = assert(PvPStatsHistoryDB, "no PvPStatsHistoryDB in " .. src)

local function key(name, surname)
    if not name then return nil end
    return (surname and surname ~= "") and (name .. "-" .. surname) or name
end

-- PSH match -> BattleScore match record
local matches = {}
for _, c in pairs(db.characters or {}) do
    for _, season in pairs(c.seasons or {}) do
        for _, m in ipairs(season.matches or {}) do
            if m.players and #m.players > 1 and (m.secret or 0) == 0 then
                local players, seen, cats = {}, {}, {}
                for _, col in ipairs(m.columns or {}) do cats[col.id] = R.ObjCategory(col.name) end
                for _, p in ipairs(m.players) do
                    local k = key(p.name, p.surname)
                    if k and not seen[k] and (p.faction == 0 or p.faction == 1) then
                        seen[k] = true
                        local o = {}
                        for id, v in pairs(p.stats or {}) do
                            v = tonumber(v) or 0
                            if v > 0 then local c = cats[id] or "other"; o[c] = (o[c] or 0) + v end
                        end
                        players[#players + 1] = { key = k, team = p.faction, dmg = p.dmg or 0, heal = p.heal or 0,
                            kb = p.kb or 0, deaths = p.deaths or 0, o = o, class = p.classFile }
                    end
                end
                local rec = { t = m.t, map = m.map, name = m.name, dur = m.dur, winner = m.winner, players = players, src = "psh" }
                rec.id = R.MatchId(rec)
                matches[#matches + 1] = rec
            end
        end
    end
end
table.sort(matches, function(a, b) return a.t < b.t end)

-- Own characters' Statistics, stamped at the time PSH read them (matches after that count on top)
local stats = {}
for _, c in pairs(db.characters or {}) do
    local gs, k = c.gameStats, key(c.name, c.surname)
    if k and gs and (gs.bgPlayed or 0) > 0 then
        local bg = {}
        for bk, b in pairs(gs.bg or {}) do if (b.played or 0) > 0 then bg[bk] = { w = b.won or 0, g = b.played } end end
        stats[k] = { w = gs.bgWon or 0, g = gs.bgPlayed, t = gs.t or 0, bg = bg }
    end
end

-- Replay: predict each match from ratings built on the matches before it.
local n, hits, logloss, opinion = 0, 0, 0, 0
print(string.format("%-3s %-20s %5s %3s %6s %6s", "#", "battleground", "dur", "n", "P(t0)", "winner"))
for i, m in ipairs(matches) do
    local prior = {}
    for j = 1, i - 1 do prior[j] = matches[j] end
    local ps = R.Recalc({}, {}, prior) -- no Statistics: those would leak the future
    local sum, cnt = { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }
    for _, p in ipairs(m.players) do
        local r = ps[p.key]
        sum[p.team], cnt[p.team] = sum[p.team] + (r and r.final or R.BASE), cnt[p.team] + 1
    end
    local a0, a1 = sum[0] / math.max(1, cnt[0]), sum[1] / math.max(1, cnt[1])
    local e0 = 1 / (1 + 10 ^ ((a1 - a0) / 400))
    if m.winner == 0 or m.winner == 1 then
        n = n + 1
        local pw = m.winner == 0 and e0 or 1 - e0
        logloss = logloss - math.log(math.max(pw, 1e-6))
        if pw > 0.5 then hits = hits + 1 end
        if math.abs(e0 - 0.5) > 0.02 then opinion = opinion + 1 end
    end
    print(string.format("%-3d %-20s %5d %3d %6.2f %6s", i, (m.name or "?"):sub(1, 20), m.dur or 0, #m.players, e0, tostring(m.winner)))
end
print(string.format("\nwinner prediction (no Statistics, past matches only): %d/%d right, log loss %.3f (coin 0.693), %d with an opinion",
    hits, n, logloss / math.max(1, n), opinion))

local final = R.Recalc(stats, {}, matches)
local list = {}
for k, r in pairs(final) do list[#list + 1] = { k = k, r = r } end
table.sort(list, function(a, b) return a.r.final > b.r.final end)
local function row(e)
    print(string.format("  %-26s %5.0f  win rate %5.0f (%d/%d)  perf %5.0f (%d rated, tier %s)", e.k, e.r.final, e.r.team,
        e.r.wins, e.r.games, e.r.perf, e.r.pn, e.r.tier or "-"))
end
print(string.format("\n%d players. Top 12 / bottom 5:", #list))
for i = 1, math.min(12, #list) do row(list[i]) end
for i = math.max(13, #list - 4), #list do row(list[i]) end

-- Per-match breakdown for the user's characters
for k in pairs(stats) do
    print("\n" .. k .. " per match:")
    for _, m in ipairs(matches) do
        local sc, w = R.MatchScores(m)
        local x = sc[k]
        if x then
            print(string.format("  %-18s %s  D %.2f  KB %.2f  H %.2f  out %.2f  deaths %+.2f  obj %s  score %+.2f  w %.2f",
                (m.name or "?"):sub(1, 18), m.winner == nil and "?" or "", x.D, x.K, x.H, x.out, x.deaths,
                x.obj and string.format("%+.2f", x.obj) or "  -  ", x.s, w) .. (x.def and "  DEFENDER" or ""))
        end
    end
end

if out then
    local f = assert(io.open(out, "w"))
    f:write("-- Dev seed from PvP Stats & History (tools/backtest.lua). Dev installs only.\n")
    f:write(string.format("ns.devSeed = { id = %d, stats = {\n", os.time()))
    for k, s in pairs(stats) do
        local bg = {}
        for bk, b in pairs(s.bg or {}) do bg[#bg + 1] = string.format("%s = { w = %d, g = %d }", bk, b.w, b.g) end
        f:write(string.format("  [%q] = { w = %d, g = %d, t = %d, bg = { %s } },\n", k, s.w, s.g, s.t, table.concat(bg, ", ")))
    end
    f:write("}, matches = {\n")
    for _, m in ipairs(matches) do
        f:write(string.format("  { t = %d, map = %s, name = %q, dur = %d, winner = %s, src = \"psh\", players = {\n", m.t,
            tostring(m.map), m.name or "", m.dur or 0, tostring(m.winner)))
        for _, p in ipairs(m.players) do
            local o = {}
            for c, v in pairs(p.o) do o[#o + 1] = string.format("%s = %d", c, v) end
            table.sort(o)
            f:write(string.format("    { key = %q, team = %d, dmg = %d, heal = %d, kb = %d, deaths = %d, o = { %s }, class = %q },\n",
                p.key, p.team, p.dmg, p.heal, p.kb, p.deaths, table.concat(o, ", "), p.class or ""))
        end
        f:write("  } },\n")
    end
    f:write("} }\n")
    f:close()
    print("\nwrote " .. out .. " (" .. #matches .. " matches)")
end
