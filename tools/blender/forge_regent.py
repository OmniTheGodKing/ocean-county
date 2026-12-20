"""Forge Regent Interceptor: original police sedan in the proportions of a 2013 to 2019 Ford Police Interceptor Sedan. Bare body: no livery, police gear or cabin.

Same method as danton_mesa_v3.py (its helpers are copied here, none of its shapes):
  1. MASTER SURFACES. A few cubic B-spline sheets (side wall, greenhouse, body top, cabin top, nose, tail), joined by curvature-continuous fillets.
  2. FEATURE LINES. Seams, arch lips, window, lamp and grille openings are curves on that surface, measured off solved photos.
  3. PANELS. Each panel is the area between its feature lines, filled with points on the surface (more where it bends), so openings are part
     of the mesh. Every vertex sits on the master surface and carries its normal. No booleans.
  4. Panel edges are pulled back 2 mm: gaps are real, over a dark channel.
x forward from the rear axle, y left, z up, metres, ground at 0.
  blender -b --factory-startup --python tools/blender/forge_regent.py -- build
  blender -b --factory-startup --python tools/blender/forge_regent.py -- render <folder or -> clay|gloss|zebra [view ...]
"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)

# Published: 202.9 x 76.2 x 61.3 in, wheelbase 112.9, track 65.3 / 65.5, tire P245/55R18 on an 18 x 8 steel wheel
LENGTH, WIDTH, HEIGHT, WB, TRACK_F, TRACK_R, TIRE_R = 5.154, 1.935, 1.557, 2.868, 1.659, 1.664, .3635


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


SX = [-1.4, -1.0, -.7, -.35, 0, .35, .8, 1.3, 1.8, 2.35, 2.87, 3.2, 3.5, 3.9]
WALL = Net(SX, [.15, .28, .36, .44, .58, .72, .86, .95, 1.07, 1.20], [
    [.78, .850, .885, .905, .900, .900, .900, .900, .900, .900, .900, .880, .84, .77],
    [.80, .870, .905, .925, .930, .930, .935, .937, .940, .940, .930, .900, .855, .78],
    [.80, .875, .910, .933, .938, .935, .935, .936, .937, .937, .936, .905, .860, .785],
    [.80, .880, .920, .950, .952, .932, .927, .927, .929, .936, .952, .922, .875, .79],
    [.795, .878, .920, .954, .958, .938, .928, .927, .930, .938, .957, .928, .878, .79],
    [.785, .868, .910, .950, .956, .940, .924, .921, .924, .934, .950, .922, .872, .77],
    [.760, .840, .886, .923, .932, .922, .913, .909, .909, .912, .916, .888, .835, .74],
    [.735, .805, .852, .890, .898, .893, .888, .882, .878, .873, .865, .825, .770, .69],
    [.690, .755, .800, .840, .845, .846, .848, .850, .845, .815, .795, .755, .700, .62],
    [.610, .675, .720, .755, .765, .766, .772, .776, .768, .730, .700, .655, .600, .52]])
GH = Net([-1.3, -.9, -.5, -.1, .15, .6, 1.2, 1.8, 2.35, 2.9], [.95, 1.07, 1.13, 1.22, 1.32, 1.43, 1.56], [
    [.74, .790, .835, .880, .900, .912, .915, .912, .885, .80],
    [.69, .740, .785, .828, .842, .852, .850, .840, .808, .72],
    [.65, .705, .748, .785, .803, .822, .822, .808, .765, .68],
    [.60, .642, .680, .722, .750, .780, .782, .766, .705, .60],
    [.53, .568, .606, .647, .682, .722, .726, .702, .628, .50],
    [.44, .475, .515, .564, .600, .650, .655, .625, .535, .38],
    [.33, .360, .395, .440, .475, .530, .537, .500, .400, .26]])
CAB = Line([(-1.1, 1.02), (-.64, 1.195), (-.465, 1.262), (-.313, 1.325), (-.161, 1.383), (.0, 1.433), (.174, 1.482), (.356, 1.521), (.6, 1.546), (.9, 1.553), (1.2, 1.546), (1.50, 1.522), (1.70, 1.490), (1.847, 1.446), (1.952, 1.397), (2.102, 1.321), (2.252, 1.242), (2.401, 1.165), (2.55, 1.088), (2.9, .905), (3.3, .70)])
BODY = Line([(-1.4, 1.178), (-1.076, 1.184), (-.92, 1.190), (-.64, 1.195), (-.33, 1.192), (.12, 1.180), (.5, 1.171), (.96, 1.153), (1.4, 1.126), (1.79, 1.100), (2.1, 1.080), (2.3, 1.074), (2.5, 1.079), (2.709, 1.070), (2.85, 1.055), (2.998, 1.035), (3.15, 1.011), (3.295, .983), (3.444, .947), (3.593, .900), (3.70, .852), (3.80, .790), (3.95, .67)])
BEV = Line([(2.2, .68), (2.5, .655), (2.75, .615), (3.0, .570), (3.3, .505), (3.5, .455), (3.75, .405), (4.0, .36)])
NY, NZ = [0, .2, .35, .48, .60, .72, .82, .90, 1.0], [.12, .22, .32, .42, .52, .62, .70, .76, .82, .90, 1.0]
_hi, _lo = np.array([0, .020, .070, .140, .210, .305, .425, .570, .90]), np.array([0, .015, .045, .085, .145, .225, .335, .480, .80])
NOSE = Net(NY, NZ, [c - (_lo * (1 - t) + _hi * t) for c, t in zip([3.790, 3.838, 3.857, 3.857, 3.853, 3.846, 3.826, 3.796, 3.745, 3.650, 3.50], [0, 0, 0, .15, .35, .6, .85, 1, 1, 1, 1])])
TY, TZ = [0, .25, .42, .58, .70, .80, .88, 1.0], [.15, .30, .41, .51, .61, .68, .72, .79, .875, .972, 1.078, 1.163, 1.25]
_t = np.array([0, .035, .095, .185, .265, .385, .550, .95])
TAIL = Net(TY, TZ, [c + _t for c in (-1.14, -1.262, -1.290, -1.297, -1.297, -1.293, -1.284, -1.256, -1.222, -1.176, -1.118, -1.093, -1.085)])
for _n in (NOSE, TAIL): _n.c[:, 0] = _n.c[:, 1] = _n.c[:, :2].mean(1)                                       # level across the centreline, so the halves meet without a point
SILL = Line([(0, .48), (.5, .465), (1.3, .428), (2.3, .398), (3, .37)])                             # the doors kick out again below this line
CREASE = Line([(-.9, .918), (-.2, .918), (.242, .909), (.687, .897), (1.24, .877), (1.79, .853), (2.362, .822), (3.0, .79)])
ARCH = {"f": (2.858, .350, [(-30, .440), (-8, .418), (10, .402), (40, .396), (70, .392), (90, .392), (110, .392), (140, .398), (165, .414), (185, .437), (205, .46)]),
        "r": (.004, .350, [(-30, .450), (-8, .425), (10, .405), (40, .412), (70, .417), (90, .418), (110, .412), (140, .404), (165, .418), (185, .442), (205, .46)])}
ARCH = {k: (x, z, Line(p)) for k, (x, z, p) in ARCH.items()}                       # centre and radius by angle from straight ahead


def off_arch(k, x, z):
    """Distance outside the wheel opening."""
    cx, cz, r = ARCH[k]; a = np.degrees(np.arctan2(z - cz, x - cx)); a = np.where(a < -90, a + 360, a); return np.hypot(x - cx, z - cz) - r(np.clip(a, -30, 205))


def flare(x, z):
    """Raised band round the wheel openings, crisp on its outer edge."""
    o = 0
    for k, w in (("f", .012), ("r", .007)): d = off_arch(k, x, z); w, t = .053, w; o = o + t * (1 - step(d, w - .024, w + .052)) * step(z, .22, .40)
    return o


def side(x, z):
    d = ledge(z, CREASE(x), .042, .03, .20) * (step(x, .05, .55) * (1 - step(x, 2.30, 2.75)) + step(x, -.74, -.55) * (1 - step(x, -.36, -.18)))
    return WALL(x, z) + .010 * (1 - step(z, .62, 1.0)) * step(x, 1.2, 2.4) + .007 * (1 - step(z, SILL(x) - .045, SILL(x) + .012)) * step(x, .30, .70) * (1 - step(x, 2.15, 2.50)) - .0115 * d + flare(x, z)


def top(x, y):
    q = x + .45 * y * y * step(x, 2.6, 3.5); h = BODY(q) - .055 * y * y; b = BEV(x); zb = BODY(x + .45 * b * b * step(x, 2.6, 3.5)) - .055 * b * b
    g = step(x, 2.35, 2.75); return smin(h, zb - .29 * (y - b), .013) * g + (h - .035 * y * y * (1 - step(x, -.4, .2))) * (1 - g)


def cab(x, y):
    x, y = np.asarray(x, float), np.abs(np.asarray(y, float)); w = step(x, .7, 1.7); return CAB(x + (.38 * w - .30 * (1 - step(x, -.1, .7))) * y * y) - .075 * y * y


def snout(y, z):
    """Nose with the police lower fascia: the middle section stands proud of the corners along a slanted edge."""
    e = .504 - .87 * (z - .234); return NOSE(y, z) - .012 * step(y - e, -.012, .062) * (1 - step(z, .36, .46)) * (1 - step(y, .60, .84))


def unit(f, a, b, e=1e-3):
    """f(a, b) and the factor that turns a height error into a distance."""
    w = f(a, b); return w, 1 / np.sqrt(1 + ((f(a + e, b) - w) / e) ** 2 + ((f(a, b + e) - w) / e) ** 2)



def field(p, below=False):
    """Distance-like value, negative inside: the body (side, top, nose, tail) joined with the cabin by fillets."""
    p = np.asarray(p, float); x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    w, k = unit(side, x, z); s = (y - w) * k
    T, k = unit(top, x, y); t = (z - T) * k
    f = smax(s, t, .030 + .082 * (1 - step(x, -.45, .10)) + .105 * step(x, 2.25, 2.75))
    w, k = unit(snout, np.minimum(y, 1.1), z); f = smax(f, (x - w) * k, .045)
    w, k = unit(TAIL, np.minimum(y, 1.1), z); f = smax(f, (w - x) * k, .042 + .033 * step(y, .55, .80))
    w, k = unit(cab, x, y); c = (z - w) * k
    w, k = unit(GH, np.clip(x, -1.6, 3.2), z); g = (y - w) * k
    if below: return f
    c = smax(smax(c, g, .072), T - .010 - z, .004)
    return smin(f, c, .010 + .060 * (1 - step(x, -.30, .05)))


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


# ---------------------------------------------------------------- feature lines, measured off the solved photos (x, y, z), then dropped on the body
J = dict(belt_f=(2.322, .852, .996), belt_b=(1.224, .850, 1.077), belt_r=(.112, .812, 1.121), tip=(-.052, .790, 1.136), sill_f=(2.424, .93, .287), door_f=(2.323, .93, .290), door_b=(1.294, .93, .318), door_r=(.485, .934, .351), sill_r=(.416, .938, .355),
         hood_r=(2.475, .785, 1.035), hood_l=(3.527, .632, .785), lamp_t=(3.200, .862, .824), lamp_i=(3.650, .494, .752), lamp_b=(3.250, .858, .735), grille=(3.678, .430, .770), arch_f=(3.101, .920, .666), bump_f=(3.262, .880, .236),
         arch_r=(-.199, .955, .715), trim_r=(-.433, .935, .421), lid_f=(-.520, .690, 1.160), lamp_s=(-.903, .648, 1.074), lamp_d=(-1.030, .575, .889), lamp_f=(-.862, .768, .886), lamp_u=(-.752, .775, 1.062), top_f=(1.800, .618, 1.392), top_r=(.150, .578, 1.405), glass_r=(-.492, .675, 1.168), pill_f=(2.425, .778, 1.042))


def notch(n=9, m=6):
    """Grid over the sculpted scoop in the bumper corner, (outer to inner, top to bottom), on the body."""
    a, b, c, d = (np.array(v) for v in ((3.430, .840, .438), (3.745, .500, .412), (3.742, .505, .402), (3.470, .805, .338))); u = np.linspace(0, 1, n)[None, :, None]; v = np.linspace(0, 1, m)[:, None, None]
    return land(((a * (1 - u) + b * u) * (1 - v) + (d * (1 - u) + c * u) * v).reshape(-1, 3)).reshape(m, n, 3)


def lines():
    """Every shut line and opening once, as a list of points that the panels on both sides share."""
    j = {k: land(np.array([v]))[0] for k, v in J.items()}; S = {"j": j}; e = 1e-9
    def put_(k, *p, a=None, b=None, f=seam, **kw): q = f(*p, **kw); q[0] = j[a] if a else q[0]; q[-1] = j[b] if b else q[-1]; S[k] = q
    s = lambda k: j[k]
    # doors
    put_("door_f", s("door_f"), (2.341, .935, .383), (2.355, .933, .521), (2.361, .931, .658), (2.363, .907, .794), (2.357, .897, .876), (2.342, .870, .945), s("belt_f"), a="door_f", b="belt_f", turn=3.5, far=.11)
    put_("door_b", s("door_b"), (1.291, .930, .398), (1.276, .928, .453), (1.270, .927, .500), (1.269, .923, .659), (1.266, .896, .865), (1.255, .881, .948), (1.239, .853, 1.031), s("belt_b"), a="door_b", b="belt_b", turn=3.5, far=.11)
    put_("post", s("belt_b"), (1.207, .772, 1.212), (1.192, .690, 1.355), (1.182, .620, 1.444), a="belt_b")
    put_("door_r", s("door_r"), (.474, .933, .426), (.437, .935, .537), (.384, .939, .634), (.328, .940, .700), (.245, .928, .791), (.188, .906, .896), (.144, .866, 1.006), (.121, .834, 1.076), s("belt_r"), a="door_r", b="belt_r", turn=3.5, far=.11)
    put_("belt_1", s("belt_f"), (2.069, .847, 1.013), (1.792, .844, 1.037), (1.515, .841, 1.058), s("belt_b"), a="belt_f", b="belt_b"); put_("belt_2", s("belt_b"), (.958, .827, 1.096), (.678, .820, 1.108), (.398, .814, 1.117), s("belt_r"), a="belt_b", b="belt_r")
    put_("sill_0", s("sill_f"), s("door_f"), a="sill_f", b="door_f", f=lambda *p: np.array(p)); put_("sill_1", s("door_f"), (2.064, .930, .298), (1.790, .931, .306), (1.55, .93, .312), s("door_b"), a="door_f", b="door_b"); put_("sill_2", s("door_b"), (.963, .930, .332), (.687, .930, .343), s("door_r"), a="door_b", b="door_r"); put_("sill_3", s("door_r"), s("sill_r"), a="door_r", b="sill_r", f=lambda *p: np.array(p))
    # outline of the side glass: round the back, along the top, down to the mirror
    put_("day_back", s("belt_r"), (.030, .808, 1.1185), (-.020, .806, 1.1195), (-.046, .797, 1.126), s("tip"), a="belt_r", b="tip")
    put_("day_top", s("tip"), (-.036, .765, 1.158), (.021, .742, 1.195), (.103, .722, 1.237), (.240, .688, 1.298), (.378, .660, 1.354), (.518, .638, 1.403), (.659, .628, 1.432), (.801, .624, 1.444), (1.0, .624, 1.447), (1.182, .624, 1.443), (1.370, .624, 1.436), (1.512, .620, 1.424), (1.654, .620, 1.404), (1.796, .632, 1.362), (1.937, .662, 1.299), (2.076, .705, 1.211), (2.159, .735, 1.155), (2.240, .776, 1.094), (2.300, .822, 1.030), s("belt_f"), a="tip", b="belt_f")
    # arches
    put_("arch_f", s("sill_f"), (2.441, .942, .370), (2.474, .943, .466), (2.529, .943, .562), (2.611, .942, .649), (2.693, .938, .701), (2.776, .933, .731), (2.858, .927, .742), (2.941, .922, .736), (3.023, .916, .711), s("arch_f"), a="sill_f", b="arch_f", far=.10)
    put_("arch_f2", s("arch_f"), (3.161, .913, .600), (3.217, .905, .517), (3.258, .895, .407), (3.272, .885, .300), s("bump_f"), a="arch_f", b="bump_f", far=.10)
    put_("arch_r", s("arch_r"), (-.114, .945, .745), (-.031, .943, .767), (.025, .943, .767), (.136, .944, .747), (.227, .945, .700), (.316, .944, .634), (.370, .942, .551), (.403, .940, .440), s("sill_r"), a="arch_r", b="sill_r", far=.10)
    put_("arch_r2", s("trim_r"), (-.395, .936, .510), (-.352, .941, .579), (-.281, .944, .662), s("arch_r"), a="trim_r", b="arch_r", far=.10)
    # hood, fender, lamp, grille
    put_("hood_s", s("hood_r"), (2.500, .818, 1.018), (2.560, .836, .990), (2.700, .828, .970), (2.850, .813, .955), (3.070, .778, .927), (3.220, .738, .902), (3.350, .697, .866), (3.450, .662, .826), s("hood_l"), a="hood_r", b="hood_l")
    put_("hood_b", (2.712, 0, 1.070), (2.695, .20, 1.066), (2.640, .42, 1.06), (2.555, .62, 1.05), s("hood_r"), b="hood_r"); S["hood_b"][0, 1] = 0
    put_("post_f", s("belt_f"), s("pill_f"), a="belt_f", b="pill_f"); put_("cowl_s", s("pill_f"), s("hood_r"), a="pill_f", b="hood_r", f=lambda *p: np.array(p))
    put_("lamp_o", s("lamp_t"), (3.330, .785, .807), (3.430, .710, .798), s("hood_l"), a="lamp_t", b="hood_l"); put_("lamp_h", s("hood_l"), (3.575, .582, .773), (3.612, .538, .764), s("lamp_i"), a="hood_l", b="lamp_i")
    put_("lamp_n", s("lamp_i"), (3.655, .512, .728), (3.652, .560, .677), (3.644, .588, .654), (3.634, .604, .650), (3.574, .672, .659), (3.447, .775, .680), (3.340, .835, .708), s("lamp_b"), a="lamp_i", b="lamp_b"); put_("lamp_e", s("lamp_b"), (3.212, .868, .762), (3.188, .872, .800), s("lamp_t"), a="lamp_b", b="lamp_t")
    put_("fb", s("lamp_b"), (3.192, .900, .676), s("arch_f"), a="lamp_b", b="arch_f", f=lambda *p: bent(p, .012))
    put_("bridge", s("lamp_i"), s("grille"), a="lamp_i", b="grille", f=lambda *p: np.array(p))
    put_("grille_t", s("grille"), (3.700, .345, .780), (3.735, .22, .785), (3.760, 0, .786), a="grille"); S["grille_t"][-1, 1] = 0
    S["grille_n"] = q = bent([s("grille"), (3.695, .500, .680), (3.765, .395, .532), (3.80, .24, .516), (3.849, 0, .512)], .034); q[0] = j["grille"]; q[-1, 1] = 0
    # tail: lid, lamps, bumper
    put_("lid_f", (-.655, 0, 1.196), (-.645, .25, 1.19), (-.600, .48, 1.18), (-.545, .63, 1.17), s("lid_f"), b="lid_f"); S["lid_f"][0, 1] = 0; put_("shelf", s("glass_r"), s("lid_f"), a="glass_r", b="lid_f", f=lambda *p: np.array(p))
    S["lid_s"] = q = bent([s("lid_f"), (-.700, .688, 1.150), (-.860, .664, 1.128), s("lamp_s")], .03); q[0], q[-1] = j["lid_f"], j["lamp_s"]
    put_("tl_split", s("lamp_s"), (-.968, .612, .980), s("lamp_d"), a="lamp_s", b="lamp_d"); S["tl_in"] = q = bent([s("lamp_s"), (-.990, .500, 1.075), (-1.125, .370, .893), s("lamp_d")], .030); q[0], q[-1] = j["lamp_s"], j["lamp_d"]
    S["tl_out"] = q = bent([s("lamp_s"), s("lamp_u"), s("lamp_f"), s("lamp_d")], .016); q[0], q[-1] = j["lamp_s"], j["lamp_d"]; k = int(np.argmin(np.linalg.norm(q - j["lamp_f"], axis=1))); u = int(np.argmin(np.linalg.norm(q - j["lamp_u"], axis=1))); S["tl_k"] = k
    S["lid_d"] = q = bent([s("lamp_d"), (-1.152, .498, .728), (-1.275, 0, .728)], .085); q[0] = j["lamp_d"]; q[-1, 1] = 0
    S["q"] = bent([S["tl_out"][k], (-.935, .765, .752), (-.720, .862, .744), s("arch_r")], .03); S["q"][0], S["q"][-1] = S["tl_out"][k], j["arch_r"]
    put_("trim", s("trim_r"), (-.720, .862, .450), (-.880, .785, .466), (-.992, .717, .490), (-1.048, .662, .518), (-1.085, .615, .533), (-1.180, .42, .540), (-1.245, .182, .541), a="trim_r")
    S["plate"] = bent([S["trim"][-1], (-1.245, .182, .574), (-1.268, 0, .575)], .008); S["plate"][0] = S["trim"][-1]; S["plate"][-1, 1] = 0; S["plate_v"] = bent([S["trim"][-1], (-1.245, .182, .397), (-1.262, 0, .396)], .008); S["plate_v"][0] = S["trim"][-1]; S["plate_v"][-1, 1] = 0
    S["val"] = np.concatenate([seam((-.459, .910, .250), (-.546, .890, .255), (-.700, .84, .277), (-.830, .78, .290), (-.95, .70, .296)), from_rear(.607 + .078 * np.cos(np.linspace(0, np.pi, 13)), .333 + .078 * np.sin(np.linspace(0, np.pi, 13))), bent([(-1.14, .50, .318), (-1.17, .425, .318), (-1.185, .385, .345), (-1.26, 0, .350)], .03)]); S["val"][-1, 1] = 0
    S["arch_v"] = np.array([S["val"][0], land(np.array([(-.449, .92, .335)]))[0], j["trim_r"]])
    put_("chin", s("bump_f"), (3.432, .820, .232), (3.604, .705, .231), (3.735, .50, .234), (3.800, .30, .236), (3.835, 0, .238), a="bump_f"); S["chin"][-1, 1] = 0
    S["intake"] = q = bent([(3.850, 0, .392), (3.795, .372, .388), (3.785, .378, .282), (3.835, 0, .282)], .012); q[0, 1] = q[-1, 1] = 0
    S["notch"] = notch(); S["fog"] = np.concatenate([S["notch"][0, :-1], S["notch"][:-1, -1], S["notch"][-1, :0:-1], S["notch"][:0:-1, 0]])
    S["vent"] = bent([(2.612, .92, .794), (2.500, .915, .815), (2.372, .912, .822), (2.372, .916, .745), (2.504, .920, .750)], .016, True)[:-1]
    # side panes
    S["pane_f"] = bent([(2.150, .84, 1.030), (2.075, .71, 1.190), (1.936, .672, 1.274), (1.795, .650, 1.338), (1.654, .640, 1.379), (1.513, .638, 1.401), (1.263, .638, 1.413), (1.323, .834, 1.087)], .012, True, far=.12)[:-1]
    S["pane_r"] = bent([(1.112, .638, 1.420), (.803, .638, 1.421), (.660, .638, 1.411), (.519, .645, 1.386), (.541, .814, 1.125), (1.126, .830, 1.098)], .010, True, far=.12)[:-1]; S["pane_q"] = bent([(.490, .655, 1.375), (.380, .675, 1.333), (.242, .708, 1.272), (.145, .729, 1.226), (.172, .808, 1.131), (.513, .814, 1.125)], .010, True, far=.12)[:-1]
    for k, x0, z0 in (("cup_f", 1.466, .940), ("cup_r", .361, .972)): S[k] = land(oval(from_side(x0, z0), np.array([1.0, 0, -.02]), np.array([0, 0, 1.0]), .050, .046, 14))
    # cabin top
    put_("ditch", s("top_f"), (1.60, .612, 1.437), (1.30, .606, 1.473), (.90, .600, 1.482), (.50, .592, 1.462), s("top_r"), a="top_f", b="top_r"); put_("ws_t", (1.930, 0, 1.40), (1.912, .25, 1.40), (1.862, .45, 1.395), s("top_f"), b="top_f"); S["ws_t"][0, 1] = 0; put_("rg_t", (.065, 0, 1.448), (.080, .25, 1.442), (.112, .45, 1.425), s("top_r"), b="top_r"); S["rg_t"][0, 1] = 0
    put_("pillar_f", s("pill_f"), (2.275, .742, 1.130), (2.115, .705, 1.222), (1.950, .660, 1.315), s("top_f"), a="pill_f", b="top_f"); put_("pillar_r", s("top_r"), (-.020, .603, 1.342), (-.200, .632, 1.277), (-.350, .655, 1.222), s("glass_r"), a="top_r", b="glass_r")
    return S


def raised(q, d): N = normal(q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(w[:, 2:]); return q + w * d


def flat_glass(p, e=1e-3): x, z = p[:, 0], p[:, 2]; w = GH(x, z); return unit_(np.stack([-(GH(x + e, z) - w) / e, w * 0 + 1, -(GH(x, z + e) - w) / e], 1))          # the side glass without the fillet at its foot


rv = lambda q: q[::-1]
def mid(a, b, n): t = np.linspace(0, 1, n + 2)[1:-1, None]; return np.asarray(a) * (1 - t) + np.asarray(b) * t
def middle(a, b, n, on=None): q = mid(a, b, n); q = land(q) if on is None else on(q); q[:, 1] = 0; return q                  # points up the centreline between two ends


def crease_line(x0, x1, dz, n=9): x = np.linspace(x0, x1, n); return from_side(x, CREASE(x) + dz)
def flare_line(k, a0, a1, d, n=12): cx, cz, r = ARCH[k]; a = np.radians(np.linspace(a0, a1, n)); q = r(np.degrees(a)) + d; return from_side(cx + q * np.cos(a), cz + q * np.sin(a))


def belly(x0, x1, n): return [crease_line(x0, x1, d, n) for d in (.020, -.006, -.034, -.066)] + [from_side(np.linspace(x0, x1, n), SILL(np.linspace(x0, x1, n)) + d) for d in (.012, -.016, -.046)]
def lip_rows(y0, y1, n):
    """Rows either side of the edge where the lid turns down."""
    y = np.linspace(y0, y1, n); x = TAIL(y, y * 0 + 1.16); z = top(x, y); c = np.stack([x, y, z], 1); return [land(c + d) for d in ((.046, 0, 0), (.020, 0, 0), (0, 0, 0), (0, 0, -.020), (0, 0, -.046))]
def shoulder(x0, x1, n=8):
    """Rows either side of the edge over the rear wheel."""
    x = np.linspace(x0, x1, n); z = top(x, side(x, x * 0 + 1.15)); y = side(x, z); c = np.stack([x, y, z], 1); return [land(c + d) for d in ((0, -.034, 0), (0, -.012, 0), (0, 0, -.012), (0, 0, -.034))]


def panels(S):
    out = []; add = lambda *a, **k: out.append(Panel(*a, **k)); on_glass_ = lambda d: (lambda q: on_cab[0](q))
    add("Door_Front", "Paint", run(S["door_f"], S["belt_1"], rv(S["door_b"]), rv(S["sill_1"])), SIDE_ON, (.14, .085), holes=[S["cup_f"]], lines=belly(2.36, 1.24, 10), nrm=shell)
    add("Door_Rear", "Paint", run(S["door_b"], S["belt_2"], rv(S["door_r"]), rv(S["sill_2"])), SIDE_ON, (.14, .085), holes=[S["cup_r"]], lines=belly(1.30, .12, 10), nrm=shell)
    add("Quarter", "Paint", run(S["door_r"], S["day_back"], S["day_top"], S["post_f"], S["pillar_f"], S["ditch"], S["pillar_r"], S["shelf"], S["lid_s"], S["tl_out"][:S["tl_k"] + 1], S["q"], S["arch_r"], rv(S["sill_3"])), Flat((0, -1, -.45)), (.12, .09), lines=[flare_line("r", 45, 112, d, 12) for d in (.036, .062, .092)] + [crease_line(-.62, -.26, d, 5) for d in (.016, -.012, -.046)] + shoulder(-.12, -.80) + lip_rows(.690, .770, 3), turn=.75, least=.017)
    add("Fender", "Paint", run(S["door_f"], S["post_f"], S["cowl_s"], S["hood_s"], rv(S["lamp_o"]), rv(S["lamp_e"]), S["fb"], rv(S["arch_f"]), S["sill_0"]), Flat((-.25, -1, -.55)), (.11, .08), holes=[S["vent"]], lines=[flare_line("f", 50, 150, d, 15) for d in (.034, .060, .090)], turn=.75, least=.017)
    c = middle(S["grille_t"][-1], S["hood_b"][0], 9); add("Hood", "Paint", run(S["hood_s"], S["lamp_h"], S["bridge"], S["grille_t"], c, S["hood_b"]), Flat((-.35, 0, -1), (0, 1, 0)), (.12, .09), centre=True, lines=[from_top(np.linspace(2.62, 3.62, 10), BEV(np.linspace(2.62, 3.62, 10)) + d) for d in (-.016, 0, .016)], turn=.95)
    c = middle(S["rg_t"][0], S["ws_t"][0], 10); add("Roof", "Paint", run(S["ws_t"], S["ditch"], rv(S["rg_t"]), c), ABOVE, (.17, .13), centre=True, turn=1.8)
    c = middle(S["lid_d"][-1], S["lid_f"][0], 11); e = np.concatenate(lip_rows(0, 0, 1)); e[:, 1] = 0; c = np.concatenate([e, c[np.linalg.norm(c[:, None] - e, axis=2).min(1) > .03]]); c = c[np.argsort(c[:, 0] * .3 - c[:, 2] * -.95)]; add("Trunk", "Paint", run(S["lid_f"], S["lid_s"], S["tl_in"], S["lid_d"], c), Flat((.8, 0, -.7), (0, 1, 0)), (.14, .08), centre=True, lines=lip_rows(0, .625, 8), turn=.95)
    c = middle(S["plate"][-1], S["lid_d"][-1], 3); add("Bumper_Rear", "Paint", run(S["lid_d"], c[::-1], rv(S["plate"]), rv(S["trim"]), S["arch_r2"], rv(S["q"]), S["tl_out"][S["tl_k"]:]), Round(0, -1), (.12, .07), centre=True, turn=1.3, lines=[flare_line("r", 136, 158, d, 4) for d in (.036, .062, .092)])
    c = middle(S["val"][-1], S["plate_v"][-1], 1); add("Valance_Rear", "Trim", run(S["trim"], S["plate_v"], c[::-1], rv(S["val"]), S["arch_v"]), Round(0, -1), (.14, .09), centre=True, turn=3.5)
    c1, c2 = middle(S["intake"][0], S["grille_n"][-1], 2), middle(S["chin"][-1], S["intake"][-1], 1)
    add("Bumper_Front", "Paint", run(S["bridge"], S["grille_n"], c1[::-1], S["intake"], c2[::-1], rv(S["chin"]), rv(S["arch_f2"]), rv(S["fb"]), rv(S["lamp_n"])), Round(2.7, 1), (.11, .07), holes=[S["fog"]], centre=True, turn=1.2, lines=[flare_line("f", 6, 30, d, 4) for d in (.034, .060, .090)] + [from_front(.504 - .87 * (np.linspace(.250, .440, 6) - .234) + d, np.linspace(.250, .440, 6)) for d in (-.014, .025, .064)])
    q = Panel("Lamp_Head", "Lens", run(S["lamp_o"], S["lamp_h"], S["lamp_n"], S["lamp_e"]), Flat((-1, -.75, -.2)), (.10, .07), gap=.003, turn=3); out.append(q); out.append(Panel("Lamp_Side", "Lens", run(S["tl_out"], rv(S["tl_split"])), Flat((.6, -1, 0)), (.10, .07), gap=.003, turn=3.5)); out.append(Panel("Lamp_Lid", "Lens", run(S["tl_in"], rv(S["tl_split"])), Flat((1, 0, 0)), (.10, .07), gap=.003, turn=3.5))
    day = run(S["belt_1"], S["belt_2"], S["day_back"], S["day_top"]); add("Window_Frame", "Black", day, Flat((0, -1, -.45)), (.2, .2), holes=[S["pane_f"], S["pane_r"], S["pane_q"]], lines=[land(raised(S[k], d)) for k in ("belt_1", "belt_2") for d in (.006, .016)], sink=.004, gap=.004, turn=5, least=.02, nrm=flat_glass)
    for k, n in (("pane_f", "Glass_Front"), ("pane_r", "Glass_Rear"), ("pane_q", "Glass_Quarter")): add(n, "Glass", S[k], Flat((0, -1, -.45)), (.2, .14), sink=.006, gap=-.004, turn=3, nrm=flat_glass)
    cabn = on_cab[1]; rim = S["pillar_f"]; n = 9; yy = np.linspace(0, 1, n); wb = np.stack([2.648 - .38 * (yy * .762) ** 2, yy * .762, yy * 0], 1); wb = on_cab[0](wb); wb[-1] = on_cab[0](S["pillar_f"][:1])[0]; R_ = on_cab[0](rim); T_ = on_cab[0](S["ws_t"]); hitc = lambda q: on_cab[0](np.stack([-q[:, 1], q[:, 0], q[:, 0] * 0], 1)); ab = type("Top", (), {"uv": staticmethod(lambda p: np.stack([p[:, 1], -p[:, 0]], -1)), "hit": staticmethod(hitc)})
    c = on_cab[0](middle(wb[0], T_[0], 5, lambda q: q)); add("Windshield", "Glass", run(wb, R_, rv(T_), rv(c)), ab, (.17, .14), centre=True, sink=.005, gap=-.004, nrm=cabn, turn=1.8)
    rb = np.stack([-.672 + .34 * (yy * .68) ** 2, yy * .68, yy * 0], 1); rb = on_cab[0](rb); R_ = on_cab[0](S["pillar_r"]); R_[-1] = rb[-1]; T_ = on_cab[0](S["rg_t"]); c = on_cab[0](middle(T_[0], rb[0], 5, lambda q: q)); add("Back_Glass", "Glass", run(T_, R_, rv(rb), rv(c)), ab, (.17, .14), centre=True, sink=.005, gap=-.004, nrm=cabn, turn=1.8)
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


def emblem(at, e1, e2, n, k=1.0, h=.005):
    """Our own Regent badge: a hexagon frame round a three-point crown. Returns the bright part and the dark face."""
    hexa = np.array([(-.030, 0), (-.020, .021), (.020, .021), (.030, 0), (.020, -.021), (-.020, -.021)]) * k; f = lambda v, d: at + np.outer(v[:, 0], e1) + np.outer(v[:, 1], e2) + n * d
    crown = np.array([(-.0135, -.009), (-.0155, .009), (-.0065, .001), (0, .012), (.0065, .001), (.0155, .009), (.0135, -.009)]) * k; rim = loft([f(hexa * 1.16, 0), f(hexa * 1.14, h), f(hexa, h), f(hexa * .97, h * .4)], out=n); face = loft([f(hexa * .98, h * .45), f(hexa * .97, h * .45)], out=n, cap=True)
    V = np.concatenate([f(crown, h * .45), f(crown, h * .95)]); m = len(crown); F = [[i, (i + 1) % m, m + (i + 1) % m, m + i] for i in range(m)] + [[m, m + 1, m + 2], [m + 2, m + 3, m + 4], [m + 4, m + 5, m + 6], [m, m + 2, m + 4, m + 6]]; A = areas(V, F); c = f(np.zeros((1, 2)), h * .7)[0]
    F = [g if (A[i] @ (V[g].mean(0) - c) if i < m else A[i] @ n) > 0 else g[::-1] for i, g in enumerate(F)]; return join2(rim, (V, F)), face


def lens_round(c, n, r, deep, body, eye, k=16, area="Front_Lamp"):
    """Round lamp: bright ring, funnel and a domed eye."""
    e1 = unit_(np.cross((0, 0, 1), n)); e2 = np.cross(n, e1); g = lambda q, d: oval(c - n * d, e1, e2, q, q, k)
    put(area, body, loft([g(r * 1.22, deep + .006), g(r * 1.20, deep - .012), g(r * 1.10, deep - .016), g(r * 1.02, deep - .010), g(r * .98, deep)], out=n)); put(area, eye, loft([g(r * .99, deep), g(r * .80, deep - .008), g(r * .42, deep - .013)], out=n, cap=True))


def front(S, skins):
    o = run(S["lamp_o"], S["lamp_h"], S["lamp_n"], S["lamp_e"]); put("Front_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .004, .0035), inset(o, .007, .010)], out=X)); put("Front_Lamp", "Housing", loft([inset(o, .006, .008), inset(o, .013, .040), inset(o, .022, .058)], out=X, cap=True))
    put("Front_Lamp", "Lens", skins["Lamp_Head"]); put("Front_Lamp", "Clear", ribbon(inset(o, .0065), inset(o, .0105), .016, .0075, .2, closed=True, out=X))          # bright line round the inside of the lens
    c = mir([(3.553, .661, .732)])[0]; lens_round(c, unit_(normal(c[None])[0] + 1.1 * X), .042, .026, "Reflector", "Optic")
    a = mir([(3.470, .722, .765), (3.345, .808, .774), (3.385, .800, .740), (3.487, .730, .724)]); t = np.linspace(0, 1, 3)[:, None]; a = np.concatenate([a[:1] * (1 - t) + a[1:2] * t, a[2:3] * (1 - t) + a[3:] * t]); put("Front_Signal", "Clear", ribbon(land(a), inset(a, .008, closed=False), .046, .012, .2, out=X))          # light pipe outboard of the projector
    q = rounded(mir([(3.235, .858, .806), (3.320, .812, .790), (3.345, .812, .745), (3.262, .850, .754)]), .008, 1); put("Front_Lamp", "Amber", loft([inset(q, 0, .034), inset(q, .001, .015), inset(q, .006, .012)], out=X, cap=True))
    def cell(P, m, n=0):                                                     # reflector cell: bright rim, ribbed or plain floor
        q = mir(P); put("Front_Lamp", "Clear", ribbon(inset(q, -.0035), inset(q, .0010), .040, .010, .2, closed=True, out=X))
        if n: u = np.linspace(.02, .98, n)[:, None]; put("Front_Lamp", m, ribbon(land(q[0] * (1 - u) + q[1] * u), land(q[3] * (1 - u) + q[2] * u), .040, np.array([.013, .020] * n)[:n, None], .05, out=X))
        else: put("Front_Lamp", m, loft([inset(q, .001, .012), inset(q, .008, .024)], out=X, cap=True))
    cell([(3.640, .515, .746), (3.572, .605, .765), (3.600, .592, .735), (3.645, .533, .722)], "Clear", 9); cell([(3.647, .541, .715), (3.606, .596, .728), (3.617, .596, .704), (3.644, .562, .696)], "Amber"); cell([(3.642, .570, .689), (3.618, .604, .697), (3.608, .634, .673), (3.638, .597, .663)], "Reflector")
    # grille: dark satin frame, crossing mesh set back in it, badge
    g = whole(np.concatenate([rv(S["grille_t"]), S["grille_n"][1:]])); put("Front_Grille", "Grille", loft([inset(g, .001, .004), inset(g, .0025, -.002), inset(g, .016, -.0005), inset(g, .022, .006, axis=X), inset(g, .025, .040, axis=X)], out=X), 1); put("Front_Grille", "Dark", loft([inset(g, .021, .038, axis=X), inset(g, .026, .060, axis=X)], out=X, cap=True), 1)
    put("Front_Grille", "Grille", mesh_bars(inset(g, .0235), .066, .041, .65, .012, half=.0030, thick=.010), 1); c = from_front(0, .650); n = normal(c[None])[0]; e1 = np.array([0, 1.0, 0]); a, b = emblem(c - n * .010, e1, np.cross(n, e1), n, 1.75, .011); put("Front_Grille", "Chrome", a, 1); put("Front_Grille", "Black", b, 1)
    # lower intake: frame, four body-colour posts, mesh
    g = whole(S["intake"]); put("Front_Intake", "Paint", loft([inset(g, -.002, .0), inset(g, .002, .003), inset(g, .006, .030, axis=X)], out=X), 1); put("Front_Intake", "Dark", loft([inset(g, .004, .026, axis=X), inset(g, .006, .060, axis=X)], out=X, cap=True), 1)
    put("Front_Intake", "Grille", mesh_bars(inset(g, .004), .046, .034, .335, .022, .0022, flat=True), 1)
    for y in (-.222, -.074, .074, .222):
        z = np.array([.279, .335, .393]); R = []
        for dy, dp in ((-.0085, .030), (-.0065, .005), (.0065, .005), (.0085, .030)): q = from_front(np.full(3, y + dy), z); R.append(q - X * dp)
        put("Front_Intake", "Paint", loft(R, closed=False, out=X), 1)
    # sculpted scoop in the corner: deepest under its top edge at the outer end, running out to nothing inboard and below
    G = S["notch"]; m, n = G.shape[:2]; u, v = np.linspace(0, 1, n)[None], np.linspace(0, 1, m)[:, None]; dp = (.036 * (1 - v) + .004 * v) * (1 - u) ** 1.2; dp[:, -1] = .0006; N = normal(G.reshape(-1, 3)).reshape(m, n, 3); Q = G - N * dp[..., None]; Q[:, -1] += (G[:, -1] - G[:, -2]) * .06; P = Q.reshape(-1, 3); ix = lambda i, k: i * n + k
    Fq = [[ix(i, k), ix(i, k + 1), ix(i + 1, k + 1), ix(i + 1, k)] for i in range(m - 1) for k in range(n - 1)]; s = (areas(P, Fq) @ X).sum(); put("Front_Notch", "Paint", (P, Fq if s > 0 else [f[::-1] for f in Fq]))
    for a, b, w in ((G[0] - N[0] * .001, Q[0], (0, 0, -1)), (G[-1] - N[-1] * .001, Q[-1], (0, 0, 1)), (G[:, 0] - N[:, 0] * .001, Q[:, 0], (0, -1, 0))): put("Front_Notch", "Paint", loft([a, b], closed=False, out=np.array(w, float)))
    # fender vent: bright frame, mesh panel, two bars
    v = S["vent"]; put("Vent", "Chrome", ribbon(inset(v, -.001), inset(v, .0075), .004, -.0035, .25, closed=True, out=Y)); put("Vent", "Grille", loft([inset(v, .006, .0005), inset(v, .010, .006), inset(v, .012, .006)], out=Y, cap=True))
    for z0 in (.798, .776): p = from_side(np.array([2.395, 2.55]), np.array([z0 + .002, z0 - .008])); put("Vent", "Bezel", ribbon(p + (0, 0, .003), p - (0, 0, .003), .0055, .001, .2, out=Y))


# ---------------------------------------------------------------- rear
def tube(R, c, ax):
    """Open pipe: the first rings face out, the last rings line the inside."""
    P, F = loft(R, out=ax); A = areas(P, F); n = len(R[0]); G = []
    for i, (f, a) in enumerate(zip(F, A)): m = P[f].mean(0) - c; m = m - ax * (m @ ax); w = a @ ax if i // n == 2 else a @ m * (1 if i // n < 2 else -1); G.append(f if w > 0 else f[::-1])
    return P, G


def rear(S, skins):
    out = np.array([-1.0, .35, 0]); a = run(S["tl_out"], rv(S["tl_split"])); b = run(S["tl_in"], rv(S["tl_split"]))
    for o, nm in ((a, "Lamp_Side"), (b, "Lamp_Lid")):
        put("Rear_Lamp", "Black", loft([inset(o, -.0005, .003), inset(o, .003, .0035), inset(o, .005, .010)], out=out)); put("Rear_Lamp", "Red", loft([inset(o, .004, .008), inset(o, .010, .030)], out=out, cap=True)); put("Rear_Lamp", "Lens", skins[nm]); put("Rear_Lamp", "TailRed", ribbon(inset(o, .005), inset(o, .021), .020, .006, .2, closed=True, out=out, mid=.002))
    def cell(P, m="Clear"):
        q = rounded(mir(P), .008, 1); put("Rear_Lamp", "Clear", ribbon(inset(q, -.004), inset(q, .0015), .022, .005, .2, closed=True, out=out)); t = mir(P); n = 9; u = np.linspace(.03, .97, n)[:, None]; hi = land(t[0] * (1 - u) + t[1] * u); lo = land(t[3] * (1 - u) + t[2] * u); put("Rear_Lamp", m, ribbon(hi, lo, .024, np.array([.0085, .0135] * 5)[:n, None], .06, out=out))
    cell([(-.945, .620, 1.054), (-.990, .505, 1.054), (-1.022, .474, 1.006), (-.982, .594, 1.004)]); cell([(-.996, .582, .976), (-1.048, .450, .976), (-1.088, .412, .920), (-1.020, .554, .918)])
    q = rounded(mir([(-.812, .742, 1.040), (-.895, .664, 1.046), (-.985, .605, .915), (-.880, .750, .912)]), .012, 1); put("Rear_Lamp", "TailRed", loft([inset(q, 0, .026), inset(q, .002, .012), inset(q, .012, .009), inset(q, .030, .013)], out=out, cap=True))          # outer half all red
    q = S["tl_split"]; w = unit_(np.cross(normal(q), np.gradient(q, axis=0))); put("Rear_Lamp", "Dark", ribbon(land(q - w * .0026), land(q + w * .0026), .006, -.0016, .3, out=out))
    # bright strip across the lid, badge, name
    yy = np.linspace(-.598, .598, 15); zz = .991 - .004 * (yy / .55) ** 2; put("Rear_Trim", "Chrome", ribbon(from_rear(yy, zz + .0095), from_rear(yy, zz - .0095), .002, -.007, .25, out=-X), 1); c = from_rear(0, .991); n = normal(c[None])[0]; e1 = -Y; a, b = emblem(c + n * .002, e1, np.cross(n, e1), n, 1.65, .011); put("Rear_Trim", "Chrome", a, 1); put("Rear_Trim", "Black", b, 1)
    put("Rear_Trim", "Chrome", lettering("REGENT", .480, .835, .022, .0262, .0025, .22), 1)
    # plate: frame and recess between bumper and valance, blank plate
    g = whole(np.concatenate([rv(S["plate"]), S["plate_v"][1:]])); put("Rear_Plate", "Black", loft([inset(g, -.004, .0), inset(g, -.002, -.004), inset(g, .007, -.004), inset(g, .010, .012), inset(g, .012, .024)], out=-X), 1); put("Rear_Plate", "Black", loft([inset(g, .011, .023), inset(g, .015, .024)], out=-X, cap=True), 1)
    c = from_rear(0, .486) + X * .016; n = unit_(np.array([-1, 0, .04])); e1, e2 = -Y, unit_(np.cross(n, -Y)); q = lambda a_, b_, d: np.array([c + e1 * a_ * u + e2 * b_ * v + n * d for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]); put("Rear_Plate", "Plate", loft([q(.1525, .076, -.006), q(.1525, .076, .002), q(.150, .0735, .003)], out=n, cap=True), 1)
    # reflectors over the dark valance
    q = land(np.array([(-1.083, .618, .5405), (-1.103, .585, .555), (-1.125, .545, .5605), (-1.175, .449, .5625), (-1.187, .423, .5430), (-1.130, .53, .5395)])); put("Rear_Bumper", "Red", loft([inset(q, 0, .001), inset(q, .001, -.0025), inset(q, .004, -.003)], out=-X, cap=True))
    # exhaust: round tip in a half-round cutout, dark behind
    c = np.array([-1.070, .607, .340]); ax = np.array([-1.0, 0, 0]); e1, e2 = np.array([0, 1.0, 0]), np.array([0, 0, 1.0]); rg = lambda r, d: oval(c + ax * d, e1, e2, r, r, 20)
    put("Rear_Exhaust", "Pipe", tube([rg(.0440, -.100), rg(.0470, -.004), rg(.0465, .001), rg(.0425, .001), rg(.0410, -.005), rg(.0400, -.060)], c, ax)); put("Rear_Exhaust", "Dark", loft([rg(.0405, -.055), rg(.030, -.058)], out=ax, cap=True))
    q = oval((-.965, .607, .338), e1, e2, .098, .090, 16); put("Rear_Exhaust", "Dark", (q, [list(range(16)) if areas(q, [list(range(16))])[0] @ ax > 0 else list(range(16))[::-1]]))


# ---------------------------------------------------------------- glass edges, bright trim, mirrors, handles, wipers
def toward(q, c, d, on=None):
    """Line moved by d along the surface to the side where point c lies."""
    on = on or on_body; N = on[1](q); t = unit_(np.gradient(q, axis=0)); w = unit_(np.cross(N, t)); w = w * np.sign(((c - q) * w).sum(1, keepdims=True)); return on[0](q + w * d)


def across(q): return np.concatenate([q[::-1] * (1, -1, 1), q[1:]])            # half line from the centre out, to the full line


def greenhouse(S):
    up = np.array([0, 0, 1.0])
    for k in ("pane_f", "pane_r", "pane_q"): o = S[k]; put("Glass_Seal", "Black", loft([inset(o, -.004, .0022), inset(o, .002, .0012), inset(o, .006, .0075)], out=Y))
    q = S["post"]; put("Glass_Seal", "Dark", ribbon(q + X * .002, q - X * .002, .004, .0008, .2, out=Y))
    c = land(mid((1.182, .624, 1.443), (1.224, .850, 1.077), 1))[0]; day = np.concatenate([S["day_back"], S["day_top"][1:]]); put("Bright", "Chrome", ribbon(toward(day, c, .0015), toward(day, c, .0185), .004, -.0035, .22, out=Y))
    q = np.concatenate([S["belt_1"], S["belt_2"][1:]]); put("Bright", "Chrome", ribbon(raised(q, .0115), raised(q, .0015), .004, -.0040, .25, out=Y))
    q = mir([(2.300, .835, 1.012), (2.165, .845, 1.020), (2.130, .735, 1.160), (2.235, .790, 1.085)]); put("Mirrors", "Black", loft([inset(q, 0, .003), inset(q, .002, -.004), inset(q, .006, -.006)], out=Y, cap=True))          # sail
    # black seals round windshield and back glass, cowl panel
    for a, o, x in ((np.concatenate([S["ws_t"], rv(S["pillar_f"])[1:]]), (1, 0, 1), 2.2), (np.concatenate([S["rg_t"], S["pillar_r"][1:]]), (-1, 0, 1), -.25)): put("Glass_Seal", "Black", ribbon(across(a), toward(across(a), np.array([x, 0, 1.25]), .020, on_cab), .006, .0015, .2, out=o, on=on_cab), 1)
    yy = np.linspace(-.66, .66, 13); q = on_cab[0](np.stack([-.664 + .34 * yy ** 2, yy, yy], 1)); put("Glass_Seal", "Black", ribbon(q + (.020, 0, .010), q - (.004, 0, 0), .006, .0005, .2, out=(-1, 0, 1), on=on_cab), 1)
    yy = np.linspace(-1, 1, 17); hb = S["hood_b"]; hx, hz = (np.interp(np.abs(yy) * .775, hb[:, 1], hb[:, i]) for i in (0, 2)); A = np.stack([hx + .020, yy * .775, hz - .022], 1); B = on_cab[0](np.stack([2.640 - .38 * (yy * .752) ** 2, yy * .752, yy], 1)) + (0, 0, .002); put("Cowl", "Trim", loft([A, A * .5 + B * .5 + (0, 0, -.004), B], closed=False, out=(0, 0, 1)), 1)
    d = S["ditch"]; put("Glass_Seal", "Black", ribbon(d + Y * .0065, d - Y * .0065, .004, .0008, .2, out=(0, 0, 1)))
    # door handles: scooped cup, bar with rounded ends
    for x0, z0, k in ((1.462, .942, S["cup_f"]), (.357, .974, S["cup_r"])):
        put("Handles", "Paint", loft([inset(k, -.0015, .0005), inset(k, .005, .004), inset(k, .016, .014), inset(k, .030, .019)], out=Y, cap=True))
        t = np.array([-1, -.92, -.7, 0, .7, .92, 1]); x = x0 + .120 * t; p = from_side(x, z0 - .02 * (x - x0)); N = normal(p); u = unit_(np.cross(unit_(np.gradient(p, axis=0)), N)); u = u * np.sign(u[:, 2:]); h = -.010 + .036 * (1 - np.abs(t) ** 5); hw = .0135 * (1 - .55 * np.abs(t) ** 8); a = np.arange(8) * np.pi / 4 + np.pi / 8; put("Handles", "Paint", loft([p[i] + N[i] * h[i] + np.outer(np.sin(a) * hw[i], u[i]) + np.outer(np.cos(a) * .0085, N[i]) for i in range(7)], caps=True))
    # mirrors
    c = np.array([2.095, .968, 1.098])
    def sec(dx, k): q = oval(c + (0, -.010 * (1 - k), .004 * (1 - k)), Y, up, .112 * k, .070 * k, 16, 3.0, np.pi / 16); q[:, 2] += .10 * (q[:, 1] - c[1]) * (q[:, 2] > c[2]); q[:, 0] += dx - .42 * (q[:, 1] - c[1]) + .12 * (q[:, 2] - c[2]); return q
    put("Mirrors", "Black", loft([sec(*v) for v in ((.112, .22), (.104, .50), (.082, .76), (.044, .93), (-.010, 1.0), (-.052, .985), (-.060, .93), (-.054, .88))])); put("Mirrors", "Black", loft([sec(.112, .22), sec(.113, .05)], out=X, cap=True)); put("Mirrors", "Mirror", loft([sec(-.0545, .885), sec(-.0545, .5)], out=-X, cap=True))
    e = lambda q, a, b: oval(np.array(q), X, up, a, b, 8, 3); put("Mirrors", "Black", loft([e((2.205, .815, 1.040), .060, .022), e((2.185, .870, 1.040), .050, .017), e((2.130, .920, 1.046), .038, .017), e((2.095, .965, 1.056), .032, .020)], caps=True))
    put("Wipers", "Black", wiper((2.575, -.560, 0), (2.560, .02, 0), on_cab, .006), 1); put("Wipers", "Black", wiper((2.610, .080, 0), (2.425, .620, 0), on_cab, .006), 1)
    # short fin on the roof
    p = from_top(np.linspace(.36, .20, 6), np.zeros(6)); cr = ((-1, 0), (-.62, .45), (-.16, .95), (.16, .95), (.62, .45), (1, 0)); R = [np.array([q + (0, w_ * u, h_ * v - .003) for u, v in cr]) for q, h_, w_ in zip(p, (.004, .014, .022, .026, .026, .020), (.012, .034, .044, .046, .044, .038))]; put("Roof_Fin", "Black", loft(R, closed=False, out=(0, 0, 1)), 1); f = list(range(6)); put("Roof_Fin", "Black", (R[-1], [f if areas(R[-1], [f])[0] @ X < 0 else f[::-1]]), 1)


# ---------------------------------------------------------------- sill, shut lines, what is behind them
def rocker(S):
    """Black sill under the doors, turned in underneath."""
    up = np.concatenate([S["sill_0"], S["sill_1"][1:], S["sill_2"][1:], S["sill_3"][1:]]); x = up[:, 0]; lo = np.interp(x, [.43, 1.24, 2.34], [.236, .216, .198]); R = [up - normal(up) * .012, up - normal(up) * .002 - (0, 0, .003)] + [from_side(x, up[:, 2] * (1 - t) + lo * t) - (0, d, 0) for t, d in ((.12, .0005), (.55, .001), (.9, .003), (1, .012))]; b = R[-1].copy(); b[:, 1] -= .10; b[:, 2] -= .012; R.append(b)
    put("Sill", "Trim", loft(R, closed=False, out=Y))
    for i, s in ((0, 1), (-1, -1)): q = [r[i] for r in R]; P = np.array(q + [np.array([q[0][0], .70, q[0][2]])]); f = list(range(len(P))); put("Sill", "Trim", (P, [f if areas(P, [f])[0] @ X * s > 0 else f[::-1]]))


def channel(q, w=.010, d=.0065):
    """Dark strip under a shut line."""
    q = np.asarray(q); N = normal(q); t = unit_(np.gradient(q, axis=0)); o = unit_(np.cross(N, t)); put("Seam", "Dark", loft([q + o * w - N * d, q - o * w - N * d], closed=False, out=N[len(q) // 2]))


def edges(S):
    for k in ("door_f", "door_b", "door_r", "hood_s", "lid_s", "lid_d", "q", "fb", "lid_f", "post_f", "lamp_h", "bridge", "trim", "grille_t"): channel(S[k])
    for k, m, hub in (("arch_f", "Paint", (WB, 0, .34)), ("arch_f2", "Paint", (WB, 0, .34)), ("arch_r", "Paint", (0, 0, .34)), ("arch_r2", "Paint", (0, 0, .34)), ("arch_v", "Trim", (0, 0, .34))):          # arch lips, turned in
        q = S[k]; P = np.concatenate([q, q - normal(q) * .030]); n = len(q); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Arch", m, (P, [f if a @ (hub - P[f].mean(0) * (1, 0, 1)) > 0 else f[::-1] for f, a in zip(F, areas(P, F))]))
    for k, m in (("chin", "Paint"), ("val", "Trim")):
        q = S[k]; P = np.concatenate([q, q * (1, .97, 1) + (-.06 if k == "chin" else .11, 0, .012)]); n = len(q); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Under", m, (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, areas(P, F))]))
    # air dam under the nose, floor, wheel wells, dark core
    a = across(S["chin"][::-1]) * (1, .96, 1) + (-.20, 0, .012); put("Under", "Trim", loft([a, a * (1, 1, 0) + (-.03, 0, .175)], closed=False, out=X), 1)
    P = [(3.60, .62, .175), (3.30, .66, .170), (2.40, .60, .19), (.45, .60, .215), (-.45, .60, .235), (-1.02, .62, .30), (-1.12, .40, .315)]; P = np.array(P + [(x, -y, z) for x, y, z in P[::-1]]); n = len(P) // 2; F = [[i, i + 1, 2 * n - 2 - i, 2 * n - 1 - i] for i in range(n - 1)]; put("Under", "Dark", (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, areas(P, F))]), 1)
    for x, r in ((WB - .01, .425), (.0, .44)):
        a = np.radians(np.linspace(-18, 200, 16)); n = 16; P = np.array([(x + r * math.cos(t), y, .345 + r * math.sin(t)) for y in (.56, .905) for t in a]); h = np.array([x, 0, .345]); F = [[i, i + 1, n + i + 1, n + i] for i in range(n - 1)]; put("Well", "Dark", (P, [f if a_ @ (h - P[f].mean(0) * (1, 0, 1)) > 0 else f[::-1] for f, a_ in zip(F, areas(P, F))])); f = list(range(n)); put("Well", "Dark", (P[:n], [f if areas(P[:n], [f])[0][1] > 0 else f[::-1]]))
    for a, b in (((2.66, -.50, .22), (3.50, .50, .72)), ((-.95, -.50, .32), (-.42, .50, 1.0))): x, y, z = zip(a, b); put("Core", "Dark", (np.array([(x[i & 1], y[i >> 1 & 1], z[i >> 2 & 1]) for i in range(8)]), [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]), 1)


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
    tx = np.maximum(text("HALVORA PURSUIT", .0170, .030, .2810), text("P245/55R18 103V  M+S", .0085, .055, .2620)); H += .9 * T.blur(tx, .8) + T.fnoise(S, S, 1.0, 3) * .05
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
    """Police steel wheel: bead flange, barrel, dished disc with five rounded openings, bright cap with five nut bumps."""
    n = 5; V, F = [], []; half = np.radians(29); U = np.array([0, 1.0, 0]); e = (np.array([1.0, 0, 0]), np.array([0, 0, 1.0]))
    def H(r, t):
        s = .5 + .5 * np.cos(n * (t - np.pi / n)); return np.interp(r, [.05, .074, .092, .115, .140, .165, .186, .200, .212], [.052, .052, .056, .066, .072, .070, .056, .044, .038]) + np.interp(r, [.088, .118, .165, .190], [0, 1, 1, 0]) * (.007 * s ** 1.5 - .003 * (1 - s))
    P3 = lambda t, r, dy=0.0: np.stack([r * np.cos(t), H(r, t) + dy, r * np.sin(t)], -1)
    def grid(t, r): k = len(V); T_, R_ = np.meshgrid(t, r); V.extend(P3(T_.ravel(), R_.ravel()).tolist()); m = len(t); F.extend([[k + a * m + b, k + a * m + b + 1, k + (a + 1) * m + b + 1, k + (a + 1) * m + b] for a in range(len(r) - 1) for b in range(m - 1)])
    ts, rs = np.linspace(-1, 1, 5) * half, np.array([.094, .112, .142, .172, .192])
    for q in range(n):
        c = q * 2 * np.pi / n; sp = np.linspace(c + half, c + 2 * np.pi / n - half, 3); st = np.r_[c + ts, sp[1:]]; grid(st, np.array([.050, .074, .094])); grid(st, np.array([.192, .202, .212])); grid(sp, rs)
        B = np.array([(t, rs[0]) for t in ts[:-1]] + [(ts[-1], r) for r in rs[:-1]] + [(t, rs[-1]) for t in ts[:0:-1]] + [(ts[0], r) for r in rs[:0:-1]]); a = np.arctan2((B[:, 1] - .143) / .039, B[:, 0] / (half * .84)); rr = (np.abs(np.cos(a)) ** 2.6 + np.abs(np.sin(a)) ** 2.6) ** (-1 / 2.6); ro = .039 * rr * np.sin(a); to = half * .84 * rr * np.cos(a) * (1 + 1.5 * ro); k = len(V); m = len(B)
        for t, r, dy in ((B[:, 0], B[:, 1], 0), (to * 1.14, .143 + ro * 1.18, .0015), (to * 1.02, .143 + ro * 1.02, -.003), (to * .96, .143 + ro * .95, -.026)): V.extend(P3(c + t, r, dy).tolist())
        F.extend([[k + a_ * m + b, k + a_ * m + (b + 1) % m, k + (a_ + 1) * m + (b + 1) % m, k + (a_ + 1) * m + b] for a_ in range(3) for b in range(m)])
    P = np.array(V); disc = weld(P, [f if a[1] >= 0 else f[::-1] for f, a in zip(F, areas(P, F))])
    fp, ff = lathe([(.0945, .2290), (.1030, .2385), (.1075, .2360), (.1030, .2270), (.0370, .2110)], 36); ar = areas(fp, ff); rad = unit_(np.array([fp[f].mean(0) for f in ff]) * (1, 0, 1)); ok = np.array([a @ (U + r if i < 36 else U - r) for i, (a, r) in enumerate(zip(ar, rad))]); flange = (fp, [f if o > 0 else f[::-1] for f, o in zip(ff, ok)])
    o_ = lambda y, r, m=20: oval((0, y, 0), *e, r, r, m); cap_ = [loft([o_(.050, .0890), o_(.071, .0880), o_(.0800, .0820), o_(.0835, .0710), o_(.0850, .0360), o_(.0870, .0310)], out=U, cap=True)]
    for i in range(5): a = 2 * np.pi * (i + .5) / 5; c = np.array([math.cos(a) * .0585, 0, math.sin(a) * .0585]); cap_.append(loft([oval(c + U * y, *e, r, r, 8) for y, r in ((.080, .0130), (.0900, .0115), (.0945, .0070))], out=U, cap=True))
    rotor = loft([o_(.010, .205), o_(.016, .08)], out=U); back = loft([o_(-.094, .236, 24), o_(-.060, .200, 24)], out=-U, cap=True)
    return {"Steel": [disc, flange], "WheelCap": cap_, "Dark": [rotor, back]}


def wheels():
    V, F, U = tire(); nm, co = tire_maps(); mapped(mat("Tire"), image("Regent_Tire_Normal", nm), image("Regent_Tire_Color", co, True)); Wt = {}
    for k, gs in steel().items(): o = obj("Wheel_" + k, *join2(*gs), None, k); o.data.set_sharp_from_angle(angle=math.radians(40)); Wt["Wheel_" + k] = o.data; bpy.data.objects.remove(o)
    k = 6 * SEG; fl = areas(V, F[k:k + 1])[0] @ (V[F[k][0]] * (1, 0, 1)) < 0; o = obj("Tire", V, [f[::-1] for f in F] if fl else F, None, "Tire"); me = o.data; uv = me.uv_layers.new(name="UV"); uv.data.foreach_set("uv", np.array([c for q in U for c in (q[::-1] if fl else q)], np.float32).ravel()); Wt["Tire"] = me; bpy.data.objects.remove(o)
    for nm, x, t in (("F", WB, TRACK_F / 2), ("R", 0, TRACK_R / 2)):
        for sd, s in (("L", 1), ("R", -1)):                                  # the right side is turned half round, not mirrored, so lettering reads
            for k, me in Wt.items(): o = bpy.data.objects.new(k + "_" + nm + sd, me); COL.objects.link(o); o.location = (x, s * t, TIRE_R); o.rotation_euler = (0, math.radians(18 if nm == "F" else 47), 0 if s > 0 else math.pi)


# ---------------------------------------------------------------- build
PARTS = []


def build(save=None, gear=True):
    global COL, GEAR; GEAR = gear
    bpy.ops.wm.read_factory_settings(use_empty=True); MATS.clear(); GEO.clear(); FACTS.clear(); COL = bpy.data.collections.new("ForgeRegent"); bpy.context.scene.collection.children.link(COL); S = lines(); skins = {}; PARTS[:] = panels(S)
    for p in PARTS:
        if p.name.startswith("Lamp"): skins[p.name] = (p.P, p.F); continue
        P, F, N = p.whole(); (obj if p.centre else both)(p.name, P, F, N, p.mat)
    front(S, skins); rear(S, skins); greenhouse(S); rocker(S); edges(S)
    if gear: import forge_regent_gear as E; E.fit(globals(), S)                # police gear, cabin, livery sheets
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
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["build"]; here = os.path.join(HERE, "forge_regent.blend"); out = os.path.join(HERE, "..", "..", "docs", "previews", "regent"); flags = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    build(here if a[0] == "build" else None); print("TRIANGLES", sum(FACTS.values())); print("PARTS", sorted(((v, k) for k, v in FACTS.items()), reverse=True)[:60])
    if a[0] == "render":                                                     # render <folder or -> clay|gloss|zebra view ...
        cam = stage(a[2] == "gloss"); folder = out if a[1] == "-" else a[1]; os.makedirs(folder, exist_ok=True); tag = next((v[6:] for v in flags if v.startswith("--tag=")), "")
        if a[2] == "gloss": b = shader(mat("Paint")); b.inputs["Base Color"].default_value = (.006, .006, .007, 1); b.inputs["Roughness"].default_value = .06; b.inputs["Coat Weight"].default_value = .5; b.inputs["Coat Roughness"].default_value = .02
        if a[2] == "zebra":
            z = zebra()
            for o in COL.objects:
                if o.data.materials[0].name == "Paint" or o.name in ("Windshield", "Back_Glass"): o.data.materials[0] = z
        for n in a[3:] or ["front34", "rear34", "side", "front", "lamp_close"]: shoot(cam, n, os.path.abspath(os.path.join(folder, tag + n + "_" + a[2] + ".jpg")), float(next((v[8:] for v in flags if v.startswith("--scale=")), 1)))


if __name__ == "__main__": main()
