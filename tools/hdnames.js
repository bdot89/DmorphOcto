// Names in HD's tables that point at no file (2 Jan 2027, found with hdverify.js): a sound that is silent now and then, an item without icon.
//   require('./hdnames.js').sounds(rows, has, serverRows) / .icons(...)   rows: Map id -> row with its texts (hdtables.js, hdchars.js)
//   bun tools/hdnames.js <game Data> <pack.mpq> <out.mpq> [folder]        the same on a finished pack; the folder's files go in too
//                                                                          (_Packs/hdswitch/extra/G2 into patch-hd-G2, extra/C2 into patch-hd-C2)
// A sound: the right spelling when that file is there (05ogg, .wav for .ogg, two names run together), else the name goes and the others move up with
// how often each is played; nothing left = the server's own row, or as it was when the server has none. An icon or a picture of a piece of clothing: the server's.
const spell = n => [n.replace(/([^.])(ogg|wav)$/i, "$1.$2"), n.replace(/\.wav$/i, ".ogg"), n.replace(/\.ogg$/i, ".wav"), n.replace(/_NPC_(\d\d\.ogg)$/i, "_NPC0$1"), n.replace(/^(FX_Spell_Energy_Electrical_Cast_)\1(Large_\d+\.ogg)Med_\d+\.ogg$/i, "$1$2")];
function sounds(rows, has, server) {
  const log = [];
  for (const [id, r] of rows) {
    const at = (r[23] ? r[23] + "\\" : "").toLowerCase(), there = n => has((at + n).toLowerCase()), s = server.get(id); if (s && s.slice(3, 13).join().toLowerCase() === r.slice(3, 13).join().toLowerCase()) continue; // the server's own gaps stay
    const names = []; let bad = 0, known = 0; for (let k = 3; k < 13; k++) { if (!r[k]) continue; if (there(r[k])) { names.push([r[k], r[k + 10]]); known++; continue; } const n = spell(r[k]).find(x => x !== r[k] && there(x)); bad++; if (n && !names.some(x => x[0].toLowerCase() === n.toLowerCase())) names.push([n, r[k + 10]]); }
    if (!bad || !(known || names.length || s)) { if (bad) log.push(id + " " + r[2] + ": no file at all, and the server has none: left"); continue; }
    if (!names.length) { rows.set(id, s.slice()); log.push(id + " " + r[2] + ": the server's own sound"); continue; }
    const q = r.slice(); for (let k = 0; k < 10; k++) { q[3 + k] = names[k] ? names[k][0] : ""; q[13 + k] = names[k] ? names[k][1] : 0; } rows.set(id, q); log.push(id + " " + r[2] + ": " + names.length + " of " + (known + bad) + " names, " + bad + " repaired or taken out");
  }
  return log;
}
const PART = ["ArmUpper", "ArmLower", "Hand", "TorsoUpper", "TorsoLower", "LegUpper", "LegLower", "Foot"]; // columns 14 to 21
const clothing = (k, n) => ["_U", "_M", "_F"].map(x => `item\\texturecomponents\\${PART[k - 14]}texture\\${n}${x}.blp`.toLowerCase());
function icons(rows, has, server) {
  const log = [];
  for (const [id, r] of rows) {
    const s = server.get(id); if (!s) continue; let q = null;
    for (const k of [5, 14, 15, 16, 17, 18, 19, 20, 21]) {
      if (!r[k] || r[k] === s[k] || !s[k]) continue; const files = n => k === 5 ? ["interface\\icons\\" + n.toLowerCase() + ".blp"] : clothing(k, n);
      if (files(r[k]).some(has) || !files(s[k]).some(has)) continue; q = q || r.slice(); q[k] = s[k]; log.push(`${id}: ${k === 5 ? "icon" : PART[k - 14]} ${r[k]} -> ${s[k]}`);
    }
    if (q) rows.set(id, q);
  }
  return log;
}
module.exports = { sounds, icons, clothing };
if (require.main === module) {
  const fs = require("fs"), path = require("path"), os = require("os"), { spawnSync } = require("child_process"), C = process.env.CASC || require("os").homedir() + "/tools/wowport/bin/casc.exe", [data, pack, out, extra] = process.argv.slice(2), tmp = fs.mkdtempSync(path.join(os.tmpdir(), "hdn"));
  const T = { SoundEntries: [[2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 23], sounds], ItemDisplayInfo: [[1, 2, 3, 4, 5, 14, 15, 16, 17, 18, 19, 20, 21], icons] };
  const ls = p => spawnSync(C, ["mpqls", p], { encoding: "latin1", maxBuffer: 1 << 28 }).stdout.split(/\r?\n/).map(l => l.split("\t")[0].toLowerCase());
  const files = new Set(), want = /^(sound|interface\\icons|item\\texturecomponents)\\/; for (const f of fs.readdirSync(data).filter(f => /\.mpq$/i.test(f) && !/^patch-Z-octo/i.test(f))) for (const n of ls(path.join(data, f))) if (want.test(n)) files.add(n); for (const n of ls(pack)) files.add(n);
  const get = (arc, t, f) => { spawnSync(C, ["mpqget", arc, "DBFilesClient\\" + t + ".dbc", f]); return fs.existsSync(f) ? fs.readFileSync(f) : null; };
  const read = (b, text) => { const n = b.readUInt32LE(4), F = b.readUInt32LE(8), st = 20 + n * F * 4, m = new Map(); for (let i = 0; i < n; i++) { const r = []; for (let k = 0; k < F; k++) { const v = b.readUInt32LE(20 + (i * F + k) * 4); if (!text.includes(k)) { r.push(v); continue; } if (st + v >= b.length || (v && b[st + v - 1])) throw Error(`row ${r[0]} column ${k} is not text`); let e = st + v; while (b[e]) e++; r.push(b.toString("latin1", st + v, e)); } m.set(r[0], r); } if (m.size !== n) throw Error("an id twice"); return { m, F }; };
  const write = ({ m, F }, text) => { const ids = [...m.keys()], at = new Map([["", 0]]), parts = [Buffer.from([0])]; let len = 1; const b = Buffer.alloc(20 + ids.length * F * 4); ids.forEach((id, i) => m.get(id).forEach((v, k) => { if (typeof v === "string") { if (!at.has(v)) { at.set(v, len); const s = Buffer.from(v + "\0", "latin1"); parts.push(s); len += s.length; } v = at.get(v); } b.writeUInt32LE(v, 20 + (i * F + k) * 4); })); b.write("WDBC", 0, "latin1"); [ids.length, F, F * 4, len].forEach((v, i) => b.writeUInt32LE(v, 4 + i * 4)); return Buffer.concat([b, ...parts]); };
  let n = 0; for (const t in T) { const b = get(pack, t, path.join(tmp, t)); if (!b) continue; const [text, fix] = T[t], srv = ["patch-5.mpq", "patch-4.mpq", "patch-3.mpq"].map(a => get(path.join(data, a), t, path.join(tmp, a + t))).find(Boolean), a = read(b, text), was = new Map([...a.m].map(([k, r]) => [k, JSON.stringify(r)])), log = fix(a.m, x => files.has(x), read(srv, text).m); console.log(t + ":\n  " + log.join("\n  "));
    fs.mkdirSync(path.join(tmp, "add/DBFilesClient"), { recursive: true }); const o = write(a, text); fs.writeFileSync(path.join(tmp, "add/DBFilesClient", t + ".dbc"), o); const again = read(o, text).m; let other = 0; for (const [k, r] of again) if (JSON.stringify(r) !== was.get(k)) other++; if (again.size !== was.size) throw Error("rows lost"); console.log("  " + other + " of " + was.size + " rows changed"); n++; }
  if (extra) fs.cpSync(extra, path.join(tmp, "add"), { recursive: true }); else if (!n) throw Error("neither table is in " + pack); let r = spawnSync(C, ["mkmpq", path.join(tmp, "add.mpq"), path.join(tmp, "add")], { encoding: "utf8" }); r = spawnSync(C, ["mpqadd", pack, path.join(tmp, "add.mpq"), out], { encoding: "utf8" }); console.log(r.stdout.trim().split("\n").pop(), r.stderr); fs.rmSync(tmp, { recursive: true });
}
