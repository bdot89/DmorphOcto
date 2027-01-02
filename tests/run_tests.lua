-- Offline tests for DMorph for OctoWoW.
--
-- Loads the addon, in .toc order, into tests/mock_wow.lua's strict 1.12 UI
-- mock with a fake VanillaHelpers morph API that follows src/Morph.cpp in
-- isfir/VanillaHelpers. Then drives it the way the game does: events,
-- OnUpdate, chat, slash commands, clicks in the window, /reload and logins.
--
-- Run from the repository root with a Lua 5.0 interpreter (the client's
-- version): lua tests/run_tests.lua

dofile("tests/mock_wow.lua")

local failures, checks = 0, 0

local function check(cond, what)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		print("FAIL: " .. what)
	end
end

local RACIAL = {
	[49] = 1, [50] = 1, [51] = 1, [52] = 1, [53] = 1, [54] = 1, [55] = 1, [56] = 1,
	[57] = 1, [58] = 1, [59] = 1, [60] = 1, [1563] = 1, [1564] = 1, [1478] = 1,
	[1479] = 1, [6894] = 1, [6895] = 1, [15475] = 1, [15476] = 1,
}

-- Game state the fake VanillaHelpers works on. It outlives a /reload, as the
-- real DLL's overrides do.
local vh

local function newClient(serverDisplay)
	vh = {
		serverDisplay = serverDisplay, serverNative = serverDisplay,
		display = serverDisplay, native = serverDisplay,
		items = {}, calls = 0, others = {},
	}
end

-- Another player (Mock.units): VanillaHelpers keeps their morph on their GUID
-- and refuses players it can't see or can't assist.
local function otherUnit(unit)
	local u = Mock.Unit(unit)
	if not u then
		error("Unit not found.")
	end
	if not u.friendly then
		error("Unit is not friendly.")
	end
	vh.others[u.guid] = vh.others[u.guid] or { items = {} }
	return vh.others[u.guid]
end

local function installMorphAPI()
	function SetUnitDisplayID(unit, displayID)
		if type(unit) ~= "string" then
			error("Usage: SetUnitDisplayID(unitToken [, displayID])")
		end
		if unit ~= "player" then
			otherUnit(unit).display = type(displayID) == "number" and displayID or nil
			return
		end
		vh.calls = vh.calls + 1
		if type(displayID) == "number" then
			vh.display = displayID
			-- A racial model also replaces the native display ID.
			-- It keeps the native display it found then, and puts that one back.
			if RACIAL[displayID] then
				vh.found = vh.found or vh.native
				vh.native = displayID
			elseif vh.found then
				vh.native, vh.found = vh.found, nil
			end
		else
			vh.display = vh.serverDisplay
			if vh.found then
				vh.native, vh.found = vh.found, nil
			end
		end
	end

	function SetUnitVisibleItemID(unit, slot, itemID)
		if type(unit) ~= "string" or type(slot) ~= "number" then
			error("Usage: SetUnitVisibleItemID(unitToken, inventorySlot [, itemID])")
		end
		if slot < 1 or slot > 19 then
			error("Unknown inventory slot.")
		end
		if unit ~= "player" then
			otherUnit(unit).items[slot] = type(itemID) == "number" and itemID or nil
			return
		end
		vh.calls = vh.calls + 1
		if type(itemID) == "number" then
			vh.items[slot] = itemID
		else
			vh.items[slot] = nil
		end
	end

	-- The mount field: what the server says (vh.serverMount, 0 = on foot),
	-- unless the override holds a model in place whatever the server says.
	function SetUnitMountDisplayID(unit, displayID)
		if type(unit) ~= "string" then
			error("Usage: SetUnitMountDisplayID(unitToken [, mountDisplayID])")
		end
		if unit ~= "player" then
			otherUnit(unit).mount = displayID
			return
		end
		vh.calls = vh.calls + 1
		vh.mount = displayID
	end

	function UnitDisplayInfo(unit)
		if unit ~= "player" then
			local u = Mock.Unit(unit)
			if not u then
				error("Unit not found.")
			end
			local o = vh.others[u.guid] or {}
			return o.display or u.display, u.display, o.mount or 0
		end
		return vh.display, vh.native, vh.mount or vh.serverMount or 0
	end

	VANILLAHELPERS_VERSION = 10102
end

local function removeMorphAPI()
	SetUnitDisplayID, SetUnitVisibleItemID, UnitDisplayInfo, SetUnitMountDisplayID = nil, nil, nil, nil
	VANILLAHELPERS_VERSION = nil
end

-- Loads the addon like a fresh UI (login or /reload) and enters the world.
local function loadUI()
	Mock.ResetUI()
	DmorphOcto_PortedOverTabard = "2957,777"
	DmorphOcto_PortedExtraRaces, DmorphOcto_PortedExtraRange = Mock.portedExtraRaces, { 1172546, 1172549 }
	DmorphOcto_PortedExtraWear = Mock.portedExtraWear -- DMorph_Ported\Ported.lua loads with every UI
	DmorphOcto_NoveltyPack = Mock.noveltyPack -- novpack writes it into the same list
	Mock.LoadAddon("DmorphOcto.toc")
	Mock.Fire("VARIABLES_LOADED")
	Mock.Fire("PLAYER_ENTERING_WORLD")
	Mock.Tick(0.3)
	Mock.Tick(0.3)
	-- 3.0 opens on "My look"; most checks here start from the Models tab, and reach
	-- a tab in the smaller row through its parent, as a player does.
	local toggle, first = DmorphOcto.ToggleUI, true
	DmorphOcto.ToggleUI = function()
		toggle()
		if first and DmorphOctoFrame and DmorphOctoFrame:IsVisible() then
			first = false
			Mock.Click(DmorphOctoTabModels)
		end
	end
end
do
	local click = Mock.Click
	function Mock.Click(button, mouseButton)
		if button == DmorphOctoTabRaces or button == DmorphOctoTabFavourites then
			click(DmorphOctoTabModels)
		elseif button == DmorphOctoTabSlutmog then
			click(DmorphOctoTabItems)
		end
		click(button, mouseButton)
	end
end

-- What the chat edit box does when you press Enter.
local function say(text)
	Mock.chat = {}
	SendChatMessage(text, "SAY")
end

local function slash(text)
	Mock.chat = {}
	SlashCmdList["DMORPHOCTO"](text)
end

local function lastChat()
	return Mock.chat[table.getn(Mock.chat)] or ""
end

local function allChat()
	return table.concat(Mock.chat, "\n")
end

local function contains(s, part)
	return strfind(s or "", part, 1, true) ~= nil
end

-- The 10th value (Lua 5.0 has no select()).
function Mock.select10(a, b, c, d, e, f, g, h, i, j)
	return j
end
-- The scale a preview gives a display (2.2 / the larger of height, width * 0.75).
function Mock.fit(display)
	local _, _, _, _, _, _, _, h, w = DmorphOcto.GetModelFrame(display)
	return 2.2 / math.max(h, w * 0.75)
end

------------------------------------------------------------------------------
-- Chat commands

-- Fresh human male, nothing saved.
newClient(49)
installMorphAPI()
DmorphOctoDB, DmorphOctoAccount = nil, nil
loadUI()
check(vh.calls == 0, "an empty profile must not touch any morph on login")
check(type(DmorphOctoDB) == "table" and type(DmorphOctoAccount) == "table", "saved variables are created")
check(DmorphOctoMinimapButton ~= nil, "the minimap button is created")

say(".morph 4527")
check(vh.display == 4527, ".morph sets the display ID")
check(table.getn(Mock.sent) == 0, ".morph is not sent to the server")
check(DmorphOctoDB.display == 4527, ".morph is saved")
check(contains(lastChat(), "Thrall (4527)"), ".morph names the creature")

say(".race 4")
check(vh.display == 55, ".race 4 keeps the native gender (Night Elf male)")
check(DmorphOctoDB.display == nil, ".race replaces .morph")

say(".gender")
check(vh.display == 56, ".gender swaps to Night Elf female")
say(".race orc")
check(vh.display == 52, ".race keeps the morphed gender (Orc female)")
say(".race 1")
check(vh.display == 50, ".race 1 gives Human female")
say(".gender")
check(vh.display == 49 and DmorphOctoDB.race == nil,
	"back to the native race and gender clears the override")

say(".race draenei")
check(contains(lastChat(), "Draenei"), ".race draenei explains what Draenei need")
say(".race 99")
check(contains(lastChat(), "Usage"), "bad race shows usage")
check(vh.display == 49, "bad race changes nothing")

say(".item 1 2955")
check(vh.items[1] == 2955, ".item morphs the head")
check(contains(lastChat(), "First Mate Hat"), ".item names cached items")
say(".item chest |cffffffff|Hitem:6795:0:0:0|h[White Swashbuckler's Shirt]|h|r")
check(vh.items[5] == 6795, ".item accepts a slot name and an item link")
check(contains(lastChat(), "White Swashbuckler's Shirt"), "uncached items are named from the catalogue")
say(".item 2 1234")
check(vh.items[2] == nil and contains(lastChat(), "Neck"), ".item rejects invisible slots")
say(".item 1 abc")
check(contains(lastChat(), "Usage"), ".item rejects a bad item ID")
say(".item 1 0")
check(vh.items[1] == nil and DmorphOctoDB.items[1] == nil, ".item <slot> 0 resets the slot")
say(".item 1 2955")

say(".scale 0.5")
check(table.getn(Mock.sent) == 0 and contains(lastChat(), "your size"),
	".scale is answered locally and never sent as /say (without DmorphHelper it says it's needed)")

say("hello there")
check(Mock.sent[1] == "hello there", "normal chat goes through")
say(".help")
check(Mock.sent[2] == ".help", "unknown dot commands still reach the server")

slash("morph 1060")
check(vh.display == 1060, "/dmorph morph works")
slash("status")
check(contains(allChat(), "v1.1.2") and contains(allChat(), "1060") and contains(allChat(), "Head"),
	"/dmorph status reports version, model and items")
slash("help")
check(table.getn(Mock.chat) > 3, "/dmorph help shows help")

-- /reload with a race morph active: the fake DLL keeps its overrides, so the
-- native display it reports is the morphed one until we clear it.
say(".race 6")
say(".gender")
check(vh.display == 60 and vh.native == 60, "Tauren female applied before reload")
loadUI()
check(vh.display == 60, "race morph is re-applied after /reload")
slash("status")
check(contains(allChat(), "Your character: Human male"), "native race is read correctly after /reload")
say(".gender")
check(vh.display == 59, ".gender after /reload uses the morphed race")
check(vh.items[1] == 2955 and vh.items[5] == 6795, "item morphs survive /reload")

-- Zoning: the server resends the real model, the addon puts the morph back.
vh.display, vh.native, vh.items = 49, 49, {}
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.6)
check(vh.display == 59 and vh.items[1] == 2955, "morph is re-applied after a loading screen")

DmorphOcto_Reset()
check(vh.display == 49 and vh.items[1] == 2955, "reset binding keeps items")
DmorphOcto_ResetAll()
check(vh.items[1] == nil and vh.items[5] == nil, "reset-all binding clears items")
check(next(DmorphOctoDB.items) == nil and DmorphOctoDB.display == nil and DmorphOctoDB.race == nil,
	"reset-all clears the saved look")

------------------------------------------------------------------------------
-- Wardrobe from chat

say(".outfit")
check(contains(lastChat(), "No outfits"), ".outfit with nothing saved says so")
say(".race 8")
say(".item head 2955")
say(".outfit save Troll Pirate")
check(DmorphOctoAccount.outfits["Troll Pirate"] ~= nil, ".outfit save stores the look")
check(DmorphOctoAccount.outfits["Troll Pirate"].race == 8
	and DmorphOctoAccount.outfits["Troll Pirate"].items[1] == 2955, "the saved outfit has race and items")
DmorphOcto_ResetAll()
say(".outfit troll pirate")
check(vh.display == 1478 and vh.items[1] == 2955, ".outfit <name> puts it on, ignoring case")
say(".morph 4527")
say(".item 5 6795")
say(".outfit Troll Pirate")
check(vh.display == 1478 and vh.items[5] == nil, "loading an outfit replaces the whole look")
say(".outfit")
check(contains(lastChat(), "Troll Pirate"), ".outfit lists saved outfits")
say(".outfit delete troll pirate")
check(DmorphOctoAccount.outfits["Troll Pirate"] == nil, ".outfit delete removes it")
say(".outfit Nope")
check(contains(lastChat(), "no outfit"), "loading a missing outfit says so")
DmorphOcto_ResetAll()


-- Mount skins from chat: shown only while you ride, so mounting and
-- dismounting work as usual.
local function mountUp(display)
	vh.serverMount = display
	Mock.buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Ability_Mount_Undeadhorse" }
	Mock.Tick(0.15)
end
local function dismount()
	vh.serverMount = 0
	Mock.buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude" }
	Mock.Tick(0.15)
end
Mock.buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude" }
Mock.Tick(0.15)
say(".mount 14334")
check(DmorphOctoDB.mount == 14334 and vh.mount == nil, ".mount sets a skin but doesn't put you on a mount")
check(contains(lastChat(), "shows when you mount"), "it says the skin shows when you mount")
mountUp(10671)
check(vh.mount == 14334, "mounting shows the skin")
dismount()
check(vh.mount == nil, "dismounting takes the skin off, so you're on foot")
mountUp(10671)
check(vh.mount == 14334, "and mounting again puts it back")
check(DmorphOctoDB.ridden[1] == 10671, "the mounts you ride are remembered")
DmorphOcto.SetMountSkin(15677, 10671)
Mock.Tick(0.15)
check(vh.mount == 15677, "a skin for one mount beats the skin for all mounts")
dismount()
mountUp(14348)
check(vh.mount == 14334, "other mounts keep the skin for all mounts")
say(".outfit save Rider")
DmorphOcto_ResetAll()
Mock.Tick(0.15)
check(vh.mount == nil and DmorphOctoDB.mount == nil and next(DmorphOctoDB.mountSkins) == nil,
	"reset-all takes every skin off")
say(".outfit rider")
Mock.Tick(0.15)
check(vh.mount == 14334, "outfits keep the skin")
dismount()
say(".mount 0")
check(DmorphOctoDB.mount == nil, ".mount 0 removes the skin")
say(".outfit delete rider")
DmorphOcto_ResetAll()
vh.serverMount = 0

------------------------------------------------------------------------------
-- Catalogue

local creatures = DmorphOcto.GetCreatureCatalog()
check(creatures.count > 10000, "the creature catalogue is loaded")
local result, count = DmorphOcto.FilterCatalog(creatures, "  THRALL ")
check(count >= 1 and creatures.names[result[1]] == "Thrall" and creatures.ids[result[1]] == 4527,
	"search ignores case and spaces and ranks names that start with the text first")
result, count = DmorphOcto.FilterCatalog(creatures, "11121")
check(count >= 1 and creatures.names[result[1]] == "Ragnaros", "searching an ID finds that model first")
local all
all, count = DmorphOcto.FilterCatalog(creatures, "")
check(count == creatures.count, "an empty search lists everything")
local heads = DmorphOcto.GetItemCatalog(1)
result, count = DmorphOcto.FilterCatalog(heads, "first mate")
check(count == 1 and heads.ids[result[1]] == 2955, "head items can be searched by name")
local offhands = DmorphOcto.GetItemCatalog(17)
check(offhands.count > 500, "off hand lists weapons and shields")

-- Every display ID the client has: the named creatures plus Data/Models.lua.
local file = io.open("Data/Models.lua")
local modelText = file:read("*a")
file:close()
local fileModels, wrongKind, octo = 0, 0, 0
for id, kind in string.gfind(modelText, "\n(%d+)\t(%d)\t") do
	fileModels = fileModels + 1
	local index = creatures.byID[tonumber(id)]
	if not index then
		wrongKind = wrongKind + 1
	end
	if kind == "2" or kind == "3" then
		octo = octo + 1
	end
end
check(fileModels > 4000 and wrongKind == 0, "every model in Models.lua is in the catalogue")
check(octo > 2800, "the models OctoWoW added are in the catalogue")
local sorted = true
for i = 2, creatures.count do
	if creatures.lower[i - 1] > creatures.lower[i] then
		sorted = false
	end
end
check(sorted, "the merged catalogue is sorted by name")
local F = DmorphOcto.MODEL_FILTERS
local function filterNamed(text)
	for i = 1, table.getn(F) do
		if F[i].text == text then
			return F[i]
		end
	end
end
result, count = DmorphOcto.FilterCatalog(creatures, "zul'jin", filterNamed("New in OctoWoW"))
check(count >= 1 and creatures.ids[result[1]] == 18082, "OctoWoW's models can be searched and filtered")
check(DmorphOcto.DescribeDisplay(18082) == "Zul'jin (18082)", "OctoWoW's models have Turtle WoW's creature names")
local _, named = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Creatures"))
local _, other = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Other models"))
local _, added = DmorphOcto.FilterCatalog(creatures, "", filterNamed("New in OctoWoW"))
check(named > 10000 and named + other == creatures.count and added == octo, "the filters split the catalogue")
result, count = DmorphOcto.FilterCatalog(creatures, "thrall", filterNamed("Other models"))
check(count == 0, "a filter hides the other kinds from a search")
result, count = DmorphOcto.FilterCatalog(creatures, "ragnaros", filterNamed("Bosses"))
check(count >= 1 and creatures.ids[result[1]] == 11121, "Ragnaros is a boss")
local _, bosses = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Bosses"))
local _, mounts = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Mounts"))
local _, rares = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Rare creatures"))
check(bosses > 100 and mounts > 300 and rares > 200, "bosses, mounts and rare creatures are tagged")
-- Dungeon bosses the database ranks as plain elites, and every mount spell's model.
result, count = DmorphOcto.FilterCatalog(creatures, "edwin vancleef", filterNamed("Bosses"))
local vancleef = count >= 1 and creatures.ids[result[1]] == 2029
result, count = DmorphOcto.FilterCatalog(creatures, "baron rivendare", filterNamed("Bosses"))
check(vancleef and count >= 1, "dungeon bosses are in the Bosses filter")
result, count = DmorphOcto.FilterCatalog(creatures, "hogger", filterNamed("Bosses"))
check(count == 0, "a named elite out in the world isn't a boss")
check(contains(creatures.tags[creatures.byID[2402]] or "", "mount"), "the Black Stallion's model is a mount")
-- Mounts carry Blizzard's names (Mount, MountXDisplay) and are listed under them only.
result, count = DmorphOcto.FilterCatalog(creatures, "hogrus", filterNamed("Mounts"))
check(count == 1 and creatures.ids[result[1]] == 20920, "an OctoWoW mount model has its Retail mount's name")
result, count = DmorphOcto.FilterCatalog(creatures, "encrypted06", filterNamed("Mounts"))
local _, anyKind = DmorphOcto.FilterCatalog(creatures, "encrypted06")
check(count == 0 and anyKind == 1, "the model file's name stays in the Models list, not in Mounts")
result, count = DmorphOcto.FilterCatalog(creatures, "phoenix", filterNamed("Mounts"))
local alar = count == 1 and creatures.ids[result[1]] == 18179
result, count = DmorphOcto.FilterCatalog(creatures, "phoenix hatchling")
check(alar and count == 1 and not contains(creatures.tags[result[1]] or "", "mount"),
	"a pet sharing a mount's display isn't listed with the mounts")
result, count = DmorphOcto.FilterCatalog(creatures, "pinto", filterNamed("Mounts"))
check(count == 1 and creatures.ids[result[1]] == 2409, "the 1.12 database's mounts are listed once, under the mount's name")
local _, cubs = DmorphOcto.FilterCatalog(creatures, "cub", filterNamed("Mounts"))
local _, knights = DmorphOcto.FilterCatalog(creatures, "mounted knight", filterNamed("Mounts"))
local _, horsemen = DmorphOcto.FilterCatalog(creatures, "thane korth'azz", filterNamed("Mounts"))
check(cubs == 0 and knights == 0 and horsemen == 0, "pets and models with the rider built in aren't mounts")
result, count = DmorphOcto.FilterCatalog(creatures, "skeletal warhorse", filterNamed("Mounts"))
check(count >= 4, "the skeletal warhorses, next to the mounted death knights' models, still are")
result, count = DmorphOcto.FilterCatalog(creatures, "vicious war lion", filterNamed("Mounts"))
check(count == 1 and creatures.ids[result[1]] == 20888, "mounts Blizzard lists are tagged even when nothing else said so")
check(bosses > 500, "bosses come from both the 1.12 database and OctoWoW's ranks")
result, count = DmorphOcto.FilterCatalog(creatures, "", filterNamed("Mounts"), nil, true)
local byID = true
for i = 2, count do
	if creatures.ids[result[i - 1]] > creatures.ids[result[i]] then
		byID = false
	end
end
check(byID, "lists can be sorted by ID")

-- Items: Turtle WoW's and OctoWoW's join the 1.12 lists.
result, count = DmorphOcto.FilterCatalog(heads, "crown of prophecy")
check(count >= 1 and heads.kind[result[1]] == 2, "OctoWoW's items are in the slot lists, marked new")
local mainHands = DmorphOcto.GetItemCatalog(16)
result, count = DmorphOcto.FilterCatalog(mainHands, "warglaive of azzinoth")
check(count >= 1, "the Warglaives of Azzinoth are there")
local Q = DmorphOcto.QUALITY_FILTERS
result, count = DmorphOcto.FilterCatalog(heads, "", nil, Q[6].quality)
local epic = count > 50
for i = 1, count do
	if heads.quality[result[i]] ~= 4 then
		epic = false
	end
end
check(Q[6].text == "Epic" and epic, "the quality filter keeps only epic items")
check(DmorphOcto.GetItemSlots(16966)[1] == 5, "an item's slot can be looked up")

-- Sets and looks.
local sets = DmorphOcto.GetSetCatalog()
result, count = DmorphOcto.FilterCatalog(sets, "battlegear of wrath")
check(sets.count > 300 and count >= 1 and sets.names[result[1]] == "Battlegear of Wrath"
	and sets.quality[result[1]] == 4, "every item set is listed, with its quality")
do
	-- A Chinese client: the game's names for the pieces are Chinese, the lists English (MarcoH, 17 Dec).
	local wrath = result[1]
	local piece = sets.pieces[wrath][1]
	Mock.serverItems[piece] = { "\231\150\190\230\128\146\233\148\129\231\148\178", 4, "INVTYPE_CHEST" }
	local found, c = DmorphOcto.FilterCatalog(sets, "\231\150\190\230\128\146")
	check(c >= 1 and found[1] == wrath, "a Chinese search finds a set by its pieces' game names")
	local none, z = DmorphOcto.FilterCatalog(sets, "\233\190\153\233\190\153")
	check(z == 0, "a Chinese search with no matching piece finds nothing")
	Mock.serverItems[piece] = nil
	DmorphOcto.localNames[piece] = nil
end
local looks = DmorphOcto.GetLooks(4, 1)
check(table.getn(looks) > 300 and table.getn(looks[1]) == 8, "Night Elf females have hundreds of NPC looks")
local skins = DmorphOcto.GetLookValues(4, 1, 1)
local other = DmorphOcto.FindLook(4, 1, 1, skins[2], 1)
check(other and looks[other][2] == skins[2], "the creator finds a look with the chosen skin colour")

------------------------------------------------------------------------------
-- The window, with ClassicAPI's model previews

Mock.classicAPI = true
loadUI()
slash("")
local window = DmorphOctoFrame
check(window ~= nil and window:IsVisible(), "/dmorph opens the window")
check(contains(UISpecialFrames[1], "DmorphOctoFrame"), "Escape closes the window")
Mock.Tick(0.2)
Mock.Tick(0.5)

-- A click that morphs, then the gate's pause, so the next click goes through.
local function press(button, mouseButton)
	Mock.Click(button, mouseButton)
	Mock.Tick(0.4)
end

-- Clicks the line of the open drop-down menu with that text.
-- Clicks the line of the open drop-down menu with that text (or, with
-- prefix set, the first line starting with it).
local function pickMenu(text, prefix)
	for i = 1, 20 do
		local row = getglobal("DmorphOctoMenuRow" .. i)
		if row:IsVisible() and (row.label.text == text or (prefix and strsub(row.label.text, 1, strlen(text)) == text)) then
			return Mock.Click(row)
		end
	end
	error("no menu line \"" .. text .. "\"")
end

-- The character preview has two PlayerModels: the one in front is never
-- reloaded (a reloading model draws white), the new look loads behind the
-- backdrop and then takes its place.
local function previews()
	local a, b = DmorphOctoModel1, DmorphOctoModel2
	if b:IsShown() and (not a:IsShown() or b.level > a.level) then
		return b, a
	end
	return a, b
end
local front, back = previews()
check(front:IsShown() and front.unit == "player", "the preview shows your character")
check(DmorphOctoArt1.texture == "Interface\\DressUpFrame\\DressUpBackground-Human1",
	"the preview stands in your race's dressing room")
check(DmorphOctoLookName.text == "Tester" and DmorphOctoLookInfo.text == "Not morphed", "the name plate shows your own look")
local frontLoads = front.unitLoads
say(".race 2")
Mock.Tick(0.05)
check(front.unitLoads == frontLoads and not back:IsShown(), "a change doesn't touch the model you see")
Mock.Tick(0.1)
check(back:IsShown() and back.unit == "player" and back.level < front.level,
	"the new look loads behind the backdrop")
check(DmorphOctoArt1:GetParent().level > back.level and DmorphOctoArt1:GetParent().level < front.level,
	"the backdrop sits between the two models")
local refreshes = Mock.modelRefreshes
say(".race 3")
Mock.Tick(0.15)
check(Mock.modelRefreshes == refreshes, "a model that is still loading isn't loaded again")
Mock.Tick(0.5)
local newFront = previews()
check(newFront == back and front.unitLoads == frontLoads, "then it replaces the old one, which was never reloaded")
Mock.Tick(0.15)
check(Mock.modelRefreshes == refreshes + 1, "and the change made while it loaded follows straight after")
Mock.Tick(0.5)
-- 2.21.3: a creature morph shows whole in a creature view, not on your character.
do
	local creature
	local all = DmorphOcto.GetCreatureCatalog()
	for i = 1, all.count do
		if not creature and DmorphOcto.GetModelFrame(all.ids[i]) then
			creature = all.ids[i]
		end
	end
	say(".morph " .. creature)
	Mock.Tick(0.15)
	Mock.Tick(0.5)
	check(DmorphOctoStageModel:IsShown() and DmorphOctoStageModel.displayInfo == creature
		and DmorphOctoStageModel.camera == nil and math.abs(DmorphOctoStageModel.scale - Mock.fit(creature)) < 0.002
		and not DmorphOctoModel1:IsShown() and not DmorphOctoModel2:IsShown(),
		"a creature morph shows whole in the dressing room")
	check(DmorphOctoLookName.text == (DmorphOcto.GetDisplayName(creature) or "Unlisted model")
		and DmorphOctoLookInfo.text == "Display ID " .. creature, "the name plate names the morph")
	say(".race 2")
	Mock.Tick(0.15)
	Mock.Tick(0.5)
	check(not DmorphOctoStageModel:IsShown() and previews():IsShown() and previews().unit == "player",
		"a race morph is back on your character")
end
refreshes = Mock.modelRefreshes
say(".morph 4527")
say(".item 1 2955")
say(".race 2")
Mock.Tick(0.15)
Mock.Tick(0.5)
check(Mock.modelRefreshes == refreshes + 1, "a burst of changes loads the preview once")
check(DmorphOctoArt1.texture == "Interface\\DressUpFrame\\DressUpBackground-Orc1", "a race morph moves to that race's room")
-- The platform under the feet is the mockup's stone dais with its glowing ring (the same for every race).
check(DmorphOctoPlatform.texture == "Interface\\AddOns\\DmorphOcto\\media\\art\\platform"
	and DmorphOctoPlatformGlow.texture == "Interface\\AddOns\\DmorphOcto\\media\\art\\platform_glow",
	"the character stands on the mockup's platform")
check(DmorphOctoLookInfo.text == "Race morph - 1 item", "the name plate counts item morphs")
refreshes = Mock.modelRefreshes
Mock.Fire("UNIT_MODEL_CHANGED", "player")
Mock.Tick(0.15)
check(Mock.modelRefreshes == refreshes + 1, "the preview follows model changes from the game")
-- Zoom: the mouse wheel over your character, or the + and - buttons, bring
-- it closer (and a little lower, towards the face); right-drag moves it; the
-- zoom stays when the preview reloads.
Mock.Tick(0.5)
front = previews()
local function at(model)
	return model.position or { 0, 0, 0 }
end
Mock.RunScript(DmorphOctoModelDrag, "OnMouseWheel", 1)
Mock.RunScript(DmorphOctoModelDrag, "OnMouseWheel", 1)
check(math.abs(at(front)[1] - 0.6) < 0.001 and at(front)[3] < 0, "two notches of the mouse wheel zoom in")
Mock.Click(DmorphOctoZoomIn)
check(math.abs(at(front)[1] - 0.9) < 0.001, "so does the + button")
Mock.Click(DmorphOctoZoomOut)
check(math.abs(at(front)[1] - 0.6) < 0.001, "and - zooms out")
for i = 1, 30 do
	Mock.Click(DmorphOctoZoomIn)
end
check(at(front)[1] <= 3, "zoom stops before the camera goes inside your character")
Mock.cursorX, Mock.cursorY = 100, 100
Mock.RunScript(DmorphOctoModelDrag, "OnMouseDown", "RightButton")
Mock.cursorX, Mock.cursorY = 140, 80
Mock.Tick(0.05)
Mock.RunScript(DmorphOctoModelDrag, "OnMouseUp", "RightButton")
local zoomed = at(front)
check(zoomed[2] > 0 and zoomed[1] <= 3, "right-dragging moves your character sideways")
local rotation = front.rotation
Mock.cursorX = 160
Mock.RunScript(DmorphOctoModelDrag, "OnMouseDown", "LeftButton")
Mock.cursorX = 200
Mock.Tick(0.05)
Mock.RunScript(DmorphOctoModelDrag, "OnMouseUp", "LeftButton")
check(front.rotation ~= rotation and at(front)[2] == zoomed[2], "dragging still turns it, without moving it")
say(".race 3")
Mock.Tick(0.15)
local _, loading = previews()
check(at(loading)[1] == zoomed[1] and at(loading)[2] == zoomed[2], "the new look loads already zoomed")
Mock.Tick(0.5)
local reloaded = previews()
check(reloaded ~= front and at(reloaded)[1] == zoomed[1] and at(reloaded)[2] == zoomed[2],
	"the zoom stays when the preview loads a new look")
Mock.Click(DmorphOctoZoomReset)
check(at(reloaded)[1] == 0 and at(reloaded)[2] == 0 and at(reloaded)[3] == 0, "Reset view shows the whole character again")
Mock.cursorX, Mock.cursorY = nil, nil
DmorphOcto_ResetAll()
Mock.Tick(0.15)
Mock.Tick(0.5)

-- Models tab: a grid of previews, 8 to a page.
local catalog = DmorphOcto.GetCreatureCatalog()
check(DmorphOctoModelGrid:IsVisible() and not DmorphOctoModelListRow1:IsVisible(),
	"with ClassicAPI the models tab shows previews")
check(DmorphOctoTile1Model.displayInfo == catalog.ids[1] and DmorphOctoTile1.title.text == catalog.names[1]
	and DmorphOctoTile8Model.displayInfo == catalog.ids[8], "the tiles preview the first 8 models")
check(DmorphOctoTile1Model.kind == "PlayerModel" and DmorphOctoTile1Model.camera == nil,
	"previews are PlayerModels without a camera of the model's (it would lock them)")
check(contains(DmorphOctoPagerText.text, "Page 1/2,0"), "the pager counts the pages")
Mock.Click(DmorphOctoNextPage)
check(DmorphOctoTile1Model.displayInfo == catalog.ids[9], "the next page shows the next 8")
check(DmorphOctoTile1Model.level == 2, "a new preview loads behind its cover")
Mock.Tick(0.5)
check(DmorphOctoTile1Model.level == 4, "and comes out once it has loaded")
Mock.RunScript(DmorphOctoTile3, "OnMouseWheel", 1)
Mock.Tick(0.7)
check(DmorphOctoTile1Model.displayInfo == catalog.ids[1] and DmorphOctoPrevPage.disabled,
	"the mouse wheel turns pages, and the first page can't go back")
-- Paging fast: a preview that's still loading isn't cleared again (ClearModel
-- on loading textures crashes the game); it loads only the newest page after.
Mock.Tick(0.7)
local pagedLoads = Mock.displayLoads
Mock.Click(DmorphOctoNextPage)
Mock.Click(DmorphOctoPrevPage)
Mock.Click(DmorphOctoNextPage)
check(Mock.displayLoads == pagedLoads + 8 and DmorphOctoTile1.title.text == catalog.names[9],
	"paging fast doesn't swap a preview that's still loading")
Mock.Click(DmorphOctoPrevPage)
Mock.Tick(0.7)
check(DmorphOctoTile1Model.displayInfo == catalog.ids[1] and Mock.displayLoads == pagedLoads + 16,
	"once it has settled, the preview loads the page you ended on, once")
Mock.Tick(0.7)
local loads = Mock.displayLoads
Mock.Click(DmorphOctoTabRaces)
Mock.Click(DmorphOctoTabModels)
check(Mock.displayLoads == loads, "previews that are already loaded aren't loaded again")
Mock.RunScript(DmorphOctoTile2, "OnEnter")
Mock.Tick(0.5)
check(DmorphOctoTile2Model.facing ~= 0 and GameTooltip.lines[1] == "Display ID " .. catalog.ids[2],
	"hovering a preview turns it and shows its ID")
Mock.RunScript(DmorphOctoTile2, "OnLeave")

local modelSearch = DmorphOctoModelSearch
Mock.Type(modelSearch, "thrall")
Mock.Tick(0.7)
check(DmorphOctoTile1:IsVisible() and DmorphOctoTile1.title.text == "Thrall" and DmorphOctoTile1Model.displayInfo == 4527,
	"searching shows Thrall first")
press(DmorphOctoTile1)
check(vh.display == 4527 and DmorphOctoDB.display == 4527, "clicking a preview morphs you")
check(DmorphOctoTile1.border[1] == 1 and DmorphOctoTile1.border[2] == 0.82, "the model you wear has a gold frame")
check(contains(DmorphOctoFrameStatus.text, "Thrall"), "the status line confirms the morph")
press(DmorphOctoDisplayNext)
check(vh.display == 4528, "> steps to the next model ID")
press(DmorphOctoDisplayPrev)
press(DmorphOctoDisplayPrev)
check(vh.display == 4526, "< steps back")

-- Fast clicks wait their turn: the game rebuilds your character after each.
Mock.Type(modelSearch, "")
Mock.Click(DmorphOctoTile1)
Mock.Click(DmorphOctoTile2)
Mock.Click(DmorphOctoTile3)
check(vh.display == DmorphOctoTile1.displayID, "a quick second click waits while the first one rebuilds you")
Mock.Tick(0.4)
check(vh.display == DmorphOctoTile3.displayID, "then only the latest click is applied")
Mock.Tick(0.4)

-- Categories and sorting.
Mock.Click(DmorphOctoModelFilter)
check(DmorphOctoMenu:IsVisible(), "the filter button opens a menu")
pickMenu("Bosses")
check(DmorphOctoModelFilter.text == "Bosses" and contains(catalog.tags[DmorphOctoTile1.entry], "boss"),
	"the Bosses filter lists bosses")
Mock.Click(DmorphOctoModelFilter)
pickMenu("Mounts")
check(contains(catalog.tags[DmorphOctoTile1.entry], "mount") and DmorphOctoAccount.ui.filter == 5,
	"the Mounts filter lists mount models, and it's remembered")
Mock.Click(DmorphOctoModelSort)
check(DmorphOctoModelSort.text == "Sort: ID" and DmorphOctoTile1.displayID <= DmorphOctoTile2.displayID,
	"the sort button lists by ID")
Mock.Click(DmorphOctoModelSort)
Mock.Click(DmorphOctoModelFilter)
pickMenu("New in OctoWoW")
check(catalog.kind[DmorphOctoTile1.entry] >= 2, "the filter shows only OctoWoW's models")
Mock.Click(DmorphOctoModelFilter)
pickMenu("All models")
check(DmorphOctoModelFilter.text == "All models", "back to all models")

-- Mounts tab: skins for your mount.
Mock.Click(DmorphOctoTabMounts)
check(DmorphOctoMountListRow1:IsVisible()
	and contains(catalog.tags[catalog.byID[tonumber(DmorphOctoMountListRow1.info.text)]] or "", "mount"),
	"the mounts tab lists mount models")
check(contains(DmorphOctoMountState.text, "Not riding"), "it says whether you ride")
local skin = tonumber(DmorphOctoMountListRow1.info.text)
press(DmorphOctoMountListRow1)
check(DmorphOctoDB.mount == skin and vh.mount == nil, "clicking a model makes it the skin for all your mounts")
check(DmorphOctoMountListRow1.tick.shown and DmorphOctoMountListRow1.locked and not DmorphOctoMountListRow2.tick.shown,
	"the skin you have on is ticked and lit in the list")
check(DmorphOctoMountsBoxInfo.text == "Display ID " .. skin .. " - for All my mounts"
	and DmorphOctoMountsBoxModel.displayInfo == skin, "the Your skin box shows it, turning, and which mounts it is for")
local second = tonumber(DmorphOctoMountListRow2.info.text)
press(DmorphOctoMountsNext)
check(DmorphOctoDB.mount == second and DmorphOctoMountListRow2.tick.shown, "the down arrow puts on the next model")
press(DmorphOctoMountsPrev)
check(DmorphOctoDB.mount == skin and DmorphOctoMountListRow1.tick.shown, "the up arrow goes back")
for n = 1, 20 do
	press(DmorphOctoMountsNext)
end
local pickRow
for i = 1, 14 do
	if getglobal("DmorphOctoMountListRow" .. i).tick.shown then
		pickRow = getglobal("DmorphOctoMountListRow" .. i)
	end
end
check(pickRow and tonumber(pickRow.info.text) == DmorphOctoDB.mount, "the list scrolls to keep your skin in view")
for n = 1, 20 do
	press(DmorphOctoMountsPrev)
end
check(DmorphOctoDB.mount == skin, "and back up to the first")
vh.serverMount = 10671
Mock.buffs = { "Interface\\Icons\\Ability_Mount_Undeadhorse" }
Mock.Tick(0.15)
check(vh.mount == skin and contains(DmorphOctoMountState.text, "riding"), "riding shows the skin, and the tab says so")
local ownName = DmorphOcto.GetDisplayName(10671) or "Mount 10671"
Mock.Click(DmorphOctoMountFor)
pickMenu(ownName)
check(DmorphOctoMountFor.text == ownName, "the mount you ride can get its own skin")
press(DmorphOctoMountListRow2)
check(DmorphOctoDB.mountSkins[10671] == tonumber(DmorphOctoMountListRow2.info.text)
	and vh.mount == DmorphOctoDB.mountSkins[10671], "its own skin shows at once")
Mock.Click(DmorphOctoMountListRow3, "RightButton")
check(DmorphOcto.IsFavourite(tonumber(DmorphOctoMountListRow3.info.text), true) and DmorphOctoMountListRow3.star.shown,
	"right-clicking a mount model stars it as a mount")
Mock.Click(DmorphOctoMountListRow3, "RightButton")
check(not DmorphOctoMountListRow3.star.shown, "a second right-click takes the star off")
press(Mock.FindButton("Remove skin"))
check(DmorphOctoDB.mountSkins[10671] == nil and vh.mount == skin, "removing its own skin goes back to the skin for all")
vh.serverMount = 0
Mock.buffs = {}
Mock.Tick(0.15)
check(vh.mount == nil, "dismounting takes the skin off")
-- A flight path's bird keeps its own look, and nothing is stuck after landing.
local fortitude = "Interface\\Icons\\Spell_Holy_WordFortitude" -- a long buff
Mock.buffs = { fortitude }
Mock.Tick(0.15)
vh.serverMount, Mock.onTaxi = 1149, true -- flying: the mount field holds the bird
Mock.Fire("PLAYER_CONTROL_LOST")
Mock.Tick(0.3)
check(vh.mount == nil, "a flight path's bird doesn't get your mount skin")
vh.serverMount, Mock.onTaxi = 0, nil
Mock.Fire("PLAYER_CONTROL_GAINED")
Mock.Tick(0.3)
check(vh.mount == nil and UnitDisplayInfo("player") == vh.display, "and nothing is left on after landing")
vh.serverMount = 10671
Mock.Tick(0.3)
check(vh.mount == nil, "a mount with no new buff gets no skin (nothing would show when you dismount)")
Mock.buffs = { fortitude, "Interface\\Icons\\Ability_Mount_Undeadhorse" }
Mock.Tick(0.15)
check(vh.mount == skin, "once the mount's buff shows, the skin goes on")
Mock.Fire("PLAYER_CONTROL_GAINED") -- a stun ends while riding
check(vh.mount == nil, "getting control back takes it off")
Mock.Tick(0.15)
check(vh.mount == skin, "and it's back a tick later while you still ride")
-- 2.39.0: a loading screen (into a battleground) dismounts you with the mount's buff
-- still showing for a moment: the skin must not stay on.
vh.serverMount = 0
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.15)
check(vh.mount == nil, "a loading screen that dismounts you takes the skin off")
vh.serverMount = 10671
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.15)
check(vh.mount == skin, "still riding after a loading screen, the skin comes back")
vh.serverMount, Mock.buffs = 0, {}
Mock.Tick(0.15)
check(vh.mount == nil, "dismounting takes it off again")
Mock.Click(DmorphOctoMountFor)
pickMenu("All my mounts")
press(Mock.FindButton("Remove skin"))
check(DmorphOctoDB.mount == nil, "the skin for all mounts can be removed too")
Mock.Click(DmorphOctoTabModels)

-- Favourites: right-click stars a model.
Mock.Type(modelSearch, "thrall")
Mock.Tick(0.7)
Mock.Click(DmorphOctoTile1, "RightButton")
check(DmorphOcto.IsFavourite(4527) and DmorphOctoTile1.star.shown and contains(DmorphOctoFrameStatus.text, "favourite models"),
	"right-clicking a model stars it")
Mock.RunScript(DmorphOctoTile1, "OnEnter")
check(contains(table.concat(GameTooltip.lines, "\n"), "Right-click to take it off"), "the tooltip says a right-click unstars it")
Mock.RunScript(DmorphOctoTile1, "OnLeave")
DmorphOcto.ToggleFavourite(4527, true)
check(DmorphOcto.IsFavourite(4527, true) and DmorphOcto.IsFavourite(4527), "a model and a mount can both be starred")
Mock.Type(modelSearch, "ragnaros")
Mock.Click(DmorphOctoTile1, "RightButton")
Mock.Click(DmorphOctoTile1, "RightButton")
check(not DmorphOcto.IsFavourite(11121) and not DmorphOctoTile1.star.shown, "a second right-click takes the star off")
Mock.Click(DmorphOctoTile1, "RightButton")
Mock.Type(modelSearch, "")

Mock.Click(DmorphOctoTabFavourites)
check(DmorphOctoFavListRow1:IsVisible() and DmorphOctoFavCount.text == "3 favourites"
	and DmorphOctoFavListRow1.text.text == "Ragnaros", "the favourites tab lists them, A-Z")
Mock.Click(DmorphOctoFavFilter)
pickMenu("Mounts")
check(DmorphOctoFavCount.text == "1 favourite" and DmorphOctoFavListRow1.info.text == "Mount 4527", "the filter shows only mounts")
press(DmorphOctoFavListRow1)
check(DmorphOctoDB.mount == 4527, "clicking a favourite mount makes it your mount skin")
Mock.Click(DmorphOctoFavFilter)
pickMenu("Models")
press(DmorphOctoFavListRow1)
check(vh.display == 11121, "clicking a favourite model morphs you")
Mock.RunScript(DmorphOctoFavListRow1, "OnEnter")
check(DmorphOctoFavouritesBox:IsVisible() and DmorphOctoFavouritesBoxModel.displayInfo == 11121, "hovering a favourite previews it in the box")
Mock.RunScript(DmorphOctoFavListRow1, "OnLeave")
Mock.Click(DmorphOctoFavListRow1, "RightButton")
check(not DmorphOcto.IsFavourite(11121) and DmorphOctoFavCount.text == "1 favourite", "right-clicking a favourite takes it off")
Mock.Click(DmorphOctoFavFilter)
pickMenu("All favourites")
Mock.Click(DmorphOctoFavSort)
check(DmorphOctoFavSort.text == "Sort: ID", "favourites sort by ID too")
Mock.Click(DmorphOctoFavSort)
Mock.Click(DmorphOctoTabModels)

-- List view, with a preview box for the row under the mouse.
Mock.Click(DmorphOctoModelView)
check(not DmorphOctoModelGrid:IsVisible() and DmorphOctoModelListRow1:IsVisible(), "list view swaps the grid for a list")
check(DmorphOctoAccount.ui.list == true, "the view is remembered")
Mock.RunScript(DmorphOctoModelListRow2, "OnEnter")
Mock.Tick(0.7)
check(DmorphOctoModelsBox:IsVisible() and DmorphOctoModelsBoxModel.displayInfo == catalog.ids[2],
	"hovering a row previews its model in the box")
Mock.RunScript(DmorphOctoModelListRow2, "OnLeave")
check(contains(DmorphOctoModelsBoxInfo.text, "click to morph"), "the box keeps the hovered model when the mouse leaves the row (to reach the box)")
do
	-- 2.21.0 (user: the previews were zoomed in too much): the box fits the
	-- whole model from Data/ModelFrames.lua, and zooms.
	local box, row = DmorphOctoModelsBoxModel, nil
	for i = 1, 15 do
		local r = getglobal("DmorphOctoModelListRow" .. i)
		if not row and r:IsVisible() and DmorphOcto.GetModelFrame(tonumber(r.info.text)) then
			row = r
		end
	end
	Mock.RunScript(row, "OnEnter")
	Mock.Tick(0.7)
	Mock.Tick(0.1)
	-- Past the load-time nudge (4 s), so the scale is exact.
	for _ = 1, 5 do
		Mock.Tick(1)
	end
	-- 2.21.9: no camera of the model's; scaled to a player's height.
	check(box.displayInfo == tonumber(row.info.text) and box.camera == nil
		and math.abs(box.scale - Mock.fit(box.displayInfo)) < 0.001, "the box scales the model to a player's height")
	-- 2.21.8: a PlayerModel, so it turns and comes closer like the dressing room.
	local turned = box.rotation
	Mock.Tick(0.5)
	check(box.kind == "PlayerModel" and box.rotation and box.rotation ~= turned, "the box is a PlayerModel that turns")
	press(DmorphOctoModelsBoxZoomIn)
	Mock.Tick(0.05)
	check(math.abs(box.position[1] - 0.3) < 0.001, "+ brings it closer, as in the dressing room")
	press(DmorphOctoModelsBoxZoomReset)
	Mock.Tick(0.05)
	press(DmorphOctoModelsBoxZoomIn)
	Mock.Tick(0.1)
	check(box.position[1] > 0, "+ zooms the box in")
	press(DmorphOctoModelsBoxZoomReset)
	Mock.Tick(0.1)
	check(box.position[1] == 0, "Reset puts the box's view back")
	Mock.RunScript(row, "OnLeave")
end
-- /dmorph frametest draws one display five ways at two angles, for an in-game check.
slash("frametest 10720")
Mock.Tick(0.1)
check(DmorphOctoFrameTest:IsShown() and contains(DmorphOctoFrameTest.title.text, "10720"), "/dmorph frametest opens the framing test")
DmorphOctoFrameTest:Hide()
Mock.Type(modelSearch, "thrall")
Mock.Tick(0.7)
local firstRow = DmorphOctoModelListRow1
check(firstRow:IsVisible() and firstRow.text.text == "Thrall" and firstRow.info.text == "4527",
	"searching the list shows Thrall first")
press(firstRow)
check(vh.display == 4527 and firstRow.locked, "clicking a row morphs you, and the model you wear is highlighted")

-- Scrolling a long list, then back to the grid at the same place.
Mock.Type(modelSearch, "")
check(DmorphOctoModelList:IsShown(), "a long list shows its scroll bar")
Mock.RunScript(DmorphOctoModelListRow1, "OnMouseWheel", -1)
check(DmorphOctoModelList.offset == 3, "the mouse wheel over the rows scrolls the list")
check(DmorphOctoModelListRow1.text.text == creatures.names[4], "scrolled rows show later entries")
Mock.RunScript(DmorphOctoModelListRow1, "OnMouseWheel", -2)
Mock.Click(DmorphOctoModelView)
Mock.Tick(0.7)
check(DmorphOctoModelGrid:IsVisible() and DmorphOctoTile1Model.displayInfo == catalog.ids[9],
	"the grid opens on the page the list was showing")

-- Races tab: portraits for your own face, < > for the game's NPC looks.
Mock.Click(DmorphOctoTabRaces)
check(not DmorphOctoModelGrid:IsVisible(), "switching tabs hides the models")
check(DmorphOctoTabRaces.label.color[1] == 1 and DmorphOctoTabRaces.skinOn[5]:IsShown() and not DmorphOctoTabRaces.skinOff[5]:IsShown()
	and not DmorphOctoTabSets.skinOn[5]:IsShown(), "the open tab is lit (the skin's purple tab, cream words)")
check(DmorphOctoEmblem and DmorphOctoRibbon:GetWidth() > 400 and DmorphOctoTesting:GetParent() == DmorphOctoRibbon,
	"the skin: emblem over the corner, the notice on a ribbon as wide as its words")
do
	local lit = DmorphOctoResize.lit
	check(lit and not lit:IsShown(), "the corner gem isn't lit until the mouse is on it")
	local oldThis = this
	this = DmorphOctoResize
	DmorphOctoResize:GetScript("OnEnter")()
	check(lit:IsShown(), "the mouse on the gem lights it")
	DmorphOctoResize:GetScript("OnLeave")()
	check(not lit:IsShown(), "and off it goes out")
	this = oldThis
end
check(DmorphOctoBannerArt.texture == "Interface\\AddOns\\DmorphOcto\\media\\art\\banner_page_a" and DmorphOctoBannerTitle:IsShown()
	and DmorphOctoBannerTitle.text == "Races", "a tab without its own mockup banner writes its heading on the plain one")
Mock.Click(DmorphOctoTabHome)
check(DmorphOctoBannerArt.texture == "Interface\\AddOns\\DmorphOcto\\media\\art\\banner_home_a" and not DmorphOctoBannerTitle:IsShown(),
	"My look shows the mockup's banner as drawn (heading, swirl, winged logo)")
Mock.Click(DmorphOctoTabRaces)
-- 4.4.4: one gender's icons at a time; Male / Female switch them.
press(DmorphOctoRacesGender0)
check(DmorphOctoRace4Male:IsShown() and not DmorphOctoRace4Female:IsShown(), "Male shows only the male race icons")
press(DmorphOctoRacesGender1)
check(DmorphOctoRace4Female:IsShown() and not DmorphOctoRace4Male:IsShown(), "Female switches every icon to female")
press(DmorphOctoRace4Female)
check(vh.display == 56, "a portrait morphs into that race (Night Elf female)")
check(DmorphOctoRace4Female.ring.shown and not DmorphOctoRace4Male.ring.shown, "the race you wear is ringed")
check(DmorphOctoRace1Male.ring.shown == false, "other races aren't")
check(DmorphOctoCreatorValue1.text == "yours" and contains(DmorphOctoCreatorTitle.text, "your own face"),
	"with a portrait you keep your own face, skin and hair")
Mock.Tick(0.15)
check(DmorphOctoArt1.texture == "Interface\\DressUpFrame\\DressUpBackground-NightElf1", "the room follows the race")
press(Mock.FindButton("Swap gender"))
check(vh.display == 55, "swap gender works from the window")

local trollLooks = DmorphOcto.GetLooks(8, 0)
press(DmorphOctoRace8Male)
press(DmorphOctoCreatorNext3)
check(vh.display == trollLooks[1][1] and contains(DmorphOctoCreatorTitle.text, "NPC look 1 of"),
	"the first < > starts at the race's plainest NPC look")
local function lookOf(display)
	for i = 1, table.getn(trollLooks) do
		if trollLooks[i][1] == display then
			return trollLooks[i]
		end
	end
end
-- Each < > always moves its own row to the next value the race's NPCs have;
-- other rows change only when no NPC has that value with them, and the
-- status line names them.
local FIELDS = { 2, 3, 4, 5, 6, 8 }
local NAMES = { "skin colour", "face", "hair style", "hair colour", "facial hair", "outfit" }
local function nextValue(f, value)
	local values = DmorphOcto.GetLookValues(8, 0, f)
	for i = 1, table.getn(values) do
		if values[i] == value then
			return values[math.mod(i, table.getn(values)) + 1]
		end
	end
end
local alwaysMoves, namesChanges, quietWhenAlone, clicks = true, true, true, 0
for f = 1, 6 do
	for n = 1, 4 do
		local before = lookOf(vh.display)
		press(getglobal("DmorphOctoCreatorNext" .. f))
		local now = lookOf(vh.display)
		clicks = clicks + 1
		if now[FIELDS[f]] ~= nextValue(f, before[FIELDS[f]]) then
			alwaysMoves = false
		end
		local others = 0
		for g = 1, 6 do
			-- A new face or hair nearly always comes in other clothes, so only
			-- the face and hair rows are named (all of them for the outfit row).
			if g ~= f and now[FIELDS[g]] ~= before[FIELDS[g]] and (f == 6 or g ~= 6) then
				others = others + 1
				if not contains(DmorphOctoFrameStatus.text, NAMES[g]) then
					namesChanges = false
				end
			end
		end
		if others == 0 and contains(DmorphOctoFrameStatus.text, "changed too") then
			quietWhenAlone = false
		end
	end
end
check(alwaysMoves and clicks == 24, "every > click moves its own row to the next value")
check(namesChanges, "when another row has to change, the status line names it")
check(quietWhenAlone, "a click that changes only its row doesn't say anything else changed")
-- StepLook keeps as much as any NPC look allows: no other look with the new
-- value keeps a row it dropped without dropping a more important one.
local WEIGHTS = { 32, 4, 16, 8, 2, 1 }
local function kept(a, b, f)
	local score = 0
	for g = 1, 6 do
		if g ~= f and a[FIELDS[g]] == b[FIELDS[g]] then
			score = score + WEIGHTS[g]
		end
	end
	return score
end
local closest, stepsOK = true, true
for k = 1, table.getn(trollLooks) do
	for f = 1, 6 do
		local to, pos, count, changed = DmorphOcto.StepLook(8, 0, f, k, 1)
		if to then
			local want = nextValue(f, trollLooks[k][FIELDS[f]])
			if trollLooks[to][FIELDS[f]] ~= want or pos < 1 or pos > count then
				stepsOK = false
			end
			local best = kept(trollLooks[to], trollLooks[k], f)
			for j = 1, table.getn(trollLooks) do
				if trollLooks[j][FIELDS[f]] == want and kept(trollLooks[j], trollLooks[k], f) > best then
					closest = false
				end
			end
			for i = 1, table.getn(changed) do
				local g = changed[i]
				if trollLooks[to][FIELDS[g]] == trollLooks[k][FIELDS[g]] then
					stepsOK = false
				end
			end
		end
	end
end
check(stepsOK, "StepLook moves to the next value and reports exactly the rows that changed, for every Troll look")
check(closest, "StepLook picks the look that keeps the most important other rows")
local values = DmorphOcto.GetLookChoices(8, 0, 3, 1)
check(table.getn(values) == table.getn(DmorphOcto.GetLookValues(8, 0, 3)), "every hair style is a choice")
check(contains(DmorphOctoCreatorValue3.text, " of "), "each row shows how many choices it has")
press(DmorphOctoCreatorRandom)
check(lookOf(vh.display) ~= nil, "the dice rolls a random look of that race")
press(DmorphOctoCreatorFavourite)
check(DmorphOcto.IsFavourite(vh.display), "the NPC look you wear can be starred")
press(DmorphOctoOwnLook)
check(vh.display == 1478, "My own look goes back to the race with your own face")

-- Items: click the head slot next to the model, search and pick.
press(DmorphOctoSlot1)
check(DmorphOctoSlot1.locked and DmorphOctoItemSlotLabel.text == "Head", "a slot opens its items")
local itemSearch = DmorphOctoItemSearch
Mock.Type(itemSearch, "first mate")
local itemRow = DmorphOctoItemListRow1
check(itemRow:IsVisible() and itemRow.text.text == "First Mate Hat", "the head list finds the hat")
check(DmorphOctoItemCount.text == "1 item", "one result says \"1 item\"")
-- Hovering an item: your character wearing it, nothing put on.
local itemsBefore = vh.calls
Mock.RunScript(itemRow, "OnEnter")
check(DmorphOctoItemsBox:IsVisible() and DmorphOctoItemsBoxModel.unit == "player"
	and DmorphOctoItemsBoxModel.tried[1] == 2955 and DmorphOctoItemsBoxTitle.text == "First Mate Hat",
	"hovering an item shows your character wearing it")
check(vh.calls == itemsBefore and vh.items[1] == nil, "without putting it on")
Mock.RunScript(itemRow, "OnLeave")
check(DmorphOctoItemsBoxTitle.text == "First Mate Hat", "the box keeps the hovered item when the mouse leaves the row")
press(itemRow)
check(vh.items[1] == 2955, "clicking an item morphs that slot")
do
	-- 2.21.5: the refreshes after a click don't dress the box again (it drew
	-- your character white until the next hover).
	local dressed = DmorphOctoItemsBoxModel.tried
	Mock.Tick(0.4)
	Mock.Click(DmorphOctoTabItems) -- refreshes the tab, as a morph does
	Mock.Tick(1.1)
	check(DmorphOctoItemsBoxModel.tried == dressed and dressed[1] == 2955 and DmorphOctoItemsBoxTitle.text == "First Mate Hat",
		"after a click the box keeps the try-on it has (no reload), named plainly")
end
Mock.Type(itemSearch, "")
-- 2.21.0: Previous / Next under the box wear the item below or above yours.
do
	local function LockedRow()
		for i = 1, 13 do
			local r = getglobal("DmorphOctoItemListRow" .. i)
			if r:IsVisible() and r.locked then
				return tonumber(r.info.text)
			end
		end
	end
	press(DmorphOctoItemsNext)
	Mock.Tick(0.4)
	check(vh.items[1] and vh.items[1] ~= 2955 and LockedRow() == vh.items[1]
		and DmorphOctoItemsBoxTitle.text == DmorphOcto.GetItemCatalog(1).names[DmorphOcto.GetItemCatalog(1).byID[vh.items[1]]],
		"Next wears the next item in the list, scrolls to it and the box shows it")
	press(DmorphOctoItemsPrev)
	Mock.Tick(0.4)
	check(vh.items[1] == 2955 and LockedRow() == 2955, "Previous goes back")
end
-- Hidden slots (Invisible, Birthday suit) show the empty slot, purple, not a question mark.
DmorphOcto.HideItem(6)
Mock.Tick(1.1)
check(DmorphOctoSlot6.icon.texture == "Interface\\Icons\\Spell_Magic_LesserInvisibilty" and DmorphOctoSlot6.glow.shown,
	"a hidden slot shows the invisibility icon, framed")
DmorphOcto.SetItem(6, 0)
do
	-- 25 Dec: hanging waist cloth hides your own tabard, not one you picked; back when the waist piece goes.
	DmorphOcto.SetItem(6, 2957)
	local under = vh.items[19]
	DmorphOcto.SetItem(6, 0)
	check(under == 0 and vh.items[19] == nil, "waist cloth over the tabard hides it, and gives it back")
	DmorphOcto.SetItem(6, 2957)
	DmorphOcto.SetItem(19, 5976)
	local picked = vh.items[19]
	DmorphOcto.SetItem(19, 0)
	check(picked == 5976 and vh.items[19] == 0, "a tabard you picked stays, your own goes under again")
	DmorphOcto.SetItem(6, 0)
	check(vh.items[19] == nil, "and your own is back")
end
press(DmorphOctoItemListRow3)
local locked = {}
for i = 1, 13 do
	if getglobal("DmorphOctoItemListRow" .. i).locked then
		table.insert(locked, i)
	end
end
check(table.getn(locked) == 1 and locked[1] == 3, "only the item you wear is highlighted")
Mock.Click(DmorphOctoItemQuality)
pickMenu("Epic")
local headItems = DmorphOcto.GetItemCatalog(1)
-- Every row shown passes a test (on the catalogue entry), and some are shown.
local function allRows(test)
	local any = false
	for i = 1, 13 do
		local row = getglobal("DmorphOctoItemListRow" .. i)
		if row:IsVisible() then
			any = true
			if not test(headItems.byID[tonumber(row.info.text)]) then
				return false
			end
		end
	end
	return any
end
check(DmorphOctoItemQuality.text == "Epic" and allRows(function(i) return headItems.quality[i] == 4 end),
	"the quality filter shows only epic items")
Mock.Click(DmorphOctoItemSource)
pickMenu("New in OctoWoW")
check(DmorphOctoItemSource.text == "New in OctoWoW" and DmorphOctoItemQuality.text == "Epic"
	and allRows(function(i) return headItems.kind[i] == 2 and headItems.quality[i] == 4 end),
	"and the source filter on top: epic items OctoWoW added")
Mock.Click(DmorphOctoItemSource)
pickMenu("All items")
-- The type filter lists the slot's kinds with counts: epic cloth helmets.
Mock.Click(DmorphOctoItemType)
local typeMenu = {}
for i = 1, 20 do
	local row = getglobal("DmorphOctoMenuRow" .. i)
	if row:IsVisible() then
		table.insert(typeMenu, row.label.text)
	end
end
check(typeMenu[1] == "Any type" and strfind(typeMenu[2] or "", "^Cloth %(%d") and strfind(typeMenu[5] or "", "^Plate %("),
	"the type menu lists the head slot's armour types with counts")
pickMenu(typeMenu[2])
check(DmorphOctoItemType.text == "Cloth" and allRows(function(i) return headItems.types[i] == 401 and headItems.quality[i] == 4 end),
	"Cloth and Epic together: only epic cloth helmets")
check(DmorphOcto.GetItemType(16963) == 404 and DmorphOcto.GetItemType(2955) == 401, "items know their armour type")
Mock.Click(DmorphOctoItemQuality)
pickMenu("Any quality")
Mock.Click(DmorphOctoTabSets)
Mock.Click(DmorphOctoTabItems)
check(DmorphOctoItemType.text == "Cloth", "the slot keeps its type")
Mock.Click(Mock.FindButton(">"))
check(DmorphOctoItemType.text == "Any type", "each slot has its own type")
Mock.Click(Mock.FindButton("<"))
Mock.Click(DmorphOctoItemType)
pickMenu("Any type")
local testItems = 0
for slot, list in pairs({ DmorphOcto.GetItemCatalog(1), DmorphOcto.GetItemCatalog(16) }) do
	for i = 1, list.count do
		if strfind(list.lower[i], "test") and not strfind(list.lower[i], "%atest") and not strfind(list.lower[i], "test%a") then
			testItems = testItems + 1
		end
	end
end
check(testItems == 0, "developer test items aren't listed")
Mock.Click(DmorphOctoItemSlotButton)
pickMenu("Main hand")
check(DmorphOctoItemSlotLabel.text == "Main hand" and contains(DmorphOctoItemCount.text, "NPC weapons included"),
	"the slot menu jumps to any slot")
Mock.Click(DmorphOctoSlot1)
Mock.Type(itemSearch, "first mate")
press(itemRow)
check(DmorphOctoSlot1.icon.texture == "Interface\\Icons\\INV_Misc_Bandana_03" and DmorphOctoSlot1.glow.shown,
	"the slot shows the morphed item's icon")
Mock.RunScript(DmorphOctoSlot1, "OnEnter")
check(contains(table.concat(GameTooltip.lines, "\n"), "First Mate Hat"), "the slot tooltip names the item")
Mock.Click(Mock.FindButton(">"))
check(DmorphOctoItemSlotLabel.text == "Shoulder", "> moves to the next slot")
Mock.Click(DmorphOctoSlot1, "RightButton")
pickMenu("Your own gear")
check(vh.items[1] == nil, "right-click, Your own gear: puts your own gear back in that slot")
check(DmorphOctoSlot5.icon.texture == "Interface\\Icons\\INV_Chest_Plate01", "unmorphed slots show your gear")
Mock.Click(DmorphOctoSlot1)
Mock.Type(DmorphOctoItemID, "2955")
press(Mock.FindButton("Apply"))
check(vh.items[1] == 2955, "typing an item ID and pressing Apply works")
check(not DmorphOctoItemSheath:IsVisible(), "armour slots have no Sheathe button")
Mock.Click(DmorphOctoSlot16)
check(DmorphOctoItemSheath:IsVisible() and DmorphOctoItemSheath.text == "Sheathe: as it is",
	"the main hand has a Sheathe button")
Mock.Click(DmorphOctoSlot1)

-- Slutmog tab (2.19.0): revealing pieces of every slot; slot buttons narrow it.
Mock.Click(DmorphOctoTabSlutmog)
Mock.Click(DmorphOctoSlutmogShow4)
Mock.Type(DmorphOctoSlutmogSearch, "barbaric loincloth")
check(DmorphOctoSlutmogListRow1:IsVisible() and DmorphOctoSlutmogListRow1.text.text == "Barbaric Loincloth"
	and DmorphOctoSlutmogListRow1.info.text == "Legs", "the Slutmog tab lists a revealing piece with its slot")
press(DmorphOctoSlutmogListRow1)
check(vh.items[7] == 3309, "clicking it wears it in its slot")
Mock.Type(DmorphOctoSlutmogSearch, "")
Mock.Click(DmorphOctoSlutmogShow6)
check(DmorphOctoSlutmogListRow1:IsVisible() and contains(DmorphOctoSlutmogListRow1.text.text, "Unseen Fashion"),
	"Unseen lists the invisible pieces the item data knows (4.2.0 item lists from the game's cache)")
Mock.Click(DmorphOctoSlutmogShow1)
press(DmorphOctoBirthdaySuit)
check(vh.items[5] == 0 and vh.items[7] == 0 and vh.items[1] == 0, "Birthday suit (by Reset view) leaves every armour slot bare")
for _, slot in ipairs(DmorphOcto.SLUTMOG_SLOTS) do
	DmorphOcto.SetItem(slot, 0)
end
DmorphOcto.SetItem(1, 2955)

-- Sets: wear every piece at once.
Mock.Click(DmorphOctoTabSets)
Mock.Type(DmorphOctoSetSearch, "battlegear of wrath")
check(DmorphOctoSetListRow1:IsVisible() and DmorphOctoSetListRow1.text.text == "Battlegear of Wrath",
	"the sets tab finds a set")
Mock.RunScript(DmorphOctoSetListRow1, "OnEnter")
check(contains(table.concat(GameTooltip.lines, "\n"), "Breastplate of Wrath"), "hovering a set lists its pieces")
check(DmorphOctoSetsBox:IsVisible() and DmorphOctoSetsBoxStatus.text == "Loading from the server..."
	and contains(" " .. table.concat(Mock.itemRequests, " ") .. " ", " 16966 "),
	"and shows you wearing it: pieces the game hasn't seen yet are asked for")
Mock.serverItems[16966] = { "Breastplate of Wrath", 4, "INVTYPE_CHEST" }
Mock.Tick(0.3)
local triedWrath = false
for _, id in ipairs(DmorphOctoSetsBoxModel.tried) do
	if id == 16966 then
		triedWrath = true
	end
end
check(triedWrath, "and put on once they arrive")
Mock.RunScript(DmorphOctoSetListRow1, "OnLeave")
Mock.serverItems[16966] = nil
press(DmorphOctoSetListRow1)
check(vh.items[5] == 16966 and vh.items[1] == 16963 and contains(DmorphOctoFrameStatus.text, "Battlegear of Wrath"),
	"clicking a set wears its pieces")
Mock.Type(DmorphOctoSetSearch, "")
Mock.Click(DmorphOctoSetSource)
pickMenu("New in OctoWoW")
check(DmorphOctoSetSource.text == "New in OctoWoW" and DmorphOctoSetListRow1:IsVisible(), "OctoWoW's own sets can be listed")
Mock.Click(DmorphOctoSetSource)
pickMenu("All sets")
Mock.Click(DmorphOctoSetType)
pickMenu("Plate (", true)
local setCatalog = DmorphOcto.GetSetCatalog()
Mock.Type(DmorphOctoSetSearch, "battlegear of wrath")
check(DmorphOctoSetType.text == "Plate" and DmorphOctoSetListRow1.text.text == "Battlegear of Wrath",
	"the set type filter finds plate sets")
Mock.Type(DmorphOctoSetSearch, "vestments of transcendence")
check(not DmorphOctoSetListRow1:IsVisible(), "and leaves out the cloth ones")
Mock.Type(DmorphOctoSetSearch, "")
Mock.Click(DmorphOctoSetType)
pickMenu("Any type")
-- A set's type is the armour most of its pieces are made of (a cloth cloak
-- doesn't make a plate set cloth).
local majority, mixed = true, 0
for i = 1, setCatalog.count do
	local counts, best = {}, nil
	for k = 1, table.getn(setCatalog.pieces[i]) do
		local kind = DmorphOcto.GetItemType(setCatalog.pieces[i][k])
		if kind and kind >= 401 and kind <= 404 then
			counts[kind] = (counts[kind] or 0) + 1
		end
	end
	local n = 0
	for kind, c in pairs(counts) do
		n = n + 1
		if not best or c > counts[best] then
			best = kind
		end
	end
	if n > 1 then
		mixed = mixed + 1
	end
	if setCatalog.types[i] and counts[setCatalog.types[i]] ~= counts[best] then
		majority = false
	end
end
check(majority and mixed > 0, "a set's type is its most common armour, also in sets of mixed armour")
DmorphOcto_ResetAll()
Mock.Tick(0.4)
say(".item 1 2955")

-- Wardrobe: save, reset, load, delete.
Mock.Click(DmorphOctoTabWardrobe)
say(".race 4")
check(DmorphOctoOutfitListRow1:IsVisible() == false, "the wardrobe starts empty")
Mock.Type(DmorphOctoOutfitName, "Elf Pirate")
Mock.Click(Mock.FindButton("Save current look"))
local outfit = DmorphOctoAccount.outfits["Elf Pirate"]
check(outfit and outfit.race == 4 and outfit.gender == 0 and outfit.items[1] == 2955,
	"saving stores the current look")
local outfitRow = DmorphOctoOutfitListRow1
check(outfitRow:IsVisible() and outfitRow.text.text == "Elf Pirate" and contains(outfitRow.info.text, "Night Elf male"),
	"the wardrobe lists the outfit with a summary")
press(Mock.FindButton("Reset Everything"))
check(vh.display == 49 and vh.items[1] == nil, "reset everything from the window")
Mock.Click(outfitRow)
check(outfitRow.locked, "clicking an outfit selects it")
press(Mock.FindButton("Load"))
check(vh.display == 55 and vh.items[1] == 2955, "load puts the outfit back on")
DmorphOcto_ResetAll()
press(outfitRow)
check(vh.display == 55, "clicking the selected outfit again puts it on")

-- Resizing: drag the corner grip.
Mock.cursorX = 100
Mock.RunScript(DmorphOctoResize, "OnMouseDown")
Mock.cursorX = 100 + 846 * 0.25
Mock.Tick(0.1)
Mock.RunScript(DmorphOctoResize, "OnMouseUp")
check(DmorphOctoFrame.scale > 1.2 and DmorphOctoFrame.scale < 1.3 and DmorphOctoAccount.ui.scale == DmorphOctoFrame.scale,
	"dragging the grip makes the window bigger, and the size is remembered")
Mock.cursorX = 100
Mock.RunScript(DmorphOctoResize, "OnMouseDown")
Mock.cursorX = 100 - 846 * 5
Mock.Tick(0.1)
Mock.RunScript(DmorphOctoResize, "OnMouseUp")
check(DmorphOctoFrame.scale == 0.6, "it can't get smaller than 60%")

-- Survives /reload and a fresh login.
loadUI()
check(vh.display == 55 and vh.items[1] == 2955, "the look survives /reload")
slash("")
check(DmorphOctoModelGrid:IsVisible(), "the window opens in the view you left it in")
check(DmorphOctoFrame.scale == 0.6, "and at the size you left it")
check(DmorphOcto.IsFavourite(4527) and DmorphOcto.IsFavourite(4527, true), "favourites survive /reload")
Mock.Click(DmorphOctoTabWardrobe)
check(DmorphOctoOutfitListRow1:IsVisible() and DmorphOctoOutfitListRow1.text.text == "Elf Pirate",
	"saved outfits survive /reload")

-- Looking up OctoWoW items in the background, once the login has settled.
Mock.Tick(16)
Mock.Tick(0.3)
local asked = Mock.itemRequests[1]
check(asked ~= nil, "unknown OctoWoW items are asked about after login")
Mock.serverItems[asked] = { "Helm of Testing", 4, "INVTYPE_HEAD" }
Mock.Fire("ITEM_DATA_LOAD_RESULT", asked, 1)
Mock.Tick(0.3)
check(type(DmorphOctoAccount.itemInfo[asked]) == "string" and DmorphOcto.GetItemCatalog(1).byID[asked] ~= nil,
	"an answer puts the item in its slot's list, saved for next time")
local second = Mock.itemRequests[2]
Mock.Fire("ITEM_DATA_LOAD_RESULT", second, nil)
Mock.Tick(0.3)
check(DmorphOctoAccount.itemInfo[second] == false, "items the server doesn't have aren't asked about again")
local left = DmorphOcto.GetLookupStatus()
check(left > 0, "the lookup reports how many are left")

newClient(49)
loadUI()
check(vh.display == 55 and vh.items[1] == 2955, "the look comes back after logging in again")
check(DmorphOcto.GetItemCatalog(1).byID[asked] ~= nil, "looked-up items are still there after logging in")

slash("")
Mock.Click(DmorphOctoTabWardrobe)
Mock.Click(DmorphOctoOutfitListRow1)
Mock.Click(Mock.FindButton("Delete"))
check(Mock.popups[1] and Mock.popups[1].which == "DMORPHOCTO_DELETE_OUTFIT", "delete asks first")
StaticPopupDialogs["DMORPHOCTO_DELETE_OUTFIT"].OnAccept()
check(DmorphOctoAccount.outfits["Elf Pirate"] == nil and not DmorphOctoOutfitListRow1:IsVisible(),
	"confirming deletes the outfit")

-- Closing and the minimap button.
Mock.Click(DmorphOctoFrameClose)
check(not DmorphOctoFrame:IsVisible(), "the close button hides the window")
Mock.Click(DmorphOctoMinimapButton)
check(DmorphOctoFrame:IsVisible(), "the minimap button opens the window")
Mock.cursorX, Mock.cursorY = 600, 400
Mock.RunScript(DmorphOctoMinimapButton, "OnDragStart")
Mock.Tick(0.1)
Mock.RunScript(DmorphOctoMinimapButton, "OnDragStop")
check(DmorphOctoAccount.minimap.x == 80 and DmorphOctoAccount.minimap.y == 0,
	"dragging moves the minimap button around the edge")
DmorphOcto_ToggleUI()
check(not DmorphOctoFrame:IsVisible(), "the key binding closes the window")

-- Without ClassicAPI there are no previews: the models tab is a list, and the
-- grid is still chosen for when ClassicAPI is back.
Mock.classicAPI = nil
loadUI()
slash("")
check(DmorphOctoModelListRow1:IsVisible() and not DmorphOctoModelGrid:IsVisible() and not DmorphOctoModelView:IsVisible(),
	"without ClassicAPI the models tab is a list")
Mock.RunScript(DmorphOctoModelListRow1, "OnEnter")
check(DmorphOctoModelsBoxStatus.text == "3D previews need ClassicAPI.", "and the box says previews need ClassicAPI")
check(DmorphOctoAccount.ui.list == false, "the grid stays chosen for later")
DmorphOcto_ToggleUI()

------------------------------------------------------------------------------
do
	local toc, version = io.open("DmorphOcto.toc"), nil
	if toc then
		_, _, version = string.find(toc:read("*a"), "## Version: ([%d%.]+)")
		toc:close()
	end
	check(version == DmorphOcto.VERSION, "the .toc and the code have the same version")
end

-- Saved data from older versions or hand edits

newClient(49)
DmorphOctoDB = { display = "x", race = 42, gender = 7, items = { [2] = 5, [1] = -3, [5] = 10 } }
DmorphOctoAccount = { outfits = { good = { race = 2, items = { [1] = "2955" } }, [3] = {}, bad = "x" },
	favourites = { { id = "4527" }, { id = 4527 }, { id = 0 }, "x", { id = 5, mount = 1 } } }
loadUI()
check(DmorphOctoDB.display == nil and DmorphOctoDB.race == nil, "bad body values are dropped")
check(DmorphOctoDB.items[2] == nil and DmorphOctoDB.items[1] == nil and DmorphOctoDB.items[5] == 10,
	"only valid item morphs are kept")
check(vh.items[5] == 10 and vh.display == 49, "valid saved items are applied")
check(DmorphOctoAccount.outfits.good.items[1] == 2955 and DmorphOctoAccount.outfits[3] == nil
	and DmorphOctoAccount.outfits.bad == nil, "bad outfits are dropped, good ones cleaned up")
check(table.getn(DmorphOctoAccount.favourites) == 2 and DmorphOctoAccount.favourites[1].id == 4527
	and DmorphOctoAccount.favourites[2].mount == true, "favourites are cleaned up: numbers, once each")

newClient(49)
DmorphOctoDB = { display = "4527", items = { [1] = "2955" } }
loadUI()
check(DmorphOctoDB.display == 4527 and DmorphOctoDB.items[1] == 2955,
	"numeric strings in saved variables become numbers")
check(vh.display == 4527 and vh.items[1] == 2955, "normalised saved morphs are applied")

-- A female Goblin: .gender without a race morph uses the native race.
newClient(6895)
DmorphOctoDB = nil
loadUI()
say(".gender")
check(vh.display == 6894, ".gender on a native Goblin female gives Goblin male")

------------------------------------------------------------------------------
-- Sharing: DMorph users see each other's morphs, with as few messages as
-- possible and none in any chat window.

newClient(49)
DmorphOctoDB, DmorphOctoAccount = nil, nil
Mock.channels.dmorphocto = 5 -- 1.7's channel, joined last session
loadUI()
ChatFrame1.channelList[2] = "DmorphShare" -- as if someone had /join'ed it
local function wait(seconds)
	for n = 1, math.ceil(seconds / 0.25) do
		Mock.Tick(0.25)
	end
end
local function said(list, part, distribution)
	local found, count = nil, 0
	for i = 1, table.getn(list) do
		local m = list[i]
		if contains(m.msg or m.text, part) and (not distribution or m.distribution == distribution) then
			found, count = m, count + 1
		end
	end
	return found, count
end
local function channelSays(part)
	return said(Mock.channelSent, part)
end
local function addonSays(part, distribution)
	return said(Mock.addonSent, part, distribution)
end
local function quiet()
	Mock.channelSent, Mock.addonSent = {}, {}
end
-- A message on the DMorph channel, with 1.12's CHAT_MSG_CHANNEL arguments.
local function hear(sender, text)
	Mock.Fire("CHAT_MSG_CHANNEL", "DMO2 " .. text, sender, "", "6. DmorphShare", "", "", 0, 6, "DmorphShare")
end
-- A channel question from someone standing near you (on your mouseover), as answers now need.
local function ask(sender, text)
	local before = Mock.units.mouseover
	Mock.units.mouseover = { name = sender, guid = "0x00000000000E0001", friendly = true, display = 52 }
	hear(sender, text)
	Mock.units.mouseover = before
end
local function hearAddon(sender, text, distribution)
	Mock.Fire("CHAT_MSG_ADDON", "DMO2", text, distribution, sender)
end
local function morphOf(guid)
	return vh.others[guid] or { items = {} }
end
-- The same fingerprint Share.lua puts on a look.
local function fingerprint(look)
	local h, digits, text = 5381, "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", ""
	for i = 1, string.len(look) do
		h = math.mod(h * 33 + string.byte(look, i), 1679609)
	end
	while h > 0 do
		text = string.sub(digits, math.mod(h, 36) + 1, math.mod(h, 36) + 1) .. text
		h = math.floor(h / 36)
	end
	return text == "" and "0" or text
end
-- 4527 is "3HR" in base 36, 2955 "2A3", 10 "A"; slot 1 is "a", slot 5 "e".

wait(2)
check(Mock.channels.dmorphshare == nil, "the channel is joined once the login has settled")
wait(10)
check(Mock.channels.dmorphshare == 6 and Mock.channels.dmorphocto == nil,
	"DMorph joins its own channel and leaves 1.7's")
check(ChatFrame1.channelList[2] == nil and ChatFrame1.channelList[1] == "General",
	"and keeps it out of the chat windows")
check(table.getn(Mock.channelSent) == 0 and table.getn(Mock.addonSent) == 0,
	"logging in alone sends nothing: anyone who sees you asks")

-- Nothing of the channel reaches a chat window, whatever it listens to.
Mock.shown = {}
arg1, arg4, arg9 = "DMO2 L 0 0 - -", "6. DmorphShare", "DmorphShare"
ChatFrame_OnEvent("CHAT_MSG_CHANNEL")
arg1 = "YOU_JOINED"
ChatFrame_OnEvent("CHAT_MSG_CHANNEL_NOTICE")
arg1, arg4, arg9 = "hello", "1. General", "General"
ChatFrame_OnEvent("CHAT_MSG_CHANNEL")
arg1, arg4, arg9 = nil, nil, nil
check(table.getn(Mock.shown) == 1 and Mock.shown[1].msg == "hello",
	"the channel's messages and notices are hidden, other channels still show")

say(".morph 4527")
say(".item head 2955")
wait(3)
check(table.getn(Mock.channelSent) == 0 and table.getn(Mock.sent) == 0,
	"with no DMorph users around, your changes go nowhere")

-- Someone else's morph shows on them once you have a unit token for them.
local ally = "0x00000000000A0001"
Mock.units.target = { name = "Ally", guid = ally, friendly = true, display = 50 }
hear("Ally", "L 3HR 0 a2A3eA " .. ally)
check(morphOf(ally).display == 4527 and morphOf(ally).items[1] == 2955 and morphOf(ally).items[5] == 10,
	"a DMorph user you target shows their morph and items")
hear("Ally", "L ZZZZZ 0 - " .. ally)
wait(1.5)
check(morphOf(ally).display == nil and morphOf(ally).items[1] == nil,
	"a display ID the client doesn't have is ignored, and dropped items come off")
hear("Ally", "L 3HR 3HR - " .. ally)
wait(1.5)
check(morphOf(ally).display == 4527 and morphOf(ally).mount == nil,
	"a mount skin isn't put on through the target (it couldn't come off when they dismount)")
hear("Ally", "L 4527 0 1:2955 -")
wait(0.5)
check(morphOf(ally).display == 4527, "messages that don't read as a look are ignored")
Mock.units.mouseover = { name = "Foe", guid = "0x00000000000B0001", friendly = false, display = 50 }
hear("Foe", "L 3HR 0 - -")
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
check(vh.others["0x00000000000B0001"] == nil, "hostile players aren't morphed, and nothing errors")
Mock.units.mouseover = nil

-- Ally is around with DMorph, so your changes now go out: once they stand
-- still, in one message.
quiet()
say(".item head 0")
wait(0.5)
say(".item head 2955")
say(".item chest 10")
wait(0.75)
check(table.getn(Mock.channelSent) == 0, "changes wait until they stand still")
wait(1)
local sent, count = channelSays("DMO2 L 3HR 0 a2A3eA -")
check(sent and sent.channel == 6 and count == 1 and table.getn(Mock.channelSent) == 1,
	"then go to the channel in one short message")
check(table.getn(Mock.sent) == 0, "nothing is said in any chat you can see")
quiet()
for n = 1, 8 do
	say(".item chest " .. (10 + n))
	wait(0.5)
end
wait(1.5)
check(table.getn(Mock.channelSent) == 2, "changing gear nonstop still sends at most every few seconds")
say(".item chest 10")
wait(2)

-- In a group, party tokens stay put, so mount skins come and go with them.
local pal = "0x00000000000C0001"
Mock.party = 1
Mock.units.party1 = { name = "Pal", guid = pal, friendly = true, display = 51 }
hearAddon("Pal", "L 0 3HR - -", "PARTY")
check(morphOf(pal).mount == 4527 and morphOf(pal).display == nil, "a party member's mount skin shows while they ride")
hearAddon("Pal", "M 0", "PARTY")
check(morphOf(pal).mount == nil, "and comes off when they dismount, from a tiny message")
hearAddon("Pal", "M 3HR", "PARTY")
check(morphOf(pal).mount == 4527, "and goes on again")
hearAddon("Pal", "M 0", "PARTY")
quiet()
Mock.Fire("PARTY_MEMBERS_CHANGED")
wait(2)
check(addonSays("L 3HR 0 a2A3eA", "PARTY") and table.getn(Mock.channelSent) == 0,
	"joining a group sends your look to it, hidden, and not to the channel")

-- With only your group around, changes are hidden addon messages.
Mock.units.target = nil
wait(181)
quiet()
say(".item chest 0")
wait(2)
check(addonSays("L 3HR 0 a2A3", "PARTY") and table.getn(Mock.channelSent) == 0,
	"with only group members around, changes go to the group alone")

-- Guild mates around you hear through the guild, not the channel.
Mock.guild = { "Tester", "Guildie" }
wait(125)
check(Mock.rosterRequests > 0, "the guild list is asked for")
Mock.Fire("GUILD_ROSTER_UPDATE")
local guildie = "0x00000000000F0001"
Mock.units.mouseover = { name = "Guildie", guid = guildie, friendly = true, display = 54 }
hearAddon("Guildie", "L 3HR 0 - -", "GUILD")
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
check(morphOf(guildie).display == 4527, "a guild mate's morph comes through the guild")
quiet()
say(".item chest 10")
wait(2)
check(addonSays("L 3HR 0 a2A3eA", "GUILD") and addonSays("L 3HR 0 a2A3eA", "PARTY")
	and table.getn(Mock.channelSent) == 0, "and they hear your changes through the guild")
Mock.units.mouseover = nil

-- New faces are asked about, a few at a time, and not again for a while.
quiet()
Mock.units.mouseover = { name = "Stranger", guid = "0x00000000000D0001", friendly = true, display = 52 }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
wait(4)
check(channelSays("DMO2 Q Stranger"), "a friendly player you don't know is asked about")
quiet()
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
wait(4)
check(table.getn(Mock.channelSent) == 0, "and not asked about again soon")
Mock.units.mouseover = { name = "Newbie", guid = "0x00000000000D0002", friendly = true, display = 52 }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
hear("Someone", "Q Newbie")
wait(4)
check(table.getn(Mock.channelSent) == 0, "nor when someone else just asked the same on the channel")
Mock.units.mouseover = nil

-- Only players near you are asked.
quiet()
Mock.units.mouseover = { name = "Faraway", guid = "0x00000000000D0003", friendly = true, display = 52, distant = true }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
wait(12)
check(table.getn(Mock.channelSent) == 0, "a player you can see but who is out of range isn't asked")
Mock.units.mouseover = nil
Mock.units.targettarget = { name = "Bystander", guid = "0x00000000000D0004", friendly = true, display = 52 }
wait(12)
check(table.getn(Mock.channelSent) == 0, "nor is whoever your target is targeting")
Mock.units.targettarget = nil
check(DmorphOctoAccount.noDmorph.OctoWoW.Stranger and DmorphOctoAccount.noDmorph.OctoWoW.Newbie,
	"players who didn't answer are remembered as having no DMorph")

-- Questions about you: the whole look, or just its fingerprint if the asker
-- already has it. One answer covers everyone who asked.
local look = "3HR 0 a2A3eA"
quiet()
ask("Someone", "Q Bob,Tester")
ask("Other", "Q Tester:" .. fingerprint(look))
wait(4)
sent, count = channelSays("DMO2 L " .. look)
check(sent and count == 1 and table.getn(Mock.channelSent) == 1, "a question about you is answered once")
quiet()
ask("Other", "Q Tester:" .. fingerprint(look))
wait(4)
check(channelSays("DMO2 H " .. fingerprint(look)) and table.getn(Mock.channelSent) == 1,
	"an asker with your current look gets only its fingerprint")
-- 3.2.7 (review): a channel question is answered only for someone near, and never for a list of many names.
quiet()
hear("Faraway", "Q Tester")
wait(4)
check(table.getn(Mock.channelSent) == 0, "a channel question from someone not near you isn't answered")
quiet()
ask("Someone", "Q A,B,C,D,E,Tester")
wait(4)
check(table.getn(Mock.channelSent) == 0, "nor one naming more than five players")
quiet()
SendChatMessage(".race tonight?", "GUILD")
check(Mock.sent[table.getn(Mock.sent)] == ".race tonight?", "a dot word in guild chat goes out as chat, not a command")
quiet()
hearAddon("Pal", "Q Tester:" .. fingerprint(look), "PARTY")
wait(4)
check(addonSays("H " .. fingerprint(look), "PARTY") and table.getn(Mock.channelSent) == 0,
	"a question from the group is answered in the group")

-- A player who leaves your sight is built afresh without their look when
-- they come back: it goes straight back on.
hearAddon("Pal", "L 3HR 0 a2A3 -", "PARTY")
check(morphOf(pal).display == 4527, "a party member's model shows")
Mock.units.party1.far = true
wait(0.5)
vh.others[pal] = nil -- the game drops their model while they're away
Mock.units.party1.far = nil
wait(0.3)
check(morphOf(pal).display == 4527 and morphOf(pal).items[1] == 2955,
	"back in sight, their look is on again within a fifth of a second")

-- Your mount skin goes out the moment it goes on, and when it comes off.
say(".mount 4527")
wait(2)
quiet()
vh.serverMount = 10671
Mock.buffs = { "Interface\\Icons\\Ability_Mount_Undeadhorse" }
wait(0.3)
check(channelSays("DMO2 M 3HR"), "mounting sends your mount skin at once, in a tiny message (players who asked about you hear it)")
quiet()
vh.serverMount = 0
Mock.buffs = {}
wait(0.3)
check(channelSays("DMO2 M 0"), "and dismounting sends that it's off")
say(".mount 0")

-- SuperWoW: GUIDs work as unit tokens, so players need no target or mouseover.
Mock.superWoW, Mock.playerGUID = true, "0x0000000000000042"
local far = "0x00000000000E0001"
Mock.units.nearby = { name = "Far", guid = far, friendly = true, display = 53 }
hear("Far", "L 3HR 3HR - " .. far)
check(morphOf(far).display == 4527 and morphOf(far).mount == 4527, "with SuperWoW a player's GUID is enough")
quiet()
say(".item head 0")
wait(3)
check(channelSays("DMO2 L 3HR 0 eA 0x0000000000000042"), "and your messages carry your GUID")
Mock.superWoW = nil

-- Your changes only reach DMorph users in range.
Mock.units.nearby = nil
Mock.units.target = { name = "Ally", guid = ally, friendly = true, display = 50, distant = true }
Mock.Fire("PLAYER_TARGET_CHANGED")
wait(61)
quiet()
say(".item head 2955")
wait(3)
check(not channelSays("DMO2 L") and morphOf(ally).display == 4527,
	"a DMorph user in sight but out of range still shows their look, but doesn't get your changes")
Mock.units.target.distant = nil
wait(0.5)
quiet()
say(".item head 0")
wait(3)
check(channelSays("DMO2 L 3HR 0 eA"), "once they come into range, your changes reach them")

-- Sizes are shared too (put on with DmorphHelper).
local sized = {}
function DmorphHelper_SetScale(unit, scale)
	local u = Mock.Unit(unit)
	if not u then
		error("Unit not found.")
	end
	sized[u.guid] = scale
end
function DmorphHelper_GetScale(unit)
	return 1
end
hear("Ally", "L 3HR 0 - " .. ally .. " s150")
check(sized[ally] == 1.5 and morphOf(ally).display == 4527, "a DMorph user's size shows on them")
hear("Ally", "S 50")
check(sized[ally] == 0.5, "a size message changes only the size")
hear("Ally", "S 100")
check(sized[ally] == 1, "and their own size goes back when they reset it")
hear("Ally", "L 3HR 0 - " .. ally)
check(sized[ally] == 1, "a look without a size (or from DMorph before 2.6) means normal size")
-- 3.2.7 (review): at most twice as big, at least half, and no virtual items in the plain part.
hear("Ally", "S 1000")
check(sized[ally] == 1, "a size over 200% from someone else is ignored")
hear("Ally", "L 3HR 0 aJ2DS " .. ally)
check(morphOf(ally).items[1] == nil, "a virtual item ID in someone's plain look isn't put on")
hear("Ally", "L 3HR 0 - " .. ally)
quiet()
DmorphOctoDB.scale = 2
say(".item head 0") -- any change tells the sharing code
wait(3)
check(channelSays("DMO2 S 200"), "your size goes out to DMorph users around you")
quiet()
ask("Someone", "Q Tester")
wait(4)
check(channelSays(" s200"), "and with your look when someone asks")
DmorphOctoDB.scale = nil
say(".item head 0")
wait(3)
-- 2.23.0: weapon glows are shared too (user: "weapon glows are not sharing").
;(function()
	local others = {} -- guid -> slot -> { permanent, temporary }
	local ownGet, ownSet = DmorphHelper_GetItemEnchants, DmorphHelper_SetItemEnchants
	function DmorphHelper_GetItemEnchants(unit, slot)
		local u = Mock.Unit(unit)
		if not u then
			error("Unit not found.")
		end
		local e = (others[u.guid] or {})[slot] or { 7, 0 } -- their real enchant: 7
		return e[1], e[2], 0
	end
	function DmorphHelper_SetItemEnchants(unit, slot, permanent, temporary)
		local u = Mock.Unit(unit)
		if not u then
			error("Unit not found.")
		end
		others[u.guid] = others[u.guid] or {}
		others[u.guid][slot] = { permanent, temporary }
	end
	local function b36(n)
		local digits, text = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", ""
		while n > 0 do
			text = string.sub(digits, math.mod(n, 36) + 1, math.mod(n, 36) + 1) .. text
			n = math.floor(n / 36)
		end
		return text == "" and "0" or text
	end
	local glow = DmorphOcto.GetGlows().enchant[1]
	local function shown(slot)
		local e = (others[ally] or {})[slot]
		return e and e[1]
	end
	hear("Ally", "L 3HR 0 - " .. ally .. " gp" .. b36(glow))
	check(shown(16) == glow and morphOf(ally).display == 4527, "a DMorph user's weapon glow shows on them")
	others[ally][16] = { 7, 0 } -- the server resends their weapon (a weapon swap)
	wait(0.5)
	check(shown(16) == glow, "and goes back on when the game puts their own enchant back")
	hear("Ally", "G -")
	wait(0.5)
	check(shown(16) == 7, "a G message without glows puts their own enchant back")
	hear("Ally", "G gp" .. b36(999999))
	wait(0.5)
	check(shown(16) == 7, "a glow this game doesn't have (another ported pack) isn't put on")
	hear("Ally", "L 3HR 0 - " .. ally .. " s150 gq" .. b36(glow))
	check(shown(17) == glow, "a glow token after the size token is read too")
	quiet()
	DmorphOctoDB.glows[16] = glow
	say(".item head 0") -- any change tells the sharing code
	wait(3)
	check(channelSays("DMO2 G gp" .. b36(glow)), "your weapon glow goes out to DMorph users around you")
	quiet()
	ask("Someone", "Q Tester")
	wait(4)
	check(channelSays(" gp" .. b36(glow)), "and with your look when someone asks")
	DmorphOctoDB.glows[16] = nil
	say(".item head 0")
	wait(3)
	DmorphHelper_GetItemEnchants, DmorphHelper_SetItemEnchants = ownGet, ownSet
end)()
-- Picked missiles (2.36.0, DmorphHelper v19): a "b" token, the spell visual in base 36.
do
local shotOf = {}
function DmorphHelper_SetUnitShotVisual(unit, visual)
	local u = Mock.Unit(unit)
	shotOf[u.guid] = visual ~= 0 and visual or nil
end
hear("Ally", "L 3HR 0 - " .. ally .. " b2GC") -- 3180, Aimed Shot
check(shotOf[ally] == 3180, "a DMorph user's picked missile goes on them")
hear("Ally", "B 0")
check(shotOf[ally] == nil, "and comes off when they go back to their weapon's own")
hear("Ally", "L 3HR 0 - " .. ally .. " bZZZZ")
check(shotOf[ally] == nil, "a missile this client doesn't fly is ignored")
DmorphHelper_SetUnitShotVisual = nil
end
hear("Ally", "L 3HR 3HR - " .. ally) -- Ally's look as the tests below remember it
DmorphHelper_SetScale, DmorphHelper_GetScale = nil, nil
Mock.units.target = nil

-- Looks are remembered: after a /reload a known player shows at once, and is
-- only asked whether they changed.
loadUI()
quiet()
Mock.units.target = { name = "Ally", guid = ally, friendly = true, display = 50 }
Mock.Fire("PLAYER_TARGET_CHANGED")
check(morphOf(ally).display == 4527, "a remembered player's look goes on at once")
wait(10)
check(channelSays("DMO2 Q Ally:" .. fingerprint("3HR 3HR -")), "and they are asked with its fingerprint")
hear("Ally", "H " .. fingerprint("3HR 3HR -") .. " " .. ally)
wait(25)
check(morphOf(ally).display == 4527, "a matching fingerprint keeps it")
DmorphOctoAccount.peerCache.OctoWoW.Gone = { look = "3HR 0 -", guid = "0x0000000000100001", seen = Mock.now }
Mock.units.mouseover = { name = "Gone", guid = "0x0000000000100001", friendly = true, display = 55 }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
check(morphOf("0x0000000000100001").display == 4527, "another remembered player shows")
wait(30)
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
check(morphOf("0x0000000000100001").display == nil and DmorphOctoAccount.peerCache.OctoWoW.Gone == nil,
	"but if they don't answer, they're forgotten and their look comes off")
Mock.units.mouseover = nil
hear("Ally", "M 3HR")
quiet()
hear("Ally", "H ZZZZ " .. ally)
wait(4)
check(channelSays("DMO2 Q Ally") and not channelSays("Q Ally:"), "a fingerprint that doesn't match asks for the whole look")
quiet()
Mock.units.mouseover = { name = "Stranger", guid = "0x00000000000D0001", friendly = true, display = 52 }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
wait(12)
check(not channelSays("Stranger"), "a player without DMorph isn't asked again after a /reload")
Mock.now = Mock.now + 86401
loadUI()
wait(15)
quiet()
Mock.units.mouseover = { name = "Stranger", guid = "0x00000000000D0001", friendly = true, display = 52 }
Mock.Fire("UPDATE_MOUSEOVER_UNIT")
wait(4)
check(channelSays("DMO2 Q Stranger"), "but is asked again a day later")
Mock.units.mouseover = nil
Mock.now = Mock.now + 15 * 86400
loadUI()
check(DmorphOctoAccount.peerCache.OctoWoW.Ally == nil, "looks are forgotten after two weeks")

-- Switching it off.
Mock.units.target = { name = "Ally", guid = ally, friendly = true, display = 50 }
hear("Ally", "L 3HR 0 - " .. ally)
wait(12)
quiet()
slash("share off")
wait(2)
check(DmorphOctoAccount.shareOff == true and channelSays("DMO2 L 0 0 -"),
	".share off tells the others to take your morph off")
quiet()
ask("Someone", "Q Tester")
wait(8)
check(table.getn(Mock.channelSent) == 0, "and questions about you go unanswered")
slash("share others off")
wait(1.5)
check(morphOf(ally).display == nil, ".share others off takes their morphs off as you see them")
slash("share")
check(contains(allChat(), "Others see your morph: off") and contains(allChat(), "DMorph users seen: 1")
	and contains(allChat(), "Messages sent this session: 1 on the channel"),
	".share shows the settings, how many DMorph users you've seen and the messages sent")
slash("")
Mock.Click(DmorphOctoShare)
pickMenu("Others see my morph")
check(DmorphOctoAccount.shareOff == nil, "the window's Sharing menu switches it back on")
Mock.Click(DmorphOctoShare)
pickMenu("I see their morphs")
wait(1.5)
check(DmorphOctoAccount.othersOff == nil and morphOf(ally).display == 4527, "and their morphs come back")
DmorphOcto_ToggleUI()
Mock.party = 0
Mock.guild = nil

------------------------------------------------------------------------------
-- Race morphs: the flight map and the spellbook go by your own race.

newClient(49) -- a Human
DmorphOctoDB = nil
loadUI()
local drawnAs, listedAs = {}, nil
TaxiFrame = CreateFrame("Frame", "TaxiFrame")
function TaxiFrame_OnEvent(e)
	table.insert(drawnAs, vh.display)
end
SpellBookFrame = CreateFrame("Frame", "SpellBookFrame")
SpellBookFrame:SetScript("OnShow", function()
	listedAs = vh.display
end)
SpellBookFrame:Hide()
Mock.Fire("PLAYER_LOGIN")
say(".race orc")
check(vh.display == 51, "a race morph to an Orc")
TaxiFrame_OnEvent("TAXIMAP_OPENED") -- Blizzard's flight map handles it first
Mock.Fire("TAXIMAP_OPENED")
check(vh.display == 49 and drawnAs[2] == 49, "the flight map is drawn again with your own race")
say(".morph 4527")
check(vh.display == 49, "a morph picked meanwhile waits for the map to close")
Mock.Fire("TAXIMAP_CLOSED")
check(vh.display == 4527, "closing the map puts the morph on")
say(".race orc")
SpellBookFrame:Show()
check(listedAs == 49 and vh.display == 49, "the spellbook opens with your own race")
SpellBookFrame:Hide()
check(vh.display == 51, "and the race morph comes back when it closes")
say(".race human")
say(".gender")
SpellBookFrame:Show()
check(vh.display == 50, "your own race in the other gender isn't held")
SpellBookFrame:Hide()
say(".morph 4527")
drawnAs = {}
Mock.Fire("TAXIMAP_OPENED")
check(vh.display == 4527 and table.getn(drawnAs) == 0, "nor is a creature morph")
Mock.Fire("TAXIMAP_CLOSED")
TaxiFrame, TaxiFrame_OnEvent, SpellBookFrame = nil, nil, nil

------------------------------------------------------------------------------
-- Chat language: a race morph makes the game speak and list the morph's
-- languages, which the character may not know ("You don't know that language").

newClient(1478) -- a Troll (Horde)
DmorphOctoDB = nil
Mock.faction = "Horde"
-- What the game lists and speaks by default for the race it thinks you are.
local LANGUAGES = {
	[1478] = { { "Orcish", "Troll" }, "Orcish" },
	[49] = { { "Common" }, "Common" },
	[1563] = { { "Common", "Gnomish" }, "Common" },
	[6894] = { { "Orcish", "Goblin" }, "Orcish" },
}
Mock.raceLanguages = function()
	local l = LANGUAGES[vh.display] or LANGUAGES[1478]
	return l[1], l[2]
end
loadUI()
say(".race human")
SendChatMessage("hello", "SAY")
check(Mock.lastLanguage == "Orcish" and Mock.sent[table.getn(Mock.sent)] == "hello",
	"as a Human morph, /say goes out in Orcish instead of Common")
-- 2.26.0 (user: "[Orcish] yo"): the chat window labels what isn't your default language.
check(GetDefaultLanguage() == "Orcish" and GetDefaultLanguage("player") == "Orcish",
	"during a race morph your default language is your own (no [Orcish] label on your own chat)")
SendChatMessage("hello", "GUILD", "Common")
check(Mock.lastLanguage == "Orcish", "a language you don't know is swapped for one you do")
say(".race gnome")
SendChatMessage("hello", "SAY")
check(Mock.lastLanguage == "Orcish", "as a Gnome morph too, though the game lists Common and Gnomish")
SendChatMessage("hello", "SAY", "Gnomish")
check(Mock.lastLanguage == "Orcish", "a Gnome's language picked from the game's menu isn't sent either")
say(".race goblin")
SendChatMessage("hello", "SAY")
check(Mock.lastLanguage == "Orcish", "a Goblin morph speaks Orcish, the Horde's language you know")
SendChatMessage("hello", "SAY", "Troll")
check(Mock.lastLanguage == "Troll", "a language you picked and know is kept")
SendChatMessage("waves", "EMOTE")
check(Mock.lastLanguage == nil, "emotes aren't spoken, so they're left alone")
loadUI() -- VanillaHelpers keeps the morph over a /reload
Mock.Tick(0.6)
SendChatMessage("hello", "SAY", "Goblin")
check(vh.display == 6894 and Mock.lastLanguage == "Orcish" and DmorphOctoDB.languages[2] == "Troll",
	"after a /reload your own languages are read again with your own race showing")
say(".demorph")
SendChatMessage("hello", "SAY")
check(Mock.lastLanguage == "Orcish", "unmorphed, your own default is used")
-- Logging in during a race morph, VanillaHelpers can still show the morph's
-- race and model when DMorph reads your own (user: hostile NPCs and no flight
-- paths until a /reload). The race read cleanly before is kept per character.
check(DmorphOctoDB.ownRace == 8 and DmorphOctoDB.ownGender == 0, "your own race and gender are kept per character")
say(".race human")
local realNative = vh.serverNative
vh.serverNative = 49 -- this login shows the morph's model as your own
loadUI()
Mock.Tick(0.6)
check(DmorphOcto.GetNative() == 8 and DmorphOctoDB.ownRace == 8, "logging in as a Human morph, a Troll is still a Troll")
SendChatMessage("hello", "SAY")
check(Mock.lastLanguage == "Orcish" and DmorphOctoDB.languages[2] == "Troll", "and keeps the Troll's languages")
say(".race orc")
vh.serverNative = 51
loadUI()
Mock.Tick(0.6)
check(DmorphOcto.GetNative() == 8, "also when the morph is a race of your own faction")
vh.serverNative = realNative
say(".demorph")
Mock.raceLanguages, Mock.faction = nil, nil

------------------------------------------------------------------------------
-- Without VanillaHelpers, everything explains what is missing and stays local.

newClient(49)
removeMorphAPI()
DmorphOctoDB = nil
loadUI()
check(contains(allChat(), "VanillaHelpers isn't running") and contains(allChat(), "No client mods are running at all")
	and contains(allChat(), "from OctoLauncher (not WoW.exe)"),
	"missing DLL is reported at login: no client mod runs, so start the game from the launcher")
check(contains(allChat(), "/dmorph check"), "and it points to the setup check")
SUPERWOW_VERSION = "1.5"
slash("dmorph check")
check(contains(allChat(), "VanillaHelpers: |cffff5555NOT WORKING") and contains(allChat(), "only it is missing")
	and contains(allChat(), "Tick the 'vanillaHelpers' mod"),
	"with other client mods running, the check says only VanillaHelpers is missing")
check(contains(allChat(), "SuperWoW: |cff33ff99OK") and contains(allChat(), "ClassicAPI: |cffaaaaaanot running"),
	"and lists the optional parts")
SUPERWOW_VERSION = nil
VANILLAHELPERS_VERSION = 10001
slash("dmorph check")
check(contains(allChat(), "VanillaHelpers v1.0.1 is running, but morphing needs v1.1.0"),
	"an old VanillaHelpers is named, with the version morphing needs")
VANILLAHELPERS_VERSION = nil
say(".morph 4527")
check(table.getn(Mock.sent) == 0 and contains(lastChat(), "VanillaHelpers"),
	"commands without the DLL explain instead of being sent")
slash("help")
check(contains(allChat(), "VanillaHelpers"), "help mentions the missing DLL")
slash("")
check(DmorphOctoFrame:IsVisible() and contains(DmorphOctoFrameStatus.text, "VanillaHelpers"),
	"the window opens and says the DLL is missing")
check(DmorphOctoSetup:IsVisible() and DmorphOctoSetupName1.text == "VanillaHelpers"
	and DmorphOctoSetupState1.text == "Not working" and contains(DmorphOctoSetupText1.text, "OctoLauncher"),
	"and opens the setup check, with how to fix it")
check(contains(DmorphOctoSetupButton.text, "fix me"), "the Setup button is red")
installMorphAPI()
Mock.Click(DmorphOctoSetupRecheck)
check(DmorphOctoSetupState1.text == "OK" and contains(DmorphOctoSetupButton.text, "Setup OK")
	and contains(DmorphOctoSetupSummary.text, "Morphing works"), "Check again sees VanillaHelpers once it runs")
check(contains(DmorphOctoSetupButton.text, "No helper"), "the Setup button says no DmorphHelper is running")
Mock.Click(DmorphOctoSetupClose)
check(not DmorphOctoSetup:IsVisible(), "Close hides the check")
removeMorphAPI()
Mock.Type(DmorphOctoModelSearch, "thrall")
Mock.Click(DmorphOctoModelListRow1)
check(contains(DmorphOctoFrameStatus.text, "VanillaHelpers"), "clicking a model without the DLL explains")

------------------------------------------------------------------------------
-- What tools/build_models.ps1 and build_items.ps1 found can't show in this
-- client (Data/HiddenModels.lua, Data/HiddenItems.lua) is left out everywhere.

newClient(49)
installMorphAPI()
Mock.ResetUI()
-- A ported pack's extra wear (DMorph_Ported\Ported.lua sets it before DMorph loads).
Mock.portedExtraWear = "950040\tWings: Guardian Spirit\t\tpriest_guardianspirit_wings\n"
	.. "950200\tBack: Test Cloak [hu m]\t\tcape_hu_m\n950201\tBack: Test Cloak [ni m]\t\tcape_ni_m\n"
	-- 15 Dec extras audit (Data/ExtraNames.lua): one left out, one renamed, one with a game look's name.
	.. "960950\tHat: Pepe\t\tfx_pepe_aura\n960951\tHeld: Parasol\t\t1h_umbrella_b_01\n960832\tAura: 6018172\t\tx\n960900\tAura: Monk Chi Cocoon\t\tmonk_chicocoon_state\n960901\tBanner: Alliance Flag\t\tallianceflag\n"
Mock.portedExtraRaces = "950200\t1172546:drf,ldf;1172547:mgm\n960950\t1172548:gnm,gnf;1172549:tam\n999999\t5:hum\n"
DmorphOcto_PortedExtraWear = Mock.portedExtraWear
DmorphOcto_PortedExtraRaces, DmorphOcto_PortedExtraRange = Mock.portedExtraRaces, { 1172546, 1172549 }
Mock.LoadAddon("DmorphOcto.toc")
DmorphOcto_HiddenModels, DmorphOcto_HiddenItems = "4527,18088", "2955"
DmorphOcto_CrashModels = "11502"
local shown = DmorphOcto.GetCreatureCatalog()
check(shown.byID[4527] == nil and shown.byID[11121] ~= nil, "hidden models are left out of the model list")
check(shown.byID[11502] == nil and DmorphOcto.IsCrashModel(11502) and not DmorphOcto.IsCrashModel(4527),
	"a model that crashes the game is left out and known as one")
do
	local ok, why = DmorphOcto.SetDisplay(11502)
	check(not ok and why and strfind(why, "crashes"), "and can't be worn: " .. tostring(why))
end
check(DmorphOcto.GetItemCatalog(1).byID[2955] == nil and DmorphOcto.GetItemCatalog(1).count > 100,
	"hidden items are left out of the item lists")
local stillThere = false
local humanLooks = DmorphOcto.GetLooks(1, 1)
for i = 1, table.getn(humanLooks) do
	if humanLooks[i][1] == 18088 then
		stillThere = true
	end
end
check(not stillThere and table.getn(humanLooks) > 100, "hidden NPC looks are left out of the Races tab")


------------------------------------------------------------------------------
-- DmorphHelper.dll: weapon glows and your own skin, face and hair. The fake
-- keeps the player's look and weapon enchants the way the game's fields do,
-- and like the real DLL it survives a /reload. The data is what
-- tests/make_game_fixture.py's game gives tools/build_options.ps1.

local GLOWS = "25\t1900\tCrusader; Holy Power\tHolyGlow\n26\t803\tFiery Weapon\tFireGlow\n"
	.. "28\t20\tFrost\tFrostGlow\n29\t30\t\tHolyGlow\n"
local OPTIONS = {
	["1:0"] = {
		skin = { 0, 1, 2, 3 }, npcSkin = { [3] = true },
		face = { [0] = { 0, 1, 2 }, [1] = { 0 }, [2] = { 0 }, [3] = { 0 } }, npcFace = {},
		hairStyle = { 0, 1, 2 }, npcHairStyle = {},
		hairColour = { [0] = { 0, 1 }, [1] = { 0 }, [2] = { 0 } }, anyHairColour = { 0, 1 }, npcHairColour = {},
		facialHair = { 0, 1, 2 },
	},
	["2:0"] = {
		skin = { 0, 1 }, npcSkin = {},
		face = { [0] = { 0 }, [1] = { 0 } }, npcFace = {},
		hairStyle = { 0, 1 }, npcHairStyle = {},
		hairColour = { [0] = { 0 } }, anyHairColour = { 0 }, npcHairColour = {},
		facialHair = { 0 },
	},
}

local game
local function installHelper(look)
	game = { look = look, real = look, enchants = { [16] = { 803, 0 }, [17] = { 0, 0 }, [18] = { 0, 0 } }, lookWrites = 0,
		scale = 1, race = 1, ownRace = 0, rebuilds = 0,
		weather = { 0, 0 }, serverWeather = { 1, 0.3 }, weatherOn = false, inWorld = true, time = -1, realTime = 600,
		realItems = {} }
	local function whole(v, max)
		return type(v) == "number" and v >= 0 and v <= max and v == math.floor(v)
	end
	function DmorphHelper_Version()
		return 55
	end
	-- v35: a model on another player (game.unitDisplay[guid])
	game.unitDisplay = {}
	function DmorphHelper_SetUnitDisplay(unit, display)
		local u = Mock.Unit(unit)
		if not u then
			error("Not a player.")
		end
		game.unitDisplay[u.guid] = display ~= 0 and display or nil
		return 1
	end
	-- v34: other players' gear, enemies too, per GUID (game.unitItems[guid][slot])
	game.unitItems = {}
	function DmorphHelper_SetUnitItem(unit, slot, item)
		local u = Mock.Unit(unit)
		if not u then
			error("Not a player.")
		end
		if not (whole(slot, 19) and slot >= 1 and whole(item, 2147483647)) then
			error("Usage: DmorphHelper_SetUnitItem(unit or GUID, slot 1-19, itemID or 0)")
		end
		game.unitItems[u.guid] = game.unitItems[u.guid] or {}
		game.unitItems[u.guid][slot] = item ~= 0 and item or nil
		return 1
	end
	function DmorphHelper_ClearUnit(unit)
		if unit == nil then
			game.unitItems = {}
			game.unitDisplay = {}
		else
			game.unitItems[Mock.Unit(unit).guid] = nil
			game.unitDisplay[Mock.Unit(unit).guid] = nil
		end
	end
	-- v14: riders of some mount displays get another pose (game.posesWork: the
	-- helper could patch the game).
	game.poses, game.posesWork = {}, true
	function DmorphHelper_SetRiderPose(display, anim)
		if not (whole(display, 2147483647) and display > 0 and whole(anim, 225)) then
			error("Usage: DmorphHelper_SetRiderPose(displayID, animation)")
		end
		if not game.posesWork then
			error("DmorphHelper couldn't change the game's riding pose.")
		end
		game.poses[display] = (anim ~= 0 and anim ~= 91) and anim or nil
	end
	function DmorphHelper_GetRiderPose(display)
		return game.poses[display] or 91, game.posesWork and 1 or 0
	end
	-- The race byte: VanillaHelpers writes the morph's race there (tests set
	-- game.race); DmorphHelper_SetRace writes it without a rebuild, and
	-- DmorphHelper_SetOwnRace is the race chat and reactions use (0: the byte's).
	function DmorphHelper_GetRace(unit)
		return game.race
	end
	function DmorphHelper_SetRace(unit, race)
		if unit ~= "player" or not whole(race, 30) or race < 1 then
			error("Usage: DmorphHelper_SetRace(unit, race 1-30)")
		end
		game.race = race
	end
	function DmorphHelper_GetNativeDisplay(unit)
		return vh.native
	end
	function DmorphHelper_SetNativeDisplay(unit, display)
		vh.native = display
	end
	function DmorphHelper_SetGender(unit, gender)
		if unit ~= "player" or (gender ~= 0 and gender ~= 1) then
			error("Usage: DmorphHelper_SetGender(unit, gender 0-1)")
		end
		game.gender = gender
	end
	function DmorphHelper_SetOwnRace(race)
		if not whole(race, 20) then
			error("Usage: DmorphHelper_SetOwnRace(race 0-20)")
		end
		game.ownRace = race
	end
	function DmorphHelper_Rebuild(unit)
		game.rebuilds = game.rebuilds + 1
	end
	-- Your ammo field (v12; the server's own ammo is 2512).
	game.ammo = 2512
	function DmorphHelper_SetAmmo(id)
		game.ammo = id
	end
	function DmorphHelper_GetAmmo()
		return game.ammo
	end
	-- The missile visual of your ranged attacks (v18; 0 = the weapon's own).
	game.shot = 0
	function DmorphHelper_SetShotVisual(id)
		game.shot = id
	end
	function DmorphHelper_GetShotVisual()
		return game.shot
	end
	-- v43 missile motions: rules by model-file text (like the helper: lower case, unknown IDs are errors).
	game.motions, game.motionList = {}, { { 13, "Parabola", 1 }, { 19, "Spiral Vortex", 7 }, { 24, "Boomerang", 1 },
		{ 35, "Glaive", 1 }, { 221, "Black Temple - Glaive Throw (Illidan)", 1 }, { 2104, "Boomerang (Return)", 1 },
		{ 90001, "Thrown (gravity, tumbling)", 1 }, { 90002, "Thrown (gravity, nose first)", 1 } }
	local function knownMotion(id)
		for _, m in ipairs(game.motionList) do
			if m[1] == id then
				return true
			end
		end
	end
	function DmorphHelper_SetMissileMotion(text, motion, back)
		if type(text) ~= "string" or type(motion) ~= "number" then
			error("Usage: DmorphHelper_SetMissileMotion(\"model file text\", motionID or 0[, returnMotionID])")
		end
		if (motion ~= 0 and not knownMotion(motion)) or (back and back ~= 0 and not knownMotion(back)) then
			error("There's no missile motion with that ID (DmorphHelper_MissileMotions(i) lists them).")
		end
		text = strlower(text)
		game.motions[text] = motion ~= 0 and { motion, back or 0 } or nil
		local n = 0
		for _ in pairs(game.motions) do
			n = n + 1
		end
		return n
	end
	function DmorphHelper_ClearMissileMotions()
		game.motions = {}
	end
	function DmorphHelper_MissileMotions(i)
		if i then
			local m = game.motionList[i]
			return m[1], m[2], m[3], 1
		end
		local n = 0
		for _ in pairs(game.motions) do
			n = n + 1
		end
		return table.getn(game.motionList), 1, n, 0, 0, 0
	end
	-- Aura fields per unit GUID (v17, Extra wear).
	game.auras = {}
	local function auraUnit(unit)
		local key = unit == "player" and "player" or (Mock.Unit(unit) or {}).guid
		if not key then
			error("Unit not found.")
		end
		game.auras[key] = game.auras[key] or {}
		return game.auras[key]
	end
	function DmorphHelper_SetAura(unit, index, spell)
		if not (whole(index, 47) and type(spell) == "number" and spell >= 0) then
			error("Usage: DmorphHelper_SetAura(unit, index 0-47, spellID or 0)")
		end
		auraUnit(unit)[index] = spell
	end
	function DmorphHelper_GetAura(unit, index)
		if not whole(index, 47) then
			error("Usage: DmorphHelper_GetAura(unit, index 0-47)")
		end
		return auraUnit(unit)[index] or 0
	end
	-- Weather: what shows, and the server's (rain at 30% here).
	function DmorphHelper_SetWeather(kind, intensity)
		if not whole(kind, 3) or type(intensity) ~= "number" or intensity < 0 or intensity > 1 then
			error("Usage: DmorphHelper_SetWeather(type 0-3, intensity 0-1)")
		end
		if not game.inWorld then
			error("There's no weather outside the world.")
		end
		game.weather, game.weatherOn = { kind, intensity }, true
	end
	function DmorphHelper_ClearWeather()
		game.weather, game.weatherOn = { game.serverWeather[1], game.serverWeather[2] }, false
	end
	function DmorphHelper_GetWeather()
		return game.weather[1], game.weather[2], game.weatherOn and 1 or 0, game.serverWeather[1], game.serverWeather[2]
	end
	-- Time of day: -1 is the real time (10:00 here).
	function DmorphHelper_SetTime(minutes)
		if type(minutes) ~= "number" or not (minutes == -1 or (minutes >= 0 and minutes < 1440)) then
			error("Usage: DmorphHelper_SetTime(minutes 0-1439, or -1 for the real time)")
		end
		game.time = minutes
	end
	function DmorphHelper_GetTime()
		if game.time >= 0 then
			return game.time, 1, game.realTime
		end
		return game.realTime, 0, game.realTime
	end
	-- Virtual items: item IDs only this PC has (ported weapons).
	game.virtual = {}
	Mock.virtualItems = game.virtual
	function DmorphHelper_SetVirtualItem(id, template, display, sheath)
		if not (whole(id, 2147483647) and whole(template, 2147483647) and type(display) == "number" and display >= 0
			and (sheath == nil or (type(sheath) == "number" and sheath >= 0 and sheath <= 6))) then
			error("Usage: DmorphHelper_SetVirtualItem(itemID, templateItemID, displayID[, sheath])")
		end
		game.virtual[id] = { template, display, sheath or 0 }
	end
	function DmorphHelper_GetScale(unit)
		return game.scale
	end
	function DmorphHelper_SetScale(unit, scale)
		if unit ~= "player" or type(scale) ~= "number" or scale < 0.1 or scale > 10 then
			error("Usage: DmorphHelper_SetScale(unit, scale 0.1-10)")
		end
		game.scale = scale
	end
	function DmorphHelper_GetItemEnchants(unit, slot)
		if unit ~= "player" or not whole(slot, 19) or slot < 1 then
			error("Usage: DmorphHelper_GetItemEnchants(unit, slot 1-19)")
		end
		local e = game.enchants[slot] or { 0, 0 }
		-- v13: the item the slot shows (VanillaHelpers' morph, else the real one).
		return e[1], e[2], vh.items[slot] or game.realItems[slot] or 0
	end
	function DmorphHelper_SetItemEnchants(unit, slot, permanent, temporary)
		if unit ~= "player" or not whole(slot, 19) or not whole(permanent, 1000000) or not whole(temporary, 1000000) then
			error("Usage: DmorphHelper_SetItemEnchants(unit, slot 1-19, permanent, temporary)")
		end
		game.enchants[slot] = { permanent, temporary }
	end
	function DmorphHelper_GetLook(unit)
		local l = game.look
		return l[1], l[2], l[3], l[4], l[5]
	end
	function DmorphHelper_SetLook(unit, a, b, c, d, e)
		for _, v in ipairs({ a, b, c, d, e }) do
			if not whole(v, 255) then
				error("Usage: DmorphHelper_SetLook(unit, skin, face, hairStyle, hairColour, facialHair)")
			end
		end
		game.look = { a, b, c, d, e }
		game.lookWrites = game.lookWrites + 1
	end
end

local function removeHelper()
	DmorphHelper_Version, DmorphHelper_GetItemEnchants, DmorphHelper_SetItemEnchants = nil, nil, nil
	DmorphHelper_GetLook, DmorphHelper_SetLook = nil, nil
	DmorphHelper_GetScale, DmorphHelper_SetScale = nil, nil
	DmorphHelper_GetRace, DmorphHelper_SetRace, DmorphHelper_SetOwnRace, DmorphHelper_Rebuild = nil, nil, nil, nil
	DmorphHelper_SetGender, DmorphHelper_GetNativeDisplay, DmorphHelper_SetNativeDisplay = nil, nil, nil
	DmorphHelper_SetWeather, DmorphHelper_ClearWeather, DmorphHelper_GetWeather = nil, nil, nil
	DmorphHelper_SetTime, DmorphHelper_GetTime = nil, nil
	DmorphHelper_SetVirtualItem = nil
	DmorphHelper_SetRiderPose, DmorphHelper_GetRiderPose = nil, nil
	DmorphHelper_SetUnitItem, DmorphHelper_ClearUnit, DmorphHelper_SetUnitDisplay = nil, nil, nil
	Mock.virtualItems = nil
end

local function sameLook(a, b)
	for i = 1, 5 do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

-- Whether a look is one the race and gender can wear (OPTIONS).
local function wearable(look, key)
	local o = OPTIONS[key]
	local function has(list, v)
		for i = 1, table.getn(list or {}) do
			if list[i] == v then
				return true
			end
		end
	end
	return has(o.skin, look[1]) and has(o.face[look[1]], look[2]) and has(o.hairStyle, look[3])
		and has(o.hairColour[look[3]] or o.anyHairColour, look[4]) and has(o.facialHair, look[5])
end

local function loadWithHelper()
	loadUI()
	DmorphOcto_GlowData, DmorphOcto_CharOptions = GLOWS, OPTIONS
end

-- Without the DLL the glow and look actions say what's missing.
newClient(49)
installMorphAPI()
removeHelper()
DmorphOctoDB, DmorphOctoAccount = nil, nil
loadWithHelper()
check(not DmorphOcto.HasHelper(), "without DmorphHelper.dll it isn't detected")
slash("glow mainhand 1900")
check(contains(lastChat(), "DmorphHelper.dll isn't loaded"), ".glow without the DLL says it's missing")
slash("dmorph status")
check(contains(allChat(), "DmorphHelper.dll is not loaded"), "status says the helper isn't loaded")
slash("dmorph check")
check(contains(allChat(), "DmorphHelper: |cffaaaaaanot running") and contains(allChat(), "Install DmorphHelper.bat"),
	"the check says to double-click the installer")
slash("")
Mock.Click(DmorphOctoTabGlows)
check(contains(DmorphOctoGlowState.text, "isn't loaded"), "the Glows tab says the helper isn't loaded")
check(DmorphOctoGlowCount.text == "4 glows" and DmorphOctoGlowListRow1.text.text == "Crusader",
	"the Glows tab lists the game's glows")
press(DmorphOctoGlowListRow1)
check(contains(DmorphOctoFrameStatus.text, "DmorphHelper.dll isn't loaded"), "clicking a glow without the DLL explains")
Mock.Click(DmorphOctoTabRaces)
check(DmorphOctoCreatorValue1.text == "yours" and contains(DmorphOctoRacesHint.text, "an NPC has"),
	"without the DLL the Races rows go through NPC looks")

-- With it: glows.
local REAL = { 0, 1, 0, 1, 2 }
installHelper(REAL)
DmorphOctoDB, DmorphOctoAccount = nil, nil
loadWithHelper()
Mock.Tick(1.1)
slash("dmorph status")
check(contains(allChat(), "DmorphHelper v55 is loaded"), "status shows the helper's version")
slash("dmorph check")
check(contains(allChat(), "DmorphHelper: |cff33ff99OK"), "the check says the helper runs")
check(contains(allChat(), "Running v55 (this DMorph comes with v55)"), "and which version runs")
local openedForSetup = not (DmorphOctoFrame and DmorphOctoFrame:IsVisible())
if openedForSetup then
	slash("")
end
Mock.Click(DmorphOctoSetupButton)
check(contains(DmorphOctoSetupButton.text, "Helper v55") and contains(DmorphOctoSetupText2.text, "Running v55"),
	"the Setup button and panel show the helper version")
Mock.Click(DmorphOctoSetupClose)
local currentVersion = DmorphHelper_Version
DmorphHelper_Version = function() return 3 end
slash("dmorph status")
check(contains(lastChat(), "DmorphHelper v3 is loaded, an older one") or contains(allChat(), "DmorphHelper v3 is loaded, an older one"),
	"status flags an older helper")
Mock.Click(DmorphOctoSetupButton)
check(contains(DmorphOctoSetupButton.text, "Old helper v3"), "the Setup button flags an older helper")
Mock.Click(DmorphOctoSetupClose)
if openedForSetup then
	DmorphOcto_ToggleUI()
end
slash("dmorph check")
check(contains(allChat(), "An older DmorphHelper (v3)") and contains(allChat(), "Install DmorphHelper.bat"),
	"an older DLL in the game folder is flagged, with how to update it")
DmorphHelper_Version = currentVersion

-- Weapon chain physics (DmorphHelper v44): on by default, /dmorph chains on|off, kept per account.
do
	local M = DmorphOcto
	local saved = DmorphHelper_ChainPhysics
	DmorphHelper_ChainPhysics = nil
	slash("dmorph chains")
	check(contains(lastChat(), "need DmorphHelper v44"), "/dmorph chains without the helper says what it needs")
	game.chainsOn = 1
	DmorphHelper_ChainPhysics = function(on)
		if on ~= nil then
			game.chainsOn = on
		end
		return game.chainsOn, 3, 1200
	end
	slash("dmorph chains off")
	check(game.chainsOn == 0 and DmorphOctoAccount.chainsOff and contains(lastChat(), "weapon chains: off, 3 chained weapons seen"),
		"/dmorph chains off turns them off and remembers it")
	M.SetChainPhysics(not DmorphOctoAccount.chainsOff)
	check(game.chainsOn == 0, "a new session keeps them off")
	slash("dmorph chains on")
	check(game.chainsOn == 1 and not DmorphOctoAccount.chainsOff and contains(lastChat(), "weapon chains: on"),
		"/dmorph chains on")
	DmorphHelper_ChainPhysics = saved
end

-- Tauren horns under helmets (DmorphHelper v53): off until ticked, kept per account, redraws only a horned body.
do
	local M = DmorphOcto
	local saved, bodyRace, redraw = DmorphHelper_HideHorns, M.GetBodyRace, DmorphHelper_RedrawSlot
	DmorphHelper_HideHorns = nil
	slash("dmorph horns hide")
	check(contains(lastChat(), "needs DmorphHelper v53") and not M.GetHideHorns(), "/dmorph horns without the helper says what it needs")
	local on, drawn = 0, nil
	DmorphHelper_HideHorns = function(want, again)
		if want ~= nil then
			on, drawn = want, again
		end
		return on, 500
	end
	slash("dmorph horns")
	check(contains(lastChat(), "are shown"), "horns show until you ask")
	M.GetBodyRace = function() return 1, 0 end
	slash("dmorph horns hide")
	check(on == 1 and drawn == 0 and DmorphOctoAccount.hideHorns == true, "/dmorph horns hide remembers it; a Human body isn't redrawn")
	M.GetBodyRace = function() return 15, 0 end
	slash("dmorph horns show")
	check(on == 0 and drawn == 1 and DmorphOctoAccount.hideHorns == nil, "/dmorph horns show, a Highmountain Tauren is redrawn")
	-- A new session: the switch goes on before you are drawn, then the helmet once more.
	DmorphOctoAccount.hideHorns = true
	local slots = 0
	DmorphHelper_RedrawSlot = function(slot) slots = slots + slot end
	local oldThis, oldEvent = this, event
	this, event = M.hornFrame, "VARIABLES_LOADED"
	M.hornFrame:GetScript("OnEvent")()
	check(on == 1 and drawn == 0 and slots == 0, "a new session hides them before you are drawn")
	event = "PLAYER_ENTERING_WORLD"
	M.hornFrame:GetScript("OnEvent")()
	check(slots == 1, "and puts the helmet on again")
	this, event = oldThis, oldEvent
	DmorphHelper_HideHorns = function() return -1 end
	check(contains(M.SetHideHorns(false), "horns stay") and DmorphOctoAccount.hideHorns, "no table: nothing changes")
	DmorphOctoAccount.hideHorns = nil
	DmorphHelper_HideHorns, M.GetBodyRace, DmorphHelper_RedrawSlot = saved, bodyRace, redraw
end

-- Animation layers (DmorphHelper v47): a move on one part of the body.
do
	local saved = DmorphHelper_AnimLayer
	DmorphHelper_AnimLayer = nil
	slash("dmorph layer wave")
	check(contains(lastChat(), "need DmorphHelper v47"), "/dmorph layer without the helper says what it needs")
	local calls = {}
	DmorphHelper_AnimLayer = function(unit, anim, part, speed, loop)
		table.insert(calls, { unit, anim, part, speed, loop })
		if anim == nil then
			return 2
		end
		return anim == 999 and 0 or 1
	end
	slash("dmorph layer wave")
	local c = calls[1]
	check(c and c[1] == "player" and c[2] == 67 and c[3] == 1 and c[4] == 1 and c[5] == 0
		and contains(lastChat(), "wave on the upper body"), "/dmorph layer wave: Wave on your upper body, once")
	slash("dmorph layer chatter")
	c = calls[2]
	check(c and c[2] == 60 and c[3] == 9 and c[5] == 1 and contains(lastChat(), "looping"), "chatter loops Talk on the jaw")
	slash("dmorph layer 84 rarm loop 2")
	c = calls[3]
	check(c and c[2] == 84 and c[3] == 5 and c[4] == 2 and c[5] == 1, "an animation ID with a part, loop and speed")
	slash("dmorph layer 999 head")
	check(contains(lastChat(), "has no animation 999 for its head"), "a model without that animation says so")
	slash("dmorph layer wave elbow")
	check(contains(lastChat(), "No part called"), "an unknown part says so")
	slash("dmorph layer moonwalk")
	check(contains(lastChat(), "No move called"), "an unknown move says so")
	local before = table.getn(calls)
	slash("dmorph layer wave target")
	check(table.getn(calls) == before and contains(lastChat(), "No target"), "no target: nothing is sent")
	slash("dmorph layer off")
	c = calls[table.getn(calls)]
	check(c[1] == "player" and c[2] == nil and contains(lastChat(), "Layers off: 2"), "/dmorph layer off takes yours off")
	slash("dmorph layer list")
	check(contains(allChat(), "wave, salute") and contains(allChat(), "upper, rshoulder"), "/dmorph layer list")
	DmorphHelper_AnimLayer = saved
end

-- Camera shakes (DmorphHelper v45): names or MoP set IDs, strength/length, on/off kept per account.
do
	local M = DmorphOcto
	local saved = DmorphHelper_CameraShake
	DmorphHelper_CameraShake = nil
	slash("dmorph shake quake")
	check(contains(lastChat(), "need DmorphHelper v45"), "/dmorph shake without the helper says what it needs")
	game.shakes, game.shakesOn = {}, 1
	DmorphHelper_CameraShake = function(a, b, c)
		if a == nil then
			return 61, table.getn(game.shakes)
		elseif a == "on" or a == "off" then
			game.shakesOn = a == "on" and 1 or 0
			return game.shakesOn
		end
		if a ~= 1 and a ~= 68 and a ~= 131 then
			return 0
		end
		table.insert(game.shakes, { a, b, c })
		return 3
	end
	slash("dmorph shake quake")
	check(game.shakes[1] and game.shakes[1][1] == 1 and game.shakes[1][2] == 1 and contains(lastChat(), "Shake: quake."),
		"/dmorph shake <name> plays its MoP set")
	slash("dmorph shake 68 2 0.5")
	check(game.shakes[2] and game.shakes[2][1] == 68 and game.shakes[2][2] == 2 and game.shakes[2][3] == 0.5
		and contains(lastChat(), "Shake: slam."), "a set ID with strength and length works, and finds its name")
	slash("dmorph shake 999")
	check(contains(lastChat(), "didn't play"), "an unknown set says so")
	slash("dmorph shake wobble")
	check(contains(lastChat(), "No shake called"), "an unknown name says so")
	slash("dmorph shake list")
	check(contains(allChat(), "shiver, tap, bump") and contains(allChat(), "(61 sets)"), "/dmorph shake list names them")
	slash("dmorph shake off")
	check(game.shakesOn == 0 and DmorphOctoAccount.shakesOff, "/dmorph shake off reaches the helper (impacts too) and is kept")
	local before = table.getn(game.shakes)
	slash("dmorph shake bump")
	check(table.getn(game.shakes) == before and contains(lastChat(), "are off"), "nothing shakes while off")
	slash("dmorph shake on")
	check(game.shakesOn == 1 and not DmorphOctoAccount.shakesOff, "/dmorph shake on")
	DmorphHelper_CameraShake = saved
end

-- Missile motions (DmorphHelper v43).
do
	local M = DmorphOcto
	M.ApplyMissileMotions()
	check(game.motions["staceysrum_missile"] and game.motions["staceysrum_missile"][1] == 90001,
		"Stacey's Rum bottle flies the gravity arc by default")
	slash("dmorph motion")
	check(contains(allChat(), "DMorph missile motions: 8 known, ready") and contains(allChat(), "staceysrum_missile: 90001 Thrown"),
		"/dmorph motion says what's on")
	slash("dmorph motion list glaive")
	check(contains(allChat(), "35  Glaive") and contains(allChat(), "221  Black Temple - Glaive Throw (Illidan)")
		and contains(lastChat(), "2 motions."), "/dmorph motion list <word> finds motions by name")
	slash("dmorph motion list vortex")
	check(contains(allChat(), "19  Spiral Vortex (7 missiles in MoP, 1 here)"), "multi-missile motions say only one flies")
	slash("dmorph motion Missile_Boomerang 24 2104")
	check(game.motions["missile_boomerang"] and game.motions["missile_boomerang"][1] == 24
		and game.motions["missile_boomerang"][2] == 2104 and contains(lastChat(), "come back to you"),
		"a motion with a return motion, text in any case")
	check(DmorphOctoAccount.missileMotions["missile_boomerang"][2] == 2104, "and it's saved")
	slash("dmorph motion missile_boomerang off")
	check(not game.motions["missile_boomerang"] and not DmorphOctoAccount.missileMotions["missile_boomerang"],
		"off: straight again and forgotten")
	slash("dmorph motion staceysrum_missile off")
	M.ApplyMissileMotions()
	check(not game.motions["staceysrum_missile"] and DmorphOctoAccount.missileMotions["staceysrum_missile"][1] == 0,
		"a default switched off stays off")
	slash("dmorph motion staceysrum_missile 90001")
	check(game.motions["staceysrum_missile"][1] == 90001, "and can come back")
	slash("dmorph motion abc 99999")
	check(contains(lastChat(), "no missile motion with that ID") and not game.motions["abc"], "unknown IDs are refused")
	slash("dmorph motion abc tumble")
	check(contains(lastChat(), "Usage: /dmorph motion"), "a word instead of an ID shows the usage")
	-- the Warglaive party trick: a glaive shot (the pack's, else the game's boomerang) out and back with motion 35
	local T = M.Tricks
	local ok, msg = T.Start("glaive")
	local model = game.shot == T.GLAIVE_SHOT and T.GLAIVE_MODEL or "missile_boomerang"
	check(ok and (game.shot == T.GLAIVE_SHOT or game.shot == 3740) and game.motions[model]
		and game.motions[model][1] == 35 and game.motions[model][2] == 35, "Warglaive throw: glaive shot, out and back")
	T.Undo()
	Mock.Tick(1.1)
	check(game.shot == 0 and not M.GetShot(), "Undo puts your own shot back")
	game.motions[model] = nil
	DmorphOctoAccount.missileMotions[model] = nil
end

-- Weather (DmorphHelper v8).
slash("weather rain heavy")
check(game.weatherOn and game.weather[1] == 1 and game.weather[2] == 1 and contains(lastChat(), "Rain (100%)"),
	".weather rain heavy makes it pour")
slash("weather snow 40")
check(game.weather[1] == 2 and math.abs(game.weather[2] - 0.4) < 0.001, ".weather snow 40 snows at 40%")
slash("weather sandstorm light")
check(game.weather[1] == 3 and game.weather[2] == 0.25, ".weather sandstorm light")
slash("weather clear")
check(game.weatherOn and game.weather[1] == 0 and contains(lastChat(), "Clear skies"), ".weather clear clears the sky")
slash("weather fog")
check(game.weather[1] == 0 and contains(lastChat(), "Usage: .weather"), "an unknown weather explains the command")
slash("weather rain 0")
check(game.weather[1] == 0 and contains(lastChat(), "5% to 100%"), "rain with no strength is refused")
slash("weather rain")
slash("dmorph status")
check(contains(allChat(), "Weather: Rain (55%)"), "status shows the picked weather")
game.weather = { 1, 0.3 } -- a loading screen: the game shows the server's weather
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.6)
check(game.weather[1] == 1 and game.weather[2] == 0.55, "the picked weather comes back after a loading screen")
game.weather = { 0, 0 }
Mock.Fire("ZONE_CHANGED_NEW_AREA")
check(game.weather[1] == 1 and game.weather[2] == 0.55, "and in a new zone")
game.inWorld = false
slash("weather snow")
check(game.weather[1] == 1 and contains(lastChat(), "outside the world"), "no weather change outside the world")
game.inWorld = true
local openedForWeather = not (DmorphOctoFrame and DmorphOctoFrame:IsVisible())
if openedForWeather then
	slash("")
end
press(DmorphOctoTabWeather)
check(DmorphOctoPageWeather:IsVisible() and DmorphOctoWeatherRain.locked and not DmorphOctoWeatherMissing:IsVisible()
	and contains(DmorphOctoWeatherState.text, "Rain (55%)") and contains(DmorphOctoWeatherState.text, "Rain (30%)"),
	"the Weather tab shows the picked weather and the server's")
check(DmorphOctoTabWeather:GetWidth() > 0 and DmorphOctoTabFavourites:GetWidth() > DmorphOctoTabSets:GetWidth(),
	"tabs are as wide as their names")
press(DmorphOctoWeatherHeavySnow)
check(game.weather[1] == 2 and game.weather[2] == 1 and DmorphOctoWeatherHeavySnow.locked
	and not DmorphOctoWeatherRain.locked, "a weather button puts that weather on")
DmorphOctoWeatherStrength:SetValue(0.5)
Mock.Tick(0.4)
check(game.weather[1] == 2 and game.weather[2] == 0.5 and DmorphOctoWeatherStrengthLabel.text == "Strength 50%",
	"the slider sets how strong it is")
Mock.Tick(1.1)
press(DmorphOctoWeatherServer)
check(not game.weatherOn and game.weather[1] == 1 and DmorphOcto.GetWeather() == nil
	and contains(DmorphOctoWeatherState.text, "Weather: the server's"), "Server's weather gives it back")
Mock.Tick(1.1)
DmorphOctoWeatherStrength:SetValue(0.9)
Mock.Tick(0.4)
check(not game.weatherOn and contains(DmorphOctoFrameStatus.text, "Pick rain, snow"),
	"the slider needs a weather first")
-- Time of day (DmorphHelper v9).
Mock.Tick(1.1)
press(DmorphOctoTimeNight)
check(game.time == 0 and DmorphOctoTimeNight.locked and contains(DmorphOctoWeatherState.text, "0:00")
	and contains(DmorphOctoWeatherState.text, "the real time is 10:00"), "Midnight makes it night")
Mock.Tick(1.1)
DmorphOctoTimeSlider:SetValue(1350)
Mock.Tick(0.4)
check(game.time == 1350 and DmorphOctoTimeLabel.text == "Time 22:30" and not DmorphOctoTimeNight.locked,
	"the time slider picks any time")
Mock.Tick(1.1)
press(DmorphOctoTimeReal)
check(game.time == -1 and DmorphOcto.GetTime() == nil and contains(DmorphOctoWeatherState.text, "Time: the real time"),
	"Real time gives it back")
if openedForWeather then
	DmorphOcto_ToggleUI()
end

slash("time 21:15")
check(game.time == 1275 and contains(lastChat(), "21:15"), ".time 21:15")
slash("time dusk")
check(game.time == 1170, ".time dusk")
slash("time 25")
check(game.time == 1170 and contains(lastChat(), "Usage: .time"), "a time that isn't one explains the command")
slash("dmorph status")
check(contains(allChat(), "Time of day: 19:30"), "status shows the picked time")
game.time = -1 -- the helper forgot (a new game session)
Mock.Fire("ZONE_CHANGED_NEW_AREA")
check(game.time == 1170, "the picked time is put back")
slash("time off")
check(game.time == -1 and contains(lastChat(), "real time"), ".time off")

-- Your size.
slash("scale 2")
check(game.scale == 2 and contains(lastChat(), "Size: 200%"), ".scale 2 doubles your size")
game.scale = 1 -- the server sends your real size again
Mock.Tick(1.1)
check(game.scale == 2, "the watcher puts the size back")
slash("scale 50%")
check(game.scale == 0.5, ".scale 50% halves it")
slash("scale 20")
check(game.scale == 0.5 and contains(lastChat(), "0.1 to 10"), "a size out of range is refused")
slash("")
check(DmorphOctoSize:GetValue() == 0.5 and DmorphOctoSizeBox:GetText() == "50" and contains(DmorphOctoLookInfo.text, "size 50%"),
	"the window's size slider and plate show the size")
DmorphOctoSize:SetValue(1.5)
Mock.Tick(0.4)
check(game.scale == 1.5 and DmorphOctoSizeBox:GetText() == "150", "dragging the slider sets your size once it stands still")
Mock.RunScript(DmorphOctoSize, "OnMouseUp", "RightButton")
Mock.Tick(0.4)
check(game.scale == 1 and DmorphOcto.GetScale() == nil, "right-click puts your own size back")
-- 2.24.0 (Khijazi): 1% steps and the mouse wheel; Tauren size follows race morphs.
Mock.RunScript(DmorphOctoSize, "OnMouseWheel", 1)
Mock.Tick(0.4)
check(game.scale == 1.01 and DmorphOctoSizeBox:GetText() == "101", "the mouse wheel moves the size 1% at a time")
Mock.RunScript(DmorphOctoSize, "OnMouseUp", "RightButton")
Mock.Tick(0.4)
;(function()
	DmorphOcto.SetRace(6, 0) -- a Human as a Tauren
	Mock.Tick(1.1)
	local asTauren = game.scale
	DmorphOcto.ResetModel()
	Mock.Tick(1.1)
	check(math.abs(asTauren - 1.35) < 0.001 and game.scale == 1,
		"a race morph gets that race's size (Tauren are 1.35 times bigger), and your own size comes back after")
	DmorphOcto.SetScale(1.2)
	DmorphOcto.SetRace(6, 0)
	Mock.Tick(1.1)
	check(game.scale == 1.2, "a size you picked stays as it is")
	DmorphOcto.ResetModel()
	DmorphOcto.SetScale(nil)
	Mock.Tick(1.1)
end)()
-- Hold as (Khijazi): a two-handed sword worn as a one-hander copies a known one-handed sword.
;(function()
	Mock.serverItems[25] = { "Worn Shortsword", 1, "INVTYPE_WEAPON" }
	DmorphOcto.SetItem(16, 647)
	local ok = DmorphOcto.SetWeaponStyle(16, "one")
	local worn = vh.items[16]
	check(ok and worn and worn >= 880001 and worn < 900000 and game.virtual[worn]
		and game.virtual[worn][1] == 25 and game.virtual[worn][2] == 20190,
		"Hold: one-hand wears a copy of a one-handed sword with the two-hander's look")
	local repairs = DmorphOcto.itemCheck.count[16] or 0
	Mock.Tick(2.2)
	check(vh.items[16] == worn and (DmorphOcto.itemCheck.count[16] or 0) == repairs,
		"the item check doesn't 'repair' the copy back to the morph")
	DmorphOcto.SetWeaponStyle(16, nil)
	check(vh.items[16] == 647, "Hold: as it is wears the morph itself again")
	-- Two two-handers (user, 29 Oct): the off hand lists them and holds them one-handed.
	check(DmorphOcto.GetItemCatalog(17).byID[647] ~= nil, "the off hand lists two-handed weapons too")
	DmorphOcto.SetItem(17, 647)
	local off = vh.items[17]
	check(off and off >= 880001 and off < 900000 and game.virtual[off] and game.virtual[off][1] == 25
		and DmorphOcto.GetWeaponStyle(17) == nil, "a two-hander in the off hand is held one-handed by itself")
	DmorphOcto.SetItem(17, 0)
	-- After a relog the game may not have a weapon to copy yet (user, 30 Oct: the
	-- off-hand two-hander "doesn't show and bugs out"): your own off hand meanwhile,
	-- and the copy once one has loaded.
	Mock.serverItems[25] = nil
	DmorphOcto.SetItem(17, 647)
	local waiting = vh.items[17]
	Mock.serverItems[25] = { "Worn Shortsword", 1, "INVTYPE_WEAPON" }
	Mock.Tick(1.2)
	local later = vh.items[17]
	check(waiting == nil and later and later >= 880001 and later < 900000,
		"a two-hander in the off hand waits with your own weapon, then shows once a weapon to copy is in")
	DmorphOcto.SetItem(17, 0)
	DmorphOcto.SetItem(16, 0)
	Mock.serverItems[25] = nil
end)()
-- Sheathe on your back or side (user, 30 Oct), DmorphHelper v17: a copy of the
-- weapon itself with the sheath type set (1 back, 3 side), also with Hold.
;(function()
	Mock.serverItems[647] = { "Destiny", 4, "INVTYPE_2HWEAPON" }
	Mock.serverItems[25] = { "Worn Shortsword", 1, "INVTYPE_WEAPON" }
	DmorphOcto.SetItem(16, 647)
	local ok = DmorphOcto.SetWeaponSheath(16, "side")
	local worn = vh.items[16]
	check(ok and worn and worn >= 880001 and worn < 900000 and game.virtual[worn][1] == 647
		and game.virtual[worn][2] == 0 and game.virtual[worn][3] == 3,
		"Sheathe: side wears a copy of the weapon itself, sheathed at the side")
	DmorphOcto.SetWeaponSheath(16, "back")
	check(game.virtual[vh.items[16]][3] == 1 and vh.items[16] ~= worn, "Sheathe: back sheathes it on the back")
	DmorphOcto.SetWeaponStyle(16, "one")
	local both = vh.items[16]
	check(game.virtual[both][1] == 25 and game.virtual[both][2] == 20190 and game.virtual[both][3] == 1,
		"held one-handed and sheathed on the back together")
	local shared = DmorphOcto.GetSharedWeapons()
	check(shared[16] and shared[16][1] == "one" and shared[16][2] == "back" and not shared[17],
		"the way it's held and sheathed is shared")
	DmorphOcto.SetWeaponStyle(16, nil)
	DmorphOcto.SetWeaponSheath(16, nil)
	check(vh.items[16] == 647, "Sheathe: as it is wears the morph itself again")
	local oldVersion = DmorphHelper_Version
	DmorphHelper_Version = function() return 16 end
	local refused = DmorphOcto.SetWeaponSheath(16, "back")
	check(not refused and vh.items[16] == 647, "with an older helper the sheath can't be picked")
	DmorphHelper_Version = oldVersion
	DmorphOcto.SetItem(16, 0)
	Mock.serverItems[647], Mock.serverItems[25] = nil, nil
end)()
-- Extra wear (2.29.0): spell looks through the aura fields, from the top down.
;(function()
	local me = game.auras.player or {}
	game.auras.player = me
	check(DmorphOcto.GetExtraWearCatalog().count > 150 and DmorphOcto.DescribeExtra(15473) == "Shadow: Shadowform",
		"the extra wear list has the client's spell looks (Shadowform by name)")
	local pc = DmorphOcto.GetExtraWearCatalog()
	check(pc.byID[950040] and pc.ported[pc.byID[950040]] and pc.names[pc.byID[950040]] == "Wings: Guardian Spirit",
		"the ported pack's looks are in the list, marked as ported")
	-- 15 Dec extras audit (user: "all mean something, not shit data").
	check(not pc.byID[960832] and pc.byID[960900] and pc.names[pc.byID[960900]] == "Aura: Chi Cocoon (Monk)",
		"the audit leaves junk out and gives pack looks readable names")
	check(pc.names[pc.byID[59007]] == "Banner: Alliance Flag (classic)" and pc.names[pc.byID[960901]] == "Banner: Alliance Flag",
		"a game look sharing a pack look's name says (classic)")
	check(not pc.byID[1714] and not pc.byID[2147] and not pc.byID[70013], "looks that draw nothing or repeat another aren't listed")
	local bare, body = nil, 0
	for i = 1, pc.count do
		if strsub(pc.names[i], 1, 6) == "Body: " then
			body = body + 1
		elseif not pc.ported[i] and pc.models[i] == "" then
			bare = pc.names[i]
		end
	end
	check(body >= 5 and not bare, "every game look has a model or is a body tint (" .. tostring(bare) .. ")")
	-- Per-race cloaks (user, 30 Oct): one row, the copy for the body you show.
	local cloakRow = pc.byID[950200]
	check(cloakRow and pc.byID[950201] == cloakRow and pc.names[cloakRow] == "Back: Test Cloak",
		"a cloak's race copies are one row")
	check(DmorphOcto.ExtraForBody(950200, 4, 0) == 950201 and DmorphOcto.ExtraForBody(950201, 6, 0) == 950200,
		"the Night Elf copy for a Night Elf, the Human one for a race without its own")
	-- 25 Dec: copies for the added races and for looks that had one for everybody.
	local X = DmorphOcto.ExtraForBody
	check(X(950201, 11, 1) == 1172546 and X(950200, 17, 1) == 1172546 and X(950200, 23, 0) == 1172547 and X(950200, 23, 1) == 950200
		and X(950200, 4, 0) == 950201, "the added races wear their own copy, a body without one the Human one")
	check(X(960950, 7, 0) == 1172548 and X(960950, 7, 1) == 1172548 and X(960950, 6, 0) == 1172549 and X(960950, 1, 0) == 960950
		and X(960950, 6, 1) == 960950 and X(960950) == 960950, "a hat fits each head")
	check(X(960951, 7, 0) == 960951 and DmorphOcto.IsExtraCopy(1172547) and not DmorphOcto.IsExtraCopy(950200) and not pc.byID[1172546],
		"looks without copies stay; copies are known, not listed")
	DmorphOcto.ToggleExtraWear(950201)
	DmorphOcto.SetRace(4, 0)
	Mock.Tick(1.1)
	local onElf = me[31]
	DmorphOcto.SetRace(6, 0)
	Mock.Tick(1.1)
	check(onElf == 950201 and me[31] == 950200, "changing race morph swaps the cloak to that race's copy")
	DmorphOcto.ClearExtraWear()
	DmorphOcto.ResetModel()
	Mock.Tick(1.1)
	me[31] = 0
	local ok = DmorphOcto.ToggleExtraWear(15473)
	check(ok and me[31] == 15473, "wearing Shadowform puts it in the top buff field")
	me[30] = 1234 -- a real buff the server put there
	DmorphOcto.ToggleExtraWear(17)
	check(me[29] == 17 and me[30] == 1234, "the next look skips a field the server uses")
	me[31] = 5555 -- the server's buff takes our field
	Mock.Tick(1.1)
	check(me[31] == 5555 and (me[28] == 15473 or me[30] == 15473), "a look the server pushed out goes back on elsewhere")
	DmorphOcto.ToggleExtraWear(17)
	check(me[29] == 0, "clicking a worn look takes it off")
	check(not DmorphOcto.ToggleExtraWear(99999999), "an unknown spell is refused")
	DmorphOcto.SaveOutfit("Shadowy")
	DmorphOcto.ClearExtraWear()
	check(me[28] ~= 15473 and not DmorphOcto.IsWearingExtra(15473), "Take all off clears them")
	DmorphOcto.LoadOutfit("Shadowy")
	check(DmorphOcto.IsWearingExtra(15473) and contains(DmorphOcto.DescribeOutfit(DmorphOctoAccount.outfits.Shadowy), "extra wear"),
		"outfits keep their extra wear")
	local catalog = DmorphOcto.GetExtraWearCatalog()
	for i = 1, 5 do
		DmorphOcto.ToggleExtraWear(catalog.ids[i])
	end
	local full, msg = DmorphOcto.ToggleExtraWear(catalog.ids[6])
	check(not full and contains(msg, "6 looks"), "at most six looks at once")
	DmorphOcto.ClearExtraWear()
	DmorphOcto.DeleteOutfit("Shadowy")
	me[30], me[31] = 0, 0
	-- The tab: search, click to wear, the tick shows it.
	local wasOpen = DmorphOctoFrame:IsVisible()
	if not wasOpen then
		DmorphOcto_ToggleUI()
	end
	Mock.Click(DmorphOctoTabExtrawear)
	Mock.Type(DmorphOctoExtraSearch, "shadowform")
	Mock.Tick(0.3)
	local row = DmorphOctoExtraListRow1
	check(row:IsVisible() and row.text.text == "Shadow: Shadowform", "the Extra wear tab lists and searches the looks")
	-- Categories: the Wings button shows only "Wings: ..." looks; Spells only the client's own.
	Mock.Type(DmorphOctoExtraSearch, "")
	Mock.Click(DmorphOctoExtraCat2)
	Mock.Tick(0.3)
	check(row.text.text == "Wings: Guardian Spirit" and DmorphOctoExtraListRow2.text.text == "Wings: Magic Wings" and not DmorphOctoExtraListRow3:IsVisible(),
		"the Wings button lists only wings, the pack's first, then the game's own")
	Mock.Click(DmorphOctoExtraCat14)
	Mock.Tick(0.3)
	check(row.text.text == "Hat: Pepe" and not DmorphOctoExtraListRow2:IsVisible(), "the Hats button lists the hats from Retail")
	Mock.Click(DmorphOctoExtraCat15)
	Mock.Tick(0.3)
	check(row.text.text == "Held: Parasol" and not DmorphOctoExtraListRow2:IsVisible(), "the Held button lists the props held in a hand")
	Mock.Click(DmorphOctoExtraCat16)
	Mock.Tick(0.3)
	check(row:IsVisible() and strsub(row.text.text, 1, 6) == "Body: ", "the Body button lists the body tints")
	Mock.Click(DmorphOctoExtraCat17)
	Mock.Tick(0.3)
	check(row:IsVisible() and strsub(row.text.text, 1, 7) ~= "Wings: " and strsub(row.text.text, 1, 6) ~= "Back: ",
		"the Spells button lists the client's own spell looks")
	-- Arrows (2.35.0, shots): every missile the client flies (Data/ShotVisuals.lua);
	-- a click makes it what your ranged attacks fire, a second click the weapon's own.
	Mock.Click(DmorphOctoExtraCat18)
	Mock.Type(DmorphOctoExtraSearch, "aimed shot")
	Mock.Tick(0.3)
	check(row:IsVisible() and row.text.text == "Aimed Shot", "the Arrows button lists and searches the missiles")
	Mock.Click(row)
	check(game.shot == 3180 and DmorphOcto.GetShot() == 3180 and row.tick:IsVisible(),
		"clicking a missile makes it what your shots fire")
	DmorphOcto.SaveOutfit("Shots test")
	Mock.Tick(0.5)
	Mock.Click(row)
	check(game.shot == 0 and DmorphOcto.GetShot() == nil, "clicking it again gives the weapon's own shots back")
	DmorphOcto.LoadOutfit("Shots test")
	Mock.Tick(1.1)
	check(game.shot == 3180, "an outfit keeps the missile")
	DmorphOcto.ResetAll()
	Mock.Tick(0.5)
	check(game.shot == 0 and DmorphOcto.GetShot() == nil, "Reset everything gives the weapon's own shots back")
	DmorphOcto.DeleteOutfit("Shots test")
	-- 2.38.0: Arrows lists projectiles only (arrows, shots, thrown); Missiles every missile.
	Mock.Type(DmorphOctoExtraSearch, "fireball")
	Mock.Tick(0.3)
	check(not row:IsVisible(), "the Arrows button leaves spell missiles out")
	Mock.Click(DmorphOctoExtraCat19)
	Mock.Tick(0.3)
	check(row:IsVisible() and strfind(row.text.text, "Fireball", 1, true) and row.info.text == "spell missile", "the Missiles button lists them")
	Mock.Type(DmorphOctoExtraSearch, "")
	Mock.Tick(0.3)
	check(DmorphOcto.IsProjectile("arrowfireflight_01", "fire-soaked arrow") and not DmorphOcto.IsProjectile("fireball_missile_low", "fireball"),
		"arrows are told from spell missiles by their model")
	-- 4.2.0 Shop: the realm shop's answers (Turtle_ShopUI's TW_SHOP format) are kept and listed with
	-- the server/shop skin colours; a click wears an item in its slot or a mount skin.
	local savedDwarf = DmorphOcto_CharOptions and DmorphOcto_CharOptions["3:0"]
	DmorphOcto_CharOptions = DmorphOcto_CharOptions or {}
	DmorphOcto_CharOptions["3:0"] = { skin = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 }, face = {}, hairStyle = { 0 }, hairColour = {}, facialHair = { 0 } }
	DmorphOcto.Shop.catalog = nil
	Mock.Click(DmorphOctoExtraCat20)
	Mock.Tick(0.3)
	check(row:IsVisible() and strfind(row.text.text, "Skin colour", 1, true) and (row.info.text == "Skin" or row.info.text == "Shop skin"),
		"before the shop answers, Shop lists the skin colours of the race you show")
	Mock.serverItems[83700] = { "Shop Spaulders", 4, "INVTYPE_SHOULDER" }
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Categories:5=0=Mounts=mounts;8=0=Fashion=fashion;2=0=Skins=skins", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Entries:8=start", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Entries:8=0=Shop Spaulders=500=Shiny=83800=0=83700=0=0=0=0=0==0", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Entries:5=0=Swift Shop Tiger=900=Fast=83801=14329=0=0=0=0=0=0==0", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Entries:2=0=Mark of the Wildhammer Clan I=300=Tattoos=50204=0=0=0=0=0=0=0==0", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "TW_SHOP", "Entries:8=end", "GUILD", "")
	Mock.Fire("CHAT_MSG_ADDON", "OTHER", "Entries:8=0=Not shop=1=x=1=0=1=0=0=0=0=0==0", "GUILD", "")
	Mock.Tick(0.6)
	local shopCat = DmorphOcto.Shop.GetCatalog()
	check(DmorphOcto.Shop.EntryCount() == 3 and shopCat.rows[1].name == "Mark of the Wildhammer Clan I" and shopCat.rows[2].kind == "mount"
		and shopCat.rows[3].kind == "item" and shopCat.rows[3].info == "Fashion", "the shop's entries are kept, by category, other prefixes ignored")
	check(type(DmorphOctoAccount.shop) == "table" and DmorphOctoAccount.shop.entries[83800] ~= nil, "the shop list is saved for the next session")
	check(row.text.text == "Mark of the Wildhammer Clan I" and DmorphOctoExtraCat20.text == "Shop  " .. shopCat.count,
		"the open Shop list redraws when the shop answers")
	Mock.Click(DmorphOctoExtraListRow3)
	check(DmorphOcto.GetState().items[3] == 83700 and DmorphOctoExtraListRow3.tick:IsVisible(), "clicking a shop item wears it in its slot")
	Mock.Tick(0.5)
	Mock.Click(DmorphOctoExtraListRow2)
	check(DmorphOcto.GetState().mount == 14329, "clicking a shop mount makes it your mount skin")
	local skins = 0
	for i = 1, shopCat.count do
		if shopCat.rows[i].kind == "serverskin" then
			skins = skins + 1
		end
	end
	check(skins == table.getn(DmorphOcto.Shop.SkinsFor(DmorphOcto.GetBodyRace())),
		"4.4.3: the list has every skin of the race you show, and no other race's")
	local dwarf, shopSkins = DmorphOcto.Shop.SkinsFor(3, 0), 0
	for i = 1, table.getn(dwarf) do
		if dwarf[i].shop then
			shopSkins = shopSkins + 1
		end
	end
	check(table.getn(dwarf) == 13 and shopSkins == 3, "a dwarf's 13 skins, the shop's marked (10-12 here, not 13)")
	-- 4.5.5: the realm shop's flag-1 rows come in CharOptions' shopSkin (Human male 10-17 in the real file).
	DmorphOcto_CharOptions["3:0"].shopSkin = { [6] = true, [7] = true }
	dwarf, shopSkins = DmorphOcto.Shop.SkinsFor(3, 0), 0
	for i = 1, table.getn(dwarf) do
		if dwarf[i].shop then
			shopSkins = shopSkins + 1
		end
	end
	check(shopSkins == 5 and dwarf[7].shop and dwarf[8].shop and not dwarf[6].shop, "shopSkin marks the shop's own skins too")
	DmorphOcto_CharOptions["3:0"].shopSkin = nil
	local bodyRace = DmorphOcto.GetBodyRace()
	DmorphOcto.SetSkin(2)
	Mock.Tick(0.5)
	local _, _, _, lookNow = DmorphOcto.GetLookState()
	check(DmorphOcto.GetBodyRace() == bodyRace and lookNow and lookNow[1] == 2, "a skin goes on without changing your race")
	DmorphOcto_CharOptions["3:0"] = savedDwarf
	DmorphOcto.Shop.catalog = nil
	Mock.Tick(0.5)
	DmorphOcto.ResetAll()
	Mock.Tick(0.5)
	Mock.Click(DmorphOctoExtraCat1)
	Mock.Type(DmorphOctoExtraSearch, "shadowform")
	Mock.Tick(0.3)
	Mock.Click(row)
	check(DmorphOcto.IsWearingExtra(15473) and row.tick:IsVisible(), "clicking a row wears it and ticks it")
	Mock.Tick(0.5)
	Mock.Click(DmorphOctoExtraClear)
	Mock.Tick(0.5)
	check(not DmorphOcto.IsWearingExtra(15473), "Take all off from the tab")
	if not wasOpen then
		DmorphOcto_ToggleUI()
	end
end)()
DmorphOctoSize:SetValue(2)
Mock.Tick(0.4)
Mock.Click(DmorphOctoSizeReset)
Mock.Tick(0.4)
check(game.scale == 1 and DmorphOcto.GetScale() == nil and DmorphOctoSizeBox:GetText() == "100", "Reset puts your own size back")
DmorphOcto_ToggleUI()
slash("scale 3")
slash("demorph all")
Mock.Tick(1.1)
check(game.scale == 1, "resetting everything puts your own size back")
slash("")
Mock.Click(DmorphOctoTabGlows)
check(DmorphOctoGlowState.text == "Main hand: your own (Fiery Weapon)", "the tab shows your own glow by name")
Mock.Type(DmorphOctoGlowSearch, "holy power")
check(DmorphOctoGlowCount.text == "1 glow" and DmorphOctoGlowListRow1.text.text == "Crusader",
	"search finds a glow by any enchant that shows it")
Mock.Type(DmorphOctoGlowSearch, "holyglow")
check(DmorphOctoGlowCount.text == "2 glows", "or by its effect model")
Mock.Type(DmorphOctoGlowSearch, "")
check(DmorphOctoGlowListRow4.text.text == "Glow 29", "a glow no enchant names is called by its number")
do
	-- 2.21.6: hovering a glow puts it on your weapon for a look (a preview model
	-- can't draw enchants); leaving the tab takes it off again.
	local loads = DmorphOctoGlowsBoxModel.unitLoads or 0
	Mock.RunScript(DmorphOctoGlowListRow3, "OnEnter")
	local shown = game.enchants[16][1]
	check(shown ~= 803 and shown ~= 0 and DmorphOcto.GetGlow(16) == nil,
		"hovering a glow shows it on your weapon without picking it")
	Mock.RunScript(DmorphOctoGlowListRow3, "OnLeave")
	Mock.Tick(0.8)
	check(game.enchants[16][1] == shown and (DmorphOctoGlowsBoxModel.unitLoads or 0) > loads,
		"it stays when the mouse leaves the row, and the box shows you with it")
	Mock.Click(DmorphOctoTabModels)
	check(game.enchants[16][1] == 803, "leaving the tab puts your own glow back")
	Mock.Click(DmorphOctoTabGlows)
end
press(DmorphOctoGlowListRow1)
check(game.enchants[16][1] == 1900 and game.enchants[16][2] == 0, "clicking a glow puts its enchant on the main hand")
check(DmorphOctoGlowListRow1.tick.shown and DmorphOctoGlowState.text == "Main hand: Crusader",
	"the glow you picked is ticked and named")
game.enchants[16] = { 803, 5 } -- the server sends the real enchant (and an oil) again
Mock.Tick(1.1)
check(game.enchants[16][1] == 1900 and game.enchants[16][2] == 0, "the watcher puts the glow back after the server resends")
local picked, real = DmorphOcto.GetGlow(16)
check(picked == 1900 and real == 803, "the real enchant is remembered")
press(DmorphOctoGlowSlot17)
press(DmorphOctoGlowListRow3)
check(game.enchants[17][1] == 20 and game.enchants[16][1] == 1900, "the off hand gets its own glow")
press(DmorphOctoGlowNone)
check(game.enchants[17][1] == 0 and game.enchants[17][2] == 0, "No glow clears the slot")
slash("glow ranged 30")
check(game.enchants[18][1] == 30, ".glow ranged sets the ranged slot")
slash("glow mh 99999999")
check(contains(lastChat(), "Usage") or contains(lastChat(), "whole numbers"), "a bad enchant ID is refused")
-- A /reload keeps the glows and what's real.
loadWithHelper()
game.enchants[16] = { 803, 5 }
Mock.Tick(1.1)
check(game.enchants[16][1] == 1900, "glows come back after a /reload")
slash("glow mainhand own")
check(game.enchants[16][1] == 803 and game.enchants[16][2] == 5, "your own glow puts the real enchant back")
Mock.Tick(1.1)
check(game.enchants[16][1] == 803, "and the watcher leaves it alone afterwards")
-- 3.2.0 / DmorphHelper v24 (Khijazi: a weapon swap "makes your character pop in and out"):
-- a picked glow is held. The server's enchant writes are kept aside as the real one
-- and the field keeps the glow, so nothing is written back and nothing rebuilt.
do
	game.held, game.glowRebuilds = {}, 0
	local ownSet = DmorphHelper_SetItemEnchants
	DmorphHelper_SetItemEnchants = function(unit, slot, p, t)
		local e = game.enchants[slot]
		if e[1] ~= p or e[2] ~= t then
			game.glowRebuilds = game.glowRebuilds + 1
		end
		ownSet(unit, slot, p, t)
	end
	function DmorphHelper_HoldItemEnchants(slot, p, t, rp, rt)
		local e = game.enchants[slot]
		if p == nil then
			if game.held[slot] then
				local real = game.held[slot]
				game.held[slot] = nil
				if e[1] ~= real[1] or e[2] ~= real[2] then
					game.enchants[slot] = { real[1], real[2] }
					game.glowRebuilds = game.glowRebuilds + 1
				end
			end
			return 1
		end
		if not game.held[slot] then
			game.held[slot] = rp and { rp, rt } or { e[1], e[2] }
		end
		if e[1] ~= p or e[2] ~= t then
			game.enchants[slot] = { p, t }
			game.glowRebuilds = game.glowRebuilds + 1
		end
		return 1
	end
	function DmorphHelper_GetRealItemEnchants(slot)
		local real = game.held[slot] or game.enchants[slot]
		return real[1], real[2], game.held[slot] and 1 or 0, 1, 0
	end
	-- What the server writes goes past the hold, as the helper's SetBlock hook does.
	local function serverWrites(slot, p, t)
		if game.held[slot] then
			game.held[slot] = { p, t }
		else
			game.enchants[slot] = { p, t }
		end
	end
	slash("glow mainhand 1900")
	Mock.Tick(1.1)
	check(game.enchants[16][1] == 1900 and game.held[16] and game.held[16][1] == 803 or false,
		"v24: a picked glow is held, the real enchant kept aside")
	local rebuilt = game.glowRebuilds
	serverWrites(16, 2564, 0) -- another weapon put on: its own enchant
	Mock.Tick(2.2)
	check(game.enchants[16][1] == 1900 and game.glowRebuilds == rebuilt,
		"a weapon swap's enchant write doesn't touch the glow: no rewrite, no rebuild (no pop)")
	local _, real = DmorphOcto.GetGlow(16)
	check(real == 2564, "the new weapon's own enchant is known as the real one")
	slash("glow mainhand own")
	Mock.Tick(1.1)
	check(game.enchants[16][1] == 2564 and not game.held[16], "your own glow lets go and shows the new weapon's enchant")
	DmorphHelper_HoldItemEnchants, DmorphHelper_GetRealItemEnchants = nil, nil
	DmorphHelper_SetItemEnchants = ownSet
	game.enchants[16] = { 803, 5 }
	Mock.Tick(1.1)
end
slash("dmorph status")
check(contains(allChat(), "Glow, ranged: Glow 29"), "status lists the glows")
-- Item morphs the game put back (in combat, user report) go on again: the
-- helper says what a slot shows.
slash("item 1 2955")
check(vh.items[1] == 2955, "the head is morphed")
vh.items[1] = 4321 -- armour lost durability, the slot shows the real helmet again
Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
Mock.Tick(0.01)
check(vh.items[1] == 2955, "a morph the game put back goes on again on the next frame")
vh.items[1] = 4321
Mock.Tick(1.1)
check(vh.items[1] == 2955, "and the watcher catches it within a second without an event")
slash("item 1 0")
Mock.Tick(1.1)
check(vh.items[1] == nil, "a slot without a morph is left alone")
-- Each repair reloads the model: a slot the game keeps switching back is left
-- alone for a minute after 5 repairs in 10 seconds (user: running on the spot).
Mock.Tick(11)
slash("item 1 2955")
for i = 1, 5 do
	vh.items[1] = 4321
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(0.01)
end
check(vh.items[1] == 2955, "five quick repairs still happen")
vh.items[1] = 4321
Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
Mock.Tick(0.01)
check(vh.items[1] == 4321 and contains(lastChat(), "keeps switching it back"),
	"the sixth within 10 seconds pauses that slot's repairs, and says so")
Mock.Tick(61)
check(vh.items[1] == 2955, "a minute later it's put back again")
slash("dmorph status")
check(contains(allChat(), "put back this session: Head"), "status counts the repairs")
slash("dmorph itemcheck off")
vh.items[1] = 4321
Mock.Tick(1.1)
check(vh.items[1] == 4321, "/dmorph itemcheck off stops the repairs")
slash("dmorph itemcheck on")
Mock.Tick(1.1)
check(vh.items[1] == 2955, "and on starts them again")
-- 2.41.0 (Khijazi: swapping gear "makes you pop in and out"): a real item put
-- on no longer rebuilds the model; its morph is checked again and stays on.
do
	Mock.gear[1] = { 7000, 1, 60, 60 } -- your real helmet, 60 / 60
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(2)
	local rebuilt = game.rebuilds
	Mock.gear[1] = { 7001, 1, 60, 60 }
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(1.1)
	check(game.rebuilds == rebuilt and vh.items[1] == 2955, "another real item put on doesn't rebuild you, and the morph stays")
	-- Every arrow, bullet or throw changes the inventory too (user, 16 Oct).
	Mock.gear[18], Mock.gear[0] = { 2504 }, { 2512, 200 }
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(1.1)
	Mock.gear[0][2] = 199
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(1.1)
	check(game.rebuilds == rebuilt, "arrows used and a new weapon don't rebuild you either")
	Mock.gear[1], Mock.gear[18], Mock.gear[0] = nil, nil, nil
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(1.1)
end
slash("dmorph itemcheck on")
-- 2.41.0 (Khijazi): the size box, the race morph's own size shared, and the camera rebuild on arrival.
do
	DmorphOcto_ToggleUI()
	DmorphOctoSizeBox:SetText("123")
	this = DmorphOctoSizeBox; this:GetScript("OnEnterPressed")()
	check(math.abs(game.scale - 1.23) < 0.001 and DmorphOctoSizeBox:GetText() == "123", "the size box sets the exact size")
	DmorphOctoSizeBox:SetText("500")
	this = DmorphOctoSizeBox; this:GetScript("OnEnterPressed")()
	check(math.abs(game.scale - 5) < 0.001 and DmorphOctoSizeBox:GetText() == "500", "and goes past the slider's end")
	DmorphOctoSizeBox:SetText("abc")
	this = DmorphOctoSizeBox; this:GetScript("OnEnterPressed")()
	check(math.abs(game.scale - 5) < 0.001 and DmorphOctoSizeBox:GetText() == "500", "not a number: nothing changes, the box shows the size again")
	DmorphOctoSizeBox:SetText("100")
	this = DmorphOctoSizeBox; this:GetScript("OnEnterPressed")()
	check(game.scale == 1 and DmorphOcto.GetScale() == nil, "100 is your own size")
	DmorphOcto_ToggleUI()
	check(DmorphOcto.GetSharedScale() == nil, "no race morph, no size picked: nothing shared")
	DmorphOcto.SetRace(6, 0)
	Mock.Tick(1.1)
	check(math.abs((DmorphOcto.GetSharedScale() or 0) - 1.35) < 0.001, "a race morph's own size is shared")
	local before = game.rebuilds
	Mock.Fire("PLAYER_ENTERING_WORLD")
	Mock.Tick(0.1)
	check(game.rebuilds >= before + 1, "a race morph is rebuilt on the first frame after you arrive (camera), not later in play")
	before = game.rebuilds
	Mock.Tick(1.5)
	check(game.rebuilds == before, "and not again a moment later")
	DmorphOcto.ResetModel()
	Mock.Tick(1.1)
	before = game.rebuilds
	Mock.Fire("PLAYER_ENTERING_WORLD")
	Mock.Tick(2)
	check(game.rebuilds == before, "without a race morph arriving doesn't rebuild")
end
-- 3.0 (user: "die in a BG and respawn, still ALL equipped, even extras"): the server never
-- clears our auras, so the field still holds the look while the game has stopped drawing it.
do
	local all = DmorphOcto.GetExtraWearCatalog()
	DmorphOcto.ClearExtraWear()
	DmorphOcto.ToggleExtraWear(all.ids[1])
	Mock.Tick(1.1)
	local sets, set = 0, DmorphHelper_SetAura
	local cleared = false
	DmorphHelper_SetAura = function(unit, index, spell)
		sets = sets + 1
		if spell == 0 then cleared = true end
		return set(unit, index, spell)
	end
	Mock.Fire("PLAYER_ALIVE")
	Mock.Tick(0.6)
	check(cleared and DmorphOcto.IsWearingExtra(all.ids[1]), "coming back to life takes each look off and on again, so it's drawn")
	local first = sets
	Mock.Tick(1.6)
	check(sets > first, "and again once the living model is built")
	local after = sets
	Mock.Tick(3)
	check(sets == after, "then it stops")
	cleared = false
	Mock.Fire("PLAYER_UNGHOST")
	Mock.Tick(0.6)
	check(cleared, "releasing and coming back from a graveyard too")
	Mock.Tick(2)
	DmorphHelper_SetAura = set
	DmorphOcto.ClearExtraWear()
	Mock.Tick(1.1)
end
-- 2.27.0 (user, 30 Oct: "popping"): the helper's test build showed the game
-- redraws no slot from the real items on durability loss, death, res or repair;
-- the blink was DMorph's own rebuild. Those now never rebuild.
do
Mock.gear[1] = { 7000, 1, 60, 60 }
Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
Mock.Tick(2)
local before = game.rebuilds
Mock.gear[1][3] = 55 -- worn down in a fight
Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
Mock.Tick(1.1)
Mock.Tick(1.1)
check(game.rebuilds == before, "losing durability doesn't rebuild the model (no pop)")
Mock.Fire("PLAYER_DEAD")
Mock.Fire("PLAYER_UNGHOST")
Mock.Fire("PLAYER_ALIVE")
Mock.Tick(1.1)
Mock.Tick(1.1)
check(game.rebuilds == before, "dying and coming back to life don't rebuild it")
Mock.gear[1][3] = 60
Mock.Fire("MERCHANT_CLOSED")
Mock.Tick(1.1)
check(game.rebuilds == before, "nor does a repair")
vh.items[1] = 4321 -- the morph field really went back: still put right
Mock.Fire("PLAYER_ALIVE")
Mock.Tick(0.01)
check(vh.items[1] == 2955, "coming back to life still checks the morphs and puts a lost one back")
-- 3.2.9 (crash #132 at 004C7F1B): these can fire in the middle of a loading screen, where a
-- slot redraw crashes the game: nothing may touch a slot before the next frame.
for _, name in pairs({ "PLAYER_UNGHOST", "PLAYER_ALIVE", "PLAYER_DEAD", "UNIT_INVENTORY_CHANGED", "UPDATE_INVENTORY_ALERTS", "PLAYER_ENTERING_WORLD" }) do
	DmorphOcto.itemCheck.recent, DmorphOcto.itemCheck.pausedUntil = {}, {} -- not the 5-repairs limit
	vh.items[1] = 4321
	Mock.Fire(name, "player")
	check(vh.items[1] == 4321, name .. " itself changes no slot")
	Mock.Fire("PLAYER_UNGHOST")
	Mock.Tick(0.01)
	check(vh.items[1] == 2955, name .. ": the next frame puts the morph back")
end
Mock.Tick(2)
Mock.gear[1] = nil
end
-- 2.27.0 (user: textures mixed "changing through races quickly"): a quick run
-- of race changes gets one rebuild once they stop; a single change none.
do
Mock.Tick(2)
local function Repaints() return game.rebuilds - DmorphOcto.GetRaceRepairs() end
local before = Repaints()
DmorphOcto.SetRace(2, 0)
Mock.Tick(0.5)
Mock.Tick(0.5)
Mock.Tick(0.5)
check(Repaints() == before, "one race change isn't rebuilt again")
DmorphOcto.SetRace(4, 0)
Mock.Tick(0.3)
DmorphOcto.SetRace(8, 1)
Mock.Tick(0.3)
DmorphOcto.SetRace(6, 0)
Mock.Tick(0.5)
check(Repaints() == before, "no rebuild while the changes keep coming")
Mock.Tick(0.5)
check(Repaints() == before + 1, "one rebuild once they stop")
Mock.Tick(1)
Mock.Tick(1)
check(Repaints() == before + 1, "and only one")
DmorphOcto.ResetModel()
Mock.Tick(2)
end
-- After a loading screen the game may have built your model before it had the
-- items your morphs show (invisible, white in previews: user, 16 Oct): rebuilt
-- once, when every morphed item is in.
do
Mock.Tick(2)
local beforeLogin = game.rebuilds
DmorphOcto.SetItem(3, 2504)
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(1)
Mock.Tick(1)
local waiting = game.rebuilds
Mock.serverItems[2504] = { "Worn Shortbow", 1, "INVTYPE_RANGED" }
Mock.Tick(0.3)
local loaded = game.rebuilds
Mock.Tick(1.1)
check(waiting == beforeLogin and loaded == beforeLogin + 1 and game.rebuilds == loaded,
	"after a loading screen the model is rebuilt once, when the morphed items are in")
-- v26: that is now a redraw of the morphed slots only (no pop).
do
	local redrawn = {}
	function DmorphHelper_RedrawSlot(slot)
		table.insert(redrawn, slot)
	end
	Mock.serverItems[2504] = nil
	local before = game.rebuilds
	Mock.Fire("PLAYER_ENTERING_WORLD")
	Mock.Tick(1)
	Mock.Tick(1)
	Mock.serverItems[2504] = { "Worn Shortbow", 1, "INVTYPE_RANGED" }
	Mock.Tick(1.4)
	check(game.rebuilds == before and strfind("," .. table.concat(redrawn, ",") .. ",", ",3,") ~= nil,
		"v26: once the items are in, only the morphed slots are redrawn")
	DmorphHelper_RedrawSlot = nil
end
Mock.serverItems[2504] = nil
DmorphOcto.SetItem(3, 0)
end
slash("item 1 0")

-- Your own skin, face and hair (Races tab).
slash("")
Mock.Click(DmorphOctoTabRaces)
check(DmorphOctoCreatorValue1.text == "1 of 4" and DmorphOctoCreatorValue2.text == "2 of 3"
	and DmorphOctoCreatorValue4.text == "2 of 2", "the rows show where your own look is among the race's")
check(contains(DmorphOctoRacesHint.text, "real skin"), "the hint says the rows change your real look")
press(DmorphOctoCreatorNext1)
check(game.look[1] == 1 and game.look[2] == 0 and vh.display == 49,
	"skin colour > changes only your model's skin (and a face it doesn't have)")
check(contains(DmorphOctoFrameStatus.text, "face changed too"), "the status says the face had to change")
check(DmorphOctoCreatorValue1.text == "2 of 4", "the row shows the new skin colour")
press(DmorphOctoCreatorNext1)
press(DmorphOctoCreatorNext1)
check(game.look[1] == 3 and DmorphOctoCreatorValue1.text == "4 of 4 (NPC)" and contains(DmorphOctoFrameStatus.text, "NPC-only"),
	"an NPC-only skin colour is marked")
press(DmorphOctoCreatorNext2)
check(contains(DmorphOctoFrameStatus.text, "just one face"), "a row with one choice says so")
press(DmorphOctoCreatorNext3)
check(game.look[3] == 1 and game.look[4] == 0, "a hair style without your hair colour takes the closest one")
check(contains(DmorphOctoFrameStatus.text, "hair colour changed too"), "and says so")
check(wearable(game.look, "1:0"), "every picked look is one the race can wear")
local mine = { game.look[1], game.look[2], game.look[3], game.look[4], game.look[5] }
game.look = REAL -- the server sends your real look again
Mock.Tick(1.1)
check(sameLook(game.look, mine), "the watcher puts the picked look back")
loadWithHelper()
game.look = REAL
Mock.Tick(1.1)
check(sameLook(game.look, mine), "and after a /reload")
slash("")
Mock.Click(DmorphOctoTabRaces)
check(contains(DmorphOctoCreatorTitle.text, "a look you picked"), "the title says the look is one you picked")
-- Outfits keep the look and the glows.
slash("outfit save Ghost")
check(contains(DmorphOcto.DescribeOutfit(DmorphOcto.GetOutfit("Ghost")), "own face"), "outfits note a picked look")
press(DmorphOctoOwnLook)
Mock.Tick(0.2)
check(sameLook(game.look, REAL), "My own look puts your real face, skin and hair back")
Mock.Tick(1.1)
check(sameLook(game.look, REAL), "and the watcher leaves it")
slash("outfit Ghost")
Mock.Tick(0.6)
check(sameLook(game.look, mine) and game.enchants[18][1] == 30, "loading the outfit brings the look and glows back")
-- Another race: its own look, made to fit.
press(DmorphOctoRace2Male)
check(sameLook(game.look, mine), "a look isn't written while the game still builds the new model")
Mock.Tick(0.2)
Mock.Tick(1.1)
check(vh.display == 51 and wearable(game.look, "2:0"),
	"another race your look does not fit gets values that race has (no green textures)")
Mock.Click(DmorphOctoTabRaces)
check(not contains(DmorphOctoCreatorValue2.text, "?"), "and the rows show those values")
press(DmorphOctoCreatorNext1)
check(wearable(game.look, "2:0"), "a look picked on another race fits that race")
local orc = { game.look[1], game.look[2], game.look[3], game.look[4], game.look[5] }
press(DmorphOctoRace1Male)
Mock.Tick(0.2)
check(sameLook(game.look, mine), "each race keeps its own picked look")
press(DmorphOctoRace2Male)
Mock.Tick(0.2)
check(sameLook(game.look, orc), "and gets it back")
SpellBookFrame = CreateFrame("Frame", "SpellBookFrame")
SpellBookFrame:Hide()
ReputationFrame = CreateFrame("Frame", "ReputationFrame")
ReputationFrame:Hide()
Mock.Fire("PLAYER_LOGIN")
-- DmorphHelper v6: the race byte keeps the morph's race (the game textures
-- your model from it), and your own race is used while the game reads chat
-- and while the spellbook or flight map is open (the byte only, no rebuild).
game.race = 2 -- VanillaHelpers wrote the Orc race
Mock.Tick(0.2)
check(game.ownRace == 1, "during an Orc race morph, chat and reputations use your own race (Human)")
SpellBookFrame:Show()
Mock.Tick(1.1)
check(game.race == 1 and vh.display == 51 and sameLook(game.look, orc),
	"the spellbook opens with your own race, and your model stays the Orc")
SpellBookFrame:Hide()
check(game.race == 2 and vh.display == 51, "the Orc race goes back when it closes")
ReputationFrame:Show()
check(game.race == 1 and vh.display == 51, "the reputation list opens with your own race, so your standings are right")
SpellBookFrame:Show()
ReputationFrame:Hide()
check(game.race == 1, "the race stays yours while the spellbook is still open")
SpellBookFrame:Hide()
check(game.race == 2 and vh.display == 51, "and the Orc race goes back when both close")
SpellBookFrame, ReputationFrame = nil, nil
-- 2.20.0: the race byte must match the model shown (VanillaHelpers can put
-- back a wrong one; user, 18 Oct: wrong skin and no gear until a restart).
do
	game.race = 1
	local rebuilt, repairs = game.rebuilds, DmorphOcto.GetRaceRepairs()
	Mock.Tick(1.1)
	check(game.race == 2 and game.rebuilds == rebuilt + 1 and DmorphOcto.GetRaceRepairs() == repairs + 1,
		"a race byte that doesn't match the Orc model is put right and the model rebuilt")
	Mock.Tick(1.1)
	check(game.rebuilds == rebuilt + 1, "and left alone once it's right")
end
press(DmorphOctoCreatorRandom)
check(wearable(game.look, "2:0") and vh.display == 51, "the dice picks a look the race can wear, on your model")
-- From an NPC look: the rows take you back to your own model with its face.
press(DmorphOctoRace1Male)
press(DmorphOctoCreatorNext6)
check(contains(DmorphOctoCreatorTitle.text, "NPC look"), "the NPC look row wears whole NPC looks")
local npcDisplay = vh.display
press(DmorphOctoCreatorNext1)
check(vh.display == 49 and npcDisplay ~= 49 and wearable(game.look, "1:0"),
	"from an NPC look, a row goes back to your model with a look that fits")
check(contains(DmorphOctoFrameStatus.text, "Your own model now"), "and says so")
slash("demorph all")
Mock.Tick(1.1)
check(sameLook(game.look, REAL) and game.enchants[16][1] == 803 and game.enchants[18][1] == 0,
	"resetting everything puts your real look and glows back")
-- 3.2.2 / DmorphHelper v26 (user: "still full character popping... stop this for good"): a
-- picked look is held; the server writing your look fields again rewrites and rebuilds nothing.
do
	local held, lookRebuilds = nil, 0
	function DmorphHelper_HoldLook(a, b, c, d, e, ra, rb, rc, rd, re)
		if a == nil then
			if held then
				local real = held
				held = nil
				if not sameLook(game.look, real) then
					game.look = real
					lookRebuilds = lookRebuilds + 1
				end
			end
			return 1
		end
		if not held then
			held = ra and { ra, rb, rc, rd, re } or game.look
		end
		if not sameLook(game.look, { a, b, c, d, e }) then
			game.look = { a, b, c, d, e }
			lookRebuilds = lookRebuilds + 1
		end
		return 1
	end
	function DmorphHelper_GetRealLook()
		local l = held or game.look
		return l[1], l[2], l[3], l[4], l[5], held and 1 or 0
	end
	DmorphOcto.StepOwnLook(1, 1)
	Mock.Tick(1.1)
	check(held and sameLook(held, REAL) and not sameLook(game.look, REAL) or false, "v26: a picked look is held, the real one kept aside")
	local rebuilt, writes = lookRebuilds, game.lookWrites
	held = { REAL[1], REAL[2], REAL[3], REAL[4], REAL[5] } -- the server writes the look fields again
	Mock.Tick(2.2)
	check(lookRebuilds == rebuilt and game.lookWrites == writes, "the server writing your look again: no rewrite, no rebuild (no pop)")
	slash("demorph all")
	Mock.Tick(1.1)
	check(sameLook(game.look, REAL) and held == nil, "resetting lets go and shows your real look")
	DmorphHelper_HoldLook, DmorphHelper_GetRealLook = nil, nil
end
-- The pop log names each whole-character rebuild.
do
	local pops = {}
	function DmorphHelper_GetPops()
		return table.getn(pops), 100000
	end
	function DmorphHelper_GetPop(i)
		local p = pops[table.getn(pops) - i + 1]
		if p then
			return p[1], p[2], p[3], 2
		end
	end
	DmorphOcto.WatchPops()
	slash("dmorph pops")
	check(contains(lastChat(), "No whole-character pops"), "/dmorph pops with none yet")
	slash("dmorph pops watch")
	check(contains(lastChat(), "Pop watch on"), "/dmorph pops watch turns live naming on")
	table.insert(pops, { 300, "VanillaHelpers.dll+2a1f", "" })
	Mock.Tick(1.1)
	check(contains(allChat(), "Pop") and contains(allChat(), "VanillaHelpers (a morph went on or off)"),
		"a new pop is named in chat as it happens")
	table.insert(pops, { 100, "DmorphHelper.dll+1234", "race byte repaired" })
	slash("dmorph pops")
	check(contains(allChat(), "DMorph: race byte repaired"), "/dmorph pops lists them with DMorph's reason")
	slash("dmorph pops off")
	-- 3.2.3: anyone can turn it on and copy a report from the Setup panel.
	if not (DmorphOctoFrame and DmorphOctoFrame:IsVisible()) then
		slash("")
	end
	Mock.Click(DmorphOctoSetupButton)
	check(contains(DmorphOctoSetupPopWatch.text, "Pop watch: off"), "Setup shows Pop watch off")
	Mock.Click(DmorphOctoSetupPopWatch)
	check(contains(DmorphOctoSetupPopWatch.text, "Pop watch: on") and DmorphOcto.GetPopWatch(), "one click turns it on")
	function DmorphHelper_GetQuietItems()
		return 1, 4, 2, 0, "E9 00 00 00 00 90 90 90"
	end
	Mock.Click(DmorphOctoSetupPopCopy)
	DmorphHelper_GetQuietItems = nil
	local report = DmorphOctoSetupPopReport:GetText() or ""
	check(DmorphOctoSetupPopReport:IsShown() and DmorphOctoSetupPopReport.focus and contains(report, "DMorph 5.0.0")
		and contains(report, "race byte repaired") and contains(report, "VanillaHelpers"),
		"Copy pop report shows the versions and the latest pops, selected to copy")
	Mock.Click(DmorphOctoSetupPopWatch)
	check(not DmorphOcto.GetPopWatch(), "and another click turns it off")
	Mock.Click(DmorphOctoSetupClose)
	DmorphHelper_GetPops, DmorphHelper_GetPop = nil, nil
end
check(game.ownRace == 1, "the helper keeps your own race without a race morph too (loading screens)")
-- crash 25 Dec 2026 (0x004D38AE): the helper forgot it, a loading screen went by, the skill list read a missing row
game.ownRace = 0
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.2)
check(game.ownRace == 1, "after a loading screen the helper is told your own race again")
game.race = 2 -- the morph's race left behind with your own model showing
Mock.Tick(1.1)
check(game.race == 1 and vh.display == vh.serverDisplay, "a morph's race left in the byte after a reset goes back to your own")
-- A race with no list (High Elf here) keeps the NPC rows.
press(DmorphOctoRace10Male)
check(contains(DmorphOctoRacesHint.text, "an NPC has"), "a race with no look list uses NPC looks")
removeHelper()

------------------------------------------------------------------------------
-- Ported models (Data/Ported.lua, made by the porting tool on one PC).
Mock.portedData = "60001\tPandaren Yeti Mount (Brown)\tmount\n60011\tTest Ported Thing\t\n"
Mock.portedItems = "900001\t90001\t207\t647\tWarglaive of Azzinoth\t0\t5\n900002\t90002\t208\t647\tBig Ported Sword\n900004\t90004\t207\t25\tWarglaive of Azzinoth (Left) (look 2)\t0\t4\t1\n900005\t90005\t201\t756\tShadowmourne\t0\t4\n"
	.. "900003\t90003\t406\t647\tPorted Shield\n"
	.. "901001\t120001\t404\t2955\tPorted Plate Helm\t1\n901002\t120002\t404\t16966\tPorted Plate Chest\t5\n"
	.. "901003\t120003\t401\t16966\tPorted Robe\t5\n901004\t120004\t401\t99999\tPorted Cloth Mantle\t3\n"
Mock.serverItems[16966] = { "Breastplate of Wrath", 4, "INVTYPE_CHEST" }
Mock.portedSets = "Ported Plate Set\t901001,901002\t7\nPorted Robe Set\t901003\nPorted Plate Set (Mythic)\t901002,901003\t7\n"
loadUI()
installMorphAPI()
local pc = DmorphOcto.GetCreatureCatalog()
local yeti = pc.byID[60001]
check(yeti and pc.names[yeti] == "Pandaren Yeti Mount (Brown)" and pc.kind[yeti] == DmorphOcto.KIND_PORTED
	and contains(pc.tags[yeti] or "", "mount"), "a ported mount is in the catalogue, as a mount")
local thing = pc.byID[60011]
check(thing and not contains(pc.tags[thing] or "", "mount"), "a ported model without the mount tag isn't one")
check(DmorphOcto.IsPorted(60001) and not DmorphOcto.IsPorted(49), "IsPorted knows them")
local sortedOK = true
for i = 2, pc.count do
	if pc.lower[i - 1] > pc.lower[i] then
		sortedOK = false
	end
end
check(sortedOK, "the catalogue stays sorted by name")
slash("")
Mock.Click(DmorphOctoTabMounts)
Mock.Click(DmorphOctoMountFilter)
pickMenu("Ported", true)
check(DmorphOctoMountFilter.text == "Ported mounts" and tonumber(DmorphOctoMountListRow1.info.text) == 60001
	and not DmorphOctoMountListRow2:IsVisible(),
	"the Mounts tab's Ported filter lists the ported mounts only (not every ported model)")
Mock.Click(DmorphOctoMountFilter)
pickMenu("Mount models")
DmorphOcto_ToggleUI()
slash("morph 60001")
local sharedDisplay, _, sharedMount = DmorphOcto.GetSharedLook()
check(vh.display == 60001 and sharedDisplay == nil, "you can morph into it, and others aren't sent it")
slash("demorph all")
-- Ported weapons (DmorphOcto_PortedItems, DmorphHelper v11 virtual items).
local mh = DmorphOcto.GetItemCatalog(16)
local glaive = mh.byID[900001]
check(glaive and mh.names[glaive] == "Warglaive of Azzinoth" and mh.kind[glaive] == DmorphOcto.KIND_PORTED
	and mh.byID[900002] and not mh.byID[900003], "ported weapons are in the slots their kind fits")
check(DmorphOcto.GetItemCatalog(17).byID[900001] and DmorphOcto.GetItemCatalog(17).byID[900003]
	and DmorphOcto.GetItemCatalog(17).byID[900002], "one-handers and shields in the off hand, and (since 2.25, held one-handed) two-handers")
check(DmorphOcto.GetItemType(900001) == 207 and DmorphOcto.IsPortedItem(900001), "they know their kind")
check(mh.quality[glaive] == 5 and mh.quality[mh.byID[900002]] == 4,
	"a ported item has its Retail quality (slot 0 = by kind), epic without one")
check(mh.quality[mh.byID[900004]] >= 5 and mh.quality[mh.byID[900005]] == 5,
	"4.4.1: listed as epic, a ported legendary (same name as the game's, or a Retail one) counts as legendary")
DmorphOcto.RegisterPortedItems()
check(not Mock.virtualItems or (Mock.virtualItems[900004] and Mock.virtualItems[900004][3] == 1
	and Mock.virtualItems[900001][3] == 0), "4.4.2: a ported item can carry its own sheathe (the Warglaives on the back)")
local legendary = DmorphOcto.FilterCatalog(mh, "", nil, 5)
local hasGlaive, hasArtifact = false, false
for i = 1, table.getn(legendary) do
	if legendary[i] == glaive then
		hasGlaive = true
	end
	if mh.quality[legendary[i]] == 6 then
		hasArtifact = true
	end
end
check(hasGlaive and hasArtifact, "Legendary lists legendaries and artifacts (quality 6)")
slash("item 16 900001")
check(vh.items[16] ~= 900001 and contains(lastChat(), "DmorphHelper v11"), "without DmorphHelper v11 a ported weapon explains")
installHelper(REAL)
local SHIELD = 876   -- a shield in Data/ItemTypes.lua (kind 406)
-- The template (a real item the record is copied from) must be known to the
-- game: wearing a ported item without it turned the player white (guns, thrown).
slash("item 17 900003")
check(vh.items[17] ~= 900003 and contains(lastChat(), "hasn't loaded an item to copy"),
	"a ported item whose template the game doesn't know yet isn't worn, and says why")
Mock.serverItems[SHIELD] = { "Some Shield", 1, "INVTYPE_SHIELD" }
slash("item 17 900003")
check(vh.items[17] == 900003 and game.virtual[900003] and game.virtual[900003][1] == SHIELD,
	"it borrows another item of its kind the game knows")
slash("item 17 0")
Mock.serverItems[SHIELD] = nil
Mock.serverItems[647] = { "Arcanite Reaper", 4, "INVTYPE_2HWEAPON" }
slash("item 16 900001")
check(vh.items[16] == 900001 and game.virtual[900001] and game.virtual[900001][1] == 647
	and game.virtual[900001][2] == 90001 and game.virtual[900002], "with it, the weapon is registered and worn")
local _, sharedItems = DmorphOcto.GetSharedLook()
check(sharedItems[16] == nil, "and others aren't sent it")
-- Ported looks go to DMorph users with the same pack, as a fourth look part
-- ("P<pack>_<display>_<mount>_<items>") that older DMorph ignores.
local function b36(n)
	local digits, text = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", ""
	while n > 0 do
		text = string.sub(digits, math.mod(n, 36) + 1, math.mod(n, 36) + 1) .. text
		n = math.floor(n / 36)
	end
	return text
end
local pack = DmorphOcto.GetPortedPack()
check(pack and string.find(pack, "^P%d+x%d+x%d+$"), "the ported pack is named from how many rows Ported.lua's lists have")
wait(6)
quiet()
local pally = "0x00000000000A0002"
Mock.units.target = { name = "Porter", guid = pally, friendly = true, display = 50 }
ask("Porter", "Q Tester")
wait(4)
local sentLook = channelSays("DMO2 L ")
local portedPart = "P" .. pack .. "_0_0_p" .. b36(900001)
check(sentLook and contains(sentLook.msg or sentLook.text, portedPart)
	and not contains(sentLook.msg or sentLook.text, " p" .. b36(900001)),
	"your ported weapon goes out as the ported part, not in the look older DMorph reads")
local base = string.gsub(sentLook.msg or sentLook.text, "^DMO2 L (%S+ %S+ %S+).*$", "%1")
hear("Porter", "L 0 0 - " .. pally .. " P" .. pack .. "_0_0_p" .. b36(900002))
wait(0.5)
check(morphOf(pally).items[16] == 900002, "a DMorph user with the same pack shows their ported weapon")
hear("Porter", "L 0 0 - " .. pally .. " Pother1_0_0_p" .. b36(900001))
wait(1.5)
check(morphOf(pally).items[16] == nil, "with another pack, their ported parts don't go on (their normal look does)")
hear("Porter", "L 0 0 - " .. pally .. " s150 P" .. pack .. "_0_0_p" .. b36(900002))
wait(1.5)
check(morphOf(pally).items[16] == 900002, "the ported part is read after a size too")
-- 2.28.0: how weapons are held and sheathed is shared ("w" token, "W" message).
;(function()
	local kept647, kept25 = Mock.serverItems[647], Mock.serverItems[25]
	Mock.serverItems[647] = { "Destiny", 4, "INVTYPE_2HWEAPON" }
	Mock.serverItems[25] = { "Worn Shortsword", 1, "INVTYPE_WEAPON" }
	local ownWeapon = DmorphOctoDB.items[16]
	hear("Porter", "L 0 0 p" .. b36(647) .. " " .. pally .. " wp-b")
	wait(1.5)
	local theirs = morphOf(pally).items[16]
	check(theirs and theirs >= 880001 and theirs < 900000 and game.virtual[theirs][1] == 647
		and game.virtual[theirs][3] == 1, "a DMorph user's weapon sheathed on their back shows that way")
	hear("Porter", "W -")
	wait(1.5)
	check(morphOf(pally).items[16] == 647, "a W message without ways shows their weapon as it is")
	hear("Porter", "W wpos")
	wait(1.5)
	local held = morphOf(pally).items[16]
	check(held and held >= 880001 and held < 900000 and game.virtual[held][3] == 3,
		"a W message changes how it's held and sheathed")
	quiet()
	DmorphOcto.SetItem(16, 647)
	DmorphOcto.SetWeaponSheath(16, "back")
	wait(3)
	check(channelSays(" wp-b"), "how your weapon is sheathed goes out to DMorph users around you")
	quiet()
	ask("Porter", "Q Tester")
	wait(4)
	check(channelSays(" wp-b"), "and with your look when someone asks")
	-- 2.29.0: extra wear is shared ("x" token, "X" message).
	hear("Porter", "L 0 0 - " .. pally .. " x" .. b36(15473))
	wait(1.5)
	local theirAuras = game.auras[pally] or {}
	check(theirAuras[31] == 15473, "a DMorph user's extra wear shows on them")
	-- 25 Dec: the copy for the body they show, not the Human man's.
	local raceWas, sexWas = UnitRace, UnitSex
	function UnitRace(unit) if unit == "player" then return raceWas(unit) end return "Tauren", "Tauren" end
	function UnitSex(unit) if unit == "player" then return sexWas(unit) end return 2 end
	hear("Porter", "X " .. b36(960950))
	wait(1.5)
	check(theirAuras[31] == 1172549, "their hat is the one made for their race (" .. tostring(theirAuras[31]) .. ")")
	UnitRace, UnitSex = raceWas, sexWas
	hear("Porter", "X -")
	wait(1.5)
	check(theirAuras[31] == 0, "an X message without looks takes theirs off")
	quiet()
	DmorphOcto.ToggleExtraWear(15473)
	wait(3)
	check(channelSays("DMO2 X " .. b36(15473)) or channelSays(" x" .. b36(15473)),
		"your extra wear goes out to DMorph users around you")
	DmorphOcto.ClearExtraWear()
	wait(3)
	DmorphOcto.SetWeaponSheath(16, nil)
	DmorphOcto.SetItem(16, ownWeapon or 0)
	Mock.serverItems[647], Mock.serverItems[25] = kept647, kept25
	wait(3)
end)()
quiet()
ask("Porter", "Q Tester:" .. fingerprint(base))
wait(4)
check(channelSays("DMO2 L ") and not channelSays("DMO2 H "), "a fingerprint without your ported part asks for the whole look")
quiet()
ask("Porter", "Q Tester:" .. fingerprint(base .. " " .. portedPart))
wait(4)
check(channelSays("DMO2 H ") and not channelSays("DMO2 L "), "one with it is answered with a fingerprint")
Mock.units.target = nil
-- Ported armour names its slot; ported sets come from DmorphOcto_PortedSets.
-- (3.0: a set's colours open under its row: see the end of this block.)
local helm = DmorphOcto.GetItemCatalog(1)
check(helm.byID[901001] and helm.kind[helm.byID[901001]] == DmorphOcto.KIND_PORTED and not helm.byID[901002]
	and DmorphOcto.GetItemCatalog(5).byID[901002] and not DmorphOcto.GetItemCatalog(16).byID[901001],
	"ported armour is only in its own slot")
local sc = DmorphOcto.GetSetCatalog()
local ps = sc.byID[900001]
check(ps and sc.names[ps] == "Ported Plate Set" and sc.kind[ps] == DmorphOcto.KIND_PORTED
	and sc.types[ps] == 404, "a ported set is in the Sets list, as plate")
local setsSorted = true
for i = 2, sc.count do
	if sc.lower[i - 1] > sc.lower[i] then
		setsSorted = false
	end
end
check(setsSorted, "the sets stay sorted by name")
do
	-- Expansion sets have no names in the client: a Chinese search uses Data/SetNamesZh.lua (MarcoH, 17 Dec).
	local real = DmorphOcto.SetLocalNames()
	check(real and real["astral gladiator's plate armor"] and real["arcanist regalia"],
		"Retail's Chinese set names are read from Data/SetNamesZh.lua")
	DmorphOcto.setLocalNames = { ["ported plate set"] = "\230\152\159\231\149\140\230\157\191\231\148\178" }
	local found, c = DmorphOcto.FilterCatalog(sc, "\230\152\159\231\149\140")
	check(c == 2 and sc.kind[found[1]] == DmorphOcto.KIND_PORTED and sc.kind[found[2]] == DmorphOcto.KIND_PORTED,
		"a Chinese search finds a ported set and its looks by the set's Chinese name")
	local _, z = DmorphOcto.FilterCatalog(sc, "\233\190\153\233\190\153")
	check(z == 0, "and a Chinese word in no name finds no ported set")
	DmorphOcto.setLocalNames = real
end
-- The game answers a ported item with its template's record (name included):
-- set tooltips and messages use the ported name.
Mock.serverItems[901001] = { "Hooded Cowl", 1, "INVTYPE_HEAD" }
check(DmorphOcto.DescribeItem(901001, 1) == "[Ported Plate Helm] (901001)", "a ported piece is named by its own name")
Mock.serverItems[901001] = nil
local wore = DmorphOcto.WearSet(ps)
check(wore and vh.items[1] == 901001 and vh.items[5] == 901002, "wearing it puts both pieces on")
-- Another set takes the last one's pieces off where it has none (user: a helmet stayed on);
-- items that aren't set pieces stay.
DmorphOcto.SetItem(16, 900002)
local robeSet = sc.byID[900002]
local msg
wore, msg = DmorphOcto.WearSet(robeSet)
check(wore and vh.items[5] == 901003 and vh.items[1] == 0 and DmorphOctoDB.items[1] == 0,
	"the next set takes the last set's helmet off (by default the slot then shows nothing)")
check(vh.items[16] == 900002, "and keeps an item that isn't a set piece")
-- Your own gear under sets: hidden by default (user: their robe showed through 5-piece sets).
check(DmorphOcto.GetHideGearUnderSets() and vh.items[7] == 0 and vh.items[8] == 0 and vh.items[19] == 0
	and contains(msg, "your own gear hidden in"), "slots the set has no piece for show nothing, and it says so")
check(DmorphOcto.DescribeItem(0, 7) == "nothing (your own gear hidden)", "a hidden slot is described as such")
DmorphOcto.SetItem(15, 2955) -- a piece picked on its own
DmorphOcto.SetHideGearUnderSets(false)
wore = DmorphOcto.WearSet(ps)
check(wore and vh.items[1] == 901001 and vh.items[7] == nil and vh.items[8] == nil,
	"with own gear shown, the slots the last set hid show your own gear again")
check(vh.items[15] == 2955, "an item picked on its own stays either way")
DmorphOcto.SetHideGearUnderSets(true)
wore = DmorphOcto.WearSet(ps)
check(vh.items[1] == 901001 and vh.items[5] == 901002 and vh.items[7] == 0 and vh.items[15] == 0,
	"with own gear hidden a set shows only its pieces (an item picked on its own goes too)")
check(vh.items[16] == 900002, "weapons the set has none for keep what they show")
-- Locked slots (user, 25 Dec): going through sets leaves them alone.
DmorphOcto.SetItem(1, 2955)
DmorphOcto.LockSlot(1)
DmorphOcto.LockSlot(7)
DmorphOcto.SetItem(7, 0)
wore, msg = DmorphOcto.WearSet(robeSet)
check(wore and vh.items[1] == 2955 and vh.items[5] == 901003 and vh.items[7] == nil and contains(msg, "Locked slots kept: 2."),
	"a set leaves locked slots alone: the piece, and your own gear")
wore = DmorphOcto.WearSet(ps)
check(vh.items[1] == 2955 and vh.items[5] == 901002, "also a set with a piece of its own for the slot")
DmorphOcto.BirthdaySuit()
check(vh.items[1] == 2955 and vh.items[5] == 0, "Birthday suit leaves a locked piece on")
DmorphOcto.SetItem(1, 19019)
check(vh.items[1] == 19019 and DmorphOcto.IsLocked(1), "your own pick still changes a locked slot, and it stays locked")
DmorphOcto.LockSlot(1)
check(not DmorphOcto.IsLocked(1) and DmorphOcto.IsLocked(7), "unlocking one slot")
DmorphOcto.UnlockSlots()
check(not next(DmorphOctoDB.locks), "unlocking every slot")
wore = DmorphOcto.WearSet(ps)
check(vh.items[1] == 901001 and vh.items[7] == 0, "unlocked: the set takes every slot again")
-- Clicking the set again changes nothing (each change reloads the model; pieces
-- seemed to toggle at random: user), but one rebuild puts back what the game redrew.
local callsBefore, rebuildsBefore = vh.calls, game.rebuilds
wore = DmorphOcto.WearSet(ps)
check(wore and vh.calls == callsBefore and game.rebuilds == rebuildsBefore + 1,
	"clicking the same set again doesn't change any slot, just rebuilds once")
local wasShown = DmorphOctoFrame:IsVisible()
if not wasShown then
	DmorphOcto_ToggleUI()
end
Mock.Click(DmorphOctoTabSets)
check(DmorphOctoSetGear.text == "Own gear: hidden", "the Sets tab shows the setting")
Mock.Click(DmorphOctoSetGear)
check(not DmorphOcto.GetHideGearUnderSets() and DmorphOctoSetGear.text == "Own gear: shown", "its button switches it")
Mock.Tick(0.5)
Mock.Click(DmorphOctoSetGear)
check(DmorphOcto.GetHideGearUnderSets(), "and back")
DmorphOcto.SetItem(15, 0)
-- Its preview card (user, 16 Oct: stuck on "Loading from the server..." for a
-- ported set): it waits for a template, says so after a while, and shows the
-- piece once a known shoulder can stand in, as when you wear it.
do
Mock.Click(DmorphOctoTabItems)
for _ = 1, 20 do
	if DmorphOctoItemSlotLabel.text == "Shoulder" then
		break
	end
	Mock.Click(Mock.FindButton(">"))
end
Mock.Type(DmorphOctoItemSearch, "ported cloth mantle")
local mantleRow = DmorphOctoItemListRow1
check(mantleRow:IsVisible() and mantleRow.text.text == "Ported Cloth Mantle", "the shoulder list has the ported mantle")
Mock.itemRequests = {}
Mock.RunScript(mantleRow, "OnEnter")
check(DmorphOctoItemsBoxStatus.text == "Loading from the server..."
	and not contains(" " .. table.concat(Mock.itemRequests, " ") .. " ", " 901004 "),
	"its preview waits for a template, without asking the server for the ported item's own ID")
for _ = 1, 10 do
	Mock.Tick(1)
end
check(DmorphOctoItemsBoxStatus.text == "The server didn't send this.", "after a while the card says it didn't come")
local standIn
for id in pairs(DmorphOcto.GetItemCatalog(3).byID) do
	if id < 900000 then
		standIn = id
		break
	end
end
Mock.serverItems[standIn] = { "Some Mantle", 2, "INVTYPE_SHOULDER" }
Mock.Tick(1.1)
local triedMantle = false
for _, id in ipairs(DmorphOctoItemsBoxModel.tried or {}) do
	if id == 901004 then
		triedMantle = true
	end
end
check(triedMantle and DmorphOctoItemsBoxStatus.text == "", "a known shoulder stands in and the card shows it")
Mock.RunScript(mantleRow, "OnLeave")
Mock.serverItems[standIn] = nil
Mock.Type(DmorphOctoItemSearch, "")
DmorphOcto.SetItem(3, 0)
slash("demorph all")
end
-- A ported shoulder whose template the game doesn't know borrows a known
-- shoulder, never another slot's item of its kind (a cloth hat drew it on the head).
slash("item 3 901004")
check(vh.items[3] ~= 901004 and contains(lastChat(), "hasn't loaded an item to copy"),
	"a known cloth hat doesn't stand in for a cloth shoulder")
local mantle
for id in pairs(DmorphOcto.GetItemCatalog(3).byID) do
	if id < 900000 then
		mantle = id
		break
	end
end
Mock.serverItems[mantle] = { "Some Mantle", 2, "INVTYPE_SHOULDER" }
slash("item 3 901004")
check(vh.items[3] == 901004 and game.virtual[901004] and game.virtual[901004][1] == mantle,
	"a known shoulder does")
-- A ported piece only goes in its own slot: outfits saved before the pack was
-- renumbered put a belt on the head..., which left the character invisible (user, 16 Oct).
slash("item 1 901002")
check(vh.items[1] ~= 901002 and DmorphOctoDB.items[1] == nil and contains(lastChat(), "is a Chest piece"),
	"a ported chest piece isn't put on the head, and it says why")
Mock.serverItems[mantle] = nil
slash("demorph all")
-- Glows from later expansions (DmorphOcto_PortedGlows) come after the game's.
DmorphOcto_GlowData = GLOWS
DmorphOcto_PortedGlows = "155\t2673\tMongoose\tMongooseGlow_High\n158\t2671\tSunfire\tSunfireGlow_High\n"
local gl = DmorphOcto.GetGlows()
check(gl.count == 6 and gl.name[5] == "Mongoose" and gl.ported[5] and gl.ported[6] and not gl.ported[4],
	"ported glows are listed after the game's")
check(DmorphOcto.DescribeGlow(2671) == "Sunfire", "and named")
local _, portedCount = DmorphOcto.FilterGlows("ported")
check(portedCount == 2, "searching \"ported\" finds them")
if not DmorphOctoFrame:IsVisible() then
	DmorphOcto_ToggleUI()
end
Mock.Click(DmorphOctoTabGlows)
Mock.Type(DmorphOctoGlowSearch, "")
check(DmorphOctoGlowListRow5.text.text == "Mongoose" and string.find(DmorphOctoGlowListRow5.sub.text, "Later expansion", 1, true)
	and string.find(DmorphOctoGlowListRow4.sub.text, "Classic glow", 1, true), "the Glows tab marks them")
press(DmorphOctoGlowListRow5)
check(game.enchants[16][1] == 2673 and DmorphOctoGlowState.text == "Main hand: Mongoose", "clicking one puts its enchant on")
slash("demorph all")
DmorphOcto_PortedGlows = nil
removeHelper()
-- 3.0 (user: "a way to select the different options that is neat"): a set's colours open as
-- rows under it, clicking it again closes them; one expansion at a time.
do
	if not DmorphOctoFrame:IsVisible() then
		DmorphOcto_ToggleUI()
	end
	Mock.Click(DmorphOctoTabSets)
	Mock.Type(DmorphOctoSetSearch, "ported plate")
	local row1, row2 = DmorphOctoSetListRow1, DmorphOctoSetListRow2
	check(row1.text.text == "Ported Plate Set" and contains(row1.info.text, "2 colours") and not row2:IsVisible(),
		"a set with colours is one row, saying how many")
	press(row1)
	check(row2:IsVisible() and contains(row2.text.text, "Mythic") and not contains(row2.text.text, "Ported Plate"),
		"clicking it opens its colours under it")
	press(row2)
	check(DmorphOctoSetListRow2:IsVisible() and DmorphOcto.GetSetCatalog().names[DmorphOcto.GetSetCatalog().count] ~= nil,
		"clicking a colour wears it and leaves the rows open")
	press(row1)
	check(not row2:IsVisible(), "clicking the set again closes them")
	press(DmorphOctoExp8)
	check(row1.text.text == "Ported Plate Set" and DmorphOctoBannerTitle.text == "Battle for Azeroth", "an expansion button keeps that expansion's sets and shows its name")
	press(DmorphOctoExp0)
	check(DmorphOctoExp3.art.texture == "Interface\\AddOns\\DmorphOcto\\media\\art\\exp_tiles" and DmorphOctoExp3:GetText() == "WotLK",
		"expansion tiles are the mockup's painted tiles (no pack art needed)")
	Mock.Type(DmorphOctoSetSearch, "")
end
Mock.portedData, Mock.portedItems, Mock.portedSets = nil, nil, nil
Mock.serverItems[647], Mock.serverItems[16966] = nil, nil

-- Rider poses (Ported.lua tag "rider<animation>", DmorphHelper v14).
do
Mock.portedData = "60001\tArchmage's Prismatic Disc\tmount rider120\n60002\tSurf Jelly\tmount rider97\n"
	.. "60003\tSkyrider2 Test\tmount\n60004\tRider 7\t\n"
installHelper({ 1, 1, 1, 1, 1 })
loadUI()
installMorphAPI()
Mock.Fire("PLAYER_ENTERING_WORLD")
Mock.Tick(0.3)
Mock.Tick(0.3)
check(game.poses[60001] == 120 and game.poses[60002] == 97 and DmorphOcto.GetRiderPose(60001) == 120,
	"riders of the discs stand and of the jelly sit: the helper is told at login")
check(game.poses[60003] == nil and game.poses[60004] == nil and DmorphOcto.GetRiderPose(60003) == nil,
	"a name with \"rider\" in it or a mount without the tag keeps the riding pose")
local poseReport = ""
for _, r in ipairs(DmorphOcto.GetSetupReport()) do
	poseReport = poseReport .. r.text
end
check(contains(poseReport, "Riders stand on discs"), "the setup check says rider poses work")
game.posesWork = false
poseReport = ""
for _, r in ipairs(DmorphOcto.GetSetupReport()) do
	poseReport = poseReport .. r.text
end
check(contains(poseReport, "couldn't change the riding pose"), "and says so when the helper couldn't patch the game")
-- The pack ID counts rows: a list with fixed names or tags (these rider poses,
-- 16 Oct) still matches friends with the same models.
local packBefore = DmorphOcto.GetPortedPack()
Mock.portedData = "60001\tArchmage's Prismatic Disc\tmount\n60002\tSurf Jelly (renamed)\tmount rider97\n"
	.. "60003\tSkyrider2 Test\t\n60004\tRider 7\tmount\n"
loadUI()
check(packBefore == "P4x0x0" and DmorphOcto.GetPortedPack() == packBefore,
	"renamed or retagged rows keep the pack ID")
Mock.portedData = Mock.portedData .. "60005\tOne More\t\n"
loadUI()
check(DmorphOcto.GetPortedPack() == "P5x0x0", "another model makes another pack")
-- 15 Dec 2026 (user: share the dildo): novpack's archive hash joins the pack, its displays count as ported.
Mock.noveltyPack = "AB12CD34"
loadUI()
check(DmorphOcto.GetPortedPack() == "P5x0x0nAB12CD34", "the novelty archive joins the pack ID")
check(DmorphOcto.IsPorted(990101) and DmorphOcto.GetDisplayName(990101) and DmorphOcto.IsPorted(990148)
	and not DmorphOcto.IsPorted(990149), "novelty displays are ported models on a PC with the archive")
Mock.noveltyPack = nil
loadUI()
check(DmorphOcto.GetPortedPack() == "P5x0x0" and not DmorphOcto.IsPorted(990101)
	and not DmorphOcto.GetDisplayName(990101), "without the archive they are unknown, so never shown")
end
removeHelper()
Mock.portedData = nil
loadUI()
check(not DmorphOcto.GetCreatureCatalog().byID[60001], "without Data/Ported.lua there are no ported models")

-- 2.26.0 (user, 30 Oct: "the invisible items are back" after a relog).
DmorphOcto.HideItem(6)
loadUI()
check(DmorphOctoDB.items[6] == 0 and DmorphOcto.GetState().items[6] == 0, "an invisible slot stays invisible after a /reload")
DmorphOcto.SetItem(6, 0)
-- 2.23.0 (user): a pop-up at login or /reload when DmorphHelper is missing or out of date.
;(function()
	local function setupPopup()
		for _, p in ipairs(Mock.popups) do
			if p.which == "DMORPHOCTO_SETUP" then
				return p.arg
			end
		end
	end
	Mock.Tick(6)
	check(contains(setupPopup() or "", "DmorphHelper isn't running"), "logging in without DmorphHelper shows a pop-up")
	installHelper({ 1, 2, 3, 4, 5 })
	local newest = DmorphHelper_Version
	function DmorphHelper_Version()
		return 15
	end
	loadUI()
	Mock.Tick(2)
	check(setupPopup() == nil, "not straight away: a few seconds after the loading screen")
	Mock.Tick(4)
	check(contains(setupPopup() or "", "v15 is running"), "an older DmorphHelper shows a pop-up with both versions")
	StaticPopupDialogs.DMORPHOCTO_SETUP.OnCancel()
	loadUI()
	Mock.Tick(6)
	check(setupPopup() == nil, "Don't remind me keeps it away after a /reload")
	DmorphOctoAccount.setupNagOff = nil
	DmorphHelper_Version = newest
	loadUI()
	Mock.Tick(6)
	check(setupPopup() == nil, "with the right DmorphHelper there's no pop-up")
	removeHelper()
end)()

-- 2.18.0 Slutmog (user, 18 Oct): an Items source listing Data/Slutmog.lua's revealing
-- pieces (measured from the body textures) and OctoWoW's invisible Unseen Fashion items.
;(function()
	-- 2.19.0: its own tab (all slots in one list) instead of an Items source choice.
	check(table.getn(DmorphOcto.ITEM_FILTERS) == 4, "the Items source menu is back to its four choices")
	local sc = DmorphOcto.GetSlutmogCatalog()
	local onlyListed, loinclothSlot = true, nil
	for i = 1, sc.count do
		if not DmorphOcto.IsSlutmogItem(sc.ids[i], sc.lower[i]) then
			onlyListed = false
		end
		if sc.ids[i] == 3309 then
			loinclothSlot = sc.slots[i]
		end
	end
	check(sc.count > 0 and onlyListed and loinclothSlot == 7,
		"the Slutmog list holds only listed pieces, each with its slot (Barbaric Loincloth: legs)")
	check(not sc.byID[2955], "a piece that isn't listed isn't in the Slutmog list")
	check(not DmorphOcto.IsSlutmogItem(2955, "first mate hat"), "a piece that isn't listed stays out")
	check(DmorphOcto.IsSlutmogItem(109, "summer collection of unseen fashion: tabard"),
		"OctoWoW's Unseen Fashion pieces count, by name")
	local hid, hideMsg = DmorphOcto.HideItem(5)
	check(hid and vh.items[5] == 0 and DmorphOctoDB.items[5] == 0 and contains(hideMsg, "invisible"),
		"Invisible shows nothing in the slot")
	check(not DmorphOcto.HideItem(16), "weapons can't be made invisible")
	DmorphOcto.SetItem(5, 0)
	check(vh.items[5] == nil and DmorphOctoDB.items[5] == nil, "Use my own gear brings the slot back")
	-- Birthday suit: every armour slot shows nothing, weapons stay.
	DmorphOcto.SetItem(16, 2955)
	local naked = DmorphOcto.BirthdaySuit()
	local allHidden = true
	for _, slot in ipairs(DmorphOcto.SLUTMOG_SLOTS) do
		if vh.items[slot] ~= 0 then
			allHidden = false
		end
	end
	check(naked and allHidden and vh.items[16] == 2955, "Birthday suit hides every armour slot and keeps weapons")
	DmorphOcto.SetItem(16, 0)
end)()

-- Skinned armour pieces: one spell per piece per body, only for bodies built.
;(function()
	DmorphOcto_PortedSkinBase = 970000
	DmorphOcto_PortedSkin = "900500\t3:1048575,7:2048\n900501\t4:1\n"
	local s = DmorphOcto.SkinSpells({ [8] = 900500, [6] = 900501 }, 6, 1)
	check(table.getn(s) == 2 and s[1] == 970000 + 3 * 20 + 11 and s[2] == 970000 + 7 * 20 + 11 or false,
		"Tauren female wears both feet pieces (bit 11 set in both)")
	s = DmorphOcto.SkinSpells({ [8] = 900500, [6] = 900501 }, 1, 0)
	check(table.getn(s) == 2 and s[1] == 970000 + 4 * 20 or false, "Human male: belt piece built only for him, feet piece 3")
	s = DmorphOcto.SkinSpells({ [16] = 900500 }, 1, 0)
	check(table.getn(s) == 0, "weapon slots wear no skin pieces")
	-- A ported race: its own list and spell block (base + unit * 2 + gender).
	DmorphOcto_PortedRaceSkin = { [11] = { base = 1400000, list = "900500\t3:3,9:1\n" } }
	s = DmorphOcto.SkinSpells({ [8] = 900500 }, 11, 1)
	check(table.getn(s) == 1 and s[1] == 1400000 + 3 * 2 + 1 or false, "a Draenei female wears her own piece (unit 9 is male only)")
	s = DmorphOcto.SkinSpells({ [8] = 900500 }, 11, 0)
	check(table.getn(s) == 2 and s[2] == 1400000 + 9 * 2 or false, "a Draenei male wears both")
	-- "Fits my race": a set fits when each of its 3D pieces exists for the body shown.
	local cat = { pieces = { { 900500 }, { 900501 }, { 1234 } } }
	local realBody = DmorphOcto.GetBodyRace
	DmorphOcto.GetBodyRace = function() return 11, 0 end
	check(DmorphOcto.SetFits(cat, 1) and not DmorphOcto.SetFits(cat, 2) and DmorphOcto.SetFits(cat, 3),
		"Draenei male: the set with his piece fits, the one without a Draenei model doesn't, a texture-only set does")
	DmorphOcto.GetBodyRace = function() return 1, 0 end
	check(DmorphOcto.SetFits(cat, 1) and DmorphOcto.SetFits(cat, 2), "Human male: both sets have his pieces")
	DmorphOcto.GetBodyRace = function() return 6, 1 end
	check(DmorphOcto.SetFits(cat, 1) and not DmorphOcto.SetFits(cat, 2), "Tauren female: the belt was built only for human males")
	DmorphOcto.GetBodyRace = realBody
	local fits
	for _, f in ipairs(DmorphOcto.SET_FILTERS) do fits = fits or f.fits end
	check(fits, "the Sets source menu offers Fits my race")
	DmorphOcto_PortedRaceSkin = nil
	DmorphOcto_PortedSkinBase = nil
end)()

-- 25 Dec: favourites for sets, items and extras; a star on every row.
;(function()
	local M = DmorphOcto
	M.ResetAll()
	if not (DmorphOctoFrame and DmorphOctoFrame:IsVisible()) then
		DmorphOcto_ToggleUI()
	end
	Mock.Tick(0.5)
	local before = table.getn(M.GetFavourites())
	Mock.Click(DmorphOctoTabSets)
	Mock.Tick(0.5)
	local first, second = DmorphOctoSetListRow1.text.text, DmorphOctoSetListRow2.text.text
	check(DmorphOctoSetListRow1.starButton:IsVisible() and not DmorphOctoSetListRow1.star.shown, "a set row has a faint star")
	Mock.Click(DmorphOctoSetListRow1.starButton)
	check(M.IsFav("set", first) and DmorphOctoSetListRow1.star.shown and contains(DmorphOctoFrameStatus.text, "favourites"),
		"one click on the star keeps the set")
	Mock.Click(DmorphOctoSetListRow2, "RightButton")
	check(M.IsFav("set", second) and next(DmorphOctoDB.items) == nil, "right-click does it too, without wearing the set")
	Mock.Click(DmorphOctoSetFavOnly)
	check(DmorphOctoSetCount.text == "2 sets" and DmorphOctoSetFavOnly.locked, "Favourites: only the starred sets")
	Mock.Click(DmorphOctoSetListRow2, "RightButton")
	check(DmorphOctoSetCount.text == "1 set" and DmorphOctoSetListRow1.text.text == first, "taken off: gone from the list at once")
	Mock.Click(DmorphOctoSetFavOnly)
	check(DmorphOctoSetCount.text ~= "1 set" and not DmorphOctoSetFavOnly.locked, "and every set again")
	Mock.Click(DmorphOctoSlot1)
	Mock.Tick(0.5)
	local item = tonumber(DmorphOctoItemListRow1.info.text)
	Mock.Click(DmorphOctoItemListRow1.starButton)
	check(M.IsFav("item", item) and M.GetAccount().favGear.item[item] == 1, "an item keeps its slot")
	Mock.Click(DmorphOctoItemFavOnly)
	check(not DmorphOctoItemListRow2:IsVisible() and tonumber(DmorphOctoItemListRow1.info.text) == item, "only your favourite helmets")
	Mock.Click(DmorphOctoItemFavOnly)
	press(DmorphOctoItemListRow1)
	Mock.Click(DmorphOctoSlot1, "RightButton")
	pickMenu("Favourite this piece")
	check(not M.IsFav("item", item), "the slot menu takes the piece you wear off")
	Mock.Click(DmorphOctoSlot1, "RightButton")
	pickMenu("Favourite this piece")
	check(M.IsFav("item", item), "and puts it on")
	local extra = M.GetExtraWearCatalog().ids[1]
	M.ToggleFav("extra", extra)
	Mock.Click(DmorphOctoTabFavourites)
	Mock.Tick(0.3)
	check(DmorphOctoFavCount.text == (before + 3) .. " favourites", "the Favourites tab holds every kind: " .. DmorphOctoFavCount.text)
	Mock.Click(DmorphOctoFavFilter)
	pickMenu("Sets")
	check(DmorphOctoFavCount.text == "1 favourite" and DmorphOctoFavListRow1.info.text == "Set", "only sets")
	Mock.RunScript(DmorphOctoFavListRow1, "OnEnter")
	check(DmorphOctoFavouriteGearBox:IsVisible() and not DmorphOctoFavouritesBox:IsVisible(), "a set is tried on, not shown as a model")
	press(DmorphOctoFavListRow1)
	check(next(DmorphOctoDB.items) ~= nil and DmorphOctoFavListRow1.tick.shown, "click wears it")
	Mock.Click(DmorphOctoFavFilter)
	pickMenu("Items")
	press(DmorphOctoFavListRow1)
	check(vh.items[1] == item, "a favourite item goes on in its slot")
	Mock.Click(DmorphOctoFavFilter)
	pickMenu("Extras")
	press(DmorphOctoFavListRow1)
	check(M.IsWearingExtra(extra), "a favourite extra goes on")
	press(DmorphOctoFavListRow1)
	Mock.Click(DmorphOctoFavListRow1.starButton)
	check(not M.IsFav("extra", extra) and DmorphOctoFavCount.text == "0 favourites", "the star takes it off here too")
	Mock.Click(DmorphOctoFavFilter)
	pickMenu("All favourites")
	M.ToggleFav("item", item)
	M.ToggleFav("set", first)
	M.ResetAll()
	Mock.Tick(0.5)
end)()

-- 25 Dec: own gear / look toggle, looks that come off with the item, quick hide per slot.
;(function()
	local M = DmorphOcto
	local function all(slot) return vh.items[slot] end
	local function gear(slot, id)
		Mock.gear[slot] = id and { id } or nil
		Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
		Mock.Tick(0.3)
	end
	local kept = { Mock.gear[1], Mock.gear[5] }
	M.ResetAll()
	check(not M.SetOwnGear(true), "no look yet: nothing to switch")
	gear(1, 2955)
	gear(5, 2955)
	M.SetItem(1, 19019) M.SetItem(5, 18832) M.SetItem(16, 19019)
	M.SetOwnGear(true)
	check(all(1) == nil and all(5) == nil and all(16) == nil, "own gear: no slot shows the look")
	check(M.GetState().items[1] == 19019 and M.GetState().items[16] == 19019, "own gear: the look is kept")
	check(M.ShownItem(1) == nil and next(M.ShownItems()) == nil, "own gear: nothing of the look is shown or shared")
	M.CheckItems()
	check(all(1) == nil, "own gear: the item check leaves it")
	M.SetOwnGear(false)
	check(all(1) == 19019 and all(5) == 18832 and all(16) == 19019, "back to the look in one go")
	local snap
	M.SetOwnGear(true)
	snap = M.SnapshotLook()
	M.SetItem(5, 2955)
	check(not M.GetOwnGear() and all(1) == 19019 and all(5) == 2955, "picking a piece brings the look back on")
	M.WearOutfitTable(snap)
	check(M.GetOwnGear() and all(5) == nil and M.GetState().items[5] == 18832, "a party trick puts back own gear as it was")
	M.SetItem(16, 2955, true)
	check(M.GetOwnGear() and all(16) == nil, "a weapon trigger leaves your own gear on")
	M.SetOwnGear(false)
	-- Off (as before): the look stays on an empty slot.
	gear(1, nil)
	check(all(1) == 19019, "bare slots off: the look stays without a helmet")
	M.SetBareSlots(true)
	check(all(1) == nil and all(5) == 18832, "bare slots on: the empty head shows bare, the chest keeps its look")
	gear(1, 2955)
	check(all(1) == 19019, "helmet on: its look comes back")
	gear(1, nil)
	check(all(1) == nil and all(16) == 2955, "helmet off: bare again, weapons are left alone")
	gear(1, 2955)
	local worn = Mock.gear
	Mock.gear = {}
	check(M.ShownItem(5) == 18832, "just after login (no gear known yet) the look stays")
	Mock.gear = worn
	M.SetBareSlots(false)
	-- Quick hide and own gear per slot.
	M.HideSlot(1, true)
	check(all(1) == 0 and M.SlotLook(1) == 19019, "quick hide keeps the piece")
	M.HideSlot(1, true)
	check(all(1) == 19019, "quick hide again: the piece is back")
	M.OwnSlot(1, true)
	check(all(1) == nil and M.SlotLook(1) == 19019, "own gear in one slot keeps the piece")
	M.HideSlot(1, true)
	M.OwnSlot(1, true)
	M.OwnSlot(1, true)
	check(all(1) == 19019, "hidden, own gear, then the piece again")
	check(not M.HideSlot(16, true) and all(16) == 2955, "weapons can't be hidden")
	gear(3, 2955)
	M.HideSlot(3, true)
	check(all(3) == 0, "a slot without a look hides your own gear")
	M.HideSlot(3, true)
	check(all(3) == nil, "and shows it again")
	M.BirthdaySuit()
	check(all(1) == 0 and all(5) == 0, "hide all armour")
	M.SetOwnGear(false)
	check(all(1) == 19019 and all(5) == 18832 and next(M.GetState().aside) == nil, "Your DMorph look brings every piece back")
	M.HideSlot(1, true)
	M.SetItem(1, 2955)
	check(M.GetState().aside[1] == nil, "a new piece takes the old one's place")
	-- The window: shift, ctrl, the menu and the two squares.
	if not (DmorphOctoFrame and DmorphOctoFrame:IsVisible()) then
		DmorphOcto_ToggleUI()
		Mock.Tick(0.5)
	end
	IsShiftKeyDown = function() return 1 end
	press(DmorphOctoSlot1)
	check(all(1) == 0, "shift-click hides a slot")
	press(DmorphOctoSlot1)
	check(all(1) == 2955, "shift-click shows it again")
	IsShiftKeyDown = function() return nil end
	IsAltKeyDown = function() return 1 end
	press(DmorphOctoSlot1)
	check(M.IsLocked(1) and DmorphOctoSlot1.lock.shown and all(1) == 2955, "alt-click locks a slot and shows the padlock")
	press(DmorphOctoSlot1)
	check(not M.IsLocked(1) and not DmorphOctoSlot1.lock.shown, "alt-click again unlocks it")
	IsAltKeyDown = function() return nil end
	IsControlKeyDown = function() return 1 end
	press(DmorphOctoSlot1)
	check(all(1) == nil, "ctrl-click: your own gear")
	press(DmorphOctoSlot1)
	check(all(1) == 2955, "ctrl-click again: your piece")
	IsControlKeyDown = function() return nil end
	press(DmorphOctoSlot5, "RightButton")
	pickMenu("Hidden")
	Mock.Tick(0.6)
	check(all(5) == 0, "the slot menu hides")
	press(DmorphOctoGearToggle)
	check(M.GetOwnGear() and DmorphOctoGearToggle.glow.shown and all(1) == nil, "the square under the slots: own gear, lit")
	Mock.RunScript(DmorphOctoSlot1, "OnEnter")
	check(contains(table.concat(GameTooltip.lines, "\n"), "Put aside"), "the tooltip says the piece is put aside")
	press(DmorphOctoGearToggle)
	check(not M.GetOwnGear() and all(1) == 2955 and all(5) == 0, "and back, the hidden chest still hidden")
	press(DmorphOctoBareToggle)
	check(M.GetBareSlots(), "the other square: looks come off with the item")
	press(DmorphOctoBareToggle)
	DmorphOcto_ToggleGear()
	check(M.GetOwnGear(), "the key switches too")
	M.ResetAll()
	check(not M.GetOwnGear() and next(M.GetState().aside) == nil, "Reset everything clears it all")
	Mock.gear[1], Mock.gear[5], Mock.gear[3] = kept[1], kept[2], nil
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(0.6)
end)()

-- 3.2.0, weapons follow your gear (Khijazi: presets for two-hand / one-hand + shield /
-- two one-handers; user: "fishing rods keep the DMorph look... could items get their own
-- morph saved to item IDs so it remembers?").
;(function()
	Mock.serverItems[5001] = { "Big Axe", 3, "INVTYPE_2HWEAPON", "Weapon", "Two-Handed Axes" }
	Mock.serverItems[5002] = { "Sword", 3, "INVTYPE_WEAPON", "Weapon", "One-Handed Swords" }
	Mock.serverItems[5003] = { "Shield", 3, "INVTYPE_SHIELD", "Armor", "Shields" }
	Mock.serverItems[5004] = { "Dagger", 3, "INVTYPE_WEAPON", "Weapon", "Daggers" }
	Mock.serverItems[6256] = { "Fishing Pole", 1, "INVTYPE_2HWEAPON", "Weapon", "Fishing Pole" }
	local function wear(main, off)
		Mock.gear[16] = main and { main } or nil
		Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
		Mock.Tick(0.1)
		Mock.gear[17] = off and { off } or nil
		Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
		Mock.Tick(0.6)
	end
	DmorphOcto.SetItem(16, 0)
	DmorphOcto.SetItem(17, 0)
	DmorphOcto.SetWeaponFollow(true)
	check(DmorphOcto.GetWeaponFollow(), "weapons follow your gear")
	wear(5001, nil)
	DmorphOcto.SetItem(16, 19019) -- the axe looks like Thunderfury
	wear(5002, 5003)
	check(vh.items[16] == 19019, "a weapon never worn before keeps what's there")
	DmorphOcto.SetItem(16, 18832)
	DmorphOcto.SetItem(17, 18205)
	wear(5001, nil)
	check(vh.items[16] == 19019 and vh.items[17] == nil, "the axe gets its own look back, and nothing shows in the off hand")
	wear(6256, nil)
	check(vh.items[16] == nil, "a fishing pole shows itself")
	wear(5002, 5003)
	check(vh.items[16] == 18832 and vh.items[17] == 18205, "sword and shield (swapped in two steps) get their looks back")
	wear(5004, 5003)
	check(vh.items[16] == 18832 and vh.items[17] == 18205, "a new one-hander with the shield gets the one-hand + shield look")
	wear(5001, nil)
	DmorphOcto.SetItem(16, 0)
	wear(5002, 5003)
	wear(5001, nil)
	check(vh.items[16] == nil, "a weapon you set to your own look stays your own")
	DmorphOcto.SetItem(16, 17182)
	DmorphOcto.SetWeaponFollow(false)
	wear(5002, 5003)
	check(vh.items[16] == 17182, "off: the morph stays as it is when you swap")
	DmorphOcto.SetWeaponFollow(true)
	DmorphOcto.ForgetWeaponLooks()
	wear(5001, nil)
	check(vh.items[16] == 17182, "forgotten: nothing comes back")
	DmorphOcto.SetItem(16, 0)
	DmorphOcto.SetItem(17, 0)
	Mock.gear[16], Mock.gear[17] = nil, nil
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(0.6)
	for _, id in ipairs({ 5001, 5002, 5003, 5004, 6256 }) do
		Mock.serverItems[id] = nil
	end
end)()

-- 3.2.1 / DmorphHelper v25 (Keenhoof: a shield put on or taken off with a morph on it popped
-- the whole model): every item morph goes through the helper's quiet window, so VanillaHelpers'
-- full rebuild is held back and only that slot is redrawn.
;(function()
	local calls = {}
	local ownSet = SetUnitVisibleItemID
	SetUnitVisibleItemID = function(unit, slot, id)
		table.insert(calls, "set" .. slot)
		return ownSet(unit, slot, id)
	end
	function DmorphHelper_QuietItemBegin(slot)
		table.insert(calls, "begin" .. slot)
		return 1
	end
	function DmorphHelper_QuietItemEnd()
		table.insert(calls, "end")
		return 1
	end
	DmorphOcto.SetItem(17, 18205)
	check(table.concat(calls, ",") == "begin17,set17,end", "an item morph is set inside the quiet window, ended after")
	calls = {}
	local glowsQuiet
	function DmorphHelper_QuietGlows(on)
		glowsQuiet = on
		return 0
	end
	slash("dmorph quiet off")
	check(glowsQuiet == 0, "v29: /dmorph quiet off also puts glows back to the whole rebuild")
	DmorphOcto.SetItem(17, 0)
	check(table.concat(calls, ",") == "set17", "/dmorph quiet off: VanillaHelpers' own way")
	slash("dmorph quiet on")
	check(contains(lastChat(), "Quiet item morphs") and contains(lastChat(), ": on"), "/dmorph quiet reports it")
	check(glowsQuiet == 1, "and on: glows redraw only their weapon")
	DmorphHelper_QuietGlows = nil
	-- 3.2.4 / v27 (Khijazi: "Hook FAILED"): without the hook the slot is written first, so
	-- VanillaHelpers has nothing to rebuild; a new morph first "morphs" the slot into what it shows.
	local ownGet, ownStatus = DmorphHelper_GetItemEnchants, DmorphHelper_GetQuietItems
	local field = {}
	function DmorphHelper_QuietItemBegin(slot)
		table.insert(calls, "begin" .. slot)
		return 0
	end
	function DmorphHelper_GetItemEnchants(unit, slot)
		return 0, 0, field[slot] or 0
	end
	function DmorphHelper_WriteSlotItem(slot, id)
		table.insert(calls, "write" .. slot .. "=" .. id)
		field[slot] = id
	end
	function DmorphHelper_GetQuietItems()
		return -1, 0, 3, 5, "68 11 22 33 44 C3 90 90"
	end
	Mock.gear[17] = { 5003 }
	field[17] = 5003
	calls = {}
	DmorphOcto.SetItem(17, 18205)
	check(table.concat(calls, ",") == "begin17,set17,write17=18205,set17,end",
		"no hook: VanillaHelpers is told the shown item, the morph is written, then set (nothing for it to rebuild)")
	calls = {}
	DmorphOcto.SetItem(17, 0)
	check(table.concat(calls, ",") == "begin17,write17=5003,set17,end", "no hook: taking it off writes your real item back first")
	slash("dmorph quiet")
	check(contains(lastChat(), "Hook FAILED (MinHook 5, bytes 68 11 22 33 44 C3 90 90)"), "/dmorph quiet says why the hook failed")
	check(contains(DmorphOcto.GetPopReport(), "POP LOG NOT RUNNING"), "and the pop report says the log isn't running")
	Mock.gear[17] = nil
	DmorphHelper_GetItemEnchants, DmorphHelper_GetQuietItems, DmorphHelper_WriteSlotItem = ownGet, ownStatus, nil
	DmorphHelper_QuietItemBegin, DmorphHelper_QuietItemEnd = nil, nil
	SetUnitVisibleItemID = ownSet
end)()

-- 3.2.5 / v28 (Khijazi's pop report: look, glow on, glow off in the same second): one watcher
-- pass asks the helper for at most one rebuild; Follow gear waits until the game knows your weapons.
;(function()
	installHelper(REAL)
	loadWithHelper()
	Mock.Tick(1.1)
	local calls = {}
	function DmorphHelper_BatchBegin()
		table.insert(calls, "begin")
	end
	function DmorphHelper_BatchEnd()
		table.insert(calls, "end")
		return 0
	end
	Mock.Tick(1.1)
	check(calls[1] == "begin" and calls[2] == "end", "a watcher pass is one batch: its rebuilds become one")
	Mock.Fire("PLAYER_ENTERING_WORLD")
	calls = {}
	Mock.Tick(0.05)
	check(calls[1] == "begin", "after a loading screen the watcher runs on the first frame")
	DmorphHelper_BatchBegin, DmorphHelper_BatchEnd = nil, nil
	-- An unknown real weapon: Follow gear waits.
	DmorphOcto.SetWeaponFollow(true)
	local _, before = DmorphOcto.WeaponContext()
	Mock.gear[16] = { 5099 }
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(0.6)
	local _, now = DmorphOcto.WeaponContext()
	check(DmorphOctoDB.weaponMemory.last == before and now ~= before, "a weapon the game doesn't know yet: nothing is switched")
	Mock.serverItems[5099] = { "New Axe", 3, "INVTYPE_2HWEAPON", "Weapon", "Two-Handed Axes" }
	Mock.Tick(1.1)
	local _, known = DmorphOcto.WeaponContext()
	check(DmorphOctoDB.weaponMemory.last == known, "once it's known, Follow gear goes on")
	Mock.gear[16], Mock.serverItems[5099] = nil, nil
	Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
	Mock.Tick(1.1)
	removeHelper()
end)()

-- Ported races (14 Dec 2026): the race pack's Data\PortedRaces.lua adds Draenei as race 11; DMorph offers
-- it only with DmorphHelper v33, and writes race, gender and the native display itself (VanillaHelpers can't).
;(function()
	newClient(49)
	installMorphAPI()
	Mock.ResetUI()
	Mock.portedRaces = { { race = 11, name = "Draenei", male = 68158, female = 68159, faction = "Alliance", art = "Draenei" } }
	removeHelper()
	DmorphOctoDB, DmorphOctoAccount = nil, nil
	loadWithHelper()
	check(DmorphOcto.RACES[11] == nil, "without DmorphHelper v33 a ported race isn't offered")
	installHelper(REAL)
	DmorphOctoDB, DmorphOctoAccount = nil, nil
	Mock.ResetUI()
	loadWithHelper()
	Mock.Tick(1.1)
	DmorphOcto.ToggleUI()
	Mock.Click(DmorphOctoTabRaces)
	check(DmorphOcto.RACES[11] and DmorphOcto.RACES[11].name == "Draenei" and DmorphOctoRace11Female ~= nil,
		"with the race pack and helper v33 Draenei is race 11, with its buttons")
	game.rebuilds = 0
	press(DmorphOctoRacesGender1)
	check(DmorphOctoRace11Female:IsShown() and DmorphOctoRace1Female:IsShown(), "Female shows both rows")
	local p1, p11 = DmorphOctoRace1Female.points.TOPLEFT, DmorphOctoRace11Female.points.TOPLEFT
	check(p1[3] == p11[3] and p11[4] < p1[4], "ported races start their own row under the game's races")
	press(DmorphOctoRace11Female)
	Mock.Tick(0.2)
	check(vh.display == 68159 and game.race == 11 and game.gender == 1 and game.rebuilds > 0,
		"a Draenei female: her display, race 11 and the female byte, then a rebuild")
	check(vh.native == 68159, "and she is the native display, so the game dresses her")
	game.race = 1 -- something put the native race back
	Mock.Tick(1.1)
	check(game.race == 11, "the race byte is repaired to the ported race")
	press(DmorphOctoRacesGender0)
	press(DmorphOctoRace1Male)
	Mock.Tick(0.2)
	check(vh.display == 49 and vh.native == 49, "back to one of the ten races: its display is the native one, so the game dresses it")
	press(DmorphOctoRacesGender1)
	press(DmorphOctoRace11Female)
	Mock.Tick(0.2)
	DmorphOcto.SetRace(9, 0)
	Mock.Tick(0.2)
	check(vh.display == 6894 and vh.native == 6894 and game.race == 9 and game.gender == 0,
		"Draenei to Goblin (user, 25 Dec 2026: no gear showed): the Goblin is the native display")
	vh.native = 1478 -- left behind by an older version
	Mock.Tick(1.1)
	check(vh.native == 6894, "a race left without gear is mended within a second")
	DmorphOcto.SetRace(1, 0)
	Mock.Tick(1.1)
	check(game.race == 1 and game.gender == 0, "and the ported race's bytes go: Human male bytes for a Human")
	-- 15 Dec 2026 (user): own face blocky + hair striped after the ported races, /reload didn't help.
	press(DmorphOctoRacesGender1)
	press(DmorphOctoRace11Female)
	Mock.Tick(0.2)
	DmorphOcto.ResetModel()
	Mock.Tick(0.2)
	local ownRace, ownGender = DmorphOcto.GetBodyRace()
	check(game.race == ownRace and game.gender == ownGender and vh.native == vh.serverNative,
		"back to your own model: your own race, gender and native display")
	-- A /reload while the ported bytes were left behind mends them too.
	game.race, game.gender, vh.native = 11, 1, 68159
	Mock.ResetUI()
	loadWithHelper()
	Mock.Tick(1.1)
	check(game.race == ownRace and vh.native == DmorphOcto.RACES[ownRace][ownGender == 1 and "female" or "male"],
		"a /reload puts your own race and native display back")
	check(DmorphOcto.GetBodyRace() == ownRace, "and a ported native display is never taken for your own race")
	local realSex = UnitSex
	UnitSex = function() return game.gender == 1 and 3 or 2 end -- the game reads the gender byte
	game.gender = 1 -- a ported female's gender byte left on a male character, race byte already right
	Mock.Tick(1.1)
	check(game.gender == ownGender, "a gender byte left behind is repaired too")
	-- 3.3.1 (a friend's video: popping out and in once a second): VanillaHelpers dresses an NPC look with
	-- the look's own gender; repairing that to yours rebuilt the model every second.
	DmorphOcto.SetDisplay(856)
	Mock.Tick(0.3)
	local other = ownGender == 1 and 0 or 1
	game.gender = other
	local before = game.rebuilds
	for _ = 1, 4 do Mock.Tick(1.1) end
	check(game.gender == other and game.rebuilds == before, "an NPC look's gender is left alone: no rebuild every second")
	DmorphOcto.ResetModel()
	Mock.Tick(0.3)
	-- Something writing the byte back every time: the repair gives up after four tries.
	UnitSex = function() return other == 1 and 3 or 2 end
	before = game.rebuilds
	for _ = 1, 12 do Mock.Tick(1.1) end
	check(game.rebuilds - before <= 4, "a repair that keeps being undone stops (no rebuild loop): " .. (game.rebuilds - before))
	UnitSex = realSex
	DmorphOcto.ToggleUI() -- the checks after this one start with the window built
	Mock.portedRaces = nil
	removeHelper()
end)()


-- 14 Dec 2026: a ported race's look options (the race pack's CharOptions lines in PortedRaces.lua) fit your own
-- look to it: an Undead's hair style 15 / colour 10 drew the robe's pictures on a Draenei's hair and horns.
;(function()
	DmorphOcto_CharOptions["11:0"] = { skin = { 0, 1, 2 }, face = { [2] = { 0, 6 } }, hairStyle = { 0, 13 },
		hairColour = { [13] = { 0, 10 } }, facialHair = { 0, 7 } }
	DmorphOcto_CharOptions["11:1"] = { skin = { 0, 1, 2 }, face = { [2] = { 0, 6 } }, hairStyle = { 0, 15 },
		hairColour = { [15] = { 0, 9 } }, facialHair = { 0, 7 } }
	local undead = { 2, 6, 15, 10, 0 }
	local m = DmorphOcto.FittedLook(DmorphOcto.GetLookOptions(11, 0), undead)
	local f = DmorphOcto.FittedLook(DmorphOcto.GetLookOptions(11, 1), undead)
	check(m[3] == 13 and m[4] == 10, "Draenei male: hair style 15 (he has 0-13) becomes 13, colour 10 stays")
	check(f[3] == 15 and f[4] == 9, "Draenei female: hair colour 10 (she has 0-9) becomes 9")
	DmorphOcto_CharOptions["11:0"], DmorphOcto_CharOptions["11:1"] = nil, nil
end)()

-- 14 Dec 2026, PvP morphs (PvP.lua, helper v34): emp's preset, a paladin whose bubble is on cooldown wears priest
-- T1 and Benediction on your screen; enemies too. Changes happen in OnUpdate, never in the event.
;(function()
	installHelper({ 1, 2, 3, 4, 0 })
	Mock.superWoW = true
	function SpellInfo(id)
		local names = { [642] = "Divine Shield", [1020] = "Divine Shield", [20007] = "Holy Strength", [133] = "Fireball" }
		return names[id]
	end
	Mock.units.pally = { name = "Bubbles", guid = "0x0000000000000BB1", enemy = true, class = "PALADIN" }
	Mock.units.mage = { name = "Frosty", guid = "0x0000000000000CC2", enemy = true, class = "MAGE" }
	local PV = DmorphOcto.PvP
	local rules = PV.GetRules()
	check(rules[1] and rules[1].preset == "bubble" and rules[1].name == "Enemy Paladin = Priest T1 + Benediction when Divine Shield on cooldown", "the bubble preset is there from the start, named as a sentence")
	Mock.Fire("UNIT_CASTEVENT", "0x0000000000000BB1", "", "CAST", 1020, 0)
	check(not game.unitItems["0x0000000000000BB1"], "nothing is redrawn inside the event")
	Mock.Tick(0.25)
	local worn = game.unitItems["0x0000000000000BB1"] or {}
	check(worn[16] == 18608 and worn[5] == 16815 and worn[1] == 16813, "next frame: the enemy paladin wears priest T1 + Benediction")
	Mock.Fire("UNIT_CASTEVENT", "0x0000000000000CC2", "", "CAST", 642, 0)
	Mock.Tick(0.25)
	check(not game.unitItems["0x0000000000000CC2"], "a mage casting the same spell ID is not a paladin: no look")
	Mock.Fire("UNIT_CASTEVENT", "0x0000000000000BB1", "", "CAST", 133, 0)
	Mock.Tick(0.25)
	check(game.unitItems["0x0000000000000BB1"] ~= nil, "another spell changes nothing")
	Mock.Tick(301)
	Mock.Tick(0.25)
	check(next(game.unitItems["0x0000000000000BB1"] or {}) == nil, "the cooldown is over: the real gear is back")

	-- 10 paladins bubble at once: at most 3 are redrawn per frame, all 10 within a few frames.
	for k = 1, 10 do
		Mock.units["pal" .. k] = { name = "Pal" .. k, guid = "0x00000000000010" .. (k < 10 and "0" .. k or k), enemy = true, class = "PALADIN" }
	end
	for k = 1, 10 do
		Mock.Fire("UNIT_CASTEVENT", Mock.units["pal" .. k].guid, "", "CAST", 642, 0)
	end
	local function dressed()
		local n = 0
		for k = 1, 10 do
			if (game.unitItems[Mock.units["pal" .. k].guid] or {})[16] == 18608 then
				n = n + 1
			end
		end
		return n
	end
	Mock.Tick(0.25)
	check(dressed() == 3, "first frame: 3 of the 10 paladins change (no hitch)")
	Mock.Tick(0.02)
	Mock.Tick(0.02)
	Mock.Tick(0.02)
	check(dressed() == 10, "a few frames later all 10 wear the priest look")
	Mock.Tick(301)
	for k = 1, 6 do
		Mock.Tick(0.02)
	end
	check(dressed() == 0, "and all 10 change back when their bubbles are ready")
	for k = 1, 10 do
		Mock.units["pal" .. k] = nil
	end

	-- A bubble only OctoBG knows about (a teammate's OctoBG reported it): that paladin changes too.
	OctoBG = { CD = { cache = { ["0x0000000000000BB1"] = { ["Divine Shield"] = { endTime = GetTime() + 120, spellID = 642 } } } } }
	Mock.Tick(1.1)
	Mock.Tick(0.25)
	check((game.unitItems["0x0000000000000BB1"] or {})[16] == 18608, "a bubble OctoBG reports changes that paladin")
	OctoBG = nil
	Mock.Tick(121)
	Mock.Tick(0.25)

	-- An aura rule: Holy Strength on anyone (friends too) shows a weapon while it lasts.
	local index = PV.NewRule()
	local rule = rules[index]
	rule.on, rule.when, rule.spell, rule.who, rule.items = true, "aura", "Holy Strength", "any", { [16] = 19019 }
	Mock.units.tank = { name = "Tanky", guid = "0x0000000000000DD3", friendly = true, class = "WARRIOR",
		buffs = { { texture = "Interface\\Icons\\Spell_Holy_BlessingOfStrength", id = 20007 } } }
	Mock.Fire("UNIT_CASTEVENT", "0x0000000000000DD3", "", "CAST", 133, 0) -- seen
	Mock.Tick(0.6)
	check((game.unitItems["0x0000000000000DD3"] or {})[16] == 19019, "the aura is on him: he wears the weapon")
	Mock.units.tank.buffs = {}
	Mock.Tick(0.6)
	Mock.Tick(0.6)
	Mock.Tick(0.6)
	check(next(game.unitItems["0x0000000000000DD3"] or {}) == nil, "the aura is gone: his own weapon is back")

	-- Switched off: every PvP look comes off at once.
	PV.TestOnTarget(1)
	Mock.units.target = Mock.units.pally
	check(PV.TestOnTarget(1), "Test on target works on an enemy")
	Mock.Tick(0.25)
	check(game.unitItems["0x0000000000000BB1"] ~= nil, "the test look is on")
	PV.SetOn(false)
	check(next(game.unitItems) == nil, "switched off: all looks off")
	PV.SetOn(true)
	Mock.units.target = nil

	-- The PvP pack: a Tier 2 set fills its slots; a small model turns them into it; big models are refused.
	check(PV.UsePack(1, 2, 1) and rules[1].items[5] ~= nil and rules[1].display == nil, "Priest T2 from the pack fills the rule's slots")
	check(PV.UsePack(1, 4, 1) and rules[1].display == 304, "Chicken from the pack: the rule shows that model")
	check(PV.PACK[5].group == "Dildo" and PV.UsePack(1, 5, 1) and rules[1].display == 990117, "Dildo: Hot Pink, Human size")
	check(rules[1].lookName == "Hot Pink dildo, Human size", "named from its parts: " .. tostring(rules[1].lookName))
	check(PV.SetNovelty(1, nil, 3, 14) and rules[1].display == 990146 and PV.ModelFits(990146), "colour Black, Tauren size: allowed")
	check(PV.NoveltyParts(990148) == 1 and not PV.NoveltyParts(990149) and not PV.NoveltyParts(990100), "the ID range is exactly 1 x 3 x 16")
	check(not PV.SetRuleModel(1, 11121), "Ragnaros is refused: too big for a PvP look")
	check(PV.SetRuleModel(1, 856) and rules[1].display == 856, "a typed small model (Sheep) is taken")
	Mock.units.target = Mock.units.pally
	PV.TestOnTarget(1)
	Mock.Tick(0.25)
	check(game.unitDisplay["0x0000000000000BB1"] == 856, "the test shows the paladin as a sheep")
	Mock.Tick(10.5)
	Mock.Tick(0.25)
	check(game.unitDisplay["0x0000000000000BB1"] == nil, "and the real model comes back")
	Mock.units.target = nil

	-- The tab.
	if not DmorphOctoFrame:IsVisible() then
		DmorphOcto.ToggleUI()
	end
	press(DmorphOctoTabPvP)
	check(DmorphOctoPagePvP:IsVisible(), "the PvP tab opens its page")
	press(DmorphOctoPvPCard1)
	check(DmorphOctoPvPSpell:GetText() == rules[1].spell, "picking a rule fills the editor")
	check(DmorphOctoPvPSummary:GetText() == rules[1].name, "the rule as a sentence on top: " .. DmorphOctoPvPSummary:GetText())
	press(DmorphOctoPvPClass)
	pickMenu("Mage")
	check(rules[1].class == "MAGE" and DmorphOctoPvPClass:GetText() == "Mage", "the class drop-down picks the class")
	check(rules[1].spell == nil, "another class drops the old class's spell")
	do
		local longest = 0
		for _, spells in pairs(DmorphOcto.PvP.CLASS_SPELLS) do
			longest = math.max(longest, table.getn(spells))
		end
		check(longest <= 18, "every class's spells fit in the drop-down (18 + header + typed = 20 rows)")
	end
	press(DmorphOctoPvPSpell)
	check(DmorphOctoMenuRow1.option.text == "Mage spells" and DmorphOctoMenuRow2.option.text == "Fire Blast  (8 s)", "the spell drop-down lists the class's spells with cooldowns")
	pickMenu("Ice Block", true)
	check(rules[1].spell == "Ice Block" and rules[1].seconds == 300 and rules[1].on, "a spell sets the spell, its cooldown and turns the rule on")
	press(DmorphOctoPvPSpell)
	pickMenu("Type another spell ...")
	check(DmorphOctoPvPSpellBox:IsVisible(), "Type another spell opens the box")
	DmorphOctoPvPSpellBox:SetText("Blink")
	this = DmorphOctoPvPSpellBox; this:GetScript("OnEnterPressed")()
	check(rules[1].spell == "Blink" and not DmorphOctoPvPSpellBox:IsVisible(), "a typed spell is taken")
	press(DmorphOctoPvPWhenalways)
	check(rules[1].when == "always" and strfind(rules[1].name, " always$"), "Always: " .. rules[1].name)
	press(DmorphOctoPvPWhencd)
	DmorphOctoPvPNameBox:SetText("goober")
	press(DmorphOctoPvPAddName)
	check(rules[1].players and rules[1].players[1] == "Goober" and DmorphOctoPvPChip1:IsVisible(), "a typed name is added (and kept in the rule)")
	press(DmorphOctoPvPClass)
	pickMenu("Paladin")
	press(DmorphOctoPvPSpell)
	pickMenu("Divine Shield", true)
	press(DmorphOctoPvPQuick1)
	check(rules[1].name == "Goober Paladin = Hot Pink dildo when Divine Shield on cooldown", "named like the user asked: " .. rules[1].name)
	check(DmorphOctoPvPSwatch1:IsVisible() and DmorphOctoPvPSize3:IsVisible(), "the dildo shows the colours and sizes")
	press(DmorphOctoPvPSwatch10)
	press(DmorphOctoPvPSize3)
	check(rules[1].display == 990142 and rules[1].name == "Goober Paladin = Blue dildo when Divine Shield on cooldown", "colour and size: " .. rules[1].name)
	check(DmorphOctoPvPCard1.who:GetText() == "Goober Paladin" and DmorphOctoPvPCard1.when:GetText() == "Divine Shield, on cooldown"
		and DmorphOctoPvPCard1Look:GetText() == "Blue dildo", "the card: name, spell + when, look (" .. DmorphOctoPvPCard1.who:GetText() .. " / " .. DmorphOctoPvPCard1.when:GetText() .. " / " .. DmorphOctoPvPCard1Look:GetText() .. ")")
	press(DmorphOctoPvPCard1Look)
	check(DmorphOctoMenu:IsVisible() and DmorphOctoMenuRow1.option.text == "Their own gear", "the card's look button opens the look menu")
	pickMenu("Dildo ...")
	pickMenu("Dildo")
	check(rules[1].display == 990142, "picking Dildo again keeps the colour and size")
	press(DmorphOctoPvPQuick2)
	check(rules[1].display == 304 and not DmorphOctoPvPSwatch1:IsVisible(), "one click: Chicken (no colours)")
	press(DmorphOctoPvPChip1)
	check(rules[1].players == nil and strfind(rules[1].name, "^Enemy Paladin = Chicken"), "clicking the name takes it off: " .. rules[1].name)
	press(DmorphOctoPvPWho)
	pickMenu("Enemies")
	check(strfind(rules[1].name, "^Enemy Paladin = "), "who in the name: " .. rules[1].name)
	press(DmorphOctoPvPLook)
	check(DmorphOctoMenu:IsVisible() and DmorphOctoMenuRow1.option.text == "Their own gear", "All looks opens the menu of groups")
	press(DmorphOctoPvPLook)
	press(DmorphOctoPvPLook)
	local tierRow
	for r = 1, 20 do
		local row = getglobal("DmorphOctoMenuRow" .. r)
		if row:IsVisible() and row.option.text == "Tier 1 ..." then
			tierRow = row
		end
	end
	press(tierRow)
	check(DmorphOctoMenuRow1.option.text == "Priest T1 (Prophecy)", "a group opens its looks")
	press(DmorphOctoMenuRow1)
	check(rules[1].items[16] == 18608 and rules[1].items[1] == 16813, "picking Priest T1 puts the set + Benediction on the rule")
	press(DmorphOctoPvPNew)
	check(table.getn(rules) == 3, "New rule adds one")
	press(DmorphOctoPvPDelete)
	check(table.getn(rules) == 2, "Delete takes it away")
	-- The Fun page: your whole group into a dildo, their mounts, you, its own switch.
	press(DmorphOctoTabFun)
	check(DmorphOctoFunSummary:GetText() == "Press New: then pick who, and what they turn into.", "Fun opens empty: " .. DmorphOctoFunSummary:GetText())
	press(DmorphOctoFunNew)
	local funIndex = table.getn(rules)
	local fun = rules[funIndex]
	check(fun.fun and fun.who == "group" and fun.on and fun.name == "My group = their own look", "New: your whole group, on (" .. fun.name .. ")")
	check(table.getn(PV.RuleIndexes(false)) == funIndex - 1 and PV.RuleIndexes(true)[1] == funIndex, "Fun rules stay off the PvP list")
	press(DmorphOctoFunQuick2)
	press(DmorphOctoFunSwatch14)
	check(fun.display == 990130 and fun.name == "My group = Black dildo", "Dildo, then Black: " .. fun.name)
	Mock.units.party1 = Mock.units.tank
	Mock.Tick(0.6)
	Mock.Tick(0.6)
	check(game.unitDisplay["0x0000000000000DD3"] == 990130, "your group member turns into it")
	check(game.unitDisplay["0x0000000000000BB1"] == nil, "a player outside your group doesn't")
	local mounts, field = {}, 14376
	local oldInfo, oldMount = UnitDisplayInfo, SetUnitMountDisplayID
	UnitDisplayInfo = function() return 1, 2, field end
	SetUnitMountDisplayID = function(unit, id) mounts[unit] = id end
	Mock.units.tank.buffs = { { texture = "Interface\\Icons\\Ability_Mount_Kodo_01", id = 18990 } }
	PV.SetMount(funIndex, 2410)
	check(strfind(fun.name, ", riding "), "the mount is in the name: " .. fun.name)
	Mock.Tick(0.6)
	check(mounts["0x0000000000000DD3"] == 2410, "riding: their mount gets the skin")
	field = 0
	Mock.units.tank.buffs = {}
	Mock.Tick(0.6)
	check(mounts["0x0000000000000DD3"] == nil, "dismounted: the skin comes off (no mount on foot)")
	Mock.Tick(0.6)
	check(mounts["0x0000000000000DD3"] == nil, "and stays off while on foot")
	UnitDisplayInfo, SetUnitMountDisplayID = oldInfo, oldMount
	PV.SetMount(funIndex, nil)
	press(DmorphOctoFunWhoany)
	Mock.Tick(0.6)
	Mock.Tick(0.6)
	check(game.unitDisplay["0x0000000000000BB1"] == 990130, "Everyone: the enemy paladin too")
	DmorphOctoFunNameBox:SetText("frosty")
	press(DmorphOctoFunAddName)
	check(fun.players[1] == "Frosty" and fun.name == "Frosty = Black dildo", "a name: only they change (" .. fun.name .. ")")
	PV.SetFunOn(false)
	Mock.Tick(0.6)
	check(game.unitDisplay["0x0000000000000DD3"] == nil, "Fun off: everyone looks normal")
	PV.SetFunOn(true)
	check(PV.IsOn(), "the PvP switch is untouched")
	press(DmorphOctoFunDelete)
	check(not rules[funIndex] and DmorphOctoFunSummary:GetText() == "Press New: then pick who, and what they turn into.", "Delete takes it away")
	-- Me (user, 15 Dec 2026: "THEY SHOULD BE IDENTICAL ARMOUR AND LOOKS"): every slot as on you, empty
	-- ones empty, and on friends your race, gender, skin, face and hair; live, and put back after.
	Mock.gear[1], Mock.gear[16] = { 16813, 1 }, { 18608, 1 }
	local body, saved = {}, { DmorphHelper_GetRace, DmorphHelper_SetRace, DmorphHelper_GetLook, DmorphHelper_SetLook, DmorphHelper_SetGender, DmorphHelper_Rebuild }
	DmorphHelper_GetRace = function(u) if u == "player" then return 9 end return (body[u] or {}).race or 5 end
	DmorphHelper_SetRace = function(u, r) body[u] = body[u] or {}; body[u].race = r end
	DmorphHelper_GetLook = function(u) if u == "player" then return 7, 3, 2, 1, 0 end return (body[u] or {}).skin or 1, 1, 1, 1, 1 end
	DmorphHelper_SetLook = function(u, s) body[u] = body[u] or {}; body[u].skin = s end
	DmorphHelper_SetGender = function(u, g) body[u] = body[u] or {}; body[u].gender = g end
	local savedNative = { DmorphHelper_GetNativeDisplay, DmorphHelper_SetNativeDisplay }
	DmorphHelper_GetNativeDisplay = function(u) return (body[u] or {}).native or 1478 end
	DmorphHelper_SetNativeDisplay = function(u, d) body[u] = body[u] or {}; body[u].native = d end
	DmorphHelper_Rebuild = function() end
	press(DmorphOctoFunNew)
	local meRule = rules[table.getn(rules)]
	press(DmorphOctoFunQuick1)
	check(meRule.lookName == "me" and meRule.items[1] == 16813 and meRule.items[16] == 18608 and meRule.items[5] == PV.EMPTY_ITEM,
		"Me: every slot as it shows on you, empty ones shown empty")
	Mock.Tick(0.6)
	Mock.Tick(0.6)
	local tankWorn = game.unitItems["0x0000000000000DD3"] or {}
	check(tankWorn[1] == 16813 and tankWorn[16] == 18608 and tankWorn[5] == PV.EMPTY_ITEM and tankWorn[7] == PV.EMPTY_ITEM,
		"your group member wears exactly your gear, empty slots too")
	check(body.party1 and body.party1.race == 9 and body.party1.skin == 7 and body.party1.gender == 0, "and your race, skin and the rest")
	check(not meRule.display or body.party1.native == meRule.display, "their native model is yours too, so the game draws the armour")
	Mock.gear[1] = { 16814, 1 }
	Mock.Tick(1.1)
	Mock.Tick(0.6)
	check((game.unitItems["0x0000000000000DD3"] or {})[1] == 16814, "live: you change your helmet, they change theirs")
	press(DmorphOctoFunDelete)
	Mock.Tick(0.6)
	check(body.party1.race == 5 and body.party1.skin == 1, "deleted: their own race and looks come back")
	check(body.party1.native == 1478, "and their own native model")
	DmorphHelper_GetNativeDisplay, DmorphHelper_SetNativeDisplay = savedNative[1], savedNative[2]
	DmorphHelper_GetRace, DmorphHelper_SetRace, DmorphHelper_GetLook, DmorphHelper_SetLook, DmorphHelper_SetGender, DmorphHelper_Rebuild = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
	Mock.gear[1], Mock.gear[16] = nil, nil
	Mock.units.party1 = nil
	DmorphOcto.ToggleUI()
	Mock.units.pally, Mock.units.mage, Mock.units.tank = nil, nil, nil
	SpellInfo = nil
	Mock.superWoW = nil
	removeHelper()
end)()
-- Outfits on action bars: a drag picks up a "/dmorph outfit <name>" macro.
;(function()
	local macros, cursor = {}, nil
	local icons = { "Interface\\Icons\\INV_Misc_QuestionMark", "Interface\\Icons\\Ability_Kick", "Interface\\Icons\\INV_Chest_Cloth_17" }
	GetNumMacroIcons = function() return table.getn(icons) end
	GetMacroIconInfo = function(i) return icons[i] end
	GetNumMacros = function()
		local a, c = 0, 0
		for i = 1, 18 do if macros[i] then a = a + 1 end end
		for i = 19, 36 do if macros[i] then c = c + 1 end end
		return a, c
	end
	GetMacroInfo = function(i)
		local m = macros[i]
		-- OctoWoW: the icon is a file name; a number becomes a file that isn't there (blank button)
		if m then return m.name, "Interface\\Icons\\" .. tostring(m.icon), m.body, 1 end
	end
	CreateMacro = function(name, icon, body, _, perChar)
		local first = perChar and 19 or 1
		for i = first, first + 17 do
			if not macros[i] then
				macros[i] = { name = name, icon = icon, body = body }
				return i
			end
		end
	end
	EditMacro = function(i, name, icon, body)
		local m = macros[i]
		m.name, m.icon, m.body = name or m.name, icon or m.icon, body or m.body
	end
	DeleteMacro = function(i) macros[i] = nil end
	PickupMacro = function(i) cursor = i end
	DmorphOcto.SaveOutfit("A very long outfit name")
	local ok = DmorphOcto.PickupOutfit("A very long outfit name")
	check(ok and cursor == 1 and macros[1].body == "/dmorph outfit A very long outfit name", "dragging an outfit picks up its macro")
	check(strlen(macros[1].name) <= 16 and macros[1].icon == "INV_Chest_Cloth_17", "macro name fits 16 letters, default icon (by name: OctoWoW)")
	DmorphOcto.PickupOutfit("A very long outfit name")
	check(GetNumMacros() == 1, "a second drag reuses the same macro")
	DmorphOcto.SetOutfitIcon("A very long outfit name", icons[2])
	check(macros[1].icon == "Ability_Kick", "a new icon changes the macro already on bars")
	macros[1].icon = 2 -- made by 4.3.1 or older: a number = blank
	DmorphOcto.PickupOutfit("A very long outfit name")
	check(macros[1].icon == "Ability_Kick", "a blank macro from before gets its icon on the next drag")
	check(DmorphOcto.PickupCommandMacro("Trick stop", "/dmorph trick stop", "Interface\\Icons\\Spell_Frost_Stun") and macros[cursor].icon == "Spell_Frost_Stun", "party trick buttons get their icon too")
	DeleteMacro(cursor)
	DmorphOcto.SaveOutfit("A very long outfit name")
	check(DmorphOcto.GetOutfitIcon("A very long outfit name") == icons[2], "saving again keeps the icon")
	check(not DmorphOcto.PickupOutfit("nope"), "an unknown outfit is refused")
	for i = 2, 18 do macros[i] = { name = "x", icon = 1, body = "/x" } end
	DmorphOcto.SaveOutfit("Second")
	DmorphOcto.PickupOutfit("Second")
	check(cursor == 19, "account macros full: a character macro")
	DmorphOcto.DeleteOutfit("A very long outfit name")
	check(not macros[1], "deleting the outfit deletes its macro")
	DmorphOcto.DeleteOutfit("Second")
	GetNumMacroIcons, GetMacroIconInfo, GetNumMacros, GetMacroInfo, CreateMacro, EditMacro, DeleteMacro, PickupMacro = nil
end)()

-- Party tricks: a spin lands, Undo puts back what you wore.
;(function()
	local T = DmorphOcto.Tricks
	DmorphOcto.ResetAll()
	check(DmorphOcto.SnapshotLook().display == nil, "tricks start unmorphed")
	local ok = T.Start("model")
	check(ok and T.IsRunning(), "morph roulette spins")
	Mock.Tick(0.13)
	local stepNow = T.GetState().step
	check(T.Start("model") and T.GetState().step == stepNow, "pressing it again while it spins doesn't restart it")
	local changes = 0
	local last
	for i = 1, 200 do
		Mock.Tick(0.1)
		local now = DmorphOcto.SnapshotLook().display
		if now ~= last then
			changes, last = changes + 1, now
		end
	end
	check(not T.IsRunning() and T.GetState().done and T.GetState().current, "and lands on one")
	check(changes > 5 and last ~= nil, "going through several models on the way")
	check(T.Keep(), "the landing can be saved as a loadout")
	T.Undo()
	check(DmorphOcto.SnapshotLook().display == nil, "Undo puts back what you wore")
	check(not T.Start("face"), "helper tricks say they need DmorphHelper")
	check(not T.Start("nope"), "an unknown trick is refused")
	SlashCmdList["DMORPHOCTO"]("trick race")
	check(T.IsRunning() and T.GetState().trick.key == "race", "/dmorph trick race starts it (macros)")
	SlashCmdList["DMORPHOCTO"]("trick stop")
	check(not T.IsRunning(), "/dmorph trick stop")
	SlashCmdList["DMORPHOCTO"]("trick undo")
	-- Every tile starts or says why not, without errors.
	for i = 1, table.getn(T.LIST) do
		T.Start(T.LIST[i].key)
		Mock.Tick(0.5)
		T.Stop()
	end
	T.Undo()
	local names = DmorphOcto.GetOutfitNames()
	for i = 1, table.getn(names) do
		DmorphOcto.DeleteOutfit(names[i])
	end
end)()

-- Group spins: one Fun rule per party member, re-rolled every beat; Undo takes them away.
;(function()
	local T, PV = DmorphOcto.Tricks, DmorphOcto.PvP
	local savedCanRun, savedParty = PV.CanRun, Mock.party
	PV.CanRun = function() return true end
	Mock.party = 2
	Mock.units.party1 = { name = "Ann", guid = "0x0000000000000E01", friendly = true, display = 51 }
	Mock.units.party2 = { name = "Bob", guid = "0x0000000000000E02", friendly = true, display = 51 }
	local rulesBefore = table.getn(PV.GetRules())
	T.SetWho("group")
	check(not T.Start("race"), "a me-only trick says so when the group is picked")
	check(T.Start("model"), "a group spin starts")
	check(table.getn(PV.GetRules()) == rulesBefore + 2, "one Fun rule per party member")
	local rule = PV.GetRules()[rulesBefore + 1]
	local seen, last = 0, nil
	for i = 1, 200 do
		Mock.Tick(0.1)
		if rule.display ~= last then
			seen, last = seen + 1, rule.display
		end
	end
	check(not T.IsRunning() and seen > 5 and rule.display and rule.players[1] == "Ann", "their model spins and lands")
	check(DmorphOcto.SnapshotLook().display == nil, "and you stay as you are")
	check(not T.Keep(), "a group landing isn't saved as your loadout")
	T.SetWho("both")
	T.Start("mount")
	Mock.Tick(0.1)
	check(table.getn(PV.GetRules()) == rulesBefore + 2, "a new group spin replaces the old rules")
	T.Stop()
	check(PV.GetRules()[rulesBefore + 1].mount ~= nil, "mount roulette gives them mounts")
	T.Undo()
	check(table.getn(PV.GetRules()) == rulesBefore, "Undo takes the group's rules away")
	-- 25 Dec: an old roulette rule was saved and shared, and a guild mate stayed a wraith for everyone.
	T.Start("model")
	T.Stop()
	Mock.Tick(T.GROUP_KEEP - 5)
	check(table.getn(PV.GetRules()) == rulesBefore + 2, "a landed group spin stays a while")
	Mock.party = 0
	check(not (T.Start("model") and T.GetState().rules), "a group spin with nobody left doesn't start")
	T.Stop()
	Mock.Tick(10)
	check(table.getn(PV.GetRules()) == rulesBefore, "then everyone gets their own look back by themselves")
	Mock.party = 2
	T.Start("model")
	T.Stop()
	T.oldSpinsGone = nil -- as after a login: the saved rules are there, the timer isn't
	Mock.Fire("PLAYER_ENTERING_WORLD")
	check(table.getn(PV.GetRules()) == rulesBefore, "a saved roulette is gone after a login")
	T.Undo()
	Mock.party = 0
	check(T.Start("model") and T.GetState().rules == nil and T.GetState().me, "Me + group, not in a group: still spins you")
	T.Stop()
	T.Undo()
	T.SetWho("group")
	check(not T.Start("model"), "My group, not in a group: says so")
	T.SetWho("both")
	T.SetWho("me")
	PV.CanRun, Mock.party = savedCanRun, savedParty
	Mock.units.party1, Mock.units.party2 = nil, nil
end)()

-- 4.3.0 Everyone (no group needed) and a spin length with a random speed.
;(function()
	local T, PV = DmorphOcto.Tricks, DmorphOcto.PvP
	local savedCanRun = PV.CanRun
	PV.CanRun = function() return true end
	local savedSuper = Mock.superWoW
	Mock.superWoW = true
	Mock.units.stranger1 = { name = "Cara", guid = "0x0000000000000F01", friendly = true, display = 51 }
	Mock.units.stranger2 = { name = "Dax", guid = "0x0000000000000F02", friendly = false, display = 51 }
	local rulesBefore = table.getn(PV.GetRules())
	T.SetWho("everyone")
	DmorphHelper_GetPlayers = nil
	local ok, message = T.Start("model")
	check(ok and T.GetState().me and not T.GetState().rules and strfind(message, "v38", 1, true),
		"Everyone without the helper's player list: spins you and says what's missing")
	T.Stop()
	T.Undo()
	DmorphHelper_GetPlayers = function() return "0x0000000000000F01 0x0000000000000F02" end
	T.SetLength(5)
	check(T.GetLength() == 5, "the spin length can be picked")
	ok = T.Start("model")
	local s = T.GetState()
	check(ok and s.me and s.rules and table.getn(s.rules) == 2, "Everyone: you plus every player in view, no group")
	check(s.rules[1].players[1] == "Cara" and s.rules[1].who == "any" and s.rules[2].players[1] == "Dax",
		"each player in view gets a rule of their own, enemies too")
	local waits, slowest, fastest = {}, 0, 99
	local t = 0
	while T.IsRunning() and t < 8 do
		Mock.Tick(0.05)
		t = t + 0.05
		local d = T.GetState().delay
		if d then
			waits[d] = true
			slowest, fastest = math.max(slowest, d), math.min(fastest, d)
		end
	end
	local different = 0
	for _ in pairs(waits) do
		different = different + 1
	end
	check(not T.IsRunning() and t >= 4.9 and t <= 5.9, "a 5 second spin lands after about 5 seconds")
	check(different > 3 and fastest >= T.BEAT_MIN and slowest <= T.BEAT_MAX, "every beat waits a random time, never faster than 0.15 s")
	T.Undo()
	check(table.getn(PV.GetRules()) == rulesBefore, "Undo gives everyone in view their own look back")
	DmorphHelper_GetPlayers = function() return "" end
	ok, message = T.Start("model")
	check(ok and not T.GetState().rules and strfind(message, "Nobody else", 1, true), "Everyone with nobody around: just you")
	T.Stop()
	T.Undo()
	DmorphHelper_GetPlayers = nil
	T.SetLength(10)
	T.SetWho("me")
	PV.CanRun = savedCanRun
	Mock.units.stranger1, Mock.units.stranger2 = nil, nil
	Mock.superWoW = savedSuper
end)()
-- Triggers: a buff on you puts on a loadout, its end puts back what you wore.
;(function()
	local T = DmorphOcto.Tricks
	local fort = "Interface\\Icons\\Spell_Holy_WordFortitude"
	DmorphOcto.ResetAll()
	DmorphOcto.SetDisplay(856)
	DmorphOcto.SaveOutfit("Proc look")
	DmorphOcto.SetItem(16, 19019)
	DmorphOcto.SaveOutfit("Proc weapon")
	DmorphOcto.ResetAll()
	local index = T.NewTrigger()
	T.SetTriggerField(index, "spell", "Power Word: Fortitude")
	T.SetTriggerField(index, "icon", fort)
	T.SetTriggerField(index, "outfit", "Proc look")
	Mock.buffs = { fort }
	Mock.Fire("PLAYER_AURAS_CHANGED")
	Mock.Tick(0.3)
	check(DmorphOcto.SnapshotLook().display == 856 and T.GetActive(), "the buff comes: the loadout goes on")
	Mock.buffs = {}
	Mock.Fire("PLAYER_AURAS_CHANGED")
	Mock.Tick(0.3)
	check(DmorphOcto.SnapshotLook().display == nil and not T.GetActive(), "the buff ends: back to before")
	T.SetTriggerField(index, "what", "weapons")
	T.SetTriggerField(index, "outfit", "Proc weapon")
	DmorphOcto.SetDisplay(1060)
	Mock.buffs = { fort }
	Mock.Fire("PLAYER_AURAS_CHANGED")
	Mock.Tick(0.3)
	local look = DmorphOcto.SnapshotLook()
	check(look.items[16] == 19019 and look.display == 1060, "weapons only: just the weapon changes")
	Mock.buffs = {}
	Mock.Fire("PLAYER_AURAS_CHANGED")
	Mock.Tick(0.3)
	check(DmorphOcto.SnapshotLook().items[16] == nil, "and goes back")
	T.SetTriggersOn(false)
	Mock.buffs = { fort }
	Mock.Fire("PLAYER_AURAS_CHANGED")
	Mock.Tick(0.3)
	check(not T.GetActive(), "Triggers: off stops them")
	T.SetTriggersOn(true)
	Mock.buffs = {}
	check(T.TestTrigger(index) and T.GetActive(), "Test fires it")
	Mock.Tick(3)
	Mock.Tick(3)
	check(not T.GetActive(), "for a few seconds")
	T.DeleteTrigger(index)
	check(table.getn(T.GetTriggers()) == 0, "a trigger can be deleted")
	DmorphOcto.DeleteOutfit("Proc look")
	DmorphOcto.DeleteOutfit("Proc weapon")
	DmorphOcto.ResetAll()
end)()

-- The two new pages in the window.
;(function()
	local T = DmorphOcto.Tricks
	DmorphOcto.ToggleUI()
	press(DmorphOctoTabFun)
	press(DmorphOctoTabTricks)
	check(DmorphOctoTrickStage:IsVisible(), "Fun > Party tricks opens")
	do -- squared grid: 4 x 149 + 3 x 6 = the stage's 614; 13 tricks = 4 rows of 52 (+3 x 6) = 226 = page room
		local tile = DmorphOctoTrickweather
		local rows = math.ceil(table.getn(T.LIST) / 4)
		check(tile:GetWidth() * 4 + 18 == DmorphOctoTrickStage:GetWidth(), "trick tiles line up with the stage")
		check(rows * tile:GetHeight() + (rows - 1) * 6 <= 382 - 8 - 148, "the last trick row stays inside the window")
	end
	press(DmorphOctoTrickmodel)
	Mock.Tick(0.3)
	check(T.IsRunning(), "a tile starts its trick")
	press(DmorphOctoTrickStop)
	check(not T.IsRunning() and T.GetState().done, "Stop! lands it")
	press(DmorphOctoTrickUndo)
	press(DmorphOctoTabWardrobe)
	press(DmorphOctoTabTriggers)
	check(DmorphOctoTriggerSpellRow ~= nil and DmorphOctoTriggerNew:IsVisible(), "Loadouts > Triggers opens")
	press(DmorphOctoTriggerNew)
	check(table.getn(T.GetTriggers()) == 1 and DmorphOctoTriggerSpellRow:IsVisible(), "New: a buff trigger, the spell row shows")
	press(DmorphOctoTriggerWhencombat)
	check(T.GetTriggers()[1].when == "combat" and not DmorphOctoTriggerSpellRow:IsVisible(), "In combat hides the spell row")
	press(DmorphOctoTriggerDelete)
	check(table.getn(T.GetTriggers()) == 0, "Delete")
	DmorphOcto.ToggleUI()
end)()

-- Shader glows (helper v37): Ported.lua's passes go to the helper once; the Glows page switch and
-- /dmorph shaderglows turn them off and on, remembered per account.
;(function()
	local M = DmorphOcto
	local got, shaderOn = {}, 1
	DmorphOcto_PortedGlowShaders = "1\tA:spells\\dmglow_tex_1_0123.blp:1:1:0.1:0:0.5:0.4:0.3\n2\tM:1:0.5:0.5\n"
	DmorphHelper_SetGlowShader = function(n, passes)
		got[n] = passes
		return 1
	end
	DmorphHelper_GlowShaders = function(on)
		if on then
			shaderOn = on
		end
		return shaderOn, 2, 2, 5, 9, 0
	end
	M.glowShadersLoaded = nil
	M.LoadGlowShaders()
	check(M.glowShadersLoaded == 2 and got[2] == "M:1:0.5:0.5" and got[1] ~= nil, "the shader passes go to the helper")
	M.LoadGlowShaders()
	check(M.glowShadersLoaded == 2, "only once")
	SlashCmdList["DMORPHOCTO"]("shaderglows off")
	check(shaderOn == 0 and DmorphOctoAccount.shaderGlowsOff == true, "/dmorph shaderglows off turns them off and remembers it")
	DmorphOcto.ToggleUI()
	press(DmorphOctoTabGlows)
	local allText = DmorphOctoGlowCount.text
	press(DmorphOctoGlowPorted)
	local laterText = DmorphOctoGlowCount.text
	press(DmorphOctoGlowPorted)
	check(allText ~= laterText and DmorphOctoGlowCount.text == allText, "Later only filters the list and back (" .. tostring(allText)
		.. " / " .. tostring(laterText) .. ")")
	check(DmorphOctoGlowSurface:IsVisible() and DmorphOctoGlowSurface.text == "Surface off", "the Glows page shows the switch, off")
	press(DmorphOctoGlowSurface)
	check(shaderOn == 1 and not DmorphOctoAccount.shaderGlowsOff and DmorphOctoGlowSurface.text == "Surface on",
		"clicking it turns them back on")
	DmorphOcto.ToggleUI()
	DmorphHelper_SetGlowShader, DmorphHelper_GlowShaders, DmorphOcto_PortedGlowShaders = nil, nil, nil
end)()
-- 4.1.0 (user, 15 Dec 2026: "our looks are not sharing !!! EVERYTHING MUST SHARE EVEN OUR PVP RULES AND FUN",
-- "MORPHS DONT NEED HOVER OVER EITHER OUT OF GROUP"): ported races, skin/face/hair, party tricks, PvP + Fun rules,
-- and players found in view without a target or mouseover.
;(function()
	newClient(49)
	installMorphAPI()
	Mock.ResetUI()
	Mock.portedRaces = { { race = 11, name = "Draenei", male = 68158, female = 68159, faction = "Alliance", art = "Draenei" } }
	installHelper(REAL)
	DmorphOctoDB, DmorphOctoAccount = nil, nil
	loadWithHelper()
	Mock.Tick(1.1)
	local M = DmorphOcto
	-- unit calls on other players, recorded
	local calls = {}
	local ownSetRace, ownSetGender, ownSetNative, ownSetLook, ownGetLook = DmorphHelper_SetRace, DmorphHelper_SetGender,
		DmorphHelper_SetNativeDisplay, DmorphHelper_SetLook, DmorphHelper_GetLook
	function DmorphHelper_SetRace(unit, race)
		if unit == "player" then return ownSetRace(unit, race) end
		calls.race = race
	end
	function DmorphHelper_SetGender(unit, gender)
		if unit == "player" then return ownSetGender(unit, gender) end
		calls.gender = gender
	end
	function DmorphHelper_SetNativeDisplay(unit, display)
		if unit == "player" then return ownSetNative(unit, display) end
		calls.native = display
	end
	local palLook = { 0, 0, 0, 0, 0 }
	function DmorphHelper_GetLook(unit)
		if unit == "player" then return ownGetLook(unit) end
		return palLook[1], palLook[2], palLook[3], palLook[4], palLook[5]
	end
	function DmorphHelper_SetLook(unit, a, b, c, d, e)
		if unit == "player" then return ownSetLook(unit, a, b, c, d, e) end
		palLook = { a, b, c, d, e }
	end
	local pal = "0x00000000000C0F01"
	Mock.party = 1
	Mock.units.party1 = { name = "Pal", guid = pal, friendly = true, display = 51 }
	Mock.Fire("PARTY_MEMBERS_CHANGED")
	-- 68158 = 1GLA: a Draenei male, with his skin/face/hair for race 11 (B) male
	hearAddon("Pal", "L 1GLA 0 - - kB.0.1-2-3-4-0", "PARTY")
	Mock.Tick(0.5)
	check(morphOf(pal).display == 68158, "a party member's ported race shows (it isn't in the model list)")
	check(calls.native == 68158 and calls.race == 11 and calls.gender == 0,
		"and their native display, race and gender bytes are written, so the game dresses them")
	check(palLook[1] == 1 and palLook[2] == 2 and palLook[4] == 4, "their skin, face and hair go on too")
	-- 6894 = 5BI: from the Draenei to a Goblin. Their real native display goes back before the Goblin goes on.
	local nativeBefore, realSet = nil, SetUnitDisplayID
	SetUnitDisplayID = function(unit, display)
		if display == 6894 then nativeBefore = calls.native end
		return realSet(unit, display)
	end
	hearAddon("Pal", "L 5BI 0 - -", "PARTY")
	Mock.Tick(0.5)
	SetUnitDisplayID = realSet
	check(morphOf(pal).display == 6894 and nativeBefore and nativeBefore ~= 68158 and calls.native == nativeBefore,
		"a party member from a ported race to a Goblin: nothing takes the Goblin's native display away afterwards")
	hearAddon("Pal", "L 1GLA 0 - - kB.0.1-2-3-4-0", "PARTY")
	Mock.Tick(0.5)
	hearAddon("Pal", "L 0 0 - -", "PARTY")
	Mock.Tick(0.5)
	check(calls.race ~= 11 and palLook[1] == 0, "back to their own: real race bytes and look return")
	-- A face for another race isn't painted
	hearAddon("Pal", "L 0 0 - - k3.1.5-5-5-5-0", "PARTY")
	Mock.Tick(0.5)
	check(palLook[1] == 0, "a face picked for another body isn't put on")

	-- Party tricks: they start one, we play it on them
	local scales = {}
	local ownSetScale = DmorphHelper_SetScale
	function DmorphHelper_SetScale(unit, scale)
		if unit == "player" then return ownSetScale(unit, scale) end
		table.insert(scales, scale)
	end
	hearAddon("Pal", "T wobble", "PARTY")
	for _ = 1, 30 do Mock.Tick(0.1) end
	check(table.getn(scales) >= 3, "their wobble plays on our screen: sizes " .. table.getn(scales))
	for _ = 1, 60 do Mock.Tick(0.1) end
	check(scales[table.getn(scales)] == 1, "and ends at their own size")
	quiet()
	DmorphOcto.Tricks.Start("wobble")
	for _ = 1, 5 do Mock.Tick(0.1) end
	check(addonSays("T wobble", "PARTY"), "our own trick goes to the group")
	DmorphOcto.Tricks.Stop()
	M.SetShareTricks(false)
	quiet()
	DmorphOcto.Tricks.Start("wobble")
	for _ = 1, 5 do Mock.Tick(0.1) end
	check(not addonSays("T wobble"), "not with Share my party tricks off")
	DmorphOcto.Tricks.Stop()
	M.SetShareTricks(true)

	-- PvP + Fun rules
	quiet()
	hearAddon("Pal", "L 0 0 - - rABCD", "PARTY")
	Mock.Tick(1)
	check(addonSays("U Pal", "PARTY"), "rules we don't have are asked for")
	hearAddon("Pal", "R ABCD 1/1 Walways Oenemy CPALADIN Xa2A3", "PARTY")
	local shared = DmorphOcto.PvP.sharedRules.Pal
	check(shared and shared[1].when == "always" and shared[1].class == "PALADIN" and shared[1].items[1] == 2955,
		"their rule arrives and the engine runs it")
	check(table.getn(DmorphOcto.PvP.EngineRules()) == table.getn(DmorphOcto.PvP.GetRules()) + 1,
		"next to ours (the window still lists only ours)")
	hearAddon("Pal", "L 0 0 - -", "PARTY")
	check(DmorphOcto.PvP.sharedRules.Pal == nil, "a look without the token takes their rules away")
	quiet()
	hearAddon("Pal", "U " .. UnitName("player"), "PARTY")
	for _ = 1, 10 do Mock.Tick(0.3) end
	check(addonSays("R ", "PARTY"), "asked, our live rules go out")

	-- 4.3.1 (user: "his look has gone ? while duel shouldnt"): a duel makes them attackable, VanillaHelpers
	-- refuses, so DmorphHelper holds the look until the duel ends.
	hearAddon("Pal", "L 1GLA 0 - -", "PARTY")
	Mock.Tick(1.1)
	Mock.units.party1.friendly, Mock.units.party1.enemy = false, true
	for _ = 1, 3 do Mock.Tick(1.1) end
	check(game.unitDisplay[pal] == 68158, "in a duel their look stays (through DmorphHelper)")
	Mock.units.party1.friendly, Mock.units.party1.enemy = true, nil
	for _ = 1, 3 do Mock.Tick(1.1) end
	check(game.unitDisplay[pal] == nil and morphOf(pal).display == 68158,
		"after the duel the helper lets go and the normal morph holds it")
	hearAddon("Pal", "L 0 0 - -", "PARTY")
	Mock.Tick(0.5)

	-- 4.5.3 (user + Rag, cross-faction group: "ALL ARMOUR SHOULD SHARE NO MATTER WHAT EVERY SINGLE TIME"):
	-- the other faction is neither attackable nor friendly, VanillaHelpers refuses, the helper puts it all on.
	Mock.units.party1.friendly, Mock.units.party1.enemy = false, nil
	hearAddon("Pal", "L 1GLA 0 eCPOg3J", "PARTY")
	for _ = 1, 3 do Mock.Tick(1.1) end
	check(game.unitDisplay[pal] == 68158, "the other faction's model goes on through DmorphHelper")
	check(game.unitItems[pal] and game.unitItems[pal][5] and game.unitItems[pal][7],
		"the other faction's armour goes on through DmorphHelper too")
	for _ = 1, 5 do Mock.Tick(1.1) end
	check(game.unitDisplay[pal] == 68158 and game.unitItems[pal][5], "and it stays on (no flip back each scan)")
	Mock.units.party1.friendly = true
	hearAddon("Pal", "L 0 0 - -", "PARTY")
	Mock.Tick(0.5)

	-- No hover: DmorphHelper v38 lists the players in view, and DMorph asks them itself
	Mock.superWoW = true
	Mock.units.faraway = { name = "Stranger", guid = "0x0000000000000D77", friendly = true, display = 52 }
	function DmorphHelper_GetPlayers()
		return "0x0000000000000D77 " .. pal
	end
	quiet()
	for _ = 1, 15 do Mock.Tick(1) end
	check(channelSays("Q Stranger"), "a player in view is asked without a target or mouseover")
	-- 4.5.4 (user: "WE DONT NEED TO BE IN A GROUP ANYONE WITH THE ADDON WILL SHARE"): the other faction too
	Mock.units.otherside = { name = "Gnomie", guid = "0x0000000000000D78", friendly = false, display = 1563 }
	function DmorphHelper_GetPlayers()
		return "0x0000000000000D78"
	end
	quiet()
	for _ = 1, 15 do Mock.Tick(1) end
	check(channelSays("Q Gnomie"), "a player of the other faction in view is asked too, no group needed")
	Mock.units.otherside = nil
	DmorphHelper_GetPlayers = nil
	Mock.units.faraway, Mock.units.party1, Mock.party = nil, nil, 0
	DmorphHelper_SetScale, DmorphHelper_SetRace, DmorphHelper_SetGender = ownSetScale, ownSetRace, ownSetGender
	DmorphHelper_SetNativeDisplay, DmorphHelper_SetLook, DmorphHelper_GetLook = ownSetNative, ownSetLook, ownGetLook
	Mock.portedRaces = nil
end)()
-- 4.4.0 target morphs: NPCs, enemies and bosses get a model (helper v39), players your look; shared as "C".
;(function()
	local T, TM = DmorphOcto.Tricks, DmorphOcto.Target
	local savedSuper, savedGuid = Mock.superWoW, Mock.playerGUID
	Mock.superWoW, Mock.playerGUID = true, "0x0000000000000042"
	local held = {}
	local heldItems = {}
	DmorphHelper_Version = function() return 38 end
	DmorphHelper_SetUnitDisplay = function(guid, display)
		assert(type(guid) == "string" and strfind(guid, "^0x"), "GUID")
		held[guid] = display ~= 0 and display or nil
		return 1
	end
	DmorphHelper_SetUnitItem = function(guid, slot, item)
		heldItems[guid] = heldItems[guid] or {}
		heldItems[guid][slot] = item ~= 0 and item or nil
		return 1
	end
	local boss = "0xF130003E9C001234"
	Mock.units.target = { name = "Ragnaros", guid = boss, npc = true, enemy = true, display = 11121 }
	local ok, message = TM.SetByText("856")
	check(not ok and strfind(message, "v39", 1, true), "an older helper: says target morphs need v39")
	DmorphHelper_Version = function() return 55 end
	ok = TM.SetByText("856")
	check(ok and held[boss] == 856, "a boss (enemy NPC) gets the model you typed, by display ID")
	local name = DmorphOcto.GetDisplayName(856)
	ok = TM.SetByText(strsub(name, 1, 5))
	check(ok and held[boss] ~= nil, "or by (part of) a name")
	check(not TM.SetByText("no such model xyz"), "an unknown name says so")
	ok = TM.SetMine()
	check(ok and held[boss] and not heldItems[boss], "my look on an NPC: the model, no gear (NPCs have none)")
	local friend = "0x0000000000000E77"
	Mock.units.target = { name = "Pal", guid = friend, friendly = true, display = 51 }
	DmorphOcto.SetItem(5, 19019)
	ok = TM.SetMine()
	check(ok and held[friend] and heldItems[friend] and heldItems[friend][5] == 19019, "my look on a player: model and gear")
	check(TM.Reset() and not held[friend] and not heldItems[friend][5], "their own look back")
	DmorphOcto.SetItem(5, nil)
	-- the menu
	local options = TM.MenuOptions()
	check(options[1].key == "me" and options[2].key == "random", "the tile's menu: my look, random, type, favourites, back")
	ok = TM.Pick({ key = "random" })
	check(ok and held[friend], "random from the pool")
	-- the roulette spins the target, lands, and Undo puts them back
	Mock.units.target = { name = "Ragnaros", guid = boss, npc = true, enemy = true, display = 11121 }
	T.SetLength(5)
	check(T.Start("targetspin") and T.IsRunning(), "target roulette spins")
	local seen, last = 0, nil
	for i = 1, 120 do
		Mock.Tick(0.05)
		if held[boss] ~= last then
			seen, last = seen + 1, held[boss]
		end
	end
	check(not T.IsRunning() and seen > 3 and TM.active[boss] and TM.active[boss].display == held[boss], "through several models, landing on one")
	check(DmorphOcto.SnapshotLook().display == nil, "and you stay as you are")
	check(T.Undo() and not held[boss], "Undo gives them their own look back")
	Mock.units.target = { name = "Tester", guid = "0x0000000000000042" }
	check(not T.Start("targetspin"), "target roulette on yourself says to use Morph roulette")
	Mock.units.target = nil
	check(not TM.SetByText("856"), "no target: says so")
	-- sharing: theirs arrive as "C", 0 = back; the switch turns it off
	local npc = "0xF130000B9A00ABCD"
	hearAddon("Friendo", "C " .. npc .. " NS -", "PARTY")
	check(held[npc] == 856, "a target morph from another DMorph user shows here")
	hearAddon("Friendo", "C " .. npc .. " 0 -", "PARTY")
	check(not held[npc], "and goes when they put it back")
	hearAddon("Friendo", "C 0x0000000000000042 NS -", "PARTY")
	check(not held["0x0000000000000042"], "a morph sent about you is left alone")
	DmorphOcto.SetShareTargets(false)
	hearAddon("Friendo", "C " .. npc .. " NS -", "PARTY")
	check(not held[npc], "Share + see target morphs off: theirs aren't shown")
	DmorphOcto.SetShareTargets(true)
	-- ours go out
	local savedParty = Mock.party
	Mock.party = 1
	Mock.units.party1 = { name = "Ann", guid = "0x0000000000000E01", friendly = true, display = 51 }
	Mock.units.target = { name = "Ragnaros", guid = boss, npc = true, enemy = true, display = 11121 }
	Mock.addonSent, Mock.channelSent = {}, {}
	TM.SetByText("856")
	for i = 1, 20 do Mock.Tick(0.25) end
	local out
	for i = 1, table.getn(Mock.addonSent) do
		if strfind(Mock.addonSent[i].text, "^C " .. boss) then out = Mock.addonSent[i].text end
	end
	for i = 1, table.getn(Mock.channelSent) do
		local _, _, text = strfind(Mock.channelSent[i].msg, "^%S+ (C .*)$")
		if text and strfind(text, "^C " .. boss) then out = text end
	end
	check(out == "C " .. boss .. " NS -", "our target morph goes out to other DMorph users: " .. tostring(out))
	SlashCmdList["DMORPHOCTO"]("target all")
	check(not held[boss], "/dmorph target all puts everyone back")
	Mock.units.target, Mock.units.party1, Mock.party = nil, nil, savedParty
	T.SetLength(10)
	DmorphHelper_Version, DmorphHelper_SetUnitDisplay, DmorphHelper_SetUnitItem = nil, nil, nil
	Mock.superWoW, Mock.playerGUID = savedSuper, savedGuid
end)()

------------------------------------------------------------------------------
-- Translations (4.5.0, Locale.lua): text is translated as it is drawn.
;(function()
	newClient(49)
	installMorphAPI()
	DmorphOctoDB, DmorphOctoAccount = nil, nil
	loadUI()
	check(DmorphOcto_T("Sharing") == "Sharing", "English: texts stay as they are")
	DmorphOctoAccount.lang = "deDE"
	DmorphOcto_Locales.deDE = {
		["Sharing"] = "Teilen",
		["Sharing with DMorph users"] = "Mit DMorph-Nutzern teilen",
		["%s of %s"] = "%s von %s",
		["Surface glows: %s"] = "Oberflächen: %s",
		["on"] = "an",
		["Wearing %s (%s).%s"] = "%2$s: %1$s trägt.%3$s",
		["Size: %s%%."] = "Größe: %s%%.",
		["%s piece%s"] = "%s Teile%s",
		["Helper v%s is running."] = "Helfer v%s läuft.",
		["Language: %s. Type /reload to redraw the window."] = "Sprache: %s. /reload zeichnet das Fenster neu.",
	}
	DmorphOcto_L.Reload()
	local T = DmorphOcto_T
	check(T("Sharing") == "Teilen", "an exact text is translated")
	check(T("5 of 11") == "5 von 11", "a template with numbers is translated: " .. T("5 of 11"))
	check(T("Lord of Ash") == "Lord of Ash", "a short template doesn't eat names")
	check(T("Surface glows: on") == "Oberflächen: an", "a template's value is translated too: " .. T("Surface glows: on"))
	check(T("Wearing Thrall (4527). Hi") == "4527: Thrall trägt. Hi", "%1$s puts values in another order: "
		.. T("Wearing Thrall (4527). Hi"))
	check(T("Size: 150%.") == "Größe: 150%.", "%% stays a percent sign: " .. T("Size: 150%."))
	check(T("Thrall") == "Thrall", "unknown text stays English")
	check(T("3 pieces") == "3 Teile" and T("1 piece") == "1 Teile", "an English plural s is dropped: " .. T("3 pieces"))
	check(T("Helper v38 is running.") == "Helfer v38 läuft.", "v%s is not a plural: " .. T("Helper v38 is running."))
	DmorphOcto.ToggleUI()
	local ok = pcall(Mock.FindButton, "Teilen")
	check(ok, "the window's buttons are drawn translated")
	local share = Mock.FindButton("Teilen")
	_G.this = share
	share:GetScript("OnEnter")()
	check(GameTooltip.text == "Mit DMorph-Nutzern teilen", "DMorph's tooltips are translated: " .. tostring(GameTooltip.text))
	GameTooltip:SetOwner(UIParent)
	GameTooltip:SetText("Sharing")
	check(GameTooltip.text == "Sharing", "other addons' tooltips are left alone")
	slash("lang deDE")
	check(contains(lastChat(), "Sprache: Deutsch."), "chat lines are translated: " .. lastChat())
	check(DmorphOcto_L.UseGameFont() == false, "German keeps DMorph's font")
	slash("lang zhCN")
	check(DmorphOcto_L.UseGameFont() == (DmorphOcto_Locales.zhCN ~= nil), "Chinese uses the game's font")
	slash("lang auto")
	check(DmorphOctoAccount.lang == nil, "/dmorph lang auto goes back to the game's language")
	slash("lang xx")
	check(contains(lastChat(), "Languages:"), "an unknown language lists the choices")
	-- only the language in use stays loaded
	if DmorphOcto_Locales.zhCN and DmorphOcto_Locales.frFR then
		DmorphOctoAccount.lang = "zhCN"
		Mock.Fire("ADDON_LOADED", "DmorphOcto")
		check(DmorphOcto_Locales.frFR == nil and DmorphOcto_Locales.zhCN ~= nil, "unused languages are let go after loading")
		check(DmorphOcto_L.available.frFR, "a language let go can still be picked")
		check(DmorphOcto_T("Grid view") ~= "Grid view", "the language in use still translates")
		DmorphOctoAccount.lang = nil
	end
	DmorphOcto_Locales.deDE = nil
	DmorphOcto_L.Reload()
end)()
-- 18 Dec 2026 (Khijazi): a race switch your own look doesn't fit gets a random valid mix, and race looks can
-- be kept as favourites and stepped through.
;(function()
	newClient(49)
	installMorphAPI()
	Mock.ResetUI()
	Mock.portedRaces = { { race = 11, name = "Draenei", male = 68158, female = 68159, faction = "Alliance", art = "Draenei" } }
	installHelper({ 0, 1, 0, 1, 2 })
	DmorphOctoDB, DmorphOctoAccount = nil, nil
	loadWithHelper()
	local M = DmorphOcto
	local saved = { M.GetLookOptions(11, 0), M.GetLookOptions(11, 1) }
	local all = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 }
	-- Skin 1 has no faces, skin 3 is an NPC's, hair style 5 has colours 6-7 only: your 0/1/0/1/2 does not fit.
	DmorphOcto_CharOptions["11:0"] = { skin = { 0, 1, 2, 3 }, npcSkin = { [3] = true }, face = { [0] = { 0, 6 }, [2] = { 7 }, [3] = { 8 } },
		hairStyle = { 0, 5 }, hairColour = { [0] = { 0, 1 }, [5] = { 6, 7 } }, facialHair = { 0, 1 } }
	DmorphOcto_CharOptions["11:1"] = { skin = all, face = { [0] = all }, hairStyle = all, hairColour = { [0] = all }, facialHair = all }
	Mock.Tick(1.1)
	local seen, valid, count = {}, true, 0
	for _ = 1, 40 do
		M.ResetModel()
		local ok, message = M.SetRace(11, 0)
		Mock.Tick(1.1)
		local _, _, o, look, picked = M.GetLookState()
		if not (ok and picked and strfind(message, "random one is on", 1, true)) or look[1] == 1 or look[1] == 3 then
			valid = false
		end
		for f = 1, 5 do
			local _, pos = M.LookRow(o, look, f)
			if pos == 0 or game.look[f] ~= look[f] then
				valid = false
			end
		end
		local key = table.concat(look, "-")
		if not seen[key] then
			seen[key], count = true, count + 1
		end
	end
	check(valid, "a race your look doesn't fit gets a mix that race's players can have, on the model too")
	check(count > 3, "and it's a random one (" .. count .. " different in 40)")
	local _, _, _, first = M.GetLookState()
	local kept = table.concat(first, "-")
	M.SetRace(1, 0)
	Mock.Tick(1.1)
	check(table.concat(game.look, "-") == "0-1-0-1-2", "your own body keeps your own look")
	M.SetRace(11, 0)
	Mock.Tick(1.1)
	local _, _, _, again = M.GetLookState()
	check(table.concat(again, "-") == kept, "the mix stays for that race until you change it")
	local _, message = M.SetRace(11, 1)
	Mock.Tick(1.1)
	local _, _, _, fits, picked = M.GetLookState()
	check(not picked and table.concat(fits, "-") == "0-1-0-1-2" and not strfind(message, "random", 1, true),
		"a race your look fits keeps it")

	-- Saved race looks, from the Races page
	local nextMorph = function(button)
		Mock.Click(button)
		Mock.Tick(1.1)
	end
	M.SetRace(11, 0)
	DmorphOcto.ToggleUI()
	Mock.Click(DmorphOctoTabRaces)
	Mock.Tick(0.5)
	check(strfind(DmorphOctoRaceLookPick.text, "No saved looks yet", 1, true) ~= nil, "the bar says how to save one")
	M.SetOwnLook({ 0, 6, 5, 7, 1 })
	Mock.Tick(0.5)
	nextMorph(DmorphOctoCreatorFavourite)
	check(table.getn(M.GetRaceLooks()) == 1 and M.WornRaceLook() == 1 and strfind(DmorphOctoRaceLookPick.text, "Saved look 1 of 1", 1, true) ~= nil,
		"Favourite keeps your race look: " .. tostring(DmorphOctoRaceLookPick.text))
	M.SetOwnLook({ 2, 7, 0, 1, 0 })
	Mock.Tick(0.5)
	nextMorph(DmorphOctoCreatorFavourite)
	M.SetRace(11, 1)
	Mock.Tick(1.1)
	nextMorph(DmorphOctoCreatorFavourite)
	check(table.getn(M.GetRaceLooks()) == 3 and M.RaceLookName(M.GetRaceLooks()[2]) == M.DescribeBody(11, 0) .. " 2"
		and M.RaceLookName(M.GetRaceLooks()[3]) == M.DescribeBody(11, 1) .. " 1", "each race and gender counts its own")
	nextMorph(DmorphOctoRaceLookNext)
	local race, gender = M.GetBodyRace()
	check(race == 11 and gender == 0 and table.concat(game.look, "-") == "0-6-5-7-1", "> goes round to the first: race, gender and look")
	nextMorph(DmorphOctoRaceLookPrev)
	race, gender = M.GetBodyRace()
	check(race == 11 and gender == 1 and table.concat(game.look, "-") == "0-1-0-1-2", "< goes back to the last")
	Mock.Click(DmorphOctoRaceLookPick)
	check(DmorphOctoMenu:IsVisible(), "the middle opens the list")
	Mock.Click(DmorphOctoRaceLookPick)
	M.WearRaceLook(2)
	Mock.Tick(1.1)
	nextMorph(DmorphOctoCreatorFavourite)
	check(table.getn(M.GetRaceLooks()) == 2 and not M.WornRaceLook(), "Favourite again takes it off the list")
	table.insert(DmorphOctoAccount.raceLooks, "junk")
	table.insert(DmorphOctoAccount.raceLooks, { race = 30, gender = 0, n = 1, look = { 0, 0, 0, 0, 0 } })
	check(table.getn(M.GetRaceLooks()) == 3, "broken entries go")
	local ok = M.WearRaceLook(3)
	check(not ok, "a race this PC doesn't have says so")
	M.WearRaceLook(2)
	Mock.Tick(1.1)
	M.StepRaceLook(1)
	check(M.WornRaceLook() == 1, "and stepping passes it over")
	DmorphOcto.ToggleUI()
	M.ResetAll()
	Mock.Tick(1.1)
	DmorphOcto_CharOptions["11:0"], DmorphOcto_CharOptions["11:1"] = saved[1], saved[2]
	Mock.portedRaces = nil
end)()

print("The coffee button (25 Dec 2026)")
;(function()
	if not DmorphOctoFrame:IsVisible() then
		DmorphOcto.ToggleUI()
	end
	local realCopy, realDate = CopyToClipboard, date
	local button, hover, box = DmorphOctoCoffee, DmorphOctoCoffeeHover, DmorphOctoCoffeeBox
	local link = "https://buymeacoffee.com/bdot89"
	check(button:IsVisible() and not hover:IsShown() and not box:IsShown(), "it's in the title bar, nothing open by itself")
	local function Run(widget, script)
		this = widget
		widget:GetScript(script)()
	end
	Run(button, "OnEnter")
	check(hover:IsShown() and table.getn(hover.lines) == 10 and hover.lines[1]:GetText() == "Support our projects!"
		and hover.lines[9]:GetText() == "DMorph is free and stays free.", "the mouse-over: the big panel, ten lines")
	Run(button, "OnLeave")
	check(not hover:IsShown(), "gone with the mouse")
	Run(button, "OnEnter")
	Mock.Click(button)
	check(box:IsShown() and not hover:IsShown() and DmorphOctoCoffeeLink:GetText() == link, "a click swaps it for the box with the link")
	Run(button, "OnEnter")
	check(not hover:IsShown(), "no mouse-over while the box is open")
	local got
	CopyToClipboard = function(text)
		got = text
		return strlen(text)
	end
	Mock.Click(DmorphOctoCoffeeCopy)
	check(got == link and strfind(DmorphOctoCoffeeSaid:GetText(), "Copied", 1, true), "Copy link: on the clipboard")
	CopyToClipboard = nil
	Mock.Click(DmorphOctoCoffeeCopy)
	check(strfind(DmorphOctoCoffeeSaid:GetText(), "Ctrl+C", 1, true) and DmorphOctoCoffeeLink.focus, "no ClassicAPI: marked, says Ctrl+C")
	CopyToClipboard = function() error("broken") end
	Mock.Click(DmorphOctoCoffeeCopy)
	check(strfind(DmorphOctoCoffeeSaid:GetText(), "Ctrl+C", 1, true), "a failing copy says Ctrl+C too")
	CopyToClipboard = realCopy
	Mock.Click(button)
	check(not box:IsShown() and not DmorphOctoCoffeeLink.focus, "a second click closes it")
	Mock.Click(button)
	Run(DmorphOctoCoffeeLink, "OnEscapePressed")
	check(not box:IsShown(), "so does Escape")
	Mock.Click(button)
	DmorphOcto.ToggleUI()
	DmorphOcto.ToggleUI()
	check(not box:IsShown(), "closed with the window, it stays closed")
	-- the busiest hours in the player's own clock
	local here, utc, month
	date = function(f)
		if f == "%H:%M" then
			return here
		elseif f == "!%H:%M" then
			return utc
		elseif f == "!%m" then
			return month
		end
		return realDate(f)
	end
	local function Hours(h, u, m, hours, green, what)
		here, utc, month = h, u, m
		Run(button, "OnEnter")
		local line = hover.lines[7]
		local isGreen = line.color and line.color[1] == 0.55 or false
		check(line:GetText() == "Active and replying all day" .. hours and isGreen == green, what .. ": " .. line:GetText())
		Run(button, "OnLeave")
	end
	Hours("12:00", "12:00", "12", ", most of all 20:00 - 00:00", false, "UK winter noon")
	Hours("21:00", "21:00", "12", ", most of all 20:00 - 00:00", true, "UK winter evening")
	Hours("21:00", "20:00", "07", ", most of all 20:00 - 00:00", true, "UK summer evening")
	Hours("16:30", "21:30", "01", ", most of all 15:00 - 19:00", true, "New York")
	Hours("02:15", "20:45", "12", ", most of all 01:30 - 05:30", true, "India, half an hour off")
	Hours("00:00", "00:00", "12", ", most of all 20:00 - 00:00", false, "midnight: just over")
	Hours(nil, nil, nil, "", false, "no clock")
	date = realDate
	DmorphOcto.ToggleUI()
end)()

-- 2 Jan 2027, speed pass: the ported lists are read row by row instead of unpacked at login, one player's shared
-- rules leaving touches nobody else, one visit a player a scan, and watchers that read only what changed.
;(function()
	print("The speed pass (2 Jan 2027)")
	-- 420 ported items as wowport writes them: item, display, kind, template, name[, slot[, quality[, sheath]]].
	local kinds = { { 215, 16 }, { 208, 16 }, { 401, 5 }, { 402, 7 }, { 404, 8 }, { 403, 10 } }
	local lines, rows = {}, {}
	for i = 1, 420 do
		local kind = kinds[math.mod(i, 6) + 1]
		local line = (900000 + i * 3) .. "\t" .. (70000 + i) .. "\t" .. kind[1] .. "\t" .. (2947 + math.mod(i, 5)) .. "\tPorted Thing " .. i
		if kind[2] ~= 16 then
			line = line .. "\t" .. kind[2] .. "\t" .. math.mod(i, 5)
		elseif math.mod(i, 2) == 0 then
			line = line .. "\t0\t" .. math.mod(i, 5) .. "\t3"
		end
		table.insert(lines, line)
	end
	local text = table.concat(lines, "\n")
	-- the way every row was read before
	for id, display, kind, template, name, slot, quality, sheath in string.gfind(text,
		"(%d+)\t(%d+)\t(%d+)\t(%d+)\t([^\t\r\n]+)\t?(%d*)\t?(%d*)\t?(%d*)") do
		rows[tonumber(id)] = { display = tonumber(display), kind = tonumber(kind), template = tonumber(template), name = name,
			slot = tonumber(slot), quality = tonumber(quality) }
	end
	local models = "88001\tPorted Wolf\n88002\tPorted Bear\tmount\n88005\tPorted Crab"
	local savedData, savedItems, savedSets, savedRaces = Mock.portedData, Mock.portedItems, Mock.portedSets, Mock.portedRaces
	local function Start(bulk)
		newClient(49)
		installMorphAPI()
		Mock.ResetUI()
		Mock.portedData, Mock.portedItems, Mock.portedSets, Mock.portedRaces = models, text, nil, nil
		installHelper({ 0, 1, 0, 1, 2 })
		DmorphHelper_SetVirtualItems = bulk
		DmorphOctoDB, DmorphOctoAccount = nil, nil
		loadWithHelper()
	end
	local M
	-- The pack ID others compare with must not change: "P<models>x<items>x<sets>", counted the old way.
	local _, models0 = string.gsub(models, "\n", "")
	local _, items0 = string.gsub(text, "\n", "")
	Start(nil)
	M = DmorphOcto
	check(M.GetPortedPack() == "P" .. (models0 + 1) .. "x" .. (items0 + 1) .. "x0" or M.GetPortedPack() == "P" .. models0 .. "x" .. items0 .. "x0",
		"the pack ID is counted as before: " .. tostring(M.GetPortedPack()))
	local single = 0
	for _ in pairs(Mock.virtualItems) do
		single = single + 1
	end
	check(single == 420 and Mock.virtualItems[900003][1] == rows[900003].template and Mock.virtualItems[900003][2] == rows[900003].display,
		"without the bulk function every item is registered one by one (" .. single .. ")")
	local bulkText
	Start(function(list)
		bulkText = list
		return 420, "2947,2948,2949,2950,2951"
	end)
	M = DmorphOcto
	check(bulkText and string.len(bulkText) == string.len(text) and not next(Mock.virtualItems),
		"with it the whole list goes over in one call, and nothing one by one")
	-- Single rows, before any list was built.
	local wrong = 0
	for id, row in pairs(rows) do
		local slots = M.GetItemSlots(id)
		if not M.IsPortedItem(id) or M.GetItemType(id) ~= row.kind or not slots or slots[1] ~= (row.slot and row.slot > 0 and row.slot or 16)
			or not string.find(M.DescribeItem(id, slots[1]), row.name, 1, true) then
			wrong = wrong + 1
		end
	end
	check(wrong == 0, "420 rows found by ID hold what the old reading gave (" .. wrong .. " wrong)")
	check(not M.IsPortedItem(900000) and not M.IsPortedItem(900004) and not M.IsPortedItem(2955), "other IDs are nobody's")
	check(M.IsPorted(88002) and not M.IsPorted(88003) and M.GetDisplayName(88001) == "Ported Wolf",
		"a ported model is known and named without the model list")
	-- The open list: the same rows.
	wrong = 0
	local listed = 0
	for _, slot in ipairs({ 5, 7, 8, 10, 16 }) do
		local c = M.GetItemCatalog(slot)
		for i = 1, c.count do
			local row = rows[c.ids[i]]
			if row then
				listed = listed + 1
				if not string.find(c.names[i], row.name, 1, true) or c.types[i] ~= row.kind or (row.quality and c.quality[i] ~= row.quality) then
					wrong = wrong + 1
				end
			end
		end
	end
	check(listed == 420 and wrong == 0, "every one is in its slot's list, name, kind and quality as before (" .. listed .. ", " .. wrong .. " wrong)")
	local chest, legs = M.GetItemCatalog(5), M.GetItemCatalog(7)
	check(chest == M.GetItemCatalog(5), "a list is built once")

	-- Filtering: a list filled again, and the order by number.
	local c = { count = 6, ids = { 50, 7, 30, 7, 9, 12 }, names = {}, lower = { "red wolf", "wolf", "bear", "wolf two", "a wolf", "crab" },
		quality = { 1, 1, 1, 1, 1, 1 }, kind = { 1, 1, 1, 1, 1, 1 }, tags = {}, types = {}, byID = {} }
	local result, n = M.FilterCatalog(c, "wolf")
	check(n == 4 and result[1] == 2 and result[2] == 4 and result[3] == 1 and result[4] == 5, "names that start with it first")
	local again, m = M.FilterCatalog(c, "wolf", nil, nil, true, nil, result)
	check(again == result and m == 4 and result[1] == 2 and result[2] == 4 and result[3] == 5 and result[4] == 1, "by number, into the same list")
	again, m = M.FilterCatalog(c, "crab", nil, nil, true, nil, result)
	check(m == 1 and result[1] == 6 and result[2] == nil, "what was left of the longer list is gone")

	-- The Extras page is filled when it is opened first.
	local asked, catalog = 0, M.GetExtraWearCatalog
	M.GetExtraWearCatalog = function()
		asked = asked + 1
		return catalog()
	end
	M.ToggleUI()
	check(asked == 0, "opening the window doesn't read the extras list")
	Mock.Click(DmorphOctoTabExtrawear)
	local _, _, all = string.find(DmorphOctoExtraCat1.text, "^All  (%d+)$")
	check(tonumber(all) == catalog().count, "its categories show their counts once it's open")
	local cats = DmorphOcto.UIP.EXTRA_CATS
	wrong = 0
	for k = 1, table.getn(cats) do
		if not cats[k].shop and not cats[k].ammo then
			local count = 0
			for i = 1, catalog().count do
				if DmorphOcto.UIP.InExtraCat(cats[k], catalog(), i) then
					count = count + 1
				end
			end
			if getglobal("DmorphOctoExtraCat" .. k).text ~= cats[k].text .. "  " .. count then
				wrong = wrong + 1
			end
		end
	end
	check(wrong == 0, "every category's count is what the list holds")
	M.GetExtraWearCatalog = catalog
	M.ToggleUI()

	-- Other players ---------------------------------------------------------------------------
	local PV, T = M.PvP, M.Tricks
	local savedSuper, savedCanRun = Mock.superWoW, PV.CanRun
	Mock.superWoW = true
	PV.CanRun = function() return true end
	local worn, cleared = {}, 0
	function DmorphHelper_SetUnitItem(unit, slot, id)
		worn[unit] = worn[unit] or {}
		worn[unit][slot] = id ~= 0 and id or nil
	end
	function DmorphHelper_ClearUnit()
		cleared = cleared + 1
	end
	local anna, bert = "0x00000000000000A1", "0x00000000000000B2"
	Mock.units.near1 = { name = "Anna", guid = anna, friendly = false, enemy = true, display = 51, class = "MAGE" }
	Mock.units.near2 = { name = "Bert", guid = bert, friendly = false, enemy = true, display = 51, class = "ROGUE" }
	local listCalls = 0
	function DmorphHelper_GetPlayers()
		listCalls = listCalls + 1
		return anna .. " " .. bert
	end
	while PV.GetRules()[1] do
		table.remove(PV.GetRules())
	end
	local function Rule(class, item)
		return { on = true, when = "always", who = "enemy", class = class, items = { [5] = item }, shared = "x", name = "x" }
	end
	PV.SetShared("Carl", { Rule("MAGE", 2955) })
	PV.SetShared("Dora", { Rule("ROGUE", 2956) })
	for _ = 1, 8 do Mock.Tick(0.25) end
	check(worn[anna] and worn[anna][5] == 2955 and worn[bert] and worn[bert][5] == 2956, "two players' shared rules each dress one")
	check(PV.EngineRules() == PV.EngineRules(), "the joined rule list is kept while nothing changes")
	cleared = 0
	local writes, set = 0, DmorphHelper_SetUnitItem
	DmorphHelper_SetUnitItem = function(unit, slot, id)
		if unit == bert then writes = writes + 1 end
		return set(unit, slot, id)
	end
	PV.SetShared("Carl", nil)
	for _ = 1, 8 do Mock.Tick(0.25) end
	check(worn[anna][5] == nil, "one player's rules go: what they put on comes off")
	check(worn[bert][5] == 2956 and writes == 0 and cleared == 0, "and nobody else's look is touched")
	-- A new rule of your own moves everyone's place in the list.
	table.insert(PV.GetRules(), { on = true, when = "always", who = "enemy", class = "PRIEST", items = { [5] = 2957 }, name = "mine" })
	for _ = 1, 8 do Mock.Tick(0.25) end
	check(worn[bert][5] == 2956 and writes == 0, "your own new rule doesn't move their look either")
	table.remove(PV.GetRules())
	PV.SetShared("Dora", nil)
	for _ = 1, 8 do Mock.Tick(0.25) end
	check(worn[bert][5] == nil and not next(PV.shown), "all rules gone: all looks off")
	-- Deleting a rule takes off what rules put on, never a target morph or a shared look.
	local held = {}
	function DmorphHelper_SetUnitDisplay(guid, display)
		held[guid] = display ~= 0 and display or nil
	end
	DmorphHelper_ClearUnit = function()
		cleared = cleared + 1
		held, worn = {}, {}
	end
	local dummy = "0x00000000000000D4"
	M.Target.active[dummy] = { display = 77, name = "Dummy" }
	M.Target.Apply(dummy, 77)
	PV.cleaned, cleared = nil, 0
	for round = 1, 2 do
		table.insert(PV.GetRules(), { on = true, when = "always", who = "enemy", class = "ROGUE", items = { [5] = 2957 }, name = "mine" })
		for _ = 1, 8 do Mock.Tick(0.25) end
		check(worn[bert] and worn[bert][5] == 2957 and held[dummy] == 77, "round " .. round .. ": the rule dresses Bert, the target morph is on")
		PV.DeleteRule(1)
		check(not (worn[bert] and worn[bert][5]) and held[dummy] == 77 and cleared == 1, "the rule goes, the target morph stays (" .. cleared .. ")")
	end
	M.Target.active[dummy] = nil
	DmorphHelper_SetUnitDisplay = nil
	PV.CanRun = savedCanRun

	-- One player, four tokens: party, target, mouseover and in view.
	local eve = "0x00000000000000E5"
	local unit = { name = "Eve", guid = eve, friendly = true, display = 51 }
	Mock.units.near1, Mock.units.near2 = nil, nil
	Mock.party = 1
	Mock.units.party1, Mock.units.target, Mock.units.mouseover = unit, unit, unit
	function DmorphHelper_GetPlayers()
		return eve
	end
	Mock.Fire("PARTY_MEMBERS_CHANGED")
	hearAddon("Eve", "L 3HR 0 a2A3 " .. eve, "PARTY")
	Mock.Tick(0.5)
	check(morphOf(eve).display == 4527, "a party member's look goes on")
	local looks, info = 0, UnitDisplayInfo
	UnitDisplayInfo = function(token)
		if token ~= "player" then looks = looks + 1 end
		return info(token)
	end
	for _ = 1, 5 do Mock.Tick(0.2) end
	check(looks >= 4 and looks <= 6, "five scans look at them five times, whatever tokens they have (" .. looks .. ")")
	-- Out of view and back: the look goes straight on again.
	unit.far = true
	Mock.Tick(0.2)
	Mock.Tick(0.2)
	vh.others[eve].display = nil
	unit.far = nil
	Mock.Tick(0.2)
	check(morphOf(eve).display == 4527, "back in view, their look is back on the next scan")
	UnitDisplayInfo = info
	-- Names and lists: asked together, and only taken apart when it changed.
	local guids, count = M.PlayersInView()
	check(count == 1 and guids[1] == eve and guids == M.PlayersInView(), "the players in view are one list for everyone who asks")
	Mock.party = 0
	Mock.units.party1, Mock.units.target, Mock.units.mouseover = nil, nil, nil
	DmorphHelper_GetPlayers = nil
	check(M.PlayersInView() == nil, "and nothing without the helper's list")
	Mock.superWoW = savedSuper

	-- Your buffs: read when they change, not ten times a second.
	M.SetMount(14334)
	Mock.buffs = { "Interface\\Icons\\Spell_Holy_WordFortitude" }
	for _ = 1, 10 do Mock.Tick(0.1) end
	local reads, buff = 0, UnitBuff
	UnitBuff = function(who, i)
		if who == "player" then reads = reads + 1 end
		return buff(who, i)
	end
	for _ = 1, 20 do Mock.Tick(0.1) end
	check(reads <= 6, "two quiet seconds on foot read them at most three times (" .. reads .. " calls)")
	mountUp(10671)
	check(vh.mount == 14334, "the mount skin still goes on at once")
	dismount()
	check(vh.mount == nil, "and off at once")
	M.SetMount(0)

	-- Triggers: one reading of your buffs a check, however many triggers ask.
	slash("outfit save Speedy")
	local list = T.GetTriggers and T.GetTriggers() or nil
	if list then
		T.SetTriggersOn(true)
		for i = 1, 4 do
			table.insert(list, { on = true, when = "buff", spell = "Nothing " .. i, outfit = "Speedy", what = "all", back = true })
		end
		for _ = 1, 10 do Mock.Tick(0.1) end
		reads = 0
		T.Check()
		check(reads <= 2, "four buff triggers read your one buff once (" .. reads .. " calls)")
		while list[1] do
			table.remove(list)
		end
	end
	slash("outfit delete Speedy")
	UnitBuff = buff
	Mock.buffs = nil

	-- Your face and rules as the others get them: the texts change with what they are made from.
	local own = { on = true, when = "always", who = "friend", items = { [5] = 2955 }, name = "r" }
	table.insert(PV.GetRules(), own)
	Mock.party = 1
	Mock.units.party1 = { name = "Eve", guid = eve, friendly = true, display = 51 }
	Mock.Fire("PARTY_MEMBERS_CHANGED")
	for _ = 1, 40 do Mock.Tick(0.25) end
	quiet()
	own.items[5] = 2956 -- edited in place, as the PvP page does
	for _ = 1, 20 do Mock.Tick(0.25) end
	local sent1 = addonSays("DMO2", "PARTY") or addonSays("L ", "PARTY")
	check(sent1, "a rule edited in place is noticed and told")
	quiet()
	for _ = 1, 20 do Mock.Tick(0.25) end
	check(not addonSays("L ", "PARTY"), "and told once")
	table.remove(PV.GetRules())
	Mock.party = 0
	Mock.units.party1 = nil

	Mock.portedData, Mock.portedItems, Mock.portedSets, Mock.portedRaces = savedData, savedItems, savedSets, savedRaces
	DmorphHelper_SetVirtualItems = nil
	removeHelper()
end)()

print(format("%d checks, %d failures", checks, failures))
if failures > 0 then
	os.exit(1)
end
