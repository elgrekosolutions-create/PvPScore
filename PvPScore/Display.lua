-- Display: the score where GearScore put its number.
-- Tooltip, one line:  PvPScore: 1803 - 66% - B   (score / win rate % / performance tier, each in its ladder colour)
-- Character and inspect windows: label bottom-left of the model. Positions to be confirmed in game.
local _, ns = ...
local S, R = ns.Secret, ns.Rating

local D = {}
ns.Display = D

local function colored(v, text)
    return string.format("|c%s%s|r", R.Hex(R.Color(v)), text)
end

D.TAGS = { underdog = "|cffffaa33Underdog|r", carried = "|cffff66aaCarried|r" }

function D.ScoreText(r) return R.Colored(r.final) end

--- "1803 - 66% - B" (+ tag)
function D.Line(r)
    local parts = { R.Colored(r.final) }
    parts[#parts + 1] = r.pct and colored(r.team, string.format("%d%%", math.floor(r.pct * 100 + 0.5))) or "|cff888888--%|r"
    parts[#parts + 1] = r.tier and colored(r.perf, r.tier) or "|cff888888-|r"
    local s = table.concat(parts, " - ")
    if r.tag then s = s .. "  " .. D.TAGS[r.tag] end
    return s
end

--- Longer form for /pvps
function D.Details(r)
    return string.format("win rate %s (%d/%d%s), performance %s (%d rated%s)", R.Colored(r.team), r.wins or 0, r.games or 0,
        r.verified and ", from Statistics" or "", R.Colored(r.perf), r.pn or 0,
        (r.defs or 0) > 0 and string.format(", defender in %d", r.defs) or "")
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

local shownFor -- tooltip already has our line for this key (both hooks may fire)

function D.OnTooltip(tt, data, via)
    if tt ~= GameTooltip then return end
    local key, unit, guid, why = D.Resolve(tt, data)
    if why == "not a player" then return end
    local r = key and ns.Store.Get(key)
    ns.Log("tooltip", "%s unit=%s guid=%s key=%s -> %s", via, unit, guid, key, r and "score" or why == "ok" and "no data" or why)
    if not key or shownFor == key then return end
    if r then
        tt:AddLine("PvPScore: " .. D.Line(r))
    elseif ns.devInstall then
        tt:AddLine("|cff888888PvPScore: no data yet|r")
    else
        return
    end
    shownFor = key
    tt:Show()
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
        hooked.clear = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipCleared", function() shownFor = nil end)
        -- older hook, still present on some clients; harmless when it never fires
        if GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
            GameTooltip:HookScript("OnTooltipSetUnit", function(tt) pcall(D.OnTooltip, tt, nil, "setunit") end)
            ns.Log("load", "OnTooltipSetUnit hook installed too")
        end
    end
end
hook()

-- refresh an open tooltip when its player's data arrives
ns:On("ID_UPDATED", function(key)
    if not GameTooltip:IsShown() then return end
    local k, unit = D.Resolve(GameTooltip)
    if unit and (key == nil or k == key) then
        shownFor = nil
        GameTooltip:SetUnit(unit)
    end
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
    fs:SetText(r and ("PvPScore\n" .. D.Line(r)) or "")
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
