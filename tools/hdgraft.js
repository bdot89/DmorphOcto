// hdgraft: puts one part of an old 1.12 model (a saddle, a hat) onto the HD model of the same animal, so a look keeps
// its extra AND gets the HD body. The new corners move with the HD corner nearest to them. Both files are v256 M2.
// graft(hdBuffer, oldBuffer, {part: n | faces: f=>bool, type: 12, fit: p=>p, mount: true}) -> Buffer
const fs = require('fs');
const rd = b => ({ u: o => b.readUInt32LE(o), h: o => b.readUInt16LE(o), F: o => b.readFloatLE(o) });
exports.graft = (hd, old, { part, faces, type, fit = p => p, mount }) => {
  const A = rd(hd), O = rd(old); if (A.u(4) !== 256 || O.u(4) !== 256) throw Error('not a 1.12 model');
  let out = Buffer.from(hd); const add = x => { const pad = (16 - out.length % 16) % 16; const at = out.length + pad; out = Buffer.concat([out, Buffer.alloc(pad), x]); return at; };
  const list = (b, no, size) => b.subarray(b.readUInt32LE(no + 4), b.readUInt32LE(no + 4) + b.readUInt32LE(no) * size);
  const grow = (no, size, extra) => { const n = out.readUInt32LE(no); const at = add(Buffer.concat([list(out, no, size), extra])); out.writeUInt32LE(n + extra.length / size, no); out.writeUInt32LE(at, no + 4); return n; };
  // the old part's faces (most detailed view)
  const v = O.u(0x50), s = O.u(v + 28) + part * 32, map = new Map(), tri = [];
  const corner = k => O.h(O.u(v + 4) + O.h(O.u(v + 12) + k * 2) * 2);
  for (let k = O.h(s + 8); k < O.h(s + 8) + O.h(s + 10); k += 3) { const t = [corner(k), corner(k + 1), corner(k + 2)]; if (faces && !faces(t)) continue; for (const i of t) { if (!map.has(i)) map.set(i, map.size); tri.push(map.get(i)); } }
  if (!tri.length) throw Error('nothing to graft');
  const nv = A.u(0x44), V = A.u(0x48), P = new Float32Array(nv * 3); for (let i = 0; i < nv; i++) for (let d = 0; d < 3; d++) P[i * 3 + d] = A.F(V + i * 48 + d * 4);
  const near = p => { let best = 1e18, at = 0; for (let i = 0; i < nv; i++) { const d = (P[i * 3] - p[0]) ** 2 + (P[i * 3 + 1] - p[1]) ** 2 + (P[i * 3 + 2] - p[2]) ** 2; if (d < best) best = d, at = i; } return at; };
  const vb = Buffer.alloc(map.size * 48);
  // one stiff piece: every corner follows the HD corners under the part's middle, or a hat would bend with the neck
  let mid = [0, 0, 0]; for (const i of map.keys()) { const p = fit([0, 4, 8].map(d => O.F(O.u(0x48) + i * 48 + d))); mid = mid.map((m, d) => m + p[d] / map.size); }
  const root = V + near(mid) * 48;
  for (const [i, j] of map) { const q = O.u(0x48) + i * 48; old.copy(vb, j * 48, q, q + 48); const p = fit([0, 4, 8].map(d => O.F(q + d))); p.forEach((x, d) => vb.writeFloatLE(x, j * 48 + d * 4)); const w = type === 12 && mount ? V + near(p) * 48 : root; hd.copy(vb, j * 48 + 12, w + 12, w + 20); }
  const first = grow(0x44, 48, vb);
  const bones = [...new Set([...map.values()].flatMap(j => [0, 1, 2, 3].filter(k => vb[j * 48 + 12 + k]).map(k => vb[j * 48 + 16 + k])))];
  const bl = Buffer.alloc(bones.length * 2); bones.forEach((x, i) => bl.writeUInt16LE(x, i * 2)); const bone0 = grow(0x8c, 2, bl);
  const tx = Buffer.alloc(16); tx.writeUInt32LE(type, 0); tx.writeUInt32LE(3, 4); const nt = grow(0x5c, 16, tx); const tl = Buffer.alloc(2); tl.writeUInt16LE(nt); const texAt = grow(0x94, 2, tl);
  const rf = Buffer.from([4, 0, 1, 0]); const ren = grow(0x84, 4, rf); // both sides seen, cut-out edges
  const nView = out.readUInt32LE(0x4c);
  for (let w = 0; w < nView; w++) { const x = out.readUInt32LE(0x50) + w * 44;
    const ix = Buffer.alloc(map.size * 2), pr = Buffer.alloc(map.size * 4), tb = Buffer.alloc(tri.length * 2), sb = Buffer.alloc(32), ba = Buffer.alloc(24);
    for (const j of map.values()) { ix.writeUInt16LE(first + j, j * 2); for (let k = 0; k < 4; k++) pr[j * 4 + k] = vb[j * 48 + 12 + k] ? bones.indexOf(vb[j * 48 + 16 + k]) : 0; }
    const g = (no, size, e) => { const n = out.readUInt32LE(x + no), o = out.readUInt32LE(x + no + 4); const at = add(Buffer.concat([out.subarray(o, o + n * size), e])); out.writeUInt32LE(n + e.length / size, x + no); out.writeUInt32LE(at, x + no + 4); return n; };
    const i0 = g(0, 2, ix); tri.forEach((t, k) => tb.writeUInt16LE(i0 + t, k * 2)); const t0 = g(8, 2, tb); g(16, 4, pr); if (i0 + map.size > 65535 || t0 + tri.length > 65535) throw Error('too many corners');
    sb.writeUInt16LE(i0, 4); sb.writeUInt16LE(map.size, 6); sb.writeUInt16LE(t0, 8); sb.writeUInt16LE(tri.length, 10); sb.writeUInt16LE(bones.length, 12); sb.writeUInt16LE(bone0, 14); sb.writeUInt16LE(4, 16); sb.writeUInt16LE(bones[0], 18); mid.forEach((m, d) => sb.writeFloatLE(m, 20 + d * 4));
    const sub = g(24, 32, sb); const b0 = out.readUInt32LE(x + 36); out.copy(ba, 0, b0, b0 + 24); // like the body's own first layer
    ba[0] = 16; ba[1] = 0; ba.writeUInt16LE(0, 2); ba.writeUInt16LE(sub, 4); ba.writeUInt16LE(sub, 6); ba.writeInt16LE(-1, 8); ba.writeUInt16LE(ren, 10); ba.writeUInt16LE(0, 12); ba.writeUInt16LE(1, 14); ba.writeUInt16LE(texAt, 16);
    g(32, 24, ba); out.writeUInt32LE(Math.max(out.readUInt32LE(x + 40), bones.length), x + 40);
  }
  if (mount) { // where the rider sits (attachment 0), if the HD model has no such point
    const has = (b, id) => { const n = b.readUInt32LE(0x104), o = b.readUInt32LE(0x108); for (let i = 0; i < n; i++) if (b.readUInt32LE(o + i * 48) === id) return o + i * 48; };
    const from = has(old, 0); if (from && !has(out, 0)) { const e = Buffer.alloc(48); const p = fit([8, 12, 16].map(d => old.readFloatLE(from + d))); const w = V + near(p) * 48; e.writeUInt32LE(hd[w + 16], 4); p.forEach((x, d) => e.writeFloatLE(x, 8 + d * 4)); const t = has(out, out.readUInt32LE(out.readUInt32LE(0x108))); out.copy(e, 20, t + 20, t + 48);
      const at = grow(0x104, 48, e); const lo = out.readUInt32LE(0x110); if (!out.readUInt32LE(0x10c)) throw Error('no attachment lookup'); out.writeUInt16LE(at, lo); }
  }
  return out;
};
