-- Comm: auto sync of battleground results with friendly addon users, so everyone's scores are rebuilt
-- from more matches. Four boxes in the options: party, friends, guild, bg (the battleground you're in).
-- A box only syncs if BOTH sides ticked it: every message carries its box ("ch"); the receiver drops it unless
-- its own box is ticked AND the sender really is in that group (in the party, on the friends list, in the guild,
-- in the same battleground). Replies go back under the same box.
--   "have"  { ch, ids = recent match ids }   -> PARTY/RAID, GUILD, INSTANCE_CHAT, or WHISPER to online friends
--   "want"  { ch, ids = ids we don't have }  -> WHISPER back
--   "match" { ch, m = match record }         -> WHISPER; validated by Store.AddMatch, then recomputed
--   "stats" { ch, s = { {k, w, g, t, bg}, ... } } -> with "have": Statistics we read ourselves (last month, newest
--            first). Store.AddSharedStats: our own reads always win, and shared ones are still read for real.
-- Matches carry the scoreboard only; the receiver computes every rating itself. Trust rules: Store.lua.
local _, ns = ...

local Comm = {}
ns.Comm = Comm

Comm.PREFIX = "BattleScore1"
Comm.PROTOCOL = 1
Comm.CHANNELS = { "party", "friends", "guild", "bg" }
local HAVE_MAX, SEND_MAX, FRIENDS_MAX = 40, 10, 25
Comm.STATS_MAX = 120 -- Statistics entries per announce
Comm.RECENT = 30 * 86400 -- only matches from the last month are shared (offered, sent or taken)
local function recent(t) return type(t) == "number" and t >= time() - Comm.RECENT end
-- Receive limits (anyone can send addon messages: assume a bad actor). A real match message is ~2-6 KB.
Comm.LIMITS = {
    maxBytes = 16000,        -- encoded size of one message we are willing to look at
    maxRaw = 64000,          -- decompressed size (no zip bombs)
    window = 600,            -- s: rate window
    senderMsgs = 40,         -- per sender per window
    senderBytes = 160000,    -- per sender per window
    allMsgs = 300,           -- every sender together per window
    maxPending = 64,         -- messages waiting to be decoded (one per frame, paused in combat)
    maxPendingBytes = 512000,
}
local FIELDS = { "t", "map", "name", "dur", "winner", "players" }
local DIST_CH = { PARTY = "party", RAID = "party", GUILD = "guild", INSTANCE_CHAT = "bg" }

local AceComm = LibStub("AceComm-3.0", true)
local LS = LibStub("LibSerialize", true)
local LD = LibStub("LibDeflate", true)

-- ------------------------------------------------------------------ calm-time job queue
-- Every sync step (encode + send, decode + store, recompute) runs here: never in combat, never within
-- Comm.CALM seconds after combat, and at most one job every Comm.SPACING seconds, so syncing can't cause lag.
Comm.CALM = 10
Comm.SPACING = 0.15
Comm.MAX_JOBS = 200
local jobs, lastCombat, nextAt = {}, -math.huge, 0

function Comm.Calm()
    if InCombatLockdown() or UnitAffectingCombat("player") then return false end
    -- not in dungeons, raids or scenarios (battlegrounds and arenas are fine: sync runs there after a match)
    local inside, kind = IsInInstance()
    if inside and kind ~= "pvp" and kind ~= "arena" then return false end
    return GetTime() - lastCombat >= Comm.CALM
end

local runner = CreateFrame("Frame")
runner:Hide()
runner:SetScript("OnUpdate", function(self)
    if #jobs == 0 then self:Hide(); return end
    local now = GetTime()
    if now < nextAt or not Comm.Calm() then return end
    nextAt = now + Comm.SPACING
    local job = table.remove(jobs, 1)
    local t0 = debugprofilestop and debugprofilestop()
    xpcall(job.fn, ns.OnError)
    if t0 then
        local ms = debugprofilestop() - t0
        if ms > 8 then ns.Log("comm", "sync job %s took %.1f ms", job.name, ms) end
    end
end)

--- Queue a sync job. Returns false when the queue is full (the job is dropped).
function Comm.Job(name, fn)
    if #jobs >= Comm.MAX_JOBS then
        ns.Log("comm", "sync queue full, dropped %s", name)
        return false
    end
    jobs[#jobs + 1] = { name = name, fn = fn }
    runner:Show()
    return true
end

function Comm.Pending() return #jobs end

ns:On("PLAYER_REGEN_DISABLED", function() lastCombat = GetTime() end)
ns:On("PLAYER_REGEN_ENABLED", function() lastCombat = GetTime() end)

function Comm.Encode(t)
    return LD:EncodeForWoWAddonChannel(LD:CompressDeflate(LS:Serialize(t)))
end

function Comm.Decode(s)
    if type(s) ~= "string" then return nil end
    local c = LD:DecodeForWoWAddonChannel(s)
    local raw = c and LD:DecompressDeflate(c)
    if not raw or #raw > Comm.LIMITS.maxRaw then return nil end
    local ok, t = LS:Deserialize(raw)
    if ok and type(t) == "table" then return t end
    return nil
end

local function libs() return AceComm and LS and LD end
function Comm.Enabled(ch) return libs() and ns.db and ns.db.sync and ns.db.sync[ch] == true end

local function inBattleground()
    local _, t = IsInInstance()
    return t == "pvp" or t == "arena"
end

local function short(name) return Ambiguate and Ambiguate(name, "none") or (name:match("^([^%-]+)") or name) end
local function nameOf(s) return (s or ""):match("^([^%-]+)") end

local function isFriend(sender)
    if not (C_FriendList and C_FriendList.GetFriendInfo) then return false end
    local ok, info = pcall(C_FriendList.GetFriendInfo, short(sender))
    return ok and info ~= nil
end

local function inLastBattleground(sender)
    local n, best = nameOf(sender), nil
    for _, m in pairs(BattleScoreDB.matches) do
        if m.src == "self" and (not best or (m.t or 0) > (best.t or 0)) then best = m end
    end
    if best and time() - (best.t or 0) < 3600 then
        for _, p in ipairs(best.players) do if nameOf(p.key) == n then return true end end
    end
    return false
end

--- Is sender really in the group the box stands for?
function Comm.SenderFits(ch, sender, dist)
    if ch == "party" then
        return (UnitInParty and UnitInParty(short(sender))) or (UnitInRaid and UnitInRaid(short(sender)) ~= nil) or false
    elseif ch == "guild" then
        if dist == "GUILD" then return true end
        if C_GuildInfo and C_GuildInfo.MemberExistsByName then
            local ok, yes = pcall(C_GuildInfo.MemberExistsByName, short(sender))
            return ok and yes or false
        end
        return IsInGuild and IsInGuild() or false
    elseif ch == "friends" then
        return isFriend(sender)
    elseif ch == "bg" then
        return dist == "INSTANCE_CHAT" or inLastBattleground(sender)
    end
    return false
end

function Comm.Send(msg, dist, target)
    if not libs() then return end
    msg.v = Comm.PROTOCOL
    -- encoding (compression) is the costly part: it happens in the job, one per step, not where it's queued
    Comm.Job("send " .. msg.op, function()
        local text = Comm.Encode(msg)
        ns.Log("comm", "send %s [%s] to %s%s (%d bytes)", msg.op, msg.ch, dist, target and (" " .. target) or "", #text)
        local ok, err = pcall(Comm.SendCommMessage, Comm, Comm.PREFIX, text, dist, target, "BULK")
        if not ok then ns.Log("comm", "send failed on %s: %s", dist, err) end
    end)
end

function Comm.RecentIds()
    local list = {}
    for id, m in pairs(BattleScoreDB.matches) do if recent(m.t) then list[#list + 1] = { id = id, t = m.t } end end
    table.sort(list, function(a, b) return a.t > b.t end)
    local ids = {}
    for i = 1, math.min(HAVE_MAX, #list) do ids[i] = list[i].id end
    return ids
end

local function onlineFriends()
    local out = {}
    if not (C_FriendList and C_FriendList.GetNumFriends) then return out end
    for i = 1, C_FriendList.GetNumFriends() or 0 do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected and info.name then out[#out + 1] = info.name end
        if #out >= FRIENDS_MAX then break end
    end
    return out
end

--- Statistics we read ourselves in the last month, newest first (shared ones are never passed on).
function Comm.StatsList()
    local list = {}
    for k, st in pairs(BattleScoreDB.stats) do
        if not st.src and (st.g or 0) > 0 and recent(st.t) then list[#list + 1] = { k = k, st = st } end
    end
    table.sort(list, function(a, b) return a.st.t > b.st.t end)
    local out = {}
    for i = 1, math.min(Comm.STATS_MAX, #list) do
        local e = list[i]
        out[i] = { k = e.k, w = e.st.w, g = e.st.g, t = e.st.t, bg = e.st.bg }
    end
    return out
end

--- Tells every ticked group which matches we have, and shares the Statistics we read.
function Comm.Announce(onlyBG)
    local ids, stats = Comm.RecentIds(), Comm.StatsList()
    if #ids == 0 and #stats == 0 then return end
    local function send(ch, dist, target)
        if #ids > 0 then Comm.Send({ op = "have", ch = ch, ids = ids }, dist, target) end
        if #stats > 0 then Comm.Send({ op = "stats", ch = ch, s = stats }, dist, target) end
    end
    if inBattleground() then
        if Comm.Enabled("bg") then send("bg", "INSTANCE_CHAT") end
        return
    end
    if onlyBG then return end
    if Comm.Enabled("guild") and IsInGuild and IsInGuild() then send("guild", "GUILD") end
    if Comm.Enabled("party") then
        if IsInRaid() then send("party", "RAID")
        elseif IsInGroup() then send("party", "PARTY") end
    end
    if Comm.Enabled("friends") then
        for _, name in ipairs(onlineFriends()) do send("friends", "WHISPER", name) end
    end
end

local recalcPending
local function recalcSoon()
    if recalcPending then return end
    recalcPending = true
    -- batched: many received matches = one recompute, after they are all stored
    C_Timer.After(5, function()
        Comm.Job("recalc", function()
            recalcPending = false
            ns.Store.Recalc()
        end)
    end)
end

local function isMe(sender)
    local n = ns.Util.NormName(sender)
    return n == UnitName("player") or n == ns.Util.FullName("player")
end

-- ------------------------------------------------------------------ flood protection
local rate, all = {}, { t0 = 0, msgs = 0 }
local pending = { n = 0, bytes = 0 }
local warned = {}

local function refuse(sender, why)
    ns.Log("comm", "refusing data from %s: %s", sender, why)
    if not warned[sender] then
        warned[sender] = true
        print("|cffffd100BattleScore|r ignoring shared data from " .. tostring(sender) .. ": " .. why .. ".")
    end
end

--- true when this message is within the sender's and everyone's budget (session block past the sender budget)
function Comm.Allow(sender, bytes)
    local L, now = Comm.LIMITS, GetTime()
    local r = rate[sender]
    if not r or now - r.t0 > L.window then
        if r and r.blocked then return false end
        r = { t0 = now, msgs = 0, bytes = 0 }
        rate[sender] = r
    end
    if r.blocked then return false end
    r.msgs, r.bytes = r.msgs + 1, r.bytes + bytes
    if r.msgs > L.senderMsgs or r.bytes > L.senderBytes then
        r.blocked = true
        refuse(sender, "too much data, blocked until you reload")
        return false
    end
    if now - all.t0 > L.window then all.t0, all.msgs, all.warned = now, 0, nil end
    all.msgs = all.msgs + 1
    if all.msgs > L.allMsgs then
        if not all.warned then all.warned = true; ns.Log("comm", "too many shared messages, ignoring for a while") end
        return false
    end
    return true
end

--- AceComm entry: size and rate checks, then decode later (one per frame, never in combat)
function Comm.Receive(prefix, text, dist, sender)
    if prefix ~= Comm.PREFIX or type(sender) ~= "string" or isMe(sender) then return end
    local who, L = ns.Util.NormName(sender), Comm.LIMITS
    if type(text) ~= "string" or #text > L.maxBytes then refuse(who, "message too large"); return end
    if ns.Store.Blocked(who) or not Comm.Allow(who, #text) then return end
    if pending.n >= L.maxPending or pending.bytes + #text > L.maxPendingBytes then
        ns.Log("comm", "decode queue full, dropped a message from %s", who)
        return
    end
    pending.n, pending.bytes = pending.n + 1, pending.bytes + #text
    Comm.Job("receive", function()
        pending.n, pending.bytes = pending.n - 1, pending.bytes - #text
        Comm.OnMessage(prefix, text, dist, sender)
    end)
end

-- sender as the client gave it (replies and group checks use it as is); who = NormName(sender) is the identity
-- for blocks, strikes, logs and stored sources.
function Comm.OnMessage(prefix, text, dist, sender)
    if prefix ~= Comm.PREFIX or type(sender) ~= "string" or isMe(sender) then return end
    local who = ns.Util.NormName(sender)
    if ns.Store.Blocked(who) then return end
    local msg = Comm.Decode(text)
    if not msg or msg.v ~= Comm.PROTOCOL or type(msg.op) ~= "string" then
        ns.Log("comm", "unreadable message from %s via %s (%s bytes, %s)", who, tostring(dist),
            tostring(type(text) == "string" and #text), msg and ("protocol " .. tostring(msg.v)) or "did not decode")
        return
    end
    -- the box this message travels under: the channel decides, whispers say it themselves
    local ch = DIST_CH[dist] or msg.ch
    if DIST_CH[dist] and msg.ch ~= ch then ns.Log("comm", "%s: box %s doesn't match channel %s", who, msg.ch, dist); return end
    if not Comm.Enabled(ch) then ns.Log("comm", "%s from %s ignored: our %s box is off", msg.op, who, tostring(ch)); return end
    if not Comm.SenderFits(ch, sender, dist) then ns.Log("comm", "%s from %s ignored: not in our %s", msg.op, who, ch); return end
    ns.Log("comm", "got %s [%s] from %s via %s", msg.op, ch, who, dist)
    local d = BattleScoreDB
    if msg.op == "have" and type(msg.ids) == "table" then
        local want = {}
        for i, id in ipairs(msg.ids) do
            if i > HAVE_MAX or #want >= SEND_MAX then break end
            if type(id) == "string" and not d.matches[id] and not d.folded[id] and not d.alias[id]
                and not d.refused[id] then want[#want + 1] = id end
        end
        if #want > 0 then Comm.Send({ op = "want", ch = ch, ids = want }, "WHISPER", sender) end
    elseif msg.op == "want" and type(msg.ids) == "table" then
        for i, id in ipairs(msg.ids) do
            if i > SEND_MAX then break end
            local m = type(id) == "string" and d.matches[id]
            if m and recent(m.t) then
                local copy = {}
                for _, f in ipairs(FIELDS) do copy[f] = m[f] end
                Comm.Send({ op = "match", ch = ch, m = copy }, "WHISPER", sender)
            end
        end
    elseif msg.op == "stats" and type(msg.s) == "table" then
        local stored = 0
        for i, e in ipairs(msg.s) do
            if i > Comm.STATS_MAX then break end
            if type(e) == "table" and recent(e.t) and ns.Store.AddSharedStats(e, who) then stored = stored + 1 end
        end
        ns.Log("comm", "stats from %s: %d of %d stored", who, stored, #msg.s)
        if stored > 0 then recalcSoon() end
    elseif msg.op == "match" and type(msg.m) == "table" then
        local m = {}
        for _, f in ipairs(FIELDS) do m[f] = msg.m[f] end
        if type(m.t) ~= "number" or m.t > time() + 3600 then return end
        if not recent(m.t) then ns.Log("comm", "match from %s ignored: older than a month", who); return end
        -- older versions keyed players "Name Surname": respell, and remember the id they announce it under
        local okS, spelled = pcall(ns.Rating.MatchId, m)
        if not okS then spelled = nil end
        if type(m.players) == "table" then
            for _, p in ipairs(m.players) do
                if type(p) == "table" and type(p.key) == "string" then p.key = ns.Util.NormName(p.key) end
            end
        end
        local added = ns.Store.AddMatch(m, who)
        local okI, id = pcall(ns.Rating.MatchId, m)
        if not okI then id = nil end
        if spelled and id and spelled ~= id and (d.matches[id] or d.alias[id]) then d.alias[spelled] = d.alias[id] or id end
        if added then recalcSoon() end
    end
end

if AceComm then
    AceComm:Embed(Comm)
    Comm:RegisterComm(Comm.PREFIX, function(...) Comm.Receive(...) end)
end

ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(10, function() Comm.Job("announce", Comm.Announce) end) end)
-- bg box: right after the end (still waits for calm)
ns:On("ID_MATCH", function() C_Timer.After(1, function() Comm.Job("announce bg", function() Comm.Announce(true) end) end) end)
