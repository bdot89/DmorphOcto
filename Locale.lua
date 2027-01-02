-- DMorph translations (4.5.0).
--
-- DMorph's code writes English. This file translates text as it is drawn, so
-- the window's code stays as it is:
--   * frames named DmorphOcto* and every frame made inside one are marked;
--     their font strings' and buttons' SetText translate first,
--   * GameTooltip translates while its owner is a marked frame,
--   * DMorph's chat lines and pop-ups call DmorphOcto_T.
-- DmorphOcto_T(text): exact texts from the language's table, else templates
-- (keys with %s / %d / %.1f: "Size: %s%%."). A template's values are translated
-- too when the table has them ("on" / "off"). Unknown text stays English.
--
-- Languages: Locale_<code>.lua files fill DmorphOcto_Locales[code] = { [english] = text }.
-- In a translation, %s (or %d...) take the values in order; %1$s, %2$s put them
-- in another order. Colour codes |cffxxxxxx..|r are part of the text.
--
-- Which language: DmorphOctoAccount.lang ("auto" = the client's, GetLocale()).
-- Changing it needs a /reload (texts already drawn stay).

DmorphOcto_Locales = DmorphOcto_Locales or {}

local L = {}
DmorphOcto_L = L

-- Languages that have a Locale_ file (filled at load, kept after the unused tables go).
L.available = { enUS = true }
setmetatable(L.available, { __index = function(t, code) return DmorphOcto_Locales[code] and true or nil end })

L.NAMES = {
	{ "auto", "Auto (game language)" },
	{ "enUS", "English" },
	{ "deDE", "Deutsch" },
	{ "frFR", "Français" },
	{ "esES", "Español" },
	{ "ruRU", "Русский" },
	{ "koKR", "한국어" },
	{ "zhCN", "简体中文" },
	{ "zhTW", "繁體中文" },
}
-- Languages whose letters FiraSans (DMorph's font) doesn't have: the game's font is used.
L.CJK = { koKR = true, zhCN = true, zhTW = true }

local exact -- the language's table, nil = English (nothing to do)
local templates, byFirst, wild
local built -- the language they were made for
local cache, cacheCount = {}, 0

-- The language the client was started in, en for enGB too.
local function ClientLang()
	local lang = GetLocale and GetLocale() or "enUS"
	if lang == "enGB" then
		lang = "enUS"
	end
	if lang == "esMX" then
		lang = "esES"
	end
	return lang
end

-- %s / %d / %.1f / %3d in an English key -> a Lua pattern capture.
local function ToPattern(key)
	local out, i, n, caps, letters, plural = {}, 1, strlen(key), 0, 0, nil
	while i <= n do
		local c = strsub(key, i, i)
		if c == "%" then
			local _, e = strfind(key, "^%%[%-%d%.]*[sdfiuxX]", i)
			if e then
				table.insert(out, "\001")
				caps = caps + 1
				-- "enchant%s": an English plural ending, dropped in other languages
				if i > 2 and strfind(strsub(key, i - 2, i - 1), "^%a%l$") then
					plural = plural or {}
					plural[caps] = true
				end
				i = e + 1
			elseif strsub(key, i + 1, i + 1) == "%" then
				table.insert(out, "%%")
				i = i + 2
			else
				table.insert(out, "%%")
				i = i + 1
			end
		else
			if strfind(c, "[%^%$%(%)%.%[%]%*%+%-%?]") then
				table.insert(out, "%" .. c)
			else
				if strfind(c, "%a") then
					letters = letters + 1
				end
				table.insert(out, c)
			end
			i = i + 1
		end
	end
	if caps == 0 then
		return nil
	end
	-- Short literal parts ("%s of %s", "%s: %s") would match names; their values must be numbers.
	local nth = 0
	local cap = letters < 6 and "([%d%.,%%]+)" or "(.-)"
	local pattern = "^" .. string.gsub(table.concat(out), "\001", function()
		nth = nth + 1
		return plural and plural[nth] and "(%l*)" or cap
	end) .. "$"
	-- the longest plain piece, checked with a plain find before the pattern
	local longest = ""
	for piece in string.gfind(string.gsub(key, "%%[%-%d%.]*[sdfiuxX]", "\001"), "[^\001]+") do
		if strlen(piece) > strlen(longest) then
			longest = piece
		end
	end
	return pattern, caps, (string.gsub(longest, "%%%%", "%%")), plural
end

local function Build(lang)
	local list = DmorphOcto_Locales[lang]
	built = lang
	if not list or lang == "enUS" then
		exact, templates, byFirst, wild = nil, nil, nil, nil
		return
	end
	-- the language's own table is the lookup (no copy)
	exact, templates, byFirst, wild = list, {}, {}, {}
	for english, text in pairs(list) do
		if type(english) == "string" and type(text) == "string" and text ~= "" then
			local pattern, caps, longest, plural = ToPattern(english)
			if pattern then
				local t = { pattern = pattern, caps = caps, longest = longest, text = text, size = strlen(english),
					plural = plural }
				table.insert(templates, t)
				local first = strsub(english, 1, 1)
				if first == "%" then
					table.insert(wild, t)
				else
					byFirst[first] = byFirst[first] or {}
					table.insert(byFirst[first], t)
				end
			end
		end
	end
	-- longer templates first: "Skin for all your mounts: %s" before "%s: %s"
	local function longer(a, b)
		return a.size > b.size
	end
	table.sort(wild, longer)
	for _, bucket in pairs(byFirst) do
		table.sort(bucket, longer)
	end
	cache, cacheCount = {}, 0
end

-- Puts values into a translated template: %s / %d... in order, or %1$s, %2$s.
local function Fill(text, values)
	-- %1$s first (marked \002<n>\003, so a value holding "%" is safe), then the rest in order
	text = string.gsub(text, "%%(%d)%$[%-%d%.]*[sdfiuxX]", "\002%1\003")
	local nextValue = 0
	text = string.gsub(text, "%%([%-%d%.]*[sdfiuxX%%])", function(spec)
		if spec == "%" then
			return "\004"
		end
		nextValue = nextValue + 1
		return "\002" .. nextValue .. "\003"
	end)
	text = string.gsub(text, "\002(%d+)\003", function(index)
		return values[tonumber(index)] or ""
	end)
	return (string.gsub(text, "\004", "%%"))
end

local Translate -- below; a template's values are translated with it too

local function Try(list, s)
	if not list then
		return
	end
	for i = 1, table.getn(list) do
		local t = list[i]
		if t.longest == "" or strfind(s, t.longest, 1, true) then
			local found = { strfind(s, t.pattern) }
			if found[1] then
				local values = {}
				for c = 1, t.caps do
					local v = found[c + 2]
					if t.plural and t.plural[c] and (v == "s" or v == "es") then
						v = ""
					end
					values[c] = v and (exact[v] or (strlen(v) < strlen(s) and Translate(v))) or v
				end
				return Fill(t.text, values)
			end
		end
	end
end

function Translate(s)
	if not exact or type(s) ~= "string" or s == "" then
		return s
	end
	local done = cache[s]
	if done then
		return done
	end
	local out = exact[s]
	if not out and strfind(s, "%a") then
		out = Try(byFirst[strsub(s, 1, 1)], s) or Try(wild, s)
	end
	out = out or s
	if cacheCount > 4000 then
		cache, cacheCount = {}, 0
	end
	cache[s] = out
	cacheCount = cacheCount + 1
	return out
end

DmorphOcto_T = Translate
L.T = Translate

function L.Active()
	return exact ~= nil
end

-- Builds the table again (the language setting or a Locale_ file changed).
function L.Reload()
	Build(L.Current())
end

-- The language picked in the settings ("auto" -> the client's).
function L.GetSetting()
	local a = DmorphOctoAccount
	return a and a.lang or "auto"
end

function L.Current()
	local want = L.GetSetting()
	if want == "auto" then
		want = ClientLang()
	end
	if not L.available[want] then
		want = "enUS"
	end
	return want
end

function L.NameOf(code)
	for i = 1, table.getn(L.NAMES) do
		if L.NAMES[i][1] == code then
			return L.NAMES[i][2]
		end
	end
	return code
end

-- True when DMorph's text needs the game's own font (Chinese, Korean).
function L.UseGameFont()
	return L.CJK[L.Current()] and true or false
end

-- Saves the choice; returns ok, message. The window keeps its texts until /reload.
function L.Set(code)
	code = code or "auto"
	local known = false
	for i = 1, table.getn(L.NAMES) do
		if strlower(L.NAMES[i][1]) == strlower(code) then
			code, known = L.NAMES[i][1], true
		end
	end
	if not known then
		return false, "Languages: auto, enUS, deDE, frFR, esES, ruRU, koKR, zhCN, zhTW."
	end
	DmorphOctoAccount = DmorphOctoAccount or {}
	DmorphOctoAccount.lang = code ~= "auto" and code or nil
	Build(L.Current())
	local msg = "Language: " .. L.NameOf(code) .. ". Type /reload to redraw the window."
	if L.CJK[L.Current()] and not L.CJK[ClientLang()] then
		msg = msg .. " Chinese and Korean letters only show on a Chinese or Korean game client."
	end
	return true, msg
end

-- Marking frames -------------------------------------------------------------

local function WrapFontString(fs)
	if not fs or fs.dmLText then
		return fs
	end
	local set = fs.SetText
	fs.dmLText = set
	fs.SetText = function(self, text, a1, a2, a3, a4)
		return set(self, Translate(text), a1, a2, a3, a4)
	end
	return fs
end

local function Mark(f)
	if not f or f.dmL then
		return f
	end
	f.dmL = true
	local make = f.CreateFontString
	if make then
		f.CreateFontString = function(self, name, layer, font)
			return WrapFontString(make(self, name, layer, font))
		end
	end
	-- Buttons draw their own text; edit boxes hold what people type.
	local kind = f.GetObjectType and f:GetObjectType()
	if f.SetText and kind ~= "EditBox" then
		local set = f.SetText
		f.SetText = function(self, text, a1, a2, a3, a4)
			return set(self, Translate(text), a1, a2, a3, a4)
		end
	end
	return f
end

L.Mark = Mark

-- Hooks CreateFrame once per game (a second load of this file, as the offline
-- tests do, finds DMORPH_L_CREATEFRAME and keeps it; it asks DmorphOcto_L, the
-- newest load, each time) and GameTooltip once per tooltip.
local function Hook()
	if CreateFrame ~= DMORPH_L_CREATEFRAME then
		local create = CreateFrame
		CreateFrame = function(kind, name, parent, inherits)
			local f = create(kind, name, parent, inherits)
			if f and ((parent and type(parent) == "table" and parent.dmL)
				or (type(name) == "string" and strfind(name, "^Dmorph"))) and DmorphOcto_L then
				DmorphOcto_L.Mark(f)
			end
			return f
		end
		DMORPH_L_CREATEFRAME = CreateFrame
	end
	local tip = GameTooltip
	if tip and not tip.dmLHooked then
		tip.dmLHooked = true
		local setOwner, setText, addLine, addDouble = tip.SetOwner, tip.SetText, tip.AddLine, tip.AddDoubleLine
		local ours = false
		tip.SetOwner = function(self, owner, a1, a2, a3)
			ours = exact and owner and type(owner) == "table" and owner.dmL and true or false
			return setOwner(self, owner, a1, a2, a3)
		end
		if setText then
			tip.SetText = function(self, text, a1, a2, a3, a4, a5)
				if ours then
					text = Translate(text)
				end
				return setText(self, text, a1, a2, a3, a4, a5)
			end
		end
		if addLine then
			tip.AddLine = function(self, text, a1, a2, a3, a4)
				if ours then
					text = Translate(text)
				end
				return addLine(self, text, a1, a2, a3, a4)
			end
		end
		if addDouble then
			tip.AddDoubleLine = function(self, left, right, a1, a2, a3, a4, a5, a6, a7)
				if ours then
					left, right = Translate(left), Translate(right)
				end
				return addDouble(self, left, right, a1, a2, a3, a4, a5, a6, a7)
			end
		end
	end
end

-- DMorph's pop-ups (StaticPopupDialogs DMORPHOCTO_*), once the language is known.
local function TranslatePopups()
	if not exact or not StaticPopupDialogs then
		return
	end
	for key, dialog in pairs(StaticPopupDialogs) do
		if type(key) == "string" and strfind(key, "^DMORPHOCTO_") and type(dialog) == "table" and not dialog.dmL then
			dialog.dmL = true
			dialog.text = Translate(dialog.text)
			dialog.button1 = Translate(dialog.button1)
			dialog.button2 = Translate(dialog.button2)
		end
	end
end

L.TranslatePopups = TranslatePopups

-- Start: the client's language now (frames made before the saved variables
-- load are already marked), the saved choice once they're in.
Build(L.Current())
Hook()

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	if event == "ADDON_LOADED" and arg1 == "DmorphOcto" then
		if L.Current() ~= built then
			Build(L.Current()) -- the saved choice isn't the client's language
		end
		-- Only the language in use stays in memory (the others are ~110 KB of text each);
		-- another one picked later loads with the /reload it needs anyway.
		for code in pairs(DmorphOcto_Locales) do
			rawset(L.available, code, true)
		end
		local keep = L.Current()
		for code in pairs(DmorphOcto_Locales) do
			if code ~= keep then
				DmorphOcto_Locales[code] = nil
			end
		end
	elseif event == "PLAYER_LOGIN" then
		TranslatePopups()
	end
end)
