-- Config: user options in BattleScoreDB.profile (ns.db). Display and sharing only: nothing here changes the rating.
--   ns.Config:Get({"tooltip","mode"}) / ns.Config:Set(path, value) -> fires ID_CONFIG_CHANGED(path)
local _, ns = ...

local C = {}
ns.Config = C

C.DEFAULTS = {
    tooltip = { enabled = true, mode = "short" },          -- "short": one line; "wide": score line + split line
    bgframe = { enabled = false, offOnce = true, point = "TOP", x = 0, y = -140 }, -- off unless ticked in options
    sync = { party = true, friends = false, guild = true, bg = false },
    colors = { scheme = "gearscore", winrate = true, tier = true },
    minimap = { shown = true, angle = 200 },
    browser = { point = "CENTER", x = 0, y = 0 },
    scan = { on = false, min = 1800, point = "CENTER", x = 0, y = 0 }, -- scanner: switch, minimum score, window
}

function C:Get(path)
    local t = ns.db
    for i = 1, #path do
        if type(t) ~= "table" then return nil end
        t = t[path[i]]
    end
    return t
end

function C:Set(path, v)
    local t = ns.db
    for i = 1, #path - 1 do
        t[path[i]] = t[path[i]] or {}
        t = t[path[i]]
    end
    t[path[#path]] = v
    ns.Log("ui", "option %s = %s", table.concat(path, "."), v)
    ns:Fire("ID_CONFIG_CHANGED", path)
end

ns:On("ID_LOADED", function()
    -- 0.4: the battleground panel became opt-in; switch it off once for installs that had it on by default
    if type(ns.db.bgframe) == "table" and not ns.db.bgframe.offOnce then ns.db.bgframe.enabled = false end
    ns.Util.Merge(ns.db, C.DEFAULTS)
    -- v0.1 kept one sharing switch at BattleScoreDB.share; "off" turns every sync box off
    if BattleScoreDB.share == false then
        for k in pairs(ns.db.sync) do ns.db.sync[k] = false end
    end
    BattleScoreDB.share = nil
    ns.Rating.SetScheme(ns.db.colors.scheme)
end)

ns:On("ID_CONFIG_CHANGED", function(path)
    if path[1] == "colors" and path[2] == "scheme" then ns.Rating.SetScheme(ns.db.colors.scheme) end
end)
