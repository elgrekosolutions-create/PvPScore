-- Core: namespace, event bus, small helpers.
-- Every other file does `local _, ns = ...` and hangs its module off ns.
-- Internal events are prefixed "ID_" and never registered with the client.
local ADDON, ns = ...

ns.name = ADDON
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "dev"

local frame = CreateFrame("Frame")
local handlers = {}

local onError
onError = function(err)
    if ns.OnError and ns.OnError ~= onError then return ns.OnError(err) end -- Log.lua takes over
    print("|cffff5555" .. ADDON .. " error:|r", err)
end
ns.OnError = onError

--- Subscribe to a client event or an internal "ID_" event.
function ns:On(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        if not event:find("^ID_") then
            local ok, err = pcall(frame.RegisterEvent, frame, event)
            if not ok then onError("cannot register " .. event .. ": " .. tostring(err)) end
        end
    end
    list[#list + 1] = fn
end

--- Dispatch to all subscribers; one failing handler never blocks the others.
function ns:Fire(event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do xpcall(list[i], onError, ...) end
end

frame:SetScript("OnEvent", function(_, event, ...) ns:Fire(event, ...) end)

ns.Util = {}

function ns.Util.Copy(src)
    if type(src) ~= "table" then return src end
    local t = {}
    for k, v in pairs(src) do t[k] = ns.Util.Copy(v) end
    return t
end

--- Fill missing keys in dst from defaults (recursively). Never overwrites user values.
function ns.Util.Merge(dst, defaults)
    for k, v in pairs(defaults) do
        if dst[k] == nil then
            dst[k] = ns.Util.Copy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            ns.Util.Merge(dst[k], v)
        end
    end
    return dst
end

--- Background job queue: a few jobs per frame, paused in combat.
local jobs, jobFrame = {}, CreateFrame("Frame")
jobFrame:Hide()
jobFrame:SetScript("OnUpdate", function(self)
    if InCombatLockdown() then return end
    for _ = 1, 3 do
        local job = table.remove(jobs, 1)
        if not job then self:Hide(); return end
        xpcall(job, onError)
    end
end)
function ns.Util.Queue(fn)
    jobs[#jobs + 1] = fn
    jobFrame:Show()
end

--- Error-safe C_Timer ticker.
function ns.Util.Ticker(interval, fn)
    return C_Timer.NewTicker(interval, function() xpcall(fn, onError) end)
end

--- One spelling for a player: "Name Surname", " Name-Surname " and "Name-Surname" all give "Name-Surname"
--- (Forever: the realm part is the surname; some clients send it after a space). nil for non-strings.
function ns.Util.NormName(s)
    if type(s) ~= "string" then return nil end
    s = s:match("^%s*(.-)%s*$")
    if not s:find("-", 1, true) then s = s:gsub("%s+", "-", 1) end
    return s
end

--- A stored key as players see it in game: "Name-Surname" -> "Name Surname" (names themselves have no dashes).
function ns.Util.ShowName(key)
    if type(key) ~= "string" then return tostring(key) end
    return (key:gsub("%-", " ", 1))
end

--- "Name-Surname" (Forever: the realm part of a name is the surname). nil if secret.
function ns.Util.FullName(unit)
    local S = ns.Secret
    local name, realm
    if UnitFullName then name, realm = UnitFullName(unit) end
    if not S.Str(name) then name, realm = UnitName(unit) end
    name, realm = S.Str(name), S.Str(realm)
    if not name then return nil end
    if (not realm or realm == "") and unit == "player" and GetNormalizedRealmName then
        realm = S.Str(GetNormalizedRealmName())
    end
    return ns.Util.NormName((realm and realm ~= "") and (name .. "-" .. realm) or name)
end

-- SavedVariables
ns:On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    BattleScoreDB = ns.Util.Merge(BattleScoreDB or {}, { profile = {} })
    BattleScoreCharDB = BattleScoreCharDB or {}
    ns.db = BattleScoreDB.profile
    ns:Fire("ID_LOADED")
end)
