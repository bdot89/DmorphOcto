-- DMorph for OctoWoW: the morph window.
--
-- Left: your character in a dressing room (your race's dress-up backdrop),
-- with the morphable slots around it. Right: tabs to browse every creature
-- model (a grid of 3D previews, or a list), skins for your mount, favourites, races and NPC looks,
-- weapon glows, items per slot, item sets and a wardrobe of saved outfits. Everything goes
-- through the DmorphOcto.* functions in DmorphOcto.lua, the same ones the chat
-- commands use.
--
-- No white flashes: a model frame draws its model white until the textures
-- have loaded. So every model here loads out of sight first, below an opaque
-- layer, and is raised above it once it has had time to finish. The character
-- preview keeps two PlayerModels for this and swaps them, and never reloads
-- one that is still loading.
--
-- 1.12 API: scripts read `this`/`arg1` instead of taking arguments, there is
-- no SetSize, lists use FauxScrollFrameTemplate, and regions that share a draw
-- layer have no fixed order, so whatever must stack sits on child frames with
-- explicit frame levels. 3D previews by display ID need ClassicAPI's
-- Model:SetDisplayInfo; without it the Models tab shows a list.

local M = DmorphOcto

local W, H = 1002, 662
local ART_W, ART_H, PLATE_H = 318, 383, 44
local PAGE_X, PAGE_Y, PAGE_W, PAGE_H = 352, -232, 630, 382
local ROW_HEIGHT, LIST_ROWS, LIST_WIDTH = 18, 15, 590
-- Every list tab (2.21.0, user: "all tabs with lists should have this same
-- layout"): the list on the left, a preview box on the right.
local BOX_W, LIST_W = 178, 410
local TILE_W, TILE_H, TILE_GAP, GRID_COLS = 128, 132, 6, 4
-- ClassicAPI dresses at most 8 NPC preview models at a time, so 8 tiles.
local PAGE_SIZE = 8
-- How long a model loads out of sight before it's shown.
local REVEAL = 0.45
-- The least time between two model changes in one preview (see LoadView).
local SETTLE = 0.6
-- After a morph the game rebuilds your character; a second change before it
-- has finished can mix the two looks' textures. Clicks closer than this wait.
local GATE = 0.35
local MIN_SCALE, MAX_SCALE = 0.6, 1.6
-- Zooming the character: how far it comes towards you (model units, about a
-- yard each), per mouse wheel notch and at most.
local ZOOM_STEP, ZOOM_MIN, ZOOM_MAX = 0.3, -1.5, 3
local MENU_ROWS, MENU_WIDTH = 20, 170
local WHITE = "Interface\\Buttons\\WHITE8X8"
local RACE_ICONS_FILE = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races"

-- GetInventorySlotInfo() names, for the empty-slot icons.
local SLOT_KEYS = {
	[1] = "HeadSlot", [3] = "ShoulderSlot", [4] = "ShirtSlot", [5] = "ChestSlot",
	[6] = "WaistSlot", [7] = "LegsSlot", [8] = "FeetSlot", [9] = "WristSlot",
	[10] = "HandsSlot", [15] = "BackSlot", [16] = "MainHandSlot",
	[17] = "SecondaryHandSlot", [18] = "RangedSlot", [19] = "TabardSlot",
}
-- Paper-doll layout: slots down the left and right of the model.
local LEFT_SLOTS = { 1, 3, 15, 5, 4, 19 }
local RIGHT_SLOTS = { 9, 10, 6, 7, 8 }

-- Per race ID (DmorphOcto.RACES): the dress-up backdrop, and the male icon's
-- cell { left, right, top } in the character-create race icons, from the
-- client's CharacterCreate.lua. The female icon sits half the sheet lower.
local RACE_ART = { "Human", "Orc", "Dwarf", "NightElf", "Scourge", "Tauren", "Gnome", "Troll", "Goblin", "BloodElf" }
local RACE_ICONS = {
	{ 0, 0.125, 0 }, { 0.375, 0.5, 0.25 }, { 0.125, 0.25, 0 }, { 0.375, 0.5, 0 }, { 0.125, 0.25, 0.25 },
	{ 0, 0.125, 0.25 }, { 0.25, 0.375, 0 }, { 0.25, 0.375, 0.25 }, { 0.5, 0.625, 0 }, { 0.5, 0.625, 0.25 },
}
-- UnitRace() tokens whose dress-up backdrop has another name.
local ART_TOKENS = { HighElf = "BloodElf" }

-- Creature model entries by kind (DmorphOcto.KIND_*). Items and sets use 0 and 2.
local KIND_COLORS = { [0] = { 1, 1, 1 }, [1] = { 0.62, 0.76, 0.92 }, [2] = { 0.45, 1, 0.6 }, [3] = { 0.45, 1, 0.6 }, [4] = { 1, 0.82, 0.3 } }
local KIND_NOTES = {
	[0] = "A creature from the world database.",
	[1] = "No creature has this look, so it's named after its model file.",
	[2] = "New in OctoWoW: a creature from Turtle WoW's database.",
	[3] = "New in OctoWoW, named after its model file.",
	[4] = "Ported from a later expansion: needs the DMorph packs (Octo Installer), others without them see your own look.",
}

-- The top row, in order (3.0, user: "more professional, tidier"). A tab with `group` sits
-- in a smaller row under its parent, shown while that group is open. `name` keeps
-- the frame names of the old tab labels.
local TABS = {
	{ key = "home", text = "My look", name = "Home" },
	{ key = "sets", text = "Sets" },
	{ key = "items", text = "Items" },
	{ key = "slutmog", text = "Slutmog", group = "items" },
	{ key = "extra", text = "Extras", name = "Extrawear" },
	{ key = "glows", text = "Glows" },
	{ key = "models", text = "Models" },
	-- (16 Dec 2026, user: "a section for all our models we are making call it Upsi's Specials! next to the models tab")
	{ key = "specials", text = "Upsi's Specials", name = "Specials" },
	{ key = "races", text = "Races" },
	{ key = "favourites", text = "Favourites", group = "models" },
	{ key = "mounts", text = "Mounts" },
	{ key = "wardrobe", text = "Loadouts", name = "Wardrobe" },
	{ key = "triggers", text = "Triggers", group = "wardrobe" },
	{ key = "weather", text = "World", name = "Weather" },
	{ key = "hd", text = "HD packs", name = "HD", group = "weather" },
	{ key = "pvp", text = "PvP", name = "PvP" },
	{ key = "fun", text = "Fun", name = "Fun" },
	{ key = "tricks", text = "Party tricks", name = "Tricks", group = "fun" },
}
local TAB_GAP = 3
-- The gold star of the raid target icons marks favourites.
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local FAV_FILTERS = {
	{ text = "All favourites" },
	{ text = "Models", kind = "model" },
	{ text = "Mounts", kind = "mount" },
	{ text = "Sets", kind = "set" },
	{ text = "Items", kind = "item" },
	{ text = "Extras", kind = "extra" },
}

local frame -- the window, built the first time it opens
local ui = {
	tabs = {}, pages = {}, slots = {}, raceButtons = {}, raceCells = {}, tiles = {}, page = 1,
	creator = {}, creatorRows = {}, mountRows = {}, glowSlots = {}, iconAsked = {}, boxes = {},
}
-- Helpers of the preview boxes and the list tabs (one table: Lua 5.0 allows
-- 200 locals in a chunk and 32 upvalues in a function).
local P = {}
local currentTab = "home"
local itemSlot = 1 -- the slot the Items tab is browsing
local selectedOutfit
local pendingDelete
local buttonCount = 0

local function SetStatus(ok, message)
	if not frame then
		return
	end
	ui.status:SetText(message or "")
	if ok then
		ui.status:SetTextColor(0.6, 1, 0.6)
	else
		ui.status:SetTextColor(1, 0.4, 0.4)
	end
end

-- 16296 -> "16,296"
local function Commas(n)
	local text, out = tostring(n), ""
	while strlen(text) > 3 do
		out = "," .. strsub(text, -3) .. out
		text = strsub(text, 1, -4)
	end
	return text .. out
end

-- 1 -> "1 item", 1234 -> "1,234 items"
local function Count(n, word)
	if n == 1 then
		return "1 " .. word
	end
	return Commas(n) .. " " .. word .. "s"
end

-- Steps through n positions, wrapping round.
local function Wrap(pos, step, n)
	return math.mod(pos - 1 + step + n * 4, n) + 1
end

-- Window settings shared by all characters: views, filters, sorting, size.
local function Prefs()
	local account = M.GetAccount()
	if type(account.ui) ~= "table" then
		account.ui = {}
	end
	local p = account.ui
	if not M.MODEL_FILTERS[p.filter] then
		p.filter = 1
	end
	if not M.ITEM_FILTERS[p.itemFilter] then
		p.itemFilter = 1
	end
	if not M.SET_FILTERS[p.setFilter] then
		p.setFilter = 1
	end
	if not M.QUALITY_FILTERS[p.itemQuality] then
		p.itemQuality = 1
	end
	if not M.QUALITY_FILTERS[p.setQuality] then
		p.setQuality = 1
	end
	-- The item kind per slot (cloth, dagger, ...), and the sets' armour.
	if type(p.itemTypes) ~= "table" then
		p.itemTypes = {}
	end
	for slot, kind in pairs(p.itemTypes) do
		if not (M.SLOT_NAMES[slot] and M.ITEM_TYPE_NAMES[kind]) then
			p.itemTypes[slot] = nil
		end
	end
	if not M.ITEM_TYPE_NAMES[p.setType or 0] then
		p.setType = nil
	end
	if not FAV_FILTERS[p.favFilter] then
		p.favFilter = 1
	end
	if type(p.scale) ~= "number" or p.scale < MIN_SCALE or p.scale > MAX_SCALE then
		p.scale = 1
	end
	return p
end

-- The look -------------------------------------------------------------------

-- 2.21.0, user: "neat like OctoBG and ShootyEPGP, but more vibrant". Flat dark
-- panels with 1 px borders (OctoBG's flat style, seen working in game),
-- DMorph's purple (the project page's #b46bff) for what's picked and hovered,
-- gold for what you have on, and Roboto once the client says it loaded.
local C = {
	-- (14 Dec 2026) the skin's colours, measured on the user's mockup (docs\src\skin-mock.png)
	bg = { 0.059, 0.067, 0.082 }, panel = { 0.047, 0.047, 0.067 }, card = { 0.09, 0.098, 0.114 },
	field = { 0.035, 0.035, 0.05 }, btn = { 0.17, 0.165, 0.19 }, line = { 0.255, 0.247, 0.267 },
	cream = { 0.93, 0.86, 0.72 },
	lineHi = { 0.5, 0.38, 0.7 }, text = { 0.94, 0.93, 0.96 }, dim = { 0.62, 0.6, 0.68 },
	accent = { 0.71, 0.42, 1 }, deep = { 0.29, 0.15, 0.5 }, gold = { 1, 0.82, 0.3 },
}
local FONTS = { friz = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", roboto = "Interface\\AddOns\\DmorphOcto\\media\\fonts\\FiraSansCondensed-Regular.ttf",
	semi = "Interface\\AddOns\\DmorphOcto\\media\\fonts\\FiraSansCondensed-SemiBold.ttf", title = "Fonts\\MORPHEUS.TTF" }
-- A failed SetFont keeps the old font, so GetFont tells whether Fira loaded
-- (a font file added while the game runs needs a game restart).
local function UIFont()
	if not FONTS.ui then
		FONTS.ui = FONTS.friz
		FONTS.bold = FONTS.friz
		-- Chinese and Korean (Locale.lua): Fira has none of their letters; the game's font has.
		if DmorphOcto_L and DmorphOcto_L.UseGameFont() then
			return FONTS.ui
		end
		local probe = UIParent:CreateFontString(nil, "OVERLAY")
		probe:SetFont(FONTS.roboto, 12, "")
		local now = probe:GetFont()
		if type(now) == "string" and strlower(string.gsub(now, "/", "\\")) == strlower(FONTS.roboto) then
			FONTS.ui = FONTS.roboto
			FONTS.bold = FONTS.semi
		end
	end
	return FONTS.ui
end

-- Fira Condensed is narrow: one point up everywhere reads better and still fits.
local function Font(fs, size, col, bold)
	local face = UIFont()
	fs:SetFont(bold and FONTS.bold or face, (size or 11) + 1, "")
	fs:SetShadowColor(0, 0, 0, 0.85)
	fs:SetShadowOffset(1, -1)
	col = col or C.text
	fs:SetTextColor(col[1], col[2], col[3])
	return fs
end

-- A frame drawn flat: a colour inside a 1 px line.
local function Flat(f, col, line, alpha)
	f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, tile = false, tileSize = 0, edgeSize = 1,
		insets = { left = 1, right = 1, top = 1, bottom = 1 } })
	col, line = col or C.panel, line or C.line
	f:SetBackdropColor(col[1], col[2], col[3], alpha or 1)
	f:SetBackdropBorderColor(line[1], line[2], line[3], 1)
end

-- A purple wash that shows on hover and while locked (LockHighlight).
local function Hover(f, alpha)
	local hl = f:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture(WHITE)
	hl:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], alpha or 0.22)
	hl:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
	hl:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
	return hl
end

-- Widget helpers --------------------------------------------------------------

-- The template names are only for the size and colour they imply.
local LABEL_LOOK = {
	GameFontNormalLarge = { 15, C.accent }, GameFontNormal = { 12, C.gold },
	GameFontHighlight = { 12, C.text }, GameFontHighlightSmall = { 11, C.text },
	GameFontNormalSmall = { 11, C.gold }, GameFontDisableSmall = { 10, C.dim },
	GameFontRedSmall = { 11, { 1, 0.42, 0.42 } },
}
local function Label(parent, text, font, x, y, name)
	local label = parent:CreateFontString(name, "OVERLAY", font or "GameFontNormalSmall")
	local look = LABEL_LOOK[font or "GameFontNormalSmall"]
	if look then
		Font(label, look[1], look[2], font == "GameFontNormal" or font == "GameFontNormalLarge")
	end
	label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	label:SetJustifyH("LEFT")
	label:SetText(text)
	return label
end

-- A flat button; b:SetText works (its own font string), LockHighlight keeps
-- the purple wash on (the picked one of a row of buttons).
local function FlatButton(button, text, size)
	Flat(button, C.btn, C.line)
	button.skin = P.Nine(button, "button", 6)
	local label = button:CreateFontString(nil, "OVERLAY")
	Font(label, size or 11, nil, true)
	label:SetPoint("LEFT", button, "LEFT", 3, 0)
	label:SetPoint("RIGHT", button, "RIGHT", -3, 0)
	button:SetFontString(label)
	button.label = label
	Hover(button)
	button:SetScript("OnMouseDown", function()
		this:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end)
	button:SetScript("OnMouseUp", function()
		this:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)
	end)
	button:SetText(text)
	return button
end

local function Button(parent, text, width, x, y, onClick, name)
	buttonCount = buttonCount + 1
	local button = CreateFrame("Button", name or ("DmorphOctoButton" .. buttonCount), parent)
	button:SetWidth(width)
	button:SetHeight(22)
	button:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	FlatButton(button, text)
	button:SetScript("OnClick", onClick)
	return button
end

-- Greys a flat button out (it still shows its tooltip).
local function SetEnabled(button, on)
	if on then
		button:Enable()
		button.label:SetTextColor(C.text[1], C.text[2], C.text[3])
	else
		button:Disable()
		button.label:SetTextColor(0.4, 0.38, 0.45)
	end
end

local function EditBox(parent, name, width, x, y, maxLetters)
	local box = CreateFrame("EditBox", name, parent)
	box:SetWidth(width)
	box:SetHeight(20)
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	Flat(box, C.field, C.line)
	box:SetTextInsets(6, 6, 0, 0)
	box:SetFont(UIFont(), 11, "")
	box:SetTextColor(C.text[1], C.text[2], C.text[3])
	box:EnableMouse(true)
	box:SetAutoFocus(false)
	box:SetMaxLetters(maxLetters or 40)
	box:SetScript("OnEscapePressed", function()
		this:ClearFocus()
	end)
	box:SetScript("OnEditFocusGained", function()
		this:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end)
	box:SetScript("OnEditFocusLost", function()
		this:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)
	end)
	return box
end

-- A flat panel in a colour (r, g, b), else the card colour.
local function Panel(f, r, g, b)
	Flat(f, r and { r, g, b } or C.card, C.line)
end

-- A FauxScrollFrame's bar made flat: no arrow buttons, a thin track to the
-- right of the list and a purple thumb (OctoBG's FlatScroll). The mouse
-- wheel still scrolls.
local function FlatScroll(scroll)
	local name = scroll:GetName()
	local bar = getglobal(name .. "ScrollBar")
	getglobal(name .. "ScrollBarScrollUpButton"):Hide()
	getglobal(name .. "ScrollBarScrollDownButton"):Hide()
	bar:ClearAllPoints()
	bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
	bar:SetWidth(6)
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetTexture(WHITE)
	track:SetVertexColor(C.field[1], C.field[2], C.field[3], 1)
	track:SetAllPoints(bar)
	bar:SetThumbTexture(WHITE)
	local thumb = bar:GetThumbTexture()
	if thumb then
		thumb:SetWidth(6)
		thumb:SetHeight(36)
		thumb:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.85)
	end
end

-- A texture with a vertical gradient, bottom colour first.
local function Gradient(parent, layer, r1, g1, b1, a1, r2, g2, b2, a2)
	local texture = parent:CreateTexture(nil, layer)
	texture:SetTexture(WHITE)
	texture:SetGradientAlpha("VERTICAL", r1, g1, b1, a1, r2, g2, b2, a2)
	return texture
end

-- A child frame at a fixed level above its parent (see the header).
local function Layer(parent, level)
	local f = CreateFrame("Frame", nil, parent)
	f:SetFrameLevel(parent:GetFrameLevel() + level)
	return f
end

local function Tooltip(owner, title, line1, line2, line3)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText(title)
	if line1 then
		GameTooltip:AddLine(line1, 1, 1, 1)
	end
	if line2 then
		GameTooltip:AddLine(line2, 0.8, 0.8, 0.8)
	end
	if line3 then
		GameTooltip:AddLine(line3, 0.2, 1, 0.6)
	end
	GameTooltip:Show()
end

local function HideTooltip()
	GameTooltip:Hide()
end

-- Runs fn once typing has paused, so long lists aren't filtered per key.
local function Debounce(timer, delay, fn)
	timer.wait = delay
	timer.callback = fn
	timer:Show()
end

local function NewTimer()
	local timer = CreateFrame("Frame", nil, frame)
	timer:Hide()
	timer:SetScript("OnUpdate", function()
		this.wait = this.wait - arg1
		if this.wait <= 0 then
			this:Hide()
			this.callback()
		end
	end)
	return timer
end

-- Every morph from the window goes through here. The game rebuilds your
-- character after each change, and a change that lands while it is still
-- rebuilding can leave the earlier look's textures on it. So a click within
-- GATE seconds of the last one waits, and only the latest waiting one runs.
local function Morph(fn, a1, a2)
	if ui.gateBusy then
		ui.gateNext = { fn, a1, a2 }
		return
	end
	ui.gateBusy = true
	SetStatus(fn(a1, a2))
	Debounce(ui.gateTimer, GATE, function()
		ui.gateBusy = nil
		local nextCall = ui.gateNext
		ui.gateNext = nil
		if nextCall then
			Morph(nextCall[1], nextCall[2], nextCall[3])
		end
	end)
end

-- A drop-down menu shared by every filter button. options: a list of
-- { text = ..., checked = true/nil, header = true/nil }; pick(option) runs when
-- one is clicked. Clicking the same button again closes it.
local function OpenMenu(anchor, options, pick, above)
	local menu = ui.menu
	if menu:IsShown() and menu.anchor == anchor then
		menu:Hide()
		return
	end
	menu.anchor, menu.pick = anchor, pick
	local count = math.min(table.getn(options), MENU_ROWS)
	for i = 1, MENU_ROWS do
		local row, option = menu.rows[i], options[i]
		if option then
			row.option = option
			row.label:SetText(option.text)
			if option.header then
				row.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
				row:Disable()
			else
				row.label:SetTextColor(C.text[1], C.text[2], C.text[3])
				row:Enable()
			end
			if option.checked then
				row.check:Show()
			else
				row.check:Hide()
			end
			row:Show()
		else
			row:Hide()
		end
	end
	menu:SetHeight(count * 18 + 12)
	menu:ClearAllPoints()
	if above then
		menu:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
	else
		menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	end
	menu:Show()
end

local function BuildMenu()
	local menu = CreateFrame("Frame", "DmorphOctoMenu", frame)
	menu:Hide()
	menu:SetFrameLevel(frame:GetFrameLevel() + 40)
	menu:SetWidth(MENU_WIDTH)
	menu:EnableMouse(true)
	Flat(menu, C.panel, C.accent)
	menu.rows = {}
	for i = 1, MENU_ROWS do
		local row = CreateFrame("Button", "DmorphOctoMenuRow" .. i, menu)
		row:SetFrameLevel(menu:GetFrameLevel() + 1)
		row:SetWidth(MENU_WIDTH - 12)
		row:SetHeight(18)
		row:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6 - (i - 1) * 18)
		Hover(row, 0.3)
		row.check = row:CreateTexture(nil, "ARTWORK")
		row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		row.check:SetWidth(16)
		row.check:SetHeight(16)
		row.check:SetPoint("LEFT", row, "LEFT", 0, 0)
		row.label = Font(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
		row.label:SetPoint("LEFT", row, "LEFT", 18, 0)
		-- A fixed width + left alignment: sized by the client alone, some clients clipped the last letters
		-- ("Ches", "Hea"; Discord report 16 Dec) and centred what was left.
		row.label:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		row.label:SetJustifyH("LEFT")
		row:SetScript("OnClick", function()
			ui.menu:Hide()
			ui.menu.pick(this.option)
		end)
		menu.rows[i] = row
	end
	return menu
end

-- A scrolling list of LIST_ROWS rows over a FauxScrollFrame. fill(row, index)
-- A favourites star on every row (25 Dec): list.fav(index) -> kind, key, slot (M.ToggleFav), nil = none for that row.
-- Gold = a favourite, faint = click to add it; right-clicking the row does the same. list.favDone() redraws.
function P.PaintStar(list, row)
	local kind, key
	if list.fav then
		kind, key = list.fav(row.index)
	end
	if not kind then
		if row.starButton then
			row.starButton:Hide()
		end
		return
	end
	if not row.starButton then
		local button = CreateFrame("Button", nil, row)
		button:SetFrameLevel(row:GetFrameLevel() + 1)
		button:SetWidth(18)
		button:SetHeight(ROW_HEIGHT)
		button:SetPoint("CENTER", row.star, "CENTER", 0, 0)
		button.faint = button:CreateTexture(nil, "ARTWORK")
		button.faint:SetTexture(STAR)
		button.faint:SetTexCoord(0, 0.25, 0, 0.25)
		button.faint:SetWidth(12)
		button.faint:SetHeight(12)
		button.faint:SetPoint("CENTER", button, "CENTER", 0, 0)
		button.faint:SetVertexColor(0.6, 0.6, 0.65, 0.35)
		button:SetScript("OnClick", function()
			P.ToggleStar(list, row.index)
		end)
		button:SetScript("OnEnter", function()
			this.faint:SetVertexColor(1, 1, 1, 0.9)
			Tooltip(this, "Favourite", "Click the star, or right-click the row: add it to your favourites or take it off.",
				"All of them: Models > Favourites.")
		end)
		button:SetScript("OnLeave", function()
			this.faint:SetVertexColor(0.6, 0.6, 0.65, 0.35)
			HideTooltip()
		end)
		row.starButton = button
	end
	if M.IsFav(kind, key) then
		row.star:Show()
		row.starButton.faint:Hide()
	else
		row.star:Hide()
		row.starButton.faint:Show()
	end
	row.starButton:Show()
end
function P.ToggleStar(list, index)
	local kind, key, slot = list.fav(index)
	if kind then
		local ok, message = M.ToggleFav(kind, key, slot)
		if ui.status then
			ui.status:SetText(message)
		end
		if list.favDone then
			list.favDone()
		else
			list.Refresh()
		end
	end
end
-- "Favourites" beside Sort: only the starred ones (prefs[pref]).
function P.FavOnlyButton(page, name, y, pref, refilter)
	local button = Button(page, "Favourites", 130, PAGE_W - 236, y, function()
		Prefs()[pref] = not Prefs()[pref] or nil
		refilter()
	end, name)
	button:SetScript("OnEnter", function()
		Tooltip(this, "Only your favourites", "Click: only the starred ones, or everything again.",
			"Star more: click the star on a row, or right-click the row.")
	end)
	button:SetScript("OnLeave", HideTooltip)
	return button
end
function P.KeepFavs(button, on, result, count, isFav)
	if not on then
		button:UnlockHighlight()
		return result, count
	end
	button:LockHighlight()
	local kept, n = {}, 0
	for k = 1, count do
		if isFav(result[k]) then
			n = n + 1
			kept[n] = result[k]
		end
	end
	return kept, n
end

-- draws entry `index` (row.text, row.info), click(index, mouseButton) handles
-- a click, enter(index, row) a hover. infoWidth is the right-hand column.
local function List(parent, name, x, y, infoWidth, fill, click, enter, width, rows)
	local list = { rows = {}, count = 0 }
	local LIST_ROWS = rows or LIST_ROWS
	width = width or LIST_WIDTH
	local scroll = CreateFrame("ScrollFrame", name, parent, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	scroll:SetWidth(width)
	scroll:SetHeight(LIST_ROWS * ROW_HEIGHT)
	FlatScroll(scroll)
	-- The list sits on a dark well, a line round it.
	local well = CreateFrame("Frame", nil, parent)
	well:SetPoint("TOPLEFT", scroll, "TOPLEFT", -1, 1)
	well:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 1, -1)
	well:SetFrameLevel(scroll:GetFrameLevel())
	Flat(well, C.field, C.line)

	function list.Refresh()
		local offset = FauxScrollFrame_GetOffset(scroll) or 0
		for i = 1, LIST_ROWS do
			local row = list.rows[i]
			local index = offset + i
			if index <= list.count then
				row.index = index
				row:UnlockHighlight()
				row.star:Hide()
				row.tick:Hide()
				row.text:SetTextColor(C.text[1], C.text[2], C.text[3])
				fill(row, index)
				P.PaintStar(list, row)
				row:Show()
			else
				row:Hide()
			end
		end
		FauxScrollFrame_Update(scroll, list.count, LIST_ROWS, ROW_HEIGHT)
	end

	-- Scrolls so that entry `index` is the top row.
	function list.ScrollTo(index)
		local offset = index - 1
		if offset > list.count - LIST_ROWS then
			offset = list.count - LIST_ROWS
		end
		if offset < 0 then
			offset = 0
		end
		FauxScrollFrame_SetOffset(scroll, offset)
		getglobal(name .. "ScrollBar"):SetValue(offset * ROW_HEIGHT)
		list.Refresh()
	end

	-- Scrolls entry `index` into view (about the middle) if it isn't.
	function list.Show(index)
		local top = list.GetOffset() + 1
		if index < top or index > top + LIST_ROWS - 1 then
			list.ScrollTo(index - math.floor(LIST_ROWS / 2))
		else
			list.Refresh()
		end
	end

	-- New contents: back to the top, unless keep is set.
	function list.SetCount(count, keep)
		list.count = count
		if keep then
			list.Refresh()
		else
			list.ScrollTo(1)
		end
	end

	function list.GetOffset()
		return FauxScrollFrame_GetOffset(scroll) or 0
	end

	scroll:SetScript("OnVerticalScroll", function()
		FauxScrollFrame_OnVerticalScroll(ROW_HEIGHT, list.Refresh)
	end)

	for i = 1, LIST_ROWS do
		local row = CreateFrame("Button", name .. "Row" .. i, parent)
		-- Above the scroll frame, so clicks reach the rows.
		row:SetFrameLevel(scroll:GetFrameLevel() + 1)
		row:SetWidth(width)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - (i - 1) * ROW_HEIGHT)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		if math.mod(i, 2) == 0 then
			local stripe = row:CreateTexture(nil, "BACKGROUND")
			stripe:SetTexture(WHITE)
			stripe:SetVertexColor(1, 1, 1, 0.03)
			stripe:SetAllPoints(row)
		end
		Hover(row, 0.24)
		row.text = Font(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
		row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
		row.text:SetWidth(width - infoWidth - 14)
		row.text:SetHeight(ROW_HEIGHT)
		row.text:SetJustifyH("LEFT")
		row.info = Font(row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
		row.info:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row.info:SetWidth(infoWidth)
		row.info:SetHeight(ROW_HEIGHT)
		row.info:SetJustifyH("RIGHT")
		row.star = row:CreateTexture(nil, "OVERLAY")
		row.star:SetTexture(STAR)
		row.star:SetTexCoord(0, 0.25, 0, 0.25)
		row.star:SetWidth(12)
		row.star:SetHeight(12)
		row.star:SetPoint("RIGHT", row, "RIGHT", -infoWidth - 10, 0)
		row.star:Hide()
		-- The tick marks the entry you have on (the Mounts tab's skin).
		row.tick = row:CreateTexture(nil, "OVERLAY")
		row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		row.tick:SetWidth(16)
		row.tick:SetHeight(16)
		row.tick:SetPoint("RIGHT", row, "RIGHT", -infoWidth - 24, 0)
		row.tick:Hide()
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", function()
			local bar = getglobal(name .. "ScrollBar")
			bar:SetValue(bar:GetValue() - arg1 * ROW_HEIGHT * 3)
		end)
		row:SetScript("OnClick", function()
			if arg1 == "RightButton" and list.fav and list.fav(this.index) then
				P.ToggleStar(list, this.index)
			else
				click(this.index, arg1)
			end
		end)
		if enter then
			row:SetScript("OnEnter", function()
				enter(this.index, this)
			end)
			-- The preview box keeps the last row hovered, so the mouse can go over
			-- to it (user, 19 Oct: it went back as soon as the mouse left the row).
			-- It shows what you have on again after a change (list.leave).
			row:SetScript("OnLeave", function()
				GameTooltip:Hide()
			end)
		end
		list.rows[i] = row
	end
	return list
end

-- Sorting by name or by ID: a toggle button for every list that has one.
local function SortButton(page, name, x, y, key, refilter)
	local button = Button(page, "", 92, x, y, function()
		local prefs = Prefs()
		prefs[key] = not prefs[key]
		this:SetText(prefs[key] and "Sort: ID" or "Sort: A-Z")
		refilter()
	end, name)
	button:SetText(Prefs()[key] and "Sort: ID" or "Sort: A-Z")
	button:SetScript("OnEnter", function()
		Tooltip(this, "Sort order", "Click to list by name (A-Z) or by ID.")
	end)
	button:SetScript("OnLeave", HideTooltip)
	return button
end

-- Creature previews -------------------------------------------------------------

-- A view is a Model that shows a display ID. It loads at level `low`, below
-- an opaque layer, and moves up to `high` once REVEAL has passed. aspect:
-- the model frame's width / height. zoom (steps), panX / panY (parts of the
-- view's height) are the user's (preview boxes).
-- 2.21.8 (user: "I can't drag the model around or zoom in myself, use the
-- same controls as the character window"): a plain Model with a camera set
-- ignores SetPosition and SetFacing, the dressing room's PlayerModel moves
-- and turns. So views are PlayerModels when ClassicAPI's SetDisplayInfo works
-- on one (ui.playerViews, checked once), else Models as before.
local function NewView(parent, name, low, high, aspect)
	local model = CreateFrame(ui.playerViews and "PlayerModel" or "Model", name, parent)
	model:SetFrameLevel(low)
	return { model = model, low = low, high = high, facing = 0, aspect = aspect or 1, zoom = 0, panX = 0, panY = 0,
		player = ui.playerViews }
end

-- Turns a view (PlayerModels turn with SetRotation, Models with SetFacing).
function P.TurnView(view)
	if view.player then
		view.model:SetRotation(view.facing or 0)
	else
		view.model:SetFacing(view.facing or 0)
	end
end

-- The whole model in view (2.21.0; user: the previews were "zoomed in too
-- much"). Seen in game with /dmorph frametest (19 Oct): while a model camera
-- is set, this client draws the model where the camera says and ignores
-- SetPosition and SetFacing (only the scale shows), so 2.21.0-2.21.6's
-- "scale to fit and move the middle to the camera" left models cut off or
-- out of view. Now nothing is moved: a model with a full-body camera
-- ("character info", type 1, Blizzard's own framing of the whole model:
-- 2,918 of 2,984 ported models, 389 of 679 stock ones, Data/ModelFrames.lua)
-- is shown through it; the rest keep the portrait camera (the head), as
-- before 2.21. Zoom is the scale on top. While a model loads (view.fresh)
-- the camera and the scale (a hair off every other frame) are sent again:
-- the client seems to drop them when loading ends.
P.ZOOM_FACTOR = 1.25
-- The client's trig functions take degrees or radians depending on its build.
P.ANGLE = math.sin(math.pi / 2) > 0.99 and 1 or 180 / math.pi
-- The camera a display is shown through: 1 (full body) if it has one, else 0.
function P.ViewCamera(displayID)
	local _, _, _, _, _, _, _, _, _, full = M.GetModelFrame(displayID)
	return full and 1 or 0
end
P.PLAYER_SIZE = 2.2 -- about a player's height in model units
-- Ported race -> { male, female } standing height (the full-body camera's aim height in its model, measured
-- 16 Dec 2026; stock races' frames are about 2.2 times theirs).
P.RACE_HEIGHT = { [11] = { 1.28, 1.16 }, [12] = { 1.33, 1.32 }, [13] = { 1.27, 1.16 }, [14] = { 1.21, 1.09 },
	[15] = { 1.67, 1.33 }, [16] = { 1.02, 0.94 }, [17] = { 1.28, 1.16 }, [18] = { 1.39, 1.16 }, [19] = { 1.23, 1.20 },
	[20] = { 0.86, 0.78 }, [21] = { 0.71, 0.71 }, [22] = { 1.07, 1.00 }, [23] = { 0.59, 0.57 } }
local function FrameView(view)
	local zoom = math.pow(P.ZOOM_FACTOR, view.zoom or 0)
	if view.fresh then
		view.flip = not view.flip
		if view.flip then
			zoom = zoom * 1.001
		end
	end
	-- 2.21.9 (user: still no drag or zoom with 2.21.8): a PlayerModel gets no
	-- camera of the model's (an explicit SetCamera locks it, as in the frame
	-- test); like the dressing room it keeps its own player-sized view, where
	-- moving and turning work. The model is scaled to a player's height
	-- (P.PLAYER_SIZE) from Data/ModelFrames.lua, so it fits that view as you do
	-- (a big creature morph filled the dressing room before), then zoom and
	-- pan move it as the dressing room does.
	if view.player then
		local _, _, _, _, _, _, _, height, width = M.GetModelFrame(view.loaded)
		-- (4.4.3) A ported race has no frame of its own and showed at full size: Highmountain Tauren filled the
		-- whole preview (Khijazi, 16 Dec). Each is sized by its measured height.
		local aim = not height and M.DisplayRaceOf and P.RACE_HEIGHT[M.DisplayRaceOf(view.loaded) or 0]
		if aim then
			local _, female = M.DisplayRaceOf(view.loaded)
			height = aim[(female or 0) + 1] * 2.2
			width = height * 0.6
		end
		local fit = 1
		if height then
			fit = P.PLAYER_SIZE / math.max(height, width * 0.75)
		end
		view.model:SetModelScale(fit * ((view.fresh and view.flip) and 1.001 or 1))
		view.model:SetPosition((view.zoom or 0) * 0.3, (view.panX or 0) * 2, (view.panY or 0) * 2)
		return
	end
	view.model:SetModelScale(zoom)
end

local function StartView(view, displayID)
	local model = view.model
	view.loaded = displayID
	view.settle = SETTLE
	-- Seconds the framing is pushed through while the model loads (FrameView).
	view.fresh = 4
	-- Drop the old model and its skins first, so none carry over to the new one.
	pcall(model.ClearModel, model)
	-- ClassicAPI adds SetDisplayInfo; without it (DLL missing or failed) the view stays empty instead of erroring.
	if type(model.SetDisplayInfo) ~= "function" then return end
	model:SetDisplayInfo(displayID)
	-- Its full-body camera if it has one, else the portrait camera (P.ViewCamera);
	-- a Model has no light of its own.
	if not view.player then
		view.camera = P.ViewCamera(displayID)
		pcall(model.SetCamera, model, view.camera)
	end
	pcall(model.SetLight, model, 1, 0, 0, -0.7, -0.7, 0.7, 1, 1, 1, 0.8, 1, 1, 1)
	P.TurnView(view)
	FrameView(view)
end

-- Clearing a model whose textures are still loading frees them twice (the
-- game's Texture.cpp "Memory Invalid Block" crash, from ClearModel, when
-- hovering or paging fast). So a view changes model at most once per SETTLE;
-- a newer ID waits, and only the latest one is loaded.
local function LoadView(view, displayID)
	view.displayID = displayID
	if not view.manual then
		view.facing = 0
	end
	view.wait = REVEAL
	view.model:SetFrameLevel(view.low)
	if view.settle then
		view.pending = displayID
		return
	end
	view.pending = nil
	StartView(view, displayID)
end

-- Per frame: start a waiting model once the last one has settled, reveal a
-- loaded model, and turn it slowly while `spin` is set.
-- (Plain Model frames turn with SetFacing; SetRotation is PlayerModel's.)
local function TickView(view, elapsed, spin)
	if view.settle then
		view.settle = view.settle - elapsed
		if view.settle <= 0 then
			view.settle = nil
			local pending = view.pending
			view.pending = nil
			if pending and pending ~= view.loaded then
				view.wait = REVEAL
				StartView(view, pending)
			end
		end
	end
	if view.settle and view.pending then
		return
	end
	if view.wait then
		view.wait = view.wait - elapsed
		if view.wait <= 0 then
			view.wait = nil
			view.model:SetFrameLevel(view.high)
		end
	end
	if not view.loaded then
		return
	end
	-- A loading model forgets its scale, place and camera, so they go on every
	-- frame, and are pushed through while it is fresh.
	if view.fresh then
		view.fresh = view.fresh - elapsed
		if view.fresh <= 0 then
			view.fresh = nil
		end
		if not view.player then
			pcall(view.model.SetCamera, view.model, view.camera or 0)
		end
	end
	FrameView(view)
	if spin and view.displayID and not view.manual then
		view.facing = view.facing + elapsed * 1.6
	end
	P.TurnView(view)
end

local function KindColor(kind)
	return KIND_COLORS[kind] or KIND_COLORS[0]
end

local function QualityColor(quality)
	local color = ITEM_QUALITY_COLORS[quality or 1] or ITEM_QUALITY_COLORS[1]
	return color.r, color.g, color.b
end

-- Character preview ---------------------------------------------------------------

-- The dress-up backdrop of the race you look like: your race morph, else your own.
local function ShowArt()
	local state = M.GetState()
	local art = state.race and (RACE_ART[state.race] or M.RACES[state.race] and M.RACES[state.race].art)
	if not art then
		local _, token = UnitRace("player")
		art = ART_TOKENS[token or ""] or token or "Human"
	end
	if art ~= ui.artName then
		ui.artName = art
		for i = 1, 4 do
			ui.art[i]:SetTexture("Interface\\DressUpFrame\\DressUpBackground-" .. art .. i)
		end
		P.PaintRunes(art)
	end
end

-- The stone platform the character stands on: the user's mockup at 1:1 (14 Dec 2026, "the rune isn't the same,
-- I want it all 1:1"; media\art\platform + platform_glow, cut by tools\build_skin.ps1, 318 x 86 = the stage's width,
-- ring centre on the texture's row 47). The stone is drawn as it is; the purple glow of its ring is added over it and
-- breathes, and small purple sparks rise off the ring like the mockup's. The model is drawn over all of it.
P.PLATFORM_FEET = PLATE_H + 34

-- 0..1..0 once per unit of x, smooth at both ends (no trig: its units depend on the client build).
function P.Wave(x)
	local f = math.mod(x, 1)
	local w = f < 0.5 and f * 2 or 2 - f * 2
	return w * w * (3 - 2 * w)
end

function P.BuildRunes(art)
	local holder = CreateFrame("Frame", "DmorphOctoRunes", art)
	holder:SetFrameLevel(art:GetFrameLevel())
	holder:SetWidth(ART_W)
	holder:SetHeight(86)
	holder:SetPoint("TOP", art, "BOTTOM", 0, P.PLATFORM_FEET + 47)
	local stone = holder:CreateTexture("DmorphOctoPlatform", "ARTWORK")
	stone:SetAllPoints(holder)
	stone:SetTexture(P.OWN_ART .. "platform")
	stone:SetTexCoord(0, ART_W / 512, 0, 86 / 128)
	local glow = holder:CreateTexture("DmorphOctoPlatformGlow", "OVERLAY")
	glow:SetAllPoints(holder)
	glow:SetTexture(P.OWN_ART .. "platform_glow")
	glow:SetTexCoord(0, ART_W / 512, 0, 86 / 128)
	glow:SetBlendMode("ADD")
	-- Sparks: each starts on the ring (an ellipse 108 x 30 round row 47), rises 40 px and fades.
	local sparks = {}
	for i = 1, 10 do
		local s = holder:CreateTexture(nil, "OVERLAY")
		s:SetTexture(P.OWN_ART .. "rune_glow")
		s:SetBlendMode("ADD")
		s:SetVertexColor(0.78, 0.45, 1)
		s.life = math.mod(i * 0.37, 1)
		s.size = 5 + math.mod(i * 3, 5)
		s:SetWidth(s.size)
		s:SetHeight(s.size)
		sparks[i] = s
	end
	ui.runes = { holder = holder, stone = stone, glow = glow, sparks = sparks, t = 0 }
	holder:SetScript("OnUpdate", function()
		local r = ui.runes
		local dt = arg1 or 0
		r.t = r.t + dt
		if r.t > 3600 then
			r.t = 0
		end
		r.glow:SetAlpha(0.6 + 0.4 * P.Wave(r.t * 0.35))
		for i = 1, 10 do
			local s = r.sparks[i]
			s.life = s.life + dt * 0.45
			if s.life >= 1 or not s.x then
				s.life = math.mod(s.life, 1)
				-- a place on the ring, not straight in front (the character stands there)
				local side = math.mod(i, 2) == 0 and 1 or -1
				local u = 0.55 + math.mod(i * 0.29 + r.t * 0.13, 0.45)
				s.x = side * 108 * u
				s.y = -47 - 30 * math.sqrt(1 - u * u) * (math.mod(i, 3) == 0 and 1 or -1)
			end
			s:ClearAllPoints()
			s:SetPoint("CENTER", r.holder, "TOP", s.x, s.y + 40 * s.life)
			s:SetAlpha(4 * s.life * (1 - s.life))
		end
	end)
end

-- (kept for the race art hook) the platform is the mockup's for every race.
function P.PaintRunes(art)
end

local function UpdatePlate()
	local state = M.GetState()
	local title, info
	if state.display then
		title = M.GetDisplayName(state.display) or "Unlisted model"
		info = "Display ID " .. state.display
	elseif state.race then
		title = M.DescribeBody(state.race, state.gender)
		info = "Race morph"
	else
		title = UnitName("player") or "Your character"
		info = "Not morphed"
	end
	local count = 0
	for _ in pairs(state.items) do
		count = count + 1
	end
	-- Short words: the line wrapped into the name above it (user, 18 Oct).
	if count == 1 then
		info = info .. " - 1 item"
	elseif count > 1 then
		info = info .. " - " .. count .. " items"
	end
	if state.mount then
		info = info .. " - mount skin"
	end
	if state.scale then
		info = info .. " - size " .. math.floor(state.scale * 100 + 0.5) .. "%"
	end
	P.RefreshQuick()
	ui.plateTitle:SetText(title)
	ui.plateInfo:SetText(info)
	-- The size slider shows the picked size without picking it again.
	if ui.sizeSlider then
		ui.sizeSync = true
		ui.sizeSlider:SetValue(state.scale or 1)
		ui.sizeSync = nil
		ui.sizeBox:SetText(math.floor((state.scale or 1) * 100 + 0.5))
	end
end

local RequestPreview

-- The new look has loaded behind the backdrop: bring it to the front.
-- Puts a preview model where the zoom and the panning say. Closer also means
-- a little lower, so zooming in heads for the face rather than the belt.
local function ApplyView(model)
	local p = ui.preview
	model:SetPosition(p.zoom, p.panX, p.panY - p.zoom * 0.28)
	-- The creature view (P.StageCreature) follows the same zoom, turn and pan.
	local v = ui.stageView
	if v then
		v.zoom, v.facing, v.manual = p.zoom / ZOOM_STEP, p.rotation, true
		v.panX, v.panY = p.panX / 3, p.panY / 3
	end
end

-- 2.21.3 (user's screenshots: a big creature morph filled the dressing room):
-- morphed into a creature with frame data, the stage shows that display in a
-- creature view framed like the preview boxes, not your character (item
-- morphs don't show on creatures anyway).
function P.StageCreature()
	local display = M.GetState().display
	if ui.canPreview and ui.stageView and display and M.GetModelFrame(display) then
		return display
	end
end

local function Zoom(step)
	local p = ui.preview
	p.zoom = math.max(ZOOM_MIN, math.min(ZOOM_MAX, p.zoom + step * ZOOM_STEP))
	ApplyView(p.models[p.front])
end

local function ResetView()
	local p = ui.preview
	p.zoom, p.panX, p.panY = 0, 0, 0
	ApplyView(p.models[p.front])
end

local function SwapPreview()
	local p = ui.preview
	p.front = 3 - p.front
	local front, back = p.models[p.front], p.models[3 - p.front]
	front:SetRotation(p.rotation)
	ApplyView(front)
	front:SetFrameLevel(p.high)
	back:SetFrameLevel(p.low)
	back:Hide()
	p.loading = nil
	if p.again then
		p.again = nil
		RequestPreview()
	end
end

-- A model is only reloaded once it has finished loading: changes made while
-- it loads are picked up by one more load afterwards. Reloading it half way
-- can leave textures from the earlier look on it.
local function LoadPreview()
	local p = ui.preview
	local creature = P.StageCreature()
	local v = ui.stageView
	if creature then
		p.models[1]:Hide()
		p.models[2]:Hide()
		v.model:Show()
		ApplyView(v.model)
		if v.displayID ~= creature then
			LoadView(v, creature)
		end
		return
	end
	if v then
		v.model:Hide()
		v.displayID = nil
	end
	if p.loading then
		p.again = true
		return
	end
	p.loading = true
	local back = p.models[3 - p.front]
	back:SetFrameLevel(p.low)
	back:Show()
	back:SetUnit("player")
	back:SetRotation(p.rotation)
	ApplyView(back)
	Debounce(ui.revealTimer, REVEAL, SwapPreview)
end

-- After any change: the new look loads in the hidden model and replaces the
-- shown one when it's ready. A burst of changes loads once.
RequestPreview = function()
	Debounce(ui.previewTimer, 0.1, LoadPreview)
end

local function UpdateSlots()
	local state = M.GetState()
	for slot, button in pairs(ui.slots) do
		local itemID = M.ShownItem(slot)
		if itemID == 0 then
			-- Shows nothing (Invisible, Birthday suit, own gear hidden under a set):
			-- the empty slot, purple. It showed a question mark (user, 18 Oct).
			-- 2.26.0 (user: "icons on the item slots"): the game's Lesser
			-- Invisibility icon, so invisible slots read at a glance.
			button.iconPath = "Interface\\Icons\\Spell_Magic_LesserInvisibilty"
			button.icon:SetTexture(button.iconPath)
			button.icon:SetVertexColor(1, 1, 1)
			button.glow:Show()
		elseif itemID then
			local ok, _, _, _, _, _, _, _, _, texture = pcall(GetItemInfo, itemID)
			if not ok then
				texture = nil
			end
			-- A ported piece: the icon of the item it copies.
			if not texture and M.IsPortedItem(itemID) then
				texture = M.GetPortedIcon(itemID)
			end
			-- Not in the client's cache yet: asked for once (ported items copy a
			-- known item's record, the server knows nothing of their own IDs).
			if not texture and not ui.iconAsked[itemID] and not M.IsPortedItem(itemID)
				and type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
				ui.iconAsked[itemID] = true
				pcall(C_Item.RequestLoadItemDataByID, itemID)
			end
			button.iconPath = texture or "Interface\\Icons\\INV_Misc_QuestionMark"
			button.icon:SetTexture(button.iconPath)
			button.icon:SetVertexColor(1, 1, 1)
			button.glow:Show()
		else
			-- Not morphed: show the gear you really wear, dimmed.
			local texture = GetInventoryItemTexture("player", slot)
			if texture then
				button.iconPath = texture
				button.icon:SetTexture(button.iconPath)
				button.icon:SetVertexColor(0.45, 0.45, 0.45)
			else
				local _, empty = GetInventorySlotInfo(SLOT_KEYS[slot])
				button.iconPath = empty
				button.icon:SetTexture(button.iconPath)
				button.icon:SetVertexColor(1, 1, 1)
			end
			button.glow:Hide()
		end
		if M.IsLocked(slot) then
			button.lock:Show()
		else
			button.lock:Hide()
		end
		if currentTab == "items" and slot == itemSlot then
			button:LockHighlight()
		else
			button:UnlockHighlight()
		end
	end
	-- The two quick squares under the slots: lit while on.
	if ui.gearToggle then
		if M.GetOwnGear() then
			ui.gearToggle.glow:Show()
		else
			ui.gearToggle.glow:Hide()
		end
		if M.GetBareSlots() then
			ui.bareToggle.glow:Show()
		else
			ui.bareToggle.glow:Hide()
		end
	end
	-- The Skin slot: the colour number you show.
	if ui.skinSlot then
		local _, _, _, look = M.GetLookState()
		ui.skinSlot.number:SetText(look and look[1] and tostring(look[1] + 1) or "")
	end
end

local function SlotTooltip()
	local slot = this.slot
	local itemID = M.GetState().items[slot]
	GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
	GameTooltip:SetText(M.SLOT_NAMES[slot])
	if itemID and M.ShownItem(slot) then
		GameTooltip:AddLine("Morphed into " .. M.DescribeItem(itemID, slot), 0.6, 1, 0.6)
	elseif itemID then
		GameTooltip:AddLine("Put aside: " .. M.DescribeItem(itemID, slot), 0.8, 0.8, 0.8)
		GameTooltip:AddLine(M.GetOwnGear() and "Your own gear shows: the square under the slots puts your look back on."
			or "Nothing worn here, so it shows bare until you put something on.", 0.8, 0.8, 0.8)
	else
		GameTooltip:AddLine("Showing your own gear.", 0.8, 0.8, 0.8)
	end
	GameTooltip:AddLine("Left-click: browse items for this slot", 1, 1, 1)
	GameTooltip:AddLine("Right-click: every choice for this slot", 1, 1, 1)
	if M.BARE_SLOTS[slot] then
		GameTooltip:AddLine("Shift-click: hide this slot, or show it again", 1, 1, 1)
	end
	GameTooltip:AddLine("Ctrl-click: your own gear, or your DMorph piece again", 1, 1, 1)
	if M.IsLocked(slot) then
		GameTooltip:AddLine("Alt-click: unlock. Sets leave this slot alone now.", 1, 0.82, 0)
	else
		GameTooltip:AddLine("Alt-click: lock it, so going through sets leaves it alone", 1, 1, 1)
	end
	GameTooltip:Show()
end

-- Right-click on a slot: everything you can do with it, then the same for the whole outfit. A tick = how it is now.
function P.SlotMenu(button, browse)
	local slot = button.slot
	local shown, own, look = M.ShownItem(slot), M.GetOwnGear(), M.SlotLook(slot)
	local options = { { text = M.SLOT_NAMES[slot], header = true }, { text = "Browse items", run = browse, plain = true } }
	if look then
		table.insert(options, { text = "Your DMorph piece", run = M.LookSlot, checked = not own and M.GetState().items[slot] == look })
	end
	table.insert(options, { text = "Your own gear", run = M.OwnSlot, checked = own or M.GetState().items[slot] == nil })
	if M.BARE_SLOTS[slot] then
		table.insert(options, { text = "Hidden", run = M.HideSlot, checked = shown == 0 })
	end
	if look then
		table.insert(options, { text = "Favourite this piece", run = function()
			SetStatus(M.ToggleFav("item", look, slot))
			ui.itemList.Refresh()
		end, plain = true, checked = M.IsFav("item", look) })
	end
	if slot == 1 and M.CanHideHorns() and M.IsHorned() then
		table.insert(options, { text = "Hide horns under helmets", run = M.SetHideHorns, value = not M.GetHideHorns(), checked = M.GetHideHorns() })
	end
	table.insert(options, { text = "Locked: sets leave it alone", run = function()
		SetStatus(M.LockSlot(slot))
	end, plain = true, checked = M.IsLocked(slot) })
	table.insert(options, { text = "Every slot", header = true })
	if next(M.GetState().locks) then
		table.insert(options, { text = "Unlock every slot", run = function()
			SetStatus(M.UnlockSlots())
		end, plain = true })
	end
	table.insert(options, { text = "Your DMorph look", run = M.SetOwnGear, value = false, checked = not own and not next(M.GetState().aside) })
	table.insert(options, { text = "Your own gear", run = M.SetOwnGear, value = true, checked = own })
	table.insert(options, { text = "Hide all armour", run = M.BirthdaySuit })
	table.insert(options, { text = "Looks come off with the item", run = M.SetBareSlots, value = not M.GetBareSlots(), checked = M.GetBareSlots() })
	OpenMenu(button, options, function(option)
		if option.plain then
			option.run(slot)
		elseif option.value ~= nil then
			Morph(option.run, option.value)
		elseif option.run then
			Morph(option.run, slot)
		end
	end, slot >= 16 and slot <= 18)
end

-- Models tab ------------------------------------------------------------------------

local ShowTab -- defined below; the slot buttons switch to the Items tab

local function PageCount()
	local pages = math.ceil((ui.modelTotal or 0) / PAGE_SIZE)
	if pages < 1 then
		pages = 1
	end
	return pages
end

local function UpdatePager()
	local total = Count(ui.modelTotal or 0, "model")
	if ui.listMode then
		ui.pagerText:SetText(total)
		ui.prevPage:Hide()
		ui.nextPage:Hide()
		return
	end
	local pages = PageCount()
	ui.pagerText:SetText("Page " .. Commas(ui.page) .. "/" .. Commas(pages) .. "  (" .. total .. ")")
	ui.prevPage:Show()
	ui.nextPage:Show()
	SetEnabled(ui.prevPage, ui.page > 1)
	SetEnabled(ui.nextPage, ui.page < pages)
end

-- The display ID you're morphed into, if any.
local function TargetDisplay()
	return M.GetState().display
end

local function TileBorder(tile)
	local line = C.line
	if tile.hover then
		line = C.accent
	elseif tile.displayID and tile.displayID == TargetDisplay() then
		line = C.gold
	end
	tile:SetBackdropBorderColor(line[1], line[2], line[3], 1)
end

local function FillTiles()
	if ui.listMode or not ui.modelResult then
		return
	end
	local catalog = M.GetCreatureCatalog()
	local first = (ui.page - 1) * PAGE_SIZE
	for i = 1, PAGE_SIZE do
		local tile = ui.tiles[i]
		local entry = ui.modelResult[first + i]
		if entry then
			local id = catalog.ids[entry]
			local color = KindColor(catalog.kind[entry])
			tile.entry, tile.displayID = entry, id
			tile.title:SetText(catalog.names[entry])
			tile.title:SetTextColor(color[1], color[2], color[3])
			tile.idText:SetText(id)
			if M.IsFavourite(id) then
				tile.star:Show()
			else
				tile.star:Hide()
			end
			if tile.view.displayID ~= id then
				LoadView(tile.view, id)
			end
			TileBorder(tile)
			tile:Show()
		else
			tile.entry, tile.displayID = nil, nil
			tile:Hide()
		end
	end
	UpdatePager()
end

local function RefreshModels()
	if ui.listMode then
		ui.modelList.Refresh()
		P.RefreshModelBox()
	else
		FillTiles()
	end
end

local function FilterModels()
	local prefs = Prefs()
	local count
	ui.modelResult, count = M.FilterCatalog(M.GetCreatureCatalog(), ui.modelSearch:GetText(),
		M.MODEL_FILTERS[prefs.filter], nil, prefs.sortModels, nil, ui.modelResult)
	ui.modelTotal = count
	ui.page = 1
	ui.modelList.SetCount(count)
	FillTiles()
	UpdatePager()
end

local function TurnPage(step)
	local page = ui.page + step
	if page > PageCount() then
		page = PageCount()
	end
	if page < 1 then
		page = 1
	end
	if page ~= ui.page then
		ui.page = page
		FillTiles()
	end
end

-- Grid or list. Each picks up where the other was.
local function SetListMode(listMode)
	if not ui.canPreview then
		listMode = true
	end
	if listMode and not ui.listMode then
		ui.modelList.ScrollTo((ui.page - 1) * PAGE_SIZE + 1)
	elseif ui.listMode and not listMode then
		ui.page = math.floor(ui.modelList.GetOffset() / PAGE_SIZE) + 1
		-- The list's preview box may have taken one of ClassicAPI's 8 NPC
		-- dressing slots from a tile, so the tiles load afresh.
		for i = 1, PAGE_SIZE do
			ui.tiles[i].view.displayID = nil
		end
	end
	ui.listMode = listMode
	-- Without ClassicAPI the list is forced; keep the choice for when it is back.
	if ui.canPreview then
		Prefs().list = listMode
	end
	if listMode then
		ui.grid:Hide()
		ui.listBox:Show()
		ui.viewButton:SetText("Grid view")
	else
		ui.listBox:Hide()
		ui.grid:Show()
		ui.viewButton:SetText("List view")
	end
	RefreshModels()
	UpdatePager()
end

-- Click a model: become it.
local function MorphInto(displayID)
	ui.displayBox:SetText(displayID)
	Morph(M.SetDisplay, displayID)
end

local function ModelTooltip(owner, entry)
	local catalog = M.GetCreatureCatalog()
	local color = KindColor(catalog.kind[entry])
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(catalog.names[entry], color[1], color[2], color[3])
	GameTooltip:AddLine("Display ID " .. catalog.ids[entry], 1, 1, 1)
	local tags = catalog.tags[entry]
	if tags then
		local words = {}
		if strfind(tags, "boss", 1, true) then
			table.insert(words, "Boss")
		end
		if strfind(tags, "rare", 1, true) then
			table.insert(words, "Rare creature")
		end
		if strfind(tags, "mount", 1, true) then
			table.insert(words, "Mount")
		end
		GameTooltip:AddLine(table.concat(words, ", "), 1, 0.82, 0)
	end
	GameTooltip:AddLine(KIND_NOTES[catalog.kind[entry] or 0], 0.7, 0.7, 0.7)
	GameTooltip:AddLine("Click to morph into it.", 0.6, 1, 0.6)
	if M.IsFavourite(catalog.ids[entry]) then
		GameTooltip:AddLine("Right-click to take it off your favourites.", 1, 0.82, 0)
	else
		GameTooltip:AddLine("Right-click to add it to your favourites.", 1, 0.82, 0)
	end
	GameTooltip:Show()
end

-- Right-click on a model: star it, or take the star off.
local function ToggleFavourite(displayID)
	SetStatus(M.ToggleFavourite(displayID))
	RefreshModels()
end

local function NewTile(parent, i)
	local col, row = math.mod(i - 1, GRID_COLS), math.floor((i - 1) / GRID_COLS)
	local tile = CreateFrame("Button", "DmorphOctoTile" .. i, parent)
	tile:SetWidth(TILE_W)
	tile:SetHeight(TILE_H)
	tile:SetPoint("TOPLEFT", parent, "TOPLEFT", col * (TILE_W + TILE_GAP), -row * (TILE_H + TILE_GAP))
	Flat(tile, C.card, C.line)
	local base = tile:GetFrameLevel()
	-- Levels: model while loading (+1) < cover (+2) < model once loaded (+3) < text (+4).
	tile.view = NewView(tile, "DmorphOctoTile" .. i .. "Model", base + 1, base + 3, (TILE_W - 8) / (TILE_H - 34))
	tile.view.model:SetPoint("TOPLEFT", tile, "TOPLEFT", 4, -4)
	tile.view.model:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -4, 30)
	local cover = Layer(tile, 2)
	cover:SetAllPoints(tile.view.model)
	Gradient(cover, "BACKGROUND", 0.04, 0.035, 0.06, 1, 0.16, 0.1, 0.24, 1):SetAllPoints(cover)
	local text = Layer(tile, 4)
	text:SetAllPoints(tile)
	tile.title = Font(text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 11)
	tile.title:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 5, 4)
	tile.title:SetWidth(TILE_W - 10)
	tile.title:SetHeight(26)
	tile.title:SetJustifyH("CENTER")
	tile.idText = Font(text:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
	tile.idText:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -6, -6)
	tile.idText:SetJustifyH("RIGHT")
	tile.star = text:CreateTexture(nil, "OVERLAY")
	tile.star:SetTexture(STAR)
	tile.star:SetTexCoord(0, 0.25, 0, 0.25)
	tile.star:SetWidth(16)
	tile.star:SetHeight(16)
	tile.star:SetPoint("TOPLEFT", tile, "TOPLEFT", 5, -5)
	tile.star:Hide()
	tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	tile:EnableMouseWheel(true)
	tile:SetScript("OnMouseWheel", function()
		TurnPage(-arg1)
	end)
	tile:SetScript("OnClick", function()
		if arg1 == "RightButton" then
			ToggleFavourite(this.displayID)
			if this.hover then
				ModelTooltip(this, this.entry)
			end
		else
			MorphInto(this.displayID)
		end
	end)
	tile:SetScript("OnEnter", function()
		this.hover = true
		TileBorder(this)
		ModelTooltip(this, this.entry)
	end)
	tile:SetScript("OnLeave", function()
		this.hover = nil
		TileBorder(this)
		GameTooltip:Hide()
	end)
	tile:SetScript("OnUpdate", function()
		TickView(this.view, arg1, this.hover)
	end)
	return tile
end

-- Preview boxes ----------------------------------------------------------------

-- Every list tab has one beside its list (2.21.0, user: "a box on the side and
-- an arrow up and down for scrolling through items one at a time"; it took
-- the place of the cards that floated next to a hovered row). It shows what
-- you hover, else what you have on. A creature shows whole in a Model (kind
-- "model", see FrameView); items, sets and outfits on your character in a
-- DressUpModel (kind "dress", the Dressing Room's model: SetUnit("player")
-- once per opening of the window, then Dress() and TryOn(item) per look, as
-- OctoWoW's DressUpFrame.lua does). Mouse wheel or + / - zoom, drag turns it,
-- right-drag moves it, Reset puts the view back. Previous / Next wear the
-- entry above or below the one you have on in the list.
P.ZOOM_MIN, P.ZOOM_MAX = -6, 10

-- The try-on. The game can only put on items it knows: one it hasn't seen yet
-- is asked for (ClassicAPI) and goes on when it arrives. A ported piece copies
-- a real item's record (its template): if the server hasn't sent that one, a
-- known item of the same slot stands in, as when you wear it (the card waited
-- for the template forever: user, 16 Oct). After P.CARD_WAIT seconds the box
-- says what didn't come.
P.CARD_WAIT = 8
function P.TryOnAll(box)
	local missing = 0
	for i = 1, table.getn(box.items) do
		local id = box.items[i]
		if not box.on[id] then
			local ported = M.IsPortedItem(id)
			if ported and not GetItemInfo(id) and M.CanShowPortedItem then
				M.CanShowPortedItem(id)
			end
			if GetItemInfo(id) then
				pcall(box.model.TryOn, box.model, id)
				P.ApplyBoxView(box) -- trying on resets the model's place: keep your zoom (Khijazi)
				box.on[id] = true
			else
				missing = missing + 1
				-- A ported item's own ID means nothing to the server.
				if not ported and not box.asked[id] and type(C_Item) == "table"
					and type(C_Item.RequestLoadItemDataByID) == "function" then
					box.asked[id] = true
					pcall(C_Item.RequestLoadItemDataByID, id)
				end
			end
		end
	end
	box.pending = missing > 0 or nil
	if missing == 0 then
		box.status:SetText("")
	elseif (box.waited or 0) < P.CARD_WAIT then
		box.status:SetText("Loading from the server...")
	elseif missing == table.getn(box.items) then
		box.status:SetText("The server didn't send this.")
	else
		box.status:SetText(missing .. (missing == 1 and " piece" or " pieces") .. " didn't load.")
	end
end

-- Where the zoom and the panning put a box's model. A creature is framed by
-- FrameView (every frame, from TickView); your character as on the stage:
-- closer is also a little lower, towards the face.
function P.ApplyBoxView(box)
	if box.kind == "model" then
		local view = box.view
		view.zoom, view.panX, view.panY = box.zoom, box.panX, box.panY
		return
	end
	local zoom = box.zoom * ZOOM_STEP
	box.model:SetPosition(zoom, box.panX, box.panY - zoom * 0.28)
	box.model:SetRotation(box.facing)
end

function P.BoxZoom(box, step)
	box.zoom = math.max(P.ZOOM_MIN, math.min(P.ZOOM_MAX, box.zoom + step))
	P.ApplyBoxView(box)
end

function P.BoxResetView(box)
	box.zoom, box.panX, box.panY, box.manual, box.facing = 0, 0, 0, nil, 0
	if box.view then
		box.view.manual, box.view.facing = nil, 0
	end
	P.ApplyBoxView(box)
end

-- Text under the model: the name (in its colour) and a line about it.
function P.BoxText(box, title, color, info)
	box.title:SetText(title or "")
	color = color or C.gold
	box.title:SetTextColor(color[1], color[2], color[3])
	box.info:SetText(info or "")
end

-- A creature (kind "model"), or nothing (displayID nil).
function P.BoxShowModel(box, displayID, title, color, info)
	P.BoxText(box, title, color, info)
	local view = box.view
	if not displayID then
		view.displayID, view.wait = nil, nil
		view.model:SetFrameLevel(view.low)
		box.status:SetText("")
		return
	end
	if not ui.canPreview then
		box.status:SetText("3D previews need ClassicAPI.")
		return
	end
	box.status:SetText("")
	if view.displayID ~= displayID then
		LoadView(view, displayID)
	end
end

-- Your character wearing items (kind "dress"); no items: as you are.
function P.BoxShowItems(box, items, title, color, info)
	P.BoxText(box, title, color, info)
	if not box.loaded then
		-- Your character as it is now (once per opening of the window).
		box.loaded, box.dressed = true, nil
		box.model:SetFrameLevel(box.base + 1)
		box.model:SetUnit("player")
		box.wait = REVEAL
		P.ApplyBoxView(box)
	end
	-- The same items again (a click refreshes the window several times): left
	-- as they are. Dressing a model again while its textures load drew your
	-- character white until the next hover (user, 19 Oct).
	items = items or {}
	local same = table.getn(items) == table.getn(box.items)
	for i = 1, table.getn(items) do
		if items[i] ~= box.items[i] then
			same = false
		end
	end
	if same and box.dressed then
		return
	end
	box.dressed = true
	box.model:Dress()
	-- Dressing again put the model back where it started; your zoom, turn and
	-- move stay from item to item and set to set (Khijazi, 29 Oct).
	P.ApplyBoxView(box)
	box.items, box.on, box.waited, box.retry = items, {}, 0, 0.25
	P.TryOnAll(box)
end

function P.BoxButton(parent, text, width, name, onClick, title, line)
	local button = Button(parent, text, width, 0, 0, onClick, name)
	button:SetHeight(18)
	button:SetScript("OnEnter", function()
		Tooltip(this, title, line)
	end)
	button:SetScript("OnLeave", HideTooltip)
	return button
end

-- A box on the right of a page, from y down `rows` list rows (as tall as the
-- list beside it). step(-1 / 1) wears the previous / next entry.
function P.NewBox(page, key, kind, y, rows, heading, step)
	local height = rows * ROW_HEIGHT
	local name = "DmorphOcto" .. key .. "Box"
	local box = CreateFrame("Frame", name, page)
	box:SetPoint("TOPLEFT", page, "TOPLEFT", PAGE_W - BOX_W - 8, y)
	box:SetWidth(BOX_W)
	box:SetHeight(height)
	Flat(box, C.card, C.line)
	box.kind = kind
	box.zoom, box.panX, box.panY, box.facing = 0, 0, 0, 0
	local base = box:GetFrameLevel()
	box.base = base
	-- Levels: model while loading (+1) < cover (+2) < model shown (+3) < drag
	-- area (+4) < text and buttons (+5).
	local modelHeight = height - 22 - 70
	if kind == "model" then
		box.view = NewView(box, name .. "Model", base + 1, base + 3, (BOX_W - 10) / modelHeight)
		box.model = box.view.model
	else
		box.model = CreateFrame("DressUpModel", name .. "Model", box)
		box.model:SetFrameLevel(base + 1)
		box.items, box.on, box.asked = {}, {}, {}
	end
	box.model:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -22)
	box.model:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -5, 70)
	local cover = Layer(box, 2)
	cover:SetAllPoints(box.model)
	Gradient(cover, "BACKGROUND", 0.04, 0.035, 0.06, 1, 0.16, 0.1, 0.24, 1):SetAllPoints(cover)

	-- Over the model: wheel zooms, drag turns, right-drag moves.
	local drag = Layer(box, 4)
	drag:SetAllPoints(box.model)
	drag:EnableMouse(true)
	drag:EnableMouseWheel(true)
	drag:SetScript("OnMouseWheel", function()
		P.BoxZoom(box, arg1)
	end)
	drag:SetScript("OnMouseDown", function()
		local x, y = GetCursorPosition()
		if arg1 == "RightButton" then
			this.panX, this.panY = x, y
		else
			this.dragX = x
		end
	end)
	drag:SetScript("OnMouseUp", function()
		this.dragX, this.panX, this.panY = nil, nil, nil
	end)
	drag:SetScript("OnUpdate", function()
		if ui.stageView.model:IsShown() then
			TickView(ui.stageView, arg1, false)
		end
		if this.dragX then
			local x = GetCursorPosition()
			local turn = (x - this.dragX) * 0.02
			this.dragX = x
			box.manual = true
			box.facing = box.facing + turn
			if box.view then
				box.view.manual = true
				box.view.facing = box.view.facing + turn
			end
			P.ApplyBoxView(box)
		elseif this.panX then
			-- Creatures move by parts of the box's height, your character in yards.
			local x, y = GetCursorPosition()
			local scale = frame:GetEffectiveScale()
			local step = 1 / (modelHeight * scale)
			if kind ~= "model" then
				step = 0.006 / (scale * (1 + math.max(box.zoom * ZOOM_STEP, 0) * 0.45))
			end
			box.panX = box.panX + (x - this.panX) * step
			box.panY = box.panY + (y - this.panY) * step
			this.panX, this.panY = x, y
			P.ApplyBoxView(box)
		end
	end)

	local text = Layer(box, 5)
	text:SetAllPoints(box)
	box.heading = Font(text:CreateFontString(name .. "Heading", "OVERLAY"), 12, C.accent)
	box.heading:SetPoint("TOPLEFT", box, "TOPLEFT", 7, -5)
	box.heading:SetText(heading)
	local reset = P.BoxButton(text, "Reset", 40, name .. "ZoomReset", function()
		P.BoxResetView(box)
	end, "Reset view", "The whole model again, turning.")
	reset:ClearAllPoints()
	reset:SetPoint("TOPRIGHT", box, "TOPRIGHT", -4, -2)
	local zoomIn = P.BoxButton(text, "+", 18, name .. "ZoomIn", function()
		P.BoxZoom(box, 1)
	end, "Zoom in", "Or: mouse wheel over the model. Drag turns it, right-drag moves it.")
	zoomIn:ClearAllPoints()
	zoomIn:SetPoint("TOPRIGHT", reset, "TOPLEFT", -2, 0)
	local zoomOut = P.BoxButton(text, "-", 18, name .. "ZoomOut", function()
		P.BoxZoom(box, -1)
	end, "Zoom out", "Or: mouse wheel over the model. Drag turns it, right-drag moves it.")
	zoomOut:ClearAllPoints()
	zoomOut:SetPoint("TOPRIGHT", zoomIn, "TOPLEFT", -2, 0)

	box.title = Font(text:CreateFontString(name .. "Title", "OVERLAY"), 12, C.gold)
	box.title:SetPoint("BOTTOM", box, "BOTTOM", 0, 44)
	box.title:SetWidth(BOX_W - 12)
	box.title:SetHeight(26)
	box.info = Font(text:CreateFontString(name .. "Info", "OVERLAY"), 10, C.dim)
	box.info:SetPoint("BOTTOM", box, "BOTTOM", 0, 32)
	box.info:SetWidth(BOX_W - 12)
	box.status = Font(text:CreateFontString(name .. "Status", "OVERLAY"), 11)
	box.status:SetPoint("CENTER", box.model, "CENTER", 0, 0)
	box.status:SetWidth(BOX_W - 20)

	local half = math.floor((BOX_W - 14) / 2)
	local prev = Button(text, "Previous", half, 5, -(height - 26), function()
		step(-1)
	end, "DmorphOcto" .. key .. "Prev")
	prev:SetScript("OnEnter", function()
		Tooltip(this, "Previous", "Puts on the one above yours in the list.")
	end)
	prev:SetScript("OnLeave", HideTooltip)
	local nextButton = Button(text, "Next", half, BOX_W - 5 - half, -(height - 26), function()
		step(1)
	end, "DmorphOcto" .. key .. "Next")
	nextButton:SetScript("OnEnter", function()
		Tooltip(this, "Next", "Puts on the one below yours in the list.")
	end)
	nextButton:SetScript("OnLeave", HideTooltip)

	box:SetScript("OnUpdate", function()
		if this.view then
			TickView(this.view, arg1, true)
			return
		end
		if this.wait then
			this.wait = this.wait - arg1
			if this.wait <= 0 then
				this.wait = nil
				this.model:SetFrameLevel(this.base + 3)
			end
		end
		if not this.manual then
			this.facing = this.facing + arg1 * 0.8
		end
		P.ApplyBoxView(this)
		if this.pending then
			this.waited = (this.waited or 0) + arg1
			this.retry = (this.retry or 0) - arg1
			if this.retry <= 0 then
				-- Quick at first, then once a second (looking for a stand-in goes through a slot's items).
				this.retry = this.waited < 2 and 0.25 or 1
				P.TryOnAll(this)
			end
		end
	end)
	ui.boxes[key] = box
	return box
end

-- The entry `step` away from position `pos` (nil: none worn) in a list of
-- `count`, wrapping round; nil if the list is empty.
function P.StepPosition(pos, step, count)
	if count == 0 then
		return nil
	end
	if pos then
		return Wrap(pos, step, count)
	end
	return step > 0 and 1 or count
end

-- Where `value` is in a filtered list (ids[result[k]] == value), or nil.
function P.FindPosition(result, count, ids, value)
	if not (value and result) then
		return nil
	end
	for k = 1, count or 0 do
		if ids[result[k]] == value then
			return k
		end
	end
end

local function ModelFilterMenu()
	local prefs, options = Prefs(), {}
	for i = 1, table.getn(M.MODEL_FILTERS) do
		table.insert(options, { text = M.MODEL_FILTERS[i].text, index = i, checked = prefs.filter == i })
	end
	OpenMenu(this, options, function(option)
		Prefs().filter = option.index
		ui.modelFilter:SetText(option.text)
		FilterModels()
	end)
end

-- The list view's box: the model you hover, else the one you have on.
function P.RefreshModelBox()
	local box = ui.modelBox
	if not box then
		return
	end
	local id = TargetDisplay()
	if id then
		local name, kind = M.GetDisplayName(id)
		P.BoxShowModel(box, id, name or "Unlisted model", KindColor(kind), "Display ID " .. id .. " - you have it on")
	else
		P.BoxShowModel(box, nil, "Your own model", C.dim, "Hover a model to see it here.")
	end
end

function P.ShowModelEntry(index)
	local entry = ui.modelResult[index]
	if entry then
		local catalog = M.GetCreatureCatalog()
		P.BoxShowModel(ui.modelBox, catalog.ids[entry], catalog.names[entry], KindColor(catalog.kind[entry]),
			"Display ID " .. catalog.ids[entry] .. " - click to morph")
	end
end

-- Previous / Next: the model above or below yours in the list.
function P.StepModel(step)
	local catalog = M.GetCreatureCatalog()
	local pos = P.FindPosition(ui.modelResult, ui.modelTotal, catalog.ids, TargetDisplay())
	pos = P.StepPosition(pos, step, ui.modelTotal or 0)
	if not pos then
		return SetStatus(false, "No models in the list: clear the search or pick another filter.")
	end
	MorphInto(catalog.ids[ui.modelResult[pos]])
	ui.modelList.Show(pos)
	P.RefreshModelBox()
end

local function BuildModelsPage(page)
	local prefs = Prefs()
	Label(page, "Search", "GameFontNormalSmall", 10, -12)
	ui.modelSearch = EditBox(page, "DmorphOctoModelSearch", 150, 52, -8)
	ui.modelSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterModels)
	end)
	ui.modelSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterModels()
	end)
	ui.modelFilter = Button(page, M.MODEL_FILTERS[prefs.filter].text, 150, 210, -7, ModelFilterMenu, "DmorphOctoModelFilter")
	ui.modelFilter:SetScript("OnEnter", function()
		Tooltip(this, "Which models to list", "Creatures, bosses, rare creatures, mounts, models no creature uses,",
			"or only the ones OctoWoW added.")
	end)
	ui.modelFilter:SetScript("OnLeave", HideTooltip)
	ui.viewButton = Button(page, "List view", 82, 364, -7, function()
		SetListMode(not ui.listMode)
	end, "DmorphOctoModelView")
	SortButton(page, "DmorphOctoModelSort", PAGE_W - 92 - 8, -7, "sortModels", FilterModels)

	-- Pager (grid view) or how many (list view).
	ui.prevPage = Button(page, "<", 24, 8, -33, function()
		TurnPage(-1)
	end, "DmorphOctoPrevPage")
	ui.nextPage = Button(page, ">", 24, 210, -33, function()
		TurnPage(1)
	end, "DmorphOctoNextPage")
	ui.pagerText = Font(page:CreateFontString("DmorphOctoPagerText", "OVERLAY", "GameFontHighlightSmall"), 11, C.dim)
	ui.pagerText:SetPoint("TOP", page, "TOPLEFT", 121, -38)

	-- Grid of previews.
	ui.grid = CreateFrame("Frame", "DmorphOctoModelGrid", page)
	ui.grid:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -60)
	ui.grid:SetWidth(GRID_COLS * TILE_W + (GRID_COLS - 1) * TILE_GAP)
	ui.grid:SetHeight(2 * TILE_H + TILE_GAP)
	ui.grid:EnableMouseWheel(true)
	ui.grid:SetScript("OnMouseWheel", function()
		TurnPage(-arg1)
	end)
	for i = 1, PAGE_SIZE do
		ui.tiles[i] = NewTile(ui.grid, i)
	end

	-- Or a list, with the preview box.
	ui.listBox = CreateFrame("Frame", "DmorphOctoModelListBox", page)
	ui.listBox:SetAllPoints(page)
	ui.modelList = List(ui.listBox, "DmorphOctoModelList", 8, -60, 52, function(row, index)
		local catalog = M.GetCreatureCatalog()
		local i = ui.modelResult[index]
		local color = KindColor(catalog.kind[i])
		row.text:SetText(catalog.names[i])
		row.text:SetTextColor(color[1], color[2], color[3])
		row.info:SetText(catalog.ids[i])
		if catalog.ids[i] == TargetDisplay() then
			row:LockHighlight()
			row.tick:Show()
			row.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
		end
		if M.IsFavourite(catalog.ids[i]) then
			row.star:Show()
		end
	end, function(index, button)
		local displayID = M.GetCreatureCatalog().ids[ui.modelResult[index]]
		if button == "RightButton" then
			ToggleFavourite(displayID)
		else
			MorphInto(displayID)
		end
	end, P.ShowModelEntry, LIST_W)
	ui.modelList.leave = P.RefreshModelBox
	ui.modelList.fav = function(index)
		local id = ui.modelResult and M.GetCreatureCatalog().ids[ui.modelResult[index]]
		if id then
			return "model", id
		end
	end
	ui.modelBox = P.NewBox(ui.listBox, "Models", "model", -60, LIST_ROWS, "Preview", P.StepModel)

	-- Any display ID, including ones no list has.
	local y = -346
	Label(page, "Display ID", "GameFontNormalSmall", 10, y - 5)
	ui.displayBox = EditBox(page, "DmorphOctoDisplayID", 70, 76, y, 9)
	local function Apply(step)
		local displayID = M.ParseID(ui.displayBox:GetText()) or TargetDisplay()
		if not displayID then
			if step == 0 then
				return SetStatus(false, "Type a display ID first.")
			end
			displayID = 0
		end
		displayID = displayID + step
		if displayID < 1 then
			displayID = 1
		end
		ui.displayBox:ClearFocus()
		MorphInto(displayID)
	end
	ui.displayBox:SetScript("OnEnterPressed", function()
		Apply(0)
	end)
	Button(page, "<", 24, 152, y, function()
		Apply(-1)
	end, "DmorphOctoDisplayPrev")
	Button(page, ">", 24, 178, y, function()
		Apply(1)
	end, "DmorphOctoDisplayNext")
	Button(page, "Morph", 70, 206, y, function()
		Apply(0)
	end)
	Label(page, "< and > step through every ID.", "GameFontDisableSmall", 284, y - 6)

	if not ui.canPreview then
		ui.viewButton:Hide()
		Label(page, "3D previews need ClassicAPI.", "GameFontDisableSmall", 366, -13)
	end
	ui.listMode = nil
	SetListMode(prefs.list)
end

-- Favourites tab --------------------------------------------------------------------

local MOUNT_COLOR = { 1, 0.82, 0.4 }

local function FilterFavourites(keep)
	local prefs = Prefs()
	local filter = FAV_FILTERS[prefs.favFilter]
	local query = strlower(ui.favSearch:GetText() or "")
	query = string.gsub(query, "^%s+", "")
	query = string.gsub(query, "%s+$", "")
	local favourites, list, n = M.GetFavGear(), {}, 0
	for _, fav in ipairs(M.GetFavourites()) do
		table.insert(favourites, { kind = fav.mount and "mount" or "model", id = fav.id, mount = fav.mount,
			name = M.GetDisplayName(fav.id) or ("Display " .. fav.id) })
	end
	for i = 1, table.getn(favourites) do
		local fav = favourites[i]
		if not filter.kind or filter.kind == fav.kind then
			fav.lower = strlower(fav.name)
			if query == "" or tostring(fav.id) == query or strfind(fav.lower, query, 1, true) then
				n = n + 1
				list[n] = fav
			end
		end
	end
	if prefs.sortFavs then
		-- (A set has no number of its own here: its place in the set list.)
		table.sort(list, function(a, b)
			local x, y = a.index or a.id, b.index or b.id
			return x < y or (x == y and a.lower < b.lower)
		end)
	else
		table.sort(list, function(a, b)
			return a.lower < b.lower or (a.lower == b.lower and tostring(a.id) < tostring(b.id))
		end)
	end
	ui.favResult = list
	ui.favCount:SetText(Count(n, "favourite"))
	ui.favList.SetCount(n, keep)
	if table.getn(favourites) == 0 then
		ui.favEmpty:Show()
	else
		ui.favEmpty:Hide()
	end
end

local function RefreshFavourites(filtered)
	if not filtered then
		FilterFavourites(true)
	end
	P.RefreshFavBox()
end

local function FavouriteMenu()
	local prefs, options = Prefs(), {}
	for i = 1, table.getn(FAV_FILTERS) do
		table.insert(options, { text = FAV_FILTERS[i].text, index = i, checked = prefs.favFilter == i })
	end
	OpenMenu(this, options, function(option)
		Prefs().favFilter = option.index
		ui.favFilter:SetText(option.text)
		FilterFavourites()
	end)
end

-- The favourite you have on: your model, else your mount's skin.
function P.WornFavourite()
	local list = ui.favResult or {}
	if ui.favPos and list[ui.favPos] and P.FavWorn(list[ui.favPos]) then
		return ui.favPos -- the one stepped to or clicked last
	end
	for k = 1, table.getn(list) do
		if P.FavWorn(list[k]) then
			return k
		end
	end
end
function P.FavWorn(fav)
	local state = M.GetState()
	if fav.kind == "mount" then
		return state.mount == fav.id
	elseif fav.kind == "set" then
		return ui.selectedSet == fav.index
	elseif fav.kind == "item" then
		return state.items[fav.slot] == fav.id
	elseif fav.kind == "extra" then
		return M.IsWearingExtra(fav.id)
	end
	return state.display == fav.id
end
function P.FavInfo(fav)
	if fav.kind == "set" then
		return "Set"
	elseif fav.kind == "item" then
		return M.SLOT_NAMES[fav.slot]
	elseif fav.kind == "extra" then
		return "Extra"
	end
	return (fav.mount and "Mount " or "Model ") .. fav.id
end
function P.FavColor(fav)
	local quality
	if fav.kind == "set" then
		quality = M.GetSetCatalog().quality[fav.index]
	elseif fav.kind == "item" then
		local catalog = M.GetItemCatalog(fav.slot)
		quality = catalog.byID and catalog.byID[fav.id] and catalog.quality[catalog.byID[fav.id]]
	else
		return fav.kind == "mount" and MOUNT_COLOR or fav.kind == "extra" and C.accent or KIND_COLORS[0]
	end
	local r, g, b = QualityColor(quality)
	return { r, g, b }
end

function P.ShowFavourite(fav, info)
	if fav.kind == "model" or fav.kind == "mount" then
		ui.favDress:Hide()
		ui.favBox:Show()
		P.BoxShowModel(ui.favBox, fav.id, fav.name, P.FavColor(fav), info)
		return
	end
	-- Sets and items: on your character (an extra shows its name only).
	ui.favBox:Hide()
	ui.favDress:Show()
	P.BoxShowItems(ui.favDress, fav.kind == "set" and M.GetSetCatalog().pieces[fav.index] or fav.kind == "item" and { fav.id } or nil,
		fav.name, P.FavColor(fav), info)
end

function P.RefreshFavBox()
	local k = P.WornFavourite()
	if k then
		local fav = ui.favResult[k]
		P.ShowFavourite(fav, P.FavInfo(fav) .. " - you have it on")
	else
		ui.favDress:Hide()
		ui.favBox:Show()
		P.BoxShowModel(ui.favBox, nil, "No favourite on", C.dim, "Hover one to see it here.")
	end
end

function P.WearFavourite(fav)
	if fav.kind == "mount" then
		Morph(M.SetMount, fav.id)
	elseif fav.kind == "set" then
		ui.selectedSet = fav.index
		Morph(M.WearSet, fav.index)
	elseif fav.kind == "item" then
		Morph(M.SetItem, fav.slot, fav.id)
	elseif fav.kind == "extra" then
		Morph(M.ToggleExtraWear, fav.id)
	else
		Morph(M.SetDisplay, fav.id)
	end
end

function P.StepFavourite(step)
	local n = table.getn(ui.favResult or {})
	local pos = P.StepPosition(P.WornFavourite(), step, n)
	if not pos then
		return SetStatus(false, "No favourites in the list.")
	end
	ui.favPos = pos
	P.WearFavourite(ui.favResult[pos])
	ui.favList.Show(pos)
	P.ShowFavourite(ui.favResult[pos], "Click a row to wear it")
end

local function BuildFavouritesPage(page)
	local prefs = Prefs()
	Label(page, "Search", "GameFontNormalSmall", 10, -12)
	ui.favSearch = EditBox(page, "DmorphOctoFavSearch", 150, 52, -8)
	ui.favSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterFavourites)
	end)
	ui.favSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterFavourites()
	end)
	ui.favFilter = Button(page, FAV_FILTERS[prefs.favFilter].text, 150, 210, -7, FavouriteMenu, "DmorphOctoFavFilter")
	SortButton(page, "DmorphOctoFavSort", PAGE_W - 92 - 8, -7, "sortFavs", FilterFavourites)

	ui.favList = List(page, "DmorphOctoFavList", 8, -36, 80, function(row, index)
		local fav = ui.favResult[index]
		row.text:SetText(fav.name)
		if fav.kind ~= "model" then
			local color = P.FavColor(fav)
			row.text:SetTextColor(color[1], color[2], color[3])
		end
		row.info:SetText(P.FavInfo(fav))
		if P.FavWorn(fav) then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(index)
		ui.favPos = index
		P.WearFavourite(ui.favResult[index])
	end, function(index)
		local fav = ui.favResult[index]
		if fav then
			P.ShowFavourite(fav, P.FavInfo(fav) .. " - click to wear it")
		end
	end, LIST_W, 16)
	ui.favList.leave = P.RefreshFavBox
	ui.favList.fav = function(index)
		local fav = ui.favResult[index]
		if fav then
			return fav.kind, fav.id, fav.slot
		end
	end
	ui.favList.favDone = function()
		FilterFavourites(true)
		P.RefreshFavBox()
	end
	ui.favBox = P.NewBox(page, "Favourites", "model", -36, 16, "Preview", P.StepFavourite)
	ui.favDress = P.NewBox(page, "FavouriteGear", "dress", -36, 16, "Preview", P.StepFavourite)
	ui.favDress:Hide()
	ui.favCount = Label(page, "", "GameFontDisableSmall", 10, -334, "DmorphOctoFavCount")
	ui.favEmpty = Label(page, "No favourites yet. Click the star on any set, item, extra, model or mount.",
		"GameFontDisableSmall", 14, -44)
	ui.favEmpty:SetWidth(LIST_W - 12)
	Label(page, "Click to wear it. Right-click to take it off the list.", "GameFontDisableSmall", 10, -350)
	Label(page, "Star more: click the star on a row, or right-click it, in any list.",
		"GameFontDisableSmall", 10, -364)
end

-- Races tab ------------------------------------------------------------------------

-- One tab for both ways of changing race. A portrait morphs you into that race
-- with your own face, skin and hair, and your gear shows (VanillaHelpers' race
-- morph). With DmorphHelper.dll and the game's list of looks
-- (Data/CharOptions.lua), the first five < > rows change that model's real
-- skin colour, face and hair, one row at a time, and the last one wears whole
-- NPC looks. Without them every row steps through the faces, skin colours and
-- hair of the game's own NPCs of that race (Data/Looks.lua); item morphs don't
-- show on an NPC look.

-- A race button's picture: the character-create sheet for the game's races, a ported race's own icon
-- (Interface\Icons\Achievement_Character_<art>_Male/Female, from the race pack) for the rest.
function P.PaintRaceIcon(button, race, gender)
	local c = RACE_ICONS[race]
	if c then
		button.raceTex:SetTexture(RACE_ICONS_FILE)
		button.raceTex:SetTexCoord(c[1], c[2], c[3] + gender * 0.5, c[3] + gender * 0.5 + 0.25)
	else
		local r = M.RACES[race]
		button.raceTex:SetTexture("Interface\\Icons\\Achievement_Character_" .. (r and r.art or "Human") .. (gender == 1 and "_Female" or "_Male"))
		button.raceTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
end

local function RaceIcon(button, race, gender)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints(button)
	button.raceTex, button.raceCoords = icon, RACE_ICONS[race]
	P.PaintRaceIcon(button, race, gender)
	button.ring = button:CreateTexture(nil, "OVERLAY")
	button.ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	button.ring:SetBlendMode("ADD")
	button.ring:SetVertexColor(1, 0.82, 0.2)
	button.ring:SetWidth(button:GetWidth() * 1.8)
	button.ring:SetHeight(button:GetHeight() * 1.8)
	button.ring:SetPoint("CENTER", button, "CENTER", 0, 0)
	button.ring:Hide()
	Hover(button, 0.3)
	button.race, button.gender = race, gender
end

P.RaceIcon = RaceIcon

local function GenderName(gender)
	if gender == 1 then
		return "Female"
	end
	return "Male"
end

-- The race and gender the tab works on, and the NPC look you wear (its
-- position in that race's looks), or nil when you wear your own face.
local function RaceTarget()
	local c = ui.creator
	local state = M.GetState()
	if c.index and c.race then
		local look = M.GetLooks(c.race, c.gender)[c.index]
		if not (look and state.display == look[1]) then
			c.index = nil -- you've morphed into something else since
		end
	end
	if not c.index then
		local race, gender = M.GetBodyRace()
		c.race, c.gender = race or c.race or 1, gender or c.gender or 0
	end
	return c.race, c.gender, c.index
end

-- Whether rows 1-5 change your own model's look (DmorphHelper) for a race.
local function OwnLookMode(race, gender)
	return M.HasHelper() and M.GetLookOptions(race, gender) ~= nil
end

local function Position(list, value)
	for i = 1, table.getn(list) do
		if list[i] == value then
			return i
		end
	end
	return 1
end

local function RefreshRaces()
	local race, gender, index = RaceTarget()
	local state = M.GetState()
	local nativeRace, nativeGender = M.GetNative()
	if nativeRace then
		ui.nativeLabel:SetText("Your character: " .. M.DescribeBody(nativeRace, nativeGender))
	else
		ui.nativeLabel:SetText("")
	end
	-- Icons follow the race morph's gender; the Male / Female buttons pick it otherwise (4.4.4).
	if state.race and state.gender and not state.display then
		ui.racesGender = state.gender
	end
	local shown = ui.racesGender or gender or 0
	if ui.racesGenderButtons then
		for g, b in pairs(ui.racesGenderButtons) do
			if g == shown then
				b:LockHighlight()
			else
				b:UnlockHighlight()
			end
		end
	end
	for _, button in pairs(ui.raceButtons) do
		if button.gender == shown then
			button:Show()
		else
			button:Hide()
		end
		if button.race == race and button.gender == gender and (index or not state.display) then
			button.ring:Show()
			button:LockHighlight()
		else
			button.ring:Hide()
			button:UnlockHighlight()
		end
	end
	local list = M.GetLooks(race, gender)
	local look = index and list[index]
	if look then
		ui.creatorTitle:SetText(M.DescribeBody(race, gender) .. ": NPC look " .. Commas(index) .. " of "
			.. Commas(table.getn(list)) .. " (display " .. look[1] .. ")")
	elseif state.display then
		ui.creatorTitle:SetText("Morphed into a creature. Pick a portrait to go back to a race.")
	else
		ui.creatorTitle:SetText(M.DescribeBody(race, gender) .. ": your own face, skin and hair")
	end
	local own = OwnLookMode(race, gender)
	local options, values5 = own and M.GetLookOptions(race, gender)
	if own and look then
		values5 = { look[2], look[3], look[4], look[5], look[6] }
	elseif own and not state.display then
		local _, _, _, current, picked = M.GetLookState()
		values5 = current
		if picked then
			ui.creatorTitle:SetText(M.DescribeBody(race, gender) .. ": your model, with a look you picked")
		end
	end
	for f = 1, 6 do
		local row = ui.creatorRows[f]
		local text, n = "yours", 2
		if own and f <= 5 then
			-- Your model's look among everything the race can wear.
			text = "?"
			if values5 then
				local choices, pos, npc = M.LookRow(options, values5, f)
				n = table.getn(choices)
				text = (pos > 0 and pos or "?") .. " of " .. n
				if npc then
					text = text .. " (NPC)"
				end
			end
		elseif look then
			-- Each row counts every value the race's NPCs have for it.
			local values = M.GetLookValues(race, gender, f)
			n = table.getn(values)
			text = Position(values, M.LookValue(look, f)) .. " of " .. n
			if f == 6 then
				text = text .. "  (" .. Count(look[7], "piece") .. ")"
			end
		elseif f == 6 then
			text = "your gear"
		end
		row.value:SetText(text)
		if n < 2 then
			row.value:SetTextColor(0.5, 0.5, 0.5)
		else
			row.value:SetTextColor(1, 1, 1)
		end
		if f == 5 then
			if gender == 1 then
				row.label:SetText("Features")
			else
				row.label:SetText("Facial hair")
			end
		elseif f == 6 then
			if own then
				row.label:SetText("NPC look")
			else
				row.label:SetText("Outfit")
			end
		end
	end
	if own then
		ui.racesHint:SetText("< > change your model's real skin, face and hair; NPC look wears a whole NPC.")
	else
		ui.racesHint:SetText("< > go to the next value an NPC has; other rows change only if they must.")
	end
	P.RefreshRaceLooks(race, gender, look)
end

local function WearLook(race, gender, index, message)
	local list = M.GetLooks(race, gender)
	if not (index and list[index]) then
		return SetStatus(false, "The game has no " .. M.DescribeBody(race, gender) .. " NPC looks.")
	end
	local c = ui.creator
	c.race, c.gender, c.index = race, gender, index
	Morph(function()
		local ok, text = M.SetDisplay(list[index][1])
		if ok and message then
			text = message
		end
		return ok, text
	end)
end

-- A row's name as the Races tab shows it ("Features" on women).
local function FeatureName(f, gender)
	if f == 5 and gender == 1 then
		return "Features"
	end
	return M.LOOK_FEATURES[f]
end

-- Row f (1-6) one value along. It always changes, to the next value an NPC of
-- this race has; if none has it with your other rows, the closest look is
-- worn and the status says which rows came along.
-- Your own model of the race the tab shows, from an NPC look or a creature.
local function ToOwnModel(race, gender, index)
	if index or M.GetState().display then
		return M.SetRace(race, gender)
	end
	return true
end

local function StepFeature(f, step)
	local race, gender, index = RaceTarget()
	local list = M.GetLooks(race, gender)
	if f <= 5 and OwnLookMode(race, gender) then
		local npc = index and list[index]
		ui.creator.index = nil
		return Morph(function()
			local ok, message = ToOwnModel(race, gender, index)
			if not ok then
				return ok, message
			end
			if npc then
				-- Start from the NPC's face, skin and hair.
				M.SetOwnLook({ npc[2], npc[3], npc[4], npc[5], npc[6] })
			end
			ok, message = M.StepOwnLook(f, step)
			if ok and npc then
				message = "Your own model now, with that NPC's face, skin and hair, so your gear shows. " .. message
			end
			return ok, message
		end)
	end
	if table.getn(list) == 0 then
		return WearLook(race, gender, nil)
	end
	if not index then
		-- From your own look, start at the plainest NPC look of this race.
		if OwnLookMode(race, gender) then
			return WearLook(race, gender, 1, "The plainest " .. M.DescribeBody(race, gender)
				.. " NPC. NPC look < > goes through the others; the rows above take you back to your model.")
		end
		return WearLook(race, gender, 1, "Your own face can't be changed bit by bit, so this is the plainest "
			.. M.DescribeBody(race, gender) .. " NPC. Now use the < > rows.")
	end
	local k, pos, n, changed = M.StepLook(race, gender, f, index, step)
	if not k then
		return SetStatus(false, "Every " .. M.DescribeBody(race, gender) .. " NPC has the same " .. strlower(FeatureName(f, gender)) .. ".")
	end
	local message = FeatureName(f, gender) .. " " .. pos .. " of " .. n .. "."
	-- Each NPC wears its own clothes, so the outfit nearly always changes with
	-- a face or hair row; only the other face and hair rows are worth naming.
	local names = {}
	for i = 1, table.getn(changed) do
		if f == 6 or changed[i] ~= 6 then
			table.insert(names, strlower(FeatureName(changed[i], gender)))
		end
	end
	if table.getn(names) > 0 then
		local joined = names[1]
		if table.getn(names) > 1 then
			joined = table.concat(names, ", ", 1, table.getn(names) - 1) .. " and " .. names[table.getn(names)]
		end
		message = message .. " No NPC has it with your other choices, so the " .. joined .. " changed too."
	end
	WearLook(race, gender, k, message)
end

local function BuildRacesPage(page)
	Label(page, "Races and looks", "GameFontNormal", 10, -10)
	ui.nativeLabel = Label(page, "", "GameFontDisableSmall", 130, -12, "DmorphOctoNativeLabel")
	-- 4.4.4 (Khijazi, 16 Dec: "far too scuffed ... overlapping. Suggest making it two rows"): the game's races on
	-- the top row, ported races (11+) below, one gender at a time; Male / Female on the right switch every icon.
	-- Both genders still have their own button (DmorphOctoRace<race>Male/Female), the other one hidden.
	local ported = 0
	for race = 1, table.getn(M.RACES) do
		if M.RACES[race].ported then
			ported = ported + 1
		end
	end
	local perRow = math.max(table.getn(M.RACES) - ported, ported, 1)
	local gap = math.min(42, math.floor((PAGE_W - 28 - 36 - 86) / math.max(perRow - 1, 1)))
	local column = { [0] = 0, [1] = 0 }
	for race = 1, table.getn(M.RACES) do
		local row = M.RACES[race].ported and 1 or 0
		local x = 14 + column[row] * gap
		column[row] = column[row] + 1
		for gender = 0, 1 do
			local button = CreateFrame("Button", "DmorphOctoRace" .. race .. GenderName(gender), page)
			button:SetWidth(36)
			button:SetHeight(36)
			button:SetPoint("TOPLEFT", page, "TOPLEFT", x, -30 - row * 40)
			RaceIcon(button, race, gender)
			button:SetScript("OnClick", function()
				local c = ui.creator
				c.race, c.gender, c.index = this.race, this.gender, nil
				Morph(M.SetRace, this.race, this.gender)
			end)
			button:SetScript("OnEnter", function()
				local after = "Then the < > rows go through the game's " .. M.DescribeBody(this.race, this.gender) .. " NPC looks."
				if OwnLookMode(this.race, this.gender) then
					after = "Then the < > rows change its skin colour, face and hair."
				end
				Tooltip(this, M.DescribeBody(this.race, this.gender), "Click: this race with your own face, skin and hair.", after)
			end)
			button:SetScript("OnLeave", HideTooltip)
			table.insert(ui.raceButtons, button)
		end
	end
	ui.racesGenderButtons = {}
	for g = 0, 1 do
		local b = Button(page, GenderName(g), 76, PAGE_W - 90, -36 - g * 28, function()
			local gender = this.gender
			ui.racesGender = gender
			local state = M.GetState()
			if state.race and state.gender ~= gender and not state.display then
				ui.creator.race, ui.creator.gender, ui.creator.index = state.race, gender, nil
				Morph(M.SetRace, state.race, gender)
			end
			RefreshRaces()
		end, "DmorphOctoRacesGender" .. g)
		b.gender = g
		b:SetScript("OnEnter", function()
			Tooltip(this, "Male or female", "Which the race icons show. Changes your race morph at once.")
		end)
		b:SetScript("OnLeave", HideTooltip)
		ui.racesGenderButtons[g] = b
	end
	ui.creatorTitle = Label(page, "", "GameFontHighlight", 14, -114, "DmorphOctoCreatorTitle")
	for f = 1, 6 do
		local y = -136 - (f - 1) * 26
		local row = {}
		row.label = Label(page, M.LOOK_FEATURES[f], "GameFontNormal", 20, y - 4)
		Button(page, "<", 26, 190, y, function()
			StepFeature(this.feature, -1)
		end, "DmorphOctoCreatorPrev" .. f).feature = f
		row.value = Font(page:CreateFontString("DmorphOctoCreatorValue" .. f, "OVERLAY", "GameFontHighlight"), 12)
		row.value:SetPoint("TOP", page, "TOPLEFT", 320, y - 4)
		Button(page, ">", 26, 424, y, function()
			StepFeature(this.feature, 1)
		end, "DmorphOctoCreatorNext" .. f).feature = f
		ui.creatorRows[f] = row
	end

	local dice = CreateFrame("Button", "DmorphOctoCreatorRandom", page)
	dice:SetWidth(28)
	dice:SetHeight(28)
	dice:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -296)
	dice:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
	dice:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Down")
	dice:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Highlight")
	dice:SetScript("OnClick", function()
		local race, gender, index = RaceTarget()
		if OwnLookMode(race, gender) then
			ui.creator.index = nil
			return Morph(function()
				local ok, message = ToOwnModel(race, gender, index)
				if not ok then
					return ok, message
				end
				return M.RandomOwnLook()
			end)
		end
		local count = table.getn(M.GetLooks(race, gender))
		if count == 0 then
			return WearLook(race, gender, nil)
		end
		local pick = math.random(count)
		if count > 1 and pick == index then
			pick = Wrap(pick, 1, count)
		end
		WearLook(race, gender, pick)
	end)
	dice:SetScript("OnEnter", function()
		local race, gender = RaceTarget()
		if OwnLookMode(race, gender) then
			Tooltip(this, "Random look", "Any skin colour, face and hair this race can have, on your model.")
		else
			Tooltip(this, "Random look", "Any NPC face, skin, hair and outfit of this race.")
		end
	end)
	dice:SetScript("OnLeave", HideTooltip)
	Button(page, "My own look", 100, 48, -299, function()
		local race, gender = RaceTarget()
		ui.creator.index = nil
		Morph(function()
			local ok, message = M.SetRace(race, gender)
			if ok and M.HasHelper() then
				local _, _, _, _, picked = M.GetLookState()
				if picked then
					return M.ResetOwnLook()
				end
			end
			return ok, message
		end)
	end, "DmorphOctoOwnLook")
	Button(page, "Swap gender", 100, 152, -299, function()
		local race, gender, index = RaceTarget()
		if index then
			-- From an NPC look, the other gender's plainest look.
			return WearLook(race, 1 - gender, 1)
		end
		Morph(M.ToggleGender)
	end)
	local star = Button(page, "Favourite", 92, PAGE_W - 102, -299, function()
		local race, gender, index = RaceTarget()
		local look = index and M.GetLooks(race, gender)[index]
		if not look then
			SetStatus(M.ToggleRaceLook())
			return P.RefreshRaceLooks(race, gender)
		end
		SetStatus(M.ToggleFavourite(look[1]))
	end, "DmorphOctoCreatorFavourite")
	star:SetScript("OnEnter", function()
		Tooltip(this, "Favourite this look", "Keeps this race with its skin, face and hair under Saved looks. Click again to take it off.",
			"An NPC look goes to the Favourites tab.")
	end)
	star:SetScript("OnLeave", HideTooltip)
	Label(page, "Portraits keep your own face, skin and hair, and your item morphs show.", "GameFontDisableSmall", 14, -353)
	ui.racesHint = Label(page, "", "GameFontDisableSmall", 14, -366, "DmorphOctoRacesHint")
	P.BuildRaceLooks(page)
end

-- Mounts tab -------------------------------------------------------------------------

-- Pick a skin for your mount: any model, shown only while you ride, so you
-- mount and dismount as usual. "Skin for" picks all your mounts or one you've
-- ridden on this character.

-- Mounts only, but for "All models" (any model can be a skin). OctoWoW's and
-- the ported ones were every model of their kind, so the Mounts tab listed
-- all 6,399 ported models like the Models tab (user, 17 Oct). Saved by index.
local MOUNT_FILTERS = {
	{ text = "Mount models", tag = "mount" },
	{ text = "All models" },
	{ text = "OctoWoW's new mounts", tag = "mount", kinds = { [2] = true, [3] = true } },
	-- Models from later expansions (Data/Ported.lua), only on the PC that has them.
	{ text = "Ported mounts", tag = "mount", kinds = { [4] = true } },
}

local function MountName(displayID)
	return M.GetDisplayName(displayID) or ("Mount " .. displayID)
end

-- The skin you picked last for the "Skin for" choice: the one on, or the one
-- a click waiting at the gate is putting on.
local function MountPick()
	local pick = ui.mountPick
	if pick and pick.target == ui.mountFor then
		return pick.id
	end
	return M.GetMountSkin(ui.mountFor)
end

-- The position of a display ID in the filtered mount list, or nil.
local function MountPosition(displayID)
	if not (displayID and ui.mountResult) then
		return nil
	end
	local catalog = M.GetCreatureCatalog()
	for index = 1, ui.mountTotal or 0 do
		if catalog.ids[ui.mountResult[index]] == displayID then
			return index
		end
	end
end

-- Scrolls the skin you have on into view (about the middle of the list).
local function ShowMountPick()
	local pos = MountPosition(MountPick())
	if pos then
		ui.mountList.Show(pos)
	else
		ui.mountList.Refresh()
	end
end

local function PickMount(displayID)
	ui.mountPick = { target = ui.mountFor, id = displayID }
	Morph(M.SetMountSkin, displayID, ui.mountFor)
end

local function RefreshMountState()
	local riding, real, skin = M.GetMountState()
	local target = ui.mountFor and MountName(ui.mountFor) or "All my mounts"
	ui.mountForButton:SetText(target)
	if riding and skin then
		ui.mountState:SetText("You're riding |cffffffff" .. MountName(real) .. "|r, shown as |cffffd100" .. MountName(skin) .. "|r.")
	elseif riding then
		ui.mountState:SetText("You're riding |cffffffff" .. MountName(real) .. "|r, with no skin on it.")
	else
		ui.mountState:SetText("Not riding. The skin goes on when you mount and comes off when you dismount.")
	end
	local chosen = MountPick()
	if chosen then
		P.BoxShowModel(ui.mountBox, chosen, MountName(chosen), C.gold, "Display ID " .. chosen .. " - for " .. target)
	else
		P.BoxShowModel(ui.mountBox, nil, "No skin", C.dim, "Your mount looks as usual.")
	end
end

local function FilterMounts(keep)
	local prefs = Prefs()
	local count
	ui.mountResult, count = M.FilterCatalog(M.GetCreatureCatalog(), ui.mountSearch:GetText(),
		MOUNT_FILTERS[prefs.mountFilter or 1], nil, prefs.sortMounts, nil, ui.mountResult)
	ui.mountTotal = count
	ui.mountCount:SetText(Count(count, "model"))
	ui.mountList.SetCount(count, keep)
	if not keep then
		ShowMountPick()
	end
	RefreshMountState()
end

local function RefreshMounts()
	ui.mountList.Refresh()
	RefreshMountState()
end

-- The next (step 1) or previous (-1) model in the list as your skin.
local function StepMount(step)
	local count = ui.mountTotal or 0
	if count == 0 then
		return SetStatus(false, "No models in the list: clear the search or pick another filter.")
	end
	local pos = MountPosition(MountPick())
	if pos then
		pos = Wrap(pos, step, count)
	elseif step > 0 then
		pos = 1
	else
		pos = count
	end
	PickMount(M.GetCreatureCatalog().ids[ui.mountResult[pos]])
	ShowMountPick()
	RefreshMountState()
end

local function MountForMenu()
	local options = { { text = "All my mounts", checked = ui.mountFor == nil } }
	local ridden = M.GetRiddenMounts()
	if table.getn(ridden) > 0 then
		table.insert(options, { text = "Mounts you've ridden", header = true })
	end
	for i = 1, table.getn(ridden) do
		local skin = M.GetMountSkin(ridden[i])
		local text = MountName(ridden[i])
		if skin then
			text = text .. " *"
		end
		table.insert(options, { text = text, real = ridden[i], checked = ui.mountFor == ridden[i] })
	end
	OpenMenu(this, options, function(option)
		ui.mountFor = option.real
		ShowMountPick()
		RefreshMountState()
	end)
end

local function MountFilterMenu()
	local prefs, options = Prefs(), {}
	for i = 1, table.getn(MOUNT_FILTERS) do
		table.insert(options, { text = MOUNT_FILTERS[i].text, index = i, checked = (prefs.mountFilter or 1) == i })
	end
	OpenMenu(this, options, function(option)
		Prefs().mountFilter = option.index
		ui.mountFilter:SetText(option.text)
		FilterMounts()
	end)
end

local function BuildMountsPage(page)
	local prefs = Prefs()
	if not MOUNT_FILTERS[prefs.mountFilter] then
		prefs.mountFilter = 1
	end
	Label(page, "Skin for", "GameFontNormal", 10, -12)
	ui.mountForButton = Button(page, "All my mounts", 200, 70, -7, MountForMenu, "DmorphOctoMountFor")
	ui.mountForButton:SetScript("OnEnter", function()
		Tooltip(this, "Which mount gets the skin", "All your mounts, or one you've ridden on this character.",
			"Ride a mount once and it appears in this menu.")
	end)
	ui.mountForButton:SetScript("OnLeave", HideTooltip)
	Button(page, "Remove skin", 110, 276, -7, function()
		ui.mountPick = { target = ui.mountFor }
		Morph(M.SetMountSkin, 0, ui.mountFor)
	end, "DmorphOctoMountReset")
	ui.mountState = Label(page, "", "GameFontHighlightSmall", 10, -36, "DmorphOctoMountState")
	ui.mountState:SetWidth(PAGE_W - 20)

	Label(page, "Search", "GameFontNormalSmall", 10, -62)
	ui.mountSearch = EditBox(page, "DmorphOctoMountSearch", 150, 52, -58)
	ui.mountSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterMounts)
	end)
	ui.mountSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterMounts()
	end)
	ui.mountFilter = Button(page, MOUNT_FILTERS[prefs.mountFilter].text, 150, 210, -57, MountFilterMenu, "DmorphOctoMountFilter")
	SortButton(page, "DmorphOctoMountSort", PAGE_W - 92 - 8, -57, "sortMounts", FilterMounts)

	ui.mountList = List(page, "DmorphOctoMountList", 8, -84, 44, function(row, index)
		local catalog = M.GetCreatureCatalog()
		local i = ui.mountResult[index]
		local color = KindColor(catalog.kind[i])
		row.text:SetText(catalog.names[i])
		row.text:SetTextColor(color[1], color[2], color[3])
		row.info:SetText(catalog.ids[i])
		if catalog.ids[i] == MountPick() then
			-- The skin you have on: ticked, lit and gold.
			row:LockHighlight()
			row.tick:Show()
			row.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
		end
		if M.IsFavourite(catalog.ids[i], true) then
			row.star:Show()
		end
	end, function(index, button)
		local displayID = M.GetCreatureCatalog().ids[ui.mountResult[index]]
		if button == "RightButton" then
			SetStatus(M.ToggleFavourite(displayID, true))
			ui.mountList.Refresh()
		else
			PickMount(displayID)
			RefreshMounts()
		end
	end, function(index)
		local catalog = M.GetCreatureCatalog()
		local i = ui.mountResult[index]
		if i then
			P.BoxShowModel(ui.mountBox, catalog.ids[i], catalog.names[i], KindColor(catalog.kind[i]),
				"Display ID " .. catalog.ids[i] .. " - click to use it")
		end
	end, LIST_W, 14)
	ui.mountList.leave = RefreshMountState
	ui.mountList.fav = function(index)
		local id = M.GetCreatureCatalog().ids[ui.mountResult[index]]
		if id then
			return "mount", id
		end
	end
	ui.mountBox = P.NewBox(page, "Mounts", "model", -84, 14, "Your skin", StepMount)
	ui.mountCount = Label(page, "", "GameFontDisableSmall", 10, -346, "DmorphOctoMountCount")
	Label(page, "Click: use it as the skin. Right-click: star it. Previous / Next: the one above or below.",
		"GameFontDisableSmall", 10, -362)
end

-- Glows tab ---------------------------------------------------------------------------

-- A weapon's enchant glow: any glow the client can draw (Data/Glows.lua), on
-- the main hand, off hand or ranged slot. Needs DmorphHelper.dll.

local glowSlot = 16

-- (15 Dec 2026, user: "give them real rows with icons and make them look amazing to select") Each glow
-- gets an element from its names and effect models: an icon, a colour and a chip that filters the list.
do
	P.GLOW_ELEMENTS = {
		{ key = "all", text = "All" },
		{ key = "fire", text = "Fire", icon = "Spell_Fire_FlameBolt", col = { 1, 0.5, 0.12 },
			words = { "fire", "flame", "lava", "ember", "blaz", "burn", "sunfire", "molten", "inferno", "scorch" } },
		{ key = "frost", text = "Frost", icon = "Spell_Frost_FrostBolt02", col = { 0.45, 0.78, 1 },
			words = { "frost", "ice", "cold", "winter", "razorice", "frozen", "chill", "snow" } },
		{ key = "shadow", text = "Shadow", icon = "Spell_Shadow_ShadowBolt", col = { 0.66, 0.36, 1 },
			words = { "shadow", "void", "sha ", "sha_", "corruption", "dark", "death", "sinful", "sinwrath", "sinsedge", "maw",
				"twilight", "unholy", "wraith", "soul", "fel" } },
		{ key = "holy", text = "Holy", icon = "Spell_Holy_HolyBolt", col = { 1, 0.88, 0.45 },
			words = { "holy", "light", "kyrian", "devoted", "radiant", "crusader", "sun", "divine", "blossom" } },
		{ key = "nature", text = "Nature", icon = "Spell_Nature_Regeneration", col = { 0.42, 1, 0.42 },
			words = { "nature", "poison", "venom", "jade", "life", "verdant", "earthliving", "wild", "green", "living",
				"agility", "emerald" } },
		{ key = "storm", text = "Storm", icon = "Spell_Nature_Lightning", col = { 0.55, 0.72, 1 },
			words = { "lightning", "storm", "crackling", "shock", "thunder", "air", "wind", "hurricane", "spark" } },
		{ key = "arcane", text = "Arcane", icon = "Spell_Nature_StarFall", col = { 0.92, 0.5, 1 },
			words = { "arcane", "magic", "cosmic", "galaxy", "mongoose", "spellsurge", "power", "bronze", "infinite",
				"purple", "progenitor", "star", "jackpot" } },
		{ key = "earth", text = "Earth", icon = "Spell_Nature_EarthShock", col = { 0.85, 0.62, 0.35 },
			words = { "earth", "stone", "landslide", "rock", "sand", "colossus", "slag" } },
		{ key = "water", text = "Water", icon = "Spell_Frost_SummonWaterElemental", col = { 0.3, 0.62, 1 },
			words = { "water", "river", "tide", "flowing", "wave" } },
		{ key = "blood", text = "Blood", icon = "Spell_Shadow_LifeDrain", col = { 0.92, 0.18, 0.22 },
			words = { "blood", "red", "crimson", "bleed" } },
	}
	P.GLOW_OTHER = { key = "other", text = "Glow", icon = "INV_Enchant_EssenceMagicLarge", col = { 0.85, 0.85, 0.9 } }
	local cache = {}
	-- Glow i's element (a P.GLOW_ELEMENTS entry, or P.GLOW_OTHER).
	function P.GlowElement(i)
		local all = M.GetGlows()
		local key = all.visual[i] .. ":" .. all.enchant[i]
		if cache[key] then
			return cache[key]
		end
		local text = strlower(all.names[i] .. " " .. all.models[i])
		local found = P.GLOW_OTHER
		for e = 2, table.getn(P.GLOW_ELEMENTS) do
			local el = P.GLOW_ELEMENTS[e]
			for w = 1, table.getn(el.words) do
				if strfind(text, el.words[w], 1, true) then
					found = el
					break
				end
			end
			if found ~= P.GLOW_OTHER then
				break
			end
		end
		cache[key] = found
		return found
	end
end

local function FilterGlows(keep)
	local count
	ui.glowResult, count = M.FilterGlows(ui.glowSearch:GetText())
	local want, portedOnly = ui.glowElement or "all", ui.glowPortedOnly
	if want ~= "all" or portedOnly then
		local all, kept, n = M.GetGlows(), {}, 0
		for k = 1, count do
			local i = ui.glowResult[k]
			if (want == "all" or P.GlowElement(i).key == want) and (not portedOnly or all.ported[i]) then
				n = n + 1
				kept[n] = i
			end
		end
		ui.glowResult, count = kept, n
	end
	for key, chip in pairs(ui.glowChips or {}) do
		if key == want then
			chip:LockHighlight()
		else
			chip:UnlockHighlight()
		end
	end
	ui.glowCount:SetText(Count(count, "glow"))
	ui.glowList.SetCount(count, keep)
end

-- The glow list: cards with the element's icon and colour, the name, what it is, and a gold frame on the
-- glow you have. Same calls as List (SetCount, Refresh, Show, ScrollTo, GetOffset, leave).
do
	local ROWS, H = 6, 38
	function P.GlowCards(parent, name, x, y, width, fill, click, enter)
		local list = { rows = {}, count = 0 }
		local scroll = CreateFrame("ScrollFrame", name, parent, "FauxScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
		scroll:SetWidth(width)
		scroll:SetHeight(ROWS * H)
		FlatScroll(scroll)
		local well = CreateFrame("Frame", nil, parent)
		well:SetPoint("TOPLEFT", scroll, "TOPLEFT", -1, 1)
		well:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 1, -1)
		well:SetFrameLevel(scroll:GetFrameLevel())
		Flat(well, C.field, C.line)
		function list.Refresh()
			local offset = FauxScrollFrame_GetOffset(scroll) or 0
			for r = 1, ROWS do
				local row = list.rows[r]
				local index = offset + r
				if index <= list.count then
					row.index = index
					fill(row, index)
					row:Show()
				else
					row:Hide()
				end
			end
			FauxScrollFrame_Update(scroll, list.count, ROWS, H)
		end
		function list.ScrollTo(index)
			local offset = index - 1
			if offset > list.count - ROWS then
				offset = list.count - ROWS
			end
			if offset < 0 then
				offset = 0
			end
			FauxScrollFrame_SetOffset(scroll, offset)
			getglobal(name .. "ScrollBar"):SetValue(offset * H)
			list.Refresh()
		end
		function list.Show(index)
			local top = list.GetOffset() + 1
			if index < top or index > top + ROWS - 1 then
				list.ScrollTo(index - math.floor(ROWS / 2))
			else
				list.Refresh()
			end
		end
		function list.SetCount(count, keep)
			list.count = count
			if keep then
				list.Refresh()
			else
				list.ScrollTo(1)
			end
		end
		function list.GetOffset()
			return FauxScrollFrame_GetOffset(scroll) or 0
		end
		scroll:SetScript("OnVerticalScroll", function()
			FauxScrollFrame_OnVerticalScroll(H, list.Refresh)
		end)
		for r = 1, ROWS do
			local row = CreateFrame("Button", name .. "Row" .. r, parent)
			row:SetFrameLevel(scroll:GetFrameLevel() + 1)
			row:SetWidth(width - 4)
			row:SetHeight(H - 4)
			row:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y - (r - 1) * H - 2)
			row:RegisterForClicks("LeftButtonUp")
			Flat(row, C.card, C.line)
			-- The element's colour: a bar on the left and a faint wash.
			row.bar = row:CreateTexture(nil, "ARTWORK")
			row.bar:SetTexture(WHITE)
			row.bar:SetWidth(3)
			row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
			row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 1, 1)
			row.wash = row:CreateTexture(nil, "BORDER")
			row.wash:SetTexture(WHITE)
			row.wash:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
			row.wash:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -1, 1)
			Hover(row, 0.18)
			-- The icon on a dark square with an element-coloured line.
			row.frame = CreateFrame("Frame", nil, row)
			row.frame:SetWidth(H - 10)
			row.frame:SetHeight(H - 10)
			row.frame:SetPoint("LEFT", row, "LEFT", 8, 0)
			row.frame:SetFrameLevel(row:GetFrameLevel() + 1)
			Flat(row.frame, C.field, C.line)
			row.icon = row.frame:CreateTexture(nil, "ARTWORK")
			row.icon:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 2, -2)
			row.icon:SetPoint("BOTTOMRIGHT", row.frame, "BOTTOMRIGHT", -2, 2)
			row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			row.text = Font(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), 12, C.text, true)
			row.text:SetPoint("TOPLEFT", row, "TOPLEFT", H + 6, -5)
			row.text:SetWidth(width - H - 110)
			row.text:SetHeight(14)
			row.text:SetJustifyH("LEFT")
			row.sub = Font(row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
			row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -2)
			row.sub:SetWidth(width - H - 110)
			row.sub:SetHeight(12)
			row.sub:SetJustifyH("LEFT")
			-- Right: the element's name as a tag, and "ON" for the glow you have.
			row.tag = Font(row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10)
			row.tag:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
			row.tag:SetJustifyH("RIGHT")
			row.on = Font(row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 11, C.gold, true)
			row.on:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 6)
			row.on:SetJustifyH("RIGHT")
			row.tick = row:CreateTexture(nil, "OVERLAY")
			row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
			row.tick:SetWidth(18)
			row.tick:SetHeight(18)
			row.tick:SetPoint("RIGHT", row.on, "LEFT", 0, 0)
			row.tick:Hide()
			row:SetScript("OnClick", function()
				click(this.index)
			end)
			row:SetScript("OnEnter", function()
				enter(this.index, this)
			end)
			row:SetScript("OnLeave", function()
				GameTooltip:Hide()
				if list.leave then
					list.leave()
				end
			end)
			row:Hide()
			list.rows[r] = row
		end
		return list
	end

	-- One card: glow all-index i, picked or not.
	function P.FillGlowCard(row, i, picked)
		local all = M.GetGlows()
		local el = P.GlowElement(i)
		local c = el.col
		row.icon:SetTexture("Interface\\Icons\\" .. el.icon)
		row.bar:SetVertexColor(c[1], c[2], c[3], 1)
		row.wash:SetVertexColor(c[1], c[2], c[3], picked and 0.16 or 0.05)
		row.text:SetText(all.name[i])
		local others = 0
		for _ in string.gfind(all.names[i], ";") do
			others = others + 1
		end
		local sub
		if all.ported[i] then
			sub = (M.GlowForWeapon and M.GlowForWeapon(all.enchant[i], 0) ~= all.enchant[i] or
				strfind(all.models[i], ",", 1, true)) and "Later expansion - fits your weapon type" or "Later expansion"
		else
			sub = "Classic glow"
		end
		if others > 0 then
			sub = sub .. " - also " .. others .. " other enchant" .. (others > 1 and "s" or "")
		end
		row.sub:SetText(sub)
		row.tag:SetText(el.text)
		row.tag:SetTextColor(c[1], c[2], c[3])
		if picked then
			row:SetBackdropBorderColor(C.gold[1], C.gold[2], C.gold[3], 1)
			row.frame:SetBackdropBorderColor(C.gold[1], C.gold[2], C.gold[3], 1)
			row.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
			row.on:SetText("ON")
			row.tick:Show()
		else
			row:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)
			row.frame:SetBackdropBorderColor(c[1] * 0.7, c[2] * 0.7, c[3] * 0.7, 1)
			row.text:SetTextColor(C.text[1], C.text[2], C.text[3])
			row.on:SetText("")
			row.tick:Hide()
		end
	end
end

local function RefreshGlows()
	P.ShowSurfaceButton()
	for slot, button in pairs(ui.glowSlots) do
		if slot == glowSlot then
			button:LockHighlight()
		else
			button:UnlockHighlight()
		end
	end
	local picked, real = M.GetGlow(glowSlot)
	local text = "your own"
	if picked then
		text = M.DescribeGlow(picked)
	elseif real and real > 0 then
		text = "your own (" .. M.DescribeGlow(real) .. ")"
	end
	ui.glowState:SetText(M.SLOT_NAMES[glowSlot] .. ": " .. text)
	if M.HasHelper() then
		ui.glowState:SetTextColor(1, 1, 1)
	else
		ui.glowState:SetText("DmorphHelper.dll isn't loaded, so glows can't show: see /dmorph status.")
		ui.glowState:SetTextColor(1, 0.4, 0.4)
	end
	if M.GetGlows().count == 0 then
		ui.glowEmpty:Show()
	else
		ui.glowEmpty:Hide()
	end
	ui.glowList.Refresh()
	ui.glowList.leave()
end

local function GlowTooltip(index, row)
	local all = M.GetGlows()
	local i = ui.glowResult[index]
	if not i then
		return
	end
	P.BoxText(ui.glowBox, all.name[i], C.accent, "Showing on you - click to keep it")
	-- The glow goes on your character for a look (a preview model can't draw
	-- enchants); it stays until another row, a click, or leaving the tab.
	M.PreviewGlow(glowSlot, all.enchant[i])
	Debounce(ui.glowTimer, 0.7, P.ReloadGlowBox)
	-- On the left, off the preview box.
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:SetText(all.name[i])
	local shown = 0
	for name in string.gfind(all.names[i], "[^;]+") do
		shown = shown + 1
		if shown > 8 then
			GameTooltip:AddLine("...", 0.8, 0.8, 0.8)
			break
		end
		local _, _, trimmed = strfind(name, "^%s*(.-)%s*$")
		GameTooltip:AddLine(trimmed, 1, 1, 1)
	end
	if all.models[i] ~= "" then
		GameTooltip:AddLine("Effect: " .. all.models[i], 0.8, 0.8, 0.8)
	end
	if all.ported[i] then
		GameTooltip:AddLine("From a later expansion: needs the ported pack to show.", 0.75, 0.55, 1)
	end
	GameTooltip:AddLine("Glow " .. all.visual[i] .. ", shown with enchant " .. all.enchant[i] .. ".", 0.6, 0.6, 0.6)
	GameTooltip:AddLine("Click: on your " .. strlower(M.SLOT_NAMES[glowSlot]) .. ".", 0.6, 1, 0.6)
	GameTooltip:Show()
end

-- The glow on the picked slot, in the box (a preview model can't draw an
-- enchant, so the box shows you and names it; the glow is on the stage).
-- The glow box's model again from your character (with the glow now on it),
-- and the dressing room too.
function P.ReloadGlowBox()
	local box = ui.glowBox
	box.model:SetFrameLevel(box.base + 1)
	box.model:SetUnit("player")
	box.wait, box.loaded, box.dressed = REVEAL, true, nil
	RequestPreview()
end

-- Takes hovered glows off (leaving the tab, closing the window, a click).
function P.EndGlowPreview()
	for i = 1, table.getn(M.GLOW_SLOTS) do
		M.PreviewGlow(M.GLOW_SLOTS[i], nil)
	end
end

function P.RefreshGlowBox()
	local picked = M.GetGlow(glowSlot)
	local where = "on your " .. strlower(M.SLOT_NAMES[glowSlot]) .. " - see it on the left"
	if picked then
		P.BoxShowItems(ui.glowBox, nil, M.DescribeGlow(picked), C.accent, where)
	else
		P.BoxShowItems(ui.glowBox, nil, "Your own glow", C.dim, where)
	end
end

function P.StepGlow(step)
	local all = M.GetGlows()
	local n = table.getn(ui.glowResult or {})
	local pos = P.StepPosition(P.FindPosition(ui.glowResult, n, all.enchant, M.GetGlow(glowSlot)), step, n)
	if not pos then
		return SetStatus(false, "No glows in the list.")
	end
	Morph(M.SetGlow, glowSlot, all.enchant[ui.glowResult[pos]])
	ui.glowList.Show(pos)
end

-- A hover tip on a Glows page control (keeps the control's own OnEnter/OnLeave out of the way: it has none).
function P.GlowTip(frame, title, line1, line2)
	frame.tipTitle, frame.tipLine1, frame.tipLine2 = title, line1, line2
	frame:SetScript("OnEnter", function()
		Tooltip(this, this.tipTitle, this.tipLine1, this.tipLine2)
	end)
	frame:SetScript("OnLeave", HideTooltip)
end

-- The Glows page's Surface switch: hidden without DmorphHelper 37, else "on"/"off" as it is.
function P.ShowSurfaceButton()
	local button = ui.glowSurfaceButton
	if not button then
		return
	end
	local on = M.GetShaderGlows and M.GetShaderGlows()
	if on == nil then
		button:Hide()
		return
	end
	button:Show()
	button:SetText(on and "Surface on" or "Surface off")
	if on then
		button:LockHighlight()
	else
		button:UnlockHighlight()
	end
end

-- The Glows tab on that hand (from the first screen).
function P.ShowGlowSlot(slot)
	glowSlot = slot
	ShowTab("glows")
end

local function BuildGlowsPage(page)
	Label(page, "Weapon glows", "GameFontNormal", 10, -12)
	for i = 1, table.getn(M.GLOW_SLOTS) do
		local slot = M.GLOW_SLOTS[i]
		local button = Button(page, M.SLOT_NAMES[slot], 96, 150 + (i - 1) * 100, -7, function()
			P.EndGlowPreview()
			glowSlot = this.slot
			RefreshGlows()
		end, "DmorphOctoGlowSlot" .. slot)
		button.slot = slot
		ui.glowSlots[slot] = button
	end
	Label(page, "Search", "GameFontNormalSmall", 10, -40)
	ui.glowSearch = EditBox(page, "DmorphOctoGlowSearch", 150, 52, -36)
	ui.glowSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterGlows)
	end)
	ui.glowSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterGlows()
	end)
	ui.glowCount = Label(page, "", "GameFontDisableSmall", 212, -40, "DmorphOctoGlowCount")
	-- "Later only" and "Surface" end where the chips end (x 8 + LIST_W), 2 px apart like the chips.
	ui.glowPortedButton = Button(page, "Later only", 74, LIST_W - 66, -35, function()
		ui.glowPortedOnly = not ui.glowPortedOnly
		if ui.glowPortedOnly then
			this:LockHighlight()
		else
			this:UnlockHighlight()
		end
		FilterGlows()
	end, "DmorphOctoGlowPorted")
	-- Weapon surface glows (DmorphHelper 37+): the later glows' shimmer on the weapon itself, on or off.
	ui.glowSurfaceButton = Button(page, "Surface on", 74, LIST_W - 142, -35, function()
		local on = M.GetShaderGlows()
		M.SetShaderGlows(not on)
		P.ShowSurfaceButton()
	end, "DmorphOctoGlowSurface")
	P.ShowSurfaceButton()
	P.GlowTip(ui.glowPortedButton, "Later only", "Shows only the glows from later expansions (TBC to today),",
		"not the classic ones. Click again to show all.")
	P.GlowTip(ui.glowSurfaceButton, "Weapon surface", "The later glows' shimmer on the weapon itself (DmorphHelper).",
		"Click to turn it on or off. The effect models stay either way.")
	P.GlowTip(ui.glowSearch, "Search", "Type part of a glow's name, an element (fire, frost...)", "or \"ported\" for the later ones.")
	for slot, button in pairs(ui.glowSlots) do
		P.GlowTip(button, M.SLOT_NAMES[slot], "Pick the glow for this hand's weapon.")
	end

	-- Element chips: one click shows only that kind of glow.
	ui.glowChips = {}
	local chipX = 8
	-- The chips fill the list's width exactly (they used to run past it): widths follow the
	-- word length, scaled to fit, the leftover pixels shared one each from the left.
	local chipCount, chipWant, chipWidths = table.getn(P.GLOW_ELEMENTS), 0, {}
	for e = 1, chipCount do
		chipWidths[e] = 14 + string.len(P.GLOW_ELEMENTS[e].text) * 5
		chipWant = chipWant + chipWidths[e]
	end
	local chipRoom, chipUsed = LIST_W - (chipCount - 1) * 2, 0
	for e = 1, chipCount do
		chipWidths[e] = math.floor(chipWidths[e] * chipRoom / chipWant)
		chipUsed = chipUsed + chipWidths[e]
	end
	for e = 1, chipRoom - chipUsed do
		chipWidths[e] = chipWidths[e] + 1
	end
	for e = 1, chipCount do
		local el = P.GLOW_ELEMENTS[e]
		local w = chipWidths[e]
		local chip = Button(page, el.text, w, chipX, -58, function()
			ui.glowElement = this.key
			FilterGlows()
		end, "DmorphOctoGlowChip" .. e)
		chip.key = el.key
		chip:SetHeight(18)
		if el.col then
			chip.label:SetTextColor(el.col[1], el.col[2], el.col[3])
		end
		ui.glowChips[el.key] = chip
		P.GlowTip(chip, el.text, el.key == "all" and "Shows every glow." or ("Shows only the " .. el.text .. " glows."),
			"Click All to see every glow again.")
		chipX = chipX + w + 2
	end

	ui.glowList = P.GlowCards(page, "DmorphOctoGlowList", 8, -82, LIST_W, function(row, index)
		local all = M.GetGlows()
		local i = ui.glowResult[index]
		P.FillGlowCard(row, i, M.GetGlow(glowSlot) == all.enchant[i])
	end, function(index)
		local all = M.GetGlows()
		Morph(M.SetGlow, glowSlot, all.enchant[ui.glowResult[index]])
	end, GlowTooltip)
	ui.glowList.leave = P.RefreshGlowBox
	ui.glowBox = P.NewBox(page, "Glows", "dress", -62, 14, "Glow", P.StepGlow)
	ui.glowEmpty = Label(page, "No glow list yet. Close the game, run tools\\update_from_game.ps1 from the "
		.. "DmorphOcto folder (it reads every glow from the game files), and start the game again.",
		"GameFontDisableSmall", 14, -72, "DmorphOctoGlowEmpty")
	ui.glowEmpty:SetWidth(LIST_W - 12)

	ui.glowState = Label(page, "", "GameFontHighlightSmall", 10, -324, "DmorphOctoGlowState")
	Button(page, "No glow", 90, 8, -346, function()
		Morph(M.SetGlow, glowSlot, 0)
	end, "DmorphOctoGlowNone")
	Button(page, "My own glow", 110, 102, -346, function()
		Morph(M.SetGlow, glowSlot, nil)
	end, "DmorphOctoGlowOwn")
	Label(page, "DMorph users (2.23+) see it too.", "GameFontDisableSmall", 222, -351)
end

-- Items tab -------------------------------------------------------------------------

-- The three filter buttons of the Items and Sets tabs: the kind (cloth,
-- plate, dagger, ...), the quality and where the item comes from.
local function TypeText(kind)
	return kind and M.ITEM_TYPE_NAMES[kind] or "Any type"
end

local function QualityText(quality)
	if quality > 1 then
		return M.QUALITY_FILTERS[quality].text
	end
	return "Any quality"
end

-- The kinds a catalogue has, with how many of each.
local function TypeMenu(anchor, catalog, current, pick)
	local options = { { text = "Any type", checked = not current } }
	local kinds = M.GetCatalogTypes(catalog)
	for i = 1, table.getn(kinds) do
		local k = kinds[i]
		table.insert(options, { text = k[2] .. " (" .. Commas(k[3]) .. ")", kind = k[1], checked = current == k[1] })
	end
	OpenMenu(anchor, options, function(option)
		pick(option.kind)
	end)
end

local function QualityMenu(anchor, key, done)
	local options = {}
	for i = 1, table.getn(M.QUALITY_FILTERS) do
		table.insert(options, { text = M.QUALITY_FILTERS[i].text, quality = i, checked = Prefs()[key] == i })
	end
	OpenMenu(anchor, options, function(option)
		Prefs()[key] = option.quality
		done()
	end)
end

local function SourceMenu(anchor, filters, key, done)
	local options = {}
	for i = 1, table.getn(filters) do
		table.insert(options, { text = filters[i].text, source = i, checked = Prefs()[key] == i })
	end
	OpenMenu(anchor, options, function(option)
		Prefs()[key] = option.source
		done()
	end)
end

local function FilterItems(keep)
	local prefs = Prefs()
	local count
	local kind = prefs.itemTypes[itemSlot]
	ui.itemResult, count = M.FilterCatalog(M.GetItemCatalog(itemSlot), ui.itemSearch:GetText(),
		M.ITEM_FILTERS[prefs.itemFilter], M.QUALITY_FILTERS[prefs.itemQuality].quality, prefs.sortItems, kind,
		ui.itemResult)
	local ids = M.GetItemCatalog(itemSlot).ids
	ui.itemResult, count = P.KeepFavs(ui.itemFavOnly, prefs.favItems, ui.itemResult, count, function(i)
		return M.IsFav("item", ids[i])
	end)
	ui.itemTypeButton:SetText(TypeText(kind))
	ui.itemQualityButton:SetText(QualityText(prefs.itemQuality))
	ui.itemSourceButton:SetText(M.ITEM_FILTERS[prefs.itemFilter].text)
	ui.itemSlotLabel:SetText(M.SLOT_NAMES[itemSlot])
	if itemSlot == 16 or itemSlot == 17 then
		local style = M.GetWeaponStyle(itemSlot)
		for i = 1, table.getn(M.WEAPON_STYLES) do
			if M.WEAPON_STYLES[i].key == style then
				ui.itemHoldButton:SetText(M.WEAPON_STYLES[i].text)
			end
		end
		ui.itemHoldButton:Show()
		local sheath = M.GetWeaponSheath(itemSlot)
		for i = 1, table.getn(M.WEAPON_SHEATHS) do
			if M.WEAPON_SHEATHS[i].key == sheath then
				ui.itemSheathButton:SetText(M.WEAPON_SHEATHS[i].text)
			end
		end
		ui.itemSheathButton:Show()
	else
		ui.itemHoldButton:Hide()
		ui.itemSheathButton:Hide()
	end
	local note = Count(count, "item")
	if itemSlot >= 16 and itemSlot <= 18 then
		note = note .. ", NPC weapons included"
	end
	ui.itemCount:SetText(note)
	local _, empty = GetInventorySlotInfo(SLOT_KEYS[itemSlot])
	ui.itemSlotIcon:SetTexture(empty)
	ui.itemList.SetCount(count, keep)
end

local function RefreshItems()
	ui.itemList.Refresh()
	ui.itemList.leave()
end

local function ShowItemSlot(slot)
	itemSlot = slot
	ui.itemBox:SetText(M.GetState().items[slot] or "")
	ShowTab("items")
end
ui.ShowItemSlot = ShowItemSlot

local function CycleSlot(step)
	local order = M.SLOT_ORDER
	local count = table.getn(order)
	for i = 1, count do
		if order[i] == itemSlot then
			ShowItemSlot(order[Wrap(i, step, count)])
			return
		end
	end
end

local function SlotMenu()
	local options = {}
	for i = 1, table.getn(M.SLOT_ORDER) do
		local slot = M.SLOT_ORDER[i]
		table.insert(options, { text = M.SLOT_NAMES[slot], slot = slot, checked = slot == itemSlot })
	end
	OpenMenu(this, options, function(option)
		ShowItemSlot(option.slot)
	end)
end

-- One item on you in a box (kind "dress"): its name, and a line about it.
function P.ShowItemIn(box, itemID, slot, info)
	if itemID == 0 then
		P.BoxShowItems(box, nil, "Invisible", C.accent, info or (M.SLOT_NAMES[slot] .. " shows nothing"))
		return
	end
	local catalog = M.GetItemCatalog(slot)
	local index = catalog.byID and catalog.byID[itemID]
	local r, g, b = QualityColor(index and catalog.quality[index])
	-- The plain name (DescribeItem gives "[name] (id)", the id is on the line below).
	local name = index and catalog.names[index] or M.DescribeItem(itemID, slot)
	P.BoxShowItems(box, { itemID }, name, { r, g, b }, info or ("Item " .. itemID))
end

-- The slot's item you have on, else your own gear.
function P.RefreshItemBox()
	local worn = M.GetState().items[itemSlot]
	if worn then
		P.ShowItemIn(ui.itemPreview, worn, itemSlot, (worn == 0 and "Shows nothing" or ("Item " .. worn)) .. " - you have it on")
	else
		P.BoxShowItems(ui.itemPreview, nil, "Your own gear", C.dim, "Hover an item to try it on.")
	end
end

function P.StepItem(step)
	local catalog = M.GetItemCatalog(itemSlot)
	local pos = P.FindPosition(ui.itemResult, ui.itemList.count, catalog.ids, M.GetState().items[itemSlot])
	pos = P.StepPosition(pos, step, ui.itemList.count)
	if not pos then
		return SetStatus(false, "No items in the list: clear the search or pick other filters.")
	end
	local itemID = catalog.ids[ui.itemResult[pos]]
	ui.itemBox:SetText(itemID)
	Morph(M.SetItem, itemSlot, itemID)
	ui.itemList.Show(pos)
end

local function BuildItemsPage(page)
	local prefs = Prefs()
	-- The slot: click it for a menu of every slot.
	local slotButton = CreateFrame("Button", "DmorphOctoItemSlotButton", page)
	slotButton:SetWidth(230)
	slotButton:SetHeight(30)
	slotButton:SetPoint("TOPLEFT", page, "TOPLEFT", 6, -4)
	Hover(slotButton)
	slotButton:SetScript("OnClick", SlotMenu)
	slotButton:SetScript("OnEnter", function()
		Tooltip(this, "Slot", "Click to pick another slot.")
	end)
	slotButton:SetScript("OnLeave", HideTooltip)
	ui.itemSlotIcon = slotButton:CreateTexture(nil, "ARTWORK")
	ui.itemSlotIcon:SetWidth(26)
	ui.itemSlotIcon:SetHeight(26)
	ui.itemSlotIcon:SetPoint("TOPLEFT", slotButton, "TOPLEFT", 2, -2)
	ui.itemSlotLabel = Label(slotButton, "", "GameFontNormal", 34, -3, "DmorphOctoItemSlotLabel")
	ui.itemCount = Label(slotButton, "", "GameFontDisableSmall", 34, -18, "DmorphOctoItemCount")
	ui.itemLookup = Label(page, "", "GameFontDisableSmall", 244, -24, "DmorphOctoItemLookup")
	-- Hold as (main and off hand only): one-hand at your side, two-hand on your back.
	ui.itemHoldButton = Button(page, "Hold: as it is", 112, PAGE_W - 178, -8, function()
		local styles, now = M.WEAPON_STYLES, M.GetWeaponStyle(itemSlot)
		local nextKey
		for i = 1, table.getn(styles) do
			if styles[i].key == now then
				nextKey = styles[math.mod(i, table.getn(styles)) + 1].key
			end
		end
		Morph(M.SetWeaponStyle, itemSlot, nextKey)
		FilterItems(true)
	end, "DmorphOctoItemHold")
	ui.itemHoldButton:SetScript("OnEnter", function()
		Tooltip(this, "Hold as", "Click: as the weapon is, one-hand (sheathed at your side) or two-hand (on your back).",
			"The sheathe follows it unless Sheathe picks one. Needs DmorphHelper; DMorph users (2.28+) see it too.")
	end)
	ui.itemHoldButton:SetScript("OnLeave", HideTooltip)
	-- Sheathe on (2.28.0): your back or your side, whatever the stance.
	ui.itemSheathButton = Button(page, "Sheathe: as it is", 120, 262, -39, function()
		local ways, now = M.WEAPON_SHEATHS, M.GetWeaponSheath(itemSlot)
		local nextKey
		for i = 1, table.getn(ways) do
			if ways[i].key == now then
				nextKey = ways[math.mod(i, table.getn(ways)) + 1].key
			end
		end
		Morph(M.SetWeaponSheath, itemSlot, nextKey)
		FilterItems(true)
	end, "DmorphOctoItemSheath")
	ui.itemSheathButton:SetScript("OnEnter", function()
		Tooltip(this, "Sheathe on", "Click: as the weapon is, on your back or at your side.",
			"DMorph users (2.28+) with DmorphHelper v17 see it too.")
	end)
	ui.itemSheathButton:SetScript("OnLeave", HideTooltip)
	Button(page, "<", 24, PAGE_W - 60, -8, function()
		CycleSlot(-1)
	end)
	Button(page, ">", 24, PAGE_W - 32, -8, function()
		CycleSlot(1)
	end)

	Label(page, "Search", "GameFontNormalSmall", 10, -44)
	ui.itemSearch = EditBox(page, "DmorphOctoItemSearch", 200, 52, -40)
	ui.itemSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterItems)
	end)
	ui.itemSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterItems()
	end)
	SortButton(page, "DmorphOctoItemSort", PAGE_W - 92 - 8, -39, "sortItems", FilterItems)
	ui.itemFavOnly = P.FavOnlyButton(page, "DmorphOctoItemFavOnly", -39, "favItems", FilterItems)

	-- Type, quality, source: e.g. Cloth + Epic for every epic cloth helmet.
	ui.itemTypeButton = Button(page, "Any type", 170, 8, -66, function()
		TypeMenu(this, M.GetItemCatalog(itemSlot), Prefs().itemTypes[itemSlot], function(kind)
			Prefs().itemTypes[itemSlot] = kind
			FilterItems()
		end)
	end, "DmorphOctoItemType")
	ui.itemTypeButton:SetScript("OnEnter", function()
		Tooltip(this, "Type", "Cloth, leather, mail or plate; or the kind of weapon.",
			"Only the types this slot has are listed, with how many of each.")
	end)
	ui.itemTypeButton:SetScript("OnLeave", HideTooltip)
	ui.itemQualityButton = Button(page, "Any quality", 170, 190, -66, function()
		QualityMenu(this, "itemQuality", FilterItems)
	end, "DmorphOctoItemQuality")
	ui.itemSourceButton = Button(page, "All items", 170, 372, -66, function()
		SourceMenu(this, M.ITEM_FILTERS, "itemFilter", FilterItems)
	end, "DmorphOctoItemSource")
	ui.itemSourceButton:SetScript("OnEnter", function()
		Tooltip(this, "Which items", "All, 1.12's own, or the ones Turtle WoW and OctoWoW added.")
	end)
	ui.itemSourceButton:SetScript("OnLeave", HideTooltip)

	ui.itemList = List(page, "DmorphOctoItemList", 8, -94, 52, function(row, index)
		local catalog = M.GetItemCatalog(itemSlot)
		local i = ui.itemResult[index]
		row.text:SetText(catalog.names[i])
		row.text:SetTextColor(QualityColor(catalog.quality[i]))
		row.info:SetText(catalog.ids[i])
		if catalog.ids[i] == M.GetState().items[itemSlot] then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(index)
		local itemID = M.GetItemCatalog(itemSlot).ids[ui.itemResult[index]]
		ui.itemBox:SetText(itemID)
		Morph(M.SetItem, itemSlot, itemID)
	end, function(index)
		-- Hover: your character wearing it, without putting it on.
		local catalog = M.GetItemCatalog(itemSlot)
		local i = ui.itemResult[index]
		if i then
			local r, g, b = QualityColor(catalog.quality[i])
			P.BoxShowItems(ui.itemPreview, { catalog.ids[i] }, catalog.names[i], { r, g, b },
				"Item " .. catalog.ids[i] .. " - click to wear it")
		end
	end, LIST_W, 13)
	ui.itemList.leave = P.RefreshItemBox
	ui.itemList.fav = function(index)
		local id = M.GetItemCatalog(itemSlot).ids[ui.itemResult[index]]
		if id then
			return "item", id, itemSlot
		end
	end
	ui.itemList.favDone = function()
		if Prefs().favItems then
			FilterItems(true)
		else
			ui.itemList.Refresh()
		end
	end
	ui.itemPreview = P.NewBox(page, "Items", "dress", -94, 13, "Try on", P.StepItem)

	local y = -346
	Label(page, "Item ID", "GameFontNormalSmall", 10, y - 5)
	ui.itemBox = EditBox(page, "DmorphOctoItemID", 70, 56, y, 9)
	local function Apply()
		ui.itemBox:ClearFocus()
		Morph(M.SetItem, itemSlot, M.ParseID(ui.itemBox:GetText()) or -1)
	end
	ui.itemBox:SetScript("OnEnterPressed", Apply)
	Button(page, "Apply", 64, 132, y, Apply)
	Button(page, "Use my own gear", 124, 202, y, function()
		ui.itemBox:SetText("")
		Morph(M.SetItem, itemSlot, 0)
	end)
	-- Nothing in this slot: the piece is invisible (armour slots only).
	ui.itemHideButton = Button(page, "Invisible", 90, 332, y, function()
		ui.itemBox:SetText("")
		Morph(M.HideItem, itemSlot)
	end, "DmorphOctoItemHide")
	ui.itemHideButton:SetScript("OnEnter", function()
		Tooltip(this, "Invisible", "Shows nothing in this slot: no piece and none of your own gear.",
			"Use my own gear brings yours back.")
	end)
	ui.itemHideButton:SetScript("OnLeave", HideTooltip)
end

-- Slutmog tab (user, 18 Oct: "its own tab"): every revealing piece and OctoWoW's
-- invisible Unseen Fashion items, all slots in one list; buttons narrow it to a slot.
local SLUTMOG_SHOW = {
	{ text = "All" }, { text = "Chest", slot = 5 }, { text = "Shirt", slot = 4 },
	{ text = "Legs", slot = 7 }, { text = "Feet", slot = 8 }, { text = "Unseen", unseen = true },
}
local slutmogShow = 1

local function FilterSlutmog(keep)
	local catalog = M.GetSlutmogCatalog()
	local found, n = M.FilterCatalog(catalog, ui.slutSearch:GetText())
	local show = SLUTMOG_SHOW[slutmogShow]
	local result, m = {}, 0
	for k = 1, n do
		local i = found[k]
		if (not show.slot or catalog.slots[i] == show.slot)
			and (not show.unseen or strfind(catalog.lower[i], "unseen fashion", 1, true)) then
			m = m + 1
			result[m] = i
		end
	end
	ui.slutResult = result
	for i = 1, table.getn(SLUTMOG_SHOW) do
		if i == slutmogShow then
			ui.slutButtons[i]:LockHighlight()
		else
			ui.slutButtons[i]:UnlockHighlight()
		end
	end
	local note = Count(m, "piece")
	if show.unseen and m == 0 then
		note = "none yet: OctoWoW's Unseen Fashion items show once the server has sent them"
	end
	ui.slutCount:SetText(note)
	ui.slutList.SetCount(m, keep)
end

local function RefreshSlutmog()
	ui.slutList.Refresh()
	ui.slutList.leave()
end

-- The piece of the list you have on: the one stepped to or clicked last if
-- still on, else the first one on.
function P.WornSlutmog()
	local catalog, items = M.GetSlutmogCatalog(), M.GetState().items
	local result, n = ui.slutResult or {}, ui.slutList.count
	local function Worn(k)
		local i = result[k]
		return i and items[catalog.slots[i]] == catalog.ids[i]
	end
	if ui.slutPos and Worn(ui.slutPos) then
		return ui.slutPos
	end
	for k = 1, n do
		if Worn(k) then
			return k
		end
	end
end

function P.ShowSlutmog(k, info)
	local catalog = M.GetSlutmogCatalog()
	local i = ui.slutResult[k]
	local r, g, b = QualityColor(catalog.quality[i])
	P.BoxShowItems(ui.slutBox, { catalog.ids[i] }, catalog.names[i], { r, g, b },
		M.SLOT_NAMES[catalog.slots[i]] .. ", item " .. catalog.ids[i] .. info)
end

function P.RefreshSlutBox()
	local k = P.WornSlutmog()
	if k then
		P.ShowSlutmog(k, " - you have it on")
	else
		P.BoxShowItems(ui.slutBox, nil, "Your look", C.dim, "Hover a piece to try it on.")
	end
end

function P.WearSlutmog(k)
	local catalog = M.GetSlutmogCatalog()
	local i = ui.slutResult[k]
	ui.slutPos = k
	Morph(M.SetItem, catalog.slots[i], catalog.ids[i])
end

function P.StepSlutmog(step)
	local pos = P.StepPosition(P.WornSlutmog() or ui.slutPos, step, ui.slutList.count)
	if not pos then
		return SetStatus(false, "No pieces in the list: clear the search or pick another slot.")
	end
	P.WearSlutmog(pos)
	ui.slutList.Show(pos)
end

local function BuildSlutmogPage(page)
	ui.slutButtons = {}
	for i = 1, table.getn(SLUTMOG_SHOW) do
		local index = i
		ui.slutButtons[i] = Button(page, SLUTMOG_SHOW[i].text, 84, 8 + (i - 1) * 88, -8, function()
			slutmogShow = index
			FilterSlutmog()
		end, "DmorphOctoSlutmogShow" .. i)
	end
	Label(page, "Search", "GameFontNormalSmall", 10, -42)
	ui.slutSearch = EditBox(page, "DmorphOctoSlutmogSearch", 200, 52, -38)
	ui.slutSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterSlutmog)
	end)
	ui.slutSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterSlutmog()
	end)
	ui.slutCount = Label(page, "", "GameFontDisableSmall", 262, -42, "DmorphOctoSlutmogCount")
	ui.slutList = List(page, "DmorphOctoSlutmogList", 8, -66, 60, function(row, index)
		local catalog = M.GetSlutmogCatalog()
		local i = ui.slutResult[index]
		row.text:SetText(catalog.names[i])
		row.text:SetTextColor(QualityColor(catalog.quality[i]))
		row.info:SetText(M.SLOT_NAMES[catalog.slots[i]])
		if catalog.ids[i] == M.GetState().items[catalog.slots[i]] then
			row:LockHighlight()
			row.tick:Show()
		end
	end, P.WearSlutmog, function(index)
		if ui.slutResult[index] then
			P.ShowSlutmog(index, " - click to wear it")
		end
	end, LIST_W, 15)
	ui.slutList.leave = P.RefreshSlutBox
	ui.slutList.fav = function(index)
		local catalog, i = M.GetSlutmogCatalog(), ui.slutResult[index]
		if i then
			return "item", catalog.ids[i], catalog.slots[i]
		end
	end
	ui.slutBox = P.NewBox(page, "Slutmog", "dress", -66, 15, "Try on", P.StepSlutmog)
	local y = -346
	Button(page, "Birthday suit", 120, 8, y, function()
		Morph(M.BirthdaySuit)
	end, "DmorphOctoSlutmogBirthday")
	Label(page, "Revealing pieces, by how much body they cover.", "GameFontDisableSmall", 136, y - 6)
end

-- Extra wear tab (2.29.0): spell looks worn on top of everything (Shadowform,
-- shields, glows...), up to M.EXTRA_MAX at once; click to put on or take off.
-- Category buttons (user, 30 Oct: "CLEANED UP INTO CATs"): the ported looks' names
-- start with their category ("Wings: ..."); the client's own are spell looks.
-- Two rows (2.37.0: the full Retail pull added auras, elements, horns, orbs, halos).
P.EXTRA_CATS = {
	{ text = "All" }, { text = "Wings", prefix = "Wings: " }, { text = "Bags", prefix = "Bag: " },
	{ text = "Quivers", prefix = "Quiver: " }, { text = "Banners", prefix = "Banner: " },
	{ text = "Cloaks", prefix = "Cloak: " }, { text = "Shadow", prefix = "Shadow: " }, { text = "Trails", prefix = "Trail: " },
	{ text = "Auras", prefix = "Aura: " }, { text = "Elements", prefix = "Element: " }, { text = "Horns", prefix = "Horns: " },
	{ text = "Orbs", prefix = "Orb: " }, { text = "Halos", prefix = "Halo: " },
	-- 15 Dec (more from Retail): toy hats and masks on the head (Pepe, Sha masks...), props held in a hand.
	{ text = "Hats", prefix = "Hat: " }, { text = "Held", prefix = "Held: " },
	-- 15 Dec (extras audit): the game's own body tints (coloured glow, stone, see-through).
	{ text = "Body", prefix = "Body: " },
	{ text = "Spells", spells = true }, { text = "Arrows", ammo = "arrows" }, { text = "Missiles", ammo = "all" },
	-- 4.2.0 (user: "a shop list in extras with all skins on and shop items"): the realm shop's entries
	-- (Shop.lua) and every server/shop skin colour.
	{ text = "Shop", shop = true },
	{ text = "Favourites", fav = true },
}
function P.InExtraCat(cat, catalog, i)
	local name = catalog.names[i]
	return (not cat.prefix or strsub(name, 1, strlen(cat.prefix)) == cat.prefix) and (not cat.spells or not catalog.ported[i])
		and (not cat.fav or M.IsFav("extra", catalog.ids[i]))
end
-- 21 buttons: 16 apart, 15 high (was 17 / 16), so the last stays above "Take all off".
P.EXTRA_CAT_STEP = 16
-- Row labels per missile kind (M.GetShotCatalog).
P.SHOT_KINDS = { Retail = "Retail arrow (ported pack)", Arrow = "arrow / shot", Missile = "spell missile" }
P.extraCat = 1
P.ARROW_CAT = 18
function P.FilterExtra(keep)
	local catalog = M.GetExtraWearCatalog()
	local text = strlower(ui.extraSearch:GetText() or "")
	local result, m = {}, 0
	local cat = P.EXTRA_CATS[P.extraCat]
	ui.extraAmmo, ui.extraShop = nil, nil
	if cat.shop then
		ui.extraShop = M.Shop.GetCatalog()
		for i = 1, ui.extraShop.count do
			local row = ui.extraShop.rows[i]
			if text == "" or strfind(strlower(row.name .. " " .. row.info), text, 1, true) then
				m = m + 1
				result[m] = i
			end
		end
		ui.extraResult = result
		local sent = M.Shop.EntryCount()
		ui.extraCount:SetText(Count(m, "look") .. (sent > 0 and " - click to put it on"
			or " - shop items show after your next login"))
		ui.extraList.SetCount(m, keep)
		ui.extraWorn:SetText(sent > 0 and "Items go in their slot, mounts on your mount, pets on you; skins on your race."
			or "The realm's shop sends its list when you log in: /reload or relog once, then open Shop again.")
		return
	end
	if cat.ammo then
		ui.extraAmmo = M.GetShotCatalog()
		for i = 1, ui.extraAmmo.count do
			local arrow = ui.extraAmmo.kinds[i] ~= "Missile"
			if (cat.ammo == "all" or arrow) and (text == "" or strfind(strlower(ui.extraAmmo.names[i]), text, 1, true)) then
				m = m + 1
				result[m] = i
			end
		end
		ui.extraResult = result
		ui.extraCount:SetText(Count(m, cat.ammo == "all" and "missile" or "arrow") .. " - what your wand, bow or gun fires")
		ui.extraList.SetCount(m, keep)
		return
	end
	for i = 1, catalog.count do
		local name = catalog.names[i]
		local inCat = P.InExtraCat(cat, catalog, i)
		if inCat and (text == "" or strfind(strlower(name .. " " .. catalog.others[i] .. " " .. catalog.models[i]), text, 1, true)) then
			m = m + 1
			result[m] = i
		end
	end
	ui.extraResult = result
	P.ExtraTexts()
	ui.extraList.SetCount(m, keep)
end

-- How many looks are listed and which ones you wear.
function P.ExtraTexts()
	local worn, names = M.GetExtraWear(), {}
	ui.extraCount:SetText(Count(table.getn(ui.extraResult), "look") .. ", " .. table.getn(worn) .. " of " .. M.EXTRA_MAX .. " worn")
	for k = 1, table.getn(worn) do
		names[k] = M.DescribeExtra(worn[k])
	end
	ui.extraWorn:SetText(names[1] and ("Wearing: " .. table.concat(names, ", ")) or "Click a look to put it on, click again to take it off.")
end

-- A look change only moves the ticks and the texts; the shop's and the favourites' lists may change too.
function P.RefreshExtra()
	local cat = P.EXTRA_CATS[P.extraCat]
	if ui.extraResult then
		if cat.shop or cat.fav then
			P.FilterExtra(true)
		elseif not cat.ammo then
			P.ExtraTexts()
		end
	end
	ui.extraList.Refresh()
end

-- 3.0: the categories down the left with how many each has, the list beside them.
function P.BuildExtraPage(page)
	ui.extraCats = {}
	for i = 1, table.getn(P.EXTRA_CATS) do
		local index = i
		ui.extraCats[i] = Button(page, P.EXTRA_CATS[i].text, 112, 8, -8 - (i - 1) * P.EXTRA_CAT_STEP, function()
			P.extraCat = index
			P.PaintExtraCats()
			P.FilterExtra()
		end, "DmorphOctoExtraCat" .. i)
		ui.extraCats[i]:SetHeight(P.EXTRA_CAT_STEP - 1)
	end
	-- The shop's list arrives a moment after login: redraw when it does.
	M.Shop.onChange = function()
		if not ui.extraResult then
			return -- never opened: ShowTab fills it
		end
		P.PaintExtraCats()
		if ui.extraShop then
			P.FilterExtra(true)
		end
	end
	Label(page, "Search", "GameFontNormalSmall", 130, -12)
	ui.extraSearch = EditBox(page, "DmorphOctoExtraSearch", 200, 172, -8)
	ui.extraSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, P.FilterExtra)
	end)
	ui.extraSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		P.FilterExtra()
	end)
	ui.extraCount = Label(page, "", "GameFontDisableSmall", 380, -12, "DmorphOctoExtraCount")
	ui.extraList = List(page, "DmorphOctoExtraList", 128, -34, 170, function(row, index)
		local i = ui.extraResult[index]
		if ui.extraShop then
			local shopRow = ui.extraShop.rows[i]
			row.text:SetText(shopRow.name)
			row.info:SetText(shopRow.info)
			if M.Shop.IsWorn(shopRow) then
				row:LockHighlight()
				row.tick:Show()
			end
			return
		end
		if ui.extraAmmo then
			-- Arrows: the ammo items; the ticked one is what you shoot.
			local ammo = ui.extraAmmo
			row.text:SetText(ammo.names[i])
			row.info:SetText(P.SHOT_KINDS[ammo.kinds[i]] or "")
			if M.GetShot() == ammo.ids[i] then
				row:LockHighlight()
				row.tick:Show()
			end
			return
		end
		local catalog = M.GetExtraWearCatalog()
		row.text:SetText(catalog.names[i])
		row.info:SetText(catalog.ported[i] and "Retail (ported pack)" or catalog.others[i])
		if M.IsWearingExtra(catalog.ids[i]) then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(index)
		if ui.extraShop then
			Morph(M.WearShopRow, ui.extraResult[index])
			P.FilterExtra(true)
			return
		end
		if ui.extraAmmo then
			local id = ui.extraAmmo.ids[ui.extraResult[index]]
			Morph(M.SetShot, M.GetShot() == id and 0 or id) -- clicking the one you shoot goes back to your own
			P.FilterExtra(true)
			return
		end
		local catalog = M.GetExtraWearCatalog()
		Morph(M.ToggleExtraWear, catalog.ids[ui.extraResult[index]])
		P.RefreshExtra()
	end, nil, PAGE_W - 144, 16)
	ui.extraList.fav = function(index)
		local id = not ui.extraShop and not ui.extraAmmo and M.GetExtraWearCatalog().ids[ui.extraResult[index]]
		if id then
			return "extra", id
		end
	end
	ui.extraList.favDone = function()
		P.PaintExtraCats()
		P.FilterExtra(true)
	end
	Button(page, "Take all off", 112, 8, -346, function()
		Morph(M.ClearExtraWear)
		P.RefreshExtra()
	end, "DmorphOctoExtraClear")
	ui.extraWorn = Label(page, "", "GameFontDisableSmall", 130, -352, "DmorphOctoExtraWorn")
	ui.extraWorn:SetWidth(PAGE_W - 140)
	ui.extraWorn:SetHeight(14)
end

-- How many looks each category holds (by its prefix; "spells", "all"), counted in one walk.
function P.ExtraCatCounts(catalog)
	local counts = catalog.catCounts
	if not counts then
		counts = { all = catalog.count, spells = 0 }
		for i = 1, catalog.count do
			local _, e = strfind(catalog.names[i], ": ", 1, true)
			if e then
				local prefix = strsub(catalog.names[i], 1, e)
				counts[prefix] = (counts[prefix] or 0) + 1
			end
			if not catalog.ported[i] then
				counts.spells = counts.spells + 1
			end
		end
		catalog.catCounts = counts
	end
	return counts
end

-- The open category lit, each with how many it holds.
function P.PaintExtraCats()
	local catalog = M.GetExtraWearCatalog()
	local counts = P.ExtraCatCounts(catalog)
	for k = 1, table.getn(ui.extraCats) do
		local cat, n = P.EXTRA_CATS[k], 0
		if cat.shop then
			n = M.Shop.GetCatalog().count
		elseif cat.ammo then
			local shots = M.GetShotCatalog()
			for i = 1, shots.count do
				if cat.ammo == "all" or shots.kinds[i] ~= "Missile" then
					n = n + 1
				end
			end
		elseif cat.fav then
			for i = 1, catalog.count do
				if P.InExtraCat(cat, catalog, i) then
					n = n + 1
				end
			end
		else
			n = counts[cat.prefix or cat.spells and "spells" or "all"] or 0
		end
		ui.extraCats[k]:SetText(cat.text .. "  " .. n)
		if k == P.extraCat then
			ui.extraCats[k]:LockHighlight()
		else
			ui.extraCats[k]:UnlockHighlight()
		end
	end
end

-- First screen (3.0, user: "add weapon glows on the first screen, see our loadouts"):
-- what you have on, each line a click away from changing it; your glows, extras, loadouts.
P.HOME_SLOTS = { 1, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 16, 17, 18 }
function P.BuildHomePage(page)
	local base = page:GetFrameLevel()
	-- A card: darker panel, a purple bar, a heading. Rows sit on top of it.
	local function Card(title, x, y, width, height)
		local card = CreateFrame("Frame", nil, page)
		card:SetFrameLevel(base + 1)
		card:SetWidth(width)
		card:SetHeight(height)
		card:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
		Flat(card, C.card, C.line)
		local bar = card:CreateTexture(nil, "ARTWORK")
		bar:SetTexture(WHITE)
		bar:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
		bar:SetWidth(3)
		bar:SetHeight(14)
		bar:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -6)
		Label(card, title, "GameFontNormal", 14, -6)
		return card
	end
	local function Row(name, x, y, width, onClick)
		local row = CreateFrame("Button", name, page)
		row:SetFrameLevel(base + 3)
		row:SetWidth(width)
		row:SetHeight(22)
		row:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
		Hover(row, 0.14)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetWidth(18)
		row.icon:SetHeight(18)
		row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.left = Font(row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 10)
		row.left:SetPoint("LEFT", row, "LEFT", 26, 0)
		row.left:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
		row.right = Font(row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 11)
		row.right:SetPoint("LEFT", row, "LEFT", 92, 0)
		row.right:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.right:SetJustifyH("LEFT")
		row:SetScript("OnClick", onClick)
		return row
	end
	Card("You are wearing", 8, -8, 326, 366)
	ui.homeRows = {}
	for i = 1, table.getn(P.HOME_SLOTS) do
		local slot = P.HOME_SLOTS[i]
		ui.homeRows[slot] = Row("DmorphOctoHomeSlot" .. slot, 11, -30 - (i - 1) * 24, 320, function()
			ui.ShowItemSlot(slot)
		end)
		ui.homeRows[slot].left:SetText(M.SLOT_NAMES[slot])
	end
	Card("Weapons", 340, -8, 282, 102)
	for i, slot in ipairs({ 16, 17 }) do
		local s = slot
		ui["homeGlow" .. s] = Row("DmorphOctoHomeGlow" .. s, 343, -30 - (i - 1) * 24, 276, function()
			P.ShowGlowSlot(s)
		end)
		ui["homeGlow" .. s].left:SetText(M.SLOT_NAMES[s])
	end
	-- 3.2.0: weapons follow your gear (M.FollowWeapons). Click: on / off; right-click: forget.
	ui.homeFollow = Row("DmorphOctoHomeFollow", 343, -78, 276, function()
		if arg1 == "RightButton" then
			Morph(M.ForgetWeaponLooks)
		else
			Morph(M.SetWeaponFollow, not M.GetWeaponFollow())
		end
	end)
	ui.homeFollow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	ui.homeFollow.left:SetText("Follow gear")
	ui.homeFollow.icon:SetTexture("Interface\\Icons\\INV_Fishingpole_02")
	ui.homeFollow:SetScript("OnEnter", function()
		Tooltip(this, "Weapons follow your gear",
			"Each real weapon keeps its own morph and glow (a fishing pole shows itself).",
			"New ones get the last look of their kind: two-hander, one-hand + shield, two one-handers.",
			"Click: on / off. Right-click: forget every weapon's look.")
	end)
	ui.homeFollow:SetScript("OnLeave", HideTooltip)
	Card("Extras", 340, -114, 282, 54)
	ui.homeExtra = Row("DmorphOctoHomeExtra", 343, -136, 276, function()
		ShowTab("extra")
	end)
	ui.homeExtra.left:SetText("Wearing")
	ui.homeExtra.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
	local outfits = Card("Loadouts", 340, -172, 282, 168)
	ui.homeOutfits = {}
	for i = 1, 8 do
		local n = i
		local row = Row("DmorphOctoHomeOutfit" .. i, 346 + math.mod(i - 1, 2) * 136, -196 - math.floor((i - 1) / 2) * 36, 134, function()
			local name = ui.homeOutfitNames and ui.homeOutfitNames[n]
			if name then
				Morph(M.LoadOutfit, name)
			end
		end)
		row:SetHeight(33)
		Flat(row, C.btn, C.line)
		row.icon:Hide()
		row.right:ClearAllPoints()
		row.right:SetPoint("LEFT", row, "LEFT", 6, 0)
		row.right:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row.right:SetJustifyH("CENTER")
		ui.homeOutfits[i] = row
	end
	ui.homeEmpty = Label(outfits, "Build a look, then save it here.", "GameFontDisableSmall", 14, -30)
	Button(page, "Save this look", 134, 346, -346, function()
		ShowTab("wardrobe")
		ui.outfitName:SetFocus()
	end, "DmorphOctoHomeSave")
	Button(page, "All loadouts", 134, 486, -346, function()
		ShowTab("wardrobe")
	end, "DmorphOctoHomeAll")
end

function P.RefreshHome()
	local state = M.GetState()
	local function CopyIcon(row, slot)
		local source = ui.slots[slot]
		if source then
			row.icon:SetTexture(source.iconPath)
		end
	end
	for slot, row in pairs(ui.homeRows) do
		local item = state.items[slot]
		CopyIcon(row, slot)
		row.icon:SetVertexColor(1, 1, 1)
		if item == 0 then
			row.right:SetText("Invisible")
			row.right:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
		elseif item then
			-- The plain name, in its quality's colour.
			local name = string.gsub(M.DescribeItem(item, slot), "^%[(.*)%] %(%d+%)$", "%1")
			row.right:SetText(name)
			local col = C.text
			if M.IsPortedItem(item) then
				col = C.accent
			else
				local ok, _, _, quality = pcall(GetItemInfo, item)
				local q = ok and quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
				if q then
					col = { q.r, q.g, q.b }
				end
			end
			row.right:SetTextColor(col[1], col[2], col[3])
		else
			row.icon:SetVertexColor(0.45, 0.45, 0.45)
			row.right:SetText("Your own")
			row.right:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
		end
	end
	for _, slot in ipairs({ 16, 17 }) do
		local picked = M.GetGlow(slot)
		local row = ui["homeGlow" .. slot]
		CopyIcon(row, slot)
		row.right:SetText(picked and (picked == 0 and "No glow" or M.DescribeGlow(picked)) or "Your own")
	end
	if M.GetWeaponFollow() then
		ui.homeFollow.right:SetText("On: each weapon keeps its look")
		ui.homeFollow.right:SetTextColor(C.text[1], C.text[2], C.text[3])
	else
		ui.homeFollow.right:SetText("Off")
		ui.homeFollow.right:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
	end
	local worn = M.GetExtraWear()
	local names = {}
	for i = 1, table.getn(worn) do
		names[i] = M.DescribeExtra(worn[i])
	end
	ui.homeExtra.right:SetText(table.getn(names) > 0 and table.concat(names, ", ") or "Nothing")
	ui.homeOutfitNames = M.GetOutfitNames()
	for i = 1, 8 do
		local name = ui.homeOutfitNames[i]
		ui.homeOutfits[i].right:SetText(name or "")
		ui.homeOutfits[i].right:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
		if name then
			ui.homeOutfits[i]:Show()
		else
			ui.homeOutfits[i]:Hide()
		end
	end
	if ui.homeOutfitNames[1] then
		ui.homeEmpty:Hide()
	else
		ui.homeEmpty:Show()
	end
end

-- Sets tab --------------------------------------------------------------------------

local function FilterSets(keep)
	local prefs = Prefs()
	local count
	local catalog = M.GetSetCatalog()
	ui.setResult, count = M.FilterCatalog(catalog, ui.setSearch:GetText(),
		M.SET_FILTERS[prefs.setFilter], M.QUALITY_FILTERS[prefs.setQuality].quality, prefs.sortSets, prefs.setType,
		ui.setResult)
	ui.setResult, count = P.KeepFavs(ui.setFavOnly, prefs.favSets, ui.setResult, count, function(i)
		return M.IsFav("set", catalog.names[i])
	end)
	-- 3.0: one row per set, its colours ("Name (Mythic)") under the row's base name; only the picked expansion.
	local byName = {}
	for k = 1, count do
		byName[catalog.names[ui.setResult[k]]] = ui.setResult[k]
	end
	ui.setColours = {}
	ui.setBaseOf = {}
	ui.setLabel = {}
	local kept, n = {}, 0
	for k = 1, count do
		local i = ui.setResult[k]
		local _, _, base, label = strfind(catalog.names[i], "^(.+) %(([^()]+)%)$")
		local baseIndex = base and byName[base]
		if (not prefs.setExpansion or catalog.expansion[i] == prefs.setExpansion) then
			if baseIndex then
				ui.setColours[baseIndex] = ui.setColours[baseIndex] or {}
				table.insert(ui.setColours[baseIndex], i)
				ui.setBaseOf[i] = baseIndex
				ui.setLabel[i] = label
			else
				n = n + 1
				kept[n] = i
			end
		end
	end
	ui.setBaseRows, ui.setBaseCount = kept, n
	ui.setTypeButton:SetText(TypeText(prefs.setType))
	ui.setQualityButton:SetText(QualityText(prefs.setQuality))
	ui.setSourceButton:SetText(M.SET_FILTERS[prefs.setFilter].text)
	ui.setBody = P.BodyKey()
	ui.setCount:SetText(Count(n, "set"))
	P.ComposeSets(keep)
end

function P.FilterSetsNow()
	FilterSets()
end

-- "Fits my race" depends on the body you show: the list is redone when it changed.
function P.BodyKey()
	local race, gender = M.GetBodyRace()
	return (race or 0) .. ":" .. (gender or 0)
end

function P.SetsStale()
	return ui.setResult and M.SET_FILTERS[Prefs().setFilter].fits and ui.setBody ~= P.BodyKey()
end

-- The rows: the sets, with the open set's colours under it (user: "a way to select the
-- different options that is neat"). Clicking a set opens it, clicking it again closes it.
function P.ComposeSets(keep)
	local rows, n = {}, 0
	for k = 1, ui.setBaseCount do
		local i = ui.setBaseRows[k]
		n = n + 1
		rows[n] = i
		if i == ui.setOpen and ui.setColours[i] then
			for c = 1, table.getn(ui.setColours[i]) do
				n = n + 1
				rows[n] = ui.setColours[i][c]
			end
		end
	end
	ui.setResult = rows
	ui.setList.SetCount(n, keep)
end

local function RefreshSetGear()
	if ui.setGearButton then
		ui.setGearButton:SetText(M.GetHideGearUnderSets() and "Own gear: hidden" or "Own gear: shown")
	end
end

function P.ShowSet(i, info)
	local catalog = M.GetSetCatalog()
	local r, g, b = QualityColor(catalog.quality[i])
	P.BoxShowItems(ui.setBox, catalog.pieces[i], catalog.names[i], { r, g, b },
		Count(table.getn(catalog.pieces[i]), "piece") .. info)
end

-- The set you put on last, else your look.
function P.RefreshSetBox()
	if ui.selectedSet then
		P.ShowSet(ui.selectedSet, " - you have it on")
	else
		P.BoxShowItems(ui.setBox, nil, "Your look", C.dim, "Hover a set to try it on.")
	end
end

local function RefreshSets()
	if P.SetsStale() then
		FilterSets(true)
	end
	RefreshSetGear()
	ui.setList.Refresh()
	P.RefreshSetBox()
end

local function SetTooltip(index, row)
	local catalog = M.GetSetCatalog()
	local i = ui.setResult[index]
	if not i then
		return
	end
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:SetText(catalog.names[i], QualityColor(catalog.quality[i]))
	local pieces = catalog.pieces[i]
	for k = 1, table.getn(pieces) do
		local slots = M.GetItemSlots(pieces[k])
		if slots then
			GameTooltip:AddLine(M.SLOT_NAMES[slots[1]] .. ": " .. M.DescribeItem(pieces[k], slots[1]), 1, 1, 1)
		else
			GameTooltip:AddLine("Item " .. pieces[k] .. ": still being looked up", 0.6, 0.6, 0.6)
		end
	end
	GameTooltip:AddLine("Click to wear every piece.", 0.6, 1, 0.6)
	GameTooltip:AddLine("Right-click, or click the star: favourite", 1, 0.82, 0)
	GameTooltip:Show()
	-- And your character wearing the whole set.
	P.ShowSet(i, " - click to wear them")
end

function P.WearSetAt(pos, stepping)
	local i = ui.setResult[pos]
	-- A set with colours: its row opens them, a second click closes them again.
	if ui.setColours[i] and not stepping then
		if ui.setOpen == i then
			ui.setOpen = nil
		else
			ui.setOpen = i
		end
	elseif ui.setBaseOf[i] then
		ui.setOpen = ui.setBaseOf[i]
	elseif not stepping then
		ui.setOpen = nil
	end
	ui.selectedSet = i
	P.ComposeSets(true)
	ui.setList.Refresh()
	Morph(M.WearSet, ui.selectedSet)
	P.RefreshSetBox()
end

function P.StepSet(step)
	local pos
	for k = 1, ui.setList.count do
		if ui.setResult[k] == ui.selectedSet then
			pos = k
		end
	end
	pos = P.StepPosition(pos, step, ui.setList.count)
	if not pos then
		return SetStatus(false, "No sets in the list: clear the search or pick other filters.")
	end
	P.WearSetAt(pos, true)
	ui.setList.Show(pos)
end

local function BuildSetsPage(page)
	Label(page, "Search", "GameFontNormalSmall", 10, -12)
	ui.setSearch = EditBox(page, "DmorphOctoSetSearch", 200, 52, -8)
	ui.setSearch:SetScript("OnTextChanged", function()
		Debounce(ui.searchTimer, 0.25, FilterSets)
	end)
	ui.setSearch:SetScript("OnEnterPressed", function()
		this:ClearFocus()
		FilterSets()
	end)
	SortButton(page, "DmorphOctoSetSort", PAGE_W - 92 - 8, -7, "sortSets", FilterSets)
	ui.setFavOnly = P.FavOnlyButton(page, "DmorphOctoSetFavOnly", -7, "favSets", FilterSets)
	ui.setTypeButton = Button(page, "Any type", 170, 8, -34, function()
		TypeMenu(this, M.GetSetCatalog(), Prefs().setType, function(kind)
			Prefs().setType = kind
			FilterSets()
		end)
	end, "DmorphOctoSetType")
	ui.setTypeButton:SetScript("OnEnter", function()
		Tooltip(this, "Type", "Cloth, leather, mail or plate: what most of the set's armour is made of.")
	end)
	ui.setTypeButton:SetScript("OnLeave", HideTooltip)
	ui.setQualityButton = Button(page, "Any quality", 170, 190, -34, function()
		QualityMenu(this, "setQuality", FilterSets)
	end, "DmorphOctoSetQuality")
	ui.setSourceButton = Button(page, "All sets", 170, 372, -34, function()
		SourceMenu(this, M.SET_FILTERS, "setFilter", FilterSets)
	end, "DmorphOctoSetSource")

	ui.setList = List(page, "DmorphOctoSetList", 8, -62, 70, function(row, index)
		local catalog = M.GetSetCatalog()
		local i = ui.setResult[index]
		local colours = ui.setColours and ui.setColours[i]
		if ui.setBaseOf and ui.setBaseOf[i] then
			-- One of the open set's colours, set in under it.
			row.text:SetText("      " .. ui.setLabel[i])
			row.text:SetTextColor(C.text[1], C.text[2], C.text[3])
			row.info:SetText(Count(table.getn(catalog.pieces[i]), "piece"))
		else
			row.text:SetText(catalog.names[i])
			row.text:SetTextColor(QualityColor(catalog.quality[i]))
			row.info:SetText(colours and (table.getn(colours) + 1) .. " colours " .. (ui.setOpen == i and "-" or "+") or Count(table.getn(catalog.pieces[i]), "piece"))
		end
		if i == ui.selectedSet then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(pos)
		P.WearSetAt(pos) -- not the mouse button as its second value
	end, SetTooltip, LIST_W, 14)
	ui.setList.leave = P.RefreshSetBox
	ui.setList.fav = function(index)
		local i = ui.setResult[index]
		if i then
			return "set", M.GetSetCatalog().names[i]
		end
	end
	ui.setList.favDone = function()
		if Prefs().favSets then
			FilterSets(true)
		else
			ui.setList.Refresh()
		end
	end
	ui.setBox = P.NewBox(page, "Sets", "dress", -62, 14, "Try on", P.StepSet)
	ui.setCount = Label(page, "", "GameFontDisableSmall", 10, -322, "DmorphOctoSetCount")
	ui.setLookup = Label(page, "", "GameFontDisableSmall", 110, -322, "DmorphOctoSetLookup")
	-- Your own gear in the slots a set has no piece for: hidden (the default) or shown.
	ui.setGearButton = Button(page, "", 140, 8, -346, function()
		Morph(M.SetHideGearUnderSets, not M.GetHideGearUnderSets())
		RefreshSetGear()
	end, "DmorphOctoSetGear")
	ui.setGearButton:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_TOP")
		GameTooltip:SetText("Your own gear under sets")
		GameTooltip:AddLine("Hidden: the slots a set has no piece for show nothing,", 1, 1, 1)
		GameTooltip:AddLine("so your real gear doesn't show through the set.", 1, 1, 1)
		GameTooltip:AddLine("Shown: those slots keep your own gear.", 1, 1, 1)
		GameTooltip:AddLine("Click to switch. It applies from the next set you wear.", 0.6, 1, 0.6)
		GameTooltip:Show()
	end)
	ui.setGearButton:SetScript("OnLeave", HideTooltip)
	RefreshSetGear()
	Label(page, "Click a set to wear it and open its colours. Hover to try on.", "GameFontDisableSmall", 156, -351)
end

-- Wardrobe tab ------------------------------------------------------------------------

-- An outfit's items on your character (a creature or race look can't be
-- tried on, so the line under it says which).
function P.ShowOutfit(name, info)
	local outfit = M.GetOutfit(name)
	if not outfit then
		return
	end
	local items = {}
	for _, id in pairs(outfit.items) do
		if id ~= 0 then
			table.insert(items, id)
		end
	end
	P.BoxShowItems(ui.outfitBox, items, name, C.gold, M.DescribeOutfit(outfit) .. info)
end

function P.RefreshOutfitBox()
	if selectedOutfit and M.GetOutfit(selectedOutfit) then
		P.ShowOutfit(selectedOutfit, "")
	else
		P.BoxShowItems(ui.outfitBox, nil, "No outfit picked", C.dim, "Hover an outfit to try it on.")
	end
	P.RefreshOutfitIcon()
	if ui.iconPicker and ui.iconPicker:IsShown() and ui.iconPicker.outfit ~= selectedOutfit then
		ui.iconPicker:Hide()
	end
end

local function RefreshWardrobe()
	ui.outfitNames = M.GetOutfitNames()
	local count = table.getn(ui.outfitNames)
	if count == ui.outfitList.count then
		ui.outfitList.Refresh()
	else
		ui.outfitList.SetCount(count)
	end
	if count == 0 then
		ui.outfitEmpty:Show()
	else
		ui.outfitEmpty:Hide()
	end
	P.RefreshOutfitBox()
end

local function LoadSelected()
	if not selectedOutfit then
		return SetStatus(false, "Pick an outfit in the list first.")
	end
	Morph(M.LoadOutfit, selectedOutfit)
end

function P.StepOutfit(step)
	local names = ui.outfitNames or {}
	local pos
	for k = 1, table.getn(names) do
		if names[k] == selectedOutfit then
			pos = k
		end
	end
	pos = P.StepPosition(pos, step, table.getn(names))
	if not pos then
		return SetStatus(false, "No outfits yet: build a look, type a name and press Save.")
	end
	selectedOutfit = names[pos]
	ui.outfitName:SetText(selectedOutfit)
	ui.outfitList.Show(pos)
	LoadSelected()
end

local function BuildWardrobePage(page)
	Label(page, "Wardrobe", "GameFontNormal", 10, -12)
	Label(page, "Outfits are shared by all your characters.", "GameFontDisableSmall", 86, -14)
	Label(page, "Name", "GameFontNormalSmall", 10, -42)
	ui.outfitName = EditBox(page, "DmorphOctoOutfitName", 200, 52, -38, 32)
	local function Save()
		ui.outfitName:ClearFocus()
		local ok, message = M.SaveOutfit(ui.outfitName:GetText())
		if ok then
			selectedOutfit = M.FindOutfit(ui.outfitName:GetText())
		end
		SetStatus(ok, message)
	end
	ui.outfitName:SetScript("OnEnterPressed", Save)
	Button(page, "Save current look", 140, 260, -37, Save)

	ui.outfitList = List(page, "DmorphOctoOutfitList", 8, -66, 150, function(row, index)
		local name = ui.outfitNames[index]
		row.text:SetText(name)
		row.info:SetText(M.DescribeOutfit(M.GetOutfit(name)))
		if name == selectedOutfit then
			row:LockHighlight()
			row.tick:Show()
		end
	end, function(index)
		local name = ui.outfitNames[index]
		if name == selectedOutfit then
			-- A second click on the chosen outfit puts it on.
			return LoadSelected()
		end
		selectedOutfit = name
		ui.outfitName:SetText(name)
		ui.outfitList.Refresh()
		P.RefreshOutfitBox()
		SetStatus(true, "Click \"" .. name .. "\" again, or press Load, to put it on.")
	end, function(index)
		local name = ui.outfitNames[index]
		if name then
			P.ShowOutfit(name, " - click twice to put it on")
		end
	end, LIST_W, 15)
	ui.outfitList.leave = P.RefreshOutfitBox
	ui.outfitBox = P.NewBox(page, "Wardrobe", "dress", -66, 15, "Try on", P.StepOutfit)
	ui.outfitEmpty = Label(page, "No outfits yet. Build a look, type a name above and press Save.",
		"GameFontDisableSmall", 14, -74)
	ui.outfitEmpty:SetWidth(LIST_W - 12)

	local y = -346
	Button(page, "Load", 90, 8, y, LoadSelected)
	Button(page, "Delete", 90, 102, y, function()
		if not selectedOutfit then
			return SetStatus(false, "Pick an outfit in the list first.")
		end
		pendingDelete = selectedOutfit
		StaticPopup_Show("DMORPHOCTO_DELETE_OUTFIT", selectedOutfit)
	end)
	P.BuildOutfitIcon(page, y)
	-- Rows drag too: an outfit straight from the list onto a bar.
	for i = 1, table.getn(ui.outfitList.rows) do
		local row = ui.outfitList.rows[i]
		row:RegisterForDrag("LeftButton")
		row:SetScript("OnDragStart", function()
			local name = ui.outfitNames and ui.outfitNames[this.index]
			if name then
				SetStatus(M.PickupOutfit(name))
			end
		end)
	end
end

-- Outfits on action bars (user, 15 Dec 2026): the picked outfit's icon, next
-- to Load/Delete. Drag it onto a bar (a "/dmorph outfit <name>" macro);
-- click it to choose another icon.
do
local ICON_COLS, ICON_ROWS, ICON_SIZE = 12, 7, 30

function P.RefreshOutfitIcon()
	local button = ui.outfitIcon
	if not button then
		return
	end
	if selectedOutfit and M.GetOutfit(selectedOutfit) then
		button.icon:SetTexture(M.GetOutfitIcon(selectedOutfit))
		button.icon:SetVertexColor(1, 1, 1)
		button.hint:SetText("Drag to an action bar\nClick to change the icon")
	else
		button.icon:SetTexture(M.OUTFIT_ICON)
		button.icon:SetVertexColor(0.4, 0.4, 0.4)
		button.hint:SetText("Pick an outfit, then drag\nits icon to an action bar")
	end
end

function P.BuildOutfitIcon(page, y)
	local button = CreateFrame("Button", "DmorphOctoOutfitIcon", page)
	button:SetWidth(28)
	button:SetHeight(28)
	button:SetPoint("TOPLEFT", page, "TOPLEFT", 204, y + 3)
	Flat(button, C.field, C.line)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
	button.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	Hover(button)
	button.hint = Label(page, "", "GameFontDisableSmall", 238, y + 1)
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function()
		if not selectedOutfit then
			return SetStatus(false, "Pick an outfit in the list first.")
		end
		SetStatus(M.PickupOutfit(selectedOutfit))
	end)
	button:SetScript("OnClick", function()
		if not selectedOutfit then
			return SetStatus(false, "Pick an outfit in the list first.")
		end
		P.ToggleIconPicker()
	end)
	button:SetScript("OnEnter", function()
		if selectedOutfit then
			Tooltip(this, selectedOutfit, "Drag onto an action bar to put this outfit on with one click.",
				"Click: choose another icon.", M.OutfitMacroText(selectedOutfit))
		else
			Tooltip(this, "Outfit button", "Pick an outfit in the list, then drag this onto an action bar.")
		end
	end)
	button:SetScript("OnLeave", HideTooltip)
	ui.outfitIcon = button

	-- The icon picker: over the outfit list, a page of the game's macro icons.
	local picker = CreateFrame("Frame", "DmorphOctoIconPicker", page)
	picker:SetWidth(LIST_W)
	picker:SetHeight(LIST_ROWS * ROW_HEIGHT)
	picker:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -66)
	picker:SetFrameLevel(page:GetFrameLevel() + 10)
	Flat(picker, C.panel, C.lineHi)
	picker:EnableMouse(true)
	picker:Hide()
	picker.title = Label(picker, "Choose an icon", "GameFontNormalSmall", 8, -6)
	picker.buttons = {}
	local gap = math.floor((LIST_W - 12 - ICON_COLS * ICON_SIZE) / (ICON_COLS - 1))
	for i = 1, ICON_COLS * ICON_ROWS do
		local col, rowN = math.mod(i - 1, ICON_COLS), math.floor((i - 1) / ICON_COLS)
		local b = CreateFrame("Button", "DmorphOctoIconPick" .. i, picker)
		b:SetWidth(ICON_SIZE)
		b:SetHeight(ICON_SIZE)
		b:SetPoint("TOPLEFT", picker, "TOPLEFT", 6 + col * (ICON_SIZE + gap), -22 - rowN * (ICON_SIZE + 4))
		b:SetFrameLevel(picker:GetFrameLevel() + 1)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints(b)
		b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
		b:SetScript("OnClick", function()
			if this.texture and selectedOutfit then
				SetStatus(M.SetOutfitIcon(selectedOutfit, this.texture))
				picker:Hide()
				P.RefreshOutfitIcon()
			end
		end)
		picker.buttons[i] = b
	end
	picker.pageText = Label(picker, "", "GameFontDisableSmall", 8, -(LIST_ROWS * ROW_HEIGHT) + 18)
	local prev = Button(picker, "<", 28, LIST_W - 130, -(LIST_ROWS * ROW_HEIGHT) + 26, function()
		P.IconPickerPage(picker.page - 1)
	end)
	local nextB = Button(picker, ">", 28, LIST_W - 98, -(LIST_ROWS * ROW_HEIGHT) + 26, function()
		P.IconPickerPage(picker.page + 1)
	end)
	local close = Button(picker, "Close", 60, LIST_W - 66, -(LIST_ROWS * ROW_HEIGHT) + 26, function()
		picker:Hide()
	end)
	prev:SetFrameLevel(picker:GetFrameLevel() + 1)
	nextB:SetFrameLevel(picker:GetFrameLevel() + 1)
	close:SetFrameLevel(picker:GetFrameLevel() + 1)
	picker.page = 1
	ui.iconPicker = picker
	P.RefreshOutfitIcon()
end

function P.IconPickerPage(pageN)
	local picker = ui.iconPicker
	local icons = M.GetMacroIcons()
	local perPage = ICON_COLS * ICON_ROWS
	local pages = math.max(1, math.ceil(table.getn(icons) / perPage))
	if pageN < 1 then
		pageN = pages
	elseif pageN > pages then
		pageN = 1
	end
	picker.page = pageN
	local current = strlower(M.GetOutfitIcon(selectedOutfit))
	for i = 1, perPage do
		local b = picker.buttons[i]
		local texture = icons[(pageN - 1) * perPage + i]
		b.texture = texture
		if texture then
			b.icon:SetTexture(texture)
			if strlower(texture) == current then
				b:LockHighlight()
			else
				b:UnlockHighlight()
			end
			b:Show()
		else
			b:Hide()
		end
	end
	picker.pageText:SetText("Page " .. pageN .. " of " .. pages)
end

function P.ToggleIconPicker()
	local picker = ui.iconPicker
	if picker:IsShown() then
		return picker:Hide()
	end
	-- Open on the page with the outfit's icon.
	local icons = M.GetMacroIcons()
	local current = strlower(M.GetOutfitIcon(selectedOutfit))
	local pageN = 1
	for i = 1, table.getn(icons) do
		if strlower(icons[i]) == current then
			pageN = math.floor((i - 1) / (ICON_COLS * ICON_ROWS)) + 1
			break
		end
	end
	picker.outfit = selectedOutfit
	picker.title:SetText("Choose an icon for \"" .. selectedOutfit .. "\"")
	P.IconPickerPage(pageN)
	picker:Show()
end
end -- do (icon picker: no locals at file level, it is at the 200 cap)

StaticPopupDialogs["DMORPHOCTO_DELETE_OUTFIT"] = {
	text = "Delete the outfit \"%s\"?",
	button1 = TEXT(YES),
	button2 = TEXT(NO),
	OnAccept = function()
		if pendingDelete == selectedOutfit then
			selectedOutfit = nil
		end
		SetStatus(M.DeleteOutfit(pendingDelete))
		pendingDelete = nil
	end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

-- Setup reminder (user, 21 Oct: "if someone has an outdated version or hasn't
-- run the DmorphHelper installer, a pop-up when logging in or reloading"): once
-- per login or /reload, a few seconds in, when VanillaHelpers isn't running or
-- DmorphHelper is missing or older than this DMorph's. "Don't remind me" holds
-- until DMorph comes with a newer DmorphHelper.
local SETUP_NAG_DELAY = 5
function P.SetupProblem()
	if not M.HasMorphAPI() then
		return "DMorph can't morph anything: VanillaHelpers isn't running.\n\n" .. M.MissingAPI()
	end
	local running, wanted = M.GetHelperVersion()
	if not running then
		return "DmorphHelper isn't running, so weapon glows, size, your real skin, face and hair, weather and "
			.. "keeping your own faction during race morphs don't work.\n\nClose the game, double-click "
			.. "\"Install DmorphHelper.bat\" in Interface\\AddOns\\DmorphOcto, then start the game from OctoLauncher."
	end
	if running < wanted then
		return "Your DmorphHelper is out of date: v" .. running .. " is running, this DMorph needs v" .. wanted
			.. ".\n\nClose the game, double-click \"Install DmorphHelper.bat\" in Interface\\AddOns\\DmorphOcto, "
			.. "then start the game from OctoLauncher."
	end
end

StaticPopupDialogs["DMORPHOCTO_SETUP"] = {
	text = "DMorph: %s",
	button1 = "OK",
	button2 = "Don't remind me",
	-- (No hideOnEscape: Escape would count as "Don't remind me".)
	OnCancel = function()
		local _, wanted = M.GetHelperVersion()
		DmorphOctoAccount.setupNagOff = wanted
	end,
	timeout = 0,
	whileDead = 1,
}

local setupNag = CreateFrame("Frame")
setupNag:RegisterEvent("PLAYER_ENTERING_WORLD")
setupNag:SetScript("OnEvent", function()
	this:UnregisterEvent("PLAYER_ENTERING_WORLD") -- once per login or /reload
	this.wait = SETUP_NAG_DELAY
end)
setupNag:SetScript("OnUpdate", function()
	if not this.wait then
		return
	end
	this.wait = this.wait - arg1
	if this.wait > 0 then
		return
	end
	this.wait = nil
	local _, wanted = M.GetHelperVersion()
	if DmorphOctoAccount and DmorphOctoAccount.setupNagOff == wanted and M.HasMorphAPI() then
		return
	end
	local problem = P.SetupProblem()
	if problem then
		StaticPopup_Show("DMORPHOCTO_SETUP", DmorphOcto_T(problem))
	end
end)

-- Weather tab ---------------------------------------------------------------------

-- A button per weather (M.WEATHERS): Clear skies on its own row, then light,
-- normal and heavy rain, snow and sandstorm, with a slider for the strength
-- of the one picked. Below, the time of day (M.TIMES and a slider).
local WEATHER_ROW_NAMES = { "Rain", "Snow", "Sandstorm" }

local function Highlight(button, on)
	if on then
		button:LockHighlight()
	else
		button:UnlockHighlight()
	end
end

local function RefreshWeather()
	local kind, intensity, serverKind, serverIntensity = M.GetWeather()
	for i = 1, table.getn(M.WEATHERS) do
		local w = M.WEATHERS[i]
		Highlight(ui.weatherButtons[w.key], kind == w.kind and (w.kind == 0 or math.abs(intensity - w.intensity) < 0.001))
	end
	local minutes, realMinutes = M.GetTime()
	for i = 1, table.getn(M.TIMES) do
		local t = M.TIMES[i]
		Highlight(ui.timeButtons[t.key], minutes == t.minutes)
	end
	ui.weatherSync = true
	ui.weatherSlider:SetValue(kind and kind > 0 and intensity or 0.55)
	ui.timeSlider:SetValue(minutes or realMinutes or 720)
	ui.weatherSync = nil
	local weather = "Weather: the server's"
	if kind then
		weather = "Weather: |cff33ff99" .. M.DescribeWeather(kind, intensity) .. "|r (yours)"
	end
	if serverKind then
		weather = weather .. "; the server's is " .. M.DescribeWeather(serverKind, serverIntensity)
	end
	local time = "Time: the real time"
	if minutes then
		time = "Time: |cff33ff99" .. M.DescribeTime(minutes) .. "|r (yours)"
	end
	if realMinutes then
		time = time .. "; the real time is " .. M.DescribeTime(realMinutes)
	end
	ui.weatherState:SetText(weather .. ".\n" .. time .. ".")
	if M.HasWeather() and M.HasTime() then
		ui.weatherMissing:Hide()
	else
		ui.weatherMissing:Show()
	end
end

-- A slider like the size slider; onStill runs once it stands still.
local function WeatherSlider(page, name, y, min, max, step, onChange, onStill)
	local slider = CreateFrame("Slider", name, page)
	slider:SetOrientation("HORIZONTAL")
	slider:SetWidth(PAGE_W - 130)
	slider:SetHeight(8)
	slider:SetPoint("TOPLEFT", page, "TOPLEFT", 110, y - 4)
	Flat(slider, C.field, C.line)
	slider:SetThumbTexture(WHITE)
	local thumb = slider:GetThumbTexture()
	if thumb then
		thumb:SetWidth(10)
		thumb:SetHeight(14)
		thumb:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end
	slider:SetMinMaxValues(min, max)
	slider:SetValueStep(step)
	slider.timer = NewTimer()
	slider:SetScript("OnValueChanged", function()
		local value = math.floor(this:GetValue() / step + 0.5) * step
		onChange(value)
		if ui.weatherSync then
			return
		end
		Debounce(this.timer, 0.3, function()
			onStill(value)
		end)
	end)
	slider:SetScript("OnLeave", HideTooltip)
	return slider
end

local function BuildWeatherPage(page)
	Label(page, "Weather and time", "GameFontNormal", 10, -12)
	Label(page, "Only on your screen; it stays on in every zone.", "GameFontDisableSmall", 136, -15)
	ui.weatherButtons = {}
	local function Pick()
		Morph(M.SetWeather, this.weatherKind, this.intensity)
	end
	for i = 1, table.getn(M.WEATHERS) do
		local w = M.WEATHERS[i]
		local x, y = 110, -36
		if w.kind > 0 then
			-- Light, normal, heavy in columns; one row per kind.
			x = 110 + math.mod(i - 2, 3) * 118
			y = -64 - (w.kind - 1) * 28
		end
		local button = Button(page, w.text, 112, x, y, Pick, "DmorphOctoWeather" .. w.key)
		button.weatherKind, button.intensity = w.kind, w.intensity
		ui.weatherButtons[w.key] = button
	end
	Label(page, "Sky", "GameFontHighlight", 14, -40)
	for i = 1, 3 do
		Label(page, WEATHER_ROW_NAMES[i], "GameFontHighlight", 14, -68 - (i - 1) * 28)
	end

	ui.weatherStrength = Label(page, "Strength", "GameFontHighlight", 14, -155, "DmorphOctoWeatherStrengthLabel")
	ui.weatherSlider = WeatherSlider(page, "DmorphOctoWeatherStrength", -154, 0.05, 1, 0.05, function(value)
		ui.weatherStrength:SetText("Strength " .. math.floor(value * 100 + 0.5) .. "%")
	end, function(value)
		local kind = M.GetWeather()
		if kind and kind > 0 then
			SetStatus(M.SetWeather(kind, value))
		else
			SetStatus(false, "Pick rain, snow or a sandstorm first; the slider sets how strong it is.")
			RefreshWeather()
		end
	end)
	ui.weatherSlider:SetScript("OnEnter", function()
		Tooltip(this, "Strength", "How strong the rain, snow or sandstorm you picked is.",
			"Its sound changes with it: light below 40%, heavy from 70%.")
	end)

	-- Time of day: the world's light, sky, sun and moon.
	Label(page, "Time of day", "GameFontHighlight", 14, -196)
	ui.timeButtons = {}
	for i = 1, table.getn(M.TIMES) do
		local t = M.TIMES[i]
		local button = Button(page, t.text, 84, 110 + (i - 1) * 88, -192, function()
			Morph(M.SetTime, this.minutes)
		end, "DmorphOctoTime" .. t.key)
		button.minutes = t.minutes
		ui.timeButtons[t.key] = button
	end
	ui.timeLabel = Label(page, "Time", "GameFontHighlight", 14, -227, "DmorphOctoTimeLabel")
	ui.timeSlider = WeatherSlider(page, "DmorphOctoTimeSlider", -226, 0, 1425, 15, function(value)
		ui.timeLabel:SetText("Time " .. M.DescribeTime(value))
	end, function(value)
		SetStatus(M.SetTime(value))
	end)
	ui.timeSlider:SetScript("OnEnter", function()
		Tooltip(this, "Time of day", "Drag to light the world as at that time: day, dusk, night.",
			"Your clock and everyone else keep the real time.")
	end)

	ui.weatherState = Label(page, "", "GameFontHighlightSmall", 10, -258, "DmorphOctoWeatherState")
	ui.weatherState:SetWidth(PAGE_W - 20)
	ui.weatherMissing = Label(page, "Weather and time need DmorphHelper v9 or newer: close the game and "
		.. "double-click \"Install DmorphHelper.bat\" in the DmorphOcto folder.", "GameFontRedSmall", 10, -290,
		"DmorphOctoWeatherMissing")
	ui.weatherMissing:SetWidth(PAGE_W - 20)
	Label(page, "Weather shows outdoors only. Stormy skies come with rain or snow where the zone has them.",
		"GameFontDisableSmall", 10, -322)

	Button(page, "Server's weather", 140, 8, -352, function()
		Morph(M.SetWeather, nil)
	end, "DmorphOctoWeatherServer")
	Button(page, "Real time", 100, 152, -352, function()
		Morph(M.SetTime, nil)
	end, "DmorphOctoTimeReal")
	Label(page, ".weather rain heavy and .time 22:00 in chat.", "GameFontDisableSmall", 258, -357)
end

-- PvP tab (3.3.0, PvP.lua) -----------------------------------------------------------------

-- The rule list on the left, the picked rule's settings on the right. Rules wear gear on
-- other players (enemies too) while a spell is on cooldown, an aura is on them, or after a cast.
function P.PvPRule()
	return P.pvpPick and M.PvP.GetRules()[P.pvpPick]
end

-- Where a rule index sits in a page's list (P.pvpMap / P.funMap: list position -> rule index).
function P.MapPosition(map, index)
	for k = 1, table.getn(map or {}) do
		if map[k] == index then
			return k
		end
	end
end

-- The next entry after `current` in a list of { key, text } (or plain strings), wrapping round.
function P.Cycle(list, current, field)
	local n = table.getn(list)
	for i = 1, n do
		local entry = list[i]
		local key = type(entry) == "table" and entry[field or "key"] or entry
		if key == current then
			return list[math.mod(i, n) + 1]
		end
	end
	return list[1]
end

-- Rule cards (user, 14 Dec 2026: "it shows me this name the spell and rule and the model in a box i can
-- choose a diff model easy make this box bigger"): who + on/off, when, and the look as a button that
-- opens the look menu for that rule. Four cards, the mouse wheel scrolls.
P.CARD_H = 63
-- opts: map() -> rule indexes in order, pick() -> the picked rule index, choose(index),
-- look(anchor, index), lines(rule) -> who, when, look.
function P.CardList(page, key, x, y, width, count, opts)
	local list = { cards = {}, offset = 0, count = count }
	local function Wheel()
		list.Scroll(arg1 > 0 and -1 or 1)
	end
	local well = CreateFrame("Frame", "DmorphOcto" .. key .. "Cards", page)
	well:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
	well:SetWidth(width)
	well:SetHeight(count * (P.CARD_H + 4) + 4)
	Flat(well, C.field, C.line)
	well:EnableMouseWheel(true)
	well:SetScript("OnMouseWheel", Wheel)
	for i = 1, count do
		local card = CreateFrame("Button", "DmorphOcto" .. key .. "Card" .. i, well)
		card:SetPoint("TOPLEFT", well, "TOPLEFT", 4, -4 - (i - 1) * (P.CARD_H + 4))
		card:SetWidth(width - 8)
		card:SetHeight(P.CARD_H)
		Flat(card, C.card, C.line)
		card:EnableMouseWheel(true)
		card:SetScript("OnMouseWheel", Wheel)
		card:SetScript("OnClick", function()
			opts.choose(this.ruleIndex)
		end)
		card.who = Label(card, "", "GameFontNormal", 6, -5)
		card.who:SetWidth(width - 50)
		card.who:SetHeight(14)
		card.who:SetJustifyH("LEFT")
		card.state = Label(card, "", "GameFontNormalSmall", width - 38, -6)
		card.when = Label(card, "", "GameFontNormalSmall", 6, -22)
		card.when:SetWidth(width - 20)
		card.when:SetHeight(12)
		card.when:SetJustifyH("LEFT")
		card.look = Button(card, "", width - 20, 6, -37, function()
			opts.look(this, this:GetParent().ruleIndex)
		end, "DmorphOcto" .. key .. "Card" .. i .. "Look")
		card.look:SetHeight(20)
		card.look:SetScript("OnEnter", function()
			Tooltip(this, "Change the look", "Click to pick another look for this rule.")
		end)
		card.look:SetScript("OnLeave", HideTooltip)
		card:Hide()
		list.cards[i] = card
	end
	list.more = Label(well, "", "GameFontDisableSmall", width - 60, -(count * (P.CARD_H + 4)) - 6)

	function list.Refresh()
		local map, rules = opts.map(), M.PvP.GetRules()
		local n = table.getn(map)
		if list.offset > n - count then
			list.offset = math.max(0, n - count)
		end
		for i = 1, count do
			local card, index = list.cards[i], map[list.offset + i]
			local rule = index and rules[index]
			if rule then
				card.ruleIndex = index
				local who, when, look = opts.lines(rule)
				card.who:SetText(who)
				card.when:SetText(when)
				card.look:SetText(look)
				card.state:SetText(rule.on and "on" or "off")
				local picked = index == opts.pick()
				local col = picked and C.gold or C.line
				card:SetBackdropBorderColor(col[1], col[2], col[3], 1)
				if rule.on then
					card.who:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
					card.state:SetTextColor(0.4, 1, 0.4)
				else
					card.who:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
					card.state:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
				end
				card:Show()
			else
				card.ruleIndex = nil
				card:Hide()
			end
		end
		list.more:SetText(n > count and ((list.offset + 1) .. "-" .. math.min(n, list.offset + count) .. " of " .. n) or "")
	end

	function list.Scroll(step)
		list.offset = math.max(0, list.offset + step)
		list.Refresh()
	end

	-- Scrolls a rule's card into view.
	function list.ShowIndex(index)
		local pos = P.MapPosition(opts.map(), index)
		if pos then
			if pos <= list.offset then
				list.offset = pos - 1
			elseif pos > list.offset + count then
				list.offset = pos - count
			end
		end
		list.Refresh()
	end
	return list
end

-- What a PvP card says: "Goober Paladin", "Divine Shield, on cooldown", "Violet dildo".
function P.PvPCardLines(rule)
	local PV = M.PvP
	local when
	if rule.when == "always" then
		when = "Always"
	else
		local how = rule.when == "aura" and "while up" or rule.when == "cast" and "after the cast" or "on cooldown"
		when = (rule.spell or "No spell yet") .. ", " .. how
	end
	if rule.fun then
		local mount = rule.mount and (M.GetDisplayName(rule.mount) or ("mount " .. rule.mount))
		when = mount and ("Riding " .. mount) or "Always on"
	end
	local look = PV.LookName(rule)
	if look then
		local _, _, short = strfind(look, "^(.- dildo), ")
		look = short or look
	end
	return PV.WhoText(rule), when, look or (rule.fun and "Their own look" or "Their own gear")
end

-- The PvP page (user, 14 Dec 2026: "clear and easy ... the best ever"): the rule as a sentence on
-- top, Class / Who / Spell as drop-downs (a class's spells under it), When, players by name (kept
-- in the rule), one-click looks, and colour + size for the dildo. Rules name themselves.
P.PVP_CLASS_COORDS = {
	WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 }, ROGUE = { 0.5, 0.75, 0, 0.25 },
	DRUID = { 0.75, 1, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.5, 0.25, 0.5 },
	PRIEST = { 0.5, 0.75, 0.25, 0.5 }, WARLOCK = { 0.75, 1, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
}

-- "5 min", "30 s", "1 h".
function P.PvPTime(seconds)
	if not seconds or seconds <= 0 then
		return nil
	elseif seconds >= 3600 then
		return (seconds / 3600) .. " h"
	elseif seconds >= 60 then
		return math.floor(seconds / 60 + 0.5) .. " min"
	end
	return seconds .. " s"
end

function P.RefreshPvP()
	local PV = M.PvP
	local rules = PV.GetRules()
	P.pvpMap = PV.RuleIndexes(false)
	if P.pvpPick and (not rules[P.pvpPick] or rules[P.pvpPick].fun) then
		P.pvpPick = nil
	end
	-- Open on the first rule (user, 14 Dec: an empty editor looked like "nothing is there at all").
	if not P.pvpPick and P.pvpMap[1] then
		P.pvpPick = P.pvpMap[1]
	end
	ui.pvpList.ShowIndex(P.pvpPick)
	ui.pvpOn:SetText(PV.IsOn() and "PvP morphs: on" or "PvP morphs: off")
	Highlight(ui.pvpOn, PV.IsOn())
	local ok, problem = PV.CanRun()
	local rule = P.PvPRule()
	for i = 1, table.getn(ui.pvpEdit) do
		SetEnabled(ui.pvpEdit[i], rule ~= nil)
	end
	if not rule then
		ui.pvpSummary:SetText("No rule yet: press New.")
		rule = {}
	else
		ui.pvpSummary:SetText(PV.WhoText(rule) .. " = " .. (PV.LookName(rule) or "their own gear") .. " "
			.. PV.WhenText(rule) .. (rule.on and "" or "  (off)"))
	end
	ui.pvpProblem:SetText(ok and "" or problem)
	-- Class / who / spell.
	ui.pvpClass:SetText(rule.class and PV.ClassText(rule.class) or "Any class")
	local c = rule.class and P.PVP_CLASS_COORDS[rule.class]
	if c then
		ui.pvpClass.icon:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
		ui.pvpClass.icon:SetTexCoord(c[1], c[2], c[3], c[4])
	else
		ui.pvpClass.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		ui.pvpClass.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	for i = 1, table.getn(PV.WHO) do
		if PV.WHO[i].key == rule.who then
			ui.pvpWho:SetText(PV.WHO[i].text)
		end
	end
	local spellText = rule.spell or "Pick a spell ..."
	if rule.when == "always" then
		spellText = "No spell (Always)"
	end
	ui.pvpSpell:SetText(spellText)
	SetEnabled(ui.pvpSpell, P.pvpPick ~= nil and rule.when ~= "always")
	for i = 1, table.getn(ui.pvpWhenButtons) do
		Highlight(ui.pvpWhenButtons[i], ui.pvpWhenButtons[i].key == rule.when)
	end
	-- Names (a rule with names counts only them).
	local players = rule.players or {}
	local n = table.getn(players)
	for i = 1, 4 do
		local chip = ui.pvpChips[i]
		if i <= n then
			chip.index = i
			chip:SetText((i == 4 and n > 4) and ("+" .. (n - 3) .. " more") or players[i])
			chip:Show()
		else
			chip:Hide()
		end
	end
	ui.pvpNoNames:SetText(n == 0 and "No names: every player who fits counts." or "")
	-- Looks: the one-click row, then colour + size for the dildo.
	local _, nSize, nColour = PV.NoveltyParts(rule.display)
	for k = 1, table.getn(ui.pvpQuick) do
		local quick = PV.QUICK[k]
		local on = false
		if quick then
			if quick[2] == "Dildo" then
				on = nSize ~= nil
			else
				on = rule.lookName == quick[3] or (rule.display and PV.LookName(rule) == quick[3])
			end
		end
		Highlight(ui.pvpQuick[k], on)
	end
	for i = 1, 16 do
		local swatch = ui.pvpSwatches[i]
		if nSize then
			swatch:Show()
			Highlight(swatch, i == nColour)
			swatch:SetBackdropBorderColor(i == nColour and 1 or C.line[1], i == nColour and 1 or C.line[2], i == nColour and 1 or C.line[3], 1)
		else
			swatch:Hide()
		end
	end
	for i = 1, 3 do
		if nSize then
			ui.pvpSizes[i]:Show()
			Highlight(ui.pvpSizes[i], i == nSize)
		else
			ui.pvpSizes[i]:Hide()
		end
	end
	ui.pvpLook:SetText(PV.LookName(rule) and ("Look: " .. PV.LookName(rule)) or "All looks ...")
	ui.pvpRuleOn:SetText(rule.on and "Rule on" or "Rule off")
	Highlight(ui.pvpRuleOn, rule.on)
	-- Preview: a model rule shows the model, a gear rule your character wearing it.
	local title = rule.name or "No rule"
	if rule.display then
		ui.pvpBox:Hide()
		ui.pvpModelBox:Show()
		P.BoxShowModel(ui.pvpModelBox, rule.display, title, C.gold, PV.LookName(rule))
	else
		ui.pvpModelBox:Hide()
		ui.pvpBox:Show()
		local items = {}
		for _, id in pairs(PV.RuleItems(rule)) do
			table.insert(items, id)
		end
		P.BoxShowItems(ui.pvpBox, items, title, C.gold, PV.LookName(rule) or "Their own gear")
	end
end

-- Class drop-down: any class, then the nine.
function P.PvPClassMenu(anchor)
	local PV, rule = M.PvP, P.PvPRule()
	if not rule then
		return
	end
	local options = { { text = "Any class", checked = rule.class == nil, class = "ANY" } }
	for i = 1, table.getn(PV.CLASSES) do
		table.insert(options, { text = PV.ClassText(PV.CLASSES[i]), checked = rule.class == PV.CLASSES[i], class = PV.CLASSES[i] })
	end
	OpenMenu(anchor, options, function(option)
		PV.SetClass(P.pvpPick, option.class ~= "ANY" and option.class or nil)
		P.RefreshPvP()
	end)
end

-- Spell drop-down: the class's spells with their cooldowns, then "Type another spell".
function P.PvPSpellMenu(anchor)
	local PV, rule = M.PvP, P.PvPRule()
	if not rule then
		return
	end
	local options = {}
	local spells = rule.class and PV.CLASS_SPELLS[rule.class]
	if spells then
		table.insert(options, { text = PV.ClassText(rule.class) .. " spells", header = true })
		for i = 1, table.getn(spells) do
			local s = spells[i]
			local info = s[3] == "aura" and "while up" or P.PvPTime(s[2])
			table.insert(options, { text = s[1] .. (info and ("  (" .. info .. ")") or ""), spell = s,
				checked = strlower(rule.spell or "") == strlower(s[1]) })
		end
	else
		table.insert(options, { text = "Pick a class to see its spells", header = true })
	end
	table.insert(options, { text = "Type another spell ...", typed = true })
	OpenMenu(anchor, options, function(option)
		if option.typed then
			ui.pvpSpellBox:SetText(rule.spell or "")
			ui.pvpSpellBox:Show()
			ui.pvpSpellBox:SetFocus()
			return
		end
		SetStatus(PV.SetSpell(P.pvpPick, option.spell[1], option.spell[2], option.spell[3]))
		P.RefreshPvP()
	end)
end

function P.PvPWhoMenu(anchor)
	local PV, rule = M.PvP, P.PvPRule()
	if not rule then
		return
	end
	local options = {}
	for i = 1, table.getn(PV.WHO) do
		table.insert(options, { text = PV.WHO[i].text, key = PV.WHO[i].key, checked = rule.who == PV.WHO[i].key })
	end
	OpenMenu(anchor, options, function(option)
		PV.SetWho(P.pvpPick, option.key)
		PV.AutoName(rule)
		P.RefreshPvP()
	end)
end

-- The Look menu: groups first (your look, outfits, the PvP pack's groups), then a group's entries.
function P.OpenLooks(anchor, index, refresh)
	P.lookPick, P.lookRefresh = index, refresh
	P.PvPLookMenu(anchor)
end

-- Shared by the PvP and Fun pages: P.lookPick is the rule, P.lookRefresh redraws the page.
function P.PvPLookMenu(anchor, group)
	local PV = M.PvP
	local rule = PV.GetRules()[P.lookPick or 0]
	if not rule then
		return
	end
	local options = {}
	if not group then
		table.insert(options, { text = "Their own gear", checked = not rule.outfit and not rule.display
			and not next(rule.items or {}), key = "own" })
		table.insert(options, { text = "My current look", key = "mine" })
		if table.getn(M.GetOutfitNames()) > 0 then
			table.insert(options, { text = "My outfits ...", checked = rule.outfit ~= nil, key = "outfits" })
		end
		for g = 1, table.getn(PV.PACK) do
			table.insert(options, { text = PV.PACK[g].group .. " ...", key = g })
		end
	elseif group == "outfits" then
		local names = M.GetOutfitNames()
		for i = 1, math.min(table.getn(names), 19) do
			table.insert(options, { text = names[i], checked = rule.outfit == names[i], outfit = names[i] })
		end
	else
		local list = PV.PACK[group].sets or PV.PACK[group].models
		for i = 1, table.getn(list) do
			local model = PV.PACK[group].models and list[i][2]
			table.insert(options, { text = list[i][1], g = group, i = i, checked = model and rule.display == model })
		end
	end
	OpenMenu(anchor, options, function(option)
		if option.key == "own" then
			rule.outfit, rule.display, rule.items, rule.lookName, rule.note = nil, nil, {}, nil, nil
			PV.AutoName(rule)
		elseif option.key == "mine" then
			SetStatus((rule.fun and PV.UseMe or PV.UseCurrentLook)(P.lookPick))
		elseif option.key then
			return P.PvPLookMenu(anchor, option.key)
		elseif option.outfit then
			rule.outfit, rule.display, rule.lookName = option.outfit, nil, nil
			PV.AutoName(rule)
		else
			SetStatus(PV.UsePack(P.lookPick, option.g, option.i))
		end
		P.lookRefresh()
	end)
end

function P.PvPAddName(name)
	SetStatus(M.PvP.AddPlayer(P.pvpPick, name))
	ui.pvpNameBox:SetText("")
	ui.pvpNameBox:ClearFocus()
	P.RefreshPvP()
end

function P.BuildPvPPage(page)
	local PV = M.PvP
	Label(page, "PvP morphs", "GameFontNormal", 10, -12)
	Label(page, "Turn other players, enemies too, into a look. Only on your screen.", "GameFontDisableSmall", 96, -15)
	ui.pvpOn = Button(page, "PvP morphs: on", 120, PAGE_W - 128, -8, function()
		PV.SetOn(not PV.IsOn())
		P.RefreshPvP()
	end, "DmorphOctoPvPOn")

	ui.pvpList = P.CardList(page, "PvP", 8, -40, 152, 4, {
		map = function() return P.pvpMap or {} end,
		pick = function() return P.pvpPick end,
		choose = function(index)
			P.pvpPick = index
			P.RefreshPvP()
		end,
		look = function(anchor, index)
			P.pvpPick = index
			P.RefreshPvP()
			P.OpenLooks(anchor, index, P.RefreshPvP)
		end,
		lines = P.PvPCardLines,
	})
	Button(page, "New", 46, 8, -318, function()
		P.pvpPick = PV.NewRule()
		P.RefreshPvP()
		SetStatus(true, "New rule: pick a class, a spell and a look.")
	end, "DmorphOctoPvPNew")
	Button(page, "Delete", 50, 56, -318, function()
		if not P.pvpPick then
			return SetStatus(false, "Pick a rule first.")
		end
		PV.DeleteRule(P.pvpPick)
		P.pvpPick = nil
		P.RefreshPvP()
	end, "DmorphOctoPvPDelete")
	Button(page, "Presets", 50, 108, -318, function()
		local added = PV.AddPresets()
		P.RefreshPvP()
		SetStatus(true, added > 0 and ("Added " .. added .. " preset rule(s).") or "The presets are already in your list.")
	end, "DmorphOctoPvPPresets")

	local x0, fx = 168, 208
	ui.pvpEdit = {}
	local function Edit(widget)
		table.insert(ui.pvpEdit, widget)
		return widget
	end

	-- The rule, as a sentence.
	ui.pvpSummary = Label(page, "", "GameFontNormalSmall", x0, -40, "DmorphOctoPvPSummary")
	ui.pvpSummary:SetWidth(268)
	ui.pvpSummary:SetHeight(26)
	ui.pvpSummary:SetJustifyV("TOP")
	ui.pvpSummary:SetTextColor(C.gold[1], C.gold[2], C.gold[3])

	-- Class + who, spell, when.
	Label(page, "Class", "GameFontNormalSmall", x0, -76)
	ui.pvpClass = Edit(Button(page, "", 108, fx, -72, function()
		P.PvPClassMenu(this)
	end, "DmorphOctoPvPClass"))
	ui.pvpClass.icon = ui.pvpClass:CreateTexture(nil, "OVERLAY")
	ui.pvpClass.icon:SetWidth(16)
	ui.pvpClass.icon:SetHeight(16)
	ui.pvpClass.icon:SetPoint("LEFT", ui.pvpClass, "LEFT", 4, 0)
	ui.pvpClass.label:ClearAllPoints()
	ui.pvpClass.label:SetPoint("LEFT", ui.pvpClass, "LEFT", 22, 0)
	ui.pvpClass.label:SetPoint("RIGHT", ui.pvpClass, "RIGHT", -3, 0)
	ui.pvpWho = Edit(Button(page, "", 112, fx + 116, -72, function()
		P.PvPWhoMenu(this)
	end, "DmorphOctoPvPWho"))
	Label(page, "Spell", "GameFontNormalSmall", x0, -102)
	ui.pvpSpell = Edit(Button(page, "", 228, fx, -98, function()
		P.PvPSpellMenu(this)
	end, "DmorphOctoPvPSpell"))
	-- "Type another spell" opens this box over the drop-down.
	ui.pvpSpellBox = EditBox(page, "DmorphOctoPvPSpellBox", 228, fx, -99, 40)
	ui.pvpSpellBox:SetFrameLevel(ui.pvpSpell:GetFrameLevel() + 3)
	ui.pvpSpellBox:Hide()
	ui.pvpSpellBox:SetScript("OnEnterPressed", function()
		this:Hide()
		SetStatus(PV.SetSpell(P.pvpPick, this:GetText()))
		P.RefreshPvP()
	end)
	ui.pvpSpellBox:SetScript("OnEscapePressed", function()
		this:Hide()
	end)
	Label(page, "When", "GameFontNormalSmall", x0, -128)
	ui.pvpWhenButtons = {}
	local whenText = { "On cooldown", "While up", "Always" }
	for i = 1, 3 do
		local when = PV.WHEN[i]
		local button = Edit(Button(page, whenText[i], i == 1 and 84 or 70, fx + (i == 1 and 0 or (i - 1) * 74 + 14), -124, function()
			SetStatus(PV.SetWhen(P.pvpPick, this.key))
			P.RefreshPvP()
		end, "DmorphOctoPvPWhen" .. when.key))
		button.key, button.when = when.key, i
		button:SetScript("OnEnter", function()
			Tooltip(this, this:GetText(), PV.WHEN[this.when].info)
		end)
		button:SetScript("OnLeave", HideTooltip)
		table.insert(ui.pvpWhenButtons, button)
	end

	-- Players by name.
	Label(page, "Names", "GameFontNormalSmall", x0, -154)
	ui.pvpNameBox = EditBox(page, "DmorphOctoPvPNameBox", 98, fx, -150, 12)
	ui.pvpNameBox:SetScript("OnEnterPressed", function()
		P.PvPAddName(this:GetText())
	end)
	Edit(Button(page, "Add", 40, fx + 102, -150, function()
		P.PvPAddName(ui.pvpNameBox:GetText())
	end, "DmorphOctoPvPAddName"))
	Edit(Button(page, "Add target", 82, fx + 146, -150, function()
		if not UnitIsPlayer("target") or UnitIsUnit("target", "player") then
			return SetStatus(false, "Target another player first.")
		end
		P.PvPAddName(UnitName("target"))
	end, "DmorphOctoPvPAddTarget"))
	ui.pvpChips = {}
	for i = 1, 4 do
		local chip = Button(page, "", 64, x0 + (i - 1) * 68, -175, function()
			SetStatus(PV.RemovePlayer(P.pvpPick, this.index))
			P.RefreshPvP()
		end, "DmorphOctoPvPChip" .. i)
		chip:SetHeight(18)
		chip:SetScript("OnEnter", function()
			Tooltip(this, "Click to take them off", "The rule then counts the rest of its list.")
		end)
		chip:SetScript("OnLeave", HideTooltip)
		chip:Hide()
		table.insert(ui.pvpChips, chip)
	end
	ui.pvpNoNames = Label(page, "", "GameFontDisableSmall", x0, -179)

	-- Looks: one click, then colour + size for the dildo.
	Label(page, "Turn into", "GameFontNormalSmall", x0, -202)
	ui.pvpQuick = {}
	for k = 1, 8 do
		local col, row = math.mod(k - 1, 4), math.floor((k - 1) / 4)
		local quick = PV.QUICK[k]
		local button = Edit(Button(page, quick and quick[1] or "More ...", 65, x0 + col * 67.7, -216 - row * 24, function()
			if not this.k then
				return P.OpenLooks(this, P.pvpPick, P.RefreshPvP)
			end
			SetStatus(PV.UseQuick(P.pvpPick, this.k))
			P.RefreshPvP()
		end, "DmorphOctoPvPQuick" .. k))
		button.k = quick and k or nil
		table.insert(ui.pvpQuick, button)
	end
	ui.pvpSwatches = {}
	for i = 1, 16 do
		local colour = PV.NOVELTY.colours[i]
		local swatch = Button(page, "", 15, x0 + (i - 1) * 16.8, -268, function()
			SetStatus(PV.SetNovelty(P.pvpPick, nil, nil, this.colour))
			P.RefreshPvP()
		end, "DmorphOctoPvPSwatch" .. i)
		swatch:SetHeight(15)
		swatch.colour = i
		swatch.fill = swatch:CreateTexture(nil, "OVERLAY")
		swatch.fill:SetTexture(1, 1, 1)
		swatch.fill:SetVertexColor(colour[2], colour[3], colour[4])
		swatch.fill:SetPoint("TOPLEFT", swatch, "TOPLEFT", 2, -2)
		swatch.fill:SetPoint("BOTTOMRIGHT", swatch, "BOTTOMRIGHT", -2, 2)
		swatch:SetScript("OnEnter", function()
			Tooltip(this, PV.NOVELTY.colours[this.colour][1])
		end)
		swatch:SetScript("OnLeave", HideTooltip)
		table.insert(ui.pvpSwatches, swatch)
	end
	ui.pvpSizes = {}
	for i = 1, 3 do
		local size = Button(page, PV.NOVELTY.sizes[i] .. " size", 87, x0 + (i - 1) * 90.5, -288, function()
			SetStatus(PV.SetNovelty(P.pvpPick, nil, this.size, nil))
			P.RefreshPvP()
		end, "DmorphOctoPvPSize" .. i)
		size.size = i
		table.insert(ui.pvpSizes, size)
	end
	ui.pvpProblem = Label(page, "", "GameFontRedSmall", x0, -314, "DmorphOctoPvPProblem")
	ui.pvpProblem:SetWidth(268)

	-- The whole menu, test, on/off.
	ui.pvpLook = Edit(Button(page, "", 172, x0, -332, function()
		P.OpenLooks(this, P.pvpPick, P.RefreshPvP)
	end, "DmorphOctoPvPLook"))
	ui.pvpLook:SetScript("OnEnter", function()
		Tooltip(this, "All looks", "Tier sets, small models, the dildo, your outfits or your current look.")
	end)
	ui.pvpLook:SetScript("OnLeave", HideTooltip)
	Edit(Button(page, "Test (10 s)", 92, x0 + 176, -332, function()
		SetStatus(PV.TestOnTarget(P.pvpPick))
	end, "DmorphOctoPvPTest"))
	ui.pvpRuleOn = Edit(Button(page, "Rule on", 268, x0, -358, function()
		local rule = P.PvPRule()
		rule.on = not rule.on
		P.RefreshPvP()
	end, "DmorphOctoPvPRuleOn"))

	local function Step(step)
		local n = table.getn(P.pvpMap)
		if n == 0 then
			return SetStatus(false, "No rules yet: press New.")
		end
		local pos = P.StepPosition(P.MapPosition(P.pvpMap, P.pvpPick), step, n)
		P.pvpPick = P.pvpMap[pos]
		P.RefreshPvP()
	end
	ui.pvpBox = P.NewBox(page, "PvP", "dress", -40, 18, "Look", Step)
	ui.pvpModelBox = P.NewBox(page, "PvPModel", "model", -40, 18, "Look", Step)
	ui.pvpModelBox:Hide()
end

-- The Fun page (user, 14 Dec 2026: "change our whole raid to a model or of me or a dildo or anything
-- i choose, can change friends mounts"): always-on rules for your group, names or everyone, with a
-- look and a mount skin. Same engine as PvP morphs, own switch.
P.FUN_WHO = { { "group", "My group" }, { "friend", "Friendly" }, { "any", "Everyone" } }
-- One-click looks: "me", then PV.QUICK entries by index, then More.
P.FUN_QUICK = { "me", 1, 2, 3, 4, 5, 6 }

function P.FunRule()
	return P.funPick and M.PvP.GetRules()[P.funPick]
end

function P.RefreshFun()
	local PV = M.PvP
	local rules = PV.GetRules()
	P.funMap = PV.RuleIndexes(true)
	if P.funPick and (not rules[P.funPick] or not rules[P.funPick].fun) then
		P.funPick = nil
	end
	if not P.funPick and P.funMap[1] then
		P.funPick = P.funMap[1]
	end
	ui.funList.ShowIndex(P.funPick)
	ui.funOn:SetText(PV.IsFunOn() and "Fun: on" or "Fun: off")
	Highlight(ui.funOn, PV.IsFunOn())
	local ok, problem = PV.CanRun()
	ui.funProblem:SetText(ok and "" or problem)
	local rule = P.FunRule()
	for i = 1, table.getn(ui.funEdit) do
		SetEnabled(ui.funEdit[i], rule ~= nil)
	end
	if not rule then
		ui.funSummary:SetText("Press New: then pick who, and what they turn into.")
		rule = {}
	else
		ui.funSummary:SetText((rule.name or "?") .. (rule.on and "" or "  (off)"))
	end
	for i = 1, table.getn(ui.funWho) do
		local hasNames = rule.players and table.getn(rule.players) > 0
		Highlight(ui.funWho[i], not hasNames and rule.who == ui.funWho[i].key)
	end
	local players = rule.players or {}
	local n = table.getn(players)
	for i = 1, 4 do
		local chip = ui.funChips[i]
		if i <= n then
			chip.index = i
			chip:SetText((i == 4 and n > 4) and ("+" .. (n - 3) .. " more") or players[i])
			chip:Show()
		else
			chip:Hide()
		end
	end
	ui.funNoNames:SetText(n == 0 and "Or add names: then only they change." or "")
	local _, nSize, nColour = PV.NoveltyParts(rule.display)
	for k = 1, table.getn(ui.funQuick) do
		local key, on = ui.funQuick[k].k, false
		if key == "me" then
			on = rule.lookName == "me"
		elseif key == 1 then
			on = nSize ~= nil
		elseif key then
			on = rule.display ~= nil and PV.LookName(rule) == PV.QUICK[key][3]
		end
		Highlight(ui.funQuick[k], on)
	end
	for i = 1, 16 do
		local swatch = ui.funSwatches[i]
		if nSize then
			swatch:Show()
			swatch:SetBackdropBorderColor(i == nColour and 1 or C.line[1], i == nColour and 1 or C.line[2], i == nColour and 1 or C.line[3], 1)
		else
			swatch:Hide()
		end
	end
	for i = 1, 3 do
		if nSize then
			ui.funSizes[i]:Show()
			Highlight(ui.funSizes[i], i == nSize)
		else
			ui.funSizes[i]:Hide()
		end
	end
	ui.funLook:SetText(PV.LookName(rule) and ("Look: " .. PV.LookName(rule)) or "All looks ...")
	ui.funMount:SetText(rule.mount and ("Mount: " .. (M.GetDisplayName(rule.mount) or rule.mount)) or "Mount: their own")
	ui.funRuleOn:SetText(rule.on and "Rule on" or "Rule off")
	Highlight(ui.funRuleOn, rule.on)
	local title = rule.name or "No rule"
	if rule.display then
		ui.funBox:Hide()
		ui.funModelBox:Show()
		P.BoxShowModel(ui.funModelBox, rule.display, title, C.gold, PV.LookName(rule))
	else
		ui.funModelBox:Hide()
		ui.funBox:Show()
		local items = {}
		for _, id in pairs(PV.RuleItems(rule)) do
			table.insert(items, id)
		end
		P.BoxShowItems(ui.funBox, items, title, C.gold, PV.LookName(rule) or "Their own look")
	end
end

-- Mount menu: their own, your mount skin, your starred mounts, then search.
function P.FunMountMenu(anchor, matches)
	local PV, rule = M.PvP, P.FunRule()
	if not rule then
		return
	end
	local options = {}
	if matches then
		for k = 1, table.getn(matches) do
			table.insert(options, { text = matches[k][2], mount = matches[k][1], checked = rule.mount == matches[k][1] })
		end
	else
		table.insert(options, { text = "Their own mount", own = true, checked = rule.mount == nil })
		local mine = M.GetMountSkin()
		if mine then
			table.insert(options, { text = "My mount skin: " .. (M.GetDisplayName(mine) or mine), mount = mine, checked = rule.mount == mine })
		end
		local favourites = M.GetFavourites()
		for i = 1, table.getn(favourites) do
			if favourites[i].mount and table.getn(options) < 16 then
				local id = favourites[i].id
				table.insert(options, { text = M.GetDisplayName(id) or ("Mount " .. id), mount = id, checked = rule.mount == id })
			end
		end
		table.insert(options, { text = "Search all mounts ...", search = true })
	end
	OpenMenu(anchor, options, function(option)
		if option.search then
			ui.funMountBox:Show()
			ui.funMountBox:SetFocus()
			return
		end
		SetStatus(PV.SetMount(P.funPick, option.mount))
		P.RefreshFun()
	end)
end

-- The mount search: up to 18 mount models whose name has the text.
function P.FunMountSearch(text)
	local catalog = M.GetCreatureCatalog()
	local result, count = M.FilterCatalog(catalog, text or "", { tag = "mount" })
	if count == 0 then
		return SetStatus(false, "No mount models called \"" .. (text or "") .. "\".")
	end
	local matches = {}
	for k = 1, math.min(count, 18) do
		local i = result[k]
		table.insert(matches, { catalog.ids[i], catalog.names[i] })
	end
	P.FunMountMenu(ui.funMount, matches)
end

function P.FunAddName(name)
	SetStatus(M.PvP.AddPlayer(P.funPick, name))
	ui.funNameBox:SetText("")
	ui.funNameBox:ClearFocus()
	P.RefreshFun()
end

function P.BuildFunPage(page)
	local PV = M.PvP
	Label(page, "Fun", "GameFontNormal", 10, -12)
	Label(page, "Turn your group, friends or anyone into a look, give them mounts. Only on your screen.", "GameFontDisableSmall", 44, -15)
	ui.funOn = Button(page, "Fun: on", 120, PAGE_W - 128, -8, function()
		PV.SetFunOn(not PV.IsFunOn())
		P.RefreshFun()
	end, "DmorphOctoFunOn")

	ui.funList = P.CardList(page, "Fun", 8, -40, 152, 4, {
		map = function() return P.funMap or {} end,
		pick = function() return P.funPick end,
		choose = function(index)
			P.funPick = index
			P.RefreshFun()
		end,
		look = function(anchor, index)
			P.funPick = index
			P.RefreshFun()
			P.OpenLooks(anchor, index, P.RefreshFun)
		end,
		lines = P.PvPCardLines,
	})
	Button(page, "New", 72, 8, -318, function()
		P.funPick = PV.NewFunRule()
		P.RefreshFun()
		SetStatus(true, "New: your whole group. Now pick what they turn into.")
	end, "DmorphOctoFunNew")
	Button(page, "Delete", 74, 84, -318, function()
		if not P.funPick then
			return SetStatus(false, "Pick one first.")
		end
		PV.DeleteRule(P.funPick)
		P.funPick = nil
		P.RefreshFun()
	end, "DmorphOctoFunDelete")

	local x0, fx = 168, 208
	ui.funEdit = {}
	local function Edit(widget)
		table.insert(ui.funEdit, widget)
		return widget
	end
	ui.funSummary = Label(page, "", "GameFontNormalSmall", x0, -40, "DmorphOctoFunSummary")
	ui.funSummary:SetWidth(268)
	ui.funSummary:SetHeight(26)
	ui.funSummary:SetJustifyV("TOP")
	ui.funSummary:SetTextColor(C.gold[1], C.gold[2], C.gold[3])

	-- Who.
	Label(page, "Who", "GameFontNormalSmall", x0, -76)
	ui.funWho = {}
	for i = 1, 3 do
		local button = Edit(Button(page, P.FUN_WHO[i][2], 74, fx + (i - 1) * 77, -72, function()
			local rule = P.FunRule()
			rule.players = nil
			PV.SetWho(P.funPick, this.key)
			PV.AutoName(rule)
			P.RefreshFun()
		end, "DmorphOctoFunWho" .. P.FUN_WHO[i][1]))
		button.key = P.FUN_WHO[i][1]
		table.insert(ui.funWho, button)
	end
	Label(page, "Names", "GameFontNormalSmall", x0, -102)
	ui.funNameBox = EditBox(page, "DmorphOctoFunNameBox", 98, fx, -98, 12)
	ui.funNameBox:SetScript("OnEnterPressed", function()
		P.FunAddName(this:GetText())
	end)
	Edit(Button(page, "Add", 40, fx + 102, -98, function()
		P.FunAddName(ui.funNameBox:GetText())
	end, "DmorphOctoFunAddName"))
	Edit(Button(page, "Add target", 82, fx + 146, -98, function()
		if not UnitIsPlayer("target") or UnitIsUnit("target", "player") then
			return SetStatus(false, "Target another player first.")
		end
		P.FunAddName(UnitName("target"))
	end, "DmorphOctoFunAddTarget"))
	ui.funChips = {}
	for i = 1, 4 do
		local chip = Button(page, "", 64, x0 + (i - 1) * 68, -123, function()
			SetStatus(PV.RemovePlayer(P.funPick, this.index))
			P.RefreshFun()
		end, "DmorphOctoFunChip" .. i)
		chip:SetHeight(18)
		chip:SetScript("OnEnter", function()
			Tooltip(this, "Click to take them off")
		end)
		chip:SetScript("OnLeave", HideTooltip)
		chip:Hide()
		table.insert(ui.funChips, chip)
	end
	ui.funNoNames = Label(page, "", "GameFontDisableSmall", x0, -127)

	-- Turn into.
	Label(page, "Turn into", "GameFontNormalSmall", x0, -150)
	ui.funQuick = {}
	for k = 1, 8 do
		local col, row = math.mod(k - 1, 4), math.floor((k - 1) / 4)
		local key = P.FUN_QUICK[k]
		local text = key == "me" and "Me" or (key and PV.QUICK[key][1]) or "More ..."
		local button = Edit(Button(page, text, 65, x0 + col * 67.7, -164 - row * 24, function()
			local k2 = this.k
			if not k2 then
				return P.OpenLooks(this, P.funPick, P.RefreshFun)
			elseif k2 == "me" then
				SetStatus(PV.UseMe(P.funPick))
			else
				SetStatus(PV.UseQuick(P.funPick, k2))
			end
			P.RefreshFun()
		end, "DmorphOctoFunQuick" .. k))
		button.k = key
		table.insert(ui.funQuick, button)
	end
	ui.funSwatches = {}
	for i = 1, 16 do
		local colour = PV.NOVELTY.colours[i]
		local swatch = Button(page, "", 15, x0 + (i - 1) * 16.8, -216, function()
			SetStatus(PV.SetNovelty(P.funPick, nil, nil, this.colour))
			P.RefreshFun()
		end, "DmorphOctoFunSwatch" .. i)
		swatch:SetHeight(15)
		swatch.colour = i
		swatch.fill = swatch:CreateTexture(nil, "OVERLAY")
		swatch.fill:SetTexture(1, 1, 1)
		swatch.fill:SetVertexColor(colour[2], colour[3], colour[4])
		swatch.fill:SetPoint("TOPLEFT", swatch, "TOPLEFT", 2, -2)
		swatch.fill:SetPoint("BOTTOMRIGHT", swatch, "BOTTOMRIGHT", -2, 2)
		swatch:SetScript("OnEnter", function()
			Tooltip(this, PV.NOVELTY.colours[this.colour][1])
		end)
		swatch:SetScript("OnLeave", HideTooltip)
		table.insert(ui.funSwatches, swatch)
	end
	ui.funSizes = {}
	for i = 1, 3 do
		local size = Button(page, PV.NOVELTY.sizes[i] .. " size", 87, x0 + (i - 1) * 90.5, -236, function()
			SetStatus(PV.SetNovelty(P.funPick, nil, this.size, nil))
			P.RefreshFun()
		end, "DmorphOctoFunSize" .. i)
		size.size = i
		table.insert(ui.funSizes, size)
	end

	-- Mount.
	Label(page, "Mount", "GameFontNormalSmall", x0, -266)
	ui.funMount = Edit(Button(page, "", 228, fx, -262, function()
		P.FunMountMenu(this)
	end, "DmorphOctoFunMount"))
	ui.funMount:SetScript("OnEnter", function()
		Tooltip(this, "Their mount", "Friendly players only: the game lets DMorph change mounts of players you can help.")
	end)
	ui.funMount:SetScript("OnLeave", HideTooltip)
	ui.funMountBox = EditBox(page, "DmorphOctoFunMountBox", 228, fx, -263, 40)
	ui.funMountBox:SetFrameLevel(ui.funMount:GetFrameLevel() + 3)
	ui.funMountBox:Hide()
	ui.funMountBox:SetScript("OnEnterPressed", function()
		this:Hide()
		P.FunMountSearch(this:GetText())
	end)
	ui.funMountBox:SetScript("OnEscapePressed", function()
		this:Hide()
	end)
	ui.funProblem = Label(page, "", "GameFontRedSmall", x0, -290, "DmorphOctoFunProblem")
	ui.funProblem:SetWidth(268)

	ui.funLook = Edit(Button(page, "", 172, x0, -332, function()
		P.OpenLooks(this, P.funPick, P.RefreshFun)
	end, "DmorphOctoFunLook"))
	Edit(Button(page, "Test (10 s)", 92, x0 + 176, -332, function()
		SetStatus(PV.TestOnTarget(P.funPick))
	end, "DmorphOctoFunTest"))
	ui.funRuleOn = Edit(Button(page, "Rule on", 268, x0, -358, function()
		local rule = P.FunRule()
		rule.on = not rule.on
		P.RefreshFun()
	end, "DmorphOctoFunRuleOn"))

	local function Step(step)
		local n = table.getn(P.funMap)
		if n == 0 then
			return SetStatus(false, "Nothing yet: press New.")
		end
		local pos = P.StepPosition(P.MapPosition(P.funMap, P.funPick), step, n)
		P.funPick = P.funMap[pos]
		P.RefreshFun()
	end
	ui.funBox = P.NewBox(page, "Fun", "dress", -40, 18, "Look", Step)
	ui.funModelBox = P.NewBox(page, "FunModel", "model", -40, 18, "Look", Step)
	ui.funModelBox:Hide()
end

local REFRESH = {
	pvp = function() P.RefreshPvP() end,
	fun = function() P.RefreshFun() end,
	weather = RefreshWeather,
	hd = function() P.RefreshHd() end,
	models = RefreshModels,
	specials = function() P.RefreshSpecials() end,
	mounts = RefreshMounts,
	favourites = RefreshFavourites,
	races = RefreshRaces,
	glows = RefreshGlows,
	items = RefreshItems,
	slutmog = RefreshSlutmog,
	extra = function() P.RefreshExtra() end,
	home = function() P.RefreshHome() end,
	sets = RefreshSets,
	wardrobe = RefreshWardrobe,
	tricks = function() P.RefreshTricks() end,
	triggers = function() P.RefreshTriggers() end,
}

local function RefreshAll()
	if not (frame and frame:IsVisible()) then
		return
	end
	UpdateSlots()
	UpdatePlate()
	ShowArt()
	REFRESH[currentTab]()
	RequestPreview()
end

-- Once a second: slot icons (1.12 has no event for item info arriving) and
-- items the background lookup has found.
local function Poll()
	UpdateSlots()
	local version = M.GetItemsVersion()
	if version ~= ui.itemsVersion then
		ui.itemsVersion = version
		if ui.itemResult and currentTab == "items" then
			FilterItems(true)
		end
		if ui.setResult and currentTab == "sets" then
			FilterSets(true)
		end
		if ui.slutResult and currentTab == "slutmog" then
			FilterSlutmog(true)
		end
	end
	local left = M.GetLookupStatus()
	local text = ""
	if left > 0 then
		text = "Looking up " .. Count(left, "OctoWoW item") .. "..."
	end
	ui.itemLookup:SetText(text)
	ui.setLookup:SetText(text)
end

local function TabLook(tab, active)
	-- The open tab is filled purple, the others plain.
	if active then
		tab:SetBackdropColor(C.deep[1], C.deep[2], C.deep[3], 1)
		tab:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
		tab.label:SetTextColor(1, 0.93, 0.78)
	else
		tab:SetBackdropColor(C.btn[1], C.btn[2], C.btn[3], 1)
		tab:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)
		tab.label:SetTextColor(C.cream[1], C.cream[2], C.cream[3])
	end
	-- The skin's painted tab: purple while open.
	P.ShowNine(tab.skinOn, active)
	P.ShowNine(tab.skinOff, not active)
end

ShowTab = function(key)
	if key ~= "glows" then
		P.EndGlowPreview()
	end
	currentTab = key
	ui.menu:Hide()
	-- The group open: a tab's parent, or the tab itself.
	local open = key
	for i = 1, table.getn(TABS) do
		if TABS[i].key == key and TABS[i].group then
			open = TABS[i].group
		end
	end
	local anySub = false
	for i = 1, table.getn(TABS) do
		local tab = TABS[i]
		if tab.key == key then
			ui.pages[tab.key]:Show()
		else
			ui.pages[tab.key]:Hide()
		end
		-- The small row: only the open group's, and the parent again as its first entry.
		if tab.group then
			TabLook(ui.tabs[tab.key], tab.key == key)
			if tab.group == open then
				ui.tabs[tab.key]:Show()
				anySub = true
			else
				ui.tabs[tab.key]:Hide()
			end
		else
			TabLook(ui.tabs[tab.key], tab.key == open)
		end
	end
	for parent, button in pairs(ui.subParents) do
		TabLook(button, parent == key)
		if parent == open then
			button:Show()
		else
			button:Hide()
		end
	end
	P.ShowBanner(P.TAB_TITLES[key] and key or open, anySub) -- (a small tab with its own heading shows it: HD packs)
	if key == "models" and not ui.modelResult then
		FilterModels()
	elseif key == "items" then
		FilterItems()
	elseif key == "extra" then
		if not ui.extraResult then
			P.PaintExtraCats()
		end
		P.FilterExtra(ui.extraResult ~= nil)
	elseif key == "slutmog" then
		FilterSlutmog(ui.slutResult ~= nil)
	elseif key == "sets" and (not ui.setResult or P.SetsStale()) then
		FilterSets(ui.setResult ~= nil)
	elseif key == "glows" then
		FilterGlows(ui.glowResult ~= nil)
	elseif key == "favourites" then
		FilterFavourites()
	elseif key == "mounts" and not ui.mountResult then
		FilterMounts()
	end
	UpdateSlots()
	REFRESH[key](key == "favourites") -- (filtered just now)
end

-- Window ------------------------------------------------------------------------------

local function BuildStage()
	-- The dressing room: backdrop art, your character, the slots around it.
	local stage = CreateFrame("Frame", "DmorphOctoStage", frame)
	stage:SetWidth(ART_W)
	stage:SetHeight(ART_H)
	stage:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -44)
	local base = stage:GetFrameLevel()
	-- Levels: model loading (+1) < art (+2) < model shown (+3) < drag area (+4)
	-- < name plate (+5) < slots (+6) < border (+7).
	local art = Layer(stage, 2)
	art:SetAllPoints(stage)
	local black = art:CreateTexture(nil, "BACKGROUND")
	black:SetTexture(0, 0, 0, 1)
	black:SetAllPoints(art)
	ui.art = {}
	local sizes = { { 256, 255 }, { 62, 255 }, { 256, 128 }, { 62, 128 } }
	for i = 1, 4 do
		local texture = art:CreateTexture("DmorphOctoArt" .. i, "ARTWORK")
		texture:SetWidth(sizes[i][1])
		texture:SetHeight(sizes[i][2])
		ui.art[i] = texture
	end
	ui.art[1]:SetPoint("TOPLEFT", art, "TOPLEFT", 0, 0)
	ui.art[2]:SetPoint("TOPLEFT", ui.art[1], "TOPRIGHT", 0, 0)
	ui.art[3]:SetPoint("TOPLEFT", ui.art[1], "BOTTOMLEFT", 0, 0)
	ui.art[4]:SetPoint("TOPLEFT", ui.art[1], "BOTTOMRIGHT", 0, 0)
	P.BuildRunes(art)

	local p = { models = {}, front = 1, rotation = 0.61, low = base + 1, high = base + 3, zoom = 0, panX = 0, panY = 0 }
	for i = 1, 2 do
		local model = CreateFrame("PlayerModel", "DmorphOctoModel" .. i, stage)
		model:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -4)
		model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, PLATE_H)
		model:SetFrameLevel(p.low)
		model:Hide()
		p.models[i] = model
	end
	ui.preview = p
	-- Creature morphs show here instead (P.StageCreature).
	ui.stageView = NewView(stage, "DmorphOctoStageModel", base + 1, base + 3, ART_W / (ART_H - 4 - PLATE_H))
	ui.stageView.model:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -4)
	ui.stageView.model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, PLATE_H)
	ui.stageView.model:Hide()

	-- Over the model: drag to turn it, right-drag to move it, mouse wheel to
	-- zoom in and out.
	local drag = CreateFrame("Frame", "DmorphOctoModelDrag", stage)
	drag:SetFrameLevel(base + 4)
	drag:SetAllPoints(p.models[1])
	drag:EnableMouse(true)
	drag:EnableMouseWheel(true)
	drag:SetScript("OnMouseDown", function()
		local x, y = GetCursorPosition()
		if arg1 == "RightButton" then
			this.panX, this.panY = x, y
		else
			this.dragX = x
		end
	end)
	drag:SetScript("OnMouseUp", function()
		this.dragX, this.panX, this.panY = nil, nil, nil
	end)
	drag:SetScript("OnUpdate", function()
		if this.dragX then
			local x = GetCursorPosition()
			p.rotation = p.rotation + (x - this.dragX) * 0.02
			this.dragX = x
			p.models[p.front]:SetRotation(p.rotation)
			ui.stageView.facing = p.rotation
		elseif this.panX then
			-- The farther in, the smaller a step: the model follows the cursor.
			local x, y = GetCursorPosition()
			local step = 0.006 / (frame:GetEffectiveScale() * (1 + math.max(p.zoom, 0) * 0.45))
			p.panX = p.panX + (x - this.panX) * step
			p.panY = p.panY + (y - this.panY) * step
			this.panX, this.panY = x, y
			ApplyView(p.models[p.front])
		end
	end)
	drag:SetScript("OnMouseWheel", function()
		Zoom(arg1)
	end)
	local function ZoomButton(text, width, x, name, onClick, line)
		local button = Button(stage, text, width, x, -10, onClick, name)
		button:SetFrameLevel(base + 6)
		button:SetScript("OnEnter", function()
			Tooltip(this, "Zoom", line, "Or: mouse wheel over your character to zoom, right-drag to move it, drag to turn it.")
		end)
		button:SetScript("OnLeave", HideTooltip)
	end
	local middle = ART_W / 2
	ZoomButton("-", 24, middle - 117, "DmorphOctoZoomOut", function()
		Zoom(-1)
	end, "Zoom out.")
	ZoomButton("+", 24, middle - 91, "DmorphOctoZoomIn", function()
		Zoom(1)
	end, "Zoom in, to see the details.")
	ZoomButton("Reset view", 80, middle - 65, "DmorphOctoZoomReset", ResetView, "Back to the whole character.")
	-- Birthday suit (user, 18 Oct): every armour slot shows nothing, to build up from.
	local birthday = Button(stage, "Birthday suit", 92, middle + 19, -10, function()
		Morph(M.BirthdaySuit)
	end, "DmorphOctoBirthdaySuit")
	birthday:SetFrameLevel(base + 6)
	birthday:SetScript("OnEnter", function()
		Tooltip(this, "Birthday suit", "Every armour slot shows nothing: build a look up from bare skin.",
			"Weapons stay. Use my own gear (Items tab) or Reset everything brings your gear back.")
	end)
	birthday:SetScript("OnLeave", HideTooltip)

	local plate = Layer(stage, 5)
	plate:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 0, 0)
	plate:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	plate:SetHeight(PLATE_H + 20)
	Gradient(plate, "BACKGROUND", 0.03, 0.02, 0.05, 0.95, 0.03, 0.02, 0.05, 0):SetAllPoints(plate)
	ui.plateTitle = Font(plate:CreateFontString("DmorphOctoLookName", "OVERLAY", "GameFontNormalLarge"), 15, C.gold)
	ui.plateTitle:SetPoint("BOTTOM", plate, "BOTTOM", 0, 22)
	ui.plateTitle:SetWidth(ART_W - 16)
	ui.plateTitle:SetHeight(18)
	ui.plateInfo = Font(plate:CreateFontString("DmorphOctoLookInfo", "OVERLAY", "GameFontHighlightSmall"), 11, C.dim)
	ui.plateInfo:SetPoint("BOTTOM", plate, "BOTTOM", 0, 8)
	ui.plateInfo:SetWidth(ART_W - 16)
	ui.plateInfo:SetHeight(14) -- one line; a longer one ends in "..."

	-- Your size in the world, 25% to 300% (DmorphHelper v2). Applied once the
	-- slider stands still: each change rebuilds your model.
	ui.sizeTimer = NewTimer()
	local size = CreateFrame("Slider", "DmorphOctoSize", plate)
	size:SetFrameLevel(base + 6)
	size:SetOrientation("HORIZONTAL")
	size:SetWidth(132)
	size:SetHeight(8)
	size:SetPoint("BOTTOMLEFT", plate, "BOTTOMLEFT", 124, 50)
	-- A thin flat track and a purple thumb (OctoBG's slider).
	Flat(size, C.field, C.line)
	size:SetThumbTexture(WHITE)
	local thumb = size:GetThumbTexture()
	if thumb then
		thumb:SetWidth(10)
		thumb:SetHeight(14)
		thumb:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end
	size:SetMinMaxValues(0.25, 3)
	-- 1% steps, and the mouse wheel for a single one (Khijazi: finer steps).
	size:SetValueStep(0.01)
	size:EnableMouseWheel(true)
	size:SetScript("OnMouseWheel", function()
		this:SetValue(math.max(0.25, math.min(3, this:GetValue() + (arg1 > 0 and 0.01 or -0.01))))
	end)
	ui.sizeLabel = Font(size:CreateFontString("DmorphOctoSizeLabel", "OVERLAY", "GameFontHighlightSmall"), 11)
	-- Khijazi: a box to write the exact percentage in; the slider stays for dragging.
	-- The box goes further than the slider (10-1000%, what the size can be).
	local sizeBox = EditBox(plate, "DmorphOctoSizeBox", 38, 0, 0, 4)
	sizeBox:ClearAllPoints()
	sizeBox:SetPoint("RIGHT", size, "LEFT", -6, 0)
	sizeBox:SetHeight(18)
	sizeBox:SetFrameLevel(base + 6)
	sizeBox:SetText("100")
	sizeBox:SetScript("OnEnterPressed", function()
		local percent = tonumber(this:GetText())
		this:ClearFocus()
		if percent then
			if math.abs(percent - 100) < 0.5 then
				SetStatus(M.SetScale(nil))
			else
				SetStatus(M.SetScale(percent / 100))
			end
		else
			SetStatus(false, "Write the size as a number, 100 is normal.")
		end
		UpdatePlate() -- shows the size you have, whatever was written
	end)
	sizeBox:SetScript("OnEscapePressed", function()
		this:ClearFocus()
		UpdatePlate()
	end)
	sizeBox:SetScript("OnEnter", function()
		Tooltip(this, "Size in game, in percent", "Write a number from 10 to 1000 and press Enter. 100 is your own size.")
	end)
	sizeBox:SetScript("OnLeave", HideTooltip)
	ui.sizeBox = sizeBox
	ui.sizeLabel:SetPoint("RIGHT", sizeBox, "LEFT", -5, 0)
	-- "in game": it changes your character in the world, not only here (user, 18 Oct).
	ui.sizeLabel:SetText("Size in game")
	size:SetScript("OnValueChanged", function()
		local value = math.floor(this:GetValue() * 100 + 0.5) / 100
		if ui.sizeSync then
			return
		end
		ui.sizeBox:SetText(math.floor(value * 100 + 0.5))
		Debounce(ui.sizeTimer, 0.3, function()
			if math.abs(value - 1) < 0.001 then
				SetStatus(M.SetScale(nil))
			else
				SetStatus(M.SetScale(value))
			end
			UpdatePlate() -- back to the size you have if it couldn't change
		end)
	end)
	size:SetScript("OnMouseUp", function()
		if arg1 == "RightButton" then
			this:SetValue(1)
		end
	end)
	size:SetScript("OnEnter", function()
		Tooltip(this, "Size in game", "Drag to make your character smaller or bigger in the world, not only here.",
			"Right-click or Reset: your own size. Needs DmorphHelper (Setup shows it).")
	end)
	size:SetScript("OnLeave", HideTooltip)
	ui.sizeSlider = size
	local sizeReset = Button(plate, "Reset", 46, 0, 0, function()
		size:SetValue(1)
	end, "DmorphOctoSizeReset")
	sizeReset:ClearAllPoints()
	sizeReset:SetPoint("LEFT", size, "RIGHT", 8, 0)
	sizeReset:SetHeight(18)
	sizeReset:SetFrameLevel(base + 6)
	sizeReset:SetScript("OnEnter", function()
		Tooltip(this, "Normal size", "Your character back to its own size, 100%.")
	end)
	sizeReset:SetScript("OnLeave", HideTooltip)

	local function AddSlots(slots, x)
		for i = 1, table.getn(slots) do
			local slot = slots[i]
			local button = CreateFrame("Button", "DmorphOctoSlot" .. slot, stage)
			button:SetFrameLevel(base + 6)
			button:SetWidth(36)
			button:SetHeight(36)
			button:SetPoint("TOPLEFT", stage, "TOPLEFT", x, -10 - (i - 1) * 44)
			button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			-- A flat square: the icon inside a 1 px line, a purple frame
			-- round it while the slot is morphed.
			Flat(button, C.field, C.line)
			button.icon = button:CreateTexture(nil, "BORDER")
			button.icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
			button.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
			button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			button.glow = CreateFrame("Frame", nil, button)
			button.glow:SetFrameLevel(base + 7)
			button.glow:SetPoint("TOPLEFT", button, "TOPLEFT", -1, 1)
			button.glow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
			button.glow:SetBackdrop({ edgeFile = WHITE, edgeSize = 2 })
			button.glow:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
			-- Locked (Alt-click): a gold frame and a padlock in the corner.
			button.lock = CreateFrame("Frame", nil, button)
			button.lock:SetFrameLevel(base + 8)
			button.lock:SetPoint("TOPLEFT", button, "TOPLEFT", -1, 1)
			button.lock:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
			button.lock:SetBackdrop({ edgeFile = WHITE, edgeSize = 2 })
			button.lock:SetBackdropBorderColor(1, 0.82, 0, 1)
			button.lock.icon = button.lock:CreateTexture(nil, "OVERLAY")
			button.lock.icon:SetWidth(16)
			button.lock.icon:SetHeight(16)
			button.lock.icon:SetPoint("TOPRIGHT", button.lock, "TOPRIGHT", -2, -2)
			button.lock.icon:SetTexture("Interface\\AddOns\\DmorphOcto\\media\\lock")
			button.lock:Hide()
			Hover(button, 0.3)
			button.slot = slot
			button:SetScript("OnClick", function()
				HideTooltip()
				if arg1 == "RightButton" then
					P.SlotMenu(this, ShowItemSlot)
				elseif IsAltKeyDown() then
					SetStatus(M.LockSlot(this.slot))
				elseif IsShiftKeyDown() then
					Morph(M.HideSlot, this.slot, true)
				elseif IsControlKeyDown() then
					Morph(M.OwnSlot, this.slot, true)
				else
					ShowItemSlot(this.slot)
				end
			end)
			button:SetScript("OnEnter", SlotTooltip)
			button:SetScript("OnLeave", HideTooltip)
			ui.slots[slot] = button
		end
	end
	AddSlots(LEFT_SLOTS, 8)
	AddSlots(RIGHT_SLOTS, ART_W - 44)
	-- (4.4.3, user 16 Dec: "add a skin slot in the creator page where u can choose a skin") under the
	-- right-hand slots: every skin colour of the race you show, shop ones marked; only the skin changes.
	do
		local skin = CreateFrame("Button", "DmorphOctoSlotSkin", stage)
		skin:SetFrameLevel(base + 6)
		skin:SetWidth(36)
		skin:SetHeight(36)
		skin:SetPoint("TOPLEFT", stage, "TOPLEFT", ART_W - 44, -10 - table.getn(RIGHT_SLOTS) * 44)
		Flat(skin, C.field, C.line)
		skin.icon = skin:CreateTexture(nil, "BORDER")
		skin.icon:SetPoint("TOPLEFT", skin, "TOPLEFT", 2, -2)
		skin.icon:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -2, 2)
		skin.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		skin.icon:SetTexture("Interface\\Icons\\Ability_Rogue_Disguise")
		skin.number = skin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		skin.number:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -3, 3)
		Hover(skin, 0.3)
		skin:SetScript("OnClick", function()
			local race, gender, _, look = M.GetLookState()
			local skins = M.Shop.SkinsFor(race, gender)
			local options = { { text = M.DescribeBody(race, gender) .. " skins", header = true } }
			for k = 1, table.getn(skins) do
				table.insert(options, { text = skins[k].name .. (skins[k].shop and " |cffffd100shop|r" or ""),
					skin = skins[k].skin, checked = look and look[1] == skins[k].skin })
			end
			if table.getn(options) == 1 then
				SetStatus(false, "This race has no skin list here.")
				return
			end
			OpenMenu(this, options, function(option)
				if option.skin then
					Morph(M.SetSkin, option.skin)
				end
			end)
		end)
		skin:SetScript("OnEnter", function()
			Tooltip(this, "Skin", "Click: pick a skin colour for the race you show, shop skins included.",
				"Only your skin changes: race, face and hair stay. Gear goes on over it.")
		end)
		skin:SetScript("OnLeave", HideTooltip)
		ui.skinSlot = skin
	end
	-- 25 Dec (user: "it needs a toggle to go back to our dmorph/set look and to our own gear for quick toggles"):
	-- one square under each column, gold round it while on.
	local function QuickSquare(name, x, icon, onClick, onEnter)
		local square = CreateFrame("Button", name, stage)
		square:SetFrameLevel(base + 6)
		square:SetWidth(36)
		square:SetHeight(36)
		square:SetPoint("TOPLEFT", stage, "TOPLEFT", x, -10 - table.getn(LEFT_SLOTS) * 44)
		Flat(square, C.field, C.line)
		square.icon = square:CreateTexture(nil, "BORDER")
		square.icon:SetPoint("TOPLEFT", square, "TOPLEFT", 2, -2)
		square.icon:SetPoint("BOTTOMRIGHT", square, "BOTTOMRIGHT", -2, 2)
		square.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		square.icon:SetTexture(icon)
		square.glow = CreateFrame("Frame", nil, square)
		square.glow:SetFrameLevel(base + 7)
		square.glow:SetPoint("TOPLEFT", square, "TOPLEFT", -1, 1)
		square.glow:SetPoint("BOTTOMRIGHT", square, "BOTTOMRIGHT", 1, -1)
		square.glow:SetBackdrop({ edgeFile = WHITE, edgeSize = 2 })
		square.glow:SetBackdropBorderColor(C.gold[1], C.gold[2], C.gold[3], 1)
		square.glow:Hide()
		Hover(square, 0.3)
		square:SetScript("OnClick", onClick)
		square:SetScript("OnEnter", onEnter)
		square:SetScript("OnLeave", HideTooltip)
		return square
	end
	ui.gearToggle = QuickSquare("DmorphOctoGearToggle", 8, "Interface\\Icons\\INV_Chest_Plate06", function()
		Morph(M.SetOwnGear, not M.GetOwnGear())
	end, function()
		Tooltip(this, M.GetOwnGear() and "Showing: your own gear" or "Showing: your DMorph look",
			"Click: switch between your own gear and your DMorph look. The look is kept.",
			"Also: /dmorph gear, or a key (Key Bindings, DMorph).")
	end)
	ui.bareToggle = QuickSquare("DmorphOctoBareToggle", ART_W - 44, "Interface\\Icons\\INV_Helmet_08", function()
		Morph(M.SetBareSlots, not M.GetBareSlots())
	end, function()
		Tooltip(this, M.GetBareSlots() and "Looks come off with the item: on" or "Looks come off with the item: off",
			"On: take a piece of armour off and its look goes too, until you put something on.",
			"Off: the look stays on an empty slot. Click to switch.")
	end)
	P.BuildWeaponRow(stage, AddSlots)
	P.BuildRaceStrip()

	local border = Layer(stage, 7)
	border:SetPoint("TOPLEFT", stage, "TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 1, -1)
	border:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
	border:SetBackdropBorderColor(C.line[1], C.line[2], C.line[3], 1)

	-- Below the three race rows (15 Dec 2026): a little shorter, the status line under them.
	P.BigButton(Button(frame, "Reset Model", 156, 18, -567, function()
		Morph(M.ResetModel)
	end)):SetHeight(28)
	P.BigButton(Button(frame, "Reset Everything", 156, 180, -567, function()
		Morph(M.ResetAll)
	end)):SetHeight(28)
end

-- Scales the window, keeping its top-left corner where it is.
local function ScaleWindow(scale)
	if scale < MIN_SCALE then
		scale = MIN_SCALE
	elseif scale > MAX_SCALE then
		scale = MAX_SCALE
	end
	local old, left, top = frame:GetScale(), frame:GetLeft(), frame:GetTop()
	frame:SetScale(scale)
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
	end
	Prefs().scale = scale
end

-- The corner grip: drag it to make the whole window bigger or smaller.
local function BuildGrip()
	local grip = CreateFrame("Button", "DmorphOctoResize", frame)
	grip:SetWidth(18)
	grip:SetHeight(18)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3) -- on the corner's gem, which is the handle
	grip:SetFrameLevel(frame:GetFrameLevel() + 10)
	grip:EnableMouse(true)
	-- Lit while the mouse is on it: the corner once more, added to itself.
	local lit = frame:CreateTexture(nil, "OVERLAY")
	lit:SetTexture(P.OWN_ART .. "corner")
	lit:SetTexCoord(1, 0, 1, 0)
	lit:SetBlendMode("ADD")
	lit:SetAlpha(0.45)
	lit:SetAllPoints(ui.corners.BOTTOMRIGHT)
	lit:Hide()
	grip.lit = lit
	grip:SetScript("OnEnter", function()
		this.lit:Show()
		Tooltip(this, "Window size", "Drag to make the window bigger or smaller.")
	end)
	grip:SetScript("OnLeave", function()
		this.lit:Hide()
		GameTooltip:Hide()
	end)
	grip:SetScript("OnMouseDown", function()
		this.startX = GetCursorPosition()
		this.startScale = frame:GetScale()
	end)
	grip:SetScript("OnMouseUp", function()
		this.startX = nil
	end)
	grip:SetScript("OnUpdate", function()
		if this.startX then
			local x = GetCursorPosition()
			ScaleWindow(this.startScale + (x - this.startX) / (W * UIParent:GetEffectiveScale()))
		end
	end)
end

-- The weapons under your character (3.0, user: "quick options next to the weapon to
-- select glows"): each with a button saying what it has, one click from changing it.
function P.BuildWeaponRow(stage, AddSlots)
	local Y = -ART_H - 7
	AddSlots({ 16, 17, 18 }, 0)
	ui.quick = {}
	for i, slot in ipairs({ 16, 17, 18 }) do
		local s, x = slot, (i - 1) * 107
		local icon = ui.slots[s]
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", stage, "TOPLEFT", x, Y)
		local title = Label(frame, slot == 18 and "Arrows" or "Glow", "GameFontDisableSmall", 18 + x + 41, -44 + Y)
		title:SetHeight(12)
		local quick = Button(frame, "", 62, 18 + x + 40, -44 + Y - 14, function()
			if arg1 == "RightButton" then
				if s == 18 then
					Morph(M.SetShot, 0)
				else
					Morph(M.SetGlow, s, nil)
				end
			elseif s == 18 then
				P.extraCat = P.ARROW_CAT
				P.PaintExtraCats()
				ShowTab("extra")
				P.FilterExtra()
			else
				P.ShowGlowSlot(s)
			end
		end, "DmorphOctoQuick" .. s)
		quick:SetHeight(20)
		quick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		quick:SetScript("OnEnter", function()
			Tooltip(this, M.SLOT_NAMES[s], s == 18 and "What your ranged weapon fires." or "The glow on this weapon.",
				"Click to pick one, right-click for your own.")
		end)
		quick:SetScript("OnLeave", HideTooltip)
		ui.quick[s] = quick
	end
end

-- The fast race choice on the character panel (user: "should not be hidden"):
-- every race, a button for the gender; the Races tab holds the rest. Since the
-- twelve ported races (15 Dec 2026, user: "make 3 rows with them separated"):
-- three labelled rows, the game's own races, ported Alliance, ported Horde
-- (Pandaren, neutral, with them).
-- One framed panel under the weapon row (y -476 to -562): a tinted band per row
-- with its name in the row's colour, 24 px icons on one grid, and Male/Female as
-- two stacked buttons at the right of the Alliance and Horde rows (the chosen one
-- lit). User 15 Dec 2026: "THIS NEEDS SETTING UP ALOT BETTER".
P.STRIP_ROWS = {
	{ text = "Classic", colour = { 1, 0.82, 0.3 }, band = { 0.16, 0.15, 0.13 } },
	{ text = "Alliance", colour = { 0.45, 0.65, 1 }, band = { 0.07, 0.11, 0.22 } },
	{ text = "Horde", colour = { 1, 0.38, 0.32 }, band = { 0.22, 0.06, 0.06 } },
}
P.STRIP = { x = 18, top = -476, size = 24, step = 26, labelW = 52, pad = 3, genderW = 74 }
function P.StripRow(race)
	local r = M.RACES[race]
	if not r.ported then
		return 1
	end
	return r.faction == "Alliance" and 2 or 3
end

function P.BuildRaceStrip()
	local S = P.STRIP
	local count = table.getn(M.RACES)
	ui.stripGender = 0
	ui.raceStrip = {}
	local panel = CreateFrame("Frame", "DmorphOctoStripPanel", frame)
	panel:SetWidth(ART_W)
	panel:SetHeight(3 * S.step + 2 * S.pad - 2)
	panel:SetPoint("TOPLEFT", frame, "TOPLEFT", S.x, S.top)
	Flat(panel, C.panel, C.line)
	panel:SetFrameLevel(frame:GetFrameLevel() + 1)
	ui.stripPanel = panel
	local column = { 0, 0, 0 }
	for row = 1, 3 do
		local look = P.STRIP_ROWS[row]
		local y = -S.pad - (row - 1) * S.step
		local band = panel:CreateTexture(nil, "BORDER")
		band:SetTexture(WHITE)
		band:SetVertexColor(look.band[1], look.band[2], look.band[3], 1)
		band:SetPoint("TOPLEFT", panel, "TOPLEFT", S.pad, y)
		band:SetWidth(ART_W - 2 * S.pad - (row > 1 and S.genderW + S.pad or 0))
		band:SetHeight(S.size)
		local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		Font(label, 11, look.colour, true)
		label:SetPoint("TOPLEFT", panel, "TOPLEFT", S.pad + 6, y - 6)
		label:SetWidth(S.labelW - 8)
		label:SetJustifyH("LEFT")
		label:SetText(look.text)
	end
	for race = 1, count do
		local row = P.StripRow(race)
		local button = CreateFrame("Button", "DmorphOctoStripRace" .. race, panel)
		button:SetWidth(S.size)
		button:SetHeight(S.size)
		button:SetPoint("TOPLEFT", panel, "TOPLEFT", S.pad + S.labelW + column[row] * S.step, -S.pad - (row - 1) * S.step)
		button:SetFrameLevel(panel:GetFrameLevel() + 2)
		column[row] = column[row] + 1
		P.RaceIcon(button, race, 0)
		button:SetScript("OnClick", function()
			local c = ui.creator
			if c then
				c.race, c.gender, c.index = this.race, this.gender, nil
			end
			Morph(M.SetRace, this.race, this.gender)
		end)
		button:SetScript("OnEnter", function()
			Tooltip(this, M.DescribeBody(this.race, this.gender), "Click to morph into this race.")
		end)
		button:SetScript("OnLeave", HideTooltip)
		ui.raceStrip[race] = button
	end
	ui.stripGenderButtons = {}
	for g = 0, 1 do
		local gender = g
		local b = Button(panel, g == 0 and "Male" or "Female", S.genderW, ART_W - S.pad - S.genderW, -S.pad - (g + 1) * S.step, function()
			ui.stripGender = gender
			local state = M.GetState()
			if state.race and state.gender ~= gender then
				Morph(M.SetRace, state.race, gender)
			end
			P.RefreshQuick()
		end, "DmorphOctoStripGender" .. g)
		b:SetHeight(S.size)
		b:SetFrameLevel(panel:GetFrameLevel() + 2)
		b:SetScript("OnEnter", function()
			Tooltip(this, "Male or female", "Which the race icons pick. Changes your race morph at once.")
		end)
		b:SetScript("OnLeave", HideTooltip)
		ui.stripGenderButtons[g] = b
	end
	ui.stripGenderButton = ui.stripGenderButtons[0]
end

function P.RefreshRaceStrip()
	if not ui.raceStrip then
		return
	end
	local state = M.GetState()
	if state.race and state.gender then
		ui.stripGender = state.gender
	end
	for g, b in pairs(ui.stripGenderButtons) do
		if g == ui.stripGender then
			b:LockHighlight()
		else
			b:UnlockHighlight()
		end
	end
	for race, button in pairs(ui.raceStrip) do
		button.gender = ui.stripGender
		P.PaintRaceIcon(button, race, ui.stripGender)
		if race == state.race then
			button.ring:Show()
		else
			button.ring:Hide()
		end
	end
end

function P.RefreshQuick()
	P.RefreshRaceStrip()
	if not ui.quick then
		return
	end
	local function Short(text)
		if strlen(text) > 9 then
			return strsub(text, 1, 8) .. ".."
		end
		return text
	end
	for _, slot in ipairs({ 16, 17 }) do
		local picked = M.GetGlow(slot)
		ui.quick[slot]:SetText(picked and (picked == 0 and "None" or Short(M.DescribeGlow(picked))) or "Own")
	end
	local shot = M.GetShot and M.GetShot()
	ui.quick[18]:SetText(shot and shot ~= 0 and "Picked" or "Own")
end

-- DMorph's own banner and World of Morphcraft logo (tools\build_banner.ps1), over
-- every page. The Sets page's expansion tiles use Retail's art from the ported
-- pack (DMorph_Ported\Art, not in the public addon: without it they show names).
P.OWN_ART = "Interface\\AddOns\\DmorphOcto\\media\\art\\"
P.ART_PATH = "Interface\\AddOns\\DMorph_Ported\\Art\\"
P.EXPANSIONS = {
	{ id = 0, text = "Classic", art = "classic", short = "Cla" }, { id = 1, text = "The Burning Crusade", art = "tbc", short = "TBC" },
	{ id = 2, text = "Wrath of the Lich King", art = "wrath", short = "WotLK" }, { id = 3, text = "Cataclysm", art = "cata", short = "Cata" },
	{ id = 4, text = "Mists of Pandaria", art = "mop", short = "MoP" }, { id = 5, text = "Warlords of Draenor", art = "wod", short = "WoD" },
	{ id = 6, text = "Legion", art = "legion", short = "Leg" }, { id = 7, text = "Battle for Azeroth", art = "bfa", short = "BfA" },
	{ id = 8, text = "Shadowlands", art = "sl", short = "SL" }, { id = 9, text = "Dragonflight", art = "df", short = "DF" },
	{ id = 10, text = "The War Within", art = "tww", short = "TWW" }, { id = 11, text = "Midnight", art = "mid", short = "Mid" },
}
P.TAB_TITLES = { home = "My look", sets = "Armour sets", items = "Items", extra = "Extras", glows = "Weapon glows", models = "Models", specials = "Upsi's Specials", races = "Races", mounts = "Mounts", wardrobe = "Loadouts", weather = "World", hd = "HD packs", pvp = "PvP morphs", fun = "Fun" }

function P.BuildBanner()
	local banner = CreateFrame("Frame", "DmorphOctoBanner", frame)
	banner:SetWidth(PAGE_W)
	banner:SetHeight(156)
	banner:SetPoint("TOPLEFT", frame, "TOPLEFT", PAGE_X, -72)
	Flat(banner, C.deep, C.line)
	ui.banner = banner
	-- The user's mockup banner (tools\build_skin.ps1, 1.098 x the mockup): a 512 and a 128 wide texture, 628 x 154
	-- shown. P.ShowBanner picks the version: My look as drawn, the other tabs without the heading (their own is
	-- written over it), Sets without the logo too (the tiles sit there).
	local left = banner:CreateTexture("DmorphOctoBannerArt", "BORDER")
	left:SetPoint("TOPLEFT", banner, "TOPLEFT", 1, -1)
	left:SetWidth(512)
	left:SetHeight(154)
	left:SetTexCoord(0, 1, 0, 154 / 256)
	local right = banner:CreateTexture("DmorphOctoBannerArt2", "BORDER")
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
	right:SetWidth(116)
	right:SetHeight(154)
	right:SetTexCoord(0, 116 / 128, 0, 154 / 256)
	ui.bannerArt = { left, right }
	-- The user's HD logo (tools\build_logo.ps1, twice as sharp as it is shown), over the small one drawn in the picture; not on Sets.
	local logoA = banner:CreateTexture("DmorphOctoBannerLogo", "ARTWORK")
	logoA:SetTexture(P.OWN_ART .. "logo_hd_a")
	logoA:SetPoint("TOPLEFT", banner, "TOPLEFT", 289, -1)
	logoA:SetWidth(256)
	logoA:SetHeight(154)
	logoA:SetTexCoord(0, 1, 0, 308 / 512)
	local logoB = banner:CreateTexture("DmorphOctoBannerLogo2", "ARTWORK")
	logoB:SetTexture(P.OWN_ART .. "logo_hd_b")
	logoB:SetPoint("TOPLEFT", logoA, "TOPRIGHT", 0, 0)
	logoB:SetWidth(84)
	logoB:SetHeight(154)
	logoB:SetTexCoord(0, 168 / 256, 0, 308 / 512)
	ui.bannerLogo = { logoA, logoB }
	local logoFrame = CreateFrame("Frame", nil, banner)
	logoFrame:SetAllPoints(banner)
	-- The heading where the mockup's "MY LOOK" is, its gold swirl after it, the hint under it in two lines.
	ui.bannerTitle = Font(logoFrame:CreateFontString("DmorphOctoBannerTitle", "OVERLAY", "GameFontNormal"), 16)
	ui.bannerTitle:SetFont(FONTS.title, 30, "")
	ui.bannerTitle:SetPoint("TOPLEFT", banner, "TOPLEFT", 28, -34)
	ui.bannerTitle:SetTextColor(0.93, 0.78, 0.5)
	ui.bannerSwirl = logoFrame:CreateTexture("DmorphOctoBannerSwirl", "OVERLAY")
	ui.bannerSwirl:SetTexture(P.OWN_ART .. "banner_swirl")
	ui.bannerSwirl:SetTexCoord(0, 76 / 128, 0, 31 / 32)
	ui.bannerSwirl:SetWidth(83)
	ui.bannerSwirl:SetHeight(34)
	ui.bannerSwirl:SetPoint("LEFT", ui.bannerTitle, "RIGHT", 6, -1)
	ui.subHint = Font(logoFrame:CreateFontString("DmorphOctoSubHint", "OVERLAY", "GameFontNormalSmall"), 13)
	ui.subHint:SetPoint("TOPLEFT", banner, "TOPLEFT", 28, -84)
	ui.subHint:SetWidth(240)
	ui.subHint:SetJustifyH("LEFT")
	ui.subHint:SetTextColor(0.86, 0.85, 0.88)
	local level = banner:GetFrameLevel() + 2
	for i = 1, table.getn(TABS) do
		if TABS[i].group then
			ui.tabs[TABS[i].key]:SetFrameLevel(level)
		end
	end
	for _, button in pairs(ui.subParents) do
		button:SetFrameLevel(level)
	end
	-- Sets: one matching tile per expansion, in order, All first: that expansion's
	-- painting with its own logo. Without the pack's art a tile shows its name.
	ui.expButtons = {}
	local function ExpButton(index)
		local info = P.EXPANSIONS[index]
		-- The user's Sets mockup at 1:1 (media\art\exp_tiles, cut by tools\build_skin.ps1): 72 x 57 tiles with
		-- their painting and name, 7 a row, 79 / 64 px apart, centred; the gold ring when picked is the mockup's too.
		local button = Button(banner, "", 72, 42 + math.mod(index, 7) * 79, -32 - math.floor(index / 7) * 64, function()
			Prefs().setExpansion = P.EXPANSIONS[index] and P.EXPANSIONS[index].id or nil
			P.PaintExpansions()
			P.FilterSetsNow()
			P.ShowBanner("sets")
		end, "DmorphOctoExp" .. index)
		button:SetHeight(57)
		button:SetFrameLevel(level)
		button:SetBackdrop(nil)
		P.ShowNine(button.skin, false)
		local col, row = math.mod(index, 7), math.floor(index / 7)
		button.art = button:CreateTexture(nil, "ARTWORK")
		button.art:SetAllPoints(button)
		button.art:SetTexture(P.OWN_ART .. "exp_tiles")
		button.art:SetTexCoord(col * 73 / 512, (col * 73 + 72) / 512, row * 58 / 256, (row * 58 + 57) / 256)
		button:SetText(info and info.short or "All")
		button.label:Hide()
		button:SetScript("OnEnter", function()
			Tooltip(this, info and info.text or "All expansions")
		end)
		button:SetScript("OnLeave", HideTooltip)
		button.pick = CreateFrame("Frame", nil, button)
		button.pick:SetFrameLevel(level + 1)
		button.pick:SetAllPoints(button)
		local ring = button.pick:CreateTexture(nil, "OVERLAY")
		ring:SetAllPoints(button.pick)
		ring:SetTexture(P.OWN_ART .. "exp_tiles")
		ring:SetTexCoord(0, 72 / 512, 116 / 256, 173 / 256)
		ui.expButtons[index] = button
	end
	for i = 0, table.getn(P.EXPANSIONS) do
		ExpButton(i)
	end
end

function P.PaintExpansions()
	local picked = Prefs().setExpansion
	for i = 0, table.getn(P.EXPANSIONS) do
		local mine = P.EXPANSIONS[i] and P.EXPANSIONS[i].id
		local button = ui.expButtons[i]
		if mine == picked then
			button.pick:Show()
			if button.art then
				button.art:SetVertexColor(1, 1, 1)
			end
		else
			button.pick:Hide()
			if button.art then
				button.art:SetVertexColor(1, 1, 1)
			end
		end
	end
end

function P.ShowBanner(open, anySub)
	local title = P.TAB_TITLES[open] or ""
	local hint = P.TAB_HINTS[open] or ""
	if open == "sets" then
		local picked, chosen = Prefs().setExpansion, nil
		for i = 1, table.getn(P.EXPANSIONS) do
			if P.EXPANSIONS[i].id == picked then
				chosen = P.EXPANSIONS[i]
			end
		end
		title = chosen and chosen.text or "Armour sets"
		hint = ""
	end
	ui.bannerTitle:SetText(title)
	ui.subHint:SetText(hint)
	-- My look: the mockup's banner as drawn (its own heading, hint and logo). Sets: no logo, a smaller heading
	-- above the tiles. The rest: the heading and hint written where the mockup has them.
	local version = open == "home" and "banner_home" or (open == "sets" and "banner_sets" or "banner_page")
	ui.bannerArt[1]:SetTexture(P.OWN_ART .. version .. "_a")
	ui.bannerArt[2]:SetTexture(P.OWN_ART .. version .. "_b")
	for i = 1, 2 do
		if open == "sets" then
			ui.bannerLogo[i]:Hide()
		else
			ui.bannerLogo[i]:Show()
		end
	end
	ui.bannerTitle:ClearAllPoints()
	if open == "home" then
		ui.bannerTitle:Hide()
		ui.subHint:Hide()
		ui.bannerSwirl:Hide()
	elseif open == "sets" then
		ui.bannerTitle:SetFont(FONTS.title, 22, "")
		ui.bannerTitle:SetPoint("TOPLEFT", ui.banner, "TOPLEFT", 42, -5)
		ui.bannerTitle:Show()
		ui.bannerSwirl:Show()
		ui.subHint:Hide()
	else
		ui.bannerTitle:SetFont(FONTS.title, 30, "")
		ui.bannerTitle:SetPoint("TOPLEFT", ui.banner, "TOPLEFT", 28, -34)
		ui.bannerTitle:Show()
		ui.bannerSwirl:Show()
		ui.subHint:Show()
	end
	for i = 0, table.getn(P.EXPANSIONS) do
		if open == "sets" then
			ui.expButtons[i]:Show()
		else
			ui.expButtons[i]:Hide()
		end
	end
	if open == "sets" then
		P.PaintExpansions()
	end
end

-- What each top tab without a smaller row is for, in that row's place.
P.TAB_HINTS = {
	home = "What you have on. Click anything to change it.",
	sets = "Whole armour sets, one click to wear.",
	extra = "Wings, bags, trails and more, on top of your look.",
	glows = "Weapon enchant effects.",
	races = "Any race, with your own face or an NPC's.",
	items = "Any item, in any slot.",
	models = "Become any creature in the game.",
	specials = "Our own hand-made models. Click one to become it.",
	mounts = "A new look for whatever you ride.",
	wardrobe = "Your saved looks, on all your characters.",
	weather = "Weather and time of day, on your screen only.",
	hd = "The whole game in HD, switched with one click.",
	pvp = "Turn other players, enemies too, into sets or models while a spell or aura lasts.",
	fun = "Turn your whole group, friends or anyone into you, a dildo or any model, and change their mounts.",
}

-- The skin (14 Dec 2026, user's mockup docs\src\skin-mock.png, "carry the theme onto all our pages", built the way
-- pfUI's Xmas skin is: the picture cut into pieces). tools\build_skin.ps1 cuts the pieces at 1:1 into
-- media\art\skin.blp and writes their places to SkinData.lua (DmorphOctoSkin). Ends and corners are drawn at their
-- own size; only the 4 px middles are stretched, and those are single columns/rows, so nothing blurs.
P.SKIN_TEX = "Interface\\AddOns\\DmorphOcto\\media\\art\\skin"

-- A texture showing part of a piece: x0..x1, y0..y1 in the piece's own pixels (default all of it).
function P.Part(parent, key, layer, x0, x1, y0, y1)
	local s, size = DmorphOctoSkin[key], DmorphOctoSkin.size
	local t = parent:CreateTexture(nil, layer or "BORDER")
	t:SetTexture(P.SKIN_TEX)
	x0, x1, y0, y1 = x0 or 0, x1 or s[3], y0 or 0, y1 or s[4]
	t:SetTexCoord((s[1] + x0) / size, (s[1] + x1) / size, (s[2] + y0) / size, (s[2] + y1) / size)
	return t
end

-- A stretched middle: the inside 2 px of a 4 px wide (or high) piece, all one colour along the stretch.
function P.Stretch(parent, key, layer, across)
	local s = DmorphOctoSkin[key]
	if across then
		return P.Part(parent, key, layer, 1, 3, 0, s[4])
	end
	return P.Part(parent, key, layer, 0, s[3], 1, 3)
end

-- A 9-slice of a button or tab piece on frame f (its BACKGROUND layer, over the flat backdrop and under the label
-- and the hover wash): corners c x c at their own size, the 4 px middle columns stretched across.
function P.Nine(f, key, c)
	local s = DmorphOctoSkin[key]
	local w, h = s[3], s[4]
	local xs = { { 0, c }, { c + 1, c + 3 }, { w - c, w } }
	local ys = { { 0, c }, { c, h - c }, { h - c, h } }
	local parts = {}
	for row = 1, 3 do
		for col = 1, 3 do
			local t = P.Part(f, key, "BACKGROUND", xs[col][1], xs[col][2], ys[row][1], ys[row][2])
			-- Corners and edges: fixed size on their own side; the middles stretch between the corners.
			if col ~= 2 then
				t:SetWidth(c)
			end
			if row ~= 2 then
				t:SetHeight(c)
			end
			local v = row == 1 and "TOP" or (row == 3 and "BOTTOM" or "")
			local hz = col == 1 and "LEFT" or (col == 3 and "RIGHT" or "")
			if row == 2 and col == 2 then
				t:SetPoint("TOPLEFT", f, "TOPLEFT", c, -c)
				t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -c, c)
			elseif row == 2 then
				t:SetPoint("TOP" .. hz, f, "TOP" .. hz, 0, -c)
				t:SetPoint("BOTTOM" .. hz, f, "BOTTOM" .. hz, 0, c)
			elseif col == 2 then
				t:SetPoint(v .. "LEFT", f, v .. "LEFT", c, 0)
				t:SetPoint(v .. "RIGHT", f, v .. "RIGHT", -c, 0)
			else
				t:SetPoint(v .. hz, f, v .. hz, 0, 0)
			end
			table.insert(parts, t)
		end
	end
	return parts
end

function P.ShowNine(parts, on)
	if not parts then
		return
	end
	for i = 1, table.getn(parts) do
		if on then
			parts[i]:Show()
		else
			parts[i]:Hide()
		end
	end
end

-- The window: background, title bar (38 high), borders, the ornate corners, the emblem over the top-left corner and
-- the ribbon the notice sits on. Returns the notice's font string. Places are the mockup's, measured from its
-- window corner (x 24, y 112; the title bar's rows 132-145 are left out, so lower pieces move up 14).
function P.SkinWindow(f)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture(WHITE)
	bg:SetVertexColor(C.bg[1], C.bg[2], C.bg[3], 1)
	bg:SetAllPoints(f)
	local function Put(t, point, x, y, w, h)
		t:SetPoint(point, f, point, x, y)
		t:SetWidth(w)
		t:SetHeight(h)
		return t
	end
	-- title bar: ends at their own size, the middle stretched
	local tl = Put(P.Part(f, "titleL"), "TOPLEFT", 0, 0, 53, 38)
	local tr = Put(P.Part(f, "titleR"), "TOPRIGHT", 0, 0, 100, 38)
	local tm = P.Stretch(f, "titleM", "BORDER", true)
	tm:SetPoint("TOPLEFT", tl, "TOPRIGHT", 0, 0)
	tm:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT", 0, 0)
	-- borders between the title bar and the bottom border
	local el = P.Stretch(f, "edgeL", "BORDER")
	el:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -38)
	el:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 14)
	el:SetWidth(13)
	local er = P.Stretch(f, "edgeR", "BORDER")
	er:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -38)
	er:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 14)
	er:SetWidth(13)
	local eb = P.Stretch(f, "edgeB", "BORDER", true)
	eb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
	eb:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
	eb:SetHeight(14)
	-- the frame (1 Jan 2027, the user's art, tools\build_corners.ps1): one corner picture turned four ways, and its
	-- even last columns stretched between the corners, so it runs round the window without a seam. 6 px outside the
	-- window; the corners reach 18 px in over their first 79 px, so everything keeps clear of them.
	local OUT, SIZE, BAR = 6, 116, 32 / 256
	local function Piece(u0, u1, v0, v1)
		local t = f:CreateTexture(nil, "ARTWORK")
		t:SetTexture(P.OWN_ART .. "corner")
		t:SetTexCoord(u0, u1, v0, v1)
		return t
	end
	local tc = Put(Piece(0, 1, 0, 1), "TOPLEFT", -OUT, OUT, SIZE, SIZE)
	local tr2 = Put(Piece(1, 0, 0, 1), "TOPRIGHT", OUT, OUT, SIZE, SIZE)
	local bc = Put(Piece(0, 1, 1, 0), "BOTTOMLEFT", -OUT, -OUT, SIZE, SIZE)
	local br = Put(Piece(1, 0, 1, 0), "BOTTOMRIGHT", OUT, -OUT, SIZE, SIZE)
	ui.corners = { TOPLEFT = tc, TOPRIGHT = tr2, BOTTOMLEFT = bc, BOTTOMRIGHT = br }
	local function Bar(t, p1, c1, r1, p2, c2, r2, across)
		t:SetPoint(p1, c1, r1, 0, 0)
		t:SetPoint(p2, c2, r2, 0, 0)
		if across then
			t:SetHeight(SIZE * BAR)
		else
			t:SetWidth(SIZE * BAR)
		end
	end
	local a, z = 249 / 256, 253 / 256
	Bar(Piece(a, z, 0, BAR), "TOPLEFT", tc, "TOPRIGHT", "TOPRIGHT", tr2, "TOPLEFT", true)
	Bar(Piece(a, z, BAR, 0), "BOTTOMLEFT", bc, "BOTTOMRIGHT", "BOTTOMRIGHT", br, "BOTTOMLEFT", true)
	Bar(Piece(0, BAR, a, z), "TOPLEFT", tc, "BOTTOMLEFT", "BOTTOMLEFT", bc, "TOPLEFT")
	Bar(Piece(BAR, 0, a, z), "TOPRIGHT", tr2, "BOTTOMRIGHT", "BOTTOMRIGHT", br, "TOPRIGHT")
	-- the ribbon (its own frame so it sits over the title bar), sized to the notice by P.FitRibbon
	local ribbon = CreateFrame("Frame", "DmorphOctoRibbon", f)
	ribbon:SetHeight(28)
	ribbon:SetPoint("TOP", f, "TOP", 10, -5)
	local rl = P.Part(ribbon, "ribbonL", "BORDER")
	rl:SetWidth(41)
	rl:SetHeight(28)
	rl:SetPoint("LEFT", ribbon, "LEFT", 0, 0)
	local rr = P.Part(ribbon, "ribbonR", "BORDER")
	rr:SetWidth(41)
	rr:SetHeight(28)
	rr:SetPoint("RIGHT", ribbon, "RIGHT", 0, 0)
	local rm = P.Stretch(ribbon, "ribbonM", "BORDER", true)
	rm:SetPoint("TOPLEFT", rl, "TOPRIGHT", 0, 0)
	rm:SetPoint("BOTTOMRIGHT", rr, "BOTTOMLEFT", 0, 0)
	local notice = Font(ribbon:CreateFontString("DmorphOctoTesting", "OVERLAY", "GameFontNormal"), 12, C.cream)
	notice:SetPoint("CENTER", ribbon, "CENTER", 1, 0)
	ui.ribbon = ribbon
	ui.notice = notice
	-- the emblem: over everything at the top-left corner (the user's star, tools\build_corners.ps1)
	local holder = CreateFrame("Frame", "DmorphOctoEmblem", f)
	holder:SetFrameLevel(f:GetFrameLevel() + 30)
	holder:SetWidth(70)
	holder:SetHeight(70)
	holder:SetPoint("CENTER", f, "TOPLEFT", 13, -13)
	local star = holder:CreateTexture(nil, "ARTWORK")
	star:SetTexture(P.OWN_ART .. "emblem")
	star:SetAllPoints(holder)
	return notice
end

-- The mockup's big purple button (ornamented ends at their own size, 39 high), over a plain one.
function P.BigButton(b)
	P.ShowNine(b.skin, false)
	b:SetHeight(39)
	local l = P.Part(b, "bigL", "BACKGROUND")
	l:SetWidth(19)
	l:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
	l:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
	local r = P.Part(b, "bigR", "BACKGROUND")
	r:SetWidth(18)
	r:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
	r:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
	local m = P.Stretch(b, "bigM", "BACKGROUND", true)
	m:SetPoint("TOPLEFT", l, "TOPRIGHT", 0, 0)
	m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 0, 0)
	b.label:SetFont(FONTS.bold or FONTS.friz, 14, "")
	b.label:SetTextColor(C.cream[1], C.cream[2], C.cream[3])
	return b
end

-- The ribbon as wide as its notice: the ends hold the ornaments, the words sit on the middle.
function P.FitRibbon()
	ui.ribbon:SetWidth(math.floor(ui.notice:GetStringWidth() + 0.5) + 82 + 14)
	-- in the middle of what's free between the title and the coffee button
	local left, right = 78 + DmorphOctoTitle:GetStringWidth(), W - 82 - 25 - 30
	ui.ribbon:ClearAllPoints()
	ui.ribbon:SetPoint("TOP", frame, "TOPLEFT", math.floor((left + right) / 2), -5)
end

function P.TabButton(name, text, size, key, parent)
	local tab = CreateFrame("Button", name, parent)
	Flat(tab, C.btn, C.line)
	tab.skinOn = P.Nine(tab, "tabOn", 10)
	tab.skinOff = P.Nine(tab, "tabOff", 10)
	tab.label = Font(tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), size, nil, true)
	tab.label:SetPoint("CENTER", tab, "CENTER", 0, 0)
	tab.label:SetText(text)
	Hover(tab, 0.18)
	tab.key = key
	tab:SetScript("OnClick", function()
		PlaySound("igCharacterInfoTab")
		ShowTab(this.key)
	end)
	return tab
end

-- The Party tricks and Triggers pages live in TricksUI.lua (this file is at Lua's 200-locals cap):
-- they get its helpers through DmorphOcto.UIP.
P.Lib = { Button = Button, Label = Label, EditBox = EditBox, Tooltip = Tooltip, HideTooltip = HideTooltip,
	Flat = Flat, Hover = Hover, Highlight = Highlight, OpenMenu = OpenMenu, SetStatus = SetStatus,
	SetEnabled = SetEnabled, Font = Font, List = List, C = C, ui = ui, PAGE_W = PAGE_W, PAGE_H = PAGE_H,
	ROW_HEIGHT = ROW_HEIGHT, WHITE = WHITE, NewView = NewView, LoadView = LoadView, TickView = TickView,
	Morph = Morph, FONTS = FONTS }
M.UIP = P

local function BuildTabs()
	ui.subParents = {}
	local TOP_Y, SUB_Y = -42, -202
	local top = {}
	for i = 1, table.getn(TABS) do
		local info = TABS[i]
		local tab = P.TabButton("DmorphOctoTab" .. (info.name or info.text), info.text, info.group and 11 or 12, info.key, frame)
		tab:SetHeight(info.group and 22 or 26)
		ui.tabs[info.key] = tab
		if not info.group then
			table.insert(top, tab)
		end
		local page = CreateFrame("Frame", "DmorphOctoPage" .. (info.name or info.text), frame)
		page:SetPoint("TOPLEFT", frame, "TOPLEFT", PAGE_X, PAGE_Y)
		page:SetWidth(PAGE_W)
		page:SetHeight(PAGE_H)
		Flat(page, C.panel, C.line)
		page:Hide()
		ui.pages[info.key] = page
	end
	-- Each top tab as wide as its name, the room left shared out evenly.
	local count, used = table.getn(top), 0
	for i = 1, count do
		used = used + top[i].label:GetStringWidth()
	end
	local pad = math.floor((PAGE_W - (count - 1) * TAB_GAP - used) / count)
	local x = PAGE_X
	for i = 1, count do
		local width = math.floor(top[i].label:GetStringWidth() + pad)
		top[i]:SetWidth(width)
		top[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", x, TOP_Y)
		x = x + width + TAB_GAP
	end
	-- The smaller row: the parent's own page first, then its group.
	for parentIndex = 1, table.getn(TABS) do
		local parent = TABS[parentIndex]
		local kids = {}
		for i = 1, table.getn(TABS) do
			if TABS[i].group == parent.key then
				table.insert(kids, ui.tabs[TABS[i].key])
			end
		end
		if table.getn(kids) > 0 then
			local own = P.TabButton("DmorphOctoSub" .. parent.text, parent.text, 11, parent.key, frame)
			own:SetHeight(22)
			ui.subParents[parent.key] = own
			local sx = PAGE_X
			table.insert(kids, 1, own)
			for i = 1, table.getn(kids) do
				local width = math.floor(kids[i].label:GetStringWidth() + 22)
				kids[i]:SetWidth(width)
				kids[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", sx, SUB_Y)
				sx = sx + width + TAB_GAP
			end
		end
	end
	P.BuildBanner()
	P.BuildHomePage(ui.pages.home)
	BuildModelsPage(ui.pages.models)
	P.BuildSpecialsPage(ui.pages.specials)
	BuildMountsPage(ui.pages.mounts)
	BuildFavouritesPage(ui.pages.favourites)
	BuildRacesPage(ui.pages.races)
	BuildGlowsPage(ui.pages.glows)
	P.BuildExtraPage(ui.pages.extra)
	BuildItemsPage(ui.pages.items)
	BuildSlutmogPage(ui.pages.slutmog)
	BuildSetsPage(ui.pages.sets)
	BuildWardrobePage(ui.pages.wardrobe)
	BuildWeatherPage(ui.pages.weather)
	P.BuildHdPage(ui.pages.hd)
	P.BuildPvPPage(ui.pages.pvp)
	P.BuildFunPage(ui.pages.fun)
	P.BuildTricksPage(ui.pages.tricks)
	P.BuildTriggersPage(ui.pages.triggers)
end

-- Sharing (Share.lua): whether others see your morph and you see theirs.
local function ShareMenu()
	local sharing, seeing = M.GetShareStatus()
	local options = {
		{ text = "Others see my morph", key = "share", checked = sharing },
		{ text = "I see their morphs", key = "see", checked = seeing },
		-- (4.1.0) user: "WE CAN PUT OPTIONS SHARE PARTY TRICKS SHARE PVP IN THE DROP DOWN"
		{ text = "Share my party tricks", key = "tricks", checked = M.GetShareTricks and M.GetShareTricks() },
		{ text = "Share my PvP + Fun rules", key = "rules", checked = M.GetShareRules and M.GetShareRules() },
		-- (4.4.0) user: "can be turned off in share options"
		{ text = "Share + see target morphs", key = "targets", checked = M.GetShareTargets and M.GetShareTargets() },
	}
	OpenMenu(this, options, function(option)
		if option.key == "share" then
			SetStatus(M.SetSharing(not sharing))
		elseif option.key == "tricks" then
			SetStatus(M.SetShareTricks(not M.GetShareTricks()))
		elseif option.key == "rules" then
			SetStatus(M.SetShareRules(not M.GetShareRules()))
		elseif option.key == "targets" then
			SetStatus(M.SetShareTargets(not M.GetShareTargets()))
		else
			SetStatus(M.SetSeeing(not seeing))
		end
	end, true)
end

-- Setup check (M.GetSetupReport): a footer button that says whether morphing
-- works, and a panel with each part DMorph uses and how to fix what doesn't.
local CHECK_COLOURS = { ok = { 0.2, 1, 0.6 }, bad = { 1, 0.33, 0.33 }, off = { 0.6, 0.6, 0.6 } }
local CHECK_WORDS = { ok = "OK", bad = "Not working", off = "Not running" }

local function UpdateSetupButton()
	if not ui.setupButton then
		return
	end
	-- The helper's version shows on the button: an old one needs the installer.
	local helper, wanted = M.GetHelperVersion()
	if not M.HasMorphAPI() then
		ui.setupButton:SetText("|cffff5555Setup: fix me|r")
	elseif helper and helper < wanted then
		ui.setupButton:SetText("|cffffcc00Old helper v" .. helper .. ": fix|r")
	elseif helper then
		ui.setupButton:SetText("|cff33ff99Setup OK|r |cffccccccHelper v" .. helper .. "|r")
	else
		ui.setupButton:SetText("|cff33ff99Setup OK|r |cff999999No helper|r")
	end
end

local function FillSetupPanel()
	local report = M.GetSetupReport()
	if M.HasMorphAPI() then
		ui.setupSummary:SetText("|cff33ff99Morphing works.|r The optional parts below add extras.")
	else
		ui.setupSummary:SetText("|cffff5555Morphing doesn't work yet.|r Follow the VanillaHelpers line, then press Check again.")
	end
	for i = 1, table.getn(ui.setupRows) do
		local row, entry = ui.setupRows[i], report[i]
		if entry then
			local colour = CHECK_COLOURS[entry.state]
			row.name:SetText(entry.name)
			row.state:SetText(CHECK_WORDS[entry.state])
			row.state:SetTextColor(colour[1], colour[2], colour[3])
			row.text:SetText(entry.text)
		else
			row.name:SetText("")
			row.state:SetText("")
			row.text:SetText("")
		end
	end
	UpdateSetupButton()
	P.PaintPopWatch()
	if ui.popReport then
		ui.popReport:Hide()
		ui.popReportHint:Hide()
	end
end

local function ShowSetupPanel()
	FillSetupPanel()
	ui.setupPanel:Show()
end

local function BuildSetupPanel()
	local panel = CreateFrame("Frame", "DmorphOctoSetup", frame)
	panel:Hide()
	panel:SetWidth(580)
	panel:SetHeight(416)
	panel:SetPoint("CENTER", frame, "CENTER", 0, 10)
	panel:SetFrameLevel(frame:GetFrameLevel() + 30)
	panel:EnableMouse(true)
	Flat(panel, C.panel, C.accent)
	Label(panel, "DMorph setup check", "GameFontNormalLarge", 16, -14)
	ui.setupSummary = Label(panel, "", "GameFontHighlight", 16, -40, "DmorphOctoSetupSummary")
	ui.setupRows = {}
	for i = 1, 4 do
		local y = -68 - (i - 1) * 60
		local row = {}
		row.name = Label(panel, "", "GameFontNormal", 16, y, "DmorphOctoSetupName" .. i)
		row.state = Label(panel, "", "GameFontHighlight", 140, y, "DmorphOctoSetupState" .. i)
		row.text = Label(panel, "", "GameFontHighlightSmall", 16, y - 18, "DmorphOctoSetupText" .. i)
		row.text:SetWidth(548)
		row.text:SetHeight(38)
		row.text:SetJustifyV("TOP")
		ui.setupRows[i] = row
	end
	-- 3.2.3 (user: "the popwatcher easily enabled by anybody so they can send me reports"):
	-- Pop watch names each whole-character pop in chat; Copy pop report puts the latest in a
	-- selected text box (Ctrl+C) to paste into a message.
	Label(panel, "Character popping?", "GameFontNormal", 16, -312)
	ui.popWatchButton = Button(panel, "", 150, 160, -308, function()
		SetStatus(M.SetPopWatch(not M.GetPopWatch())) -- not a morph: no click gate
		P.PaintPopWatch()
	end, "DmorphOctoSetupPopWatch")
	ui.popWatchButton:SetScript("OnEnter", function()
		Tooltip(this, "Pop watch", "Names every whole-character pop in chat as it happens, with what caused it.",
			"Stays on until you turn it off.", "Then use Copy pop report and send the text.")
	end)
	ui.popWatchButton:SetScript("OnLeave", HideTooltip)
	Button(panel, "Copy pop report", 130, 316, -308, function()
		ui.popReport:SetText(M.GetPopReport())
		ui.popReport:Show()
		ui.popReport:SetFocus()
		ui.popReport:HighlightText()
		ui.popReportHint:Show()
	end, "DmorphOctoSetupPopCopy")
	ui.popReport = EditBox(panel, "DmorphOctoSetupPopReport", 548, 16, -336, 2000)
	ui.popReport:SetScript("OnEditFocusGained", function()
		this:HighlightText()
	end)
	ui.popReport:Hide()
	ui.popReportHint = Label(panel, "Press Ctrl+C to copy, then paste it into your message.", "GameFontDisableSmall", 16, -360)
	ui.popReportHint:Hide()
	Button(panel, "Check again", 110, 16, -382, FillSetupPanel, "DmorphOctoSetupRecheck")
	Label(panel, "/dmorph check prints this in chat.", "GameFontDisableSmall", 140, -387)
	Button(panel, "Close", 80, 484, -382, function()
		ui.setupPanel:Hide()
	end, "DmorphOctoSetupClose")
	ui.setupPanel = panel
end

function P.PaintPopWatch()
	if not ui.popWatchButton then
		return
	end
	if not M.HasPopLog() then
		ui.popWatchButton:SetText("|cff999999Pop watch: needs v26|r")
	elseif M.GetPopWatch() then
		ui.popWatchButton:SetText("|cff33ff99Pop watch: on|r")
	else
		ui.popWatchButton:SetText("Pop watch: off")
	end
end

-- The window closes. (Outside Build: Lua 5.0 allows 32 upvalues a function.)
function P.OnWindowHide()
	P.Coffee.box:Hide()
	PlaySound("igCharacterInfoClose")
	P.EndGlowPreview()
	-- The try-on boxes load your character afresh next time.
	for _, box in pairs(ui.boxes) do
		box.loaded, box.dressed = nil, nil
	end
	ui.menu:Hide()
	-- A click still waiting at the gate is applied now.
	local nextCall = ui.gateNext
	ui.gateBusy, ui.gateNext = nil, nil
	if nextCall then
		Morph(nextCall[1], nextCall[2], nextCall[3])
	end
end

-- The coffee button (25 Dec 2026) -----------------------------------------------

-- In the title bar, left of the X. Icon (media\coffee.tga), place, words and link are the same in DMorph, UpsiUI and
-- OctoBG (modules\Coffee.lua): change them together. The mouse-over is an own big panel (the game's tooltip has one
-- small size); a click opens a small box with the link. Nothing opens or prints by itself: the game can't open a
-- browser, so the link is copied (ClassicAPI's CopyToClipboard) or marked for Ctrl+C.
P.Coffee = {
	LINK = "https://buymeacoffee.com/bdot89",
	ICON = "Interface\\AddOns\\DmorphOcto\\media\\coffee",
	-- The maker's busiest hours in UTC (winter; an hour earlier in summer), shown in the player's own clock. Worked out
	-- on this PC, nothing is asked or sent.
	FROM = 20, TO = 24,
}

-- The active hours as text, and true while it is that time now.
function P.Coffee.Active()
	local here, utc, month = date("%H:%M"), date("!%H:%M"), tonumber(date("!%m"))
	local _, _, h, m = strfind(here or "", "^(%d+):(%d+)")
	local _, _, uh, um = strfind(utc or "", "^(%d+):(%d+)")
	if not (h and uh and month) then
		return "Active and replying all day"
	end
	local now = h * 60 + m
	local off = now - (uh * 60 + um) - ((month > 3 and month < 11) and 60 or 0)
	local from = math.mod(P.Coffee.FROM * 60 + off + 2880, 1440)
	local to = math.mod(P.Coffee.TO * 60 + off + 2880, 1440)
	local hours = format("%02d:%02d - %02d:%02d", math.floor(from / 60), math.mod(from, 60), math.floor(to / 60), math.mod(to, 60))
	return "Active and replying all day, most of all " .. hours,
		math.mod(now - from + 1440, 1440) < math.mod(to - from + 1440, 1440)
end

-- What the mouse-over says: text (or a function giving it, green while its second answer is true), size, colour, room above.
P.Coffee.HOVER = {
	{ "Support our projects!", 22, { 1, 0.87, 0 } },
	{ "Support your future!", 18, { 1, 1, 1 } },
	{ "Highly active!", 15, { 0.55, 0.9, 0.55 }, 8 },
	{ "Fast response to requests!", 15, { 0.55, 0.9, 0.55 } },
	{ "Even faster bug fixing!", 15, { 0.55, 0.9, 0.55 } },
	{ "About 530 hours of work on all my add-ons", 15, { 1, 1, 1 }, 8 },
	{ P.Coffee.Active, 15, { 1, 1, 1 } },
	{ "Look at our page for future projects!", 15, { 1, 0.87, 0 }, 8 },
	{ "DMorph is free and stays free.", 12, { 0.75, 0.77, 0.82 }, 8 },
	{ "Click if you would like to support it.", 12, { 0.75, 0.77, 0.82 } },
}

-- An untinted coffee icon.
function P.Coffee.Icon(parent, size, layer)
	local t = parent:CreateTexture(nil, layer or "ARTWORK")
	t:SetTexture(P.Coffee.ICON)
	t:SetWidth(size)
	t:SetHeight(size)
	return t
end

-- Laid out at every mouse-over: the hours change with the clock, and the panel is as wide as its longest line.
function P.Coffee.ShowHover()
	local hover = P.Coffee.hover
	local y, wide = 14, 0
	for i = 1, table.getn(P.Coffee.HOVER) do
		local line, fs = P.Coffee.HOVER[i], hover.lines[i]
		local x = i <= 2 and 82 or 14
		local text, on = line[1], nil
		if type(text) == "function" then
			text, on = text()
		end
		local col = on and P.Coffee.HOVER[3][3] or line[3]
		fs:SetText(text)
		fs:SetTextColor(col[1], col[2], col[3])
		y = y + (line[4] or 0)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", hover, "TOPLEFT", x, -y)
		wide = math.max(wide, x + (fs:GetStringWidth() or 0))
		y = y + line[2] + 7
		if i == 2 then
			y = math.max(y, 76) -- below the icon
		end
	end
	hover:SetWidth(math.max(330, math.ceil(wide) + 14))
	hover:SetHeight(y + 7)
	hover:Show()
end

-- The link on the clipboard, or marked for Ctrl+C.
function P.Coffee.Copy()
	local box = P.Coffee.box
	local ok, n
	if CopyToClipboard then
		ok, n = pcall(CopyToClipboard, P.Coffee.LINK)
	end
	box.link:SetFocus()
	box.link:HighlightText()
	if ok and n and n ~= 0 then
		box.said:SetText("Copied. Paste it in your browser with Ctrl+V.")
		box.said:SetTextColor(0.55, 0.9, 0.55)
	else
		box.said:SetText("Press Ctrl+C, then paste it in your browser.")
		box.said:SetTextColor(C.text[1], C.text[2], C.text[3])
	end
end

function P.Coffee.Build(close)
	local button = CreateFrame("Button", "DmorphOctoCoffee", frame)
	button:SetWidth(22)
	button:SetHeight(22)
	button:SetFrameLevel(close:GetFrameLevel() + 1)
	button:SetPoint("RIGHT", close, "LEFT", -8, 0)
	P.Coffee.Icon(button, 22):SetAllPoints(button)
	local glow = P.Coffee.Icon(button, 22, "HIGHLIGHT")
	glow:SetAllPoints(button)
	glow:SetBlendMode("ADD")
	glow:SetAlpha(0.35)

	-- the mouse-over
	local hover = CreateFrame("Frame", "DmorphOctoCoffeeHover", frame)
	hover:Hide()
	hover:SetFrameStrata("TOOLTIP")
	hover:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -6)
	Flat(hover, C.panel, C.accent)
	P.Coffee.Icon(hover, 56):SetPoint("TOPLEFT", hover, "TOPLEFT", 14, -14)
	hover.lines = {}
	for i = 1, table.getn(P.Coffee.HOVER) do
		local line = P.Coffee.HOVER[i]
		-- (Font draws one point larger than asked)
		hover.lines[i] = Font(hover:CreateFontString(nil, "OVERLAY", "GameFontNormal"), line[2] - 1, line[3], i <= 2)
	end
	P.Coffee.hover = hover

	-- the box a click opens
	local box = CreateFrame("Frame", "DmorphOctoCoffeeBox", frame)
	box:Hide()
	box:SetFrameStrata("FULLSCREEN_DIALOG")
	box:SetWidth(440)
	box:SetHeight(210)
	box:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -6)
	box:EnableMouse(true)
	Flat(box, C.panel, C.accent)
	P.Coffee.Icon(box, 40):SetPoint("TOPLEFT", box, "TOPLEFT", 12, -10)
	local title = Font(box:CreateFontString(nil, "OVERLAY", "GameFontNormal"), 19, C.cream, true)
	title:SetPoint("TOPLEFT", box, "TOPLEFT", 60, -21)
	title:SetText("Enjoying DMorph?")
	local text = Font(box:CreateFontString(nil, "OVERLAY", "GameFontNormal"), 13)
	text:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -60)
	text:SetWidth(412)
	text:SetJustifyH("LEFT")
	text:SetText("I make my add-ons in my free time, and they are free and will stay free. If they make your game better, "
		.. "a coffee helps me keep building and fixing them. Thank you for your support!")
	local link = EditBox(box, "DmorphOctoCoffeeLink", 312, 14, -152, 80)
	link:SetHeight(24)
	link:SetFont(UIFont(), 13, "")
	link:SetText(P.Coffee.LINK)
	link:SetScript("OnTextChanged", function() -- to copy from, not to type in
		if this:GetText() ~= P.Coffee.LINK then
			this:SetText(P.Coffee.LINK)
			this:HighlightText()
		end
	end)
	link:SetScript("OnEscapePressed", function()
		P.Coffee.box:Hide()
	end)
	box.link = link
	local copy = Button(box, "Copy link", 92, 334, -152, P.Coffee.Copy, "DmorphOctoCoffeeCopy")
	copy:SetHeight(24)
	copy.label:SetFont(FONTS.bold or FONTS.friz, 13, "")
	box.said = Font(box:CreateFontString("DmorphOctoCoffeeSaid", "OVERLAY", "GameFontNormal"), 12, C.dim)
	box.said:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 14, 12)
	box:SetScript("OnHide", function()
		P.Coffee.box.link:ClearFocus()
		this:Hide() -- closed with the window: not open again with it
	end)
	P.Coffee.box = box

	button:SetScript("OnEnter", function()
		if not P.Coffee.box:IsShown() then
			P.Coffee.ShowHover()
		end
	end)
	button:SetScript("OnLeave", function()
		P.Coffee.hover:Hide()
	end)
	button:SetScript("OnHide", function()
		P.Coffee.hover:Hide()
	end)
	button:SetScript("OnClick", function()
		if P.Coffee.box:IsShown() then
			P.Coffee.box:Hide()
			return
		end
		P.Coffee.hover:Hide()
		P.Coffee.box.said:SetText("Copy the link and open it in your browser.")
		P.Coffee.box.said:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
		P.Coffee.box:Show()
	end)
end

local function Build()
	frame = CreateFrame("Frame", "DmorphOctoFrame", UIParent)
	frame:Hide()
	frame:SetWidth(W)
	frame:SetHeight(H)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	frame:SetFrameStrata("DIALOG")
	frame:SetScale(Prefs().scale)
	-- (the skin draws the window: P.SkinWindow)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function()
		this:StartMoving()
	end)
	frame:SetScript("OnDragStop", function()
		this:StopMovingOrSizing()
	end)
	frame:SetScript("OnShow", function()
		PlaySound("igCharacterInfoOpen")
		UpdateSetupButton()
		if not M.HasMorphAPI() then
			-- Nothing can morph: show what's wrong and how to fix it straight away.
			SetStatus(false, M.MissingAPI())
			ShowSetupPanel()
		end
		ShowTab(currentTab)
		ShowArt()
		UpdatePlate()
		RequestPreview()
	end)
	frame:SetScript("OnHide", P.OnWindowHide)
	frame:SetScript("OnUpdate", function()
		this.sincePoll = (this.sincePoll or 0) + arg1
		if this.sincePoll > 1 then
			this.sincePoll = 0
			Poll()
		end
	end)
	-- Shapeshifts, zoning and the like rebuild your model.
	frame:RegisterEvent("UNIT_MODEL_CHANGED")
	frame:SetScript("OnEvent", function()
		if arg1 == "player" then
			RequestPreview()
		end
	end)
	-- Escape closes the window.
	table.insert(UISpecialFrames, "DmorphOctoFrame")

	-- The frame, title bar, emblem, ribbon and close button: the skin (P.SkinWindow).
	local testing = P.SkinWindow(frame)
	local title = Font(frame:CreateFontString("DmorphOctoTitle", "OVERLAY", "GameFontNormal"), 16, C.cream, true)
	title:SetPoint("LEFT", frame, "TOPLEFT", 78, -20)
	title:SetText("DMorph for OctoWoW")
	testing:SetText("Still being bug tested and tweaked. Extras mainly. Report broken textures to Upsilon")
	P.FitRibbon()
	local close = CreateFrame("Button", "DmorphOctoFrameClose", frame)
	close:SetWidth(25)
	close:SetHeight(26)
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -82, -7) -- left of the corner ornament
	P.Part(close, "close", "ARTWORK"):SetAllPoints(close)
	Hover(close, 0.3)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	P.Coffee.Build(close)

	ui.searchTimer = NewTimer()
	ui.previewTimer = NewTimer()
	ui.revealTimer = NewTimer()
	ui.gateTimer = NewTimer()
	ui.glowTimer = NewTimer()
	-- ClassicAPI's Model:SetDisplayInfo shows creatures by display ID.
	local probe = CreateFrame("Model", nil, frame)
	ui.canPreview = type(probe.SetDisplayInfo) == "function"
	probe:Hide()
	local player = CreateFrame("PlayerModel", nil, frame)
	ui.playerViews = ui.canPreview and type(player.SetDisplayInfo) == "function" or nil
	player:Hide()
	ui.menu = BuildMenu()

	BuildStage()
	BuildTabs()
	BuildGrip()

	ui.status = Label(frame, "", "GameFontHighlightSmall", 20, -597, "DmorphOctoFrameStatus")
	ui.status:SetWidth(320)
	ui.status:SetHeight(20)
	-- The footer: a thin line, setup, a hint, sharing, the version.
	local foot = frame:CreateTexture(nil, "ARTWORK")
	foot:SetTexture(WHITE)
	foot:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	foot:SetPoint("TOPLEFT", frame, "TOPLEFT", 13, -618)
	foot:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -13, -618)
	foot:SetHeight(1)
	ui.setupButton = Button(frame, "", 156, 84, -626, ShowSetupPanel, "DmorphOctoSetupButton")
	ui.setupButton:SetScript("OnEnter", function()
		local helper, wanted = M.GetHelperVersion()
		local line = "DmorphHelper: not running (optional)."
		if helper then
			line = "DmorphHelper: v" .. helper .. " running, v" .. wanted .. " comes with this DMorph."
		end
		Tooltip(this, "Setup check", "Whether VanillaHelpers and the optional client mods are running,",
			"and how to fix what isn't.", line)
	end)
	ui.setupButton:SetScript("OnLeave", HideTooltip)
	UpdateSetupButton()
	Label(frame, "DMorph users see each other's morphs. /dmorph help: commands.",
		"GameFontDisableSmall", 250, -632)
	BuildSetupPanel()
	local share = Button(frame, "Sharing", 80, W - 212, -626, ShareMenu, "DmorphOctoShare")
	share:SetScript("OnEnter", function()
		local _, _, known, morphed = M.GetShareStatus()
		Tooltip(this, "Sharing with DMorph users", "Who sees whose morph. Only friendly players can be morphed.",
			"DMorph users seen: " .. known .. " (" .. morphed .. " morphed).")
	end)
	share:SetScript("OnLeave", HideTooltip)
	-- (4.5.0) Language (Locale.lua): the game's or a picked one; the window redraws after /reload.
	local lang = Button(frame, "Language", 80, W - 298, -626, function()
		local L = DmorphOcto_L
		local options = {}
		for i = 1, table.getn(L.NAMES) do
			local code = L.NAMES[i][1]
			if code == "auto" or code == "enUS" or DmorphOcto_L.available[code] then
				table.insert(options, { text = L.NAMES[i][2], key = code, checked = L.GetSetting() == code })
			end
		end
		OpenMenu(this, options, function(option)
			SetStatus(L.Set(option.key))
		end, true)
	end, "DmorphOctoLanguage")
	lang:SetScript("OnEnter", function()
		Tooltip(this, "Language", "DMorph's language: the game's, or pick one.", "Type /reload after changing it.")
	end)
	lang:SetScript("OnLeave", HideTooltip)
	local version = Font(frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), 10, C.dim)
	version:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -84, -632)
	version:SetText("v" .. M.VERSION)
end

function M.ToggleUI()
	if not frame then
		Build()
	end
	if frame:IsVisible() then
		frame:Hide()
	else
		frame:Show()
	end
end

-- Opens the window on one tab (its key in TABS).
function M.OpenPage(key)
	if not frame then
		Build()
	end
	if not ui.pages[key] then
		return
	end
	if frame:IsVisible() then
		ShowTab(key)
	else
		currentTab = key
		frame:Show() -- its OnShow opens currentTab
	end
end

M.RegisterListener(RefreshAll)

-- /dmorph frametest [displayID] (2.21.6, simplified in 2.21.7): one display
-- five ways, for an in-game check of how this client draws a framed model.
-- The first run (19 Oct) showed that with a camera set, position and facing
-- are ignored. Now: A the full-body camera (type 1), B the portrait camera,
-- C / D the full-body camera zoomed out / in (scale 0.7 / 1.4), E no camera.
-- Top row facing 0, bottom row facing a quarter turn.
function P.FrameTest(args)
	local display = M.ParseID(args[1] or "") or 63568
	if not ui.canPreview then
		DEFAULT_CHAT_FRAME:AddMessage("DMorph frame test: 3D previews need ClassicAPI.")
		return
	end
	local test = DmorphOctoFrameTest
	if not test then
		test = CreateFrame("Frame", "DmorphOctoFrameTest", UIParent)
		test:SetFrameStrata("FULLSCREEN_DIALOG")
		test:SetWidth(5 * 150 + 20)
		test:SetHeight(2 * 170 + 50)
		test:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		Flat(test, C.bg, C.accent)
		test:EnableMouse(true)
		test.title = Font(test:CreateFontString(nil, "OVERLAY"), 13, C.gold)
		test.title:SetPoint("TOPLEFT", test, "TOPLEFT", 10, -8)
		local close = Button(test, "Close", 60, 5 * 150 + 20 - 70, -6, function()
			DmorphOctoFrameTest:Hide()
		end)
		close:SetHeight(18)
		test.cells = {}
		for row = 1, 2 do
			for col = 1, 5 do
				local cell = CreateFrame("Frame", nil, test)
				cell:SetWidth(144)
				cell:SetHeight(160)
				cell:SetPoint("TOPLEFT", test, "TOPLEFT", 10 + (col - 1) * 150, -36 - (row - 1) * 170)
				Flat(cell, C.card, C.line)
				local model = CreateFrame("Model", nil, cell)
				model:SetPoint("TOPLEFT", cell, "TOPLEFT", 2, -2)
				model:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -2, 16)
				local label = Font(cell:CreateFontString(nil, "OVERLAY"), 12, C.accent)
				label:SetPoint("BOTTOM", cell, "BOTTOM", 0, 2)
				label:SetText(string.sub("ABCDE", col, col) .. row)
				table.insert(test.cells, { model = model, col = col, row = row })
			end
		end
		local SCALES = { 1, 1, 0.7, 1.4, 1 }
		local CAMERAS = { 1, 0, 1, 1 }
		test:SetScript("OnUpdate", function()
			for i = 1, table.getn(this.cells) do
				local c = this.cells[i]
				if CAMERAS[c.col] then
					pcall(c.model.SetCamera, c.model, CAMERAS[c.col])
				end
				c.model:SetModelScale(SCALES[c.col])
				c.model:SetFacing(c.row == 2 and 1.5708 or 0)
			end
		end)
	end
	test.title:SetText("DMorph frame test: display " .. display .. " (" .. (M.GetDisplayName(display) or "?") .. ")")
	for i = 1, table.getn(test.cells) do
		local m = test.cells[i].model
		pcall(m.ClearModel, m)
		m:SetDisplayInfo(display)
		pcall(m.SetLight, m, 1, 0, 0, -0.7, -0.7, 0.7, 1, 1, 1, 0.8, 1, 1, 1)
	end
	test:Show()
end
M.commands.frametest = P.FrameTest

-- Minimap button ------------------------------------------------------------------

local function PlaceMinimapButton(button)
	local pos = M.GetAccount().minimap
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", pos.x, pos.y)
end

-- Keeps the button on the minimap's edge, pointing at the cursor. Plain
-- vectors instead of angles: the 1.12 trig functions' units vary by build.
local function DragMinimapButton()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = Minimap:GetCenter()
	x, y = x / scale - cx, y / scale - cy
	local length = math.sqrt(x * x + y * y)
	if length > 0 then
		local pos = M.GetAccount().minimap
		pos.x, pos.y = x / length * 80, y / length * 80
		PlaceMinimapButton(this)
	end
end

local function CreateMinimapButton()
	local account = M.GetAccount()
	local pos = account.minimap
	if type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number" then
		account.minimap = { x = -75, y = -27 }
	end
	local button = CreateFrame("Button", "DmorphOctoMinimapButton", Minimap)
	button:SetWidth(31)
	button:SetHeight(31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	local icon = button:CreateTexture(nil, "BACKGROUND")
	icon:SetTexture("Interface\\Icons\\Spell_Nature_Polymorph")
	icon:SetWidth(20)
	icon:SetHeight(20)
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 6, -5)
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetWidth(53)
	border:SetHeight(53)
	border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	highlight:SetBlendMode("ADD")
	highlight:SetAllPoints(button)
	button:SetScript("OnClick", M.ToggleUI)
	button:SetScript("OnDragStart", function()
		this:SetScript("OnUpdate", DragMinimapButton)
	end)
	button:SetScript("OnDragStop", function()
		this:SetScript("OnUpdate", nil)
	end)
	button:SetScript("OnEnter", function()
		GameTooltip:SetOwner(this, "ANCHOR_LEFT")
		GameTooltip:SetText("DMorph |cff33ff99(OctoWoW)|r")
		GameTooltip:AddLine("Click to open the morph window.", 1, 1, 1)
		GameTooltip:AddLine("Drag to move this button.", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	PlaceMinimapButton(button)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("VARIABLES_LOADED")
loader:SetScript("OnEvent", function()
	if not DmorphOctoMinimapButton then
		CreateMinimapButton()
	end
end)
