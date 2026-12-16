-- Display: the score where GearScore put its number.
-- Tooltip, "short" (default):  PvPScore: 1803 - 66% - B      score / win rate % / performance tier
--          "wide":             PvPScore: 1803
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

function D.ScoreText(r) return R.Colored(r.final) .. (r.tag and (" " .. QUESTION) or "") end

--- short form: "1803 - 66% - B"; missing parts are left out. nil when there is nothing to show.
function D.Line(r)
    if not r then return nil end
    local parts = { D.ScoreText(r) }
    if r.pct then
        parts[#parts + 1] = colored(r.team, string.format("%d%%", math.floor(r.pct * 100 + 0.5)), opt("colors", "winrate"))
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
    return "PvPScore: " .. D.ScoreText(r), table.concat(split, "  ")
end

--- Longer form for /pvps and the browser
function D.Details(r)
    local perf = r.est and string.format("|cff999999~%d estimated from the win rate|r", r.perf + 0.5) or R.Colored(r.perf)
    return string.format("win rate %s (%d/%d%s), performance %s (%d rated%s)%s", R.Colored(r.team), r.wins or 0,
        r.games or 0, r.verified and ", from Statistics" or "", perf, r.pn or 0,
        (r.defs or 0) > 0 and string.format(", defender in %d", r.defs) or "",
        r.tag and "  ? win rate and performance disagree" or "")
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
        tt:AddLine("PvPScore: " .. D.Line(r))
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

-- Character / inspect window text, bottom-left of the model like GearScore.
local function makeLabel(parent, anchor)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("BOTTOMLEFT", anchor or parent, "BOTTOMLEFT", 8, 8)
    fs:SetJustifyH("LEFT")
    return fs
end

local function setLabel(fs, unit)
    if not fs then return end
    local key = unit and S.Bool(UnitIsPlayer(unit)) and ns.Util.FullName(unit)
    local r = key and ns.Store.Get(key)
    fs:SetText(D.HasData(r) and ("PvPScore\n" .. D.Line(r)) or "")
    ns.Log("ui", "label %s key=%s -> %s", unit, key, r and "score" or "none")
end

local charLabel, inspectLabel
ns:On("ID_LOADED", function()
    local pd = _G.PaperDollFrame
    if pd then
        charLabel = makeLabel(pd, _G.CharacterModelScene)
        pd:HookScript("OnShow", function() setLabel(charLabel, "player") end)
    end
    ns.Log("load", "character label %s", charLabel and "created" or "NOT created (no PaperDollFrame)")
end)
ns:On("ID_UPDATED", function() if charLabel and charLabel:IsVisible() then setLabel(charLabel, "player") end end)
ns:On("ID_CONFIG_CHANGED", function() if charLabel and charLabel:IsVisible() then setLabel(charLabel, "player") end end)

ns:On("ADDON_LOADED", function(name)
    if name ~= "Blizzard_InspectUI" or inspectLabel then return end
    local f = _G.InspectPaperDollFrame
    if f then inspectLabel = makeLabel(f, _G.InspectModelFrame) end
    ns.Log("load", "inspect label %s", inspectLabel and "created" or "NOT created")
end)
ns:On("INSPECT_READY", function()
    local f = _G.InspectFrame
    if inspectLabel and f and f.unit then setLabel(inspectLabel, f.unit) end
end)
