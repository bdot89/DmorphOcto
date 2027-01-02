// hdslim: a small 1.12 model out of a big converted one (2 Jan 2027: DMorph's forest troll is 49 MB, every outfit in one file
// and 376 movements). slim(v256 Buffer, { parts: [submesh numbers], ids: movement ids, variants: most per id, still: leave out the
// shine layers whose picture slides })
// -> Buffer with only those pieces, those movements, the bones they need, and keys only where a straight line would be wrong.
// Everything is written anew, so nothing of the old file is left behind. test: bun tools/hdslimtest.js
const thin = new WeakMap(); // per big model: thinned keys, so six outfits cost one pass
function slim(b, { parts, ids, variants = 4, tolT = 0.0015, tolR = 0.0035, tolS = 0.002, fallback, still }) {
  const u = o => b.readUInt32LE(o), h = o => b.readUInt16LE(o), s16 = o => b.readInt16LE(o), f = o => b.readFloatLE(o);
  if (u(4) !== 256) throw Error('not a 1.12 model');
  for (const [o, n] of [[0x54, 'colours'], [0x6c, 'flipbooks'], [still ? 0x6c : 0x74, 'moving pictures'], [0x11c, 'lights'], [0x134, 'ribbons'], [0x13c, 'particles']]) if (u(o)) throw Error('has ' + n + ', not handled');
  const nS = u(0x1c), oS = u(0x20), nB = u(0x34), oB = u(0x38), v = u(0x50), want = new Set(ids);
  // movements: kept in their order, at most <variants> of each
  const many = {}, keep = []; for (let i = 0; i < nS; i++) { const id = h(oS + i * 68); if (want.has(id) && (many[id] = (many[id] || 0) + 1) <= variants) keep.push(i); }
  const seqOf = new Map(keep.map((s, i) => [s, i])); let clock = 0; const start = keep.map(s => { const a = clock + 33; clock = a + u(oS + s * 68 + 8) - u(oS + s * 68 + 4); return a; });
  // pieces, corners, bones
  const sub = parts.map(s => u(v + 28) + s * 32), corner = new Map(), views = [], look = u(0x90);
  for (const q of sub) for (let i = h(q + 4); i < h(q + 4) + h(q + 6); i++) { const x = h(u(v + 4) + i * 2); if (!corner.has(x)) corner.set(x, corner.size); views.push([i, x]); }
  const need = new Set(), from = (i, n, o, at) => { for (let k = 0; k < n; k++) { const x = at(o, k); if (x >= 0 && x < nB) need.add(x); } };
  for (const x of corner.keys()) { const o = u(0x48) + x * 48; for (let k = 0; k < 4; k++) if (b[o + 12 + k]) need.add(b[o + 16 + k]); }
  from(0, u(0x104), u(0x108), (o, k) => u(o + k * 48 + 4)); from(0, u(0x114), u(0x118), (o, k) => u(o + k * 44 + 8)); from(0, u(0x3c), u(0x40), (o, k) => s16(o + k * 2));
  for (const x of [...need]) for (let p = s16(oB + x * 108 + 8); p >= 0 && !need.has(p); p = s16(oB + p * 108 + 8)) need.add(p);
  const bones = [...need].sort((a, c) => a - c), boneOf = new Map(bones.map((x, i) => [x, i])), nb = x => { if (!boneOf.has(x)) throw Error('bone ' + x + ' is gone'); return boneOf.get(x); };
  // the new file
  const out = [Buffer.alloc(0x144)], head = out[0]; let len = 0x144; b.copy(head, 0, 0, 0x144);
  const add = x => { const pad = (16 - len % 16) % 16; out.push(Buffer.alloc(pad), x); const at = len + pad; len = at + x.length; return at; };
  const put = (no, n, x) => { head.writeUInt32LE(n, no); head.writeUInt32LE(n ? add(x) : 0, no + 4); };
  const same = (no, size) => { const n = u(no); put(no, n, b.subarray(u(no + 4), u(no + 4) + n * size)); };
  const u16 = a => { const x = Buffer.alloc(a.length * 2); a.forEach((y, i) => x.writeUInt16LE(y & 0xffff, i * 2)); return x; }, u32 = a => { const x = Buffer.alloc(a.length * 4); a.forEach((y, i) => x.writeUInt32LE(y, i * 4)); return x; };
  same(0x08, 1); same(0x14, 4);
  const sq = Buffer.alloc(keep.length * 68); keep.forEach((s, i) => { const o = oS + s * 68, q = i * 68; b.copy(sq, q, o, o + 68); sq.writeUInt32LE(start[i], q + 4); sq.writeUInt32LE(start[i] + u(o + 8) - u(o + 4), q + 8); });
  { const byId = {}; keep.forEach((s, i) => (byId[h(oS + s * 68)] ??= []).push(i)); for (const l of Object.values(byId)) { // the variants of a movement follow each other; their chances must add up again
      let sum = l.reduce((n, i) => n + sq.readUInt16LE(i * 68 + 20), 0); l.forEach((i, k) => { const q = i * 68; sq.writeUInt16LE(k, q + 2); sq.writeInt16LE(k + 1 < l.length ? l[k + 1] : -1, q + 64); sq.writeUInt16LE(i, q + 66); if (sum) sq.writeUInt16LE(Math.floor(sq.readUInt16LE(q + 20) * 32767 / sum), q + 20); });
      if (sum) { const q = l[0] * 68; sq.writeUInt16LE(sq.readUInt16LE(q + 20) + 32767 - l.reduce((n, i) => n + sq.readUInt16LE(i * 68 + 20), 0), q + 20); } } }
  put(0x1c, keep.length, sq);
  const first = new Map(); keep.forEach((s, i) => { const id = h(oS + s * 68); if (!first.has(id)) first.set(id, i); }); const top = Math.max(...first.keys()) + 1;
  // 0x24 finds a movement by its id, straight (Blizzard's later files are filled so too)
  put(0x24, top, u16(Array.from({ length: top }, (_, id) => first.has(id) ? first.get(id) : -1)));
  { const n = u(0x2c), o = u(0x30), e = Buffer.alloc(n * 4); for (let id = 0; id < n; id++) { let t = h(o + id * 4), g = h(o + id * 4 + 2); if (first.has(id)) { t = id; g = 0; } else if (!first.has(t)) { let k = id, c = 0; while (!first.has(k) && c++ < 20) k = fallback.get(k) ?? 0; t = first.has(k) ? k : 0; g = 0; } e.writeUInt16LE(t, id * 4); e.writeUInt16LE(g, id * 4 + 2); } put(0x2c, n, e); }
  // bones: keys only where the line between two others would be off
  if (!thin.has(b)) thin.set(b, new Map()); const memo = thin.get(b);
  const keys = (t, size, tol) => { // per kept movement: [[time from its start, key bytes]]
    const list = []; const nt = u(t + 12), ot = u(t + 16), ok = u(t + 24), lin = h(t);
    for (const s of keep) { const id = t + ':' + s; let r = memo.get(id); if (!r) { const a = u(oS + s * 68 + 4), lo = u(u(t + 8) + s * 8), hi = Math.min(u(u(t + 8) + s * 8 + 4), nt - 1), K = []; for (let k = lo; k <= hi; k++) { const o = ok + k * size * 4, x = []; for (let c = 0; c < size; c++) x.push(f(o + c * 4)); K.push([u(ot + k * 4) - a, x, o]); }
        if (!K.length) throw Error('a movement without keys'); if (size === 4) for (let k = 1; k < K.length; k++) { if (K[k][1].reduce((n, y, c) => n + y * K[k - 1][1][c], 0) < 0) K[k][1] = K[k][1].map(y => -y); }
        const off = (A, C, X) => { const w = C[0] > A[0] ? (X[0] - A[0]) / (C[0] - A[0]) : 0, y = A[1].map((p, c) => p + (C[1][c] - p) * w); if (size === 3) return Math.hypot(...y.map((p, c) => p - X[1][c])); const l = Math.hypot(...y) || 1, d = Math.abs(y.reduce((n, p, c) => n + p * X[1][c], 0) / l); return 2 * Math.acos(Math.min(1, d)); };
        const use = new Set([0, K.length - 1]), todo = [[0, K.length - 1]]; if (!lin) for (let k = 1; k < K.length; k++) use.add(k); else while (todo.length) { const [x, y] = todo.pop(); let w = 0, at = -1; for (let k = x + 1; k < y; k++) { const e = off(K[x], K[y], K[k]); if (e > w) w = e, at = k; } if (w > tol) { use.add(at); todo.push([x, at], [at, y]); } }
        r = [...use].sort((x, y) => x - y).map(k => K[k]); if (r.length === 2 && off(r[0], [r[0][0] + 1, r[0][1]], r[1]) < tol / 4) r = [r[0]]; memo.set(id, r); }
      list.push(r); }
    return list; };
  const bb = Buffer.alloc(bones.length * 108), rest = { 12: [0, 0, 0], 40: [0, 0, 0, 1], 68: [1, 1, 1] };
  const writeTrack = (at, t, size, tol, def) => { if (!u(t + 20)) return; if (s16(t + 2) >= 0) { // on a clock of its own: kept as it is
      const n = u(t + 4), m = u(t + 12), k = u(t + 20); [[4, n, b.subarray(u(t + 8), u(t + 8) + n * 8)], [12, m, b.subarray(u(t + 16), u(t + 16) + m * 4)], [20, k, b.subarray(u(t + 24), u(t + 24) + k * size * 4)]].forEach(([o, c, x]) => { bb.writeUInt32LE(c, at + o); bb.writeUInt32LE(c ? add(x) : 0, at + o + 4); }); b.copy(bb, at, t, t + 4); return; }
    const L = keys(t, size, tol); if (L.every(r => r.every(k => k[1].every((x, c) => Math.abs(Math.abs(x) - Math.abs(def[c])) < 1e-5 && (size === 4 || x * def[c] >= 0))))) return;
    const T = [], R = [], V = []; L.forEach((r, i) => { R.push(T.length, T.length + r.length - 1); for (const k of r) { T.push(start[i] + k[0]); V.push(...k[1]); } }); R.push(0, 0); const vb = Buffer.alloc(V.length * 4); V.forEach((x, i) => vb.writeFloatLE(x, i * 4));
    b.copy(bb, at, t, t + 4); bb.writeUInt32LE(R.length / 2, at + 4); bb.writeUInt32LE(add(u32(R)), at + 8); bb.writeUInt32LE(T.length, at + 12); bb.writeUInt32LE(add(u32(T)), at + 16); bb.writeUInt32LE(T.length, at + 20); bb.writeUInt32LE(add(vb), at + 24); };
  bones.forEach((x, i) => { const o = oB + x * 108, q = i * 108; b.copy(bb, q, o, o + 12); b.copy(bb, q + 96, o + 96, o + 108); const p = s16(o + 8); bb.writeInt16LE(p < 0 ? -1 : nb(p), q + 8); for (const [k, size, tol] of [[12, 3, tolT], [40, 4, tolR], [68, 3, tolS]]) { bb.writeInt16LE(-1, q + k + 2); writeTrack(q + k, o + k, size, tol, rest[k]); } });
  put(0x34, bones.length, bb); put(0x3c, u(0x3c), u16(Array.from({ length: u(0x3c) }, (_, k) => { const x = s16(u(0x40) + k * 2); return x < 0 ? -1 : nb(x); })));
  const vb = Buffer.alloc(corner.size * 48); for (const [x, i] of corner) { const o = u(0x48) + x * 48; b.copy(vb, i * 48, o, o + 48); for (let k = 0; k < 4; k++) vb[i * 48 + 16 + k] = b[o + 12 + k] ? nb(b[o + 16 + k]) : 0; } put(0x44, corner.size, vb);
  // pictures: only those the pieces wear
  const batch = []; for (let k = 0; k < u(v + 32); k++) { const z = u(v + 36) + k * 24, at = parts.indexOf(h(z + 4)); if (at >= 0 && !(still && s16(u(0xb0) + h(z + 22) * 2) >= 0)) batch.push([at, z]); }
  if (still) put(0x74, 0);
  const tex = [], texOf = new Map(), look2 = []; for (const [, z] of batch) for (let k = 0; k < h(z + 14); k++) { const t = h(u(0x98) + (h(z + 16) + k) * 2); if (!texOf.has(t)) { texOf.set(t, tex.length); tex.push(t); } }
  const tb = Buffer.alloc(tex.length * 16); tex.forEach((t, i) => { const o = u(0x60) + t * 16; b.copy(tb, i * 16, o, o + 8); if (!u(o)) { const n = u(o + 8); tb.writeUInt32LE(n, i * 16 + 8); tb.writeUInt32LE(add(Buffer.concat([b.subarray(u(o + 12), u(o + 12) + n), Buffer.alloc(1)])), i * 16 + 12); } }); put(0x5c, tex.length, tb);
  { const n = u(0x64), t = Buffer.alloc(n * 28); for (let i = 0; i < n; i++) { const o = u(0x68) + i * 28; if (u(o + 4) || u(o + 20) !== 1) throw Error('see-through parts that change, not handled'); b.copy(t, i * 28, o, o + 28); t.writeUInt32LE(0, i * 28 + 8); t.writeUInt32LE(add(u32([0])), i * 28 + 16); t.writeUInt32LE(add(b.subarray(u(o + 24), u(o + 24) + 2)), i * 28 + 24); } put(0x64, n, t); }
  { const r = Array(14).fill(-1); tex.forEach((t, i) => { const ty = u(u(0x60) + t * 16); r[ty] = i; }); let n = 14; while (n > 1 && r[n - 1] < 0) n--; put(0x7c, n, u16(r.slice(0, n))); }
  same(0x84, 4); same(0x9c, 2); same(0xa4, 2); if (still) put(0xac, u(0xac), u16(Array(u(0xac)).fill(-1))); else same(0xac, 2);
  // one view: corners, triangles, and a bone list per piece
  const sb = Buffer.alloc(sub.length * 32), tri = [], list = [], prop = Buffer.alloc(views.length * 4); let at = 0, most = 0;
  sub.forEach((q, s) => { b.copy(sb, s * 32, q, q + 32); const a = at, mine = []; for (let i = h(q + 4); i < h(q + 4) + h(q + 6); i++, at++) { const o = u(0x48) + h(u(v + 4) + i * 2) * 48; for (let k = 0; k < 4; k++) if (b[o + 12 + k]) { const x = nb(b[o + 16 + k]); let p = mine.indexOf(x); if (p < 0) p = mine.push(x) - 1; prop[at * 4 + k] = p; } }
    const t0 = tri.length; for (let i = h(q + 8); i < h(q + 8) + h(q + 10); i++) tri.push(h(u(v + 12) + i * 2) - h(q + 4) + a);
    sb.writeUInt16LE(0, s * 32); sb.writeUInt16LE(a, s * 32 + 4); sb.writeUInt16LE(t0, s * 32 + 8); sb.writeUInt16LE(mine.length, s * 32 + 12); sb.writeUInt16LE(list.length, s * 32 + 14); const r = h(q + 18); sb.writeUInt16LE(boneOf.get(r) ?? mine[0], s * 32 + 18); list.push(...mine); most = Math.max(most, mine.length); });
  const zb = Buffer.alloc(batch.length * 24); batch.sort((x, y) => x[0] - y[0]).forEach(([s, z], i) => { const q = i * 24; b.copy(zb, q, z, z + 24); zb.writeUInt16LE(s, q + 4); zb.writeUInt16LE(s, q + 6); zb.writeUInt16LE(look2.length, q + 16); for (let k = 0; k < h(z + 14); k++) look2.push(texOf.get(h(u(0x98) + (h(z + 16) + k) * 2))); });
  put(0x8c, list.length, u16(list)); put(0x94, look2.length, u16(look2));
  if (views.length > 65535 || tri.length > 65535) throw Error('too many corners');
  const vw = Buffer.alloc(44); [[0, views.length, u16(views.map(x => corner.get(x[1])))], [8, tri.length, u16(tri)], [16, views.length, prop], [24, sub.length, sb], [32, batch.length, zb]].forEach(([o, n, x]) => { vw.writeUInt32LE(n, o); vw.writeUInt32LE(add(x), o + 4); }); vw.writeUInt32LE(most, 40); put(0x4c, 1, vw);
  same(0xec, 2); same(0xf4, 12); same(0xfc, 12);
  const one = (x, q, o) => { const n = u(o + 4), m = u(o + 12), k = u(o + 20); if (n || m > 1 || k > 1) throw Error('an attachment that changes, not handled'); x.writeUInt32LE(0, q + 8); x.writeUInt32LE(m ? add(u32([0])) : 0, q + 16); x.writeUInt32LE(k ? add(Buffer.concat([b.subarray(u(o + 24), u(o + 24) + 4)])) : 0, q + 24); };
  { const n = u(0x104), x = Buffer.alloc(n * 48); for (let i = 0; i < n; i++) { const o = u(0x108) + i * 48; b.copy(x, i * 48, o, o + 48); x.writeUInt32LE(nb(u(o + 4)), i * 48 + 4); one(x, i * 48 + 20, o + 20); } put(0x104, n, x); same(0x10c, 2); }
  { const n = u(0x114), x = Buffer.alloc(n * 44); for (let i = 0; i < n; i++) { const o = u(0x118) + i * 44; b.copy(x, i * 44, o, o + 28); x.writeUInt32LE(nb(u(o + 8)), i * 44 + 8); const T = [], R = []; if (s16(o + 26) >= 0) { for (let k = 0; k < u(o + 36); k++) T.push(u(u(o + 40) + k * 4)); for (let k = 0; k < u(o + 28) * 2; k++) R.push(u(u(o + 32) + k * 4)); } else { keep.forEach((s, j) => { const c = T.length, p = u(u(o + 32) + s * 8), q = u(u(o + 32) + s * 8 + 4); for (let k = p; k < q; k++) T.push(u(u(o + 40) + k * 4) - u(oS + s * 68 + 4) + start[j]); R.push(c, T.length); }); R.push(0, 0); }
      x.writeUInt32LE(R.length / 2, i * 44 + 28); x.writeUInt32LE(R.length ? add(u32(R)) : 0, i * 44 + 32); x.writeUInt32LE(T.length, i * 44 + 36); x.writeUInt32LE(T.length ? add(u32(T)) : 0, i * 44 + 40); } put(0x114, n, x); }
  put(0x124, 0); put(0x12c, 0); // the cameras are for the character window
  return { b: Buffer.concat(out), movements: keep.length, seconds: clock / 1000, bones: bones.length, corners: corner.size, triangles: tri.length / 3, keep, parts, map: boneOf };
}
module.exports = { slim };
