-- Party tricks and Triggers (15 Dec 2026).
--
-- Party tricks (Fun > Party tricks; user: "a random roll done with dmorph where it uses skins to
-- random a player going through them all making it fun to watch until it lands on one. Make more
-- ideas like this!!"): spins go through random looks on you, fast and then slower, and land on one;
-- shows (disco glows, wobble, time-lapse, weather party) run a few seconds and put things back.
--
-- Triggers (Loadouts > Triggers; user: "reactive macros, for example when a buff is on me or a proc
-- my load out changes or just weapon, should be easy as fuck to use"): when a buff or debuff is on
-- you, in combat or at low health, put on a loadout (or only its weapons); when it ends, go back.
-- Per character (DmorphOctoTriggers), since procs belong to a class.
--
-- Everything goes through the DmorphOcto.* functions, the same ones the window and chat use.

local M = DmorphOcto
local T = { listeners = {} }
M.Tricks = T

local function Changed()
	for i = 1, table.getn(T.listeners) do
		T.listeners[i]()
	end
end

function T.OnChange(fn)
	table.insert(T.listeners, fn)
end

local function Pick(list)
	return list[math.random(table.getn(list))]
end

-- Party tricks ------------------------------------------------------------------------

-- Spins: 24 picks, the wait growing from 0.06 s by 10% a pick (about 5 s), the last one stays.
-- 15 Dec: 24 models from 0.06 s apart, spammed, crashed the client (#132 at 007ABF90, a model read
-- before it had loaded): 16 models from 0.12 s apart (about 4 s, as before), and a running spin
-- ignores its own button.
local SPIN_STEPS, SPIN_START, SPIN_GROW = 16, 0.12, 1.1
-- (4.3.0, user: "we can choose how long the roulette goes for the speed is random so its TOTALLY RANDOM"):
-- a spin runs for the length picked (seconds), every beat a random wait. Never under 0.15 s: faster model
-- swaps crashed the client (above).
T.LENGTHS = { 5, 10, 20, 30, 60 }
T.BEAT_MIN, T.BEAT_MAX = 0.15, 0.8
function T.RandomBeat()
	return T.BEAT_MIN + math.random() * (T.BEAT_MAX - T.BEAT_MIN)
end

T.POOLS = { { "any", "Any creature" }, { "boss", "Bosses" }, { "rare", "Rares" } }

local function Account()
	if type(DmorphOctoAccount) ~= "table" then
		DmorphOctoAccount = {}
	end
	if type(DmorphOctoAccount.tricks) ~= "table" then
		DmorphOctoAccount.tricks = {}
	end
	return DmorphOctoAccount.tricks
end

function T.GetLength()
	local n = tonumber(Account().length)
	if n and n >= 1 and n <= 300 then
		return n
	end
	return 10
end

function T.SetLength(seconds)
	Account().length = tonumber(seconds)
	Changed()
end

function T.GetPool()
	return Account().pool or "any"
end

function T.SetPool(pool)
	Account().pool = pool
	T.poolCache = nil
	Changed()
end

function T.GetAnnounce()
	return Account().announce and true or false
end

function T.SetAnnounce(on)
	Account().announce = on and true or nil
	Changed()
end

-- The creatures a model spin picks from: catalogue indexes.
local function ModelPool()
	local pool = T.GetPool()
	if T.poolCache and T.poolCache.pool == pool then
		return T.poolCache
	end
	local catalog = M.GetCreatureCatalog()
	local result, count
	if pool == "any" then
		result, count = {}, catalog.count
		for i = 1, count do
			result[i] = i
		end
	else
		result, count = M.FilterCatalog(catalog, "", { tag = pool })
	end
	T.poolCache = { pool = pool, list = result, count = count, catalog = catalog }
	return T.poolCache
end

local function RandomModel()
	local p = ModelPool()
	if p.count == 0 then
		return nil
	end
	local i = p.list[math.random(p.count)]
	return p.catalog.ids[i], p.catalog.names[i]
end
T.RandomModel = RandomModel -- (4.4.0) TargetMorph.lua

function T.PoolName()
	local pool = T.GetPool()
	for i = 1, table.getn(T.POOLS) do
		if T.POOLS[i][1] == pool then
			return T.POOLS[i][2]
		end
	end
	return pool
end

local function MountPool()
	if not T.mountCache then
		local catalog = M.GetCreatureCatalog()
		local result, count = M.FilterCatalog(catalog, "", { tag = "mount" })
		T.mountCache = { list = result, count = count, catalog = catalog }
	end
	return T.mountCache
end

local function RandomGlow()
	local glows = M.GetGlows()
	if glows.count == 0 then
		return nil
	end
	local i = math.random(glows.count)
	return glows.enchant[i], glows.name[i]
end

local function NeedHelper()
	if M.HasHelper and M.HasHelper() then
		return true
	end
	return false, "This trick needs DmorphHelper: close the game and run \"Install DmorphHelper.bat\"."
end

local WOBBLE = { 1, 1.25, 1.5, 1.7, 1.5, 1.25, 1, 0.8, 0.6, 0.5, 0.6, 0.8 }
local WEATHER_SHOW = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 2, 0.5 }, { 1, 0.6 } }

-- Warglaive throw: Ported.lua's shot 70080 "Hungering Glaive" (7fx_demonhunter_warglaivesofthedeceiver_missile),
-- WotLK SpellMissileMotion 35 "Glaive" out and back.
T.GLAIVE_SHOT, T.GLAIVE_MODEL, T.GLAIVE_MOTION = 70080, "warglaivesofthedeceiver_missile", 35

-- Each trick: key, name, icon, what it does, kind "spin" (lands on its last pick) or "show"
-- (fixed beats, then finish puts things back). step(s) does one beat and returns what shows.
T.LIST = {
	{ key = "model", name = "Morph roulette", icon = "Interface\\Icons\\Spell_Nature_Polymorph", kind = "spin",
		info = "Spins through creatures and lands on one. Pick the pool: any, bosses or rares.",
		step = function()
			local id, name = RandomModel()
			if not id then
				return nil
			end
			M.SetDisplay(id)
			return name
		end },
	{ key = "race", name = "Race roulette", icon = "Interface\\Icons\\INV_Misc_Head_Human_01", kind = "spin",
		info = "Every race and gender, round and round.",
		step = function(s)
			local race, gender
			for try = 1, 5 do
				race, gender = math.random(table.getn(M.RACES)), math.random(2) - 1
				if race .. ":" .. gender ~= s.lastRace then
					break
				end
			end
			s.lastRace = race .. ":" .. gender
			M.SetRace(race, gender)
			return M.DescribeBody(race, gender)
		end },
	{ key = "outfit", name = "Loadout roulette", icon = "Interface\\Icons\\INV_Chest_Cloth_17", kind = "spin",
		info = "Can't choose? It picks one of your saved loadouts.",
		check = function()
			if table.getn(M.GetOutfitNames()) < 2 then
				return false, "Save at least two loadouts first (Loadouts tab)."
			end
			return true
		end,
		step = function(s)
			local names, name = M.GetOutfitNames(), nil
			for try = 1, 5 do
				name = Pick(names)
				if name ~= s.lastName then
					break
				end
			end
			s.lastName = name
			M.LoadOutfit(name)
			return name
		end },
	{ key = "set", name = "Set roulette", icon = "Interface\\Icons\\INV_Chest_Plate16", kind = "spin",
		info = "A random armour set from every expansion you have.",
		step = function()
			local catalog = M.GetSetCatalog()
			if catalog.count == 0 then
				return nil
			end
			local i = math.random(catalog.count)
			M.WearSet(i)
			return catalog.names[i]
		end },
	{ key = "mount", name = "Mount roulette", icon = "Interface\\Icons\\Ability_Mount_Kodo_01", kind = "spin",
		info = "A random mount skin. Shows while you ride.",
		step = function()
			local p = MountPool()
			if p.count == 0 then
				return nil
			end
			local i = p.list[math.random(p.count)]
			M.SetMountSkin(p.catalog.ids[i])
			return p.catalog.names[i]
		end },
	{ key = "face", name = "Face shuffle", icon = "Interface\\Icons\\Ability_Rogue_Disguise", kind = "spin", helper = true,
		info = "Your own race, new skin, face and hair every beat.",
		step = function()
			M.RandomOwnLook()
			return "A new face"
		end },
	{ key = "glow", name = "Glow roulette", icon = "Interface\\Icons\\INV_Misc_Gem_Variety_01", kind = "spin", helper = true,
		info = "Lands on a random weapon glow, both hands.",
		step = function()
			local enchant, name = RandomGlow()
			if not enchant then
				return nil
			end
			M.SetGlow(16, enchant)
			M.SetGlow(17, enchant)
			return name
		end },
	{ key = "chaos", name = "Chaos", icon = "Interface\\Icons\\INV_Misc_Bomb_04", kind = "spin",
		info = "Model, size and glow all at once. Good luck.",
		step = function()
			local id, name = RandomModel()
			if id then
				M.SetDisplay(id)
			end
			if M.HasHelper and M.HasHelper() then
				M.SetScale(0.5 + math.random(15) / 10)
				local enchant = RandomGlow()
				if enchant then
					M.SetGlow(16, enchant)
				end
			end
			return name
		end },
	{ key = "copy", name = "Copycat", icon = "Interface\\Icons\\INV_Misc_Eye_01", kind = "now",
		info = "Become whatever you have targeted: an NPC, a boss, a critter.",
		step = function()
			if not UnitExists("target") then
				return nil, "Target something first."
			end
			local ok, display = pcall(UnitDisplayInfo, "target")
			if not ok or not display or display == 0 then
				return nil, "Couldn't read your target's model."
			end
			M.SetDisplay(display)
			return UnitName("target") or "your target"
		end },
	-- (helper v43, 17 Dec 2026, untested in game) Illidan's glaive throw: your shots become a warglaive (the pack's Hungering Glaive, else the
	-- game's boomerang) flying WotLK's "Glaive" motion (spinning, curving out to the side) and coming back to you.
	-- Undo puts your own shot back; the motion stays on that missile model (/dmorph motion <model> off).
	{ key = "glaive", name = "Warglaive throw", icon = "Interface\\Icons\\INV_ThrowingAxe_01", kind = "now", helper = true,
		info = "Your ranged shots fly as a spinning warglaive that curves out and comes back to you, like Illidan's.",
		check = function()
			if not (M.CanSetMissileMotion and M.CanSetMissileMotion()) then
				return false, "This trick needs DmorphHelper v43: close the game and run \"Install DmorphHelper.bat\"."
			end
			if not (M.CanSetShot and M.CanSetShot()) then
				return false, "This trick needs DmorphHelper v18 or newer."
			end
			return true
		end,
		step = function()
			local shot, model = 3740, "missile_boomerang"
			local catalog = M.GetShotCatalog()
			for i = 1, catalog.count do
				if catalog.ids[i] == T.GLAIVE_SHOT then
					shot, model = T.GLAIVE_SHOT, T.GLAIVE_MODEL
				end
			end
			local ok, err = M.SetMissileMotion(model, T.GLAIVE_MOTION, T.GLAIVE_MOTION)
			if not ok then
				return nil, err
			end
			ok, err = M.SetShot(shot)
			if not ok then
				return nil, err
			end
			return shot == T.GLAIVE_SHOT and "Warglaive" or "Boomerang"
		end },
	-- (4.4.0) Your target becomes something: players, NPCs, enemies, bosses (TargetMorph.lua). The tile opens a
	-- menu (my look, random, a favourite, type a name); `.target` does it from a macro. Others with DMorph see it.
	{ key = "targetmorph", name = "Morph my target", icon = "Interface\\Icons\\Spell_Shadow_Charm", kind = "now", menu = true,
		info = "Your target becomes what you pick: your look, a favourite, any name.",
		step = function()
			local ok, message = M.Target.SetRandom()
			if not ok then
				return nil, message
			end
			return UnitName("target") or "your target"
		end },
	{ key = "targetspin", name = "Target roulette", icon = "Interface\\Icons\\INV_Misc_Dice_02", kind = "spin", other = true,
		info = "Spins your target (NPC, enemy, boss...) through the pool.",
		check = function()
			local ok, err = M.Target.Check()
			if ok == "self" then
				return false, "That's you: use Morph roulette (or target someone else)."
			end
			return ok, err
		end,
		start = function(s)
			s.guid, s.targetName = M.Target.TargetGuid(), UnitName("target")
		end,
		step = function(s)
			local id, name = RandomModel()
			if not id then
				return nil
			end
			M.Target.Apply(s.guid, id) -- only here while it spins; the landing is shared
			s.lastID = id
			return (s.targetName or "Target") .. ": " .. name
		end,
		finish = function(s)
			if s.lastID and s.guid and UnitExists("target") then
				local _, now = UnitExists("target")
				if now == s.guid then
					M.Target.Set(s.lastID)
					return
				end
			end
			if s.lastID and s.guid then
				M.Target.active[s.guid] = { display = s.lastID, name = s.targetName or "Your target" }
				if M.ShareTargetMorph then
					M.ShareTargetMorph(s.guid, s.lastID)
				end
			end
		end },
	{ key = "disco", name = "Disco glows", icon = "Interface\\Icons\\Spell_Holy_SealOfMight", kind = "show", helper = true,
		info = "10 seconds of flashing weapon glows, then yours again.", beats = 28, beat = 0.35,
		start = function(s)
			s.glows = { M.GetGlow(16), M.GetGlow(17) }
		end,
		step = function()
			local a, name = RandomGlow()
			local b = RandomGlow()
			if a then
				M.SetGlow(16, a)
				M.SetGlow(17, b or a)
			end
			return name
		end,
		finish = function(s)
			M.SetGlow(16, s.glows[1])
			M.SetGlow(17, s.glows[2])
		end },
	{ key = "wobble", name = "Wobble", icon = "Interface\\Icons\\INV_Gizmo_02", kind = "show", helper = true,
		info = "Grow, shrink, grow, shrink... then back to your size.", beats = 36, beat = 0.15,
		start = function(s)
			s.scale = M.GetScale()
		end,
		step = function(s)
			local size = WOBBLE[math.mod(s.step - 1, table.getn(WOBBLE)) + 1]
			M.SetScale(size)
			return "Size " .. size
		end,
		finish = function(s)
			M.SetScale(s.scale)
		end },
	{ key = "timelapse", name = "Time-lapse", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", kind = "show", helper = true,
		info = "A whole day and night in ten seconds.", beats = 48, beat = 0.2,
		start = function(s)
			s.time = M.GetTime()
		end,
		step = function(s)
			local minutes = math.mod(s.step * 30 + 360, 1440)
			M.SetTime(minutes)
			return M.DescribeTime and M.DescribeTime(minutes) or (math.floor(minutes / 60) .. ":00")
		end,
		finish = function(s)
			M.SetTime(s.time)
		end },
	{ key = "weather", name = "Weather party", icon = "Interface\\Icons\\Spell_Frost_IceStorm", kind = "show", helper = true,
		info = "Rain, snow, sandstorm, all in 12 seconds.", beats = 5, beat = 2.4,
		start = function(s)
			s.kind, s.intensity = M.GetWeather()
		end,
		step = function(s)
			local w = WEATHER_SHOW[s.step]
			M.SetWeather(w[1], w[2])
			return M.WEATHER_KINDS[w[1]]
		end,
		finish = function(s)
			if s.kind then
				M.SetWeather(s.kind, s.intensity)
			else
				M.SetWeather(nil)
			end
		end },
}
-- (4.1.0) Shared tricks (user: "ALL RUN ALL SHARE IF CHOSEN"): another DMorph user started a trick, and this PC
-- plays it on them (Share.lua, "T <key>"). One beat on another player: a table of what shows on them now
-- (display, items, mount, glows = { [16] = enchant, key }, scale), from this PC's own pools.
local function GlowPair(a, b)
	if not a then
		return nil
	end
	return { [16] = a, [17] = b or a, key = "16:" .. a .. ",17:" .. (b or a) }
end
T.REMOTE = {
	model = function()
		return { display = (RandomModel()) }
	end,
	race = function()
		local race = math.random(table.getn(M.RACES))
		return { display = M.RACES[race][math.random(2) == 1 and "male" or "female"] }
	end,
	mount = function()
		local p = MountPool()
		if p.count == 0 then
			return {}
		end
		return { mount = p.catalog.ids[p.list[math.random(p.count)]] }
	end,
	glow = function()
		local a = RandomGlow()
		return { glows = GlowPair(a) }
	end,
	disco = function()
		local a = RandomGlow()
		return { glows = GlowPair(a, (RandomGlow())) }
	end,
	chaos = function()
		local a = RandomGlow()
		return { display = (RandomModel()), scale = 0.5 + math.random(15) / 10, glows = GlowPair(a) }
	end,
	wobble = function(step)
		return { scale = WOBBLE[math.mod(step - 1, table.getn(WOBBLE)) + 1] }
	end,
}
-- The beats of a trick: count, first wait, growth per beat (spins slow down; shows keep time).
function T.Beats(key)
	local trick = T.BY_KEY and T.BY_KEY[key]
	if not trick or trick.kind == "now" then
		return nil
	end
	if trick.kind == "spin" then
		return SPIN_STEPS, SPIN_START, SPIN_GROW, trick
	end
	return trick.beats, trick.beat, 1, trick
end

T.BY_KEY = {}
for i = 1, table.getn(T.LIST) do
	T.BY_KEY[T.LIST[i].key] = T.LIST[i]
end

-- Group spins (user, 15 Dec 2026: "can our roulette be raid and party only also?"). Other players
-- only change through the Fun engine (PvP.lua: DmorphHelper + SuperWoW, friendly players), so a
-- group spin makes one Fun rule per member (by name, marked trick = true) and re-rolls it every beat.
-- They stay after the landing until Undo, the next group spin, or T.GROUP_KEEP seconds later; never past a login or
-- /reload (25 Dec 2026: an old spin was saved, shared, and made a guild mate a wraith for everyone, days later).
-- (4.3.0, user: "add in roulette to Everyone option no group needed!") Everyone = you and every player in
-- view (DmorphHelper v38's list), each with a pick of their own.
T.WHO = { { "me", "Me" }, { "group", "My group" }, { "both", "Me + group" }, { "everyone", "Everyone" } }

local function RandomSetItems()
	local catalog = M.GetSetCatalog()
	if catalog.count == 0 then
		return nil
	end
	local i = math.random(catalog.count)
	local items = {}
	local pieces = catalog.pieces[i] or {}
	for k = 1, table.getn(pieces) do
		local slots = M.GetItemSlots(pieces[k])
		for j = 1, table.getn(slots or {}) do
			if not items[slots[j]] then
				items[slots[j]] = pieces[k]
				break
			end
		end
	end
	return items, catalog.names[i]
end

-- (4.1.0) shared set spins; loadouts and faces are theirs alone, so a set spin stands in for them.
T.REMOTE.set = function()
	return { items = (RandomSetItems()) }
end
T.REMOTE.outfit = T.REMOTE.set
T.REMOTE.face = T.REMOTE.set

-- Per trick that works on others: puts a random pick on a Fun rule, returns its name.
T.GROUP_PICK = {
	model = function(rule)
		local id, name = RandomModel()
		rule.display, rule.lookName, rule.items = id, nil, {}
		return name
	end,
	set = function(rule)
		local items, name = RandomSetItems()
		if items then
			rule.display, rule.lookName, rule.items = nil, nil, items
		end
		return name
	end,
	mount = function(rule)
		local p = MountPool()
		if p.count == 0 then
			return nil
		end
		local i = p.list[math.random(p.count)]
		rule.mount = p.catalog.ids[i]
		return p.catalog.names[i]
	end,
}
T.GROUP_PICK.chaos = T.GROUP_PICK.model

function T.GetWho()
	return Account().who or "me"
end

function T.SetWho(who)
	Account().who = who
	Changed()
end

function T.CanDoGroup(key)
	return T.GROUP_PICK[key] ~= nil
end

-- The other players in your raid or party: names.
function T.GroupNames()
	local names = {}
	local raid = GetNumRaidMembers and GetNumRaidMembers() or 0
	if raid > 0 then
		for i = 1, raid do
			local unit = "raid" .. i
			if not UnitIsUnit(unit, "player") and UnitName(unit) then
				table.insert(names, (UnitName(unit)))
			end
		end
	else
		for i = 1, (GetNumPartyMembers and GetNumPartyMembers() or 0) do
			if UnitName("party" .. i) then
				table.insert(names, (UnitName("party" .. i)))
			end
		end
	end
	return names
end

-- Every other player in view (DmorphHelper v38) plus your group: names, each once. nil without the helper's list.
function T.EveryoneNames()
	if type(DmorphHelper_GetPlayers) ~= "function" then
		return nil
	end
	local names, have = {}, {}
	local me = UnitName("player")
	local function Add(name)
		if name and name ~= me and not have[name] then
			have[name] = true
			table.insert(names, name)
		end
	end
	local ok, list = pcall(DmorphHelper_GetPlayers)
	if ok and type(list) == "string" then
		for guid in string.gfind(list, "0x%x+") do
			local found, name = pcall(UnitName, guid)
			if found then
				Add(name)
			end
		end
	end
	local group = T.GroupNames()
	for i = 1, table.getn(group) do
		Add(group[i])
	end
	return names
end

-- Takes the group spin's Fun rules away (their own looks come back).
function T.ClearGroup()
	local PV = M.PvP
	local rules = PV.GetRules()
	local removed = false
	for i = table.getn(rules), 1, -1 do
		if rules[i].trick then
			table.remove(rules, i)
			removed = true
		end
	end
	if removed then
		PV.ClearAll()
	end
	return removed
end

-- The group's own looks come back by themselves (runs while a landed group spin is on show).
T.GROUP_KEEP = 300
local wearOff = CreateFrame("Frame")
wearOff:Hide()
wearOff:SetScript("OnUpdate", function()
	wearOff.left = wearOff.left - arg1
	if wearOff.left <= 0 then
		wearOff:Hide()
		if T.ClearGroup() then
			Changed()
		end
	end
end)

local function StartGroup(s)
	local PV = M.PvP
	local ok, problem = PV.CanRun()
	if not ok then
		return false, problem
	end
	local names
	if s.who == "everyone" then
		names = T.EveryoneNames()
		if not names then
			return false, "Everyone needs DmorphHelper v38 or newer (run the Octo Installer)."
		end
		if table.getn(names) == 0 then
			return false, "Nobody else is in view."
		end
	else
		names = T.GroupNames()
		if table.getn(names) == 0 then
			return false, "You're not in a party or raid."
		end
	end
	T.ClearGroup()
	wearOff:Hide()
	if not PV.IsFunOn() then
		PV.SetFunOn(true)
	end
	s.rules = {}
	local rules = PV.GetRules()
	for i = 1, table.getn(names) do
		local index = PV.NewFunRule()
		local rule = rules[index]
		rule.trick, rule.players, rule.who = true, { names[i] }, s.who == "everyone" and "any" or "group"
		rule.name = "Roulette: " .. names[i]
		table.insert(s.rules, rule)
	end
	return true
end

local function GroupBeat(s)
	local pick = T.GROUP_PICK[s.trick.key]
	local first
	for i = 1, table.getn(s.rules) do
		local rule = s.rules[i]
		local name = pick(rule)
		if name then
			rule.name = "Roulette: " .. rule.players[1] .. " = " .. name
			first = first or (rule.players[1] .. ": " .. name)
		end
	end
	return first
end

local runner = CreateFrame("Frame")
runner:Hide()

-- What the page shows: the trick running (or last run), its current pick, how far along.
function T.GetState()
	return T.spin
end

local function Land()
	local s = T.spin
	runner:Hide()
	s.done = true
	if s.rules then
		wearOff.left = T.GROUP_KEEP
		wearOff:Show()
	end
	if s.trick.finish then
		s.trick.finish(s)
	end
	if s.trick.kind == "spin" and s.current and T.GetAnnounce() then
		if s.rules and s.who == "everyone" then
			SendChatMessage("spins the DMorph " .. strlower(s.trick.name) .. " on everyone around!", "EMOTE")
		elseif s.rules and not s.me then
			SendChatMessage("spins the DMorph " .. strlower(s.trick.name) .. " on the whole group!", "EMOTE")
		else
			SendChatMessage("spins the DMorph " .. strlower(s.trick.name) .. "... and lands on " .. s.current .. "!", "EMOTE")
		end
	end
	Changed()
end

local function Beat()
	local s = T.spin
	s.step = s.step + 1
	local shown
	if s.rules then
		shown = GroupBeat(s)
	end
	if s.me or s.trick.other then
		shown = s.trick.step(s) or shown
	end
	if shown then
		s.current = shown
	end
	if s.length then
		-- timed spin: lands once its time is up, every wait random
		if s.time >= s.length then
			return Land()
		end
		s.delay = T.RandomBeat()
	else
		if s.step >= s.steps then
			return Land()
		end
		if s.trick.kind == "spin" then
			s.delay = s.delay * SPIN_GROW
		end
	end
	s.wait = s.delay
	Changed()
end

runner:SetScript("OnUpdate", function()
	local s = T.spin
	if not s or s.done then
		return runner:Hide()
	end
	s.time = (s.time or 0) + arg1
	s.wait = s.wait - arg1
	if s.wait <= 0 then
		Beat()
	end
end)

function T.IsRunning()
	return T.spin ~= nil and not T.spin.done
end

function T.Start(key)
	local trick = T.BY_KEY[key]
	if not trick then
		return false, "There's no trick called " .. tostring(key) .. "."
	end
	if not M.HasMorphAPI() then
		return false, M.MissingAPI()
	end
	if trick.helper then
		local ok, err = NeedHelper()
		if not ok then
			return false, err
		end
	end
	if trick.check then
		local ok, err = trick.check()
		if not ok then
			return false, err
		end
	end
	local who = T.GetWho()
	if trick.other then
		who = "me" -- (4.4.0) target tricks change your target, whoever "Who" says
	end
	if who == "group" and not T.CanDoGroup(key) then
		return false, trick.name .. " only works on you. Group spins: Morph, Set and Mount roulette, Chaos."
	end
	if T.IsRunning() then
		if T.spin.trick == trick and trick.kind == "spin" then
			return true, trick.name .. " is still spinning." -- spam guard (crash, 15 Dec)
		end
		T.Stop()
	end
	local s = { trick = trick, step = 0, steps = trick.beats or SPIN_STEPS, delay = trick.beat or SPIN_START, wait = 0,
		me = (who ~= "group" or not T.CanDoGroup(key)) and not trick.other, who = who, time = 0 }
	if trick.kind == "spin" then
		s.length = T.GetLength()
		s.delay = T.RandomBeat()
	end
	local note = ""
	if who ~= "me" and T.CanDoGroup(key) then
		local ok, err = StartGroup(s)
		if not ok then
			-- "Me + group" / "Everyone" with nobody else (or no SuperWoW): still spin you
			if who == "group" then
				return false, err
			end
			s.rules = nil
			note = " (" .. (err or "only you") .. " Just you this time.)"
		end
	end
	local before, scale = M.SnapshotLook(), M.GetScale()
	if trick.kind == "now" then
		local shown, err = trick.step({})
		if not shown then
			return false, err or "Nothing to do."
		end
		T.before, T.beforeScale = before, scale
		T.spin = { trick = trick, step = 1, steps = 1, done = true, current = shown }
		Changed()
		return true, trick.name .. ": " .. shown .. "!"
	end
	if trick.kind == "spin" and s.me then
		T.before, T.beforeScale = before, scale
	end
	T.spin = s
	if trick.start then
		trick.start(s)
	end
	runner:Show()
	-- (4.1.0) other DMorph users play it on you too (Sharing menu: "Share my party tricks")
	if s.me and M.ShareTrick then
		M.ShareTrick(key, s.length)
	end
	Changed()
	if s.length then
		return true, trick.name .. "! " .. s.length .. " seconds, random speed." .. note
	end
	return true, trick.name .. "!"
end

-- Stop: a spin lands on what shows now; a show ends and puts things back.
function T.Stop()
	if T.IsRunning() then
		Land()
		return true, "Stopped."
	end
	return false, "Nothing is running."
end

-- Undo: back to what you wore before the last spin.
function T.Undo()
	if T.IsRunning() then
		T.Stop()
	end
	local last = T.spin
	if last and last.trick.other and last.guid and M.Target then
		-- (4.4.0) a target roulette: their own look back
		local guid = last.guid
		last.guid = nil
		local ok, message = M.Target.Reset(guid)
		Changed()
		return ok, message
	end
	local group = T.ClearGroup()
	if not T.before then
		if group then
			Changed()
			return true, "Your group has their own looks back."
		end
		return false, "Nothing to undo."
	end
	local ok, message = M.WearOutfitTable(T.before, "Back to what you wore before.")
	if M.HasHelper and M.HasHelper() then
		M.SetScale(T.beforeScale)
	end
	T.before = nil
	Changed()
	return ok, message
end

-- Saves what the last spin landed on as a loadout.
function T.Keep()
	local s = T.spin
	if not (s and s.done and s.current and s.me) then
		return false, "Spin something first."
	end
	local name = strsub(s.trick.name .. ": " .. s.current, 1, 32)
	return M.SaveOutfit(name)
end

-- Triggers ------------------------------------------------------------------------------

T.WHEN = {
	{ key = "buff", text = "Buff on me", needsSpell = true },
	{ key = "debuff", text = "Debuff on me", needsSpell = true },
	{ key = "combat", text = "In combat" },
	{ key = "health", text = "Health under 35%" },
	{ key = "stealth", text = "Stealth / Prowl" },
}
T.WHEN_BY_KEY = {}
for i = 1, table.getn(T.WHEN) do
	T.WHEN_BY_KEY[T.WHEN[i].key] = T.WHEN[i]
end
T.WHAT = { { key = "outfit", text = "Whole loadout" }, { key = "weapons", text = "Weapons only" } }
local WEAPON_SLOTS = { 16, 17, 18 }
local CHECK_DELAY = 0.15 -- auras come in bursts: look once they settle

local function Data()
	if type(DmorphOctoTriggers) ~= "table" then
		DmorphOctoTriggers = {}
	end
	local d = DmorphOctoTriggers
	if type(d.list) ~= "table" then
		d.list = {}
	end
	if d.on == nil then
		d.on = true
	end
	return d
end

function T.GetTriggers()
	return Data().list
end

function T.IsTriggersOn()
	return Data().on and true or false
end

function T.SetTriggersOn(on)
	Data().on = on and true or false
	if not on then
		T.EndActive()
	end
	T.Check()
	Changed()
end

function T.NewTrigger()
	local list = Data().list
	table.insert(list, { on = true, when = "buff", what = "outfit", back = true })
	Changed()
	return table.getn(list)
end

function T.DeleteTrigger(index)
	local list = Data().list
	if not list[index] then
		return false, "Pick a trigger first."
	end
	if T.active == list[index] then
		T.EndActive()
	end
	table.remove(list, index)
	T.Check()
	Changed()
	return true, "Trigger deleted."
end

-- Moves a trigger up (-1) or down (1): the higher one wins when two fire.
function T.MoveTrigger(index, step)
	local list = Data().list
	local other = index + step
	if not list[index] or not list[other] then
		return index
	end
	list[index], list[other] = list[other], list[index]
	Changed()
	return other
end

function T.SetTriggerField(index, field, value)
	local trigger = Data().list[index]
	if not trigger then
		return false, "Pick a trigger first."
	end
	trigger[field] = value
	T.Check()
	Changed()
	return true
end

-- "When Bloodlust is on me: weapons of Polearm"
function T.DescribeTrigger(trigger)
	local when = T.WHEN_BY_KEY[trigger.when] or T.WHEN[1]
	local text
	if when.needsSpell then
		text = (trigger.spell or "?") .. (trigger.when == "debuff" and " (debuff)" or "")
	else
		text = when.text
	end
	local what = trigger.outfit and ((trigger.what == "weapons" and "weapons of " or "") .. trigger.outfit) or "no loadout yet"
	return text, what
end

-- Aura names: SuperWoW gives the spell ID (SpellInfo names it); else a hidden tooltip reads it.
local scanTip
local function TipName(debuff, i)
	if not scanTip then
		local ok, tip = pcall(CreateFrame, "GameTooltip", "DmorphOctoScanTip", nil, "GameTooltipTemplate")
		if not ok or not tip then
			return nil
		end
		scanTip = tip
	end
	local ok = pcall(function()
		scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
		if debuff then
			scanTip:SetUnitDebuff("player", i)
		else
			scanTip:SetUnitBuff("player", i)
		end
	end)
	local line = getglobal("DmorphOctoScanTipTextLeft1")
	local text = ok and line and line:GetText()
	scanTip:Hide()
	return text
end

-- Your i-th buff or debuff: its picture (nil: no more) and its name (nil: unknown).
local function MyAura(debuff, i)
	local texture, spellID, _
	if debuff then
		texture, _, _, spellID = UnitDebuff("player", i)
	else
		texture, _, spellID = UnitBuff("player", i)
	end
	if not texture then
		return nil
	end
	local name
	if spellID and SpellInfo then
		local ok, n = pcall(SpellInfo, spellID)
		if ok then
			name = n
		end
	end
	return texture, name or TipName(debuff, i)
end

-- Your auras now: { { name, texture }, ... }
function T.GetMyAuras(debuff)
	local auras = {}
	for i = 1, 32 do
		local texture, name = MyAura(debuff, i)
		if not texture then
			break
		end
		table.insert(auras, { name = name, texture = texture })
	end
	return auras
end

-- The same for the triggers: lower-case names, and the pictures of the unnamed ones. Read once a check
-- (T.Check counts them) however many triggers ask, into the same tables.
local checks = 0
local myBuffs, myDebuffs = { names = {}, icons = {} }, { names = {}, icons = {} }
local function AurasNow(debuff)
	local mine = debuff and myDebuffs or myBuffs
	if mine.check ~= checks then
		mine.check = checks
		for name in pairs(mine.names) do
			mine.names[name] = nil
		end
		for texture in pairs(mine.icons) do
			mine.icons[texture] = nil
		end
		for i = 1, 32 do
			local texture, name = MyAura(debuff, i)
			if not texture then
				break
			end
			if name then
				mine.names[strlower(name)] = true
			else
				mine.icons[texture] = true
			end
		end
	end
	return mine
end

local function HasAura(trigger, debuff)
	local want = strlower(trigger.spell or "")
	if want == "" then
		return false
	end
	local mine = AurasNow(debuff)
	return mine.names[want] or (trigger.icon and mine.icons[trigger.icon]) or false
end

local function Fires(trigger)
	if not trigger.on or not trigger.outfit or not M.GetOutfit(trigger.outfit) then
		return false
	end
	local when = trigger.when
	if when == "buff" then
		return HasAura(trigger, false)
	elseif when == "debuff" then
		return HasAura(trigger, true)
	elseif when == "combat" then
		return UnitAffectingCombat("player") and true or false
	elseif when == "health" then
		local max = UnitHealthMax("player") or 0
		return max > 0 and not UnitIsDeadOrGhost("player") and UnitHealth("player") / max < 0.35
	elseif when == "stealth" then
		local names = AurasNow(false).names
		return names.stealth or names.prowl or names.shadowmeld or names.vanish or false
	end
	return false
end

local function Wear(trigger)
	local outfit = M.GetOutfit(trigger.outfit)
	if not outfit then
		return
	end
	if trigger.what == "weapons" then
		for i = 1, table.getn(WEAPON_SLOTS) do
			local slot = WEAPON_SLOTS[i]
			M.SetItem(slot, outfit.items[slot] or 0, true)
			if M.HasHelper and M.HasHelper() and slot ~= 18 then
				M.SetGlow(slot, outfit.glows[slot], true)
			end
		end
	else
		M.WearOutfitTable(outfit)
	end
end

-- The trigger that fired ends: back to what you wore before it (if it says so).
function T.EndActive()
	local active, before = T.active, T.activeBefore
	T.active, T.activeBefore = nil, nil
	if active and before and active.back then
		if active.what == "weapons" then
			for i = 1, table.getn(WEAPON_SLOTS) do
				local slot = WEAPON_SLOTS[i]
				M.SetItem(slot, before.items[slot] or 0, true)
				if M.HasHelper and M.HasHelper() and slot ~= 18 then
					M.SetGlow(slot, before.glows[slot], true)
				end
			end
		else
			M.WearOutfitTable(before)
		end
	end
end

-- The first trigger in the list that fires wins; none: back to before.
function T.Check()
	if T.checking or not M.HasMorphAPI() then
		return
	end
	T.checking = true
	checks = checks + 1
	local winner
	if T.IsTriggersOn() then
		local list = Data().list
		for i = 1, table.getn(list) do
			if Fires(list[i]) then
				winner = list[i]
				break
			end
		end
	end
	if winner ~= T.active then
		if T.active then
			-- Swapping one trigger for another keeps the look from before the first.
			local before = T.activeBefore
			if winner then
				T.active = winner
				Wear(winner)
			else
				T.EndActive()
			end
			if winner then
				T.activeBefore = before
			end
		else
			T.activeBefore = M.SnapshotLook()
			T.active = winner
			Wear(winner)
		end
		Changed()
	end
	T.checking = nil
end

-- Test: fires a trigger for 5 seconds, whatever its condition.
function T.TestTrigger(index)
	local trigger = Data().list[index]
	if not trigger or not trigger.outfit or not M.GetOutfit(trigger.outfit) then
		return false, "Pick a loadout for this trigger first."
	end
	if not M.HasMorphAPI() then
		return false, M.MissingAPI()
	end
	if not T.active then
		T.activeBefore = M.SnapshotLook()
	end
	T.active = trigger
	Wear(trigger)
	T.testUntil = 5
	Changed()
	return true, "Testing for 5 seconds..."
end

function T.GetActive()
	return T.active
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_AURAS_CHANGED")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:RegisterEvent("UNIT_HEALTH")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:SetScript("OnEvent", function()
	if event == "UNIT_HEALTH" and arg1 ~= "player" then
		return
	end
	if event == "PLAYER_ENTERING_WORLD" then
		-- A loading screen puts the saved look back; whatever fired before starts over.
		T.active, T.activeBefore = nil, nil
		if not T.oldSpinsGone then
			T.oldSpinsGone = true
			T.ClearGroup() -- group spins never outlive a login or /reload
		end
		T.pending = 1.5
	elseif not T.pending or T.pending < CHECK_DELAY then
		T.pending = CHECK_DELAY
	end
end)
watcher:SetScript("OnUpdate", function()
	if T.testUntil then
		T.testUntil = T.testUntil - arg1
		if T.testUntil <= 0 then
			T.testUntil = nil
			T.EndActive()
			T.pending = 0
			Changed()
		end
		return
	end
	if T.pending then
		T.pending = T.pending - arg1
		if T.pending <= 0 then
			T.pending = nil
			if table.getn(Data().list) > 0 then
				T.Check()
			end
		end
	end
end)
