"""Danton Striker patrol sedan.

The body is one smooth surface (a distance-like field: lower body + cabin, blended wide at the C-pillar). One
structured quad grid runs from the sill over the shoulder, side glass and roof to the centre line, with rings
round the wheel arches and one patch each for nose and tail. Every vertex sits on the surface and takes its
normal from it, so highlights stay clean. Half body plus Mirror.

  blender -b --factory-startup --python tools/blender/danton_striker.py -- <out folder> [view ...] [--dark]

x = forward from the rear axle, y = left, z = up. Meters. Parts and wheels reuse patrol_suv / forge_vanguard helpers.
"""
import bmesh, bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import patrol_suv as S
import forge_vanguard as V
from patrol_suv import curve, smax

COLL, WB, TIRE_R, TRACK = "DantonStriker", 3.053, .3635, 1.625
ARCH_X, ARCH_Z = .432, .398                    # wheel opening half width, and height above the hub
SILL = .160

def step(v, a, b):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def smin(a, b, k): return -smax(-a, -b, k)

def mono(xs, ys):
    """Monotone cubic through points: passes through every one, never overshoots."""
    x, y = np.array(xs, float), np.array(ys, float); h = np.diff(x); d = np.diff(y) / h
    m = np.concatenate([[d[0]], np.where(d[1:] * d[:-1] > 0, 2 * d[1:] * d[:-1] / np.where(d[1:] + d[:-1] == 0, 1, d[1:] + d[:-1]), 0), [d[-1]]])
    def f(q):
        q = np.asarray(q, float); i = np.clip(np.searchsorted(x, q) - 1, 0, len(h) - 1); t = (q - x[i]) / h[i]
        return (1 + 2 * t) * (1 - t) ** 2 * y[i] + t * (1 - t) ** 2 * h[i] * m[i] + t * t * (3 - 2 * t) * y[i + 1] + t * t * (t - 1) * h[i] * m[i + 1]
    return f

# ---------------------------------------------------------------- outlines, measured off refs/charger side, front and rear
DECK = curve([(-1.25, 1.07), (-1.02, 1.103), (-.90, 1.120), (-.70, 1.132), (-.40, 1.138), (.2, 1.13), (1.2, 1.08), (2.3, 1.062), (2.7, 1.050),
              (3.045, 1.014), (3.37, .950), (3.60, .893), (3.75, .845), (3.85, .805), (4.0, .735)], .05)
EDGE = curve([(-1.25, 1.03), (-.90, 1.062), (-.40, 1.088), (.20, 1.092), (.48, 1.072), (1.13, 1.036), (1.60, 1.010), (2.0, .997), (2.35, .996),
              (2.70, .985), (3.05, .945), (3.37, .872), (3.60, .800), (3.90, .700)], .06)     # height of the lower body at y = .82
ROOF = curve([(-.9, .90), (-.42, 1.136), (-.14, 1.246), (.12, 1.337), (.445, 1.428), (.64, 1.460), (.85, 1.476), (1.05, 1.480), (1.42, 1.474), (1.65, 1.452),
              (1.86, 1.392), (2.10, 1.283), (2.395, 1.147), (2.66, 1.028), (3.1, .83)], .05)
BOW = curve([(-.9, .055), (0, .045), (1.0, .036), (1.7, .042), (2.1, .062), (2.6, .080), (3.1, .09)], .12)          # drop of roof and glass at y = .6
FRONT = curve([(.08, 3.74), (.16, 3.86), (.215, 3.940), (.27, 3.934), (.34, 3.905), (.44, 3.912), (.55, 3.930), (.62, 3.924), (.70, 3.905), (.78, 3.880), (.95, 3.79)], .022)
REAR = curve([(.05, -.80), (.20, -.95), (.28, -1.035), (.36, -1.080), (.48, -1.095), (.62, -1.093), (.69, -1.078), (.75, -1.030), (.81, -.998), (.90, -.985), (.99, -.988),
              (1.06, -1.005), (1.12, -1.02), (1.3, -1.05)], .028)
REARC = curve([(.05, -.80), (.20, -.95), (.28, -1.035), (.36, -1.080), (.48, -1.095), (.60, -1.092), (.70, -1.068), (.78, -1.036), (.88, -1.014), (1.0, -1.006), (1.12, -1.012), (1.3, -1.03)], .03)
SIDE = curve([(.05, .815), (.16, .868), (.22, .889), (.28, .900), (.40, .920), (.50, .929), (.60, .930), (.70, .926), (.80, .916), (.90, .898), (.98, .872), (1.06, .826), (1.2, .70)], .03)
PLAN = curve([(-1.3, -.15), (-1.0, -.075), (-.75, -.034), (-.4, -.005), (0, 0), (3.05, 0), (3.3, -.008), (3.6, -.042), (3.9, -.11), (4.2, -.2)], .07)
CABP = curve([(-1.0, -.24), (-.4, -.125), (0, -.066), (.5, -.020), (1.1, 0), (1.9, 0), (2.4, -.012), (3, -.05)], .12)
UPPER = curve([(-.5, .95), (.4, .965), (1.0, .955), (1.6, .922), (2.0, .885), (2.2, .862), (2.6, .84)], .06)        # top edge of the door pressing
DOME = curve([(2.3, .56), (2.7, .53), (3.2, .42), (3.6, .33), (3.9, .28)], .08)            # crease on the hood, distance from the middle

def nose(y, z): return FRONT(z) - (.50 + .10 * step(z, .45, .75)) * y ** 3.3

def tail(y, z):
    """The lamp band is hollow across the trunk and fills out toward the corners."""
    w = step(y, .50, .78); return REAR(z) * (1 - w) + REARC(z) * w + .40 * y ** 4

def arch_d(x, z):
    """Distance outside the nearest wheel opening."""
    q = [np.sqrt(((x - c) / ARCH_X) ** 2 + (np.maximum(z - TIRE_R, 0) / ARCH_Z) ** 2) for c in (0, WB)]
    return (np.minimum(*q) - 1) * .415

def cabin(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    h = z - 1.0
    cab = y - (.800 + CABP(x) - .30 * np.maximum(h, -.06) - .31 * np.maximum(h, 0) ** 2)
    return smax(cab, (z - (ROOF(x) - BOW(x) * (y / .6) ** 2)) * .90, .075)

def field(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    e = EDGE(x)
    zz = z - (e - 1.01) * step(z, .62, 1.0)                                                # shoulder follows the beltline
    d = arch_d(x, z)
    flare = .019 * (1 - step(d, .020, .095)) * step(z, .12, .35)
    haunch = .016 * np.exp(-((x + .12) / .55) ** 2) * np.exp(-((z - .93) / .13) ** 2)
    k = .18
    press = -smax(smax(-(UPPER(x) - z), -(z - .375), k), -(2.275 - x), k)                  # inside the door pressing: > 0
    press = .034 * step(press, -.030, .060) * step(x, .25, 1.9) * (.72 + .28 * step(z, .35, .85))
    side = y - (SIDE(zz) + PLAN(x) + flare + haunch - press)
    r = y / .82
    top = e + (DECK(x) - e) * (1 - r * r)
    hood = step(x, 2.2, 2.5) * (1 - step(x, 3.55, 3.85))
    top = top + .013 * hood * (1 - step(y, DOME(x) - .015, DOME(x) + .060))
    low = smax(side, (z - top) * .95, .075 + .045 * step(x, 2.3, 3.0) + .05 * (1 - step(x, -.3, .3)))
    low = smax(low, x - nose(y, z), .085 + .055 * (1 - step(z, .66, .80)))
    low = smax(low, tail(y, z) - x, .035 + .125 * (1 - step(z, .84, 1.06)))
    cab = cabin(p)
    cab = smax(cab, .88 - z, .05)                # the cabin stops inside the lower body
    wide = (1 - step(x, -.24, .22)) * step(y, .50, .72)
    return smin(low, cab, .022 + .24 * wide)

S.field = field
V.field = field                  # land() and surf_*() follow this body
land = V.land

# ---------------------------------------------------------------- grid layout
# key columns: x at the sill, mid door, belt, window top line, roof edge, centre line; then how many quads to the next key
KEYS = [(-.860, -.925, -.880, -.925, -.955, -.998, 7),        # tail corner
        (-.545, -.545, -.470, -.440, -.400, -.425, 10),       # arch block, foot of the rear glass
        (.150, .160, .208, .214, .190, .170, 1),              # rear end of the side windows
        (.190, .200, .246, .254, .230, .220, 2),
        (.330, .335, .350, .365, .400, .485, 3),              # top of the rear glass
        (.545, .545, .555, .560, .590, .640, 9),              # arch block
        (1.085, 1.095, 1.094, 1.057, 1.050, 1.060, 2),        # B-pillar
        (1.195, 1.215, 1.197, 1.120, 1.120, 1.130, 1),
        (1.260, 1.285, 1.262, 1.180, 1.180, 1.190, 9),
        (1.760, 1.790, 1.790, 1.640, 1.760, 1.850, 12),       # top of the windshield
        (2.320, 2.350, 2.335, 2.318, 2.395, 2.610, 1),        # tip of the side glass, foot of the windshield
        (2.365, 2.412, 2.385, 2.385, 2.455, 2.690, 2),        # hood edge
        (2.500, 2.500, 2.520, 2.530, 2.580, 2.800, 15),       # arch block
        (3.600, 3.605, 3.470, 3.520, 3.580, 3.710, 3),
        (3.700, 3.712, 3.610, 3.670, 3.720, 3.866, 0)]        # nose corner
AT = np.concatenate([[0], np.cumsum([k[6] for k in KEYS])])[:-1]
NC = int(AT[-1]); I = np.arange(NC + 1)
XB, XM, XS_, XR, XE, XC = (mono(AT, [k[c] for k in KEYS])(I) for c in range(6))
A0, A1, B0, B1 = int(AT[1]), int(AT[5]), int(AT[12]), int(AT[13])
GR, GF = int(AT[2]), int(AT[10])               # side window ends
KSILL, KA, KS = 2, 14, 17                      # rows: sill top, arch block top, belt
KR, KE, KC = KS + 7, KS + 10, KS + 20          # window top line, roof edge, centre line
TOPLINE = curve([(-1.1, 1.085), (-.85, 1.094), (-.45, 1.130), (-.10, 1.185), (.10, 1.225), (.214, 1.246), (.30, 1.288), (.42, 1.330), (.60, 1.368), (.793, 1.392), (1.07, 1.405), (1.414, 1.400),
                 (1.632, 1.376), (1.78, 1.335), (1.88, 1.292), (2.036, 1.200), (2.19, 1.100), (2.32, 1.012), (2.40, .998), (2.7, 1.0), (3.05, .965), (3.4, .885), (3.67, .80)], .022)
BLOCKTOP = curve([(-1.0, .885), (-.5, .885), (.5, .890), (.8, .930), (1.1, .950), (1.6, .922), (2.0, .885), (2.2, .870), (2.5, .874), (3.0, .874), (3.22, .862), (3.45, .812), (3.7, .730)], .08)
SILLTOP = curve([(-1.1, .30), (-.5, .285), (.6, .272), (2.4, .254), (3.6, .250), (4, .25)], .05)

BOTTOM = curve([(-1.2, .255), (-.50, .245), (-.44, .165), (2.6, .160), (3.4, .175), (3.9, .195)], .03)

def lay_out():
    M = np.zeros((NC + 1, KC + 1, 3))
    belt = EDGE(XS_) - .006
    for i in range(NC + 1):
        zt, za, zs = SILLTOP(XM[i]), BLOCKTOP(XM[i]), belt[i]
        bot = float(BOTTOM(XB[i])); z = np.concatenate([np.linspace(bot, zt if zt > bot + .06 else bot + .06, KSILL + 1), np.linspace(max(zt, bot + .06), za, KA - KSILL + 1)[1:], np.linspace(za, zs, KS - KA + 1)[1:]])
        zm = .62; t = np.clip((z - bot) / (zm - bot), 0, 1); u = np.clip((z - zm) / (zs - zm), 0, 1)
        M[i, :KS + 1, 0] = np.where(z < zm, XB[i] + (XM[i] - XB[i]) * step(t, 0, 1), XM[i] + (XS_[i] - XM[i]) * step(u, 0, 1))
        M[i, :KS + 1, 1] = .90; M[i, :KS + 1, 2] = z
    M[1:NC, :KS] = land(M[1:NC, :KS], "y")
    for i, x in ((0, 1), (NC, -1)):            # corner columns: start on the diagonal, drop along the normal
        M[i, :KS, 1] = .845; M[i, :KS] = land(M[i, :KS], "xy")
    for a, b, c in ((0, 3, KS), (NC, B1, KS)):           # even steps round the corners
        d = 1 if b > a else -1
        for i in range(a + d, b, d): f = (i - a) / (b - a); M[i, :c] = land(M[a, :c] * (1 - f) + M[b, :c] * f, "xy")
    M[:, KS] = land(np.stack([XS_, np.where((XS_ > .2) & (XS_ < 2.34), .84, .845), belt], -1))
    for k in range(KA + 1, KS): M[:, k] = land(M[:, KA] + (M[:, KS] - M[:, KA]) * (k - KA) / (KS - KA))        # even steps over the shoulder
    M[:, KR] = land(np.stack([XR, np.interp(XR, [-1, -.4, .25, 1.1, 2.3, 2.5, 3.7], [.765, .755, .71, .625, .795, .80, .765]), TOPLINE(XR)], -1), None)
    M[GR:GF + 1, KR] = land(np.stack([XR, 0 * XR + .7, TOPLINE(XR)], -1)[GR:GF + 1], "y")       # exact window outline
    ey = np.interp(XE, [-1, -.4, .2, .6, 1.1, 1.76, 2.1, 2.40, 2.6, 3.72], [.665, .640, .605, .580, .572, .600, .69, .775, .765, .715])
    ez = np.where((XE > -.45) & (XE < 2.44), ROOF(XE) - BOW(XE) * (ey / .6) ** 2, EDGE(XE) + (DECK(XE) - EDGE(XE)) * (1 - (ey / .82) ** 2))
    M[:, KE] = land(np.stack([XE, ey, ez], -1))
    cz = np.where((XC > -.43) & (XC < 2.65), ROOF(XC), DECK(XC))
    M[:, KC] = land(np.stack([XC, 0 * XC, cz], -1), "z")
    g = np.array([0, .055, .13, .34, .56, .76, .90, 1])
    for k in range(KS + 1, KR): M[:, k] = M[:, KS] * (1 - g[k - KS]) + M[:, KR] * g[k - KS]
    M[:, KS + 1:KR] = land(M[:, KS + 1:KR])
    for k in range(KR + 1, KE):
        f = (k - KR) / (KE - KR); M[:, k] = M[:, KR] * (1 - f) + M[:, KE] * f
    M[:, KR + 1:KE] = land(M[:, KR + 1:KE])
    for i in range(NC + 1):                    # roof, glass, hood, deck: lines bunch up on the hood crease
        e = M[i, KE]; c = M[i, KC]; dm = np.clip((DOME(XE[i]) + .02) / e[1], .30, .80)
        ys = np.array([1, 1 - (1 - dm - .05) * .34, 1 - (1 - dm - .05) * .67, dm + .05, dm, dm - .05, (dm - .05) * .78, (dm - .05) * .55, (dm - .05) * .36, (dm - .05) * .18, 0])
        for k in range(KE + 1, KC):
            r = ys[k - KE]; M[i, k] = (c[0] + (e[0] - c[0]) * r ** 2, e[1] * r, c[2] + (e[2] - c[2]) * r ** 2)
    M[1:NC, KE + 1:KC] = land(M[1:NC, KE + 1:KC], "z")
    for i in (0, NC): M[i, KE + 1:KC] = land(M[i, KE + 1:KC])
    ends = {}
    for i in (0, NC):                          # nose and tail: blend the four borders, then drop on
        n, m = KS, KC - KS; P = np.zeros((n + 1, m + 1, 3)); P[:, 0] = M[i, :KS + 1]; P[n] = M[i, KS:]
        face = tail if i == 0 else nose
        yb = M[i, KS:, 1] / M[i, KS, 1] * M[i, 0, 1]
        bot = P[0, 0, 2]; P[0, 1:] = [(face(y, bot), y, bot) for y in yb[1:]]; P[0, 1:] = land(P[0, 1:], "x")
        side = P[:, 0, 2]; w = (side - bot) / (side[-1] - bot); zc = bot + (P[n, m, 2] - bot) * w
        P[1:n, m] = [(face(0, z), 0, z) for z in zc[1:n]]; P[1:n, m] = land(P[1:n, m], "x")
        for a in range(1, n):
            for b in range(1, m):
                u, v = a / n, b / m; wa = w[a]; s = 1 - P[n, b, 1] / P[n, 0, 1]; s = s * s * (3 - 2 * s)
                y = P[a, 0, 1] * (P[0, b, 1] / P[0, 0, 1] * (1 - wa) + P[n, b, 1] / P[n, 0, 1] * wa)
                z = P[a, 0, 2] * (1 - s) + P[a, m, 2] * s
                z += (1 - wa) * (P[0, b, 2] - P[0, 0, 2] * (1 - s) - P[0, m, 2] * s) + wa * (P[n, b, 2] - P[n, 0, 2] * (1 - s) - P[n, m, 2] * s)
                P[a, b] = (face(y, z), y, z)
        P[1:n, 1:m] = land(P[1:n, 1:m]); ends[i] = P
    return M, ends

def tag(i, k):
    if KS < k < KR and GR <= i < GF:
        if KS + 1 < k < KR - 1 and GR < i < GF - 1 and not AT[6] <= i < AT[8]: return "Glass"
        return "Gloss"
    if k >= KE:
        if AT[1] <= i < AT[4] : return "Glass" if k > KE and i > AT[1] else "Gloss"
        if AT[9] <= i < AT[10]: return "Glass" if k > KE and i > AT[9] else "Gloss"
        if AT[10] <= i < AT[11]: return "Trim"
    return "Paint"

def slope(p, f, e=.016):
    """Surface normals sampled about a third of a quad wide, so shading has no detail finer than the mesh."""
    n = np.stack([f(p + d) - f(p - d) for d in np.eye(3) * e], -1); return n / np.linalg.norm(n, axis=1)[:, None]

def relax(me, n, rounds=2):
    """Even the normals out between neighbours, but never across a real crease (over about 28 degrees)."""
    e = np.empty(len(me.edges) * 2, int); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2); mid = np.abs(np.array([v.co.y for v in me.vertices])) < 1e-5
    for _ in range(rounds):
        w = np.clip(((n[e[:, 0]] * n[e[:, 1]]).sum(1) - .88) / .08, 0, 1)[:, None]; a = n * 2.0
        np.add.at(a, e[:, 0], n[e[:, 1]] * w); np.add.at(a, e[:, 1], n[e[:, 0]] * w); a[mid, 1] = 0; n = a / np.linalg.norm(a, axis=1)[:, None]
    return n

def build_body():
    M, ends = lay_out(); bm = {}; cache = {}
    def quad(pts, t):
        b = bm.setdefault(t, bmesh.new()); vs = []
        for p in pts:
            p = (float(p[0]), 0.0 if abs(p[1]) < 1e-4 else float(p[1]), float(p[2])); key = (t,) + tuple(round(c, 5) for c in p)
            if key not in cache: cache[key] = b.verts.new(p)
            vs.append(cache[key])
        vs = list(dict.fromkeys(vs))
        if len(vs) > 2 and b.faces.get(vs) is None: b.faces.new(vs).smooth = True
    for i in range(NC):
        for k in range(KC):
            if k < KA and (A0 <= i < A1 or B0 <= i < B1): continue
            quad((M[i, k], M[i + 1, k], M[i + 1, k + 1], M[i, k + 1]), tag(i, k))
    for P in ends.values():
        for a in range(P.shape[0] - 1):
            for b in range(P.shape[1] - 1): quad((P[a, b], P[a + 1, b], P[a + 1, b + 1], P[a, b + 1]), "Paint")
    wells = []
    for a, b, cx in ((A0, A1, 0.), (B0, B1, WB)):       # rings round the wheel openings
        edge = np.array([M[a, k] for k in range(KA)] + [M[i, KA] for i in range(a, b + 1)] + [M[b, k] for k in range(KA - 1, -1, -1)]); m = len(edge)
        t = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(edge[:, [0, 2]], axis=0), axis=1))]); t /= t[-1]
        lo = math.asin((edge[-1, 2] - TIRE_R) / ARCH_Z); start = math.pi - math.asin((edge[0, 2] - TIRE_R) / ARCH_Z); an0 = np.unwrap(np.arctan2((edge[:, 2] - TIRE_R) / ARCH_Z, (edge[:, 0] - cx) / ARCH_X))
        an = .45 * (lo + (an0 - an0[-1]) * (start - lo) / (an0[0] - an0[-1])) + .55 * (start + (lo - start) * t)
        room = np.minimum(np.convolve(np.pad(arch_d(edge[:, 0], edge[:, 2]), 2, mode="edge"), np.ones(5) / 5, "valid"), arch_d(edge[:, 0], edge[:, 2])) * .80 / .095
        def loop(d):                           # constant distance outside the opening (less where the block is tight), straight down below the hub
            g = 1 + d * np.minimum(room, 1) / .415; c, q = np.cos(an), np.sin(an); below = q < 0
            return land(np.stack([cx + ARCH_X * g * np.where(below, np.sign(c), c), 0 * an + .93, TIRE_R + ARCH_Z * q * np.where(below, 1, g)], -1), "y")
        lip = loop(0); rings = [edge, land((edge + loop(.095)) / 2, "y"), loop(.095), loop(.057), loop(.020), lip]
        for r0, r1 in zip(rings, rings[1:]):
            for q in range(m - 1): quad((r0[q], r0[q + 1], r1[q + 1], r1[q]), "Paint")
        wells.append(lip)
    col = []
    for t, b in bm.items():
        b.normal_update(); fs = list(b.faces); N = S.grad(np.array([f.calc_center_median()[:] for f in fs]))
        bmesh.ops.reverse_faces(b, faces=[f for f, n in zip(fs, N) if f.normal.dot(Vector(n)) < 0])
        name = {"Paint": "Body", "Glass": "Glass", "Gloss": "Pillars_Black", "Trim": "Cowl"}[t]
        o = S.add(name, t, b); me = o.data; co = np.array([v.co[:] for v in me.vertices]); n = slope(co, cabin if t in ("Glass", "Gloss") else field); n[np.abs(co[:, 1]) < 1e-5, 1] = 0
        n = relax(me, n) if t == "Paint" else n; me.attributes.new("custom_normal", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", n.ravel()); V.finish(o, True, 0)
    b = bmesh.new()                            # arch return, then dark wheel wells
    for lip in wells:
        rows = [[b.verts.new((p[0] + (cx0 - p[0]) * g, p[1] - d, p[2] + (TIRE_R - p[2]) * g)) for p in lip] for cx0 in (0. if lip[:, 0].mean() < 1.5 else WB,) for d, g in ((.0005, 0), (.030, 0), (.034, -.05), (.40, -.05))]
        for u, v in zip(rows, rows[1:]):
            for q in range(len(lip) - 1): b.faces.new((u[q], u[q + 1], v[q + 1], v[q]))
        n = len(lip)
        for q in range(n // 2): 
            c = list(dict.fromkeys([rows[-1][q], rows[-1][q + 1], rows[-1][n - 2 - q], rows[-1][n - 1 - q]]))
            if len(c) > 2: b.faces.new(c)
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); seen = set()      # consistent inside each well, then facing the wheel
    for f0 in b.faces[:]:
        if f0 in seen: continue
        part, todo = {f0}, [f0]
        while todo:
            for e in todo.pop().edges:
                for f in e.link_faces:
                    if f not in part: part.add(f); todo.append(f)
        seen |= part; cx = 0 if f0.calc_center_median().x < 1.5 else WB
        if sum(f.calc_area() * (1 if f.normal.dot(Vector((cx, .9, TIRE_R)) - f.calc_center_median()) > 0 else -1) for f in part) < 0: bmesh.ops.reverse_faces(b, faces=list(part))
    V.finish(S.add("Wheel_Wells", "Trim", b, 35), True, 0)

def bake():
    """Mirror for real, with flipped normals: the modifier leaves stored normals unflipped. Used by renders and the exporter."""
    for o in [o for o in S.COL.objects if "custom_normal" in o.data.attributes]:
        me = o.data; n = len(me.vertices); co = np.empty(n * 3); no = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co); me.attributes["custom_normal"].data.foreach_get("vector", no)
        co, no = co.reshape(-1, 3), no.reshape(-1, 3); f = [tuple(p.vertices) for p in me.polygons]; twin = {i: (i if abs(co[i, 1]) < 1e-5 else i + n) for i in range(n)}
        new = bpy.data.meshes.new(me.name); new.from_pydata(np.concatenate([co, co * (1, -1, 1)]).tolist(), [], f + [tuple(twin[v] for v in reversed(q)) for q in f])
        new.attributes.new("custom_normal", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", np.concatenate([no, no * (1, -1, 1)]).astype(np.float32).ravel())
        b = bmesh.new(); b.from_mesh(new); bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS"); b.to_mesh(new); b.free()
        for m in me.materials: new.materials.append(m)
        new.polygons.foreach_set("use_smooth", [True] * len(new.polygons)); o.modifiers.clear(); o.data = new

def build_wheels():
    V.WB, V.TIRE_R, S.TRACK = WB, TIRE_R, TRACK; V.build_wheels()
    me = S.COL.objects["Wheel_FL"].data; me.transform(Matrix.Scale(TIRE_R / .378, 4))

def build_all():
    c = bpy.data.collections.get(COLL) or bpy.data.collections.new(COLL)
    if c.name not in bpy.context.scene.collection.children: bpy.context.scene.collection.children.link(c)
    for o in list(c.objects): bpy.data.objects.remove(o, do_unlink=True)
    S.COL = c
    S.MATS.update({"Paint": ((.88, .88, .88), 0, .20), "Glass": ((.010, .012, .015), 0, .08), "Gloss": ((.009, .009, .010), 0, .22)})
    build_body(); build_wheels()
    S.rbox("Underbody", "Trim", (4.2, 1.3, .05), (1.55, 0, .25), bevel=0)
    return V.report()

# ---------------------------------------------------------------- review renders
def studio(dark=False):
    sc = bpy.context.scene
    for o in [o for o in sc.collection.objects]: bpy.data.objects.remove(o, do_unlink=True)
    def mat(n, c, r):
        m = bpy.data.materials.new(n); m.use_nodes = True; b = next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = (*c, 1); b.inputs["Roughness"].default_value = r; return m
    b = bmesh.new(); bmesh.ops.create_grid(b, x_segments=1, y_segments=1, size=80); me = bpy.data.meshes.new("Ground"); b.to_mesh(me); b.free()
    me.materials.append(mat("Ground", (.23, .23, .235), .9)); sc.collection.objects.link(bpy.data.objects.new("Ground", me))
    def area(loc, to, sx, sy, e):
        l = bpy.data.lights.new("Area", "AREA"); l.shape = "RECTANGLE"; l.size, l.size_y, l.energy = sx, sy, e
        o = bpy.data.objects.new("Area", l); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = (Vector(to) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    area((1.4, 0, 6.5), (1.4, 0, 0), 9, 2.2, 190)                          # long softbox overhead, one each side
    for s in (1, -1): area((1.4, s * 8, 4.2), (1.4, 0, .5), 11, 1.6, 130)
    for x in (11, -8.5): area((x, 0, 3.6), (1.4, 0, .7), 6, 1.6, 90)
    w = sc.world or bpy.data.worlds.new("World"); sc.world = w; w.use_nodes = True
    bg = next(k for k in w.node_tree.nodes if k.type == "BACKGROUND"); bg.inputs[0].default_value = (.62, .64, .67, 1); bg.inputs[1].default_value = .45 if not dark else .30
    sc.render.engine = "CYCLES"; sc.cycles.samples = 40; sc.cycles.use_denoising = True
    try:                                        # GPU when there is one
        p = bpy.context.preferences.addons["cycles"].preferences
        for t in ("OPTIX", "CUDA", "HIP"):
            try: p.compute_device_type = t
            except TypeError: continue
            p.get_devices()
            if any(d.type == t for d in p.devices):
                for d in p.devices: d.use = d.type == t
                sc.cycles.device = "GPU"; break
    except Exception as e: print("CPU render:", e)
    sc.view_settings.view_transform = "Standard"; sc.view_settings.exposure = -.1 if dark else .45
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
    if dark:
        b = next(k for k in S.mat("Paint").node_tree.nodes if k.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.006, .007, .012, 1)
        b.inputs["Roughness"].default_value = .05
    return cam

VIEWS = {"side": ((1.29, -21.4, 1.7), (1.29, 0, .80), 135, (1200, 560)), "front": ((11.5, 0, 1.46), (3.0, 0, .80), 105, (1200, 840)), "rear": ((-7.3, 0, 1.75), (0, 0, .80), 88, (1200, 840)),
         "front34": ((9.0, 4.6, 1.75), (1.75, 0, .66), 60, (1200, 660)), "rear34": ((-5.6, 5.2, 1.85), (1.0, 0, .66), 47, (1200, 660)),
         "high": ((7.6, 7.6, 5.2), (1.5, 0, .6), 62, (1200, 720)), "top": ((1.45, 0, 24), (1.451, 0, 0), 150, (1200, 560)), "cu_tail": ((-3.4, 2.9, 1.5), (-.75, .62, .85), 75, (1200, 800)), "cu_nose": ((6.6, 3.2, 1.5), (3.3, .6, .75), 75, (1200, 800)), "cu_door": ((3.6, 5.0, 1.5), (1.9, .8, .8), 80, (1200, 700)),
         "low_side": ((1.5, 9.5, 1.15), (1.5, 0, .72), 58, (1200, 560))}

def shoot(names, folder, dark=False):
    if "--wire" in sys.argv:                  # lay the mesh over the paint
        for o in [o for o in S.COL.objects if "custom_normal" in o.data.attributes]:
            w = o.copy(); w.data = o.data.copy(); S.COL.objects.link(w); w.data.materials.clear(); w.data.materials.append(S.mat("LightRed")); m = w.modifiers.new("w", "WIREFRAME"); m.thickness = .003; m.offset = 1
    cam = studio(dark); sc = bpy.context.scene; os.makedirs(folder, exist_ok=True)
    for n in names:
        eye, to, lens, (w, h) = VIEWS[n]; S.look_at(cam, eye, to, lens); cam.data.clip_end = 200
        sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = w, h, 100
        sc.render.filepath = os.path.join(folder, n + ("_dark" if dark else "") + ".png"); bpy.ops.render.render(write_still=True)

if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    r = build_all(); print("TRIS", r, "total", sum(r.values()))
    if a:
        dark = "--dark" in a; names = [n for n in a[1:] if n in VIEWS] or list(VIEWS)[:5]
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(a[0], "danton_striker.blend")) if "--save" in a else None
        bake(); shoot(names, a[0], dark)
