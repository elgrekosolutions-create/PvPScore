-- Prints sample outputs of the rating model. Usage (repo root): tools\bin\lua5.1.exe tools\scenarios.lua
local R = dofile("PvPScore/Rating.lua")

-- team(t, n, dmgEach, healEach): n plain players
local function team(t, n, dmg, heal, prefix)
    local ps = {}
    for i = 1, n do
        ps[i] = { key = prefix .. i, team = t, dmg = dmg, heal = heal or 0, kb = 2, deaths = 3, obj = 1 }
    end
    return ps
end
local function join(...)
    local out = {}
    for _, l in ipairs({ ... }) do for _, p in ipairs(l) do out[#out + 1] = p end end
    return out
end
local function set(ps, key, fields) for _, p in ipairs(ps) do if p.key == key then for k, v in pairs(fields) do p[k] = v end end end end

local function perfAfter(s, w, n)
    local e = {}
    for i = 1, n do e[i] = { s = s, w = w, t = i } end
    return (R.PerfRating(e))
end

local function show(title, players, dur, keys)
    local m = { dur = dur, players = players }
    local sc, w = R.MatchScores(m)
    print("\n== " .. title .. string.format("  (duration %d min, weight %.2f)", dur / 60, w))
    print(string.format("  %-10s %6s %6s %6s %6s %6s %6s %6s  %6s %6s %6s", "player", "dmg%", "heal%", "D", "H", "out",
        "kb", "death", "score", "1 BG", "10 BGs"))
    local tdmg = { [0] = 0, [1] = 0 }
    for _, p in ipairs(players) do tdmg[p.team] = tdmg[p.team] + p.dmg end
    for _, k in ipairs(keys) do
        local p
        for _, q in ipairs(players) do if q.key == k then p = q end end
        local x = sc[k]
        print(string.format("  %-10s %5.0f%% %5.0f%% %6.2f %6.2f %6.2f %+6.2f %+6.2f  %+6.2f %6.0f %6.0f", k,
            tdmg[p.team] > 0 and 100 * p.dmg / tdmg[p.team] or 0, tdmg[1 - p.team] > 0 and 100 * p.heal / tdmg[1 - p.team] or 0,
            x.D, x.H, x.out, x.kb, x.deaths, x.s, perfAfter(x.s, w, 1), perfAfter(x.s, w, 10)))
    end
end

print("dmg% = share of own team's damage, heal% = healing as a share of the ENEMY team's damage")
print("D/H = those shares x team size (1.00 = fair share), out = D + H, score = weighted log2 terms")
print("1 BG / 10 BGs = performance rating after 1 or 10 such matches in a row (1500 = neutral)")

-- 1. 10v10, both teams 8 dps + 2 healers. "heal" is the top healer.
do
    local a = join(team(0, 8, 30000, 2000, "dps"), team(0, 2, 6000, 45000, "heal"))
    local b = join(team(1, 8, 30000, 2000, "e"), team(1, 2, 6000, 45000, "eh"))
    set(a, "heal1", { heal = 80000, deaths = 1 })
    show("10v10, both sides have 2 healers; heal1 is top healer", join(a, b), 900, { "heal1", "heal2", "dps1" })
end

-- 2. Enemy team has no healer
do
    local a = join(team(0, 9, 30000, 1000, "dps"), team(0, 1, 5000, 70000, "heal"))
    local b = team(1, 10, 28000, 1000, "e")
    show("10v10, enemy has NO healer; we have one", join(a, b), 900, { "heal1", "dps1", "e1" })
end

-- 3. Our team has no healer, one hybrid shaman
do
    local a = join(team(0, 9, 28000, 500, "dps"), team(0, 1, 40000, 35000, "hyb"))
    local b = join(team(1, 8, 30000, 1000, "e"), team(1, 2, 5000, 50000, "eh"))
    set(a, "hyb1", { kb = 4, deaths = 2 })
    show("10v10, hybrid: 40k damage AND 35k healing, no other healer", join(a, b), 900, { "hyb1", "dps1", "eh1" })
end

-- 4. Damage carry and a weak player
do
    local a = team(0, 10, 30000, 1000, "p")
    local b = team(1, 10, 30000, 1000, "e")
    set(a, "p1", { dmg = 70000, kb = 9, deaths = 1, obj = 3 })
    set(a, "p2", { dmg = 8000, kb = 0, deaths = 8, obj = 0 })
    show("10v10, p1 = damage carry, p2 = weak/AFK-ish, p3 = average", join(a, b), 900, { "p1", "p2", "p3" })
end

-- 5. Same healer in a 40v40
do
    local a = join(team(0, 34, 30000, 1000, "dps"), team(0, 6, 5000, 60000, "heal"))
    local b = join(team(1, 34, 30000, 1000, "e"), team(1, 6, 5000, 60000, "eh"))
    set(a, "heal1", { heal = 110000, deaths = 1 })
    show("40v40, top healer (6 healers a side)", join(a, b), 1800, { "heal1", "heal2", "dps1" })
end

-- 6. Short match
do
    local a = join(team(0, 8, 12000, 500, "dps"), team(0, 2, 2000, 18000, "heal"))
    local b = join(team(1, 8, 12000, 500, "e"), team(1, 2, 2000, 18000, "eh"))
    set(a, "heal1", { heal = 32000, deaths = 0 })
    show("10v10 that lasted 4 minutes (same top healer)", join(a, b), 240, { "heal1" })
end

print("\n== Win rate rating (wins / games)")
for _, g in ipairs({ 3, 10, 30, 100, 300 }) do
    local row = {}
    for _, w in ipairs({ 0.25, 0.40, 0.50, 0.60, 0.66, 0.75, 1.00 }) do
        row[#row + 1] = string.format("%3.0f%% %4.0f", w * 100, R.TeamRating(math.floor(w * g + 0.5), g))
    end
    print(string.format("  %3d games: %s", g, table.concat(row, " | ")))
end

print("\n== Recency: 10 bad matches (score -0.5) then good ones (+1.0)")
local e = {}
for i = 1, 10 do e[i] = { s = -0.5, w = 1, t = i } end
for k = 0, 10, 2 do
    local x = {}
    for i = 1, 10 do x[i] = e[i] end
    for i = 1, k do x[10 + i] = { s = 1.0, w = 1, t = 10 + i } end
    print(string.format("  after %2d good: performance %4.0f", k, (R.PerfRating(x))))
end

print("\n== Final = (win rate + performance) / 2")
for _, c in ipairs({ { 1500, 1500 }, { 2400, 2300 }, { 2400, 1200 }, { 1300, 2300 }, { 1700, 1900 } }) do
    print(string.format("  win rate %d + performance %d -> %d", c[1], c[2], R.Final(c[1], c[2])))
end
