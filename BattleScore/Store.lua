-- Store: the data everything is recomputed from, plus the derived player cache.
--   db.stats[key]     = { w, g, t }  battlegrounds won / played from Statistics, read at time t
--   db.matches[id]    = match record { id, t, map, name, dur, winner, src, players = {...} }
--   db.summaries[key] = { n, w, t1, last } dummy entry standing in for folded (erased) matches
--   db.folded[id]     = t            ids of folded matches, so a friend can't send them again
--   db.peers[sender]  = { strikes, last, day, count }  trust bookkeeping for shared data
--   db.refused[id]    = t            shared versions refused for good (struck once, never asked for again)
--   db.players[key]   = { team, perf, final, wins, games, pn, defs, verified, tag }  derived; rebuilt by St.Recalc
-- Learned data is never deleted: old matches are folded into summaries that keep what the rating uses.
local _, ns = ...
local R = ns.Rating

local St = {}
ns.Store = St

St.SCHEMA = 4
St.MAX_MATCHES = 300 -- full match records kept; older ones are folded

local function db() return BattleScoreDB end

function St.Get(key)
    local d = db()
    return key and d and d.players and d.players[key] or nil
end

--- later = true (scanner reads): batch the recompute instead of doing it per player
function St.SetStats(key, wins, games, bg, later)
    if not key or not games then return end
    local old = db().stats[key]
    db().stats[key] = { w = math.min(wins or 0, games), g = games, t = time(), bg = bg and next(bg) and bg or nil,
        class = old and old.class or nil }
    if later then St.RecalcSoon() else St.Recalc() end
end

--- Statistics someone else read (src = their name). Our own read always wins; a shared entry only replaces an older
--- shared one. Shared entries never count as read (Stats.Recent), so the real read still happens when we can.
-- e = { k = key, w, g, t, bg = { wsg = {w, g}, ... } }. Returns true if stored.
local BG_KEYS = { wsg = true, ab = true, av = true, di = true }
local function count(v) return type(v) == "number" and v >= 0 and v <= 100000 and v == math.floor(v) end
function St.AddSharedStats(e, src)
    if type(e) ~= "table" or type(src) ~= "string" then return false end
    local key = ns.Util.NormName(e.k)
    if not key or #key < 2 or #key > 48 or key == ns.Util.FullName("player") then return false end
    local w, g, t = e.w, e.g, e.t
    if not (count(w) and count(g) and w <= g and g > 0) then return false end
    if type(t) ~= "number" or t > time() + 3600 then return false end
    local bg
    if e.bg ~= nil then
        if type(e.bg) ~= "table" then return false end
        bg = {}
        for name, b in pairs(e.bg) do
            if not (BG_KEYS[name] and type(b) == "table" and count(b.w) and count(b.g) and b.w <= b.g and b.g <= g) then
                return false
            end
            if b.g > 0 then bg[name] = { w = b.w, g = b.g } end
        end
        if not next(bg) then bg = nil end
    end
    local old = db().stats[key]
    if old and not old.src then return false end            -- we read it ourselves
    if old and (old.t or 0) >= t then return false end      -- we already have a newer shared one
    if old and g < (old.g or 0) then return false end       -- games played never go down
    db().stats[key] = { w = w, g = g, t = t, bg = bg, src = src, class = old and old.class or nil }
    return true
end

St.BATCH = 3 -- seconds: scanner reads within this window share one recompute
local soon
function St.RecalcSoon()
    if soon then return end
    soon = true
    C_Timer.After(St.BATCH, function() soon = false; St.Recalc() end)
end

--- Remembers a player's class (English token, e.g. "HUNTER") so players known only from Statistics get class colours.
function St.SetClass(key, class)
    local st = key and db().stats[key]
    if st and type(class) == "string" and #class <= 20 and st.class ~= class then
        st.class = class
        local r = St.Get(key)
        if r and not r.class then r.class = class end
    end
end

function St.MatchCount()
    local n = 0
    for _ in pairs(db().matches) do n = n + 1 end
    return n
end


-- ------------------------------------------------------------------ trust
-- Local sources ("self" = our own scoreboard, "psh" = PvP Stats & History import) are the truth.
-- Shared matches must be plausible, come from someone who played in them, and not contradict what we saw.
-- Two different versions of one battleground (same map + players, ends within CONFLICT_WINDOW) are a conflict:
-- our own version wins; between friends' versions the one confirmed by more senders wins, a tie counts for nobody.
St.CONFLICT_WINDOW = 300 -- seconds; repeated games with the same players are always further apart
St.MAX_STRIKES = 3
St.DAILY_LIMIT = 50

local function isLocal(src) return src == "self" or src == "psh" end

local function peer(sender)
    local d = db()
    local p = d.peers[sender]
    if not p then p = { strikes = 0, day = 0, count = 0 }; d.peers[sender] = p end
    return p
end

--- One strike per KIND of problem per sender: a batch of matches failing the same check (or a bug on either side
--- repeating in a loop) counts once. Blocking takes MAX_STRIKES different kinds of bad data.
function St.Strike(sender, reason)
    if not sender then return end
    local p = peer(sender)
    local kind = tostring(reason):gsub("%s*%b()", "")
    p.kinds = p.kinds or {}
    if p.kinds[kind] then ns.Log("comm", "%s: %s again, no new strike", sender, kind); return end
    p.kinds[kind] = true
    ns.Log("comm", "strike for %s: %s", sender, reason)
    p.strikes, p.last = p.strikes + 1, reason
end

function St.Blocked(sender)
    local p = sender and db().peers[sender]
    return p ~= nil and p.strikes >= St.MAX_STRIKES
end

local function nameOf(s) return (s or ""):match("^([^%-]+)") end

local function senderPlayed(m, sender)
    local n = nameOf(sender)
    for _, p in ipairs(m.players) do if nameOf(p.key) == n then return true end end
    return false
end

local function sameGame(a, b)
    return a.gk == b.gk and math.abs((a.t or 0) - (b.t or 0)) <= St.CONFLICT_WINDOW
end

local function support(m)
    if isLocal(m.src) then return math.huge end
    local n = 0
    for s in pairs(m.seen or {}) do if not St.Blocked(s) then n = n + 1 end end
    return n
end

--- Same battleground read at a slightly different moment? DoTs and HoTs keep ticking after the end, so damage and
-- healing may differ a little; everything else (winner, players, killing blows, deaths, objectives) must match.
St.TOLERANCE_PCT, St.TOLERANCE_AVG = 0.03, 0.02 -- 3% of the value, or 2% of the match's average output per player
function St.NearlySame(a, b)
    if a.winner ~= b.winner or #a.players ~= #b.players then return false end
    local byKey = {}
    for _, p in ipairs(b.players) do byKey[p.key] = p end
    local floor = St.TOLERANCE_AVG * R.Scale(a) -- scales with the bracket: 2% of what an average player did
    local function close(x, y)
        x, y = x or 0, y or 0
        return math.abs(x - y) <= math.max(floor, St.TOLERANCE_PCT * math.max(x, y))
    end
    for _, p in ipairs(a.players) do
        local q = byKey[p.key]
        if not q or q.team ~= p.team or (q.kb or 0) ~= (p.kb or 0) or (q.deaths or 0) ~= (p.deaths or 0) then return false end
        if R.ObjValue(q, b.map) ~= R.ObjValue(p, a.map) then return false end
        if not close(p.dmg, q.dmg) or not close(p.heal, q.heal) then return false end
    end
    return true
end

--- How much version a inflates compared with version b. Tampering pushes numbers up (more damage, healing,
-- killing blows, objectives, fewer deaths) or flips the winner to the sender's team. Shares can't be used here:
-- inflating one player shrinks everyone else's share, which would make the honest version look like a gain.
-- one killing blow / objective / death is worth the match's damage per killing blow (scales with the bracket)
local function raw(p, map, unit)
    return (p.dmg or 0) + (p.heal or 0) + unit * ((p.kb or 0) + R.ObjValue(p, map) - (p.deaths or 0))
end
local function nameOf2(s) return (s or ""):match("^([^%-]+)") end

function St.Gain(a, b)
    local byKey = {}
    for _, p in ipairs(b.players) do byKey[p.key] = p end
    local _, unitA = R.Scale(a)
    local _, unitB = R.Scale(b)
    local unit = math.min(unitA, unitB) -- the less inflated version sets the scale
    local total = 0
    for _, p in ipairs(a.players) do
        local q = byKey[p.key]
        local d = raw(p, a.map, unit) - (q and raw(q, b.map, unit) or 0)
        if d > 0 then total = total + d end
    end
    if a.winner ~= b.winner and a.winner ~= nil then
        -- whose version is it? the sender's team (or ours for local data) winning in it is suspicious
        local who = isLocal(a.src) and nameOf2(ns.Util.FullName("player")) or nameOf2(a.src)
        for _, p in ipairs(a.players) do
            if nameOf2(p.key) == who and p.team == a.winner then total = total + 1e9 end
        end
    end
    return total
end


--- Which of two versions of the same battleground goes (user's rule, in this order):
-- 1. a foreign (shared) version loses to a local one; 2. an impossible version loses to a possible one;
-- 3. the version giving someone the bigger rating gain loses; a tie keeps the one we had.
function St.Loser(old, new)
    local lo, ln = isLocal(old.src), isLocal(new.src)
    if lo ~= ln then return lo and new or old, "foreign" end
    local po, pn = R.Plausible(old, true), R.Plausible(new, true) -- consistency only decides conflicts
    if po ~= pn then return po and new or old, "impossible" end
    local go, gn = St.Gain(old, new), St.Gain(new, old)
    if gn > go then return new, "higher gain" end
    if go > gn then return old, "higher gain" end
    return new, "tie"
end

--- Never take this shared match id again (pruned after a month, when sharing stops offering it anyway).
function St.Refuse(id, t)
    if id then db().refused[id] = t or time() end
end
function St.Refused(id) return db().refused[id] ~= nil end

local function dispute(m, why)
    local d = db()
    if not isLocal(m.src) then St.Refuse(m.id, m.t) end
    table.insert(d.disputes, { t = m.t, id = m.id, src = m.src, why = why })
    while #d.disputes > 50 do table.remove(d.disputes, 1) end
    if not isLocal(m.src) then
        St.Strike(m.src, "conflicting scoreboard (" .. why .. ")")
        for s in pairs(m.seen or {}) do if s ~= m.src then St.Strike(s, "confirmed a conflicting scoreboard") end end
    end
    ns.Log("store", "conflict: removed version from %s (%s)", m.src, why)
end

local function shapeOk(m)
    if type(m) ~= "table" or type(m.players) ~= "table" or #m.players < 2 or #m.players > 80 then return false end
    for _, p in ipairs(m.players) do
        if type(p) ~= "table" or type(p.key) ~= "string" or #p.key > 64 or (p.team ~= 0 and p.team ~= 1) then return false end
        if p.class ~= nil and (type(p.class) ~= "string" or #p.class > 20) then return false end
        if p.o ~= nil then
            local k = 0
            for cat, v in pairs(p.o) do
                k = k + 1
                if k > 8 or type(cat) ~= "string" or #cat > 12 or type(v) ~= "number" then return false end
            end
        end
        for _, f in ipairs({ "dmg", "heal", "kb", "deaths", "obj" }) do
            local v = p[f]
            if v ~= nil and (type(v) ~= "number" or v < 0 or v > 1e9) then return false end
        end
        if p.o ~= nil and type(p.o) ~= "table" then return false end
    end
    if m.name ~= nil and (type(m.name) ~= "string" or #m.name > 64) then return false end
    if m.map ~= nil and type(m.map) ~= "number" then return false end
    if m.dur ~= nil and type(m.dur) ~= "number" then return false end
    return m.winner == nil or m.winner == 0 or m.winner == 1
end

--- Stores a match. src = "self", "psh", or the sender's name for shared matches.
-- Returns true if it was new; false and a reason otherwise.
local addMatch
function St.AddMatch(m, src)
    local ok, why = addMatch(m, src)
    ns.Log(isLocal(src) and "store" or "comm", "match from %s: %s", src, ok and "stored" or why)
    return ok, why
end

addMatch = function(m, src)
    if not shapeOk(m) then
        if not isLocal(src) then St.Strike(src, "malformed") end
        return false, "malformed"
    end
    local d = db()
    if not isLocal(src) then
        if St.Blocked(src) then return false, "blocked" end
        -- refused before (a friend keeps announcing their version): no second strike, not counted again
        local rid = R.MatchId(m)
        if d.refused[rid] then return false, "refused before" end
        local ok, why = R.Plausible(m)
        if not ok then St.Strike(src, why); St.Refuse(rid, m.t); return false, why end
        if not senderPlayed(m, src) then
            return false, "not in the match" -- ignored, no strike: more likely a name quirk than an attack
        end
        local p, today = peer(src), math.floor((m.t or 0) / 86400)
        if p.day ~= today then p.day, p.count = today, 0 end
        if p.count >= St.DAILY_LIMIT then return false, "daily limit" end
        p.count = p.count + 1
    end
    m.id, m.gk, m.src = R.MatchId(m), R.GroupKey(m), src
    if d.folded[m.id] then return false, "folded" end
    local same = d.matches[m.id] or d.matches[d.alias[m.id] or ""]
    if same then
        if not isLocal(src) then
            same.seen = same.seen or {}
            same.seen[src] = true
        end
        return false, "duplicate"
    end
    if not isLocal(src) then m.seen = { [src] = true } end
    -- another version of the same battleground: within tolerance it's a confirmation; otherwise keep one (St.Loser)
    for id, o in pairs(d.matches) do
        if sameGame(o, m) and St.NearlySame(o, m) then
            d.alias[m.id] = id
            if not isLocal(src) then o.seen = o.seen or {}; o.seen[src] = true end
            return false, "duplicate (within tolerance)"
        end
    end
    for id, o in pairs(d.matches) do
        if sameGame(o, m) then
            local loser, why = St.Loser(o, m)
            dispute(loser, why)
            if loser == m then return false, "conflict: " .. why end
            d.matches[id] = nil
        end
    end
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
        if not m.disputed and (isLocal(m.src) or support(m) > 0) then R.Fold(d.summaries, m) end
        d.folded[m.id] = m.t or 0
        d.matches[m.id] = nil
        folded = folded + 1
    end
    return folded
end

function St.Recalc()
    local d = db()
    local t0 = debugprofilestop and debugprofilestop() or 0
    local list = {}
    for _, m in pairs(d.matches) do
        -- shared matches only count while at least one unblocked sender vouches for them
        if isLocal(m.src) or support(m) > 0 then list[#list + 1] = m end
    end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local enemy = faction == "Alliance" and 0 or faction == "Horde" and 1 or nil -- scoreboard team of the other side
    d.players = R.Recalc(d.stats, d.summaries, list, enemy)
    ns.Log("store", "recalc: %d matches -> players rebuilt in %.0f ms", #list, (debugprofilestop and debugprofilestop() or 0) - t0)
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
    print(string.format("|cffffd100BattleScore|r dev seed: added %d matches from PvP Stats & History.", added))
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
        print("|cffffd100BattleScore|r data updated to v2: kept Statistics, scores are now rebuilt from match history.")
    end
    -- v2 -> v3: matches shared by some clients spelled players "Name Surname"; respell them "Name-Surname" so each
    -- player is one record. Nothing is dropped: a respelled match that is now a copy of one we have is folded into it.
    if d.schema == 2 then
        local N, fixed = ns.Util.NormName, 0
        local matches = {}
        for oldId, m in pairs(d.matches or {}) do
            local changed = false
            for _, p in ipairs(m.players or {}) do
                local k = N(p.key)
                if k and k ~= p.key then p.key, changed = k, true end
            end
            if m.src and N(m.src) ~= m.src then m.src, changed = N(m.src), true end
            if m.seen then
                local seen = {}
                for s in pairs(m.seen) do seen[N(s) or s] = true end
                m.seen = seen
            end
            if changed then
                fixed = fixed + 1
                m.id, m.gk = R.MatchId(m), R.GroupKey(m)
            end
            local id = m.id or oldId
            local o = matches[id]
            if o then -- the same match twice: keep one, merge who vouched for it (a local copy wins)
                if isLocal(m.src) and not isLocal(o.src) then m, o = o, m; matches[id] = o end
                if m.seen then o.seen = o.seen or {}; for s in pairs(m.seen) do o.seen[s] = true end end
            else
                matches[id] = m
            end
            if id ~= oldId then d.alias = d.alias or {}; d.alias[oldId] = id end
        end
        d.matches = matches
        for _, name in ipairs({ "peers", "stats" }) do
            local t = d[name]
            if t then
                local respell = {}
                for k in pairs(t) do if N(k) and N(k) ~= k then respell[#respell + 1] = k end end
                for _, k in ipairs(respell) do
                    local v, nk = t[k], N(k)
                    do
                        t[k] = nil
                        if not t[nk] then t[nk] = v
                        elseif name == "peers" then t[nk].strikes = math.max(t[nk].strikes or 0, v.strikes or 0) end
                    end
                end
            end
        end
        d.schema = 3
        if fixed > 0 then
            print(string.format("|cffffd100BattleScore|r data updated to v3: respelled player names in %d shared matches.", fixed))
        end
    end
    -- v3 -> v4: before 0.4 a sender named "Name Surname" was never found in their own match ("Name-Surname"), so
    -- honest friends were struck ("not in the match") and their matches refused. Forgive those strikes and let the
    -- refused matches in again (each is checked again when it arrives).
    if d.schema == 3 then
        local forgiven = 0
        for _, p in pairs(d.peers or {}) do
            if p.last == "not in the match" and (p.strikes or 0) > 0 then p.strikes, p.last = 0, nil; forgiven = forgiven + 1 end
        end
        d.refused = {}
        d.schema = 4
        if forgiven > 0 then
            print(string.format("|cffffd100BattleScore|r data updated to v4: forgave %d friend(s) wrongly blocked by a name bug.",
                forgiven))
        end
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
    d.peers = d.peers or {}       -- [sender] = { strikes, last, day, count }
    d.disputes = d.disputes or {} -- removed conflicting versions (audit, last 50)
    d.alias = d.alias or {}       -- [id] = stored id: the same match read a moment later (ticks after the end)
    d.refused = d.refused or {}   -- [id] = t: shared versions refused for good
    local cut = time() - 40 * 86400
    for id, t in pairs(d.refused) do if t < cut then d.refused[id] = nil end end
    for _, m in pairs(d.matches) do m.gk = m.gk or R.GroupKey(m) end
    d.players = d.players or {}
    importDevSeed(d)
    ns.devSeed = nil
    St.Recalc()
end)
