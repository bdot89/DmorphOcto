-- The HD packs' switch (hdswitch-addon\HDSwitch and DMorph's HD page) against a made-up DLL:
--   tools\LuaHost\bin\LuaHost.exe tests/hd.lua
-- Three players: HD Switch alone, DMorph alone, both.
dofile("tests/mock_wow.lua")
Mock.ResetUI()
local passed, failed = 0, 0
local function check(ok, what)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAILED: " .. what)
	end
end
local function read(path)
	local f = assert(io.open(path, "rb"))
	local s = f:read("*a")
	f:close()
	return (string.gsub(s, "\r", ""))
end

-- The made-up DLL ------------------------------------------------------------
local LETTERS, state, calls, memory, locked = "", {}, {}, {}, false
local function Dll(letters, many)
	LETTERS, state, locked = letters, {}, false
	calls = { set = 0, many = 0, refresh = 0, memory = 0 }
	memory = { 2000, 2095, 700, 4095 }
	for i = 1, strlen(letters) do
		state[strsub(letters, i, i)] = true
	end
	function HDPack_List()
		local t = {}
		for i = 1, strlen(LETTERS) do
			local l = strsub(LETTERS, i, i)
			table.insert(t, l)
			table.insert(t, state[l])
		end
		return unpack(t)
	end
	function HDPack_Set(l, on) calls.set = calls.set + 1 state[l] = on == 1 return true end
	HDPack_SetMany = many and function(on, off)
		calls.many = calls.many + 1
		for i = 1, strlen(on) do state[strsub(on, i, i)] = true end
		for i = 1, strlen(off) do state[strsub(off, i, i)] = false end
	end or nil
	function HDPack_Refresh() calls.refresh = calls.refresh + 1 return 12 end
	function HDPack_Info() return "1.2.7", true, "ok", locked end
	HDPack_Memory = many and function() calls.memory = calls.memory + 1 return unpack(memory) end or nil
	HDPack_LastRefresh = many and function() if calls.refresh > 0 then return 1.44, 812, 96 end return 0, 0, 0 end or nil
end
local function On()
	local s = ""
	for i = 1, strlen(LETTERS) do
		local l = strsub(LETTERS, i, i)
		if state[l] then s = s .. l end
	end
	return s
end
local inside, kind
function IsInInstance() return inside, kind end
local function Zone(where)
	Mock.Fire("PLAYER_LEAVING_WORLD")
	inside, kind = where ~= nil, where or "none"
	Mock.Fire("PLAYER_ENTERING_WORLD")
	Mock.Tick(0.5)
end
local loaded = {}
function IsAddOnLoaded(name) return loaded[name] end
local function LoadHd()
	local dir = "hdswitch-addon/HDSwitch/"
	for line in io.lines(dir .. "HDSwitch.toc") do
		line = string.gsub(line, "\r", "")
		if line ~= "" and not strfind(line, "^##") then
			dofile(dir .. line)
		end
	end
	loaded.HDSwitch = true
end
local function Start(letters, many, hd, dmorph, off)
	for key in pairs(_G) do
		if type(key) == "string" and (strfind(key, "^HDSwitch") or key == "HdSwitchCore") and key ~= "HDSwitchDB" then
			_G[key] = nil
		end
	end
	Mock.ResetUI()
	loaded = {}
	Dll(letters, many)
	for l in pairs(state) do state[l] = not off end
	if dmorph then
		Mock.LoadAddon("DmorphOcto.toc")
	else
		DmorphOcto = nil
	end
	if hd then
		LoadHd()
	end
	Mock.Fire("VARIABLES_LOADED")
	Zone(nil)
end
local function Chat(text)
	for _, line in ipairs(Mock.chat) do
		if strfind(type(line) == "table" and (line.text or line[1] or "") or line, text, 1, true) then
			return true
		end
	end
end

-- the row or button of a pack, in either window
local function Pack(letter, dmorph)
	for i = 1, 30 do
		local b = getglobal((dmorph and "DmorphOctoHdPack" or "HDSwitchRow") .. i)
		if b and b:IsShown() and (b.pack or b.letter) == letter then
			return b, i
		end
	end
end

-- HD Switch alone --------------------------------------------------------------
HDSwitchDB, DmorphOctoAccount = nil, nil
local ALL = "ABCDEGHMRST"
Start(ALL, true, true, false)
local Core = HdSwitchCore
check(Core.GetPreset() == "all", "all on at the start")
check(calls.refresh == 0 and calls.many == 0 and calls.set == 0, "entering the world switches nothing by itself")
check(HDSwitchMinimapButton:IsShown(), "minimap button")
Core.Set("B", false)
Core.Set("D", false)
check(calls.refresh == 0, "a refresh waits for more clicks")
Mock.Tick(0.2)
Core.Set("E", false)
Mock.Tick(0.2)
check(calls.refresh == 0, "and again")
Mock.Tick(0.2)
check(calls.refresh == 1 and On() == "ACGHMRST", "three clicks, one refresh: " .. calls.refresh .. " " .. On())
local many = calls.many
Core.SetPreset("world")
check(On() == "BDEHMRS" and calls.many == many + 1 and calls.set == 0, "world only, in one call: " .. On())
check(Core.GetPreset() == "world", "world only is recognised")
Core.SetPreset("figures")
check(On() == "ACGHST" and Core.GetPreset() == "figures", "characters only: " .. On())
Core.SetPreset("off")
check(On() == "" and Core.GetPreset() == "off", "original game")
many = calls.many
Core.SetPreset("off")
check(calls.many == many, "nothing to change, nothing called")
Core.SetPreset("all")
check(On() == ALL, "everything")
Core.Set("S", false)
Core.Toggle()
check(On() == "", "toggle off")
Core.Toggle()
check(On() == "ABCDEGHMRT", "toggle on brings the selection back: " .. On())
Core.Set("S", true)
Mock.Tick(1)

-- clicks during a loading screen wait for the world
local before = calls.refresh
Mock.Fire("PLAYER_LEAVING_WORLD")
Core.Set("B", false)
Mock.Tick(5)
check(calls.refresh == before, "no refresh in a loading screen")
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.1)
check(calls.refresh == before, "not at once after it either")
Mock.Tick(0.3)
check(calls.refresh == before + 1, "but soon")
Core.Set("B", true)
Mock.Tick(1)

-- raids
before = calls.refresh
Zone("raid")
check(On() == ALL and calls.refresh == before, "raids change nothing unless asked")
Zone(nil)
Core.SetAuto("raid", "figures")
check(On() == ALL, "outside: nothing yet")
Zone("raid")
check(On() == "BDEHMRS", "in the raid: original characters: " .. On())
check(Chat("Raid: original characters until you leave."), "says so once")
Zone("raid")
check(On() == "BDEHMRS", "another raid right after: the same")
Zone(nil)
check(On() == ALL, "out: everything back: " .. On())
check(HDSwitchDB.before == nil and HDSwitchDB.set == nil, "nothing left over")
Zone("raid")
Core.Set("A", true)
Core.Set("B", false)
Mock.Tick(1)
Zone(nil)
check(On() == "ACDEGHMRST", "switched by hand in the raid stays: " .. On())
Core.Set("B", true)
Zone("raid")
Core.SetAuto("raid", "off")
check(On() == "", "another choice while in there works at once: " .. On())
Core.SetAuto("raid", nil)
check(On() == ALL, "and turned off it comes back: " .. On())
Core.SetAuto("battle", "off")
Zone("pvp")
check(On() == "", "battleground")
-- log out in there, come back outside on another character
Start(ALL, true, true, false, true)
Core = HdSwitchCore
check(On() == ALL, "logged out in a battleground: back at the next login outside: " .. On())
Core.SetAuto("battle", nil)
Zone("party")
check(On() == ALL, "dungeons are left alone")
Zone(nil)

-- a matter of taste
Start("ACGTBWY", true, true, false)
Core = HdSwitchCore
Core.Set("Y", false)
Core.SetPreset("world")
check(On() == "B", "world only: " .. On())
Core.SetPreset("figures")
check(On() == "ACGTW", "what was off by choice stays off: " .. On())
check(Core.GetPreset() == "figures", "still characters only")

-- memory
Start(ALL, true, true, false)
Core = HdSwitchCore
local asked = calls.memory
for i = 1, 100 do Mock.Tick(0.1) end
check(calls.memory == asked, "memory isn't looked at all the time")
check(not Chat("memory left"), "room enough: no word")
memory = { 3850, 245, 60, 4095 }
Zone(nil)
check(Chat("245 MB of memory left"), "nearly full: says so")
local lines = table.getn(Mock.chat)
Zone(nil)
check(table.getn(Mock.chat) == lines, "only once")
Core.SetMemoryWarning(false)
Mock.ResetUI()
Core.MemoryCheck()
check(table.getn(Mock.chat) == 0, "turned off: no word")
Core.SetMemoryWarning(true)

-- the window
Start(ALL, true, true, false)
Core = HdSwitchCore
SlashCmdList.HDSWITCH("")
check(HDSwitchPanel:IsShown() and HDSwitchRow11:IsShown() and not HDSwitchRow12, "a row for each pack")
check(HDSwitchPanel.memory.text.text == "Memory: 2.0 of 4 GB used", "memory text: " .. tostring(HDSwitchPanel.memory.text.text))
check(Pack("B") == HDSwitchRow1 and Pack("S") == HDSwitchRow6 and Pack("A") == HDSwitchRow7 and Pack("H") == HDSwitchRow11, "two columns: the world first, then the characters")
check(not Core.LastText(), "no last switch yet")
check(not HDSwitchPanel.open:IsShown() and not HDSwitchDmorph1:IsShown(), "no DMorph: nothing of it")
Pack("B").checked = nil
Mock.Click(Pack("B"))
Mock.Tick(1)
check(On() == "ACDEGHMRST" and Pack("B").checked == nil, "a click on a row")
check(Core.LastText() == "1.4 seconds", "last switch: " .. tostring(Core.LastText()))
Mock.RunScript(HDSwitchMemory, "OnEnter")
Mock.RunScript(HDSwitchMemory, "OnLeave")
for i = 1, 11 do
	Mock.RunScript(getglobal("HDSwitchRow" .. i), "OnEnter")
end
Mock.Click(HDSwitchPanel.presets[1])
check(Pack("B").checked == 1 and HDSwitchPanel.presets[1].locked, "everything, and the button stays lit")
Mock.Click(HDSwitchPanel.places[1])
check(HDSwitchDB.raid == "figures" and HDSwitchPanel.places[1].text == "In raids: original characters", "raids: next choice: " .. tostring(HDSwitchPanel.places[1].text))
Mock.Click(HDSwitchPanel.places[1])
Mock.Click(HDSwitchPanel.places[1])
check(HDSwitchDB.raid == nil, "and round again")
HDSwitchMinimapCheck.checked = nil
Mock.Click(HDSwitchMinimapCheck)
check(not HDSwitchMinimapButton:IsShown() and HDSwitchDB.noMinimap, "minimap button hidden")
Start(ALL, true, true, false)
check(not HDSwitchMinimapButton:IsShown(), "and after the next login too")
HDSwitchDB.noMinimap = nil
for _, f in ipairs({ "OnEnter", "OnLeave" }) do
	Mock.RunScript(HDSwitchMinimapButton, f)
end
SlashCmdList.HDSWITCH("off")
check(On() == "", "/hd off")
SlashCmdList.HDSWITCH("off")
check(On() == "", "/hd off twice")
SlashCmdList.HDSWITCH("on")
check(On() == ALL, "/hd on")

-- the pack check
local scan, step = {}, 0
local function Scan(list)
	scan, step = list, 0
	function HDPack_Scan(again)
		step = again == 1 and 0 or step + 1
		return step > 2 and "done" or "running", step * 500, 1500, step > 2 and table.getn(scan) or 0
	end
	function HDPack_ScanEntry(i)
		local e = scan[i]
		if e then
			return e[1], 1, e[2], "?", e[3] ~= false
		end
	end
end
local function Sha(letter, kind)
	for _, r in ipairs(HdSwitchPackRefs.packs[letter]) do
		if r[1] == (kind or "") then
			return r[3]
		end
	end
end
-- a whole set as it lies in Data, with DMorph's packs or without
local function Set(letters, dmorph)
	local list = {}
	for i = 1, strlen(letters) do
		local l = strsub(letters, i, i)
		local late = dmorph and (l == "A" or l == "G" or l == "T")
		table.insert(list, { (late and "patch-Z-zhd-" or "patch-hd-") .. l .. ".mpq", Sha(l) })
		if Sha(l, "2") then
			table.insert(list, { "patch-hd-" .. l .. "2.mpq", Sha(l, "2") })
		end
		if dmorph and Sha(l, "z2") then
			table.insert(list, { "patch-Z-zhd-" .. l .. "2.mpq", Sha(l, "z2") })
		end
	end
	return list
end
local function Report(list, dmorph)
	local files = {}
	for _, e in ipairs(list) do
		table.insert(files, { name = e[1], sha = e[2], used = e[3] ~= false })
	end
	local lines, problems = HdSwitchCore.CheckReport(files, dmorph)
	return table.concat(lines, "\n"), problems
end
Start(ALL, true, true, false)
Core = HdSwitchCore
local OURS = "ABCDEGHIMPRST"
for _, with in ipairs({ true, false }) do
	local text, n = Report(Set(OURS, with), with)
	check(n == 0 and strfind(text, "13 HD packs are complete", 1, true) and not strfind(text, "missing", 1, true), "a full set is fine, DMorph " .. tostring(with) .. ": " .. text)
end
local text, n = Report(Set(OURS, true), nil)
check(n == 0, "and when it can't know about DMorph: " .. text)
text, n = Report(Set(OURS, true), false)
check(n == 6 and strfind(text, "patch-Z-zhd-A2.mpq only belongs next to DMorph's packs", 1, true), "DMorph's packs gone: " .. n .. " " .. text)
text, n = Report(Set(OURS, false), true)
check(n == 6 and strfind(text, "patch-hd-A.mpq has to be called patch-Z-zhd-A.mpq next to DMorph's packs", 1, true)
	and strfind(text, "patch-Z-zhd-C2.mpq is missing", 1, true), "DMorph's packs came later: " .. n .. " " .. text)
local list = Set(OURS, true)
list[1][2], list[4][2] = "00", nil
table.remove(list, 2)
text, n = Report(list, true)
check(n == 2 and strfind(text, "patch-Z-zhd-A.mpq is another version or damaged; patch-hd-A2.mpq is missing", 1, true)
	and strfind(text, "patch-hd-B.mpq could not be read", 1, true), "damaged, missing, unreadable: " .. n .. " " .. text)
list = Set("AB", true)
table.insert(list, { "patch-A.mpq", Sha("A") })
list[4][3] = false
text, n = Report(list, true)
check(n == 1 and strfind(text, "there twice: patch-Z-zhd-A.mpq and patch-A.mpq", 1, true) and strfind(text, "Buildings and dungeons: new, restart WoW", 1, true),
	"twice and new: " .. n .. " " .. text)
list = Set("BT", false)
table.insert(list, { "patch-hd-U.mpq", Sha("U") })
text, n = Report(list, false)
check(n == 1 and strfind(text, "patch-hd-T.mpq is another version", 1, true), "Ultra HD wants its own T: " .. text)
list[2][2] = Sha("T", "ultra")
text, n = Report(list, false)
check(n == 0, "and has it: " .. text)
text, n = Report({ { "patch-A.mpq", Sha("A") }, { "patch-hd-zz.mpq", "1" }, { "patch-l.mpq", "1" } }, false)
check(n == 1 and strfind(text, "patch-hd-A2.mpq is missing", 1, true) and not strfind(text, "patch-l", 1, true), "the first HD Switch's names: " .. text)
Scan(Set(OURS, false))
SlashCmdList.HDSWITCH("")
check(HDSwitchPanel.check.text == "Check my packs", "the button")
Mock.Click(HDSwitchPanel.check)
Mock.Tick(0.4)
check(HDSwitchPanel.check.text == "Checking: 33%", "how far it is: " .. tostring(HDSwitchPanel.check.text))
SlashCmdList.HDSWITCH("check")
for i = 1, 40 do Mock.Tick(0.1) end
check(HDSwitchPanel.check.text == "Check my packs" and Chat("13 HD packs are complete"), "the answer is in the chat")
check(not Core.checker:IsShown(), "and nothing keeps running")
HDPack_Scan, HDPack_ScanEntry = nil, nil

-- an older DLL: no SetMany, no memory, no last switch
Start(ALL, false, true, false)
Core = HdSwitchCore
Core.SetPreset("world")
check(On() == "BDEHMRS" and calls.set == 4, "an older DLL: one by one: " .. calls.set)
SlashCmdList.HDSWITCH("")
check(not HDSwitchPanel.memory:IsShown() and not HDSwitchPanel.warn:IsShown(), "and no memory part")

-- another server: locked, everything back on, nothing else
Start(ALL, true, true, false)
locked = true
before = calls.refresh
Zone("raid")
check(calls.refresh == before + 1, "locked: one refresh gives the packs back")
Zone(nil)
check(calls.refresh == before + 1, "only one")
check(not HDSwitchMinimapButton:IsShown(), "locked: no button")
SlashCmdList.HDSWITCH("")
check(not HDSwitchPanel, "locked: no window")

-- no DLL at all
Start("", false, true, false)
HDPack_List, HDPack_Info, HDPack_Refresh, HDPack_Set = nil, nil, nil, nil
Zone(nil)
HDSwitch_Panel()
check(Chat("is not loaded"), "without the DLL it says so")

-- DMorph ------------------------------------------------------------------------
if DMORPH_HD ~= false and io.open("HdUI.lua") and strfind(read("DmorphOcto.toc"), "HdUI.lua", 1, true) then
	check(read("HdCore.lua") == read("hdswitch-addon/HDSwitch/HdCore.lua"), "both addons have the same HdCore.lua")
	Mock.classicAPI = true
	VANILLAHELPERS_VERSION = 10102
	SetUnitDisplayID, SetUnitVisibleItemID, SetUnitMountDisplayID = function() end, function() end, function() end
	UnitDisplayInfo = function() return 49, 49, 0 end

	-- DMorph alone
	HDSwitchDB, DmorphOctoAccount = nil, nil
	Start(ALL, true, false, true)
	Core = HdSwitchCore
	SlashCmdList.HDSWITCH("")
	check(DmorphOctoFrame:IsVisible() and DmorphOctoPageHD:IsVisible(), "/hd opens DMorph's page")
	check(Pack("B", true) == DmorphOctoHdPack1 and Pack("A", true).text == "Characters and NPCs" and DmorphOctoHdPack11:IsShown() and not DmorphOctoHdPack12:IsShown(), "its packs")
	check(DmorphOctoHdMemory.text.text == "Memory: 2.0 of 4 GB used", "its memory line: " .. tostring(DmorphOctoHdMemory.text.text))
	Mock.Click(Pack("B", true))
	check(On() == "ACDEGHMRST", "a click turns one off: " .. On())
	check(Pack("B", true).state.text == "off", "and shows it")
	Mock.RunScript(DmorphOctoHdMemory, "OnEnter")
	Mock.RunScript(DmorphOctoHdMemory, "OnLeave")
	Mock.Click(DmorphOctoHdPreset2)
	check(On() == "BDEHMRS" and DmorphOctoHdPreset2.locked, "world only")
	Mock.Click(DmorphOctoHdPlace1)
	check(DmorphOctoMenu:IsShown(), "raid menu")
	Mock.Click(DmorphOctoMenuRow3)
	check(DmorphOctoAccount.hd.raid == "off" and HDSwitchDB == nil, "kept in DMorph's settings")
	check(DmorphOctoHdPlace1.text == "In raids: original game", "the button says it: " .. tostring(DmorphOctoHdPlace1.text))
	Zone("raid")
	check(On() == "", "raid with DMorph alone")
	Zone(nil)
	check(On() == "BDEHMRS", "and back")
	for i = 1, 11 do
		Mock.RunScript(getglobal("DmorphOctoHdPack" .. i), "OnEnter")
	end
	-- every text of the page, in every language (the names that stay as they are, aside)
	local texts, same = {}, { ["Little Extra"] = true, ["Little Extra Less"] = true, ["DMorph"] = true }
	for _, list in ipairs({ Core.NAMES, Core.INFO, Core.COLUMNS }) do
		for _, text in pairs(list) do texts[text] = true end
	end
	for _, list in ipairs({ Core.PRESETS, Core.AUTO }) do
		for _, e in ipairs(list) do
			texts[e.text] = true
			if e.info then texts[e.info] = true end
		end
	end
	for _, place in ipairs(Core.PLACES) do texts[place.text .. ": %s"] = true end
	for _, where in ipairs({ "Raid", "Battleground" }) do
		for _, what in ipairs({ "characters", "game" }) do texts[where .. ": original " .. what .. " until you leave."] = true end
	end
	for text in string.gfind(read("HdCore.lua"), '[^%w]T%("([^"]+)"%)') do texts[text] = true end
	for text in string.gfind(read("HdCore.lua"), 'T%(format%("([^"]+)"') do texts[text] = true end
	for text in string.gfind(read("HdCore.lua"), 'return format%("([^"]+)"') do texts[text] = true end
	for text in string.gfind(read("HdUI.lua"), '"([A-Z][^"]+ [^"]+)"') do
		if not strfind(text, "^Interface\\") and not strfind(text, ": $") then texts[text] = true end
	end
	texts["Memory: %s"], texts["Last switch: %s"], texts["Checking: %s%%"] = true, true, true
	local languages, count, missing = DmorphOcto_Locales, 0, {}
	for _, code in ipairs({ "deDE", "esES", "frFR", "koKR", "ruRU", "zhCN", "zhTW" }) do
		local list = {}
		for key in string.gfind(read("Locale_" .. code .. ".lua"), '\nL%["([^\n]-)"%] = "') do list[key] = true end
		for text in pairs(texts) do
			count = count + 1
			if not same[text] and not list[text] then table.insert(missing, code .. ": " .. text) end
		end
	end
	check(count > 400 and not missing[1], count .. " HD texts, not translated: " .. table.concat(missing, " | "))
	check(read("HdPackRefs.lua") == read("hdswitch-addon/HDSwitch/PackRefs.lua"), "both addons have the same pack list")
	Scan(Set(OURS, DmorphOcto.GetPortedPack() ~= nil))
	DmorphOcto.OpenHd()
	P = DmorphOcto.UIP
	P.RefreshHd()
	Mock.Click(DmorphOctoHdCheck)
	Mock.Tick(0.4)
	check(DmorphOctoHdCheck.text == "Checking: 33%", "DMorph's check: " .. tostring(DmorphOctoHdCheck.text))
	for i = 1, 40 do Mock.Tick(0.1) end
	check(DmorphOctoHdCheck.text == "Check my packs" and Chat("13 HD packs are complete"), "its answer")
	HDPack_Scan, HDPack_ScanEntry = nil, nil

	-- no packs: says where they are
	Start("", true, false, true)
	SlashCmdList.HDSWITCH("")
	check(DmorphOctoHdLink:IsShown() and not DmorphOctoHdPack1:IsShown(), "no HD packs: the address")

	-- both
	Start(ALL, true, true, true)
	Core = HdSwitchCore
	Zone("raid")
	check(On() == ALL, "HD Switch's settings count when it is there")
	Zone(nil)
	Core.SetAuto("raid", "figures")
	check(HDSwitchDB.raid == "figures" and DmorphOctoAccount.hd.raid == "off", "one place for the settings")
	before = calls.refresh
	Zone("raid")
	check(On() == "BDEHMRS" and calls.refresh == before + 1, "both there: one switch, not two: " .. calls.refresh - before)
	Zone(nil)
	SlashCmdList.HDSWITCH("")
	check(HDSwitchPanel and HDSwitchPanel:IsShown(), "/hd is HD Switch's with both")
	check(HDSwitchPanel.open:IsShown(), "with the DMorph part")
	local shown = 0
	for i = 1, 4 do
		if getglobal("HDSwitchDmorph" .. i):IsShown() then shown = shown + 1 end
	end
	check(shown >= 1, "DMorph's switches: " .. shown)
	Mock.Click(HDSwitchPanel.open)
	check(DmorphOctoFrame:IsVisible() and not HDSwitchPanel:IsShown(), "open DMorph")
	DmorphOcto.OpenHd()
	Mock.Click(DmorphOctoHdPreset4)
	check(On() == "", "DMorph's page with both")
end

print(passed .. " ok, " .. failed .. " failed")
if failed > 0 then
	error("tests/hd.lua failed")
end
