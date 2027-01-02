// The HD part of packs.json ("hdswitch"), which the Octo Installer's HD packs tab reads.
//   bun tools/hdmanifest.js <out.json> <HDSwitch.zip>
// Sizes and hashes come from _Packs/hdswitch/sha256.json (tools/hdrefs.js keeps it right). Every file ("key") is on our own storage,
// next to DMorph's packs (user, 2 Jan 2027). Older installers don't know "hdswitch" and pass over it.
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const [out, zip] = process.argv.slice(2);
if (!zip) throw Error("bun tools/hdmanifest.js <out.json> <HDSwitch.zip>");
const KIT = "C:/Games/OctoWoW/_Packs/hdswitch/";
const known = JSON.parse(fs.readFileSync(KIT + "sha256.json", "utf8")), by = {};
for (const k in known) {
  const p = k.replace(/\\/g, "/");
  if (fs.existsSync(p) && String(fs.statSync(p).size) === known[k].stamp.split(":")[0] && /\/(Data|ready)\//i.test(p) && !(/\/ready\//i.test(by[path.basename(p).toLowerCase()]?.path))) by[path.basename(p).toLowerCase()] = { sha: known[k].sha, size: fs.statSync(p).size, path: p };
}
const sha = f => crypto.createHash("sha256").update(fs.readFileSync(f)).digest("hex");
const key = (name, h) => `hd/${h.slice(0, 16).toLowerCase()}/${name}`;
const ours = [];
// kind "" = the pack itself, "2" = our repairs for everybody, "z2" = merged with DMorph's tables
function file(letter, kind) {
  const late = "AGT".includes(letter) && kind === "";
  const name = kind === "z2" ? `patch-Z-zhd-${letter}2.mpq` : `patch-hd-${letter}${kind}.mpq`;
  const f = by[name.toLowerCase()] || (late && by[`patch-z-zhd-${letter.toLowerCase()}.mpq`]);
  if (!f) throw Error(name + ": no hash, run tools/hdrefs.js first");
  const r = { name, size: f.size, sha256: f.sha.toUpperCase() };
  if (late) r.withDmorph = `patch-Z-zhd-${letter}.mpq`; // the name it has next to DMorph's packs (it must load after them)
  if (kind === "z2") r.only = "dmorph";
  if (kind === "" && !"HR".includes(letter)) r.was = `patch-${letter}.mpq`; // what HD Switch 1.2.7 called the very same file
  r.key = key(name, f.sha);
  ours.push({ key: r.key, path: f.path, size: f.size });
  return r;
}
const pack = (id, group, name, description, letters, needs = []) => {
  const files = letters.flatMap(l => l.split("+")).map(x => file(x[0], x.slice(1)));
  return { id, group, name, description, needs, standard: true, size: files.reduce((a, f) => a + f.size, 0), files };
};
const packs = [
  pack("world", "World", "Ground, buildings and objects", "Ground, water, sky, buildings, dungeons, trees and objects.", ["B", "D", "E", "H"]),
  pack("extras", "World", "Ships and city objects", "Zeppelins, ships, camps, city objects, birds and silithid.", ["R"], ["world"]),
  pack("maps", "World", "Maps and loading screens", "Sharper maps and loading screens.", ["M"]),
  pack("figures", "Characters", "Characters, gear and weapons", "Characters and NPCs, their skins, hair, armour and weapons.", ["A", "A2", "Az2", "G", "G2", "Gz2", "T", "T2", "Tz2"]),
  pack("creatures", "Characters", "Creatures", "Creatures, mounts and forest trolls.", ["C", "C2", "Cz2"]),
  pack("spells", "Characters", "Spell effects", "Newer pictures and models for spells.", ["P", "P2", "Pz2"]),
  pack("sound", "Rest", "Sound and music", "Newer sounds for creatures and places.", ["S", "S2", "Sz2"]),
  pack("interface", "Rest", "Interface", "Icons, portraits and the login screen.", ["I", "I2"]),
];
// HD Switch 1.2.7's own little packs: ours take their place, so they are set aside (never deleted)
const aside = [
  { name: "Patch-H.mpq", size: 30430255, sha256: "62EA1916602D9B87C9BEB3EA1A35FF027193275EBDE973A8FFA09694907CB224" },
  { name: "patch-Z.mpq", size: 287750, sha256: "505B6FADBBDCDE4DF0BC04077148EEE3AC240798A599095F5C584F0DF379DB83" },
];
const z = sha(zip), addon = { name: "HDSwitch.zip", size: fs.statSync(zip).size, sha256: z.toUpperCase(), key: key("HDSwitch.zip", z) };
ours.push({ key: addon.key, path: zip, size: addon.size });
const release = /release = "([^"]+)"/.exec(fs.readFileSync(__dirname + "/../HdPackRefs.lua", "utf8"))[1];
fs.writeFileSync(out, JSON.stringify({ release, credits: "Project Reforged by Stormhand81 and contributors. HD Switch by Mustafa Yaman. Repairs by Upsilon.", switchFile: "DmorphHelper_HDSwitch.txt", addon, aside, packs }, null, 1));
fs.writeFileSync(out.replace(/\.json$/, "") + ".upload.tsv", ours.map(o => [o.key, o.path, o.size].join("\t")).join("\n") + "\n");
console.log(packs.map(p => `${p.id.padEnd(10)} ${(p.size / 1e6).toFixed(0).padStart(6)} MB  ${p.files.length} files`).join("\n"));
console.log(`to upload: ${ours.length} files, ${(ours.reduce((a, o) => a + o.size, 0) / 1e6).toFixed(0)} MB`);
