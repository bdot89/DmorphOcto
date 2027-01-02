// hdmoves: copies movements from an old 1.12 model onto a newer body of the same creature that lacks them (the baby murlocs'
// dance). Both must share one rest pose: then a new bone simply follows the old bone that moves the same spot of the skin.
//   moves(new Buffer, old Buffer, [animation ids]) -> { b, added, map }
const V = require('./m2body.js');
const inv = m => { const [a, b, c, d, e, f, g, h, i] = m, D = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g); const r = [(e * i - f * h) / D, (c * h - b * i) / D, (b * f - c * e) / D, (f * g - d * i) / D, (a * i - c * g) / D, (c * d - a * f) / D, (d * h - e * g) / D, (b * g - a * h) / D, (a * e - b * d) / D]; return new Float64Array([...r, ...[0, 1, 2].map(k => -(m[9] * r[k] + m[10] * r[3 + k] + m[11] * r[6 + k]))]); };
const quat = m => { const t = m[0] + m[4] + m[8]; let q; if (t > 0) { const s = Math.sqrt(t + 1) * 2; q = [(m[5] - m[7]) / s, (m[6] - m[2]) / s, (m[1] - m[3]) / s, s / 4]; } else if (m[0] > m[4] && m[0] > m[8]) { const s = Math.sqrt(1 + m[0] - m[4] - m[8]) * 2; q = [s / 4, (m[1] + m[3]) / s, (m[2] + m[6]) / s, (m[5] - m[7]) / s]; } else if (m[4] > m[8]) { const s = Math.sqrt(1 + m[4] - m[0] - m[8]) * 2; q = [(m[1] + m[3]) / s, s / 4, (m[5] + m[7]) / s, (m[6] - m[2]) / s]; } else { const s = Math.sqrt(1 + m[8] - m[0] - m[4]) * 2; q = [(m[2] + m[6]) / s, (m[5] + m[7]) / s, s / 4, (m[1] - m[3]) / s]; } const l = Math.hypot(...q); return q.map(v => v / l); };
exports.moves = (nb, ob, ids, step = 33) => {
  const N = V.load(nb), O = V.load(ob), u = o => nb.readUInt32LE(o), nS = u(0x1c), nB = N.bones.length; if (ids.some(i => N.seqs.some(s => s.id === i))) throw Error('has that movement already');
  // which old bone moves the skin a new bone moves
  const pts = m => { const s = new Map(); for (const p of m.parts) for (const v of m.partVerts(p)) s.set(v.p.map(x => x.toFixed(4)).join() + v.b.join(), v); return [...s.values()]; };
  const op = pts(O), vote = N.bones.map(() => new Map());
  for (const v of pts(N)) { let best = 1e9, w; for (const o of op) { const d = (o.p[0] - v.p[0]) ** 2 + (o.p[1] - v.p[1]) ** 2 + (o.p[2] - v.p[2]) ** 2; if (d < best) best = d, w = o; } v.b.forEach((i, k) => { if (v.w[k] < .05) return; w.b.forEach((j, n) => { if (w.w[n]) vote[i].set(j, (vote[i].get(j) || 0) + v.w[k] * w.w[n]); }); }); }
  const map = vote.map((m, i) => { const L = [...m.entries()]; if (!L.length) return -1; const top = Math.max(...L.map(x => x[1])); return L.filter(x => x[1] > top * .6).sort((a, b) => Math.hypot(...O.bones[a[0]].piv.map((x, k) => x - N.bones[i].piv[k])) - Math.hypot(...O.bones[b[0]].piv.map((x, k) => x - N.bones[i].piv[k])))[0][0]; });
  // hands, head, chest: the same numbered points on both
  for (const [id, a] of Object.entries(N.at)) if (O.at[id] && map[a.bone] < 0) map[a.bone] = O.at[id].bone;
  const seqs = O.seqs.filter(s => ids.includes(s.id)); if (!seqs.length) throw Error('the old model has no such movement');
  let end = 0; for (const s of N.seqs) end = Math.max(end, s.b); const stand = N.seqs.find(s => s.id === 0), plan = []; for (const s of seqs) { const a = Math.ceil((end + 1000) / 1000) * 1000; plan.push({ s, a, b: end = a + s.b - s.a }); }
  const near = (i) => { let p = N.bones[i].parent; while (p >= 0 && map[p] < 0) p = N.bones[p].parent; return p < 0 ? -1 : map[p]; };
  const keys = N.bones.map(() => ({ t: [], T: [], R: [], S: [], r: [] })); const hold = N.bones.map((_, i) => i), rest = V.pose(N, stand, stand.a), loc = N.bones.map((n, i) => n.parent >= 0 ? V.mul(rest[i], inv(rest[n.parent])) : rest[i]);
  for (const p of plan) { const from = keys[0].t.length; const T = []; for (let t = 0; t < p.b - p.a; t += step) T.push(t); T.push(p.b - p.a);
    for (const t of T) { const P = V.pose(O, p.s, p.s.a + t), W = []; N.bones.forEach((n, i) => {
      const par = n.parent >= 0 ? W[n.parent] : V.ID(); let L; // a bone its parent's old bone covers too (a finger, an eyelid) keeps how it is when standing
      if (map[i] >= 0 && map[i] !== near(i)) L = V.mul(P[map[i]], inv(par)); else L = loc[i];
      W.push(V.mul(L, par)); const k = keys[i], q = quat(L.map((v, z) => z < 9 ? v / Math.hypot(L[(z / 3 | 0) * 3], L[(z / 3 | 0) * 3 + 1], L[(z / 3 | 0) * 3 + 2]) : v)), last = k.R[k.R.length - 1]; if (last && last.reduce((s, x, c) => s + x * q[c], 0) < 0) q.forEach((x, c) => q[c] = -x);
      k.t.push(p.a + t); k.R.push(q); k.S.push([0, 1, 2].map(r => Math.hypot(L[r * 3], L[r * 3 + 1], L[r * 3 + 2]))); k.T.push(V.app(L, n.piv).map((x, c) => x - n.piv[c])); }); }
    for (const k of keys) k.r.push([from, k.t.length - 1]); }
  const out = []; let len = nb.length; const head = Buffer.from(nb); out.push(head); const add = x => { const pad = (16 - len % 16) % 16; out.push(Buffer.alloc(pad), x); const at = len + pad; len = at + x.length; return at; };
  const U32 = a => { const x = Buffer.alloc(a.length * 4); a.forEach((v, i) => x.writeUInt32LE(v, i * 4)); return x; }, F32 = a => { const x = Buffer.alloc(a.length * 4); a.forEach((v, i) => x.writeFloatLE(v, i * 4)); return x; };
  // a track's header: interp, global, ranges, times, keys
  const extend = (o, size, k, own, flat) => { // own = the new keys; none = hold the key it has
    const gs = nb.readInt16LE(o + 2), nr = u(o + 4), nt = u(o + 12), nk = u(o + 20); if (gs >= 0) return; const moving = own && own.some(v => v.some((x, c) => Math.abs(x - flat[c]) > 1e-4));
    if (!nr && !moving && nk <= 1) { if (nk === 1 && own) { const was = [...Array(size)].map((_, c) => nb.readFloatLE(u(o + 24) + c * 4)); if (own.every(v => v.every((x, c) => Math.abs(x - was[c]) < 2e-3 ))) return; } else return; }
    const R = []; for (let i = 0; i < nS; i++) R.push(nr ? [u(u(o + 8) + i * 8), u(u(o + 8) + i * 8 + 4)] : [0, 0]); let T = [...Array(nt)].map((_, i) => u(u(o + 16) + i * 4)), K = [...Array(nk * size)].map((_, i) => nb.readFloatLE(u(o + 24) + i * 4));
    if (!nr) { if (!nk) K = flat.slice(); else K = K.slice(0, size); T = [0]; } const b0 = T.length; if (own) { T = T.concat(k.t); K = K.concat(own.flat()); } for (const r of k.r) R.push(own ? [b0 + r[0], b0 + r[1]] : [0, 0]); R.push(nr > nS ? [u(u(o + 8) + nS * 8), u(u(o + 8) + nS * 8 + 4)] : [0, 0]);
    head.writeUInt16LE(Math.max(1, nb.readUInt16LE(o)), o); head.writeUInt32LE(R.length, o + 4); head.writeUInt32LE(add(U32(R.flat())), o + 8); head.writeUInt32LE(T.length, o + 12); head.writeUInt32LE(add(U32(T)), o + 16); head.writeUInt32LE(K.length / size, o + 20); head.writeUInt32LE(add(F32(K)), o + 24); };
  N.bones.forEach((_, i) => { const o = u(0x38) + i * 108, k = keys[i]; extend(o + 12, 3, k, k.T, [0, 0, 0]); extend(o + 40, 4, k, k.R, [0, 0, 0, 1]); extend(o + 68, 3, k, k.S, [1, 1, 1]); });
  for (const [no, size, tr] of [[0x54, 56, [0, 28]], [0x64, 28, [0]], [0x74, 84, [0, 28, 56]], [0x11c, 212, null], [0x134, 220, null], [0x13c, 504, null]]) for (let i = 0; i < u(no); i++) { if (!tr) throw Error('lights, ribbons and particles are not handled'); for (const t of tr) { const o = u(no + 4) + i * size + t; if (nb.readInt16LE(o + 2) < 0 && u(o + 4)) throw Error('a colour that changes per movement is not handled'); } }
  for (let i = 0; i < u(0x124); i++) for (const [t, size] of [[16, 9], [56, 9], [96, 3]]) { const o = u(0x128) + i * 124 + t; if (nb.readInt16LE(o + 2) < 0 && u(o + 4)) throw Error('a camera that moves per movement is not handled'); }
  // cues: the old model's own in these movements
  for (let i = 0; i < u(0x114); i++) { const o = u(0x118) + i * 44, id = nb.toString('latin1', o, o + 4); if (nb.readInt16LE(o + 26) >= 0) continue; const nr = u(o + 28), R = [...Array(nS)].map((_, s) => s < nr ? [u(u(o + 32) + s * 8), u(u(o + 32) + s * 8 + 4)] : [0, 0]), T = [...Array(u(o + 36))].map((_, k) => u(u(o + 40) + k * 4));
    let oe = -1; for (let k = 0; k < ob.readUInt32LE(0x114); k++) { const q = ob.readUInt32LE(0x118) + k * 44; if (ob.toString('latin1', q, q + 4) === id) { oe = q; break; } }
    for (const p of plan) { const a = T.length; if (oe >= 0) for (let k = 0; k < ob.readUInt32LE(oe + 36); k++) { const t = ob.readUInt32LE(ob.readUInt32LE(oe + 40) + k * 4); if (t >= p.s.a && t <= p.s.b) T.push(t - p.s.a + p.a); } R.push([a, T.length]); } R.push([0, 0]);
    head.writeUInt32LE(R.length, o + 28); head.writeUInt32LE(add(U32(R.flat())), o + 32); head.writeUInt32LE(T.length, o + 36); if (T.length) head.writeUInt32LE(add(U32(T)), o + 40); }
  // the list of movements, and where the game looks an animation up
  const sb = Buffer.alloc((nS + plan.length) * 68); nb.copy(sb, 0, u(0x20), u(0x20) + nS * 68); const os = V => ob.readUInt32LE(0x20) + O.seqs.indexOf(V) * 68;
  plan.forEach((p, i) => { const q = (nS + i) * 68, same = plan.filter(x => x.s.id === p.s.id), at = same.indexOf(p); ob.copy(sb, q, os(p.s), os(p.s) + 68); sb.writeUInt16LE(at, q + 2); sb.writeUInt32LE(p.a, q + 4); sb.writeUInt32LE(p.b, q + 8); sb.writeInt16LE(at + 1 < same.length ? nS + plan.indexOf(same[at + 1]) : -1, q + 64); sb.writeUInt16LE(nS + i, q + 66); });
  head.writeUInt32LE(nS + plan.length, 0x1c); head.writeUInt32LE(add(sb), 0x20);
  const top = Math.max(...ids) + 1, look = [...Array(Math.max(top, u(0x24)))].map((_, i) => i < u(0x24) ? nb.readInt16LE(u(0x28) + i * 2) : -1); for (const i of ids) look[i] = nS + plan.findIndex(p => p.s.id === i); const lb = Buffer.alloc(look.length * 2); look.forEach((v, i) => lb.writeInt16LE(v, i * 2)); head.writeUInt32LE(look.length, 0x24); head.writeUInt32LE(add(lb), 0x28);
  for (const i of ids) { if (i >= u(0x2c)) throw Error('no place for the movement in the lookup'); head.writeUInt16LE(i, u(0x30) + i * 4); head.writeUInt16LE(0, u(0x30) + i * 4 + 2); }
  return { b: Buffer.concat(out), added: plan.map(p => p.s.id), map };
};
