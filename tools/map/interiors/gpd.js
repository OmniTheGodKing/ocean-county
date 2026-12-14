// Greenville Police Department, ground floor. x+ is the patrol lot side, -z is Main St.
// The facade in downtown_places.js reads ROLL, WINDOWS and FRONT from here so its openings line up.
const { interior } = require("../interior.js");
const X = 58.8, Z = 68.13; // inner faces of the outer walls
const LAW = "GPD,OCSO,CSHP,SBI";
const ROLL = [[-40, "GARAGE 1"], [-10.67, "GARAGE 2"], [20.5, "SALLY PORT"]], ROLL_W = 24, ROLL_H = 14.6;
const FRONT = 50 / 3, FRONT_TOP = 36.6; // half width and top of the glass front
const WINDOWS = { front: [-52.5, -37.5], left: [-46.2, -15.4, 0, 15.4], right: [-61.6] }; // middles: x on the front, z on the sides
const WIN = { w: 8.54, sill: 4.1, h: 13.4 };

function build(at, dir) {
	const it = interior({ name: "GPD HQ", at, dir, ceiling: 14.2, ext: { color: [128, 66, 52], mat: "Brick", h: 17 } });
	const { prop: P, COL } = it;
	const navy = [46, 62, 96];
	it.rooms({
		lobby: { x: [-20.5, 20.5], z: [-Z, -31.5], h: 36.6, floor: "marble", wall: "cream", lights: [2, 2], glow: 40, bright: 0.2, base: COL.walnut },
		briefing: { x: [-X, -20.5], z: [-Z, -31.5], floor: "carpet", wall: "blue", lights: [2, 2], grid: true },
		garage: { x: [20.5, X], z: [-Z, 5], h: 16.2, floor: "epoxy", wall: "block", bare: true, lights: [2, 3], base: false },
		sally: { x: [20.5, X], z: [5, 36.5], h: 16.2, floor: "epoxy", wall: "block", bare: true, lights: [2, 1], base: false },
		hall: { x: [-5, 5], z: [-31.5, 36.5], floor: "tile", dado: navy, lights: [1, 4], grid: true },
		office: { x: [-X, -5], z: [-31.5, 8], floor: "carpet", lights: [3, 2], grid: true },
		armory: { x: [5, 20.5], z: [-31.5, -10], floor: "rubber", wall: "block", lights: [1, 2] },
		lockers: { x: [5, 20.5], z: [-10, 16], bright: 0.2, floor: "tile", wall: "blue", lights: [1, 2], grid: true },
		stairs: { x: [5, 20.5], z: [16, 36.5], floor: "concrete", wall: "block" },
		sergeant: { x: [-X, -34], z: [8, 28], floor: "carpet", wall: "cream", warm: true, grid: true },
		breakroom: { x: [-34, -5], z: [8, 36.5], floor: "wood", wall: "cream", warm: true, lights: [2, 1], grid: true },
		evidence: { x: [-X, -34], z: [28, Z], floor: "epoxy", wall: "block", lights: [1, 2] },
		observation: { x: [-34, -10], z: [36.5, 50], floor: "carpet", wall: "grey", glow: 14 },
		interview: { x: [-34, -10], z: [50, Z], floor: "tile", wall: "grey" },
		booking: { x: [-10, 42], z: [36.5, Z], floor: "epoxy", wall: "block", dado: navy, lights: [3, 2] },
		cell1: { x: [42, X], z: [36.5, 47], h: 11, floor: "concrete", wall: "block", base: false },
		cell2: { x: [42, X], z: [47, 57.5], h: 11, floor: "concrete", wall: "block", base: false },
		cell3: { x: [42, X], z: [57.5, Z], h: 11, floor: "concrete", wall: "block", base: false },
	});
	it.opening({ kind: "open", axis: "x", t: -Z, at: 0, w: FRONT * 2, h: 36.4 });
	for (const m of WINDOWS.front) it.opening({ kind: "window", axis: "x", t: -Z, at: m, ...WIN });
	for (const m of WINDOWS.left) it.opening({ kind: "window", axis: "z", t: -X, at: m, ...WIN });
	for (const m of WINDOWS.right) it.opening({ kind: "window", axis: "z", t: X, at: m, ...WIN });
	for (const [m, label] of ROLL) it.opening({ axis: "z", t: X, at: m, w: ROLL_W, h: ROLL_H, style: "roll", access: LAW, free: -1, vision: label !== "SALLY PORT", color: label === "SALLY PORT" ? [86, 92, 100] : undefined });
	// staff side. Anyone can walk out, only police can walk in
	it.opening({ axis: "x", t: -31.5, at: 0, w: 6, access: LAW, free: 1 }); // the lobby wall says POLICE ONLY over it
	// these two match SIDE in tools/blender/props/lobby.py
	it.opening({ axis: "z", t: -20.5, at: -62.95, style: "wood", label: "BRIEFING ROOM" });
	it.opening({ axis: "z", t: 20.5, at: -62.95, access: LAW, free: 1, label: "GARAGE" });
	it.opening({ axis: "z", t: -5, at: -12, w: 8, style: "wood", label: "PATROL OFFICE" });
	it.opening({ kind: "window", axis: "z", t: -5, at: 1, w: 8, sill: 3.4, h: 9 });
	it.opening({ axis: "x", t: -31.5, at: -40, w: 5, style: "wood" }); // briefing to office
	it.opening({ axis: "z", t: 5, at: -20, access: LAW, free: 1, label: "ARMORY" });
	it.opening({ axis: "z", t: 5, at: 3, label: "LOCKER ROOM", vision: false });
	it.opening({ axis: "z", t: 5, at: 26, label: "STAIRS" });
	it.opening({ axis: "z", t: 20.5, at: -2, access: LAW, free: 1, label: "GARAGE" }); // locker room to garage
	it.opening({ axis: "z", t: -5, at: 22, w: 5, style: "wood", label: "BREAK ROOM" });
	it.opening({ axis: "x", t: 8, at: -46, style: "wood", label: "SERGEANT" });
	it.opening({ kind: "window", axis: "x", t: 8, at: -39, w: 5, sill: 3.4, h: 8.4 });
	it.opening({ axis: "x", t: 36.5, at: 0, w: 6, access: LAW, free: -1, label: "CUSTODY" });
	it.opening({ axis: "x", t: 36.5, at: 32, w: 8, access: LAW, free: -1, label: "BOOKING" });
	it.opening({ axis: "z", t: -10, at: 43, label: "OBSERVATION" });
	it.opening({ axis: "z", t: -10, at: 60, label: "INTERVIEW" });
	it.opening({ kind: "window", axis: "x", t: 50, at: -24, w: 12, sill: 3.4, h: 8.6, tint: [40, 52, 60], clear: 0.35 });
	it.opening({ axis: "z", t: -34, at: 41, access: LAW, free: -1, label: "EVIDENCE" });
	for (const [i, z] of [41.75, 52.25, 62.8].entries()) {
		it.opening({ kind: "bars", axis: "z", t: 42, at: z - 2.4, w: 4.6, h: 9 });
		it.opening({ axis: "z", t: 42, at: z + 2.4, w: 4.6, h: 9, style: "bars", hinge: -1, access: LAW, reach: 7 });
		it.sign(41.4, 10.2, z, [-1, 0], [4, 1.1], "CELL " + (i + 1));
	}
	it.build();
	// front doors stand in the facade's glass, 8.4 studs out from the wall
	it.box("lobby", "Floor", [-FRONT, FRONT], [-0.9, 0], [-78.2, -Z], [[206, 202, 192], "Marble"]);
	it.door({ axis: "x", at: 0, w: 9.6, h: 11.6, style: "glass", slide: true }, -77.7);

	// ---- lobby: the Blender lobby (tools/blender/props/lobby.py) is placed here by PropMeshes. These pieces sit where its furniture
	// is, for collision and seats. Its x runs the other way, and its y is our z + 37.8
	P.counter(-11.5, -39.1, [0, -1], 11.9, { id: "front_desk", color: COL.walnut }); P.chair(-11.6, -35, [0, -1]);
	for (const [x, z, d] of [[18.4, -37.9, -1], [18.4, -45.5, -1], [8.7, -37.9, 1], [8.7, -45.5, 1], [18.3, -54.55, -1], [-18.3, -54.55, 1]]) P.seatRow(x, z, [d, 0], 3);
	P.coffeeTable(13.5, -41.7, [1, 0], "lobby_table");
	for (const [x, z] of [[18.5, -33.5], [-18.4, -48.7]]) P.plant(x, z);
	it.sign(19.83, 8.2, -41.7, [-1, 0], [6.2, 3.5], "WELCOME\nPlease check in at the front desk\nEmergency? Call 911", { back: [14, 22, 38], glow: true, max: 70 });
	// ---- briefing
	for (const z of [-58, -52.5, -47]) for (const x of [-53, -47.5, -33, -27.5]) P.sideChair(x, z, [0, 1], [62, 78, 110]);
	for (const x of [-50, -30]) P.table(x, -36.5, [0, 1], 7, 2.6);
	P.podium(-45.5, -35, [0, -1]); P.wallScreen(-51, 8.4, -32.2, [0, -1], 12, 6, "BRIEFING\nGreenville Police"); P.board(-27, 7, -67.5, [0, 1], 9, 4.4, false);
	// ---- patrol office: two banks of desks
	for (const x of [-50, -40, -26, -16]) { P.desk(x, -22, [0, 1]); if (x !== -40) P.desk(x, -8, [0, 1]); }
	P.cabinets(-54, 6.2, [0, -1], 4); P.cabinets(-20, 6.2, [0, -1], 4); P.board(-29, 6.6, 7.4, [0, -1], 9, 4.6); P.plant(-56.5, -29); P.vending(-8, -29, [0, 1], [36, 70, 130]);
	// ---- armory: the store opens here
	P.gunRack(18.9, -24, [-1, 0], 9); P.gunRack(18.9, -14.5, [-1, 0], 6); P.shelf(13, -11.6, [0, -1], 5, [66, 76, 60]); P.evidenceTable(12.5, -29.4, [0, 1]);
	it.hook("Armory", 12.5, 3, -21, [8, 6, 8], { Teams: "GPD" });
	// ---- locker room: the clothing locker opens here
	P.lockers(19, 8, [-1, 0], 9); P.lockers(12.6, 14.5, [0, -1], 8); P.lockers(12.6, -8.5, [0, 1], 6); P.bench(13, 7, [1, 0], 8);
	it.hook("Locker", 13, 3, 6, [8, 6, 8], { Teams: "GPD" });
	P.radioCharger(18.8, 20, [-1, 0], 5); it.sign(20, 7.4, 20, [-1, 0], [5, 1], "RADIOS");
	for (let i = 0; i < 9; i++) it.box("stairs", "Stair", [13, 20], [0, 0.8 * (i + 1)], [35.8 - (9 - i) * 1.3, 35.8 - (8 - i) * 1.3], [[122, 123, 122], "Concrete"]);
	it.sign(16.5, 4.4, 23.9, [0, -1], [6, 1.4], "UPPER FLOORS CLOSED", { back: COL.yellow, color: [20, 20, 20] });
	// ---- sergeant and break room
	P.desk(-50, 21, [0, -1], { w: 7.5, top: COL.walnut }); for (const x of [-52.5, -47.5]) P.sideChair(x, 16, [0, 1]);
	P.cabinets(-38, 26.2, [0, -1], 3); P.plant(-57, 26); P.board(-50, 7.4, 27.4, [0, -1], 6, 3.6);
	P.kitchen(-22, 34.8, [0, -1], 11); P.table(-26, 20, [0, 1], 6, 3.4); for (const x of [-28, -24]) { P.sideChair(x, 16.9, [0, 1]); P.sideChair(x, 23.1, [0, -1]); }
	P.sofa(-12.5, 10.6, [0, 1]); P.vending(-32, 12, [1, 0]); P.vending(-32, 16, [1, 0], [36, 70, 130]);
	// ---- evidence
	for (const z of [33, 49, 57]) P.shelf(-51, z, [0, 1], 13); P.evidenceTable(-41, 62, [0, 1]); P.shelf(-41, 66.4, [0, -1], 11);
	// ---- interview and observation
	P.table(-22, 60, [0, 1], 6, 3.4, { id: "interview_table", top: COL.steel, mat: "Metal" }); P.sideChair(-22, 64.2, [0, -1]); for (const x of [-24, -20]) P.sideChair(x, 55.8, [0, 1]);
	P.table(-24, 47.6, [0, 1], 10, 2); for (const x of [-27, -21]) P.chair(x, 45, [0, 1]); P.cabinets(-20, 38.2, [0, 1], 2);
	// ---- booking
	P.counter(10, 56, [0, -1], 14, { id: "booking_desk", color: navy, mat: "SmoothPlastic", top: COL.steel, topMat: "Metal" }); for (const x of [6.5, 13.5]) P.chair(x, 60.6, [0, -1]);
	P.heightChart(28, 67.6, [0, -1]); P.bench(20, 38.4, [0, 1], 8, COL.steel); P.cabinets(-4, 66.4, [0, -1], 4); P.shelf(8, 66.4, [0, -1], 10);
	it.sign(10, 9.4, 67.6, [0, -1], [9, 1.6], "BOOKING");
	for (const z of [36.5, 47, 57.5]) { P.cellBunk(52.6, z + 2.2, [1, 0]); P.cellToilet(57.2, z + 7.4, [-1, 0]); }
	// ---- garage and sally port: two patrol bays with tools along the lobby wall
	for (const z of [-55, -25.3, -22]) it.box("garage", "FloorLine", [27, 57], [0.01, 0.05], [z - 0.2, z + 0.2], [COL.yellow, "SmoothPlastic"], { ghost: true });
	P.workbench(22.4, -52, [1, 0], 9); P.toolChest(22.2, -44, [1, 0]); P.shelf(22, -18, [1, 0], 9); P.extinguisher(21.4, -40, [1, 0]);
	P.evidenceTable(26, 8, [0, 1]); P.bench(22.1, 20, [1, 0], 6, COL.steel); it.sign(21.2, 7.4, 20, [1, 0], [10, 1.2], "SECURE WEAPONS HERE");
	it.sign(21.2, 11.5, -30, [1, 0], [12, 1.6], "PATROL GARAGE");
}
module.exports = { build, ROLL, ROLL_W, ROLL_H, WINDOWS, WIN, FRONT, FRONT_TOP };
