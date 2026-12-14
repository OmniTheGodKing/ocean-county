// node tools/studio/stage_rooms.js <temp folder> <police_set bake folder> <lobby bake folder>
// Throwaway place with the real map plus the baked GPD furniture held in memory, for judging rooms before any upload.
// Build it with rojo, then in Edit mode: require(game.ServerStorage.PropPreview).build(CFrame.new()) and clear the stand-ins.
const fs = require("fs"), path = require("path"), { execFileSync } = require("child_process");
const [to, police, lobby] = process.argv.slice(2), root = path.join(__dirname, "../..");
const CENTER = [-139.333, -499.333], Y = 0.62; // GPD HQ looks toward +x: local (x, z) -> world (cx - z, cz + x)
const world = (x, z) => [CENTER[0] - z, CENTER[1] + x];

let gpd;
(function find(n) { if (n.Name === "GPD HQ Interior") gpd = n; else (n.Children || []).forEach(find); })(JSON.parse(fs.readFileSync(path.join(root, "assets/map/downtown.model.json"), "utf8")));
const furniture = gpd.Children.find((c) => c.Name === "Furniture").Children;
const vec = (v) => (Array.isArray(v) ? v : v.Vector3), widest = (f, name) => Math.max(...f.Children.filter((c) => !name || c.Name === name).map((c) => vec(c.Properties.Size)[0]));
const props = JSON.parse(fs.readFileSync(path.join(police, "props.json"), "utf8")), groups = {}, skipped = new Set();
const put = (id, tex, at) => (groups[id] = groups[id] || { tex, at: [] }).at.push(at);
// pieces made of units standing in a row: [unit width, total width]
const ROWS = { filing_cabinet: (f) => [1.6, widest(f, "Case")], locker_bank: (f) => [1.5, widest(f, "Case")], storage_shelf: (f) => [4.4, widest(f, "Block")], bench: (f) => [2, f.Children.filter((c) => c.Name === "Seat").length * widest(f, "Seat")] };
let n = 0;
for (const f of furniture) {
	const a = f.attributes || f.Attributes, id = a.PropId, p = vec(a.At), d = vec(a.Facing), yaw = (Math.atan2(d[0], d[2]) * 180) / Math.PI;
	if (id === "plant") { put("Plant", "Plant", [...p, n++ * 70]); continue; }
	if (!props[id]) { skipped.add(id); continue; }
	const [unit, total] = ROWS[id] ? ROWS[id](f) : [1, 1], count = Math.max(1, Math.round(total / unit - 0.15)), gap = total / count;
	for (let i = 0; i < count; i++) {
		const s = ROWS[id] ? (i - (count - 1) / 2) * Math.max(unit, gap) : 0, use = (id === "office_desk" || id === "filing_cabinet") && n++ % 3 === 1 ? id + "_b" : id;
		put(use, props[id].tex, [p[0] - d[2] * s, p[1], p[2] + d[0] * s, yaw]);
	}
}

// Carpet tiles and the ceiling grid, laid over the plain floors and lids
const ROOMS = { office: [[-58.8, -5], [-31.5, 8], 1], briefing: [[-58.8, -20.5], [-68.13, -31.5], 1], sergeant: [[-58.8, -34], [8, 28], 1], lockers: [[5, 20.5], [-10, 16], 0], hall: [[-5, 5], [-31.5, 36.5], 0], breakroom: [[-34, -5], [8, 36.5], 0] };
function sheet(name, up, rects) {
	const V = [], U = [], F = [];
	for (const [x, z, y] of rects) {
		const k = V.length, [x0, z0] = world(x[0], z[0]), [x1, z1] = world(x[1], z[1]);
		for (const [a, b] of [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]) { V.push([a, y, b]); U.push([a / 10, b / 10]); }
		// wound so the face looks up (floor) or down (ceiling)
		const cw = (x1 - x0) * (z1 - z0) > 0, q = cw === up ? [0, 2, 1, 0, 3, 2] : [0, 1, 2, 0, 2, 3];
		for (const t of [q.slice(0, 3), q.slice(3)]) F.push(t.flatMap((i) => [k + i, 0, k + i]));
	}
	fs.writeFileSync(path.join(police, name + ".mesh"), Buffer.concat([Buffer.from(Uint32Array.from([V.length, 1, U.length, F.length]).buffer), Buffer.from(Float32Array.from([...V.flat(), 0, up ? 1 : -1, 0, ...U.flat()]).buffer), Buffer.from(Uint32Array.from(F.flat()).buffer)]));
}
sheet("CarpetFloor", true, Object.values(ROOMS).filter((r) => r[2]).map(([x, z]) => [x, z, Y + 0.02]));
sheet("CeilingGrid", false, Object.values(ROOMS).map(([x, z]) => [x, z, Y + 14.16]));
groups.CarpetFloor = { tex: "CarpetTile", at: [[0, 0, 0, 0]] }; groups.CeilingGrid = { tex: "AcousticTile", at: [[0, 0, 0, 0]] };
// Light panels move onto the grid, 2.5 by 5
const lights = [], snap = (v, s) => Math.round(v / s) * s;
for (const [id, [x, z]] of Object.entries(ROOMS)) for (const c of gpd.Children.find((g) => g.Name === id).Children) if (c.Name === "CeilingLight") { const p = c.Properties.CFrame; lights.push([snap(p[0] - 1.25, 2.5) + 1.25, Y + 14.12, snap(p[2], 2.5), 0]); }
groups.troffer = { tex: "Room", at: lights };
fs.writeFileSync(path.join(police, "scene.json"), JSON.stringify({ groups }));
execFileSync("node", [path.join(__dirname, "pack_preview.js"), to, police, lobby]);

const project = JSON.parse(fs.readFileSync(path.join(root, "default.project.json"), "utf8")), abs = (t) => { for (const [k, v] of Object.entries(t)) if (k === "$path") t[k] = path.join(root, v); else if (v && typeof v === "object") abs(v); };
abs(project.tree);
project.tree.ServerStorage = { $className: "ServerStorage", ...(project.tree.ServerStorage || {}), PropData: { $path: "data" }, PropPreview: { $path: "PropPreview.luau" } };
fs.writeFileSync(path.join(to, "default.project.json"), JSON.stringify(project));
console.log(Object.entries(groups).map(([k, g]) => `${k} ${g.at.length}`).join(", "), "| still stand-ins:", [...skipped].join(", "));
