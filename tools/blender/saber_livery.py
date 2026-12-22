"""Carolina State Highway Patrol (CSHP) livery for the Danton Saber: silver door on a black coupe, printed into one 1024 image.

Same look as the Danton Mesa (mesa_livery.py, imported, never changed): silver door slab with a navy and black edge, STATE TROOPER in white
outlined black, a navy rule, CAROLINA STATE HIGHWAY PATROL, and our own CSHP shield. Small silver marks on fender, quarter and rear bumper.
Shared by the door slab (Livery_cshp) and the cut windows (Livery_cshp_Fender / _Quarter / _Rear). Every side has its own artwork, nothing is mirrored.
Model frame, metres. A side sheet is drawn the way a person standing beside the car reads it.
"""
import math
import numpy as np
import mesa_livery as ML
import vehicle_livery as LIV
import vehicle_textures as T
from vehicle_livery import ink

SIZE, PAD = 1024, 4
X0, X1, Z0, Z1 = .600, 2.010, .280, 1.040                                     # the door below the glass
D = 560.0; H = int(math.ceil((Z1 - Z0) * D)); ROW_R, ROW_L = 4, 4 + H + 6; TOP = ROW_L + H + 6; DP = 600.0
SILVER, BLACK, NAVY, WHITE = ML.SILVER, ML.BLACK, ML.NAVY, ML.WHITE
PATCHES = {                                                                   # window on the car and its place on the sheet
    "fender": dict(x=(2.32, 2.98), z=(.808, .858), rects={"R": (4, TOP, 400, 32), "L": (410, TOP, 400, 32)}),
    "quarter": dict(x=(-.70, -.15), z=(.860, .960), rects={"R": (4, TOP + 38, 332, 62), "L": (342, TOP + 38, 332, 62)}),
    "bumper": dict(y=(-.40, .40), z=(.690, .760), rects={"": (4, TOP + 106, 482, 44)})}
assert TOP + 106 + 44 <= SIZE and 400 * 2 + 10 <= SIZE and (X1 - X0) * D + 2 * PAD <= SIZE
for p in PATCHES.values():
    for r in p["rects"].values(): assert r[0] + r[2] <= SIZE and r[1] + r[3] <= SIZE, (r, SIZE)


def slab_uv(P):
    P = np.asarray(P, float); left = P[:, 1] > 0; s = np.where(left, X1 - P[:, 0], P[:, 0] - X0); return np.stack([(PAD + s * D) / SIZE, (np.where(left, ROW_L, ROW_R) + (P[:, 2] - Z0) * D) / SIZE], -1)


def patch_uv(kind, P):
    p = PATCHES[kind]; P = np.asarray(P, float); dp = p.get("dp", DP)
    if "y" in p: r = p["rects"][""]; return np.stack([(r[0] + (-P[:, 1] - p["y"][0]) * dp) / SIZE, (r[1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)        # s runs to the right as seen from behind
    left = P[:, 1] > 0; s = np.where(left, p["x"][1] - P[:, 0], P[:, 0] - p["x"][0]) * dp; r = np.where(left[:, None], p["rects"]["L"][:2], p["rects"]["R"][:2]); return np.stack([(r[:, 0] + s) / SIZE, (r[:, 1] + (P[:, 2] - p["z"][0]) * dp) / SIZE], -1)


def fit(text, left, width, cap, track=.02):
    """One line of letters, exactly `width` px wide from `left`, `cap` px tall. Returns segments."""
    gl, _ = T.glyphs(text, 0.0, track); u = width / gl[-1]["x1"]; return np.concatenate([g["segs"] * np.array([u, cap]) + np.array([left, 0]) for g in gl])


def paint_art(slab_mask):
    """Colour (S, S, 3) and alpha (S, S). slab_mask: texels covered by the door slab."""
    art = np.ones((SIZE, SIZE, 3), np.float32) * np.array(SILVER, np.float32); alpha = np.zeros((SIZE, SIZE), np.float32)
    for side, row in (("R", ROW_R), ("L", ROW_L)):
        sub, m = art[row:row + H], slab_mask[row:row + H]; shape = ML.sheet_shape(m); fine = lambda q: q.reshape(H, 3, SIZE, 3).mean((1, 3)).astype(np.float32); alpha[row:row + H] = fine(shape); zt = lambda z: (z - Z0) * D; sx = (lambda x: (x - X0) * D + PAD) if side == "R" else (lambda x: (X1 - x) * D + PAD)
        for a, b, rgb in ((.014, .032, NAVY), (.038, .043, BLACK)): ink(sub, fine(LIV.erode_disk(shape, a * D * 3) & ~LIV.erode_disk(shape, b * D * 3)), rgb)
        ends = sorted((sx(1.90), sx(.86))); w = ends[1] - ends[0]
        z1, cap = .525, .135; LIV.outlined_text(sub, fit("STATE TROOPER", ends[0], w, cap * D) + np.array([0, zt(z1)]), WHITE, BLACK, .0060 * D)
        ink(sub, T.fill(T.poly_segs(np.array([(ends[0], zt(.494)), (ends[1], zt(.494)), (ends[1], zt(.505)), (ends[0], zt(.505))])), *sub.shape[:2], 3), NAVY)
        s2 = sorted((sx(1.85), sx(.92))); ink(sub, T.fill(fit("CAROLINA STATE HIGHWAY PATROL", s2[0], s2[1] - s2[0], .040 * D, .06) + np.array([0, zt(.430)]), *sub.shape[:2], 4), NAVY)
        ML.shield(sub, None, sx(1.700), zt(.812), .300 * D)
    for kind, p in PATCHES.items():
        dp = p.get("dp", DP)
        for side, (rx, ry, rw, rh) in p["rects"].items():
            tile = np.ones((rh, rw, 3), np.float32) * np.array((.74, .75, .77), np.float32)
            text, cap, trk = {"fender": ("HIGHWAY PATROL", .040, .10), "quarter": ("CSHP", .080, .08), "bumper": ("STATE TROOPER", .050, .16)}[kind]; gl, w = T.glyphs(text, 0.0, trk); cap = min(cap * dp, rw * .97 / w); segs = np.concatenate([g["segs"] * cap + np.array([(rw - w * cap) / 2, (rh - cap) / 2]) for g in gl]); a = T.fill(segs, rh, rw, 4)
            art[ry:ry + rh, rx:rx + rw] = tile; alpha[ry:ry + rh, rx:rx + rw] = a
    return art, alpha
