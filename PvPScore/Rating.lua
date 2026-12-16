-- Rating: all PvPScore math. No WoW globals, so tests and tools/*.lua can load it too.
--
-- Two ratings, both 1500 at neutral, final = (win rate + performance) / 2.
--   Win rate:    from battlegrounds won / played (Statistics + shared BGs since). 66% over 100 games = 2400.
--   Performance: recency-weighted average of the last 10 match scores.
-- Everything is recomputed from stored matches (R.Recalc). Old matches are folded into a per-player
-- summary (R.Fold) that keeps the same information the rating uses, so nothing changes when they go.
local _, ns = ...
ns = ns or {}

local R = {}
ns.Rating = R

R.BASE = 1500

R.cfg = {
    -- win rate: 1500 + span * tanh((w - 0.5) / soft), w pulled toward 50% until fullGames are known
    teamSpan = 1300, teamSoft = 0.188, teamFullGames = 100,
    -- performance: 1500 + span * tanh(avg / soft) * min(1, matches / fullMatches)
    perfSpan = 1300, perfSoft = 1.2, perfFullMatches = 10, window = 10, decay = 0.9,
    -- match score weights (each term is a log2 ratio clipped to +-2)
    wOutput = 0.60, wKB = 0.15, wDeaths = 0.15, wObj = 0.10,
    fullDuration = 600, -- matches shorter than this (seconds) count less
}

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
R.clamp = clamp
local LOG2 = math.log(2)
local function log2(x) return math.log(x) / LOG2 end
local function tanh(x) local e = math.exp(2 * x); return (e - 1) / (e + 1) end

-- ------------------------------------------------------------------ win rate
function R.TeamRating(wins, games)
    local c = R.cfg
    games = games or 0
    if games <= 0 then return R.BASE end
    local w = clamp((wins or 0) / games, 0, 1)
    local conf = math.min(1, games / c.teamFullGames)
    local we = 0.5 + (w - 0.5) * conf
    return R.BASE + c.teamSpan * tanh((we - 0.5) / c.teamSoft)
end

-- ------------------------------------------------------------------ one match
--- Scores every player of a finished match.
-- match.players = { { key, team (0/1), dmg, heal, kb, deaths, obj }, ... }
-- Output share = damage / own team damage * team size        (1.0 = a fair share of the team's damage)
--              + healing / ENEMY team damage * team size      (1.0 = healed back a fair share of what the enemy dealt)
-- so pure damage, pure healing and hybrids sit on one scale, with or without healers on either side.
-- Returns { [key] = { s, out, D, H, kb, deaths, obj } }, weight (0.2..1, from duration).
function R.MatchScores(match)
    local c = R.cfg
    local ps = match.players or {}
    local dmg, n = { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }
    local sKB, sD, sObj, all = 0, 0, 0, 0
    for _, p in ipairs(ps) do
        local t = p.team
        if t == 0 or t == 1 then
            dmg[t], n[t] = dmg[t] + (p.dmg or 0), n[t] + 1
            sKB, sD, sObj, all = sKB + (p.kb or 0), sD + (p.deaths or 0), sObj + (p.obj or 0), all + 1
        end
    end
    local res = {}
    if all < 2 then return res, 0 end
    local mKB, mD, mObj = sKB / all, sD / all, sObj / all
    for _, p in ipairs(ps) do
        local t = p.team
        if t == 0 or t == 1 then
            local D = dmg[t] > 0 and (p.dmg or 0) / dmg[t] * n[t] or 0
            local H = dmg[1 - t] > 0 and (p.heal or 0) / dmg[1 - t] * n[t] or 0
            local out = D + H
            local tOut = clamp(log2(math.max(out, 0.05)), -2, 2)
            local tKB = clamp(log2(((p.kb or 0) + 1) / (mKB + 1)), -2, 2)
            local tD = clamp(log2((mD + 1) / ((p.deaths or 0) + 1)), -2, 2)
            local s, wsum = c.wOutput * tOut + c.wKB * tKB + c.wDeaths * tD, c.wOutput + c.wKB + c.wDeaths
            local tObj
            if mObj > 0 then
                tObj = clamp(log2(((p.obj or 0) + 1) / (mObj + 1)), -2, 2)
                s, wsum = s + c.wObj * tObj, wsum + c.wObj
            end
            res[p.key] = { s = s / wsum, out = out, D = D, H = H, kb = tKB, deaths = tD, obj = tObj }
        end
    end
    return res, clamp((match.dur or 0) / c.fullDuration, 0.2, 1)
end

-- ------------------------------------------------------------------ performance
--- entries: { {s, w, t}, ... } oldest first. Uses the newest `window`, newest weighs most.
function R.PerfRating(entries)
    local c = R.cfg
    local count = #entries
    if count == 0 then return R.BASE, 0 end
    local first = math.max(1, count - c.window + 1)
    local sw, ws, age, mass = 0, 0, 0, 0
    for i = count, first, -1 do
        local e = entries[i]
        local w = (c.decay ^ age) * (e.w or 1)
        sw, ws, age, mass = sw + w, ws + w * e.s, age + 1, mass + (e.w or 1)
    end
    local used = count - first + 1
    local avg = sw > 0 and ws / sw or 0
    local conf = math.min(1, mass / c.perfFullMatches) -- short matches add less confidence
    return R.BASE + c.perfSpan * tanh(avg / c.perfSoft) * conf, used
end

function R.Final(team, perf) return (team + perf) / 2 end

-- ------------------------------------------------------------------ ids, folding, recalculation
-- Same scoreboard on every client -> same id, so a match shared by several friends counts once.
function R.MatchId(m)
    local keys, sKB, sD, sDmg, sHeal = {}, 0, 0, 0, 0
    for _, p in ipairs(m.players or {}) do
        keys[#keys + 1] = p.key
        sKB, sD = sKB + (p.kb or 0), sD + (p.deaths or 0)
        sDmg, sHeal = sDmg + (p.dmg or 0), sHeal + (p.heal or 0)
    end
    table.sort(keys)
    local h = 5381
    local s = table.concat(keys, ",")
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return string.format("%s:%s:%x:%d:%d:%d:%d", tostring(m.map or "?"), tostring(m.winner or "-"), h, sKB, sD,
        math.floor(sDmg), math.floor(sHeal))
end

local function counts(stat, t)
    return not stat or (t or 0) > (stat.t or 0)
end

--- Folds one match into the per-player summaries (the dummy entries that replace erased matches).
-- summary = { n, w, t1, last = { {s, w, t}, ... up to window } }
function R.Fold(summaries, m)
    local scores, weight = R.MatchScores(m)
    for _, p in ipairs(m.players or {}) do
        local sc = scores[p.key]
        if sc then
            local sum = summaries[p.key]
            if not sum then sum = { n = 0, w = 0, t1 = 0, last = {} }; summaries[p.key] = sum end
            if m.winner == 0 or m.winner == 1 then
                sum.n = sum.n + 1
                if p.team == m.winner then sum.w = sum.w + 1 end
            end
            sum.t1 = math.max(sum.t1, m.t or 0)
            local last = sum.last
            last[#last + 1] = { s = sc.s, w = weight, t = m.t or 0 }
            table.sort(last, function(a, b) return a.t < b.t end)
            while #last > R.cfg.window do table.remove(last, 1) end
        end
    end
end

--- Recomputes every player from scratch.
-- stats[key] = { w, g, t } (Statistics read at time t), summaries as above, matches = array of match records.
-- Returns players[key] = { team, perf, final, wins, games, pn }
function R.Recalc(stats, summaries, matches)
    local acc = {}
    local function A(k)
        local a = acc[k]
        if not a then a = { wins = 0, games = 0, entries = {} }; acc[k] = a end
        return a
    end
    for k, sum in pairs(summaries or {}) do
        local a = A(k)
        if counts(stats[k], sum.t1) then a.wins, a.games = sum.w, sum.n end
        for i, e in ipairs(sum.last or {}) do a.entries[i] = e end
    end
    local list = {}
    for _, m in ipairs(matches or {}) do list[#list + 1] = m end
    table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
    for _, m in ipairs(list) do
        local scores, weight = R.MatchScores(m)
        for _, p in ipairs(m.players or {}) do
            local sc = scores[p.key]
            if sc then
                local a = A(p.key)
                if (m.winner == 0 or m.winner == 1) and counts(stats[p.key], m.t) then
                    a.games = a.games + 1
                    if p.team == m.winner then a.wins = a.wins + 1 end
                end
                a.entries[#a.entries + 1] = { s = sc.s, w = weight, t = m.t or 0 }
            end
        end
    end
    for k in pairs(stats or {}) do A(k) end
    local out = {}
    for k, a in pairs(acc) do
        local st = stats[k]
        local wins, games = a.wins + (st and st.w or 0), a.games + (st and st.g or 0)
        local team = R.TeamRating(wins, games)
        local perf, pn = R.PerfRating(a.entries)
        out[k] = { team = team, perf = perf, final = R.Final(team, perf), wins = wins, games = games, pn = pn }
    end
    return out
end

-- ------------------------------------------------------------------ colours
-- GearScore-style ladder with 1500 as yellow. 2400 (gladiator) sits in orange.
R.COLOR_STOPS = {
    { 900, 0.55, 0.55, 0.55 },  -- grey
    { 1200, 1.00, 1.00, 1.00 }, -- white
    { 1500, 1.00, 0.82, 0.00 }, -- yellow (base)
    { 1750, 0.12, 1.00, 0.00 }, -- green
    { 2000, 0.00, 0.44, 0.87 }, -- blue
    { 2200, 0.64, 0.21, 0.93 }, -- purple
    { 2400, 1.00, 0.50, 0.00 }, -- orange (gladiator)
    { 2600, 0.90, 0.10, 0.10 }, -- red
}

function R.Color(v)
    local s = R.COLOR_STOPS
    if v <= s[1][1] then return s[1][2], s[1][3], s[1][4] end
    for i = 2, #s do
        local a, b = s[i - 1], s[i]
        if v <= b[1] then
            local f = (v - a[1]) / (b[1] - a[1])
            return a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f, a[4] + (b[4] - a[4]) * f
        end
    end
    local l = s[#s]
    return l[2], l[3], l[4]
end

function R.Hex(r, g, b)
    return string.format("ff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

--- "|cff......1234|r" in the ladder colour
function R.Colored(v)
    return string.format("|c%s%d|r", R.Hex(R.Color(v)), math.floor(v + 0.5))
end

-- Split labels: win rate light blue, performance light green (the numbers use the ladder).
R.SPLIT = { team = "ff66ccff", perf = "ff88ee88", label = "ffa0a0a0" }

return R
