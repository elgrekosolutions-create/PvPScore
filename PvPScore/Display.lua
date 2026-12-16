-- Display: the score where GearScore put its number. Unit tooltip (score + split line),
-- character window and inspect window (below the model). Positions to be confirmed in game.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local D = {}
ns.Display = D

function D.ScoreText(r)
    return R.Colored(r.final)
end

-- Tags shown under the split. Win rate from the game's Statistics is marked as verified.
D.TAGS = {
    underdog = "|cffffaa33Underdog|r |cffa0a0a0- plays well, losing record|r",
    carried = "|cffff66aaCarried|r |cffa0a0a0- winning record, plays below average|r",
}

function D.SplitText(r)
    local c = R.SPLIT
    return string.format("|c%sWin rate|r %s%s  |c%sPerformance|r %s  |c%s(%d BGs, %d rated)|r",
        c.team, R.Colored(r.team), r.verified and " |cff66ccff*|r" or "", c.perf, R.Colored(r.perf), c.label,
        r.games or 0, r.pn or 0)
end

function D.TagText(r)
    local parts = {}
    if r.tag then parts[#parts + 1] = D.TAGS[r.tag] end
    if (r.defs or 0) >= 2 then parts[#parts + 1] = "|cff99bbffDefender|r" end
    return #parts > 0 and table.concat(parts, "  ") or nil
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
    local tag = D.TagText(r)
    if tag then tt:AddLine(tag) end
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
