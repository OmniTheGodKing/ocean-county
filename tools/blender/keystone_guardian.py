"""Keystone Guardian Pumper: custom-cab fire engine, original design, built by script.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/keystone_guardian.py -- --out <folder> [--shots side,front,...] [--lift 0] [--w 1100] [--spp 40]

Metres. Origin on the ground under the REAR AXLE: front axle x 4.75, front is +x, driver's side +y, up +z.
Every part is one mesh named by role (docs/VEHICLE_MODELS.md). Extra roles here:
  Plate        diamond plate, box-mapped at 1 UV unit = 1 m
  Fixed_<Name> fixed colors, RGB in FIXED below
  WheelRear, WheelRimRear, WheelHubRear   rear duals, left pair; Wheel, WheelRim, WheelHub is the front wheel. Both have the outer face on +y and the hub at the origin.
LightBlue_* are the alternate flash (white on fire trucks, config altLight).

--lift raises the roof only: the default .25 gives 2.91 / 3.16, 0 matches the side photo (roof 2.66, crew roof 2.91).
"""
import bmesh
import bpy
import math
import os
import random
import sys
from mathutils import Matrix, Vector
from mathutils.geometry import delaunay_2d_cdt, tessellate_polygon

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default):
    return type(default)(ARGS[ARGS.index(name) + 1]) if name in ARGS else default
LIFT = arg("--lift", 0.25)
V = Vector
pi = math.pi

FIXED = {  # linear RGB, metallic, roughness
    "Fixed_Gold": ((.62, .36, .06), .6, .35), "Fixed_Chevron": ((.62, .85, .03), 0, .45), "Fixed_Hose": ((.80, .52, .03), 0, .85),
    "Fixed_HoseRed": ((.50, .03, .03), 0, .85), "Fixed_HoseGrey": ((.48, .47, .43), 0, .85), "Fixed_Panel": ((.018, .018, .02), 0, .5),
    "Fixed_PanelGrey": ((.14, .145, .16), 0, .5), "Fixed_Gauge": ((.82, .83, .80), 0, .35), "Fixed_TagRed": ((.55, .02, .02), 0, .4),
    "Fixed_TagBlue": ((.03, .12, .50), 0, .4), "Fixed_TagGreen": ((.02, .28, .10), 0, .4), "Fixed_TagYellow": ((.80, .55, .02), 0, .4),
    "Fixed_Amber": ((.75, .22, .01), 0, .25), "Fixed_Canvas": ((.62, .50, .20), 0, .9), "Fixed_Screen": ((.02, .10, .16), 0, .2),
}
LOOK = {  # preview only: color, metallic, roughness, alpha, glow
    "Paint": ((.46, .008, .012), 0, .18, 1, 0), "Livery_stripe": ((.84, .85, .86), 0, .22, 1, 0), "Glass": ((.012, .016, .018), 0, .05, .62, 0),
    "Trim": ((.018, .018, .019), 0, .6, 1, 0), "Gloss": ((.008, .008, .009), 0, .2, 1, 0), "Chrome": ((.80, .80, .82), 1, .07, 1, 0),
    "Silver": ((.60, .61, .62), .85, .34, 1, 0), "SilverDark": ((.20, .20, .21), .7, .42, 1, 0), "Plate": ((.66, .67, .68), .95, .30, 1, 0),
    "Interior": ((.035, .035, .038), 0, .8, 1, 0), "Grille": ((.008, .008, .009), 0, .8, 1, 0), "LampHousing": ((.010, .010, .011), 0, .45, 1, 0),
    "TailLens": ((.30, .004, .006), 0, .18, 1, 0), "Reflector": ((.50, .012, .014), .1, .25, 1, 0), "MirrorGlass": ((.55, .60, .65), 1, .03, 1, 0),
    "HeadLight": ((.92, .92, .88), 0, .2, 1, .55), "SignalFL": ((.85, .28, .01), 0, .25, 1, .25), "BrakeL": ((.62, .008, .01), 0, .2, 1, .25),
    "ReverseLight": ((.85, .86, .88), 0, .2, 1, 0), "LightWhite": ((.95, .95, .95), 0, .2, 1, .3), "LightAmber": ((.95, .35, .01), 0, .25, 1, .4),
    "LampGlass": ((.9, .92, .95), 0, .03, .13, 0), "BarGlass": ((.9, .92, .95), 0, .04, .16, 0),
    "LightRed": ((.72, .006, .008), 0, .2, 1, .22), "LightBlue": ((.88, .90, .95), 0, .2, 1, .25),
    "Wheel": ((.016, .016, .017), 0, .82, 1, 0), "WheelRim": ((.74, .74, .76), 1, .14, 1, 0), "WheelHub": ((.80, .80, .82), 1, .08, 1, 0),
}
LOOK["SignalFR"], LOOK["BrakeR"] = LOOK["SignalFL"], LOOK["BrakeL"]

# ---------------------------------------------------------------- mesh kit
PARTS = {}              # name -> (verts, faces, per-face list of corner normals or None)
M = [Matrix()]          # transform stack
SIDE = ["L"]            # "L" or "R", follows both()


class xf:
    def __init__(self, m, side=None): self.m, self.s = m, side
    def __enter__(self): M.append(M[-1] @ self.m); SIDE.append(self.s or SIDE[-1])
    def __exit__(self, *a): M.pop(); SIDE.pop()


MIRROR = Matrix.Scale(-1, 4, V((0, 1, 0)))
def both(fn, *a, **k):
    with xf(Matrix(), "L"): fn(*a, **k)
    with xf(MIRROR, "R"): fn(*a, **k)


def add(name, vs, fs, ns=None):
    m = M[-1]; flip = m.determinant() < 0; nm = m.to_3x3().inverted().transposed()
    pv, pf, pn = PARTS.setdefault(name, ([], [], [])); b = len(pv)
    pv += [m @ V(v) for v in vs]
    for i, f in enumerate(fs):
        n = [(nm @ V(q)).normalized() for q in ns[i]] if ns and ns[i] else None
        f = [b + j for j in f]
        pf.append(tuple(reversed(f)) if flip else tuple(f)); pn.append(list(reversed(n)) if n and flip else n)


def plane(o, u, v, n):
    """Maps (u, v, height) to space. n picks the outside; .flip says the winding has to turn."""
    o, u, v, n = V(o), V(u).normalized(), V(v).normalized(), V(n).normalized()
    f = lambda a, b, h=0.0: o + u * a + v * b + n * h
    f.flip = u.cross(v).dot(n) < 0
    return f
def side_at(y): return plane((0, y, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0))
def front_at(x): return plane((x, 0, 0), (0, 1, 0), (0, 0, 1), (1, 0, 0))
def rear_at(x): return plane((x, 0, 0), (0, 1, 0), (0, 0, 1), (-1, 0, 0))
def top_at(z): return plane((0, 0, z), (1, 0, 0), (0, 1, 0), (0, 0, 1))
def put(mp, fs): return [tuple(reversed(f)) for f in fs] if mp.flip else fs


def rr(w, h, r, n=4, c=(0, 0)):
    if not n: return [(c[0] + x * w / 2, c[1] + y * h / 2) for x, y in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
    r = min(r, w / 2 - 1e-4, h / 2 - 1e-4); p = []
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n); p.append((c[0] + cx + r * math.cos(a), c[1] + cy + r * math.sin(a)))
    return p
def rect(x0, x1, y0, y1, r=.02, n=3): return rr(x1 - x0, y1 - y0, r, n, ((x0 + x1) / 2, (y0 + y1) / 2))
def circ(r, n=16, c=(0, 0), a0=0.0): return [(c[0] + r * math.cos(a0 + 2 * pi * i / n), c[1] + r * math.sin(a0 + 2 * pi * i / n)) for i in range(n)]


def rounded(poly, r, n=3, closed=True):
    """Fillet every corner of a 2D or 3D polyline. r may be a list."""
    out = []; N = len(poly); poly = [V(p) for p in poly]
    for i, p in enumerate(poly):
        if not closed and i in (0, N - 1): out.append(p); continue
        a, b = (poly[i - 1] - p), (poly[(i + 1) % N] - p); la, lb = a.length, b.length; a /= la; b /= lb
        q = r[i] if isinstance(r, (list, tuple)) else r
        ang = a.angle(b)
        if q <= 0 or ang > pi - .02: out.append(p); continue
        t = min(q / math.tan(ang / 2), la * .48, lb * .48); rad = t * math.tan(ang / 2)
        c = p + (a + b).normalized() * (rad / math.sin(ang / 2)); s, e = p + a * t - c, p + b * t - c; w = s.angle(e)
        for k in range(n + 1):
            f = k / n; out.append(c + (s * math.sin((1 - f) * w) + e * math.sin(f * w)) / math.sin(w))
    return [tuple(q) for q in out]


def inset(poly, d, closed=True):
    """Move a CCW outline inward by d (outward if negative)."""
    if abs(d) < 1e-9: return list(poly)
    out = []; N = len(poly)
    for i, p in enumerate(poly):
        a = poly[i - 1] if closed or i else None; b = poly[(i + 1) % N] if closed or i < N - 1 else None
        ns = []
        for s, e in ((a, p), (p, b)):
            if s is None or e is None: continue
            dx, dy = e[0] - s[0], e[1] - s[1]; l = math.hypot(dx, dy)
            if l > 1e-7: ns.append((-dy / l, dx / l))
        if len(ns) == 1: ns *= 2
        k = max(1 + ns[0][0] * ns[1][0] + ns[0][1] * ns[1][1], .3)
        out.append((p[0] + d * (ns[0][0] + ns[1][0]) / k, p[1] + d * (ns[0][1] + ns[1][1]) / k))
    return out


def area(p): return sum(p[i - 1][0] * p[i][1] - p[i][0] * p[i - 1][1] for i in range(len(p))) / 2
def ccw(p): return list(p) if area(p) > 0 else list(p)[::-1]


def captris(poly):
    out = []
    for a, b, c in tessellate_polygon([[V((p[0], p[1], 0)) for p in poly]]):
        s = (poly[b][0] - poly[a][0]) * (poly[c][1] - poly[a][1]) - (poly[c][0] - poly[a][0]) * (poly[b][1] - poly[a][1])
        if abs(s) > 1e-12: out.append((a, b, c) if s > 0 else (a, c, b))
    return out


def sweep(name, poly, prof, mp, closed=True, cap=False, cap0=False):
    """Run a profile [(inset, height)...] round an outline. Outer base first, then up and in."""
    if closed: poly = ccw(poly)
    vs, fs = [], []; n = len(poly)
    for d, h in prof: vs += [mp(p[0], p[1], h) for p in inset(poly, d, closed)]
    for j in range(len(prof) - 1):
        for i in range(n if closed else n - 1):
            k = (i + 1) % n; fs.append((j * n + i, j * n + k, (j + 1) * n + k, (j + 1) * n + i))
    if cap: b = (len(prof) - 1) * n; fs += [tuple(b + i for i in t) for t in captris(inset(poly, prof[-1][0]))]
    if cap0: fs += [tuple(reversed(t)) for t in captris(inset(poly, prof[0][0]))]
    add(name, vs, put(mp, fs))
def cap(name, poly, h, mp): poly = ccw(poly); add(name, [mp(*p, h) for p in poly], put(mp, captris(poly)))
def pad(name, poly, prof, mp, cap0=False): sweep(name, poly, prof, mp, True, True, cap0)
def soft(h, b=.006, h0=0.0): return [(0, h0), (0, h - b), (b * .3, h - b * .3), (b, h)]   # rounded-edge pad
def soft1(h, b=.005, h0=0.0): return [(0, h0), (b, h)] if h - h0 < .013 else [(0, h0), (0, h - b), (b, h)]


def rbox(name, size, loc, rot=None, b=.008, seg=1, drop=()):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts: v.co = V((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    b = min(b, min(size) * .45)
    if b > 0: bmesh.ops.bevel(bm, geom=bm.edges[:], offset=b, segments=seg, profile=.5, affect="EDGES", clamp_overlap=True)
    bm.normal_update(); ax = {"x": 0, "y": 1, "z": 2}
    fs = [f for f in bm.faces if not any(f.normal[ax[d[1]]] * (1 if d[0] == "+" else -1) > .9 for d in drop)]
    bm.verts.index_update(); m = Matrix.Translation(loc) @ (rot.to_4x4() if rot else Matrix())
    with xf(m): add(name, [v.co.copy() for v in bm.verts], [tuple(v.index for v in f.verts) for f in fs])
    bm.free()
def span(name, x, y, z, b=.008, seg=1, drop=()):
    rbox(name, (x[1] - x[0], y[1] - y[0], z[1] - z[0]), ((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2), None, b, seg, drop)


def axis(loc, d, up=None):
    """Matrix whose +z points along d."""
    d = V(d).normalized(); u = V(up) if up else (V((0, 0, 1)) if abs(d.z) < .9 else V((1, 0, 0)))
    x = u.cross(d).normalized(); y = d.cross(x)
    return Matrix.Translation(loc) @ Matrix((x, y, d)).transposed().to_4x4()


def lathe(name, prof, loc=(0, 0, 0), d=(0, 0, 1), n=16, a0=0.0):
    """prof [(radius, height)...] from the outer base up to the middle; radius 0 closes it."""
    vs, fs, rows = [], [], []
    for r, h in prof:
        if r < 1e-6: rows.append([len(vs)] * n); vs.append((0, 0, h))
        else: rows.append(list(range(len(vs), len(vs) + n))); vs += [(r * math.cos(a0 + 2 * pi * i / n), r * math.sin(a0 + 2 * pi * i / n), h) for i in range(n)]
    for a, b in zip(rows, rows[1:]):
        for i in range(n):
            k = (i + 1) % n; f = []
            for q in (a[i], a[k], b[k], b[i]):
                if q not in f: f.append(q)
            if len(f) > 2: fs.append(tuple(f))
    with xf(axis(loc, d)): add(name, vs, fs)


def tube(name, pts, r, n=8, fil=0, caps=True, fn=3, flat=1.0):
    pts = [V(p) for p in (rounded(pts, fil, fn, False) if fil else pts)]; vs, fs = [], []; ref = None
    for i, p in enumerate(pts):
        t = ((pts[min(i + 1, len(pts) - 1)] - p).normalized() + (p - pts[max(i - 1, 0)]).normalized()).normalized()
        if ref is None: ref = V((0, 0, 1)) if abs(t.z) < .9 else V((1, 0, 0))
        x = (ref - t * ref.dot(t)).normalized(); ref = x; y = t.cross(x)
        vs += [p + (x * math.cos(2 * pi * k / n) + y * math.sin(2 * pi * k / n) * flat) * r for k in range(n)]
    for i in range(len(pts) - 1):
        for k in range(n): q = (k + 1) % n; fs.append((i * n + k, i * n + q, (i + 1) * n + q, (i + 1) * n + k))
    if caps: fs += [tuple(range(n - 1, -1, -1)), tuple(range(len(vs) - n, len(vs)))]
    add(name, vs, fs)


def inside(p, poly):
    c = False; x, y = p; j = len(poly) - 1
    for i in range(len(poly)):
        (xi, yi), (xj, yj) = poly[i], poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi: c = not c
        j = i
    return c


def panel(mp, lines, classify, normal=None):
    """Triangulate a sheet so every line is a real edge, then hand each face to a part.
    lines: [(points, closed)]. classify(u, v) -> None or (part, depth, wall part)."""
    vc, ed = [], []
    for pts, closed in lines:
        b = len(vc); vc += [V(p) for p in pts]; ed += [(b + i, b + i + 1) for i in range(len(pts) - 1)]
        if closed: ed.append((b + len(pts) - 1, b))
    ov, _, of, *_ = delaunay_2d_cdt(vc, ed, [], 0, 1e-5); tag = []
    for f in of:
        c = sum((ov[i] for i in f), V((0, 0))) / 3
        a = abs((ov[f[1]] - ov[f[0]]).cross(ov[f[2]] - ov[f[0]]))
        tag.append(classify(c.x, c.y) if a > 1e-9 else None)
    groups, edges = {}, {}
    for f, t in zip(of, tag):
        if t: groups.setdefault((t[0], t[1]), []).append(f)
        for i in range(3): edges.setdefault(frozenset((f[i], f[(i + 1) % 3])), []).append((f, t, f[i], f[(i + 1) % 3]))
    for (part, d), fl in groups.items():
        idx, vs, fs, ns = {}, [], [], []
        for f in fl:
            g = []
            for i in f:
                if i not in idx: idx[i] = len(vs); vs.append(mp(ov[i].x, ov[i].y, d))
                g.append(idx[i])
            n = [normal(ov[i].x, ov[i].y) for i in f] if normal else None
            if mp.flip: g = g[::-1]; n = n[::-1] if n else None
            fs.append(tuple(g)); ns.append(n)
        add(part, vs, fs, ns)
    for e in edges.values():
        if len(e) != 2 or not e[0][1] or not e[1][1] or e[0][1][1] == e[1][1][1]: continue
        hi, lo = (e[0], e[1]) if e[0][1][1] > e[1][1][1] else (e[1], e[0])
        a, b = ov[hi[2]], ov[hi[3]]; h0, h1 = lo[1][1], hi[1][1]
        add(lo[1][2] or lo[1][0], [mp(a.x, a.y, h0), mp(b.x, b.y, h0), mp(b.x, b.y, h1), mp(a.x, a.y, h1)], put(mp, [(0, 1, 2, 3)]))
    return ov, of, tag


# ---------------------------------------------------------------- cab surface
WB, HUB = 4.75, .52
BELT, SILL = 1.86, .62
XREAR, ARCH_Z, ARCH_R = 3.04, .68, .70


class Outline:
    """Plan outline of one half: middle of the rear, small rear corner, flat side (p equals x), big front corner, bowed front."""
    def __init__(s, w, front, R, Rf, rear, r):
        s.w, s.R, s.Rf, s.rear, s.r = w, R, Rf, rear, r
        s.cx = front - Rf; s.kx = s.cx + math.sqrt((Rf - R) ** 2 - (w - R) ** 2); s.phi = math.asin((w - R) / (Rf - R))
        s.p1 = s.kx; s.p2 = s.p1 + R * (pi / 2 - s.phi); s.pc = s.p2 + Rf * s.phi          # corner start, corner end, middle of the front
        s.q1 = rear + r; s.q2 = s.q1 - r * pi / 2; s.qc = s.q2 - (w - r)                   # same for the rear
    def at(s, p):
        if p > s.pc: x, y, a, b = s.at(2 * s.pc - p); return x, -y, a, -b
        if p >= s.p2: a = (s.pc - p) / s.Rf; return s.cx + s.Rf * math.cos(a), s.Rf * math.sin(a), math.cos(a), math.sin(a)
        if p >= s.p1: a = pi / 2 - (p - s.p1) / s.R; return s.kx + s.R * math.cos(a), s.w - s.R + s.R * math.sin(a), math.cos(a), math.sin(a)
        if p >= s.q1: return p, s.w, 0, 1
        if p >= s.q2: a = pi / 2 + (s.q1 - p) / s.r; return s.q1 + s.r * math.cos(a), s.w - s.r + s.r * math.sin(a), math.cos(a), math.sin(a)
        return s.rear, p - s.qc, -1, 0
    def p_at_y(s, y): return s.pc - s.Rf * math.asin(y / s.Rf)


CAB = Outline(1.27, 6.30, .24, 7.0, XREAR, .05)
RAKE = [(.5, 0), (1.42, 0), (1.56, .012), (1.70, .04), (1.80, .068), (1.87, .09), (2.50, .285), (2.53, .285), (2.555, .25), (4, .25)]
TUM = [(0, 0), (BELT, 0), (2.95, .045), (4, .045)]
def lerp(t, x):
    for (a, p), (b, q) in zip(t, t[1:]):
        if x <= b: return p + (q - p) * (x - a) / (b - a)
    return t[-1][1]
def lifted(z): return z + LIFT * min(max((z - 1.95) / .55, 0), 1)
def step(a, b, x): t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t)
def cowl(y, z):
    """Sculpted nose between windshield and grille: the middle swells forward to the grille top, a soft valley on each side."""
    if not 1.56 < z < 1.885: return 0
    up = 1 - step(1.67, 1.885, z); return (.102 * math.exp(-(y / .50) ** 4) * step(1.612, 1.632, z) - .026 * math.exp(-((abs(y) - .70) / .115) ** 2) * step(1.56, 1.66, z)) * up
def cab_pt(p, z):
    x, y, *_ = CAB.at(p); k = min(max((x - 5.0) / (CAB.p1 - 5.0), 0), 1)
    if x > 6.2: x += cowl(y, z)
    return V((x - lerp(RAKE, z) * k, y * (1 - lerp(TUM, z) / 1.27), lifted(z)))
_cn = {}
def cab_n(p, z):
    k = (round(p, 5), round(z, 5))
    if k not in _cn:
        e = .012; _cn[k] = -(cab_pt(p + e, z) - cab_pt(p - e, z)).cross(cab_pt(p, z + e) - cab_pt(p, z - e)).normalized()
    return _cn[k]
def cab(p, z, h=0.0): return cab_pt(p, z) + cab_n(p, z) * h if h else cab_pt(p, z)
cab.flip = True
def cab_plane(p, z):
    """Flat working plane touching the cab at (p, z). u runs toward larger p, v up."""
    n = cab_n(p, z); o = cab_pt(p, z); u = cab_pt(p + .01, z) - cab_pt(p - .01, z); u = (u - n * u.dot(n)).normalized(); v = u.cross(n)
    return plane(o, u, v if v.z > 0 else -v, n)


RFR, RBK, ROUND = 2.66, 2.91, .10                                     # front roof, crew roof, roof edge radius
def roof_z(p): return RBK if p <= 4.46 else RFR if p >= 4.64 else RBK + (RFR - RBK) * (p - 4.46) / .18
def arch(cx, r, n=20, z0=SILL, cz=ARCH_Z):
    """Wheel opening, from the front foot over the top to the rear foot."""
    return [(cx + r, z0)] + [(cx + r * math.cos(pi * i / n), cz + r * math.sin(pi * i / n)) for i in range(n + 1)] + [(cx - r, z0)]

DOOR_F = [(5.11, SILL - .1), (5.94, SILL - .1), (5.94, 2.54), (5.11, 2.54)]
DOOR_R = [(3.46, .70), (4.30, .70), (4.30, 2.79), (3.46, 2.79)]
WIN = {  # side windows, (p, z) outlines
    "front": rounded([(5.20, 1.93), (5.88, 1.93), (5.875, 2.47), (5.20, 2.47)], .06, 3),
    "mid": rounded([(4.40, 1.93), (4.83, 1.93), (4.83, 2.47), (4.40, 2.47)], .075, 3),
    "crew": rounded([(3.55, 1.95), (4.21, 1.95), (4.21, 2.46), (3.55, 2.46)], .05, 3),
    "crewtop": rounded([(3.55, 2.53), (4.21, 2.53), (4.21, 2.735), (3.55, 2.735)], .05, 3),
}
WS0 = CAB.p1 + .20                                                    # windshield edge, partway round the corner
SHIELD = rounded([(WS0, 1.90), (2 * CAB.pc - WS0, 1.90), (2 * CAB.pc - WS0, 2.505), (WS0, 2.505)], .085, 5)
BAND, HIGH = (.93, 1.09), 1.25                                        # white band: low on the nose, steps up behind the front wheel
def band(lo, hi):
    z0, step = BAND[0], HIGH - BAND[0]; k = step * .7; s0, s1 = 3.93, 3.93 - k; e = CAB.pc; sh = (hi - lo) * .35; r = CAB.q1 - .02
    return [(e, z0 + lo), (e, z0 + hi), (s0 - sh, z0 + hi), (s1 - sh, z0 + step + hi), (r, z0 + step + hi), (r, z0 + step + lo), (s1, z0 + step + lo), (s0, z0 + lo)]


def well(cx, y0, r, depth=.72):
    """Dark wheel well, faces down and outward."""
    A = arch(cx, r + .004, 14, SILL - .02); n = len(A); vs = [(x, y0, z) for x, z in A] + [(x, y0 - depth, z) for x, z in A]
    back = [tuple(reversed([n + i for i in t])) for t in captris(A)]
    add("Trim", vs, [(n + i, n + i + 1, i + 1, i) for i in range(n - 1)] + back)


ARCH_TRIM = [(-.048, -.002), (-.045, .016), (-.012, .024), (-.001, .016), (.004, -.03)]


def build_cab():
    pc, q = CAB.pc, CAB.qc
    edge = [q] + [CAB.q2 + (CAB.q1 - CAB.q2) * i / 3 for i in range(4)] + [3.75, 4.46, 4.64, 5.0, 5.5] + \
           [CAB.p1 + (CAB.p2 - CAB.p1) * i / 6 for i in range(7)] + [CAB.p2 + (pc - CAB.p2) * i / 3 for i in range(1, 4)]
    A = arch(WB, ARCH_R); dom = [(q, SILL)] + A[::-1] + [(pc, SILL)] + [(p, roof_z(p) - ROUND) for p in reversed(edge)]
    doors = [rounded(DOOR_F, [0, 0, .07, .05], 4), rounded(DOOR_R, [0, 0, .05, .05], 4)]
    gap_in = [inset(d, .0105) for d in doors]; gap_out = [inset(d, -.0105) for d in doors]   # solid black strip, thin grooves break into dashes in the game
    b0, b1 = band(0, BAND[1] - BAND[0]), band(-.065, -.042)
    i0 = next(i for i in range(len(SHIELD)) if SHIELD[i][0] < pc <= SHIELD[i - 1][0]); run = []
    while SHIELD[i0 % len(SHIELD)][0] < pc: run.append(SHIELD[i0 % len(SHIELD)]); i0 += 1
    ws = [(pc, run[0][1])] + run + [(pc, run[-1][1])]
    L = [(dom, True), (b0, True), (b1, True), (ws, True), ([(q, BELT - .010), (pc, BELT - .010)], False), ([(q, BELT + .010), (pc, BELT + .010)], False)]
    L += [(g, True) for g in gap_in + gap_out] + [(w, True) for w in WIN.values()]
    for p in edge[1:5] + edge[10:]: L.append(([(p, SILL), (p, roof_z(p) - ROUND)], False))
    for z in (1.42, 1.56, 2.53, 2.555): L.append(([(CAB.p1, z), (pc, z)], False))
    for z in (1.612, 1.632, 1.665, 1.70, 1.735, 1.77, 1.805, 1.835): L.append(([(CAB.p1 if z in (1.70, 1.805) else CAB.p_at_y(.90), z), (pc, z)], False))
    for y in (.10, .20, .29, .37, .44, .51, .58, .64, .70, .76, .83): L.append(([(CAB.p_at_y(y), 1.56), (CAB.p_at_y(y), 1.885)], False))
    def classify(p, z):
        c = (p, z)
        if not inside(c, dom): return None
        for w in WIN.values():
            if inside(c, w): return ("Glass", -.012, "Trim")
        if inside(c, ws): return ("Glass", -.010, "Trim")
        for a, b in zip(gap_out, gap_in):
            if inside(c, a) and not inside(c, b): return ("Trim", .0025, "Trim")
        if p < CAB.q2: return ("Plate", 0, None)
        if abs(z - BELT) < .010: return ("Fixed_Gold", 0, None)
        if z > BELT: return ("Livery_stripe", 0, None)
        return ("Livery_stripe" if inside(c, b0) or inside(c, b1) else "Paint", 0, None)
    def shell():
        ov = panel(cab, L, classify, cab_n)[0]
        ps = sorted({round(v.x, 5) for v in ov if abs(v.y - (roof_z(v.x) - ROUND)) < 1e-4})
        # roof edge roundover, then straight across to the other side with a little crown
        K = 3; W = K + 3; vs, fs = [], []
        for p in ps:
            b = cab_pt(p, roof_z(p) - ROUND); _, _, nx, ny = CAB.at(p); hr = ROUND * (.5 + .5 * min(max((p - CAB.q2) / (CAB.q1 - CAB.q2), 0), 1))
            for j in range(K + 1): a = pi / 2 * j / K; s = -hr * (1 - math.cos(a)); vs.append(b + V((nx * s, ny * s, ROUND * math.sin(a))))
            e = vs[-1]; vs.append(V((e.x, e.y * .5, e.z + .012))); vs.append(V((e.x, 0, e.z + .016)))
        for i in range(len(ps) - 1):
            for j in range(W - 1): fs.append((i * W + j, i * W + j + 1, (i + 1) * W + j + 1, (i + 1) * W + j))
        add("Livery_stripe", vs, fs)
        for w in WIN.values(): sweep("Trim", w, [(-.020, 0), (-.011, .009), (.0015, .001)], cab)
        sweep("Chrome", arch(WB, ARCH_R, 20, SILL - .02), ARCH_TRIM, cab, closed=False)
        well(WB, 1.25, ARCH_R)
    both(shell)
    sweep("Trim", SHIELD, [(-.030, 0), (-.027, .009), (-.014, .012), (.008, .008), (.014, -.010)], cab)


# ---------------------------------------------------------------- shared details
def rail(name, mp, us, prof, ends=False):
    """Loft a cross-section [(height, v)...], listed from low v to high, along the u stations."""
    n = len(prof); vs = [mp(u, v, h) for u in us for h, v in prof]
    fs = [(i * n + j, (i + 1) * n + j, (i + 1) * n + j + 1, i * n + j + 1) for i in range(len(us) - 1) for j in range(n - 1)]
    if ends: fs += [tuple(range(n)), tuple(reversed(range(len(vs) - n, len(vs))))]
    add(name, vs, put(mp, fs))


def flutes(name, mp, c, w, h, n, h0, amp, vertical=True):
    """Ribbed lens: n rounded ridges."""
    vs, fs = [], []; a, b = (w, h) if vertical else (h, w); us = []
    for i in range(n):
        for f, k in ((0, 0), (.25, .8), (.5, 1), (.75, .8)): us.append((-a / 2 + a * (i + f) / n, h0 + amp * k))
    us.append((a / 2, h0))
    for u, z in us:
        for v in (-b / 2, b / 2): vs.append(mp(c[0] + u, c[1] + v, z) if vertical else mp(c[0] + v, c[1] + u, z))
    for i in range(len(us) - 1): f = (2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1); fs.append(f if vertical else f[::-1])
    add(name, vs, put(mp, fs))


def leds(name, mp, c, w, h, nx, nz, h0, r=.010):
    """LED lens: rows of small square optics standing on a lens plate."""
    cap(name, rr(w, h, .014, 1, c), h0, mp); a, b = w / nx * .43, h / nz * .41
    for i in range(nx):
        for j in range(nz):
            o = (c[0] + w * ((i + .5) / nx - .5) * .94, c[1] + h * ((j + .5) / nz - .5) * .90)
            pad(name, [(o[0] - a, o[1] - b), (o[0] + a, o[1] - b), (o[0] + a, o[1] + b), (o[0] - a, o[1] + b)], [(0, h0), (min(a, b) * .42, h0 + .010)], mp)


def flange(mp, c, r, h=.012, part="Silver", n=14, bolts=6):
    pad(part, circ(r, n, c), soft1(h, .004), mp)
    for i in range(bolts): a = 2 * pi * (i + .5) / bolts; pad("Chrome", circ(.009, 4, (c[0] + r * .84 * math.cos(a), c[1] + r * .84 * math.sin(a)), a), [(0, h), (.002, h + .006)], mp)


def screws(mp, pts, h=0.0, r=.006, part="Chrome"):
    for p in pts: pad(part, circ(r, 4, p, .4), [(0, h), (.002, h + .004)], mp)


def shutter(mp, x0, x1, z0, z1, stripe=None, r=.012):
    """Roll-up door: aluminium frame, real slats, bottom bar with two latches."""
    sweep("Silver", rect(x0, x1, z0, z1, r, 1), [(-.024, 0), (-.022, .011), (-.002, .013), (.003, .009), (.003, -.036)], mp)
    sweep("Trim", rect(x0, x1, z0, z1, r, 1), [(.003, -.008), (.010, -.014)], mp)
    n = round((z1 - z0 - .07) / .051); d = (z1 - z0 - .07) / n; b = z0 + .07; a0, a1 = x0 + .004, x1 - .004
    for k in range(n):
        z = b + k * d; w = stripe and stripe[0][0] < z + d / 2 < stripe[0][1]
        rail("Livery_stripe" if w else "Silver", mp, [a0, a1], [(-.036, z), (-.026, z + .007), (-.027, z + d - .004), (-.036, z + d)])
    rail("Silver", mp, [a0, a1], [(-.036, z0), (-.014, z0 + .004), (-.012, z0 + .010), (-.012, z0 + .058), (-.016, z0 + .066), (-.036, z0 + .070)])
    e = .09; y = z0 + .036; tube("Chrome", [mp(x0 + e, y, .010), mp(x1 - e, y, .010)], .0085, 6)
    for x in (x0 + e, x1 - e): pad("Trim", rr(.034, .040, .001, 0, (x, y)), [(0, -.012), (.001, .012), (.007, .017)], mp)


def lamp_pod(mp, c, w, h, part, nx=4, nz=2, part2=None, style="led", depth=.032, h0=-.02):
    """Warning or marker lamp in a chrome bezel with a clear cover."""
    o = rr(w, h, min(w, h) * .22, 2, c); t = .014
    sweep("Chrome", o, [(-.003, h0), (.004, depth), (t, depth - .020)], mp)
    if style == "led": leds(part, mp, c, w - 2 * t + .004, h - 2 * t + .004, nx, nz, depth - .016)
    else: flutes(part, mp, c, w - 2 * t + .004, h - 2 * t + .004, nx, depth - .019, .012)


def hose(part, mp, w0, w1, v0, layers, t, back, seed, both_ends=None, caps=True):
    """Stack of flat-folded hose. u points out of the pile, v is up, height is the width across."""
    rnd = random.Random(seed); pts = []
    for k in range(layers):
        j = rnd.uniform(-.022, .022); c = v0 + t * (k + .5); r = t * .5
        pts += [(j + r * .9 * math.cos(a) - r, c + r * .96 * math.sin(a)) for a in (-1.25, 0, 1.25)]
    if both_ends:
        for k in reversed(range(layers)):
            j = rnd.uniform(-.022, .022); c = v0 + t * (k + .5); r = t * .5
            pts += [(-both_ends + j - r * .9 * math.cos(a) + r, c + r * .96 * math.sin(a)) for a in (1.25, 0, -1.25)]
    else: pts += [(-back, v0 + t * layers), (-back, v0)]
    b = t * .30; sweep(part, pts, [(b, w0), (0, w0 + b * 1.2), (0, w1 - b * 1.2), (b, w1)], mp, True, caps, caps)


def cap_fitting(loc, d, r, length, part="Chrome", n=16, lugs=5):
    """Threaded outlet with a lugged cap."""
    lathe(part, [(r * .80, 0), (r * .86, length * .50)], loc, d, n)
    lathe("Chrome", [(r * .86, length * .50), (r * 1.17, length * .56), (r * 1.17, length * .90), (r * 1.02, length), (r * .74, length * .95), (0, length * 1.06)], loc, d, n)
    with xf(axis(loc, d)):
        for i in range(lugs if r > .041 else 0):
            a = 2 * pi * i / lugs; rbox("Chrome", (r * .22, r * .26, length * .20), (r * 1.22 * math.cos(a), r * 1.22 * math.sin(a), length * .78), Matrix.Rotation(a, 3, "Z"), 0, 1, ("-x", "-z"))


def grab(p0, p1, out, r=.016, part="Chrome", n=7):
    """Straight grab rail on two stanchions."""
    p0, p1, o = V(p0), V(p1), V(out); d = (p1 - p0).normalized(); tube(part, [p0 + o, p1 + o], r, n)
    for p, s in ((p0, 1), (p1, -1)):
        q = p + d * s * .035; lathe(part, [(r * 2.1, 0), (r * 1.15, .016), (r * 1.1, o.length)], q, o, 6)
        lathe(part, [(r * 1.1, -.036), (r * 1.65, -.022), (r * 1.65, .022), (r * 1.1, .036)], q + o, d, 6)


# ---------------------------------------------------------------- nose
BUMP = Outline(1.29, 6.76, .15, 9.0, 0, .05)
def bump(p, z, h=0.0):
    x, y, a, b = BUMP.at(p); h += .011 * max(0, 1 - ((z - .735) / .107) ** 2)      # a little crown so the chrome catches light
    return V((x + a * h, y + b * h, z))
bump.flip = True


def quad_lamp(p, z, kind):
    """One chrome housing holding two lamps, each a recessed reflector behind its own cover."""
    mp = cab_plane(p, z); o = rr(.475, .215, .042, 3)
    sweep("Chrome", o, [(-.004, -.11), (-.004, .042), (.010, .058), (.025, .044)], mp)
    holes = [rr(.186, .139, .030, 3, (c, 0)) for c in (-.1015, .1015)]; dom = inset(ccw(o), .025)
    panel(mp, [(dom, True)] + [(q, True) for q in holes], lambda u, v: None if any(inside((u, v), q) for q in holes) or not inside((u, v), dom) else ("Chrome", .044, None))
    for k, (c, q) in enumerate(zip((-.1015, .1015), holes)):
        sweep("Chrome", q, [(-.007, .044), (-.003, .053), (.005, .030)], mp)
        sweep("Silver", q, [(.005, .032), (.020, .012)], mp)
        if kind == "head":
            cap("Silver", inset(ccw(q), .019), .0115, mp); flutes("HeadLight", mp, (c, 0), .138, .088, 7, .0125, .011)
        else:
            leds("LightRed_Front" if k == 0 else "LightBlue_Front", mp, (c, 0), .146, .098, 5, 2, .016)
        pad("LampGlass", inset(ccw(q), .004), [(0, .038), (.016, .045)], mp)
    pass


def build_nose():
    def half():
        p = CAB.p_at_y(.915); quad_lamp(p, 1.475, "warn"); quad_lamp(p, 1.222, "head")
        # chrome band wrapping the corner, with the turn lamp in it
        us = [5.962] + [CAB.p1 + (CAB.p2 - CAB.p1) * i / 6 for i in range(7)]
        rail("Chrome", cab, us, [(0, 1.116), (.012, 1.119), (.012, 1.140), (.007, 1.146), (.007, 1.298), (.012, 1.304), (.012, 1.325), (0, 1.328)], True)
        mp = cab_plane(CAB.p1 + .115, 1.222); s = "Signal" + ("FL" if SIDE[-1] == "L" else "FR")
        sweep("Chrome", rr(.185, .135, .03, 3), [(0, -.04), (0, .022), (.005, .030), (.012, .030), (.017, .004)], mp)
        flutes(s, mp, (0, 0), .152, .102, 7, .006, .011)
        pad("LampGlass", rr(.149, .099, .016, 3), [(0, .026), (.012, .031)], mp)
        lamp_pod(cab_plane(6.032, .765), (0, 0), .135, .105, "LightRed_Side", 3, 2, depth=.028)
        # roof edge markers
        for p in (CAB.p1 + .16, CAB.p_at_y(.78), CAB.p_at_y(.36)) + ((CAB.pc,) if SIDE[-1] == "L" else ()):
            o = cab_pt(p, 2.56); _, _, a, b = CAB.at(p); n = V((a, b, .55)).normalized(); mp = plane(o + V((a, b, 0)) * -.012 + V((0, 0, .036)), (-b, a, 0), n.cross(V((-b, a, 0))), n)
            pad("Trim", rr(.112, .040, .012, 1), [(0, -.01), (.004, .010)], mp); pad("LightAmber", rr(.094, .026, .010, 1), [(0, .010), (.006, .023)], mp)
    both(half)
    # grille: tapered like the keystone badge on top of it
    mp = front_at(6.30); W = lambda z: .560 + (z - .93) * .075 / .70; o = rounded([(-W(.93), .93), (W(.93), .93), (W(1.63), 1.63), (-W(1.63), 1.63)], .055, 4)
    sweep("Chrome", o, [(0, -.06), (0, .060), (.004, .076), (.014, .086), (.030, .086), (.046, .076), (.054, .060), (.058, .015)], mp); cap("Grille", inset(o, .05), .018, mp)
    zs = [.985, 1.160, 1.200, 1.370, 1.410, 1.578]
    for i in (1, 3):
        z = (zs[i] + zs[i + 1]) / 2; w = W(z) - .045
        rail("Chrome", mp, [-w, w], [(.020, z - .026), (.058, z - .026), (.068, z - .022), (.075, z - .010), (.075, z + .010), (.068, z + .022), (.058, z + .026), (.020, z + .026)])
    for z0, z1 in ((zs[0], zs[1]), (zs[2], zs[3]), (zs[4], zs[5])):
        q = [(-W(z0) + .05, z0 - .004), (W(z0) - .05, z0 - .004), (W(z1) - .05, z1 + .004), (-W(z1) + .05, z1 + .004)]
        for s in (1, -1):
            P = .034; k0 = -24
            for k in range(k0, 25):  # wire u = k P + s (v - mid)
                mid = (z0 + z1) / 2; lo, hi = z0 - .004, z1 + .004; u = lambda v: k * P + s * (v - mid) * .9
                for side in (-1, 1):  # clip to the tapered sides
                    lim = lambda v: side * (W(v) - .05); f = lambda v: side * (u(v) - lim(v))
                    if f(lo) > 0 and f(hi) > 0: lo = hi; break
                    if f(lo) > 0 or f(hi) > 0:
                        a, b = lo, hi
                        for _ in range(30): m = (a + b) / 2; a, b = (m, b) if (f(m) > 0) == (f(a) > 0) else (a, m)
                        lo, hi = (a, hi) if f(lo) > 0 else (lo, a)
                if hi - lo < .006: continue
                h = .046 if s > 0 else .051; t = .0042
                add("Silver", [mp(u(lo) - t, lo, h), mp(u(lo) + t, lo, h), mp(u(hi) + t, hi, h), mp(u(hi) - t, hi, h)], put(mp, [(0, 1, 2, 3)]))
    key = [(-.092, 1.565), (.092, 1.565), (.138, 1.725), (-.138, 1.725)]
    pad("Chrome", rounded(key, .016, 3), [(0, -.02), (0, .098), (.004, .110), (.012, .114), (.018, .112), (.021, .104)], mp)
    pad("Gloss", rounded(inset(key, .0205), .009, 2), [(0, .104), (.003, .107)], mp); pad("Chrome", rounded(inset(key, .044), .006, 2), [(0, .106), (.003, .113), (.006, .114)], mp)
    # bumper: rolled chrome channel, lamps and siren speaker let into the face
    ps = [6.125, 6.35, BUMP.p1] + [BUMP.p1 + (BUMP.p2 - BUMP.p1) * i / 6 for i in range(1, 7)] + [BUMP.p2 + (BUMP.pc - BUMP.p2) * i / 4 for i in range(1, 5)]
    lo, hi = .628, .842; pc = BUMP.pc; LY = .70; hole = circ(.056, 16, (pc - LY, .735)); spk = rr(.40, .150, .03, 4, (pc, .735)); half_spk = [p for p in spk if p[0] < pc]
    k0 = next(i for i in range(len(spk)) if spk[i][0] < pc <= spk[i - 1][0]); half_spk = [spk[(k0 + i) % len(spk)] for i in range(len(spk) // 2)]; half_spk = [(pc, half_spk[0][1])] + half_spk + [(pc, half_spk[-1][1])]
    def bumper():
        panel(bump, [([(ps[0], lo)] + [(pc, lo), (pc, hi)] + [(ps[0], hi)], True), (hole, True), (half_spk, True)] + [([(p, lo), (p, hi)], False) for p in ps[1:-1]] + [([(ps[0], z), (pc, z)], False) for z in (.665, .805)],
              lambda p, z: None if inside((p, z), hole) or inside((p, z), half_spk) else ("Chrome", 0, None), lambda p, z: (V((BUMP.at(p)[2], BUMP.at(p)[3], (z - .735) / .107 * .011 * 2 / .107))).normalized())
        rail("Chrome", bump, ps, [(-.05, .586), (-.014, .586), (.002, .591), (.009, .604), (.007, .618), (0, lo)])
        rail("Chrome", bump, ps, [(0, hi), (.007, .852), (.009, .866), (.002, .879), (-.014, .884), (-.05, .884)])
        for z, part, up in ((.880, "Plate", 1), (.590, "Trim", -1)):
            vs = [v for p in ps for v in (bump(p, z, -.03), V((bump(p, z, -.03).x, 0, z)))]
            add(part, vs, [((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) if up > 0 else (2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1)) for i in range(len(ps) - 1)])
        span("Chrome", (6.118, 6.135), (1.13, 1.294), (.588, .882), .004)
        sweep("Chrome", hole, [(-.018, 0), (-.012, .011), (-.002, .010), (.004, -.004)], bump); sweep("Silver", hole, [(.004, -.002), (.014, -.030), (.034, -.042)], bump)
        cap("Silver", circ(.022, 16, (pc - LY, .735)), -.042, bump); pad("HeadLight", circ(.020, 8, (pc - LY, .735)), [(0, -.042), (.002, -.022), (.010, -.016)], bump)
        pad("LampGlass", circ(.053, 16, (pc - LY, .735)), [(0, -.008), (.020, .001)], bump)
        lamp_pod(plane(bump(pc - .47, .735), bump(pc - .46, .735) - bump(pc - .48, .735), (0, 0, 1), (1, .05, 0)), (0, 0), .125, .105, "LightBlue_Front", 3, 2, depth=.030)
    both(bumper)
    sweep("Chrome", spk, [(-.014, 0), (-.008, .010), (.003, .007), (.008, -.05)], bump); pad("Grille", spk, [(.006, -.045), (.008, -.046)], bump)
    for i in range(6): z = .735 + (i - 2.5) * .023; rail("Silver", bump, [pc - .192, pc, pc + .192], [(-.030, z - .010), (-.012, z - .008), (-.004, z + .002), (-.010, z + .006)])
    for s in (-1, 1): rail("Silver", plane(bump(pc, 0), (0, -1, 0), (0, 0, 1), (1, 0, 0)), [s * .066 - .006, s * .066 + .006], [(-.04, .665), (-.001, .665), (-.001, .805), (-.04, .805)])
    # air horns on the driver's side, bell on the other
    for y, l in ((.80, .40), (.93, .34)):
        lathe("Chrome", [(0, 0), (.030, .002), (.031, .05), (.018, .062), (.022, l * .7), (.046, l * .95), (.063, l + .002), (.058, l + .003), (.030, l - .05)], (6.70 - l, y, .975), (1, 0, 0), 18)
        lathe("Grille", [(.030, 0), (0, 0)], (6.70 - .05, y, .975), (1, 0, 0), 10)
        for x in (.09, .24): rbox("Chrome", (.022, .030, .085), (6.70 - l + x, y, .925), None, 0, 1, ("-z", "+z"))
    bx, by = 6.52, -.90
    lathe("Chrome", [(.098, 0), (.101, .006), (.097, .014), (.078, .040), (.066, .085), (.058, .125), (.038, .152), (.014, .160), (.018, .180), (0, .195)], (bx, by, .925), (0, 0, 1), 20)
    lathe("Trim", [(0, .02), (.097, .003)][::-1], (bx, by, .925), (0, 0, -1), 12)
    for s in (-1, 1): tube("Chrome", [(bx, by + s * .128, .885), (bx, by + s * .128, 1.085), (bx, by, 1.085)], .011, 6, .05, True, 3)


def mirror():
    """Tall chrome mirror on a tube arm, round spot mirror under it."""
    c = V((6.06, 1.515, 2.10)); mp = plane(c, (0, 1, 0), (0, 0, 1), (1, 0, .0)); o = rr(.205, .44, .05, 3)
    pad("Chrome", o, [(.010, -.040), (0, -.028), (.004, .012), (.020, .038), (.055, .054)], mp)
    bk = plane(c, (0, 1, 0), (0, 0, 1), (-1, 0, 0)); sweep("Trim", inset(o, .012), [(-.002, .040), (.010, .039)], bk); cap("MirrorGlass", inset(o, .010), .0385, bk)
    tube("Chrome", [(5.955, 1.258, 2.42), (6.03, 1.515, 2.42), (6.03, 1.515, 2.28)], .012, 6, .05, False, 2); tube("Chrome", [(6.03, 1.515, 1.90), (6.03, 1.515, 1.60), (5.975, 1.27, 1.57)], .012, 6, .08, False, 3)
    lathe("Chrome", [(.03, 0), (.03, .006), (.02, .012)], (5.955, 1.246, 2.42), (0, 1, 0), 8); rbox("Trim", (.075, .035, .075), (5.975, 1.285, 1.57), None, .010)
    lathe("Chrome", [(.084, -.012), (.090, -.004), (.072, .026), (.036, .042), (0, .046)], (6.045, 1.515, 1.765), (1, 0, 0), 14); lathe("MirrorGlass", [(.084, .012), (.06, .022), (0, .030)], (6.045, 1.515, 1.765), (-1, 0, 0), 14)


def handle(x, z):
    mp = side_at(1.27); pad("Chrome", rr(.100, .165, .020, 2, (x, z)), soft1(.014, .006), mp); cap("Trim", rr(.066, .118, .016, 2, (x, z)), .0145, mp)
    tube("Chrome", [(x, 1.28, z + .048), (x, 1.315, z + .048), (x, 1.315, z - .048), (x, 1.28, z - .048)], .0095, 5, .018, False, 1)


def build_cab_fittings():
    def half():
        mirror(); handle(5.205, 1.60); handle(3.56, 1.60)
        grab((5.035, 1.268, 1.34), (5.035, 1.268, 2.06), (0, .07, 0)); grab((3.375, 1.268, 1.34), (3.375, 1.268, 2.06), (0, .07, 0))
        lamp_pod(side_at(1.27), (3.255, 1.08), .145, .095, "LightRed_Side", 4, 2)
        pad("Fixed_Amber", rr(.045, .11, .008, 2, (5.60, .72)), soft1(.008, .003), side_at(1.27))
        # diamond plate steps under the doors
        for x0, x1 in ((5.475, 6.05), (3.06, 4.03)):
            rail("Plate", side_at(0), [x0, x1], [(1.02, .50), (1.268, .50), (1.280, .512), (1.280, .590), (1.272, .606), (1.262, .622), (1.0, .622)], True)
        d = "Decal" + "Door" + SIDE[-1]; cap(d, rect(5.27, 5.90, 1.44, 1.80, 0, 0), .004, side_at(1.27))
    both(half)
    # wipers
    for y, s in ((.78, -1), (.02, -1), (-.74, -1)):
        f = lambda dy, z, h: cab(CAB.pc - (y + dy), z, h)
        lathe("Trim", [(.023, 0), (.019, .028), (0, .036)], f(0, 1.895, .0), cab_n(CAB.pc - y, 1.895), 7)
        tube("Trim", [f(0, 1.895, .026), f(s * .20, 1.955, .034), f(s * .42, 2.00, .030)], .008, 5); tube("Trim", [f(s * .12, 1.965, .010), f(s * .42, 1.992, .010), f(s * .70, 2.012, .010)], .0085, 4)


# ---------------------------------------------------------------- body
BODY = Outline(1.25, 1.68, .05, 200.0, -2.05, .05)
def body(p, z, h=0.0): x, y, a, b = BODY.at(p); return V((x + a * h, y + b * h, z))
body.flip = True
BP = lambda y: BODY.qc + y                                            # p of a point on the rear face
BED, INR = 1.95, .80                                                  # hose bed floor, half width between the rear posts
STRIPES = [(HIGH, HIGH + .16), (HIGH - .065, HIGH - .042)]


def chev(y, z, w=.215): return int(math.floor((z + abs(y)) / w)) % 2 == 0
def chev_lines(u, y0, y1, z0, z1, w=.215):
    out = []
    for k in range(int((z0 + y0) / w), int((z1 + y1) / w) + 2): c = k * w; out.append(([(u(y0), c - y0), (u(y1), c - y1)], False))
    return out


def shell(top, shutters):
    ps0, ps1 = BP(INR), BODY.pc - 1.04; A = arch(0, ARCH_R); dom = [(ps0, .64), (-ARCH_R, .64)] + A[::-1][1:-1] + [(ARCH_R, .64), (ps1, .64), (ps1, top), (ps0, top)]
    holes = [rect(*s, .012, 2) for s in shutters]; q1, q2, p1, p2 = BODY.q1, BODY.q2, BODY.p1, BODY.p2
    L = [(dom, True)] + [(h, True) for h in holes] + [([(p, .64), (p, top)], False) for p in (q2, (q1 + q2) / 2, q1, p1, (p1 + p2) / 2, p2)]
    xs = [q1 - .01] + [v for s in sorted(shutters) if s[2] < HIGH for v in s[:2]] + [p2 + .01]      # band edges only where there is paint
    L += [([(a, z), (b, z)], False) for s in STRIPES for z in s for a, b in zip(xs[::2], xs[1::2])] + chev_lines(BP, INR, q1 - BODY.qc, .64, top)
    def cl(p, z):
        if not inside((p, z), dom) or any(inside((p, z), h) for h in holes): return None
        if p > p2: return ("Plate", 0, None)
        if p < q1: return ("Fixed_Chevron" if chev(p - BODY.qc, z) else "Paint", 0, None)
        return ("Livery_stripe" if any(a < z < b for a, b in STRIPES) else "Paint", 0, None)
    panel(body, L, cl, lambda p, z: V((*BODY.at(p)[2:], 0)))
    for s in shutters: shutter(side_at(1.25), *s, stripe=STRIPES)


def build_body():
    LOW, HIGHTOP = 1.60, 2.44
    def half():
        left = SIDE[-1] == "L"; top = HIGHTOP if left else LOW
        fr, re = (.815, 1.605, .735), (-1.975, -.815, .735)
        shell(top, [(*fr, top - .075), (*re, top - .075)] + ([(-.72, .72, 1.665, top - .075)] if left else []))
        sweep("Chrome", arch(0, ARCH_R, 20, .62), ARCH_TRIM, side_at(1.25), closed=False); well(0, 1.25, ARCH_R, .85)
        # polished corner trims, lower rub rail
        for x0, x1 in ((-2.05, -.742), (.742, 1.68)): rail("Silver", side_at(1.25), [x0, x1], [(-.02, .600), (.012, .600), (.020, .608), (.020, .642), (.012, .650), (0, .652)], True)
        z1 = 3.0 if left else LOW
        rail("Silver", plane((-2.05, INR, 0), (0, 0, 1), (0, 1, 0), (-1, 0, 0)), [.645, z1], [(-.03, -.012), (.008, -.012), (.012, -.008), (.012, .030), (.0, .034)])
        # return wall between corner panel and the middle
        add("Plate", [(-2.05, INR, .64), (-1.86, INR, .64), (-1.86, INR, z1), (-2.05, INR, z1)], [(0, 1, 2, 3)])
        # middle of the rear: chevrons round the compartment
        mp = rear_at(-1.88); hole = [(0, .735), (.50, .735), (.50, 1.70), (0, 1.70)]
        panel(mp, [([(0, .64), (INR, .64), (INR, BED), (0, BED)], True), (hole, True)] + chev_lines(lambda y: max(y, 0), 0, INR, .64, BED),
              lambda y, z: None if inside((y, z), hole) or y > INR or z > BED or z < .64 or y < 0 else ("Fixed_Chevron" if chev(y, z) else "Paint", 0, None))
        # side details round the wheel
        S = side_at(1.25); bz = top if not left else 1.62
        lamp_pod(S, (0, 1.515), .175, .085, "LightRed_Side", 4, 2)
        for x in (-.60, .60):
            s = 1 if x > 0 else -1; o = [(x - .09, 1.21), (x + .09, 1.21), (x + .09, 1.55), (x - .09, 1.55)]
            if x > 0: o = [(.655, 1.175), (.765, 1.175), (.765, 1.545), (.49, 1.545), (.49, 1.385)]
            else: o = [(-.765, 1.175), (-.655, 1.175), (-.49, 1.385), (-.49, 1.545), (-.765, 1.545)]
            pad("Silver", rounded(o, .018, 2), soft1(.016, .005), S); cap("Trim", circ(.016, 7, (s * .63, 1.47)), .018, S)
        for x in (-.765, .765): pad("Fixed_Amber" if x > 0 else "Reflector", rr(.05, .028, .009, 2, (x, .70)), soft1(.012, .004), S)
        if left:
            rail("Plate", side_at(0), [-2.06, 1.69], [(1.13, HIGHTOP - .004), (1.272, HIGHTOP - .004), (1.280, HIGHTOP + .006), (1.280, HIGHTOP + .046), (1.270, HIGHTOP + .056), (1.13, HIGHTOP + .060)], True)
            span("Paint", (-2.05, 1.67), (INR, 1.205), (HIGHTOP + .05, 3.0), .02, 1, ("-z", "+z")); rail("Plate", side_at(0), [-2.06, 1.69], [(INR - .02, 3.0), (1.215, 3.0), (1.225, 3.008), (1.225, 3.052), (1.215, 3.062), (INR - .02, 3.062), (INR - .02, 3.0)], True)
            U = side_at(1.205)
            for x, p in ((1.40, "LightRed_Side"), (-1.78, "LightRed_Side")): lamp_pod(U, (x, 2.76), .20, .13, p, 4, 2)
            for x in (1.08, -1.46): lamp_pod(U, (x, 2.76), .30, .15, "LightWhite", 7, 1, style="flute")
        else:
            rail("Plate", side_at(0), [-2.06, 1.69], [(.86, LOW - .004), (1.272, LOW - .004), (1.280, LOW + .006), (1.280, LOW + .050), (1.270, LOW + .060), (.86, LOW + .062)], True)
            span("Paint", (-2.05, 1.67), (INR, .90), (LOW - .02, 3.0), .016, 1, ("-z", "+z")); rail("Plate", side_at(0), [-2.06, 1.69], [(INR - .02, 3.0), (.915, 3.0), (.925, 3.008), (.925, 3.052), (.915, 3.062), (INR - .02, 3.062), (INR - .02, 3.0)], True)
            for x in (-1.35, -.45, .45, 1.30): rbox("Paint", (.06, .05, 1.28), (x, .915, 2.32), None, .012, 1, ("-y",))
    both(half)
    shutter(rear_at(-1.88), -.50, .50, .735, 1.70); cap("DecalRear", rect(-.40, .40, 1.15, 1.50, 0, 0), -.018, rear_at(-1.88))
    # hose bed: floor, walls, divider
    add("SilverDark", [(-1.88, -INR, BED), (1.6, -INR, BED), (1.6, INR, BED), (-1.88, INR, BED)], [(0, 1, 2, 3)])
    for y, f in ((INR - .002, (0, 1, 2, 3)), (-INR + .002, (0, 3, 2, 1))): add("SilverDark", [(-1.88, y, BED), (1.62, y, BED), (1.62, y, 3.0), (-1.88, y, 3.0)], [f])
    add("Plate", [(1.60, -INR, BED), (1.60, INR, BED), (1.60, INR, 3.0), (1.60, -INR, 3.0)], [(0, 3, 2, 1)]); add("Plate", [(1.68, -1.25, .64), (1.68, 1.25, .64), (1.68, 1.2, 3.0), (1.68, -.9, 3.0)], [(0, 1, 2, 3)])
    span("Plate", (1.58, 1.70), (-INR - .12, INR + .42), (2.985, 3.062), .012); span("Plate", (-1.80, 1.58), (.045, .075), (BED, 2.86), 0); span("Plate", (-1.80, -1.45), (.07, .30), (BED, 2.80), .010, 1, ("-z",))
    rail("Silver", plane((-1.88, 0, BED), (0, 1, 0), (0, 0, 1), (-1, 0, 0)), [-INR, INR], [(-.06, .012), (.018, .012), (.026, .004), (.026, -.030), (.016, -.036), (0, -.038)][::-1])
    # rear step and underside
    mp = top_at(.56); pad("Plate", rr(.53, 2.50, .05, 4, (-2.115, 0)), [(.012, 0), (0, .012), (0, .062), (.004, .074), (.014, .080)], mp, True)
    for y in (-.10, 0, .10): pad("TailLens", rr(.045, .022, .008, 2, (y, .60)), soft1(.010, .004), rear_at(-2.38))
    for y in (-1.10, 1.10): pad("Reflector", rr(.10, .040, .010, 2, (y, .60)), soft1(.010, .004), rear_at(-2.38))
    for x0, x1 in ((-2.0, -.74), (.74, 1.66)): span("Trim", (x0, x1), (-1.2, 1.2), (.585, .645), .01)
    span("Trim", (5.46, 6.24), (-1.18, 1.18), (.56, .625), .01); span("Trim", (3.08, 4.04), (-1.18, 1.18), (.56, .625), .01)
    for x0, x1, w in ((-1.87, -.70, 1.22), (-.70, .70, .41), (.70, 1.66, 1.22), (1.66, 3.06, 1.045), (3.06, 4.05, 1.22), (4.05, 5.45, .54), (5.45, 6.05, 1.22), (6.05, 6.27, 1.0)):   # closed floor, seen from below only
        add("Trim", [(x0, -w, .66), (x1, -w, .66), (x1, w, .66), (x0, w, .66)], [(0, 3, 2, 1)])
    # license plate holder under the step
    mp = rear_at(-2.375); pad("Trim", rect(-.185, .185, .400, .590, .012, 2), [(0, -.03), (0, .004), (.003, .007)], mp, True)
    sweep("Chrome", rect(-.185, .185, .400, .590, .012, 2), [(0, .006), (.002, .013), (.010, .013), (.012, .006)], mp)
    for y in (-.43, .43): span("Trim", (-1.84, 6.1), (y - .05, y + .05), (.48, .70), .012, 1, ("+z",))
    for x in (0, WB): tube("Trim", [(x, -.95, HUB), (x, .95, HUB)], .07, 8, caps=False); lathe("Trim", [(.10, -.2), (.20, -.13), (.22, 0), (.20, .13), (.10, .2)], (x - .05, 0, HUB), (1, 0, 0), 10) if x == 0 else None
    for y in (-1, 1): rbox("Trim", (.02, .64, .50), (-.80, y * .90, .40), None, 0); rbox("Trim", (.02, .36, .42), (3.98, y * 1.05, .40), None, 0)
    tube("SilverDark", [(2.9, -.75, .46), (1.0, -.75, .46), (.95, -1.18, .46)], .06, 8, .15, True, 2); span("Silver", (1.72, 2.62), (.42, .98), (.32, .58), .05)


# ---------------------------------------------------------------- pump bay
def gauge(mp, x, z, r, tag=None, n=12, needle=.6, ticks=0, dial="Fixed_Gauge"):
    if tag: pad(tag, rr(r * 2.75, r * 3.5, .001, 0, (x, z - r * .45)), [(0, 0), (.003, .006)], mp)
    c = circ(r, n, (x, z)); sweep("Chrome", c, [(-r * .17, .003), (-r * .06, .023), (r * .07, .013)], mp); cap(dial, inset(c, r * .06), .0130, mp)
    a = needle * 2 * pi; d, e = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a)); w = r * .07
    q = [(x - d[0] * r * .2 - e[0] * w, z - d[1] * r * .2 - e[1] * w), (x + d[0] * r * .72, z + d[1] * r * .72), (x - d[0] * r * .2 + e[0] * w, z - d[1] * r * .2 + e[1] * w)]
    add("Fixed_TagRed", [mp(*p, .0150) for p in q], put(mp, [(0, 1, 2)]))
    for i in range(ticks):
        b = math.radians(225 - 270 * i / (ticks - 1)); d, e = (math.cos(b), math.sin(b)), (-math.sin(b), math.cos(b)); w = r * .028
        add("Trim", [mp(x + d[0] * r * s + e[0] * w * t, z + d[1] * r * s + e[1] * w * t, .0135) for s, t in ((.70, 1), (.70, -1), (.88, -1), (.88, 1))], put(mp, [(0, 1, 2, 3)] if u_ccw else [(0, 3, 2, 1)]))
u_ccw = True


def pull(mp, x, z, tag=None):
    """Valve pull: chrome oval handle on a rod, with a colored insert."""
    sweep("Chrome", circ(.009, 4, (x, z)), [(0, 0), (0, .050)], mp); o = rr(.088, .030, .0149, 2, (x, z))
    sweep("Chrome", o, [(0, .046), (.002, .056), (.007, .057)], mp); cap(tag or "Chrome", inset(o, .007), .057, mp)


def build_pump():
    X0, X1 = 1.73, 2.99
    def half():
        left = SIDE[-1] == "L"; y = 1.10; mp = side_at(y)
        add("Trim", [(1.66, 1.05, .6), (3.06, 1.05, .6), (3.06, 1.05, 2.2), (1.66, 1.05, 2.2)], [(0, 3, 2, 1)])
        boards = ((.775, 1.375), (1.415, 1.855), (1.895, 2.150))
        for z0, z1 in boards: pad("Fixed_Panel", rect(X0 + .03, X1 - .03, z0, z1, 0, 0), [(0, -.03), (0, 0)], mp)
        for z0, z1 in ((.745, .775), (1.375, 1.415), (1.855, 1.895), (2.150, 2.185)): rail("Silver", mp, [X0 - .03, X1 + .03], [(-.03, z0), (.006, z0), (.012, z0 + .006), (.012, z1 - .006), (.006, z1), (-.03, z1)])
        for x in (X0 - .005, X1 + .005): rail("Silver", plane((x, y, 0), (0, 0, 1), (1, 0, 0), (0, 1, 0)), [.745, 2.185], [(-.05, -.030), (.008, -.030), (.015, -.024), (.015, .024), (.008, .030), (-.05, .030)])
        # kick plate, running board
        rail("Plate", mp, [1.66, 3.04], [(-.02, .64), (.010, .64), (.010, .740), (.004, .746), (-.03, .746)])
        rail("Plate", side_at(0), [1.685, 3.035], [(1.00, .50), (1.262, .50), (1.276, .512), (1.276, .640), (1.268, .652), (1.256, .658), (1.04, .658)], True)
        gx = lambda i, n=6, a=2.88, d=.128: a - i * d
        if left:
            # instruments: engine trio, governor, switches, two big masters
            pad("Fixed_PanelGrey", rect(2.60, 2.93, 1.915, 2.130, .012, 2), soft1(.006, .003), mp); gauge(mp, 2.765, 2.022, .052, None, 16, .55, 7)
            for x, z in ((2.875, 2.085), (2.655, 2.085), (2.875, 1.960), (2.655, 1.960)): gauge(mp, x, z, .026, None, 14, .3 + x % .3)
            pad("Fixed_PanelGrey", rect(2.36, 2.575, 1.915, 2.130, .012, 2), soft1(.006, .003), mp); pad("Trim", rect(2.385, 2.55, 1.935, 2.110, .012, 2), soft1(.014, .004), mp); cap("Fixed_Screen", rect(2.40, 2.535, 2.045, 2.098, 0, 0), .0145, mp)
            for i, c in enumerate(("Fixed_TagRed", "Fixed_TagYellow", "Fixed_TagGreen", "Fixed_TagYellow")): pad(c, rr(.026, .032, .006, 2, (2.415 + i * .035, 1.998)), soft1(.019, .003, .013), mp)
            for i in range(3): pad("Chrome", circ(.008, 6, (2.43 + i * .04, 1.958)), soft1(.026, .004, .013), mp)
            for i, x in enumerate((2.235, 2.00)): gauge(mp, x, 2.022, .088, None, 20, (.42, .31)[i], 11)
            for i in range(5): pad("Chrome" if i % 2 else "Fixed_PanelGrey", rr(.045, .026, .006, 1, (1.825, 1.945 + i * .038)), soft1(.012, .003), mp)
        else:
            for i, x in enumerate((2.62, 2.40)): gauge(mp, x, 2.022, .075, None, 20, (.42, .31)[i], 9)
            pad("Fixed_PanelGrey", rect(2.73, 2.93, 1.915, 2.130, .012, 2), soft1(.006, .003), mp); gauge(mp, 2.83, 2.055, .052, None, 16, .5, 7)
            for i, c in enumerate(("Fixed_TagGreen", "Fixed_TagYellow", "Fixed_TagRed")): pad(c, rr(.030, .028, .006, 2, (2.782 + i * .048, 1.948)), soft1(.016, .003, .006), mp)
            pad("Silver", rect(1.80, 2.26, 1.93, 2.11, .02, 2), soft1(.008, .003), mp); [cap("Trim", rect(1.825, 2.235, z, z + .011, 0, 0), .0086, mp) for z in (1.955, 1.983, 2.011, 2.039, 2.067)]
        T = ["Fixed_TagYellow", "Silver", "Fixed_TagBlue", "Fixed_TagRed", "Fixed_TagGreen", "Fixed_HoseRed"]
        for i in range(6 if left else 4): x = gx(i); gauge(mp, x, 1.775, .038, T[i], 16, .2 + .13 * i); pull(mp, x, 1.688, T[i])
        for i in range(4 if left else 3): x = gx(i); gauge(mp, x, 1.565, .038, T[(i + 3) % 6], 16, .7 - .11 * i); pull(mp, x, 1.478, T[(i + 3) % 6])
        # two gated valves with crank wheels, tank level
        for vx, z, c in ((2.045, 1.765, "Fixed_TagRed"), (2.045, 1.545, "Silver")) if left else ((2.28, 1.765, "Fixed_TagRed"), (2.28, 1.545, "Silver"), (2.465, 1.545, "Fixed_TagBlue")):
            q = (vx, z); sweep("Chrome", circ(.066, 18, q), [(0, .014), (.004, .036), (.015, .024)], mp); pad(c, circ(.053, 18, q), [(0, .020), (.02, .026)], mp); pad("Chrome", circ(.016, 10, q), [(0, .022), (.004, .036)], mp)
            lathe("Trim", [(.011, 0), (.013, .022), (0, .034)], mp(q[0] - .046, q[1] - .020, .030), (0, 1, 0), 6)
        x = 1.885 if left else 2.06; pad("Fixed_TagBlue", rect(x - .042, x + .042, 1.63, 1.83, .010, 2), soft1(.010, .003), mp)
        for i, c in enumerate(("Fixed_TagRed", "Fixed_Amber", "Fixed_Amber", "Fixed_Amber", "Fixed_TagGreen")): pad(c, circ(.0105, 5, (x, 1.658 + i * .036)), [(0, .010), (.004, .017)], mp)
        for q, d in (((1.885, 1.545), 0), ((2.34 if left else 1.90, 1.478), 0)): pull(mp, *q, "Silver")
        for q in ((2.18, 1.60), (2.36, 1.60)) if left else ((1.90, 1.80), (1.90, 1.715), (1.90, 1.63)):
            pad("Silver", rr(.10, .06, 0, 0, q), soft1(.005, .003), mp)
            for k, w in ((.013, .076), (0, .060), (-.013, .070)): cap("Trim", rr(w, .0055, 0, 0, (q[0], q[1] + k)), .0075, mp)
        # plumbing
        c = (2.06, 1.085); flange(mp, c, .172, .016, "Silver", 22, 8); lathe("Silver", [(.142, 0), (.134, .016), (.104, .050)], mp(*c, .014), (0, 1, 0), 20)
        cap_fitting(mp(*c, .055), (0, 1, -.10), .112, .135, "SilverDark", 20, 6)
        for x in ((2.46, 2.76) if left else (2.46, 2.74)):
            f = (x, 1.225); flange(mp, f, .084, .012, "Silver", 14, 4); lathe("Chrome", [(.062, 0), (.056, .022), (.046, .050)], mp(*f, .010), (0, 1, -.12), 14); cap_fitting(mp(x, 1.222, .040), (0, 1, -.85), .046, .150, "Chrome", 16, 5)
        f = (2.44, .935); flange(mp, f, .062, .012, "Silver", 12, 0); cap_fitting(mp(*f, .010), (0, 1, -.15), .040, .105, "Chrome", 16, 5)
        # relief lever in a slot, drain levers, access door
        pad("Silver", rr(.085, .30, .04, 4, (2.29, .955)), soft1(.008, .003), mp); cap("Trim", rr(.022, .22, .0109, 2, (2.29, .955)), .0085, mp); tube("Chrome", [mp(2.29, .99, .0), mp(2.29, .90, .085)], .009, 7); lathe("Trim", [(.013, -.012), (.018, 0), (.012, .014), (0, .018)], mp(2.29, .893, .090), (0, 1, 0), 7)
        for i in range(4):
            x = 2.905 - i * .075; pad(T[i], rr(.056, .034, .005, 1, (x, .905)), soft1(.005, .002), mp); cap("Trim", rr(.022, .060, 0, 0, (x, .822)), .0015, mp)
            rbox("Chrome", (.016, .034, .052), tuple(mp(x, .820, .020)), Matrix.Rotation(.35, 3, "X"), 0, 1, ("-y",))
        pad("Silver", rect(1.79, 1.95, .80, .965, .030, 3), soft1(.010, .004), mp); pad("Chrome", circ(.012, 8, (1.815, .885)), soft1(.018, .004), mp)
        pad("Silver", rect(2.83, 2.94, 1.02, 1.32, .006, 1), soft1(.004, .002), mp)
        for i in range(5): cap("Trim", rect(2.845, 2.925, 1.05 + i * .052, 1.072 + i * .052, 0, 0), .0046, mp)
        # panel lights and the grab bar on the chest
        tube("Chrome", [(1.82, 1.175, 2.395), (2.36, 1.175, 2.395)], .015, 8)
        for x in (1.80, 2.38): rbox("Chrome", (.040, .075, .045), (x, 1.15, 2.395), None, 0, 1, ("-y",))
        lamp_pod(plane((2.09, 1.065, 2.53), (1, 0, 0), (0, -.30, .42), (0, .42, .30)), (0, 0), .20, .075, "LightWhite", 7, 1, style="flute", depth=.04)
        if not left:  # wheel chocks on the running board
            for x in (2.10, 2.42): pad("Fixed_TagYellow", rounded([(x, .658), (x + .25, .658), (x + .07, .80)], .012, 2), [(.006, 1.12), (0, 1.126), (0, 1.234), (.006, 1.24)], side_at(0), True)
    both(half)
    # crosslay hose running right through, chest beside it, deck gun on top
    T = plane((0, 1.12, 0), (0, 1, 0), (0, 0, 1), (1, 0, 0)); cols = (("Fixed_Hose", 2.885), ("Fixed_Hose", 2.765), ("Fixed_HoseRed", 2.640), ("Fixed_Hose", 2.520))
    rail("Silver", plane((0, 0, 0), (0, 1, 0), (0, 0, 1), (1, 0, 0)), [-1.14, 1.14], [(2.455, 2.185), (3.03, 2.185), (3.03, 2.205), (2.455, 2.205)])
    for s in (-1, 1): rail("Silver", plane((0, 0, 0), (1, 0, 0), (0, 0, 1), (0, s, 0)), [2.455, 3.03], [(1.10, 2.165), (1.142, 2.165), (1.150, 2.173), (1.150, 2.214), (1.142, 2.222), (1.10, 2.222)], True)
    for i, (part, x) in enumerate(cols): hose(part, T, x - .054, x + .054, 2.206, (8, 7, 8, 6)[i], .052, 0, 11 + i, 2.24, caps=False)
    for x in (2.955, 2.70, 2.458): span("Plate" if x != 2.70 else "Silver", (x, x + .010), (-1.06, 1.06), (2.2, 2.70), 0)
    pad("Plate", rounded([(-1.13, 2.185), (1.13, 2.185), (1.13, 2.42), (.93, 2.70), (-.93, 2.70), (-1.13, 2.42)], .02, 3), [(.006, 1.70), (0, 1.708), (0, 2.440), (.006, 2.448)], plane((0, 0, 0), (0, 1, 0), (0, 0, 1), (1, 0, 0)), True)
    g = V((2.08, 0, 2.70)); lathe("Silver", [(.12, 0), (.12, .015), (.06, .03), (.055, .09), (.072, .10), (.072, .13), (.05, .14)], g, (0, 0, 1), 10)
    tube("Paint", [g + V((0, 0, .12)), g + V((0, 0, .22)), g + V((-.10, 0, .26)), g + V((-.06, 0, .33)), g + V((.10, 0, .345))], .048, 8, .06, False, 2)
    lathe("Chrome", [(.052, 0), (.052, .03), (.034, .05), (.034, .20), (.052, .24), (.052, .30), (.030, .28)], g + V((.08, 0, .343)), (1, 0, .08), 10)
    sweep("Trim", circ(.075, 12, (-.10, 2.98)), [(0, -.008), (0, .008), (.014, 0), (0, -.008)], plane((1.94, 0, 0), (0, 1, 0), (0, 0, 1), (-1, 0, 0)))


# ---------------------------------------------------------------- ladders, rear, hose bed
def build_rear():
    with xf(MIRROR, "R"):  # passenger side rack
        for y, x0, x1, lo, hi, n in ((1.150, -2.16, 1.50, 1.80, 2.30, 13), (1.060, -1.95, 1.30, 1.83, 2.27, 0)):
            for z in (lo, hi): span("Silver", (x0, x1), (y - .019, y + .019), (z - .037, z + .037), .010, 1)
            for i in range(n): x = x0 + (x1 - x0) * (i + .6) / (n + .2); tube("Silver", [(x, y, lo + .03), (x, y, hi - .03)], .0155, 6, caps=False)
        for x in (-1.30, 1.00):
            rbox("Silver", (.05, .035, .78), (x, 1.195, 2.04), None, .008); rbox("Silver", (.05, .30, .035), (x, 1.05, 1.765), None, 0); rbox("Silver", (.05, .30, .035), (x, 1.05, 2.365), None, 0); rbox("Trim", (.066, .022, .10), (x, 1.215, 2.05), None, .006, 1, ("-y",))
        # strapped canvas cover over the ladder ends: pinched at the straps, full between them, soft ends
        ring = [(math.copysign(abs(math.cos(a)) ** .62, math.cos(a)) * .088, math.copysign(abs(math.sin(a)) ** .62, math.sin(a)) * .158) for a in (2 * pi * (i + .5) / 16 for i in range(16))]
        def loft(part, rows, ends=True):
            vs = [(-2.222 + x * k, 1.105 + y * k ** .6, z) for z, k in rows for x, y in ring]; n = 16; m = len(rows)
            add(part, vs, [(j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i) for j in range(m - 1) for i in range(n)] + ([tuple(range(n))[::-1], tuple(range((m - 1) * n, m * n))] if ends else []))
        half_rows = [(.0, 1.06), (.12, 1.03), (.19, .955), (.23, .935), (.27, .955), (.33, 1.0), (.372, .90), (.395, .70), (.402, .45)]
        loft("Fixed_Canvas", [(2.03 - d, k) for d, k in half_rows[::-1]] + [(2.03 + d, k) for d, k in half_rows[1:]])
        for z in (1.80, 2.26):
            loft("Trim", [(z - .027, .95), (z - .024, 1.00), (z + .024, 1.00), (z + .027, .95)], False); rbox("Trim", (.18, .014, .046), (-2.06, 1.185, z), None, 0)
            rbox("Chrome", (.010, .046, .062), (-2.310, 1.105, z), None, .003)
        # hard suction hose
        r, x0, x1, c = .076, -1.72, 1.36, (1.035, 2.80); n = 11; pr = []
        for i in range(n): a = (x1 - x0) * i / n; d = (x1 - x0) / n; pr += [(r - .008, a), (r, a + d * .5)]
        pr.append((r - .007, x1 - x0)); lathe("Trim", pr, (x0, *c), (1, 0, 0), 8)
        for x, s in ((x0, -1), (x1, 1)): lathe("Chrome", [(r * .95, -.02), (r * 1.14, -.01), (r * 1.14, .05), (r * 1.26, .055), (r * 1.26, .105), (r * .92, .11), (r * .86, .06)], (x, *c), (s, 0, 0), 11); lathe("Grille", [(r * .9, .06), (0, .06)], (x, *c), (s, 0, 0), 12)
        for x in (-1.35, -.45, .45, 1.15): rbox("Paint", (.05, .20, .03), (x, .99, 2.705), None, 0, 1, ("-y",)); rail("Chrome", plane((x, 1.035, 2.80), (1, 0, 0), (0, 0, 1), (0, 1, 0)), [-.018, .018], [(.084, -.085), (.084, .03), (.06, .07), (.02, .084), (-.10, .084)])
    def half():
        left = SIDE[-1] == "L"; mp = rear_at(-2.05); y, z = 1.03, 1.13; s = SIDE[-1]
        # stacked tail lamps
        o = rr(.205, .70, .035, 3, (y, z)); sweep("Chrome", o, [(-.004, -.01), (-.003, .026), (.008, .035), (.019, .022)], mp)
        cells = [(y, z + (1.5 - i) * .1635) for i in range(4)]; hs = [rr(.155, .145, .022, 2, c) for c in cells]; dom = inset(ccw(o), .019)
        panel(mp, [(dom, True)] + [(h, True) for h in hs], lambda u, v: None if not inside((u, v), dom) or any(inside((u, v), h) for h in hs) else ("Chrome", .022, None))
        for c, h, part in zip(cells, hs, ("Brake" + s, "TailLens", "Fixed_Amber", "ReverseLight")):
            sweep("LampHousing", h, [(0, .022), (.010, .006)], mp)
            if part.startswith("Brake"): leds(part, mp, c, .139, .129, 4, 4, .010)
            else: flutes(part, mp, c, .139, .129, 6, .006, .011, part == "ReverseLight")
        # warning lights and work lamps up top
        rbox("Trim", (.12, .17, .13), (-2.00, 1.0, 2.83), None, .014); lamp_pod(rear_at(-2.06), (1.0, 2.83), .185, .145, "LightRed_Rear" if left else "LightBlue_Rear", 4, 3)
        lamp_pod(side_at(1.205 if left else 1.085), (-1.99, 2.60 if left else 2.83), .11, .10, "LightRed_Side", 3, 2)
        q = V((-1.97, .90, 3.06)); tube("Chrome", [q, q + V((0, 0, .07))], .014, 6, caps=False); d = V((-1, .10, -.30)).normalized(); e = q + V((.02, 0, .130))
        lathe("Chrome", [(0, -.070), (.050, -.055), (.078, .002), (.078, .016), (.068, .014)], e, d, 12); lathe("Silver", [(.070, .006), (0, -.022)], e, d, 12); lathe("LampGlass", [(.069, .012), (0, .024)], e, d, 12)
        lathe("LightWhite", [(.016, -.02), (.014, .006), (0, .010)], e, d, 8)
        # grab rails and a step light
        grab((-2.06, .845, .86), (-2.06, .845, 1.80 if left else 1.56), (-.075, 0, 0)); pad("LightWhite", rr(.07, .035, .012, 2, (.64, .80)), soft1(.014, .005), rear_at(-1.88))
        if left: pad("Plate", rect(INR + .035, 1.19, 1.60, 2.40, .01, 1), [(0, .0), (.002, .005)], mp)
        if left: span("Paint", (-2.052, -1.95), (INR, 1.20), (2.40, 3.0), .004, 1, ("+x",))
        # rear outlets
        c = (.655, 1.36) if left else (.655, 1.20); flange(rear_at(-1.88), c, .072, .012, "Silver", 12, 0); cap_fitting(rear_at(-1.88)(*c, .01), (-1, 0, -.45), .046, .140, "Chrome", 16, 5)
    both(half)
    grab((-1.90, -.70, BED - .07), (-1.90, .70, BED - .07), (-.085, 0, 0))
    # folded hose
    T = plane((-1.70, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 1, 0)); y = -.770; k = 0; t = .058
    while y < -.02: hose("Fixed_Hose", T, y, y + .141, BED + .003, 12 + (k * 5) % 3 - k // 2, t, 3.15, 40 + k, caps=y < -.75); y += .150; k += 1
    y = .33
    while y < .62: hose("Fixed_HoseGrey" if k % 2 else "Fixed_HoseRed", T, y, y + .195, BED + .003, 8 + (k * 3) % 4, t, 3.15, 60 + k, caps=False); y += .205; k += 1


# ---------------------------------------------------------------- roof lightbar, interior
def build_lightbar():
    x, z = 5.70, RFR + .018 + LIFT; E = plane((x, 0, z), (1, 0, 0), (0, 0, 1), (0, 1, 0)); L = 1.03; n = 5; w = 2 * L / n
    pad("SilverDark", rounded([(-.15, .030), (.15, .030), (.158, .040), (.155, .056), (-.155, .056), (-.158, .040)], .004, 1), [(.004, -L), (0, -L + .005), (0, L - .005), (.004, L)], E, True)
    for y in (-.72, .72): rbox("Trim", (.20, .07, .06), (x, y, z + .008), None, .014)
    sec = [(-.152, .056), (.152, .056), (.145, .110), (.130, .136), (.098, .150), (-.098, .150), (-.130, .136), (-.145, .110)]
    for i in range(n): a = -L + i * w; pad("BarGlass", sec, [(.012, a + .002), (0, a + .014), (0, a + w - .014), (.012, a + w - .002)], E, True)
    def half():
        names = ("LightWhite", "LightBlue_BarInner", "LightRed_BarInner", "LightBlue_BarOuter", "LightRed_BarOuter")
        for i, nm in enumerate(names):
            y = (.096, .316, .508, .728, .920)[i]
            for s in (1, -1):
                mp = plane((x + s * .080, y, z + .098), (0, 1, 0), (0, 0, 1), (s, 0, 0)); part = nm if s > 0 or i else "LightRed_BarInner"
                o = rr(.176, .070, 0, 0); sweep("Silver", o, [(0, .030), (.011, .004)], mp); sweep("Trim", o, [(0, -.034), (0, .030)], mp); flutes(part, mp, (0, 0), .154, .050, 3, .005, .016)
        span("Trim", (x - .045, x + .045), (.01, 1.0), (z + .056, z + .125), 0); mp = side_at(1.004); flutes("LightRed_BarOuter", mp, (x, z + .095), .14, .045, 4, 0, .012)
    both(half)


def seat(x, y, w=.50):
    rbox("Interior", (.46, w, .16), (x, y, 1.34), None, .045, 1, ("-z",)); rbox("Interior", (.13, w, .62), (x - .24, y, 1.68), Matrix.Rotation(-.14, 3, "Y"), .05, 1); rbox("Interior", (.09, .24, .17), (x - .31, y, 2.06), Matrix.Rotation(-.10, 3, "Y"), .035, 1)
    span("Interior", (x - .2, x + .2), (y - w * .4, y + w * .4), (1.05, 1.27), 0, 1, ("-z", "+z"))


def build_interior():
    H = lifted
    def liner():  # inside skin, faces inward so the cab is not see-through from the far side
        mp = plane((0, 1.205, 0), (1, 0, 0), (0, 0, 1), (0, -1, 0)); dom = [(3.09, 1.0), (5.90, 1.0), (5.80, 2.56), (4.62, 2.56), (4.46, 2.83), (3.09, 2.83)]
        ws = [rect(min(p[0] for p in w) - .01, max(p[0] for p in w) + .01, min(p[1] for p in w) - .01, max(p[1] for p in w) + .01, .04, 1) for w in WIN.values()]; q = plane((0, 1.205, 0), (1, 0, 0), (0, 0, 1), (0, -1, 0))
        f = lambda u, v, h=0.0: V((u, 1.205 - .03 * max(0, (v - BELT)), H(v))); f.flip = q.flip
        panel(f, [(dom, True)] + [(w, True) for w in ws], lambda u, v: None if not inside((u, v), dom) or any(inside((u, v), w) for w in ws) else ("Interior", 0, None))
    both(liner)
    add("Interior", [(3.09, -1.2, 1.0), (3.09, 1.2, 1.0), (3.09, 1.17, H(2.83)), (3.09, -1.17, H(2.83))], [(0, 1, 2, 3)])
    add("Interior", [(3.09, -1.2, 1.05), (5.95, -1.2, 1.05), (5.95, 1.2, 1.05), (3.09, 1.2, 1.05)], [(0, 1, 2, 3)])
    add("Interior", [(x, y, H(z)) for x, z in ((3.09, 2.83), (4.46, 2.83), (4.62, 2.56), (5.85, 2.56)) for y in (-1.17, 1.17)], [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(3)])
    D = plane((0, 0, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0)); pad("Interior", rounded([(5.62, 1.05), (6.08, 1.05), (6.08, 1.84), (5.86, 1.86), (5.70, 1.76), (5.66, 1.50)], .04, 2), [(.01, -1.06), (0, -1.05), (0, 1.05), (.01, 1.06)], D, True)
    pad("Trim", rounded([(5.60, 1.60), (5.74, 1.60), (5.84, 1.90), (5.74, 1.92)], .03, 2), [(.01, .30), (0, .31), (0, .93), (.01, .94)], D, True); pad("Fixed_Screen", rr(.26, .13, .01, 2), [(0, .004), (.002, .006)], plane((5.665, .62, 1.765), (0, 1, 0), (.14 / 3, 0, .15), (-1, 0, .32)))
    c = V((5.50, .62, 1.74)); d = V((-.62, 0, .78)); n = 16; ring = []
    with xf(axis(c, d)):
        for i in range(n): a = 2 * pi * i / n; ring.append((.225 * math.cos(a), .225 * math.sin(a), 0))
        sweep("Trim", [p[:2] for p in ring], [(0, 0), (.014, .015), (.028, 0), (.014, -.012), (0, 0)], top_at(0)); lathe("Trim", [(.06, -.05), (.06, 0), (.04, .012), (0, .014)], n=12)
        for a in (0, 2.09, 4.19): rbox("Trim", (.17, .034, .012), (.125 * math.cos(a), .125 * math.sin(a), -.004), Matrix.Rotation(a, 3, "Z"), 0)
    tube("Trim", [c, c - d * .35], .035, 8)
    span("Interior", (4.55, 5.6), (-.30, .30), (1.05, 1.62), .08, 1, ("-z",))
    for y in (-.74, .74): seat(4.98, y)
    rbox("Interior", (.46, 2.1, .16), (3.52, 0, 1.34), None, .045, 1, ("-z",)); rbox("Interior", (.13, 2.1, .70), (3.28, 0, 1.72), Matrix.Rotation(-.12, 3, "Y"), .05)


# ---------------------------------------------------------------- wheels
def build_wheels():
    R = .52; tread = [(R, -.102), (R, -.010), (R - .016, 0), (R, .010), (R, .102)]
    side = [(.288, .126), (.325, .146), (.445, .150), (.507, .122)]
    full = [(0, -.125), (.34, -.150)] + [(r, -h) for r, h in side[3:]] + tread + side[::-1]; plain = [(0, -.125), (.30, -.14), (.42, -.150), (.505, -.12), (R, -.10), (R, .10), (.505, .12)]
    def tire(name, off, prof, n):
        lathe(name, prof, (0, off, 0), (0, 1, 0), n); vs = PARTS[name][0]; k = len(prof); b = len(vs) - k * n
        for j, (r, h) in enumerate(prof):  # shoulder lugs
            if abs(r - .507) < 1e-4 and n == 40:
                for i in range(0, n, 2): q = vs[b + j * n + i]; s = (r - .020) / r; q.x *= s; q.z *= s
    def rim(end, off, disc, hub, hubr, n=28):
        Y = lambda r, h: (r, h + off); A = ((0, 0, 0), (0, 1, 0), n)
        lathe("WheelRim" + end, [Y(.293, .128), Y(.287, .142), Y(.275, .140), Y(.266, .110), Y(.252, disc + .004)], *A)
        prof = [(0, disc + .030), (.150, disc + .030), (.172, disc + .024), (.205, disc + .008), (.253, disc + .004)]; mp = plane((0, off, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0)); f = lambda u, v, h=0.0: mp(u, v, lerp(prof, math.hypot(u, v)) + h); f.flip = mp.flip
        holes = [circ(.0240, 6, (.213 * math.cos(2 * pi * i / 10), .213 * math.sin(2 * pi * i / 10))) for i in range(10)]; out, inn = circ(.252, n), circ(.160, 20)
        panel(f, [(out, True), (inn, True)] + [(h, True) for h in holes], lambda u, v: None if math.hypot(u, v) < .1585 or math.hypot(u, v) > .252 else ("Wheel" + end, 0, None) if any(inside((u, v), h) for h in holes) else ("WheelRim" + end, 0, None))
        lathe("WheelRim" + end, [Y(.161, disc + .0275), Y(.158, disc + .034), Y(.100, disc + .034)], *A[:2], 20)
        for i in range(10):
            a = 2 * pi * (i + .5) / 10; lathe("WheelHub" + end, [(.0165, 0), (.0145, .024), (0, .034)], (.132 * math.cos(a), off + disc + .034, .132 * math.sin(a)), (0, 1, 0), 5)
        lathe("WheelHub" + end, [Y(hubr + .010, disc + .034), Y(hubr, disc + .046), Y(hubr * .97, hub - .022), Y(hubr * .80, hub - .004), Y(hubr * .40, hub), Y(hubr * .34, hub - .006), Y(0, hub - .005)], (0, 0, 0), (0, 1, 0), 20)
    tire("Wheel", 0, full, 40); rim("", 0, .062, .170, .098)
    tire("WheelRear", .168, full[2:], 40); tire("WheelRear", -.168, plain, 16); rim("Rear", .168, -.055, .105, .088)


def place_wheels(obs):
    out = []
    for o in obs:
        if not o.name.startswith("Wheel"): out.append(o); continue
        x, y = (0, .885) if "Rear" in o.name else (WB, 1.085)
        o.location = (x, y, HUB); c = o.copy(); c.name = o.name + "_R"; c.rotation_euler = (0, 0, pi); c.location = (x, -y, HUB); bpy.context.scene.collection.objects.link(c); out += [o, c]
    bpy.context.view_layer.update(); return out


# ---------------------------------------------------------------- finish: normals, uvs, objects
def finish(name):
    sharp = 78 if "Hose" in name else 40
    vs, fs, cn = PARTS[name]; keep = [i for i, f in enumerate(fs) if sum(((vs[f[k]] - vs[f[0]]).cross(vs[f[k + 1]] - vs[f[0]]) for k in range(1, len(f) - 1)), V((0, 0, 0))).length > 1e-9]
    used = {v: i for i, v in enumerate(sorted({v for i in keep for v in fs[i]}))}; vs = [vs[v] for v in used]; cn = [cn[i] for i in keep]; fs = [tuple(used[v] for v in fs[i]) for i in keep]; me = bpy.data.meshes.new(name); me.from_pydata(vs, [], fs); me.update()
    fn = [p.normal.copy() for p in me.polygons]; fa = [p.area for p in me.polygons]; at = {}
    for i, f in enumerate(fs):
        for v in f: at.setdefault(v, []).append(i)
    c = math.cos(math.radians(sharp)); ln = []
    for i, f in enumerate(fs):
        for k, v in enumerate(f):
            if cn[i]: ln.append(cn[i][k]); continue
            s = V((0, 0, 0))
            for j in at[v]:
                if fn[j].dot(fn[i]) > c: s += fn[j] * fa[j]
            ln.append(s.normalized() if s.length > 1e-12 else fn[i])
    for p in me.polygons: p.use_smooth = True
    me.normals_split_custom_set(ln)
    uv = me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        a = max(range(3), key=lambda k: abs(p.normal[k])); u, w = ((1, 2), (0, 2), (0, 1))[a]
        for li in p.loop_indices: co = me.vertices[me.loops[li].vertex_index].co; uv.data[li].uv = (co[u], co[w])
    me.materials.append(material(name)); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    return ob


def plate_image():
    import numpy as np
    n = 256; yy, xx = np.mgrid[0:n, 0:n] / n; h = np.zeros((n, n))
    for cx, cy, s in ((.25, .25, 1), (.75, .75, 1), (.75, .25, -1), (.25, .75, -1)):
        for ox in (-1, 0, 1):
            for oy in (-1, 0, 1):
                dx, dy = xx - cx - ox, yy - cy - oy; a, b = (dx + s * dy) * .7071, (dy - s * dx) * .7071
                h = np.maximum(h, np.clip(1 - (a / .26) ** 2 - (b / .075) ** 2, 0, 1) ** .5)
    im = bpy.data.images.new("plate_preview", n, n); im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(np.stack([h, h, h, np.ones_like(h)], -1).astype(np.float32).ravel()); im.pack(); return im


def material(name):
    key = next((k for k in (name, name.replace("Rear", ""), name.split("_")[0]) if k in LOOK or k in FIXED), None)
    if key is None: key = "Decal" if name.startswith("Decal") else "Trim"
    m = bpy.data.materials.get(key)
    if m: return m
    col, met, rough, alpha, glow = LOOK[key] if key in LOOK else (*FIXED[key], 1, 0) if key in FIXED else ((1, 1, 1), 0, 1, 0, 0)
    m = bpy.data.materials.new(key); m.use_nodes = True; nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Metallic"].default_value = met; b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha; b.inputs["Emission Color"].default_value = (*col, 1); b.inputs["Emission Strength"].default_value = glow
    if key in ("Paint", "Livery_stripe"): b.inputs["Coat Weight"].default_value = .6; b.inputs["Coat Roughness"].default_value = .04
    if "--cull" in ARGS:  # hide backfaces like the game does, to catch flipped faces and see-through spots
        o = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"); ge, mx, tr = nt.nodes.new("ShaderNodeNewGeometry"), nt.nodes.new("ShaderNodeMixShader"), nt.nodes.new("ShaderNodeBsdfTransparent")
        nt.links.new(ge.outputs["Backfacing"], mx.inputs[0]); nt.links.new(b.outputs[0], mx.inputs[1]); nt.links.new(tr.outputs[0], mx.inputs[2]); nt.links.new(mx.outputs[0], o.inputs["Surface"])
    if key == "Plate":
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = plate_image(); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (14, 14, 14)
        uv = nt.nodes.new("ShaderNodeUVMap"); uv.uv_map = "UVMap"; bp = nt.nodes.new("ShaderNodeBump"); bp.inputs["Distance"].default_value = .004; bp.inputs["Strength"].default_value = .7
        nt.links.new(uv.outputs[0], mp.inputs[0]); nt.links.new(mp.outputs[0], t.inputs[0]); nt.links.new(t.outputs[0], bp.inputs["Height"]); nt.links.new(bp.outputs[0], b.inputs["Normal"])
    return m


# ---------------------------------------------------------------- preview
SHOTS = {  # eye, target, lens (or minus the ortho width)
    "side": ((2.2, 30, 1.6), (2.2, 0, 1.6), -10.0), "sideR": ((2.2, -30, 1.6), (2.2, 0, 1.6), -10.0),
    "front": ((19, 0, 1.75), (6, 0, 1.55), 100), "rear": ((-14, 0, 1.9), (-2, 0, 1.6), 95),
    "f34R": ((11.6, -5.6, 1.75), (4.0, -.15, 1.30), 34), "f34L": ((12.2, 5.6, 1.9), (3.8, 0, 1.35), 36),
    "r34R": ((-7.2, -5.2, 1.9), (.3, -.2, 1.45), 32), "r34L": ((-7.2, 5.2, 1.9), (.3, .2, 1.45), 32),
    "lamps": ((8.1, 2.0, 1.45), (6.25, .72, 1.22), 46), "nose": ((8.9, -1.5, 1.6), (6.2, -.1, 1.25), 40),
    "under": ((-3.6, 3.4, .12), (2.0, 0, .75), 22), "cowl": ((8.6, 1.5, 2.25), (6.2, .1, 1.62), 46),
    "pumpL": ((2.9, 4.4, 1.6), (2.36, 1.1, 1.62), 44), "pumpR": ((1.9, -4.4, 1.6), (2.36, -1.1, 1.62), 44),
    "dbg": ((1.9, -3.2, 1.45), (1.62, -1.2, 1.42), 120),
    "tail": ((-4.6, -1.9, 1.6), (-2.0, -.45, 1.45), 34), "tailL": ((-4.6, 2.0, 1.7), (-2.0, .5, 1.5), 34),
    "door": ((7.0, 4.0, 1.9), (5.2, 1.2, 1.75), 40), "wheel": ((5.6, 3.2, .8), (4.75, 1.2, .62), 60), "wheelR": ((.9, 3.4, .8), (0, 1.1, .62), 60),
    "bar": ((8.4, 1.6, 3.3), (5.7, .2, 2.7), 50), "top": ((-4.5, 3.5, 6.5), (1.8, 0, 2.2), 34),
}


def look_at(o, eye, tgt): o.location = eye; o.rotation_euler = (V(tgt) - V(eye)).to_track_quat("-Z", "Y").to_euler()


def stage(w, spp):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = spp; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 6; sc.cycles.transparent_max_bounces = 12
    try:
        pr = bpy.context.preferences.addons["cycles"].preferences
        for t in ("OPTIX", "CUDA", "HIP", "ONEAPI"):
            try: pr.compute_device_type = t
            except TypeError: continue
            pr.get_devices()
            if any(d.type == t for d in pr.devices):
                for d in pr.devices: d.use = d.type == t
                sc.cycles.device = "GPU"; break
    except Exception as e: print("CPU render", e)
    sc.render.resolution_x = w; sc.render.resolution_y = int(w * .62); sc.view_settings.view_transform = "AgX"
    try: sc.view_settings.look = "AgX - Medium High Contrast"
    except TypeError: pass
    wd = bpy.data.worlds.new("sky"); sc.world = wd; wd.use_nodes = True; nt = wd.node_tree; bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    tc, sx, cr = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeSeparateXYZ"), nt.nodes.new("ShaderNodeValToRGB")
    mr = nt.nodes.new("ShaderNodeMapRange"); mr.inputs[1].default_value = -1
    nt.links.new(tc.outputs["Generated"], sx.inputs[0]); nt.links.new(sx.outputs["Z"], mr.inputs[0]); nt.links.new(mr.outputs[0], cr.inputs[0]); nt.links.new(cr.outputs[0], bg.inputs[0])
    e = cr.color_ramp.elements; e[0].position = .49; e[0].color = (.10, .10, .10, 1); e[1].position = 1; e[1].color = (.42, .58, .85, 1)
    for p, c in ((.502, (.16, .15, .14, 1)), (.535, (.30, .30, .29, 1)), (.56, (.80, .86, .92, 1)), (.72, (.70, .80, .95, 1))): q = e.new(p); q.color = c
    bg.inputs[1].default_value = .85
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN")); sc.collection.objects.link(sun); sun.data.energy = 2.6; sun.data.angle = .06
    me = bpy.data.meshes.new("ground"); me.from_pydata([(-60, -60, 0), (60, -60, 0), (60, 60, 0), (-60, 60, 0)], [], [(0, 1, 2, 3)]); g = bpy.data.objects.new("ground", me); sc.collection.objects.link(g)
    gm = bpy.data.materials.new("ground"); gm.use_nodes = True; b = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.16, .16, .165, 1); b.inputs["Roughness"].default_value = .9; me.materials.append(gm)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam; return cam


def shoot(cam, names, out):
    sc = bpy.context.scene; sun = bpy.data.objects["sun"]
    for n in names:
        eye, tgt, lens = SHOTS[n]; look_at(cam, eye, tgt); d = V(eye) - V(tgt); d.z = 0; d.normalize()
        s = d + V((-d.y, d.x, 0)) * .8 + V((0, 0, 1.5)); sun.rotation_euler = s.to_track_quat("Z", "Y").to_euler()
        cam.data.type = "ORTHO" if lens < 0 else "PERSP"
        if lens < 0: cam.data.ortho_scale = -lens
        else: cam.data.lens = lens
        sc.render.filepath = os.path.join(out, n + ".png"); bpy.ops.render.render(write_still=True)


def check(obs):
    tot = 0; rows = []
    for o in obs:
        bm = bmesh.new(); bm.from_mesh(o.data); t = sum(len(f.verts) - 2 for f in bm.faces)
        bad = sum(1 for v in bm.verts if not v.link_faces); zero = sum(1 for f in bm.faces if f.calc_area() < 1e-9); bm.free()
        rows.append((t, o.name, bad, zero)); tot += t
    print("TRI " + "  ".join(f"{n} {t}" + (f" LOOSE{b}" if b else "") + (f" ZERO{z}" if z else "") + (" OVER" if t > 20000 else "") for t, n, b, z in sorted(rows, reverse=True)))
    cs = [o.matrix_world @ V(c) for o in obs for c in o.bound_box]
    print("TOTAL", tot, "BOUNDS", [round(min(c[i] for c in cs), 3) for i in range(3)], [round(max(c[i] for c in cs), 3) for i in range(3)])


def build_all():
    for n, f in list(globals().items()):
        if n.startswith("build_") and n != "build_all": f()


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    OUT = arg("--out", os.path.join(os.path.expanduser("~"), "guardian")); os.makedirs(OUT, exist_ok=True); random.seed(7)
    build_all(); obs = [finish(n) for n in sorted(PARTS)]
    if "place_wheels" in globals(): obs = place_wheels(obs)
    check(obs); cam = stage(arg("--w", 1100), arg("--spp", 40))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "keystone_guardian.blend"))
    shoot(cam, [x for x in arg("--shots", "").split(",") if x], OUT)
