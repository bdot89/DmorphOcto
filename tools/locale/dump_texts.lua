-- Runs the offline tests and writes every text DMorph drew (SetText, tooltip
-- lines, chat) to tools/locale/seen.txt, one per line (\n written as \\n).
-- Run like run_tests.lua, from the repository root.
DMORPH_TEXTS = {}
local realExit = os.exit
os.exit = function() end
dofile("tests/run_tests.lua")
os.exit = realExit
local list = {}
for text in pairs(DMORPH_TEXTS) do table.insert(list, text) end
table.sort(list)
local out = io.open("tools/locale/seen.txt", "w")
for i = 1, table.getn(list) do
	out:write((string.gsub(list[i], "\n", "\\n")), "\n")
end
out:close()
print(table.getn(list) .. " texts written to tools/locale/seen.txt")
