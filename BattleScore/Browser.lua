-- Browser: every player BattleScore knows. Search, filter, sortable columns (Blizzard ScrollBox),
-- details of the selected player with their recent matches. Built from WhatTheDamage's Explorer.
-- Reads stored data only (no secret values), so it is safe in and out of combat.
local _, ns = ...
local R = ns.Rating

local B = {}
ns.Browser = B

B.FILTERS = {
    { id = "all", label = "Everyone" },
    { id = "stats", label = "With Statistics" },
    { id = "rated", label = "Rated in BGs" },
    { id = "mine", label = "In my battlegrounds" },
}
B.COLS = {
    { id = "name", label = "Player", width = 200 },
    { id = "class", label = "Class", width = 90 },
    { id = "final", label = "Score", width = 60, num = true },
    { id = "pct", label = "Win %", width = 60, num = true },
    { id = "team", label = "Win rate", width = 65, num = true },
    { id = "perf", label = "Perf.", width = 60, num = true },
    { id = "tier", label = "Tier", width = 40 },
    { id = "games", label = "BGs", width = 50, num = true },
    { id = "pn", label = "Rated", width = 50, num = true },
    { id = "last", label = "Last seen", width = 90, num = true },
}
local TIER_ORDER = { S = 6, A = 5, B = 4, C = 3, D = 2, E = 1 }

local function myPlayers()
    local set = {}
    for _, m in pairs(BattleScoreDB.matches) do
        if m.src == "self" or m.src == "psh" then for _, p in ipairs(m.players) do set[p.key] = true end end
    end
    return set
end

--- Rows for the table (pure data: tested offline).
function B.Rows(search, filter, sortCol, desc)
    local rows, mine = {}, filter == "mine" and myPlayers() or nil
    local q = search and search ~= "" and search:lower():gsub("%s+", "-") or nil -- "Name Surname" finds "Name-Surname"
    for key, r in pairs(BattleScoreDB.players) do
        local keep = ns.Display.HasData(r)
        if keep and q and not key:lower():find(q, 1, true) then keep = false end
        if keep and filter == "stats" and not r.verified then keep = false end
        if keep and filter == "rated" and (r.pn or 0) == 0 then keep = false end
        if keep and mine and not mine[key] then keep = false end
        if keep then rows[#rows + 1] = { key = key, r = r } end
    end
    if not sortCol then sortCol, desc = "last", true end -- default: most recently seen first
    local function val(row)
        if sortCol == "name" then return row.key:lower() end
        if sortCol == "class" then return row.r.class or "" end
        if sortCol == "tier" then return TIER_ORDER[row.r.tier or ""] or 0 end
        return row.r[sortCol] or -1
    end
    -- you are always first, whatever the sort; everyone else by the chosen column
    local me = ns.Util.FullName("player")
    table.sort(rows, function(a, b)
        if a.key == me then return b.key ~= me end
        if b.key == me then return false end
        local x, y = val(a), val(b)
        if x == y then return a.key < b.key end
        if desc then return x > y end
        return x < y
    end)
    if me and rows[1] and rows[1].key == me then rows[1].me = true end
    return rows
end

B.PAGE_SIZE = 100

--- One page of rows (your own row repeats at the top of every page). Returns rows, page, pages.
function B.Page(rows, page)
    local mine = rows[1] and rows[1].me and rows[1] or nil
    local first = mine and 2 or 1
    local others = #rows - first + 1
    local pages = math.max(1, math.ceil(others / B.PAGE_SIZE))
    page = math.max(1, math.min(page or 1, pages))
    local out = {}
    if mine then out[1] = mine end
    local from = first + (page - 1) * B.PAGE_SIZE
    for i = from, math.min(#rows, from + B.PAGE_SIZE - 1) do out[#out + 1] = rows[i] end
    return out, page, pages
end

--- The player's stored matches, newest first, with how each one moved their ratings:
-- { t, name, won, def, src, dTeam, dPerf, inStats } (dTeam = win rate rating change, dPerf = performance change).
-- Replays only the matches this player was in (other matches never change their rating), so it is cheap.
function B.History(key, max)
    local d = BattleScoreDB
    local list = {}
    for _, m in pairs(d.matches) do
        if not m.disputed then
            for _, p in ipairs(m.players) do
                if p.key == key then list[#list + 1] = { m = m, p = p }; break end
            end
        end
    end
    table.sort(list, function(a, b) return (a.m.t or 0) < (b.m.t or 0) end)
    local stats = { [key] = d.stats[key] }
    local sums = { [key] = d.summaries[key] }
    local prev = R.Recalc(stats, sums, {})[key] or { team = R.BASE, perf = R.BASE }
    local out, sofar = {}, {}
    for _, e in ipairs(list) do
        sofar[#sofar + 1] = e.m
        local now = R.Recalc(stats, sums, sofar)[key] or prev
        local st = d.stats[key]
        local inStats = st and (e.m.t or 0) <= (st.t or 0) and (e.m.winner == 0 or e.m.winner == 1)
        local dTeam = now.team - prev.team
        if inStats then
            -- already counted in their Statistics: show what this game contributes there (with vs without it)
            local _, _, tally = R.StatsTotals(st)
            local bgKey = R.BGKey(e.m.map)
            local won = e.m.winner == e.p.team
            local b = tally[bgKey] or tally.other
            if b and b.g > 1 then
                local with = R.TeamRatingBG(tally)
                b.g, b.w = b.g - 1, b.w - (won and 1 or 0)
                dTeam = with - R.TeamRatingBG(tally)
            end
        end
        out[#out + 1] = {
            t = e.m.t or 0, name = e.m.name or tostring(e.m.map), won = e.m.winner and (e.m.winner == e.p.team),
            def = R.IsDefender(e.p, e.m.map), src = e.m.src,
            dTeam = dTeam, dPerf = now.perf - prev.perf,
            inStats = inStats or nil, -- already part of their Statistics (dTeam = its share there)
        }
        prev = now
    end
    local newest = {}
    for i = #out, math.max(1, #out - (max or 10) + 1), -1 do newest[#newest + 1] = out[i] end
    return newest
end

local function delta(v)
    local n = v >= 0 and math.floor(v + 0.5) or -math.floor(-v + 0.5)
    if n == 0 then return "|cffaaaaaa±0|r" end
    return string.format("|cff%s%+d|r", n > 0 and "33ff66" or "ff5544", n)
end
B.Delta = delta

local function ago(t)
    if not t then return "" end
    local d = time() - t
    if d < 3600 then return string.format("%d min", d / 60) end
    if d < 86400 then return string.format("%d h", d / 3600) end
    return string.format("%d d", d / 86400)
end

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) or "ffffffff"
end

function B:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "BattleScoreBrowser", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(860, 620)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 4, -24); bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.96)
    local pos = ns.db.browser
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local p, _, _, x, y = s:GetPoint()
        pos.point, pos.x, pos.y = p, x, y
    end)
    f:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y)
    f.TitleText:SetText("BattleScore - Players")
    tinsert(UISpecialFrames, f:GetName())
    self.frame, self.filter, self.sortCol, self.sortDesc, self.page = f, "all", "last", true, 1

    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", 16, -32)
    search:HookScript("OnTextChanged", function(eb)
        local token = {}
        B.token = token
        C_Timer.After(0.25, function() if B.token == token then B.search, B.page = eb:GetText(), 1; B:Refresh() end end)
    end)

    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(180)
    dd:SetPoint("LEFT", search, "RIGHT", 14, 0)
    dd:SetupMenu(function(_, root)
        for _, fl in ipairs(B.FILTERS) do
            root:CreateRadio(fl.label, function() return B.filter == fl.id end,
                function() B.filter, B.page = fl.id, 1; B:Refresh() end)
        end
    end)
    local function pager(text, step)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(26, 22); b:SetText(text)
        b:SetScript("OnClick", function() B.page = (B.page or 1) + step; B:Refresh() end)
        return b
    end
    self.prev = pager("<", -1)
    self.prev:SetPoint("LEFT", dd, "RIGHT", 12, 0)
    self.next = pager(">", 1)
    self.next:SetPoint("LEFT", self.prev, "RIGHT", 2, 0)
    self.count = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    self.count:SetPoint("LEFT", self.next, "RIGHT", 10, 0)

    local x = 16
    for _, col in ipairs(B.COLS) do
        local h = CreateFrame("Button", nil, f)
        h:SetSize(col.width, 18)
        h:SetPoint("TOPLEFT", x, -60)
        local t = h:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        t:SetAllPoints(); t:SetJustifyH(col.num and "RIGHT" or "LEFT"); t:SetText(col.label)
        h:SetScript("OnClick", function()
            if B.sortCol == col.id then B.sortDesc = not B.sortDesc
            else B.sortCol, B.sortDesc = col.id, col.num and true or false end
            B.page = 1
            B:Refresh()
        end)
        x = x + col.width + 6
    end

    local tbg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    tbg:SetPoint("TOPLEFT", 12, -78); tbg:SetPoint("BOTTOMRIGHT", -28, 230)
    tbg:SetColorTexture(0, 0, 0, 0.6)
    local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 14, -80); box:SetPoint("BOTTOMRIGHT", -30, 232)
    local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0); bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(18)
    view:SetElementInitializer("Button", function(row, data) B:InitRow(row, data) end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    self.box = box

    local d = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    d:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -10); d:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    d:SetJustifyH("LEFT"); d:SetJustifyV("TOP"); d:SetHeight(210)
    d:SetText("Point at a player for details.")
    self.detail = d

    local opt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    opt:SetSize(80, 22); opt:SetText("Options"); opt:SetPoint("BOTTOMRIGHT", -12, 10)
    opt:SetScript("OnClick", function() ns.Options:Open() end)
    f:HookScript("OnShow", function() B:Refresh() end)
    f:Hide()
    return f
end

function B:InitRow(row, data)
    if not row.cells then
        row.cells = {}
        local x = 2
        for i, col in ipairs(B.COLS) do
            local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", x, 0); fs:SetWidth(col.width); fs:SetJustifyH(col.num and "RIGHT" or "LEFT")
            fs:SetWordWrap(false)
            row.cells[i] = fs
            x = x + col.width + 6
        end
        row.meBg = row:CreateTexture(nil, "BACKGROUND")
        row.meBg:SetAllPoints(); row.meBg:SetColorTexture(1, 0.82, 0, 0.12)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
        row:SetScript("OnClick", function(s) B:Select(s.data) end)
        row:SetScript("OnEnter", function(s) B:Hover(s.data) end)
        row:SetScript("OnLeave", function() B:Hover(nil) end)
    end
    row.data = data
    -- scrolling under a still cursor gives the hovered row new data without an OnEnter
    if row.IsMouseOver and row:IsMouseOver() then B:Hover(data) end
    row.meBg:SetShown(data.me == true)
    local r = data.r
    local function num(v) return v and string.format("%d", v + 0.5) or "" end
    local vals = {
        name = string.format("|c%s%s|r", classColor(r.class), ns.Util.ShowName(data.key)),
        class = r.class and (r.class:sub(1, 1) .. r.class:sub(2):lower()) or "",
        final = ns.Display.ScoreText(r),
        pct = ns.Display.WinText(r) or "",
        team = (r.games or 0) > 0 and R.Colored(r.team) or "",
        perf = r.est and string.format("|cff999999~%d|r", r.perf + 0.5) or R.Colored(r.perf),
        tier = r.tier and (r.est and ("|cff999999~" .. r.tier .. "|r") or string.format("|c%s%s|r", R.Hex(R.Color(r.perf)), r.tier)) or "",
        games = num(r.games), pn = num(r.pn), last = ago(r.last),
    }
    for i, col in ipairs(B.COLS) do row.cells[i]:SetText(vals[col.id] or "") end
end

B.HOVER_DELAY = 0.3 -- s the cursor must rest on a row before its details load (fast scrolling loads nothing)
local hoverGen = 0
--- Shows data's details once the cursor settles on it; nil (cursor left the list) just cancels the wait.
function B:Hover(data)
    hoverGen = hoverGen + 1
    if not data or (B.shown and B.shown.key == data.key) then return end
    local gen = hoverGen
    C_Timer.After(B.HOVER_DELAY, function()
        if gen == hoverGen and B.frame and B.frame:IsShown() then B:Select(data) end
    end)
end

function B:Select(data)
    if not data then return end
    hoverGen = hoverGen + 1 -- a click wins over a pending hover
    B.shown = data
    local head = string.format("|cffffd100%s|r  %s", ns.Util.ShowName(data.key), ns.Display.Line(data.r) or "")
    local lines = { head, ns.Display.Details(data.r) }
    local bgs = ns.Scanner.BGDetail(data.key)
    if bgs then lines[#lines + 1] = bgs end
    lines[#lines + 1] = ""
    for _, h in ipairs(B.History(data.key, 8)) do
        local wr = delta(h.dTeam)
        lines[#lines + 1] = string.format("%s  %-18s %s   win rate %s   performance %s%s%s", date("%d %b %H:%M", h.t), h.name,
            h.won == nil and "?" or (h.won and "|cff33ff66won|r" or "|cffff5544lost|r"), wr, delta(h.dPerf),
            h.def and "  defender" or "",
            (h.src ~= "self" and h.src ~= "psh") and ("  |cff888888from " .. ns.Util.ShowName(h.src) .. "|r") or "")
    end
    self.detail:SetText(table.concat(lines, "\n"))
end

function B:Refresh()
    if not (self.frame and self.frame:IsShown()) then return end
    local all = B.Rows(self.search, self.filter, self.sortCol, self.sortDesc)
    local rows, page, pages = B.Page(all, self.page)
    self.page = page
    self.box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    self.prev:SetEnabled(page > 1)
    self.next:SetEnabled(page < pages)
    local sortName = self.sortCol
    for _, c in ipairs(B.COLS) do if c.id == self.sortCol then sortName = c.label end end
    self.count:SetText(string.format("%d players  -  page %d/%d  -  by %s %s", #all, page, pages, sortName,
        self.sortDesc and "(high first)" or "(low first)"))
end

function B:Toggle()
    local f = self:Build()
    f:SetShown(not f:IsShown())
end

ns:On("ID_UPDATED", function() if B.frame and B.frame:IsShown() then B:Refresh() end end)
