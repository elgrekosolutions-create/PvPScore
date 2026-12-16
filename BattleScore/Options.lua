-- Options: /bscore options, the minimap button, or Game Menu > Options > AddOns > BattleScore (AceConfig-3.0).
-- Display and sharing only: there is deliberately nothing here that changes how scores are calculated.
-- The option table is plain data (tested offline without the Ace UI libraries).
local _, ns = ...
local R = ns.Rating

local Options = {}
ns.Options = Options
Options.APP = "BattleScore"

local order = 0
local function o() order = order + 1; return order end

local function check(name, path, desc)
    return { type = "toggle", name = name, desc = desc, order = o(), width = "full",
        get = function() return ns.Config:Get(path) and true or false end,
        set = function(_, v) ns.Config:Set(path, v and true or false) end }
end
local function select_(name, path, values, desc)
    return { type = "select", name = name, desc = desc, order = o(), values = values, width = 1.6,
        get = function() return ns.Config:Get(path) end,
        set = function(_, v) ns.Config:Set(path, v) end }
end
local function header(name) return { type = "header", name = name, order = o() } end
local function note(text) return { type = "description", name = text, order = o(), fontSize = "medium" } end

-- an example record for the previews: yours if known, otherwise a made-up healer
local function sample()
    local r = ns.Store.Get(ns.Util.FullName("player"))
    if ns.Display.HasData(r) then return r end
    return { final = 2249, team = 2079, perf = 2420, pct = 0.76, tier = "S", games = 34, pn = 10, verified = true }
end

local function preview()
    local r = sample()
    if (ns.db.tooltip.mode or "short") == "wide" then
        local a, b = ns.Display.WideLines(r)
        return "Preview:\n" .. a .. "\n" .. b
    end
    return "Preview:\nBattleScore: " .. ns.Display.Line(r)
end

local function ladder()
    local parts = {}
    for _, v in ipairs({ 900, 1200, 1500, 1750, 2000, 2200, 2400, 2600 }) do parts[#parts + 1] = R.Colored(v) end
    return "Colours: " .. table.concat(parts, "  ")
end

function Options:Table()
    order = 0
    local sync = {
        type = "group", name = "Auto sync", order = 2, args = {
            intro = note("Share battleground results with other BattleScore users so everyone's scores are rebuilt from more "
                .. "matches. A box only syncs when |cffffd100both of you|r tick it, and only with people who really are "
                .. "in that group. Nothing is sent in combat or during a battleground (except the battleground box, "
                .. "right after the match ends)."),
            h = header("Sync with"),
            party = check("Party / raid", { "sync", "party" }, "Players in your party or raid."),
            friends = check("Friends", { "sync", "friends" }, "Online players on your friends list (by whisper)."),
            guild = check("Guild", { "sync", "guild" }, "Your guild."),
            bg = check("Battleground", { "sync", "bg" }, "The battleground you're in, right after it ends."),
            now = { type = "execute", name = "Sync now", order = o(), func = function() ns.Comm.Announce() end },
        },
    }
    local general = {
        type = "group", name = "General", order = 1, args = {
            ht = header("Tooltip"),
            tip = check("Show BattleScore on player tooltips", { "tooltip", "enabled" }),
            mode = select_("Style", { "tooltip", "mode" },
                { short = "Short: score - win % - tier", wide = "Wide: score, then win rate and performance" }),
            prev = { type = "description", order = o(), fontSize = "medium", name = function() return preview() end },
            hb = header("Battleground"),
            bgf = check("Show team scores in battlegrounds", { "bgframe", "enabled" },
                "A small movable panel with each team's average score and its best known players."),
            hc = header("Colours"),
            scheme = select_("Colour scheme", { "colors", "scheme" },
                { gearscore = "GearScore (1500 yellow, blended)", quality = "Item quality (stepped)", plain = "Plain white" }),
            lad = { type = "description", order = o(), fontSize = "medium", name = function() return ladder() end },
            wr = check("Colour the win rate %", { "colors", "winrate" }),
            tr = check("Colour the performance tier", { "colors", "tier" }),
            hs = header("Scanner"),
            scan = check("Scan nearby players", { "scan", "on" },
                "Out of combat, reads the Statistics of players around you (one per second) and lists the good ones."),
            smin = { type = "range", name = "Minimum score", order = o(), min = 1500, max = 2600, step = 50, width = 1.6,
                desc = "Players at or above this score are listed in the scanner window.",
                get = function() return ns.db.scan.min end,
                set = function(_, v) ns.Config:Set({ "scan", "min" }, v) end },
            sopen = { type = "execute", name = "Open scanner", order = o(), func = function() ns.Scanner:Toggle() end },
            hm = header("Other"),
            mm = check("Minimap button", { "minimap", "shown" }),
            browse = { type = "execute", name = "Browse players", order = o(), func = function() ns.Browser:Toggle() end },
        },
    }
    local t = { type = "group", name = "BattleScore", childGroups = "tab", args = { general = general, sync = sync } }
    if ns.devInstall then
        local dev = { type = "group", name = "Developer", order = 3, args = {
            intro = note("Developer install: log lines go to the SavedVariables (tools\\log.lua) and, per category, to chat."),
        } }
        for _, cat in ipairs({ "error", "load", "tooltip", "stats", "match", "comm", "store", "ui" }) do
            dev.args[cat] = { type = "toggle", name = "Echo " .. cat, order = o(), width = 0.9,
                get = function() return ns.LogEchoing(cat) and true or false end,
                set = function(_, v)
                    BattleScoreDB.logEcho = BattleScoreDB.logEcho or {}
                    BattleScoreDB.logEcho[cat] = v or nil
                    ns.LogEcho(cat, v)
                end }
        end
        t.args.dev = dev
    end
    return t
end

-- AceGUI's window background is see-through; put a solid one behind it while it's ours.
-- AceGUI recycles frames between addons, so the texture hides again when the window closes.
local function solidBackground(widget)
    local f = widget and widget.frame
    if not f then return end
    if not f.BattleScoreBg then
        local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetPoint("TOPLEFT", 8, -8)
        bg:SetPoint("BOTTOMRIGHT", -8, 8)
        bg:SetColorTexture(0.06, 0.06, 0.08, 1)
        f.BattleScoreBg = bg
        f:HookScript("OnHide", function() bg:Hide() end)
    end
    f.BattleScoreBg:Show()
end

function Options:Open()
    local d = LibStub("AceConfigDialog-3.0", true)
    if not d then ns.Log("error", "AceConfigDialog missing"); return end
    d:Open(Options.APP)
    solidBackground(d.OpenFrames and d.OpenFrames[Options.APP])
end

ns:On("ID_LOADED", function()
    local reg = LibStub("AceConfigRegistry-3.0", true)
    local dlg = LibStub("AceConfigDialog-3.0", true)
    if not reg then ns.Log("error", "AceConfigRegistry missing: no options window"); return end
    reg:RegisterOptionsTable(Options.APP, function() return Options:Table() end)
    if dlg then
        dlg:AddToBlizOptions(Options.APP, "BattleScore")
        if dlg.SetDefaultSize then dlg:SetDefaultSize(Options.APP, 620, 560) end
    end
end)
ns:On("ID_CONFIG_CHANGED", function()
    local reg = LibStub("AceConfigRegistry-3.0", true)
    if reg then reg:NotifyChange(Options.APP) end
end)
