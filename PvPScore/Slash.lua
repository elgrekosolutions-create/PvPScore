-- /pvpscore (/pvps)
--   (nothing)      target's score, or yours
--   <name>         look someone up ("Name" or "Name-Surname", prefix match)
--   info           counts: players, matches, folded
--   share on|off   share battleground results with guild / party
--   sync           announce your matches to guild / party now
local _, ns = ...

local function say(fmt, ...) print("|cffffd100PvPScore|r " .. string.format(fmt, ...)) end

local function show(key, r)
    say("%s: %s  %s", key, ns.Display.ScoreText(r), ns.Display.SplitText(r))
    local tag = ns.Display.TagText(r)
    if tag then say("  %s", tag) end
end

SLASH_PVPSCORE1, SLASH_PVPSCORE2 = "/pvpscore", "/pvps"
SlashCmdList.PVPSCORE = function(msg) -- luacheck: ignore 122
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local d = PvPScoreDB
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if msg == "" then
        local unit = UnitExists("target") and UnitIsPlayer("target") and "target" or "player"
        local key = ns.Util.FullName(unit)
        local r = ns.Store.Get(key)
        if r then show(key, r) else say("no data for %s yet.", tostring(key)) end
    elseif cmd == "info" then
        local n, f = 0, 0
        for _ in pairs(d.players) do n = n + 1 end
        for _ in pairs(d.folded) do f = f + 1 end
        say("%d players, %d matches stored, %d folded into summaries. Sharing %s.", n, ns.Store.MatchCount(), f,
            d.share and "on" or "off")
    elseif cmd == "share" then
        d.share = arg:lower() ~= "off"
        say("sharing %s.", d.share and "on" or "off")
    elseif cmd == "sync" then
        ns.Comm.Announce()
        say("announced your recent matches.")
    else
        local q, found = msg:lower(), 0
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
