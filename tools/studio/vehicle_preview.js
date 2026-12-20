// node tools/studio/vehicle_preview.js <temp folder> <vehicle id>   (or a path to a .glb, e.g. assets/uniforms/gpd/gpd_gear.glb with UniformStage)
// Throwaway place holding the real game plus assets/vehicles/fbx/<id>.glb in memory, for a look before the permanent upload.
// rojo build <temp folder> -o <temp>.rbxl, open it, then in Edit mode: require(game.ServerStorage.VehicleStage).show("<config id>", CFrame)
const fs = require("fs"), path = require("path"), zlib = require("zlib"), { execFileSync } = require("child_process");
const [to, id] = process.argv.slice(2), root = path.join(__dirname, "../..");
const glb = fs.readFileSync(id.endsWith(".glb") ? path.resolve(id) : path.join(root, "assets/vehicles/fbx", id + ".glb"));
const head = glb.readUInt32LE(12), gltf = JSON.parse(glb.subarray(20, 20 + head)), bin = glb.subarray(28 + head);
const read = (i) => {
	const a = gltf.accessors[i], v = gltf.bufferViews[a.bufferView], n = { SCALAR: 1, VEC2: 2, VEC3: 3 }[a.type];
	const [size, get] = { 5126: [4, "readFloatLE"], 5125: [4, "readUInt32LE"], 5123: [2, "readUInt16LE"], 5121: [1, "readUInt8"] }[a.componentType];
	const at = (v.byteOffset || 0) + (a.byteOffset || 0), step = v.byteStride || n * size;
	return Array.from({ length: a.count }, (_, r) => Array.from({ length: n }, (_, c) => bin[get](at + r * step + c * size)));
};
// PNG -> raw RGBA (8 or 16 bit, RGB/RGBA/gray, not interlaced): what EditableImage wants
const png = (b) => {
	let at = 8, w = 0, h = 0, depth = 0, type = 0; const idat = [];
	while (at < b.length) {
		const len = b.readUInt32BE(at), kind = b.toString("latin1", at + 4, at + 8), d = b.subarray(at + 8, at + 8 + len);
		if (kind === "IHDR") { w = d.readUInt32BE(0); h = d.readUInt32BE(4); depth = d[8]; type = d[9]; if (d[12]) throw Error("interlaced png"); }
		else if (kind === "IDAT") idat.push(d);
		at += 12 + len;
	}
	const ch = { 0: 1, 2: 3, 4: 2, 6: 4 }[type], bpp = ch * depth / 8, stride = w * bpp, raw = zlib.inflateSync(Buffer.concat(idat)), out = Buffer.alloc(w * h * 4);
	if (depth !== 8 && depth !== 16) throw Error("png depth " + depth);
	let prev = Buffer.alloc(stride);
	for (let y = 0; y < h; y++) {
		const f = raw[y * (stride + 1)], line = Buffer.from(raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1)));
		for (let x = 0; x < stride; x++) {
			const a = x >= bpp ? line[x - bpp] : 0, up = prev[x], c = x >= bpp ? prev[x - bpp] : 0;
			let p = 0;
			if (f === 1) p = a; else if (f === 2) p = up; else if (f === 3) p = (a + up) >> 1;
			else if (f === 4) { const pa = Math.abs(up - c), pb = Math.abs(a - c), pc = Math.abs(a + up - 2 * c); p = pa <= pb && pa <= pc ? a : pb <= pc ? up : c; }
			line[x] = (line[x] + p) & 255;
		}
		for (let x = 0; x < w; x++) {
			const s = (k) => line[(x * ch + k) * (depth / 8)], o = (y * w + x) * 4;
			if (ch >= 3) { out[o] = s(0); out[o + 1] = s(1); out[o + 2] = s(2); out[o + 3] = ch === 4 ? s(3) : 255; }
			else { out[o] = out[o + 1] = out[o + 2] = s(0); out[o + 3] = ch === 2 ? s(1) : 255; }
		}
		prev = line;
	}
	return { w, h, rgba: out };
};
const images = {};                                  // "img<i><suffix>" -> baked file, written once however many parts share it
const image = (index, how) => {
	const name = "img" + index + how;
	if (!images[name]) {
		const im = gltf.images[index], { w, h, rgba } = png(bin.subarray(gltf.bufferViews[im.bufferView].byteOffset || 0, (gltf.bufferViews[im.bufferView].byteOffset || 0) + gltf.bufferViews[im.bufferView].byteLength));
		const out = Buffer.alloc(8 + w * h * 4); out.writeUInt32LE(w, 0); out.writeUInt32LE(h, 4);
		for (let i = 0; i < w * h; i++) {
			const o = 8 + i * 4, s = i * 4;
			if (how === "") rgba.copy(out, o, s, s + 4);
			else { const g = how === "_r" ? rgba[s + 1] : rgba[s + 2]; out[o] = out[o + 1] = out[o + 2] = g; out[o + 3] = 255; }   // metallicRoughness: G = roughness, B = metal
		}
		fs.writeFileSync(path.join(bake, name + ".img"), out); images[name] = [w, h];
	}
	return name;
};
const src = (t) => gltf.textures[t.index].source;
const bake = path.join(to, "bake"), groups = {};
fs.mkdirSync(bake, { recursive: true });
for (const node of gltf.nodes) {
	if (node.mesh === undefined) continue;
	if (node.rotation || node.scale || node.matrix) throw Error(node.name + ": unexpected transform");
	const T = node.translation || [0, 0, 0], P = [], N = [], F = [], UV = [];
	const mat = gltf.materials[gltf.meshes[node.mesh].primitives[0].material], pbr = (mat && mat.pbrMetallicRoughness) || {};
	for (const p of gltf.meshes[node.mesh].primitives) {
		const base = P.length;
		P.push(...read(p.attributes.POSITION).map((v) => v.map((x, i) => x + T[i])));
		N.push(...read(p.attributes.NORMAL));
		UV.push(...(p.attributes.TEXCOORD_0 === undefined ? P.slice(base).map(() => [0, 0]) : read(p.attributes.TEXCOORD_0)));
		F.push(...read(p.indices).map(([i]) => i + base));
	}
	const out = Buffer.alloc(16 + P.length * 24 + P.length * 8 + F.length * 12);
	let at = 0;
	const u = (x) => (at = out.writeUInt32LE(x, at)), f = (x) => (at = out.writeFloatLE(x, at));
	[P.length, N.length, P.length, F.length / 3].forEach(u);
	P.flat().forEach(f); N.flat().forEach(f); UV.forEach(([s, t]) => { f(s); f(t); });          // same direction as glTF: checked in Studio
	for (const i of F) { u(i); u(i); u(i); }
	fs.writeFileSync(path.join(bake, node.name + ".mesh"), out);
	groups[node.name] = { at: [[0, 0, 0, 0]] };
	if (pbr.baseColorTexture) {
		const maps = { c: image(src(pbr.baseColorTexture), "") };
		if (mat.normalTexture) maps.n = image(src(mat.normalTexture), "");
		if (pbr.metallicRoughnessTexture) { maps.r = image(src(pbr.metallicRoughnessTexture), "_r"); maps.m = image(src(pbr.metallicRoughnessTexture), "_m"); }
		groups[node.name].maps = maps;
		if (mat.alphaMode === "MASK" || mat.alphaMode === "BLEND") groups[node.name].cutout = true;
	}
}
fs.writeFileSync(path.join(bake, "scene.json"), JSON.stringify({ groups }));
execFileSync("node", [path.join(__dirname, "pack_preview.js"), to, bake]);
const project = JSON.parse(fs.readFileSync(path.join(root, "default.project.json"), "utf8"));
(function abs(t) { for (const [k, v] of Object.entries(t)) if (k === "$path") t[k] = path.join(root, v); else if (v && typeof v === "object") abs(v); })(project.tree);
const own = (f) => ({ $path: path.join(__dirname, f) });
Object.assign(project.tree.ServerStorage, { PropData: { $path: path.resolve(to, "data") }, PropPreview: own("PropPreview.luau"), VehicleStage: own("VehicleStage.luau"), UniformStage: own("UniformStage.luau") });
fs.writeFileSync(path.join(to, "default.project.json"), JSON.stringify(project));
console.log(Object.keys(groups).length + " parts packed, " + Object.keys(images).length + " images, " + Object.values(groups).filter((g) => g.maps).length + " textured");
