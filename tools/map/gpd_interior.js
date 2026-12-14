// GPD HQ ground floor: hollow shell, rooms, furniture and doors. Called by downtown_places.js, which draws the facade.
// Everything here is in studs from the middle of the building: x+ is Main St (front doors), z+ is the patrol lot.
// Heights are above the finished floor. Upper floors stay solid until they get built.
const B = require("./build_downtown.js");
const { K } = B;
const { look, at, rot, part, face, I } = K;

const HX = 208 / 3, HZ = 60; // half the footprint
const FLOOR = 0.62; // world height, level with the patrol lot so cars drive straight in
const CEILING = 14.2, SLAB = 17, TOP = 54.5; // room ceiling, underside of the solid upper floors, top of the walls
const LOBBY = { x: 31.5, z: 20.5, top: 37 }; // the lobby is two stories high
// Roll doors on the lot side, [middle x, sign]. Shared with the facade.
const ROLL = [[40, "GARAGE 1"], [32 / 3, "GARAGE 2"], [-56 / 3, "SALLY PORT"]];
const ROLL_W = 24, ROLL_H = 14.6;
const FRONT = 50 / 3, FRONT_TOP = 36.6; // half width and top of the glass front
// Real windows (the rest of the facade glass sits on solid wall), middle of each, in studs
const WINDOWS = { N: [-30.8, 0, 15.4, 46.2, 61.6], E: [-52.5, -37.5, 37.5, 52.5], S: [61.6] };
const WIN = { half: 4.27, lo: 4.1, hi: 13.95 };

const COL = {
	brick: [128, 66, 52], wall: [178, 181, 178], navy: [24, 38, 72], blue: [46, 72, 124], gold: [196, 160, 70], stone: [214, 206, 190],
	concrete: [122, 123, 122], tile: [150, 152, 150], carpet: [112, 124, 146], seat: [84, 116, 176], dark: [38, 42, 48], steel: [150, 154, 158], grey: [104, 110, 118],
	wood: [126, 90, 60], white: [206, 207, 203], screen: [30, 62, 104], yellow: [230, 186, 50], red: [176, 44, 40], box: [176, 138, 94], green: [66, 110, 62],
};

function build(cx, cz) {
	const b = K.group("GPD HQ Interior", K.G("Buildings"));
	const groups = {};
	const G = (n) => groups[n] || (groups[n] = K.group(n, b));
	const W = (x, y, z) => [cx + x, FLOOR + y, cz + z];
	// Box from corner to corner
	const box = (g, name, x, y, z, color, mat, o = {}) =>
		part(G(g), name, [x[1] - x[0], y[1] - y[0], z[1] - z[0]], { p: W((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2), r: I }, color, mat, o);
	// Furniture: f is a spot on the floor facing a direction (local -z is forward)
	const spot = (x, z, d) => look(W(x, 0, z), d);
	const bit = (g, name, f, size, v, color, mat, o = {}) => part(G(g), name, size, at(f, v, o.r), color, mat, { flat: true, ...o });
	const sign = (g, x, y, z, d, size, text, o = {}) =>
		face(part(G(g), "Sign", [size[0], size[1], 0.15], look(W(x, y, z), d), o.back || COL.navy, "SmoothPlastic", { flat: true, ghost: true }), text, o.color || [255, 255, 255], { max: 90, glow: o.glow });

	// A wall along x or z with holes in it. holes: {a, b, lo, hi}
	function wall(g, name, axis, t, span, y, holes, color, mat) {
		const put = (a, c, lo, hi) => {
			if (c - a < 0.02 || hi - lo < 0.02) return;
			if (axis === "x") box(g, name, [a, c], [lo, hi], t, color, mat);
			else box(g, name, t, [lo, hi], [a, c], color, mat);
		};
		let from = span[0];
		for (const h of [...holes].sort((p, q) => p.a - q.a)) {
			put(from, h.a, y[0], y[1]);
			put(h.a, h.b, y[0], h.lo);
			put(h.a, h.b, h.hi, y[1]);
			from = h.b;
		}
		put(from, span[1], y[0], y[1]);
	}
	const windows = (list) => list.map((m) => ({ a: m - WIN.half, b: m + WIN.half, lo: WIN.lo, hi: WIN.hi }));
	const door = (m, w = 5, hi = 8.2) => ({ a: m - w / 2, b: m + w / 2, lo: 0, hi });

	// ------------------------------------------------------------ shell
	const solidUp = (x, z, y0, o) => box("Shell", "UpperFloors", x, [y0, TOP], z, COL.brick, "Brick", o);
	solidUp([-HX, LOBBY.x], [-HZ, HZ], SLAB, { tags: ["EssentialFacility"] });
	solidUp([LOBBY.x, HX], [-HZ, -LOBBY.z], SLAB);
	solidUp([LOBBY.x, HX], [LOBBY.z, HZ], SLAB);
	solidUp([LOBBY.x, HX], [-LOBBY.z, LOBBY.z], LOBBY.top);
	const skin = (axis, sideSign, span, top, holes, inner = COL.wall) => {
		const h = axis === "x" ? HZ : HX;
		const layer = (a, c) => (sideSign > 0 ? [h - c, h - a] : [-h + a, -h + c]);
		wall("Shell", "OuterWall", axis, layer(0, 0.9), span, [-0.2, top], holes, COL.brick, "Brick");
		wall("Shell", "InnerWall", axis, layer(0.9, 1.5), span, [0, top], holes, inner, "SmoothPlastic");
	};
	skin("x", -1, [-HX, HX], SLAB, windows(WINDOWS.N));
	skin("z", -1, [-HZ, HZ], SLAB, []);
	skin("x", 1, [-HX, HX], SLAB, [...ROLL.map(([m]) => door(m, ROLL_W, ROLL_H)), ...windows(WINDOWS.S)], COL.concrete);
	skin("z", 1, [-HZ, -LOBBY.z], SLAB, windows(WINDOWS.E.filter((m) => m < 0)));
	skin("z", 1, [-LOBBY.z, LOBBY.z], LOBBY.top, [door(0, FRONT * 2, FRONT_TOP)]);
	skin("z", 1, [LOBBY.z, HZ], SLAB, windows(WINDOWS.E.filter((m) => m > 0)), COL.concrete);

	// floors (top at 0). Each area has its own finish, none overlap
	const floor = (g, x, z, color, mat) => box(g, "Floor", x, [-0.9, 0], z, color, mat, { flat: true });
	const X0 = -HX + 1, X1 = HX - 1, Z0 = -HZ + 1, Z1 = HZ - 1;
	floor("Lobby", [LOBBY.x, 78.2], [-FRONT, FRONT], COL.tile, "Marble");
	floor("Lobby", [LOBBY.x, X1], [-LOBBY.z, -FRONT], COL.tile, "Marble");
	floor("Lobby", [LOBBY.x, X1], [FRONT, LOBBY.z], COL.tile, "Marble");
	floor("Briefing", [LOBBY.x, X1], [Z0, -LOBBY.z], COL.carpet, "Fabric");
	floor("Office", [-12, LOBBY.x], [Z0, -5], COL.carpet, "Fabric");
	floor("Sergeant", [-36.5, -12], [Z0, -36], COL.carpet, "Fabric");
	floor("Lockers", [-36.5, -12], [-36, -5], COL.tile, "SmoothPlastic");
	floor("Hall", [-36.5, LOBBY.x], [-5, 5], COL.tile, "SmoothPlastic");
	floor("Hall", [-36.5, LOBBY.x], [5, LOBBY.z], COL.concrete, "Concrete");
	floor("Custody", [X0, -36.5], [Z0, Z1 + 0.5], COL.concrete, "Concrete");
	floor("Garage", [-36.5, X1], [LOBBY.z, HZ + 0.6], COL.concrete, "Concrete");

	// ceilings
	const lid = (x, z) => box("Shell", "Ceiling", x, [CEILING, CEILING + 0.4], z, COL.white, "SmoothPlastic", { flat: true });
	lid([X0, X1], [Z0, -LOBBY.z]);
	lid([X0, LOBBY.x], [-LOBBY.z, LOBBY.z]);
	lid([X0, -36.5], [LOBBY.z, Z1]);
	box("Garage", "Ceiling", [-36.5, X1], [16.2, SLAB], [LOBBY.z, Z1], COL.concrete, "Concrete", { flat: true });
	box("Lobby", "Ceiling", [LOBBY.x, X1], [36.6, 37], [-LOBBY.z, LOBBY.z], COL.white, "SmoothPlastic", { flat: true });

	// inside walls
	const T = 0.4; // half thickness
	const inX = (g, z, span, holes, top = CEILING, color = COL.wall) => wall(g, "Wall", "x", [z - T, z + T], span, [0, top], holes, color, "SmoothPlastic");
	const inZ = (g, x, span, holes, top = CEILING, color = COL.wall) => wall(g, "Wall", "z", [x - T, x + T], span, [0, top], holes, color, "SmoothPlastic");
	inZ("Lobby", LOBBY.x, [-LOBBY.z, LOBBY.z], [door(0)], 36.6);
	inX("Lobby", -LOBBY.z, [LOBBY.x, X1], [], 36.6);
	inX("Lobby", LOBBY.z, [LOBBY.x, X1], [], 36.6);
	inZ("Briefing", LOBBY.x, [Z0, -LOBBY.z], [door(-28, 6, 9)]);
	inX("Hall", -5, [-36.5, LOBBY.x], [door(-24), { a: -8, b: 3, lo: 3.4, hi: 9 }, door(12, 10, 9.5)]);
	inZ("Sergeant", -12, [Z0, -5], [door(-47), { a: -56, b: -51, lo: 3.4, hi: 8.2 }]);
	inX("Lockers", -36, [-36.5, -12], []);
	inZ("Custody", -36.5, [Z0, LOBBY.z], [door(-47), door(0)]);
	inZ("Garage", -36.5, [LOBBY.z, Z1], [door(29)], 16.2, COL.wall);
	inX("Hall", 5, [-36.5, LOBBY.x], [door(-21, 6, 9), door(0), door(25)]);
	inZ("Armory", -17, [5, LOBBY.z], []);
	inZ("Armory", 18, [5, LOBBY.z], []);
	inX("Garage", LOBBY.z, [-36.5, LOBBY.x], [door(25)], 16.2);
	inZ("Garage", -5, [LOBBY.z, Z1], [], 16.2, COL.concrete);
	inX("Custody", -5, [X0, -36.5], [door(-59), door(-43)]);
	inX("Custody", -31, [X0, -36.5], []);
	inZ("Custody", -50, [-31, -5], [{ a: -25, b: -11, lo: 3.4, hi: 8.6 }]);
	const pane = (g, x, y, z, clear = 0.6, color = [150, 180, 196]) => box(g, "Glass", x, y, z, color, "Glass", { clear, flat: true });
	pane("Hall", [-8, 3], [3.4, 9], [-5.1, -4.9]);
	pane("Sergeant", [-12.1, -11.9], [3.4, 8.2], [-56, -51]);
	pane("Custody", [-50.1, -49.9], [3.4, 8.6], [-25, -11], 0.35, [40, 52, 60]);
	// one navy stripe ties the public and hall walls together
	const stripe = (g, x, z) => box(g, "Stripe", x, [3.2, 3.8], z, COL.blue, "SmoothPlastic", { ghost: true, flat: true });
	stripe("Lobby", [32, X1 - 0.6], [-20.1, -20]);
	stripe("Lobby", [32, X1 - 0.6], [20, 20.1]);
	for (const [a, c] of [[-36, -24.2], [-17.8, -2.7], [2.7, 22.3], [27.7, 31]]) stripe("Hall", [a, c], [4.5, 4.6]);

	// ------------------------------------------------------------ lights: a glowing panel, with a real light on some of them
	function light(g, x, z, y, size, glow) {
		const n = box(g, "CeilingLight", [x - size[0] / 2, x + size[0] / 2], [y - 0.15, y], [z - size[1] / 2, z + size[1] / 2], [244, 246, 240], "Neon", { ghost: true, flat: true });
		if (glow) K.child(n, { Name: "Glow", ClassName: "PointLight", Properties: { Color: [1, 0.97, 0.9], Range: glow, Brightness: 0.2 } });
	}
	for (const [x, z] of [[42, -11], [42, 11], [58, -11], [58, 11]]) {
		box("Lobby", "LampRod", [x - 0.1, x + 0.1], [22, 36.6], [z - 0.1, z + 0.1], COL.dark, "Metal", { ghost: true, flat: true });
		light("Lobby", x, z, 22, [5, 5], 38);
	}
	for (const x of [42, 58]) for (const z of [-50, -32]) light("Briefing", x, z, CEILING, [6, 3], x === 42 ? 30 : 0);
	for (const x of [-2, 20]) for (const z of [-50, -32, -14]) light("Office", x, z, CEILING, [6, 3], (x < 0) === (z === -32) ? 30 : 0);
	light("Sergeant", -24, -47, CEILING, [6, 3], 26);
	light("Lockers", -24, -27, CEILING, [6, 3], 22);
	light("Lockers", -24, -13, CEILING, [6, 3], 22);
	for (const x of [-27, -6, 18]) light("Hall", x, 0, CEILING, [7, 2], x === -6 ? 0 : 24);
	light("Hall", -27, 12, CEILING, [5, 2], 18);
	light("Armory", 0, 13, CEILING, [8, 2.4], 24);
	light("Hall", 25, 13, CEILING, [4, 2], 16);
	light("Custody", -59, -18, CEILING, [5, 3], 20);
	light("Custody", -43, -18, CEILING, [4, 2]);
	light("Custody", -52, -45, CEILING, [8, 2.4], 26);
	light("Custody", -52, 8, CEILING, [8, 2.4], 28);
	light("Custody", -46, 40, CEILING, [2.4, 10], 28);
	for (const [x, g] of [[-20, 32], [10, 34], [32, 0], [52, 34]]) light("Garage", x, 40, 16.2, [3, 12], g);

	// ------------------------------------------------------------ doors
	// Just for looks (Kendrick's call): nothing collides, so people walk and cars drive straight through
	const leaf = (n, size, p, color, mat, o = {}) => part(G("Doors"), n, size, { p: W(...p), r: o.r || I }, color, mat, { flat: true, ghost: true, ...o });
	// Plain steel door with a small window, filling a doorway in a wall along the axis
	function steel(axis, t, m, label) {
		const s = (along, y, across) => (axis === "x" ? [along, y, across] : [across, y, along]);
		leaf("Door", s(5, 8.2, 0.4), s(m, 4.1, t), COL.grey, "Metal");
		leaf("DoorWindow", s(1.2, 2, 0.5), s(m - 1, 5.6, t), [150, 180, 196], "Glass", { refl: 0.1 });
		leaf("DoorHandle", s(0.3, 1.4, 0.7), s(m - 2, 3.6, t), COL.steel, "Metal");
		for (const k of [-1, 1]) sign("Doors", ...s(m, 9.1, t + k * 0.5), axis === "x" ? [0, k] : [k, 0], [5, 1], label);
	}
	steel("z", LOBBY.x, 0, "POLICE ONLY");
	steel("z", -36.5, 0, "CUSTODY");
	steel("z", -36.5, -47, "EVIDENCE");
	steel("z", -36.5, 29, "BOOKING");
	steel("x", 5, 0, "ARMORY");
	steel("x", LOBBY.z, 25, "GARAGE");
	for (const [m, label] of ROLL) {
		leaf("RollDoor", [ROLL_W, ROLL_H, 0.4], [m, ROLL_H / 2, HZ - 0.7], label === "SALLY PORT" ? [70, 76, 84] : [182, 186, 190], "Metal");
		for (let i = 1; i < 5; i++) leaf("DoorRib", [ROLL_W, 0.25, 0.7], [m, i * 2.9, HZ - 0.7], [120, 124, 128], "Metal");
	}
	for (const k of [-1, 1]) {
		leaf("FrontDoor", [0.3, 11.4, 6.2], [77.7, 5.8, k * 3.1], [120, 160, 184], "Glass", { clear: 0.45 });
		leaf("DoorRail", [0.4, 0.6, 6.2], [77.7, 0.4, k * 3.1], COL.dark, "Metal");
		leaf("DoorHandle", [0.6, 3, 0.25], [77.7, 4.4, k * 0.6], COL.steel, "Metal");
	}

	// ------------------------------------------------------------ furniture pieces
	// The seat is a real Seat, so people can sit
	function chair(g, x, z, d, color = [84, 90, 100]) {
		const f = spot(x, z, d);
		bit(g, "Seat", f, [2, 0.4, 2], [0, 1.7, 0], color, "Fabric", { cls: "Seat" });
		bit(g, "ChairBack", f, [2, 2, 0.3], [0, 3, 1], color, "Fabric", { ghost: true });
		bit(g, "ChairLeg", f, [0.5, 1.5, 0.5], [0, 0.75, 0], COL.steel, "Metal", { ghost: true });
	}
	function monitor(g, f, x, y, z) {
		bit(g, "MonitorStand", f, [0.8, 0.8, 0.6], [x, y + 0.4, z - 0.1], COL.dark, "SmoothPlastic", { ghost: true });
		bit(g, "Monitor", f, [2.4, 1.5, 0.2], [x, y + 1.4, z], COL.dark, "SmoothPlastic", { ghost: true });
		bit(g, "Screen", f, [2.2, 1.3, 0.05], [x, y + 1.4, z + 0.13], COL.screen, "Neon", { ghost: true });
	}
	// Desk with the worker sitting behind it (local +z) and facing forward
	function desk(g, x, z, d, w = 7) {
		const f = spot(x, z, d);
		bit(g, "DeskTop", f, [w, 0.3, 3.4], [0, 2.9, 0], COL.wood, "Wood");
		for (const k of [-1, 1]) bit(g, "DeskSide", f, [0.3, 2.75, 3.2], [k * (w / 2 - 0.3), 1.38, 0], COL.dark, "Metal");
		bit(g, "DeskFront", f, [w - 0.8, 2, 0.2], [0, 1.75, -1.4], COL.dark, "Metal");
		monitor(g, f, 0.4, 3.05, -0.7);
		bit(g, "Keyboard", f, [1.6, 0.1, 0.6], [0.4, 3.1, 0.6], COL.dark, "SmoothPlastic", { ghost: true });
		bit(g, "Papers", f, [1, 0.08, 1.3], [-w / 2 + 1.2, 3.1, 0.3], COL.white, "SmoothPlastic", { ghost: true });
		chair(g, f.p[0] - cx - d[0] * 2.8, f.p[2] - cz - d[1] * 2.8, d);
	}
	function cabinets(g, x, z, d, n) {
		const f = spot(x, z, d), w = 2;
		bit(g, "FileCabinet", f, [n * w, 5, 2], [0, 2.5, 0], COL.grey, "Metal");
		for (let i = 0; i < n; i++) for (const y of [0.9, 2.5, 4.1]) bit(g, "Drawer", f, [w - 0.2, 1.4, 0.1], [(i - (n - 1) / 2) * w, y, -1.03], [124, 130, 138], "Metal", { ghost: true });
	}
	function plant(g, x, z) {
		const f = spot(x, z, [1, 0]);
		bit(g, "Pot", f, [1.6, 1.8, 1.8], [0, 0.8, 0], COL.stone, "Concrete", { shape: "Cylinder", r: rot("z", 90) });
		bit(g, "Leaves", f, [3, 3.4, 3], [0, 3, 0], COL.green, "Grass", { shape: "Ball", ghost: true });
	}
	const screen = (g, x, y, z, d, w, h, text) => {
		const f = look(W(x, y, z), d);
		part(G(g), "ScreenFrame", [w + 0.5, h + 0.5, 0.2], f, COL.dark, "SmoothPlastic", { flat: true, ghost: true });
		face(part(G(g), "WallScreen", [w, h, 0.1], at(f, [0, 0, -0.14]), COL.screen, "SmoothPlastic", { flat: true, ghost: true }), text, [226, 234, 244], { glow: true, max: 80 });
	};
	const bench = (g, x, z, d, w) => {
		const f = spot(x, z, d);
		bit(g, "Bench", f, [w, 0.4, 1.8], [0, 1.7, 0], COL.wood, "Wood");
		for (const k of [-1, 1]) bit(g, "BenchLeg", f, [0.4, 1.5, 1.5], [k * (w / 2 - 0.8), 0.75, 0], COL.dark, "Metal");
	};
	// Steel shelf unit with boxes on it
	function shelf(g, x, z, d, w, item) {
		const f = spot(x, z, d);
		for (const k of [-1, 1]) bit(g, "ShelfSide", f, [0.2, 8, 2], [k * w / 2, 4, 0], COL.grey, "Metal");
		for (const [i, y] of [0.6, 3, 5.4].entries()) {
			bit(g, "Shelf", f, [w, 0.2, 2], [0, y, 0], COL.steel, "Metal");
			for (let k = 0; k < Math.floor(w / 2.4); k++) if ((k * 7 + i * 5 + Math.round(x)) % 4) bit(g, "ShelfBox", f, [1.8, 1.3, 1.5], [-w / 2 + 1.4 + k * 2.4, y + 0.75, 0], item || COL.box, "Cardboard", { ghost: true });
		}
	}

	// ------------------------------------------------------------ lobby
	{
		const g = "Lobby";
		// seal in the floor
		bit(g, "SealRing", spot(56, 0, [1, 0]), [0.06, 15, 15], [0, 0.02, 0], COL.gold, "SmoothPlastic", { shape: "Cylinder", ghost: true, r: rot("z", 90) });
		bit(g, "Seal", spot(56, 0, [1, 0]), [0.08, 13.6, 13.6], [0, 0.03, 0], COL.navy, "SmoothPlastic", { shape: "Cylinder", ghost: true, r: rot("z", 90) });
		face(bit(g, "SealStar", spot(56, 0, [-1, 0]), [10, 0.04, 10], [0, 0.08, 0], COL.navy, "SmoothPlastic", { ghost: true, clear: 1 }), "★", [232, 196, 96], { face: "Top", max: 150 });
		// back wall: name and badge above the staff door
		sign(g, 32.05, 17.5, 0, [1, 0], [26, 3], "GREENVILLE POLICE DEPARTMENT", { glow: true });
		bit(g, "BadgeRing", spot(32.1, 0, [0, 1]), [0.3, 9, 9], [0, 25.5, 0], COL.gold, "Metal", { shape: "Cylinder", ghost: true });
		bit(g, "BadgeDisc", spot(32.2, 0, [0, 1]), [0.3, 7.8, 7.8], [0, 25.5, 0], COL.navy, "SmoothPlastic", { shape: "Cylinder", ghost: true });
		face(part(G(g), "BadgeStar", [6.4, 6.4, 0.1], look(W(32.45, 25.5, 0), [1, 0]), COL.navy, "SmoothPlastic", { ghost: true, flat: true, clear: 1 }), "★", [232, 196, 96], { max: 150 });
		// front desk, north of the staff door
		const f = spot(41, -11.5, [1, 0]);
		bit(g, "FrontDesk", f, [13, 3.4, 2], [0, 1.7, 0], COL.navy, "SmoothPlastic", { flat: false });
		bit(g, "DeskCounter", f, [13.6, 0.3, 3], [0, 3.55, -0.2], COL.stone, "Marble");
		bit(g, "DeskTrim", f, [13.1, 0.3, 0.1], [0, 0.6, -1.05], COL.gold, "Metal", { ghost: true });
		face(bit(g, "DeskSign", f, [8, 1.2, 0.1], [0, 2.2, -1.06], COL.navy, "SmoothPlastic", { ghost: true }), "FRONT DESK", [255, 255, 255], { max: 90 });
		bit(g, "DeskSide", f, [1.8, 3.4, 5], [5.6, 1.7, 3.5], COL.navy, "SmoothPlastic");
		monitor(g, f, -3, 3.7, 0.2);
		monitor(g, f, 2, 3.7, 0.2);
		for (const z of [-14.5, -9.5]) chair(g, 37.8, z, [1, 0]);
		sign(g, 45, 9, -19.95, [0, 1], [11, 1.6], "INFORMATION AND REPORTS");
		// waiting area
		for (const z of [9.5, 12.5, 15.5]) for (const x of [43, 49]) chair(g, x, z, x === 43 ? [1, 0] : [-1, 0], COL.seat);
		bit(g, "CoffeeTable", spot(46, 12.5, [1, 0]), [5, 1.4, 2], [0, 0.7, 0], COL.wood, "Wood");
		screen(g, 46, 8.5, 19.95, [0, -1], 9, 4.6, "WELCOME\nEmergencies: call 911");
		plant(g, 35, 17);
		plant(g, 64.5, -17);
		plant(g, 64.5, 17);
		for (const z of [-4.5, 4.5]) {
			const s = spot(36.5, z, [1, 0]);
			bit(g, "FlagPole", s, [12, 0.25, 0.25], [0, 6, 0], COL.gold, "Metal", { shape: "Cylinder", ghost: true, r: rot("z", 90) });
			bit(g, "Flag", s, [0.5, 5, 1.6], [0, 9, 0.6], z < 0 ? [40, 66, 140] : COL.navy, "Fabric", { ghost: true });
		}
	}
	// ------------------------------------------------------------ briefing room: everyone faces the screen on the lobby side
	{
		const g = "Briefing";
		for (const z of [-53, -47, -41]) for (const x of [40, 44.5, 49, 53.5, 58]) chair(g, x, z, [0, 1], COL.seat);
		screen(g, 49.5, 8.2, -21, [0, -1], 16, 7, "BRIEFING\nGreenville Police");
		const f = spot(40, -27, [0, -1]);
		bit(g, "Podium", f, [2.6, 3.8, 1.8], [0, 1.9, 0], COL.wood, "Wood");
		bit(g, "PodiumTop", f, [3, 0.25, 2.2], [0, 3.95, 0], COL.dark, "SmoothPlastic", { ghost: true });
		const t = spot(64, -27, [-1, 0]);
		bit(g, "CoffeeBar", t, [7, 3.2, 2.2], [0, 1.6, -0.8], COL.dark, "Wood");
		bit(g, "CoffeeMaker", t, [1.4, 1.8, 1.2], [-1.6, 4.1, -0.8], COL.steel, "Metal", { ghost: true });
		for (const k of [0.6, 1.3, 2]) bit(g, "Cup", t, [0.5, 0.4, 0.4], [k, 3.45, -0.8], COL.white, "SmoothPlastic", { ghost: true, shape: "Cylinder", r: rot("z", 90) });
		sign(g, 31, 10, -28, [-1, 0], [8, 1.2], "BRIEFING ROOM");
	}
	// ------------------------------------------------------------ open office
	{
		const g = "Office";
		for (const x of [0, 20]) for (const z of [-46, -31]) {
			desk(g, x - 3.8, z, [0, 1]);
			desk(g, x + 3.8, z, [0, 1]);
			bit(g, "Divider", spot(x, z + 2, [0, 1]), [15, 4.6, 0.3], [0, 2.3, 0], COL.blue, "Fabric");
		}
		cabinets(g, 27, -6.6, [0, -1], 4);
		const t = spot(-9, -14, [1, 0]);
		bit(g, "Copier", t, [3.4, 3.6, 2.6], [0, 1.8, 0], COL.white, "SmoothPlastic");
		bit(g, "CopierTop", t, [3.2, 0.5, 2.4], [0, 3.85, 0], COL.dark, "SmoothPlastic", { ghost: true });
		// case board
		const f = look(W(-11.5, 7.2, -30), [1, 0]);
		part(G(g), "CaseBoard", [12, 5.6, 0.2], f, [186, 150, 106], "Cardboard", { flat: true, ghost: true });
		for (const [i, v] of [[-4.6, 1.4], [-1.8, -0.9], [1.4, 1.2], [4.4, -0.8], [4.2, 1.6], [-4.4, -1.4]].entries())
			part(G(g), "BoardNote", [1.5, 1.8, 0.1], at(f, [...v, -0.14]), i % 2 ? COL.white : [240, 226, 150], "SmoothPlastic", { flat: true, ghost: true });
		plant(g, 28.5, -56);
		plant(g, -9, -56);
		sign(g, 12, 10.6, -4.45, [0, 1], [9, 1.2], "PATROL OFFICE");
	}
	// ------------------------------------------------------------ sergeant and evidence
	{
		const g = "Sergeant";
		desk(g, -27, -47, [1, 0], 8);
		for (const z of [-49, -45]) chair(g, -22, z, [-1, 0], COL.seat);
		cabinets(g, -31, -37.5, [0, -1], 3);
		plant(g, -15, -56);
		sign(g, -11.45, 9.1, -47, [1, 0], [5, 1], "SERGEANT");
		for (const z of [-54, -50.5, -42, -38.5]) shelf("Custody", -57, z + 0.6, [0, 1], 16);
		const t = spot(-40.5, -54, [-1, 0]);
		bit("Custody", "EvidenceTable", t, [7, 0.3, 3], [0, 3, 0], COL.steel, "Metal");
		for (const k of [-1, 1]) bit("Custody", "TableLeg", t, [0.3, 2.9, 2.6], [k * 3.2, 1.45, 0], COL.steel, "Metal");
		for (const k of [-1.8, 0.4]) bit("Custody", "EvidenceBag", t, [1.4, 0.4, 1], [k, 3.35, 0], COL.box, "Fabric", { ghost: true });
	}
	// ------------------------------------------------------------ locker room
	{
		const g = "Lockers";
		for (const [x, d] of [[-35, 1], [-13.5, -1]]) {
			const f = spot(x, -20, [d, 0]);
			bit(g, "LockerBank", f, [28, 7.2, 2], [0, 3.6, 0], COL.navy, "Metal");
			for (let i = 0; i < 10; i++) {
				const u = -12.6 + i * 2.8;
				bit(g, "LockerDoor", f, [2.6, 6.8, 0.1], [u, 3.6, -1.04], COL.blue, "Metal", { ghost: true });
				bit(g, "LockerHandle", f, [0.2, 0.9, 0.2], [u + 0.9, 3.8, -1.15], COL.steel, "Metal", { ghost: true });
			}
		}
		bench(g, -24.2, -20, [1, 0], 14);
		// uniform rack. The Clothing Locker menu opens from here (system 6)
		const f = spot(-24.2, -34.2, [0, 1]);
		bit(g, "UniformRack", f, [12, 8.2, 0.3], [0, 4.1, 1.1], COL.wood, "Wood");
		bit(g, "RackRail", f, [12, 0.25, 0.25], [0, 7, 0], COL.steel, "Metal", { ghost: true });
		for (const [i, c] of [COL.navy, COL.navy, [40, 48, 66], COL.dark, COL.dark, [72, 80, 60], COL.navy].entries()) bit(g, "Uniform", f, [1.1, 3.6, 1.6], [-4.5 + i * 1.5, 5, 0], c, "Fabric", { ghost: true });
		bit(g, "BootShelf", f, [12, 0.3, 1.8], [0, 1.4, 0.2], COL.steel, "Metal");
		for (const k of [-4, -2, 0, 2, 4]) bit(g, "Boots", f, [1, 0.9, 1.3], [k, 2, 0.2], COL.dark, "Leather", { ghost: true });
		sign(g, -24.2, 10, -35.4, [0, 1], [10, 1.4], "UNIFORMS");
		sign(g, -24, 9.1, -4.45, [0, 1], [6, 1], "LOCKER ROOM");
	}
	// ------------------------------------------------------------ hall, stairs, gear passage
	{
		const g = "Hall";
		// first flight up, shut off until the upper floors exist
		for (let i = 0; i < 9; i++) box(g, "Stair", [-24.5 - i * 1.2, -23.3 - i * 1.2], [0, 0.8 * (i + 1)], [12.5, 20], COL.concrete, "Concrete", { flat: true });
		box(g, "Landing", [-36, -34.1], [0, 7.2], [12.5, 20], COL.concrete, "Concrete", { flat: true });
		box(g, "StairRail", [-23.4, -23.1], [0, 3.6], [12.5, 20], COL.yellow, "Metal");
		sign(g, -22.95, 2.6, 16.2, [1, 0], [5.5, 1.4], "UPPER FLOORS CLOSED", { back: COL.yellow, color: [20, 20, 20] });
		box(g, "StairWall", [-36, -23.3], [0, 3.6], [12, 12.5], COL.wall, "SmoothPlastic");
		sign(g, -21, 10, 5.55, [0, -1], [5, 1], "STAIRS");
		sign(g, -21, 10, 4.45, [0, -1], [5, 1], "STAIRS");
		const t = spot(19.6, 13, [1, 0]);
		bit(g, "RadioShelf", t, [9, 0.3, 1.8], [0, 4, 0], COL.steel, "Metal");
		for (let i = 0; i < 6; i++) bit(g, "Radio", t, [0.6, 1.4, 0.5], [-3.6 + i * 1.45, 4.85, 0], COL.dark, "SmoothPlastic", { ghost: true });
		sign(g, 18.55, 7.6, 13, [1, 0], [8, 1.1], "RADIOS");
	}
	// ------------------------------------------------------------ armory
	{
		const g = "Armory";
		const f = spot(0, 19.4, [0, -1]);
		bit(g, "GunRack", f, [24, 7.4, 0.4], [0, 4.6, 0.4], COL.dark, "Metal");
		for (let i = 0; i < 9; i++) {
			const u = -10.4 + i * 2.6;
			bit(g, "RifleBody", f, [0.35, 2.6, 0.5], [u, 4.6, -0.1], [24, 26, 30], "Metal", { ghost: true });
			bit(g, "RifleBarrel", f, [0.18, 1.6, 0.18], [u, 6.6, -0.1], [24, 26, 30], "Metal", { ghost: true });
			bit(g, "RifleStock", f, [0.35, 1.2, 0.7], [u, 2.8, -0.1], [46, 48, 52], "SmoothPlastic", { ghost: true });
		}
		const t = spot(5, 12, [0, -1]);
		bit(g, "ArmoryCounter", t, [14, 3.2, 2.4], [0, 1.6, 0], COL.grey, "Metal");
		bit(g, "CounterTop", t, [14.4, 0.2, 2.8], [0, 3.3, 0], COL.dark, "SmoothPlastic");
		for (const k of [-4, 0, 4]) bit(g, "GearCase", t, [2.6, 0.7, 1.6], [k, 3.75, 0], [28, 30, 34], "SmoothPlastic", { ghost: true });
		shelf(g, -15.4, 13, [1, 0], 12, [66, 76, 60]);
		const v = spot(16.6, 13, [-1, 0]);
		for (const k of [-4, 0, 4]) {
			bit(g, "Vest", v, [2.2, 2.8, 1], [k, 5.2, 0.2], COL.navy, "Fabric", { ghost: true });
			bit(g, "VestPeg", v, [0.3, 0.3, 1.2], [k, 6.7, 0.4], COL.steel, "Metal", { ghost: true });
		}
	}
	// ------------------------------------------------------------ custody: interview, booking, cells
	{
		const g = "Custody";
		const t = spot(-59, -18, [0, 1]);
		bit(g, "InterviewTable", t, [6, 0.3, 3.4], [0, 2.9, 0], COL.steel, "Metal");
		bit(g, "TableBase", t, [1.2, 2.75, 1.2], [0, 1.4, 0], COL.dark, "Metal");
		chair(g, -59, -21.6, [0, 1]);
		for (const x of [-61, -57]) chair(g, x, -14.4, [0, -1]);
		bit(g, "Camera", spot(-66.8, -29.8, [1, 0]), [0.8, 0.8, 1.2], [0, 12.6, 0], COL.dark, "SmoothPlastic", { ghost: true });
		sign(g, -59, 9.1, -4.45, [0, 1], [6, 1], "INTERVIEW");
		sign(g, -43, 9.1, -4.45, [0, 1], [6, 1], "OBSERVATION");
		const o = spot(-46.5, -18, [-1, 0]);
		bit(g, "ViewingDesk", o, [10, 0.3, 2.2], [0, 2.9, -1.6], COL.dark, "Wood");
		for (const k of [-1, 1]) bit(g, "DeskLeg", o, [0.3, 2.75, 2], [k * 4.6, 1.4, -1.6], COL.dark, "Metal");
		for (const z of [-20.5, -15.5]) chair(g, -44.6, z, [-1, 0]);

		// booking desk, officer on the north side
		const f = spot(-50, 8, [0, 1]);
		bit(g, "BookingDesk", f, [14, 3.4, 2], [0, 1.7, 0], COL.navy, "SmoothPlastic", { flat: false });
		bit(g, "BookingCounter", f, [14.6, 0.3, 3], [0, 3.55, -0.2], COL.steel, "Metal");
		face(bit(g, "DeskSign", f, [8, 1.2, 0.1], [0, 2.2, -1.06], COL.navy, "SmoothPlastic", { ghost: true }), "BOOKING", [255, 255, 255], { max: 90 });
		monitor(g, f, -3.5, 3.7, 0.2);
		monitor(g, f, 1, 3.7, 0.2);
		bit(g, "PrintScanner", f, [1.4, 0.6, 1.4], [5, 4, -0.2], COL.dark, "SmoothPlastic", { ghost: true });
		for (const x of [-53.5, -49]) chair(g, x, 4.6, [0, 1]);
		// photo wall: height lines
		const h = look(W(-67.6, 5, 12.5), [1, 0]);
		part(G(g), "PhotoWall", [6, 7, 0.1], h, COL.white, "SmoothPlastic", { flat: true, ghost: true });
		for (const y of [-2, -1, 0, 1, 2, 3]) part(G(g), "HeightLine", [6, 0.08, 0.05], at(h, [0, y, -0.08]), COL.dark, "SmoothPlastic", { flat: true, ghost: true });
		box(g, "PhotoSpot", [-65, -62], [0.01, 0.05], [11, 14], COL.yellow, "SmoothPlastic", { ghost: true, flat: true });
		bench(g, -38.2, 13, [-1, 0], 10);
		box(g, "CuffRail", [-37, -36.8], [3.2, 3.5], [8.5, 17.5], COL.steel, "Metal", { ghost: true });
		// where booking works
		for (const [x, z] of [[[-60, -40.4], [17, 17.4]], [[-60, -40.4], [10.6, 11]], [[-60, -59.6], [10.6, 17.4]], [[-40.8, -40.4], [10.6, 17.4]]]) box(g, "BookingLine", x, [0.01, 0.05], z, COL.blue, "SmoothPlastic", { ghost: true, flat: true });
		part(K.G("Jail"), "BookingZone", [30.4, 12, 26], { p: W(-52.2, 6, 8.2), r: I }, [60, 120, 255], "SmoothPlastic", { ghost: true, noquery: true, flat: true, clear: 1 });

		// three cells on the west wall
		const cells = [22, 34.1, 46.2, 58.4], front = -56;
		for (const z of cells.slice(0, 3)) inX(g, z, [X0, front], [], CEILING, [150, 153, 151]);
		box(g, "CellHeader", [front - 0.3, front + 0.3], [9, CEILING], [21.6, 58.5], [150, 153, 151], "SmoothPlastic");
		for (let i = 0; i < 3; i++) {
			const a = cells[i] + 0.4, c = cells[i + 1] - 0.4, d0 = c - 4.6;
			const bar = (z) => leaf("Bar", [8.8, 0.25, 0.25], [front, 4.5, z], COL.steel, "Metal", { shape: "Cylinder", r: rot("z", 90) });
			for (let z = a + 0.5; z < d0 - 0.2; z += 1) bar(z);
			leaf("CellRail", [0.35, 0.35, d0 - a], [front, 4.4, (a + d0) / 2], COL.steel, "Metal");
			// bars are for looks, one clear wall does the blocking. The door stays walk-through
			leaf("CellFront", [0.3, 9, d0 - a], [front, 4.5, (a + d0) / 2], COL.steel, "SmoothPlastic", { clear: 1, ghost: false });
			for (let z = d0 + 0.4; z < c; z += 0.95) bar(z);
			for (const y of [0.4, 4.4, 8.6]) leaf("CellDoorRail", [0.4, 0.4, 4.6], [front, y, d0 + 2.3], COL.grey, "Metal");
			const mid = (a + c) / 2;
			box(g, "CellBed", [X0 + 0.6, X0 + 3.6], [1.3, 1.9], [a + 0.3, a + 7.2], COL.steel, "Metal", { flat: true });
			box(g, "Mattress", [X0 + 0.7, X0 + 3.5], [1.9, 2.3], [a + 0.4, a + 7.1], COL.blue, "Fabric", { flat: true });
			box(g, "CellToilet", [X0 + 0.6, X0 + 2.6], [0, 1.8], [c - 2.4, c - 0.8], COL.steel, "Metal", { flat: true });
			box(g, "ToiletTank", [X0 + 0.6, X0 + 1.2], [1.8, 3.6], [c - 2.6, c - 0.6], COL.steel, "Metal", { flat: true });
			sign(g, front + 0.4, 10.4, mid, [1, 0], [4, 1.2], "CELL " + (i + 1));
		}
	}
	// ------------------------------------------------------------ garage and sally port
	{
		const g = "Garage";
		const line = (x, z, color = COL.yellow) => box(g, "FloorLine", x, [0.01, 0.05], z, color, "SmoothPlastic", { ghost: true, flat: true });
		for (const x of [-2, 23.4, 27.9, 53.4]) line([x - 0.2, x + 0.2], [26, 57]);
		for (const x of [-31.4, -5.8]) line([x - 0.2, x + 0.2], [22, 58], COL.red);
		const f = spot(44, 22.4, [0, 1]);
		bit(g, "WorkBench", f, [12, 0.4, 2.6], [0, 3.2, 0], COL.wood, "Wood");
		for (const k of [-1, 1]) bit(g, "BenchLeg", f, [0.5, 3, 2.4], [k * 5.5, 1.5, 0], COL.dark, "Metal");
		bit(g, "PegBoard", f, [12, 4, 0.2], [0, 7, 1.1], COL.grey, "Metal", { ghost: true });
		for (let i = 0; i < 6; i++) bit(g, "Tool", f, [0.3, 1.6 + (i % 3) * 0.5, 0.2], [-4.6 + i * 1.8, 7, 0.9], i % 2 ? COL.red : COL.steel, "Metal", { ghost: true });
		bit(g, "ToolChest", spot(54, 22.8, [0, 1]), [4.6, 4, 2.2], [0, 2, 0], COL.red, "Metal");
		for (let i = 0; i < 3; i++) bit(g, "Tire", spot(61, 24, [1, 0]), [1, 3, 3], [0, 0.5 + i, 0], [28, 28, 30], "Rubber", { shape: "Cylinder", r: rot("z", 90) });
		shelf(g, 66.2, 45, [-1, 0], 14);
		sign(g, 10.7, 12.4, 21, [0, 1], [12, 1.6], "PATROL GARAGE");
		sign(g, -20.7, 12.4, 21, [0, 1], [12, 1.6], "SALLY PORT");
		const l = spot(-35.2, 37, [1, 0]);
		bit(g, "GunLocker", l, [6, 3, 1], [0, 4.4, 0.4], COL.grey, "Metal");
		for (let i = 0; i < 6; i++) bit(g, "GunLockerDoor", l, [1.7, 1.3, 0.1], [(i % 3 - 1) * 1.95, 3.7 + Math.floor(i / 3) * 1.45, -0.15], COL.steel, "Metal", { ghost: true });
		sign(g, -35.95, 7, 37, [1, 0], [6, 1.1], "SECURE WEAPONS HERE");
	}
}

module.exports = { build, ROLL, ROLL_W, ROLL_H, WINDOWS, WIN, FRONT, FRONT_TOP, FLOOR };
