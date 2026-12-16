-- Rating: all PvPScore math. No WoW globals, so tests and tools/backtest.lua can load it too.
--
-- A player's score has two parts:
--   team = seed from battleground win/loss (Statistics) + Elo-style changes from BGs we shared
--   perf = personal performance offset, from their scoreboard lines in BGs we shared
--   final = team + perf
-- Few known games = small moves, so a lucky streak can't push anyone far.
local _, ns = ...
ns = ns or {}

local R = {}
ns.Rating = R

R.BASE = 1500

-- Tunables (kept together so the backtest can try other values).
R.cfg = {
    seedSpread = 400,   -- 100% win rate over many games -> about BASE + 400
    seedPrior = 20,     -- win rate is pulled toward 50% as if this many 50/50 games were added
    kMin = 6,           -- Elo K for a player with no known games
    kMax = 24,          -- Elo K once kRamp games are known
    kRamp = 40,
    perfScale = 250,    -- best possible single match aims the offset at +250
    perfPrior = 8,      -- first match moves the offset 1/8 of the way
    perfAlphaMin = 0.06,
    perfCap = 300,
    fullDuration = 600, -- matches shorter than this (seconds) count less
    sizeHalf = 10,      -- reliability n/(n+sizeHalf): bigger BGs give a fairer comparison
    wOutput = 0.40, wKB = 0.20, wDeaths = 0.20, wObj = 0.20,
}

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
R.clamp = clamp

--- Team rating seed from Statistics totals (battlegrounds won / played).
function R.Seed(won, played)
    local c = R.cfg
    won, played = won or 0, played or 0
    if played <= 0 then return R.BASE end
    won = clamp(won, 0, played)
    local w = (won + c.seedPrior * 0.5) / (played + c.seedPrior)
    return R.BASE + c.seedSpread * 2 * (w - 0.5)
end

--- Elo K: grows with how many games we know about.
function R.K(knownGames)
    local c = R.cfg
    local f = clamp((knownGames or 0) / c.kRamp, 0, 1)
    return c.kMin + (c.kMax - c.kMin) * f
end

function R.Expected(a, b)
    return 1 / (1 + 10 ^ ((b - a) / 400))
end

--- Fresh player record.
function R.New()
    return { seedW = 0, seedG = 0, delta = 0, perf = 0, perfN = 0, n = 0, w = 0 }
end

function R.Team(p) return R.Seed(p.seedW, p.seedG) + (p.delta or 0) end
function R.Final(p) return R.Team(p) + (p.perf or 0) end
function R.Known(p) return (p.seedG or 0) + (p.n or 0) end

local function log2(x) return math.log(x) / math.log(2) end

-- Relative standing of v against the match mean m, in about [-1, 1].
local function ratio(v, m)
    if m <= 0 then return 0 end
    return clamp(log2((v + 0.25 * m) / (1.25 * m)), -2, 2) / 2
end
local function lowerIsBetter(v, m)
    return clamp((m - v) / math.max(1, m), -1, 1)
end
local function higherIsBetter(v, m)
    if m <= 0 then return 0 end
    return clamp((v - m) / math.max(1, m), -1, 1)
end

--- Per-player performance for one finished match.
-- match = { dur = seconds, players = { { key, team (0/1), dmg, heal, kb, deaths, obj }, ... } }
-- Returns { [key] = score in [-1, 1] }, weight (0..1) for the whole match.
function R.Performance(match)
    local c = R.cfg
    local ps = match.players
    local n = #ps
    if n < 2 then return {}, 0 end
    local sDmg, sHeal, sKB, sD, sObj = 0, 0, 0, 0, 0
    for i = 1, n do
        local p = ps[i]
        sDmg, sHeal = sDmg + (p.dmg or 0), sHeal + (p.heal or 0)
        sKB, sD, sObj = sKB + (p.kb or 0), sD + (p.deaths or 0), sObj + (p.obj or 0)
    end
    local mDmg, mHeal, mKB, mD, mObj = sDmg / n, sHeal / n, sKB / n, sD / n, sObj / n

    -- output = damage share + healing share, so healers and damage dealers sit on one scale
    local out, sOut = {}, 0
    for i = 1, n do
        local p = ps[i]
        local o = (mDmg > 0 and (p.dmg or 0) / mDmg or 0) + (mHeal > 0 and (p.heal or 0) / mHeal or 0)
        out[i] = o
        sOut = sOut + o
    end
    local mOut = sOut / n

    local res = {}
    for i = 1, n do
        local p = ps[i]
        local s = c.wOutput * ratio(out[i], mOut)
                + c.wKB * higherIsBetter(p.kb or 0, mKB)
                + c.wDeaths * lowerIsBetter(p.deaths or 0, mD)
        local wsum = c.wOutput + c.wKB + c.wDeaths
        if mObj > 0 then
            s = s + c.wObj * higherIsBetter(p.obj or 0, mObj)
            wsum = wsum + c.wObj
        end
        res[p.key] = clamp(s / wsum, -1, 1)
    end
    local weight = clamp((match.dur or 0) / c.fullDuration, 0.2, 1) * (n / (n + c.sizeHalf))
    return res, weight
end

--- Apply one finished match to the player records.
-- get(key) must return the record for key (creating it). winner = team index (0/1) or nil for a draw.
-- Returns the pre-match win probability of team 0 (for the backtest) and the perf table.
function R.ApplyMatch(match, winner, get)
    local sum, cnt = { [0] = 0, [1] = 0 }, { [0] = 0, [1] = 0 }
    for _, p in ipairs(match.players) do
        local rec = get(p.key)
        local t = p.team
        if t == 0 or t == 1 then
            sum[t] = sum[t] + R.Final(rec)
            cnt[t] = cnt[t] + 1
        end
    end
    local avg0 = cnt[0] > 0 and sum[0] / cnt[0] or R.BASE
    local avg1 = cnt[1] > 0 and sum[1] / cnt[1] or R.BASE
    local e0 = R.Expected(avg0, avg1)

    local perf, weight = R.Performance(match)
    local c = R.cfg
    for _, p in ipairs(match.players) do
        local rec = get(p.key)
        local t = p.team
        if (t == 0 or t == 1) and winner ~= nil then
            local e = t == 0 and e0 or (1 - e0)
            local s = (winner == t) and 1 or 0
            rec.delta = (rec.delta or 0) + R.K(R.Known(rec)) * (s - e)
            rec.n = (rec.n or 0) + 1
            if s == 1 then rec.w = (rec.w or 0) + 1 end
        end
        local score = perf[p.key]
        if score and weight > 0 then
            local alpha = math.max(1 / ((rec.perfN or 0) + c.perfPrior), c.perfAlphaMin) * weight
            local target = c.perfScale * score
            rec.perf = clamp((rec.perf or 0) + alpha * (target - (rec.perf or 0)), -c.perfCap, c.perfCap)
            rec.perfN = (rec.perfN or 0) + 1
        end
    end
    return e0, perf
end

-- Colours. GearScore style: a rarity ladder, with BASE (1500) as yellow in the middle.
R.COLOR_STOPS = {
    { 900, 0.55, 0.55, 0.55 },  -- grey
    { 1200, 1.00, 1.00, 1.00 }, -- white
    { 1500, 1.00, 0.82, 0.00 }, -- yellow (base)
    { 1700, 0.12, 1.00, 0.00 }, -- green
    { 1900, 0.00, 0.44, 0.87 }, -- blue
    { 2100, 0.64, 0.21, 0.93 }, -- purple
    { 2300, 1.00, 0.50, 0.00 }, -- orange
    { 2500, 0.90, 0.10, 0.10 }, -- red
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

-- Split colours: win-rate part in light blue, performance green/red.
R.SPLIT = { label = "ffa0a0a0", team = "ff66ccff", up = "ff33ff66", down = "ffff5544", even = "ffcccccc" }

return R
