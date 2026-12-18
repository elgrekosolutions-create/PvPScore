-- BGFrame: BattleScore on the battleground UI. A small movable panel while you're in a battleground:
-- each team's average score (players we know), how many are known, and the best known players.
-- Names on the scoreboard are readable during the match; every read still goes through ns.Secret.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local BG = {}
ns.BGFrame = BG

local TEAM_NAME = { [0] = "|cffff5555Horde|r", [1] = "|cff4499ffAlliance|r" }
local INTERVAL = 15

local function inBattleground()
    local _, t = IsInInstance()
    return t == "pvp"
end

--- Roster summary from the scoreboard (pure: tested offline with stubbed scores).
-- Returns teams[0|1] = { n, known, avg, top = { {key, final}, ... up to 3 } }
function BG.Summary()
    local teams = { [0] = { n = 0, known = 0, sum = 0, top = {} }, [1] = { n = 0, known = 0, sum = 0, top = {} } }
    local n = S.Num((select(2, S.Call(GetNumBattlefieldScores)))) or 0
    for i = 1, n do
        local ok, s = S.Call(C_PvP.GetScoreInfo, i)
        if ok and type(s) == "table" then
            local t, name = S.Num(s.faction), ns.Util.NormName(S.Str(s.name))
            local tm = teams[t]
            if tm and name then
                tm.n = tm.n + 1
                local key = name:find("-", 1, true) and name or (name == S.Str(UnitName("player")) and ns.Util.FullName("player")) or name
                local r = ns.Store.Get(key)
                if ns.Display.HasData(r) then
                    tm.known, tm.sum = tm.known + 1, tm.sum + r.final
                    tm.top[#tm.top + 1] = { key = key, final = r.final }
                end
            end
        end
    end
    for t = 0, 1 do
        local tm = teams[t]
        tm.avg = tm.known > 0 and tm.sum / tm.known or nil
        table.sort(tm.top, function(a, b) return a.final > b.final end)
        while #tm.top > 3 do table.remove(tm.top) end
    end
    return teams
end

function BG.Text(teams)
    local lines = {}
    for _, t in ipairs({ 1, 0 }) do
        local tm = teams[t]
        local top = {}
        for _, p in ipairs(tm.top) do top[#top + 1] = string.format("%s %s", p.key:match("^[^%-]+"), R.Colored(p.final)) end
        lines[#lines + 1] = string.format("%s  avg %s  |cff888888(%d/%d known)|r", TEAM_NAME[t],
            tm.avg and R.Colored(tm.avg) or "-", tm.known, tm.n)
        if #top > 0 then lines[#lines + 1] = "   |cff888888best:|r " .. table.concat(top, ", ") end
    end
    return table.concat(lines, "\n")
end

local frame, ticker
local function build()
    if frame then return frame end
    frame = CreateFrame("Frame", "BattleScoreBGFrame", UIParent, "BackdropTemplate")
    frame:SetSize(300, 70)
    frame:SetFrameStrata("MEDIUM")
    if frame.SetBackdrop then
        frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        frame:SetBackdropColor(0, 0, 0, 0.7)
    end
    local pos = ns.db.bgframe
    frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton"); frame:SetClampedToScreen(true)
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, _, x, y = s:GetPoint()
        pos.point, pos.x, pos.y = p, x, y
    end)
    frame:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y)
    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 8, -6); title:SetText("BattleScore")
    frame.text = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    frame.text:SetPoint("TOPLEFT", 8, -20); frame.text:SetJustifyH("LEFT")
    frame:Hide()
    return frame
end

function BG.Update()
    if not frame or not frame:IsShown() then return end
    local ok, teams = pcall(BG.Summary)
    if not ok then ns.Log("error", "bg panel: %s", teams); return end
    frame.text:SetText(BG.Text(teams))
    frame:SetHeight((frame.text:GetStringHeight() or 40) + 28)
    frame:SetWidth(math.max(220, (frame.text:GetStringWidth() or 200) + 18))
end

function BG.Refresh()
    local want = ns.db.bgframe.enabled and inBattleground()
    if want then
        build():Show()
        if not ticker then
            ticker = ns.Util.Ticker(INTERVAL, function()
                if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
            end)
        end
        if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
        BG.Update()
    else
        if frame then frame:Hide() end
        if ticker then ticker:Cancel(); ticker = nil end
    end
    ns.Log("ui", "bg panel %s", want and "shown" or "hidden")
end

ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, BG.Refresh) end)
ns:On("UPDATE_BATTLEFIELD_SCORE", function() BG.Update() end)
ns:On("ID_UPDATED", function() BG.Update() end)
ns:On("ID_CONFIG_CHANGED", function(path) if path[1] == "bgframe" then BG.Refresh() end end)
