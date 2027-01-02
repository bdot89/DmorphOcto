// bun tools/hdrefs.js [folder ...]   (default: the game's Data and _Packs\hdswitch\ready)
// Writes the list "Check my packs" compares with (size and SHA-256 of every HD pack file of this release) into both
// addons: hdswitch-addon/HDSwitch/PackRefs.lua and HdPackRefs.lua (the same file). Run it again whenever a pack changes.
// What was read before is remembered by size and date in _Packs\hdswitch\sha256.json. Only reads the packs.
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const ROOT = "C:/Games/OctoWoW/", KEEP = ROOT + "_Packs/hdswitch/sha256.json";
const folders = process.argv.length > 2 ? process.argv.slice(2) : [ROOT + "Data", ROOT + "_Packs/hdswitch/ready"];
// Packs of the first HD Switch release that aren't in our set (yet): still known, so nobody is told theirs are wrong.
const OTHERS = {
	F: [["", 55948859, "6d63eee2f45794580be33b007d598abf8ae1acca4660eef5f98984db03a67cbd"]],
	O: [["", 9315256, "6f1f88d688247c1221af478a38651ffd6df8d66c4493ec82824e632f3ac64278"]],
	W: [["", 10503433, "8a6d643851ce5fc0f4fc6526e34bd9596b6be21862a1cd6c8faf44a83012508a"]],
	X: [["", 51658668, "c5b106ac8ef62e0c2f010cb19393a438f46a1cee5b70a5354973c4e3fda95fb6"]],
	Y: [["", 50219767, "03df0aef824fc71c9d9bd7196f90d906807f5d59a738fae0550111f368f55b82"]],
	// Ultra HD: its own T takes the place of the standard one
	T: [["ultra", 499342621, "f18553b0e1318b3d3e58c52c24f839bd43a39f86d2798a312256e6c066ece05d"]],
	U: [["", 1662548731, "b768b829d6042dae6928fd95c41704907fe2ce4c952b54b9e8350b37c0537215"]],
	V: [["", 15515, "7408cb6f7cbe76e755737c97cdcacc28b6be6fb153ec2ddf95f7bd4a187d061f"]],
};
const known = fs.existsSync(KEEP) ? JSON.parse(fs.readFileSync(KEEP, "utf8")) : {};
const sha = async (file) => {
	const st = fs.statSync(file), stamp = st.size + ":" + Math.round(st.mtimeMs);
	for (const k in known) if (known[k].stamp === stamp && path.basename(k) === path.basename(file)) {
		const was = known[k];
		delete known[k]; // the pack may lie somewhere else by now
		known[file] = was;
		return was.sha;
	}
	const h = new Bun.CryptoHasher("sha256");
	for await (const piece of fs.createReadStream(file, { highWaterMark: 4 << 20 })) h.update(piece);
	known[file] = { stamp, sha: h.digest("hex") };
	return known[file].sha;
};
const packs = {}, last = {};
// a pack in a later folder is the newer one (ready: built, not in the game yet)
for (const dir of folders) for (const name of fs.readdirSync(dir)) last[name.toLowerCase()] = dir;
for (const dir of folders) for (const name of fs.readdirSync(dir)) {
	if (last[name.toLowerCase()] !== dir) continue;
	const m = /^patch-(hd|z-zhd)-([a-z])(2?)\.mpq$/i.exec(name);
	if (!m) continue;
	const late = m[1].toLowerCase() === "z-zhd", letter = m[2].toUpperCase(), kind = m[3] ? (late ? "z2" : "2") : "";
	const file = path.join(dir, name).replace(/\\/g, "/"), row = [kind, fs.statSync(file).size, await sha(file)];
	const list = packs[letter] = packs[letter] || [], same = list.find((r) => r[0] === kind);
	if (!same) list.push(row);
	else if (same[2] !== row[2]) throw Error(name + " is there twice, with different content");
}
for (const letter in OTHERS) packs[letter] = (packs[letter] || []).concat(OTHERS[letter]);
fs.writeFileSync(KEEP, JSON.stringify(known, null, 1));
const date = new Date(), months = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ");
let out = `-- Written by tools/hdrefs.js: every HD pack file of this release, for "Check my packs" (HdCore.lua). Don't edit.
-- letter = { { kind, size, SHA-256 }, ... }; kind "" = the pack, "2" = our repairs, "z2" = merged with DMorph's tables
-- (only next to DMorph's packs), "ultra" = Ultra HD's own version of it.
HdSwitchPackRefs = {
	release = "${date.getDate()} ${months[date.getMonth()]} ${date.getFullYear()}",
	packs = {
`;
for (const letter of Object.keys(packs).sort()) {
	out += `\t\t${letter} = {\n`;
	for (const r of packs[letter].sort((a, b) => a[0] < b[0] ? -1 : 1)) out += `\t\t\t{ "${r[0]}", ${r[1]}, "${r[2]}" },\n`;
	out += "\t\t},\n";
}
out += "\t},\n}\n";
const here = path.join(import.meta.dir, "..");
fs.writeFileSync(path.join(here, "hdswitch-addon/HDSwitch/PackRefs.lua"), out);
fs.writeFileSync(path.join(here, "HdPackRefs.lua"), out);
console.log(Object.keys(packs).sort().join("") + ", " + Object.values(packs).flat().length + " files");
