-- Offline scenario tests for BattleScore. Run by test.bat BattleScore (from the repo root).
package.path = "tools/sim/?.lua;" .. package.path
local print = print -- wowmock replaces the global print

local failures, passed = 0, 0
local function check(cond, msg)
    if cond then passed = passed + 1 else failures = failures + 1; print("  FAIL: " .. msg) end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 0.5) end

local function team(t, n, dmg, heal, prefix)
    local ps = {}
    for i = 1, n do ps[i] = { key = prefix .. i, team = t, dmg = dmg, heal = heal, kb = 2, deaths = 3, obj = 1 } end
    return ps
end
local function join(a, b) local o = {} for _, p in ipairs(a) do o[#o + 1] = p end for _, p in ipairs(b) do o[#o + 1] = p end return o end

-- ---------------------------------------------------------------- pure math
do
    local R = dofile("BattleScore/Rating.lua")
    check(R.TeamRating(0, 0) == 1500, "win rate: no games = 1500")
    check(near(R.TeamRating(50, 100), 1500), "win rate: 50% = 1500")
    check(near(R.TeamRating(66, 100), 2400, 5), "win rate: 66% of 100 = 2400")
    check(R.TeamRating(3, 3) < 1800, "win rate: 3/3 is held back")
    check(R.TeamRating(34, 100) < 700, "win rate: 34% of 100 is low")

    local r, g = R.Color(1500)
    check(near(r, 1, 0.01) and near(g, 0.82, 0.01), "colour: 1500 is yellow")
    check(near(R.Final(2400, 1600), 2000), "final = average")

    -- top healer: healing share of ENEMY damage
    local a = join(team(0, 8, 30000, 2000, "d"), team(0, 2, 6000, 45000, "h"))
    a[9].heal = 80000
    local b = join(team(1, 8, 30000, 2000, "e"), team(1, 2, 6000, 45000, "eh"))
    local sc = R.MatchScores({ dur = 900, players = join(a, b) })
    check(sc.h1.H > 3 and sc.h1.s > 1, "healer: top healer scores high from healing / enemy damage")
    check(sc.h1.s > sc.d1.s, "healer: beats an average dps")

    -- enemy has no healer: our healer still rated, nothing divides by zero
    local c = join(team(0, 9, 30000, 0, "d"), team(0, 1, 5000, 70000, "h"))
    local sc2 = R.MatchScores({ dur = 900, players = join(c, team(1, 10, 28000, 0, "e")) })
    check(sc2.h1 and sc2.h1.s > 0.5 and sc2.e1.H == 0, "no enemy healer: healer rated, enemy H = 0")

    -- hybrid gets credit for both
    local hy = join(team(0, 9, 28000, 0, "d"), { { key = "hyb", team = 0, dmg = 40000, heal = 35000, kb = 2, deaths = 3, obj = 1 } })
    local sc3 = R.MatchScores({ dur = 900, players = join(hy, team(1, 10, 30000, 0, "e")) })
    check(sc3.hyb.D > 1.2 and sc3.hyb.H > 1.0 and sc3.hyb.s > sc3.d1.s, "hybrid: damage + healing both count")

    -- enemy team deals no damage at all
    local sc4 = R.MatchScores({ dur = 900, players = join(team(0, 5, 100, 100, "x"), team(1, 5, 0, 0, "y")) })
    check(sc4.x1 and sc4.x1.H < 100 and sc4.x1.s <= 1.5 and sc4.y1.D == 0, "no enemy damage: no division by zero, capped")

    -- performance: last 10, newest weighs most; few matches move little
    local e = {}
    for i = 1, 20 do e[i] = { s = i <= 10 and 1.0 or -1.0, w = 1, t = i } end
    check(R.PerfRating(e) < 800, "perf: only the last 10 count (old good ones forgotten)")
    check(near(R.PerfRating({ { s = 1.2, w = 1, t = 1 } }), 1599, 3), "perf: one great match = ~1600")
    check(R.PerfRating({ { s = 0.8, w = 1, t = 1 } }, R.PerfPrior(2200)) > R.PerfPrior(2200), "perf: a good match never drops a player")
    check(near(R.PerfRating({}, R.PerfPrior(2400)), 1860, 1), "perf: no data = virtual entry 40% toward the win rate")
    local ten = {}
    for i = 1, 10 do ten[i] = { s = 0, w = 1, t = i } end
    check(near(R.PerfRating(ten, R.PerfPrior(2400)), 1500, 1), "perf: virtual entry gone after 10 matches")
    check(R.PerfRating({ { s = 1.2, w = 0.4, t = 1 } }) < 1550, "perf: short match moves less")
    local mixed = { { s = -1, w = 1, t = 1 }, { s = 1, w = 1, t = 2 } }
    check(R.PerfRating(mixed) > 1500, "perf: newest weighs more")

    -- folding keeps the rating the same
    local ms = {}
    for i = 1, 15 do
        local ps = join(team(0, 5, 1000 + i * 100, 500, "a"), team(1, 5, 1000, 500, "b"))
        ms[i] = { t = i * 1000, dur = 900, winner = i % 3 == 0 and 1 or 0, players = ps }
    end
    local full = R.Recalc({}, {}, ms)
    local sums, rest = {}, {}
    for i = 1, 15 do if i <= 8 then R.Fold(sums, ms[i]) else rest[#rest + 1] = ms[i] end end
    local folded = R.Recalc({}, sums, rest)
    check(near(full.a1.final, folded.a1.final, 0.01) and near(full.b3.final, folded.b3.final, 0.01),
        "fold: summary entry gives the same score as the full history")
    check(full.a1.games == 15 and folded.a1.games == 15, "fold: games kept")

    -- Statistics read later already include earlier matches
    local st = { a1 = { w = 60, g = 100, t = 10000 } }
    check(R.Recalc(st, {}, ms).a1.games == 100 + 5, "stats: only matches after the read are added")

    check(R.MatchId(ms[1]) == R.MatchId({ map = ms[1].map, winner = ms[1].winner, players = ms[1].players }),
        "id: same scoreboard -> same id")
    check(R.MatchId(ms[1]) ~= R.MatchId(ms[2]), "id: different matches differ")
end

-- ---------------------------------------------------------------- addon in the mock client
local function setup(opts)
    package.loaded.wowmock = nil
    BattleScoreDB, BattleScoreCharDB = opts and opts.db or nil, nil
    local M = require("wowmock")
    time = function() return math.floor(M.now) end
    M.unit("player", { name = "Me", guid = "Player-1-0001", level = 60, health = 5000, max = 5000, isPlayer = true })
    GetNormalizedRealmName = function() return "Surname" end
    M.stats = { [839] = "34", [840] = "26" }
    GetStatistic = function(id) return M.stats[id] end
    IsInInstance = function() return false, "none" end
    IsInGuild = function() return true end
    if opts and opts.before then opts.before(M) end
    local ns = M.loadAddon("BattleScore", "BattleScore")
    if opts and opts.seed then
        ns.devInstall = true
        ns.devSeed = { id = 7, stats = { ["Old-Friend"] = { w = 1, g = 2, t = 0 } },
            matches = { { t = 500, dur = 900, winner = 0, players = join(team(0, 3, 100, 0, "s"), team(1, 3, 100, 0, "t")) } } }
    end
    M.boot("BattleScore")
    M.advance(4)
    return M, ns
end

do
    local M, ns = setup()
    check(ns.db ~= nil and #M.errors == 0, "loads without errors")
    check(BattleScoreDB.schema == 4, "fresh install at current schema")
    check(BattleScoreDB.stats["Me-Surname"] and BattleScoreDB.stats["Me-Surname"].g == 34, "own Statistics read at login")
    check(ns.Store.Get("Me-Surname") and ns.Store.Get("Me-Surname").team > 1500, "own score derived")
    check(ns.Stats.Parse("--") == 0 and ns.Stats.Parse("1,234") == 1234 and ns.Stats.Parse(M.secret()) == nil,
        "parse '--', thousands, secret")
end

do
    local M = setup({ seed = true })
    check(BattleScoreDB.stats["Old-Friend"] and BattleScoreDB.players.s1, "dev seed: stats + matches imported")
    check(#M.errors == 0, "dev seed: no errors")
end

do -- v1 -> v2 migration keeps Statistics
    local M = setup({ db = { profile = {}, schema = 1, players = { ["X-Y"] = { seedW = 7, seedG = 10, statT = 5, delta = 3 } } } })
    check(BattleScoreDB.schema == 4 and BattleScoreDB.stats["X-Y"].g == 10 and BattleScoreDB.players["X-Y"].delta == nil,
        "migration v1->v2: Statistics kept, derived values rebuilt")
    check(#M.errors == 0, "migration: no errors")
end

local function battleground(M)
    local board = {}
    for i = 1, 10 do
        board[i] = { name = i == 1 and "Me" or ("P" .. i .. "-X"), faction = i <= 5 and 1 or 0, damageDone = 10000,
            healingDone = 500, killingBlows = 2, deaths = 2, classToken = "MAGE", stats = { { pvpStatID = 1, pvpStatValue = 1 } } }
    end
    board[1].healingDone, board[1].deaths = 40000, 0
    board[10].damageDone = M.secret()
    GetNumBattlefieldScores = function() return #board end
    C_PvP = { GetScoreInfo = function(i) return board[i] end }
    GetBattlefieldWinner = function() return 1 end
    IsInInstance = function() return true, "pvp" end
    GetInstanceInfo = function() return "Warsong Gulch", "pvp", 0, "", 10, 0, false, 489 end
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    M.advance(900)
    M.fire("PVP_MATCH_COMPLETE", 1, 900)
    M.advance(7)
end

do
    local M, ns = setup()
    local before = ns.Store.Get("Me-Surname").final
    battleground(M)
    local me = ns.Store.Get("Me-Surname")
    check(ns.Store.MatchCount() == 1, "bg: match stored")
    check(me.final > before and me.pn == 1, "bg: my score rose after a good win")
    check(ns.Store.Get("P7-X") and ns.Store.Get("P7-X").team < 1500, "bg: losers below 1500")
    check(#M.errors == 0, "bg: no errors (secret skipped)")
    for _, e in ipairs(M.errors) do print("    ERR " .. tostring(e)) end
    M.fire("PVP_MATCH_COMPLETE", 1, 900)
    M.advance(7)
    check(ns.Store.MatchCount() == 1, "bg: no double count")

    -- auto sync: leave the BG, announce to guild (guild box on by default)
    IsInInstance = function() return false, "none" end
    C_FriendList = { GetFriendInfo = function(n) return n:find("^Friend") and { name = n } or nil end,
        GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "Friend-A", connected = true } end }
    ns.db.sync.friends = true
    M.comm.sent = {}
    ns.Comm.Announce()
    M.advance(1)
    local dists = {}
    for _, s in ipairs(M.comm.sent) do
        local msg = ns.Comm.Decode(s.text)
        if msg and msg.op == "have" then dists[s.dist] = msg end
    end
    check(dists.GUILD and dists.GUILD.op == "have" and dists.GUILD.ch == "guild", "sync: announce to guild with its box")
    check(dists.WHISPER and dists.WHISPER.ch == "friends", "sync: announce to online friends")
    local id = next(BattleScoreDB.matches)
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "want", ch = "friends", ids = { id } }), "WHISPER", "Friend-A")
    M.advance(1)
    local sent = M.comm.sent[1]
    local msg = sent and ns.Comm.Decode(sent.text)
    check(msg and msg.op == "match" and msg.ch == "friends" and sent.target == "Friend-A" and #msg.m.players == 10,
        "sync: match sent on request under the same box")

    -- a box the receiver didn't tick is ignored; a sender outside the group is ignored
    ns.db.sync.party = false
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "party", ids = { "x:1" } }), "PARTY", "Friend-A")
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "friends", ids = { "x:2" } }), "WHISPER", "Stranger-Z")
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "party", ids = { "x:3" } }), "GUILD", "Friend-A")
    M.advance(1)
    check(#M.comm.sent == 0, "sync: unticked box, non-friend and mismatched box all ignored")

    -- a friend has a match we lack
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "guild", ids = { "other:1", id } }), "GUILD", "Friend-B")
    M.advance(1)
    local want = M.comm.sent[1] and ns.Comm.Decode(M.comm.sent[1].text)
    check(want and want.op == "want" and want.ch == "guild" and #want.ids == 1 and want.ids[1] == "other:1",
        "sync: asks only for missing ids")
    local new = { t = time() - 100, map = 1, dur = 900, winner = 0, players = join(team(0, 5, 900, 0, "n"), team(1, 5, 500, 0, "o")) }
    new.players[2].key = "Friend-B" -- the sender played in it
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = new }), "WHISPER", "Friend-B")
    M.advance(6)
    check(ns.Store.MatchCount() == 2 and ns.Store.Get("n1") and ns.Store.Get("n1").team > 1500, "sync: received match counted")
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = new }), "WHISPER", "Friend-C")
    check(ns.Store.MatchCount() == 2, "sync: same match from a second friend counted once")
    local bad = { t = time(), players = { { key = "z", team = 5 }, { key = "y", team = 0 } } }
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = bad }), "WHISPER", "Friend-D")
    M.deliver(ns.Comm.PREFIX, "garbage", "WHISPER", "Friend-D")
    check(ns.Store.MatchCount() == 2 and #M.errors == 0, "sync: bad data rejected without errors")

    -- compaction leaves a summary in place of erased matches
    local score = ns.Store.Get("n1").final
    ns.Store.Compact(0)
    ns.Store.Recalc()
    check(ns.Store.MatchCount() == 0 and BattleScoreDB.summaries.n1 and near(ns.Store.Get("n1").final, score, 0.01),
        "compact: summaries replace matches, same score")
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = new }), "WHISPER", "Friend-E")
    check(ns.Store.MatchCount() == 0, "compact: folded match can't be re-added")

    -- only the last month is shared
    local old = { t = time() - 40 * 86400, map = 1, dur = 900, winner = 0,
        players = join(team(0, 5, 900, 0, "q"), team(1, 5, 500, 0, "r")) }
    old.players[1].key = "Friend-B"
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = old }), "WHISPER", "Friend-B")
    M.advance(1)
    check(ns.Store.MatchCount() == 0 and not (BattleScoreDB.peers["Friend-B"] and BattleScoreDB.peers["Friend-B"].strikes > 0),
        "recent: a match older than a month is not taken (no strike)")
    ns.Store.AddMatch(old, "self")
    check(#ns.Comm.RecentIds() == 0, "recent: old matches are not offered")
    -- a refused id is not asked for again
    BattleScoreDB.refused["bad:1"] = time()
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "guild", ids = { "bad:1" } }), "GUILD", "Friend-B")
    M.advance(1)
    check(#M.comm.sent == 0, "refused: not asked for again")
    -- nothing runs in a dungeon; it resumes outside
    IsInInstance = function() return true, "party" end
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "guild", ids = { "other:9" } }), "GUILD", "Friend-B")
    M.advance(30)
    check(#M.comm.sent == 0, "dungeon: sync waits")
    IsInInstance = function() return false, "none" end
    M.advance(1)
    check(#M.comm.sent == 1, "dungeon: sync resumes outside")
end


-- ---------------------------------------------------------------- objectives, duration, tags, trust
do
    local R = dofile("BattleScore/Rating.lua")
    check(R.ObjCategory("Bases Defended") == "defend" and R.ObjCategory("Flag Returns") == "ret"
        and R.ObjCategory("Flag Captures") == "cap" and R.ObjCategory("Towers Assaulted") == "assault",
        "objectives: columns classified by name")
    check(R.ObjValue({ o = { defend = 1 } }, 529) > R.ObjValue({ o = { assault = 1 } }, 529), "AB: defend > assault")
    check(R.ObjValue({ o = { cap = 1 } }, 489) > R.ObjValue({ o = { ret = 1 } }, 489), "WSG: capture > return")
    check(R.ObjValue({ o = { cap = 1 } }, 2997) < R.ObjValue({ o = { assault = 1 } }, 2997), "Darkspear: flag caps little")
    check(R.ObjValue({ o = { defend = 1 } }, 30) > 3 * R.ObjValue({ o = { assault = 1 } }, 30), "AV: defence >> capture")
    check(R.IsDefender({ o = { defend = 2, assault = 1 } }, 529) and not R.IsDefender({ o = { assault = 3 } }, 529),
        "defender: mostly defending")
    check(R.IsDefender({ o = { ret = 2 } }, 489) and not R.IsDefender({ o = { ret = 2 } }, 529), "defender: WSG returners")

    check(R.MatchWeight(60) == 0.5 and R.MatchWeight(600) == 1 and R.MatchWeight(240) > 0.6, "duration: first minute skipped, quick match still counts")
    check(R.Tag(1100, 1900) == "underdog" and R.Tag(2200, 1300) == "carried" and R.Tag(2400, 2300) == nil, "tags")

    local good = { dur = 900, players = join(team(0, 5, 1000, 0, "a"), team(1, 5, 1000, 0, "b")) }
    check(R.Plausible(good), "plausible: normal match")
    local bad = { dur = 900, players = join(team(0, 5, 1000, 0, "a"), team(1, 5, 1000, 0, "b")) }
    bad.players[1].kb = 200
    check(not R.Plausible(bad, true) and R.Plausible(bad), "plausible: KB beyond enemy deaths only fails the strict check")
    local heal = { dur = 900, players = join(team(0, 5, 1000, 0, "a"), team(1, 5, 1000, 0, "b")) }
    heal.players[1].heal = 5e6
    check(not R.Plausible(heal, true) and R.Plausible(heal), "plausible: impossible healing only fails the strict check")
end

do -- trust in the mock client
    local M, ns = setup()
    local St = ns.Store
    local function game(t, kbBoost)
        local m = { t = t, map = 529, dur = 900, winner = 0, players = join(team(0, 5, 1000, 0, "Ann-"), team(1, 5, 1000, 0, "Bob-")) }
        m.players[1].dmg = 1000 + (kbBoost or 0)
        return m
    end
    check(not St.AddMatch(game(5000), "Stranger"), "trust: sender must have played in the match")
    check(not (BattleScoreDB.peers.Stranger and BattleScoreDB.peers.Stranger.strikes > 0) and not St.Refused(ns.Rating.MatchId(game(5000))),
        "trust: not in the match -> ignored, no strike, not refused")

    -- own record beats a friend's different version of the same game
    St.AddMatch(game(10000), "self")
    local ok, why = St.AddMatch(game(10030, 20000), "Ann-1")
    check(not ok and why == "conflict: foreign" and BattleScoreDB.peers["Ann-1"].strikes == 1, "trust: own record wins, sender struck")
    -- they keep their version and announce it again and again: refused, but never struck twice for it
    for _ = 1, 4 do St.AddMatch(game(10030, 20000), "Ann-1") end
    check(BattleScoreDB.peers["Ann-1"].strikes == 1 and not St.Blocked("Ann-1"), "trust: same refused version, one strike only")
    check(next(BattleScoreDB.refused) ~= nil, "trust: refused id remembered")
    St.AddMatch(game(5000), "Stranger"); St.AddMatch(game(5000), "Stranger")
    check(not (BattleScoreDB.peers.Stranger and BattleScoreDB.peers.Stranger.strikes > 0), "trust: not-in-match never struck")

    -- two friends disagree: the version giving someone the bigger gain goes, the other stays
    local okA = St.AddMatch(game(20000, 30000), "Ann-2")   -- Ann-1 inflated
    local okB, whyB = St.AddMatch(game(20020, 5000), "Bob-3")
    local kept
    for _, m in pairs(BattleScoreDB.matches) do if m.t == 20000 or m.t == 20020 then kept = m end end
    check(okA and okB and kept and kept.t == 20020, "conflict: the higher-gain version is removed, the other kept")
    check(BattleScoreDB.peers["Ann-2"] and BattleScoreDB.peers["Ann-2"].strikes >= 1, "conflict: sender of the removed version struck")
    local ok3, why3 = St.AddMatch(game(20030, 60000), "Ann-4")
    check(not ok3 and why3 == "conflict: higher gain", "conflict: an inflated newcomer is refused")
    -- impossible loses before gain is even looked at
    local imp = game(30000, 0)
    imp.players[1].kb = 200
    St.AddMatch(game(30010, 8000), "Bob-6")
    local ok4, why4 = St.AddMatch(imp, "Ann-7")
    check(not ok4, "conflict: impossible version refused (" .. tostring(why4) .. ")")

    -- the same match read a moment later (DoTs/HoTs still ticking): a confirmation, not a conflict
    local base = game(50000, 10000)
    St.AddMatch(base, "Ann-8")
    local later = game(50015, 10000)
    later.players[1].dmg = later.players[1].dmg + 200    -- ticks after the end (under 3%)
    later.players[6].heal = 15                          -- a HoT tick (under 2% of a typical player)
    local ok5, why5 = St.AddMatch(later, "Bob-9")
    check(not ok5 and why5 == "duplicate (within tolerance)", "tolerance: small damage/healing differences are the same match")
    check(not BattleScoreDB.peers["Bob-9"] or BattleScoreDB.peers["Bob-9"].strikes == 0, "tolerance: no strike for ticks")
    check(BattleScoreDB.alias[later.id] ~= nil, "tolerance: alias remembered")
    local diffKB = game(50030, 10000)
    diffKB.players[2].kb = 7
    local ok6 = St.AddMatch(diffKB, "Bob-10")
    check(ok6 == false, "tolerance: a different killing blow count is a real conflict")

    -- three strikes = blocked, their matches stop counting
    St.Strike("Bob-5", "duration"); St.Strike("Bob-5", "duration"); St.Strike("Bob-5", "kills (x)"); St.Strike("Bob-5", "kills (y)")
    check(BattleScoreDB.peers["Bob-5"].strikes == 2 and not St.Blocked("Bob-5"), "trust: the same kind of problem strikes once")
    St.Strike("Bob-5", "malformed")
    check(St.Blocked("Bob-5") and not St.AddMatch(game(40000), "Bob-5"), "trust: blocked after 3 strikes")
    check(#M.errors == 0, "trust: no errors")
end

-- ---------------------------------------------------------------- BG weights, tiers, tooltip, logging
do
    local R = dofile("BattleScore/Rating.lua")
    check(R.BGScale("av") == 4 and R.BGScale("ab") == 1.5 and R.BGScale("ab") == R.BGScale("di") and R.BGScale("wsg") == 1,
        "bg scale: team size / 10")
    local w, g, tally = R.StatsTotals({ w = 30, g = 50, bg = { av = { w = 10, g = 10 }, wsg = { w = 0, g = 10 } } })
    check(w == 30 and g == 50 and tally.av.g == 10 and tally.wsg.w == 0 and tally.other.w == 20 and tally.other.g == 30,
        "stats totals: per-BG tallies, the rest as other")
    -- decision 38: gap from 50% x team size, evidence = games / (size/10)^2
    check(near(R.TeamRatingBG({ av = { w = 60, g = 100 } }), R.TeamRating(60, 100), 1), "win rate: 60% of 100 AV = 60% of 100 WSG")
    check(R.TeamRatingBG({ av = { w = 180, g = 300 } }) > 2600, "win rate: 60% of 300 AV is excellent")
    check(near(R.TeamRatingBG({ av = { w = 55, g = 100 } }), 1650, 10), "win rate: 55% of 100 AV = 1650")
    check(near(R.TeamRatingBG({ wsg = { w = 17, g = 22 }, av = { w = 4, g = 13 }, di = { w = 0, g = 1 } }), 2200, 10),
        "win rate: 77% WSG with AV losses = 2200 (AV losses only nudge)")
    check(near(R.TeamRating(7, 10), 1774, 10) and near(R.TeamRating(2, 10), 975, 10), "win rate: 7/10 = 1774, 2/10 = 975")
    local av = R.Recalc({ x = { w = 60, g = 100, t = 1, bg = { av = { w = 40, g = 50 }, wsg = { w = 20, g = 50 } } } }, {}, {})
    local ws = R.Recalc({ x = { w = 60, g = 100, t = 1, bg = { av = { w = 20, g = 50 }, wsg = { w = 40, g = 50 } } } }, {}, {})
    check(av.x.pct == ws.x.pct and ws.x.team > av.x.team, "win rate: same %, WSG wins are stronger evidence")
    check(R.Tier(2400) == "S" and R.Tier(2100) == "A" and R.Tier(1800) == "B" and R.Tier(1550) == "C"
        and R.Tier(1300) == "D" and R.Tier(900) == "E", "tiers E..S")
end

do
    package.loaded.wowmock = nil
    local hookFn
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) hookFn = fn end }
    local M, ns = setup({ before = function() Enum.TooltipDataType = { Unit = 2 } end })
    M.unit("mouseover", { name = "Bob", guid = "Player-1-0002", isPlayer = true })
    UnitFullName = function(u) if u == "mouseover" then return "Bob", "Smith" end return "Me", "Surname" end
    BattleScoreDB.stats["Bob-Smith"] = { w = 66, g = 100, t = 1 }
    ns.Store.Recalc()
    local lines = {}
    GameTooltip.GetUnit = function() return "Bob", "mouseover" end
    GameTooltip.AddLine = function(_, s) lines[#lines + 1] = s end
    GameTooltip.Show = function() end
    check(hookFn ~= nil, "tooltip: post-call hook installed")
    if hookFn then hookFn(GameTooltip, { guid = "Player-1-0002" }) end
    local line = lines[1] or ""
    check(line:find("^BattleScore: ") and line:find("66%%") and select(2, line:gsub(" %- ", "")) == 1,
        "tooltip: one line, missing tier left out")
    check(#lines == 1, "tooltip: only one line")

    -- a player with no data: nothing drawn; their data arrives while hovering: line added, no re-hover
    lines = {}
    GameTooltip.IsShown = function() return true end
    M.unit("mouseover", { name = "Cid", guid = "Player-1-0003", isPlayer = true })
    UnitFullName = function(u) if u == "mouseover" then return "Cid", "Moon" end return "Me", "Surname" end
    GameTooltip.GetUnit = function() return "Cid", "mouseover" end
    GameTooltip:GetScript("OnTooltipCleared")(GameTooltip)
    hookFn(GameTooltip, { guid = "Player-1-0003" })
    check(#lines == 0, "tooltip: nothing drawn without data")
    ns.Store.SetStats("Cid-Moon", 30, 40)
    check(#lines == 1 and lines[1]:find("75%%"), "tooltip: late data added while hovering")
    ns.db.tooltip.mode = "wide"
    lines = {}
    GameTooltip:GetScript("OnTooltipCleared")(GameTooltip)
    hookFn(GameTooltip, { guid = "Player-1-0003" })
    check(#lines == 2 and lines[2]:find("Win rate"), "tooltip: wide mode draws two lines")
    local found
    for _, l in ipairs(BattleScoreDB.log) do if l:find("%[tooltip%]") and l:find("Bob%-Smith") then found = true end end
    check(found, "log: tooltip lookup logged to SavedVariables")
    ns.OnError("boom")
    check(BattleScoreDB.log[#BattleScoreDB.log]:find("%[error%] boom"), "log: errors captured")
    TooltipDataProcessor = nil
end

do -- options table, browser rows, bg panel, question mark
    local M, ns = setup()
    local t = ns.Options:Table()
    check(t.args.general and t.args.sync and t.args.sync.args.party and t.args.sync.args.bg, "options: general + sync tabs")
    local function walk(g, found)
        for k, a in pairs(g.args or {}) do
            -- the scanner's minimum score only filters its list; every other slider would be an algorithm knob
            if a.type == "range" and k ~= "smin" then found.range = true end
            if a.args then walk(a, found) end
        end
        return found
    end
    check(not walk(t, {}).range, "options: no algorithm sliders")
    t.args.sync.args.bg.set(nil, true)
    check(ns.db.sync.bg == true, "options: sync box writes the setting")

    BattleScoreDB.stats["Ann-A"] = { w = 8, g = 10, t = 1 }
    BattleScoreDB.stats["Bob-B"] = { w = 2, g = 10, t = 1 }
    ns.Store.Recalc()
    local rows = ns.Browser.Rows("", "all", "final", true)
    check(#rows >= 2 and rows[1].r.final >= rows[#rows].r.final, "browser: rows sorted by score")
    check(#ns.Browser.Rows("ann", "all") == 1, "browser: search")
    check(#ns.Browser.Rows("", "stats") >= 2, "browser: Statistics filter")

    local board = { { name = "Ann-A", faction = 1 }, { name = "Bob-B", faction = 0 }, { name = "New-N", faction = 0 } }
    GetNumBattlefieldScores = function() return #board end
    C_PvP = { GetScoreInfo = function(i) return board[i] end }
    local teams = ns.BGFrame.Summary()
    check(teams[1].known == 1 and teams[0].known == 1 and teams[0].n == 2, "bg panel: team summary")
    check(ns.BGFrame.Text(teams):find("avg") and ns.BGFrame.Text(teams):find("best:"), "bg panel: text, top players labelled")

    local r = { final = 1500, team = 1100, perf = 1900, pct = 0.4, tier = "B", games = 10, pn = 5, tag = "underdog" }
    check(ns.Display.Line(r):find("%?") and not ns.Display.Line(r):find("Underdog"), "tags: shown as a question mark")
    check(#M.errors == 0, "ui: no errors")
end

-- ---------------------------------------------------------------- healers, padding, empty boards, flood limits
do
    local R = dofile("BattleScore/Rating.lua")
    local a = join(team(0, 7, 30000, 1000, "d"), team(0, 3, 6000, 54000, "h"))
    local b = join(team(1, 8, 30000, 1000, "e"), team(1, 2, 6000, 40000, "eh"))
    local sc = R.MatchScores({ dur = 900, players = join(a, b) })
    check(sc.h1.s > 0.8 and sc.h2.s > 0.8 and sc.h3.s > 0.8, "healers: three excellent healers all score high")
    local p = team(0, 10, 30000, 1000, "p")
    p[1].dmg, p[1].kb = 70000, 1
    p[2].dmg, p[2].kb = 18000, 9
    local sc2 = R.MatchScores({ dur = 900, players = join(p, team(1, 10, 30000, 1000, "e")) })
    check(sc2.p2.s > sc2.p1.s, "dps: killing blows beat padded damage")
    local _, w = R.MatchScores({ dur = 900, players = join(team(0, 10, 30000, 1000, "x"), team(1, 2, 3000, 0, "y")) })
    check(w == 0, "empty board: enemy left -> not rated")
    local r = R.Recalc({}, {}, { { t = 1, dur = 900, winner = 0, players = join(team(0, 10, 30000, 1000, "x"), team(1, 2, 3000, 0, "y")) } })
    check(not r.x1 or (r.x1.games or 0) == 0, "empty board: no win counted")
    local _, w2 = R.MatchScores({ dur = 900, players = join(team(0, 10, 30000, 1000, "x"), team(1, 5, 20000, 0, "y")) })
    check(near(w2, 0.5, 0.01), "half-empty board weighs half")
    local big = { dur = 900, players = join(team(0, 10, 30000, 99999999, "x"), team(1, 10, 1, 0, "y")) }
    local sc3 = R.MatchScores(big)
    check(sc3.x1.s <= R.cfg.scoreCap, "score capped")
end

do
    local M, ns = setup()
    local C = ns.Comm
    local before = 0
    for _ in pairs(BattleScoreDB.log) do before = before + 1 end
    C.Receive(C.PREFIX, string.rep("x", C.LIMITS.maxBytes + 1), "GUILD", "Spammer-A")
    local refused
    for _, l in ipairs(BattleScoreDB.log) do if l:find("Spammer%-A") and l:find("too large") then refused = true end end
    check(refused, "flood: oversized message refused")
    local ok = true
    for _ = 1, C.LIMITS.senderMsgs do ok = C.Allow("Spammer-B", 10) and ok end
    check(ok and not C.Allow("Spammer-B", 10), "flood: sender blocked past the message budget")
    M.advance(C.LIMITS.window + 1)
    check(not C.Allow("Spammer-B", 10), "flood: block lasts the session")
    check(C.Allow("Other-C", 10), "flood: other senders unaffected")
    check(#M.errors == 0, "flood: no errors")
end

do -- deaths matter little
    local R = dofile("BattleScore/Rating.lua")
    local a = team(0, 10, 30000, 1000, "p")
    a[1].dmg, a[1].kb, a[1].deaths, a[1].obj = 0, 0, 0, 0       -- AFK
    a[2].dmg, a[2].kb, a[2].deaths = 15000, 1, 0                -- safe at the back
    a[3].dmg, a[3].kb, a[3].deaths = 45000, 5, 9                -- aggressive
    local sc = R.MatchScores({ dur = 900, players = join(a, team(1, 10, 30000, 1000, "e")) })
    check(sc.p1.s < -1, "deaths: AFK with 0 deaths still scores very low")
    check(sc.p3.s > sc.p2.s and sc.p2.s < 0, "deaths: aggressive play beats hiding")
    check(sc.p2.deaths <= R.cfg.deathBonusCap, "deaths: bonus for few deaths is capped")
end

do -- estimates: browser only
    local R = dofile("BattleScore/Rating.lua")
    local r = R.Recalc({ s = { w = 194, g = 237, t = 1 } }, {}, {}).s
    check(r.est and r.tier == "S" and r.perf > 2300, "estimate: 82% over 237 games estimates tier S")
    local M, ns = setup()
    BattleScoreDB.stats["Veteran-Player"] = { w = 194, g = 237, t = 1 }
    ns.Store.Recalc()
    local p = ns.Store.Get("Veteran-Player")
    check(not ns.Display.Line(p):find("~") and not ns.Display.Line(p):find("S|r"), "estimate: not in the tooltip line")
    local _, wide = ns.Display.WideLines(p)
    check(not wide:find("Performance"), "estimate: not in the wide tooltip")
    check(ns.Display.Details(p):find("~%d+ estimated"), "estimate: shown in details (browser, /bscore)")
    check(#M.errors == 0, "estimate: no errors")
end

do -- browser history: per-match rating changes
    local M, ns = setup()
    for i = 1, 3 do
        local m = { t = 1000 * i, map = 529, dur = 900, winner = i == 2 and 1 or 0,
            players = join(team(0, 5, 1000, 0, "Hero-"), team(1, 5, 1000, 0, "Foe-")) }
        m.players[1].dmg, m.players[1].kb = 4000 + i * 100, 6
        ns.Store.AddMatch(m, "self")
    end
    ns.Store.Recalc()
    local h = ns.Browser.History("Hero-1", 10)
    check(#h == 3 and h[1].t == 3000, "history: newest first")
    check(h[3].dTeam > 0 and h[2].dTeam < 0, "history: a win raises the win rate rating, a loss lowers it")
    check(h[3].dPerf > 0, "history: a strong match raises performance")
    local r = ns.Store.Get("Hero-1")
    local sumT, sumP = 0, 0
    for _, e in ipairs(h) do sumT, sumP = sumT + e.dTeam, sumP + e.dPerf end
    check(near(1500 + sumT, r.team, 0.01), "history: win rate changes add up to the current rating")
    local prior = ns.Rating.PerfPrior(1500, 0)
    check(near(prior + sumP, r.perf, 0.01), "history: performance changes add up to the current rating")
    check(ns.Browser.Delta(12.4):find("%+12") and ns.Browser.Delta(-3.6):find("%-4") and ns.Browser.Delta(0.2):find("±0"),
        "history: +/- formatting")
    check(#M.errors == 0, "history: no errors")
end

do -- sync never runs in or right after combat, and is spaced out
    local M, ns = setup()
    local C = ns.Comm
    local ran = {}
    M.setCombat(true)
    M.fire("PLAYER_REGEN_DISABLED")
    for i = 1, 5 do C.Job("t" .. i, function() ran[#ran + 1] = M.now end) end
    M.advance(3)
    check(#ran == 0, "calm: nothing runs in combat")
    M.setCombat(false)
    M.fire("PLAYER_REGEN_ENABLED")
    M.advance(C.CALM - 1)
    check(#ran == 0, "calm: nothing runs in the seconds after combat")
    M.advance(1.2)
    check(#ran >= 1 and #ran < 5, "calm: jobs start after the calm period, not all at once")
    M.advance(2)
    check(#ran == 5, "calm: all jobs done")
    local spaced = true
    for i = 2, #ran do if ran[i] - ran[i - 1] < C.SPACING - 0.01 then spaced = false end end
    check(spaced, "calm: jobs spaced at least " .. C.SPACING .. " s apart")
    for i = 1, C.MAX_JOBS + 5 do C.Job("fill", function() end) end
    check(C.Pending() == C.MAX_JOBS, "calm: queue capped")
    check(#M.errors == 0, "calm: no errors")
end

do -- browser history when the matches are already inside the player's Statistics
    local M, ns = setup()
    for i = 1, 2 do
        local m = { t = 1000 * i, map = 529, dur = 900, winner = i == 1 and 0 or 1,
            players = join(team(0, 5, 1000 + i * 50, 0, "Ath-"), team(1, 5, 1000, 0, "Foe-")) }
        ns.Store.AddMatch(m, "self")
    end
    BattleScoreDB.stats["Ath-1"] = { w = 26, g = 34, t = 5000, bg = { ab = { w = 12, g = 12 } } }
    ns.Store.Recalc()
    local h = ns.Browser.History("Ath-1", 10)
    check(h[2].inStats and h[2].dTeam > 0, "history: a won match inside Statistics shows its + share")
    check(h[1].inStats and h[1].dTeam < 0, "history: a lost match inside Statistics shows its - share")
    check(#M.errors == 0, "history (stats): no errors")
end

do -- browser ordering and pages
    local M, ns = setup()
    local B = ns.Browser
    for i = 1, 250 do BattleScoreDB.stats[string.format("P%03d-X", i)] = { w = i % 10, g = 10, t = 1000 + i } end
    ns.Store.Recalc()
    local rows = B.Rows("", "all") -- default: most recently seen first
    check(rows[1].key == "Me-Surname" and rows[1].me, "browser: you are always on top")
    check(rows[2].key == "P250-X" and rows[3].key == "P249-X", "browser: default order is most recent first")
    local byScore = B.Rows("", "all", "final", false)
    check(byScore[1].me and byScore[2].r.final <= byScore[3].r.final, "browser: column sort keeps you on top")
    local p1, page, pages = B.Page(rows, 1)
    check(pages == 3 and #p1 == B.PAGE_SIZE + 1 and p1[1].me, "browser: 100 per page, you repeat on every page")
    local p3, page3 = B.Page(rows, 3)
    check(page3 == 3 and #p3 == 1 + 50 and p3[1].me and p3[2].key ~= p1[2].key, "browser: last page")
    local _, clamp = B.Page(rows, 99)
    check(clamp == 3, "browser: page number clamped")
    check(#M.errors == 0, "browser pages: no errors")
end

do -- conflict: a flipped winner in the sender's favour loses
    local M, ns = setup()
    local St = ns.Store
    local function game(t, winner)
        return { t = t, map = 489, dur = 900, winner = winner, players = join(team(0, 5, 1000, 0, "Ann-"), team(1, 5, 1000, 0, "Bob-")) }
    end
    St.AddMatch(game(70000, 0), "Ann-1")          -- Ann's team (0) won
    local ok, why = St.AddMatch(game(70010, 1), "Bob-2") -- Bob claims his team (1) won
    check(not ok and (why == "conflict: tie" or why == "conflict: higher gain"),
        "conflict: competing winner claims -> the version we had stays")
    check(#M.errors == 0, "conflict flip: no errors")
end

do -- level brackets: checks scale with the match, not fixed numbers
    local M, ns = setup()
    local St, R = ns.Store, ns.Rating
    -- level 10-19 bracket: everyone does ~2k damage
    local low = { t = 1, map = 489, dur = 900, winner = 0, players = join(team(0, 10, 2000, 300, "a"), team(1, 10, 2000, 300, "b")) }
    local edited = { t = 2, map = 489, dur = 900, winner = 0, players = join(team(0, 10, 2000, 300, "a"), team(1, 10, 2000, 300, "b")) }
    edited.players[1].dmg = 4500 -- +2500: more than a whole extra player's damage in this bracket
    check(not St.NearlySame(low, edited), "bracket: +2.5k damage at low level is a real difference")
    local lowHeal = { t = 3, dur = 900, players = join(team(0, 10, 2000, 300, "a"), team(1, 10, 2000, 300, "b")) }
    lowHeal.players[1].heal = 90000
    check(not R.Plausible(lowHeal, true), "bracket: 90k healing in a 2k-damage match is inconsistent")
    -- max level: everyone does ~300k damage; a few thousand of ticks after the end is still the same match
    local high = { t = 4, map = 489, dur = 900, winner = 0, players = join(team(0, 10, 300000, 20000, "a"), team(1, 10, 300000, 20000, "b")) }
    local ticked = { t = 5, map = 489, dur = 900, winner = 0, players = join(team(0, 10, 300000, 20000, "a"), team(1, 10, 300000, 20000, "b")) }
    ticked.players[1].dmg, ticked.players[3].heal = 306000, 25000
    check(St.NearlySame(high, ticked), "bracket: a few thousand of ticks at max level is the same match")
    check(R.Plausible(high), "bracket: a normal max-level match is plausible")
    check(#M.errors == 0, "bracket: no errors")
end

do -- real board (WSG 10v10, 15 Dec): 115 killing blows vs 95 visible deaths because leavers take their deaths along
    local R = dofile("BattleScore/Rating.lua")
    local a, b = team(0, 10, 30000, 1000, "a"), team(1, 10, 30000, 1000, "b")
    for i, p in ipairs(a) do p.kb, p.deaths = i <= 2 and 6 or 4, i <= 5 and 10 or 9 end   -- 44 KB, 95 deaths
    for i, p in ipairs(b) do p.kb, p.deaths = i <= 5 and 12 or 11, i <= 8 and 5 or 4 end  -- 115 KB, 48 deaths
    check(R.Plausible({ dur = 1200, players = join(a, b) }, true), "plausible: real board with leavers (115 KB vs 95 deaths)")
end

do -- a 2-hour AV: players rotated, the board no longer adds up, but with no conflict it is accepted
    local M, ns = setup()
    local St = ns.Store
    local av = { t = 90000, map = 30, dur = 7200, winner = 0,
        players = join(team(0, 40, 80000, 5000, "Ann-"), team(1, 40, 60000, 5000, "Bob-")) }
    for _, p in ipairs(av.players) do if p.team == 0 then p.kb = 9 end end -- 360 KBs vs 120 visible enemy deaths
    check(not ns.Rating.Plausible(av, true), "long AV: board doesn't add up (rotation)")
    local ok, why = St.AddMatch(av, "Ann-1")
    check(ok, "long AV: shared match accepted when there is no conflict (" .. tostring(why) .. ")")
    check(not BattleScoreDB.peers["Ann-1"] or BattleScoreDB.peers["Ann-1"].strikes == 0, "long AV: no strike")
    -- a conflicting version that does add up wins over the one that doesn't
    local clean = { t = 90020, map = 30, dur = 7200, winner = 0,
        players = join(team(0, 40, 80000, 5000, "Ann-"), team(1, 40, 60000, 5000, "Bob-")) }
    for _, p in ipairs(clean.players) do if p.team == 0 then p.kb = 3 end end
    local ok2 = St.AddMatch(clean, "Bob-2")
    check(ok2 and ns.Store.MatchCount() == 1, "long AV: in a conflict the inconsistent version is the one dropped")
    check(#M.errors == 0, "long AV: no errors")
end

do -- character and inspect window labels
    local M, ns = setup({ before = function()
        _G.PaperDollFrame = CreateFrame("Frame", "PaperDollFrame", UIParent)
        _G.CharacterModelScene = CreateFrame("Frame", "CharacterModelScene", _G.PaperDollFrame)
    end })
    _G.InspectFrame = CreateFrame("Frame", "InspectFrame", UIParent)
    _G.InspectPaperDollFrame = CreateFrame("Frame", "InspectPaperDollFrame", _G.InspectFrame)
    _G.InspectModelFrame = CreateFrame("Frame", "InspectModelFrame", _G.InspectPaperDollFrame)
    M.fire("ADDON_LOADED", "Blizzard_InspectUI")
    M.unit("target", { name = "Bob", guid = "Player-1-0002", isPlayer = true })
    UnitFullName = function(u) if u == "target" then return "Bob", "Smith" end return "Me", "Surname" end
    BattleScoreDB.stats["Bob-Smith"] = { w = 66, g = 100, t = 1 }
    ns.Store.Recalc()
    _G.InspectFrame.unit = "target"
    M.fire("INSPECT_READY", "Player-1-0002")
    local found
    for _, l in ipairs(BattleScoreDB.log) do if l:find("label target key=Bob%-Smith %-> score") then found = true end end
    check(found, "inspect: label filled for the inspected player")
    local created
    for _, l in ipairs(BattleScoreDB.log) do if l:find("inspect label created") then created = true end end
    check(created, "inspect: label created on the inspect window")
    check(#M.errors == 0, "labels: no errors")
    _G.PaperDollFrame, _G.CharacterModelScene, _G.InspectFrame, _G.InspectPaperDollFrame, _G.InspectModelFrame = nil, nil, nil, nil, nil
end

do -- few games show the record, not a percentage
    local M, ns = setup()
    local D = ns.Display
    check(D.WinText({ pct = 0, wins = 0, games = 2 }) == "0/2", "win text: 0/2 under 10 games")
    check(D.WinText({ pct = 0.66, wins = 66, games = 100 }) == "66%", "win text: percentage from 10 games")
    check(D.Line({ final = 1478, team = 1468, perf = 1487, pct = 0, wins = 0, games = 2, est = true, tier = "D" }):find("0/2"),
        "win text: used in the tooltip line")
    check(#M.errors == 0, "win text: no errors")
end

do -- scanner: off does nothing; on notes nearby players, asks one per step, skips fresh/retried, lists by minimum
    local M, ns = setup()
    local Sc = ns.Scanner
    local asked = {}
    ns.Stats.Request = function(unit) asked[#asked + 1] = unit end
    local names = { nameplate1 = { "Bob", "Smith" }, nameplate2 = { "Cid", "Moon" }, nameplate3 = { "Dan", "Low" } }
    UnitFullName = function(u) local n = names[u]; if n then return n[1], n[2] end return "Me", "Surname" end
    for i = 1, 3 do M.unit("nameplate" .. i, { name = names["nameplate" .. i][1], guid = "Player-1-01" .. i, isPlayer = true }) end
    check(Sc.Step() == nil and #asked == 0, "scanner: off asks nobody")
    ns.db.scan.on = true -- switched on without the ticker, so the test drives the steps
    BattleScoreDB.stats["Bob-Smith"] = { w = 70, g = 100, t = time(), bg = { wsg = { w = 70, g = 100 } } }
    ns.Store.Recalc()
    check(Sc.Step() == "Cid-Moon" and #asked == 1, "scanner: skips fresh Statistics, asks one player")
    check(Sc.Step() == "Dan-Low", "scanner: next step asks the next player")
    check(Sc.Step() == nil, "scanner: no one asked again within the retry time")
    M.advance(Sc.RETRY + 1)
    check(Sc.Step() == "Cid-Moon", "scanner: retried after the retry time")
    M.setCombat(true)
    M.advance(Sc.RETRY + 1)
    check(Sc.Step() == nil, "scanner: nothing in combat")
    M.setCombat(false)
    check(Sc.seen["Bob-Smith"] and Sc.seen["Cid-Moon"] and Sc.seen["Dan-Low"], "scanner: everyone nearby noted")
    ns.Store.SetStats("Cid-Moon", 40, 100)
    local found = Sc.Found()
    check(#found == 1 and found[1].key == "Bob-Smith", "scanner: lists only players at or above the minimum")
    ns.Config:Set({ "scan", "min" }, 1000)
    found = Sc.Found()
    check(#found == 2 and found[1].key == "Bob-Smith", "scanner: lower minimum lists more, best first")
    ns.db.scan.on = false
    check(#M.errors == 0, "scanner: no errors")
end

do -- scanner: friendly nameplates switched on when scanning starts, never switched back; waits out combat
    local M, ns = setup()
    local cv, sets = { nameplateShowFriends = "0" }, 0
    GetCVar = function(k) return cv[k] end
    SetCVar = function(k, v) cv[k] = tostring(v); sets = sets + 1 end
    ns.Scanner.SetOn(true)
    check(cv.nameplateShowFriends == "1", "plates: friendly nameplates on while scanning")
    ns.Scanner.SetOn(false)
    check(cv.nameplateShowFriends == "1" and sets == 1, "plates: left on when stopped")
    ns.Scanner.SetOn(true); ns.Scanner.SetOn(false)
    check(sets == 1, "plates: already on is not touched")
    cv.nameplateShowFriends = "0"
    M.setCombat(true)
    ns.Scanner.SetOn(true)
    check(cv.nameplateShowFriends == "0", "plates: no change in combat")
    M.setCombat(false)
    M.fire("PLAYER_REGEN_ENABLED")
    check(cv.nameplateShowFriends == "1", "plates: switched on after combat")
    ns.Scanner.SetOn(false)
    GetCVar, SetCVar = nil, nil
    check(#M.errors == 0, "plates: no errors")
end

do -- minimap button clicks: left browser, right scanner on/off (+ window), shift options, shift-right hides
    local M, ns = setup()
    M.advance(1)
    local b = ns.MinimapButton
    check(b ~= nil, "minimap: button built")
    if b then
        local click = b:GetScript("OnClick")
        local opened, browsed = 0, 0
        ns.Options.Open = function() opened = opened + 1 end
        ns.Browser.Toggle = function() browsed = browsed + 1 end
        ns.Scanner.Toggle = function() end
        M.shift = false
        click(b, "LeftButton"); check(browsed == 1, "minimap: left-click opens the browser")
        click(b, "RightButton"); check(ns.db.scan.on == true, "minimap: right-click starts the scanner")
        click(b, "RightButton"); check(ns.db.scan.on == false, "minimap: right-click again stops it")
        M.shift = true
        click(b, "LeftButton"); check(opened == 1, "minimap: shift-click opens options")
        click(b, "RightButton"); check(ns.db.minimap.shown == false, "minimap: shift-right-click hides the button")
        M.shift = false
    end
    check(#M.errors == 0, "minimap: no errors")
end

do -- scanner window: closing stops the scan, minimizing keeps it and a new find brings the window back
    local M, ns = setup()
    local Sc = ns.Scanner
    ns.Stats.Request = function() end
    UnitFullName = function(u) if u == "nameplate1" then return "Bob", "Smith" end return "Me", "Surname" end
    M.unit("nameplate1", { name = "Bob", guid = "Player-1-0201", isPlayer = true })
    Sc.SetOn(true)
    Sc:Toggle()
    local f = Sc.frame
    check(f and f:IsShown(), "scanner window: opens")
    f:Hide()
    check(ns.db.scan.on == false, "scanner window: closing stops the scan")
    Sc.SetOn(true); Sc:Toggle()
    Sc:Minimize()
    check(not f:IsShown() and ns.db.scan.on == true, "scanner window: minimize hides it and keeps scanning")
    ns.db.scan.on = true
    Sc.Step()
    ns.Store.SetStats("Bob-Smith", 80, 100) -- the scan's answer arrives: Bob is good
    check(f:IsShown() and not Sc.minimized, "scanner window: a new find brings it back")
    Sc:Minimize()
    ns.Store.SetStats("Bob-Smith", 81, 101)
    check(not f:IsShown(), "scanner window: the same player doesn't bring it back again")
    ns.db.scan.on = false
    check(#M.errors == 0, "scanner window: no errors")
end

do -- scanner reads share one recompute; hover reads recompute at once
    local M, ns = setup()
    local St, n = ns.Store, 0
    ns:On("ID_UPDATED", function() n = n + 1 end)
    St.SetStats("A-One", 5, 10, nil, true); St.SetStats("B-Two", 6, 10, nil, true); St.SetStats("C-Three", 7, 10, nil, true)
    check(n == 0, "batch: scanner reads wait")
    M.advance(St.BATCH + 0.1)
    check(n == 1 and St.Get("C-Three") ~= nil, "batch: one recompute for three reads")
    St.SetStats("D-Four", 8, 10)
    check(n == 2, "batch: a hover read recomputes at once")
    check(#M.errors == 0, "batch: no errors")
end

do -- scanner: cached finds reopen a minimized window; minimap right-click restores then stops; instances stop it
    local M, ns = setup()
    local Sc = ns.Scanner
    ns.Stats.Request = function() end
    UnitFullName = function(u) if u == "nameplate1" then return "Eve", "Star" end return "Me", "Surname" end
    BattleScoreDB.stats["Eve-Star"] = { w = 90, g = 100, t = time(), bg = { wsg = { w = 90, g = 100 } } }
    ns.Store.Recalc()
    Sc.Click()
    check(ns.db.scan.on and Sc.frame:IsShown(), "scanner: right-click starts and shows")
    Sc:Minimize()
    M.unit("nameplate1", { name = "Eve", guid = "Player-1-0301", isPlayer = true })
    Sc.Step()
    check(Sc.frame:IsShown(), "scanner: a cached good player reopens the minimized window")
    Sc:Minimize()
    Sc.Click()
    check(ns.db.scan.on and Sc.frame:IsShown() and not Sc.minimized, "scanner: right-click while minimized shows it")
    Sc.Click()
    check(not ns.db.scan.on and not Sc.frame:IsShown(), "scanner: right-click again stops it")
    Sc.Click()
    IsInInstance = function() return true, "pvp" end
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    check(ns.db.scan.on, "scanner: keeps running in a battleground")
    Sc.Stop()
    IsInInstance = function() return true, "arena" end
    Sc.Click()
    check(not ns.db.scan.on, "scanner: can't start inside an arena")
    IsInInstance = function() return true, "pvp" end
    Sc.Click()
    check(ns.db.scan.on, "scanner: starts inside a battleground")
    Sc.Stop()
    IsInInstance = function() return true, "party" end
    Sc.Click()
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    check(not ns.db.scan.on, "scanner: a dungeon stops it")
    -- inside one battleground each player is read once; outside, a read with no per-BG numbers may be repeated
    IsInInstance = function() return true, "pvp" end
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    M.advance(2)
    local asked = 0
    ns.Stats.Request = function() asked = asked + 1; return true end
    UnitFullName = function(u) if u == "nameplate1" then return "Zed", "Zero" end return "Me", "Surname" end
    M.unit("nameplate1", { name = "Zed", guid = "Player-1-0309", isPlayer = true })
    BattleScoreDB.stats["Zed-Zero"] = { w = 0, g = 0, t = time() }
    Sc.SetOn(true)
    Sc.Step()
    check(asked == 0, "scanner: read in this battleground, not again")
    IsInInstance = function() return false, "none" end
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    M.advance(Sc.RETRY + 1)
    Sc.SetOn(true)
    Sc.Step()
    check(asked >= 1, "scanner: outside the battleground it can be read again")
    Sc.Stop()
    IsInInstance = function() return false, "none" end
    check(#M.errors == 0, "scanner: no errors")
end

do -- scanner rows: the name area is a secure /targetexact button, kept unchanged in combat
    local M, ns = setup()
    local Sc = ns.Scanner
    local row = CreateFrame("Button")
    local attrs = {}
    local real = CreateFrame
    CreateFrame = function(...)
        local f = real(...)
        local tpl = select(4, ...)
        if tpl == "SecureActionButtonTemplate" then f.SetAttribute = function(_, k, v) attrs[k] = v end end
        return f
    end
    local r = { final = 2000, games = 50, wins = 30, pct = 0.6, team = 2000, perf = 2000, pn = 0 }
    Sc:InitRow(row, { key = "Bob-Smith", r = r, t = time() })
    check(attrs.type1 == "macro" and attrs.macrotext1 == "/targetexact Bob Smith", "scanner row: click targets the player")
    M.setCombat(true)
    Sc:InitRow(row, { key = "Cid-Moon", r = r, t = time() })
    check(attrs.macrotext1 == "/targetexact Bob Smith", "scanner row: no secure changes in combat")
    M.setCombat(false)
    Sc:InitRow(row, { key = "Cid-Moon", r = r, t = time() })
    check(attrs.macrotext1 == "/targetexact Cid Moon", "scanner row: updated after combat")
    CreateFrame = real
    check(#M.errors == 0, "scanner row: no errors")
end

do -- scanner still on after a reload: carries on minimized, first right-click shows it
    local M, ns = setup({ db = { profile = { scan = { on = true, min = 1800 } } } })
    local Sc = ns.Scanner
    check(ns.db.scan.on and Sc.minimized, "scanner reload: on and minimized")
    Sc.Click()
    check(ns.db.scan.on and Sc.frame and Sc.frame:IsShown(), "scanner reload: first right-click shows it, still on")
    ns.db.scan.on = false
    check(#M.errors == 0, "scanner reload: no errors")
end

do -- scanner list: players not seen for a while drop off; a group member inside an instance drops off at once
    local M, ns = setup()
    local Sc = ns.Scanner
    ns.Stats.Request = function() end
    ns.db.scan.on = true
    local saved = { IsInGroup, UnitIsVisible, UnitPosition }
    local names = { nameplate1 = { "Bob", "Smith" }, party1 = { "Pal", "Mate" } }
    UnitFullName = function(u) local n = names[u]; if n then return n[1], n[2] end return "Me", "Surname" end
    IsInGroup = function() return true end
    UnitIsVisible = function() return true end
    local pos = { party1 = { 1, 2, 0, 0 } }
    UnitPosition = function(u) local p = pos[u]; if p then return p[1], p[2], p[3], p[4] end end
    BattleScoreDB.stats["Bob-Smith"] = { w = 80, g = 100, t = time(), bg = { wsg = { w = 80, g = 100 } } }
    BattleScoreDB.stats["Pal-Mate"] = { w = 80, g = 100, t = time(), bg = { wsg = { w = 80, g = 100 } } }
    ns.Store.Recalc()
    M.unit("nameplate1", { name = "Bob", guid = "Player-1-0401", isPlayer = true })
    M.unit("party1", { name = "Pal", guid = "Player-1-0402", isPlayer = true })
    Sc.Step()
    check(#Sc.Found() == 2, "scanner list: nearby player and group member listed")
    pos.party1 = nil
    Sc.Step()
    check(#Sc.Found() == 1 and Sc.Found()[1].key == "Bob-Smith", "scanner list: group member in an instance drops off")
    M.units.nameplate1 = nil
    M.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    M.advance(Sc.STALE + 1)
    check(#Sc.Found() == 0, "scanner list: not seen for a while drops off")
    ns.db.scan.on = false
    IsInGroup, UnitIsVisible, UnitPosition = saved[1], saved[2], saved[3]
    check(#M.errors == 0, "scanner list: no errors")
end

do -- scanner rows: per-battleground records from Statistics
    local M, ns = setup()
    BattleScoreDB.stats["Bob-Smith"] = { w = 21, g = 36, t = 1, bg = { wsg = { w = 17, g = 22 }, av = { w = 4, g = 13 }, di = { w = 0, g = 1 } } }
    local line = ns.Scanner.BGLine("Bob-Smith"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    check(line == "WSG 17/22   DI 0/1   AV 4/13", "scanner bg line: WSG, AB, DI, AV order, only played ones")
    check(ns.Scanner.BGLine("Nobody-Here") == nil, "scanner bg line: nothing without Statistics")
    check(#M.errors == 0, "scanner bg line: no errors")
end

do -- class saved with Statistics: players known only from Statistics get class colours
    local M, ns = setup()
    ns.Store.SetStats("Bob-Smith", 5, 10)
    ns.Store.SetClass("Bob-Smith", "HUNTER")
    ns.Store.Recalc()
    check(ns.Store.Get("Bob-Smith").class == "HUNTER", "class: kept with Statistics")
    ns.Store.SetStats("Bob-Smith", 6, 11)
    check(BattleScoreDB.stats["Bob-Smith"].class == "HUNTER" and ns.Store.Get("Bob-Smith").class == "HUNTER", "class: survives a new read")
    check(#M.errors == 0, "class: no errors")
end

do -- player browser: the detail panel shows the per-battleground records
    local M, ns = setup()
    BattleScoreDB.stats["Bob-Smith"] = { w = 21, g = 36, t = 1, bg = { wsg = { w = 17, g = 22 }, av = { w = 4, g = 13 } } }
    ns.Store.Recalc()
    local shown
    ns.Browser.detail = { SetText = function(_, s) shown = s end }
    ns.Browser:Select({ key = "Bob-Smith", r = ns.Store.Get("Bob-Smith") })
    local plain = (shown or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    check(plain:find("Warsong Gulch", 1, true) and plain:find("17 / 22", 1, true) and plain:find("77%", 1, true)
        and plain:find("Alterac Valley", 1, true) and plain:find("(40v40)", 1, true), "browser: per-battleground details")
    check(#M.errors == 0, "browser bg line: no errors")
end

do -- names: "Name Surname" (space, as some clients send it) and "Name-Surname" are one player
    local M, ns = setup()
    local N = ns.Util.NormName
    check(N("Athrana Starcaller") == "Athrana-Starcaller" and N("Athrana-Starcaller") == "Athrana-Starcaller"
        and N(" Bob ") == "Bob" and N("Лешим Лешим") == "Лешим-Лешим" and N(nil) == nil, "names: one spelling")
    C_FriendList = { GetFriendInfo = function(n) return n:find("^Friend") and { name = n } or nil end,
        GetNumFriends = function() return 0 end }
    ns.db.sync.friends = true
    -- our own guild message, delivered with the space-form sender, is ignored
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "guild", ids = { "x:1" } }), "GUILD", "Me Surname")
    M.advance(1)
    check(#M.comm.sent == 0, "names: own message with a space-form sender ignored")
    -- a match whose players are spelled with spaces is stored under the dash spelling
    local m = { t = time() - 100, map = 1, dur = 900, winner = 0, players = join(team(0, 5, 900, 0, "n"), team(1, 5, 500, 0, "o")) }
    m.players[2].key, m.players[7].key = "Friend Bee", "Ann Smith"
    local spelled = ns.Rating.MatchId(m)
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = m }), "WHISPER", "Friend Bee")
    M.advance(6)
    local id = next(BattleScoreDB.matches)
    local s = id and BattleScoreDB.matches[id]
    check(s and s.src == "Friend-Bee" and s.players[2].key == "Friend-Bee" and ns.Store.Get("Ann-Smith")
        and not ns.Store.Get("Ann Smith") and BattleScoreDB.peers["Friend-Bee"], "names: shared match respelled")
    -- announced again under the old spelling: not asked for twice
    M.comm.sent = {}
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "have", ch = "friends", ids = { spelled } }), "WHISPER", "Friend Bee")
    M.advance(1)
    check(BattleScoreDB.alias[spelled] == id and #M.comm.sent == 0, "names: old-spelling id not wanted again")
    check(#M.errors == 0, "names: no errors")
end

do -- v2 -> v3 migration respells stored players
    local m = { t = 1000, map = 1, dur = 900, winner = 0, src = "Ann Smith", seen = { ["Ann Smith"] = true },
        players = join(team(0, 5, 900, 0, "n"), team(1, 5, 500, 0, "o")) }
    m.players[1].key = "Ann Smith"
    local M = setup({ before = function() end, db = { profile = {}, schema = 2, stats = { ["Ann Smith"] = { w = 1, g = 2, t = 0 } },
        matches = { ["old:id"] = m }, peers = { ["Ann Smith"] = { strikes = 1, day = 0, count = 0 } } } })
    local id, s = next(BattleScoreDB.matches)
    check(BattleScoreDB.schema == 4 and s.players[1].key == "Ann-Smith" and s.src == "Ann-Smith" and s.seen["Ann-Smith"]
        and BattleScoreDB.alias["old:id"] == id and BattleScoreDB.stats["Ann-Smith"] and not BattleScoreDB.stats["Ann Smith"]
        and BattleScoreDB.peers["Ann-Smith"].strikes == 1, "migration v2->v3: names respelled, nothing lost")
    check(#M.errors == 0, "migration v3: no errors")
end

do -- Statistics reads: hovering the same player again within a minute doesn't re-read; recompute is batched
    local M, ns = setup()
    local calls, recalcs = 0, 0
    SetAchievementComparisonUnit = function() calls = calls + 1 end
    ClearAchievementComparisonUnit = function() end
    GetComparisonStatistic = function() return "--" end
    M.unit("mouseover", { name = "Chad", guid = "Player-1-0501", isPlayer = true })
    UnitFullName = function(u) if u == "mouseover" then return "Chad", "Guard" end return "Me", "Surname" end
    local realRecalc = ns.Store.Recalc
    ns.Store.Recalc = function() recalcs = recalcs + 1; realRecalc() end
    ns.Stats.Request("mouseover", "mouseover")
    M.fire("INSPECT_ACHIEVEMENT_READY", "Player-1-0501")
    check(calls == 1 and recalcs == 0 and BattleScoreDB.stats["Chad-Guard"], "stats: read stored, recompute not immediate")
    M.advance(ns.Store.BATCH + 1)
    check(recalcs == 1, "stats: one batched recompute")
    M.advance(10)
    ns.Stats.Request("mouseover", "mouseover")
    check(calls == 1, "stats: hovered again within a minute, not re-read")
    M.advance(ns.Stats.RETRY)
    ns.Stats.Request("mouseover", "mouseover")
    check(calls == 2, "stats: a 0/0 read outside a battleground is re-read after a minute")
    ns.Store.Recalc = realRecalc
    SetAchievementComparisonUnit, ClearAchievementComparisonUnit, GetComparisonStatistic = nil, nil, nil
    check(#M.errors == 0, "stats reads: no errors")
end

do -- battleground panel: off by default; installs that had it on are switched off once, then the option rules
    local M, ns = setup()
    check(ns.db.bgframe.enabled == false, "bg panel: off on a fresh install")
    local M2, ns2 = setup({ db = { profile = { bgframe = { enabled = true, point = "TOP", x = 0, y = -140 } } } })
    check(ns2.db.bgframe.enabled == false and ns2.db.bgframe.offOnce, "bg panel: switched off once for older installs")
    local M3, ns3 = setup({ db = { profile = { bgframe = { enabled = true, offOnce = true, point = "TOP", x = 0, y = -140 } } } })
    check(ns3.db.bgframe.enabled == true, "bg panel: ticking it on sticks")
    check(#M.errors + #M2.errors + #M3.errors == 0, "bg panel default: no errors")
end

do -- enemy faction: score is match performance only (their Statistics can't be read)
    local R = dofile("BattleScore/Rating.lua")
    local m = { t = 100, map = 1, dur = 900, winner = 1, players = join(team(0, 5, 900, 0, "h"), team(1, 5, 300, 0, "a")) }
    local both = R.Recalc({}, {}, { m }, 0)
    local h, a = both.h1, both.a1
    check(h.perfOnly and h.final == h.perf, "enemy: final = performance")
    check(not a.perfOnly and a.final == R.Final(a.team, a.perf), "enemy: own side unchanged")
    local withStats = R.Recalc({ h1 = { w = 5, g = 10, t = 0 } }, {}, { m }, 0)
    check(not withStats.h1.perfOnly, "enemy: Statistics known (switched faction?) -> normal score")
    check(not R.Recalc({}, {}, { m }).h1.perfOnly, "enemy: unknown faction -> normal score")
end

do -- browser: details follow the hovered row once the cursor settles; fast scrolling loads nothing
    local M, ns = setup()
    local B = ns.Browser
    B.frame = { IsShown = function() return true end }
    local shown = {}
    B.detail = { SetText = function(_, s) shown[#shown + 1] = s end }
    BattleScoreDB.stats["Ann-A"] = { w = 5, g = 10, t = 1 }
    BattleScoreDB.stats["Bob-B"] = { w = 2, g = 10, t = 1 }
    ns.Store.Recalc()
    local ann, bob = { key = "Ann-A", r = ns.Store.Get("Ann-A") }, { key = "Bob-B", r = ns.Store.Get("Bob-B") }
    B:Hover(ann); M.advance(0.1); B:Hover(bob); M.advance(0.1); B:Hover(ann); M.advance(0.1); B:Hover(bob)
    check(#shown == 0, "hover: nothing loaded while moving")
    M.advance(B.HOVER_DELAY + 0.1)
    check(#shown == 1 and shown[1]:find("Bob B", 1, true), "hover: settled row loaded once")
    B:Hover(bob); M.advance(1)
    check(#shown == 1, "hover: same player not reloaded")
    B:Hover(ann); B:Hover(nil); M.advance(1)
    check(#shown == 1, "hover: leaving the list cancels")
    B:Select(ann)
    check(#shown == 2 and shown[2]:find("Ann A", 1, true), "hover: click shows at once")
    check(ns.Util.ShowName("Athrana-Starcaller") == "Athrana Starcaller" and ns.Util.ShowName("Bob") == "Bob", "names: shown with a space")
    check(#B.Rows("ann a", "all") == 1, "names: search with a space finds the player")
    check(#M.errors == 0, "hover: no errors")
end

do -- v3 -> v4: friends struck by the old name bug are forgiven; real strikes stay
    local M = setup({ db = { profile = {}, schema = 3, matches = {}, refused = { ["a:1"] = time() },
        peers = { ["Athrana-Starcaller"] = { strikes = 3, last = "not in the match", day = 0, count = 0 },
                  ["Cheat-Er"] = { strikes = 3, last = "implausible", day = 0, count = 0 } } } })
    local d = BattleScoreDB
    check(d.schema == 4 and d.peers["Athrana-Starcaller"].strikes == 0, "migration v4: name-bug strikes forgiven")
    check(d.peers["Cheat-Er"].strikes == 3 and next(d.refused) == nil, "migration v4: real strikes kept, refused list cleared")
    check(#M.errors == 0, "migration v4: no errors")
end

do -- a sender whose name arrives as "Name Surname" is found in their own match ("Name-Surname"): no strike
    local M, ns = setup()
    ns.db.sync.friends = true
    C_FriendList = { GetFriendInfo = function(n) return n:find("^Friend") and { name = n } or nil end, GetNumFriends = function() return 0 end }
    local m = { t = time() - 100, map = 1, dur = 900, winner = 0, players = join(team(0, 5, 900, 0, "n"), team(1, 5, 500, 0, "o")) }
    m.players[3].key = "Friend-Dash"
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "match", ch = "friends", m = m }), "WHISPER", "Friend Dash")
    M.advance(6)
    check(ns.Store.MatchCount() == 1 and (BattleScoreDB.peers["Friend-Dash"].strikes or 0) == 0, "names: space-form sender, dash-form key: accepted")
    check(#M.errors == 0, "names sender: no errors")
end

do -- shared Statistics: anyone's, our own read wins, shared entries are still read for real
    local M, ns = setup()
    local St, d = ns.Store, BattleScoreDB
    ns.db.sync.friends = true
    C_FriendList = { GetFriendInfo = function(n) return n:find("^Friend") and { name = n } or nil end, GetNumFriends = function() return 0 end }
    d.stats["Own-Read"] = { w = 10, g = 20, t = time() - 50 }
    local s = {
        { k = "Wut Faces", w = 300, g = 400, t = time() - 100, bg = { wsg = { w = 100, g = 120 }, av = { w = 50, g = 90 } } },
        { k = "Own-Read", w = 99, g = 100, t = time() },                      -- we read them ourselves: ignored
        { k = "Bad-One", w = 5, g = 3, t = time() },                          -- more wins than games
        { k = "Bad-Two", w = 1, g = 3, t = time(), bg = { wsg = { w = 1, g = 9 } } }, -- a BG with more games than the total
        { k = "Old-One", w = 1, g = 3, t = time() - 40 * 86400 },            -- older than a month
        { k = "Me Surname", w = 1, g = 3, t = time() },                       -- about us
    }
    M.deliver(ns.Comm.PREFIX, ns.Comm.Encode({ v = 1, op = "stats", ch = "friends", s = s }), "WHISPER", "Friend Ann")
    M.advance(7)
    local w = d.stats["Wut-Faces"]
    check(w and w.g == 400 and w.src == "Friend-Ann" and w.bg.wsg.g == 120, "shared stats: stored under the dash spelling")
    check(d.stats["Own-Read"].g == 20 and not d.stats["Own-Read"].src, "shared stats: our own read wins")
    check(not d.stats["Bad-One"] and not d.stats["Bad-Two"] and not d.stats["Old-One"], "shared stats: bad and old entries refused")
    check(d.stats["Me-Surname"] == nil or not d.stats["Me-Surname"].src, "shared stats: nothing about us")
    local r = St.Get("Wut-Faces")
    check(r and r.games == 400 and r.sharedBy == "Friend-Ann" and ns.Display.Details(r):find("shared by Friend Ann", 1, true),
        "shared stats: counted and marked as shared")
    check(not ns.Stats.Recent("Wut-Faces"), "shared stats: still read for real")
    -- an older shared copy doesn't replace a newer one; fewer games never replace more
    St.AddSharedStats({ k = "Wut-Faces", w = 1, g = 2, t = time() - 1000 }, "Friend-Bob")
    St.AddSharedStats({ k = "Wut-Faces", w = 1, g = 2, t = time() }, "Friend-Bob")
    check(d.stats["Wut-Faces"].g == 400, "shared stats: older or shrinking copies ignored")
    -- our real read replaces it
    St.SetStats("Wut-Faces", 310, 410, { wsg = { w = 101, g = 121 } })
    check(not d.stats["Wut-Faces"].src and St.Get("Wut-Faces").sharedBy == nil, "shared stats: a real read replaces the shared one")
    St.AddSharedStats({ k = "Wut-Faces", w = 999, g = 1000, t = time() + 10 }, "Friend-Bob")
    check(d.stats["Wut-Faces"].g == 410, "shared stats: never replace a real read")
    -- what we send: only our own reads from the last month, never shared ones
    d.stats["Shared-Only"] = { w = 1, g = 2, t = time(), src = "Friend-Ann" }
    local keys = {}
    for _, e in ipairs(ns.Comm.StatsList()) do keys[e.k] = true end
    check(keys["Wut-Faces"] and keys["Own-Read"] and not keys["Shared-Only"], "shared stats: only first-hand reads are sent")
    check(#M.errors == 0, "shared stats: no errors")
end

do -- a full Statistics batch fits in one message
    local M, ns = setup()
    for i = 1, ns.Comm.STATS_MAX + 30 do
        BattleScoreDB.stats["Player" .. i .. "-Longsurname" .. i] = { w = 1234 + i, g = 2345 + i, t = time() - i,
            bg = { wsg = { w = 300 + i, g = 600 }, ab = { w = 200, g = 400 + i }, av = { w = 100 + i, g = 900 }, di = { w = 50, g = 80 + i } } }
    end
    local list = ns.Comm.StatsList()
    local size = #ns.Comm.Encode({ v = 1, op = "stats", ch = "guild", s = list })
    print("    stats batch: " .. #list .. " entries, " .. size .. " bytes")
    check(#list == ns.Comm.STATS_MAX and size < ns.Comm.LIMITS.maxBytes, "shared stats: full batch under the size limit")
    check(#M.errors == 0, "stats batch: no errors")
end
print(string.format("%d passed, %d failed", passed, failures))
if failures > 0 then os.exit(1) end
