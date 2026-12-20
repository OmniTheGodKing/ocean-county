"""Greenville Police livery for the Forge Regent: navy vinyl on a white car, printed into one 1024 image with a clear background, so the paint shows through.

Shared by the door slab (Livery_gpd) and the cut windows (Livery_gpd_Quarter / _Rear). Every side has its own artwork, so nothing is mirrored.
All drawing is code: the shield is our own GPD patch (uniforms/gear_parts.py: letters, bridge, three waves). City agency: no star, no county name.
Model frame, metres. A side sheet is drawn the way a person standing beside the car reads it.
"""
import math, os
import numpy as np
import vehicle_textures as T
from vehicle_livery import ink

SIZE, PAD = 1024, 4
X0, X1, Z0, Z1 = .070, 2.385, .283, 1.100                                     # doors below the glass
D = (SIZE - 2 * PAD) / (X1 - X0); H = int(math.ceil((Z1 - Z0) * D)); ROW_R, ROW_L = 4, 4 + H + 6; TOP = ROW_L + H + 6; DP = 345.0
NAVY, ICE, GOLD, WHITE, GREY = (.098, .137, .275), (.52, .62, .74), (.800, .640, .330), (.95, .955, .96), (.44, .47, .52)
SEAM = ((.45, 1.275), (.66, 1.269), (.86, 1.266), (.95, 1.255))               # shut line between the doors (z, x)
PATCHES = {                                                                   # window on the car and its place on the sheet
    "quarter": dict(x=(-.945, .490), z=(.590, 1.018), rects={"R": (4, TOP, 496, 148), "L": (508, TOP, 496, 148)}),
    "strip": dict(x=(.330, .560), z=(.285, .5902), rects={"R": (548, TOP + 156, 80, 106), "L": (640, TOP + 156, 80, 106)}),                    # the sliver of body between rear door and wheel
    "trunk": dict(y=(-.330, .330), z=(.772, .922), rects={"": (4, TOP + 156, 528, 120)}, dp=800.0)}
for p in PATCHES.values():
    for r in p["rects"].values(): assert r[0] + r[2] <= SIZE and r[1] + r[3] <= SIZE, (r, SIZE)

# the band: top edge, bottom edge (the doors are filled down to the sill)
TOP_EDGE = ((-.95, .985), (-.80, .982), (-.60, .972), (-.40, .952), (-.20, .915), (-.02, .858), (.14, .780), (.30, .655), (.46, .575), (.66, .528), (.95, .496), (1.30, .476), (1.70, .452), (2.10, .434), (2.45, .420))
LOW_EDGE = ((-.95, .972), (-.80, .950), (-.60, .915), (-.40, .872), (-.22, .815), (-.10, .74), (.0, .60), (.1, .2), (2.5, .1))


def curve(table, x):
    """Smooth line through the table (monotone cubic)."""
    t = np.array(table); X, Y = t.T; h = np.diff(X); s = np.diff(Y) / h; m = np.r_[s[0], np.where(s[:-1] * s[1:] > 0, 2 * s[:-1] * s[1:] / np.where(s[:-1] + s[1:] == 0, 1, s[:-1] + s[1:]), 0), s[-1]]; i = np.clip(np.searchsorted(X, x) - 1, 0, len(h) - 1); u = (x - X[i]) / h[i]
    return Y[i] * (1 + 2 * u) * (1 - u) ** 2 + m[i] * h[i] * u * (1 - u) ** 2 + Y[i + 1] * u * u * (3 - 2 * u) + m[i + 1] * h[i] * u * u * (u - 1)


def slab_uv(P):
    P = np.asarray(P, float); left = P[:, 1] > 0; s = np.where(left, X1 - P[:, 0], P[:, 0] - X0); return np.stack([(PAD + s * D) / SIZE, (np.where(left, ROW_L, ROW_R) + (P[:, 2] - Z0) * D) / SIZE], -1)


def patch_uv(kind, P):
    p = PATCHES[kind]; P = np.asarray(P, float); dp = p.get("dp", DP)
    if "y" in p: r = p["rects"][""]; return np.stack([(r[0] + (-P[:, 1] - p["y"][0]) * dp) / SIZE, (r[1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)        # s runs to the right as seen from behind
    left = P[:, 1] > 0; s = np.where(left, p["x"][1] - P[:, 0], P[:, 0] - p["x"][0]) * dp; r = np.where(left[:, None], p["rects"]["L"][:2], p["rects"]["R"][:2]); return np.stack([(r[:, 0] + s) / SIZE, (r[:, 1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)


# ---------------------------------------------------------------- drawing
class Tile:
    """A piece of sheet: colour, how much of it is vinyl, and the way from the car's metres to its pixels."""
    def __init__(self, w, h, sx, sz): self.c = np.ones((h, w, 3), np.float32) * np.array(NAVY, np.float32); self.a = np.zeros((h, w), np.float32); self.sx, self.sz, self.w, self.h = sx, sz, w, h
    def at(self, q): q = np.asarray(q, float); return np.stack([self.sx(q[..., 0]), self.sz(q[..., 1])], -1)
    def ink(self, segs, rgb, ss=4):
        cov = T.fill(segs, self.h, self.w, ss); new = np.maximum(self.a, cov); k = np.where(new > 0, cov / np.maximum(new, 1e-6), 0); k = np.where(self.a < .01, (cov > 0) * 1.0, k); self.c[:] = self.c * (1 - k[..., None]) + np.array(rgb, np.float32) * k[..., None]; self.a[:] = new          # colour runs full to the cut edge, so the rim never turns grey
    def poly(self, q, rgb): self.ink(T.poly_segs(self.at(q)), rgb)


def band(t, x0, x1):
    """Navy sweep with a light blue pinstripe over it."""
    x = np.linspace(x0, x1, 160); hi, lo = curve(TOP_EDGE, x), curve(LOW_EDGE, np.clip(x, -.95, 2.5)); n = np.sqrt(1 + np.gradient(hi, x) ** 2)
    for a, b, rgb in ((lo, hi, NAVY), (hi + .014 * n, hi + .027 * n, ICE)): t.poly(np.concatenate([np.stack([x, a], 1), np.stack([x, b], 1)[::-1]]), rgb)


def line_(text, cap, track=.0, slant=0.0):
    gl, w = T.glyphs(text, 0.0, track); out = []
    for g in gl: s = g["segs"] * cap; s[..., 0] += s[..., 1] * slant; out.append(dict(segs=s, x0=g["x0"] * cap, x1=g["x1"] * cap))
    return out, w * cap


def across(text, width, cap, seam, left, slant, gap):
    """A line `width` px wide from `left`, opened up where the shut line crosses it, so no letter is cut. Returns segments."""
    gl, _ = T.glyphs(text, 0.0, .03); x0, x1 = np.array([g["x0"] for g in gl]), np.array([g["x1"] for g in gl]); best = None
    for k in range(len(gl) - 1):
        u, shift = width / x1[-1], 0.0
        for _ in range(6): shift = max(0.0, gap - (x0[k + 1] - x1[k]) * u); u = (width - shift) / x1[-1]
        m = left + (x1[k] * u + x0[k + 1] * u + shift) / 2; err = abs(m - seam)
        if best is None or err < best[0]: best = (err, k, u, shift, m)
    err, k, u, shift, m = best; move = seam - m; print(f"  livery {text}: opened after letter {k + 1}, moved {move / D * 1000:.0f} mm, letters {u / cap:.2f} wide", flush=True); out = []
    for i, g in enumerate(gl): s = g["segs"] * np.array([u, cap]); s[..., 0] += (s[..., 1] - cap / 2) * slant + left + move + (shift if i > k else 0); out.append(s)
    return np.concatenate(out)


def outline(w, h):
    half = [(0, 1), (.2, .9), (.45, .82), (.7, .785), (.95, .775), (.985, .5), (.95, .2), (.86, -.1), (.7, -.4), (.47, -.67), (.23, -.87), (0, -1)]; return np.array(half + [(-x, y) for x, y in half[-2:0:-1]]) * (w / 2, h / 2)


def shield(t, cx, cz, tall, px, flip=1):
    """The GPD patch: navy field, gold edge, letters, arched bridge, three waves. px = pixels per metre, flip = -1 where the sheet runs against x."""
    c = np.array([cx, cz]); h, w = tall, tall * .915; put = lambda q, rgb: t.poly(np.asarray(q) * (flip, 1) + c, rgb)
    def strip(p, wide, rgb): p = np.asarray(p, float); d = np.gradient(p, axis=0); d /= np.linalg.norm(d, axis=1, keepdims=True); n = np.stack([-d[:, 1], d[:, 0]], 1) * wide / 2; put(np.concatenate([p + n, (p - n)[::-1]]), rgb)
    put(outline(w * 1.05, h * 1.045), WHITE); put(outline(w, h), NAVY); put(outline(w * .955, h * .96), GOLD); put(outline(w * .84, h * .855), NAVY); w, h = w * .80, h * .82; X, Y = (lambda u: u * w / 2), (lambda v: v * h / 2 - tall * .01); k = .05 * w
    gl, wd = T.glyphs("GPD", 0.0, .06); cap = min(h * .165, w * .62 / wd)
    for g in gl: q = g["segs"] * cap + np.array([-wd * cap / 2, Y(.40)]); t.ink(np.stack([t.sx(q[..., 0] * flip + cx), t.sz(q[..., 1] + cz)], -1), GOLD)
    u = np.linspace(-.84, .84, 25); strip(np.stack([X(u), Y(.14 - .07 * (np.abs(u) / .84) ** 2)], 1), k * 1.15, GOLD); strip(np.stack([X(u * .95), Y(.255 - .07 * np.abs(u / .84) ** 2)], 1), k * .5, GOLD)
    a = np.linspace(math.pi * .98, math.pi * .02, 25); strip(np.stack([X(.56 * np.cos(a)), Y(-.2 + .3 * np.sin(a))], 1), k * 1.1, GOLD)
    for s in (-.62, .62): strip([(X(s), Y(.12)), (X(s), Y(-.2))], k * 1.3, GOLD)
    for v, uu, per in ((-.34, .6, 2.5), (-.5, .46, 2.0), (-.66, .29, 1.5)): u = np.linspace(-uu, uu, 41); strip(np.stack([X(u), Y(v + .035 * np.sin((u / uu + 1) * math.pi * per))], 1), k, WHITE)


def paint_art():
    """Colour (S, S, 3) and alpha (S, S)."""
    art = np.ones((SIZE, SIZE, 3), np.float32) * np.array(NAVY, np.float32); alpha = np.zeros((SIZE, SIZE), np.float32)
    for side, row in (("R", ROW_R), ("L", ROW_L)):
        f = 1 if side == "R" else -1; t = Tile(SIZE, H, (lambda x: (x - X0) * D + PAD) if f > 0 else (lambda x: (X1 - x) * D + PAD), lambda z: (z - Z0) * D); band(t, X0 - .05, X1 + .05); words = lambda segs, x, z, rgb: t.ink(segs + np.array([x, t.sz(z)]), rgb)
        z, cap, sl = .640, .182, .16; a, b = sorted((t.sx(1.905), t.sx(.470))); seam = t.sx(float(np.interp(z + cap / 2, *np.array(SEAM).T))); words(across("POLICE", b - a, cap * D, seam, a, sl, .050 * D), 0, z, NAVY)
        gl, w = line_("GREENVILLE", .046 * D, .16, sl); a, b = sorted((t.sx(1.885), t.sx(1.330))); words(np.concatenate([g["segs"] for g in gl]), a + (b - a - w) / 2, .846, NAVY)
        shield(t, 2.130, .700, .330, D, f); art[row:row + H], alpha[row:row + H] = t.c, t.a
    p = PATCHES["quarter"]
    for side, (rx, ry, rw, rh) in p["rects"].items():
        f = 1 if side == "R" else -1; t = Tile(rw, rh, (lambda x: (x - p["x"][0]) * DP) if f > 0 else (lambda x: (p["x"][1] - x) * DP), lambda z: (z - p["z"][0]) * DP); band(t, *p["x"])
        q = PATCHES["strip"]; qx, qy, qw, qh = q["rects"][side]; u = Tile(qw, qh, (lambda x: (x - q["x"][0]) * DP) if f > 0 else (lambda x: (q["x"][1] - x) * DP), lambda z: (z - q["z"][0]) * DP); band(u, *q["x"]); art[qy:qy + qh, qx:qx + qw], alpha[qy:qy + qh, qx:qx + qw] = u.c, u.a
        for text, cap, z, x in (("911", .062, .772, -.705), ("EMERGENCY", .020, .846, -.690)): gl, w = line_(text, cap * DP, .06, .16); t.ink(np.concatenate([g["segs"] for g in gl]) + np.array([t.sx(x) - w / 2, t.sz(z)]), NAVY)
        art[ry:ry + rh, rx:rx + rw], alpha[ry:ry + rh, rx:rx + rw] = t.c, t.a
    p = PATCHES["trunk"]; rx, ry, rw, rh = p["rects"][""]; dp = p["dp"]; t = Tile(rw, rh, lambda s: (s - p["y"][0]) * dp, lambda z: (z - p["z"][0]) * dp); gl, w = line_("POLICE", .086 * dp, .10, .16); t.ink(np.concatenate([g["segs"] for g in gl]) + np.array([(rw - w - .16 * .086 * dp) / 2, t.sz(.812)]), NAVY); art[ry:ry + rh, rx:rx + rw], alpha[ry:ry + rh, rx:rx + rw] = t.c, t.a
    return art, alpha
