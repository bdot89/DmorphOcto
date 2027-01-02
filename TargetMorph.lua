-- Target morphs (4.4.0) ------------------------------------------------------------------------------
-- User, 16 Dec 2026: "a party trick that we can change players and all users see so we could change a
-- friendly NPC to something quick of our choice and one thats random we can choose enemies bosses
-- anything! can be turned off in share options ... WE CAN TARGET WHAT WE WANT CHANGE IT TO WHAT WE WANT
-- EVEN OUR OWN LOOK EASILY AND FAST".
-- Your target (player, NPC, enemy, boss) gets a model through DmorphHelper v39's DmorphHelper_SetUnitDisplay
-- (held per GUID, NPCs too); a player target that gets "my look" also gets your gear (SetUnitItem). Other DMorph
-- users get "C <guid> <display> <items>" (Share.lua) and see it too. Only on screens with DMorph: the server and
-- everyone else see the real thing.

local M = DmorphOcto
local TM = { active = {}, remote = {}, listeners = {} }
M.Target = TM
TM.NEED = 39 -- the helper version that morphs NPCs
TM.MAX = 40 -- target morphs kept (and shared again to new DMorph users) at once

local function Changed()
	for i = 1, table.getn(TM.listeners) do
		TM.listeners[i]()
	end
end

function TM.OnChange(fn)
	table.insert(TM.listeners, fn)
end

function TM.Ready()
	if type(DmorphHelper_SetUnitDisplay) ~= "function" or type(DmorphHelper_Version) ~= "function" then
		return false
	end
	local ok, version = pcall(DmorphHelper_Version)
	return ok and (tonumber(version) or 0) >= TM.NEED
end

-- Your own GUID (SuperWoW), so a target morph sent about you is left alone.
function TM.MyGuid()
	local _, guid = UnitExists("player")
	return guid
end

-- The target's GUID (SuperWoW's UnitExists), or nil and why not.
function TM.TargetGuid()
	if not UnitExists("target") then
		return nil, "Target something first: a player, an NPC, an enemy, a boss."
	end
	local _, guid = UnitExists("target")
	if type(guid) ~= "string" or not strfind(guid, "^0x%x+$") then
		return nil, "Morphing your target needs SuperWoW (run the Octo Installer)."
	end
	return guid
end

-- Ok to morph the target? true, or false and why not. "self" when it's you.
function TM.Check()
	if not TM.Ready() then
		return false, "Morphing your target needs DmorphHelper v" .. TM.NEED .. " or newer (run the Octo Installer, then restart the game)."
	end
	if UnitExists("target") and UnitIsUnit("target", "player") then
		return "self"
	end
	local guid, err = TM.TargetGuid()
	if not guid then
		return false, err
	end
	if guid == TM.MyGuid() then
		return "self"
	end
	return true
end

-- Puts a model (and, on a player, gear) on a GUID: only on this screen. display 0 = their own look.
function TM.Apply(guid, display, items)
	local ok = pcall(DmorphHelper_SetUnitDisplay, guid, display or 0)
	if items and type(DmorphHelper_SetUnitItem) == "function" then
		for slot, item in pairs(items) do
			pcall(DmorphHelper_SetUnitItem, guid, slot, display and display > 0 and item or 0)
		end
	end
	return ok
end

local function Count(list)
	local n = 0
	for _ in pairs(list) do
		n = n + 1
	end
	return n
end

-- What you look like now: your model (morph or own body) and the gear you show.
function TM.MyLook()
	local display, shown = M.GetSharedLook()
	if not display then
		local race, gender = M.GetNative()
		local r = race and M.RACES[race]
		display = r and (gender == 1 and r.female or r.male)
	end
	local items = {}
	for slot = 1, 19 do
		local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
		local _, _, id = strfind(link or "", "item:(%d+)")
		if id then
			items[slot] = tonumber(id)
		end
	end
	for slot, id in pairs(shown or {}) do
		items[slot] = id -- your item morphs (0 = hidden)
	end
	return display, items
end

-- A model by number or name: id, name. Exact name first, then the first name that contains it.
function TM.Find(text)
	text = string.gsub(text or "", "^%s*(.-)%s*$", "%1")
	if text == "" then
		return nil
	end
	local id = tonumber(text)
	if id then
		local name = M.GetDisplayName(id)
		if name then
			return id, name
		end
		return nil
	end
	local want = strlower(text)
	local all = M.GetCreatureCatalog()
	local first
	for i = 1, all.count do
		if all.lower[i] == want then
			return all.ids[i], all.names[i]
		end
		if not first and strfind(all.lower[i], want, 1, true) then
			first = i
		end
	end
	if first then
		return all.ids[first], all.names[first]
	end
end

-- Morphs your target. items only for a player target (your gear with "my look"). Returns ok, message.
function TM.Set(display, label, items)
	local ok, err = TM.Check()
	if not ok then
		return false, err
	end
	if not display or display <= 0 then
		return false, "Pick a model first."
	end
	if ok == "self" then
		return M.SetDisplay(display)
	end
	local guid = TM.TargetGuid()
	local name = UnitName("target") or "Your target"
	if not UnitIsPlayer("target") then
		items = nil -- NPCs have no gear slots
	end
	if not TM.active[guid] and Count(TM.active) >= TM.MAX then
		return false, "You have " .. TM.MAX .. " targets morphed: put some back first (Morph my target > Put everyone back)."
	end
	if not TM.Apply(guid, display, items) then
		return false, "The helper couldn't morph " .. name .. "."
	end
	TM.active[guid] = { display = display, items = items, name = name }
	if M.ShareTargetMorph then
		M.ShareTargetMorph(guid, display, items)
	end
	Changed()
	return true, name .. " is now " .. (label or M.GetDisplayName(display) or ("model " .. display)) .. "."
end

function TM.SetMine()
	local display, items = TM.MyLook()
	return TM.Set(display, "you", items)
end

function TM.SetRandom()
	local id, name = M.Tricks.RandomModel()
	if not id then
		return false, "No models in the pool."
	end
	return TM.Set(id, name)
end

function TM.SetByText(text)
	local id, name = TM.Find(text)
	if not id then
		return false, "No model called \"" .. tostring(text) .. "\" (a name, part of one, or a display ID)."
	end
	return TM.Set(id, name)
end

-- Their own look back: one GUID (nil = your target), or everyone you morphed.
function TM.Reset(guid)
	if not guid then
		local err
		guid, err = TM.TargetGuid()
		if not guid then
			return false, err
		end
	end
	local was = TM.active[guid]
	if not was then
		return false, "You haven't morphed them."
	end
	TM.Apply(guid, 0, was.items)
	TM.active[guid] = nil
	if M.ShareTargetMorph then
		M.ShareTargetMorph(guid, 0, was.items)
	end
	Changed()
	return true, was.name .. " has their own look back."
end

function TM.ResetAll()
	local n = 0
	for guid in pairs(TM.active) do
		TM.Reset(guid)
		n = n + 1
	end
	if n == 0 then
		return false, "Nobody is morphed."
	end
	return true, n .. " back to their own look."
end

-- Every target morph again, yours and those of others (PvP.lua took everybody's looks off).
function TM.ShowAgain()
	for guid, m in pairs(TM.active) do
		TM.Apply(guid, m.display, m.items)
	end
	for guid, m in pairs(TM.remote) do
		TM.Apply(guid, m.display, m.items)
	end
end

-- From another DMorph user (Share.lua): display 0 = theirs again.
function TM.ApplyRemote(guid, display, items)
	if not TM.Ready() then
		return
	end
	local had = TM.remote[guid]
	if display and display > 0 then
		TM.Apply(guid, display, items)
		TM.remote[guid] = { display = display, items = items }
	elseif had then
		TM.Apply(guid, 0, had.items or items)
		TM.remote[guid] = nil
	end
end

-- The tile's menu: what your target becomes.
function TM.MenuOptions()
	local options = {
		{ text = "My look (model + gear)", key = "me" },
		{ text = "Random (Pool: " .. M.Tricks.PoolName() .. ")", key = "random" },
		{ text = "Type a name or ID...", key = "type" },
	}
	local favourites = M.GetFavourites()
	local shown = 0
	for i = table.getn(favourites), 1, -1 do
		local f = favourites[i]
		if not f.mount and shown < 12 then
			shown = shown + 1
			table.insert(options, { text = "Favourite: " .. (M.GetDisplayName(f.id) or f.id), key = "id", id = f.id })
		end
	end
	table.insert(options, { text = "Their own look back", key = "reset" })
	if Count(TM.active) > 0 then
		table.insert(options, { text = "Put everyone back (" .. Count(TM.active) .. ")", key = "all" })
	end
	return options
end

function TM.Pick(option)
	if option.key == "me" then
		return TM.SetMine()
	elseif option.key == "random" then
		return TM.SetRandom()
	elseif option.key == "id" then
		return TM.Set(option.id)
	elseif option.key == "reset" then
		return TM.Reset()
	elseif option.key == "all" then
		return TM.ResetAll()
	elseif option.key == "type" then
		StaticPopup_Show("DMORPHOCTO_TARGET_MORPH")
		return true, "Type a model's name or display ID."
	end
end

StaticPopupDialogs["DMORPHOCTO_TARGET_MORPH"] = {
	text = "Morph your target into (a name, part of one, or a display ID):",
	button1 = TEXT(ACCEPT or "Accept"),
	button2 = TEXT(CANCEL or "Cancel"),
	hasEditBox = 1,
	maxLetters = 60,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
	OnAccept = function()
		local box = getglobal(this:GetParent():GetName() .. "EditBox")
		M.Report(TM.SetByText(box and box:GetText()))
	end,
	EditBoxOnEnterPressed = function()
		M.Report(TM.SetByText(this:GetText()))
		this:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function()
		this:GetParent():Hide()
	end,
}
