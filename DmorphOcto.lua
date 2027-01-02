-- DMorph for OctoWoW: morph state, wardrobe, catalogue search and the chat
-- commands. The window lives in UI.lua and calls the same DmorphOcto.*
-- functions as the commands.
--
-- DMorph itself is a DLL built for WotLK 3.3.5a (build 12340) with that
-- client's addresses hardcoded, so it can't run on OctoWoW's 1.12.1 client.
-- This addon drives the morph API of VanillaHelpers.dll (v1.1.0+) instead:
-- OctoLauncher ships it as the "vanillaHelpers" mod and it is built for the
-- 1.12.1 client.
--
-- The client runs Lua 5.0: no #, no %, no string.match, no select(), and
-- table.getn() counts element by element, so long lists keep their own count.

local VERSION = "5.0.0"
local PREFIX = "|cff33ff99DMorph|r: "
-- VANILLAHELPERS_VERSION is major * 10000 + minor * 100 + patch; morphing
-- came in v1.1.0. Older versions load and set it, but can't morph.
local MORPH_VERSION = 10100

local function VersionText(v)
	return format("%d.%d.%d", math.floor(v / 10000), math.floor(math.mod(v, 10000) / 100), math.mod(v, 100))
end

-- The other client mods that load the same way as VanillaHelpers. If none
-- of them runs either, the game wasn't started through OctoLauncher.
local function OtherClientMods()
	local mods = {}
	if SUPERWOW_VERSION then
		table.insert(mods, "SuperWoW")
	end
	if type(C_Item) == "table" then
		table.insert(mods, "ClassicAPI")
	end
	if type(GetNampowerVersion) == "function" then
		table.insert(mods, "nampower")
	end
	if type(UnitXP) == "function" then
		table.insert(mods, "UnitXP")
	end
	return mods
end

-- Why morphing doesn't work, and how to fix it (one chat-sized message).
local function MissingAPI()
	if type(VANILLAHELPERS_VERSION) == "number" and VANILLAHELPERS_VERSION < MORPH_VERSION then
		return "VanillaHelpers v" .. VersionText(VANILLAHELPERS_VERSION) .. " is running, but morphing needs v1.1.0 or newer. "
			.. "Update the 'vanillaHelpers' mod in OctoLauncher, close the game and start it again."
	elseif type(VANILLAHELPERS_VERSION) == "number" then
		return "VanillaHelpers is running but its morph functions are missing: reinstall the 'vanillaHelpers' mod in OctoLauncher "
			.. "and restart the game."
	elseif table.getn(OtherClientMods()) > 0 then
		return "VanillaHelpers isn't running, so morphing is unavailable (your other client mods are, so only it is missing). "
			.. "Tick the 'vanillaHelpers' mod in OctoLauncher, close the game completely and press Play again."
	end
	return "VanillaHelpers isn't running, so morphing is unavailable. No client mods are running at all: start the game "
		.. "from OctoLauncher (not WoW.exe), with the 'vanillaHelpers' mod ticked. Close the game completely first."
end

-- Player model display IDs, indexed by race ID. VanillaHelpers recognises
-- exactly these and rewrites race and gender as well, so your own skin, face
-- and hair carry over. Race 10 is the High Elf on Turtle-based clients.
local RACES = {
	{ name = "Human",     male = 49,    female = 50,    faction = "Alliance" },
	{ name = "Orc",       male = 51,    female = 52,    faction = "Horde" },
	{ name = "Dwarf",     male = 53,    female = 54,    faction = "Alliance" },
	{ name = "Night Elf", male = 55,    female = 56,    faction = "Alliance" },
	{ name = "Undead",    male = 57,    female = 58,    faction = "Horde" },
	{ name = "Tauren",    male = 59,    female = 60,    faction = "Horde" },
	{ name = "Gnome",     male = 1563,  female = 1564,  faction = "Alliance" },
	{ name = "Troll",     male = 1478,  female = 1479,  faction = "Horde" },
	{ name = "Goblin",    male = 6894,  female = 6895,  faction = "Horde" },
	{ name = "High Elf",  male = 15476, female = 15475, faction = "Alliance" },
}
local RACE_ALIASES = {
	human = 1, orc = 2, dwarf = 3, nightelf = 4, ne = 4, undead = 5, scourge = 5,
	forsaken = 5, tauren = 6, gnome = 7, troll = 8, goblin = 9, highelf = 10,
	bloodelf = 10,
}
-- Races ported from Retail (Draenei first, 14 Dec 2026): the race pack's patch adds them to the game
-- (tools: wowport raceport) and its Data\PortedRaces.lua lists them:
-- DmorphOcto_PortedRaces = { { race = 11, name = "Draenei", male = <display>, female = <display>,
-- faction = "Alliance", art = "Draenei" } }. They need DmorphHelper v33 (race, gender + native display: VanillaHelpers
-- only knows the ten races); without the pack or the helper they're simply not offered. Each must take
-- the next race number, so RACES stays a list.
if type(DmorphOcto_PortedRaces) == "table" and type(DmorphHelper_SetNativeDisplay) == "function" then
	for i = 1, table.getn(DmorphOcto_PortedRaces) do
		local r = DmorphOcto_PortedRaces[i]
		if type(r) == "table" and r.race == table.getn(RACES) + 1 and r.name and r.male and r.female then
			RACES[r.race] = { name = r.name, male = r.male, female = r.female, faction = r.faction or "Alliance",
				ported = true, art = r.art }
			RACE_ALIASES[string.gsub(strlower(r.name), "[^a-z]", "")] = r.race
		end
	end
end
-- UnitRace() file tokens, only used when the native model isn't in RACES.
local RACE_TOKENS = {
	HUMAN = 1, ORC = 2, DWARF = 3, NIGHTELF = 4, SCOURGE = 5, TAUREN = 6,
	GNOME = 7, TROLL = 8, GOBLIN = 9, HIGHELF = 10, BLOODELF = 10,
}

-- Inventory slots that show on the character model, numbered like DMorph
-- and GetInventorySlotInfo(). Neck, rings and trinkets have no model.
local SLOT_ORDER = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 15, 16, 17, 18, 19 }
local SLOT_NAMES = {
	[1] = "Head", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist",
	[7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands", [15] = "Back",
	[16] = "Main hand", [17] = "Off hand", [18] = "Ranged", [19] = "Tabard",
}
-- The slots whose enchant glow DmorphHelper can change.
local GLOW_SLOT = { [16] = true, [17] = true, [18] = true }
local SLOT_ALIASES = {
	head = 1, shoulder = 3, shoulders = 3, shirt = 4, chest = 5, waist = 6,
	belt = 6, legs = 7, feet = 8, boots = 8, wrist = 9, wrists = 9, hands = 10,
	gloves = 10, back = 15, cloak = 15, mainhand = 16, offhand = 17,
	ranged = 18, tabard = 19,
}

DmorphOcto = {
	VERSION = VERSION,
	MissingAPI = MissingAPI,
	RACES = RACES,
	SLOT_ORDER = SLOT_ORDER,
	SLOT_NAMES = SLOT_NAMES,
	GLOW_SLOTS = { 16, 17, 18 },
}
local M = DmorphOcto

-- An outfit is { display, race, gender (0 male, 1 female), items[slot] }.
local db      -- DmorphOctoDB, per character: the outfit currently applied
local account -- DmorphOctoAccount, shared: saved outfits and the minimap button
local nativeRace, nativeGender
local sessionReady = false
local warnedMissingAPI = false
local pendingApply
local listeners = {}
local creatures
local items = {}
local sets
local looks = {}
local InitDB -- defined under State; the catalogue needs it first

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. DmorphOcto_T(msg))
end

local function Report(ok, message)
	Print(message)
end

local function HasMorphAPI()
	return type(SetUnitDisplayID) == "function"
		and type(SetUnitVisibleItemID) == "function"
		and type(UnitDisplayInfo) == "function"
end
M.HasMorphAPI = HasMorphAPI

-- VanillaHelpers reports bad input with lua_error, so every call is guarded.
-- A nil value clears that override.
local function Morph(fn, a1, a2, a3)
	return pcall(fn, a1, a2, a3)
end

local function ParseID(text)
	local n = tonumber(text or "")
	if n and n >= 0 and n <= 2147483647 and n == math.floor(n) then
		return n
	end
end
M.ParseID = ParseID

local function Trim(text)
	local _, _, trimmed = strfind(text or "", "^%s*(.-)%s*$")
	return trimmed
end

local function RaceModel(race, gender)
	if gender == 1 then
		return RACES[race].female
	end
	return RACES[race].male
end

function M.DescribeBody(race, gender)
	if gender == 1 then
		return RACES[race].name .. " female"
	end
	return RACES[race].name .. " male"
end

local function RaceList()
	local list = ""
	for race = 1, table.getn(RACES) do
		list = list .. ", " .. race .. " " .. RACES[race].name
	end
	return strsub(list, 3)
end

local function SlotList()
	local list = ""
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		list = list .. ", " .. slot .. " " .. strlower(SLOT_NAMES[slot])
	end
	return strsub(list, 3)
end

-- Catalogue -----------------------------------------------------------------

-- Data/*.lua hold the catalogue as text so the game loads it quickly; each
-- list is parsed the first time it's needed. An entry is
-- { id, name, lowercase name, quality, kind }.
local function NewCatalog()
	return { ids = {}, names = {}, lower = {}, quality = {}, kind = {}, byID = {}, count = 0 }
end

local function AddEntry(catalog, id, name, quality, kind)
	local n = catalog.count + 1
	catalog.count = n
	catalog.ids[n], catalog.names[n], catalog.lower[n] = id, name, strlower(name)
	catalog.quality[n], catalog.kind[n] = quality, kind
	if not catalog.byID[id] then
		catalog.byID[id] = n
	end
end

local function Before(a, b)
	return a[3] < b[3] or (a[3] == b[3] and a[1] < b[1])
end

-- Merges two name-sorted lists. The data files are sorted the way Lua
-- compares strings, so this is one pass.
local function Merge(a, n, b, m)
	local out, k, i, j = {}, 0, 1, 1
	while i <= n or j <= m do
		local x, y = a[i], b[j]
		if not y or (x and not Before(y, x)) then
			i = i + 1
		else
			x, j = y, j + 1
		end
		k = k + 1
		out[k] = x
	end
	return out, k
end

local function Fill(catalog, list, count)
	for i = 1, count do
		local e = list[i]
		AddEntry(catalog, e[1], e[2], e[4], e[5])
	end
	return catalog
end

-- Creature models by kind: a creature's name, or named after the model file;
-- 2 and 3 are the same for the models OctoWoW added to the stock 1.12.1 client.
M.KIND_CREATURE, M.KIND_MODEL, M.KIND_NEW, M.KIND_NEW_MODEL = 0, 1, 2, 3
-- Models brought over from later expansions by the porting tool, listed in
-- DMorph_Ported\Ported.lua (with the DMorph packs: Data\patch-Z-octo-*.mpq, from the Octo Installer).
M.KIND_PORTED = 4
M.MODEL_FILTERS = {
	{ text = "All models" },
	{ text = "Creatures", kinds = { [0] = true, [2] = true } },
	{ text = "Bosses", tag = "boss" },
	{ text = "Rare creatures", tag = "rare" },
	{ text = "Mounts", tag = "mount" },
	{ text = "Other models", kinds = { [1] = true, [3] = true } },
	{ text = "New in OctoWoW", kinds = { [2] = true, [3] = true } },
	{ text = "Ported (later expansions)", kinds = { [4] = true } },
}
-- Items and sets are kind 0 (stock 1.12.1) or 2 (added by Turtle WoW / OctoWoW).
M.ITEM_FILTERS = {
	{ text = "All items" },
	{ text = "1.12 items", kinds = { [0] = true } },
	{ text = "New in OctoWoW", kinds = { [2] = true } },
	{ text = "Ported (later expansions)", kinds = { [4] = true } },
}
M.SET_FILTERS = {
	{ text = "All sets" },
	{ text = "1.12 sets", kinds = { [0] = true } },
	{ text = "New in OctoWoW", kinds = { [2] = true } },
	{ text = "Ported (later expansions)", kinds = { [4] = true } },
	-- 3.3: only sets whose 3D pieces all exist for the race you show (Retail made no Draenei model for some).
	{ text = "Fits my race", fits = true },
}
-- Item and set quality, as GetItemInfo() numbers it.
-- Item kinds (class * 100 + subclass, Data/ItemTypes.lua), in the order the
-- filter lists them: armour by material, then weapons.
M.ITEM_TYPES = {
	{ 401, "Cloth" }, { 402, "Leather" }, { 403, "Mail" }, { 404, "Plate" }, { 406, "Shield" },
	{ 400, "Miscellaneous" }, { 407, "Libram" }, { 408, "Idol" }, { 409, "Totem" },
	{ 215, "Dagger" }, { 213, "Fist weapon" }, { 200, "One-handed axe" }, { 204, "One-handed mace" },
	{ 207, "One-handed sword" }, { 201, "Two-handed axe" }, { 205, "Two-handed mace" },
	{ 208, "Two-handed sword" }, { 206, "Polearm" }, { 210, "Staff" }, { 217, "Spear" }, { 202, "Bow" },
	{ 218, "Crossbow" }, { 203, "Gun" }, { 216, "Thrown" }, { 219, "Wand" }, { 214, "Miscellaneous weapon" },
	{ 220, "Fishing pole" },
}
M.ITEM_TYPE_NAMES = {}
for i = 1, table.getn(M.ITEM_TYPES) do
	M.ITEM_TYPE_NAMES[M.ITEM_TYPES[i][1]] = M.ITEM_TYPES[i][2]
end
-- GetItemInfo's English sub-types, for items no data file knows.
local SUBTYPES = {
	Armor = { Miscellaneous = 400, Cloth = 401, Leather = 402, Mail = 403, Plate = 404, Shields = 406,
		Librams = 407, Idols = 408, Totems = 409 },
	Weapon = { ["One-Handed Axes"] = 200, ["Two-Handed Axes"] = 201, Bows = 202, Guns = 203,
		["One-Handed Maces"] = 204, ["Two-Handed Maces"] = 205, Polearms = 206, ["One-Handed Swords"] = 207,
		["Two-Handed Swords"] = 208, Staves = 210, ["Fist Weapons"] = 213, Miscellaneous = 214, Daggers = 215,
		Thrown = 216, Spears = 217, Crossbows = 218, Wands = 219, ["Fishing Pole"] = 220 },
}

M.QUALITY_FILTERS = {
	{ text = "Any quality" },
	{ text = "Poor", quality = 0 },
	{ text = "Common", quality = 1 },
	{ text = "Uncommon", quality = 2 },
	{ text = "Rare", quality = 3 },
	{ text = "Epic", quality = 4 },
	{ text = "Legendary", quality = 5 },
}

-- Display and item IDs that can't show in this client: Data/HiddenModels.lua
-- and Data/HiddenItems.lua, written by tools/build_models.ps1 and
-- tools/build_items.ps1 from the game's own files.
local hiddenModels, hiddenItems

local function ReadIDs(text)
	local set = {}
	for id in string.gfind(text or "", "%d+") do
		set[tonumber(id)] = true
	end
	return set
end

local function HiddenModels()
	if not hiddenModels then
		hiddenModels = ReadIDs(DmorphOcto_HiddenModels)
		DmorphOcto_HiddenModels = nil
		-- Data/CrashModels.lua: ported looks that crash the client; marked "crash" so morphs say why
		for id in string.gfind(DmorphOcto_CrashModels or "", "%d+") do
			hiddenModels[tonumber(id)] = "crash"
		end
		DmorphOcto_CrashModels = nil
	end
	return hiddenModels
end

-- A look whose model crashes the game (Data/CrashModels.lua): never worn, never listed.
function M.IsCrashModel(displayID)
	return HiddenModels()[tonumber(displayID or 0) or 0] == "crash"
end

local function HiddenItems()
	if not hiddenItems then
		hiddenItems = ReadIDs(DmorphOcto_HiddenItems)
		DmorphOcto_HiddenItems = nil
	end
	return hiddenItems
end

-- Display IDs from Data/Ported.lua: only PCs with the same ported pack have
-- their models. Others see your own model instead (Share.lua sends ported
-- looks apart, tagged with the pack, to DMorph users who have the same one).
local portedIDs = {}

-- Which ported pack this PC has: the porting tool's DmorphOcto_PortedPack if
-- it wrote one, else how many models, items and sets Ported.lua's three lists
-- have (read here, as Ported.lua loads before this file and the lists are
-- dropped once parsed). Two PCs with the same pack (Pack Ported.bat /
-- Install Ported.bat) match. Rows, not the lists' sizes (before 2.17.1): a
-- fix to the names or tags (mount names, rider poses) changed the size and
-- stopped two PCs with the same models seeing each other's ported looks.
local function Rows(text)
	local n, at = 0, strfind(text or "", "\n", 1, true)
	while at do
		n = n + 1
		at = strfind(text, "\n", at + 1, true)
	end
	return n
end
local portedPack
if type(DmorphOcto_PortedPack) == "string" then
	portedPack = DmorphOcto_PortedPack
elseif DmorphOcto_PortedData or DmorphOcto_PortedItems then
	portedPack = "P" .. Rows(DmorphOcto_PortedData) .. "x" .. Rows(DmorphOcto_PortedItems)
		.. "x" .. Rows(DmorphOcto_PortedSets)
end
if portedPack and not strfind(portedPack, "^%w+$") then
	portedPack = nil
end
-- The novelty models (Data\patch-}.mpq): wowport novpack writes the archive's hash into the ported list as
-- DmorphOcto_NoveltyPack, and Pack Ported.bat carries both to friends (user, 15 Dec 2026: share the dildo).
-- Only PCs with that same archive share those looks, so it is part of the pack ID. (No file-level local:
-- this chunk is at Lua's 200-locals limit.)
if type(DmorphOcto_NoveltyPack) == "string" and strfind(DmorphOcto_NoveltyPack, "^%w+$") then
	portedPack = (portedPack or "P") .. "n" .. DmorphOcto_NoveltyPack
	M.noveltyPack = DmorphOcto_NoveltyPack
else
	M.noveltyPack = nil
end

-- Rider poses: ported mounts whose riders Blizzard poses another way (Ported.lua's
-- tag "rider<animation>": 120 stands crouched on the mage discs, boards, kites
-- and carpets, 97 sits). DmorphHelper v14 (DmorphHelper_SetRiderPose) puts them
-- on whoever rides one. Read now, before the list is parsed and dropped.
local riderPoses = {}
for id, anim in string.gfind(DmorphOcto_PortedData or "", "(%d+)\t[^\t\r\n]*\t[^\t\r\n]*rider(%d+)") do
	riderPoses[tonumber(id)] = tonumber(anim)
end
function M.GetRiderPose(displayID)
	return riderPoses[tonumber(displayID or 0)]
end

local posesRegistered
local function RegisterRiderPoses()
	if posesRegistered or type(DmorphHelper_SetRiderPose) ~= "function" or not next(riderPoses) then
		return
	end
	posesRegistered = true
	for id, anim in pairs(riderPoses) do
		-- An error: the helper couldn't change the game's riding pose (/dmorph check says so).
		if not pcall(DmorphHelper_SetRiderPose, id, anim) then
			return
		end
	end
end
function M.GetPortedPack()
	return portedPack
end
-- Single entries straight from the data texts, each remembered: the lists themselves are only built for the tabs
-- that show them (2 Jan 2027: one question about one item or model unpacked tens of thousands of entries).
-- displays: display ID -> { name, kind, ported }; rows: ported item ID -> its row; slots: item ID -> its slots.
-- false: there is none.
local Find = { displays = {}, rows = {}, slots = {}, count = {} }
-- Where the line that starts with `key` (an ID and its tab) begins, or nil.
function Find.Line(text, key)
	if strsub(text or "", 1, strlen(key)) == key then
		return 1
	end
	local at = strfind(text or "", "\n" .. key, 1, true)
	return at and at + 1
end
-- The same by ID in a text whose IDs go up (the ported lists; a line that doesn't is still found, by reading it all):
-- halves the text until a few lines are left.
function Find.Sorted(text, id)
	local low, high = 1, strlen(text or "") + 1 -- low: where a line starts; no line from `high` on can be it
	while high - low > 300 do
		local mid = math.floor((low + high) / 2)
		local at, _, here = strfind(text, "\n(%d+)", mid)
		if at and at + 1 < high and tonumber(here) <= id then
			low = at + 1
		else
			high = mid
		end
	end
	while low and low < high do
		local _, _, here = strfind(text, "^(%d+)\t", low)
		if tonumber(here) == id then
			return low
		end
		low = strfind(text, "\n", low, true)
		low = low and low + 1
	end
	return Find.Line(text, id .. "\t")
end
-- A display's entry as GetCreatureCatalog has it, while that list isn't read: the first by name of all its names.
function Find.Display(id)
	local entry = Find.displays[id]
	if entry ~= nil then
		return entry
	end
	entry = false
	local ported
	local function Offer(name, kind)
		if name and (not entry or strlower(name) < strlower(entry[1])) then
			entry = { name, kind }
		end
	end
	if not HiddenModels()[id] then
		local key = id .. "\t"
		local at = Find.Line(DmorphOcto_CreatureData, key)
		if at then
			local _, _, name = strfind(DmorphOcto_CreatureData, "^%d+\t([^\r\n]+)", at)
			Offer(name, M.KIND_CREATURE)
		end
		at = Find.Line(DmorphOcto_ModelData, key)
		if at then
			local _, _, kind, name = strfind(DmorphOcto_ModelData, "^%d+\t(%d)\t([^\r\n]+)", at)
			Offer(name, tonumber(kind))
		end
		at = Find.Sorted(DmorphOcto_PortedData, id)
		if at then
			local _, _, name = strfind(DmorphOcto_PortedData, "^%d+\t([^\t\r\n]+)", at)
			Offer(name, M.KIND_PORTED)
			ported = name ~= nil
		end
	end
	if id >= 990101 and id <= 990999 and M.noveltyPack and M.PvP and M.PvP.NoveltyName then
		local name = M.PvP.NoveltyName(id)
		Offer(name, M.KIND_PORTED)
		ported = ported or name ~= nil
	end
	if entry then
		entry[3] = ported
	end
	Find.displays[id] = entry
	return entry
end

function M.IsPorted(displayID)
	displayID = tonumber(displayID or 0)
	if creatures or not displayID then
		return portedIDs[displayID or 0] == true
	end
	local entry = Find.Display(displayID)
	return entry and entry[3] or false
end

-- Creatures.lua (named creatures) and Models.lua (every other display ID the
-- client has) together list every model, less the ones that can't show.
function M.GetCreatureCatalog()
	if creatures then
		return creatures
	end
	local hidden = HiddenModels()
	local named, other, n, m = {}, {}, 0, 0
	for id, name in string.gfind(DmorphOcto_CreatureData or "", "(%d+)\t([^\r\n]+)") do
		id = tonumber(id)
		if not hidden[id] then
			n = n + 1
			named[n] = { id, name, strlower(name), 0, M.KIND_CREATURE }
		end
	end
	for id, kind, name in string.gfind(DmorphOcto_ModelData or "", "(%d+)\t(%d)\t([^\r\n]+)") do
		id = tonumber(id)
		if not hidden[id] then
			m = m + 1
			other[m] = { id, name, strlower(name), 0, tonumber(kind) }
		end
	end
	DmorphOcto_CreatureData, DmorphOcto_ModelData = nil, nil -- the parsed tables replace the text
	local all, count = Merge(named, n, other, m)
	-- Data/Ported.lua: displayID<TAB>name<TAB>tags ("mount").
	local ported, p, portedMounts = {}, 0, {}
	for id, name, tags in string.gfind(DmorphOcto_PortedData or "", "(%d+)\t([^\t\r\n]+)\t?([^\r\n]*)") do
		id = tonumber(id)
		if not hidden[id] then
			p = p + 1
			ported[p] = { id, name, strlower(name), 0, M.KIND_PORTED }
			portedIDs[id] = true
			if strfind(tags, "mount") then
				portedMounts[id] = true
			end
		end
	end
	DmorphOcto_PortedData = nil
	-- The novelty displays count as ported: shared only in the pack's part, with PCs that have the same archive.
	local novelty = M.noveltyPack and M.PvP and M.PvP.NoveltyName
	if novelty then
		for id = 990101, 990999 do
			local name = novelty(id)
			if name then
				p = p + 1
				ported[p] = { id, name, strlower(name), 0, M.KIND_PORTED }
				portedIDs[id] = true
			end
		end
	end
	table.sort(ported, Before)
	creatures = Fill(NewCatalog(), Merge(all, count, ported, p))
	Find.displays = {}
	-- Tags for the filters: bosses and rares by display and name, mounts by
	-- display. Data/ModelTags.lua (OctoWoW's client and Turtle WoW's ranks) and
	-- Data/ClassicTags.lua (the 1.12.1 database); a boss stays a boss. A mount
	-- with its own name (Blizzard's) is listed under that name only, not under
	-- every creature that shares the display.
	local byName, mounts, mountTitles, titled, tagged = {}, {}, {}, {}, {}
	for _, text in ipairs({ DmorphOcto_TagData or "", DmorphOcto_ClassicTagData or "" }) do
		for id, tag, name in string.gfind(text, "(%d+)\t(%a+)\t([^\r\n]*)") do
			if tag == "mount" then
				mounts[tonumber(id)] = true
				if name ~= "" then
					mountTitles[id .. "\t" .. strlower(name)] = true
				end
			else
				local key = id .. "\t" .. strlower(name)
				if byName[key] ~= "boss" then
					byName[key] = tag
				end
				tagged[tonumber(id)] = true
			end
		end
	end
	DmorphOcto_TagData, DmorphOcto_ClassicTagData = nil, nil
	for id in pairs(portedMounts) do
		mounts[id] = true
	end
	-- Displays with an entry under the mount's own name (else every entry counts).
	for i = 1, creatures.count do
		if mounts[creatures.ids[i]] and mountTitles[creatures.ids[i] .. "\t" .. creatures.lower[i]] then
			titled[creatures.ids[i]] = true
		end
	end
	creatures.tags = {}
	for i = 1, creatures.count do
		local id = creatures.ids[i]
		if tagged[id] or mounts[id] then
			local key = id .. "\t" .. creatures.lower[i]
			local tag = byName[key]
			if mounts[id] and (not titled[id] or mountTitles[key]) then
				tag = (tag and (tag .. " ") or "") .. "mount"
			end
			creatures.tags[i] = tag
		end
	end
	return creatures
end

-- Inventory slots by the INVTYPE_ name GetItemInfo() returns.
local EQUIP_SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 },
	INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
	INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_CLOAK = { 15 }, INVTYPE_TABARD = { 19 },
	INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
	INVTYPE_SHIELD = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 },
	INVTYPE_RANGED = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
}
M.EQUIP_SLOTS = EQUIP_SLOTS

-- Developers' test items ("Kazgrim Test Helm", "1000 Test dagger 60 blue"):
-- "test" as a word in the name.
local function IsTestItem(lower)
	local at, stop = strfind(lower, "test", 1, true)
	while at do
		if not strfind(strsub(lower, at - 1, at - 1), "%a") and not strfind(strsub(lower, stop + 1, stop + 1), "%a") then
			return true
		end
		at, stop = strfind(lower, "test", stop + 1, true)
	end
	return false
end

local function ParseItems(text, kind, list, n, skip)
	local hidden = HiddenItems()
	for id, quality, name in string.gfind(text or "", "(%d+)\t(%d)\t([^\r\n]+)") do
		id = tonumber(id)
		if not ((skip and skip[id]) or hidden[id] or IsTestItem(strlower(name))) then
			n = n + 1
			list[n] = { id, name, strlower(name), tonumber(quality), kind }
		end
	end
	return list, n
end

-- Items the game told us about in this or an earlier session (see Item
-- lookup), saved as DmorphOctoAccount.itemInfo[id] = "slots<TAB>quality<TAB>name".
local function LearnedItems(slot, skip)
	local list, n, hidden = {}, 0, HiddenItems()
	for id, info in pairs(account.itemInfo) do
		if info and not skip[id] and not hidden[id] then
			local _, _, slots, quality, name = strfind(info, "^([%d,]+)\t(%-?%d+)\t(.+)$")
			if slots and strfind("," .. slots .. ",", "," .. slot .. ",", 1, true) and not IsTestItem(strlower(name)) then
				n = n + 1
				list[n] = { id, name, strlower(name), tonumber(quality), M.KIND_NEW }
			end
		end
	end
	table.sort(list, Before)
	return list, n
end

-- itemID -> kind, from Data/ItemTypes.lua and ItemsExtra.lua's item cache
-- kinds, read once.
local itemTypes
local function ReadItemTypes()
	itemTypes = {}
	for _, text in ipairs({ DmorphOcto_ItemTypeData or "", DmorphOcto_ItemTypeExtra or "" }) do
		for kind, list in string.gfind(text, "(%d+)\t([%d,]+)") do
			kind = tonumber(kind)
			for id in string.gfind(list, "%d+") do
				itemTypes[tonumber(id)] = kind
			end
		end
	end
	DmorphOcto_ItemTypeData, DmorphOcto_ItemTypeExtra = nil, nil
end

-- Ported weapons (Data/Ported.lua, DmorphOcto_PortedItems): item IDs only this
-- PC has. DmorphHelper v10+ answers the game's item cache for them with a real
-- item of the same kind (the template: held and sheathed the same) showing
-- the ported model. Kind -> the slots it fits (armour lines name their slot).
local PORTED_SLOTS = {
	[200] = { 16, 17 }, [204] = { 16, 17 }, [207] = { 16, 17 }, [213] = { 16, 17 }, [215] = { 16, 17 },
	[201] = { 16 }, [205] = { 16 }, [206] = { 16 }, [208] = { 16 }, [210] = { 16 },
	[202] = { 18 }, [203] = { 18 }, [216] = { 18 }, [218] = { 18 }, [219] = { 18 },
	[214] = { 17 }, [406] = { 17 },
}
-- The list stays text (48,565 rows were 23 MB of tables): virtualID<TAB>display<TAB>kind<TAB>template<TAB>name
-- [<TAB>slot[<TAB>quality[<TAB>sheath]]] (slot 0 or none: the slots its kind fits; quality none: epic; sheath none: the
-- template's. 4.4.2: the TBC Warglaives sheathe on the back, 1, as in TBC; older DMorphs skip the column).
function Find.PortedText()
	if not Find.ported then
		Find.ported, DmorphOcto_PortedItems = DmorphOcto_PortedItems or "", nil
		-- The porting tool numbers its items from 900001; the server's own start again at 1000005.
		Find.portedEnd = (strfind(Find.ported, "^%d%d%d%d%d%d%d") or strfind(Find.ported, "\n%d%d%d%d%d%d%d"))
			and 2147483648 or 1000000
	end
	return Find.ported
end
-- Ported item `itemID`'s row, or nil: one table per item, remembered (its template may be changed).
local function PortedRow(itemID)
	if type(itemID) ~= "number" or itemID < 900000 then
		return nil
	end
	local row = Find.rows[itemID]
	if row == nil then
		local text = Find.PortedText()
		if itemID >= Find.portedEnd then
			return nil
		end
		row = false
		local at = Find.Sorted(text, itemID)
		if at then
			local _, _, display, kind, template, name, slot, quality, sheath = strfind(text,
				"^%d+\t(%d+)\t(%d+)\t(%d+)\t([^\t\r\n]+)\t?(%d*)\t?(%d*)\t?(%d*)", at)
			if name then
				slot = tonumber(slot)
				if slot == 0 then
					slot = nil
				end
				row = { display = tonumber(display), kind = tonumber(kind), template = tonumber(template),
					name = name, slot = slot, quality = tonumber(quality) or 4, sheath = tonumber(sheath) }
			end
		end
		Find.rows[itemID] = row
	end
	return row or nil
end

function M.IsPortedItem(itemID)
	return PortedRow(tonumber(itemID or 0)) ~= nil
end

local function HasVirtualItems()
	return type(DmorphHelper_SetVirtualItem) == "function"
end
M.HasVirtualItems = HasVirtualItems

-- Tells DmorphHelper about every ported weapon, and asks the server for the
-- template items the game hasn't seen (their records are copied).
local function RegisterPortedItems()
	if Find.registered or not HasVirtualItems() or Find.PortedText() == "" then
		return
	end
	Find.registered = true
	local function Ask(template)
		local ok, name = pcall(GetItemInfo, template)
		if not (ok and name) and type(C_Item) == "table" then
			pcall(C_Item.RequestLoadItemDataByID, template)
		end
	end
	-- A helper that reads the whole list itself: -> how many, and the templates they copy ("2947,15808,...").
	if type(DmorphHelper_SetVirtualItems) == "function" then
		local ok, count, templates = pcall(DmorphHelper_SetVirtualItems, Find.PortedText())
		if ok and count and templates then
			for template in string.gfind(templates, "%d+") do
				Ask(tonumber(template))
			end
			return
		end
	end
	local asked = {}
	for id, display, template, sheath in string.gfind(Find.PortedText(),
		"(%d+)\t(%d+)\t%d+\t(%d+)\t[^\t\r\n]+\t?%d*\t?%d*\t?(%d*)") do
		pcall(DmorphHelper_SetVirtualItem, tonumber(id), tonumber(template), tonumber(display), tonumber(sheath))
		if not asked[template] then
			asked[template] = true
			Ask(tonumber(template))
		end
	end
end
M.RegisterPortedItems = RegisterPortedItems

-- An item's kind (401 cloth, 215 dagger, ...: M.ITEM_TYPES), or nil. Items no
-- data file knows are asked from the game, which knows the ones it has seen.
function M.GetItemType(itemID)
	local ported = PortedRow(itemID)
	if ported then
		return ported.kind
	end
	if not itemTypes then
		ReadItemTypes()
	end
	local kind = itemTypes[itemID]
	if not kind then
		local ok, _, _, _, _, class, subclass = pcall(GetItemInfo, itemID)
		kind = ok and SUBTYPES[class or ""] and SUBTYPES[class][subclass or ""]
		if kind then
			itemTypes[itemID] = kind
		end
	end
	return kind
end

-- The kinds a catalogue's entries have, in M.ITEM_TYPES' order, each with how
-- many: { { kind, name, count }, ... }.
function M.GetCatalogTypes(catalog)
	local counts = {}
	for i = 1, catalog.count do
		local kind = catalog.types and catalog.types[i]
		if kind then
			counts[kind] = (counts[kind] or 0) + 1
		end
	end
	local list = {}
	for i = 1, table.getn(M.ITEM_TYPES) do
		local kind = M.ITEM_TYPES[i][1]
		if counts[kind] then
			table.insert(list, { kind, M.ITEM_TYPES[i][2], counts[kind] })
		end
	end
	return list
end

-- The game's own items of a slot, sorted by name: Items.lua (the 1.12.1 database), then
-- ItemsExtra.lua (Turtle WoW and OctoWoW) and the items looked up in game.
function Find.GameItems(slot)
	InitDB()
	local base, n = ParseItems(DmorphOcto_ItemData and DmorphOcto_ItemData[slot], 0, {}, 0)
	local seen = {}
	for i = 1, n do
		seen[base[i][1]] = true
	end
	local extra, m = ParseItems(DmorphOcto_ItemExtra and DmorphOcto_ItemExtra[slot], M.KIND_NEW, {}, 0, seen)
	for i = 1, m do
		seen[extra[i][1]] = true
	end
	local learned, k = LearnedItems(slot, seen)
	local both, count = Merge(base, n, extra, m)
	return Merge(both, count, learned, k)
end
-- One of them: its name and quality, or nil when it isn't in that slot's list.
function Find.Item(slot, itemID)
	if HiddenItems()[itemID] then
		return nil
	end
	for i = 1, 2 do
		local data = DmorphOcto_ItemData
		if i == 2 then
			data = DmorphOcto_ItemExtra
		end
		local text = data and data[slot]
		local at = Find.Line(text, itemID .. "\t")
		if at then
			local _, _, quality, name = strfind(text, "^%d+\t(%d)\t([^\r\n]+)", at)
			if name and not IsTestItem(strlower(name)) then
				return name, tonumber(quality)
			end
		end
	end
	InitDB()
	local _, _, slots, quality, name = strfind(account.itemInfo[itemID] or "", "^([%d,]+)\t(%-?%d+)\t(.+)$")
	if slots and strfind("," .. slots .. ",", "," .. slot .. ",", 1, true) and not IsTestItem(strlower(name)) then
		return name, tonumber(quality)
	end
end
-- Ported weapons and armour are listed with their Retail quality.
-- (4.4.1) The pack lists some legendaries as epic (Warglaives of Azzinoth, Thunderfury), so the
-- Legendary filter hid them (user, 16 Dec: "my game doesn't have them either"): a ported item takes
-- the quality of a game item with the same name, and a few Retail-only legendaries are named here.
function Find.NameQuality(all, total)
	local nameQuality = { shadowmourne = 5, ["dragonwrath, tarecgosa's rest"] = 5,
		["golad, twilight of aspects"] = 5, ["tiriosh, nightmare of ages"] = 5 }
	for i = 1, total do
		local q = all[i][4]
		if q and q > (nameQuality[all[i][3]] or 0) then
			nameQuality[all[i][3]] = q
		end
	end
	return nameQuality
end
function Find.PortedQuality(lower, quality, nameQuality)
	quality = tonumber(quality) or 4
	local _, _, plain = strfind(lower, "^(.-) %(look %d+%)$")
	local q = nameQuality[plain or lower]
	return (q and q > quality) and q or quality
end
-- The ported items with this (lower case) text in their name, whole: only with exactly that name, or that and
-- " (look 2)": { ID = true }.
function Find.PortedNamed(name, whole)
	local pattern = string.gsub(string.gsub(name, "(%W)", "%%%1"), "%l", function(c)
		return "[" .. c .. strupper(c) .. "]"
	end)
	pattern = "(%d+)\t%d+\t%d+\t%d+\t" .. (whole and "" or "[^\t\r\n]-") .. pattern .. "([^\t\r\n]*)"
	local found, text = {}, Find.PortedText()
	local function Found(id, rest)
		if id and (not whole or rest == "" or strfind(rest, "^ %([Ll][Oo][Oo][Kk] %d+%)$")) then
			found[tonumber(id)] = true
		end
	end
	local _, _, id, rest = strfind(text, "^" .. pattern)
	Found(id, rest)
	for id, rest in string.gfind(text, "\n" .. pattern) do
		Found(id, rest)
	end
	return found
end
-- The ported items of a slot: { id, name, lowercase name, quality, kind, item kind }, and how many. Only the slot's
-- own lines are unpacked.
function Find.PortedIn(slot, nameQuality)
	local list, n, text, own, kinds = {}, 0, Find.PortedText(), tostring(slot), {}
	for kind, slots in pairs(PORTED_SLOTS) do
		if slots[1] == slot or slots[2] == slot then
			kinds[tostring(kind)] = true
		end
	end
	for at, kind, fits in string.gfind(text, "()%d+\t%d+\t(%d+)\t%d+\t[^\t\r\n]+\t?(%d*)\t?%d*\t?%d*") do
		if fits == own or ((fits == "" or fits == "0") and kinds[kind]) then
			local _, _, id, name, quality = strfind(text, "^(%d+)\t%d+\t%d+\t%d+\t([^\t\r\n]+)\t?%d*\t?(%d*)", at)
			local lower = strlower(name)
			n = n + 1
			list[n] = { tonumber(id), name, lower, Find.PortedQuality(lower, quality, nameQuality), M.KIND_PORTED, tonumber(kind) }
		end
	end
	table.sort(list, Before)
	return list, n
end

-- Every item that fits the slot: the game's own and the ported ones.
function M.GetItemCatalog(slot)
	if not items[slot] then
		local all, total = Find.GameItems(slot)
		local ported, p = Find.PortedIn(slot, Find.NameQuality(all, total))
		local merged, mergedCount = Merge(all, total, ported, p)
		-- The off hand also lists the main hand's two-handers (user, 29 Oct: two
		-- two-handers, held as one-handers): worn there, they're held one-handed.
		if slot == 17 then
			local main, extra, e, have = M.GetItemCatalog(16), {}, 0, {}
			for i = 1, mergedCount do
				have[merged[i][1]] = true
			end
			for i = 1, main.count do
				local id = main.ids[i]
				if not have[id] and M.TWO_HANDED[main.types[i] or M.GetItemType(id) or 0] then
					e = e + 1
					extra[e] = { id, main.names[i], main.lower[i], main.quality[i], main.kind[i], main.types[i] }
				end
			end
			merged, mergedCount = Merge(merged, mergedCount, extra, e)
		end
		local catalog = Fill(NewCatalog(), merged, mergedCount)
		catalog.types = {}
		for i = 1, catalog.count do
			catalog.types[i] = merged[i][6] or M.GetItemType(catalog.ids[i])
		end
		catalog.itemIDs = true
		items[slot] = catalog
	end
	return items[slot]
end

-- The Slutmog tab's list (user, 18 Oct: "its own tab"): every revealing piece
-- (Data/Slutmog.lua) and OctoWoW's invisible Unseen Fashion items, from the
-- armour slots' item lists; catalog.slots[i] is the slot it's worn in.
-- Rebuilt when looked-up items join the lists.
local slutmogCatalog
M.SLUTMOG_SLOTS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 15, 19 }
function M.GetSlutmogCatalog()
	local version = M.GetItemsVersion()
	if not slutmogCatalog or slutmogCatalog.version ~= version then
		local list, n, slotOf = {}, 0, {}
		-- The few ported ones, by slot: the slots' whole lists aren't built for this.
		local ported = {}
		local function Ported(id)
			local row = PortedRow(id)
			if row and row.slot then
				ported[row.slot] = ported[row.slot] or {}
				table.insert(ported[row.slot], { id, row.name, strlower(row.name), row.quality, M.KIND_PORTED })
			end
		end
		M.IsSlutmogItem(0) -- reads the list
		for id in pairs(Find.slutmog) do
			Ported(id)
		end
		for id in pairs(Find.PortedNamed("unseen fashion")) do
			if not Find.slutmog[id] then
				Ported(id)
			end
		end
		for s = 1, table.getn(M.SLUTMOG_SLOTS) do
			local slot = M.SLUTMOG_SLOTS[s]
			local function Add(c)
				if not slotOf[c[1]] and M.IsSlutmogItem(c[1], c[3]) then
					n = n + 1
					list[n] = c
					slotOf[c[1]] = slot
				end
			end
			local all, total = Find.GameItems(slot)
			for i = 1, total do
				Add(all[i])
			end
			if ported[slot] then
				local nameQuality = Find.NameQuality(all, total)
				for i = 1, table.getn(ported[slot]) do
					local c = ported[slot][i]
					c[4] = Find.PortedQuality(c[3], c[4], nameQuality)
					Add(c)
				end
			end
		end
		table.sort(list, Before)
		slutmogCatalog = Fill(NewCatalog(), list, n)
		slutmogCatalog.slots = {}
		for i = 1, slutmogCatalog.count do
			slutmogCatalog.slots[i] = slotOf[slutmogCatalog.ids[i]]
		end
		slutmogCatalog.version = version
	end
	return slutmogCatalog
end

-- The slots an item can be morphed into, or nil if it isn't known.
function M.GetItemSlots(itemID)
	if type(itemID) ~= "number" then
		return nil
	end
	if Find.slots[itemID] ~= nil then
		return Find.slots[itemID] or nil
	end
	local fits, list, p = {}, {}, PortedRow(itemID)
	if p then
		local own = p.slot and { p.slot } or PORTED_SLOTS[p.kind] or {}
		for i = 1, table.getn(own) do
			fits[own[i]] = true
		end
	else
		for i = 1, table.getn(SLOT_ORDER) do
			fits[SLOT_ORDER[i]] = Find.Item(SLOT_ORDER[i], itemID) ~= nil
		end
	end
	-- The off hand lists the main hand's two-handers too.
	local kind = 0
	if fits[16] and not fits[17] then
		kind = M.GetItemType(itemID)
		fits[17] = kind and M.TWO_HANDED[kind]
	end
	for i = 1, table.getn(SLOT_ORDER) do
		if fits[SLOT_ORDER[i]] then
			table.insert(list, SLOT_ORDER[i])
		end
	end
	if not list[1] then
		list = false
	end
	if kind then -- (one the game doesn't know yet is asked again)
		Find.slots[itemID] = list
	end
	return list or nil
end

-- Looked-up items join the lists: the slots they fit are listed again the next time they're needed, and the sets they
-- change rated again (2 Jan 2027: every one of them had every list built again).
function Find.Arrived(ids)
	for id in pairs(ids) do
		Find.slots[id] = nil
		local slots = M.GetItemSlots(id) or {}
		for i = 1, table.getn(slots) do
			items[slots[i]] = nil
			if slots[i] == 16 then
				items[17] = nil -- lists the main hand's two-handers
			end
		end
		if sets then
			sets.late = sets.late or {}
			sets.late[id] = true
		end
	end
	-- Kinds only the game knows: it may know more items by now.
	for _, catalog in pairs(items) do
		for i = 1, catalog.count do
			if not catalog.types[i] then
				catalog.types[i] = M.GetItemType(catalog.ids[i])
			end
		end
	end
end

-- Every item's quality at once, for the sets' list (thrown away after it): the game's own by ID, and the ported ones'
-- by ID - 900000 as quality * 1000 + kind (9000 +: fits no slot).
function Find.Qualities()
	local own, ported, names = {}, {}, {}
	for i = 1, table.getn(SLOT_ORDER) do
		local all, total = Find.GameItems(SLOT_ORDER[i])
		names[SLOT_ORDER[i]] = Find.NameQuality(all, total)
		for k = 1, total do
			own[all[k][1]] = own[all[k][1]] or all[k][4]
		end
	end
	for id, kind, name, slot, quality in string.gfind(Find.PortedText(),
		"(%d+)\t%d+\t(%d+)\t%d+\t([^\t\r\n]+)\t?(%d*)\t?(%d*)\t?%d*") do
		kind, slot = tonumber(kind), tonumber(slot) or 0
		if slot == 0 then
			slot = PORTED_SLOTS[kind] and PORTED_SLOTS[kind][1]
		end
		local q = 9
		if slot and names[slot] then
			q = Find.PortedQuality(strlower(name), quality, names[slot])
		end
		ported[tonumber(id) - 900000] = q * 1000 + kind
	end
	return own, ported
end
-- The armour most of a set's pieces are made of, or nil. ported: see Qualities; without it every piece is looked up.
function Find.SetKind(pieces, ported)
	local count, kind = Find.count, nil
	count[401], count[402], count[403], count[404] = 0, 0, 0, 0
	for k = 1, table.getn(pieces) do
		local piece = ported and ported[pieces[k] - 900000]
		if piece then
			piece = math.mod(piece, 1000)
		else
			piece = M.GetItemType(pieces[k])
		end
		if piece and count[piece] then
			count[piece] = count[piece] + 1
			if not kind or count[piece] > count[kind] then
				kind = piece
			end
		end
	end
	return kind
end
-- A set's quality is that of its best known piece.
function Find.RateSets()
	local own, ported = Find.Qualities()
	sets.types, sets.late = {}, nil
	for i = 1, sets.count do
		local pieces, best = sets.pieces[i], nil
		for k = 1, table.getn(pieces) do
			local quality = own[pieces[k]] or math.floor((ported[pieces[k] - 900000] or 9000) / 1000)
			if quality < 9 and (not best or quality > best) then
				best = quality
			end
		end
		sets.quality[i], sets.types[i] = best, Find.SetKind(pieces, ported)
	end
end
-- The same after looked-up items arrived (sets.late): one can only raise a set, by being a piece of it or by
-- naming a ported piece's quality.
function Find.RateLate()
	local raise = {}
	for id in pairs(sets.late) do
		local slots = M.GetItemSlots(id)
		local name, quality
		if slots then
			name, quality = Find.Item(slots[1], id)
		end
		if quality then
			raise[id] = quality
			for other in pairs(Find.PortedNamed(strlower(name), true)) do
				local theirs = M.GetItemSlots(other)
				if theirs and Find.Item(theirs[1], id) and quality > (raise[other] or 0) then
					raise[other] = quality
				end
			end
		end
	end
	sets.late = nil
	for i = 1, sets.count do
		local pieces, again = sets.pieces[i], sets.kind[i] ~= M.KIND_PORTED
		for k = 1, table.getn(pieces) do
			local quality = raise[pieces[k]]
			if quality then
				again = true
				if not sets.quality[i] or quality > sets.quality[i] then
					sets.quality[i] = quality
				end
			end
		end
		if again then
			sets.types[i] = Find.SetKind(pieces)
		end
	end
end
-- Whether an item is a piece of some set.
function Find.IsPiece(itemID)
	local all = M.GetSetCatalog().pieces
	for i = 1, table.getn(all) do
		for k = 1, table.getn(all[i]) do
			if all[i][k] == itemID then
				return true
			end
		end
	end
	return false
end

-- Every item set in the client, with the pieces that show on a character. A
-- set's quality is that of its best known piece.
function M.GetSetCatalog()
	if not sets then
		sets = NewCatalog()
		sets.pieces = {}
		sets.expansion = {}
		local list, n = {}, 0
		local function Pieces(text)
			local pieces = {}
			for piece in string.gfind(text, "%d+") do
				table.insert(pieces, tonumber(piece))
			end
			return pieces
		end
		for id, kind, name, pieces in string.gfind(DmorphOcto_SetData or "", "(%d+)\t(%d)\t([^\t\r\n]+)\t([%d,]+)") do
			n = n + 1
			list[n] = { tonumber(id), name, strlower(name), tonumber(kind), Pieces(pieces) }
		end
		-- Data/Ported.lua's sets (DmorphOcto_PortedSets: name<TAB>virtual items),
		-- only on the PC that has them; numbered after every real set.
		local p = 0
		-- A third column: the set's expansion (0 = Classic ... 11 = Midnight).
		for name, pieces, expansion in string.gfind(DmorphOcto_PortedSets or "", "([^\t\r\n]+)\t([%d,]+)\t?(%d*)") do
			p = p + 1
			n = n + 1
			list[n] = { 900000 + p, name, strlower(name), M.KIND_PORTED, Pieces(pieces), tonumber(expansion) or 0 }
		end
		DmorphOcto_SetData, DmorphOcto_PortedSets = nil, nil
		if p > 0 then
			table.sort(list, Before)
		end
		for i = 1, n do
			AddEntry(sets, list[i][1], list[i][2], nil, list[i][4])
			sets.pieces[sets.count] = list[i][5]
			sets.expansion[sets.count] = list[i][6] or 0
		end
	end
	if not sets.types then
		Find.RateSets()
	elseif sets.late then
		Find.RateLate()
	end
	return sets
end

-- The game's dressed NPCs of a race and gender (Data/Looks.lua), the fewest
-- clothes first. Each look is { displayID, skin, face, hair style, hair
-- colour, facial hair, pieces of clothing, outfit number }.
function M.GetLooks(race, gender)
	local key = race .. ":" .. gender
	if not looks[key] then
		local list, n, hidden = {}, 0, HiddenModels()
		local text = DmorphOcto_LookData and DmorphOcto_LookData[key] or ""
		for a, b, c, d, e, f, g, h in string.gfind(text, "(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)") do
			if not hidden[tonumber(a)] then
				n = n + 1
				list[n] = { tonumber(a), tonumber(b), tonumber(c), tonumber(d), tonumber(e), tonumber(f), tonumber(g), tonumber(h) }
			end
		end
		looks[key] = list
	end
	return looks[key]
end

-- The character creator's rows and the look field each one reads. NPC looks
-- are fixed combinations, so a row's < > goes to the next value some NPC of
-- that race has, in the look that keeps the most of the other rows.
M.LOOK_FEATURES = { "Skin colour", "Face", "Hair style", "Hair colour", "Facial hair", "Outfit" }
local LOOK_FIELDS = { 2, 3, 4, 5, 6, 8 }
-- What keeping each row is worth when another one changes. Each outweighs
-- all the ones below it: skin colour, hair style, hair colour, face, facial
-- hair, outfit.
local FEATURE_WEIGHTS = { 32, 4, 16, 8, 2, 1 }

-- The values row f (1-6) has among a race and gender's looks, sorted.
function M.GetLookValues(race, gender, f)
	local list = M.GetLooks(race, gender)
	local field = LOOK_FIELDS[f]
	local seen, values = {}, {}
	for k = 1, table.getn(list) do
		local v = list[k][field]
		if not seen[v] then
			seen[v] = true
			table.insert(values, v)
		end
	end
	table.sort(values)
	return values
end

-- Row f's value in a look.
function M.LookValue(look, f)
	return look[LOOK_FIELDS[f]]
end

-- The position of the look that has `value` in row f and keeps the most of
-- look `from`'s other rows (then the most similar clothes), or nil.
function M.FindLook(race, gender, f, value, from)
	local list = M.GetLooks(race, gender)
	local field, want = LOOK_FIELDS[f], list[from]
	local best, bestScore
	for k = 1, table.getn(list) do
		local look = list[k]
		if look[field] == value then
			local keep, pieces = 0, 0
			if want then
				for g = 1, 6 do
					if g ~= f and look[LOOK_FIELDS[g]] == want[LOOK_FIELDS[g]] then
						keep = keep + FEATURE_WEIGHTS[g]
					end
				end
				pieces = math.abs(look[7] - want[7])
			end
			local score = keep * 1000 - pieces * 20 - look[7]
			if not best or score > bestScore then
				best, bestScore = k, score
			end
		end
	end
	return best
end

-- Every value of row f and, for each, the look FindLook picks from look `from`.
function M.GetLookChoices(race, gender, f, from)
	local values, at = M.GetLookValues(race, gender, f), {}
	for i = 1, table.getn(values) do
		at[values[i]] = M.FindLook(race, gender, f, values[i], from)
	end
	return values, at
end

-- Row f of look `from` one value along (step 1 or -1, wrapping around). Returns
-- the new look's position, its place among the row's values, how many values
-- there are, and the other rows that had to change with it ({} if none); or
-- nil when every NPC of the race has the same value.
function M.StepLook(race, gender, f, from, step)
	local list = M.GetLooks(race, gender)
	local values = M.GetLookValues(race, gender, f)
	local n, cur = table.getn(values), list[from]
	if n < 2 or not cur then
		return nil
	end
	local pos = 1
	for i = 1, n do
		if values[i] == cur[LOOK_FIELDS[f]] then
			pos = i
		end
	end
	pos = math.mod(pos - 1 + step + n, n) + 1
	local k = M.FindLook(race, gender, f, values[pos], from)
	local changed = {}
	for g = 1, 6 do
		if g ~= f and list[k][LOOK_FIELDS[g]] ~= cur[LOOK_FIELDS[g]] then
			table.insert(changed, g)
		end
	end
	return k, pos, n, changed
end

-- Item lookup -------------------------------------------------------------------

-- ItemsExtra.lua lists items whose slot isn't known offline: OctoWoW items
-- from Atlas-CFM's loot tables and the item sets. In the background, a few a
-- second, the addon reads them from the client's cache or (with ClassicAPI)
-- asks the server, and saves the answers account-wide. Found ones join the
-- item lists and the sets.
local LOOKUP_STEP, LOOKUP_TIMEOUT, LOOKUP_PARALLEL = 0.25, 20, 4
local lookup = { pos = 1, count = 0, ids = {}, waiting = {}, waitCount = 0, left = 0, version = 0 }

local function CanAskServer()
	return type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function"
end

-- "slots<TAB>quality<TAB>name" for an item the client knows, false if it
-- doesn't show on a character, nil if the client doesn't know it yet.
local function ReadItemInfo(itemID)
	local ok, name, _, quality, _, _, _, _, equipLoc = pcall(GetItemInfo, itemID)
	if not (ok and name) then
		return nil
	end
	local slots = EQUIP_SLOTS[equipLoc or ""]
	if not slots then
		return false
	end
	return table.concat(slots, ",") .. "\t" .. (quality or 1) .. "\t" .. string.gsub(name, "\t", " ")
end

local function Record(itemID, info)
	if account.itemInfo[itemID] == nil and info ~= nil then
		account.itemInfo[itemID] = info
		lookup.left = lookup.left - 1
		if info then
			lookup.changed = lookup.changed or {}
			lookup.changed[itemID] = true
		end
	end
end

-- How many items are still to be looked up, and how many there were.
function M.GetLookupStatus()
	return lookup.left, lookup.count
end

-- Bumped whenever looked-up items join the lists, so the window can redraw.
function M.GetItemsVersion()
	return lookup.version
end

local function StartLookup()
	if lookup.started then
		return
	end
	lookup.started = true
	for id in string.gfind(DmorphOcto_ItemPending or "", "(%d+)\t") do
		id = tonumber(id)
		lookup.count = lookup.count + 1
		lookup.ids[lookup.count] = id
		if account.itemInfo[id] == nil then
			lookup.left = lookup.left + 1
		end
	end
	DmorphOcto_ItemPending = nil
	-- OctoWoW's "Summer Collection of Unseen Fashion" (invisible pieces; the tabard
	-- is 109): asked for once so they join the lists and the Slutmog filter.
	for id = 100, 160 do
		if account.itemInfo[id] == nil then
			lookup.count = lookup.count + 1
			lookup.ids[lookup.count] = id
			lookup.left = lookup.left + 1
		end
	end
end

local function LookupTick(elapsed)
	for id, wait in pairs(lookup.waiting) do
		if wait <= elapsed then
			-- No answer: try again next session.
			lookup.waiting[id] = nil
			lookup.waitCount = lookup.waitCount - 1
		else
			lookup.waiting[id] = wait - elapsed
		end
	end
	local askServer = CanAskServer()
	local checked = 0
	while lookup.pos <= lookup.count and checked < 40 and lookup.waitCount < LOOKUP_PARALLEL do
		local id = lookup.ids[lookup.pos]
		lookup.pos = lookup.pos + 1
		if account.itemInfo[id] == nil and not lookup.waiting[id] then
			checked = checked + 1
			local info = ReadItemInfo(id)
			if info ~= nil then
				Record(id, info)
			elseif askServer then
				lookup.waiting[id] = LOOKUP_TIMEOUT
				lookup.waitCount = lookup.waitCount + 1
				pcall(C_Item.RequestLoadItemDataByID, id)
				break -- one question per step
			end
		end
	end
	if lookup.changed then
		local changed = lookup.changed
		lookup.changed = nil
		lookup.version = lookup.version + 1
		Find.Arrived(changed)
	end
	return lookup.pos > lookup.count and lookup.waitCount == 0
end

-- ClassicAPI's ITEM_DATA_LOAD_RESULT(itemID, success).
local function LookupAnswer(itemID, success)
	if not lookup.waiting[itemID] then
		return
	end
	lookup.waiting[itemID] = nil
	lookup.waitCount = lookup.waitCount - 1
	if success then
		Record(itemID, ReadItemInfo(itemID))
	else
		Record(itemID, false) -- the server has no such item
	end
end

-- Slutmog: the revealing pieces Data/Slutmog.lua lists (read once) and any item
-- named like OctoWoW's invisible "Summer Collection of Unseen Fashion".
function M.IsSlutmogItem(itemID, lowerName)
	if not Find.slutmog then
		Find.slutmog = {}
		for id in string.gfind(DmorphOcto_SlutmogData or "", "(%d+)") do
			Find.slutmog[tonumber(id)] = true
		end
		DmorphOcto_SlutmogData = nil
	end
	return Find.slutmog[itemID] or (lowerName and strfind(lowerName, "unseen fashion", 1, true)) and true or false
end

-- Whether entry i passes a filter from the *_FILTERS lists ({ kinds = ..., tag
-- = ... }) and a quality from QUALITY_FILTERS. Both are optional.
local function Keep(catalog, i, filter, quality, kind)
	if kind and not (catalog.types and catalog.types[i] == kind) then
		return false
	end
	if filter then
		if filter.kinds and not filter.kinds[catalog.kind[i]] then
			return false
		end
		if filter.fits and not M.SetFits(catalog, i) then
			return false
		end
		if filter.tag then
			local tags = catalog.tags and catalog.tags[i]
			if not (tags and strfind(tags, filter.tag, 1, true)) then
				return false
			end
		end
	end
	-- Legendary also lists artifacts (quality 6: the Warglaives of Azzinoth).
	return not quality or catalog.quality[i] == quality or (quality == 5 and catalog.quality[i] == 6)
end

-- Positions of the catalogue entries matching the text, plus how many there
-- are: an exact ID first, then names starting with the text, then names
-- containing it. byID lists them by ID instead; kind keeps only one item kind.
-- Search text with non-English letters (a Chinese, Korean or Russian client) also matches the client's own item
-- names (GetItemInfo, cached items only): items by their name, sets by any piece's (MarcoH, 17 Dec: his Bloodfang
-- pieces show in Chinese, but the Sets search only knew the English names).
M.localNames = {}
-- Ported (Retail) sets have no names in the client, so their Chinese names come from Data/SetNamesZh.lua
-- (MarcoH, 17 Dec: Chinese search found the level 60 sets but none from the expansions).
function M.SetLocalNames()
	if not M.setLocalNames then
		local names = {}
		local all = DmorphOcto_SetNamesLocal or {}
		local mine = all[GetLocale and GetLocale() or ""]
		for code, text in pairs(all) do
			if not mine or text == mine then
				for english, name in string.gfind(text, "([^\t\r\n]+)\t([^\t\r\n]+)") do
					names[english] = names[english] or strlower(name)
				end
			end
		end
		M.setLocalNames = names
		DmorphOcto_SetNamesLocal = nil
	end
	return M.setLocalNames
end

function M.LocalNameAt(catalog, i, query)
	local ids
	if catalog.pieces then
		local english = string.gsub(catalog.lower[i], " %(.-%)$", "")
		local name = M.SetLocalNames()[english]
		local at = name and strfind(name, query, 1, true)
		if at then
			return at
		end
		ids = catalog.pieces[i]
	elseif catalog.itemIDs then
		ids = { catalog.ids[i] }
	else
		return nil
	end
	for k = 1, table.getn(ids) do
		local id = ids[k]
		local name = M.localNames[id]
		if not name and id < 900000 then
			name = GetItemInfo(id)
			if name then
				name = strlower(name)
				M.localNames[id] = name
			end
		end
		local at = name and strfind(name, query, 1, true)
		if at then
			return at
		end
	end
end

-- reuse: the last result, filled again instead of making a new list.
function M.FilterCatalog(catalog, text, filter, quality, byID, kind, reuse)
	local query = strlower(Trim(text))
	local result, n = reuse or {}, 0
	local number = ParseID(query)
	local later, m = nil, 0
	local localized = strfind(query, "[\128-\255]") and true
	local order
	if byID then
		-- By number: the order is sorted once a catalogue.
		order = catalog.idOrder
		if not order then
			local ids = catalog.ids
			order = {}
			for i = 1, catalog.count do
				order[i] = i
			end
			table.sort(order, function(a, b)
				return ids[a] < ids[b] or (ids[a] == ids[b] and a < b)
			end)
			catalog.idOrder = order
		end
	end
	for k = 1, catalog.count do
		local i = order and order[k] or k
		if Keep(catalog, i, filter, quality, kind) then
			local at = query == "" or strfind(catalog.lower[i], query, 1, true)
			if not at and localized then
				at = M.LocalNameAt(catalog, i, query)
			end
			if query == "" or catalog.ids[i] == number or at == 1 or (order and at) then
				n = n + 1
				result[n] = i
			elseif at then
				later = later or {}
				m = m + 1
				later[m] = i
			end
		end
	end
	for i = 1, m do
		result[n + i] = later[i]
	end
	n = n + m
	local over = n + 1
	while result[over] do
		result[over] = nil
		over = over + 1
	end
	return result, n
end

-- The catalogue's name for a display ID and what kind of entry it is, or nil.
function M.GetDisplayName(displayID)
	if creatures then
		local index = creatures.byID[displayID]
		if index then
			return creatures.names[index], creatures.kind[index]
		end
	elseif type(displayID) == "number" then
		local entry = Find.Display(displayID)
		if entry then
			return entry[1], entry[2]
		end
	end
	-- Upsi's Specials (Specials.lua): our own models, not in the model list.
	local special = M.SpecialName and M.SpecialName(displayID)
	if special then
		return special, 3
	end
end

-- How a preview frames a display so the whole model shows (Data/ModelFrames.lua
-- and, for ported models, Data/PortedFrames.lua (one pack's), both made by
-- tools/build_frames.ps1): the half height the model's portrait camera sees
-- at its target, the target (x, y, z), the middle of the model's vertices
-- (x, y, z), its height and widest side, in model units. nil when the
-- display has no data. Last: whether the model has a full-body ("character
-- info", type 1) camera.
local frameModels, frameDisplays
local function ParseFrames(data, models, displays)
	if type(data) ~= "table" or type(data.models) ~= "string" or type(data.displays) ~= "string" then
		return
	end
	local rows = {}
	for line in string.gfind(data.models, "[^\n]+") do
		local values, n = {}, 0
		for v in string.gfind(line, "%S+") do
			n = n + 1
			values[n] = tonumber(v)
		end
		if n == 10 then
			table.insert(rows, values)
		elseif n == 9 then
			values[10] = 0
			table.insert(rows, values)
		elseif n == 7 then
			-- 2.21.0's lines: no x / y middle (taken as the model's origin).
			table.insert(rows, { values[1], values[2], values[3], values[4], 0, 0, values[5], values[6], values[7], 0 })
		else
			table.insert(rows, false)
		end
	end
	local base = table.getn(models)
	for i = 1, table.getn(rows) do
		models[base + i] = rows[i]
	end
	for id, row in string.gfind(data.displays, "(%d+):(%d+)") do
		local values = rows[tonumber(row)]
		if values then
			displays[tonumber(id)] = base + tonumber(row)
		end
	end
end

function M.GetModelFrame(displayID)
	if not frameModels then
		frameModels, frameDisplays = {}, {}
		ParseFrames(DmorphOcto_ModelFrames, frameModels, frameDisplays)
		-- Ported frames come with DMorph (Data/PortedFrames.lua) for one pack:
		-- the display IDs only mean those models with that pack.
		local ported = DmorphOcto_PortedFrames
		if type(ported) == "table" and (not ported.pack or ported.pack == M.GetPortedPack()) then
			ParseFrames(ported, frameModels, frameDisplays)
		end
		-- The strings aren't needed once parsed.
		DmorphOcto_ModelFrames, DmorphOcto_PortedFrames = nil, nil
	end
	local f = frameDisplays[displayID or 0] and frameModels[frameDisplays[displayID]]
	if f then
		return f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10] == 1
	end
end

function M.DescribeDisplay(displayID)
	local name = M.GetDisplayName(displayID)
	if name then
		return name .. " (" .. displayID .. ")"
	end
	return "display " .. displayID
end

-- The item's name from the client's cache, or else from the catalogue: the
-- slot's own list first, then the others (a shirt can be morphed onto the chest).
function M.DescribeItem(itemID, slot)
	if itemID == 0 then
		return "nothing (your own gear hidden)"
	end
	-- The game answers a ported item with its template's record, name and all
	-- (the Sets tooltip listed "Layered Tunic"): its own name is in Ported.lua.
	local ported = PortedRow(itemID)
	if ported then
		return "[" .. ported.name .. "] (" .. itemID .. ")"
	end
	local ok, name = pcall(GetItemInfo, itemID)
	if not (ok and name) then
		name = SLOT_NAMES[slot or 0] and Find.Item(slot, itemID)
		for i = 1, table.getn(SLOT_ORDER) do
			if name then
				break
			end
			name = Find.Item(SLOT_ORDER[i], itemID)
		end
	end
	if name then
		return "[" .. name .. "] (" .. itemID .. ")"
	end
	return "item " .. itemID
end

function M.DescribeOutfit(outfit)
	local look = "your own model"
	if outfit.display then
		look = M.DescribeDisplay(outfit.display)
	elseif outfit.race then
		look = M.DescribeBody(outfit.race, outfit.gender)
	end
	local count = 0
	for _, id in pairs(outfit.items) do
		if id ~= 0 then -- 0: a slot a set hid
			count = count + 1
		end
	end
	local extra = ""
	if outfit.look then
		extra = extra .. ", own face"
	end
	if outfit.extra and outfit.extra[1] then
		extra = extra .. ", extra wear"
	end
	if outfit.glows and next(outfit.glows) then
		extra = extra .. ", glows"
	end
	if outfit.mount then
		extra = extra .. ", mount"
	end
	if count == 1 then
		return look .. ", 1 item" .. extra
	end
	return look .. ", " .. count .. " items" .. extra
end

-- State ---------------------------------------------------------------------

-- Five look values (skin colour, face, hair style, hair colour, facial hair),
-- copied, or nil if look isn't one.
local function ValidLook(look)
	if type(look) ~= "table" then
		return nil
	end
	for i = 1, 5 do
		local v = look[i]
		if type(v) ~= "number" or v < 0 or v > 255 or v ~= math.floor(v) then
			return nil
		end
	end
	return { look[1], look[2], look[3], look[4], look[5] }
end

-- Drops anything that isn't a usable ID, e.g. from a hand-edited file.
local function SanitizeOutfit(outfit)
	outfit.display = ParseID(outfit.display)
	if outfit.display == 0 then
		outfit.display = nil
	end
	outfit.mount = ParseID(outfit.mount)
	if outfit.mount == 0 then
		outfit.mount = nil
	end
	if not (type(outfit.race) == "number" and RACES[outfit.race]) then
		outfit.race = nil
	end
	if outfit.gender ~= 1 then
		outfit.gender = 0
	end
	if type(outfit.items) ~= "table" then
		outfit.items = {}
	end
	for slot, itemID in pairs(outfit.items) do
		itemID = ParseID(itemID)
		-- 0 = Invisible / hidden by a set (armour slots): kept, so it's still
		-- invisible after a relog (user, 30 Oct). Weapons have no 0.
		if not SLOT_NAMES[slot] or (itemID == 0 and (slot == 16 or slot == 17 or slot == 18)) then
			itemID = nil
		end
		outfit.items[slot] = itemID
	end
	-- Weapon glows (DmorphHelper): slot -> enchant ID, 0 for none.
	if type(outfit.glows) ~= "table" then
		outfit.glows = {}
	end
	for slot, enchantID in pairs(outfit.glows) do
		enchantID = ParseID(enchantID)
		if not GLOW_SLOT[slot] or (enchantID and enchantID > 1000000) then
			enchantID = nil
		end
		outfit.glows[slot] = enchantID
	end
	-- Extra wear (2.29.0): up to EXTRA_MAX spell IDs whose looks are worn.
	local extra = {}
	if type(outfit.extra) == "table" then
		for i = 1, table.getn(outfit.extra) do
			local id = ParseID(outfit.extra[i])
			if id and id > 0 and table.getn(extra) < M.EXTRA_MAX then
				table.insert(extra, id)
			end
		end
	end
	outfit.extra = extra
	outfit.ammo = ParseID(outfit.ammo) -- Arrows: the ammo item shown (0 = none)
	outfit.shot = ParseID(outfit.shot) -- Arrows: the missile visual of your shots (0 = own)
	if outfit.shot == 0 then
		outfit.shot = nil
	end
	if outfit.ammo == 0 then
		outfit.ammo = nil
	end
	-- The icon of its action bar button (a macro icon's path).
	if type(outfit.icon) ~= "string" or not strfind(strlower(outfit.icon), "^interface\\icons\\") then
		outfit.icon = nil
	end
	-- An outfit's own look: { race, gender, the five values }.
	local look = outfit.look
	if type(look) == "table" and RACES[look.race] and (look.gender == 0 or look.gender == 1) and ValidLook(look) then
		outfit.look = ValidLook(look)
		outfit.look.race, outfit.look.gender = look.race, look.gender
	else
		outfit.look = nil
	end
	return outfit
end

-- The current look as an outfit: db, plus the look picked for your body.
local function CopyOutfit(outfit)
	local copy = { display = outfit.display, race = outfit.race, gender = outfit.gender, mount = outfit.mount,
		shot = outfit.shot, items = {}, glows = {}, extra = {} }
	for slot, itemID in pairs(outfit.items) do
		copy.items[slot] = itemID
	end
	for i = 1, table.getn(outfit.extra or {}) do
		copy.extra[i] = outfit.extra[i]
	end
	for slot, enchantID in pairs(outfit.glows) do
		copy.glows[slot] = enchantID
	end
	local race, gender = M.GetBodyRace()
	local look = race and ValidLook(outfit.looks[race .. ":" .. gender])
	if look then
		look.race, look.gender = race, gender
		copy.look = look
	end
	return copy
end

function InitDB()
	if db then
		return
	end
	if type(DmorphOctoDB) ~= "table" then
		DmorphOctoDB = {}
	end
	db = SanitizeOutfit(DmorphOctoDB)
	-- Mount skins per mount (own display -> skin) and the mounts ridden.
	if type(db.mountSkins) ~= "table" then
		db.mountSkins = {}
	end
	for real, skin in pairs(db.mountSkins) do
		if type(real) ~= "number" or not ParseID(skin) or ParseID(skin) == 0 then
			db.mountSkins[real] = nil
		end
	end
	local ridden = {}
	if type(db.ridden) == "table" then
		for i = 1, table.getn(db.ridden) do
			local id = ParseID(db.ridden[i])
			if id and id > 0 then
				table.insert(ridden, id)
			end
		end
	end
	db.ridden = ridden
	-- DmorphHelper: the look picked per body ("race:gender" -> five values),
	-- and per weapon slot and for the look, the real values last seen and
	-- what was last written.
	local picked = {}
	if type(db.looks) == "table" then
		for key, look in pairs(db.looks) do
			local _, _, race = strfind(type(key) == "string" and key or "", "^(%d+):[01]$")
			if race and RACES[tonumber(race)] then
				picked[key] = ValidLook(look)
			end
		end
	end
	db.looks = picked
	db.lookReal, db.lookWritten = ValidLook(db.lookReal), ValidLook(db.lookWritten)
	-- Your size (DmorphHelper v2): the picked one, the real one last seen and
	-- what was last written, each 0.1-10.
	-- The languages your character speaks (CaptureNative): names, or nil.
	if type(db.languages) == "table" then
		local names = {}
		for i = 1, table.getn(db.languages) do
			if type(db.languages[i]) == "string" then
				table.insert(names, db.languages[i])
			end
		end
		db.languages = table.getn(names) > 0 and names or nil
	else
		db.languages = nil
	end
	if type(db.defaultLanguage) ~= "string" then
		db.defaultLanguage = nil
	end
	-- Your own race and gender, last read cleanly (CaptureNative).
	if not (type(db.ownRace) == "number" and RACES[db.ownRace]) then
		db.ownRace = nil
	end
	if db.ownGender ~= 0 and db.ownGender ~= 1 then
		db.ownGender = nil
	end
	local time = tonumber(db.time)
	db.time = time and time >= 0 and time < 1440 and math.floor(time) or nil
	local weatherKind = type(db.weather) == "table" and tonumber(db.weather[1])
	local weatherStrength = type(db.weather) == "table" and tonumber(db.weather[2])
	if weatherKind and weatherStrength and weatherKind >= 0 and weatherKind <= 3 and weatherStrength >= 0
		and weatherStrength <= 1 then
		db.weather = { weatherKind, weatherStrength }
	else
		db.weather = nil
	end
	for _, key in ipairs({ "scale", "scaleReal", "scaleWritten" }) do
		local v = tonumber(db[key])
		if not (v and v >= 0.1 and v <= 10) then
			v = nil
		end
		db[key] = v
	end
	-- Hold as (main and off hand): "one", "two" or nothing.
	local weaponStyle = {}
	if type(db.weaponStyle) == "table" then
		for _, slot in ipairs({ 16, 17 }) do
			local s = db.weaponStyle[slot]
			if s == "one" or s == "two" then
				weaponStyle[slot] = s
			end
		end
	end
	db.weaponStyle = weaponStyle
	-- Sheathed on: "back", "side" or nothing (as the weapon is).
	local weaponSheath = {}
	if type(db.weaponSheath) == "table" then
		for _, slot in ipairs({ 16, 17 }) do
			local s = db.weaponSheath[slot]
			if s == "back" or s == "side" then
				weaponSheath[slot] = s
			end
		end
	end
	db.weaponSheath = weaponSheath
	-- Pieces put aside by hiding a slot or showing your own gear in it (M.HideSlot, M.OwnSlot).
	local aside = {}
	if type(db.aside) == "table" then
		for slot, id in pairs(db.aside) do
			id = ParseID(id)
			if SLOT_NAMES[slot] and id and id > 0 then
				aside[slot] = id
			end
		end
	end
	db.aside = aside
	-- Slots you locked: sets leave them alone (M.LockSlot).
	local locks = {}
	if type(db.locks) == "table" then
		for slot, on in pairs(db.locks) do
			if SLOT_NAMES[slot] and on then
				locks[slot] = true
			end
		end
	end
	db.locks = locks
	-- Weapons follow your gear (M.FollowWeapons): each remembered look is { i = item, g = glow }.
	local memory = { items = {}, kinds = {} }
	local function CleanLook(look)
		if type(look) == "table" and (look.i == nil or type(look.i) == "number") and (look.g == nil or type(look.g) == "number") then
			return { i = look.i, g = look.g }
		end
	end
	if type(db.weaponMemory) == "table" then
		if type(db.weaponMemory.items) == "table" then
			for key, look in pairs(db.weaponMemory.items) do
				if type(key) == "string" and strfind(key, "^1[678]:%d+$") then
					memory.items[key] = CleanLook(look)
				end
			end
		end
		if type(db.weaponMemory.kinds) == "table" then
			for _, kind in ipairs({ "two", "shield", "dual", "one" }) do
				local slots = db.weaponMemory.kinds[kind]
				if type(slots) == "table" then
					memory.kinds[kind] = { [16] = CleanLook(slots[16]), [17] = CleanLook(slots[17]) }
				end
			end
		end
		if type(db.weaponMemory.last) == "string" then
			memory.last = db.weaponMemory.last
		end
	end
	db.weaponMemory = memory
	db.weaponFollowOff = db.weaponFollowOff and true or nil
	for _, key in ipairs({ "glowReal", "glowWritten" }) do
		local kept = {}
		if type(db[key]) == "table" then
			for slot, pair in pairs(db[key]) do
				if GLOW_SLOT[slot] and type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number" then
					kept[slot] = { pair[1], pair[2] }
				end
			end
		end
		db[key] = kept
	end
	if type(DmorphOctoAccount) ~= "table" then
		DmorphOctoAccount = {}
	end
	account = DmorphOctoAccount
	if type(account.outfits) ~= "table" then
		account.outfits = {}
	end
	-- Items looked up in game: id -> "slots<TAB>quality<TAB>name", or false.
	if type(account.itemInfo) ~= "table" then
		account.itemInfo = {}
	end
	for id, info in pairs(account.itemInfo) do
		if type(id) ~= "number" or (info ~= false and type(info) ~= "string") then
			account.itemInfo[id] = nil
		end
	end
	for name, outfit in pairs(account.outfits) do
		if type(name) == "string" and type(outfit) == "table" then
			SanitizeOutfit(outfit)
		else
			account.outfits[name] = nil
		end
	end
	-- Favourites: { id = displayID, mount = true or nil }, oldest first, each once.
	local favourites, seen = {}, {}
	if type(account.favourites) == "table" then
		for i = 1, table.getn(account.favourites) do
			local fav = account.favourites[i]
			local id = type(fav) == "table" and ParseID(fav.id)
			if id and id > 0 then
				local mount = fav.mount and true or nil
				local key = (mount and "mount" or "model") .. id
				if not seen[key] then
					seen[key] = true
					table.insert(favourites, { id = id, mount = mount })
				end
			end
		end
	end
	account.favourites = favourites
	-- Favourite sets (by name: their numbers change with the packs), items (ID -> slot) and extras (spell).
	local gear = { set = {}, item = {}, extra = {} }
	if type(account.favGear) == "table" then
		for kind, keep in pairs(gear) do
			for key, value in pairs(type(account.favGear[kind]) == "table" and account.favGear[kind] or {}) do
				if kind == "set" and type(key) == "string" then
					keep[key] = true
				elseif kind == "extra" and type(key) == "number" then
					keep[key] = true
				elseif kind == "item" and type(key) == "number" and SLOT_NAMES[value] then
					keep[key] = value
				end
			end
		end
	end
	account.favGear = gear
	-- Sharing with other DMorph users (Share.lua): on unless switched off.
	account.shareOff = account.shareOff == true or nil
	account.setsKeepOwnGear = account.setsKeepOwnGear == true or nil
	account.othersOff = account.othersOff == true or nil
end

function M.GetState()
	InitDB()
	return db
end

function M.GetAccount()
	InitDB()
	return account
end

function M.GetNative()
	return nativeRace, nativeGender
end

-- Called after every change, so the window can redraw.
function M.RegisterListener(fn)
	table.insert(listeners, fn)
end

local function Notify()
	for i = 1, table.getn(listeners) do
		listeners[i]()
	end
end

local function CaptureNative()
	nativeRace, nativeGender = nil, nil
	local ok, _, native = pcall(UnitDisplayInfo, "player")
	if ok and native then
		for race = 1, table.getn(RACES) do
			if RACES[race].male == native then
				nativeRace, nativeGender = race, 0
			elseif RACES[race].female == native then
				nativeRace, nativeGender = race, 1
			end
		end
	end
	-- A ported race is never your own: its native display was left behind (a /reload during one). The kept one.
	if nativeRace and RACES[nativeRace].ported then
		nativeRace, nativeGender = db.ownRace, db.ownGender
		if nativeRace then
			return
		end
	end
	if not nativeRace then
		local _, token = UnitRace("player")
		nativeRace = RACE_TOKENS[strupper(token or "")]
		local sex = UnitSex("player")
		if sex == 3 then
			nativeGender = 1
		elseif sex == 2 then
			nativeGender = 0
		end
	end
	-- Logging in during a race morph, VanillaHelpers can still show the
	-- morph's race and model here (its overrides outlive a logout), and the
	-- morph was taken for your own race: NPCs of your faction hostile, no
	-- flight paths, until a /reload (user, 13 Oct). So your race is kept per
	-- character (db.ownRace) whenever it's read cleanly, and a read that is
	-- the saved morph's race, or of the other faction (a race morph doesn't
	-- change your faction), uses the kept one.
	local morphRace = db.race
	if not morphRace and db.display then
		for race = 1, table.getn(RACES) do
			if RACES[race].male == db.display or RACES[race].female == db.display then
				morphRace = race
			end
		end
	end
	local faction = UnitFactionGroup("player")
	local suspect = nativeRace and morphRace and nativeRace == morphRace
	-- Only with a morph on: without one the read is clean, whatever faction
	-- a server gives a race.
	local wrongFaction = (db.race or db.display) and nativeRace and RACES[nativeRace] and RACES[nativeRace].faction
		and faction and RACES[nativeRace].faction ~= faction
	if suspect or wrongFaction then
		if db.ownRace and RACES[db.ownRace] and (not faction or RACES[db.ownRace].faction == faction) then
			nativeRace, nativeGender = db.ownRace, db.ownGender
		elseif wrongFaction then
			-- Nothing kept yet: at least a race of your faction.
			nativeRace = faction == "Horde" and 2 or 1
		end
		return -- the languages read now would be the morph's
	end
	if nativeRace then
		db.ownRace, db.ownGender = nativeRace, nativeGender
	end
	-- The game lists the languages of the race it thinks you are, and a race
	-- morph changes that (a Gnome morph lists Common and Gnomish), so the
	-- ones your character speaks are read now, with your own race showing,
	-- and kept for chat (see SpeakableLanguage).
	local languages = {}
	for i = 1, 20 do
		local got, name = pcall(GetLanguageByIndex, i)
		if not (got and type(name) == "string") then
			break
		end
		table.insert(languages, name)
	end
	if table.getn(languages) > 0 then
		local got, default = pcall(M.gameDefaultLanguage or GetDefaultLanguage)
		db.languages = languages
		db.defaultLanguage = got and default or nil
	end
end

-- Runs once per UI session, before the first morph is applied.
local function EnsureSession()
	if sessionReady then
		return
	end
	-- VanillaHelpers' overrides can outlive a /reload, and a race morph also
	-- replaces the native model ID, so drop ours before reading the real one.
	if db.display or db.race then
		Morph(SetUnitDisplayID, "player", nil)
	end
	-- The mount skin is put back on by the mount watcher once you ride.
	if type(SetUnitMountDisplayID) == "function" and (db.mount or next(db.mountSkins)) then
		Morph(SetUnitMountDisplayID, "player", nil)
	end
	CaptureNative()
	RegisterPortedItems()
	RegisterRiderPoses()
	sessionReady = true
end

-- Every action that morphs starts here.
local function Begin()
	InitDB()
	if not HasMorphAPI() then
		return false
	end
	EnsureSession()
	return true
end

-- .morph and the race/gender morph share UNIT_FIELD_DISPLAYID: last one wins.
local function BodyDisplayID()
	if db.display then
		return db.display
	end
	if db.race then
		return RaceModel(db.race, db.gender)
	end
end

-- After a body change the game is still building the model, and a look or
-- glow written into it then could mix with the old one; so DmorphHelper's
-- watcher holds off this long, then runs (see Glows and your own look).
local helperHold, helperWait = 0, 0

-- A race morph makes VanillaHelpers tell the game you are that race (the
-- model's skin needs it), and two windows go by that race: the flight map (a
-- Horde character morphed into a Human sees no Horde flight paths) and the
-- spellbook (spells change places). While one of them is open your own race
-- is back, and the morph returns when it closes. raceHeld: why ("taxi",
-- "spellbook").
local raceHeld = {}

local function DisplayRace(display)
	for race = 1, table.getn(RACES) do
		if RACES[race].male == display or RACES[race].female == display then
			return race
		end
	end
end

-- (4.1.0) A race model's race and gender (0/1), and whether it is a ported race this PC has; nil for any other
-- model. Share.lua puts other DMorph users' ported races on with it.
function M.DisplayRaceOf(display)
	local race = display and DisplayRace(display)
	if race then
		return race, display == RACES[race].female and 1 or 0, RACES[race].ported
	end
end

-- A race morph's race stays in the game's race byte (the game textures your
-- model from it, so it has to). DmorphHelper (v6+) puts your own race in only
-- while the game reads an incoming chat message (so it understands your
-- languages) or works out your base reputations (built once from your race:
-- with another faction's race, NPCs of your own faction turn hostile), and
-- the addon does below while the flight map, spellbook or reputation list is
-- open: the byte alone, no rebuild, so your model doesn't change. The helper
-- is told your own race all the time, not only during a race morph, so a
-- loading screen during one can't build your reputations with the wrong
-- race. raceKept: the race it was told (0: none yet).
local raceKept = 0
local raceSwapped = {} -- reasons the byte holds your own race (HoldRace)

local function MorphRace()
	local morph = DisplayRace(BodyDisplayID() or 0)
	if sessionReady and morph and nativeRace and morph ~= nativeRace then
		return morph
	end
end

-- A ported race's display: VanillaHelpers leaves the race and gender bytes alone (it only knows the ten
-- races), so the helper writes them and the model is rebuilt from them. Returns whether it did.
-- Any other display: your own native display comes back if a ported race took it (VanillaHelpers sets
-- its ten races' itself).
local PortedRaceBytes
do
local realNative -- your native display while a ported race is on
-- 25 Dec 2026 (user, Lightforged -> Goblin: "no armour set is full for them ?"): the native display went back AFTER
-- VanillaHelpers had made the new race's display the native one, so every one of the ten races picked after a ported
-- race stood there without gear. It goes back BEFORE the new body now (M.ReturnNative, no morphRace), so VanillaHelpers
-- also keeps the right one to return; after it (morphRace set), the shown race's display must be the native one.
function M.ReturnNative(morphRace)
	if type(DmorphHelper_SetNativeDisplay) ~= "function" then
		return
	end
	local ok, native = pcall(DmorphHelper_GetNativeDisplay, "player")
	native = ok and type(native) == "number" and native > 0 and native or nil
	local held = native and DisplayRace(native)
	local own = nativeRace and RACES[nativeRace] and RACES[nativeRace][nativeGender == 1 and "female" or "male"]
	-- (a /reload during a ported race forgets realNative: your race's own display then)
	local kept = realNative and DisplayRace(realNative)
	local back = (realNative and not (kept and RACES[kept].ported) and realNative) or (held and RACES[held].ported and own) or nil
	if not morphRace then
		if back and pcall(DmorphHelper_SetNativeDisplay, "player", back) then
			realNative = nil
		end
		return
	end
	local display = BodyDisplayID()
	if display and native and native ~= display and pcall(DmorphHelper_SetNativeDisplay, "player", display) then
		realNative = back or native
		if type(DmorphHelper_Rebuild) == "function" then
			pcall(DmorphHelper_Rebuild, "player", "native display repaired")
		end
		return true
	end
end
function PortedRaceBytes()
	local display = BodyDisplayID() or 0
	local race = DisplayRace(display)
	if not (race and RACES[race].ported and type(DmorphHelper_SetNativeDisplay) == "function") then
		M.ReturnNative(race)
		-- Leaving a ported race: VanillaHelpers never wrote its race and gender bytes, so they stayed (user,
		-- 15 Dec 2026: own face blocky and hair striped after stepping through ported races, /reload didn't
		-- help: the game painted the Undead model from the last ported race's CharSections). Checked on every
		-- body change, so a /reload during a ported race is mended too.
		local okRace, byte = pcall(DmorphHelper_GetRace, "player")
		if okRace and type(byte) == "number" and RACES[byte] and RACES[byte].ported and nativeRace then
			local back, gender = race, display == (race and RACES[race].female) and 1 or 0
			if not back then
				back, gender = nativeRace, nativeGender or 0
			end
			pcall(DmorphHelper_SetRace, "player", back)
			if type(DmorphHelper_SetGender) == "function" then
				pcall(DmorphHelper_SetGender, "player", gender)
			end
			if type(DmorphHelper_Rebuild) == "function" then
				pcall(DmorphHelper_Rebuild, "player", "left ported race")
			end
		end
		return false
	end
	local gender = display == RACES[race].female and 1 or 0
	-- The game dresses a character model only when it is the native display (VanillaHelpers does this for
	-- its ten races): without it a Draenei showed no gear (14 Dec 2026). The real one comes back later.
	if not realNative then
		local ok, native = pcall(DmorphHelper_GetNativeDisplay, "player")
		realNative = ok and type(native) == "number" and native > 0 and native or nil
	end
	pcall(DmorphHelper_SetNativeDisplay, "player", display)
	if pcall(DmorphHelper_SetRace, "player", race) and pcall(DmorphHelper_SetGender, "player", gender)
		and type(DmorphHelper_Rebuild) == "function" then
		pcall(DmorphHelper_Rebuild, "player", "ported race")
	end
	return true
end
end

local function KeepRace()
	if type(DmorphHelper_SetOwnRace) ~= "function" then
		return
	end
	local want = sessionReady and nativeRace or 0
	if want ~= raceKept and pcall(DmorphHelper_SetOwnRace, want) then
		raceKept = want
	end
end

-- 2.27.0 (user, 30 Oct, screenshot: another race's face on the model after
-- "changing through races quickly"): a new body while the game still paints
-- the last one's skin mixes their textures. After a body change that came
-- within BODY_SETTLE seconds of the one before, the model is rebuilt once
-- when no change has come for BODY_REPAINT seconds, so it is painted from
-- one race.
local BODY_SETTLE, BODY_REPAINT = 1, 0.8
local bodyFrame = CreateFrame("Frame")
local function ApplyBody()
	helperHold, helperWait = 0.5, 0.5
	if next(raceHeld) then
		return true -- it goes on when the flight map or spellbook closes
	end
	if bodyFrame.since and bodyFrame.since < BODY_SETTLE then
		bodyFrame.rushed = true
	end
	bodyFrame.since = 0
	local toRace = DisplayRace(BodyDisplayID() or 0)
	if not (toRace and RACES[toRace].ported) then
		M.ReturnNative()
	end
	local ok, err = Morph(SetUnitDisplayID, "player", BodyDisplayID())
	PortedRaceBytes()
	KeepRace()
	if next(raceSwapped) and MorphRace() then
		pcall(DmorphHelper_SetRace, "player", nativeRace) -- still open
	end
	return ok, err
end
bodyFrame:SetScript("OnUpdate", function()
	if not this.since then
		return
	end
	this.since = this.since + arg1
	if this.rushed and this.since >= BODY_REPAINT then
		this.rushed = nil
		if type(DmorphHelper_Rebuild) == "function" then
			pcall(DmorphHelper_Rebuild, "player", "quick race changes: one repaint")
		end
	end
	if this.since >= BODY_SETTLE then
		this.since = nil
	end
end)

-- The race byte has to match the model you show: the game paints your skin,
-- hair and gear by that race, and with another race's there you stand there
-- half naked in the wrong skin (user, 18 Oct: after changing race and set;
-- neither a /reload nor Reset everything helped, only restarting the game).
-- VanillaHelpers keeps the byte it found when a race morph went on and puts
-- it back when the morph comes off; if the byte held another race just then,
-- that race stays for good. So once a second the byte is checked against the
-- model the game shows (a racial model's race, else your own) and repaired.
-- Not while a window holds your own race (HoldRace). raceRepairs: how many.
local raceRepairs = 0
-- 3.3.1 (a friend's video, 15 Dec 2026: the character popped out and in once a second): a repair that
-- rebuilds the model must never loop. The same repair needed again within 5 s, time after time, is a
-- fight with something that writes the byte back (VanillaHelpers dresses an NPC look with its own gender):
-- that repair stops for the session (5 times running, about 5 pops).
function M.RepairAllowed(kind)
	M.repairLoop = M.repairLoop or {}
	local r = M.repairLoop[kind]
	if not r then
		r = { at = -100, n = 0 }
		M.repairLoop[kind] = r
	end
	if r.off then
		return false
	end
	local now = GetTime()
	r.n = now - r.at < 5 and r.n + 1 or 1
	r.at = now
	if r.n >= 5 then
		r.off = true
		return false
	end
	return true
end
local function RepairRace()
	if not (sessionReady and nativeRace) or next(raceSwapped) or next(raceHeld)
		or type(DmorphHelper_GetRace) ~= "function" or type(DmorphHelper_SetRace) ~= "function" then
		return
	end
	local ok, display = pcall(UnitDisplayInfo, "player")
	local got, race = pcall(DmorphHelper_GetRace, "player")
	if not (ok and type(display) == "number" and got and type(race) == "number") then
		return
	end
	local want = DisplayRace(display) or nativeRace
	-- A ported race's bytes left behind: race, gender and native display all go (user, 15 Dec 2026: own face
	-- blocky, hair striped after the ported races; this repair only fixed the race and kept their gender).
	if race ~= want and RACES[race] and RACES[race].ported and not (RACES[want] and RACES[want].ported) then
		PortedRaceBytes()
		raceRepairs = raceRepairs + 1
		return
	end
	if race == want and RACES[want] and not RACES[want].ported and type(DmorphHelper_SetGender) == "function"
		and DisplayRace(display) then
		if display == BodyDisplayID() and type(DmorphHelper_GetNativeDisplay) == "function" then
			local okNative, native = pcall(DmorphHelper_GetNativeDisplay, "player")
			if okNative and native ~= display and M.RepairAllowed("native" .. display) and M.ReturnNative(want) then
				raceRepairs = raceRepairs + 1
			end
		end
		-- Only a plain race model: an NPC look (no race of its own) is dressed with ITS gender by VanillaHelpers.
		local gender = display == RACES[want].female and 1 or display == RACES[want].male and 0
		local sex = UnitSex("player")
		local have = sex == 3 and 1 or sex == 2 and 0 or nil
		if gender and have and have ~= gender and M.RepairAllowed("gender" .. have .. ">" .. gender) and pcall(DmorphHelper_SetGender, "player", gender) then
			raceRepairs = raceRepairs + 1
			if type(DmorphHelper_Rebuild) == "function" then
				pcall(DmorphHelper_Rebuild, "player", "gender byte repaired")
			end
		end
		return
	end
	if race ~= want and want and RACES[want] and RACES[want].ported then
		if PortedRaceBytes() then
			raceRepairs = raceRepairs + 1
		end
	elseif race ~= want and M.RepairAllowed("race" .. race .. ">" .. want) and pcall(DmorphHelper_SetRace, "player", want) then
		raceRepairs = raceRepairs + 1
		if type(DmorphHelper_Rebuild) == "function" then
			pcall(DmorphHelper_Rebuild, "player", "race byte repaired")
		end
	end
end
M.RepairRace = RepairRace
function M.GetRaceRepairs()
	return raceRepairs
end

-- Holds (on) or releases your own race for a reason. Returns whether the
-- race was changed back just now, so the window can redraw.
function M.HoldRace(reason, on)
	-- With DmorphHelper: only the race byte, for as long as the window is open.
	if type(DmorphHelper_SetRace) == "function" then
		if on then
			local morph = MorphRace()
			if not morph or not pcall(DmorphHelper_SetRace, "player", nativeRace) then
				return false
			end
			local first = not next(raceSwapped)
			raceSwapped[reason] = true
			return first
		end
		if raceSwapped[reason] then
			raceSwapped[reason] = nil
			local morph = MorphRace()
			if not next(raceSwapped) and morph then
				pcall(DmorphHelper_SetRace, "player", morph)
			end
		end
		return false
	end
	-- Without it: your own model while the window is open.
	if on then
		local held = next(raceHeld) ~= nil
		if held then
			raceHeld[reason] = true
			return false
		end
		local race = DisplayRace(BodyDisplayID() or 0)
		if not (sessionReady and race and race ~= nativeRace and HasMorphAPI()) then
			return false
		end
		raceHeld[reason] = true
		helperHold = 1000000 -- no picked look on your own race meanwhile
		if M.HasHelper() and db.lookWritten and db.lookReal then
			local l = db.lookReal
			if pcall(DmorphHelper_SetLook, "player", l[1], l[2], l[3], l[4], l[5]) then
				db.lookWritten = nil
			end
		end
		Morph(SetUnitDisplayID, "player", nil)
		return true
	end
	if raceHeld[reason] then
		raceHeld[reason] = nil
		if not next(raceHeld) then
			ApplyBody()
		end
	end
	return false
end

-- A template the game knows for a ported item: its own, else any item of the
-- same kind the game has cached. Wearing a ported item whose template the
-- server never sent turned the player white until a relog (guns, thrown).
local knownTemplate = {}
-- Where an armour slot's template may be worn (GetItemInfo's equip location).
-- The template's record says where the game draws the piece: a ported
-- shoulder copying a helmet was drawn on the head (user, 13 Oct: purple
-- pieces hanging off the shoulder with some sets).
local SLOT_EQUIP = {
	[1] = { INVTYPE_HEAD = true }, [3] = { INVTYPE_SHOULDER = true }, [4] = { INVTYPE_BODY = true },
	[5] = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, [6] = { INVTYPE_WAIST = true }, [7] = { INVTYPE_LEGS = true },
	[8] = { INVTYPE_FEET = true }, [9] = { INVTYPE_WRIST = true }, [10] = { INVTYPE_HAND = true },
	[15] = { INVTYPE_CLOAK = true }, [19] = { INVTYPE_TABARD = true },
}

-- Whether the game knows item id and it can stand in for ported item p:
-- armour must be worn in p's slot, weapons only need to be known.
local function TemplateFits(p, id)
	local ok, name, _, _, _, _, _, _, equip = pcall(GetItemInfo, id)
	if not (ok and name) then
		return false
	end
	return not p.slot or (SLOT_EQUIP[p.slot] and SLOT_EQUIP[p.slot][equip or ""]) or false
end

-- The item whose record ported item p copies: its own template if the game
-- knows it, else a known item worn in the same slot (armour) or of the same
-- kind (weapons), else nil (and the template is asked for).
local function PortedTemplate(p)
	if TemplateFits(p, p.template) then
		return p.template
	end
	local key = p.kind
	if p.slot then
		key = "slot" .. p.slot
	end
	local cached = knownTemplate[key]
	if cached and TemplateFits(p, cached) then
		return cached
	end
	-- What you wear in that slot is always known (16 Dec 2026: a priest wielding Stacey's Rum over a wand,
	-- the thrown template 2947 never seen: "The game hasn't loaded an item to copy").
	local ownSlot = p.slot or (PORTED_SLOTS[p.kind] and PORTED_SLOTS[p.kind][1])
	if ownSlot then
		local link = GetInventoryItemLink("player", ownSlot)
		local _, _, own = strfind(link or "", "item:(%d+)")
		own = tonumber(own)
		if own and not PortedRow(own) and TemplateFits(p, own) then
			return own
		end
	end
	if p.slot then
		-- Any of the slot's own items the game has seen (read from the text: the slot's list isn't built for it).
		InitDB()
		local hidden = HiddenItems()
		local texts = { DmorphOcto_ItemData and DmorphOcto_ItemData[p.slot] or "", DmorphOcto_ItemExtra and DmorphOcto_ItemExtra[p.slot] or "" }
		for i = 1, 2 do
			for id in string.gfind(texts[i], "(%d+)\t%d\t[^\r\n]+") do
				id = tonumber(id)
				if not hidden[id] and TemplateFits(p, id) then
					knownTemplate[key] = id
					return id
				end
			end
		end
		for id, info in pairs(account.itemInfo) do
			if info and not hidden[id] and TemplateFits(p, id) then
				knownTemplate[key] = id
				return id
			end
		end
	else
		if not itemTypes then
			ReadItemTypes()
		end
		for id, kind in pairs(itemTypes) do
			if kind == p.kind and TemplateFits(p, id) then
				knownTemplate[key] = id
				return id
			end
		end
	end
	if type(C_Item) == "table" then
		pcall(C_Item.RequestLoadItemDataByID, p.template)
	end
	return nil
end

-- Hold as (2.24.0, Khijazi: "a toggle for the one-handed or two-handed
-- animation"; "sheathe on your side or your back"): the game takes the stance
-- and where a weapon is sheathed from its item record, so a weapon "held as"
-- the other kind is worn as a virtual item (DmorphHelper) that copies a known
-- item of the matching kind with this weapon's look. One-hand: side, two-hand:
-- back. Per slot, db.weaponStyle[16/17] = "one" / "two" (nil: as it is).
local styleData = { worn = {}, ids = {}, count = 0 } -- worn: slot -> the item it wears (the copy when styled)
styleData.kind = {
	one = { [208] = 207, [201] = 200, [205] = 204, [206] = 207, [210] = 204, [217] = 207 },
	two = { [207] = 208, [200] = 201, [204] = 205, [215] = 208, [213] = 201, [214] = 205 },
}
styleData.first = 880001 -- virtual item numbers, below the ported ones (900001+)
local function WeaponDisplay(itemID)
	local ported = PortedRow(itemID)
	if ported then
		return ported.display
	end
	if not styleData.displays then
		styleData.displays = {}
		for id, display in string.gfind(DmorphOcto_WeaponDisplays or "", "(%d+):(%d+)") do
			styleData.displays[tonumber(id)] = tonumber(display)
		end
		DmorphOcto_WeaponDisplays = nil
	end
	return styleData.displays[itemID]
end

-- The item a weapon slot actually wears: the morph, or its "held as" copy.
-- nil and a reason when the style can't be done for it.
M.TWO_HANDED = { [201] = true, [205] = true, [208] = true, [206] = true, [210] = true, [217] = true }
-- Where a template can be worn: a copy only shows in a hand its record fits.
styleData.equip = {
	[16] = { one = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }, two = { INVTYPE_2HWEAPON = true } },
	[17] = { one = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }, two = { INVTYPE_2HWEAPON = true } },
}
-- A known item of that kind the game lets you wear in that hand that way.
local function StyleTemplate(kind, slot, style)
	local fits = styleData.equip[slot][style]
	local key = kind .. ":" .. slot .. ":" .. style
	local function Fits(id)
		local ok, name, _, _, _, _, _, _, equip = pcall(GetItemInfo, id)
		return ok and name and fits[equip or ""]
	end
	local cached = styleData[key]
	if cached and Fits(cached) then
		return cached
	end
	if not itemTypes then
		ReadItemTypes()
	end
	local ask = {}
	for id, k in pairs(itemTypes) do
		if k == kind then
			if Fits(id) then
				styleData[key] = id
				return id
			end
			if table.getn(ask) < 6 then
				table.insert(ask, id)
			end
		end
	end
	-- None loaded yet (just after logging in): a few of that kind are asked for,
	-- and the slot is tried again once a second (styleData.pending).
	if not styleData["asked" .. key] and type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
		styleData["asked" .. key] = true
		for i = 1, table.getn(ask) do
			pcall(C_Item.RequestLoadItemDataByID, ask[i])
		end
	end
end

-- Sheathed on (2.28.0, user: "CHOOSE WHERE YOU PUT YOUR WEAPONS AND SHARE WHERE
-- THEY ARE! ON YOUR BACK OR BY YOUR SIDE"): the record's sheath type (Item.dbc
-- 1 two-hand on the back, 3 one-hand at the side), which DmorphHelper v17 sets
-- on a virtual item's copy (DmorphHelper_SetVirtualItem's 4th value).
styleData.sheaths = { back = 1, side = 3 }
local function CanSheathe()
	local version = M.GetHelperVersion()
	return HasVirtualItems() and (version or 0) >= 17
end
M.CanSheathe = CanSheathe

-- The item a weapon slot wears for a weapon held (style) and sheathed (sheath)
-- some way: the weapon, a virtual copy, or nil while the copy waits for the
-- game (wait = true). A second value says why the way can't be done.
local function StyledCopy(slot, itemID, style, sheath)
	if not (itemID and itemID > 0) then
		return itemID
	end
	-- A two-hander in the off hand can only be held one-handed.
	if slot == 17 and M.TWO_HANDED[M.GetItemType(itemID) or 0] then
		style = "one"
	end
	if not CanSheathe() then
		sheath = nil
	end
	local target = style and styleData.kind[style][M.GetItemType(itemID) or 0]
	if not (target or sheath) then
		return itemID -- already that kind, or one with no other (bows, shields...)
	end
	local template, display
	if target then
		display = WeaponDisplay(itemID)
		if not (display and HasVirtualItems()) then
			return itemID, "isn't in DMorph's weapon list"
		end
		template = StyleTemplate(target, slot, style)
		if not template then
			-- Your own weapon meanwhile: a two-hander as it is in the off hand broke the model.
			return nil, "waits for the game to load a weapon to copy (a second or two)", true
		end
	else
		-- Only sheathed elsewhere: a copy of the weapon itself (a ported one's
		-- template, with its look).
		local p = PortedRow(itemID)
		if p then
			template, display = PortedTemplate(p), p.display
		else
			local ok, name = pcall(GetItemInfo, itemID)
			template, display = ok and name and itemID, 0
		end
		if not template then
			if type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
				pcall(C_Item.RequestLoadItemDataByID, p and p.template or itemID)
			end
			return nil, "waits for the game to load this weapon (a second or two)", true
		end
	end
	local key = itemID .. ":" .. (target and style or "-") .. ":" .. (sheath or "-")
	local vid = styleData.ids[key]
	if not vid then
		vid = styleData.first + styleData.count
		styleData.count = styleData.count + 1
		styleData.ids[key] = vid
	end
	local own = PortedRow(itemID)
	own = own and own.sheath
	if sheath or own then
		pcall(DmorphHelper_SetVirtualItem, vid, template, display, sheath and styleData.sheaths[sheath] or own)
	else
		pcall(DmorphHelper_SetVirtualItem, vid, template, display)
	end
	return vid
end

-- Another DMorph user's weapon held and sheathed their way (Share.lua);
-- their own weapon while a copy waits.
function M.PeerWeaponID(slot, itemID, style, sheath)
	local id, _, wait = StyledCopy(slot, itemID, style, sheath)
	if wait then
		return itemID, true
	end
	return id
end

local function StyledID(slot, itemID)
	if styleData.pending then
		styleData.pending[slot] = nil -- set again below while it still waits
	end
	local id, why, wait = StyledCopy(slot, itemID, db.weaponStyle and db.weaponStyle[slot],
		db.weaponSheath and db.weaponSheath[slot])
	if wait then
		styleData.pending = styleData.pending or {}
		styleData.pending[slot] = true
	end
	return id, why
end
M.StyledID = StyledID

-- Whether a ported item can go on another player here: DmorphHelper knows
-- the virtual items and the game knows a template to copy.
function M.CanShowPortedItem(itemID)
	local p = PortedRow(tonumber(itemID or 0))
	if not (p and HasVirtualItems()) then
		return false
	end
	RegisterPortedItems()
	local template = PortedTemplate(p)
	if not template then
		return false
	end
	if template ~= p.template then
		p.template = template
		pcall(DmorphHelper_SetVirtualItem, itemID, template, p.display)
	end
	return true
end

-- The icon of the known item a ported piece copies (the piece's own ID has
-- none until the game has that item: the slot showed a question mark).
function M.GetPortedIcon(itemID)
	if not M.CanShowPortedItem(itemID) then
		return nil
	end
	local p = PortedRow(tonumber(itemID))
	local ok, _, _, _, _, _, _, _, _, texture = pcall(GetItemInfo, p.template)
	return ok and texture or nil
end

-- Ported items that were the game's own look again (wowport dedupe, 1 Nov) left the list;
-- DmorphOcto_PortedAlias "virtual<TAB>own item" maps outfits and shared looks saved with them.
local portedAlias
function M.MapAlias(id)
	if not portedAlias then
		portedAlias = {}
		for v, own in string.gfind(DmorphOcto_PortedAlias or "", "(%d+)\t(%d+)") do
			portedAlias[tonumber(v)] = tonumber(own)
		end
		DmorphOcto_PortedAlias = nil
	end
	return id and portedAlias[id] or id
end

-- Sets an item morph on your own slot (nil = your real item) without a whole-model rebuild.
-- 3.2.1 / v25: the helper holds VanillaHelpers' rebuild back (a hook on UpdateDisplayInfo) and
-- redraws just the slot, as the game shows a real equip. 3.2.4 / v27 (Khijazi: "Hook FAILED",
-- another DLL had patched that function): without the hook the slot is written first, so
-- VanillaHelpers finds it already showing the morph and has nothing to rebuild; for a new morph
-- it's first asked to "morph" the slot into what it shows (no change), which makes it remember
-- the real item right. Taking a morph off writes the real item back first the same way.
function M.SetSlotQuietly(slot, worn)
	local canQuiet = not M.loudItems and type(DmorphHelper_QuietItemBegin) == "function"
		and type(DmorphHelper_QuietItemEnd) == "function"
	if not canQuiet then
		return Morph(SetUnitVisibleItemID, "player", slot, worn)
	end
	local began, hooked = pcall(DmorphHelper_QuietItemBegin, slot)
	local ok, err
	if began and hooked ~= 1 and type(DmorphHelper_WriteSlotItem) == "function" then
		if worn ~= nil then
			local got, _, _, shown = pcall(DmorphHelper_GetItemEnchants, "player", slot)
			if got and type(shown) == "number" then
				Morph(SetUnitVisibleItemID, "player", slot, shown)
			end
			pcall(DmorphHelper_WriteSlotItem, slot, worn)
		else
			pcall(DmorphHelper_WriteSlotItem, slot, M.RealItem(slot) or 0)
		end
	end
	ok, err = Morph(SetUnitVisibleItemID, "player", slot, worn)
	if began then
		pcall(DmorphHelper_QuietItemEnd)
	end
	return ok, err
end

-- 25 Dec (Khijazi): waist cloth hanging in front of the legs and a tabard go through each other, so your own
-- tabard is hidden under such a waist piece (a tabard you picked in DMorph stays).
do
local overTabard
function M.CoversTabard(waist)
	if not overTabard then
		overTabard = {}
		for id in string.gfind(DmorphOcto_PortedOverTabard or "", "(%d+)") do
			overTabard[tonumber(id)] = true
		end
		DmorphOcto_PortedOverTabard = nil
	end
	return waist and overTabard[M.MapAlias(waist)] or false
end
end

-- 25 Dec (user: "when i remove my helmet my mog stays on", then "a toggle to go back to our dmorph/set look and to
-- our own gear"): db.items is the look you picked, M.ShownItem what of it shows now. db.ownGear (per character) puts
-- the whole look aside: your own gear and glows show; picking any piece brings the look back. account.bareSlots:
-- an armour slot with nothing worn in it shows nothing of the look either, until you put something on.
M.BARE_SLOTS = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true,
	[15] = true, [19] = true }
M.itemShown = {} -- slot -> whether its look was on when last applied
-- Just after logging in the game may not know your gear yet: nothing worn anywhere = not known.
function M.GearKnown()
	for slot = 1, 19 do
		if GetInventoryItemLink("player", slot) then
			return true
		end
	end
	return false
end
function M.ShownItem(slot)
	local id = db.items[slot]
	if not id or db.ownGear then
		return nil
	end
	if account.bareSlots and M.BARE_SLOTS[slot] and not M.RealItem(slot) and M.GearKnown() then
		return nil
	end
	return id
end
-- Every slot of the look that shows now (out: a table to fill instead of a new one, for the watchers).
function M.ShownItems(out)
	out = out or {}
	for slot in pairs(out) do
		out[slot] = nil
	end
	for slot in pairs(db.items) do
		out[slot] = M.ShownItem(slot)
	end
	return out
end

local function ApplyItem(slot)
	if db.items[slot] then
		db.items[slot] = M.MapAlias(db.items[slot])
	end
	local id = M.ShownItem(slot)
	M.itemShown[slot] = id ~= nil
	if id and M.IsPortedItem(id) then
		-- A ported armour piece goes in its own slot only. Outfits saved before
		-- the pack renumbered its pieces (13 Oct) put a belt on the head, gloves
		-- on the shoulders...; the game draws each piece where its record says,
		-- and the clash left the character invisible, white in previews (user, 16 Oct).
		local piece = PortedRow(id)
		if piece.slot and piece.slot ~= slot then
			db.items[slot] = nil
			Morph(SetUnitVisibleItemID, "player", slot, nil)
			return false, (SLOT_NAMES[slot] or ("Slot " .. slot)) .. ": \"" .. piece.name .. "\" is a "
				.. (SLOT_NAMES[piece.slot] or "other") .. " piece (from an outfit saved with an older ported pack?), "
				.. "so your own gear shows there."
		end
		if not HasVirtualItems() then
			return false, "Ported items need DmorphHelper v11: close the game, double-click \"Install DmorphHelper.bat\" "
				.. "in Interface\\AddOns\\DmorphOcto, then start the game from OctoLauncher."
		end
		RegisterPortedItems()
		local p = PortedRow(id)
		local template = PortedTemplate(p)
		if not template then
			return false, "The game hasn't loaded an item to copy for this ported " .. string.lower(M.ITEM_TYPE_NAMES[p.kind] or "item")
				.. " yet. Wait a few seconds and pick it again."
		end
		if template ~= p.template then
			p.template = template
			pcall(DmorphHelper_SetVirtualItem, id, template, p.display)
		end
	end
	-- A weapon held as the other kind wears its copy (StyledID).
	local worn, why = id, nil
	if slot == 16 or slot == 17 then
		worn, why = StyledID(slot, id)
	end
	if slot == 19 and not id then
		M.tabardUnder = M.CoversTabard(M.ShownItem(6))
		worn = M.tabardUnder and 0 or nil
	end
	styleData.worn[slot] = worn
	if worn ~= nil and styleData.pending then
		styleData.pending[slot] = nil
	end
	-- 3.2.1 / DmorphHelper v25 (Keenhoof: equipping or taking off a shield with a morph on it
	-- "pops the whole model"): VanillaHelpers rebuilds the whole model for an item morph; the
	-- helper holds that back and redraws just this slot, the way the game shows a real equip.
	local ok, err = M.SetSlotQuietly(slot, worn)
	if slot == 6 and not M.ShownItem(19) and M.CoversTabard(id) ~= (M.tabardUnder or false) then
		M.tabardUnder = M.CoversTabard(id)
		M.SetSlotQuietly(19, M.tabardUnder and 0 or nil)
	end
	if ok and why then
		return true, (SLOT_NAMES[slot] or "Weapon") .. ": this weapon " .. why .. ", so it's held as it is."
	end
	return ok, err
end

-- Mount morphs need VanillaHelpers' SetUnitMountDisplayID (v1.1.0 has it).
local function HasMountAPI()
	return type(SetUnitMountDisplayID) == "function"
end
M.HasMountAPI = HasMountAPI

-- Mount skins -----------------------------------------------------------------

-- A skin is a display ID your mount shows instead of its own: db.mount for all
-- your mounts, db.mountSkins[real display] for one of them. VanillaHelpers'
-- mount override holds the model whatever the server says, so it would keep
-- you on a mount after you dismount. So the skin is only put on while you
-- ride: when the mount field turns non-zero you mounted, and the buff that
-- came with it is the mount's; when that buff goes, you dismounted and the
-- override comes off, which lets the game's own mount and dismount through.
local watch = { buffs = { {}, {}, at = -10, fresh = 0 } }

-- The pictures of your buffs, and whether you have any. Asked ten times a second, so they are only read while a change
-- settles (fresh: PLAYER_AURAS_CHANGED, mounting) and once a second to be safe, into the one of two tables that
-- watch.last isn't.
local function BuffTextures()
	local b, now = watch.buffs, GetTime()
	if b.set and b.at >= b.fresh and now >= b.at and now - b.at < 1 then
		return b.set, b.any
	end
	local set, any = b[1], false
	if set == watch.last then
		set = b[2]
	end
	for texture in pairs(set) do
		set[texture] = nil
	end
	for i = 1, 32 do
		local ok, texture = pcall(UnitBuff, "player", i)
		if not (ok and texture) then
			break
		end
		set[texture], any = true, true
	end
	b.set, b.any, b.at = set, any, now
	return set, any
end
local function BuffsChanged()
	watch.buffs.fresh = GetTime() + 0.3
end

local function SkinFor(real)
	return db.mountSkins[real] or db.mount
end

local function StopSkin()
	if watch.active then
		watch.active, watch.skin = nil, nil
		Morph(SetUnitMountDisplayID, "player", nil)
	end
end

local function RememberRidden(real)
	for i = 1, table.getn(db.ridden) do
		if db.ridden[i] == real then
			return
		end
	end
	table.insert(db.ridden, real)
	if table.getn(db.ridden) > 20 then
		table.remove(db.ridden, 1)
	end
end

-- Runs every tenth of a second.
local function OnTaxi()
	local ok, flying = pcall(UnitOnTaxi, "player")
	return ok and flying and true or false
end

local function WatchMount()
	if not (sessionReady and HasMountAPI()) then
		return
	end
	-- A flight path's bird is the game's, not your mount: no skin on it (and
	-- one already on comes off as the flight starts).
	if OnTaxi() then
		if watch.active then
			StopSkin()
			Notify()
		end
		watch.real = nil
		return
	end
	if watch.active then
		local buffs = BuffTextures()
		for texture in pairs(watch.candidates) do
			if not buffs[texture] then
				-- The mount's buff is gone: you dismounted.
				StopSkin()
				watch.last, watch.real = buffs, nil
				Notify()
				return
			end
		end
		-- Each change tells the listeners (the window, and Share.lua so other
		-- DMorph users see the skin come and go).
		local skin = SkinFor(watch.real)
		if not skin then
			StopSkin()
			Notify()
		elseif skin ~= watch.skin then
			watch.skin = skin
			Morph(SetUnitMountDisplayID, "player", skin)
			Notify()
		end
		return
	end
	local ok, _, _, field = pcall(UnitDisplayInfo, "player")
	if not ok then
		return
	end
	if field and field > 0 then
		if watch.real ~= field then
			watch.real = field
			BuffsChanged()
			RememberRidden(field)
			Notify()
		end
		local skin = SkinFor(field)
		if skin and skin ~= field then
			local buffs, any = BuffTextures()
			local candidates, found = nil, false
			for texture in pairs(buffs) do
				if not (watch.last and watch.last[texture]) then
					candidates, found = candidates or {}, true
					candidates[texture] = true
				end
			end
			-- The mount's buff comes with it. Without a new one there's
			-- nothing that would say when you dismount (a skin would then
			-- stay on, and the game would think you still ride), so wait
			-- for it; only if you were mounted before we could look (a
			-- login or /reload in the saddle) does any buff going count.
			if not found and not watch.last then
				found = any
				for texture in pairs(buffs) do
					candidates[texture] = true
				end
			end
			if found then
				watch.candidates, watch.skin, watch.active = candidates, skin, true
				Morph(SetUnitMountDisplayID, "player", skin)
				Notify()
			end
		end
	else
		if watch.real then
			watch.real = nil
			Notify()
		end
		if db.mount or next(db.mountSkins) then
			watch.last = BuffTextures()
		end
	end
end

-- Whether you ride, the display ID of your own mount, and the skin it shows.
function M.GetMountState()
	InitDB()
	if watch.real then
		return true, watch.real, watch.skin
	end
	return false
end

-- The mounts you've ridden on this character (their own display IDs).
function M.GetRiddenMounts()
	InitDB()
	return db.ridden
end

function M.GetMountSkin(real)
	InitDB()
	if real then
		return db.mountSkins[real]
	end
	return db.mount
end

-- What other DMorph users should see: your body's display ID (nil when you
-- aren't morphed), your item morphs (slot -> item ID), and the mount skin
-- showing now (nil on foot or without a skin).
function M.GetSharedLook()
	InitDB()
	local mount
	if watch.active then
		mount = watch.skin
	end
	-- Ported models are only on this PC: others would see nothing, so they
	-- see your own model or mount instead.
	local display = BodyDisplayID()
	if display and M.IsPorted(display) then
		display = nil
	end
	if mount and M.IsPorted(mount) then
		mount = nil
	end
	local items = {}
	for slot, id in pairs(M.ShownItems()) do
		if not M.IsPortedItem(id) then
			items[slot] = id
		end
	end
	return display, items, mount
end

-- Your picked weapon glows for other DMorph users (2.23.0, user: "weapon glows
-- are not sharing"): slot (16-18) -> enchant ID, 0 for "No glow". A glow only
-- hovered in the Glows tab isn't sent.
function M.GetSharedGlows()
	InitDB()
	local glowsOut = {}
	for slot in pairs(GLOW_SLOT) do
		if db.glows[slot] and not db.ownGear then
			glowsOut[slot] = db.glows[slot]
		end
	end
	return glowsOut
end

-- Whether this PC can show a glow someone sent: 0 (no glow) or an enchant in
-- the glow list (a ported one only with the ported pack's glows).
function M.IsKnownGlow(enchantID)
	if enchantID == 0 then
		return true
	end
	local all = M.GetGlows()
	if not all.byEnchant then
		all.byEnchant = {}
		for i = 1, all.count do
			all.byEnchant[all.enchant[i]] = true
		end
	end
	return all.byEnchant[enchantID] or false
end

-- The ported parts of your look (display, items, mount), which only DMorph
-- users with the same ported pack can show; nil where a part isn't ported.
function M.GetSharedPorted()
	InitDB()
	local display, mount = BodyDisplayID(), nil
	if watch.active then
		mount = watch.skin
	end
	if not (display and M.IsPorted(display)) then
		display = nil
	end
	if not (mount and M.IsPorted(mount)) then
		mount = nil
	end
	local items = {}
	for slot, id in pairs(M.ShownItems()) do
		if M.IsPortedItem(id) then
			items[slot] = id
		end
	end
	return display, items, mount
end

-- Glows and your own look (DmorphHelper.dll) ----------------------------------

-- DmorphHelper.dll (helper/ in this folder) does two things VanillaHelpers
-- can't, on your screen only like every morph: it rewrites a weapon slot's
-- enchant IDs, which the game draws the enchant's glow from, and your skin
-- colour, face, hair style, hair colour and facial hair (the values character
-- creation sets). The server sends the real values again now and then (a new
-- enchant, a loading screen), so a watcher puts the chosen ones back once a
-- second. Whatever it reads that it didn't write is the real value, kept so
-- "your own" can put it back.
-- How to install it: the .bat in the addon folder copies the DLL into the
-- game folder and adds it to dlls.txt (an addon can't write files there).
local INSTALL_HELPER = "Close the game, double-click \"Install DmorphHelper.bat\" in Interface\\AddOns\\DmorphOcto, "
	.. "then start the game from OctoLauncher."
local MISSING_HELPER = "DmorphHelper.dll isn't loaded, so weapon glows, your size and real skin, face and hair changes "
	.. "are unavailable. " .. INSTALL_HELPER
M.MISSING_HELPER = MISSING_HELPER
-- The DmorphHelper_Version() the DLL in helper\ reports. An older one in the
-- game folder (DMorph was updated, the DLL wasn't copied again) is flagged.
-- 41 (16 Dec 2026): missile impacts from our own weapons (RagsRumBottle smash).
-- 43 (17 Dec 2026): WotLK missile motions (DmorphHelper_SetMissileMotion; 42 is a parked, unreleased build).
-- 46 (17 Dec 2026): MoP 5.4.8's 538 missile motions (functions, loops, math library in the runner).
-- 53 (29 Dec 2026): DmorphHelper_HideHorns, Tauren horns off under helmets.
local HELPER_VERSION = 55
-- Rows 1-5 of the Races tab, in DmorphHelper_GetLook's order.
local OWN_LOOK_NPC = { "npcSkin", "npcFace", "npcHairStyle", "npcHairColour" }

local function HasHelper()
	return type(DmorphHelper_GetItemEnchants) == "function" and type(DmorphHelper_SetItemEnchants) == "function"
		and type(DmorphHelper_GetLook) == "function" and type(DmorphHelper_SetLook) == "function"
end
M.HasHelper = HasHelper

-- Extra wear (2.29.0, user: "a section for extra wear", Ascension-style
-- wings, shadow forms, glows...). The game draws a spell's state look for the
-- auras it finds in a unit's aura fields, so DmorphHelper v17's
-- DmorphHelper_SetAura(unit, index, spell) puts one on (through the game's own
-- aura add / remove, seen working in game 30 Oct with Shadowform). Looks come
-- from Data/ExtraWear.lua (tools/build_extrawear.ps1: one spell per state
-- look the client has). db.extra = the spell IDs worn, at most EXTRA_MAX;
-- they go in the highest buff fields (EXTRA_TOP down), skipping fields the
-- server uses, and are put back when the server empties or rewrites one.
M.EXTRA_MAX = 6
local extraData = { top = 31, slots = {} } -- slots: field index -> spell we wrote there
M.EXTRA_RENAME = { [30200] = "Orb: Scythe of Elune (trinket)" }
-- Data/ExtraNames.lua ("pack name<TAB>shown name" lines) as a table, read once:
-- name -> new name, or "" for a look that is left out.
function M.ExtraNameFixes()
	if not extraData.fixes then
		extraData.fixes = {}
		for line in string.gfind(DmorphOcto_ExtraNames or "", "[^\r\n]+") do
			local _, _, old, new = strfind(line, "^([^\t]+)\t?(.*)$")
			if old then
				extraData.fixes[old] = new or ""
			end
		end
		DmorphOcto_ExtraNames = nil
	end
	return extraData.fixes
end
function M.GetExtraWearCatalog()
	if extraData.catalog then
		return extraData.catalog
	end
	local c = { count = 0, ids = {}, names = {}, others = {}, models = {}, byID = {}, ported = {}, variants = {} }
	local named, fixes = {}, M.ExtraNameFixes()
	-- The ported pack's looks (Retail wings, backpacks, cloaks: DMorph_Ported's
	-- Ported.lua, same line format) first, then the client's own.
	for k, data in ipairs({ DmorphOcto_PortedExtraWear or "", DmorphOcto_ExtraWearData or "" }) do
		for line in string.gfind(data, "[^\n]+") do
			local _, _, id, name, others, models = strfind(line, "^(%d+)\t([^\t]*)\t([^\t]*)\t?([^\t]*)$")
			id = tonumber(id)
			-- The audit's list: these draw nothing (no model, missing file, blank textures).
			if id and DmorphOcto_ExtraHidden and strfind(DmorphOcto_ExtraHidden, "," .. id .. ",", 1, true) then
				id = nil
			end
			-- Item effects listed with their kind and item (user, 31 Oct: "Scythe of Elune gives orbs").
			if id and M.EXTRA_RENAME[id] then name = M.EXTRA_RENAME[id] end
			-- Retail cloaks come per race and gender ("Back: ... [ni f]"): one row per
			-- cloak, the copies kept in c.variants[row]["ni f"] (user, 30 Oct: "if i
			-- change to a night elf then they should be the ones showing").
			local _, _, base, code = strfind(name or "", "^(.-) %[(%a%a [mf])%]$")
			-- 15 Dec audit: readable names for the pack's looks, "" = left out (Data/ExtraNames.lua).
			if id and k == 1 and fixes[base or name] then
				if fixes[base or name] == "" then
					id = nil
				elseif base then
					base = fixes[base]
				else
					name = fixes[name]
				end
			end
			-- The game's own look with a pack look's name ("Shadow: Shadowform") says so.
			if id and k == 2 and named[name] then
				name = name .. " (classic)"
			end
			local row = base and c.byBase and c.byBase[base]
			if id and row then
				c.variants[row][code] = id
				c.byID[id] = row
			elseif id and not c.byID[id] then
				c.count = c.count + 1
				c.ids[c.count], c.names[c.count], c.others[c.count], c.models[c.count] = id, base or name, others, models
				c.byID[id] = c.count
				named[base or name] = true
				c.ported[c.count] = k == 1 or nil
				if base then
					c.byBase = c.byBase or {}
					c.byBase[base] = c.count
					c.variants[c.count] = { [code] = id }
				end
			end
		end
	end
	DmorphOcto_ExtraWearData, DmorphOcto_PortedExtraWear = nil, nil
	-- 25 Dec: every look has a copy placed for each of the 46 bodies ("<first spell><TAB><spell>:<bodies>;..."); read when a look is worn.
	c.races, c.raceRange = {}, DmorphOcto_PortedExtraRange or { 0, -1 }
	for id, list in string.gfind(DmorphOcto_PortedExtraRaces or "", "(%d+)\t([^\n]+)") do
		local row = c.byID[tonumber(id)]
		if row then
			c.races[row] = list
		end
	end
	DmorphOcto_PortedExtraRaces = nil
	extraData.catalog = c
	return c
end

function M.CanWearExtra()
	return type(DmorphHelper_SetAura) == "function" and type(DmorphHelper_GetAura) == "function"
end

function M.GetExtraWear()
	InitDB()
	return db.extra
end

function M.IsWearingExtra(spell)
	InitDB()
	for i = 1, table.getn(db.extra) do
		if db.extra[i] == spell then
			return true
		end
	end
	return false
end

function M.DescribeExtra(spell)
	local c = M.GetExtraWearCatalog()
	local i = c.byID[spell]
	return i and c.names[i] or ("Spell " .. tostring(spell))
end

-- A look's copy for one body (not in the list itself).
function M.IsExtraCopy(spell)
	local range = M.GetExtraWearCatalog().raceRange
	return spell >= range[1] and spell <= range[2]
end

-- The spell to wear for a look on a body: a per-race cloak's copy for that
-- race and gender (Human's if it has none), else the look itself.
local EXTRA_RACE_CODES = { "hu", "or", "dw", "ni", "sc", "ta", "gn", "tr", "go", "be", "dr", "wo", "pa", "nb", "ht", "ve", "ld", "za", "kt", "di", "vu", "mo", "mg" }
function M.ExtraForBody(spell, race, gender)
	local c = M.GetExtraWearCatalog()
	local row = c.byID[spell]
	if row and c.races[row] then
		local v = c.variants[row] or { ["hu m"] = c.ids[row] }
		for id, bodies in string.gfind(c.races[row], "(%d+):([^;]+)") do
			for code, g in string.gfind(bodies, "(%a%a)([mf])") do
				v[code .. " " .. g] = tonumber(id)
			end
		end
		c.variants[row], c.races[row] = v, nil
	end
	local v = row and c.variants[row]
	if not v then
		return spell
	end
	local g = gender == 1 and "f" or "m"
	return v[(EXTRA_RACE_CODES[race or 1] or "hu") .. " " .. g] or v["hu " .. g] or v["hu m"] or c.ids[row]
end

-- Skinned armour pieces (the ported pack's DmorphOcto_PortedSkin, "virtual<TAB>
-- unit:bodies,..."): Retail's 3D boots, belts, cuffs... that bend with the body,
-- one hidden spell per piece per body: base + unit * 20 + (race - 1) * 2 + gender,
-- built for the bodies whose bit (race - 1) * 2 + gender is set.
local skinOf
local function SkinUnits(item)
	if not skinOf then
		skinOf = {}
		for v, units in string.gfind(DmorphOcto_PortedSkin or "", "(%d+)\t([%d:,]+)") do
			skinOf[tonumber(v)] = units
		end
		DmorphOcto_PortedSkin = nil
	end
	return skinOf[item]
end

local function HasBit(mask, bit)
	for i = 1, bit do
		mask = math.floor(mask / 2)
	end
	return math.mod(mask, 2) == 1
end

-- A ported race's skin list, its "virtual<TAB>unit:genders,..." text parsed once into map.
function M.RaceSkin(race)
	local extra = race and race > 10 and type(DmorphOcto_PortedRaceSkin) == "table" and DmorphOcto_PortedRaceSkin[race]
	if extra and not extra.map then
		extra.map = {}
		for v, units in string.gfind(extra.list or "", "(%d+)\t([%d:,]+)") do
			extra.map[tonumber(v)] = units
		end
		extra.list = nil
	end
	return extra or nil
end

-- Whether set i of the catalogue fits the body you show: every piece that has 3D parts for
-- some race has them for this one (no Retail model = the set would show half dressed).
function M.SetFits(catalog, i)
	local race, gender = M.GetBodyRace()
	if not race then
		return true
	end
	local extra = M.RaceSkin(race)
	local bit = race > 10 and (gender == 1 and 1 or 0) or (race - 1) * 2 + (gender == 1 and 1 or 0)
	local pieces = catalog.pieces and catalog.pieces[i] or {}
	for k = 1, table.getn(pieces) do
		local item = M.MapAlias(pieces[k])
		if SkinUnits(item) or (extra and extra.map[item]) then
			local units = race > 10 and (extra and extra.map[item]) or (race <= 10 and SkinUnits(item))
			local found = false
			for _, mask in string.gfind(units or "", "(%d+):(%d+)") do
				if HasBit(tonumber(mask), bit) then
					found = true
				end
			end
			if not found then
				return false
			end
		end
	end
	return true
end

-- The skin piece spells the body slots' ported items wear on this body.
function M.SkinSpells(items, race, gender)
	local out = {}
	-- A ported race (11 Draenei, ...): its own pieces from the race pack's skin list
	-- (DmorphOcto_PortedRaceSkin[race] = { base, list = "virtual<TAB>unit:bodies,..." }),
	-- spell = base + unit * 2 + gender, built for the genders whose bit is set.
	local extra = M.RaceSkin(race)
	if extra and items and extra.base then
		local bit = gender == 1 and 1 or 0
		for slot = 5, 10 do
			local units = items[slot] and items[slot] > 0 and extra.map[M.MapAlias(items[slot])]
			if units then
				for u, mask in string.gfind(units, "(%d+):(%d+)") do
					if HasBit(tonumber(mask), bit) then
						table.insert(out, extra.base + tonumber(u) * 2 + bit)
					end
				end
			end
		end
		return out
	end
	local base = DmorphOcto_PortedSkinBase
	if not (base and items and race and race >= 1 and race <= 10) then
		return out
	end
	local bit = (race - 1) * 2 + (gender == 1 and 1 or 0)
	for slot = 5, 10 do
		local units = items[slot] and items[slot] > 0 and SkinUnits(M.MapAlias(items[slot]))
		if units then
			for u, mask in string.gfind(units, "(%d+):(%d+)") do
				if HasBit(tonumber(mask), bit) then
					table.insert(out, base + tonumber(u) * 20 + bit)
				end
			end
		end
	end
	return out
end

-- The ten races' block (base + unit * 20 + bit, under base + 200000: the own-look spell 1200001 is not ours)
-- and the ported races' blocks from 1400000 (base + unit * 2 + gender, 20000 each).
local function IsSkinSpell(spell)
	local base = DmorphOcto_PortedSkinBase
	return base and spell >= base and spell < base + 200000 or spell >= 1400000 and spell < 1660000
end

-- The skin pieces for what you show on this body: worked out again only when a slot, race or gender changed.
extraData.worn, extraData.want, extraData.items, extraData.skinFor = {}, {}, {}, {}
function extraData.Skins(race, gender)
	local items, last = M.ShownItems(extraData.items), extraData.skinFor
	local same = last.skins and last.race == race and last.gender == gender
	for slot = 5, 10 do -- (M.SkinSpells looks at these)
		if last[slot] ~= items[slot] then
			last[slot], same = items[slot], false
		end
	end
	if not same then
		last.race, last.gender, last.skins = race, gender, M.SkinSpells(items, race, gender)
	end
	return last.skins
end

-- Puts db.extra on in free buff fields and takes off what isn't wanted any
-- more; run every second by the helper watcher and right after a change.
local function WatchExtra()
	if not (sessionReady and M.CanWearExtra()) then
		return
	end
	-- Each look as the spell for the body you show (per-race cloaks change with it).
	local race, gender = M.GetBodyRace()
	local worn, want, count = extraData.worn, extraData.want, table.getn(db.extra)
	for spell in pairs(want) do
		want[spell] = nil
	end
	for i = 1, count do
		worn[i] = M.ExtraForBody(db.extra[i], race, gender)
		want[worn[i]] = true
	end
	-- Skin pieces of the ported items you wear (not on a creature morph).
	if not (db.display and not db.race) then
		local skins = extraData.Skins(race, gender)
		for i = 1, table.getn(skins) do
			count = count + 1
			worn[count] = skins[i]
			want[skins[i]] = true
		end
	end
	-- After a /reload our looks are still in the fields: adopt them once.
	if not extraData.adopted then
		extraData.adopted = true
		for index = extraData.top, extraData.top - 2 * M.EXTRA_MAX, -1 do
			local ok, now = pcall(DmorphHelper_GetAura, "player", index)
			if ok and now and now > 0 and (M.GetExtraWearCatalog().byID[now] or M.IsExtraCopy(now) or IsSkinSpell(now)) then
				extraData.slots[index] = now
			end
		end
	end
	-- Take off what we wrote and isn't wanted, and forget fields the server
	-- took over (another spell there now).
	for index, spell in pairs(extraData.slots) do
		local ok, now = pcall(DmorphHelper_GetAura, "player", index)
		if ok and now == spell and not want[spell] then
			pcall(DmorphHelper_SetAura, "player", index, 0)
			extraData.slots[index] = nil
		elseif ok and now ~= spell then
			extraData.slots[index] = nil
		elseif want[spell] then
			want[spell] = "on"
		end
	end
	-- Put on what's missing, in empty fields from the top down.
	local index = extraData.top
	for i = 1, count do
		local spell = worn[i]
		if want[spell] == true then
			while index >= 0 do
				local ok, now = pcall(DmorphHelper_GetAura, "player", index)
				if ok and now == 0 and not extraData.slots[index] then
					break
				end
				index = index - 1
			end
			if index < 0 then
				return
			end
			if pcall(DmorphHelper_SetAura, "player", index, spell) then
				extraData.slots[index] = spell
			end
			index = index - 1
		end
	end
end
M.WatchExtra = WatchExtra

-- Puts every worn look on again (user: "die in a BG and respawn, ALL still equipped, even
-- extras"). The server doesn't know these auras, so it never clears their fields, and
-- WatchExtra sees them still there; but the game stops their looks when your model
-- changes on death and coming back, so only taking them off and on starts them again.
function M.RestartExtra()
	if not (sessionReady and M.CanWearExtra()) then
		return
	end
	for index, spell in pairs(extraData.slots) do
		local ok, now = pcall(DmorphHelper_GetAura, "player", index)
		if ok and now == spell then
			pcall(DmorphHelper_SetAura, "player", index, 0)
			pcall(DmorphHelper_SetAura, "player", index, spell)
		end
	end
	WatchExtra()
end

-- Wears a look, or takes it off when it's on.
function M.ToggleExtraWear(spell)
	if not Begin() then
		return false, MissingAPI()
	end
	spell = ParseID(spell)
	if not (spell and M.GetExtraWearCatalog().byID[spell]) then
		return false, "That isn't a look DMorph knows."
	end
	-- A per-race cloak is one look whatever copy was asked for.
	spell = M.GetExtraWearCatalog().ids[M.GetExtraWearCatalog().byID[spell]]
	if not M.CanWearExtra() then
		return false, "Extra wear needs DmorphHelper v17. " .. INSTALL_HELPER
	end
	for i = 1, table.getn(db.extra) do
		if db.extra[i] == spell then
			table.remove(db.extra, i)
			WatchExtra()
			Notify()
			return true, "Took off " .. M.DescribeExtra(spell) .. "."
		end
	end
	if table.getn(db.extra) >= M.EXTRA_MAX then
		return false, "You can wear " .. M.EXTRA_MAX .. " looks at once; take one off first."
	end
	table.insert(db.extra, spell)
	WatchExtra()
	Notify()
	return true, "Wearing " .. M.DescribeExtra(spell) .. "."
end

function M.ClearExtraWear()
	InitDB()
	db.extra = {}
	WatchExtra()
	Notify()
	return true, "Extra wear taken off."
end

-- Arrows (2.34.0, user: "WHERE IS THE ARROW OPTIONS LIST"): the missile a bow,
-- gun or thrown weapon fires is the ammo item's model, and DmorphHelper v12+
-- writes your own ammo field (DmorphHelper_SetAmmo). db.ammo = the item shown;
-- the watcher puts it back when the server rewrites the field. Candidates are
-- the 1.12 arrows and bullets; only those GetItemInfo calls "Projectile" are listed.
M.AMMO_IDS = { 2512, 2515, 3030, 3464, 9399, 11285, 12654, 18042, 19316, 2516, 2519, 3033, 3465, 4960, 5568, 8067,
	8068, 8069, 10512, 10513, 11284, 11630, 13377, 15997, 19317, 3466, 18043, 15430, 19287 }
function M.CanSetAmmo()
	return type(DmorphHelper_SetAmmo) == "function" and type(DmorphHelper_GetAmmo) == "function"
end
function M.GetAmmoCatalog()
	local c = { count = 0, ids = {}, names = {}, kinds = {} }
	for _, id in ipairs(M.AMMO_IDS) do
		local ok, name, _, _, _, class, subclass = pcall(GetItemInfo, id)
		if ok and name and class == "Projectile" then
			c.count = c.count + 1
			c.ids[c.count], c.names[c.count], c.kinds[c.count] = id, name, subclass or ""
		elseif not (ok and name) and type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
			pcall(C_Item.RequestLoadItemDataByID, id)
		end
	end
	return c
end
function M.GetAmmo()
	InitDB()
	return db.ammo
end
local function WatchAmmo()
	if not (sessionReady and db.ammo and M.CanSetAmmo()) then
		return
	end
	local ok, now = pcall(DmorphHelper_GetAmmo)
	if ok and now ~= db.ammo then
		if not db.ammoReal then
			db.ammoReal = now -- your own, to put back
		end
		pcall(DmorphHelper_SetAmmo, db.ammo)
	end
end
M.WatchAmmo = WatchAmmo

-- Shots (2.35.0): the missile of your ranged attacks (wand, bow, gun, thrown),
-- swapped by DmorphHelper v18 (DmorphHelper_SetShotVisual; seen in game 30 Oct:
-- 225 = the fire wand bolt flies from any ranged attack). Data/ShotVisuals.lua
-- (tools/build_extrawear.ps1): every spell visual the client flies as a missile,
-- named after its spell; duplicates numbered. db.shot = the visual (nil = the weapon's own).
function M.CanSetShot()
	return type(DmorphHelper_SetShotVisual) == "function" and type(DmorphHelper_GetShotVisual) == "function"
end
-- A missile model that is a projectile (arrow, bolt, bullet, thrown weapon), not a spell.
local PROJECTILE_WORDS = { "arrow", "shot", "quiver", "missile_axe", "boomerang", "dart", "bullet", "javelin", "spear", "knife", "dagger", "shuriken" }
function M.IsProjectile(model, name)
	for _, w in ipairs(PROJECTILE_WORDS) do
		if strfind(model, w, 1, true) or strfind(name, w, 1, true) then
			return true
		end
	end
	return false
end
function M.GetShotCatalog()
	if M.shotCatalog then
		return M.shotCatalog
	end
	-- 2.38.0 (user: "arrows like the one in the screenshot easily found; flaming or
	-- special ammo in its own list"): the ported pack's Retail projectiles first
	-- (DmorphOcto_PortedShots, same line format), then this client's arrows, bolts,
	-- bullets and thrown missiles (by missile model), then the spell missiles.
	-- kinds: "Retail" / "Arrow" / "Missile".
	local c, seen = { count = 0, ids = {}, names = {}, kinds = {} }, {}
	local lists = { {}, {}, {} }
	local fixes = M.ExtraNameFixes()
	for k, data in ipairs({ DmorphOcto_PortedShots or "", DmorphOcto_ShotVisualData or "" }) do
		for line in string.gfind(data, "[^\n]+") do
			local _, _, id, name, model = strfind(line, "^(%d+)\t([^\t]+)\t?([^\t]*)$")
			-- 15 Dec audit: the pack's file-name names made readable, "" = not a projectile.
			if id and k == 1 and fixes[name] then
				name = fixes[name] ~= "" and fixes[name] or nil
				id = name and id
			end
			if id then
				local m = strlower(model or "")
				local kind = k == 1 and 1 or (M.IsProjectile(m, strlower(name)) and 2 or 3)
				table.insert(lists[kind], { tonumber(id), name })
			end
		end
	end
	local KIND_NAMES = { "Retail", "Arrow", "Missile" }
	for kind = 1, 3 do
		for _, e in ipairs(lists[kind]) do
			local name = e[2]
			seen[name] = (seen[name] or 0) + 1
			c.count = c.count + 1
			c.ids[c.count] = e[1]
			c.names[c.count] = seen[name] > 1 and (name .. " " .. seen[name]) or name
			c.kinds[c.count] = KIND_NAMES[kind]
		end
	end
	DmorphOcto_ShotVisualData, DmorphOcto_PortedShots = nil, nil
	M.shotCatalog = c
	return c
end
function M.GetShot()
	InitDB()
	return db.shot
end
local function WatchShot()
	if not (sessionReady and M.CanSetShot()) then
		return
	end
	local ok, now = pcall(DmorphHelper_GetShotVisual)
	if ok and now ~= (db.shot or 0) then
		pcall(DmorphHelper_SetShotVisual, db.shot or 0)
	end
end
M.WatchShot = WatchShot
function M.SetShot(visual)
	if not Begin() then
		return false, MissingAPI()
	end
	if not M.CanSetShot() then
		return false, "Choosing your shots needs DmorphHelper v18. " .. INSTALL_HELPER
	end
	visual = ParseID(visual)
	db.shot = visual ~= 0 and visual or nil
	WatchShot()
	Notify()
	if not db.shot then
		return true, "Your weapon's own shots again."
	end
	local c = M.GetShotCatalog()
	for i = 1, c.count do
		if c.ids[i] == db.shot then
			return true, "Shooting " .. c.names[i] .. "."
		end
	end
	return true, "Shooting visual " .. db.shot .. "."
end
function M.SetAmmo(itemID)
	if not Begin() then
		return false, MissingAPI()
	end
	if not M.CanSetAmmo() then
		return false, "Arrows need DmorphHelper. " .. INSTALL_HELPER
	end
	itemID = ParseID(itemID)
	if not itemID or itemID == 0 then
		db.ammo = nil
		if db.ammoReal then
			pcall(DmorphHelper_SetAmmo, db.ammoReal)
		end
		db.ammoReal = nil
		Notify()
		return true, "Your own ammo again."
	end
	db.ammo = itemID
	WatchAmmo()
	Notify()
	local ok, name = pcall(GetItemInfo, itemID)
	return true, "Shooting " .. (ok and name or ("item " .. itemID)) .. "."
end

-- The DmorphHelper version running (nil: none), and the one this DMorph
-- comes with.
function M.GetHelperVersion()
	if not HasHelper() then
		return nil, HELPER_VERSION
	end
	local ok, version = pcall(DmorphHelper_Version)
	return ok and tonumber(version) or 0, HELPER_VERSION
end

-- What DMorph needs and what it can use, for the window's Setup check and
-- /dmorph check: { name, state = "ok" / "bad" / "off" (optional, missing), text }.
function M.GetSetupReport()
	local report = {}
	local function Add(name, state, text)
		table.insert(report, { name = name, state = state, text = text })
	end
	if HasMorphAPI() then
		local version = ""
		if type(VANILLAHELPERS_VERSION) == "number" then
			version = " v" .. VersionText(VANILLAHELPERS_VERSION)
		end
		Add("VanillaHelpers", "ok", "Running" .. version .. ": morphing works.")
	else
		Add("VanillaHelpers", "bad", MissingAPI())
	end
	local helperVersion = M.GetHelperVersion()
	if helperVersion and helperVersion < HELPER_VERSION then
		Add("DmorphHelper", "bad", "An older DmorphHelper (v" .. helperVersion .. ") is in the game folder; this DMorph "
			.. "comes with v" .. HELPER_VERSION .. ". " .. INSTALL_HELPER)
	elseif HasHelper() then
		local poses = ""
		if type(DmorphHelper_GetRiderPose) == "function" then
			local ok, _, works = pcall(DmorphHelper_GetRiderPose, 1)
			if ok and works == 1 then
				poses = " Riders stand on discs, boards and carpets."
			else
				poses = " It couldn't change the riding pose (another mod changed that part of the game?)."
			end
		end
		-- v22: the 512x512 character skin (DmorphHelper_HD.txt next to WoW.exe).
		if type(DmorphHelper_GetHDSkin) == "function" then
			local ok, on, why = pcall(DmorphHelper_GetHDSkin)
			if ok and on == 1 then
				poses = poses .. " HD skin: on (512x512)."
			elseif ok and why == 2 then
				poses = poses .. " HD skin: asked for, but the game had set up its skin first (it stays 256x256)."
			elseif ok and why == 3 then
				poses = poses .. " HD skin: asked for, but this WoW.exe isn't the one it knows."
			end
		end
		Add("DmorphHelper", "ok", "Running v" .. helperVersion .. " (this DMorph comes with v" .. HELPER_VERSION .. "): weapon "
			.. "glows, size, real skin, face and hair, and your own faction and languages during race morphs work." .. poses)
	else
		Add("DmorphHelper", "off", "Optional, not running: weapon glows and real skin, face and hair need it. "
			.. INSTALL_HELPER)
	end
	if type(C_Item) == "table" then
		Add("ClassicAPI", "ok", "Running: 3D previews of models work.")
	else
		Add("ClassicAPI", "off", "Optional, not running: the Models tab shows a list instead of 3D previews.")
	end
	if SUPERWOW_VERSION then
		Add("SuperWoW", "ok", "Running: other DMorph users' morphs show without targeting them.")
	else
		Add("SuperWoW", "off", "Optional, not running: target or mouse over other DMorph users to see their morphs.")
	end
	return report
end

-- Every glow the client can draw (Data/Glows.lua): per glow its visual ID, an
-- enchant ID that shows it, its name (the shortest enchant name), all the
-- enchant names and its effect models. Then the porting tool's glows from
-- later expansions (Data/Ported.lua's DmorphOcto_PortedGlows, same format;
-- its patch adds the enchants), marked ported.
local glows
function M.GetGlows()
	local text, portedText = DmorphOcto_GlowData or "", DmorphOcto_PortedGlows or ""
	if not glows or glows.text ~= text or glows.portedText ~= portedText then
		glows = { text = text, portedText = portedText, count = 0, visual = {}, enchant = {}, name = {}, names = {},
			models = {}, search = {}, ported = {} }
		local sources = { text, portedText }
		for s = 1, 2 do
			for visual, enchant, names, models in string.gfind(sources[s], "(%d+)\t(%d+)\t([^\t\n]*)\t([^\t\n]*)") do
				local n = glows.count + 1
				glows.count = n
				glows.visual[n], glows.enchant[n] = tonumber(visual), tonumber(enchant)
				local _, _, first = strfind(names, "^([^;]+)")
				glows.name[n] = first or ("Glow " .. visual)
				glows.names[n], glows.models[n] = names, models
				glows.search[n] = strlower(names .. " " .. models .. " " .. visual .. " " .. enchant)
				if s == 2 then
					glows.ported[n] = true
					glows.search[n] = glows.search[n] .. " ported"
				end
			end
		end
	end
	return glows
end

-- Retail's newer glows have one effect model per weapon type (Ported.lua's
-- DmorphOcto_PortedGlowVariants: base enchant<TAB>subclass:enchant,..., -1 = any
-- other). The enchant that shows glow `enchant` on item itemID's weapon type.
do
local glowVariants
function M.GlowForWeapon(enchant, itemID)
	if not enchant or enchant == 0 then
		return enchant
	end
	if not glowVariants then
		glowVariants = {}
		for base, list in string.gfind(DmorphOcto_PortedGlowVariants or "", "(%d+)\t([%-%d:,]+)") do
			local v = {}
			for sub, e in string.gfind(list, "(%-?%d+):(%d+)") do
				v[tonumber(sub)] = tonumber(e)
			end
			glowVariants[tonumber(base)] = v
		end
	end
	local v = glowVariants[enchant]
	if not v then
		return enchant
	end
	local kind = itemID and itemID > 0 and M.GetItemType(itemID)
	if kind and kind >= 200 and kind < 300 then
		return v[kind - 200] or v[-1] or enchant
	end
	return v[-1] or enchant
end
end

-- The weapon your slot shows: its morph, else the real one.
function M.ShownWeapon(slot)
	local item = db and db.items and M.ShownItem(slot)
	if type(item) == "number" and item > 0 then
		return item
	end
	return M.RealItem(slot)
end

-- The glows whose names, effect models or IDs have every word of text.
function M.FilterGlows(text)
	local all, words = M.GetGlows(), {}
	for word in string.gfind(strlower(text or ""), "%S+") do
		table.insert(words, word)
	end
	local result, count = {}, 0
	for i = 1, all.count do
		local keep = true
		for k = 1, table.getn(words) do
			if not strfind(all.search[i], words[k], 1, true) then
				keep = false
				break
			end
		end
		if keep then
			count = count + 1
			result[count] = i
		end
	end
	return result, count
end

function M.DescribeGlow(enchantID)
	if enchantID == 0 then
		return "no glow"
	end
	local all = M.GetGlows()
	for i = 1, all.count do
		if all.enchant[i] == enchantID then
			return all.name[i]
		end
	end
	return "enchant " .. enchantID
end

-- The glow picked for a weapon slot (an enchant ID, 0 for none, nil for your
-- own) and the slot's real permanent enchant, if seen.
function M.GetGlow(slot)
	InitDB()
	local real = db.glowReal[slot]
	return db.glows[slot], real and real[1]
end

-- The skin colours, faces and hair a race and gender can wear
-- (Data/CharOptions.lua), or nil.
function M.GetLookOptions(race, gender)
	local all = DmorphOcto_CharOptions
	local o = type(all) == "table" and race and all[race .. ":" .. gender]
	if type(o) == "table" and type(o.skin) == "table" and table.getn(o.skin) > 0 then
		return o
	end
end

-- The values row f (1-5) can have with the rest of look, sorted: a face needs
-- its skin colour, a hair colour its hair style.
local function LookChoices(o, look, f)
	local list
	if f == 1 then
		list = o.skin
	elseif f == 2 then
		list = o.face and o.face[look[1]]
	elseif f == 3 then
		list = o.hairStyle
	elseif f == 4 then
		list = o.hairColour and o.hairColour[look[3]] or o.anyHairColour
	else
		list = o.facialHair
	end
	return type(list) == "table" and list or {}
end

local function Nearest(list, value)
	local best
	for i = 1, table.getn(list) do
		local v = list[i]
		if v == value then
			return v
		end
		if not best or math.abs(v - value) < math.abs(best - value) then
			best = v
		end
	end
	return best or value
end

-- Makes look one the race can wear, row by row; returns the rows changed.
local function ClampLook(o, look)
	local changed = {}
	for f = 1, 5 do
		local v = Nearest(LookChoices(o, look, f), look[f])
		if v ~= look[f] then
			look[f] = v
			table.insert(changed, f)
		end
	end
	return changed
end

-- Row f of a look: its choices, the value's place among them (0 if it isn't
-- one), and whether only NPCs have that value.
function M.LookRow(o, look, f)
	local values = LookChoices(o, look, f)
	local pos = 0
	for i = 1, table.getn(values) do
		if values[i] == look[f] then
			pos = i
		end
	end
	local npc = OWN_LOOK_NPC[f] and type(o[OWN_LOOK_NPC[f]]) == "table" and o[OWN_LOOK_NPC[f]][look[f]] and true
	return values, pos, npc or false
end

local function SameValues(a, b)
	if not (a and b) then
		return false
	end
	for i = 1, 5 do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local function CopyLook(look)
	return { look[1], look[2], look[3], look[4], look[5] }
end

local function ReadLook()
	local ok, a, b, c, d, e = pcall(DmorphHelper_GetLook, "player")
	if ok and type(a) == "number" then
		return { a, b, c, d, e }
	end
end

-- Your real look: what the game has, unless that's what we wrote.
local function RealLook()
	local current = HasHelper() and ReadLook()
	if current and not SameValues(current, db.lookWritten) then
		return current
	end
	return db.lookReal or current
end

-- The body your look shows on (race, gender), its options, the look it has
-- (5 values, or nil when unknown) and whether that's one you picked.
function M.GetLookState()
	InitDB()
	local race, gender = M.GetBodyRace()
	local o = M.GetLookOptions(race, gender)
	local picked = race and db.looks[race .. ":" .. gender]
	if picked then
		return race, gender, o, picked, true
	end
	return race, gender, o, M.FittedLook(o, RealLook()), false
end

-- Your own look as the body's race can wear it: a value that race doesn't
-- have (a Tauren's hair style on a Gnome) has no texture, and the game
-- draws it green, so it moves to the closest one that race has.
function M.FittedLook(o, look)
	if not (o and look) then
		return look
	end
	local fitted = CopyLook(look)
	ClampLook(o, fitted)
	return fitted
end

-- Your size needs DmorphHelper v2.
local function HasScale()
	return type(DmorphHelper_GetScale) == "function" and type(DmorphHelper_SetScale) == "function"
end
M.HasScale = HasScale

-- How much bigger the server makes a race's players (cmangos' default Tauren
-- scales; every other race 1), by its player display ID.
local function RaceScale(display)
	local race = DisplayRace(display or 0)
	if race == 6 then
		return display == RACES[6].female and 1.25 or 1.35
	end
	return 1
end

-- Puts the picked size on (the server sends the real one again now and
-- then), and the real one back once nothing is picked.
local function WatchScale()
	if not HasScale() then
		return
	end
	local ok, current = pcall(DmorphHelper_GetScale, "player")
	if not (ok and type(current) == "number") then
		return
	end
	local written = db.scaleWritten
	if not (written and math.abs(current - written) < 0.001) then
		db.scaleReal = current
	end
	-- 2.24.0 (Khijazi): the server makes Tauren 1.35 (male) / 1.25 (female)
	-- times bigger, and that stayed on in a race morph ("as a Tauren, other
	-- races are unnecessarily big"). With no size picked, a race morph gets
	-- the size the other race has: your real size times their ratio.
	local auto
	local morph = MorphRace()
	if not db.scale and morph and db.scaleReal then
		local own = RACES[nativeRace][nativeGender == 1 and "female" or "male"]
		local ratio = RaceScale(BodyDisplayID()) / RaceScale(own)
		if math.abs(ratio - 1) >= 0.001 then
			auto = math.floor(db.scaleReal * ratio * 100 + 0.5) / 100
		end
	end
	-- Khijazi: other DMorph users didn't see this automatic size (only a picked
	-- one was sent), so a Tauren in a race morph stayed Tauren-sized for them.
	if auto ~= M.autoScale then
		M.autoScale = auto -- the size a race morph put on by itself
		Notify()
	end
	local want = db.scale or auto or (written and db.scaleReal)
	if want and math.abs(current - want) >= 0.001 and pcall(DmorphHelper_SetScale, "player", want) then
		db.scaleWritten = want
	end
	if not db.scale and not auto then
		db.scaleWritten = nil
	end
end

-- Puts the picked glows and look on, and puts the real ones back where
-- nothing is picked any more.
-- Item morphs the game put back. VanillaHelpers keeps an item morph against
-- the server's writes, but in combat some slots showed the real item again
-- (user report, 14 Oct: head, waist, legs, feet, sometimes hands while
-- tanking; shoulders, chest and weapons stayed), and asking it again changes
-- nothing while it still holds the morph. DmorphHelper v13 also returns the
-- item a slot shows: a morphed slot showing another item gets its morph again
-- (VanillaHelpers then writes it, as the value differs).
-- Each repair reloads your model. A slot the game puts back again and again
-- would reload it every second, which can leave you running on the spot
-- (user, 14 Oct): after 5 repairs of one slot in 10 seconds that slot is left
-- alone for a minute, with a note. /dmorph itemcheck off|on|log; /dmorph
-- status counts the repairs.
local itemCheck = { on = true, log = false, clock = 0, count = {}, recent = {}, pausedUntil = {} }
M.itemCheck = itemCheck
local function CheckItems()
	if not (sessionReady and HasHelper()) or not itemCheck.on then
		return
	end
	local now = itemCheck.clock
	itemCheck.items = M.ShownItems(itemCheck.items)
	for slot, item in pairs(itemCheck.items) do
		local ok, _, _, shown = pcall(DmorphHelper_GetItemEnchants, "player", slot)
		if ok and type(shown) == "number" and not (styleData.pending and styleData.pending[slot])
			and shown ~= (styleData.worn[slot] or item) and (itemCheck.pausedUntil[slot] or -1) <= now then
			local recent, kept = itemCheck.recent[slot] or {}, {}
			for i = 1, table.getn(recent) do
				if now - recent[i] < 10 then
					table.insert(kept, recent[i])
				end
			end
			if table.getn(kept) >= 5 then
				itemCheck.pausedUntil[slot] = now + 60
				itemCheck.recent[slot] = {}
				Print((SLOT_NAMES[slot] or ("Slot " .. slot)) .. ": the game keeps switching it back (it shows item " .. shown
					.. "), so DMorph leaves it alone for a minute rather than reload your model nonstop.")
			else
				table.insert(kept, now)
				itemCheck.recent[slot] = kept
				itemCheck.count[slot] = (itemCheck.count[slot] or 0) + 1
				if itemCheck.log then
					Print((SLOT_NAMES[slot] or ("Slot " .. slot)) .. " showed item " .. shown .. ": put " .. item .. " back.")
				end
				ApplyItem(slot)
			end
		end
	end
end
M.CheckItems = CheckItems

-- Your gear's durability changing (hits taken, a death, a repair) makes the
-- game redraw those body parts from your real items although the morphs are
-- still on, so CheckItems sees nothing wrong (users, 14-15 Oct: "every time
-- the durability on the items changes the original skin is visible again";
-- head, waist, legs, feet, hands while tanking). The model is rebuilt from the
-- morphs then, as VanillaHelpers does when a morph goes on: at most once a
-- second, and gear events right after our own rebuild are ignored (no loop).
-- Pop log (DmorphHelper v26): every whole-model rebuild of your character, and who asked.
function M.DescribePop(source, reason)
	source, reason = source or "?", reason or ""
	if reason ~= "" then
		return "DMorph: " .. reason
	end
	if strfind(strlower(source), "vanillahelpers") then
		return "VanillaHelpers (a morph went on or off) [" .. source .. "]"
	end
	if strfind(strlower(source), "^wow%.exe") then
		return "the game itself [" .. source .. "]"
	end
	return source
end
-- Lines for the latest n pops, newest first.
function M.GetPopLines(n)
	local lines = {}
	if type(DmorphHelper_GetPops) ~= "function" or type(DmorphHelper_GetPop) ~= "function" then
		return lines
	end
	local ok, count = pcall(DmorphHelper_GetPops)
	for i = 1, math.min(n, ok and count or 0) do
		local got, ago, source, reason, calls = pcall(DmorphHelper_GetPop, i)
		if got and ago then
			table.insert(lines, format("%ds ago: %s%s", math.floor(ago / 1000), M.DescribePop(source, reason),
				(calls or 1) > 2 and format(" (x%d)", math.floor(calls / 2)) or ""))
		end
	end
	return lines
end
-- Pop watch on / off (Setup panel button, /dmorph pops watch). -> ok, message.
function M.HasPopLog()
	return type(DmorphHelper_GetPops) == "function" and type(DmorphHelper_GetPop) == "function"
end
function M.GetPopWatch()
	return DmorphOctoAccount and DmorphOctoAccount.popWatch and true or false
end
function M.SetPopWatch(on)
	if not M.HasPopLog() then
		return false, "The pop log needs DmorphHelper v26: close the game and run Install DmorphHelper.bat."
	end
	DmorphOctoAccount = DmorphOctoAccount or {}
	DmorphOctoAccount.popWatch = on and true or nil
	if on then
		return true, "Pop watch on: every whole-character pop is named in chat as it happens. "
			.. "Setup > Copy pop report gives you the text to send."
	end
	return true, "Pop watch off."
end
-- The helper's hook on the game's model rebuild (the pop log and quiet item morphs need it):
-- 1 on, -1 failed, 0 not tried; and a line saying so.
function M.GetQuietHook()
	if type(DmorphHelper_GetQuietItems) ~= "function" then
		return 0
	end
	local ok, hooked, held, redrawn, status, bytes = pcall(DmorphHelper_GetQuietItems)
	if not ok then
		return 0
	end
	return hooked or 0, held or 0, redrawn or 0, status, bytes
end
function M.DescribeQuietHook()
	local hooked, held, redrawn, status, bytes = M.GetQuietHook()
	if hooked == 1 then
		return format("Hook on, %d rebuilds held back, %d slots redrawn.", held, redrawn)
	elseif hooked == -1 then
		return format("Hook FAILED (MinHook %s, bytes %s): items use the no-hook way, %d slots redrawn; the pop log is off.",
			tostring(status or "?"), tostring(bytes or "?"), redrawn)
	end
	return "Hook not tried yet."
end
-- The text to send in a report: versions, the hook and the latest pops, one line.
function M.GetPopReport()
	local helper = M.GetHelperVersion and M.GetHelperVersion()
	local lines = M.GetPopLines(10)
	local text = "DMorph " .. VERSION .. ", helper v" .. (helper or "none") .. " | " .. M.DescribeQuietHook() .. " | "
	if M.GetQuietHook() ~= 1 then
		return text .. "POP LOG NOT RUNNING (send this line anyway)"
	end
	if table.getn(lines) == 0 then
		return text .. (M.HasPopLog() and "no pops since the game started" or "no pop log (needs helper v26)")
	end
	return text .. table.concat(lines, " | ")
end
-- With /dmorph pops watch on, each new pop is named in chat as it happens.
function M.WatchPops()
	if type(DmorphHelper_GetPops) ~= "function" then
		return
	end
	local ok, count = pcall(DmorphHelper_GetPops)
	if not ok or type(count) ~= "number" then
		return
	end
	local seen = M.popsSeen or count
	M.popsSeen = count
	if DmorphOctoAccount and DmorphOctoAccount.popWatch and count > seen then
		local lines = M.GetPopLines(math.min(count - seen, 5))
		for i = table.getn(lines), 1, -1 do
			Print("|cffff6060Pop|r " .. lines[i] .. " |cff999999(Setup > Copy pop report)|r")
		end
	end
end

-- Draws every morphed slot again, one at a time (DmorphHelper v26). -> false without it.
function M.RedrawItems()
	if type(DmorphHelper_RedrawSlot) ~= "function" or M.loudItems then
		return false
	end
	for slot in pairs(db.items) do
		pcall(DmorphHelper_RedrawSlot, slot)
	end
	return true
end

local function RebuildForItems()
	if not (itemCheck.on and sessionReady and HasHelper() and type(DmorphHelper_Rebuild) == "function") or not next(db.items) then
		itemCheck.rebuildPending = nil
		return
	end
	if itemCheck.clock - (itemCheck.lastRebuild or -100) < 1 then
		itemCheck.rebuildPending = true
		return
	end
	itemCheck.rebuildPending = nil
	itemCheck.lastRebuild = itemCheck.clock
	itemCheck.ignoreUntil = itemCheck.clock + 0.5
	-- v26: each morphed slot drawn again on its own, not the whole model.
	if M.RedrawItems() or pcall(DmorphHelper_Rebuild, "player", "item morphs loaded after login") then
		itemCheck.rebuilds = (itemCheck.rebuilds or 0) + 1
		if itemCheck.log then
			Print("Your gear changed: your model was rebuilt with your item morphs.")
		end
	end
end

-- Glows hovered in the Glows tab (M.PreviewGlow), per slot.
local glowPreview = {}
local function WatchHelper()
	if not (sessionReady and HasHelper()) or helperHold > 0 then
		return
	end
	-- 3.2.5 / v28 (Khijazi's pop report: look, glow on and glow off in the same second): the
	-- helper's rebuilds asked for in one pass of the watcher become one.
	local batched = type(DmorphHelper_BatchBegin) == "function" and type(DmorphHelper_BatchEnd) == "function"
		and pcall(DmorphHelper_BatchBegin)
	RepairRace()
	CheckItems()
	M.WatchPops()
	WatchScale()
	WatchExtra()
	WatchAmmo()
	WatchShot()
	-- 3.2.2 / DmorphHelper v26 (user: "still full character popping... stop this for good"):
	-- the server writes your look fields again now and then (PLAYER_BYTES_2 also holds being
	-- rested), and putting your picked look back rebuilt the whole model each time. The helper
	-- now HOLDS the look: the server's writes are kept aside as the real one.
	local lookDone = false
	if type(DmorphHelper_HoldLook) == "function" and type(DmorphHelper_GetRealLook) == "function" then
		local ok, a, b, c, d, e, held = pcall(DmorphHelper_GetRealLook)
		if ok and type(a) == "number" then
			local real = db.lookReal
			if not (real and real[1] == a and real[2] == b and real[3] == c and real[4] == d and real[5] == e) then
				real = { a, b, c, d, e }
			end
			-- Showing a look we wrote the older way: the real one is the one we kept.
			if held ~= 1 and db.lookWritten and SameValues(real, db.lookWritten) and db.lookReal then
				real = CopyLook(db.lookReal)
			end
			db.lookReal = real
			local race, gender = M.GetBodyRace()
			local want = race and db.looks[race .. ":" .. gender]
			if not want and race then
				local fitted = M.FittedLook(M.GetLookOptions(race, gender), real)
				if fitted and not SameValues(fitted, real) then
					want = fitted
				end
			end
			if want then
				local okHold, holding = pcall(DmorphHelper_HoldLook, want[1], want[2], want[3], want[4], want[5],
					real[1], real[2], real[3], real[4], real[5])
				lookDone = okHold and holding == 1
				if lookDone and not SameValues(want, db.lookWritten) then
					db.lookWritten = CopyLook(want)
				end
			else
				if held == 1 then
					pcall(DmorphHelper_HoldLook)
				end
				db.lookWritten = nil
				lookDone = true
			end
		end
	end
	local current = not lookDone and ReadLook()
	if current then
		if not SameValues(current, db.lookWritten) then
			db.lookReal = current
		end
		local race, gender = M.GetBodyRace()
		local want = race and db.looks[race .. ":" .. gender]
		if not want and race then
			-- Your own look, fitted to the race (see M.FittedLook).
			local real = db.lookReal or current
			local fitted = M.FittedLook(M.GetLookOptions(race, gender), real)
			if fitted and not SameValues(fitted, real) then
				want = fitted
			end
		end
		local restore = not want and db.lookWritten
		if restore then
			want = db.lookReal
		end
		if want and not SameValues(current, want) then
			if pcall(DmorphHelper_SetLook, "player", want[1], want[2], want[3], want[4], want[5]) then
				db.lookWritten = CopyLook(want)
			end
		end
		if restore then
			db.lookWritten = nil
		end
	end
	-- 3.2.0 (Khijazi: "switching/equipping a different item makes your character pop in
	-- and out"): writing a glow back rebuilds your model, and a weapon swap made the
	-- server write the new weapon's enchant every time. DmorphHelper v24 HOLDS a picked
	-- glow: the server's writes are kept aside as the real one, the field keeps yours,
	-- and nothing is rebuilt. Older helpers: written back as before.
	local canHold = type(DmorphHelper_HoldItemEnchants) == "function" and type(DmorphHelper_GetRealItemEnchants) == "function"
	for slot in pairs(GLOW_SLOT) do
		local pick = glowPreview[slot] or (not db.ownGear and db.glows[slot]) or nil
		if pick and pick ~= 0 then
			pick = M.GlowForWeapon(pick, M.ShownWeapon(slot))
		end
		local done = false
		if canHold then
			local ok, p, t, held = pcall(DmorphHelper_GetRealItemEnchants, slot)
			if ok and type(p) == "number" then
				-- Not held yet but showing a glow we wrote (an older helper's way): the real one is the one we kept.
				local written, kept = db.glowWritten[slot], db.glowReal[slot]
				if held ~= 1 and written and written[1] == p and written[2] == t and kept then
					p, t = kept[1], kept[2]
				end
				local kept = db.glowReal[slot]
				if not (kept and kept[1] == p and kept[2] == t) then
					db.glowReal[slot] = { p, t }
				end
				if pick then
					local okHold, holding = pcall(DmorphHelper_HoldItemEnchants, slot, pick, 0, p, t)
					done = okHold and holding == 1
					local w = db.glowWritten[slot]
					if done and not (w and w[1] == pick and w[2] == 0) then
						db.glowWritten[slot] = { pick, 0 }
					end
				else
					if held == 1 then
						pcall(DmorphHelper_HoldItemEnchants, slot)
					end
					db.glowWritten[slot] = nil
					done = true
				end
			end
		end
		local ok, p, t = false
		if not done then
			ok, p, t = pcall(DmorphHelper_GetItemEnchants, "player", slot)
		end
		if ok and type(p) == "number" then
			local written = db.glowWritten[slot]
			if not (written and written[1] == p and written[2] == t) then
				db.glowReal[slot] = { p, t }
			end
			local want
			-- A glow hovered in the Glows tab shows until the mouse moves on (M.PreviewGlow).
			if pick then
				want = { pick, 0 }
			elseif written then
				want = db.glowReal[slot]
			end
			if want and (want[1] ~= p or want[2] ~= t) then
				if pcall(DmorphHelper_SetItemEnchants, "player", slot, want[1], want[2]) then
					db.glowWritten[slot] = { want[1], want[2] }
				end
			end
			if not pick then
				db.glowWritten[slot] = nil
			end
		end
	end
	-- v28: everything above that needed a rebuild gets one, together.
	if batched then
		pcall(DmorphHelper_BatchEnd)
	end
end

-- Shows a glow on a weapon without picking it (the Glows tab's hover, user
-- 19 Oct: the preview box can't draw enchants, your character can); nil
-- ends it and your picked or own glow comes back.
function M.PreviewGlow(slot, enchantID)
	if not GLOW_SLOT[slot] or glowPreview[slot] == enchantID then
		return
	end
	glowPreview[slot] = enchantID
	WatchHelper()
end

-- Glow and look actions need both DLLs.
local function HelperBegin()
	if not Begin() then
		return false, MissingAPI()
	end
	if not HasHelper() then
		return false, MISSING_HELPER
	end
	return true
end

-- Your size, 0.1-10 (1 = normal), or nil for your own. It works on any
-- model: a small Ragnaros, a giant Tauren.
function M.SetScale(scale)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	if not HasScale() then
		return false, "Changing your size needs DmorphHelper v2 (this DMorph comes with it). " .. INSTALL_HELPER
	end
	if scale ~= nil then
		scale = tonumber(scale)
		if not (scale and scale >= 0.1 and scale <= 10) then
			return false, "Size is a number from 0.1 to 10 (1 is normal)."
		end
		scale = math.floor(scale * 100 + 0.5) / 100
	end
	db.scale = scale
	WatchScale()
	Notify()
	if scale then
		return true, format("Size: %d%%.", math.floor(scale * 100 + 0.5))
	end
	return true, "Your own size again."
end

-- The size other DMorph users should see: the picked one, else the one a race
-- morph put on by itself. nil: your own.
function M.GetSharedScale()
	InitDB()
	return db.scale or M.autoScale
end

-- The size you picked (nil: your own) and the real one last seen.
function M.GetScale()
	InitDB()
	return db.scale, db.scaleReal
end

-- Weather (DmorphHelper v8) ---------------------------------------------------------

-- The game draws four kinds of weather, each from 0 to 1 strong (the server
-- picks per zone). A picked one stays on in every zone, on your screen only,
-- until you go back to the server's.
M.WEATHER_KINDS = { [0] = "Clear skies", "Rain", "Snow", "Sandstorm" }
M.WEATHERS = {
	{ key = "Clear", kind = 0, intensity = 0, text = "Clear skies" },
	{ key = "LightRain", kind = 1, intensity = 0.25, text = "Light rain" },
	{ key = "Rain", kind = 1, intensity = 0.55, text = "Rain" },
	{ key = "HeavyRain", kind = 1, intensity = 1, text = "Heavy rain" },
	{ key = "LightSnow", kind = 2, intensity = 0.25, text = "Light snow" },
	{ key = "Snow", kind = 2, intensity = 0.55, text = "Snow" },
	{ key = "HeavySnow", kind = 2, intensity = 1, text = "Blizzard" },
	{ key = "LightSandstorm", kind = 3, intensity = 0.25, text = "Light sandstorm" },
	{ key = "Sandstorm", kind = 3, intensity = 0.55, text = "Sandstorm" },
	{ key = "HeavySandstorm", kind = 3, intensity = 1, text = "Heavy sandstorm" },
}
local WEATHER_WORDS = { clear = 0, sun = 0, sunny = 0, fine = 0, none = 0, rain = 1, snow = 2, sand = 3,
	sandstorm = 3, storm = 3, dust = 3 }
local WEATHER_STRENGTH = { light = 0.25, medium = 0.55, normal = 0.55, heavy = 1, strong = 1 }

local function HasWeather()
	return type(DmorphHelper_SetWeather) == "function" and type(DmorphHelper_ClearWeather) == "function"
		and type(DmorphHelper_GetWeather) == "function"
end
M.HasWeather = HasWeather

-- "Heavy rain (100%)", "Clear skies".
function M.DescribeWeather(kind, intensity)
	local name = M.WEATHER_KINDS[kind] or "Unknown weather"
	if not kind or kind == 0 then
		return name
	end
	return format("%s (%d%%)", name, math.floor((intensity or 0) * 100 + 0.5))
end

-- Time of day (DmorphHelper v9): the world's light, sky, sun and moon at a
-- picked time; the clock and the server keep the real one.
M.TIMES = {
	{ key = "Dawn", minutes = 360, text = "Dawn" },
	{ key = "Noon", minutes = 720, text = "Noon" },
	{ key = "Dusk", minutes = 1170, text = "Dusk" },
	{ key = "Night", minutes = 0, text = "Midnight" },
}
local TIME_WORDS = { dawn = 360, sunrise = 360, morning = 540, day = 720, noon = 720, midday = 720,
	afternoon = 900, dusk = 1170, sunset = 1170, evening = 1260, night = 0, midnight = 0 }

local function HasTime()
	return type(DmorphHelper_SetTime) == "function" and type(DmorphHelper_GetTime) == "function"
end
M.HasTime = HasTime

-- "22:30".
function M.DescribeTime(minutes)
	minutes = math.floor(minutes or 0)
	return format("%d:%02d", math.floor(minutes / 60), math.mod(minutes, 60))
end

-- Puts the picked weather and time on (after a loading screen or zone
-- change, the helper has usually kept them; this is the backup).
local function ApplyWeather()
	if db and db.weather and HasWeather() then
		pcall(DmorphHelper_SetWeather, db.weather[1], db.weather[2])
	end
	if db and db.time and HasTime() then
		pcall(DmorphHelper_SetTime, db.time)
	end
end

-- minutes after midnight (0-1439), or nil for the real time.
function M.SetTime(minutes)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	if not HasTime() then
		return false, "Changing the time of day needs DmorphHelper v9 (this DMorph comes with it). " .. INSTALL_HELPER
	end
	if minutes ~= nil then
		minutes = tonumber(minutes)
		if not minutes then
			return false, "The time is hours and minutes, e.g. 22:30."
		end
		minutes = math.mod(math.floor(minutes + 0.5), 1440)
		if minutes < 0 then
			minutes = minutes + 1440
		end
	end
	if not pcall(DmorphHelper_SetTime, minutes or -1) then
		return false, "DmorphHelper couldn't change the time of day."
	end
	db.time = minutes
	Notify()
	if minutes then
		return true, "Time of day: " .. M.DescribeTime(minutes) .. ". Only you see it."
	end
	return true, "The real time of day again."
end

-- The time you picked (minutes; nil: the real time) and the real time
-- (nil without DmorphHelper v9).
function M.GetTime()
	InitDB()
	local real
	if HasTime() then
		local ok, _, _, r = pcall(DmorphHelper_GetTime)
		if ok then
			real = r
		end
	end
	return db.time, real
end

-- kind: 0 clear, 1 rain, 2 snow, 3 sandstorm, or nil for the server's
-- weather; intensity 0-1 (rain, snow and sandstorm need more than 0).
function M.SetWeather(kind, intensity)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	if not HasWeather() then
		return false, "Changing the weather needs DmorphHelper v8 (this DMorph comes with it). " .. INSTALL_HELPER
	end
	if kind == nil then
		if not pcall(DmorphHelper_ClearWeather) then
			return false, "There's no weather to change outside the world."
		end
		db.weather = nil
		Notify()
		return true, "The server's weather again."
	end
	kind = tonumber(kind)
	if not (kind and kind >= 0 and kind <= 3 and kind == math.floor(kind)) then
		return false, "Weather is 0 (clear), 1 (rain), 2 (snow) or 3 (sandstorm)."
	end
	intensity = tonumber(intensity) or 0.55
	if kind == 0 then
		intensity = 0
	elseif not (intensity >= 0.05 and intensity <= 1) then
		return false, "Weather strength is 5% to 100%."
	end
	intensity = math.floor(intensity * 100 + 0.5) / 100
	if not pcall(DmorphHelper_SetWeather, kind, intensity) then
		return false, "There's no weather to change outside the world."
	end
	db.weather = { kind, intensity }
	Notify()
	return true, "Weather: " .. M.DescribeWeather(kind, intensity) .. ". Only you see it, outdoors."
end

-- The weather you picked (kind, intensity; nil: the server's) and the
-- server's (kind, intensity; nil without DmorphHelper v8).
function M.GetWeather()
	InitDB()
	local serverKind, serverIntensity
	if HasWeather() then
		local ok, _, _, _, k, i = pcall(DmorphHelper_GetWeather)
		if ok then
			serverKind, serverIntensity = k, i
		end
	end
	if db.weather then
		return db.weather[1], db.weather[2], serverKind, serverIntensity
	end
	return nil, nil, serverKind, serverIntensity
end

-- enchantID: an enchant whose glow the slot shows, 0 for no glow, nil for
-- your own.
function M.SetGlow(slot, enchantID, quiet)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	if not GLOW_SLOT[slot] then
		return false, "Glows show on weapons: main hand (16), off hand (17) or ranged (18)."
	end
	if enchantID ~= nil then
		enchantID = ParseID(enchantID)
		if not enchantID or enchantID > 1000000 then
			return false, "Enchant IDs are whole numbers."
		end
	end
	if enchantID and not quiet then
		M.LeaveOwnGear()
	end
	db.glows[slot] = enchantID
	glowPreview[slot] = nil -- picked now: the hover look is over
	WatchHelper()
	Notify()
	if not enchantID then
		return true, SLOT_NAMES[slot] .. ": your own glow."
	end
	return true, SLOT_NAMES[slot] .. ": " .. M.DescribeGlow(enchantID) .. "."
end

M.LOOK_ROWS = { "Skin colour", "Face", "Hair style", "Hair colour", "Facial hair" }

local function RowName(f, gender)
	if f == 5 and gender == 1 then
		return "Features"
	end
	return M.LOOK_ROWS[f]
end
M.LookRowName = RowName

local function NoOptions(race, gender)
	if not race then
		return "Couldn't detect your race, pick one first."
	end
	return "There's no skin, face and hair list for " .. M.DescribeBody(race, gender)
		.. " yet. Close the game and run tools\\update_from_game.ps1, then try again."
end

-- "the face and hair colour"
local function JoinRows(rows, gender)
	local names = {}
	for i = 1, table.getn(rows) do
		table.insert(names, strlower(RowName(rows[i], gender)))
	end
	local n = table.getn(names)
	if n == 1 then
		return names[1]
	end
	return table.concat(names, ", ", 1, n - 1) .. " and " .. names[n]
end

local function PickLook(race, gender, look)
	db.looks[race .. ":" .. gender] = CopyLook(look)
	WatchHelper()
	Notify()
end

-- Your model (race morph or your own) with these five values, made valid for
-- it. Returns ok, message.
function M.SetOwnLook(values)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	local race, gender, o = M.GetLookState()
	if not o then
		return false, NoOptions(race, gender)
	end
	local look = CopyLook(values)
	local changed = ClampLook(o, look)
	PickLook(race, gender, look)
	if table.getn(changed) > 0 then
		return true, M.DescribeBody(race, gender) .. " has no such " .. JoinRows(changed, gender)
			.. ", so the closest one is on."
	end
	return true, "Look set."
end

-- Row f (1-5) of your model's look one value along (step 1 or -1, wrapping).
-- A row whose new value doesn't go with another row (a face is per skin
-- colour, a hair colour per hair style) moves that one to its closest value.
function M.StepOwnLook(f, step)
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	local race, gender, o, current = M.GetLookState()
	if not o then
		return false, NoOptions(race, gender)
	end
	if not current then
		return false, "Couldn't read your look from the game."
	end
	local look = CopyLook(current)
	ClampLook(o, look)
	local values = LookChoices(o, look, f)
	local n = table.getn(values)
	if n < 2 then
		return false, M.DescribeBody(race, gender) .. " has just one " .. strlower(RowName(f, gender)) .. "."
	end
	local pos = 1
	for i = 1, n do
		if values[i] == look[f] then
			pos = i
		end
	end
	pos = math.mod(pos - 1 + step + n, n) + 1
	look[f] = values[pos]
	local changed = ClampLook(o, look)
	PickLook(race, gender, look)
	local message = RowName(f, gender) .. " " .. pos .. " of " .. n
	local _, _, npc = M.LookRow(o, look, f)
	if npc then
		message = message .. " (an NPC-only one)"
	end
	message = message .. "."
	if table.getn(changed) > 0 then
		message = message .. " The " .. JoinRows(changed, gender) .. " changed too: this one doesn't come with the old one."
	end
	return true, message
end

-- A mix for a body your own look doesn't fit (Khijazi, 17 Dec 2026: "mismatched textures" after a race
-- switch): any skin colour, face, hair and facial hair players of that race have. NPC-only and shop
-- values are left out. nil when your look fits, you picked one for that body, or there's no helper.
function M.MixForBody(race, gender)
	local o = M.GetLookOptions(race, gender)
	if not (o and HasHelper()) or db.looks[race .. ":" .. gender] or (race == nativeRace and gender == nativeGender) then
		return nil
	end
	local real = RealLook()
	if not real or table.getn(ClampLook(o, CopyLook(real))) == 0 then
		return nil
	end
	local look = { 0, 0, 0, 0, 0 }
	for f = 1, 5 do
		local all, players = LookChoices(o, look, f), {}
		local npc = OWN_LOOK_NPC[f] and o[OWN_LOOK_NPC[f]]
		for i = 1, table.getn(all) do
			local v = all[i]
			local usable = not (type(npc) == "table" and npc[v]) and not (f == 1 and type(o.shopSkin) == "table" and o.shopSkin[v])
			if usable and f == 1 and table.getn(LookChoices(o, { v }, 2)) == 0 then
				usable = false -- a skin without faces
			end
			if usable then
				table.insert(players, v)
			end
		end
		if table.getn(players) == 0 then
			players = all
		end
		if table.getn(players) > 0 then
			look[f] = players[math.random(table.getn(players))]
		end
	end
	return look
end

-- A random look for your model, from everything its race can wear.
function M.RandomOwnLook()
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	local race, gender, o, current = M.GetLookState()
	if not o then
		return false, NoOptions(race, gender)
	end
	local look = CopyLook(current or { 0, 0, 0, 0, 0 })
	for try = 1, 5 do
		for f = 1, 5 do
			local values = LookChoices(o, look, f)
			if table.getn(values) > 0 then
				look[f] = values[math.random(table.getn(values))]
			end
		end
		if not SameValues(look, current) then
			break
		end
	end
	PickLook(race, gender, look)
	return true, "A random " .. M.DescribeBody(race, gender) .. " look."
end

-- Back to your real skin, face and hair on the model you show.
function M.ResetOwnLook()
	local ok, err = HelperBegin()
	if not ok then
		return false, err
	end
	local race, gender = M.GetBodyRace()
	if race then
		db.looks[race .. ":" .. gender] = nil
	end
	WatchHelper()
	Notify()
	return true, "Your own face, skin and hair."
end

local function ApplySaved()
	if not Begin() then
		return
	end
	if BodyDisplayID() then
		ApplyBody()
	end
	for slot in pairs(db.items) do
		if M.ShownItem(slot) then -- (a slot whose look is put aside shows your own gear already)
			ApplyItem(slot)
		end
	end
	WatchHelper()
	ApplyWeather()
	Notify()
end

-- Turns the outcome of the VanillaHelpers calls into (ok, message).
local function Result(ok, err, message)
	Notify()
	if ok then
		return true, message
	end
	return false, "|cffff5555" .. tostring(err) .. "|r"
end

-- Slots whose look should show now but doesn't, or the other way round (M.ShownItem). -> how many changed.
function M.SyncSlots()
	local changed = 0
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		if (M.ShownItem(slot) ~= nil) ~= (M.itemShown[slot] or false) then
			ApplyItem(slot)
			changed = changed + 1
		end
	end
	return changed
end
-- Your own gear and glows (on), or the look you picked (off), in one click. Race, model, size and extras stay.
function M.GetOwnGear()
	InitDB()
	return db.ownGear or false
end
function M.SetOwnGear(on)
	if not Begin() then
		return false, MissingAPI()
	end
	if on and not next(db.items) and not next(db.glows) then
		return false, "You have no DMorph look on yet: pick a set or a piece first."
	end
	-- Already the look: every piece put aside slot by slot comes back too.
	if not on and not db.ownGear then
		for slot, id in pairs(db.aside) do
			db.items[slot] = id
			ApplyItem(slot)
		end
		db.aside = {}
	end
	db.ownGear = on and true or nil
	M.SyncSlots()
	WatchHelper()
	return Result(true, nil, on and "Your own gear. Your DMorph look is kept: click again to put it back on."
		or "Your DMorph look is back on.")
end
-- Picking something new while your own gear shows: the look comes back on with it.
function M.LeaveOwnGear()
	if db.ownGear then
		db.ownGear = nil
		M.SyncSlots()
	end
end
-- One slot at a time (user, 25 Dec: "needs a quick hide option here we should have full control in this menu"). The
-- piece you had there waits in db.aside, so hiding a slot or showing your own gear in it never loses it.
function M.PutSlot(slot, id, message)
	M.LeaveOwnGear()
	if (db.items[slot] or 0) > 0 then
		db.aside[slot] = db.items[slot]
	end
	db.items[slot] = id
	if id and id > 0 then
		db.aside[slot] = nil
	end
	local ok, err = ApplyItem(slot)
	return Result(ok, err, message)
end
-- The DMorph piece of a slot: worn now, or put aside (nil = none).
function M.SlotLook(slot)
	InitDB()
	local id = db.items[slot]
	return id and id > 0 and id or db.aside[slot]
end
function M.LookSlot(slot)
	if not Begin() then
		return false, MissingAPI()
	end
	local id = M.SlotLook(slot)
	if not id then
		return false, "No DMorph piece picked for this slot yet."
	end
	return M.PutSlot(slot, id, SLOT_NAMES[slot] .. ": your DMorph look.")
end
-- toggle: a hidden slot goes back to what it showed (your piece, else your own gear).
function M.HideSlot(slot, toggle)
	if not Begin() then
		return false, MissingAPI()
	end
	if not M.BARE_SLOTS[slot] then
		return false, "Only armour slots can be made invisible."
	end
	if toggle and db.items[slot] == 0 and not db.ownGear then
		if db.aside[slot] then
			return M.LookSlot(slot)
		end
		return M.PutSlot(slot, nil, SLOT_NAMES[slot] .. ": your own gear.")
	end
	return M.PutSlot(slot, 0, SLOT_NAMES[slot] .. ": hidden.")
end
function M.OwnSlot(slot, toggle)
	if not Begin() then
		return false, MissingAPI()
	end
	if toggle and db.items[slot] == nil and db.aside[slot] then
		return M.LookSlot(slot)
	end
	return M.PutSlot(slot, nil, SLOT_NAMES[slot] .. ": your own gear.")
end

-- Locked slots (user, 25 Dec: "lock in a item when going through sets so it doesnt toggle anymore"): sets, random sets
-- and Birthday suit leave what the slot shows alone. Your own pick for the slot, a loadout and Reset still change it.
function M.IsLocked(slot)
	InitDB()
	return db.locks[slot] or false
end
function M.LockSlot(slot)
	InitDB()
	if not SLOT_NAMES[slot] then
		return false, "Pick a slot first."
	end
	db.locks[slot] = not db.locks[slot] or nil
	Notify()
	if db.locks[slot] then
		return true, SLOT_NAMES[slot] .. ": locked. Sets leave it alone now."
	end
	return true, SLOT_NAMES[slot] .. ": unlocked. Sets can change it again."
end
function M.UnlockSlots()
	InitDB()
	db.locks = {}
	Notify()
	return true, "Every slot is unlocked."
end

-- Whether an empty armour slot stays bare (on) or shows the look anyway (off, as before).
function M.GetBareSlots()
	InitDB()
	return account.bareSlots or false
end
function M.SetBareSlots(on)
	if not Begin() then
		return false, MissingAPI()
	end
	account.bareSlots = on and true or nil
	M.SyncSlots()
	return Result(true, nil, on and "Looks come off with the item: an empty armour slot shows bare until you put something on."
		or "Looks stay on: an empty armour slot still shows its look.")
end

-- Actions: each returns ok, message -----------------------------------------

function M.ResetModel()
	if not Begin() then
		return false, MissingAPI()
	end
	db.display, db.race, db.gender = nil, nil, 0
	db.looks = {}
	local ok, err = ApplyBody()
	WatchHelper()
	return Result(ok, err, "Model reset.")
end

function M.ResetAll()
	if not Begin() then
		return false, MissingAPI()
	end
	db.display, db.race, db.gender = nil, nil, 0
	db.looks, db.glows, db.scale, db.shot = {}, {}, nil, nil
	local ok, err = ApplyBody()
	WatchHelper()
	db.mount, db.mountSkins = nil, {}
	StopSkin()
	db.ownGear, db.aside, db.locks = nil, {}, {}
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		db.items[slot] = nil
		local slotOK, slotErr = ApplyItem(slot)
		if ok and not slotOK then
			ok, err = slotOK, slotErr
		end
	end
	M.ForgetWeaponLooks()
	return Result(ok, err, "Model and items reset.")
end

function M.SetDisplay(displayID)
	if not Begin() then
		return false, MissingAPI()
	end
	displayID = ParseID(displayID)
	if not displayID then
		return false, "Display IDs are whole numbers."
	end
	if displayID == 0 then
		return M.ResetModel()
	end
	if M.IsCrashModel(displayID) then
		return false, "Look " .. displayID .. " crashes the game (broken model), so DMorph won't wear it."
	end
	db.display, db.race, db.gender = displayID, nil, 0
	local ok, err = ApplyBody()
	return Result(ok, err, "Morphed into " .. M.DescribeDisplay(displayID) .. ".")
end

-- The race and gender your model shows now, morphed or your own.
function M.GetBodyRace()
	InitDB()
	if db.race then
		return db.race, db.gender
	end
	return nativeRace, nativeGender or 0
end

-- gender is 0 or 1; anything else keeps the current gender.
function M.SetRace(race, gender)
	if not Begin() then
		return false, MissingAPI()
	end
	if not RACES[race] then
		return false, "Unknown race. Races: " .. RaceList()
	end
	if gender ~= 0 and gender ~= 1 then
		local _
		_, gender = M.GetBodyRace()
	end
	if race == nativeRace and gender == nativeGender then
		db.display, db.race, db.gender = nil, nil, 0
	else
		db.display, db.race, db.gender = nil, race, gender
	end
	local mix = M.MixForBody(race, gender)
	if mix then
		db.looks[race .. ":" .. gender] = mix
	end
	local ok, err = ApplyBody()
	if mix then
		WatchHelper()
		return Result(ok, err, "Race: " .. M.DescribeBody(race, gender) .. ". Your own look doesn't fit it, so a random one is on.")
	end
	return Result(ok, err, "Race: " .. M.DescribeBody(race, gender) .. ".")
end

function M.ToggleGender()
	if not Begin() then
		return false, MissingAPI()
	end
	local race, gender = M.GetBodyRace()
	if not race then
		return false, "Couldn't detect your race, pick one first."
	end
	return M.SetRace(race, 1 - gender)
end

-- itemID 0 resets the slot. quiet (a trigger changing weapons): your own gear stays on if it is.
function M.SetItem(slot, itemID, quiet)
	if not Begin() then
		return false, MissingAPI()
	end
	if not SLOT_NAMES[slot] then
		return false, "Neck, rings and trinkets don't show on your model. Slots: " .. SlotList()
	end
	itemID = ParseID(itemID)
	if not itemID then
		return false, "Item IDs are whole numbers."
	end
	if itemID == 0 then
		itemID = nil
	end
	if itemID and not quiet then
		M.LeaveOwnGear()
	end
	-- Back to your own gear: the piece waits in db.aside; a new piece takes its place.
	db.aside[slot] = not itemID and (db.items[slot] or 0) > 0 and db.items[slot] or (not itemID and db.aside[slot]) or nil
	db.items[slot] = itemID
	local ok, err = ApplyItem(slot)
	if itemID then
		return Result(ok, err, SLOT_NAMES[slot] .. ": " .. M.DescribeItem(itemID, slot) .. ".")
	end
	return Result(ok, err, SLOT_NAMES[slot] .. " reset.")
end

-- Shows nothing in an armour slot (item 0, as under a set with your own gear
-- hidden): the slot is invisible on your character. SetItem(slot, 0) resets it.
function M.HideItem(slot)
	if not Begin() then
		return false, MissingAPI()
	end
	if not SLOT_NAMES[slot] or slot == 16 or slot == 17 or slot == 18 then
		return false, "Only armour slots can be made invisible."
	end
	M.LeaveOwnGear()
	db.aside[slot] = (db.items[slot] or 0) > 0 and db.items[slot] or db.aside[slot]
	db.items[slot] = 0
	local ok, err = ApplyItem(slot)
	return Result(ok, err, SLOT_NAMES[slot] .. ": invisible.")
end

-- How a morphed weapon is held (main hand 16, off hand 17): "one" (one-hand
-- stance, sheathed at your side), "two" (two-hand stance, on your back) or
-- nil (as the weapon is).
M.WEAPON_STYLES = { { key = nil, text = "Hold: as it is" }, { key = "one", text = "Hold: one-hand" }, { key = "two", text = "Hold: two-hand" } }
function M.GetWeaponStyle(slot)
	InitDB()
	return db.weaponStyle[slot]
end
function M.SetWeaponStyle(slot, style)
	if not Begin() then
		return false, MissingAPI()
	end
	if slot ~= 16 and slot ~= 17 then
		return false, "Only the main hand and off hand can be held another way."
	end
	if style ~= nil and style ~= "one" and style ~= "two" then
		return false, "Hold as: one, two or nothing (as the weapon is)."
	end
	if style and not HasVirtualItems() then
		return false, "Holding a weapon another way needs DmorphHelper. " .. INSTALL_HELPER
	end
	db.weaponStyle[slot] = style
	local text = style == "one" and "one-hand (sheathed at your side)" or style == "two" and "two-hand (on your back)"
		or "as the weapon is"
	if not db.items[slot] or db.items[slot] == 0 then
		return true, SLOT_NAMES[slot] .. ": held " .. text .. " once you morph a weapon there."
	end
	local ok, err = ApplyItem(slot)
	if ok and err then
		return Result(true, nil, err) -- held as it is, and why
	end
	return Result(ok, err, SLOT_NAMES[slot] .. ": held " .. text .. ".")
end

-- Where a morphed weapon is sheathed (main hand 16, off hand 17): "back",
-- "side" or nil (as the weapon is). Needs DmorphHelper v17.
M.WEAPON_SHEATHS = { { key = nil, text = "Sheathe: as it is" }, { key = "back", text = "Sheathe: back" }, { key = "side", text = "Sheathe: side" } }
function M.GetWeaponSheath(slot)
	InitDB()
	return db.weaponSheath[slot]
end
function M.SetWeaponSheath(slot, sheath)
	if not Begin() then
		return false, MissingAPI()
	end
	if slot ~= 16 and slot ~= 17 then
		return false, "Only the main hand and off hand can be sheathed another way."
	end
	if sheath ~= nil and sheath ~= "back" and sheath ~= "side" then
		return false, "Sheathe on: back, side or nothing (as the weapon is)."
	end
	if sheath and not CanSheathe() then
		return false, "Choosing where a weapon is sheathed needs DmorphHelper v17. " .. INSTALL_HELPER
	end
	db.weaponSheath[slot] = sheath
	local text = sheath == "back" and "on your back" or sheath == "side" and "at your side" or "as the weapon is"
	if not db.items[slot] or db.items[slot] == 0 then
		return true, SLOT_NAMES[slot] .. ": sheathed " .. text .. " once you morph a weapon there."
	end
	local ok, err = ApplyItem(slot)
	if ok and err then
		return Result(true, nil, err)
	end
	return Result(ok, err, SLOT_NAMES[slot] .. ": sheathed " .. text .. ".")
end

-- How your morphed weapons are held and sheathed, for sharing: slot ->
-- { style, sheath } for the hands that have a morphed weapon and a way.
function M.GetSharedWeapons()
	InitDB()
	local out = {}
	for _, slot in ipairs({ 16, 17 }) do
		local item = M.ShownItem(slot)
		local style, sheath = db.weaponStyle[slot], db.weaponSheath[slot]
		if item and item > 0 and (style or sheath) then
			out[slot] = { style, sheath }
		end
	end
	return out
end

-- Birthday suit (user, 18 Oct): every armour slot shows nothing, to build a look
-- up from bare skin; weapons keep what they show. Use my own gear / Reset brings it back.
function M.BirthdaySuit()
	if not Begin() then
		return false, MissingAPI()
	end
	M.LeaveOwnGear()
	local ok, err = true, nil
	for i = 1, table.getn(M.SLUTMOG_SLOTS) do
		local slot = M.SLUTMOG_SLOTS[i]
		if db.items[slot] ~= 0 and not db.locks[slot] then
			db.aside[slot] = db.items[slot] or db.aside[slot]
			db.items[slot] = 0
			local slotOK, slotErr = ApplyItem(slot)
			if ok and not slotOK then
				ok, err = slotOK, slotErr
			end
		end
	end
	return Result(ok, err, "Birthday suit: every armour slot shows nothing. Pick pieces to build up from here.")
end

-- Gives your mount a skin: any creature model, shown whenever you ride. real
-- (a display ID from GetRiddenMounts) sets it for that mount only, else for
-- all your mounts. displayID 0 takes the skin off.
function M.SetMountSkin(displayID, real)
	if not Begin() then
		return false, MissingAPI()
	end
	if not HasMountAPI() then
		return false, "This VanillaHelpers can't morph mounts: update it to v1.1.0 or newer."
	end
	displayID = ParseID(displayID)
	if not displayID then
		return false, "Display IDs are whole numbers."
	end
	if displayID == 0 then
		displayID = nil
	end
	if M.IsCrashModel(displayID) then
		return false, "Look " .. displayID .. " crashes the game (broken model), so DMorph won't use it."
	end
	local target = "all your mounts"
	if real then
		db.mountSkins[real] = displayID
		target = M.DescribeDisplay(real)
	else
		db.mount = displayID
	end
	WatchMount()
	Notify()
	if not displayID then
		return true, "Skin for " .. target .. " removed."
	end
	local when = " It shows when you mount."
	if watch.active then
		when = ""
	end
	return true, "Skin for " .. target .. ": " .. M.DescribeDisplay(displayID) .. "." .. when
end

-- The skin for all your mounts (.mount, favourites).
function M.SetMount(displayID)
	return M.SetMountSkin(displayID)
end

-- Your own gear under sets: by default the armour slots a set has no piece
-- for show nothing (item 0), so your real gear doesn't show through (user,
-- 14 Oct: their pink robe looked like "a purple filler" under 5-piece sets).
-- DmorphOctoAccount.setsKeepOwnGear keeps your own gear there instead.
local HIDE_UNDER_SETS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 15, 19 }

function M.GetHideGearUnderSets()
	InitDB()
	return not account.setsKeepOwnGear
end

function M.SetHideGearUnderSets(on)
	InitDB()
	account.setsKeepOwnGear = not on or nil
	if on then
		return true, "Sets hide your own gear in the slots they have no piece for (from the next set you wear)."
	end
	return true, "Sets keep your own gear in the slots they have no piece for (from the next set you wear)."
end

-- Puts on every piece of set `index` (its position in GetSetCatalog) whose
-- slot is known. A piece of any set (the last one worn, or one picked on its
-- own) in a slot this set has no piece for comes off first, so sets don't mix
-- (user, 13 Oct: the last set's helmet stayed on); other items stay. With
-- M.GetHideGearUnderSets (the default), armour slots the set has no piece for
-- and that show your own gear then show nothing.
function M.WearSet(index)
	if not Begin() then
		return false, MissingAPI()
	end
	local catalog = M.GetSetCatalog()
	local pieces = catalog.pieces[index]
	if not pieces then
		return false, "Pick a set in the list first."
	end
	local used, slotOf, worn, unknown = {}, {}, 0, 0
	for i = 1, table.getn(pieces) do
		local slots = M.GetItemSlots(pieces[i])
		if slots then
			-- A second one-hand weapon goes in the off hand.
			for k = 1, table.getn(slots) do
				if not used[slots[k]] then
					used[slots[k]], slotOf[i] = true, slots[k]
					break
				end
			end
		else
			unknown = unknown + 1
		end
	end
	-- The look the set makes, worked out for every slot first; then only the
	-- slots that differ change (each change reloads your model, and clicking
	-- a set again used to put its hidden slots back and hide them again, so
	-- pieces seemed to toggle at random: user, 15 Oct). With your own gear
	-- hidden (the default) every armour slot the set has no piece for shows
	-- nothing, also an item picked on its own: a set shows only its pieces.
	-- Shown: set pieces and slots a set hid are cleared, other items stay.
	-- Weapons the set has no piece for keep what they show.
	local target = {}
	for i = 1, table.getn(SLOT_ORDER) do
		target[SLOT_ORDER[i]] = db.items[SLOT_ORDER[i]]
	end
	for i = 1, table.getn(pieces) do
		if slotOf[i] then
			worn = worn + 1
			if not db.locks[slotOf[i]] then
				target[slotOf[i]] = pieces[i]
			end
		end
	end
	local hide, hidden = not account.setsKeepOwnGear, 0
	if worn > 0 then
		local armour = {}
		for i = 1, table.getn(HIDE_UNDER_SETS) do
			armour[HIDE_UNDER_SETS[i]] = true
		end
		for i = 1, table.getn(SLOT_ORDER) do
			local slot = SLOT_ORDER[i]
			local current = db.items[slot]
			if not used[slot] and not db.locks[slot] then
				if hide and armour[slot] then
					target[slot] = 0
					hidden = hidden + 1
				elseif current and (current == 0 or Find.IsPiece(current)) then
					target[slot] = nil -- (0 = a slot the last set hid)
				end
			end
		end
	end
	local ok, err, changed = true, nil, 0
	if worn > 0 then
		M.LeaveOwnGear()
		for i = 1, table.getn(SLOT_ORDER) do
			local slot = SLOT_ORDER[i]
			if target[slot] ~= db.items[slot] then
				db.items[slot], db.aside[slot] = target[slot], nil
				changed = changed + 1
				local slotOK, slotErr = ApplyItem(slot)
				if ok and not slotOK then
					ok, err = slotOK, slotErr
				end
			end
		end
		-- Already wearing it: its slots are drawn again (v26: one slot at a time, no pop).
		if changed == 0 and HasHelper() and not M.RedrawItems() and type(DmorphHelper_Rebuild) == "function" then
			pcall(DmorphHelper_Rebuild, "player", "set worn again")
		end
	end
	local later = ""
	if unknown > 0 then
		later = " " .. unknown .. " more still being looked up: try again in a minute."
	end
	if worn == 0 then
		Notify()
		return false, "None of " .. catalog.names[index] .. "'s pieces are known yet." .. later
	end
	local count = worn .. " pieces"
	if worn == 1 then
		count = "1 piece"
	end
	if hidden > 0 then
		count = count .. ", your own gear hidden in " .. hidden .. " slots"
	end
	local kept = 0
	for _ in pairs(db.locks) do
		kept = kept + 1
	end
	if kept > 0 then
		later = " Locked slots kept: " .. kept .. "." .. later
	end
	return Result(ok, err, "Wearing " .. catalog.names[index] .. " (" .. count .. ")." .. later)
end

-- Favourites ----------------------------------------------------------------

-- Models and mounts kept at hand, shared by all your characters: a list of
-- { id = displayID, mount = true or nil }, oldest first.
function M.GetFavourites()
	InitDB()
	return account.favourites
end

local function FindFavourite(displayID, mount)
	local list = account.favourites
	for i = 1, table.getn(list) do
		if list[i].id == displayID and list[i].mount == mount then
			return i
		end
	end
end

function M.IsFavourite(displayID, mount)
	InitDB()
	return FindFavourite(displayID, mount and true or nil) ~= nil
end

-- Adds the model (or, with mount set, the mount) to the favourites, or takes
-- it off if it's there already.
function M.ToggleFavourite(displayID, mount)
	InitDB()
	displayID = ParseID(displayID)
	if not displayID or displayID == 0 then
		return false, "Pick a model first."
	end
	mount = mount and true or nil
	local what = "favourite models"
	if mount then
		what = "favourite mounts"
	end
	local index = FindFavourite(displayID, mount)
	if index then
		table.remove(account.favourites, index)
		return true, "Removed " .. M.DescribeDisplay(displayID) .. " from your " .. what .. "."
	end
	table.insert(account.favourites, { id = displayID, mount = mount })
	return true, "Added " .. M.DescribeDisplay(displayID) .. " to your " .. what .. "."
end

-- 25 Dec (user: "fast options to add to favorite lists!"): one call for every kind. kind "model" / "mount" (display ID),
-- "set" (name), "item" (ID, with its slot), "extra" (spell).
function M.IsFav(kind, key)
	InitDB()
	if kind == "model" or kind == "mount" then
		return M.IsFavourite(key, kind == "mount")
	end
	return account.favGear[kind][key] ~= nil
end
function M.ToggleFav(kind, key, slot)
	InitDB()
	if kind == "model" or kind == "mount" then
		return M.ToggleFavourite(key, kind == "mount")
	end
	local list = account.favGear[kind]
	local name = kind == "set" and key or kind == "item" and M.DescribeItem(key, slot) or M.DescribeExtra(key)
	if list[key] then
		list[key] = nil
		return true, "Removed " .. name .. " from your favourites."
	end
	list[key] = kind == "item" and slot or true
	return true, "Added " .. name .. " to your favourites."
end
-- Every favourite set, item and extra this PC has: { kind, id, name, index (set) or slot (item) }.
function M.GetFavGear()
	InitDB()
	local out = {}
	if next(account.favGear.set) then
		local catalog, seen = M.GetSetCatalog(), {}
		for i = 1, catalog.count do
			local name = catalog.names[i]
			if account.favGear.set[name] and not seen[name] then
				seen[name] = true
				table.insert(out, { kind = "set", id = name, name = name, index = i })
			end
		end
	end
	for id, slot in pairs(account.favGear.item) do
		local catalog = M.GetItemCatalog(slot)
		local index = catalog.byID and catalog.byID[id]
		table.insert(out, { kind = "item", id = id, slot = slot, name = index and catalog.names[index] or ("Item " .. id) })
	end
	for spell in pairs(account.favGear.extra) do
		table.insert(out, { kind = "extra", id = spell, name = M.DescribeExtra(spell) })
	end
	return out
end

-- Wardrobe ------------------------------------------------------------------

function M.GetOutfitNames()
	InitDB()
	local names = {}
	for name in pairs(account.outfits) do
		table.insert(names, name)
	end
	table.sort(names, function(a, b)
		return strlower(a) < strlower(b)
	end)
	return names
end

function M.GetOutfit(name)
	InitDB()
	return account.outfits[name]
end

-- The saved name matching text, ignoring case.
function M.FindOutfit(text)
	InitDB()
	text = strlower(Trim(text))
	for name in pairs(account.outfits) do
		if strlower(name) == text then
			return name
		end
	end
end

function M.SaveOutfit(name)
	InitDB()
	name = Trim(name)
	if name == "" then
		return false, "Type a name for the outfit first."
	end
	local replaced = account.outfits[name] ~= nil
	local icon = replaced and account.outfits[name].icon
	account.outfits[name] = CopyOutfit(db)
	account.outfits[name].icon = icon -- saving again keeps its action bar icon
	Notify()
	if replaced then
		return true, "Updated outfit \"" .. name .. "\"."
	end
	return true, "Saved outfit \"" .. name .. "\"."
end

-- Puts on the whole outfit: slots it doesn't morph go back to your own gear.
function M.LoadOutfit(name)
	if not Begin() then
		return false, MissingAPI()
	end
	local outfit = account.outfits[name]
	if not outfit then
		return false, "There is no outfit called \"" .. tostring(name) .. "\"."
	end
	return M.WearOutfitTable(outfit, "Loaded outfit \"" .. name .. "\".")
end

-- What you have on now, as an outfit table (Party tricks and Triggers put it
-- back afterwards with WearOutfitTable).
function M.SnapshotLook()
	InitDB()
	local copy = CopyOutfit(db)
	copy.ownGear = db.ownGear -- put back as it was: with your own gear showing, if it did
	return copy
end

-- Puts on an outfit table (a saved outfit or a snapshot).
function M.WearOutfitTable(outfit, message)
	if not Begin() then
		return false, MissingAPI()
	end
	db.ownGear = outfit.ownGear and true or nil
	db.display, db.race, db.gender = outfit.display, outfit.race, outfit.gender
	if db.race == nativeRace and db.gender == nativeGender then
		db.race, db.gender = nil, 0
	end
	local ok, err = ApplyBody()
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		db.items[slot], db.aside[slot] = outfit.items[slot], nil
		local slotOK, slotErr = ApplyItem(slot)
		if ok and not slotOK then
			ok, err = slotOK, slotErr
		end
	end
	db.mount = outfit.mount
	db.shot = outfit.shot
	db.extra = {}
	for i = 1, table.getn(outfit.extra or {}) do
		db.extra[i] = outfit.extra[i]
	end
	-- The outfit's glows, and its look for its body (else your own).
	db.glows = {}
	for slot, enchantID in pairs(outfit.glows) do
		db.glows[slot] = enchantID
	end
	local race, gender = M.GetBodyRace()
	if race then
		db.looks[race .. ":" .. gender] = nil
	end
	local look = outfit.look
	if look and look.race == race and look.gender == gender then
		db.looks[race .. ":" .. gender] = ValidLook(look)
	end
	WatchHelper()
	return Result(ok, err, message or "Put on.")
end

function M.DeleteOutfit(name)
	InitDB()
	if not account.outfits[name] then
		return false, "There is no outfit called \"" .. tostring(name) .. "\"."
	end
	account.outfits[name] = nil
	-- Its action bar button would only say "no outfit" now.
	local index = M.FindOutfitMacro(name)
	if index and DeleteMacro then
		pcall(DeleteMacro, index)
	end
	Notify()
	return true, "Deleted outfit \"" .. name .. "\"."
end

-- Outfits on action bars (user, 15 Dec 2026: "drag and drop a loadout onto
-- your action bars ... choose an icon and simply drag it"). Dragging an outfit
-- picks up a game macro "/dmorph outfit <name>" with the outfit's icon, so it
-- sits on any bar and can be copied into your own macros. One macro per
-- outfit, found again by its text; account-wide like the outfits.
do
M.OUTFIT_ICON = "Interface\\Icons\\INV_Chest_Cloth_17"
local MACRO_SLOTS = 18 -- 18 account + 18 character macros in 1.12

function M.OutfitMacroText(name)
	return "/dmorph outfit " .. name
end

function M.GetOutfitIcon(name)
	InitDB()
	local outfit = account.outfits[name or ""]
	return outfit and outfit.icon or M.OUTFIT_ICON
end

-- The macro icons the game offers, as paths (cached; the list never changes).
local macroIcons
function M.GetMacroIcons()
	if not macroIcons then
		macroIcons = {}
		local count = GetNumMacroIcons and GetNumMacroIcons() or 0
		for i = 1, count do
			local texture = GetMacroIconInfo(i)
			if texture then
				table.insert(macroIcons, texture)
			end
		end
	end
	return macroIcons
end

-- 1.12's CreateMacro wants the icon's number, not its path.
local function MacroIconIndex(texture)
	local icons = M.GetMacroIcons()
	texture = strlower(texture or "")
	for i = 1, table.getn(icons) do
		if strlower(icons[i]) == texture then
			return i
		end
	end
	return 1
end

-- (4.3.1) OctoWoW's client takes the icon as its file name ("INV_Chest_Cloth_17", what its own macro
-- window passes); the number above made an icon "1" = a blank button (user, 15 Dec 2026: "when u put on
-- bars there is no icons"). The name first; a client that wants the number still gets it.
local function IconName(texture)
	local name = string.gsub(texture or "", "^[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee]\\[Ii][Cc][Oo][Nn][Ss]\\", "")
	return name
end
local function IconIsRight(index, texture)
	local _, now = GetMacroInfo(index)
	now = strlower(now or "")
	local want = strlower(IconName(texture))
	return want ~= "" and strlen(now) >= strlen(want) and strsub(now, -strlen(want)) == want
end
local function FixMacroIcon(index, texture)
	if not (index and EditMacro) or IconIsRight(index, texture) then
		return
	end
	pcall(EditMacro, index, nil, IconName(texture))
	if not IconIsRight(index, texture) then
		pcall(EditMacro, index, nil, MacroIconIndex(texture))
	end
end
M.FixMacroIcon = FixMacroIcon

function M.FindOutfitMacro(name)
	if not GetMacroInfo or not name then
		return nil
	end
	local text = strlower(M.OutfitMacroText(name))
	for index = 1, 2 * MACRO_SLOTS do
		local _, _, body = GetMacroInfo(index)
		if body and strlower(Trim(body)) == text then
			return index
		end
	end
end

-- The outfit's macro, made or brought up to date. Returns its index, or nil
-- and why not.
function M.OutfitMacro(name)
	InitDB()
	if not account.outfits[name or ""] then
		return nil, "There is no outfit called \"" .. tostring(name) .. "\"."
	end
	if not (CreateMacro and EditMacro and GetMacroInfo and PickupMacro) then
		return nil, "This game has no macros to put on an action bar."
	end
	local index = M.FindOutfitMacro(name)
	if index then
		FixMacroIcon(index, M.GetOutfitIcon(name)) -- also mends a blank one from before 4.3.2
		return M.FindOutfitMacro(name)
	end
	local accountCount, characterCount = 0, 0
	if GetNumMacros then
		accountCount, characterCount = GetNumMacros()
	end
	local perCharacter
	if (accountCount or 0) >= MACRO_SLOTS then
		if (characterCount or 0) >= MACRO_SLOTS then
			return nil, "Your macro slots are full (18 + 18): delete a macro first (Esc > Macros)."
		end
		perCharacter = 1
	end
	pcall(CreateMacro, strsub(name, 1, 16), IconName(M.GetOutfitIcon(name)), M.OutfitMacroText(name), 1, perCharacter)
	index = M.FindOutfitMacro(name)
	if not index then
		return nil, "The game would not make the macro."
	end
	FixMacroIcon(index, M.GetOutfitIcon(name))
	return index
end

-- Any DMorph command as a macro on the cursor (Party tricks, Stop/Undo), found again by its
-- text so dragging twice never makes a second one. Returns ok, message.
function M.PickupCommandMacro(title, text, iconPath)
	if not (CreateMacro and GetMacroInfo and PickupMacro) then
		return false, "This game has no macros to put on an action bar."
	end
	local want = strlower(text)
	local function Find()
		for index = 1, 2 * MACRO_SLOTS do
			local _, _, body = GetMacroInfo(index)
			if body and strlower(Trim(body)) == want then
				return index
			end
		end
	end
	local index = Find()
	if not index then
		local accountCount, characterCount = 0, 0
		if GetNumMacros then
			accountCount, characterCount = GetNumMacros()
		end
		local perCharacter
		if (accountCount or 0) >= MACRO_SLOTS then
			if (characterCount or 0) >= MACRO_SLOTS then
				return false, "Your macro slots are full (18 + 18): delete a macro first (Esc > Macros)."
			end
			perCharacter = 1
		end
		pcall(CreateMacro, strsub(title, 1, 16), IconName(iconPath), text, 1, perCharacter)
		index = Find()
		if not index then
			return false, "The game would not make the macro."
		end
	end
	FixMacroIcon(index, iconPath)
	PickupMacro(index)
	return true, "Drop \"" .. title .. "\" on an action bar (macro \"" .. text .. "\")."
end

-- Puts the outfit's button on the cursor, to drop on an action bar.
function M.PickupOutfit(name)
	local index, err = M.OutfitMacro(name)
	if not index then
		return false, err
	end
	PickupMacro(index)
	return true, "Drop \"" .. name .. "\" on an action bar. It's also a macro now (\"" .. M.OutfitMacroText(name) .. "\")."
end

-- A new icon; a macro made before takes it too, so bar buttons change with it.
function M.SetOutfitIcon(name, texture)
	InitDB()
	local outfit = account.outfits[name or ""]
	if not outfit then
		return false, "Pick an outfit in the list first."
	end
	outfit.icon = texture
	local index = M.FindOutfitMacro(name)
	FixMacroIcon(index, texture)
	return true, "New icon for \"" .. name .. "\". Drag the icon onto an action bar."
end
end -- do (outfit macros: no locals at file level, it is at the 200 cap)

-- Chat commands -------------------------------------------------------------

local function ShowHelp()
	Print("v" .. VERSION .. " - /dmorph opens the morph window. Chat commands:")
	Print(".morph <displayID> - morph into any model (.morph 0 resets)")
	Print(".race <1-10> - " .. RaceList())
	Print(".gender - swap the gender of your race or race morph")
	Print(".item <slot> <itemID or item link> - morph a visible item (itemID 0 resets the slot). Slots: " .. SlotList())
	Print(".demorph - reset your model (DMorph's F5); .demorph all - reset model and items (F10)")
	Print(".outfit [name] - list or put on saved outfits; .outfit save <name>; .outfit delete <name>")
	Print(".trick <name> - a party trick (model, race, outfit, set, mount, face, glow, chaos, copy, disco, wobble, timelapse, weather); .trick stop; .trick undo")
	Print(".target <model name or ID>|me|random|reset|all - morph your target: players, NPCs, enemies, bosses (DmorphHelper v39; others with DMorph see it)")
	Print(".mount <displayID> - morph your mount (.mount 0 resets)")
	Print(".scale <size> - your size, e.g. .scale 0.5 or .scale 2 (.scale 0 resets; needs DmorphHelper)")
	Print(".weather <clear/rain/snow/sandstorm> [light/heavy/5-100%] - the weather on your screen (.weather off: the server's; needs DmorphHelper)")
	Print(".time <hh:mm or dawn/noon/dusk/night> - the time of day on your screen (.time off: the real one; needs DmorphHelper)")
	Print(".glow <mainhand/offhand/ranged> <enchantID> - a weapon's enchant glow (0 none, own your own); needs DmorphHelper.dll")
	Print("/dmorph follow on|off|forget - weapons follow your gear: each real weapon keeps its own morph and glow")
	Print("/dmorph motion - WotLK missile flight (arcs, spirals, boomerangs) for a missile model: /dmorph motion list")
	Print(".share on/off - whether other DMorph users see your morph; .share others on/off - whether you see theirs")
	Print(".dmorph status - show what is morphed; .dmorph check - is everything DMorph needs running, and how to fix it. Keys: Key Bindings > DMorph.")
	if not HasMorphAPI() then
		Print(MissingAPI())
	end
end

local function ShowStatus()
	if not HasMorphAPI() then
		Print(MissingAPI())
	elseif type(VANILLAHELPERS_VERSION) == "number" then
		Print("VanillaHelpers v" .. VersionText(VANILLAHELPERS_VERSION) .. " is loaded.")
	end
	local helperVersion = M.GetHelperVersion()
	if helperVersion and helperVersion < HELPER_VERSION then
		Print("DmorphHelper v" .. helperVersion .. " is loaded, an older one: this DMorph comes with v" .. HELPER_VERSION .. ". "
			.. INSTALL_HELPER)
	elseif helperVersion then
		Print("DmorphHelper v" .. helperVersion .. " is loaded: weapon glows, size and real skin, face and hair work.")
	else
		Print("DmorphHelper.dll is not loaded: weapon glows and real skin, face and hair changes need it. " .. INSTALL_HELPER)
	end
	if nativeRace then
		Print("Your character: " .. M.DescribeBody(nativeRace, nativeGender) .. ".")
	end
	if db.display then
		Print("Model: " .. M.DescribeDisplay(db.display) .. ".")
	elseif db.race then
		Print("Model: " .. M.DescribeBody(db.race, db.gender) .. ".")
	else
		Print("Model: not morphed.")
	end
	if db.ownGear then
		Print("Your own gear shows; the look below is put aside (/dmorph gear puts it back on).")
	end
	local list = ""
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		if db.items[slot] then
			list = list .. ", " .. SLOT_NAMES[slot] .. " " .. M.DescribeItem(db.items[slot], slot)
		end
	end
	if list == "" then
		Print("Items: not morphed.")
	else
		Print("Items: " .. strsub(list, 3) .. ".")
	end
	for i = 1, table.getn(M.GLOW_SLOTS) do
		local slot = M.GLOW_SLOTS[i]
		if db.glows[slot] then
			Print("Glow, " .. strlower(SLOT_NAMES[slot]) .. ": " .. M.DescribeGlow(db.glows[slot]) .. ".")
		end
	end
	local bodies = {}
	for key in pairs(db.looks) do
		local _, _, race, gender = strfind(key, "^(%d+):(%d)$")
		table.insert(bodies, M.DescribeBody(tonumber(race), tonumber(gender)))
	end
	if table.getn(bodies) > 0 then
		table.sort(bodies)
		Print("Own face, skin and hair picked for: " .. table.concat(bodies, ", ") .. ".")
	end
	if db.mount then
		Print("Mount skin: " .. M.DescribeDisplay(db.mount) .. ".")
	end
	if db.scale then
		Print(format("Size: %d%%.", math.floor(db.scale * 100 + 0.5)))
	end
	if db.weather then
		Print("Weather: " .. M.DescribeWeather(db.weather[1], db.weather[2]) .. ".")
	end
	if db.time then
		Print("Time of day: " .. M.DescribeTime(db.time) .. ".")
	end
	local repaired = {}
	for i = 1, table.getn(SLOT_ORDER) do
		local slot = SLOT_ORDER[i]
		if itemCheck.count[slot] then
			table.insert(repaired, SLOT_NAMES[slot] .. " " .. itemCheck.count[slot])
		end
	end
	if not itemCheck.on then
		Print("Item check: off (/dmorph itemcheck on).")
	elseif table.getn(repaired) > 0 then
		Print("Item morphs the game switched back and DMorph put back this session: " .. table.concat(repaired, ", ") .. ".")
	end
	if raceRepairs > 0 then
		Print("Race byte left on the wrong race and put right this session: " .. raceRepairs .. " times.")
	end
	for real, skin in pairs(db.mountSkins) do
		Print("Skin for " .. M.DescribeDisplay(real) .. ": " .. M.DescribeDisplay(skin) .. ".")
	end
end

local commands = {}
-- Other files (Share.lua) add their own chat commands here.
M.commands = commands
-- (4.5.0) .lang <auto|enUS|deDE|frFR|esES|ruRU|koKR|zhCN|zhTW> (Locale.lua)
commands.lang = function(args)
	if not args[1] then
		return Print("Language: " .. DmorphOcto_L.NameOf(DmorphOcto_L.GetSetting())
			.. ". /dmorph lang auto, enUS, deDE, frFR, esES, ruRU, koKR, zhCN or zhTW.")
	end
	Report(DmorphOcto_L.Set(args[1]))
end
commands.language = commands.lang

function commands.morph(args)
	local displayID = ParseID(args[1] or "0")
	if not displayID then
		return Print("Usage: .morph <displayID>  (.morph 0 resets)")
	end
	Report(M.SetDisplay(displayID))
end

function commands.race(args)
	local word = strlower(args[1] or "")
	local race = RACE_ALIASES[word] or ParseID(word)
	if word == "draenei" and not RACES[11] then
		return Print("Draenei need the race pack and DmorphHelper v33. Races: " .. RaceList())
	end
	if not race or not RACES[race] then
		return Print("Usage: .race <1-10>  (" .. RaceList() .. ")")
	end
	Report(M.SetRace(race))
end

function commands.gender()
	Report(M.ToggleGender())
end

function commands.item(args, line)
	local word = strlower(args[1] or "")
	local slot = SLOT_ALIASES[word] or ParseID(word)
	if not slot or slot < 1 or slot > 19 then
		return Print("Usage: .item <slot> <itemID>  (slots: " .. SlotList() .. ")")
	end
	-- Accept a shift-clicked item link as well as a plain ID.
	local _, _, linkID = strfind(line, "item:(%d+)")
	local itemID = ParseID(linkID or args[2] or "0")
	if not itemID then
		return Print("Usage: .item <slot> <itemID>  (itemID 0 resets the slot)")
	end
	Report(M.SetItem(slot, itemID))
end

function commands.mount(args)
	local displayID = ParseID(args[1] or "0")
	if not displayID then
		return Print("Usage: .mount <displayID>  (.mount 0 resets)")
	end
	Report(M.SetMount(displayID))
end

-- .glow mainhand 1900, .glow offhand 0 (no glow), .glow ranged own.
function commands.glow(args)
	local word = strlower(args[1] or "")
	local slot = SLOT_ALIASES[word] or ({ mh = 16, oh = 17 })[word] or ParseID(word)
	local value = strlower(args[2] or "")
	local enchantID = ParseID(value)
	if not (slot and GLOW_SLOT[slot]) or not (enchantID or value == "own") then
		return Print("Usage: .glow <mainhand/offhand/ranged> <enchantID>  (0 for no glow, own for your own)")
	end
	Report(M.SetGlow(slot, enchantID))
end
commands.enchant = commands.glow

function commands.scale(args)
	local word = strlower(args[1] or "")
	if word == "" or word == "0" or word == "reset" or word == "own" then
		return Report(M.SetScale(nil))
	end
	-- .scale 1.5 or .scale 150%
	local _, _, number, percent = strfind(word, "^([%d%.]+)(%%?)$")
	local scale = tonumber(number or "")
	if scale and percent == "%" then
		scale = scale / 100
	end
	if not scale then
		return Print("Usage: .scale <size>, e.g. .scale 0.5 (half), .scale 2 or .scale 200% (double); .scale 0 resets.")
	end
	Report(M.SetScale(scale))
end

-- .time 22:30, .time 9, .time night, .time off
function commands.time(args)
	local word = strlower(args[1] or "")
	if word == "off" or word == "real" or word == "server" or word == "reset" then
		return Report(M.SetTime(nil))
	end
	local minutes = TIME_WORDS[word]
	if not minutes then
		local _, _, hours, mins = strfind(word, "^(%d%d?)[:%.]?(%d?%d?)$")
		hours, mins = tonumber(hours or ""), tonumber(mins ~= "" and mins or "0")
		if hours and mins and hours < 24 and mins < 60 then
			minutes = hours * 60 + mins
		end
	end
	if not minutes then
		return Print("Usage: .time <hh:mm or dawn/noon/dusk/night>, e.g. .time 22:30; .time off for the real time.")
	end
	Report(M.SetTime(minutes))
end

-- .weather rain heavy, .weather snow 40, .weather 3 0.8, .weather off
function commands.weather(args)
	local word = strlower(args[1] or "")
	if word == "off" or word == "server" or word == "reset" or word == "own" then
		return Report(M.SetWeather(nil))
	end
	local kind = WEATHER_WORDS[word] or tonumber(word)
	local strength = strlower(args[2] or "")
	local intensity = WEATHER_STRENGTH[strength]
	if not intensity and strength ~= "" then
		local _, _, number, percent = strfind(strength, "^([%d%.]+)(%%?)$")
		intensity = tonumber(number or "")
		if intensity and (percent == "%" or intensity > 1) then
			intensity = intensity / 100
		end
	end
	if not kind or (strength ~= "" and not intensity) then
		return Print("Usage: .weather <clear/rain/snow/sandstorm> [light/heavy or 5-100%], e.g. .weather rain heavy; "
			.. ".weather off for the server's weather.")
	end
	Report(M.SetWeather(kind, intensity))
end

function commands.demorph(args)
	if strlower(args[1] or "") == "all" then
		return Report(M.ResetAll())
	end
	Report(M.ResetModel())
end

function commands.outfit(args, line)
	local _, _, rest = strfind(line, "^%S+%s*(.-)%s*$")
	local action = strlower(args[1] or "")
	local _, _, name = strfind(rest, "^%S+%s*(.-)$")
	if rest == "" then
		local names = M.GetOutfitNames()
		if table.getn(names) == 0 then
			return Print("No outfits saved yet. Save your current look with .outfit save <name>.")
		end
		return Print("Outfits: " .. table.concat(names, ", ") .. ".")
	elseif action == "save" then
		return Report(M.SaveOutfit(name))
	elseif action == "delete" then
		return Report(M.DeleteOutfit(M.FindOutfit(name) or name))
	end
	Report(M.LoadOutfit(M.FindOutfit(rest) or rest))
end

-- .trick <key> / stop / undo: Party tricks (Tricks.lua) from chat or a macro.
function commands.trick(args)
	local T = M.Tricks
	local key = strlower(args[1] or "")
	if key == "" then
		local keys = {}
		for i = 1, table.getn(T.LIST) do
			table.insert(keys, T.LIST[i].key)
		end
		return Print("Tricks: " .. table.concat(keys, ", ") .. ". Also .trick stop and .trick undo.")
	elseif key == "stop" then
		return Report(T.Stop())
	elseif key == "undo" then
		return Report(T.Undo())
	end
	Report(T.Start(key))
end
-- (4.4.0) .target <name or ID> | me | random | reset | all: morphs your target (macros: fast).
function commands.target(args)
	local TM = M.Target
	local text = table.concat(args, " ")
	local key = strlower(text)
	if key == "" then
		return Print(".target <model name or display ID> - morphs your target (players, NPCs, enemies, bosses). Also: me, random, reset, all.")
	elseif key == "me" then
		return Report(TM.SetMine())
	elseif key == "random" then
		return Report(TM.SetRandom())
	elseif key == "reset" then
		return Report(TM.Reset())
	elseif key == "all" then
		return Report(TM.ResetAll())
	end
	Report(TM.SetByText(text))
end
M.Report = Report
-- /dmorph check: is everything DMorph uses running, and how to fix what isn't.
local CHECK_COLOURS = { ok = "|cff33ff99", bad = "|cffff5555", off = "|cffaaaaaa" }
local CHECK_WORDS = { ok = "OK", bad = "NOT WORKING", off = "not running" }

local function ShowCheck()
	local report = M.GetSetupReport()
	for i = 1, table.getn(report) do
		local entry = report[i]
		Print(entry.name .. ": " .. CHECK_COLOURS[entry.state] .. CHECK_WORDS[entry.state] .. "|r - " .. entry.text)
	end
end

function commands.dmorph(args)
	local action = strlower(args[1] or "")
	if action == "status" then
		return ShowStatus()
	elseif action == "check" then
		return ShowCheck()
	elseif action == "shaderglows" then
		return M.ShaderGlowsCommand(strlower(args[2] or ""))
	elseif action == "motion" then
		return M.MotionCommand(args)
	elseif action == "horns" then
		return M.HornsCommand(strlower(args[2] or ""))
	elseif action == "chains" then
		return M.ChainsCommand(strlower(args[2] or ""))
	elseif action == "shake" then
		return M.ShakeCommand(args)
	elseif action == "layer" then
		return M.LayerCommand(args)
	elseif action == "gear" then
		local what = strlower(args[2] or "")
		local _, message
		if what == "bare" then
			_, message = M.SetBareSlots(not M.GetBareSlots())
		elseif what == "" or what == "own" or what == "look" then
			_, message = M.SetOwnGear(what == "own" or (what == "" and not M.GetOwnGear()))
		else
			message = "Usage: /dmorph gear (your own gear or your look) | own | look | bare (empty slots show bare: on or off)"
		end
		return Print(message)
	elseif action == "itemcheck" then
		local what = strlower(args[2] or "")
		if what == "off" then
			itemCheck.on = false
			return Print("Item check off: DMorph no longer puts item morphs back that the game switched back (until /reload or /dmorph itemcheck on).")
		elseif what == "on" then
			itemCheck.on, itemCheck.log = true, false
			itemCheck.pausedUntil = {}
			return Print("Item check on.")
		elseif what == "log" then
			itemCheck.on, itemCheck.log = true, true
			return Print("Item check on, and every item morph it puts back is named in chat.")
		end
		return Print("Usage: /dmorph itemcheck on | off | log")
	elseif action == "pops" then
		if type(DmorphHelper_GetPops) ~= "function" then
			return Print("The pop log needs DmorphHelper v26: close the game and run Install DmorphHelper.bat.")
		end
		local what = strlower(args[2] or "")
		if what == "watch" or what == "on" or what == "off" then
			local _, message = M.SetPopWatch(not (what == "off" or (what == "watch" and M.GetPopWatch())))
			return Print(message)
		end
		local lines = M.GetPopLines(10)
		Print(table.getn(lines) == 0 and "No whole-character pops since the game started."
			or "Whole-character pops, newest first (/dmorph pops watch names each as it happens):")
		for i = 1, table.getn(lines) do
			Print("  " .. lines[i])
		end
		return
	elseif action == "quiet" then
		local what = strlower(args[2] or "")
		if what == "on" or what == "off" then
			M.loudItems = what == "off" or nil
			if type(DmorphHelper_QuietGlows) == "function" then
				pcall(DmorphHelper_QuietGlows, M.loudItems and 0 or 1) -- v29: glows redraw only their weapon
			end
		end
		return Print("Quiet item morphs (one slot redrawn, no whole-model pop): " .. (M.loudItems and "off" or "on")
			.. (type(DmorphHelper_QuietItemBegin) == "function" and "" or " - needs DmorphHelper v25")
			.. ". " .. M.DescribeQuietHook() .. " /dmorph quiet on | off (until /reload)")
	elseif action == "follow" then
		local what = strlower(args[2] or "")
		local ok, message
		if what == "on" or what == "off" then
			ok, message = M.SetWeaponFollow(what == "on")
		elseif what == "forget" then
			ok, message = M.ForgetWeaponLooks()
		else
			return Print("Usage: /dmorph follow on | off | forget (weapons follow your gear: "
				.. (M.GetWeaponFollow() and "on" or "off") .. ")")
		end
		return Print(message)
	elseif action == "" and M.ToggleUI then
		return M.ToggleUI()
	end
	ShowHelp()
end

-- Runs a command line such as "morph 4527". Returns false when the first word
-- isn't one of ours, so the caller can pass the text on untouched.
local function RunCommand(line)
	local args = {}
	for word in string.gfind(line, "%S+") do
		table.insert(args, word)
	end
	local name = strlower(table.remove(args, 1) or "")
	local handler = commands[name]
	if not handler then
		return false
	end
	InitDB()
	if HasMorphAPI() then
		EnsureSession()
	end
	handler(args, line)
	return true
end

-- Chat that is spoken in a language (the rest, like emotes, isn't).
local SPOKEN = {
	SAY = true, YELL = true, PARTY = true, RAID = true, RAID_WARNING = true, GUILD = true,
	OFFICER = true, WHISPER = true, CHANNEL = true, BATTLEGROUND = true,
}

-- A race morph also changes your race in VanillaHelpers, and the game then
-- speaks that race's language by default and lists that race's languages: as
-- an Undead morphed into a Gnome, "You don't know that language" (Common).
-- So chat goes out in a language your own character speaks (read with your
-- own race showing, see CaptureNative): the one asked for if you speak it,
-- else your own default, else your faction's (Orcish / Common), else the first.
-- 2.26.0 (user, 30 Oct: "fix the Orcish text"): the chat window labels every
-- message not in GetDefaultLanguage() with its language, and the game takes
-- that default from the race byte, so during a race morph your own Orcish read
-- "[Orcish] yo" and the chat box spoke the morph race's language. During a race
-- morph GetDefaultLanguage() answers your own character's default.
DmorphOcto_GameDefaultLanguage = DmorphOcto_GameDefaultLanguage or GetDefaultLanguage
M.gameDefaultLanguage = DmorphOcto_GameDefaultLanguage
GetDefaultLanguage = function(unit)
	if db and db.defaultLanguage and (unit == nil or unit == "player") and MorphRace() then
		return db.defaultLanguage
	end
	return M.gameDefaultLanguage(unit)
end

local function SpeakableLanguage(language)
	local list, default = db and db.languages, db and db.defaultLanguage
	if not list then
		-- Not read yet (no morph this session): the game's own list is right.
		list = {}
		for i = 1, 20 do
			local ok, name = pcall(GetLanguageByIndex, i)
			if not (ok and name) then
				break
			end
			table.insert(list, name)
		end
		local ok, live = pcall(GetDefaultLanguage)
		default = ok and live or nil
	end
	local known, count = {}, table.getn(list)
	for i = 1, count do
		known[list[i]] = true
	end
	if count == 0 or (language and known[language]) then
		return language
	end
	if default and known[default] then
		return default
	end
	local faction = UnitFactionGroup("player")
	if faction == "Horde" and known["Orcish"] then
		return "Orcish"
	elseif faction == "Alliance" and known["Common"] then
		return "Common"
	end
	return list[1]
end

-- DMorph's interface: commands typed into chat with a leading dot. Anything
-- that isn't one of our commands still goes to the server as before, in a
-- language you know (see above).
local orig_SendChatMessage = SendChatMessage
function SendChatMessage(msg, chatType, language, channel)
	-- Only what you type in Say: ".race tonight?" in guild chat is chat, not a command (review, 26 Nov).
	if type(msg) == "string" and strupper(chatType or "SAY") == "SAY" then
		local _, _, line = strfind(msg, "^%s*%.(.*)$")
		if line and RunCommand(line) then
			return
		end
	end
	if SPOKEN[strupper(chatType or "SAY")] then
		language = SpeakableLanguage(language)
	end
	return orig_SendChatMessage(msg, chatType, language, channel)
end

SLASH_DMORPHOCTO1 = "/dmorph"
SlashCmdList["DMORPHOCTO"] = function(msg)
	local _, _, line = strfind(msg or "", "^%s*%.?(.*)$")
	if not RunCommand(line) then
		RunCommand("dmorph " .. line)
	end
end

-- Key bindings (Bindings.xml); the reset keys stand in for DMorph's F5/F10.
BINDING_HEADER_DMORPHOCTO = "DMorph"
BINDING_NAME_DMORPHOCTO_TOGGLE = "Open or close the DMorph window"
BINDING_NAME_DMORPHOCTO_RESET = "Reset model (DMorph F5)"
BINDING_NAME_DMORPHOCTO_RESETALL = "Reset model and items (DMorph F10)"

BINDING_NAME_DMORPHOCTO_GEAR = "Own gear / DMorph look"

function DmorphOcto_ToggleGear()
	RunCommand("dmorph gear")
end

function DmorphOcto_ToggleUI()
	RunCommand("dmorph")
end

function DmorphOcto_Reset()
	RunCommand("demorph")
end

function DmorphOcto_ResetAll()
	RunCommand("demorph all")
end

-- Events --------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:Hide()
frame:RegisterEvent("VARIABLES_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function()
	InitDB()
	if event ~= "PLAYER_ENTERING_WORLD" then
		return
	end
	if not HasMorphAPI() then
		if not warnedMissingAPI then
			warnedMissingAPI = true
			Print(MissingAPI())
			Print("Open the window (/dmorph) and click Setup, or type /dmorph check, to see what's running.")
		end
		return
	end
	-- Fires after every loading screen; give the client a moment to build the
	-- player model before re-applying the saved morph.
	pendingApply = 0.5
	frame:Show()
end)
frame:SetScript("OnUpdate", function()
	pendingApply = pendingApply - arg1
	if pendingApply <= 0 then
		frame:Hide()
		raceHeld = {} -- a loading screen closed the windows that held it
		ApplySaved()
	end
end)

-- Your own race while the flight map, spellbook or reputation list is open
-- (see HoldRace). Blizzard's TaxiFrame handles TAXIMAP_OPENED before us, so
-- once the race is back it draws the flight paths again. That alone left the
-- map empty (user, 18 Oct): the game works out which paths you can fly when
-- the flight master's list arrives, before this event, so DmorphHelper v16
-- does that with your own race (its TaxiBuildRoutes hook); the spellbook and
-- reputation list are held before they read their spells and standings.
local held = {}
local function HoldWhileShown(frame, reason)
	if not frame or held[reason] then
		return
	end
	held[reason] = true
	local onShow, onHide = frame:GetScript("OnShow"), frame:GetScript("OnHide")
	frame:SetScript("OnShow", function()
		M.HoldRace(reason, true)
		if onShow then
			onShow()
		end
	end)
	frame:SetScript("OnHide", function()
		if onHide then
			onHide()
		end
		M.HoldRace(reason, false)
	end)
end

local raceFrame = CreateFrame("Frame")
raceFrame:RegisterEvent("TAXIMAP_OPENED")
raceFrame:RegisterEvent("TAXIMAP_CLOSED")
raceFrame:RegisterEvent("PLAYER_LOGIN")
raceFrame:SetScript("OnEvent", function()
	if event == "TAXIMAP_OPENED" then
		if M.HoldRace("taxi", true) and TaxiFrame and type(TaxiFrame_OnEvent) == "function" then
			local saved = this
			this = TaxiFrame
			pcall(TaxiFrame_OnEvent, "TAXIMAP_OPENED")
			this = saved
		end
	elseif event == "TAXIMAP_CLOSED" then
		M.HoldRace("taxi", false)
	elseif event == "PLAYER_LOGIN" then
		HoldWhileShown(SpellBookFrame, "spellbook")
		HoldWhileShown(ReputationFrame, "reputation")
	end
end)

-- Item lookup runs in the background from shortly after login until every
-- pending item has an answer.
local lookupFrame = CreateFrame("Frame")
lookupFrame:Hide()
lookupFrame:SetScript("OnUpdate", function()
	this.elapsed = this.elapsed + arg1
	if this.elapsed >= LOOKUP_STEP then
		if LookupTick(this.elapsed) then
			this:Hide()
		end
		this.elapsed = 0
	end
end)
lookupFrame:SetScript("OnEvent", function()
	LookupAnswer(arg1, arg2)
end)

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
loginFrame:SetScript("OnEvent", function()
	this:UnregisterEvent("PLAYER_ENTERING_WORLD")
	InitDB()
	StartLookup()
	if CanAskServer() then
		pcall(lookupFrame.RegisterEvent, lookupFrame, "ITEM_DATA_LOAD_RESULT")
	end
	lookupFrame.elapsed = -15 -- let the login settle first
	lookupFrame:Show()
end)

-- A picked weather: the helper keeps it when the server sends a zone's
-- weather; entering a new zone puts it on again in case none came.
local weatherFrame = CreateFrame("Frame")
weatherFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
weatherFrame:SetScript("OnEvent", function()
	ApplyWeather()
end)

-- The mount watcher: puts the mount skin on while you ride (see Mount skins).
local mountFrame = CreateFrame("Frame")
mountFrame:SetScript("OnUpdate", function()
	this.wait = (this.wait or 0) - arg1
	if this.wait <= 0 then
		this.wait = 0.1
		WatchMount()
		KeepRace()
	end
end)
-- Losing and getting back control (a flight path starts and lands, a fear,
-- a stun) takes the skin off: if you're still on your mount, the watcher
-- sees its buff and puts the skin on again a tenth of a second later.
mountFrame:RegisterEvent("PLAYER_AURAS_CHANGED")
mountFrame:RegisterEvent("PLAYER_CONTROL_LOST")
mountFrame:RegisterEvent("PLAYER_CONTROL_GAINED")
-- 2.39.0 (user: "entering a battleground the mount model sticks though you're on
-- foot, and you can't pick up flags"): a loading screen dismounts you without the
-- buff change the watcher waits for, and the held skin keeps the mount field set,
-- so the game thinks you still ride. Every loading screen takes the skin off and
-- forgets the buffs seen before it; still mounted, the watcher puts it back.
mountFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
mountFrame:SetScript("OnEvent", function()
	BuffsChanged()
	if event == "PLAYER_AURAS_CHANGED" then
		return
	elseif event == "PLAYER_ENTERING_WORLD" then
		raceKept = 0 -- the helper is told your own race again after every loading screen (crash 25 Dec 2026, 0x004D38AE)
		watch.last = nil
		if HasMountAPI() and (watch.active or (db and (db.mount or (db.mountSkins and next(db.mountSkins))))) then
			Morph(SetUnitMountDisplayID, "player", nil)
		end
		watch.active, watch.skin, watch.real = nil, nil, nil
		Notify()
		return
	end
	if watch.active then
		StopSkin()
		watch.real = nil
		Notify()
	end
end)

-- Whether the game can describe every item your morphs show (a ported one
-- through its template), so a model built now has them all.
local LOGIN_WAIT = 12
local function MorphedItemsLoaded()
	for _, id in pairs(db.items) do
		if id > 0 and not GetItemInfo(id) then
			return false
		end
	end
	return true
end

-- What you have on: the item in each slot (1-19); and how much ammo and how
-- many thrown weapons are left. Durability isn't part of it any more (2.27.0).
local function GearState()
	local parts = {}
	for slot = 1, 19 do
		parts[slot] = GetInventoryItemLink("player", slot) or ""
	end
	return table.concat(parts, ";"), (GetInventoryItemCount("player", 0) or 0) .. "/" .. (GetInventoryItemCount("player", 18) or 0)
end

-- Your gear changing: item morphs are checked, and a fifth of a second later
-- checked again and the model rebuilt with them (RebuildForItems), when the
-- game may have redrawn a slot from your real item: another item put on, or a
-- morphed slot's durability changed. Not for anything else UNIT_INVENTORY_CHANGED
-- reports (bags, loot, food, every arrow, bullet or throw): rebuilding the
-- model while you move left you running on the spot or frozen, and on every
-- shot made a hunter blink and broke the shooting animation (users, 15-17 Oct).
--
-- 2.22.0 (user, 21 Oct: items still changed when losing durability, after a
-- spirit res or being revived, and after repairing): 1.12 doesn't fire
-- UNIT_INVENTORY_CHANGED for a durability change, so those redraws went
-- unseen. The morphed slots' durability is now also read once a second
-- (GEAR_POLL), and dying, releasing, being resurrected and closing a vendor
-- (repairs) check at once; coming back to life rebuilds twice (now and
-- RES_AGAIN seconds later), as the game builds your living model again after
-- the events.
--
-- 2.27.0 (user, 30 Oct: "popping"): DmorphHelper's test build logged every
-- slot redraw and model rebuild while the user died, was resurrected and
-- repaired: the game redrew no slot from the real items at all, and the pop
-- the user saw ("the whole character blinks, then looks the same") was this
-- rebuild itself. So durability, deaths, resurrections and repairs only check
-- the morphs (CheckItems, which changes nothing while they hold); only a real
-- item change rebuilds.
local GEAR_POLL = 1
local itemFrame = CreateFrame("Frame")
-- What you have on (GearState) against the last look: a change gets the
-- morphs checked and, a fifth of a second later, the model rebuilt.
local function GearCheck(force)
	if not next(db.items) then
		itemCheck.gear, itemCheck.counts = GearState()
		return
	end
	local gear, counts = GearState()
	local changed = force or gear ~= itemCheck.gear
	itemCheck.gear, itemCheck.counts = gear, counts
	if itemCheck.clock < (itemCheck.ignoreUntil or -1) then
		return -- right after our own rebuild, which changes none of this
	end
	CheckItems()
	-- 2.41.0 (Khijazi: swapping gear "makes you pop in and out"): a swap gets its
	-- morphs checked again shortly after, but no rebuild any more. By 2.27.0's test
	-- the game doesn't redraw slots from real items, so the pop was only the rebuild.
	-- (Not tested for a swap itself: if a real item ever shows, wearing the set again rebuilds.)
	if changed then
		itemFrame.wait = 0.2
	end
end
M.GearCheck = GearCheck
-- An item taken off or put on: with bare slots on, that slot's look goes or comes back.
function M.SyncGear()
	if sessionReady and account and account.bareSlots and M.SyncSlots() > 0 then
		Notify()
	end
end

-- Weapons follow your gear (3.2.0). Khijazi (17 Nov): "a preset for two-handed weapons
-- only, one-handed + shield, one-handed + one-handed"; the user: "fishing rods etc
-- keep the DMorph look, which messes stuff up: could items get their own morph saved
-- to item IDs so it remembers?" Each real weapon remembers the morph and glow shown in
-- its slot (main hand, off hand, ranged): saved when you swap it away, put back when
-- you put it on again. A weapon you never had on gets the last look of its kind (two-
-- hander, one-hand + shield or held item, two one-handers, one-hand alone), else
-- keeps what's there; a fishing pole shows itself. db.weaponMemory = { items =
-- { ["slot:itemID"] = { i = morph, g = glow } }, kinds = { kind = { [slot] = {...} } },
-- last = what you had on }; db.weaponFollowOff turns it off. Per character.
M.FOLLOW_SLOTS = { 16, 17, 18 }
M.FOLLOW_KINDS = { two = "two-hander", shield = "one-hand + shield", dual = "two one-handers", one = "one-hand" }
M.FOLLOW_WAIT = 0.4 -- a swap settles first (a macro swaps main and off hand in two steps)
-- The real item ID in a slot, or nil.
function M.RealItem(slot)
	local link = GetInventoryItemLink("player", slot)
	local _, _, id = strfind(link or "", "item:(%d+)")
	return tonumber(id)
end
function M.EquipLoc(itemID)
	if not itemID then
		return nil
	end
	local ok, _, _, _, _, _, _, _, loc = pcall(GetItemInfo, itemID)
	return ok and loc or nil
end
-- What your hands hold, as a kind (M.FOLLOW_KINDS), and a key for your real weapons.
function M.WeaponContext()
	local main, off = M.RealItem(16), M.RealItem(17)
	local kind = "one"
	local offLoc = M.EquipLoc(off)
	if M.EquipLoc(main) == "INVTYPE_2HWEAPON" then
		kind = "two"
	elseif offLoc == "INVTYPE_SHIELD" or offLoc == "INVTYPE_HOLDABLE" then
		kind = "shield"
	elseif off then
		kind = "dual"
	end
	local key = kind
	for i = 1, 3 do
		key = key .. ":" .. (M.RealItem(M.FOLLOW_SLOTS[i]) or 0)
	end
	return kind, key
end
function M.IsFishingPole(itemID)
	local ok, _, _, _, _, class, subclass = pcall(GetItemInfo, itemID or 0)
	return ok and subclass == "Fishing Pole" or M.GetItemType(itemID or 0) == 220
end
function M.WeaponShown(slot)
	return { i = db.items[slot], g = db.glows[slot] }
end
-- Saves what each weapon slot shows under the context you're leaving (its key).
function M.SaveWeaponLooks(key)
	local memory = db.weaponMemory
	local _, _, kind, r16, r17, r18 = strfind(key or "", "^(%a+):(%d+):(%d+):(%d+)$")
	if not kind then
		return
	end
	local real = { [16] = tonumber(r16), [17] = tonumber(r17), [18] = tonumber(r18) }
	memory.kinds[kind] = memory.kinds[kind] or {}
	for i = 1, 3 do
		local slot = M.FOLLOW_SLOTS[i]
		if real[slot] > 0 then
			memory.items[slot .. ":" .. real[slot]] = M.WeaponShown(slot)
		end
		if slot ~= 18 then
			memory.kinds[kind][slot] = M.WeaponShown(slot)
		end
	end
end
-- Puts on what the weapons you have on now remember. -> how many slots changed.
function M.LoadWeaponLooks(kind)
	local memory, changed = db.weaponMemory, 0
	for i = 1, 3 do
		local slot = M.FOLLOW_SLOTS[i]
		local real = M.RealItem(slot)
		local look = real and memory.items[slot .. ":" .. real]
		if not look and slot == 16 and M.IsFishingPole(real) then
			look = {} -- your own rod, no glow
		end
		if not look and slot ~= 18 then
			look = memory.kinds[kind] and memory.kinds[kind][slot]
		end
		if look then
			if db.items[slot] ~= look.i then
				db.items[slot], db.aside[slot] = look.i, nil
				ApplyItem(slot)
				changed = changed + 1
			end
			if db.glows[slot] ~= look.g then
				db.glows[slot] = look.g
				changed = changed + 1
			end
		end
	end
	return changed
end
-- Run once your gear has settled after a change (and on entering the world).
function M.FollowWeapons()
	InitDB()
	if db.weaponFollowOff or not sessionReady then
		return
	end
	-- 3.2.5: not before the game knows your real weapons (just after logging in it may not):
	-- an unknown one would be taken for the wrong kind and switch looks for nothing.
	for i = 1, 3 do
		local real = M.RealItem(M.FOLLOW_SLOTS[i])
		if real and not GetItemInfo(real) then
			itemCheck.followWait = 1
			return
		end
	end
	local kind, key = M.WeaponContext()
	local memory = db.weaponMemory
	if memory.last == key then
		return
	end
	if memory.last then
		M.SaveWeaponLooks(memory.last)
		if M.LoadWeaponLooks(kind) > 0 then
			WatchHelper()
			Notify()
		end
	end
	memory.last = key
end
function M.GetWeaponFollow()
	InitDB()
	return not db.weaponFollowOff
end
function M.SetWeaponFollow(on)
	InitDB()
	db.weaponFollowOff = not on or nil
	-- Starting again: what you have on now is the starting point (nothing is loaded).
	local _, key = M.WeaponContext()
	db.weaponMemory.last = on and key or nil
	Notify()
	if on then
		return true, "Weapons follow your gear: each weapon you equip keeps its own morph and glow, "
			.. "and one you never had on gets the last look of its kind (two-hander, one-hand + shield, two one-handers)."
	end
	return true, "Weapons follow your gear: off. Your weapon morphs stay as they are when you swap."
end
-- Forgets every weapon's remembered look (Reset everything does it too).
function M.ForgetWeaponLooks()
	InitDB()
	db.weaponMemory = { items = {}, kinds = {} }
	if not db.weaponFollowOff then
		local _, key = M.WeaponContext()
		db.weaponMemory.last = key
	end
	Notify()
	return true, "Forgot every weapon's look."
end
itemFrame:RegisterEvent("UNIT_INVENTORY_CHANGED")
itemFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
itemFrame:RegisterEvent("PLAYER_DEAD")
itemFrame:RegisterEvent("PLAYER_ALIVE")
itemFrame:RegisterEvent("PLAYER_UNGHOST")
itemFrame:RegisterEvent("MERCHANT_CLOSED")
itemFrame:RegisterEvent("UPDATE_INVENTORY_ALERTS")
-- 3.2.9 (five crash reports from a raid, 10 Dec 2026, all #132 at 004C7F1B): the game fires
-- PLAYER_UNGHOST on every loading screen you come out of alive, from inside building your
-- character and before it has made the character window's item list, which a slot redraw
-- fills in. So no event here touches a slot itself: it only asks for the check, which the
-- next frame does (OnUpdate never runs in the middle of a loading screen's setup).
itemFrame:SetScript("OnEvent", function()
	if event == "PLAYER_ENTERING_WORLD" then
		itemCheck.gear, itemCheck.counts = GearState()
		-- The game can build your model before it has the items your morphs
		-- show (a ported piece needs its template from the server), which
		-- leaves you invisible, white in previews: then rebuilt once they're
		-- all in (or after LOGIN_WAIT seconds), see below.
		itemCheck.loginWait = not MorphedItemsLoaded() and 0 or nil
		itemCheck.cameraWait = 0
		itemCheck.followWait = 1.5 -- your weapons, once the game has your gear
		return
	end
	if event == "UNIT_INVENTORY_CHANGED" then
		if arg1 == "player" then
			itemCheck.gearDue = true
			itemCheck.followWait = M.FOLLOW_WAIT
		end
		return
	end
	-- Coming back to life: your looks start again, now and once the living model is built.
	if event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
		itemCheck.reviveAt = { 0.5, 2 }
		itemCheck.reviveClock = 0
	end
	-- Death, back to life, repairs, durability alerts: the morphs are only
	-- checked (no rebuild; see 2.27.0 above).
	itemCheck.checkDue = true
end)
itemFrame:SetScript("OnUpdate", function()
	if itemCheck.gearDue then
		itemCheck.gearDue = nil
		GearCheck()
		M.SyncGear()
	end
	if itemCheck.checkDue then
		itemCheck.checkDue = nil
		if sessionReady and itemCheck.on and next(db.items) then
			CheckItems()
		end
	end
	this.poll = (this.poll or 0) + arg1
	if this.poll >= GEAR_POLL then
		this.poll = 0
		M.SyncGear()
		-- A weapon held another way whose copy waited for the game (StyledID).
		if sessionReady and styleData.pending then
			for slot in pairs(styleData.pending) do
				ApplyItem(slot)
			end
		end
	end
	if itemCheck.loginWait then
		itemCheck.loginWait = itemCheck.loginWait + arg1
		if itemCheck.loginWait >= 1.5 and sessionReady and (MorphedItemsLoaded() or itemCheck.loginWait >= LOGIN_WAIT) then
			itemCheck.loginWait = nil
			RebuildForItems()
		end
	end
	if this.wait then
		this.wait = this.wait - arg1
		if this.wait <= 0 then
			this.wait = nil
			CheckItems()
		end
	end
	if itemCheck.rebuildPending then
		RebuildForItems() -- the login rebuild, when one had just been done
	end
	if itemCheck.reviveAt then
		itemCheck.reviveClock = itemCheck.reviveClock + arg1
		if itemCheck.reviveClock >= itemCheck.reviveAt[1] then
			table.remove(itemCheck.reviveAt, 1)
			if not itemCheck.reviveAt[1] then
				itemCheck.reviveAt = nil
			end
			M.RestartExtra()
		end
	end
	-- Khijazi: the camera sits at your race morph's height after you switch race, but goes
	-- back to your own race's height after a reload or teleport: the game sets it up when
	-- your model is built, and a race morph comes on after that. Building it again with
	-- the morph on, as switching race does, a moment after you arrive.
	if itemCheck.followWait then
		itemCheck.followWait = itemCheck.followWait - arg1
		if itemCheck.followWait <= 0 and sessionReady then
			itemCheck.followWait = nil
			M.FollowWeapons()
		end
	end
	if itemCheck.cameraWait then
		itemCheck.cameraWait = itemCheck.cameraWait + arg1
		if sessionReady then -- 3.2.2: on the first frame, as the world appears, not a pop 1.5 s into play
			itemCheck.cameraWait = nil
			if MorphRace() and HasHelper() and type(DmorphHelper_Rebuild) == "function" then
				pcall(DmorphHelper_Rebuild, "player", "race morph camera height")
			end
		end
	end
end)

-- The DmorphHelper watcher: keeps the picked glows and look on (see Glows and
-- your own look).
local helperFrame = CreateFrame("Frame")
-- 3.2.5: right after a loading screen the watcher runs on the first frame, not up to a second
-- into play, so a look or glow it has to put back again lands as the world appears.
helperFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
helperFrame:SetScript("OnEvent", function()
	helperWait = 0
end)
helperFrame:SetScript("OnUpdate", function()
	helperHold = helperHold - arg1
	itemCheck.clock = itemCheck.clock + arg1
	helperWait = helperWait - arg1
	if helperWait <= 0 then
		helperWait = 1
		WatchHelper()
	end
end)

-- Shader glows (DmorphHelper 37+): the weapon-surface part of Retail's newer glows, drawn by the helper
-- (Ported.lua's DmorphOcto_PortedGlowShaders, marker n<TAB>passes). Handed over once per session, at
-- the first loading screen; a pass whose texture the game doesn't have is left out by the helper.
-- DmorphOctoAccount.shaderGlowsOff turns them off (the Glows page's switch, /dmorph shaderglows off).
do
function M.LoadGlowShaders()
	if M.glowShadersLoaded or type(DmorphHelper_SetGlowShader) ~= "function" or not DmorphOcto_PortedGlowShaders then
		return
	end
	M.glowShadersLoaded = 0
	for n, passes in string.gfind(DmorphOcto_PortedGlowShaders, "(%d+)\t([^\r\n]+)") do
		local ok, kept = pcall(DmorphHelper_SetGlowShader, tonumber(n), passes)
		if ok and kept and kept > 0 then
			M.glowShadersLoaded = M.glowShadersLoaded + 1
		end
	end
	M.SetShaderGlows(not (DmorphOctoAccount and DmorphOctoAccount.shaderGlowsOff))
end
-- -> on, loaded shaders, drawing works (hooks in), passes drawn so far; nil without helper 37.
function M.GetShaderGlows()
	if type(DmorphHelper_GlowShaders) ~= "function" then
		return nil
	end
	local on, hooks, shaders, marks, drawn, skipped, found, notOpaque = DmorphHelper_GlowShaders()
	return on == 1, shaders or 0, hooks == 2, drawn or 0, marks or 0, skipped or 0, found or 0, notOpaque or 0
end
function M.SetShaderGlows(on)
	if DmorphOctoAccount then
		DmorphOctoAccount.shaderGlowsOff = (not on) or nil
	end
	if type(DmorphHelper_GlowShaders) == "function" then
		DmorphHelper_GlowShaders(on and 1 or 0)
	end
end
function M.ShaderGlowsCommand(what)
	if not M.GetShaderGlows() and type(DmorphHelper_GlowShaders) ~= "function" then
		return DEFAULT_CHAT_FRAME:AddMessage(DmorphOcto_T("DMorph: weapon surface glows need DmorphHelper v37 or newer."))
	end
	if what == "on" or what == "off" then
		M.SetShaderGlows(what == "on")
	end
	local on, shaders, works, drawn, marks, skipped, found, notOpaque = M.GetShaderGlows()
	DEFAULT_CHAT_FRAME:AddMessage("DMorph weapon surface glows: " .. (on and "on" or "off") .. ", " .. shaders
		.. " loaded, drawing " .. (works and "ready" or "NOT hooked") .. ", " .. drawn .. " passes drawn, "
		.. marks .. " marks seen, " .. found .. " found on weapons, " .. skipped .. " passes skipped, " .. notOpaque
		.. " see-through parts left out. (/dmorph shaderglows on|off)")
	-- Helper 37c: where finding a marker stops (markers seen, of those not on an item, weapon batches drawn).
	local _, _, _, _, _, _, _, _, files, noWeapon, itemBatches = DmorphHelper_GlowShaders()
	if files then
		DEFAULT_CHAT_FRAME:AddMessage("DMorph surface check: " .. files .. " markers seen, " .. noWeapon
			.. " not on a weapon, " .. itemBatches .. " weapon parts drawn.")
	end
end
M.shaderFrame = CreateFrame("Frame")
M.shaderFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
M.shaderFrame:SetScript("OnEvent", function()
	this:UnregisterEvent("PLAYER_ENTERING_WORLD")
	M.LoadGlowShaders()
end)
end

-- Missile motions (DmorphHelper v43, 17 Dec 2026, untested in game). 1.12 flies every missile straight; WotLK
-- runs a script per missile (SpellMissileMotion.dbc: arcs, spirals, boomerangs, Illidan's glaives). The helper
-- runs all 204 of them plus DMorph's own (90001 thrown with gravity, tumbling; 90002 nose first) for missiles
-- whose MODEL FILE contains a text; every other missile, yours or anyone's, flies as before.
-- DmorphOctoAccount.missileMotions[text] = { motion, return motion } (motion 0 = that default switched off).
-- M.MOTION_DEFAULTS are on unless switched off: Stacey's Rum bottle arcs and tumbles.
do
M.MOTION_DEFAULTS = { staceysrum_missile = { 90001, 0 } }
function M.CanSetMissileMotion()
	return type(DmorphHelper_SetMissileMotion) == "function" and type(DmorphHelper_MissileMotions) == "function"
end
-- text -> { motion, back } in force now (defaults + your own).
function M.GetMissileMotions()
	local out = {}
	for text, m in pairs(M.MOTION_DEFAULTS) do
		out[text] = { m[1], m[2] }
	end
	local saved = DmorphOctoAccount and DmorphOctoAccount.missileMotions
	if type(saved) == "table" then
		for text, m in pairs(saved) do
			if type(text) == "string" and type(m) == "table" and tonumber(m[1]) then
				out[text] = (tonumber(m[1]) > 0) and { tonumber(m[1]), tonumber(m[2]) or 0 } or nil
			end
		end
	end
	return out
end
-- The motion's name, or nil (needs the helper).
function M.MissileMotionName(id)
	if not M.CanSetMissileMotion() then
		return nil
	end
	local count = DmorphHelper_MissileMotions()
	for i = 1, count do
		local mid, name = DmorphHelper_MissileMotions(i)
		if mid == id then
			return name
		end
	end
	return nil
end
function M.PutMissileMotion(text, motion, back)
	if motion and motion > 0 then
		return pcall(DmorphHelper_SetMissileMotion, text, motion, back or 0)
	end
	return pcall(DmorphHelper_SetMissileMotion, text, 0)
end
-- Missiles whose model file contains text fly by motion (0 = straight again); back = the motion home (0 = none).
function M.SetMissileMotion(text, motion, back)
	if not M.CanSetMissileMotion() then
		return false, "Missile motions need DmorphHelper v43. " .. INSTALL_HELPER
	end
	text = strlower(tostring(text or ""))
	motion, back = tonumber(motion) or 0, tonumber(back) or 0
	if strlen(text) < 3 or strlen(text) > 63 then
		return false, "Give 3 to 63 letters of the missile's model file name."
	end
	local ok, err = M.PutMissileMotion(text, motion, back)
	if not ok then
		return false, tostring(err)
	end
	DmorphOctoAccount = DmorphOctoAccount or {}
	DmorphOctoAccount.missileMotions = DmorphOctoAccount.missileMotions or {}
	if motion == 0 and not M.MOTION_DEFAULTS[text] then
		DmorphOctoAccount.missileMotions[text] = nil
	else
		DmorphOctoAccount.missileMotions[text] = { motion, back }
	end
	if motion == 0 then
		return true, "Missiles of \"" .. text .. "\" fly straight again."
	end
	local name = M.MissileMotionName(motion) or tostring(motion)
	if back > 0 then
		return true, "Missiles of \"" .. text .. "\" fly \"" .. name .. "\" and come back to you (\""
			.. (M.MissileMotionName(back) or back) .. "\")."
	end
	return true, "Missiles of \"" .. text .. "\" fly \"" .. name .. "\"."
end
-- Once per session (the helper forgets them at /reload too: they're set again).
function M.ApplyMissileMotions()
	if not M.CanSetMissileMotion() then
		return
	end
	pcall(DmorphHelper_ClearMissileMotions)
	for text, m in pairs(M.GetMissileMotions()) do
		M.PutMissileMotion(text, m[1], m[2])
	end
end
function M.MotionSay(msg)
	DEFAULT_CHAT_FRAME:AddMessage(DmorphOcto_T and DmorphOcto_T(msg) or msg)
end
-- /dmorph motion                      what's on, and whether the helper can
-- /dmorph motion list [word]          motion IDs and names
-- /dmorph motion <text> <id> [back]   missiles whose model file holds <text>; <id> off = straight
function M.MotionCommand(args)
	if not M.CanSetMissileMotion() then
		return M.MotionSay("DMorph: missile motions need DmorphHelper v43. " .. INSTALL_HELPER)
	end
	local what = strlower(args[2] or "")
	if what == "" then
		local count, hooked, rules, moved, turned, flying = DmorphHelper_MissileMotions()
		M.MotionSay("DMorph missile motions: " .. count .. " known, " .. (hooked == 1 and "ready" or "NOT hooked") .. ", "
			.. rules .. " on, " .. moved .. " missiles moved, " .. turned .. " came back, " .. flying .. " in flight.")
		for text, m in pairs(M.GetMissileMotions()) do
			M.MotionSay("  " .. text .. ": " .. m[1] .. " " .. (M.MissileMotionName(m[1]) or "?")
				.. (m[2] > 0 and (", back " .. m[2] .. " " .. (M.MissileMotionName(m[2]) or "?")) or ""))
		end
		return M.MotionSay("/dmorph motion list [word] | /dmorph motion <model file text> <ID>|off [return ID]")
	end
	if what == "list" then
		local word, shown = strlower(args[3] or ""), 0
		local count = DmorphHelper_MissileMotions()
		for i = 1, count do
			local id, name, n, runs = DmorphHelper_MissileMotions(i)
			if word == "" or strfind(strlower(name), word, 1, true) then
				shown = shown + 1
				if shown <= 40 then
					M.MotionSay("  " .. id .. "  " .. name .. (n > 1 and (" (" .. n .. " missiles in MoP, 1 here)") or "")
						.. (runs == 1 and "" or " - can't run"))
				end
			end
		end
		return M.MotionSay(shown .. " motions" .. (shown > 40 and ", first 40 shown: add a word to narrow it." or "."))
	end
	local id = strlower(args[3] or "")
	if id == "" or (id ~= "off" and not tonumber(id)) then
		return M.MotionSay("Usage: /dmorph motion <model file text> <ID>|off [return ID]")
	end
	local ok, message = M.SetMissileMotion(what, id == "off" and 0 or tonumber(id), tonumber(args[4] or ""))
	return M.MotionSay(message)
end
M.motionFrame = CreateFrame("Frame")
M.motionFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
M.motionFrame:SetScript("OnEvent", function()
	this:UnregisterEvent("PLAYER_ENTERING_WORLD")
	M.ApplyMissileMotions()
	M.SetChainPhysics(not (DmorphOctoAccount and DmorphOctoAccount.chainsOff))
	M.SetShakes(not (DmorphOctoAccount and DmorphOctoAccount.shakesOff))
end)
end

-- Camera shakes (DmorphHelper 45): MoP 5.4.8's 61 shake sets played through 1.12's own camera shake. Only your
-- screen shakes. Names below are DMorph's (MoP's sets have none); any set ID works too. Stacey's Rum thuds where it
-- lands (helper). DmorphOctoAccount.shakesOff turns every DMorph shake off (/dmorph shake off).
do
M.SHAKES = {
	{ "shiver", 80, "a faint shiver" }, { "tap", 130, "a tiny tap" }, { "bump", 131, "a small bump" },
	{ "hit", 3, "a quick hit" }, { "tremor", 81, "a short tremor" }, { "jolt", 138, "a hard jolt" },
	{ "slam", 68, "a heavy slam" }, { "boom", 79, "an explosion" }, { "blast", 70, "a big blast" },
	{ "buzz", 133, "a fast buzz" }, { "sway", 83, "a slow sway" }, { "rumble", 86, "a rumble" },
	{ "quake", 1, "an earthquake (4 s)" }, { "bigquake", 26, "an earthquake (10 s)" }, { "titan", 125, "a giant's steps (8 s)" },
	{ "seasick", 126, "rolling like a ship (20 s)" },
}
function M.CanShake()
	return type(DmorphHelper_CameraShake) == "function"
end
function M.SetShakes(on)
	if DmorphOctoAccount then
		DmorphOctoAccount.shakesOff = (not on) or nil
	end
	if M.CanShake() then
		pcall(DmorphHelper_CameraShake, on and "on" or "off")
	end
end
-- name or set ID -> set ID, name
function M.FindShake(what)
	local id = tonumber(what)
	for _, s in ipairs(M.SHAKES) do
		if s[1] == what or s[2] == id then
			return s[2], s[1]
		end
	end
	return id
end
-- Shake the camera: name or set ID, strength and length factors (default 1). -> ok, message
function M.Shake(what, strength, length)
	if not M.CanShake() then
		return false, "Camera shakes need DmorphHelper v45. " .. INSTALL_HELPER
	end
	if DmorphOctoAccount and DmorphOctoAccount.shakesOff then
		return false, "Camera shakes are off (/dmorph shake on)."
	end
	local id, name = M.FindShake(what)
	if not id then
		return false, "No shake called \"" .. tostring(what) .. "\" (/dmorph shake list)."
	end
	local ok, n = pcall(DmorphHelper_CameraShake, id, strength or 1, length or 1)
	if not ok or not n or n == 0 then
		return false, "Shake " .. (name or id) .. " didn't play (no such set, or no camera yet)."
	end
	return true, "Shake: " .. (name or ("set " .. id)) .. "."
end
-- /dmorph shake [name|ID [strength [length]] | list | on | off]
function M.ShakeCommand(args)
	local what = strlower(args[2] or "")
	if what == "on" or what == "off" then
		M.SetShakes(what == "on")
		return M.MotionSay("DMorph camera shakes " .. what .. ".")
	end
	if what == "list" or what == "" then
		local names = ""
		for _, s in ipairs(M.SHAKES) do
			names = names .. (names == "" and "" or ", ") .. s[1]
		end
		M.MotionSay("DMorph camera shakes: " .. names .. ". Or a MoP set ID"
			.. (M.CanShake() and (" (" .. DmorphHelper_CameraShake() .. " sets)") or "") .. ".")
		return M.MotionSay("/dmorph shake <name|ID> [strength 0-5] [length 0.1-5] | on | off"
			.. ((DmorphOctoAccount and DmorphOctoAccount.shakesOff) and " - now OFF" or ""))
	end
	local ok, message = M.Shake(what, tonumber(args[3] or ""), tonumber(args[4] or ""))
	return M.MotionSay(message)
end
end

-- Animation layers (DmorphHelper 47), after MoP's AnimKit: one part of a body plays another animation while the rest
-- keeps its own (wave while running, a talking jaw, a fist). The model's OWN animations only: a part moves as far as
-- one of its sequences moves it (stock faces have only the jaw). Only your screen; any unit, you included.
do
-- name, MoP AnimKitBoneSet ID, what it is
M.LAYER_PARTS = {
	{ "upper", 1, "upper body" }, { "rshoulder", 2, "right shoulder" }, { "lshoulder", 3, "left shoulder" },
	{ "head", 4, "head" }, { "rarm", 5, "right arm" }, { "larm", 6, "left arm" }, { "rhand", 7, "right hand" },
	{ "lhand", 8, "left hand" }, { "jaw", 9, "jaw" },
}
-- name, animation ID, part, loop
M.LAYER_MOVES = {
	{ "wave", 67, "upper" }, { "salute", 113, "upper" }, { "point", 84, "upper" }, { "cheer", 68, "upper" },
	{ "talk", 60, "upper" }, { "ask", 65, "upper" }, { "exclaim", 64, "upper" }, { "laugh", 70, "upper" },
	{ "roar", 74, "upper" }, { "flex", 82, "upper" }, { "applaud", 80, "upper" }, { "shout", 81, "upper" },
	{ "rude", 73, "upper" }, { "kiss", 76, "upper" }, { "bow", 66, "upper" }, { "drink", 61, "upper" },
	{ "chatter", 60, "jaw", true }, { "fist", 15, "rhand", true }, { "fists", 15, "upper", true },
	{ "cast", 32, "upper" }, { "pray", 75, "upper" }, { "puff", 153, "larm" },
}
function M.CanLayer()
	return type(DmorphHelper_AnimLayer) == "function"
end
function M.LayerFind(list, what)
	for _, v in ipairs(list) do
		if v[1] == what then
			return v
		end
	end
end
-- Play a layer: move name or animation ID, part name (or the move's), loop, speed, unit (default you). -> ok, message
function M.PlayLayer(what, part, loop, speed, unit)
	if not M.CanLayer() then
		return false, "Animation layers need DmorphHelper v47. " .. INSTALL_HELPER
	end
	local move = M.LayerFind(M.LAYER_MOVES, what)
	local anim = move and move[2] or tonumber(what or "")
	if not anim then
		return false, "No move called \"" .. tostring(what) .. "\" (/dmorph layer list)."
	end
	local p = M.LayerFind(M.LAYER_PARTS, part or (move and move[3]) or "upper")
	if not p then
		return false, "No part called \"" .. tostring(part) .. "\" (/dmorph layer list)."
	end
	unit = unit or "player"
	if unit ~= "player" and not UnitExists(unit) then
		return false, "No " .. unit .. "."
	end
	local isLoop = loop or (move and move[4])
	local ok, n = pcall(DmorphHelper_AnimLayer, unit, anim, p[2], speed or 1, isLoop and 1 or 0)
	if not ok then
		return false, "Layer didn't play: " .. tostring(n)
	end
	if n == 0 then
		return false, "That model has no " .. (move and move[1] or ("animation " .. anim)) .. " for its " .. p[3] .. "."
	end
	return true, "Layer: " .. (move and move[1] or ("animation " .. anim)) .. " on the " .. p[3]
		.. (isLoop and " (looping, /dmorph layer off)" or "") .. "."
end
function M.StopLayers(unit)
	if not M.CanLayer() then
		return false, "Animation layers need DmorphHelper v47. " .. INSTALL_HELPER
	end
	local ok, n = pcall(DmorphHelper_AnimLayer, unit or "player")
	return ok, ok and ("Layers off: " .. (n or 0) .. ".") or ("Couldn't: " .. tostring(n))
end
M.LAYER_UNITS = { player = true, target = true, mouseover = true, focus = true, pet = true }
-- /dmorph layer <move|animID> [part] [loop] [speed] [target|mouseover] | off [unit] | list
function M.LayerCommand(args)
	local what = strlower(args[2] or "")
	if what == "" or what == "list" then
		local moves, parts = "", ""
		for _, v in ipairs(M.LAYER_MOVES) do
			moves = moves .. (moves == "" and "" or ", ") .. v[1]
		end
		for _, v in ipairs(M.LAYER_PARTS) do
			parts = parts .. (parts == "" and "" or ", ") .. v[1]
		end
		M.MotionSay("DMorph layer moves: " .. moves .. ". Or an animation ID.")
		M.MotionSay("Parts: " .. parts .. ".")
		return M.MotionSay("/dmorph layer <move|ID> [part] [loop] [speed] [target] | off [target]")
	end
	local part, loop, speed, unit
	for i = 3, table.getn(args) do
		local a = strlower(args[i])
		if a == "loop" then
			loop = true
		elseif M.LAYER_UNITS[a] then
			unit = a
		elseif tonumber(a) then
			speed = tonumber(a)
		else
			part = a
		end
	end
	if what == "off" or what == "stop" then
		local _, message = M.StopLayers(unit or part)
		return M.MotionSay(message)
	end
	local _, message = M.PlayLayer(what, part, loop, speed, unit)
	return M.MotionSay(message)
end
end

-- Tauren horns under helmets (DmorphHelper 53, Khijazi 29 Dec 2026): off as in the game until you tick it (the head
-- slot's right-click menu, /dmorph horns hide|show). DmorphOctoAccount.hideHorns remembers it. It works for every
-- Tauren and Highmountain Tauren you see, on your screen only; circlets and glasses leave the horns.
do
function M.CanHideHorns()
	return type(DmorphHelper_HideHorns) == "function"
end
function M.IsHorned()
	local race = M.GetBodyRace()
	return race == 6 or race == 15
end
function M.GetHideHorns()
	return DmorphOctoAccount and DmorphOctoAccount.hideHorns and true or false
end
function M.SetHideHorns(on)
	if not M.CanHideHorns() then
		return "Hiding horns needs DmorphHelper v53. " .. INSTALL_HELPER
	end
	local ok, now = pcall(DmorphHelper_HideHorns, on and 1 or 0, M.IsHorned() and 1 or 0)
	if not ok or now == -1 then
		return "The game's helmet table isn't there, so the horns stay."
	end
	DmorphOctoAccount = DmorphOctoAccount or {}
	DmorphOctoAccount.hideHorns = on and true or nil
	return on and "Tauren horns are hidden under helmets (on your screen; other Tauren change when they next load)."
		or "Tauren horns show with helmets again."
end
function M.HornsCommand(what)
	if what == "hide" or what == "on" then
		return M.MotionSay("DMorph: " .. M.SetHideHorns(true))
	elseif what == "show" or what == "off" then
		return M.MotionSay("DMorph: " .. M.SetHideHorns(false))
	end
	M.MotionSay("DMorph: Tauren horns under helmets are " .. (M.GetHideHorns() and "hidden" or "shown")
		.. ". (/dmorph horns hide|show)")
end
-- Before your character is drawn; if it already was, only the helmet goes on again.
M.hornFrame = CreateFrame("Frame")
M.hornFrame:RegisterEvent("VARIABLES_LOADED")
M.hornFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
M.hornFrame:SetScript("OnEvent", function()
	this:UnregisterEvent(event)
	if not (M.GetHideHorns() and M.CanHideHorns()) then
		return
	end
	if event == "VARIABLES_LOADED" then
		pcall(DmorphHelper_HideHorns, 1, 0)
	elseif M.IsHorned() and type(DmorphHelper_RedrawSlot) == "function" then
		pcall(DmorphHelper_RedrawSlot, 1)
	end
end)
end

-- Weapon chain physics (DmorphHelper 44): flails, chains and dangling pieces on ported weapons swing live, each
-- weapon with its own Retail joint values (cones, springs, damping, head weight; laws checked against MoP's .phys).
-- DmorphOctoAccount.chainsOff turns it off (/dmorph chains off); the baked swing in the model stays either way.
do
function M.CanChainPhysics()
	return type(DmorphHelper_ChainPhysics) == "function"
end
function M.SetChainPhysics(on)
	if DmorphOctoAccount then
		DmorphOctoAccount.chainsOff = (not on) or nil
	end
	if M.CanChainPhysics() then
		pcall(DmorphHelper_ChainPhysics, on and 1 or 0)
	end
end
function M.ChainsCommand(what)
	if not M.CanChainPhysics() then
		return M.MotionSay("DMorph: live weapon chains need DmorphHelper v44. " .. INSTALL_HELPER)
	end
	if what == "on" or what == "off" then
		M.SetChainPhysics(what == "on")
	end
	local on, models, steps = DmorphHelper_ChainPhysics()
	M.MotionSay("DMorph weapon chains: " .. (on == 1 and "on" or "off") .. ", " .. (models or 0) .. " chained weapons seen, "
		.. (steps or 0) .. " physics steps. (/dmorph chains on|off)")
end
end
