-- Store: the data everything is recomputed from, plus the derived player cache.
--   db.stats[key]     = { w, g, t }  battlegrounds won / played from Statistics, read at time t
--   db.matches[id]    = match record { id, t, map, name, dur, winner, src, players = {...} }
--   db.summaries[key] = { n, w, t1, last } dummy entry standing in for folded (erased) matches
--   db.folded[id]     = t            ids of folded matches, so a friend can't send them again
--   db.players[key]   = { team, perf, final, wins, games, pn }  derived; rebuilt by St.Recalc
-- Learned data is never deleted: old matches are folded into summaries that keep what the rating uses.
local _, ns = ...
local R = ns.Rating

local St = {}
ns.Store = St

St.SCHEMA = 2
St.MAX_MATCHES = 300 -- full match records kept; older ones are folded

local function db() return PvPScoreDB end

function St.Get(key)
    local d = db()
    return key and d and d.players and d.players[key] or nil
end

function St.SetStats(key, wins, games)
    if not key or not games then return end
    db().stats[key] = { w = math.min(wins or 0, games), g = games, t = time() }
    St.Recalc()
end

function St.MatchCount()
    local n = 0
    for _ in pairs(db().matches) do n = n + 1 end
    return n
end

--- Validates and stores a match. Returns true if it was new.
function St.AddMatch(m, src)
    if type(m) ~= "table" or type(m.players) ~= "table" or #m.players < 2 or #m.players > 80 then return false end
    for _, p in ipairs(m.players) do
        if type(p.key) ~= "string" or (p.team ~= 0 and p.team ~= 1) then return false end
        for _, f in ipairs({ "dmg", "heal", "kb", "deaths", "obj" }) do
            local v = p[f]
            if v ~= nil and (type(v) ~= "number" or v < 0 or v > 1e9) then return false end
        end
    end
    if m.winner ~= nil and m.winner ~= 0 and m.winner ~= 1 then return false end
    m.id = R.MatchId(m)
    local d = db()
    if d.matches[m.id] or d.folded[m.id] then return false end
    m.src = src or m.src
    d.matches[m.id] = m
    St.Compact()
    return true
end

--- Folds the oldest matches into summaries once there are more than MAX_MATCHES.
function St.Compact(limit)
    limit = limit or St.MAX_MATCHES
    local d = db()
    local list = {}
    for _, m in pairs(d.matches) do list[#list + 1] = m end
    if #list <= limit then return 0 end
    table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
    local folded = 0
    for i = 1, #list - limit do
        local m = list[i]
        R.Fold(d.summaries, m)
        d.folded[m.id] = m.t or 0
        d.matches[m.id] = nil
        folded = folded + 1
    end
    return folded
end

function St.Recalc()
    local d = db()
    local list = {}
    for _, m in pairs(d.matches) do list[#list + 1] = m end
    d.players = R.Recalc(d.stats, d.summaries, list)
    ns:Fire("ID_UPDATED")
end

-- Dev installs: merge the seed built by tools/backtest.lua (matches and statistics we lack).
local function importDevSeed(d)
    local seed = ns.devSeed
    if not (ns.devInstall and type(seed) == "table") or d.devSeed == seed.id then return end
    local added = 0
    for _, m in ipairs(seed.matches or {}) do
        if St.AddMatch(m, m.src or "psh") then added = added + 1 end
    end
    for k, s in pairs(seed.stats or {}) do
        if not d.stats[k] then d.stats[k] = s end
    end
    d.devSeed = seed.id
    print(string.format("|cffffd100PvPScore|r dev seed: added %d matches from PvP Stats & History.", added))
end

-- v1 -> v2: v1 kept only derived numbers plus Statistics; keep the Statistics, rebuild the rest from matches.
local function migrate(d)
    if (d.schema or 1) < 2 then
        local stats = {}
        for k, p in pairs(d.players or {}) do
            if (p.seedG or 0) > 0 then stats[k] = { w = p.seedW or 0, g = p.seedG, t = p.statT or 0 } end
        end
        d.stats, d.players, d.matches, d.summaries, d.folded = stats, {}, {}, {}, {}
        d.devSeed = nil -- re-import the seed as matches
        d.schema = 2
        print("|cffffd100PvPScore|r data updated to v2: kept Statistics, scores are now rebuilt from match history.")
    end
end

ns:On("ID_LOADED", function()
    local d = db()
    if d.schema == nil and not d.players then d.schema = St.SCHEMA end -- fresh install
    migrate(d)
    d.stats = d.stats or {}
    d.matches = d.matches or {}
    d.summaries = d.summaries or {}
    d.folded = d.folded or {}
    d.players = d.players or {}
    if d.share == nil then d.share = true end
    importDevSeed(d)
    ns.devSeed = nil
    St.Recalc()
end)
