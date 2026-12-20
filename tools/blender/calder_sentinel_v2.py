"""Calder Sentinel (highway patrol): original full-size SUV in the proportions of a 2021 to 2024 Chevrolet Tahoe PPV. Bare body: no livery, police gear or cabin.

Same method as forge_regent.py (its helpers are copied here, none of its shapes):
  1. MASTER SURFACES. A few cubic B-spline sheets (side wall, greenhouse, body top, cabin top, nose, tail, back glass), joined by curvature-continuous fillets.
  2. FEATURE LINES. Seams, arch lips, window, lamp and grille openings are curves on that surface, measured off solved photos.
  3. PANELS. Each panel is the area between its feature lines, filled with points on the surface. Every vertex carries the surface normal. No booleans.
  4. Panel edges are pulled back 2 mm: gaps are real, over a dark channel.
x forward from the rear axle, y left, z up, metres, ground at 0.
  blender -b --factory-startup --python tools/blender/calder_sentinel_v2.py -- build
  blender -b --factory-startup --python tools/blender/calder_sentinel_v2.py -- render <folder or -> clay|gloss|zebra [view ...]
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)

# Published: 210.7 x 81.0 x 75.9 in, wheelbase 120.9, track 68.5 / 68.3, tire 275/55R20 on a 20 x 9 steel wheel
LENGTH, WIDTH, HEIGHT, WB, TRACK_F, TRACK_R, TIRE_R = 5.352, 2.057, 1.928, 3.071, 1.740, 1.735, .405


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
def ledge(z, at, rise, a, b):
    """Crisp edge just below height `at`, faded back into the surface between at - a and at - b."""
    d = at - z; return smin(smax(0 * z, d / rise, .16), 0 * z + 1, .5) * (1 - step(d, a, b))


SX = [-1.5, -1.15, -.85, -.5, 0, .5, 1.0, 1.6, 2.2, 2.7, 3.1, 3.4, 3.6, 3.8, 4.1]
_z = [.28, .42, .50, .56, .64, .74, .88, 1.02, 1.14, 1.22, 1.28, 1.35, 1.46]
_d = .005 + np.array([.870, .905, .935, .950, .945, .942, .950, .953, .944, .936, .923, .899, .855])
_e = np.array([-.23, -.085, .006, .010, .010, .002, 0, 0, .002, .004, .006, .004, -.010, -.052, -.22])          # plan: how far the ends draw in
WALL = Net(SX, _z, [d + _e * (1 + .25 * max(0, z - 1.0) / .35) for z, d in zip(_z, _d)])
_b = np.array([.75, .868, .872, .876, .878, .878, .876, .868, .845, .810, .72])
GH = Net([-1.3, -.92, -.6, -.25, .14, .6, 1.2, 1.8, 2.2, 2.6, 3.0], [1.25, 1.33, 1.40, 1.50, 1.60, 1.70, 1.79, 1.92], [_b + o + e * np.array([1, 1, 1, 1, .45, 0, 0, 0, 0, 0, 0]) for o, e in zip((.040, .022, 0, -.036, -.074, -.114, -.155, -.222), (.018, .016, .012, .006, .002, 0, 0, 0))])
CAB = Line([(-1.4, 1.79), (-1.05, 1.845), (-.8, 1.868), (-.5, 1.886), (0, 1.900), (.6, 1.906), (1.2, 1.905), (1.6, 1.895), (1.85, 1.876), (2.0, 1.850), (2.12, 1.803), (2.25, 1.733), (2.4, 1.645), (2.6, 1.532), (2.8, 1.412), (3.0, 1.288), (3.4, 1.02)])
BODY = Line([(-1.6, 1.40), (-1.2, 1.405), (-.8, 1.415), (-.4, 1.425), (0, 1.425), (.25, 1.412), (.5, 1.380), (.8, 1.357), (1.4, 1.350), (2.0, 1.348), (2.4, 1.358), (2.65, 1.378), (2.9, 1.386), (3.2, 1.375), (3.5, 1.350), (3.7, 1.327), (3.85, 1.300), (3.95, 1.272), (4.05, 1.230), (4.2, 1.14)])
BEV = Line([(2.2, .70), (2.5, .67), (2.8, .625), (3.1, .59), (3.4, .56), (3.7, .535), (4.2, .50)])
NY, NZ = [0, .3, .5, .6, .70, .79, .86, .95, 1.05], [.26, .34, .42, .50, .60, .70, .82, .94, 1.04, 1.12, 1.22, 1.34]
_hi, _lo = np.array([0, .014, .050, .092, .150, .205, .262, .42, .72]), np.array([0, .003, .014, .044, .122, .205, .270, .42, .72])
NOSE = Net(NY, NZ, [c - (_lo * (1 - t) + _hi * t) for c, t in zip([3.76, 3.90, 3.985, 4.035, 4.052, 4.054, 4.050, 4.047, 4.038, 4.026, 3.995, 3.90], [0, 0, 0, 0, 0, .3, 1, 1, 1, 1, 1, 1])])
TY, TZ = [0, .35, .58, .74, .84, .92, 1.02], [.26, .36, .44, .52, .60, .70, .765, .800, .835, .88, .96, 1.02, 1.10, 1.165, 1.195, 1.30, 1.41, 1.50]
_t = np.array([0, .014, .045, .090, .155, .300, .62])
TAIL = Net(TY, TZ, [c + _t for c in (-.98, -1.12, -1.225, -1.282, -1.303, -1.306, -1.300, -1.262, -1.212, -1.200, -1.204, -1.196, -1.176, -1.172, -1.186, -1.180, -1.164, -1.11)])
_r = np.array([0, .014, .045, .085, .140, .230, .42])
REAR = Net(TY, [1.30, 1.40, 1.55, 1.70, 1.81, 1.92], [c + _r for c in (-1.205, -1.152, -1.066, -.972, -.900, -.825)])          # back glass
for _n in (NOSE, TAIL, REAR): _n.c[:, 0] = _n.c[:, 1] = _n.c[:, :2].mean(1)                                   # level across the centreline, so the halves meet without a point
CREASE = Line([(-.4, .70), (.5, .700), (1.3, .680), (2.0, .664), (2.6, .65), (3.1, .64)])              # the doors kick out again below this line
ARCH = {"f": (3.06, .42, [(-40, .56), (-10, .54), (10, .545), (28, .570), (44, .590), (58, .560), (75, .512), (90, .500), (110, .495), (130, .50), (160, .49), (190, .48), (215, .48)]),
        "r": (.0, .42, [(-40, .50), (-10, .50), (20, .505), (50, .52), (90, .52), (130, .52), (160, .49), (190, .48), (215, .48)])}
ARCH = {k: (x, z, Line(p)) for k, (x, z, p) in ARCH.items()}                       # centre and radius by angle from straight ahead


SHOULDER = Line([(-1.1, 1.283), (-.8, 1.273), (.27, 1.252), (1.35, 1.236), (2.5, 1.222), (3.3, 1.192), (3.7, 1.17)])          # crease from the head lamp to the tail lamp


def off_arch(k, x, z):
    """Distance outside the wheel opening."""
    cx, cz, r = ARCH[k]; a = np.degrees(np.arctan2(z - cz, x - cx)); a = np.where(a < -90, a + 360, a); return np.hypot(x - cx, z - cz) - r(np.clip(a, -40, 215))


def flare(x, z):
    """Broad raised band round the squared wheel openings, with a soft outer shoulder."""
    o = 0
    for k in "fr": d = off_arch(k, x, z); o = o + .056 * (1 - step(d, .030, .190)) * step(z, .20, .40)
    return o


def fold(d):
    """Soft shoulder step: 0 above the line, 1 a hand below it, faded back lower down. A sharper edge needs more points than the budget has."""
    return step(d, -.020, .075) * (1 - step(d, .09, .30))


def side(x, z):
    d = ledge(z, CREASE(x), .030, .035, .16) * (step(x, .55, .95) * (1 - step(x, 2.05, 2.50)))
    return WALL(x, z) - .014 * d + .0062 * fold(SHOULDER(x) - z) * step(x, -1.05, -.70) * (1 - step(x, 2.9, 3.5)) + flare(x, z)


FOLD = Line([(2.3, .53), (2.8, .50), (3.3, .435), (3.8, .39), (4.2, .37)])


def top(x, y):
    """Roof and hood height. The hood has a raised middle with a soft-edged fold down each side."""
    g = step(x, 2.3, 2.75); s = .30 * step(x, 2.9, 3.6); h = BODY(x + s * y * y) - .050 * y * y - .011 * step(y, FOLD(x), FOLD(x) + .045) * (1 - step(x, 3.45, 3.95)); b = BEV(x); zb = BODY(x + s * b * b) - .050 * b * b
    return smin(h, zb - .30 * (y - b), .012) * g + (h - .02 * y * y) * (1 - g)


def cab(x, y):
    x, y = np.asarray(x, float), np.abs(np.asarray(y, float)); w = step(x, .7, 1.8); return CAB(x + .26 * w * y * y) - .070 * y * y


def unit(f, a, b, e=1e-3):
    """f(a, b) and the factor that turns a height error into a distance."""
    w = f(a, b); return w, 1 / np.sqrt(1 + ((f(a + e, b) - w) / e) ** 2 + ((f(a, b + e) - w) / e) ** 2)


def field(p, below=False):
    """Distance-like value, negative inside: the body (side, top, nose, tail) joined with the cabin by fillets."""
    p = np.asarray(p, float); x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    w, k = unit(side, x, z); s = (y - w) * k
    T, k = unit(top, x, y); t = (z - T) * k
    f = smax(s, t, .030 + .050 * step(x, 2.35, 2.85))
    w, k = unit(NOSE, np.minimum(y, 1.1), z); f = smax(f, (x - w) * k, .050 + .028 * step(z, 1.0, 1.15))
    w, k = unit(TAIL, np.minimum(y, 1.1), z); f = smax(f, (w - x) * k, .060)
    w, k = unit(cab, x, y); c = (z - w) * k
    w, k = unit(GH, np.clip(x, -1.6, 3.4), z); g = (y - w) * k
    if below: return f
    w, k = unit(REAR, np.minimum(y, 1.1), z); g = smax(g, (w - x) * k, .075)
    c = smax(smax(c, g, .085), T - .010 - z, .004)
    return smin(f, c, .008 + .035 * (1 - step(x, -.05, .35)))


def grad(p, e=5e-4):
    p = np.asarray(p, float); g = np.stack([field(p + d) - field(p - d) for d in np.eye(3) * e], -1) / (2 * e); return g


def normal(p): g = grad(p); return g / np.linalg.norm(g, axis=-1, keepdims=True)


def shell(p, e=5e-4):
    """Normal of the body alone, for the doors, whose top edge runs right at the foot of the glass."""
    g = np.stack([field(p + d, True) - field(p - d, True) for d in np.eye(3) * e], -1); return g / np.linalg.norm(g, axis=-1, keepdims=True)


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


def from_side(x, z): x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float)); return cast(np.stack([x, x * 0 + 1.45, z], -1), (0, -1, 0), 1.45)
def from_top(x, y): x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float)); return cast(np.stack([x, y, x * 0 + 2.3], -1), (0, 0, -1), 2.1)
def from_front(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 + 4.6, y, z], -1), (-1, 0, 0), 3.3)
def from_rear(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 - 1.7, y, z], -1), (1, 0, 0), 3.3)
class Curve:
    """A feature line: smooth curve through a few 3D points, dropped onto the body."""
    def __init__(self, pts, drop=True, n=240):
        p = np.array(pts, float); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]; u = np.linspace(0, s[-1], n)
        q = np.stack([Line(np.stack([s, p[:, k]], 1))(u) if len(p) > 3 else np.interp(u, s, p[:, k]) for k in range(3)], 1)
        self.p = land(q) if drop else q; self.s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(self.p, axis=0), axis=1))]; self.s /= self.s[-1]


def unit_(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)
def cab_normal(p): x, y = np.array([p[0]]), np.array([p[1]]); e = 1e-3; g = np.array([-(cab(x + e, y) - cab(x - e, y))[0] / (2 * e), -(cab(x, y + e) - cab(x, y - e))[0] / (2 * e), 1]); return g / np.linalg.norm(g)


# ---------------------------------------------------------------- panels: an outline on the surface, filled with points on the surface
class Flat:
    """Chart: the surface seen along a direction d."""
    def __init__(self, d, up=(0, 0, 1)): self.d = unit_(np.array(d, float)); self.a = unit_(np.cross(up, self.d)); self.b = np.cross(self.d, self.a)
    def uv(self, p): return np.stack([p @ self.a, p @ self.b], -1)
    def hit(self, q): return cast(np.outer(q[:, 0], self.a) + np.outer(q[:, 1], self.b) + self.base - self.d * 2.5, self.d, 5.0)
    base = np.zeros(3)


class Round:
    """Chart: the surface seen from all round towards an upright axis (bumpers)."""
    def __init__(self, x, s): self.x, self.s = x, s
    def uv(self, p): return np.stack([.9 * np.arctan2(p[:, 1], self.s * (p[:, 0] - self.x)), p[:, 2]], -1)
    def hit(self, q): a = q[:, 0] / .9; d = np.stack([self.s * np.cos(a), np.sin(a), a * 0], 1); return cast(np.array([self.x, 0, 0]) + d * 2.5 + np.outer(q[:, 1], (0, 0, 1)), -d, 2.5)


SIDE_ON, ABOVE = Flat((0, -1, 0)), Flat((0, 0, -1), (0, 1, 0))


def dense(P, tol=.0009, turn=9.0, far=.16):
    """Fewest points of a dense line that keep its shape and the turn of the surface along it."""
    P = np.asarray(P, float); N = normal(P); keep = [0]; i = 0; n = len(P)
    while i < n - 1:
        j = i + 1
        while j < n - 1:
            k = j + 1; d = P[k] - P[i]; L = np.linalg.norm(d); q = P[i:k + 1] - P[i]; e = np.linalg.norm(q - np.outer(q @ d / max(L * L, 1e-12), d), axis=1).max()
            if e > tol or L > far or N[i] @ N[k] < math.cos(math.radians(turn)): break
            j = k
        keep.append(j); i = j
    if len(keep) > 2 and np.linalg.norm(P[keep[-1]] - P[keep[-2]]) < .25 * np.linalg.norm(P[keep[-2]] - P[keep[-3]]): keep.pop(-2)
    return P[keep]


def seam(*pts, **k):
    """Smooth line through 3D points on the body, as few points as will do."""
    return dense(Curve(np.array(pts, float), n=160).p, **k)


def bent(pts, r, closed=False, **k):
    """Straight-sided line with rounded corners on the body."""
    P = np.array(pts, float)
    if closed: q = rounded(P, r, 5); q = np.concatenate([q, q[:1]])
    else: q = rounded(P, r, 5); q = np.concatenate([P[:1], q[6:-6], P[-1:]])
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]; u = np.linspace(0, s[-1], 200); return dense(land(np.stack([np.interp(u, s, q[:, i]) for i in range(3)], 1)), **k)


def run(*lines):
    """One closed outline from lines laid end to end."""
    o = []
    for l in lines:
        for p in np.atleast_2d(l):
            if not o or np.linalg.norm(p - o[-1]) > .0015: o.append(np.asarray(p, float))
    if np.linalg.norm(o[0] - o[-1]) < .0015: o.pop()
    return np.array(o)


def near_line(q, loops):
    d = np.full(len(q), 9.0)
    for L in (l for l in loops if len(l) > 1):
        A, B = L[:-1], L[1:]; e = B - A; t = np.clip(((q[:, None] - A) * e).sum(-1) / np.maximum((e * e).sum(-1), 1e-12), 0, 1); d = np.minimum(d, np.linalg.norm(A + e * t[..., None] - q[:, None], axis=-1).min(1))
    return d


class Panel:
    """name, material, P, N, F, and the edges (pairs) that were on the outline."""
    def __init__(self, name, mat_, loop, chart, step_=(.12, .12), holes=(), lines=(), centre=False, turn=1.8, least=.022, gap=.002, sink=0.0, hit=None, nrm=None, rounds=4):
        from mathutils.geometry import delaunay_2d_cdt
        self.name, self.mat, self.centre = name, mat_, centre; chart_hit = chart.hit; hit = hit or chart_hit; nrm = nrm or normal; sc = np.array(step_); loops = [np.asarray(loop)] + [np.asarray(h) for h in holes]; UV = [chart.uv(l) / sc for l in loops]; LN = [chart.uv(np.asarray(l)) / sc for l in lines]
        good = lambda q: np.logical_and.reduce([inside(q, UV[0])] + [~inside(q, h) for h in UV[1:]]); ring = [np.concatenate([l, l[:1]]) for l in UV]; ok = [good(q) & (near_line(q, ring) > .13) for q in LN]; lines, LN = [np.asarray(l)[o] for l, o in zip(lines, ok)], [q[o] for q, o in zip(LN, ok)]
        P3 = np.concatenate(loops + lines); fixed = np.concatenate(UV + LN); E = []; k = 0
        for l in UV: n = len(l); E += [(k + i, k + (i + 1) % n) for i in range(n)]; k += n
        rows = len(P3)                                                           # extra rows are points only, never forced edges: a forced edge with a point on it leaves slivers
        lo, hi = UV[0].min(0), UV[0].max(0); g = np.stack(np.meshgrid(*[np.linspace(a, b, max(int(round(b - a)), 1) + 1) for a, b in zip(lo, hi)]), -1).reshape(-1, 2); g = g[good(g)]; g = g[near_line(g, ring + LN) > .42] if len(g) else g
        pts, X = g, (hit(g * sc) if len(g) else np.zeros((0, 3)))
        for it in range(rounds + 1):
            A = np.concatenate([fixed, pts]); Q = np.concatenate([P3, X]); sh = A + np.stack([A[:, 1] * 1e-4, A[:, 0] * -1.3e-4], 1); V, _, F, src, _, _ = delaunay_2d_cdt([Vector(v) for v in sh], E, [], 0, 1e-7); ids = [s[0] if s else -1 for s in src]; V = np.array([tuple(v) for v in V])
            T = [f for f in F]; c = np.array([V[f].mean(0) for f in T]); ok = good(c); F = [[ids[v] for v in f] for f, o in zip(T, ok) if o and min(ids[v] for v in f) >= 0]; bad = sum(1 for f, o in zip(T, ok) if o and min(ids[v] for v in f) < 0)
            if bad: print("CROSSED", name, [c_.round(3).tolist() for c_ in [P3[[s[0] for v in f for s in [src[v]] if s and s[0] < len(P3)]].mean(0) for f, o in zip(T, ok) if o and min(ids[v] for v in f) < 0]]) if not it else None
            N = nrm(Q)
            if it == rounds: break
            e = np.array(sorted({tuple(sorted((f[i], f[(i + 1) % len(f)]))) for f in F for i in range(len(f))})); r_ = {tuple(sorted(v)) for v in E}; e = np.array([v for v in e if tuple(v) not in r_]); d = np.linalg.norm(Q[e[:, 0]] - Q[e[:, 1]], axis=1); ang = np.degrees(np.arccos(np.clip((N[e[:, 0]] * N[e[:, 1]]).sum(1), -1, 1))); w = (ang > 3 * turn) & (d > 2 * least); e, m = e[w], ((A[e[:, 0]] + A[e[:, 1]]) / 2)[w]
            if not len(m): break
            Y = hit(m * sc); ok = ~np.isnan(Y[:, 0]); m, Y, e = m[ok], Y[ok], e[ok]; miss = np.degrees(np.arccos(np.clip((nrm(Y) * unit_(N[e[:, 0]] + N[e[:, 1]])).sum(1), -1, 1)))          # how far the shaded normal is off halfway along the edge
            o = np.argsort(-miss); o = o[miss[o] > turn]; m, Y = m[o], Y[o]; new = []
            if not len(m): break
            for i in range(len(m)):
                if all(np.linalg.norm(Y[i] - Y[j]) > least * 1.3 for j in new): new.append(i)
            dd = near_line(m[new] * sc, [v * sc for v in ring]); new = [i for i, v in zip(new, dd) if v > least * .5]
            if not new: break
            pts = np.concatenate([pts, m[new]]); X = np.concatenate([X, Y[new]])
        if centre: F = [f for f in F if max(abs(Q[v][1]) for v in f) > 1e-4]
        F = self.flip(F, A * sc, Q, N, nrm, (lambda p: p) if nrm not in (normal, shell) else land); P = Q.copy(); out = np.zeros_like(P)
        for f in F:
            if (np.cross(P[f[1]] - P[f[0]], P[f[2]] - P[f[0]]) * N[f].mean(0)).sum() < 0: f.reverse()
        D = {(f[i], f[(i + 1) % len(f)]) for f in F for i in range(len(f))}; mid = lambda a, b: centre and abs(P[a][1]) < 1e-4 and abs(P[b][1]) < 1e-4; self.rim = [v for v in D if v[::-1] not in D and not mid(*v)]
        seen = np.zeros(len(P))
        for a, b in self.rim:
            o = unit_(np.cross(P[b] - P[a], N[a] + N[b]))
            for v in (a, b): out[v] += o; seen[v] += 1
        out[seen == 1] *= 2
        r = np.unique(np.array(self.rim)); u = out[r] * 2 / np.maximum((out[r] ** 2).sum(1, keepdims=True), 1.0); u[np.abs(P[r, 1]) < 1e-4, 1] = 0 if centre else u[np.abs(P[r, 1]) < 1e-4, 1]; P[r] -= u * gap * .5 * 2 / 2
        self.raw = Q; self.out = np.zeros_like(P); self.out[r] = u; self.N = N; self.P = P - N * sink; self.F = F
    @staticmethod
    def flip(F, A, P, N, nrm, land_, passes=5):
        """Turn diagonals so triangles run along a crease, not across it: the edge whose shaded normal is nearer the true one halfway along wins."""
        F = [list(f) for f in F if len(f) == 3]; ar = lambda a, b, c: (A[b][0] - A[a][0]) * (A[c][1] - A[a][1]) - (A[b][1] - A[a][1]) * (A[c][0] - A[a][0]); memo = {}
        for f in F:
            if ar(*f) < 0: f.reverse()
        def off(prs):
            new = [p for p in prs if p not in memo]
            if new: i, j = np.array(new).T; n = nrm(land_((P[i] + P[j]) / 2)); memo.update(zip(new, np.arccos(np.clip((n * unit_(N[i] + N[j])).sum(1), -1, 1))))
            return [memo[p] for p in prs]
        for _ in range(passes):
            E = {(f[i], f[(i + 1) % 3]): k for k, f in enumerate(F) for i in range(3)}; C = []
            for (a, b), k in E.items():
                j = E.get((b, a))
                if a > b or j is None: continue
                c, d = (next(v for v in F[q] if v not in (a, b)) for q in (k, j))
                if min(ar(c, a, d), ar(d, b, c)) > .16 * (ar(a, b, c) + ar(b, a, d)): C.append((a, b, c, d, k, j))
            if not C: break
            gain = np.array(off([(min(c[:2]), max(c[:2])) for c in C])) - np.array(off([(min(c[2:4]), max(c[2:4])) for c in C])); done = set()
            for i in np.argsort(-gain):
                if gain[i] < .003: break
                a, b, c, d, k, j = C[i]
                if k in done or j in done: continue
                F[k], F[j] = [c, a, d], [d, b, c]; done |= {k, j}
            if not done: break
        return F
    def tris(self): return sum(len(f) - 2 for f in self.F) * 2
    def whole(self):
        use = np.unique(np.array(self.F)); at = np.full(len(self.P), -1); at[use] = np.arange(len(use)); self.P, self.N, self.F = self.P[use], self.N[use], [[int(at[v]) for v in f] for f in self.F]
        if not self.centre: return self.P, self.F, self.N
        n = len(self.P); z = np.abs(self.P[:, 1]) < 1e-4; idx = n - 1 + np.cumsum(~z); idx[z] = np.flatnonzero(z); N = self.N.copy(); N[z, 1] = 0; return np.concatenate([self.P, self.P[~z] * (1, -1, 1)]), self.F + [[int(idx[v]) for v in f[::-1]] for f in self.F], np.concatenate([N, N[~z] * (1, -1, 1)])


# ---------------------------------------------------------------- feature lines, measured off the solved photos (x, y, z), then dropped on the body
J = dict(door_f=(2.450, .93, .425), belt_f=(2.545, .88, 1.315), dc=(2.360, .89, 1.303), belt_b=(1.365, .895, 1.321), belt_r=(.237, .876, 1.396), top_b=(1.335, .70, 1.827), seam_b=(1.326, .68, 1.850), seam_r=(.455, .69, 1.836), door_b=(1.310, .92, .457), door_r=(.545, .97, .468), sill_f=(2.628, .97, .425), sill_r=(.517, .98, .470),
         arch_f=(3.450, 1.0, .850), bump_f=(3.590, .925, .465), arch_r=(-.314, 1.01, .880), trim_r=(-.500, .99, .535), val_r=(-.512, .95, .385), pill_f=(2.610, .785, 1.386), hood_r=(2.700, .770, 1.360), top_f=(2.000, .645, 1.800), top_r=(-.735, .620, 1.850), dpt=(-.815, .672, 1.790), qgt=(.145, .715, 1.798),
         lamp_t=(3.562, .912, 1.142), lamp_i=(3.929, .589, 1.107), lamp_n=(3.944, .592, 1.022), lamp_l=(3.677, .895, 1.004), lamp_f=(3.598, .918, 1.036), tl_t=(-1.062, .732, 1.394), tl_u=(-.925, .838, 1.394), tl_q=(-.922, .880, 1.010), tl_b=(-1.092, .740, .972))


def pair(P, r=.010, n=3):
    """Open line with rounded corners, always the same number of points, so two of them can be joined."""
    P = np.array(P, float); q = rounded(P, r, n); return land(np.concatenate([P[:1], q[n + 1:-n - 1], P[-1:]]))


TONGUE = [(3.677, .895, 1.004), (3.784, .831, .985), (3.876, .728, .964), (3.886, .718, .880), (3.741, .866, .834), (3.700, .886, .818)]          # edge of the painted blade under the lamp: the C light follows it
C_IN = [(3.735, .862, 1.003), (3.805, .812, 1.001), (3.906, .678, .974), (3.913, .674, .864), (3.764, .851, .830), (3.752, .858, .822)]
POCKET = [(3.736, .869, .822), (3.764, .852, .828), (3.768, .846, .589), (3.802, .820, .574), (3.937, .676, .571), (3.979, .616, .628), (4.000, .566, .664), (4.05, 0, .671)]
HORN = [(3.590, .925, .465), (3.700, .86, .455), (3.830, .725, .434), (3.834, .692, .402), (3.878, .629, .401), (3.975, .600, .530), (4.017, .510, .626), (4.05, 0, .631)]


def lines():
    """Every shut line and opening once, as a list of points that the panels on both sides share."""
    j = {k: land(np.array([v]))[0] for k, v in J.items()}; S = {"j": j}; s = lambda k: j[k]; flat = lambda *p: np.array(p)
    def put_(k, *p, a=None, b=None, f=seam, **kw): q = f(*p, **kw); q[0] = j[a] if a else q[0]; q[-1] = j[b] if b else q[-1]; S[k] = q
    def mid0(k, i=-1): S[k][i, 1] = 0; S[k][i] = land(S[k][i:][:1] if i else S[k][:1])[0]; S[k][i, 1] = 0
    # doors and the painted frames over the glass
    put_("door_f", s("door_f"), (2.490, .95, .550), (2.525, .95, .700), (2.550, .95, .900), (2.563, .945, 1.100), (2.566, .935, 1.220), s("belt_f"), a="door_f", b="belt_f", turn=4, far=.12)
    put_("seam_f", s("belt_f"), (2.465, .83, 1.400), (2.345, .80, 1.495), (2.210, .765, 1.606), (2.095, .74, 1.693), (1.978, .72, 1.763), (1.865, .705, 1.802), (1.747, .695, 1.822), (1.545, .685, 1.836), s("seam_b"), a="belt_f", b="seam_b"); put_("seam_t", s("seam_b"), (1.05, .678, 1.858), (.75, .675, 1.861), (.58, .675, 1.858), (.505, .68, 1.850), s("seam_r"), a="seam_b", b="seam_r")
    put_("seam_d", s("seam_r"), (.425, .715, 1.780), (.370, .755, 1.690), (.300, .82, 1.540), (.258, .86, 1.450), s("belt_r"), a="seam_r", b="belt_r")
    put_("door_b", s("door_b"), (1.380, .94, .550), (1.408, .945, .680), (1.405, .95, .900), (1.397, .95, 1.080), (1.383, .925, 1.240), s("belt_b"), a="door_b", b="belt_b", turn=4, far=.12); put_("post", s("belt_b"), (1.360, .85, 1.450), (1.348, .77, 1.660), s("top_b"), a="belt_b", b="top_b"); put_("post_t", s("top_b"), s("seam_b"), a="top_b", b="seam_b", f=flat)
    put_("door_r", s("door_r"), (.532, .98, .580), (.512, .98, .680), (.475, .98, .770), (.408, .97, .865), (.335, .96, .960), (.285, .95, 1.060), (.246, .94, 1.180), (.230, .92, 1.280), s("belt_r"), a="door_r", b="belt_r", turn=4, far=.11)
    put_("belt_0", s("belt_f"), s("dc"), a="belt_f", b="dc", f=flat); put_("belt_1", s("dc"), (2.1, .89, 1.308), (1.75, .89, 1.314), s("belt_b"), a="dc", b="belt_b"); put_("belt_2", s("belt_b"), (1.0, .89, 1.329), (.70, .89, 1.339), (.50, .885, 1.354), (.37, .88, 1.373), s("belt_r"), a="belt_b", b="belt_r")
    put_("day_f", s("dc"), (2.335, .83, 1.420), (2.270, .80, 1.515), (2.170, .76, 1.618), (2.050, .73, 1.704), (1.905, .71, 1.773), (1.740, .70, 1.804), (1.540, .70, 1.820), s("top_b"), a="dc", b="top_b"); put_("day_r", s("top_b"), (1.0, .70, 1.834), (.70, .70, 1.836), s("seam_r"), a="top_b", b="seam_r")
    put_("sill_0", s("sill_f"), s("door_f"), a="sill_f", b="door_f", f=flat); put_("sill_1", s("door_f"), (2.1, .92, .436), (1.7, .92, .447), s("door_b"), a="door_f", b="door_b"); put_("sill_2", s("door_b"), (.95, .92, .463), s("door_r"), a="door_b", b="door_r", f=seam); put_("sill_3", s("door_r"), s("sill_r"), a="door_r", b="sill_r", f=flat)
    # arches
    put_("arch_f", s("sill_f"), (2.655, .98, .520), (2.672, 1.0, .600), (2.702, 1.0, .690), (2.757, 1.0, .780), (2.835, 1.0, .850), (2.935, 1.0, .897), (3.045, 1.0, .919), (3.170, 1.0, .926), (3.290, 1.0, .921), (3.378, 1.0, .900), s("arch_f"), a="sill_f", b="arch_f", far=.10, turn=14)
    put_("arch_f2", s("arch_f"), (3.505, .98, .772), (3.548, .97, .680), (3.574, .95, .580), s("bump_f"), a="arch_f", b="bump_f", far=.10, turn=14)
    put_("arch_r", s("arch_r"), (-.250, 1.0, .918), (-.155, 1.0, .942), (-.030, 1.0, .951), (.110, 1.0, .946), (.225, 1.0, .920), (.330, 1.0, .868), (.410, 1.0, .796), (.466, 1.0, .700), (.494, 1.0, .590), s("sill_r"), a="arch_r", b="sill_r", far=.10, turn=14); put_("arch_r2", s("trim_r"), (-.455, 1.0, .650), (-.395, 1.0, .770), s("arch_r"), a="trim_r", b="arch_r", far=.10, turn=14); put_("arch_v", s("val_r"), s("trim_r"), a="val_r", b="trim_r", f=flat)
    # hood, fender, lamp
    put_("post_f", s("belt_f"), s("pill_f"), a="belt_f", b="pill_f", f=flat); put_("cowl_s", s("pill_f"), s("hood_r"), a="pill_f", b="hood_r", f=flat)
    S["hood_s"] = q = bent([s("hood_r"), (2.835, .846, 1.308), (3.200, .872, 1.277), (3.490, .856, 1.246), s("lamp_t")], .030); q[0], q[-1] = j["hood_r"], j["lamp_t"]
    put_("hood_b", (2.800, 0, 1.385), (2.790, .25, 1.385), (2.765, .50, 1.38), (2.735, .68, 1.37), s("hood_r"), b="hood_r"); mid0("hood_b", 0); put_("hood_l", s("lamp_i"), (3.985, .40, 1.103), (4.012, .20, 1.101), (4.020, 0, 1.100), a="lamp_i"); mid0("hood_l")
    put_("lamp_h", s("lamp_t"), (3.700, .855, 1.133), (3.800, .770, 1.122), (3.880, .672, 1.113), s("lamp_i"), a="lamp_t", b="lamp_i"); put_("lamp_v", s("lamp_i"), s("lamp_n"), a="lamp_i", b="lamp_n", f=flat); S["lamp_u"] = q = bent([s("lamp_n"), (3.812, .800, 1.034), (3.715, .872, 1.040), s("lamp_l")], .02); q[0], q[-1] = j["lamp_n"], j["lamp_l"]
    put_("lamp_o", s("lamp_l"), (3.630, .910, 1.012), s("lamp_f"), a="lamp_l", b="lamp_f"); put_("lamp_e", s("lamp_f"), (3.572, .915, 1.080), s("lamp_t"), a="lamp_f", b="lamp_t"); put_("fb", s("lamp_f"), (3.540, .955, .965), s("arch_f"), a="lamp_f", b="arch_f")
    # bumper: painted blade, side slot, pocket, the painted band that runs down, in and up over the centre
    S["tongue"] = pair([s("lamp_l")] + TONGUE[1:], .013, 2); S["tongue"][0] = j["lamp_l"]; S["slot_o"] = bent([S["tongue"][-1], (3.696, .888, .740), (3.690, .890, .590), (3.722, .872, .566)], .010); S["slot_o"][0] = S["tongue"][-1]; S["slot_i"] = np.array([S["slot_o"][-1], land(np.array([(3.728, .870, .700)]))[0], land(np.array([POCKET[0]]))[0]])
    S["pocket"] = q = bent(POCKET, .018); q[0] = S["slot_i"][-1]; mid0("pocket"); S["horn"] = q = bent([s("bump_f")] + HORN[1:], .012); q[0] = j["bump_f"]; mid0("horn"); S["foot"] = k = int(np.argmin(np.linalg.norm(q - land(np.array([HORN[4]]))[0], axis=1)))
    S["chin"] = q = bent([S["horn"][k], (3.850, .575, .345), (3.893, .40, .336), (3.905, 0, .334)], .02); q[0] = S["horn"][k]; mid0("chin")
    S["skid_h"] = q = bent([(4.032, 0, .524), (4.025, .285, .524), (3.985, .275, .470), (3.957, .330, .418), (3.942, .495, .418), (3.872, .515, .352), (3.906, 0, .342)], .010); mid0("skid_h"); mid0("skid_h", 0); S["skid"] = whole(q)
    # tail: lamp, liftgate, bumper
    put_("dp", s("dpt"), (-.895, .700, 1.660), (-.985, .722, 1.520), s("tl_t"), a="dpt", b="tl_t"); put_("qg_t", s("dpt"), (-.60, .706, 1.793), (-.30, .712, 1.797), s("qgt"), a="dpt", b="qgt"); S["qg_f"] = q = bent([s("qgt"), (-.270, .872, 1.402), s("tl_u")], .07); q[0], q[-1] = j["qgt"], j["tl_u"]
    put_("tl_h", s("tl_t"), s("tl_u"), a="tl_t", b="tl_u", f=flat); S["tl_o"] = q = bent([s("tl_u"), (-.822, .888, 1.288), (-.872, .896, 1.100), s("tl_q")], .020); q[0], q[-1] = j["tl_u"], j["tl_q"]; S["tl_d"] = q = bent([s("tl_q"), (-.945, .866, .990), s("tl_b")], .015); q[0], q[-1] = j["tl_q"], j["tl_b"]; put_("tl_v", s("tl_t"), (-1.078, .735, 1.250), (-1.086, .738, 1.110), s("tl_b"), a="tl_t", b="tl_b")
    put_("lid_t", (-1.160, 0, 1.394), (-1.150, .30, 1.394), (-1.118, .55, 1.394), s("tl_t"), b="tl_t"); mid0("lid_t", 0); S["lid_d"] = q = bent([s("tl_b"), (-1.104, .728, .905), (-1.140, .700, .806), (-1.180, .55, .803), (-1.210, 0, .803)], .03); q[0] = j["tl_b"]; mid0("lid_d")
    S["q"] = q = bent([s("tl_q"), (-.868, .905, .930), (-.800, .922, .913), (-.560, .960, .898), s("arch_r")], .03); q[0], q[-1] = j["tl_q"], j["arch_r"]
    S["trim"] = q = bent([s("trim_r"), (-.813, .920, .553), (-1.072, .847, .578), (-1.140, .808, .645), (-1.238, .627, .651), (-1.285, .30, .649), (-1.302, 0, .648)], .02); q[0] = j["trim_r"]; mid0("trim"); S["val"] = q = bent([s("val_r"), (-.756, .886, .397), (-1.026, .810, .427), (-1.130, .62, .430), (-1.185, 0, .418)], .04); q[0] = j["val_r"]; mid0("val")
    S["tray"] = q = bent([(-1.178, 0, 1.150), (-1.160, .290, 1.150), (-1.175, .385, .962), (-1.205, 0, .962)], .025); mid0("tray"); mid0("tray", 0)
    # side panes, handle cups
    S["pane_f"] = bent([(2.285, .848, 1.330), (2.255, .797, 1.480), (2.180, .77, 1.578), (2.060, .74, 1.672), (1.901, .708, 1.752), (1.740, .702, 1.784), (1.458, .703, 1.802), (1.468, .890, 1.338)], .015, True, far=.14)[:-1]
    S["pane_r"] = bent([(1.248, .702, 1.810), (.660, .701, 1.814), (.636, .891, 1.362), (1.222, .891, 1.348)], .012, True, far=.16)[:-1]; S["pane_v"] = bent([(.602, .701, 1.814), (.540, .703, 1.812), (.376, .882, 1.392), (.578, .891, 1.365)], .012, True, far=.16)[:-1]
    for k, x0, z0 in (("cup_f", 1.590, 1.160), ("cup_r", .545, 1.183)): S[k] = land(oval(from_side(x0, z0), np.array([1.0, 0, 0]), np.array([0, 0, 1.0]), .070, .047, 14))
    # roof
    put_("ditch", s("top_f"), (1.72, .625, 1.855), (1.30, .620, 1.874), (.70, .620, 1.876), (0, .620, 1.870), (-.40, .620, 1.862), s("top_r"), a="top_f", b="top_r"); put_("ws_t", (2.105, 0, 1.812), (2.092, .25, 1.810), (2.052, .48, 1.805), s("top_f"), b="top_f"); mid0("ws_t", 0); put_("rg_t", (-.800, 0, 1.868), (-.792, .30, 1.862), (-.765, .52, 1.855), s("top_r"), b="top_r"); mid0("rg_t", 0); put_("rr", s("top_r"), s("dpt"), a="top_r", b="dpt")
    put_("pillar_f", s("pill_f"), (2.450, .765, 1.480), (2.290, .730, 1.587), (2.130, .692, 1.700), s("top_f"), a="pill_f", b="top_f")
    return S


def raised(q, d): N = normal(q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(w[:, 2:]); return q + w * d


def flat_glass(p, e=1e-3): x, z = p[:, 0], p[:, 2]; w = GH(x, z); return unit_(np.stack([-(GH(x + e, z) - w) / e, w * 0 + 1, -(GH(x, z + e) - w) / e], 1))          # the side glass without the fillet at its foot


rv = lambda q: q[::-1]
def mid(a, b, n): t = np.linspace(0, 1, n + 2)[1:-1, None]; return np.asarray(a) * (1 - t) + np.asarray(b) * t
def middle(a, b, n, on=None): q = mid(a, b, n); q = land(q) if on is None else on(q); q[:, 1] = 0; return q                  # points up the centreline between two ends


def crease_line(x0, x1, dz, n=9): x = np.linspace(x0, x1, n); return from_side(x, CREASE(x) + dz)
def flare_line(k, a0, a1, d, n=12): cx, cz, r = ARCH[k]; a = np.radians(np.linspace(a0, a1, n)); q = r(np.degrees(a)) + d; return from_side(cx + q * np.cos(a), cz + q * np.sin(a))


def panels(S):
    sh = lambda x0, x1, n: [from_side(x, SHOULDER(x) + d) for x in [np.linspace(x0, x1, n)] for d in ((.010, -.028, -.068) if 1 < x0 < 2.5 else (.045, .010, -.028, -.068))]; out = []; add = lambda *a, **k: out.append(Panel(*a, **k)); SLOPE = Flat((0, -1, -.45)); pts = lambda x0, x1, z, n: from_side(np.linspace(x0, x1, n), np.linspace(*z, n) if np.ndim(z) else np.full(n, z)); low = lambda x0, x1, n: [crease_line(x0, x1, d, n) for d in (.018, -.004, -.028, -.075, -.135)]
    add("Door_Front", "Paint", run(S["door_f"], S["belt_0"], S["belt_1"], rv(S["door_b"]), rv(S["sill_1"])), SIDE_ON, (.16, .10), holes=[S["cup_f"]], lines=low(2.48, 1.42, 9) + sh(2.46, 1.42, 7), nrm=shell)
    add("Door_Rear", "Paint", run(S["door_b"], S["belt_2"], rv(S["door_r"]), rv(S["sill_2"])), SIDE_ON, (.16, .10), holes=[S["cup_r"]], lines=low(1.35, .56, 8) + [flare_line("r", 2, 55, d, 9) for d in (.030, .080, .130, .195)] + sh(1.32, .27, 7), nrm=shell)
    add("Frame_Front", "Paint", run(S["seam_f"], rv(S["post_t"]), rv(S["day_f"]), rv(S["belt_0"])), SLOPE, (.2, .2), turn=3); add("Frame_Rear", "Paint", run(S["seam_t"], rv(S["day_r"]), S["post_t"]), SLOPE, (.2, .2), turn=3)
    add("Quarter", "Paint", run(S["door_r"], rv(S["seam_d"]), rv(S["seam_t"]), rv(S["seam_f"]), S["post_f"], S["pillar_f"], S["ditch"], S["rr"], S["qg_t"], S["qg_f"], S["tl_o"], S["q"], S["arch_r"], rv(S["sill_3"])), SLOPE, (.15, .11), lines=[flare_line("r", 45, 128, d, 13) for d in (.030, .080, .130, .195)] + sh(.15, -.83, 9) + [from_side(x, SHOULDER(x) + .078) for x in [np.linspace(.15, -.62, 7)]], turn=1.6, least=.022)
    add("Fender", "Paint", run(S["door_f"], S["post_f"], S["cowl_s"], S["hood_s"], rv(S["lamp_e"]), S["fb"], rv(S["arch_f"]), S["sill_0"]), Flat((-.2, -1, -.55)), (.13, .10), lines=[flare_line("f", 52, 170, d, 17) for d in (.030, .080, .130, .195)] + sh(2.58, 3.40, 6), turn=1.6, least=.022)
    c = middle(S["hood_l"][-1], S["hood_b"][0], 9); nz = np.array([1.135, 1.185, 1.230, 1.268, 1.295]); c = np.concatenate([from_front(nz * 0, nz), c[c[:, 0] < 3.77]]); xx = np.linspace(2.86, 3.80, 9); add("Hood", "Paint", run(S["hood_s"], S["lamp_h"], S["hood_l"], c, S["hood_b"]), Flat((-.35, 0, -1), (0, 1, 0)), (.14, .11), centre=True, lines=[from_top(xx, BEV(xx) + d) for d in (-.016, .016)] + [from_top(xx[:-1], FOLD(xx[:-1]) + d) for d in (.002, .043)] + [np.array([from_front(v, z) for v in (.06, .22, .38, .50)]) for z in (1.135, 1.185)], turn=1.8)
    c = middle(S["rg_t"][0], S["ws_t"][0], 8); add("Roof", "Paint", run(S["ws_t"], S["ditch"], rv(S["rg_t"]), c), ABOVE, (.24, .16), centre=True, turn=2.2)
    c1, c2 = middle(S["lid_d"][-1], S["tray"][-1], 2), middle(S["tray"][0], S["lid_t"][0], 4); y_ = np.linspace(.06, .68, 7); add("Liftgate", "Paint", run(S["lid_t"], S["tl_v"], S["lid_d"], c1, rv(S["tray"]), c2), Flat((1, 0, 0)), (.16, .10), centre=True, lines=[from_rear(y_, np.full(7, z)) for z in (1.205, 1.185, 1.168)] + [from_rear(np.linspace(.42, .68, 4), np.full(4, z)) for z in (.985, .955)], turn=1.6)
    c = middle(S["trim"][-1], S["lid_d"][-1], 5); y_ = np.linspace(.05, .78, 8); add("Bumper_Rear", "Paint", run(S["lid_d"], c[::-1], rv(S["trim"]), S["arch_r2"], rv(S["q"]), S["tl_d"]), Round(0, -1), (.14, .08), centre=True, turn=1.7, lines=[flare_line("r", 140, 163, d, 4) for d in (.030, .080, .130, .195)] + [from_rear(y_, np.full(8, z)) for z in (.790, .774, .756, .735)])
    c = middle(S["val"][-1], S["trim"][-1], 2); add("Valance_Rear", "Trim", run(S["trim"], c[::-1], rv(S["val"]), S["arch_v"]), Round(0, -1), (.16, .10), centre=True, turn=4)
    add("Bumper_Front", "Paint", run(rv(S["lamp_o"]), S["tongue"], S["slot_o"], S["slot_i"], S["pocket"], rv(S["horn"]), rv(S["arch_f2"]), rv(S["fb"])), Round(2.7, 1), (.12, .08), centre=True, turn=1.35, lines=[flare_line("f", 6, 46, d, 7) for d in (.030, .080, .130, .195)])
    # black parts of the nose, set back in it
    k = S["foot"]; hl = S["horn"][k:]; c = middle(S["chin"][-1], S["horn"][-1], 2); add("Lower_Front", "Trim", run(hl, c[::-1], rv(S["chin"])), Round(2.7, 1), (.14, .08), centre=True, turn=3.5, sink=.014, gap=-.004)
    g = S["skid_h"]; add("Skid", "Skid", run(g, middle(g[-1], g[0], 2)), Round(2.7, 1), (.14, .08), centre=True, turn=4, sink=-.008, gap=0)
    c = middle(S["pocket"][-1], S["hood_l"][-1], 5); add("Mouth", "Dark", run(rv(S["lamp_u"]), rv(S["lamp_v"]), S["hood_l"], c[::-1], rv(S["pocket"]), rv(S["tongue"])), Round(2.7, 1), (.14, .08), centre=True, turn=3.5, sink=.050, gap=-.004)
    out.append(Panel("Lamp_Head", "Lens", run(S["lamp_h"], S["lamp_v"], S["lamp_u"], S["lamp_o"], S["lamp_e"]), Flat((-1, -.75, -.1)), (.10, .07), gap=.003, turn=3)); out.append(Panel("Lamp_Tail", "Lens", run(S["tl_h"], S["tl_o"], S["tl_d"], rv(S["tl_v"])), Flat((1, -.9, 0)), (.10, .09), gap=.003, turn=3))
    add("Window_Frame", "Black", run(S["belt_1"], S["belt_2"], rv(S["seam_d"]), rv(S["day_r"]), rv(S["day_f"])), SLOPE, (.2, .2), holes=[S["pane_f"], S["pane_r"], S["pane_v"]], sink=.004, gap=.004, turn=5, least=.02, nrm=flat_glass)
    for k, n in (("pane_f", "Glass_Front"), ("pane_r", "Glass_Rear"), ("pane_v", "Glass_Vent")): add(n, "Glass", S[k], SLOPE, (.2, .14), sink=.008, gap=-.004, turn=3, nrm=flat_glass)
    # rear quarter: glass, then the black pillar to the liftgate
    a, b = land(np.array([(-.712, .704, 1.790)]))[0], land(np.array([(-.905, .843, 1.399)]))[0]; i = int(np.argmin(np.linalg.norm(S["qg_t"] - a, axis=1))); cut = seam(a, (-.775, .75, 1.66), (-.84, .80, 1.53), b); qt = S["qg_t"]; nx = next(m for m in range(len(qt)) if qt[m][0] > a[0] + .02); S["cut"] = cut
    add("Glass_Quarter", "Glass", run(cut[:1], qt[nx:], S["qg_f"][:-1], cut[::-1]), SLOPE, (.2, .14), sink=.003, gap=.004, turn=2.5); add("Pillar_D", "Black", run(S["dp"], S["tl_h"], S["qg_f"][-1:], cut[::-1], qt[:1]), Flat((.7, -1, -.4)), (.14, .10), gap=.003, turn=2.2)
    wb = np.stack([np.interp(np.linspace(0, 1, 9), [0, 1], [2.83, 2.615]), np.linspace(0, 1, 9) * .782, np.zeros(9)], 1); wb[:, 0] = 2.83 - .215 * (wb[:, 1] / .782) ** 2; cabn = on_cab[1]; wb = on_cab[0](wb); wb[-1] = on_cab[0](S["pillar_f"][:1])[0]; R_ = on_cab[0](S["pillar_f"]); T_ = on_cab[0](S["ws_t"]); hitc = lambda q: on_cab[0](np.stack([-q[:, 1], q[:, 0], q[:, 0] * 0], 1)); ab = type("Top", (), {"uv": staticmethod(lambda p: np.stack([p[:, 1], -p[:, 0]], -1)), "hit": staticmethod(hitc)})
    c = on_cab[0](middle(wb[0], T_[0], 5, lambda q: q)); add("Windshield", "Glass", run(wb, R_, rv(T_), rv(c)), ab, (.20, .16), centre=True, sink=.005, gap=-.004, nrm=cabn, turn=1.8)
    gt = from_rear(np.array([0, .25, .48, .640]), np.array([1.775, 1.774, 1.770, 1.762])); gt[0, 1] = 0; dpz = S["dp"]; side_ = np.concatenate([gt[-1:], dpz[dpz[:, 2] < 1.735]]); c = middle(S["lid_t"][0], gt[0], 4, lambda q: from_rear(q[:, 1], q[:, 2])); add("Back_Glass", "Glass", run(gt, side_, rv(S["lid_t"]), c), Flat((1, 0, 0)), (.20, .12), centre=True, sink=.004, gap=.004, turn=2); S["glass_t"] = gt
    return out


# ---------------------------------------------------------------- scene
COL, MATS, FACTS, GEAR = None, {}, {}, False
TONE = {"Paint": (.27, .275, .28, .36), "Black": (.0040, .0040, .0045, .22), "Trim": (.0100, .0100, .0110, .48), "Glass": (.010, .012, .014, .05), "Lens": (1, 1, 1, .03), "Grille": (.014, .014, .015, .40), "Dark": (.004, .004, .004, .9), "Chrome": (.62, .63, .65, .12), "Bezel": (.030, .030, .033, .38),
        "Reflector": (.22, .225, .235, .18), "Clear": (.66, .68, .70, .14), "Housing": (.035, .036, .038, .30), "Optic": (.10, .11, .12, .04), "Red": (.12, .003, .005, .22), "TailRed": (.46, .006, .009, .16), "Amber": (.70, .17, .010, .25), "Plate": (.55, .56, .57, .5), "Steel": (.010, .010, .011, .22), "WheelCap": (.72, .73, .75, .12), "Pipe": (.20, .19, .185, .28), "Mirror": (.35, .37, .40, .05), "Tire": (.022, .022, .023, .82), "Skid": (.30, .305, .31, .36), "DRL": (.62, .64, .66, .18), "Smoke": (.020, .012, .013, .25), "Reverse": (.36, .345, .33, .22), "Lug": (.62, .63, .65, .16)}
METAL = ("Pipe", "Chrome", "Reflector", "Mirror", "Skid", "Lug")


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


GLYPH = {"R": [[(0, 0), (0, 1), (.5, 1), (.66, .88), (.66, .62), (.5, .5), (0, .5)], [(.36, .5), (.68, 0)]], "G": [[(.66, .82), (.48, 1), (.2, 1), (0, .8), (0, .2), (.2, 0), (.66, 0), (.66, .46), (.40, .46)]], "D": [[(0, 0), (0, 1), (.45, 1), (.7, .75), (.7, .25), (.45, 0), (0, 0)]], "A": [[(0, 0), (.36, 1), (.72, 0)], [(.16, .32), (.56, .32)]], "N": [[(0, 0), (0, 1), (.7, 0), (.7, 1)]], "T": [[(0, 1), (.76, 1)], [(.38, 1), (.38, 0)]], "O": [[(.2, 0), (0, .2), (0, .8), (.2, 1), (.5, 1), (.7, .8), (.7, .2), (.5, 0), (.2, 0)]],
         "M": [[(0, 0), (0, 1), (.42, .35), (.84, 1), (.84, 0)]], "E": [[(.62, 1), (0, 1), (0, 0), (.62, 0)], [(0, .52), (.52, .52)]], "I": [[(.31, 0), (.31, 1)]], "L": [[(0, 1), (0, 0), (.62, 0)]], "S": [[(.64, 1), (.1, 1), (0, .88), (0, .62), (.1, .5), (.54, .5), (.64, .38), (.64, .12), (.54, 0), (0, 0)]]}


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


def wiper(a, b, on, up, w0=.010, h0=.011, piv=.016):
    """Arm on a pivot with a blade under it, following the glass."""
    t = np.linspace(0, 1, 7); p = on[0](np.outer(1 - t, a) + np.outer(t, b)); N = on[1](p); d = unit_(np.gradient(p, axis=0)); s = np.cross(N, d); wd = np.interp(t, [0, .2, 1], [w0 * 1.3, w0, w0 * .45]); hg = np.interp(t, [0, .3, 1], [h0 * 1.6, h0 * 1.4, h0]); e1 = d[0]; c, s_, n_ = p[1:], s[1:], N[1:]
    return join2(loft([np.array([p[i] + s[i] * wd[i] * u + N[i] * (hg[i] * v + up) for u, v in ((-1, .35), (-.5, 1), (.5, 1), (1, .35))]) for i in range(7)], out=N[3], closed=False), loft([oval(p[0], e1, s[0], piv, piv, 10), oval(p[0] + N[0] * .020, e1, s[0], piv * .9, piv * .9, 10)], out=N[0], cap=True),
                 loft([c + s_ * .004 - n_ * .001, c + s_ * .003 + n_ * (up + .004), c - s_ * .003 + n_ * (up + .004), c - s_ * .004 - n_ * .001], closed=False, out=N[3]))



# ---------------------------------------------------------------- front
X = np.array([1.0, 0, 0]); Y = np.array([0, 1.0, 0]); up_ = np.array([0, 0, 1.0]); mir = lambda v: land(np.array(v, float))


def across(q): return np.concatenate([q[::-1] * (1, -1, 1), q[1:]])            # half line from the centre out, to the full line


def emblem(at, e1, e2, n, k=1.0, h=.005):
    """Our own Calder badge: a six-sided shield with an open C in it. Returns the bright part and the dark face."""
    f = lambda v, d: at + np.outer(v[:, 0], e1) + np.outer(v[:, 1], e2) + n * d; sh = np.array([(-.026, .020), (0, .025), (.026, .020), (.023, -.010), (0, -.029), (-.023, -.010)]) * k
    rim = loft([f(sh * 1.16, 0), f(sh * 1.13, h), f(sh, h), f(sh * .97, h * .4)], out=n); face = loft([f(sh * .98, h * .45), f(sh * .97, h * .45)], out=n, cap=True)
    a = np.radians(np.linspace(48, 312, 9)); C = [np.stack([np.cos(a) * r, np.sin(a) * r], 1) * k for r in (.0135, .0075)]; return join2(rim, loft([f(C[0], h * .4), f(C[0], h * .95), f(C[1], h * .95), f(C[1], h * .4)], closed=False, out=n)), face


def wall(q, d, c, mt="Paint", area="Front_Edge", ax=None):
    """Thickness of a panel at an opening: turned in by d, seen from the side where point c lies."""
    q = np.asarray(q); P = np.concatenate([q - normal(q) * .0008, q - (normal(q) if ax is None else ax) * d]); n = len(q); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put(area, mt, (P, [f if a @ (np.asarray(c) - P[f].mean(0)) > 0 else f[::-1] for f, a in zip(F, areas(P, F))]))


def jog_bars(poly, rows, phase, p=.150, amp=.0095, half=.0048, back=.020):
    """Grille of long bars that step up and down past each other, so the openings between them are six-sided."""
    y0 = np.array([0, .055, .070, .130]); dz = np.array([amp, amp, -amp, -amp]); V, F = [], []
    for r, z in enumerate(rows):
        s = phase if r % 2 else 0; yy = np.concatenate([y0 + p * i - s for i in range(-6, 7)]); zz = z + np.tile(dz, 13)
        for a, b, c, d in zip(yy, zz, yy[1:], zz[1:]):
            t = np.linspace(0, 1, 9); q = np.stack([a + (c - a) * t, b + (d - b) * t], 1); ok = inside(q, poly)
            if ok.sum() < 2: continue
            q = q[ok][[0, -1]]; A = from_front(q[:, 0], q[:, 1] + half); B = from_front(q[:, 0], q[:, 1] - half); k = len(V); V += [A[0] - X * (back + .010), A[1] - X * (back + .010), A[0] - X * .006, A[1] - X * .006, B[0] - X * .009, B[1] - X * .009, B[0] - X * (back + .010), B[1] - X * (back + .010)]
            for f, o in (((0, 2, 3, 1), (0, 0, 1)), ((2, 4, 5, 3), (1, 0, 0))): f = [k + v for v in f]; F.append(f if areas(np.array(V), [f])[0] @ np.array(o, float) > 0 else f[::-1])
    return np.array(V), F


def full(P): q = land(np.array(P, float)); q[0, 1] = 0; return across(q)


GR_LOW = [(4.05, 0, .697), (4.04, .30, .700), (3.993, .563, .712), (3.950, .645, .736), (3.907, .701, .777), (3.905, .693, .830)]          # lower edge of the main grille, from the centre out
SHELF = [(4.05, 0, .675), (4.03, .30, .676), (3.985, .585, .680), (3.90, .720, .700), (3.80, .828, .760), (3.775, .845, .812)]          # front edge of the black shelf over the pocket


def front(S, skins):
    o = run(S["lamp_h"], S["lamp_v"], S["lamp_u"], S["lamp_o"], S["lamp_e"]); w = np.array([1.0, .5, 0]); put("Front_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .003, .0035), inset(o, .006, .010)], out=w)); put("Front_Lamp", "Housing", loft([inset(o, .005, .008), inset(o, .010, .045), inset(o, .016, .060)], out=w, cap=True)); put("Front_Lamp", "Lens", skins["Lamp_Head"])
    a, b, c, d = (np.array(v) for v in ((3.668, .882, 1.118), (3.915, .606, 1.094), (3.930, .606, 1.034), (3.728, .864, 1.054)))
    def f(u, v): u = np.atleast_1d(np.asarray(u, float)); return land((np.outer(1 - u, a) + np.outer(u, b)) * (1 - v) + (np.outer(1 - u, d) + np.outer(u, c)) * v)
    g = lambda *p: np.concatenate([f(u, v) for u, v in p])
    for u0, u1 in ((.0, .30), (.34, .64), (.68, .98)):                                        # three reflector boxes, each with a projector block
        q = g((u0, .0), (u1, .0), (u1, .95), (u0, .95)); put("Front_Lamp", "Bezel", ribbon(inset(q, -.004), inset(q, .0015), .045, .011, .2, closed=True, out=w)); put("Front_Lamp", "Reflector", loft([inset(q, .001, .013), inset(q, .009, .040), inset(q, .013, .042)], out=w, cap=True))
        m = u1 - u0; q = g((u0 + m * .30, .30), (u0 + m * .80, .30), (u0 + m * .80, .88), (u0 + m * .30, .88)); put("Front_Lamp", "Bezel", loft([inset(q, -.003, .040), inset(q, -.002, .016), inset(q, .003, .015)], out=w)); put("Front_Lamp", "Optic", loft([inset(q, .002, .016), inset(q, .008, .011)], out=w, cap=True))
    q = mir([(3.590, .911, 1.128), (3.612, .909, 1.080), (3.655, .898, 1.026)]); r = mir([(3.612, .904, 1.126), (3.634, .902, 1.080), (3.676, .890, 1.034)]); put("Front_Signal", "Clear", ribbon(q, r, .030, .006, .2, out=w))          # upright light pipe at the outer end
    u = np.linspace(0, 1, 6); put("Front_Signal", "Clear", ribbon(f(u, 1.06), f(u, 1.18), .030, .008, .2, out=X))
    # C-shaped running light round the painted blade
    A, B = S["tongue"], pair(C_IN, .022, 2); put("Front_C", "Bezel", ribbon(A, B, .035, .0045, .10, out=X)); put("Front_C", "DRL", ribbon(land(A * .70 + B * .30), land(A * .26 + B * .74), .0065, .0005, .18, out=X))
    # bright double bar, badge
    sh = lambda P: full(P[::-1]); T1 = [(3.705, .880, 1.030), (3.812, .797, 1.024), (3.943, .600, 1.012), (4.010, .35, 1.010), (4.036, 0, 1.010)]; B1 = [(3.712, .876, 1.016), (3.815, .797, 1.004), (3.945, .600, .988), (4.012, .35, .985), (4.038, 0, .985)]
    T2 = [(3.921, .655, .953), (3.945, .605, .945), (4.015, .35, .944), (4.042, 0, .944)]; B2 = [(3.923, .653, .930), (3.946, .605, .912), (4.017, .35, .908), (4.044, 0, .908)]
    for t, v in ((T1, B1), (T2, B2)): put("Front_Bar", "Chrome", ribbon(sh(t), sh(v), .030, -.006, .22, out=X), 1)
    put("Front_Bar", "Black", ribbon(sh([(3.915, .655, .990)] + B1[2:]), sh(T2), .030, .008, .12, out=X), 1); put("Front_Bar", "Black", ribbon(mir([(3.735, .862, 1.012), (3.83, .78, 1.001), (3.932, .625, .989)]), mir([(3.805, .812, .998), (3.86, .75, .990), (3.918, .655, .960)]), .030, .010, .1, out=X))
    c = from_front(0, .958); n = normal(c[None])[0]; e2 = unit_(np.cross(n, Y)); a, b = emblem(c + n * .006, Y, e2 * np.sign(e2[2]), n, 1.75, .010); put("Front_Grille", "Chrome", a, 1); put("Front_Grille", "Black", b, 1)
    # grilles
    G = np.concatenate([full(GR_LOW), full([(4.05, 0, .918), (4.017, .35, .918), (3.93, .64, .918), (3.912, .676, .900)])[::-1]])[:, 1:]; put("Front_Grille", "Grille", jog_bars(G, (.884, .846, .808, .770, .732), .075), 1)
    put("Front_Grille", "Grille", jog_bars(np.array([(-.583, 1.012), (.583, 1.012), (.580, 1.100), (-.580, 1.100)]), (1.078, 1.038), .075), 1)
    k = mir(GR_LOW); s2 = mir(SHELF); k[0, 1] = s2[0, 1] = 0; N1, N2 = normal(k), normal(s2); R = [k - N1 * .040, k - N1 * .010, s2 - N2 * .0035, s2 - N2 * .006 - (0, 0, .006), s2 - N2 * .048 - (0, 0, .012)]; put("Front_Shelf", "Black", loft([across(r) for r in R], closed=False, out=X), 1)
    # thickness of the painted parts, side slot
    wall(S["tongue"], .05, (4.1, .60, .92)); wall(S["pocket"], .05, (4.05, .60, .76)); wall(S["horn"][S["foot"]:], .030, (4.0, .1, .45)); q = run(S["slot_o"], S["slot_i"]); wall(S["slot_o"], .03, (3.9, .85, .70)); wall(S["slot_i"], .03, (3.6, 1.0, .70)); N = normal(q); put("Front_Slot", "Dark", loft([q - N * .026, q * .999 + q.mean(0) * .001 - N * .028], out=(1, .8, 0), cap=True))
    # dark lower centre: skid plate, hook pockets
    g = S["skid"]; put("Front_Skid", "Skid", loft([inset(g, -.001, .015), inset(g, 0, -.008)], out=X), 1)
    for y in (0, .125, -.125): q = from_front(y + np.array([-.036, .036, .048, -.048]), np.array([.498, .498, .430, .430])); put("Front_Skid", "Bezel", loft([inset(q, -.001, -.0085), inset(q, .006, -.0086)], out=X, cap=True), 1)
    q = mir([(4.013, .495, .552), (4.032, .300, .552), (3.985, .330, .436), (3.948, .488, .436)]); put("Front_Hook", "Bezel", ribbon(inset(q, -.006), inset(q, .004), .016, .006, .2, closed=True, out=X)); put("Front_Hook", "Dark", loft([inset(q, 0, .0125), inset(q, .004, .0128)], out=X, cap=True))
    c = from_front(.405, .478); t = np.linspace(-1.9, 1.9, 8); R = [np.array([c + np.array([-.012 + (.030 + a_) * np.cos(v), (.052 + a_) * np.sin(v), b_]) for a_, b_ in ((.008, 0), (0, .008), (-.008, 0), (0, -.008))]) for v in t]; put("Front_Hook", "Bezel", loft(R, caps=True))
    yy = np.linspace(-.40, .40, 9)
    for z0 in (.605, .583): p = from_front(yy, yy * 0 + z0); put("Front_Hook", "Dark", ribbon(p + (0, 0, .006), p - (0, 0, .006), .016, .0115, .1, out=X), 1)
    # side marker on the arch lip
    a, b = (from_side(np.linspace(*x, 4), np.linspace(*z, 4)) for x, z in (((3.470, 3.552), (.834, .734)), ((3.512, 3.578), (.838, .748)))); put("Front_Marker", "Amber", ribbon(a, b, .001, -.006, .14, out=Y))


# ---------------------------------------------------------------- rear
def tube(R, c, ax):
    """Open pipe: the first rings face out, the last rings line the inside."""
    P, F = loft(R, out=ax); A = areas(P, F); n = len(R[0]); G = []
    for i, (f, a) in enumerate(zip(F, A)): m = P[f].mean(0) - c; m = m - ax * (m @ ax); w = a @ ax if i // n == 2 else a @ m * (1 if i // n < 2 else -1); G.append(f if w > 0 else f[::-1])
    return P, G


def rear(S, skins):
    w = np.array([-1.0, .8, 0]); o = run(S["tl_h"], S["tl_o"], S["tl_d"], rv(S["tl_v"])); put("Rear_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .003, .0035), inset(o, .006, .010)], out=w)); put("Rear_Lamp", "Smoke", loft([inset(o, .005, .008), inset(o, .010, .034)], out=w, cap=True)); put("Rear_Lamp", "Lens", skins["Lamp_Tail"])
    v = S["tl_v"][::-1]; h = S["tl_o"][::-1]
    def at(u, z): z = np.asarray(z, float); I, O = (np.stack([np.interp(z, l[:, 2], l[:, i]) for i in range(3)], -1) for l in (v, h)); return land(I * (1 - u) + O * u)
    def block(u0, u1, z1, z0, m, hi=.009, n=5, rib=0):
        z = np.linspace(z1, z0, n); d = np.array([hi, hi + .005] * n)[:n, None] if rib else hi; put("Rear_Lamp", m, ribbon(at(u0, z), at(u1, z), .033, d, .04 if rib else .10, out=w, mid=0 if rib else .0015))
    block(.04, .25, 1.382, .992, "TailRed", n=8); block(.27, .80, 1.246, 1.222, "TailRed", n=3); block(.27, .80, 1.206, 1.180, "TailRed", n=3); block(.05, .72, 1.220, 1.208, "Clear", .006, 2); block(.32, .52, 1.372, 1.262, "TailRed", .011, 4); block(.57, .76, 1.360, 1.262, "TailRed", .013, 4)
    block(.29, .33, 1.170, 1.000, "Reverse", .010, 5); block(.35, .78, 1.168, 1.004, "Reverse", .012, 9, 1); block(.85, .965, 1.130, 1.020, "Red", .010, 4)
    # strip across the gate, badge, name
    yy = np.linspace(0, 1, 8); tp, bt = across(from_rear(yy * .575, 1.346 - .004 * yy)), across(from_rear(yy * .622, 1.282 - .003 * yy)); put("Rear_Trim", "Paint", ribbon(tp, bt, .002, -.0130, .13, out=-X), 1); y = np.linspace(.105, .450, 6); put("Rear_Trim", "Black", ribbon(from_rear(y, 1.323 + y * 0), from_rear(y, 1.309 + y * 0), -.010, -.0136, .15, out=-X))
    c = from_rear(0, 1.315); n = normal(c[None])[0]; e2 = unit_(np.cross(n, -Y)); a, b = emblem(c + n * .012, -Y, e2 * np.sign(e2[2]), n, 1.25, .009); put("Rear_Trim", "Chrome", a, 1); put("Rear_Trim", "Black", b, 1); put("Rear_Trim", "Chrome", lettering("SENTINEL", .190, 1.222, .030, .0505, .0055, .20), 1)
    # plate in its tray
    g = whole(S["tray"][::-1]); fl = np.array([.016 if z > 1.05 else .005 for z in g[:, 2]])[:, None]; put("Rear_Plate", "Paint", loft([inset(g, -.0005, .0005), inset(g, .004, fl * .6), inset(g, .020, fl)], out=-X, cap=True), 1)
    c = from_rear(0, 1.056) + X * .002; n = unit_(np.array([-1, 0, .02])); e1, e2 = -Y, unit_(np.cross(n, -Y)); e2 = e2 * np.sign(e2[2]); q = lambda a_, b_, d: np.array([c + e1 * a_ * u + e2 * b_ * v_ + n * d for u, v_ in ((-1, -1), (1, -1), (1, 1), (-1, 1))]); put("Rear_Plate", "Black", loft([q(.168, .090, -.016), q(.166, .088, .006), q(.158, .081, .006)], out=n, cap=True), 1); put("Rear_Plate", "Plate", loft([q(.1525, .076, .005), q(.1525, .076, .008)], out=n, cap=True), 1)
    c = from_rear(0, 1.168); put("Rear_Plate", "Black", loft([oval(c + X * .01, Y, unit_(np.array([.3, 0, 1])), .052, .016, 10, 3), oval(c - X * .012, Y, up_, .046, .012, 10, 3)], out=-X, cap=True), 1)
    q = rounded(from_rear(np.array([-.155, .155, .145, -.145]), np.array([.912, .912, .834, .834])), .020, 4); put("Rear_Handle", "Paint", loft([inset(q, 0, .0005), inset(q, .003, -.007), inset(q, .009, -.007), inset(q, .013, -.001)], out=-X), 1); c = from_rear(0, .873); put("Rear_Handle", "Black", loft([oval(c - X * d, Y, up_, a_, b_, 20, 6) for a_, b_, d in ((.139, .0262, .0045), (.136, .023, .0042))], out=-X, cap=True), 1)
    # step pad, valance kit
    y = np.linspace(-.64, .64, 13); pad = lambda z: from_rear(y, y * 0 + z); R = [pad(z) - X * d + up_ * e for z, d, e in ((.826, 0, .001), (.812, .003, .004), (.790, .003, .004), (.772, .003, .004), (.764, .0005, 0))]; put("Rear_Pad", "Trim", loft(R, closed=False, out=(-.5, 0, 1)), 1)
    y = np.linspace(.485, .745, 6); put("Rear_Bumper", "Red", ribbon(from_rear(y, y * 0 + .620), from_rear(y, y * 0 + .588), .001, -.007, .12, out=-X))
    for z0 in (.614, .602, .590): p = from_rear(np.linspace(.350, .470, 3), np.full(3, z0)); put("Rear_Bumper", "Bezel", ribbon(p + (0, 0, .004), p - (0, 0, .003), .001, -.004, .2, out=-X))
    g = bent([(-1.30, 0, .632), (-1.29, .255, .630), (-1.28, .290, .580), (-1.25, .262, .500), (-1.25, 0, .497)], .02); g = whole(g); put("Rear_Bumper", "Trim", loft([inset(g, -.001, .002), inset(g, .002, -.007), inset(g, .010, -.0085)], out=-X, cap=True), 1)
    # one tailpipe, passenger side, under the bumper
    c = np.array([-1.085, -.640, .375]); ax = unit_(np.array([-1.0, 0, -.10])); e1, e2 = Y, unit_(np.cross(ax, Y)); rg = lambda r, d: oval(c + ax * d, e1, e2, r, r, 18); put("Rear_Exhaust", "Pipe", tube([rg(.0400, -.34), rg(.0430, -.004), rg(.0425, .001), rg(.0385, .001), rg(.0370, -.005), rg(.0360, -.060)], c, ax), 1); put("Rear_Exhaust", "Dark", loft([rg(.0365, -.055), rg(.030, -.058)], out=ax, cap=True), 1)
    spoiler(S)


def spoiler(S):
    """Roof spoiler over the back glass, its ends drawn forward and down to the side pillars."""
    y = np.array([0, .16, .32, .46, .555, .610, .645, .664]); k = y / .664; e = np.clip((y - .555) / .109, 0, 1); rx = np.interp(y, S["rg_t"][:, 1], S["rg_t"][:, 0]); r = from_top(rx + .004, y); r[:, 2] += .001; tip = np.stack([-1.035 + .030 * k ** 2 + .155 * e ** 1.6, y, 1.847 - .012 * k ** 2 - .040 * e ** 1.5], 1)
    tp = r * .45 + tip * .55; tp[:, 2] += .007; nt = r * .12 + tip * .88; nt[:, 2] += .0045; lo = tip + (.004, 0, -.020); un = from_rear(y, np.interp(y, [0, .664], [1.790, 1.778])); um = lo * .55 + un * .45; um[:, 2] += .004; R = [r, tp, nt, tip, lo, um, un + X * .01]; H = [across(v) for v in R]; m = len(H[0]); P = np.concatenate(H); F = [[i * m + j, i * m + j + 1, (i + 1) * m + j + 1, (i + 1) * m + j] for i in range(6) for j in range(m - 1)]
    D = ((0, 0, 1), (0, 0, 1), (-.3, 0, 1), (-1, 0, 0), (0, 0, -1), (0, 0, -1)); put("Spoiler", "Paint", (P, [f if a @ np.array(D[i // (m - 1)], float) > 0 else f[::-1] for i, (f, a) in enumerate(zip(F, areas(P, F)))]), 1)
    s = np.array([v[-1] for v in R]); f = list(range(len(s))); put("Spoiler", "Paint", (s, [f if areas(s, [f])[0][1] > 0 else f[::-1]]))
    yy = np.linspace(-.17, .17, 7); q = np.stack([-1.035 + .030 * (yy / .664) ** 2 + .0005, yy, 1.836 + yy * 0], 1); put("Spoiler", "Red", loft([q + (.002, 0, .002), q + (-.003, 0, .001), q + (-.001, 0, -.011), q + (.006, 0, -.012)], closed=False, out=-X), 1)


# ---------------------------------------------------------------- glass edges, trim, mirrors, handles, rails, wipers
def toward(q, c, d, on=None):
    """Line moved by d along the surface to the side where point c lies."""
    on = on or on_body; N = on[1](q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(((c - q) * w).sum(1, keepdims=True)); return on[0](q + w * d)


def greenhouse(S):
    for k in ("pane_f", "pane_r", "pane_v"): o = S[k]; put("Glass_Seal", "Black", loft([inset(o, -.005, .0030), inset(o, .006, .0092)], out=Y))
    q = S["post"]; put("Glass_Seal", "Dark", ribbon(q + X * .0025, q - X * .0025, .004, .0012, .2, out=Y))
    q = np.concatenate([S["belt_1"], S["belt_2"][1:]]); put("Belt_Trim", "Black", ribbon(raised(q, .0135), raised(q, .0010), .004, -.0045, .25, out=Y))
    q = mir([(2.375, .88, 1.306), (2.235, .89, 1.310), (2.235, .83, 1.440), (2.318, .83, 1.425)]); put("Mirrors", "Black", loft([inset(q, 0, .003), inset(q, .002, -.004), inset(q, .006, -.006)], out=Y, cap=True))          # sail
    a = np.concatenate([S["ws_t"], rv(S["pillar_f"])[1:]]); put("Glass_Seal", "Black", ribbon(across(a), toward(across(a), np.array([2.3, 0, 1.6]), .022, on_cab), .006, .0015, .2, out=(1, 0, 1), on=on_cab), 1)
    yy = np.linspace(-1, 1, 17); hb = S["hood_b"]; hx, hz = (np.interp(np.abs(yy) * .77, hb[:, 1], hb[:, i]) for i in (0, 2)); A = np.stack([hx + .015, yy * .77, hz - .020], 1); B = on_cab[0](np.stack([2.825 - .215 * np.abs(yy) ** 2, yy * .775, yy], 1)) + (0, 0, .003); B = np.where(B[:, :1] > A[:, :1] - .02, A - (.02, 0, 0), B); put("Cowl", "Trim", loft([A, A * .5 + B * .5 + (0, 0, -.003), B], closed=False, out=(0, 0, 1)), 1)
    # roof rails: a foot at both ends, a long bar clear of the roof between them
    t = np.array([0, .035, .10, .25, .5, .75, .90, .965, 1]); x = 1.52 - 2.26 * t; p = from_top(x, np.full(9, .625)); lift = np.array([.002, .014, .027, .033, .035, .033, .026, .013, .002]); hw = np.array([.010, .016, .017, .016, .016, .016, .017, .016, .010]); prof = ((-1, -.6), (-1, .3), (-.45, 1), (.45, 1), (1, .3), (1, -.6)); put("Roof_Rails", "Black", loft([np.array([q + (0, a * w_, l + b * .0115) for a, b in prof]) for q, l, w_ in zip(p, lift, hw)], caps=True))
    for a_, b_, ha, hb_ in ((p[0], p[2], .002, .022), (p[6], p[8], .022, .002)): R = [np.array([q + (0, -.012, h_), q + (0, .012, h_), q + (0, .013, -.006), q + (0, -.013, -.006)]) for q, h_ in ((a_, ha), ((a_ + b_) / 2, (ha + hb_) / 2), (b_, hb_))]; put("Roof_Rails", "Black", loft(R, caps=True))
    put("Roof_Rails", "Trim", loft([dense(S["ditch"], .002, 12, .5) + Y * d - (0, 0, .0012) for d in (.007, -.007)], closed=False, out=(0, 0, 1)))
    # door handles: scooped cup, square-cut bar
    sq = lambda c_: np.sign(c_) * np.abs(c_) ** .6; t = np.array([-1, -.95, -.72, .72, .95, 1]); a = np.arange(8) * np.pi / 4 + np.pi / 8
    for x0, z0, k in ((1.600, 1.163, S["cup_f"]), (.555, 1.186, S["cup_r"])):
        put("Handles", "Paint", loft([inset(k, -.0015, .0005), inset(k, .010, .012), inset(k, .028, .021)], out=Y, cap=True)); x = x0 + .135 * t; q = from_side(x, z0 + x * 0); N = normal(q); u = unit_(np.cross(unit_(np.gradient(q, axis=0)), N)); u = u * np.sign(u[:, 2:]); h = -.006 + .036 * (1 - np.abs(t) ** 7); hw = .0205 * (1 - .32 * np.abs(t) ** 8)
        put("Handles", "Paint", loft([q[i] + N[i] * h[i] + np.outer(sq(np.sin(a)) * hw[i], u[i]) + np.outer(sq(np.cos(a)) * .0080, N[i]) for i in range(6)], caps=True))
    # mirrors: tall painted cap over a black base
    c = np.array([2.300, 1.090, 1.405])
    def sec(dx, k): q = oval(c + (0, -.008 * (1 - k), -.004 * (1 - k)), Y, up_, .107 * k, .090 * k, 20, 3.6, np.pi / 20); q[:, 2] += .14 * (q[:, 1] - c[1]) * (q[:, 2] > c[2]); q[:, 2] += .038 * (1 - k); q[:, 0] += dx - .34 * (q[:, 1] - c[1]) - .10 * (q[:, 2] - c[2]); return q
    P, F = loft([sec(*v) for v in ((.098, .30), (.092, .56), (.074, .79), (.042, .94), (-.006, 1.0), (-.050, .985), (-.062, .93), (-.055, .88))]); low = lambda f: np.mean([11 <= i % 20 <= 18 or 11 <= (i - 1) % 20 <= 18 for i in f]) > .9
    put("Mirrors", "Paint", (P, [f for f in F if not low(f)])); put("Mirrors", "Black", (P, [f for f in F if low(f)])); put("Mirrors", "Paint", loft([sec(.098, .30), sec(.100, .06)], out=X, cap=True)); put("Mirrors", "Mirror", loft([sec(-.0555, .885), sec(-.0555, .5)], out=-X, cap=True))
    e = lambda q, a, b: oval(np.array(q), X, up_, a, b, 8, 3); put("Mirrors", "Black", loft([e((2.335, .880, 1.318), .060, .020), e((2.330, .945, 1.318), .055, .018), e((2.318, .995, 1.322), .050, .022), e((2.312, 1.040, 1.338), .046, .026)], caps=True))
    put("Wipers", "Black", wiper((2.765, -.600, 0), (2.755, .06, 0), on_cab, .006), 1); put("Wipers", "Black", wiper((2.800, .080, 0), (2.665, .640, 0), on_cab, .006), 1)
    p = from_top(np.linspace(1.90, 1.70, 6), np.zeros(6)); cr = ((-1, 0), (-.62, .45), (-.16, .95), (.16, .95), (.62, .45), (1, 0)); R = [np.array([q + (0, w_ * u, h_ * v - .003) for u, v in cr]) for q, h_, w_ in zip(p, (.004, .016, .030, .044, .054, .050), (.012, .034, .042, .040, .034, .026))]; put("Roof_Fin", "Black", loft(R, closed=False, out=(0, 0, 1)), 1); f = list(range(6)); put("Roof_Fin", "Black", (R[-1], [f if areas(R[-1], [f])[0] @ X < 0 else f[::-1]]), 1)
    q = rounded(from_side(np.array([-.495, -.620, -.745, -.742, -.740, -.620, -.500, -.498]), np.array([1.155, 1.155, 1.155, 1.055, .955, .957, .960, 1.058])), .040, 2); put("Fuel_Door", "Dark", ribbon(q, inset(q, .0035), .001, -.0012, .2, closed=True, out=Y))


# ---------------------------------------------------------------- sill, shut lines, what is behind them
def rocker(S):
    """Black sill under the doors, turned in underneath, and the flat side step."""
    up = np.concatenate([S["sill_0"], S["sill_1"][1:], S["sill_2"][1:], S["sill_3"][1:]]); up = np.concatenate([dense(up, .0015, 20, .30)]); x = up[:, 0]; lo = np.interp(x, [.5, 2.6], [.372, .342]); R = [up - normal(up) * .014, up - normal(up) * .004 - (0, 0, .003)] + [from_side(x, up[:, 2] * (1 - t) + lo * t) - (0, d, 0) for t, d in ((.15, .003), (.8, .006), (1, .016))]; b = R[-1].copy(); b[:, 1] -= .12; b[:, 2] -= .02; R.append(b); put("Sill", "Trim", loft(R, closed=False, out=Y))
    for i, s in ((0, 1), (-1, -1)): q = [r[i] for r in R]; P = np.array(q + [np.array([q[0][0], .70, q[0][2]])]); f = list(range(len(P))); put("Sill", "Trim", (P, [f if areas(P, [f])[0] @ X * s > 0 else f[::-1]]))
    t = np.array([0, .02, .06, .94, .98, 1]); x = .64 + 1.80 * t; z = np.interp(t, [0, 1], [.340, .328]); o = np.array([.90, .985, 1.022, 1.022, .985, .90]); put("Step", "Trim", loft([np.array([(a, .85, b + .012), (a, c - .010, b + .012), (a, c, b + .002), (a, c - .004, b - .022), (a, c - .030, b - .030), (a, .85, b - .030)]) for a, b, c in zip(x, z, o)], caps=True)); xx = np.linspace(.78, 2.30, 5); q = np.stack([xx, np.full(5, 1.004), np.interp(xx, [.64, 2.44], [.3535, .3415])], 1)
    for d in (0, .022, .044, .066): put("Step", "Bezel", loft([q - (0, d, 0), q - (0, d + .004, -.003), q - (0, d + .010, -.003), q - (0, d + .014, 0)], closed=False, out=up_))


def channel(q, w=.010, d=.0065):
    """Dark strip under a shut line."""
    q = dense(q, .0025, 22, .35); N = normal(q); t = unit_(np.gradient(q, axis=0)); o = unit_(np.cross(N, t)); put("Seam", "Dark", loft([q + o * w - N * d, q - o * w - N * d], closed=False, out=N[len(q) // 2]))


def edges(S):
    for k in ("door_f", "door_b", "door_r", "seam_f", "seam_t", "seam_d", "hood_s", "lamp_h", "hood_l", "q", "fb", "lid_d", "lid_t", "tl_v", "rr", "trim", "dp", "qg_t", "qg_f", "cut", "post_t", "belt_0"): channel(S[k])
    for hub, lip, whole_ in ((np.array([WB, 0, .41]), ((S["arch_f"], "Paint"), (S["arch_f2"], "Paint")), run(S["arch_f"], S["arch_f2"])), (np.array([0, 0, .41]), ((S["arch_r"], "Paint"), (S["arch_r2"], "Paint"), (S["arch_v"], "Trim")), run(S["arch_v"], S["arch_r2"], S["arch_r"]))):          # arch lips, turned in, and the well behind them
        for q, m in lip: wall(q, .032, hub + (0, q[:, 1].mean(), 0), m, "Arch", Y)
        q = whole_; q = dense(q, .004, 60, .3); n = len(q); ring = lambda y, k: (q - hub) * (k, 0, k) + hub * (1, 0, 1) + np.array([0, 1.0, 0]) * (np.zeros((n, 1)) + y); R = [ring(q[:, 1:2] - .028, 1.0), ring(.93, 1.05), ring(.52, 1.05)]; P = np.concatenate(R); F = [[i + n * a, i + 1 + n * a, n * a + n + i + 1, n * a + n + i] for a in (0, 1) for i in range(n - 1)]; A = areas(P, F)
        put("Well", "Dark", (P, [f if a_ @ (np.array([0, 1.0, 0]) if i < n - 1 else (hub - P[f].mean(0)) * (1, 0, 1)) > 0 else f[::-1] for i, (f, a_) in enumerate(zip(F, A))])); f = list(range(2 * n, 3 * n)); put("Well", "Dark", (P, [f if areas(P, [f])[0][1] > 0 else f[::-1]]))
    flap = lambda q, k, d, m: put("Under", m, loft([q, q * (1, k, 1) + d], closed=False, out=(0, 0, -1)))
    flap(S["chin"], .97, (-.10, 0, .012), "Trim"); flap(S["val"], .97, (.12, 0, .004), "Trim"); flap(S["horn"][:S["foot"] + 1], .985, (-.010, 0, .002), "Paint")
    P = [(3.74, .44, .365), (3.45, .56, .335), (2.55, .62, .315), (.45, .62, .330), (-.50, .60, .385), (-1.06, .62, .425)]; P = np.array(P + [(x, -y, z) for x, y, z in P[::-1]]); n = len(P) // 2; F = [[i, i + 1, 2 * n - 2 - i, 2 * n - 1 - i] for i in range(n - 1)]; put("Under", "Dark", (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, areas(P, F))]), 1)
    for a, b in (((2.75, -.50, .42), (3.72, .50, 1.05)), ((-1.10, -.52, .43), (-.50, .52, 1.30))): x, y, z = zip(a, b); put("Core", "Dark", (np.array([(x[i & 1], y[i >> 1 & 1], z[i >> 2 & 1]) for i in range(8)]), [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]), 1)


# ---------------------------------------------------------------- wheels
SEG, WRAP = 56, 4
TREAD = [(.094, .2300), (.1100, .2420), (.1180, .2720), (.1190, .3020), (.1145, .3340), (.1030, .3525), (.060, .3622), (-.060, .3622), (-.1030, .3525), (-.1170, .310), (-.094, .2300)]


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
    y, r = np.array(TREAD).T; s = np.r_[0, np.cumsum(np.hypot(np.diff(y), np.diff(r)))]; v = s / s[-1]; L = s[-1]; vr = (np.arange(S) + .5) / S; Y = np.interp(vr, v, y)[:, None]; R_ = np.interp(vr, v, r)[:, None]; aY = np.abs(Y); u = ((np.arange(S) + .5) / S)[None]; n = SEG // WRAP // 2; sm = T.smooth; arc = 2 * np.pi * .3615 / WRAP; H = np.zeros((S, S))
    zig = .0025 * np.abs(((u * 18) % 1) * 2 - 1) - .00125; gr = np.zeros((S, S))
    for c, w in ((.024, .0045), (.062, .0045)): gr = np.maximum(gr, 1 - sm(np.abs(aY - c + zig), w * .75, w * 1.15))
    slit = lambda per, sl, a, b, at=0.0: 1 - sm(np.abs(((u * per + at + sl * Y / .03) % 1) - .5) / per * arc, a, b)                   # cuts across the tread, per of them in one wrap
    top_ = aY < .098; a = slit(18, .35, .0010, .0022) * (aY > .030) * (aY < .063); b = slit(18, -.35, .0008, .0018) * (aY < .022); sh = slit(n * 3, .12, .0014, .0030, .75) * (aY > .074) * (R_ > .338); fine = slit(n * 3, .12, .0005, .0012, .25) * (aY > .076) * (aY < .112) * (R_ > .343)
    H -= 5.0 * gr + 1.6 * a + 1.2 * b + 3.2 * sh + .9 * fine; side_ = (R_ < .330) * np.ones((1, S)); rib = lambda p, q, h: h * sm(R_, p - .0007, p + .0007) * (1 - sm(R_, q - .0007, q + .0007)) * side_; H += rib(.2440, .2480, .9) + rib(.2515, .2530, .6) + rib(.3110, .3122, .5) + rib(.3160, .3172, .5) + (((u * 160) % 1) < .5) * rib(.3200, .3250, .4)
    def text(t, h, x, rr): q = T.subdivide(T.text_segs(t, h, x, rr, bold=0.0, tracking=.06)[0], .001); return T.fill(np.stack([q[..., 0] / (.283 * 2 * np.pi / WRAP) * S, np.interp(q[..., 1], r[:5], v[:5]) * S], -1), S, S, 2)
    tx = np.maximum(text("HALVORA PURSUIT", .0170, .030, .2810), text("P275/55R20 111V  M+S", .0085, .055, .2620)); H += .9 * T.blur(tx, .8) + T.fnoise(S, S, 1.0, 3) * .05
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
    """Police steel wheel: bead flange, barrel, dished disc with five rounded openings, black cap with six bright lug nuts round it."""
    n = 5; V, F = [], []; half = np.radians(28); U = np.array([0, 1.0, 0]); e = (np.array([1.0, 0, 0]), np.array([0, 0, 1.0]))
    def H(r, t):
        s = .5 + .5 * np.cos(n * (t - np.pi / n)); return np.interp(r, [.05, .076, .092, .115, .145, .175, .200, .213, .222], [.056, .056, .060, .072, .081, .086, .084, .074, .064]) + np.interp(r, [.088, .115, .180, .206], [0, 1, 1, 0]) * (.004 * s ** 1.5 - .006 * (1 - s))
    P3 = lambda t, r, dy=0.0: np.stack([r * np.cos(t), H(r, t) + dy, r * np.sin(t)], -1)
    def grid(t, r): k = len(V); T_, R_ = np.meshgrid(t, r); V.extend(P3(T_.ravel(), R_.ravel()).tolist()); m = len(t); F.extend([[k + a * m + b, k + a * m + b + 1, k + (a + 1) * m + b + 1, k + (a + 1) * m + b] for a in range(len(r) - 1) for b in range(m - 1)])
    ts, rs = np.linspace(-1, 1, 5) * half, np.array([.090, .118, .148, .178, .204])
    for q in range(n):
        c = q * 2 * np.pi / n; sp = np.linspace(c + half, c + 2 * np.pi / n - half, 3); st = np.r_[c + ts, sp[1:]]; grid(st, np.array([.074, .090])); grid(st, np.array([.204, .214, .222])); grid(sp, rs)
        B = np.array([(t, rs[0]) for t in ts[:-1]] + [(ts[-1], r) for r in rs[:-1]] + [(t, rs[-1]) for t in ts[:0:-1]] + [(ts[0], r) for r in rs[:0:-1]]); a = np.arctan2((B[:, 1] - .148) / .049, B[:, 0] / (half * .80)); rr = (np.abs(np.cos(a)) ** 2.6 + np.abs(np.sin(a)) ** 2.6) ** (-1 / 2.6); ro = .049 * rr * np.sin(a); to = half * .80 * rr * np.cos(a) * (1 + 3.2 * ro); k = len(V); m = len(B)
        for t, r, dy in ((B[:, 0], B[:, 1], 0), (to * 1.10, .148 + ro * 1.10, .0012), (to * .97, .148 + ro * .97, -.028)): V.extend(P3(c + t, r, dy).tolist())
        F.extend([[k + a_ * m + b, k + a_ * m + (b + 1) % m, k + (a_ + 1) * m + (b + 1) % m, k + (a_ + 1) * m + b] for a_ in range(2) for b in range(m)])
    P = np.array(V); disc = weld(P, [f if a[1] >= 0 else f[::-1] for f, a in zip(F, areas(P, F))])
    fp, ff = lathe([(.0945, .2290), (.1030, .2385), (.1075, .2360), (.1030, .2275), (.0630, .2205)], 36); ar = areas(fp, ff); rad = unit_(np.array([fp[f].mean(0) for f in ff]) * (1, 0, 1)); ok = np.array([a @ (U + r if i < 36 else U - r) for i, (a, r) in enumerate(zip(ar, rad))]); flange = (fp, [f if o > 0 else f[::-1] for f, o in zip(ff, ok)])
    o_ = lambda y, r, m=16: oval((0, y, 0), *e, r, r, m); cap_ = [loft([o_(.050, .0960), o_(.060, .0945), o_(.0640, .0900), o_(.0640, .0610), o_(.0820, .0580), o_(.0865, .0480)], out=U, cap=True)]; lug = []
    for i in range(6): a = 2 * np.pi * (i + .5) / 6; c = np.array([math.cos(a) * .0755, 0, math.sin(a) * .0755]); lug.append(loft([oval(c + U * y, *e, r, r, 6) for y, r in ((.060, .0120), (.0840, .0105))], out=U, cap=True))
    rotor = loft([o_(.010, .205), o_(.016, .08)], out=U); back = loft([o_(-.094, .236, 24), o_(-.060, .200, 24)], out=-U, cap=True)
    P, f = lathe([(.068, .2215), (-.095, .2215)], 20); f = [g if a @ (P[g].mean(0) * (1, 0, 1)) < 0 else g[::-1] for g, a in zip(f, areas(P, f))]; return {"Steel": [disc, flange] + cap_, "Lug": lug, "Dark": [rotor, back, (P, f)]}


def wheels():
    """Both were drawn for an 18 inch wheel and are stretched to 20 x 9 and 275/55 here."""
    V, F, U = tire(); V = np.asarray(V, float); d = np.hypot(V[:, 0], V[:, 2]); k = (.2545 + (d - .2300) * (TIRE_R - .2545) / .1322) / d; V = V * np.stack([k, np.full(len(k), 1.135), k], 1); nm, co = tire_maps(); mapped(mat("Tire"), image("Sentinel_Tire_Normal", nm), image("Sentinel_Tire_Color", co, True)); Wt = {}
    for k, gs in steel().items(): P, f = join2(*gs); o = obj("Wheel_" + k, P * (1.107, 1.135, 1.107), f, None, k); o.data.set_sharp_from_angle(angle=math.radians(40)); Wt["Wheel_" + k] = o.data; bpy.data.objects.remove(o)
    k = 6 * SEG; fl = areas(V, F[k:k + 1])[0] @ (V[F[k][0]] * (1, 0, 1)) < 0; o = obj("Tire", V, [f[::-1] for f in F] if fl else F, None, "Tire"); me = o.data; uv = me.uv_layers.new(name="UV"); uv.data.foreach_set("uv", np.array([c for q in U for c in (q[::-1] if fl else q)], np.float32).ravel()); Wt["Tire"] = me; bpy.data.objects.remove(o)
    for nm, x, t in (("F", WB, TRACK_F / 2), ("R", 0, TRACK_R / 2)):
        for sd, s in (("L", 1), ("R", -1)):                                  # the right side is turned half round, not mirrored, so lettering reads
            for k, me in Wt.items(): o = bpy.data.objects.new(k + "_" + nm + sd, me); COL.objects.link(o); o.location = (x, s * t, TIRE_R); o.rotation_euler = (0, math.radians(18 if nm == "F" else 47), 0 if s > 0 else math.pi)


# ---------------------------------------------------------------- build
PARTS = []


def build(save=None):
    global COL
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear(); GEO.clear(); FACTS.clear(); COL = bpy.data.collections.new("CalderSentinel"); bpy.context.scene.collection.children.link(COL); S = lines(); skins = {}; PARTS[:] = panels(S)
    for p in PARTS:
        if p.name.startswith("Lamp"): skins[p.name] = (p.P, p.F); continue
        P, F, N = p.whole(); (obj if p.centre else both)(p.name, P, F, N, p.mat)
    front(S, skins); rear(S, skins); greenhouse(S); rocker(S); edges(S)
    for (a, m), (P, F) in GEO.items(): P, F = weld(P, F); o = obj(a + "_" + m, P, F, None, m); o.data.set_sharp_from_angle(angle=math.radians(30 if m == "Dark" else 42))
    wheels()
    for o in COL.objects: FACTS[o.name] = sum(len(f.vertices) - 2 for f in o.data.polygons)
    if save: bpy.ops.wm.save_as_mainfile(filepath=save, compress=True)
    return S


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


ORTHO = {"ortho_side": ((1.38, 14, .97), (0, -1, 0), 5.9, (2000, 800)), "ortho_front": ((16, 0, .97), (-1, 0, 0), 2.75, (1200, 900)), "ortho_rear": ((-14, 0, .97), (1, 0, 0), 2.75, (1200, 900))}
VIEWS = {"front34": ((9.6, 5.6, 1.75), (1.62, 0, .86), 64, (1700, 950)), "rear34": ((-6.6, 6.0, 1.85), (1.15, 0, .88), 62, (1700, 950)), "side": ((1.38, 15, 1.1), (1.38, 0, .95), 90, (1900, 800)), "front": ((13.5, 0, 1.25), (2, 0, .93), 122, (1500, 1050)), "rear": ((-11, 0, 1.3), (0, 0, .95), 135, (1500, 1050)),
         "lamp_close": ((7.2, 2.9, 1.3), (3.8, .60, .86), 120, (1600, 1000)), "tail_close": ((-4.4, 2.7, 1.5), (-.95, .60, 1.12), 100, (1600, 1000)), "wheel_close": ((4.6, 3.6, .8), (WB, .9, .42), 110, (1300, 1100))}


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
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["build"]; here = os.path.join(HERE, "calder_sentinel_v2.blend"); out = os.path.join(HERE, "..", "..", "docs", "previews", "sentinel"); flags = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    global COL
    if a[0] == "render" and os.path.exists(here):                            # renders use the saved car; build again after changing this file
        bpy.ops.wm.open_mainfile(filepath=here); COL = bpy.data.collections["CalderSentinel"]; MATS.update({m.name: m for m in bpy.data.materials})
        for o in [o for o in bpy.data.objects if o.name not in COL.all_objects]: bpy.data.objects.remove(o)
    else: build(here if a[0] == "build" else None)
    print("TRIANGLES", sum(FACTS.values())); print("PARTS", sorted(((v, k) for k, v in FACTS.items()), reverse=True)[:60])
    if a[0] == "render":                                                     # render <folder or -> clay|gloss|zebra view ...
        cam = stage(a[2] == "gloss"); folder = out if a[1] == "-" else a[1]; os.makedirs(folder, exist_ok=True); tag = next((v[6:] for v in flags if v.startswith("--tag=")), "")
        if a[2] == "gloss": b = shader(mat("Paint")); b.inputs["Base Color"].default_value = (.006, .006, .007, 1); b.inputs["Roughness"].default_value = .06; b.inputs["Coat Weight"].default_value = .5; b.inputs["Coat Roughness"].default_value = .02
        if a[2] == "zebra":
            z = zebra()
            for o in COL.objects:
                if o.data.materials[0].name == "Paint" or o.name in ("Windshield", "Back_Glass"): o.data.materials[0] = z
        for n in a[3:] or ["front34", "rear34", "side", "front", "lamp_close"]: shoot(cam, n, os.path.abspath(os.path.join(folder, tag + n + "_" + a[2] + ".jpg")), float(next((v[8:] for v in flags if v.startswith("--scale=")), 1)))


if __name__ == "__main__": main()
