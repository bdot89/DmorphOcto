-- Extras audit (15 Dec 2026, user: "every extra should work and mean something, not shit data").
-- The ported pack names its Extras and Arrows after Retail file names ("Aura: Aberrus Sarkareth
-- Dread Tr a Ve Le", "knife 1h northrend c 01", "7506444"). One line per look:
-- pack name<TAB>name shown. A line with the pack name only leaves the look out: it draws nothing in this
-- client (wowport extracheck: no mesh, ribbons only, particles too small to see), it repeats
-- another look (same model), or it isn't what its list promises (an axebeak aura among arrows).
-- Keyed by name, so it keeps working when the pack is rebuilt with new spell IDs.
DmorphOcto_ExtraNames = [[
Element: Holy Flame
Aura: 6018172
Aura: 6018178
Aura: 6195747
Aura: 6377236
Aura: 7114933
Aura: 7507894
Aura: Spell
Aura: Spell 2
Aura: Rpscene0013wartankjump
Aura: Weapons in Mammoth Visual
Aura: Monk Blackout Kick
Aura: Mage Blazing Barrier
Aura: Mage Prismatic Barrier
Aura: Noble's Eternal Elementium Signet
Aura: Thorns
Aura: Oblivion
Aura: Guise of the Phase Diver
Aura: Phase Diving 2
Element: Cave Spelunker's Torch
Element: Argus Felstorm Fel Infused
Element: Neltharus Gorek Forgefire
Shadow: Void Scrying
Shadow: Fel Voidfire
Shadow: Geoset Corrupted Elbowr
Shadow: Priest Shadowform
Shadow: Priest Shadowform Glyphed Less
Shadow: Priest Voidform
Shadow: Void Form
Trail: Ka'roz Trail
Trail: Fire Smoke Trail
Bag: Garrosh Desecrate Ooze
Aura: Aberrus Amalgamation Lingering Umbra	Aura: Lingering Umbra (Aberrus)
Aura: Aberrus Echo of Neltharion Sunder Reality	Aura: Sunder Reality (Neltharion)
Aura: Aberrus Sarkareth Dread Tr a Ve Le	Aura: Sarkareth's Dread
Aura: Aberrus Sarkareth Infinite Duress	Aura: Infinite Duress (Sarkareth)
Aura: Aberrus Zskarn Salvage Parts	Aura: Salvaged Parts (Zskarn)
Aura: Arak Ara City of Echoes Anub Zekt Web Wrap	Aura: Web Wrap (Anub'zekt)
Aura: Arakkoa Outcasts Curse Cripple	Aura: Arakkoa Curse
Aura: Aura Cyan Very Tall	Aura: Tall Cyan Aura
Aura: Aura Orange Very Tall	Aura: Tall Orange Aura
Aura: Azure Vault Azureblade Unstable Magic Tr a Ve Le	Aura: Unstable Magic (Azureblade)
Aura: Bloodlust Player	Aura: Bloodlust
Aura: Bronze Dungeon Ch Ro Nik Ar Withering Sandpool	Aura: Withering Sandpool (Chronikar)
Aura: Bronze Dungeon Tyr Radiant Barrier	Aura: Radiant Barrier (Tyr)
Aura: Bubble Spell	Aura: Bubble
Aura: Chris Tm As Snow Rain	Aura: Christmas Snowfall
Aura: Cosmic Ascension Tr a Ve Le	Aura: Cosmic Ascension
Aura: Crane God Spell Effect	Aura: Chi-Ji's Feathers
Aura: Crane God Spell Effect No Feathers	Aura: Chi-Ji's Glow
Aura: Cripple	Aura: Cripple (feet)
Aura: Cripple 2	Aura: Cripple (chest)
Aura: Decay Debuff	Aura: Decay (curse)
Aura: Demonhunter Glide	Aura: Glide (Demon Hunter)
Aura: Demonhunter Immolation	Aura: Immolation Aura (Demon Hunter)
Aura: Demonhunter Shattered Souls 03blue	Aura: Shattered Souls (blue)
Aura: Demonhunter Shattered Souls Areatrigger	Aura: Shattered Souls (ground)
Aura: Devotion	Aura: Devotion Aura
Aura: Disc Boss Empowered Charm	Aura: Empowered Charm
Aura: Dragon Isles the Zaqali Elders Vakansmight	Aura: Vakan's Might
Aura: Druid Glyph of Stars	Aura: Glyph of Stars (Druid)
Aura: Druid Starfall	Aura: Starfall (Druid)
Aura: Druid Thorns	Aura: Thorns (Druid)
Aura: Drustvar Witch Buff	Aura: Witch's Blessing (Drustvar)
Aura: Drustvar Witch Debuff	Aura: Witch's Curse (Drustvar)
Aura: Drustvar Witch Pillar	Aura: Witch's Pillar (Drustvar)
Aura: Drustvar Witch Shield	Aura: Witch's Shield (Drustvar)
Aura: Drustvar Witch Soul Thorn	Aura: Soul Thorn (Drustvar)
Aura: Engineering Boss Cosmetic	Aura: Engineer's Contraption
Aura: Entangling Roots Up Rez	Aura: Entangling Roots (sharp)
Aura: Eonar Attunement Debuff Yellow	Aura: Eonar's Attunement
Aura: Eonar Speed Pad	Aura: Speed Pad (Eonar)
Aura: Evoker Temporal Wound	Aura: Temporal Wound (Evoker)
Aura: God King Purple Rune	Aura: Purple Rune (God-King)
Aura: Horde Ctf Flag Spell	Banner: Horde Flag (Retail)
Aura: Hunter Bola	Aura: Bola (Hunter)
Aura: Immolate 2	Aura: Immolate (feet)
Aura: Immolate 3	Aura: Immolate (feet, new)
Aura: Immolate 4	Aura: Immolate (body, new)
Aura: Islands Carrying Azerite Large	Aura: Carrying Azerite (big)
Aura: Islands Carrying Azerite Small	Aura: Carrying Azerite (small)
Aura: Jaina Flagship Large	Aura: Jaina's Flagship (big)
Aura: Jaina Flagship Small	Aura: Jaina's Flagship (small)
Aura: Khaz Algar Re Shan Or the Untethered Erratic Rift Areatrigger	Aura: Erratic Rift (ground)
Aura: Mage Combustion	Aura: Combustion (Mage)
Aura: Mage Greater Invis	Aura: Greater Invisibility (Mage)
Aura: Mage Shattershield	Aura: Shattershield (Mage)
Aura: Manaforge Omega Forgeweaver Araz Mark of Power	Aura: Mark of Power (Araz)
Aura: Mon Arc Hs Ritual Stone	Aura: Monarch's Ritual Stone
Aura: Monk Chi Cocoon	Aura: Chi Cocoon (Monk)
Aura: Monk Dampen Harm	Aura: Dampen Harm (Monk)
Aura: Monk Drunken Haze	Aura: Drunken Haze (Monk)
Aura: Monk Paralysis	Aura: Paralysis (Monk)
Aura: Mythrax Debuff	Aura: Mythrax's Mark
Aura: Nerub Ar Palace Sikran Captain of the Sureki Surekian Strike	Aura: Surekian Strike (Sikran)
Aura: Odyn Runic Brand Yellow	Aura: Runic Brand (Odyn)
Aura: Oil Damage	Aura: Oil Soaked
Aura: Oregorger Unstable Blackrock Ore	Aura: Unstable Blackrock Ore
Aura: Paladin Avengers Shield	Aura: Avenger's Shield (Paladin)
Aura: Paladin Avenging Wrath Chest Front	Aura: Avenging Wrath (chest)
Aura: Paladin Hand of Freedom	Aura: Hand of Freedom (Paladin)
Aura: Paladin Head Ling	Aura: Glowing Hands (Paladin)
Aura: Paladin Seraphim	Aura: Seraphim (Paladin)
Aura: Panda Bow Helmet	Aura: Pandaren Bow Hat
Aura: Podling Poison Cloud	Aura: Poison Cloud (Podling)
Aura: Podling Wrap Bramble	Aura: Bramble Wrap
Aura: Priest Angelic Feather	Aura: Angelic Feather (Priest)
Aura: Priest Blessing Oft Uure	Aura: Blessing of T'uure (Priest)
Aura: Priest Body and Soul	Aura: Body and Soul (Priest)
Aura: Priest Mindshear	Aura: Mindshear (Priest)
Aura: Priest Psyfiend	Aura: Psyfiend (Priest)
Aura: Priestess a Lun Za Gold Debuff	Aura: Golden Curse (Alun'za)
Aura: Pvp Ctf Haste	Aura: Flag Carrier Haste
Aura: Reading Book	Aura: Reading a Book
Aura: Reading Book 2	Aura: Reading a Book 2
Aura: Reading Book 3	Aura: Reading a Book 3
Aura: Rogue Shroud of Concealment	Aura: Shroud of Concealment (Rogue)
Aura: Shaman Condensation	Aura: Condensation (Shaman)
Aura: Shaman Healing Rain	Aura: Healing Rain (Shaman)
Aura: Shield White Shield	Aura: White Shield
Aura: Shrine Raid Uun At Oblivion Tear Areatrigger	Aura: Oblivion Tear (ground)
Aura: Spellvis For Destroyed Spear	Aura: Broken Spear
Aura: Steam Cosmetic All Versions	Aura: Steam Cloud
Aura: Thorns 2	Aura: Thorns
Aura: Ulatek Raid Entombed Sentinels Ulateksdominance	Aura: Ulatek's Dominance
Aura: Ulatek Raid the Twin Fangs Caustic Deluge	Aura: Caustic Deluge (Twin Fangs)
Aura: Undermine Raid Cauldron of Carnage Static Discharge	Aura: Static Discharge (Undermine)
Aura: Undermine Raid Rik Reverb Haywire	Aura: Haywire (Rik Reverb)
Aura: Vault Guardian Topaz Buff	Aura: Topaz Blessing (Vault Guardian)
Aura: Voti the Primal Council Slashing Blaze	Aura: Slashing Blaze (Primal Council)
Aura: Warlock Immolate	Aura: Immolate (Warlock)
Aura: Warlock Oblivion	Aura: Oblivion (Warlock)
Aura: Warrior Charge	Aura: Charge (Warrior)
Aura: Wine Glass Spell Object	Aura: Wine Glass
Element: 11gfx Holy Debuff	Element: Holy Burn
Element: Aberrus Zaqali Barrier Backfire	Element: Barrier Backfire (Zaqali)
Element: Acid Burn Small Black Wo Bubbles	Element: Black Acid Burn
Element: Archimonde Blue Fire	Element: Blue Fire (Archimonde)
Element: Archimonde Fire	Element: Fire (Archimonde)
Element: Archimonde Fire Sha	Element: Sha Fire (Archimonde)
Element: Archimonde Purple Fire	Element: Purple Fire (Archimonde)
Element: Demonhunter Shattered Souls 02fel	Element: Shattered Souls (fel)
Element: Earth Dustcloud	Element: Dust Cloud
Element: Earth Dustcloud 2	Element: Dust Cloud 2
Element: Evoker Lava Shield	Element: Lava Shield (Evoker)
Element: Fel Mag Empowered Aura Fire	Element: Empowered Fire Aura
Element: Fel Titan Fragment of Obliteration	Element: Fragment of Obliteration
Element: Felbreaker Chest Burn	Element: Fel Chest Burn
Element: Felbreaker Expel Magic Arcane	Element: Expel Magic (arcane)
Element: Felbreaker Expel Magic Frost	Element: Expel Magic (frost)
Element: Firearm 2h Rifle Plague Spell	Element: Plague Rifle
Element: Highmaul Arcanerune (Blue)	Element: Arcane Rune (blue)
Element: Highmaul Arcanerune (Yellow)	Element: Arcane Rune (yellow)
Element: Highmaul Flamethrower	Element: Flamethrower (Highmaul)
Element: Kultiras Stormsage	Element: Stormsage (Kul Tiras)
Element: Kultiras Stormsage Buff	Element: Stormsage's Blessing
Element: Lei Shen Lightning Fill	Element: Lei Shen's Lightning
Element: Lei Shen Lightning Storm	Element: Lei Shen's Storm
Element: Mage Fingers of Frost	Element: Fingers of Frost (Mage)
Element: Monk Breath of Fire	Element: Breath of Fire (Monk)
Element: Monk Crackling Lightning	Element: Crackling Lightning (Monk)
Element: Monk Crackling Lightning (Blue)	Element: Crackling Lightning (blue)
Element: Monk Dragonfire Brew	Element: Dragonfire Brew (Monk)
Element: Paladin Blinding Light	Element: Blinding Light (Paladin)
Element: Paladin Lights Hammer	Element: Light's Hammer (Paladin)
Element: Priest Light of T'uure	Element: Light of T'uure (Priest)
Element: Priest Protected By Nature	Element: Protected by Nature
Element: Ruby Life Pools Me Lid Ru Ss a Ice Bulwark	Element: Ice Bulwark (Melidrussa)
Element: Shaman Ascendance Glyph Water	Element: Water Ascendance (Shaman)
Element: Shaman Crash Lightning	Element: Crash Lightning (Shaman)
Element: Shaman Doom Winds	Element: Doom Winds (Shaman)
Element: Shaman Frost	Element: Frost (Shaman)
Element: Shaman Lavaburst Fel	Element: Fel Lava Burst
Element: Shaman Lavaburst Frost	Element: Frost Lava Burst
Element: Shaman Lightning Lasso	Element: Lightning Lasso (Shaman)
Element: Shaman Unleash Frost	Element: Unleash Frost (Shaman)
Element: Shaman Windsong	Element: Windsong (Shaman)
Element: Shaman Windwalk	Element: Windwalk (Shaman)
Element: Shrine of the Storm Council Lightning Idle	Element: Storm Council Lightning
Element: Shrine of the Storm Council Lightning Idle 2	Element: Storm Council Lightning (ground)
Element: Shrine of the Storm Council Water Idle	Element: Storm Council Water
Element: Voti Kurog Frostbite	Element: Frostbite (Kurog)
Element: Voti Raszageth Lightning Devastation	Element: Lightning Devastation (Raszageth)
Element: Warlock Body of Flames	Element: Body of Flames (Warlock)
Element: Warlock Body of Flames 2	Element: Body of Flames (low)
Element: Warlock Immolate Felfire	Element: Fel Immolate (Warlock)
Element: Warrior Bladestorm	Element: Bladestorm (Warrior)
Halo: Paladin Empowered Seals Righteousness Crown	Halo: Crown of Righteousness
Halo: The Voidspire Crown of the Cosmos Silver Residue	Halo: Crown of the Cosmos
Orb: Archimonde Fel Orb	Orb: Fel Orb (Archimonde)
Orb: Argus Void Orb	Orb: Void Orb (Argus)
Orb: Blood Golem Force Sphere Orb	Orb: Blood Sphere
Orb: Disc Boss Void Corruption Orb	Orb: Void Corruption Orb
Orb: Fel Titan Hammer of Obliteration Holy Orb	Orb: Holy Orb (Fel Titan)
Orb: Kil Jaeden Flaming Orb	Orb: Flaming Orb (Kil'jaeden)
Orb: Magisters Terrace Arcanotroncustos Energy Orb Areatrigger	Orb: Energy Orb (Magisters' Terrace)
Orb: Magisters Terrace De Gen Tri Us Entropy Orb	Orb: Entropy Orb (Degentrius)
Orb: Mythrax Existence Fragment Orb	Orb: Existence Fragment (Mythrax)
Orb: Mythrax Oblivion Sphere Orb	Orb: Oblivion Sphere (Mythrax)
Orb: Priest Shadow Orbs	Orb: Shadow Orbs (Priest)
Orb: Priest Void Orb	Orb: Void Orb (Priest)
Shadow: 11gfx Enchant Void Skardyn	Shadow: Skardyn Void
Shadow: Aberrus Echo of Neltharion Shadow Barrier	Shadow: Shadow Barrier (Neltharion)
Shadow: Aberrus Sarkareth Void Fracture	Shadow: Void Fracture (Sarkareth)
Shadow: Argus Void Harvester	Shadow: Void Harvester (Argus)
Shadow: Corrupted Eredar Aura of Contempt	Shadow: Aura of Contempt (Eredar)
Shadow: Corrupted Eredar Aura of Malice	Shadow: Aura of Malice (Eredar)
Shadow: Corrupted Eredar Aura of Oppression	Shadow: Aura of Oppression (Eredar)
Shadow: Corrupted Eredar Crushing Shadows	Shadow: Crushing Shadows (Eredar)
Shadow: Corrupted Eredar Shadowform	Shadow: Eredar Shadowform
Shadow: Druid Rage of the Sleeper Nightmare	Shadow: Rage of the Sleeper (Nightmare)
Shadow: Fel Mag Empowered Aura Shadow	Shadow: Empowered Shadow Aura
Shadow: Felbreaker Expel Magic Shadow	Shadow: Expel Magic (shadow)
Shadow: Infernal Smoke Rec	Shadow: Infernal Smoke
Shadow: Kultiras Stormsage Void	Shadow: Void Stormsage
Shadow: Kultiras Stormsage Void Debuff	Shadow: Void Stormsage (curse)
Shadow: Mage 10gfx Void Cosmic Shader	Shadow: Cosmic Void (Mage)
Shadow: Manaforge Omega Forgeweaver Araz Void Harvest	Shadow: Void Harvest (Araz)
Shadow: Necromancy Debuff	Shadow: Necromancy (curse)
Shadow: Necromancy Empower	Shadow: Necromancy (empowered)
Shadow: Necromancy Player Shield	Shadow: Necromantic Shield
Shadow: Nightmare Dustcloud	Shadow: Nightmare Dust
Shadow: Paladin Destroy Undead Ash Pile	Shadow: Ash Pile
Shadow: Priest Void Entropy	Shadow: Void Entropy (Priest)
Shadow: Priest Void Shift	Shadow: Void Shift (Priest)
Shadow: Priest Void Tendril	Shadow: Void Tendrils (Priest)
Shadow: Rl Falloff Player Void	Shadow: Void Falloff
Shadow: Rogue Enveloping Shadows	Shadow: Enveloping Shadows (Rogue)
Shadow: Rogue Shadow Walk	Shadow: Shadow Walk (Rogue)
Shadow: Seat of the Triumvirate Saprish Rending Void	Shadow: Rending Void (Saprish)
Shadow: Shadow Fissure Base Blue	Shadow: Blue Shadow Fissure
Shadow: Shaman Spirit Link	Shadow: Spirit Link (Shaman)
Shadow: Shrine of the Storm Council Void Idle	Shadow: Storm Council Void
Shadow: Shrine of the Storm Council Void Visage From Beyond Pillar	Shadow: Visage from Beyond
Shadow: The Voidspire Fallen King Salhadaar Oppressive Darkness	Shadow: Oppressive Darkness (Salhadaar)
Shadow: Vengeful Fire Spirit Areatrigger	Shadow: Vengeful Fire Spirit (ground)
Shadow: Void Slice 02fel	Shadow: Void Slice (fel)
Trail: Earth Dustcloud Small Trail	Trail: Dust Cloud
Bag: Backpack Tailoring	Bag: Tailor's Backpack
Bag: Backpack Tailoring Toolbox	Bag: Tailor's Toolbox
Bag: Crates Visual	Bag: Stack of Crates
Bag: Jetpack Flame	Bag: Jetpack (flames)
Quiver: Quiver	Quiver: Leather Quiver
Quiver: Quiver Bolt	Quiver: Bolt Quiver
Quiver: Quiver Horde	Quiver: Horde Quiver
Quiver: Quiver Horde Spell	Quiver: Horde Quiver (glowing)
Quiver: Quiver Vrykul Hunter	Quiver: Vrykul Hunter's Quiver
Quiver: Wearing Quiver	Quiver: Hunter's Quiver
Wings: Dive	Wings: Dive Wings
Wings: Floating Water	Wings: Water Wings
Wings: Voti Raszageth Hurricane Wing	Wings: Hurricane Wings (Raszageth)
Banner: Battle Standard Frostwolf	Banner: Frostwolf Battle Standard
Cloak: Maldraxxus 03baked	Cloak: Maldraxxus Cloak
Cloak: Kobold	Cloak: Kobold Cloak
Cloak: Solo Shuffle Midnight	Cloak: Solo Shuffle Cloak (Midnight)
Cloak: Cartel Engineer	Cloak: Cartel Engineer's Cloak
Shoot	Frost Arrow
Arrow Barrage	Arcane Arrow
Titanstrike 2	Fire Cannonball
Titanstrike 3	Iron Horde Rifle Shot
Titanstrike 4	Titanstrike (artifact)
knife 1h northrend c 01	Northrend Throwing Knife
knife 1h northrend c 02	Northrend Throwing Knife 2
ne glaive03	Night Elf Glaive
humanarrow	Human Arrow
Restock Ammo	Bundle of Arrows
orcarrow	Orc Arrow
Flip It	Kitchen Knife
Cosmetic - Shoot Bow	Pandaren Arrow
Converted Carrot Carbine	Flying Carrot
6oc orcclans npc spear01	Orc Clan Spear
axe 2h pvpdraenors1 d 01 baked	Draenor Gladiator's Axe
arrow bow 2h crossbow felfireraid d 01red	Fel Crossbow Bolt (red)
arrow bow 2h crossbow felfireraid d 01purple	Fel Crossbow Bolt (purple)
arrow bow 2h crossbow felfireraid d 01green	Fel Crossbow Bolt (green)
Shoot 2	Fel Crossbow Bolt (blue)
Knife Cast	Chef's Knife
Shuriken Toss 2	Shuriken Toss (new)
7af warrior spear	Warrior Spear
Spawn Knife	Black Empire Knife
Arrow Trap	Windrunner Arrow (blue)
Scent Bomb	Spear of Light
Tranquilizing Shot	Black Arrow (Hunter)
Shoot 3	Barrage Arrow
Tranquilizer Dart	Blood Troll Dart
Tranquilizer Dart 2	Zandalari Dart
Blow Dart	Blood Troll Dart (small)
Cannon Fire 2	Kul Tiras Cannonball
M.E.N.D.	Quillboar Dart
Fire!	Kul Tiras Harpoon
8hu kultiras harpoon01	Kul Tiras Harpoon 2
generic firearm charcoal castbullet	Charcoal Bullet
Investigate	Sonic Bullet
Throw	Maiev's Glaive
Throw 2	Warden's Glaive
crossbow 2h maw c 01	Maw Crossbow Bolt
9fx raid2 sylvanas wailingarrow arrowcenter	Wailing Arrow (core)
Multi-Shot 2	Centaur Arrow
Throw Spear	Troll Spear
Throw Spear 2	Vrykul Harpoon
Throw Spear 3	Human Spear
Throw Spear 4	Centaur Spear
10ct centaur spear06	Centaur Spear 2
Throw Axe	Outland Axe
Throw Axe 2	Copper Axe
Throw Axe 3	Earthen Axe
crossbow 2h earthendungeon c 01	Earthen Crossbow Bolt
11fx arrow02	Shadow Arrow
12tb twilightsblade weapon dagger01	Twilight's Blade Dagger
Dismounted	Primitive Spear
11fx arcanedagger missile01	Arcane Dagger
REUSE	Ulatek Fang
Glaive Throw	Glaive Thrower (purple)
Glaive Throw 2	Glaive Thrower (red)
Lasso
Seed Barrage
Shoot 4
Dreadsquall Hunter's Pride
Brutal Dragonslayer's Trophy
Throwing
Bow of the Ranger Captain
Grounding Spear
Throw 3
Shadow Split
Trial Step Visual (Red)
Glaive Toss 3
7506444
]]
