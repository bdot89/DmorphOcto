-- DMorph PvP: morph triggers on other players, enemies included (user, 14 Dec 2026:
-- "pala with bubble cd turns into a priest T1 with Benediction" / "we need to be able to
-- change enemy skins").
--
-- A rule says: WHEN a spell is cast / is on cooldown / is an aura on someone, WHO (enemies,
-- friends or anyone, optionally one class), wear THIS look (items per slot, or a saved
-- outfit's items) for as long as it lasts. Everything is only on your own screen: each DMorph
-- user works it out from what their own client sees, so nothing is sent and there is no delay.
--
-- How it sees: SuperWoW's UNIT_CASTEVENT (caster GUID, target GUID, kind, spell ID) for casts
-- and cooldowns; SuperWoW's UnitBuff/UnitDebuff (spell ID after texture and count) on GUIDs for
-- auras. Cooldown lengths: OctoBG's cooldown engine when it is loaded (it learns talents and
-- resets: OctoBG.CD.cache[guid][spell name].endTime), else the rule's own seconds.
-- How it shows: DmorphHelper v34's DmorphHelper_SetUnitItem (any other player, held per GUID
-- against the server, one-slot redraws). Only gear changes, never models or size: a model's
-- size is its click box in this client.
--
-- Changes are worked out in OnUpdate, never inside an event handler (crash #132 at 004C7F1B:
-- slot redraws during a loading screen). A look stays HOLD seconds after its trigger ends, so
-- an aura that drops and comes straight back doesn't flicker.

local M = DmorphOcto
local PV = { active = {}, shown = {}, seen = {}, endsAt = {} }
M.PvP = PV

local TICK = 0.2
local HOLD = 0.3
local AURA_SCAN = 0.5
local SEEN_FORGET = 60
local NEED_HELPER = 35
-- Players redrawn in one frame at most (10 paladins bubbling at once = 90 slots); the rest
-- follow on the next frames, so a crowd changes within a few frames without a hitch.
local WEAR_PER_FRAME = 3
local OCTOBG_SCAN = 1

local LOOK_KEYS = { "l1", "l2", "l3", "l4", "l5" } -- skin, face, hair style, hair colour, beard in a look
-- Your group's unit tokens: the party's four, then the raid's.
local GROUP_TOKENS = {}
for i = 1, 44 do
	GROUP_TOKENS[i] = i <= 4 and ("party" .. i) or ("raid" .. (i - 4))
end
-- Visible gear slots a look may hold.
local SLOTS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 15, 16, 17, 18, 19 }
-- Shows nothing in a slot on another player (the helper's 0 means "their own"): the Hearthstone has no
-- model, so it draws nothing in any slot.
PV.EMPTY_ITEM = 6948

PV.WHEN = {
	{ key = "cd", text = "On cooldown", info = "From their cast until the spell is ready again." },
	{ key = "aura", text = "While active", info = "While the buff or debuff is on them." },
	{ key = "always", text = "Always", info = "All the time, whenever DMorph sees them." },
	{ key = "cast", text = "After a cast", info = "For a number of seconds after they cast it." },
}
PV.WHO = {
	{ key = "enemy", text = "Enemies" },
	{ key = "friend", text = "Friends" },
	{ key = "any", text = "Everyone" },
}
PV.CLASSES = { "PALADIN", "PRIEST", "WARRIOR", "ROGUE", "MAGE", "WARLOCK", "HUNTER", "DRUID", "SHAMAN" }

-- The first preset is emp's idea: a paladin whose bubble is on cooldown is a priest in T1.
PV.PRESETS = {
	{
		name = "Bubbled pally = priest", on = true, when = "cd", spell = "Divine Shield", ids = { 642, 1020 },
		who = "enemy", class = "PALADIN", seconds = 300,
		items = { [1] = 16813, [3] = 16816, [5] = 16815, [6] = 16817, [7] = 16814, [8] = 16811, [9] = 16819,
			[10] = 16812, [16] = 18608 },
		note = "Priest T1 + Benediction",
		preset = "bubble", lookName = "Priest T1 + Benediction",
	},
}

-- Settings ---------------------------------------------------------------------------

local function Settings()
	local account = M.GetAccount()
	local s = account.pvp
	if type(s) ~= "table" then
		s = { rules = {} }
		for i = 1, table.getn(PV.PRESETS) do
			table.insert(s.rules, PV.CopyRule(PV.PRESETS[i]))
		end
		account.pvp = s
	end
	if type(s.rules) ~= "table" then
		s.rules = {}
	end
	-- Once: every rule gets the sentence name (14 Dec 2026).
	if not s.sentenceNames and PV.AutoName then
		s.sentenceNames = true
		for i = 1, table.getn(s.rules) do
			PV.AutoName(s.rules[i])
		end
	end
	return s
end

function PV.CopyRule(rule)
	local copy = {}
	for k, v in pairs(rule) do
		if type(v) == "table" then
			local t = {}
			for k2, v2 in pairs(v) do
				t[k2] = v2
			end
			copy[k] = t
		else
			copy[k] = v
		end
	end
	return copy
end

function PV.GetRules()
	return Settings().rules
end

-- (4.1.0) Rules other DMorph users share (user: "ALL RUN ALL SHARE IF CHOSEN"): sender name -> rules, set by
-- Share.lua. The engine runs your own rules first, then theirs (same indexes for yours); the window only shows yours.
PV.sharedRules = {}

-- Who wears what is noted by a rule's place in the list: when the list changes, the notes follow the rules
-- themselves. What a rule that is gone put on comes off on the next pass (PV.Update), everyone else keeps theirs.
local function Follow(old, new)
	local place = {}
	for i = 1, table.getn(new) do
		place[new[i]] = i
	end
	for guid, list in pairs(PV.active) do
		local moved = {}
		for index, ends in pairs(list) do
			local to = old[index] and place[old[index]]
			if to then
				moved[to] = ends
			end
		end
		PV.active[guid] = moved
	end
	for i = 1, table.getn(PV.pending or {}) do
		local p = PV.pending[i]
		p.index = old[p.index] and place[old[p.index]] or 0
	end
	if PV.test then
		PV.test.index = old[PV.test.index] and place[old[PV.test.index]] or 0
	end
end

-- The joined list is kept while your own rules are the same ones (asked on every cast and several times a second).
function PV.EngineRules()
	local own = Settings().rules
	local all, n = PV.allRules, table.getn(own)
	if not next(PV.sharedRules) then
		return own
	end
	if all and PV.allOwn == n then
		local same = true
		for i = 1, n do
			if all[i] ~= own[i] then
				same = false
				break
			end
		end
		if same then
			return all
		end
	end
	local old = all
	all = {}
	for i = 1, n do
		all[i] = own[i]
	end
	for _, list in pairs(PV.sharedRules) do
		for i = 1, table.getn(list) do
			table.insert(all, list[i])
		end
	end
	PV.allRules, PV.allOwn = all, n
	if old then
		Follow(old, all)
	end
	return all
end

-- Shared rules of one player (nil: none). Only what their old rules put on comes off.
function PV.SetShared(name, list)
	if PV.sharedRules[name] == nil and list == nil then
		return
	end
	local old = PV.EngineRules()
	PV.sharedRules[name] = list
	PV.allRules = nil
	Follow(old, PV.EngineRules())
end

function PV.IsOn()
	return not Settings().off
end

function PV.SetOn(on)
	Settings().off = not on or nil
	if not on then
		PV.ClearAll()
	end
end

-- The Fun page (user, 14 Dec 2026: "change our whole raid to a model or of me or a dildo ... can change
-- friends mounts"): rules with fun = true, always on, own switch.
function PV.IsFunOn()
	return not Settings().funOff
end

function PV.SetFunOn(on)
	Settings().funOff = not on or nil
	if not on then
		PV.ClearAll()
	end
end

-- Whether a rule runs now: Fun rules follow the Fun switch, the rest the PvP switch.
function PV.Live(rule)
	if not rule or not rule.on then
		return false
	end
	if rule.fun then
		return not Settings().funOff
	end
	return not Settings().off
end

-- Whether the helper and SuperWoW can do it: ok, problem text.
function PV.CanRun()
	if not DmorphHelper_SetUnitDisplay then
		local running = M.GetHelperVersion()
		if running then
			return false, "PvP morphs need DmorphHelper v" .. NEED_HELPER .. " (v" .. running .. " is running): close "
				.. "the game and double-click \"Install DmorphHelper.bat\" in the DmorphOcto folder."
		end
		return false, "PvP morphs need DmorphHelper: close the game and double-click \"Install DmorphHelper.bat\" "
			.. "in the DmorphOcto folder."
	end
	if not SpellInfo then
		return false, "PvP morphs need SuperWoW: it tells DMorph who cast what (OctoLauncher's SuperWoW mod)."
	end
	return true
end

-- The PvP pack (user, 14 Dec 2026: "premade sets we can choose them to turn into", "allow models,
-- no super big ones"): looks a rule can pick from the Look menu. Sets are ItemSet.dbc IDs (their
-- pieces go in the slots they fit); models are small creature displays. Picked models outside
-- this list must pass PV.ModelFits.
PV.PACK = {
	{ group = "Tier 1", sets = {
		{ "Priest T1 (Prophecy)", 202, { [16] = 18608 } }, { "Paladin T1 (Lawbringer)", 208 },
		{ "Warrior T1 (Might)", 209 }, { "Rogue T1 (Nightslayer)", 204 }, { "Mage T1 (Arcanist)", 201 },
		{ "Warlock T1 (Felheart)", 203 }, { "Hunter T1 (Giantstalker)", 206 }, { "Druid T1 (Cenarion)", 205 },
		{ "Shaman T1 (Earthfury)", 207 },
	} },
	{ group = "Tier 2", sets = {
		{ "Priest T2 (Transcendence)", 211 }, { "Paladin T2 (Judgement)", 217 }, { "Warrior T2 (Wrath)", 218 },
		{ "Rogue T2 (Bloodfang)", 213 }, { "Mage T2 (Netherwind)", 210 }, { "Warlock T2 (Nemesis)", 212 },
		{ "Hunter T2 (Dragonstalker)", 215 }, { "Druid T2 (Stormrage)", 214 }, { "Shaman T2 (Ten Storms)", 216 },
	} },
	{ group = "Tier 3", sets = {
		{ "Priest T3 (Faith)", 525 }, { "Paladin T3 (Redemption)", 528 }, { "Warrior T3 (Dreadnaught)", 523 },
		{ "Rogue T3 (Bonescythe)", 524 }, { "Mage T3 (Frostfire)", 526 }, { "Warlock T3 (Plagueheart)", 529 },
		{ "Hunter T3 (Cryptstalker)", 530 }, { "Druid T3 (Dreamwalker)", 521 }, { "Shaman T3 (Earthshatterer)", 527 },
	} },
	{ group = "Models", models = {
		{ "Chicken", 304 }, { "Sheep", 856 }, { "Frog", 901 }, { "Squirrel", 134 }, { "Rabbit", 328 },
		{ "Rat", 1141 }, { "Cow", 1060 }, { "Cockroach", 2177 }, { "Murloc", 617 }, { "Kobold", 365 },
		{ "Leper Gnome", 6921 }, { "Skeleton", 158 }, { "Imp", 4449 }, { "Wisp", 10045 }, { "Panda Cub", 10990 },
		{ "Mini Diablo", 10992 }, { "Zergling", 10993 }, { "Mr. Bigglesworth", 16622 }, { "Hogger", 384 },
	} },
}

-- The novelty models (14 Dec 2026, user's "running living pink dildo"): our own toy-shaped meshes on a
-- kobold's skeleton, in the archive Data\patch-}.mpq (made by wowport novpack; only on PCs that
-- have it). Display = 990000 + shape*100 + (size - 1)*16 + colour.
PV.NOVELTY = {
	-- One model since 14 Dec 2026 (user: "get rid of the other dildos"): an imported print, full detail.
	shapes = { "Dildo" },
	sizes = { "Goblin", "Human", "Tauren" },
	colours = {
		{ "Hot Pink", 1, 0.25, 0.65 }, { "Bubblegum", 1, 0.62, 0.82 }, { "Red", 0.91, 0.14, 0.24 }, { "Orange", 1, 0.54, 0.12 },
		{ "Gold", 1, 0.79, 0.23 }, { "Lime", 0.49, 1, 0.23 }, { "Green", 0.12, 0.72, 0.35 }, { "Teal", 0.12, 0.82, 0.76 },
		{ "Sky Blue", 0.31, 0.76, 1 }, { "Blue", 0.18, 0.36, 1 }, { "Purple", 0.61, 0.3, 1 }, { "Violet", 0.78, 0.49, 1 },
		{ "White", 0.95, 0.95, 0.95 }, { "Black", 0.17, 0.17, 0.18 }, { "Silver", 0.72, 0.75, 0.8 }, { "Mint", 0.62, 0.96, 0.78 },
	},
}

function PV.NoveltyID(shape, size, colour)
	return 990000 + shape * 100 + (size - 1) * 16 + colour
end

-- shape, size, colour of a novelty display, or nil.
function PV.NoveltyParts(display)
	if type(display) ~= "number" or display < 990101 or display > 990000 + table.getn(PV.NOVELTY.shapes) * 100 + 48 then
		return nil
	end
	local shape = math.floor((display - 990000) / 100)
	local rest = display - 990000 - shape * 100 - 1
	local size, colour = math.floor(rest / 16) + 1, math.mod(rest, 16) + 1
	if shape < 1 or shape > table.getn(PV.NOVELTY.shapes) or size > 3 then
		return nil
	end
	return shape, size, colour
end

function PV.NoveltyName(display)
	local shape, size, colour = PV.NoveltyParts(display)
	if not shape then
		return nil
	end
	local N = PV.NOVELTY
	return N.colours[colour][1] .. " dildo, " .. N.sizes[size] .. " size"
end

-- Changes the shape, size or colour of a rule's novelty look (nil keeps that part). -> ok, message
function PV.SetNovelty(index, shape, size, colour)
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	local s0, z0, c0 = PV.NoveltyParts(rule.display)
	rule.display = PV.NoveltyID(shape or s0 or 1, size or z0 or 2, colour or c0 or 1)
	rule.outfit, rule.items = nil, {}
	rule.lookName = PV.NoveltyName(rule.display)
	PV.AutoName(rule)
	return true, "\"" .. rule.name .. "\"."
end

do
	local models = {}
	for s = 1, table.getn(PV.NOVELTY.shapes) do
		table.insert(models, { PV.NOVELTY.shapes[s], PV.NoveltyID(s, 2, 1) })
	end
	table.insert(PV.PACK, { group = "Dildo", models = models })
end

-- One-click looks on the PvP page (user, 14 Dec 2026: "preset models here we can choose"): group
-- and entry names in PV.PACK. "More ..." opens the whole menu.
PV.QUICK = {
	{ "Dildo", "Dildo", "Dildo" }, { "Chicken", "Models", "Chicken" }, { "Sheep", "Models", "Sheep" },
	{ "Frog", "Models", "Frog" }, { "Murloc", "Models", "Murloc" }, { "Skeleton", "Models", "Skeleton" },
	{ "Priest T1", "Tier 1", "Priest T1 (Prophecy)" },
}

-- Group and entry index of a pack look by names, or nil.
function PV.FindPack(groupName, entryName)
	for g = 1, table.getn(PV.PACK) do
		if PV.PACK[g].group == groupName then
			local list = PV.PACK[g].sets or PV.PACK[g].models
			for i = 1, table.getn(list) do
				if list[i][1] == entryName then
					return g, i
				end
			end
		end
	end
end

-- Puts a one-click look on a rule. A dildo keeps the colour and size it had. -> ok, message
function PV.UseQuick(index, k)
	local quick = PV.QUICK[k]
	if not quick then
		return false, "No such look."
	end
	if quick[2] == "Dildo" then
		return PV.SetNovelty(index, 1, nil, nil)
	end
	local g, i = PV.FindPack(quick[2], quick[3])
	if not g then
		return false, quick[1] .. " isn't in the pack."
	end
	return PV.UsePack(index, g, i)
end

-- Models up to about a tauren's size (model units, from Data/ModelFrames.lua): bigger ones would
-- be a bigger click box. Pack models are always allowed.
local MODEL_MAX = 3.2
function PV.ModelFits(display)
	if PV.NoveltyParts(display) then
		return true
	end
	for g = 1, table.getn(PV.PACK) do
		local models = PV.PACK[g].models
		for i = 1, table.getn(models or {}) do
			if models[i][2] == display then
				return true
			end
		end
	end
	local _, _, _, _, _, _, _, height, width = M.GetModelFrame(display)
	if not height then
		return false, "DMorph doesn't know how big model " .. display .. " is, so it can't be used on players."
	end
	if height > MODEL_MAX or width > MODEL_MAX then
		return false, M.DescribeDisplay(display) .. " is too big for PvP looks (its size is its click box)."
	end
	return true
end

-- A set's pieces in the slots they fit: { [slot] = itemID }, nil if the set is unknown.
function PV.SetItems(setID)
	local catalog = M.GetSetCatalog()
	local index = catalog.byID and catalog.byID[setID]
	local pieces = index and catalog.pieces[index]
	if not pieces then
		return nil
	end
	local items = {}
	for i = 1, table.getn(pieces) do
		local slots = M.GetItemSlots(pieces[i])
		for k = 1, table.getn(slots or {}) do
			if not items[slots[k]] then
				items[slots[k]] = pieces[i]
				break
			end
		end
	end
	return items
end

-- Puts a pack entry on a rule (group index, entry index). -> ok, message
function PV.UsePack(index, g, i)
	local rule = Settings().rules[index]
	local group = PV.PACK[g]
	if not rule or not group then
		return false, "Pick a rule first."
	end
	if group.models then
		local entry = group.models[i]
		-- A dildo on a rule that already has one keeps its colour and size.
		local shape = PV.NoveltyParts(entry[2])
		if shape and PV.NoveltyParts(rule.display) then
			return PV.SetNovelty(index, shape, nil, nil)
		end
		rule.display, rule.outfit, rule.items = entry[2], nil, {}
		rule.lookName = PV.NoveltyName(entry[2]) or entry[1]
		PV.AutoName(rule)
		return true, "\"" .. (rule.name or "?") .. "\" turns them into: " .. entry[1] .. "."
	end
	local entry = group.sets[i]
	local items = PV.SetItems(entry[2])
	if not items then
		return false, "This set isn't in your game's item sets."
	end
	for slot, id in pairs(entry[3] or {}) do
		items[slot] = id
	end
	rule.items, rule.outfit, rule.display = items, nil, nil
	rule.lookName = entry[1]
	PV.AutoName(rule)
	return true, "\"" .. (rule.name or "?") .. "\" now wears " .. entry[1] .. "."
end

-- A model typed by display ID (0 or nil = none). -> ok, message
function PV.SetRuleModel(index, display)
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	if not display or display == 0 then
		rule.display = nil
		return true, "No model: the rule shows gear only."
	end
	local ok, problem = PV.ModelFits(display)
	if not ok then
		return false, problem
	end
	rule.display, rule.lookName = display, nil
	PV.AutoName(rule)
	return true, "\"" .. (rule.name or "?") .. "\" turns them into " .. M.DescribeDisplay(display) .. "."
end

-- The items a rule puts on: { [slot] = itemID }.
function PV.RuleItems(rule)
	if rule.outfit then
		local outfit = M.GetOutfit(rule.outfit)
		return outfit and outfit.items or {}
	end
	return rule.items or {}
end

-- The whole look in one table: [slot] = itemID, and [0] = the model (none: their own).
-- look: a table to fill instead of a new one.
function PV.RuleLook(rule, look)
	if rule.lookName == "me" then
		rule = PV.MeLook(GetTime())
	end
	look = look or {}
	for key in pairs(look) do
		look[key] = nil
	end
	for slot, id in pairs(PV.RuleItems(rule)) do
		if type(id) == "number" and id > 0 then
			look[slot] = id
		end
	end
	-- Fun rules take any model (the size rule is for PvP click boxes).
	if rule.display and (rule.fun or PV.ModelFits(rule.display)) then
		look[0] = rule.display
	end
	-- "Me": your race, gender, skin, face and hair too.
	local me = (rule.lookName == "me" or rule.shared) and rule.me -- (a shared rule carries the sender's "Me")
	if me and me.race then
		look.race, look.gender = me.race, me.gender
		for k = 1, 5 do
			look[LOOK_KEYS[k]] = me.look and me.look[k]
		end
	end
	return look
end

function PV.DescribeRule(rule)
	local when = rule.when
	for i = 1, table.getn(PV.WHEN) do
		if PV.WHEN[i].key == rule.when then
			when = PV.WHEN[i].text
		end
	end
	local who = rule.who
	for i = 1, table.getn(PV.WHO) do
		if PV.WHO[i].key == rule.who then
			who = PV.WHO[i].text
		end
	end
	local class = rule.class and (string.sub(rule.class, 1, 1) .. strlower(string.sub(rule.class, 2))) or "any class"
	local count = 0
	for _ in pairs(PV.RuleItems(rule)) do
		count = count + 1
	end
	local look = count .. " piece" .. (count == 1 and "" or "s")
	if rule.display then
		look = M.DescribeDisplay(rule.display)
	end
	return (rule.spell or "?") .. ": " .. strlower(when) .. ", " .. strlower(who) .. ", " .. class .. ", " .. look
end

-- Matching ---------------------------------------------------------------------------

local spellNames = {} -- spell ID -> lower-case name (SpellInfo is SuperWoW's)
local function SpellName(id)
	local name = spellNames[id]
	if name == nil then
		name = false
		if SpellInfo then
			local ok, n = pcall(SpellInfo, id)
			if ok and n then
				name = strlower(n)
			end
		end
		spellNames[id] = name
	end
	return name
end

local function SpellMatches(rule, id)
	if rule.ids then
		for i = 1, table.getn(rule.ids) do
			if rule.ids[i] == id then
				return true
			end
		end
	end
	if not rule.spell then
		return false
	end
	if tonumber(rule.spell) == id then
		return true
	end
	return SpellName(id) == strlower(rule.spell)
end

local function WhoMatches(rule, guid)
	if not UnitIsPlayer(guid) or UnitIsUnit(guid, "player") then
		return false
	end
	-- Players by name: only they count, whatever their class or side.
	if rule.players and table.getn(rule.players) > 0 then
		local name = strlower(UnitName(guid) or "")
		for i = 1, table.getn(rule.players) do
			if strlower(rule.players[i]) == name then
				return true
			end
		end
		return false
	end
	if rule.who == "group" and not (PV.group and PV.group[guid]) then
		return false
	end
	if rule.who == "enemy" and not UnitCanAttack("player", guid) then
		return false
	end
	if rule.who == "friend" and UnitCanAttack("player", guid) then
		return false
	end
	if rule.class then
		local _, class = UnitClass(guid)
		if class ~= rule.class then
			return false
		end
	end
	return true
end

local function Activate(guid, index, ends)
	PV.active[guid] = PV.active[guid] or {}
	local old = PV.active[guid][index]
	if not old or old < ends then
		PV.active[guid][index] = ends
	end
end

-- Events (only notes here; OnUpdate does the work) -----------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("UNIT_CASTEVENT")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:SetScript("OnEvent", function()
	if not PV.IsOn() and not PV.IsFunOn() then
		return
	end
	local now = GetTime()
	if event == "UNIT_CASTEVENT" then
		local caster, kind, id = arg1, arg3, arg4
		if kind ~= "CAST" or type(caster) ~= "string" then
			return
		end
		PV.seen[caster] = now
		local rules = PV.EngineRules()
		for i = 1, table.getn(rules) do
			local rule = rules[i]
			if PV.Live(rule) and rule.when ~= "aura" and SpellMatches(rule, id) then
				PV.pending = PV.pending or {}
				table.insert(PV.pending, { guid = caster, index = i, at = now })
			end
		end
	else
		local token = event == "PLAYER_TARGET_CHANGED" and "target" or "mouseover"
		local _, guid = UnitExists(token)
		if guid then
			PV.seen[guid] = now
		end
	end
end)

-- The cast notes, checked a frame later (OctoBG has seen the same cast by then).
local function TakePending(now)
	local list = PV.pending
	if not list then
		return
	end
	PV.pending = nil
	local rules = PV.EngineRules()
	for k = 1, table.getn(list) do
		local p = list[k]
		local rule = rules[p.index]
		if rule and UnitExists(p.guid) and WhoMatches(rule, p.guid) then
			local ends = p.at + (tonumber(rule.seconds) or 10)
			if rule.when == "cd" then
				local known = PV.OctoBGEnds(p.guid, p.index)
				if known then
					ends = known
				end
			end
			Activate(p.guid, p.index, ends)
		end
	end
end

-- OctoBG's cooldown engine, when loaded: its end time for this player's spell.
function PV.OctoBGEnds(guid, index)
	local rule = PV.EngineRules()[index]
	local cd = OctoBG and OctoBG.CD and OctoBG.CD.cache
	local mine = cd and rule and cd[guid]
	if not mine then
		return nil
	end
	for name, entry in pairs(mine) do
		if type(entry) == "table" and entry.endTime and (strlower(name) == strlower(rule.spell or "")
			or (entry.spellID and SpellMatches(rule, entry.spellID))) then
			return entry.endTime
		end
	end
end

-- Every OCTOBG_SCAN seconds: cooldowns OctoBG knows that we didn't see cast ourselves (a
-- teammate's OctoBG reported them, or they were cast before this rule was switched on), for
-- every player in sight. So all ten paladins in a battleground change, not only the ones
-- whose bubble you watched.
function PV.ScanOctoBG(now)
	local cache = OctoBG and OctoBG.CD and OctoBG.CD.cache
	if type(cache) ~= "table" then
		return
	end
	local rules = PV.EngineRules()
	for i = 1, table.getn(rules) do
		local rule = rules[i]
		if rule.on and rule.when == "cd" then
			local spell = strlower(rule.spell or "")
			for guid, spells in pairs(cache) do
				if type(spells) == "table" then
					for name, entry in pairs(spells) do
						if type(entry) == "table" and entry.endTime and entry.endTime > now
							and (strlower(name) == spell or (entry.spellID and SpellMatches(rule, entry.spellID)))
							and UnitExists(guid) and WhoMatches(rule, guid) then
							PV.seen[guid] = now
							Activate(guid, i, entry.endTime)
						end
					end
				end
			end
		end
	end
end

-- Auras: every AURA_SCAN seconds, each player seen lately, through SuperWoW's GUID tokens.
local auraIDs = {} -- filled afresh for each player
local function AuraIDs(guid)
	local ids = auraIDs
	for id in pairs(ids) do
		ids[id] = nil
	end
	for i = 1, 32 do
		local ok, texture, _, id = pcall(UnitBuff, guid, i)
		if not ok or not texture then
			break
		end
		if id then
			ids[id] = true
		end
	end
	for i = 1, 16 do
		local ok, texture, _, _, id = pcall(UnitDebuff, guid, i)
		if not ok or not texture then
			break
		end
		if id then
			ids[id] = true
		end
	end
	return ids
end

local function ScanAuras(now)
	local rules = PV.EngineRules()
	local any = false
	for i = 1, table.getn(rules) do
		if PV.Live(rules[i]) and (rules[i].when == "aura" or rules[i].when == "always") then
			any = true
		end
	end
	if not any then
		return
	end
	-- Your group counts as seen too (Always rules on a friend by name), and is the Fun page's "My group".
	PV.group = PV.group or {}
	for guid in pairs(PV.group) do
		PV.group[guid] = nil
	end
	for i = 1, 44 do
		local _, guid = UnitExists(GROUP_TOKENS[i])
		if guid then
			PV.seen[guid] = now
			PV.group[guid] = true
		end
	end
	-- (4.3.0) every player in view counts as seen (DmorphHelper v38), so Always rules and the roulette's
	-- "Everyone" reach players you never targeted.
	local guids, count
	if M.PlayersInView then
		guids, count = M.PlayersInView() -- (Share.lua: the list its own scan reads)
	end
	for i = 1, count or 0 do
		PV.seen[guids[i]] = now
	end
	for guid in pairs(PV.seen) do
		if UnitExists(guid) then
			local ids
			for i = 1, table.getn(rules) do
				local rule = rules[i]
				if PV.Live(rule) and rule.when == "always" and WhoMatches(rule, guid) then
					Activate(guid, i, now + AURA_SCAN + HOLD)
				end
				if PV.Live(rule) and rule.when == "aura" and WhoMatches(rule, guid) then
					ids = ids or AuraIDs(guid)
					for id in pairs(ids) do
						if SpellMatches(rule, id) then
							Activate(guid, i, now + AURA_SCAN + HOLD)
						end
					end
				end
			end
		end
	end
end

-- Showing ----------------------------------------------------------------------------

-- Whether two looks (slot -> item, 0 -> model) are the same.
local function SameLook(a, b)
	if not a or not b then
		return a == b
	end
	for slot, id in pairs(a) do
		if b[slot] ~= id then
			return false
		end
	end
	for slot, id in pairs(b) do
		if a[slot] ~= id then
			return false
		end
	end
	return true
end

-- A token the helper's friendly-only calls take for a GUID: their group token, target or mouseover,
-- else their name.
local function TokenFor(guid)
	for i = 1, 44 do
		local token = GROUP_TOKENS[i]
		local _, g = UnitExists(token)
		if g == guid then
			return token
		end
	end
	for _, token in ipairs({ "target", "mouseover" }) do
		local _, g = UnitExists(token)
		if g == guid then
			return token
		end
	end
	-- Anyone else by GUID (helper v36 takes "0x..."; user, 15 Dec 2026: "why is he not turning into UD like
	-- me"): the name only finds players the game has a unit token for.
	return guid
end

-- Race, gender, skin, face and hair ("Me" looks). The helper only lets these go on friendly players;
-- their own are read first and put back when the look comes off.
function PV.WearBody(guid, items, old)
	local want = items and items.race
	local had = old and old.race
	if not want and not had then
		return
	end
	if not (DmorphHelper_SetRace and DmorphHelper_SetLook and DmorphHelper_GetLook) then
		return
	end
	local token = TokenFor(guid)
	if not token then
		return
	end
	PV.realBody = PV.realBody or {}
	if want then
		if not PV.realBody[guid] then
			local okRace, race = pcall(DmorphHelper_GetRace, token)
			local look = { pcall(DmorphHelper_GetLook, token) }
			if not okRace or not look[1] then
				return false -- an enemy: the helper only changes friendly players' bodies
			end
			PV.realBody[guid] = { race = race, gender = (UnitSex(guid) or 2) == 3 and 1 or 0,
				look = { look[2], look[3], look[4], look[5], look[6] } }
			if DmorphHelper_GetNativeDisplay then
				local okNative, native = pcall(DmorphHelper_GetNativeDisplay, token)
				PV.realBody[guid].native = okNative and native or nil
			end
		end
		pcall(DmorphHelper_SetRace, token, want)
		if DmorphHelper_SetGender then
			pcall(DmorphHelper_SetGender, token, items.gender or 0)
		end
		if items.l1 then
			pcall(DmorphHelper_SetLook, token, items.l1, items.l2 or 0, items.l3 or 0, items.l4 or 0, items.l5 or 0)
		end
		-- The game only dresses a character model that is its native one (user, 15 Dec 2026: "armour not
		-- working": your body, their armour gone).
		if items[0] and DmorphHelper_SetNativeDisplay then
			pcall(DmorphHelper_SetNativeDisplay, token, items[0])
		end
	else
		local real = PV.realBody[guid]
		PV.realBody[guid] = nil
		if real then
			pcall(DmorphHelper_SetRace, token, real.race)
			if DmorphHelper_SetGender then
				pcall(DmorphHelper_SetGender, token, real.gender)
			end
			pcall(DmorphHelper_SetLook, token, real.look[1] or 0, real.look[2] or 0, real.look[3] or 0, real.look[4] or 0, real.look[5] or 0)
			if real.native and DmorphHelper_SetNativeDisplay then
				pcall(DmorphHelper_SetNativeDisplay, token, real.native)
			end
		end
	end
	if DmorphHelper_Rebuild then
		pcall(DmorphHelper_Rebuild, token)
	end
	return want and true or nil
end

local function Wear(guid, items)
	local old = PV.shown[guid]
	local okAll = true
	local bodyOk = PV.WearBody(guid, items, old)
	-- The model first (v35 helper), then the gear: gear on a creature model just waits unseen.
	local wantModel, hadModel = items and items[0] or 0, old and old[0] or 0
	-- "Me" on an enemy: their own body (the game wouldn't dress yours on them), wearing your gear.
	if items and items.race and not bodyOk then
		wantModel = 0
	end
	if wantModel ~= 0 and M.IsCrashModel(wantModel) then
		wantModel = 0 -- Data/CrashModels.lua: a model that crashes the game
	end
	if wantModel ~= hadModel and DmorphHelper_SetUnitDisplay then
		okAll = pcall(DmorphHelper_SetUnitDisplay, guid, wantModel) and okAll
	end
	for k = 1, table.getn(SLOTS) do
		local slot = SLOTS[k]
		local want = items and items[slot] or 0
		local had = old and old[slot] or 0
		if want ~= had then
			local ok = pcall(DmorphHelper_SetUnitItem, guid, slot, want)
			okAll = okAll and ok
		end
	end
	if items then
		local copy = {}
		for slot, id in pairs(items) do
			copy[slot] = id
		end
		PV.shown[guid] = copy
	else
		PV.shown[guid] = nil
	end
	return okAll
end

-- Everything PvP and Fun rules put on comes off; looks other parts put on players (sharing, target morphs) stay.
function PV.ClearAll()
	for guid in pairs(PV.shown) do
		Wear(guid, nil)
	end
	-- Friends wearing "Me" get their own race, gender and looks back.
	for guid in pairs(PV.realBody or {}) do
		PV.WearBody(guid, nil, { race = true })
	end
	if PV.rides and type(SetUnitMountDisplayID) == "function" then
		for guid in pairs(PV.rides) do
			pcall(SetUnitMountDisplayID, guid, nil)
		end
	end
	PV.rides = nil
	PV.active, PV.shown, PV.pending, PV.test = {}, {}, nil, nil
	-- Once after a /reload: looks from before it are still on and nobody here knows them. That takes everybody's
	-- off, so the other parts put theirs on again.
	if not PV.cleaned and DmorphHelper_ClearUnit then
		PV.cleaned = true
		pcall(DmorphHelper_ClearUnit)
		if M.ShowSharedAgain then
			M.ShowSharedAgain()
		end
		if M.Target and M.Target.ShowAgain then
			M.Target.ShowAgain()
		end
	end
end

-- Tries a rule's look on your target for 10 seconds. -> ok, message
function PV.TestOnTarget(index)
	local ok, problem = PV.CanRun()
	if not ok then
		return false, problem
	end
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	local _, guid = UnitExists("target")
	if not guid or not UnitIsPlayer("target") or UnitIsUnit("target", "player") then
		return false, "Target another player first (enemies work too)."
	end
	PV.seen[guid] = GetTime()
	PV.test = { guid = guid, index = index, ends = GetTime() + 10 }
	return true, "Showing \"" .. (rule.name or "?") .. "\" on " .. (UnitName("target") or "your target") .. " for 10 seconds."
end

local elapsed, auraWait, octoWait = 0, 0, 0
-- Whether CanRun passes; once it does, asked again only every 5 seconds.
local ready, readyAt = false, -10
local function Ready(now)
	if not ready or now - readyAt >= 5 then
		readyAt = now
		ready = PV.CanRun() and true or false
	end
	return ready
end
frame:SetScript("OnUpdate", function()
	elapsed = elapsed + arg1
	auraWait = auraWait + arg1
	octoWait = octoWait + arg1
	if elapsed < TICK and not PV.backlog then
		return
	end
	elapsed = 0
	local now = GetTime()
	if not (PV.IsOn() or PV.IsFunOn()) or not Ready(now) then
		return
	end
	TakePending(now)
	if auraWait >= AURA_SCAN then
		auraWait = 0
		ScanAuras(now)
	end
	if octoWait >= OCTOBG_SCAN then
		octoWait = 0
		PV.ScanOctoBG(now)
	end
	PV.Update(now)
end)

-- A rule's look for this pass: worked out once however many players wear it, in the same table every pass.
local looks, looksMade, pass = {}, {}, 0
local function LookOf(rules, index)
	if looksMade[index] ~= pass then
		looksMade[index] = pass
		looks[index] = PV.RuleLook(rules[index], looks[index])
	end
	return looks[index]
end

-- Which look each player should wear now; changed ones are redrawn.
local wantLooks, wantRides = {}, {} -- guid -> look / mount: filled afresh each pass
function PV.Update(now)
	local rules = PV.EngineRules()
	local want = wantLooks
	for guid in pairs(want) do
		want[guid] = nil
	end
	pass = pass + 1
	for guid, list in pairs(PV.active) do
		local best
		for index, ends in pairs(list) do
			if ends + HOLD < now or not PV.Live(rules[index]) then
				list[index] = nil
			elseif not best or index < best then
				best = index
			end
		end
		if best then
			want[guid] = LookOf(rules, best)
		else
			PV.active[guid] = nil
		end
	end
	local test = PV.test
	if test then
		if test.ends < now or not rules[test.index] then
			PV.test = nil
		else
			want[test.guid] = LookOf(rules, test.index)
		end
	end
	local budget = WEAR_PER_FRAME
	PV.backlog = nil
	for guid, items in pairs(want) do
		if not SameLook(PV.shown[guid], items) and UnitExists(guid) then
			if budget > 0 then
				Wear(guid, items)
				budget = budget - 1
			else
				PV.backlog = true
			end
		end
	end
	for guid in pairs(PV.shown) do
		if not want[guid] then
			if budget > 0 then
				Wear(guid, nil)
				budget = budget - 1
			else
				PV.backlog = true
			end
		end
	end
	PV.Ride()
	for guid, at in pairs(PV.seen) do
		if now - at > SEEN_FORGET and not UnitExists(guid) then
			PV.seen[guid] = nil
		end
	end
end

-- A player's buff pictures, and whether they still have the same ones: a change while riding = a dismount
-- (or a buff ending, which just re-checks on the next scan).
local function Buffs(guid)
	local list = {}
	for i = 1, 32 do
		list[i] = UnitBuff(guid, i)
		if not list[i] then
			break
		end
	end
	return list
end
local function SameBuffs(guid, list)
	for i = 1, 32 do
		local texture = UnitBuff(guid, i)
		if texture ~= list[i] then
			return false
		elseif not texture then
			break
		end
	end
	return true
end

-- Mount skins of Fun rules, through VanillaHelpers' SetUnitMountDisplayID (friendly players only:
-- it checks CanAssist). Its override keeps them on a mount even on foot, so it goes on only while
-- their mount field says riding and comes off when their buffs change.
function PV.Ride()
	if type(SetUnitMountDisplayID) ~= "function" or type(UnitDisplayInfo) ~= "function" then
		return
	end
	local rules = PV.EngineRules()
	PV.rides = PV.rides or {}
	local want = wantRides
	for guid in pairs(want) do
		want[guid] = nil
	end
	for guid, list in pairs(PV.active) do
		local best
		for index in pairs(list) do
			local rule = rules[index]
			if rule and rule.mount and PV.Live(rule) and (not best or index < best) then
				best = index
			end
		end
		if best then
			want[guid] = rules[best].mount
		end
	end
	for guid, ride in pairs(PV.rides) do
		if want[guid] ~= ride.mount or not UnitExists(guid) or not SameBuffs(guid, ride.buffs) then
			pcall(SetUnitMountDisplayID, guid, nil)
			PV.rides[guid] = nil
		end
	end
	for guid, mount in pairs(want) do
		if not PV.rides[guid] and UnitExists(guid) and not UnitCanAttack("player", guid) then
			local ok, _, _, field = pcall(UnitDisplayInfo, guid)
			if ok and type(field) == "number" and field > 0 and pcall(SetUnitMountDisplayID, guid, mount) then
				PV.rides[guid] = { mount = mount, buffs = Buffs(guid) }
			end
		end
	end
end

-- How many players wear a PvP look now.
function PV.CountShown()
	local n = 0
	for _ in pairs(PV.shown) do
		n = n + 1
	end
	return n
end

-- Editing (the PvP tab) --------------------------------------------------------------

-- A new rule, switched off until it has a spell. -> its index
function PV.NewRule()
	local rules = Settings().rules
	table.insert(rules, { name = "New rule", on = false, when = "cd", who = "enemy", seconds = 60, items = {} })
	PV.AutoName(rules[table.getn(rules)])
	return table.getn(rules)
end

function PV.DeleteRule(index)
	local rules = Settings().rules
	if rules[index] then
		table.remove(rules, index)
		-- Indexes moved: start over (looks come back on the next trigger).
		PV.ClearAll()
	end
end

-- Puts the presets back in (ones with the same name are left alone). -> how many added
function PV.AddPresets()
	local rules, added = Settings().rules, 0
	for i = 1, table.getn(PV.PRESETS) do
		local have = false
		for k = 1, table.getn(rules) do
			if rules[k].name == PV.PRESETS[i].name or (rules[k].preset and rules[k].preset == PV.PRESETS[i].preset) then
				have = true
			end
		end
		if not have then
			table.insert(rules, PV.CopyRule(PV.PRESETS[i]))
			added = added + 1
		end
	end
	return added
end

-- Your current look's items become the rule's look. -> ok, message
function PV.UseCurrentLook(index)
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	local items, count = {}, 0
	for slot, id in pairs(M.GetState().items or {}) do
		if type(id) == "number" and id > 0 then
			items[slot] = id
			count = count + 1
		end
	end
	if count == 0 then
		return false, "Your look has no item morphs: dress yourself up first (Items or Sets), then press this."
	end
	rule.items, rule.outfit, rule.display, rule.lookName = items, nil, nil, "my look"
	PV.AutoName(rule)
	return true, "\"" .. (rule.name or "?") .. "\" now wears your current look (" .. count .. " pieces)."
end

-- Fun page --------------------------------------------------------------------------------

-- A new Fun rule: your whole group, on at once. -> its index
function PV.NewFunRule()
	local rules = Settings().rules
	table.insert(rules, { fun = true, on = true, when = "always", who = "group", items = {} })
	local index = table.getn(rules)
	PV.AutoName(rules[index])
	return index
end

-- The indexes of the Fun rules (fun = true) or the PvP ones (fun = false).
function PV.RuleIndexes(fun)
	local list, rules = {}, Settings().rules
	for i = 1, table.getn(rules) do
		if (rules[i].fun and true or false) == fun then
			table.insert(list, i)
		end
	end
	return list
end

-- "Me": your whole look, your model or race morph too. -> ok, message
-- Your look right now, as a rule look: every slot, the body, race, gender, skin, face and hair.
-- -> items, display, me
function PV.CaptureMe()
	-- Every slot as it shows on you (user, 15 Dec 2026: "THEY SHOULD BE IDENTICAL ARMOUR AND LOOKS"):
	-- your morph piece, else your real gear, else nothing (PV.EMPTY_ITEM).
	local state = M.GetState()
	local items = {}
	for k = 1, table.getn(SLOTS) do
		local slot = SLOTS[k]
		local id = state.items and M.ShownItem(slot)
		if type(id) ~= "number" or id < 0 then
			local link = GetInventoryItemLink("player", slot)
			local _, _, real = strfind(link or "", "item:(%d+)")
			id = tonumber(real) or 0
		end
		items[slot] = id > 0 and id or PV.EMPTY_ITEM
	end
	-- The body as it shows on you now (a race or model morph too).
	local ok, display = pcall(UnitDisplayInfo, "player")
	display = ok and type(display) == "number" and display > 0 and display or state.display
	local me = {}
	if DmorphHelper_GetRace then
		local okRace, race = pcall(DmorphHelper_GetRace, "player")
		me.race = okRace and race or nil
	end
	me.gender = (UnitSex("player") or 2) == 3 and 1 or 0
	if DmorphHelper_GetLook then
		local look = { pcall(DmorphHelper_GetLook, "player") }
		if look[1] then
			me.look = { look[2], look[3], look[4], look[5], look[6] }
		end
	end
	return items, display, me
end

-- "Me" stays live: re-read at most once a second, so they change when you do.
function PV.MeLook(now)
	if not PV.meCache or now - PV.meCache.at >= 1 then
		local items, display, me = PV.CaptureMe()
		PV.meCache = { at = now, rule = { items = items, display = display, me = me, lookName = "me", fun = true } }
	end
	return PV.meCache.rule
end

function PV.UseMe(index)
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	local items, display, me = PV.CaptureMe()
	PV.meCache = nil
	rule.items, rule.outfit, rule.display, rule.lookName, rule.me = items, nil, display, "me", me
	PV.AutoName(rule)
	return true, "\"" .. (rule.name or "?") .. "\": they all look like you now."
end

-- A Fun rule's mount skin (nil = their own). -> ok, message
function PV.SetMount(index, display)
	local rule = Settings().rules[index]
	if not rule then
		return false, "Pick a rule first."
	end
	rule.mount = display
	PV.AutoName(rule)
	if not display then
		return true, "Their own mounts again."
	end
	return true, "Friendly players in this rule ride " .. (M.GetDisplayName(display) or ("mount " .. display)) .. " (enemies can't get mount skins)."
end

-- The simple editor (user, 14 Dec 2026: "class selector, add by name it should remember, choose
-- class and cooldown easy and a look") ---------------------------------------------------

-- The spells worth a rule, per class: name, cooldown in seconds (used when OctoBG isn't loaded),
-- and the usual When ("aura" for ones you see on them, else "cd").
PV.CLASS_SPELLS = {
	-- 18 = the most a list may hold (menu: 20 rows with the header and "Type another spell")
	PALADIN = { { "Divine Shield", 300, "cd" }, { "Lay on Hands", 3600, "cd" }, { "Blessing of Protection", 300, "cd" },
		{ "Divine Protection", 300, "cd" }, { "Hammer of Justice", 60, "cd" }, { "Blessing of Freedom", 20, "aura" },
		{ "Blessing of Sacrifice", 30, "cd" }, { "Divine Favor", 120, "cd" }, { "Repentance", 60, "cd" },
		{ "Holy Shock", 30, "cd" }, { "Judgement", 10, "cd" }, { "Hammer of Wrath", 6, "cd" }, { "Exorcism", 15, "cd" },
		{ "Consecration", 8, "cd" }, { "Holy Shield", 10, "cd" }, { "Holy Wrath", 60, "cd" },
		{ "Divine Intervention", 3600, "cd" }, { "Forbearance", 60, "aura" } },
	PRIEST = { { "Mind Blast", 8, "cd" }, { "Psychic Scream", 30, "cd" }, { "Power Word: Shield", 4, "aura" }, { "Fear Ward", 30, "cd" },
		{ "Inner Focus", 180, "cd" }, { "Power Infusion", 180, "cd" }, { "Silence", 45, "cd" },
		{ "Desperate Prayer", 600, "cd" }, { "Shadowform", 0, "aura" } },
	WARRIOR = { { "Pummel", 10, "cd" }, { "Shield Bash", 12, "cd" }, { "Mortal Strike", 6, "cd" }, { "Overpower", 5, "cd" }, { "Charge", 15, "cd" }, { "Shield Wall", 1800, "cd" }, { "Recklessness", 1800, "cd" }, { "Retaliation", 1800, "cd" },
		{ "Intercept", 30, "cd" }, { "Intimidating Shout", 180, "cd" }, { "Death Wish", 180, "cd" },
		{ "Berserker Rage", 30, "cd" }, { "Sweeping Strikes", 30, "cd" } },
	ROGUE = { { "Gouge", 10, "cd" }, { "Kidney Shot", 20, "cd" }, { "Vanish", 300, "cd" }, { "Evasion", 300, "cd" }, { "Blind", 300, "cd" }, { "Sprint", 300, "cd" },
		{ "Kick", 10, "cd" }, { "Preparation", 600, "cd" }, { "Adrenaline Rush", 300, "cd" }, { "Cold Blood", 180, "cd" } },
	MAGE = { { "Fire Blast", 8, "cd" }, { "Cone of Cold", 10, "cd" }, { "Ice Barrier", 30, "cd" }, { "Ice Block", 300, "cd" }, { "Blink", 15, "cd" }, { "Counterspell", 30, "cd" }, { "Cold Snap", 600, "cd" },
		{ "Frost Nova", 25, "cd" }, { "Evocation", 480, "cd" }, { "Combustion", 180, "cd" }, { "Presence of Mind", 180, "cd" } },
	WARLOCK = { { "Conflagrate", 10, "cd" }, { "Death Coil", 120, "cd" }, { "Howl of Terror", 40, "cd" }, { "Spell Lock", 24, "cd" },
		{ "Shadowburn", 15, "cd" }, { "Amplify Curse", 180, "cd" }, { "Fel Domination", 900, "cd" },
		{ "Shadow Ward", 30, "cd" }, { "Soul Link", 0, "aura" } },
	HUNTER = { { "Aimed Shot", 6, "cd" }, { "Arcane Shot", 6, "cd" }, { "Concussive Shot", 12, "cd" }, { "Wyvern Sting", 120, "cd" }, { "Deterrence", 300, "cd" }, { "Feign Death", 30, "cd" }, { "Scatter Shot", 30, "cd" },
		{ "Freezing Trap", 15, "cd" }, { "Rapid Fire", 300, "cd" }, { "Bestial Wrath", 120, "cd" },
		{ "Intimidation", 60, "cd" }, { "Aspect of the Cheetah", 0, "aura" } },
	DRUID = { { "Feral Charge", 15, "cd" }, { "Nature's Grasp", 60, "cd" }, { "Hurricane", 60, "cd" }, { "Barkskin", 60, "cd" }, { "Innervate", 360, "cd" }, { "Nature's Swiftness", 180, "cd" },
		{ "Bash", 60, "cd" }, { "Frenzied Regeneration", 180, "cd" }, { "Dash", 300, "cd" },
		{ "Travel Form", 0, "aura" }, { "Cat Form", 0, "aura" } },
	SHAMAN = { { "Earth Shock", 6, "cd" }, { "Frost Shock", 6, "cd" }, { "Flame Shock", 6, "cd" }, { "Grounding Totem", 15, "cd" }, { "Nature's Swiftness", 180, "cd" }, { "Mana Tide Totem", 300, "cd" },
		{ "Elemental Mastery", 180, "cd" }, { "Stormstrike", 20, "cd" }, { "Earthbind Totem", 15, "cd" },
		{ "Ghost Wolf", 0, "aura" }, { "Reincarnation", 3600, "cd" } },
}

function PV.ClassText(class)
	return class and (strsub(class, 1, 1) .. strlower(strsub(class, 2))) or "Anyone"
end

-- What a rule turns them into, short.
function PV.LookName(rule)
	if rule.lookName then
		return rule.lookName
	end
	if rule.display then
		return M.GetDisplayName(rule.display) or ("model " .. rule.display)
	end
	if rule.outfit then
		return rule.outfit
	end
	if rule.note and strlen(rule.note) <= 30 then
		return rule.note
	end
	local count = 0
	for _ in pairs(PV.RuleItems(rule)) do
		count = count + 1
	end
	return count > 0 and (count .. " pieces") or nil
end

-- The rule's name from what it does, unless one was typed (rule.ownName).
-- Who a rule is for, short: "Goober", "Goober +2", "Enemy Paladin", "Any player".
function PV.WhoText(rule)
	local class = rule.class and PV.ClassText(rule.class)
	if rule.players and table.getn(rule.players) > 0 then
		local n = table.getn(rule.players)
		return rule.players[1] .. (n > 1 and (" +" .. (n - 1)) or "") .. (class and (" " .. class) or "")
	end
	if rule.who == "group" and not class then
		return "My group"
	end
	local side = rule.who == "enemy" and "Enemy" or rule.who == "friend" and "Friendly" or rule.who == "group" and "My group's" or nil
	if class then
		return side and (side .. " " .. class) or class
	end
	return side and (side .. " player") or "Any player"
end

-- When, as words: "when Divine Shield on cooldown", "while Ice Block is up", "always".
function PV.WhenText(rule)
	local spell = rule.spell or "?"
	if rule.when == "always" then
		return "always"
	elseif rule.when == "aura" then
		return "while " .. spell .. " is up"
	elseif rule.when == "cast" then
		return "after " .. spell
	end
	return "when " .. spell .. " on cooldown"
end

-- The rule as a sentence (user, 14 Dec 2026: "Goober Paladin = Dildo when bubble on cooldown").
function PV.AutoName(rule)
	if rule.ownName then
		return
	end
	local look = PV.LookName(rule) or "?"
	local _, _, short = strfind(look, "^(.- dildo), ")
	if rule.fun then
		local mount = rule.mount and (M.GetDisplayName(rule.mount) or ("mount " .. rule.mount))
		rule.name = PV.WhoText(rule) .. " = " .. (PV.LookName(rule) and (short or look) or "their own look")
			.. (mount and (", riding " .. mount) or "")
		return
	end
	rule.name = PV.WhoText(rule) .. " = " .. (short or look) .. " " .. PV.WhenText(rule)
end

local function Rule(index)
	local rule = Settings().rules[index]
	if not rule then
		return nil, "Pick a rule first."
	end
	return rule
end

-- Class: nil = any class. The spell is kept if that class has it.
function PV.SetClass(index, class)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	rule.class = class
	-- a spell from the old class's list goes with it ("Shaman ... Divine Shield"); a typed one stays
	local spell = strlower(rule.spell or "")
	if class and spell ~= "" then
		local ownList, otherList = false, false
		for listClass, spells in pairs(PV.CLASS_SPELLS) do
			for i = 1, table.getn(spells) do
				if strlower(spells[i][1]) == spell then
					if listClass == class then
						ownList = true
					else
						otherList = true
					end
				end
			end
		end
		if otherList and not ownList then
			rule.spell, rule.ids = nil, nil
		end
	end
	PV.AutoName(rule)
	return true
end

-- A spell from the class's list (or typed): its usual When and cooldown come with it.
function PV.SetSpell(index, spell, seconds, when)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	if not spell or spell == "" then
		return false, "Type a spell name."
	end
	rule.spell, rule.ids = spell, nil
	if seconds and seconds > 0 then
		rule.seconds = seconds
	end
	if when then
		rule.when = when
	elseif rule.when == "always" then
		rule.when = "cd"
	end
	rule.on = true
	PV.AutoName(rule)
	return true, "\"" .. rule.name .. "\" is on."
end

function PV.SetWhen(index, when)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	rule.when = when
	PV.AutoName(rule)
	return true
end

function PV.SetWho(index, who)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	rule.who = who
	return true
end

-- Players by name: the rule only counts them (any class, friend or enemy). Kept in the saved
-- rule, so they're remembered.
function PV.AddPlayer(index, name)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	name = name and string.gsub(name, "^%s*(.-)%s*$", "%1")
	if not name or name == "" then
		return false, "Type a player's name, or target them and press Add target."
	end
	name = strupper(strsub(name, 1, 1)) .. strlower(strsub(name, 2))
	rule.players = rule.players or {}
	for i = 1, table.getn(rule.players) do
		if strlower(rule.players[i]) == strlower(name) then
			return false, name .. " is already on this rule."
		end
	end
	table.insert(rule.players, name)
	PV.AutoName(rule)
	PV.ClearAll()
	return true, name .. " added: this rule now only counts the players on its list."
end

function PV.RemovePlayer(index, i)
	local rule, problem = Rule(index)
	if not rule then
		return false, problem
	end
	local name = rule.players and rule.players[i]
	if not name then
		return false, "Nobody there."
	end
	table.remove(rule.players, i)
	if table.getn(rule.players) == 0 then
		rule.players = nil
	end
	PV.AutoName(rule)
	PV.ClearAll()
	return true, name .. " taken off the rule."
end
