# What the MoP 5.4.8 client gives DMorph (17 Dec 2026)

Client: `C:\Users\bdot1\Downloads\World of Warcraft 5.4.8` (MPQ archives + wow-update patches, Wow.exe 5.4.8.18414).
Read with wowport: `WOTLK_DATA=<its Data folder>` makes every `wotlk*` command read MoP (base archives, then updates by
build; update files are PTCH/BSD0 patches, MopPatch.cs). 380,005 files. Survey: `C:\Games\MoP-5.4.8-survey` (dbc.txt).
WotLK findings: [wotlk-findings.md](wotlk-findings.md).

## Physics (the reason we waited)

- Wow.exe has a real rigid-body engine (Physics.cpp, PhysData.cpp; CVars physEnable, physCulling, physCullingDist,
  physReset). Models opt in with header flag 0x20 and a `.phys` file next to the .m2.
- MoP itself ships only 3 `.phys` files: Iron Chimera's ball and two belt buckles. Buckles = a fixed body on the belt and two
  2-link chains on WELD joints: springs of 3-15 Hz, damping ratio 0.5-1.1, capsule shapes, density ~1000.
- Retail keeps the same format (versions 2-6) in the model's PFDC chunk: this is what every chained weapon uses.
  wowport PhysData.cs reads it: `physdump <file>`, `physsurvey <weapons dir> <out.tsv>`.
- Chunks: PHYS (version), BOXS/CAPS/SPHS shapes, SHAP/SHP2 (type, friction, restitution, density), BODY/BDY2-4 (bone, shapes,
  BDY4: gravity scale, linear + angular damping), JOIN (body a -> body b, joint type + index), WELJ/WLJ2/WLJ3 (weld: frames,
  spring Hz, damping), SHOJ/SHJ2 (shoulder: twist low/high, cone, SHJ2 motor torque/mode/Hz/damping).
- Survey of our 255 chained weapons: 234 have Retail physics. Joints: shoulder (cone-limited, hangs free) on most, weld (springs
  back to shape, 3-5 Hz) on about a third. Cones 45/60/90/120. Link damping mostly 1 /s (Scaleshard 5), head gravity 0.5-1.1,
  head 0.2-5x a link's mass.
- Built: **DmorphHelper v44** (helper/ChainSim.h): each weapon's own values ride in its chain marker
  (`wowport chainparams`, re-marked set in `_Packs\weaponfix\v6\add-weapons`). helper/test_chain.c checks it.

## Movement and world "laws"

- Gravity 19.2911 and the movement speeds are the same constants as 1.12 and WotLK: nothing new to take.
- TransportPhysics.dbc 6 rows (WotLK 3): boat rocking. Weather.dbc 42 (WotLK 32). ScreenEffect.dbc 237 (WotLK 40).
- LiquidType.dbc 61 rows x 45 columns + LiquidMaterial (7) + LiquidObject (1501): water colours, depth fog, flow per liquid.

## New since WotLK that could feed DMorph (not built)

Ranked by what players would see:
1. **SpellEffectCameraShakes.db2**: camera shakes per spell effect (a smash/landing shake for party tricks, Stacey's Rum impact).
2. **AnimKit** (AnimKit 3656, AnimKitSegment 6223, bone sets 10, configs 133): procedural animation layered on part of the body
   (bone sets: upper body, head...). Could drive partial-body emotes on morphs (a wave while running).
3. **AnimReplacement** (405 rows, 133 sets): per creature, animation X plays as Y. Fixes morphs that lack an animation
   (falls back to something better than Stand).
4. **Curve/CurvePoint.db2 + SpellVisualMissile.db2**: easing curves and several missiles per visual: missile flight shapes
   beyond WotLK's motion scripts.
5. **CameraMode** (464): camera moves per mode (mounted, vehicles). **HelmetAnimScaling** (54): helmet scale per animation.
6. **LightData/ZoneLight/ZoneLightPoint**: sky colours per zone region, for the time-of-day/weather page.
7. **SceneScript.db2**: Lua scripts that play scripted scenes (actors, moves) - the same idea as missile motions, much bigger.

Checked and nothing to take: race animations (MoP race models are not the ones we port), hands (no finger physics),
movement constants.
