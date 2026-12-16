-- Minimap: round button on the minimap edge. Left-click: player browser. Right-click: start/stop the scanner.
-- Shift-click: options. Shift-right-click: hide the button. Drag: move it.
local _, ns = ...

local ICON = "Interface\\Icons\\Achievement_BG_winWSG"
local function place(b)
    local a = math.rad(ns.db.minimap.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 10
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function build()
    if not Minimap or ns.MinimapButton then return end
    local b = CreateFrame("Button", "BattleScoreMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20); icon:SetPoint("CENTER", 0, 1); icon:SetTexture(ICON)
    local mask = b:CreateMaskTexture()
    mask:SetAllPoints(icon)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    icon:AddMaskTexture(mask)
    local num = b:CreateFontString(nil, "OVERLAY")
    num:SetFont("Fonts\\FRIZQT__.TTF", 8, "OUTLINE")
    num:SetPoint("BOTTOM", icon, "BOTTOM", 0, 1)
    num:SetTextColor(1, 0.82, 0.25)
    num:SetText("1500")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetScript("OnClick", function(_, mouse)
        local shift = IsShiftKeyDown()
        if mouse == "RightButton" and shift then
            ns.Config:Set({ "minimap", "shown" }, false)
            print("|cffffd100BattleScore|r minimap button hidden. Bring it back in /bscore options.")
        elseif mouse == "RightButton" then
            -- start or stop scanning; starting also opens the scanner window
            local on = not ns.db.scan.on
            ns.Scanner.SetOn(on)
            if on and not (ns.Scanner.frame and ns.Scanner.frame:IsShown()) then ns.Scanner:Toggle() end
            print("|cffffd100BattleScore|r scanner " .. (on and "on." or "off."))
        elseif shift then
            ns.Options:Open()
        else
            ns.Browser:Toggle()
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("BattleScore")
        GameTooltip:AddLine("Left-click: players", 1, 1, 1)
        GameTooltip:AddLine("Right-click: start / stop the scanner" .. (ns.db.scan.on and " |cff33ff66(on)|r" or ""), 1, 1, 1)
        GameTooltip:AddLine("Shift-click: options", 1, 1, 1)
        GameTooltip:AddLine("Shift-right-click: hide this button", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            ns.db.minimap.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
            place(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    place(b)
    b:SetShown(ns.db.minimap.shown)
    ns.MinimapButton = b
end

ns:On("PLAYER_LOGIN", function() C_Timer.After(0.5, function() xpcall(build, ns.OnError) end) end)
ns:On("ID_CONFIG_CHANGED", function(path)
    if path[1] == "minimap" and ns.MinimapButton then ns.MinimapButton:SetShown(ns.db.minimap.shown) end
end)
