// hdtrolls: Blizzard's newest forest trolls (the Amani of 12.0) for the 47 looks on the six old troll models (2 Jan 2027).
// Old model + old skin -> outfit, body colour, armour, hair. Outfits are pieces of the two big bodies DMorph converted, cut
// out by hdslim.js; the skulls on poles of the chiefs are the old model's own, moved over by hdgraft.js.
const M = 'dm:amanitrollmale\\amanitrollmale', C = 'dm:amanitrollcastermale\\amanitrollcastermale';
// pieces: body 0, tall hair 1, braids 3 4, long tusks 6, ears 8, eyes 18, beard 17, and the clothes
const outfits = {
  scout: { from: M, parts: [0, 1, 6, 8, 18, 12] },            // bone and fur, no feathers
  melee: { from: M, parts: [0, 1, 6, 8, 18, 10] },            // feathers on arms and legs
  fur: { from: M, parts: [0, 1, 6, 8, 18, 13] },              // fur over one shoulder
  elder: { from: M, parts: [0, 1, 3, 4, 6, 8, 18, 17, 13] },  // the same with braids and a beard
  mask: { from: C, parts: [0, 2, 7, 9, 21, 22, 23, 24, 25], types: { 0: 12, 6: 13 }, still: true }, // the wooden mask
  caster: { from: M, parts: [0, 1, 6, 8, 18, 16] },           // stone shoulder pads
  chief: { from: M, parts: [0, 1, 3, 4, 6, 8, 18, 16], skulls: 'junglebloodscalpboss' },
  darkchief: { from: M, parts: [0, 1, 3, 4, 6, 8, 18, 16], skulls: 'junglesplitskullboss' },
  icechief: { from: M, parts: [0, 1, 3, 4, 6, 8, 18, 17, 13], skulls: 'arcticfrostmaneboss' },
};
// the chiefs keep their two skulls on poles: the corners only the old chief has, with its own picture
const poles = s => ({ model: 'troll\\trolljungleboss', notIn: 'troll\\trolljunglecaster', picture: 'troll\\trollskin' + s, fit: p => { const x = p[0] * 1.136 + 0.28, z = p[2] * 1.136 - 2.2, c = Math.cos(.3), s = Math.sin(.3); return [x * c - z * s - 0.16, p[1] * 1.136, z * c + x * s + 2.04]; } });
// colours: [old skin whose body it copies, war paint]; hair: [Blizzard's hair, old skin whose hair it copies or nothing]
const S = 'trollskin';
const skins = { navy: [S], green: [S + 'jungleforestscout'], greenred: [S + 'jungleforestmelee', 'band', [150, 34, 26]], blue: [S + 'junglebloodscalpscout'], bluered: [S + 'junglebloodscalpmelee', 'band', [158, 36, 24]],
  ice: [S + 'arcticfrostmanescout'], icedark: [S + 'arcticfrostmanemelee', 'band', [52, 60, 96]], grey: [S + 'junglesplitskullscout'], greyskull: [S + 'junglesplitskullmelee', 'skull', [214, 212, 204]] };
// and the sheet whose shaved sides have that colour already
const hair = { red: [6937833, null, 6838216], purple: [6937837, S + 'jungleforestscout', 6838218], navy: [6937840, S + 'junglesplitskullscout', 6838219], ice: [6937838, S + 'arcticfrostmanescout', 6838219] };
const armour = { red: 6838212, purple: 6838213, blue: 6838214, brown: 7096389 };
const blizzard = { skin: 6838219 };
// old model -> old skin -> [outfit, body, armour, hair]
const f = S + 'arcticfrostmane', b = S + 'junglebloodscalp', k = S + 'junglesplitskull', j = S + 'jungleforest';
const looks = {
  'troll\\troll': { [S]: ['scout', 'navy', 'blue', 'navy'], [S + 'green']: ['melee', 'greenred', 'purple', 'red'], [b + 'melee']: ['melee', 'bluered', 'red', 'red'], [b + 'scout']: ['scout', 'blue', 'red', 'red'], [b + 'caster']: ['mask', 'blue', null, 'red'],
    [j + 'melee']: ['melee', 'greenred', 'red', 'red'], [j + 'scout']: ['scout', 'green', 'purple', 'purple'], [f + 'melee']: ['fur', 'icedark', 'brown', 'ice'], [f + 'scout']: ['scout', 'ice', 'brown', 'ice'], [f + 'caster']: ['elder', 'ice', 'brown', 'ice'] },
  'troll\\trollmelee': { [f + 'melee']: ['fur', 'icedark', 'brown', 'ice'], [b + 'melee']: ['melee', 'bluered', 'red', 'red'], [k + 'melee']: ['melee', 'greyskull', 'blue', 'navy'] },
  'troll\\trollwhelp': { [b + 'scout']: ['scout', 'blue', 'red', 'red'], [k + 'scout']: ['scout', 'grey', 'blue', 'navy'] },
  'troll\\trolljunglecaster': { [b + 'caster']: ['caster', 'blue', 'purple', 'red'], [j + 'caster']: ['caster', 'green', 'purple', 'red'], [k + 'caster']: ['caster', 'greyskull', 'blue', 'navy'] },
  'troll\\trolljungleboss': { [b + 'boss']: ['chief', 'blue', 'purple', 'red'], [j + 'boss']: ['chief', 'green', 'purple', 'red'], [k + 'boss']: ['darkchief', 'greyskull', 'blue', 'navy'] },
  'troll\\trollforestboss': { [f + 'boss']: ['icechief', 'ice', 'brown', 'ice'] },
};
const scale = 0.88; // the eyes of a standing troll are as high as before; the new mohawk is taller
// the model rows: six old ones, and three more (free numbers, well above the server's and DMorph's)
const rowOf = { 'troll\\troll': 'melee', 'troll\\trollmelee': 'melee', 'troll\\trollwhelp': 'scout', 'troll\\trolljunglecaster': 'caster', 'troll\\trolljungleboss': 'chief', 'troll\\trollforestboss': 'icechief' };
const rows = { scout: 118, melee: 42, caster: 116, chief: 117, icechief: 120, mask: 90401, elder: 90402, fur: 90403, darkchief: 90404 };
const sheets = new Map(), name = n => 'amani_' + n, body = n => 'skin_' + n, hr = (h, s) => `hair_${h}_${s}`, kin = { navy: 'navy', green: 'green', greenred: 'green', blue: 'blue', bluered: 'blue', ice: 'ice', icedark: 'ice', grey: 'grey', greyskull: 'grey' };
const models = {}, like = {};
for (const [o, a] of Object.entries(outfits)) models['troll\\' + name(o)] = { ...a, skulls: a.skulls && poles(a.skulls), slim: true };
for (const [m, l] of Object.entries(looks)) { const map = {}, to = {}; for (const [old, [o, s, ar, h]] of Object.entries(l)) { map[old] = [ar ? name('armour_' + ar) + '_zhd' : '', name(body(s + '_' + h)) + '_zhd', name(hr(h, kin[s])) + '_zhd']; to[old] = rows[o]; sheets.set(body(s + '_' + h), ['skin', s, h]); sheets.set(hr(h, kin[s]), ['hair', h, kin[s]]); if (ar) sheets.set('armour_' + ar, ['armour', ar]); }
  like[m] = { scale, map, to, use: 'troll\\' + name(rowOf[m]) + '_zhd' }; }
const newRows = Object.fromEntries(['mask', 'elder', 'fur', 'darkchief'].map(o => [rows[o], { like: 42, file: 'troll\\' + name(o) + '_zhd' }]));

// ---- the pictures. px: {w, h, p: RGBA}
const sum = (r, g, b) => [r + g + b, r - g, 2 * b - r - g];
const stat = (t, pick) => { const s = [0, 0, 0], q = [0, 0, 0]; let n = 0; for (let i = 0; i < t.w * t.h; i++) { const z = i * 4, w = pick(t.p[z], t.p[z + 1], t.p[z + 2], t.p[z + 3], (i % t.w) / t.w, (i / t.w | 0) / t.h); if (!w) continue; const v = sum(t.p[z], t.p[z + 1], t.p[z + 2]); n += w; for (let c = 0; c < 3; c++) { s[c] += v[c] * w; q[c] += v[c] * v[c] * w; } } return s.map((x, c) => [x / n, Math.sqrt(Math.max(0, q[c] / n - (x / n) ** 2))]); };
const inside = (x, y, l) => l.some(([a, b, c, d]) => x >= a && x < c && y >= b && y < d);
const oldSkin = [[0, .14, .36, .28], [0, .48, .36, .57]], oldHair = [[.4, .33, .55, .56]]; // upper arm and hand, the mohawk
const clamp = x => Math.max(0, Math.min(255, Math.round(x))), step = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
// Blizzard's green skin, not its tusks, cloth or fur. In the folds it is a dark olive, so there the place in the sheet counts
const skinAt = [[0, 0, .17, .62], [.28, 0, .5, .335], [.28, .43, .5, 1], [.5, 0, .88, .715]], patch = [0, .63, .276, 1];
const isGreen = (r, g, b) => { const m = Math.max(r, g, b, 1); return step(.03, .12, (g - r) / m) * step(-.06, .02, (g - b) / m); };
const isSkin = (r, g, b, x, y) => { if (inside(x, y, [patch])) return step(.09, .03, x); const w = isGreen(r, g, b); if (!inside(x, y, skinAt)) return w; const m = Math.max(r, g, b, 1); return Math.max(w, step(-.3, -.15, (g - r) / m) * step(-.02, .1, (g - b) / m), step(70, 30, r + g + b)); };
function shift(t, from, to, weight) { const o = Buffer.from(t.p); for (let i = 0; i < t.w * t.h; i++) { const z = i * 4, [r, g, b] = [o[z], o[z + 1], o[z + 2]], w = weight(r, g, b, (i % t.w) / t.w, (i / t.w | 0) / t.h); if (w <= 0) continue; const v = sum(r, g, b), dark = Math.min(1, v[0] / 90), x = v.map((y, c) => (y - from[c][0]) * Math.min(c ? 1.4 : 1.25, from[c][1] > 1 ? to[c][1] / from[c][1] : 0) + to[c][0]), L = x[0] * dark + v[0] * (1 - dark), B = (L + x[2] * dark) / 3, s = L - B, n = [(s + x[1] * dark) / 2, (s - x[1] * dark) / 2, B]; [r, g, b].forEach((y, c) => o[z + c] = clamp(y + (n[c] - y) * w)); } return { w: t.w, h: t.h, p: o }; }
const noise = (x, y) => { const h = (a, b) => { const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return s - Math.floor(s); }, i = Math.floor(x), j = Math.floor(y), u = x - i, v = y - j; return (h(i, j) * (1 - u) + h(i + 1, j) * u) * (1 - v) + (h(i, j + 1) * (1 - u) + h(i + 1, j + 1) * u) * v; };
// war paint on the face (seen from the front in the sheet: middle 0.706, eyes at 0.31, nose 0.4, mouth 0.5)
function warpaint(t, kind, col) { const o = t.p; for (let y = 0; y < t.h * .8 | 0; y++) for (let x = t.w / 2 | 0; x < t.w * .88 | 0; x++) { const X = (x / t.w - .706) * 2, Y = y / t.h, ax = Math.abs(X), rough = (noise(x / 9, y / 26) - .5) * .05 + (noise(x / 3, y / 5) - .5) * .02; let w = 0;
    if (kind === 'band') { w = step(.02, -.01, Math.abs(Y - .315) - .05 - rough) * step(.25, .2, ax + rough); // across the eyes
      w = Math.max(w, step(.016, -.012, Math.abs(ax - .165) - .024 - rough * .6) * step(.6, .48, Y + rough) * step(.3, .34, Y)); w = Math.max(w, step(.016, -.012, ax - .028 - rough * .5) * step(.06, .13, Y) * step(.45, .4, Y)); }
    else { w = step(1.03, .92, Math.hypot(ax / .25, (Y - .37) / .3) + rough * 2) * step(.8, 1.2, Math.hypot((ax - .114) / .075, (Y - .31) / .055) + rough) * step(.75, 1.15, Math.hypot(ax / .045, (Y - .405) / .035)); // a skull: eyes, nose and teeth stay dark
      if (Math.abs(Y - .5) < .05 && ax < .17) w *= (Math.abs(((ax + .5) * 30) % 1 - .5) < .38 ? 1 : .3) * (Math.abs(Y - .5) < .007 ? .25 : 1); }
    if (w <= 0) continue; const z = (y * t.w + x) * 4, L = (o[z] + o[z + 1] + o[z + 2]) / 3, lit = Math.min(1.25, L / 105 * .75 + .3); w *= .82; for (let c = 0; c < 3; c++) o[z + c] = clamp(o[z + c] * (1 - w) + col[c] * lit * w); } return t; }
// make(sheet, blp(path, most) -> picture, old(name) -> path, blizz(id) -> path)
function make([kind, a, c], blp, old, blizz) {
  if (kind === 'armour') return blp(blizz(armour[a]), 1024);
  const rect = l => (r, g, b, al, x, y) => inside(x, y, l) && al > 127 && r + g + b > 24 ? 1 : 0, sk = s => blp(old('troll\\' + skins[s][0]), 512);
  if (kind === 'skin') { const t = blp(blizz(blizzard.skin), 1024), to = stat(sk(a), rect(oldSkin)), from = stat(t, (r, g, b, al, x, y) => r + g + b > 24 && inside(x, y, skinAt) ? isGreen(r, g, b) : 0), s = blp(blizz(hair[c][2]), 1024);
    for (let y = t.h * patch[1] | 0; y < t.h; y++) s.p.copy ? s.p.copy(t.p, y * t.w * 4, y * t.w * 4, (y * t.w + (t.w * patch[2] | 0)) * 4) : t.p.set(s.p.subarray(y * t.w * 4, (y * t.w + (t.w * patch[2] | 0)) * 4), y * t.w * 4);
    let q = t; if (c === 'navy' || c === 'purple') q = shift(q, stat(q, (r, g, b, al, x, y) => x > .1 && inside(x, y, [patch]) ? 1 : 0), calm(stat(blp(old('troll\\' + hair[c][1]), 512), rect(oldHair)), 1, .4), (r, g, b, x, y) => inside(x, y, [patch]) ? 1 : 0);
    q = shift(q, from, to, isSkin); return skins[a][1] ? warpaint(q, skins[a][1], skins[a][2]) : q; }
  let t = blp(blizz(hair[a][0]), 512); // the roots are green: the scalp shows through
  const roots = stat(t, (r, g, b, al, x, y) => x < .07 && y > .4 ? 1 : 0), to = calm(stat(sk(c), rect(oldSkin)), .45, .45);
  if (hair[a][1]) t = shift(t, stat(t, (r, g, b, al, x, y) => x > .34 && y > .36 ? 1 : 0), calm(stat(blp(old('troll\\' + hair[a][1]), 512), rect(oldHair)), 1, .25), () => 1);
  return shift(t, roots, to, (r, g, b, x) => step(.24, .07, x));
}
// darker by k, its colours (not its light) less mixed by m
const calm = (s, k, m) => s.map(([a, d], c) => [a * k, d * (c ? m : k)]);
module.exports = { models, like, newRows, sheets, make, name, looks, skins, outfits };
