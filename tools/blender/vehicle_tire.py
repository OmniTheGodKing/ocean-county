"""Pursuit tire for the vehicle models: modelled tread (4 circumferential grooves, angled shoulder slots, rounded shoulder, bulging
sidewall) plus the maps that finish it: raised invented-brand sidewall lettering, sipes, ribs, rubber grain.

  profile()                          ring list shared by the geometry and the textures, so both line up
  build_tire(bm, uv, material)       adds the rubber to a bmesh (wheel axis = y, outer face +y), UVs written to the layer `uv`
  tire_maps()                        {"color", "normal", "mr"} float arrays, 1024 square

The rubber is wrapped three times round the wheel, each third using the whole image (so 3x the pixels on the tread, and the
sidewall lettering repeats three times like a real tire). Every vertex that touches a third boundary is doubled for UVs only.
"""
import math
import numpy as np
import vehicle_textures as T

R = .3635                         # tread radius, m
NSEG, REPEAT = 84, 3              # segments round the wheel, wraps of the image
PER = NSEG // REPEAT              # 28, even: the slot pattern is continuous across wraps
BRAND, SIZE_TXT = "HALVORA", "245/50R18 100W"


def rc(y): return R - y * y / 1.8


def profile():
    """Rings from the inner bead over the tread to the outer bead: dicts y (axial, + is outward), r, dip (slot depth), shift (slot slant, in segments)."""
    out = [(0, rc(0), 0, 0), (.027, rc(.027), 0, 0), (.031, rc(.031) - .0085, 0, 0), (.035, rc(.035), 0, 0), (.060, rc(.060), 0, 0), (.064, rc(.064) - .0085, 0, 0), (.068, rc(.068), 0, 0),
           (.088, rc(.088), .0045, 0), (.1035, .3515, .0045, .45), (.1115, .3380, .0035, .9), (.1175, .3180, .0020, 1.35), (.1190, .3000, 0, 0), (.1160, .2750, 0, 0), (.1080, .2500, 0, 0), (.0985, .2330, 0, 0)]
    keep = (1, 2, 3, 4, 5, 6, 7, 9, 11, 13, 14)               # the inner half is mostly hidden: fewer rings
    inner = [(-y, r, d, -s) for y, r, d, s in (out[i] for i in keep)]
    rings = [dict(y=y, r=r, dip=d, shift=s) for y, r, d, s in inner[::-1] + out]
    L = 0.0
    for k, p in enumerate(rings):
        if k: L += math.hypot(p["y"] - rings[k - 1]["y"], p["r"] - rings[k - 1]["r"])
        p["s"] = L
    for p in rings: p["v"] = p["s"] / L
    return rings, L


def build_tire(b, uv, material=0):
    """Add the rubber. Returns the triangle count."""
    rings, L = profile(); V = []
    for k, p in enumerate(rings):
        row = []
        for i in range(NSEG):
            th = (i + p["shift"]) * 2 * math.pi / NSEG; r = p["r"] - (p["dip"] if i % 2 == 0 else 0)
            row.append(b.verts.new((r * math.cos(th), p["y"], r * math.sin(th))))
        V.append(row)
    faces = []
    for k in range(len(rings) - 1):
        for i in range(NSEG):
            j = (i + 1) % NSEG; q = (V[k][i], V[k][j], V[k + 1][j], V[k + 1][i]); f = b.faces.new(q); f.material_index = material; f.smooth = True
            a, c = i % PER, i % PER + 1
            for l, (du, kk) in zip(f.loops, ((a, k), (c, k), (c, k + 1), (a, k + 1))): l[uv].uv = (du / PER, rings[kk]["v"])
            faces.append(f)
    out = 0.0                                                    # vote over every face: do the normals point away from the axle? (the old single-face test sat on a groove wall)
    for f in faces:
        f.normal_update(); c = np.array(f.calc_center_median()); out += float(np.array(f.normal) @ np.array([c[0], 0, c[2]]) / max(np.hypot(c[0], c[2]), 1e-6))
    if out < 0:
        for f in faces: f.normal_flip()
    return len(faces) * 2


def tire_maps(S=1024, seed=7):
    rings, L = profile(); vk = np.array([p["v"] for p in rings]); yk = np.array([p["y"] for p in rings]); rk = np.array([p["r"] for p in rings])
    vr = (np.arange(S) + .5) / S; Y = np.interp(vr, vk, yk)[:, None] * np.ones((1, S)); Rr = np.interp(vr, vk, rk)[:, None] * np.ones((1, S)); aY = np.abs(Y)
    U = (np.arange(S) + .5) / S * np.ones((S, 1)); col = np.arange(S)[None, :] * np.ones((S, 1))
    n1, n2, n3 = (T.fnoise(S, S, b, seed + i) for i, b in enumerate((2.2, 1.0, 0.0)))
    streak = np.repeat(T.fnoise(S, 8, 1.6, seed + 9)[:, :1], S, 1)                       # wear streaks run round the tire
    side = Rr < .335; tread = aY < .092; groove = (np.abs(aY - .031) < .0045) | (np.abs(aY - .064) < .0045)
    # slots at the vertices with an even index = u multiples of 2/PER, drawn where the shoulder blocks are
    t_ = U * PER / 2; d_slot = np.abs(t_ - np.round(t_)) * (2 * S / PER)       # px to the nearest slot centre
    shoulder = (aY > .068) & (Rr > .30) & (aY < .1195)
    slot = np.exp(-(d_slot / 8.0) ** 2) * shoulder
    # ---- height (mm)
    H = n3 * .05 + n2 * .06 + n1 * .05
    H -= slot * .7 * (aY > .07)
    def sipes(y0, y1, per, slope, w=2.2, depth=.5):          # slanted slits across one rib
        phase = (U * per + slope * Y / .754 * per) % 1; d = np.minimum(phase, 1 - phase) * (S / per)
        return np.exp(-(d / w) ** 2) * ((aY > y0) & (aY < y1))
    sp = np.maximum.reduce([sipes(0, .0245, 28, .62), sipes(.0375, .0575, 28, -.62), sipes(.0705, .0868, 28, .62) * 0])
    H -= sp * .55
    # sidewall relief: rim protector, thin ribs, tick ring near the shoulder
    def ring_(r0, r1, h): return h * T.smooth(Rr, r0 - .0006, r0 + .0006) * (1 - T.smooth(Rr, r1 - .0006, r1 + .0006)) * side
    H += ring_(.2345, .2385, .5) + ring_(.2425, .2445, .4) + ring_(.2475, .2490, .3) + ring_(.2535, .2545, .25)
    tick = (((U * 180) % 1) < .5) * ring_(.3195, .3345, .35); H += tick
    txt = np.zeros((S, S), np.float32)
    def polar(segs, rref, th0):                               # flat text (x = metres round the tire, y = metres out from the axle) bent onto the tire
        s = T.subdivide(segs, .0008); th = s[..., 0] / rref + th0; r = s[..., 1]
        o = rings[10:]; rv = np.array([p["r"] for p in o]); vv = np.array([p["v"] for p in o])
        px = th / (2 * math.pi / REPEAT) * S; py = np.interp(r, rv[::-1], vv[::-1]) * S
        return T.fill(np.stack([px, py], -1).reshape(-1, 2, 2), S, S, 3)
    def line(text, h, x, r0, bold, tr=0.0, rref=.28):
        segs, w, _ = T.text_segs(text, h, x, r0, bold=bold, tracking=tr); return polar(segs, rref, 0.0), w
    arc = lambda deg: math.radians(deg) * .28                  # metres at the lettering radius
    t1, w1 = line(BRAND + "  PURSUIT", .0235, arc(6), .2735, 0.0, .02)
    t2, w2 = line(SIZE_TXT, .0108, arc(6), .2585, 0.0, .06)
    t3, _ = line("TUBELESS RADIAL", .0075, arc(62), .2585, 0.0, .05)
    t4, _ = line("TREADWEAR 480  TRACTION AA  TEMPERATURE A", .0062, arc(6), .2465, 0.0, .03)
    t5, _ = line("M+S", .0100, arc(76), .2735, 0.0)
    txt = np.maximum.reduce([t1, t2, t3, t4, t5]); txt = T.blur(txt, .8)
    H += txt * .65
    # ---- colour (sRGB)
    dusty = np.array([1.0, .985, .955])
    base = .205 + .018 * n2 + .010 * n3                                          # dusty dark grey sidewall
    face = .295 + .030 * n2 + .028 * streak * .6 + .012 * n3                      # worn lighter tread face
    c = np.where(tread, face, base)
    c = np.where(~tread & ~side, .290 + .02 * n2 + .01 * n3, c)                  # shoulder
    c = c + .045 * T.smooth(Rr, .275, .235) * (side) * (.5 + .5 * T.smooth(n1, -.5, 1)) + .020 * (n1 > 1.2) * side       # brake and road dust round the bead
    c = c * (1 - .42 * groove * tread) * (1 - .38 * slot) * (1 - .30 * sp) + txt * .055 + ring_(.2345, .2385, 1) * .02
    c = c * (1 - .10 * T.smooth(n1, 1.2, 2.5))
    color = np.clip(c[..., None] * dusty * .75, 0, 1).astype(np.float32)
    rough = np.clip(np.where(tread, .84 + .03 * n2 + .02 * n3, .93 + .02 * n2) - .03 * txt, .8, .97)
    mr = np.stack([np.ones((S, S)), rough, np.zeros((S, S))], -1).astype(np.float32)
    mm_u = (Rr * 2 * math.pi / REPEAT / S * 1000)[..., :1].copy(); mm_v = L * 1000 / S
    normal = T.normal_map(H.astype(np.float32), mm_u[:, :1], mm_v)
    return {"color": color, "normal": normal, "mr": mr}
