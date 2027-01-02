// Opens the packs of a Data folder the way the game does and checks that every model and picture its tables name is there.
//   bun tools/hdverify.js <Data folder> <work folder> [dmorph|hd|plain] [letters of HD packs to leave out]
// dmorph: Archives.txt is there, every patch-*.mpq opens. hd: only HDSwitch.txt: patch-X.mpq and patch-hd-* (ArchiveFound in
// DmorphHelper.c). plain: neither, patch-X.mpq only = the game as the server ships it; its own gaps are not ours. Only reads the packs.
const fs = require("fs"), path = require("path"), { spawn, spawnSync } = require("child_process"), dbc = require("./dbcr.js"), { clothing } = require("./hdnames.js");
const C = process.env.CASC || require("os").homedir() + "/tools/wowport/bin/casc.exe", [data, work, setup = "dmorph", off = ""] = process.argv.slice(2);
if (!work) throw Error("bun tools/hdverify.js <Data folder> <work folder> [dmorph|hd|plain] [letters off]");
fs.mkdirSync(work + "/lists", { recursive: true });
const opens = f => !/^patch-/i.test(f) || setup === "dmorph" || f.length === 11 || (setup === "hd" && /^patch-hd-/i.test(f));
const letter = f => /^patch-(?:hd|Z-zhd)-([A-Z])2?\.mpq$/i.exec(f)?.[1].toUpperCase();
const rank = f => { const n = f.toLowerCase(); return !/^patch/.test(n) ? "0" + n : n === "patch.mpq" ? "1" : "2" + n; }; // A to Z, a later one wins
const packs = fs.readdirSync(data).filter(f => /\.mpq$/i.test(f) && opens(f) && !(letter(f) && off.toUpperCase().includes(letter(f)))).sort((a, b) => rank(a) < rank(b) ? -1 : 1);
const list = f => new Promise((ok, no) => { const p = path.join(data, f), st = fs.statSync(p), at = `${work}/lists/${f}.${st.size}.${Math.round(st.mtimeMs)}.txt`; if (fs.existsSync(at)) return ok(fs.readFileSync(at, "latin1"));
	const parts = [], c = spawn(C, ["mpqls", p]); c.stdout.on("data", d => parts.push(d)); c.on("close", code => { const s = Buffer.concat(parts).toString("latin1"); if (!s) return no(Error("no list: " + f)); fs.writeFileSync(at, s, "latin1"); ok(s); }); });
const lists = []; { let next = 0; await Promise.all(Array.from({ length: 6 }, async () => { while (next < packs.length) { const i = next++; lists[i] = await list(packs[i]); } })); }
const win = new Map(); packs.forEach((f, i) => { for (const l of lists[i].split(/\r?\n/)) { const n = l.split("\t")[0].toLowerCase(); if (n) win.set(n, f); } });
const has = n => win.has(n.toLowerCase().replace(/\//g, "\\")), dir = `${work}/${setup}${off ? "_no" + off : ""}`; fs.mkdirSync(dir, { recursive: true });
const tab = (t, text) => { const f = win.get("dbfilesclient\\" + t.toLowerCase() + ".dbc"), o = `${dir}/${t}.dbc`; spawnSync(C, ["mpqget", path.join(data, f), `DBFilesClient\\${t}.dbc`, o]); return [dbc(o, text).rows, f]; };
const before = fs.existsSync(work + "/plain/bad.json") && setup !== "plain" ? JSON.parse(fs.readFileSync(work + "/plain/bad.json", "utf8")) : null, all = {}; let worse = 0;
const say = (what, from, total, bad) => { bad = [...new Set(bad)]; all[what] = bad; const old = new Set(before?.[what] || []), now = bad.filter(x => !old.has(x)); worse += now.length; console.log(`${what.padEnd(18)} ${from.padEnd(24)} ${String(total).padStart(6)} checked, ${bad.length} missing` + (before ? `, ${now.length} the plain game doesn't miss: ${now.slice(0, 8).join(" | ")}` : "")); };
console.log(`== ${setup}${off ? " without " + off : ""}: ${packs.length} archives, ${win.size} files, last: ${packs.slice(-3).join(" ")}`);
{ const [x, a] = tab("CharSections", [6, 7, 8]), seen = new Map(); for (const q of x) for (const i of [6, 7, 8]) if (q[i]) seen.set(q[i].toLowerCase(), q[1]); say("skins", a, seen.size, [...seen].filter(([n]) => !has(n)).map(([n, r]) => "race " + r + " " + n)); }
{ const [d, a] = tab("CreatureDisplayInfo", [6, 7, 8]), [m, ma] = tab("CreatureModelData", [2]), [e, ea] = tab("CreatureDisplayInfoExtra", [18]), M = new Map(m.map(x => [x[0], x])), E = new Map(e.map(x => [x[0], x])), bm = [], bt = [], be = [];
	for (const q of d) { const k = M.get(q[1]); if (!k) { bm.push(q[0] + " model " + q[1]); continue; } const f = k[2].replace(/\.md[xl]$/i, ".m2"), at = f.slice(0, f.lastIndexOf("\\") + 1); if (!has(f)) bm.push(q[0] + " " + f.toLowerCase());
		for (const i of [6, 7, 8]) if (q[i] && !has(at + q[i] + ".blp")) bt.push(q[0] + " " + (at + q[i]).toLowerCase());
		if (q[3]) { const z = E.get(q[3]); if (!z) be.push(q[0] + " no extra " + q[3]); else if (z[18] && !has("textures\\bakednpctextures\\" + z[18])) be.push(q[3] + " " + z[18].toLowerCase()); } }
	say("creature models", ma, d.length, bm); say("creature pictures", a, d.length, bt); say("NPC pictures", ea, e.length, be); }
{ const [x, a] = tab("SpellVisualEffectName", [1, 2]), bad = []; for (const q of x) if (q[2] && !has(q[2].replace(/\.md[xl]$/i, ".m2"))) bad.push(q[0] + " " + q[2].toLowerCase()); say("spell effects", a, x.length, bad); }
{ const [x, a] = tab("SoundEntries", [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 23]), bad = []; for (const q of x) for (let i = 3; i < 13; i++) if (q[i] && !has((q[23] ? q[23] + "\\" : "") + q[i])) bad.push(q[0] + " " + (q[23] + "\\" + q[i]).toLowerCase()); say("sounds", a, x.length, bad); }
{ const [x, a] = tab("ItemDisplayInfo", [5, 14, 15, 16, 17, 18, 19, 20, 21]), bad = [], worn = []; for (const q of x) { if (q[5] && !has("interface\\icons\\" + q[5] + ".blp")) bad.push(q[0] + " " + q[5].toLowerCase()); for (let k = 14; k < 22; k++) if (q[k] && !clothing(k, q[k]).some(has)) worn.push(q[0] + " " + q[k].toLowerCase()); } say("item icons", a, x.length, bad); say("clothing", a, x.length, worn); }
fs.writeFileSync(dir + "/bad.json", JSON.stringify(all)); console.log(before ? worse + " things missing that the plain game has" : "(the plain game)");
