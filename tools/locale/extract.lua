-- Lists every English text DMorph can show, for the translations (Locale.lua).
-- Reads the addon's Lua files, finds string literals and the texts made by
-- joining literals with other values ("Size: " .. n .. "%."), which become
-- templates with %s where the value goes. format() strings are kept as they
-- are (their %d / %s / %.1f stay). Writes tools/locale/keys.txt, one key per
-- line, \n written as \\n.
-- Run from the repository root: tools\LuaHost\bin\LuaHost.exe tools/locale/extract.lua

local FILES = { "DmorphOcto.lua", "UI.lua", "TricksUI.lua", "Tricks.lua", "PvP.lua", "Share.lua",
	"Shop.lua", "TargetMorph.lua", "Locale.lua", "HdCore.lua", "HdUI.lua" }

-- Tokens: { t = "str" | "name" | "op" | "num", v = text }
local function Tokens(src)
	local list, i, n = {}, 1, string.len(src)
	while i <= n do
		local c = string.sub(src, i, i)
		if string.find(c, "%s") then
			i = i + 1
		elseif string.sub(src, i, i + 1) == "--" then
			local _, _, eq = string.find(src, "^%[(=*)%[", i + 2)
			if eq then
				local _, e = string.find(src, "%]" .. eq .. "%]", i, false)
				i = (e or n) + 1
			else
				local e = string.find(src, "\n", i, true)
				i = (e or n) + 1
			end
		elseif c == "\"" or c == "'" then
			local j, out = i + 1, {}
			while j <= n do
				local d = string.sub(src, j, j)
				if d == "\\" then
					local e = string.sub(src, j + 1, j + 1)
					if e == "n" then table.insert(out, "\n")
					elseif e == "t" then table.insert(out, "\t")
					elseif string.find(e, "%d") then
						local _, e2, digits = string.find(src, "^(%d%d?%d?)", j + 1)
						table.insert(out, string.char(tonumber(digits)))
						j = e2 - 1
					else table.insert(out, e) end
					j = j + 2
				elseif d == c then
					break
				else
					table.insert(out, d)
					j = j + 1
				end
			end
			table.insert(list, { t = "str", v = table.concat(out) })
			i = j + 1
		elseif string.find(src, "^%[=*%[", i) then
			local _, _, eq = string.find(src, "^%[(=*)%[", i)
			local s = i + string.len(eq) + 2
			local e1, e2 = string.find(src, "%]" .. eq .. "%]", s)
			table.insert(list, { t = "longstr", v = string.sub(src, s, (e1 or n) - 1) })
			i = (e2 or n) + 1
		elseif string.find(c, "[%a_]") then
			local _, e = string.find(src, "^[%w_]+", i)
			table.insert(list, { t = "name", v = string.sub(src, i, e) })
			i = e + 1
		elseif string.find(c, "%d") then
			local _, e = string.find(src, "^[%w%.]+", i)
			table.insert(list, { t = "num", v = string.sub(src, i, e) })
			i = e + 1
		else
			local three, two = string.sub(src, i, i + 2), string.sub(src, i, i + 1)
			if three == "..." then
				table.insert(list, { t = "op", v = three }); i = i + 3
			elseif two == ".." or two == "==" or two == "~=" or two == "<=" or two == ">=" then
				table.insert(list, { t = "op", v = two }); i = i + 2
			else
				table.insert(list, { t = "op", v = c }); i = i + 1
			end
		end
	end
	return list
end

local OPEN = { ["("] = ")", ["{"] = "}", ["["] = "]" }
local CLOSE = { [")"] = "(", ["}"] = "{", ["]"] = "[" }
local STOP = { [","] = 1, ["="] = 1, [";"] = 1, ["=="] = 1, ["~="] = 1, ["<"] = 1, [">"] = 1, ["<="] = 1,
	[">="] = 1, [".."] = 1 }
local STOPWORD = { ["and"] = 1, ["or"] = 1, ["return"] = 1, ["then"] = 1, ["do"] = 1, ["else"] = 1,
	["elseif"] = 1, ["if"] = 1, ["local"] = 1, ["end"] = 1, ["while"] = 1, ["until"] = 1, ["in"] = 1,
	["for"] = 1, ["function"] = 1, ["repeat"] = 1 }

local function IsStop(tok)
	return (tok.t == "op" and STOP[tok.v]) or (tok.t == "name" and STOPWORD[tok.v])
end

-- The operand that ends at token k (walking back) -> first index.
local function OperandBack(toks, k)
	local depth, i = 0, k
	while i >= 1 do
		local tok = toks[i]
		if tok.t == "op" and CLOSE[tok.v] then
			depth = depth + 1
		elseif tok.t == "op" and OPEN[tok.v] then
			if depth == 0 then return i + 1 end
			depth = depth - 1
		elseif depth == 0 and IsStop(tok) then
			return i + 1
		end
		i = i - 1
	end
	return 1
end

-- The operand that starts at token k (walking on) -> last index.
local function OperandOn(toks, k, n)
	local depth, i = 0, k
	while i <= n do
		local tok = toks[i]
		if tok.t == "op" and OPEN[tok.v] then
			depth = depth + 1
		elseif tok.t == "op" and CLOSE[tok.v] then
			if depth == 0 then return i - 1 end
			depth = depth - 1
		elseif depth == 0 and IsStop(tok) then
			-- "function" opens a block; never part of a text operand
			return i - 1
		end
		i = i + 1
	end
	return n
end

local keys, order = {}, {}
local function Add(text)
	if not keys[text] then
		keys[text] = true
		table.insert(order, text)
	end
end

-- A literal that is a text for people, not a key, path, event or pattern.
local function Wordy(s)
	if not string.find(s, "%a%a") then return false end
	if string.find(s, "\\") and not string.find(s, "\n") then return false end -- paths
	if string.find(s, "^[%u%d_]+$") then return false end -- EVENTS, KEYS
	if string.find(s, "^[%l%d_]+$") and string.len(s) < 3 then return false end
	if string.find(s, "^Interface") or string.find(s, "%.blp$") or string.find(s, "%.m2$") then return false end
	if string.find(s, "%%[%a]") and not string.find(s, " ") then return false end -- patterns
	if string.find(s, "^%^") or string.find(s, "%$$") then return false end -- patterns
	if string.find(s, "^[%a_][%w_]*$") and string.find(s, "%u") and string.find(s, "%l%u") then return false end -- CamelCase names
	if string.find(s, "^DmorphOcto") or string.find(s, "^Dmorph[%u_]") then return false end
	if string.find(s, "^[%l_]+$") then return "lower" end -- single lowercase word: maybe
	return true
end

for _, file in ipairs(FILES) do
	local f = assert(io.open(file, "rb"))
	local src = f:read("*a")
	f:close()
	local toks = Tokens(src)
	local n = table.getn(toks)
	local inChain = {}
	-- chains joined by ..
	for k = 1, n do
		if toks[k].t == "op" and toks[k].v == ".." and not inChain[k] then
			local first = OperandBack(toks, k - 1)
			-- walk on over every following .. operand
			local parts, i = {}, first
			local hasLit = false
			while true do
				local last
				if i == first then
					last = k - 1
				else
					last = OperandOn(toks, i, n)
				end
				if last == i and (toks[i].t == "str" or toks[i].t == "longstr") then
					table.insert(parts, { lit = toks[i].v })
					hasLit = true
				elseif last >= i and toks[i].t == "op" and toks[i].v == "(" and last == i + 2
					and toks[i + 1].t == "str" then
					table.insert(parts, { lit = toks[i + 1].v })
					hasLit = true
				else
					table.insert(parts, { val = true })
				end
				local nxt = last + 1
				if nxt <= n and toks[nxt].t == "op" and toks[nxt].v == ".." then
					inChain[nxt] = true
					i = nxt + 1
				else
					break
				end
			end
			if hasLit then
				local out, words = {}, false
				for _, p in ipairs(parts) do
					if p.lit then
						table.insert(out, (string.gsub(p.lit, "%%", "%%%%")))
						if string.find(p.lit, "%a%a") then words = true end
					else
						-- two values in a row read as one
						if out[table.getn(out)] ~= "%s" then
							table.insert(out, "%s")
						end
					end
				end
				local t = table.concat(out)
				-- colour codes and prefixes alone are not texts
				local bare = string.gsub(t, "|c%x%x%x%x%x%x%x%x", "")
				bare = string.gsub(bare, "|r", "")
				if words and Wordy(bare) and not string.find(t, "^%%s$") then
					Add(t)
				end
			end
		end
	end
	-- every literal on its own
	for k = 1, n do
		local tok = toks[k]
		if tok.t == "str" or tok.t == "longstr" then
			local w = Wordy(tok.v)
			-- skip table keys like ["Foo"] = and Lua patterns passed to strfind
			local prev = toks[k - 1]
			local prev2 = toks[k - 2]
			local isPattern = prev and prev.t == "op" and prev.v == "," and prev2
				and (prev2.t == "name" or prev2.t == "op") and false
			if w == true and not isPattern then
				Add(tok.v)
			elseif w == "lower" then
				Add("?" .. tok.v)
			end
		end
	end
end

-- texts seen at run time (tests) that no rule found: keep if literal-free?
local out = io.open("tools/locale/keys.txt", "wb")
local count = 0
for _, k in ipairs(order) do
	if string.sub(k, 1, 1) ~= "?" then
		out:write((string.gsub(k, "\n", "\\n")), "\n")
		count = count + 1
	end
end
out:close()
-- single lowercase words go to a side list (most are keys, some are texts)
local low = io.open("tools/locale/lower.txt", "wb")
for _, k in ipairs(order) do
	if string.sub(k, 1, 1) == "?" then low:write(string.sub(k, 2), "\n") end
end
low:close()
print(count .. " keys")
