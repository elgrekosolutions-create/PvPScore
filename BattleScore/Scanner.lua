-- Scanner: when switched on, reads the Statistics of players around you (nameplates, party, raid), one per second,
-- out of combat, and lists the ones at or above a minimum score in a window with Whisper / Invite buttons.
-- Display only: it uses the same Statistics read as hovering a player and changes nothing in the rating.
local _, ns = ...
local S = ns.Secret

local Scan = {}
ns.Scanner = Scan

Scan.INTERVAL = 1     -- seconds between scan steps (Stats has its own 1 s gap too)
Scan.RETRY = 60       -- don't ask for the same player again within this (out of range, no answer)
Scan.FRESH = 6 * 3600 -- Statistics younger than this are not read again (same as Stats)

local plates = {}   -- nameplate tokens currently shown
Scan.seen = {}      -- key -> { t = time(), class } players seen nearby this session
local tried = {}    -- key -> GetTime() of our last request

ns:On("NAME_PLATE_UNIT_ADDED", function(unit) plates[unit] = true end)
ns:On("NAME_PLATE_UNIT_REMOVED", function(unit) plates[unit] = nil end)

local function units()
    local list = {}
    for u in pairs(plates) do list[#list + 1] = u end
    table.sort(list)
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do list[#list + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do list[#list + 1] = "party" .. i end
    end
    return list
end

local function fresh(key)
    local st = BattleScoreDB.stats[key]
    return st and st.bg and time() - (st.t or 0) < Scan.FRESH
end

--- One scan step: note everyone nearby, ask for one player's Statistics. Returns the key asked for, if any.
function Scan.Step()
    if not ns.db.scan.on or InCombatLockdown() then return end
    local now, ask, askUnit = GetTime(), nil, nil
    for _, u in ipairs(units()) do
        if UnitExists(u) and S.Bool(UnitIsPlayer(u)) and not S.Bool(UnitIsUnit(u, "player")) then
            local key = ns.Util.FullName(u)
            if key then
                local _, class = UnitClass(u)
                Scan.seen[key] = { t = time(), class = S.Str(class) }
                if not ask and not fresh(key) and now - (tried[key] or -1e9) >= Scan.RETRY then
                    ask, askUnit = key, u
                end
            end
        end
    end
    if ask then
        tried[ask] = now
        ns.Stats.Request(askUnit, "scan")
    end
    return ask
end

--- Players seen this session with a score >= the minimum, best first.
function Scan.Found()
    local min, out = ns.db.scan.min or 1800, {}
    for key, s in pairs(Scan.seen) do
        local r = ns.Store.Get(key)
        if ns.Display.HasData(r) and (r.final or 0) >= min then
            out[#out + 1] = { key = key, r = r, t = s.t, class = r.class or s.class }
        end
    end
    table.sort(out, function(a, b) return a.r.final > b.r.final end)
    return out
end

function Scan.SetOn(v)
    ns.Config:Set({ "scan", "on" }, v and true or false)
end

local ticker
local function update()
    local on = ns.db.scan.on
    if on and not ticker then
        ticker = ns.Util.Ticker(Scan.INTERVAL, Scan.Step)
    elseif not on and ticker then
        ticker:Cancel(); ticker = nil
    end
    if Scan.frame and Scan.frame:IsShown() then Scan:Refresh() end
end
ns:On("ID_LOADED", update)
ns:On("ID_CONFIG_CHANGED", function(path) if path[1] == "scan" then update() end end)
ns:On("ID_UPDATED", function() if Scan.frame and Scan.frame:IsShown() then Scan:Refresh() end end)

---------------------------------------------------------------- actions
function Scan.Whisper(key)
    if ChatFrameUtil and ChatFrameUtil.SendTell then ChatFrameUtil.SendTell(key)
    elseif ChatFrame_SendTell then ChatFrame_SendTell(key) end
end

function Scan.Invite(key)
    if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(key)
    elseif InviteUnit then InviteUnit(key) end
end

---------------------------------------------------------------- window
local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and c.colorStr or "ffffffff"
end

local function ago(t)
    local s = time() - (t or 0)
    if s < 60 then return "now" end
    if s < 3600 then return string.format("%dm", s / 60) end
    return string.format("%dh", s / 3600)
end

function Scan:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "BattleScoreScanner", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(470, 420)
    f:SetFrameStrata("DIALOG"); f:SetToplevel(true)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 4, -24); bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.96)
    local pos = ns.db.scan
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, _, x, y = s:GetPoint()
        pos.point, pos.x, pos.y = p, x, y
    end)
    f:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 0, pos.y or 0)
    f.TitleText:SetText("BattleScore - Scanner")
    tinsert(UISpecialFrames, f:GetName())
    self.frame = f

    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(24, 24); cb:SetPoint("TOPLEFT", 12, -28)
    cb:SetScript("OnClick", function(b) Scan.SetOn(b:GetChecked()) end)
    local cbt = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    cbt:SetPoint("LEFT", cb, "RIGHT", 2, 0); cbt:SetText("Scan nearby players")
    self.check = cb
    self.status = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    self.status:SetPoint("TOPRIGHT", -16, -34)

    local tbg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    tbg:SetPoint("TOPLEFT", 12, -58); tbg:SetPoint("BOTTOMRIGHT", -28, 42)
    tbg:SetColorTexture(0, 0, 0, 0.6)
    local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 14, -60); box:SetPoint("BOTTOMRIGHT", -30, 44)
    local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0); bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(40)
    view:SetElementInitializer("Frame", function(row, data) Scan:InitRow(row, data) end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    self.box = box

    self.empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    self.empty:SetPoint("CENTER", box, "CENTER")

    local opt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    opt:SetSize(80, 22); opt:SetText("Options"); opt:SetPoint("BOTTOMRIGHT", -12, 12)
    opt:SetScript("OnClick", function() ns.Options:Open() end)
    local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clear:SetSize(80, 22); clear:SetText("Clear"); clear:SetPoint("RIGHT", opt, "LEFT", -6, 0)
    clear:SetScript("OnClick", function() wipe(Scan.seen); Scan:Refresh() end)

    f:HookScript("OnShow", function() Scan:Refresh() end)
    f:Hide()
    return f
end

local function button(row, text, onClick)
    local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    b:SetSize(64, 22); b:SetText(text)
    b:SetScript("OnClick", function() onClick(row.data.key) end)
    return b
end

function Scan:InitRow(row, data)
    if not row.name then
        local hl = row:CreateTexture(nil, "BACKGROUND")
        hl:SetPoint("TOPLEFT", 0, -1); hl:SetPoint("BOTTOMRIGHT", 0, 1); hl:SetColorTexture(1, 1, 1, 0.04)
        row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 8, -5); row.name:SetWidth(220); row.name:SetJustifyH("LEFT")
        row.line = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.line:SetPoint("BOTTOMLEFT", 8, 6); row.line:SetWidth(240); row.line:SetJustifyH("LEFT")
        row.invite = button(row, "Invite", Scan.Invite)
        row.invite:SetPoint("RIGHT", -6, 0)
        row.whisper = button(row, "Whisper", Scan.Whisper)
        row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)
    end
    row.data = data
    row.name:SetText(string.format("|c%s%s|r", classColor(data.class), data.key))
    row.line:SetText(string.format("%s  |cff888888seen %s|r", ns.Display.Line(data.r) or "", ago(data.t)))
end

function Scan:Refresh()
    if not self.frame then return end
    local on = ns.db.scan.on
    self.check:SetChecked(on)
    local found = Scan.Found()
    local n = 0
    for _ in pairs(Scan.seen) do n = n + 1 end
    self.status:SetText(string.format("min %d  |  %d seen", ns.db.scan.min or 1800, n))
    self.box:SetDataProvider(CreateDataProvider(found), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    self.empty:SetShown(#found == 0)
    self.empty:SetText(on and "No players at or above the minimum yet." or "Tick the box to start scanning.")
end

function Scan:Toggle()
    local f = self:Build()
    f:SetShown(not f:IsShown())
end
