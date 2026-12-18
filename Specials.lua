-- Upsi's Specials (16 Dec 2026, user: "a section in dmorph for all our models we are making call it Upsi's
-- Specials! It shows in the UI next to the models tab"). Our own hand-made models (wowport hero pipeline,
-- merged into the DMorph core pack patch-Z-octo-core since 16 Dec): one card each with a turning preview. Click a card = become it.
-- A new model = one line in M.SPECIALS (display ID from heropack). UI.lua builds the page (BuildTabs) and hands
-- over its helpers as DmorphOcto.UIP.Lib, since that file is at Lua's 200-locals cap.

local M = DmorphOcto
local P = M.UIP
local L = P.Lib
local C, ui = L.C, L.ui

-- id = display ID, note = the card's line, colour = its stripe and name. A weapon card has item (virtual item ID) and slot
-- instead of id: the card wields it (M.SetItem) rather than turning you into a model.
M.SPECIALS = {
	{ id = 990951, name = "The Punisher", note = "Skull vest, long coat, no mercy.", colour = { 0.75, 0.8, 0.9 } },
	{ id = 990952, name = "Rosalynx", note = "The Pink Riot. Bounces when she moves.", colour = { 1, 0.45, 0.8 } },
	{ id = 990953, name = "Rastaman", note = "One love, and a cigar. His dreadlocks swing when he moves.", colour = { 0.95, 0.8, 0.2 } },
	{ id = 990954, name = "Borat", note = "Very nice! Great success.", colour = { 0.55, 0.85, 0.4 } },
	{ id = 990955, name = "Trump", note = "Blue suit, red tie, the hair.", colour = { 0.85, 0.2, 0.2 } },
	{ id = 990956, name = "Leonardo", note = "Leads with the blue mask. Shell on his back, scabbards too.", colour = { 0.25, 0.55, 1 } },
	{ id = 990957, name = "John Cena", note = "You can't see me. Chain and medal swing when he moves.", colour = { 0.35, 0.75, 0.35 } },
	{ id = 990958, name = "50 Cent", note = "Black cap, vest, desert camo. Get rich or die tryin'.", colour = { 0.85, 0.7, 0.3 } },
	{ id = 990959, name = "The Boss", note = "Fedora, cigar, leather vest. Puff on his cigar: Dance (/dance1), or /dmorph layer puff while walking.", colour = { 0.7, 0.35, 0.2 } },
	{ id = 990960, name = "Copzombie", note = "Zombie bobby: stab vest, chequered cap. His batons and pouch swing on his belt.", colour = { 0.45, 0.6, 0.35 } },
	{ id = 990961, name = "Slim Shady", note = "Bleached hair, hoodie, headphones. Full face rig, real fingers, every hero dance; his jacket hem, chain and hood strings swing.", colour = { 0.85, 0.85, 0.9 } },
}
M.SPECIAL_PACK = "patch-Z-octo-core.mpq" -- the DMorph core pack (Octo Installer, DMorph packs tab)

local byID = {}
for i = 1, table.getn(M.SPECIALS) do
	if M.SPECIALS[i].id then
		byID[M.SPECIALS[i].id] = M.SPECIALS[i]
	end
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

-- Whether you have this special on: its model, or for a weapon card its item in that slot.
local function IsOn(special)
	if special.item then
		local items = M.GetState().items
		return items and items[special.slot] == special.item
	end
	return special.id == Wearing()
end

local function CardLook(card)
	local line = C.line
	if card.hover then
		line = C.accent
	elseif IsOn(card.special) then
		line = C.gold
	end
	card:SetBackdropBorderColor(line[1], line[2], line[3], 1)
	if IsOn(card.special) then
		card.badge:Show()
	else
		card.badge:Hide()
	end
end

local function Become(special)
	if special.item then
		L.Morph(M.SetItem, special.slot, special.item)
	else
		L.Morph(M.SetDisplay, special.id)
	end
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
	if special.icon then
		-- a weapon card shows its icon: the preview only draws creature models
		local icon = cover:CreateTexture(nil, "ARTWORK")
		icon:SetTexture(special.icon)
		icon:SetWidth(64)
		icon:SetHeight(64)
		icon:SetPoint("CENTER", cover, "CENTER", 0, 0)
	end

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
	card.badge:SetText(special.item and "In your hand" or "You are this one")
	card.badge:Hide()

	local half = math.floor((width - 14) / 2)
	card.become = L.Button(text, (special.item and "Wield " or "Become ") .. special.name, width - 10, 5, -(height - 44), function()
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
	if special.item then
		card.dance:Hide()
	end
	card.back = L.Button(text, special.item and "Put it away" or "Back to me", half, width - 5 - half, -(height - 22), function()
		if special.item then
			L.Morph(M.SetItem, special.slot, 0)
		else
			L.Morph(M.ResetModel)
		end
	end, "DmorphOctoSpecial" .. i .. "Back")

	card:SetScript("OnClick", function()
		Become(this.special)
	end)
	card:SetScript("OnEnter", function()
		this.hover = true
		CardLook(this)
		if this.special.item then
			L.Tooltip(this, this.special.name, "Ranged slot, item " .. this.special.item, "Click to wield it. Throw with a real thrown weapon equipped.")
		else
			L.Tooltip(this, this.special.name, "Display ID " .. this.special.id, "Click to become it.")
		end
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
	foot:SetText("Comes with the DMorph core pack (Octo Installer, DMorph packs tab). Others see you as one if they have it too.")
end

function P.RefreshSpecials()
	local cards = ui.specialCards or {}
	for i = 1, table.getn(cards) do
		local card = cards[i]
		if card.special.id and card.view.displayID ~= card.special.id then
			L.LoadView(card.view, card.special.id)
		end
		local wearing = IsOn(card.special)
		L.SetEnabled(card.dance, wearing)
		L.SetEnabled(card.back, wearing)
		CardLook(card)
	end
end
