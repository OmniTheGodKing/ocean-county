"""Danton Mesa Pursuit v3: original police SUV in the proportions of a 2021 to 2024 Dodge Durango Pursuit. Body, lamps, grille, glass, wheels and trim.

How the body is made (nothing is shared with danton_mesa.py):
  1. MASTER SURFACES. Six large cubic B-spline patches with a few widely spaced control points: side, tail, nose, cabin top
     (roof running into windshield), hood deck with its bevels, and one refinement net for the scoop low on the doors. Cubic
     B-splines are curvature continuous and can't overshoot their control points, so a patch has no ripples to begin with.
  2. FILLETS. Neighbouring patches meet in curvature-continuous fillets of limited width. Outside the fillet each patch is untouched.
  3. PANELS. Feature lines (belt, seams, arch lips, window, lamp and grille openings) are curves on that surface. Every panel is a
     hand laid set of four-sided blocks between those curves, so openings are part of the topology, all quads, nothing cut.
     Vertices sit exactly on the master surface and carry its normal, so highlights run straight across panel gaps.
  4. Each panel edge is pulled back 2.25 mm, rounded and returned inward: gaps are real, 4.5 mm, over a dark backing.

x forward from the rear axle, y left, z up, metres.
  blender -b --factory-startup --python tools/blender/danton_mesa_v3.py -- build|check|render [args]

Notes (state after gate D):
- Axes: x forward from the rear axle, y left, z up, metres. lines(), the nets and every from_side/from_rear height are PHOTO heights. build()
  drops everything except the wheels by RIDE at the very end, so finished height = photo height - RIDE.
- Police gear, cabin, underbody and livery sheets: danton_mesa_gear.py (called from build(); --bare leaves them out). Livery art: mesa_livery.py.
- Part names, textures, .glb/.fbx and the review renders from the exported file: export_mesa.py. What the game needs: docs/previews/mesa_v3/HANDOFF.md.
- The baked paint normal map is OFF: it gave ragged highlights in gloss (--map turns it on). Paint keeps its UV sheet for dirt and shading.
- FINER panels are split once more because their facets showed. The door paint is coarse, the printed sheet over it is fine (SMOOTH in the gear file).
- Budget 55,000 with one wheel set: 54.7k used. Run: -- build, or -- render <folder> gloss|clay <view ...>. Add a time limit to every run.
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)

WB, TIRE_R, TRACK_F, TRACK_R = 3.043, .3880, 1.643, 1.648           # wheelbase 119.8 in (Stellantis Fleet 2023 Pursuit sheet). Track 20 mm over the sheet, tire 6 mm over, rim 20 in look: by eye from k1 and k3
RIDE = .042                                                          # the body is drawn in photo heights, then dropped this much onto the wheels


# ---------------------------------------------------------------- B-splines
def knots(c):
    """Clamped cubic knots whose Greville points fall near the given control abscissae."""
    c = np.asarray(c, float); n = len(c); return np.concatenate([[c[0]] * 4, [(c[i - 1] + c[i] + c[i + 1]) / 3 for i in range(2, n - 2)], [c[-1]] * 4])


def greville(t): return np.array([t[i + 1:i + 4].mean() for i in range(len(t) - 4)])


def basis(t, x):
    """(len x, n) matrix of cubic basis values, linear beyond the ends."""
    x = np.asarray(x, float); n = len(t) - 4; lo, hi = t[3], t[n]; u = np.clip(x, lo, hi)
    def B(u):
        k = np.clip(np.searchsorted(t, u, "right") - 1, 3, n - 1); N = np.zeros((len(u), n + 4)); r = np.arange(len(u)); N[r, k] = 1
        for d in range(1, 4):
            M = np.zeros_like(N)
            for j in range(4 + 0):
                i = k - d + j
                if j > d: break
                a = np.zeros(len(u)); i0 = i
                d1 = t[np.minimum(i0 + d, n + 3)] - t[i0]; d2 = t[np.minimum(i0 + d + 1, n + 3)] - t[np.minimum(i0 + 1, n + 3)]
                a += np.where(d1 > 1e-12, (u - t[i0]) / np.where(d1 > 1e-12, d1, 1), 0) * N[r, i0]
                a += np.where(d2 > 1e-12, (t[np.minimum(i0 + d + 1, n + 3)] - u) / np.where(d2 > 1e-12, d2, 1), 0) * N[r, i0 + 1]
                M[r, i0] = a
            N = M
        return N[:, :n]
    out = B(u); e = 1e-4; far = (x < lo) | (x > hi)
    if far.any():
        s = np.where(x < lo, 1, -1); out[far] += ((x - u)[:, None] * (B(u + s * e) - out) * s[:, None] / e)[far]
    return out


SPANS = {}


def local(t, x):
    """Same basis, as the four values that matter per point: (first index, weights (n, 4)). Span polynomials are worked out once."""
    k = t.tobytes()
    if k not in SPANS:
        n = len(t) - 4; e = np.unique(t[3:n + 1]); C = np.zeros((len(e) - 1, 4, 4)); I = np.zeros(len(e) - 1, int); s = np.array([.05, .35, .65, .95]); Q = np.linalg.inv(np.vander(s, 4, increasing=True))
        for i, (a, b) in enumerate(zip(e, e[1:])): v = basis(t, a + (b - a) * s); I[i] = np.searchsorted(t, a, "right") - 4; C[i] = Q @ v[:, I[i]:I[i] + 4]
        SPANS[k] = e, I, C
    e, I, C = SPANS[k]; i = np.clip(np.searchsorted(e, x, "right") - 1, 0, len(I) - 1); w = e[i + 1] - e[i]; u = (np.clip(x, e[0], e[-1]) - e[i]) / w; far = (x - np.clip(x, e[0], e[-1])) / w; c = C[i]; u, far = u[:, None], far[:, None]
    return I[i], c[:, 0] + u * (c[:, 1] + u * (c[:, 2] + u * c[:, 3])) + far * (c[:, 1] + u * (2 * c[:, 2] + 3 * u * c[:, 3]))


class Line:
    """Cubic B-spline y(x). The points are fitted at their own abscissae (fit=True) or used as control points."""
    def __init__(self, pts, fit=True):
        p = np.array(pts, float); self.t = knots(p[:, 0]); g = greville(self.t)
        self.c = np.linalg.solve(basis(self.t, p[:, 0]), p[:, 1]) if fit else np.interp(g, p[:, 0], p[:, 1])
    def __call__(self, x): x = np.asarray(x, float); i, w = local(self.t, x.ravel()); return (self.c[i[:, None] + np.arange(4)] * w).sum(1).reshape(x.shape)


class Net:
    """Tensor cubic B-spline w(u, v) from a small table of control points (rows = v)."""
    def __init__(self, u, v, table):
        self.tu, self.tv = knots(u), knots(v); gu, gv = greville(self.tu), greville(self.tv); T = np.array(table, float)
        T = np.stack([np.interp(gu, u, r) for r in T]); self.c = np.stack([np.interp(gv, v, T[:, j]) for j in range(T.shape[1])], 1); self.gu, self.gv = gu, gv
    def __call__(self, u, v):
        s = np.shape(u); i, a = local(self.tv, np.ravel(np.asarray(v, float))); j, b = local(self.tu, np.ravel(np.asarray(u, float))); q = np.arange(4); return np.einsum("ni,nij,nj->n", a, self.c[i[:, None, None] + q[:, None], j[:, None, None] + q], b).reshape(s)
    def pull(self, pts, lam=.02, w=None):
        """Move the control points as little and as evenly as possible so the patch passes near measured points (u, v, value)."""
        p = np.array(pts, float); A = np.einsum("ij,ik->ijk", basis(self.tv, p[:, 1]), basis(self.tu, p[:, 0])).reshape(len(p), -1); r = p[:, 2] - A @ self.c.ravel(); nv, nu = self.c.shape; R = []
        for i in range(nv):
            for j in range(nu):
                for di, dj in ((1, 0), (0, 1)):
                    if 0 < i * di + j * dj and i + di < nv and j + dj < nu:
                        q = np.zeros((nv, nu)); q[i, j] = -2; q[i - di, j - dj] = q[i + di, j + dj] = 1; R.append(q.ravel())
                q = np.zeros((nv, nu)); q[i, j] = .12; R.append(q.ravel())
        M = np.vstack([A, np.array(R) * lam]); d = np.linalg.lstsq(M, np.r_[r, np.zeros(len(R))], rcond=None)[0]; self.c += d.reshape(nv, nu); return r, p[:, 2] - A @ self.c.ravel()


def step(v, a, b): t = np.clip((v - a) / (b - a), 0, 1); return t ** 3 * (10 - 15 * t + 6 * t * t)


def smax(a, b, k):
    """The larger of two, with a curvature-continuous fillet where they are within k of each other."""
    h = np.maximum(k - np.abs(a - b), 0) / k; return np.maximum(a, b) + h ** 3 * (k / 6)


def smin(a, b, k): return -smax(-a, -b, k)


# ---------------------------------------------------------------- master surfaces
SX = [-1.15, -.75, -.35, .05, .5, 1.0, 1.5, 2.0, 2.45, 2.8, 3.15, 3.5, 4.0]
SZ = [.18, .40, .58, .76, .92, 1.01, 1.09, 1.18, 1.28, 1.40, 1.58, 1.80]
SIDE = Net(SX, SZ, [
    [.83, .860, .885, .885, .872, .868, .868, .868, .875, .888, .895, .865, .78],
    [.85, .890, .925, .925, .904, .900, .900, .900, .905, .930, .940, .905, .80],
    [.87, .920, .954, .954, .928, .922, .920, .920, .928, .952, .958, .935, .82],
    [.88, .938, .962, .962, .944, .939, .937, .936, .940, .958, .960, .945, .83],
    [.88, .938, .963, .964, .955, .951, .949, .948, .948, .955, .956, .940, .83],
    [.865, .928, .955, .957, .950, .947, .945, .943, .942, .943, .942, .922, .81],
    [.840, .903, .932, .936, .930, .928, .926, .923, .918, .915, .910, .885, .78],
    [.80, .865, .895, .903, .900, .899, .898, .894, .885, .875, .865, .835, .74],
    [.745, .806, .842, .855, .858, .860, .860, .854, .838, .82, .80, .77, .68],
    [.665, .730, .775, .796, .806, .813, .815, .808, .79, .76, .73, .70, .61],
    [.590, .657, .705, .730, .745, .752, .753, .745, .725, .69, .66, .62, .53],
    [.505, .570, .620, .648, .665, .673, .673, .663, .64, .60, .57, .53, .44]])
CAB = Line([(-1.3, 1.690), (-.68, 1.769), (-.3, 1.803), (.3, 1.818), (.9, 1.812), (1.3, 1.800), (1.65, 1.776), (1.92, 1.740), (2.13, 1.695), (2.30, 1.634), (2.47, 1.543), (2.65, 1.427), (2.80, 1.317), (3.1, 1.08), (3.5, .75)])
HOOD = Line([(2.3, 1.300), (2.6, 1.297), (2.85, 1.284), (3.09, 1.263), (3.27, 1.243), (3.45, 1.219), (3.63, 1.188), (3.80, 1.150), (4.1, 1.06)])
HCR = Line([(2.4, .035), (2.67, .045), (3.0, .075), (3.35, .095), (3.67, .110), (4.0, .12)])
BEV_Y = Line([(2.4, .64), (2.67, .712), (2.80, .750), (2.95, .750), (3.12, .724), (3.40, .650), (3.65, .540), (4.0, .36)])
BEV_X = Line([(-.3, 3.804), (0, 3.812), (.2, 3.808), (.3, 3.798), (.458, 3.752), (.56, 3.685), (.75, 3.55), (1.0, 3.36)])
DOME_Y = Line([(2.6, .120), (3.0, .112), (3.4, .095), (3.75, .085), (4.0, .08)])
TAIL = Net([0, .25, .48, .64, .76, .86, 1.0], [.20, .33, .43, .55, .68, .745, .785, .90, 1.05, 1.20, 1.29, 1.38, 1.52, 1.75], [[b + d * s for d in (0, .008, .030, .065, .135, .240, .46)] for b, s in (
    (-.88, 1.1), (-.985, 1.1), (-1.045, 1.05), (-1.075, 1), (-1.090, 1), (-1.085, 1), (-1.045, 1), (-1.040, 1), (-1.042, 1), (-1.040, 1), (-1.010, 1), (-.935, .95), (-.805, .9), (-.585, .9))])
NOSE = Net([0, .28, .50, .65, .79, .90, 1.02], [.18, .30, .38, .47, .60, .71, .785, .835, .89, .97, 1.05, 1.15], [
    [3.885, 3.870, 3.825, 3.770, 3.680, 3.560, 3.36],
    [3.960, 3.945, 3.900, 3.845, 3.755, 3.640, 3.44],
    [3.970, 3.955, 3.908, 3.855, 3.765, 3.650, 3.45],
    [3.990, 3.976, 3.932, 3.883, 3.795, 3.680, 3.48],
    [4.012, 3.998, 3.957, 3.910, 3.825, 3.710, 3.50],
    [4.010, 3.996, 3.955, 3.908, 3.822, 3.705, 3.50],
    [3.996, 3.982, 3.940, 3.890, 3.800, 3.685, 3.48],
    [3.965, 3.950, 3.905, 3.845, 3.750, 3.640, 3.44],
    [3.940, 3.925, 3.878, 3.805, 3.700, 3.590, 3.40],
    [3.922, 3.908, 3.862, 3.775, 3.660, 3.552, 3.37],
    [3.902, 3.888, 3.845, 3.755, 3.635, 3.525, 3.34],
    [3.875, 3.860, 3.815, 3.725, 3.605, 3.495, 3.31]])
MEAS = [(1.301, .433, .901), (2.388, .414, .902), (1.293, 1.252, .874), (2.367, 1.283, .834), (.367, 1.682, .692), (.333, 1.308, .827), (1.176, 1.686, .716), (1.190, 1.278, .859), (1.330, 1.681, .722), (1.390, 1.266, .857), (1.501, 1.101, .914), (.378, 1.138, .914),
        (-.592, 1.34, .752), (-.695, 1.219, .843), (-.299, .825, .958), (.176, .911, .960), (-.45, .508, .915), (3.462, .78, .955), (2.671, 1.275, .80), (3.14, 1.155, .88), (3.37, 1.125, .865), (2.93, 1.18, .875)]
FIT = SIDE.pull(MEAS, .25)
# (y, z, x) of the same kind of points on the nose and tail, a little proud where a fillet takes some away
NOSE.pull([(.514, 1.031, 3.885), (.48, 1.042, 3.905), (.589, .868, 3.812), (.90, .887, 3.600), (.924, .952, 3.560), (.641, .653, 3.925), (.861, .444, 3.790), (.581, .375, 3.885), (.529, .594, 3.962), (.288, .879, 3.937), (.94, .592, 3.625), (.891, .337, 3.665), (.831, 1.04, 3.665), (0, .325, 4.000), (.27, .325, 3.988), (.50, .322, 3.935), (.65, .323, 3.875), (.80, .326, 3.775), (0, .262, 3.965), (.5, .262, 3.90), (0, .385, 3.972), (0, .45, 3.99), (0, .60, 4.004), (.3, .60, 3.992), (0, .72, 4.0)], .25)
TAIL.pull([(.70, 1.241, -.988), (.685, 1.02, -.975), (.691, 1.347, -.928), (.594, 1.72, -.615), (.62, 1.664, -.652), (.583, .783, -1.020), (.561, .735, -1.080), (.723, .547, -.965), (.618, .600, -1.03), (0, .45, -1.06), (0, .60, -1.098), (0, .70, -1.098), (0, .90, -1.052), (0, 1.2, -1.05)], .25)


for _n in (NOSE, TAIL): _n.c[:, 0] = _n.c[:, 1] = _n.c[:, :2].mean(1)                                       # level across the centreline, so the halves meet without a point


# The side is two sheets: the wall and, above the shoulder crease, the sloping sheet that carries the glass. Their sections were worked out
# at the door seams and the rear arch from four photos at once (x, z, y). Widths over .90 are drawn in by up to 18 mm so the body meets the
# published 1.94 m, which leaves that much doubt about the absolute width.
def drawn(y): return y - .018 * step(y, .90, .97)


def ends(x): return step(x, .55, 1.10) * (1 - step(x, 1.55, 2.25))


def ledge(z, at=.745, rise=.045, a=.07, b=.245):
    """Crisp edge at height `at`, full depth `rise` higher, faded back into the surface between at + a and at + b."""
    return smin(smax(0 * z, (z - at) / rise, .16), 0 * z + 1, .5) * (1 - step(z - at, a, b))


def swoop(y): return .757 - .052 * step(y, .42, .62)                       # front bumper crease: level under the grille, dropping to the corner
def rear_line(x): return .808 - .040 * step(x, -.62, -.34)                  # rear bumper crease, dipping a little to the arch
def nose(y, z): return NOSE(y, z) - .014 * ledge(z, swoop(y), .050, .075, .26) * (1 - step(y, .50, .80))             # gone before the corner, so nothing kinks where nose and side meet
def tail(y, z): return TAIL(y, z) + .012 * ledge(z, .808, .045, .07, .22) * step(y, .40, .74)


SEC = {1.31: [(1.20, .923), (1.15, .944), (1.10, .957), (1.05, .964), (1.0, .968), (.95, .971), (.90, .976), (.85, .981), (.80, .986), (.745, .990), (.70, .985), (.65, .977), (.60, .966), (.55, .953), (.50, .936), (.45, .912)],
       2.43: [(1.10, .971), (1.05, .983), (1.0, .990), (.95, .993), (.90, .995), (.85, .995), (.80, .993), (.74, .989), (.70, .986), (.65, .981), (.60, .974), (.55, .962), (.50, .947), (.45, .928)],
       .166: [(1.20, .928), (1.15, .942), (1.10, .956), (1.05, .966), (1.0, .973), (.95, .977)]}
WALLP = [(x, z, drawn(y)) for x, q in SEC.items() for z, y in q] + [(x, z, drawn(y)) for x, z, y in ((.279, .85, .984), (.34, .80, .982), (.392, .74, .979), (.42, .70, .973), (.448, .65, .962), (.469, .60, .951), (.487, .55, .942), (.502, .50, .933), (.514, .45, .924), (-.312, .80, .955), (-.364, .74, .950), (-.415, .65, .935), (-.432, .60, .926), (-.442, .55, .920))] + [
    (3.045, .93, .970), (2.80, .86, .971), (3.30, .87, .966), (3.46, .78, .955), (2.56, .50, .930), (-.1, .925, .962), (-.35, 1.0, .950), (-.35, 1.18, .915), (-.764, .971, .846), (-.62, 1.0, .900), (-.62, 1.15, .878), (-.78, .60, .895), (-.78, .72, .895), (-1.0, .97, .74), (2.93, 1.18, .880), (3.14, 1.155, .885), (3.37, 1.125, .865), (2.67, 1.16, .920)]
HEADP = [(.166, 1.30, .842), (.166, 1.27, .869), (.166, 1.24, .897), (.166, 1.21, .926), (1.31, 1.262, .877), (1.31, 1.24, .893), (1.31, 1.20, .923), (2.42, 1.24, .884), (2.42, 1.20, .913), (2.42, 1.15, .948), (-.35, 1.25, .868), (-.35, 1.21, .905), (-.70, 1.222, .848), (-.558, 1.40, .738), (-.528, 1.44, .730), (-.497, 1.48, .721), (-.462, 1.52, .711), (-.425, 1.56, .700), (-.384, 1.59, .691), (-.60, 1.668, .622), (-.35, 1.70, .655), (-.75, 1.56, .655), (-1.1, 1.40, .66), (.75, 1.262, .872), (.75, 1.22, .910)] + [q for q in MEAS if q[1] > 1.262] + [(x, z, float(SIDE(x, z))) for x in SX if x > 0 for z in ((1.36, 1.44, 1.52, 1.60, 1.70, 1.78) if x < 2.6 else (1.10, 1.20, 1.28, 1.40, 1.55, 1.70))]
WZ, HZ = [.18, .34, .46, .57, .66, .745, .83, .92, 1.01, 1.10, 1.19, 1.30], [1.0, 1.14, 1.22, 1.30, 1.40, 1.58, 1.80]; _x = np.array(SX)
_s = np.interp(SX, [0, 1.3, 2.4, 2.8, 3.5], [.28, .30, .38, .0, .0]); _h = np.interp(SX, [.2, 1.3, 2.4, 2.8, 4], [.97, .72, .70, .55, .45])
WALL = Net(SX, WZ, [SIDE(_x, 0 * _x + (min(z, 1.10) if True else z)) * (_x < 2.6) + SIDE(_x, 0 * _x + z) * (_x >= 2.6) - _s * max(z - 1.10, 0) for z in WZ]); WALLFIT = WALL.pull(WALLP, .09)
HEAD = Net(SX, HZ, [SIDE(_x, 0 * _x + max(z, 1.30)) + _h * max(1.30 - z, 0) for z in HZ]); HEADFIT = HEAD.pull(HEADP, .06)


def side(x, z):
    k = .012 + .006 * step(x, .4, 1.4) + .055 * step(x, 1.9, 2.8) + .03 * (1 - step(x, -.75, -.35))
    return smin(WALL(x, z), HEAD(x, z), k) - .015 * ends(x) * ledge(z) - .012 * (1 - step(x, -.86, -.30)) * ledge(z, rear_line(x), .045, .07, .22)


def hood(x, y):
    h = HOOD(x) - HCR(x) * y * y; h = h + .013 * step(x, 2.90, 3.20) * (1 - step(y, DOME_Y(x) - .004, DOME_Y(x) + .018))
    yb, xb = BEV_Y(x), BEV_X(y); zb = HOOD(x) - HCR(x) * yb * yb
    h = smin(h, zb - .36 * (y - yb), .013)
    ze = HOOD(xb) - HCR(xb) * np.minimum(y, .8) ** 2
    return smin(h, ze - .86 * (x - xb), .030)


def cab(x, y): x, y = np.asarray(x, float), np.abs(np.asarray(y, float)); return CAB(x + .36 * y * y * step(x, .2, 1.8)) - .105 * y * y
def cab_normal(p): x, y = np.array([p[0]]), np.array([p[1]]); e = 1e-3; g = np.array([-(cab(x + e, y) - cab(x - e, y))[0] / (2 * e), -(cab(x, y + e) - cab(x, y - e))[0] / (2 * e), 1]); return g / np.linalg.norm(g)


def top(x, y):
    xs = x + .36 * y * y * step(x, .2, 1.8); c = CAB(xs) - .105 * y * y
    return smax(c, hood(x, y), .030 + .13 * step(y, .64, .80))


def unit(f, a, b, e=1e-3):
    """f(a, b) and the factor that turns a height error into a distance."""
    w = f(a, b); return w, 1 / np.sqrt(1 + ((f(a + e, b) - w) / e) ** 2 + ((f(a, b + e) - w) / e) ** 2)


def field(p):
    """Distance-like value, negative inside: the four faces joined by fillets."""
    p = np.asarray(p, float); x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    w, k = unit(side, x, z); s = (y - w) * k
    w, k = unit(top, x, y); t = (z - w) * k
    f = smax(s, t, .075 + .035 * step(x, 2.5, 3.1))
    w, k = unit(nose, np.minimum(y, 1.1), z); f = smax(f, (x - w) * k, .050 + .045 * (1 - step(z, .86, 1.0)))
    w, k = unit(tail, np.minimum(y, 1.1), z); return smax(f, (w - x) * k, .070 + .035 * (1 - step(z, .95, 1.12)))


def grad(p, e=5e-4):
    p = np.asarray(p, float); g = np.stack([field(p + d) - field(p - d) for d in np.eye(3) * e], -1) / (2 * e); return g


def normal(p): g = grad(p); return g / np.linalg.norm(g, axis=-1, keepdims=True)


def land(p, it=12):
    """Drop points onto the surface along its normal."""
    p = np.array(p, float)
    if not p.size: return p
    for _ in range(it):
        g = grad(p); d = field(p) / np.maximum((g * g).sum(-1), .05); p -= np.clip(d, -.05, .05)[..., None] * g
        if np.abs(d).max() < 2e-6: break
    return p


def cast(o, d, far=3.0):
    """First point of the body along rays from outside (o) in direction d (sphere tracing, the field is close to a distance)."""
    o, d = np.broadcast_arrays(np.asarray(o, float), np.asarray(d, float)); s = o.shape; o, d = o.reshape(-1, 3), d.reshape(-1, 3); t = np.zeros(len(o)); live = np.arange(len(o))
    for k in range(90):
        v = field(o[live] + d[live] * t[live, None]); t[live] += v * .85; live = live[(np.abs(v) > 1e-6) & (t[live] < far)]
        if not len(live): break
    out = o + d * t[:, None]; out[(t >= far)] = np.nan; out[live] = np.nan; return out.reshape(s)


def from_side(x, z): x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float)); return cast(np.stack([x, x * 0 + 1.3, z], -1), (0, -1, 0), 1.3)
def from_top(x, y): x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float)); return cast(np.stack([x, y, x * 0 + 2.1], -1), (0, 0, -1), 1.9)
def from_front(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 + 4.3, y, z], -1), (-1, 0, 0), 3.0)
def from_rear(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 - 1.4, y, z], -1), (1, 0, 0), 3.0)


# ---------------------------------------------------------------- curves and blocks
class Curve:
    """A feature line: smooth curve through a few 3D points, dropped onto the body."""
    def __init__(self, pts, drop=True, n=240):
        p = np.array(pts, float); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]; u = np.linspace(0, s[-1], n)
        q = np.stack([Line(np.stack([s, p[:, k]], 1))(u) if len(p) > 3 else np.interp(u, s, p[:, k]) for k in range(3)], 1)
        self.p = land(q) if drop else q; self.s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(self.p, axis=0), axis=1))]; self.s /= self.s[-1]
    def at(self, t): return np.stack([np.interp(t, self.s, self.p[:, k]) for k in range(3)], -1)
    def near(self, q): return float(self.s[np.argmin(((self.p - np.asarray(q, float)) ** 2).sum(1))])
    def seg(self, a, b, n, drop=True):
        """n + 1 even points from a to b, each a fraction along the line or a 3D point near it."""
        a, b = (v if np.isscalar(v) else self.near(v) for v in (a, b)); p = self.at(np.linspace(a, b, n + 1)); return land(p) if drop else p
    def rows(self, z):
        """Points at the given heights (the line must rise or fall steadily)."""
        o = np.argsort(self.p[:, 2]); return land(np.stack([np.interp(z, self.p[o, 2], self.p[o, k]) for k in range(3)], -1))


def join(*a): return np.concatenate([a[0]] + [b[1:] for b in a[1:]])
def line(a, b, n, drop=True): t = np.linspace(0, 1, n + 1)[:, None]; p = np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t; return land(p) if drop else p


def level(p, z):
    """Points moved to given heights while staying on the body."""
    p = np.array(p, float)
    for _ in range(5): p[:, 2] = z; p = land(p)
    return p


def band(c, cols, heights):
    """Rows of a crease: the line c resampled at fractions cols, once for each height function."""
    b = c.at(cols); return np.stack([level(b, h(b)) for h in heights])


def shoulder(x):
    """Height of the shoulder crease: where the wall meets the sheet above it."""
    z = np.linspace(1.05, 1.30, 501); return np.array([z[np.argmin(np.abs(WALL(z * 0 + v, z) - HEAD(z * 0 + v, z)))] for v in np.ravel(x)])


def crease_rows(G, i):
    """Put three rows of a door (i is the middle one) on the shoulder crease and just either side of it."""
    for k, o in ((-1, -.014), (0, 0), (1, .014)): G[i + k, 1:-1] = level(G[i + k, 1:-1], shoulder(G[i + k, 1:-1, 0]) + o)
    return G


def block(bottom, top, left, right, drop=True):
    """Four edges (bottom and top left to right, left and right upward) to a grid of points on the surface."""
    B, T, L, R = (np.asarray(v, float) for v in (bottom, top, left, right)); par = lambda p: np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))] / max(np.linalg.norm(np.diff(p, axis=0), axis=1).sum(), 1e-9)
    for w, a, b in (("BL", B[0], L[0]), ("BR", B[-1], R[0]), ("TL", T[0], L[-1]), ("TR", T[-1], R[-1])):
        if np.linalg.norm(a - b) > 4e-4 or len(B) != len(T) or len(L) != len(R): import traceback; print("CORNER", w, np.round(a, 3), np.round(b, 3), len(B), len(T), len(L), len(R), "line", traceback.extract_stack()[-2].lineno)
    ub, ut, vl, vr = par(B), par(T), par(L), par(R); n, m = len(B), len(L); j, i = np.meshgrid(np.arange(m), np.arange(n), indexing="ij")
    v0, u0 = np.linspace(0, 1, m)[j], np.linspace(0, 1, n)[i]; u = ub[i] * (1 - v0) + ut[i] * v0; v = vl[j] * (1 - u0) + vr[j] * u0; u, v = u[..., None], v[..., None]
    G = B[i] * (1 - v) + T[i] * v + L[j] * (1 - u) + R[j] * u - (B[0] * (1 - u) * (1 - v) + B[-1] * u * (1 - v) + T[0] * (1 - u) * v + T[-1] * u * v)
    if drop: G[1:-1, 1:-1] = land(G[1:-1, 1:-1])
    G[0], G[-1], G[:, 0], G[:, -1] = B, T, L, R; return G


def relax(G, n=40):
    """Even out the inside points of a block, staying on the surface (for blocks whose edge turns a corner)."""
    for _ in range(n): G[1:-1, 1:-1] = land(.5 * G[1:-1, 1:-1] + .125 * (G[2:, 1:-1] + G[:-2, 1:-1] + G[1:-1, 2:] + G[1:-1, :-2]), 3)
    return G


GAP, DEEP = .00225, .012


def pocket(G, c, a, b, ax, q=3.0):
    """Open an oval (half sizes a, b, centre c, seen along the axis that is not in ax) in a block: the blocks left round it, and its edge."""
    U, V = G[..., ax[0]], G[..., ax[1]]; su, sv = np.sign(U[0, -1] - U[0, 0]), np.sign(V[-1, 0] - V[0, 0]); near = np.abs(U - c[0]) < 2.2 * a; n, m = U.shape; I, J = range(n), range(m)
    i0 = max([i for i in I if near[i].any() and (sv * V[i][near[i]] < sv * c[1] - 1.1 * b).all()], default=0); i1 = min([i for i in I if near[i].any() and (sv * V[i][near[i]] > sv * c[1] + 1.1 * b).all()], default=n - 1)
    j0 = max([j for j in J if (su * U[i0:i1 + 1, j] < su * c[0] - 1.06 * a).all()], default=0); j1 = min([j for j in J if (su * U[i0:i1 + 1, j] > su * c[0] + 1.06 * a).all()], default=m - 1)
    B = np.array([G[i0, j] for j in range(j0, j1)] + [G[i, j1] for i in range(i0, i1)] + [G[i1, j] for j in range(j1, j0, -1)] + [G[i, j0] for i in range(i1, i0, -1)]); k = len(B)
    th = np.unwrap(np.arctan2((B[:, ax[1]] - c[1]) / b, (B[:, ax[0]] - c[0]) / a)); th = np.r_[th, th[0] + 2 * np.pi * np.sign(th[-1] - th[0])]; th = np.stack([th[:-1], (th[:-1] + th[1:]) / 2], 1).ravel(); r = (np.abs(np.cos(th)) ** q + np.abs(np.sin(th)) ** q) ** (-1 / q)
    u, v = c[0] + a * r * np.cos(th), c[1] + b * r * np.sin(th); O = {1: from_side, 0: from_rear, 2: from_top}[3 - sum(ax)](u, v)
    out = [g for g in (G[:i0 + 1], G[i1:], G[i0:i1 + 1, :j0 + 1], G[i0:i1 + 1, j1:]) if min(g.shape[:2]) > 1]; out.append([np.array([B[i], B[(i + 1) % k], O[(2 * i + 2) % (2 * k)], O[2 * i + 1], O[2 * i]]) for i in range(k)]); return out, O


def round_rim(P, N, E, rim, nrm):
    """Add points on the curve along the edge of a panel wherever it turns, so outlines read round; real corners (over 38 degrees) stay."""
    nx = dict(rim); pv = {b: a for a, b in rim}; un = lambda v: v / max(np.linalg.norm(v), 1e-12); new, put = [], []
    for a, b in rim:
        d = P[b] - P[a]; L = np.linalg.norm(d); d = d / L; m, turn = [], 0
        for v, w in ((a, pv.get(a)), (b, nx.get(b))):
            e = None if w is None else (P[v] - P[w] if v == a else P[w] - P[v]); g = 180 if e is None else math.degrees(math.acos(np.clip(un(e) @ d, -1, 1)))
            if g > 38: m.append(None)
            else: turn = max(turn, g); m.append(un(un(e) / np.linalg.norm(e) + d / L))
        n = int(np.clip(math.ceil(turn / 5) - 1, 0, 3)); n = min(n, int(L / .006)); ids = []
        if n:
            ta, tb = m; ta = 2 * (d @ tb) * d - tb if ta is None else ta; tb = 2 * (d @ ta) * d - ta if tb is None else tb
            for i in range(1, n + 1): t = i / (n + 1); ids.append(len(P) + len(new)); new.append(P[a] * (2 * t ** 3 - 3 * t * t + 1) + ta * L * (t ** 3 - 2 * t * t + t) + P[b] * (3 * t * t - 2 * t ** 3) + tb * L * (t ** 3 - t * t))
        put.append((a, b, ids))
    if new: q = np.array(new); q = land(q) if nrm is None else q; P = np.concatenate([P, q]); N = np.concatenate([N, normal(q) if nrm is None else np.array([nrm(p) for p in q])])
    out = []
    for a, b, ids in put:
        f = E[(a, b)]; i = f.index(a); f[i + 1:i + 1] = ids; c = [a, *ids, b]; out += list(zip(c, c[1:]))
    return P, N, out


def dented(P, N, dent, e=1e-3):
    """Move skin into the car along x by dent(y, z), normals to match (tail only)."""
    y, z = P[:, 1], P[:, 2]; n = np.where(N[:, :1] < -.2, N, (-1, 0, 0)); q = P.copy(); q[:, 0] += dent(y, z); g = n / -n[:, :1]; g = g + np.stack([y * 0, (dent(y + e, z) - dent(y - e, z)) / (2 * e), (dent(y, z + e) - dent(y, z - e)) / (2 * e)], 1); g /= np.linalg.norm(g, axis=1, keepdims=True); return q, np.where(dent(y, z)[:, None] + np.abs(dent(y, z + .02))[:, None] > 1e-6, g, N)


def hollow(y, z): return .022 * step(z, .940, 1.065) * (1 - step(np.abs(y), .20, .42))          # the number plate sits in a hollow under the lamp bar


class Part:
    """Blocks welded into one panel, with its edge pulled back and returned inward."""
    def __init__(self, name, mat, grids, gap=GAP, deep=DEEP, sink=0.0, centre=False, backing=True, nrm=None, full=False, dent=None):
        self.name, self.mat, self.centre = name, mat, centre; P, ids, F = [], {}, []
        def vid(p):
            k = tuple(np.round(np.asarray(p) / 4e-4).astype(int))
            for d in ((0, 0, 0), (1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
                q = tuple(np.add(k, d))
                if q in ids: return ids[q]
            ids[k] = len(P); P.append(np.array(p, float)); return ids[k]
        for G in grids:
            for q in (G if isinstance(G, list) else ()): F += [[vid(p * (1, s, 1)) for p in q] for s in ((1, -1) if centre and not full else (1,))]
            for s in (() if isinstance(G, list) else (1, -1) if centre and not full else (1,)):
                H = G * (1, s, 1); I = np.array([[vid(p) for p in row] for row in H])
                for a in range(len(I) - 1):
                    for b in range(len(I[0]) - 1):
                        f = list(dict.fromkeys((I[a, b], I[a, b + 1], I[a + 1, b + 1], I[a + 1, b])))
                        if len(f) > 2: F.append(f)
        P = np.array(P); N = normal(P) if nrm is None else np.array([nrm(p) for p in P])
        for f in F:                                                       # face outward
            g = sum(np.cross(P[f[i]] - P[f[0]], P[f[i + 1]] - P[f[0]]) for i in range(1, len(f) - 1))
            if g @ N[f].mean(0) < 0: f.reverse()
        E = {}
        for f in F:
            for a, b in zip(f, f[1:] + f[:1]): E[(a, b)] = f
        coarse = [(a, b) for a, b in E if (b, a) not in E]; P, N, rim = round_rim(P, N, E, coarse, nrm) if backing else (P, N, coarse); out = np.zeros_like(P); self.rim = rim
        for a, b in rim:
            t = P[b] - P[a]; t /= np.linalg.norm(t)
            for v in (a, b): o = np.cross(t, N[v]); out[v] += o / np.linalg.norm(o)
        r = np.unique([v for e in rim for v in e]).astype(int)
        if len(r):
            m = np.linalg.norm(out[r], axis=1, keepdims=True); u = out[r] / np.maximum(m, 1e-9); out[r] = u; P[r] -= u * np.minimum((gap if backing or not sink else -.008) / np.maximum(m / 2, .5), abs(gap) * 2 if backing or not sink else .02)
            if nrm is None: P[r] = land(P[r], 4); N[r] = normal(P[r])
        P = P - N * sink; self.P, self.N, self.F, self.skin = P, N, [list(f) for f in F], len(F)
        if dent: self.P, self.N = dented(self.P, self.N, dent)
        self.dent, self.out, self.coarse = dent, out, coarse if backing and deep else []
    def tris(self): return sum(len(f) - 2 for f in self.F) * (1 if self.centre else 2)


# ---------------------------------------------------------------- feature lines (measured off the solved photos, see refs/durango/SOURCES.md)
def S3(pts):
    """Side-view points (x, z) to 3D on the body."""
    p = np.array(pts, float); return from_side(p[:, 0], p[:, 1])


def lines():
    c = {}
    c["B"] = Curve(S3([(1.304, .434), (1.311, .52), (1.317, .62), (1.320, .74), (1.318, .86), (1.313, .98), (1.306, 1.08), (1.297, 1.18), (1.285, 1.262), (1.275, 1.40), (1.267, 1.55), (1.259, 1.690), (1.257, 1.728)]))
    c["F"] = Curve(S3([(2.383, .414), (2.405, .50), (2.424, .60), (2.435, .70), (2.4405, .79), (2.443, .88), (2.442, 1.0), (2.437, 1.10), (2.430, 1.15), (2.417, 1.20), (2.400, 1.236)]))
    c["R"] = Curve(S3([(.173, .905), (.167, .95), (.165, 1.0), (.163, 1.10), (.164, 1.15), (.166, 1.217), (.176, 1.30), (.192, 1.335), (.236, 1.414), (.310, 1.514), (.388, 1.607), (.470, 1.693)]))
    c["FT"] = Curve(S3([(1.257, 1.728), (1.446, 1.724), (1.656, 1.702), (1.816, 1.658), (1.939, 1.599), (2.062, 1.521), (2.184, 1.434), (2.289, 1.356), (2.372, 1.285)]))
    c["RT"] = Curve(S3([(.470, 1.693), (.500, 1.716), (.550, 1.729), (.620, 1.734), (.778, 1.737), (1.017, 1.734), (1.257, 1.728)]))
    c["farch"] = Curve(S3([(2.552, .40), (2.561, .47), (2.582, .60), (2.638, .72), (2.768, .842), (2.900, .905), (3.045, .929), (3.175, .917), (3.325, .862), (3.418, .80), (3.477, .74), (3.536, .65), (3.567, .55), (3.590, .45), (3.618, .338)]))
    c["rarch"] = Curve(S3([(.523, .40), (.516, .45), (.488, .55), (.449, .65), (.393, .74), (.340, .80), (.278, .85), (.174, .900), (.075, .922), (-.045, .925), (-.137, .900), (-.247, .85), (-.315, .80), (-.366, .74), (-.417, .65), (-.444, .55), (-.450, .505), (-.456, .42), (-.456, .34)]))
    return c


FGo = dict(rb=(1.372, 1.262), rt=(1.330, 1.686), top=[(1.330, 1.686), (1.537, 1.680), (1.695, 1.653), (1.835, 1.600), (1.958, 1.530), (2.098, 1.432), (2.225, 1.326), (2.318, 1.238)])
RGo = dict(fb=(1.192, 1.268), ft=(1.186, 1.690), top=[(1.186, 1.690), (1.019, 1.692), (.781, 1.693), (.640, 1.692), (.582, 1.680), (.529, 1.629), (.453, 1.529), (.394, 1.436), (.358, 1.374), (.345, 1.345), (.342, 1.323), (.350, 1.307), (.370, 1.298), (.420, 1.2945)])
QGo = [(.375, 1.686), (.359, 1.669), (.305, 1.607), (.229, 1.519), (.139, 1.422), (.085, 1.374), (.040, 1.346), (-.010, 1.332), (-.070, 1.327), (-.208, 1.326), (-.402, 1.327), (-.520, 1.328), (-.552, 1.330), (-.574, 1.336), (-.585, 1.347), (-.586, 1.362),
       (-.578, 1.380), (-.541, 1.424), (-.480, 1.492), (-.430, 1.545), (-.380, 1.585), (-.320, 1.612), (-.232, 1.634), (-.102, 1.656), (.059, 1.674), (.221, 1.686), (.320, 1.689), (.375, 1.686)]
ROWS_D = np.array([.50, .58, .665, .737, .748, .762, .788, .825, .865, .90, .96, 1.03, 1.09, 1.14, 1.18, 1.202, 1.220])            # heights of the door rows: closer at the scoop and the shoulder


def hem(a, b, n=1):
    """Straight run between two edge points."""
    return line(a, b, n)


def panels():
    c = lines(); out = []; B, F, R, FT, RT, fa, ra = (c[k] for k in ("B", "F", "R", "FT", "RT", "farch", "rarch")); add = lambda *a, **k: out.append(Part(*a, **k))
    # ---- front door: skin below the glass, pillar strip, frame
    bl, fl = B.at(0), F.at(0); bz = S3([(1.284, 1.262), (1.372, 1.262), (1.55, 1.257), (1.80, 1.250), (2.05, 1.243), (2.318, 1.238), (2.399, 1.236)]); RB, RF, RR = (np.r_[ROWS_D[:14], v] for v in ([1.188, 1.202, 1.216], [1.164, 1.178, 1.192], [1.204, 1.217, 1.230])); rowsB = np.r_[bl[2], RB, 1.262]; rowsF = np.r_[fl[2], RF, 1.236]
    L, Rr = B.rows(rowsB), F.rows(rowsF); belt = Curve(bz[1:6]); bt = belt.seg(0, 1, 8); top_ = join(hem(L[-1], bt[0]), bt, hem(bt[-1], Rr[-1], 2)); nF = len(top_) - 1; sill = Curve(S3([(1.304, .434), (1.6, .429), (2.0, .423), (2.383, .414)]))
    skin = crease_rows(block(sill.seg(0, 1, nF), top_, L, Rr), 16)
    gt = Curve(S3(FGo["top"])); gb = S3([FGo["rb"], FGo["rt"]]); pr = B.rows(np.linspace(1.262, 1.690, 7)); pg = Curve(np.stack([gb[0], gb[0] * .5 + gb[1] * .5, gb[1]])).seg(0, 1, 6); pg[0] = bt[0]
    add("Pillar_B_Front", "Black", [block(hem(pr[0], pg[0]), hem(pr[-1], pg[-1]), pr, pg)])
    gi = gt.seg(0, 1, 16); gi[0], gi[-1] = pg[-1], bt[-1]; lo = join(hem(pr[-1], gi[0]), gi); hi = join(B.seg((1.259, .7, 1.690), 1.0, 1), FT.seg(0, 1, 14), hem(FT.at(1), F.at(1), 1))
    hi = join(FT.seg(0, 1, 16), hem(FT.at(1), Rr[-1])); lo = join(hem(pr[-1], gi[0]), gi)
    skin, cupF = pocket(skin, (1.522, 1.104), .092, .034, (0, 2)); add("Door_Front", "Paint", [*skin, block(lo, hi, hem(pr[-1], FT.at(0), 2), hem(gi[-1], Rr[-1], 2))])
    glass = [("Glass_Front_Door", join(pg[::-1][:1], gi), pg[::-1], bt)]
    # ---- rear door
    bz = S3([(1.284, 1.262), (1.192, 1.268), (1.00, 1.274), (.70, 1.283), (.50, 1.291), (.420, 1.2945), (.1795, 1.302)]); rowsR = np.r_[ROWS_D, 1.302]; Lb = B.rows(np.r_[bl[2], RB, 1.262]); k = int(np.sum(ROWS_D < .905))
    er = ra.at(np.linspace(0, ra.near((.166, .95, .905)), 200)); zz = np.r_[.434, ROWS_D[:k]]; ra_up = Curve(er, drop=False); lowr = ra_up.rows(zz); rear = np.concatenate([lowr, R.rows(np.r_[RR[k:], 1.302])])
    belt = Curve(bz[1:6]); bt = belt.seg(0, 1, 7); tp = join(hem(Lb[-1], bt[0]), bt, hem(bt[-1], rear[-1], 2)); sill = Curve(S3([(1.304, .434), (1.1, .438), (.8, .440), (float(lowr[0, 0]), .434)]))
    sb = sill.seg(0, 1, len(tp) - 1); sb[-1] = lowr[0]; skin = crease_rows(block(sb, tp, Lb, rear), 16)
    pr = B.rows(np.linspace(1.262, 1.690, 7)); pg = Curve(S3([(1.192, 1.268), (1.189, 1.48), (1.186, 1.690)])).seg(0, 1, 6); pg[0] = bt[0]; add("Pillar_B_Rear", "Black", [block(hem(pr[0], pg[0]), hem(pr[-1], pg[-1]), pr, pg)])
    gt = Curve(S3(RGo["top"]), n=700); gi = join(gt.seg(0, (.640, .70, 1.692), 5), gt.seg((.640, .70, 1.692), (.529, .717, 1.629), 4), gt.seg((.529, .717, 1.629), (.345, .81, 1.345), 5), gt.seg((.345, .81, 1.345), 1, 9)); gi[0], gi[-1] = pg[-1], bt[-1]
    lo = join(hem(pr[-1], gi[0]), gi); n = len(lo) - 1; hi = join(RT.seg(1, (.640, .68, 1.734), 6), RT.seg((.640, .68, 1.734), 0, 4), R.rows((lambda z, u: np.r_[1.693, .6 * (1.302 + (z[1:-1] - z[-1]) * .391 / (z[0] - z[-1])) + .4 * (1.693 - .391 * u[1:-1]), 1.302])(np.maximum.accumulate(lo[10:, 2][::-1])[::-1], np.linspace(0, 1, n - 9)))); hi[-1] = rear[-1]; skin, cupR = pocket(skin, (.400, 1.134), .092, .034, (0, 2)); add("Door_Rear", "Paint", [*skin, block(lo, hi, hem(pr[-1], RT.at(1), 2), hem(gi[-1], rear[-1], 2))])
    glass.append(("Glass_Rear_Door", gi, pg[::-1], bt))
    # ---- uniside: pillar A, roof rail, frame of the quarter glass, quarter panel
    ws = Curve(np.array([(2.435, .80, 1.335), (2.30, .772, 1.42), (2.16, .738, 1.52), (2.00, .692, 1.628), (1.862, .655, 1.685)])); T1 = FT.at(1); wa = ws.at(0)
    di = Curve(np.stack([ws.at(1), *from_top([1.70, 1.45, 1.0, .5], [.642, .637, .632, .627])])); dr = Curve(np.array([*from_top([.5, .2, -.15, -.40], [.627, .620, .606, .585]), (-.544, .557, 1.751)]))
    lo = join(FT.seg(1, 0, 18), RT.seg(1, (.500, .68, 1.716), 8)); hi = join(ws.seg(0, 1, 11), di.seg(0, 1, 15)); P0 = lo[-1]; O1 = hi[-1]; A = block(lo, hi, hem(lo[0], hi[0], 2), hem(P0, O1, 2))
    q = Curve(S3(QGo), n=1200); k1, k2, k3, kc = (q.near(S3([v])[0]) for v in ((-.010, 1.332), (-.578, 1.380), (-.320, 1.612), (-.520, 1.328))); sm = Curve(np.array([(-.544, .557, 1.751), (-.574, .580, 1.715), (-.603, .598, 1.668), (-.69, .630, 1.56), (-.810, .657, 1.43), (-.897, .673, 1.347), (-.967, .687, 1.241)]))
    qf, qb, qr, qt = q.seg(0, k1, 9), join(q.seg(k1, kc, 11), q.seg(kc, k2, 8)), q.seg(k2, k3, 8), q.seg(k3, 1, 9); qf[0] = qt[-1]; qb[0] = qf[-1]; qr[0] = qb[-1]; qt[0] = qr[-1]; K1 = (.1795, .82, 1.302)
    fo = join(RT.seg((.500, .68, 1.716), 0, 1), R.seg(1, K1, 8)); Lb = Curve(np.array([R.rows([1.302])[0], *S3([(0., 1.285), (-.30, 1.284), (-.60, 1.296)]), sm.rows([1.335])[0]])); fo[-1] = rear[-1]; lb = Lb.seg(0, 1, 12); lb[0] = fo[-1]
    kt = sm.near((-.582, .586, 1.704)); se = sm.seg(kt, sm.near(lb[-1]), 8); se[-1] = lb[-1]; dt = dr.seg(1, 0, 9); dt[-1] = O1; Lp = land(qt * .5 + dt * .5); Lp[0], Lp[-1] = se[0], P0
    g1 = block(qf, fo, hem(qf[0], fo[0], 4), hem(qf[-1], fo[-1], 4)); g3 = block(qr, se[::-1], hem(qr[0], se[-1], 4), hem(qr[-1], se[0], 4))
    g4 = block(qt, Lp, hem(qt[0], Lp[0], 4), hem(qt[-1], P0, 4)); g7 = block(Lp, dt, sm.seg(kt, 0, 2), hem(P0, O1, 2))
    lf = Curve(np.array([(-.967, .687, 1.241), (-.900, .755, 1.240), (-.80, .800, 1.234), S3([(-.708, 1.224)])[0]])); D = lf.at(1); lfr = Curve(np.array([D, *S3([(-.717, 1.195), (-.739, 1.145), (-.771, 1.075), (-.803, 1.025)]), (-.845, .785, 1.012)])); E_ = lfr.at(1)
    bs = Curve(np.array([E_, *S3([(-.800, .984), (-.755, .972), (-.690, .968), (-.610, .965), (-.540, .952), (-.460, .918), (-.380, .874)]), ra.at(ra.near((-.300, .958, .827)))])); Hk = R.rows([1.217])[0]
    kn = Curve(np.array([D, *S3([(-.45, 1.208), (-.15, 1.214)]), Hk])).seg(0, 1, 7); lam = lf.seg(0, 1, 1); n1 = join(hem(sm.at(1), D, 1), kn); lb2 = lb[::-1]
    zr = np.r_[ROWS_D[k:], 1.222]; zr = np.array([.905, .95, 1.0, 1.05, 1.10, 1.14, 1.175, 1.203, 1.217]); rt = R.rows(zr); rt[0] = R.at(0); ab = ra.near((-.300, .958, .827)); bot = join(bs.seg(0, 1, 10), ra.seg(ab, ra.near(R.at(0)), 5)); bot[-1] = rt[0]; nn = len(bot) - 1
    kn2 = Curve(np.array([D, *S3([(-.63, 1.211), (-.5, 1.2065), (-.2, 1.2113), (.0, 1.2155)]), Hk])).seg(0, 1, nn); lfs = land(lfr.at([1, .95, .89, .80, .66, .50, .33, .16, 0])); lfs[0], lfs[-1] = E_, D; g6 = block(bot, kn2, lfs, rt); g5 = block(join(lf.seg(0, 1, 4), kn2), Curve(lb2, drop=False).seg(0, 1, nn + 4), hem(sm.at(1), lb2[0], 2), R.rows(np.array([1.217, 1.231, 1.302])))
    g2 = block(qb, Curve(lb, drop=False).seg(0, 1, nn + 4), hem(qb[0], lb[0], 4), hem(qb[-1], lb[-1], 4))
    add("Quarter", "Paint", [A, g1, g2, g3, g4, g5, g6, g7]); glass.append(("Glass_Quarter", qt[::-1], qf, qb)); QG4 = (qt, qf, qb, qr)
    # ---- fender
    hk = np.array([2.671, .742, 1.272]); hs = Curve(np.array([land(hk), (2.700, .800, 1.241), (2.785, .846, 1.196), (2.90, .856, 1.174), (3.14, .843, 1.154), (3.38, .828, 1.124), (3.52, .816, 1.093), (3.628, .812, 1.062)])); HF = hs.at(1); HSF = np.array([0, .03, .065, .11, .17, .25, .34, .45, .56, .67, .78, .89, 1])
    wl = Curve(np.array([wa, (2.53, .792, 1.292), (2.61, .770, 1.278), hs.at(0)])); HLo, HLob = land([3.520, .928, .958]), land([3.578, .912, .894]); FB = fa.at(fa.near((3.437, .957, .786)))
    ap = fa.near((2.700, .966, .797)); Ap = fa.at(ap); z0 = np.array([fl[2], .50, .58, .66, .74, .815]); dl = F.rows(z0); ar = fa.seg(0, ap, 5); mid = line(dl[-1], Ap, 2); add_f = [block(line(dl[0], ar[0], 2), mid, dl, ar)]
    up = np.r_[F.rows(np.r_[.815, .87, .92, .965, 1.00, 1.035, 1.075, 1.12, 1.18]), F.at(1)[None], T1[None]]; m = len(up) - 1; bot = join(mid, fa.seg(ap, fa.near(FB), 18)); fr = join(line(FB, HLob, 3), line(HLob, HLo, 3), Curve(np.array([HLo, (3.545, .900, 1.015), (3.580, .862, 1.048), HF])).seg(0, 1, m - 6))
    tp = join(line(T1, wa, 1), wl.seg(0, 1, 3), land(hs.at(HSF * hs.near((3.52, .816, 1.093)))), hs.seg((3.52, .816, 1.093), 1, 4)); add_f.append(relax(block(bot, tp, up, fr))); add("Fender", "Paint", add_f)
    # ---- hood: plateau, side bevel, front bevel and corner, so both creases lie on mesh lines
    he = lambda x, y: from_top(x, y); hx = lambda y: 2.864 - .345 * np.asarray(y) ** 2; by = lambda x: BEV_Y(x); yo = np.array([0, .04, .08, .105, .125, .18, .30, .44, .57]); y0 = yo / yo[-1]
    pc = np.array([3.625, float(by(3.625))]); ts = HSF; xr = hx(y0 * by(2.67)); plate = np.zeros((13, 9, 3))
    ye = by(2.68 + (pc[0] - 2.68) * ts); xe = 2.68 + (pc[0] - 2.68) * ts; yi = np.array([0, .045, .090, .105, .128, .20, .34, .48, 1.0])
    for a in range(13):
        dm = float(DOME_Y(xe[a])); yy = np.array([0, dm * .5, dm - .008, dm + .009, dm + .026, .22, .36, .49, 1.0]); yy[5:8] = dm + .026 + (ye[a] - dm - .026) * np.array([.27, .55, .80]); yy[-1] = ye[a]
        xf = BEV_X(yy) - .012; xx = hx(yy) * (1 - ts[a]) + xf * ts[a]; xx[-1] = xe[a] if a else hx(yy[-1]); xx[-1] = xx[-1] * (1 - ts[a]) + xf[-1] * ts[a]; plate[a] = from_top(xx, yy)
    lt = Curve(np.array([HF, (3.740, .665, 1.050), (3.845, .500, 1.040), (3.872, .400, 1.050), (3.892, .250, 1.058), (3.905, 0, 1.062)])); HLit = lt.at(lt.near((3.850, .490, 1.040)))
    ow = land(hs.at(HSF * hs.near((3.52, .816, 1.093)))); sb = np.stack([plate[:, -1], land(plate[:, -1] * .80 + ow * .20), land(plate[:, -1] * .45 + ow * .55), ow], 1)
    fo = lt.seg(1, (3.740, .665, 1.050), 8); yf = plate[-1]; fr = np.array([lt.at(np.interp(-v, -lt.p[:, 1], lt.s)) for v in np.r_[yf[:-1, 1], .645]]); fr[0, 1] = 0; fr = np.where(np.arange(9)[:, None] == 0, fr * (1, 0, 1), fr)
    fb = np.stack([yf, land(yf * .80 + fr * .20), land(yf * .52 + fr * .48), land(yf * .22 + fr * .78), fr]); fb[:, 0, 1] = 0
    cr = block(fb[:, -1], np.array([sb[-1, 3] * (1 - t) + HF * t for t in np.linspace(0, 1, 5)]) if False else hs.seg((3.52, .816, 1.093), 1, 4), sb[-1], lt.seg(float(lt.near(fr[-1])), 0, 3))
    add("Hood", "Paint", [plate, sb, fb, cr], centre=True); hoodfront = join(fr, lt.seg(float(lt.near(fr[-1])), 0, 3)[1:])
    # ---- roof and windshield
    xs = lambda x0, y: x0 - .36 * np.asarray(y) ** 2; rk = [0, .16, .32, .46, .56]; ed = join(di.seg(0, 1, 12), dr.seg(0, 1, 9)); tr = np.linspace(0, 1, 22); Rf = np.zeros((22, 7, 3)); x1 = ws.at(1)
    for a in range(22):
        e = ed[a]; yy = np.array([0, .22, .44, .64, .80, .92, 1]) * e[1]; front = x1[0] + .36 * (x1[1] ** 2 - yy ** 2); back = dr.at(1)[0] - .045 * (1 - (yy / .557) ** 2); t = (ed[0, 0] - e[0]) / (ed[0, 0] - ed[-1, 0]); Rf[a] = from_top(front * (1 - t) + back * t, yy); Rf[a, -1] = e
    add("Roof", "Paint", [Rf], centre=True)
    hd = Rf[0]; W = np.zeros((12, 7, 3)); rim = join(ws.seg(1, 0, 8), wl.seg(0, (2.61, .770, 1.278), 3)); 
    for a in range(12):
        e = rim[a].copy(); t = a / 11; x0 = hd[0, 0] * (1 - t) + 2.805 * t; yy = hd[:, 1] / hd[-1, 1] * e[1]; xx = x0 - (x0 - e[0]) * (yy / e[1]) ** 2; W[a] = np.stack([xx, yy, cab(xx, yy)], 1); W[a, -1, 2] = min(e[2], W[a, -1, 2])
    W[0] = hd; add("Windshield", "Glass", [W], centre=True, sink=.005, backing=False, nrm=cab_normal); wb = W[-1]; hr = plate[0]
    yy = np.linspace(0, 1, 9); lo = np.stack([np.interp(yy * .735, hr[:, 1], hr[:, j]) for j in range(3)], 1); hi = np.stack([np.interp(yy * .765, wb[:, 1], wb[:, j]) for j in range(3)], 1); hi = hi + np.array([-.030, 0, -.030]); lo = lo + np.array([.025, 0, -.014]); cw = np.stack([lo, hi]); out.append(Part("Cowl", "Black", [cw], centre=True, sink=.005, deep=0, backing=False, nrm=lambda p: np.array([.3, 0, .954])))
    # ---- tail: spoiler, rear glass, strip, lamp bar, lower door
    rb = Rf[-1]; ty = np.array([0, .15, .30, .42, .50, .545, .575, .594, .604]); tx = -.640 - .165 * (1 - np.minimum(ty / .604, 1) ** 5) ** (1 / 3); w_ = step(ty, .50, .604); T = np.stack([tx, ty, (top(tx, ty) - .008) * (1 - w_) + 1.699 * w_], 1); re = np.stack([np.interp(ty / .604 * rb[-1, 1], rb[:, 1], rb[:, j]) for j in range(3)], 1)
    sp = np.stack([re * (1 - t) + T * t for t in (0, .35, .7, .92, 1)]); flat_ = top(sp[1:-1, :, 0], sp[1:-1, :, 1]) - np.array([0, .0005, .003])[:, None]; sp[1:-1, :, 2] = flat_ * (1 - w_) + (sp[1:-1, :, 2] + .003) * w_
    u0 = from_rear(ty[:-1], 1.640 + .028 * (ty[:-1] / .604) ** 4); u0 = np.concatenate([u0, sm.at(sm.near((-.603, .598, 1.668)))[None]]); k_ = (1 - w_ ** 3)[:, None]; u2 = T + np.array([.014, 0, -.019]) * k_; u1 = T + np.array([.002, 0, -.011]) * k_; und = np.stack([u0, u2, u1, T]); ty = np.array([0, .15, .30, .42, .51, .57, .602]); out.append(("SPOILER", sp, und))
    s2 = sm.seg((-.603, .598, 1.668), (-.897, .673, 1.347), 7); fy = np.array([0, .2, .4, .58, .74, .88, 1.0]); RG_ = np.stack([np.r_[from_rear(e[1] * fy[:-1], e[2] - .018 * (1 - fy[:-1] ** 2) * (i / 7) * 2.5 ), e[None]] for i, e in enumerate(s2)]); add("Glass_Rear", "Glass", [RG_], centre=True, sink=.003, backing=False)
    s3 = sm.seg((-.897, .673, 1.347), 1, 3); s3[0] = s2[-1]; st = np.stack([RG_[-1]] + [np.r_[from_rear(e[1] * fy[:-1], e[2] - .018 * (1 - fy[:-1] ** 2) * (1 - (i + 1) / 3) * 2.5), e[None]] for i, e in enumerate(s3[1:])]); add("Liftgate", "Paint", [st], centre=True)
    TS = land([-.975, .676, 1.020]); ly = [.680, .60, .515, .475, .435, .385, .335, .290, .21, .12, 0]; lz = [1.020, 1.018, 1.022, 1.045, 1.082, 1.132, 1.164, 1.171, 1.172, 1.1725, 1.173]; lowb = from_rear(ly, lz); lowb[0] = TS; n = len(ly) - 1; topb = np.stack([np.interp(1 - np.array(ly) / .68 if False else np.array(ly) / .68 * st[-1][-1, 1], st[-1][:, 1], st[-1][:, j]) for j in range(3)], 1); topb[1:] = land(topb[1:]); topb[-1, 1] = 0
    bar = block(lowb, topb, hem(lowb[0], topb[0], 3), hem(lowb[-1], topb[-1], 3)); bar[:, -1, 1] = 0; add("Lamp_Bar", "Lamp", [bar], centre=True, sink=.004, backing=False)
    sd = Curve(np.array([TS, (-.979, .668, .95), (-.982, .652, .885), (-1.000, .625, .825), (-1.020, .590, .796), (-1.028, .550, .786)])); bt = from_rear(np.linspace(sd.at(1)[1], 0, n + 1), .786 + .006 * (1 - np.linspace(1, 0, n + 1) ** 2)); bt[0] = sd.at(1); SDZ = np.concatenate([sd.at(1)[None], sd.rows([.798, .808, .820, .848, .885, .935, .98]), TS[None]]); lg = block(bt, lowb, SDZ, from_rear(np.zeros(9), np.linspace(bt[-1, 2], lowb[-1, 2], 9))); lg[0], lg[-1] = bt, lowb; lg[:, -1, 1] = 0; lg = np.concatenate([lg, lg[:, -2::-1] * (1, -1, 1)], 1); lg, cupG = pocket(lg, (0, .888), .088, .034, (1, 2)); add("Liftgate", "Paint", lg, centre=True, full=True, dent=hollow)
    # side lamp
    lb_ = line(TS, E_, 4); rl = block(lb_, lf.seg(0, 1, 4), line(TS, lf.at(0), 8), lfs); add("Lamp_Tail", "Lamp", [rl], sink=.004, backing=False)
    # ---- rear bumper and valance
    V = Curve(np.array([ra.at(ra.near((-.45, .914, .505))), (-.60, .906, .518), (-.752, .886, .530), (-.880, .815, .540), (-.975, .712, .560), (-1.030, .630, .598), (-1.065, .520, .618), *from_rear([.35, .18, 0], [.626, .631, .633])])); V1 = V.near((-1.055, .555, .612)); n = len(bs.seg(1, 0, 10)) - 1 + 4
    tpb = join(bs.seg(1, 0, 10), line(E_, TS, 4)); nc = len(tpb) - 1; a0_ = ra.near((-.45, .914, .505)); up_a = Curve(ra.at(np.linspace(a0_, ra.near(bs.at(1)), 120)), drop=False); ARZ = [.758, .768, .780, .806]
    cr_ = Curve(np.concatenate([sd.rows([.808]), from_rear([.69, .74, .79], [.808] * 3), from_side([-.86, -.78, -.68, -.58, -.48, -.40], [.805] * 6), up_a.rows([.778])]))
    bd = band(cr_, np.linspace(0, 1, nc + 1), [(lambda b, o=o: o + np.where(b[:, 0] > -.9, rear_line(b[:, 0]), .808)) for o in (-.010, 0, .012, .040)]); SDR = sd.rows([.798, .808, .820, .848]); ARR = up_a.rows(ARZ); bd[:, 0], bd[:, -1] = SDR, ARR
    bb = V.seg(V1, 0, nc); low = block(bb, bd[0], join(line(V.at(V1), sd.at(1), 3), np.stack([sd.at(1), SDR[0]])), np.concatenate([up_a.rows(np.linspace(.505, ARZ[0], 5))])); low[0] = bb; upper = block(bd[-1], tpb[::-1], join(SDR[-1:], sd.rows([.885, .935, .98]), TS[None]) if False else np.concatenate([SDR[-1:], sd.rows([.885, .935, .98]), TS[None]]), np.concatenate([ARR[-1:], line(ARR[-1], bs.at(1), 4)[1:]])); dn = line(V.at(V1), sd.at(1), 3); rb1 = [low, bd, upper]
    bt2 = bt[::-1]; m = len(bt2) - 1; rb2 = block(np.r_[V.seg(1, V1, m)], bt2, from_rear(np.zeros(4), np.linspace(.633, bt2[0, 2], 4)), dn); rb2[:, 0, 1] = 0; add("Bumper_Rear", "Paint", [*rb1, rb2], centre=True)
    vb = Curve(np.array([ra.at(1), (-.60, .862, .345), (-.75, .822, .352), (-.885, .715, .372), (-.965, .600, .398), (-1.015, .40, .422), *from_rear([.2, 0], [.432, .435])])); n = 16; t0 = V.seg(1, 0, n); t0[0, 1] = 0; b0 = vb.seg(1, 0, n); b0[0, 1] = 0
    vl = block(b0, t0, from_rear(np.zeros(5), np.linspace(b0[0, 2], t0[0, 2], 5)), ra.seg(1, ra.near((-.45, .914, .505)), 4)); vl[:, 0, 1] = 0; vl, cupE = pocket(vl, (.545, .478), .068, .056, (1, 2)); add("Valance_Rear", "Trim", vl, centre=True)
    # ---- nose: grille, lamp, bumper round the intake and the corner vent, lip
    lampb = Curve(np.array([HLob, (3.680, .790, .888), (3.765, .690, .880), (3.815, .605, .872)])); HLib = lampb.at(1); dg = line(HLib, HLit, 4); lo = lampb.seg(0, 1, 7); hi = hi_ = lt.seg(0, lt.near(HLit), 7); HLs = join(line(HLob, HLo, 2), Curve(np.array([HLo, (3.545, .900, 1.015), (3.580, .862, 1.048), HF])).seg(0, 1, 2)); add("Lamp_Head", "Lamp", [block(lo, hi, HLs, dg)], sink=.004, backing=False)
    gb_ = Curve(np.array([HLib, (3.862, .560, .840), (3.905, .480, .820), (3.925, .400, .818), (3.933, .345, .842), (3.935, .290, .874), (3.944, .200, .884), (3.948, .10, .886), (3.950, 0, .886)])); n = 14; gl_ = gb_.seg(1, 0, n); gl_[0, 1] = 0; gh = lt.seg(1, lt.near(HLit), n); gh[0, 1] = 0
    gr = block(gl_, gh, from_front(np.zeros(5), np.linspace(gl_[0, 2], gh[0, 2], 5)), dg); gr[:, 0, 1] = 0; add("Grille", "Grille", [gr], centre=True, sink=.0075, backing=False)
    IT = land([3.966, .520, .594]); IO = land([3.895, .575, .372]); it = Curve(np.array([*from_front([0, .25, .45], [.606, .605, .600]), IT])); ib = Curve(np.array([*from_front([0, .25, .45], [.366, .367, .371]), IO])); iside = Curve(np.array([IT, (3.935, .572, .545), (3.915, .607, .490), (3.900, .630, .435), (3.895, .630, .403), (3.893, .612, .381), IO])); G0 = land([3.880, .535, .828])
    vo = Curve(np.array([land([3.912, .640, .661]), (3.865, .715, .668), (3.820, .782, .666), (3.795, .815, .645), (3.772, .845, .589), (3.745, .872, .517), (3.734, .878, .470), (3.742, .868, .436)])); vi = Curve(np.array([land([3.910, .668, .598]), (3.858, .760, .588), (3.815, .805, .530), (3.798, .826, .475), (3.778, .842, .437)]))
    Tt, Ti, Vo, Vi = vo.at(0), vi.at(0), vo.at(1), vi.at(1); n = 8; g0 = gb_.near(G0); a0 = gb_.seg(1, g0, n); a0[0, 1] = 0; i0 = it.seg(0, 1, n); i0[0, 1] = 0; G0 = a0[-1]; 
    zA = fa.near((3.604, .90, .46)); Ar1 = fa.at(zA); tp2 = join(lampb.seg(1, 0, 6), line(HLob, FB, 3)); fr_ = Curve(fa.at(np.linspace(zA, fa.near(FB), 200)), drop=False); vseg = vo.seg(0, 1, 9)
    CF = Curve(np.concatenate([from_front([0, .15, .30, .42, .52, .62, .70, .78], swoop(np.array([0, .15, .30, .42, .52, .62, .70, .78]))), from_side([3.69, 3.60], [.705, .705]), fr_.rows([.705])])); sG, sT, sX = CF.near((3.97, .530, .72)), CF.near((3.92, .622, .705)), CF.near((3.80, .822, .705)); cols = np.r_[np.linspace(0, sG, 9), np.linspace(sG, sT, 4)[1:], np.linspace(sT, sX, 5)[1:], np.linspace(sX, 1, 6)[1:]]
    bf = band(CF, cols, [(lambda b, o=o: swoop(np.abs(b[:, 1])) + o) for o in (-.010, 0, .012, .030)]); bf[:, 0, 1] = 0; bf[:, -1] = fr_.rows([.695, .705, .717, .735]); Cb, Ct = bf[0], bf[-1]
    f1 = block(i0, Cb[:9], from_front(np.zeros(4), np.linspace(i0[0, 2], Cb[0, 2], 4)), line(IT, Cb[8], 3)); f1[0], f1[-1] = i0, Cb[:9]; f1u = block(Ct[:9], a0, from_front(np.zeros(5), np.linspace(Ct[0, 2], a0[0, 2], 5)), line(Ct[8], G0, 4)); f1u[0], f1u[-1] = Ct[:9], a0; f1[:, 0, 1] = f1u[:, 0, 1] = 0
    f1b = block(line(IT, Ti, 3), Cb[8:12], line(IT, Cb[8], 3), join(line(Ti, Tt, 2), line(Tt, Cb[11], 1))); f1c = block(Ct[8:12], Curve(np.stack([G0, gb_.at(g0 * .5), HLib])).seg(0, 1, 3), line(Ct[8], G0, 4), line(Ct[11], HLib, 4))
    tX = vo.near((3.795, .815, .645)); X = vo.at(tX); fl_ = fr_.rows(np.linspace(Ar1[2], .695, 9)); fl_[0] = Ar1; f2a = block(vo.seg(0, tX, 4), Cb[11:16], line(Tt, Cb[11], 1), line(X, Cb[15], 1)); f2 = relax(block(line(Vo, Ar1, 5), Cb[15:], join(vo.seg(1, tX, 7), line(X, Cb[15], 1)), fl_), 12); f2u = block(Ct[11:], tp2, line(Ct[11], HLib, 4), np.concatenate([Ct[-1:], fr_.rows([.748, .761, .774]), FB[None]]))
    f3 = block(line(IO, Vi, 3), line(IT, Ti, 3), iside.seg(1, 0, 6), vi.seg(1, 0, 6))
    BL = fa.at(1); lp = Curve(np.array([*from_front([0, .25, .45], [.318, .318, .319]), (3.880, .580, .321), (3.765, .785, .327), BL])); up_ = join(ib.seg(0, 1, 7), line(IO, Vi, 3), line(Vi, Vo, 1), line(Vo, Ar1, 5)); up_[0, 1] = 0; dn_ = lp.seg(0, 1, len(up_) - 1); dn_[0, 1] = 0
    f4 = relax(block(dn_, up_, from_front(np.zeros(5), np.linspace(dn_[0, 2], up_[0, 2], 5)), fa.seg(1, zA, 4)), 25); f4[:, 0, 1] = 0; add("Bumper_Front", "Paint", [f1, f1u, bf, f1b, f1c, f2a, f2, f2u, f3, f4], centre=True)
    ig = block(ib.seg(0, 1, 6), it.seg(0, 1, 6), from_front(np.zeros(5), np.linspace(.366, .606, 5)), iside.seg(1, 0, 4)); ig[:, 0, 1] = 0; add("Intake", "Grille", [ig], centre=True, sink=.004, backing=False)
    vs = block(vi.seg(1, 0, 8), vo.seg(1, 0, 8), line(Vi, Vo, 1), line(Ti, Tt, 2)[[0, 2]] if False else line(Ti, Tt, 1)); add("Vent", "Grille", [vs], sink=.004, backing=False)
    lw = Curve(np.array([*from_front([0, .25, .45], [.262, .262, .261]), (3.830, .600, .260), (3.720, .770, .261), land([3.600, .862, .268])])); n = 14; l0, l1 = lw.seg(0, 1, n), lp.seg(0, 1, n); l0[0, 1] = l1[0, 1] = 0; va = block(l0, l1, from_front(np.zeros(4), np.linspace(l0[0, 2], l1[0, 2], 4)), line(l0[-1], l1[-1], 3)); va[:, 0, 1] = 0; add("Valance_Front", "Trim", [va], centre=True)
    # ---- rocker
    rl0 = Curve(S3([(.517, .427), (.8, .433), (1.3, .427), (2.0, .416), (2.40, .407), (2.552, .400)])); rl1 = Curve(S3([(.560, .288), (1.0, .286), (1.6, .281), (2.1, .276), (2.545, .270)])); a, b = rl1.seg(0, 1, 12), rl0.seg(0, 1, 12); add("Rocker", "Trim", [block(a, b, line(a[0], b[0], 3), line(a[-1], b[-1], 3))])
    (qt, qf, qb, qr) = QG4; cq = [Curve(v, drop=False) for v in (qb, qt, qr, qf)]; gg = block(cq[0].seg(1, 0, 8), cq[1].seg(0, 1, 8), cq[2].seg(0, 1, 6), cq[3].seg(1, 0, 6)); add("Glass_Quarter", "Glass", [gg], sink=.004, backing=False)
    for nm, tp, side_, bt in glass[:2]:
        n = len(bt) - 1; tc = Curve(tp, drop=False); m = len(side_) - 1; split = tc.near((1.95, .75, 1.53) if "Front" in nm else (.50, .72, 1.59)); add(nm, "Glass", [relax(block(bt, tc.seg(0, split, n), side_[::-1], tc.seg(1, split, m)), 30)], sink=.004, backing=False)
    win = [join(g[3], g[1][::-1], g[2][::-1]) for g in glass[:2]]; c.update(FG=win[0], RG=win[1], QG=join(qb[::-1], qf[::-1], qt[::-1], qr[::-1]), LAMP=join(lo, dg, hi_[::-1], HLs[::-1]), VENT=join(vi.seg(1, 0, 8), line(Ti, Tt, 1), vo.seg(0, 1, 8), line(Vo, Vi, 1)))
    c.update(GRILLE=join(gl_, dg, gh[::-1]), INTAKE=join(ib.seg(0, 1, 8), iside.seg(1, 0, 8), it.seg(1, 0, 8)), BAR=join(topb[::-1], lf.seg(0, 1, 9), lfs[::-1], lb_[::-1], lowb), SPLIT=line(TS, lf.at(0), 8), RW=join(RG_[0][::-1], s2, RG_[-1][::-1]), RWE=join(s2, RG_[-1][::-1]), WS=join(W[0], rim, W[-1][::-1]), CUP=[cupF, cupR, cupG, cupE], PAD=bt, MARK=fa)
    out.append(("LINES", c)); return out


# ---------------------------------------------------------------- scene
COL, MATS, FINE, FACTS, TEX, GEAR = None, {}, False, {}, {}, "--bare" not in sys.argv     # --bare builds the car without police gear and cabin
TONE = {"Paint": (.27, .275, .28, .36), "Black": (.0035, .0035, .004, .10), "Band": (.0030, .0030, .0035, .06), "Trim": (.0085, .0085, .0095, .34), "Glass": (.012, .014, .016, .06), "Lens": (1, 1, 1, .03), "Grille": (.022, .022, .024, .42), "Dark": (.006, .006, .006, .9), "Rubber": (.010, .010, .011, .55),
        "Steel": (.026, .026, .028, .42), "Cap": (.62, .62, .64, .18), "Chrome": (.55, .56, .58, .22), "Bezel": (.030, .030, .033, .40), "Reflector": (.50, .51, .53, .22), "Clear": (.40, .42, .44, .16), "Optic": (.09, .10, .11, .04), "Red": (.23, .006, .008, .22), "TailRed": (.72, .012, .014, .20), "Silver": (.58, .59, .61, .30), "WheelCap": (.80, .81, .83, .34), "Amber": (.62, .13, .008, .28), "Plate": (.55, .56, .57, .5), "Mirror": (.35, .37, .40, .05), "Tire": (.022, .022, .023, .82)}
METAL = ("Cap", "Chrome", "Reflector", "Mirror")


def shader(m): return next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")


def mat(name):
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; m.use_backface_culling = True; b = shader(m); c = TONE[name]; m.diffuse_color = (*c[:3], 1); MATS[name] = m; nt = m.node_tree
    b.inputs["Base Color"].default_value = (*c[:3], 1); b.inputs["Roughness"].default_value = c[3]; b.inputs["Specular IOR Level"].default_value = 0 if name == "Dark" else .5; b.inputs["Metallic"].default_value = 1 if name in METAL else .6 if name == "WheelCap" else 0
    if name in ("Glass", "BarGlass") and GEAR: b.inputs["Alpha"].default_value = .55 if name == "Glass" else .16; m.surface_render_method = "BLENDED"
    if name == "Lens":                                                       # clear cover: see-through, with the reflection of the surface
        o = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"); t, g, f, x = (nt.nodes.new(k) for k in ("ShaderNodeBsdfTransparent", "ShaderNodeBsdfGlossy", "ShaderNodeFresnel", "ShaderNodeMixShader")); g.inputs["Roughness"].default_value = .04; f.inputs[0].default_value = 1.5
        for a, b_ in ((f.outputs[0], x.inputs[0]), (t.outputs[0], x.inputs[1]), (g.outputs[0], x.inputs[2]), (x.outputs[0], o.inputs[0])): nt.links.new(a, b_)
        m.surface_render_method = "BLENDED"
    return m


def obj(name, P, F, N=None, material="Paint", flip=False):
    """Mesh object; N are the exact surface normals, kept as custom normals."""
    me = bpy.data.meshes.new(name); me.from_pydata(np.asarray(P).tolist(), [], [list(map(int, f[::-1] if flip else f)) for f in F]); me.polygons.foreach_set("use_smooth", [True] * len(F)); me.materials.append(mat(material)); o = bpy.data.objects.new(name, me); COL.objects.link(o)
    if N is not None: me.normals_split_custom_set_from_vertices((np.asarray(N) / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)).tolist())
    return o


def both(name, P, F, N, material):
    obj(name + "_L", P, F, N, material); obj(name + "_R", np.asarray(P) * (1, -1, 1), F, None if N is None else np.asarray(N) * (1, -1, 1), material, True)


# ---- detail kit: loops on the body, offset and sunk, joined into rings
GEO = {}
unit_ = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def put(area, mt, geo, sides=2):
    """Collect geometry by area and material; sides=2 adds the mirrored copy."""
    P, F = geo; g = GEO.setdefault((area, mt), ([], []))
    for s in ((1, -1) if sides == 2 else (1,)):
        k = len(g[0]); g[0].extend((np.asarray(P) * (1, s, 1)).tolist()); g[1].extend([[k + v for v in (f if s > 0 else f[::-1])] for f in F])


def areas(P, F): return np.array([sum(np.cross(P[f[i]] - P[f[0]], P[f[i + 1]] - P[f[0]]) for i in range(1, len(f) - 1)) for f in F])


def loft(rings, closed=True, out=None, cap=False, caps=False):
    """Skin through rings of equal length. out = direction it is seen from; without it the result must be a solid and faces outward."""
    R = [np.asarray(r, float) for r in rings]; n = len(R[0]); P = np.concatenate(R); m = n if closed else n - 1; F = [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in range(len(R) - 1) for j in range(m)]; k = (len(R) - 1) * n
    if cap or caps: F.append([k + j for j in range(n)])
    if caps: F.append([j for j in range(n)][::-1])
    A = areas(P, F); s = (A @ np.asarray(out, float)).sum() if out is not None else (A * np.array([P[f].mean(0) - P.mean(0) for f in F])).sum(); return P, F if s > 0 else [f[::-1] for f in F]


def join2(*g):
    P, F, k = [], [], 0
    for p, f in g: P.append(np.asarray(p, float)); F += [[k + v for v in q] for q in f]; k += len(p)
    return np.concatenate(P), F


def clean(L, d=.0015):
    L = np.asarray(L, float); o = [L[0]]
    for p in L[1:]:
        if np.linalg.norm(p - o[-1]) > d: o.append(p)
    if np.linalg.norm(o[0] - o[-1]) < d: o.pop()
    return np.array(o)


def whole(H):
    """Half outline, centre line to centre line, to the full loop."""
    H = np.asarray(H, float).copy(); H[[0, -1], 1] = 0; return clean(np.concatenate([H, H[-2:0:-1] * (1, -1, 1)]))


on_body = (land, normal)
on_cab = (lambda p: np.stack([p[:, 0], p[:, 1], cab(p[:, 0], p[:, 1])], 1), lambda p: np.array([cab_normal(q) for q in p]))


def inset(L, d, deep=0.0, closed=True, on=on_body, axis=None):
    """Outline moved inward by d (a number or one per point) along the surface, then sunk by deep (along the normal, or along axis).
    Edges too short for the move are dropped and their neighbours run on to meet, as a mitred frame would; point count stays the same."""
    L = np.asarray(L, float); n = len(L); N = on[1](L); a, b = unit_(L - np.roll(L, 1, 0)), unit_(np.roll(L, -1, 0) - L)
    if not closed: a[0], b[-1] = b[0], a[-1]
    w = unit_(np.cross(N, a)) + unit_(np.cross(N, b)); w = w * 2 / np.maximum((w * w).sum(1, keepdims=True), .9); c = L.mean(0); s = np.sign((np.cross(L - c, np.roll(L, -1, 0) - c) * N).sum()); q = L + w * s * np.reshape(d, (-1, 1) if np.ndim(d) else (1, 1))
    m = n if closed else n - 1; e = b[:m]; live = list(range(m)); start = [q[i] for i in range(m)]; end = [q[(i + 1) % n] for i in range(m)]; at = {}
    def meet(i, k):                                                          # where the moved edges i and k cross
        if k == (i + 1) % n: return q[k]
        u, v = e[i], e[k]; g = u @ v; r = start[k] - start[i]
        if abs(g) > .985: return (end[i] + start[k]) / 2
        t = (r @ u - g * (r @ v)) / (1 - g * g); h = (g * (r @ u) - r @ v) / (1 - g * g); return (start[i] + u * t + start[k] + v * h) / 2
    for _ in range(n):
        z = len(live); joints = [meet(live[i], live[(i + 1) % z]) for i in range(z)]
        if not closed: joints[-1] = q[-1]
        head = [joints[i - 1] if closed or i else q[0] for i in range(z)]; bad = [((joints[i] - head[i]) @ e[live[i]], i) for i in range(z)]; worst, i = min(bad)
        if worst > -1e-9 or z < 5: break
        live.pop(i)
    o = q.copy(); z = len(live)
    for i in range(z):
        for k in range(live[i] + 1, (live[i + 1] if i + 1 < z else live[0] + n if closed else n - 1) + 1): o[k % n] = joints[i]
    if not closed: o[0], o[-1] = q[0], q[-1]
    q = on[0](o); return q - (on[1](q) if axis is None else np.asarray(axis, float)) * deep


def rounded(P, r, n=2):
    """Closed polygon with its corners rounded; every corner gives n + 1 points, so two polygons with matching corners stay paired."""
    P = np.asarray(P, float); o = []
    for a, b, c in zip(np.roll(P, 1, 0), P, np.roll(P, -1, 0)):
        u, v = a - b, c - b; lu, lv = np.linalg.norm(u), np.linalg.norm(v); p, q = b + u / lu * min(r, .42 * lu), b + v / lv * min(r, .42 * lv)
        o += [p * (1 - t) ** 2 + 2 * b * t * (1 - t) + q * t * t for t in np.linspace(0, 1, n + 1)]
    return np.array(o)


def ribbon(A, B, low, high, bev=.2, closed=False, out=None, on=on_body, mid=0):
    """Raised strip between two rails: sides from depth low up to depth high, the edges bevelled by a fraction of the width."""
    A, B = np.asarray(A, float), np.asarray(B, float); fr = [0, bev, 1 - bev, 1] if not mid else [0, bev, .5, 1 - bev, 1]; hs = [low, high, high, low] if not mid else [low, high, high - mid, high, low]; R = []
    for t, h in zip(fr, hs): q = on[0](A * (1 - t) + B * t); R.append(q - on[1](q) * (np.zeros((len(q), 1)) + (h if np.ndim(h) else np.array([[h]]))))
    R = np.stack(R); P = R.transpose(1, 0, 2); o = on[1](on[0](A))[len(A) // 2] if out is None else out; n, m = P.shape[:2]; k = n if closed else n - 1; V = P.reshape(-1, 3); F = [[i * m + j, i * m + j + 1, (i + 1) % n * m + j + 1, (i + 1) % n * m + j] for i in range(k) for j in range(m - 1)]
    if (areas(V, F) @ o).sum() < 0: F = [f[::-1] for f in F]
    if not closed:
        for e, d in ((range(m), A[0] - A[1]), (range((n - 1) * m, n * m), A[-1] - A[-2])):
            f = list(e); F.append(f if areas(V, [f])[0] @ d > 0 else f[::-1])
    return V, F


def oval(c, e1, e2, a, b, n, q=2.0, turn=0.0):
    t = turn + np.arange(n) * 2 * np.pi / n; r = (np.abs(np.cos(t)) ** q + np.abs(np.sin(t)) ** q) ** (-1 / q); return np.asarray(c) + np.outer(a * r * np.cos(t), e1) + np.outer(b * r * np.sin(t), e2)


def lathe(prof, n=48):
    """(y, r) profile turned round the axle (axis y)."""
    a = np.arange(n) * 2 * np.pi / n; P = np.array([[r * np.cos(t), y, r * np.sin(t)] for y, r in prof for t in a]); F = [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in range(len(prof) - 1) for j in range(n)]; return P, F


def inside(q, poly):
    """Which 2D points lie in a polygon."""
    x, y = q[:, 0][:, None], q[:, 1][:, None]; a, b = poly, np.roll(poly, -1, 0); c = (a[:, 1] > y) != (b[:, 1] > y); return (c & (x < (b[:, 0] - a[:, 0]) * (y - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1e-12, b[:, 1] - a[:, 1]) + a[:, 0])).sum(1) % 2 == 1


def mesh_bars(loop, pitch, rise, z0, depth, half=.0030, thick=.009, flat=False):
    """Expanded-metal mesh filling an outline on the nose: crossing strands with a ridge, so every cell is a real hole."""
    poly = loop[:, 1:]; ym = np.abs(poly[:, 0]).max() + .02; yy = np.linspace(0, ym, 120); c = from_front(yy, yy * 0 + z0); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))]; at = lambda v: np.sign(v) * np.interp(np.abs(v), s, yy)
    ni = int(s[-1] / pitch * 2) + 1; lo, hi = poly[:, 1].min(), poly[:, 1].max(); nj = int((hi - lo) / rise * 2) + 2; S = []
    for j in range(-1, nj):
        for i in range(-ni, ni + 1):
            if (i + j) % 2: continue
            for d in (1, -1): S.append([(at(i * pitch / 2), lo + j * rise / 2), (at((i + d) * pitch / 2), lo + (j + 1) * rise / 2)])
    S = np.array(S); t = np.linspace(0, 1, 17); ins = np.stack([inside(S[:, 0] * (1 - v) + S[:, 1] * v, poly) for v in t], 1); V, F = [], []; keep = ins.any(1); S, ins = S[keep], ins[keep]; a = np.maximum(t[ins.argmax(1)] - .03, 0)[:, None]; b = np.minimum(t[16 - ins[:, ::-1].argmax(1)] + .03, 1)[:, None]; A, B = S[:, 0] * (1 - a) + S[:, 1] * a, S[:, 0] * (1 - b) + S[:, 1] * b
    ok = np.linalg.norm(B - A, axis=1) > .004; A, B = from_front(*A[ok].T), from_front(*B[ok].T); NA, NB = normal(A), normal(B); w = unit_(np.cross(NA, B - A)) * half; A = A - X * depth; B = B - X * depth; NA = NB = np.repeat(X[None], len(A), 0); k = len(A)
    P = np.concatenate([A + w - NA * thick, A, A - w - NA * thick, B + w - NB * thick, B, B - w - NB * thick]); F = []
    if flat: P = np.concatenate([A + w, A - w - NA * thick * .7, B + w, B - w - NB * thick * .7]); F = [[i, i + 2 * k, i + 3 * k, i + k] for i in range(k)]
    else: F = [q for i in range(k) for q in ([i, i + 3 * k, i + 4 * k, i + k], [i + k, i + 4 * k, i + 5 * k, i + 2 * k])]
    F = [f if a_ @ NA[f[0] % k] > 0 else f[::-1] for f, a_ in zip(F, areas(P, F))]; return P, F


GLYPH = {"D": [[(0, 0), (0, 1), (.45, 1), (.7, .75), (.7, .25), (.45, 0), (0, 0)]], "A": [[(0, 0), (.36, 1), (.72, 0)], [(.16, .32), (.56, .32)]], "N": [[(0, 0), (0, 1), (.7, 0), (.7, 1)]], "T": [[(0, 1), (.76, 1)], [(.38, 1), (.38, 0)]], "O": [[(.2, 0), (0, .2), (0, .8), (.2, 1), (.5, 1), (.7, .8), (.7, .2), (.5, 0), (.2, 0)]],
         "M": [[(0, 0), (0, 1), (.42, .35), (.84, 1), (.84, 0)]], "E": [[(.62, 1), (0, 1), (0, 0), (.62, 0)], [(0, .52), (.52, .52)]], "S": [[(.64, 1), (.1, 1), (0, .88), (0, .62), (.1, .5), (.54, .5), (.64, .38), (.64, .12), (.54, 0), (0, 0)]]}


def lettering(text, y, z, h, space, tall=.0025, w=.15, dent=None):
    """Raised letters of our own on the tail, reading from outside. y is the left end as seen from behind."""
    G = []
    for ch in text:
        for st in GLYPH[ch]:
            st = np.array(st, float); d = unit_(np.diff(st, axis=0)); n = np.stack([-d[:, 1], d[:, 0]], 1); m = np.concatenate([n[:1], n[:-1] + n[1:], n[-1:]]); m = m * np.minimum(2 / np.maximum((m * m).sum(1), 1e-9), 1)[:, None] if len(st) > 2 else np.repeat(n, 2, 0)
            if np.allclose(st[0], st[-1]): e = n[0] + n[-1]; m[0] = m[-1] = e * 2 / (e @ e)
            else: m[0], m[-1] = n[0], n[-1]
            a, b = st + m * w / 2, st - m * w / 2; f = lambda q: from_rear(y - q[:, 0] * h, z + q[:, 1] * h); G.append(ribbon(f(a), f(b), .0005, -tall, .12))
        y -= space
    return join2(*G)


# ---------------------------------------------------------------- front: lamps, grille, intake, fog pockets
X = np.array([1.0, 0, 0])
mir = lambda v: land(np.array(v, float))
DRL_O = [(3.564, .850, 1.049), (3.823, .556, 1.033), (3.838, .537, 1.022), (3.812, .606, .889), (3.725, .749, .886), (3.590, .902, .902), (3.540, .914, .959), (3.550, .874, 1.033)]
DRL_I = [(3.632, .830, 1.018), (3.820, .588, 1.010), (3.820, .604, .994), (3.800, .640, .914), (3.718, .757, .918), (3.604, .885, .925), (3.590, .893, .942), (3.606, .872, .990)]
LENS_A = [(3.625, .863, .934), (3.610, .875, .950), (3.632, .844, .999), (3.640, .825, 1.010), (3.704, .755, 1.005), (3.722, .744, .984), (3.712, .765, .941), (3.699, .780, .931)]
LENS_B = [(3.735, .732, .970), (3.745, .700, 1.003), (3.818, .606, .999), (3.818, .602, .985), (3.805, .640, .930), (3.752, .712, .932)]
FOG = [(3.768, .845, .612), (3.780, .838, .640), (3.796, .806, .660), (3.900, .668, .655), (3.900, .690, .610)]
MESA = [(-.036, -.012), (-.020, .004), (-.016, .013), (.013, .013), (.018, .002), (.026, -.002), (.036, -.012)]                                   # our own badge: a flat-topped hill over a bar


def badge(at, e1, e2, n, k=1.0, h=.004):
    """The Danton Mesa emblem: hill and ground line, raised, bevelled."""
    G = []
    for q in (np.array(MESA), np.array([(-.036, -.022), (-.036, -.0165), (.036, -.0165), (.036, -.022)])):
        q = q * k; c = q.mean(0); s = c + (q - c) * (1 - .0016 / np.abs(q - c).max(0)); f = lambda v, d: at + np.outer(v[:, 0], e1) + np.outer(v[:, 1], e2) + n * d; G.append(loft([f(q, 0), f(q, h * .6), f(s, h)], out=n, cap=True))
    return join2(*G)


def projector(H, r, deep, inner):
    """One lamp in the housing: black bezel, reflector funnel, round lens."""
    H = rounded(mir(H), .010, 1); c = land(H.mean(0)[None])[0]; n = normal(c[None])[0]; n = unit_(n + .35 * X); c = c - n * deep; e1 = unit_(np.cross((0, 0, 1), n)); e2 = np.cross(n, e1); d = H - c; t = np.arctan2(d @ e2, d @ e1); ring = lambda rr, h: c + rr * (np.outer(np.cos(t), e1) + np.outer(np.sin(t), e2)) + n * h
    put("Front_Lamp", "Black", loft([inset(H, -.0055, .034), inset(H, -.0045, .017), inset(H, .001, .0155), inset(H, .004, .020)], out=n))
    put("Front_Lamp", inner, loft([inset(H, .0035, .0195), ring(r * 1.16, .004)], out=n)); 
    t = np.arange(16) * np.pi / 8; put("Front_Lamp", "Black", loft([ring(r * 1.17, .003), ring(r * 1.09, .0100), ring(r * .98, .007)], out=n)); put("Front_Lamp", "Glass" if inner == "Bezel" else "Optic", loft([ring(r, .007), ring(r * .82, .0135), ring(r * .45, .018)], out=n, cap=True))


def front(L, skins):
    o = np.array(L["LAMP"]); a, b = (int(np.argmin(np.linalg.norm(o - q, axis=1))) for q in (land([3.628, .812, 1.062]), land([3.520, .928, .958]))); c = Curve(np.array([o[b], (3.545, .900, 1.015), (3.580, .862, 1.048), o[a]])).seg(1, 0, 6); o = clean(np.concatenate([o[:a], c, o[b + 1:]]))
    put("Front_Lamp", "Black", loft([inset(o, -.0035, .0012), inset(o, .002, .002), inset(o, .0045, .006)], out=X))
    put("Front_Lamp", "Bezel", loft([inset(o, .004, .0055), inset(o, .008, .030), inset(o, .016, .050)], out=X, cap=True)); put("Front_Lamp", "Lens", skins["Lamp_Head"])
    a, b = rounded(mir(DRL_O), .016), rounded(mir(DRL_I), .010); b = land(b * .85 + a * .15); ring = lambda q, d: q - normal(q) * d; 
    for ids in (np.r_[21:24, 0:6], np.r_[9:18]):                             # two bars, each with a tooth pointing in between the projectors
        A, B = a[ids], b[ids]; e = np.diff(B, axis=0); h = np.clip(((b.mean(0) - B[:-1]) * e).sum(1) / (e * e).sum(1), .02, .98); i = int(np.argmin(np.linalg.norm(B[:-1] + e * h[:, None] - b.mean(0), axis=1))); w = np.linalg.norm(e[i]); t = np.clip(h[i] + np.array([-.022, -.008, .008, .022]) / w, .01, .99)[:, None]; u, v = A[i] + (A[i + 1] - A[i]) * t, B[i] + (B[i + 1] - B[i]) * t; v = v + unit_(v - u) * np.array([0, .011, .011, 0])[:, None]; A, B = land(np.concatenate([A[:i + 1], u, A[i + 1:]])), land(np.concatenate([B[:i + 1], v, B[i + 1:]]))
        S_ = np.stack([ring(A, .034), ring(A, .0125), ring(land(A * .8 + B * .2), .010), ring(land(A * .25 + B * .75), .014), ring(B, .034)], 1); put("Front_Lamp", "Clear", loft(list(S_), caps=True))
    projector(LENS_A, .027, .036, "Bezel"); projector(LENS_B, .025, .036, "Reflector")
    # grille
    g = whole(L["GRILLE"]); y, z = np.abs(g[:, 1]), g[:, 2]; low = 1 - step(z, .90, 1.0); d = .011 + low * (.012 + .024 * step(y, .24, .36)) + .010 * (1 - low) * step(y, .40, .50)
    put("Front_Grille", "Black", loft([inset(g, -.0035, .0020), inset(g, .0015, -.0012), inset(g, d * .80, .0030), inset(g, d, .0080, axis=X), inset(g, d + .003, .036, axis=X)], out=X), 1); put("Front_Grille", "Dark", loft([inset(g, d + .001, .034, axis=X), inset(g, d + .004, .052, axis=X)], out=X, cap=True), 1)
    put("Front_Grille", "Grille", mesh_bars(inset(g, d + .0015), .051, .032, .95, .0150), 1)
    c = from_front(.335, .968); n = normal(c[None])[0]; e1 = unit_(np.cross((0, 0, 1), n)); put("Front_Grille", "Chrome", badge(c - n * .0125, e1, np.cross(n, e1), n, 1.0, .008), 1)
    # lower intake: frame, bar, mesh
    g = whole(L["INTAKE"]); put("Front_Intake", "Trim", loft([inset(g, -.0035, .0015), inset(g, .003, .002), inset(g, .008, .009, axis=X), inset(g, .012, .045, axis=X)], out=X), 1); put("Front_Intake", "Dark", loft([inset(g, .010, .042, axis=X), inset(g, .013, .058, axis=X)], out=X, cap=True), 1)
    s = np.array(L["INTAKE"])[8:17]; s = s[np.argsort(s[:, 2])]; u = np.linspace(-1, 1, 15); u = np.sign(u) * np.abs(u) ** .85; R = []
    for zz, dp in ((.6035, .030), (.599, .009), (.588, .0045), (.532, .0065), (.519, .013), (.515, .036)): q = from_front(u * (np.interp(zz, s[:, 2], s[:, 1]) - .004), u * 0 + zz); R.append(q - normal(q) * dp)
    put("Front_Intake", "Trim", loft(R, closed=False, out=X), 1); m = inset(g, .006); m = m.copy(); m[:, 2] = np.minimum(m[:, 2], .520); put("Front_Intake", "Grille", mesh_bars(m, .062, .038, .44, .019, .0040, flat=True), 1)
    # fog pocket: lamp on top, slats in the leg
    v = clean(L["VENT"]); put("Front_Fog", "Black", loft([inset(v, -.0035, .0015), inset(v, .002, .0025), inset(v, .006, .030), inset(v, .010, .042)], out=X)); put("Front_Fog", "Dark", loft([inset(v, .008, .040), inset(v, .012, .044)], out=X, cap=True))
    q = rounded(mir(FOG), .010, 1); put("Front_Fog", "Black", loft([inset(q, -.002, .030), inset(q, -.001, .0075), inset(q, .003, .0070), inset(q, .005, .011)], out=X)); put("Front_Fog", "Reflector", loft([inset(q, .0045, .0105), inset(q, .016, .030)], out=X, cap=True)); put("Front_Fog", "Lens", loft([inset(q, .002, .0085), inset(q, .008, .0075)], out=X, cap=True))
    c = from_front(.752, .634); n = unit_(normal(c[None])[0] + .6 * X); e1 = unit_(np.cross((0, 0, 1), n)); e2 = np.cross(n, e1); put("Front_Fog", "Optic", loft([oval(c - n * .027, e1, e2, .0165, .0165, 12), oval(c - n * .014, e1, e2, .0155, .0155, 12), oval(c - n * .010, e1, e2, .009, .009, 12)], out=n, cap=True))
    vi, vo = L["VENT"][:9], L["VENT"][9:18]; ci, co = Curve(vi, drop=False), Curve(vo, drop=False)
    for t in (.10, .23, .36, .49):
        a, b = ci.at(t), co.at(1 - t * .86); q = land(np.stack([a, (a + b) / 2, b])); n = normal(q); dz = np.array([0, 0, .010]); put("Front_Fog", "Trim", loft([q - n * .034 + dz * 1.6, q - n * .007 + dz * .35, q - n * .008 - dz * .25, q - n * .034 - dz * .2], closed=False, out=X))
    # side marker in front of the arch
    fa = L["MARK"]; p = fa.seg(fa.near((3.485, .95, .728)), fa.near((3.545, .91, .600)), 6); t = unit_(np.gradient(p, axis=0)); N = normal(p); w = np.cross(t, N); w *= np.sign(w[:, :1]); k = np.array([.55, .9, 1, 1, 1, .9, .6])[:, None]; put("Front_Marker", "Amber", ribbon(land(p + w * .006), land(p + w * (.006 + .025 * k)), .001, -.0035, .14))


# ---------------------------------------------------------------- rear: lamp bar, plate, exhaust, reflectors
def cup(k, mt, deep, out, sides=2, area="Rear_Gate"): put(area, mt, loft([inset(k, -.005, .0014), inset(k, .0015, .0020), inset(k, .0075, deep * .70), inset(k, .0175, deep)], out=out, cap=True), sides)


def rear(L, skins):
    out = np.array([-1.0, .25, 0]); h = np.array(L["BAR"]); g0 = whole(h); g = g0.copy(); k = (step(np.abs(g[:, 1]), .80, .83) * step(g[:, 2], 1.14, 1.18))[:, None]
    for _ in range(14): g = land(g * (1 - k) + k * (.5 * g + .25 * np.roll(g, 1, 0) + .25 * np.roll(g, -1, 0)))             # the real lamp's upper corner is round
    put("Rear_Lamp", "Black", loft([inset(g0, -.0035, .0012), inset(g, .002, .0015), inset(g, .0045, .006), inset(g, .0065, .021)], out=out), 1)
    for k in ("Lamp_Bar", "Lamp_Tail"):
        P, F, N, c = skins[k + "*"]; put("Rear_Lamp", "Bezel", (P - N * .0145, F), 1 if c else 2); put("Rear_Lamp", "Lens", (P + N * .001, F), 1 if c else 2)
    y, z = np.abs(g[:, 1]), g[:, 2]; up = step(z, 1.195, 1.215); mid = 1 - step(y, .36, .50); side_ = step(y, .72, .80); d1 = up * (.028 - .004 * mid) + (1 - up) * (.046 - .022 * mid); d1 = d1 * (1 - side_) + .042 * side_
    put("Rear_Lamp", "TailRed", ribbon(inset(g, .0055), inset(g, d1), .0155, .0095, .16, closed=True, out=out, mid=.0018), 1)
    flute = np.array([.0075, .0125] * 6 + [.0075])[:, None]; pad = lambda A, B, m, hi=.0090: put("Rear_Lamp", m, ribbon(A, B, .0155, hi, .06, out=out)); ln = lambda p, q, n=4: from_rear(np.linspace(p[0], q[0], n + 1), np.linspace(p[1], q[1], n + 1))
    pad(ln((.416, 1.187), (.690, 1.187), 12), ln((.470, 1.141), (.690, 1.139), 12), "Reflector", flute); pad(ln((.480, 1.133), (.690, 1.131)), ln((.505, 1.108), (.690, 1.106)), "TailRed"); pad(ln((.511, 1.101), (.690, 1.099)), ln((.532, 1.073), (.690, 1.072)), "TailRed")
    m = lambda q: Curve(mir(q)); n = 7
    pad(m([(-.975, .718, 1.187), (-.936, .764, 1.186), (-.900, .790, 1.185), (-.864, .813, 1.183)]).seg(0, 1, 8), m([(-.975, .718, 1.139), (-.936, .764, 1.138), (-.906, .786, 1.138), (-.884, .799, 1.140)]).seg(0, 1, 8), "Reflector", flute[:9])
    pad(m([(-.976, .717, 1.131), (-.933, .763, 1.130), (-.883, .798, 1.132), (-.864, .809, 1.144), (-.851, .817, 1.163), (-.842, .822, 1.185)]).seg(0, 1, n), m([(-.976, .715, 1.106), (-.936, .757, 1.105), (-.891, .792, 1.109), (-.857, .811, 1.126), (-.838, .821, 1.156), (-.826, .828, 1.186)]).seg(0, 1, n), "TailRed")
    pad(m([(-.976, .714, 1.099), (-.935, .756, 1.098), (-.886, .793, 1.102), (-.850, .814, 1.122), (-.829, .824, 1.151), (-.817, .831, 1.187)]).seg(0, 1, n), m([(-.976, .712, 1.073), (-.934, .754, 1.072), (-.886, .791, 1.077), (-.846, .815, 1.106), (-.818, .827, 1.141), (-.800, .836, 1.188)]).seg(0, 1, n), "TailRed")
    q = L["SPLIT"]; w = unit_(np.cross(normal(q), np.gradient(q, axis=0))); put("Rear_Lamp", "Dark", ribbon(land(q - w * .0028), land(q + w * .0028), .004, -.0016, .3, out=out))
    put("Rear_Lamp", "Silver", lettering("DANTON", .200, 1.1915, .0260, .0760, .0060, .24), 1)
    y_ = np.linspace(-.50, .50, 13); e_ = step(np.abs(y_), .36, .50); put("Rear_Lamp", "TailRed", ribbon(from_rear(y_, 1.232 - .018 * e_), from_rear(y_, 1.180 + .026 * e_), .0155, .0035, .10, out=out, mid=.0006), 1)
    # underside of the bar, over the hollow for the plate
    q = h[-9:]; q = q[q[:, 1] < .40]; q = np.concatenate([q, q[-2::-1] * (1, -1, 1)]); put("Rear_Lamp", "Black", loft([q + (.001, 0, .0005), q + (.016, 0, -.001), q + (.034, 0, .001)], closed=False, out=(-.1, 0, -1)), 1)
    c = from_rear(0, 1.083); c = c + X * (hollow(0, 1.083) - .013); e2 = unit_(from_rear(0, 1.14) + X * hollow(0, 1.14) - from_rear(0, 1.05) - X * hollow(0, 1.05)); e1 = np.array([0, -1.0, 0]); n = unit_(np.cross(e1, e2)); n = -n if n[0] > 0 else n
    q = lambda a, b, d: np.array([c + e1 * a * u + e2 * b * v + n * d for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]); put("Rear_Plate", "Black", loft([q(.160, .083, -.012), q(.160, .083, .004), q(.1565, .0795, .006), q(.150, .073, .006), q(.149, .072, .002)], out=n), 1); put("Rear_Plate", "Plate", loft([q(.1495, .0725, .0030), q(.148, .071, .0034)], out=n, cap=True), 1)
    # gate handle: cup, frame, pull
    k = L["CUP"][2]; cup(k, "Paint", .020, out, 1); put("Rear_Gate", "Black", loft([inset(k, -.005, .0005), inset(k, -.004, -.0025), inset(k, .001, -.0025), inset(k, .003, .004)], out=out), 1); t = np.linspace(-.074, .074, 9); put("Rear_Gate", "Black", ribbon(from_rear(t, .915 - 1.6 * t * t), from_rear(t, .893 + 1.0 * t * t), .012, -.001, .2, out=out), 1)
    put("Rear_Gate", "Silver", lettering("MESA", .520, .905, .020, .0235, .0025, .20), 1)
    # step pad, reflectors
    yy = np.linspace(-.545, .545, 15); zz = .792 - .006 * (yy / .55) ** 2; put("Rear_Bumper", "Trim", ribbon(from_rear(yy, zz - .005), from_rear(yy, zz - .044), .001, -.0030, .12, out=out), 1)
    y_ = np.linspace(.600, .735, 5); put("Rear_Bumper", "Red", ribbon(from_rear(y_, y_ * 0 + .672), from_rear(y_, y_ * 0 + .648), .001, -.0035, .16, out=out))
    # exhaust
    k = L["CUP"][3]; put("Rear_Exhaust", "Trim", loft([inset(k, -.003, .001), inset(k, .002, .002), inset(k, .006, .030)], out=out)); put("Rear_Exhaust", "Dark", loft([inset(k, .004, .028), inset(k, .008, .060)], out=out, cap=True))
    c = from_rear(.545, .474); ax = unit_(np.array([-1.0, .06, -.10])); e1 = unit_(np.cross(ax, (0, 0, 1))); e2 = np.cross(e1, ax); rg = lambda r, d: oval(c + ax * d, e1, e2, r, r * .98, 16); put("Rear_Exhaust", "Cap", loft([rg(.0425, -.060), rg(.0440, .010), rg(.0425, .0150), rg(.0395, .0140), rg(.0380, -.045)], out=ax)); put("Rear_Exhaust", "Dark", loft([rg(.038, -.042), rg(.030, -.046)], out=ax, cap=True))


# ---------------------------------------------------------------- glass edges, mirrors, handles, rails, wipers
def wiper(a, b, on, up, w0=.010, h0=.011, piv=.016):
    """Arm on a pivot with a blade under it, following the glass."""
    t = np.linspace(0, 1, 7); p = on[0](np.outer(1 - t, a) + np.outer(t, b)); N = on[1](p); d = unit_(np.gradient(p, axis=0)); s = np.cross(N, d); wd = np.interp(t, [0, .2, 1], [w0 * 1.3, w0, w0 * .45]); hg = np.interp(t, [0, .3, 1], [h0 * 1.6, h0 * 1.4, h0]); e1 = d[0]; c, s_, n_ = p[1:], s[1:], N[1:]
    return join2(loft([np.array([p[i] + s[i] * wd[i] * u + N[i] * (hg[i] * v + up) for u, v in ((-1, .35), (-.5, 1), (.5, 1), (1, .35))]) for i in range(7)], out=N[3], closed=False), loft([oval(p[0], e1, s[0], piv, piv, 10), oval(p[0] + N[0] * .020, e1, s[0], piv * .9, piv * .9, 10)], out=N[0], cap=True),
                 loft([c + s_ * .004 - n_ * .001, c + s_ * .003 + n_ * (up + .004), c - s_ * .003 + n_ * (up + .004), c - s_ * .004 - n_ * .001], closed=False, out=N[3]))


def on_glass(up=.0011):
    """Puts points a hair above the glass as it is really built, flats and all, so the black edge band never dips under a pane."""
    from mathutils.bvhtree import BVHTree; from mathutils import Vector
    V, F = [], []
    for p in PARTS:
        if isinstance(p, tuple) or p.mat != "Glass": continue
        for s in ((1,) if p.centre else (1, -1)): F += [[i + len(V) for i in f] for f in p.F]; V += (p.P * (1, s, 1)).tolist()
    T = BVHTree.FromPolygons(V, F)
    def lay(q, up=up):
        o = []
        for v in q:
            h, n, _, d = T.find_nearest(Vector(v)); n = np.array(n); n = n if n @ (v - np.array([1.0, 0, .6])) > 0 else -n; o.append(np.array(h) + n * up)
        return np.array(o)
    return lay


def greenhouse(L):
    Y = np.array([0, 1.0, .2]); og = on_glass(); rim = lambda a, b, up=.0030, **k: loft([og(a, up), og((a + b) / 2, up), og(b, up)], **k)
    for nm in ("FG", "RG", "QG"):
        o = clean(L[nm], .004); put("Glass_Seal", "Band", loft([inset(o, -.0035, .0008), inset(o, .0085, -.0006)], out=Y)); put("Glass_Band", "Band", rim(inset(o, .007, .0034), inset(o, .030 if nm != "FG" else .022, .0034), out=Y))
    o = whole(L["WS"]); f = np.array(L["RWE"]); f[-1, 1] = 0; i = int(np.argmax(np.linalg.norm(np.diff(f, axis=0) * (0, 1, 0), axis=1) * (np.arange(len(f) - 1) < 8))); f = np.concatenate([f[:i + 1], land(f[i] + (f[i + 1] - f[i]) * np.array([.12, .28, .5, .75])[:, None]), f[i + 1:]]); f = np.concatenate([f, f[-2::-1] * (1, -1, 1)]); k = step(-o[:, 0], -2.75, -2.3); put("Glass_Seal", "Band", loft([inset(o, -.0030, .0020), inset(o, .008, .0010, on=on_cab)], out=(1, 0, 1)), 1); put("Glass_Band", "Band", rim(inset(o, .006, .0042, on=on_cab), inset(o, .050 - .012 * k, .0042, on=on_cab), .0032, out=(1, 0, 1)), 1)
    put("Glass_Seal", "Band", loft([inset(f, -.0035, .0008, False), inset(f, .0065, .0006, False)], closed=False, out=(-1, 0, .5)), 1); put("Glass_Band", "Band", rim(inset(f, .005, .0024, False), inset(f, .045, .0024, False), closed=False, out=(-1, 0, .5)), 1)
    # satin strip along the top of the sill
    x = np.linspace(.60, 2.50, 11); z = .418 - .010 * step(x, 1.0, 2.5); put("Sill", "Chrome", ribbon(from_side(x, z - .002), from_side(x, z - .026), .001, -.0035, .2))
    # door handles
    for k, x0, z0 in ((0, 1.522, 1.104), (1, .400, 1.134)):
        cup(L["CUP"][k], "Paint", .019, Y, area="Handles"); t = np.array([-1, -.94, -.8, -.4, 0, .4, .8, .94, 1]); x = x0 + .122 * t; p = from_side(x, z0 - .045 * (x - x0) + .004); N = normal(p); up = np.cross(unit_(np.gradient(p, axis=0)), N); up *= np.sign(up[:, 2:]); h = -.013 + .038 * (1 - np.abs(t) ** 4.5); hw = .0150 * (1 - .5 * np.abs(t) ** 6); a = np.arange(6) * np.pi / 3
        put("Handles", "Paint", loft([p[i] + N[i] * h[i] + np.outer(np.sin(a) * hw[i], up[i]) + np.outer(np.cos(a) * .0072, N[i]) for i in range(9)], caps=True))
    # mirrors
    c = np.array([2.135, .995, 1.318])
    def sec(dx, k): q = oval(c + (0, -.006 * (1 - k), .006 * (1 - k)), (0, 1, 0), (0, 0, 1), .100 * k, .088 * k, 24, 3.2, np.pi / 24); q[:, 0] += dx - .22 * (q[:, 1] - c[1]) + .10 * (q[:, 2] - c[2]); return q
    put("Mirrors", "Black", loft([sec(*v) for v in ((.084, .30), (.078, .58), (.058, .83), (.020, .965), (-.036, 1.0), (-.054, .965), (-.047, .90))])); put("Mirrors", "Black", loft([sec(.084, .30), sec(.0855, .08)], out=X, cap=True)); put("Mirrors", "Mirror", loft([sec(-.0475, .905), sec(-.0475, .5)], out=-X, cap=True))
    e = lambda q, a, b: oval(np.array(q), (1, 0, 0), (0, 0, 1), a, b, 8, 3); put("Mirrors", "Black", loft([e((2.205, .845, 1.250), .060, .022), e((2.195, .885, 1.248), .050, .018), e((2.150, .925, 1.252), .040, .020), e((2.135, .960, 1.262), .034, .020)], caps=True))
    # roof rails: low, on three feet
    T = np.r_[0, .02, .05, .09, .2, .35, .5, .65, .8, .91, .95, .98, 1]; x = 1.18 - 1.60 * T; ry = lambda v: .560 - .02 * step(v, .6, 1.2); p = from_top(x, ry(x)); N = normal(p); w = np.array([0, 1.0, 0]); a = np.arange(8) * np.pi / 4 + np.pi / 8
    lift = np.array([-.004, .010, .022, .027, .028, .028, .028, .028, .028, .027, .022, .010, -.004]); th = np.array([.004, .008] + [.0085] * 9 + [.008, .004]); put("Rails", "Black", loft([p[i] + N[i] * lift[i] + np.outer(np.cos(a) * .0115, w) + np.outer(np.sin(a) * th[i], N[i]) for i in range(13)], caps=True))
    for x0 in (1.06, .38, -.30): q = from_top(np.array([x0 + .055, x0 - .055]), ry(np.array([x0, x0]))); n = normal(q)[0]; e1 = unit_(q[0] - q[1]); put("Rails", "Black", loft([oval(q.mean(0) - n * .002, e1, w, .055, .011, 8, 4), oval(q.mean(0) + n * .022, e1, w, .036, .0095, 8, 4)], out=n))
    put("Wipers", "Black", wiper((2.655, -.560, 0), (2.700, .010, 0), on_cab, .006), 1); put("Wipers", "Black", wiper((2.745, .110, 0), (2.640, .640, 0), on_cab, .006), 1); put("Wipers", "Black", wiper(from_rear(.02, 1.372), from_rear(-.330, 1.384), on_body, .004, .012, .014, .020), 1)
    # shark fin
    p = from_top(np.linspace(-.36, -.52, 6), np.zeros(6)); cr = ((-1, 0), (-.62, .45), (-.16, .95), (.16, .95), (.62, .45), (1, 0)); R = [np.array([q + (0, w_ * u, h_ * v - .003) for u, v in cr]) for q, h_, w_ in zip(p, (.004, .022, .040, .052, .058, .050), (.006, .022, .030, .033, .030, .020))]
    put("Rails", "Black", loft(R, closed=False, out=(0, 0, 1)), 1); f = [0, 1, 2, 3, 4, 5]; put("Rails", "Black", (R[-1], [f if areas(R[-1], [f])[0] @ X < 0 else f[::-1]]), 1)


# ---------------------------------------------------------------- wheels
SEG, WRAP = 64, 4
TREAD = [(.102, .2545), (.1185, .266), (.1270, .300), (.1262, .338), (.1200, .3640), (.1060, .3795), (.060, .3868), (-.060, .3868), (-.1060, .3795), (-.1240, .345), (-.100, .2545)]


def tire():
    """Road tire of 1,280 triangles: small blocks break the outline at the shoulder, grooves, sipes and lettering are in the maps."""
    y, r = np.array(TREAD).T; s = np.r_[0, np.cumsum(np.hypot(np.diff(y), np.diff(r)))]; v = s / s[-1]; dip = [0, 0, 0, 0, .0016, .0016, 0, 0, .0016, 0, 0]; n = SEG // WRAP
    V = np.array([((r[k] - (dip[k] if i % 2 else 0)) * np.cos(i * 2 * np.pi / SEG), y[k], (r[k] - (dip[k] if i % 2 else 0)) * np.sin(i * 2 * np.pi / SEG)) for k in range(len(y)) for i in range(SEG)]); F, U = [], []
    for k in range(len(y) - 1):
        for i in range(SEG): j, a = (i + 1) % SEG, i % n; F.append([k * SEG + i, k * SEG + j, (k + 1) * SEG + j, (k + 1) * SEG + i]); U.append([(a / n, v[k]), ((a + 1) / n, v[k]), ((a + 1) / n, v[k + 1]), (a / n, v[k + 1])])
    return V, F, U


def tire_maps(S=1024):
    """Normal and colour of the rubber: four grooves, sipes, shoulder slots on the notches of the mesh, ribs and our own lettering."""
    import vehicle_textures as T
    y, r = np.array(TREAD).T; s = np.r_[0, np.cumsum(np.hypot(np.diff(y), np.diff(r)))]; v = s / s[-1]; L = s[-1]; vr = (np.arange(S) + .5) / S; Y = np.interp(vr, v, y)[:, None]; R_ = np.interp(vr, v, r)[:, None]; aY = np.abs(Y); u = ((np.arange(S) + .5) / S)[None]; n = SEG // WRAP // 2; sm = T.smooth; arc = 2 * np.pi * .386 / WRAP; H = np.zeros((S, S))
    zig = .0025 * np.abs(((u * 18) % 1) * 2 - 1) - .00125; gr = np.zeros((S, S))
    for c, w in ((.026, .0048), (.067, .0048)): gr = np.maximum(gr, 1 - sm(np.abs(aY - c + zig), w * .75, w * 1.15))
    slit = lambda per, sl, a, b, at=0.0: 1 - sm(np.abs(((u * per + at + sl * Y / .03) % 1) - .5) / per * arc, a, b)                   # cuts across the tread, per of them in one wrap
    top_ = aY < .1015; a = slit(18, .35, .0010, .0022) * (aY > .030) * (aY < .063); b = slit(18, -.35, .0008, .0018) * (aY < .022); sh = slit(n * 3, .12, .0014, .0030, .75) * (aY > .074) * (R_ > .360); fine = slit(n * 3, .12, .0005, .0012, .25) * (aY > .076) * (aY < .112) * (R_ > .366)
    H -= 5.0 * gr + 1.6 * a + 1.2 * b + 3.2 * sh + .9 * fine; side_ = (R_ < .352) * np.ones((1, S)); rib = lambda p, q, h: h * sm(R_, p - .0007, p + .0007) * (1 - sm(R_, q - .0007, q + .0007)) * side_; H += rib(.2590, .2635, .9) + rib(.2675, .2690, .6) + rib(.3330, .3342, .5) + rib(.3380, .3392, .5) + (((u * 160) % 1) < .5) * rib(.3420, .3470, .4)
    def text(t, h, x, rr): q = T.subdivide(T.text_segs(t, h, x, rr, bold=0.0, tracking=.06)[0], .001); return T.fill(np.stack([q[..., 0] / (.305 * 2 * np.pi / WRAP) * S, np.interp(q[..., 1], r[:5], v[:5]) * S], -1), S, S, 2)
    tx = np.maximum(text("HALVORA PURSUIT", .0190, .030, .3010), text("265/50R20 107W  M+S", .0090, .055, .2810)); H += .9 * T.blur(tx, .8) + T.fnoise(S, S, 1.0, 3) * .05
    nm = T.normal_map(H.astype(np.float32), (R_ * 2 * np.pi / WRAP / S * 1000).astype(np.float32), L * 1000 / S); dark = np.clip(.95 * gr + .6 * a + .5 * b + .8 * sh + .35 * fine, 0, 1); c = (np.where(top_, .19, .155) + .012 * T.fnoise(S, S, 2.0, 5) + .035 * T.blur(tx, .6)) * (1 - .75 * dark); return nm, np.repeat(np.clip(c, 0, 1)[..., None], 3, -1).astype(np.float32)


def image(name, arr, srgb=False):
    """Float array, rows bottom first, to an image kept inside the .blend."""
    h, w = arr.shape[:2]; im = bpy.data.images.new(name, w, h, alpha=False, float_buffer=False); im.colorspace_settings.name = "sRGB" if srgb else "Non-Color"; a = np.ones((h, w, 4), np.float32); a[..., :3] = np.clip(arr, 0, 1); im.pixels.foreach_set(a.ravel()); im.update(); im.pack(); return im


def mapped(m, normal_img, color_img=None):
    nt = m.node_tree; b = shader(m); t = nt.nodes.new("ShaderNodeTexImage"); t.image = normal_img; n = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(t.outputs[0], n.inputs["Color"]); nt.links.new(n.outputs[0], b.inputs["Normal"])
    if color_img: c = nt.nodes.new("ShaderNodeTexImage"); c.image = color_img; nt.links.new(c.outputs[0], b.inputs["Base Color"])


def weld(P, F, d=2e-5):
    k, idx = {}, []
    for p in np.round(np.asarray(P) / d).astype(int): idx.append(k.setdefault(tuple(p), len(k)))
    Q = np.zeros((len(k), 3)); Q[idx] = P; return Q, [g for g in (list(dict.fromkeys(idx[v] for v in f)) for f in F) if len(g) > 2]


def steel():
    """Pursuit steel wheel: bead flange, barrel, dished disc with eight openings between raised spokes."""
    n = 8; V, F = [], []; half = np.radians(16.5); U = np.array([0, 1.0, 0]); e = (np.array([1.0, 0, 0]), np.array([0, 0, 1.0]))
    def Y(r, t):                                                             # disc height: a crown at the spokes, falling to the rim and to the hub
        s = .5 + .5 * np.cos(n * (t - np.pi / n)); return np.interp(r, [.05, .072, .088, .105, .135, .165, .188, .200, .214], [.046, .046, .052, .066, .073, .070, .054, .040, .036]) + np.interp(r, [.085, .115, .165, .192], [0, 1, 1, 0]) * (.008 * s ** 1.5 - .004 * (1 - s))
    P3 = lambda t, r, dy=0.0: np.stack([r * np.cos(t), Y(r, t) + dy, r * np.sin(t)], -1)
    def grid(t, r): k = len(V); T_, R_ = np.meshgrid(t, r); V.extend(P3(T_.ravel(), R_.ravel()).tolist()); m = len(t); F.extend([[k + a * m + b, k + a * m + b + 1, k + (a + 1) * m + b + 1, k + (a + 1) * m + b] for a in range(len(r) - 1) for b in range(m - 1)])
    ts, rs = np.linspace(-1, 1, 3) * half, np.array([.100, .122, .146, .170, .190])
    for q in range(n):
        c = q * 2 * np.pi / n; sp = np.linspace(c + half, c + 2 * np.pi / n - half, 3); st = np.r_[c + ts, sp[1:]]; grid(st, np.array([.050, .072, .086, .100])); grid(st, np.array([.190, .200, .214])); grid(sp, rs)
        B = np.array([(t, rs[0]) for t in ts[:-1]] + [(ts[-1], r) for r in rs[:-1]] + [(t, rs[-1]) for t in ts[:0:-1]] + [(ts[0], r) for r in rs[:0:-1]]); a = np.arctan2((B[:, 1] - .146) / .036, B[:, 0] / (half * .78)); rr = (np.abs(np.cos(a)) ** 3 + np.abs(np.sin(a)) ** 3) ** (-1 / 3); ro = .036 * rr * np.sin(a); to = half * .78 * rr * np.cos(a) * (1 + 2.0 * ro); k = len(V); m = len(B)
        for t, r, dy in ((B[:, 0], B[:, 1], 0), (to * 1.10, .146 + ro * 1.14, -.0012), (to, .146 + ro, -.0055), (to * .95, .146 + ro * .94, -.024)): V.extend(P3(c + t, r, dy).tolist())
        F.extend([[k + a_ * m + b, k + a_ * m + (b + 1) % m, k + (a_ + 1) * m + (b + 1) % m, k + (a_ + 1) * m + b] for a_ in range(3) for b in range(m)])
    P = np.array(V); disc = weld(P, [f if a[1] >= 0 else f[::-1] for f, a in zip(F, areas(P, F))])
    fp, ff = lathe([(.1035, .2360), (.1125, .2430), (.1165, .2395), (.1100, .2300), (.0560, .2180), (.0350, .2125)], 32); ar = areas(fp, ff); rad = unit_(np.array([fp[f].mean(0) for f in ff]) * (1, 0, 1)); ok = np.array([a @ (U + r if i < 32 else U - r) for i, (a, r) in enumerate(zip(ar, rad))]); flange = (fp, [f if o > 0 else f[::-1] for f, o in zip(ff, ok)])
    cap_ = loft([oval((0, y, 0), *e, r, r, 24) for y, r in ((.046, .0930), (.080, .0915), (.0855, .0865), (.0868, .0700), (.0852, .0670), (.0852, .0400), (.0868, .0370))], out=U, cap=True); rotor = loft([oval((0, y, 0), *e, r, r, 24) for y, r in ((.004, .212), (.018, .07))], out=U); back = loft([oval((0, y, 0), *e, r, r, 20) for y, r in ((-.094, .241), (-.060, .205))], out=-U, cap=True)
    big = lambda g: (np.asarray(g[0]) * (1.082, 1, 1.082), g[1])              # 20 in look
    return {"Steel": [big(disc), big(flange)], "WheelCap": [cap_], "Bezel": [big(rotor), big(back), badge(np.array([0, .0850, .0]), -e[0], e[1], U, .92, .0045)]}


def wheels():
    V, F, U = tire(); nm, co = tire_maps(); mapped(mat("Tire"), image("Mesa_Tire_Normal", nm), image("Mesa_Tire_Color", co, True)); Wt = {}
    for k, gs in steel().items(): o = obj("Wheel_" + k, *join2(*gs), None, k); o.data.set_sharp_from_angle(angle=math.radians(42)); Wt["Wheel_" + k] = o.data; bpy.data.objects.remove(o)
    k = 6 * SEG; fl = areas(V, F[k:k + 1])[0] @ (V[F[k][0]] * (1, 0, 1)) < 0; o = obj("Tire", V, [f[::-1] for f in F] if fl else F, None, "Tire"); me = o.data; uv = me.uv_layers.new(name="UV"); uv.data.foreach_set("uv", np.array([c for q in U for c in (q[::-1] if fl else q)], np.float32).ravel()); Wt["Tire"] = me; bpy.data.objects.remove(o)
    for nm, x, t in (("F", WB, TRACK_F / 2), ("R", 0, TRACK_R / 2)):
        for sd, s in (("L", 1), ("R", -1)):                                  # the right side is turned half round, not mirrored, so lettering reads
            for k, me in Wt.items(): o = bpy.data.objects.new(k + "_" + nm + sd, me); COL.objects.link(o); o.location = (x, s * t, TIRE_R); o.rotation_euler = (0, math.radians(17 if nm == "F" else 40), 0 if s > 0 else math.pi)


def moulding(name, cv, t0, t1, n):
    """Wheel arch lip: a 32 mm strip standing 8 mm proud of the body, turned in to the well."""
    p = cv.seg(t0, t1, n); N = normal(p); t = np.gradient(p, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True); hub = np.array([WB if p[:, 0].mean() > 1.5 else 0, .9, TIRE_R]); w = np.cross(t, N); w *= np.sign((w * (hub - p)).sum(1, keepdims=True)); w /= np.linalg.norm(w, axis=1, keepdims=True)
    pr = [(-.005, -.001, -1, .3), (-.001, .0075, -.4, .9), (.027, .0080, .3, 1), (.032, .003, .9, .5), (.033, -.055, 1, 0)]; V = np.concatenate([p + w * a + N * h for a, h, _, _ in pr]); M = np.concatenate([w * a + N * h for _, _, a, h in pr]); n = len(p)
    F = [[i * n + j, i * n + j + 1, (i + 1) * n + j + 1, (i + 1) * n + j] for i in range(len(pr) - 1) for j in range(n - 1)]; a, b, c = V[F[n][0]], V[F[n][1]], V[F[n][3]]; both(name, V, F if np.cross(b - a, c - a) @ N[0] > 0 else [f[::-1] for f in F], M, "Trim")


def box(name, lo, hi):
    x, y, z = zip(lo, hi); P = [(x[i & 1], y[i >> 1 & 1], z[i >> 2 & 1]) for i in range(8)]; obj(name, P, [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)], None, "Dark")


PARTS = []
FINER = ("Hood", "Bumper_Rear")


def finer(p, n=2):
    """The visible skin of a panel split in four n times, every point back on the surface with its normal."""
    P, F = p.P.tolist(), [list(f) for f in p.F[:p.skin]]
    for _ in range(n):
        mid, G = {}, []
        def half(a, b):
            k = (min(a, b), max(a, b))
            if k not in mid: mid[k] = len(P); P.append([(u + v) / 2 for u, v in zip(P[a], P[b])])
            return mid[k]
        for f in F:
            c = len(P); P.append(np.mean([P[v] for v in f], 0).tolist()); m = [half(a, b) for a, b in zip(f, f[1:] + f[:1])]; G += [[f[i], m[i], c, m[i - 1]] for i in range(len(f))]
        F = G
    q = land(np.array(P)); return q, F, normal(q)


def made():
    """panels(), kept in the temp folder until this file changes (laying them takes most of a minute)."""
    import hashlib, pickle, tempfile
    f = os.path.join(tempfile.gettempdir(), "mesa_v3_" + hashlib.md5(open(__file__, "rb").read().split(b"# ---------------------------------------------------------------- scene")[0]).hexdigest()[:12] + ".pkl"); keep = lambda p: p if isinstance(p, tuple) else p.__dict__
    if not os.path.exists(f):
        q = panels()
        with open(f, "wb") as h: pickle.dump([keep(p) for p in q], h)
        return q
    out = []
    for d in pickle.load(open(f, "rb")):
        if isinstance(d, tuple): out.append(d); continue
        p = Part.__new__(Part); p.__dict__.update(d); out.append(p)
    return out


def spoiler(sp, un):
    G = np.concatenate([sp, un[::-1]]); h, w = G.shape[:2]; V, F = [], []
    for s in (1, -1):
        k = len(V); V += (G.reshape(-1, 3) * (1, s, 1)).tolist(); q = [[k + a * w + b, k + a * w + b + 1, k + (a + 1) * w + b + 1, k + (a + 1) * w + b] for a in range(h - 1) for b in range(w - 1)]; F += [f[::-1] for f in q] if s > 0 else q
        end = [k + a * w + w - 1 for a in range(h)]; F.append(end if s > 0 else end[::-1])
    o = obj("Spoiler", V, F, None, "Paint"); import bmesh; b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.remove_doubles(b, verts=b.verts, dist=.0005); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(o.data); b.free(); o.data.set_sharp_from_angle(angle=math.radians(38))


# ---------------------------------------------------------------- paint: one UV sheet, and the exact surface baked into a normal map
SHEET, MAP = 5.25, 1024                                                       # metres across the sheet, pixels


def chart(name, P, side_):
    """Metres on the sheet for points of a paint panel. Doors, fender and quarter lie flat in side view (left and right apart, ready for a livery)."""
    x, y, z = P.T
    if name in ("Roof", "Hood"): return np.stack([x - (-.62 if name == "Roof" else 2.46 - 2.60), y + 2.94 + .85], 1)
    if name == "Liftgate": return np.stack([4.15 + z - .77, y + 2.94 + .85], 1)
    if name == "Bumper_Front": return np.stack([1.06 + .95 * np.arctan2(y, x - 2.9), z - .30 + 4.60], 1)
    if name == "Bumper_Rear": return np.stack([3.30 + np.arctan2(y, .1 - x), z - .48 + 4.60], 1)
    return np.stack([x + 1.12, z - .29 + (0 if side_ > 0 else 1.47)], 1)


def prepare(o, name, P, N, side_):
    """Split a paint panel into triangles once and for all, put back its normals and lay out its UVs."""
    import bmesh
    me = o.data; b = bmesh.new(); b.from_mesh(me); bmesh.ops.triangulate(b, faces=b.faces[:]); b.to_mesh(me); b.free(); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set_from_vertices(unit_(np.asarray(N)).tolist())
    vi = np.empty(len(me.loops), int); me.loops.foreach_get("vertex_index", vi); uv = me.uv_layers.new(name="UV"); uv.data.foreach_set("uv", (chart(name, np.asarray(P), side_)[vi] / SHEET).astype(np.float32).ravel())


def bake(panels_):
    """For every texel: the point of the mesh it shows, dropped on the true surface; that normal, written in the mesh's own tangent space."""
    S = MAP; nm = np.zeros((S, S, 3), np.float32); nm[..., 2] = 1; mask = np.zeros((S, S), bool)
    for o, dent in panels_:
        me = o.data; me.calc_tangents(uvmap="UV"); n = len(me.loops); ge = lambda k, w, src=me.loops: (lambda a: (src.foreach_get(k, a), a.reshape(-1, w) if w > 1 else a)[1])(np.empty(n * w, np.float32)); T, N, sg, uv = ge("tangent", 3), ge("normal", 3), ge("bitangent_sign", 1), ge("uv", 2, me.uv_layers["UV"].data) * S; vi = np.empty(n, int); me.loops.foreach_get("vertex_index", vi); co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", co); P = co.reshape(-1, 3)[vi]; out = []
        for k in range(0, n, 3):
            p = uv[k:k + 3]; lo = np.maximum(np.floor(p.min(0) - 1.5).astype(int), 0); hi = np.minimum(np.ceil(p.max(0) + 1.5).astype(int), S - 1); d = (p[1, 1] - p[2, 1]) * (p[0, 0] - p[2, 0]) + (p[2, 0] - p[1, 0]) * (p[0, 1] - p[2, 1])
            if abs(d) < 1e-9 or (hi < lo).any(): continue
            gx, gy = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1)); a = ((p[1, 1] - p[2, 1]) * (gx + .5 - p[2, 0]) + (p[2, 0] - p[1, 0]) * (gy + .5 - p[2, 1])) / d; b = ((p[2, 1] - p[0, 1]) * (gx + .5 - p[2, 0]) + (p[0, 0] - p[2, 0]) * (gy + .5 - p[2, 1])) / d; w = np.stack([a, b, 1 - a - b], -1); L = np.linalg.norm(p - np.roll(p, 1, 0), axis=1).max() / abs(d); ins = (w > -1.5 * L).all(-1) if L < .5 else (w > -.01).all(-1)
            if ins.any(): w = w[ins]; out.append((gy[ins], gx[ins], w.min(1), w @ P[k:k + 3], w @ N[k:k + 3], w @ T[k:k + 3], np.full(len(w), sg[k])))
        yy, xx, deep, q, n_, t_, s_ = (np.concatenate(v) for v in zip(*out)); order = np.argsort(deep, kind="stable"); ids = (yy * S + xx)[order]; _, last = np.unique(ids[::-1], return_index=True); keep = order[::-1][last]; yy, xx, q, n_, t_, s_ = yy[keep], xx[keep], q[keep].astype(float), unit_(n_[keep].astype(float)), t_[keep].astype(float), s_[keep]
        if dent is not None: q[:, 0] -= dent(q[:, 1], q[:, 2])
        q = land(q, 2); m = normal(q)
        if dent is not None: m = dented(q, m, dent)[1]
        t_ = unit_(t_ - n_ * (t_ * n_).sum(1, keepdims=True)); bt = np.cross(n_, t_) * s_[:, None]; nm[yy, xx] = unit_(np.stack([(m * t_).sum(1), (m * bt).sum(1), np.maximum((m * n_).sum(1), .2)], 1)); mask[yy, xx] = True
    return nm, mask


def paint_map(panels_):
    """Baked map, kept in the temp folder until the panels or the bake change."""
    import hashlib, inspect, tempfile
    key = open(__file__, "rb").read().split(b"# ---------------------------------------------------------------- scene")[0] + "".join(inspect.getsource(f) for f in (chart, prepare, bake)).encode() + str((SHEET, MAP)).encode(); f = os.path.join(tempfile.gettempdir(), "mesa_v3_nm_" + hashlib.md5(key).hexdigest()[:12] + ".npy")
    if not os.path.exists(f): np.save(f, bake(panels_)[0])
    nm = np.load(f); nm = unit_(sum(np.roll(np.repeat(np.repeat(nm, 2, 0), 2, 1), (i, j), (0, 1)) for i in (0, 1) for j in (0, 1))); import vehicle_textures as T                             # 8 bits hold steps of .45 degrees, which show as grain in gloss: write the map only where the mesh is off by more than that, flat elsewhere
    off = np.degrees(np.arccos(np.clip(nm[..., 2], -1, 1))); w = np.clip(T.blur(T.smooth(off, .7, 1.8).astype(np.float32), 3), 0, 1)[..., None]; out = nm * w + np.array([0, 0, 1.0]) * (1 - w); out = unit_(out) * .5 + .5; return np.where(w > .02, out + (np.random.default_rng(1).random(nm.shape) - .5) * np.minimum(w * 2, 1) / 255, np.array([128, 128, 255]) / 255)


STAND = {"Lamp_Head", "Lamp_Bar", "Lamp_Tail", "Grille", "Intake", "Vent"}                # openings filled by modelled parts, not by a sheet


def seg_dist(q, A, B):
    """Distance from points to the nearest of a set of segments."""
    d = B - A; o = np.full(len(q), 9.0)
    for i in range(len(q)): t = np.clip(((q[i] - A) * d).sum(1) / np.maximum((d * d).sum(1), 1e-12), 0, 1); o[i] = np.linalg.norm(A + d * t[:, None] - q[i], axis=1).min()
    return o


def seams(L):
    """What closes each panel edge: a dark channel where two panels meet, a turned-in lip at free edges, nothing where a seal, lamp or arch lip covers it."""
    P_ = [p for p in PARTS if not isinstance(p, tuple) and p.mat not in ("Glass", "Lamp", "Grille") and len(p.coarse)]; sg = lambda q: (q[:-1], q[1:]); cat = lambda l: (np.concatenate([a for a, _ in l]), np.concatenate([b for _, b in l])); ring = lambda q: np.concatenate([q, q[:1]])
    OA, OB = cat([sg(ring(np.array(L[k])) if k in ("FG", "RG", "QG", "LAMP", "VENT") else np.array(L[k])) for k in ("FG", "RG", "QG", "LAMP", "VENT", "GRILLE", "INTAKE", "BAR", "RW", "WS")] + [sg(ring(c)) for c in L["CUP"]]); RA, RB = cat([sg(L[k].at(np.linspace(0, 1, 60))) for k in ("farch", "rarch")]); E = [(np.array([p.P[a] for a, b in p.coarse]), np.array([p.P[b] for a, b in p.coarse])) for p in P_]
    WS_ = sg(np.array(L["WS"])); laid = []
    for i, p in enumerate(P_):
        A, B = E[i]; M = (A + B) / 2 * (1, 1, 1); M = np.stack([M[:, 0], np.abs(M[:, 1]), M[:, 2]], 1) if p.centre else M; free = (seg_dist(M, OA, OB) > .0040 + .0325 * (p.dent is not None)) & (seg_dist(M, *WS_) > .0110) & (seg_dist(M, RA, RB) > .008); oa = np.concatenate([E[j][0] for j in range(len(E)) if j != i]); ob = np.concatenate([E[j][1] for j in range(len(E)) if j != i]); seam = seg_dist(M, oa, ob) < .008; done = seg_dist(M, np.array([u for u, _ in laid]), np.array([v for _, v in laid])) < .008 if laid else seam & False; laid += [(A[k], B[k]) for k in range(len(A)) if free[k] and seam[k] and not done[k]]
        for k, (a, b) in enumerate(p.coarse):
            if not free[k] or done[k]: continue                              # one channel per joint, laid from the panel that comes first
            deep, reach = (.0085, .0140) if seam[k] else (.022, .0015); q = [p.P[a] - p.out[a] * .0008 - p.N[a] * .0012, p.P[b] - p.out[b] * .0008 - p.N[b] * .0012, p.P[b] + p.out[b] * reach - p.N[b] * deep, p.P[a] + p.out[a] * reach - p.N[a] * deep]
            if np.cross(q[1] - q[0], q[2] - q[0]) @ (p.N[a] + p.out[a] * .6) < 0: q = q[::-1]
            put("Seam", "Dark" if seam[k] else p.mat, (np.array(q), [[0, 1, 2, 3]]), 1 if p.centre else 2)


def build(save=None):
    global COL
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear(); GEO.clear(); FACTS.clear(); COL = bpy.data.collections.new("DantonMesaV3"); bpy.context.scene.collection.children.link(COL); PARTS[:] = made(); ws = next(p for p in PARTS if not isinstance(p, tuple) and p.name == "Windshield"); ws.P = ws.P - ws.out * .0075; L = next(p[1] for p in PARTS if isinstance(p, tuple) and p[0] == "LINES"); skins = {}; skin_ = []
    for p in PARTS:
        if isinstance(p, tuple):
            if p[0] == "SPOILER": spoiler(*p[1:])
            continue
        if p.name in FINER and not FINE: q, g, m = finer(p, 1); p.P, p.F, p.N, p.skin = q, g, m, len(g)          # the panels whose highlights show facets
        if p.name in STAND: skins[p.name] = (p.P, p.F[:p.skin]); skins[p.name + "*"] = (p.P, p.F[:p.skin], p.N, p.centre); continue
        if FINE and p.mat == "Paint":
            q, g, m = finer(p); (obj if p.centre else both)(p.name, q, g, m, p.mat); continue
        if p.mat == "Paint":
            for s in ((1,) if p.centre else (1, -1)):
                Q, M = p.P * (1, s, 1), p.N * (1, s, 1); o = obj(p.name + ("" if p.centre else "_L" if s > 0 else "_R"), Q, p.F, None, "Paint", s < 0); prepare(o, p.name, Q, M, s); skin_.append((o, p.dent))
            continue
        (obj if p.centre else both)(p.name, p.P, p.F, p.N, p.mat)
    front(L, skins); rear(L, skins); greenhouse(L); seams(L)
    if GEAR: import danton_mesa_gear as G; G.fit(globals(), L)
    for (a, m), (P, F) in GEO.items():
        P, F = weld(P, F)
        if m == "Band": obj(a + "_" + m, P, F, normal(land(P)), m); continue                  # flush with the glass: it takes the normal of the body, so it can't catch light on its own
        o = obj(a + "_" + m, P, F, None, m); o.data.set_sharp_from_angle(angle=math.radians(30 if m == "Dark" else 42))
    c = lines(); moulding("Arch_Front", c["farch"], 0, 1, 24); moulding("Arch_Rear", c["rarch"], 0, 1, 24); wheels()
    for nm, a, b in () if GEAR else (("Core_Mid", (.64, -.80, .33), (2.45, .80, 1.2)), ("Core_Long", (.55, -.62, .34), (3.62, .62, 1.0)), ("Core_Tail", (-.80, -.62, .47), (.65, .62, 1.15))): box(nm, a, b)
    for nm, x in (("F", WB), ("R", .02)):
        for s in (1, -1):
            a = np.radians(np.linspace(-4, 184, 20)); P = np.array([(x + .575 * math.cos(t), s * y, .42 + .505 * math.sin(t)) for y in (.60, .895) for t in a]); n = 20; obj("Well_" + nm + ("L" if s > 0 else "R"), P, [[i, i + 1, n + i + 1, n + i] if s > 0 else [n + i, n + i + 1, i + 1, i] for i in range(n - 1)], None, "Dark")          # faces look at the axle
    for o in COL.objects:
        if not o.name.startswith(("Wheel_", "Tire")): o.data.transform(Matrix.Translation((0, 0, -RIDE)))
    if skin_:
        if "--map" in sys.argv: mapped(mat("Paint"), image("Mesa_Paint_Normal", paint_map(skin_)))
        for o in COL.objects:                                                # painted small parts use a flat corner of the sheet
            if o.data.materials[0].name == "Paint" and not o.data.uv_layers: uv = o.data.uv_layers.new(name="UV"); uv.data.foreach_set("uv", np.full(2 * len(o.data.loops), .995, np.float32))
    for o in COL.objects: FACTS[o.name] = sum(len(f.vertices) - 2 for f in o.data.polygons)
    if save:                                                              # the control nets travel with the file so the shape can be read and changed
        nets = bpy.data.collections.new("Control_Nets"); bpy.context.scene.collection.children.link(nets); nets.hide_render = True
        for nm, N, f in (("Net_Side", SIDE, lambda u, v, w: (u, w, v)), ("Net_Nose", NOSE, lambda u, v, w: (w, u, v)), ("Net_Tail", TAIL, lambda u, v, w: (w, u, v))):
            h, w = N.c.shape; me = bpy.data.meshes.new(nm); me.from_pydata([f(N.gu[j], N.gv[i], N.c[i, j]) for i in range(h) for j in range(w)], [], [(i * w + j, i * w + j + 1, (i + 1) * w + j + 1, (i + 1) * w + j) for i in range(h - 1) for j in range(w - 1)]); o = bpy.data.objects.new(nm, me); nets.objects.link(o); o.display_type = "WIRE"; o.hide_set(True)
        bpy.ops.wm.save_as_mainfile(filepath=save, compress=True)
    return PARTS


def zebra(across=False):
    """Emission material: light tubes as seen in the reflection. Lengthwise tubes by default, crosswise for nose, hood and tail."""
    m = bpy.data.materials.new("Zebra"); m.use_nodes = True; m.use_backface_culling = True; nt = m.node_tree; nt.nodes.clear(); N = lambda t, **k: [setattr(n := nt.nodes.new(t), a, v) for a, v in k.items()] and n or nt.nodes.new(t); L = nt.links.new
    o = nt.nodes.new("ShaderNodeOutputMaterial"); tc = nt.nodes.new("ShaderNodeTexCoord"); sp = nt.nodes.new("ShaderNodeSeparateXYZ"); L(tc.outputs["Reflection"], sp.inputs[0])
    def mt(op, a, b=None, c=None, clamp=False):
        n = nt.nodes.new("ShaderNodeMath"); n.operation = op; n.use_clamp = clamp
        for i, v in enumerate((a, b, c)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[0]
    if across: flat = sp.outputs[0]
    else: flat = mt("SQRT", mt("ADD", mt("MULTIPLY", sp.outputs[0], sp.outputs[0]), mt("MULTIPLY", sp.outputs[1], sp.outputs[1])))
    a = mt("ARCTAN2", sp.outputs[2], flat); v = mt("MULTIPLY_ADD", mt("SINE", mt("MULTIPLY", a, 24.0)), 3.5, .5, True); e = nt.nodes.new("ShaderNodeEmission"); L(v, e.inputs[0]); L(e.outputs[0], o.inputs[0]); return m


ORTHO = {"ortho_side": ((1.45, 14, .92), (0, -1, 0), 5.5, (2000, 760)), "ortho_side_right": ((1.45, -14, .92), (0, 1, 0), 5.5, (2000, 760)), "ortho_front": ((16, 0, .92), (-1, 0, 0), 2.35, (1200, 1000)), "ortho_rear": ((-14, 0, .92), (1, 0, 0), 2.35, (1200, 1000)), "ortho_top": ((1.45, 0, 14), (0, 0, -1), 5.5, (2000, 860))}
VIEWS = {"corner": ((7.6, 4.3, 1.55), (3.50, .76, .88), 150, (1600, 1100)), "lampcrop": ((5.9, 2.5, 1.15), (3.72, .74, .965), 190, (1500, 1000)), "grillecrop": ((7.4, .9, 1.15), (3.9, .02, .80), 135, (1600, 1100)), "wheelcrop": ((4.1, 3.6, .75), (WB, .85, .38), 120, (1300, 1300)), "tailcrop": ((-3.7, 2.2, 1.35), (-.93, .50, 1.10), 125, (1600, 1000)), "rearlow": ((-4.6, 1.6, .75), (-1, .25, .68), 95, (1600, 1000)), "spoilercrop": ((-3.4, 2.9, 2.2), (-.72, .50, 1.66), 130, (1600, 1000)), "wscrop": ((4.6, 2.6, 2.2), (2.5, .66, 1.36), 130, (1600, 1000)), "glasscrop": ((4.4, 4.4, 1.75), (1.9, .75, 1.35), 100, (1600, 1000)), "front34": ((8.6, 5.6, 1.75), (1.75, 0, .84), 62, (1700, 950)), "rear34": ((-5.6, 5.8, 1.85), (1.2, 0, .88), 62, (1700, 950)), "doors": ((1.3, 5.2, 1.35), (1.25, .8, .88), 62, (1600, 950)), "fender": ((5.2, 4.2, 1.45), (2.95, .75, .88), 70, (1500, 950)), "quarter": ((-2.8, 3.8, 1.5), (-.25, .7, .98), 66, (1500, 950)), "hood": ((6.9, 1.7, 2.6), (3.2, 0, 1.08), 62, (1500, 900)), "roof": ((-4.6, 3.6, 4.0), (.6, 0, 1.6), 66, (1500, 900)), "nose": ((8.2, 2.0, 1.1), (3.6, .1, .72), 70, (1500, 950)), "tail": ((-5.2, 1.9, 1.3), (-.8, .1, .95), 60, (1500, 950)), "crop_door_seam": ((1.5, 5, .95), (1.31, .9, .85), 135, (1600, 1100)), "crop_rear_seam": ((-3.3, 3.6, 1.3), (-.62, .85, .95), 150, (1600, 1100)), "crop_gate_corner": ((-5, 1.5, 1.1), (-1, .50, .84), 150, (1600, 1100)), "crop_cowl": ((5.2, 2.6, 2.6), (2.62, .68, 1.30), 130, (1600, 1100)), "crop_roof_nick": ((.2, 4.4, 2.9), (.42, .68, 1.68), 150, (1600, 1100)), "crop_glass_corner": ((.0, 5, 1.6), (-.05, .78, 1.40), 110, (1600, 1100)), "side": ((1.45, 14, 1.0), (1.45, 0, .92), 88, (1900, 760))}


def stage(gloss=False):
    sc = bpy.context.scene; w = bpy.data.worlds.new("Studio"); sc.world = w; w.use_nodes = True; bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.80, .82, .85, 1); bg.inputs[1].default_value = .35
    if gloss:                                                                # black paint shows only what it reflects: give it a sky, a bright horizon and dark ground
        nt = w.node_tree; L = nt.links.new; tc = nt.nodes.new("ShaderNodeTexCoord"); sp = nt.nodes.new("ShaderNodeSeparateXYZ"); mr = nt.nodes.new("ShaderNodeMapRange"); cr = nt.nodes.new("ShaderNodeValToRGB"); mr.inputs[1].default_value = -1; e = cr.color_ramp.elements
        for p, c in ((0, .05), (.485, .06), (.505, .95), (.56, .80), (.72, .34), (1, .22)): q = e[0] if p == 0 else e[1] if p == 1 else e.new(p); q.position = p; q.color = (c, c * 1.01, c * 1.04, 1)
        L(tc.outputs["Generated"], sp.inputs[0]); L(sp.outputs[2], mr.inputs[0]); L(mr.outputs[0], cr.inputs[0]); L(cr.outputs[0], bg.inputs[0]); bg.inputs[1].default_value = .8
    def soft(loc, to, size, e):
        l = bpy.data.lights.new("Soft", "AREA"); l.shape = "RECTANGLE"; l.size, l.size_y = size; l.energy = e; o = bpy.data.objects.new("Soft", l); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = (Vector(to) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    for s in (1, -1): soft((1.5, s * 6.5, 4.2), (1.5, 0, .8), (8, 1.6), 420); soft((1.5, s * 7.5, 1.0), (1.5, 0, .9), (9, .5), 90)
    soft((1.5, 0, 6), (1.5, 0, 0), (7, 1.5), 170); soft((10, 0, 3.6), (3, 0, .8), (5, 1.2), 260); soft((-7, 0, 3.6), (0, 0, .9), (5, 1.2), 260)
    me = bpy.data.meshes.new("Floor"); me.from_pydata([(-40, -40, 0), (40, -40, 0), (40, 40, 0), (-40, 40, 0)], [], [(0, 1, 2, 3)]); f = bpy.data.objects.new("Floor", me); sc.collection.objects.link(f); m = bpy.data.materials.new("Floor"); m.use_nodes = True; b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.42, .43, .45, 1); b.inputs["Roughness"].default_value = .9; me.materials.append(m)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.clip_end = 200
    for e in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try: sc.render.engine = e; break
        except TypeError: pass
    sc.view_settings.view_transform = "Standard"; sc.render.image_settings.file_format = "JPEG"; sc.render.image_settings.quality = 93; return cam


def shoot(cam, name, path, scale=1.0):
    sc = bpy.context.scene; c = cam.data
    if name in ORTHO: e, d, s, (w, h) = ORTHO[name]; c.type = "ORTHO"; c.ortho_scale = s; cam.rotation_euler = Vector(d).to_track_quat("-Z", "Y").to_euler() if name != "ortho_top" else (0, 0, 0)
    else: e, to, l, (w, h) = VIEWS[name]; c.type = "PERSP"; c.lens = l; cam.rotation_euler = (Vector(to) - Vector(e)).to_track_quat("-Z", "Y").to_euler()
    cam.location = e; bpy.data.objects["Floor"].hide_render = name in ("ortho_front", "ortho_rear", "ortho_side", "ortho_side_right") and False; sc.render.resolution_x, sc.render.resolution_y = int(w * scale), int(h * scale); sc.render.filepath = path; bpy.ops.render.render(write_still=True)


def main():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["build"]; here = os.path.join(HERE, "danton_mesa_v3.blend"); out = os.path.join(HERE, "..", "..", "docs", "previews", "mesa_v3"); flags = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    if a[0] == "build": build(here); print("BUILT", sum(p.tris() for p in PARTS if not isinstance(p, tuple)), "triangles in the panels")
    if a[0] == "render" and (a[2] == "surface" or "--fine" in flags): globals().update(FINE=True)                  # zebra on the fine copy, to judge the surface apart from the mesh
    if a[0] == "render":                                                   # render <folder or -> clay|zebra|ortho view ...
        build(); cam = stage(a[2] == "gloss"); folder = out if a[1] == "-" else a[1]; os.makedirs(folder, exist_ok=True); names = a[3:] or (list(ORTHO) if a[2] == "ortho" else list(VIEWS))
        if a[2] == "gloss": b = shader(mat("Paint")); b.inputs["Base Color"].default_value = (.006, .006, .007, 1); b.inputs["Roughness"].default_value = .06; b.inputs["Coat Weight"].default_value = .5; b.inputs["Coat Roughness"].default_value = .02
        if a[2] in ("zebra", "surface"):
            z, x = zebra(), zebra(True); dull = [o for o in COL.objects]
        print("TRIANGLES", sum(FACTS.values()))
        for n in names:
            if a[2] in ("zebra", "surface"):
                for o in COL.objects:
                    if o.data.materials[0].name.split(".")[0] in ("Paint", "Zebra") or o.name in ("Windshield", "Glass_Rear") or o.name.startswith("Glass_"): o.data.materials[0] = x if n in ("hood", "nose", "tail", "ortho_front", "ortho_rear") else z
            shoot(cam, n, os.path.abspath(os.path.join(folder, (n if a[2] == "ortho" else next((v[6:] for v in flags if v.startswith("--tag=")), "") + a[2] + "_" + n) + ".jpg")))


if __name__ == "__main__": main()
