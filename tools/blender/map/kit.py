"""Ocean County modular building kit (low poly, flat shaded, Roblox ready).

1 Blender unit = 1 stud. Module width W=12, floor height H=12.

Facade piece frame: origin at the bottom center of the module, x along the wall (-6..6), outward is -Y,
z up (0..12). The wall plane is y=0. Pieces are open shells (no back, no faces at x=+-6, none at z=0/12),
so neighbours snap together with no hidden faces. Symmetric pieces model half (x >= 0) and keep a live
Mirror modifier (X, clip, merge). No bevel or subdivision, everything is flat shaded with hard edges.

Material slots, on every piece in this order: Wall, Trim, Glass, Frame, Front, Door, AwningA, AwningB,
Roof, Metal (materials named Kit_<Slot>).

Corner frame (corner_*, parapet_corner): the building corner is the origin, one wall runs along +x (it
faces -y), the other along +y (it faces -x), the building interior is +x+y. Put the piece at the corner
of the footprint; for the other three corners rotate it 90/180/270 degrees about Z (it is symmetric
about the diagonal, so no negative scale is ever needed). The neighbouring wall modules start 1.6 studs
away from the corner (x=1.6 along the front, y=1.6 along the side).

pier_left_*: flat end pier for a building that touches its neighbour. Origin at the front corner, spans
x 0..1.6, never past x=0. pier_right_*: real mirrored geometry, spans x -1.6..0. parapet_left /
parapet_right: the same for the parapet post (closed on all sides above z=0).

parapet_inner frame: origin at a CONCAVE (inside) corner of the footprint. The exterior street quadrant
is x<0, y<0; wall A is the plane y=0 for x<=0 (faces -y), wall B is the plane x=0 for y<=0 (faces -x).
Parapet runs are 1 thick toward the interior: run A fills y 0..1 for x<=0, run B fills x 0..1 for y<=0.
Between them the notch x 0..1, y 0..1 is empty; this 1x1 block fills it. Its x=0 face closes the open
end of run A, its y=0 face closes the open end of run B. Coping 1.2 x 1.2 (matches parapet_plain).

parapet_cornice / parapet_plain: z=0 is the roofline, outward is -Y, wall plane y=0, inner (roof side)
face at y=+1.

Deck and civic pieces (facade frame, symmetric, open shells, same belt on top, left/right edge profiles match
wall_panel so they tile beside it):
  deck_bay: open parking deck bay for any floor. Wall spandrel z 0..3.8, Trim cap band (.3 proud, .5 high, x -5..5
    so it never reaches the module edge), dark opening x -5..5, z 4.3..10.6 recessed 3 with its back in slot Roof.
  deck_entry: ground floor vehicle entrance for the same deck. Opening x -5.2..5.2 recessed 3 (Roof back), a Metal
    clearance bar across the top (z 9..9.6, .3 proud). The bar is a proud cell, so its soffit is Metal and runs back
    to the recess.
  fire_door: fire station apparatus bay. Sectional door 10 wide, z 0..10.2, recessed .6 (slot Door), 5 sections with
    .15 recessed grooves (slot Frame), section 4 is a row of 4 Glass lights framed in Door. Trim jambs and lintel
    .25 proud, Wall outside.
  entry_bay: lobby entrance. Double glazed doors (Door frames, Glass panes) 6 wide x 8.2 high recessed 1.2, transom
    glass to z 9.4, Trim surround .25 proud, and a closed Metal canopy x -4.5..4.5, out to y=-4, z 9.8..10.4. The
    canopy is a 4 proud cell of the facade grid, so the wall around it has no hole and no loose edge.
  civic_window: grand window for city hall and courthouse. Glass x -2.6..2.6, z 2.2..10, Frame mullions (1 vertical,
    2 horizontal), Trim surround .25 proud, deeper Trim sill (.5), keystone block on top centre.

portico: one-off attached piece, NOT a facade module and not mirrored. 48 wide centred on x=0, the wall is the plane
y=0 and the piece comes out to y=-9 (faces touching the wall are left out). Steps (3 x .4 rise, front at y=-9), floor
slab top at z 1.2, six Trim columns at y=-7, x = +-4.4, +-13.2, +-22 (12 sided shaft radius 1.2, square base and
capital 2.8, shaft z 2.2..23), entablature z 24..27 from y=0 to y=-8.4, Wall tympanum with a Trim raking cornice
peaking at z 33, gabled Roof behind. One closed surface: slab top and entablature underside have the column squares
cut out, so there are no coincident faces.

API: build_all(), evaluated(obj), export_json(path), check(), main().
Run: blender -b --factory-startup --python kit.py -- --check --json out.json --render outdir
"""
import bpy
import json
import math
import os
import sys
from mathutils import Vector

W = 12.0
H = 12.0
COLL = "Kit"
SLOTS = ["Wall", "Trim", "Glass", "Frame", "Front", "Door", "AwningA", "AwningB", "Roof", "Metal"]
COLORS = {
    "Wall": (0.50, 0.22, 0.17), "Trim": (0.86, 0.83, 0.72), "Glass": (0.30, 0.52, 0.68),
    "Frame": (0.15, 0.19, 0.18), "Front": (0.10, 0.40, 0.38), "Door": (0.30, 0.16, 0.08),
    "AwningA": (0.78, 0.12, 0.10), "AwningB": (0.93, 0.91, 0.84), "Roof": (0.25, 0.25, 0.28),
    "Metal": (0.58, 0.61, 0.66),
}
TRI_TARGET = {"window_bay": 220, "window_pair": 260, "window_wide": 200, "deck_bay": 80, "deck_entry": 80,
              "fire_door": 260, "entry_bay": 240, "civic_window": 260, "portico": 700}
NEW = ("deck_bay", "deck_entry", "fire_door", "entry_bay", "civic_window", "portico")   # also held to the tjunc / open edge checks
EPS = 1e-9


# ---------------------------------------------------------------- mesh builder
def _sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def _neg(a): return (-a[0], -a[1], -a[2])
def _dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def _len(a): return math.sqrt(_dot(a, a))
def _unit(a):
    n = _len(a)
    return (a[0] / n, a[1] / n, a[2] / n) if n > 0 else a


class Mesh:
    """Vertex-sharing face soup. Every face carries the outward direction it was meant to face."""

    def __init__(s):
        s.v, s._i, s.f, s.m, s.out = [], {}, [], [], []

    def vert(s, p):
        k = (round(p[0], 5) + 0.0, round(p[1], 5) + 0.0, round(p[2], 5) + 0.0)
        i = s._i.get(k)
        if i is None:
            i = len(s.v)
            s._i[k] = i
            s.v.append(k)
        return i

    def face(s, pts, mat, out):
        ids = []
        for p in pts:
            i = s.vert(p)
            if i not in ids:
                ids.append(i)
        if len(ids) < 3:
            return
        n = [0.0, 0.0, 0.0]
        for a in range(len(ids)):
            p, q = s.v[ids[a]], s.v[ids[(a + 1) % len(ids)]]
            n[0] += p[1] * q[2] - p[2] * q[1]
            n[1] += p[2] * q[0] - p[0] * q[2]
            n[2] += p[0] * q[1] - p[1] * q[0]
        if _len(n) < 2e-9:
            return
        if _dot(n, out) < 0:
            ids.reverse()
        s.f.append(tuple(ids))
        s.m.append(SLOTS.index(mat))
        s.out.append(_unit(out))


def relief(m, us, vs, cells, to3, out):
    """Grid of cells, each (depth, material). Positive depth = proud. One quad per cell plus a step quad
    between neighbours of different depth, facing from the prouder cell to the lower one, with the
    prouder cell's material. to3(u, v, d) maps grid space to 3D. out = outward direction of the cells."""
    nu, nv = len(us) - 1, len(vs) - 1
    P = lambda i, j, d: to3(us[i], vs[j], d)
    o0 = to3(0, 0, 0)
    du, dv = _unit(_sub(to3(1, 0, 0), o0)), _unit(_sub(to3(0, 1, 0), o0))
    for j in range(nv):
        for i in range(nu):
            d, mat = cells[j][i]
            m.face([P(i, j, d), P(i + 1, j, d), P(i + 1, j + 1, d), P(i, j + 1, d)], mat, out)
    for j in range(nv):
        for i in range(nu - 1):
            a, b = cells[j][i], cells[j][i + 1]
            if abs(a[0] - b[0]) > EPS:
                pro, nrm = (a, du) if a[0] > b[0] else (b, _neg(du))
                m.face([P(i + 1, j, a[0]), P(i + 1, j + 1, a[0]), P(i + 1, j + 1, b[0]), P(i + 1, j, b[0])], pro[1], nrm)
    for j in range(nv - 1):
        for i in range(nu):
            a, b = cells[j][i], cells[j + 1][i]
            if abs(a[0] - b[0]) > EPS:
                pro, nrm = (a, dv) if a[0] > b[0] else (b, _neg(dv))
                m.face([P(i, j + 1, a[0]), P(i + 1, j + 1, a[0]), P(i + 1, j + 1, b[0]), P(i, j + 1, b[0])], pro[1], nrm)


def facade(m, xs, zs, rows):
    relief(m, xs, zs, rows, lambda u, v, d: (u, -d, v), (0, -1, 0))
    for i, (d, mat) in enumerate(rows[-1]):     # close the belt course on top: the floor above starts at the wall plane
        if d > EPS:
            m.face([(xs[i], -d, zs[-1]), (xs[i + 1], -d, zs[-1]), (xs[i + 1], 0, zs[-1]), (xs[i], 0, zs[-1])], mat, (0, 0, 1))


def _r(p): return (round(p[0], 5) + 0.0, round(p[1], 5) + 0.0)


def _on_seg(pt, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    L2 = dx * dx + dy * dy
    if L2 < 1e-12:
        return None
    px, py = pt[0] - a[0], pt[1] - a[1]
    if abs(px * dy - py * dx) > 1e-5 * math.sqrt(L2):
        return None
    t = (px * dx + py * dy) / L2
    return t if 1e-6 < t < 1 - 1e-6 else None


def _seg_pts(a, b, pool):
    hits = sorted((_on_seg(p, a, b), p) for p in pool if _on_seg(p, a, b) is not None)
    return [a] + [p for _, p in hits] + [b]


def loft(m, bands, closed=False, skip=(), top=None, extra=()):
    """Stack plan outlines vertically. bands: list of dict(z0, z1, p, ring, mat). ring is a list of (x, y)
    points that walks the plan clockwise-outward (right-hand turn of the direction = outward normal).
    p is the 'proudness' used to decide which way a ledge faces. Ledge quads join rings that differ.
    A vertex of any ring that lands inside another band's wall segment splits that segment, so the mesh
    never has T junctions. skip = {(band index, segment index)} walls built elsewhere. top = material of a
    closed top face over the last band."""
    pool = {_r(p) for b in bands for p in b["ring"]} | {_r(p) for p in extra}
    n = len(bands[0]["ring"])
    segs = [(k, (k + 1) % n) for k in range(n if closed else n - 1)]
    mat_of = lambda b, si: b["mat"][si] if isinstance(b["mat"], (list, tuple)) else b["mat"]
    for bi, b in enumerate(bands):
        R = [_r(p) for p in b["ring"]]
        for si, (ka, kb) in enumerate(segs):
            if (bi, si) in skip:
                continue
            a, c = R[ka], R[kb]
            out = (c[1] - a[1], -(c[0] - a[0]), 0)
            pts = _seg_pts(a, c, pool)
            for u, w in zip(pts, pts[1:]):
                m.face([(u[0], u[1], b["z0"]), (w[0], w[1], b["z0"]), (w[0], w[1], b["z1"]), (u[0], u[1], b["z1"])], mat_of(b, si), out)
    for bi in range(len(bands) - 1):
        A, B = bands[bi], bands[bi + 1]
        RA, RB = [_r(p) for p in A["ring"]], [_r(p) for p in B["ring"]]
        if RA == RB:
            continue
        z = A["z1"]
        if B["p"] > A["p"]:
            nz, pro = -1, B
        elif B["p"] < A["p"]:
            nz, pro = 1, A
        else:
            raise ValueError("ledge between bands of equal p")
        ts = set()
        for v in range(n):
            a, c = RA[v], RB[v]
            if abs(a[0] - c[0]) < 1e-9 and abs(a[1] - c[1]) < 1e-9:
                continue
            d = (c[0] - a[0], c[1] - a[1])
            adj = []
            if closed or v + 1 < n:
                adj.append(RA[(v + 1) % n])
            if closed or v > 0:
                adj.append(RA[(v - 1) % n])
            if any(abs(d[0] * (o[1] - a[1]) - d[1] * (o[0] - a[0])) < 1e-7 for o in adj):
                for p in pool:
                    t = _on_seg(p, a, c)
                    if t is not None:
                        ts.add(round(t, 6))
        chain = [RA] + [[(a[0] + (c[0] - a[0]) * t, a[1] + (c[1] - a[1]) * t) for a, c in zip(RA, RB)] for t in sorted(ts)] + [RB]
        for Rr, Ss in zip(chain, chain[1:]):
            for si, (ka, kb) in enumerate(segs):
                quad = [Rr[ka], Rr[kb], Ss[kb], Ss[ka]]
                area = sum(quad[i][0] * quad[(i + 1) % 4][1] - quad[(i + 1) % 4][0] * quad[i][1] for i in range(4))
                if abs(area) < 1e-8:
                    continue
                PR, PS = _seg_pts(Rr[ka], Rr[kb], pool), _seg_pts(Ss[ka], Ss[kb], pool)
                if len(PR) != len(PS):
                    raise ValueError("ledge split mismatch %r %r" % (PR, PS))
                for j in range(len(PR) - 1):
                    m.face([(PR[j][0], PR[j][1], z), (PR[j + 1][0], PR[j + 1][1], z), (PS[j + 1][0], PS[j + 1][1], z), (PS[j][0], PS[j][1], z)],
                           mat_of(pro, si), (0, 0, nz))
    if top:
        b = bands[-1]
        r = [_r(p) for p in b["ring"]]
        e = [_seg_pts(r[k], r[(k + 1) % 4], pool) for k in range(4)]
        if not closed:
            e[3] = [r[3], r[0]]
        z = b["z1"]
        if len(e[1]) == 2 and len(e[3]) == 2 and len(e[0]) == len(e[2]):
            pa, pb = e[0], e[2][::-1]
        elif len(e[0]) == 2 and len(e[2]) == 2 and len(e[1]) == len(e[3]):
            pa, pb = e[1], e[3][::-1]
        else:
            raise ValueError("top split mismatch")
        for j in range(len(pa) - 1):
            m.face([(pa[j][0], pa[j][1], z), (pa[j + 1][0], pa[j + 1][1], z), (pb[j + 1][0], pb[j + 1][1], z), (pb[j][0], pb[j][1], z)], top, (0, 0, 1))


def sweep(m, prof, mats, xb, omit=None):
    """Extrude a (outward, z) profile along x between the breaks xb. mats[k] or mats(ix, k) per segment."""
    for ix in range(len(xb) - 1):
        xa, xc = xb[ix], xb[ix + 1]
        for k in range(len(prof) - 1):
            if omit and omit(k, ix):
                continue
            (o0, z0), (o1, z1) = prof[k], prof[k + 1]
            mat = mats(ix, k) if callable(mats) else mats[k]
            m.face([(xa, -o0, z0), (xc, -o0, z0), (xc, -o1, z1), (xa, -o1, z1)], mat, (0, -(z1 - z0), -(o1 - o0)))


def _on_edge3(p, a, b, tol=1e-5):
    """Parameter t if point p lies strictly inside the 3D segment a-b, else None."""
    ab = _sub(b, a)
    L2 = _dot(ab, ab)
    if L2 < 1e-12:
        return None
    t = _dot(_sub(p, a), ab) / L2
    if t <= 1e-6 or t >= 1 - 1e-6:
        return None
    q = (a[0] + ab[0] * t - p[0], a[1] + ab[1] * t - p[1], a[2] + ab[2] * t - p[2])
    return t if _len(q) < tol else None


def ngon(m, pts, mat, out):
    """Planar polygon (any outline, concave ok, collinear points kept) as triangles by ear clipping. Every
    outline point becomes a vertex of the result, so neighbours that share the outline never get a T junction."""
    ax = max(range(3), key=lambda i: abs(out[i]))
    u, w = [i for i in range(3) if i != ax]
    P = [(p[u], p[w]) for p in pts]
    n = len(pts)
    area = sum(P[i][0] * P[(i + 1) % n][1] - P[(i + 1) % n][0] * P[i][1] for i in range(n))
    idx = list(range(n)) if area > 0 else list(range(n))[::-1]

    def cr(a, b, c):
        return (P[b][0] - P[a][0]) * (P[c][1] - P[a][1]) - (P[b][1] - P[a][1]) * (P[c][0] - P[a][0])

    tris = []
    while len(idx) > 3:
        for k in range(len(idx)):
            a, b, c = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            if cr(a, b, c) <= 1e-9:
                continue
            if any(j not in (a, b, c) and cr(a, b, j) >= -1e-9 and cr(b, c, j) >= -1e-9 and cr(c, a, j) >= -1e-9 for j in idx):
                continue
            tris.append((a, b, c))
            idx.pop(k)
            break
        else:
            raise ValueError("ngon: no ear found")
    tris.append(tuple(idx))
    for a, b, c in tris:
        m.face([pts[a], pts[b], pts[c]], mat, out)


def heal(m):
    """Remove T junctions: any face with another vertex sitting on one of its edges is cut into triangles that
    use that vertex. Faces without one are left exactly as they were."""
    old = list(zip(m.f, m.m, m.out))
    m.f, m.m, m.out = [], [], []
    for ids, mat, out in old:
        poly = []
        for k in range(len(ids)):
            a, b = m.v[ids[k]], m.v[ids[(k + 1) % len(ids)]]
            poly.append(a)
            hits = sorted((t, p) for p in m.v for t in [_on_edge3(p, a, b)] if t is not None)
            poly += [p for _, p in hits]
        if len(poly) == len(ids):
            m.f.append(ids)
            m.m.append(mat)
            m.out.append(out)
        else:
            ngon(m, poly, SLOTS[mat], out)


def tiles(m, cells, top=H):
    """Facade half (x 0..6, z 0..H) as a list of rectangles (xa, xb, za, zb, depth, mat), depth positive = proud.
    Unlike facade() the rows do not have to share column breaks. One quad per cell, a step quad on every shared
    boundary where the depths differ (material of the prouder cell), the top of any proud cell on the last row.
    Cells with a T junction are cut afterwards by heal(), call it when the piece is done."""
    for i, p in enumerate(cells):
        for q in cells[i + 1:]:
            if min(p[1], q[1]) - max(p[0], q[0]) > EPS and min(p[3], q[3]) - max(p[2], q[2]) > EPS:
                raise ValueError("tiles overlap %r %r" % (p, q))
    if abs(sum((c[1] - c[0]) * (c[3] - c[2]) for c in cells) - 6 * top) > 1e-6:
        raise ValueError("tiles do not cover the module")
    for xa, xb, za, zb, d, mat in cells:
        m.face([(xa, -d, za), (xb, -d, za), (xb, -d, zb), (xa, -d, zb)], mat, (0, -1, 0))
        if zb > top - EPS and d > EPS:
            m.face([(xa, -d, zb), (xb, -d, zb), (xb, 0, zb), (xa, 0, zb)], mat, (0, 0, 1))
    for i, p in enumerate(cells):
        for q in cells[i + 1:]:
            for a, b in ((p, q), (q, p)):
                pro, s = (a[5], 1) if a[4] > b[4] else (b[5], -1)
                if abs(a[1] - b[0]) < EPS:                     # b is right of a
                    lo, hi = max(a[2], b[2]), min(a[3], b[3])
                    if hi - lo > EPS and abs(a[4] - b[4]) > EPS:
                        x = a[1]
                        m.face([(x, -a[4], lo), (x, -a[4], hi), (x, -b[4], hi), (x, -b[4], lo)], pro, (s, 0, 0))
                if abs(a[3] - b[2]) < EPS:                     # b is above a
                    lo, hi = max(a[0], b[0]), min(a[1], b[1])
                    if hi - lo > EPS and abs(a[4] - b[4]) > EPS:
                        z = a[3]
                        m.face([(lo, -a[4], z), (hi, -a[4], z), (hi, -b[4], z), (lo, -b[4], z)], pro, (0, 0, s))


# ---------------------------------------------------------------- pieces
PIECES = {}      # name -> (builder, mirrored)


def piece(name, mirror=False):
    def deco(fn):
        PIECES[name] = (fn, mirror)
        return fn
    return deco


WL = (0, "Wall")
BELT = (.3, "Trim")
BELT_Z = [11.4, 12]


@piece("wall_panel", True)
def _wall_panel():
    m = Mesh()
    facade(m, [0, 6], [0, 11.4, 12], [[WL], [BELT]])
    return m


@piece("wall_blank", True)
def _wall_blank():
    m = Mesh()
    facade(m, [0, 6], [0, 12], [[WL]])
    return m


FR = (-.4, "Frame")
GL = (-.6, "Glass")
SILL = (.5, "Trim")
LIN = (.2, "Trim")


@piece("window_bay", True)
def _window_bay():
    m = Mesh()
    zs = [0, 2.6, 3.1, 5.9, 6.1, 9.2, 10.2, 11.4, 12]
    rows = [[WL] * 4, [SILL] * 3 + [WL], [FR, GL, FR, WL], [FR] * 3 + [WL],
            [FR, GL, FR, WL], [LIN] * 3 + [WL], [WL] * 4, [BELT] * 4]
    facade(m, [0, .15, 2.4, 2.7, 6], zs, rows)
    return m


@piece("window_pair", True)
def _window_pair():
    m = Mesh()
    zs = [0, 2.6, 3.1, 5.9, 6.1, 9.2, 10.2, 11.4, 12]
    rows = [[WL] * 5, [WL] + [SILL] * 3 + [WL], [WL, FR, GL, FR, WL], [WL] + [FR] * 3 + [WL],
            [WL, FR, GL, FR, WL], [WL] + [LIN] * 3 + [WL], [WL] * 5, [BELT] * 5]
    facade(m, [0, 1.8, 2.1, 3.9, 4.2, 6], zs, rows)
    return m


SPAN = (-.2, "Frame")
GW = (-.55, "Glass")


@piece("window_wide", True)
def _window_wide():
    m = Mesh()
    zs = [0, 3.0, 4.4, 9.0, 11.4, 12]
    rows = [[WL] * 5, [SPAN] * 4 + [WL], [GW, FR, GW, FR, WL], [LIN] * 4 + [WL], [BELT] * 5]
    facade(m, [0, 1.5, 1.7, 4.6, 4.8, 6], zs, rows)
    return m


BULK = (-.35, "Front")
PIER = (0, "Front")
FASC = (.35, "Front")
MOULD = (.7, "Trim")
GL2 = (-.55, "Glass")


@piece("storefront_bay", True)
def _storefront_bay():
    m = Mesh()
    zs = [0, 1.8, 2.0, 7.4, 7.7, 9.2, 9.9, 11.5, 12]
    rows = [[BULK, BULK, PIER], [FR, FR, PIER], [GL2, FR, PIER], [FR, FR, PIER], [GL2, FR, PIER], [FR, FR, PIER],
            [FASC] * 3, [MOULD] * 3]
    facade(m, [0, 4.6, 4.9, 6], zs, rows)
    return m


DD = -2.5
DOOR = (DD, "Door")
DGL = (DD, "Glass")
JAMB = (-.35, "Front")


@piece("door_bay", True)
def _door_bay():
    m = Mesh()
    zs = [0, 2.0, 7.5, 8.0, 9.2, 9.9, 11.5, 12]
    rows = [[DOOR, DOOR, DOOR, BULK, BULK, BULK, PIER],
            [DOOR, DGL, DOOR, JAMB, GL2, FR, PIER],
            [DOOR, DOOR, DOOR, JAMB, FR, FR, PIER],
            [DGL, DGL, DGL, JAMB, GL2, FR, PIER],
            [BULK, BULK, BULK, FR, FR, FR, PIER],
            [FASC] * 7, [MOULD] * 7]
    facade(m, [0, .2, 2.7, 3.0, 3.3, 4.6, 4.9, 6], zs, rows)
    return m


@piece("service_door", True)
def _service_door():
    m = Mesh()
    zs = [0, 8.0, 8.8, 11.4, 12]
    rows = [[(-.4, "Metal"), (.12, "Trim"), WL], [(.25, "Trim"), (.25, "Trim"), WL], [WL] * 3, [BELT] * 3]
    facade(m, [0, 1.8, 2.1, 6], zs, rows)
    return m


Q = 1.6


def _corner_ring(p): return [(0, Q), (-p, Q), (-p, -p), (Q, -p), (Q, 0)]
def _pl_ring(p): return [(0, 0), (0, -p), (Q, -p), (Q, 0)]
def _pr_ring(p): return [(-Q, 0), (-Q, -p), (0, -p), (0, 0)]


def _bands(spec, ring):
    return [dict(z0=z0, z1=z1, p=p, ring=ring(p), mat=mat) for z0, z1, p, mat in spec]


UP = [(0, 11.4, .4, "Wall"), (11.4, 12, .5, "Trim"), (12, 12, .4, "Trim")]      # the flat last band closes the cap down to the pier above
GR = [(0, 1.2, .55, "Trim"), (1.2, 11.5, .45, "Front"), (11.5, 12, .85, "Trim"), (12, 12, .4, "Trim")]


@piece("corner_upper")
def _corner_upper():
    m = Mesh(); loft(m, _bands(UP, _corner_ring)); return m


@piece("corner_ground")
def _corner_ground():
    m = Mesh(); loft(m, _bands(GR, _corner_ring)); return m


@piece("pier_left_upper")
def _pier_left_upper():
    m = Mesh(); loft(m, _bands(UP, _pl_ring)); return m


@piece("pier_left_ground")
def _pier_left_ground():
    m = Mesh(); loft(m, _bands(GR, _pl_ring)); return m


@piece("pier_right_upper")
def _pier_right_upper():
    m = Mesh(); loft(m, _bands(UP, _pr_ring)); return m


@piece("pier_right_ground")
def _pier_right_ground():
    m = Mesh(); loft(m, _bands(GR, _pr_ring)); return m


CORNICE = [(0, 0), (0, .5), (.25, .5), (.25, .9), (.8, 1.3), (1.2, 1.3), (1.2, 1.8), (0, 1.9), (0, 3.2),
           (.2, 3.2), (.2, 3.6), (-1.2, 3.6), (-1.2, 3.2), (-1, 3.2), (-1, 0)]
CORNICE_MATS = ["Wall", "Trim", "Trim", "Trim", "Trim", "Trim", "Trim", "Wall", "Trim", "Trim", "Trim", "Trim", "Trim", "Roof"]
BRK = [1.5, 4.5]            # bracket centers (half module), spacing 3 across the whole module
BRK_HALF = .3


@piece("parapet_cornice", True)
def _parapet_cornice():
    m = Mesh()
    xb = sorted({0, 6} | {c + s * BRK_HALF for c in BRK for s in (-1, 1)})
    bracket_ix = {xb.index(c - BRK_HALF) for c in BRK}
    sweep(m, CORNICE, CORNICE_MATS, xb, omit=lambda k, ix: ix in bracket_ix and k <= 4)
    V1, V2, V3, V4, V5, V6, V7, V8 = (0, 0), (0, .5), (.25, .5), (.25, .9), (.8, 1.3), (1.2, 1.3), (1.2, .9), (.6, 0)
    for c in BRK:
        xa, xc = c - BRK_HALF, c + BRK_HALF
        for x, nx in ((xa, -1), (xc, 1)):
            for quad in ((V1, V2, V3, V8), (V8, V3, V4, V7), (V4, V5, V6, V7)):
                m.face([(x, -o, z) for o, z in quad], "Trim", (nx, 0, 0))
        m.face([(xa, -V6[0], V6[1]), (xc, -V6[0], V6[1]), (xc, -V7[0], V7[1]), (xa, -V7[0], V7[1])], "Trim", (0, -1, 0))
        m.face([(xa, -V8[0], V8[1]), (xc, -V8[0], V8[1]), (xc, -V7[0], V7[1]), (xa, -V7[0], V7[1])], "Trim", (0, -.9, -.6))
    return m


@piece("parapet_plain", True)
def _parapet_plain():
    m = Mesh()
    prof = [(0, 0), (0, 2.4), (.2, 2.4), (.2, 2.8), (-1.2, 2.8), (-1.2, 2.4), (-1, 2.4), (-1, 0)]
    sweep(m, prof, ["Wall", "Trim", "Trim", "Trim", "Trim", "Trim", "Roof"], [0, 6])
    return m


def _post_ring(p, i): return [(-p, -p), (i, -p), (i, i), (-p, i)]


@piece("parapet_corner")
def _parapet_corner():
    m = Mesh()
    spec = [(0, 1, .4, "Wall", 1.6), (1, 2, 1.35, "Trim", 1.6), (2, 3.6, .4, "Wall", 1.6), (3.6, 4.2, .6, "Trim", 1.8)]
    loft(m, [dict(z0=a, z1=b, p=p, ring=_post_ring(p, i), mat=mt) for a, b, p, mt, i in spec], closed=True, top="Trim")
    return m


def _side_ring(p, i, j): return [(0, -p), (i, -p), (i, j), (0, j)]


@piece("parapet_left")
def _parapet_left():
    m = Mesh()
    spec = [(0, 1, .4, "Wall", 1.6), (1, 2, 1.35, "Trim", 1.6), (2, 3.6, .4, "Wall", 1.6), (3.6, 4.2, .6, "Trim", 1.8)]
    loft(m, [dict(z0=a, z1=b, p=p, ring=_side_ring(p, 1.6, j), mat=mt) for a, b, p, mt, j in spec], closed=True, top="Trim")
    return m


@piece("parapet_right")
def _parapet_right():
    m = Mesh()
    spec = [(0, 1, .4, "Wall", 1.6), (1, 2, 1.35, "Trim", 1.6), (2, 3.6, .4, "Wall", 1.6), (3.6, 4.2, .6, "Trim", 1.8)]
    loft(m, [dict(z0=a, z1=b, p=p, ring=[(-x, y) for x, y in _side_ring(p, 1.6, j)][::-1], mat=mt) for a, b, p, mt, j in spec], closed=True, top="Trim")
    return m


@piece("parapet_inner")
def _parapet_inner():
    m = Mesh()
    r1 = [(0, 0), (1, 0), (1, 1), (0, 1)]
    loft(m, [dict(z0=0, z1=2.4, p=0, ring=r1, mat=["Wall", "Roof", "Roof", "Wall"])], closed=True)
    z0, z1 = 2.4, 2.8
    # coping sides: y=0 (-y), y=1.2 (+y), x=1.2 (+x), x=0 (-x); split at 1 to meet the body and the grid
    for a, b in ((0, 1), (1, 1.2)):
        m.face([(a, 0, z0), (b, 0, z0), (b, 0, z1), (a, 0, z1)], "Trim", (0, -1, 0))
        m.face([(b, 1.2, z0), (a, 1.2, z0), (a, 1.2, z1), (b, 1.2, z1)], "Trim", (0, 1, 0))
        m.face([(1.2, a, z0), (1.2, b, z0), (1.2, b, z1), (1.2, a, z1)], "Trim", (1, 0, 0))
        m.face([(0, a, z0), (0, b, z0), (0, b, z1), (0, a, z1)], "Trim", (-1, 0, 0))
    cells = [((1, 0), (1.2, 1)), ((0, 1), (1, 1.2)), ((1, 1), (1.2, 1.2))]
    for (xa, ya), (xb, yb) in cells:
        m.face([(xa, ya, z0), (xb, ya, z0), (xb, yb, z0), (xa, yb, z0)], "Trim", (0, 0, -1))
    for (xa, ya), (xb, yb) in cells + [((0, 0), (1, 1))]:
        m.face([(xa, ya, z1), (xb, ya, z1), (xb, yb, z1), (xa, yb, z1)], "Trim", (0, 0, 1))
    return m


AW_A, AW_B = "AwningA", "AwningB"


@piece("awning", True)
def _awning():
    m = Mesh()
    slope = (9.6 - 8.0) / 4.5
    zb = 9.45 - slope * 4.4
    F, T0, V2, V3, V4, V5 = (4.5, 8.0), (0, 9.6), (0, 9.45), (4.4, zb), (4.4, 7.2), (4.5, 7.2)
    prof = [F, T0, V2, V3, V4, V5, F]
    xb = [0, 1, 3, 5, 5.6]
    stripe = lambda ix, k: AW_A if ix % 2 == 0 else AW_B
    sweep(m, prof, stripe, xb)
    mat = stripe(len(xb) - 2, 0)
    for quad in ((F, T0, V2, V3), (F, V3, V4, V5)):
        m.face([(5.6, -o, z) for o, z in quad], mat, (1, 0, 0))
    return m


@piece("roof_tile", True)
def _roof_tile():
    m = Mesh()
    m.face([(0, -6, 0), (6, -6, 0), (6, 6, 0), (0, 6, 0)], "Roof", (0, 0, 1))
    return m


@piece("roof_unit", True)
def _roof_unit():
    m = Mesh()
    ring = lambda p: [(0, -3 - p), (4 + p, -3 - p), (4 + p, 3 + p), (0, 3 + p)]
    spec = [(0, .6, 0)]
    z = .6
    for k in range(4):
        spec += [(z, z + .3, -.15), (z + .3, z + .9, 0)]
        z += .9
    spec[-1] = (spec[-1][0], 4.5, 0)
    bands = [dict(z0=a, z1=b, p=p, ring=ring(p), mat="Metal") for a, b, p in spec]
    sq = lambda h: [(0, -h), (h, -h), (h, h), (0, h)]
    bands.append(dict(z0=4.5, z1=5.0, p=-1, ring=sq(2.2), mat="Metal"))
    bands.append(dict(z0=5.0, z1=5.25, p=-2, ring=sq(.9), mat="Metal"))
    loft(m, bands, top="Metal")
    return m


@piece("roof_hatch", True)
def _roof_hatch():
    m = Mesh()
    wall = [(0, -4), (5, -4), (5, 4), (0, 4)]
    cap = [(0, -4.3), (5.3, -4.3), (5.3, 4.3), (0, 4.3)]
    bands = [dict(z0=0, z1=6.5, p=0, ring=wall, mat="Wall"), dict(z0=6.5, z1=8.4, p=0, ring=wall, mat="Wall"),
             dict(z0=8.4, z1=9.0, p=.3, ring=cap, mat="Trim")]
    extra = [(x, y) for x in (1.6, 1.9) for y in (-4, -4.3, 4, 4.3)]
    loft(m, bands, skip={(0, 0), (1, 0)}, top="Trim", extra=extra)
    facade_y = lambda u, v, d: (u, -4 - d, v)
    relief(m, [0, 1.6, 1.9, 5], [0, 6.5, 8.4], [[(-.3, "Metal"), (.12, "Trim"), WL], [WL] * 3], facade_y, (0, -1, 0))
    return m


BELT_CELL = (0, 6, 11.4, 12, .3, "Trim")


@piece("deck_bay", True)
def _deck_bay():
    m = Mesh()
    tiles(m, [(0, 6, 0, 3.8, 0, "Wall"),
              (0, 5, 3.8, 4.3, .3, "Trim"), (5, 6, 3.8, 4.3, 0, "Wall"),
              (0, 5, 4.3, 10.6, -3, "Roof"), (5, 6, 4.3, 10.6, 0, "Wall"),
              (0, 6, 10.6, 11.4, 0, "Wall"), BELT_CELL])
    heal(m)
    return m


@piece("deck_entry", True)
def _deck_entry():
    m = Mesh()
    tiles(m, [(0, 5.2, 0, 9.0, -3, "Roof"), (0, 5.2, 9.0, 9.6, .3, "Metal"), (5.2, 6, 0, 9.6, 0, "Wall"),
              (0, 6, 9.6, 11.4, 0, "Wall"), BELT_CELL])
    heal(m)
    return m


@piece("fire_door", True)
def _fire_door():
    m = Mesh()
    D, G = -.6, -.75
    door = lambda za, zb: (0, 4.75, za, zb, D, "Door")
    groove = lambda za, zb: (0, 4.75, za, zb, G, "Frame")
    cells = [door(0, 1.92), groove(1.92, 2.07), door(2.07, 3.99), groove(3.99, 4.14), door(4.14, 6.06), groove(6.06, 6.21),
             door(6.21, 6.51),
             (0, .25, 6.51, 7.83, D, "Door"), (.25, 2.25, 6.51, 7.83, G, "Glass"), (2.25, 2.75, 6.51, 7.83, D, "Door"),
             (2.75, 4.75, 6.51, 7.83, G, "Glass"),
             door(7.83, 8.13), groove(8.13, 8.28), door(8.28, 10.2),
             (4.75, 5, 0, 10.2, D, "Door"),                                   # door edge strip, one plain reveal to the jamb
             (5, 5.5, 0, 10.7, .25, "Trim"), (0, 5, 10.2, 10.7, .25, "Trim"),   # jamb, lintel
             (5.5, 6, 0, 11.4, 0, "Wall"), (0, 5.5, 10.7, 11.4, 0, "Wall"), BELT_CELL]
    tiles(m, cells)
    heal(m)
    return m


@piece("entry_bay", True)
def _entry_bay():
    m = Mesh()
    DR, PG = -1.2, -1.35
    tiles(m, [(0, .2, 0, 8.2, DR, "Door"), (.2, 2.7, 0, 1.2, DR, "Door"), (.2, 2.7, 1.2, 7.7, PG, "Glass"),
              (.2, 2.7, 7.7, 8.2, DR, "Door"), (2.7, 3, 0, 8.2, DR, "Door"),
              (0, 3, 8.2, 9.4, PG, "Glass"),                                  # transom
              (3, 3.4, 0, 9.8, .25, "Trim"), (0, 3, 9.4, 9.8, .25, "Trim"),     # surround
              (3.4, 6, 0, 9.8, 0, "Wall"),
              (0, 4.5, 9.8, 10.4, 4, "Metal"),                                # canopy: a 4 proud cell, steps close it on every side
              (4.5, 6, 9.8, 11.4, 0, "Wall"), (0, 4.5, 10.4, 11.4, 0, "Wall"), BELT_CELL])
    heal(m)
    return m


@piece("civic_window", True)
def _civic_window():
    m = Mesh()
    GLS, MUL = -.6, -.4
    tiles(m, [(0, .15, 2.2, 10, MUL, "Frame"),
              (.15, 2.6, 2.2, 4.65, GLS, "Glass"), (.15, 2.6, 4.65, 4.9, MUL, "Frame"),
              (.15, 2.6, 4.9, 7.4, GLS, "Glass"), (.15, 2.6, 7.4, 7.65, MUL, "Frame"),
              (.15, 2.6, 7.65, 10, GLS, "Glass"),
              (2.6, 3.1, 2.2, 10, .25, "Trim"), (.55, 3.1, 10, 10.5, .25, "Trim"),   # surround
              (0, .55, 10, 10.9, .45, "Trim"),                                      # keystone
              (0, 3.5, 1.7, 2.2, .5, "Trim"),                                       # sill
              (0, 6, 0, 1.7, 0, "Wall"), (3.5, 6, 1.7, 2.2, 0, "Wall"), (3.1, 6, 2.2, 10.5, 0, "Wall"),
              (.55, 6, 10.5, 11.4, 0, "Wall"), (0, .55, 10.9, 11.4, 0, "Wall"), BELT_CELL])
    heal(m)
    return m


PCOL = [-22, -13.2, -4.4, 4.4, 13.2, 22]      # column centres (y = -7)
PH, PR, PCY = 1.4, 1.2, -7.0                  # base/capital half size, shaft radius, column centre y
PHW, PFY = 24.0, -8.4                         # half width, front of slab and entablature


def _comb(m, z, out):
    """Slab top / entablature underside: the full 48 x 8.4 plate with the six column squares cut out of its front edge."""
    pts = [(-PHW, 0), (PHW, 0), (PHW, PFY)]
    for cx in reversed(PCOL):
        pts += [(cx + PH, PFY), (cx + PH, PCY + PH), (cx - PH, PCY + PH), (cx - PH, PFY)]
    pts.append((-PHW, PFY))
    ngon(m, [(x, y, z) for x, y in pts], "Trim", out)


def _annulus(m, cx, z, out):
    """Square ring (half size PH) around the 12 gon of radius PR, 16 triangles, no T junctions."""
    I = [(cx + PR * math.cos(math.radians(30 * k)), PCY + PR * math.sin(math.radians(30 * k)), z) for k in range(12)]
    c45, c135, c225, c315 = (cx + PH, PCY + PH, z), (cx - PH, PCY + PH, z), (cx - PH, PCY - PH, z), (cx + PH, PCY - PH, z)
    for t in ((c315, I[11], I[0]), (c315, I[0], c45), (c45, I[0], I[1]), (c45, I[1], I[2]),
              (c45, I[2], I[3]), (c45, I[3], c135), (c135, I[3], I[4]), (c135, I[4], I[5]),
              (c135, I[5], I[6]), (c135, I[6], c225), (c225, I[6], I[7]), (c225, I[7], I[8]),
              (c225, I[8], I[9]), (c225, I[9], c315), (c315, I[9], I[10]), (c315, I[10], I[11])):
        m.face(list(t), "Trim", out)


def _block_sides(m, cx, z0, z1):
    y0, y1 = PCY + PH, PCY - PH
    for pts, out in (([(cx - PH, y0, z0), (cx + PH, y0, z0), (cx + PH, y0, z1), (cx - PH, y0, z1)], (0, 1, 0)),
                     ([(cx + PH, y1, z0), (cx - PH, y1, z0), (cx - PH, y1, z1), (cx + PH, y1, z1)], (0, -1, 0)),
                     ([(cx + PH, y0, z0), (cx + PH, y1, z0), (cx + PH, y1, z1), (cx + PH, y0, z1)], (1, 0, 0)),
                     ([(cx - PH, y1, z0), (cx - PH, y0, z0), (cx - PH, y0, z1), (cx - PH, y1, z1)], (-1, 0, 0))):
        m.face(pts, "Trim", out)


@piece("portico")
def _portico():
    m = Mesh()
    cuts = sorted([PHW, -PHW] + [cx + s * PH for cx in PCOL for s in (-1, 1)])      # x breaks along the front edge
    # steps: three risers of .4, fronts at y -9, -8.7, -8.4 (the slab)
    q = lambda pts, out: m.face(pts, "Trim", out)
    q([(-PHW, -9, 0), (PHW, -9, 0), (PHW, -9, .4), (-PHW, -9, .4)], (0, -1, 0))
    q([(-PHW, -9, .4), (PHW, -9, .4), (PHW, -8.7, .4), (-PHW, -8.7, .4)], (0, 0, 1))
    q([(-PHW, -8.7, .4), (PHW, -8.7, .4), (PHW, -8.7, .8), (-PHW, -8.7, .8)], (0, -1, 0))
    q([(-PHW, -8.7, .8), (PHW, -8.7, .8), (PHW, PFY, .8), (-PHW, PFY, .8)], (0, 0, 1))
    ngon(m, [(-PHW, PFY, .8), (PHW, PFY, .8)] + [(x, PFY, 1.2) for x in cuts[::-1]], "Trim", (0, -1, 0))
    q([(-PHW, 0, 0), (PHW, 0, 0), (PHW, -9, 0), (-PHW, -9, 0)], (0, 0, -1))
    prof = [(0, 0), (-9, 0), (-9, .4), (-8.7, .4), (-8.7, .8), (PFY, .8), (PFY, 1.2), (0, 1.2)]
    for x, s in ((PHW, 1), (-PHW, -1)):
        ngon(m, [(x, y, z) for y, z in prof], "Trim", (s, 0, 0))
    _comb(m, 1.2, (0, 0, 1))
    # columns
    for cx in PCOL:
        _block_sides(m, cx, 1.2, 2.2)
        _annulus(m, cx, 2.2, (0, 0, 1))
        for k in range(12):
            a0, a1 = math.radians(30 * k), math.radians(30 * (k + 1))
            p = lambda a, z: (cx + PR * math.cos(a), PCY + PR * math.sin(a), z)
            m.face([p(a0, 2.2), p(a1, 2.2), p(a1, 23), p(a0, 23)], "Trim", (math.cos((a0 + a1) / 2), math.sin((a0 + a1) / 2), 0))
        _annulus(m, cx, 23, (0, 0, -1))
        _block_sides(m, cx, 23, 24)
    # entablature
    _comb(m, 24, (0, 0, -1))
    ngon(m, [(x, PFY, 24) for x in cuts] + [(PHW, PFY, 27), (20.4, PFY, 27), (-20.4, PFY, 27), (-PHW, PFY, 27)], "Trim", (0, -1, 0))
    for x, s in ((PHW, 1), (-PHW, -1)):
        q([(x, 0, 24), (x, PFY, 24), (x, PFY, 27), (x, 0, 27)], (s, 0, 0))
    # pediment: Trim raking cornice (front plane), recessed Wall tympanum, gabled Roof
    A, B, C, A2, B2, C2 = (-PHW, PFY, 27), (PHW, PFY, 27), (0, PFY, 33), (-20.4, PFY, 27), (20.4, PFY, 27), (0, PFY, 32.1)
    r = lambda pt: (pt[0], -7.8, pt[2])                  # same point on the recessed tympanum plane
    m.face([A, A2, C2, C], "Trim", (0, -1, 0))
    m.face([B2, B, C, C2], "Trim", (0, -1, 0))
    m.face([A2, C2, r(C2), r(A2)], "Trim", (.25, 0, -1))
    m.face([C2, B2, r(B2), r(C2)], "Trim", (-.25, 0, -1))
    m.face([A2, B2, r(B2), r(A2)], "Trim", (0, 0, 1))
    m.face([r(A2), r(B2), r(C2)], "Wall", (0, -1, 0))
    m.face([A, C, (0, 0, 33), (-PHW, 0, 27)], "Roof", (-.25, 0, 1))
    m.face([C, B, (PHW, 0, 27), (0, 0, 33)], "Roof", (.25, 0, 1))
    return m


# ---------------------------------------------------------------- blender glue
def _materials():
    out = []
    for s in SLOTS:
        name = "Kit_" + s
        mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
        c = COLORS[s]
        mat.diffuse_color = (c[0], c[1], c[2], 1)
        try:
            if not mat.use_nodes:
                mat.use_nodes = True
            bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            bsdf.inputs["Base Color"].default_value = (c[0], c[1], c[2], 1)
            bsdf.inputs["Roughness"].default_value = 0.85
        except Exception:
            pass
        out.append(mat)
    return out


def _collection():
    col = bpy.data.collections.get(COLL)
    if col is None:
        col = bpy.data.collections.new(COLL)
    if col.name not in bpy.context.scene.collection.children:
        bpy.context.scene.collection.children.link(col)
    return col


def build_all():
    """Clear and rebuild collection Kit. Returns {name: object}. Objects sit at the origin, no transforms."""
    col = _collection()
    for o in list(col.objects):
        me = o.data
        bpy.data.objects.remove(o)
        if me and me.users == 0:
            bpy.data.meshes.remove(me)
    mats = _materials()
    res = {}
    for name, (fn, mirror) in PIECES.items():
        m = fn()
        old = bpy.data.meshes.get(name)
        if old and old.users == 0:
            bpy.data.meshes.remove(old)
        me = bpy.data.meshes.new(name)
        me.from_pydata(m.v, [], m.f)
        for mt in mats:
            me.materials.append(mt)
        me.polygons.foreach_set("material_index", m.m)
        me.polygons.foreach_set("use_smooth", [False] * len(m.f))
        me.update()
        o = bpy.data.objects.new(name, me)
        col.objects.link(o)
        if mirror:
            md = o.modifiers.new("Mirror", "MIRROR")
            md.use_axis = (True, False, False)
            md.use_clip = True
            md.use_mirror_merge = True
            md.merge_threshold = 1e-4
        res[name] = o
    return res


def evaluated(obj):
    """(verts, faces, slots) with modifiers applied."""
    dg = bpy.context.evaluated_depsgraph_get()
    eo = obj.evaluated_get(dg)
    me = eo.to_mesh()
    verts = [(v.co.x, v.co.y, v.co.z) for v in me.vertices]
    faces = [tuple(p.vertices) for p in me.polygons]
    slots = [SLOTS[p.material_index] for p in me.polygons]
    eo.to_mesh_clear()
    return verts, faces, slots


def export_json(path):
    """Compact JSON for the Roblox side. slots = the slots this piece uses (global order); slotIndex in
    q/t indexes that list."""
    out = {"module": int(W), "floor": int(H), "pieces": {}}
    for name, o in _kit_objects().items():
        v, f, s = evaluated(o)
        used = [x for x in SLOTS if x in set(s)]
        qs, ts = [], []
        for face, slot in zip(f, s):
            si = used.index(slot)
            if len(face) == 4:
                qs += list(face) + [si]
            else:
                for k in range(1, len(face) - 1):
                    ts += [face[0], face[k], face[k + 1], si]
        out["pieces"][name] = {"slots": used, "v": [round(c, 4) + 0.0 for p in v for c in p], "q": qs, "t": ts}
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w") as fh:
        json.dump(out, fh, separators=(",", ":"))
    return path


def _kit_objects():
    col = bpy.data.collections.get(COLL)
    if col is None or not col.objects:
        build_all()
        col = bpy.data.collections.get(COLL)
    return {n: col.objects[n] for n in PIECES if n in col.objects}


# ---------------------------------------------------------------- check
def _profile(obj, side):
    """Boundary silhouette at x=side as a simplified (y, z) polyline."""
    v, f, _ = evaluated(obj)
    cnt = {}
    for face in f:
        for k in range(len(face)):
            a, b = face[k], face[(k + 1) % len(face)]
            cnt[(min(a, b), max(a, b))] = cnt.get((min(a, b), max(a, b)), 0) + 1
    segs = set()
    for (a, b), c in cnt.items():
        if c == 1 and abs(v[a][0] - side) < 1e-4 and abs(v[b][0] - side) < 1e-4:
            segs.add(tuple(sorted(((round(v[a][1], 4) + 0.0, round(v[a][2], 4) + 0.0), (round(v[b][1], 4) + 0.0, round(v[b][2], 4) + 0.0)))))
    adj = {}
    for a, b in segs:
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    ends = [p for p, n in adj.items() if len(n) == 1]
    if not adj:
        return ()
    cur = min(ends or adj, key=lambda p: (p[1], p[0]))
    chain, seen = [cur], {cur}
    while True:
        nxt = [q for q in adj[cur] if q not in seen]
        if not nxt:
            break
        cur = nxt[0]
        chain.append(cur)
        seen.add(cur)
    if len(chain) != len(adj):
        return ("branched", tuple(sorted(adj)))
    simp = [chain[0]]
    for i in range(1, len(chain) - 1):
        a, b, c = simp[-1], chain[i], chain[i + 1]
        if abs((b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])) > 1e-6:
            simp.append(b)
    simp.append(chain[-1])
    return tuple(simp)


def _open_ok(name, pa, pb):
    if name == "portico":
        return abs(pa[1]) < 1e-4 and abs(pb[1]) < 1e-4
    return any(abs(pa[k] - c) < 1e-4 and abs(pb[k] - c) < 1e-4 for k, c in ((0, 6), (0, -6), (2, 0), (2, H)))


def check():
    """Print a health line per piece. True when everything passes."""
    objs = _kit_objects()
    ok = True
    for name, o in objs.items():
        fn, mirror = PIECES[name]
        spec = fn()
        want = {}
        for f, n in zip(spec.f, spec.out):
            raw = [sum(spec.v[i][k] for i in f) / len(f) for k in range(3)]
            c = tuple(round(x + 3e-5, 3) + 0.0 for x in raw)
            want[c] = n
            if mirror:
                want[(round(-raw[0] + 3e-5, 3) + 0.0, c[1], c[2])] = (-n[0], n[1], n[2])
        v, f, s = evaluated(o)
        tri_faces = sum(len(x) == 3 for x in f)
        quads = sum(len(x) == 4 for x in f)
        ngon = sum(len(x) > 4 for x in f)
        tris = sum(len(x) - 2 for x in f)
        edges = {}
        for fi, face in enumerate(f):
            for k in range(len(face)):
                a, b = face[k], face[(k + 1) % len(face)]
                edges.setdefault((min(a, b), max(a, b)), []).append((a, b))
        nonman = sum(len(l) > 2 for l in edges.values())
        wind = sum(len(l) == 2 and l[0] == l[1] for l in edges.values())
        used = {i for face in f for i in face}
        loose = len(v) - len(used)
        keys = {}
        for p in v:
            keys[tuple(round(c, 4) for c in p)] = keys.get(tuple(round(c, 4) for c in p), 0) + 1
        doubles = sum(c - 1 for c in keys.values())
        zero = wrong = nomatch = dup = 0
        seenf = set()
        for face in f:
            pts = [v[i] for i in face]
            n = [0.0, 0.0, 0.0]
            for a in range(len(pts)):
                p, q = pts[a], pts[(a + 1) % len(pts)]
                n[0] += p[1] * q[2] - p[2] * q[1]
                n[1] += p[2] * q[0] - p[0] * q[2]
                n[2] += p[0] * q[1] - p[1] * q[0]
            if _len(n) < 2e-6:
                zero += 1
                continue
            c = tuple(round(sum(p[k] for p in pts) / len(pts) + 3e-5, 3) + 0.0 for k in range(3))
            e = want.get(c)
            if e is None:
                nomatch += 1
            elif _dot(_unit(tuple(n)), e) < .5:
                wrong += 1
            key = tuple(sorted(face))
            dup += key in seenf
            seenf.add(key)
        asym = 0
        if mirror:
            have = {tuple(round(c, 3) for c in p) for p in v}
            asym = sum((round(-p[0], 3) + 0.0, round(p[1], 3), round(p[2], 3)) not in have and
                       (round(-p[0], 3), round(p[1], 3), round(p[2], 3)) not in have for p in v)
        flat = sum(p.use_smooth for p in o.data.polygons)
        mods = [(md.type, md.use_axis[0], md.use_clip, md.use_mirror_merge) for md in o.modifiers]
        tj = sum(1 for (a, b) in edges for i, p in enumerate(v) if i != a and i != b and _on_edge3(p, v[a], v[b], 1e-4) is not None)
        opened = None
        if name in NEW:       # open (boundary) edges may only sit on the module sides / z=0 / z=12, portico only on the wall plane
            opened = sum(1 for (a, b), l in edges.items() if len(l) == 1 and not _open_ok(name, v[a], v[b]))
        bad = ngon or nonman or wind or loose or doubles or zero or wrong or nomatch or dup or asym or flat
        bad = bad or (name in NEW and (tj or opened))
        bad = bad or (mirror and mods != [("MIRROR", True, True, True)]) or (not mirror and mods)
        warn = TRI_TARGET.get(name) and tris > TRI_TARGET[name]
        print("%-18s tris %3d (tri faces %2d, quads %3d) ngons %d nonman %d winding %d loose %d doubles %d zero %d wrongnormal %d "
              "unmatched %d dupfaces %d asym %d smooth %d tjunc %d open %s %s%s" % (name, tris, tri_faces, quads, ngon, nonman, wind, loose, doubles, zero,
                                                                  wrong, nomatch, dup, asym, flat, tj, "-" if opened is None else opened,
                                                                  "FAIL" if bad else "ok",
                                                                  "  (over target %d)" % TRI_TARGET[name] if warn else ""))
        ok = ok and not bad
    for group in (["wall_panel", "window_bay", "window_pair", "window_wide", "service_door", "deck_bay", "deck_entry", "fire_door",
                   "entry_bay", "civic_window"], ["storefront_bay", "door_bay"]):
        gok = True
        for side in (-6, 6):
            ref = _profile(objs[group[0]], side)
            for g in group[1:]:
                same = _profile(objs[g], side) == ref
                if not same:
                    print("EDGE MISMATCH x=%+d  %s vs %s" % (side, group[0], g))
                    ok = gok = False
        print(("edge profiles x=+-6 match: %s" % ", ".join(group)) if gok else "edge profile mismatches in group")
    print("CHECK", "PASS" if ok else "FAIL")
    return ok


# ---------------------------------------------------------------- render
def _look(sc, bg=(0.66, 0.74, 0.82)):
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    for k, v in (("show_shadows", True), ("shadow_intensity", 0.35), ("show_cavity", False), ("show_object_outline", False)):
        try:
            setattr(sh, k, v)
        except Exception:
            pass
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("KitW")
    w.color = bg
    sc.world = w
    sc.render.film_transparent = False


def _inst(sc, obj, loc=(0, 0, 0), rot=0.0):
    c = obj.copy()
    c.location = loc
    c.rotation_euler = (0, 0, math.radians(rot))
    sc.collection.objects.link(c)
    return c


def _shot(sc, path, w, h):
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.filepath = path
    sc.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True, scene=sc.name)


def _cleanup(sc):
    for o in list(sc.objects):
        d = o.data
        bpy.data.objects.remove(o)
        if d and getattr(d, "users", 1) == 0 and isinstance(d, bpy.types.Curve):
            bpy.data.curves.remove(d)
    bpy.data.scenes.remove(sc)


def _contact_sheet(outdir, objs, tile=520, cols=6):
    import numpy as np
    tiles = []
    for name, o in objs.items():
        sc = bpy.data.scenes.new("kt_" + name)
        _look(sc)
        _inst(sc, o)
        right = name.endswith("right") or "_right_" in name
        dirv = Vector((1 if right else -1, -1, .6 if name.startswith(("corner", "pier", "parapet", "roof")) else .5))
        if name == "roof_tile":
            dirv = Vector((-.4, -.6, 1.4))
        dirv.normalize()
        dg = bpy.context.evaluated_depsgraph_get()
        v, _, _ = evaluated(o)
        q = (-dirv).to_track_quat("-Z", "Y")
        rx, ry = q @ Vector((1, 0, 0)), q @ Vector((0, 1, 0))
        us = [Vector(p).dot(rx) for p in v]
        vs = [Vector(p).dot(ry) for p in v]
        uc, vc = (min(us) + max(us)) / 2, (min(vs) + max(vs)) / 2
        span = max(max(us) - min(us), max(vs) - min(vs)) * 1.12 + 1
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = span
        cam.data.clip_end = 1000
        sc.collection.objects.link(cam)
        sc.camera = cam
        cam.rotation_euler = q.to_euler()
        cam.location = rx * uc + ry * vc + dirv * 100
        cu = bpy.data.curves.new("lbl", "FONT")
        cu.body = name
        cu.align_x = "CENTER"
        cu.size = span * .06
        lm = bpy.data.materials.get("Kit_label") or bpy.data.materials.new("Kit_label")
        lm.diffuse_color = (0.02, 0.02, 0.02, 1)
        cu.materials.append(lm)
        t = bpy.data.objects.new("lbl", cu)
        sc.collection.objects.link(t)
        t.rotation_euler = q.to_euler()
        t.location = rx * uc + ry * (vc - span * .5 + span * .06) - dirv * 0
        t.location += dirv * 50
        _shot(sc, os.path.join(outdir, "tile_%s.png" % name), tile, tile)
        _cleanup(sc)
        img = bpy.data.images.load(os.path.join(outdir, "tile_%s.png" % name))
        img.colorspace_settings.name = "Non-Color"
        a = np.empty(tile * tile * 4, np.float32)
        img.pixels.foreach_get(a)
        tiles.append(a.reshape(tile, tile, 4))
        bpy.data.images.remove(img)
    rows = (len(tiles) + cols - 1) // cols
    big = np.ones((rows * tile, cols * tile, 4), np.float32)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        y0 = (rows - 1 - r) * tile
        big[y0:y0 + tile, c * tile:(c + 1) * tile] = t
    img = bpy.data.images.new("kit_sheet", cols * tile, rows * tile, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(big.ravel())
    img.filepath_raw = os.path.join(outdir, "kit_sheet.png")
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    return os.path.join(outdir, "kit_sheet.png")


def assembly(sc, objs):
    """3 modules wide, 3 floors, 2 modules deep test building with corners, cornice, awnings and roof."""
    I = lambda name, x, y, z, rot=0: _inst(sc, objs[name], (x, y, z), rot)
    xc = [Q + 6, Q + 18, Q + 30]
    yc = [Q + 6, Q + 18]
    XR, YB = Q + 36 + Q, Q + 24 + Q
    floors = [
        ["storefront_bay", "door_bay", "storefront_bay"],
        ["window_bay", "window_pair", "window_bay"],
        ["window_pair", "window_bay", "window_pair"],
    ]
    for fl, row in enumerate(floors):
        z = fl * 12
        for x, nm in zip(xc, row):
            I(nm, x, 0, z)
        for y in yc:
            side = ("wall_panel" if y == yc[0] else "service_door") if fl == 0 else "window_bay"
            I(side, 0, y, z, -90)
            I("wall_panel" if fl == 0 else "window_bay", XR, y, z, 90)
        for x in xc:
            I("wall_blank", x, YB, z, 180)
        cn = "corner_ground" if fl == 0 else "corner_upper"
        I(cn, 0, 0, z, 0)
        I(cn, XR, 0, z, 90)
        I(cn, XR, YB, z, 180)
        I(cn, 0, YB, z, 270)
    for x in (xc[0], xc[2]):
        I("awning", x, 0, 0)
    z = 36
    for x in xc:
        I("parapet_cornice", x, 0, z)
        I("parapet_plain", x, YB, z, 180)
        for y in yc:
            pass
    for y in yc:
        I("parapet_plain", 0, y, z, -90)
        I("parapet_plain", XR, y, z, 90)
    for (x, y, r) in ((0, 0, 0), (XR, 0, 90), (XR, YB, 180), (0, YB, 270)):
        I("parapet_corner", x, y, z, r)
    for x in xc:
        for y in yc:
            I("roof_tile", x, y, z)
    I("roof_unit", xc[0], yc[1], z, 90)
    I("roof_unit", xc[2], yc[1], z)
    I("roof_hatch", xc[1], yc[1] + 1, z)
    g = bpy.data.meshes.new("ground")
    g.from_pydata([(-60, -60, -.05), (100, -60, -.05), (100, 90, -.05), (-60, 90, -.05)], [], [(0, 1, 2, 3)])
    gm = bpy.data.materials.get("Kit_ground") or bpy.data.materials.new("Kit_ground")
    gm.diffuse_color = (0.42, 0.42, 0.40, 1)
    g.materials.append(gm)
    sc.collection.objects.link(bpy.data.objects.new("ground", g))
    st = bpy.data.meshes.new("street")
    st.from_pydata([(-60, -40, -.03), (100, -40, -.03), (100, -12, -.03), (-60, -12, -.03)], [], [(0, 1, 2, 3)])
    sm = bpy.data.materials.get("Kit_street") or bpy.data.materials.new("Kit_street")
    sm.diffuse_color = (0.16, 0.16, 0.17, 1)
    st.materials.append(sm)
    sc.collection.objects.link(bpy.data.objects.new("street", st))


def _cam(sc, loc, target, lens=35):
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = lens
    cam.data.clip_end = 2000
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


def render_all(outdir):
    os.makedirs(outdir, exist_ok=True)
    objs = _kit_objects()
    paths = [_contact_sheet(outdir, objs)]
    shots = {"asm_front34": ((-34, -62, 36), (20, 6, 17), 35), "asm_right34": ((72, -40, 26), (19, 8, 14), 35),
             "asm_street": ((-4, -34, 7), (14, 0, 9), 30), "asm_cornice": ((8, -14, 40), (8, 0, 34), 40)}
    for nm, (loc, tgt, lens) in shots.items():
        sc = bpy.data.scenes.new("asm_" + nm)
        _look(sc)
        assembly(sc, objs)
        _cam(sc, loc, tgt, lens)
        _shot(sc, os.path.join(outdir, nm + ".png"), 1600, 1000)
        for o in list(sc.objects):
            if o.name.startswith(("ground", "street")):
                m = o.data
                bpy.data.objects.remove(o)
                bpy.data.meshes.remove(m)
        _cleanup(sc)
        paths.append(os.path.join(outdir, nm + ".png"))
    return paths


def main(argv=None):
    argv = sys.argv[sys.argv.index("--") + 1:] if argv is None and "--" in sys.argv else (argv or [])
    objs = build_all()
    print("built %d pieces" % len(objs))
    ok = True
    if "--check" in argv:
        ok = check()
    if "--json" in argv:
        print("json:", export_json(argv[argv.index("--json") + 1]))
    if "--render" in argv:
        for p in render_all(argv[argv.index("--render") + 1]):
            print("render:", p)
    return ok


if __name__ == "__main__":
    main()
