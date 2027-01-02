// hdbake: NPC pictures the HD pack lacks or has in the wrong outfit, painted on the HD body with the HD clothes.
//   bun hdbake.js <list.json [id,...]> <part> <parts> <out folder> <tables A2 dir> <tables G2 dir> <casc.exe> <folders, first wins...>
const fs = require('fs'), path = require('path'), { spawnSync } = require('child_process'); const [list, part, parts, out, a2, g2, casc, ...dirs] = process.argv.slice(2);
const B = require('./hdblp.js'), read = B.blp || B.read; const { paint } = require('./hdskin.js')({ dirs, charSections: a2 + '/CharSections.dbc', itemDisplay: g2 + '/ItemDisplayInfo.dbc', read: f => read(Buffer.isBuffer(f) ? f : fs.readFileSync(f)) });
const b = fs.readFileSync(a2 + '/CreatureDisplayInfoExtra.dbc'), n = b.readUInt32LE(4), rows = new Map(); for (let i = 0; i < n; i++) { const r = []; for (let k = 0; k < 19; k++) r.push(b.readUInt32LE(20 + i * 76 + k * 4)); rows.set(r[0], r); }
fs.mkdirSync(out, { recursive: true }); const ids = JSON.parse(fs.readFileSync(list)); const notes = {};
ids.forEach((id, i) => { if (i % +parts !== +part) return; const r = rows.get(id), f = path.join(out, `zhd_${id}.blp`); if (fs.existsSync(f)) return; const p = paint([...r.slice(1, 8), 0, 0, ...r.slice(10, 18)]); if (p.bad) { notes[id] = p.notes; return; } if (p.notes.length) notes[id] = p.notes;
  const raw = Buffer.alloc(512 * 512 * 4); for (let q = 0; q < 512 * 512; q++) { raw[q * 4] = Math.round(p.out[q * 3 + 2]); raw[q * 4 + 1] = Math.round(p.out[q * 3 + 1]); raw[q * 4 + 2] = Math.round(p.out[q * 3]); raw[q * 4 + 3] = 255; } fs.writeFileSync(f + '.raw', raw); spawnSync(casc, ['rawblp', f + '.raw', '512', '512', f]); fs.unlinkSync(f + '.raw'); });
if (Object.keys(notes).length) console.log(JSON.stringify(notes));
