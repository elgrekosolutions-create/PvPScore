-- /pvpscore (/pvps): show a score. No argument = target (or yourself); otherwise a name or "Name-Surname".
local _, ns = ...
local R = ns.Rating

local function show(key, r)
    print(string.format("|cffffd100PvPScore|r %s: %s  %s  stats %d/%d, shared BGs %d/%d", key, ns.Display.ScoreText(r),
        ns.Display.SplitText(r), r.seedW or 0, r.seedG or 0, r.w or 0, r.n or 0))
end

SLASH_PVPSCORE1, SLASH_PVPSCORE2 = "/pvpscore", "/pvps"
SlashCmdList.PVPSCORE = function(msg) -- luacheck: ignore 122
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local players = PvPScoreDB.players
    if msg == "" then
        local unit = UnitExists("target") and UnitIsPlayer("target") and "target" or "player"
        local key = ns.Util.FullName(unit)
        local r = key and players[key]
        if r then show(key, r) else print("|cffffd100PvPScore|r no data for " .. tostring(key) .. " yet.") end
        return
    end
    if msg == "count" then
        local n = 0
        for _ in pairs(players) do n = n + 1 end
        print(string.format("|cffffd100PvPScore|r %d players known, base %d.", n, R.BASE))
        return
    end
    local q, found = msg:lower(), 0
    for key, r in pairs(players) do
        if key:lower() == q or key:lower():find("^" .. q:gsub("%p", "%%%0")) then
            show(key, r)
            found = found + 1
            if found >= 10 then break end
        end
    end
    if found == 0 then print("|cffffd100PvPScore|r nobody called " .. msg .. ".") end
end
