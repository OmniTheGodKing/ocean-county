"""Danton Mesa Pursuit: original police SUV in the shape of a 2021+ Dodge Durango Pursuit. Phase 1, the shape only.
The outlines were solved from the photos in refs/durango (cameras in PHOTO; views p01, p04, p05, p07 render from those exact spots for overlays).

Same method as danton_striker.py: the body is one smooth implicit surface (side, top, nose and tail outlines measured off
refs/durango and the real 5.1 x 1.92 x 1.8 m, 3.04 m wheelbase), meshed as structured quad patches that sit exactly on it
(roof, hood, windshield, rear glass, nose, tail, flanks). Every vertex takes its normal from the surface, so highlights stay
clean. Windows, shut lines, lamps, grille, wheel openings are cut into that skin as outlines (constrained triangulation) and
tagged, then each tag becomes its own part at its own depth. Half body plus mirror.

  blender -b --factory-startup --python tools/blender/danton_mesa.py -- <out folder> [view ...] [--dark] [--wire]

x = forward from the rear axle, y = left, z = up. Meters. Parts and materials come from patrol_suv helpers (S).
"""
import bmesh, bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import patrol_suv as S
from patrol_suv import curve, smax
from mathutils.geometry import delaunay_2d_cdt
from mathutils.bvhtree import BVHTree
import vehicle_tire as TIRE

COLL, WB, TIRE_R, TRACK = "DantonMesa", 3.04, .3875, 1.61       # 265/60R18: 18 in rim + 2 x 159 mm sidewall
ARCH_R = .452                                                  # wheel opening radius
TAIL_X, NOSE_X = -1.125, 3.985                                  # 5.11 m over the bumpers


def step(v, a, b):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def smin(a, b, k): return -smax(-a, -b, k)


def spline(pts, n):
    """Even points on a Catmull-Rom curve."""
    q = np.array(pts, float); q = np.vstack([2 * q[0] - q[1], q, 2 * q[-1] - q[-2]]); out = []
    for a, b, c, d in zip(q, q[1:], q[2:], q[3:]):
        for t in np.linspace(0, 1, 40, endpoint=False): out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    out = np.array(out + [q[-2]]); s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(out, axis=0), axis=1))])
    return np.stack([np.interp(np.linspace(0, s[-1], n), s, out[:, k]) for k in range(out.shape[1])], -1)


# ---------------------------------------------------------------- outlines (m). Solved from seven photos in refs/durango at once (cameras and
# about 60 body points fitted together, hubs 3.04 m apart), then checked by laying the render over the photos.
# centre line height: rear glass, roof (highest over the front seats), raked windshield, cowl, long near-level hood, rolled-over lip
TOP = curve([(-1.2, 1.64), (-.8, 1.706), (-.60, 1.730), (-.35, 1.750), (0, 1.765), (.45, 1.772), (.9, 1.769), (1.2, 1.757), (1.45, 1.732), (1.62, 1.700), (1.80, 1.628),
             (1.95, 1.560), (2.2, 1.446), (2.45, 1.330), (2.62, 1.254), (2.70, 1.232), (2.85, 1.222), (3.1, 1.196), (3.35, 1.160), (3.55, 1.121), (3.70, 1.083), (3.82, 1.040), (3.92, .985), (4.05, .90)], .028)
# half width over height: sill, doors, shoulder, belt, leaning glass, roof edge
SIDE = curve([(.16, .78), (.225, .835), (.262, .872), (.30, .884), (.385, .886), (.42, .892), (.50, .907), (.62, .924), (.75, .937), (.88, .945), (.96, .950), (1.005, .950), (1.035, .938), (1.09, .914), (1.15, .884), (1.20, .854),
              (1.24, .832), (1.32, .806), (1.45, .763), (1.58, .716), (1.68, .668), (1.80, .60)], .014)
PLAN = curve([(-1.3, -.035), (-.8, -.012), (-.4, 0), (3.3, 0), (3.6, -.01), (4.1, -.04)], .06)          # narrowing of the lower body
PLANU = curve([(-1.2, -.135), (-.9, -.100), (-.64, -.066), (-.3, -.036), (.1, -.014), (.5, 0), (1.6, 0), (2.1, -.018), (2.5, -.035), (3.0, -.05), (4.0, -.05)], .08)   # and of the cabin
CROWN = curve([(-1.3, .05), (-.5, .050), (.5, .052), (1.4, .054), (1.8, .050), (2.1, .062), (2.5, .072), (2.75, .060), (3.1, .068), (3.4, .080), (3.7, .098), (4.0, .12)], .06)
FILLET = curve([(-1.3, .07), (0, .085), (1.5, .085), (2.0, .075), (2.45, .07), (2.8, .09), (3.3, .085), (4.0, .085)], .10)
# nose and tail faces on the centre line: x over height
FRONT = curve([(.10, 3.60), (.17, 3.74), (.225, 3.850), (.255, 3.885), (.30, 3.893), (.39, 3.905), (.50, 3.935), (.60, 3.962), (.69, 3.983), (.75, 3.985), (.80, 3.975), (.86, 3.955), (.93, 3.925), (1.0, 3.895), (1.10, 3.84)], .014)
REAR = curve([(.18, -.70), (.26, -.86), (.33, -1.03), (.385, -1.108), (.42, -1.132), (.475, -1.136), (.505, -1.116), (.56, -1.112), (.66, -1.114), (.712, -1.108), (.742, -1.050), (.78, -1.046), (.90, -1.062), (1.05, -1.070), (1.16, -1.066), (1.21, -1.052),
              (1.245, -1.022), (1.30, -.972), (1.45, -.834), (1.60, -.702), (1.72, -.590), (1.90, -.42)], .009)
REARC = curve([(.18, -.70), (.26, -.86), (.33, -1.01), (.385, -1.085), (.42, -1.110), (.475, -1.114), (.505, -1.094), (.60, -1.092), (.75, -1.085), (.90, -1.070), (1.05, -1.066), (1.16, -1.055), (1.21, -1.040), (1.30, -.972), (1.45, -.834), (1.60, -.702), (1.72, -.590), (1.90, -.42)], .012)
DOME = curve([(2.3, .63), (2.7, .60), (3.0, .565), (3.3, .525), (3.6, .48), (4.0, .43)], .08)            # hood crease: distance from the middle
HOLLOW = curve([(-.5, .60), (.5, .615), (1.2, .585), (2.0, .545), (2.6, .52)], .10)                      # height of the scoop low on the doors
BELT = curve([(-1.3, 1.318), (-1.0, 1.306), (-.64, 1.291), (0, 1.268), (.35, 1.252), (1.2, 1.206), (1.9, 1.172), (2.3, 1.160), (2.55, 1.175), (3.0, 1.175)], .07)


def side(x, z):
    """Half width of the body."""
    zz = z - (BELT(x) - 1.215) * step(z, .72, 1.12); u = step(zz, 1.06, 1.42)
    w = SIDE(zz) + PLAN(x) * (1 - u) + PLANU(x) * u
    w = w - .036 * (.55 + .45 * step(-x, -2.2, -1.0)) * np.exp(-(np.abs(z - HOLLOW(x)) / (np.where(z < HOLLOW(x), .085, .075 + .075 * step(-x, -2.3, -.9)))) ** 2.6) * step(x, .50, .86) * (1 - step(x, 2.02, 2.50))             # scoop
    w = w + .024 * np.exp(-((x + .16) / .50) ** 2) * np.exp(-((zz - 1.02) / .12) ** 2)                                # haunch over the rear wheel
    w = w + .010 * np.exp(-((x - 3.02) / .40) ** 2) * np.exp(-((zz - .95) / .12) ** 2)                                # and over the front one
    d = np.minimum(np.hypot(x, z - TIRE_R), np.hypot(x - WB, z - TIRE_R))                                             # arches swell out to one width
    k = np.exp(-(np.maximum(d - .475, 0) / .085) ** 2) * (1 - step(z, .84, 1.02))
    return w + np.maximum(.957 - w, 0) * k


def field(p):
    """Negative inside the body."""
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    up = step(z, 1.2, 1.5)
    dome = .034 * step(x, 2.60, 2.95) * (1 - .55 * step(x, 3.55, 3.85)) * (1 - step(y, DOME(x) - .016, DOME(x) + .030))
    s = y - side(x, z)
    top = (z - (TOP(x) - CROWN(x) * (y / .75) ** 2 + dome)) * .93
    lamp = step(z, .735, .835); yf = smin(y, .885, .08)
    front = x - (FRONT(z) - (.275 + .315 * lamp) * (yf / .9) ** (2.9 - .3 * lamp))
    c = step(y, .56, .74)
    rear = (REAR(z) * (1 - c) + REARC(z) * c + (.125 * (1 - .55 * up)) * (y / .85) ** 3.2) - x
    f = smax(s, top, FILLET(x))
    f = smax(f, front, .10 - .04 * lamp)
    return smax(f, rear, .13 * (1 - up) + .06 * up)


def land(P, axis=None, it=25):
    """Drop points onto the body, along one axis or (None) along the surface normal."""
    P = np.array(P, float); shp = P.shape; P = P.reshape(-1, 3)
    m = np.ones(3) if axis is None else np.array([float(c in axis) for c in "xyz"])
    for _ in range(it):
        g = np.stack([(field(P + d) - field(P - d)) / 2e-3 for d in np.eye(3) * 1e-3], -1) * m
        s = (field(P) / np.maximum((g * g).sum(-1), .05))[:, None] * g
        P -= np.clip(s, -.08, .08)
    return P.reshape(shp)


def slope(p, f=None, e=.004):
    """Unit surface normals of the field."""
    f = f or field
    n = np.stack([f(p + d) - f(p - d) for d in np.eye(3) * e], -1); return n / np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]


def extents():
    """Length, width, height of the field solid."""
    g = np.stack(np.meshgrid(np.arange(-1.3, 4.3, .02), np.arange(0, 1.1, .02), np.arange(.1, 1.95, .02), indexing="ij"), -1).reshape(-1, 3)
    m = field(g) < 0; q = g[m]
    return q[:, 0].min(), q[:, 0].max(), q[:, 1].max() * 2, q[:, 2].max()


# ---------------------------------------------------------------- grid layout: patches that share their border rows
XB = np.array([-1.00, -.90, -.80, -.70, -.59, -.48, -.36, -.24, -.12, 0, .12, .24, .36, .47, .58, .70, .82, .94, 1.06, 1.17, 1.28, 1.40, 1.52, 1.64, 1.76, 1.88, 2.00, 2.12, 2.24, 2.35, 2.45, 2.53,
               2.64, 2.76, 2.88, 3.00, 3.12, 3.24, 3.35, 3.45, 3.54, 3.63, 3.72, 3.90])
CAB = int(np.argmin(abs(XB - 2.53))); NC = len(XB) - 1                # CAB: foot of the A-pillar
ZT = np.array([.27, .34, .41, .475, .57, .655, .712, .742, .80, .91, 1.02, 1.125, 1.205, 1.0])     # rows at the tail, along the doors and at the nose; the last one runs to the belt
ZD = np.array([.225, .262, .305, .385, .425, .49, .56, .64, .73, .83, .93, 1.02, 1.10, 1.0])
ZN = np.array([.235, .262, .31, .385, .47, .56, .64, .70, .745, .79, .835, .885, .935, 1.0]); KR = len(ZT)
TT = np.array([0, .07, .17, .29, .42, .55, .68, .81, .92, 1.0])                      # rows of glass up to the roof edge
RY = np.array([0, .12, .24, .36, .48, .59, .69, .79, .90])                           # columns across a face, as a share of its half width
J = len(RY)


def rays(cx, sx, deg, z):
    """Where lines from a point on the middle plane leave the body, at plan angle deg and height z."""
    a, z = np.broadcast_arrays(np.radians(deg), np.asarray(z, float)); d = np.stack([sx * np.cos(a), np.sin(a), 0 * a], -1); o = np.stack([0 * a + cx, 0 * a, z], -1); lo, hi = 0 * a, 0 * a + 2.2
    for _ in range(34): m = (lo + hi) / 2; i = field(o + d * m[..., None]) < 0; lo, hi = np.where(i, m, lo), np.where(i, hi, m)
    return o + d * lo[..., None]


TAIL_A, NOSE_A = np.array([48, 53, 58, 62.5, 66.5, 70.5]), np.array([74.5, 68, 62, 56.5, 51.5, 47])          # plan angles of the columns that run round the corners


def belt(x): return BELT(x)


def z0(x): return np.interp(x, [-1.0, -.9, -.8, -.7, -.6, -.5, 3.55, 3.72, 3.90], [.27, .262, .255, .25, .245, .235, .235, .235, .235])


def xh(x):
    """x of the top of the glass above a belt column: leans forward at the D-pillar, back along the A-pillar."""
    lean = np.interp(x, [-1.0, -.90, -.80, -.70, -.59, -.48, -.36, -.24, -.12, 0, .12, .24, .36], [.37, .345, .315, .28, .24, .20, .16, .12, .085, .055, .03, .01, 0])
    return np.where(x < 1.17, x + lean, 1.17 + (1.79 - 1.17) / (2.53 - 1.17) * (x - 1.17))


def fender(x): return np.interp(x, [2.53, 2.8, 3.2, 3.54, 3.72, 3.9], [.765, .775, .785, .775, .755, .735])          # where the fender meets the hood


def lay_out():
    L = np.zeros((NC + 1, KR, 3))
    for i in range(NC + 1):
        x = XB[i]; a, b = float(step(x, -1.0, -.45)), float(step(x, 2.5, 3.7)); r = ZT * (1 - a) + ZD * a * (1 - b) + ZN * a * b; r = r.copy(); r[0] = z0(x)
        top_ = float(belt(x)) if i <= CAB else float(TOP(x)) - .05; r[-1] = top_; r[1:-1] = np.minimum(r[1:-1], top_ - .035 * np.arange(KR - 2, 0, -1) * .8)
        L[i] = np.stack([0 * r + x, 0 * r + .90, r], -1)
    L[1:NC] = land(L[1:NC], "y")
    for i, a in enumerate(TAIL_A): L[i] = rays(-.15, -1, a, L[i, :, 2]); L[i] = rays(-.15, -1, a, np.r_[L[i, :-1, 2], belt(L[i, -1, 0])])
    n0 = NC + 1 - len(NOSE_A)
    for i, a in enumerate(NOSE_A, n0): L[i, :-1] = rays(3.10, 1, a, np.r_[L[i, :-3, 2], ZN[-3:-1]])
    for i in range(CAB, NC + 1):
        if i < n0: L[i, -1] = land([XB[i], float(fender(XB[i])), 1.15], "z")
        else:
            q = rays(3.10, 1, NOSE_A[i - n0], .93); c = np.array([3.10, 0, 0]); d = (q - c) * (1, 1, 0); d /= np.linalg.norm(d); u = (i - n0 + 1) / len(NOSE_A); L[i, -1] = land(q - d * (.145 * (1 - u) + .050 * u) + np.array([0, 0, .1]), "z")
        if i > CAB: n = KR - 2; L[i, n] = land(L[i, n - 1] * .45 + L[i, n + 1] * .55 + np.array([0, .02, .01]), None)
    # greenhouse: belt up to the roof edge
    G = np.zeros((CAB + 1, len(TT), 3))
    for i in range(CAB + 1):
        xb, xt = XB[i], float(xh(XB[i])); zb = L[i, -1, 2]; zt = float(TOP(xt)) - .075
        if i == CAB: zt = float(TOP(xt)) - .045
        for t, f in enumerate(TT): G[i, t] = (xb + (xt - xb) * f, .85 - .18 * f, zb + (zt - zb) * f)
    G[1:CAB, 1:] = land(G[1:CAB, 1:], "y"); 
    for i, a in enumerate(TAIL_A):
        b_ = math.degrees(math.atan2(.655, -.15 - float(xh(XB[i])))) if xh(XB[i]) < -.16 else 90; G[i, 1:] = rays(-.15, -1, a + (min(b_, 90) - a) * TT[1:], G[i, 1:, 2]); w = i / len(TAIL_A)
    e0, e1 = L[CAB, -1], land([1.79, .630, float(TOP(1.79)) - .045], "z")
    for t, f in enumerate(TT): G[CAB, t] = e0 * (1 - f) + e1 * f + np.array([0, .012, .012]) * 4 * f * (1 - f)
    G[CAB, 1:] = land(G[CAB, 1:]); G[:, 0] = L[:CAB + 1, -1]
    # roof
    R = np.zeros((CAB + 1, J + 1, 3))
    for i in range(CAB + 1):
        e = G[i, -1]
        for j in range(J): R[i, j] = (e[0] + (.02 if i == 0 else 0), e[1] * RY[j], 1.75)
        R[i, J] = e
    R[1:, :J] = land(R[1:, :J], "z"); R[0, :J, 2] = G[0, -1, 2] + .025; R[0, :J] = land(R[0, :J], "x")
    # rear face (bumper to the foot of the glass) and the rear glass above it
    E = np.zeros((KR, J + 1, 3)); E[:, J] = L[0]
    for k in range(KR):
        for j in range(J): E[k, j] = (-1.0, L[0, k, 1] * RY[j], L[0, k, 2] - (.045 * (1 - RY[j] ** 2) if k == KR - 1 else 0))
    E[:, :J] = land(E[:, :J], "x")
    W2 = np.zeros((len(TT), J + 1, 3)); W2[:, J] = G[0]; W2[0] = E[-1]; W2[-1] = R[0]
    for t in range(1, len(TT) - 1): W2[t, :J] = E[-1, :J] * (1 - TT[t]) + R[0, :J] * TT[t]
    W2[1:-1, :J] = land(W2[1:-1, :J], "x")
    # nose
    F = np.zeros((KR, J + 1, 3)); F[:, J] = L[NC]
    for k in range(KR):
        for j in range(J):
            y = L[NC, k, 1] * RY[j]; b = float(step(RY[j], .35, 1.0)); z = (ZN[k] if k < KR - 1 else .985) * (1 - b) + L[NC, k, 2] * b; F[k, j] = (3.9, y, z)
    F[:-1, :J] = land(F[:-1, :J], "x")
    g = slope(F[-2, :J]); t = np.stack([-g[:, 2], 0 * g[:, 0], g[:, 0]], -1); t /= np.linalg.norm(t, axis=1)[:, None]
    F[-1, :J] = land(F[-2, :J] + t * .05)                        # up over the hood lip
    # hood
    n = NC - CAB; H = np.zeros((n + 1, J + 1, 3)); H[:, J] = L[CAB:, -1]; H[n] = F[-1]; hy = RY * L[CAB, -1, 1]
    for j in range(J): H[0, j] = (L[CAB, -1, 0] + .16 * (1 - RY[j] ** 2), hy[j], 1.25)
    H[0, :J] = land(H[0, :J], "z")
    for i in range(1, n):
        f = (L[CAB + i, -1, 0] - L[CAB, -1, 0]) / (L[NC, -1, 0] - L[CAB, -1, 0]); H[i, :J] = H[0, :J] * (1 - f) + F[-1, :J] * f
    H[1:n, :J] = land(H[1:n, :J], "z")
    # windshield
    W = np.zeros((len(TT), J + 1, 3)); W[:, J] = G[CAB]; W[0] = H[0]; W[-1] = R[CAB]
    for t in range(1, len(TT) - 1): W[t, :J] = H[0, :J] * (1 - TT[t]) + R[CAB, :J] * TT[t]
    W[1:-1, :J] = land(W[1:-1, :J], "z")
    return dict(L=L, G=G, R=R, E=E, W2=W2, F=F, H=H, W=W)


def shell():
    """All patches as one welded skin, tagged, facing outward."""
    P = lay_out(); bm = bmesh.new(); lay = bm.faces.layers.int.new("tag"); cache = {}
    def quad(pts, t=0):
        vs = []
        for p in pts:
            p = (float(p[0]), 0.0 if abs(p[1]) < 1e-4 else float(p[1]), float(p[2])); key = tuple(round(c, 5) for c in p)
            if key not in cache: cache[key] = bm.verts.new(p)
            vs.append(cache[key])
        vs = list(dict.fromkeys(vs))
        if len(vs) > 2 and bm.faces.get(vs) is None: f = bm.faces.new(vs); f.smooth = True; f[lay] = t
    LAY.update(P); TG = TAGS.index("Gloss")
    for nm, A in P.items():
        for a in range(A.shape[0] - 1):
            for b in range(A.shape[1] - 1): quad((A[a, b], A[a + 1, b], A[a + 1, b + 1], A[a, b + 1]), 0)
    fs = list(bm.faces); bm.normal_update(); N = slope(np.array([f.calc_center_median()[:] for f in fs]))
    bmesh.ops.reverse_faces(bm, faces=[f for f, n in zip(fs, N) if f.normal.dot(Vector(n)) < 0])
    return bm, lay


def put(name, material, P, N, F):
    """Mirror a half part and add it, with its own stored normals."""
    P, N = np.asarray(P, float), np.asarray(N, float); n = len(P); mid = abs(P[:, 1]) < 1e-5; P[mid, 1] = 0; N[mid, 1] = 0; N /= np.maximum(np.linalg.norm(N, axis=1), 1e-9)[:, None]
    twin = np.where(mid, np.arange(n), np.arange(n) + n); me = bpy.data.meshes.new(name); fl = [tuple(f) for f in F]
    me.from_pydata(np.concatenate([P, P * (1, -1, 1)]).tolist(), [], fl + [tuple(int(twin[v]) for v in reversed(f)) for f in fl])
    a = me.attributes.new("custom_normal", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", np.concatenate([N, N * (1, -1, 1)]).astype(np.float32).ravel())
    b = bmesh.new(); b.from_mesh(me); bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS"); b.to_mesh(me); b.free()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.materials.append(S.mat(material)); o = bpy.data.objects.new(name, me); S.COL.objects.link(o); return o


# ---------------------------------------------------------------- parts: tag -> object, material, depth, what the walls around it are made of, direction
PARTS = {"Paint": ("Body", "Paint", 0, "Paint", None), "Glass": ("Glass", "Glass", 0, "Gloss", None), "Gloss": ("Pillars_Black", "Gloss", 0, "Gloss", None),
         "Cowl": ("Cowl", "Trim", 0, "Trim", None), "Gap": ("Panel_Gaps", "Trim", -.004, "Trim", None), "Lamp": (None, None, 0, None, None), "Arch": (None, None, 0, None, None),
         "TailLamp": ("Lamp_Housings", "Gloss", -.010, "Gloss", None), "Grille": ("Grille", "Grille", -.045, "Gloss", (-1, 0, 0)), "Front": ("Front_Black", "Gloss", -.003, "Gloss", None),
         "Slot": ("Grille", "Grille", -.035, "Gloss", (-1, 0, 0)), "Valance": ("Lower_Valance", "Trim", -.004, "Paint", None), "PlateR": ("Body", "Paint", -.022, "Paint", (1, 0, 0)),
         "PlateF": ("Body", "Paint", -.022, "Paint", (-1, 0, 0)), "Pipe": ("Lower_Valance", "Trim", -.06, "Trim", (1, 0, 0)), "Cup": ("Handle_Cups", "Gloss", -.014, "Gloss", None),
         "MarkR": ("Reflectors", "Reflector", -.002, "Gloss", None), "MarkF": ("Reflectors_Front", "LightAmber", -.002, "Gloss", None), "Flare": ("Flare_Trim", "Paint", .007, "Paint", None), "Pad": ("Step_Pad", "Trim", .004, "Trim", None),
         "Rocker": ("Rocker_Trim", "Trim", .004, "Trim", None)}
TAGS = list(PARTS); WELLS = []
WALL = {"Paint": "Body", "Gloss": "Pillars_Black", "Trim": "Trim_Black"}


class Wrap:
    """Unrolls the nose or tail: s = metres outward from the middle, z = height."""
    def __init__(self, cx, sx, z0):
        self.c, self.sx = (cx, 0.), sx; self.th = np.radians(np.linspace(.02, 80, 161)); P = np.array([self.ray(t, z0) for t in self.th])
        self.s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    def ray(self, t, z):
        d = np.array([self.sx * math.cos(t), math.sin(t), 0.]); lo, hi = 0., 4.
        for _ in range(30):
            m = (lo + hi) / 2; q = np.array([self.c[0], 0., z]) + d * m
            if field(q[None])[0] < 0: lo = m
            else: hi = m
        return np.array([self.c[0], 0., z]) + d * lo
    def a(self, x, y, z):
        """The (s, z) of a point given by its plan position."""
        return (float(np.interp(math.atan2(y, self.sx * (x - self.c[0])), self.th, self.s)), z)
    def uv(self, p): return np.stack([np.interp(np.arctan2(p[:, 1], self.sx * (p[:, 0] - self.c[0])), self.th, self.s), p[:, 2] + (.7 * np.maximum(self.lip(p) - np.hypot(p[:, 0] - self.c[0], p[:, 1]), 0) * (p[:, 2] > .985) if self.sx > 0 else 0)], -1)
    def lip(self, p):
        """How far out the nose reaches at .985 m: above that the outline coordinates run on over the hood."""
        if not hasattr(self, "rim"): self.rim = np.hypot(*(rays(self.c[0], 1, np.degrees(self.th), .985) - (self.c[0], 0, 0)).T[:2])
        return np.interp(np.arctan2(p[:, 1], p[:, 0] - self.c[0]), self.th, self.rim)
    def y(self, y, z):
        """The (s, z) of the point on the end face at distance y from the middle."""
        return (float(self.uv(land([[3.95 if self.sx > 0 else -1.0, y, z]], "x"))[0, 0]), z) if y > 0 else (y, z)
    def x(self, x, z):
        """The (s, z) of the point on the body side at length x."""
        return (float(self.uv(land([[x, .9, z]], "y"))[0, 0]), z)


def grow(pts, d):
    """Closed polygon moved outward by d (mitred)."""
    p = np.array(pts, float); n = len(p); area = sum(p[i, 0] * p[(i + 1) % n, 1] - p[(i + 1) % n, 0] * p[i, 1] for i in range(n))
    if area < 0: p = p[::-1]
    out = []
    for i in range(n):
        a, b, c = p[i - 1], p[i], p[(i + 1) % n]; e1, e2 = b - a, c - b; n1 = np.array([e1[1], -e1[0]]) / np.linalg.norm(e1); n2 = np.array([e2[1], -e2[0]]) / np.linalg.norm(e2)
        out.append(b + (n1 + n2) / (1 + n1 @ n2) * d)
    return np.array(out)


def poly(pts, r=.03, d=.05): return dense(round_poly(pts, r, 5), d, True)


def arch(cx, R, a0=-34, a1=214, n=70):
    a = np.radians(np.linspace(a0, a1, n)); return np.stack([cx + R * np.cos(a), TIRE_R + R * np.sin(a)], -1)


def flank(c, n): return (c[:, 1] > .5) & (n[:, 1] > .02) & (c[:, 2] < belt(c[:, 0]) + .05)
def side_all(c, n): return (c[:, 1] > .4) & (n[:, 1] > .25)


LAY = {}


def gpt(A, t, j):
    """Point on a patch grid A at fractional row t and column j (j < 0 is the mirror side)."""
    if j < 0: p = gpt(A, t, -j); p[1] = -p[1]; return p
    t = float(np.clip(t, 0, A.shape[0] - 1 - 1e-9)); j = float(np.clip(j, 0, A.shape[1] - 1 - 1e-9)); a, b = int(t), int(j); u, v = t - a, j - b
    return A[a, b] * (1 - u) * (1 - v) + A[a + 1, b] * u * (1 - v) + A[a, b + 1] * (1 - u) * v + A[a + 1, b + 1] * u * v


def gpoly(A, t0, t1, j0, j1, r=.8, n=6):
    """Rounded rectangle in the index space of a patch, as 3D points."""
    c = [(t0, j0), (t1, j0), (t1, j1), (t0, j1)]; q = []
    for k in range(4):
        (a, b), (e, f) = c[k], c[(k + 1) % 4]; p0, p1, p2 = np.array(c[k - 1], float), np.array(c[k], float), np.array(c[(k + 1) % 4], float)
        u, v = p0 - p1, p2 - p1; u /= np.linalg.norm(u); v /= np.linalg.norm(v)
        for s in np.linspace(0, 1, n): q.append((p1 + u * r) * (1 - s) ** 2 + p1 * 2 * s * (1 - s) + (p1 + v * r) * s * s)
    return np.array([gpt(A, a, b) for a, b in q])


def features(bm, lay):
    """Every cut line on the car."""
    cut = lambda path, uv, where, t=None: imprint(bm, lay, path, uv, where, None if t is None else TAGS.index(t))
    xz = lambda p: p[:, [0, 2]]; xy = lambda p: p[:, :2]; yz = lambda p: p[:, 1:]
    g = lambda pts, uv, where, d=.11, w=.0085: cut(band(dense(pts, d), w), uv, where, "Gap")
    ring = lambda o: np.concatenate([o, [(o[-1, 0], .06), (o[0, 0], .06)]])
    # ---- wheel openings: a thin raised lip, then the opening inside it
    for cx in (0., WB): cut(ring(arch(cx, ARCH_R + .030)), xz, flank, "Flare")
    # ---- sill and door shut lines
    cut(poly([(.36, .20), (2.68, .20), (2.68, .292), (.36, .292)], .004), xz, flank, "Rocker")
    sill = .402; g([(.497, sill), (1.2, sill), (1.8, sill), (2.43, sill)], xz, flank, .14)
    g(spline([(2.300, 1.150), (2.368, 1.10), (2.392, .98), (2.398, .75), (2.395, .55), (2.375, sill)], 11), xz, side_all, 9)
    g(spline([(1.262, 1.21), (1.270, 1.02), (1.290, .80), (1.300, .60), (1.302, sill)], 9), xz, side_all, 9)
    g(spline([(.452, 1.655), (.330, 1.50), (.215, 1.36), (.155, 1.22), (.150, 1.08), (.205, .955), (.330, .830), (.432, .690), (.482, .55), (.497, sill)], 22), xz, side_all, 9)
    g(spline([(.452, 1.655), (.50, 1.672), (.62, 1.680), (1.2, 1.678), (1.50, 1.655), (1.66, 1.618), (1.85, 1.537), (2.05, 1.428), (2.20, 1.325), (2.285, 1.235), (2.300, 1.150)], 24), xz, side_all, 9)     # round the door frames
    for x, z in HANDLES: cut([(x + .066 * np.sign(math.cos(a)) * abs(math.cos(a)) ** .7, z - .003 + .025 * np.sign(math.sin(a)) * abs(math.sin(a)) ** .8) for a in np.linspace(0, 2 * math.pi, 14, endpoint=False)], xz, flank, "Cup")
    # ---- side glass: front and rear door panes with a black post between them, quarter pane on its own
    b = lambda x, d=.012: (x, float(belt(x)) + d)
    U = [b(2.205), b(1.7), b(1.28), b(.8), b(.315), (.36, 1.43), (.50, 1.605), (.585, 1.632), (.9, 1.640), (1.28, 1.633), (1.46, 1.610), (1.62, 1.570), (1.80, 1.492), (2.00, 1.375), (2.13, 1.280)]
    RG = [b(1.215, .026), b(.8, .026), b(.342, .026), (.388, 1.42), (.515, 1.585), (.60, 1.616), (.9, 1.624), (1.185, 1.620)]
    FG = [b(2.165, .026), b(1.7, .026), b(1.375, .026), (1.335, 1.612), (1.46, 1.593), (1.61, 1.552), (1.785, 1.477), (1.98, 1.362), (2.10, 1.272)]
    Q = [b(-.635, .022), b(-.2, .022), b(.02, .030), (.11, 1.355), (.235, 1.510), (.315, 1.610), (.24, 1.632), (-.05, 1.632), (-.25, 1.612), (-.40, 1.560), (-.535, 1.450), (-.625, 1.350)]
    cut(poly(grow(U, .006), .05), xz, side_all, "Gloss"); cut(poly(FG, .035), xz, side_all, "Glass"); cut(poly(RG, .045), xz, side_all, "Glass")
    cut(poly(grow(Q, .010), .055), xz, side_all, "Gloss"); cut(poly(Q, .05), xz, side_all, "Glass")
    # ---- windshield and rear glass: black border, then the glass
    ws = lambda c, n: (n[:, 2] > .3) & (c[:, 0] > 1.6) & (c[:, 2] > 1.12)
    def screen(d):
        lo = [(2.655 - .150 * (v / .712) ** 2 + d, v) for v in (.3, .5, .64)] + [(2.505, .712 + d)]; hi = [(1.805 + .020 * (v / .6) ** 2 - d, v) for v in (0, .3, .5)] + [(1.825 - d, .598 + d)]
        q = [(2.655 + d, 0.)] + lo + hi[::-1]; return poly(q[1:-1] + [(a, -b_) for a, b_ in hi[:3]][1:] + [(a, -b_) for a, b_ in lo[::-1][1:]], .045)
    cut(screen(.012), xy, ws, "Gloss"); cut(screen(-.012), xy, ws, "Glass")
    rg = lambda c, n: (n[:, 0] < -.2) & (c[:, 2] > 1.2) & (c[:, 0] < -.45)
    back = lambda d: poly([(-.05, 1.262 - d), (.25, 1.265 - d), (.45, 1.274 - d), (.60, 1.290 - d), (.700 + d, 1.306 - d), (.665 + d, 1.43), (.618 + d, 1.58), (.600 + d, 1.64), (.3, 1.66), (-.05, 1.66)], .035)
    cut(back(.007), yz, rg, "Gloss"); cut(back(-.004), yz, rg, "Glass")
    # ---- hood: shut lines along the fenders
    H = LAY["H"]; path = [(h[0], h[1] - .012) for h in H[:-1, -1]] + [(3.55, .770)]
    path = [(2.545, .745), (2.8, .762), (3.1, .773), (3.35, .782), (3.44, .790), (3.500, .800)]
    g(spline(path, 20), xy, lambda c, n: (n[:, 2] > .1) & (c[:, 0] > 2.4) & (c[:, 2] > .94), 9)
    # ---- nose
    W = WN; nose_ = lambda c, n: (c[:, 0] > 3.2) & (c[:, 2] < 1.03) & (n[:, 2] < .93)
    Y = lambda y, z: W.y(y, z); A = W.a
    G = lambda pts, r=.02, d=.05: dense(round_poly([Y(*q) if len(q) == 2 and q[0] > 0 else A(*q) if len(q) == 3 else q for q in pts], r), d, True)
    cut(G(LAMP_OUT, .012), W.uv, lambda c, n: (c[:, 0] > 3.2) & (c[:, 2] < 1.12), "Lamp")
    cut(G(GRILLE_OUT, .022), W.uv, nose_, "Front"); cut(G(GRILLE_IN, .020), W.uv, nose_, "Grille")
    cut(G([(-.05, .578), (.30, .578), (.50, .566), (.60, .455), (.600, .405), (.565, .378), (.30, .368), (-.05, .366)], .025), W.uv, nose_, "Slot")
    cut(G(VENT, .015), W.uv, nose_, "Slot")
    cut(G([(-.05, .298), (.40, .298), (.70, .296), (3.60, .86, .292), (3.40, .89, .288), (3.40, .89, .20), (3.60, .86, .20), (3.78, .70, .20), (-.05, .20)], .004), W.uv, nose_, "Valance")
    cut(G([(3.470, .92, .715), (3.438, .93, .715), (3.468, .93, .650), (3.512, .91, .575), (3.550, .90, .580), (3.505, .91, .655)], .008), W.uv, nose_, "MarkF")
    g([A(3.440, .875, .895), A(3.425, .90, .83), A(3.400, .93, .775)], W.uv, nose_, 9)
    g([Y(v, z) for v, z in ((0, 1.004), (.20, 1.002), (.38, .994), (.485, .982))] , W.uv, nose_, .10) if 0 else None
    # ---- tail
    W = WT; tail_ = lambda c, n: (c[:, 0] < -.28) & (c[:, 2] < 1.27)
    Y = lambda y, z: W.y(y, z); A = W.a
    cut(G(TAIL_OUT, .010), W.uv, lambda c, n: (c[:, 0] < -.40) & (c[:, 2] < 1.40), "TailLamp")
    cut(G([(-.05, .484), (.30, .484), (.46, .488), (.56, .500), (.66, .492), (.76, .476), (-.80, .86, .470), (-.58, .90, .466), (-.385, .93, .462), (-.385, .93, .18), (-.80, .86, .18), (-.95, .70, .18), (-.05, .18)], .010), W.uv, tail_, "Valance")
    cut([Y(.555 + .066 * math.cos(a), .402 + .048 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 18, endpoint=False)], W.uv, tail_, "Pipe")
    cut(G([(-.05, .738), (.30, .738), (.565, .738), (.590, .700), (.30, .700), (-.05, .700)], .006), W.uv, tail_, "Pad")
    g([Y(.688, 1.300), Y(.684, 1.195)], W.uv, tail_, 9); g(spline([Y(.672, .985), Y(.660, .90), Y(.630, .80), Y(.595, .742)], 8), W.uv, tail_, 9)
    g(spline([A(-.880, .83, .985), A(-.84, .85, .950), A(-.76, .88, .930), A(-.64, .91, .918), A(-.53, .93, .900)], 10), W.uv, lambda c, n: (c[:, 0] < -.3) & (c[:, 2] < 1.27), 9)
    g(spline([(-.535, .901), (-.43, .875), (-.34, .825), (-.262, .768)], 7), xz, flank, 9)
    for cx in (0., WB): cut(ring(arch(cx, ARCH_R)), xz, flank, "Arch")                     # last, so every band stops at the opening


HANDLES = ((1.500, 1.045), (.385, 1.082))
# outlines on the nose and tail: (y, z) on the front, or (x, y, z) where they run round the corner
GRILLE_OUT = [(-.05, .987), (.20, .986), (.38, .980), (.492, .970), (.520, .930), (.575, .822), (.565, .800), (.520, .774), (.470, .770), (.425, .785), (.375, .822), (.330, .832), (.15, .834), (-.05, .834)]
GRILLE_IN = [(-.05, .973), (.20, .972), (.37, .966), (.462, .956), (.490, .915), (.530, .830), (.520, .812), (.492, .797), (.462, .797), (.432, .812), (.385, .850), (.335, .860), (.15, .862), (-.05, .862)]
LAMP_OUT = [(.512, .970), (.60, .979), (.70, .983), (3.500, .80, .980), (3.460, .850, .955), (3.440, .875, .912), (3.462, .865, .868), (.760, .838), (.70, .831), (.592, .822)]
VENT = [(.600, .645), (.70, .655), (.790, .650), (.832, .625), (.838, .56), (.835, .47), (.815, .437), (.785, .440), (.765, .50), (.735, .575), (.700, .606), (.615, .612)]
TAIL_OUT = [(-.05, 1.198), (.40, 1.199), (.70, 1.198), (-.865, .84, 1.190), (-.822, .868, 1.176), (-.826, .868, 1.140), (-.870, .845, 1.020), (-.905, .82, .988), (.66, .972), (.500, .972), (.465, .985), (.372, 1.128), (.340, 1.140), (-.05, 1.142)]


def build_body():
    global WN, WT
    bm, lay = shell(); WN, WT = Wrap(3.10, 1, .72), Wrap(-.15, -1, .93)
    features(bm, lay); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.0008); untwist(bm, lay); bm.verts.index_update(); bm.normal_update()
    co = np.array([v.co[:] for v in bm.verts]); nb = slope(co); parts = {}
    def part(t): name, m = PARTS[t][0], PARTS[t][1]; return parts.setdefault((name, m), ([], [], [], {}))
    def at(v, t):
        d, way = PARTS[t][2], PARTS[t][4]; return co[v] + (np.array(way) * -d if way else nb[v] * d)
    for f in bm.faces:
        t = TAGS[f[lay]]
        if t in ("Lamp", "Arch"): continue                # open holes: filled by their own parts
        P, N, F, ix = part(t); q = []
        for v in f.verts:
            k = (v.index, t)
            if k not in ix: ix[k] = len(P); P.append(at(v.index, t)); N.append(nb[v.index])
            q.append(ix[k])
        F.append(q)
    walls = {}
    for e in bm.edges:                                      # one wall wherever two depths meet
        if len(e.link_faces) != 2: continue
        l0 = e.link_loops[0]; a, b = TAGS[l0.face[lay]], TAGS[l0.link_loop_radial_next.face[lay]]
        if a == b or {a, b} & {"Lamp", "Arch"} or (PARTS[a][2] == PARTS[b][2] and PARTS[a][4] == PARTS[b][4]): continue
        u, v = l0.vert.index, l0.link_loop_next.vert.index; hi, lo = (a, b) if PARTS[a][2] > PARTS[b][2] else (b, a)
        if hi == b: u, v = v, u                              # u to v runs the way the high face winds
        m = PARTS[hi][3] if PARTS[hi][2] > 0 else PARTS[lo][3]; name = "Panel_Gaps" if "Gap" in (hi, lo) else WALL[m]
        walls.setdefault((name, m), []).append((u, v, hi, lo))
    for (name, m), L in walls.items():
        P, N, F, ix = parts.setdefault((name, m), ([], [], [], {}))
        for u, v, hi, lo in L:
            q = [at(v, hi), at(u, hi), at(u, lo), at(v, lo)]; n = np.cross(q[1] - q[0], q[3] - q[0]); n /= max(np.linalg.norm(n), 1e-12)
            ks = [("w", v, hi, lo, 0), ("w", u, hi, lo, 0), ("w", u, hi, lo, 1), ("w", v, hi, lo, 1)]
            for k, p in zip(ks, q):
                if k not in ix: ix[k] = len(P); P.append(p); N.append(np.zeros(3))
                N[ix[k]] = N[ix[k]] + n
            F.append([ix[k] for k in ks])
    bm.free()
    for (name, m), (P, N, F, _) in parts.items(): put(name, m, P, N, F)
    build_wells()


def build_wells():
    """Dark tunnel behind each wheel opening."""
    b = bmesh.new()
    for cx in (0., WB):
        a = np.radians(np.linspace(-33, 213, 70)); lip = land(np.stack([cx + ARCH_R * np.cos(a), 0 * a + .93, TIRE_R + ARCH_R * np.sin(a)], -1), "y"); lip = lip[lip[:, 2] > .237]
        rows = [[b.verts.new((p[0] + (cx - p[0]) * g, p[1] - d, p[2] + (TIRE_R - p[2]) * g)) for p in lip] for d, g in ((.0005, 0), (.030, -.02), (.40, -.05))]
        for u, v in zip(rows, rows[1:]):
            for q in range(len(lip) - 1): b.faces.new((u[q], u[q + 1], v[q + 1], v[q]))
        n = len(lip)
        for q in range(n // 2):
            c = list(dict.fromkeys([rows[-1][q], rows[-1][q + 1], rows[-1][n - 2 - q], rows[-1][n - 1 - q]]))
            if len(c) > 2: b.faces.new(c)
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); seen = set()
    for f0 in b.faces[:]:
        if f0 in seen: continue
        part, todo = {f0}, [f0]
        while todo:
            for e in todo.pop().edges:
                for f in e.link_faces:
                    if f not in part: part.add(f); todo.append(f)
        seen |= part; cx = 0 if f0.calc_center_median().x < 1.5 else WB
        if sum(f.calc_area() * (1 if f.normal.dot(Vector((cx, .9, TIRE_R)) - f.calc_center_median()) > 0 else -1) for f in part) < 0: bmesh.ops.reverse_faces(b, faces=list(part))
    o = S.add("Wheel_Wells", "Trim", b, 35); m = o.modifiers.new("Mirror", "MIRROR"); m.use_axis = (False, True, False); m.use_clip = True; m.merge_threshold = .0005


def build_all():
    c = bpy.data.collections.get(COLL) or bpy.data.collections.new(COLL)
    if c.name not in bpy.context.scene.collection.children: bpy.context.scene.collection.children.link(c)
    for o in list(c.objects): bpy.data.objects.remove(o, do_unlink=True)
    S.COL = c
    S.MATS.update({"Paint": ((.62, .63, .64), 0, .36), "Glass": ((.022, .027, .032), 0, .06), "Gloss": ((.009, .009, .010), 0, .22), "Reflector": ((.55, .012, .012), 0, .18),
                   "BarGlass": ((.5, .5, .52), 0, .05), "Interior": ((.085, .085, .09), 0, .7), "LampTrim": ((.30, .30, .31), .7, .30), "LampLens": ((.62, .65, .68), .2, .10), "LampClear": ((.34, .35, .37), .2, .15),
                   "HeadLED": ((.50, .52, .55), 0, .2), "TailLED": ((.85, .005, .005), 0, .2), "TailLens": ((.36, .006, .009), 0, .08), "PlateWhite": ((.72, .74, .78), 0, .35), "LampGlass": ((.05, .05, .055), 0, .03),
                   "LampChrome": ((.60, .61, .63), 1, .20), "Steel": ((.30, .30, .31), .9, .30), "Grille": ((.004, .004, .004), 0, .9), "Trim": ((.022, .022, .024), 0, .55), "Mesh": ((.115, .115, .12), .5, .30)}); S.GLOW.update({"HeadLED": 1.6, "TailLED": .9})
    S.MATS["Rim"] = ((.020, .020, .021), .5, .26)
    build_body(); mirror_new(build_headlamp); mirror_new(build_taillamp); mirror_new(build_nose_mesh); build_details(); build_lightbar(); build_push_bumper(); build_running_boards(); build_spotlight(); build_small_gear(); build_interior(); join_parts(); glass_look(); build_wheels()
    S.rbox("Underbody", "Trim", (3.8, 1.3, .04), (1.5, 0, .245), bevel=0)
    return report()


# ---------------------------------------------------------------- lamps, mirrors, handles, rails, wheels
class Skin:
    """A point on the body at (s, z) round a corner, d out of it. s is the metres round the corner from the middle."""
    def __init__(self, W): self.W = W
    def pt(self, s, z, d=0.0):
        W = self.W; s, z, d = np.broadcast_arrays(*(np.asarray(v, float) for v in (s, z, d))); th = np.interp(s.ravel(), W.s, W.th); z = z.ravel(); lo, hi = 0 * th + .1, 0 * th + 1.4
        P = lambda r: np.stack([W.c[0] + W.sx * r * np.cos(th), r * np.sin(th), z], -1)
        for _ in range(26): m = (lo + hi) / 2; i = field(P(m)) < 0; lo, hi = np.where(i, m, lo), np.where(i, hi, m)
        p = P(lo); n = slope(p, field, .035); h = n * (1, 1, .25); h /= np.linalg.norm(h, axis=1)[:, None]
        return p + h * d.ravel()[:, None], n


def sheet(name, material, K, rows, closed=False, floor=False, smooth=35):
    """Skin through rows of (s, z, depth) on a Skin, facing out."""
    b = bmesh.new(); R = [np.array(r, float) for r in rows]; V_ = [[b.verts.new(p) for p in K.pt(r[:, 0], r[:, 1], r[:, 2])[0]] for r in R]; n = len(V_[0])
    for u, v in zip(V_, V_[1:]):
        for i in range(n if closed else n - 1): b.faces.new((u[i], u[(i + 1) % n], v[(i + 1) % n], v[i]))
    if floor:
        v = V_[-1]
        for i in range((n - 1) // 2): b.faces.new(list(dict.fromkeys((v[i], v[i + 1], v[n - 2 - i], v[n - 1 - i]))))
    b.normal_update(); m = np.concatenate(R).mean(0); o = Vector(K.pt(m[0], m[1])[1][0])
    if sum(f.normal.dot(o) * f.calc_area() for f in b.faces) < 0: bmesh.ops.reverse_faces(b, faces=b.faces[:])
    return S.add(name, material, b, smooth)


def ribbon(name, material, K, path, w, d, d2=None):
    """A band w wide along a path of (s, z)."""
    p = np.array(path, float); t = np.gradient(p, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]; n = np.stack([-t[:, 1], t[:, 0]], -1) * w / 2; dd = np.full(len(p), d) if d2 is None else np.linspace(d, d2, len(p))
    return sheet(name, material, K, [np.column_stack([p - n, dd]), np.column_stack([p + n, dd])])


def edges(pts):
    """Top and bottom lists of (s, z) -> function (t, v) giving the point at t along and v up."""
    T, B = [np.array(q, float) for q in pts]
    def at(t, v):
        t = np.asarray(t, float); v = np.asarray(v, float)[..., None]; i = t * (len(T) - 1); a = np.clip(i.astype(int), 0, len(T) - 2); f = (i - a)[..., None]
        lo = B[a] * (1 - f) + B[a + 1] * f; hi = T[a] * (1 - f) + T[a + 1] * f; return lo * (1 - v) + hi * v
    return at


def lamp_lists():
    """Headlamp outline as a top and a bottom edge, inner end to outer tip."""
    Y, A = WN.y, WN.a; tip = A(3.440, .875, .912)
    T = [Y(.512, .970), Y(.56, .975), Y(.60, .979), Y(.65, .981), Y(.70, .983), A(3.560, .75, .982), A(3.500, .80, .980), A(3.460, .850, .955), tip]
    B = [Y(.592, .822), Y(.62, .824), Y(.65, .827), Y(.69, .830), Y(.73, .834), Y(.760, .838), A(3.505, .825, .852), A(3.462, .865, .868), tip]
    return T, B


def build_headlamp():
    """Clear cover flush with the body over a deep black housing: two projectors in angular bezels, a light strip that runs round the outline, amber at the outer end."""
    K = Skin(WN); T, B = lamp_lists(); at = edges((T, B)); t = np.linspace(0, 1, 34); d3 = lambda p, d: np.column_stack([p, np.broadcast_to(d, len(p))])
    sheet("Headlight_Lens", "LampGlass", K, [d3(at(t, v), -.0025) for v in (0, .33, .67, 1)], smooth=60)
    sheet("Lamp_Housings", "Gloss", K, [d3(at(t, v), d) for v, d in ((0, 0), (.04, -.014), (.10, -.050), (.5, -.062), (.90, -.050), (.96, -.014), (1, 0))])
    o = np.concatenate([at(np.linspace(0, .999, 22), 1.), at(np.linspace(.999, 0, 22), 0.)]); z = o[:, 1].mean()
    hook = [*at(np.linspace(.05, .80, 20), .90), *at(np.array([.86, .895, .905, .895, .86]), np.array([.88, .76, .55, .34, .18])), *at(np.linspace(.78, .16, 14), .115)]
    ribbon("Headlight_DRL", "HeadLED", K, hook, .0085, -.0135)                                # one bright line: along the top, round the outer end, back along the bottom
    cell = lambda c, w, h, d: [(c[0] + x * w, c[1] + y * h, d) for x, y in ((-1, .10), (-.72, .80), (-.2, 1), (.62, .92), (1, .25), (.80, -.62), (.25, -1), (-.70, -.86))]
    ring = lambda c, r, d, n=14: [(c[0] + r * math.cos(w), c[1] + r * math.sin(w), d) for w in np.linspace(0, 2 * math.pi, n, endpoint=False)]
    for tt, w in ((.27, .062), (.60, .056)):
        c = at(tt, .50)
        sheet("Headlight_Bezels", "LampTrim", K, [cell(c, w, .046, -.052), cell(c, w * .97, .044, -.020), cell(c, w * .86, .037, -.020), cell(c, w * .74, .031, -.046)], True, True)
        sheet("Headlight_Projectors", "LampLens", K, [ring(c, .0265, -.044), ring(c, .0245, -.034), ring(c, .015, -.028), ring(c, .002, -.0255)], True)
    c0, c1 = at(.70, .30), at(.86, .34); ribbon("Headlight_Amber", "LightAmber", K, [c0, (c0 + c1) / 2, c1], .012, -.026)


def build_taillamp():
    """One loop of red light across the whole tail, wide at the ends: clear reverse light on top, red bars below, split at the tailgate."""
    K = Skin(WT); Y, A = WT.y, WT.a; d3 = lambda p, d: np.column_stack([p, np.broadcast_to(d, len(p))])
    pt = lambda q: np.array(Y(*q) if len(q) == 2 else A(*q))
    def pane(nm, m, c, d, n=7, k=3):                          # four corners: inner top, outer top, outer bottom, inner bottom
        a, b, e, f = map(pt, c); u = np.linspace(0, 1, n)[:, None]; sheet(nm, m, K, [d3((a * (1 - u) + b * u) * (1 - v) + (f * (1 - u) + e * u) * v, d) for v in np.linspace(0, 1, k)])
    loop = [(-.01, 1.187), *[Y(y, 1.187) for y in (.15, .30, .45, .58, .70)], A(-.880, .83, 1.183), A(-.843, .858, 1.176), A(-.832, .865, 1.162), A(-.838, .862, 1.130), A(-.866, .845, 1.050), A(-.884, .835, 1.005), A(-.905, .82, .993),
            *[Y(y, .983) for y in (.72, .60, .515)], Y(.485, .992), Y(.455, 1.033), Y(.395, 1.117), Y(.365, 1.141), Y(.335, 1.152), Y(.17, 1.1535), (-.01, 1.1535)]
    ribbon("Taillight_LED", "TailLED", K, dense(loop, .035), .0125, -.0015)
    I0, I1, O0 = .655, .655, .690
    pane("Reverse_Light", "LampClear", [(.425, 1.166), (I0, 1.166), (I0, 1.092), (.470, 1.092)], -.005); pane("Reverse_Light", "LampClear", [(O0, 1.166), (-.888, .825, 1.163), (-.915, .81, 1.092), (O0, 1.092)], -.005, 5)
    for z1, z2, y1 in ((1.084, 1.058, .474), (1.050, 1.028, .492), (1.020, 1.001, .508)):
        pane("Taillight_Lens", "TailLens", [(y1, z1), (I0, z1), (I0, z2), (y1 + .014, z2)], -.005, 6, 2)
        e = {1.084: -.890, 1.050: -.896, 1.020: -.906}[z1]; pane("Taillight_Lens", "TailLens", [(O0, z1), (e, .825, z1), (e - .012, .82, z2), (O0, z2)], -.005, 6, 2)
    pane("Taillight_Lens", "TailLens", [(-.878, .833, 1.160), (-.856, .850, 1.155), (-.884, .835, 1.062), (-.905, .82, 1.092)], -.005, 3)


def lattice(name, K, region, hole, w, h, d, t=.0035):
    """Diamond mesh of flat wire on the nose, kept inside a (s, z) outline."""
    b = bmesh.new(); poly_ = np.asarray(region, float); s1 = poly_[:, 0].max() + w; z0_, z1 = poly_[:, 1].min() - h, poly_[:, 1].max() + h; A, B = [], []
    for r in range(int((z1 - z0_) / h * 2) + 2):
        for c in range(int(s1 / w) + 2):
            x, z = (c + .5 * (r % 2)) * w, z0_ + r * h / 2
            for sg in (1, -1):
                p = [np.array((x + sg * w * .10, z)), np.array((x + sg * w * .40, z + h / 2))]
                A.append(p[0]); B.append(p[1])
                if sg > 0: A.append(np.array((x - w * .10, z))); B.append(p[0])
    A, B = np.array(A), np.array(B); ok = (A[:, 0] > -.004) & (B[:, 0] > -.004) & inside(A, poly_) & inside(B, poly_); A, B = A[ok], B[ok]
    v = B - A; n = np.stack([-v[:, 1], v[:, 0]], -1); n /= np.linalg.norm(n, axis=1)[:, None]; n *= t / 2
    q = np.stack([A - n, B - n, B + n, A + n], 1); P, N = K.pt(q[..., 0].ravel(), q[..., 1].ravel(), d); P = P.reshape(-1, 4, 3)
    for f in P: b.faces.new([b.verts.new(p) for p in f])
    b.normal_update(); bmesh.ops.reverse_faces(b, faces=[f for f in b.faces if f.normal.x < 0]); return S.add(name, "Mesh", b, 35)


def build_nose_mesh():
    K = Skin(WN); Y = lambda q: WN.y(*q) if q[0] > 0 else q
    lattice("Grille_Mesh", K, dense(round_poly(grow([Y(q) for q in GRILLE_IN], .020), .02), .05, True), None, .056, .032, -.022)
    lattice("Grille_Mesh", K, dense(round_poly([Y(q) for q in [(-.05, .488), (.585, .480), (.606, .440), (.596, .400), (.565, .374), (-.05, .362)]], .02), .05, True), None, .056, .032, -.020)
    r = [[(0., z, d), *[(WN.y(y, z)[0], z, d) for y in (.15, .30, .42, .50, e)]] for z, d, e in ((.574, -.030, .515), (.566, -.004, .520), (.505, -.004, .560), (.494, -.030, .565))]
    sheet("Intake_Bar", "Trim", K, r)                                                         # solid bar over the mesh
    for k in range(4):                                                                        # fins in the corner vents
        z = .575 - .034 * k; ribbon("Vent_Fins", "Trim", K, [WN.y(.772 - .004 * k, z - .006), WN.y(.80, z), WN.y(.832, z + .006)], .009, -.010)


# ---------------------------------------------------------------- handles, mirrors, plates, exhaust, spoiler
def build_details():
    for x, z in HANDLES:                                # pull bar over a dark cup
        w = float(land([[x, .9, z]], "y")[0, 1]); S.rbox("Door_Handles", "Paint", (.170, .016, .027), (x, w + .015, z + .003), bevel=.007, seg=1, mirror=True)
        for d in (-.075, .075): S.rbox("Door_Handles", "Paint", (.018, .024, .023), (x + d, w + .001, z + .003), bevel=0, mirror=True)
    def house(p):                                       # flat at the back, lower and swept back toward the tip
        p = p.copy(); t = p.y / .115; p.z *= 1 - .22 * max(t, 0) ** 2; p.x = max(p.x - .030 * max(t, 0) ** 2 if p.x > 0 else p.x, -.055); return p
    o = blob("Mirrors", "Gloss", (.165, .225, .150), (2.105, .985, 1.272), 3.6, shape=house); twin(o)
    S.rbox("Mirrors", "Gloss", (.085, .130, .045), (2.185, .860, 1.196), rot=(.22, 0, 0), bevel=.012, seg=1, mirror=True)
    S.rbox("Mirror_Glass", "Chrome", (.006, .180, .104), (2.0485, .982, 1.272), bevel=0, mirror=True)
    X = lambda y, z, e: float(land([[e, y, z]], "x")[0, 0])
    xr = X(0, 1.045, -1.0) - .006; S.rbox("Plate", "PlateWhite", (.006, .305, .152), (xr, 0, 1.045), bevel=0); S.rbox("Plate_Frame", "Gloss", (.010, .322, .169), (xr + .005, 0, 1.045), bevel=0)
    xf = X(0, .57, 3.95) + .016; S.rbox("Plate", "PlateWhite", (.006, .305, .152), (xf, 0, .585), bevel=0); S.rbox("Plate_Frame", "Trim", (.034, .335, .185), (xf - .018, 0, .585), bevel=.006, seg=1)
    for s in (1, -1):                                   # round exhaust outlets in the black lower bumper
        x = X(.555, .402, -1.0); g = S.lathe([(.036, .13), (.036, .0), (.039, -.004), (.043, .0), (.043, .13)], 18)
        g.transform(Matrix.Translation((x - .012, s * .555, .402)) @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Diagonal((1.22, 1, .95, 1))); S.add("Exhaust", "Steel", g, 40)
    # tow cover between the pipes, tailgate pull, ribs on the step pad
    x = X(0, .40, -1.0); box("Hitch_Cover", "Trim", (.030, .46, .085), (x + .004, 0, .405), rot=(0, .12, 0), bevel=.012)
    x = X(0, .84, -1.0); box("Tailgate_Handle", "Gloss", (.004, .150, .048), (x - .001, 0, .842)); box("Tailgate_Handle", "Paint", (.016, .150, .022), (x - .004, 0, .856), bevel=.006)
    # spoiler: the roof runs on past the glass as a deep visor in body colour, black underneath
    up_, un = [], []
    for y in (-.600, -.590, -.560, -.48, -.36, -.18, 0, .18, .36, .48, .560, .590, .600):
        a = abs(y); k = float(step(a, .44, .60)); R_ = lambda x: float(land([[x, y, 1.9]], "z")[0, 2])
        x0 = -.50; z0_ = R_(x0); xt = -.760 + .050 * (a / .6) ** 2 + .045 * k; zt = 1.694 - .030 * (a / .6) ** 2 - .030 * k; zl = zt - .040 + .006 * k; m = (x0 + xt) / 2
        up_.append([(x0 + .02, y, R_(x0 + .02) - .004), (x0 - .01, y, R_(x0 - .01) + .003), (m, y, (z0_ + zt) / 2 + .013), (xt + .020, y, zt + .003), (xt, y, zt - .006), (xt + .004, y, zl)])
        xb = X(y, 1.625, -1.0) if a < .59 else X(.59, 1.625, -1.0); un.append([(xt + .004, y, zl), (xt + .03, y, zl - .016), (xb + .02, y, 1.612 + .004 * k), (xb + .06, y, 1.63)])
    mid = (-.5, 0, 1.2); loft("Spoiler", "Paint", up_, face=(-.95, 0, 3.4), smooth=40); loft("Spoiler_Under", "Gloss", un, face=(-.95, 0, .9), smooth=40)
    for s in (0, -1):                                   # its closed ends
        a, b = up_[s], un[s]; e = bmesh.new(); vs = [e.verts.new(q) for q in a + b[1:]]; f = e.faces.new(vs); e.normal_update()
        if f.normal.y * a[0][1] < 0: f.normal_flip()
        S.add("Spoiler", "Paint", e, 35)
    box("Spoiler_Light", "TailLED", (.008, .34, .014), (-.742, 0, 1.643), rot=(0, .5, 0), bevel=0)


def glass_look():
    """Smoked cover for the renders: see-through, with a hard reflection."""
    for n, tint in (("LampGlass", (.50, .52, .55)), ("BarGlass", (.86, .89, .93)), ("Glass", (.13, .14, .15))):
        m = S.mat(n); t = m.node_tree; o = next(k for k in t.nodes if k.type == "OUTPUT_MATERIAL"); a, g, f, x = (t.nodes.new("ShaderNode" + k) for k in ("BsdfTransparent", "BsdfGlossy", "Fresnel", "MixShader"))
        a.inputs[0].default_value = (*tint, 1); g.inputs["Roughness"].default_value = .02; f.inputs[0].default_value = 1.55
        for p, q in ((f.outputs[0], x.inputs[0]), (a.outputs[0], x.inputs[1]), (g.outputs[0], x.inputs[2]), (x.outputs[0], o.inputs["Surface"])): t.links.new(p, q)


def build_wheels():
    """One wheel shared by four objects: modelled pursuit tread (vehicle_tire), black steel rim with a ring of round holes, lug nuts, chrome centre cap. Outer face +y."""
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
    TIRE.build_tire(b, uvl, 0)                                                         # 245/50R18 tread, see vehicle_tire.py
    k = (R - .2315) / (TIRE.R - .2315)                                                 # taller sidewall for 265/60R18, same 18 in rim, a little wider
    for v in b.verts:
        r = math.hypot(v.co.x, v.co.z)
        if r > .2315: s = (.2315 + (r - .2315) * k) / r; v.co.x *= s; v.co.z *= s
        v.co.y *= 1.08
    g = skin([ring(r, y, n) for r, y in ((.060, .060), (.092, .045), (.112, .050), (.130, .064))], 1); u = g[-1]
    v = ring(.182, .056, n); skin([v] + [ring(r, y, n) for r, y in ((.197, .030), (.212, .080), (.220, .104), (.2285, .104), (.2315, .098))], 1)
    H = 18; hr, hc, y0 = .0135, .1565, .060; low = []; P = [(w.co.x, w.co.z) for w in u + v]; vs = u + v; E = [(i, (i + 1) % n) for i in range(n)] + [(n + i, n + (i + 1) % n) for i in range(n)]
    for kk in range(H):
        a = 2 * math.pi * (kk + .5) / H; c = np.array([math.cos(a), math.sin(a)]) * hc; o = len(vs); t = [b.verts.new((c[0] + hr * math.cos(q), y0, c[1] + hr * math.sin(q))) for q in np.linspace(0, 2 * math.pi, 9)[:-1]]
        vs += t; P += [(w.co.x, w.co.z) for w in t]; E += [(o + i, o + (i + 1) % 8) for i in range(8)]; d = [b.verts.new((w.co.x, y0 - .016, w.co.z)) for w in t]; low.append(c)
        for i in range(8): f = b.faces.new((t[i], d[i], d[(i + 1) % 8], t[(i + 1) % 8])); f.material_index = 1
    _, _, F, ov, _, _ = delaunay_2d_cdt([Vector(p) for p in P], E, [], 0, 1e-6)
    for t in F:
        q = [vs[ov[i][0]] for i in t]; c = sum((w.co for w in q), Vector()) / 3; r = math.hypot(c.x, c.z)
        if r < .1297 or any(math.hypot(c.x - kq[0], c.z - kq[1]) < hr * .93 for kq in low): continue
        f = b.faces.new(q); f.normal_update(); f.material_index = 1
        if f.normal.y < 0: f.normal_flip()
    cap(ring(.200, .036, 18), 1, .036); cap(ring(.226, -.060, 18), 1, -.060, True)
    for kk in range(5):
        a = 2 * math.pi * (kk + .25) / 5; cx, cz = .088 * math.cos(a), .088 * math.sin(a); q6 = np.linspace(0, 2 * math.pi, 7)[:-1]
        lo = [b.verts.new((cx + .0145 * math.cos(q + a), .047, cz + .0145 * math.sin(q + a))) for q in q6]; hi = [b.verts.new((cx + .0125 * math.cos(q + a), .068, cz + .0125 * math.sin(q + a))) for q in q6]; tp = b.verts.new((cx, .0705, cz))
        for i in range(6):
            f = b.faces.new((lo[i], lo[(i + 1) % 6], hi[(i + 1) % 6], hi[i])); f.material_index = 2; f = b.faces.new((hi[i], hi[(i + 1) % 6], tp)); f.material_index = 2
    cap(skin([ring(r, y, 18) for r, y in ((.030, .106), (.044, .098), (.0475, .090), (.049, .078), (.060, .074), (.063, .058))], 2)[0], 2, .109)
    for f in b.faces: f.smooth = True
    me = bpy.data.meshes.new("Wheel"); b.to_mesh(me); b.free()
    for m in mats: me.materials.append(S.mat(m))
    me.set_sharp_from_angle(angle=math.radians(32))
    for nm, x, s in (("FL", WB, 1), ("FR", WB, -1), ("RL", 0, 1), ("RR", 0, -1)):
        o = bpy.data.objects.new("Wheel_" + nm, me); S.COL.objects.link(o); o.location = (x, s * TRACK / 2, TIRE_R)
        if s < 0: o.rotation_euler = (0, 0, math.pi)


def mirror_new(fn):
    """Run a one-sided builder, then add its mirror image across y = 0."""
    before = set(S.COL.objects); fn()
    for o in [o for o in S.COL.objects if o not in before]:
        b = bmesh.new(); b.from_mesh(o.data)
        for v in b.verts: v.co.y = -v.co.y
        bmesh.ops.reverse_faces(b, faces=b.faces[:]); me = bpy.data.meshes.new(o.name); b.to_mesh(me); b.free()
        for m in o.data.materials: me.materials.append(m)
        me.set_sharp_from_angle(angle=math.radians(35)); S.COL.objects.link(bpy.data.objects.new(o.name, me))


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


# ---------------------------------------------------------------- police kit
BAR_X, BAR_W, BAR_Z = .98, .56, 1.784                  # lightbar: middle, half width, underside (the roof crown is at 1.78)
def bar_mid(y): return BAR_X - .045 * (abs(y) / BAR_W) ** 2
def bar_deep(y): return .130 - .028 * float(step(np.array(abs(y)), .42, .56))


def build_lightbar():
    """Low black tray on two feet, clear covers, LED blocks in two rows. Red on the driver's side, blue on the other. Own objects so an unmarked car can leave it out."""
    ring = lambda y, k, z0, z1, r: [(bar_mid(y) + sx * (bar_deep(y) * k - (r if top else 0)), y, z) for sx, top, z in ((1, 0, z0), (1, 0, z1 - r), (1, 1, z1), (-1, 1, z1), (-1, 0, z1 - r), (-1, 0, z0))]
    ys = [-.566, -.545, -.42, -.2, 0, .2, .42, .545, .566]
    loft("Lightbar_Base", "Trim", [ring(y, .90 if abs(y) > .55 else 1.0, BAR_Z, BAR_Z + .016, .004) for y in ys])
    cover = lambda a: [(bar_mid(a) + x, a, z) for x, z in [(bar_deep(a) * .985, BAR_Z + .016), (bar_deep(a) * .975, BAR_Z + .043), (bar_deep(a) * .90, BAR_Z + .055), (bar_deep(a) * .72, BAR_Z + .060), (-bar_deep(a) * .72, BAR_Z + .060),
                                                   (-bar_deep(a) * .90, BAR_Z + .055), (-bar_deep(a) * .975, BAR_Z + .043), (-bar_deep(a) * .985, BAR_Z + .016)]]
    def end(a, k, dz): return [(bar_mid(a) + (x - bar_mid(a)) * k, a, BAR_Z + .016 + (z - BAR_Z - .016) * dz) for x, _, z in cover(a)]
    loft("Lightbar_Cover", "BarGlass", [cover(y) for y in (-.186, 0, .186)], smooth=50)
    for s in (1, -1):
        loft("Lightbar_Cover", "BarGlass", [cover(s * .194), cover(s * .31), cover(s * .43), cover(s * .52), end(s * .55, .955, .95), end(s * .562, .86, .80)], smooth=50)
        loft("Lightbar_Base", "Trim", [[(bar_mid(.2) + (x - bar_mid(.2)) * 1.012, s * y, BAR_Z + .016 + (z - BAR_Z - .016) * 1.03) for x, _, z in cover(.2)] for y in (.1865, .1935)])
    loft("Lightbar_Base", "Trim", [[(bar_mid(y) + x, y, BAR_Z + z) for x, z in ((.076, .016), (.076, .050), (-.076, .050), (-.076, .016))] for y in (-.51, -.28, 0, .28, .51)])
    pitch = .098
    for s in (1, -1):
        c = "Red" if s > 0 else "Blue"
        for k in range(5):
            y = s * (pitch * (k + .5) + .010 * (k > 1)); z = BAR_Z + .0335
            for f in (1, -1):
                x = bar_mid(y) + f * .081; clear = f > 0 and k == 1; w = .084
                box("Lightbar_Frames", "LampTrim", (.012, w, .031), (x, y, z))
                for j in (-1, 0, 1): box("Lightbar_Clear" if clear else "Lightbar_" + c, "LampClear" if clear else "Light" + c, (.012, .023, .022), (x + f * .005, y + j * .0255, z))
        box("Lightbar_" + c, "Light" + c, (.090, .012, .022), (bar_mid(.52), s * .52, BAR_Z + .0335))
        for dx in (.060, -.060):                         # feet down to the roof, short
            x = bar_mid(.5) + dx; zr = float(land([[x, s * .5, 1.9]], "z")[0, 2])
            box("Lightbar_Feet", "Gloss", (.070, .090, zr + .004 - BAR_Z + .018) if False else (.070, .090, max(BAR_Z - zr + .014, .02)), (x, s * .5, (zr + BAR_Z) / 2 - .004), bevel=.005)


def build_push_bumper():
    """Two broad uprights up to the hood line, three cross bars and a hoop each side that wraps the corner. Red and blue heads sit high in the grille."""
    Y = .365; up = spline([(3.965, .225), (4.010, .270), (4.040, .40), (4.050, .60), (4.044, .78), (4.018, .91), (3.972, .990), (3.940, 1.005)], 60)[[0, 1, 4, 12, 24, 36, 44, 49, 53, 56, 58, 59]]
    q = lambda v, e: math.copysign(abs(v) ** e, v)
    for s in (1, -1):
        R = []; n = 14
        for i, (x, z) in enumerate(up):
            t = up[min(i + 1, 11)] - up[max(i - 1, 0)]; t = t / np.linalg.norm(t); k = {0: .55, 1: .84, 11: .50, 10: .82}.get(i, 1.0)
            R.append([(x + t[1] * .046 * k * q(math.cos(a), .7), s * Y + .026 * k * q(math.sin(a), .7), z - t[0] * .046 * k * q(math.cos(a), .7)) for a in (2 * math.pi * (j + .5) / n for j in range(n))])
        loft("Push_Bumper", "Trim", R, smooth=45)
        for z, d in ((.300, .030), (.600, .024)):
            x = float(land([[3.9, s * Y, z]], "x")[0, 0]); box("Push_Bumper", "Trim", (4.040 - x + .05, .012, d * 2), ((4.040 + x - .05) / 2 - .005, s * (Y - .020), z))
        hoop = []                                            # wrap wing
        for y, z in ((.365, .735), (.50, .735), (.62, .733), (.72, .722), (.785, .690), (.805, .640), (.805, .540), (.800, .470), (.770, .425), (.70, .405), (.60, .400), (.48, .400), (.365, .400)):
            p = land([[3.9, y, z]], "x"); o = slope(p, field, .05)[0] * (1, 1, 0); p = p[0] + o / np.linalg.norm(o) * .050; hoop.append((max(p[0], 4.030 - .55 * max(y - .365, 0)) if y < .55 else p[0], s * p[1], z))
        tube("Push_Wings", "Trim", spline(hoop, 26), .0155, n=8, ref=(1, 0, 0))
    tube("Push_Bumper", "Trim", [(4.040, -Y, .800), (4.040, Y, .800)], .020, n=12, ref=(0, 0, 1))
    tube("Push_Bumper", "Trim", [(4.048, -Y, .560), (4.048, Y, .560)], .030, .014, n=12, power=4, ref=(0, 0, 1))
    tube("Push_Bumper", "Trim", [(4.032, -Y, .318), (4.032, Y, .318)], .017, n=12, ref=(0, 0, 1))
    for s, c in ((1, "Red"), (-1, "Blue")):
        x = float(land([[3.9, .175, .945]], "x")[0, 0]) + .006; box("Push_Light_Box", "Gloss", (.030, .165, .034), (x, s * .175, .945), bevel=.005)
        for k in range(6): box("Push_Light_" + c, "Light" + c, (.006, .0215, .019), (x + .0165, s * (.175 + .0245 * (k - 2.5)), .945))


def build_running_boards():
    """Low step along each sill on three brackets."""
    sec = lambda x, k: [(x, .80, .205), (x, .80, .232), (x, .925 * k, .236), (x, .945 * k, .226), (x, .945 * k, .206), (x, .925 * k, .196)]
    o = loft("Running_Boards", "Trim", [sec(x, k) for x, k in ((.60, .955), (.66, 1), (1.5, 1), (2.36, 1), (2.42, .955))], smooth=30)
    for j in range(9): box("Running_Boards", "Gloss", (.17, .012, .004), (.75 + .19 * j, .900, .2375)); box("Running_Boards", "Gloss", (.17, .012, .004), (.75 + .19 * j, .865, .2360))
    for x in (.8, 1.5, 2.2): box("Running_Boards", "Trim", (.05, .20, .02), (x, .74, .222))
    twin(o)


def build_spotlight():
    """Black ball-backed lamp on a short arm, driver's A-pillar."""
    p = land(np.array([[2.30, .79, 1.14]]), None)[0]; nrm = Vector(slope(np.array([p]), field, .01)[0]); p = Vector(p); lamp = Vector((2.40, .88, 1.245))
    box("Spotlight", "Gloss", (.062, .036, .022), p + nrm * .004, rot=nrm.to_track_quat("Z", "X").to_euler(), bevel=.005)
    tube("Spotlight_Arm", "Steel", [p + nrm * .008, p + nrm * .045, lamp + Vector((-.035, -.012, -.055))], .0095, n=8, ref=(1, 0, 0))
    turn = Matrix.Translation(lamp) @ Matrix.Rotation(-math.pi / 2 + .06, 4, "Z")
    b = S.lathe([(.0005, -.066), (.030, -.061), (.054, -.042), (.068, -.012), (.0715, .016), (.0715, .030), (.066, .034), (.0635, .027)], 20); b.transform(turn); S.add("Spotlight", "Gloss", b, 40)
    b = S.lathe([(.0005, .035), (.034, .0335), (.0645, .028)], 20); b.transform(turn); S.add("Spotlight_Glass", "Chrome", b, 40)


def build_small_gear():
    ROOF = lambda x, y=0: float(land([[x, y, 1.9]], "z")[0, 2])
    b = []                                            # shark fin on the roof, behind the bar
    for h, x0, x1, t in ((-.006, -.080, .085, .027), (.022, -.076, .055, .020), (.046, -.071, .012, .011), (.056, -.068, -.018, .004)):
        b.append([(-.15 + q, e * t, ROOF(-.15 + (q if h < 0 else 0)) + h) for q, e in ((x0, -1), ((x0 + x1) / 2, -1), (x1, -.3), (x1, .3), ((x0 + x1) / 2, 1), (x0, 1))])
    loft("Roof_Antenna", "Gloss", b, smooth=40)
    foot = lambda y: 2.665 - .150 * (y / .712) ** 2
    for y0, y1, piv in ((.66, .06, .50), (.02, -.54, -.10)):            # wipers parked along the foot of the glass
        def at(y, up, d):
            q = land([[foot(y) - up, y, 1.12]], "z")[0]; return Vector(q) + Vector(slope(np.array([q]), field, .02)[0]) * d
        tube("Wipers", "Trim", [at(y, .045 + .05 * (y0 - y) / (y0 - y1), .007) for y in np.linspace(y0, y1, 6)], .004, .007, n=4, ref=(1, 0, .5))
        tube("Wipers", "Trim", [at(piv, -.030, .010), at(piv - .03, .010, .020), at((y0 + y1) / 2, .070, .016)], .008, .005, n=4, ref=(1, 0, .5))
    # rear wiper on the glass, and warning lights on the shelf inside it
    rw = lambda y, z, d: Vector(land([[-1.0, y, z]], "x")[0]) + Vector((-.74, 0, .67)) * d
    tube("Wipers", "Trim", [rw(y, 1.318 + .004 * k, .010) for k, y in enumerate(np.linspace(-.06, .34, 5))], .006, .010, n=6, ref=(1, 0, 0)); tube("Wipers", "Trim", [rw(0, 1.300, .004), rw(.02, 1.318, .022), rw(.16, 1.326, .018)], .014, .008, n=6, ref=(1, 0, 0))
    box("Deck_Light_Box", "Trim", (.050, .86, .036), (-.20, 0, 1.250))
    for s, c in ((1, "Red"), (-1, "Blue")):
        for k in range(4): box("Deck_Light_" + c, "Light" + c, (.008, .078, .022), (-.228, s * (.065 + .095 * k), 1.250))


def build_interior():
    """What you can make out through the glass plus a closed tub and lining so no daylight shows through. Dash, two seats, wheel, cage, laptop on a mount, bench."""
    I_ = lambda *a, **k: loft("Interior", "Interior", *a, **k); bx = lambda *a, **k: box("Interior", "Interior", *a, **k); mid = (1.3, 0, 1.0)
    inn = lambda x, z, d: float(land([[x, .9, z]], "y")[0, 1]) - d
    for s in (1, -1):                                 # floor, door cards and the sill up to the glass
        rows = []
        for x in (-.50, -.20, .12, .50, 1.0, 1.6, 2.2, 2.46):
            e = float(belt(x)); w = .70; z = .42
            rows.append([(x, 0, .300), (x, s * w, .300), (x, s * w, z - .02), (x, s * inn(x, z, .085), z), (x, s * inn(x, e - .05, .060), e - .05), (x, s * inn(x, e - .004, .016), e - .004)])
        I_(rows, face=mid)
        rows = []                                     # headliner
        for x in (-.55, -.2, .42, .95, 1.4, 1.78, 1.90):
            zt = float(land([[x, .6, 1.9]], "z")[0, 2]); rows.append([(x, s * y, float(land([[x, y, 1.9]], "z")[0, 2]) - .030) for y in (0, .30, .52, .64)])
        I_(rows, face=mid)
    I_([[(x, y, z) for y in (-.74, 0, .74)] for x, z in ((.155, 1.20), (-.30, 1.15), (-.70, 1.10))], face=(0, 0, 2))
    I_([[(x, y, z) for y in (-.66, 0, .66)] for x, z in ((-.78, .30), (-.78, 1.20))], face=mid); I_([[(x, y, z) for y in (-.80, 0, .80)] for x, z in ((2.46, .30), (2.46, 1.0))], face=mid)
    def dash(y):
        h = .030 * float(step(np.array(abs(y - .36)), .20, .12)); k = 1 - .05 * (abs(y) / .76) ** 4
        return [(x, y, z) for x, z in ((2.46, .93), (2.40, 1.000 * k), (2.20, (1.005 + h) * k), (2.095 - h * .9, (.985 + h) * k), (2.080 - h * .3, .950 * k), (2.115, .86), (2.085, .74), (2.16, .62), (2.46, .60))]
    I_([dash(y) for y in (-.775, -.55, -.10, .14, .22, .36, .50, .58, .775)])
    box("Interior_Screen", "Gloss", (.012, .215, .130), (2.088, 0, .895), rot=(0, -.12, 0)); box("Interior_Screen", "Gloss", (.010, .250, .075), (2.072, .36, .962), rot=(0, -.35, 0))
    c = Vector((1.885, .36, .905)); M = Matrix.Translation(c) @ Matrix.Rotation(-.40, 4, "Y"); R, n, m = .182, 18, 6
    b = bmesh.new(); g = [[b.verts.new(M @ Vector((.0165 * math.sin(2 * math.pi * j / m), (R + .0165 * math.cos(2 * math.pi * j / m)) * math.cos(2 * math.pi * i / n), (R + .0165 * math.cos(2 * math.pi * j / m)) * math.sin(2 * math.pi * i / n)))) for j in range(m)] for i in range(n)]
    for i in range(n):
        for j in range(m): b.faces.new((g[i][j], g[(i + 1) % n][j], g[(i + 1) % n][(j + 1) % m], g[i][(j + 1) % m]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Interior", "Interior", b, 50)
    bx((.045, .130, .105), c + Vector((.012, 0, 0)), rot=(0, -.40, 0), bevel=.018); bx((.016, .350, .030), c + Vector((.012, 0, .01)), rot=(0, -.40, 0)); tube("Interior", "Interior", [c + Vector((.02, 0, -.005)), (2.16, .36, .80)], .034, n=8)
    def seat(y):
        sec = lambda w, t, b: [(-w, -t * .6), (-w * .62, -t), (w * .62, -t), (w, -t * .6), (w, b), (w * .80, b + .012), (w * .58, .0), (-w * .58, .0), (-w * .80, b + .012), (-w, b)]
        I_([[(x, y + u, z + v) for u, v in sec(w, .11, b)] for x, z, w, b in ((1.165, .575, .225, .015), (1.26, .572, .245, .045), (1.48, .590, .250, .045), (1.60, .600, .240, .025), (1.645, .570, .220, .005))])
        back = []
        for h, w, b, lean in ((.0, .215, .035, 0), (.14, .235, .055, .012), (.32, .240, .055, 0), (.47, .220, .038, -.008), (.545, .165, .012, -.012), (.565, .120, .0, -.022)):
            x = 1.222 - h * .36 + lean; back.append([(x + v, y + u, .600 + h) for u, v in sec(w, .105 - .05 * h, b)])
        I_(back); bx((.075, .250, .165), (.995, y, 1.262), rot=(0, -.22, 0), bevel=.028, seg=2)
    seat(.36); seat(-.36)
    I_([[(x, y, z) for y, z in ((-.105, .30), (-.095, t), (.095, t), (.105, .30))] for x, t in ((1.06, .64), (1.41, .66), (1.71, .63), (2.10, .72))])
    tube("Interior", "Interior", [(1.76, -.02, .60), (1.76, -.02, .79)], .018, n=8, ref=(1, 0, 0))
    T = Matrix.Translation((1.76, -.02, .800)) @ Matrix.Rotation(-.30, 4, "Z")
    for nm, mt, sz, at, r in (("Interior", "Interior", (.235, .325, .022), (0, 0, 0), 0), ("Interior", "Interior", (.014, .325, .220), (.150, 0, .108), .28), ("Interior_Screen", "Gloss", (.004, .300, .190), (.1405, 0, .110), .28)):
        E = (T @ Matrix.Translation(at) @ Matrix.Rotation(r, 4, "Y")); box(nm, mt, sz, E.to_translation(), rot=E.to_euler())
    bx((.022, 1.36, .50), (.865, 0, .60)); tube("Interior", "Interior", [(.865, -.70, .86), (.830, -.665, 1.22), (.810, -.56, 1.50), (.810, .56, 1.50), (.830, .665, 1.22), (.865, .70, .86)], .015, n=6, ref=(1, 0, 0))
    bx((.026, 1.40, .030), (.865, 0, .862))
    for y in (-.56, -.448, -.336, -.224, -.112, .112, .224, .336, .448, .56): bx((.007, .007, .56), (.840, y, 1.18), rot=(0, -.10, 0))
    sec = lambda y, k: [(x, y, z) for x, z in ((.10, .42), (.60, .42), (.635, .50), (.60, .585 - k), (.38, .575 - k), (.26, .590 - k), (.190, .72), (.095, 1.00 - k), (.065, 1.07 - k), (.025, 1.06 - k), (.025, .42))]
    I_([sec(y, k) for y, k in ((-.66, .035), (-.60, .0), (-.36, .022), (-.10, .0), (.10, .0), (.36, .022), (.60, .0), (.66, .035))])


def report():
    dg = bpy.context.evaluated_depsgraph_get(); dg.update(); r = {}
    for o in S.COL.objects:
        e = o.evaluated_get(dg); m = e.to_mesh(); r[o.name] = sum(len(p.vertices) - 2 for p in m.polygons); e.to_mesh_clear()
    return r


# ---------------------------------------------------------------- review renders
SUN = (.45, -.50, .74)


def studio(dark=False):
    """Outdoors on asphalt under an open sky, trees along the horizon for the paint to pick up. Back faces are cut away on every material, as Roblox does."""
    sc = bpy.context.scene
    for o in [o for o in sc.collection.objects]: bpy.data.objects.remove(o, do_unlink=True)
    node = lambda t, k: t.nodes.new("ShaderNode" + k)
    for m in bpy.data.materials:
        t = m.node_tree
        if not t or m.get("cull"): continue
        m["cull"] = 1; o = next(k for k in t.nodes if k.type == "OUTPUT_MATERIAL"); src = o.inputs["Surface"].links[0].from_socket; g, x, a = node(t, "NewGeometry"), node(t, "MixShader"), node(t, "BsdfTransparent")
        for p, q in ((g.outputs["Backfacing"], x.inputs[0]), (src, x.inputs[1]), (a.outputs[0], x.inputs[2]), (x.outputs[0], o.inputs["Surface"])): t.links.new(p, q)
    m = bpy.data.materials.new("Ground"); m.use_nodes = True; t = m.node_tree; b = next(k for k in t.nodes if k.type == "BSDF_PRINCIPLED"); b.inputs["Roughness"].default_value = .85
    n, r, bp = node(t, "TexNoise"), node(t, "ValToRGB"), node(t, "Bump"); t.links.new(node(t, "TexCoord").outputs["Object"], n.inputs["Vector"]); n.inputs["Scale"].default_value = 70; n.inputs["Detail"].default_value = 6
    r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = .3, .75; r.color_ramp.elements[0].color, r.color_ramp.elements[1].color = (.055, .055, .058, 1), (.19, .19, .19, 1); bp.inputs["Strength"].default_value = .25; bp.inputs["Distance"].default_value = .003
    for p, q in ((n.outputs[0], r.inputs[0]), (r.outputs[0], b.inputs["Base Color"]), (n.outputs[0], bp.inputs["Height"]), (bp.outputs[0], b.inputs["Normal"])): t.links.new(p, q)
    b = bmesh.new(); bmesh.ops.create_grid(b, x_segments=1, y_segments=1, size=60); me = bpy.data.meshes.new("Ground"); uv = b.loops.layers.uv.new("UVMap"); b.to_mesh(me); b.free()
    me.materials.append(m); sc.collection.objects.link(bpy.data.objects.new("Ground", me))
    l = bpy.data.lights.new("Sun", "SUN"); l.energy, l.angle, l.color = 2.6, math.radians(3), (1, .95, .88); o = bpy.data.objects.new("Sun", l); sc.collection.objects.link(o); o.rotation_euler = Vector(SUN).to_track_quat("Z", "Y").to_euler()
    w = sc.world or bpy.data.worlds.new("World"); sc.world = w; w.use_nodes = True; t = w.node_tree; bg = next(k for k in t.nodes if k.type == "BACKGROUND"); bg.inputs[1].default_value = .95
    c, s, r, n, a = node(t, "TexCoord"), node(t, "SeparateXYZ"), node(t, "ValToRGB"), node(t, "TexNoise"), node(t, "Math"); n.inputs["Scale"].default_value = 9; n.inputs["Detail"].default_value = 5; a.operation = "MULTIPLY_ADD"; a.inputs[1].default_value = -.16
    e = r.color_ramp.elements; stops = ((0, (.10, .10, .10)), (.035, (.10, .10, .10)), (.045, (.035, .045, .030)), (.085, (.06, .075, .05)), (.10, (.80, .84, .88)), (.30, (.50, .62, .80)), (.62, (.24, .38, .64)), (1, (.15, .27, .52)))
    e[0].position, e[1].position = 0, 1
    for p, _ in stops[1:-1]: e.new(p)
    for k, (p, q) in zip(e, stops): k.position = p; k.color = (*q, 1)
    h = node(t, "Math"); h.operation = "ADD"; h.inputs[1].default_value = .125
    for p, q in ((c.outputs["Generated"], s.inputs[0]), (c.outputs["Generated"], n.inputs["Vector"]), (n.outputs[0], a.inputs[0]), (s.outputs[2], a.inputs[2]), (a.outputs[0], h.inputs[0]), (h.outputs[0], r.inputs[0]), (r.outputs[0], bg.inputs[0])): t.links.new(p, q)
    sc.render.engine = "CYCLES"; sc.cycles.samples = 40; sc.cycles.use_denoising = True
    try:
        p = bpy.context.preferences.addons["cycles"].preferences
        for t in ("OPTIX", "CUDA", "HIP"):
            try: p.compute_device_type = t
            except TypeError: continue
            p.get_devices()
            if any(d.type == t for d in p.devices):
                for d in p.devices: d.use = d.type == t
                sc.cycles.device = "GPU"; break
    except Exception as e: print("CPU render:", e)
    sc.view_settings.view_transform = "Standard"; sc.view_settings.exposure = .15
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
    return cam


VIEWS = {"side": ((1.5, -21.4, 1.5), (1.5, 0, .90), 135, (1200, 560)), "front": ((12.5, 0, 1.4), (3.0, 0, .90), 105, (1200, 840)), "rear": ((-8.3, 0, 1.5), (0, 0, .90), 88, (1200, 840)),
         "front34": ((9.0, 4.8, 1.75), (1.7, 0, .85), 60, (1200, 660)), "rear34": ((-5.8, 5.4, 1.9), (1.0, 0, .85), 47, (1200, 660)),
         "nose": ((7.0, 2.8, 1.3), (3.6, .35, .70), 62, (1200, 800)), "tail": ((-4.2, 2.6, 1.45), (-.8, .3, .95), 62, (1200, 800)), "high": ((7.6, 7.6, 5.2), (1.5, 0, .6), 62, (1200, 720)),
         "cu_lamp": ((5.6, 2.3, 1.25), (3.62, .70, .88), 95, (1200, 800)), "cu_tail": ((-2.8, 2.2, 1.45), (-.80, .72, 1.18), 70, (1200, 900)), "cu_side": ((1.6, 7.5, 1.1), (1.2, .9, .80), 60, (1200, 700)),
         "top": ((1.5, 0, 24), (1.501, 0, 0), 150, (1200, 560))}


# cameras solved from the photos: x, y, z, yaw, pitch, roll, focal length (thousand pixels), picture size
PHOTO = {'p01': ([4.7113, 1.9348, 1.7139, 3.8025, -0.3779, 0.193, 1.4194], (1920, 1440)), 'p04': ([8.6289, -6.0352, 1.538, 2.4213, -0.0828, 0.0081, 4.1538], (1920, 1159)), 'p05': ([-6.9307, -7.8585, 1.5033, 0.7747, -0.056, -0.0173, 4.8906], (1920, 1117)), 'p07': ([-2.8738, -1.0863, 1.5482, 0.3502, -0.1949, -0.0141, 1.5905], (1920, 1440))}


def photo_cam(cam, n, scale=.625, zoom=1):
    (x, y, z, yaw, pit, rol, f), (w, h) = PHOTO[n]; F = Vector((math.cos(pit) * math.cos(yaw), math.cos(pit) * math.sin(yaw), math.sin(pit))); r = F.cross(Vector((0, 0, 1))).normalized(); u = r.cross(F)
    r, u = r * math.cos(rol) + u * math.sin(rol), u * math.cos(rol) - r * math.sin(rol); cam.matrix_world = Matrix.Translation((x, y, z)) @ Matrix((r, u, -F)).transposed().to_4x4()
    cam.data.sensor_width = 36; cam.data.sensor_fit = "HORIZONTAL"; cam.data.lens = 36 * f * 1000 * zoom / w; sc = bpy.context.scene; sc.render.resolution_x, sc.render.resolution_y = int(w * scale), int(h * scale)


def shoot(names, folder):
    if "--wire" in sys.argv:
        for o in [o for o in S.COL.objects if "custom_normal" in o.data.attributes]:
            w = o.copy(); w.data = o.data.copy(); S.COL.objects.link(w); w.data.materials.clear(); w.data.materials.append(S.mat("LightRed")); m = w.modifiers.new("w", "WIREFRAME"); m.thickness = .003; m.offset = 1
    cam = studio(); sc = bpy.context.scene; os.makedirs(folder, exist_ok=True)
    for o in S.COL.objects: o.hide_render = o.name in os.environ.get("MESA_HIDE", "").split(",")
    for n in names:
        cam.data.clip_end = 200; sc.render.resolution_percentage = 100
        if n in PHOTO: photo_cam(cam, n)
        elif n in ("front34", "rear34"): photo_cam(cam, "p01" if n == "front34" else "p05", zoom=.88)
        else: eye, to, lens, (w, h) = VIEWS[n]; S.look_at(cam, eye, to, lens); sc.render.resolution_x, sc.render.resolution_y = w, h
        sc.render.image_settings.file_format = "JPEG" if os.environ.get("MESA_JPG") else "PNG"; sc.render.image_settings.quality = 92; sc.render.filepath = os.path.join(folder, n + (".jpg" if os.environ.get("MESA_JPG") else ".png")); bpy.data.objects["Sun"].rotation_euler = Vector((SUN[0] if cam.matrix_world.translation.x > 1 else -SUN[0], SUN[1] if cam.matrix_world.translation.y < 0 else -SUN[1], SUN[2])).to_track_quat("Z", "Y").to_euler(); bpy.ops.render.render(write_still=True)



# ---------------------------------------------------------------- cutting outlines into the mesh (same machinery as danton_striker.py)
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


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    print("EXTENTS x0 x1 width height", extents())
    r = build_all(); print("TRIS", r, "total", sum(r.values()))
    if a:
        names = [n for n in a[1:] if n in VIEWS or n in PHOTO] or list(VIEWS)[:5]
        shoot(names, a[0])
