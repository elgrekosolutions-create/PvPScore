-- /battlescore (/bscore)
--   (nothing)        target's score, or yours
--   <name>           look someone up ("Name" or "Name-Surname", prefix match)
--   info             counts: players, matches, folded, peers
--   log [n]          last n log lines (default 20)
--   debug on|off|<category>   echo log lines to chat (dev installs)
--   options          options window          browse   player browser
--   sync             announce your matches to guild / party now
local _, ns = ...

local function say(fmt, ...) print("|cffffd100BattleScore|r " .. string.format(fmt, ...)) end

local function show(key, r)
    say("%s: %s", ns.Util.ShowName(key), ns.Display.Line(r))
    say("   %s", ns.Display.Details(r))
end

SLASH_BATTLESCORE1, SLASH_BATTLESCORE2 = "/battlescore", "/bscore"
SlashCmdList.BATTLESCORE = function(msg) -- luacheck: ignore 122
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local d = BattleScoreDB
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if msg == "" then
        local unit = UnitExists("target") and UnitIsPlayer("target") and "target" or "player"
        local key = ns.Util.FullName(unit)
        local r = ns.Store.Get(key)
        ns.Log("ui", "/bscore on %s key=%s -> %s", unit, key, r and "score" or "no data")
        if r then show(key, r) else say("no data for %s yet.", ns.Util.ShowName(key)) end
    elseif cmd == "info" then
        local n, f, p = 0, 0, 0
        for _ in pairs(d.players) do n = n + 1 end
        for _ in pairs(d.folded) do f = f + 1 end
        for _ in pairs(d.stats) do p = p + 1 end
        local on = {}
        for _, ch in ipairs(ns.Comm.CHANNELS) do if ns.db.sync[ch] then on[#on + 1] = ch end end
        say("%d players, %d with Statistics, %d matches stored, %d folded. Auto sync: %s. Build %s%s.", n, p,
            ns.Store.MatchCount(), f, #on > 0 and table.concat(on, ", ") or "off", tostring(ns.build),
            ns.devInstall and " (dev)" or "")
    elseif cmd == "log" then
        local n = tonumber(arg) or 20
        local log = d.log or {}
        for i = math.max(1, #log - n + 1), #log do print("|cff888888" .. log[i] .. "|r") end
    elseif cmd == "debug" then
        local a = arg:lower()
        d.logEcho = d.logEcho or {}
        if a == "off" then
            for k in pairs(d.logEcho) do d.logEcho[k] = nil; ns.LogEcho(k, false) end
            d.logEcho.error = true; ns.LogEcho("error", true)
            say("debug echo off (errors still shown).")
        else
            local cat = (a == "" or a == "on") and "all" or a
            local on = not ns.LogEchoing(cat)
            d.logEcho[cat] = on or nil
            ns.LogEcho(cat, on)
            say("debug echo %s: %s.", cat, on and "on" or "off")
        end
    elseif cmd == "options" or cmd == "config" or cmd == "opt" then
        ns.Options:Open()
    elseif cmd == "browse" or cmd == "players" or cmd == "ui" then
        ns.Browser:Toggle()
    elseif cmd == "scan" then
        if arg == "on" or arg == "off" then
            ns.Scanner.SetOn(arg == "on")
            say("scanner %s.", arg)
        else
            ns.Scanner:Toggle()
        end
    elseif cmd == "sync" then
        ns.Comm.Announce()
        say("announced your recent matches.")
    else
        local q, found = msg:lower():gsub("%s+", "-"), 0
        local pat = "^" .. q:gsub("%p", "%%%0")
        for key, r in pairs(d.players) do
            if key:lower():find(pat) then
                show(key, r)
                found = found + 1
                if found >= 10 then break end
            end
        end
        if found == 0 then say("nobody called %s.", msg) end
    end
end
