"""Carolina State Highway Patrol (CSHP) livery for the Danton Mesa: silver doors on a black car, printed into one 1024 image.

Shared by the door slab (Livery_cshp) and the small marks (Livery_cshp_Fender / _Quarter / _Rear). Every side has its own artwork, so nothing is mirrored.
All drawing is code: the shield follows our own CSHP patch (docs/uniforms/design_cshp_sbi.png), nothing is traced from a real agency.
Model frame, metres, finished heights (photo height - RIDE). A side island is drawn the way a person standing beside the car reads it.
"""
import math
import numpy as np
import vehicle_livery as LIV
import vehicle_textures as T
from vehicle_livery import ink

SIZE, PAD = 1024, 4
X0, X1, Z0, Z1 = .15, 2.47, .370, 1.222                                       # doors below the glass
D = (SIZE - 2 * PAD) / (X1 - X0); H = int(math.ceil((Z1 - Z0) * D)); ROW_R, ROW_L = 4, 4 + H + 6; TOP = ROW_L + H + 6; DP = 600.0
SILVER, BLACK, NAVY, BLUE, WHITE, ICE = (.60, .61, .63), (.022, .022, .025), (.035, .075, .155), (.145, .302, .510), (.93, .94, .95), (.70, .80, .90)
SEAM = ((.39, 1.300), (.72, 1.302), (1.06, 1.306), (1.22, 1.284))             # shut line between the doors (z, x)
PATCHES = {                                                                   # window on the car and its place on the sheet
    "fender": dict(x=(2.56, 3.36), z=(.918, 1.008), rects={"R": (4, TOP, 480, 54), "L": (500, TOP, 480, 54)}),
    "quarter": dict(x=(-.66, -.08), z=(.985, 1.125), rects={"R": (4, TOP + 60, 348, 84), "L": (362, TOP + 60, 348, 84)}),
    "bumper": dict(y=(-.46, .46), z=(.625, .700), rects={"": (4, TOP + 150, 552, 45)}),
    "gate": dict(y=(.395, .535), z=(.800, .965), rects={"": (724, TOP + 60, 126, 149)}, dp=900.0)}
for p in PATCHES.values():
    for r in p["rects"].values(): assert r[0] + r[2] <= SIZE and r[1] + r[3] <= SIZE, (r, SIZE)


def slab_uv(P):
    P = np.asarray(P, float); left = P[:, 1] > 0; s = np.where(left, X1 - P[:, 0], P[:, 0] - X0); return np.stack([(PAD + s * D) / SIZE, (np.where(left, ROW_L, ROW_R) + (P[:, 2] - Z0) * D) / SIZE], -1)


def patch_uv(kind, P):
    p = PATCHES[kind]; P = np.asarray(P, float); dp = p.get("dp", DP)
    if "y" in p: r = p["rects"][""]; return np.stack([(r[0] + (-P[:, 1] - p["y"][0]) * dp) / SIZE, (r[1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)        # s runs to the right as seen from behind
    left = P[:, 1] > 0; s = np.where(left, p["x"][1] - P[:, 0], P[:, 0] - p["x"][0]) * dp; r = np.where(left[:, None], p["rects"]["L"][:2], p["rects"]["R"][:2]); return np.stack([(r[:, 0] + s) / SIZE, (r[:, 1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)


# ---------------------------------------------------------------- the shield
def _outline(k=1.0):
    """Shield outline, 2 units tall, centred: arched top with small horns, full sides, point at the bottom."""
    half = np.array([(0, .93), (.22, .985), (.45, .97), (.66, .90), (.80, 1.0), (.865, .82), (.89, .50), (.86, .15), (.76, -.20), (.58, -.53), (.33, -.80), (0, -1.0)]); t = np.linspace(0, len(half) - 1, 90); i = np.clip(t.astype(int), 0, len(half) - 2); f = (t - i)[:, None]
    g = lambda j: half[np.clip(j, 0, len(half) - 1)]; a, b, c, d = g(i - 1), g(i), g(i + 1), g(i + 2); q = .5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3); q[0, 0] = q[-1, 0] = 0
    return np.concatenate([q, q[-2:0:-1] * (-1, 1)]) * k


def _pine(x, y, h):
    """A pine in four ragged tiers."""
    R = [(x - .018 * h, y), (x - .018 * h, y + .16 * h)]; L = []
    for w, a, b in ((.26, .16, .44), (.21, .36, .62), (.155, .54, .80), (.095, .72, 1.0)): L += [(x - w * h, y + a * h), (x - w * .30 * h, y + b * h)]
    L = R + L; return np.array(L + [(2 * x - u, v) for u, v in L[::-1]])


def shield(canvas, alpha, cx, cy, tall, ss=4):
    """Print the patch, `tall` pixels high, on a piece of sheet."""
    n = int(math.ceil(tall)) + 8; x0, y0 = int(round(cx)) - n // 2, int(round(cy)) - n // 2; nb = n * ss; k = tall / 2 * ss; c = np.array([(cx - x0) * ss, (cy - y0) * ss]); at = lambda q: np.asarray(q, float) * k + c
    sub = np.ones((nb, nb, 3), np.float32) * np.array(SILVER, np.float32); layer = lambda segs, rgb: ink(sub, T.fill(segs, nb, nb, 2), rgb); poly = lambda q, **kw: T.poly_segs(at(q), **kw); cut = T.fill(poly(_outline(.82)), nb, nb, 2)
    al = T.fill(poly(_outline(1.0)), nb, nb, 2); layer(poly(_outline(.985)), (.82, .84, .86)); layer(poly(_outline(.93)), (.30, .32, .36)); layer(poly(_outline(.905)), (.86, .88, .90)); layer(poly(_outline(.865)), NAVY)
    inside = lambda q, rgb: ink(sub, T.fill(poly(q), nb, nb, 2) * cut, rgb)
    sun = (0, .02)
    for a in np.radians(np.arange(15, 166, 15)): d = np.array([math.cos(a), math.sin(a)]); w = np.array([-d[1], d[0]]); b = np.array(sun); inside([b + d * .24 - w * .012, b + d * (.50 if int(round(math.degrees(a))) % 30 == 0 else .40) - w * .004, b + d * (.50 if int(round(math.degrees(a))) % 30 == 0 else .40) + w * .004, b + d * .24 + w * .012], ICE)
    t = np.linspace(0, np.pi, 40); inside(np.stack([sun[0] + .19 * np.cos(t), sun[1] + .19 * np.sin(t)], 1), WHITE)
    x = np.linspace(-.9, .9, 40); inside(np.concatenate([np.stack([x, .03 + .045 * np.cos(x * 5.2)], 1), [(.9, -.60), (-.9, -.60)]]), BLUE); inside(np.concatenate([np.stack([x, -.10 + .05 * np.sin(x * 4 + .6)], 1), [(.9, -.60), (-.9, -.60)]]), (.075, .155, .290))
    y = np.linspace(.03, -.60, 24); u = (.03 - y) / .63; mid = .17 * np.sin(u * 4.4) * (1 - .25 * u); w = .012 + .13 * u ** 1.5; inside(np.concatenate([np.stack([mid - w, y], 1), np.stack([mid + w, y], 1)[::-1]]), WHITE); inside(np.concatenate([np.stack([mid - w * .12, y], 1), np.stack([mid + w * .12, y], 1)[::-1]]), BLUE)
    for px, py, h in ((-.54, -.30, .80), (.54, -.30, .80), (-.34, -.20, .50), (.34, -.20, .50)): inside(_pine(px, py, h), ICE)
    def arc(text, cap, yc, rad, track, wide):                                  # text on a wide arc (rad > 0 bends like a smile turned over)
        gl, wd = T.glyphs(text, 0.0, track); cap = min(cap, wide / wd); out = []
        for g in gl: xm = (g["x0"] + g["x1"]) / 2 * cap - wd * cap / 2; ph = xm / rad; sg = g["segs"] * cap - np.array([(g["x0"] + g["x1"]) / 2 * cap, 0]); cs, sn = math.cos(ph), math.sin(ph); out.append(np.array([rad * sn, yc - rad * (1 - cs)]) + sg[..., 0:1] * np.array([cs, -sn]) + sg[..., 1:2] * np.array([sn, cs]))
        return np.concatenate(out) * k + c
    inside([(-.86, .60), (.86, .60), (.86, .95), (-.86, .95)], NAVY); layer(arc("CAROLINA STATE", .160, .655, 3.4, .03, 1.44), WHITE); inside([(-.80, -.36), (.80, -.36), (.80, -.62), (-.80, -.62)], NAVY); inside([(-.80, -.335), (.80, -.335), (.80, -.36), (-.80, -.36)], WHITE)
    layer(arc("HIGHWAY PATROL", .130, -.500, -9, .02, 1.00), WHITE)
    down = lambda a: a.reshape(n, ss, n, ss, *a.shape[2:]).mean((1, 3)).astype(np.float32); reg = canvas[y0:y0 + n, x0:x0 + n]; a_ = down(al); reg[:] = reg * (1 - a_[..., None]) + down(sub) * a_[..., None]
    if alpha is not None: alpha[y0:y0 + n, x0:x0 + n] = np.maximum(alpha[y0:y0 + n, x0:x0 + n], a_)


# ---------------------------------------------------------------- text and sheet
def across(text, width, cap, seam, left, track=.0, gap=.030, words=False):
    """A line exactly `width` px wide from `left`, opened up where the shut line crosses it, so no letter is cut. Returns segments."""
    gl, _ = T.glyphs(text, 0.0, track); x0, x1 = np.array([g["x0"] for g in gl]), np.array([g["x1"] for g in gl]); best = None
    for k in ([len(text[:i].replace(" ", "")) - 1 for i, ch in enumerate(text) if ch == " "] if words else range(len(gl) - 1)):      # a small line may only open between words
        u, shift = width / x1[-1], 0.0
        for _ in range(6): shift = max(0.0, gap * D - (x0[k + 1] - x1[k]) * u); u = (width - shift) / x1[-1]
        m = left + (x1[k] * u + x0[k + 1] * u + shift) / 2; err = abs(m - seam)
        if best is None or err < best[0]: best = (err, k, u, shift, m)
    err, k, u, shift, m = best; move = seam - m                               # slide the whole line the last bit
    print(f"  livery {text}: opened after letter {k + 1}, moved {move / D * 1000:.0f} mm, letters {u / cap:.2f} wide", flush=True)
    return np.concatenate([g["segs"] * np.array([u, cap]) + np.array([left + move + (shift if i > k else 0), 0]) for i, g in enumerate(gl)])


def sheet_shape(m):
    """The cut of the silver vinyl: the doors, handle holes filled, shut line bridged, corners rounded. Three times finer than the sheet, so lines drawn from it are smooth."""
    s = LIV._fill_holes(LIV._close_h(m, 16)); r = 12; s = LIV._disk(LIV.erode_disk(s, r).astype(np.float32), r)[0] > .5; s = np.repeat(np.repeat(s, 3, 0), 3, 1).astype(np.float32); return T.blur(T.blur(s, 8), 8) > .5


def paint_art(slab_mask):
    """Colour (S, S, 3) and alpha (S, S). slab_mask: texels covered by the door slab."""
    art = np.ones((SIZE, SIZE, 3), np.float32) * np.array(SILVER, np.float32); alpha = np.zeros((SIZE, SIZE), np.float32)
    for side, row in (("R", ROW_R), ("L", ROW_L)):
        sub, m = art[row:row + H], slab_mask[row:row + H]; shape = sheet_shape(m); fine = lambda q: q.reshape(H, 3, SIZE, 3).mean((1, 3)).astype(np.float32); alpha[row:row + H] = fine(shape); zt = lambda z: (z - Z0) * D; sx = (lambda x: (x - X0) * D + PAD) if side == "R" else (lambda x: (X1 - x) * D + PAD)
        for a, b, rgb in ((.016, .036, NAVY), (.042, .047, BLACK)): ink(sub, fine(LIV.erode_disk(shape, a * D * 3) & ~LIV.erode_disk(shape, b * D * 3)), rgb)
        seam = lambda z: sx(float(np.interp(z, [s[0] for s in SEAM], [s[1] for s in SEAM]))); ends = sorted((sx(1.86), sx(.485))); w = ends[1] - ends[0]
        z1, cap = .700, .190; LIV.outlined_text(sub, across("STATE TROOPER", w, cap * D, seam(z1 + cap / 2), ends[0], .02) + np.array([0, zt(z1)]), WHITE, BLACK, .0065 * D)
        s2 = sorted((sx(1.86), sx(.50))); ink(sub, T.fill(T.poly_segs(np.array([(s2[0], zt(.668)), (s2[1], zt(.668)), (s2[1], zt(.680)), (s2[0], zt(.680))])), *sub.shape[:2], 3), NAVY)
        cap = .052; t2 = s2[0] + (s2[1] - s2[0] - 1.10 * D) / 2; ink(sub, T.fill(across("CAROLINA STATE HIGHWAY PATROL", 1.10 * D, cap * D, seam(.62), t2, .06, words=True) + np.array([0, zt(.592)]), *sub.shape[:2], 4), NAVY)
        shield(sub, None, sx(2.130), zt(.765), .46 * D)
    for kind, p in PATCHES.items():
        dp = p.get("dp", DP)
        for side, (rx, ry, rw, rh) in p["rects"].items():
            tile = np.ones((rh, rw, 3), np.float32) * np.array((.74, .75, .77), np.float32); a = np.zeros((rh, rw), np.float32)
            if kind == "gate":
                big = np.ones((rh + 80, rw + 80, 3), np.float32) * np.array(SILVER, np.float32); ba = np.zeros(big.shape[:2], np.float32); shield(big, ba, rw / 2 + 40, rh / 2 + 40, rh - 8); tile, a = big[40:-40, 40:-40], ba[40:-40, 40:-40]
            else:
                text, cap, trk = {"fender": ("HIGHWAY PATROL", .054, .10), "quarter": ("CSHP", .105, .08), "bumper": ("STATE TROOPER", .054, .16)}[kind]; gl, w = T.glyphs(text, 0.0, trk); cap = min(cap * dp, rw * .97 / w); segs = np.concatenate([g["segs"] * cap + np.array([(rw - w * cap) / 2, (rh - cap) / 2]) for g in gl]); a = T.fill(segs, rh, rw, 4)
                if kind == "quarter": a[:] = np.maximum(a, 0)
            art[ry:ry + rh, rx:rx + rw] = tile; alpha[ry:ry + rh, rx:rx + rw] = a
    return art, alpha
