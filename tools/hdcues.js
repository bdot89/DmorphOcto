// hdcues: gives a body converted for DMorph its sound cues back (footsteps, wing beats, swings, hits, the fall when it dies,
// where spells start). DMorph's conversion leaves them out, a morph doesn't need them; a creature in the world is silent
// without. They come from Blizzard's own file of the same body, with its own times.
//   cues(v256 Buffer, Blizzard's .m2 Buffer, id => Buffer | null of an .anim file) -> { b, events, times }
// Retail event, 36 bytes: id, data, bone, position, interp u16, global i16, times M2Array<M2Array<u32>> (per sequence, from 0).
// 1.12 event, 44 bytes: the same 24, interp, global, ranges (one per sequence + 1, end not included), times on the one
// timeline. A missing range makes 1.12 read past the event (crash #132 at 007195E7), so every sequence gets one.
exports.cues = (b, raw, getAnim) => {
  const u = o => b.readUInt32LE(o), nS = u(0x1c), oS = u(0x20), nB = u(0x34), oB = u(0x38);
  if (u(4) !== 256) throw Error('not a 1.12 model'); if (u(0x114)) throw Error('has cues already');
  let md = -1; const files = new Map(); let skel = false;
  for (let p = 0; p + 8 <= raw.length;) { const tag = raw.toString('latin1', p, p + 4), sz = raw.readUInt32LE(p + 4); if (tag === 'MD21') md = p + 8; if (tag === 'SKID') skel = true; if (tag === 'AFID') for (let i = 0; i < sz / 8; i++) files.set(raw.readUInt16LE(p + 8 + i * 8) + '.' + raw.readUInt16LE(p + 10 + i * 8), raw.readUInt32LE(p + 12 + i * 8)); p += 8 + sz; }
  if (md < 0 || skel) throw Error('unknown Blizzard model'); const U = o => raw.readUInt32LE(md + o), H = o => raw.readUInt16LE(md + o);
  if (U(0x1c) !== nS || U(0x2c) !== nB) throw Error(`another body: ${U(0x1c)}/${nS} sequences, ${U(0x2c)}/${nB} bones`);
  for (let i = 0; i < nB; i++) for (let k = 0; k < 12; k += 4) if (Math.abs(raw.readFloatLE(md + U(0x30) + i * 88 + 76 + k) - b.readFloatLE(oB + i * 108 + 96 + k)) > 1e-3) throw Error('bone ' + i + ' sits elsewhere');
  const src = [], keys = new Map(); // a sequence flagged 0x40 plays another one
  for (let i = 0; i < nS; i++) { const o = U(0x20) + i * 64; if (H(o) !== b.readUInt16LE(oS + i * 68) || H(o + 2) !== b.readUInt16LE(oS + i * 68 + 2)) throw Error('sequence ' + i + ' is another one'); let s = i; for (let n = 0; n < 20 && U(U(0x20) + s * 64 + 12) & 0x40; n++) { const z = H(U(0x20) + s * 64 + 62); if (z === s || z >= nS) break; s = z; } src.push(s); }
  const data = i => { const o = U(0x20) + i * 64; if (U(o + 12) & 0x60) return [raw, md]; if (!keys.has(i)) { const id = files.get(H(o) + '.' + H(o + 2)); let f = id ? getAnim(id) : null, at = 0; if (f) for (let p = 0; p + 8 <= f.length;) { const t = f.toString('latin1', p, p + 4), sz = f.readUInt32LE(p + 4); if (!/^AF(M2|SA|SB)$/.test(t) || p + 8 + sz > f.length) break; if (t === 'AFM2') at = p + 8; p += 8 + sz; } keys.set(i, f ? [f, at] : null); } return keys.get(i); };
  const out = [b]; let len = b.length; const add = x => { const pad = (16 - len % 16) % 16; out.push(Buffer.alloc(pad), x); const at = len + pad; len = at + x.length; return at; };
  const nE = U(0x100), oE = U(0x104), ev = Buffer.alloc(nE * 44); let total = 0;
  for (let e = 0; e < nE; e++) {
    const at = oE + e * 36, q = e * 44; raw.copy(ev, q, md + at, md + at + 24); const bone = U(at + 8); if (bone >= nB) throw Error('cue on a missing bone');
    // Blizzard often writes 0,0,0 = at the bone itself; 1.12 wants the place in the model
    if ([12, 16, 20].reduce((s, k) => s + Math.abs(ev.readFloatLE(q + k)), 0) < 1e-4) b.copy(ev, q + 12, oB + bone * 108 + 96, oB + bone * 108 + 108);
    const gs = raw.readInt16LE(md + at + 26), nt = U(at + 28), ot = U(at + 32), times = [], R = []; ev.writeInt16LE(gs, q + 26);
    const list = (i, shift, last) => { const d = gs >= 0 ? [raw, md] : data(i); if (!d) return; const n = U(ot + i * 8), o = d[1] + U(ot + i * 8 + 4); if (!n || n > 999 || o + n * 4 > d[0].length) return; for (let k = 0; k < n; k++) { const t = d[0].readUInt32LE(o + k * 4); if (t <= last) times.push(t + shift); } };
    if (gs >= 0) { if (nt) list(0, 0, 1e9); } else { for (let i = 0; i < nS; i++) { const a = times.length, o = oS + i * 68; if (src[i] === i && i < nt) list(i, u(o + 4), u(o + 8) - u(o + 4)); R.push([a, times.length]); } src.forEach((s, i) => { if (s !== i) R[i] = R[s]; }); R.push([0, 0]); }
    const rb = Buffer.alloc(R.length * 8), tb = Buffer.alloc(times.length * 4); R.forEach((r, i) => { rb.writeUInt32LE(r[0], i * 8); rb.writeUInt32LE(r[1], i * 8 + 4); }); times.forEach((t, i) => tb.writeUInt32LE(t, i * 4)); total += times.length;
    ev.writeUInt32LE(R.length, q + 28); if (R.length) ev.writeUInt32LE(add(rb), q + 32); ev.writeUInt32LE(times.length, q + 36); if (times.length) ev.writeUInt32LE(add(tb), q + 40);
  }
  const head = Buffer.from(b); if (nE) { const at = add(ev); head.writeUInt32LE(nE, 0x114); head.writeUInt32LE(at, 0x118); } out[0] = head;
  return { b: Buffer.concat(out), events: nE, times: total };
};
