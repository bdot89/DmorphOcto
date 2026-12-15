-- Ported looks whose model crashes the 1.12 client (#132), found by a scan of the ported patches
-- (15 Dec 2026: particle emitter tracks with no keys -> crash at 0070FAAE when the model animates,
-- first hit by Morph roulette on G.M.O.D.). The addon leaves them out everywhere and refuses to
-- morph into them. Fixed for good in the next full patch rebuild; then this list can go.
-- The scan (every .m2 in the 46 DMorph patches): 8 models with a gravity track that animates but has
-- no keys: G.M.O.D. (kezancrowdpummeler_gallywix_hd), ashvanemonstrosity2, azeritewarmachine alliance/
-- horde cannons, lightningelemental, warlockmount, wrathofazshara (none replaces a stock model), plus
-- spells\fx_holyflame_aura (the "Element: Holy Flame" extra, left out in Data/ExtraNames.lua).
DmorphOcto_CrashModels = "60270,60301,60304,63299,66081,66082,66083,66084,66291,66292,66293,67288"
