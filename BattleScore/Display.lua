-- Display: the score where GearScore put its number.
-- Tooltip, "short" (default):  BattleScore: 1803 - 66% - B      score / win rate % / performance tier
--          "wide":             BattleScore: 1803
--                              Win rate 2219 *  Performance 2420  (34 BGs, 10 rated)
-- A "?" follows the score when win rate and performance disagree a lot (see Rating.Tag).
-- Nothing is drawn for players without data; parts that aren't known yet are left out.
-- When data arrives while the tooltip is still open, the line is added on the spot.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local D = {}
ns.Display = D

local function opt(k1, k2) local t = ns.db and ns.db[k1]; return t and t[k2] end

local function colored(v, text, on)
    if on == false then return text end
    return string.format("|c%s%s|r", R.Hex(R.Color(v)), text)
end

local QUESTION = "|cffaaaaaa?|r"

--- Win rate as text: "66%", or "0/2" under D.MIN_PCT_GAMES games (a percentage of 2 games looks like a track record)
D.MIN_PCT_GAMES = 10
function D.WinText(r)
    if not r.pct then return nil end
    if (r.games or 0) < D.MIN_PCT_GAMES then return string.format("%d/%d", r.wins or 0, r.games or 0) end
    return string.format("%d%%", math.floor(r.pct * 100 + 0.5))
end

function D.ScoreText(r) return R.Colored(r.final) .. (r.tag and (" " .. QUESTION) or "") end

--- short form: "1803 - 66% - B"; missing parts are left out. nil when there is nothing to show.
function D.Line(r)
    if not r then return nil end
    local parts = { D.ScoreText(r) }
    if r.pct then
        parts[#parts + 1] = colored(r.team, D.WinText(r), opt("colors", "winrate"))
    end
    -- an estimated tier (no rated matches yet) is shown in the player browser only, never in the tooltip
    if r.tier and not r.est then parts[#parts + 1] = colored(r.perf, r.tier, opt("colors", "tier")) end
    return table.concat(parts, " - ")
end

--- wide form: two lines
function D.WideLines(r)
    if not r then return nil end
    local c = R.SPLIT
    local split = {}
    if (r.games or 0) > 0 then
        split[#split + 1] = string.format("|c%sWin rate|r %s%s", c.team, R.Colored(r.team), r.verified and " |cff66ccff*|r" or "")
    end
    if (r.pn or 0) > 0 then split[#split + 1] = string.format("|c%sPerformance|r %s", c.perf, R.Colored(r.perf)) end
    split[#split + 1] = string.format("|c%s(%d BGs, %d rated)|r", c.label, r.games or 0, r.pn or 0)
    return "BattleScore: " .. D.ScoreText(r), table.concat(split, "  ")
end

--- Longer form for /bscore and the browser
function D.Details(r)
    local perf = r.est and string.format("|cff999999~%d estimated from the win rate|r", r.perf + 0.5) or R.Colored(r.perf)
    return string.format("win rate %s (%d/%d%s), performance %s (%d rated%s)%s", R.Colored(r.team), r.wins or 0,
        r.games or 0, r.verified and (r.sharedBy and (", Statistics shared by " .. ns.Util.ShowName(r.sharedBy))
            or ", from Statistics") or "", perf, r.pn or 0,
        (r.defs or 0) > 0 and string.format(", defender in %d", r.defs) or "",
        r.tag and "  ? win rate and performance disagree" or "")
        .. (r.perfOnly and "  (enemy faction: score is match performance only)" or "")
end

--- Has anything worth drawing?
function D.HasData(r)
    return r ~= nil and ((r.games or 0) > 0 or (r.pn or 0) > 0)
end

-- Who is this tooltip about? unit first, then the tooltip data's GUID.
function D.Resolve(tt, data)
    local unit, guid
    if tt and tt.GetUnit then
        local ok, _, u = pcall(tt.GetUnit, tt)
        if ok then unit = S.Str(u) end
    end
    guid = data and S.Str(data.guid)
    if not unit and guid and UnitTokenFromGUID then unit = S.Str(UnitTokenFromGUID(guid)) end
    local key
    if unit then
        if not S.Bool(UnitIsPlayer(unit)) then return nil, unit, guid, "not a player" end
        key = ns.Util.FullName(unit)
    end
    if not key and guid and guid:find("^Player") and GetPlayerInfoByGUID then
        local _, _, _, _, _, name, realm = GetPlayerInfoByGUID(guid)
        name, realm = S.Str(name), S.Str(realm)
        if name then key = (realm and realm ~= "") and (name .. "-" .. realm) or name end
    end
    return key, unit, guid, key and "ok" or "no name (secret or missing)"
end

local shownFor      -- key whose line is already on the tooltip (both hooks may fire)
local hover         -- { key, unit } of the player the open tooltip is about, for late data

function D.AddTo(tt, r)
    if (opt("tooltip", "mode") or "short") == "wide" then
        local a, b = D.WideLines(r)
        tt:AddLine(a)
        tt:AddLine(b)
    else
        tt:AddLine("BattleScore: " .. D.Line(r))
    end
    tt:Show()
end

function D.OnTooltip(tt, data, via)
    if tt ~= GameTooltip or opt("tooltip", "enabled") == false then return end
    local key, unit, guid, why = D.Resolve(tt, data)
    if why == "not a player" then return end
    local r = key and ns.Store.Get(key)
    local has = D.HasData(r)
    ns.Log("tooltip", "%s unit=%s guid=%s key=%s -> %s", via, unit, guid, key, has and "score" or why == "ok" and "no data" or why)
    if not key then return end
    hover = { key = key, unit = unit }
    if not has or shownFor == key then return end
    shownFor = key
    D.AddTo(tt, r)
end

local hooked = {}
local function hook()
    if TooltipDataProcessor and Enum.TooltipDataType and Enum.TooltipDataType.Unit and not hooked.tdp then
        local ok, err = pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tt, data)
            local ok2, err2 = pcall(D.OnTooltip, tt, data, "postcall")
            if not ok2 then ns.Log("error", "tooltip: %s", err2) end
        end)
        hooked.tdp = ok
        ns.Log("load", "tooltip post-call hook %s", ok and "installed" or ("FAILED " .. tostring(err)))
    end
    if GameTooltip and GameTooltip.HookScript and not hooked.clear then
        hooked.clear = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipCleared", function() shownFor, hover = nil, nil end)
        if GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
            GameTooltip:HookScript("OnTooltipSetUnit", function(tt) pcall(D.OnTooltip, tt, nil, "setunit") end)
            ns.Log("load", "OnTooltipSetUnit hook installed too")
        end
    end
end
hook()

-- data for the hovered player arrived while the tooltip is open: add the line now (no re-hover needed)
ns:On("ID_UPDATED", function()
    if not hover or shownFor == hover.key or not GameTooltip:IsShown() then return end
    if opt("tooltip", "enabled") == false then return end
    local r = ns.Store.Get(hover.key)
    if not D.HasData(r) then return end
    ns.Log("tooltip", "late data for %s, line added", hover.key)
    shownFor = hover.key
    D.AddTo(GameTooltip, r)
end)

-- Character / inspect window: GearScore-style label on top of the model, top-left (clear of the weapon slots).
-- An overlay frame (not a bare font string) so the 3D model can't draw over it.
local function makeLabel(parent, anchor)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(160, 40)
    f:SetFrameStrata(parent:GetFrameStrata() or "MEDIUM")
    f:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
    -- top-left of the model: the bottom row is taken by the weapon slots
    f:SetPoint("TOPLEFT", anchor or parent, "TOPLEFT", 8, -8)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 0, 0)
    f.title:SetJustifyH("LEFT")
    f.line = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.line:SetPoint("TOPLEFT", 0, -16)
    f.line:SetJustifyH("LEFT")
    f:EnableMouse(false)
    return f
end

local function setLabel(f, unit)
    if not f then return end
    local key = unit and S.Bool(UnitIsPlayer(unit)) and ns.Util.FullName(unit)
    local r = key and ns.Store.Get(key)
    if D.HasData(r) then
        f.title:SetText("BattleScore " .. D.ScoreText(r))
        local parts = {}
        if r.pct then parts[#parts + 1] = string.format("|c%s%s|r", R.Hex(R.Color(r.team)), D.WinText(r)) end
        if r.tier and not r.est then parts[#parts + 1] = string.format("|c%s%s|r", R.Hex(R.Color(r.perf)), r.tier) end
        f.line:SetText(table.concat(parts, " - "))
        f:Show()
    else
        f:Hide()
    end
    f.key = key
    ns.Log("ui", "label %s key=%s -> %s (anchor %s, shown %s)", unit, key, D.HasData(r) and "score" or "none",
        f.anchorName, f:IsVisible())
end

local charLabel, inspectLabel
local function inspectUnit()
    local f = _G.InspectFrame
    return f and f.unit and S.Str(f.unit)
end

ns:On("ID_LOADED", function()
    local pd = _G.PaperDollFrame
    if pd then
        local anchor = _G.CharacterModelScene or _G.CharacterModelFrame
        charLabel = makeLabel(pd, anchor)
        charLabel.anchorName = anchor and anchor:GetName() or "PaperDollFrame"
        pd:HookScript("OnShow", function() setLabel(charLabel, "player") end)
    end
    ns.Log("load", "character label %s (anchor %s)", charLabel and "created" or "NOT created", charLabel and charLabel.anchorName)
end)

local function buildInspect()
    if inspectLabel then return end
    local parent = _G.InspectPaperDollFrame or _G.InspectFrame
    if not parent then return end
    local anchor = _G.InspectModelFrame or _G.InspectModelScene or parent
    inspectLabel = makeLabel(parent, anchor)
    inspectLabel.anchorName = anchor.GetName and anchor:GetName() or "?"
    parent:HookScript("OnShow", function() setLabel(inspectLabel, inspectUnit()) end)
    ns.Log("load", "inspect label created (parent %s, anchor %s)", parent:GetName(), inspectLabel.anchorName)
end

ns:On("ADDON_LOADED", function(name) if name == "Blizzard_InspectUI" then buildInspect() end end)
ns:On("INSPECT_READY", function()
    buildInspect()
    local unit = inspectUnit()
    if not unit then return end
    setLabel(inspectLabel, unit)
    -- unknown player: ask for their Statistics now; the label fills in when they arrive
    if not D.HasData(ns.Store.Get(ns.Util.FullName(unit) or "")) and ns.Stats then ns.Stats.Request(unit, "inspect") end
end)

local function refresh()
    if charLabel and charLabel:GetParent():IsVisible() then setLabel(charLabel, "player") end
    if inspectLabel and inspectLabel:GetParent():IsVisible() then setLabel(inspectLabel, inspectUnit()) end
end
ns:On("ID_UPDATED", refresh)
ns:On("ID_CONFIG_CHANGED", refresh)
