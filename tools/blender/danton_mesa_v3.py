"""Danton Mesa Pursuit v3: original police SUV in the proportions of a 2021 to 2024 Dodge Durango Pursuit. Gates A and B: body only.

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
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)

WB, TIRE_R, TRACK_F, TRACK_R = 3.043, .3816, 1.623, 1.628           # Stellantis Fleet 2023 Pursuit sheet: 119.8, 63.9, 64.1 in, 255/60R18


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
def nose(y, z): return NOSE(y, z) - .017 * ledge(z, swoop(y), .040, .060, .24) * (1 - step(y, .90, 1.0))
def tail(y, z): return TAIL(y, z) + .016 * ledge(z, .808, .035, .05, .19) * step(y, .58, .68)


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
    return smin(WALL(x, z), HEAD(x, z), k) - .015 * ends(x) * ledge(z) - .014 * step(x, 3.40, 3.62) * ledge(z, .705, .040, .060, .24) - .014 * (1 - step(x, -.74, -.38)) * ledge(z, rear_line(x), .035, .05, .19)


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
    w, k = unit(nose, np.minimum(y, 1.1), z); f = smax(f, (x - w) * k, .050)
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


class Part:
    """Blocks welded into one panel, with its edge pulled back and returned inward."""
    def __init__(self, name, mat, grids, gap=GAP, deep=DEEP, sink=0.0, centre=False, flat=False, backing=True, nrm=None):
        self.name, self.mat, self.centre = name, mat, centre; P, ids, F = [], {}, []
        def vid(p):
            k = tuple(np.round(np.asarray(p) / 4e-4).astype(int))
            for d in ((0, 0, 0), (1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
                q = tuple(np.add(k, d))
                if q in ids: return ids[q]
            ids[k] = len(P); P.append(np.array(p, float)); return ids[k]
        for G in grids:
            for s in ((1, -1) if centre else (1,)):
                H = G * (1, s, 1); I = np.array([[vid(p) for p in row] for row in H])
                for a in range(len(I) - 1):
                    for b in range(len(I[0]) - 1):
                        f = list(dict.fromkeys((I[a, b], I[a, b + 1], I[a + 1, b + 1], I[a + 1, b])))
                        if len(f) > 2: F.append(f)
        P = np.array(P); N = normal(P) if nrm is None else np.array([nrm(p) for p in P])
        for f in F:                                                       # face outward
            a, b, c = P[f[0]], P[f[1]], P[f[2]]; g = np.cross(b - a, c - a) + np.cross(c - a, P[f[-1]] - a)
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
        if deep and backing and len(r):                                               # the return: its own points so the edge stays crisp
            k = len(P); at = {int(v): k + i for i, v in enumerate(r)}; n = len(r); o = out[r]; o = o - (o * N[r]).sum(1, keepdims=True) * N[r]; self.P = np.concatenate([P, P[r], P[r] - N[r] * deep]); self.N = np.concatenate([N, o, o])
            self.F += [[at[b], at[a], at[a] + n, at[b] + n] for a, b in rim]
        self.back = [(P[b] - out[b] * .004 - N[b] * (deep - .001), P[a] - out[a] * .004 - N[a] * (deep - .001), P[a] + out[a] * .006 - N[a] * (deep - .0005), P[b] + out[b] * .006 - N[b] * (deep - .0005), N[a]) for a, b in coarse] if backing and deep else []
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
    add("Door_Front", "Paint", [skin, block(lo, hi, hem(pr[-1], FT.at(0), 2), hem(gi[-1], Rr[-1], 2))])
    glass = [("Glass_Front_Door", join(pg[::-1][:1], gi), pg[::-1], bt)]
    # ---- rear door
    bz = S3([(1.284, 1.262), (1.192, 1.268), (1.00, 1.274), (.70, 1.283), (.50, 1.291), (.420, 1.2945), (.1795, 1.302)]); rowsR = np.r_[ROWS_D, 1.302]; Lb = B.rows(np.r_[bl[2], RB, 1.262]); k = int(np.sum(ROWS_D < .905))
    er = ra.at(np.linspace(0, ra.near((.166, .95, .905)), 200)); zz = np.r_[.434, ROWS_D[:k]]; ra_up = Curve(er, drop=False); lowr = ra_up.rows(zz); rear = np.concatenate([lowr, R.rows(np.r_[RR[k:], 1.302])])
    belt = Curve(bz[1:6]); bt = belt.seg(0, 1, 7); tp = join(hem(Lb[-1], bt[0]), bt, hem(bt[-1], rear[-1], 2)); sill = Curve(S3([(1.304, .434), (1.1, .438), (.8, .440), (float(lowr[0, 0]), .434)]))
    sb = sill.seg(0, 1, len(tp) - 1); sb[-1] = lowr[0]; skin = crease_rows(block(sb, tp, Lb, rear), 16)
    pr = B.rows(np.linspace(1.262, 1.690, 7)); pg = Curve(S3([(1.192, 1.268), (1.189, 1.48), (1.186, 1.690)])).seg(0, 1, 6); pg[0] = bt[0]; add("Pillar_B_Rear", "Black", [block(hem(pr[0], pg[0]), hem(pr[-1], pg[-1]), pr, pg)])
    gt = Curve(S3(RGo["top"]), n=700); gi = join(gt.seg(0, (.640, .70, 1.692), 5), gt.seg((.640, .70, 1.692), (.529, .717, 1.629), 4), gt.seg((.529, .717, 1.629), (.345, .81, 1.345), 5), gt.seg((.345, .81, 1.345), 1, 9)); gi[0], gi[-1] = pg[-1], bt[-1]
    lo = join(hem(pr[-1], gi[0]), gi); n = len(lo) - 1; hi = join(RT.seg(1, (.640, .68, 1.734), 6), RT.seg((.640, .68, 1.734), 0, 4), R.rows((lambda z, u: np.r_[1.693, .6 * (1.302 + (z[1:-1] - z[-1]) * .391 / (z[0] - z[-1])) + .4 * (1.693 - .391 * u[1:-1]), 1.302])(np.maximum.accumulate(lo[10:, 2][::-1])[::-1], np.linspace(0, 1, n - 9)))); hi[-1] = rear[-1]; add("Door_Rear", "Paint", [skin, block(lo, hi, hem(pr[-1], RT.at(1), 2), hem(gi[-1], rear[-1], 2))])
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
    rb = Rf[-1]; ty = np.array([0, .15, .30, .42, .51, .57, .602]); tx = np.array([-.805, -.803, -.793, -.775, -.745, -.700, -.655]); T = from_top(tx, ty); T[:, 2] = top(tx, ty) - .008; T[-1, 2] = 1.706; sp = np.stack([rb * (1 - t) + T * t for t in (0, .35, .7, .93, 1)]); sp[1:-1, :-1, 2] = top(sp[1:-1, :-1, 0], sp[1:-1, :-1, 1]) - np.array([0, 0, .002])[:, None]; sp[1:-1, -1, 2] += .004
    u0 = from_rear(ty, 1.640 + .028 * (ty / .602) ** 4); u0[-1] = sm.at(sm.near((-.603, .598, 1.668))); u1 = T - np.array([-.010, 0, .020]); u1[-1, 2] = 1.694; und = np.stack([u0, u1, T]); out.append(("SPOILER", sp, und))
    s2 = sm.seg((-.603, .598, 1.668), (-.897, .673, 1.347), 7); fy = np.array([0, .2, .4, .58, .74, .88, 1.0]); RG_ = np.stack([np.r_[from_rear(e[1] * fy[:-1], e[2] - .018 * (1 - fy[:-1] ** 2) * (i / 7) * 2.5 ), e[None]] for i, e in enumerate(s2)]); add("Glass_Rear", "Glass", [RG_], centre=True, sink=.003, backing=False)
    s3 = sm.seg((-.897, .673, 1.347), 1, 3); s3[0] = s2[-1]; st = np.stack([RG_[-1]] + [np.r_[from_rear(e[1] * fy[:-1], e[2] - .018 * (1 - fy[:-1] ** 2) * (1 - (i + 1) / 3) * 2.5), e[None]] for i, e in enumerate(s3[1:])]); add("Liftgate", "Paint", [st], centre=True)
    TS = land([-.975, .676, 1.020]); ly = [.680, .60, .515, .475, .435, .385, .335, .290, .14, 0]; lz = [1.020, 1.018, 1.022, 1.045, 1.085, 1.140, 1.174, 1.182, 1.184, 1.185]; lowb = from_rear(ly, lz); lowb[0] = TS; n = len(ly) - 1; topb = np.stack([np.interp(1 - np.array(ly) / .68 if False else np.array(ly) / .68 * st[-1][-1, 1], st[-1][:, 1], st[-1][:, j]) for j in range(3)], 1); topb[1:] = land(topb[1:]); topb[-1, 1] = 0
    bar = block(lowb, topb, hem(lowb[0], topb[0], 3), hem(lowb[-1], topb[-1], 3)); bar[:, -1, 1] = 0; add("Lamp_Bar", "Lamp", [bar], centre=True, sink=.004, backing=False)
    sd = Curve(np.array([TS, (-.979, .668, .95), (-.982, .652, .885), (-1.000, .625, .825), (-1.020, .590, .796), (-1.028, .550, .786)])); bt = from_rear(np.linspace(sd.at(1)[1], 0, n + 1), .786 + .006 * (1 - np.linspace(1, 0, n + 1) ** 2)); bt[0] = sd.at(1); SDZ = np.concatenate([sd.at(1)[None], sd.rows([.798, .808, .820, .848, .885, .935, .98]), TS[None]]); lg = block(bt, lowb, SDZ, from_rear(np.zeros(9), np.linspace(bt[-1, 2], lowb[-1, 2], 9))); lg[0], lg[-1] = bt, lowb; lg[:, -1, 1] = 0; add("Liftgate", "Paint", [lg], centre=True)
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
    vl = block(b0, t0, from_rear(np.zeros(5), np.linspace(b0[0, 2], t0[0, 2], 5)), ra.seg(1, ra.near((-.45, .914, .505)), 4)); vl[:, 0, 1] = 0; add("Valance_Rear", "Trim", [vl], centre=True)
    # ---- nose: grille, lamp, bumper round the intake and the corner vent, lip
    lampb = Curve(np.array([HLob, (3.680, .790, .888), (3.765, .690, .880), (3.815, .605, .872)])); HLib = lampb.at(1); dg = line(HLib, HLit, 4); lo = lampb.seg(0, 1, 7); hi = lt.seg(0, lt.near(HLit), 7); HLs = join(line(HLob, HLo, 2), Curve(np.array([HLo, (3.545, .900, 1.015), (3.580, .862, 1.048), HF])).seg(0, 1, 2)); add("Lamp_Head", "Lamp", [block(lo, hi, HLs, dg)], sink=.004, backing=False)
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
    (qt, qf, qb, qr) = QG4; gg = block(qb[::-1], qt[[0, 1, 2, 3, 4, 5, 6, 7, 8, 9]] if False else Curve(qt, drop=False).seg(0, 1, len(qb) - 1), qr, Curve(qf, drop=False).seg(1, 0, len(qr) - 1)); add("Glass_Quarter", "Glass", [gg], sink=.004, backing=False)
    for nm, tp, side_, bt in glass[:2]:
        n = len(bt) - 1; tc = Curve(tp, drop=False); m = len(side_) - 1; split = tc.near((1.95, .75, 1.53) if "Front" in nm else (.50, .72, 1.59)); add(nm, "Glass", [block(bt, tc.seg(0, split, n), side_[::-1], tc.seg(1, split, m))], sink=.004, backing=False)
    return out


# ---------------------------------------------------------------- scene
COL, MATS, FINE = None, {}, False
TONE = {"Paint": (.27, .275, .28, .36), "Black": (.035, .035, .038, .35), "Trim": (.10, .10, .105, .6), "Glass": (.03, .034, .04, .18), "Lamp": (.16, .16, .17, .35), "Grille": (.045, .045, .048, .6), "Dark": (.008, .008, .008, .9), "Rubber": (.03, .03, .03, .8), "Steel": (.06, .06, .065, .45), "Cap": (.5, .5, .5, .25)}


def mat(name):
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; m.use_backface_culling = True; b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); c = TONE[name]; b.inputs["Base Color"].default_value = (*c[:3], 1); b.inputs["Roughness"].default_value = c[3]; b.inputs["Specular IOR Level"].default_value = 0 if name == "Dark" else .5; m.diffuse_color = (*c[:3], 1); MATS[name] = m; return m


def obj(name, P, F, N=None, material="Paint", flip=False):
    """Mesh object; N are the exact surface normals, kept as custom normals."""
    me = bpy.data.meshes.new(name); me.from_pydata(np.asarray(P).tolist(), [], [list(map(int, f[::-1] if flip else f)) for f in F]); me.polygons.foreach_set("use_smooth", [True] * len(F)); me.materials.append(mat(material)); o = bpy.data.objects.new(name, me); COL.objects.link(o)
    if N is not None: me.normals_split_custom_set_from_vertices((np.asarray(N) / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)).tolist())
    return o


def both(name, P, F, N, material):
    obj(name + "_L", P, F, N, material); obj(name + "_R", np.asarray(P) * (1, -1, 1), F, None if N is None else np.asarray(N) * (1, -1, 1), material, True)


def lathe(prof, n=48):
    """(y, r) profile turned round the axle (axis y)."""
    a = np.arange(n) * 2 * np.pi / n; P = np.array([[r * np.cos(t), y, r * np.sin(t)] for y, r in prof for t in a]); F = [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in range(len(prof) - 1) for j in range(n)]; return P, F


def wheels():
    import bmesh, vehicle_tire as TIRE
    k = TIRE_R / TIRE.R; me = bpy.data.meshes.new("Tire"); b = bmesh.new(); TIRE.build_tire(b, b.loops.layers.uv.new("UV")); b.to_mesh(me); b.free(); me.materials.append(mat("Rubber")); rim = [(.112, .236), (.118, .242), (.112, .228), (.095, .222), (.070, .216), (.058, .200), (.060, .150), (.072, .118), (.074, .085), (.060, .072)]
    P, F = lathe(rim); Q, G = lathe([(.060, .075), (.085, .060), (.098, .036), (.101, .002)], 24)
    for nm, x, t in (("F", WB, TRACK_F / 2), ("R", 0, TRACK_R / 2)):
        for sd, s in (("L", 1), ("R", -1)):
            o = bpy.data.objects.new("Tire_" + nm + sd, me); COL.objects.link(o); o.location = (x, s * t, TIRE_R); o.scale = (k, s * 1.04, k)
            for q, g, mt, n2 in ((P, F, "Steel", "Wheel_"), (Q, G, "Cap", "Cap_")): obj(n2 + nm + sd, q * (1, s, 1) + (x, s * t, TIRE_R), g, None, mt, s > 0)


def moulding(name, cv, t0, t1, n):
    """Wheel arch lip: a 32 mm strip standing 8 mm proud of the body, turned in to the well."""
    p = cv.seg(t0, t1, n); N = normal(p); t = np.gradient(p, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True); hub = np.array([WB if p[:, 0].mean() > 1.5 else 0, .9, TIRE_R]); w = np.cross(t, N); w *= np.sign((w * (hub - p)).sum(1, keepdims=True)); w /= np.linalg.norm(w, axis=1, keepdims=True)
    pr = [(-.004, -.001, -1, .25), (-.002, .006, -.6, .8), (.004, .0085, 0, 1), (.026, .0085, .1, 1), (.032, .004, .8, .6), (.033, -.055, 1, 0)]; V = np.concatenate([p + w * a + N * h for a, h, _, _ in pr]); M = np.concatenate([w * a + N * h for _, _, a, h in pr]); n = len(p)
    F = [[i * n + j, i * n + j + 1, (i + 1) * n + j + 1, (i + 1) * n + j] for i in range(len(pr) - 1) for j in range(n - 1)]; a, b, c = V[F[n][0]], V[F[n][1]], V[F[n][3]]; both(name, V, F if np.cross(b - a, c - a) @ N[0] > 0 else [f[::-1] for f in F], M, "Trim")


def box(name, lo, hi):
    x, y, z = zip(lo, hi); P = [(x[i & 1], y[i >> 1 & 1], z[i >> 2 & 1]) for i in range(8)]; obj(name, P, [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)], None, "Dark")


PARTS = []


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
    f = os.path.join(tempfile.gettempdir(), "mesa_v3_" + hashlib.md5(open(__file__, "rb").read()).hexdigest()[:12] + ".pkl"); keep = lambda p: p if isinstance(p, tuple) else p.__dict__
    if not os.path.exists(f):
        q = panels()
        with open(f, "wb") as h: pickle.dump([keep(p) for p in q], h)
        return q
    out = []
    for d in pickle.load(open(f, "rb")):
        if isinstance(d, tuple): out.append(d); continue
        p = Part.__new__(Part); p.__dict__.update(d); out.append(p)
    return out


def build(save=None):
    global COL
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear(); COL = bpy.data.collections.new("DantonMesaV3"); bpy.context.scene.collection.children.link(COL); PARTS[:] = made(); back = []
    for p in PARTS:
        if isinstance(p, tuple):
            _, sp, un = p; G = np.concatenate([sp, un[::-1]]); h, w = G.shape[:2]; V, F = [], []
            for s in (1, -1):
                k = len(V); V += (G.reshape(-1, 3) * (1, s, 1)).tolist(); q = [[k + a * w + b, k + a * w + b + 1, k + (a + 1) * w + b + 1, k + (a + 1) * w + b] for a in range(h - 1) for b in range(w - 1)]; F += [f[::-1] for f in q] if s > 0 else q
                end = [k + a * w + w - 1 for a in range(h)]; F.append(end if s > 0 else end[::-1])
            o = obj("Spoiler", V, F, None, "Paint"); import bmesh; b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.remove_doubles(b, verts=b.verts, dist=.0005); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(o.data); b.free()
            o.data.set_sharp_from_angle(angle=math.radians(38)); continue
        if FINE and p.mat == "Paint":
            q, g, m = finer(p); (obj if p.centre else both)(p.name, q, g, m, p.mat); continue
        if p.centre: obj(p.name, p.P, p.F, p.N, p.mat)
        else: both(p.name, p.P, p.F, p.N, p.mat)
        for a, b_, c, d, n in p.back:
            for s in ((1,) if p.centre else (1, -1)): back.append([np.array(q) * (1, s, 1) for q in ((a, b_, c, d) if s > 0 else (d, c, b_, a))])
    V = [v for q in back for v in q]; obj("Seam_Backing", V, [[i, i + 1, i + 2, i + 3] for i in range(0, len(V), 4)], None, "Dark")
    c = lines(); moulding("Arch_Front", c["farch"], 0, 1, 52); moulding("Arch_Rear", c["rarch"], 0, 1, 52); wheels()
    for nm, a, b in (("Core_Mid", (.56, -.83, .30), (2.50, .83, 1.2)), ("Core_Long", (-.80, -.62, .34), (3.62, .62, 1.0)), ("Core_Tail", (-.80, -.70, .40), (-.50, .70, 1.15))): box(nm, a, b)
    for nm, x in (("F", WB), ("R", .02)):
        for s in (1, -1):
            a = np.radians(np.linspace(-4, 184, 20)); P = np.array([(x + .47 * math.cos(t), s * y, .42 + .47 * math.sin(t)) for y in (.60, .915) for t in a]); n = 20; obj("Well_" + nm + ("L" if s > 0 else "R"), P, [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)], None, "Dark")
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
VIEWS = {"front34": ((8.6, 5.6, 1.75), (1.75, 0, .84), 62, (1700, 950)), "rear34": ((-5.6, 5.8, 1.85), (1.2, 0, .88), 62, (1700, 950)), "doors": ((1.3, 5.2, 1.35), (1.25, .8, .88), 62, (1600, 950)), "fender": ((5.2, 4.2, 1.45), (2.95, .75, .88), 70, (1500, 950)), "quarter": ((-2.8, 3.8, 1.5), (-.25, .7, .98), 66, (1500, 950)), "hood": ((6.9, 1.7, 2.6), (3.2, 0, 1.08), 62, (1500, 900)), "roof": ((-4.6, 3.6, 4.0), (.6, 0, 1.6), 66, (1500, 900)), "nose": ((8.2, 2.0, 1.1), (3.6, .1, .72), 70, (1500, 950)), "tail": ((-5.2, 1.9, 1.3), (-.8, .1, .95), 60, (1500, 950)), "crop_door_seam": ((1.5, 5, .95), (1.31, .9, .85), 135, (1600, 1100)), "crop_rear_seam": ((-3.3, 3.6, 1.3), (-.62, .85, .95), 150, (1600, 1100)), "crop_gate_corner": ((-5, 1.5, 1.1), (-1, .50, .84), 150, (1600, 1100)), "crop_cowl": ((5.2, 2.6, 2.6), (2.62, .68, 1.30), 130, (1600, 1100)), "crop_roof_nick": ((.2, 4.4, 2.9), (.42, .68, 1.68), 150, (1600, 1100)), "crop_glass_corner": ((.0, 5, 1.6), (-.05, .78, 1.40), 110, (1600, 1100)), "side": ((1.45, 14, 1.0), (1.45, 0, .92), 88, (1900, 760))}


def stage():
    sc = bpy.context.scene; w = bpy.data.worlds.new("Studio"); sc.world = w; w.use_nodes = True; bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.80, .82, .85, 1); bg.inputs[1].default_value = .35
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
    if a[0] == "render" and a[2] == "surface": globals().update(FINE=True)                  # zebra on the fine copy, to judge the surface apart from the mesh
    if a[0] == "render":                                                   # render <folder or -> clay|zebra|ortho view ...
        build(); cam = stage(); folder = out if a[1] == "-" else a[1]; os.makedirs(folder, exist_ok=True); names = a[3:] or (list(ORTHO) if a[2] == "ortho" else list(VIEWS))
        if a[2] in ("zebra", "surface"):
            z, x = zebra(), zebra(True); dull = [o for o in COL.objects]
        for n in names:
            if a[2] in ("zebra", "surface"):
                for o in COL.objects:
                    if o.data.materials[0].name.split(".")[0] in ("Paint", "Zebra") or o.name in ("Windshield", "Glass_Rear") or o.name.startswith("Glass_"): o.data.materials[0] = x if n in ("hood", "nose", "tail", "ortho_front", "ortho_rear") else z
            shoot(cam, n, os.path.abspath(os.path.join(folder, (n if a[2] == "ortho" else a[2] + "_" + n) + ".jpg")))


if __name__ == "__main__": main()
