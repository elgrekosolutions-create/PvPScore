-- Display: the score where GearScore put its number. Unit tooltip (score + split line),
-- character window and inspect window (below the model). Positions to be confirmed in game.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local D = {}
ns.Display = D

function D.ScoreText(r)
    local f = R.Final(r)
    return string.format("|c%s%d|r", R.Hex(R.Color(f)), f + 0.5)
end

function D.SplitText(r)
    local c = R.SPLIT
    local perf = r.perf or 0
    local pc = perf >= 0.5 and c.up or (perf <= -0.5 and c.down or c.even)
    return string.format("|c%sWin rate|r |c%s%d|r  |c%sPerformance|r |c%s%+d|r  |c%s(%d BGs)|r",
        c.label, c.team, R.Team(r) + 0.5, c.label, pc, perf + (perf >= 0 and 0.5 or -0.5), c.label, R.Known(r))
end

local function unitRecord(unit)
    if not unit or not S.Bool(UnitIsPlayer(unit)) then return nil end
    local key = ns.Util.FullName(unit)
    return key and ns.Store.Get(key), key
end

-- Tooltip
function D.OnTooltip(tt)
    if tt ~= GameTooltip or not tt.GetUnit then return end
    local _, unit = tt:GetUnit()
    unit = S.Str(unit)
    local r = unitRecord(unit)
    if not r then return end
    tt:AddLine("PvPScore: " .. D.ScoreText(r))
    tt:AddLine(D.SplitText(r))
    tt:Show()
end

if TooltipDataProcessor and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) D.OnTooltip(tt) end)
end

-- refresh an open tooltip when its player's statistics arrive
ns:On("ID_UPDATED", function(key)
    if not GameTooltip:IsShown() then return end
    local _, unit = GameTooltip:GetUnit()
    unit = S.Str(unit)
    if unit and ns.Util.FullName(unit) == key then GameTooltip:SetUnit(unit) end
end)

-- Character / inspect window text, bottom-left of the model like GearScore.
local function makeLabel(parent, anchor)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("BOTTOMLEFT", anchor or parent, "BOTTOMLEFT", 8, 8)
    fs:SetJustifyH("LEFT")
    return fs
end

local function setLabel(fs, unit)
    if not fs then return end
    local r = unitRecord(unit)
    if r then fs:SetText("PvPScore\n" .. D.ScoreText(r)) else fs:SetText("") end
end

local charLabel, inspectLabel
ns:On("ID_LOADED", function()
    local pd = _G.PaperDollFrame
    if pd then
        charLabel = makeLabel(pd, _G.CharacterModelScene)
        pd:HookScript("OnShow", function() setLabel(charLabel, "player") end)
    end
end)
ns:On("ID_UPDATED", function() if charLabel then setLabel(charLabel, "player") end end)

ns:On("ADDON_LOADED", function(name)
    if name ~= "Blizzard_InspectUI" or inspectLabel then return end
    local f = _G.InspectPaperDollFrame
    if f then inspectLabel = makeLabel(f, _G.InspectModelFrame) end
end)
ns:On("INSPECT_READY", function()
    local f = _G.InspectFrame
    if inspectLabel and f and f.unit then setLabel(inspectLabel, f.unit) end
end)
