"use strict";
// Tiny software canvas for the clothing textures. No third-party code: float RGBA buffer, supersampling,
// a few shapes, a 5x7 pixel font, a fabric pass and a PNG writer (zlib is built into node).
// Coordinates are in final template pixels (585 x 559). Everything is drawn at SS times that size,
// then box-filtered down.

const zlib = require("zlib");

const SS = 2;

// Materials, used by the fabric pass: 0 cloth, 1 hard (metal, plastic, leather), 2 retroreflective tape
const CLOTH = 0, HARD = 1, TAPE = 2;

function hash2(x, y, seed) {
	let h = (Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263) + Math.imul(seed | 0, 2147483647)) | 0;
	h = Math.imul(h ^ (h >>> 13), 1274126177);
	h ^= h >>> 16;
	return (h >>> 0) / 4294967295;
}

// Smooth value noise, cell size in supersampled pixels, anisotropic scale allowed
function vnoise(x, y, sx, sy, seed) {
	const fx = x / sx, fy = y / sy;
	const ix = Math.floor(fx), iy = Math.floor(fy);
	const tx = fx - ix, ty = fy - iy;
	const ux = tx * tx * (3 - 2 * tx), uy = ty * ty * (3 - 2 * ty);
	const a = hash2(ix, iy, seed), b = hash2(ix + 1, iy, seed), c = hash2(ix, iy + 1, seed), d = hash2(ix + 1, iy + 1, seed);
	return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy;
}

class Canvas {
	constructor(w, h) {
		this.w = w; this.h = h;
		this.W = w * SS; this.H = h * SS;
		const n = this.W * this.H;
		this.r = new Float32Array(n); this.g = new Float32Array(n); this.b = new Float32Array(n); this.a = new Float32Array(n);
		this.mat = new Uint8Array(n);
		this.clip = [0, 0, w, h];
	}
	setClip(x, y, w, h) { this.clip = [x, y, x + w, y + h]; }
	px(x, y, col, alpha, mat) {
		const c = this.clip;
		if (x < c[0] * SS || y < c[1] * SS || x >= c[2] * SS || y >= c[3] * SS) return;
		const i = y * this.W + x;
		const da = this.a[i];
		const oa = alpha + da * (1 - alpha);
		if (oa <= 0) return;
		const k = alpha / oa;
		this.r[i] = col[0] * k + this.r[i] * (1 - k);
		this.g[i] = col[1] * k + this.g[i] * (1 - k);
		this.b[i] = col[2] * k + this.b[i] * (1 - k);
		this.a[i] = oa;
		if (mat !== undefined && alpha > 0.5) this.mat[i] = mat;
	}
	rect(x, y, w, h, col, alpha = 1, mat) {
		const x0 = Math.round(x * SS), x1 = Math.round((x + w) * SS), y0 = Math.round(y * SS), y1 = Math.round((y + h) * SS);
		for (let j = y0; j < y1; j++) for (let i = x0; i < x1; i++) this.px(i, j, col, alpha, mat);
	}
	// Vertical or horizontal gradient between two alphas of one colour
	grad(x, y, w, h, col, a0, a1, vertical = true) {
		const x0 = Math.round(x * SS), x1 = Math.round((x + w) * SS), y0 = Math.round(y * SS), y1 = Math.round((y + h) * SS);
		for (let j = y0; j < y1; j++) for (let i = x0; i < x1; i++) {
			const t = vertical ? (j - y0) / Math.max(1, y1 - y0 - 1) : (i - x0) / Math.max(1, x1 - x0 - 1);
			this.px(i, j, col, a0 + (a1 - a0) * t, undefined);
		}
	}
	erase(x, y, w, h) {
		const x0 = Math.round(x * SS), x1 = Math.round((x + w) * SS), y0 = Math.round(y * SS), y1 = Math.round((y + h) * SS);
		for (let j = Math.max(0, y0); j < Math.min(this.H, y1); j++) for (let i = Math.max(0, x0); i < Math.min(this.W, x1); i++) this.a[j * this.W + i] = 0;
	}
	// Even-odd polygon fill
	poly(pts, col, alpha = 1, mat) {
		let minY = Infinity, maxY = -Infinity;
		for (const p of pts) { minY = Math.min(minY, p[1]); maxY = Math.max(maxY, p[1]); }
		const y0 = Math.floor(minY * SS), y1 = Math.ceil(maxY * SS);
		for (let j = y0; j <= y1; j++) {
			const yy = (j + 0.5) / SS;
			const xs = [];
			for (let k = 0; k < pts.length; k++) {
				const p = pts[k], q = pts[(k + 1) % pts.length];
				if ((p[1] <= yy && q[1] > yy) || (q[1] <= yy && p[1] > yy)) xs.push(p[0] + ((yy - p[1]) / (q[1] - p[1])) * (q[0] - p[0]));
			}
			xs.sort((m, n) => m - n);
			for (let k = 0; k + 1 < xs.length; k += 2) {
				for (let i = Math.round(xs[k] * SS); i < Math.round(xs[k + 1] * SS); i++) this.px(i, j, col, alpha, mat);
			}
		}
	}
	circle(cx, cy, r, col, alpha = 1, mat) {
		const x0 = Math.floor((cx - r) * SS), x1 = Math.ceil((cx + r) * SS), y0 = Math.floor((cy - r) * SS), y1 = Math.ceil((cy + r) * SS);
		for (let j = y0; j <= y1; j++) for (let i = x0; i <= x1; i++) {
			const dx = (i + 0.5) / SS - cx, dy = (j + 0.5) / SS - cy;
			if (dx * dx + dy * dy <= r * r) this.px(i, j, col, alpha, mat);
		}
	}
	line(x1, y1, x2, y2, t, col, alpha = 1, mat) {
		const dx = x2 - x1, dy = y2 - y1, len = Math.hypot(dx, dy) || 1;
		const nx = (-dy / len) * t / 2, ny = (dx / len) * t / 2;
		this.poly([[x1 + nx, y1 + ny], [x2 + nx, y2 + ny], [x2 - nx, y2 - ny], [x1 - nx, y1 - ny]], col, alpha, mat);
	}
	// Dashed topstitching
	stitch(x1, y1, x2, y2, col, alpha = 0.6, dash = 2.2, gap = 1.6) {
		const dx = x2 - x1, dy = y2 - y1, len = Math.hypot(dx, dy) || 1;
		const ux = dx / len, uy = dy / len;
		for (let d = 0; d < len; d += dash + gap) {
			const e = Math.min(len, d + dash);
			this.line(x1 + ux * d, y1 + uy * d, x1 + ux * e, y1 + uy * e, 0.7, col, alpha);
		}
	}
	// A seam: dark groove with a pale lip beside it
	seam(x1, y1, x2, y2, strength = 1) {
		this.line(x1, y1, x2, y2, 1.1, [0, 0, 0], 0.30 * strength);
		const dx = x2 - x1, dy = y2 - y1, len = Math.hypot(dx, dy) || 1;
		this.line(x1 - dy / len * 0.9, y1 + dx / len * 0.9, x2 - dy / len * 0.9, y2 + dx / len * 0.9, 0.8, [255, 255, 255], 0.10 * strength);
	}
	// Pixel font text, centred at cx. Scale in final pixels per font pixel.
	text(str, cx, cy, scale, col, alpha = 1, mat = HARD) {
		const w = str.length * 6 * scale - scale;
		let x = cx - w / 2;
		for (const ch of str.toUpperCase()) {
			const g = FONT[ch];
			if (g) {
				for (let r = 0; r < 7; r++) for (let c = 0; c < 5; c++) {
					if (g[r] & (1 << (4 - c))) this.rect(x + c * scale, cy - 3.5 * scale + r * scale, scale, scale, col, alpha, mat);
				}
			}
			x += 6 * scale;
		}
	}
	// Fabric look: weave, grain and low-frequency mottling per material
	finish(fabric, seed) {
		const F = FABRICS[fabric] || FABRICS.twill;
		for (let j = 0; j < this.H; j++) for (let i = 0; i < this.W; i++) {
			const k = j * this.W + i;
			if (this.a[k] <= 0) continue;
			const m = this.mat[k];
			let v = 0;
			if (m === CLOTH) {
				const weave = F.weave(i, j);
				const grain = (hash2(i, j, seed) - 0.5) * 2;
				const mottle = vnoise(i, j, 90, 26, seed + 7) - 0.5;
				const mottle2 = vnoise(i, j, 14, 14, seed + 3) - 0.5;
				v = weave * F.weaveAmp + grain * F.grain + mottle * F.mottle + mottle2 * F.mottle * 0.6;
			} else if (m === HARD) {
				v = (hash2(i, j, seed + 11) - 0.5) * 0.05 + (vnoise(i, j, 30, 6, seed + 5) - 0.5) * 0.06;
			} else {
				v = ((hash2(i, j, seed + 13) > 0.82) ? 0.12 : 0) + (hash2(i, j, seed + 17) - 0.5) * 0.07;
			}
			const f = 1 + v;
			this.r[k] = Math.max(0, Math.min(255, this.r[k] * f));
			this.g[k] = Math.max(0, Math.min(255, this.g[k] * f));
			this.b[k] = Math.max(0, Math.min(255, this.b[k] * f));
		}
	}
	// Box filter down to the final size, premultiplied so edges stay clean
	png() {
		const out = Buffer.alloc(this.w * this.h * 4);
		for (let y = 0; y < this.h; y++) for (let x = 0; x < this.w; x++) {
			let r = 0, g = 0, b = 0, a = 0;
			for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
				const k = (y * SS + sy) * this.W + x * SS + sx;
				const al = this.a[k];
				r += this.r[k] * al; g += this.g[k] * al; b += this.b[k] * al; a += al;
			}
			const o = (y * this.w + x) * 4;
			if (a > 0) { out[o] = r / a; out[o + 1] = g / a; out[o + 2] = b / a; out[o + 3] = Math.round((a / (SS * SS)) * 255); }
		}
		return encodePng(this.w, this.h, out);
	}
}

const FABRICS = {
	// Diagonal twill, the default uniform cloth
	twill: { weaveAmp: 0.045, grain: 0.030, mottle: 0.05, weave: (i, j) => Math.sin(((i + j) * Math.PI * 2) / 6) * 0.6 + Math.sin(((i + j) * Math.PI * 2) / 3) * 0.2 },
	// Pique knit for polos and tees: little bumps
	knit: { weaveAmp: 0.06, grain: 0.04, mottle: 0.04, weave: (i, j) => (Math.sin((i * Math.PI * 2) / 5) * Math.sin((j * Math.PI * 2) / 5)) },
	// Heavy denim and canvas: stronger twill, more speckle
	denim: { weaveAmp: 0.075, grain: 0.06, mottle: 0.09, weave: (i, j) => Math.sin(((i - j) * Math.PI * 2) / 8) * 0.7 + Math.sin(((i + j) * Math.PI * 2) / 4) * 0.3 },
	// Smooth nylon and scrubs: sheen, little texture
	nylon: { weaveAmp: 0.02, grain: 0.015, mottle: 0.04, weave: (i, j) => Math.sin(((i + j) * Math.PI * 2) / 10) },
	// Wool: fuzzy
	wool: { weaveAmp: 0.04, grain: 0.07, mottle: 0.08, weave: (i, j) => Math.sin((i * Math.PI * 2) / 4) * Math.sin((j * Math.PI * 2) / 4) },
};

// 5x7 font, one byte per row, bit 4 = left column
const FONT = {};
const rows = {
	A: "0E 11 11 1F 11 11 11", B: "1E 11 11 1E 11 11 1E", C: "0E 11 10 10 10 11 0E", D: "1E 11 11 11 11 11 1E",
	E: "1F 10 10 1E 10 10 1F", F: "1F 10 10 1E 10 10 10", G: "0E 11 10 17 11 11 0F", H: "11 11 11 1F 11 11 11",
	I: "0E 04 04 04 04 04 0E", J: "07 02 02 02 02 12 0C", K: "11 12 14 18 14 12 11", L: "10 10 10 10 10 10 1F",
	M: "11 1B 15 15 11 11 11", N: "11 11 19 15 13 11 11", O: "0E 11 11 11 11 11 0E", P: "1E 11 11 1E 10 10 10",
	Q: "0E 11 11 11 15 12 0D", R: "1E 11 11 1E 14 12 11", S: "0F 10 10 0E 01 01 1E", T: "1F 04 04 04 04 04 04",
	U: "11 11 11 11 11 11 0E", V: "11 11 11 11 11 0A 04", W: "11 11 11 15 15 15 0A", X: "11 11 0A 04 0A 11 11",
	Y: "11 11 0A 04 04 04 04", Z: "1F 01 02 04 08 10 1F", "0": "0E 11 13 15 19 11 0E", "1": "04 0C 04 04 04 04 0E",
	"2": "0E 11 01 02 04 08 1F", "3": "1F 02 04 02 01 11 0E", "4": "02 06 0A 12 1F 02 02", "5": "1F 10 1E 01 01 11 0E",
	"6": "06 08 10 1E 11 11 0E", "7": "1F 01 02 04 08 08 08", "8": "0E 11 11 0E 11 11 0E", "9": "0E 11 11 0F 01 02 0C",
	"-": "00 00 00 1F 00 00 00", " ": "00 00 00 00 00 00 00", ".": "00 00 00 00 00 0C 0C",
};
for (const k in rows) FONT[k] = rows[k].split(" ").map((h) => parseInt(h, 16));

const crcTable = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
	let c = n;
	for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
	crcTable[n] = c >>> 0;
}
function crc32(buf) {
	let c = 0xffffffff;
	for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
	return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
	const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
	const td = Buffer.concat([Buffer.from(type, "ascii"), data]);
	const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td));
	return Buffer.concat([len, td, crc]);
}
function encodePng(w, h, rgba) {
	const raw = Buffer.alloc((w * 4 + 1) * h);
	for (let y = 0; y < h; y++) {
		raw[y * (w * 4 + 1)] = 0;
		rgba.copy(raw, y * (w * 4 + 1) + 1, y * w * 4, (y + 1) * w * 4);
	}
	const ihdr = Buffer.alloc(13);
	ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4);
	ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
	return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", zlib.deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0))]);
}

module.exports = { Canvas, CLOTH, HARD, TAPE, hash2, vnoise };
