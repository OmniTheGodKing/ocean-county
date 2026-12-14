// Stand-in furniture for the interior kit. Plain shapes with real collision until the Blender props are uploaded: each piece
// carries a PropId, so the mesh can take its place when there is one.
// Sizes are judged beside a Roblox player: about 5 studs tall, seats at 1.7, desks at 2.9, counters at 3.6.
const { rot } = require("./kit.js");

module.exports = (it) => {
	const C = it.COL, G = { ghost: true };
	const upright = { shape: "Cylinder", r: rot("z", 90) }; // cylinder standing on its end: size is [height, across, across]
	const legs = (b, w, d, h, c = C.dark) => { for (const x of [-1, 1]) for (const z of [-1, 1]) b("Leg", [0.2, h, 0.2], [x * (w / 2 - 0.25), h / 2, z * (d / 2 - 0.25)], c, "Metal", G); };
	// Screen faces the person sitting on the +z side
	const monitor = (b, x, y, z) => { b("Stand", [0.7, 0.5, 0.5], [x, y + 0.25, z], C.dark, "Metal", G); b("Monitor", [2.1, 1.25, 0.14], [x, y + 1.1, z], C.black, "SmoothPlastic", G); b("Screen", [1.95, 1.1, 0.04], [x, y + 1.1, z + 0.09], C.screen, "Neon", G); };
	const P = {};

	// ---------------------------------------------------------------- seating and offices
	P.chair = (x, z, d, color = [58, 66, 82]) => it.piece("office_chair", x, z, d, (b) => {
		b("Seat", [1.9, 0.35, 1.9], [0, 1.7, 0], color, "Fabric", { cls: "Seat" });
		b("Back", [1.8, 2.1, 0.25], [0, 3, 0.95], color, "Fabric", G);
		b("Post", [0.3, 1.3, 0.3], [0, 0.95, 0], C.steel, "Metal", G);
		for (const a of [45, 135]) b("Base", [1.9, 0.16, 0.25], [0, 0.2, 0], C.dark, "Metal", { ...G, r: rot("y", a) });
	});
	P.sideChair = (x, z, d, color = [72, 88, 116]) => it.piece("side_chair", x, z, d, (b) => {
		b("Seat", [1.9, 0.3, 1.8], [0, 1.65, 0], color, "Fabric", { cls: "Seat" });
		b("Back", [1.9, 1.7, 0.2], [0, 2.8, 0.85], color, "Fabric", G);
		legs(b, 1.9, 1.8, 1.5, C.steel);
	});
	P.seatRow = (x, z, d, n = 3, color = [62, 84, 120]) => it.piece("waiting_seats", x, z, d, (b) => {
		const w = n * 2.2;
		for (let i = 0; i < n; i++) { const u = -w / 2 + 1.1 + i * 2.2; b("Seat", [2, 0.3, 1.9], [u, 1.65, 0], color, "Fabric", { cls: "Seat" }); b("Back", [2, 1.8, 0.2], [u, 2.85, 0.9], color, "Fabric", G); }
		b("Beam", [w, 0.25, 0.4], [0, 1.35, 0.1], C.steel, "Metal", G);
		for (const k of [-1, 1]) b("Foot", [0.3, 1.25, 1.7], [k * (w / 2 - 0.8), 0.62, 0], C.steel, "Metal", G);
	});
	P.desk = (x, z, d, o = {}) => {
		const w = o.w || 6.5;
		it.piece("office_desk", x, z, d, (b) => {
			b("Top", [w, 0.22, 3.2], [0, 2.85, 0], o.top || C.wood, "Wood");
			b("Front", [w - 0.6, 1.9, 0.12], [0, 1.75, -1.3], C.grey, "Metal");
			b("Side", [0.15, 2.7, 2.9], [-w / 2 + 0.2, 1.37, 0], C.grey, "Metal");
			b("Drawers", [1.6, 2.5, 2.6], [w / 2 - 1, 1.3, 0.1], C.grey, "Metal");
			for (const y of [0.6, 1.4, 2.2]) b("Pull", [0.8, 0.1, 0.1], [w / 2 - 1, y, 1.45], C.steel, "Metal", G);
			monitor(b, -0.4, 2.96, -0.7);
			b("Keyboard", [1.5, 0.08, 0.5], [-0.4, 3, 0.4], C.dark, "SmoothPlastic", G);
			b("Mouse", [0.25, 0.1, 0.4], [0.7, 3, 0.4], C.dark, "SmoothPlastic", G);
			b("Papers", [0.9, 0.06, 1.2], [w / 2 - 1, 3, -0.2], C.white, "SmoothPlastic", { ...G, r: rot("y", 8) });
			b("Mug", [0.45, 0.35, 0.35], [-w / 2 + 0.8, 3.2, -0.4], o.mug || C.navy, "SmoothPlastic", { ...G, ...upright });
		});
		if (o.chair !== false) P.chair(x - d[0] * 2.7, z - d[1] * 2.7, d);
	};
	// Reception or booking counter: visitors at local -z, work side behind
	P.counter = (x, z, d, w, o = {}) => it.piece(o.id || "counter", x, z, d, (b) => {
		const n = o.screens ?? Math.max(1, Math.floor(w / 7));
		b("Body", [w, 3.4, 1.8], [0, 1.7, 0], o.color || C.walnut, o.mat || "Wood");
		b("Top", [w + 0.5, 0.22, 2.5], [0, 3.5, -0.1], o.top || C.stone, o.topMat || "Marble");
		b("Kick", [w - 0.2, 0.35, 0.1], [0, 0.2, -0.93], C.dark, "Metal", G);
		b("WorkTop", [w, 0.18, 1.6], [0, 2.7, 1.5], C.grey, "SmoothPlastic", G);
		for (let i = 0; i < n; i++) monitor(b, -w / 2 + ((i + 0.5) * w) / n, 2.8, 1.2);
	});
	P.table = (x, z, d, w = 6, dp = 3.2, o = {}) => it.piece(o.id || "table", x, z, d, (b) => { b("Top", [w, 0.22, dp], [0, 2.8, 0], o.top || C.wood, o.mat || "Wood"); legs(b, w, dp, 2.7); });
	P.coffeeTable = (x, z, d, id = "coffee_table") => it.piece(id, x, z, d, (b) => { b("Top", [4.4, 0.2, 2.2], [0, 1.4, 0], C.walnut, "Wood"); legs(b, 4.4, 2.2, 1.3); b("Magazine", [0.9, 0.05, 1.2], [0.8, 1.53, 0.1], C.blue, "SmoothPlastic", { ...G, r: rot("y", 20) }); });
	P.sofa = (x, z, d, w = 6.4, color = [70, 78, 92]) => it.piece("sofa", x, z, d, (b) => {
		for (let i = 0; i < 3; i++) b("Seat", [(w - 1.2) / 3 - 0.05, 0.7, 2.2], [((i - 1) * (w - 1.2)) / 3, 1.4, -0.1], color, "Fabric", { cls: "Seat" });
		b("Frame", [w, 1, 2.8], [0, 0.55, 0.1], color, "Fabric");
		b("Back", [w, 2.3, 0.7], [0, 2.1, 1.3], color, "Fabric");
		for (const k of [-1, 1]) b("Arm", [0.6, 1.9, 2.8], [k * (w / 2 - 0.3), 1.3, 0.1], color, "Fabric");
	});
	P.bench = (x, z, d, w = 6, c = C.wood) => it.piece("bench", x, z, d, (b) => {
		const n = Math.floor(w / 2);
		for (let i = 0; i < n; i++) b("Seat", [w / n, 0.3, 1.5], [-w / 2 + (i + 0.5) * (w / n), 1.6, 0], c, "Wood", { cls: "Seat" });
		for (const k of [-1, 1]) b("Foot", [0.3, 1.45, 1.2], [k * (w / 2 - 0.8), 0.72, 0], C.dark, "Metal", G);
	});
	P.plant = (x, z) => it.piece("plant", x, z, [0, 1], (b) => {
		b("Pot", [1.5, 1.6, 1.6], [0, 0.75, 0], C.stone, "Concrete", upright);
		for (const [i, v] of [[0, 2.7, 0], [0.5, 2.3, 0.4], [-0.5, 2.4, -0.3], [0.1, 3.4, -0.1]].entries()) b("Leaves", [1.6, 1.6, 1.6], v, [58 + i * 6, 104 + i * 5, 56], "Grass", { ...G, shape: "Ball" });
	});
	P.podium = (x, z, d) => it.piece("podium", x, z, d, (b) => { b("Body", [2.2, 3.5, 1.5], [0, 1.75, 0], C.walnut, "Wood"); b("Top", [2.5, 0.2, 1.9], [0, 3.65, 0], C.dark, "Wood", G); b("Mic", [0.08, 1, 0.08], [0.5, 4.2, 0], C.dark, "Metal", G); });
	P.wallScreen = (x, y, z, d, w, h, text) => {
		it.piece("wall_screen", x, z, d, (b) => b("Bezel", [w + 0.3, h + 0.3, 0.15], [0, 0, 0], C.black, "SmoothPlastic", G), y);
		it.sign(x + d[0] * 0.14, y, z + d[1] * 0.14, d, [w, h], text, { back: C.screen, glow: true, max: 70 });
	};
	P.board = (x, y, z, d, w = 8, h = 4, cork = true) => it.piece(cork ? "cork_board" : "whiteboard", x, z, d, (b) => {
		b("Frame", [w + 0.3, h + 0.3, 0.12], [0, 0, 0.02], C.steel, "Metal", G);
		b("Face", [w, h, 0.12], [0, 0, -0.04], cork ? [184, 148, 104] : [240, 242, 242], cork ? "Cardboard" : "SmoothPlastic", G);
		if (cork) for (let i = 0; i < w * 0.9; i++) b("Note", [0.8, 1, 0.04], [-w / 2 + 0.7 + ((i * 2.3) % (w - 1.4)), (((i * 37) % 10) / 10 - 0.45) * (h - 1.4), -0.12], [[240, 236, 220], [240, 226, 150], [190, 214, 232]][i % 3], "SmoothPlastic", { ...G, r: rot("z", ((i * 13) % 9) - 4) });
	}, y);

	// ---------------------------------------------------------------- storage, kitchen, washroom
	P.lockers = (x, z, d, n, color = C.navy) => it.piece("locker_bank", x, z, d, (b) => {
		const w = n * 1.5;
		b("Case", [w, 7, 1.9], [0, 3.5, 0], color.map((v) => v * 0.8), "Metal");
		for (let i = 0; i < n; i++) { const u = -w / 2 + 0.75 + i * 1.5; b("Leaf", [1.4, 6.7, 0.1], [u, 3.5, -0.98], color, "Metal", G); b("Vent", [0.8, 0.5, 0.04], [u, 6.1, -1.05], C.dark, "Metal", G); b("Latch", [0.14, 0.6, 0.14], [u + 0.5, 3.6, -1.08], C.steel, "Metal", G); }
	});
	P.shelf = (x, z, d, w = 8, item = C.box) => it.piece("storage_shelf", x, z, d, (b) => {
		b("Block", [w, 7.2, 1.7], [0, 3.6, 0], C.grey, "Metal", { clear: 1 });
		for (const k of [-1, 1]) for (const q of [-0.8, 0.8]) b("Post", [0.18, 7.4, 0.18], [(k * w) / 2, 3.7, q], C.grey, "Metal", G);
		for (const [i, y] of [0.5, 2.7, 4.9, 7.1].entries()) {
			b("Shelf", [w, 0.14, 1.8], [0, y, 0], C.steel, "Metal", G);
			if (i < 3) for (let k = 0; k < Math.floor(w / 1.9); k++) { const t = 0.9 + ((k + i) % 3) * 0.25; if ((k * 7 + i * 5 + Math.round(Math.abs(x))) % 4) b("Box", [1.5, t, 1.3], [-w / 2 + 1.1 + k * 1.9, y + 0.07 + t / 2, 0], item, "Cardboard", G); }
		}
	});
	P.cabinets = (x, z, d, n = 3) => it.piece("filing_cabinet", x, z, d, (b) => {
		b("Case", [n * 1.6, 4.6, 2], [0, 2.3, 0], C.grey, "Metal");
		for (let i = 0; i < n; i++) for (let k = 0; k < 4; k++) { const u = (i - (n - 1) / 2) * 1.6; b("Drawer", [1.5, 1.05, 0.06], [u, 0.6 + k * 1.12, -1.03], [126, 132, 140], "Metal", G); b("Pull", [0.5, 0.08, 0.1], [u, 0.8 + k * 1.12, -1.1], C.steel, "Metal", G); }
	});
	P.vending = (x, z, d, color = C.red) => it.piece("vending_machine", x, z, d, (b) => {
		b("Case", [3.2, 6.6, 2.6], [0, 3.3, 0], color, "Metal");
		b("Window", [2, 4.4, 0.08], [-0.4, 3.9, -1.32], C.black, "Glass", G);
		for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) b("Snack", [0.36, 0.6, 0.04], [-1.15 + k * 0.5, 2.4 + r * 1.05, -1.37], [[220, 170, 50], [70, 130, 190], [200, 70, 60], [90, 160, 90]][(r + k) % 4], "SmoothPlastic", G);
		b("Pad", [0.5, 1.2, 0.08], [1.15, 4, -1.32], C.steel, "Metal", G);
		b("Slot", [1.8, 0.6, 0.08], [-0.4, 1, -1.32], C.black, "SmoothPlastic", G);
	});
	// Run of cabinets with a fridge on its right end. w is the cabinets only, the fridge adds 2.8
	P.kitchen = (x, z, d, w = 10) => it.piece("kitchen_run", x, z, d, (b) => {
		const c = [210, 206, 196];
		b("Cabinets", [w, 3.1, 2.2], [0, 1.55, 0], c, "Wood");
		b("Top", [w + 0.2, 0.2, 2.4], [0, 3.2, -0.05], C.dark, "Marble");
		b("Upper", [w, 2.2, 1.2], [0, 7, 0.5], c, "Wood");
		for (let i = 1; i < w / 2; i++) b("Gap", [0.04, 2.6, 0.04], [-w / 2 + i * 2, 1.6, -1.12], C.dark, "SmoothPlastic", G);
		b("Sink", [1.8, 0.1, 1.2], [0, 3.28, -0.1], C.steel, "Metal", G);
		b("Tap", [0.12, 0.9, 0.12], [0, 3.7, 0.6], C.steel, "Metal", G);
		b("Coffee", [0.9, 1.3, 1], [-w / 2 + 1, 3.95, 0.1], C.black, "SmoothPlastic", G);
		b("Microwave", [1.8, 1, 1.2], [-w / 2 + 2.8, 3.8, 0.2], C.steel, "Metal", G);
		b("Fridge", [2.6, 6.6, 2.4], [w / 2 + 1.5, 3.3, 0], C.steel, "Metal");
		b("FridgePull", [0.1, 2, 0.14], [w / 2 + 0.6, 4.6, -1.26], C.dark, "Metal", G);
	});
	P.range = (x, z, d) => it.piece("range", x, z, d, (b) => {
		b("Stove", [3, 3.2, 2.3], [0, 1.6, 0], C.steel, "Metal");
		b("OvenDoor", [2.6, 1.6, 0.08], [0, 1.4, -1.18], C.black, "Glass", G);
		for (const u of [-0.7, 0.7]) for (const v of [-0.5, 0.5]) b("Burner", [0.06, 0.9, 0.9], [u, 3.22, v], C.black, "Metal", { ...G, ...upright });
		b("Hood", [3, 1.2, 1.8], [0, 7.4, 0.3], C.steel, "Metal", G);
	});
	P.toilet = (x, z, d) => it.piece("toilet", x, z, d, (b) => { b("Bowl", [1.3, 1.4, 1.8], [0, 0.7, -0.4], C.white, "SmoothPlastic", { cls: "Seat" }); b("Tank", [1.5, 1.5, 0.6], [0, 2.1, 0.7], C.white, "SmoothPlastic", G); b("Lid", [1.35, 0.1, 1.8], [0, 1.45, -0.4], [236, 236, 232], "SmoothPlastic", G); });
	P.sink = (x, z, d, n = 1) => it.piece("sink", x, z, d, (b) => {
		const w = n * 2.6;
		b("Vanity", [w, 2.6, 1.7], [0, 1.6, 0], C.walnut, "Wood");
		b("Top", [w + 0.1, 0.15, 1.9], [0, 2.98, -0.05], C.white, "Marble");
		b("Mirror", [w - 0.3, 2.6, 0.08], [0, 5.4, 0.8], [190, 206, 214], "Glass", { ...G, refl: 0.3 });
		for (let i = 0; i < n; i++) { const u = (i - (n - 1) / 2) * 2.6; b("Basin", [1.4, 0.06, 0.9], [u, 3.08, -0.1], [200, 206, 208], "SmoothPlastic", G); b("Tap", [0.12, 0.5, 0.5], [u, 3.3, 0.4], C.steel, "Metal", G); }
	});
	P.shower = (x, z, d) => it.piece("shower", x, z, d, (b) => {
		b("Tray", [3.4, 0.2, 3.4], [0, 0.1, 0], C.white, "SmoothPlastic", G);
		for (const k of [-1, 1]) b("Screen", [0.1, 6.6, 3.4], [k * 1.7, 3.5, 0], C.glass, "Glass", { clear: 0.5 });
		b("Pipe", [0.12, 3, 0.12], [0, 5.5, 1.55], C.steel, "Metal", G);
		b("Head", [0.2, 0.7, 0.7], [0, 7, 1.1], C.steel, "Metal", { ...G, ...upright });
	});
	P.partition = (x, z, d, w = 3.4) => it.piece("stall_partition", x, z, d, (b) => b("Panel", [0.14, 5.6, w], [0, 3.6, 0], [96, 112, 128], "SmoothPlastic"));
	P.bunk = (x, z, d, color = C.blue) => it.piece("bed", x, z, d, (b) => {
		b("Frame", [3.2, 0.5, 6.8], [0, 1, 0], C.walnut, "Wood");
		b("Mattress", [3, 0.6, 6.5], [0, 1.5, 0], C.white, "Fabric");
		b("Blanket", [3.1, 0.16, 4.4], [0, 1.82, -0.9], color, "Fabric", G);
		b("Pillow", [2, 0.35, 1.1], [0, 1.95, 2.5], C.white, "Fabric", G);
		b("Headboard", [3.2, 2.6, 0.25], [0, 1.9, 3.4], C.walnut, "Wood", G);
	});
	P.extinguisher = (x, z, d) => it.piece("extinguisher", x, z, d, (b) => { b("Tank", [1.3, 0.5, 0.5], [0, 3.6, 0], C.red, "Metal", { ...G, ...upright }); b("Head", [0.2, 0.3, 0.4], [0, 4.4, 0], C.black, "Metal", G); });

	// ---------------------------------------------------------------- police and custody
	P.cellBunk = (x, z, d) => it.piece("cell_bunk", x, z, d, (b) => {
		for (const y of [1.4, 4.9]) { b("Pan", [2.8, 0.2, 6.4], [0, y, 0], C.steel, "Metal", y > 2 ? G : {}); b("Mattress", [2.6, 0.35, 6.2], [0, y + 0.27, 0], [70, 92, 120], "Fabric", G); b("Pillow", [1.8, 0.25, 0.9], [0, y + 0.55, 2.5], C.white, "Fabric", G); }
		for (const k of [-1, 1]) for (const q of [-1, 1]) b("Post", [0.16, 5.6, 0.16], [k * 1.38, 2.8, q * 3.15], C.steel, "Metal", G);
	});
	P.cellToilet = (x, z, d) => it.piece("cell_toilet", x, z, d, (b) => { b("Cabinet", [1.6, 3, 1], [0, 1.5, 0.6], C.steel, "Metal"); b("Bowl", [1.3, 1.5, 1.4], [0, 0.75, -0.5], C.steel, "Metal"); b("Basin", [1.1, 0.12, 0.7], [0, 3.05, 0.6], C.dark, "Metal", G); b("Spout", [0.1, 0.4, 0.1], [0, 3.2, 0.95], C.steel, "Metal", G); });
	P.gunRack = (x, z, d, n = 8) => it.piece("gun_rack", x, z, d, (b) => {
		const w = n * 1.1 + 0.6;
		b("Back", [w, 6.6, 0.3], [0, 3.6, 0.4], C.dark, "Metal");
		b("Sill", [w, 0.4, 1.2], [0, 1, 0], C.dark, "Metal");
		b("Rest", [w, 0.2, 0.5], [0, 4.4, 0.1], C.steel, "Metal", G);
		for (let i = 0; i < n; i++) { const u = -w / 2 + 0.85 + i * 1.1; b("Stock", [0.22, 1.2, 0.55], [u, 1.8, 0], i % 3 ? C.black : C.wood, "SmoothPlastic", G); b("Receiver", [0.24, 1.3, 0.4], [u, 3, 0], C.black, "Metal", G); b("Barrel", [0.12, 2, 0.12], [u, 4.6, 0], C.black, "Metal", G); if (i % 3) b("Mag", [0.18, 0.4, 0.7], [u, 2.9, -0.35], C.black, "Metal", G); }
	});
	P.evidenceTable = (x, z, d) => it.piece("evidence_table", x, z, d, (b) => { b("Top", [7, 0.2, 3], [0, 3, 0], C.steel, "Metal"); legs(b, 7, 3, 2.9, C.steel); for (const u of [-2.2, -0.4, 1.9]) b("Bag", [1.2, 0.35, 0.9], [u, 3.28, 0.2], [206, 180, 136], "Fabric", { ...G, r: rot("y", u * 9) }); });
	P.heightChart = (x, z, d) => it.piece("height_chart", x, z, d, (b) => { b("Panel", [5, 7, 0.08], [0, 3.8, 0], C.white, "SmoothPlastic", G); for (let i = 0; i < 9; i++) b("Line", [i % 2 ? 2.4 : 5, 0.06, 0.04], [0, 0.8 + i * 0.75, -0.06], C.dark, "SmoothPlastic", G); });
	P.radioCharger = (x, z, d, n = 6) => it.piece("radio_charger", x, z, d, (b) => {
		b("Shelf", [n * 0.9 + 0.6, 0.25, 1.4], [0, 3.8, 0], C.steel, "Metal");
		for (let i = 0; i < n; i++) { const u = (i - (n - 1) / 2) * 0.9; b("Radio", [0.45, 1, 0.35], [u, 4.5, 0], C.black, "SmoothPlastic", G); b("Antenna", [0.08, 0.6, 0.08], [u + 0.14, 5.2, 0], C.black, "SmoothPlastic", G); b("Light", [0.08, 0.08, 0.04], [u, 4.3, -0.2], [70, 220, 90], "Neon", G); }
	});

	// ---------------------------------------------------------------- medical
	P.hospitalBed = (x, z, d, blanket = [150, 186, 206]) => it.piece("hospital_bed", x, z, d, (b) => {
		const pale = [214, 218, 220];
		b("Frame", [3.2, 0.4, 6.8], [0, 1.6, 0], C.steel, "Metal");
		b("Mattress", [2.9, 0.5, 4.4], [0, 2.05, -1.1], C.white, "Fabric");
		b("HeadRest", [2.9, 0.5, 2.6], [0, 2.5, 2.1], C.white, "Fabric", { ...G, r: rot("x", -24) });
		b("Blanket", [3, 0.12, 3.6], [0, 2.36, -1.5], blanket, "Fabric", G);
		b("Pillow", [1.9, 0.35, 1], [0, 3, 2.5], C.white, "Fabric", { ...G, r: rot("x", -24) });
		for (const k of [-1, 1]) { b("SideRail", [0.1, 0.9, 2.6], [k * 1.6, 2.7, 0.6], pale, "SmoothPlastic", G); for (const q of [-2.8, 2.8]) b("Wheel", [0.25, 0.8, 0.8], [k * 1.3, 0.4, q], C.dark, "Rubber", { ...G, shape: "Cylinder" }); }
		b("HeadBoard", [3.2, 2, 0.2], [0, 2.6, 3.5], pale, "SmoothPlastic", G);
	});
	P.monitorCart = (x, z, d) => it.piece("patient_monitor", x, z, d, (b) => {
		b("Pole", [0.2, 4.6, 0.2], [0, 2.3, 0], C.steel, "Metal", G);
		for (const a of [0, 90]) b("Base", [1.6, 0.14, 0.2], [0, 0.15, 0], C.dark, "Metal", { ...G, r: rot("y", a) });
		b("Case", [1.8, 1.3, 0.5], [0, 4.6, 0], C.white, "SmoothPlastic", G);
		b("Screen", [1.5, 1, 0.05], [0, 4.6, -0.28], C.black, "SmoothPlastic", G);
		for (const [i, c] of [[80, 230, 110], [90, 190, 250], [240, 210, 70]].entries()) b("Trace", [1.3, 0.06, 0.03], [0, 4.9 - i * 0.3, -0.31], c, "Neon", G);
	});
	P.ivPole = (x, z) => it.piece("iv_pole", x, z, [0, 1], (b) => {
		b("Pole", [0.12, 6, 0.12], [0, 3, 0], C.steel, "Metal", G);
		for (const a of [0, 60, 120]) b("Base", [1.4, 0.1, 0.12], [0, 0.12, 0], C.steel, "Metal", { ...G, r: rot("y", a) });
		b("Hook", [0.9, 0.08, 0.08], [0, 5.9, 0], C.steel, "Metal", G);
		b("Bag", [0.45, 0.9, 0.15], [0.35, 5.3, 0], [206, 222, 230], "Glass", { ...G, clear: 0.3 });
	});
	P.curtain = (x, z, d, w = 7) => it.piece("privacy_curtain", x, z, d, (b) => { b("Track", [w, 0.12, 0.12], [0, 8.2, 0], C.steel, "Metal", G); for (let i = 0; i < Math.floor(w / 0.8); i++) b("Fold", [0.82, 6.8, 0.14], [-w / 2 + 0.4 + i * 0.8, 4.7, i % 2 ? 0.1 : -0.1], i % 2 ? [150, 190, 196] : [162, 202, 208], "Fabric", G); });
	P.medCabinet = (x, z, d, w = 4) => it.piece("medical_cabinet", x, z, d, (b) => {
		b("Case", [w, 6.6, 1.6], [0, 3.3, 0], C.white, "Metal");
		for (let i = 0; i < w; i++) for (const y of [3.7, 5]) b("Bottle", [0.35, 0.6, 0.1], [-w / 2 + 0.6 + i * 0.95, y, -0.83], [[230, 120, 60], [90, 150, 210], [60, 140, 110]][i % 3], "SmoothPlastic", G);
		b("Glass", [w - 0.4, 3, 0.06], [0, 4.5, -0.92], C.glass, "Glass", { ...G, clear: 0.5 });
		b("Gap", [0.05, 2.6, 0.04], [0, 1.6, -0.82], C.grey, "Metal", G);
	});
	P.surgeryLight = (x, z, h) => it.piece("surgery_light", x, z, [0, 1], (b) => { b("Arm", [0.2, h - 8, 0.2], [0, (h + 8) / 2, 0], C.steel, "Metal", G); b("Dish", [0.4, 3, 3], [0, 8, 0], C.white, "SmoothPlastic", { ...G, ...upright }); b("Lens", [0.1, 2.4, 2.4], [0, 7.78, 0], [255, 252, 240], "Neon", { ...G, ...upright }); });
	P.scanner = (x, z, d) => it.piece("ct_scanner", x, z, d, (b) => {
		const turn = { shape: "Cylinder", r: rot("y", 90) };
		b("Ring", [1.8, 8, 8], [0, 4.2, 2], C.white, "SmoothPlastic", turn);
		b("Bore", [1.9, 4.4, 4.4], [0, 4.2, 2], C.black, "SmoothPlastic", { ...G, ...turn });
		b("Bed", [2.4, 0.4, 8], [0, 3, -2.2], [200, 212, 218], "SmoothPlastic");
		b("BedBase", [2, 2.8, 4], [0, 1.4, -3], C.white, "SmoothPlastic");
	});

	// ---------------------------------------------------------------- fire station and garage
	P.turnout = (x, z, d, n = 6) => it.piece("turnout_rack", x, z, d, (b) => {
		const w = n * 2;
		b("Block", [w, 7.4, 1.4], [0, 3.7, 0.2], C.red, "Metal", { clear: 1 });
		for (const y of [6.2, 7.4]) b("Shelf", [w, 0.2, 1.8], [0, y, 0], C.red, "Metal", G);
		for (let i = 0; i <= n; i++) b("Divider", [0.12, 7.4, 1.8], [-w / 2 + i * 2, 3.7, 0], C.red, "Metal", G);
		for (let i = 0; i < n; i++) {
			const u = -w / 2 + 1 + i * 2;
			b("Coat", [1.4, 2.8, 0.8], [u, 4.4, 0.1], [196, 170, 112], "Fabric", G);
			for (const y of [3.4, 4.8]) b("Stripe", [1.44, 0.22, 0.84], [u, y, 0.1], [226, 232, 90], "SmoothPlastic", G);
			b("Pants", [1.2, 1.7, 0.7], [u, 2, 0.1], [186, 160, 104], "Fabric", G);
			b("Boots", [1.1, 0.9, 1], [u, 0.6, 0], C.black, "Rubber", G);
			b("Helmet", [1.1, 1.1, 1.1], [u, 6.75, 0], i ? C.red : C.white, "SmoothPlastic", { ...G, shape: "Ball" });
		}
	});
	P.hoseRack = (x, z, d) => it.piece("hose_rack", x, z, d, (b) => {
		b("Block", [6, 6, 1.6], [0, 3, 0], C.steel, "Metal", { clear: 1 });
		for (const k of [-1, 1]) b("Post", [0.2, 6.4, 1.6], [k * 3, 3.2, 0], C.red, "Metal", G);
		for (const [i, y] of [1, 3.1, 5.2].entries()) { b("Shelf", [6, 0.12, 1.6], [0, y - 0.95, 0], C.steel, "Metal", G); for (const u of [-2, 0, 2]) b("Hose", [1.3, 1.7, 1.7], [u, y, 0], (u / 2 + i) % 2 ? [206, 178, 70] : [214, 208, 190], "Fabric", { ...G, shape: "Cylinder", r: rot("y", 90) }); }
	});
	P.workbench = (x, z, d, w = 9) => it.piece("workbench", x, z, d, (b) => {
		b("Top", [w, 0.3, 2.4], [0, 3.1, 0], C.wood, "Wood"); legs(b, w, 2.4, 3, C.dark);
		b("Peg", [w, 3.6, 0.15], [0, 6, 1.1], C.grey, "Metal", G);
		for (let i = 0; i < w - 1; i++) b("Tool", [0.22, 1 + (i % 3) * 0.5, 0.14], [-w / 2 + 1 + i, 6, 0.95], i % 2 ? C.red : C.steel, "Metal", G);
		b("Vise", [0.8, 0.7, 0.9], [w / 2 - 1.2, 3.6, -0.5], C.blue, "Metal", G);
	});
	P.toolChest = (x, z, d) => it.piece("tool_chest", x, z, d, (b) => { b("Case", [4, 4, 1.9], [0, 2.2, 0], C.red, "Metal"); for (let i = 0; i < 5; i++) { b("Drawer", [3.8, 0.62, 0.05], [0, 0.85 + i * 0.7, -0.97], [186, 54, 48], "Metal", G); b("Pull", [3.2, 0.08, 0.1], [0, 1.1 + i * 0.7, -1.02], C.steel, "Metal", G); } });
	P.dumbbells = (x, z, d) => it.piece("dumbbell_rack", x, z, d, (b) => { for (const y of [1.2, 2.6]) { b("Rail", [6, 0.2, 1], [0, y, 0], C.dark, "Metal"); for (let i = 0; i < 5; i++) b("Bell", [0.5, 0.7, 0.7], [-2.4 + i * 1.2, y + 0.42, 0], C.black, "Rubber", { ...G, shape: "Cylinder" }); } });
	P.benchPress = (x, z, d) => it.piece("bench_press", x, z, d, (b) => {
		b("Pad", [1.2, 0.4, 4.4], [0, 1.6, 0], C.black, "Leather"); b("Leg", [0.3, 1.4, 4], [0, 0.7, 0], C.red, "Metal", G);
		for (const k of [-1, 1]) { b("Post", [0.25, 4, 0.25], [k * 1.6, 2, 1.6], C.red, "Metal", G); b("Plate", [0.4, 2, 2], [k * 2.7, 4, 1.4], C.black, "Rubber", { ...G, shape: "Cylinder" }); }
		b("Bar", [6.4, 0.14, 0.14], [0, 4, 1.4], C.steel, "Metal", { ...G, shape: "Cylinder" });
	});
	return P;
};
