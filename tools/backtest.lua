-- Backtest PvPScore's rating on PvP Stats & History's saved matches, and write the dev seed.
-- Usage (repo root): tools\bin\lua5.1.exe tools\backtest.lua "<path to PvPStatsHistory.lua>" [out\DevSeed.lua]
-- The seed is appended to Build.lua by deploy.bat (dev installs only; it never ships).
local src, out = arg[1], arg[2]
assert(src, "usage: backtest.lua <PvPStatsHistory.lua> [DevSeed.lua]")

local R = dofile("PvPScore/Rating.lua")
dofile(src)
local db = assert(PvPStatsHistoryDB, "no PvPStatsHistoryDB in " .. src)

local function key(name, surname)
    if not name then return nil end
    return (surname and surname ~= "") and (name .. "-" .. surname) or name
end

-- Collect every finished match from every character, oldest first.
local matches = {}
for _, c in pairs(db.characters or {}) do
    for _, season in pairs(c.seasons or {}) do
        for _, m in ipairs(season.matches or {}) do
            if m.players and #m.players > 0 and (m.secret or 0) == 0 then matches[#matches + 1] = m end
        end
    end
end
table.sort(matches, function(a, b) return (a.t or 0) < (b.t or 0) end)

local function convert(m)
    local players, seen = {}, {}
    for _, p in ipairs(m.players) do
        local k = key(p.name, p.surname)
        if k and not seen[k] and (p.faction == 0 or p.faction == 1) then
            seen[k] = true
            local obj = 0
            for _, v in pairs(p.stats or {}) do obj = obj + (tonumber(v) or 0) end
            players[#players + 1] = { key = k, team = p.faction, dmg = p.dmg, heal = p.heal, kb = p.kb,
                deaths = p.deaths, obj = obj, class = p.classFile }
        end
    end
    return { dur = m.dur, players = players }
end

local recs = {}
local function get(k)
    local r = recs[k]
    if not r then r = R.New(); recs[k] = r end
    return r
end

-- Seed own characters from their Statistics totals (the in-game path does the same via comparison).
for _, c in pairs(db.characters or {}) do
    local gs = c.gameStats
    local k = key(c.name, c.surname)
    if k and gs and (gs.bgPlayed or 0) > 0 then
        local r = get(k)
        r.seedW, r.seedG, r.class = gs.bgWon or 0, gs.bgPlayed, c.classFile
    end
end

-- Replay. Each match is predicted BEFORE it is applied.
local n, hits, logloss, informative = 0, 0, 0, 0
local perfPairs = {} -- (offset before match, score in match) for players seen before
print(string.format("%-3s %-22s %5s %3s %6s %6s %s", "#", "battleground", "dur", "n", "P(win)", "winner", "result"))
for i, m in ipairs(matches) do
    local mm = convert(m)
    local winner = m.winner
    for _, p in ipairs(mm.players) do
        local r = get(p.key)
        if r.perfN > 0 then perfPairs[#perfPairs + 1] = { r.perf, 0, p.key } end
        r.class = r.class or p.class
    end
    local before = #perfPairs
    local e0, perf = R.ApplyMatch(mm, winner, get)
    -- fill in this match's scores for the pairs collected above
    local j = before
    for _, p in ipairs(mm.players) do
        local r = recs[p.key]
        if r.perfN > 1 then
            -- pairs were pushed in player order; walk back to match them
            for q = j, 1, -1 do if perfPairs[q][3] == p.key then perfPairs[q][2] = perf[p.key] or 0 break end end
        end
    end
    if winner == 0 or winner == 1 then
        n = n + 1
        local pw = winner == 0 and e0 or 1 - e0
        logloss = logloss - math.log(math.max(pw, 1e-6))
        if pw > 0.5 then hits = hits + 1 end
        if math.abs(e0 - 0.5) > 0.02 then informative = informative + 1 end
    end
    print(string.format("%-3d %-22s %5d %3d %6.2f %6s %s", i, (m.name or "?"):sub(1, 22), m.dur or 0, #mm.players,
        e0, tostring(winner), m.result or ""))
end

-- Correlation between a player's offset before a match and their score in it (does performance repeat?)
local function corr(pairs_)
    local k = #pairs_
    if k < 3 then return nil end
    local sx, sy, sxx, syy, sxy = 0, 0, 0, 0, 0
    for _, p in ipairs(pairs_) do
        local x, y = p[1], p[2]
        sx, sy, sxx, syy, sxy = sx + x, sy + y, sxx + x * x, syy + y * y, sxy + x * y
    end
    local cov = sxy / k - (sx / k) * (sy / k)
    local vx, vy = sxx / k - (sx / k) ^ 2, syy / k - (sy / k) ^ 2
    if vx <= 0 or vy <= 0 then return nil end
    return cov / math.sqrt(vx * vy)
end

local players, repeatP = 0, 0
for _, r in pairs(recs) do players = players + 1; if r.n > 1 then repeatP = repeatP + 1 end end
print("")
print(string.format("matches %d | players %d (seen in 2+ matches: %d)", #matches, players, repeatP))
if n > 0 then
    print(string.format("winner prediction: %d/%d right (%.0f%%), log loss %.3f (coin flip = 0.693), %d with an opinion",
        hits, n, 100 * hits / n, logloss / n, informative))
end
local rc = corr(perfPairs)
print(string.format("performance repeat: %d pairs, correlation %s", #perfPairs, rc and string.format("%.2f", rc) or "n/a"))

-- Top and bottom by final score
local list = {}
for k, r in pairs(recs) do list[#list + 1] = { k = k, r = r, f = R.Final(r) } end
table.sort(list, function(a, b) return a.f > b.f end)
print("\ntop 10 / bottom 5:")
local function row(e)
    print(string.format("  %-28s %5.0f  team %5.0f  perf %+4.0f  bgs %d/%d  stats %d/%d", e.k, e.f, R.Team(e.r), e.r.perf,
        e.r.w, e.r.n, e.r.seedW, e.r.seedG))
end
for i = 1, math.min(10, #list) do row(list[i]) end
for i = math.max(11, #list - 4), #list do row(list[i]) end

if out then
    local f = assert(io.open(out, "w"))
    f:write("-- Dev seed from PvP Stats & History (tools/backtest.lua). Dev installs only.\n")
    f:write(string.format("ns.devSeed = { id = %d, players = {\n", os.time()))
    local keys = {}
    for k in pairs(recs) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local r = recs[k]
        f:write(string.format("  [%q] = { seedW = %d, seedG = %d, delta = %.2f, perf = %.2f, perfN = %d, n = %d, w = %d, class = %q },\n",
            k, r.seedW, r.seedG, r.delta, r.perf, r.perfN, r.n, r.w, r.class or ""))
    end
    f:write("} }\n")
    f:close()
    print("\nwrote " .. out .. " (" .. #keys .. " players)")
end
