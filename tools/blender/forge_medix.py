"""Forge Medix Type III: van-cab box ambulance, original design, built by script.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/forge_medix.py -- --out <folder> [--shots side,front,...] [--w 1100] [--spp 40] [--black] [--cull]

Metres. Origin on the ground under the REAR AXLE: front axle x 4.01, front is +x, driver's side +y, up +z.
Every part is one mesh named by role (docs/VEHICLE_MODELS.md). Extra roles here:
  Plate        diamond plate, box-mapped at 1 UV unit = 1 m
  Fixed_<Name> fixed colors, RGB in FIXED below
  WheelRear*   rear duals, left pair; Wheel* is the front wheel. Both have the outer face on +y and the hub at the origin.
LightBlue_* are the alternate flash (white on ambulances).

The cab is one B-spline sheet (CAGE, half a cab): hood, windshield, roof and side in one piece, trimmed by curves in
its own (u, v) space. Sizes come from a camera fit of refs/ambulance 2018_side_right_1 and 2019_front_1: with the
4.01 m wheelbase the box tops out near 2.70, the cab roof near 2.06 and the tires at .75 to .79.
The mesh kit, lamps, normals and render stage are copied from keystone_guardian.py.
"""
import bmesh
import bpy
import math
import os
import random
import sys
import numpy as np
from mathutils import Matrix, Vector
from mathutils.geometry import delaunay_2d_cdt, tessellate_polygon

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default):
    return type(default)(ARGS[ARGS.index(name) + 1]) if name in ARGS else default
V = Vector
pi = math.pi

FIXED = {  # linear RGB, metallic, roughness
    "Fixed_Pinstripe": ((.004, .004, .005), 0, .3), "Fixed_Ghost": ((.035, .035, .037), 0, .35), "Fixed_ChevronGrey": ((.30, .30, .30), .3, .35), "Fixed_AmberLens": ((.75, .22, .01), 0, .25), "Fixed_Frost": ((.50, .54, .56), 0, .5),
}
LOOK = {  # preview only: color, metallic, roughness, alpha, glow
    "Paint": ((.007, .0075, .009), 0, .18, 1, 0), "Livery_stripe": ((0, .122, .33), 0, .22, 1, 0), "Glass": ((.012, .016, .018), 0, .05, .62, 0),
    "Trim": ((.018, .018, .019), 0, .6, 1, 0), "Gloss": ((.008, .008, .009), 0, .2, 1, 0), "Chrome": ((.80, .80, .82), 1, .07, 1, 0),
    "Silver": ((.60, .61, .62), .85, .34, 1, 0), "SilverDark": ((.20, .20, .21), .7, .42, 1, 0), "Plate": ((.66, .67, .68), .95, .30, 1, 0),
    "Interior": ((.035, .035, .038), 0, .8, 1, 0), "Grille": ((.008, .008, .009), 0, .8, 1, 0), "LampHousing": ((.010, .010, .011), 0, .45, 1, 0),
    "TailLens": ((.30, .004, .006), 0, .18, 1, 0), "Reflector": ((.50, .012, .014), .1, .25, 1, 0), "MirrorGlass": ((.55, .60, .65), 1, .03, 1, 0),
    "HeadLight": ((.92, .92, .88), 0, .2, 1, .12), "SignalFL": ((.85, .28, .01), 0, .25, 1, .25), "BrakeL": ((.62, .008, .01), 0, .2, 1, .25),
    "ReverseLight": ((.85, .86, .88), 0, .2, 1, 0), "LightWhite": ((.95, .95, .95), 0, .2, 1, .3), "LightAmber": ((.95, .35, .01), 0, .25, 1, .4),
    "LampGlass": ((.9, .92, .95), 0, .03, .13, 0), "BarGlass": ((.9, .92, .95), 0, .04, .16, 0),
    "LightRed": ((.72, .006, .008), 0, .2, 1, .22), "LightBlue": ((.88, .90, .95), 0, .2, 1, .25),
    "Wheel": ((.016, .016, .017), 0, .82, 1, 0), "WheelRim": ((.74, .74, .76), 1, .14, 1, 0), "WheelHub": ((.80, .80, .82), 1, .08, 1, 0),
}
if "--black" in ARGS: LOOK["Paint"] = LOOK["Livery_stripe"] = ((.004, .004, .004), 0, .06, 1, 0); FIXED["Fixed_Pinstripe"] = ((.004, .004, .004), 0, .06)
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
    sweep("Silver", rect(x0, x1, z0, z1, r, 2), [(-.024, 0), (-.022, .011), (-.002, .013), (.003, .009), (.003, -.036)], mp)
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


def grab(p0, p1, out, r=.016, part="Chrome", n=7):
    """Straight grab rail on two stanchions."""
    p0, p1, o = V(p0), V(p1), V(out); d = (p1 - p0).normalized(); tube(part, [p0 + o, p1 + o], r, n)
    for p, s in ((p0, 1), (p1, -1)):
        q = p + d * s * .035; lathe(part, [(r * 2.1, 0), (r * 1.15, .016), (r * 1.1, o.length)], q, o, 6)
        lathe(part, [(r * 1.1, -.036), (r * 1.65, -.022), (r * 1.65, .022), (r * 1.1, .036)], q + o, d, 6)


# ---------------------------------------------------------------- cab surface
WB, HUB, RT = 4.01, .38, .38                                          # front axle x, hub height, tire radius
BELT, SILL = 1.37, .42
CABX, BOXF, BOXR, BOXW = 2.585, 2.54, -1.80, 1.205                    # back of the cab, box front, box rear, box half width
BOXZ, BOXT, RAILZ = .42, 2.72, .33                                    # box skin bottom, roof, bottom of the rub rail
ARCH_Z, ARCH_F, ARCH_B = .435, .475, .455                             # arch center height, front and rear arch radius

# Control cage, front to back. Each row runs from the middle of the hood or roof, over the crown, down the side to the sill.
CAGE = [
    [(4.705, 0, 1.222), (4.700, .30, 1.222), (4.692, .60, 1.218), (4.690, .722, 1.216), (4.680, .742, 1.112), (4.620, .94, 1.106), (4.478, 1.040, 1.104), (4.462, 1.040, 1.00), (4.472, 1.036, .88), (4.520, 1.012, .765), (4.590, .95, .70)],
    [(4.714, 0, 1.264), (4.709, .30, 1.264), (4.700, .60, 1.260), (4.694, .735, 1.252), (4.680, .768, 1.165), (4.620, .94, 1.152), (4.465, 1.036, 1.142), (4.428, 1.044, 1.04), (4.428, 1.041, .90), (4.450, 1.022, .75), (4.480, .98, .64)],
    [(4.645, 0, 1.292), (4.640, .30, 1.292), (4.630, .60, 1.288), (4.616, .738, 1.274), (4.590, .800, 1.212), (4.540, .93, 1.196), (4.430, 1.018, 1.170), (4.370, 1.044, 1.06), (4.355, 1.045, .90), (4.355, 1.025, .71), (4.355, .985, .57)],
    [(4.420, 0, 1.325), (4.416, .30, 1.324), (4.405, .60, 1.318), (4.380, .752, 1.302), (4.355, .815, 1.246), (4.310, .935, 1.224), (4.260, 1.013, 1.193), (4.210, 1.042, 1.08), (4.200, 1.045, .90), (4.200, 1.025, .68), (4.200, .985, .50)],
    [(4.220, 0, 1.352), (4.213, .30, 1.351), (4.190, .60, 1.344), (4.145, .775, 1.326), (4.115, .845, 1.281), (4.080, .945, 1.256), (4.045, 1.010, 1.218), (4.010, 1.037, 1.10), (4.000, 1.040, .90), (4.000, 1.020, .66), (4.000, .985, .46)],
    [(4.110, 0, 1.366), (4.095, .30, 1.365), (4.055, .60, 1.358), (3.975, .795, 1.342), (3.925, .878, 1.316), (3.870, .955, 1.290), (3.830, 1.005, 1.246), (3.800, 1.029, 1.12), (3.800, 1.032, .90), (3.800, 1.015, .66), (3.800, .985, .44)],
    [(4.020, 0, 1.392), (4.005, .30, 1.392), (3.950, .58, 1.390), (3.830, .800, 1.386), (3.750, .900, 1.380), (3.680, .965, 1.355), (3.640, 1.003, 1.280), (3.620, 1.023, 1.13), (3.620, 1.025, .90), (3.620, 1.012, .66), (3.620, .985, .43)],
    [(3.660, 0, 1.710), (3.645, .28, 1.710), (3.600, .54, 1.708), (3.500, .755, 1.704), (3.440, .850, 1.690), (3.400, .932, 1.580), (3.420, .997, 1.360), (3.420, 1.018, 1.15), (3.420, 1.020, .90), (3.420, 1.010, .66), (3.420, .985, .43)],
    [(3.300, 0, 2.010), (3.290, .26, 2.008), (3.260, .50, 2.000), (3.195, .705, 1.978), (3.165, .795, 1.920), (3.170, .902, 1.660), (3.190, .990, 1.375), (3.200, 1.015, 1.15), (3.200, 1.018, .90), (3.200, 1.010, .66), (3.200, .985, .43)],
    [(3.130, 0, 2.070), (3.120, .26, 2.068), (3.100, .50, 2.058), (3.060, .720, 2.028), (3.040, .812, 1.940), (3.030, .904, 1.670), (3.030, .988, 1.380), (3.030, 1.015, 1.15), (3.030, 1.018, .90), (3.030, 1.010, .66), (3.030, .985, .43)],
    [(2.860, 0, 2.092), (2.860, .26, 2.090), (2.860, .50, 2.078), (2.860, .725, 2.042), (2.860, .818, 1.950), (2.860, .904, 1.670), (2.860, .988, 1.380), (2.860, 1.015, 1.15), (2.860, 1.018, .90), (2.860, 1.010, .66), (2.860, .985, .43)],
    [(CABX, 0, 2.092), (CABX, .26, 2.090), (CABX, .50, 2.078), (CABX, .725, 2.042), (CABX, .818, 1.950), (CABX, .904, 1.670), (CABX, .988, 1.380), (CABX, 1.015, 1.15), (CABX, 1.018, .90), (CABX, 1.010, .66), (CABX, .985, .43)],
]
P0 = np.array(CAGE, float)                                            # [row v][column u]


def lerp(t, x):
    for (a, p), (b, q) in zip(t, t[1:]):
        if x <= b: return p + (q - p) * (x - a) / (b - a)
    return t[-1][1]


class Knots:
    def __init__(s, n): s.n = n; s.t = [0.0] * 4 + [i / (n - 3) for i in range(1, n - 3)] + [1.0] * 4
    def at(s, i):  # where control row i pulls hardest; fractions in between
        g = [(s.t[k + 1] + s.t[k + 2] + s.t[k + 3]) / 3 for k in range(s.n)]; k = min(int(i), s.n - 2); return g[k] + (g[k + 1] - g[k]) * (i - k)
    def basis(s, x):
        x = min(max(x, 0.0), 1.0); t, k = s.t, 3
        while k < s.n - 1 and x >= t[k + 1]: k += 1
        N, D = [1.0], None; left, right = [0] * 4, [0] * 4
        for j in range(1, 4):
            left[j], right[j] = x - t[k + 1 - j], t[k + j] - x; sv, out = 0.0, []
            if j == 3: N2 = N[:]
            for r in range(j): q = N[r] / (right[r + 1] + left[j - r]); out.append(sv + right[r + 1] * q); sv = left[j - r] * q
            N = out + [sv]
        D = [0.0] * 4
        for r in range(3): d = 3 * N2[r] / (t[k + r + 1] - t[k + r - 2]); D[r] -= d; D[r + 1] += d
        return k - 3, np.array(N), np.array(D)


KU, KV = Knots(P0.shape[1]), Knots(P0.shape[0])
_S = {}
def surf(u, v):
    """Point and outward unit normal."""
    k = (round(u, 6), round(v, 6))
    if k not in _S:
        i, a, da = KU.basis(u); j, b, db = KV.basis(v); g = P0[j:j + 4, i:i + 4]
        p = b @ np.tensordot(g, a, (1, 0)); su = b @ np.tensordot(g, da, (1, 0)); sv = db @ np.tensordot(g, a, (1, 0)); _S[k] = V(p), V(np.cross(su, sv)).normalized()
    return _S[k]
def cab(u, v, h=0.0): p, n = surf(u, v); return p + n * h if h else p.copy()
def cab_n(u, v): return surf(u, v)[1]
cab.flip = False
GRID = [(u / 120, v / 160) for u in range(121) for v in range(161)]
GP = np.array([surf(*g)[0] for g in GRID])


def find(target, ax, ok):
    """(u, v) of the sheet point whose coordinates ax match the target; ok picks the part of the sheet."""
    if (ax, ok) not in _S: _S[ax, ok] = np.array([ok(p) for p in GP])
    d = ((GP[:, list(ax)] - np.array(target)) ** 2).sum(1); d = np.where(_S[ax, ok], d, 9); u, v = GRID[int(d.argmin())]
    for _ in range(12):
        f = lambda a, b: np.array([surf(min(max(a, 0), 1), min(max(b, 0), 1))[0][k] for k in ax]); r = f(u, v) - target; e = 1e-5; su, sv = (-e if u > .5 else e), (-e if v > .5 else e)
        J = np.stack([(f(u + su, v) - f(u, v)) / su, (f(u, v + sv) - f(u, v)) / sv], 1); s = np.linalg.lstsq(J, -r, rcond=None)[0]; s *= min(1, .05 / (np.abs(s).max() + 1e-12)); u, v = min(max(u + s[0], 0), 1), min(max(v + s[1], 0), 1)
        if np.abs(r).max() < 1e-5: break
    return u, v
on_side = lambda p: p[1] > .79 and (p[2] < 1.9 or p[1] > .80)
on_hood = lambda p: p[0] > 3.6 and p[2] > 1.14 and p[1] < 1.0
def side(x, z): return find((x, z), (0, 2), on_side)
def hood(x, y): return find((x, y), (0, 1), on_hood)
def dense(poly, d, closed=True):
    """Split long edges so a straight line in metres stays straight on the sheet."""
    out = []
    for i in range(len(poly) if closed else len(poly) - 1):
        a, b = V(poly[i]), V(poly[(i + 1) % len(poly)]); n = max(1, round((b - a).length / d)); out += [tuple(a.lerp(b, k / n)) for k in range(n)]
    return out if closed else out + [tuple(poly[-1])]


def seam(mp, pts, w=.020, h=.0045, part="Trim", closed=False):
    """Black gap line: a strip with sloped sides standing just off the paint."""
    P = [mp(*p) for p in pts]; n = len(P); N = [(mp(*p, .01) - mp(*p)).normalized() for p in pts]; vs, fs = [], []
    for i in range(n):
        a, b = (P[i - 1] if i or closed else None), (P[(i + 1) % n] if i < n - 1 or closed else None)
        t1 = (P[i] - a).normalized() if a else (b - P[i]).normalized(); t2 = (b - P[i]).normalized() if b else t1
        t = (t1 + t2).normalized(); s = N[i].cross(t).normalized() / max(t.dot(t2), .5)
        vs += [P[i] + s * (w / 2 + .003) - N[i] * .004, P[i] + s * w / 2 + N[i] * h, P[i] - s * w / 2 + N[i] * h, P[i] - s * (w / 2 + .003) - N[i] * .004]
    for i in range(n if closed else n - 1):
        k = (i + 1) % n; fs += [(4 * i + j + 1, 4 * i + j, 4 * k + j, 4 * k + j + 1) for j in range(3)]
    add(part, vs, fs)


def arch(cx, r, n=20, z0=SILL, cz=ARCH_Z):
    """Wheel opening, from the front foot over the top to the rear foot."""
    return [(cx + r, z0)] + [(cx + r * math.cos(pi * i / n), cz + r * math.sin(pi * i / n)) for i in range(n + 1)] + [(cx - r, z0)]


def well(cx, r, y0, depth, z0):
    A = arch(cx, r + .004, 14, z0); n = len(A); vs = [(x, y0, z) for x, z in A] + [(x, y0 - depth, z) for x, z in A]
    add("Trim", vs, [(n + i, n + i + 1, i + 1, i) for i in range(n - 1)] + [tuple(reversed([n + i for i in t])) for t in captris(A)])


# livery on the cab: band along the doors that ends in a forward slash on the fender, thin dark line over and under it
BAND = (.90, 1.17)
PIN = [(.655, .685), (.800, .850)]                                     # the two thin black lines low on the sides, cab and box
def slash(z): return 4.17 + (z - 1.0) * .42
def cab_band(z0, z1, cut=0.0): return [(CABX, z0), (slash(z0) - cut, z0), (slash(z1) - cut, z1), (CABX, z1)]
WIN = rounded([(3.535, 1.405), (3.262, 1.840), (3.170, 1.882), (2.765, 1.890), (2.715, 1.405)], [.045, .10, .05, .06, .05], 4)
DOOR_PTS = [(3.660, 1.300), (3.660, .78), (3.575, .455), (2.655, .455), None, None, (3.602, 1.400)]      # the two top corners ride on the roof rail, filled in by build_cab


def build_cab():
    U, W = KU.at, KV.at
    u_ws, v0, v1 = U(3.36), W(6.12), W(8.02); glass = rounded([(0, v0), (u_ws, v0), (u_ws, v1), (0, v1)], [0, .030, .030, 0], 5)
    black = rounded([(0, W(5.30)), (U(3.80), W(5.50)), (U(3.56), W(8.22)), (0, W(8.22))], [0, .035, .035, 0], 4)
    DOOR = DOOR_PTS[:]; rail_u = U(4.16); DOOR[4:6] = [tuple(cab(rail_u, v)[k] for k in (0, 2)) for v in (W(10.72), W(8.75))]; DOOR = rounded(DOOR, [.05, .25, .05, .05, .05, .05, .05], 3)
    win = [side(*p) for p in dense(WIN, .16)]; ring = [side(*p) for p in dense([tuple(p) for p in inset(ccw(WIN), -.022)], .16)]
    us = [0, .6, 1.2, 1.8, 2.3, 2.7, 3.0, 3.3, 3.6, 3.9, 4.4, 4.9, 5.3, 5.7, 6.1, 6.6, 7.2, 8, 9, 10]; vs = [0, .35, .7, 1.05, 1.45, 1.9, 2.5, 3.2, 4, 4.7, 5.2, 5.7, 6.2, 6.8, 7.4, 7.9, 8.3, 8.8, 9.4, 10.2, 11]
    st = [[side(*p) for p in dense([(CABX - .02, z0), (3.80, z0), (3.80, z1), (CABX - .02, z1)], .12)] for z0, z1 in PIN]
    box = [(0, 0), (1, 0), (1, 1), (0, 1)]; hole = [side(x, z) for x, z in arch(WB, ARCH_F, 22, .435)[1:-1]]; hole = [(1.05, hole[0][1])] + hole + [(1.05, hole[-1][1])]
    L = [(box, True), (glass, True), (black, True), (win, True), (ring, True), (hole, True)] + [(s, True) for s in st]
    L += [([(U(u), 0), (U(u), 1)], False) for u in us[1:-1]] + [([(0, W(v)), (1, W(v))], False) for v in vs[1:-1]]
    def classify(u, v):
        c = (u, v)
        if not 0 < u < 1 or not 0 < v < 1 or inside(c, hole): return None
        if inside(c, glass): return ("Glass", -.006, "Gloss")
        if inside(c, black): return ("Gloss", 0, None)
        if inside(c, win): return ("Glass", -.010, "Trim")
        if inside(c, ring): return ("Trim", 0, None)
        return ("Fixed_Pinstripe" if any(inside(c, s) for s in st) else "Livery_stripe", 0, None)
    def half():
        panel(cab, L, classify, cab_n)
        seam(cab, [side(*p) for p in dense(DOOR, .085)], closed=True)
        def past(u, v, h=0.0):  # carries on below the nose edge, so the hood gap runs into the lamp's top seam
            return cab(u, v, h) if v >= 0 else cab(u, 0, h) + (cab(u, 0) - cab(u, .01)).normalized() * -v
        path = [(k / 18, min(k / 18 * 3, 1)) for k in range(19)]; seam(past, [(U(4.02), -.006), (U(4.02), 0)] + [(U(4.02 - .18 * s + .20 * math.sin(s * pi) ** 2), W(5.5 * s)) for s, e in path[1:]], w=.019)      # hood gap
        # turned-in edge along the nose and the sill
        e = [(U(i / 3), 0) for i in range(31)]; vs_ = [q for p in e for q in (cab(*p), cab(*p) - cab_n(*p) * .004 - V((.0, 0, .0)) + V((-.035, 0, 0)))]
        add("Livery_stripe", vs_, [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(len(e) - 1)])
        well(WB, ARCH_F, .99, .52, .38)
        lip = arch(WB, ARCH_F, 22, .435)[1:-1]; S = [side(*p) for p in lip]; q = [cab(*p) for p in S]
        add("Livery_stripe", [w for p in q for w in (p, p + V((0, -.05, 0)))], [(2 * i + 1, 2 * i, 2 * i + 2, 2 * i + 3) for i in range(len(q) - 1)])
    both(half)


# ---------------------------------------------------------------- headlights
def bez(P, t): a = 1 - t; return P[0] * a ** 3 + P[1] * 3 * a * a * t + P[2] * 3 * a * t * t + P[3] * t ** 3
UA, UB, UC = KU.at(3.50), KU.at(6.05), KU.at(9.80)                    # where the sheet's nose edge passes the lamp: inner top, outer top, outer bottom
LS, LT = .400, .375                                                   # lamp width round the corner, height


def lamp(s, t, h=0.0):
    """Headlight cover: a patch that shares the sheet's nose edge on its top and outer side. s runs outward, t up, both about metric."""
    def at(a, b):
        top, out = cab(UA + (UB - UA) * a, 0), cab(UC + (UB - UC) * b, 0); p00, p01, p11, p10 = V((4.714, .732, .722)), cab(UA, 0), cab(UB, 0), cab(UC, 0)
        bot = bez((p00, V((4.695, .84, .715)), V((4.665, .93, .708)), p10), a); inn = p00.lerp(p01, b)
        p = bot * (1 - b) + top * b + inn * (1 - a) + out * a - (p00 * (1 - a) * (1 - b) + p01 * (1 - a) * b + p11 * a * b + p10 * a * (1 - b))
        k = 16 * a * (1 - a) * b * (1 - b); return p + V((.016, .010, 0)) * max(k, 0) ** .8
    a, b = s / LS, t / LT; key = ("lamp", round(a, 5), round(b, 5))
    if key not in _S:
        e = .004; a1, a2, b1, b2 = a - e, a + e, b - e, b + e; _S[key] = at(a, b), (at(a2, b) - at(a1, b)).cross(at(a, b2) - at(a, b1)).normalized()
    p, n = _S[key]; return p + n * h
lamp.flip = False
def lamp_n(s, t): lamp(s, t); return _S["lamp", round(s / LS, 5), round(t / LT, 5)][1]


def fine(mp, part, poly, h, nrm=None, d=.045, hole=None):
    """Curved cap: follows the surface instead of spanning it flat."""
    xs, ys = [p[0] for p in poly], [p[1] for p in poly]; L = [(poly, True)] + ([(hole, True)] if hole else [])
    for a0, a1, f in ((min(xs), max(xs), 0), (min(ys), max(ys), 1)):
        n = max(1, round((a1 - a0) / d))
        for i in range(1, n): q = a0 + (a1 - a0) * i / n; L.append(([(q, min(ys)), (q, max(ys))] if not f else [(min(xs), q), (max(xs), q)], False))
    panel(mp, L, lambda u, v: (part, h, None) if inside((u, v), poly) and not (hole and inside((u, v), hole)) else None, nrm)


WEB = .013                                                            # how far the polished web sits behind the cover


class Cell:
    """One bowl of the headlight. (u, v) are lamp coordinates, h runs down from the web. The rim follows the curved web, the floor is flat,
    and depth has one direction for the whole cell, so rings never cross the way they do along the turning surface normals."""
    def __init__(s, x0, x1, y0, y1, depth=.046):
        s.box, s.c, s.depth = (x0, x1, y0, y1), ((x0 + x1) / 2, (y0 + y1) / 2), depth; u, v = s.c
        a, b, c, d = (lamp(*q, -WEB) for q in ((x0, v), (x1, v), (u, y0), (u, y1))); s.du, s.dv = (b - a) / (x1 - x0), (d - c) / (y1 - y0); s.n = s.du.cross(s.dv).normalized()
        s.o = sum((lamp(x0 + (x1 - x0) * i, y0 + (y1 - y0) * k, -WEB) for i in (.12, .5, .88) for k in (.12, .5, .88)), V((0, 0, 0))) / 9
        s.sx, s.sy = s.du.length, s.dv.length; f = s.at; s.map = lambda u, v, h=0.0: f(u, v, h); s.map.flip = False
        s.loop = dense(ccw(rect(x0, x1, y0, y1, .027, 5)), .070)
    def flat(s, u, v, h): return s.o + s.du * (u - s.c[0]) + s.dv * (v - s.c[1]) + s.n * h
    def at(s, u, v, h):
        k = min(max(-h / s.depth, 0), 1); k = k * k * (3 - 2 * k); p = lamp(u, v, -WEB); return p.lerp(s.flat(u, v, 0), k) + s.n * h
    def bowl(s):
        sweep("Chrome", s.loop, [(-.0025, -.001), (.0005, .0035), (.004, -.002)], s.map)
        sweep("Chrome", s.loop, [(.004, -.002), (.0075, -.022), (.0135, -.037), (.0215, -s.depth)], s.map); s.floor = inset(s.loop, .0215)


def numeric_n(mp, e=.0012):
    return lambda u, v: (mp(u + e, v) - mp(u - e, v)).cross(mp(u, v + e) - mp(u, v - e)).normalized()


def ribbed(part, mp, w, h, r, n, dome, amp, skirt):
    """Domed lens with n upright ribs that fade out before its edge, so the outline stays a clean loop. Local metres, centred."""
    o = ccw(rr(w, h, r, 4)); m = .0045; inn = inset(o, m)
    def top(u, v):
        d = min(w / 2 - abs(u), h / 2 - abs(v)); qx, qy = abs(u) - (w / 2 - r), abs(v) - (h / 2 - r)
        if qx > 0 and qy > 0: d = r - math.hypot(qx, qy)
        rib = abs(math.cos(pi * n * u / w)) if n % 2 else abs(math.sin(pi * n * u / w)); return dome * (1 - .5 * (2 * u / w) ** 4 - .5 * (2 * v / h) ** 2) - dome + amp * rib * min(max(d / m, 0), 1)
    f = lambda u, v, k=0.0: mp(u, v, top(u, v) + k); f.flip = mp.flip; L = [(o, True), (inn, True), ([(-w / 2 + m, 0), (w / 2 - m, 0)], False)]
    for k in range(1, 2 * n): x = -w / 2 + w * k / (2 * n); L.append(([(x, -h / 2 + m), (x, h / 2 - m)], False))
    panel(f, L, lambda u, v: (part, 0, None) if inside((u, v), o) else None, numeric_n(f)); sweep(part, o, [(0, -skirt), (0, 0)], f)


def build_headlights():
    def half():
        sg = "SignalFL" if SIDE[-1] == "L" else "SignalFR"; g = .007
        o = ccw(rounded([(.0045, g), (LS - g, g), (LS - g, LT - g), (.0045, LT - g)], [.008, .030, .030, .008], 4)); o = dense(o, .055)
        fine(lamp, "LampGlass", inset(o, .0045), 0, lamp_n, .055)
        sweep("Trim", o, [(-.0060, -.012), (-.0030, .001), (.0030, .001), (.0040, -.020)], lamp)      # gasket
        web = inset(o, .0035); m, x0, x1, x2, x3, b0, b1 = LT * .50, .025, .232, .252, .376, .028, LT - .030; w = .010
        low, high, turn, mark = (Cell(*q) for q in ((x0, x1, b0, m - w), (x0, x1, m + w, b1), (x2, x3, b0, m - w), (x2, x3, m + w, b1))); cells = (low, high, turn, mark)
        L = [(web, True)] + [(c.loop, True) for c in cells] + [([(x, 0), (x, LT)], False) for x in [.05 * k for k in range(1, 8)]] + [([(0, y), (LS, y)], False) for y in (.09, m, .28)]
        panel(lamp, L, lambda u, v: ("Silver", -WEB, None) if inside((u, v), web) and not any(inside((u, v), c.loop) for c in cells) else None, lamp_n)
        for c in cells: c.bowl()
        def skew(c):  # local metres that lean with the cell, so ribs and lens run parallel to its sides
            a, b = c.du.normalized(), c.dv.normalized(); q = c.flat(*c.c, 0); f = lambda u, v, h=0.0: q + a * u + b * v + c.n * h; f.flip = False; return f
        # flat floors; the low beam gets a fluted reflector pad on each side of its projector, clear of the ring and the walls
        for c in cells: cap("Chrome", c.floor, -c.depth, c.map)
        R, mid, f0 = .0435, low.c, skew(low)
        for x in (-.0655, .0655): f = (lambda x: lambda u, v, k=0.0: f0(u + x, v, k - low.depth + .0065))(x); f.flip = False; ribbed("Chrome", f, .024, .084, .0115, 3, .0015, .0035, .007)
        # low beam projector: polished ring, dark throat, domed lens
        q = low.flat(*mid, -low.depth)
        with xf(axis(q, low.n, low.dv)):
            lathe("Silver", [(R + .0070, .0015), (R + .0035, .0060), (R + .0005, .0200)], n=20)                        # plain collar, the flutes stop at it
            lathe("Chrome", [(R + .0005, .0200), (R - .0015, .0240), (R - .0040, .0240), (R - .0060, .0195)], n=20)
            lathe("LampHousing", [(R - .0060, .0195), (R - .0075, .0100), (R - .0100, .0090)], n=20)
            lathe("HeadLight", [(R - .0080, .0080), (R - .0088, .0150), (R - .0155, .0215), (R - .0280, .0257), (0, .0270)], n=20)
        # high beam, side marker, turn lamp
        for c, part, w_, h_, r_, n_ in ((high, "HeadLight", .140, .074, .030, 7), (mark, "HeadLight", .056, .078, .020, 5), (turn, sg, .056, .078, .020, 5)):
            f0 = skew(c); f = (lambda f0, d: lambda u, v, k=0.0: f0(u, v, k - d))(f0, c.depth - .021); f.flip = False
            ribbed(part, f, w_, h_, r_, n_, .006, .0042, .019)
            sweep("LampHousing", ccw(rr(w_ + .007, h_ + .007, r_ + .003, 4)), [(0, -.0195), (.001, -.0125), (.0035, -.0125)], f)
    both(half)


# ---------------------------------------------------------------- grille and bumper
def face(y, z, h=0.0): return V((4.742 - .055 * (y / .72) ** 2 - .050 * max(z - .72, 0) + h, y, z))
face.flip = False
BUMP = Outline(1.005, 4.838, .17, 5.5, 4.0, .05)
def bump(p, z, h=0.0):
    x, y, a, b = BUMP.at(p); h += .012 * max(0, 1 - ((z - .575) / .115) ** 2); return V((x + a * h, y + b * h, z))
bump.flip = True


def build_grille():
    o = dense(rounded([(-.7295, .722), (.7295, .722), (.7295, 1.246), (-.7295, 1.246)], [0, 0, .095, .095], 5), .20)
    sweep("Chrome", o, [(-.004, -.11), (-.002, .012), (.006, .026), (.020, .034), (.062, .036), (.074, .026), (.082, -.02)], face)
    q = inset(ccw(o), .080); fine(face, "Grille", q, -.020, None, .2)
    sweep("Chrome", inset(q, .010), [(0, -.02), (.004, .012), (.011, .012), (.015, -.02)], face)
    # original bar layout: five slim blades behind two uprights
    y1 = .626
    for i in range(5):
        z = .862 + i * .069; w = y1 - (.004 if i == 4 else 0)
        ys = [-w + 2 * w * k / 6 for k in range(7)]; rail("Chrome" if i % 2 == 0 else "Silver", face, ys, [(-.018, z - .016), (.004, z - .014), (.012, z - .006), (.012, z + .004), (.004, z + .010), (-.018, z + .013)])
    for s in (-1, 1):
        u = s * .265; rail("Chrome", plane(face(u, 0), (0, 0, 1), (0, 1, 0), (1, 0, 0)), [.805, 1.165], [(-.02, -.030), (.014, -.030), (.022, -.024), (.022, .024), (.014, .030), (-.02, .030)])
        lamp_pod(front_at(face(0, 1.0).x + .004), (s * .115, .965), .150, .072, "LightRed_Front" if s > 0 else "LightBlue_Front", 4, 2, depth=.030)
        for k in range(12): y = s * (.315 + k * .0265); add("Trim", [face(y - .003, .80, -.004), face(y + .003, .80, -.004), face(y + .003, 1.165, -.004), face(y - .003, 1.165, -.004)], [(0, 1, 2, 3)] )


def build_nose_back():
    # dark wall behind the grille and lamps so no gap shows through
    for y0, y1, x0, x1, zt in ((-.74, .74, 4.655, 4.655, 1.215), (.735, .96, 4.585, 4.50, 1.10), (-.96, -.735, 4.50, 4.585, 1.10)):
        add("Trim", [(x0, y0, .60), (x1, y1, .60), (x1, y1, zt), (x0, y0, zt)], [(0, 1, 2, 3)])


def build_bumper():
    pc = BUMP.pc; ps = [4.50, 4.60, BUMP.p1] + [BUMP.p1 + (BUMP.p2 - BUMP.p1) * i / 6 for i in range(1, 7)] + [BUMP.p2 + (pc - BUMP.p2) * i / 5 for i in range(1, 6)]
    lo, hi = .455, .690; FY = .800; fog = rr(.170, .170, .022, 3, (pc - FY, .570)); slot = rr(.90, .098, .022, 3, (pc, .570)); k0 = next(i for i in range(len(slot)) if slot[i][0] < pc <= slot[i - 1][0])
    hs = [slot[(k0 + i) % len(slot)] for i in range(len(slot) // 2)]; hs = [(pc, hs[0][1])] + hs + [(pc, hs[-1][1])]; W = [4.46] + ps
    nz = lambda p, z: V((BUMP.at(p)[2], BUMP.at(p)[3], (z - .575) / .115 * .012 * 2 / .115)).normalized()
    def half():
        panel(bump, [([(ps[0], lo), (pc, lo), (pc, hi), (ps[0], hi)], True), (fog, True), (hs, True)] + [([(p, lo), (p, hi)], False) for p in ps[1:-1]] + [([(ps[0], z), (pc, z)], False) for z in (.535, .615)],
              lambda p, z: None if inside((p, z), fog) or inside((p, z), hs) else ("Chrome", 0, None), nz)
        rail("Chrome", bump, ps, [(0, hi), (-.006, .710), (-.024, .718), (-.060, .720), (-.072, .738), (-.20, .742)])
        rail("Chrome", bump, ps, [(-.05, .436), (-.016, .438), (-.004, .444), (0, lo)])
        rail("Trim", bump, ps, [(-.10, .300), (-.050, .302), (-.034, .312), (-.026, .335), (-.014, .420), (-.018, .440), (-.06, .446)])
        add("Trim", [v for p in ps for v in (bump(p, .300, -.10), V((bump(p, .3, -.10).x, 0, .300)))], [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(len(ps) - 1)])
        # square recess with a siren speaker dome
        mp = plane(bump(pc - FY, .570), bump(pc - FY + .05, .570) - bump(pc - FY - .05, .570), (0, 0, 1), (1, .08, 0))
        sweep("Chrome", fog, [(-.010, -.004), (-.008, .007), (0, .007), (.004, -.002), (.010, -.040)], bump); fine(bump, "Silver", inset(ccw(fog), .009), -.038)
        with xf(axis(mp(0, 0, -.036), (1, .10, 0))): lathe("Chrome", [(.062, 0), (.060, .020), (.050, .034), (.030, .041), (0, .044)], n=20); lathe("Trim", [(.070, .001), (.061, .003)], n=20)
        for z in (.345, .385): pad("Gloss", rr(.30, .018, .006, 1, (pc - .52, z)), [(0, -.034), (.002, -.018 + (z - .345) * .1)], bump)
    both(half)
    sweep("Chrome", dense(slot, .15), [(-.010, -.004), (-.006, .007), (.002, .006), (.006, -.05)], bump); fine(bump, "Grille", slot, -.045, None, .2)
    for z in (.548, .570, .592): rail("Gloss", bump, [pc - .44 + .88 * i / 6 for i in range(7)], [(-.04, z - .005), (-.012, z - .004), (-.012, z + .004), (-.04, z + .005)])


# ---------------------------------------------------------------- patient box
BODY = Outline(BOXW, BOXF, .07, 200.0, BOXR, .06)
def body(p, z, h=0.0): x, y, a, b = BODY.at(p); return V((x + a * h, y + b * h, z))
def body_n(p, z): return V((*BODY.at(p)[2:], 0))
body.flip = True
BP = lambda y: BODY.qc + y                                            # p of a point on the rear face, from the middle out
FP = lambda y: BODY.p_at_y(y)                                         # same for the front wall
RR = .062                                                             # roof edge radius
RARCH = (.452, .385)                                                  # rear wheel opening: radius, center height
KICK = .66                                                            # top of the diamond plate under the rear doors
RDOOR = (0, .640, .705, 2.225)                                        # one rear door: y, z
DOORS = {  # x0, x1, z0, z1, hinge side (-1 rear, 1 front, 0 top), handle (x, z)
    "R": [(.985, 1.775, .465, 2.350, -1, (1.085, 1.275)), (1.850, 2.440, .905, 2.160, 1, (1.935, 1.275)), (1.850, 2.440, .465, .825, 0, (2.145, .645)), (-1.700, -1.110, .465, 2.225, -1, (-1.195, 1.275))],
    "L": [(1.850, 2.440, .465, 2.290, 1, (1.935, 1.275)), (1.180, 1.770, .465, 1.330, 1, (1.260, 1.035)), (.580, 1.170, .465, 1.330, -1, (1.090, 1.035)), (-1.700, -1.110, .465, 2.225, -1, (-1.195, 1.275))],
}
ENTRY_WIN = (1.175, 1.590, 1.455, 2.065)
BLUE = rounded([(BOXR - .3, BOXZ - .2), (BOXF + .3, BOXZ - .2), (BOXF + .3, 1.225), (.555, 1.225), (.090, 1.690), (-.790, 1.690), (-1.255, 1.225), (BOXR - .3, 1.225)], [0, 0, 0, .05, .05, .05, .05, 0], 3)


def star(c, L=1.40, w=.40, r=.045):
    """Our star: three rounded bars, one upright and two at 60 degrees, with a staff and snake left open in the upright one."""
    a, t, P = w / 2, L / 2, []
    for k in range(6):
        q = math.radians(90 + 60 * k); d, n = V((math.cos(q), math.sin(q))), V((-math.sin(q), math.cos(q))); m = math.radians(120 + 60 * k)
        P += [c + d * t - n * a, c + d * t + n * a, c + V((math.cos(m), math.sin(m))) * a / math.sin(pi / 6)]
    outline = rounded([tuple(p) for p in P], [r, r, .012] * 6, 3)
    sx, sw, z0, z1 = c[0], .030, c[1] - t + .10, c[1] + t - .10
    staff = rounded([(sx - sw, z0), (sx + sw, z0), (sx + sw, z1 - .02), (sx, z1 + .02), (sx - sw, z1 - .02)], .012, 2)
    k, A, bw = 3.5, .085, .021; ts = [i / 40 for i in range(41)]; zz = lambda t: z0 + .12 + (z1 - z0 - .30) * t; xx = lambda t: sx + A * math.sin(2 * pi * k * t / 2) * (.55 + .45 * t)
    up = [(xx(t) - bw, zz(t)) for t in ts]; dn = [(xx(t) + bw, zz(t)) for t in ts]; hx, hz = xx(1), zz(1)
    head = [(hx + .045 * math.cos(2 * pi * i / 12) + .02, hz + .030 * math.sin(2 * pi * i / 12) + .03) for i in range(12)]
    snake = dn + [(hx + .03, hz + .015)] + up[::-1] + [(xx(0), zz(0) - .03)]
    return outline, staff, snake, head
STAR = star(V((1.45, 2.00)), L=1.30, w=.37)
TEXT_PANEL = (-1.70, .62, 1.755, 2.37)                                # clear black over the blue step, behind the star


def warn(mp, c, w, h, part, nx=4, nz=2, depth=.030):
    """Warning lamp: dark gasket, polished bezel, block optics on a lens, dark back so an unlit or removed lamp is never a hole."""
    o = rr(w, h, min(w, h) * .20, 2, c); t = .015
    sweep("Trim", o, [(-.006, 0), (.001, .007)], mp); sweep("Chrome", o, [(0, .004), (.004, depth), (.011, depth), (t, depth - .016)], mp)
    q = rr(w - 2 * t + .002, h - 2 * t + .002, min(w, h) * .12, 1, c); cap("LampHousing", q, depth - .018, mp); leds(part, mp, c, w - 2 * t - .001, h - 2 * t - .001, nx, nz, depth - .014)


def paddle(mp, c, tall=True, w=.100, h=.205):
    """Recessed paddle latch in an oval polished dish."""
    if not tall: w, h = h, w
    o = rr(w, h, min(w, h) * .499, 3, c); sweep("Chrome", o, [(-.002, 0), (.005, .010), (.013, .004), (.030, -.012)], mp); cap("SilverDark", inset(ccw(o), .029), -.012, mp)
    a, b = (w * .30, h * .31) if tall else (w * .31, h * .30); pad("Chrome", rr(2 * a * .62, 2 * b, a * .55, 2, (c[0], c[1])), [(0, -.012), (.002, .004), (.007, .008)], mp)


def door_trim(mp, q, hinge, r=.030, seamw=.020):
    """Polished frame standing round a door, dark gap inside it, piano hinge on one side."""
    o = rounded(q, r, 2); sweep("Silver", o, [(-.020, -.002), (-.017, .011), (-.004, .012), (0, -.002)], mp); sweep("Trim", o, [(-.002, .0035), (seamw, .0035)], mp)
    x0, x1, z0, z1 = min(p[0] for p in q), max(p[0] for p in q), min(p[1] for p in q), max(p[1] for p in q)
    if hinge:
        x = (x0 if hinge < 0 else x1) - hinge * .010; n = max(3, round((z1 - z0) / .42)); d = (z1 - z0 - .10) / n
        for k in range(n): a = z0 + .05 + k * d; rail("SilverDark" if k % 2 else "Silver", plane(mp(x, 0), mp(0, 1) - mp(0, 0), mp(1, 0) - mp(0, 0), mp(0, 0, 1) - mp(0, 0)), [a + .004, a + d - .004], [(.002, -.011), (.016, -.005), (.016, .005), (.002, .011)])
    else: rail("Silver", mp, [x0 + .04, x1 - .04], [(.002, z1 - .022), (.014, z1 - .016), (.017, z1 - .010), (.014, z1 - .004), (.002, z1)], True)
    rail("Silver", mp, [x0 - .035, x1 + .035], [(0, z1 + .022), (.027, z1 + .023), (.020, z1 + .031), (0, z1 + .040)], True)      # drip rail


def window(mp, o, frame="Trim", slider=False):
    """Rubber and polished frame round a glass that sits a little below the door skin."""
    sweep(frame, o, [(-.026, .010), (-.024, .022), (-.018, .025), (-.004, .025), (.002, .020), (.004, -.002)], mp)
    if slider: x = sum(p[0] for p in o) / len(o); z = [p[1] for p in o]; rail(frame, plane(mp(x, 0), mp(0, 1) - mp(0, 0), mp(1, 0) - mp(0, 0), mp(0, 0, 1) - mp(0, 0)), [min(z), max(z)], [(-.002, -.014), (.014, -.013), (.014, .013), (-.002, .014)])


def build_box():
    q1, q2, p1, p2 = BODY.q1, BODY.q2, BODY.p1, BODY.p2; top = BOXT - RR; ps0, pe = BP(0), BODY.pc
    A = arch(0, RARCH[0], 20, BOXZ, RARCH[1]); A = [(x, max(z, BOXZ)) for x, z in A[1:-1] if z > BOXZ - .03]
    dom = [(ps0, BOXZ)] + A[::-1] + [(pe, BOXZ), (pe, top), (ps0, top)]; lift = .009
    xs = [q1, p1, q2, p2, (q1 + q2) / 2, (p1 + p2) / 2, p1 + (p2 - p1) * .25, p1 + (p2 - p1) * .75]
    def half():
        sd = SIDE[-1]; S = side_at(BOXW); dr = DOORS[sd]; gap = .019
        outl = [rounded([(a, c), (b, c), (b, d), (a, d)], .030, 2) for a, b, c, d, *_ in dr]; leaf = [inset(ccw(o), gap) for o in outl]
        ew = rr(ENTRY_WIN[1] - ENTRY_WIN[0], ENTRY_WIN[3] - ENTRY_WIN[2], .085, 5, ((ENTRY_WIN[0] + ENTRY_WIN[1]) / 2, (ENTRY_WIN[2] + ENTRY_WIN[3]) / 2)) if sd == "R" else None
        rd = rounded([(BP(0) - .5, RDOOR[2]), (BP(RDOOR[1]), RDOOR[2]), (BP(RDOOR[1]), RDOOR[3]), (BP(0) - .5, RDOOR[3])], .030, 3); rl = inset(ccw(rd), gap); rw = rr(.415, .640, .075, 5, (BP(.330), 1.780))
        L = [(dom, True), (rl, True), (rw, True)] + [(q, True) for q in leaf] + ([(ew, True)] if ew else []) + [(BLUE, True)] + [(q if k < 2 or sd == "R" else [(2 * 1.45 - a, b) for a, b in q], True) for k, q in enumerate(STAR)] + [([(BODY.q1, z), (BODY.p2 + .001, z)], False) for t in PIN for z in t]
        L += [([(p, BOXZ), (p, top)], False) for p in xs]
        L += [([(x, BOXZ), (x, .84)], False) for x in (q1 + .03, p1 - .03)] + [([(x0, z), (x1, z)], False) for x0, x1, z in ((p1 - .03, pe, .84), (ps0, q1, KICK), (q1 - .02, q1 + .03, .84))]
        cw = .25; c0 = lambda p, z: (z - (p - ps0) * .9) / cw
        for k in range(-5, 12): L.append(([(BP(.70), k * cw + .70 * .9), (q1, k * cw + (q1 - ps0) * .9)], False))
        L.append(([(BP(.70), BOXZ), (BP(.70), top)], False)); L += [([(BP(.70), z), (q1, z)], False) for z in (2.35,)]
        def cl(p, z):
            c = (p, z)
            if not inside(c, dom) or inside(c, rw) or (ew and inside(c, ew)): return None
            h = lift if any(inside(c, q) for q in leaf) or inside(c, rl) else 0; w = "Trim" if h else None
            if (p > p1 - .03 or p < q1 + .03) and z < .84 and not (p < q1 - .001 and z > KICK): return ("Plate", h, w)
            if p < q1:
                if z < KICK: return ("Plate", h, w)
                if p > BP(.70) and z < 2.35 and int(math.floor(c0(p, z))) % 2 == 0: return ("Fixed_ChevronGrey", h, w)
                return ("Paint", h, w)
            if p > p2: return ("Paint", h, w)
            if inside(c, BLUE): return ("Fixed_Pinstripe" if any(a < z < b for a, b in PIN) else "Livery_stripe", h, w)
            o, staff, snake, head = STAR; x = p if sd == "R" else 2 * 1.45 - p      # mirrored on the left so the snake reads the same way
            if inside((p, z), o) and not (inside((p, z), staff) or inside((x, z), snake) or inside((x, z), head)): return ("Fixed_Ghost", h, w)
            return ("Paint", h, w)
        ov = panel(body, L, cl, body_n)[0]
        # roof: rounded edge, then a slightly crowned deck
        ps = sorted({round(v.x, 5) for v in ov if abs(v.y - top) < 1e-4}); K = 3; W = K + 2; vs, fs = [], []
        for p in ps:
            b = body(p, top); nx, ny = BODY.at(p)[2:]
            for j in range(K + 1): a = pi / 2 * j / K; s = -RR * (1 - math.cos(a)); vs.append(b + V((nx * s, ny * s, RR * math.sin(a))))
            e = vs[-1]; vs.append(V((e.x, 0, e.z + .012)))
        for i in range(len(ps) - 1): fs += [(i * W + j, i * W + j + 1, (i + 1) * W + j + 1, (i + 1) * W + j) for j in range(W - 1)]
        add("Paint", vs, fs)
        rail("Paint", body, [p for p in ps if p < q2 or p > q2 - .001], [(0, top - .030), (.010, top - .028), (.012, top - .022), (.012, top - .008), (0, top - .002)])      # roof extrusion lip
        for o, (a, b, c, d, hg, hd) in zip(outl, dr): door_trim(S, [(a, c), (b, c), (b, d), (a, d)], hg); paddle(plane(S(0, 0, lift), (1, 0, 0), (0, 0, 1), (0, 1, 0)), hd, hg != 0)
        if ew: window(S, ew, "Silver", True); cap("Glass", ew, -.004, S); cap("Fixed_Frost", inset(ccw(ew), -.02), -.045, S)
        # wheel opening, rub rails, mud flap
        sweep("Chrome", arch(0, RARCH[0], 20, .335, RARCH[1]), [(-.052, -.002), (-.048, .022), (-.014, .032), (.002, .022), (.004, -.03)], S, closed=False); well(0, RARCH[0], BOXW - .005, .56, .335)
        for x0, x1 in ((BOXR + .01, -.508), (.508, BOXF - .01)): rail("Silver", S, [x0, x1], [(-.05, RAILZ), (.014, RAILZ), (.022, RAILZ + .006), (.022, RAILZ + .024), (.014, RAILZ + .029), (.014, RAILZ + .052), (.022, RAILZ + .057), (.022, RAILZ + .078), (.014, RAILZ + .086), (0, RAILZ + .092)], True)
        span("Trim", (-.600, -.585), (.70, 1.17), (.14, .50), 0, 1)
        # lamps along the top, small ones low
        warn(S, (-1.50, 2.505), .215, .150, "LightRed_Side"); warn(S, (2.145, 2.505), .215, .150, "LightRed_Side"); warn(S, (.760, 2.505), .215, .150, "LightBlue_Side"); warn(S, (-.62, 2.505), .215, .150, "LightWhite", 4, 2)
        warn(S, (-.80, 1.035), .165, .078, "LightBlue_Side", 4, 2, .026)
        for x, part in ((2.49, "Fixed_AmberLens"), (-1.755, "Reflector")): pad(part, rr(.036, .085, .010, 2, (x, .92 if part == "Reflector" else .92)), soft1(.010, .004), S)
        if sd == "L":  # fuel filler
            c = (-.80, 1.40); sweep("Chrome", rr(.17, .17, .02, 2, c), [(-.004, 0), (-.002, .008), (.008, .008), (.012, 0), (.022, -.002)], S); cap("SilverDark", rr(.13, .13, .012, 1, c), .0015, S); pad("Trim", circ(.040, 16, c), [(0, .002), (.004, .014), (.012, .017)], S)
        # rear: corner lamps, stack, grab rail, door
        B = rear_at(BOXR); Y = lambda y: y
        warn(B, (1.000, 2.505), .215, .150, "LightRed_Rear"); warn(B, (.665, 2.505), .215, .150, "LightBlue_Rear"); warn(B, (.315, 2.505), .215, .105, "LightWhite", 4, 2)
        warn(B, (.965, 1.760), .200, .140, "LightRed_Rear")
        o = rr(.228, .455, .030, 3, (.965, 1.085)); sweep("Trim", o, [(-.006, -.002), (-.005, .005), (.002, .006)], B); sweep("Chrome", o, [(0, .004), (.003, .022), (.008, .026), (.014, .024)], B); cells = [rr(.180, .126, .022, 2, (.965, 1.085 + k * .1405)) for k in (1, 0, -1)]
        web = inset(ccw(o), .0135); panel(B, [(web, True)] + [(q, True) for q in cells], lambda u, v: ("Chrome", .0245, None) if inside((u, v), web) and not any(inside((u, v), q) for q in cells) else None)
        for q, k, part in zip(cells, (1, 0, -1), ("Brake" + sd, "Fixed_AmberLens", "ReverseLight")):
            c = (.965, 1.085 + k * .1405); sweep("Chrome", q, [(-.004, .024), (0, .030), (.004, .030), (.008, .014)], B); cap("LampHousing", q, .013, B)
            (leds(part, B, c, .166, .112, 5, 3, .015) if k == 1 else flutes(part, B, c, .166, .112, 7, .015, .009))
        grab((BOXR, .745, 1.00), (BOXR, .745, 2.02), (-.062, 0, 0), .0155, n=8)
        rim = [(BP(0), RDOOR[2] + gap), (BP(0), RDOOR[3] - gap)]
        D = plane((BOXR - lift, 0, 0), (0, 1, 0), (0, 0, 1), (-1, 0, 0)); w2 = [(p[0] - BP(0), p[1]) for p in rw]
        window(D, w2); cap("Glass", w2, -.004, D); cap("Fixed_Frost", inset(ccw(w2), -.02), -.06, D)
        paddle(D, (.115, 1.270)); tube("Chrome", [D(.050, 1.46, 0), D(.050, 1.46, .050), D(.050, 2.06, .050), D(.050, 2.06, 0)], .012, 8, .035, True, 2)
        for z in (1.02, 2.14): lathe("Chrome", [(.020, 0), (.016, .010), (.011, .030), (.017, .034), (.017, .044), (0, .048)], D(.560, z), (-1, 0, 0), 12)
        for y in (1.00, .30): pad("TailLens", rr(.085, .030, .010, 2, (y, 2.628)), [(0, 0), (.005, .016)], B)
        # kick plates wrap the corner; bumper ends
        pad("Reflector", rr(.11, .045, .010, 2, (.86, .52)), soft1(.010, .004), B)
        # front wall, the bar zone
        F = front_at(BOXF); w, h, z = .238, .178, 2.440
        warn(F, (.330, z), w, h, "LightRed_BarInner"); warn(F, (.660, z), w, h, "LightBlue_BarOuter"); warn(F, (.990, z), w, h, "LightRed_BarOuter"); o = rr(.170, .085, .016, 2, (.990, 2.262))
        sweep("Chrome", o, [(0, -.002), (.003, .022), (.008, .024), (.013, .010)], F); flutes("Fixed_AmberLens", F, (.990, 2.262), .146, .061, 7, .011, .008); cap("LampHousing", inset(ccw(o), .011), .010, F)
        for y in (1.06, .16): pad("LightAmber", rr(.105 if y > 1 else .07, .030, .010, 2, (y, 2.624)), [(0, 0), (.005, .016)], F)
    both(half)
    warn(front_at(BOXF), (0, 2.440), .238, .178, "LightBlue_BarInner"); pad("LightAmber", rr(.07, .030, .010, 2, (0, 2.624)), [(0, 0), (.005, .016)], front_at(BOXF)); pad("TailLens", rr(.085, .030, .010, 2, (0, 2.628)), [(0, 0), (.005, .016)], rear_at(BOXR))
    # rear door frame and the gap between the doors
    B = rear_at(BOXR); w = RDOOR[1]; door_trim(B, [(-w, RDOOR[2]), (w, RDOOR[2]), (w, RDOOR[3]), (-w, RDOOR[3])], -1); z0, z1 = RDOOR[2], RDOOR[3]
    rail("Trim", plane((BOXR, 0, 0), (0, 0, 1), (0, 1, 0), (-1, 0, 0)), [z0 + .015, z1 - .015], [(.006, -.014), (.0125, -.011), (.0125, .011), (.006, .014)])
    rail("Silver", plane((BOXR, w - .010, 0), (0, 0, 1), (0, 1, 0), (-1, 0, 0)), [z0 + .05, z1 - .05], [(.002, -.011), (.014, -.007), (.017, 0), (.014, .007), (.002, .011)], True)
    # plate recess in the kick plate
    o = rr(.345, .190, .016, 2, (0, .548)); sweep("Chrome", o, [(-.006, 0), (-.004, .010), (.006, .010), (.010, .003)], B); cap("Trim", inset(ccw(o), .009), .0035, B)
    for s in (-1, 1): pad("ReverseLight", rr(.05, .018, .005, 1, (s * .12, .668)), soft1(.014, .004), B)
    # roof air unit: tapered housing with two dark vents
    T = top_at(BOXT + .008); pad("Paint", rect(1.28, 2.18, -.52, .52, .06, 4), [(0, -.01), (.004, .016), (.030, .092), (.040, .102), (.055, .106)], T)
    for y in (-.23, .23): sweep("Trim", circ(.170, 18, (1.73, y)), [(-.012, .104), (-.006, .118), (.006, .108)], T); cap("Grille", circ(.168, 18, (1.73, y)), .109, T); [rbox("Trim", (.33, .012, .006), (1.73, y, BOXT + .121), Matrix.Rotation(a, 3, "Z"), 0) for a in (0, pi / 3, 2 * pi / 3)]; lathe("Trim", [(.045, 0), (.045, .012), (0, .014)], (1.73, y, BOXT + .115), n=12)
    lathe("Paint", [(.11, 0), (.10, .035), (.07, .05), (0, .052)], (-.6, .0, BOXT + .010), n=16)                          # roof vent


def build_rear_step():
    z1 = .425
    for s in (-1, 1): pad("Plate", rounded([(BOXR + .03, s * .455), (BOXR + .03, s * 1.205), (BOXR - .135, s * 1.205), (BOXR - .205, s * 1.135), (BOXR - .205, s * .455)], [0, 0, .04, .04, .01], 3), [(0, z1 - .095), (0, z1 - .006), (.006, z1)], top_at(0), True)
    pad("Plate", rounded([(BOXR + .03, -.445), (BOXR + .03, .445), (BOXR - .195, .445), (BOXR - .195, -.445)], [0, 0, .02, .02], 2), [(0, z1 - .070), (0, z1 - .020), (.006, z1 - .014)], top_at(0), True)
    tube("Silver", [(BOXR - .200, -.44, z1 - .035), (BOXR - .200, .44, z1 - .035)], .013, 8)
    for y in (-.40, .40): rbox("SilverDark", (.12, .03, .05), (BOXR - .08, y, z1 - .10), None, .006)
    for s in (-1, 1): pad("TailLens", circ(.030, 14, (s * .95, z1 - .05)), [(0, .203), (.004, .212), (.012, .216)], rear_at(BOXR))


# ---------------------------------------------------------------- cab fittings
def build_cab_fittings():
    def mirror():
        c = V((3.585, 1.265, 1.520)); mp = plane(c, (.10, 1, 0), (0, 0, 1), (1, -.10, 0)); o = rounded([(-.082, -.160), (.075, -.160), (.092, 0), (.080, .160), (-.070, .160), (-.088, 0)], [.05, .045, .2, .05, .05, .2], 3)
        pad("Trim", o, [(.012, -.052), (0, -.040), (.002, .010), (.012, .038), (.030, .052), (.056, .060)], mp)
        bk = plane(c, (.10, 1, 0), (0, 0, 1), (-1, .10, 0)); sweep("Trim", inset(ccw(o), .010), [(0, .050), (.006, .052), (.010, .046)], bk)
        for z0, z1 in ((-.155, .012), (.020, .155)): q = inset(ccw(o), .019); cap("MirrorGlass", [p for p in clip(q, z0, z1)], .0465, bk)
        cap("Gloss", inset(ccw(o), .018), .0455, bk)
        base = [side(*p) for p in dense(rounded([(3.555, 1.395), (3.395, 1.645), (3.355, 1.645), (3.355, 1.395)], [.03, .02, .03, .02], 2), .12)]; pad("Trim", base, [(0, -.004), (.004 / 3, .020), (.02 / 3, .030)], cab) if False else fine_pad("Trim", base, .022)
        for z, x in ((1.585, 3.435), (1.455, 3.470)):
            a = V((x, .955 if z < 1.5 else .925, z)); tube("Trim", [a, V((x + .02, 1.06, z)), V((3.565, 1.215, z))], .016, 8, .04, True, 2); lathe("Trim", [(.030, 0), (.028, .020), (.018, .032)], a, (.15, 1, 0), 10)
    def handle():
        mp = plane(cab(*side(2.745, 1.035)), (1, 0, 0), (0, 0, 1), (0, 1, 0)); o = rr(.062, .170, .022, 3); sweep("Gloss", o, [(-.002, -.004), (0, .006), (.005, .008), (.010, .006), (.013, -.002)], mp); cap("Trim", inset(ccw(o), .012), .0035, mp)
        pad("Gloss", rr(.026, .125, .012, 2, (.004, 0)), [(0, .002), (.001, .016), (.006, .021)], mp); lathe("Chrome", [(.011, 0), (.010, .007), (0, .008)], mp(0, -.125), (0, 1, 0), 10)
    def half():
        mirror(); handle(); sd = SIDE[-1]
        c = cab(*side(4.345, 1.045)); n = cab_n(*side(4.345, 1.045)); mp = plane(c - n * .002, V((0, 0, 1)).cross(n) * -1, (0, 0, 1), n); warn(mp, (0, 0), .168, .078, "LightRed_Side", 4, 2, .026)
        # step under the door, kick plate behind the wheel
        rail("Plate", side_at(0), [2.545, 3.530], [(.80, .300), (1.140, .300), (1.150, .310), (1.150, .352), (1.142, .362), (.80, .362)], True); rail("Plate", side_at(0), [2.545, 3.530], [(.955, .362), (.955, .440)])
        A = arch(WB, ARCH_F, 22, .30); A = [p for p in A if p[0] < WB - .30 and .30 <= p[1] < .78][::-1]
        q = [(x, z) for x, z in A] + [(A[-1][0] - .030, A[-1][1] + .012), (3.470, .50), (3.450, .30)]; f = lambda x, z, h=0.0: V((x, max(cab(*side(x, max(z, .45))).y, 1.0) + h, z)); f.flip = side_at(0).flip
        pad("Plate", q, [(0, -.004), (.0, .004)], f)
        rail("Trim", side_at(0), [BOXF - .01, CABX + .01], [(.90, .40), (.955, .45), (.975, 1.0), (.955, 1.36), (.87, 1.66), (.79, 1.93), (.69, 2.02), (.0, 2.06)])      # boot between cab and box
    both(half)
    # cowl grille slats and wipers
    W = KV.at; U = KU.at
    for s in (-1, 1):
        with xf(Matrix() if s > 0 else Matrix(), None): pass
    def wiper(y0, y1, y2):
        f = lambda y, v, h: (lambda q: V((q.x, math.copysign(q.y, y), q.z)))(cab(U(umap(abs(y))), W(v), h)); d = 1 if y2 > y0 else -1
        lathe("Trim", [(.022, 0), (.019, .020), (0, .028)], f(y0, 5.85, 0), cab_n(U(umap(abs(y0))), W(5.85)), 10); tube("Trim", [f(y0, 5.85, .022), f(y0 + (y1 - y0) * .5, 6.0, .030), f(y1, 6.18, .026)], .0085, 6)
        tube("Trim", [f(y1 + d * k, 6.18 + k * .18, .010) for k in (-.27, -.12, .03, .18, .30)], .0075, 5)
    wiper(.74, .42, .12); wiper(-.06, -.38, -.68)


def umap(y):  # cage column whose windshield-base point is y metres from the middle
    t = [(0, 0), (.30, 1.0), (.58, 2.0), (.80, 3.0), (.90, 4.0)]; return lerp(t, y)
def clip(poly, z0, z1):
    for lim, s in ((z0, 1), (z1, -1)):
        out = []
        for i, b in enumerate(poly):
            a = poly[i - 1]; fa, fb = s * (a[1] - lim), s * (b[1] - lim)
            if fa * fb < 0: k = fa / (fa - fb); out.append((a[0] + (b[0] - a[0]) * k, lim))
            if fb >= 0: out.append(b)
        poly = out
    return poly
def fine_pad(part, uv, h):
    """Raised pad whose outline is given on the cab sheet."""
    P = [cab(*p, -.004) for p in uv]; T = [cab(*p, h) for p in uv]; c = sum(T, V((0, 0, 0))) / len(T); T = [t.lerp(c, .12) for t in T]; n = len(P); nrm = cab_n(*uv[0]); ok = sum((P[i].cross(P[(i + 1) % n]) for i in range(n)), V((0, 0, 0))).dot(nrm) > 0
    fs = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)] + [tuple(range(n, 2 * n))]; add(part, P + T, fs if ok else [tuple(reversed(f)) for f in fs])


def build_underside():
    z = .405
    add("Trim", [(BOXR, -.64, z), (4.45, -.47, z), (4.45, .47, z), (BOXR, .64, z)], [(0, 1, 2, 3)])
    for s in (-1, 1):
        for x0, x1, y0, y1 in ((BOXR, -.45, .60, 1.20), (.45, BOXF, .50, 1.20), (BOXF, 3.545, .45, .99)): q = [(x0, s * y0, z), (x1, s * y0, z), (x1, s * y1, z), (x0, s * y1, z)]; add("Trim", q, [(3, 2, 1, 0) if s > 0 else (0, 1, 2, 3)])
        span("Trim", (BOXR + .1, 4.4), (s * .40 - .035, s * .40 + .035), (.30, .42), 0, 1, ("+z",))
    tube("Trim", [(0, -.80, HUB), (0, .80, HUB)], .05, 6); lathe("Trim", [(.06, -.14), (.15, -.06), (.15, .06), (.06, .14)], (0, 0, HUB), (0, 1, 0), 10); tube("Trim", [(WB, -.8, HUB), (WB, .8, HUB)], .04, 6)
    tube("SilverDark", [(-1.0, .55, .33), (-.95, .9, .30), (-.95, 1.19, .28)], .035, 8, .08, False)


def build_interior():
    zf, zr = .62, 1.925
    for s in (-1, 1):  # door liners face inward, window left open
        mp = plane((0, 0, 0), (1, 0, 0), (0, 0, 1), (0, -1, 0)); f = lambda u, v, h=0.0: V((u, .925 - .33 * max(0, v - 1.37) ** 1.15, v)); f.flip = mp.flip; w = [(2.73, 1.42), (3.47, 1.42), (3.12, 1.85), (2.73, 1.85)]
        with xf(Matrix() if s > 0 else MIRROR): panel(f, [([(CABX, zf), (3.88, zf), (3.88, 1.27), (3.56, 1.36), (3.06, zr), (CABX, zr)], True), (w, True), ([(CABX, 1.40), (3.53, 1.40)], False)], lambda u, v: None if inside((u, v), w) or (v > 1.36 and u > 3.56 - (v - 1.36) * .885) else ("Interior", 0, None))
    add("Interior", [(CABX + .01, y, z) for y, z in ((-.95, zf), (.95, zf), (.95, 1.40), (.85, 1.68), (.74, zr + .04), (-.74, zr + .04), (-.85, 1.68), (-.95, 1.40))], [tuple(range(8))]); add("Interior", [(CABX, -.95, zf), (4.0, -.95, zf), (4.0, .95, zf), (CABX, .95, zf)], [(0, 1, 2, 3)])
    add("Interior", [(CABX, -.74, zr + .03), (CABX, .74, zr + .03), (3.12, .68, zr + .01), (3.12, -.68, zr + .01)], [(0, 1, 2, 3)])
    add("Interior", [(3.86, -.86, 1.338), (3.95, -.60, 1.345), (4.0, 0, 1.352), (3.95, .60, 1.345), (3.86, .86, 1.338), (3.70, .86, 1.334), (3.70, -.86, 1.334)], [(0, 1, 2, 3, 4, 5, 6)])      # dash top up to the glass
    D = plane((0, 0, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0)); pad("Interior", rounded([(3.62, zf), (3.90, zf), (3.90, 1.335), (3.72, 1.345), (3.50, 1.31), (3.46, 1.20), (3.54, 1.08)], [0, 0, .03, .1, .05, .05, .05], 3), [(.01, -.89), (0, -.88), (0, .88), (.01, .89)], D, True)
    pad("Trim", rounded([(3.44, 1.20), (3.52, 1.17), (3.64, 1.385), (3.50, 1.375)], .03, 2), [(.01, .22), (0, .23), (0, .64), (.01, .65)], D, True); pad("Gloss", rr(.26, .15, .01, 2), [(0, 0), (.003, .006)], plane((3.468, 0, 1.235), (0, 1, 0), (.3, 0, 1), (-1, 0, .3)))
    span("Interior", (2.95, 3.6), (-.17, .17), (zf, .98), .05, 2, ("-z",))
    c = V((3.300, .43, 1.275)); d = V((-.72, 0, .60))
    with xf(axis(c, d)):
        ring = [(.195 * math.cos(2 * pi * i / 20), .195 * math.sin(2 * pi * i / 20)) for i in range(20)]; sweep("Trim", ring, [(0, 0), (.013, .015), (.027, 0), (.013, -.013), (0, 0)], top_at(0)); lathe("Trim", [(.062, -.05), (.066, -.005), (.050, .010), (0, .014)], n=14)
        for a in (0, pi, -pi / 2): rbox("Trim", (.13, .036, .014), (.115 * math.cos(a), .115 * math.sin(a), -.006), Matrix.Rotation(a, 3, "Z"), .004)
    tube("Trim", [c, c - d * .34], .032, 6, caps=False)
    for y in (-.43, .43):
        rbox("Interior", (.48, .50, .15), (3.03, y, SEAT - .075), None, .045, 2, ("-z",)); rbox("Interior", (.13, .48, .60), (2.765, y, SEAT + .27), Matrix.Rotation(-.16, 3, "Y"), .05, 2); rbox("Interior", (.085, .25, .17), (2.685, y, SEAT + .66), Matrix.Rotation(-.12, 3, "Y"), .035, 2); span("Interior", (2.86, 3.22), (y - .2, y + .2), (zf, SEAT - .10), 0, 1, ("-z", "+z"))
SEAT = .98                                                            # top of the front seat cushion


def build_markers():
    cap("DecalRear", rect(-.62, .62, 2.272, 2.418, 0, 0), .008, rear_at(BOXR))


# ---------------------------------------------------------------- wheels
FY0, RY0 = .895, .925                                                 # wheel centers: front, middle of the rear pair


def build_wheels():
    R = RT; tread = [(R, -.072), (R, -.030), (R - .010, -.024), (R, -.018), (R, .018), (R - .010, .024), (R, .030), (R, .072)]
    sh = [(.222, .084), (.236, .102), (.290, .112), (.345, .104), (.370, .090)]
    tire = lambda n0, off, prof, n: lathe(n0, [(r, h + off) for r, h in prof], (0, 0, 0), (0, 1, 0), n)
    full = [(.30, -.110), (.362, -.096)] + tread + sh[::-1]; outer = [(.350, -.10)] + tread + sh[::-1]
    def rim(pre, off, prof, hub, holes, n=32):
        """prof: dish height over radius, from the lip inward."""
        A = ((0, 0, 0), (0, 1, 0)); Y = lambda q: [(r, h + off) for r, h in q]
        lathe(pre + "Rim", Y([(.224, .084), (.222, .098), (.214, .102), (.208, .096), (.206, prof[0][1] + .004), (prof[0][0], prof[0][1])]), *A, n)
        mp = plane((0, off, 0), (1, 0, 0), (0, 0, 1), (0, 1, 0)); tb = sorted(prof); f = lambda u, v, h=0.0: mp(u, v, lerp(tb, math.hypot(u, v)) + h); f.flip = mp.flip
        r0, r1 = prof[-1][0], prof[0][0]; hs = []
        for i in range(holes): a = 2 * pi * (i + .5) / holes; hs.append([(math.cos(a) * (x + .163) - math.sin(a) * y, math.sin(a) * (x + .163) + math.cos(a) * y) for x, y in rr(.040, .066, .0199, 3)])
        rings = [(circ(r, n), True) for r, _ in prof]; lip = [(circ(.136 + .054 * k, 1), True) for k in ()]
        def nrm(u, v):
            r = max(math.hypot(u, v), 1e-5); e = .006; s = (lerp(tb, r + e) - lerp(tb, r - e)) / (2 * e); return V((-s * u / r, 1, -s * v / r)).normalized()
        panel(f, rings + [(h, True) for h in hs], lambda u, v: None if not r0 * .99 < math.hypot(u, v) < r1 or any(inside((u, v), h) for h in hs) else (pre + "Rim", 0, None), nrm)
        for h in hs: sweep(pre + "Rim", h, [(0, 0), (.004, -.022)], f); cap(pre, inset(ccw(h), .0035), -.020, f)
        for i in range(8):
            a = 2 * pi * (i + .5) / 8; rr0 = hub["bolt"]; lathe(pre + "Hub", [(.0165, 0), (.0145, .020), (0, .026)], (rr0 * math.cos(a), off + lerp(tb, rr0) - .001, rr0 * math.sin(a)), (0, 1, 0), 6)
        lathe(pre + "Hub", Y(hub["cap"]), *A, 20)
    def back(pre, r, h):  # inboard side: hub and dark disc, also keeps every wheel part's box centred on the axle
        lathe(pre, [(.31, h), (.16, h - .02), (0, h - .02)], (0, 0, 0), (0, -1, 0), 20)
    # front: domed steel wheel with the hub standing proud. rear outer: deep dish
    tire("Wheel", 0, full, 40); rim("Wheel", 0, [(.206, .060), (.196, .072), (.180, .086), (.150, .100), (.128, .104), (.112, .104), (.066, .104)], {"bolt": .092, "cap": [(.068, .102), (.066, .112), (.060, .128), (.056, .150), (.048, .160), (.030, .164), (0, .165)]}, 6)
    back("Wheel", 0, .112); back("WheelRear", 0, .247); lathe("WheelRim", [(.222, -.090), (.210, -.102), (.200, -.070)][::-1], (0, 0, 0), (0, 1, 0), 24); lathe("WheelHub", [(.060, .120), (.050, .165), (0, .165)], (0, 0, 0), (0, -1, 0), 10)
    lathe("WheelRearRim", [(.222, .237), (.206, .237), (.198, .200)], (0, 0, 0), (0, -1, 0), 20); lathe("WheelRearHub", [(.060, .150), (.050, .175), (0, .175)], (0, 0, 0), (0, -1, 0), 10)
    tire("WheelRear", .135, outer, 40); tire("WheelRear", -.135, [(.22, .09), (.30, -.112), (.362, -.096), (.379, -.075), (.379, .075), (.362, .096), (.25, .11)][1:], 24)
    rim("WheelRear", .135, [(.206, .030), (.200, .000), (.190, -.018), (.150, -.030), (.128, -.033), (.112, -.033), (.064, -.033)], {"bolt": .092, "cap": [(.066, -.035), (.064, -.010), (.058, .012), (.052, .030), (.042, .038), (0, .040)]}, 6)


def place_wheels(obs):
    out = []
    for o in obs:
        if not o.name.startswith("Wheel"): out.append(o); continue
        x, y = (0, RY0) if "Rear" in o.name else (WB, FY0)
        o.location = (x, y, HUB); c = o.copy(); c.name = o.name + "_R"; c.rotation_euler = (0, 0, pi); c.location = (x, -y, HUB); bpy.context.scene.collection.objects.link(c); out += [o, c]
    bpy.context.view_layer.update(); return out


# ---------------------------------------------------------------- finish: normals, uvs, objects
def finish(name):
    sharp = 40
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
SHOTS = {  # eye, target, lens (or minus the ortho width); or a camera fitted to a photo: position, yaw, pitch, roll, lens, height / width
    "pside": (.616, -4.956, 1.714, 1.4918, -.0248, .0196, 19.86, .75), "pfront": (8.855, -.120, 1.681, 3.1143, -.0983, -.0043, 38.3, .5625),
    "sideR": ((1.45, -30, 1.4), (1.45, 0, 1.4), -7.6), "sideL": ((1.45, 30, 1.4), (1.45, 0, 1.4), -7.6),
    "f34R": ((9.6, -4.6, 1.75), (2.6, -.1, 1.25), 34), "f34L": ((9.9, 4.2, 1.65), (2.7, .1, 1.22), 34),
    "r34R": ((-7.6, -5.0, 1.9), (.75, -.1, 1.30), 44), "r34L": ((-6.4, 4.6, 1.9), (.9, .2, 1.30), 32),
    "nose": ((7.6, 2.5, 1.75), (4.15, .15, 1.12), 40), "lamps": ((5.95, 1.75, 1.15), (4.62, .84, .92), 50), "nosetop": ((6.9, 1.6, 2.9), (4.0, .1, 1.3), 42),
    "door": ((5.0, 3.6, 1.5), (3.2, 1.0, 1.25), 34), "wheel": ((4.9, 2.6, .7), (4.01, 1.0, .40), 50), "wheelR": ((.9, 3.0, .7), (0, 1.1, .42), 50),
    "bar": ((5.6, 2.2, 2.9), (2.6, .1, 2.3), 40), "rear": ((-8, -.6, 1.6), (-1.8, 0, 1.42), 60), "tail": ((-4.2, -2.1, 1.35), (-1.8, -.6, 1.0), 38),
    "boxR": ((2.0, -5.2, 1.6), (1.1, -1.2, 1.40), 34), "boxL": ((-.2, 5.2, 1.6), (.7, 1.2, 1.40), 34), "cabin": ((5.5, 0, 2.2), (3.3, 0, 1.45), 40), "top": ((-3.5, 3.5, 6.5), (1.6, 0, 1.6), 34),
    "low": ((6.5, 3, .2), (2, 0, .7), 30), "box1": ((2.9, -2.6, 1.9), (2.1, -1.2, 1.6), 45),
}
SHOTS["hl"] = ((6.6, 1.55, 1.12), (4.62, .86, .92), 72)
SHOTS["p34"] = ((10.2, 5.1, 1.72), (1.75, .1, 1.27), 47)
SHOTS["hl_front"] = ((7.4, .86, .94), (4.62, .86, .93), 125)
SHOTS["hl_45"] = ((6.5, 2.55, .98), (4.60, .87, .93), 115)
SHOTS["hl_top"] = ((6.6, 1.75, 1.95), (4.60, .86, .95), 105)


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


def shoot(cam, names, out, tag=""):
    sc = bpy.context.scene; sun = bpy.data.objects["sun"]
    for n in names:
        if len(SHOTS[n]) == 8:  # fitted photo camera
            x, y, z, yaw, pit, rol, lens, asp = SHOTS[n]; f = V((math.cos(pit) * math.cos(yaw), math.cos(pit) * math.sin(yaw), math.sin(pit))); r = f.cross(V((0, 0, 1))).normalized(); u = r.cross(f)
            r, u = r * math.cos(rol) + u * math.sin(rol), u * math.cos(rol) - r * math.sin(rol); cam.matrix_world = Matrix.Translation((x, y, z)) @ Matrix((r, u, -f)).transposed().to_4x4(); eye, tgt = V((x, y, z)), V((x, y, z)) + f
        else: (eye, tgt, lens), asp = SHOTS[n], .62; look_at(cam, eye, tgt)
        sc.render.resolution_y = int(sc.render.resolution_x * asp)
        d = V(eye) - V(tgt); d.z = 0; d.normalize()
        s = d + V((-d.y, d.x, 0)) * .8 + V((0, 0, 1.5)); sun.rotation_euler = s.to_track_quat("Z", "Y").to_euler()
        cam.data.type = "ORTHO" if lens < 0 else "PERSP"
        if lens < 0: cam.data.ortho_scale = -lens
        else: cam.data.lens = lens
        sc.render.filepath = os.path.join(out, n + tag + ".png"); bpy.ops.render.render(write_still=True)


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
    OUT = arg("--out", os.path.join(os.path.expanduser("~"), "medix")); os.makedirs(OUT, exist_ok=True)
    build_all(); obs = [finish(n) for n in sorted(PARTS)]
    obs = place_wheels(obs); check(obs); cam = stage(arg("--w", 1100), arg("--spp", 40))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "forge_medix.blend"))
    shoot(cam, [x for x in arg("--shots", "").split(",") if x], OUT, "_black" if "--black" in ARGS else "")
