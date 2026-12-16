-- Comm: share battleground results with friendly addon users (guild, party/raid) so everyone's
-- scores are rebuilt from more matches. Out of combat and outside battlegrounds only.
--   "have"  { ids = recent match ids }        -> broadcast
--   "want"  { ids = ids we don't have }       -> whisper back
--   "match" { m = match record }              -> whisper; validated by Store.AddMatch, then recomputed
-- Matches carry the scoreboard only; the receiver computes every rating itself.
-- Trust: a sender could invent a match. Every match keeps its source (m.src) so it can be filtered later.
local _, ns = ...

local Comm = {}
ns.Comm = Comm

Comm.PREFIX = "PvPScore1"
Comm.PROTOCOL = 1
local HAVE_MAX, SEND_MAX = 40, 10
local FIELDS = { "t", "map", "name", "dur", "winner", "players" }

local AceComm = LibStub("AceComm-3.0", true)
local LS = LibStub("LibSerialize", true)
local LD = LibStub("LibDeflate", true)

function Comm.Encode(t)
    return LD:EncodeForWoWAddonChannel(LD:CompressDeflate(LS:Serialize(t)))
end

function Comm.Decode(s)
    if type(s) ~= "string" then return nil end
    local c = LD:DecodeForWoWAddonChannel(s)
    local raw = c and LD:DecompressDeflate(c)
    if not raw then return nil end
    local ok, t = LS:Deserialize(raw)
    if ok and type(t) == "table" then return t end
    return nil
end

local function enabled() return AceComm and LS and LD and PvPScoreDB and PvPScoreDB.share end

local function inBattleground()
    local _, t = IsInInstance()
    return t == "pvp" or t == "arena"
end

function Comm.Send(msg, dist, target)
    if not enabled() then return end
    msg.v = Comm.PROTOCOL
    local text = Comm.Encode(msg)
    ns.Log("comm", "send %s to %s%s (%d bytes)", msg.op, dist, target and (" " .. target) or "", #text)
    ns.Util.Queue(function() Comm:SendCommMessage(Comm.PREFIX, text, dist, target, "BULK") end)
end

function Comm.RecentIds()
    local list = {}
    for id, m in pairs(PvPScoreDB.matches) do list[#list + 1] = { id = id, t = m.t or 0 } end
    table.sort(list, function(a, b) return a.t > b.t end)
    local ids = {}
    for i = 1, math.min(HAVE_MAX, #list) do ids[i] = list[i].id end
    return ids
end

function Comm.Announce()
    if not enabled() or inBattleground() then return end
    local ids = Comm.RecentIds()
    if #ids == 0 then return end
    if IsInGuild and IsInGuild() then Comm.Send({ op = "have", ids = ids }, "GUILD") end
    if IsInRaid() then Comm.Send({ op = "have", ids = ids }, "RAID")
    elseif IsInGroup() then Comm.Send({ op = "have", ids = ids }, "PARTY") end
end

local recalcPending
local function recalcSoon()
    if recalcPending then return end
    recalcPending = true
    C_Timer.After(2, function()
        recalcPending = false
        ns.Util.Queue(ns.Store.Recalc)
    end)
end

local function isMe(sender)
    return sender == UnitName("player") or sender == ns.Util.FullName("player")
end

function Comm.OnMessage(prefix, text, dist, sender)
    if prefix ~= Comm.PREFIX or not enabled() or type(sender) ~= "string" or isMe(sender)
        or ns.Store.Blocked(sender) then return end
    local msg = Comm.Decode(text)
    if not msg or msg.v ~= Comm.PROTOCOL or type(msg.op) ~= "string" then
        ns.Log("comm", "unreadable message from %s", sender)
        return
    end
    ns.Log("comm", "got %s from %s via %s", msg.op, sender, dist)
    local d = PvPScoreDB
    if msg.op == "have" and type(msg.ids) == "table" then
        local want = {}
        for i, id in ipairs(msg.ids) do
            if i > HAVE_MAX or #want >= SEND_MAX then break end
            if type(id) == "string" and not d.matches[id] and not d.folded[id] then want[#want + 1] = id end
        end
        if #want > 0 then Comm.Send({ op = "want", ids = want }, "WHISPER", sender) end
    elseif msg.op == "want" and type(msg.ids) == "table" then
        for i, id in ipairs(msg.ids) do
            if i > SEND_MAX then break end
            local m = type(id) == "string" and d.matches[id]
            if m then
                local copy = {}
                for _, f in ipairs(FIELDS) do copy[f] = m[f] end
                Comm.Send({ op = "match", m = copy }, "WHISPER", sender)
            end
        end
    elseif msg.op == "match" and type(msg.m) == "table" then
        local m = {}
        for _, f in ipairs(FIELDS) do m[f] = msg.m[f] end
        if type(m.t) ~= "number" or m.t > time() + 3600 then return end
        if ns.Store.AddMatch(m, sender) then recalcSoon() end
    end
end

if AceComm then
    AceComm:Embed(Comm)
    Comm:RegisterComm(Comm.PREFIX, function(...) Comm.OnMessage(...) end)
end

ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(10, Comm.Announce) end)
