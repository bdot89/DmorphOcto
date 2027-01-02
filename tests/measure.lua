-- Measures what DMorph costs: memory kept, garbage made, time and calls into the game, on the mock client with
-- this PC's real DMorph_Ported lists (read only). Not a test: it prints numbers, to compare two versions.
--   tools\LuaHost\bin\LuaHost.exe tests/measure.lua          (from the folder of the version to measure)
--   DMORPH_PORTED = another folder with Ported.lua, PortedRaces.lua, PortedRaceSkins.lua ("none": without a pack)
--   MEASURE = a part only: login, window, raid, item, peer
-- The runtime is LuaJIT in 64 bits with its compiler off: sizes differ from the game's 32-bit Lua 5.0, the
-- proportions hold. Each part starts from a fresh login.

dofile("tests/mock_wow.lua")
if jit then
	jit.off()
end
local PORTED = os.getenv("DMORPH_PORTED") or "C:/Games/OctoWoW/Interface/AddOns/DMorph_Ported"
local PART = os.getenv("MEASURE")

-- Calls into the game or the helper, by name.
local calls = {}
local COUNTED = { "UnitName", "UnitExists", "UnitIsPlayer", "UnitIsVisible", "UnitBuff", "UnitDebuff", "UnitCanAttack",
	"UnitCanAssist", "UnitRace", "UnitSex", "UnitClass", "UnitIsUnit", "UnitDisplayInfo", "CheckInteractDistance",
	"GetItemInfo", "GetInventoryItemLink", "SpellInfo", "DmorphHelper_SetVirtualItem", "DmorphHelper_SetVirtualItems",
	"DmorphHelper_GetPlayers", "DmorphHelper_GetAura", "DmorphHelper_GetLook", "DmorphHelper_GetItemEnchants",
	"DmorphHelper_Rebuild", "SetUnitDisplayID", "SetUnitVisibleItemID", "DmorphHelper_SetUnitItem",
	"DmorphHelper_SetUnitDisplay", "DmorphHelper_ClearUnit" }
local function count()
	for _, name in ipairs(COUNTED) do
		local fn, key = _G[name], name
		if fn then
			_G[name] = function(a, b, c, d, e, f)
				calls[key] = (calls[key] or 0) + 1
				return fn(a, b, c, d, e, f)
			end
		end
	end
end
local function callText(limit)
	local list, total = {}, 0
	for name, n in pairs(calls) do
		table.insert(list, { name, n })
		total = total + n
	end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	local text = total .. " calls"
	for i = 1, math.min(limit or 6, table.getn(list)) do
		text = text .. (i == 1 and " (" or ", ") .. list[i][1] .. " " .. list[i][2]
	end
	return text .. (list[1] and ")" or "")
end

-- PROFILE=1: the lines that make the most garbage in each part (slow: every line is looked at).
local PROFILE = os.getenv("PROFILE")
local lines, lastLine, lastCount
local function hook(_, line)
	local now = collectgarbage("count")
	if lastLine then
		lines[lastLine] = (lines[lastLine] or 0) + now - lastCount
	end
	lastLine = debug.getinfo(2, "S").short_src .. ":" .. line
	lines[lastLine] = lines[lastLine] or 0
	lastCount = collectgarbage("count")
end
local function topLines()
	local list = {}
	for line, kb in pairs(lines) do
		table.insert(list, { line, kb })
	end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	for i = 1, math.min(tonumber(PROFILE) or 12, table.getn(list)) do
		print(format("      %9.1f KB  %s", list[i][2], list[i][1]))
	end
end

-- Runs fn: kilobytes made (kept or thrown away), kilobytes still held after, seconds.
local function measure(fn)
	collectgarbage()
	collectgarbage()
	local before = collectgarbage("count")
	calls = {}
	collectgarbage("stop")
	local start = os.clock()
	if PROFILE then
		lines, lastLine = {}, nil
		debug.sethook(hook, "l")
	end
	fn()
	debug.sethook()
	local seconds = os.clock() - start
	local made = collectgarbage("count") - before
	collectgarbage("restart")
	collectgarbage()
	collectgarbage()
	return made, collectgarbage("count") - before, seconds
end
local function report(what, made, kept, seconds, perMinute)
	print(format("%-46s kept %8.2f MB   garbage %8.2f MB%s   %7.3f s", what, kept / 1024, (made - kept) / 1024,
		perMinute and "/min" or "    ", seconds))
	print("    " .. callText())
	if PROFILE then
		topLines()
	end
end

-- The client -------------------------------------------------------------------------------

local own, others, texts -- you, the other players' state by GUID, the pack's texts
local byGuid = {}
function Mock.Unit(token)
	return Mock.units[token] or (Mock.superWoW and byGuid[token]) or nil
end

local function install()
	own = { display = 49, native = 49, mount = 0, items = {}, auras = {}, look = { 1, 2, 3, 4, 0 }, race = 1 }
	others = {}
	local function state(unit)
		if unit == "player" then
			return own
		end
		local u = Mock.Unit(unit)
		if not u then
			error("Unit not found.")
		end
		if not others[u.guid] then
			others[u.guid] = { display = u.display, native = u.display, mount = 0, items = {}, auras = {}, look = { 1, 1, 1, 1, 1 },
				race = 5, enchants = {} }
		end
		return others[u.guid]
	end
	VANILLAHELPERS_VERSION = 10102
	function SetUnitDisplayID(unit, id) state(unit).display = id or state(unit).native end
	function SetUnitVisibleItemID(unit, slot, id) state(unit).items[slot] = id end
	function SetUnitMountDisplayID(unit, id) state(unit).mount = id or 0 end
	function UnitDisplayInfo(unit)
		local s = state(unit)
		return s.display, s.native, s.mount
	end
	function SpellInfo(id) return "Spell " .. id end
	function UnitAffectingCombat() return nil end
	function UnitHealth() return 100 end
	function UnitHealthMax() return 100 end
	function UnitIsDeadOrGhost() return nil end
	function DmorphHelper_Version() return 53 end
	function DmorphHelper_SetVirtualItem(id, template, display)
		Mock.virtualItems[id] = Mock.virtualItems[id] or { template, display }
		Mock.virtualItems[id][1], Mock.virtualItems[id][2] = template, display
	end
	-- The bulk call reads the text in C: here only the count and the templates, worked out beforehand.
	function DmorphHelper_SetVirtualItems(text)
		assert(type(text) == "string" and strlen(text) == texts.itemSize, "the whole list")
		setmetatable(Mock.virtualItems, { __index = function(list, id)
			if type(id) ~= "number" or id < 900000 then
				return nil
			end
			local _, _, display, template = string.find(text, "\n" .. id .. "\t(%d+)\t%d+\t(%d+)\t")
			rawset(list, id, display and { tonumber(template), tonumber(display) } or false)
			return rawget(list, id)
		end })
		return texts.itemRows, texts.templates
	end
	function DmorphHelper_SetRiderPose() end
	function DmorphHelper_GetPlayers() return texts.inView or "" end
	function DmorphHelper_SetUnitItem(unit, slot, id) state(unit).items[slot] = id ~= 0 and id or nil return 1 end
	function DmorphHelper_SetUnitDisplay(unit, id) state(unit).display = id ~= 0 and id or state(unit).native return 1 end
	function DmorphHelper_ClearUnit(unit)
		if unit then
			state(unit).items = {}
		else
			for _, s in pairs(others) do s.items = {} end
		end
	end
	function DmorphHelper_GetAura(unit, i) return state(unit).auras[i] or 0 end
	function DmorphHelper_SetAura(unit, i, spell) state(unit).auras[i] = spell end
	function DmorphHelper_GetLook(unit)
		local l = state(unit).look
		return l[1], l[2], l[3], l[4], l[5]
	end
	function DmorphHelper_SetLook(unit, a, b, c, d, e) state(unit).look = { a, b, c, d, e } end
	function DmorphHelper_GetRace(unit) return state(unit).race end
	function DmorphHelper_SetRace(unit, race) state(unit).race = race end
	function DmorphHelper_SetGender() end
	function DmorphHelper_SetOwnRace() end
	function DmorphHelper_GetNativeDisplay(unit) return state(unit).native end
	function DmorphHelper_SetNativeDisplay(unit, id) state(unit).native = id end
	function DmorphHelper_Rebuild() end
	function DmorphHelper_GetItemEnchants(unit, slot)
		local s = state(unit)
		local e = s.enchants and s.enchants[slot]
		return e and e[1] or 0, e and e[2] or 0, s.items[slot] or 0
	end
	function DmorphHelper_SetItemEnchants(unit, slot, p, t)
		state(unit).enchants = state(unit).enchants or {}
		state(unit).enchants[slot] = { p, t }
	end
	function DmorphHelper_GetScale() return 1 end
	function DmorphHelper_SetScale() end
	function DmorphHelper_SetAmmo() end
	function DmorphHelper_GetAmmo() return 0 end
	function DmorphHelper_SetShotVisual() end
	function DmorphHelper_GetShotVisual() return 0 end
	count()
end

local function readFile(path)
	assert(loadfile(path))()
end

-- A fresh login: the pack's files, then the addon's, then the events. `between` runs before the addon loads.
local function load()
	Mock.ResetUI()
	Mock.classicAPI, Mock.superWoW, Mock.playerGUID = true, true, "0x0000000000000042"
	SUPERWOW_VERSION = "1.5"
	C_Item = { RequestLoadItemDataByID = function() return true end }
	DMORPH_L_CREATEFRAME = nil
	Mock.virtualItems, Mock.buffs = {}, { "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Spell_Nature_Regeneration" }
	install()
	if PORTED ~= "none" then
		for _, file in ipairs({ "Ported.lua", "PortedRaceSkins.lua", "PortedRaces.lua" }) do
			readFile(PORTED .. "/" .. file)
		end
	end
	Mock.portedData, Mock.portedItems, Mock.portedSets, Mock.portedGlows, Mock.portedRaces =
		DmorphOcto_PortedData, DmorphOcto_PortedItems, DmorphOcto_PortedSets, DmorphOcto_PortedGlows, DmorphOcto_PortedRaces
	if not texts then
		texts = { itemSize = strlen(DmorphOcto_PortedItems or ""), itemRows = 0, rows = {} }
		local seen, list = {}, {}
		for id, display, kind, template, name, slot in string.gfind(DmorphOcto_PortedItems or "",
			"(%d+)\t(%d+)\t(%d+)\t(%d+)\t([^\t\r\n]+)\t?(%d*)") do
			texts.itemRows = texts.itemRows + 1
			texts.rows[tonumber(id)] = { tonumber(template), tonumber(slot) or 0, tonumber(kind) }
			if not seen[template] then
				seen[template] = true
				table.insert(list, template)
			end
		end
		texts.templates = table.concat(list, ",")
		texts.sets = {}
		for name, pieces in string.gfind(DmorphOcto_PortedSets or "", "([^\t\r\n]+)\t([%d,]+)") do
			local set = { name = name }
			for id in string.gfind(pieces, "%d+") do
				table.insert(set, tonumber(id))
			end
			if table.getn(set) >= 8 and table.getn(texts.sets) < 40 then
				table.insert(texts.sets, set)
			end
		end
	end
	Mock.LoadAddon("DmorphOcto.toc")
	-- Only the addon holds the texts now, as in the game.
	Mock.portedData, Mock.portedItems, Mock.portedSets, Mock.portedGlows, Mock.portedRaces = nil, nil, nil, nil, nil
end

local SLOT_EQUIP = { [1] = "INVTYPE_HEAD", [3] = "INVTYPE_SHOULDER", [4] = "INVTYPE_BODY", [5] = "INVTYPE_CHEST",
	[6] = "INVTYPE_WAIST", [7] = "INVTYPE_LEGS", [8] = "INVTYPE_FEET", [9] = "INVTYPE_WRIST", [10] = "INVTYPE_HAND",
	[15] = "INVTYPE_CLOAK", [19] = "INVTYPE_TABARD" }
-- The pieces of the pack's n-th full set by slot, their templates known to the game.
local function setItems(n)
	local items = {}
	local set = texts.sets[n]
	for i = 1, table.getn(set or {}) do
		local row = texts.rows[set[i]]
		if row and row[2] > 0 then
			items[row[2]] = set[i]
			Mock.serverItems[row[1]] = { "Template " .. row[1], 2, SLOT_EQUIP[row[2]] }
		end
	end
	return items
end

-- Every lookup answered already, as on an account that has played a while (but the last few).
local lateItems = {}
local function account()
	local info = {}
	DmorphOcto_ItemPending = nil
	dofile("Data/ItemsExtra.lua")
	local ids = {}
	for id in string.gfind(DmorphOcto_ItemPending or "", "(%d+)\t") do
		table.insert(ids, tonumber(id))
		info[tonumber(id)] = false
	end
	for id = 100, 160 do
		info[id] = false
	end
	lateItems = { ids[table.getn(ids)] }
	info[lateItems[1]] = nil
	return { itemInfo = info }
end

local function player()
	DmorphOctoAccount = account()
	DmorphOctoDB = { items = setItems(1), mount = 2402, glows = {}, extra = {} }
	DmorphOctoTriggers = nil
end

local function login()
	Mock.Fire("ADDON_LOADED", "DmorphOcto")
	Mock.Fire("VARIABLES_LOADED")
	Mock.Fire("PLAYER_LOGIN")
	Mock.Fire("PLAYER_ENTERING_WORLD")
	for _ = 1, 30 do
		Mock.Tick(0.1)
	end
end
local SECONDS = tonumber(os.getenv("SECONDS") or 60) -- shorter with PROFILE
local function minute()
	for _ = 1, 60 * SECONDS do
		Mock.Tick(1 / 60)
	end
end

local function start()
	Mock.units, Mock.raid, Mock.party = {}, 0, 0
	for k in pairs(byGuid) do
		byGuid[k] = nil
	end
	if texts then
		texts.inView = nil
	end
	load()
	player()
	login()
end
start() -- once unmeasured: the files are compiled, the mock has its own tables
DMORPH_LOADED_ONCE = true

local function part(name)
	return not PART or PART == name
end

if part("login") then
	Mock.ResetUI()
	collectgarbage()
	local made, kept, seconds = measure(load)
	report("files loaded", made, kept, seconds)
	player()
	made, kept, seconds = measure(login)
	report("login to 3 s later", made, kept, seconds)
	made, kept, seconds = measure(minute)
	report("idle minute, alone, a mount skin saved", made, kept, seconds, true)
end

if part("window") then
	start()
	local made, kept, seconds = measure(function()
		DmorphOcto_ToggleUI()
		for _ = 1, 5 do Mock.Tick(0.1) end
	end)
	report("window opened the first time", made, kept, seconds)
	for _ = 1, 200 do Mock.Tick(0.1) end -- the item lookup starts 15 seconds after logging in
	local function arrive()
		local id = lateItems[1]
		Mock.serverItems[id] = { "Late Hat", 3, "INVTYPE_HEAD" }
		Mock.Fire("ITEM_DATA_LOAD_RESULT", id, true)
		for _ = 1, 15 do Mock.Tick(0.1) end
	end
	for _, tab in ipairs({ { "Sets", DmorphOctoTabSets }, { "Items", DmorphOctoTabItems }, { "Slutmog", DmorphOctoTabSlutmog, DmorphOctoTabItems },
		{ "Extras", DmorphOctoTabExtrawear }, { "Models", DmorphOctoTabModels }, { "Mounts", DmorphOctoTabMounts } }) do
		if tab[2] then
			if tab[3] then
				Mock.Click(tab[3])
			end
			made, kept, seconds = measure(function()
				Mock.Click(tab[2])
				for _ = 1, 5 do Mock.Tick(0.1) end
			end)
			report("tab " .. tab[1] .. " opened the first time", made, kept, seconds)
			if tab[1] == "Sets" then
				made, kept, seconds = measure(arrive)
				report("one looked-up item arrives, Sets open", made, kept, seconds)
			end
		end
	end
	Mock.Click(DmorphOctoTabSets)
	Mock.Tick(1)
	made, kept, seconds = measure(minute)
	report("a minute with the window open on Sets", made, kept, seconds, true)
	Mock.Click(DmorphOctoTabFavourites and DmorphOctoTabModels or DmorphOctoTabSets)
	made, kept, seconds = measure(function()
		for i = 1, 10 do
			DmorphOcto.SetItem(1, 2955)
			DmorphOcto.SetItem(1, nil)
		end
	end)
	report("20 look changes, window open on Models", made, kept, seconds)
	Mock.Click(DmorphOctoTabExtrawear)
	made, kept, seconds = measure(function()
		for i = 1, 10 do
			DmorphOcto.SetItem(1, 2955)
			DmorphOcto.SetItem(1, nil)
		end
	end)
	report("20 look changes, window open on Extras", made, kept, seconds)
end

-- Raid: 40 people, 10 with DMorph (ported armour, a glow, an extra, a face), the buffs a raid has.
local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
local function B36(n)
	local text = ""
	repeat
		local d = math.mod(n, 36)
		text = strsub(DIGITS, d + 1, d + 1) .. text
		n = math.floor(n / 36)
	until n <= 0
	return text
end
local function raid(users)
	local view = {}
	Mock.raid = 40
	for i = 1, 40 do
		local guid = format("0x%016X", 0x1000 + i)
		local u = { name = i == 40 and "Tester" or "Raider" .. string.char(64 + math.mod(i, 26) + 1) .. string.char(97 + math.floor(i / 26)),
			guid = guid, friendly = true, display = 49, class = i <= 5 and "PALADIN" or "WARRIOR", buffs = {} }
		for b = 1, 16 do
			u.buffs[b] = { texture = "Interface\\Icons\\Buff_" .. b, id = 1000 + b }
		end
		Mock.units["raid" .. i] = u
		if i < 40 then
			byGuid[guid] = u
			table.insert(view, guid)
		else
			u.guid = Mock.playerGUID
		end
	end
	Mock.units.target = Mock.units.raid1
	texts.inView = table.concat(view, " ")
	Mock.Fire("RAID_ROSTER_UPDATE")
	for i = 1, users do
		local parts = {}
		for slot, id in pairs(setItems(i + 1)) do
			table.insert(parts, string.char(96 + slot) .. B36(id))
		end
		table.sort(parts)
		local pack = DmorphOcto.GetPortedPack()
		local text = "L 0 0 a2A3 " .. Mock.units["raid" .. i].guid .. " gp2J k5.0.1-2-3-4-0"
			.. (pack and parts[1] and (" P" .. pack .. "_0_0_" .. table.concat(parts)) or "")
		Mock.Fire("CHAT_MSG_ADDON", "DMO2", text, "RAID", Mock.units["raid" .. i].name)
	end
end

if part("raid") then
	start()
	local made, kept, seconds = measure(function()
		raid(10)
		for _ = 1, 30 do Mock.Tick(0.1) end
	end)
	report("raid of 40 forms, 10 with DMorph", made, kept, seconds)
	made, kept, seconds = measure(minute)
	report("raid minute, 10 of 40 with DMorph", made, kept, seconds, true)
	local _, _, _, morphed = DmorphOcto.GetShareStatus()
	print("    (" .. morphed .. " of them morphed here)")
	for i = 1, 3 do
		local name = Mock.units["raid" .. i].name
		Mock.Fire("CHAT_MSG_ADDON", "DMO2", "R AB" .. i .. " 1/1 F1 Walways Ogroup Xa2A3e5HR", "RAID", name)
	end
	for _ = 1, 30 do Mock.Tick(0.1) end
	made, kept, seconds = measure(minute)
	report("the same with 3 of them sharing a group rule", made, kept, seconds, true)
	print("    (" .. DmorphOcto.PvP.CountShown() .. " players wear a shared rule's look)")
end

if part("item") then
	start()
	DmorphOcto_ToggleUI()
	Mock.Tick(0.1)
	local made, kept, seconds = measure(function()
		Mock.Click(DmorphOctoTabItems)
		Mock.Tick(0.1)
	end)
	report("tab Items opened the first time, nothing else", made, kept, seconds)
	start()
	made, kept, seconds = measure(function()
		for _, slot in ipairs(DmorphOcto.SLOT_ORDER) do
			DmorphOcto.GetItemCatalog(slot)
		end
	end)
	report("every slot's item list", made, kept, seconds)
end

if part("peer") then
	start()
	Mock.party = 1
	Mock.units.party1 = { name = "Friend", guid = "0x0000000000000F01", friendly = true, display = 49 }
	byGuid["0x0000000000000F01"] = Mock.units.party1
	Mock.Fire("PARTY_MEMBERS_CHANGED")
	local made, kept, seconds = measure(function()
		Mock.Fire("CHAT_MSG_ADDON", "DMO2", "L " .. B36(4527) .. " 0 a2A3 0x0000000000000F01", "PARTY", "Friend")
		for _ = 1, 30 do Mock.Tick(0.1) end
	end)
	report("the first other player with a model", made, kept, seconds)
	local _, _, _, morphed = DmorphOcto.GetShareStatus()
	print("    (" .. morphed .. " morphed here, display " .. UnitDisplayInfo("party1") .. ")")
end
