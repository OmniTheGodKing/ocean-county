"use strict";
// Draws the original shirt and pants textures for the Clothing Locker and writes assets/clothing/manifest.json.
//   node tools/clothing/make_clothing.js            draw everything
//   node tools/clothing/make_clothing.js gpd_classb_long   draw only the textures an outfit id uses
//   node tools/clothing/make_clothing.js --check    compare the manifest ids with src/shared/Outfits.luau
// No third-party art, no downloads: every pixel comes from canvas.js.
//
// Template: classic Roblox clothing, 585 x 559. The docs give the region sizes (128x128 torso front and back,
// 64x128 torso sides and arm/leg faces, 128x64 torso top and bottom, 64x64 limb tops and bottoms). The
// positions below are the standard template's. Face order on a limb is right, front, left, back.

const fs = require("fs");
const path = require("path");
const { Canvas, CLOTH, HARD, TAPE } = require("./canvas");

const ROOT = path.resolve(__dirname, "..", "..");
const OUT = path.join(ROOT, "assets", "clothing");

const T = {
	torso: { top: [231, 8, 128, 64], front: [231, 74, 128, 128], back: [427, 74, 128, 128], right: [165, 74, 64, 128], left: [361, 74, 64, 128], bottom: [231, 204, 128, 64] },
	// Right arm / right leg
	rLimb: { top: [217, 289, 64, 64], R: [19, 355, 64, 128], F: [83, 355, 64, 128], L: [147, 355, 64, 128], B: [211, 355, 64, 128], bottom: [217, 483, 64, 64] },
	// Left arm / left leg
	lLimb: { top: [308, 289, 64, 64], R: [308, 355, 64, 128], F: [372, 355, 64, 128], L: [436, 355, 64, 128], B: [500, 355, 64, 128], bottom: [308, 483, 64, 64] },
};

const mul = (c, f) => [Math.min(255, c[0] * f), Math.min(255, c[1] * f), Math.min(255, c[2] * f)];
const mix = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const BLACK = [0, 0, 0], WHITE = [255, 255, 255];
const SILVER = [196, 202, 210], GOLD = [208, 170, 70], BRASS = [190, 150, 62];
const LEATHER = [24, 24, 26];

function useFace(c, r) { c.setClip(r[0], r[1], r[2], r[3]); }

function fillFace(c, r, base, plaid) {
	useFace(c, r);
	c.rect(r[0], r[1], r[2], r[3], base, 1, CLOTH);
	if (plaid) {
		// Bands every 24 px (wide, soft) and every 12 px (thin), both ways, aligned to the sheet so faces line up
		for (let x = r[0] - (r[0] % 24); x < r[0] + r[2]; x += 24) c.rect(x + 6, r[1], 9, r[3], plaid.color, 0.38, CLOTH);
		for (let y = r[1] - (r[1] % 24); y < r[1] + r[3]; y += 24) c.rect(r[0], y + 6, r[2], 9, plaid.color, 0.38, CLOTH);
		for (let x = r[0] - (r[0] % 12); x < r[0] + r[2]; x += 24) c.rect(x + 3, r[1], 1.5, r[3], plaid.line, 0.5, CLOTH);
		for (let y = r[1] - (r[1] % 12); y < r[1] + r[3]; y += 24) c.rect(r[0], y + 3, r[2], 1.5, plaid.line, 0.5, CLOTH);
	}
}

// Darkens the edges of a face so the form reads (sides: any of l r t b)
function edgeShade(c, r, sides, amt = 0.22, w = 9) {
	useFace(c, r);
	if (sides.includes("l")) c.grad(r[0], r[1], w, r[3], BLACK, amt, 0, false);
	if (sides.includes("r")) c.grad(r[0] + r[2] - w, r[1], w, r[3], BLACK, 0, amt, false);
	if (sides.includes("t")) c.grad(r[0], r[1], r[2], w, BLACK, amt, 0, true);
	if (sides.includes("b")) c.grad(r[0], r[1] + r[3] - w, r[2], w, BLACK, 0, amt, true);
}

// ---------------------------------------------------------------- emblems
function polyScaled(c, pts, cx, cy, r, col, alpha = 1, mat = HARD) {
	c.poly(pts.map((p) => [cx + p[0] * r, cy + p[1] * r]), col, alpha, mat);
}
const SHIELD = [[-1, -0.9], [1, -0.9], [1, 0.12], [0.66, 0.66], [0, 1.08], [-0.66, 0.66], [-1, 0.12]];

function starPts(n, outer, inner) {
	const pts = [];
	for (let i = 0; i < n * 2; i++) {
		const a = (Math.PI * i) / n - Math.PI / 2, r = i % 2 === 0 ? outer : inner;
		pts.push([Math.cos(a) * r, Math.sin(a) * r]);
	}
	return pts;
}

// kind: shield (GPD), star (OCSO only), disc (CSHP), diamond (SBI), cross (OCFD), asterisk (OCEMS), bolt/gear (work)
function emblem(c, kind, cx, cy, r, metal, inner, text) {
	const dark = mul(metal, 0.45), lit = mul(metal, 1.18);
	if (kind === "shield") {
		polyScaled(c, SHIELD, cx, cy, r * 1.14, dark);
		polyScaled(c, SHIELD, cx, cy, r, metal);
		polyScaled(c, SHIELD, cx - r * 0.04, cy - r * 0.05, r * 0.9, lit, 0.45);
		polyScaled(c, SHIELD, cx, cy, r * 0.74, inner);
		c.rect(cx - r * 0.5, cy - r * 0.12, r, r * 0.22, metal, 1, HARD);
	} else if (kind === "star") {
		polyScaled(c, starPts(5, 1.12, 0.5), cx, cy, r, dark);
		polyScaled(c, starPts(5, 1, 0.46), cx, cy, r, metal);
		polyScaled(c, starPts(5, 0.92, 0.42), cx - r * 0.04, cy - r * 0.04, r, lit, 0.4);
		for (const p of starPts(5, 1, 1).filter((_, i) => i % 2 === 0)) c.circle(cx + p[0] * r, cy + p[1] * r, r * 0.2, metal, 1, HARD);
		c.circle(cx, cy, r * 0.42, dark);
		c.circle(cx, cy, r * 0.34, inner);
	} else if (kind === "disc") {
		c.circle(cx, cy, r * 1.1, dark, 1, HARD);
		c.circle(cx, cy, r, metal, 1, HARD);
		c.circle(cx - r * 0.05, cy - r * 0.05, r * 0.9, lit, 0.4, HARD);
		c.circle(cx, cy, r * 0.74, inner, 1, HARD);
		// pine and road: a tree over a bar, original to this game
		c.poly([[cx, cy - r * 0.55], [cx + r * 0.36, cy + r * 0.05], [cx - r * 0.36, cy + r * 0.05]], metal, 1, HARD);
		c.poly([[cx, cy - r * 0.25], [cx + r * 0.46, cy + r * 0.38], [cx - r * 0.46, cy + r * 0.38]], metal, 1, HARD);
		c.rect(cx - r * 0.07, cy + r * 0.38, r * 0.14, r * 0.14, metal, 1, HARD);
	} else if (kind === "diamond") {
		const D = [[0, -1.12], [1, 0], [0, 1.12], [-1, 0]];
		polyScaled(c, D, cx, cy, r * 1.12, dark);
		polyScaled(c, D, cx, cy, r, metal);
		polyScaled(c, D, cx - r * 0.04, cy - r * 0.05, r * 0.86, lit, 0.4);
		polyScaled(c, D, cx, cy, r * 0.62, inner);
		c.rect(cx - r * 0.34, cy - r * 0.08, r * 0.68, r * 0.16, metal, 1, HARD);
	} else if (kind === "cross") {
		const A = r * 0.46, B = r;
		const plus = [[-A, -B], [A, -B], [A, -A], [B, -A], [B, A], [A, A], [A, B], [-A, B], [-A, A], [-B, A], [-B, -A], [-A, -A]];
		polyScaled(c, plus.map((p) => [p[0] / r, p[1] / r]), cx, cy, r * 1.1, dark);
		polyScaled(c, plus.map((p) => [p[0] / r, p[1] / r]), cx, cy, r, metal);
		c.circle(cx, cy, r * 0.46, dark, 1, HARD);
		c.circle(cx, cy, r * 0.36, inner, 1, HARD);
	} else if (kind === "asterisk") {
		c.circle(cx, cy, r * 1.08, dark, 1, HARD);
		c.circle(cx, cy, r, inner, 1, HARD);
		for (let i = 0; i < 3; i++) {
			const a = (Math.PI * i) / 3 + Math.PI / 2;
			c.line(cx - Math.cos(a) * r * 0.82, cy - Math.sin(a) * r * 0.82, cx + Math.cos(a) * r * 0.82, cy + Math.sin(a) * r * 0.82, r * 0.34, metal, 1, HARD);
		}
	} else if (kind === "gear") {
		c.circle(cx, cy, r, metal, 1, HARD);
		c.circle(cx, cy, r * 0.62, inner, 1, HARD);
		for (let i = 0; i < 8; i++) {
			const a = (Math.PI * 2 * i) / 8;
			c.circle(cx + Math.cos(a) * r, cy + Math.sin(a) * r, r * 0.22, metal, 1, HARD);
		}
	}
	if (text) c.text(text, cx, cy + (kind === "shield" || kind === "disc" ? r * 0.02 : 0), Math.max(0.5, r / 14), mul(metal, 0.6), 0.9);
}

// A cloth patch (shoulder or chest): backing colour, border, emblem
function patch(c, cx, cy, w, h, backing, border, kind, metal, inner) {
	c.rect(cx - w / 2 - 1, cy - h / 2 - 1, w + 2, h + 2, mul(backing, 0.5), 0.6, CLOTH);
	c.rect(cx - w / 2, cy - h / 2, w, h, border, 1, CLOTH);
	c.rect(cx - w / 2 + 1.8, cy - h / 2 + 1.8, w - 3.6, h - 3.6, backing, 1, CLOTH);
	c.stitch(cx - w / 2 + 1, cy - h / 2 + 1, cx + w / 2 - 1, cy - h / 2 + 1, mul(border, 0.8), 0.4, 1.6, 1.2);
	emblem(c, kind, cx, cy, Math.min(w, h) * 0.34, metal, inner);
}

function button(c, x, y, r, col) {
	c.circle(x, y, r, mul(col, 0.5), 1, HARD);
	c.circle(x - 0.1, y - 0.1, r * 0.82, col, 1, HARD);
	c.circle(x - r * 0.25, y - r * 0.2, r * 0.18, WHITE, 0.5, HARD);
	c.circle(x - r * 0.25, y, r * 0.14, BLACK, 0.5, HARD);
	c.circle(x + r * 0.25, y, r * 0.14, BLACK, 0.5, HARD);
}

// ---------------------------------------------------------------- shirts
// s: { base, sleeves, fabric, collar, collarColor, placket, pockets, epaulets, trim, plaid, hem,
//      pants, beltColor, emblem:{kind,metal,inner}, patch:{kind,metal,inner,backing}, nameplate, back:{text,color,size},
//      tie, bands:[{y,h,color,tape}], armBands:[{y,h,color,tape}], zip, cuffs, undershirt, gloves }
function drawShirt(s) {
	const c = new Canvas(585, 559);
	const base = s.base, dark = mul(base, 0.8), light = mul(base, 1.14);
	const collar = s.collarColor || mul(base, 1.06);
	const trim = s.trim || mul(base, 0.7);
	const pantsCol = s.pants || [28, 28, 32];
	const beltCol = s.beltColor || LEATHER;
	const long = s.sleeves !== "short";
	const plaid = s.plaid ? { color: s.plaid, line: mul(s.plaid, 0.55) } : null;

	// Torso: four faces, belt wraps all the way round
	for (const k of ["front", "back", "right", "left"]) {
		const r = T.torso[k];
		fillFace(c, r, base, plaid);
		useFace(c, r);
		// blousing above the belt, belt, trousers below
		c.grad(r[0], r[1] + 88, r[2], 16, BLACK, 0, 0.2, true);
		c.rect(r[0], r[1] + 104, r[2], 24, pantsCol, 1, CLOTH);
		c.rect(r[0], r[1] + 102, r[2], 11, beltCol, 1, HARD);
		c.grad(r[0], r[1] + 102, r[2], 11, WHITE, 0.14, 0, true);
		c.stitch(r[0], r[1] + 104, r[0] + r[2], r[1] + 104, [90, 90, 94], 0.5, 1.6, 1.4);
		c.stitch(r[0], r[1] + 111, r[0] + r[2], r[1] + 111, [90, 90, 94], 0.5, 1.6, 1.4);
		c.grad(r[0], r[1] + 113, r[2], 6, BLACK, 0.35, 0, true);
		for (const b of s.bands || []) {
			c.rect(r[0], r[1] + b.y, r[2], b.h, b.color, 1, b.tape ? TAPE : CLOTH);
			c.rect(r[0], r[1] + b.y, r[2], 0.8, BLACK, 0.25, b.tape ? TAPE : CLOTH);
		}
	}
	// Torso side faces: side seam, arm hole fold
	for (const k of ["right", "left"]) {
		const r = T.torso[k];
		useFace(c, r);
		c.seam(r[0] + r[2] / 2, r[1] + 8, r[0] + r[2] / 2, r[1] + 100, 0.6);
		c.grad(r[0], r[1], r[2], 16, BLACK, 0.25, 0, true);
		edgeShade(c, r, "lr", 0.16, 8);
	}
	// Top and bottom of the torso
	fillFace(c, T.torso.top, base, plaid);
	useFace(c, T.torso.top);
	c.rect(T.torso.top[0] + 38, T.torso.top[1] + 14, 52, 38, collar, 1, CLOTH);
	c.rect(T.torso.top[0] + 44, T.torso.top[1] + 20, 40, 26, s.undershirt || dark, 1, CLOTH);
	edgeShade(c, T.torso.top, "lrtb", 0.2, 7);
	fillFace(c, T.torso.bottom, pantsCol);

	// ---- front
	const F = T.torso.front, cx = F[0] + 64, y0 = F[1];
	useFace(c, F);
	// Placket / zipper down the middle
	const top = y0 + 20;
	if (s.placket === "buttons" || s.placket === "double" || s.placket === "polo") {
		const bottom = s.placket === "polo" ? y0 + 46 : y0 + 100;
		const firstButton = s.placket === "double" ? y0 + 58 : top + 8;
		c.rect(cx - 5, top - 2, 10, bottom - top + 2, mul(base, 0.94), 1, CLOTH);
		c.seam(cx - 5, top, cx - 5, bottom, 0.8);
		c.seam(cx + 5, top, cx + 5, bottom, 0.8);
		const step = s.placket === "polo" ? 12 : 14;
		for (let y = firstButton; y <= bottom - 2; y += step) {
			if (s.placket === "double") { button(c, cx - 11, y, 3.2, s.button || BRASS); button(c, cx + 11, y, 3.2, s.button || BRASS); }
			else button(c, cx, y, 2.6, s.button || mul(base, 1.4));
		}
		if (s.placket === "double") { c.line(cx - 26, y0 + 20, cx - 3, y0 + 100, 1.2, BLACK, 0.2); c.line(cx + 26, y0 + 20, cx + 3, y0 + 100, 1.2, BLACK, 0.2); }
	} else if (s.placket === "zip") {
		c.line(cx, top - 6, cx, y0 + 102, 1.6, BLACK, 0.45);
		for (let y = top - 4; y < y0 + 102; y += 2.4) c.rect(cx - 2.4, y, 4.8, 1, [170, 172, 178], 0.9, HARD);
		c.rect(cx - 3, top - 8, 6, 8, [150, 152, 158], 1, HARD);
		c.seam(cx - 4, top, cx - 4, y0 + 102, 0.7);
		c.seam(cx + 4, top, cx + 4, y0 + 102, 0.7);
	}

	// Chest pockets (viewer right = wearer's left), badge and name plate. Drawn after the collar so lapels never cover them.
	const drawChest = () => {
	const pocket = (px, py, w, h, kind) => {
		if (kind === "flap") {
			c.rect(px, py, w, h, mul(base, 0.96), 1, CLOTH);
			c.rect(px - 1, py + 1, w + 2, h, BLACK, 0.12, CLOTH);
			c.poly([[px, py], [px + w, py], [px + w, py + h * 0.55], [px + w / 2, py + h * 0.72], [px, py + h * 0.55]], base, 1, CLOTH);
			c.poly([[px, py + h * 0.55], [px + w / 2, py + h * 0.72], [px + w, py + h * 0.55], [px + w, py + h * 0.62], [px + w / 2, py + h * 0.8], [px, py + h * 0.62]], BLACK, 0.25, CLOTH);
			c.stitch(px + 1.5, py + 1.5, px + w - 1.5, py + 1.5, mul(base, 1.3), 0.5);
			button(c, px + w / 2, py + h * 0.5, 2.1, s.button || mul(base, 1.45));
			c.seam(px, py, px, py + h * 0.55, 0.7); c.seam(px + w, py, px + w, py + h * 0.55, 0.7);
		} else if (kind === "patch") {
			c.rect(px - 1, py + 1, w + 2, h, BLACK, 0.14, CLOTH);
			c.rect(px, py, w, h, mul(base, 1.03), 1, CLOTH);
			c.seam(px, py, px, py + h, 0.7); c.seam(px + w, py, px + w, py + h, 0.7); c.seam(px, py + h, px + w, py + h, 0.7);
			c.stitch(px + 1.5, py + 1.5, px + w - 1.5, py + 1.5, mul(base, 1.35), 0.55);
			c.stitch(px + 1.5, py + 1.5, px + 1.5, py + h - 1.5, mul(base, 1.35), 0.4);
			c.stitch(px + w - 1.5, py + 1.5, px + w - 1.5, py + h - 1.5, mul(base, 1.35), 0.4);
		} else if (kind === "zip") {
			c.rect(px, py, w, 3, BLACK, 0.45, HARD);
			for (let x = px; x < px + w; x += 2.4) c.rect(x, py + 0.4, 1.2, 2, [170, 172, 178], 0.9, HARD);
			c.rect(px + w - 5, py - 1, 4, 5, [150, 152, 158], 1, HARD);
		}
	};
	if (s.pockets && s.pockets !== "none") {
		const kind = s.pockets === "cargoflap" ? "flap" : s.pockets;
		pocket(cx + 14, y0 + (kind === "zip" ? 40 : 50), 34, kind === "flap" ? 30 : 26, kind);
		pocket(cx - 48, y0 + (kind === "zip" ? 40 : 50), 34, kind === "flap" ? 30 : 26, kind);
		if (s.pockets === "cargoflap" || s.lowerPockets) {
			pocket(cx + 8, y0 + 74, 38, 24, "patch");
			pocket(cx - 46, y0 + 74, 38, 24, "patch");
		}
	}
	// Badge on the wearer's left, name plate on the right
	if (s.emblem) emblem(c, s.emblem.kind, cx + 30, y0 + 36, s.emblem.size || 11, s.emblem.metal || SILVER, s.emblem.inner || [20, 28, 52]);
	if (s.nameplate) {
		const nx = cx - 48, ny = y0 + 32;
		c.rect(nx - 0.5, ny + 1, 36, 11, BLACK, 0.3, HARD);
		c.rect(nx, ny, 35, 10, s.plateColor || [14, 14, 16], 1, HARD);
		c.rect(nx, ny, 35, 1, WHITE, 0.2, HARD);
		c.text(s.nameplate, nx + 17.5, ny + 5.3, 0.85, s.plateText || SILVER, 1);
	}
	if (s.chestText) c.text(s.chestText.text, cx + (s.chestText.dx || 0), y0 + (s.chestText.y || 46), s.chestText.size || 1, s.chestText.color, 1, CLOTH);
	};

	// Neck and collar
	const collarDark = mul(collar, 0.6);
	switch (s.collar) {
		case "point": case "lapel": {
			const w = s.collar === "lapel" ? 34 : 26;
			c.poly([[cx - 4, y0], [cx + 4, y0], [cx, y0 + 16]], s.undershirt || [24, 24, 28], 1, CLOTH);
			if (s.collar === "lapel") {
				// Shirt and tie V, then jacket lapels
				c.poly([[cx - 20, y0], [cx + 20, y0], [cx, y0 + 66]], s.shirtColor || [232, 232, 236], 1, CLOTH);
			}
			for (const m of [-1, 1]) {
				const sh = [[cx + m * 3, y0 + 12], [cx + m * (w - 2), y0 + 2], [cx + m * (w - 6), y0 + 20]];
				c.poly([[cx + m * 3, y0 + 1], [cx + m * w, y0 + 1], [cx + m * (w - 4), y0 + 20], [cx + m * 3, y0 + 16]], BLACK, 0.3, CLOTH);
				if (s.collar === "lapel") {
					c.poly([[cx + m * 3, y0 + 62], [cx + m * 20, y0], [cx + m * 36, y0], [cx + m * 34, y0 + 30], [cx + m * 22, y0 + 38], [cx + m * 14, y0 + 62]], base, 1, CLOTH);
					c.poly([[cx + m * 20, y0], [cx + m * 36, y0], [cx + m * 34, y0 + 26], [cx + m * 26, y0 + 14]], light, 0.55, CLOTH);
					c.seam(cx + m * 26, y0 + 14, cx + m * 34, y0 + 26, 1);
					c.seam(cx + m * 20, y0, cx + m * 14, y0 + 62, 1);
				} else {
					c.poly([[cx + m * 3, y0], [cx + m * w, y0], [cx + m * (w - 5), y0 + 18], [cx + m * 4, y0 + 15]], collar, 1, CLOTH);
					c.poly([[cx + m * 3, y0], [cx + m * w, y0], [cx + m * (w - 2), y0 + 6], [cx + m * 3, y0 + 5]], WHITE, 0.08, CLOTH);
					c.seam(cx + m * 4, y0 + 15, cx + m * (w - 5), y0 + 18, 1);
					c.stitch(cx + m * 5, y0 + 13, cx + m * (w - 7), y0 + 16, mul(collar, 1.3), 0.5, 1.6, 1.2);
				}
			}
			break;
		}
		case "band": {
			c.rect(cx - 30, y0, 60, 11, collar, 1, CLOTH);
			c.rect(cx - 30, y0 + 10, 60, 1, BLACK, 0.3, CLOTH);
			c.stitch(cx - 30, y0 + 8, cx + 30, y0 + 8, mul(collar, 1.3), 0.5, 1.6, 1.2);
			c.poly([[cx - 4, y0], [cx + 4, y0], [cx, y0 + 6]], [20, 20, 24], 1, CLOTH);
			break;
		}
		case "polo": {
			c.poly([[cx - 4, y0], [cx + 4, y0], [cx, y0 + 12]], [26, 26, 30], 1, CLOTH);
			for (const m of [-1, 1]) {
				c.poly([[cx + m * 3, y0 + 14], [cx + m * 24, y0], [cx + m * 10, y0], [cx + m * 2, y0 + 3]], BLACK, 0.3, CLOTH);
				c.poly([[cx + m * 2, y0 + 13], [cx + m * 25, y0 - 1], [cx + m * 26, y0 + 4], [cx + m * 14, y0 + 20]], collar, 1, CLOTH);
				c.seam(cx + m * 14, y0 + 20, cx + m * 2, y0 + 13, 0.8);
			}
			break;
		}
		case "crew": {
			c.poly([[cx - 20, y0], [cx + 20, y0], [cx + 16, y0 + 9], [cx, y0 + 13], [cx - 16, y0 + 9]], collarDark, 1, CLOTH);
			c.poly([[cx - 16, y0], [cx + 16, y0], [cx + 13, y0 + 5], [cx, y0 + 9], [cx - 13, y0 + 5]], [26, 26, 30], 1, CLOTH);
			break;
		}
		case "vneck": {
			c.poly([[cx - 22, y0], [cx + 22, y0], [cx, y0 + 30]], s.undershirt || mul(base, 0.6), 1, CLOTH);
			c.poly([[cx - 22, y0], [cx - 17, y0], [cx, y0 + 25], [cx, y0 + 30]], trim, 1, CLOTH);
			c.poly([[cx + 22, y0], [cx + 17, y0], [cx, y0 + 25], [cx, y0 + 30]], trim, 1, CLOTH);
			break;
		}
		case "hood": {
			c.poly([[cx - 34, y0], [cx + 34, y0], [cx + 30, y0 + 20], [cx, y0 + 26], [cx - 30, y0 + 20]], s.furColor || [210, 204, 190], 1, CLOTH);
			for (let i = 0; i < 160; i++) {
				const a = (i / 160) * Math.PI, rx = cx + Math.cos(a) * 31, ry = y0 + 4 + Math.sin(a) * 20;
				c.line(rx, ry, rx + Math.cos(a) * 4, ry + 3, 0.9, mul(s.furColor || [210, 204, 190], 0.78 + ((i * 37) % 11) / 40), 0.55, CLOTH);
			}
			c.poly([[cx - 8, y0], [cx + 8, y0], [cx, y0 + 12]], [26, 26, 30], 1, CLOTH);
			break;
		}
		default:
			break;
	}
	if (s.tie) {
		c.poly([[cx - 4, y0 + 7], [cx + 4, y0 + 7], [cx + 3, y0 + 14], [cx - 3, y0 + 14]], mul(s.tie, 0.8), 1, CLOTH);
		c.poly([[cx - 3, y0 + 14], [cx + 3, y0 + 14], [cx + 7, y0 + 78], [cx, y0 + 86], [cx - 7, y0 + 78]], s.tie, 1, CLOTH);
		c.line(cx - 1, y0 + 16, cx - 4, y0 + 78, 1, WHITE, 0.14, CLOTH);
		c.rect(cx - 8, y0 + 40, 16, 2.4, SILVER, 1, HARD);
	}
	drawChest();
	edgeShade(c, F, "lr", 0.18, 10);
	c.grad(F[0], F[1], F[2], 10, BLACK, 0.18, 0, true);
	// Hem fold above the belt
	c.seam(F[0] + 2, F[1] + 100, F[0] + F[2] - 2, F[1] + 100, 0.5);
	// Buckle
	c.rect(cx - 7, y0 + 101, 14, 13, mul(SILVER, 0.85), 1, HARD);
	c.rect(cx - 5, y0 + 103, 10, 9, beltCol, 1, HARD);
	c.rect(cx - 5.5, y0 + 106.5, 11, 2, mul(SILVER, 0.9), 1, HARD);

	// ---- back
	const B = T.torso.back, bx = B[0] + 64, by = B[1];
	useFace(c, B);
	c.seam(bx, by + 10, bx, by + 100, 0.9);
	c.line(B[0] + 4, by + 22, bx, by + 27, 1, BLACK, 0.25);
	c.line(bx, by + 27, B[0] + 124, by + 22, 1, BLACK, 0.25);
	c.stitch(B[0] + 4, by + 24, bx, by + 29, mul(base, 1.3), 0.4, 1.6, 1.2);
	c.stitch(bx, by + 29, B[0] + 124, by + 24, mul(base, 1.3), 0.4, 1.6, 1.2);
	c.grad(B[0], by + 22, B[2], 20, BLACK, 0.1, 0, true);
	if (s.back) {
		const bk = s.back;
		c.rect(bx - bk.w / 2, by + 36, bk.w, bk.h || 18, bk.plate || BLACK, bk.plate ? 1 : 0, CLOTH);
		c.text(bk.text, bx, by + 36 + (bk.h || 18) / 2, bk.size || 1.3, bk.color, 1, bk.tape ? TAPE : CLOTH);
	}
	if (s.collar === "point" || s.collar === "polo" || s.collar === "band" || s.collar === "lapel") {
		c.rect(B[0] + 38, by, 52, 8, collar, 1, CLOTH);
		c.rect(B[0] + 38, by + 8, 52, 1, BLACK, 0.3, CLOTH);
	}
	edgeShade(c, B, "lr", 0.18, 10);

	// ---- arms
	const sleeveEnd = long ? 128 : 66;
	for (const side of ["rLimb", "lLimb"]) {
		const L = T[side];
		for (const f of ["R", "F", "L", "B"]) {
			const r = L[f];
			fillFace(c, r, base, plaid);
			useFace(c, r);
			// Sleeve seam on the front and back faces, soft shoulder shadow, elbow creases
			c.grad(r[0], r[1], r[2], 12, BLACK, 0.2, 0, true);
			for (let i = 0; i < 3; i++) {
				const yy = r[1] + 58 + i * 5;
				c.line(r[0] + 6, yy, r[0] + 58, yy + 3, 1.1, BLACK, 0.07 + i * 0.01, CLOTH);
				c.line(r[0] + 6, yy + 1.4, r[0] + 58, yy + 4.4, 0.9, WHITE, 0.05, CLOTH);
			}
			if (f === "F" || f === "B") c.seam(r[0] + 32, r[1] + 12, r[0] + 32, r[1] + sleeveEnd - 6, 0.35);
			for (const b of s.armBands || []) {
				if (b.y + b.h < sleeveEnd) {
					c.rect(r[0], r[1] + b.y, r[2], b.h, b.color, 1, b.tape ? TAPE : CLOTH);
					c.rect(r[0], r[1] + b.y, r[2], 0.8, BLACK, 0.25, b.tape ? TAPE : CLOTH);
				}
			}
			if (long && s.cuffs !== false) {
				const cuffH = s.cuffH || 12;
				c.rect(r[0], r[1] + 128 - cuffH, r[2], cuffH, mul(base, s.cuffTone || 0.86), 1, CLOTH);
				c.seam(r[0], r[1] + 128 - cuffH, r[0] + r[2], r[1] + 128 - cuffH, 0.9);
				c.stitch(r[0] + 1, r[1] + 128 - cuffH + 3, r[0] + r[2] - 1, r[1] + 128 - cuffH + 3, mul(base, 1.4), 0.5, 1.6, 1.2);
				if (f === "F" || f === "B") button(c, r[0] + 32, r[1] + 128 - cuffH / 2 + 0.5, 1.9, s.button || mul(base, 1.4));
			}
			for (const st of s.sleeveStripes || []) c.rect(r[0], r[1] + st.y, r[2], st.h, st.color, 1, st.tape ? TAPE : CLOTH);
			if (!long) {
				// Short sleeve hem, then nothing below it
				c.rect(r[0], r[1] + sleeveEnd - 7, r[2], 7, mul(base, 0.88), 1, CLOTH);
				c.seam(r[0], r[1] + sleeveEnd - 7, r[0] + r[2], r[1] + sleeveEnd - 7, 0.9);
				c.stitch(r[0] + 1, r[1] + sleeveEnd - 3.5, r[0] + r[2] - 1, r[1] + sleeveEnd - 3.5, mul(base, 1.4), 0.5, 1.6, 1.2);
			}
			edgeShade(c, r, "lr", 0.12, 7);
			if (!long) c.erase(r[0], r[1] + sleeveEnd, r[2], 128 - sleeveEnd);
		}
		fillFace(c, L.top, base, plaid);
		edgeShade(c, L.top, "lrtb", 0.16, 6);
		fillFace(c, L.bottom, mul(base, 0.8), plaid);
		if (!long) c.erase(L.bottom[0], L.bottom[1], L.bottom[2], L.bottom[3]);
		// Epaulets across the shoulder
		if (s.epaulets) {
			for (const f of ["F", "B", "R", "L"]) {
				const r = L[f];
				useFace(c, r);
				c.rect(r[0], r[1] + 1, r[2], 9, mul(base, 0.76), 1, CLOTH);
				c.seam(r[0], r[1] + 10, r[0] + r[2], r[1] + 10, 0.8);
				c.stitch(r[0] + 1, r[1] + 8, r[0] + r[2] - 1, r[1] + 8, mul(base, 1.3), 0.5, 1.6, 1.2);
				if (f === "F") button(c, r[0] + 32, r[1] + 5, 1.8, s.button || BRASS);
			}
		}
	}
	// Shoulder patches on the outer faces (wearer's left arm shows the agency patch)
	if (s.patch) {
		const p = s.patch;
		for (const [r, show] of [[T.lLimb.L, true], [T.rLimb.R, p.both]]) {
			if (!show) continue;
			useFace(c, r);
			patch(c, r[0] + 32, r[1] + 30, 36, 40, p.backing || mul(base, 0.5), p.border || mul(base, 1.25), p.kind, p.metal || SILVER, p.inner || [20, 28, 52]);
		}
	}
	// Sleeve slits for gloves etc. are not drawn: hands come from the avatar
	c.finish(s.fabric || "twill", s.seed || 1);
	return c;
}

// ---------------------------------------------------------------- pants
// s: { base, fabric, stripe:{color,w}, cargo, bunker, beltColor, jeans, cuffed, knees, bands:[{y,h,color,tape}], stitchColor }
function drawPants(s) {
	const c = new Canvas(585, 559);
	const base = s.base;
	const beltCol = s.beltColor || LEATHER;
	const stitchCol = s.stitchColor || mul(base, 1.35);
	// Torso region: waist, belt, front pockets, fly
	for (const k of ["front", "back", "right", "left"]) {
		const r = T.torso[k];
		fillFace(c, r, base);
		useFace(c, r);
		c.rect(r[0], r[1] + 102, r[2], 11, beltCol, 1, HARD);
		c.grad(r[0], r[1] + 102, r[2], 11, WHITE, 0.14, 0, true);
		c.stitch(r[0], r[1] + 104, r[0] + r[2], r[1] + 104, [90, 90, 94], 0.5, 1.6, 1.4);
		c.grad(r[0], r[1] + 113, r[2], 7, BLACK, 0.3, 0, true);
		// belt loops
		for (let x = r[0] + 6; x < r[0] + r[2] - 4; x += 21) c.rect(x, r[1] + 100, 5, 15, mul(base, 0.8), 1, CLOTH);
	}
	const F = T.torso.front, cx = F[0] + 64;
	useFace(c, F);
	c.seam(cx, F[1] + 114, cx, F[1] + 128, 0.8);
	c.rect(cx - 7, F[1] + 101, 14, 13, mul(SILVER, 0.85), 1, HARD);
	c.rect(cx - 5, F[1] + 103, 10, 9, beltCol, 1, HARD);
	c.seam(F[0] + 14, F[1] + 116, F[0] + 30, F[1] + 128, 0.8);
	c.seam(F[0] + 114, F[1] + 116, F[0] + 98, F[1] + 128, 0.8);
	edgeShade(c, F, "lr", 0.16, 9);
	edgeShade(c, T.torso.back, "lr", 0.16, 9);
	fillFace(c, T.torso.top, base); fillFace(c, T.torso.bottom, base);

	for (const side of ["rLimb", "lLimb"]) {
		const L = T[side];
		const outer = side === "rLimb" ? "R" : "L";
		for (const f of ["R", "F", "L", "B"]) {
			const r = L[f];
			fillFace(c, r, base);
			useFace(c, r);
			// Waist shade, knee fold, hem
			c.grad(r[0], r[1], r[2], 14, BLACK, 0.18, 0, true);
			for (let i = 0; i < 4; i++) {
				const yy = r[1] + 54 + i * 4;
				c.line(r[0] + 5, yy, r[0] + 59, yy + 3, 1.1, BLACK, 0.07, CLOTH);
				c.line(r[0] + 5, yy + 1.5, r[0] + 59, yy + 4.5, 0.9, WHITE, 0.05, CLOTH);
			}
			if (f === "F") {
				c.line(r[0] + 32, r[1] + 16, r[0] + 32, r[1] + 120, 1.4, BLACK, s.jeans ? 0.0 : 0.16, CLOTH);
				c.line(r[0] + 33, r[1] + 16, r[0] + 33, r[1] + 120, 1, WHITE, s.jeans ? 0.0 : 0.07, CLOTH);
			}
			if (f === outer || f === "F" || f === "B") {
				c.seam(r[0] + (f === "F" || f === "B" ? 2 : 32), r[1] + 14, r[0] + (f === "F" || f === "B" ? 2 : 32), r[1] + 120, 0.6);
			}
			if (s.stripe && f === outer) {
				c.rect(r[0] + 32 - s.stripe.w / 2, r[1], s.stripe.w, 122, s.stripe.color, 1, CLOTH);
				c.rect(r[0] + 32 - s.stripe.w / 2 - 0.6, r[1], 0.6, 122, BLACK, 0.2, CLOTH);
			}
			if (s.stripe && f === "F") {
				c.rect(r[0] + 1, r[1], 1, 0, base, 0);
			}
			if (s.jeans && (f === "F" || f === "B" || f === outer)) {
				c.stitch(r[0] + 5, r[1] + 14, r[0] + 5, r[1] + 120, [220, 150, 60], 0.45, 2, 1.4);
				c.stitch(r[0] + 59, r[1] + 14, r[0] + 59, r[1] + 120, [220, 150, 60], 0.45, 2, 1.4);
			}
			// Cargo pocket on the outer thigh, with a flap
			if ((s.cargo || s.bunker) && f === outer) {
				const px = r[0] + 8, py = r[1] + 26, w = 48, h = 38;
				c.rect(px - 1.5, py + 1.5, w + 3, h, BLACK, 0.18, CLOTH);
				c.rect(px, py, w, h, mul(base, 1.04), 1, CLOTH);
				c.seam(px, py, px, py + h, 0.9); c.seam(px + w, py, px + w, py + h, 0.9); c.seam(px, py + h, px + w, py + h, 0.9);
				c.rect(px, py, w, 13, base, 1, CLOTH);
				c.rect(px, py + 13, w, 1.4, BLACK, 0.3, CLOTH);
				c.stitch(px + 2, py + 11, px + w - 2, py + 11, stitchCol, 0.5);
				button(c, px + w / 2, py + 8, 2.3, s.button || mul(base, 1.5));
				c.seam(px + 8, py + 14, px + 8, py + h, 0.5); c.seam(px + w - 8, py + 14, px + w - 8, py + h, 0.5);
			}
			if (s.knees && (f === "F")) {
				c.rect(r[0] + 6, r[1] + 52, 52, 30, mul(base, 0.8), 1, CLOTH);
				c.seam(r[0] + 6, r[1] + 52, r[0] + 58, r[1] + 52, 0.8); c.seam(r[0] + 6, r[1] + 82, r[0] + 58, r[1] + 82, 0.8);
				c.stitch(r[0] + 8, r[1] + 55, r[0] + 56, r[1] + 55, stitchCol, 0.5);
			}
			// Back pockets (back face)
			if (f === "B" && !s.noBackPockets) {
				const px = side === "rLimb" ? r[0] + 10 : r[0] + 6;
				c.rect(px, r[1] + 14, 42, 28, mul(base, 1.03), 1, CLOTH);
				c.seam(px, r[1] + 14, px, r[1] + 42, 0.8); c.seam(px + 42, r[1] + 14, px + 42, r[1] + 42, 0.8);
				c.poly([[px, r[1] + 42], [px + 42, r[1] + 42], [px + 21, r[1] + 48]], BLACK, 0.0, CLOTH);
				c.seam(px, r[1] + 42, px + 42, r[1] + 42, 0.8);
				c.stitch(px + 2, r[1] + 17, px + 40, r[1] + 17, stitchCol, 0.55);
			}
			for (const b of s.bands || []) {
				c.rect(r[0], r[1] + b.y, r[2], b.h, b.color, 1, b.tape ? TAPE : CLOTH);
				c.rect(r[0], r[1] + b.y, r[2], 0.8, BLACK, 0.25, b.tape ? TAPE : CLOTH);
			}
			// Hem
			c.rect(r[0], r[1] + 120, r[2], 8, mul(base, 0.84), 1, CLOTH);
			c.seam(r[0], r[1] + 120, r[0] + r[2], r[1] + 120, 0.9);
			c.stitch(r[0] + 1, r[1] + 124, r[0] + r[2] - 1, r[1] + 124, stitchCol, 0.5, 1.8, 1.2);
			c.grad(r[0], r[1] + 124, r[2], 4, BLACK, 0, 0.25, true);
			edgeShade(c, r, "lr", 0.13, 7);
		}
		fillFace(c, L.top, base); edgeShade(c, L.top, "lrtb", 0.16, 6);
		fillFace(c, L.bottom, mul(base, 0.7));
	}
	c.finish(s.fabric || "twill", s.seed || 2);
	return c;
}

// ---------------------------------------------------------------- palette and specs
const NAVY = [40, 58, 98], GPD_PANTS = [26, 32, 52];
const TAN = [184, 168, 132], FOREST = [48, 58, 46];
const GREY = [98, 102, 106], BLK = [34, 34, 36];

const shirts = {};
const pants = {};
let seed = 10;
const sh = (key, spec) => { shirts[key] = Object.assign({ seed: seed++ }, spec); };
const pn = (key, spec) => { pants[key] = Object.assign({ seed: seed++ }, spec); };

const SHIELD_E = (inner) => ({ kind: "shield", metal: SILVER, inner });
const AGENCY = {
	gpd: {
		patch: { kind: "shield", metal: SILVER, inner: [26, 40, 80], backing: [26, 40, 80], border: SILVER },
		badge: { kind: "shield", metal: SILVER, inner: [26, 40, 80] },
		back: "POLICE", plate: "GPD",
	},
	ocso: {
		patch: { kind: "star", metal: GOLD, inner: [60, 44, 28], backing: [60, 44, 28], border: GOLD },
		badge: { kind: "star", metal: GOLD, inner: [60, 44, 28], size: 12 },
		back: "SHERIFF", plate: "OCSO",
	},
	cshp: {
		patch: { kind: "disc", metal: GOLD, inner: [34, 56, 44], backing: [34, 56, 44], border: GOLD },
		badge: { kind: "disc", metal: GOLD, inner: [34, 56, 44], size: 11 },
		back: "STATE PATROL", plate: "CSHP",
	},
};

function lawSet(key, a, col) {
	const e = AGENCY[key];
	const cfg = (extra) => Object.assign({ emblem: e.badge, patch: e.patch, nameplate: "NAME", fabric: "twill" }, extra);
	// Class A dress
	sh(`${key}_classa`, cfg({ base: col.dress, collar: "lapel", placket: "double", sleeves: "long", epaulets: true, button: GOLD, tie: col.tie, shirtColor: [228, 228, 232], pants: col.dressPants, beltColor: LEATHER, fabric: "wool", pockets: "flap", sleeveStripes: [{ y: 100, h: 2.5, color: col.trimC }, { y: 105, h: 1.5, color: col.trimC }], emblem: Object.assign({}, e.badge, { size: 12 }), cuffs: true, cuffH: 6, cuffTone: 0.9 }));
	pn(`${key}_dress`, { base: col.dressPants, stripe: { color: col.trimC, w: 3.4 }, fabric: "wool", noBackPockets: false });
	// Class B long and short: crisp button shirt with tie option off
	sh(`${key}_classb_long`, cfg({ base: col.shirt, collar: "point", placket: "buttons", pockets: "flap", sleeves: "long", epaulets: true, pants: col.pants, collarColor: mul(col.shirt, 1.05) }));
	sh(`${key}_classb_short`, cfg({ base: col.shirt, collar: "point", placket: "buttons", pockets: "flap", sleeves: "short", epaulets: true, pants: col.pants }));
	// Class C: utility uniform, pocketed
	sh(`${key}_classc_long`, cfg({ base: col.util, collar: "band", placket: "zip", pockets: "cargoflap", sleeves: "long", epaulets: true, pants: col.utilPants, fabric: "twill", cuffTone: 0.92 }));
	sh(`${key}_classc_short`, cfg({ base: col.util, collar: "band", placket: "zip", pockets: "cargoflap", sleeves: "short", epaulets: true, pants: col.utilPants }));
	// Parka: puffy hooded jacket, zip front, agency on the back
	sh(`${key}_parka`, cfg({ base: col.parka, collar: "hood", furColor: [214, 208, 196], placket: "zip", pockets: "zip", sleeves: "long", fabric: "nylon", pants: col.utilPants, lowerPockets: true, bands: [{ y: 70, h: 5, color: [200, 205, 210], tape: true }], armBands: [{ y: 80, h: 4, color: [200, 205, 210], tape: true }], back: { text: e.back, color: [220, 222, 226], w: 90, size: 1.6, tape: true }, cuffH: 14, nameplate: "NAME" }));
	// Polo
	sh(`${key}_polo`, cfg({ base: col.polo, collar: "polo", placket: "polo", pockets: "none", sleeves: "short", fabric: "knit", pants: col.pants, collarColor: mul(col.polo, 1.05), back: { text: e.back, color: col.poloText, w: 80, size: 1.4 } }));
	pn(`${key}_duty`, { base: col.pants, fabric: "twill", stripe: col.dutyStripe ? { color: col.dutyStripe, w: 2.6 } : null });
	pn(`${key}_utility`, { base: col.utilPants, fabric: "twill", cargo: true, knees: false });
	// Class A, B, C and polos get an agency name on the back in the long and short shirts too
	for (const k of ["classb_long", "classb_short", "classc_long", "classc_short"]) shirts[`${key}_${k}`].back = { text: e.plate, color: mul(shirts[`${key}_${k}`].base, 0.6), w: 50, size: 1.2 };
}

lawSet("gpd", null, { dress: [24, 34, 60], dressPants: [24, 30, 50], trimC: SILVER, tie: [14, 14, 18], shirt: NAVY, pants: GPD_PANTS, util: [30, 32, 38], utilPants: [28, 30, 34], parka: [30, 36, 52], polo: [30, 44, 78], poloText: SILVER, dutyStripe: null });
lawSet("ocso", null, { dress: [70, 54, 38], dressPants: [40, 32, 26], trimC: GOLD, tie: [24, 20, 16], shirt: GREY, pants: BLK, util: [58, 52, 46], utilPants: [38, 34, 30], parka: [66, 56, 44], polo: [104, 84, 58], poloText: GOLD, dutyStripe: null });
lawSet("cshp", null, { dress: [172, 156, 120], dressPants: [40, 52, 42], trimC: GOLD, tie: [72, 56, 40], shirt: TAN, pants: FOREST, util: [84, 92, 76], utilPants: [52, 58, 46], parka: [58, 64, 52], polo: [166, 150, 112], poloText: [60, 52, 36], dutyStripe: null });

// Tactical: SWAT (black), SERT (olive), ERT (steel)
function tactical(key, col, backText, agencyKey) {
	const e = AGENCY[agencyKey];
	sh(key, { base: col, collar: "band", placket: "zip", pockets: "cargoflap", sleeves: "long", epaulets: true, fabric: "twill", pants: mul(col, 0.9), beltColor: [16, 16, 18], patch: e.patch, back: { text: backText, color: [210, 212, 216], w: 70, size: 1.7, tape: true }, cuffTone: 0.92, nameplate: "NAME", lowerPockets: false, undershirt: [20, 20, 22] });
	pn(`${key}_pants`, { base: mul(col, 0.9), cargo: true, knees: true, fabric: "twill", bands: [] });
}
tactical("swat", [30, 32, 36], "SWAT", "gpd");
tactical("sert", [68, 74, 54], "SERT", "ocso");
tactical("ert", [48, 56, 70], "ERT", "cshp");

// SBI: suits, raid jackets
const SBI_BADGE = { kind: "diamond", metal: GOLD, inner: [24, 26, 32], size: 11 };
sh("sbi_suit", { base: [44, 46, 52], collar: "lapel", placket: "buttons", button: [30, 30, 34], tie: [120, 30, 36], shirtColor: [234, 234, 238], sleeves: "long", fabric: "wool", pants: [34, 36, 40], pockets: "none", emblem: SBI_BADGE, cuffs: true, cuffH: 6, cuffTone: 0.95, nameplate: null });
pn("sbi_suit_pants", { base: [36, 38, 44], fabric: "wool", noBackPockets: false });
sh("sbi_shirt", { base: [226, 228, 232], collar: "point", placket: "buttons", pockets: "patch", sleeves: "long", fabric: "twill", tie: [26, 30, 52], pants: [34, 36, 40], emblem: SBI_BADGE, cuffTone: 0.96, button: [200, 200, 205] });
sh("sbi_polo", { base: [34, 36, 40], collar: "polo", placket: "polo", pockets: "none", sleeves: "short", fabric: "knit", pants: [30, 32, 36], chestText: { text: "SBI", color: GOLD, dx: 30, y: 36, size: 1.1 }, back: { text: "SBI", color: GOLD, w: 40, size: 1.8 } });
sh("sbi_raid", { base: [28, 29, 32], collar: "band", placket: "zip", pockets: "zip", lowerPockets: true, sleeves: "long", fabric: "nylon", pants: [28, 28, 30], emblem: SBI_BADGE, chestText: { text: "SBI", color: GOLD, dx: -30, y: 38, size: 1 }, back: { text: "SBI", color: [236, 200, 60], w: 80, h: 30, size: 3.6, tape: true }, armBands: [], patch: { kind: "diamond", metal: GOLD, inner: [24, 26, 32], backing: [24, 26, 32], border: GOLD }, cuffH: 12, bands: [{ y: 60, h: 3, color: [200, 205, 210], tape: true }] });
sh("sbi_wind", { base: [24, 32, 46], collar: "band", placket: "zip", pockets: "zip", sleeves: "long", fabric: "nylon", pants: [28, 28, 30], emblem: SBI_BADGE, back: { text: "STATE BUREAU", color: [226, 196, 80], w: 100, h: 14, size: 1.1 }, cuffH: 14 });
pn("sbi_tac", { base: [30, 31, 34], fabric: "twill", cargo: true });
pn("sbi_slacks", { base: [30, 32, 38], fabric: "twill" });

// Fire
const FIRE_RED = [146, 30, 30];
const FD_BADGE = { kind: "cross", metal: GOLD, inner: [120, 24, 24], size: 11 };
const FD_PATCH = { kind: "cross", metal: GOLD, inner: [120, 24, 24], backing: [120, 24, 24], border: GOLD };
sh("fd_classa", { base: [26, 34, 58], collar: "lapel", placket: "double", button: GOLD, tie: [26, 26, 30], shirtColor: [230, 230, 234], sleeves: "long", epaulets: true, fabric: "wool", pants: [24, 30, 48], emblem: FD_BADGE, patch: FD_PATCH, nameplate: "NAME", pockets: "flap", sleeveStripes: [{ y: 100, h: 2.5, color: GOLD }, { y: 105, h: 1.5, color: GOLD }], cuffs: true, cuffH: 6 });
pn("fd_dress", { base: [24, 30, 48], stripe: { color: GOLD, w: 3 }, fabric: "wool" });
sh("fd_classb_long", { base: [112, 138, 172], collar: "point", placket: "buttons", pockets: "flap", sleeves: "long", epaulets: true, pants: [30, 38, 62], emblem: FD_BADGE, patch: FD_PATCH, nameplate: "NAME", back: { text: "OCFD", color: [50, 64, 90], w: 50, size: 1.2 } });
sh("fd_classb_short", { base: [112, 138, 172], collar: "point", placket: "buttons", pockets: "flap", sleeves: "short", epaulets: true, pants: [30, 38, 62], emblem: FD_BADGE, nameplate: "NAME", back: { text: "OCFD", color: [50, 64, 90], w: 50, size: 1.2 } });
pn("fd_station", { base: [30, 38, 62], fabric: "twill", cargo: true });
sh("fd_tee", { base: FIRE_RED, collar: "crew", placket: "none", pockets: "none", sleeves: "short", fabric: "knit", pants: [30, 38, 62], chestText: { text: "OCFD", color: [236, 224, 190], dx: 0, y: 44, size: 2 }, back: { text: "ENGINE CO", color: [236, 224, 190], w: 90, size: 1.5 } });
sh("fd_turnout", { base: [172, 140, 86], collar: "band", placket: "zip", pockets: "cargoflap", sleeves: "long", fabric: "canvas", pants: [172, 140, 86], collarColor: [30, 30, 34], bands: [{ y: 66, h: 7, color: [196, 220, 60], tape: true }, { y: 76, h: 3, color: [210, 214, 220], tape: true }, { y: 20, h: 0, color: BLACK }], armBands: [{ y: 78, h: 7, color: [196, 220, 60], tape: true }, { y: 88, h: 3, color: [210, 214, 220], tape: true }], back: { text: "OCFD", color: [196, 220, 60], w: 80, h: 22, size: 3.4, tape: true }, cuffH: 12, cuffTone: 0.8, fabric: "denim", beltColor: [30, 30, 34] });
pn("fd_bunker", { base: [172, 140, 86], fabric: "denim", cargo: true, knees: true, bands: [{ y: 86, h: 7, color: [196, 220, 60], tape: true }, { y: 96, h: 3, color: [210, 214, 220], tape: true }] });
sh("fd_wildland", { base: [214, 184, 62], collar: "point", placket: "buttons", pockets: "flap", sleeves: "long", epaulets: true, fabric: "twill", pants: [74, 84, 52], back: { text: "FIRE", color: [60, 50, 20], w: 56, h: 22, size: 2.6 }, cuffTone: 0.88, button: [140, 110, 30] });
pn("fd_wildland_pants", { base: [74, 84, 52], fabric: "twill", cargo: true });
sh("fd_jacket", { base: [30, 38, 62], collar: "band", placket: "zip", pockets: "zip", sleeves: "long", fabric: "nylon", pants: [30, 38, 62], bands: [{ y: 66, h: 6, color: [196, 220, 60], tape: true }], armBands: [{ y: 80, h: 6, color: [196, 220, 60], tape: true }], emblem: FD_BADGE, back: { text: "OCFD", color: [196, 220, 60], w: 76, h: 20, size: 3, tape: true }, cuffH: 14 });

// EMS
const EMS_BADGE = { kind: "asterisk", metal: [226, 232, 238], inner: [30, 48, 96], size: 11 };
const EMS_PATCH = { kind: "asterisk", metal: [226, 232, 238], inner: [30, 48, 96], backing: [30, 48, 96], border: [226, 232, 238] };
sh("ems_classa", { base: [30, 40, 70], collar: "lapel", placket: "double", button: SILVER, tie: [30, 30, 36], shirtColor: [230, 232, 236], sleeves: "long", epaulets: true, fabric: "wool", pants: [26, 34, 58], emblem: EMS_BADGE, patch: EMS_PATCH, nameplate: "NAME", pockets: "flap", sleeveStripes: [{ y: 100, h: 2.5, color: SILVER }, { y: 105, h: 1.5, color: SILVER }], cuffs: true, cuffH: 6 });
pn("ems_dress", { base: [26, 34, 58], stripe: { color: SILVER, w: 3 }, fabric: "wool" });
sh("ems_classb_long", { base: [184, 194, 208], collar: "point", placket: "buttons", pockets: "flap", sleeves: "long", epaulets: true, pants: [34, 44, 74], emblem: EMS_BADGE, patch: EMS_PATCH, nameplate: "NAME", back: { text: "EMS", color: [60, 76, 108], w: 40, size: 1.4 } });
sh("ems_classb_short", { base: [184, 194, 208], collar: "point", placket: "buttons", pockets: "flap", sleeves: "short", epaulets: true, pants: [34, 44, 74], emblem: EMS_BADGE, nameplate: "NAME", back: { text: "EMS", color: [60, 76, 108], w: 40, size: 1.4 } });
pn("ems_duty", { base: [34, 44, 74], fabric: "twill", cargo: true });
sh("ems_polo", { base: [196, 92, 34], collar: "polo", placket: "polo", pockets: "none", sleeves: "short", fabric: "knit", pants: [34, 44, 74], chestText: { text: "EMS", color: [250, 244, 230], dx: 30, y: 36, size: 1.1 }, back: { text: "OCEMS", color: [250, 244, 230], w: 70, size: 1.7 } });
sh("ems_scrubs", { base: [38, 130, 140], collar: "vneck", trim: [28, 98, 108], placket: "none", pockets: "patch", sleeves: "short", fabric: "nylon", pants: [38, 130, 140], undershirt: [226, 230, 234], beltColor: [38, 130, 140] });
pn("ems_scrubs_pants", { base: [38, 130, 140], fabric: "nylon", noBackPockets: true, beltColor: [38, 130, 140] });
sh("ems_jumpsuit", { base: [30, 40, 68], collar: "band", placket: "zip", pockets: "cargoflap", sleeves: "long", epaulets: true, fabric: "twill", pants: [30, 40, 68], emblem: EMS_BADGE, patch: EMS_PATCH, nameplate: "NAME", bands: [{ y: 62, h: 6, color: [230, 120, 40], tape: true }], armBands: [{ y: 78, h: 6, color: [230, 120, 40], tape: true }], back: { text: "EMS", color: [230, 120, 40], w: 60, h: 22, size: 3.2, tape: true }, beltColor: [30, 30, 34] });
pn("ems_jumpsuit_pants", { base: [30, 40, 68], fabric: "twill", cargo: true, bands: [{ y: 84, h: 6, color: [230, 120, 40], tape: true }] });
sh("ems_jacket", { base: [30, 40, 68], collar: "band", placket: "zip", pockets: "zip", sleeves: "long", fabric: "nylon", pants: [34, 44, 74], emblem: EMS_BADGE, bands: [{ y: 66, h: 6, color: [230, 120, 40], tape: true }], armBands: [{ y: 80, h: 6, color: [230, 120, 40], tape: true }], back: { text: "PARAMEDIC", color: [230, 120, 40], w: 100, h: 14, size: 1.3, tape: true }, cuffH: 14 });

// Civilian work clothes
const PLATE_PATCH = (txt) => ({ chestText: { text: txt, color: [236, 236, 240], dx: -30, y: 36, size: 0.9 } });
sh("work_trucker", Object.assign({ base: [118, 124, 134], collar: "point", placket: "buttons", pockets: "patch", sleeves: "long", fabric: "twill", pants: [58, 82, 120], beltColor: [60, 38, 22], back: { text: "FREIGHT", color: [236, 236, 240], w: 60, size: 1.4 } }, PLATE_PATCH("MIKE")));
pn("work_jeans", { base: [58, 82, 120], fabric: "denim", jeans: true, beltColor: [60, 38, 22] });
sh("work_bus", { base: [150, 180, 214], collar: "point", placket: "buttons", pockets: "flap", sleeves: "short", epaulets: true, tie: [26, 36, 66], pants: [28, 36, 58], emblem: { kind: "disc", metal: SILVER, inner: [26, 36, 66], size: 10 }, nameplate: "NAME", back: { text: "CITY BUS", color: [60, 80, 110], w: 60, size: 1.3 } });
pn("work_bus_pants", { base: [28, 36, 58], fabric: "twill", stripe: null });
sh("work_taxi", { base: [226, 228, 230], collar: "point", placket: "buttons", pockets: "patch", sleeves: "short", tie: [26, 26, 28], pants: [28, 28, 30], chestText: { text: "TAXI", color: [240, 190, 40], dx: -30, y: 38, size: 1.2 }, back: { text: "TAXI", color: [240, 190, 40], w: 40, h: 20, size: 2, plate: [26, 26, 28] } });
pn("work_slacks", { base: [28, 28, 30], fabric: "twill" });
sh("work_tow", { base: [62, 64, 70], collar: "point", placket: "zip", pockets: "cargoflap", sleeves: "long", fabric: "denim", pants: [62, 64, 70], bands: [{ y: 70, h: 6, color: [240, 130, 30], tape: true }], armBands: [{ y: 80, h: 6, color: [240, 130, 30], tape: true }], chestText: { text: "TOW", color: [240, 130, 30], dx: -30, y: 38, size: 1.3 }, back: { text: "TOWING", color: [240, 130, 30], w: 64, size: 1.8 }, beltColor: [30, 30, 34] });
pn("work_tow_pants", { base: [62, 64, 70], fabric: "denim", cargo: true, knees: true });
sh("work_stocker", { base: [176, 36, 40], collar: "polo", placket: "polo", pockets: "none", sleeves: "short", fabric: "knit", pants: [168, 150, 112], chestText: { text: "QUIK", color: [250, 244, 230], dx: 30, y: 36, size: 1.1 }, back: { text: "QUIK MART", color: [250, 244, 230], w: 90, size: 1.5 }, beltColor: [60, 38, 22] });
pn("work_khaki", { base: [168, 150, 112], fabric: "twill", beltColor: [60, 38, 22] });
sh("work_mechanic", { base: [36, 54, 92], collar: "point", placket: "zip", pockets: "cargoflap", sleeves: "long", fabric: "denim", pants: [36, 54, 92], nameplate: "NAME", plateColor: [210, 210, 214], plateText: [30, 30, 34], back: { text: "AUTO REPAIR", color: [236, 236, 240], w: 100, size: 1.4 }, patch: { kind: "gear", metal: [226, 226, 230], inner: [36, 54, 92], backing: [36, 54, 92], border: [226, 226, 230] }, beltColor: [30, 30, 34] });
pn("work_mech_pants", { base: [36, 54, 92], fabric: "denim", cargo: true, knees: true });
sh("work_pw", { base: [90, 96, 100], collar: "point", placket: "buttons", pockets: "flap", sleeves: "long", fabric: "twill", pants: [50, 56, 66], emblem: { kind: "gear", metal: [226, 226, 230], inner: [60, 66, 72], size: 10 }, back: { text: "PUBLIC WORKS", color: [236, 236, 240], w: 100, size: 1.2 } });
pn("work_pw_pants", { base: [50, 56, 66], fabric: "twill", cargo: true, bands: [{ y: 90, h: 6, color: [240, 130, 30], tape: true }] });
sh("work_construction", { base: [150, 120, 80], collar: "point", placket: "buttons", pockets: "patch", sleeves: "long", fabric: "denim", pants: [62, 84, 120], beltColor: [60, 38, 22], cuffTone: 0.84 });
sh("work_farmer", { base: [150, 50, 44], plaid: [30, 30, 30], collar: "point", placket: "buttons", pockets: "patch", sleeves: "long", fabric: "twill", pants: [66, 90, 126], beltColor: [60, 38, 22] });
pn("work_overalls", { base: [66, 90, 126], fabric: "denim", jeans: true, cargo: true, beltColor: [60, 38, 22] });
sh("work_logger", { base: [42, 84, 52], plaid: [20, 24, 20], collar: "point", placket: "buttons", pockets: "patch", sleeves: "long", fabric: "twill", pants: [96, 84, 60], beltColor: [60, 38, 22] });
pn("work_canvas", { base: [96, 84, 60], fabric: "denim", cargo: true, knees: true, beltColor: [60, 38, 22] });

// ---------------------------------------------------------------- outfit -> texture map
// Mirrors src/shared/Outfits.luau ids. `--check` fails if they drift.
const outfitMap = {};
for (const k of ["gpd", "ocso", "cshp"]) {
	const m = (id, sh_, pn_) => { outfitMap[`${k}_${id}`] = { shirt: sh_, pants: pn_ }; };
	m("classa", `${k}_classa`, `${k}_dress`);
	m("classb_long", `${k}_classb_long`, `${k}_duty`);
	m("classb_short", `${k}_classb_short`, `${k}_duty`);
	m("classc_long", `${k}_classc_long`, `${k}_utility`);
	m("classc_short", `${k}_classc_short`, `${k}_utility`);
	m("parka", `${k}_parka`, `${k}_utility`);
	m("polo", `${k}_polo`, `${k}_duty`);
	m("classb_kit", `${k}_classb_long`, `${k}_duty`);
	m("classc_kit", `${k}_classc_long`, `${k}_utility`);
	m("polo_kit", `${k}_polo`, `${k}_duty`);
}
outfitMap.gpd_swat = { shirt: "swat", pants: "swat_pants" };
outfitMap.ocso_sert = { shirt: "sert", pants: "sert_pants" };
outfitMap.cshp_ert = { shirt: "ert", pants: "ert_pants" };
Object.assign(outfitMap, {
	sbi_suit: { shirt: "sbi_suit", pants: "sbi_suit_pants" },
	sbi_shirt: { shirt: "sbi_shirt", pants: "sbi_slacks" },
	sbi_polo: { shirt: "sbi_polo", pants: "sbi_tac" },
	sbi_polo_kit: { shirt: "sbi_polo", pants: "sbi_tac" },
	sbi_raid: { shirt: "sbi_raid", pants: "sbi_tac" },
	sbi_raid_kit: { shirt: "sbi_raid", pants: "sbi_tac" },
	sbi_wind: { shirt: "sbi_wind", pants: "sbi_slacks" },
	fd_classa: { shirt: "fd_classa", pants: "fd_dress" },
	fd_classb_long: { shirt: "fd_classb_long", pants: "fd_station" },
	fd_classb_short: { shirt: "fd_classb_short", pants: "fd_station" },
	fd_tee: { shirt: "fd_tee", pants: "fd_station" },
	fd_turnout: { shirt: "fd_turnout", pants: "fd_bunker" },
	fd_fullgear: { shirt: "fd_turnout", pants: "fd_bunker" },
	fd_wildland: { shirt: "fd_wildland", pants: "fd_wildland_pants" },
	fd_jacket: { shirt: "fd_jacket", pants: "fd_station" },
	ems_classa: { shirt: "ems_classa", pants: "ems_dress" },
	ems_classb_long: { shirt: "ems_classb_long", pants: "ems_duty" },
	ems_classb_short: { shirt: "ems_classb_short", pants: "ems_duty" },
	ems_polo: { shirt: "ems_polo", pants: "ems_duty" },
	ems_scrubs: { shirt: "ems_scrubs", pants: "ems_scrubs_pants" },
	ems_jumpsuit: { shirt: "ems_jumpsuit", pants: "ems_jumpsuit_pants" },
	ems_jacket: { shirt: "ems_jacket", pants: "ems_duty" },
	ems_trauma: { shirt: "ems_polo", pants: "ems_duty" },
	work_trucker: { shirt: "work_trucker", pants: "work_jeans" },
	work_bus: { shirt: "work_bus", pants: "work_bus_pants" },
	work_taxi: { shirt: "work_taxi", pants: "work_slacks" },
	work_tow: { shirt: "work_tow", pants: "work_tow_pants" },
	work_stocker: { shirt: "work_stocker", pants: "work_khaki" },
	work_mechanic: { shirt: "work_mechanic", pants: "work_mech_pants" },
	work_publicworks: { shirt: "work_pw", pants: "work_pw_pants" },
	work_construction: { shirt: "work_construction", pants: "work_jeans" },
	work_farmer: { shirt: "work_farmer", pants: "work_overalls" },
	work_logger: { shirt: "work_logger", pants: "work_canvas" },
});

function check() {
	const src = fs.readFileSync(path.join(ROOT, "src", "shared", "Outfits.luau"), "utf8");
	// Outfits.luau builds its ids from helper calls, so rebuild them the same way
	const ids = [];
	const prefixes = [...src.matchAll(/prefix = "([a-z]+)"/g)].map((m) => m[1]);
	const lawSuffixes = [...src.matchAll(/^\toutfit\("([a-z_]+)"/gm)].map((m) => m[1]);
	for (const p of prefixes) for (const x of lawSuffixes) ids.push(`${p}_${x}`);
	for (const m of src.matchAll(/^tactical\("(\w+)", "\w+", "(\w+)"/gm)) ids.push(`${m[2]}_${m[1].toLowerCase()}`);
	for (const m of src.matchAll(/^(sbi|fd|ems)\("(\w+)"/gm)) ids.push(`${m[1]}_${m[2]}`);
	for (const m of src.matchAll(/^work\("(\w+)"/gm)) ids.push(`work_${m[1].toLowerCase()}`);
	const missing = ids.filter((i) => !outfitMap[i]);
	const extra = Object.keys(outfitMap).filter((i) => !ids.includes(i));
	const badRef = Object.entries(outfitMap).filter(([, v]) => !shirts[v.shirt] || !pants[v.pants]).map(([k]) => k);
	console.log(`Outfits.luau ids: ${ids.length}, texture map: ${Object.keys(outfitMap).length}`);
	if (missing.length) console.log("in Outfits.luau, not in the map:", missing.join(", "));
	if (extra.length) console.log("in the map, not in Outfits.luau:", extra.join(", "));
	if (badRef.length) console.log("map points at a missing texture:", badRef.join(", "));
	process.exit(missing.length || extra.length || badRef.length ? 1 : 0);
}

function write(kind, key, canvas) {
	const dir = path.join(OUT, kind);
	fs.mkdirSync(dir, { recursive: true });
	fs.writeFileSync(path.join(dir, `${key}.png`), canvas.png());
}

function main() {
	const arg = process.argv[2];
	if (arg === "--check") return check();
	let wantShirts = Object.keys(shirts), wantPants = Object.keys(pants);
	if (arg && outfitMap[arg]) { wantShirts = [outfitMap[arg].shirt]; wantPants = [outfitMap[arg].pants]; }
	else if (arg) { console.log(`unknown outfit id ${arg}`); process.exit(1); }
	for (const k of wantShirts) { write("shirts", k, drawShirt(shirts[k])); console.log(`shirts/${k}.png`); }
	for (const k of wantPants) { write("pants", k, drawPants(pants[k])); console.log(`pants/${k}.png`); }
	const manifest = {
		note: "Original textures made by tools/clothing/make_clothing.js. Not uploaded. Fill shirtId/pantsId in src/shared/Outfits.luau after Kendrick approves the upload (docs/UPLOAD_QUEUE.md).",
		template: { width: 585, height: 559 },
		outfits: {},
	};
	for (const [id, v] of Object.entries(outfitMap)) manifest.outfits[id] = { shirt: `shirts/${v.shirt}.png`, pants: `pants/${v.pants}.png` };
	fs.writeFileSync(path.join(OUT, "manifest.json"), JSON.stringify(manifest, null, 1) + "\n");
}
main();
