-- Rating: all BattleScore math. No WoW globals, so tests and tools/*.lua can load it too.
--
-- Two ratings, both 1500 at neutral, final = (win rate + performance) / 2.
--   Win rate:    from battlegrounds won / played (Statistics + shared BGs since). 66% over 100 games = 2400.
--   Performance: recency-weighted average of the last 10 match scores.
-- Everything is recomputed from stored matches (R.Recalc). Old matches are folded into a per-player
-- summary (R.Fold) that keeps the same information the rating uses, so nothing changes when they go.
-- Design: design/02-rating-model.md
local _, ns = ...
ns = ns or {}

local R = {}
ns.Rating = R

R.BASE = 1500

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
R.clamp = clamp
local LOG2 = math.log(2)
local function log2(x) return math.log(x) / LOG2 end
local function tanh(x) local e = math.exp(2 * x); return (e - 1) / (e + 1) end

R.cfg = {
    -- win rate: 1500 + span * tanh((w - 0.5) / soft), w pulled toward 50% until fullGames are known
    -- flat near 50% (power > 1), steep further out; 50% = 1500 and 66% over 100 games = 2400
    teamSpan = 1300, teamSoft = 0.1756, teamPower = 1.715, teamFullGames = 100,
    -- win rate -> skill: players really differ by about this much (as a WSG win rate gap from 50%); the statistical
    -- pull toward 50% follows from it and the games played. WSG 66% over 100 games stays 2400.
    teamTau = 0.10,
    -- performance: 1500 + span * tanh(avg / soft) * min(1, matches / fullMatches)
    perfSpan = 1300, perfSoft = 1.2, perfFullMatches = 10, window = 10, decay = 0.9,
    -- match score weights (each term is a log2 ratio clipped to +-2)
    wOutput = 0.82, wDeaths = 0.08, wObj = 0.10, -- deaths matter little: being AFK or never taking risks mustn't pay
    deathBonusCap = 0.5, -- dying less than average gives at most this (before weighting); dying a lot still costs up to -2
    dmgPart = 0.55, kbPart = 0.45, -- damage side of the output: damage share and killing-blow share
    healFloor = 0.5,   -- healing pool is at least half our own team's damage (enemy left = no division blow-up)
    minTeam = 3,       -- a side with fewer players than this: the match is not rated
    scoreCap = 1.5,    -- one match score is clamped to +-1.5
    priorPull = 0.4,   -- no performance data: start 40% of the way from 1500 toward the win rate rating...
    priorPullMax = 0.8, -- ...rising to 80% when the win rate rests on 100+ games
    defenderBonus = 0.05, -- small bonus added to the match score of a defender
    -- duration: the first minute is gates/running and doesn't count; a quick decisive match still counts
    skipSeconds = 60, fullDuration = 540, minWeight = 0.5,
    -- win rate vs performance disagreement worth flagging
    tagGap = 400,
}

-- Objective categories, worth per battleground (instance map id). Columns are classified by name,
-- so new or unseen columns (Alterac Valley) fall into a category without an id table.
R.OBJ_DEFAULT = { assault = 1.0, defend = 1.3, cap = 1.0, ret = 0.7, other = 0.5 }
R.OBJ_WEIGHTS = {
    [529] = { assault = 1.0, defend = 1.5, cap = 1.0, ret = 0.7, other = 0.5 },  -- Arathi Basin: a defence beats an assault
    [489] = { assault = 1.0, defend = 1.0, cap = 2.0, ret = 0.8, other = 0.5 },  -- Warsong Gulch: a capture beats a return
    [2997] = { assault = 1.0, defend = 1.5, cap = 0.3, ret = 0.7, other = 0.5 }, -- Darkspear Islands: bases like AB, flags little
    [30] = { assault = 0.4, defend = 1.5, cap = 0.4, ret = 0.7, other = 0.3 },   -- Alterac Valley: zerg caps cheap, defences dear
}

--- Column name -> category
function R.ObjCategory(name)
    name = (name or ""):lower()
    if name:find("defend") then return "defend" end
    if name:find("assault") then return "assault" end
    if name:find("return") then return "ret" end
    if name:find("captur") then return "cap" end
    return "other"
end

--- Weighted objective value of a player's line; p.o = { [category] = count }, older records only have p.obj.
function R.ObjValue(p, map)
    if type(p.o) ~= "table" then return p.obj or 0 end
    local w = R.OBJ_WEIGHTS[map] or R.OBJ_DEFAULT
    local v = 0
    for cat, n in pairs(p.o) do v = v + (w[cat] or w.other) * n end
    return v
end

--- Defender: their objectives are mostly defending (bases defended, flags returned in WSG).
-- Positions of other players can't be read, so the scoreboard is the evidence.
function R.IsDefender(p, map)
    local o = p.o
    if type(o) ~= "table" then return false end
    local def = (o.defend or 0) + (map == 489 and (o.ret or 0) or 0)
    local att = (o.assault or 0) + (o.cap or 0)
    return def >= 1 and def >= att
end

function R.MatchWeight(dur)
    local c = R.cfg
    local played = math.max(0, (dur or 0) - c.skipSeconds)
    return clamp(c.minWeight + (1 - c.minWeight) * played / c.fullDuration, c.minWeight, 1)
end


-- Battlegrounds: one player is 1/team size of the team, so they move the win rate by skill / size. A win rate gap
-- from 50% therefore means more in a big BG (60% in AV is very good), but each game is the same coin-flip noise, so
-- a big BG gives less evidence per game. The win rate % shown stays the plain wins / games.
R.BG_KEYS = { [489] = "wsg", [529] = "ab", [30] = "av", [2997] = "di" }
R.BG_SIZE = { wsg = 10, ab = 15, di = 15, av = 40, other = 10 }

function R.BGKey(map) return R.BG_KEYS[map] or "other" end
--- team size relative to WSG (WSG 1, AB / Darkspear 1.5, AV 4)
function R.BGScale(key) return (R.BG_SIZE[key] or 10) / 10 end

--- Statistics -> plain wins/games and per-BG tallies { key = { w, g } }.
-- st = { w, g, t, bg = { wsg = {w, g}, ... } }; games not covered by bg (other BGs) count as "other" (WSG size).
function R.StatsTotals(st)
    if not st then return 0, 0, {} end
    local w, g = st.w or 0, st.g or 0
    local tally, cw, cg = {}, 0, 0
    for key, b in pairs(st.bg or {}) do
        tally[key] = { w = b.w or 0, g = b.g or 0 }
        cw, cg = cw + (b.w or 0), cg + (b.g or 0)
    end
    local restW, restG = math.max(0, w - cw), math.max(0, g - cg)
    if restG > 0 then tally.other = { w = math.min(restW, restG), g = restG } end
    return w, g, tally
end

--- adds wins/games of one BG to a tally
function R.Tally(tally, key, w, g)
    local t = tally[key]
    if not t then t = { w = 0, g = 0 }; tally[key] = t end
    t.w, t.g = t.w + (w or 0), t.g + (g or 0)
    return tally
end

--- Personal performance tier, E (lowest) .. S.
R.TIERS = { { 2300, "S" }, { 2000, "A" }, { 1750, "B" }, { 1500, "C" }, { 1250, "D" } }
function R.Tier(perf)
    for _, t in ipairs(R.TIERS) do if perf >= t[1] then return t[2] end end
    return "E"
end
-- ------------------------------------------------------------------ win rate
--- Win rate rating from per-BG tallies { key = { w, g } }.
-- skill per BG  = (win% - 50%) * size/10            (in WSG terms: 60% in AV = 0.40, 60% in WSG = 0.10)
-- evidence      = games / (size/10)^2               (16 AVs tell as much as 1 WSG)
-- skill         = evidence-weighted average, pulled toward 0 by tau^2 / (tau^2 + 0.25 / evidence),
--                 rescaled so WSG 100 games is not pulled (66% over 100 WSG = 2400)
function R.TeamRatingBG(tally)
    local c = R.cfg
    local num, n = 0, 0
    for key, b in pairs(tally or {}) do
        local g = b.g or 0
        if g > 0 then
            local sc = R.BGScale(key)
            num = num + ((b.w or 0) - g / 2) / sc
            n = n + g / (sc * sc)
        end
    end
    if n <= 0 then return R.BASE end
    local t2 = c.teamTau * c.teamTau
    local x = (num / n) * (t2 / (t2 + 0.25 / n)) / (t2 / (t2 + 0.25 / c.teamFullGames))
    local sign = x < 0 and -1 or 1
    return R.BASE + sign * c.teamSpan * tanh((math.abs(x) / c.teamSoft) ^ c.teamPower)
end

--- Win rate rating for wins / games of WSG-sized battlegrounds.
function R.TeamRating(wins, games)
    return R.TeamRatingBG({ wsg = { w = wins or 0, g = games or 0 } })
end

-- ------------------------------------------------------------------ one match
--- Scores every player of a finished match.
-- match = { map, dur, players = { { key, team (0/1), dmg, heal, kb, deaths, o = {category = count} }, ... } }
-- Output share = damage / own team damage * team size        (1.0 = a fair share of the team's damage)
--              + healing / ENEMY team damage * team size      (1.0 = healed back a fair share of what the enemy dealt)
-- so pure damage, pure healing and hybrids sit on one scale, with or without healers on either side.
-- Returns { [key] = { s, out, D, H, kb, deaths, obj, def } }, weight (minWeight..1, from duration).
function R.MatchScores(match)
    local c = R.cfg
    local ps = match.players or {}
    local dmg, kbs, n = { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }
    local sD, sObj, all = 0, 0, 0
    local objv = {}
    for i, p in ipairs(ps) do
        local t = p.team
        if t == 0 or t == 1 then
            objv[i] = R.ObjValue(p, match.map)
            dmg[t], kbs[t], n[t] = dmg[t] + (p.dmg or 0), kbs[t] + (p.kb or 0), n[t] + 1
            sD, sObj, all = sD + (p.deaths or 0), sObj + objv[i], all + 1
        end
    end
    local res = {}
    if all < 2 or n[0] == 0 or n[1] == 0 then return res, 0 end
    -- a team that left (or never filled up) makes the board meaningless: weigh by balance, ignore below minTeam
    local small, large = math.min(n[0], n[1]), math.max(n[0], n[1])
    local balance = small < c.minTeam and 0 or small / large
    local mD, mObj = sD / all, sObj / all
    for i, p in ipairs(ps) do
        local t = p.team
        if t == 0 or t == 1 then
            local nt = n[t]
            -- damage side: killing blows count more than raw damage (damage can be padded)
            local D = dmg[t] > 0 and (p.dmg or 0) / dmg[t] * nt or 0
            local K = ((p.kb or 0) + 1) / (kbs[t] + nt) * nt              -- smoothed share of the team's killing blows
            local DK = kbs[t] > 0 and (c.dmgPart * D + c.kbPart * K) or D
            -- healing side: share of the enemy's damage healed back; the floor keeps it sane if the enemy left
            local pool = math.max(dmg[1 - t], c.healFloor * dmg[t])
            local H = pool > 0 and (p.heal or 0) / pool * nt or 0
            local out = DK + H
            local tOut = clamp(log2(math.max(out, 0.05)), -2, 2)
            local tD = clamp(log2((mD + 1) / ((p.deaths or 0) + 1)), -2, c.deathBonusCap)
            local s, wsum = c.wOutput * tOut + c.wDeaths * tD, c.wOutput + c.wDeaths
            local tObj
            if mObj > 0 then
                tObj = clamp(log2((objv[i] + 1) / (mObj + 1)), -2, 2)
                s, wsum = s + c.wObj * tObj, wsum + c.wObj
            end
            s = s / wsum
            local def = R.IsDefender(p, match.map)
            if def then s = s + c.defenderBonus end
            res[p.key] = { s = clamp(s, -c.scoreCap, c.scoreCap), out = out, D = D, K = K, H = H, deaths = tD,
                obj = tObj, def = def }
        end
    end
    return res, R.MatchWeight(match.dur) * balance, balance
end

-- ------------------------------------------------------------------ performance
--- entries: { {s, w, t, def}, ... } oldest first. Uses the newest `window`, newest weighs most.
-- Returns rating, matches used, defender matches among them.
--- prior: the virtual entry (see R.PerfPrior), default 1500. It fades out over the first 10 match weights.
function R.PerfRating(entries, prior)
    local c = R.cfg
    prior = prior or R.BASE
    local count = #entries
    if count == 0 then return prior, 0, 0 end
    local first = math.max(1, count - c.window + 1)
    local sw, ws, age, mass, defs = 0, 0, 0, 0, 0
    for i = count, first, -1 do
        local e = entries[i]
        local w = (c.decay ^ age) * (e.w or 1)
        sw, ws, age, mass = sw + w, ws + w * e.s, age + 1, mass + (e.w or 1)
        if e.def then defs = defs + 1 end
    end
    local used = count - first + 1
    local avg = sw > 0 and ws / sw or 0
    local conf = math.min(1, mass / c.perfFullMatches) -- short matches add less confidence
    -- the virtual entry fades linearly over the first perfFullMatches: few matches move little, and always
    -- toward what they show (a good match can't drop a player whose estimate was lower)
    local real = R.BASE + c.perfSpan * tanh(avg / c.perfSoft)
    return prior + (real - prior) * conf, used, defs
end

--- Virtual performance entry for players without (enough) match data: a little toward their win rate rating.
function R.PerfPrior(team, games)
    local c = R.cfg
    local pull = c.priorPull + (c.priorPullMax - c.priorPull) * math.min(1, (games or 0) / c.teamFullGames)
    return R.BASE + pull * (team - R.BASE)
end

function R.Final(team, perf) return (team + perf) / 2 end

--- Flags a big disagreement between win rate and performance.
-- "underdog": plays well, loses a lot (bad luck or bad teams). "carried": wins a lot, plays below average.
function R.Tag(team, perf)
    local gap = R.cfg.tagGap
    if perf - team >= gap and team < R.BASE then return "underdog" end
    if team - perf >= gap and perf < R.BASE then return "carried" end
    return nil
end

-- ------------------------------------------------------------------ ids and checks
local function hashKeys(m)
    local keys = {}
    for _, p in ipairs(m.players or {}) do keys[#keys + 1] = p.key end
    table.sort(keys)
    local h = 5381
    local s = table.concat(keys, ",")
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return h
end

--- Same scoreboard on every client -> same id, so a match shared by several friends counts once.
function R.MatchId(m)
    local sKB, sD, sDmg, sHeal = 0, 0, 0, 0
    for _, p in ipairs(m.players or {}) do
        sKB, sD = sKB + (p.kb or 0), sD + (p.deaths or 0)
        sDmg, sHeal = sDmg + (p.dmg or 0), sHeal + (p.heal or 0)
    end
    return string.format("%s:%s:%x:%d:%d:%d:%d", tostring(m.map or "?"), tostring(m.winner or "-"), hashKeys(m), sKB, sD,
        math.floor(sDmg), math.floor(sHeal))
end

--- Same battleground (same map and players) regardless of the numbers: two versions of it are a conflict.
function R.GroupKey(m)
    return string.format("%s:%x", tostring(m.map or "?"), hashKeys(m))
end


--- The match's own scale, so checks work in every level bracket and gear level (the scoreboard has no levels):
-- typical = the MEDIAN player's damage + healing (one inflated line can't move it),
-- perKill = median damage × players / killing blows.
function R.Scale(m)
    local outs, dmgs, kb = {}, {}, 0
    for _, p in ipairs(m.players or {}) do
        outs[#outs + 1] = (p.dmg or 0) + (p.heal or 0)
        dmgs[#dmgs + 1] = p.dmg or 0
        kb = kb + (p.kb or 0)
    end
    local n = #outs
    if n == 0 then return 1, 1 end
    table.sort(outs); table.sort(dmgs)
    local mid = math.floor((n + 1) / 2)
    return math.max(1, outs[mid]), math.max(1, dmgs[mid] * n / math.max(1, kb))
end
--- Plausibility of a scoreboard. Returns true, or false and a reason.
-- Hard limits (always): duration, team size, per-player values. Shared matches failing these are refused.
-- Consistency (only with strict = true): killing blows vs enemy deaths, healing vs enemy damage. These only hold
-- when the board shows everyone who played; in a long match (a 2-hour AV) players rotate and leavers take their
-- deaths and damage off the board. So they are used ONLY to pick which version goes in a conflict, never to refuse.
function R.Plausible(m, strict)
    local dur = m.dur or 0
    if dur < 60 or dur > 4 * 3600 then return false, "duration" end
    local n, dmg, heal, kb, deaths = { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 },
        { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }
    for _, p in ipairs(m.players or {}) do
        local t = p.team
        n[t], dmg[t], heal[t] = n[t] + 1, dmg[t] + (p.dmg or 0), heal[t] + (p.heal or 0)
        kb[t], deaths[t] = kb[t] + (p.kb or 0), deaths[t] + (p.deaths or 0)
        if (p.kb or 0) > 500 or (p.deaths or 0) > 500 then return false, "kills" end
        if type(p.o) == "table" then
            for _, v in pairs(p.o) do if type(v) ~= "number" or v < 0 or v > 200 then return false, "objectives" end end
        end
    end
    if n[0] < 1 or n[1] < 1 or n[0] > 40 or n[1] > 40 then return false, "team size" end
    if not strict then return true end
    local avgOut = R.Scale(m)
    for t = 0, 1 do
        -- leavers take their deaths off the board (their killers keep the KBs): real boards show up to ~20%
        if kb[t] > 1.3 * deaths[1 - t] + 10 then return false, "killing blows exceed enemy deaths" end
        -- allowance scales with the match (level bracket, gear): self-healing, falls, PvE damage
        if heal[t] > 2 * dmg[1 - t] + avgOut * n[t] then return false, "healing far above enemy damage" end
    end
    return true
end

-- ------------------------------------------------------------------ folding, recalculation
local function counts(stat, t)
    return not stat or (t or 0) > (stat.t or 0)
end

--- Folds one match into the per-player summaries (the dummy entries that replace erased matches).
-- summary = { n, w, t1, last = { {s, w, t, def}, ... up to window } }
function R.Fold(summaries, m)
    local scores, weight = R.MatchScores(m)
    for _, p in ipairs(m.players or {}) do
        local sc = scores[p.key]
        if sc and weight > 0 then
            local sum = summaries[p.key]
            if not sum then sum = { n = 0, w = 0, t1 = 0, last = {} }; summaries[p.key] = sum end
            if weight > 0 and (m.winner == 0 or m.winner == 1) then
                local won = p.team == m.winner
                sum.n = sum.n + 1
                if won then sum.w = sum.w + 1 end
                sum.bg = R.Tally(sum.bg or {}, R.BGKey(m.map), won and 1 or 0, 1)
            end
            sum.t1 = math.max(sum.t1, m.t or 0)
            local last = sum.last
            last[#last + 1] = { s = sc.s, w = weight, t = m.t or 0, def = sc.def or nil }
            table.sort(last, function(a, b) return a.t < b.t end)
            while #last > R.cfg.window do table.remove(last, 1) end
        end
    end
end

--- Recomputes every player from scratch. Disputed matches (m.disputed) are skipped.
-- stats[key] = { w, g, t } (Statistics read at time t), summaries as above, matches = array of match records.
-- enemy = the other faction's scoreboard team (0 Horde, 1 Alliance), or nil. Its players' Statistics can never be
-- read, so their win rate rests on a game or two: their score is their match performance alone (perfOnly).
-- Returns players[key] = { team, perf, final, wins, games, pn, defs, verified, tag, perfOnly }
function R.Recalc(stats, summaries, matches, enemy)
    stats = stats or {}
    local acc = {}
    local function A(k)
        local a = acc[k]
        if not a then a = { wins = 0, games = 0, bg = {}, entries = {}, last = 0 }; acc[k] = a end
        return a
    end
    for k, sum in pairs(summaries or {}) do
        local a = A(k)
        if counts(stats[k], sum.t1) then
            a.wins, a.games = sum.w, sum.n
            if sum.bg then
                for key, b in pairs(sum.bg) do R.Tally(a.bg, key, b.w, b.g) end
            else -- summaries folded before per-BG tallies: count as WSG-sized
                R.Tally(a.bg, "other", sum.w, sum.n)
            end
        end
        for i, e in ipairs(sum.last or {}) do a.entries[i] = e end
    end
    local list = {}
    for _, m in ipairs(matches or {}) do if not m.disputed then list[#list + 1] = m end end
    table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
    for _, m in ipairs(list) do
        local scores, weight = R.MatchScores(m)
        for _, p in ipairs(m.players or {}) do
            local sc = scores[p.key]
            if sc and weight > 0 then
                local a = A(p.key)
                a.class, a.last = p.class or a.class, math.max(a.last, m.t or 0)
                if (m.t or 0) >= (a.sideT or 0) then a.side, a.sideT = p.team, m.t or 0 end
                if weight > 0 and (m.winner == 0 or m.winner == 1) and counts(stats[p.key], m.t) then
                    local won = p.team == m.winner
                    a.games = a.games + 1
                    if won then a.wins = a.wins + 1 end
                    R.Tally(a.bg, R.BGKey(m.map), won and 1 or 0, 1)
                end
                a.entries[#a.entries + 1] = { s = sc.s, w = weight, t = m.t or 0, def = sc.def or nil }
            end
        end
    end
    for k in pairs(stats) do A(k) end
    local out = {}
    for k, a in pairs(acc) do
        local st = stats[k]
        local sw, sg, stally = R.StatsTotals(st)
        local wins, games = a.wins + sw, a.games + sg
        for key, b in pairs(stally) do R.Tally(a.bg, key, b.w, b.g) end
        local team = R.TeamRatingBG(a.bg)
        local perf, pn, defs = R.PerfRating(a.entries, R.PerfPrior(team, games))
        local perfOnly = enemy ~= nil and a.side == enemy and not st and pn > 0
        out[k] = { team = team, perf = perf, final = perfOnly and perf or R.Final(team, perf), wins = wins, games = games, pn = pn,
            perfOnly = perfOnly or nil,
            pct = games > 0 and wins / games or nil, class = a.class or (st and st.class),
            last = a.last > 0 and a.last or (st and st.t) or nil,
            tier = R.Tier(perf), est = pn == 0 or nil,
            defs = defs, verified = st ~= nil or nil, sharedBy = st and st.src or nil, tag = pn >= 3 and R.Tag(team, perf) or nil }
    end
    return out
end

-- ------------------------------------------------------------------ colours
-- Ladder with 1500 as yellow: grey < white < green < yellow < blue < purple < orange < red. 2400 (gladiator) = orange.
R.COLOR_STOPS = {
    { 900, 0.55, 0.55, 0.55 },  -- grey
    { 1150, 1.00, 1.00, 1.00 }, -- white
    { 1350, 0.12, 1.00, 0.00 }, -- green
    { 1500, 1.00, 0.82, 0.00 }, -- yellow (base)
    { 1800, 0.00, 0.44, 0.87 }, -- blue (rare)
    { 2100, 0.64, 0.21, 0.93 }, -- purple
    { 2400, 1.00, 0.50, 0.00 }, -- orange (gladiator)
    { 2700, 0.90, 0.10, 0.10 }, -- red
}

-- Colour schemes (display only). "gearscore" (the default, blended) and "quality" (stepped) share one order:
-- grey < white < green < yellow (1500) < blue < purple < orange < red.
local function stepped(stops)
    local out = {}
    for i, st in ipairs(stops) do
        out[#out + 1] = st
        local nxt = stops[i + 1]
        if nxt then out[#out + 1] = { nxt[1] - 1, st[2], st[3], st[4] } end
    end
    return out
end
R.SCHEMES = {
    gearscore = R.COLOR_STOPS,
    quality = stepped(R.COLOR_STOPS),
    plain = { { 0, 1, 1, 1 }, { 3000, 1, 1, 1 } },
}
local activeStops = R.COLOR_STOPS
function R.SetScheme(name) activeStops = R.SCHEMES[name] or R.COLOR_STOPS end

function R.Color(v)
    local s = activeStops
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
