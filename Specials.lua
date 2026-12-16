-- Upsi's Specials (16 Dec 2026, user: "a section in dmorph for all our models we are making call it Upsi's
-- Specials! It shows in the UI next to the models tab"). Our own hand-made models (wowport hero pipeline,
-- Data\patch-Z-octo-zhero.mpq): one card each with a turning preview. Click a card = become it.
-- A new model = one line in M.SPECIALS (display ID from heropack). UI.lua builds the page (BuildTabs) and hands
-- over its helpers as DmorphOcto.UIP.Lib, since that file is at Lua's 200-locals cap.

local M = DmorphOcto
local P = M.UIP
local L = P.Lib
local C, ui = L.C, L.ui

-- id = display ID, note = the card's line, colour = its stripe and name.
M.SPECIALS = {
	{ id = 990950, name = "Spider-Man", note = "Web-slinger, with his own voice lines.", colour = { 1, 0.25, 0.25 } },
	{ id = 990951, name = "The Punisher", note = "Skull vest, long coat, no mercy.", colour = { 0.75, 0.8, 0.9 } },
	{ id = 990952, name = "Rosalynx", note = "The Pink Riot. Bounces when she moves.", colour = { 1, 0.45, 0.8 } },
}
M.SPECIAL_PACK = "patch-Z-octo-zhero.mpq"

local byID = {}
for i = 1, table.getn(M.SPECIALS) do
	byID[M.SPECIALS[i].id] = M.SPECIALS[i]
end

-- The special's name, or nil (GetDisplayName and Share.lua ask this: they aren't in the model list).
function M.SpecialName(displayID)
	local special = byID[displayID or 0]
	return special and special.name
end

local GAP, TOP, FOOT = 8, 8, 26

local function Wearing()
	return M.GetState().display
end

local function CardLook(card)
	local line = C.line
	if card.hover then
		line = C.accent
	elseif card.special.id == Wearing() then
		line = C.gold
	end
	card:SetBackdropBorderColor(line[1], line[2], line[3], 1)
	if card.special.id == Wearing() then
		card.badge:Show()
	else
		card.badge:Hide()
	end
end

local function Become(special)
	L.Morph(M.SetDisplay, special.id)
end

local function Card(page, i, count)
	local special = M.SPECIALS[i]
	local cols = math.min(count, 4)
	local width = math.floor((L.PAGE_W - 2 * GAP - (cols - 1) * GAP) / cols)
	local rows = math.ceil(count / cols)
	local height = math.floor((L.PAGE_H - TOP - FOOT - (rows - 1) * GAP) / rows)
	local col, row = math.mod(i - 1, cols), math.floor((i - 1) / cols)
	local colour = special.colour or C.accent
	local card = CreateFrame("Button", "DmorphOctoSpecial" .. i, page)
	card:SetWidth(width)
	card:SetHeight(height)
	card:SetPoint("TOPLEFT", page, "TOPLEFT", GAP + col * (width + GAP), -TOP - row * (height + GAP))
	L.Flat(card, C.card, C.line)
	card.special = special
	local base = card:GetFrameLevel()

	-- Model: loads under the cover (+2), shown above it (+3) once loaded; text and buttons on +5.
	card.view = L.NewView(card, "DmorphOctoSpecial" .. i .. "Model", base + 1, base + 3, (width - 10) / (height - 130))
	card.view.model:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -58)
	card.view.model:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -5, 62)
	local cover = CreateFrame("Frame", nil, card)
	cover:SetFrameLevel(base + 2)
	cover:SetAllPoints(card.view.model)
	local shade = cover:CreateTexture(nil, "BACKGROUND")
	shade:SetAllPoints(cover)
	shade:SetTexture(L.WHITE)
	shade:SetGradientAlpha("VERTICAL", 0.04, 0.035, 0.06, 1, colour[1] * 0.25, colour[2] * 0.25, colour[3] * 0.25, 1)

	local text = CreateFrame("Frame", nil, card)
	text:SetFrameLevel(base + 5)
	text:SetAllPoints(card)
	local stripe = text:CreateTexture(nil, "ARTWORK")
	stripe:SetTexture(L.WHITE)
	stripe:SetVertexColor(colour[1], colour[2], colour[3], 0.9)
	stripe:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
	stripe:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
	stripe:SetHeight(4)
	card.title = L.Font(text:CreateFontString("DmorphOctoSpecial" .. i .. "Name", "OVERLAY", "GameFontNormal"), 18, colour, true)
	card.title:SetFont(L.FONTS.title, 20, "")
	card.title:SetTextColor(colour[1], colour[2], colour[3])
	card.title:SetPoint("TOP", card, "TOP", 0, -12)
	card.title:SetText(special.name)
	card.note = L.Font(text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 10, C.dim)
	card.note:SetPoint("TOP", card, "TOP", 0, -36)
	card.note:SetWidth(width - 12)
	card.note:SetText(special.note or "")
	card.badge = L.Font(text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 11, C.gold, true)
	card.badge:SetPoint("BOTTOM", card, "BOTTOM", 0, 48)
	card.badge:SetText("You are this one")
	card.badge:Hide()

	local half = math.floor((width - 14) / 2)
	card.become = L.Button(text, "Become " .. special.name, width - 10, 5, -(height - 44), function()
		Become(special)
	end, "DmorphOctoSpecial" .. i .. "Become")
	card.dance = L.Button(text, "Dance", half, 5, -(height - 22), function()
		if DmorphOcto_Dances then
			DmorphOcto_Dances.Play(1)
		end
	end, "DmorphOctoSpecial" .. i .. "Dance")
	card.dance:SetScript("OnEnter", function()
		L.Tooltip(this, "Dance", "Plays the breakdance (also /dance1). Move, cast or /dance0 to stop.",
			"Needs DmorphHelper v40. Plain /dance works too.")
	end)
	card.dance:SetScript("OnLeave", L.HideTooltip)
	card.back = L.Button(text, "Back to me", half, width - 5 - half, -(height - 22), function()
		L.Morph(M.ResetModel)
	end, "DmorphOctoSpecial" .. i .. "Back")

	card:SetScript("OnClick", function()
		Become(this.special)
	end)
	card:SetScript("OnEnter", function()
		this.hover = true
		CardLook(this)
		L.Tooltip(this, this.special.name, "Display ID " .. this.special.id, "Click to become it.")
	end)
	card:SetScript("OnLeave", function()
		this.hover = nil
		CardLook(this)
		L.HideTooltip()
	end)
	card:SetScript("OnUpdate", function()
		L.TickView(this.view, arg1, true)
	end)
	return card
end

function P.BuildSpecialsPage(page)
	ui.specialCards = {}
	local count = table.getn(M.SPECIALS)
	for i = 1, count do
		ui.specialCards[i] = Card(page, i, count)
	end
	local foot = L.Font(page:CreateFontString("DmorphOctoSpecialsNote", "OVERLAY", "GameFontNormalSmall"), 10, C.dim)
	foot:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", GAP + 2, 8)
	foot:SetWidth(L.PAGE_W - 2 * GAP)
	foot:SetJustifyH("LEFT")
	foot:SetText("Needs the Upsi's Specials pack (Data\\" .. M.SPECIAL_PACK .. "). Others see you as one only if they have it too.")
end

function P.RefreshSpecials()
	local cards = ui.specialCards or {}
	for i = 1, table.getn(cards) do
		local card = cards[i]
		if card.view.displayID ~= card.special.id then
			L.LoadView(card.view, card.special.id)
		end
		local wearing = card.special.id == Wearing()
		L.SetEnabled(card.dance, wearing)
		L.SetEnabled(card.back, wearing)
		CardLook(card)
	end
end
