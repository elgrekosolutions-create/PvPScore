-- Offline scenario tests for PvPScore. Run by test.bat PvPScore (from the repo root).
package.path = "tools/sim/?.lua;" .. package.path
local print = print -- wowmock replaces the global print

local failures, passed = 0, 0
local function check(cond, msg)
    if cond then passed = passed + 1 else failures = failures + 1; print("  FAIL: " .. msg) end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 0.5) end

-- ---------------------------------------------------------------- pure math
do
    local R = dofile("PvPScore/Rating.lua")
    check(R.Seed(0, 0) == 1500, "seed: no games = base")
    check(near(R.Seed(5, 10), 1500), "seed: 50% = base")
    check(R.Seed(3, 3) < 1560, "seed: 3/3 stays close to base (lucky streak)")
    check(R.Seed(300, 300) > 1850, "seed: 300/300 is high")
    check(R.Seed(0, 300) < 1150, "seed: 0/300 is low")
    check(R.K(0) < R.K(100), "K grows with known games")

    local r, g = R.Color(1500)
    check(near(r, 1, 0.01) and near(g, 0.82, 0.01), "colour: 1500 is yellow")
    local _, g7, b7 = R.Color(1700)
    check(g7 > 0.9 and b7 < 0.1, "colour: 1700 is green")

    local players = {}
    for i = 1, 10 do
        players[i] = { key = "p" .. i, team = i <= 5 and 0 or 1, dmg = 10000, heal = 1000, kb = 2, deaths = 3, obj = 1 }
    end
    players[1].dmg, players[1].kb, players[1].deaths, players[1].obj = 40000, 9, 0, 4
    players[10].dmg, players[10].kb, players[10].deaths, players[10].obj = 1000, 0, 9, 0
    local recs = {}
    local function get(k) recs[k] = recs[k] or R.New(); return recs[k] end
    local e0 = R.ApplyMatch({ dur = 900, players = players }, 0, get)
    check(near(e0, 0.5, 0.001), "match: equal teams predicted 50/50")
    check(recs.p1.perf > 10 and recs.p10.perf < -10, "match: star gains perf, weak loses it")
    check(recs.p1.perf < 60, "match: first match moves perf only a little")
    check(recs.p2.delta > 0 and recs.p7.delta < 0, "match: winners gain, losers drop")
    check(recs.p2.delta < 5, "match: few games = small team change")

    local vet, new = R.New(), R.New()
    vet.seedW, vet.seedG = 100, 200
    R.ApplyMatch({ dur = 900, players = { { key = "v", team = 0 }, { key = "n", team = 0 }, { key = "x", team = 1 } } }, 0,
        function(k) if k == "v" then return vet elseif k == "n" then return new end return R.New() end)
    check(vet.delta > new.delta, "match: veteran K bigger than newcomer K")

    local _, wLong = R.Performance({ dur = 1200, players = players })
    local _, wShort = R.Performance({ dur = 120, players = players })
    check(wShort < wLong, "match: short match weighs less")
end

-- ---------------------------------------------------------------- addon in the mock client
local function setup(opts)
    package.loaded.wowmock = nil
    PvPScoreDB, PvPScoreCharDB = nil, nil
    local M = require("wowmock")
    time = function() return math.floor(M.now) end
    M.unit("player", { name = "Me", guid = "Player-1-0001", level = 60, health = 5000, max = 5000, isPlayer = true })
    GetNormalizedRealmName = function() return "Surname" end
    M.stats = { [839] = "34", [840] = "26" }
    GetStatistic = function(id) return M.stats[id] end
    IsInInstance = function() return false, "none" end
    local ns = M.loadAddon("PvPScore", "PvPScore")
    if opts and opts.seed then
        ns.devInstall = true
        ns.devSeed = { id = 7, players = { ["Old-Friend"] = { seedW = 1, seedG = 2, delta = 3, perf = 10, perfN = 1, n = 1, w = 1 } } }
    end
    M.boot("PvPScore")
    M.advance(4)
    return M, ns
end

do
    local M, ns = setup()
    check(ns.db ~= nil, "loads: db created")
    check(#M.errors == 0, "loads: no Lua errors")
    check(PvPScoreDB.schema == 1, "loads: fresh install at current schema")
    local me = PvPScoreDB.players["Me-Surname"]
    check(me and me.seedG == 34 and me.seedW == 26, "stats: own Statistics seed read at login")
    check(ns.Stats.Parse("--") == 0 and ns.Stats.Parse("1,234") == 1234 and ns.Stats.Parse(M.secret()) == nil,
        "stats: parse '--', thousands, secret")
end

do
    local M = setup({ seed = true })
    check(PvPScoreDB.players["Old-Friend"] and PvPScoreDB.players["Old-Friend"].perf == 10, "dev seed: imported")
    check(PvPScoreDB.devSeed == 7, "dev seed: id remembered")
    check(#M.errors == 0, "dev seed: no Lua errors")
end

do -- end of a battleground
    local M, ns = setup()
    local board = {}
    for i = 1, 10 do
        board[i] = { name = i == 1 and "Me" or ("P" .. i .. "-X"), faction = i <= 5 and 1 or 0, damageDone = 10000,
            healingDone = 500, killingBlows = 2, deaths = 2, classToken = "MAGE", stats = { { pvpStatID = 1, pvpStatValue = 1 } } }
    end
    board[1].damageDone, board[1].killingBlows, board[1].deaths = 30000, 8, 0
    board[10].damageDone = M.secret() -- a secret number is skipped, not crashed on
    GetNumBattlefieldScores = function() return #board end
    C_PvP = { GetScoreInfo = function(i) return board[i] end }
    GetBattlefieldWinner = function() return 1 end
    IsInInstance = function() return true, "pvp" end
    GetInstanceInfo = function() return "Warsong Gulch", "pvp", 0, "", 10, 0, false, 489 end
    M.fire("PLAYER_ENTERING_WORLD", false, false)
    M.advance(900)
    local before = ns.Rating.Final(PvPScoreDB.players["Me-Surname"])
    M.fire("PVP_MATCH_COMPLETE", 1, 900)
    M.advance(7)
    local me = PvPScoreDB.players["Me-Surname"]
    check(me.n == 1 and me.w == 1, "bg: win counted for me")
    check(ns.Rating.Final(me) > before, "bg: my score went up after a good win")
    check(PvPScoreDB.players["P7-X"] and PvPScoreDB.players["P7-X"].delta < 0, "bg: losers dropped")
    check(#M.errors == 0, "bg: no Lua errors (secret value skipped)")
    for _, e in ipairs(M.errors) do print("    " .. tostring(e)) end
    M.fire("PVP_MATCH_COMPLETE", 1, 900)
    M.advance(7)
    check(me.n == 1, "bg: no double count")
end

print(string.format("%d passed, %d failed", passed, failures))
if failures > 0 then os.exit(1) end
