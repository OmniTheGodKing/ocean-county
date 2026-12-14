// node tools/map/build_map_data.js [--check] -> src/shared/MapData.luau
// Street centerlines, building names and footprints, river and map bounds, in WORLD studs, for Places and the minimap.
//
// The layout-to-world transform below is copied from build_downtown.js (the SITE / shift / W functions and the road list).
// We copy it instead of requiring that file because requiring it rebuilds the whole map and rewrites assets.
// Blocks grow by S = 4/3 but road widths do not, so W() shifts every point by the width the roads did not grow.
// If you change the road list, the axis lists or S in build_downtown.js, change them here too and run with --check:
// it compares every building footprint against assets/map/downtown.model.json and fails on a mismatch.
const fs = require("fs"), path = require("path");
const L = require("./layout.js"), D = require("./downtown.js");

const S = 4 / 3;
const X0 = -904, X1 = 904, Z0 = -900, Z1 = 2088, RIVER = [904, 1168];

// ---- copied from build_downtown.js -------------------------------------------------------------------------------
const clip = p => p.filter(q => q[0] > -686 && q[0] < 686 && q[1] > -686 && q[1] < 1586);
const fromCounty = (id, name) => ({ name, w: L.W[L.R[id].type], C: clip(L.spline(L.R[id].pts, 3)) });
const roads = [fromCounty("main", "Main St"), fromCounty("market", "Market St"), fromCounty("union", "Union Ave"), fromCounty("river_dr", "Riverside Dr"), fromCounty("farm", "Old Farm Rd"),
	...["Foundry St", "Court St", "Harbor St", "College Ave", "Water St"].map(n => { const s = D.streets.find(q => q.name === n); return { name: n, w: s.w, C: L.spline(s.pts, 3) }; })];
{ const s = D.streets.find(q => q.name === "Cedar St"); roads.push({ name: "Cedar St", w: 32, C: [...L.spline(s.pts, 3).slice(0, -1), ...L.spline(L.R.cedar.pts, 3)] }); }
const road = n => roads.find(r => r.name === n);
const axis = (names, i) => names.map(n => { const C = road(n).C, o = [...C].sort((a, b) => a[1 - i] - b[1 - i]); return { w: road(n).w, n, at: t => { if (t <= o[0][1 - i]) return o[0][i]; for (let k = 1; k < o.length; k++) if (t <= o[k][1 - i]) { const a = o[k - 1], b = o[k]; return a[i] + (b[i] - a[i]) * (t - a[1 - i]) / (b[1 - i] - a[1 - i] || 1); } return o.at(-1)[i]; } }; });
const NSa = axis(["Foundry St", "Cedar St", "Main St", "Court St", "Harbor St"], 0), EWa = axis(["Union Ave", "College Ave", "Market St", "Water St", "Riverside Dr", "Old Farm Rd"], 1);
function shift(A, fix, v, t) { const R = A.filter(a => a.n === fix || fix !== "Main St" || a.n === "Cedar St" || t < 620), f = R.findIndex(a => a.n === fix), g = S - 1; let c = 0, e = v - R[f].at(t); if (Math.abs(e) <= R[f].w / 2) return { c: -e * g, band: true }; const d = Math.sign(e); c = -d * R[f].w / 2 * g;
	for (let i = f + d; i >= 0 && i < R.length; i += d) { e = (v - R[i].at(t)) * d; if (e < -R[i].w / 2) break; if (e <= R[i].w / 2) return { c: c - d * (e + R[i].w / 2) * g, band: true }; c -= d * R[i].w * g; } return { c, band: false }; }
const SITE = (x, z) => ({ s: S, c: [shift(NSa, "Main St", x, z).c, shift(EWa, "Market St", z, x).c] });
const W = (x, z) => { const { c } = SITE(x, z); return [x * S + c[0], z * S + c[1]]; };
// ---------------------------------------------------------------------------------------------------------------------

const r1 = n => Math.round(n * 10) / 10;

// Douglas-Peucker so long straight runs are two points (the minimap draws one Frame per segment)
function slim(P, t) {
	if (P.length < 3) return P;
	let m = 0, k = 0; const a = P[0], b = P.at(-1), l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
	P.forEach((p, i) => { const d = Math.abs((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])) / l; if (d > m) { m = d; k = i; } });
	return m <= t ? [a, b] : [...slim(P.slice(0, k + 1), t).slice(0, -1), ...slim(P.slice(k), t)];
}

// Same names the building signs use, in title case, so a call says "Quik Mart" and not "Corner Store"
const SIGN = { "Corner Store": "Quik Mart", "Garage": "City Parking", "Bank": "Greenville Savings Bank", "Offices": "Cape River Tower", "Diner": "Main St Diner", "Realty": "Ocean County Realty",
	"Fire Station 1": "Ocean County Fire Station 1", "Shops": "Carolina Jewelers", "Courthouse": "Ocean County Courthouse", "Restaurants": "Harbor Grill", "Pawn + Arms": "Carolina Arms",
	"Brewery": "Foundry Brewing Co", "SBI Office": "State Bureau of Investigation", "Theater": "The Grand Theater", "City Hall": "Greenville City Hall", "Job Center": "Job Center",
	"Bus Terminal": "Bus Terminal", "Hotel": "Hotel Greenville", "Lofts": "Cedar Lofts", "GPD HQ": "Greenville Police Department", "Town Square": "Town Square" };
const APARTMENTS = ["Pelican Apartments", "Cedar Court", "Riverfront Apartments"]; // build_downtown.js picks by facing side and z > 300

const streets = roads.map(r => {
	const pts = slim(r.C.map(p => W(...p)), 2);
	return { name: r.name, w: r.w, pts: pts.flatMap(p => [r1(p[0]), r1(p[1])]) };
});

const buildings = D.buildings.map(([n, x, z, w, d, kind, floors, dir]) => {
	const [wx, wz] = W(x, z);
	const name = n === "Apartments" ? APARTMENTS[["E", "W"].indexOf(dir) + (z > 300 ? 1 : 0)] : (SIGN[n] || n);
	return { name, layoutName: n, x: r1(wx), z: r1(wz), w: r1(w * S), d: r1(d * S), kind, floors: floors || 0 };
});

if (process.argv.includes("--check")) {
	const m = JSON.parse(fs.readFileSync(path.join(__dirname, "../../assets/map/downtown.model.json"), "utf8"));
	const folder = m.Children.find(c => c.Name === "Buildings");
	let bad = 0, checked = 0;
	for (const b of buildings) {
		const g = folder.Children.filter(c => c.Name === b.layoutName);
		if (!g.length) continue; // Town Square, parking lot and GPD HQ have no generic building
		let best = 1e9;
		for (const f of g) { const p = f.Children.find(c => c.Name === b.layoutName); if (!p) continue; const cf = p.Properties.CFrame; best = Math.min(best, Math.hypot(cf[0] - b.x, cf[2] - b.z), Math.abs(p.Properties.Size[0] - b.w) + Math.abs(p.Properties.Size[2] - b.d)); }
		if (best > 1e8) continue; checked++;
		if (best > 1) { bad++; console.error("MISMATCH", b.layoutName, best); }
	}
	console.log(`checked ${checked} buildings, ${bad} mismatches`);
	if (bad) process.exit(1);
}

const q = s => JSON.stringify(s);
const out = [];
out.push("--!strict");
out.push("-- GENERATED by tools/map/build_map_data.js from tools/map/downtown.js and layout.js. Do not edit by hand.");
out.push("-- World studs (x east, z south). Streets are centerlines; building x/z is the footprint center, w is along x, d along z.");
out.push("-- Used by Places (addresses, place names) and the minimap. Only valid for the downtown map (MapConfig.ACTIVE == \"downtown\").");
out.push("");
out.push("export type Street = { name: string, w: number, pts: { number } } -- flat list x1, z1, x2, z2, ...");
out.push("export type Building = { name: string, x: number, z: number, w: number, d: number, kind: string, floors: number }");
out.push("");
out.push("local MapData = {");
out.push(`\tbounds = { minX = ${X0}, maxX = ${X1}, minZ = ${Z0}, maxZ = ${Z1} },`);
out.push(`\triver = { z0 = ${RIVER[0]}, z1 = ${RIVER[1]} },`);
out.push("\tstreets = {");
for (const s of streets) out.push(`\t\t{ name = ${q(s.name)}, w = ${s.w}, pts = { ${s.pts.join(", ")} } },`);
out.push("\t} :: { Street },");
out.push("\tbuildings = {");
for (const b of buildings) out.push(`\t\t{ name = ${q(b.name)}, x = ${b.x}, z = ${b.z}, w = ${b.w}, d = ${b.d}, kind = ${q(b.kind)}, floors = ${b.floors} },`);
out.push("\t} :: { Building },");
out.push("}");
out.push("");
out.push("return MapData");
fs.writeFileSync(path.join(__dirname, "../../src/shared/MapData.luau"), out.join("\n") + "\n");
console.log(`MapData.luau: ${streets.length} streets, ${buildings.length} buildings, ${streets.reduce((a, s) => a + s.pts.length / 2, 0)} street points`);
