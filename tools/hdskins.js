// hdskins: makes the files of patch-hd-C2, the repairs to Project Reforged's creature pack (list: hdrepairs.js).
//   bun tools/hdskins.js <casc.exe> <HD creature tree> <server creature tree> <DMorph creature tree> <patch-hd-G.mpq> <out tree>
// The trees are unpacked archives (casc mpqout). Nothing here overwrites a picture of HD's or the server's: new names end
// in _zhd or _srv. Only repaired HD models keep their name.
const fs = require('fs'), path = require('path'), os = require('os'), { spawn } = require('child_process');
const R = require('./hdrepairs.js'), B = require('./hdblp.js'), { graft } = require('./hdgraft.js'), { cues } = require('./hdcues.js'), { moves } = require('./hdmoves.js'), { slim } = require('./hdslim.js'), MV = require('./hdmovements.js');
const [casc, hdT, svT, dmT, gear, out] = process.argv.slice(2);
const H = B.all(hdT), V = B.all(svT), M = B.all(dmT), C = n => path.win32.normalize('creature\\' + n).toLowerCase();
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'hds')), jobs = [], made = [];
const there = f => fs.existsSync(f) && fs.statSync(f).size > 0; // a picture made by an earlier run is kept; delete the out tree after changing colours
const put = (n, b) => { const f = path.join(out, ...C(n).split('\\')); if (b === '' && there(f)) { made.push(C(n)); return null; } fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, b); made.push(C(n)); return f; };
const need = (T, n, what) => { const f = T.get(C(n)); if (!f) throw Error(`${what}: ${n} is missing`); return f; };
// HD skin in the colours of another: same brightness spread and hue per picture; near-black stays black
const sp = c => [c[0] + c[1] + c[2], c[0] - c[1], 2 * c[2] - c[0] - c[1]];
function recolour(base, old, lim = 3, more = [0, 0]) {
  const b = B.blp(base, 4096), o = B.blp(old, 256);
  const st = t => { const s = [0, 0, 0], q = [0, 0, 0]; let n = 0; for (let i = 0; i < t.w * t.h; i++) { const z = i * 4, v = sp([t.p[z], t.p[z + 1], t.p[z + 2]]); if (v[0] < 24) continue; n++; for (let k = 0; k < 3; k++) { s[k] += v[k]; q[k] += v[k] * v[k]; } } return [0, 1, 2].map(k => [s[k] / n, Math.sqrt(Math.max(0, q[k] / n - (s[k] / n) ** 2))]); };
  const a = st(b), c = st(o), p = Buffer.alloc(b.p.length), g = [0, 1, 2].map(k => Math.min(a[k][1] > 1 ? c[k][1] / a[k][1] : 0, k ? lim : 1.6));
  for (let z = 0; z < p.length; z += 4) { const v = sp([b.p[z], b.p[z + 1], b.p[z + 2]]), w = v.map((x, k) => (x - a[k][0]) * g[k] + c[k][0] + (k ? more[k - 1] : 0)), dark = Math.min(1, v[0] / 90); const L = w[0] * dark + v[0] * (1 - dark), rg = w[1] * dark, by = w[2] * dark, B2 = (L + by) / 3, s = L - B2; const cl = x => Math.max(0, Math.min(255, Math.round(x))); p[z] = cl(B2); p[z + 1] = cl((s - rg) / 2); p[z + 2] = cl((s + rg) / 2); p[z + 3] = b.p[z + 3]; }
  return { w: b.w, h: b.h, p }; // BGRA
}
const run = a => new Promise((ok, no) => { const c = spawn(casc, a); let e = ''; c.stderr.on('data', d => e += d); c.stdout.on('data', d => e += d); c.on('close', r => r ? no(Error(a.join(' ') + ': ' + e.slice(-300))) : ok()); });
let n = 0;
const save = (name, make) => { const f = put(name + '.blp', ''); if (!f) return; const t = make(), raw = path.join(tmp, n++ + '.raw'); fs.writeFileSync(raw, t.p); jobs.push(() => run(['rawblp', raw, String(t.w), String(t.h), f])); };
// a model's picture name or kind
const u = (b, o) => b.readUInt32LE(o);
function retex(b, list) { // [[number, type | name]]
  for (const [i, to] of list) { const o = u(b, 0x60) + i * 16; if (i >= u(b, 0x5c)) throw Error('no picture ' + i);
    if (typeof to === 'number') { b.writeUInt32LE(to, o); b.writeUInt32LE(0, o + 8); b.writeUInt32LE(0, o + 12); continue; }
    const s = Buffer.from('Creature\\' + to + '.blp\0', 'latin1'); b.writeUInt32LE(0, o); b.writeUInt32LE(s.length, o + 8); b.writeUInt32LE(b.length, o + 12); b = Buffer.concat([b, s, Buffer.alloc(16 - s.length % 16)]); }
  return b;
}
const cut = (b, m, a) => { const z = slim(b, { parts: a.parts, ids: MV.humanoid, fallback: MV.fallback, still: a.still }); console.log(m.padEnd(42), (z.b.length / 1e6).toFixed(2), 'MB of', (b.length / 1e6).toFixed(0), z.movements, 'movements,', z.bones, 'bones,', z.triangles, 'triangles'); return z.b; };
// a test for faces of the old model whose corners its plain sister hasn't got
const onlyIn = (old, plain) => { const at = (x, i) => [0, 4, 8].map(k => x.readFloatLE(u(x, 0x48) + i * 48 + k).toFixed(2)).join(), have = new Set(Array.from({ length: u(plain, 0x44) }, (_, i) => at(plain, i))); return t => t.every(i => !have.has(at(old, i))); };
const names = b => [...Array(u(b, 0x5c)).keys()].map(i => { const o = u(b, 0x60) + i * 16; return u(b, o) ? null : b.toString('latin1', u(b, o + 12), u(b, o + 12) + u(b, o + 8)).replace(/\0.*$/s, '').toLowerCase().replace(/\//g, '\\'); });
(async () => {
  for (const [k, [base, old, lim, more]] of Object.entries(R.paint)) { const d = k.slice(0, k.indexOf('\\') + 1); const o = V.get(C(d + old) + '.blp') || H.get(C(d + old) + '.blp'); if (!o) throw Error('no colours for ' + k); save(k + '_zhd', () => recolour(base.startsWith('dm:') ? need(M, base.slice(3) + '.blp', 'paint') : need(H, d + base + '.blp', 'paint'), o, lim, more)); }
  for (const s of R.cannon) save('golemstone\\' + s + '_cannon', () => recolour(need(V, 'golemstone\\' + s + '.blp', 'cannon'), need(H, 'golemstone\\' + s + '.blp', 'cannon')));
  { const f = put('hdfix\\ashbringer.blp', ''); if (f) await run(['mpqget', gear, R.sword, f]); }
  for (const [to, from] of Object.entries(R.copy)) put(to + '.blp', fs.readFileSync(need(H, from + '.blp', 'copy')));
  for (const [to, from] of Object.entries(R.skins)) put(to + '.blp', fs.readFileSync(need(M, from + '.blp', 'DMorph skin')));
  const list = fs.readFileSync(path.join(path.dirname(casc), '..', 'listfile', 'community-listfile.csv'), 'latin1'); const id = x => { const m = new RegExp('(?:^|\\n)(\\d+);' + (x.startsWith('item/') ? '' : 'creature/') + x + '\\.blp').exec(list); if (!m) throw Error('no Blizzard file ' + x); return m[1]; };
  const cache = path.join(os.tmpdir(), 'hdskins-retail'); fs.mkdirSync(cache, { recursive: true });
  const blizz = { ...R.retail, 'keeperofthegrove\\keeperofthegrove2_belt': 'keeperofthegrove2/keeperofthegrove2_belt' };
  for (const [to, from] of Object.entries(blizz)) { if (H.has(C(to) + '.blp')) { continue; } const c = path.join(cache, id(from) + '.blp'), f = put(to + '.blp', ''); if (!f) continue; jobs.push(async () => { if (!fs.existsSync(c)) await run(['get', id(from), c]); if (!B.blp(c, 64)) throw Error(from + ' is not a 1.12 picture'); fs.copyFileSync(c, f); }); }
  // Blizzard's own file of a body DMorph converted: its sound cues (footsteps, wing beats, hits), which DMorph leaves out
  const grab = async (n, ext) => { const c = path.join(cache, n + ext); if (!there(c)) await run(['get', String(n), c]); return there(c) ? c : null; };
  const sound = async (b, name) => { const s = name.replace(/_p\d$/, '').replace(/\\/g, '/'), m = new RegExp('(?:^|\\n)(\\d+);creature/' + s + '\\.m2', 'i').exec(list), no = m ? m[1] : R.blizzard[name]; if (!no) throw Error('no Blizzard model ' + name); const f = await grab(no, '.m2'); if (!f) throw Error('Blizzard model ' + name + ' is not installed'); const raw = fs.readFileSync(f), ask = new Set(); cues(b, raw, n => { ask.add(n); return null; });
    const todo = [...ask], got = new Map(); await Promise.all(Array.from({ length: 5 }, async () => { while (todo.length) { const n = todo.shift(), p = await grab(n, '.anim'); if (p) got.set(n, fs.readFileSync(p)); } })); const q = cues(b, raw, n => got.get(n) || null); console.log(name.padEnd(42), q.events, 'sound cues,', q.times, 'times', got.size < ask.size ? `(${ask.size - got.size} movement files not installed)` : ''); return q.b; };
  for (const [n, s] of R.sheets) save(R.sheetName(n), () => { const t = R.sheet(s, B.blp, x => need(V, x + '.blp', 'old skin'), id => need(M, 'retail\\' + id + '.blp', 'sheet')), p = Buffer.from(t.p); for (let z = 0; z < p.length; z += 4) { p[z] = t.p[z + 2]; p[z + 2] = t.p[z]; } return { w: t.w, h: t.h, p }; });
  // old pictures for the models no HD body exists for
  const back = new Set(); for (const [look, o] of Object.entries(R.old)) for (const s of Object.values(o)) back.add(R.oldDir[look] + '\\' + s);
  for (const s of back) put(s + '_srv.blp', fs.readFileSync(need(V, s + '.blp', 'old skin')));
  for (const [m, [which, pic]] of Object.entries(R.shine)) { let b = Buffer.from(fs.readFileSync(H.get(C(m) + '.m2') || need(V, m + '.m2', 'shine'))); const t = names(b); const i = typeof which === 'number' ? which : t.findIndex(x => x !== null && (which ? x.includes(which) : x === '')); if (i < 0 || t[i] === null) throw Error(m + ': no picture ' + which + ' in ' + t); put(m + '.m2', retex(b, [[i, pic]])); }
  const only = process.env.HDSKINS_ONLY && new RegExp(process.env.HDSKINS_ONLY), big = new Map(); // HDSKINS_ONLY=amani_ builds just those bodies again
  for (const [m, a] of Object.entries(R.models)) {
    if (a.use || (only && !only.test(m))) continue; let b;
    const sv = () => fs.readFileSync(need(V, m + '.m2', 'model'));
    if (a.graft) { const old = sv(); let faces; if (a.notIn) { faces = onlyIn(old, fs.readFileSync(need(V, a.notIn + '.m2', 'model'))); } b = graft(fs.readFileSync(need(H, a.graft + '.m2', 'graft')), old, { part: a.part, faces, type: 12, fit: a.fit, mount: a.mount }); }
    else if (a.old) { b = Buffer.from(sv()); const t = names(b), l = []; t.forEach((x, i) => { if (!x || !H.has(x) || !V.has(x)) return; const s = x.replace(/^creature\\/, '').replace(/\.blp$/, ''); if (!made.includes(C(s + '_srv.blp'))) put(s + '_srv.blp', fs.readFileSync(V.get(x))); l.push([i, s + '_srv']); }); if (!l.length) { console.log('nothing to do for', m); delete R.models[m]; continue; } b = retex(b, l); }
    else if (a.slim && big.has(a.from + !!a.types)) b = cut(big.get(a.from + !!a.types), m, a);
    else { const [k, f] = a.from.split(':'); b = Buffer.from(fs.readFileSync(need(k === 'hd' ? H : M, f + '.m2', 'model'))); if (k === 'dm') b = await sound(b, f); if (a.types) b = retex(b, Object.entries(a.types).map(([i, t]) => [+i, t]));
      if (a.slim) { big.set(a.from + !!a.types, b); b = cut(b, m, a); }
      if (k === 'dm') for (const x of names(b)) if (x && M.has(x) && !made.includes(x)) put(x.replace(/^creature\\/, ''), fs.readFileSync(M.get(x))); }
    if (a.skulls) { const s = a.skulls; b = graft(b, fs.readFileSync(need(V, s.model + '.m2', 'skulls')), { part: 0, faces: onlyIn(fs.readFileSync(need(V, s.model + '.m2', 'skulls')), fs.readFileSync(need(V, s.notIn + '.m2', 'skulls'))), type: 12, fit: s.fit }); b = retex(b, [[u(b, 0x5c) - 1, s.picture]]); }
    // a hat and a cane: each piece moves with the bone it is nearest to
    if (a.hat) { const old = fs.readFileSync(need(V, m + '.m2', 'hat')), z = i => old.readFloatLE(u(old, 0x48) + i * 48 + 8); for (const [lo, hi] of a.hat.pieces) b = graft(b, old, { part: a.hat.part, type: 12, faces: t => t.every(i => z(i) >= lo && z(i) < hi) }); }
    if (a.moves) { const q = moves(b, fs.readFileSync(need(V, m + '.m2', 'movements')), a.moves); b = q.b; console.log(m, 'got the old movements', q.added.join(', ')); }
    put(m + '_zhd.m2', b);
  }
  const todo = jobs.slice(); await Promise.all(Array.from({ length: 6 }, async () => { while (todo.length) await todo.shift()(); }));
  for (const f of made) if (!fs.statSync(path.join(out, ...f.split('\\'))).size) throw Error(f + ' is empty');
  const own = new Set(made); for (const f of made) if (!/\.m2$/.test(f) && (H.has(f) || (V.has(f) && !M.has(f)))) console.log('NOTE: same name as an existing picture:', f);
  for (const f of made.filter(x => x.endsWith('.m2'))) for (const t of names(fs.readFileSync(path.join(out, ...f.split('\\'))))) if (t && t.startsWith('creature\\') && !own.has(t) && !H.has(t) && !V.has(t)) console.log('NOTE:', f, 'wants', t);
  console.log(made.length, 'files,', made.filter(x => x.endsWith('.m2')).length, 'models');
})().catch(e => { console.error(e.message); process.exit(1); });
