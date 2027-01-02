-- The HD packs' switch itself: what is installed, one-click choices, original models in raids and battlegrounds,
-- WoW's memory. No window in here. The same file sits in both addons, HD Switch (HDSwitch\HdCore.lua) and DMorph
-- (DmorphOcto\HdCore.lua): each works alone with all of it, and with both in the game there is one of it, with one
-- set of settings, so they never work against each other. Change it in HDSwitch, then copy it (DMorph's test
-- compares the two).
--
-- The DLL does the work: HDPack_List / Set / SetMany / Refresh / Info / Memory / LastRefresh (DmorphHelper.dll, or
-- HDToggle.dll of HD Switch alone). It also keeps which packs are off, so they are off from the start of the game.

local VERSION = 1
if HdSwitchCore and HdSwitchCore.version >= VERSION then
	return
end
-- An older one that loaded first: the same table and frames go on with these functions.
local Core = HdSwitchCore or { listeners = {} }
HdSwitchCore = Core
Core.version = VERSION

Core.DOWNLOAD = "github.com/bdot89/OctoInstaller/releases"

Core.NAMES = {
	A = "Characters and NPCs",
	B = "Buildings and dungeons",
	C = "Creatures",
	D = "Trees and objects",
	E = "Ground, water and sky",
	F = "Little Extra Less",
	G = "Gear and weapons",
	H = "Repairs",
	I = "Interface",
	M = "Maps and loading screens",
	O = "Raid visuals",
	P = "Spell effects",
	R = "Ships and city objects",
	S = "Sound and music",
	T = "Character skins",
	U = "Ultra HD skins",
	V = "Ultra HD repairs",
	W = "Bikini armor",
	X = "Little Extra",
	Y = "Nude skins (18+)",
}

-- shown in the tooltip of a pack's row, where the name alone does not say enough
Core.INFO = {
	F = "Slimmer bodies for Night Elf, Human, Troll and High Elf women.",
	H = "Our repairs for the HD packs. Each one goes off with its pack.",
	I = "Icons, portraits and the login screen.",
	P = "Newer pictures and models for spells.",
	R = "Zeppelins, ships, camps, city objects, birds and silithid.",
	U = "Project Reforged's 4x skins and armour.",
	V = "Our repairs for Ultra HD.",
	W = "Revealing versions of many chest and leg pieces.",
	X = "Fuller bodies for Night Elf, Human, Troll and High Elf women.",
	Y = "Nude skins for player characters.",
}

-- Both windows show the packs in the same two columns, in this order.
Core.COLUMNS = { "World and interface", "Characters and spells" }
Core.ROWS = 10 -- the most a column shows
local LEFT, RIGHT = "BEDRMSIO", "ATGCPUFXWYVH"

-- What a one-click choice means by world and by characters. The others (fixes, interface, sound) stay as they are.
local WORLD = { B = true, D = true, E = true, M = true, R = true }
local FIGURES = { A = true, C = true, G = true, P = true, T = true, U = true, V = true, F = true, W = true, X = true, Y = true }
-- A matter of taste: "Characters only" never turns these on by itself, only back on where it turned them off.
local TASTE = { F = true, W = true, X = true, Y = true }

Core.PRESETS = {
	{ key = "all", text = "Everything", info = "All your HD packs on." },
	{ key = "world", text = "World only", info = "HD world. Characters, creatures and spells as in the original game." },
	{ key = "figures", text = "Characters only", info = "HD characters, creatures and spells. World as in the original game." },
	{ key = "off", text = "Original game", info = "All HD packs off." },
}

-- What raids and battlegrounds can do by themselves.
Core.PLACES = {
	{ key = "raid", text = "In raids" },
	{ key = "battle", text = "In battlegrounds" },
}
Core.AUTO = {
	{ text = "leave as it is" },
	{ key = "figures", text = "original characters" },
	{ key = "off", text = "original game" },
}

local BAD = "|cffff5555"

local function T(text)
	return DmorphOcto_T and DmorphOcto_T(text) or text
end

function Core.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffHD Switch:|r " .. text)
end

-- The settings: HD Switch's own where that addon is in, else DMorph's.
local function DB()
	if IsAddOnLoaded("HDSwitch") or not DmorphOctoAccount then
		HDSwitchDB = HDSwitchDB or {}
		return HDSwitchDB
	end
	DmorphOctoAccount.hd = DmorphOctoAccount.hd or {}
	return DmorphOctoAccount.hd
end
Core.DB = DB

-- fn() runs after every change, so both windows show the same.
function Core.OnChange(fn)
	table.insert(Core.listeners, fn)
end

local function Changed()
	for i = 1, table.getn(Core.listeners) do
		Core.listeners[i]()
	end
end

-- Is the DLL loaded, its hooks installed and the server OctoWoW?
-- Second return: reason; third: true if locked because this is not OctoWoW.
function Core.Ready()
	if not HDPack_Info then
		return false, "the HD part of DmorphHelper.dll (or HDToggle.dll) is not loaded"
	end
	local _, ok, status, locked = HDPack_Info()
	if locked then
		return false, "HD packs can only be switched on OctoWoW", true
	end
	if not ok then
		return false, "the HD part is not working: " .. (status or "?")
	end
	return true
end

-- { {letter = "A", on = true}, ... } (letter order, installed packs only)
function Core.Packs()
	local list = {}
	if not HDPack_List then
		return list
	end
	local t = { HDPack_List() }
	local i = 1
	while t[i] do
		table.insert(list, { letter = t[i], on = t[i + 1] and true or false })
		i = i + 2
	end
	return list
end

-- -> the packs of the left and of the right column. One nobody has heard of goes to the right, what doesn't fit there to the left.
function Core.Columns()
	local at, left, right = {}, {}, {}
	local function Add(list, p)
		if p then -- Lua 5.0 counts an added nil
			table.insert(list, p)
		end
	end
	for _, p in ipairs(Core.Packs()) do
		at[p.letter] = p
	end
	for i = 1, strlen(LEFT) do
		Add(left, at[strsub(LEFT, i, i)])
	end
	for i = 1, strlen(RIGHT) do
		Add(right, at[strsub(RIGHT, i, i)])
	end
	for _, p in ipairs(Core.Packs()) do
		if not strfind(LEFT .. RIGHT, p.letter, 1, true) then
			table.insert(right, p)
		end
	end
	while table.getn(right) > Core.ROWS and table.getn(left) < Core.ROWS do
		table.insert(left, table.remove(right))
	end
	return left, right
end

function Core.Name(letter)
	return Core.NAMES[letter] or ("patch-" .. letter)
end

-- on, installed
function Core.Count()
	local packs, on = Core.Packs(), 0
	for _, p in ipairs(packs) do
		if p.on then
			on = on + 1
		end
	end
	return on, table.getn(packs)
end

-- Refreshing rebuilds everything the changed packs touch; clicks in quick
-- succession are batched with a short delay. Between leaving the world (loading
-- screen) and entering it the refresh waits, so the world is never unloaded
-- while it is loading; a pending refresh runs once the world is entered.
local refreshDelay, outOfWorld = 0, false
Core.refresher = Core.refresher or CreateFrame("Frame")
Core.refresher:Hide()
Core.refresher:SetScript("OnUpdate", function()
	if outOfWorld then
		return
	end
	refreshDelay = refreshDelay - arg1
	if refreshDelay <= 0 then
		this:Hide()
		HDPack_Refresh()
		Core.MemoryCheck()
		Changed()
	end
end)

function Core.Refresh()
	refreshDelay = 0.3
	Core.refresher:Show()
end

-- want: { A = true, B = false, ... }; letters that are not in it stay. -> how many changed
local function Change(want)
	local on, off, count = "", "", 0
	for _, p in ipairs(Core.Packs()) do
		local w = want[p.letter]
		if w ~= nil and w ~= p.on then
			count = count + 1
			if w then
				on = on .. p.letter
			else
				off = off .. p.letter
			end
		end
	end
	if count == 0 then
		return 0
	end
	if HDPack_SetMany then
		HDPack_SetMany(on, off)
	else
		for i = 1, strlen(off) do
			HDPack_Set(strsub(off, i, i), 0)
		end
		for i = 1, strlen(on) do
			HDPack_Set(strsub(on, i, i), 1)
		end
	end
	Core.Refresh()
	Changed()
	return count
end

function Core.Set(letter, on)
	if not Core.Ready() then
		return Core.Warn()
	end
	Change({ [letter] = on and true or false })
end

function Core.Warn()
	local _, reason = Core.Ready()
	if reason then
		Core.Print(BAD .. reason .. ".|r")
	end
end

-- What a choice turns on and off. -> want
local function PresetWant(key)
	local db, want = DB(), {}
	for _, p in ipairs(Core.Packs()) do
		local l = p.letter
		if key == "all" or key == "off" then
			want[l] = key == "all"
		elseif WORLD[l] then
			want[l] = key == "world"
		elseif FIGURES[l] and key == "world" then
			want[l] = false
		elseif FIGURES[l] and (not TASTE[l] or (db.taste and db.taste[l])) then
			want[l] = true
		end
		if want[l] == false and p.on and TASTE[l] then
			db.taste = db.taste or {}
			db.taste[l] = true
		elseif TASTE[l] and p.on and db.taste then
			db.taste[l] = nil
		end
	end
	return want
end

function Core.SetPreset(key)
	if not Core.Ready() then
		return Core.Warn()
	end
	Change(PresetWant(key))
end

-- The choice that matches what is on now, or nil.
function Core.GetPreset()
	local on, total = Core.Count()
	if total == 0 then
		return nil
	elseif on == 0 then
		return "off"
	elseif on == total then
		return "all"
	end
	local worldOn, worldOff, figuresOn, figuresOff = 0, 0, 0, 0
	for _, p in ipairs(Core.Packs()) do
		local l = p.letter
		if WORLD[l] then
			if p.on then worldOn = worldOn + 1 else worldOff = worldOff + 1 end
		elseif FIGURES[l] and p.on then
			figuresOn = figuresOn + 1
		elseif FIGURES[l] and not TASTE[l] then
			figuresOff = figuresOff + 1
		end
	end
	if worldOn > 0 and worldOff == 0 and figuresOn == 0 then
		return "world"
	elseif figuresOn > 0 and figuresOff == 0 and worldOn == 0 then
		return "figures"
	end
end

-- One click: if any pack is on, turn them all off (remembering the selection);
-- if all are off, restore the remembered selection (or all of them).
function Core.Toggle()
	if not Core.Ready() then
		return Core.Warn()
	end
	local db, packs, want = DB(), Core.Packs(), {}
	if Core.Count() > 0 then
		db.last = {}
		for _, p in ipairs(packs) do
			if p.on then
				db.last[p.letter] = true
			end
			want[p.letter] = false
		end
		Core.Print(T("HD packs off."))
	else
		local all = not db.last or next(db.last) == nil
		for _, p in ipairs(packs) do
			want[p.letter] = (all or db.last[p.letter]) and true or nil
		end
		Core.Print(T("HD packs on."))
	end
	Change(want)
end

-- Raids and battlegrounds ----------------------------------------------------

function Core.CanAuto()
	return type(IsInInstance) == "function"
end

local function Place()
	if not Core.CanAuto() then
		return nil
	end
	local inside, kind = IsInInstance()
	if inside and kind == "raid" then
		return "raid"
	elseif inside and (kind == "pvp" or kind == "arena") then
		return "battle"
	end
end

-- After every loading screen: into a raid = the chosen packs off, out of it = back to how it was.
-- db.before is the selection from before, db.set what was switched for the raid: a pack that is not as it was set
-- has been switched by the player since, and that stays.
function Core.Arrive()
	if not Core.Ready() then
		return
	end
	local db, place = DB(), Place()
	local what = place and db[place]
	if not what and not db.before then
		return
	end
	local want, set = {}, nil
	for _, p in ipairs(Core.Packs()) do
		local l = p.letter
		local before = db.before and db.before[l]
		if before == nil or (db.set and db.set[l] ~= nil and db.set[l] ~= p.on) then
			before = p.on
		end
		want[l] = before
	end
	db.before, db.set = nil, nil
	if what then
		db.before, set = want, {}
		for l, on in pairs(want) do
			set[l] = on and not (what == "off" or FIGURES[l])
		end
		db.set, want = set, set
	end
	if Change(want) > 0 and Core.said ~= (what or "back") then
		Core.said = what or "back"
		if what then
			Core.Print(T((place == "raid" and "Raid: " or "Battleground: ") .. (what == "off" and "original game" or "original characters") .. " until you leave."))
		else
			Core.Print(T("HD packs are back on."))
		end
	end
end

function Core.GetAuto(place)
	local key = DB()[place]
	for i = 1, table.getn(Core.AUTO) do
		if Core.AUTO[i].key == key then
			return key, Core.AUTO[i].text
		end
	end
	return nil, Core.AUTO[1].text
end

-- what: nil (leave as it is), "figures", "off". In a raid or battleground right now it happens right away.
function Core.SetAuto(place, what)
	DB()[place] = what
	Core.Arrive()
	Changed()
end

-- Memory ---------------------------------------------------------------------

-- WoW is a 32-bit program: 4 GB at most, whatever the PC has. Full, or only small pieces left = it closes.
Core.LOW_FREE, Core.LOW_PIECE = 300, 64

-- -> used, free, largest free piece, most there can be (MB); nil where the DLL can't say.
function Core.Memory()
	if not HDPack_Memory then
		return nil
	end
	local used, free, piece, limit = HDPack_Memory()
	if not used then
		return nil
	end
	return used, free, piece, limit, free < Core.LOW_FREE or piece < Core.LOW_PIECE
end

-- Looked at after a switch and after a loading screen, never in between. Says it once, until there is room again.
function Core.MemoryCheck()
	if DB().noMemoryWarning then
		return
	end
	local _, free, _, _, low = Core.Memory()
	if low and not Core.lowSaid then
		Core.Print(BAD .. T(format("Only %d MB of memory left. Restart the game soon.", floor(free))) .. "|r")
	end
	Core.lowSaid = low
end

function Core.GetMemoryWarning()
	return not DB().noMemoryWarning
end

function Core.SetMemoryWarning(on)
	DB().noMemoryWarning = (not on) or nil
	Core.lowSaid = nil
	Core.MemoryCheck()
	Changed()
end

-- "2,940 of 4,095 MB used", how full (0..1), low
function Core.MemoryText()
	local used, _, _, limit, low = Core.Memory()
	if not used then
		return nil
	end
	return format("%.1f of %d GB used", used / 1024, floor(limit / 1024 + 0.5)), used / limit, low
end

-- How long the last switch took ("1.4 seconds"), or nil.
function Core.LastText()
	if not HDPack_LastRefresh then
		return nil
	end
	local seconds = HDPack_LastRefresh()
	if not seconds or seconds <= 0 then
		return nil
	end
	return format("%.1f seconds", seconds)
end

-- Pack check -------------------------------------------------------------------

-- Every HD pack file in Data against the list of this release (PackRefs.lua / HdPackRefs.lua: size and SHA-256). The DLL
-- reads the files in the background and remembers what it read for as long as a file doesn't change.
-- Next to DMorph's packs these three load after them, so they have another name there.
local LATE = { A = true, G = true, T = true }

-- "patch-hd-A2.mpq" -> "A", "2": the pack (""), our repairs ("2"), merged with DMorph's tables ("z2"); third: loads late.
local function FileOf(name)
	local _, _, where, letter, second = strfind(strlower(name), "^patch%-(.-)%-?(%a)(2?)%.mpq$")
	if where == "hd" or where == "z-zhd" then
		return strupper(letter), second == "" and "" or (where == "hd" and "2" or "z2"), where == "z-zhd"
	elseif where == "" and second == "" and HdSwitchPackRefs.packs[strupper(letter)] then
		return strupper(letter), "", false -- the first HD Switch's own names
	end
end

-- Whether DMorph's model packs are in this game; nil = can't say (DMorph's addon is off).
local function WithDmorph()
	if DmorphOcto and DmorphOcto.GetPortedPack then
		return DmorphOcto.GetPortedPack() ~= nil
	end
end

-- files: { { name, sha (nil = could not be read), used (false = the running game doesn't have it) }, ... }
-- -> the lines to show, how many packs have a problem
function Core.CheckReport(files, dmorph)
	local refs, packs, lines, fine, problems = HdSwitchPackRefs.packs, {}, {}, 0, 0
	for _, f in ipairs(files) do
		local letter, kind, late = FileOf(f.name)
		if letter then
			packs[letter] = packs[letter] or {}
			packs[letter][kind] = packs[letter][kind] or {}
			table.insert(packs[letter][kind], { name = f.name, sha = f.sha, used = f.used, late = late })
		end
	end
	local function Right(letter, kind, sha)
		for _, r in ipairs(refs[letter] or {}) do
			if r[1] == kind and r[3] == sha then
				return true
			end
		end
	end
	local function Wants(letter, kind)
		for _, r in ipairs(refs[letter] or {}) do
			if r[1] == kind then
				return true
			end
		end
	end
	local ultra = packs.U and true or false
	for byte = 65, 90 do
		local letter = string.char(byte)
		local pack, bad, wait = packs[letter], {}, false
		if pack then
			for _, kind in ipairs({ "", "2", "z2" }) do
				local list = pack[kind] or {}
				local want = kind
				if letter == "T" and kind == "" and ultra then
					want = "ultra"
				end
				for _, f in ipairs(list) do
					if f.used == false then
						wait = true
					end
					if kind == "z2" and dmorph == false then
						table.insert(bad, format(T("%s only belongs next to DMorph's packs"), f.name))
					elseif not f.sha then
						table.insert(bad, format(T("%s could not be read"), f.name))
					elseif not Right(letter, want, f.sha) then
						table.insert(bad, format(T("%s is another version or damaged"), f.name))
					elseif kind == "" and LATE[letter] and dmorph and not f.late then
						table.insert(bad, format(T("%s has to be called %s next to DMorph's packs"), f.name, "patch-Z-zhd-" .. letter .. ".mpq"))
					end
				end
				if table.getn(list) > 1 then
					table.insert(bad, format(T("there twice: %s and %s"), list[1].name, list[2].name))
				elseif not list[1] and (kind == "" or Wants(letter, kind)) and (kind ~= "z2" or dmorph) then
					table.insert(bad, format(T("%s is missing"), (kind == "z2" and "patch-Z-zhd-" or "patch-hd-") .. letter
						.. (kind == "" and "" or "2") .. ".mpq"))
				end
			end
			if bad[1] then
				problems = problems + 1
				table.insert(lines, BAD .. T(Core.Name(letter)) .. ":|r " .. table.concat(bad, "; "))
			else
				fine = fine + 1
				if wait then
					table.insert(lines, format(T("%s: new, restart WoW to use it"), T(Core.Name(letter))))
				end
			end
		end
	end
	table.insert(lines, 1, format(T("%d HD packs are complete (%s)."), fine, HdSwitchPackRefs.release))
	if problems > 0 then
		table.insert(lines, format(T("Get the packs marked red again: %s"), Core.DOWNLOAD))
	end
	return lines, problems
end

Core.checker = Core.checker or CreateFrame("Frame")
Core.checker:Hide()
local checkNext = 0
Core.checker:SetScript("OnUpdate", function()
	checkNext = checkNext - arg1
	if checkNext > 0 then
		return
	end
	checkNext = 1
	local state, done, total, count = HDPack_Scan()
	if state == "running" then
		Core.checked = total and total > 0 and floor(done / total * 100) or 0
		return Changed()
	end
	this:Hide()
	Core.checked = nil
	if state ~= "done" then
		Core.Print(BAD .. T("The pack check could not start.") .. "|r")
	else
		local files = {}
		for i = 1, count do
			local name, _, sha, _, used = HDPack_ScanEntry(i)
			if name then
				table.insert(files, { name = name, sha = sha, used = used })
			end
		end
		local lines = Core.CheckReport(files, WithDmorph())
		for _, line in ipairs(lines) do
			Core.Print(line)
		end
	end
	Changed()
end)

function Core.CanCheck()
	return HDPack_Scan ~= nil and HdSwitchPackRefs ~= nil
end

-- How far the running check is (0..100), nil = none is running.
function Core.GetCheck()
	return Core.checker:IsShown() and (Core.checked or 0) or nil
end

-- Starts it; the answer comes in the chat.
function Core.Check()
	if not Core.CanCheck() then
		return Core.Print(BAD .. T("This DLL cannot check packs.") .. "|r")
	end
	if Core.GetCheck() then
		return
	end
	if HDPack_Scan(1) == "failed" then
		return Core.Print(BAD .. T("The pack check could not start.") .. "|r")
	end
	Core.Print(T("Checking your packs, this takes up to a minute."))
	checkNext = 0.3
	Core.checker:Show()
	Changed()
end

-- Loading screens -------------------------------------------------------------

Core.events = Core.events or CreateFrame("Frame")
Core.events:RegisterEvent("PLAYER_LEAVING_WORLD")
Core.events:RegisterEvent("PLAYER_ENTERING_WORLD")
Core.events:SetScript("OnEvent", function()
	if event == "PLAYER_LEAVING_WORLD" then
		outOfWorld = true
		return
	end
	outOfWorld = false
	if Core.refresher:IsShown() then
		refreshDelay = 0.3
	end
	-- the realm is known now; the DLL may have locked itself, and turns every pack
	-- back on at the next refresh (safe moment)
	local ready, _, locked = Core.Ready()
	if locked and not Core.restored then
		Core.restored = true
		Core.Refresh()
	end
	if ready then
		Core.Arrive()
		Core.MemoryCheck()
	end
	Changed()
end)
