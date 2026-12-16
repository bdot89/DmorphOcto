-- Shop.lua (4.2.0, user 15 Dec 2026: "they should have a shop list in extras with all skins on and shop items").
-- The realm's shop (FrameXML Turtle_ShopUI in patch-5, addon prefix TW_SHOP) asks the server for its
-- categories and entries at every login; the answers come as CHAT_MSG_ADDON to every frame, so DMorph
-- only listens and keeps them (DmorphOctoAccount.shop) - it never asks itself, because a second
-- "Categories" answer would make the shop window draw its category buttons twice.
-- Entries:<cat>=<sub>=<name>=<price>=<text>=<id>=<modelid>=<itemid>=...=<gender> (Shop_ProcessEntries):
-- itemid = something to wear, modelid = a creature look (mounts, pets), category 2 = skins
-- ("Mark of ..." items that unlock a barbershop colour on the server).
-- Server skins: the skin colours this realm's CharSections has beyond stock 1.12 (patch-4, 5 Dec 2026),
-- which is where the shop's skins live; each can be put on from the list.

local M = DmorphOcto
local S = {}
M.Shop = S

S.PREFIX = "TW_SHOP"
S.SKIN_CATEGORY = 2
S.MOUNT_CATEGORY = 5
-- "race:gender" -> skin colours not in stock 1.12 (race 10 is left out: the whole race is the server's).
S.SERVER_SKINS = {
	["2:0"] = { 9, 10 },
	["3:0"] = { 10, 11, 12, 13 }, ["3:1"] = { 9, 10, 11, 12, 13 },
	["4:0"] = { 9, 10 }, ["4:1"] = { 9, 10 },
	["6:0"] = { 19 }, ["6:1"] = { 11 },
	["7:0"] = { 5 }, ["7:1"] = { 5 },
	["8:0"] = { 9, 10, 11 }, ["8:1"] = { 9, 10, 11 },
}
S.version = 0

local function Store()
	local account = DmorphOctoAccount
	if type(account) ~= "table" then
		return nil
	end
	if type(account.shop) ~= "table" then
		account.shop = {}
	end
	local shop = account.shop
	if type(shop.cats) ~= "table" then
		shop.cats = {}
	end
	if type(shop.entries) ~= "table" then
		shop.entries = {}
	end
	return shop
end

-- Every "="-separated field, empty ones kept.
local function Split(text, sep)
	local out, n, pos = {}, 0, 1
	while true do
		local at = strfind(text, sep, pos, true)
		n = n + 1
		if not at then
			out[n] = strsub(text, pos)
			return out, n
		end
		out[n] = strsub(text, pos, at - 1)
		pos = at + 1
	end
end

-- "Categories:<id>=<parent>=<name>=<icon>;..." -> shop.cats[id] = "parent<TAB>name"
function S.OnCategories(text)
	local shop = Store()
	if not shop then
		return
	end
	local list = string.gsub(text, "^Categories:", "")
	for id, parent, name in string.gfind(list, "(%d+)=(%d+)=([^=;]+)=[^;]*") do
		shop.cats[tonumber(id)] = parent .. "\t" .. name
	end
	S.Changed()
end

-- One entry -> shop.entries[id] = "cat<TAB>sub<TAB>modelid<TAB>itemid<TAB>gender<TAB>name"
function S.OnEntry(text)
	if strfind(text, "=start$") or strfind(text, "=end$") then
		return
	end
	local shop = Store()
	if not shop then
		return
	end
	local body = string.gsub(text, "^Entries:", "")
	local f = Split(body, "=")
	local cat, id = tonumber(f[1] or ""), tonumber(f[6] or "")
	if not (cat and id and f[3] and f[3] ~= "") then
		return
	end
	shop.entries[id] = cat .. "\t" .. (tonumber(f[2] or "") or 0) .. "\t" .. (tonumber(f[7] or "") or 0) .. "\t"
		.. (tonumber(f[8] or "") or 0) .. "\t" .. (tonumber(f[15] or "") or 0) .. "\t" .. f[3]
	S.Changed()
end

-- Answers come in bursts: the list is rebuilt once things go quiet for half a second.
local frame = CreateFrame("Frame")
local quiet
function S.Changed()
	quiet = 0.5
	frame:Show()
end
frame:Hide()
frame:SetScript("OnUpdate", function()
	quiet = (quiet or 0) - arg1
	if quiet > 0 then
		return
	end
	this:Hide()
	local shop = Store()
	if shop then
		shop.updated = time()
	end
	S.version = S.version + 1
	S.catalog = nil
	if S.onChange then
		S.onChange()
	end
end)
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:SetScript("OnEvent", function()
	if arg1 ~= S.PREFIX or type(arg2) ~= "string" then
		return
	end
	if strfind(arg2, "^Entries:") then
		S.OnEntry(arg2)
	elseif strfind(arg2, "^Categories:") then
		S.OnCategories(arg2)
	end
end)

local function CategoryName(shop, cat)
	local info = shop.cats[cat]
	if not info then
		return "Shop", 0
	end
	local _, _, parent, name = strfind(info, "^(%d+)\t(.*)$")
	return name or "Shop", tonumber(parent or "") or 0
end

-- The list: shop entries (by category, then name), then the server skins per race.
-- catalog.rows[i] = { kind = "item"|"mount"|"creature"|"skin"|"serverskin", name, info, id, ... }
-- Every skin colour of the race and gender you show, for the list and the Skin slot (4.4.3, user 16 Dec:
-- "all the skins should just add it to your character then you can mog over them", "they aint all there"):
-- { { skin = colour, name = "Skin colour N", shop = true for the server's shop colours }, ... }.
function S.SkinsFor(race, gender)
	local out = {}
	local o = M.GetLookOptions and M.GetLookOptions(race, gender)
	if not o then
		return out
	end
	local shop = {}
	for _, v in ipairs(S.SERVER_SKINS[race .. ":" .. gender] or {}) do
		shop[v] = true
	end
	-- The realm shop's own skins (CharSections flag-1 rows, at the slots 1.12 gives them; 4.5.5).
	if type(o.shopSkin) == "table" then
		for v in pairs(o.shopSkin) do
			shop[v] = true
		end
	end
	for k = 1, table.getn(o.skin) do
		local v = o.skin[k]
		table.insert(out, { skin = v, name = "Skin colour " .. (v + 1), shop = shop[v] })
	end
	return out
end

function S.GetCatalog()
	local race, gender = M.GetBodyRace()
	local body = (race or 0) .. ":" .. (gender or 0)
	if S.catalog and S.catalog.body == body then
		return S.catalog
	end
	local rows, n = {}, 0
	local shop = Store() or { cats = {}, entries = {} }
	for id, line in pairs(shop.entries) do
		local _, _, cat, sub, model, item, gender, name = strfind(line, "^(%d+)\t(%d+)\t(%d+)\t(%d+)\t(%d+)\t(.*)$")
		if cat then
			cat, sub, model, item = tonumber(cat), tonumber(sub), tonumber(model), tonumber(item)
			local catName = CategoryName(shop, cat)
			if sub > 0 and shop.cats[sub] then
				catName = catName .. " > " .. CategoryName(shop, sub)
			end
			local kind
			if item > 0 then
				kind = "item"
			elseif model > 0 and (cat == S.MOUNT_CATEGORY or strfind(strlower(catName), "mount", 1, true)) then
				kind = "mount"
			elseif model > 0 then
				kind = "creature"
			elseif cat == S.SKIN_CATEGORY then
				kind = "skin"
			end
			if kind then
				n = n + 1
				rows[n] = { kind = kind, name = name, info = catName, id = id, item = item, model = model,
					order = cat * 1000 + sub, gender = tonumber(gender) }
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.name < b.name
	end)
	-- Every skin of the race you show (yours, or the one you're morphed into): it goes on you, race unchanged.
	local skins = S.SkinsFor(race, gender)
	for k = 1, table.getn(skins) do
		n = n + 1
		rows[n] = { kind = "serverskin", race = race, gender = gender, skin = skins[k].skin,
			name = M.DescribeBody(race, gender) .. ": " .. skins[k].name .. (skins[k].shop and " (shop)" or ""),
			info = skins[k].shop and "Shop skin" or "Skin" }
	end
	S.catalog = { rows = rows, count = n, entries = n, body = body }
	return S.catalog
end

-- How many entries the server's shop sent (0 until the first login with DMorph).
function S.EntryCount()
	local shop = Store()
	local n = 0
	if shop then
		for _ in pairs(shop.entries) do
			n = n + 1
		end
	end
	return n
end

-- Whether row i is what you show now (ticked in the list).
function S.IsWorn(row)
	local db = M.GetState()
	if row.kind == "item" then
		for slot = 1, 19 do
			if db.items and db.items[slot] == row.item then
				return true
			end
		end
	elseif row.kind == "mount" then
		return db.mount == row.model
	elseif row.kind == "creature" then
		return db.display == row.model
	elseif row.kind == "serverskin" then
		local race, gender, _, look = M.GetLookState()
		return race == row.race and gender == row.gender and look and look[1] == row.skin
	end
	return false
end

-- Puts row i of the catalog on. Returns ok, message.
function M.WearShopRow(i)
	local row = S.GetCatalog().rows[i]
	if not row then
		return false, "That shop entry is gone: the list changed."
	end
	if row.kind == "item" then
		local loc = M.EquipLoc(row.item)
		local slots = loc and M.EQUIP_SLOTS[loc]
		if not slots then
			if type(C_Item) == "table" then
				pcall(C_Item.RequestLoadItemDataByID, row.item)
			end
			return false, row.name .. " is still loading from the server: click it again in a second."
		end
		return M.SetItem(slots[1], row.item)
	elseif row.kind == "mount" then
		return M.SetMount(row.model)
	elseif row.kind == "creature" then
		return M.SetDisplay(row.model)
	elseif row.kind == "serverskin" then
		return M.SetSkin(row.skin)
	end
	return true, row.name .. " is a shop skin the server unlocks in its barbershop. Its colours are in this list as "
		.. "\"Skin colour\" rows (scroll to the end) for the race you show."
end

-- Your skin colour, whatever race you show (race, face and hair stay; a face that needs another skin
-- moves to its closest).
function M.SetSkin(skin)
	local race, gender = M.GetBodyRace()
	do
		local _, _, _, look = M.GetLookState()
		local values = { skin, 0, 0, 0, 0 }
		if look then
			values = { skin, look[2], look[3], look[4], look[5] }
		end
		local ok, err = M.SetOwnLook(values)
		if ok then
			return true, M.DescribeBody(race, gender) .. ": skin colour " .. (skin + 1) .. " on."
		end
		return ok, err
	end
end
