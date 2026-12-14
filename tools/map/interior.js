// Interior kit. A layout lists rooms, openings and furniture; this works out walls, trim, floors, ceilings, lights and doors.
// Everything is in studs in the building's own frame: origin on the finished floor at the middle, -z is out the front door,
// +x is your right hand as you walk out. Doors are tagged "Door" and run by DoorService (server) and DoorController (client).
//
//   const it = interior({ name, at: [x, z], dir: [dx, dz], ext: { color, mat, h } });   // world studs
//   it.rooms({ lobby: { x: [a, b], z: [c, d], floor: "tile", wall: "white", ... } });
//   it.opening({ axis: "x" | "z", t, at, w, h, sill, kind: "door" | "window" | "open", ... });
//   it.build();   // walls first, then it.prop.* for furniture
const K = require("./kit.js");
const { look, at, rot, part, face } = K;

const FLOOR = 0.62; // world height of every ground floor, level with the lots so cars and stretchers roll straight in
const SKIN = 0.4; // half an inside wall: each room paints its own side

const COL = {
	dark: [38, 42, 48], steel: [150, 154, 158], grey: [104, 110, 118], white: [226, 226, 220], wood: [126, 90, 60], walnut: [86, 60, 44], navy: [24, 38, 72], blue: [46, 72, 124],
	gold: [196, 160, 70], glass: [150, 180, 196], screen: [30, 62, 104], red: [160, 40, 36], box: [176, 138, 94], green: [66, 110, 62], stone: [214, 206, 190], yellow: [230, 186, 50], black: [24, 26, 30],
};
const FLOORS = {
	tile: [[196, 194, 188], "CeramicTiles"], dark: [[92, 94, 98], "CeramicTiles"], marble: [[206, 202, 192], "Marble"], carpet: [[74, 84, 102], "Carpet"], warm: [[112, 92, 78], "Carpet"],
	concrete: [[134, 134, 132], "Concrete"], epoxy: [[120, 124, 128], "SmoothPlastic"], vinyl: [[188, 196, 198], "SmoothPlastic"], wood: [[142, 104, 70], "WoodPlanks"], rubber: [[52, 54, 58], "Rubber"],
};
const WALLS = {
	white: [[222, 220, 212], "Plaster"], cream: [[216, 206, 186], "Plaster"], grey: [[176, 180, 182], "Plaster"], blue: [[164, 178, 194], "Plaster"], green: [[186, 200, 188], "Plaster"],
	block: [[186, 186, 180], "Concrete"], walnut: [COL.walnut, "Wood"], brick: [[150, 88, 70], "Brick"], tile: [[216, 222, 222], "CeramicTiles"],
};
const all = []; // every interior built, for the checks

function interior(spec) {
	const EXT = spec.ext && spec.ext.t ? spec.ext.t : 1.2; // outer wall, outside the room edge
	const group = K.group(spec.name + " Interior", K.G("Interiors"));
	if (spec.ext) group.attributes = { Hollow: spec.ext.h + FLOOR }; // MeshBlocks keeps this much of the ground floor open
	const groups = {};
	const G = (n) => groups[n] || (groups[n] = K.group(n, group));
	const base = look([spec.at[0], FLOOR, spec.at[1]], spec.dir);
	group.attributes = { ...group.attributes, Center: { Vector3: base.p } };
	const rooms = {}, openings = [], doors = [], furniture = [];
	const bounds = { x: [1e9, -1e9], z: [1e9, -1e9] };
	// The map generator scales layout coordinates. Interiors are already in world studs
	const world = (f) => { const keep = K.state.xf; K.state.xf = null; try { return f(); } finally { K.state.xf = keep; } };

	const box = (g, name, x, y, z, style, o = {}) =>
		world(() => part(G(g), name, [x[1] - x[0], y[1] - y[0], z[1] - z[0]], at(base, [(x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2]), style[0], style[1], { flat: true, ...o }));
	// A box on a wall line: s along the wall, t across it
	const slab = (g, name, axis, s, y, t, style, o) => (axis === "x" ? box(g, name, s, y, t, style, o) : box(g, name, t, y, s, style, o));

	// Wall strip with the openings on its line cut out
	function strip(g, name, axis, s, y, t, holes, style, o) {
		const put = (a, b, lo, hi) => { if (b - a > 0.02 && hi - lo > 0.02) slab(g, name, axis, [a, b], [lo, hi], t, style, o); };
		let from = s[0];
		const cuts = holes.map((h) => ({ a: Math.max(s[0], h.at - h.w / 2), b: Math.min(s[1], h.at + h.w / 2), lo: h.sill || 0, hi: h.h })).filter((h) => h.b > h.a).sort((p, q) => p.a - q.a);
		for (const h of cuts) {
			if (h.a < from - 0.01) throw Error(`${spec.name}: openings overlap near ${h.a} on ${axis} line`);
			put(from, h.a, y[0], y[1]);
			if (h.lo > 0) put(h.a, h.b, y[0], Math.min(y[1], h.lo)); // doorways get a threshold, not wall
			put(h.a, h.b, Math.max(y[0], h.hi), y[1]);
			from = h.b;
		}
		put(from, s[1], y[0], y[1]);
	}

	function walls() {
		const lines = {};
		const edge = (axis, t, s, side, id) => { const k = axis + "|" + t; (lines[k] = lines[k] || { axis, t, list: [] }).list.push({ s, side, id }); };
		for (const [id, r] of Object.entries(rooms)) {
			edge("x", r.z[0], r.x, 1, id); edge("x", r.z[1], r.x, -1, id);
			edge("z", r.x[0], r.z, 1, id); edge("z", r.x[1], r.z, -1, id);
		}
		for (const { axis, t, list } of Object.values(lines)) {
			const holes = openings.filter((o) => o.axis === axis && Math.abs(o.t - t) < 0.01);
			for (const e of list) {
				const r = rooms[e.id];
				strip(e.id, "Wall", axis, e.s, [0, r.h], e.side > 0 ? [t, t + SKIN] : [t - SKIN, t], holes, WALLS[r.wall]);
				const thin = (d) => (e.side > 0 ? [t + SKIN, t + SKIN + d] : [t - SKIN - d, t - SKIN]);
				if (r.dado) strip(e.id, "Dado", axis, e.s, [0.5, 3.8], thin(0.05), holes, [r.dado, "Plaster"], { ghost: true });
				if (r.base !== false) strip(e.id, "Baseboard", axis, e.s, [0, 0.5], thin(0.12), holes, [r.base || COL.dark, "SmoothPlastic"], { ghost: true });
			}
			// Stretches with a room on one side only are the outside of the building
			const cuts = [...new Set(list.flatMap((e) => e.s))].sort((a, b) => a - b), span = axis === "x" ? bounds.x : bounds.z;
			for (let i = 1; i < cuts.length; i++) {
				const mid = (cuts[i] + cuts[i - 1]) / 2, on = list.filter((e) => e.s[0] < mid && e.s[1] > mid);
				if (on.length > 2 || (on.length === 2 && on[0].side === on[1].side)) throw Error(`${spec.name}: rooms ${on.map((e) => e.id)} overlap`);
				if (on.length !== 1 || !spec.ext) continue;
				const s = [cuts[i - 1], cuts[i]]; // runs past the corner so two outside walls meet
				if (axis === "x" && Math.abs(s[0] - span[0]) < 0.01) s[0] -= EXT;
				if (axis === "x" && Math.abs(s[1] - span[1]) < 0.01) s[1] += EXT;
				strip("Shell", "OuterWall", axis, s, [-0.2, spec.ext.h], on[0].side > 0 ? [t - EXT, t] : [t, t + EXT], holes, [spec.ext.color, spec.ext.mat]);
				if (spec.ext.trim) strip("Shell", "Plinth", axis, s, [-0.2, 3], on[0].side > 0 ? [t - EXT - 0.3, t - EXT] : [t + EXT, t + EXT + 0.3], holes, [spec.ext.trim, "Concrete"], { ghost: true });
			}
			for (const h of holes) {
				const near = list.filter((e) => e.s[0] < h.at && e.s[1] > h.at);
				if (!near.length) throw Error(`${spec.name}: opening at ${h.at} on ${axis} ${t} is not on a wall`);
				for (const e of near) if (h.at - h.w / 2 < e.s[0] + SKIN - 0.01 || h.at + h.w / 2 > e.s[1] - SKIN + 0.01) throw Error(`${spec.name}: opening at ${h.at} on ${axis} ${t} runs into a corner of ${e.id}`);
				for (const e of near) if (h.h > rooms[e.id].h) throw Error(`${spec.name}: opening at ${h.at} on ${axis} ${t} is taller than ${e.id}`);
				h.outer = near.length === 1 ? -near[0].side : 0; // which way is outdoors, 0 = inside wall
			}
		}
		for (const o of openings) if (o.outer === undefined) throw Error(`${spec.name}: no wall on ${o.axis} ${o.t}`);
	}

	function floorsAndLids() {
		for (const [id, r] of Object.entries(rooms)) {
			box(id, "Floor", r.x, [-0.9, 0], r.z, FLOORS[r.floor]);
			if (r.lid !== false) box(id, "Ceiling", r.x, [r.h, r.h + 0.4], r.z, r.bare ? [[150, 152, 152], "Concrete"] : [[232, 232, 226], "Plaster"]);
			const [nx, nz] = r.lights || [1, 1], w = r.x[1] - r.x[0], d = r.z[1] - r.z[0];
			for (let i = 0; i < nx; i++) for (let j = 0; j < nz; j++) {
				let x = r.x[0] + ((i + 0.5) * w) / nx, z = r.z[0] + ((j + 0.5) * d) / nz;
				if (r.grid) { // ceiling tiles: the panel sits in the 2.5 stud grid and PropMeshes drops a light fitting over it
					if (spec.dir[0] !== 1) throw Error("grid ceilings only work for buildings that face +x");
					z = spec.at[0] - (Math.round((spec.at[0] - z - 1.25) / 2.5) * 2.5 + 1.25); x = Math.round((spec.at[1] + x) / 2.5) * 2.5 - spec.at[1];
				}
				const half = r.grid ? [2.4, 1.15] : r.bare ? [0.5, 4] : w / nx > d / nz ? [2, 1] : [1, 2];
				if (!r.grid) box(id, "LightFrame", [x - half[0] - 0.15, x + half[0] + 0.15], [r.h - 0.12, r.h], [z - half[1] - 0.15, z + half[1] + 0.15], [COL.white, "Metal"], { ghost: true });
				const n = box(id, "CeilingLight", [x - half[0], x + half[0]], r.grid ? [r.h - 0.05, r.h - 0.01] : [r.h - 0.2, r.h - 0.1], [z - half[1], z + half[1]], [[250, 250, 244], "Neon"], { ghost: true, attrs: r.grid && { Troffer: true } });
				// Real lights cost frames, so only every other panel gets one
				if ((i + j) % 2 === 0) K.child(n, { Name: "Glow", ClassName: "PointLight", Properties: { Color: r.warm ? [1, 0.9, 0.76] : [1, 0.97, 0.92], Range: r.glow || Math.min(34, Math.max(16, r.h * 1.7)), Brightness: r.bright || (r.grid ? 0.32 : 0.55), Shadows: false } });
			}
		}
	}

	// ---------------------------------------------------------------- openings
	// Trim on both faces of the wall. Returns the middle of the wall's thickness
	function frame(o) {
		const t = o.outer > 0 ? [o.t - SKIN, o.t + EXT] : o.outer < 0 ? [o.t - EXT, o.t + SKIN] : [o.t - SKIN, o.t + SKIN];
		if (!spec.ext && o.outer) t[o.outer > 0 ? 1 : 0] = o.t + o.outer * SKIN;
		const d = [t[0] - 0.12, t[1] + 0.12], lo = o.sill || 0, c = [o.trim || COL.dark, "Metal"], a = o.at - o.w / 2, b = o.at + o.w / 2;
		slab("Trim", "Frame", o.axis, [a, a + 0.25], [lo, o.h], d, c, { ghost: true });
		slab("Trim", "Frame", o.axis, [b - 0.25, b], [lo, o.h], d, c, { ghost: true });
		slab("Trim", "Frame", o.axis, [a + 0.25, b - 0.25], [o.h - 0.25, o.h], d, c, { ghost: true });
		if (lo) slab("Trim", "Sill", o.axis, [a + 0.25, b - 0.25], [lo, lo + 0.2], d, c, { ghost: true });
		else if (o.outer) slab("Trim", "Threshold", o.axis, [a, b], [-0.9, 0], o.outer > 0 ? [o.t, o.t + EXT] : [o.t - EXT, o.t], [[120, 122, 124], "Concrete"]);
		return (t[0] + t[1]) / 2;
	}

	// One Model tagged "Door" per door. The colliding part of each leaf is named Slab, and its Hinge attribute says which end
	// (local x) it turns on or slides toward.
	//   style: steel | glass | wood | roll | bars       access: "public" or team ids like "GPD,OCSO"
	//   free: 1 or -1, the side of the wall (toward + or - t) anyone can open it from, so nobody gets locked in
	function door(o, t) {
		const style = o.style || "steel", move = style === "roll" ? "roll" : style === "bars" || o.slide ? "slide" : "swing";
		const mdl = { Name: "Door", ClassName: "Model", Properties: { Tags: ["Door"] }, Children: [] };
		mdl.attributes = { Move: move, Style: style, Access: o.access || "public", Auto: style !== "bars", Reach: o.reach || (style === "roll" ? 26 : o.slide ? 10 : 7) };
		if (o.startOpen) mdl.attributes.StartOpen = true;
		G("Doors").Children.push(mdl);
		// local x runs along the wall. On a z wall the frame is turned, which points local z toward -t, so Free flips with it
		const onX = o.axis === "x", mid = onX ? at(base, [o.at, 0, t]) : at(base, [t, 0, o.at], rot("y", -90));
		if (o.free) mdl.attributes.Free = onX ? o.free : -o.free;
		const put = (name, leaf, size, v, color, mat, x = {}) => world(() => part(mdl, name, size, at(mid, v, x.r), color, mat, { flat: true, ghost: true, ...x, attrs: { Leaf: leaf, ...(x.attrs || {}) } }));
		const w = o.w - 0.5, h = o.h - 0.25, pair = style !== "roll" && (o.leaves || (o.w > 6.5 ? 2 : 1)) === 2, lw = pair ? w / 2 : w;
		for (const s of pair ? [-1, 1] : [o.hinge || -1]) {
			const L = s > 0 ? 2 : 1, cx = pair ? (s * lw) / 2 : 0, real = { ghost: false, attrs: { Hinge: s } };
			if (style === "glass") {
				put("Slab", L, [lw - 0.05, h, 0.25], [cx, h / 2, 0], [156, 186, 200], "Glass", { ...real, clear: 0.55 });
				for (const y of [0.35, h - 0.25]) put("Rail", L, [lw - 0.05, 0.5, 0.35], [cx, y, 0], COL.dark, "Metal");
				for (const k of [-1, 1]) put("Rail", L, [0.25, h - 1, 0.34], [cx + k * (lw / 2 - 0.15), h / 2, 0], COL.dark, "Metal");
				if (!o.slide) put("Handle", L, [0.18, 2.2, 0.9], [cx - s * (lw / 2 - 0.6), 3.9, 0], COL.steel, "Metal");
			} else if (style === "roll") {
				const c = o.color || [182, 186, 190];
				put("Slab", 1, [w, h, 0.4], [0, h / 2, 0], c, "Metal", real);
				for (let y = 1.6; y < h; y += 1.6) put("Rib", 1, [w, 0.14, 0.56], [0, y, 0], c.map((v) => v * 0.72), "Metal");
				if (o.vision) for (let x = -w / 2 + 2; x < w / 2 - 1; x += 3.4) put("Vision", 1, [2.4, 1.1, 0.6], [x, 7.2, 0], COL.glass, "Glass");
			} else if (style === "bars") {
				put("Slab", L, [lw, h, 0.3], [cx, h / 2, 0], COL.steel, "SmoothPlastic", { ...real, clear: 1 });
				for (let x = -lw / 2 + 0.2; x <= lw / 2; x += 0.7) put("Bar", L, [h, 0.22, 0.22], [cx + x, h / 2, 0], COL.steel, "Metal", { shape: "Cylinder", r: rot("z", 90) });
				for (const y of [0.2, 3.9, h - 0.2]) put("Rail", L, [lw, 0.35, 0.3], [cx, y, 0], COL.grey, "Metal");
				put("Lock", L, [0.8, 1.1, 0.5], [cx - s * (lw / 2 - 0.5), 3.9, 0], COL.dark, "Metal");
			} else {
				const wood = style === "wood";
				put("Slab", L, [lw - 0.04, h, 0.3], [cx, h / 2, 0], o.color || (wood ? COL.walnut : COL.grey), wood ? "Wood" : "Metal", real);
				if (o.vision !== false) put("Vision", L, [0.7, 2.4, 0.36], [cx - s * (lw / 2 - 1), 5.6, 0], COL.glass, "Glass");
				put("KickPlate", L, [lw - 0.4, 0.9, 0.34], [cx, 0.6, 0], COL.steel, "Metal");
				put("Handle", L, [0.9, 0.18, 0.8], [cx - s * (lw / 2 - 0.7), 3.5, 0], COL.steel, "Metal");
			}
		}
		doors.push({ p: mid.p, o });
	}

	function fillOpenings() {
		for (const o of openings) {
			const t = frame(o), s = [o.at - o.w / 2 + 0.25, o.at + o.w / 2 - 0.25];
			if (o.kind === "window") {
				slab("Trim", "Pane", o.axis, s, [(o.sill || 0) + 0.2, o.h - 0.25], [t - 0.08, t + 0.08], [o.tint || COL.glass, "Glass"], { clear: o.clear ?? 0.6 });
				const n = Math.max(1, Math.round(o.w / 6));
				for (let i = 1; i < n; i++) { const u = o.at - o.w / 2 + (i * o.w) / n; slab("Trim", "Mullion", o.axis, [u - 0.1, u + 0.1], [o.sill || 0, o.h - 0.25], [t - 0.2, t + 0.2], [o.trim || COL.dark, "Metal"], { ghost: true }); }
			} else if (o.kind === "bars") {
				for (let u = s[0] + 0.3; u < s[1]; u += 0.7) slab("Trim", "Bar", o.axis, [u - 0.11, u + 0.11], [0, o.h - 0.25], [t - 0.11, t + 0.11], [COL.steel, "Metal"], { ghost: true });
				for (const y of [0.2, 3.9, o.h - 0.5]) slab("Trim", "Rail", o.axis, s, [y - 0.17, y + 0.17], [t - 0.15, t + 0.15], [COL.grey, "Metal"], { ghost: true });
				slab("Trim", "BarBlock", o.axis, s, [0, o.h - 0.25], [t - 0.15, t + 0.15], [COL.steel, "Metal"], { clear: 1 });
			} else if (o.kind === "door") door(o, t);
			if (o.label) for (const k of [-1, 1]) if (o.outer !== k) {
				const p = o.t + k * (SKIN + 0.1);
				sign(o.axis === "x" ? o.at : p, o.h + 0.8, o.axis === "x" ? p : o.at, o.axis === "x" ? [0, k] : [k, 0], [Math.max(3.4, o.label.length * 0.62 + 1), 1], o.label);
			}
		}
	}

	// ---------------------------------------------------------------- furniture
	// A spot on the floor facing local direction d. Pieces put their front at local -z
	const spotAt = (x, z, d, y = 0) => { const l = look([x, y, z], d); return at(base, l.p, l.r); };
	function sign(x, y, z, d, size, text, o = {}) {
		return world(() => face(part(G("Signs"), "Sign", [size[0], size[1], 0.12], spotAt(x, z, d, y), o.back || COL.navy, "SmoothPlastic", { flat: true, ghost: true }), text, o.color || [255, 255, 255], { max: o.max || 80, glow: o.glow, pps: o.pps || 50 }));
	}
	// One piece of furniture = one Folder with a PropId, so an uploaded mesh can take its place later while its boxes keep colliding.
	// At is where the mesh goes: x, y, z, then the facing direction
	function piece(id, x, z, d, build, y = 0) {
		const f = spotAt(x, z, d, y), g = { Name: id, ClassName: "Folder", Children: [], attributes: { PropId: id, At: { Vector3: f.p.map(K.R) }, Facing: { Vector3: [K.R(-f.r[0][2]), 0, K.R(-f.r[2][2])] } } };
		G("Furniture").Children.push(g);
		const from = K.parts.length;
		build((name, size, v, color, mat, o = {}) => world(() => part(g, name, size, at(f, v, o.r), color, mat, { flat: true, ...o })));
		for (const q of K.parts.slice(from)) if (!q.o.ghost) furniture.push({ id, at: [x, z], q });
		return f;
	}
	// Furniture has to sit inside one room and leave 3 studs clear on both sides of every doorway
	function checkFurniture() {
		const inv = K.M, t = base.r, problems = [];
		const local = (p) => { const v = p.map((q, i) => q - base.p[i]); return inv.vec([0, 1, 2].map((i) => [t[0][i], t[1][i], t[2][i]]), v); };
		for (const { id, at: spot, q } of furniture) {
			const c = []; for (const a of [-0.5, 0.5]) for (const b of [-0.5, 0.5]) for (const e of [-0.5, 0.5]) c.push(local(at(q.f, [a * q.size[0], b * q.size[1], e * q.size[2]]).p));
			const X = [Math.min(...c.map((v) => v[0])), Math.max(...c.map((v) => v[0]))], Z = [Math.min(...c.map((v) => v[2])), Math.max(...c.map((v) => v[2]))], Y = [Math.min(...c.map((v) => v[1])), Math.max(...c.map((v) => v[1]))];
			if (!Object.values(rooms).some((r) => X[0] > r.x[0] + 0.2 && X[1] < r.x[1] - 0.2 && Z[0] > r.z[0] + 0.2 && Z[1] < r.z[1] - 0.2 && Y[1] < r.h + 0.1)) problems.push(`${id} at ${spot} is in a wall`);
			for (const o of openings) if (o.kind === "door" || o.kind === "open") {
				const s = [o.at - o.w / 2, o.at + o.w / 2], d = [o.t - 3, o.t + 3], [A, B] = o.axis === "x" ? [X, Z] : [Z, X];
				if (A[0] < s[1] && A[1] > s[0] && B[0] < d[1] && B[1] > d[0] && Y[0] < 7) problems.push(`${id} at ${spot} blocks the ${o.label || o.style || o.kind} doorway at ${o.at} on ${o.axis} ${o.t}`);
			}
		}
		return [...new Set(problems)].map((m) => spec.name + ": " + m);
	}
	const it = {
		FLOOR, COL, spec, box, sign, piece, spotAt,
		rooms: (list) => {
			for (const [id, q] of Object.entries(list)) {
				rooms[id] = { h: spec.ceiling || 13, floor: "tile", wall: "white", ...q };
				for (const k of ["x", "z"]) { bounds[k][0] = Math.min(bounds[k][0], q[k][0]); bounds[k][1] = Math.max(bounds[k][1], q[k][1]); }
			}
		},
		opening: (o) => openings.push({ kind: "door", w: 5, h: 8.4, ...o }),
		door: (o, t) => door({ kind: "door", w: 5, h: 8.4, outer: 0, ...o }, t), // a door with no wall of ours around it
		build: () => { walls(); floorsAndLids(); fillOpenings(); },
		// Invisible spot for game code, tagged unless o.name says it is found by name
		hook: (tag, x, y, z, size, attrs, o = {}) => world(() => part(o.group || G("Hooks"), o.name || tag, size, at(base, [x, y, z]), [255, 0, 255], "SmoothPlastic", { ghost: true, noquery: true, flat: true, clear: 1, tags: o.name ? undefined : [tag], attrs })),
		worldOf: (x, z) => { const p = at(base, [x, 0, z]).p; return [p[0], p[2]]; },
	};
	it.prop = require("./furniture.js")(it);
	all.push({ spec, rooms, openings, doors, checkFurniture });
	return it;
}

const totals = () => ({ interiors: all.length, rooms: all.reduce((n, b) => n + Object.keys(b.rooms).length, 0), doors: all.reduce((n, b) => n + b.doors.length, 0), problems: all.flatMap((b) => b.checkFurniture()) });

module.exports = { interior, totals, FLOOR, COL, all };
