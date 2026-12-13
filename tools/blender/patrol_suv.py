"""Forge Vanguard patrol SUV, rebuilt from real photos (refs/patrol-suv).

The body is ONE smooth surface: an implicit solid made from the side, front and rear outlines
measured off the photos, with rounded blends between them. Windows, door gaps, lamps, cladding and
arches are then cut INTO that surface in side / front / rear projection, so they follow its curves.

Units: meters. x = forward from the rear axle, y = left/right, z = up from the ground.
Side outlines are typed in photo pixels (refs/patrol-suv/side.jpg) and converted by SX / SZ.
"""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix

WB = 3.025
TIRE_R, TIRE_W, TRACK = 0.378, 0.255, 1.70

# ---------------------------------------------------------------- photo -> meters
def SX(px):
    m = (px - 147.5) / 109.6
    if m < 0:
        return m * 1.08            # the ends sit farther from the camera, so stretch them back
    if m > WB:
        return WB + (m - WB) * 1.14
    return m

def SZ(py):
    return (334.5 - py) / 107.0

def SP(pts):
    return [(SX(a), SZ(b)) for a, b in pts]

def curve(pts, sigma):
    """Smooth 1D curve through points: dense linear sampling + gaussian blur."""
    pts = sorted(pts)
    xs = np.array([p[0] for p in pts]); ys = np.array([p[1] for p in pts])
    g = np.linspace(xs[0] - 4 * sigma, xs[-1] + 4 * sigma, 6000)
    s0 = (ys[1] - ys[0]) / (xs[1] - xs[0]); s1 = (ys[-1] - ys[-2]) / (xs[-1] - xs[-2])
    v = np.interp(g, xs, ys)
    v = np.where(g < xs[0], ys[0] + (g - xs[0]) * s0, v)
    v = np.where(g > xs[-1], ys[-1] + (g - xs[-1]) * s1, v)
    d = g[1] - g[0]; n = int(3 * sigma / d) + 1
    k = np.exp(-0.5 * (np.arange(-n, n + 1) * d / sigma) ** 2); k /= k.sum()
    v = np.convolve(np.pad(v, n, mode="edge"), k, "valid")
    return lambda q: np.interp(q, g, v)

# ---------------------------------------------------------------- outlines from the photos
TOP = curve(SP([(60, 161), (80, 158), (100, 155.5), (140, 152), (200, 150), (260, 149.5), (295, 151), (318, 154.5),
                (338, 161), (380, 184.5), (419, 206.8), (430, 206.2), (455, 206.4), (480, 208), (500, 210.5), (520, 214.5),
                (535, 219.5), (550, 227), (570, 240)]), 0.035)
REAR = curve([(SZ(b), SX(a)) for a, b in [(86, 150), (78, 160), (66, 178), (52, 196), (42, 205), (39, 215), (37.5, 235),
                                         (36, 255), (33, 264), (32, 275), (34, 288), (42, 298), (56, 306)]], 0.022)
FRONT = curve([(SZ(b), SX(a)) for a, b in [(530, 212), (541, 221), (547, 230), (552, 241), (557, 252), (560.5, 264), (562, 280),
                                          (560, 294), (553, 305), (538, 314)]], 0.022)
SIDE = curve([(0.10, .86), (0.20, .915), (0.32, .95), (0.46, .968), (0.62, .974), (0.80, .970), (0.92, .958), (1.00, .938),
              (1.08, .915), (1.15, .893), (1.22, .866), (1.35, .812), (1.50, .742), (1.62, .680), (1.75, .60)], 0.028)
PLAN = curve([(-1.4, -.150), (-1.1, -.070), (-.8, -.030), (-.4, -.008), (0, 0), (3.0, 0), (3.3, -.012), (3.6, -.055), (3.9, -.130), (4.2, -.25)], 0.10)
CROWN = curve([(-1.3, .070), (0, .055), (1.5, .060), (2.0, .085), (2.4, .085), (2.6, .050), (3.2, .055), (3.9, .075)], 0.10)
FILLET = curve([(-1.3, .16), (1.5, .16), (2.3, .07), (2.6, .085), (3.9, .12)], 0.12)
BOTTOM = 0.235

def smax(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.maximum(a, b) + h * h * k * 0.25

def field(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    side = y - (SIDE(z) + PLAN(x))
    # soft shoulder crease below the windows and a light hollow along the lower doors
    side = side + 0.016 * np.exp(-((z - 0.70) / 0.12) ** 2) * np.exp(-((x - 1.5) / 1.0) ** 4)
    top = (z - (TOP(x) - CROWN(x) * (y / 0.75) ** 2)) * 0.93
    bow_f = 0.30 * (y / 0.95) ** 2.6
    bow_r = 0.15 * (y / 0.95) ** 2.4
    front = x - (FRONT(z) - bow_f)
    rear = (REAR(z) + bow_r) - x
    f = smax(side, top, FILLET(x))
    ends = np.maximum(front, rear)
    f = smax(f, ends, 0.11)
    return smax(f, BOTTOM - z, 0.06)

def grad(p, e=6e-3):
    g = np.zeros_like(p)
    for i in range(3):
        d = np.zeros(3); d[i] = e
        g[..., i] = field(p + d) - field(p - d)
    return g / np.maximum(np.linalg.norm(g, axis=-1, keepdims=True), 1e-9)

def shell_grid(nx=70, nr=38, ncap=13):
    """Half body (y >= 0): rays out of an axis inside the car, hemispheres at both ends."""
    xa, xb, zc = -0.35, 3.15, 0.72
    rows = []
    for i in range(ncap):
        rows.append((xa, -math.cos(0.5 * math.pi * i / ncap), math.sin(0.5 * math.pi * i / ncap)))
    for i in range(nx + 1):
        rows.append((xa + (xb - xa) * i / nx, 0.0, 1.0))
    for i in range(ncap - 1, -1, -1):
        rows.append((xb, math.cos(0.5 * math.pi * i / ncap), math.sin(0.5 * math.pi * i / ncap)))
    org, dr = [], []
    for ax, dx, rad in rows:
        for j in range(nr + 1):
            t = math.pi * j / nr                 # straight down -> side -> straight up
            # even out spacing: more rays toward the side and roof corner
            org.append((ax, 0, zc)); dr.append((dx, rad * math.sin(t), -rad * math.cos(t)))
    org, dr = np.array(org, float), np.array(dr, float)
    lo, hi = np.zeros(len(org)), np.full(len(org), 2.2)
    for _ in range(34):
        mid = (lo + hi) / 2
        inside = field(org + dr * mid[:, None]) < 0
        lo, hi = np.where(inside, mid, lo), np.where(inside, hi, mid)
    return org + dr * lo[:, None], len(rows), nr + 1

# ---------------------------------------------------------------- cutting in projection
AX = {"side": (0, 2), "end": (1, 2), "plan": (0, 1)}
NORMAL = {"side": Vector((0, 1, 0)), "end": Vector((1, 0, 0)), "plan": Vector((0, 0, 1))}

def in_poly(u, v, poly):
    c = False; n = len(poly)
    for i in range(n):
        (x1, y1), (x2, y2) = poly[i], poly[(i + 1) % n]
        if (y1 > v) != (y2 > v) and u < (x2 - x1) * (v - y1) / (y2 - y1) + x1:
            c = not c
    return c

def cut(bm, lay, poly, view, tag, where, only=None):
    """Cut poly's outline into the faces passing where(center, normal), tag what's inside."""
    a, b = AX[view]; d = NORMAL[view]; n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        eu, ev = q[0] - p[0], q[1] - p[1]
        L = math.hypot(eu, ev)
        if L < 1e-6:
            continue
        co = [0, 0, 0]; co[a], co[b] = p
        e = [0, 0, 0]; e[a], e[b] = eu / L, ev / L
        no = Vector(e).cross(d)
        geo = []
        for f in bm.faces:
            ss = [((v.co[a] - p[0]) * eu + (v.co[b] - p[1]) * ev) / L for v in f.verts]
            if max(ss) < -1e-4 or min(ss) > L + 1e-4:
                continue
            dd = [(v.co - Vector(co)).dot(no) for v in f.verts]
            if min(dd) > -1e-5 or max(dd) < 1e-5:
                continue
            if where(f.calc_center_median(), f.normal):
                geo.append(f)
        if geo:
            es = {e_ for f in geo for e_ in f.edges}; vs = {v for f in geo for v in f.verts}
            bmesh.ops.bisect_plane(bm, geom=list(vs) + list(es) + geo, dist=2e-5, plane_co=co, plane_no=no)
    for f in bm.faces:
        c = f.calc_center_median()
        if (only is None or f[lay] in only) and where(c, f.normal) and in_poly(c[a], c[b], poly):
            f[lay] = tag

def stroke(pts, w):
    out = []
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        L = math.hypot(x2 - x1, y2 - y1); nx, ny = -(y2 - y1) / L * w / 2, (x2 - x1) / L * w / 2
        ex, ey = (x2 - x1) / L * w * .3, (y2 - y1) / L * w * .3
        out.append([(x1 - ex + nx, y1 - ey + ny), (x2 + ex + nx, y2 + ey + ny), (x2 + ex - nx, y2 + ey - ny), (x1 - ex - nx, y1 - ey - ny)])
    return out

def circle(cx, cz, r, n=40):
    return [(cx + r * math.cos(2 * math.pi * i / n), cz + r * math.sin(2 * math.pi * i / n)) for i in range(n)]

def smooth_poly(pts, r=0.02, n=3):
    """Round polygon corners a little."""
    out = []; m = len(pts)
    for i in range(m):
        p0, p, p1 = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[(i + 1) % m])
        a = p + (p0 - p).normalized() * min(r, (p0 - p).length * .45)
        b = p + (p1 - p).normalized() * min(r, (p1 - p).length * .45)
        for k in range(n + 1):
            t = k / n
            q = a * (1 - t) ** 2 + p * 2 * t * (1 - t) + b * t ** 2
            out.append((q.x, q.y))
    return out

T = {n: i for i, n in enumerate(["Paint", "Gap", "Glass", "Trim", "Flare", "Well", "Open", "HeadLens", "TailLens", "Grille", "Vent", "Skid", "Plastic"])}

def is_side(c, n): return abs(n.y) > abs(n.x) * 0.9 and n.z < 0.80 and c.y > 0.3
def is_sidebody(c, n): return c.y > 0.45 and abs(n.y) > 0.35
def is_front(c, n): return c.x > 3.2 and n.x > 0.15
def is_rear(c, n): return c.x < -0.45 and n.x < -0.12
def is_wind(c, n): return 1.55 < c.x < 2.62 and n.z > 0.45

def cut_features(bm, lay):
    G = 0.011
    # door and panel gaps (side view, photo pixels)
    for line in ([(411, 209), (414.5, 224), (412, 260), (409, 291), (409, 303)],
                 [(285, 160), (284, 205), (286, 232), (286, 303)],
                 [(337, 157.6), (200, 157.6), (186, 168), (170, 184), (161, 198), (159.5, 212), (161.5, 226), (165, 240)],
                 [(205, 303.5), (409, 303.5)]):
        for q in stroke(SP(line), G):
            cut(bm, lay, q, "side", T["Gap"], is_sidebody)
    # fuel door
    fd = smooth_poly(SP([(112, 209), (130, 209), (130, 226), (112, 226)]), .03, 4)
    for q in stroke(fd + fd[:1], .006):
        cut(bm, lay, q, "side", T["Gap"], is_sidebody)
    # black pillars: windshield pillar and the wrap between quarter glass and rear glass
    cut(bm, lay, SP([(330, 150), (345, 150), (432, 209), (398, 209.2), (376, 187), (343, 164.5), (330, 160.3)]), "side", T["Plastic"],
        lambda c, n: c.y > .45 and c.z > 1.17)
    cut(bm, lay, SP([(96, 162.6), (80, 163.5), (30, 197.8), (70, 197.8)]), "side", T["Glass"], lambda c, n: c.y > .50 and c.x < -.3)
    # side glass
    cut(bm, lay, SP([(268, 160.3), (291, 160.3), (294, 205.3), (268, 203.6)]), "side", T["Plastic"], is_sidebody)
    for poly in ([(287, 160.6), (333, 160.6), (343, 165), (356, 173), (376, 187.5), (402, 208.6), (382, 208.6), (291, 204.8)],
                 [(205, 160.6), (272, 160.6), (272.8, 203.2), (186, 200), (179, 196.5), (180, 189), (192, 173)],
                 [(88, 164.5), (96, 163), (172, 162.2), (160, 173.5), (141, 187.5), (126, 196), (118, 198), (57, 197.6), (64, 189), (76, 176)]):
        cut(bm, lay, smooth_poly(SP(poly), .022), "side", T["Glass"], is_sidebody)
    # windshield (front view) and the dark band around it
    wb, wt = SZ(206), SZ(163.5)
    cut(bm, lay, [(-.1, wb - .045), (.83, wb - .045), (.85, wb - .01), (.635, wt + .022), (-.1, wt + .035)], "end", T["Plastic"], is_wind)
    cut(bm, lay, smooth_poly([(-.1, wb), (.785, wb - .004), (.585, wt - .004), (-.1, wt + .012)], .03), "end", T["Glass"], is_wind)
    # hood shut line
    for q in stroke([(0.0, 1.018), (.45, 1.016), (.62, 1.018)], .010):
        cut(bm, lay, q, "end", T["Gap"], is_front)
    for q in stroke([(SX(531), .655), (SX(505), .745), (SX(470), .80), (SX(430), .825), (SX(420), .80)], .009):
        cut(bm, lay, q, "plan", T["Gap"], lambda c, n: n.z > .55 and c.x > 2.5)
    # rear: gate line, glass, applique
    for q in stroke([(.0, .60), (.66, .60), (.735, .635), (.755, .70), (.76, 1.17)], G):
        cut(bm, lay, q, "end", T["Gap"], is_rear)
    cut(bm, lay, smooth_poly([(-.1, 1.245), (.60, 1.250), (.765, 1.277), (.745, 1.32), (.60, 1.585), (-.1, 1.60)], .03), "end", T["Glass"], is_rear)
    cut(bm, lay, [(-.1, 1.085), (.45, 1.085), (.50, 1.10), (.765, 1.10), (.765, 1.16), (-.1, 1.16)], "end", T["Plastic"], is_rear)
    # tail lamps wrap the corner: one outline per view
    cut(bm, lay, smooth_poly([(.735, 1.17), (1.1, 1.175), (1.1, .90), (.80, .90), (.745, .93)], .015), "end", T["TailLens"],
        lambda c, n: is_rear(c, n) and abs(n.x) >= abs(n.y) * .6)
    cut(bm, lay, smooth_poly(SP([(20, 208.8), (82, 208.8), (80.5, 213), (64, 222.5), (54, 235), (46, 238.2), (20, 238.2)]), .015), "side", T["TailLens"],
        lambda c, n: c.x < -.45 and abs(n.y) > .35 and c.y > .6)
    # head lamps wrap too
    cut(bm, lay, smooth_poly([(.485, 1.004), (.70, 1.012), (1.1, 1.012), (1.1, .868), (.86, .868), (.59, .862)], .012), "end", T["HeadLens"],
        lambda c, n: is_front(c, n) and abs(n.x) >= abs(n.y) * .6)
    cut(bm, lay, smooth_poly(SP([(498.5, 222.5), (522, 226.2), (575, 226.2), (575, 241.6), (534, 241.6), (514, 234)]), .012), "side", T["HeadLens"],
        lambda c, n: c.x > 3.1 and abs(n.y) > .35 and c.y > .55)
    # grille, slot, vents, intake, skid plate
    cut(bm, lay, smooth_poly([(-.1, .995), (.452, .995), (.560, .850), (.515, .795), (.385, .705), (-.1, .705)], .02), "end", T["Grille"], is_front)
    cut(bm, lay, smooth_poly([(-.1, .652), (.395, .652), (.370, .600), (-.1, .600)], .012), "end", T["Vent"], is_front)
    cut(bm, lay, smooth_poly([(.64, .692), (.870, .692), (.870, .530), (.645, .530), (.535, .588), (.545, .655)], .02), "end", T["Vent"], is_front)
    cut(bm, lay, smooth_poly([(-.1, .492), (.50, .492), (.60, .39), (.55, .345), (-.1, .345)], .02), "end", T["Vent"], lambda c, n: c.x > 3.3 and n.x > 0)
    keep = {T["Paint"], T["Gap"]}
    cut(bm, lay, [(-.1, .345), (.55, .345), (.52, .262), (-.1, .262)], "end", T["Skid"], lambda c, n: c.x > 3.3 and n.x > -.2, keep)
    cut(bm, lay, [(-.1, .10), (-.1, .262), (.52, .262), (.55, .345), (.60, .39), (1.2, .39), (1.2, .10)], "end", T["Trim"], lambda c, n: c.x > 3.3, keep)
    # lower cladding: rear bumper, sills, front corner
    cut(bm, lay, SP([(0, 264.5), (44, 266.5), (58, 274.5), (72, 279), (110, 280.5), (110, 340), (0, 340)]), "side", T["Trim"], lambda c, n: c.x < .1 and c.y > .80, keep)
    cut(bm, lay, [(-.1, .54), (.62, .54), (.69, .555), (.75, .595), (.80, .650), (.80, 0), (-.1, 0)], "end", T["Trim"], lambda c, n: c.x < -.45, keep)
    cut(bm, lay, SP([(196, 285), (212, 284.6), (222, 282.4), (232, 279.8), (244, 278.4), (262, 278.2), (300, 279.4), (340, 281.6), (368, 284), (384, 287), (398, 289.8), (440, 290.5), (440, 340), (196, 340)]),
        "side", T["Trim"], is_sidebody)
    cut(bm, lay, SP([(530, 294.5), (600, 294.5), (600, 340), (530, 340)]), "side", T["Trim"], lambda c, n: c.x > 3.3 and n.y > .25, keep)
    for f in bm.faces:
        if f.normal.z < -.55 and f[lay] not in (T["Skid"], T["Vent"]):
            f[lay] = T["Trim"]
    # arches: flare ring, then the opening
    for ax in (0.0, WB):
        cut(bm, lay, circle(ax, TIRE_R, .565), "side", T["Flare"], is_sidebody)
        cut(bm, lay, circle(ax, TIRE_R, .495), "side", T["Well"], is_sidebody)
        cut(bm, lay, [(ax - .480, -.1), (ax + .480, -.1), (ax + .480, .32), (ax - .480, .32)], "side", T["Open"], lambda c, n: c.y > .42 and c.z < .5)
        cut(bm, lay, [(ax - .480, .46), (ax + .480, .46), (ax + .480, 1.2), (ax - .480, 1.2)], "plan", T["Open"], lambda c, n: n.z < -.2 and c.z < .34)

# depth along the surface normal, and the material each region ends up with
DEPTH = {"Gap": -.016, "Glass": -.010, "Plastic": -.004, "Trim": .010, "Flare": .030, "HeadLens": -.003, "TailLens": .006,
         "Grille": -.045, "Vent": -.055, "Skid": .012}
MATERIAL = {"Gap": "Trim", "Plastic": "Gloss", "Flare": "Trim", "Well": "Trim", "Vent": "Trim"}

def push_region(bm, lay, tag, depth, wall_tag, well=False):
    faces = [f for f in bm.faces if f[lay] == tag]
    if not faces:
        return
    fs = set(faces); vs = {v for f in faces for v in f.verts}
    P = np.array([v.co[:] for v in vs]); N = grad(P)
    m = {}
    for v, p, n in zip(vs, P, N):
        q = Vector((p[0], .46, p[2])) if well else Vector(p) + Vector(n) * depth
        if abs(p[1]) < 1e-5:
            q.y = 0.0
        m[v] = bm.verts.new(q)
    walls = []
    for f in faces:
        for l in f.loops:
            e = l.edge
            if any(g not in fs for g in e.link_faces) or len(e.link_faces) == 1:
                a, b = l.vert, l.link_loop_next.vert
                if abs(a.co.y) < 1e-5 and abs(b.co.y) < 1e-5:
                    continue
                walls.append((a, b))
    for f in faces:
        g = bm.faces.new([m[v] for v in f.verts]); g[lay] = tag; g.smooth = True
    bmesh.ops.delete(bm, geom=faces, context="FACES_ONLY")
    for a, b in walls:
        if a.is_valid and b.is_valid:
            try:
                g = bm.faces.new([a, b, m[b], m[a]]); g[lay] = wall_tag; g.smooth = False
            except ValueError:
                pass

# ---------------------------------------------------------------- materials
MATS = {"Paint": ((.86, .87, .88), 0, .22), "Glass": ((.012, .015, .018), 0, .04), "Trim": ((.022, .022, .024), 0, .55),
        "Gloss": ((.008, .008, .009), 0, .30), "HeadLens": ((.045, .048, .052), .1, .06), "TailLens": ((.30, .004, .006), 0, .10),
        "Grille": ((.012, .012, .013), 0, .4), "Skid": ((.16, .16, .165), .3, .45), "Chrome": ((.75, .75, .77), 1, .12),
        "Rubber": ((.016, .016, .017), 0, .8), "Rim": ((.012, .012, .013), .4, .32), "Interior": ((.02, .02, .022), 0, .8),
        "HeadLight": ((1, .97, .9), 0, .2), "TailLight": ((1, .02, .02), 0, .2), "LightWhite": ((.8, .82, .85), 0, .2),
        "LightAmber": ((.9, .25, .01), 0, .2), "LightRed": ((1, .02, .02), 0, .15), "LightBlue": ((.02, .12, 1), 0, .15)}
GLOW = {"HeadLight": 3, "TailLight": 1.2, "LightRed": 2.2, "LightBlue": 2.2}

def mat(n):
    m = bpy.data.materials.get("PSUV_" + n) or bpy.data.materials.new("PSUV_" + n)
    m.use_nodes = True
    b = next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
    c, me, ro = MATS[n]
    b.inputs["Base Color"].default_value = (*c, 1); b.inputs["Metallic"].default_value = me; b.inputs["Roughness"].default_value = ro
    if n == "Paint":
        b.inputs["Coat Weight"].default_value = .6; b.inputs["Coat Roughness"].default_value = .06
    if n in GLOW:
        b.inputs["Emission Color"].default_value = (*c, 1); b.inputs["Emission Strength"].default_value = GLOW[n]
    m.diffuse_color = (*c, 1)
    return m

COL = None
def collection():
    global COL
    c = bpy.data.collections.get("PatrolSUV")
    if c:
        for o in list(c.objects):
            bpy.data.objects.remove(o, do_unlink=True)
    else:
        c = bpy.data.collections.new("PatrolSUV"); bpy.context.scene.collection.children.link(c)
    COL = c
    return c

def add(name, material, bm, smooth=None):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); COL.objects.link(o); me.materials.append(mat(material))
    if smooth is not None:
        for p in me.polygons:
            p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(smooth))
    return o

def rbox(name, material, size, loc, rot=(0, 0, 0), bevel=.01, seg=2, mirror=False, taper=None):
    """Box with rounded edges. taper(v) may reshape it before it is placed."""
    for s in ((1, -1) if mirror else (1,)):
        bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
            if taper:
                v.co = Vector(taper(v.co))
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=seg, profile=.5, affect="EDGES")
        from mathutils import Euler
        M = Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4()
        bm.transform(M)
        if s < 0:
            bm.transform(Matrix.Scale(-1, 4, (0, 1, 0))); bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        add(name, material, bm, 35)

def lathe(prof, n=40):
    """Spin (radius, y) profile around the y axis."""
    bm = bmesh.new(); rings = []
    for r, y in prof:
        rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / n), y, r * math.sin(2 * math.pi * i / n))) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm

# ---------------------------------------------------------------- parts
def build_body():
    P, R, C = shell_grid()
    bm = bmesh.new(); lay = bm.faces.layers.int.new("tag")
    V = [bm.verts.new(p) for p in P]
    for i in range(R - 1):
        for j in range(C - 1):
            bm.faces.new((V[i * C + j], V[(i + 1) * C + j], V[(i + 1) * C + j + 1], V[i * C + j + 1]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-5)
    for v in bm.verts:
        if abs(v.co.y) < 2e-5:
            v.co.y = 0
    bm.normal_update()
    P = np.array([f.calc_center_median()[:] for f in bm.faces]); N = grad(P)
    flip = [f for f, n in zip(bm.faces, N) if f.normal.dot(Vector(n)) < 0]
    bmesh.ops.reverse_faces(bm, faces=flip); bm.normal_update()
    cut_features(bm, lay)
    for f in bm.faces:
        f.smooth = True                       # real surface normals get set at the end
        c = f.calc_center_median()
        if f[lay] == T["Paint"] and ((c.x < -.4 and c.z < .53) or (c.x > 3.4 and c.z < .30)):
            f[lay] = T["Trim"]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[lay] == T["Open"]], context="FACES")
    push_region(bm, lay, T["Well"], 0, T["Well"], well=True)
    for n, d in DEPTH.items():
        push_region(bm, lay, T[n], d, T["Gap"] if n in ("Gap", "Glass", "HeadLens", "Plastic") else T[n])
    # split by material, mirror, smooth normals from the true surface
    bm.verts.ensure_lookup_table()
    groups = {}
    for name, i in T.items():
        groups.setdefault(MATERIAL.get(name, name), set()).add(i)
    made = {}
    for m, tags in groups.items():
        b2 = bm.copy(); l2 = b2.faces.layers.int.get("tag")
        bmesh.ops.delete(b2, geom=[f for f in b2.faces if f[l2] not in tags], context="FACES")
        if not b2.faces:
            b2.free(); continue
        if m == "Trim":
            bmesh.ops.remove_doubles(b2, verts=b2.verts[:], dist=2e-4)
            bmesh.ops.dissolve_limit(b2, angle_limit=math.radians(3), verts=b2.verts[:], edges=b2.edges[:], delimit={"NORMAL"})
        geo = b2.verts[:] + b2.edges[:] + b2.faces[:]
        r = bmesh.ops.duplicate(b2, geom=geo)["geom"]
        dv = [g for g in r if isinstance(g, bmesh.types.BMVert)]; df = [g for g in r if isinstance(g, bmesh.types.BMFace)]
        for v in dv:
            v.co.y *= -1
        bmesh.ops.reverse_faces(b2, faces=df)
        bmesh.ops.remove_doubles(b2, verts=[v for v in b2.verts if abs(v.co.y) < 1e-4], dist=2e-4)
        o = add(m if m not in ("HeadLens", "TailLens") else m, m, b2)
        me = o.data
        co = np.array([v.co[:] for v in me.vertices]); gn = grad(co); gn[:, 1] *= np.where(co[:, 1] < 0, -1, 1)
        gn[:, 1] = np.abs(gn[:, 1]) * np.sign(np.where(np.abs(co[:, 1]) < 1e-5, 0, co[:, 1]))
        loops = []
        for p in me.polygons:
            for vi in p.vertices:
                n = gn[vi]
                loops.append(tuple(n) if p.use_smooth and np.dot(n, p.normal) > .6 else tuple(p.normal))
        me.normals_split_custom_set(loops)
        made[m] = o
    bm.free()
    return made

def build_wheels():
    tire = [(.235, -.10), (.262, -.122), (.315, -.1275), (.352, -.118), (.372, -.098), (.378, -.06), (.378, .06), (.372, .098), (.352, .118), (.315, .1275), (.262, .122), (.235, .10)]
    for ax in (0, WB):
        for s in (1, -1):
            M = Matrix.Translation((ax, s * TRACK / 2, TIRE_R)) @ Matrix.Rotation(0 if s > 0 else math.pi, 4, "Z")
            b = lathe(tire, 40); b.transform(M); add("Wheel", "Rubber", b, 40)
            # tread grooves
            for gy in (-.05, 0, .05):
                b = lathe([(.3785, gy - .005), (.3795, gy), (.3785, gy + .005)], 40); b.transform(M); add("Wheel", "Trim", b, 40)
            # steel rim: lip, barrel, dished face with five openings
            b = lathe([(.240, .100), (.246, .112), (.236, .114), (.226, .100), (.218, .030), (.214, -.09)], 48); b.transform(M); add("WheelRim", "Rim", b, 35)
            b = bmesh.new(); n = 60
            rad = [(.060, .088), (.092, .084), (.118, .066), (.188, .058), (.222, .078)]
            g = [[b.verts.new((r * math.cos(2 * math.pi * i / n), y, r * math.sin(2 * math.pi * i / n))) for i in range(n)] for r, y in rad]
            for k in range(4):
                for i in range(n):
                    if k == 2 and (i % 12) in (2, 3, 4, 5, 6, 7, 8, 9):
                        continue
                    b.faces.new((g[k][i], g[k][(i + 1) % n], g[k + 1][(i + 1) % n], g[k + 1][i]))
            bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
            if sum(f.normal.y for f in b.faces) < 0:
                bmesh.ops.reverse_faces(b, faces=b.faces[:])
            bmesh.ops.solidify(b, geom=b.faces[:], thickness=.012)
            b.transform(M); add("WheelRim", "Rim", b, 35)
            b = lathe([(.0, .02), (.15, .02), (.20, .0)], 32); b.transform(M); add("WheelRim", "Trim", b, 35)
            b = lathe([(.066, .080), (.064, .104), (.050, .118), (.028, .124), (.0, .125)], 32); b.transform(M); add("HubCap", "Chrome", b, 50)
            for k in range(5):
                a = 2 * math.pi * (k + .5) / 5
                b = lathe([(.011, .08), (.011, .098), (.0, .102)], 8)
                b.transform(M @ Matrix.Translation((.083 * math.cos(a), 0, .083 * math.sin(a)))); add("HubCap", "Chrome", b, 40)

def surf_x(y, z, front=True):
    lo, hi = (2.5, 4.4) if front else (0.0, -1.6)
    for _ in range(40):
        m = (lo + hi) / 2
        if field(np.array([[m, y, z]]))[0] < 0: lo = m
        else: hi = m
    return lo

def surf_y(x, z):
    lo, hi = 0.0, 1.3
    for _ in range(40):
        m = (lo + hi) / 2
        if field(np.array([[x, m, z]]))[0] < 0: lo = m
        else: hi = m
    return lo

def surf_z(x, y):
    lo, hi = .7, 2.2
    for _ in range(40):
        m = (lo + hi) / 2
        if field(np.array([[x, y, m]]))[0] < 0: lo = m
        else: hi = m
    return lo

def ribbon(name, material, pts, w, t, mirror=False):
    """Square bar through 3D points."""
    for s in ((1, -1) if mirror else (1,)):
        bm = bmesh.new(); rings = []
        Q = [Vector((p[0], p[1] * s, p[2])) for p in pts]
        for i, p in enumerate(Q):
            d = (Q[min(i + 1, len(Q) - 1)] - Q[max(i - 1, 0)]).normalized()
            u = d.cross(Vector((0, 0, 1)))
            u = (Vector((0, 1, 0)) - d * d.y).normalized() if abs(d.z) > .8 else u.normalized()
            v = u.cross(d).normalized()
            rings.append([bm.verts.new(p + u * a * w / 2 + v * b * t / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        for a, b in zip(rings, rings[1:]):
            for i in range(4):
                bm.faces.new((a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i]))
        bm.faces.new(rings[0]); bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        add(name, material, bm, 40)

def build_details():
    # grille: diamond mesh sitting in the recess
    poly = [(-.455, .992), (.455, .992), (.556, .85), (.51, .795), (.385, .71), (-.385, .71), (-.51, .795), (-.556, .85)]
    step = .050
    for sgn in (1, -1):
        for k in range(-30, 31):
            run = []
            for i in range(0, 41):
                z = .70 + .30 * i / 40; y = k * step + sgn * (z - .85) * 1.7
                if in_poly(y, z, poly):
                    run.append((surf_x(abs(y), z) - .030, y, z))
            if len(run) > 2:
                ribbon("GrilleMesh", "Gloss", [run[0], run[len(run) // 2], run[-1]], .008, .008)
    rbox("GrilleBadge", "Gloss", (.02, .16, .055), (surf_x(0, .88) - .018, 0, .88), bevel=.009, seg=3)
    # head lamp insides
    for s in (1, -1):
        for y, z, w in ((.665, .945, .075), (.760, .948, .075)):
            b = lathe([(.0, .03), (w * .42, .02), (w * .46, 0)], 20); b.transform(Matrix.Translation((surf_x(y, z) - .006, s * y, z)) @ Matrix.Rotation(-math.pi / 2 + s * .42, 4, "Z") @ Matrix.Scale(.35, 4, (0, 1, 0)))
            add("HeadLight", "HeadLight", b, 40)
        pts = [(surf_x(y, z) + .006, s * y, z) for y, z in ((.505, .992), (.60, .993), (.70, .994), (.80, .993))]
        ribbon("LightWhite", "LightWhite", pts, .008, .010)
        zs = [(SX(q), SZ(r)) for q, r in ((504, 225.2), (509, 226.6), (514, 228.2))]
        ribbon("LightAmber", "LightAmber", [(x, s * (surf_y(x, z) + .004), z) for x, z in zs], .008, .022)
        # fog lamps
        rbox("LightWhite", "LightWhite", (.02, .11, .030), (surf_x(.70, .625) - .046, s * .70, .625), rot=(0, 0, s * .45), bevel=.008)
        # tail lamp inner blocks: white reverse block, bright red bracket
        x = surf_x(.80, 1.03, False)
        ribbon("LightWhite", "LightWhite", [(surf_x(.785, z, False) - .006, s * .785, z) for z in (.95, .99, 1.03, 1.07, 1.10)], .050, .010)
        ribbon("TailLight", "TailLight", [(surf_x(.835, z, False) - .006, s * .835, z) for z in (.93, .98, 1.03, 1.08, 1.135)], .026, .010)
        zs = [(SX(q), SZ(r)) for q, r in ((53, 212.5), (60, 212.2), (67, 211.8), (75, 211.2))]
        ribbon("TailLight", "TailLight", [(a, s * (surf_y(a, z) + .004), z) for a, z in zs], .008, .016)
        rbox("TailLight", "TailLight", (.012, .25, .028), (surf_x(.55, .505, False) - .014, s * .55, .505), rot=(0, 0, s * .12), bevel=.004)
        # mirrors
        mx, mz = SX(378), SZ(197)
        rbox("Mirror", "Gloss", (.15, .215, .150), (mx, s * 1.045, mz), rot=(0, 0, s * .12), bevel=.045, seg=4,
             taper=lambda v: (v.x * (1 - .35 * (v.z > 0)), v.y * (1 - .12 * (v.z < 0)), v.z))
        rbox("Mirror", "Chrome", (.008, .165, .100), (mx - .078, s * 1.045, mz - .005), rot=(0, 0, s * .12), bevel=.003)
        rbox("Mirror", "Gloss", (.09, .20, .045), (mx + .03, s * .925, mz - .062), rot=(s * .10, 0, 0), bevel=.015)
        # door handles
        for px, py in ((185.5, 209), (308, 215.5)):
            x, z = SX(px), SZ(py); y = surf_y(x, z)
            rbox("Handles", "Gloss", (.215, .030, .034), (x, s * (y + .028), z), bevel=.011, seg=3)
            rbox("Handles", "Gloss", (.11, .012, .060), (x + .01, s * (y + .002), z), bevel=.005)
        # mud flap
        rbox("Trim", "Trim", (.02, .24, .20), (WB - .47, s * .84, .25), bevel=.004)
    # spoiler over the rear glass, with the dark side fins
    bm = bmesh.new(); rows = []
    for y in np.linspace(-.585, .585, 17):
        xr = SX(93); zt = surf_z(xr, abs(y)) + .006
        tip = SX(67) + .13 * (abs(y) / .60) ** 3
        zt2 = surf_z(SX(88), abs(y) * .97) - .022 - .025 * (abs(y) / .60) ** 2
        rows.append([bm.verts.new(p) for p in ((xr, y, zt), ((xr + tip) / 2, y, (zt + zt2) / 2 + .010), (tip, y, zt2), (tip + .01, y, zt2 - .022), (xr, y, zt - .075))])
    for a, b in zip(rows, rows[1:]):
        for i in range(5):
            bm.faces.new((a[i], a[(i + 1) % 5], b[(i + 1) % 5], b[i]))
    bm.faces.new(rows[0]); bm.faces.new(rows[-1]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    add("Paint", "Paint", bm, 40)
    # shark fin, wiper, hitch, plate bracket, exhaust
    rbox("Antenna", "Gloss", (.17, .055, .07), (SX(120), 0, TOP(SX(120)) + .025), bevel=.012, taper=lambda v: (v.x * (1 if v.z < 0 else .3) - (.03 if v.z > 0 else 0), v.y * (1 if v.z < 0 else .3), v.z))
    ribbon("Trim", "Trim", [(surf_x(.02, 1.265, False) - .012, .02, 1.275), (surf_x(.25, 1.30, False) - .016, .25, 1.31)], .022, .012)
    rbox("Trim", "Trim", (.08, .075, .075), (surf_x(0, .42, False) - .02, 0, .40), bevel=.008)
    rbox("PlateMount", "Trim", (.03, .33, .16), (surf_x(0, .50) + .014, 0, .50), bevel=.008)
    for s in (1, -1):
        b = lathe([(.030, -.09), (.034, -.09), (.034, .09), (.030, .09)], 16)
        b.transform(Matrix.Translation((surf_x(.5, .30, False) + .05, s * .62, .255)) @ Matrix.Rotation(math.pi / 2, 4, "Z")); add("Chrome", "Chrome", b, 40)
    for y in (-.56, -.34, -.12, .12, .34, .56):
        ribbon("Trim", "Trim", [(surf_x(abs(y) * .9, .36) - .02, y * .9, .33), (surf_x(abs(y) * .9, .47) - .02, y * .9, .48)], .012, .012)
    for z in (.37, .43):
        ribbon("Trim", "Trim", [(surf_x(abs(y), z) - .018, y, z) for y in np.linspace(-.53, .53, 11)], .012, .012)
    # interior: floor, dash, seats, partition, wheel
    rbox("Interior", "Interior", (2.9, 1.5, .10), (1.15, 0, .55), bevel=.02)
    rbox("Interior", "Interior", (.45, 1.46, .28), (2.10, 0, 1.02), bevel=.06, seg=3)
    for y in (-.38, .38):
        rbox("Interior", "Interior", (.50, .50, .16), (1.45, y, .72), bevel=.05, seg=3)
        rbox("Interior", "Interior", (.15, .48, .62), (1.16, y, 1.05), rot=(0, -.28, 0), bevel=.05, seg=3)
        rbox("Interior", "Interior", (.09, .25, .17), (1.03, y, 1.41), rot=(0, -.2, 0), bevel=.035, seg=3)
    rbox("Interior", "Interior", (.50, 1.35, .16), (.45, 0, .74), bevel=.05, seg=3)
    rbox("Interior", "Interior", (.15, 1.35, .58), (.16, 0, 1.05), rot=(0, -.28, 0), bevel=.05, seg=3)
    b = bmesh.new()
    n, k, R_, r_ = 24, 8, .185, .016
    g = [[b.verts.new(((R_ + r_ * math.cos(q)) * math.cos(p), (R_ + r_ * math.cos(q)) * math.sin(p), r_ * math.sin(q))) for q in np.linspace(0, 2 * math.pi, k, False)] for p in np.linspace(0, 2 * math.pi, n, False)]
    for i in range(n):
        for j in range(k):
            b.faces.new((g[i][j], g[(i + 1) % n][j], g[(i + 1) % n][(j + 1) % k], g[i][(j + 1) % k]))
    b.transform(Matrix.Translation((1.83, .38, 1.06)) @ Matrix.Rotation(-1.15, 4, "Y")); add("Interior", "Interior", b, 60)

def build_police():
    x = SX(276); z0 = TOP(x) + .035
    rbox("Lightbar", "Trim", (.27, 1.16, .022), (x, 0, z0), bevel=.008)
    for s in (1, -1):
        rbox("Lightbar", "Trim", (.10, .05, .07), (x, s * .50, z0 - .03), bevel=.01)
    # 10 lens blocks: driver side red, passenger blue, dark dividers between
    n = 10; w = 1.14 / n
    for i in range(n):
        y = -.57 + w * (i + .5); role = "LightBlue" if y < 0 else "LightRed"
        end = i in (0, n - 1)
        rbox(role, role, (.25 if not end else .20, w - .010, .052), (x, y, z0 + .038), bevel=.012)
    rbox("Lightbar", "Gloss", (.255, 1.15, .010), (x, 0, z0 + .069), bevel=.004)
    # spotlight on the driver pillar
    b = lathe([(.0, .062), (.070, .058), (.080, .045), (.074, .0), (.045, -.05), (.0, -.06)], 24)
    b.transform(Matrix.Translation((SX(402), .915, SZ(191))) @ Matrix.Rotation(-math.pi / 2, 4, "Z")); add("Spotlight", "Chrome", b, 40)
    ribbon("Spotlight", "Trim", [(SX(402), .90, SZ(199)), (SX(402) - .02, .83, SZ(204))], .025, .025)
    # hidden lights: grille, rear glass, applique
    for s, role in ((1, "LightRed"), (-1, "LightBlue")):
        rbox(role, role, (.014, .085, .022), (surf_x(.23, .93) - .012, s * .23, .93), bevel=.004)
        rbox(role, role, (.012, .15, .020), (surf_x(.20, 1.52, False) - .006, s * .20, 1.52), rot=(0, -.65, 0), bevel=.003)
    for s, role in ((1, "LightBlue"), (-1, "LightRed")):
        rbox(role, role, (.014, .14, .026), (surf_x(.28, 1.123, False) - .006, s * .28, 1.123), bevel=.004)

def build_all():
    collection()
    build_body(); build_wheels(); build_details(); build_police()
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in COL.objects)
    return tris

# ---------------------------------------------------------------- review renders
def look_at(cam, eye, tgt, lens):
    cam.location = eye; cam.data.lens = lens
    cam.rotation_euler = (Vector(tgt) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()

VIEWS = {  # matched to the photos
    "cu_front": ((6.6, -2.6, .95), (3.45, -.35, .68), 70), "cu_rear": ((-3.9, 2.6, 1.75), (-.75, .45, 1.22), 70),
    "side": ((1.45, -19.0, 1.25), (1.45, 0, .86), 118), "rear": ((-12.5, 0, 1.45), (0, 0, .88), 115),
    "front": ((16.0, 0, 1.35), (3, 0, .88), 125), "front_corner": ((8.2, -5.2, 1.55), (1.75, -.1, .80), 62),
    "rear_corner": ((-4.9, 4.7, 1.75), (1.0, .1, .82), 48)}

def stage():
    s = bpy.context.scene
    for n in ("Cube", "Light", "Camera"):
        o = bpy.data.objects.get(n)
        if o and n == "Cube":
            bpy.data.objects.remove(o, do_unlink=True)
    cam = bpy.data.objects.get("PSUV_Cam")
    if not cam:
        cam = bpy.data.objects.new("PSUV_Cam", bpy.data.cameras.new("PSUV_Cam")); s.collection.objects.link(cam)
        me = bpy.data.meshes.new("PSUV_Ground"); b = bmesh.new(); bmesh.ops.create_grid(b, x_segments=1, y_segments=1, size=60); b.to_mesh(me); b.free()
        g = bpy.data.objects.new("PSUV_Ground", me); s.collection.objects.link(g)
        m = bpy.data.materials.new("PSUV_GroundMat"); m.use_nodes = True
        n = next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED"); n.inputs["Base Color"].default_value = (.20, .20, .205, 1); n.inputs["Roughness"].default_value = .9
        me.materials.append(m)
        sun = bpy.data.objects.new("PSUV_Sun", bpy.data.lights.new("PSUV_Sun", "SUN")); sun.data.energy = 4.2; sun.data.angle = .12
        sun.rotation_euler = (math.radians(42), math.radians(-18), math.radians(25)); s.collection.objects.link(sun)
        if bpy.data.objects.get("Light"):
            bpy.data.objects["Light"].hide_render = True
        w = s.world or bpy.data.worlds.new("World"); s.world = w; w.use_nodes = True
        nt = w.node_tree; bg = next(k for k in nt.nodes if k.type == "BACKGROUND")
        tc, sep, ramp = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeSeparateXYZ"), nt.nodes.new("ShaderNodeValToRGB")
        nt.links.new(tc.outputs["Generated"], sep.inputs[0]); nt.links.new(sep.outputs["Z"], ramp.inputs[0]); nt.links.new(ramp.outputs[0], bg.inputs[0])
        e = ramp.color_ramp.elements
        e[0].position, e[0].color = 0.0, (.10, .13, .10, 1); e[1].position, e[1].color = .55, (.60, .72, .90, 1)
        h = e.new(.06); h.color = (.75, .80, .85, 1)
        bg.inputs[1].default_value = 1.25
    s.render.engine = "CYCLES"; s.cycles.samples = 48; s.cycles.use_denoising = True
    s.camera = cam
    return cam

def shoot(names, folder, w=1000, h=560):
    cam = stage(); s = bpy.context.scene
    s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = w, h, 100
    out = []
    for n in names:
        look_at(cam, *VIEWS[n]); s.render.filepath = f"{folder}/{n}.png"
        bpy.ops.render.render(write_still=True); out.append(s.render.filepath)
    return out
