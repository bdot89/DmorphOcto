// hdtables: the game tables for the HD creature (C) and sound (S) packs, and our repairs (1 Jan 2027).
//   bun tools/hdtables.js <casc.exe> <game Data> <folder with patch-hd-C/S.mpq> <repaired files, from hdskins.js> <out folder>
// Writes one archive per pack, so each pack can be switched off alone, and HD needs no DMorph pack:
//   patch-hd-C2, patch-hd-S2         the server's tables + HD's changes + our repairs (hdrepairs.js). Load after the HD packs, before DMorph's.
//   patch-Z-zhd-C2, patch-Z-zhd-S2   DMorph's core tables + the same. Only for players who have patch-Z-octo-core.mpq.
//                      C2 also holds HD's copy of the models that DMorph ships under the same name (other shape, other
//                      textures), as <name>_zhd.m2 (DMorph itself has names ending in _hd), and HD's rows point at those: nobody gets the other's model.
// Who wins, field by field against the newest server table: HD's value when HD changed it on purpose; the server's when
// HD only has the value of an older game/server version; DMorph's when DMorph changed the row itself.
// A look for which HD names a picture or model that is in none of the installed HD packs (Blackrock orcs: it is in the
// character pack A) keeps the server's version, when that one is complete and HD doesn't replace its model.
// Run again after a server patch that changes these tables and after every DMorph core build.
const fs = require('fs'), path = require('path'), { spawnSync } = require('child_process');
const [casc, data, hdDir, fixes, out] = process.argv.slice(2);
const R = require('./hdrepairs.js');
// text columns are written down, never guessed (a wrong guess crashed HD players on 16 Dec)
const TABLES = {
  CreatureModelData: { hd: 'C', fields: 16, text: [2] },
  CreatureDisplayInfo: { hd: 'C', fields: 12, text: [6, 7, 8], group: [1, 6, 7, 8] }, // model + its textures belong together
  CreatureSoundData: { hd: 'C', fields: 30, text: [] },
  SoundEntries: { hd: 'S', fields: 29, text: [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 23], group: [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23] },
};
const tmp = fs.mkdtempSync(path.join(require('os').tmpdir(), 'hdt'));
function read(arc, name, t) {
  if (!fs.existsSync(arc)) return null;
  const f = path.join(tmp, path.basename(arc) + '.' + name);
  spawnSync(casc, ['mpqget', arc, 'DBFilesClient\\' + name + '.dbc', f]);
  if (!fs.existsSync(f)) return null;
  const b = fs.readFileSync(f), n = b.readUInt32LE(4), F = b.readUInt32LE(8), R = b.readUInt32LE(12), S = b.readUInt32LE(16);
  if (b.toString('latin1', 0, 4) !== 'WDBC' || R !== F * 4 || b.length < 20 + n * R + S) throw new Error(arc + ' ' + name + ': broken table');
  if (F !== t.fields) return null; // the 1.0 layout of an old archive
  const st = 20 + n * R, rows = new Map();
  for (let i = 0; i < n; i++) {
    const r = [];
    for (let k = 0; k < F; k++) {
      const v = b.readUInt32LE(20 + i * R + k * 4);
      if (!t.text.includes(k)) { r.push(v); continue; }
      if (v >= S || (v > 0 && b[st + v - 1] !== 0)) throw new Error(`${arc} ${name} row ${r[0]} field ${k} is not text`);
      let e = st + v; while (b[e]) e++;
      r.push(b.toString('latin1', st + v, e));
    }
    if (rows.has(r[0])) throw new Error(arc + ' ' + name + ': id ' + r[0] + ' twice');
    rows.set(r[0], r);
  }
  return rows;
}
const eq = (a, b) => typeof a === 'string' ? a.toLowerCase() === b.toLowerCase() : a === b;
const same = (a, b) => a.every((v, i) => eq(v, b[i]));
function write(file, rows, t) {
  const ids = [...rows.keys()].sort((a, b) => a - b), strs = [Buffer.from([0])], at = new Map([['', 0]]); let len = 1;
  const body = Buffer.alloc(ids.length * t.fields * 4);
  ids.forEach((id, i) => rows.get(id).forEach((v, k) => {
    if (t.text.includes(k)) {
      if (!at.has(v)) { at.set(v, len); const s = Buffer.from(v + '\0', 'latin1'); strs.push(s); len += s.length; }
      v = at.get(v);
    }
    body.writeUInt32LE(v, (i * t.fields + k) * 4);
  }));
  const h = Buffer.alloc(20); h.write('WDBC', 0, 'latin1');
  [ids.length, t.fields, t.fields * 4, len].forEach((v, i) => h.writeUInt32LE(v, 4 + i * 4));
  fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, Buffer.concat([h, body, ...strs]));
}
const P = n => path.join(data, n), core = P('patch-Z-octo-core.mpq');
const servers = ['patch-9.mpq', 'patch-8.mpq', 'patch-7.mpq', 'patch-6.mpq', 'patch-5.mpq', 'patch-4.mpq', 'patch-3.mpq', 'patch-2.mpq', 'patch-1.mpq', 'patch.MPQ', 'dbc.MPQ'];
// every file name (lower case) in the archives of a folder
function filesIn(dir, want) {
  const set = new Set();
  for (const n of fs.readdirSync(dir).filter(n => /\.mpq$/i.test(n) && want(n))) {
    const r = spawnSync(casc, ['mpqls', path.join(dir, n)], { encoding: 'latin1', maxBuffer: 1 << 28 });
    for (const l of r.stdout.split(/\r?\n/)) if (l) set.add(l.toLowerCase().replace(/\//g, '\\'));
  }
  return set;
}
function ownNames(rows, added) { // CreatureModelData rows that came from HD and whose model DMorph ships too
  const theirs = filesIn(data, n => /^patch-Z-octo-/i.test(n)), done = new Map();
  for (const id of added) {
    const r = rows.get(id), m2 = r[2].replace(/\.(mdx|m2)$/i, '') + '.m2';
    if (!theirs.has(m2.toLowerCase())) continue;
    const own = m2.replace(/\.m2$/i, '_zhd.m2');
    if (theirs.has(own.toLowerCase())) throw new Error(own + ' is taken');
    if (!done.has(own.toLowerCase())) {
      const f = path.join(dirs['patch-Z-zhd-C2.mpq'], ...own.split('\\')); fs.mkdirSync(path.dirname(f), { recursive: true });
      const mine = path.join(fixes, ...m2.split('\\'));
      if (fixed.has(m2.toLowerCase())) fs.copyFileSync(mine, f); else spawnSync(casc, ['mpqget', path.join(hdDir, 'patch-hd-C.mpq'), m2, f]);
      if (!fs.existsSync(f)) { done.set(own.toLowerCase(), false); continue; }
      if (fs.readFileSync(f).toString('latin1', 0, 4) !== 'MD20' || fs.readFileSync(f).readUInt32LE(4) !== 256) throw new Error(m2 + ' is not a 1.12 model');
      done.set(own.toLowerCase(), true);
    }
    if (done.get(own.toLowerCase())) r[2] = own.replace(/\.m2$/i, '.mdx');
  }
  console.log(`patch-Z-zhd-C2.mpq: ${[...done.values()].filter(Boolean).length} HD models get their own name (DMorph has another model under the same one)`);
}
const game = filesIn(data, n => !/^patch-(Z-|hd-)/i.test(n));
for (const d of new Set([hdDir, data])) for (const n of filesIn(d, n => /^patch-(hd|Z-zhd)-.\.mpq$/i.test(n))) game.add(n);
function complete(look, models) { // every picture the look names is there, and the model
  const m = models.get(look[1]); if (!m) return false;
  const p = m[2].toLowerCase().replace(/\.(mdx|m2)$/, ''), dir = p.slice(0, p.lastIndexOf('\\') + 1);
  return game.has(p + '.m2') && [6, 7, 8].every(i => !look[i] || game.has(dir + look[i].toLowerCase() + '.blp'));
}
// HD replaces the model file itself: the server's picture wouldn't fit its shape, so HD's look stays whatever it lacks
const hdFiles = filesIn(hdDir, n => /^patch-hd-C\.mpq$/i.test(n));
if (!hdFiles.size) throw new Error('patch-hd-C.mpq is not in ' + hdDir);
const hdModel = (look, models) => models.has(look[1]) && hdFiles.has(models.get(look[1])[2].toLowerCase().replace(/\.(mdx|m2)$/, '') + '.m2');
const models = {}; // archive -> its merged CreatureModelData, before HD's models get their own names
const dirs = Object.fromEntries(['patch-hd-C2', 'patch-hd-S2', 'patch-Z-zhd-C2', 'patch-Z-zhd-S2'].map(n => [n + '.mpq', path.join(tmp, n)]));
const packOf = (arc, pack) => arc.replace(/.2\.mpq$/, pack + '2.mpq');
const fixed = new Set(); (function walk(d, r) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const q = r + e.name; e.isDirectory() ? walk(path.join(d, e.name), q + '\\') : fixed.add(q.toLowerCase()); } })(fixes, '');
for (const f of fixed) game.add(f);
fs.cpSync(fixes, dirs['patch-hd-C2.mpq'], { recursive: true });
const f32 = { to: v => { const b = Buffer.alloc(4); b.writeFloatLE(v); return b.readUInt32LE(0); }, from: v => { const b = Buffer.alloc(4); b.writeUInt32LE(v); return b.readFloatLE(0); } };
const modelName = r => r[2].toLowerCase().replace(/\.(mdx|m2)$/, '').replace(/^creature\\/, '');
// our repairs. A row DMorph changed itself stays DMorph's.
function repairModels(arc, rows, base, server) {
  let n = 0; for (const id of R.keepModelOf) { const m = looks.get(id)[1]; if (same(base.get(m), server.get(m))) { rows.set(m, server.get(m).slice()); n++; } }
  for (const [id, r] of rows) { const a = R.models[modelName(r)]; if (!a) continue; if (base.has(id) && !same(base.get(id), server.get(id))) { console.log(arc + ': model ' + id + ' stays DMorph\'s'); continue; }
    r[2] = 'Creature\\' + (a.use ? a.use : modelName(r) + '_zhd') + '.mdx'; n++; }
  for (const [id, a] of Object.entries(R.newModels)) { if (rows.has(+id)) throw new Error('model number ' + id + ' is taken'); const r = server.get(a.like).slice(); r[0] = +id; r[2] = 'Creature\\' + a.file + '.mdx'; rows.set(+id, r); n++; }
  console.log(`${arc}: ${n} models repaired`);
}
function repairLooks(arc, rows, base, server) {
  let n = 0; const ok = id => !base.has(id) || same(base.get(id), server.get(id)), kept = [], touched = new Set();
  const edit = (id, f) => { if (!rows.has(id)) throw new Error('no look ' + id); if (!ok(id)) { kept.push(id); return; } const r = rows.get(id).slice(); f(r); rows.set(id, r); touched.add(id); };
  for (const id of R.keep) edit(id, r => server.get(id).forEach((v, i) => r[i] = v));
  for (const [id, r] of [...rows]) { const m = serverModels.get(r[1]), a = m && R.models[modelName(m)]; if (!a) continue;
    edit(id, r => { if (a.scale) r[4] = f32.to(f32.from(r[4]) * a.scale); if (a.skins) a.skins.forEach((s, i) => r[6 + i] = s); if (a.skin) r[6] = a.skin(r[6]);
      if (a.map) { const s = a.map[r[6].toLowerCase().replace(/\.blp$/, '')]; if (!s) throw new Error(id + ': no newer skin for ' + r[6]); if (a.to) r[1] = a.to[r[6].toLowerCase().replace(/\\.blp$/, '')]; for (const k of [0, 1, 2]) r[6 + k] = s[k] || ''; } }); }
  for (const [id, o] of Object.entries(R.old)) edit(+id, r => { for (const [k, s] of Object.entries(o)) { if (r[6 + +k].toLowerCase() !== s.toLowerCase()) throw new Error(id + ' has ' + r[6 + +k] + ', not ' + s); r[6 + +k] = s + '_srv'; } });
  edit(565, r => { if (r[3] === 90006) r[3] = 0; }); // HD gives this creature model a character outfit, a row only pack A has
  for (const [id, o] of Object.entries(R.rows)) edit(+id, r => { if (o.modelLike) r[1] = rows.get(o.modelLike)[1]; for (const k of [0, 1, 2]) if (k in o) r[6 + k] = o[k]; });
  console.log(`${arc}: ${touched.size} looks repaired${kept.length ? ', DMorph\'s own kept: ' + kept.join(' ') : ''}`);
  for (const id of touched) if (!complete(rows.get(id), models[arc])) console.log(`  ${arc}: look ${id} lacks a file: ${models[arc].get(rows.get(id)[1])?.[2]} ${rows.get(id).slice(6, 9).join('|')}`);
}
const looks = read(P('patch-5.mpq'), 'CreatureDisplayInfo', TABLES.CreatureDisplayInfo); let serverModels;
for (const name in TABLES) {
  const t = TABLES[name], hd = read(path.join(hdDir, `patch-hd-${t.hd}.mpq`), name, t);
  const versions = servers.map(s => read(P(s), name, t)).filter(Boolean), server = versions[0], old = versions.slice(1);
  const merge = base => {
    const fromHd = [], rows = new Map([...base].map(([k, r]) => [k, r.slice()])), c = { hd: 0, added: 0, newer: 0, ours: 0 };
    for (const [id, h] of hd) {
      const s = server.get(id), b = rows.get(id);
      if (!s) { if (!b) { rows.set(id, h.slice()); fromHd.push(id); c.added++; } else if (!same(b, h)) c.ours++; continue; }
      const meant = h.map((v, i) => !eq(v, s[i]) && !old.some(o => o.has(id) && eq(o.get(id)[i], v)));
      if (!meant.includes(true)) { if (!same(h, s)) c.newer++; continue; }
      if (!b || !same(b, s)) { c.ours++; continue; } // DMorph's own version of this row
      const g = (t.group || []).some(i => meant[i]) ? t.group : [];
      rows.set(id, s.map((v, i) => meant[i] || g.includes(i) ? h[i] : v)); fromHd.push(id); c.hd++;
    }
    return { rows, c, fromHd };
  };
  for (const [arc, base] of [['patch-hd-C2.mpq', server], ['patch-Z-zhd-C2.mpq', read(core, name, t)]]) {
    if (!base) { console.log(`${arc}: ${name}: not in DMorph's core, the HD-only table serves both`); continue; }
    const { rows, c, fromHd } = merge(base);
    if (name === 'CreatureModelData') { serverModels = server; repairModels(arc, rows, base, server); }
    if (name === 'CreatureModelData') models[arc] = new Map([...rows].map(([k, r]) => [k, r.slice()]));
    if (name === 'CreatureDisplayInfo') {
      const back = [];
      for (const id of fromHd) if (!server.has(id) && !models[arc].has(rows.get(id)[1])) { rows.delete(id); console.log(`${arc}: look ${id} left out, HD gives it no model`); }
      for (const id of fromHd) if (rows.has(id) && server.has(id) && (!models[arc].has(rows.get(id)[1]) || (!hdModel(server.get(id), models[arc]) && !complete(rows.get(id), models[arc]) && complete(server.get(id), models[arc])))) { rows.set(id, server.get(id)); back.push(id); }
      console.log(`${arc}: ${back.length} looks stay the server's, HD's picture isn't in the packs: ${back.join(' ')}`);
    }
    if (name === 'CreatureDisplayInfo') repairLooks(arc, rows, base, server);
    if (name === 'SoundEntries') console.log(`${arc}: sounds repaired:\n  ` + require('./hdnames.js').sounds(rows, n => game.has(n), server).join('\n  '));
    for (const id of base.keys()) if (!rows.has(id)) throw new Error('row lost');
    if (arc === 'patch-Z-zhd-C2.mpq' && name === 'CreatureModelData') ownNames(rows, fromHd);
    const save = (pack, x) => write(path.join(dirs[packOf(arc, pack)], 'DBFilesClient', name + '.dbc'), x, t);
    save(t.hd, rows);
    console.log(`${arc}: ${name}: ${c.hd} HD rows, ${c.added} added, ${c.newer} kept the server's newer one, ${c.ours} kept DMorph's, ${rows.size} rows (base ${base.size})`);
  }
}
fs.mkdirSync(out, { recursive: true });
for (const arc in dirs) {
  if (!fs.existsSync(dirs[arc])) continue;
  const r = spawnSync(casc, ['mkmpq', path.join(out, arc), dirs[arc]], { encoding: 'utf8' });
  console.log((r.stdout || '').trim().split('\n').pop());
}
