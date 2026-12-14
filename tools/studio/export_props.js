// node tools/studio/export_props.js <out.glb> <bake folder> [more bake folders]
// Baked props (.mesh + .tex, made by tools/blender/props) -> one .glb for upload, textures inside, plus <out>.json with the
// size, middle and places of every mesh. Takes its list from scene.json. Soft shadow sheets are left out, Roblox can't blend them.
// ONLY=Name,Name picks meshes: one upload can be 20 MB at most.
// The .mesh data is already y up in studs, same as glTF. Roblox's importer turns meshes 180 degrees (see MAP_MODELS.md).
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const [out, ...from] = process.argv.slice(2), S = 1024;
const only = process.env.ONLY && new Set(process.env.ONLY.split(","));
const find = (f) => { const p = from.map((d) => path.join(d, f)).find((q) => fs.existsSync(q)); if (!p) throw Error("missing " + f); return p; };
const { groups } = JSON.parse(fs.readFileSync(find("scene.json"), "utf8"));

const CRC = Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? (n >>> 1) ^ 0xedb88320 : n >>> 1; return n >>> 0; });
const chunk = (type, data) => { const b = Buffer.concat([Buffer.from(type), data]); let c = 0xffffffff; for (const v of b) c = (c >>> 8) ^ CRC[(c ^ v) & 255]; const l = Buffer.alloc(4), e = Buffer.alloc(4); l.writeUInt32BE(data.length); e.writeUInt32BE((c ^ 0xffffffff) >>> 0); return Buffer.concat([l, b, e]); };
function png(pixel) {
	const raw = Buffer.alloc(S * (S * 3 + 1));
	// each byte is stored as the change from the pixel on its left, which packs far smaller
	for (let y = 0, o = 0; y < S; y++) { raw[o++] = 1; let was = [0, 0, 0]; for (let x = 0; x < S; x++) { const now = pixel(y * S + x); for (let k = 0; k < 3; k++) raw[o++] = (now[k] - was[k]) & 255; was = now; } }
	const head = Buffer.alloc(13); head.writeUInt32BE(S, 0); head.writeUInt32BE(S, 4); head[8] = 8; head[9] = 2;
	return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", head), chunk("IDAT", zlib.deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0))]);
}
const g = { asset: { version: "2.0" }, scene: 0, scenes: [{ nodes: [] }], nodes: [], meshes: [], materials: [], textures: [], images: [], samplers: [{ wrapS: 10497, wrapT: 10497 }], accessors: [], bufferViews: [], buffers: [] };
const bin = []; let size = 0;
const view = (buf, target) => { const pad = Buffer.alloc((4 - (buf.length % 4)) % 4); g.bufferViews.push({ buffer: 0, byteOffset: size, byteLength: buf.length, ...(target ? { target } : {}) }); bin.push(buf, pad); size += buf.length + pad.length; return g.bufferViews.length - 1; };
const acc = (arr, type, componentType, count, target, extra = {}) => g.accessors.push({ bufferView: view(Buffer.from(arr.buffer, arr.byteOffset, arr.byteLength), target), componentType, count, type, ...extra }) - 1;
const image = (name, pixel) => { g.images.push({ name, mimeType: "image/png", bufferView: view(png(pixel)) }); return { index: g.textures.push({ source: g.images.length - 1, sampler: 0 }) - 1 }; };
const mats = {};
function material(tex) {
	if (mats[tex] !== undefined) return mats[tex];
	const d = fs.readFileSync(find(tex + ".tex")), n = S * S;
	return (mats[tex] = g.materials.push({ name: tex, pbrMetallicRoughness: { baseColorTexture: image(tex + "_color", (i) => [d[i * 3], d[i * 3 + 1], d[i * 3 + 2]]), metallicRoughnessTexture: image(tex + "_mr", (i) => [255, d[n * 6 + i], d[n * 7 + i]]) }, normalTexture: image(tex + "_normal", (i) => [d[n * 3 + i * 3], d[n * 3 + i * 3 + 1], d[n * 3 + i * 3 + 2]]) }) - 1);
}
const meta = {};
for (const [name, group] of Object.entries(groups)) {
	if (group.shade || (only && !only.has(name))) continue;
	const b = fs.readFileSync(find(name + ".mesh")), [nv, nn, nu, nf] = [0, 4, 8, 12].map((o) => b.readUInt32LE(o)), f = (o) => b.readFloatLE(o);
	const oV = 16, oN = oV + nv * 12, oU = oN + nn * 12, oF = oU + nu * 8, seen = new Map(), P = [], N = [], U = [], I = [];
	const lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
	for (let v = 0; v < nv; v++) for (let k = 0; k < 3; k++) { const q = f(oV + v * 12 + k * 4); lo[k] = Math.min(lo[k], q); hi[k] = Math.max(hi[k], q); }
	const mid = lo.map((v, k) => (v + hi[k]) / 2);
	for (let c = 0; c < nf * 3; c++) {
		const [v, n, u] = [0, 4, 8].map((k) => b.readUInt32LE(oF + c * 12 + k)), key = v + "|" + n + "|" + u;
		if (!seen.has(key)) { seen.set(key, seen.size); for (let k = 0; k < 3; k++) { P.push(f(oV + v * 12 + k * 4) - mid[k]); N.push(f(oN + n * 12 + k * 4)); } U.push(f(oU + u * 8), f(oU + u * 8 + 4)); }
		I.push(seen.get(key));
	}
	if (nf > 20000) throw Error(`${name} has ${nf} triangles, the limit is 20,000`);
	const half = hi.map((v, k) => v - mid[k]), prim = { attributes: { POSITION: acc(Float32Array.from(P), "VEC3", 5126, seen.size, 34962, { min: half.map((v) => -v), max: half }), NORMAL: acc(Float32Array.from(N), "VEC3", 5126, seen.size, 34962), TEXCOORD_0: acc(Float32Array.from(U), "VEC2", 5126, seen.size, 34962) }, indices: acc(Uint32Array.from(I), "SCALAR", 5125, I.length, 34963) };
	if (group.tex) prim.material = material(group.tex);
	g.meshes.push({ name, primitives: [prim] }); g.scenes[0].nodes.push(g.nodes.push({ name, mesh: g.meshes.length - 1 }) - 1);
	const r = (v) => Math.round(v * 1e4) / 1e4;
	meta[name] = { size: hi.map((v, k) => r(v - lo[k])), mid: mid.map(r), tris: nf, textured: !!group.tex, color: group.neon || group.color, neon: !!group.neon, at: group.at };
}
g.buffers.push({ byteLength: size });
let js = Buffer.from(JSON.stringify(g)); js = Buffer.concat([js, Buffer.alloc((4 - (js.length % 4)) % 4, 32)]);
const head = Buffer.alloc(20), bh = Buffer.alloc(8); head.write("glTF"); head.writeUInt32LE(2, 4); head.writeUInt32LE(28 + js.length + size, 8); head.writeUInt32LE(js.length, 12); head.write("JSON", 16); bh.writeUInt32LE(size); bh.write("BIN\0", 4);
fs.writeFileSync(out, Buffer.concat([head, js, bh, ...bin])); fs.writeFileSync(out.replace(/\.glb$/, ".json"), JSON.stringify(meta, null, "\t"));
console.log(path.basename(out), Object.keys(meta).length, "meshes", Object.values(meta).reduce((n, m) => n + m.tris, 0), "tris", (fs.statSync(out).size / 1048576).toFixed(1), "MB");
