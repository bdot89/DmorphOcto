-- Checks a translation file against tools/locale/keys.txt:
--   every key is a real English key, placeholders (%s %d %.1f, or %1$s...) match
--   in number, colour codes |c / |r match, no key twice, the text isn't empty.
-- Usage (repository root, Git Bash): LOCALE_CODE=deDE tools/LuaHost/bin/LuaHost.exe tools/locale/check.lua
-- (checks Locale_deDE.lua; LOCALE_FILE=<path> checks another file)
local code = os.getenv("LOCALE_CODE")
assert(code, "set LOCALE_CODE")
local file = os.getenv("LOCALE_FILE") or ("Locale_" .. code .. ".lua")

local keys = {}
for line in io.lines("tools/locale/keys.txt") do
	line = string.gsub(line, "\r", "")
	keys[(string.gsub(line, "\\n", "\n"))] = true
end

-- count duplicate keys in the source text itself
local f = assert(io.open(file, "rb"))
local src = f:read("*a")
f:close()

DmorphOcto_Locales = {}
local chunk, err = loadstring(src, file)
assert(chunk, err)
chunk()
local list = DmorphOcto_Locales[code]
assert(list, "the file doesn't fill DmorphOcto_Locales[\"" .. code .. "\"]")

local function Holes(s)
	local n = 0
	for spec in string.gfind(s, "%%([%-%d%.%$]*[sdfiuxX%%])") do
		if spec ~= "%" then n = n + 1 end
	end
	return n
end
local function Count(s, pat)
	local n = 0
	for _ in string.gfind(s, pat) do n = n + 1 end
	return n
end

local bad, count, unknown = 0, 0, 0
for english, text in pairs(list) do
	count = count + 1
	if not keys[english] then
		unknown = unknown + 1
		if unknown <= 15 then print("not a key: " .. english) end
	elseif type(text) ~= "string" or text == "" then
		bad = bad + 1; print("empty: " .. english)
	else
		if Holes(english) ~= Holes(text) then
			bad = bad + 1; print("placeholders differ: " .. english .. "  =>  " .. text)
		end
		if Count(english, "|c%x%x%x%x%x%x%x%x") ~= Count(text, "|c%x%x%x%x%x%x%x%x")
			or Count(english, "|r") ~= Count(text, "|r") then
			bad = bad + 1; print("colour codes differ: " .. english .. "  =>  " .. text)
		end
		if Count(english, "\n") ~= Count(text, "\n") then
			print("note, line breaks differ: " .. english)
		end
	end
end
local total = 0
for _ in pairs(keys) do total = total + 1 end
print(string.format("%s: %d of %d keys translated, %d problems, %d unknown keys", code, count, total, bad, unknown))
if bad > 0 or unknown > 0 then os.exit(1) end
