-- The HD page (World > HD packs): the HD Switch's packs, one-click choices, raids and memory inside DMorph's window.
-- What it does is in HdCore.lua, the same as in the HD Switch addon; UI.lua builds the page (BuildTabs) and hands
-- over its helpers as DmorphOcto.UIP.Lib.
-- Top to bottom: one-click choices, the packs in two columns, raids and battlegrounds, memory.

local M = DmorphOcto
local P = M.UIP
local L = P.Lib
local Core = HdSwitchCore
local C, ui = L.C, L.ui

local LEFT, GAP = 8, 6
local PRESETS_Y, HEADS_Y, PACKS_Y, PLACES_Y, MEMORY_Y = -34, -68, -84, -318, -346
local PACKS_H = 220 -- a full column: Core.ROWS packs, 22 apart
local ON, OFF = { 0.2, 1, 0.6 }, { 0.5, 0.48, 0.56 }

local function ColumnX(column, columns)
	return LEFT + (column - 1) * (math.floor((L.PAGE_W - 2 * LEFT - (columns - 1) * GAP) / columns) + GAP)
end

-- The last column ends at the page's edge, whatever the division leaves over.
local function Wide(column, columns)
	return (column < columns and ColumnX(column + 1, columns) - GAP or L.PAGE_W - LEFT) - ColumnX(column, columns)
end

local function Tip(frame, title, line1, line2)
	frame:SetScript("OnEnter", function()
		L.Tooltip(this, title, line1, line2)
	end)
	frame:SetScript("OnLeave", L.HideTooltip)
end

-- The menu of a place: leave as it is / original characters / original game.
local function PlaceMenu()
	local place = this.place
	local key, options = Core.GetAuto(place), {}
	for i = 1, table.getn(Core.AUTO) do
		local a = Core.AUTO[i]
		options[i] = { text = a.text, key = a.key, checked = key == a.key }
	end
	L.OpenMenu(this, options, function(option)
		Core.SetAuto(place, option.key)
	end, true)
end

local function PackButton(page, i)
	local b = L.Button(page, "", 100, LEFT, PACKS_Y, function()
		PlaySound("igMainMenuOptionCheckBoxOn")
		Core.Set(this.letter, not this.on)
	end, "DmorphOctoHdPack" .. i)
	b.label:ClearAllPoints()
	b.label:SetPoint("LEFT", b, "LEFT", 26, 0)
	b.label:SetPoint("RIGHT", b, "RIGHT", -36, 0)
	b.label:SetJustifyH("LEFT")
	b.light = b:CreateTexture(nil, "OVERLAY")
	b.light:SetTexture(L.WHITE)
	b.light:SetWidth(8)
	b.light:SetHeight(8)
	b.light:SetPoint("LEFT", b, "LEFT", 10, 0)
	b.state = L.Font(b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
	b.state:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b:SetScript("OnEnter", function()
		if Core.INFO[this.letter] then
			L.Tooltip(this, DmorphOcto_T(Core.Name(this.letter)), Core.INFO[this.letter])
		end
	end)
	b:SetScript("OnLeave", L.HideTooltip)
	return b
end

-- One pack in its place. step: from one row to the next.
local function ShowPack(b, p, column, row, step)
	b.letter, b.on = p.letter, p.on
	b:SetWidth(Wide(column, 2))
	b:SetHeight(step - 4)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", b:GetParent(), "TOPLEFT", ColumnX(column, 2), PACKS_Y - (row - 1) * step)
	b:SetText(Core.Name(p.letter))
	b.state:SetText(p.on and "on" or "off")
	local colour = p.on and ON or OFF
	b.state:SetTextColor(colour[1], colour[2], colour[3])
	b.light:SetVertexColor(colour[1], colour[2], colour[3], p.on and 1 or 0.5)
	b.label:SetTextColor(C.text[1], C.text[2], C.text[3], p.on and 1 or 0.6)
	b:Show()
end

local function Show(frame, on)
	if on then
		frame:Show()
	else
		frame:Hide()
	end
end

function P.RefreshHd()
	local page = ui.hdPage
	if not page then
		return
	end
	local ready, reason = Core.Ready()
	local columns, count, on = { {}, {} }, 0, 0
	if ready then
		columns[1], columns[2] = Core.Columns()
	end
	-- fewer packs: a little more air, the block stays as high as it is
	local rows = math.min(Core.ROWS, math.max(table.getn(columns[1]), table.getn(columns[2]), 7))
	local step = math.floor(PACKS_H / rows)
	for column = 1, 2 do
		for row = 1, math.min(table.getn(columns[column]), Core.ROWS) do
			count = count + 1
			local p = columns[column][row]
			on = on + (p.on and 1 or 0)
			ShowPack(page.packs[count], p, column, row, step)
		end
		Show(page.heads[column], table.getn(columns[column]) > 0)
	end
	for i = count + 1, table.getn(page.packs) do
		page.packs[i]:Hide()
	end
	local any, preset = count > 0, Core.GetPreset()
	for i = 1, table.getn(page.presets) do
		Show(page.presets[i], any)
		L.Highlight(page.presets[i], page.presets[i].key == preset)
	end
	Show(page.title, any)
	page.count:SetText(any and (on .. " / " .. count) or "")
	page.none:SetText(ready and "No HD packs yet. Get them in the Octo Installer:" or reason)
	Show(page.none, not any)
	page.link:SetText(Core.DOWNLOAD)
	Show(page.link, ready and not any)
	for i = 1, table.getn(page.places) do
		local b = page.places[i]
		local key, text = Core.GetAuto(b.place)
		b:SetText(Core.PLACES[i].text .. ": " .. text)
		L.Highlight(b, key ~= nil)
		L.SetEnabled(b, Core.CanAuto())
		Show(b, any)
	end
	page.warn:SetText(Core.GetMemoryWarning() and "Memory warning: on" or "Memory warning: off")
	L.Highlight(page.warn, Core.GetMemoryWarning())
	L.SetEnabled(page.warn, HDPack_Memory ~= nil)
	Show(page.warn, any)
	local checked = Core.GetCheck()
	page.check:SetText(checked and ("Checking: " .. checked .. "%") or "Check my packs")
	L.SetEnabled(page.check, Core.CanCheck() and not checked)
	Show(page.check, any)
	local text, share, low = Core.MemoryText()
	Show(page.memory, any and text)
	if text then
		page.memory.text:SetText("Memory: " .. text)
		page.memory.bar:SetWidth(math.max(1, math.floor(page.memory:GetWidth() * math.min(1, share))))
		local colour = low and { 1, 0.33, 0.33 } or C.accent
		page.memory.bar:SetVertexColor(colour[1], colour[2], colour[3], 0.55)
	end
end

function P.BuildHdPage(page)
	ui.hdPage = page
	page.title = L.Label(page, "Your packs", "GameFontNormal", 10, -12)
	page.count = L.Font(page:CreateFontString(nil, "OVERLAY", "GameFontNormal"), 12, C.gold, true)
	page.count:SetPoint("TOPRIGHT", page, "TOPRIGHT", -10, -12)

	page.presets = {}
	for i = 1, table.getn(Core.PRESETS) do
		local b = L.Button(page, Core.PRESETS[i].text, Wide(i, 4), ColumnX(i, 4), PRESETS_Y, function()
			PlaySound("igMainMenuOptionCheckBoxOn")
			Core.SetPreset(this.key)
		end, "DmorphOctoHdPreset" .. i)
		b.key = Core.PRESETS[i].key
		Tip(b, Core.PRESETS[i].text, Core.PRESETS[i].info)
		page.presets[i] = b
	end

	page.heads, page.packs = {}, {}
	for i = 1, 2 do
		page.heads[i] = L.Label(page, Core.COLUMNS[i], "GameFontDisableSmall", ColumnX(i, 2) + 2, HEADS_Y)
	end
	for i = 1, Core.ROWS * 2 do
		page.packs[i] = PackButton(page, i)
	end
	page.none = L.Font(page:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), 12, C.text)
	page.none:SetPoint("TOPLEFT", page, "TOPLEFT", 60, -150)
	page.none:SetWidth(L.PAGE_W - 120)
	page.none:SetJustifyH("CENTER")
	page.link = L.EditBox(page, "DmorphOctoHdLink", 320, math.floor((L.PAGE_W - 320) / 2), -174, 120)
	page.link:SetScript("OnEditFocusGained", function()
		this:HighlightText()
	end)

	page.places = {}
	for i = 1, table.getn(Core.PLACES) do
		local b = L.Button(page, "", Wide(i, 3), ColumnX(i, 3), PLACES_Y, PlaceMenu, "DmorphOctoHdPlace" .. i)
		b.place = Core.PLACES[i].key
		Tip(b, "Lighter where it is busy", "Switches by itself after the loading screen, and back when you leave.")
		page.places[i] = b
	end
	page.warn = L.Button(page, "", Wide(3, 3), ColumnX(3, 3), PLACES_Y, function()
		Core.SetMemoryWarning(not Core.GetMemoryWarning())
	end, "DmorphOctoHdWarn")
	Tip(page.warn, "Memory warning", "WoW can use 4 GB at most, whatever your PC has. When it's full, the game closes.")

	-- the memory bar, as wide as the two buttons above it, and as high
	local m = CreateFrame("Frame", "DmorphOctoHdMemory", page)
	page.memory = m
	m:SetWidth(ColumnX(3, 3) - GAP - LEFT)
	m:SetHeight(22)
	m:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT, MEMORY_Y)
	m.well = m:CreateTexture(nil, "BACKGROUND")
	m.well:SetTexture(L.WHITE)
	m.well:SetVertexColor(1, 1, 1, 0.06)
	m.well:SetAllPoints(m)
	m.bar = m:CreateTexture(nil, "BORDER")
	m.bar:SetTexture(L.WHITE)
	m.bar:SetPoint("TOPLEFT", m, "TOPLEFT", 0, 0)
	m.bar:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 0)
	m.text = L.Font(m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 10, C.text)
	m.text:SetPoint("CENTER", m, "CENTER", 0, 0)
	m:EnableMouse(true)
	m:SetScript("OnEnter", function()
		local last = Core.LastText()
		L.Tooltip(this, "WoW's memory", "WoW can use 4 GB at most, whatever your PC has. When it's full, the game closes.",
			last and ("Last switch: " .. last))
	end)
	m:SetScript("OnLeave", L.HideTooltip)
	page.check = L.Button(page, "Check my packs", Wide(3, 3), ColumnX(3, 3), MEMORY_Y, Core.Check, "DmorphOctoHdCheck")
	Tip(page.check, "Check my packs", "Looks for missing or damaged packs. The answer comes in the chat.")
	Core.OnChange(function()
		if page:IsVisible() then
			P.RefreshHd()
		end
	end)
end

-- Opens the window on this page.
function M.OpenHd()
	M.OpenPage("hd")
end

-- /hd without the HD Switch addon opens this page (that addon loads later and takes the command over).
SLASH_HDSWITCH1 = "/hd"
SLASH_HDSWITCH2 = "/hdswitch"
SlashCmdList["HDSWITCH"] = function(cmd)
	cmd = strlower(cmd or "")
	local on = Core.Count()
	if cmd == "check" then
		Core.Check()
	elseif cmd == "toggle" or (cmd == "on" and on == 0) or (cmd == "off" and on > 0) then
		Core.Toggle()
	elseif cmd ~= "on" and cmd ~= "off" then
		M.OpenHd()
	end
end
