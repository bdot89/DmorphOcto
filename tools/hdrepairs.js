// hdrepairs: what is wrong in Project Reforged's creature pack (C) on OctoWoW, and how each look is put right (1 Jan 2027).
// Found by drawing all 1,199 HD looks; every repair was drawn next to the server's own look. Same style as the pack:
// its own skins first, then Blizzard's newer ones, else one of its skins in the colours of the server's.
const R = {
  // HD points these at another kind of animal, a mount without its saddle, or nothing: the server's row comes back
  keep: [20871, 20872, 21394, 21395, 18271, 18274, 18301, 18302, 18303, 18307, 18167, 18169, 18004, 18005, 18006, 18008, 20721, 2709, 10209, 18240, 21404, 21389, 21396, 20834, 20835, 20836, 20837],
  keepModelOf: [20834], // and the server's model row (skeletal warhorse) under these looks
  // new skins: 'folder\\name' (gets _zhd) <- [HD skin, skin whose colours it takes, most colour contrast]
  paint: {},
  // Blizzard's own, by file id
  retail: {
    'gorillamount\\gorillaskinred_zhd': 'gorilla2/gorilla_red', 'gorillamount\\gorillaskinsilver_zhd': 'gorilla2/gorilla_silver',
    'titanfemale\\titanfemaleskingold1_zhd': 'titanfemale2/titanfemale2_gold', 'titanfemale\\titanfemaleskingolden1_zhd': 'titanfemale2/titanfemale2_golden',
    'titanfemale\\titanfemaleskinivory1_zhd': 'titanfemale2/titanfemale2_whitegold', 'titanfemale\\titanfemaleskinsilver1_zhd': 'titanfemale2/titanfemale2_silver',
    'infernal\\infernalskinred_zhd': 'infernal2/infernal2_fire', 'infernal\\infernal_fx01_fire': 'infernal2/infernal2_fx01_fire', 'infernal\\infernal_fx02_fire': 'infernal2/infernal2_fx02_fire',
    'infernal\\infernal_fx01_fel': 'infernal2/infernal2_fx01_fel', 'infernal\\infernal_fx02_fel': 'infernal2/infernal2_fx02_fel',
    'giantspider\\giantspiderblack': 'giantspider/giantspiderblack', 'giantspider\\giantspiderorange': 'giantspider/giantspiderorange',
    'hdfix\\rainbow': 'stonewatcher/armorreflect_rainbow', 'hdfix\\hard': 'nagalord2/armorreflect_hard', 'hdfix\\organic': 'bear2/armorreflect_organic01',
    'hdfix\\round': 'prairiedog/smoothreflect_round', 'hdfix\\orb': 'kodobeast2mount/orbreflectbright', 'hdfix\\spec': 'windserpent2/arakkoa_spec1',
    'toad\\orbreflectbright_blue': 'toad/orbreflectbright_blue',
  },
  // shine pictures HD's converter lost or misspelt: model -> [texture number, picture]. The names come from Blizzard's model.
  shine: {
    'dragonspawn\\dragonspawn': [1, 'hdfix\\rainbow'], 'golemharvest\\golemharvest': [1, 'hdfix\\rainbow'], 'ridinghorse\\ridinghorse': [1, 'hdfix\\rainbow'],
    'ridinghorse\\packmule': [1, 'hdfix\\rainbow'], 'centaur\\centaurkhan': [1, 'hdfix\\rainbow'], 'windserpent\\windserpent': [1, 'hdfix\\spec'],
    'kodobeast2mount\\kodobeast2pack': [1, 'hdfix\\orb'], 'bearmount2\\bearmountzulaman': ['', 'hdfix\\organic'], 'titanmale\\titanmale': [1, 'hdfix\\rainbow'],
    'prariedog\\prariedog': ['smoothreflect_round', 'hdfix\\round'], 'nagalordmale\\nagalordmale': ['armorreflect_hard', 'hdfix\\hard'],
    'horsehighelf\\horsehighelfpaladin': ['armorreflect.dbc', 'hdfix\\rainbow'], 'horsehighelf\\horsehighelfpaladinelite': ['armorreflect.dbc', 'hdfix\\rainbow'],
    'northrendbearmount\\northrendbearmountblizzcon': ['armorreflect_organic01', 'hdfix\\organic'], 'bloodelfguard\\highelfelfmale_guard': ['armorreflect4.png', 'bloodelfguard\\armorreflect4'],
    'duckbaby\\duckbaby': ['duckbaby_4048821', 'hdfix\\orb'], 'thunderaan\\thunderaan': ['ashbringer', 'hdfix\\ashbringer'],
  },
  // look -> { model: CreatureModelData id, 0/1/2: skin }
  rows: {
    18351: { 0: 'BearSkinWhite' }, 18352: { 0: 'BearSkinWhite' }, 2698: { 0: 'stonegolemskinturqoise' }, 7937: { 0: 'squirrelrobo' },
    7908: { modelLike: 4465 }, 12489: { modelLike: 4465 }, 19028: { 0: 'WargenSkinWhite' },
    20810: { 0: 'gorillaskinred_zhd' }, 20811: { 0: 'gorillaskinsilver_zhd' },
    18378: { 0: 'titanfemaleskingold1_zhd' }, 18379: { 0: 'titanfemaleskingolden1_zhd' }, 18380: { 0: 'titanfemaleskinivory1_zhd' }, 18381: { 0: 'titanfemaleskinsilver1_zhd' },
    21132: { 0: 'infernalskinred_zhd', 1: 'infernal_fx01_fire', 2: 'infernal_fx02_fire' },
    14352: { 1: 'drakonid2_armor_black', 2: 'drakonid2_eyes_4218479' }, 18078: { 1: 'drakonid2_armor_blue', 2: 'drakonid2_eyes_4218498' },
    123: { 0: 'gnollskinmagenta_zhd', 1: 'gnoll2_armor_dark' }, 20648: { 2: 'keeperofthegrove2_belt' },
    1686: { 0: 'DragonSkin1Red', 1: 'DragonSkin2Red', 2: 'DragonSkin3Red' }, 6470: { 0: 'RidingRaptorSkinTomato' }, 11451: { 0: 'TigerSkinBrown' },
    10673: { 0: 'UndeadHorseSkinBlack', 1: 'undeadhorsesaddleblack' }, 15667: { 0: 'WapitiSkinBrown' }, 17166: { 0: 'elitegryphon' }, 14590: { 1: 'PVPWARHORSEEYEGLOW' },
    18283: { 0: 'DrakeSkinBronze1', 1: 'DrakeSkinBronze1' }, 18284: { 0: 'DrakeSkinGreen1', 1: 'DrakeSkinGreen1' }, 18285: { 0: 'DrakeSkinRed1', 1: 'DrakeSkinRed1' },
    18287: { 0: 'TwilightDrake1Green', 1: 'TwilightDrake1Green' }, 18288: { 0: 'TwilightDrake1Purple', 1: 'TwilightDrake1Purple' }, 18289: { 0: 'TwilightDrake1Red', 1: 'TwilightDrake1Red' },
    // HD's warhorse.m2 fits none of its skins; the armoured one it also ships does
    8469: { modelLike: 14584 }, 21140: { modelLike: 14584 }, 18232: { modelLike: 14584 }, 18234: { modelLike: 14584 }, 18167: { modelLike: 14584 }, 18169: { modelLike: 14584 },
    // flying mounts: HD's row had no saddle, Blizzard's newer saddled ones do
    18271: { 0: 'elitegryphon', 1: 'elitegryphonarmor', 2: '' }, 18274: { 0: 'elitegryphon', 1: 'elitegryphonarmor', 2: '' }, 18275: { 0: 'elitegryphon', 1: 'elitegryphonarmor', 2: '' },
    18272: { 1: 'elitegryphonarmor', 2: '' }, 18273: { 1: 'elitegryphonarmor', 2: '' },
    18301: { 0: 'wyvern_armored_skin', 1: 'wyvern_armored', 2: '' }, 18302: { 0: 'wyvern_armored_skinblue', 1: 'wyvern_armoredpurple', 2: '' },
    18303: { 0: 'wyvern_armored_skingreen', 1: 'wyvern_armoredgreen', 2: '' }, 18307: { 0: 'wyvern_armored_skingreen', 1: 'wyvern_armored', 2: '' },
  },
};
// more: [red - green, blue - yellow] on top, where the server's skin mixes too many colours for its average to show
const paint = (dir, ids, old, hd, most, more) => { R.paint[dir + '\\' + old] = [hd, old, most, more]; for (const id of [].concat(ids)) (R.rows[id] ??= {})[0] = old + '_zhd'; };
paint('basilisk', 18393, 'basiliskskinorangepurple', 'basiliskskinred'); paint('drake', 20442, 'drakeskinbluedragonflight_01', 'drakeskinblue1');
paint('drake', [20453, 20454], 'drakeskincolors1darkshade', 'drakeskinblack1'); paint('dreadlord', 18113, 'dreadlordskinfabulous', 'dreadlordskin');
R.paint['dreadlord\\dreadlordwingskinred'] = ['dreadlordwingskin', 'dreadlordwingskinred']; R.rows[18113][1] = 'dreadlordwingskinred_zhd';
paint('elementalearth', 21596, 'rockelementalskinnightmare', 'rockelementalskinblack'); paint('forceofnature', 21552, 'owlbearmoonskin', 'owlbearblueskin'); paint('forceofnature', 21553, 'owlbearvioletskin4', 'owlbearblueskin');
[['frogazure', 'froggreen'], ['frogdream', 'froggreen'], ['froggolden', 'frogorange'], ['froginfinite', 'froggreen'], ['frogmoss', 'froggreen'], ['frognorthrend', 'frogbrownspots'], ['frogpink', 'frogorange'], ['frogswamp', 'frogbrownspots'], ['kamiofrog', 'froggreen']].forEach(([o, h], i) => paint('frog', 20472 + i, o, h));
paint('horse', 908, 'horseskinchessnut', 'horseskinbrown'); paint('mechastrider', 14373, 'pvpmechastriderskin_blueblack', 'pvpmechastriderskin_whiteblack', 3, [-15, 90]);
paint('mechastrider', 14375, 'pvpmechastriderskin_redblack', 'pvpmechastriderskin_whiteblack', 3, [60, -15]); paint('mechastrider', 14581, 'pvpmechastriderskin_metal', 'pvpmechastriderskin_whiteblack');
paint('mountaingiant', 21521, 'corruptedgiantsolid', 'mountaingiant', 0.15); paint('owl', 18368, 'owlspirit', 'owlwhite'); paint('owl', 21109, 'owlruby', 'owlwhite'); paint('owl', 21110, 'owlsapphire', 'owlwhite');
paint('ridinghorse', 18814, 'ridingtalbukskinsilverepic', 'ridinghorseskinwhite'); paint('scorpion', 21748, 'scorpionskincrimson', 'scorpionskinbeige'); paint('scorpion', 2489, 'scorpionskinred', 'scorpionskinbeige');
paint('serpent', 21269, 'serpentskinruby', 'serpantskinwhite'); paint('silithidwasp', 18374, 'silithidflyerskinblack', 'silithidflyerskinpurple'); paint('silithidwasp', 18375, 'silithidflyerskinorange', 'silithidflyerskinyellow');
['diamond', 'jade', 'ruby', 'saphire', 'turquoise'].forEach((g, i) => paint('tiger', 20395 + i, 'tigerskin' + g, 'lionessskingold')); paint('tiger', 20394, 'tigerskinblackgem', 'tigerskinblack');
paint('trex', 18382, 'trexskingreen', 'trexskinblack'); paint('trolldire', 18383, 'deeptrollskingreen', 'deeptrollskingray', 1.5, [-45, -20]); paint('trolldire', 18384, 'deeptrollskinyellow', 'deeptrollskingray', 1.5, [22, -60]);
paint('keeperofthegrove', 20648, 'keeperofthegroveskin4', 'keeperofthegroveskin'); paint('gnoll', 123, 'gnollskinmagenta', 'gnoll2_body_spotted_red');
// the stone keepers of Uldaman: HD ships the right skin (titanmale.blp) but no look uses it
paint('titanmale', [1125, 1163], 'titanmaleskingold1', 'titanmale', 1.2); paint('titanmale', [5325, 5326, 5753, 5754], 'stonekeeper1ivory', 'titanmale', 1.2); paint('titanmale', 18250, 'titanmaleskinstone01', 'titanmale', 1.2);
for (const id of [40, 138, 1610]) R.rows[id] = { 0: 'titanmale' };
// the red and the black warhorses: HD's own scarlet skin in the server's colours
for (const [id, s] of [[18232, 'pvpwarhorse_red'], [18234, 'pvpwarhorse_red'], [18167, 'warhorseevil'], [18169, 'warhorseevilepic']]) paint('warhorse', id, s, 'warhorsescarlet');
paint('gryphon', 18272, 'gryphon_skin01black', '..\\elitegryphon\\elitegryphon', 0.35, [-14, 16]); paint('gryphon', 18273, 'gryphon_skin01white', '..\\elitegryphon\\elitegryphon');
R.sword = 'item\\objectcomponents\\weapon\\sword_2h_ashbringer_a_02blue.blp'; // Thunderaan's sword, its picture is only in HD's gear pack (G)
R.copy = { 'gryphon\\elitegryphonarmor': 'elitegryphon\\elitegryphonarmor' }; // HD file -> second name
// the stone golems with a cannon: the cannon keeps the server's picture, in the colours of HD's golem
R.cannon = ['stonegolemskincopper', 'stonegolemskinobsidian', 'stonegolemskinplatinum'];
for (const [id, s] of [[8177, 0], [8178, 1], [8270, 2], [13869, 1]]) R.rows[id] = { 1: R.cannon[s] + '_cannon' };
// old models HD forgot, now on the HD body. from: HD or DMorph's conversion of Blizzard's newer one; graft: the saddle or hat of the old model moved over.
// every look on that model follows. scale: the new body has another size. types: picture number -> skin slot
const fit = (k, at, to) => p => p.map((x, i) => (x - at[i]) * k + to[i]);
R.models = {
  'larva\\larva': { from: 'dm:larva2\\larva2', skin: s => s + '_zhd' },
  'fireelemental\\fireelementalgreen': { from: 'dm:fireelemental2\\fireelemental2', skins: ['fireelementalgreenskin_zhd', 'fireelementalgreenfx_zhd', 'fireelementalgreenfx_zhd'] },
  'cat\\cat_hallowsend': { from: 'dm:cat_hallowsend2\\cat_hallowsend2' },
  'tiger\\tigercub': { use: 'tiger\\tiger', scale: 0.5 },
  'thunderlizard\\thunderlizardmount': { graft: 'thunderlizard\\thunderlizard', part: 1, mount: true, fit: fit(1.25, [-2.1, 0, 3.7], [-2.1, 0, 4.3]) },
  'turtle\\turtlechristmas': { graft: 'turtle\\turtle', part: 2, scale: 1.4, fit: fit(0.66, [0.78, 0.09, 0.91], [0.68, 0.02, 0.9]) },
  'frog\\wizardfrog': { graft: 'frog\\frog', part: 1, fit: fit(0.72, [0.1, 0, 0.15], [0.1, 0, 0.255]) },
  'golemstone\\golemcannonstone': { graft: 'golemstone\\golemstone', part: 0, notIn: 'golemstone\\golemstone' },
  'gryphon\\gryphon_mount': { from: 'hd:elitegryphon\\elitegryphonarmored' },
  'wyvern\\wyvern_mount': { from: 'dm:elitewyvernarmored\\elitewyvernarmored', types: { 0: 11, 2: 12 } },
  // no HD body exists: the old model keeps, its built-in picture is the server's again
  'wight\\wight': { old: true }, 'cryptscarab\\crypt_scarab': { old: true }, 'bearmountalt\\bearmountalt': { old: true }, 'silithidtankboss\\silithidtankboss_damaged': { old: true },
};
R.skins = { // new skin files from DMorph's conversions
  'larva\\larvaskinwhite_zhd': 'larva2\\larva2_s2141746', 'larva\\larvaskingreen_zhd': 'larva2\\larva2_s2141744', 'larva\\larvaskinyellow_zhd': 'larva2\\larva2_s2141751', 'larva\\larvaskindarkred_zhd': 'larva2\\larva2_s2141742',
  'larva\\larvaskindarkbrown_zhd': 'larva2\\larva2_s2141740', 'larva\\larvaskindarkpurple_zhd': 'larva2\\larva2_s2141741', 'fireelemental\\fireelementalgreenskin_zhd': 'fireelemental2\\fireelemental2_s2132926', 'fireelemental\\fireelementalgreenfx_zhd': 'fireelemental2\\fireelemental2_s2132928',
};
R.blizzard = { 'elitewyvernarmored\\elitewyvernarmored': 667133 }; // filed under another name there
// the old creatures HD left alone (hdnewer.js): body, size and skins
for (const [m, a] of Object.entries(require("./hdnewer.js"))) {
  const d = m.slice(0, m.indexOf("\\") + 1), map = {}, src = a.from && a.from.split(":"), nd = src && src[1].slice(0, src[1].indexOf("\\") + 1), dm = src && src[0] === "dm", stem = a.stem ?? (src && src[1].slice(nd.length));
  const at = s => dm ? "dm:" + nd + stem + s : "..\\" + nd + s;
  for (const [old, v] of Object.entries(a.skins || {})) {
    const [body, second, like, more] = Array.isArray(v) ? v : [v], n = (old || "plain") + (a.tag || "");
    if (!body) { map[old] = [""]; continue; }
    if (body[0] === "~") R.paint[d + n] = [at(body.slice(1)), like || old, undefined, more]; else if (dm) R.skins[d + n + "_zhd"] = at(body).slice(3); else R.copy[d + n + "_zhd"] = nd + body;
    map[old] = [n + "_zhd"]; if (second) { const s = "zhd" + second; R.skins[d + s] = at(second).slice(3); map[old].push(s); }
    if (a.hat) map[old].push(a.hat.skin);
  }
  for (const [old, n] of Object.entries(a.names || {})) map[old] = [n];
  Object.assign(R.paint, a.paint);
  R.models[m] = { from: a.from, use: a.use, scale: a.scale, hat: a.hat, moves: a.moves, map };
}
// the old forest trolls (hdtrolls.js): new bodies, model rows of their own where one old model had several outfits
const T = require('./hdtrolls.js'); Object.assign(R.models, T.models, T.like); R.newModels = T.newRows; R.sheets = T.sheets; R.sheet = T.make; R.sheetName = n => 'troll\\' + T.name(n) + '_zhd';
// old models without a newer Blizzard version whose skin HD replaced: the server's picture back as <name>_srv
const all = JSON.parse(require('fs').readFileSync(__dirname + '/hdoldskins.json', 'utf8'));
R.old = Object.fromEntries([9723, 15655, 18089, 18091, 20415, 20427].map(i => [i, all[i] || all[20427]]));
R.oldDir = { 9723: 'drake', 15655: 'silithidtankboss', 18089: 'bearmountalt', 18091: 'bearmountalt', 20415: 'northrendbearmount', 20427: 'northrendbearmount' };
module.exports = R;
