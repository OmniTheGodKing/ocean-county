// node tools/studio/vehicle_preview.js <temp folder> <vehicle id>
// Throwaway place holding the real game plus assets/vehicles/fbx/<id>.glb in memory, for a look before the permanent upload.
// rojo build <temp folder> -o <temp>.rbxl, open it, then in Edit mode: require(game.ServerStorage.VehicleStage).show("<config id>", CFrame)
const fs = require("fs"), path = require("path"), { execFileSync } = require("child_process");
const [to, id] = process.argv.slice(2), root = path.join(__dirname, "../..");
const glb = fs.readFileSync(path.join(root, "assets/vehicles/fbx", id + ".glb"));
const head = glb.readUInt32LE(12), gltf = JSON.parse(glb.subarray(20, 20 + head)), bin = glb.subarray(28 + head);
const read = (i) => {
	const a = gltf.accessors[i], v = gltf.bufferViews[a.bufferView], n = { SCALAR: 1, VEC2: 2, VEC3: 3 }[a.type];
	const [size, get] = { 5126: [4, "readFloatLE"], 5125: [4, "readUInt32LE"], 5123: [2, "readUInt16LE"], 5121: [1, "readUInt8"] }[a.componentType];
	const at = (v.byteOffset || 0) + (a.byteOffset || 0), step = v.byteStride || n * size;
	return Array.from({ length: a.count }, (_, r) => Array.from({ length: n }, (_, c) => bin[get](at + r * step + c * size)));
};
const bake = path.join(to, "bake"), groups = {};
fs.mkdirSync(bake, { recursive: true });
for (const node of gltf.nodes) {
	if (node.mesh === undefined) continue;
	if (node.rotation || node.scale || node.matrix) throw Error(node.name + ": unexpected transform");
	const T = node.translation || [0, 0, 0], P = [], N = [], F = [];
	for (const p of gltf.meshes[node.mesh].primitives) {
		const base = P.length;
		P.push(...read(p.attributes.POSITION).map((v) => v.map((x, i) => x + T[i])));
		N.push(...read(p.attributes.NORMAL));
		F.push(...read(p.indices).map(([i]) => i + base));
	}
	const out = Buffer.alloc(16 + P.length * 24 + 8 + F.length * 12);
	let at = 0;
	const u = (x) => (at = out.writeUInt32LE(x, at)), f = (x) => (at = out.writeFloatLE(x, at));
	[P.length, N.length, 1, F.length / 3].forEach(u);
	P.flat().forEach(f); N.flat().forEach(f); f(0); f(0);
	for (const i of F) { u(i); u(i); u(0); }
	fs.writeFileSync(path.join(bake, node.name + ".mesh"), out);
	groups[node.name] = { at: [[0, 0, 0, 0]] };
}
fs.writeFileSync(path.join(bake, "scene.json"), JSON.stringify({ groups }));
execFileSync("node", [path.join(__dirname, "pack_preview.js"), to, bake]);
const project = JSON.parse(fs.readFileSync(path.join(root, "default.project.json"), "utf8"));
(function abs(t) { for (const [k, v] of Object.entries(t)) if (k === "$path") t[k] = path.join(root, v); else if (v && typeof v === "object") abs(v); })(project.tree);
const own = (f) => ({ $path: path.join(__dirname, f) });
Object.assign(project.tree.ServerStorage, { PropData: { $path: path.resolve(to, "data") }, PropPreview: own("PropPreview.luau"), VehicleStage: own("VehicleStage.luau") });
fs.writeFileSync(path.join(to, "default.project.json"), JSON.stringify(project));
console.log(Object.keys(groups).length + " parts packed");
