"""Danton Saber Interceptor: original two-door fastback pursuit coupe in the proportions of a current long-hood, short-deck American pony car.

Same method as forge_regent.py and danton_mesa_v3.py (their helpers are copied here, none of their shapes):
  1. MASTER SURFACES. A few cubic B-spline sheets (side wall, greenhouse, body top, cabin top, nose, tail), joined by curvature-continuous fillets.
  2. FEATURE LINES. Seams, arch lips, window, lamp and grille openings are curves on that surface.
  3. PANELS. Each panel is the area between its feature lines, filled with points on the surface (more where it bends), so openings are part
     of the mesh. Every vertex sits on the master surface and carries its normal. No booleans.
  4. Panel edges are pulled back 2 mm: gaps are real, over a dark channel.
x forward from the rear axle, y left, z up, metres, ground at 0.
  blender -b --factory-startup --python tools/blender/danton_saber.py -- build
  blender -b --factory-startup --python tools/blender/danton_saber.py -- render <folder or -> clay|gloss|zebra [view ...]
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)

# Published (2024 fastback GT class): 189.4 x 75.4 x 55.0 in, wheelbase 107.0, track about 62.4 / 64.9; tires 255/40R19 front, 275/40R19 rear (one size here)
LENGTH, WIDTH, HEIGHT, WB, TRACK_F, TRACK_R, TIRE_R = 4.811, 1.916, 1.397, 2.720, 1.585, 1.648, .347
NAME, SLUG = "Danton Saber Interceptor", "DantonSaber"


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


SX = [-1.25, -1.0, -.7, -.35, 0, .35, .8, 1.3, 1.8, 2.3, 2.72, 3.1, 3.45, 3.85]
WALL = Net(SX, [.15, .28, .36, .44, .58, .72, .86, .95, 1.07, 1.20], [
    [.74, .820, .870, .890, .890, .870, .850, .850, .850, .860, .870, .850, .800, .70],
    [.78, .860, .910, .930, .935, .910, .885, .880, .880, .895, .905, .885, .830, .72],
    [.80, .880, .930, .950, .952, .925, .900, .895, .895, .910, .925, .905, .850, .74],
    [.81, .890, .940, .958, .958, .935, .908, .902, .902, .918, .932, .912, .855, .745],
    [.815, .895, .945, .960, .960, .940, .912, .905, .905, .920, .935, .912, .850, .74],
    [.81, .890, .940, .957, .957, .937, .908, .900, .898, .912, .925, .900, .830, .71],
    [.79, .870, .920, .940, .938, .915, .887, .880, .876, .885, .890, .860, .780, .66],
    [.76, .840, .890, .905, .900, .880, .856, .850, .846, .845, .840, .800, .720, .58],
    [.68, .760, .810, .820, .815, .800, .790, .785, .775, .755, .725, .670, .580, .45],
    [.58, .660, .700, .710, .710, .700, .700, .700, .680, .650, .600, .530, .440, .33]])
GH = Net([-1.3, -.9, -.5, -.1, .15, .6, 1.2, 1.8, 2.35, 2.9], [.95, 1.07, 1.13, 1.22, 1.32, 1.43, 1.56], [
    [.80, .840, .870, .880, .880, .870, .860, .850, .820, .75],
    [.72, .770, .800, .810, .810, .800, .790, .770, .730, .66],
    [.66, .720, .755, .770, .770, .765, .755, .730, .690, .62],
    [.58, .640, .680, .705, .710, .710, .700, .670, .620, .55],
    [.48, .540, .590, .625, .635, .640, .635, .600, .540, .46],
    [.36, .420, .470, .510, .530, .540, .540, .500, .430, .35],
    [.22, .280, .330, .370, .400, .410, .410, .380, .300, .22]])
CAB = Line([(-1.0, .98), (-.7, 1.05), (-.45, 1.115), (-.2, 1.19), (.1, 1.27), (.35, 1.33), (.6, 1.375), (.85, 1.395), (1.0, 1.397), (1.15, 1.38), (1.3, 1.335), (1.5, 1.265), (1.7, 1.18), (1.9, 1.09), (2.1, 1.0), (2.4, .86)])
BODY = Line([(-1.35, 1.03), (-1.12, 1.068), (-1.0, 1.075), (-.8, 1.082), (-.55, 1.085), (-.2, 1.075), (.3, 1.055), (.9, 1.03), (1.5, 1.01), (1.95, .995), (2.3, .975), (2.7, .945), (3.05, .91), (3.3, .875), (3.5, .84), (3.62, .80), (3.72, .70), (3.85, .55)])
NY, NZ = [0, .2, .35, .48, .60, .72, .82, .90, 1.0], [.12, .22, .32, .42, .52, .62, .70, .76, .82, .90, 1.0]
_o = np.array([0, .008, .025, .055, .100, .170, .260, .360, .55])
NOSE = Net(NY, NZ, [c - _o for c in [3.600, 3.665, 3.690, 3.690, 3.680, 3.675, 3.690, 3.705, 3.660, 3.550, 3.400]])
TY, TZ = [0, .25, .42, .58, .70, .80, .88, 1.0], [.15, .30, .41, .51, .61, .68, .72, .79, .875, .972, 1.078, 1.163, 1.25]
_t = np.array([0, .010, .025, .050, .085, .125, .180, .40])
TAIL = Net(TY, TZ, [c + _t for c in (-.960, -1.060, -1.095, -1.105, -1.100, -1.090, -1.083, -1.073, -1.065, -1.068, -1.085, -1.030, -.950)])
for _n in (NOSE, TAIL): _n.c[:, 0] = _n.c[:, 1] = _n.c[:, :2].mean(1)                                       # level across the centreline, so the halves meet without a point
CREASE = Line([(.3, .47), (.6, .49), (.9, .52), (1.3, .565), (1.8, .62), (2.2, .665), (2.5, .70), (2.8, .73)])          # swage low on the door, rising toward the front wheel
ARCH = {"f": (WB, .347, [(-30, .425), (-8, .410), (10, .405), (40, .404), (70, .404), (90, .404), (110, .404), (140, .405), (165, .410), (185, .425), (205, .44)]),
        "r": (0.0, .351, [(-30, .440), (-8, .422), (10, .415), (40, .414), (70, .414), (90, .414), (110, .414), (140, .415), (165, .422), (185, .440), (205, .45)])}
ARCH = {k: (x, z, Line(p)) for k, (x, z, p) in ARCH.items()}                       # centre and radius by angle from straight ahead


def off_arch(k, x, z):
    """Distance outside the wheel opening."""
    cx, cz, r = ARCH[k]; a = np.degrees(np.arctan2(z - cz, x - cx)); a = np.where(a < -90, a + 360, a); return np.hypot(x - cx, z - cz) - r(np.clip(a, -30, 205))


def flare(x, z):
    """A low rolled band round the wheel openings."""
    o = 0
    for k, t in (("f", .005), ("r", .006)): d = off_arch(k, x, z); o = o + t * (1 - step(d, .02, .09)) * step(z, .22, .40)
    return o


def side(x, z):
    d = ledge(z, CREASE(x), .040, .03, .17) * step(x, .62, .95) * (1 - step(x, 2.30, 2.55))
    return WALL(x, z) - .010 * d + flare(x, z)


def top(x, y):
    y = np.abs(y); g = step(x, 2.05, 2.35) * (1 - step(x, 3.40, 3.60)); dome = .020 * (1 - step(y, .20, .42)) * step(x, 2.10, 2.40) * (1 - step(x, 3.05, 3.40))
    return BODY(x) - .040 * y * y + dome + .014 * step(y, .50, .66) * g - .030 * y * y * (1 - step(x, -.6, -.3))


def cab(x, y):
    x, y = np.asarray(x, float), np.abs(np.asarray(y, float)); w = step(x, .8, 1.6); return CAB(x + (.30 * w - .25 * (1 - step(x, -.1, .6))) * y * y) - .085 * y * y


def snout(y, z): return NOSE(y, z)


def unit(f, a, b, e=1e-3):
    """f(a, b) and the factor that turns a height error into a distance."""
    w = f(a, b); return w, 1 / np.sqrt(1 + ((f(a + e, b) - w) / e) ** 2 + ((f(a, b + e) - w) / e) ** 2)


def field(p, below=False):
    """Distance-like value, negative inside: the body (side, top, nose, tail) joined with the cabin by fillets."""
    p = np.asarray(p, float); x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    w, k = unit(side, x, z); s = (y - w) * k
    T, k = unit(top, x, y); t = (z - T) * k
    f = smax(s, t, .036 + .040 * (1 - step(x, -.55, -.10)) + .050 * step(x, 3.15, 3.60))
    w, k = unit(snout, np.minimum(y, 1.1), z); f = smax(f, (x - w) * k, .040)
    w, k = unit(TAIL, np.minimum(y, 1.1), z); f = smax(f, (w - x) * k, .036 + .030 * step(y, .60, .85))
    w, k = unit(cab, x, y); c = (z - w) * k
    w, k = unit(GH, np.clip(x, -1.6, 3.2), z); g = (y - w) * k
    if below: return f
    c = smax(smax(c, g, .060), T - .010 - z, .004)
    return smin(f, c, .010 + .070 * (1 - step(x, -.20, .45)))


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


def from_side(x, z): x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float)); return cast(np.stack([x, x * 0 + 1.3, z], -1), (0, -1, 0), 1.3)
def from_top(x, y): x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float)); return cast(np.stack([x, y, x * 0 + 2.1], -1), (0, 0, -1), 1.9)
def from_front(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 + 4.3, y, z], -1), (-1, 0, 0), 3.0)
def from_rear(y, z): y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float)); return cast(np.stack([y * 0 - 1.4, y, z], -1), (1, 0, 0), 3.0)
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


# ---------------------------------------------------------------- feature lines, (x, z) on the side, (y, z) on the nose and tail, (x, y) from above; every point dropped on the body
def fs(*xz): return np.array([from_side(x, z) for x, z in xz])
def ff(*yz): return np.array([from_front(y, z) for y, z in yz])
def fr(*yz): return np.array([from_rear(y, z) for y, z in yz])
def ft(*xy): return np.array([from_top(x, y) for x, y in xy])
def arch_at(k, a, d=0.0): cx, cz, r = ARCH[k]; a = np.radians(np.atleast_1d(a)); q = r(np.degrees(a)) + d; return from_side(cx + q * np.cos(a), cz + q * np.sin(a))


def lines():
    """Every shut line and opening once, as a list of points that the panels on both sides share."""
    j = dict(sill_f=arch_at("f", 187)[0], door_f=fs((1.990, .300))[0], door_r=fs((.805, .300))[0], sill_r=arch_at("r", -7)[0], belt_f=fs((1.950, .968))[0], belt_r=fs((.620, 1.002))[0],
             tip=fs((.118, 1.138))[0], atop=fs((1.150, 1.285))[0], pill_f=ft((2.06, .74))[0], top_f=ft((1.110, .575))[0], top_r=ft((.425, .565))[0], glass_r=ft((-.505, .615))[0], lid_f=ft((-.560, .640))[0],
             hood_r=ft((2.245, .645))[0], hood_l=ff((.470, .772))[0], lamp_t=fs((3.085, .712))[0], lamp_i=ff((.515, .672))[0], grille=ff((.440, .768))[0], arch_f=arch_at("f", 40)[0], bump_f=arch_at("f", -14)[0],
             arch_r=arch_at("r", 150)[0], trim_r=arch_at("r", 196)[0], tl_ot=fr((.760, .952))[0], tl_ob=fr((.785, .842))[0], tl_it=fr((.425, .968))[0], tl_ib=fr((.428, .858))[0], lid_t=fr((.640, 1.020))[0])
    S = {"j": j}
    def put_(k, *p, a=None, b=None, f=seam, **kw): q = f(*p, **kw); q[0] = j[a] if a else q[0]; q[-1] = j[b] if b else q[-1]; S[k] = q
    s = lambda k: j[k]
    # door: front edge, rear edge raked forward at the foot, belt, sill
    put_("door_f", s("door_f"), *fs((1.994, .45), (1.990, .62), (1.982, .80), (1.968, .90)), s("belt_f"), a="door_f", b="belt_f", turn=3.5, far=.11)
    put_("door_r", s("door_r"), *fs((.775, .45), (.735, .62), (.690, .78), (.650, .90)), s("belt_r"), a="door_r", b="belt_r", turn=3.5, far=.11)
    put_("belt", s("belt_f"), *fs((1.62, .978), (1.29, .988), (.95, .996)), s("belt_r"), a="belt_f", b="belt_r")
    put_("sill_0", s("sill_f"), s("door_f"), a="sill_f", b="door_f", f=lambda *p: np.array(p)); put_("sill_1", s("door_f"), *fs((1.60, .300), (1.20, .300)), s("door_r"), a="door_f", b="door_r"); put_("sill_2", s("door_r"), s("sill_r"), a="door_r", b="sill_r", f=lambda *p: np.array(p))
    # daylight opening: quarter glass foot rising to the rear tip, roof edge, down the windshield pillar
    put_("q_bot", s("belt_r"), *fs((.45, 1.030), (.30, 1.070), (.19, 1.110)), s("tip"), a="belt_r", b="tip")
    put_("day_top", s("tip"), *fs((.20, 1.175), (.36, 1.235), (.55, 1.270), (.78, 1.290), (1.00, 1.292)), s("atop"), a="tip", b="atop")
    put_("day_a", s("atop"), *fs((1.35, 1.200), (1.57, 1.110), (1.78, 1.025)), s("belt_f"), a="atop", b="belt_f")
    # arches
    put_("arch_f", s("sill_f"), *arch_at("f", [170, 150, 125, 100, 80, 60]), s("arch_f"), a="sill_f", b="arch_f", far=.10)
    put_("arch_f2", s("arch_f"), *arch_at("f", [22, 6]), s("bump_f"), a="arch_f", b="bump_f", far=.10)
    put_("arch_r", s("arch_r"), *arch_at("r", [128, 105, 80, 55, 30, 12]), s("sill_r"), a="arch_r", b="sill_r", far=.10)
    put_("arch_r2", s("trim_r"), *arch_at("r", [182, 168]), s("arch_r"), a="trim_r", b="arch_r", far=.10)
    # hood, fender, lamp, grille
    put_("hood_s", s("hood_r"), *ft((2.50, .662), (2.80, .655), (3.10, .630), (3.30, .590)), s("hood_l"), a="hood_r", b="hood_l")
    put_("hood_b", *ft((2.262, 0), (2.259, .25), (2.253, .45)), s("hood_r"), b="hood_r"); S["hood_b"][0, 1] = 0
    put_("post_f", s("belt_f"), s("pill_f"), a="belt_f", b="pill_f", f=lambda *p: np.array(p)); put_("cowl_s", s("pill_f"), s("hood_r"), a="pill_f", b="hood_r", f=lambda *p: np.array(p))
    put_("lamp_o", s("lamp_t"), *fs((3.25, .735), (3.40, .752)), s("hood_l"), a="lamp_t", b="hood_l"); put_("lamp_h", s("hood_l"), s("grille"), a="hood_l", b="grille", f=lambda *p: np.array(p))
    S["lamp_g"] = np.array([j["grille"], j["lamp_i"]]); put_("lamp_n", s("lamp_i"), *ff((.600, .658), (.720, .650)), *fs((3.30, .665)), s("lamp_t"), a="lamp_i", b="lamp_t")
    put_("fb", s("lamp_t"), *fs((3.06, .640)), s("arch_f"), a="lamp_t", b="arch_f", f=lambda *p: bent(p, .015))
    put_("grille_t", s("grille"), *ff((.30, .770), (.15, .771), (0, .771)), a="grille"); S["grille_t"][-1, 1] = 0
    S["grille_n"] = q = bent(ff((.515, .672), (.590, .560), (.505, .405), (0, .405)), .030); q[0] = j["lamp_i"]; q[-1, 1] = 0
    S["intake"] = q = bent(ff((0, .315), (.420, .315), (.470, .205), (0, .205)), .015); q[0, 1] = q[-1, 1] = 0
    S["fang"] = bent(ff((.665, .500), (.790, .488), (.805, .345), (.680, .268), (.610, .300), (.615, .440)), .018, True)[:-1]
    put_("chin", s("bump_f"), *fs((3.20, .205)), *ff((.70, .175), (.45, .168), (0, .165)), a="bump_f"); S["chin"][-1, 1] = 0
    # tail: lid, lamps, bumper
    put_("lid_f", *ft((-.565, 0), (-.565, .30), (-.562, .52)), s("lid_f"), b="lid_f"); S["lid_f"][0, 1] = 0; put_("shelf", s("glass_r"), s("lid_f"), a="glass_r", b="lid_f", f=lambda *p: np.array(p))
    put_("lid_s", s("lid_f"), *ft((-.75, .652), (-.90, .650)), s("lid_t"), a="lid_f", b="lid_t")
    put_("lid_r", s("lid_t"), *fr((.640, .985)), s("tl_ot"), a="lid_t", b="tl_ot", f=lambda *p: bent(p, .012))
    S["tl_top"] = q = bent([j["tl_ot"], *fr((.600, .962)), j["tl_it"]], .02); q[0], q[-1] = j["tl_ot"], j["tl_it"]
    S["tl_in"] = q = bent([j["tl_it"], *fr((.420, .915)), j["tl_ib"]], .012); q[0], q[-1] = j["tl_it"], j["tl_ib"]
    S["tl_bot"] = q = bent([j["tl_ib"], *fr((.600, .848)), j["tl_ob"]], .02); q[0], q[-1] = j["tl_ib"], j["tl_ob"]
    S["tl_out"] = q = bent([j["tl_ob"], *fr((.790, .900)), j["tl_ot"]], .012); q[0], q[-1] = j["tl_ob"], j["tl_ot"]
    S["lid_d"] = q = bent([j["tl_ib"], *fr((.40, .790), (0, .782))], .05); q[0] = j["tl_ib"]; q[-1, 1] = 0
    S["q"] = q = bent([j["tl_ob"], *fs((-.85, .760), (-.55, .640)), j["arch_r"]], .04); q[0], q[-1] = j["tl_ob"], j["arch_r"]
    S["val"] = q = seam(j["trim_r"], *fs((-.55, .330), (-.80, .365)), *fr((.820, .395), (.62, .425), (.30, .438), (0, .440))); q[0] = j["trim_r"]; q[-1, 1] = 0
    # side panes
    S["pane_d"] = bent(fs((1.800, 1.006), (1.68, 1.045), (1.50, 1.122), (1.30, 1.200), (1.16, 1.250), (1.00, 1.265), (.80, 1.268), (.665, 1.258), (.665, 1.034), (1.30, 1.016)), .012, True, far=.12)[:-1]
    S["pane_q"] = bent(fs((.58, 1.250), (.42, 1.215), (.24, 1.160), (.165, 1.135), (.30, 1.085), (.45, 1.045), (.58, 1.025)), .010, True, far=.12)[:-1]
    S["cup"] = land(oval(from_side(.900, .872), np.array([1.0, 0, -.02]), np.array([0, 0, 1.0]), .046, .036, 14))
    # cabin top
    put_("ditch", s("top_f"), *ft((.90, .585), (.65, .578)), s("top_r"), a="top_f", b="top_r")
    put_("ws_t", *ft((1.140, 0), (1.135, .25), (1.125, .45)), s("top_f"), b="top_f"); S["ws_t"][0, 1] = 0; put_("rg_t", *ft((.385, 0), (.392, .25), (.405, .45)), s("top_r"), b="top_r"); S["rg_t"][0, 1] = 0
    put_("pillar_f", s("pill_f"), *ft((1.85, .675), (1.60, .635), (1.35, .600)), s("top_f"), a="pill_f", b="top_f"); put_("pillar_r", s("top_r"), *ft((.20, .585), (-.05, .600), (-.30, .610)), s("glass_r"), a="top_r", b="glass_r")
    return S


def raised(q, d): N = normal(q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(w[:, 2:]); return q + w * d


def flat_glass(p, e=1e-3): x, z = p[:, 0], p[:, 2]; w = GH(x, z); return unit_(np.stack([-(GH(x + e, z) - w) / e, w * 0 + 1, -(GH(x, z + e) - w) / e], 1))          # the side glass without the fillet at its foot


rv = lambda q: q[::-1]
def mid(a, b, n): t = np.linspace(0, 1, n + 2)[1:-1, None]; return np.asarray(a) * (1 - t) + np.asarray(b) * t
def middle(a, b, n, on=None): q = mid(a, b, n); q = land(q) if on is None else on(q); q[:, 1] = 0; return q                  # points up the centreline between two ends


def crease_line(x0, x1, dz, n=9): x = np.linspace(x0, x1, n); return from_side(x, CREASE(x) + dz)
def flare_line(k, a0, a1, d, n=12): cx, cz, r = ARCH[k]; a = np.radians(np.linspace(a0, a1, n)); q = r(np.degrees(a)) + d; return from_side(cx + q * np.cos(a), cz + q * np.sin(a))
def belly(x0, x1, n): return [crease_line(x0, x1, d, n) for d in (.016, -.004, -.026, -.056, -.10)]
def lip_rows(y0, y1, n):
    """Rows either side of the edge where the lid turns down."""
    y = np.linspace(y0, y1, n); x = TAIL(y, y * 0 + 1.06); z = top(x, y); c = np.stack([x, y, z], 1); return [land(c + d) for d in ((.040, 0, 0), (.016, 0, 0), (0, 0, 0), (0, 0, -.016), (0, 0, -.040))]
def shoulder(x0, x1, n=8):
    """Rows either side of the edge along the top of the rear hip."""
    x = np.linspace(x0, x1, n); z = top(x, side(x, x * 0 + 1.0)); y = side(x, z); c = np.stack([x, y, z], 1); return [land(c + d) for d in ((0, -.030, 0), (0, -.010, 0), (0, 0, -.010), (0, 0, -.030))]
def nose_rows(y0, y1, n):
    """Rows either side of the hood's leading edge."""
    y = np.linspace(y0, y1, n); z = y * 0 + .80; x = NOSE(y, z); c = np.stack([x, y, z], 1); return [land(c + d) for d in ((-.040, 0, .01), (-.014, 0, .004), (0, 0, 0), (.004, 0, -.016))]


def panels(S):
    out = []; add = lambda *a, **k: out.append(Panel(*a, **k))
    add("Door", "Paint", run(S["door_f"], S["belt"], rv(S["door_r"]), rv(S["sill_1"])), SIDE_ON, (.14, .085), holes=[S["cup"]], lines=belly(1.95, .80, 11), nrm=shell)
    add("Quarter", "Paint", run(S["door_r"], S["q_bot"], S["day_top"], S["day_a"], S["post_f"], S["pillar_f"], S["ditch"], S["pillar_r"], S["shelf"], S["lid_s"], S["lid_r"], rv(S["tl_out"]), S["q"], S["arch_r"], rv(S["sill_2"])), Flat((0, -1, -.45)), (.12, .09),
        lines=[flare_line("r", 40, 125, d, 12) for d in (.034, .062, .092)] + shoulder(-.10, -.85) + lip_rows(.66, .76, 3), turn=.8, least=.017)
    add("Fender", "Paint", run(S["door_f"], S["post_f"], S["cowl_s"], S["hood_s"], rv(S["lamp_o"]), S["fb"], rv(S["arch_f"]), S["sill_0"]), Flat((-.25, -1, -.55)), (.11, .08), lines=[flare_line("f", 50, 165, d, 15) for d in (.034, .060, .090)], turn=.8, least=.017)
    c = middle(S["grille_t"][-1], S["hood_b"][0], 10); add("Hood", "Paint", run(S["hood_s"], S["lamp_h"], S["grille_t"], c, S["hood_b"]), Flat((-.30, 0, -1), (0, 1, 0)), (.12, .09), centre=True, lines=nose_rows(0, .40, 7), turn=.9)
    c = middle(S["rg_t"][0], S["ws_t"][0], 8); add("Roof", "Paint", run(S["ws_t"], S["ditch"], rv(S["rg_t"]), c), ABOVE, (.17, .13), centre=True, turn=1.8)
    c = middle(S["lid_d"][-1], S["lid_f"][0], 9); e = np.concatenate(lip_rows(0, 0, 1)); e[:, 1] = 0; c = np.concatenate([e, c[np.linalg.norm(c[:, None] - e, axis=2).min(1) > .03]]); c = c[np.argsort(c[:, 0] * .3 + c[:, 2] * .95)]
    add("Trunk", "Paint", run(S["lid_f"], S["lid_s"], S["lid_r"], S["tl_top"], S["tl_in"], S["lid_d"], c), Flat((.8, 0, -.7), (0, 1, 0)), (.14, .08), centre=True, lines=lip_rows(0, .60, 8), turn=.9)
    c = middle(S["val"][-1], S["lid_d"][-1], 4); add("Bumper_Rear", "Paint", run(S["lid_d"][::-1], S["tl_bot"], S["q"], rv(S["arch_r2"]), S["val"], c[::-1]), Round(0, -1), (.12, .07), centre=True, turn=1.2, lines=[flare_line("r", 140, 165, d, 4) for d in (.034, .062, .092)])
    c1, c2 = middle(S["intake"][0], S["grille_n"][-1], 1), middle(S["chin"][-1], S["intake"][-1], 1)
    add("Bumper_Front", "Paint", run(S["lamp_n"], S["fb"], S["arch_f2"], S["chin"], c2, rv(S["intake"]), c1, rv(S["grille_n"])), Round(2.7, 1), (.11, .07), holes=[S["fang"]], centre=True, turn=1.1, lines=[flare_line("f", 4, 30, d, 4) for d in (.034, .060, .090)])
    out.append(Panel("Lamp_Head", "Lens", run(S["lamp_o"], S["lamp_h"], S["lamp_g"], S["lamp_n"]), Flat((-1, -.8, -.25)), (.10, .07), gap=.003, turn=3))
    out.append(Panel("Lamp_Tail", "Lens", run(S["tl_top"], S["tl_in"], S["tl_bot"], S["tl_out"]), Flat((1, -.15, 0)), (.10, .07), gap=.003, turn=3.5))
    day = run(S["belt"], S["q_bot"], S["day_top"], S["day_a"]); add("Window_Frame", "Black", day, Flat((0, -1, -.45)), (.2, .2), holes=[S["pane_d"], S["pane_q"]], lines=[land(raised(S["belt"], d)) for d in (.006, .016)], sink=.004, gap=.004, turn=5, least=.02, nrm=flat_glass)
    for k, n in (("pane_d", "Glass_Door"), ("pane_q", "Glass_Quarter")): add(n, "Glass", S[k], Flat((0, -1, -.45)), (.2, .14), sink=.006, gap=-.004, turn=3, nrm=flat_glass)
    cabn = on_cab[1]; n = 9; yy = np.linspace(0, 1, n); hb = S["hood_b"]
    wb = on_cab[0](np.stack([2.150 - .30 * (yy * .70) ** 2, yy * .70, yy * 0], 1)); wb[-1] = on_cab[0](S["pillar_f"][:1])[0]; R_ = on_cab[0](S["pillar_f"]); T_ = on_cab[0](S["ws_t"]); hitc = lambda q: on_cab[0](np.stack([-q[:, 1], q[:, 0], q[:, 0] * 0], 1)); ab = type("Top", (), {"uv": staticmethod(lambda p: np.stack([p[:, 1], -p[:, 0]], -1)), "hit": staticmethod(hitc)})
    c = on_cab[0](middle(wb[0], T_[0], 5, lambda q: q)); add("Windshield", "Glass", run(wb, R_, rv(T_), rv(c)), ab, (.17, .14), centre=True, sink=.005, gap=-.004, nrm=cabn, turn=1.8)
    rb = np.stack([-.505 + .10 * (yy * .62) ** 2, yy * .615, yy * 0], 1); rb = on_cab[0](rb); R_ = on_cab[0](S["pillar_r"]); R_[-1] = rb[-1]; T_ = on_cab[0](S["rg_t"]); c = on_cab[0](middle(T_[0], rb[0], 5, lambda q: q)); add("Back_Glass", "Glass", run(T_, R_, rv(rb), rv(c)), ab, (.17, .14), centre=True, sink=.005, gap=-.004, nrm=cabn, turn=1.8)
    return out


# ---------------------------------------------------------------- scene
COL, MATS, FACTS, GEAR = None, {}, {}, False
TONE = {"Paint": (.27, .275, .28, .36), "Black": (.0040, .0040, .0045, .22), "Trim": (.0100, .0100, .0110, .48), "Glass": (.010, .012, .014, .05), "Lens": (1, 1, 1, .03), "Grille": (.014, .014, .015, .40), "Dark": (.004, .004, .004, .9), "Chrome": (.62, .63, .65, .12), "Bezel": (.030, .030, .033, .38),
        "Reflector": (.55, .56, .58, .20), "Clear": (.66, .68, .70, .14), "Housing": (.11, .115, .12, .30), "Optic": (.10, .11, .12, .04), "Red": (.12, .003, .005, .22), "TailRed": (.46, .006, .009, .16), "Amber": (.70, .17, .010, .25), "Plate": (.55, .56, .57, .5), "Steel": (.010, .010, .011, .22), "WheelCap": (.72, .73, .75, .12), "Pipe": (.20, .19, .185, .28), "Mirror": (.35, .37, .40, .05), "Tire": (.022, .022, .023, .82)}
METAL = ("Pipe", "Chrome", "Reflector", "Mirror", "WheelCap")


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


def wiper(a, b, on, up, w0=.010, h0=.011, piv=.016):
    """Arm on a pivot with a blade under it, following the glass."""
    t = np.linspace(0, 1, 7); p = on[0](np.outer(1 - t, a) + np.outer(t, b)); N = on[1](p); d = unit_(np.gradient(p, axis=0)); s = np.cross(N, d); wd = np.interp(t, [0, .2, 1], [w0 * 1.3, w0, w0 * .45]); hg = np.interp(t, [0, .3, 1], [h0 * 1.6, h0 * 1.4, h0]); e1 = d[0]; c, s_, n_ = p[1:], s[1:], N[1:]
    return join2(loft([np.array([p[i] + s[i] * wd[i] * u + N[i] * (hg[i] * v + up) for u, v in ((-1, .35), (-.5, 1), (.5, 1), (1, .35))]) for i in range(7)], out=N[3], closed=False), loft([oval(p[0], e1, s[0], piv, piv, 10), oval(p[0] + N[0] * .020, e1, s[0], piv * .9, piv * .9, 10)], out=N[0], cap=True),
                 loft([c + s_ * .004 - n_ * .001, c + s_ * .003 + n_ * (up + .004), c - s_ * .003 + n_ * (up + .004), c - s_ * .004 - n_ * .001], closed=False, out=N[3]))


# ---------------------------------------------------------------- front
X = np.array([1.0, 0, 0]); Y = np.array([0, 1.0, 0]); mir = lambda v: land(np.array(v, float))
GLYPH["B"] = [[(0, 0), (0, 1), (.48, 1), (.62, .88), (.62, .64), (.48, .53), (0, .53)], [(.48, .53), (.66, .41), (.66, .12), (.50, 0), (0, 0)]]


def emblem(at, e1, e2, n, k=1.0, h=.005):
    """Our own Danton badge: a long hexagon frame round a slanted blade. Returns the bright part and the dark face."""
    hexa = np.array([(-.040, 0), (-.026, .018), (.026, .018), (.040, 0), (.026, -.018), (-.026, -.018)]) * k; f = lambda v, d: at + np.outer(v[:, 0], e1) + np.outer(v[:, 1], e2) + n * d
    blade = np.array([(-.030, -.004), (.020, .006), (.032, .011), (.024, .002), (-.026, -.009)]) * k; rim = loft([f(hexa * 1.16, 0), f(hexa * 1.14, h), f(hexa, h), f(hexa * .97, h * .4)], out=n); face = loft([f(hexa * .98, h * .45), f(hexa * .97, h * .45)], out=n, cap=True)
    bl = loft([f(blade, h * .4), f(blade, h * .95)], out=n, cap=True); return join2(rim, bl), face


def lens_round(c, n, r, deep, body, eye, k=16, area="Front_Lamp"):
    """Round lamp: bright ring, funnel and a domed eye."""
    e1 = unit_(np.cross((0, 0, 1), n)); e2 = np.cross(n, e1); g = lambda q, d: oval(c - n * d, e1, e2, q, q, k)
    put(area, body, loft([g(r * 1.22, deep + .006), g(r * 1.20, deep - .012), g(r * 1.10, deep - .016), g(r * 1.02, deep - .010), g(r * .98, deep)], out=n)); put(area, eye, loft([g(r * .99, deep), g(r * .80, deep - .008), g(r * .42, deep - .013)], out=n, cap=True))


def bar(q, area, m, out, deep=.012):
    """Light bar standing in a lamp: four corners on the body, sunk under the lens."""
    q = rounded(mir(q), .006, 1); put(area, m, loft([inset(q, 0, deep), inset(q, .001, deep * .35), inset(q, .004, deep * .2)], out=out, cap=True))


def front(S, skins):
    o = run(S["lamp_o"], S["lamp_h"], S["lamp_g"], S["lamp_n"]); put("Front_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .003, .0035), inset(o, .005, .010)], out=X)); put("Front_Lamp", "Housing", loft([inset(o, .004, .008), inset(o, .010, .034), inset(o, .016, .050)], out=X, cap=True))
    put("Front_Lamp", "Lens", skins["Lamp_Head"]); put("Front_Lamp", "Clear", ribbon(inset(o, .0055), inset(o, .0085), .014, .0065, .2, closed=True, out=X))
    c = from_front(.630, .708); lens_round(c, unit_(normal(c[None])[0] + 1.2 * X), .030, .024, "Reflector", "Optic"); c = from_side(3.30, .712); lens_round(c, unit_(normal(c[None])[0] + .8 * X), .024, .020, "Reflector", "Optic")
    for y in (.475, .515, .555): bar([from_front(y - .006, .748), from_front(y + .010, .745), from_front(y + .016, .684), from_front(y, .686)], "Front_Signal", "Clear", X)          # three upright running lamps
    bar([from_side(3.16, .705), from_side(3.24, .718), from_side(3.24, .705), from_side(3.16, .693)], "Front_Lamp", "Amber", X, .010)
    # grille: dark frame, honeycomb set back in it, badge
    g = whole(np.concatenate([rv(S["grille_t"]), S["lamp_g"][1:], S["grille_n"][1:]])); put("Front_Grille", "Grille", loft([inset(g, .001, .004), inset(g, .0025, -.002), inset(g, .014, -.0005), inset(g, .020, .006, axis=X), inset(g, .023, .040, axis=X)], out=X), 1); put("Front_Grille", "Dark", loft([inset(g, .019, .038, axis=X), inset(g, .024, .060, axis=X)], out=X, cap=True), 1)
    put("Front_Grille", "Grille", mesh_bars(inset(g, .021), .072, .052, .60, .014, half=.0032, thick=.010), 1); c = from_front(0, .640); n = normal(c[None])[0]; e1 = np.array([0, 1.0, 0]); a, b = emblem(c - n * .010, e1, np.cross(n, e1), n, 1.6, .011); put("Front_Grille", "Chrome", a, 1); put("Front_Grille", "Black", b, 1)
    # lower intake and the side vents
    g = whole(S["intake"]); put("Front_Intake", "Trim", loft([inset(g, -.002, .0), inset(g, .002, .003), inset(g, .006, .030, axis=X)], out=X), 1); put("Front_Intake", "Dark", loft([inset(g, .004, .026, axis=X), inset(g, .006, .060, axis=X)], out=X, cap=True), 1)
    put("Front_Intake", "Grille", mesh_bars(inset(g, .004), .060, .044, .26, .022, .0022, flat=True), 1)
    v = S["fang"]; put("Front_Intake", "Trim", loft([inset(v, -.001, .0), inset(v, .003, .003), inset(v, .006, .024)], out=X)); put("Front_Intake", "Dark", loft([inset(v, .005, .022), inset(v, .008, .050)], out=X, cap=True)); put("Front_Intake", "Grille", mesh_bars(inset(v, .005), .050, .038, .40, .018, .0020, flat=True))
    # splitter lip under the chin
    a = across(S["chin"][::-1]); a = a[np.abs(a[:, 1]) < .80]; put("Front_Intake", "Trim", loft([a + (.004, 0, .004), a + (.030, 0, -.004), a + (.030, 0, -.016), a + (-.06, 0, -.016)], closed=False, out=-np.array([0, 0, 1.0])), 1)


# ---------------------------------------------------------------- rear
def tube(R, c, ax):
    """Open pipe: the first rings face out, the last rings line the inside."""
    P, F = loft(R, out=ax); A = areas(P, F); n = len(R[0]); G = []
    for i, (f, a) in enumerate(zip(F, A)): m = P[f].mean(0) - c; m = m - ax * (m @ ax); w = a @ ax if i // n == 2 else a @ m * (1 if i // n < 2 else -1); G.append(f if w > 0 else f[::-1])
    return P, G


def rear(S, skins):
    out = np.array([-1.0, .2, 0]); o = run(S["tl_top"], S["tl_in"], S["tl_bot"], S["tl_out"])
    put("Rear_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .003, .0035), inset(o, .005, .010)], out=out)); put("Rear_Lamp", "Dark", loft([inset(o, .004, .008), inset(o, .010, .030)], out=out, cap=True)); put("Rear_Lamp", "Lens", skins["Lamp_Tail"])
    for y in (.488, .600, .712):                                             # three upright red bars, leaning in at the top
        q = [from_rear(y - .040, .958), from_rear(y + .032, .953), from_rear(y + .040, .852), from_rear(y - .030, .856)]; bar(q, "Rear_Lamp", "TailRed", out, .012)
    q = [from_rear(.430, .900), from_rear(.445, .900), from_rear(.445, .868), from_rear(.430, .868)]; bar(q, "Rear_Lamp", "Clear", out, .010)
    # dark panel between the lamps, badge, name
    yy = np.linspace(-.40, .40, 11); put("Rear_Trim", "Black", ribbon(from_rear(yy, yy * 0 + .955), from_rear(yy, yy * 0 + .860), .002, -.0015, .25, out=-X), 1)
    c = from_rear(0, .908); n = normal(c[None])[0]; e1 = -Y; a, b = emblem(c + n * .002, e1, np.cross(n, e1), n, 1.4, .010); put("Rear_Trim", "Chrome", a, 1); put("Rear_Trim", "Black", b, 1)
    put("Rear_Trim", "Chrome", lettering("SABER", .380, .815, .024, .033, .0025, .20), 1)
    # plate frame and blank plate on the bumper
    c = from_rear(0, .600); n = unit_(normal(c[None])[0] * (1, 0, 1)); e1, e2 = -Y, unit_(np.cross(n, -Y)); q = lambda a_, b_, d: np.array([c + e1 * a_ * u + e2 * b_ * v + n * d for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    put("Rear_Plate", "Black", loft([q(.172, .092, -.010), q(.172, .092, .004), q(.164, .084, .007), q(.156, .078, .004)], out=n, cap=True), 1); put("Rear_Plate", "Plate", loft([q(.1525, .076, .004), q(.1525, .076, .006), q(.150, .0735, .007)], out=n, cap=True), 1)
    # reflectors low on the bumper corners
    q = [from_rear(.800, .560), from_rear(.835, .555), from_rear(.835, .530), from_rear(.800, .535)]; bar(q, "Rear_Bumper", "Red", -X, -.002)
    # black diffuser below the valance line, with four exhaust tips
    v = across(S["val"][::-1]); R = [v]
    for t in (.25, .55, .80, 1.0): w = v.copy(); w[:, 2] = v[:, 2] * (1 - t) + .200 * t; R.append(land(w))
    R.append(R[-1] + (.06, 0, -.004)); put("Diffuser", "Trim", loft(R, closed=False, out=-X), 1)
    for y in (-.660, -.540, .540, .660):
        e1, e2 = Y, np.array([0, 0, 1.0]); x0 = from_rear(y, .300)[0]; c = np.array([x0 - .012, y, .300]); ax = -X; rg = lambda r, d: oval(c + ax * d, e1, e2, r, r, 14)
        put("Rear_Exhaust", "Pipe", tube([rg(.0420, -.120), rg(.0440, -.004), rg(.0420, .001), rg(.0385, -.005), rg(.0375, -.060)], c, ax)); put("Rear_Exhaust", "Dark", loft([rg(.038, -.055), rg(.028, -.058)], out=ax, cap=True))
        q = oval(c - ax * .010, e1, e2, .052, .052, 12); put("Rear_Exhaust", "Dark", (q, [list(range(12)) if areas(q, [list(range(12))])[0] @ ax > 0 else list(range(12))[::-1]]))


# ---------------------------------------------------------------- glass edges, trim, mirrors, handles, wipers
def toward(q, c, d, on=None):
    """Line moved by d along the surface to the side where point c lies."""
    on = on or on_body; N = on[1](q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(((c - q) * w).sum(1, keepdims=True)); return on[0](q + w * d)


def across(q): return np.concatenate([q[::-1] * (1, -1, 1), q[1:]])            # half line from the centre out, to the full line


def greenhouse(S):
    up = np.array([0, 0, 1.0])
    for k in ("pane_d", "pane_q"): o = S[k]; put("Glass_Seal", "Black", loft([inset(o, -.004, .0022), inset(o, .002, .0012), inset(o, .006, .0075)], out=Y))
    q = S["belt"]; put("Glass_Seal", "Black", ribbon(raised(q, .0105), raised(q, .0015), .004, -.0040, .25, out=Y))
    for a, o, x in ((np.concatenate([S["ws_t"], rv(S["pillar_f"])[1:]]), (1, 0, 1), 1.7), (np.concatenate([S["rg_t"], S["pillar_r"][1:]]), (-1, 0, 1), -.1)): put("Glass_Seal", "Black", ribbon(across(a), toward(across(a), np.array([x, 0, 1.25]), .018, on_cab), .006, .0015, .2, out=o, on=on_cab), 1)
    yy = np.linspace(-1, 1, 13); q = on_cab[0](np.stack([-.505 + .10 * (yy * .62) ** 2, yy * .615, yy], 1)); put("Glass_Seal", "Black", ribbon(q + (.018, 0, .006), q - (.004, 0, 0), .006, .0005, .2, out=(-1, 0, 1), on=on_cab), 1)
    hb = S["hood_b"]; hx, hz = (np.interp(np.abs(yy) * .64, hb[:, 1], hb[:, i]) for i in (0, 2)); A = np.stack([hx - .004, yy * .64, hz - .010], 1); B = on_cab[0](np.stack([2.150 - .30 * (yy * .62) ** 2, yy * .62, yy], 1)) + (0, 0, .002); put("Cowl", "Trim", loft([A, A * .5 + B * .5 + (0, 0, -.006), B], closed=False, out=(0, 0, 1)), 1)
    d = S["ditch"]; put("Glass_Seal", "Black", ribbon(d + Y * .0055, d - Y * .0055, .004, .0008, .2, out=(0, 0, 1)))
    # door handle: scooped cup, bar with rounded ends
    k = S["cup"]; x0, z0 = .900, .872; put("Handles", "Paint", loft([inset(k, -.0015, .0005), inset(k, .005, .004), inset(k, .014, .012), inset(k, .024, .016)], out=Y, cap=True))
    t = np.array([-1, -.92, -.7, 0, .7, .92, 1]); x = x0 + .080 * t; p = from_side(x, z0 + .0 * x); N = normal(p); u = unit_(np.cross(unit_(np.gradient(p, axis=0)), N)); u = u * np.sign(u[:, 2:]); h = -.008 + .030 * (1 - np.abs(t) ** 5); hw = .0115 * (1 - .55 * np.abs(t) ** 8); a = np.arange(8) * np.pi / 4 + np.pi / 8; put("Handles", "Paint", loft([p[i] + N[i] * h[i] + np.outer(np.sin(a) * hw[i], u[i]) + np.outer(np.cos(a) * .0075, N[i]) for i in range(7)], caps=True))
    # mirrors on the door
    c = np.array([1.815, .985, 1.080])
    def sec(dx, k): q = oval(c + (0, -.010 * (1 - k), .004 * (1 - k)), Y, up, .100 * k, .058 * k, 16, 3.0, np.pi / 16); q[:, 2] += .10 * (q[:, 1] - c[1]) * (q[:, 2] > c[2]); q[:, 0] += dx - .45 * (q[:, 1] - c[1]) + .10 * (q[:, 2] - c[2]); return q
    put("Mirrors", "Paint", loft([sec(*v) for v in ((.112, .22), (.104, .50), (.082, .76), (.044, .93), (-.010, 1.0), (-.040, .985))])); put("Mirrors", "Black", loft([sec(-.040, .985), sec(-.050, .93), sec(-.046, .88)])); put("Mirrors", "Paint", loft([sec(.112, .22), sec(.113, .05)], out=X, cap=True)); put("Mirrors", "Mirror", loft([sec(-.0465, .885), sec(-.0465, .5)], out=-X, cap=True))
    e = lambda q, a, b: oval(np.array(q), X, up, a, b, 8, 3); put("Mirrors", "Black", loft([e((1.900, .835, 1.012), .055, .020), e((1.880, .880, 1.020), .046, .016), e((1.845, .930, 1.032), .036, .016), e((1.815, .980, 1.042), .030, .018)], caps=True))
    put("Wipers", "Black", wiper((2.110, -.560, 0), (2.095, .02, 0), on_cab, .006), 1); put("Wipers", "Black", wiper((2.130, .080, 0), (1.985, .600, 0), on_cab, .006), 1)
    # short fin on the back of the roof
    p = from_top(np.linspace(.40, .26, 6), np.zeros(6)); cr = ((-1, 0), (-.62, .45), (-.16, .95), (.16, .95), (.62, .45), (1, 0)); R = [np.array([q + (0, w_ * u, h_ * v - .003) for u, v in cr]) for q, h_, w_ in zip(p, (.004, .012, .020, .024, .024, .018), (.011, .030, .040, .042, .040, .034))]; put("Roof_Fin", "Black", loft(R, closed=False, out=(0, 0, 1)), 1); f = list(range(6)); put("Roof_Fin", "Black", (R[-1], [f if areas(R[-1], [f])[0] @ X < 0 else f[::-1]]), 1)


# ---------------------------------------------------------------- sill, shut lines, what is behind them
def rocker(S):
    """Black sill under the door, turned in underneath."""
    up = np.concatenate([S["sill_0"], S["sill_1"][1:], S["sill_2"][1:]]); x = up[:, 0]; lo = np.interp(x, [.4, 1.3, 2.3], [.190, .186, .184]); R = [up - normal(up) * .012, up - normal(up) * .002 - (0, 0, .003)] + [from_side(x, up[:, 2] * (1 - t) + lo * t) - (0, d, 0) for t, d in ((.12, .0005), (.55, .001), (.9, .003), (1, .012))]; b = R[-1].copy(); b[:, 1] -= .10; b[:, 2] -= .012; R.append(b)
    put("Sill", "Trim", loft(R, closed=False, out=Y))
    for i, s in ((0, 1), (-1, -1)): q = [r[i] for r in R]; P = np.array(q + [np.array([q[0][0], .72, q[0][2]])]); f = list(range(len(P))); put("Sill", "Trim", (P, [f if areas(P, [f])[0] @ X * s > 0 else f[::-1]]))


def channel(q, w=.010, d=.0065):
    """Dark strip under a shut line."""
    q = np.asarray(q); N = normal(q); t = unit_(np.gradient(q, axis=0)); o = unit_(np.cross(N, t)); put("Seam", "Dark", loft([q + o * w - N * d, q - o * w - N * d], closed=False, out=N[len(q) // 2]))


def edges(S):
    for k in ("door_f", "door_r", "hood_s", "lid_s", "lid_r", "lid_d", "q", "fb", "lid_f", "post_f", "lamp_h", "grille_t", "hood_b"): channel(S[k])
    for k, m, hub in (("arch_f", "Paint", (WB, 0, .34)), ("arch_f2", "Paint", (WB, 0, .34)), ("arch_r", "Paint", (0, 0, .34)), ("arch_r2", "Paint", (0, 0, .34))):          # arch lips, turned in
        q = S[k]; P = np.concatenate([q, q - normal(q) * .030]); n = len(q); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Arch", m, (P, [f if a @ (hub - P[f].mean(0) * (1, 0, 1)) > 0 else f[::-1] for f, a in zip(F, areas(P, F))]))
    q = S["chin"]; P = np.concatenate([q, q * (1, .97, 1) + (-.06, 0, .012)]); n = len(q); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Under", "Paint", (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, areas(P, F))]))
    # air dam under the nose, floor, wheel wells, dark core
    a = across(S["chin"][::-1]) * (1, .96, 1) + (-.20, 0, .012); put("Under", "Trim", loft([a, a * (1, 1, 0) + (-.03, 0, .160)], closed=False, out=X), 1)
    P = [(3.45, .62, .160), (3.20, .66, .160), (2.30, .62, .175), (.45, .62, .190), (-.40, .62, .200), (-.95, .62, .215), (-1.05, .40, .215)]; P = np.array(P + [(x, -y, z) for x, y, z in P[::-1]]); n = len(P) // 2; F = [[i, i + 1, 2 * n - 2 - i, 2 * n - 1 - i] for i in range(n - 1)]; put("Under", "Dark", (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, areas(P, F))]), 1)
    for x, r in ((WB - .01, .415), (.0, .425)):
        a = np.radians(np.linspace(-18, 200, 16)); n = 16; P = np.array([(x + r * math.cos(t), y, .345 + r * math.sin(t)) for y in (.55, .93) for t in a]); h = np.array([x, 0, .345]); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Well", "Dark", (P, [f if a_ @ (h - P[f].mean(0) * (1, 0, 1)) > 0 else f[::-1] for f, a_ in zip(F, areas(P, F))])); f = list(range(n)); put("Well", "Dark", (P[:n], [f if areas(P[:n], [f])[0][1] > 0 else f[::-1]]))
    for a, b in (((2.60, -.50, .20), (3.40, .50, .70)), ((-.90, -.50, .30), (-.45, .50, .95))): x, y, z = zip(a, b); put("Core", "Dark", (np.array([(x[i & 1], y[i >> 1 & 1], z[i >> 2 & 1]) for i in range(8)]), [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]), 1)


# ---------------------------------------------------------------- wheels
SEG, WRAP = 56, 4
TREAD = [(.108, .2460), (.1240, .2560), (.1330, .2820), (.1345, .3080), (.1300, .3265), (.1180, .3385), (.075, .3470), (-.075, .3470), (-.1180, .3385), (-.1320, .3000), (-.108, .2460)]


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
    y, r = np.array(TREAD).T; s = np.r_[0, np.cumsum(np.hypot(np.diff(y), np.diff(r)))]; v = s / s[-1]; L = s[-1]; vr = (np.arange(S) + .5) / S; Y = np.interp(vr, v, y)[:, None]; R_ = np.interp(vr, v, r)[:, None]; aY = np.abs(Y); u = ((np.arange(S) + .5) / S)[None]; n = SEG // WRAP // 2; sm = T.smooth; arc = 2 * np.pi * .3460 / WRAP; H = np.zeros((S, S))
    zig = .0025 * np.abs(((u * 18) % 1) * 2 - 1) - .00125; gr = np.zeros((S, S))
    for c, w in ((.024, .0045), (.062, .0045)): gr = np.maximum(gr, 1 - sm(np.abs(aY - c + zig), w * .75, w * 1.15))
    slit = lambda per, sl, a, b, at=0.0: 1 - sm(np.abs(((u * per + at + sl * Y / .03) % 1) - .5) / per * arc, a, b)                   # cuts across the tread, per of them in one wrap
    top_ = aY < .098; a = slit(18, .35, .0010, .0022) * (aY > .030) * (aY < .063); b = slit(18, -.35, .0008, .0018) * (aY < .022); sh = slit(n * 3, .12, .0014, .0030, .75) * (aY > .074) * (R_ > .326); fine = slit(n * 3, .12, .0005, .0012, .25) * (aY > .076) * (aY < .112) * (R_ > .331)
    H -= 5.0 * gr + 1.6 * a + 1.2 * b + 3.2 * sh + .9 * fine; side_ = (R_ < .318) * np.ones((1, S)); rib = lambda p, q, h: h * sm(R_, p - .0007, p + .0007) * (1 - sm(R_, q - .0007, q + .0007)) * side_; H += rib(.2470, .2505, .9) + rib(.2540, .2555, .6) + rib(.3000, .3012, .5) + rib(.3050, .3062, .5) + (((u * 160) % 1) < .5) * rib(.3090, .3140, .4)
    def text(t, h, x, rr): q = T.subdivide(T.text_segs(t, h, x, rr, bold=0.0, tracking=.06)[0], .001); return T.fill(np.stack([q[..., 0] / (.290 * 2 * np.pi / WRAP) * S, np.interp(q[..., 1], r[:5], v[:5]) * S], -1), S, S, 2)
    tx = np.maximum(text("HALVORA PURSUIT", .0150, .030, .2880), text("P275/40R19 101W", .0080, .055, .2650)); H += .9 * T.blur(tx, .8) + T.fnoise(S, S, 1.0, 3) * .05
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
def alloy():
    """19 inch pursuit alloy in satin black: five split spokes dished toward the rim, lip, hub with five nuts, rotor and caliper behind."""
    U = np.array([0, 1.0, 0]); e = (np.array([1.0, 0, 0]), np.array([0, 0, 1.0])); G = []
    def at(t, r, y, w): return np.array([r * math.cos(t) - w * math.sin(t), y, r * math.sin(t) + w * math.cos(t)])
    for k in range(5):
        c = k * 2 * np.pi / 5 + np.pi / 2
        for s in (-1, 1):
            R = []
            for r in np.linspace(.062, .236, 7):
                f = (r - .062) / .174; t = c + s * (.045 + .085 * f ** .9); w = .0135 - .0045 * f; yf = .090 - .034 * f ** 1.3; yb = yf - .030 + .010 * f
                R.append(np.array([at(t, r, yb, -w), at(t, r, yf - .002, -w * .92), at(t, r, yf, -w * .70), at(t, r, yf, w * .70), at(t, r, yf - .002, w * .92), at(t, r, yb, w)]))
            G.append(loft(R, caps=True))
    o_ = lambda y, r, m=30: oval((0, y, 0), *e, r, r, m)
    hub = loft([o_(.060, .072), o_(.086, .070), o_(.092, .064), o_(.094, .050), o_(.094, .036)], out=U, cap=True); G.append(hub)
    lip = loft([o_(.040, .2330), o_(.0640, .2350), o_(.1080, .2385), o_(.1150, .2450), o_(.1170, .2510), o_(.1120, .2545), o_(.1040, .2470)], out=U)
    cap_ = [loft([o_(.093, .030, 16), o_(.0985, .028, 16), o_(.1000, .020, 16)], out=U, cap=True)]
    for i in range(5): a = 2 * np.pi * (i + .5) / 5 + np.pi / 2; c = np.array([math.cos(a) * .046, 0, math.sin(a) * .046]); cap_.append(loft([oval(c + U * y, *e, r, r, 6) for y, r in ((.090, .0105), (.0985, .0095), (.1010, .0055))], out=U, cap=True))
    barrel = loft([o_(.104, .2320, 24), o_(-.100, .2320, 24)], out=-U); back = loft([o_(-.100, .2330, 20), o_(-.070, .2000, 20)], out=-U, cap=True); rotor = loft([o_(.012, .190, 24), o_(.020, .070, 24)], out=U)
    a0, a1 = np.radians(18), np.radians(62); cal = []
    for y in (.000, .046): cal.append(np.array([(r * math.cos(a), y + (.004 if r == .215 else 0), r * math.sin(a)) for a, r in ((a0, .150), (a1, .150), (a1, .215), (a0, .215))]))
    calip = loft(cal, out=U, cap=True, caps=True) if False else loft(cal, caps=True)
    return {"Steel": G + [lip], "WheelCap": cap_, "Dark": [barrel, back, rotor], "Trim": [calip]}


def wheels():
    V, F, U = tire(); nm, co = tire_maps(); mapped(mat("Tire"), image("Saber_Tire_Normal", nm), image("Saber_Tire_Color", co, True)); Wt = {}
    for k, gs in alloy().items(): o = obj("Wheel_" + k, *join2(*gs), None, k); o.data.set_sharp_from_angle(angle=math.radians(40)); Wt["Wheel_" + k] = o.data; bpy.data.objects.remove(o)
    k = 6 * SEG; fl = areas(V, F[k:k + 1])[0] @ (V[F[k][0]] * (1, 0, 1)) < 0; o = obj("Tire", V, [f[::-1] for f in F] if fl else F, None, "Tire"); me = o.data; uv = me.uv_layers.new(name="UV"); uv.data.foreach_set("uv", np.array([c for q in U for c in (q[::-1] if fl else q)], np.float32).ravel()); Wt["Tire"] = me; bpy.data.objects.remove(o)
    for nm, x, t in (("F", WB, TRACK_F / 2), ("R", 0, TRACK_R / 2)):
        for sd, s in (("L", 1), ("R", -1)):                                  # the right side is turned half round, not mirrored, so lettering reads
            for k, me in Wt.items(): o = bpy.data.objects.new(k + "_" + nm + sd, me); COL.objects.link(o); o.location = (x, s * t, TIRE_R); o.rotation_euler = (0, math.radians(18 if nm == "F" else 47), 0 if s > 0 else math.pi)


# ---------------------------------------------------------------- build
PARTS = []


def build(save=None, gear=True):
    global COL, GEAR; GEAR = gear
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear(); GEO.clear(); FACTS.clear(); COL = bpy.data.collections.new("DantonSaber"); bpy.context.scene.collection.children.link(COL); S = lines(); skins = {}; PARTS[:] = panels(S)
    for p in PARTS:
        if p.name.startswith("Lamp"): skins[p.name] = (p.P, p.F); continue
        P, F, N = p.whole(); (obj if p.centre else both)(p.name, P, F, N, p.mat)
    front(S, skins); rear(S, skins); greenhouse(S); rocker(S); edges(S)
    if gear: import danton_saber_gear as E; E.fit(globals(), S)                # police gear, cabin, livery sheets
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


ORTHO = {"ortho_side": ((1.28, 14, .78), (0, -1, 0), 5.6, (2000, 760)), "ortho_front": ((16, 0, .78), (-1, 0, 0), 2.35, (1200, 900)), "ortho_rear": ((-14, 0, .78), (1, 0, 0), 2.35, (1200, 900)), "ortho_top": ((1.28, 0, 14), (0, 0, -1), 5.6, (2000, 860))}
VIEWS = {"front34": ((8.3, 5.2, 1.65), (1.58, 0, .70), 62, (1700, 950)), "rear34": ((-5.6, 5.4, 1.75), (1.0, 0, .72), 62, (1700, 950)), "side": ((1.28, 14, 1.0), (1.28, 0, .78), 88, (1900, 760)), "front": ((12.5, 0, 1.25), (2, 0, .76), 150, (1500, 1050)), "rear": ((-10, 0, 1.25), (0, 0, .76), 150, (1500, 1050)),
         "lamp_close": ((6.6, 2.6, 1.15), (3.55, .56, .68), 135, (1600, 1000)), "tail_close": ((-3.6, 2.3, 1.3), (-.95, .50, .90), 110, (1600, 1000)), "wheel_close": ((4.3, 3.4, .75), (WB, .85, .37), 115, (1300, 1100)), "glass_close": ((3.9, 4.6, 1.75), (1.5, .75, 1.15), 80, (1600, 950)), "hood": ((7.0, 1.9, 2.5), (3.0, 0, .92), 70, (1500, 900)), "top": ((-4.2, 3.4, 3.9), (.6, 0, 1.2), 60, (1500, 900)), "doors": ((1.3, 5.2, 1.2), (1.2, .8, .70), 55, (1600, 900)), "quarter": ((-2.9, 3.6, 1.45), (-.35, .7, .85), 62, (1500, 900)), "nose_low": ((7.2, 1.2, .55), (3.6, .15, .5), 75, (1500, 900))}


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
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["build"]; here = os.path.join(HERE, "danton_saber.blend"); out = os.path.join(HERE, "..", "..", "docs", "previews", "mustang"); flags = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    build(here if a[0] == "build" else None, "--nogear" not in flags); print("TRIANGLES", sum(FACTS.values())); print("PARTS", sorted(((v, k) for k, v in FACTS.items()), reverse=True)[:60])
    if a[0] == "render":                                                     # render <folder or -> clay|gloss|zebra view ...
        cam = stage(a[2] == "gloss"); folder = out if a[1] == "-" else a[1]; os.makedirs(folder, exist_ok=True); tag = next((v[6:] for v in flags if v.startswith("--tag=")), "")
        if a[2] == "gloss": b = shader(mat("Paint")); b.inputs["Base Color"].default_value = (.006, .006, .007, 1); b.inputs["Roughness"].default_value = .06; b.inputs["Coat Weight"].default_value = .5; b.inputs["Coat Roughness"].default_value = .02
        if a[2] == "zebra":
            z = zebra()
            for o in COL.objects:
                if o.data.materials[0].name == "Paint" or o.name in ("Windshield", "Back_Glass"): o.data.materials[0] = z
        for n in a[3:] or ["front34", "rear34", "side", "front", "lamp_close"]: shoot(cam, n, os.path.abspath(os.path.join(folder, tag + n + "_" + a[2] + ".jpg")), float(next((v[8:] for v in flags if v.startswith("--scale=")), 1)))


if __name__ == "__main__": main()
