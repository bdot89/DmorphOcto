// m2body: reads a 1.12 (v256) character model: points, parts, skeleton, and poses it (row vectors: p * M, like the game).
const fs = require('fs');
const mul = (A, B) => { const o = new Float64Array(12); for (let r = 0; r < 4; r++) for (let c = 0; c < 3; c++) o[r * 3 + c] = A[r * 3] * B[c] + A[r * 3 + 1] * B[3 + c] + A[r * 3 + 2] * B[6 + c] + (r === 3 ? B[9 + c] : 0); return o; };
const ID = () => new Float64Array([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]);
const app = (M, p) => [0, 1, 2].map(c => p[0] * M[c] + p[1] * M[3 + c] + p[2] * M[6 + c] + M[9 + c]);
function load(f) {
  const b = Buffer.isBuffer(f) ? f : fs.readFileSync(f), u = o => b.readUInt32LE(o), fl = o => b.readFloatLE(o), nb = u(0x34), ob = u(0x38), vw = u(0x50);
  const bones = []; for (let i = 0; i < nb; i++) { const o = ob + i * 108; const tr = q => ({ it: b.readUInt16LE(q), gs: b.readInt16LE(q + 2), nr: u(q + 4), or: u(q + 8), nt: u(q + 12), ot: u(q + 16), nk: u(q + 20), ok: u(q + 24) }); bones.push({ key: b.readInt32LE(o), flags: u(o + 4), parent: b.readInt16LE(o + 8), T: tr(o + 12), R: tr(o + 40), S: tr(o + 68), piv: [fl(o + 96), fl(o + 100), fl(o + 104)] }); }
  const seqs = []; for (let i = 0; i < u(0x1c); i++) { const o = u(0x20) + i * 68; seqs.push({ id: b.readUInt16LE(o), sub: b.readUInt16LE(o + 2), a: u(o + 4), b: u(o + 8) }); }
  const ov = u(0x48), lut = u(vw + 4), parts = []; for (let s = 0; s < u(vw + 24); s++) { const q = u(vw + 28) + s * 32; parts.push({ id: b.readUInt16LE(q), vs: b.readUInt16LE(q + 4), vn: b.readUInt16LE(q + 6), is: b.readUInt16LE(q + 8), in: b.readUInt16LE(q + 10), pal: b.readUInt16LE(q + 14) }); }
  const vert = i => { const p = ov + i * 48; return { p: [fl(p), fl(p + 4), fl(p + 8)], w: [b[p + 12], b[p + 13], b[p + 14], b[p + 15]].map(v => v / 255), bi: [b[p + 16], b[p + 17], b[p + 18], b[p + 19]], n: [fl(p + 20), fl(p + 24), fl(p + 28)], uv: [fl(p + 32), fl(p + 36)] }; };
  const look = u(vw + 12), look2 = u(0x90); // a point's bones go through the view's own list (the game draws with that), then the model's bone list
  const partVerts = s => { const o = []; for (let i = s.vs; i < s.vs + s.vn; i++) { const v = vert(b.readUInt16LE(lut + i * 2)), pr = u(vw + 20) + i * 4; v.b = [0, 1, 2, 3].map(k => b.readUInt16LE(look2 + (s.pal + b[pr + k]) * 2)); o.push(v); } return o; };
  const at = {}; for (let i = 0; i < u(0x104); i++) { const o = u(0x108) + i * 48; at[u(o)] = { bone: b.readUInt16LE(o + 4), p: [fl(o + 8), fl(o + 12), fl(o + 16)] }; }
  return { b, bones, seqs, parts, partVerts, at, tri: (s, i) => b.readUInt16LE(u(vw + 12) + i * 2) };
}
function value(m, t, time, seq, size, def) {
  if (!t.nk) return def; const b = m.b; let lo = 0, hi = t.nt - 1; if (t.gs < 0 && t.nr) { const k = m.seqs.indexOf(seq); if (k >= 0 && k < t.nr) { lo = b.readUInt32LE(t.or + k * 8); hi = b.readUInt32LE(t.or + k * 8 + 4); } } else time = 0;
  hi = Math.min(hi, t.nk - 1); const key = i => { const o = []; for (let k = 0; k < size; k++) o.push(b.readFloatLE(t.ok + (i * size + k) * 4)); return o; }; if (hi <= lo) return key(Math.min(lo, t.nk - 1));
  let i = lo; while (i < hi && b.readUInt32LE(t.ot + (i + 1) * 4) <= time) i++; if (i >= hi) return key(hi); const t0 = b.readUInt32LE(t.ot + i * 4), t1 = b.readUInt32LE(t.ot + i * 4 + 4), f = t.it && t1 > t0 ? Math.min(1, Math.max(0, (time - t0) / (t1 - t0))) : 0, A = key(i), B = key(i + 1);
  if (size === 4) { let d = 0; for (let k = 0; k < 4; k++) d += A[k] * B[k]; const s = d < 0 ? -1 : 1, o = A.map((v, k) => v * (1 - f) + s * B[k] * f), l = Math.hypot(...o) || 1; return o.map(v => v / l); } return A.map((v, k) => v * (1 - f) + B[k] * f);
}
function pose(m, seq, time) { const M = []; m.bones.forEach((n, i) => { const T = value(m, n.T, time, seq, 3, [0, 0, 0]), q = value(m, n.R, time, seq, 4, [0, 0, 0, 1]), S = value(m, n.S, time, seq, 3, [1, 1, 1]), [x, y, z, w] = q, p = n.piv;
  const R = [1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y), 2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x), 2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)]; const L = new Float64Array(12); for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) L[r * 3 + c] = S[r] * R[r * 3 + c];
  for (let c = 0; c < 3; c++) L[9 + c] = T[c] + p[c] - (p[0] * L[c] + p[1] * L[3 + c] + p[2] * L[6 + c]); M.push(n.parent >= 0 && n.parent < i ? mul(L, M[n.parent]) : L); }); return M; }
module.exports = { load, pose, mul, app, ID };
