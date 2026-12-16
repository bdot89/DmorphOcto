-- The Party tricks page (Fun > Party tricks) and the Triggers page (Loadouts > Triggers).
-- Engine: Tricks.lua. UI.lua builds the pages (BuildTabs) and hands over its helpers as
-- DmorphOcto.UIP.Lib, since that file is at Lua's 200-locals cap.

local M = DmorphOcto
local P = M.UIP
local T = M.Tricks
local L = P.Lib
local C, ui = L.C, L.ui

-- Party tricks ------------------------------------------------------------------------

-- A colour per tile, so the page looks like a party, not a form.
local PARTY = {
	{ 1, 0.35, 0.75 }, { 0.45, 0.85, 1 }, { 1, 0.82, 0.3 }, { 0.55, 1, 0.45 },
	{ 0.75, 0.5, 1 }, { 1, 0.55, 0.3 }, { 0.3, 1, 0.85 }, { 1, 0.4, 0.4 },
	{ 0.6, 0.75, 1 }, { 1, 0.6, 0.9 }, { 0.95, 0.95, 0.5 }, { 0.5, 0.9, 0.7 },
}
-- The grid is squared to the page: it lines up with the stage above on both sides, the gap
-- between tiles is the gap under the stage (6), and the last row ends 8 px above the page
-- bottom like the sides. Sizes come out whole: (614 - 3*6) / 4 = 149 wide and, with 13
-- tricks in four rows, (226 - 3*6) / 4 = 52 high (compact: smaller icon, two lines of text,
-- full text in the tooltip).
local TILE_COLS, TILE_GAP, TILE_TOP = 4, 6, 148
local TILE_W = math.floor((L.PAGE_W - 16 - (TILE_COLS - 1) * TILE_GAP) / TILE_COLS)
local TILE_H = 74
local TILE_ROOM = L.PAGE_H - 8 - TILE_TOP

local function FitTiles(count)
	local rows = math.ceil(count / TILE_COLS)
	TILE_H = math.min(74, math.floor((TILE_ROOM - (rows - 1) * TILE_GAP) / rows))
end

local function Tile(page, i, trick)
	local compact = TILE_H < 64
	local iconSize, textX = compact and 28 or 36, compact and 44 or 52
	local col, row = math.mod(i - 1, TILE_COLS), math.floor((i - 1) / TILE_COLS)
	local colour = PARTY[math.mod(i - 1, table.getn(PARTY)) + 1]
	local tile = CreateFrame("Button", "DmorphOctoTrick" .. trick.key, page)
	tile:SetWidth(TILE_W)
	tile:SetHeight(TILE_H)
	tile:SetPoint("TOPLEFT", page, "TOPLEFT", 8 + col * (TILE_W + TILE_GAP), -TILE_TOP - row * (TILE_H + TILE_GAP))
	L.Flat(tile, C.card, colour)
	tile.colour = colour
	tile.stripe = tile:CreateTexture(nil, "ARTWORK")
	tile.stripe:SetTexture(L.WHITE)
	tile.stripe:SetVertexColor(colour[1], colour[2], colour[3], 0.85)
	tile.stripe:SetPoint("TOPLEFT", tile, "TOPLEFT", 1, -1)
	tile.stripe:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
	tile.stripe:SetWidth(4)
	tile.icon = tile:CreateTexture(nil, "ARTWORK")
	tile.icon:SetTexture(trick.icon)
	tile.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	tile.icon:SetWidth(iconSize)
	tile.icon:SetHeight(iconSize)
	tile.icon:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, compact and -6 or -8)
	tile.title = L.Font(tile:CreateFontString(nil, "OVERLAY", "GameFontNormal"), 12, colour, true)
	tile.title:SetPoint("TOPLEFT", tile, "TOPLEFT", textX, compact and -4 or -9)
	tile.title:SetWidth(TILE_W - textX - 4)
	tile.title:SetJustifyH("LEFT")
	tile.title:SetText(trick.name)
	tile.info = L.Font(tile:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
	tile.info:SetPoint("TOPLEFT", tile, "TOPLEFT", textX, compact and -18 or -25)
	tile.info:SetWidth(TILE_W - textX - 6)
	-- stops above the SPIN / SHOW badge (it used to run into it)
	tile.info:SetHeight(compact and 20 or 33)
	tile.info:SetJustifyH("LEFT")
	tile.info:SetJustifyV("TOP")
	tile.info:SetText(trick.info)
	tile.badge = L.Font(tile:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 9, C.dim)
	tile.badge:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 10, compact and 4 or 5)
	tile.badge:SetText((trick.kind == "show" and "SHOW" or (trick.kind == "now" and "NOW" or "SPIN"))
		.. (T.CanDoGroup(trick.key) and "  |cff33ff99+ GROUP|r" or "") .. ((trick.menu or trick.other) and "  |cffff9933TARGET|r" or ""))
	L.Hover(tile, 0.2)
	tile.key = trick.key
	tile:SetScript("OnClick", function()
		PlaySound("igMainMenuOptionCheckBoxOn")
		if T.BY_KEY[this.key].menu then
			-- (4.4.0) Morph my target: pick what they become
			local ok, err = M.Target.Check()
			if not ok then
				return L.SetStatus(false, err)
			end
			return L.OpenMenu(this, M.Target.MenuOptions(), function(option)
				L.SetStatus(M.Target.Pick(option))
			end)
		end
		L.SetStatus(T.Start(this.key))
	end)
	-- drag onto an action bar = a "/dmorph trick <key>" macro
	tile:RegisterForDrag("LeftButton")
	tile:SetScript("OnDragStart", function()
		local t = T.BY_KEY[this.key]
		L.SetStatus(M.PickupCommandMacro(t.name, "/dmorph trick " .. t.key, t.icon))
	end)
	tile:SetScript("OnEnter", function()
		local t = T.BY_KEY[this.key]
		L.Tooltip(this, t.name, t.info, t.helper and "Needs DmorphHelper." or nil,
			"Click to start. Drag onto an action bar for a button.")
	end)
	tile:SetScript("OnLeave", L.HideTooltip)
	return tile
end

function P.RefreshTricks()
	local stage = ui.trickStage
	if not stage then
		return
	end
	local s = T.GetState()
	local running = T.IsRunning()
	if s then
		stage.icon:SetTexture(s.trick.icon)
		stage.trick:SetText(s.trick.name .. (running and "" or (s.trick.kind == "show" and "  -  done" or "  -  landed!")))
		stage.pick:SetText(s.current or "...")
		local colour = PARTY[math.mod(s.step, table.getn(PARTY)) + 1]
		if running then
			stage.pick:SetTextColor(colour[1], colour[2], colour[3])
		else
			stage.pick:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
		end
		local share = s.steps > 0 and math.min(1, s.step / s.steps) or 1
		if s.length then
			share = s.done and 1 or math.min(1, (s.time or 0) / s.length)
		end
		stage.bar:SetWidth(math.max(1, math.floor(stage.barWidth * share)))
		stage.bar:SetVertexColor(colour[1], colour[2], colour[3], 0.9)
		stage.bar:Show()
	else
		stage.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		stage.trick:SetText("Pick a trick below")
		stage.pick:SetText("Spin the wheel!")
		stage.pick:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
		stage.bar:Hide()
	end
	L.SetEnabled(ui.trickStop, running)
	L.SetEnabled(ui.trickUndo, T.before ~= nil or (s ~= nil and s.trick.other and s.guid ~= nil))
	L.SetEnabled(ui.trickKeep, s ~= nil and s.done and s.me and s.trick.kind ~= "show" and s.current ~= nil)
	local who = T.GetWho()
	for i = 1, table.getn(T.WHO) do
		if T.WHO[i][1] == who then
			ui.trickWho:SetText("Who: " .. T.WHO[i][2])
		end
	end
	ui.trickLength:SetText("Length: " .. T.GetLength() .. " s")
	local pool = T.GetPool()
	for i = 1, table.getn(T.POOLS) do
		if T.POOLS[i][1] == pool then
			ui.trickPool:SetText("Pool: " .. T.POOLS[i][2])
		end
	end
	ui.trickAnnounce:SetText(T.GetAnnounce() and "Tell /emote: on" or "Tell /emote: off")
	L.Highlight(ui.trickAnnounce, T.GetAnnounce())
	for i = 1, table.getn(ui.trickTiles) do
		local tile = ui.trickTiles[i]
		local on = s and s.trick.key == tile.key
		local c = tile.colour
		if on then
			tile:SetBackdropColor(c[1] * 0.3, c[2] * 0.3, c[3] * 0.3, 1)
		else
			tile:SetBackdropColor(C.card[1], C.card[2], C.card[3], 1)
		end
	end
end

function P.BuildTricksPage(page)
	L.Label(page, "Party tricks", "GameFontNormal", 10, -12)
	L.Label(page, "Spins, shows and silly stuff. Only on your screen, unless you share your morph.", "GameFontDisableSmall", 104, -15)

	-- The stage: what's spinning and where it lands.
	local stage = CreateFrame("Frame", "DmorphOctoTrickStage", page)
	stage:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -36)
	stage:SetWidth(L.PAGE_W - 16)
	stage:SetHeight(TILE_TOP - 36 - TILE_GAP) -- ends one tile gap above the grid
	L.Flat(stage, C.field, C.lineHi)
	stage.icon = stage:CreateTexture(nil, "ARTWORK")
	stage.icon:SetWidth(64)
	stage.icon:SetHeight(64)
	stage.icon:SetPoint("TOPLEFT", stage, "TOPLEFT", 12, -12)
	stage.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	stage.trick = L.Font(stage:CreateFontString(nil, "OVERLAY", "GameFontNormal"), 12, C.dim, true)
	stage.trick:SetPoint("TOPLEFT", stage, "TOPLEFT", 88, -14)
	stage.pick = L.Font(stage:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"), 22, C.gold, true)
	stage.pick:SetPoint("TOPLEFT", stage, "TOPLEFT", 88, -34)
	stage.pick:SetWidth(330)
	stage.pick:SetHeight(28)
	stage.pick:SetJustifyH("LEFT")
	stage.barWidth = 330
	local well = stage:CreateTexture(nil, "BORDER")
	well:SetTexture(L.WHITE)
	well:SetVertexColor(1, 1, 1, 0.06)
	well:SetPoint("TOPLEFT", stage, "TOPLEFT", 88, -70)
	well:SetWidth(stage.barWidth)
	well:SetHeight(8)
	stage.bar = stage:CreateTexture(nil, "ARTWORK")
	stage.bar:SetTexture(L.WHITE)
	stage.bar:SetPoint("TOPLEFT", well, "TOPLEFT", 0, 0)
	stage.bar:SetHeight(8)
	ui.trickStage = stage
	local bx = L.PAGE_W - 16 - 172
	ui.trickStop = L.Button(stage, "Stop!", 82, bx, -10, function()
		L.SetStatus(T.Stop())
	end, "DmorphOctoTrickStop")
	ui.trickUndo = L.Button(stage, "Undo", 82, bx + 86, -10, function()
		L.SetStatus(T.Undo())
	end, "DmorphOctoTrickUndo")
	-- both can go on an action bar too
	ui.trickStop:RegisterForDrag("LeftButton")
	ui.trickStop:SetScript("OnDragStart", function()
		L.SetStatus(M.PickupCommandMacro("Trick stop", "/dmorph trick stop", "Interface\\Icons\\Spell_Frost_Stun"))
	end)
	ui.trickUndo:RegisterForDrag("LeftButton")
	ui.trickUndo:SetScript("OnDragStart", function()
		L.SetStatus(M.PickupCommandMacro("Trick undo", "/dmorph trick undo", "Interface\\Icons\\Spell_Holy_Restoration"))
	end)
	ui.trickKeep = L.Button(stage, "Save as loadout", 168, bx, -36, function()
		L.SetStatus(T.Keep())
	end, "DmorphOctoTrickKeep")
	ui.trickPool = L.Button(stage, "Pool: Any creature", 168, bx, -62, function()
		local options = {}
		for i = 1, table.getn(T.POOLS) do
			table.insert(options, { text = T.POOLS[i][2], key = T.POOLS[i][1], checked = T.GetPool() == T.POOLS[i][1] })
		end
		L.OpenMenu(this, options, function(option)
			T.SetPool(option.key)
		end)
	end, "DmorphOctoTrickPool")
	ui.trickPool:SetScript("OnEnter", function()
		L.Tooltip(this, "Morph roulette and Chaos", "Which creatures they pick from.")
	end)
	ui.trickPool:SetScript("OnLeave", L.HideTooltip)
	ui.trickAnnounce = L.Button(stage, "Tell /emote: off", 120, 88, -80, function()
		T.SetAnnounce(not T.GetAnnounce())
	end, "DmorphOctoTrickAnnounce")
	ui.trickAnnounce:SetHeight(18)
	ui.trickAnnounce:SetScript("OnEnter", function()
		L.Tooltip(this, "Tell everyone", "When a spin lands, an /emote says where:",
			"\"spins the DMorph morph roulette... and lands on Ragnaros!\"")
	end)
	ui.trickAnnounce:SetScript("OnLeave", L.HideTooltip)
	-- Who spins (a menu since 4.3.0 added Everyone): you, your party or raid (not you), both, or everyone in view.
	local WHO_SAYS = {
		me = "Spins change you.",
		group = "Spins change your party or raid (every member something different). Not you.",
		both = "Spins change you and your party or raid.",
		everyone = "Spins change you and every player in view, no group needed (each something different).",
	}
	ui.trickWho = L.Button(stage, "Who: Me", 112, 212, -80, function()
		local options = {}
		for i = 1, table.getn(T.WHO) do
			table.insert(options, { text = T.WHO[i][2], key = T.WHO[i][1], checked = T.GetWho() == T.WHO[i][1] })
		end
		L.OpenMenu(this, options, function(option)
			T.SetWho(option.key)
			L.SetStatus(true, WHO_SAYS[option.key])
		end)
	end, "DmorphOctoTrickWho")
	ui.trickWho:SetHeight(18)
	ui.trickWho:SetScript("OnEnter", function()
		L.Tooltip(this, "Who spins", "Others: Morph, Set and Mount roulette and Chaos (tiles marked + GROUP).",
			"Everyone = every player in view, no group needed (DmorphHelper v38).",
			"Needs DmorphHelper and SuperWoW. Only on your screen. Undo gives everyone their own look back.")
	end)
	ui.trickWho:SetScript("OnLeave", L.HideTooltip)
	-- How long a spin runs (4.3.0); every beat waits a random time, so it's never the same twice.
	ui.trickLength = L.Button(stage, "Length: 10 s", 110, 328, -80, function()
		local options = {}
		for i = 1, table.getn(T.LENGTHS) do
			local n = T.LENGTHS[i]
			table.insert(options, { text = (n == 60 and "1 minute" or (n .. " seconds")), key = n, checked = T.GetLength() == n })
		end
		L.OpenMenu(this, options, function(option)
			T.SetLength(option.key)
			L.SetStatus(true, "Spins run for " .. option.text .. ", at a random speed.")
		end)
	end, "DmorphOctoTrickLength")
	ui.trickLength:SetHeight(18)
	ui.trickLength:SetScript("OnEnter", function()
		L.Tooltip(this, "Spin length", "How long a roulette spins before it lands.",
			"The speed is random every beat: totally random!")
	end)
	ui.trickLength:SetScript("OnLeave", L.HideTooltip)

	ui.trickTiles = {}
	FitTiles(table.getn(T.LIST))
	for i = 1, table.getn(T.LIST) do
		table.insert(ui.trickTiles, Tile(page, i, T.LIST[i]))
	end
	T.OnChange(function()
		if page:IsVisible() then
			P.RefreshTricks()
		end
	end)
end

-- Triggers ------------------------------------------------------------------------------

local function Pick()
	return P.triggerPick and T.GetTriggers()[P.triggerPick]
end

function P.RefreshTriggers()
	if not ui.triggerList then
		return
	end
	local list = T.GetTriggers()
	if P.triggerPick and not list[P.triggerPick] then
		P.triggerPick = nil
	end
	if not P.triggerPick and list[1] then
		P.triggerPick = 1
	end
	ui.triggerList.SetCount(table.getn(list), true)
	if table.getn(list) == 0 then
		ui.triggerEmpty:Show()
	else
		ui.triggerEmpty:Hide()
	end
	ui.triggersOn:SetText(T.IsTriggersOn() and "Triggers: on" or "Triggers: off")
	L.Highlight(ui.triggersOn, T.IsTriggersOn())
	local trigger = Pick()
	for i = 1, table.getn(ui.triggerEdit) do
		L.SetEnabled(ui.triggerEdit[i], trigger ~= nil)
	end
	local t = trigger or {}
	for i = 1, table.getn(ui.triggerWhen) do
		L.Highlight(ui.triggerWhen[i], t.when == ui.triggerWhen[i].key)
	end
	local when = T.WHEN_BY_KEY[t.when or "buff"]
	if when and when.needsSpell and trigger then
		ui.triggerSpellRow:Show()
		if not ui.triggerSpell.typing then
			ui.triggerSpell:SetText(t.spell or "")
		end
		ui.triggerSpellIcon:SetTexture(t.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		ui.triggerMine:SetText(t.when == "debuff" and "My debuffs ..." or "My buffs ...")
	else
		ui.triggerSpellRow:Hide()
	end
	ui.triggerOutfit:SetText(t.outfit and ("Loadout: " .. t.outfit) or "Pick a loadout ...")
	if t.outfit then
		ui.triggerOutfitIcon:SetTexture(M.GetOutfitIcon(t.outfit))
	else
		ui.triggerOutfitIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
	end
	for i = 1, table.getn(ui.triggerWhat) do
		L.Highlight(ui.triggerWhat[i], (t.what or "outfit") == ui.triggerWhat[i].key)
	end
	L.Highlight(ui.triggerBack, t.back and true or false)
	L.Highlight(ui.triggerStay, trigger ~= nil and not t.back)
	ui.triggerOn:SetText(t.on and "Trigger on" or "Trigger off")
	L.Highlight(ui.triggerOn, t.on and true or false)
	local active = T.GetActive()
	if active then
		local text, what = T.DescribeTrigger(active)
		ui.triggerNow:SetText("|cff33ff99Firing now:|r " .. text .. " -> " .. what)
	elseif trigger and t.outfit and not M.GetOutfit(t.outfit) then
		ui.triggerNow:SetText("|cffff5555The loadout \"" .. t.outfit .. "\" is gone: pick another.|r")
	else
		ui.triggerNow:SetText("")
	end
end

local function Set(field, value)
	local ok, err = T.SetTriggerField(P.triggerPick, field, value)
	if not ok then
		L.SetStatus(false, err)
	end
	P.RefreshTriggers()
end

local function AuraMenu(anchor)
	local trigger = Pick()
	if not trigger then
		return
	end
	local debuff = trigger.when == "debuff"
	local auras = T.GetMyAuras(debuff)
	local options = {}
	for i = 1, table.getn(auras) do
		local a = auras[i]
		if a.name then
			table.insert(options, { text = a.name, name = a.name, texture = a.texture,
				checked = trigger.spell and strlower(trigger.spell) == strlower(a.name) })
		end
	end
	if table.getn(options) == 0 then
		return L.SetStatus(false, debuff and "You have no debuffs right now: type the name instead."
			or "You have no buffs right now: cast it (or wait for the proc), then press this again. Or type the name.")
	end
	L.OpenMenu(anchor, options, function(option)
		local index = P.triggerPick
		T.SetTriggerField(index, "icon", option.texture)
		Set("spell", option.name)
		L.SetStatus(true, "When " .. option.name .. " is on you.")
	end)
end

local function OutfitMenu(anchor)
	local names = M.GetOutfitNames()
	if table.getn(names) == 0 then
		return L.SetStatus(false, "No loadouts yet: save one on the Loadouts tab first.")
	end
	local trigger = Pick()
	local options = {}
	for i = 1, math.min(table.getn(names), 20) do
		table.insert(options, { text = names[i], name = names[i], checked = trigger and trigger.outfit == names[i] })
	end
	L.OpenMenu(anchor, options, function(option)
		Set("outfit", option.name)
	end)
end

function P.BuildTriggersPage(page)
	L.Label(page, "Triggers", "GameFontNormal", 10, -12)
	L.Label(page, "When a buff, proc or fight starts, your loadout changes. When it ends, it changes back.", "GameFontDisableSmall", 78, -15)
	ui.triggersOn = L.Button(page, "Triggers: on", 120, L.PAGE_W - 128, -8, function()
		T.SetTriggersOn(not T.IsTriggersOn())
	end, "DmorphOctoTriggersOn")

	local LIST_W = 236
	ui.triggerList = L.List(page, "DmorphOctoTriggerList", 8, -40, 92, function(row, index)
		local trigger = T.GetTriggers()[index]
		local text, what = T.DescribeTrigger(trigger)
		row.text:SetText((trigger.on and "" or "|cff888888") .. index .. ". " .. text)
		row.info:SetText(what)
		if index == P.triggerPick then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(index)
		P.triggerPick = index
		P.RefreshTriggers()
	end, nil, LIST_W, 15)
	ui.triggerEmpty = L.Label(page, "No triggers yet.\n\nPress New, pick \"Buff on me\",\nthen the buff and a loadout.", "GameFontDisableSmall", 16, -50)
	local by = -40 - 15 * L.ROW_HEIGHT - 8
	L.Button(page, "New", 56, 8, by, function()
		P.triggerPick = T.NewTrigger()
		P.RefreshTriggers()
		L.SetStatus(true, "New trigger: pick when, then the loadout.")
	end, "DmorphOctoTriggerNew")
	L.Button(page, "Delete", 60, 68, by, function()
		L.SetStatus(T.DeleteTrigger(P.triggerPick))
		P.RefreshTriggers()
	end, "DmorphOctoTriggerDelete")
	L.Button(page, "Up", 54, 132, by, function()
		if P.triggerPick then
			P.triggerPick = T.MoveTrigger(P.triggerPick, -1)
			P.RefreshTriggers()
		end
	end, "DmorphOctoTriggerUp")
	L.Button(page, "Down", 54, 190, by, function()
		if P.triggerPick then
			P.triggerPick = T.MoveTrigger(P.triggerPick, 1)
			P.RefreshTriggers()
		end
	end, "DmorphOctoTriggerDown")
	L.Label(page, "Top of the list wins when two fire.", "GameFontDisableSmall", 8, by - 28)

	local x0, fx = 256, 340
	ui.triggerEdit = {}
	local function Edit(widget)
		table.insert(ui.triggerEdit, widget)
		return widget
	end

	-- When.
	L.Label(page, "When", "GameFontNormalSmall", x0, -46)
	ui.triggerWhen = {}
	for i = 1, table.getn(T.WHEN) do
		local col, row = math.mod(i - 1, 3), math.floor((i - 1) / 3)
		local button = Edit(L.Button(page, T.WHEN[i].text, 92, fx + col * 95, -42 - row * 25, function()
			Set("when", this.key)
		end, "DmorphOctoTriggerWhen" .. T.WHEN[i].key))
		button.key = T.WHEN[i].key
		table.insert(ui.triggerWhen, button)
	end

	-- Which buff: type it or pick one you have now.
	local spellRow = CreateFrame("Frame", "DmorphOctoTriggerSpellRow", page)
	spellRow:SetPoint("TOPLEFT", page, "TOPLEFT", x0, -96)
	spellRow:SetWidth(L.PAGE_W - x0 - 8)
	spellRow:SetHeight(28)
	ui.triggerSpellRow = spellRow
	L.Label(spellRow, "Spell", "GameFontNormalSmall", 0, -6)
	ui.triggerSpellIcon = spellRow:CreateTexture(nil, "ARTWORK")
	ui.triggerSpellIcon:SetWidth(22)
	ui.triggerSpellIcon:SetHeight(22)
	ui.triggerSpellIcon:SetPoint("TOPLEFT", spellRow, "TOPLEFT", fx - x0, -2)
	ui.triggerSpellIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	ui.triggerSpell = L.EditBox(spellRow, "DmorphOctoTriggerSpell", 150, fx - x0 + 26, -2, 40)
	local function TypeSpell()
		this:ClearFocus()
		T.SetTriggerField(P.triggerPick, "icon", nil)
		Set("spell", this:GetText() ~= "" and this:GetText() or nil)
	end
	ui.triggerSpell:SetScript("OnEnterPressed", TypeSpell)
	ui.triggerSpell:SetScript("OnEditFocusGained", function()
		this.typing = true
		this:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end)
	ui.triggerSpell:SetScript("OnEditFocusLost", function()
		this.typing = nil
		this:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)
		local trigger = Pick()
		if trigger and (trigger.spell or "") ~= this:GetText() then
			T.SetTriggerField(P.triggerPick, "icon", nil)
			Set("spell", this:GetText() ~= "" and this:GetText() or nil)
		end
	end)
	ui.triggerMine = L.Button(spellRow, "My buffs ...", 96, fx - x0 + 182, -2, function()
		AuraMenu(this)
	end, "DmorphOctoTriggerMine")
	ui.triggerMine:SetScript("OnEnter", function()
		L.Tooltip(this, "Pick from what's on you", "Cast the buff (or wait for the proc), then pick it here.",
			"No typing, no spelling mistakes.")
	end)
	ui.triggerMine:SetScript("OnLeave", L.HideTooltip)

	-- Then.
	L.Label(page, "Put on", "GameFontNormalSmall", x0, -136)
	ui.triggerOutfitIcon = page:CreateTexture(nil, "ARTWORK")
	ui.triggerOutfitIcon:SetWidth(22)
	ui.triggerOutfitIcon:SetHeight(22)
	ui.triggerOutfitIcon:SetPoint("TOPLEFT", page, "TOPLEFT", fx, -132)
	ui.triggerOutfitIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	ui.triggerOutfit = Edit(L.Button(page, "Pick a loadout ...", 252, fx + 26, -132, function()
		OutfitMenu(this)
	end, "DmorphOctoTriggerOutfit"))
	ui.triggerWhat = {}
	for i = 1, table.getn(T.WHAT) do
		local button = Edit(L.Button(page, T.WHAT[i].text, 138, fx + (i - 1) * 140, -160, function()
			Set("what", this.key)
		end, "DmorphOctoTriggerWhat" .. T.WHAT[i].key))
		button.key = T.WHAT[i].key
		table.insert(ui.triggerWhat, button)
	end
	ui.triggerWhat[2]:SetScript("OnEnter", function()
		L.Tooltip(this, "Weapons only", "Only the loadout's main hand, off hand and ranged (and their glows).",
			"The rest of your look stays.")
	end)
	ui.triggerWhat[2]:SetScript("OnLeave", L.HideTooltip)

	L.Label(page, "Then", "GameFontNormalSmall", x0, -194)
	ui.triggerBack = Edit(L.Button(page, "Change back", 138, fx, -190, function()
		Set("back", true)
	end, "DmorphOctoTriggerBack"))
	ui.triggerStay = Edit(L.Button(page, "Keep it on", 138, fx + 140, -190, function()
		Set("back", false)
	end, "DmorphOctoTriggerStay"))

	ui.triggerNow = L.Label(page, "", "GameFontHighlightSmall", x0, -230, "DmorphOctoTriggerNow")
	ui.triggerNow:SetWidth(L.PAGE_W - x0 - 12)

	Edit(L.Button(page, "Test (5 s)", 120, x0, -322, function()
		L.SetStatus(T.TestTrigger(P.triggerPick))
	end, "DmorphOctoTriggerTest"))
	ui.triggerOn = Edit(L.Button(page, "Trigger on", 240, x0 + 126, -322, function()
		local trigger = Pick()
		Set("on", not (trigger and trigger.on))
	end, "DmorphOctoTriggerOn"))
	L.Label(page, "Ideas: Recklessness = a huge axe. Stealth = all black. Low health = ghost. Combat = battle gear.",
		"GameFontDisableSmall", x0, -352):SetWidth(L.PAGE_W - x0 - 12)

	T.OnChange(function()
		if page:IsVisible() then
			P.RefreshTriggers()
		end
	end)
end
