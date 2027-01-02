-- HD Switch: turn the OctoWoW HD graphics packs (Data\patch-X.mpq) on and off
-- without leaving the game. DmorphHelper.dll (or HDToggle.dll) does the actual
-- work and HdCore.lua the thinking; this file is the minimap button, the panel,
-- the key bindings and the /hd command. Which packs are off is kept by the DLL and
-- applies from game start.
-- Works on OctoWoW only: the DLL checks the server and locks itself elsewhere.

BINDING_HEADER_HDSWITCH = "HD Switch"
BINDING_NAME_HDSWITCH_TOGGLE = "Toggle HD packs on / off"
BINDING_NAME_HDSWITCH_PANEL = "Show the HD Switch panel"

local Core = HdSwitchCore
local COLOR = "|cff66ccff"
local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
local Print = Core.Print

-- newer version found by the DLL's update check ("1.2.3"), or nil
local function NewerVersion()
	return HDPack_Update and HDPack_Update() or nil
end

function HDSwitch_ToggleAll()
	Core.Toggle()
end

function HDSwitch_Check()
	Core.Check()
end

-- Panel ---------------------------------------------------------------------
-- The same order as DMorph's HD page: one-click choices, the packs in two columns, raids and battlegrounds, memory.

local panel, rows = nil, {}
local SIDE, COLUMN, GAP = 24, 240, 12
local WIDE = 2 * COLUMN + GAP
local Update -- defined below

local function Text(parent, font)
	return parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
end

-- text, more: a text, or a function that gives one (nil = no such line)
local function Tip(frame, title, text, more)
	frame:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
		GameTooltip:AddLine(title)
		GameTooltip:AddLine(text, 1, 1, 1, 1)
		local line = more and more()
		if line then
			GameTooltip:AddLine(line, 0.8, 0.8, 0.8, 1)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

local buttons = 0
local function Button(text, width, onClick)
	buttons = buttons + 1
	local b = CreateFrame("Button", "HDSwitchButton" .. buttons, panel, "UIPanelButtonTemplate")
	b:SetWidth(width)
	b:SetHeight(22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function Check(name, text, onClick)
	local r = CreateFrame("CheckButton", name, panel, "UICheckButtonTemplate")
	r:SetWidth(22)
	r:SetHeight(22)
	r.label = Text(r, "GameFontHighlight")
	r.label:SetPoint("LEFT", r, "RIGHT", 2, 1)
	r.label:SetText(text or "")
	r:SetScript("OnClick", onClick)
	return r
end

-- DMorph's own switches, for players who have both. get() -> nil: this helper has no such thing.
local DMORPH = {
	{ text = "Moving cloth and chains", info = "DMorph's capes, coats and chains swing by themselves.",
		get = function(M) return M.CanChainPhysics and M.CanChainPhysics() and not M.GetAccount().chainsOff end,
		set = function(M, on) M.SetChainPhysics(on) end },
	{ text = "Whole-blade glows", info = "The newer glows that cover the whole weapon.",
		get = function(M) return M.GetShaderGlows and M.GetShaderGlows() end,
		set = function(M, on) M.SetShaderGlows(on) end },
	{ text = "Camera shakes", info = "DMorph's own shakes, such as a heavy slam.",
		get = function(M) return M.CanShake and M.CanShake() and not M.GetAccount().shakesOff end,
		set = function(M, on) M.SetShakes(on) end },
	{ text = "Other players' morphs", info = "Players with DMorph look the way they chose.",
		get = function(M) local _, seeing = M.GetShareStatus() return seeing end,
		set = function(M, on) M.SetSeeing(on) end },
}

local function BuildPanel()
	panel = CreateFrame("Frame", "HDSwitchPanel", UIParent)
	panel:SetWidth(WIDE + 2 * SIDE)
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

	local close = CreateFrame("Button", "HDSwitchPanelClose", panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -6)

	panel.heads = {}
	for i = 1, 2 do
		panel.heads[i] = Text(panel)
		panel.heads[i]:SetText(Core.COLUMNS[i])
	end
	panel.dmorphHead = Text(panel)
	panel.dmorphHead:SetText("DMorph")

	panel.presets = {}
	for i, preset in ipairs(Core.PRESETS) do
		local b = Button(preset.text, (WIDE - 3 * GAP) / 4, function()
			Core.SetPreset(this.key)
		end)
		b.key = preset.key
		Tip(b, preset.text, preset.info)
		panel.presets[i] = b
	end

	panel.places = {}
	for i, place in ipairs(Core.PLACES) do
		local b = Button("", COLUMN, function()
			-- the next one of the three
			local now = Core.GetAuto(this.place)
			for k, a in ipairs(Core.AUTO) do
				if a.key == now then
					return Core.SetAuto(this.place, (Core.AUTO[k + 1] or Core.AUTO[1]).key)
				end
			end
		end)
		b.place = place.key
		Tip(b, place.text, "Switches by itself after the loading screen, and back when you leave.")
		panel.places[i] = b
	end

	local FULL = "WoW can use 4 GB at most, whatever your PC has. When it's full, the game closes."
	local m = CreateFrame("Frame", "HDSwitchMemory", panel)
	panel.memory = m
	m:SetWidth(WIDE)
	m:SetHeight(18)
	m.well = m:CreateTexture(nil, "BACKGROUND")
	m.well:SetTexture(0, 0, 0, 0.6)
	m.well:SetAllPoints(m)
	m.bar = m:CreateTexture(nil, "BORDER")
	m.bar:SetPoint("TOPLEFT", m, "TOPLEFT", 0, 0)
	m.bar:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 0)
	m.text = Text(m, "GameFontHighlightSmall")
	m.text:SetPoint("CENTER", m, "CENTER", 0, 0)
	m:EnableMouse(true)
	Tip(m, "WoW's memory", FULL, function()
		local last = Core.LastText()
		return last and "Last switch: " .. last
	end)

	panel.warn = Check("HDSwitchWarnCheck", "Memory warning", function()
		Core.SetMemoryWarning(this:GetChecked() and true or false)
	end)
	Tip(panel.warn, "Memory warning", FULL)
	panel.minimap = Check("HDSwitchMinimapCheck", "Minimap button", function()
		HDSwitchDB.noMinimap = not this:GetChecked() and true or nil
		if HDSwitchDB.noMinimap then
			Print("the minimap button is hidden. |cffffff00/hd|r opens this window.")
		end
		Update()
	end)
	Tip(panel.minimap, "Minimap button", "Left-click: all on or off. Right-click: this window.")

	panel.dmorph = {}
	for i, d in ipairs(DMORPH) do
		local r = Check("HDSwitchDmorph" .. i, d.text, function()
			this.what.set(DmorphOcto, this:GetChecked() and true or false)
			Update()
		end)
		r.what = d
		Tip(r, d.text, d.info)
		panel.dmorph[i] = r
	end

	panel.check = Button("Check my packs", COLUMN, function()
		HDSwitch_Check()
	end)
	Tip(panel.check, "Check my packs", "Looks for missing or damaged packs. The answer comes in the chat.")
	panel.open = Button("Open DMorph", COLUMN, function()
		panel:Hide()
		DmorphOcto.ToggleUI()
	end)
	panel:SetScript("OnShow", function() Update() end)
end

local function Row(i)
	if rows[i] then
		return rows[i]
	end
	local r = Check("HDSwitchRow" .. i, nil, function()
		Core.Set(this.pack, this:GetChecked() and true or false)
	end)
	r:SetScript("OnEnter", function()
		if Core.INFO[this.pack] then
			GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
			GameTooltip:AddLine(Core.Name(this.pack))
			GameTooltip:AddLine(Core.INFO[this.pack], 1, 1, 1, 1)
			GameTooltip:Show()
		end
	end)
	r:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	rows[i] = r
	return r
end

-- column: 1 or 2
local function At(frame, column, y, left)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", panel, "TOPLEFT", SIDE + (column - 1) * (COLUMN + GAP) + (left or 0), y)
end

local function Show(frame, on)
	if on then
		frame:Show()
	else
		frame:Hide()
	end
end

Update = function()
	local ready, _, locked = Core.Ready()
	local on = Core.Count()
	if HDSwitchMinimapButton then
		Show(HDSwitchMinimapButton, not locked and not HDSwitchDB.noMinimap)
		HDSwitchMinimapButton.icon:SetDesaturated(on == 0 or not ready)
	end
	if locked and panel then
		panel:Hide()
	end
	if not panel or not panel:IsShown() then
		return
	end

	local y, now = -48, Core.GetPreset()
	for i, b in ipairs(panel.presets) do
		At(b, 1, y, (i - 1) * ((WIDE - 3 * GAP) / 4 + GAP))
		if b.key == now then
			b:LockHighlight()
		else
			b:UnlockHighlight()
		end
	end

	-- the packs
	y = y - 36
	local columns, n, most = { Core.Columns() }, 0, 0
	for c, list in ipairs(columns) do
		At(panel.heads[c], c, y)
		Show(panel.heads[c], list[1])
		for i, p in ipairs(list) do
			n = n + 1
			local r = Row(n)
			r.pack = p.letter
			r.label:SetText(Core.Name(p.letter))
			r:SetChecked(p.on and 1 or nil)
			At(r, c, y - 16 - (i - 1) * 22, -4)
			r:Show()
		end
		most = math.max(most, table.getn(list))
	end
	for i = n + 1, table.getn(rows) do
		rows[i]:Hide()
	end
	y = y - 16 - most * 22 - 12

	for i, b in ipairs(panel.places) do
		local _, text = Core.GetAuto(b.place)
		b:SetText(Core.PLACES[i].text .. ": " .. text)
		if Core.CanAuto() then b:Enable() else b:Disable() end
		At(b, i, y)
	end
	y = y - 30

	-- memory
	local text, share, low = Core.MemoryText()
	Show(panel.memory, text)
	if text then
		At(panel.memory, 1, y)
		panel.memory.bar:SetWidth(math.max(1, math.floor(WIDE * math.min(1, share))))
		if low then
			panel.memory.bar:SetTexture(1, 0.33, 0.33, 0.6)
		else
			panel.memory.bar:SetTexture(0.4, 0.8, 1, 0.45)
		end
		panel.memory.text:SetText("Memory: " .. text)
		y = y - 24
	end
	panel.minimap:SetChecked(not HDSwitchDB.noMinimap and 1 or nil)
	At(panel.minimap, 1, y, -4)
	Show(panel.warn, text)
	panel.warn:SetChecked(Core.GetMemoryWarning() and 1 or nil)
	At(panel.warn, 2, y, -4)
	y = y - 32

	-- DMorph, for players who have both
	local M = DmorphOcto
	Show(panel.dmorphHead, M)
	Show(panel.open, M)
	local place = 0
	if M then
		At(panel.dmorphHead, 1, y)
		y = y - 16
	end
	for _, r in ipairs(panel.dmorph) do
		local is = nil
		if M then
			is = r.what.get(M)
		end
		Show(r, is ~= nil)
		if is ~= nil then
			r:SetChecked(is and 1 or nil)
			At(r, math.mod(place, 2) + 1, y - math.floor(place / 2) * 22, -4)
			place = place + 1
		end
	end
	if place > 0 then
		y = y - math.ceil(place / 2) * 22 - 10
	end

	local checked = Core.GetCheck()
	panel.check:SetText(checked and ("Checking: " .. checked .. "%") or "Check my packs")
	if Core.CanCheck() and not checked then panel.check:Enable() else panel.check:Disable() end
	panel.check:SetWidth(M and COLUMN or WIDE)
	At(panel.check, 1, y)
	At(panel.open, 2, y)
	panel:SetHeight(-y + 22 + 22)
end
Core.OnChange(function() Update() end)

function HDSwitch_Panel()
	if not Core.Ready() then
		return Core.Warn()
	end
	if not panel then
		BuildPanel()
	end
	if panel:IsShown() then
		panel:Hide()
	else
		panel:Show()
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
		local ready, reason = Core.Ready()
		if ready then
			local on, total = Core.Count()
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
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function()
		this.hovered = nil
		GameTooltip:Hide()
	end)
	Place(b)
end

-- Startup -------------------------------------------------------------------

local warnedReason
local function CheckReady()
	Update()
	local ready, reason = Core.Ready()
	if not ready and reason ~= warnedReason then
		warnedReason = reason
		Core.Warn()
	end
end

-- The DLL checks for updates in the background a few seconds after start; look
-- for its answer every five seconds for a minute after entering the world and say it once.
-- DmorphHelper.dll has no such check (DMorph's own updates bring it), so there is nothing to wait for.
local updateWait, updateNext = 0, 0
local updater = CreateFrame("Frame")
updater:Hide()
updater:SetScript("OnUpdate", function()
	updateWait, updateNext = updateWait - arg1, updateNext - arg1
	if updateNext > 0 then
		return
	end
	updateNext = 5
	local newer = NewerVersion()
	if newer then
		local current = HDPack_Info and HDPack_Info() or "?"
		Print("version |cff55ff55" .. newer .. "|r is available (you have " .. current .. "). Download: " .. Core.DOWNLOAD)
	end
	if newer or updateWait <= 0 then
		this:Hide()
	end
end)

local entered = false
local events = CreateFrame("Frame")
events:RegisterEvent("VARIABLES_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
	if event == "PLAYER_ENTERING_WORLD" then
		-- the realm is known now; the DLL may have locked itself
		CheckReady()
		if not entered and HDPack_Update and not DmorphHelper_GetHdSwitch and Core.Ready() then
			updateWait, updateNext = 60, 5
			updater:Show()
		end
		entered = true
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
	local on = Core.Count()
	if cmd == "check" then
		HDSwitch_Check()
	elseif cmd == "toggle" or (cmd == "on" and on == 0) or (cmd == "off" and on > 0) then
		Core.Toggle()
	elseif cmd ~= "on" and cmd ~= "off" then
		HDSwitch_Panel()
	end
end
