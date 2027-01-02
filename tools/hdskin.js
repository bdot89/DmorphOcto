// hdskin: paints a character's skin the way the game does (body, underwear, face, beard, scalp, clothes), as RGB 512x512.
//   const paint = require('./hdskin')({ dirs: [folders, first wins], tables: folder with CharSections + ItemDisplayInfo });
//   paint([race, sex, skin, face, hair style, hair colour, facial hair, 0,0, shirt, chest, belt, legs, boots, wrist, gloves, tabard])
const fs = require('fs'), path = require('path');
const R = { au: [0, 0, 128, 64], al: [0, 64, 128, 64], ha: [0, 128, 128, 32], fu: [0, 160, 128, 32], fl: [0, 192, 128, 64], tu: [128, 0, 128, 64], tl: [128, 64, 128, 32], lu: [128, 96, 128, 64], ll: [128, 160, 128, 64], fo: [128, 224, 128, 32] };
const PARTS = [['ArmUpperTexture', 'au', 14], ['ArmLowerTexture', 'al', 15], ['HandTexture', 'ha', 16], ['TorsoUpperTexture', 'tu', 17], ['TorsoLowerTexture', 'tl', 18], ['LegUpperTexture', 'lu', 19], ['LegLowerTexture', 'll', 20], ['FootTexture', 'fo', 21]];
function table(f, text) { const b = fs.readFileSync(f), n = b.readUInt32LE(4), F = b.readUInt32LE(8), W = b.readUInt32LE(12), st = 20 + n * W, rows = []; for (let i = 0; i < n; i++) { const r = []; for (let k = 0; k < F; k++) { const v = b.readUInt32LE(20 + i * W + k * 4); if (!text.includes(k)) { r.push(v); continue; } let e = st + v; while (b[e]) e++; r.push(b.toString('latin1', st + v, e)); } rows.push(r); } return rows; }
module.exports = ({ dirs, charSections, itemDisplay, read, S = 512 }) => {
  const sec = new Map(); for (const r of table(charSections, [6, 7, 8])) { const k = [r[1], r[2], r[3], r[4], r[5]].join(); if (!sec.has(k)) sec.set(k, r); }
  const item = itemDisplay ? new Map(table(itemDisplay, [1, 2, 3, 4, 5, 14, 15, 16, 17, 18, 19, 20, 21]).map(r => [r[0], r])) : new Map();
  const index = dirs.map(d => { const m = new Map(); (function w(p, r) { for (const e of fs.readdirSync(p, { withFileTypes: true })) { const q = r ? r + '\\' + e.name.toLowerCase() : e.name.toLowerCase(); e.isDirectory() ? w(path.join(p, e.name), q) : m.set(q, path.join(p, e.name)); } })(d, ''); return m; });
  const cache = new Map(); const pic = n => { n = n.toLowerCase(); if (!cache.has(n)) { const f = index.map(m => m.get(n)).find(Boolean); if (cache.size > 800) cache.clear(); cache.set(n, f ? read(f) : null); } return cache.get(n); };
  function paint(x, order) {
    const out = new Float32Array(S * S * 3), k = S / 256, notes = [];
    const put = (name, rect) => { if (!name) return; const t = pic(name); if (!t) { notes.push(name); return; } const [X, Y, W, H] = rect.map(v => v * k);
      const P = t.p, TW = t.w, TH = t.h, n = Math.max(1, Math.round(TW / W)); let r, g, b, al; // box when smaller, smooth when larger
      const add = (px, py, w) => { px = px < 0 ? 0 : px >= TW ? TW - 1 : px; py = py < 0 ? 0 : py >= TH ? TH - 1 : py; const i = (py * TW + px) * 4, k = P[i + 3] / 255 * w; r += P[i] * k; g += P[i + 1] * k; b += P[i + 2] * k; al += k; };
      for (let y = 0; y < H; y++) for (let q = 0; q < W; q++) { const o = ((Y + y) * S + X + q) * 3; r = g = b = al = 0;
        if (TW === W && TH === H) { const i = (y * TW + q) * 4; al = P[i + 3] / 255; r = P[i] * al; g = P[i + 1] * al; b = P[i + 2] * al; }
        else if (n > 1) { const x0 = Math.floor(q * TW / W), y0 = Math.floor(y * TH / H); for (let j = 0; j < n; j++) for (let i = 0; i < n; i++) add(x0 + i, y0 + j, 1 / n / n); }
        else { const fx = (q + .5) * TW / W - .5, fy = (y + .5) * TH / H - .5, x0 = Math.floor(fx), y0 = Math.floor(fy), u = fx - x0, v = fy - y0; add(x0, y0, (1 - u) * (1 - v)); add(x0 + 1, y0, u * (1 - v)); add(x0, y0 + 1, (1 - u) * v); add(x0 + 1, y0 + 1, u * v); }
        out[o] = out[o] * (1 - al) + r; out[o + 1] = out[o + 1] * (1 - al) + g; out[o + 2] = out[o + 2] * (1 - al) + b; } };
    const [race, sex, skin, face, style, hc, beard] = x, row = (s, v, c) => sec.get([race, sex, s, v, c].join());
    const body = row(0, 0, skin); if (!body) return { out, notes: ['no body row'], bad: true }; put(body[6], [0, 0, 256, 256]);
    const it = { shirt: item.get(x[9]), chest: item.get(x[10]), belt: item.get(x[11]), legs: item.get(x[12]), boots: item.get(x[13]), wrist: item.get(x[14]), gloves: item.get(x[15]), tabard: item.get(x[16]) };
    const u = row(4, 0, skin); if (u) { put(u[6], R.lu); put(u[7], R.tu); }
    const f = row(1, face, skin); if (f) { put(f[6], R.fl); put(f[7], R.fu); }
    const b = row(2, beard, hc); if (b) { put(b[6], R.fl); put(b[7], R.fu); }
    const h = row(3, style, hc); if (h) { put(h[7], R.fl); put(h[8], R.fu); }
    for (const slot of order || ['shirt', 'legs', 'boots', 'wrist', 'chest', 'gloves', 'belt', 'tabard']) { const d = it[slot]; if (!d) continue; for (const [dir, reg, c] of PARTS) { if (!d[c]) continue; const base = 'item\\texturecomponents\\' + dir + '\\' + d[c]; const n = [sex ? '_f' : '_m', '_u'].map(s => base + s + '.blp').find(n => pic(n)); if (n) put(n, R[reg]); else notes.push(base); } }
    return { out, notes };
  }
  return { paint, pic, sec, R };
};
