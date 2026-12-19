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
from mathutils.geometry import delaunay_2d_cdt
from mathutils.bvhtree import BVHTree
from mathutils import interpolate
from patrol_suv import curve, smax
import vehicle_tire as TIRE
import vehicle_livery as LIV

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
DECK = curve([(-1.25, 1.105), (-1.02, 1.120), (-.90, 1.124), (-.70, 1.132), (-.40, 1.138), (.2, 1.13), (1.2, 1.08), (2.3, 1.062), (2.7, 1.050),
              (3.045, 1.014), (3.37, .955), (3.60, .900), (3.75, .860), (3.85, .830), (4.0, .775)], .04)
EDGE = curve([(-1.25, 1.03), (-.90, 1.062), (-.40, 1.088), (.20, 1.092), (.48, 1.072), (1.13, 1.036), (1.60, 1.010), (2.0, .997), (2.35, .996),
              (2.70, .985), (3.05, .948), (3.37, .905), (3.60, .868), (3.75, .842), (3.90, .800)], .06)     # height of the lower body at y = .82
ROOF = curve([(-.9, .90), (-.42, 1.136), (-.14, 1.246), (.12, 1.337), (.445, 1.428), (.64, 1.460), (.85, 1.476), (1.05, 1.480), (1.42, 1.474), (1.65, 1.452),
              (1.86, 1.392), (2.10, 1.283), (2.395, 1.147), (2.66, 1.028), (3.1, .83)], .05)
BOW = curve([(-.9, .055), (0, .045), (1.0, .036), (1.7, .042), (2.1, .062), (2.6, .080), (3.1, .09)], .12)          # drop of roof and glass at y = .6
# end profiles, x over a normalised height: the bumper's top edge and the lip above it sit at fixed heights here, lines() moves them
N_LO, N_HI, T_LO, T_HI = .585, .800, .765, 1.045
FRONT = curve([(.05, 3.66), (.17, 3.80), (.205, 3.90), (.228, 3.935), (.30, 3.945), (.316, 3.930), (.338, 3.902), (.45, 3.893), (.51, 3.904), (.571, 3.923), (.583, 3.916),
               (.596, 3.874), (.65, 3.864), (.788, 3.857), (.798, 3.880), (.806, 3.889), (1.0, 3.889)], .005)
FRONTC = curve([(.05, 3.66), (.17, 3.80), (.205, 3.90), (.228, 3.935), (.30, 3.945), (.316, 3.930), (.338, 3.902), (.45, 3.893), (.60, 3.905), (.72, 3.895), (.80, 3.88), (1.0, 3.85)], .010)
REAR = curve([(.05, -.78), (.20, -.93), (.27, -1.02), (.31, -1.065), (.40, -1.083), (.445, -1.095), (.465, -1.088), (.50, -1.076), (.62, -1.080), (.72, -1.090), (.750, -1.090), (.763, -1.080),
              (.776, -1.008), (.80, -.998), (1.033, -1.008), (1.045, -1.026), (1.053, -1.035), (1.2, -1.035)], .005)
BUMP_N = curve([(0, .585), (.42, .587), (.52, .607), (.70, .628), (.86, .655), (1.2, .69)], .04)         # bumper top edge over y, nose
LIP_N = curve([(0, .800), (.45, .800), (.60, .808), (.75, .815), (1.2, .815)], .04)          # hood leading edge
BUMP_T = curve([(0, .765), (.45, .767), (.60, .785), (.74, .828), (.86, .838), (1.2, .838)], .04)
LIP_T = curve([(0, 1.045), (.5, 1.038), (.7, 1.024), (.86, 1.002), (1.2, .97)], .05)
LEDGE = curve([(-1.2, .838), (-.80, .834), (-.60, .812), (-.42, .776), (-.28, .735), (0, .70)], .05)            # the bumper edge carried round the corner, dying at the arch
SIDE = curve([(.05, .83), (.16, .880), (.22, .897), (.28, .906), (.40, .921), (.50, .929), (.60, .931), (.70, .930), (.80, .925), (.90, .915), (.98, .904), (1.06, .890), (1.2, .86)], .03)
PLAN = curve([(-1.3, -.12), (-1.0, -.055), (-.75, -.028), (-.4, -.005), (0, 0), (3.05, 0), (3.3, -.008), (3.6, -.042), (3.9, -.11), (4.2, -.2)], .07)
CABP = curve([(-1.0, -.24), (-.4, -.125), (0, -.066), (.5, -.020), (1.1, 0), (1.9, 0), (2.4, -.012), (3, -.05)], .12)
DOME = curve([(2.3, .56), (2.7, .53), (3.2, .43), (3.6, .35), (3.9, .31)], .08)            # crease on the hood, distance from the middle
HOLLOW = [(.30, .965), (.70, .955), (1.05, .938), (1.36, .912), (1.62, .850), (1.85, .755), (2.05, .635), (2.19, .515), (2.235, .450), (2.215, .405), (2.12, .385), (1.85, .378), (1.40, .380), (.90, .390), (.40, .402)]

def spline(pts, n):
    """Even points on a Catmull-Rom curve."""
    q = np.array(pts, float); q = np.vstack([2 * q[0] - q[1], q, 2 * q[-1] - q[-2]]); out = []
    for a, b, c, d in zip(q, q[1:], q[2:], q[3:]):
        for t in np.linspace(0, 1, 40, endpoint=False): out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    out = np.array(out + [q[-2]]); s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(out, axis=0), axis=1))])
    return np.stack([np.interp(np.linspace(0, s[-1], n), s, out[:, k]) for k in range(out.shape[1])], -1)

HOLLOW = spline(HOLLOW, 160)
def hollow_d(x, z):
    """Distance inside the edge of the door pressing (negative outside)."""
    sh = x.shape; p = np.stack([x.ravel(), z.ravel()], -1); out = np.full(len(p), -1.0)
    m = (p[:, 0] > .1) & (p[:, 0] < 2.35) & (p[:, 1] > .28) & (p[:, 1] < 1.08)
    if m.any():
        q = p[m]; a, b = HOLLOW[:-1], HOLLOW[1:]; e = b - a; v = q[:, None] - a; t = np.clip((v * e).sum(-1) / (e * e).sum(-1), 0, 1); d = v - t[..., None] * e
        dd = (d * d).sum(-1); k = dd.argmin(1); r = np.arange(len(q)); cr = e[k, 0] * v[r, k, 1] - e[k, 1] * v[r, k, 0]
        out[m] = np.sqrt(dd[r, k]) * np.where(cr < 0, 1, -1)
    return out.reshape(sh)

def lines(z, lo, hi, LO, HI):
    """Real height to normalised height, so one profile serves every y."""
    return np.where(z < .46, z, np.where(z < lo, .46 + (z - .46) * (LO - .46) / (lo - .46), np.where(z < hi, LO + (z - lo) * (HI - LO) / (hi - lo), HI + z - hi)))

RECESS = [1.0]                                 # 0 while the headlamp is built, so its cover ignores the step down to the grille

def nose(y, z):
    c = lines(z, BUMP_N(y), LIP_N(y), N_LO, N_HI); q = y - .235 * (z - .69)       # the grille sits back; its recess ends just before the lamp
    w = np.maximum(1 - step((q - .454) / (.040 + .16 * (1 - step(z, .56, .62))), 0, 1), 1 - step(c, .44, .52)) * np.where(z > .52, RECESS[0], 1)
    low = 1 - step(z, .40, .70)
    return FRONT(c) * w + FRONTC(c) * (1 - w) - (.18 - .05 * low) * y ** 2 - (.36 - .06 * low) * y ** 5.5

def tail(y, z):
    c = lines(z, BUMP_T(y), LIP_T(y), T_LO, T_HI)
    return REAR(c) - .022 * step(y, .55, .80) * step(c, .765, .785) * (1 - step(c, 1.02, 1.05)) + .10 * y ** 2 + .30 * y ** 8

def arch_d(x, z):
    """Distance outside the nearest wheel opening."""
    q = [np.sqrt(((x - c) / ARCH_X) ** 2 + (np.maximum(z - TIRE_R, 0) / ARCH_Z) ** 2) for c in (0, WB)]
    return (np.minimum(*q) - 1) * .415

def cabin(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    h = z - 1.0
    cab = y - (.800 + CABP(x) - .30 * np.maximum(h, -.06) - .31 * np.maximum(h, 0) ** 2)
    return smax(cab, (z - (ROOF(x) - BOW(x) * (y / .6) ** 2)) * .90, .075)

def top(x, y):
    """Hood, shoulder and deck. Falls away outside the glass, so it meets the side in a crease."""
    e = EDGE(x); t = e + (DECK(x) - e) * (1 - (y / .82) ** 2)
    hood = step(x, 2.2, 2.5) * (1 - .60 * step(x, 3.50, 3.86))
    return t + .017 * hood * (1 - step(y, DOME(x) - .012, DOME(x) + .030)) - .62 * smax(y - .80, 0 * y, .05)

def side(x, z):
    e = EDGE(x); zz = z - (e - 1.01) * step(z, .62, 1.0)                                   # follows the beltline
    d = arch_d(x, z); flare = .017 * (1 - step(d, .018, .085)) * step(z, .12, .35)
    haunch = .018 * np.exp(-((x + .12) / .55) ** 2) * np.exp(-((z - .95) / .15) ** 2)
    i = np.maximum(hollow_d(x, z) + .003, 0); u = np.clip(i / .13, 0, 1)
    press = .040 * (1 - (1 - u) ** 2.2) * step(x, .25, 1.30)
    sill = .013 * (1 - step(z, .264, .276)) * step(x, .36, .44) * (1 - step(x, 2.60, 2.68))
    ledge = .020 * (1 - step(z - LEDGE(x), -.007, .007)) * (1 - step(x, -.72, -.36))
    chin = .030 * step(x, 3.2, 3.5) * (1 - step(z, .34, .60))
    return SIDE(zz) + PLAN(x) + flare + haunch - press + sill + ledge + chin

def field(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    low = smax(y - side(x, z), (z - top(x, y)) * .88, .018)
    k = .016 + .055 * step(y, .60, .84)
    low = smax(low, x - nose(y, z), k)
    low = smax(low, tail(y, z) - x, k)
    cab = smax(cabin(p), .88 - z, .05)           # the cabin stops inside the lower body
    wide = (1 - step(x, -.60, .62)) * step(y, .40, .74)
    return smin(low, cab, .020 + .24 * wide)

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
KA, KS = 11, 15                                 # rows: arch block top, belt; 12-14 hold the shoulder crease
KR, KE, KC = KS + 7, KS + 10, KS + 20          # window top line, roof edge, centre line
TOPLINE = curve([(-1.1, 1.085), (-.85, 1.094), (-.45, 1.130), (-.10, 1.185), (.10, 1.225), (.214, 1.246), (.30, 1.288), (.42, 1.330), (.60, 1.368), (.793, 1.392), (1.07, 1.405), (1.414, 1.400),
                 (1.632, 1.376), (1.78, 1.335), (1.88, 1.292), (2.036, 1.200), (2.19, 1.100), (2.32, 1.012), (2.40, .998), (2.7, 1.0), (3.05, .968), (3.4, .914), (3.67, .868)], .022)
BLOCKTOP = curve([(-1.0, .935), (-.5, .935), (.5, .925), (.8, .930), (1.1, .935), (1.6, .915), (2.0, .890), (2.5, .880), (3.0, .862), (3.22, .822), (3.45, .755), (3.7, .700)], .08)
BOTTOM = curve([(-1.2, .255), (-.50, .245), (-.44, .165), (2.6, .160), (3.4, .175), (3.9, .195)], .03)
TAILROWS = [None, .315, .400, .446, .490, .645, .746, .762, .779, .87, .955, 1.030, 1.043, 1.053]          # normalised heights
NOSEROWS = [None, .232, .298, .322, .372, .48, .569, .583, .597, .66, .73, .786, .797, .807]

def row_z(end, k, y):
    """Height of row k on the nose or tail at distance y from the middle."""
    R, lo, hi, LO, HI, bot = (TAILROWS, BUMP_T(y), LIP_T(y), T_LO, T_HI, BOTTOM(-1.0)) if end == 0 else (NOSEROWS, BUMP_N(y), LIP_N(y), N_LO, N_HI, .190)
    if k == 0: return bot + 0 * y
    if k == KS - 1:
        x = tail(y, hi + .02) if end == 0 else nose(y, hi + .02)
        return hi + .012 + .45 * np.maximum(top(x, y) - hi - .012, .004)
    c = R[k]; return c + 0 * y if c < .46 else .46 + (c - .46) * (lo - .46) / (LO - .46) if c < LO else lo + (c - LO) * (hi - lo) / (HI - LO) if c < HI else hi + c - HI

def crease(x):
    """Where the side meets the shoulder."""
    z = EDGE(x) - .05
    for _ in range(30): z = .5 * z + .5 * top(x, side(x, z))
    return side(x, z), z

def lay_out():
    M = np.zeros((NC + 1, KC + 1, 3)); yc, zc = crease(XS_); yc, zc = np.array(yc), np.array(zc)
    for i in range(NC + 1):
        x = XM[i]; bot = float(BOTTOM(XB[i])); bt = min(float(BLOCKTOP(x)), zc[i] - .030)
        if i <= A0: z = [bot] + [float(row_z(0, k, .86)) for k in range(1, 6)] + [float(LEDGE(x)) + d for d in (-.015, 0, .015)]; z += [z[8] + (bt - z[8]) * f for f in (.34, .67, 1)]
        elif i >= B1: z = [bot] + [float(row_z(1, k, .86)) for k in range(1, 11)] + [bt]; z = [min(v, bt - .01 * (11 - n)) for n, v in enumerate(z)]
        else: z = [bot, .262, .278, .36, .45, .54, .625, .70, .765, .825, .875, bt]; z = [min(v, bt - .02 * (11 - n)) for n, v in enumerate(z)]
        z = np.array(z); t = np.clip((z - bot) / (.62 - bot), 0, 1); u = np.clip((z - .62) / (EDGE(x) - .62), 0, 1)
        M[i, :KS - 3, 0] = np.where(z < .62, XB[i] + (XM[i] - XB[i]) * step(t, 0, 1), XM[i] + (XS_[i] - XM[i]) * step(u, 0, 1)); M[i, :KS - 3, 1] = .90; M[i, :KS - 3, 2] = z
        M[i, KS - 3] = (XS_[i], yc[i], zc[i] - .017); M[i, KS - 2] = (XS_[i], yc[i], zc[i]); M[i, KS - 1] = (XS_[i], yc[i] - .018, top(XS_[i], yc[i] - .018))
    M[1:NC, :KS - 2] = land(M[1:NC, :KS - 2], "y")
    for i in (0, NC):                          # corner columns: start on the diagonal, drop along the normal
        M[i, :KS - 3, 1] = .845; M[i, :KS - 2] = land(M[i, :KS - 2], "xy")
    for a, b in ((0, 3), (NC, B1)):            # even steps round the corners
        d = 1 if b > a else -1
        for i in range(a + d, b, d):
            f = (i - a) / (b - a); q = M[a, :KS] * (1 - f) + M[b, :KS] * f
            if a == 0: q[6:9, 2] = LEDGE(q[6:9, 0]) + np.array([-.015, 0, .015])
            M[i, :KS - 3] = land(q[:KS - 3], "xy")
    M[:, KS - 2:KS] = land(M[:, KS - 2:KS])
    M[:, KS] = land(np.stack([XS_, 0 * XS_ + .838, top(XS_, 0 * XS_ + .838)], -1))
    M[:, KR] = land(np.stack([XR, np.interp(XR, [-1, -.4, .25, 1.1, 2.3, 2.5, 3.7], [.765, .755, .71, .625, .795, .80, .765]), TOPLINE(XR)], -1), None)
    M[GR:GF + 1, KR] = land(np.stack([XR, 0 * XR + .7, TOPLINE(XR)], -1)[GR:GF + 1], "y")       # exact window outline
    ey = np.interp(XE, [-1, -.4, .2, .6, 1.1, 1.76, 2.1, 2.40, 2.6, 3.72], [.665, .640, .605, .580, .572, .600, .69, .775, .765, .715])
    ez = np.where((XE > -.45) & (XE < 2.44), ROOF(XE) - BOW(XE) * (ey / .6) ** 2, EDGE(XE) + (DECK(XE) - EDGE(XE)) * (1 - (ey / .82) ** 2))
    M[:, KE] = land(np.stack([XE, ey, ez], -1))
    cz = np.where((XC > -.43) & (XC < 2.65), ROOF(XC), DECK(XC))
    M[:, KC] = land(np.stack([XC, 0 * XC, cz], -1), "z")
    for i, s in ((0, 1), (NC, -1)):            # the edge row of hood and deck sits just behind the lip
        y = np.concatenate([M[i, KS:KE + 1, 1], np.zeros(KC - KE)]); M[i, KS:KE + 1, 1] = y[:KE - KS + 1]
        for k in (*range(KS, KE + 1), KC): yy = M[i, k, 1]; x = float((tail if i == 0 else nose)(yy, (LIP_T if i == 0 else LIP_N)(yy) + .02)) + s * (.014 + .03 * step(yy, .6, .84)); M[i, k] = (x, yy, top(x, yy))
        M[i, KR], M[i, KE] = [np.array([float((tail if i == 0 else nose)(yy, (LIP_T if i == 0 else LIP_N)(yy) + .02)) + s * (.014 + .03 * step(yy, .6, .84)), yy, 0]) for yy in (.745, .66)]
        M[i, (KS, KR, KE, KC)] = land(np.stack([(*M[i, k, :2], top(*M[i, k, :2])) for k in (KS, KR, KE, KC)]), "z")
    g = np.array([0, .055, .13, .34, .56, .76, .90, 1])
    for k in range(KS + 1, KR): M[:, k] = M[:, KS] * (1 - g[k - KS]) + M[:, KR] * g[k - KS]
    M[:, KS + 1:KR] = land(M[:, KS + 1:KR])
    for k in range(KR + 1, KE):
        f = (k - KR) / (KE - KR); M[:, k] = M[:, KR] * (1 - f) + M[:, KE] * f
    M[:, KR + 1:KE] = land(M[:, KR + 1:KE])
    for i in range(NC + 1):                    # roof, glass, hood, deck: lines bunch up on the hood crease
        e = M[i, KE]; c = M[i, KC]; dm = np.clip((DOME(XE[i]) + .009) / e[1], .30, .80)
        ys = np.array([1, 1 - (1 - dm - .035) * .34, 1 - (1 - dm - .035) * .67, dm + .035, dm, dm - .035, (dm - .035) * .78, (dm - .035) * .55, (dm - .035) * .36, (dm - .035) * .18, 0])
        for k in range(KE + 1, KC):
            r = ys[k - KE]; y = e[1] * r
            if i in (0, NC): x = float((tail if i == 0 else nose)(y, (LIP_T if i == 0 else LIP_N)(y) + .02)) + (.014 if i == 0 else -.014); M[i, k] = (x, y, top(x, y))
            else: M[i, k] = (c[0] + (e[0] - c[0]) * r ** 2, y, c[2] + (e[2] - c[2]) * r ** 2)
    M[:, KE + 1:KC] = land(M[:, KE + 1:KC], "z")
    ends = {}
    for i in (0, NC):                          # nose and tail: rows follow the bumper edge and the lip exactly
        n, m = KS, KC - KS; P = np.zeros((n + 1, m + 1, 3)); P[:, 0] = M[i, :KS + 1]; P[n] = M[i, KS:]; r = M[i, KS:, 1] / M[i, KS, 1]
        for a in range(n):
            y = P[a, 0, 1] * r; w = step(y / P[a, 0, 1], .80 if i == 0 else .92, 1.0); z = row_z(i, a, y) * (1 - w) + P[a, 0, 2] * w; face = tail if i == 0 else nose
            P[a, 1:] = land(np.stack([face(y, z), y, z], -1)[1:], "x")
        ends[i] = P
    return M, ends

def tag(i, k):
    if k >= KE:
        if AT[1] <= i < AT[4] : return "Glass" if k > KE and i > AT[1] else "Gloss"
        if AT[9] <= i < AT[10]: return "Glass" if k > KE and i > AT[9] else "Gloss"
        if AT[10] <= i < AT[11]: return "Cowl"
    return "Paint"

def slope(p, f, e=.004):
    """Unit surface normals of field f."""
    n = np.stack([f(p + d) - f(p - d) for d in np.eye(3) * e], -1); return n / np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]

# ---------------------------------------------------------------- cutting outlines into the mesh
def inside(q, poly):
    """Which points q (n,2) lie in the polygon."""
    a = np.asarray(poly, float); b = np.roll(a, -1, 0); x, y = q[:, None, 0], q[:, None, 1]
    with np.errstate(divide="ignore", invalid="ignore"):
        hit = ((a[:, 1] > y) != (b[:, 1] > y)) & (x < (b[:, 0] - a[:, 0]) * (y - a[:, 1]) / (b[:, 1] - a[:, 1]) + a[:, 0])
    return hit.sum(1) % 2 == 1

def touches(poly, a, b):
    """Does any segment a-b enter this convex face?"""
    t0, t1 = np.zeros(len(a)), np.ones(len(a)); d = b - a; n = len(poly); ar = sum(poly[i][0] * poly[(i + 1) % n][1] - poly[(i + 1) % n][0] * poly[i][1] for i in range(n)); s = 1 if ar > 0 else -1
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]; m = np.array([-(q[1] - p[1]), q[0] - p[0]]) * s; num, den = (a - p) @ m, d @ m
        with np.errstate(divide="ignore", invalid="ignore"): t = -num / den
        t0 = np.where(den > 1e-12, np.maximum(t0, t), t0); t1 = np.where(den < -1e-12, np.minimum(t1, t), t1); t1 = np.where((abs(den) <= 1e-12) & (num < 0), -1, t1)
    return (t1 - t0 > 1e-6).any()

def imprint(bm, lay, path, uv, where, tag=None, rails=None):
    """Cut a line into the faces it crosses (constrained triangulation), drop the new points on the body, tag what a closed outline holds.
    With rails, everything inside the outline is thrown away and rebuilt from those lines only."""
    path = np.asarray(path, float); closed = tag is not None or rails is not None; bm.faces.ensure_lookup_table(); bm.normal_update()
    C = np.array([f.calc_center_median()[:] for f in bm.faces]); N = np.array([f.normal[:] for f in bm.faces]); ok = where(C, N)
    A, B = (path, np.roll(path, -1, 0)) if closed else (path[:-1], path[1:]); lo, hi = np.minimum(A, B), np.maximum(A, B); hit, inner = [], []
    for f in [f for f, k in zip(bm.faces, ok) if k]:
        q = uv(np.array([v.co[:] for v in f.verts])); m = ((lo <= q.max(0)) & (hi >= q.min(0))).all(1)
        if m.any() and touches(q, A[m], B[m]): hit.append((f, q))
        elif closed: inner.append((f, q.mean(0)))
    if rails:
        hit += [(f, uv(np.array([v.co[:] for v in f.verts]))) for (f, _), k in zip(inner, inside(np.array([c for _, c in inner]), path)) if k]; hs = {f for f, _ in hit}
        for _ in range(2):                     # fill notches, so the hole has a clean rim
            for f in [f for f in bm.faces if f not in hs and sum(g in hs for e in f.edges for g in e.link_faces) >= 3]: hs.add(f); hit.append((f, uv(np.array([v.co[:] for v in f.verts]))))
        rim = {frozenset(e.verts) for f in hs for e in f.edges if sum(g in hs for g in e.link_faces) == 1 or len(e.link_faces) == 1}; keep = {v for e in rim for v in e}
    elif inner:
        for (f, _), k in zip(inner, inside(np.array([c for _, c in inner]), path)):
            if k: f[lay] = tag
    ids, vs, pts, ed = {}, [], [], set()
    for f, q in hit:
        for v, p in zip(f.verts, q):
            if rails and v not in keep: continue
            if v not in ids: ids[v] = len(vs); vs.append(v); pts.append(p)
        n = len(q); fv = list(f.verts); ed |= {tuple(sorted((ids[fv[i]], ids[fv[(i + 1) % n]]))) for i in range(n) if not rails or frozenset((fv[i], fv[(i + 1) % n])) in rim}
    if not hit: print("imprint missed the body", path[0], tag); return
    n0 = len(vs); m = len(path); e2 = [(n0 + i, n0 + (i + 1) % m) for i in range(m if closed else m - 1)]
    if rails:
        o = n0; e2 = []
        for r in rails: e2 += [(o + i, o + i + 1) for i in range(len(r) - 1)]; o += len(r)
        path = np.concatenate(rails)
    vo, _, fo, ov, _, _ = delaunay_2d_cdt([Vector(p) for p in pts] + [Vector(p) for p in path], list(ed) + e2, [], 0, 1e-5)
    Q = np.array([v[:] for v in vo]); T = [f for f in fo if len(f) == 3]; cen = np.array([Q[list(f)].mean(0) for f in T]); src = np.full(len(T), -1)
    for k, (f, q) in enumerate(hit): src[inside(cen, q) & (src < 0)] = k
    ins = inside(cen, path) if tag is not None else np.zeros(len(T), bool); new = {}; made = []
    def vert(i, k):
        for o in ov[i]:
            if o < n0: return vs[o]
        if i not in new:                       # place it on the face it fell in, landed on the body below
            f, q = hit[k]; best = None
            for a, b, c in ((0, j, j + 1) for j in range(1, len(q) - 1)):
                M = np.array([q[b] - q[a], q[c] - q[a]]).T; d = np.linalg.det(M)
                if abs(d) < 1e-14: continue
                s, t = np.linalg.solve(M, Q[i] - q[a]); w = min(s, t, 1 - s - t)
                if best is None or w > best[0]: best = (w, f.verts[a].co * (1 - s - t) + f.verts[b].co * s + f.verts[c].co * t)
            new[i] = bm.verts.new(best[1])
        return new[i]
    plan = [([vert(i, k) for i in T[n]], k, ins[n]) for n, k in enumerate(src) if k >= 0]
    if new:
        nv = list(new.values()); P = np.array([v.co[:] for v in nv]); mid = abs(P[:, 1]) < 1e-5; L = land(P, None, 12); L[mid, 1] = 0; L[mid] = land(L[mid], "xz", 12) if mid.any() else L[mid]
        for v, p in zip(nv, L): v.co = p
    tags = [hit[k][0][lay] for _, k, _ in plan]; sign = []
    for f, q in hit: sign.append(np.sign(sum(q[i][0] * q[(i + 1) % len(q)][1] - q[(i + 1) % len(q)][0] * q[i][1] for i in range(len(q)))))
    old = [f for f, _ in hit]; tr = [T[n] for n, k in enumerate(src) if k >= 0]
    bmesh.ops.delete(bm, geom=old, context="FACES_ONLY")
    for (v, k, i), t, ix in zip(plan, tags, tr):
        a, b, c = Q[list(ix)]; s = np.sign((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]))
        if len(set(v)) < 3 or bm.faces.get(v): continue
        f = bm.faces.new(v if s == sign[k] else v[::-1]); f.smooth = True; f[lay] = tag if i else t
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")

def dense(pts, d=.05, closed=False):
    """Straight lines between the points, split every d."""
    p = [np.array(q, float) for q in pts]; out = []
    for a, b in zip(p, p[1:] + ([p[0]] if closed else [])):
        n = max(1, int(round(np.linalg.norm(b - a) / d))); out += [a + (b - a) * t / n for t in range(n)]
    return np.array(out if closed else out + [p[-1]])

def round_poly(pts, r=.02, n=4):
    """Round every corner of a closed outline."""
    p = [np.array(q, float) for q in pts]; out = []
    for a, b, c in zip(p[-1:] + p[:-1], p, p[1:] + p[:1]):
        u, v = a - b, c - b; lu, lv = np.linalg.norm(u), np.linalg.norm(v); d = min(r, lu * .45, lv * .45); u, v = u / lu, v / lv
        if u @ v < -.985: out.append(b); continue
        out += [(b + u * d) * (1 - t) ** 2 + b * 2 * t * (1 - t) + (b + v * d) * t * t for t in np.linspace(0, 1, n)]
    return np.array(out)

def band(path, w):
    """Closed outline of a line w wide."""
    p = np.asarray(path, float); t = np.gradient(p, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; n = np.stack([-t[:, 1], t[:, 0]], -1) * w / 2
    return np.concatenate([p - n, (p + n)[::-1]])

def clip(poly, a, b):
    """Keep the part of a polygon left of the line a to b."""
    a, b = np.array(a, float), np.array(b, float); d = b - a; s = [d[0] * (q[1] - a[1]) - d[1] * (q[0] - a[0]) for q in poly]; out = []
    for i in range(len(poly)):
        j = (i + 1) % len(poly)
        if s[i] >= 0: out.append(poly[i])
        if (s[i] >= 0) != (s[j] >= 0): out.append(poly[i] + (poly[j] - poly[i]) * s[i] / (s[i] - s[j]))
    return np.array(out)

class Wrap(V.Wrap):
    """Unrolls the nose or tail: s = metres outward from the middle, z = height."""
    def __init__(self, cx, sx, z0):
        self.c, self.sx = (cx, 0.), sx; self.th = np.radians(np.linspace(.02, 80, 161)); P = np.array([self.ray(t, z0) for t in self.th])
        self.s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    def uv(self, p): return np.stack([np.interp(np.arctan2(p[:, 1], self.sx * (p[:, 0] - self.c[0])), self.th, self.s), p[:, 2]], -1)
    def y(self, y, z):
        """The point on the end face at distance y from the middle."""
        return (float(self.uv(land([[float((nose if self.sx > 0 else tail)(np.array(y), np.array(z))), y, z]], "x"))[0, 0]), z) if y > 0 else (y, z)
    def x(self, x, z):
        """The point on the body side at length x."""
        return (float(self.uv(np.array([[x, float(side(np.array(x), np.array(z))), z]]))[0, 0]), z)

#      tag: object, material, depth, what the walls around it are made of, direction
PARTS = {"Paint": ("Body", "Paint", 0, None, None), "Glass": ("Glass", "Glass", 0, "Gloss", None), "Gloss": ("Pillars_Black", "Gloss", 0, "Gloss", None), "Cowl": ("Cowl", "Trim", 0, "Trim", None),
         "Gap": ("Panel_Gaps", "Trim", 0, "Trim", None), "Lamp": (None, None, 0, None, None), "TailLamp": ("Lamp_Housings", "Gloss", -.010, "Gloss", None), "Grille": ("Grille", "Grille", -.045, "Gloss", (-1, 0, 0)),
         "Front": ("Front_Black", "Gloss", -.003, "Gloss", None), "Slot": ("Grille", "Grille", -.035, "Gloss", (-1, 0, 0)), "Valance": ("Lower_Valance", "Trim", -.006, "Paint", None), "Plate": ("Body", "Paint", -.022, "Paint", (1, 0, 0)),
         "Pipe": ("Lower_Valance", "Trim", -.06, "Trim", (1, 0, 0)), "Cup": ("Handle_Cups", "Gloss", -.014, "Gloss", None), "MarkR": ("Reflectors", "Reflector", -.002, "Gloss", None), "MarkF": ("Reflectors_Front", "LightAmber", -.002, "Gloss", None)}
TAGS = list(PARTS); WELLS = []

def shell():
    """The whole left half as one welded skin."""
    M, ends = lay_out(); bm = bmesh.new(); lay = bm.faces.layers.int.new("tag"); cache = {}; WELLS.clear()
    def quad(pts, t):
        vs = []
        for p in pts:
            p = (float(p[0]), 0.0 if abs(p[1]) < 1e-4 else float(p[1]), float(p[2])); key = tuple(round(c, 5) for c in p)
            if key not in cache: cache[key] = bm.verts.new(p)
            vs.append(cache[key])
        vs = list(dict.fromkeys(vs))
        if len(vs) > 2 and bm.faces.get(vs) is None: f = bm.faces.new(vs); f.smooth = True; f[lay] = TAGS.index(t)
    for i in range(NC):
        for k in range(KC):
            if k < KA and (A0 <= i < A1 or B0 <= i < B1): continue
            quad((M[i, k], M[i + 1, k], M[i + 1, k + 1], M[i, k + 1]), tag(i, k))
    for P in ends.values():
        for a in range(P.shape[0] - 1):
            for b in range(P.shape[1] - 1): quad((P[a, b], P[a + 1, b], P[a + 1, b + 1], P[a, b + 1]), "Paint")
    for a, b, cx in ((A0, A1, 0.), (B0, B1, WB)):       # rings round the wheel openings
        edge = np.array([M[a, k] for k in range(KA)] + [M[i, KA] for i in range(a, b + 1)] + [M[b, k] for k in range(KA - 1, -1, -1)]); m = len(edge)
        t = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(edge[:, [0, 2]], axis=0), axis=1))]); t /= t[-1]
        lo = math.asin((edge[-1, 2] - TIRE_R) / ARCH_Z); start = math.pi - math.asin((edge[0, 2] - TIRE_R) / ARCH_Z); an0 = np.unwrap(np.arctan2((edge[:, 2] - TIRE_R) / ARCH_Z, (edge[:, 0] - cx) / ARCH_X))
        an = .60 * (lo + (an0 - an0[-1]) * (start - lo) / (an0[0] - an0[-1])) + .40 * (start + (lo - start) * t)
        room = np.minimum(np.convolve(np.pad(arch_d(edge[:, 0], edge[:, 2]), 2, mode="edge"), np.ones(5) / 5, "valid"), arch_d(edge[:, 0], edge[:, 2])) * .75 / .085
        def loop(d):                           # constant distance outside the opening (less where the block is tight), straight down below the hub
            g = 1 + d * np.clip(room, .1, 1) / .415; c, q = np.cos(an), np.sin(an); below = q < 0
            return land(np.stack([cx + ARCH_X * g * np.where(below, np.sign(c), c), 0 * an + .93, TIRE_R + ARCH_Z * q * np.where(below, 1, g)], -1), "y")
        rings = [edge, loop(.085), loop(.052), loop(.018), loop(0)]
        for r0, r1 in zip(rings, rings[1:]):
            for q in range(m - 1): quad((r0[q], r0[q + 1], r1[q + 1], r1[q]), "Paint")
        WELLS.append(rings[-1])
    fs = list(bm.faces); bm.normal_update(); N = slope(np.array([f.calc_center_median()[:] for f in fs]), field)
    bmesh.ops.reverse_faces(bm, faces=[f for f, n in zip(fs, N) if f.normal.dot(Vector(n)) < 0])
    return bm, lay

def window(d=0.0):
    """Side glass outline, d in from the edge."""
    x = np.concatenate([np.linspace(2.30, 1.95, 6), np.linspace(1.80, .42, 11)]); t = np.stack([x, TOPLINE(x) - d * 1.1], -1)
    r = spline([(.42, 1.333 - d), (.330, 1.300 - d), (.262 + d * .6, 1.266 - d * .8), (.224 + d, 1.226 - d * .4), (.208 + d, 1.170), (.204 + d, 1.115), (.212 + d, EDGE(.212) + .024 + d), (.245 + d, EDGE(.245) + .016 + d)], 10)
    xb = np.linspace(.36, 2.32, 8); b = np.stack([xb, EDGE(xb) + .016 + d], -1); p = np.concatenate([t, r[1:], b]); keep = np.concatenate([t[:, 1] > EDGE(t[:, 0]) + .018 + d, np.ones(len(r) - 1 + len(b), bool)])
    p = p[keep]; return p[(p[:, 0] < p[0, 0] + 1e-9 + (0 if d else .1))]

class Lamp:
    """The headlamp opening, unrolled: s along the car's corner, z up. Keeps its height, then closes in a blunt round end on the fender."""
    END, LEAN = .744, .24
    def __init__(self, W):
        self.W = W; self.s0 = W.y(.500, .71)[0]; self.L = W.x(3.492, self.END)[0] - self.s0; e = .010 / self.L
        self.t = np.concatenate([[0, e * .35, e], np.linspace(0, .70, 6)[1:-1], .70 + .30 * np.sin(np.linspace(0, math.pi / 2, 9))])
    def edge(self, t, up):
        """Upper or lower edge at t, 0 at the grille and 1 at the outer end."""
        t = np.asarray(t, float); z = (.786 + .020 * step(t, -.2, .85)) if up else (.634 + .030 * step(t, -.1, .95)); u = np.clip((t - .70) / .30, 0, 1); p = 2.5 if up else 2.05
        z = self.END + (z - self.END) * (1 - u ** p) ** (1 / p); c = .006 * np.clip(1 - t * self.L / .010, 0, 1) ** 2; z = z - c if up else z + c
        return np.stack([self.s0 + self.L * t + self.LEAN * (z - .71) * (1 - t) ** 2, z], -1)
    def at(self, t, v): return self.edge(t, False) * (1 - np.asarray(v))[..., None] + self.edge(t, True) * np.asarray(v)[..., None]
    def outline(self, inset=0.0):
        """Closed outline, grille end first along the bottom, back along the top, moved inward."""
        t = self.t; f = inset / self.L; c = .006 * np.clip(1 - t * self.L / .010, 0, 1) ** 2; out = []
        for up in (False, True):
            p = self.edge(f + t * (1 - f), up) if f > 0 else self.edge(t, up); g = np.gradient(p, axis=0); g[-1] = (0, 1 if not up else -1); g[:3] = g[3]; g /= np.linalg.norm(g, axis=1)[:, None]; k = -1 if up else 1
            p = p + np.stack([-g[:, 1], g[:, 0]], -1) * k * inset
            if f < 0: p[:, 0] += inset * (1 - step(t, 0, .05))
            if f > 0: p[:, 1] += k * c
            out.append(p)
        return np.concatenate([out[0], out[1][-2::-1]])
    def pt(self, s, z, d=0.0):
        """Point d outside the body surface, and the surface normal there."""
        s, z, d = np.broadcast_arrays(*(np.asarray(v, float) for v in (s, z, d))); th = np.interp(s.ravel(), self.W.s, self.W.th); z = z.ravel(); lo, hi = 0 * th + .1, 0 * th + 1.2
        P = lambda r: np.stack([self.W.c[0] + r * np.cos(th), r * np.sin(th), z], -1)
        for _ in range(26): m = (lo + hi) / 2; i = field(P(m)) < 0; lo, hi = np.where(i, m, lo), np.where(i, hi, m)
        p = P(lo); n = slope(p, field, .035); h = n * (1, 1, .25); h /= np.linalg.norm(h, axis=1)[:, None]
        return p + h * d.ravel()[:, None], n


def features(bm, lay):
    """Every cut line on the car."""
    cut = lambda path, uv, where, t=None: imprint(bm, lay, path, uv, where, None if t is None else TAGS.index(t))
    xz = lambda p: p[:, [0, 2]]; xy = lambda p: p[:, :2]
    flank = lambda c, n: (c[:, 1] > .5) & (n[:, 1] > .25) & (c[:, 2] < EDGE(c[:, 0]) + .05)
    glass = lambda c, n: (c[:, 1] > .4) & (n[:, 1] > .3) & (c[:, 2] > EDGE(c[:, 0]) - .02)
    above = lambda c, n: (n[:, 2] > .5) & (c[:, 2] > .75)
    # rails along the edge of the door pressing, so its crease is sharp in the mesh
    t = np.gradient(HOLLOW, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; n = np.stack([t[:, 1], -t[:, 0]], -1)
    n = n * np.sign(hollow_d(*(HOLLOW[80] + n[80] * .01)[:, None, None] * 1.0).ravel()[0])
    rail = lambda d, k, a=3, b=157: np.array([q for q in (HOLLOW + n * d)[a:b:k] if hollow_d(np.array([[q[0]]]), np.array([[q[1]]]))[0, 0] > abs(d) * .97 * np.sign(d) - 1e-4 or d < 0])
    rails = [rail(-.018, 6), rail(-.005, 5), rail(.005, 5), rail(.030, 6), rail(.066, 8), rail(.108, 10)]
    imprint(bm, lay, np.concatenate([rails[0], rails[-1][::-1]]), xz, flank, None, rails)

    inner = window(.034); zm = np.linspace(.40, 1.95, 7); mid = np.stack([zm, (TOPLINE(zm) + EDGE(zm)) / 2 + .01], -1)
    imprint(bm, lay, inner, xz, glass, None, [np.concatenate([window(.045), window(.045)[:1]]), mid])
    cut(window(), xz, glass, "Gloss")
    w = window(.020); up = lambda x0, x1: ((x0, 1.0), (x1, 1.42))
    a, b = up(1.262, 1.180); f = clip(w, b, a); cut(f, xz, glass, "Glass")
    a, b = up(1.102, 1.050); r = clip(w, a, b); a, b = up(.515, .470); cut(clip(r, b, a), xz, glass, "Glass"); a, b = up(.485, .440); cut(clip(w, a, b), xz, glass, "Glass")
    # ---- nose

    W = WN; nose_ = lambda c, n: (c[:, 0] > 3.32) & (c[:, 2] < LIP_N(c[:, 1]) + .0005)

    G = lambda pts, r=.02, d=.09: dense(round_poly([W.y(*q) if q[0] > 0 else q for q in pts], r), d, True)
    cut(G([(-.05, .793), (.46, .793), (.535, .797), (.535, .70), *spline([(.660, .651), (.575, .628), (.500, .590), (.440, .530), (.400, .450), (.368, .362)], 12), (-.05, .362)], .004, .05), W.uv, nose_, "Front")
    cut(Lamp(W).outline(), W.uv, lambda c, n: (c[:, 0] > 3.30) & (c[:, 1] > .40) & (c[:, 2] < LIP_N(c[:, 1]) + .0005 + .030 * step(c[:, 1], .70, .80)), "Lamp")
    cut(G([(-.05, .785), (.468, .781), (.431, .605), (-.05, .605)], .025), W.uv, nose_, "Grille")
    cut(G([(-.05, .560), (.416, .560), (.392, .505), (.350, .377), (-.05, .377)], .025), W.uv, nose_, "Grille")
    cut(G([(.500, .430), (.745, .418), (.800, .395), (.768, .369), (.515, .368)], .018), W.uv, nose_, "Slot")
    # ---- tail
    W = WT; tail_ = lambda c, n: (c[:, 0] < -.5) & (c[:, 2] < LIP_T(c[:, 1]) + .0005)
    ys = [0, .13, .26, .39, .50, .60, .68, .76, .82]
    lamp = [W.y(y, LIP_T(y) - .013) if y else (-.04, 1.032) for y in ys] + [W.x(-.885, .975), W.x(-.83, .930), W.x(-.785, .880), W.x(-.785, .862), W.x(-.82, .853)]
    lamp += [W.y(y, BUMP_T(y) + .022) for y in (.82, .76, .69, .63)] + [W.y(.575, .862), W.y(.515, .890), W.y(.46, .900), W.y(.30, .905), W.y(.15, .906), (-.04, .906)]
    cut(np.array(lamp), W.uv, tail_, "TailLamp")
    G = lambda pts, r=.02, d=.09: dense(round_poly([W.y(*q) if q[0] > 0 else q for q in pts], r), d, True)
    cut(G([(-.05, .722), (.185, .722), (.365, .505), (-.05, .505)], .03), W.uv, tail_, "Plate")
    cut(G([(-.05, .425), (.50, .425), (.66, .412), (.775, .345), (.83, .20), (-.05, .20)], .06), W.uv, tail_, "Valance")
    cut([W.y(.56 + .062 * math.cos(a), .335 + .044 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)], W.uv, tail_, "Pipe")
    # ---- side markers, handles
    cut(round_poly([(-.468, .515), (-.430, .508), (-.352, .655), (-.392, .668)], .012, 3), xz, flank, "MarkR"); cut(round_poly([(3.442, .580), (3.478, .590), (3.532, .446), (3.500, .430)], .012, 3), xz, flank, "MarkF")
    for x, z in HANDLES: cut([(x + .072 * np.sign(math.cos(a)) * abs(math.cos(a)) ** .7, z - .004 + .026 * np.sign(math.sin(a)) * abs(math.sin(a)) ** .8) for a in np.linspace(0, 2 * math.pi, 14, endpoint=False)], xz, flank, "Cup")
    # ---- panel gaps
    g = lambda pts, uv, where, d=.11, w=.0095: cut(band(dense(pts, d), w), uv, where, "Gap")
    g(spline([(2.405, EDGE(2.405) - .005), (2.424, .85), (2.424, .68), (2.405, .48), (2.370, .283)], 12), xz, flank, 9)
    g([(1.182, EDGE(1.18) - .005), (1.212, .70), (1.222, .283)], xz, flank)
    g(spline([(.176, EDGE(.176) - .005), (.196, .93), (.212, .83), (.250, .745), (.300, .672)], 9), xz, flank, 9)
    g([(.455, .282), (2.60, .282)], xz, flank, .14)
    g(np.array([(x, LEDGE(x) + .010) for x in np.linspace(-.770, -.352, 8)]), xz, flank, 9)
    g(spline([(3.496, .736), (3.470, .712), (3.440, .668), (3.394, .606)], 7), xz, flank, 9)
    g(spline([(2.47, .800), (2.9, .785), (3.25, .757), (3.45, .725), (3.575, .675)] + [(float(nose(np.array(v), np.array(.83))) - .052 - .025 * float(step(v, .4, .6)), v) for v in (.58, .46, .30, .15, 0)] + [(3.84, -.15)], 26)[:-1], xy, above, 9)
    g([(-.470, .690), (-.75, .680), (-1.10, .668)], xy, above)
    tr = [WT.y(.668, 1.064), WT.y(.668, 1.030), WT.y(.668, .90), WT.y(.655, .835), WT.y(.60, .800), WT.y(.50, .7845), WT.y(.35, .782), WT.y(.18, .781), (-.04, .781)]
    g(round_poly(tr, .0, 2) if False else tr, WT.uv, lambda c, n: (c[:, 0] < -.5) & (c[:, 2] < 1.12) & (n[:, 2] < .8), .10)

HANDLES = ((1.374, .862), (.352, .906))

def put(name, material, P, N, F):
    """Mirror a half part and add it, with its own stored normals."""
    P, N = np.asarray(P, float), np.asarray(N, float); n = len(P); mid = abs(P[:, 1]) < 1e-5; P[mid, 1] = 0; N[mid, 1] = 0; N /= np.maximum(np.linalg.norm(N, axis=1), 1e-9)[:, None]
    twin = np.where(mid, np.arange(n), np.arange(n) + n); me = bpy.data.meshes.new(name); fl = [tuple(f) for f in F]
    me.from_pydata(np.concatenate([P, P * (1, -1, 1)]).tolist(), [], fl + [tuple(int(twin[v]) for v in reversed(f)) for f in fl])
    a = me.attributes.new("custom_normal", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", np.concatenate([N, N * (1, -1, 1)]).astype(np.float32).ravel())
    b = bmesh.new(); b.from_mesh(me); bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS"); b.to_mesh(me); b.free()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.materials.append(S.mat(material)); o = bpy.data.objects.new(name, me); S.COL.objects.link(o); return o

def untwist(bm, lay):
    """Slivers left by the cutting can face backward: turn their long edge, or leave them if that does not help."""
    for _ in range(8):
        bm.normal_update(); fs = list(bm.faces); N = slope(np.array([f.calc_center_median()[:] for f in fs]), field, .012); bad = [(f, Vector(n)) for f, n in zip(fs, N) if f.normal.dot(Vector(n)) < .02 and len(f.verts) == 3]
        for f, n in bad:
            if not f.is_valid: continue
            for e in sorted(f.edges, key=lambda e: -e.calc_length()):
                if len(e.link_faces) != 2: continue
                g = next(k for k in e.link_faces if k != f)
                if g[lay] != f[lay]: continue
                if len(g.verts) > 3: bmesh.ops.triangulate(bm, faces=[g]); break
                a, b = next(v for v in f.verts if v not in e.verts), next(v for v in g.verts if v not in e.verts); l = next(l for l in f.loops if l.edge == e); u, v = l.vert, l.link_loop_next.vert
                if bm.edges.get((a, b)): continue
                X = lambda p, q, r: (q.co - p.co).cross(r.co - p.co).dot(n)
                if min(X(a, u, b), X(a, b, v)) < 0: continue
                t = f[lay]; bmesh.ops.delete(bm, geom=[e], context="EDGES")
                for q in ((a, u, b), (a, b, v)): h = bm.faces.new(q); h.smooth = True; h[lay] = t
                break
            else:                               # a hair's width of overlap: nudge the point back over its long edge
                e = max(f.edges, key=lambda e: e.calc_length()); a = next(v for v in f.verts if v not in e.verts); p, q = (v.co for v in e.verts); d = (q - p).normalized(); h = a.co - (p + d * (a.co - p).dot(d))
                if h.length < .0004: a.co -= h + h.normalized() * .00003

def build_body():
    global WN, WT
    bm, lay = shell(); V.SKIN["tree"] = BVHTree.FromBMesh(bm); WN, WT = Wrap(3.20, 1, .72), Wrap(-.35, -1, .93)
    features(bm, lay); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.0008); untwist(bm, lay); bm.verts.index_update(); bm.normal_update()

    co = np.array([v.co[:] for v in bm.verts]); nb = slope(co, field); ns = slope(co, field, .022); c = (nb * ns).sum(1)
    w = step(c, .93, .985)[:, None] * .8; nb = nb * (1 - w) + ns * w; nb /= np.linalg.norm(nb, axis=1)[:, None]    # soften only where there is no crease
    nl = slope(co, field, .04); w = step((nb * nl).sum(1), .95, .99)[:, None] * .85
    sharp = np.maximum.reduce([(1 - step(abs(hollow_d(co[:, 0], co[:, 2])), .035, .060)) * (co[:, 1] > .7), 1 - step(abs(co[:, 2] - crease(co[:, 0])[1]), .022, .045), 0 * c]); sharp = np.maximum(sharp * (co[:, 0] > -.75) * (co[:, 0] < 3.45), (1 - step(abs(co[:, 1] - DOME(co[:, 0]) - .009), .03, .05)) * (co[:, 0] > 2.5) * (co[:, 0] < 3.78))
    w = w * (1 - sharp[:, None]); nb = nb * (1 - w) + nl * w; nb /= np.linalg.norm(nb, axis=1)[:, None]
    z = step(co[:, 0], -.80, -.60) * (1 - step(co[:, 0], .30, .45)) * step(co[:, 2] - EDGE(co[:, 0]), -.030, .0) * step(co[:, 1], .50, .62); z = (z * (c > .9))[:, None]
    nb = nb * (1 - z) + slope(co, field, .05) * z; nb /= np.linalg.norm(nb, axis=1)[:, None]; e = np.array([(a.verts[0].index, a.verts[1].index) for a in bm.edges]); mid = abs(co[:, 1]) < 1e-5
    for _ in range(2):                          # even out between neighbours, never across a crease
        w = np.clip(((nb[e[:, 0]] * nb[e[:, 1]]).sum(1) - .955) / .03, 0, 1)[:, None] * step(np.minimum(c[e[:, 0]], c[e[:, 1]]), .95, .99)[:, None] * (1 - np.maximum(sharp[e[:, 0]], sharp[e[:, 1]]))[:, None]; a = nb * 2.5; np.add.at(a, e[:, 0], nb[e[:, 1]] * w); np.add.at(a, e[:, 1], nb[e[:, 0]] * w); a[mid, 1] = 0; nb = a / np.linalg.norm(a, axis=1)[:, None]
    ng = slope(co, cabin); parts = {}
    # just under the bumper's top edge the light should not see the edge coming: take the normal from a little lower down
    X, Y, Z = co.T; rear = X < 1; L = np.where(X > 3.35, BUMP_N(Y), np.where(X < -.92, BUMP_T(Y), LEDGE(X))); on = ((X > 3.35) & (Y > .30) & (Z > .42) & (Z < L - .008)) | ((X < -.55) & (Z > .50) & (Z < L - .010))
    if on.any():
        q = co[on].copy(); q[:, 2] = np.minimum(q[:, 2], L[on] - .055); q = land(q, "xy"); w = np.where(rear[on], step(Z[on], .50, .57), step(Z[on], .42, .48))[:, None]
        n = nb[on] * (1 - w) + slope(q, field, .055) * w; nb[on] = n / np.linalg.norm(n, axis=1)[:, None]
    def part(t):
        name, m = PARTS[t][0], PARTS[t][1]; return parts.setdefault((name, m), ([], [], [], {}))
    def at(v, t):
        d, way = PARTS[t][2], PARTS[t][4]; return co[v] + (np.array(way) * -d if way else nb[v] * d)
    for f in bm.faces:
        t = TAGS[f[lay]]
        if t == "Lamp": continue                # an open hole: build_headlamp fills it
        P, N, F, ix = part(t); q = []
        for v in f.verts:
            k = (v.index, t)
            if k not in ix: ix[k] = len(P); P.append(at(v.index, t)); N.append(ng[v.index] if t in ("Glass", "Gloss") and co[v.index][2] > .95 and co[v.index][0] > -.6 else nb[v.index])
            q.append(ix[k])
        F.append(q)
    walls = {}
    for e in bm.edges:                          # one wall wherever two depths meet
        if len(e.link_faces) != 2: continue
        l0 = e.link_loops[0]; a, b = TAGS[l0.face[lay]], TAGS[l0.link_loop_radial_next.face[lay]]
        if a == b or "Lamp" in (a, b) or (PARTS[a][2] == PARTS[b][2] and PARTS[a][4] == PARTS[b][4]): continue
        u, v = l0.vert.index, l0.link_loop_next.vert.index; hi, lo = (a, b) if PARTS[a][2] > PARTS[b][2] else (b, a)
        if hi == b: u, v = v, u                # u to v runs the way the high face winds
        m = PARTS[lo][3]; walls.setdefault((("Body" if m == "Paint" else {"Gap": "Panel_Gaps"}.get(lo, "Pillars_Black" if m == "Gloss" else "Lower_Valance" if lo in ("Valance", "Pipe") else "Cowl")), m), []).append((u, v, hi, lo))
    for (name, m), L in walls.items():
        P, N, F, ix = parts.setdefault((name, m), ([], [], [], {})); acc = {}
        for u, v, hi, lo in L:
            q = [at(v, hi), at(u, hi), at(u, lo), at(v, lo)]; n = np.cross(q[1] - q[0], q[3] - q[0]); n /= max(np.linalg.norm(n), 1e-12); ks = [("w", v, hi, lo, 0), ("w", u, hi, lo, 0), ("w", u, hi, lo, 1), ("w", v, hi, lo, 1)]
            for k, p in zip(ks, q):
                if k not in ix: ix[k] = len(P); P.append(p); N.append(np.zeros(3))
                N[ix[k]] = N[ix[k]] + n
            F.append([ix[k] for k in ks])
    bm.free()
    for (name, m), (P, N, F, _) in parts.items(): put(name, m, P, N, F)
    b = bmesh.new()                            # arch return, then dark wheel wells
    for lip in WELLS:
        rows = [[b.verts.new((p[0] + (cx0 - p[0]) * g, p[1] - d, p[2] + (TIRE_R - p[2]) * g)) for p in lip] for cx0 in (0. if lip[:, 0].mean() < 1.5 else WB,) for d, g in ((.0005, 0), (.030, -.02), (.40, -.05))]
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

def build_wheels():
    """One wheel shared by four objects: black steel, a ring of round holes, domed chrome cap. Outer face +y, every profile runs from the axle outward and over."""
    b = bmesh.new(); mats = ["Rubber", "Rim", "Chrome"]; n = 36; R = TIRE_R; uvl = b.loops.layers.uv.new("UVMap")
    def ring(r, y, n, a0=0): return [b.verts.new((r * math.cos(2 * math.pi * (i + a0) / n), y, r * math.sin(2 * math.pi * (i + a0) / n))) for i in range(n)]
    def skin(g, m):
        for u, v in zip(g, g[1:]):
            k = len(u)
            for i in range(k): f = b.faces.new((u[i], u[(i + 1) % k], v[(i + 1) % k], v[i])); f.material_index = m
        return g
    def cap(g, m, y, flip=False):
        c = b.verts.new((0, y, 0))
        for i in range(len(g)): q = (c, g[(i + 1) % len(g)], g[i]); f = b.faces.new(q[::-1] if flip else q); f.material_index = m
    h = [(.2300, .098), (.262, .1165), (.306, .1185), (.340, .110), (.3585, .092), (R, .072), (R, .008)]
    TIRE.build_tire(b, uvl, 0)                                                         # modelled pursuit tread, see vehicle_tire.py
    # face: hub, dish, the holed ring, then the well and the rim flange
    g = skin([ring(r, y, n) for r, y in ((.060, .060), (.092, .045), (.112, .050), (.130, .064))], 1); u = g[-1]
    v = ring(.182, .056, n); skin([v] + [ring(r, y, n) for r, y in ((.197, .030), (.212, .080), (.220, .104), (.2285, .104), (.2315, .098))], 1)
    H = 18; hr, hc, y0 = .0135, .1565, .060; low = []; P = [(w.co.x, w.co.z) for w in u + v]; vs = u + v; E = [(i, (i + 1) % n) for i in range(n)] + [(n + i, n + (i + 1) % n) for i in range(n)]
    for k in range(H):
        a = 2 * math.pi * (k + .5) / H; c = np.array([math.cos(a), math.sin(a)]) * hc; o = len(vs); t = [b.verts.new((c[0] + hr * math.cos(q), y0, c[1] + hr * math.sin(q))) for q in np.linspace(0, 2 * math.pi, 9)[:-1]]
        vs += t; P += [(w.co.x, w.co.z) for w in t]; E += [(o + i, o + (i + 1) % 8) for i in range(8)]; d = [b.verts.new((w.co.x, y0 - .016, w.co.z)) for w in t]; low.append(c)
        for i in range(8): f = b.faces.new((t[i], d[i], d[(i + 1) % 8], t[(i + 1) % 8])); f.material_index = 1
    _, _, F, ov, _, _ = delaunay_2d_cdt([Vector(p) for p in P], E, [], 0, 1e-6)
    for t in F:
        q = [vs[ov[i][0]] for i in t]; c = sum((w.co for w in q), Vector()) / 3; r = math.hypot(c.x, c.z)
        if r < .1297 or any(math.hypot(c.x - k[0], c.z - k[1]) < hr * .93 for k in low): continue
        f = b.faces.new(q); f.normal_update(); f.material_index = 1
        if f.normal.y < 0: f.normal_flip()
    cap(ring(.200, .036, 18), 1, .036)                                                # dark plate behind the holes
    cap(ring(.226, -.060, 18), 1, -.060, True)                                        # plain inner side, never seen
    for k in range(5):                                                                # lug nuts: hex, chamfered, on the dish
        a = 2 * math.pi * (k + .25) / 5; cx, cz = .088 * math.cos(a), .088 * math.sin(a); q6 = np.linspace(0, 2 * math.pi, 7)[:-1]
        lo = [b.verts.new((cx + .0145 * math.cos(q + a), .047, cz + .0145 * math.sin(q + a))) for q in q6]; hi = [b.verts.new((cx + .0125 * math.cos(q + a), .068, cz + .0125 * math.sin(q + a))) for q in q6]; tp = b.verts.new((cx, .0705, cz))
        for i in range(6):
            f = b.faces.new((lo[i], lo[(i + 1) % 6], hi[(i + 1) % 6], hi[i])); f.material_index = 2; f = b.faces.new((hi[i], hi[(i + 1) % 6], tp)); f.material_index = 2
    cap(skin([ring(r, y, 18) for r, y in ((.030, .106), (.044, .098), (.0475, .090), (.049, .078), (.060, .074), (.063, .058))], 2)[0], 2, .109)
    for f in b.faces: f.smooth = True
    me = bpy.data.meshes.new("Wheel"); b.to_mesh(me); b.free()
    for m in mats: me.materials.append(S.mat(m))
    me.set_sharp_from_angle(angle=math.radians(32))
    for nm, x, s in (("FL", WB, 1), ("FR", WB, -1), ("RL", 0, 1), ("RR", 0, -1)):
        o = bpy.data.objects.new(("Wheel_") + nm, me); S.COL.objects.link(o); o.location = (x, s * TRACK / 2, TIRE_R)
        if s < 0: o.rotation_euler = (0, 0, math.pi)

# ---------------------------------------------------------------- lamps, grille bars, handles, mirrors
def twin(o):
    """Add the mirrored copy of a left-hand part."""
    b = bmesh.new(); b.from_mesh(o.data); d = bmesh.ops.duplicate(b, geom=b.verts[:] + b.edges[:] + b.faces[:])["geom"]
    for v in d:
        if isinstance(v, bmesh.types.BMVert): v.co.y *= -1
    bmesh.ops.reverse_faces(b, faces=[f for f in d if isinstance(f, bmesh.types.BMFace)]); b.to_mesh(o.data); b.free(); o.data.set_sharp_from_angle(angle=math.radians(35))

def blob(name, material, size, loc, power=3.2, nu=16, nv=8, shape=None):
    """Rounded box from a superellipsoid."""
    b = bmesh.new(); q = lambda v: math.copysign(abs(v) ** (2 / power), v); rows = []
    for j in range(nv + 1):
        t = math.pi * (j / nv - .5); r = []
        for i in range(nu if 0 < j < nv else 1):
            a = 2 * math.pi * i / nu; p = Vector((q(math.cos(t)) * q(math.cos(a)) * size[0] / 2, q(math.cos(t)) * q(math.sin(a)) * size[1] / 2, q(math.sin(t)) * size[2] / 2)); r.append(b.verts.new((shape(p) if shape else p) + Vector(loc)))
        rows.append(r)
    for u, v in zip(rows, rows[1:]):
        for i in range(nu):
            k = (i + 1) % nu; f = [u[i % len(u)], u[k % len(u)], v[k % len(v)], v[i % len(v)]]; b.faces.new(list(dict.fromkeys(f)))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); return S.add(name, material, b, 50)

def sheet(name, material, K, rows, closed=False, floor=False, smooth=35):
    """Skin through rows of (s, z, depth) inside the headlamp, facing out."""
    b = bmesh.new(); R = [np.array(r, float) for r in rows]; V_ = [[b.verts.new(p) for p in K.pt(r[:, 0], r[:, 1], r[:, 2])[0]] for r in R]; n = len(V_[0])
    for u, v in zip(V_, V_[1:]):
        for i in range(n if closed else n - 1): b.faces.new((u[i], u[(i + 1) % n], v[(i + 1) % n], v[i]))
    if floor:                                   # close the last ring with strips from side to side
        v = V_[-1]
        for i in range((n - 1) // 2): b.faces.new(list(dict.fromkeys((v[i], v[i + 1], v[n - 2 - i], v[n - 1 - i]))))
    b.normal_update(); m = np.concatenate(R).mean(0); o = Vector(K.pt(m[0], m[1])[1][0])
    if sum(f.normal.dot(o) * f.calc_area() for f in b.faces) < 0: bmesh.ops.reverse_faces(b, faces=b.faces[:])
    return S.add(name, material, b, smooth)

def build_headlamp(K):
    """Smoked cover flush with the body over a deep black housing: ribbed bar projector, hooded lens in a swept bowl, light blade round the lower edge."""
    d3 = lambda p, d: np.column_stack([p, np.broadcast_to(d, len(p))])
    # cover, in its own thin black seam
    e = K.outline(.0045); n = len(K.t); lo, up = e[:n], np.concatenate([e[n:][::-1][:], e[n - 1:n]]); rows = [lo * (1 - v) + up * v for v in (0, .25, .5, .75, 1)]; q = np.concatenate(rows); P, N = K.pt(q[:, 0], q[:, 1], -.0025); N = slope(P, field, .06) * (1, 1, .5); N /= np.linalg.norm(N, axis=1)[:, None]

    F = [(i + n * k, i + 1 + n * k, i + 1 + n * (k + 1), i + n * (k + 1)) for k in range(4) for i in range(n - 1)]; F = [f if i % (n - 1) < n - 2 else f[:1] + f[1:2] + f[3:] for i, f in enumerate(F)]; a, b, c = (P[j] for j in F[0][:3])
    if np.cross(b - a, c - a) @ N[0] < 0: F = [f[::-1] for f in F]
    put("Headlight_Lens", "LampGlass", P, N, F)
    sheet("Lamp_Housings", "Gloss", K, [d3(K.outline(-.0015), -.0015), d3(K.outline(.0060), -.0045), d3(K.outline(.0075), -.018), d3(K.outline(.012), -.068)], True, True)
    v = np.linspace(-.04, 1.0, 5); q = K.at(0 * v, v); sheet("Lamp_Housings", "Gloss", K, [d3(q + (.001, 0), -.0012), d3(q - (.004, 0), -.004), d3(q - (.024, 0), -.045)])      # side wall down to the grille
    j = len(K.outline()); i = np.array([*range(n - 8, -1, -1), *range(j - 1, j - n + 8, -1)])
    a, b = K.outline(.024)[i], K.outline(.034)[i]; w = np.interp(a[:, 0], [K.at(.42, .5)[0], K.at(.60, .5)[0]], [1, .08])[:, None]; b = a + (b - a) * w; sheet("Headlight_Shroud", "LampTrim", K, [d3(a, -.026), d3(b, -.030), d3(b, -.060)])      # stepped inner frame round the projector
    # projector: rounded slot in a stepped frame, upright ribs across its lens
    H = .145; c = K.at(.235, .50); tilt = (K.at(.40, .5) - K.at(.08, .5)); tilt = tilt[1] / tilt[0]
    def slot(a, b, r, m=4):
        p = np.concatenate([[(sx * (a - r) + r * math.cos(w + o), sy * (b - r) + r * math.sin(w + o)) for w in np.linspace(0, math.pi / 2, m)] for sx, sy, o in ((1, 1, 0), (-1, 1, math.pi / 2), (-1, -1, math.pi), (1, -1, math.pi * 1.5))]); return c + np.stack([p[:, 0] + .22 * p[:, 1], p[:, 1] + tilt * p[:, 0]], -1)
    A, B = .098, .0225
    sheet("Headlight_Bezels", "LampTrim", K, [d3(slot(A + .016, B + .016, .016), -.066), d3(slot(A + .013, B + .013, .015), -.030), d3(slot(A + .007, B + .007, .012), -.030), d3(slot(A + .006, B + .006, .012), -.036), d3(slot(A + .001, B + .001, .009), -.036), d3(slot(A, B, .009), -.046)], True)
    g = np.linspace(-A, A, 33); sheet("Headlight_Projectors", "LampLens", K, [[(c[0] + u + .22 * v, c[1] + v + tilt * u, -.040 - .004 * (i % 2)) for i, u in enumerate(g)] for v in (-B, B)], smooth=10)
    # bowl round the outer end, with a lens under a hood
    m = K.at(.69, .47); o = K.outline(.026); o = o[o[:, 0] > K.at(.55, .5)[0]]; k = int(o[:, 0].argmax()); a, b = o[0], o[-1]
    if a[1] > b[1]: a, b = b, a
    o = np.concatenate([o, [(b + a) / 2 + (b - a) / 2 * math.cos(w) - (.040 * math.sin(w), 0) for w in np.linspace(0, math.pi, 8)[1:-1]]])       # rounded on the side facing the projector
    sheet("Headlight_Reflector", "LampChrome", K, [d3(m + (o - m) * f, d) for f, d in ((1, -.026), (.84, -.047), (.62, -.060), (.40, -.066))], True)
    r = .036; ring = lambda k, d: [(m[0] + r * k * math.cos(w), m[1] + r * k * math.sin(w), d) for w in np.linspace(0, 2 * math.pi, 16, endpoint=False)]
    sheet("Headlight_Bezels", "LampTrim", K, [ring(1.22, -.066), ring(1.18, -.040), ring(1.02, -.040), ring(1.0, -.050)], True)
    sheet("Headlight_Projectors", "LampLens", K, [ring(1.0, -.048), ring(.86, -.037), ring(.55, -.029), ring(.01, -.026)], True)
    t = np.linspace(.46, .90, 11); u = K.at(t, 1) - (0, .022); f = -.014 * step(t, .56, .46); lid = np.minimum(m[1] + .017 + .020 * step(t, .68, .90) + .022 * step(t, .64, .50), u[:, 1] - .004)
    sheet("Headlight_Shroud", "LampTrim", K, [d3(u, f - .024), np.column_stack([u[:, 0], lid, f - .026]), np.column_stack([u[:, 0], lid + .004, 0 * t - .058])])
    # light blade: along the bottom and round the outer end
    i = slice(2, n + 6); a, b = K.outline(.0135)[i], K.outline(.0215)[i]; b[-1] = a[-1] + (b[-1] - a[-1]) * .1

    sheet("Headlight_DRL", "HeadLED", K, [d3(a, -.024), d3(a, -.014), d3(b, -.014), d3(b, -.030)])
    # amber turn signal tucked inside the outer end
    a, i = K.outline(.026), slice(n - 5, n + 4); b = a + (m - a) * .17; sheet("Headlight_Amber", "LightAmber", K, [d3(a[i], -.030), d3(a[i], -.022), d3(b[i], -.030), d3(b[i], -.044)])

def glass_look():
    """Smoked cover for the renders: see-through, with a hard reflection."""
    for n, tint in (("LampGlass", (.88, .90, .93)), ("BarGlass", (.86, .89, .93)), ("Glass", (.62, .65, .67))):
        m = S.mat(n); t = m.node_tree; o = next(k for k in t.nodes if k.type == "OUTPUT_MATERIAL"); a, g, f, x = (t.nodes.new("ShaderNode" + k) for k in ("BsdfTransparent", "BsdfGlossy", "Fresnel", "MixShader"))
        a.inputs[0].default_value = (*tint, 1); g.inputs["Roughness"].default_value = .02; f.inputs[0].default_value = 1.55
        for p, q in ((f.outputs[0], x.inputs[0]), (a.outputs[0], x.inputs[1]), (g.outputs[0], x.inputs[2]), (x.outputs[0], o.inputs["Surface"])): t.links.new(p, q)

def build_lamps():
    made = set(S.COL.objects)
    W = WN; y, x = W.y, W.x; K = Lamp(W); RECESS[0] = 0.; build_headlamp(K); RECESS[0] = 1.

    # ---- grille bars
    bar = lambda z, a, c, n, d: V.slab("Grille_Bars", "Gloss", W, [[(y(v, z)[0] if v else 0, z - .0045), (y(v, z)[0] if v else 0, z + .0045)] for v in np.linspace(a, c, n)], -.010, d)
    for z in (.640, .675, .710, .745): bar(z, 0, .424 + (z - .605) * .21, 5, -.044)
    for z in (.414, .451, .488, .525): bar(z, 0, .350 + (z - .377) * .33, 5, -.044)
    bar(.397, .508, .785, 4, -.034)
    # ---- tail lamps: one thin line across the car that hooks back under each lamp
    W = WT; y, x = W.y, W.x; fl = -.010
    V.line("Taillight_LED", "TailLED", W, [(0, 1.016)] + [y(v, LIP_T(v) - .030) for v in (.15, .30, .45, .58, .70, .80)] + [x(-.872, .950), x(-.822, .900), x(-.818, .874)] + [y(v, BUMP_T(v) + .040) for v in (.80, .72, .655)], .017, -.001, fl, corner=.022)
    V.panel("Taillight_Lens", "TailLens", W, [y(.695, BUMP_T(.695) + .062), x(-.860, .902), x(-.885, .938), y(.695, LIP_T(.695) - .052)], -.004, fl, n=6)
    V.panel("Reverse_Light", "LampClear", W, [y(.560, .926), y(.648, .908), y(.648, LIP_T(.65) - .058), y(.520, LIP_T(.52) - .058)], -.004, fl, n=4)
    for o in [o for o in S.COL.objects if o not in made and o.name != "Headlight_Lens"]: twin(o)


def build_details():
    for x, z in HANDLES:                        # pull bar over a dark cup
        w = float(land([[x, .9, z]], "y")[0, 1]); S.rbox("Door_Handles", "Paint", (.172, .016, .028), (x, w + .016, z + .003), bevel=.007, seg=1, mirror=True)
        for d in (-.076, .076): S.rbox("Door_Handles", "Paint", (.018, .024, .024), (x + d, w + .002, z + .003), bevel=0, mirror=True)
    def house(p):                               # flat at the back, lower and swept back toward the tip
        p = p.copy(); t = p.y / .118; p.z *= 1 - .20 * max(t, 0) ** 2; p.x = max(p.x - .022 * max(t, 0) ** 2 if p.x > 0 else p.x, -.046); return p
    o = blob("Mirrors", "Gloss", (.145, .226, .136), (2.140, .955, 1.090), 3.8, shape=house); twin(o)
    S.rbox("Mirrors", "Gloss", (.070, .100, .046), (2.172, .858, 1.034), rot=(.22, 0, 0), bevel=.012, seg=1, mirror=True)
    S.rbox("Mirror_Glass", "Chrome", (.006, .180, .092), (2.0935, .952, 1.090), bevel=0, mirror=True)
    S.rbox("Plate", "PlateWhite", (.006, .305, .152), (-1.066, 0, .604), bevel=0); S.rbox("Plate_Frame", "Gloss", (.006, .322, .169), (-1.063, 0, .604), bevel=0)
    for s in (1, -1):                           # exhaust outlets
        g = S.lathe([(.034, .13), (.034, .0), (.037, -.004), (.041, .0), (.041, .13)], 16); g.transform(Matrix.Translation((-1.028, s * .56, .332)) @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Diagonal((1.25, 1, .95, 1))); S.add("Exhaust", "Steel", g, 40)
    # fuel door, left side only
    c = [(.030 + .078 * math.copysign(abs(math.cos(a)) ** .55, math.cos(a)), .958 + .066 * math.copysign(abs(math.sin(a)) ** .55, math.sin(a)) - .02 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 28, endpoint=False)]
    b = bmesh.new(); g = []
    for k, d in ((1, .0010), (.955, .0010)):
        p = np.array([(.030 + (x - .030) * k, .93, .958 + (z - .958) * k) for x, z in c]); p = land(p, "y"); p += slope(p, field) * d; g.append([b.verts.new(q) for q in p])
    for i in range(28): b.faces.new((g[0][i], g[0][(i + 1) % 28], g[1][(i + 1) % 28], g[1][i]))
    b.normal_update(); fs = list(b.faces)
    if fs[0].normal.y < 0: bmesh.ops.reverse_faces(b, faces=fs)
    S.add("Fuel_Door_Gap", "Trim", b, 35)

# ---------------------------------------------------------------- police gear and cabin
def loft(name, material, rings, cap=True, smooth=35, face=None):
    """Closed rings of points joined up. With face (a point), an open skin turned toward it instead of a solid."""
    b = bmesh.new(); R = [[b.verts.new(p) for p in r] for r in rings]; n = len(R[0]); solid = face is None
    for u, v in zip(R, R[1:]):
        for i in range(n if solid else n - 1): b.faces.new((u[i], u[(i + 1) % n], v[(i + 1) % n], v[i]))
    if cap and solid: b.faces.new(R[0]); b.faces.new(R[-1])
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
    if not solid:
        b.normal_update(); c = Vector(face)
        if sum(f.normal.dot(c - f.calc_center_median()) * f.calc_area() for f in b.faces) < 0: bmesh.ops.reverse_faces(b, faces=b.faces[:])
    return S.add(name, material, b, smooth)

def tube(name, material, path, a, b=None, n=12, power=2.0, ref=(0, 1, 0), smooth=40):
    """Tube along a path: a = half width along ref, b = half width across it."""
    P = [Vector(p) for p in path]; b = b or a; q = lambda v: math.copysign(abs(v) ** (2 / power), v); R = []
    for i, p in enumerate(P):
        t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized(); u = (Vector(ref) - t * t.dot(Vector(ref))).normalized(); w = t.cross(u)
        R.append([p + u * a * q(math.cos(k)) + w * b * q(math.sin(k)) for k in (2 * math.pi * (j + .5) / n for j in range(n))])
    return loft(name, material, R, smooth=smooth)

def box(name, material, size, loc, rot=(0, 0, 0), bevel=0, seg=1): S.rbox(name, material, size, loc, rot=rot, bevel=bevel, seg=seg)

BAR_X, BAR_W, BAR_Z = 1.13, .60, 1.491                 # lightbar: middle, half width, underside (the roof crown is at 1.480)
def bar_mid(y): return BAR_X - .045 * (abs(y) / BAR_W) ** 2            # swept back a little toward the ends
def bar_deep(y): return .138 - .030 * float(step(np.array(abs(y)), .44, .60)) - .006 * abs(y) / BAR_W

def build_lightbar():
    """Black tray on two roof feet, three clear covers with dark seams, LED blocks in two rows behind them. Red on the driver's side."""
    ring = lambda y, k, z0, z1, r: [(bar_mid(y) + sx * (bar_deep(y) * k - (r if top else 0)), y, z) for sx, top, z in ((1, 0, z0), (1, 0, z1 - r), (1, 1, z1), (-1, 1, z1), (-1, 0, z1 - r), (-1, 0, z0))]
    ys = [-.600, -.575, -.44, -.22, 0, .22, .44, .575, .600]
    loft("Lightbar_Base", "Trim", [ring(y, .90 if abs(y) > .59 else 1.0, BAR_Z, BAR_Z + .016, .004) for y in ys])
    cover = lambda a, z1=0: [(bar_mid(a) + x, a, z) for x, z in [(bar_deep(a) * .985, BAR_Z + .016), (bar_deep(a) * .975, BAR_Z + .043), (bar_deep(a) * .90, BAR_Z + .055), (bar_deep(a) * .72, BAR_Z + .060), (-bar_deep(a) * .72, BAR_Z + .060), (-bar_deep(a) * .90, BAR_Z + .055), (-bar_deep(a) * .975, BAR_Z + .043), (-bar_deep(a) * .985, BAR_Z + .016)]]
    def end(a, k, dz):                              # outer end of a cover, pulled in and down for a soft corner
        return [(bar_mid(a) + (x - bar_mid(a)) * k, a, BAR_Z + .016 + (z - BAR_Z - .016) * dz) for x, _, z in cover(a)]
    loft("Lightbar_Cover", "BarGlass", [cover(y) for y in (-.196, 0, .196)], smooth=50)
    for s in (1, -1):
        loft("Lightbar_Cover", "BarGlass", [cover(s * .204), cover(s * .33), cover(s * .46), cover(s * .555), end(s * .585, .955, .95), end(s * .597, .86, .80)], smooth=50)
        loft("Lightbar_Base", "Trim", [[(bar_mid(.2) + (x - bar_mid(.2)) * 1.012, s * y, BAR_Z + .016 + (z - BAR_Z - .016) * 1.03) for x, _, z in cover(.2)] for y in (.1965, .2035)])
    # dark spine with lamps on both faces: five a side to the front, five to the back, one out of each end
    loft("Lightbar_Base", "Trim", [[(bar_mid(y) + x, y, BAR_Z + z) for x, z in ((.076, .016), (.076, .050), (-.076, .050), (-.076, .016))] for y in (-.545, -.30, 0, .30, .545)])
    pitch = .104
    for s in (1, -1):
        c = "Red" if s > 0 else "Blue"
        for k in range(5):
            y = s * (pitch * (k + .5) + .012 * (k > 1)); z = BAR_Z + .0335; yaw = -s * math.atan(.09 * abs(y) / BAR_W ** 2) * -1
            for f in (1, -1):
                x = bar_mid(y) + f * .081; clear = f > 0 and k == 1; w = .088
                box("Lightbar_Frames", "LampTrim", (.012, w, .031), (x, y, z), rot=(0, 0, yaw))
                for j in (-1, 0, 1): box("Lightbar_Clear" if clear else "Lightbar_" + c, "LampClear" if clear else "Light" + c, (.012, .024, .022), (x + f * .005, y + j * .0268, z), rot=(0, 0, yaw))
        box("Lightbar_" + c, "Light" + c, (.090, .012, .022), (bar_mid(.55), s * .551, BAR_Z + .0335))
        # foot: a plate on the gutter, a leg up to the tray
        y = .585; zr = lambda x, v: float(land(np.array([[x, v, 1.43]]), "z")[0, 2]); x0 = bar_mid(.55)
        loft("Lightbar_Feet", "Gloss", [[(x0 + sx * h, s * v, z) for sx, v, z in ((1, vi, zi), (1, vo, zo), (-1, vo, zo), (-1, vi, zi))] for h, vi, zi, vo, zo in
             ((.070, .50, zr(x0, .50) - .004, .625, zr(x0, .625) - .004), (.067, .50, zr(x0, .50) + .006, .622, zr(x0, .622) + .010), (.040, .50, BAR_Z - .012, .590, BAR_Z - .020), (.040, .50, BAR_Z + .002, .580, BAR_Z + .002))], smooth=30)

def build_push_bumper():
    """Two bowed uprights, a round cross tube, a flat lower bar and a slim light head, bolted to the chin. Clear of the headlamps."""
    Y = .365; up = spline([(3.972, .235), (3.992, .300), (4.000, .45), (4.000, .62), (3.990, .74), (3.955, .835), (3.905, .885)], 60)[[0, 1, 3, 8, 22, 34, 42, 47, 52, 56, 58, 59]]
    for s in (1, -1):
        R = []; n = 14
        for i, (x, z) in enumerate(up):
            t = up[min(i + 1, 11)] - up[max(i - 1, 0)]; t = t / np.linalg.norm(t); k = {0: .55, 1: .84, 11: .50, 10: .82}.get(i, 1.0); q = lambda v, e: math.copysign(abs(v) ** e, v)
            R.append([(x + t[1] * .040 * k * q(math.cos(a), .85), s * Y + .027 * k * q(math.sin(a), .85), z - t[0] * .040 * k * q(math.cos(a), .85)) for a in (2 * math.pi * (j + .5) / n for j in range(n))])
        loft("Push_Bumper", "Trim", R, smooth=45)
        for z, d in ((.300, .030), (.545, .024)):     # arms back to the car
            x = float(nose(np.array(Y), np.array(z))); box("Push_Bumper", "Trim", (4.0 - x + .05, .012, d * 2), ((4.0 + x - .05) / 2 - .005, s * (Y - .020), z))
        for z in (.40, .66):                          # rubber face strip ends
            pass
    tube("Push_Bumper", "Trim", [(3.990, -Y, .775), (3.990, Y, .775)], .023, n=12, ref=(0, 0, 1))
    tube("Push_Bumper", "Trim", [(4.000, -Y, .545), (4.000, Y, .545)], .030, .014, n=12, power=4, ref=(0, 0, 1))
    tube("Push_Bumper", "Trim", [(3.992, -Y, .318), (3.992, Y, .318)], .017, n=12, ref=(0, 0, 1))
    box("Push_Light_Box", "Gloss", (.034, .400, .036), (3.994, 0, .727), bevel=.005)
    for s, c in ((1, "Red"), (-1, "Blue")):
        box("Push_Light_Box", "Gloss", (.016, .014, .030), (3.990, s * .12, .752))
        for j in range(2):
            for k in range(3): box("Push_Light_" + c, "Light" + c, (.006, .0225, .019), (4.0125, s * (.055 + .088 * j + .0255 * (k - 1)), .727))

def build_spotlight():
    """Black ball-backed lamp on a short arm, driver's A-pillar."""
    p = land(np.array([[2.165, .715, 1.165]]), None)[0]; nrm = Vector(slope(np.array([p]), field, .01)[0]); p = Vector(p); lamp = Vector((2.285, .815, 1.265))
    box("Spotlight", "Gloss", (.062, .036, .022), p + nrm * .004, rot=nrm.to_track_quat("Z", "X").to_euler(), bevel=.005)
    tube("Spotlight_Arm", "Steel", [p + nrm * .008, p + nrm * .045, lamp + Vector((-.035, -.012, -.055))], .0095, n=8, ref=(1, 0, 0))
    turn = Matrix.Translation(lamp) @ Matrix.Rotation(-math.pi / 2 + .06, 4, "Z")
    b = S.lathe([(.0005, -.066), (.030, -.061), (.054, -.042), (.068, -.012), (.0715, .016), (.0715, .030), (.066, .034), (.0635, .027)], 20); b.transform(turn); S.add("Spotlight", "Gloss", b, 40)
    b = S.lathe([(.0005, .035), (.034, .0335), (.0645, .028)], 20); b.transform(turn); S.add("Spotlight_Glass", "Chrome", b, 40)

def build_small_gear():
    b = []                                            # shark fin at the back of the roof
    for h, x0, x1, t in ((-.006, -.080, .085, .027), (.022, -.076, .055, .020), (.046, -.071, .012, .011), (.056, -.068, -.018, .004)):
        b.append([(.66 + q, e * t, float(ROOF(.66 + (q if h < 0 else 0))) + h) for q, e in ((x0, -1), ((x0 + x1) / 2, -1), (x1, -.3), (x1, .3), ((x0 + x1) / 2, 1), (x0, 1))])
    loft("Roof_Antenna", "Gloss", b, smooth=40)
    for y0, y1, piv in ((.66, .06, .50), (.02, -.54, -.10)):            # wipers parked along the foot of the windshield
        foot = lambda y: np.interp(abs(y), [0, .40, .66, .78], [2.585, 2.515, 2.415, 2.36])
        at = lambda y, up, d: (lambda q: Vector(q) + Vector(slope(np.array([q]), field, .02)[0]) * d)(land(np.array([[foot(y) - up, y, 1.12]]), "z")[0])
        tube("Wipers", "Trim", [at(y, .045 + .05 * (y0 - y) / (y0 - y1), .007) for y in np.linspace(y0, y1, 6)], .004, .007, n=4, ref=(1, 0, .5))
        tube("Wipers", "Trim", [at(piv, -.030, .010), at(piv - .03, .010, .020), at((y0 + y1) / 2, .070, .016)], .008, .005, n=4, ref=(1, 0, .5))
    # warning lights on the shelf inside the back glass
    box("Deck_Light_Box", "Trim", (.050, .86, .036), (-.135, 0, 1.150), rot=(0, 0, 0)); box("Deck_Light_Box", "Trim", (.03, .60, .04), (-.12, 0, 1.118))
    for s, c in ((1, "Red"), (-1, "Blue")):
        for k in range(4): box("Deck_Light_" + c, "Light" + c, (.008, .078, .022), (-.162, s * (.065 + .095 * k), 1.150))

def build_interior():
    """Everything you can make out through the glass, plus a closed tub and lining so no daylight shows through the far side."""
    I_ = lambda *a, **k: loft("Interior", "Interior", *a, **k); bx = lambda *a, **k: box("Interior", "Interior", *a, **k); mid = (1.3, 0, 1.0)
    inn = lambda x, z, d: float(land(np.array([[x, .9, z]]), "y")[0, 1]) - d
    for s in (1, -1):                                 # floor, door cards, sill up to the glass
        rows = []
        for x in (.12, .30, .46, .50, 1.0, 1.6, 2.2, 2.56):
            e = float(EDGE(x)); w = .49 if x < .48 else .70; z = .80 if x < .48 else .42
            rows.append([(x, 0, .300), (x, s * w, .300), (x, s * w, z - .02), (x, s * (inn(x, z, .075) if x < .48 else inn(x, z, .085)), z), (x, s * inn(x, e - .05, .060), e - .05), (x, s * inn(x, e - .004, .016), e - .004)])
        I_(rows, face=mid)
        rows = []                                     # headliner down to the window tops
        for x in (.42, .62, .95, 1.4, 1.78, 1.90):
            zt = float(TOPLINE(x)); ye = float(land(np.array([[x, .7, zt]]), "y")[0, 1]); rows.append([(x, s * y, float(ROOF(x) - BOW(x) * (y / .6) ** 2) - .030) for y in (0, .30, .52)] + [(x, s * (ye - .020), zt + .004)])
        I_(rows, face=mid)
        surf = lambda x, z, d=.022: (lambda q: tuple((Vector(q) - Vector(slope(np.array([q]), field, .02)[0]) * d) * 1))(land(np.array([[x, .72, z]]), "y")[0])
        flip = lambda p: (p[0], p[1] * s, p[2])
        lo = lambda x: float(EDGE(x)) + .012
        I_([[flip(surf(x0, z)), flip(surf(x1, z))] for z, x0, x1 in ((lo(1.14), 1.085, 1.275), (1.20, 1.075, 1.23), (1.395, 1.045, 1.185))], face=mid)                  # B-pillar
        I_([[flip(surf(x, lo(x) + (t - lo(x)) * f)) for f in (0, .5, 1)] for x, t in ((-.36, 1.125), (-.10, 1.195), (.10, 1.255), (.225, 1.285))], face=mid)                 # behind the rear doors
        I_([[flip(surf(x, float(TOPLINE(x)) - .004)), flip(tuple(land(np.array([[x, y, 1.2]]), "z")[0] - np.array([0, .01, .022])))] for x, y in ((1.80, .60), (2.0, .665), (2.2, .72), (2.36, .765))], face=mid)       # A-pillar
    I_([[(x, y, z) for y in (-.74, 0, .74)] for x, z in ((.155, 1.085), (-.20, 1.100), (-.42, 1.098))], face=(0, 0, 2))             # shelf
    I_([[(x, y, z) for y in (-.82, 0, .82)] for x, z in ((.12, .30), (.12, 1.085))], face=mid); I_([[(x, y, z) for y in (-.80, 0, .80)] for x, z in ((2.56, .30), (2.54, .925))], face=mid)
    # dash: one profile across the car, raised over the gauges
    def dash(y):
        h = .030 * float(step(np.array(abs(y - .36)), .20, .12)); k = 1 - .05 * (abs(y) / .76) ** 4
        return [(x, y, z) for x, z in ((2.50, .93), (2.44, 1.000 * k), (2.22, (1.005 + h) * k), (2.135 - h * .9, (.985 + h) * k), (2.120 - h * .3, .950 * k), (2.155, .86), (2.125, .74), (2.20, .62), (2.50, .60))]
    I_([dash(y) for y in (-.775, -.55, -.10, .14, .22, .36, .50, .58, .775)])
    box("Interior_Screen", "Gloss", (.012, .215, .130), (2.128, 0, .895), rot=(0, -.12, 0)); box("Interior_Screen", "Gloss", (.010, .250, .075), (2.112, .36, .962), rot=(0, -.35, 0))
    # steering wheel
    c = Vector((1.925, .36, .905)); M = Matrix.Translation(c) @ Matrix.Rotation(-.40, 4, "Y"); R, n, m = .182, 18, 6
    b = bmesh.new(); g = [[b.verts.new(M @ Vector((.0165 * math.sin(2 * math.pi * j / m), (R + .0165 * math.cos(2 * math.pi * j / m)) * math.cos(2 * math.pi * i / n), (R + .0165 * math.cos(2 * math.pi * j / m)) * math.sin(2 * math.pi * i / n)))) for j in range(m)] for i in range(n)]
    for i in range(n):
        for j in range(m): b.faces.new((g[i][j], g[(i + 1) % n][j], g[(i + 1) % n][(j + 1) % m], g[i][(j + 1) % m]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Interior", "Interior", b, 50)
    bx((.045, .130, .105), c + Vector((.012, 0, 0)), rot=(0, -.40, 0), bevel=.018); bx((.016, .350, .030), c + Vector((.012, 0, .01)), rot=(0, -.40, 0)); bx((.016, .034, .165), c + Vector((-.018, 0, -.085)), rot=(0, -.40, 0))
    tube("Interior", "Interior", [c + Vector((.02, 0, -.005)), (2.20, .36, .80)], .034, n=8)
    # seats: side bolsters in the section, shoulders and lumbar in the outline
    def seat(y):
        sec = lambda w, t, b: [(-w, -t * .6), (-w * .62, -t), (w * .62, -t), (w, -t * .6), (w, b), (w * .80, b + .012), (w * .58, .0), (-w * .58, .0), (-w * .80, b + .012), (-w, b)]
        I_([[(x, y + u, z + v) for u, v in sec(w, .11, b)] for x, z, w, b in ((1.205, .575, .225, .015), (1.30, .572, .245, .045), (1.52, .590, .250, .045), (1.64, .600, .240, .025), (1.685, .570, .220, .005))])
        back = []
        for h, w, b, lean in ((.0, .215, .035, 0), (.14, .235, .055, .012), (.32, .240, .055, 0), (.47, .220, .038, -.008), (.545, .165, .012, -.012), (.565, .120, .0, -.022)):
            x = 1.262 - h * .36 + lean; back.append([(x + v, y + u, .600 + h) for u, v in sec(w, .105 - .05 * h, b)])
        I_(back); bx((.075, .250, .165), (1.035, y, 1.262), rot=(0, -.22, 0), bevel=.028, seg=2)
        for d in (-.06, .06): bx((.010, .010, .08), (1.052, y + d, 1.165), rot=(0, -.22, 0))
    seat(.36); seat(-.36)
    # console with the laptop turned to the driver
    I_([[(x, y, z) for y, z in ((-.105, .30), (-.095, t), (.095, t), (.105, .30))] for x, t in ((1.10, .64), (1.45, .66), (1.75, .63), (2.16, .72))])
    tube("Interior", "Interior", [(1.80, -.02, .60), (1.80, -.02, .79)], .018, n=8, ref=(1, 0, 0))
    T = Matrix.Translation((1.80, -.02, .800)) @ Matrix.Rotation(-.30, 4, "Z")
    for nm, mt, sz, at, r in (("Interior", "Interior", (.235, .325, .022), (0, 0, 0), 0), ("Interior", "Interior", (.014, .325, .220), (.150, 0, .108), .28), ("Interior_Screen", "Gloss", (.004, .300, .190), (.1405, 0, .110), .28)):
        E = (T @ Matrix.Translation(at) @ Matrix.Rotation(r, 4, "Y")); box(nm, mt, sz, E.to_translation(), rot=E.to_euler())
    # divider: steel kick panel, window frame and uprights
    bx((.022, 1.36, .50), (.905, 0, .60)); tube("Interior", "Interior", [(.905, -.70, .86), (.870, -.665, 1.22), (.850, -.56, 1.385), (.850, .56, 1.385), (.870, .665, 1.22), (.905, .70, .86)], .015, n=6, ref=(1, 0, 0))
    bx((.026, 1.40, .030), (.905, 0, .862)); bx((.020, .022, .52), (.880, 0, 1.12), rot=(0, -.10, 0))
    for y in (-.56, -.448, -.336, -.224, -.112, .112, .224, .336, .448, .56): bx((.007, .007, .52), (.880, y, 1.12 - .02 * (abs(y) > .5)), rot=(0, -.10, 0))
    # rear bench
    sec = lambda y, k: [(x, y, z) for x, z in ((.20, .42), (.70, .42), (.735, .50), (.70, .585 - k), (.48, .575 - k), (.36, .590 - k), (.290, .72), (.195, 1.00 - k), (.165, 1.07 - k), (.125, 1.06 - k), (.125, .42))]
    I_([sec(y, k) for y, k in ((-.66, .035), (-.60, .0), (-.36, .022), (-.10, .0), (.10, .0), (.36, .022), (.60, .0), (.66, .035))])

# ---------------------------------------------------------------- sheriff livery
SHERIFF_TRIM, SHERIFF_TRIM_LIFT, SHERIFF_STEP = .035, .0050, .045   # gold line round the slab: width, stand-off, spacing along it
TRIM_GEOMETRY = False                                    # the gold line is printed in the livery texture now
SHERIFF_KEEP, SHERIFF_LIFT = .22, .0030                   # share of the door skin triangles kept, and how far the slab stands off the paint
DOOR_F = ((.283, 2.370), (.48, 2.405), (.68, 2.424), (.85, 2.424), (1.10, 2.405))      # front door leading shut line, (z, x)
DOOR_R = ((.672, .300), (.745, .250), (.83, .212), (.93, .196), (1.10, .176))          # rear door trailing shut line; below it the rear arch

def build_sheriff():
    """Livery_sheriff: both doors on each side, a copy of the door skin just off the paint, so the shut lines and the sill gap give it
    clean edges. The paint stays whole underneath, so cars on another livery lose nothing when the game drops it. Then the gold trim."""
    body = next(o for o in S.COL.objects if o.name == "Body"); me = body.data; mw = body.matrix_world
    zf, xf = np.array(DOOR_F).T; zr, xr = np.array(DOOR_R).T; bm = bmesh.new(); vs = {}
    for f in me.polygons:
        c = mw @ f.center; x, y, z = c; n = (mw.to_3x3() @ f.normal).normalized()
        if y < 0 or abs(n.y) < .25 or z < .282 or z > EDGE(x) + .05: continue        # half; put() mirrors it
        if not (x < np.interp(z, zf, xf) and (x > np.interp(z, zr, xr) if z > .672 else x > .30)): continue
        for v in f.vertices:
            if v not in vs: vs[v] = bm.verts.new(mw @ me.vertices[v].co)
        bm.faces.new([vs[v] for v in f.vertices])
    # square the top front corner: no mirror sail, nothing past the end of the shut line
    for co, no, pick in (((2.401, 0, 0), (1, 0, 0), lambda c: c.z > .975), ((0, 0, 1.013), (0, 0, 1), lambda c: c.x > 2.1)):
        co, no = Vector(co), Vector(no); fs = [f for f in bm.faces if pick(f.calc_center_median())]
        bmesh.ops.bisect_plane(bm, geom=fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts}), plane_co=co, plane_no=no)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if pick(f.calc_center_median()) and (f.calc_center_median() - co).dot(no) > 0], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS"); bm.verts.index_update()
    ring = door_ring(bm); P, F = [tuple(v.co) for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces]; bm.free()
    P, F = thin(P, F, SHERIFF_KEEP)
    tree = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get()); cn = np.array([c.vector[:] for c in me.corner_normals])
    def onto(p, lift):                                           # back onto the skin, then out along its smooth normal
        loc, _, fi, _ = tree.find_nearest(Vector(p)); f = me.polygons[fi]; L = list(f.loop_indices)
        w = interpolate.poly_3d_calc([mw @ me.vertices[me.loops[l].vertex_index].co for l in L], loc)
        m = sum((Vector(cn[l]) * k for l, k in zip(L, w)), Vector()).normalized(); return loc + m * lift, m
    def cast(p, way, lift):                                      # first hit of the body along a ray, then out along its smooth normal
        loc, _, fi, _ = tree.ray_cast(Vector(p), Vector(way)); assert loc is not None, f"no body at {p}"; f = me.polygons[fi]; L = list(f.loop_indices)
        w = interpolate.poly_3d_calc([mw @ me.vertices[me.loops[l].vertex_index].co for l in L], loc)
        m = sum((Vector(cn[l]) * k for l, k in zip(L, w)), Vector()).normalized(); return loc + m * lift, m
    P, N = zip(*[onto(p, SHERIFF_LIFT) for p in P])
    o = put("Livery_Sheriff", "LiverySheriff", [tuple(p) for p in P], [tuple(n) for n in N], F); uv_by_position(o, LIV.slab_uv)
    if TRIM_GEOMETRY: build_sheriff_trim(ring, onto, BVHTree.FromPolygons([tuple(p) for p in P], F))
    build_patches(onto, cast)


def uv_by_position(o, fn):
    """Give an object a UV layer from a function of its vertex positions (model metres)."""
    me = o.data; uv = me.uv_layers.new(name="UVMap"); P = np.array([v.co[:] for v in me.vertices]); lv = np.zeros(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", lv)
    uv.data.foreach_set("uv", fn(P)[lv].astype(np.float32).ravel())

def build_patches(onto, cast):
    """Small printed marks as thin skins hugging the paint, 2.5 mm up: fender line, DIAL 911 + flag on the rear quarters, SHERIFF on the trunk.
    The same texture set as the door slab; alpha cuts them out of the sheet. Each is a grid placed on the real surface."""
    LIFT = .0030
    def grid(x0, x1, z0, z1, nx, nz, axis, fixed):
        us, vs = np.linspace(0, 1, nx + 1), np.linspace(0, 1, nz + 1)
        pts = np.array([[x0 + (x1 - x0) * u, fixed, z0 + (z1 - z0) * v] if axis == "y" else [fixed, x0 + (x1 - x0) * u, z0 + (z1 - z0) * v] for v in vs for u in us])
        return land(pts, axis)
    for name, kind, spec, axis, fixed in (("Livery_Fender", "fender", (*LIV.PATCHES["fender"]["x"], *LIV.PATCHES["fender"]["z"], 48, 6), "y", .95), ("Livery_Quarter", "quarter", (*LIV.PATCHES["quarter"]["x"], *LIV.PATCHES["quarter"]["z"], 36, 6), "y", .95),
                                          ("Livery_Rear", "rear", (*LIV.PATCHES["rear"]["y"], *LIV.PATCHES["rear"]["z"], 32, 3), "x", -1.6)):
        x0, x1, z0, z1, nx, nz = spec; P = grid(x0, x1, z0, z1, nx, nz, axis, fixed)
        Q, N = zip(*[(cast(p, (1, 0, 0), LIFT) if kind == "rear" else onto(p, LIFT)) for p in P]); Qa, Na = np.array([tuple(q) for q in Q]), np.array([tuple(n) for n in N])
        F = [(j * (nx + 1) + i, j * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i) for j in range(nz) for i in range(nx)]
        f0 = F[len(F) // 2]; e = np.cross(Qa[f0[1]] - Qa[f0[0]], Qa[f0[3]] - Qa[f0[0]])     # winding must agree with the surface normal
        if e @ Na[f0[0]] < 0: F = [f[::-1] for f in F]
        if kind == "rear":                                      # one piece across the middle, so no mirror
            me = bpy.data.meshes.new(name); me.from_pydata([tuple(q) for q in Qa], [], F); a = me.attributes.new("custom_normal", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", Na.astype(np.float32).ravel())
            me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.materials.append(S.mat("LiveryPatch")); o = bpy.data.objects.new(name, me); S.COL.objects.link(o)
        else:
            o = put(name, "LiveryPatch", [tuple(q) for q in Qa], [tuple(n) for n in Na], F)
        uv_by_position(o, lambda P, k=kind: LIV.patch_uv(k, P))

def door_ring(bm):
    """The outside edge of the two doors as one loop round both, counter-clockwise in x-z, with the shut line between them left out."""
    from collections import defaultdict
    nb = defaultdict(list)
    for e in bm.edges:
        if e.is_boundary: a, b = e.verts; nb[a].append(b); nb[b].append(a)
    loops, seen = [], set()
    for s0 in nb:
        if s0 in seen: continue
        L, prev, cur = [s0], None, s0; seen.add(s0)
        while True:
            nxt = [v for v in nb[cur] if v != prev and v not in seen]
            if not nxt: break
            prev, cur = cur, nxt[0]; L.append(cur); seen.add(cur)
        loops.append([v.co.copy() for v in L])
    area = lambda L: sum(a.x * b.z - b.x * a.z for a, b in zip(L, L[1:] + L[:1])) / 2
    outer = max(loops, key=lambda L: abs(area(L))); outer = outer if area(outer) > 0 else outer[::-1]     # one loop: the shut line only notches it
    zg, xg = np.array([(.283, 1.222), (.70, 1.212), (1.10, 1.180)]).T
    return [p for p in outer if abs(p.x - float(np.interp(p.z, zg, xg))) > .02            # the trim bridges the shut line
            and not (2.37 < p.x < 2.399 and .985 < p.z < 1.010)]                             # and the rounded end of the front shut line


def build_sheriff_trim(ring, onto, slab):
    """LiveryTrim_sheriff: a gold line round the two doors together. Where the slab meets the glass and the rear arch there is no navy
    to sit on, so the line runs just inside the slab edge the whole way round, which keeps the corners square. It sits above the slab."""
    xz = lambda p: np.array((p.x, p.z)); clean = []
    for p in ring:                                               # drop near-duplicates
        if not clean or (p - clean[-1]).length > .006: clean.append(p)
    ring = clean if (clean[0] - clean[-1]).length > .006 else clean[:-1]; n = len(ring)
    def dp(L, tol=.0015):                                        # Douglas-Peucker in 3D: keeps the creases and the curve, drops the rest
        keep = [0, len(L) - 1]; st = [(0, len(L) - 1)]
        while st:
            a, b = st.pop(); ab = L[b] - L[a]; best, k = 0, None
            for i in range(a + 1, b):
                t = min(max((L[i] - L[a]).dot(ab) / max(ab.length_squared, 1e-12), 0), 1); d = (L[i] - (L[a] + ab * t)).length
                if d > best: best, k = d, i
            if k is not None and best > tol: keep.append(k); st += [(a, k), (k, b)]
        return [L[i] for i in sorted(keep)]
    i0 = min(range(n), key=lambda i: ring[i].x + ring[i].z)          # start at a corner so the loop's ends are fixed
    ring = dp(ring[i0:] + ring[:i0] + [ring[i0]])[:-1]; n = len(ring)
    def turn(i, d=.015):                                         # direction change at i, judged over a little length either side
        a = next(ring[(i - k) % n] for k in range(1, n) if (ring[i] - ring[(i - k) % n]).length > d); b = next(ring[(i + k) % n] for k in range(1, n) if (ring[(i + k) % n] - ring[i]).length > d)
        u, v = xz(ring[i]) - xz(a), xz(b) - xz(ring[i]); return np.dot(u, v) / (np.linalg.norm(u) * np.linalg.norm(v))
    corner = []
    for i in range(n):
        if turn(i) < .80 and (not corner or (ring[i] - ring[corner[-1]]).length > .03): corner.append(i)
    out, kind = [], []
    for i in range(n):                                           # the simplified edge, long runs split
        p, q = ring[i], ring[(i + 1) % n]; m = max(1, int(math.ceil((q - p).length / SHERIFF_STEP)))
        for k in range(m): out.append(p.lerp(q, k / m)); kind.append(k == 0 and i in corner)
    n = len(out); base = []
    for i, p in enumerate(out):
        a, b = xz(p) - xz(out[i - 1]), xz(out[(i + 1) % n]) - xz(p)
        if kind[i]:                                              # corner: mitre
            na, nb_ = [np.array((-v[1], v[0])) / np.linalg.norm(v) for v in (a, b)]; m = na + nb_; m /= np.linalg.norm(m); k = SHERIFF_TRIM / max(np.dot(m, na), .6)
        else:
            t = a + b; m = np.array((-t[1], t[0])) / np.linalg.norm(t); k = SHERIFF_TRIM
        base.append(p + Vector((m[0] * k, 0, m[1] * k)))
    for _ in range(6):                                           # inside a tight corner the inner edge folds over: pull those points together
        for i in range(n):
            j = (i + 1) % n
            if np.dot(xz(base[j]) - xz(base[i]), xz(out[j]) - xz(out[i])) <= 0: base[i] = base[j] = (base[i] + base[j]) / 2
    base = [[onto(p, 0), onto(q, 0)] for p, q in zip(out, base)]
    def above(c, nn):                                            # how far the thinned slab stands off the skin here
        h = slab.ray_cast(c + nn * .05, -nn, .06); return .05 - h[3] if h[0] is not None else 0
    tall = [max(above(c, nn) for c, nn in pair) for pair in base]
    P, N = [], []
    for i, pair in enumerate(base):
        lift = max(SHERIFF_TRIM_LIFT, max(tall[i - 1], tall[i], tall[(i + 1) % n]) + .0015)
        for c, nn in pair: P.append(tuple(c + nn * lift)); N.append(tuple(nn))
    F = [(2 * i, 2 * ((i + 1) % n), 2 * ((i + 1) % n) + 1, 2 * i + 1) for i in range(n)]
    f0 = F[len(F) // 3]; e = (Vector(P[f0[1]]) - Vector(P[f0[0]])).cross(Vector(P[f0[3]]) - Vector(P[f0[0]]))
    if e.y < 0: F = [f[::-1] for f in F]
    put("LiveryTrim_Sheriff", "LiveryTrimSheriff", P, N, F)


def thin(P, F, keep):
    """Collapse-decimate a patch to a share of its triangles; the open edges (shut lines) are held."""
    me = bpy.data.meshes.new("thin"); me.from_pydata(P, [], F); o = bpy.data.objects.new("thin", me); bpy.context.scene.collection.objects.link(o)
    m = o.modifiers.new("d", "DECIMATE"); m.ratio = keep; m.use_collapse_triangulate = True
    dg = bpy.context.evaluated_depsgraph_get(); e = o.evaluated_get(dg).to_mesh()
    P, F = [tuple(v.co) for v in e.vertices], [tuple(p.vertices) for p in e.polygons]; o.evaluated_get(dg).to_mesh_clear(); bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
    return P, F

def join_parts():
    """One object per name."""
    g = {}
    for o in list(S.COL.objects): g.setdefault(o.name.split(".")[0], []).append(o)
    for n, L in g.items():
        if len(L) < 2 or n.startswith("Wheel_"): continue
        b = bmesh.new()
        for o in L: b.from_mesh(o.data)
        me = bpy.data.meshes.new(n); b.to_mesh(me); b.free(); me.materials.append(L[0].data.materials[0]); me.set_sharp_from_angle(angle=math.radians(35))
        for o in L: bpy.data.objects.remove(o, do_unlink=True)
        S.COL.objects.link(bpy.data.objects.new(n, me))

def build_all():
    c = bpy.data.collections.get(COLL) or bpy.data.collections.new(COLL)
    if c.name not in bpy.context.scene.collection.children: bpy.context.scene.collection.children.link(c)
    for o in list(c.objects): bpy.data.objects.remove(o, do_unlink=True)
    S.COL = c
    S.MATS.update({"Paint": ((.88, .88, .88), 0, .20), "Glass": ((.022, .027, .032), 0, .06), "Gloss": ((.009, .009, .010), 0, .22), "Reflector": ((.55, .012, .012), 0, .18),
                   "BarGlass": ((.5, .5, .52), 0, .05), "Interior": ((.085, .085, .09), 0, .7), "LampTrim": ((.30, .30, .31), .7, .30), "LampLens": ((.62, .65, .68), .2, .10), "LampClear": ((.34, .35, .37), .2, .15), "HeadLED": ((.80, .82, .85), 0, .2), "TailLED": ((.85, .005, .005), 0, .2), "TailLens": ((.20, .004, .006), 0, .08),
                   "PlateWhite": ((.72, .74, .78), 0, .35), "LampGlass": ((.05, .05, .055), 0, .03), "LampChrome": ((.60, .61, .63), 1, .20), "Steel": ((.30, .30, .31), .9, .30), "Grille": ((.010, .010, .011), 0, .6)}); S.GLOW.update({"HeadLED": .55, "TailLED": .15}); S.MATS["Rim"] = ((.020, .020, .021), .5, .26)
    S.MATS["LiveryPatch"] = ((.80, .80, .80), 0, .30)
    S.MATS["LiverySheriff"] = ((.80, .80, .80), 0, .20)               # door slab; the game paints it with the accent
    S.MATS["LiveryTrimSheriff"] = ((.584, .372, .042), .35, .30)      # gold line round it, 201 164 58
    build_body(); build_lamps(); build_details(); build_lightbar(); build_push_bumper(); build_spotlight(); build_small_gear(); build_interior(); join_parts(); build_sheriff(); glass_look(); build_wheels()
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
    bg = next(k for k in w.node_tree.nodes if k.type == "BACKGROUND"); bg.inputs[0].default_value = (.62, .64, .67, 1); bg.inputs[1].default_value = .45 if not dark else .55
    if dark:                                    # bright horizon fading to a darker sky, so black paint shows its shape
        t = w.node_tree; c = t.nodes.new("ShaderNodeTexCoord"); z = t.nodes.new("ShaderNodeSeparateXYZ"); r = t.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].position = .50; r.color_ramp.elements[1].position = .72
        r.color_ramp.elements[0].color = (1, 1, 1, 1); r.color_ramp.elements[1].color = (.12, .13, .15, 1); m = t.nodes.new("ShaderNodeMapRange"); m.inputs[1].default_value = -1
        t.links.new(c.outputs["Generated"], z.inputs[0]); t.links.new(z.outputs["Z"], m.inputs[0]); t.links.new(m.outputs[0], r.inputs[0]); t.links.new(r.outputs[0], bg.inputs[0])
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
    if "--sheriff" in sys.argv:                  # navy car, white doors
        for n, c in (("Paint", (.0, .021, .091)), ("LiverySheriff", (.80, .80, .80)), ("LiveryTrimSheriff", (.584, .372, .042))): next(k for k in S.mat(n).node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (*c, 1)
    return cam

VIEWS = {"cu_bar": ((4.6, 2.7, 2.25), (1.12, 0, 1.50), 120, (1200, 620)), "cu_bar_rear": ((-2.6, 2.2, 2.3), (1.05, 0, 1.49), 115, (1200, 620)), "cu_push": ((6.6, 1.7, 1.15), (3.95, .02, .56), 105, (1200, 800)), "cu_in": ((5.2, 1.9, 2.0), (1.55, .0, .98), 120, (1200, 760)), "cu_in_side": ((2.6, 4.2, 1.45), (1.35, .2, 1.0), 85, (1200, 760)), "cu_in_rear": ((-3.2, .9, 1.85), (.6, 0, 1.08), 115, (1200, 760)), "cu_spot": ((4.4, 2.4, 1.9), (2.35, .74, 1.10), 120, (1000, 700)), "lamp34": ((9.1, 3.45, 1.55), (3.70, .66, .705), 250, (1000, 560)),     "inner": ((7.2, 1.5, 1.0), (3.82, .47, .66), 420, (1000, 560)), "lip": ((6.4, 1.6, 1.5), (3.70, .70, .80), 260, (1000, 560)), "lamp_front": ((9.7, .70, .95), (3.7, .70, .705), 260, (1000, 560)), "lamp_side": ((3.60, 7.0, 1.0), (3.60, .9, .70), 260, (1000, 560)), "cu_c": ((6.0, 2.6, 1.15), (3.60, .62, .66), 110, (1200, 800)), "cu_q": ((-2.9, 3.6, 1.9), (-.40, .72, 1.04), 100, (1200, 800)), "side": ((1.29, -21.4, 1.7), (1.29, 0, .80), 135, (1200, 560)), "front": ((11.5, 0, 1.46), (3.0, 0, .80), 105, (1200, 840)), "rear": ((-7.3, 0, 1.75), (0, 0, .80), 88, (1200, 840)),
         "front34": ((9.0, 4.6, 1.75), (1.75, 0, .66), 60, (1200, 660)), "rear34": ((-5.6, 5.2, 1.85), (1.0, 0, .66), 47, (1200, 660)),
         "high": ((7.6, 7.6, 5.2), (1.5, 0, .6), 62, (1200, 720)), "top": ((1.45, 0, 24), (1.451, 0, 0), 150, (1200, 560)), "cu_tail": ((-3.9, 2.4, 1.35), (-.85, .35, .75), 62, (1200, 800)), "cu_nose": ((6.9, 2.6, 1.25), (3.4, .42, .60), 62, (1200, 800)), "cu_door": ((3.6, 5.0, 1.5), (1.9, .8, .8), 80, (1200, 700)),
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
        shoot(names, a[0], dark)
