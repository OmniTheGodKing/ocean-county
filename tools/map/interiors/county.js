// Ground floors of the county buildings: sheriff's office, detention center, hospital, highway patrol post and fire station 1.
// Each takes (at, dir) = the building's middle in world studs and the way its front faces. -z is the front, x+ your right walking out.
const { interior } = require("../interior.js");
const LAW = "GPD,OCSO,CSHP,SBI", MEDICAL = "OCEMS,OCFD," + LAW;
const win = (it, axis, t, list, o = {}) => { for (const m of list) it.opening({ kind: "window", axis, t, at: m, w: 7, sill: 3.4, h: 9.6, ...o }); };
const cells = (it, axis, t, list, o) => { for (const [m, flip] of list) { it.opening({ kind: "bars", axis, t, at: m - flip * 2.4, w: 4.6, h: 9 }); it.opening({ axis, t, at: m + flip * 2.4, w: 4.6, h: 9, style: "bars", hinge: -flip, access: LAW, reach: 7, ...o }); } };

// ================================================================ Ocean County Sheriff's Office, 82.9 x 130.9
function sheriff(at, dir) {
	const it = interior({ name: "Ocean County Sheriff's Office", at, dir, ceiling: 13.6, ext: { color: [186, 160, 126], mat: "Brick", h: 18.2, trim: [226, 216, 198] } });
	const { prop: P, COL } = it, X = 41.4, Z = 65.4, brown = [104, 78, 54], star = [120, 92, 48];
	it.rooms({
		lobby: { x: [-16, 16], z: [-Z, -34], h: 15, floor: "tile", wall: "cream", dado: brown, lights: [2, 2], warm: true },
		records: { x: [-X, -16], z: [-Z, -34], floor: "carpet", wall: "cream", lights: [1, 2] },
		sheriff: { x: [16, X], z: [-Z, -48], floor: "warm", wall: "walnut", warm: true },
		captain: { x: [16, X], z: [-48, -34], floor: "warm", wall: "cream", warm: true },
		hall: { x: [-5, 5], z: [-34, Z], floor: "tile", wall: "cream", dado: brown, lights: [1, 6] },
		patrol: { x: [-X, -5], z: [-34, 0], floor: "carpet", lights: [2, 2] },
		briefing: { x: [-X, -5], z: [0, 24], floor: "carpet", wall: "cream", lights: [2, 2] },
		lockers: { x: [-X, -5], z: [24, 46], floor: "tile", wall: "grey", lights: [2, 2] },
		breakroom: { x: [-X, -5], z: [46, Z], floor: "wood", wall: "cream", warm: true, lights: [2, 1] },
		dispatch: { x: [5, X], z: [-34, -8], floor: "carpet", wall: "grey", lights: [2, 1], glow: 18 },
		interviewA: { x: [5, X], z: [-8, 4], floor: "tile", wall: "grey", glow: 20 },
		evidence: { x: [5, X], z: [4, 22], floor: "epoxy", wall: "block", lights: [2, 1] },
		armory: { x: [5, X], z: [22, 40], floor: "rubber", wall: "block", lights: [2, 1] },
		holding: { x: [5, 25], z: [40, Z], floor: "epoxy", wall: "block", lights: [1, 2] },
		cell1: { x: [25, X], z: [40, 52.7], h: 11, floor: "concrete", wall: "block", base: false },
		cell2: { x: [25, X], z: [52.7, Z], h: 11, floor: "concrete", wall: "block", base: false },
	});
	it.opening({ axis: "x", t: -Z, at: 0, w: 10, h: 9.4, style: "glass", slide: true });
	win(it, "x", -Z, [-11, 11], { w: 6 }); win(it, "x", -Z, [-28, 28], { w: 10 });
	win(it, "z", -X, [-50, -26, -10, 12, 56]); win(it, "z", X, [-56, -41, -26, -14]);
	it.opening({ axis: "x", t: -34, at: 0, w: 6, access: LAW, free: 1, label: "STAFF ONLY" });
	it.opening({ axis: "z", t: -16, at: -44, style: "wood", label: "RECORDS" });
	it.opening({ axis: "z", t: 16, at: -58, style: "wood", access: LAW, free: 1, label: "SHERIFF" });
	it.opening({ axis: "z", t: 16, at: -41, style: "wood", access: LAW, free: 1, label: "CAPTAIN" });
	it.opening({ axis: "z", t: -5, at: -20, w: 8, style: "wood", label: "PATROL" });
	it.opening({ axis: "z", t: -5, at: 12, w: 8, style: "wood", label: "BRIEFING" });
	it.opening({ axis: "z", t: -5, at: 34, vision: false, label: "LOCKER ROOM" });
	it.opening({ axis: "z", t: -5, at: 56, style: "wood", label: "BREAK ROOM" });
	it.opening({ axis: "z", t: 5, at: -27, label: "COMMUNICATIONS" });
	it.opening({ kind: "window", axis: "z", t: 5, at: -16, w: 9, sill: 3.4, h: 9 });
	it.opening({ axis: "z", t: 5, at: -2, label: "INTERVIEW" });
	it.opening({ axis: "z", t: 5, at: 13, access: LAW, free: 1, label: "EVIDENCE" });
	it.opening({ axis: "z", t: 5, at: 31, access: LAW, free: 1, label: "ARMORY" });
	it.opening({ axis: "z", t: 5, at: 48, access: LAW, free: -1, label: "HOLDING" });
	it.opening({ axis: "x", t: Z, at: 0, w: 6, access: LAW, free: -1 });
	cells(it, "z", 25, [[46.35, 1], [59.05, 1]]);
	it.build();
	P.counter(0, -41.5, [0, -1], 12, { id: "front_desk", color: brown }); for (const x of [-4.8, 4.8]) P.chair(x, -37.6, [0, -1]);
	P.seatRow(-13.8, -56, [1, 0], 4, brown); P.seatRow(13.8, -49, [-1, 0], 3, brown); P.plant(-14, -63.3); P.plant(14, -63.3);
	it.sign(0, 11.4, -34.6, [0, -1], [24, 2.6], "OCEAN COUNTY SHERIFF", { back: star, glow: true, max: 140, pps: 30 }); P.board(-15.3, 6.4, -52, [1, 0], 6, 3.8);
	P.desk(-28, -54, [1, 0]); P.desk(-28, -44, [1, 0]); for (const z of [-60, -41]) P.cabinets(-39.6, z, [1, 0], 4); P.plant(-18.5, -36.5);
	P.desk(34, -56.5, [-1, 0], { w: 8, top: COL.walnut }); for (const z of [-58.5, -54.5]) P.sideChair(28.5, z, [1, 0], brown); P.plant(39, -63); P.cabinets(24, -49.6, [0, -1], 3);
	P.desk(34, -41, [-1, 0], { w: 7, top: COL.walnut }); P.sideChair(28.5, -41, [1, 0], brown); P.cabinets(22, -63.8, [0, 1], 2);
	for (const x of [-35, -24, -13]) { P.desk(x, -27, [0, 1]); if (x < -13) P.desk(x, -11, [0, 1]); } P.cabinets(-30, -1.7, [0, -1], 5); P.board(-17, 6.6, -0.7, [0, -1], 8, 4.4);
	for (const z of [5, 10.5, 16]) for (const x of [-32, -27, -16, -11.5]) P.sideChair(x, z, [-1, 0], brown); P.podium(-37, 18, [1, 0]); P.wallScreen(-40.7, 8, 3.4, [1, 0], 4, 3, "BOLOs"); P.wallScreen(-24, 8.6, 23.4, [0, -1], 14, 5, "SHIFT BRIEFING");
	P.lockers(-27, 44.5, [0, -1], 14, brown); P.lockers(-27, 25.5, [0, 1], 14, brown); P.bench(-27, 35, [0, 1], 12); P.lockers(-39.9, 35, [1, 0], 7, brown);
	it.hook("Locker", -27, 3, 34, [16, 6, 10], { Teams: "OCSO" });
	P.kitchen(-28, 63.7, [0, -1], 12); P.table(-24, 53.5, [0, 1], 6, 3.4); for (const x of [-26, -22]) { P.sideChair(x, 50.4, [0, 1]); P.sideChair(x, 56.6, [0, -1]); } P.sofa(-39, 53, [1, 0]); P.vending(-8, 48, [0, 1]);
	for (const x of [14, 24, 34]) P.desk(x, -20, [0, -1], { w: 8 }); P.wallScreen(24, 8.6, -33.4, [0, 1], 18, 5, "COUNTY DISPATCH"); P.cabinets(38, -9.7, [0, -1], 2);
	P.table(24, -2, [1, 0], 6, 3.4, { id: "interview_table", top: COL.steel, mat: "Metal" }); P.sideChair(28.4, -2, [-1, 0]); for (const z of [-4, 0]) P.sideChair(19.8, z, [1, 0]);
	for (const z of [5.6, 20.4]) P.shelf(28, z, [0, z < 10 ? 1 : -1], 20); P.evidenceTable(26, 13, [0, 1]);
	P.gunRack(24, 23.2, [0, 1], 14); P.shelf(24, 38.5, [0, -1], 18, [66, 76, 60]); P.evidenceTable(22, 31, [0, 1]); P.radioCharger(39.8, 31, [-1, 0], 8);
	it.hook("Armory", 22, 3, 31, [14, 6, 10], { Teams: "OCSO" });
	P.counter(13, 59, [0, -1], 9, { id: "booking_desk", color: brown, top: COL.steel, topMat: "Metal" }); P.chair(13, 63, [0, -1]); P.heightChart(15, 40.6, [0, 1]); P.bench(21.4, 41.8, [0, 1], 4, COL.steel);
	for (const z of [40, 52.7]) { P.cellBunk(35, z + 2.3, [1, 0]); P.cellToilet(39.8, z + 9.4, [-1, 0]); }
}

// ================================================================ Ocean County Detention Center, 93.6 x 144.3. Where arrests end up.
// Inmates have the dayroom: their cells start open and officers can lock them. Everything past the block doors is police only.
function jail(at, dir, folder) {
	const it = interior({ name: "Ocean County Detention Center", at, dir, ceiling: 13.6, ext: { color: [158, 158, 154], mat: "Concrete", h: 18.2, trim: [118, 120, 122] } });
	const { prop: P, COL } = it, X = 46.8, Z = 72.1, orange = [196, 108, 44], teal = [86, 116, 124];
	const rows = [-24, -12.6, -1.2, 10.2, 21.6, 33, 44.4], block = {};
	for (let i = 0; i < 6; i++) for (const [side, x] of [["L", [-X, -32]], ["R", [32, X]]]) block["cell" + side + (i + 1)] = { x, z: [rows[i], rows[i + 1]], h: 11, floor: "concrete", wall: "block", base: false, glow: 13 };
	it.rooms({
		visitors: { x: [-X, 6], z: [-Z, -50], floor: "tile", wall: "grey", dado: teal, lights: [3, 1] },
		control: { x: [6, X], z: [-Z, -50], floor: "carpet", wall: "grey", lights: [2, 1] },
		intake: { x: [-X, 14], z: [-50, -24], floor: "epoxy", wall: "block", dado: teal, lights: [3, 2] },
		property: { x: [14, X], z: [-50, -24], floor: "epoxy", wall: "block", lights: [2, 1] },
		dayroom: { x: [-32, 32], z: [-24, 44.4], h: 17, floor: "epoxy", wall: "block", dado: teal, lights: [3, 4], glow: 30 },
		...block,
		gym: { x: [-X, 4], z: [44.4, Z], h: 17, floor: "rubber", wall: "block", bare: true, lights: [3, 1], base: false },
		infirmary: { x: [4, X], z: [44.4, Z], floor: "vinyl", wall: "green", lights: [2, 1] },
	});
	it.opening({ axis: "x", t: -Z, at: -20, w: 10, h: 9.4, style: "glass", slide: true }); win(it, "x", -Z, [-38, -4, 18, 34], { sill: 4.4 });
	it.opening({ axis: "x", t: -50, at: -30, w: 6, access: LAW, free: 0, label: "INTAKE" });
	it.opening({ axis: "z", t: 6, at: -56, access: LAW, free: 1, label: "CONTROL ROOM" });
	it.opening({ kind: "window", axis: "z", t: 6, at: -65, w: 8, sill: 3.4, h: 9 });
	it.opening({ kind: "window", axis: "x", t: -50, at: 10, w: 5, sill: 3.4, h: 9 });
	it.opening({ axis: "z", t: 14, at: -30, access: LAW, free: 1, label: "PROPERTY" });
	it.opening({ axis: "x", t: -24, at: -8, w: 8, access: LAW, label: "CELL BLOCK" });
	it.opening({ kind: "window", axis: "x", t: -24, at: 8, w: 8, sill: 3.4, h: 9 });
	it.opening({ axis: "x", t: 44.4, at: -14, w: 8, label: "RECREATION" });
	it.opening({ axis: "x", t: 44.4, at: 18, w: 6, label: "INFIRMARY" });
	it.opening({ axis: "z", t: -X, at: -37, w: 14, h: 12.6, style: "roll", access: LAW, color: [86, 92, 100] }); // transport bay on the side drive
	for (const t of [-32, 32]) cells(it, "z", t, rows.slice(0, 6).map((z) => [z + 5.7, 1]), { startOpen: true });
	it.build();
	P.counter(-4, -57, [-1, 0], 9, { id: "front_desk", color: teal, mat: "SmoothPlastic" }); P.chair(0.2, -57, [-1, 0]); P.seatRow(-42, -52.4, [0, -1], 3); P.seatRow(-36, -69.8, [0, 1], 3); P.vending(-44.4, -62, [1, 0]);
	it.sign(-16, 11, -50.6, [0, -1], [22, 1.8], "DETENTION CENTER VISITORS", { max: 120 });
	for (const x of [17, 28, 39]) P.desk(x, -58, [0, -1], { w: 8 }); P.wallScreen(40, 8.6, -71.4, [0, 1], 6, 4, "BLOCK A"); P.wallScreen(26, 8.6, -50.7, [0, -1], 16, 4.6, "CAMERAS"); P.cabinets(45, -66, [-1, 0], 3);
	P.counter(-22, -37, [0, -1], 14, { id: "booking_desk", color: teal, mat: "SmoothPlastic", top: COL.steel, topMat: "Metal" }); for (const x of [-25.5, -18.5]) P.chair(x, -32.6, [0, -1]);
	P.heightChart(-3, -49.4, [0, 1]); P.bench(4, -48.2, [0, 1], 8, COL.steel); P.cellToilet(12, -44, [-1, 0]); P.cabinets(-22, -25.7, [0, -1], 5);
	for (const z of [-48.4, -25.6]) P.shelf(31, z, [0, z < -40 ? 1 : -1], 24); P.evidenceTable(34, -37, [0, 1]); P.shelf(45.2, -37, [-1, 0], 9, orange); it.sign(13.4, 11, -44, [-1, 0], [9, 1.2], "INMATE PROPERTY");
	for (const z of [-12, 4, 20, 34]) for (const x of [-13, 13]) { P.table(x, z, [0, 1], 6, 3.4, { id: "dayroom_table", top: COL.steel, mat: "Metal" }); for (const k of [-1, 1]) P.bench(x, z + k * 3, [0, -k], 6, COL.steel); }
	P.wallScreen(0, 11, 43.8, [0, -1], 10, 5, "DAYROOM TV"); it.sign(0, 13.4, -23.4, [0, 1], [12, 2], "CELL BLOCK A", { max: 120 });
	for (let i = 0; i < 6; i++) for (const k of [-1, 1]) {
		const z = rows[i];
		P.cellBunk(k * 41.5, z + 2.4, [k, 0]); P.cellToilet(k * 45, z + 8.4, [-k, 0]);
		it.sign(k * 31.4, 10.2, z + 5.7, [-k, 0], [3.4, 1.1], (k < 0 ? "A" : "B") + (i + 1), { back: teal });
		it.hook("", k * 36.5, 0.6, z + 7, [4, 0.2, 4], undefined, { name: "CellSpawn", group: folder });
	}
	for (const x of [-38, -28]) P.benchPress(x, 60, [0, 1]); P.dumbbells(-33, 70.6, [0, -1]); P.bench(-44.6, 60, [1, 0], 10, COL.steel); it.sign(-20, 12, 71.4, [0, -1], [12, 1.8], "REC ROOM");
	for (const x of [14, 26, 38]) { P.hospitalBed(x, 67, [0, -1]); if (x < 38) P.curtain(x + 6, 67, [1, 0], 7); } P.medCabinet(44.8, 56, [-1, 0], 5); P.desk(34, 49.6, [0, 1], { chair: false }); P.sink(8, 70.6, [0, -1], 1);
}

// ================================================================ Ocean County Medical Center, 130.9 x 109.6
// The ambulance pad is on the left, so the emergency department is too.
function hospital(at, dir) {
	const it = interior({ name: "Ocean County Medical Center", at, dir, ceiling: 13.6, ext: { color: [200, 192, 174], mat: "Limestone", h: 18.2, trim: [222, 216, 202] } });
	const { prop: P, COL } = it, X = 65.4, Z = 54.8, teal = [112, 160, 166];
	it.rooms({
		emergency: { x: [-X, -22], z: [-Z, -8], floor: "vinyl", wall: "white", dado: teal, lights: [3, 3] },
		lobby: { x: [-22, 22], z: [-Z, -20], h: 16, floor: "marble", wall: "cream", lights: [2, 2], warm: true },
		pharmacy: { x: [22, 44], z: [-Z, -20], floor: "vinyl", wall: "green" },
		chapel: { x: [44, X], z: [-Z, -20], floor: "warm", wall: "walnut", warm: true },
		corridor: { x: [-22, X], z: [-20, -8], floor: "vinyl", dado: teal, lights: [5, 1] },
		spine: { x: [-5, 5], z: [-8, 22], floor: "vinyl", dado: teal, lights: [1, 2] },
		imaging: { x: [-X, -38], z: [-8, 22], floor: "vinyl", wall: "blue", lights: [2, 1] },
		surgery: { x: [-38, -5], z: [-8, 22], floor: "vinyl", wall: "green", lights: [2, 2] },
		exam1: { x: [5, 25], z: [-8, 22], floor: "vinyl", lights: [1, 2] }, exam2: { x: [25, 45], z: [-8, 22], floor: "vinyl", lights: [1, 2] }, exam3: { x: [45, X], z: [-8, 22], floor: "vinyl", lights: [1, 2] },
		back: { x: [-X, X], z: [22, 32], floor: "vinyl", dado: teal, lights: [7, 1] },
		lockers: { x: [-X, -42], z: [32, Z], floor: "tile", wall: "grey" }, breakroom: { x: [-42, -18], z: [32, Z], floor: "wood", wall: "cream", warm: true },
		office: { x: [-18, 6], z: [32, Z], floor: "carpet", wall: "cream" }, ward1: { x: [6, 26], z: [32, Z], floor: "vinyl", wall: "blue" }, ward2: { x: [26, 46], z: [32, Z], floor: "vinyl", wall: "blue" }, ward3: { x: [46, X], z: [32, Z], floor: "vinyl", wall: "blue" },
	});
	it.opening({ axis: "x", t: -Z, at: 0, w: 12, h: 9.6, style: "glass", slide: true }); it.opening({ axis: "x", t: -Z, at: -54, w: 12, h: 9.6, style: "glass", slide: true });
	it.sign(-54, 11, -Z + 0.5, [0, 1], [10, 1.4], "AMBULANCE ENTRANCE", { back: COL.red });
	win(it, "x", -Z, [-38, -28], { w: 6 }); win(it, "x", -Z, [-14, 14]); win(it, "x", -Z, [33, 54.5], { w: 9 }); win(it, "z", X, [-42, -30, 2, 14, 43]); win(it, "z", -X, [-42, -22, 43]); win(it, "x", Z, [-30, -6, 16, 36, 55]);
	it.opening({ axis: "z", t: -22, at: -44, w: 8, style: "glass", label: "EMERGENCY" }); it.opening({ axis: "x", t: -20, at: -12, w: 9, style: "glass", label: "PATIENT CARE" });
	it.opening({ axis: "z", t: 22, at: -32, style: "wood", label: "PHARMACY" }); it.opening({ axis: "x", t: -20, at: 55, style: "wood", label: "QUIET ROOM" });
	it.opening({ axis: "z", t: -22, at: -14, w: 8, label: "TO EMERGENCY" }); it.opening({ kind: "open", axis: "x", t: -8, at: 0, w: 8, h: 10 }); it.opening({ kind: "open", axis: "x", t: 22, at: 0, w: 8, h: 10 });
	it.opening({ axis: "x", t: -8, at: -50, w: 8, label: "IMAGING" }); it.opening({ axis: "z", t: -5, at: 7, w: 8, access: "OCEMS,OCFD", free: -1, label: "SURGERY" });
	for (const [i, x] of [15, 35, 55].entries()) { it.opening({ axis: "x", t: -8, at: x, w: 6, style: "wood", label: "EXAM " + (i + 1) }); it.opening({ axis: "x", t: 32, at: x + 1, w: 6, style: "wood", label: "ROOM " + (101 + i) }); }
	it.opening({ axis: "x", t: 22, at: -52, w: 8 }); it.opening({ axis: "x", t: 32, at: -54, access: "OCEMS,OCFD", free: 1, vision: false, label: "STAFF LOCKERS" }); it.opening({ axis: "x", t: 32, at: -30, style: "wood", label: "STAFF BREAK" }); it.opening({ axis: "x", t: 32, at: -6, style: "wood", label: "ADMINISTRATION" });
	it.build();
	P.counter(6, -27, [0, -1], 14, { id: "front_desk", color: [196, 188, 172] }); for (const x of [2.5, 9.5]) P.chair(x, -23, [0, -1]); P.seatRow(19.8, -47.5, [-1, 0], 4); P.seatRow(19.8, -39.2, [-1, 0], 3); P.seatRow(-12, -38, [0, -1], 4); P.coffeeTable(-12, -43, [0, 1]); P.plant(-19.5, -52); P.plant(19.5, -52); P.plant(-19.5, -23);
	it.sign(4, 11.6, -20.6, [0, -1], [20, 2], "OCEAN COUNTY MEDICAL CENTER", { glow: true, max: 130 });
	// emergency: nurses' island in the middle, beds down the left and back walls
	P.counter(-42, -36, [-1, 0], 10, { id: "nurse_station", color: teal, mat: "SmoothPlastic" }); for (const z of [-38.5, -33.5]) P.chair(-38, z, [-1, 0]);
	for (const z of [-36, -26, -16]) { P.hospitalBed(-61, z, [1, 0]); P.monitorCart(-63.6, z + 3, [1, 0]); P.curtain(-60, z + 5, [0, 1], 8); }
	for (const x of [-38, -28]) { P.hospitalBed(x, -13, [0, -1]); P.ivPole(x + 2.6, -10); } P.medCabinet(-36, -53.2, [0, 1], 5); P.sink(-25.4, -53.2, [0, 1], 1); P.seatRow(-24.4, -30, [-1, 0], 4); P.vending(-24, -37, [-1, 0], [40, 90, 120]);
	P.counter(33, -38, [0, -1], 12, { color: [214, 220, 216], mat: "SmoothPlastic" }); for (const x of [28, 37]) P.medCabinet(x, -21.4, [0, -1], 7); P.medCabinet(42.6, -30, [-1, 0], 7); P.seatRow(33, -52.6, [0, 1], 3);
	for (const z of [-46, -41, -36]) for (const x of [49.5, 60]) P.bench(x, z, [0, -1], 7); P.podium(55, -51, [0, 1]); P.plant(47, -52.5); P.plant(62.6, -52.5);
	for (const x of [26, 46]) P.seatRow(x, -18.2, [0, 1], 3); P.vending(62.6, -18, [0, 1]);
	P.scanner(-55, 8, [0, 1]); P.desk(-43, 16, [-1, 0]); P.medCabinet(-41.4, -6.2, [0, 1], 5);
	for (const z of [1, 14]) { P.hospitalBed(-22, z, [1, 0], [96, 150, 140]); P.surgeryLight(-21, z, 13.6); P.monitorCart(-27.6, z + 2.4, [1, 0]); P.ivPole(-27, z - 2.6); } P.medCabinet(-36.6, 2, [1, 0], 6); P.medCabinet(-36.6, 13, [1, 0], 6); P.sink(-14, 20.5, [0, -1], 2);
	for (const x of [5, 25, 45]) { P.hospitalBed(x + 13, 16.6, [0, -1]); P.monitorCart(x + 16.4, 19, [0, -1]); P.sink(x + 2.2, 12, [1, 0], 1); P.medCabinet(x + 4, 20.6, [0, -1], 4); P.sideChair(x + 17, 6, [-1, 0]); P.chair(x + 6, 5, [0, -1]); }
	for (const x of [6, 26, 46]) { P.hospitalBed(x + 14.6, 43, [-1, 0], [196, 176, 150]); P.monitorCart(x + 16.8, 47, [-1, 0]); P.ivPole(x + 16.8, 39); P.sideChair(x + 4, 48, [1, 0]); P.sofa(x + 8, 52.8, [0, -1], 5.4); }
	P.lockers(-63.8, 43, [1, 0], 12, teal); P.lockers(-43.6, 45, [-1, 0], 10, teal); P.bench(-54, 45, [1, 0], 10); it.hook("Locker", -54, 3, 44, [10, 6, 10], { Teams: "OCEMS" });
	P.kitchen(-31, 53.1, [0, -1], 11); P.table(-31, 43, [0, 1], 6, 3.4); for (const x of [-33, -29]) { P.sideChair(x, 39.9, [0, 1]); P.sideChair(x, 46.1, [0, -1]); } P.sofa(-20.2, 42, [-1, 0]);
	for (const x of [-12, -1]) P.desk(x, 44, [0, -1]); P.cabinets(-13, 53, [0, -1], 4); P.plant(4, 52.6);
}

// ================================================================ CSHP Troop B post, 90.9 x 37.6
function highway(at, dir) {
	const it = interior({ name: "CSHP Troop B Post", at, dir, ceiling: 13, ext: { color: [92, 100, 112], mat: "Concrete", h: 18.2, trim: [60, 66, 76] } });
	const { prop: P, COL } = it, X = 45.4, Z = 18.8, grey = [86, 92, 102], tan = [150, 132, 100];
	it.rooms({
		lobby: { x: [-12, 12], z: [-Z, 1], floor: "tile", wall: "cream", dado: grey, lights: [2, 1] },
		office: { x: [-X, -12], z: [-Z, 1], floor: "carpet", lights: [2, 1] },
		lockers: { x: [12, X], z: [-Z, 1], floor: "tile", wall: "grey", lights: [2, 1] },
		breakroom: { x: [-X, -20], z: [1, Z], floor: "wood", wall: "cream", warm: true },
		interview: { x: [-20, 0], z: [1, Z], floor: "tile", wall: "grey" },
		armory: { x: [0, 22], z: [1, Z], floor: "rubber", wall: "block" },
		evidence: { x: [22, X], z: [1, Z], floor: "epoxy", wall: "block" },
	});
	it.opening({ axis: "x", t: -Z, at: 0, w: 10, h: 9.4, style: "glass", slide: true }); win(it, "x", -Z, [-38, -27, -18, 20, 29, 38]); win(it, "z", -X, [10], { w: 8 });
	it.opening({ axis: "z", t: -12, at: -10, style: "wood", access: LAW, free: -1, label: "TROOPERS" }); it.opening({ axis: "z", t: 12, at: -10, access: LAW, free: 1, vision: false, label: "LOCKER ROOM" });
	it.opening({ axis: "x", t: 1, at: -7, access: LAW, free: 1, label: "INTERVIEW" }); it.opening({ axis: "x", t: 1, at: 7, access: LAW, free: 1, label: "ARMORY" });
	it.opening({ axis: "x", t: 1, at: -32, style: "wood", label: "BREAK ROOM" }); it.opening({ axis: "x", t: 1, at: 32, access: LAW, free: 1, label: "EVIDENCE" }); it.opening({ axis: "z", t: -X, at: -9, access: LAW, free: 1 });
	it.build();
	P.counter(0, -6.5, [0, -1], 10, { id: "front_desk", color: grey, mat: "SmoothPlastic" }); P.chair(0, -2.6, [0, -1]); P.plant(-10, -16.8); P.plant(10, -16.8); it.sign(0, 11.2, 0.4, [0, -1], [18, 1.6], "CAROLINA STATE HIGHWAY PATROL", { max: 110 });
	for (const x of [-39, -30.5, -22]) P.desk(x, -10, [0, -1]); P.cabinets(-20, -0.7, [0, -1], 4); P.board(-43, 6.4, 0.3, [0, -1], 3.6, 3.6);
	P.lockers(39.2, -0.6, [0, -1], 5, tan); P.lockers(22, -0.6, [0, -1], 8, tan); P.lockers(43.9, -10, [-1, 0], 8, tan); P.bench(28, -9, [0, 1], 10); it.hook("Locker", 28, 3, -8, [16, 6, 8], { Teams: "CSHP" });
	P.kitchen(-34, 17.1, [0, -1], 9); P.table(-25, 8, [1, 0], 5, 3.2); for (const z of [6.6, 9.4]) P.sideChair(-22.2, z, [-1, 0]);
	P.table(-10, 11.5, [0, 1], 6, 3.4, { id: "interview_table", top: COL.steel, mat: "Metal" }); P.sideChair(-10, 15.6, [0, -1]); for (const x of [-12, -8]) P.sideChair(x, 7.4, [0, 1]);
	P.gunRack(11, 17.6, [0, -1], 13); P.shelf(1.6, 11, [1, 0], 9, [66, 76, 60]); P.radioCharger(20.8, 8, [-1, 0], 6); it.hook("Armory", 11, 3, 11, [12, 6, 8], { Teams: "CSHP" });
	P.shelf(33, 17.2, [0, -1], 18); P.evidenceTable(40, 8, [1, 0]);
}

// ================================================================ Ocean County Fire Station 1, inside its mesh shell (192 x 112).
// Bays line up with the four red doors, the entry door is the sixth bay along.
function fire(at, dir) {
	const it = interior({ name: "Fire Station 1", at, dir, ceiling: 13.6, ext: { color: [142, 72, 56], mat: "Brick", h: 17.4, t: 2.4 } });
	const { prop: P, COL } = it, X = 92, Z = 52, red = [150, 44, 40], FIRE = "OCFD,OCEMS";
	const bay = { floor: "epoxy", wall: "block", h: 16.4, bare: true, lights: [3, 3], base: false };
	it.rooms({
		baysL: { x: [-X, -28], z: [-Z, 14], ...bay }, baysR: { x: [28, X], z: [-Z, 14], ...bay },
		watch: { x: [-28, 28], z: [-Z, -24], floor: "tile", wall: "cream", dado: red, lights: [3, 1] },
		day: { x: [-28, 6], z: [-24, 14], floor: "wood", wall: "cream", lights: [2, 2], warm: true },
		kitchen: { x: [6, 28], z: [-24, 14], floor: "tile", wall: "cream", warm: true, lights: [1, 2] },
		hall: { x: [-X, X], z: [14, 24], floor: "tile", dado: red, lights: [8, 1] },
		workshop: { x: [-X, -58], z: [24, Z], floor: "epoxy", wall: "block", lights: [2, 1] }, gym: { x: [-58, -26], z: [24, Z], floor: "rubber", wall: "grey", lights: [2, 1] },
		lockers: { x: [-26, 4], z: [24, Z], floor: "tile", wall: "tile", lights: [2, 2] },
		bunkA: { x: [4, 34], z: [24, Z], floor: "warm", wall: "blue", lights: [2, 1], glow: 16, warm: true }, bunkB: { x: [34, 64], z: [24, Z], floor: "warm", wall: "blue", lights: [2, 1], glow: 16, warm: true },
		chief: { x: [64, X], z: [24, Z], floor: "carpet", wall: "walnut", warm: true },
	});
	for (const x of [-72, -40, 40, 72]) it.opening({ axis: "x", t: -Z, at: x, w: 13.3, h: 13.4, style: "roll", color: [176, 40, 36], vision: true, access: FIRE, free: 1 });
	it.opening({ axis: "x", t: -Z, at: 8, w: 7, h: 10, style: "glass" });
	it.opening({ axis: "z", t: -28, at: -38, w: 5, access: FIRE, free: 1, label: "APPARATUS BAY" }); it.opening({ axis: "z", t: 28, at: -38, w: 5, access: FIRE, free: -1, label: "APPARATUS BAY" });
	it.opening({ axis: "x", t: -24, at: -10, w: 6, style: "wood", access: FIRE, free: 1, label: "CREW ONLY" }); it.opening({ kind: "open", axis: "z", t: 6, at: -6, w: 14, h: 10 });
	it.opening({ axis: "z", t: -28, at: 4, w: 8 }); it.opening({ axis: "z", t: 28, at: 4, w: 8 }); it.opening({ kind: "open", axis: "x", t: 14, at: -10, w: 10, h: 10 });
	it.opening({ axis: "x", t: 14, at: -60, w: 8 }); it.opening({ axis: "x", t: 14, at: 60, w: 8 });
	for (const [x, l, s] of [[-74, "WORKSHOP"], [-42, "GYM"], [-11, "LOCKERS"], [19, "BUNK ROOM A", "wood"], [49, "BUNK ROOM B", "wood"], [78, "FIRE CHIEF", "wood"]]) it.opening({ axis: "x", t: 24, at: x, label: l, style: s });
	it.build();
	P.counter(-4, -33, [0, -1], 12, { id: "front_desk", color: red, mat: "SmoothPlastic" }); for (const x of [-7, -1]) P.chair(x, -29, [0, -1]); P.seatRow(21, -26.4, [0, -1], 3, red); P.plant(25, -49); P.plant(-25, -49); P.wallScreen(-18, 8.4, -24.6, [0, -1], 7, 4, "STATION 1\nCALLS"); it.sign(12, 10.8, -24.6, [0, -1], [17, 1.8], "OCEAN COUNTY FIRE", { back: red, max: 110 });
	for (const k of [-1, 1]) {
		P.turnout(k * 90.4, -18, [-k, 0], 12); P.turnout(k * 29.6, -18, [k, 0], 9); P.hoseRack(k * 82, 12.6, [0, -1]); P.shelf(k * 40, 12.6, [0, -1], 12, red);
		P.toolChest(k * 90.4, 0, [-k, 0]); P.extinguisher(k * 29, -30, [k, 0]);
		for (const x of [40, 72]) for (const s of [-6.4, 6.4]) it.box(k < 0 ? "baysL" : "baysR", "FloorLine", [k * x + s - 0.2, k * x + s + 0.2], [0.01, 0.05], [-48, 4], [COL.yellow, "SmoothPlastic"], { ghost: true });
	}
	it.hook("Locker", -84, 3, -18, [8, 6, 12], { Teams: "OCFD" }); it.sign(-91.4, 9.6, -18, [1, 0], [10, 1.4], "TURNOUT GEAR", { back: red }); it.sign(91.4, 9.6, -18, [-1, 0], [10, 1.4], "TURNOUT GEAR", { back: red });
	P.sofa(-18, -13, [0, 1], 7, [104, 58, 50]); P.sofa(-24, -5, [1, 0], 7, [104, 58, 50]); P.coffeeTable(-17, -6, [0, 1]); P.wallScreen(-20, 7.4, 13.4, [0, -1], 8, 4.6, "CREW TV"); P.board(0, 6.6, -23.4, [0, 1], 6, 4);
	P.kitchen(15, -22.2, [0, 1], 10); P.range(25.8, -14, [-1, 0]); P.table(17, -4, [0, 1], 9, 4); for (const x of [14, 17, 20]) { P.sideChair(x, -7.4, [0, 1], red); P.sideChair(x, -0.6, [0, -1], red); }
	P.workbench(-75, 50.4, [0, -1], 14); P.toolChest(-64, 50.6, [0, -1]); P.shelf(-90.4, 38, [1, 0], 14); P.hoseRack(-60, 36, [-1, 0]);
	for (const x of [-50, -42]) P.benchPress(x, 42, [0, 1]); P.dumbbells(-34, 50.8, [0, -1]); P.bench(-28.2, 38, [-1, 0], 8); P.board(-42, 6.6, 51.4, [0, -1], 8, 4, false);
	P.lockers(-24.6, 36, [1, 0], 10, red); P.bench(-19, 36, [1, 0], 8); for (const x of [-22, -17, -12]) P.shower(x, 49.7, [0, -1]); P.sink(2.6, 36, [-1, 0], 3); for (const x of [-5, -0.6]) P.toilet(x, 50, [0, -1]); P.partition(-2.8, 49.8, [0, 1]); P.partition(-7.2, 49.8, [0, 1]);
	for (const a of [4, 34]) { for (const x of [5, 12, 19, 26]) P.bunk(a + x, 47.6, [0, -1], red); P.lockers(a + 4.6, 25.6, [0, 1], 5, red); P.lockers(a + 25, 25.6, [0, 1], 5, red); }
	P.desk(80, 42, [0, -1], { w: 8, top: COL.walnut }); for (const x of [77.5, 82.5]) P.sideChair(x, 36.6, [0, 1], red); P.cabinets(89, 50.4, [0, -1], 3); P.plant(67, 49.6); P.sofa(90, 35, [-1, 0], 6, [104, 58, 50]);
}

module.exports = { sheriff, jail, hospital, highway, fire };
