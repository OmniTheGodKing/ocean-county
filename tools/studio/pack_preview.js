// node tools/studio/pack_preview.js <temp project folder> <bake folder> [more bake folders]
// Packs baked props (tools/blender/props) into a throwaway Rojo project that PropPreview.luau can show in Studio.
// A folder with scene.json (lobby.py) says where everything goes and can reuse pieces from the folders after it.
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const [to, ...from] = process.argv.slice(2);
const find = (f) => from.map((d) => path.join(d, f)).find((p) => fs.existsSync(p));
const plan = find("scene.json");
const scene = plan ? JSON.parse(fs.readFileSync(plan, "utf8")) : { groups: Object.fromEntries(fs.readdirSync(from[0]).filter((f) => f.endsWith(".mesh")).map((f) => [f.slice(0, -5), { at: [[0, 0, 0, 0]], tex: f.slice(0, -5) }])) };
const pack = (kind, name) => {
	const dir = path.join(to, "data", kind);
	fs.mkdirSync(dir, { recursive: true });
	fs.writeFileSync(path.join(dir, name + ".txt"), zlib.zstdCompressSync(fs.readFileSync(find(name + "." + kind))).toString("base64"));
};
for (const g of Object.keys(scene.groups)) pack("mesh", g);
for (const t of new Set(Object.values(scene.groups).map((g) => g.tex || g.shade).filter(Boolean))) pack("tex", t);
for (const m of new Set(Object.values(scene.groups).flatMap((g) => Object.values(g.maps || {})))) pack("img", m);   // raw RGBA with a w,h header, any size (vehicle_preview.js)
fs.writeFileSync(path.join(to, "data", "scene.txt"), JSON.stringify(scene));
const tree = { $className: "DataModel", ServerStorage: { PropData: { $path: "data" } } };
for (const f of fs.readdirSync(__dirname).filter((f) => f.endsWith(".luau"))) {
	fs.copyFileSync(path.join(__dirname, f), path.join(to, f));
	tree.ServerStorage[f.slice(0, -5)] = { $path: f };
}
fs.writeFileSync(path.join(to, "default.project.json"), JSON.stringify({ name: "Prop Preview", tree }));
