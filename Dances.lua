-- Dances (16 Dec 2026, user: "/dance1"): /dance1 .. /dance10 play extra dance clips on hero models.
-- The clips sit in animation slots no player model uses (Custom0-3 = 153-156), put there by wowport
-- `heroanim` (Mixamo clips retargeted to the HumanMale skeleton). DmorphHelper v40's
-- DmorphHelper_PlayAnim(unit, id) plays one through the game's own one-shot emote player (0x5FE2F0),
-- on this screen only and without chat text. A clip is replayed each time it ends until you move, cast,
-- fight or type /dance0. Models without the clip fall back to standing.
local D = {}
DmorphOcto_Dances = D

-- anim = animation ID in the hero models, len = clip length in seconds (from heroanim's output)
D.LIST = {
	-- (16 Dec, user: "make the dances short and looped ... 15 sec max") every clip is now the best-looping stretch of its
	-- take, at most 15 s, its end blended into its start (wowport hero/anim/loopcut.py -> hero/anim/cut). Same clips on the
	-- Punisher and the Rastaman. /flex (anim 82) is the Rokoko Triceps_pop cut to 8.0 s the same way.
	{ anim = 153, len = 2.1, name = "Breakdance Uprock" },
	{ anim = 154, len = 19.3, name = "Macho Walk" },
	-- /dance5-10 use IDs that only ships, corpses or despawning creatures play (157-159, 162-164), never a player model.
	{ anim = 155, len = 12.133, name = "Popping Solo" },
	{ anim = 156, len = 9.467, name = "Cooking (Whisking)" },
	{ anim = 158, len = 14.3, name = "Rope Mime" },
	{ anim = 157, len = 8.2, name = "Arm Wave" },
	{ anim = 159, len = 11.0, name = "Wheelchair Stuntin'" },
	{ anim = 162, len = 10.0, name = "Rock Paper Scissors" },
	{ anim = 163, len = 12.533, name = "The Egg Walk" },
	{ anim = 164, len = 10.667, name = "Party Vibe" },
}

local function Say(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffff66ccDMorph:|r " .. text)
end

local function Where()
	if UnitPosition then
		local x, y, z = UnitPosition("player")
		if x then return x, y, z end
	end
	local x, y = GetPlayerMapPosition("player")
	return x, y, 0
end

local f = CreateFrame("Frame", "DmorphOctoDances")
f:Hide()

function D.Stop()
	f.dance = nil
	f:Hide()
end

local function PlayOnce()
	local ok, done = pcall(DmorphHelper_PlayAnim, "player", f.dance.anim)
	if not ok or done ~= 1 then
		Say("this game's helper can't play dances (" .. tostring(done) .. ").")
		D.Stop()
		return
	end
	f.left = f.dance.len
end

function D.Play(n)
	local d = D.LIST[n]
	if not d or not d.name then
		Say("there is no dance " .. tostring(n) .. " yet.")
		return
	end
	if not DmorphHelper_PlayAnim then
		Say("dances need DmorphHelper v40 or newer (Octo Installer).")
		return
	end
	f.dance = d
	f.x, f.y, f.z = Where()
	PlayOnce()
	if f.dance then
		f:Show()
		Say(d.name .. " - move, cast or type /dance0 to stop.")
	end
end

f:SetScript("OnUpdate", function()
	if not this.dance then this:Hide() return end
	local x, y, z = Where()
	if math.abs(x - this.x) + math.abs(y - this.y) + math.abs(z - this.z) > 0.001 then D.Stop() return end
	this.left = this.left - arg1
	if this.left <= 0 then PlayOnce() end
end)
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("SPELLCAST_START")
f:RegisterEvent("PLAYER_DEAD")
f:SetScript("OnEvent", function() D.Stop() end)

SLASH_DMORPHDANCE01 = "/dance0"
SlashCmdList["DMORPHDANCE"] = function() D.Stop() end
SLASH_DMORPHDANCEA1 = "/dance1"
SlashCmdList["DMORPHDANCEA"] = function() D.Play(1) end
SLASH_DMORPHDANCEB1 = "/dance2"
SlashCmdList["DMORPHDANCEB"] = function() D.Play(2) end
SLASH_DMORPHDANCEC1 = "/dance3"
SlashCmdList["DMORPHDANCEC"] = function() D.Play(3) end
SLASH_DMORPHDANCED1 = "/dance4"
SlashCmdList["DMORPHDANCED"] = function() D.Play(4) end
SLASH_DMORPHDANCEE1 = "/dance5"
SlashCmdList["DMORPHDANCEE"] = function() D.Play(5) end
SLASH_DMORPHDANCEF1 = "/dance6"
SlashCmdList["DMORPHDANCEF"] = function() D.Play(6) end
SLASH_DMORPHDANCEG1 = "/dance7"
SlashCmdList["DMORPHDANCEG"] = function() D.Play(7) end
SLASH_DMORPHDANCEH1 = "/dance8"
SlashCmdList["DMORPHDANCEH"] = function() D.Play(8) end
SLASH_DMORPHDANCEI1 = "/dance9"
SlashCmdList["DMORPHDANCEI"] = function() D.Play(9) end
SLASH_DMORPHDANCEJ1 = "/dance10"
SlashCmdList["DMORPHDANCEJ"] = function() D.Play(10) end
