// hdchars: the game tables for the HD character (A) and gear (G) packs (1 Jan 2027).
//   bun tools/hdchars.js <casc.exe> <game Data> <folder with patch-hd-A.mpq and patch-hd-G.mpq> <out folder>
// Writes folders (hdpack.js adds the repaired files and packs them):
//   <out>/alone/A2, G2    the server's newest tables + HD's changes
//   <out>/dmorph/A2, G2   DMorph's core tables + HD's changes
// Rows are matched by what they ARE, not by ID, in tables HD numbers differently (December: by ID = crash after login).
// Field by field: HD's value where HD changed the server's on purpose; the server's newest where HD only has an older one;
// DMorph's where DMorph changed it and HD didn't.
const fs = require('fs'), path = require('path'), { spawnSync } = require('child_process');
const [casc, data, hdDir, out] = process.argv.slice(2);
// text columns are written down, never guessed (a wrong guess crashed HD players on 16 Dec)
const T = {
  CharSections: { hd: 'A', fields: 10, text: [6, 7, 8], key: [1, 2, 3, 4, 5], group: [6, 7, 8] },
  CharHairGeosets: { hd: 'A', fields: 6, text: [], key: [1, 2, 3] },
  CharacterFacialHairStyles: { hd: 'A', fields: 9, text: [], key: [0, 1, 2], noId: true },
  CreatureDisplayInfoExtra: { hd: 'A', fields: 19, text: [18] },
  HelmetGeosetVisData: { hd: 'A', fields: 6, text: [] },
  ItemDisplayInfo: { hd: 'G', fields: 23, text: [1, 2, 3, 4, 5, 14, 15, 16, 17, 18, 19, 20, 21] },
};
const tmp = fs.mkdtempSync(path.join(require('os').tmpdir(), 'hdc'));
function read(arc, name) {
  const t = T[name]; if (!fs.existsSync(arc)) return null;
  const f = path.join(tmp, path.basename(arc) + '.' + name); spawnSync(casc, ['mpqget', arc, 'DBFilesClient\\' + name + '.dbc', f]);
  if (!fs.existsSync(f)) return null;
  const b = fs.readFileSync(f), n = b.readUInt32LE(4), F = b.readUInt32LE(8), R = b.readUInt32LE(12), S = b.readUInt32LE(16), st = 20 + n * R;
  if (b.toString('latin1', 0, 4) !== 'WDBC' || R !== F * 4 || b.length < st + S) throw Error(arc + ' ' + name + ': broken table');
  if (F !== t.fields) return null;
  const rows = []; for (let i = 0; i < n; i++) { const r = []; for (let k = 0; k < F; k++) { const v = b.readUInt32LE(20 + i * R + k * 4); if (!t.text.includes(k)) { r.push(v); continue; } if (v >= S || (v > 0 && b[st + v - 1] !== 0)) throw Error(`${arc} ${name} row ${r[0]} field ${k} is not text`); let e = st + v; while (b[e]) e++; r.push(b.toString('latin1', st + v, e)); } rows.push(r); }
  return rows;
}
// the game's own table has some looks twice: the key also counts which one it is
function index(name, rows) { const t = T[name], m = new Map(), seen = {}; if (!rows) return m; for (const r of rows.slice().sort((a, b) => t.noId ? 0 : a[0] - b[0])) { let k = (t.key || [0]).map(i => r[i]).join(); if (t.key) { const o = seen[k] = (seen[k] || 0) + 1; if (o > 1) k += '#' + o; } if (m.has(k)) throw Error(name + ' ' + k + ' twice'); m.set(k, r); } return m; }
const eq = (a, b) => String(a).toLowerCase() === String(b).toLowerCase();
function write(file, name, rows) {
  const t = T[name], list = t.noId ? rows : rows.slice().sort((a, b) => a[0] - b[0]), strs = [Buffer.from([0])], at = new Map([['', 0]]); let len = 1; const body = Buffer.alloc(list.length * t.fields * 4);
  if (!t.noId && new Set(list.map(r => r[0])).size !== list.length) throw Error(name + ': an ID twice');
  list.forEach((r, i) => r.forEach((v, k) => { if (t.text.includes(k)) { if (!at.has(v)) { at.set(v, len); const s = Buffer.from(v + '\0', 'latin1'); strs.push(s); len += s.length; } v = at.get(v); } body.writeUInt32LE(v >>> 0, (i * t.fields + k) * 4); }));
  const h = Buffer.alloc(20); h.write('WDBC', 0, 'latin1'); [list.length, t.fields, t.fields * 4, len].forEach((v, i) => h.writeUInt32LE(v, 4 + i * 4)); fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, Buffer.concat([h, body, ...strs]));
}
const P = n => path.join(data, n), core = P('patch-Z-octo-core.mpq'), servers = ['patch-9.mpq', 'patch-8.mpq', 'patch-7.mpq', 'patch-6.mpq', 'patch-5.mpq', 'patch-4.mpq', 'patch-3.mpq', 'patch-2.mpq', 'patch-1.mpq', 'patch.MPQ', 'dbc.MPQ'];
const all = {}; for (const name in T) { const v = servers.map(s => read(P(s), name)).filter(Boolean).map(r => index(name, r)); all[name] = { hd: index(name, read(path.join(hdDir, `patch-hd-${T[name].hd}.mpq`), name)), server: v[0], old: v.slice(1), core: index(name, read(core, name)) }; }
const BASE = 0x7fe; // the races whose models HD replaces: 1-10
function merge(name, base) {
  const t = T[name], { hd, server, old } = all[name], rows = new Map([...base].map(([k, r]) => [k, r.slice()])), c = { hd: 0, added: 0, newer: 0, both: 0 }; let next = Math.max(...[...base.values()].map(r => r[0])) + 1;
  for (const [k, h] of hd) {
    const s = server.get(k), b = rows.get(k), skip = t.key && !t.noId ? [0, ...t.key] : t.key || [0];
    if (!s) { if (!b) { const r = h.slice(); if (t.key && !t.noId) r[0] = next++; rows.set(k, r); c.added++; } continue; }
    if (!b) continue;
    const meant = h.map((v, i) => !skip.includes(i) && !eq(v, s[i]) && !old.some(o => o.has(k) && eq(o.get(k)[i], v)));
    if (!meant.includes(true)) { if (h.some((v, i) => !skip.includes(i) && !eq(v, s[i]))) c.newer++; continue; }
    const g = (t.group || []).some(i => meant[i]) ? t.group : [];
    if (b.some((v, i) => !eq(v, s[i]))) c.both++;
    rows.set(k, b.map((v, i) => meant[i] || (g.includes(i) && eq(v, s[i])) ? h[i] : v)); c.hd++;
  }
  return { rows, c };
}
// Helmets hide hair per race, one bit each. HD's bits count for the races it has models for, DMorph's for DMorph's own.
function helmets(rows) { const { hd, server, core } = all.HelmetGeosetVisData; const vis = id => hd.get(String(id)) || server.get(String(id)) || [0, 0, 0, 0, 0, 0];
  const use = new Map(); for (const [k, r] of all.ItemDisplayInfo.core) { const s = all.ItemDisplayInfo.server.get(k); if (!s) continue; const h = all.ItemDisplayInfo.hd.get(k) || s; for (const c of [12, 13]) if (r[c] && h[c]) { const q = vis(h[c]).slice(1).map(v => v & BASE).join(); const m = use.get(r[c]) || {}; m[q] = (m[q] || 0) + 1; use.set(r[c], m); } }
  let n = 0; for (const [k, r] of core) { const m = use.get(+k); const own = m ? Object.entries(m).sort((a, b) => b[1] - a[1])[0][0].split(',').map(Number) : hd.has(k) ? hd.get(k).slice(1).map(v => v & BASE) : null; if (!own) continue; const x = r.slice(); own.forEach((v, i) => x[i + 1] = ((r[i + 1] & ~BASE) | v) >>> 0); if (x.join() !== r.join()) n++; rows.set(k, x); }
  return n; }
const A = new Set(spawnSync(casc, ['mpqls', path.join(hdDir, 'patch-hd-A.mpq')], { encoding: 'latin1', maxBuffer: 1 << 28 }).stdout.toLowerCase().split(/\r?\n/).map(l => l.split('\t')[0]));
const have = new Set(A); for (const n of fs.readdirSync(data).filter(n => /^(patch(-[1-9])?|base|texture|model)\.mpq$/i.test(n))) for (const l of spawnSync(casc, ['mpqls', P(n)], { encoding: 'latin1', maxBuffer: 1 << 28 }).stdout.toLowerCase().split(/\r?\n/)) have.add(l.split('\t')[0]);
// race, sex, style, piece the server added later -> HD's closest shape (measured): dwarf 11, gnome 8, 10, 11
const BEARD = { '3,0,11,13': [6, 6, 6], '7,0,8,9': [6, 0, 0], '7,0,10,11': [4, 0, 0], '7,0,11,12': [3, 0, 0] };
const rebake = [], OWN = new Set([...require("./hdoutfits.json"), 13144, 15501, 15588, 15754, 15755, 15756, 15757, 15758, 15759, 15762, 15763, 9999001, 9999002]); // painted by hdbake.js / hdshop.js

for (const [dir, kind] of [['alone', 'server'], ['dmorph', 'core']]) for (const name in T) {
  let base = all[name][kind]; if (!base.size) { if (kind === 'core') { console.log(`${dir}: ${name}: not in DMorph's core, the HD-only table serves both`); } continue; }
  let { rows, c } = merge(name, base), more = '';
  if (name === 'HelmetGeosetVisData') { if (kind === 'core') { rows = new Map([...base].map(([k, r]) => [k, r.slice()])); more = `, ${helmets(rows)} rows with HD's bits for its own races`; } }
  if (name === 'CharSections') for (const [k, r] of rows) for (const i of [6, 7, 8]) if (r[i] && !have.has(r[i].toLowerCase()) && all[name].hd.has(k) && !eq(all[name].server.get(k)?.[i] ?? '', r[i])) { r[i] = all[name].server.get(k)[i]; more = ', a picture HD names but never made: server\'s'; }
  if (name === 'CharacterFacialHairStyles') { let n = 0; for (const [, r] of rows) { const b = BEARD[[r[0], r[1], r[2], r[6]].join()]; if (b) { b.forEach((v, i) => r[6 + i] = v); n++; } } if (n !== 4) throw Error('beards: ' + n); more = ', 4 beards the HD bodies lack: the closest HD one'; }
  if (name === 'CreatureDisplayInfoExtra') for (const [k, r] of rows) { // the outfit is the server's newest; HD's picture shows the one it was made for
    const s = all[name].server.get(k), h = all[name].hd.get(k); if (!s) continue; const pic = r[18]; const keep9 = h && h[9] === 7541 && s[9] === 12807; s.forEach((v, i) => r[i] = v); if (keep9) r[9] = 7541;
    const ok = h && A.has('textures\\bakednpctextures\\' + h[18].toLowerCase()); const painted = [1, 2, 3, 4, 6, 7, 10, 11, 12, 13, 14, 15, 16, 17];
    if (OWN.has(+k)) r[18] = `zhd_${k}.blp`; else if (ok && painted.every(i => h[i] === s[i])) r[18] = h[18]; else if (ok) r[18] = h[18]; else if (h || s[18]) { r[18] = s[18]; rebake.push([+k, ok ? 'old outfit' : h ? 'no HD picture' : 'new on the server']); } }
  write(path.join(out, dir, T[name].hd + '2', 'DBFilesClient', name + '.dbc'), name, [...rows.values()]);
  for (const k of base.keys()) if (!rows.has(k)) throw Error(name + ': row lost');
  console.log(`${dir}: ${name}: ${c.hd} HD rows, ${c.added} added, ${c.newer} kept the server's newer one, ${c.both} changed by both, ${rows.size} rows (base ${base.size})${more}`);
}
fs.writeFileSync(path.join(out, 'rebake.json'), JSON.stringify(rebake)); const q = {}; for (const [, w] of rebake) q[w] = (q[w] || 0) + 1; console.log('NPC pictures to make:', JSON.stringify(q));
