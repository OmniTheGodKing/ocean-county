// Generates tileable grille + lens textures (original, procedural). Run: node make_textures.js
const zlib = require('zlib'), fs = require('fs'), path = require('path');
const OUT = path.join(__dirname, 'textures');
fs.mkdirSync(OUT, { recursive: true });

const crcT = new Uint32Array(256).map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
function crc(buf) { let c = 0xFFFFFFFF; for (const b of buf) c = crcT[(c ^ b) & 255] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; }
function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type), data]);
  const c = Buffer.alloc(4); c.writeUInt32BE(crc(td));
  return Buffer.concat([len, td, c]);
}
function png(w, h, rgb) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) { raw[y * (w * 3 + 1)] = 0; rgb.copy(raw, y * (w * 3 + 1) + 1, y * w * 3, (y + 1) * w * 3); }
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}
const smooth = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };

// ---- grille ----
const N = 512, COLS = 8, ROWS = 12;
const cw = N / COLS, rh = N / ROWS;       // 64 x 42.67
const HW = cw * 0.47, HH = rh * 0.40;      // hexagon half width (vertex) / half height (flat edge)
function grilleD(x, y) {                    // signed distance-ish: <0 inside opening, >0 on bar
  const r0 = Math.round(y / rh - 0.5);
  let best = 1e9;
  for (let r = r0 - 1; r <= r0 + 2; r++) {
    const cy = (r + 0.5) * rh, off = (((r % 2) + 2) % 2) * cw / 2;
    const k0 = Math.round((x - off - cw / 2) / cw);
    for (let k = k0 - 1; k <= k0 + 1; k++) {
      const cx = off + (k + 0.5) * cw;
      const px = Math.abs(x - cx), py = Math.abs(y - cy);
      const f = Math.max(py / HH, px / HW + py / (2 * HH));
      const d = (f - 1) * HH * 0.9;
      if (d < best) best = d;
    }
  }
  return best;
}
const SS = 2; // supersample for color mask
const dField = new Float32Array(N * N), hField = new Float32Array(N * N);
const BW = 4.5; // rounded edge width in px
for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
  const d = grilleD(x + 0.5, y + 0.5);
  dField[y * N + x] = d;
  const t = Math.min(1, Math.max(0, d / BW));
  hField[y * N + x] = Math.sin(t * Math.PI / 2);   // rounded bar, flat floor in the opening
}
function blurWrap(f, w, h) {
  const o = new Float32Array(f.length);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    let s = 0;
    for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) s += f[((y + j + h) % h) * w + (x + i + w) % w] * (i === 0 && j === 0 ? 4 : (i === 0 || j === 0) ? 2 : 1);
    o[y * w + x] = s / 16;
  }
  return o;
}
function normalMap(hf, w, h, strength) {
  const out = Buffer.alloc(w * h * 3);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const dx = (hf[y * w + (x + 1) % w] - hf[y * w + (x - 1 + w) % w]) * 0.5;
    const dy = (hf[((y + 1) % h) * w + x] - hf[((y - 1 + h) % h) * w + x]) * 0.5;
    let nx = -dx * strength, ny = dy * strength, nz = 1; // image y is down, OpenGL green = up
    const l = Math.hypot(nx, ny, nz); nx /= l; ny /= l; nz /= l;
    const i = (y * w + x) * 3;
    out[i] = Math.round((nx * 0.5 + 0.5) * 255); out[i + 1] = Math.round((ny * 0.5 + 0.5) * 255); out[i + 2] = Math.round((nz * 0.5 + 0.5) * 255);
  }
  return out;
}
const gNormal = normalMap(blurWrap(hField, N, N), N, N, 2.2);
const gColor = Buffer.alloc(N * N * 3);
for (let i = 0; i < N * N; i++) {
  const m = smooth(-0.8, 0.8, dField[i]); // 0 opening, 1 bar
  const c = [6 + (38 - 6) * m, 6 + (38 - 6) * m, 7 + (40 - 7) * m];
  gColor[i * 3] = Math.round(c[0]); gColor[i * 3 + 1] = Math.round(c[1]); gColor[i * 3 + 2] = Math.round(c[2]);
}

// ---- lens ----
const L = 256, PER = 8; // 32 ribs
const lh = new Float32Array(L * L);
for (let y = 0; y < L; y++) for (let x = 0; x < L; x++) lh[y * L + x] = 0.5 - 0.5 * Math.cos(2 * Math.PI * (x + 0.5) / PER);
const lNormal = normalMap(lh, L, L, 1.1);

// ---- seam check: mean abs step across wrap edge vs interior steps ----
function seam(name, buf, w, h) {
  let edgeH = 0, intH = 0, edgeV = 0, intV = 0;
  const px = (x, y, c) => buf[(y * w + x) * 3 + c];
  for (let y = 0; y < h; y++) for (let c = 0; c < 3; c++) {
    edgeH += Math.abs(px(w - 1, y, c) - px(0, y, c));
    for (let x = 0; x < w - 1; x++) intH += Math.abs(px(x, y, c) - px(x + 1, y, c)) / (w - 1);
  }
  for (let x = 0; x < w; x++) for (let c = 0; c < 3; c++) {
    edgeV += Math.abs(px(x, h - 1, c) - px(x, 0, c));
    for (let y = 0; y < h - 1; y++) intV += Math.abs(px(x, y, c) - px(x, y + 1, c)) / (h - 1);
  }
  const n = h * 3, m = w * 3;
  console.log(`${name}: edge step H ${(edgeH / n).toFixed(3)} vs interior ${(intH / n).toFixed(3)} | V ${(edgeV / m).toFixed(3)} vs interior ${(intV / m).toFixed(3)}`);
}
seam('grille_normal', gNormal, N, N); seam('grille_color', gColor, N, N); seam('lens_normal', lNormal, L, L);
const px0 = (b, w, x, y) => [b[(y * w + x) * 3], b[(y * w + x) * 3 + 1], b[(y * w + x) * 3 + 2]];
console.log('flat sample (opening floor) grille normal', px0(gNormal, N, 32, 21), 'lens', px0(lNormal, L, 0, 0));

fs.writeFileSync(path.join(OUT, 'grille_normal.png'), png(N, N, gNormal));
fs.writeFileSync(path.join(OUT, 'grille_color.png'), png(N, N, gColor));
fs.writeFileSync(path.join(OUT, 'lens_normal.png'), png(L, L, lNormal));
console.log('written to', OUT);
