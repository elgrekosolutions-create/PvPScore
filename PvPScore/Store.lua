-- Store: player records in PvPScoreDB.players, keyed by "Name-Surname".
-- Records are never deleted (learned data); see CLAUDE.md.
local _, ns = ...
local R = ns.Rating

local St = {}
ns.Store = St

St.SCHEMA = 1

function St.Get(key, create)
    local players = PvPScoreDB and PvPScoreDB.players
    if not key or not players then return nil end
    local r = players[key]
    if not r and create then
        r = R.New()
        players[key] = r
    end
    return r
end

-- Dev installs: merge the seed built by tools/backtest.lua (players we already have are kept as they are).
local function importDevSeed(db)
    local seed = ns.devSeed
    if not (ns.devInstall and type(seed) == "table" and type(seed.players) == "table") then return end
    if db.devSeed == seed.id then return end
    local added = 0
    for k, r in pairs(seed.players) do
        if not db.players[k] then
            db.players[k] = r
            added = added + 1
        end
    end
    db.devSeed = seed.id
    print(string.format("|cffffd100PvPScore|r dev seed: added %d players from PvP Stats & History.", added))
end

ns:On("ID_LOADED", function()
    local db = PvPScoreDB
    db.schema = db.schema or St.SCHEMA -- fresh installs start at the current schema
    db.players = db.players or {}
    db.matches = db.matches or {}
    importDevSeed(db)
    ns.devSeed = nil
end)
