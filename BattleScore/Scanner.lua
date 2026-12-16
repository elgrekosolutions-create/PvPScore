-- Scanner: when switched on, reads the Statistics of players around you (nameplates, party, raid), one per second,
-- out of combat, and lists the ones at or above a minimum score in a window with Whisper / Invite / Inspect buttons
-- and Blizzard's player menu on right-click. Closing the window stops the scan; minimizing keeps it scanning and
-- brings the window back when a new player at or above the minimum is found.
-- Display only: it uses the same Statistics read as hovering a player and changes nothing in the rating.
local _, ns = ...
local S = ns.Secret

local Scan = {}
ns.Scanner = Scan

Scan.INTERVAL = 1     -- seconds between scan steps (Stats has its own 1 s gap too)
Scan.RETRY = 60       -- don't ask for the same player again within this (out of range, no answer)
Scan.FRESH = 6 * 3600 -- Statistics younger than this are not read again (same as Stats)
Scan.STALE = 300      -- off the list when not seen nearby for this long (gone into a dungeon / BG, or left)

local plates = {}   -- nameplate tokens currently shown
Scan.seen = {}      -- key -> { t = time(), class, unit } players seen nearby this session
Scan.notified = {}  -- key -> true: already listed while the window was visible (or before minimizing)
local tried = {}    -- key -> GetTime() of our last request

ns:On("NAME_PLATE_UNIT_ADDED", function(unit) plates[unit] = true end)
ns:On("NAME_PLATE_UNIT_REMOVED", function(unit) plates[unit] = nil end)

local function units()
    local list = {}
    -- every nameplate token that exists (the ADDED events can be missed, e.g. plates shown before load)
    for i = 1, 40 do
        local u = "nameplate" .. i
        if plates[u] or UnitExists(u) then list[#list + 1] = u; plates[u] = true end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, frames = pcall(C_NamePlate.GetNamePlates)
        Scan.plateFrames = ok and type(frames) == "table" and #frames or -1
        if ok and type(frames) == "table" then
            for _, f in ipairs(frames) do
                local u = f.namePlateUnitToken or (f.UnitFrame and f.UnitFrame.unit)
                if type(u) == "string" and not plates[u] then list[#list + 1] = u; plates[u] = true end
            end
        end
    end
    list[#list + 1] = "target"; list[#list + 1] = "mouseover"; list[#list + 1] = "focus"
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

--- In a battleground, arena, dungeon, raid or scenario: the scanner doesn't run there.
function Scan.InInstance()
    local inside, kind = IsInInstance()
    return inside and kind ~= "none" and kind ~= nil
end

--- One scan step: note everyone nearby, ask for one player's Statistics. Returns the key asked for, if any.
function Scan.Step()
    if not ns.db.scan.on or InCombatLockdown() or Scan.InInstance() then return end
    local now, ask, askUnit = GetTime(), nil, nil
    local diag = now - (Scan.diagT or 0) >= 10
    local c = diag and { units = 0, exist = 0, notPlayer = 0, noName = 0, ok = 0 } or nil
    for _, u in ipairs(units()) do
        if c then
            c.units = c.units + 1
            if UnitExists(u) then
                c.exist = c.exist + 1
                if not S.Bool(UnitIsPlayer(u)) then c.notPlayer = c.notPlayer + 1
                elseif not ns.Util.FullName(u) then c.noName = c.noName + 1 else c.ok = c.ok + 1 end
            end
        end
        local group = u:find("^party") or u:find("^raid")
        if group and UnitExists(u) and UnitPosition and UnitPosition(u) == nil then
            -- a group member whose position is hidden is inside an instance: off the list now
            local key = ns.Util.FullName(u)
            if key then Scan.seen[key] = nil end
        elseif UnitExists(u) and S.Bool(UnitIsPlayer(u)) and not S.Bool(UnitIsUnit(u, "player"))
            and (not group or not UnitIsVisible or S.Bool(UnitIsVisible(u))) then
            local key = ns.Util.FullName(u)
            if key then
                local _, class = UnitClass(u)
                local s = Scan.seen[key]
                if not s then s = {}; Scan.seen[key] = s end
                s.t, s.class, s.unit = time(), S.Str(class), u
                if s.class then ns.Store.SetClass(key, s.class) end
                if not ask and not fresh(key) and now - (tried[key] or -1e9) >= Scan.RETRY then
                    ask, askUnit = key, u
                end
            end
        end
    end
    if ask then
        -- only a request that went out (or found fresh data) counts as tried; a busy reader (hovering) means retry
        if ns.Stats.Request(askUnit, "scan") then tried[ask] = now; Scan.asked = (Scan.asked or 0) + 1
        else tried[ask] = now - Scan.RETRY + 5 end -- not sent (busy, out of range): back in 5 s, others go first
    end
    if c then
        Scan.diagT = now
        ns.Log("scan", "step: %d plate frames, %d tokens, %d exist, %d not players, %d unnamed, %d ok, asked %s",
            Scan.plateFrames or -2, c.units, c.exist, c.notPlayer, c.noName, c.ok, tostring(ask))
    end
    Scan.CheckReopen() -- players we already knew (cached Statistics) count as finds too
    -- open window: redraw now and then so players who left drop off and "seen" times move
    if Scan.frame and Scan.frame:IsShown() and now - (Scan.drawn or 0) >= 15 then Scan:Refresh() end
    return ask
end

--- Players seen this session with a score >= the minimum, best first.
function Scan.Found()
    local min, out, now = ns.db.scan.min or 1800, {}, time()
    for key, s in pairs(Scan.seen) do
        local r = ns.Store.Get(key)
        if now - s.t <= Scan.STALE and ns.Display.HasData(r) and (r.final or 0) >= min then
            out[#out + 1] = { key = key, r = r, t = s.t, class = r.class or s.class }
        end
    end
    table.sort(out, function(a, b) return a.r.final > b.r.final end)
    return out
end

function Scan.SetOn(v)
    ns.Config:Set({ "scan", "on" }, v and true or false)
end

-- friendly nameplates are how the scanner sees your own faction: switched on when scanning starts if they are off,
-- and left alone otherwise (never switched back). CVars can't change in combat, so that waits for combat to end.
local CVAR = "nameplateShowFriends"
function Scan.SyncPlates()
    if not (GetCVar and SetCVar) or not ns.db.scan.on then Scan.platesPending = nil; return end
    if InCombatLockdown() then Scan.platesPending = true; return end
    Scan.platesPending = nil
    if GetCVar(CVAR) ~= "1" then
        SetCVar(CVAR, "1")
        ns.Log("scan", "friendly nameplates switched on")
    end
end
ns:On("PLAYER_REGEN_ENABLED", function() if Scan.platesPending then Scan.SyncPlates() end end)

local ticker
local function update()
    local on = ns.db.scan.on
    Scan.SyncPlates()
    if on and not ticker then
        ticker = ns.Util.Ticker(Scan.INTERVAL, Scan.Step)
    elseif not on and ticker then
        ticker:Cancel(); ticker = nil
    end
    if Scan.frame and Scan.frame:IsShown() then Scan:Refresh() end
end
-- still on after a /reload or login: carry on minimized (the window isn't open yet), so the minimap shows it
ns:On("ID_LOADED", function()
    if ns.db.scan.on then Scan.minimized = true end
    update()
end)
ns:On("ID_CONFIG_CHANGED", function(path) if path[1] == "scan" then update() end end)
--- New players at or above the minimum since the window was last seen. Marks them as notified.
function Scan.NewFinds()
    local new = {}
    for _, p in ipairs(Scan.Found()) do
        if not Scan.notified[p.key] then Scan.notified[p.key] = true; new[#new + 1] = p end
    end
    return new
end

--- Minimized and someone new is found: bring the window back.
function Scan.CheckReopen()
    if Scan.minimized and ns.db.scan.on and #Scan.NewFinds() > 0 then
        Scan:Restore()
        if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then PlaySound(SOUNDKIT.READY_CHECK) end
    end
end

ns:On("ID_UPDATED", function()
    if Scan.frame and Scan.frame:IsShown() then Scan:Refresh(); return end
    Scan.CheckReopen()
end)

-- entering a battleground or dungeon stops the scan
local function zoneCheck()
    if ns.db and ns.db.scan.on and Scan.InInstance() then
        Scan.Stop("you entered an instance")
    end
end
ns:On("PLAYER_ENTERING_WORLD", zoneCheck)
ns:On("ZONE_CHANGED_NEW_AREA", zoneCheck)

--- Stop scanning and close the window (no "scanner off" twice).
function Scan.Stop(why)
    Scan.SetOn(false)
    Scan.minimized = false
    if Scan.frame then Scan.frame:Hide() end
    print("|cffffd100BattleScore|r scanner off" .. (why and (" (" .. why .. ")") or "") .. ".")
end

--- Minimap right-click: start (and open) / show again if minimized / stop.
function Scan.Click()
    if ns.db.scan.on and Scan.minimized then
        Scan:Restore()
    elseif ns.db.scan.on then
        Scan.Stop()
    elseif Scan.InInstance() then
        print("|cffffd100BattleScore|r the scanner doesn't run in battlegrounds or dungeons.")
    else
        Scan.SetOn(true)
        Scan:Restore()
        print("|cffffd100BattleScore|r scanner on.")
    end
end

--- The unit token a seen player is still reachable by (nameplate / party), or nil.
function Scan.UnitOf(key)
    local s = Scan.seen[key]
    if s and s.unit and UnitExists(s.unit) and ns.Util.FullName(s.unit) == key then return s.unit end
    for _, u in ipairs(units()) do
        if UnitExists(u) and ns.Util.FullName(u) == key then return u end
    end
end

---------------------------------------------------------------- actions
--- Our key "Name-Surname" -> the name chat, whispers and invites use on Forever: "Name Surname".
function Scan.GameName(key)
    return (key:gsub("%-", " ", 1))
end

function Scan.Whisper(key)
    local name = Scan.GameName(key)
    if ChatFrameUtil and ChatFrameUtil.SendTell then ChatFrameUtil.SendTell(name)
    elseif ChatFrame_SendTell then ChatFrame_SendTell(name) end
end

function Scan.Inspect(key)
    local u = Scan.UnitOf(key)
    if u and InspectUnit and (not CanInspect or S.Bool(CanInspect(u))) then
        InspectUnit(u)
    else
        print("|cffffd100BattleScore|r " .. key .. " is not close enough to inspect.")
    end
end

--- Blizzard's player right-click menu (whisper, invite, add friend, report, ...).
function Scan.Menu(owner, key)
    local ctx = { name = Scan.GameName(key), unit = Scan.UnitOf(key) }
    if UnitPopup_OpenMenu then
        UnitPopup_OpenMenu(ctx.unit and "PLAYER" or "FRIEND", ctx)
    elseif MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            root:CreateTitle(key)
            root:CreateButton("Whisper", function() Scan.Whisper(key) end)
            root:CreateButton("Invite", function() Scan.Invite(key) end)
            root:CreateButton("Inspect", function() Scan.Inspect(key) end)
        end)
    end
end

function Scan.Invite(key)
    local name = Scan.GameName(key)
    if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then InviteUnit(name) end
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
    f:SetSize(ns.db.scan.w or 580, ns.db.scan.h or 440)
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

    -- resizable from the bottom-right corner
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(480, 240, 1100, 900) end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16); grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        ns.db.scan.w, ns.db.scan.h = math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5)
    end)

    -- minimize: hide but keep scanning; the window comes back when someone new is found
    local mini = CreateFrame("Button", nil, f)
    mini:SetSize(24, 24)
    mini:SetPoint("RIGHT", f.CloseButton or f, f.CloseButton and "LEFT" or "TOPRIGHT", 4, f.CloseButton and 0 or -12)
    mini:SetNormalTexture("Interface\\Buttons\\UI-Panel-SmallerButton-Up")
    mini:SetPushedTexture("Interface\\Buttons\\UI-Panel-SmallerButton-Down")
    mini:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
    mini:SetScript("OnClick", function() Scan:Minimize() end)
    mini:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:AddLine("Minimize")
        GameTooltip:AddLine("Keeps scanning; reopens when a new player is found.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)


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
    self.hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    self.hint:SetPoint("BOTTOMLEFT", 16, 18); self.hint:SetText("Click a player to target them, right-click for more options.")
    tbg:SetColorTexture(0, 0, 0, 0.6)
    local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 14, -60); box:SetPoint("BOTTOMRIGHT", -30, 44)
    local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0); bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(56)
    view:SetElementInitializer("Button", function(row, data) Scan:InitRow(row, data) end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    self.box = box

    self.empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    self.empty:SetPoint("CENTER", box, "CENTER")

    local opt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    opt:SetSize(80, 22); opt:SetText("Options"); opt:SetPoint("BOTTOMRIGHT", -22, 12)
    opt:SetScript("OnClick", function() ns.Options:Open() end)
    local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clear:SetSize(80, 22); clear:SetText("Clear"); clear:SetPoint("RIGHT", opt, "LEFT", -6, 0)
    clear:SetScript("OnClick", function() wipe(Scan.seen); Scan:Refresh() end)

    f:HookScript("OnShow", function() Scan:Refresh() end)
    f:Hide()
    -- closing (X or Esc) stops the scan; minimizing doesn't. Hooked after the hide above, which isn't a close.
    f:HookScript("OnHide", function()
        if not Scan.minimized and ns.db.scan.on then
            Scan.SetOn(false)
            print("|cffffd100BattleScore|r scanner off.")
        end
    end)
    return f
end

local function button(row, text, onClick)
    local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    b:SetSize(64, 22); b:SetText(text)
    b:SetScript("OnClick", function() onClick(row.data.key) end)
    return b
end

--- Targets by the name the game uses: Forever writes full names "Name Surname" (a space, not our key's dash).
function Scan.TargetMacro(key)
    return "/targetexact " .. Scan.GameName(key)
end

Scan.BG_ORDER = { { "wsg", "WSG" }, { "ab", "AB" }, { "di", "DI" }, { "av", "AV" } }

--- "WSG 17/22  AV 4/13  DI 0/1" from their Statistics; each record coloured by its own win rate rating (same
-- ladder as scores), so a short or big-BG record near 50% reads as neutral.
function Scan.BGLine(key)
    local st = BattleScoreDB.stats[key]
    if not (st and st.bg) then return nil end
    local parts = {}
    for _, b in ipairs(Scan.BG_ORDER) do
        local r = st.bg[b[1]]
        if r and (r.g or 0) > 0 then
            local R = ns.Rating
            local c = R.Hex(R.Color(R.TeamRatingBG({ [b[1]] = { w = r.w, g = r.g } })))
            parts[#parts + 1] = string.format("|cff888888%s|r |c%s%d/%d|r", b[2], c, r.w, r.g)
        end
    end
    return #parts > 0 and table.concat(parts, "   ") or nil
end

Scan.BG_NAMES = { wsg = "Warsong Gulch", ab = "Arathi Basin", di = "Darkspear Islands", av = "Alterac Valley" }

--- Detailed per-battleground lines for the player browser: name, record, win %, what it's worth, team size.
function Scan.BGDetail(key)
    local st = BattleScoreDB.stats[key]
    if not (st and st.bg) then return nil end
    local R, lines = ns.Rating, {}
    for _, b in ipairs(Scan.BG_ORDER) do
        local r = st.bg[b[1]]
        if r and (r.g or 0) > 0 then
            local worth = R.TeamRatingBG({ [b[1]] = { w = r.w, g = r.g } })
            lines[#lines + 1] = string.format("  %-18s %3d / %-3d  %3d%%   worth %s   |cff888888(%dv%d)|r", Scan.BG_NAMES[b[1]],
                r.w, r.g, math.floor(100 * r.w / r.g + 0.5), R.Colored(worth), R.BG_SIZE[b[1]], R.BG_SIZE[b[1]])
        end
    end
    if #lines == 0 then return nil end
    return "Per battleground (from their Statistics" .. (st.t and (", read " .. date("%d %b %H:%M", st.t)) or "") .. "):\n"
        .. table.concat(lines, "\n")
end

function Scan:InitRow(row, data)
    if not row.name then
        local hl = row:CreateTexture(nil, "BACKGROUND")
        hl:SetPoint("TOPLEFT", 0, -1); hl:SetPoint("BOTTOMRIGHT", 0, 1); hl:SetColorTexture(1, 1, 1, 0.04)
        row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 8, -5); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
        row.line = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.line:SetPoint("TOPLEFT", 8, -23); row.line:SetJustifyH("LEFT"); row.line:SetWordWrap(false)
        row.bgs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.bgs:SetPoint("TOPLEFT", 8, -38); row.bgs:SetJustifyH("LEFT"); row.bgs:SetWordWrap(false)
        local over = row:CreateTexture(nil, "HIGHLIGHT")
        over:SetAllPoints(); over:SetColorTexture(1, 1, 1, 0.06)
        -- the name area is a secure button, like a unit frame: left-click targets (/targetexact), right-click opens
        -- the player menu. Targeting is protected, so only a secure button may do it.
        local sec = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
        sec:SetPoint("TOPLEFT"); sec:SetPoint("BOTTOMLEFT")
        -- both: secure buttons act on key down or up depending on the ActionButtonUseKeyDown setting
        sec:RegisterForClicks("AnyUp", "AnyDown")
        sec:SetAttribute("type1", "macro")
        sec:SetScript("PostClick", function(b, mouse, down)
            ns.Log("ui", "scanner click %s %s on %s (macro %s)", mouse, down and "down" or "up", row.data.key,
                tostring(b:GetAttribute("macrotext1")))
            if mouse == "RightButton" and not down then Scan.Menu(row, row.data.key) end
        end)
        local sh = sec:CreateTexture(nil, "HIGHLIGHT")
        sh:SetAllPoints(); sh:SetColorTexture(1, 1, 1, 0.06)
        row.target = sec
        row.inspect = button(row, "Inspect", Scan.Inspect)
        row.inspect:SetPoint("RIGHT", -6, 0)
        row.invite = button(row, "Invite", Scan.Invite)
        row.invite:SetPoint("RIGHT", row.inspect, "LEFT", -4, 0)
        row.whisper = button(row, "Whisper", Scan.Whisper)
        row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)
        sec:SetPoint("RIGHT", row.whisper, "LEFT", -4, 0)
        -- text runs up to the buttons and never wraps (a wrapped line ran into the next row)
        -- (3 buttons of 64 + gaps = 206 px on the right)
        row.name:SetPoint("TOPRIGHT", -214, -5)
        row.line:SetPoint("TOPRIGHT", -214, -23)
        row.bgs:SetPoint("TOPRIGHT", -214, -38)
    end
    row.data = data
    -- secure attributes can't change in combat; the scanner doesn't run then, so the row keeps its last target
    if not InCombatLockdown() and row.target.key ~= data.key then
        row.target:SetAttribute("macrotext1", Scan.TargetMacro(data.key))
        row.target.key = data.key
    end
    row.name:SetText(string.format("|c%s%s|r", classColor(data.class), data.key))
    row.line:SetText(string.format("%s  |cff888888seen %s|r", ns.Display.Line(data.r) or "", ago(data.t)))
    row.bgs:SetText(Scan.BGLine(data.key) or "|cff888888no per-battleground record|r")
end

function Scan:Refresh()
    if not self.frame then return end
    Scan.drawn = GetTime()
    local on = ns.db.scan.on
    self.check:SetChecked(on)
    local found = Scan.Found()
    local n = 0
    for _ in pairs(Scan.seen) do n = n + 1 end
    self.status:SetText(string.format("min %d  |  %d seen  |  %d read", ns.db.scan.min or 1800, n, Scan.asked or 0))
    self.box:SetDataProvider(CreateDataProvider(found), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    self.empty:SetShown(#found == 0)
    for _, p in ipairs(found) do Scan.notified[p.key] = true end
    self.empty:SetText(on and "No players at or above the minimum yet." or "Tick the box to start scanning.")
end

function Scan:Toggle()
    local f = self:Build()
    Scan.minimized = false
    f:SetShown(not f:IsShown())
end

function Scan:Restore()
    Scan.minimized = false
    self:Build():Show()
end

function Scan:Minimize()
    if not self.frame then return end
    Scan.NewFinds() -- everyone listed now counts as seen; only later finds bring the window back
    Scan.minimized = true
    self.frame:Hide()
    print("|cffffd100BattleScore|r scanner minimized: still scanning, it reopens when it finds someone.")
end
