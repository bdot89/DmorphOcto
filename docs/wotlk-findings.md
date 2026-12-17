# What the WotLK 3.3.5a client gives DMorph (17 Dec 2026)

Source: `C:\Games\WotLK-3.3.5a\ChromieCraft_3.3.5a` (the user's ChromieCraft zip; Data, enUS locale archives, Wow.exe).
Tools: wowport cb0293e: `wotlkls`, `wotlkget`, `wotlkdump`, `wotlkport` (WotLK model -> 1.12),
`wotlksurvey <dir>`, `wotlkdbc <table> [rows]`, `movestat <1.12 m2...>`. Survey output: `C:\Games\WotLK-3.3.5a\survey`.

## The short answer

WotLK has **no physics engine** for models: no cloth, chains, hair or ragdolls (Wow.exe has none of the code or
strings; only `TransportPhysics.dbc` for rocking ships). Every moving chain, cape and flag in WotLK is
hand-animated. Real model physics (`.phys` files, the chains we fake with sway) arrived with **MoP 5.x**, so the
MoP client is where those come from.

What WotLK *does* have, and 1.12 does not, is mostly in its tables: scripted missile flight, thrown arcs,
ship rocking, weather, screen effects, richer water. These can be read by DmorphHelper and done in 1.12.

## Ranked: what to build from it

| # | What | WotLK source | How in 1.12 | Size |
|---|------|--------------|-------------|------|
| 1 | **Missile flight paths**: arcs, spirals, boomerangs, glaive throw + return, drunken missiles, juggling | `SpellMissileMotion.dbc` (204 Lua scripts: transAngle/transMag/transRight/transUp/transFront/speedScalar from progress, time, missileIndex, rand1-3), `SpellMissile.dbc` (105 rows: pitch range, speed range, gravity 19.29) | DmorphHelper: offset each missile's position per frame by the script's result; scripts become a small table of formulas | big, best value |
| 2 | **Thrown-weapon arc** (Stacey's Rum, any thrown look) | `SpellMissile` gravity 19.29 + pitch 0.698-0.873 rad | same hook as 1, one row | small once 1 exists |
| 3 | **Warglaive throw / catch** party trick | motions "Black Temple - Glaive Throw (Illidan)" / "Glaives Return (Illidan)" | DMorph trick + 1 | small once 1 exists |
| 4 | **Ships and zeppelins rocking** | `TransportPhysics.dbc` (3 rows: wave amplitude/time, roll, pitch, max bank, speed damping) | helper: add the sine rocking to transport GameObjects' transforms | medium |
| 5 | **Weather looks** | `Weather.dbc` (32 kinds: texture, colour, sound per intensity) | DMorph's time-lapse/weather trick could pick real kinds | small-medium |
| 6 | **Screen effects** (ghost, zombie vision, mist, madness) | `ScreenEffect.dbc` (40 rows: colour, fog, blur) | helper full-screen tint/fog pass | medium |
| 7 | **Water depth colour** (shallow light, deep dark) | `LiquidType.dbc` 4 -> 45 columns ("proceduralRiverDepthTex", per-liquid colours, splash particles, magma/slime materials), `LiquidMaterial.dbc` | helper: tint water batches by depth; hardest, 1.12's water draw would need hooking | big |
| 8 | **Particle randomness** WotLK adds: lifespan, size, spin and base-spin variation | 313-337 models use them (survey particles.txt) | helper: randomise per particle at spawn; converter can't (1.12 has no fields) | medium |

## Checked, and nothing to take

- **Hands**: WotLK HumanMale's fingers move in ~60 animations (attacks, emotes, casting) and have NO keys in
  Stand or Walk: exactly like 1.12. Natural idle hands come from the mesh (see the hero hands fix, wowport 5fd8c6e).
- **Character movement / animations**: OctoWoW's race models already have 2-10 MORE animations than WotLK's
  (anims.txt); WotLK adds only ReclinedMount 484/500 and goblin Eat/Thrown. Gravity is the same 19.2911 in both
  Wow.exe files.
- **Weapon motion**: 364 of 1,379 WotLK weapons move by themselves (149 on global loops, 215 in Stand), and both
  play on a held weapon in 1.12. 171 of them are in our ported pack, and our Retail conversions already carry the
  SAME moving bones (movestat: 6 checked, identical). The stiff chains are newer models whose chains are
  physics-only: those need MoP's .phys data.
- **Particle type bytes**: WotLK writes 0 in all 25,201 emitters (types live in flags 0x20000/0x40000, as the
  converter already reads them).

## Useful for porting

`wotlkport` converts WotLK models directly (same era as 1.12: smaller, names instead of file IDs, textures
inline). Good for anything Retail changed or removed (old versions of models, TBC/WotLK zone doodads,
Northrend creatures: Vrykul, Taunka, Tuskarr, Iron dwarves as race models).

## Waiting for MoP 5.4.8

- `.phys` files: real chain/cloth/hair physics for weapons, capes, tails, hair (the parked DmorphHelper v42
  rope physics in `_Packs\weaponfix\v5` can take its constants from them).
- Then rerun `wotlksurvey`-style checks on MoP (needs an M2 v272 reader for MoP's MPQs).

## Done so far

- 17 Dec 2026: items 1-3 built as DmorphHelper v43 (all 204 SpellMissileMotion scripts run by the helper; Stacey's Rum = DMorph motion
  90001, gravity 19.29; Warglaive throw party trick = motion 35 out and back). Untested in game. See CLAUDE.md "Missile motions".
