-- Prints PvPScore's in-game log from the SavedVariables file (written on /reload or logout).
-- Usage (repo root): tools\bin\lua5.1.exe tools\log.lua [lines] [category]
local n, cat = tonumber(arg[1]) or 80, arg[2]
local root = "E:/World of Warcraft/_forever_/WTF/Account/"
local p = io.popen('dir /b /s "' .. root:gsub("/", "\\") .. 'PvPScore.lua" 2>nul')
local best
for path in p:lines() do if path:find("\\Account\\[^\\]+\\SavedVariables\\PvPScore%.lua$") then best = path end end
p:close()
assert(best, "no PvPScore.lua under " .. root)
dofile(best)
local log = PvPScoreDB and PvPScoreDB.log or {}
local out = {}
for _, l in ipairs(log) do if not cat or l:find("%[" .. cat .. "%]") then out[#out + 1] = l end end
print(best .. "  (" .. #log .. " lines)")
for i = math.max(1, #out - n + 1), #out do print(out[i]) end
