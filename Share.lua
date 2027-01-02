-- DMorph for OctoWoW: other DMorph users see your morph, and you see theirs.
--
-- Each client tells the others what it looks like (body, item morphs, and
-- the mount skin while it rides). Each client then morphs those players on
-- its own screen through VanillaHelpers whenever it has a unit token for
-- them: target, mouseover, target of target, party, raid, or with SuperWoW
-- their GUID. VanillaHelpers only morphs friendly players. Nobody without
-- DMorph sees anything different.
--
-- Talking as little as possible (the server slows down anyone who chats fast):
--  * Group, raid, battleground and guild mates get hidden addon messages.
--    Only players outside those hear us on DMorph's own chat channel, which
--    no chat window shows.
--  * Your changes go out once they stand still for a second (one message for
--    a whole outfit), and only while a DMorph user is in range of you (about
--    28 yards, seen in the last minute). Nothing goes out otherwise: anyone
--    else asks when they come near you.
--  * Only players near you (or in your group) that you target or mouse over
--    are asked whether they have DMorph, and a player without it isn't asked
--    again for a day (remembered between sessions).
--  * Mounting and dismounting is a tiny message of its own that goes first.
--  * Looks are short (base 36) and remembered between sessions. A question
--    carries a fingerprint of the look we remember, and the answer is a
--    fingerprint too when nothing changed.
--
-- VanillaHelpers keeps a morph on the player's GUID, but when a player leaves
-- your sight and comes back the game builds them afresh without it. So every
-- fifth of a second the addon looks at the players it knows and puts the look
-- straight back on anyone who has just come back into view.
--
-- Messages (prefix "DMO2"). A look is "<display> <mount> <items>": display and
-- mount IDs in base 36 (0 = none), items as a slot letter (a = 1 ... s = 19)
-- and an item ID in base 36 each, or "-".
--   L <look> <guid|-> [s<size>] [<ported>]   this is my look
-- A look may carry a fourth part for ported models (Data/Ported.lua, only on
-- PCs that installed the same pack): "P<pack>_<display>_<mount>_<items>".
-- It goes last in L messages, so older DMorph reads only the first three
-- parts and keeps showing the normal look; receivers use it only when their
-- pack is the same (M.GetPortedPack). Fingerprints cover all four parts.
-- Weapon glows (2.23.0) ride along like the size: a "g" token after the guid in
-- L and H messages, a slot letter (p, q, r = 16, 17, 18) and an enchant ID in
-- base 36 per glowing hand ("gp1CE", 0 = no glow), none without glows; older
-- DMorph skips the token. Receivers put a glow on only if their game has it.
-- How weapons are held and sheathed (2.28.0) ride along the same way: a "w"
-- token, per hand a slot letter (p, q) then o / t / - (held one-hand,
-- two-hand, as it is) and b / s / - (sheathed on the back, at the side, as
-- it is): "wp-bqos". Receivers wear a copy held and sheathed that way
-- (DmorphHelper v17).
--   G <glows|->           my weapon glows changed, the rest didn't
-- Picked missiles (2.36.0): a "b" token, the spell visual your ranged attacks
-- fire in base 36 ("b2GC"); "B <visual|0>" when only that changed. Receivers
-- put it on through DmorphHelper_SetUnitShotVisual (v19), if their client
-- flies that visual as a missile.
-- Extra wear (2.29.0): an "x" token, the spell IDs worn in base 36 with "-"
-- between ("xBXT-H"); receivers put the looks they know on through
-- DmorphHelper_SetAura (v17).
--   W <ways|->            how my weapons are held/sheathed changed, the rest didn't
--   X <spells|->          my extra wear changed, the rest didn't
--   M <mount>             my mount skin changed, the rest didn't
--   H <fingerprint> <guid|->  my look is still the one with this fingerprint
--   Q <name>[:<fingerprint>],...  what do these players look like now?
-- Questions are answered on the way they came (channel, group or guild).

local M = DmorphOcto

local CHANNEL, PASSWORD = "DmorphShare", "dmo2"
local OLD_CHANNEL = "DmorphOcto" -- 1.7's channel: left after login
local TAG = "DMO2"
local TICK, SCAN_GAP = 0.1, 0.2
local LIST_GAP = 1 -- everyone around is looked at this often (known looks: every scan)
local SETTLE, MAX_WAIT = 1, 3 -- send a changed look once it stands still this long, at most this late
local CHANNEL_GAP, ADDON_GAP = 0.6, 0.2 -- between our messages
local JOIN_DELAY, READY_DELAY = 3, 2 -- after login: join the channel, then talk
local REPLY_GAP = 3 -- answer questions about us at most this often (per way)
local QUERY_GAP = 10 -- ask about players at most this often
local ASK_AGAIN = 3600 -- ask a player again after this long (this session)
local NO_DMORPH_KEEP = 86400 -- a player who didn't answer isn't asked again for a day (any session)
local RECHECK = 120 -- ask a DMorph user who comes back into range whether they changed, at most this often
local CONFIRM_WAIT = 20 -- a player who doesn't answer in this long has no DMorph (now)
local AUDIENCE = 60 -- DMorph users in range this recently, or who asked about us, get our changes
local GUILD_GAP = 120 -- refresh the guild list this often
local KEEP = 14 * 86400 -- forget remembered looks after two weeks
local MAX_ASK = 12
local MAX_PEERS = 500

local clock, scanID = 0, 0
local peers, peerCount = {}, 0 -- name -> { display, mount, items, d, m, it, look, print, guid, version, heard, confirmed }
local applied = {} -- name -> what we put on them: { display, mount, items, version, scan, away }
local asked, queue, queued = {}, {}, {} -- name -> when we last asked; names to ask about; name -> fingerprint or true
local pending = {} -- name -> when a player we know nothing about was asked (no answer = no DMorph)
local noDmorph -- DmorphOctoAccount.noDmorph for this realm: name -> time() they didn't answer
local audience = {} -- name -> when they last showed they see us
local inGroup, inGuild = {}, {} -- names
local replies = {} -- way -> "L" (full look) or "H" (fingerprint)
local timers = {} -- clock times: join, ready, send, first, mount, reply, replied, query, scan, guild, next
local sent = { d = "0", m = "0", it = "-", s = "", p = "", g = "", w = "", x = "" } -- what the others were last told
local cache -- DmorphOctoAccount.peerCache for this realm
local guidWorks -- whether VanillaHelpers took a GUID as a unit token (nil: not tried)
local counts = { channel = 0, hidden = 0 }

local function Sharing()
	return not M.GetAccount().shareOff
end

local function Seeing()
	return not M.GetAccount().othersOff
end

-- Short numbers --------------------------------------------------------------------

local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

local function Encode(n)
	n = math.floor(tonumber(n) or 0)
	if n <= 0 then
		return "0"
	end
	local text = ""
	while n > 0 do
		local digit = math.mod(n, 36)
		text = strsub(DIGITS, digit + 1, digit + 1) .. text
		n = math.floor(n / 36)
	end
	return text
end

local function Decode(text)
	if text and strfind(text, "^[0-9A-Z]+$") and strlen(text) <= 6 then
		return tonumber(text, 36)
	end
end

-- A four-character fingerprint of a look.
local function Fingerprint(look)
	local h = 5381
	for i = 1, strlen(look) do
		h = math.mod(h * 33 + string.byte(look, i), 1679609)
	end
	return Encode(h)
end

-- Our look's three parts, as the others should see it.
local function OwnParts()
	if not Sharing() then
		return "0", "0", "-"
	end
	local display, items, mount = M.GetSharedLook()
	local parts = {}
	for slot = 1, 19 do
		if items[slot] then
			table.insert(parts, string.char(96 + slot) .. Encode(items[slot]))
		end
	end
	local itemText = "-"
	if table.getn(parts) > 0 then
		itemText = table.concat(parts)
	end
	return Encode(display), Encode(mount), itemText
end

local function OwnLook()
	local d, m, it = OwnParts()
	return d .. " " .. m .. " " .. it
end

-- The ported part of our look ("P<pack>_<d>_<m>_<items>"), or "".
local function OwnPorted()
	local pack = M.GetPortedPack and M.GetPortedPack()
	if not (pack and Sharing() and M.GetSharedPorted) then
		return ""
	end
	local display, items, mount = M.GetSharedPorted()
	local parts = {}
	for slot = 1, 19 do
		if items[slot] then
			table.insert(parts, string.char(96 + slot) .. Encode(items[slot]))
		end
	end
	if not display and not mount and table.getn(parts) == 0 then
		return ""
	end
	return "P" .. pack .. "_" .. Encode(display) .. "_" .. Encode(mount) .. "_" .. (table.getn(parts) > 0 and table.concat(parts) or "-")
end

-- Everything a fingerprint covers: the look and its ported part.
local function OwnFull()
	local ported = OwnPorted()
	if ported ~= "" then
		return OwnLook() .. " " .. ported
	end
	return OwnLook()
end

-- SuperWoW's UnitExists also returns the unit's GUID.
local function GUIDOf(unit)
	local ok, _, guid = pcall(UnitExists, unit)
	if ok and type(guid) == "string" and strfind(guid, "^0x%x+$") then
		return guid
	end
end

-- Ways to reach players ------------------------------------------------------------

local function GroupChannel()
	for i = 1, (MAX_BATTLEFIELD_QUEUES or 3) do
		local ok, status = pcall(GetBattlefieldStatus, i)
		if ok and status == "active" then
			return "BATTLEGROUND"
		end
	end
	if GetNumRaidMembers() > 0 then
		return "RAID"
	elseif GetNumPartyMembers() > 0 then
		return "PARTY"
	end
end

-- The quietest way to reach a player: their group or guild, or the channel.
local function Way(name)
	local group = GroupChannel()
	if group == "BATTLEGROUND" or (group and inGroup[name]) then
		return group
	elseif inGuild[name] then
		return "GUILD"
	end
	return "CHANNEL"
end

local function ChannelID(name)
	local id = GetChannelName(name or CHANNEL)
	if id and id > 0 then
		return id
	end
end

local function Send(text, way)
	if way == "CHANNEL" then
		local id = ChannelID()
		if id and pcall(SendChatMessage, TAG .. " " .. text, "CHANNEL", nil, id) then
			counts.channel = counts.channel + 1
		end
	elseif way then
		if pcall(SendAddonMessage, TAG, text, way) then
			counts.hidden = counts.hidden + 1
		end
	end
	-- The server is slower to forgive the channel.
	local gap = ADDON_GAP
	if way == "CHANNEL" then
		gap = CHANNEL_GAP
	end
	timers.next = math.max(timers.next or 0, clock + gap)
end

-- Where a change of ours has to go: the group always, and whoever else is
-- around with DMorph, through their guild if all of them are guild mates.
local function ChangeWays()
	local ways = {}
	local group = GroupChannel()
	if group then
		ways[group] = true
	end
	for name, at in pairs(audience) do
		if clock - at > AUDIENCE then
			audience[name] = nil
		else
			ways[Way(name)] = true
		end
	end
	if ways.CHANNEL then
		return { CHANNEL = true } -- everyone with DMorph is on it
	end
	return ways
end

local function OurChannel(name)
	if type(name) ~= "string" then
		return false
	end
	name = strupper((string.gsub(name, "^%d+%.%s*", "")))
	return name == strupper(CHANNEL) or name == strupper(OLD_CHANNEL)
end

-- No chat window shows DMorph's channel: its messages, joins and notices are
-- dropped before the chat frames see them, whatever channels they listen to.
local function HideChannel()
	if M.shareChatHooked or type(ChatFrame_OnEvent) ~= "function" then
		return
	end
	M.shareChatHooked = true
	local original = ChatFrame_OnEvent
	ChatFrame_OnEvent = function(event)
		if type(event) == "string" and strsub(event, 1, 16) == "CHAT_MSG_CHANNEL"
			and (OurChannel(arg9) or OurChannel(arg4)) then
			return
		end
		return original(event)
	end
end

local function JoinChannel()
	HideChannel()
	if ChannelID(OLD_CHANNEL) and LeaveChannelByName then
		pcall(LeaveChannelByName, OLD_CHANNEL)
	end
	if not ChannelID() then
		pcall(JoinChannelByName, CHANNEL, PASSWORD)
	end
	for i = 1, (NUM_CHAT_WINDOWS or 7) do
		local chatFrame = getglobal("ChatFrame" .. i)
		if chatFrame and chatFrame.channelList and ChatFrame_RemoveChannel then
			local found = true
			while found do
				found = nil
				for _, name in pairs(chatFrame.channelList) do
					if OurChannel(name) then
						ChatFrame_RemoveChannel(chatFrame, name)
						found = true
						break
					end
				end
			end
		end
	end
end

local function ReadGuild()
	inGuild = {}
	if not (IsInGuild and IsInGuild()) then
		return
	end
	local ok, count = pcall(GetNumGuildMembers)
	for i = 1, (ok and count or 0) do
		local name = GetGuildRosterInfo(i)
		if name then
			inGuild[name] = true
		end
	end
end

-- The group's unit tokens and who they are (as ReadGroup last saw it).
local PARTY, PARTY_TARGETS, RAID = {}, {}, {}
for i = 1, 40 do
	RAID[i] = "raid" .. i
	if i <= 4 then
		PARTY[i] = "party" .. i
		PARTY_TARGETS[i] = "party" .. i .. "target"
	end
end
local group = { names = {}, tokens = PARTY, size = 4, spare = {} }

-- Rebuilds the group's names (when it changes, and once a second); a newcomer hears our look.
local function ReadGroup()
	local before = inGroup
	inGroup, group.spare = group.spare, before
	for name in pairs(inGroup) do
		inGroup[name] = nil
	end
	if GetNumRaidMembers() > 0 then
		group.tokens, group.size = RAID, 40
	else
		group.tokens, group.size = PARTY, 4
	end
	for i = 1, group.size do
		local name = UnitName(group.tokens[i])
		group.names[i] = name
		if name then
			inGroup[name] = true
		end
	end
	if timers.introduced then
		for name in pairs(inGroup) do
			if not before[name] then
				timers.group = timers.group or clock + 1
				break
			end
		end
	end
end

-- Everyone in view -------------------------------------------------------------------

-- Every other player in view (DmorphHelper v38): their GUIDs, and how many. Read at most every 0.15 seconds, for this
-- scan and PvP.lua's together, and only taken apart when it changed. nil without the helper's list.
local VIEW_FULL = 195 -- the helper lists 200 at most: this many may not be everyone
local view = { at = -1, count = 0, guids = {}, names = {}, spare = {} }
function M.PlayersInView()
	if type(DmorphHelper_GetPlayers) ~= "function" then
		return nil
	end
	local now = GetTime()
	if now - view.at >= 0.15 or now < view.at then
		view.at = now
		local ok, list = pcall(DmorphHelper_GetPlayers)
		if not ok or type(list) ~= "string" then
			list = ""
		end
		if list ~= view.list then
			view.list = list
			local guids, names, n = view.guids, view.spare, 0
			for guid in string.gfind(list, "0x%x+") do
				n = n + 1
				guids[n] = guid
				names[guid] = view.names[guid]
			end
			for i = n + 1, view.count do
				guids[i] = nil
			end
			view.count = n
			view.names, view.spare = names, view.names
			for guid in pairs(view.spare) do
				view.spare[guid] = nil
			end
		end
	end
	return view.guids, view.count
end

-- The name of a player in that list (asked once while they stay in view), or nil.
local function NameInView(guid)
	local name = view.names[guid]
	if not name then
		local ok, unitName = pcall(UnitName, guid)
		if ok and unitName and unitName ~= UNKNOWNOBJECT then
			name = unitName
			view.names[guid] = name
		end
	end
	return name
end

-- Remembered looks -----------------------------------------------------------------

local function Cache()
	if not cache then
		local account = M.GetAccount()
		if type(account.peerCache) ~= "table" then
			account.peerCache = {}
		end
		local realm = (GetRealmName and GetRealmName()) or "?"
		if type(account.peerCache[realm]) ~= "table" then
			account.peerCache[realm] = {}
		end
		cache = account.peerCache[realm]
		local now = time()
		for name, entry in pairs(cache) do
			if type(entry) ~= "table" or type(entry.look) ~= "string" or now - (tonumber(entry.seen) or 0) > KEEP then
				cache[name] = nil
			end
		end
	end
	return cache
end

-- Players who didn't answer a question: they have no DMorph, for a day.
local function NoDmorph()
	if not noDmorph then
		local account = M.GetAccount()
		if type(account.noDmorph) ~= "table" then
			account.noDmorph = {}
		end
		local realm = (GetRealmName and GetRealmName()) or "?"
		if type(account.noDmorph[realm]) ~= "table" then
			account.noDmorph[realm] = {}
		end
		noDmorph = account.noDmorph[realm]
		local now = time()
		for name, at in pairs(noDmorph) do
			if type(at) ~= "number" or now - at > NO_DMORPH_KEEP then
				noDmorph[name] = nil
			end
		end
	end
	return noDmorph
end

local function KnownWithout(name)
	local at = NoDmorph()[name]
	return at and time() - at <= NO_DMORPH_KEEP
end

-- Someone answered: they have DMorph after all.
local function Answered(name)
	pending[name] = nil
	NoDmorph()[name] = nil
end

-- Putting looks on other players -------------------------------------------

local NONE = { items = {} }

-- Only display IDs the client has (a bad one could break its model).
local RulesToken -- (4.1.0) set with the shared rules, below
local inView = {} -- (4.1.0) player name -> when the helper last listed them in view

local function Display(text)
	local id = Decode(text)
	if id and id > 0 and (M.GetDisplayName(id) or (M.DisplayRaceOf and M.DisplayRaceOf(id))) then
		-- (4.1.0) a ported race's body (Draenei 68158...) isn't in the model list: it counts when this PC has
		-- that race (user: "our looks are not sharing"; theirs showed as their own body before).
		return id
	end
end

-- A ported part puts ported models on a look, if this PC has the same pack
-- and can show them (a model it has, an item DmorphHelper can copy).
local function Overlay(look, ported)
	local _, _, pack, pd, pm, pit = strfind(ported or "", "^P(%w+)_([0-9A-Z]+)_([0-9A-Z]+)_([a-s0-9A-Z%-]+)$")
	if not pack then
		return false
	end
	if pack ~= (M.GetPortedPack and M.GetPortedPack()) then
		return true
	end
	local display, mount = Display(pd), Display(pm)
	if display then
		look.display = display
	end
	if mount then
		look.mount = mount
	end
	if pit ~= "-" then
		for letter, id in string.gfind(pit, "([a-s])([0-9A-Z]+)") do
			local item = Decode(id)
			if item and M.CanShowPortedItem and M.CanShowPortedItem(item) then
				look.items[string.byte(letter) - 96] = item
			end
		end
	end
	return true
end

-- The plain part only carries the game's own items: DMorph's virtual and ported IDs (880001+) belong in the
-- ported part, which checks them against the pack. Other IDs stay allowed, as DMorph lets you wear any item
-- in any slot yourself, and OctoWoW items this PC hasn't looked up yet are still real.
local VIRTUAL_FROM = 880000
local function ItemFits(item, slot)
	return item < VIRTUAL_FROM and not (M.IsPortedItem and M.IsPortedItem(item))
end

-- A look from its three parts (and a ported part), or nil if they don't read as one.
local function MakeLook(d, m, it, ported)
	if not (Decode(d) and Decode(m) and it and (it == "-" or strfind(it, "^[a-s][0-9A-Z]+[a-s0-9A-Z]*$"))) then
		return nil
	end
	local look = { display = Display(d), mount = Display(m), items = {}, d = d, m = m, it = it }
	if it ~= "-" then
		for letter, id in string.gfind(it, "([a-s])([0-9A-Z]+)") do
			local item = Decode(id)
			-- 0: a slot their set hides (shows nothing); DMorph before 2.16 skips it.
			-- No virtual or ported IDs here: those drew the player white or invisible (review, 26 Nov).
			local slot = string.byte(letter) - 96
			if item == 0 or (item and item > 0 and ItemFits(item, slot)) then
				look.items[slot] = item
			end
		end
	end
	look.look = d .. " " .. m .. " " .. it
	if ported and ported ~= "" and Overlay(look, ported) then
		look.ported = ported
		look.look = look.look .. " " .. ported
	end
	look.print = Fingerprint(look.look)
	return look
end

local function IsGUID(token)
	return strfind(token, "^0x") ~= nil
end

-- Party, raid and GUID tokens stay with their player; the others don't, so a
-- mount skin only goes on through the first kind (it has to come off the
-- moment that player dismounts).
local function Steady(token)
	return IsGUID(token) or strfind(token, "^party%d$") ~= nil or strfind(token, "^raid%d+$") ~= nil
end

local function GroupToken(token)
	return strfind(token, "^party%d$") ~= nil or strfind(token, "^raid%d+$") ~= nil
end

-- In range: within follow distance (about 28 yards), or a group member
-- (who hears us through hidden group messages, wherever they are).
local function Near(token)
	if GroupToken(token) then
		return true
	end
	local ok, close = pcall(CheckInteractDistance, token, 4)
	return ok and close and true or false
end

-- VanillaHelpers errors on players it can't morph (out of sight, hostile).
local function Call(fn, token, a, b)
	if b then
		return pcall(fn, token, a, b)
	end
	return pcall(fn, token, a)
end

-- (4.3.1) In a duel (or any time a player turns attackable) VanillaHelpers refuses ("Unit is not friendly")
-- and their look fell off (user: "his look has gone while duel"). DmorphHelper holds looks on enemies too,
-- so while they're attackable their model and gear go through it; when they're friendly again its hold is let go.
local function ByHelper(token)
	if type(DmorphHelper_SetUnitDisplay) ~= "function" or type(DmorphHelper_SetUnitItem) ~= "function" then
		return false
	end
	local ok, hostile = pcall(UnitCanAttack, "player", token)
	if ok and hostile then
		return true
	end
	-- (4.5.3) The other faction in a cross-faction group (user + Rag, 16 Dec: "we dont see each others looks"):
	-- not attackable, but not friendly either, so VanillaHelpers refuses them too.
	local okA, friend = pcall(UnitCanAssist, "player", token)
	return okA and not friend and true or false
end

local function HasHelper()
	return type(DmorphHelper_SetUnitDisplay) == "function" and type(DmorphHelper_SetUnitItem) == "function"
end

-- (4.5.3, user: "ALL ARMOUR SHOULD SHARE NO MATTER WHAT EVERY SINGLE TIME") Once VanillaHelpers has refused a
-- player for any reason, that player's model and gear stay on DmorphHelper (done.vhRefused).
local function UseHelper(token, done)
	return ByHelper(token) or (done and done.vhRefused and HasHelper()) or false
end

local function SetBody(token, display, done)
	if UseHelper(token, done) then
		done.viaHelper = true
		return Call(DmorphHelper_SetUnitDisplay, token, display or 0)
	end
	if done.viaHelper then
		Call(DmorphHelper_SetUnitDisplay, token, 0)
		for slot in pairs(done.helperItems or {}) do
			Call(DmorphHelper_SetUnitItem, token, slot, 0)
		end
		done.viaHelper, done.helperItems = nil, nil
	end
	if Call(SetUnitDisplayID, token, display) then
		return true
	end
	if not HasHelper() then
		return false
	end
	done.vhRefused, done.viaHelper = true, true
	return Call(DmorphHelper_SetUnitDisplay, token, display or 0)
end

local function SetGear(token, slot, item, done)
	if not done.viaHelper then
		if Call(SetUnitVisibleItemID, token, slot, item) then
			return true
		end
		if not HasHelper() then
			return false
		end
		-- refused: this player's gear goes through the helper from now on (the body follows on the next pass)
		done.vhRefused, done.viaHelper = true, true
	end
	done.helperItems = done.helperItems or {}
	done.helperItems[slot] = item and true or nil
	return Call(DmorphHelper_SetUnitItem, token, slot, item or 0)
end

-- A player's weapon glows, through DmorphHelper (the enchant field of each
-- weapon slot, like your own glows). Checked on every scan, not only when their
-- look changes: the server resends the field when they change weapons, which
-- takes the glow off. Their real enchant is kept to put back when the glow goes.
local function KeepGlows(token, want, done)
	if type(DmorphHelper_SetItemEnchants) ~= "function" or type(DmorphHelper_GetItemEnchants) ~= "function" then
		return
	end
	local wantGlows = want.glows or NONE.items
	done.glows, done.glowReal = done.glows or {}, done.glowReal or {}
	for slot = 16, 18 do
		local glow = wantGlows[slot]
		if glow and glow ~= 0 and M.GlowForWeapon then
			-- Retail's newer glows: the version for the weapon they show (their morph, else what we see them hold).
			local item = want.items and tonumber(want.items[slot])
			if not item or item <= 0 then
				local _, _, id = strfind(GetInventoryItemLink(token, slot) or "", "item:(%d+)")
				item = tonumber(id)
			end
			-- The link comes and goes with range: keep the last weapon seen, so the glow doesn't flip (a rebuild each time).
			done.glowItem = done.glowItem or {}
			if item then
				done.glowItem[slot] = item
			else
				item = done.glowItem[slot]
			end
			glow = M.GlowForWeapon(glow, item)
		end
		if glow or done.glows[slot] then
			local ok, p, t = pcall(DmorphHelper_GetItemEnchants, token, slot)
			if ok and type(p) == "number" then
				if glow then
					if p ~= glow or t ~= 0 then
						if p ~= glow then
							done.glowReal[slot] = { p, t or 0 } -- theirs (again, after a resend)
						end
						if pcall(DmorphHelper_SetItemEnchants, token, slot, glow, 0) then
							done.glows[slot] = glow
						end
					else
						done.glows[slot] = glow
					end
				else
					local real = done.glowReal[slot]
					if not real or pcall(DmorphHelper_SetItemEnchants, token, slot, real[1], real[2]) then
						done.glows[slot], done.glowReal[slot] = nil, nil
					end
				end
			end
		end
	end
end

-- A player's extra wear, through DmorphHelper's aura fields (like your own:
-- empty fields from the top down, skipping ones the server uses). Checked on
-- every scan: the server rewrites their fields when their buffs change.
local EXTRA_TOP = 31
local extraWanted = {} -- KeepExtra's: filled afresh each time
local SKIN_RACES = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8, Goblin = 9, BloodElf = 10 }
local function KeepExtra(token, want, done)
	if type(DmorphHelper_SetAura) ~= "function" or type(DmorphHelper_GetAura) ~= "function" then
		return
	end
	-- Looks and skin pieces for the body their unit shows (25 Dec: the looks were always the Human man's copies).
	local _, raceFile = UnitRace(token)
	local race, gender = SKIN_RACES[raceFile or ""], UnitSex(token) == 3 and 1 or 0
	local morphRace, morphGender
	if M.DisplayRaceOf then
		morphRace, morphGender = M.DisplayRaceOf(want.display)
	end
	if morphRace then
		race, gender = morphRace, morphGender -- (4.1.0) the race model they wear, ported races too
	end
	-- The list is worked out once per look and body.
	local list = done.extraList
	if not list or done.extraVersion ~= want.version or done.extraRace ~= race or done.extraGender ~= gender then
		list = {}
		for i = 1, table.getn(want.extra or NONE.items) do
			table.insert(list, M.ExtraForBody and M.ExtraForBody(want.extra[i], race, gender) or want.extra[i])
		end
		if race and M.SkinSpells and want.items then
			local skins = M.SkinSpells(want.items, race, gender)
			for i = 1, table.getn(skins) do
				table.insert(list, skins[i])
			end
		end
		done.extraList, done.extraVersion, done.extraRace, done.extraGender = list, want.version, race, gender
	end
	local wanted = extraWanted
	for spell in pairs(wanted) do
		wanted[spell] = nil
	end
	for i = 1, table.getn(list) do
		wanted[list[i]] = true
	end
	done.extraSlots = done.extraSlots or {}
	for index, spell in pairs(done.extraSlots) do
		local ok, now = pcall(DmorphHelper_GetAura, token, index)
		if ok and now == spell and not wanted[spell] then
			pcall(DmorphHelper_SetAura, token, index, 0)
			done.extraSlots[index] = nil
		elseif ok and now ~= spell then
			done.extraSlots[index] = nil
		elseif wanted[spell] then
			wanted[spell] = "on"
		end
	end
	local index = EXTRA_TOP
	for i = 1, table.getn(list) do
		local spell = list[i]
		if wanted[spell] == true then
			while index >= 0 do
				local ok, now = pcall(DmorphHelper_GetAura, token, index)
				if ok and now == 0 and not done.extraSlots[index] then
					break
				end
				index = index - 1
			end
			if index < 0 then
				return
			end
			if pcall(DmorphHelper_SetAura, token, index, spell) then
				done.extraSlots[index] = spell
			end
			index = index - 1
		end
	end
end

-- (4.1.0) A ported race on another player (Draenei, Worgen...): VanillaHelpers only knows its ten races, so the
-- helper writes their native display, race and gender bytes and rebuilds them, as for your own ported race.
-- Their real bytes are kept (read the first time) and go back when they leave the race. -> whether it changed.
-- Called before their new body goes on: VanillaHelpers then makes the new race's display the native one and keeps the
-- real one to return (25 Dec 2026: going back afterwards undid that, and they stood there without gear).
local function LeaveBody(token, done)
	local r = done.realBytes
	if not r then
		return
	end
	if r[1] and r[1] > 0 then
		pcall(DmorphHelper_SetNativeDisplay, token, r[1])
	end
	if r[2] and r[2] > 0 then
		pcall(DmorphHelper_SetRace, token, r[2])
	end
	if type(DmorphHelper_SetGender) == "function" then
		pcall(DmorphHelper_SetGender, token, r[3])
	end
	done.realBytes = nil
end
local function KeepBody(token, want, done, force)
	if type(DmorphHelper_SetNativeDisplay) ~= "function" or type(DmorphHelper_SetRace) ~= "function" then
		return
	end
	local race, gender, ported = nil, nil, nil
	if M.DisplayRaceOf and want.display then
		race, gender, ported = M.DisplayRaceOf(want.display)
	end
	if not ported then
		race = nil
	end
	if race and not force and done.pRace == race then
		-- The server rewrites the race byte now and then: put it back.
		local ok, byte = pcall(DmorphHelper_GetRace, token)
		if not ok or byte == race then
			return
		end
	end
	if not race and not done.pRace then
		return
	end
	if race then
		if not done.realBytes then
			local okN, native = pcall(DmorphHelper_GetNativeDisplay, token)
			local okR, byte = pcall(DmorphHelper_GetRace, token)
			done.realBytes = { okN and native or nil, okR and byte or nil, UnitSex(token) == 3 and 1 or 0 }
		end
		pcall(DmorphHelper_SetNativeDisplay, token, want.display)
		pcall(DmorphHelper_SetRace, token, race)
		if type(DmorphHelper_SetGender) == "function" then
			pcall(DmorphHelper_SetGender, token, gender)
		end
	else
		LeaveBody(token, done)
	end
	done.pRace = race
	if type(DmorphHelper_Rebuild) == "function" then
		pcall(DmorphHelper_Rebuild, token, "their ported race")
	end
end

-- (4.1.0) Their skin, face and hair ("k" token), only on the race and gender those values were picked for
-- (values of another race could paint nothing). Their own values come back when the token goes.
local function KeepFace(token, want, done)
	if type(DmorphHelper_SetLook) ~= "function" or type(DmorphHelper_GetLook) ~= "function" then
		return
	end
	local f = want.face
	if f then
		local race, gender -- (not "x and f()": that keeps only f's first value)
		if M.DisplayRaceOf then
			race, gender = M.DisplayRaceOf(want.display)
		end
		if not race then
			local _, raceFile = UnitRace(token)
			if not want.display then
				race, gender = SKIN_RACES[raceFile or ""], UnitSex(token) == 3 and 1 or 0
			end -- (a model that isn't a race has no face to paint)
		end
		if race ~= f.race or gender ~= f.gender then
			f = nil
		end
	end
	local ok, a, b, c, d, e = pcall(DmorphHelper_GetLook, token)
	if not (ok and type(a) == "number") then
		return
	end
	if f then
		if not done.faceOn then
			done.faceReal = { a, b, c, d, e }
		end
		if a ~= f[1] or b ~= f[2] or c ~= f[3] or d ~= f[4] or e ~= f[5] then
			pcall(DmorphHelper_SetLook, token, f[1], f[2], f[3], f[4], f[5])
		end
		done.faceOn = true
	elseif done.faceOn then
		local r = done.faceReal
		if r and (a ~= r[1] or b ~= r[2] or c ~= r[3] or d ~= r[4] or e ~= r[5]) then
			pcall(DmorphHelper_SetLook, token, r[1], r[2], r[3], r[4], r[5])
		end
		done.faceOn, done.faceReal = nil, nil
	end
end

-- Shared party tricks (4.1.0) ------------------------------------------------------------------
-- User: "ALL RUN ALL SHARE IF CHOSEN": a DMorph user who starts a trick sends "T <key>" (when "Share my party
-- tricks" is ticked), and every DMorph user who sees them plays it on them with their own random picks: spins
-- go round and round, shows (disco, wobble) run their beats. A spin's last pick stays until their real look
-- (the one they landed on) arrives. Time-lapse and the weather party change this PC's own sky for their length.
local fxRun = {} -- name -> { key, step, steps, delay, grow, wait, sky }
local FX_KEEP = 4 -- a landed spin stays this long at most, waiting for their look

local function TricksShared()
	return Sharing() and not M.GetAccount().shareTricksOff
end

function M.GetShareTricks()
	return not M.GetAccount().shareTricksOff
end

function M.SetShareTricks(on)
	M.GetAccount().shareTricksOff = (not on) or nil
	if on then
		return true, "Other DMorph users now see your party tricks."
	end
	return true, "Your party tricks stay on your screen."
end

function M.ShareTrick(key, length)
	if TricksShared() then
		timers.trick = key
		timers.trickLength = length -- (4.3.0) a timed spin: receivers run it as long, random speed
	end
end

-- Shared target morphs (4.4.0, TargetMorph.lua): "C <guid> <display> <items>", display 0 = their own look back.
-- "Share + see target morphs" in the Sharing menu (DmorphOctoAccount.shareTargetsOff) turns both ways off.
local function TargetsShared()
	return Sharing() and not M.GetAccount().shareTargetsOff
end

function M.GetShareTargets()
	return not M.GetAccount().shareTargetsOff
end

function M.SetShareTargets(on)
	M.GetAccount().shareTargetsOff = (not on) or nil
	if on then
		return true, "Target morphs are shared: other DMorph users see yours, you see theirs."
	end
	return true, "Target morphs stay on your screen, and you don't see other people's."
end

local function TargetText(guid, display, items)
	local parts = {}
	for slot = 1, 19 do
		if items and items[slot] then
			table.insert(parts, string.char(96 + slot) .. Encode(items[slot]))
		end
	end
	return "C " .. guid .. " " .. Encode(display or 0) .. " " .. (table.getn(parts) > 0 and table.concat(parts) or "-")
end

function M.ShareTargetMorph(guid, display, items)
	if TargetsShared() then
		timers.targets = timers.targets or {}
		timers.targets[guid] = TargetText(guid, display, items)
	end
end

local function ReadTarget(rest)
	if not (Seeing() and not M.GetAccount().shareTargetsOff and M.Target) then
		return
	end
	local _, _, guid, displayText, itemText = strfind(rest or "", "^(0x%x+) (%w+) ?(%S*)$")
	if not guid or guid == M.Target.MyGuid() then
		return
	end
	local display = 0
	if Decode(displayText) ~= 0 then
		display = Display(displayText)
		if not display then
			return -- a model this PC doesn't have
		end
	end
	local items
	for letter, id in string.gfind(itemText or "", "([a-s])([0-9A-Z]+)") do
		local item = Decode(id)
		if item and item >= 0 and item < VIRTUAL_FROM then
			items = items or {}
			items[string.byte(letter) - 96] = item
		end
	end
	M.Target.ApplyRemote(guid, display, items)
end

local function StartFx(name, key, length)
	local T = M.Tricks
	local peer = peers[name]
	if not (T and T.Beats and peer and Seeing()) then
		return
	end
	local steps, delay, grow, trick = T.Beats(key)
	if not steps then
		return
	end
	local run = { key = key, step = 0, steps = steps, delay = delay, grow = grow, wait = 0 }
	if length and grow > 1 and T.RandomBeat then
		run.length, run.time, run.delay = length, 0, T.RandomBeat()
	end
	if (key == "timelapse" or key == "weather") and not (T.IsRunning and T.IsRunning()) and M.HasHelper and M.HasHelper() then
		run.sky = { trick = trick, step = 0 }
		pcall(trick.start, run.sky)
	elseif not T.REMOTE[key] then
		return
	end
	local old = fxRun[name]
	if old and old.sky and old.sky.trick.finish then
		pcall(old.sky.trick.finish, old.sky)
	end
	fxRun[name] = run
end

local function EndFx(name, run)
	fxRun[name] = nil
	if run.sky and run.sky.trick.finish then
		pcall(run.sky.trick.finish, run.sky)
	end
	local peer = peers[name]
	if peer and peer.fx then
		peer.fx = nil
		peer.version = peer.version + 1
	end
end

local fxClock
local function RunFx()
	local elapsed = clock - (fxClock or clock)
	fxClock = clock
	for name, run in pairs(fxRun) do
		local peer = peers[name]
		if not peer then
			EndFx(name, run)
		elseif run.landed then
			if clock > run.landed then
				EndFx(name, run)
			end
		else
			run.wait = run.wait - elapsed
			if run.length then
				run.time = run.time + elapsed
			end
			if run.wait <= 0 then
				run.step = run.step + 1
				if run.sky then
					run.sky.step = run.step
					pcall(run.sky.trick.step, run.sky)
				else
					local ok, fx = pcall(M.Tricks.REMOTE[run.key], run.step)
					if ok and type(fx) == "table" then
						peer.fx = fx
						peer.version = peer.version + 1
					end
				end
				if run.length then
					run.delay = M.Tricks.RandomBeat()
				else
					run.delay = run.delay * run.grow
				end
				run.wait = run.delay
				if (run.length and run.time >= run.length) or (not run.length and run.step >= run.steps) then
					local spin = run.grow > 1
					if spin and not run.sky then
						run.landed = clock + FX_KEEP -- the pick stays until their look comes
					else
						EndFx(name, run)
					end
				end
			end
		end
	end
end

-- A peer's look with their running trick on top.
local function WithFx(peer)
	local fx = peer.fx
	if not fx then
		return peer
	end
	local want = {}
	for k, v in pairs(peer) do
		want[k] = v
	end
	if fx.display then
		want.display = fx.display
		want.face = nil
	end
	if fx.items then
		want.items = fx.items
	end
	if fx.mount then
		want.mount = fx.mount
	end
	if fx.glows then
		want.glows = fx.glows
	end
	if fx.scale then
		want.scale = fx.scale
	end
	return want
end

-- Puts a player's look on them. `force` sets every part again, for a player
-- the game has just built afresh (their morph is gone on our screen). -> false when this token didn't work.
local function ApplyTo(name, token)
	local peer = peers[name]
	local want = NONE
	if peer and Seeing() then
		want = WithFx(peer)
	end
	local done = applied[name]
	if not done and want == NONE then
		return
	end
	local ok, shown = pcall(UnitDisplayInfo, token)
	-- A duel starting or ending: everything again, the other way.
	local flip = done and (done.viaHelper and true or false) ~= UseHelper(token, done)
	local force = not done or done.away or flip or (ok and want.display and shown ~= want.display and not done.viaHelper)
	if not force and done.version == want.version and not done.weaponWait then
		done.scan = scanID
		-- What the server may have written over: every scan, else 3D armour and glows would be gone for a moment
		-- whenever their buffs or weapons change.
		KeepBody(token, want, done, false)
		KeepFace(token, want, done)
		KeepGlows(token, want, done)
		KeepExtra(token, want, done)
		return
	end
	done = done or { items = {} }
	if force or want.display ~= done.display then
		local toRace, _, toPorted = nil, nil, nil
		if want.display and M.DisplayRaceOf then
			toRace, _, toPorted = M.DisplayRaceOf(want.display)
		end
		if not (toRace and toPorted) then
			LeaveBody(token, done)
		end
		local worked = SetBody(token, want.display, done)
		if IsGUID(token) then
			guidWorks = worked
		end
		if not worked then
			return false
		end
		done.display = want.display
	end
	KeepBody(token, want, done, force)
	KeepFace(token, want, done)
	done.weaponWait = nil
	for slot = 1, 19 do
		local item = want.items[slot]
		-- A weapon held or sheathed their way: a copy (their weapon while it waits).
		local way = want.weapons and want.weapons[slot]
		if item and way and M.PeerWeaponID then
			local wait
			item, wait = M.PeerWeaponID(slot, item, way[1], way[2])
			if wait then
				done.weaponWait = true
			end
		end
		if item and M.MapAlias then
			item = M.MapAlias(item)
		end
		if slot == 19 and not item and M.CoversTabard and M.CoversTabard(want.items[6]) then
			item = 0 -- their waist cloth hangs where the tabard is
		end
		if item ~= done.items[slot] or (force and item) then
			if SetGear(token, slot, item, done) then
				done.items[slot] = item
			end
		end
	end
	local mount = want.mount
	if mount and not Steady(token) then
		mount = done.mount
	end
	if (mount ~= done.mount or (force and mount)) and type(SetUnitMountDisplayID) == "function" then
		if Call(SetUnitMountDisplayID, token, mount) then
			done.mount = mount
		end
	end
	-- Their size, through DmorphHelper (which every DMorph user may not have):
	-- their own size is read first, to put back when they go back to it.
	local scale = want.scale
	if (scale ~= done.scale or (force and scale)) and type(DmorphHelper_SetScale) == "function" then
		if scale and not done.scale then
			local ok, real = pcall(DmorphHelper_GetScale, token)
			done.scaleReal = ok and type(real) == "number" and real or 1
		end
		if Call(DmorphHelper_SetScale, token, scale or done.scaleReal or 1) then
			done.scale = scale
		end
	end
	KeepGlows(token, want, done)
	KeepExtra(token, want, done)
	-- Their picked missile (DmorphHelper v19 keeps one per player GUID).
	if (want.shot ~= done.shot or (force and want.shot)) and type(DmorphHelper_SetUnitShotVisual) == "function" then
		if Call(DmorphHelper_SetUnitShotVisual, token, want.shot or 0) then
			done.shot = want.shot
		end
	end
	done.version, done.scan, done.away = want.version, scanID, nil
	if want == NONE and not done.display and not done.mount and not next(done.items) and not done.scale and not done.shot
		and not (done.glows and next(done.glows)) and not (done.extraSlots and next(done.extraSlots))
		and not done.pRace and not done.faceOn then
		applied[name] = nil
	else
		applied[name] = done
	end
end

-- Asks a player for their look; with the fingerprint we have, they only
-- send it all if it changed.
local function Ask(name, print)
	if not queued[name] then
		table.insert(queue, name)
	end
	queued[name] = print or true
end

local function Unask(name)
	if queued[name] then
		queued[name] = nil
		for i = 1, table.getn(queue) do
			if queue[i] == name then
				table.remove(queue, i)
				break
			end
		end
	end
end

-- Stores a player's look (new or remembered); returns the peer.
local function SetPeer(name, look, guid, confirmed)
	local peer = peers[name]
	if not peer then
		if peerCount >= MAX_PEERS then
			return
		end
		peerCount = peerCount + 1
	end
	look.guid = guid or (peer and peer.guid)
	look.scale = peer and peer.scale -- a full look message sets it again after
	look.glows = peer and peer.glows -- (the same for weapon glows)
	look.weapons = peer and peer.weapons
	look.extra = peer and peer.extra
	look.shot = peer and peer.shot
	look.face = peer and peer.face
	look.version = (peer and peer.version or 0) + 1
	look.heard = confirmed and clock or -1000
	look.confirmed = confirmed
	peers[name] = look
	if confirmed then
		Cache()[name] = { look = look.look, guid = look.guid, seen = time() }
	end
	return look
end

local function DropPeer(name)
	if M.PvP and M.PvP.SetShared then
		M.PvP.SetShared(name, nil) -- (4.1.0) their shared rules go with them
	end
	if peers[name] then
		peers[name] = nil
		peerCount = peerCount - 1
	end
	Cache()[name] = nil
	audience[name] = nil
end

-- A player we heard from earlier, maybe in another session.
local function Remembered(name)
	local entry = Cache()[name]
	if entry then
		local _, _, d, m, it, ported = strfind(entry.look, "^(%S+) (%S+) (%S+) ?(%S*)$")
		local look = MakeLook(d, m, it, ported)
		if look then
			return SetPeer(name, look, entry.guid, false)
		end
		Cache()[name] = nil
	end
end

-- A unit token: put a known player's look on, or ask about a new face. Several tokens may be the same player: a scan
-- does each player once (their look first, and once more if only a later token shows they are in range).
local visits = {} -- name -> the scan that had them, + 0.5 when they were in range
local scanning, scanAll = false, false -- (a target or mouseover event isn't a scan: that player is done at once)
local function Visit(token, inView)
	local ok, isPlayer = pcall(UnitIsPlayer, token)
	if not (ok and isPlayer) then
		return
	end
	-- A group member far away has a token but no model to morph.
	local seen, visible = pcall(UnitIsVisible, token)
	if seen and not visible then
		return
	end
	local name = UnitName(token)
	if not name or name == UnitName("player") then
		return
	end
	local at = scanning and visits[name]
	if at == scanID + 0.5 then
		return
	end
	local first = at ~= scanID
	if scanning then
		visits[name] = scanID
	end
	local peer = peers[name]
	if not peer and Seeing() and UnitIsPlayer(token) then
		peer = Remembered(name)
	end
	local back = not applied[name] or applied[name].away
	if scanning and not scanAll and peer and peer.confirmed and not back then
		-- Nothing to ask or tell them: that waits for the second's full look.
		visits[name] = ApplyTo(name, token) ~= false and scanID + 0.5 or nil
		return
	end
	-- Looks go on whatever the distance; messages only go to players in range.
	-- (4.1.0) a player the helper lists is in view: near enough to hear from and tell (user: "morphs dont need
	-- hover ... out of group ... shares as much as poss").
	local near = inView or Near(token)
	if near and scanning then
		visits[name] = scanID + 0.5
	end
	if peer or applied[name] then
		if first and ApplyTo(name, token) == false and scanning then
			visits[name] = nil -- the next token may work
		end
		if peer and near then
			audience[name] = clock -- they can see us too
			if inView and back and peer.guid and not Near(token) then
				back = false -- in view but not close: not asked for having been away
			end
			if (back or not peer.confirmed) and clock - peer.heard > RECHECK
				and clock - (asked[name] or -1000) > RECHECK then
				Ask(name, peer.print) -- in case they changed while away
			end
		end
	elseif near and (inView or token == "target" or token == "mouseover" or GroupToken(token))
		and Seeing() and UnitIsPlayer(token) and not KnownWithout(name)
		and (not asked[name] or clock - asked[name] > ASK_AGAIN) then
		Ask(name)
	end
end

-- Whether a player wears a look of ours or may get one (known now or from an earlier session).
local function HasLook(name)
	return peers[name] or applied[name] or Cache()[name]
end

-- Every shared look goes on again in full at the next scan (PvP.lua took everybody's off).
function M.ShowSharedAgain()
	for _, done in pairs(applied) do
		done.away = true
	end
end

local function Scan()
	if type(SetUnitDisplayID) ~= "function" then
		return
	end
	scanID = scanID + 1
	scanning, scanAll = true, clock >= (timers.list or 0)
	if scanAll then
		timers.list = clock + LIST_GAP
		ReadGroup()
	end
	-- Tokens that stay with their player first (mount skins only go on through those).
	for i = 1, group.size do
		local name = group.names[i]
		if name and (scanAll or HasLook(name)) then
			Visit(group.tokens[i])
		end
	end
	-- (4.1.0) every other player in view, from DmorphHelper v38 (no target or mouseover needed).
	local guids, count = M.PlayersInView()
	for i = 1, count or 0 do
		local name = NameInView(guids[i])
		if name and scanAll then
			inView[name] = clock
			Visit(guids[i], true)
		elseif name and HasLook(name) then
			Visit(guids[i])
		end
	end
	if not guids or count >= VIEW_FULL then
		-- Without that list: the GUIDs we know. Without SuperWoW a GUID isn't a unit token, and UnitName finds nothing.
		for name, peer in pairs(peers) do
			if peer.guid and visits[name] ~= scanID + 0.5 then
				local found, unitName = pcall(UnitName, peer.guid)
				if found and unitName == name then
					Visit(peer.guid)
				end
			end
		end
	end
	Visit("target")
	Visit("mouseover")
	Visit("targettarget")
	if group.tokens == PARTY then
		for i = 1, 4 do
			if group.names[i] then
				Visit(PARTY_TARGETS[i])
			end
		end
	end
	scanning = false
	-- Anyone we didn't see this time may be rebuilt without their look when
	-- we next do, so it goes on again in full then.
	for _, done in pairs(applied) do
		if done.scan ~= scanID then
			done.away = true
		end
	end
end

-- Sends the waiting questions, one message per way.
local function AskQueued()
	local byWay, n = {}, 0
	while table.getn(queue) > 0 and n < MAX_ASK do
		local name = table.remove(queue, 1)
		local print = queued[name]
		queued[name] = nil
		asked[name] = clock
		if not peers[name] then
			pending[name] = clock
		end
		local way = Way(name)
		byWay[way] = byWay[way] or {}
		if print == true then
			table.insert(byWay[way], name)
		else
			table.insert(byWay[way], name .. ":" .. print)
		end
		n = n + 1
	end
	for way, names in pairs(byWay) do
		Send("Q " .. table.concat(names, ","), way)
	end
end

-- Messages from other clients ---------------------------------------------------

-- A player's size from a message's "s<percent>" token (none: normal size).
-- Clients before 2.6 send no token and ignore it.
local function SizeOf(token)
	local _, _, pct = strfind(token or "", "^s(%d+)$")
	pct = tonumber(pct)
	-- At most twice as big (a 10x player's click box covered a raid, review 26 Nov), at least half.
	if pct and pct >= 50 and pct <= 200 and pct ~= 100 then
		return pct / 100
	end
end

-- A player's weapon glows from a "g..." token: slot -> enchant ID, only the ones
-- this PC can show (M.IsKnownGlow), and a key to compare them by; nil for none.
local function GlowsOf(token)
	local _, _, list = strfind(token or "", "^g([p-r0-9A-Z]+)$")
	if not list then
		return nil
	end
	local glowsOut, keyParts = {}, {}
	for letter, id in string.gfind(list, "([p-r])([0-9A-Z]+)") do
		local enchant = Decode(id)
		if enchant and enchant < 1000000 and M.IsKnownGlow and M.IsKnownGlow(enchant) then
			local slot = string.byte(letter) - 96
			glowsOut[slot] = enchant
			table.insert(keyParts, slot .. ":" .. enchant)
		end
	end
	if table.getn(keyParts) == 0 then
		return nil
	end
	glowsOut.key = table.concat(keyParts, ",")
	return glowsOut
end

local function SetPeerGlows(name, glowsIn)
	local peer = peers[name]
	if peer and (peer.glows and peer.glows.key) ~= (glowsIn and glowsIn.key) then
		peer.glows = glowsIn
		peer.version = peer.version + 1
		Scan()
	end
end

-- How a player's weapons are held and sheathed, from a "w..." token: slot ->
-- { style, sheath }, and a key to compare by; nil for none.
local WAY_STYLE, WAY_SHEATH = { o = "one", t = "two" }, { b = "back", s = "side" }
local function WeaponsOf(token)
	local _, _, list = strfind(token or "", "^w([pqots%-b]+)$")
	if not list then
		return nil
	end
	local out, keyParts = {}, {}
	for letter, style, sheath in string.gfind(list, "([pq])([ot%-])([bs%-])") do
		if style ~= "-" or sheath ~= "-" then
			out[string.byte(letter) - 96] = { WAY_STYLE[style], WAY_SHEATH[sheath] }
			table.insert(keyParts, letter .. style .. sheath)
		end
	end
	if table.getn(keyParts) == 0 then
		return nil
	end
	out.key = table.concat(keyParts)
	return out
end

local function SetPeerWeapons(name, weaponsIn)
	local peer = peers[name]
	if peer and (peer.weapons and peer.weapons.key) ~= (weaponsIn and weaponsIn.key) then
		peer.weapons = weaponsIn
		peer.version = peer.version + 1
		Scan()
	end
end

-- A player's extra wear from an "x..." token: the spell IDs this PC knows
-- as looks (at most EXTRA_MAX), and a key to compare by; nil for none.
local function ExtraOf(token)
	local _, _, list = strfind(token or "", "^x([0-9A-Z%-]+)$")
	if not list then
		return nil
	end
	local out, catalog = { key = "" }, M.GetExtraWearCatalog and M.GetExtraWearCatalog()
	for id in string.gfind(list, "[0-9A-Z]+") do
		local spell = Decode(id)
		if spell and catalog and catalog.byID[spell] and table.getn(out) < (M.EXTRA_MAX or 6) then
			table.insert(out, spell)
			out.key = out.key .. id .. "-"
		end
	end
	if not out[1] then
		return nil
	end
	return out
end

local function SetPeerExtra(name, extraIn)
	local peer = peers[name]
	if peer and (peer.extra and peer.extra.key) ~= (extraIn and extraIn.key) then
		peer.extra = extraIn
		peer.version = peer.version + 1
		Scan()
	end
end

-- (4.1.0) A player's skin, face and hair from a "k<race>.<gender>.<skin>-<face>-<style>-<colour>-<facial>"
-- token (base 36): the values and the body they fit; nil for none.
local function FaceOf(token)
	local _, _, r, g, a, b, c, d, e = strfind(token or "",
		"^k([0-9A-Z]+)%.([01])%.([0-9A-Z]+)%-([0-9A-Z]+)%-([0-9A-Z]+)%-([0-9A-Z]+)%-([0-9A-Z]+)$")
	if not r then
		return nil
	end
	local out = { Decode(a), Decode(b), Decode(c), Decode(d), Decode(e), race = Decode(r), gender = tonumber(g), key = token }
	for i = 1, 5 do
		if not out[i] or out[i] > 255 then
			return nil
		end
	end
	return out
end

local function SetPeerFace(name, faceIn)
	local peer = peers[name]
	if peer and (peer.face and peer.face.key) ~= (faceIn and faceIn.key) then
		peer.face = faceIn
		peer.version = peer.version + 1
		Scan()
	end
end

local function SetPeerSize(name, scale)
	local peer = peers[name]
	if peer and peer.scale ~= scale then
		peer.scale = scale
		peer.version = peer.version + 1
		Scan()
	end
end

-- A player's picked missile from a "b..." token (2.36.0): the spell visual in
-- base 36, only one this PC's client flies as a missile; nil for none.
local function ShotOf(token)
	local _, _, id = strfind(token or "", "^b([0-9A-Z]+)$")
	local visual = Decode(id)
	if not visual or visual == 0 or not M.GetShotCatalog then
		return nil
	end
	local catalog = M.GetShotCatalog()
	if not catalog.byID then
		catalog.byID = {}
		for i = 1, catalog.count do
			catalog.byID[catalog.ids[i]] = true
		end
	end
	return catalog.byID[visual] and visual or nil
end

local function SetPeerShot(name, shot)
	local peer = peers[name]
	if peer and peer.shot ~= shot then
		peer.shot = shot
		peer.version = peer.version + 1
		Scan()
	end
end

local function ReadLook(sender, rest)
	local _, _, d, m, it, guid, more = strfind(rest, "^(%S+) (%S+) (%S+) ?(%S*) ?(.*)$")
	local size, ported, glowToken, wayToken, extraToken, shotToken, faceToken, rulesToken
	for token in string.gfind(more or "", "%S+") do
		if strfind(token, "^r") then
			rulesToken = token
		elseif strfind(token, "^k") then
			faceToken = token
		elseif strfind(token, "^b") then
			shotToken = token
		elseif strfind(token, "^s%d+$") then
			size = token
		elseif strfind(token, "^P") then
			ported = token
		elseif strfind(token, "^g") then
			glowToken = token
		elseif strfind(token, "^w") then
			wayToken = token
		elseif strfind(token, "^x") then
			extraToken = token
		end
	end
	local glowsIn, weaponsIn, extraIn = GlowsOf(glowToken), WeaponsOf(wayToken), ExtraOf(extraToken)
	local look = MakeLook(d, m, it, ported)
	if not look then
		return
	end
	RulesToken(sender, rulesToken)
	local scale = SizeOf(size)
	if not strfind(guid or "", "^0x%x+$") then
		guid = nil
	end
	Unask(sender)
	Answered(sender)
	asked[sender] = clock
	local peer = peers[sender]
	if peer and peer.look == look.look then
		peer.heard, peer.guid = clock, guid or peer.guid
		if not peer.confirmed then
			peer.confirmed = true
			Cache()[sender] = { look = peer.look, guid = peer.guid, seen = time() }
		end
		SetPeerSize(sender, scale)
		SetPeerGlows(sender, glowsIn)
		SetPeerWeapons(sender, weaponsIn)
		SetPeerExtra(sender, extraIn)
		SetPeerShot(sender, ShotOf(shotToken))
		SetPeerFace(sender, FaceOf(faceToken))
		return
	end
	if SetPeer(sender, look, guid, true) then
		look.face = FaceOf(faceToken)
		look.scale = scale
		look.glows = glowsIn
		look.weapons = weaponsIn
		look.extra = extraIn
		look.shot = ShotOf(shotToken)
		Scan()
	end
end

-- Mounting or dismounting: only the mount part changed.
local function ReadMount(sender, m)
	local peer = peers[sender]
	if not (peer and peer.confirmed) then
		return
	end
	local look = MakeLook(peer.d, m, peer.it, peer.ported)
	if look and look.look ~= peer.look then
		SetPeer(sender, look, nil, true)
		Scan()
	end
end

-- "Nothing changed": confirms what we remember, else we ask for it all.
local function ReadPrint(sender, print, guid, size, glowToken, wayToken, extraToken, shotToken, faceToken)
	Unask(sender)
	Answered(sender)
	asked[sender] = clock
	local peer = peers[sender]
	if peer and peer.print == print then
		peer.heard = clock
		SetPeerSize(sender, SizeOf(size))
		SetPeerGlows(sender, GlowsOf(glowToken))
		SetPeerWeapons(sender, WeaponsOf(wayToken))
		SetPeerExtra(sender, ExtraOf(extraToken))
		SetPeerShot(sender, ShotOf(shotToken))
		SetPeerFace(sender, FaceOf(faceToken))
		if strfind(guid or "", "^0x%x+$") then
			peer.guid = guid
		end
		if not peer.confirmed then
			peer.confirmed = true
			Cache()[sender] = { look = peer.look, guid = peer.guid, seen = time() }
		end
	else
		asked[sender] = nil
		Ask(sender)
	end
end

-- A channel question is only answered for someone in our group or guild, or standing near us: anyone can join
-- the channel, and one question naming 20 players made each of them post every 3 s (review, 26 Nov).
local QUESTION_NAMES = 5
local function SenderNear(sender)
	-- (4.1.0) or in view (DmorphHelper v38 lists them): no target or mouseover needed
	if inGroup[sender] or inGuild[sender] or (inView[sender] and clock - inView[sender] < 5) then
		return true
	end
	for _, token in ipairs({ "target", "mouseover" }) do
		if UnitExists(token) and UnitName(token) == sender and Near(token) then
			return true
		end
	end
	return false
end

local function ReadQuestion(sender, rest, way)
	local me = UnitName("player")
	-- Questions about others still count (someone asked first); only our own answer needs the asker near.
	local mayAnswer = true
	if way == "CHANNEL" then
		local count = 0
		for _ in string.gfind(rest, "[^,]+") do count = count + 1 end
		mayAnswer = count <= QUESTION_NAMES and SenderNear(sender)
	end
	for entry in string.gfind(rest, "[^,]+") do
		local _, _, name, print = strfind(entry, "^([^:]+):?(.*)$")
		if name == me then
			if Sharing() and mayAnswer then
				audience[sender] = clock
				if print ~= "" and print == Fingerprint(OwnFull()) then
					replies[way] = replies[way] or "H"
				else
					replies[way] = "L"
				end
				local at = math.max(clock + 0.2 + math.random() * 0.8, (timers.replied or -100) + REPLY_GAP)
				if not timers.reply or timers.reply > at then
					timers.reply = at
				end
			end
		elseif way == "CHANNEL" and queued[name] and Way(name) == "CHANNEL" then
			-- Someone else asked first: the answer comes on the channel anyway
			-- (and if none comes, they have no DMorph).
			Unask(name)
			asked[name] = clock
			if not peers[name] then
				pending[name] = clock
			end
		end
	end
end

-- Shared PvP and Fun rules (4.1.0) ---------------------------------------------------------------
-- User: "ALL RUN ALL SHARE IF CHOSEN ... SHARE PVP IN THE DROP DOWN": with "Share my PvP + Fun rules" ticked, a
-- fingerprint of your live rules rides along in look messages ("r<print>"). A DMorph user who sees one they don't
-- have asks ("U <name>"), and gets them one rule a message: "R <print> <i>/<n> <rule>". Their PvP engine then runs
-- them next to its own (PvP.lua PV.EngineRules), under its own PvP and Fun switches. A look message without the
-- token takes them away. A rule: space-separated parts, a letter and a value each:
--   F fun (1) | W when | O who | C class | S spell (spaces as _) | I spell IDs (base 36, "-") | T seconds |
--   D model | M mount | X items (slot letter + base 36) | P player names (",") | E race.gender.five look values
local RULES_MAX = 12 -- rules sent per player
local rulesIn = {} -- name -> { print, n, got = { [i] = rule } }
local rulesAsked = {} -- name -> when we last asked
local rulesOut = { text = nil, print = "", list = {} } -- ours, worked out once a second

local function RulesShared()
	return Sharing() and not M.GetAccount().shareRulesOff
end

function M.GetShareRules()
	return not M.GetAccount().shareRulesOff
end

function M.SetShareRules(on)
	M.GetAccount().shareRulesOff = (not on) or nil
	if on then
		return true, "Other DMorph users now run your PvP and Fun rules."
	end
	return true, "Your PvP and Fun rules stay on your screen."
end

local function Clean(text)
	return (string.gsub(tostring(text or ""), "[^%w']", "_"))
end

local function RuleText(rule)
	local PV = M.PvP
	local look = PV.RuleLook(rule)
	local parts = {}
	if rule.fun then
		table.insert(parts, "F1")
	end
	table.insert(parts, "W" .. Clean(rule.when or "always"))
	table.insert(parts, "O" .. Clean(rule.who or "any"))
	if rule.class then
		table.insert(parts, "C" .. Clean(rule.class))
	end
	if rule.spell and rule.spell ~= "" then
		table.insert(parts, "S" .. strsub(Clean(rule.spell), 1, 40))
	end
	if rule.ids and rule.ids[1] then
		local ids = {}
		for i = 1, math.min(table.getn(rule.ids), 6) do
			table.insert(ids, Encode(rule.ids[i]))
		end
		table.insert(parts, "I" .. table.concat(ids, "-"))
	end
	if rule.seconds then
		table.insert(parts, "T" .. Encode(rule.seconds))
	end
	if look[0] then
		table.insert(parts, "D" .. Encode(look[0]))
	end
	if rule.mount then
		table.insert(parts, "M" .. Encode(rule.mount))
	end
	local items = {}
	for slot = 1, 19 do
		if look[slot] then
			table.insert(items, string.char(96 + slot) .. Encode(look[slot]))
		end
	end
	if items[1] then
		table.insert(parts, "X" .. table.concat(items))
	end
	if rule.players and rule.players[1] then
		local names = {}
		for i = 1, math.min(table.getn(rule.players), 8) do
			table.insert(names, Clean(rule.players[i]))
		end
		table.insert(parts, "P" .. table.concat(names, ","))
	end
	if look.race and look.l1 then
		table.insert(parts, "E" .. Encode(look.race) .. "." .. (look.gender or 0) .. "." .. Encode(look.l1) .. "-"
			.. Encode(look.l2) .. "-" .. Encode(look.l3) .. "-" .. Encode(look.l4) .. "-" .. Encode(look.l5))
	end
	return table.concat(parts, " ")
end

-- Whether two tables hold the same, and a copy of one (tables inside too).
local function Same(a, b)
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for k, v in pairs(a) do
		if not Same(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end
local function Copy(t)
	if type(t) ~= "table" then
		return t
	end
	local copy = {}
	for k, v in pairs(t) do
		copy[k] = Copy(v)
	end
	return copy
end

-- What a rule's text is made from besides the rule: the saved outfit's items, or you for a "Me" rule.
local function RuleSource(rule)
	if rule.lookName == "me" then
		return M.PvP.MeLook(GetTime())
	end
	local outfit = rule.outfit and M.GetOutfit(rule.outfit)
	return outfit and outfit.items
end

-- Whether our live rules are still the ones the texts were written from (rules are edited in place, so nothing
-- tells us; asked every second).
local function RulesUnchanged(rules)
	local seen, n = rulesOut.seen, 0
	if not seen then
		return false
	end
	for i = 1, table.getn(rules) do
		if M.PvP.Live(rules[i]) then
			n = n + 1
			if not seen[n] or not Same(rules[i], seen[n].rule) or not Same(RuleSource(rules[i]), seen[n].source) then
				return false
			end
		end
	end
	return not seen[n + 1]
end

-- Our live rules as texts, and their fingerprint ("" with none or sharing off).
local function OwnRules()
	local PV = M.PvP
	if not (RulesShared() and PV and PV.GetRules) then
		if rulesOut.print ~= "" then
			rulesOut.list, rulesOut.print = {}, ""
		end
		rulesOut.seen = nil
		return ""
	end
	local rules = PV.GetRules()
	if RulesUnchanged(rules) then
		return rulesOut.print
	end
	local list = {}
	rulesOut.seen = {}
	for i = 1, table.getn(rules) do
		if PV.Live(rules[i]) then
			table.insert(rulesOut.seen, { rule = Copy(rules[i]), source = Copy(RuleSource(rules[i])) })
		end
	end
	for i = 1, table.getn(rules) do
		local rule = rules[i]
		if PV.Live(rule) and table.getn(list) < RULES_MAX then
			local ok, text = pcall(RuleText, rule)
			if ok and text then
				table.insert(list, text)
			end
		end
	end
	rulesOut.list = list
	rulesOut.print = list[1] and Fingerprint(table.concat(list, "|")) or ""
	return rulesOut.print
end

local function OwnRulesToken()
	local print = rulesOut.print
	return print ~= "" and ("r" .. print) or ""
end

local WHEN_OK = { cd = true, aura = true, always = true, cast = true }
local WHO_OK = { enemy = true, friend = true, any = true, group = true }
local function ReadRule(text, sender)
	local rule = { on = true, shared = sender, items = {}, name = sender .. "'s rule" }
	for key, value in string.gfind(text, "(%u)(%S*)") do
		if key == "F" then
			rule.fun = true
		elseif key == "W" and WHEN_OK[value] then
			rule.when = value
		elseif key == "O" and WHO_OK[value] then
			rule.who = value
		elseif key == "C" then
			rule.class = strupper(value)
		elseif key == "S" then
			rule.spell = (string.gsub(value, "_", " "))
		elseif key == "I" then
			rule.ids = {}
			for id in string.gfind(value, "[0-9A-Z]+") do
				table.insert(rule.ids, Decode(id))
			end
		elseif key == "T" then
			rule.seconds = Decode(value)
		elseif key == "D" then
			rule.display = Display(value)
		elseif key == "M" then
			rule.mount = Display(value)
		elseif key == "X" then
			for letter, id in string.gfind(value, "([a-s])([0-9A-Z]+)") do
				local item = Decode(id)
				if item and item > 0 and item < VIRTUAL_FROM then
					rule.items[string.byte(letter) - 96] = item
				end
			end
		elseif key == "P" then
			rule.players = {}
			for name in string.gfind(value, "[^,]+") do
				table.insert(rule.players, name)
			end
		elseif key == "E" then
			local face = FaceOf("k" .. value)
			if face then
				rule.me = { race = face.race, gender = face.gender, look = { face[1], face[2], face[3], face[4], face[5] } }
			end
		end
	end
	if not rule.when or not rule.who then
		return nil
	end
	return rule
end

-- A look message's rules token: ask for rules we don't have; none = theirs come off.
RulesToken = function(sender, token)
	local _, _, print = strfind(token or "", "^r([0-9A-Z]+)$")
	local PV = M.PvP
	if not PV then
		return
	end
	if not print or not Seeing() then
		rulesIn[sender] = nil
		PV.SetShared(sender, nil)
		return
	end
	local have = rulesIn[sender]
	if have and have.print == print and have.done then
		return
	end
	if clock - (rulesAsked[sender] or -1000) > 30 then
		rulesAsked[sender] = clock
		timers.askRules = timers.askRules or {}
		timers.askRules[sender] = true
	end
end

local function ReadRules(sender, rest)
	local _, _, print, i, n, text = strfind(rest or "", "^(%S+) (%d+)/(%d+) (.*)$")
	i, n = tonumber(i), tonumber(n)
	if not (print and i and n and n >= 1 and n <= RULES_MAX and i <= n and Seeing()) then
		return
	end
	local have = rulesIn[sender]
	if not have or have.print ~= print then
		have = { print = print, n = n, got = {}, count = 0 }
		rulesIn[sender] = have
	end
	if not have.got[i] then
		have.got[i] = ReadRule(text, sender) or false
		have.count = have.count + 1
	end
	if have.count >= have.n and not have.done then
		have.done = true
		local list = {}
		for k = 1, have.n do
			if have.got[k] then
				table.insert(list, have.got[k])
			end
		end
		M.PvP.SetShared(sender, list[1] and list or nil)
	end
end

-- "U <name>": someone wants our rules: they go out one a message, on the way the question came.
local function RulesWanted(rest, way)
	if rest == UnitName("player") and rulesOut.print ~= "" then
		timers.rulesQueue = timers.rulesQueue or {}
		local n = table.getn(rulesOut.list)
		for i = 1, n do
			table.insert(timers.rulesQueue, { way = way, text = "R " .. rulesOut.print .. " " .. i .. "/" .. n .. " " .. rulesOut.list[i] })
		end
	end
end

local function Receive(sender, text, way)
	if not sender or sender == "" or sender == UnitName("player") then
		return
	end
	if (way == "PARTY" or way == "RAID" or way == "BATTLEGROUND") and not inGroup[sender] then
		ReadGroup() -- they joined a moment ago
	end
	local _, _, kind, rest = strfind(text or "", "^(%u) (.*)$")
	if kind == "L" then
		local run = fxRun[sender]
		if run and run.landed then
			EndFx(sender, run) -- the look they landed on
		end
		ReadLook(sender, rest)
	elseif kind == "R" then
		ReadRules(sender, rest)
	elseif kind == "U" then
		RulesWanted(rest, way)
	elseif kind == "T" then
		local _, _, key, length = strfind(rest or "", "^(%l+) ?(%d*)$")
		if key then
			length = tonumber(length)
			if length and (length < 1 or length > 300) then
				length = nil
			end
			StartFx(sender, key, length)
		end
	elseif kind == "C" then
		ReadTarget(rest)
	elseif kind == "M" then
		ReadMount(sender, rest)
	elseif kind == "H" then
		local _, _, print, guid, more = strfind(rest, "^(%S+) ?(%S*) ?(.*)$")
		if print then
			local size, glowToken, wayToken, extraToken, shotToken, faceToken, rulesToken
			for token in string.gfind(more or "", "%S+") do
				if strfind(token, "^r") then
					rulesToken = token
				elseif strfind(token, "^k") then
					faceToken = token
				elseif strfind(token, "^s%d+$") then
					size = token
				elseif strfind(token, "^g") then
					glowToken = token
				elseif strfind(token, "^w") then
					wayToken = token
				elseif strfind(token, "^x") then
					extraToken = token
				elseif strfind(token, "^b") then
					shotToken = token
				end
			end
			ReadPrint(sender, print, guid, size, glowToken, wayToken, extraToken, shotToken, faceToken)
			if peers[sender] then
				RulesToken(sender, rulesToken)
			end
		end
	elseif kind == "B" then
		-- Only the picked missile changed ("0": their weapon's own again).
		local peer = peers[sender]
		if peer and peer.confirmed then
			SetPeerShot(sender, ShotOf("b" .. rest))
		end
	elseif kind == "G" then
		-- Only the weapon glows changed ("-": none any more).
		local peer = peers[sender]
		if peer and peer.confirmed then
			SetPeerGlows(sender, GlowsOf(rest))
		end
	elseif kind == "X" then
		-- Only the extra wear changed ("-": none any more).
		local peer = peers[sender]
		if peer and peer.confirmed then
			SetPeerExtra(sender, ExtraOf("x" .. rest))
		end
	elseif kind == "W" then
		-- Only how the weapons are held/sheathed changed ("-": as they are).
		local peer = peers[sender]
		if peer and peer.confirmed then
			SetPeerWeapons(sender, WeaponsOf(rest))
		end
	elseif kind == "S" then
		-- Only the size changed.
		local peer = peers[sender]
		if peer and peer.confirmed then
			SetPeerSize(sender, SizeOf("s" .. rest))
		end
	elseif kind == "Q" then
		ReadQuestion(sender, rest, way)
	end
end

-- Your own changes ------------------------------------------------------------

-- Your size as a message token: "s150", or "" at normal size.
local function OwnSize()
	local scale = Sharing() and M.GetSharedScale and M.GetSharedScale()
	local pct = scale and math.floor(scale * 100 + 0.5) or 100
	if pct == 100 then
		return ""
	end
	return "s" .. pct
end

-- Your weapon glows as a message token: "gp1CE...", or "" with none picked.
local function OwnGlows()
	if not (Sharing() and M.GetSharedGlows) then
		return ""
	end
	local picked, parts = M.GetSharedGlows(), {}
	for slot = 16, 18 do
		if picked[slot] then
			table.insert(parts, string.char(96 + slot) .. Encode(picked[slot]))
		end
	end
	if table.getn(parts) == 0 then
		return ""
	end
	return "g" .. table.concat(parts)
end

-- How your weapons are held and sheathed as a message token: "wp-bqos",
-- or "" when they're as they are.
local WAY_CHAR = { one = "o", two = "t", back = "b", side = "s" }
local function OwnWeapons()
	if not (Sharing() and M.GetSharedWeapons) then
		return ""
	end
	local ways, parts = M.GetSharedWeapons(), {}
	for slot = 16, 17 do
		local way = ways[slot]
		if way then
			table.insert(parts, string.char(96 + slot) .. (WAY_CHAR[way[1] or ""] or "-") .. (WAY_CHAR[way[2] or ""] or "-"))
		end
	end
	if table.getn(parts) == 0 then
		return ""
	end
	return "w" .. table.concat(parts)
end

-- Your extra wear as a message token: "xBXT-H", or "" with none.
local function OwnExtra()
	if not (Sharing() and M.GetExtraWear) then
		return ""
	end
	local worn, parts = M.GetExtraWear(), {}
	for i = 1, table.getn(worn) do
		table.insert(parts, Encode(worn[i]))
	end
	if not parts[1] then
		return ""
	end
	return "x" .. table.concat(parts, "-")
end

-- Your picked missile as a message token: "b5Z" (spell visual in base 36), or "".
local function OwnShot()
	local shot = Sharing() and M.GetShot and M.GetShot()
	if not shot or shot == 0 then
		return ""
	end
	return "b" .. Encode(shot)
end

-- (4.1.0) Your skin, face and hair as a token (user: "SHARE EVERYTHING"): "k<race>.<gender>.<five values>",
-- the body race they are for. Only with DmorphHelper (it reads them).
local ownFace = {} -- the numbers it was last written from, and the text
local function OwnFace()
	if not (Sharing() and type(DmorphHelper_GetLook) == "function" and M.GetBodyRace) then
		return ""
	end
	local ok, a, b, c, d, e = pcall(DmorphHelper_GetLook, "player")
	local race, gender = M.GetBodyRace()
	if not (ok and type(a) == "number" and race and (gender == 0 or gender == 1)) then
		return ""
	end
	-- Asked every second: written again only when a number changed.
	local o = ownFace
	if o.race ~= race or o.gender ~= gender or o[1] ~= a or o[2] ~= b or o[3] ~= c or o[4] ~= d or o[5] ~= e then
		o.race, o.gender, o[1], o[2], o[3], o[4], o[5] = race, gender, a, b, c, d, e
		o.text = "k" .. Encode(race) .. "." .. gender .. "." .. Encode(a) .. "-" .. Encode(b) .. "-" .. Encode(c) .. "-" .. Encode(d) .. "-" .. Encode(e)
	end
	return o.text
end

local function OnChange()
	local d, m, it = OwnParts()
	if OwnExtra() ~= sent.x then
		timers.extra = timers.extra or clock + SETTLE
	end
	if OwnShot() ~= (sent.b or "") then
		timers.shot = timers.shot or clock + SETTLE
	end
	if OwnWeapons() ~= sent.w then
		timers.ways = timers.ways or clock + SETTLE
	end
	if OwnGlows() ~= sent.g then
		timers.glow = timers.glow or clock + SETTLE
	end
	-- Mounting and dismounting go out at once; other changes wait until
	-- they stand still a moment.
	if m ~= sent.m then
		timers.mount = timers.mount or clock
	end
	if OwnSize() ~= sent.s then
		timers.size = timers.size or clock + SETTLE
	end
	if OwnPorted() ~= sent.p then
		-- A ported mount or model: the whole look goes (old DMorph ignores that part).
		timers.first = timers.first or clock
		timers.send = math.min(timers.send or clock, clock)
		return
	end
	-- (4.1.0) a new skin, face or hair sends the whole look too
	if d ~= sent.d or it ~= sent.it or OwnFace() ~= (sent.k or "") or OwnRules() ~= (sent.r or "") then
		timers.first = timers.first or clock
		timers.send = math.min(clock + SETTLE, timers.first + MAX_WAIT)
	elseif timers.send then
		timers.send, timers.first = nil, nil -- changed back before it went out
	end
end

-- The size and glow tokens after the guid (size first: DMorph before 2.23 reads
-- the token after an H message's guid as the size, and skips one it can't read).
local function WithSize(text)
	local size = OwnSize()
	if size ~= "" then
		text = text .. " " .. size
	end
	local glow = OwnGlows()
	if glow ~= "" then
		text = text .. " " .. glow
	end
	local ways = OwnWeapons()
	if ways ~= "" then
		text = text .. " " .. ways
	end
	local extra = OwnExtra()
	if extra ~= "" then
		text = text .. " " .. extra
	end
	local shot = OwnShot()
	if shot ~= "" then
		text = text .. " " .. shot
	end
	local face = OwnFace()
	if face ~= "" then
		text = text .. " " .. face
	end
	local rules = OwnRulesToken()
	if rules ~= "" then
		text = text .. " " .. rules
	end
	return text
end

local function LookText()
	local text = WithSize("L " .. OwnLook() .. " " .. (GUIDOf("player") or "-"))
	local ported = OwnPorted()
	if ported ~= "" then
		text = text .. " " .. ported
	end
	return text
end

-- Tells everyone who needs it; that answers any waiting question too.
local function SendLook(ways)
	sent.d, sent.m, sent.it = OwnParts()
	sent.s = OwnSize()
	sent.p = OwnPorted()
	sent.g = OwnGlows()
	sent.w = OwnWeapons()
	sent.x = OwnExtra()
	sent.b = OwnShot()
	sent.k = OwnFace()
	sent.r = OwnRules()
	timers.send, timers.first, timers.mount, timers.size, timers.glow, timers.ways = nil, nil, nil, nil, nil, nil
	timers.extra, timers.shot = nil, nil
	local text = LookText()
	for way in pairs(ways) do
		Send(text, way)
		replies[way] = nil
	end
	-- (4.4.0) DMorph users who just arrived get our target morphs too (at most 8, so our look isn't held up)
	if TargetsShared() and M.Target then
		local n = 0
		for guid, a in pairs(M.Target.active) do
			if n < 8 then
				n = n + 1
				timers.targets = timers.targets or {}
				timers.targets[guid] = TargetText(guid, a.display, a.items)
			end
		end
	end
	if ways.CHANNEL then
		replies = {} -- everyone with DMorph is on it
	end
end

-- At most one message (to each way it needs) per pass, the most urgent first.
local function SendNext()
	if timers.next and clock < timers.next then
		return
	end
	if timers.mount and clock >= timers.mount then
		timers.mount = nil
		local _, m = OwnParts()
		if m ~= sent.m then
			sent.m = m
			for way in pairs(ChangeWays()) do
				Send("M " .. m, way)
			end
		end
	elseif timers.rulesQueue and timers.rulesQueue[1] then
		local m = table.remove(timers.rulesQueue, 1)
		Send(m.text, m.way)
	elseif timers.askRules and next(timers.askRules) then
		local name = next(timers.askRules)
		timers.askRules[name] = nil
		Send("U " .. name, Way(name))
	elseif timers.trick then
		local key = timers.trick
		local length = timers.trickLength
		timers.trick, timers.trickLength = nil, nil
		for way in pairs(ChangeWays()) do
			Send("T " .. key .. (length and (" " .. length) or ""), way)
		end
	elseif timers.targets and next(timers.targets) then
		local guid, text = next(timers.targets)
		timers.targets[guid] = nil
		for way in pairs(ChangeWays()) do
			Send(text, way)
		end
	elseif timers.send and clock >= timers.send then
		SendLook(ChangeWays())
	elseif timers.size and clock >= timers.size then
		timers.size = nil
		local size = OwnSize()
		if size ~= sent.s then
			sent.s = size
			for way in pairs(ChangeWays()) do
				Send("S " .. (size == "" and "100" or strsub(size, 2)), way)
			end
		end
	elseif timers.glow and clock >= timers.glow then
		timers.glow = nil
		local glow = OwnGlows()
		if glow ~= sent.g then
			sent.g = glow
			for way in pairs(ChangeWays()) do
				Send("G " .. (glow == "" and "-" or glow), way)
			end
		end
	elseif timers.extra and clock >= timers.extra then
		timers.extra = nil
		local extra = OwnExtra()
		if extra ~= sent.x then
			sent.x = extra
			for way in pairs(ChangeWays()) do
				Send("X " .. (extra == "" and "-" or strsub(extra, 2)), way)
			end
		end
	elseif timers.shot and clock >= timers.shot then
		timers.shot = nil
		local shot = OwnShot()
		if shot ~= (sent.b or "") then
			sent.b = shot
			for way in pairs(ChangeWays()) do
				Send("B " .. (shot == "" and "0" or strsub(shot, 2)), way)
			end
		end
	elseif timers.ways and clock >= timers.ways then
		timers.ways = nil
		local ways = OwnWeapons()
		if ways ~= sent.w then
			sent.w = ways
			for way in pairs(ChangeWays()) do
				Send("W " .. (ways == "" and "-" or ways), way)
			end
		end
	elseif timers.reply and clock >= timers.reply then
		timers.reply, timers.replied = nil, clock
		local look = OwnFull()
		for way, kind in pairs(replies) do
			replies[way] = nil
			if kind == "L" then
				Send(LookText(), way)
			else
				Send(WithSize("H " .. Fingerprint(look) .. " " .. (GUIDOf("player") or "-")), way)
			end
		end
	elseif table.getn(queue) > 0 and clock >= (timers.query or 0) then
		timers.query = clock + QUERY_GAP
		AskQueued()
	end
end

-- What is only needed for a while goes, so these lists don't grow all evening.
local function Tidy()
	for name, at in pairs(visits) do
		if at < scanID then
			visits[name] = nil
		end
	end
	for name, at in pairs(inView) do
		if clock - at > 5 then
			inView[name] = nil
		end
	end
	for name, at in pairs(asked) do
		if clock - at > ASK_AGAIN then
			asked[name] = nil
		end
	end
end

-- Remembered players who don't answer have stopped using DMorph, and new
-- faces who don't answer have none: neither is asked again for a day.
local function ForgetSilent()
	for name, peer in pairs(peers) do
		if not peer.confirmed and asked[name] and not queued[name] and clock - asked[name] > CONFIRM_WAIT then
			DropPeer(name)
			NoDmorph()[name] = time()
		end
	end
	for name, at in pairs(pending) do
		if clock - at > CONFIRM_WAIT then
			pending[name] = nil
			if not peers[name] then
				NoDmorph()[name] = time()
			end
		end
	end
end

local function Tick()
	if timers.join and clock >= timers.join then
		timers.join = nil
		JoinChannel()
		timers.ready = clock + READY_DELAY -- joining takes a moment
	end
	if next(fxRun) then
		RunFx()
	else
		fxClock = nil
	end
	if clock >= (timers.scan or 0) then
		timers.scan = clock + SCAN_GAP
		Scan()
	end
	if clock >= (timers.guild or 0) then
		timers.guild = clock + GUILD_GAP
		if IsInGuild and IsInGuild() and GuildRoster then
			pcall(GuildRoster)
		end
	end
	-- Nothing goes out before the channel is joined.
	if not (timers.ready and clock >= timers.ready) then
		return
	end
	if not timers.introduced then
		-- What we look like now is what everyone will learn by asking.
		timers.introduced = true
		sent.d, sent.m, sent.it = OwnParts()
		sent.s = OwnSize()
		sent.k = OwnFace()
		sent.r = OwnRules()
		timers.send, timers.first, timers.mount, timers.size = nil, nil, nil, nil
		timers.group = clock
	end
	-- (4.1.0) a new skin, face or hair (or rule) tells no listener: looked at once a second, and only then
	-- a change (OnChange each second would keep pushing a waiting look back)
	if clock >= (timers.selfCheck or 0) then
		timers.selfCheck = clock + 1
		if not timers.send and (OwnFace() ~= (sent.k or "") or OwnRules() ~= (sent.r or "")) then
			OnChange()
		end
	end
	if timers.group and clock >= timers.group and not (timers.next and clock < timers.next) then
		-- Only the group hears it: anyone else asks when they see us.
		timers.group = nil
		local group = GroupChannel()
		if group then
			Send(LookText(), group)
		end
	end
	SendNext()
	if clock >= (timers.silent or 0) then
		timers.silent = clock + 1
		ForgetSilent()
	end
	if clock >= (timers.tidy or 0) then
		timers.tidy = clock + 60
		Tidy()
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:RegisterEvent("PARTY_MEMBERS_CHANGED")
frame:RegisterEvent("RAID_ROSTER_UPDATE")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:SetScript("OnEvent", function()
	scanning = false -- (should a scan have broken off)
	if event == "CHAT_MSG_CHANNEL" then
		-- arg9 is the channel's name, arg4 the same with its number.
		if OurChannel(arg9) or OurChannel(arg4) then
			local _, _, text = strfind(arg1 or "", "^" .. TAG .. " (.*)$")
			if text then
				Receive(arg2, text, "CHANNEL")
			end
		end
	elseif event == "CHAT_MSG_ADDON" then
		if arg1 == TAG then
			Receive(arg4, arg2, arg3)
		end
	elseif event == "PLAYER_TARGET_CHANGED" then
		Visit("target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		Visit("mouseover")
	elseif event == "GUILD_ROSTER_UPDATE" then
		ReadGuild()
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- After each loading screen everyone around is built afresh, and we
		-- rejoin if needed.
		for _, done in pairs(applied) do
			done.away = true
		end
		timers.join = clock + JOIN_DELAY
		timers.guild = clock + 1
		Cache() -- forgets old looks
	else
		ReadGroup()
	end
end)
frame:SetScript("OnUpdate", function()
	clock = clock + arg1
	this.wait = (this.wait or 0) - arg1
	if this.wait <= 0 then
		this.wait = TICK
		Tick()
	end
end)

M.RegisterListener(OnChange)

-- Settings and chat command -------------------------------------------------------

-- Whether you share and see, how many players with DMorph you know of, how
-- many of them are morphed, whether GUIDs work as tokens (nil: untried), and
-- how many messages went out on the channel and hidden.
function M.GetShareStatus()
	local morphed = 0
	for _, peer in pairs(peers) do
		if peer.display or peer.mount or next(peer.items) then
			morphed = morphed + 1
		end
	end
	return Sharing(), Seeing(), peerCount, morphed, guidWorks, counts.channel, counts.hidden
end

function M.SetSharing(on)
	M.GetAccount().shareOff = (not on) or nil
	-- The others hear at once, so they take your morph off when you stop.
	OnChange()
	timers.send = clock
	if on then
		return true, "Other DMorph users now see your morph."
	end
	return true, "Other DMorph users no longer see your morph."
end

function M.SetSeeing(on)
	M.GetAccount().othersOff = (not on) or nil
	-- Looks come off (or go on) as their players come by.
	for _, done in pairs(applied) do
		done.away = true
	end
	Scan()
	if on then
		return true, "You now see other DMorph users' morphs."
	end
	return true, "You no longer see other DMorph users' morphs (they come off as you see each player)."
end

local function Report(ok, message)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99DMorph|r: " .. DmorphOcto_T(message))
end

M.commands.share = function(args)
	local first, second = strlower(args[1] or ""), strlower(args[2] or "")
	if first == "on" or first == "off" then
		return Report(M.SetSharing(first == "on"))
	elseif first == "others" and (second == "on" or second == "off") then
		return Report(M.SetSeeing(second == "on"))
	end
	local sharing, seeing, known, morphed, guids, onChannel, hidden = M.GetShareStatus()
	local guidText = "not tried yet"
	if guids == true then
		guidText = "yes, nearby players show without a target"
	elseif guids == false then
		guidText = "no, target or mouse over players to show them"
	end
	Report(true, "Others see your morph: " .. (sharing and "on" or "off") .. ". You see theirs: "
		.. (seeing and "on" or "off") .. ". DMorph users seen: " .. known .. " (" .. morphed .. " morphed).")
	Report(true, "SuperWoW GUIDs: " .. guidText .. ".")
	Report(true, "Messages sent this session: " .. onChannel .. " on the channel, " .. hidden
		.. " hidden to your group or guild.")
	Report(true, "Usage: .share on/off, .share others on/off. Only friendly players can be morphed.")
end
