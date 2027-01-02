-- HD Switch: turn the OctoWoW HD graphics packs (Data\patch-X.mpq) on and off
-- without leaving the game. HDToggle.dll does the actual work (HDPack_List /
-- HDPack_Set / HDPack_Refresh / HDPack_Info); this addon provides the minimap
-- button, the panel, key bindings and the /hd command. The selection is kept in
-- the DLL's HDToggle.ini and applies from game start.
-- Works on OctoWoW only: the DLL checks the server and locks itself elsewhere.

BINDING_HEADER_HDSWITCH = "HD Switch"
BINDING_NAME_HDSWITCH_TOGGLE = "Toggle HD packs on / off"
BINDING_NAME_HDSWITCH_PANEL = "Show the HD Switch panel"

local COLOR = "|cff66ccff"
local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"

local NAMES = {
	A = "Characters and NPCs",
	B = "Buildings and dungeons",
	C = "Creatures",
	D = "Doodads",
	E = "Environment: ground, water, sky",
	F = "Little Extra Less",
	G = "Gear and weapons",
	H = "Fixes for the HD packs",
	I = "Interface",
	M = "Maps and loading screens",
	O = "Raid visuals (Twow)",
	S = "Sound and music",
	T = "HD character textures",
	U = "Ultra HD character textures",
	V = "Fixes for Ultra HD",
	W = "Bikini armor",
	X = "Little Extra",
	Y = "Nude skins (18+)",
}

-- shown in the tooltip of a pack's row, where the name alone does not say enough
local INFO = {
	F = "A Little Extra (less) bodies for Night Elf, Human, Troll and High Elf women, faces fitted to the HD skins of Characters and NPCs. Hidden while Little Extra is on.",
	H = "Our fixes for defects in the HD packs. A fix turns off with the pack it fixes.",
	U = "Project Reforged's 4x character and armor textures. Used with its Ultra-base T instead of the standard T.",
	V = "Our fixes for defects in Ultra HD (black goblin faces). A fix turns off with the pack it fixes.",
	W = "Revealing versions of many chest and leg armor textures. A few unisex ones (Bloodfang sleeves and pants, some leather chests and pants) show on men too.",
	X = "The original, fuller A Little Extra bodies for Night Elf, Human, Troll and High Elf women, faces fitted to the HD skins of Characters and NPCs. Replaces Little Extra Less while on; turn it off to get the less bodies back.",
	Y = "Nude skins for player characters.",
}

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage(COLOR .. "HD Switch:|r " .. text)
end

-- Is the DLL loaded, its hooks installed and the server OctoWoW?
-- Second return: reason; third: true if locked because this is not OctoWoW.
local function Ready()
	if not HDPack_Info then
		return false, "HDToggle.dll is not loaded"
	end
	local _, ok, status, locked = HDPack_Info()
	if locked then
		return false, "HD Switch works on OctoWoW only", true
	end
	if not ok then
		return false, "HDToggle.dll is not working: " .. (status or "?")
	end
	return true
end

local function Warn()
	local _, reason, locked = Ready()
	if locked then
		Print("|cffff5555" .. reason .. ".|r")
	else
		Print("|cffff5555" .. reason .. ".|r See the HDToggle README for setup.")
	end
end

-- { {letter = "A", on = true}, ... } (letter order, installed packs only)
local function Packs()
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

local function Name(letter)
	return NAMES[letter] or ("patch-" .. letter)
end

local DOWNLOAD = "github.com/fmustafayaman/OctoWoW-HD-Switch/releases"

-- newer version found by the DLL's update check ("1.2.3"), or nil
local function NewerVersion()
	return HDPack_Update and HDPack_Update() or nil
end

-- Refreshing rebuilds everything the changed packs touch; clicks in quick
-- succession are batched with a short delay. Between leaving the world (loading
-- screen) and entering it the refresh waits, so the world is never unloaded
-- while it is loading; a pending refresh runs once the world is entered.
local refreshDelay = 0
local outOfWorld = false
local refresher = CreateFrame("Frame")
refresher:Hide()
refresher:SetScript("OnUpdate", function()
	if outOfWorld then
		return
	end
	refreshDelay = refreshDelay - arg1
	if refreshDelay <= 0 then
		this:Hide()
		local n = HDPack_Refresh()
		if type(n) == "number" and n > 0 then
			Print(n .. " textures refreshed.")
		end
	end
end)

local function RequestRefresh()
	refreshDelay = 0.3
	refresher:Show()
end

local Update -- defined below

local function SetPack(letter, on)
	if HDPack_Set(letter, on and 1 or 0) then
		RequestRefresh()
	else
		Print("|cffff5555Could not change " .. Name(letter) .. ".|r")
	end
	Update()
end

-- One click: if any pack is on, turn them all off (remembering the selection);
-- if all are off, restore the remembered selection (or all of them).
function HDSwitch_ToggleAll()
	if not Ready() then
		return Warn()
	end
	local packs = Packs()
	local anyOn = false
	for _, p in ipairs(packs) do
		if p.on then
			anyOn = true
		end
	end
	if anyOn then
		HDSwitchDB.last = {}
		for _, p in ipairs(packs) do
			if p.on then
				HDSwitchDB.last[p.letter] = true
				HDPack_Set(p.letter, 0)
			end
		end
		Print("HD packs |cffff8800off|r.")
	else
		local last = HDSwitchDB.last
		local all = not last or next(last) == nil
		for _, p in ipairs(packs) do
			if all or last[p.letter] then
				HDPack_Set(p.letter, 1)
			end
		end
		Print("HD packs |cff55ff55on|r.")
	end
	RequestRefresh()
	Update()
end

-- Pack check ----------------------------------------------------------------
-- Compares the letter packs in Data with the supported OctoWoW HD packs, file by file (SHA-256,
-- computed by HDToggle.dll in the background and remembered while a file does not change).
-- HDSwitch_PackRefs (PackRefs.lua) lists every component of the release and its files.

local OK, BAD, DIM = "|cff40ff40", "|cffff5555", "|cff9d9d9d"

local function Mb(n)
	return string.format("%.0f", n)
end

-- results: { ["patch-a.mpq"] = { name = "patch-A.mpq", size = n, sha = "..." or nil } }
local function CheckReport(found)
	local refs = HDSwitch_PackRefs
	local lines, problems, known = {}, 0, {}
	-- a component with any of its files present that replaces another component's file
	-- (Ultra HD's own T) takes that file over
	local replaced = {}
	for _, c in ipairs(refs.components) do
		for _, f in ipairs(c.files) do
			known[string.lower(f[1])] = true
		end
		if c.replaces then
			local present = false
			for _, f in ipairs(c.files) do
				local got = found[string.lower(f[1])]
				if got and got.sha == f[3] then present = true end
			end
			if present then
				for _, r in ipairs(c.replaces) do replaced[string.lower(r)] = c.id end
			end
		end
	end
	for _, c in ipairs(refs.components) do
		-- a component counts as installed when a file of its own (not one it shares by replacing) is there
		local shared, own = {}, false
		for _, r in ipairs(c.replaces or {}) do shared[string.lower(r)] = true end
		for _, f in ipairs(c.files) do
			if not shared[string.lower(f[1])] and found[string.lower(f[1])] then own = true end
		end
		local missing, different, matched, total = {}, {}, 0, 0
		for _, f in ipairs(c.files) do
			local key = string.lower(f[1])
			if not (replaced[key] and replaced[key] ~= c.id) then
				total = total + 1
				local got = found[key]
				if not got then
					table.insert(missing, f[1])
				elseif got.sha == f[3] then
					matched = matched + 1
				else
					table.insert(different, f[1] .. (got.sha and "" or " (could not be read)"))
				end
			end
		end
		if matched == total then
			table.insert(lines, OK .. "OK|r " .. c.name)
		elseif not own and (matched == 0 or c.replaces) then
			table.insert(lines, DIM .. c.name .. ": not installed|r")
			if not c.optional then problems = problems + 1 end
		else
			problems = problems + 1
			local parts = {}
			if table.getn(different) > 0 then
				table.insert(parts, "different version: " .. table.concat(different, ", "))
			end
			if table.getn(missing) > 0 then
				table.insert(parts, "missing: " .. table.concat(missing, ", "))
			end
			table.insert(lines, BAD .. c.name .. "|r: " .. table.concat(parts, "; "))
		end
	end
	local extra = {}
	for key, got in pairs(found) do
		if not known[key] then table.insert(extra, got.name) end
	end
	table.sort(extra)
	if table.getn(extra) > 0 then
		problems = problems + 1
		table.insert(lines, BAD .. "Not part of the OctoWoW HD packs|r: " .. table.concat(extra, ", "))
	end
	return lines, problems
end

local checker = CreateFrame("Frame")
checker:Hide()
local checkNext = 0
checker:SetScript("OnUpdate", function()
	checkNext = checkNext - arg1
	if checkNext > 0 then
		return
	end
	checkNext = 3
	local state, done, total, count = HDPack_Scan()
	if state == "running" then
		if total and total > 0 then
			Print(string.format("Checking packs... %d%% (%s of %s MB)", math.floor(done / total * 100), Mb(done), Mb(total)))
		end
		return
	end
	this:Hide()
	if state ~= "done" then
		Print(BAD .. "The pack check could not start.|r")
		return
	end
	local found = {}
	for i = 1, count do
		local name, size, sha = HDPack_ScanEntry(i)
		if name then
			found[string.lower(name)] = { name = name, size = size, sha = sha }
		end
	end
	local lines, problems = CheckReport(found)
	Print("pack check against the OctoWoW HD packs " .. HDSwitch_PackRefs.release .. ":")
	for _, l in ipairs(lines) do
		DEFAULT_CHAT_FRAME:AddMessage("   " .. l)
	end
	if problems == 0 then
		Print(OK .. "Your packs are exactly the supported OctoWoW HD packs.|r")
	else
		Print(BAD .. "Your packs differ from the supported OctoWoW HD packs.|r Problems you see may come "
			.. "from that. The OctoWoW HD Installer (" .. DOWNLOAD .. ") puts the supported files in place; "
			.. "remove the packs that are not part of the set.")
	end
end)

function HDSwitch_Check()
	if not HDPack_Scan then
		return Print(BAD .. "This HDToggle.dll cannot check packs; update HD Switch.|r")
	end
	if not HDSwitch_PackRefs then
		return Print(BAD .. "PackRefs.lua is missing; reinstall HD Switch.|r")
	end
	if checker:IsShown() then
		return Print("The pack check is already running.")
	end
	local state = HDPack_Scan(1)
	if state == "failed" then
		return Print(BAD .. "The pack check could not start.|r")
	end
	Print("Checking your packs. The first check reads every pack once and can take a minute; the game keeps running.")
	checkNext = 0.5
	checker:Show()
end

-- Panel ---------------------------------------------------------------------

local panel, rows = nil, {}

local function Text(parent, font)
	return parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
end

local function Button(parent, text, width)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetWidth(width)
	b:SetHeight(22)
	b:SetText(text)
	return b
end

local function BuildPanel()
	panel = CreateFrame("Frame", "HDSwitchPanel", UIParent)
	panel:SetWidth(300)
	panel:SetFrameStrata("DIALOG")
	panel:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	panel:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function() this:StartMoving() end)
	panel:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
	panel:Hide()
	table.insert(UISpecialFrames, "HDSwitchPanel") -- closes with Esc

	local title = Text(panel, "GameFontHighlightLarge")
	title:SetPoint("TOP", panel, "TOP", 0, -18)
	title:SetText(COLOR .. "HD Switch|r")

	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -6)

	panel.allOn = Button(panel, "All on", 120)
	panel.allOn:SetScript("OnClick", function()
		for _, p in ipairs(Packs()) do
			if not p.on then HDPack_Set(p.letter, 1) end
		end
		RequestRefresh()
		Update()
	end)
	panel.allOff = Button(panel, "All off", 120)
	panel.allOff:SetScript("OnClick", function()
		for _, p in ipairs(Packs()) do
			if p.on then HDPack_Set(p.letter, 0) end
		end
		RequestRefresh()
		Update()
	end)

	panel.check = Button(panel, "Check my packs", 256)
	panel.check:SetScript("OnClick", function()
		HDSwitch_Check()
	end)
	panel.check:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Check my packs")
		GameTooltip:AddLine("Compares every letter pack in your Data folder with the supported OctoWoW HD packs and lists what is missing, different or extra. Also: /hd check", 1, 1, 1, 1)
		GameTooltip:Show()
	end)
	panel.check:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	panel.note = Text(panel, "GameFontHighlightSmall")
	panel.note:SetWidth(262)
	panel.note:SetJustifyH("LEFT")
	panel.note:SetTextColor(0.75, 0.75, 0.75)
	panel.note:SetText("Changes apply right away: textures, characters, doodads and buildings are rebuilt, and the world reloads within a second or two.")
end

local function Row(i)
	if rows[i] then
		return rows[i]
	end
	local r = CreateFrame("CheckButton", "HDSwitchRow" .. i, panel, "UICheckButtonTemplate")
	r:SetWidth(26)
	r:SetHeight(26)
	r.name = Text(r, "GameFontHighlight")
	r.name:SetPoint("LEFT", r, "RIGHT", 2, 1)
	r.file = Text(r, "GameFontDisableSmall")
	r.file:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
	r:SetScript("OnClick", function()
		SetPack(this.pack, this:GetChecked() and true or false)
	end)
	r:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:AddLine(Name(this.pack))
		if INFO[this.pack] then
			GameTooltip:AddLine(INFO[this.pack], 1, 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	rows[i] = r
	return r
end

Update = function()
	local ready, _, locked = Ready()
	if HDSwitchMinimapButton then
		if locked then
			HDSwitchMinimapButton:Hide()
		else
			HDSwitchMinimapButton:Show()
		end
	end
	if locked and panel then
		panel:Hide()
	end
	local packs = Packs()
	local anyOn = false
	for _, p in ipairs(packs) do
		if p.on then anyOn = true end
	end
	if HDSwitchMinimapButton then
		HDSwitchMinimapButton.icon:SetDesaturated(not anyOn or not ready)
	end
	if not panel or not panel:IsShown() then
		return
	end
	local y = -46
	for i, p in ipairs(packs) do
		local r = Row(i)
		r.pack = p.letter
		r.name:SetText(Name(p.letter))
		r.file:SetText("patch-" .. p.letter)
		r:SetChecked(p.on and 1 or nil)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, y)
		r:Show()
		y = y - 24
	end
	for i = table.getn(packs) + 1, table.getn(rows) do
		rows[i]:Hide()
	end
	y = y - 8
	panel.note:ClearAllPoints()
	panel.note:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, y)
	y = y - panel.note:GetHeight() - 12
	panel.allOn:ClearAllPoints()
	panel.allOn:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, y)
	panel.allOff:ClearAllPoints()
	panel.allOff:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -22, y)
	y = y - 26
	panel.check:ClearAllPoints()
	panel.check:SetPoint("TOP", panel, "TOP", 0, y)
	panel:SetHeight(-y + 22 + 18)
end

function HDSwitch_Panel()
	if not Ready() then
		return Warn()
	end
	if not panel then
		BuildPanel()
	end
	if panel:IsShown() then
		panel:Hide()
	else
		panel:Show()
		Update()
	end
end

-- Minimap button ------------------------------------------------------------

local function SquareMinimap()
	return ShaguTweaks_config and ShaguTweaks_config["MiniMap Square"] == 1
end

local function Place(button)
	local a = math.rad(HDSwitchDB.angle or 200)
	local x, y = math.cos(a), math.sin(a)
	if SquareMinimap() then
		-- stick to the edge of the square
		local m = math.max(math.abs(x), math.abs(y))
		x, y = x / m, y / m
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x * 80, y * 80)
end

local function BuildMinimapButton()
	local b = CreateFrame("Button", "HDSwitchMinimapButton", Minimap)
	b:SetWidth(31)
	b:SetHeight(31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	b.icon = b:CreateTexture(nil, "BACKGROUND")
	b.icon:SetTexture(ICON)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b.icon:SetWidth(20)
	b.icon:SetHeight(20)
	b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -5)

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetWidth(53)
	border:SetHeight(53)
	border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnClick", function()
		if arg1 == "RightButton" then
			HDSwitch_Panel()
		else
			HDSwitch_ToggleAll()
		end
		if this.hovered then
			this:GetScript("OnEnter")() -- refresh the count in the tooltip
		end
	end)
	b:SetScript("OnDragStart", function()
		this:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local px, py = GetCursorPosition()
			local s = Minimap:GetEffectiveScale()
			HDSwitchDB.angle = math.deg(math.atan2(py / s - my, px / s - mx))
			Place(this)
		end)
	end)
	b:SetScript("OnDragStop", function()
		this:SetScript("OnUpdate", nil)
	end)
	b:SetScript("OnEnter", function()
		this.hovered = true
		GameTooltip:SetOwner(this, "ANCHOR_LEFT")
		GameTooltip:AddLine(COLOR .. "HD Switch|r")
		local ready, reason = Ready()
		if ready then
			local on, total = 0, 0
			for _, p in ipairs(Packs()) do
				total = total + 1
				if p.on then on = on + 1 end
			end
			GameTooltip:AddLine(on .. " / " .. total .. " packs on", 1, 1, 1)
		else
			GameTooltip:AddLine(reason, 1, 0.35, 0.35)
		end
		local newer = NewerVersion()
		if newer then
			GameTooltip:AddLine("Update available: " .. newer, 0.4, 1, 0.4)
		end
		GameTooltip:AddLine("Left-click: all on / off", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Right-click: choose packs", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Drag: move", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function()
		this.hovered = nil
		GameTooltip:Hide()
	end)
	Place(b)
end

-- Startup -------------------------------------------------------------------

local warnedReason, restoreRequested = nil, false
local function CheckReady()
	Update()
	local ready, reason, locked = Ready()
	if not ready and reason ~= warnedReason then
		warnedReason = reason
		Warn()
	end
	if locked and not restoreRequested then
		-- the DLL turns every pack back on at the next refresh (safe moment)
		restoreRequested = true
		RequestRefresh()
	end
end

-- The DLL checks for updates in the background a few seconds after start; look
-- for its answer for a minute after entering the world and say it once.
local updateWait, updateSaid = 0, false
local updater = CreateFrame("Frame")
updater:Hide()
updater:SetScript("OnUpdate", function()
	updateWait = updateWait - arg1
	local newer = NewerVersion()
	if newer and not updateSaid then
		updateSaid = true
		local current = HDPack_Info and HDPack_Info() or "?"
		Print("version |cff55ff55" .. newer .. "|r is available (you have " .. current .. "). Download: " .. DOWNLOAD)
	end
	if updateSaid or updateWait <= 0 then
		this:Hide()
	end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("VARIABLES_LOADED")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
	if event == "PLAYER_LEAVING_WORLD" then
		outOfWorld = true
		return
	elseif event == "PLAYER_ENTERING_WORLD" then
		outOfWorld = false
		if refresher:IsShown() then
			refreshDelay = 0.3
		end
		-- the realm is known now; the DLL may have locked itself
		CheckReady()
		if not updateSaid and Ready() then
			updateWait = 60
			updater:Show()
		end
		return
	end
	HDSwitchDB = HDSwitchDB or {}
	BuildMinimapButton()
	CheckReady()
end)

SLASH_HDSWITCH1 = "/hd"
SLASH_HDSWITCH2 = "/hdswitch"
SlashCmdList["HDSWITCH"] = function(cmd)
	cmd = string.lower(cmd or "")
	if cmd == "check" then
		HDSwitch_Check()
	elseif cmd == "toggle" or cmd == "on" or cmd == "off" then
		local anyOn = false
		for _, p in ipairs(Packs()) do
			if p.on then anyOn = true end
		end
		if cmd == "toggle" or (cmd == "off") == anyOn then
			HDSwitch_ToggleAll()
		end
	else
		HDSwitch_Panel()
	end
end
