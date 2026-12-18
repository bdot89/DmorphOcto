-- Saved race looks (Khijazi, 17 Dec 2026: "favourites for race looks"): a race and gender with its skin,
-- face and hair, kept account-wide in DmorphOctoAccount.raceLooks = { { race, gender, look = {5}, n } }.
-- The Races page's Favourite button saves or removes the one you wear; the bar below steps through them.
-- After UI.lua, whose helpers come as DmorphOcto.UIP.Lib (it is at Lua's 200-locals cap).

local M = DmorphOcto
local P = M.UIP
local L = P.Lib
local ui = L.ui
local MOST = 100

-- The saved looks, oldest first. Broken entries (a hand-edited file) go.
function M.GetRaceLooks()
	local account = M.GetAccount()
	if type(account.raceLooks) ~= "table" then
		account.raceLooks = {}
	end
	local list = account.raceLooks
	for i = table.getn(list), 1, -1 do
		local s = list[i]
		local good = type(s) == "table" and type(s.race) == "number" and (s.gender == 0 or s.gender == 1)
			and type(s.look) == "table" and type(s.n) == "number"
		for f = 1, 5 do
			good = good and type(s.look[f]) == "number"
		end
		if not good then
			table.remove(list, i)
		end
	end
	return list
end

-- "Female Worgen 2"; a race this PC doesn't have shows its number.
function M.RaceLookName(s)
	local body = M.RACES[s.race] and M.DescribeBody(s.race, s.gender) or ("Race " .. s.race)
	return body .. " " .. s.n
end

-- Which saved look you wear now, or nil. Not while you're a creature or an NPC.
function M.WornRaceLook()
	local race, gender, _, look = M.GetLookState()
	if not look or M.GetState().display then
		return nil
	end
	local list = M.GetRaceLooks()
	for i = 1, table.getn(list) do
		local s = list[i]
		if s.race == race and s.gender == gender then
			local same = true
			for f = 1, 5 do
				same = same and s.look[f] == look[f]
			end
			if same then
				return i
			end
		end
	end
end

-- Saves the race look you wear, or takes it off the list when it's there.
function M.ToggleRaceLook()
	if not M.HasHelper() then
		return false, "Saving race looks needs DmorphHelper.dll."
	end
	if M.GetState().display then
		return false, "Pick a race first: creatures go to the Favourites tab from the Models tab."
	end
	local race, gender, _, look = M.GetLookState()
	if not (race and look) then
		return false, "Couldn't read your look from the game."
	end
	local list, worn = M.GetRaceLooks(), M.WornRaceLook()
	if worn then
		local name = M.RaceLookName(list[worn])
		table.remove(list, worn)
		return true, "Taken off your saved looks: " .. name .. "."
	end
	if table.getn(list) >= MOST then
		return false, "That's " .. MOST .. " saved looks already. Take one off first."
	end
	-- The lowest number this race and gender doesn't use yet.
	local used, n = {}, 1
	for i = 1, table.getn(list) do
		if list[i].race == race and list[i].gender == gender then
			used[list[i].n] = true
		end
	end
	while used[n] do
		n = n + 1
	end
	local s = { race = race, gender = gender, n = n, look = { look[1], look[2], look[3], look[4], look[5] } }
	table.insert(list, s)
	return true, "Saved: " .. M.RaceLookName(s) .. "."
end

-- Puts saved look i on: its race and gender, then its skin, face and hair.
function M.WearRaceLook(i)
	local s = M.GetRaceLooks()[i]
	if not s then
		return false, "There's no such saved look."
	end
	if not M.HasHelper() then
		return false, "Race looks need DmorphHelper.dll."
	end
	if not (M.RACES[s.race] and M.GetLookOptions(s.race, s.gender)) then
		return false, "This PC doesn't have the race of that look."
	end
	-- The look first, so the new body never shows another one.
	M.GetState().looks[s.race .. ":" .. s.gender] = M.FittedLook(M.GetLookOptions(s.race, s.gender), s.look)
	local ok, message = M.SetRace(s.race, s.gender)
	if ok then
		ok, message = M.SetOwnLook(s.look)
	end
	if ok then
		ui.raceLookAt = s
		return true, "Saved look: " .. M.RaceLookName(s) .. "."
	end
	return ok, message
end

-- The next (1) or previous (-1) saved look; ones whose race isn't here are passed over.
function M.StepRaceLook(step)
	local list = M.GetRaceLooks()
	local n = table.getn(list)
	if n == 0 then
		return false, "No saved looks yet: set one up and click Favourite."
	end
	-- From the one you wear, else the one you had on last, else the end of the list.
	local at = M.WornRaceLook()
	for i = 1, n do
		if not at and list[i] == ui.raceLookAt then
			at = i
		end
	end
	at = at or (step > 0 and 0 or 1)
	for _ = 1, n do
		at = math.mod(at - 1 + step + n, n) + 1
		if M.RACES[list[at].race] and M.GetLookOptions(list[at].race, list[at].gender) then
			return M.WearRaceLook(at)
		end
	end
	return false, "This PC doesn't have the races of your saved looks."
end

-- The bar on the Races page ---------------------------------------------------------

function P.BuildRaceLooks(page)
	local function Wear(fn, value)
		if ui.creator then
			ui.creator.index = nil
		end
		L.Morph(fn, value)
	end
	local bar = {}
	bar.prev = L.Button(page, "<", 26, 14, -327, function()
		Wear(M.StepRaceLook, -1)
	end, "DmorphOctoRaceLookPrev")
	bar.pick = L.Button(page, "", L.PAGE_W - 84, 44, -327, function()
		local list, worn, options = M.GetRaceLooks(), M.WornRaceLook(), {}
		-- The menu holds 20 rows: the newest looks; < > reach all of them.
		for i = table.getn(list), math.max(1, table.getn(list) - 19), -1 do
			table.insert(options, { text = M.RaceLookName(list[i]), look = i, checked = i == worn })
		end
		if table.getn(options) == 0 then
			return L.SetStatus(false, "No saved looks yet: set one up and click Favourite.")
		end
		L.OpenMenu(this, options, function(option)
			Wear(M.WearRaceLook, option.look)
		end, true)
	end, "DmorphOctoRaceLookPick")
	bar.next = L.Button(page, ">", 26, L.PAGE_W - 36, -327, function()
		Wear(M.StepRaceLook, 1)
	end, "DmorphOctoRaceLookNext")
	ui.raceLooks = bar
end

-- npc: an NPC look is on (its star is on the Favourites tab).
function P.RefreshRaceLooks(race, gender, npc)
	local bar = ui.raceLooks
	if not bar then
		return
	end
	local list = M.GetRaceLooks()
	local n, worn = table.getn(list), not npc and M.HasHelper() and M.WornRaceLook()
	if n == 0 then
		bar.pick:SetText("No saved looks yet: set one up and click Favourite.")
	elseif worn then
		bar.pick:SetText("Saved look " .. worn .. " of " .. n .. ": " .. M.RaceLookName(list[worn]))
	else
		bar.pick:SetText("Saved looks (" .. n .. ")")
	end
	L.SetEnabled(bar.prev, n > 0)
	L.SetEnabled(bar.next, n > 0)
	if DmorphOctoCreatorFavourite then
		if worn then
			DmorphOctoCreatorFavourite:LockHighlight()
		else
			DmorphOctoCreatorFavourite:UnlockHighlight()
		end
	end
end
