"""Ocean County Sheriff livery for the Danton Striker, printed into one 1024 image (colour + roughness) that the
Livery_sheriff door slab and the small body patches (Livery_sheriff_Fender / _Quarter / _Rear) all share.

Layout of the image (V up, pixels from the bottom):
  right-side door island, left-side door island (own art each, so no text is ever mirrored), then a shelf of patch rectangles.
All the maths that places things on the car lives here, so danton_striker.py (UVs) and the texture painter agree.
Model frame, metres: x forward from the rear axle, y left, z up. A side island is drawn in READING space (s to the viewer's right):
the right side reads front-to-right, the left side reads front-to-left, so on both sides the text reads correctly and the star is toward the front.
"""
import math
import numpy as np
import vehicle_textures as T

SIZE = 1024
X0, X1, Z0, Z1 = .15, 2.43, .27, 1.14                 # door slab window, m
D = (SIZE - 8) / (X1 - X0)                            # px per metre on the doors
H = int(math.ceil((Z1 - Z0) * D))
PAD = 4
ROW_R, ROW_L = 4, 4 + H + 6                           # island bottoms
DP = 640.0                                            # px per metre on the small patches
NAVY, GOLD, GOLD_DARK, WHITE = (0 / 255, 40 / 255, 85 / 255), (212 / 255, 170 / 255, 50 / 255), (146 / 255, 108 / 255, 22 / 255), (.94, .94, .93)
# the approved design (docs/previews/ocso_striker_side.jpg), real sizes in metres
TEXT_W, SHERIFF_CAP, OCEAN_CAP, TEXT_GAP, TEXT_X = 1.32, .26, .13, .045, 1.30   # both lines the same width (1.32 m, not 1.45: the doors are 2.28 m and the star needs its own space); centre of the block along the car
TEXT_Z0, OUTLINE = .37, .012                                                    # baseline of SHERIFF, gold outline round the letters
STAR_W, STAR_X, CREST_W = .45, 2.165, .38                                         # star tip to tip, its centre along the car, crest ring as a share of the star
LINE_W, LINE_IN = .028, .003                                                     # gold edge line: width and distance in from the slab edge
SEAM = ((.283, 1.222), (.70, 1.212), (1.10, 1.180))   # (z, x) of the shut line between the doors
HALF_GAP = .020                                       # clear each side of the shut line, m

# patches: name -> (x0, x1, z0, z1 in m, pixel rect (x, y, w, h) on the sheet for side 'R', 'L'; rear has one)
_top = ROW_L + H + 6
PATCHES = {
    "fender": dict(x=(2.44, 3.12), z=(.835, .935), rects={"R": (4, _top, 435, 64), "L": (444, _top, 435, 64)}),
    "quarter": dict(x=(-.46, .04), z=(.840, .940), rects={"R": (4, _top + 70, 320, 64), "L": (330, _top + 70, 320, 64)}),
    "rear": dict(y=(-.40, .40), z=(.790, .865), rects={"": (4, _top + 140, 512, 48)}),
}
for p in PATCHES.values():
    for r in p["rects"].values(): assert r[1] + r[3] <= SIZE, (r, SIZE)


def seam_x(z): return float(np.interp(z, [s[0] for s in SEAM], [s[1] for s in SEAM]))


# ---------------------------------------------------------------- UVs (position based, model frame metres) — used by danton_striker.py
def slab_uv(P):
    """P (n,3) model metres of vertices on the door slab -> (n,2). Left side (y>0) and right side use separate islands."""
    P = np.asarray(P, float); left = P[:, 1] > 0
    s = np.where(left, X1 - P[:, 0], P[:, 0] - X0); row = np.where(left, ROW_L, ROW_R)
    return np.stack([(PAD + s * D) / SIZE, (row + (P[:, 2] - Z0) * D) / SIZE], -1)


def patch_uv(kind, P):
    p = PATCHES[kind]; P = np.asarray(P, float); n = len(P)
    if kind == "rear":
        r = p["rects"][""]; s = (-P[:, 1] - p["y"][0]) * DP; t = (P[:, 2] - p["z"][0]) * DP
        return np.stack([(r[0] + s) / SIZE, (r[1] + t) / SIZE], -1)
    left = P[:, 1] > 0; s = np.where(left, p["x"][1] - P[:, 0], P[:, 0] - p["x"][0]) * DP; t = (P[:, 2] - p["z"][0]) * DP
    out = np.zeros((n, 2))
    for side, m in (("L", left), ("R", ~left)):
        r = p["rects"][side]; out[m] = np.stack([(r[0] + s[m]) / SIZE, (r[1] + t[m]) / SIZE], -1)
    return out


# ---------------------------------------------------------------- art
def ink(canvas, cov, rgb):
    canvas[:] = canvas * (1 - cov[..., None]) + np.array(rgb, np.float32) * cov[..., None]


def fit_line(text, width, cap, seam, centre, tracks=(0.0,), bold=0.0):
    """One line of text in px, exactly `width` wide with caps `cap` tall, spaced so that a gap falls on the shut line (`seam`, px) and the block
    sits as close to `centre` as that allows: word gaps only when the text has words, else any letter gap. The type is stretched sideways to make the width.
    Returns segs, (left, right), stretch."""
    breaks, n = [], 0                                        # a line of words breaks at a word gap only; a single word at any letter gap
    for ch in text:
        if ch == " ": breaks.append(n - 1)
        else: n += 1
    best = None
    for trk in tracks:
        gl, _ = T.glyphs(text, bold, trk); x0 = [g["x0"] for g in gl]; x1 = [g["x1"] for g in gl]
        for k in (breaks or range(len(gl) - 1)):
            u = width / x1[-1]
            for _ in range(5):
                extra = max(0.0, 2 * HALF_GAP * D - (x0[k + 1] - x1[k]) * u); u = (width - extra) / x1[-1]
            left = seam - (x1[k] * u + x0[k + 1] * u + extra) / 2; err = abs(left + width / 2 - centre)
            if best is None or err < best[0]: best = (err, trk, k, extra, u, left, gl)
    err, trk, k, extra, u, left, gl = best
    segs = np.concatenate([g["segs"] * np.array([u, cap]) + np.array([left + (extra if i > k else 0), 0]) for i, g in enumerate(gl)])
    return segs, (left, left + width), u / cap


def _disk(m, r):
    """Sum of m over a disk of radius r px round every texel (FFT, no wrap), and the disk's area."""
    R = int(math.ceil(r)); h, w = m.shape; ph, pw = h + 2 * R + 2, w + 2 * R + 2
    k = np.zeros((ph, pw), np.float32); yy, xx = np.mgrid[-R:R + 1, -R:R + 1]; k[:2 * R + 1, :2 * R + 1] = (yy * yy + xx * xx) <= r * r; k = np.roll(k, (-R, -R), (0, 1))
    a = np.zeros((ph, pw), np.float32); a[R + 1:R + 1 + h, R + 1:R + 1 + w] = m
    return np.fft.irfft2(np.fft.rfft2(a) * np.fft.rfft2(k), s=(ph, pw))[R + 1:R + 1 + h, R + 1:R + 1 + w], float(k.sum())


def erode_disk(m, r): c, a = _disk(m.astype(np.float32), r); return c >= a - .5


def outlined_text(sub, segs, gold, ink_rgb, outline_px, ss=3):
    """Print letters with a gold outline (a true offset by outline_px, round corners) onto sub. Drawn at ss x resolution, then averaged down."""
    h, w = sub.shape[:2]; cov = T.fill(segs * ss, h * ss, w * ss, 2); dil = _disk(cov, outline_px * ss)[0] > .5
    down = lambda a: a.reshape(h, ss, w, ss).mean((1, 3)).astype(np.float32)
    ink(sub, down(dil.astype(np.float32)), gold); ink(sub, down(cov), ink_rgb)


def edge_line(sub, m):
    """Gold line round the doors: the slab outline with the handle holes filled, the shut line bridged and the corners rounded off like a
    cut vinyl sheet, then a band LINE_W wide that stands LINE_IN in from the edge. Constant width all the way round."""
    shape = _fill_holes(_close_h(m, 16)); r = 12                                              # opening: thin spikes of the skin go, corners round to about 27 mm
    shape = _disk(erode_disk(shape, r).astype(np.float32), r)[0] > .5; shape = T.blur(shape.astype(np.float32), 6) > .5
    a, b = LINE_IN * D, (LINE_IN + LINE_W) * D
    ring = erode_disk(shape, a) & ~erode_disk(shape, b)
    ink(sub, np.clip(T.blur(ring.astype(np.float32), .8) * 1.15, 0, 1), GOLD)
    return T.blur(shape.astype(np.float32), .7)                                            # also the cut of the slab: nothing is printed outside it


def crest(canvas, cx, cy, R, ss=4):
    """County crest drawn to docs/previews/crest_a.svg at radius R px: blue ring, OCEAN COUNTY over CAROLINA STATE upright inside the band, white inner ring,
    sky disc with sun and two smooth wave curves. Drawn at ss x size and averaged down, so every edge is smooth."""
    n = int(math.ceil(2 * R)) + 8; x0, y0 = int(round(cx)) - n // 2, int(round(cy)) - n // 2; nb = n * ss
    c, cyl = (cx - x0) * ss, (cy - y0) * ss; k = R * ss / 96.0; blue = (0, 98 / 255, 155 / 255); white = (1, 1, 1)             # svg units -> big px
    sub = np.ones((nb, nb, 3), np.float32) * np.array(blue, np.float32)
    def layer(segs, rgb, s=2): ink(sub, T.fill(segs, nb, nb, s), rgb)
    ring = lambda r: T.circle(c, cyl, r * k, 240)
    alpha = T.fill(T.poly_segs(ring(96)), nb, nb, 2)
    layer(T.poly_segs(ring(92.0 + 1.0), holes=(ring(91.0),)), white)                                                       # thin white ring (svg stroke 2 at r 92)
    layer(T.poly_segs(ring(62)), white); layer(T.poly_segs(ring(56)), (196 / 255, 226 / 255, 240 / 255))
    layer(T.poly_segs(T.circle(c, cyl + 8 * k, 24 * k, 120)), (244 / 255, 190 / 255, 66 / 255))                           # sun
    disc = T.fill(T.poly_segs(ring(56)), nb, nb, 2); yy = (np.arange(nb)[:, None] + .5 - cyl) / k; xx = (np.arange(nb)[None, :] + .5 - c) / k
    for off, x_start, rgb in ((-4, -60, (111 / 255, 168 / 255, 204 / 255)), (-22, -64, blue)):                             # two sine waves, period 36, height 4 (the svg q / t path)
        ink(sub, ((yy < off + 4.0 * np.sin(2 * math.pi * (xx - x_start) / 36)) * disc).astype(np.float32), rgb)
    layer(T.poly_segs(ring(56 + 1.5), holes=(ring(56 - 1.5),)), blue)
    def ring_text(text, rad, cap, top, track):
        gl, wd = T.glyphs(text, 0.0, track); span = wd * cap; out = []
        for g in gl:
            xm = (g["x0"] + g["x1"]) / 2 * cap; phi = (xm - span / 2) / rad; sg = g["segs"] * cap - np.array([xm, 0.0]); sn, cs = math.sin(phi), math.cos(phi)
            if top: base, tan, up = np.array([c + rad * sn, cyl + rad * cs]), np.array([cs, -sn]), np.array([sn, cs])         # letters stand outward over the top
            else: base, tan, up = np.array([c + rad * sn, cyl - rad * cs]), np.array([cs, sn]), np.array([-sn, cs])           # upright along the bottom, tops toward the centre
            out.append(base + sg[..., 0:1] * tan + sg[..., 1:2] * up)
        return np.concatenate(out)
    layer(ring_text("OCEAN COUNTY", 74 * k, 10.5 * k, True, .10), white); layer(ring_text("CAROLINA STATE", 82 * k, 8.5 * k, False, .10), white)
    down = lambda a: a.reshape(n, ss, n, ss, *a.shape[2:]).mean((1, 3)).astype(np.float32)
    region = canvas[y0:y0 + n, x0:x0 + n]; al = down(alpha)[..., None]; region[:] = region * (1 - al) + down(sub) * al


def facet_star(canvas, cx, cy, r):
    outline = T.fill(T.poly_segs(T.star(cx, cy, r)), *canvas.shape[:2], 4); ink(canvas, outline, GOLD_DARK)
    r2 = r - 3.2; pts = T.star(cx, cy, r2); c = np.array([cx, cy])                    # a fine darker outline, then simple facets
    for k in range(5):                                      # each arm in two facets
        tip, vl, vr = pts[2 * k], pts[(2 * k - 1) % 10], pts[(2 * k + 1) % 10]
        for tri, sh in (((c, tip, vl), 1.07), ((c, tip, vr), .90)):
            cov = T.fill(T.poly_segs(np.array(tri)), *canvas.shape[:2], 4); ink(canvas, cov, tuple(np.clip(np.array(GOLD) * sh, 0, 1)))


def flag(canvas, x, y, w, h, canton_right=False):
    """Small US flag, bottom-left (x, y), size w x h px; the canton leads (toward the front of the car)."""
    sh, sw = canvas.shape[:2]; S_ = 6; red, blue = (178 / 255, 34 / 255, 52 / 255), (60 / 255, 59 / 255, 110 / 255)
    for i in range(13):
        yy = y + h * (12 - i) / 13; cov = T.fill(T.poly_segs(np.array([(x, yy), (x + w, yy), (x + w, yy + h / 13), (x, yy + h / 13)])), sh, sw, S_)
        ink(canvas, cov, red if i % 2 == 0 else (1, 1, 1))
    cw = w * .42; cx0 = x + w - cw if canton_right else x
    ink(canvas, T.fill(T.poly_segs(np.array([(cx0, y + h * 6 / 13), (cx0 + cw, y + h * 6 / 13), (cx0 + cw, y + h), (cx0, y + h)])), sh, sw, S_), blue)
    for i in range(3):
        for j in range(3): ink(canvas, T.fill(T.poly_segs(T.circle(cx0 + cw * (.2 + .3 * i), y + h * (6 / 13 + 7 / 13 * (.2 + .3 * j)), max(h * .06, .5), 10)), sh, sw, S_), (1, 1, 1))


def paint_art(slab_mask):
    """Colour print (S,S,3) and alpha (S,S). slab_mask (S,S) bool = texels covered by the two door slabs (for the gold edge line)."""
    S = SIZE; art = np.ones((S, S, 3), np.float32) * np.array(WHITE, np.float32); alpha = np.zeros((S, S), np.float32)
    for side, row in (("R", ROW_R), ("L", ROW_L)):                                      # --- door islands, each drawn in reading space
        sub = art[row:row + H]; m = slab_mask[row:row + H]
        s_of = (lambda x: (x - X0) * D + PAD) if side == "R" else (lambda x: (X1 - x) * D + PAD); zt = lambda z: (z - Z0) * D
        alpha[row:row + H] = np.maximum(alpha[row:row + H], edge_line(sub, m))
        z_ocean = TEXT_Z0 + SHERIFF_CAP + TEXT_GAP; centre = s_of(TEXT_X)
        for text, cap, z0 in (("OCEAN COUNTY", OCEAN_CAP, z_ocean), ("SHERIFF", SHERIFF_CAP, TEXT_Z0)):
            seam = s_of(seam_x(z0 + cap / 2))
            segs, (a_, b_), st = fit_line(text, TEXT_W * D, cap * D, seam, centre); centre = (a_ + b_) / 2;           # the second line follows the first
            print(f"  livery {side} {text}: stretch {st:.2f}", flush=True)
            outlined_text(sub, segs + np.array([0, zt(z0)]), GOLD, NAVY, OUTLINE * D)
        sx_, sy_ = s_of(STAR_X), zt(TEXT_Z0 + (SHERIFF_CAP + TEXT_GAP + OCEAN_CAP) / 2); star_r = STAR_W / (2 * math.cos(math.radians(18))) * D
        facet_star(sub, sx_, sy_, star_r); crest(sub, sx_, sy_, CREST_W * STAR_W / 2 * D)
    for kind, p in PATCHES.items():                                                     # --- small marks, cut out of the sheet by alpha
        for side, (rx, ry, rw, rh) in p["rects"].items():
            tile = np.ones((rh, rw, 3), np.float32) * (np.array(GOLD, np.float32) if kind == "rear" else 1); a = np.zeros((rh, rw), np.float32)
            def line(text, cap_max, trk, width_max):
                gl, w = T.glyphs(text, 0.0, trk); cap = min(cap_max, width_max / w); return gl, w, cap
            if kind == "rear":
                gl, w, cap = line("SHERIFF", .068 * DP, .04, rw * .96); x = (rw - w * cap) / 2; y = (rh - cap) / 2
                segs = np.concatenate([g["segs"] * cap + np.array([x, y]) for g in gl]); cov = T.fill(segs, rh, rw, 4); ink(tile, cov, GOLD); a = cov
            elif kind == "fender":
                gl, w, cap = line("SERVING OCEAN COUNTY", .052 * DP, .03, rw * .96); x = (rw - w * cap) / 2; y = (rh - cap) / 2
                segs = np.concatenate([g["segs"] * cap + np.array([x, y]) for g in gl]); cov = T.fill(segs, rh, rw, 4); ink(tile, cov, (1, 1, 1)); a = cov
            else:
                fh = .060 * DP; fw = fh * 1.9
                gl, w, cap = line("DIAL 911", .052 * DP, .03, rw * .96 - fw - .02 * DP); total = w * cap + .02 * DP + fw; x = (rw - total) / 2; y = (rh - cap) / 2
                segs = np.concatenate([g["segs"] * cap + np.array([x, y]) for g in gl]); cov = T.fill(segs, rh, rw, 4); ink(tile, cov, (1, 1, 1)); a = cov.copy()
                fx = x + w * cap + .02 * DP; fy = (rh - fh) / 2; fcanvas = np.ones((rh, rw, 3), np.float32); flag(fcanvas, fx, fy, fw, fh, canton_right=(side == "L") is False)
                fa = np.zeros((rh, rw), np.float32); fa[int(fy):int(fy + fh) + 1, int(fx):int(fx + fw) + 1] = 1
                tile = np.where(fa[..., None] > 0, fcanvas, tile); a = np.maximum(a, fa)
            art[ry:ry + rh, rx:rx + rw] = tile; alpha[ry:ry + rh, rx:rx + rw] = a
    return art, alpha


def _erode(m, n):
    m = m.copy()
    for i in range(n):
        m = m & np.roll(m, 1, 0) & np.roll(m, -1, 0) & np.roll(m, 1, 1) & np.roll(m, -1, 1)
        if i % 2: m = m & np.roll(np.roll(m, 1, 0), 1, 1) & np.roll(np.roll(m, -1, 0), -1, 1)
    return m


def _close_h(m, k):
    """Bridge gaps up to 2k px wide along rows (the shut line between the doors)."""
    d = m.copy()
    for i in range(1, k + 1): d |= np.roll(m, i, 1) | np.roll(m, -i, 1)
    e = d.copy()
    for i in range(1, k + 1): e &= np.roll(d, i, 1) & np.roll(d, -i, 1)
    return e


def _fill_holes(m):
    """Fill every hole (the door handle cut-outs) so only the outer outline is left."""
    out = ~m; reach = np.zeros_like(m); reach[0, :] = out[0, :]; reach[-1, :] = out[-1, :]; reach[:, 0] = out[:, 0]; reach[:, -1] = out[:, -1]
    for _ in range(600):
        n = reach | np.roll(reach, 1, 0) | np.roll(reach, -1, 0) | np.roll(reach, 1, 1) | np.roll(reach, -1, 1); n &= out
        if (n == reach).all(): break
        reach = n
    return ~reach
