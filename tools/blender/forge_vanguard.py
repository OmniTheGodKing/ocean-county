"""Forge Vanguard patrol SUV, clean rebuild.

Half body made of structured quad patches (side, greenhouse, roof, hood, windshield, rear glass,
front, rear, polar rings round the wheel arches). Every color border and panel gap is a real edge loop.
Mirror + Subdivision modifiers stay live. Small parts reuse helpers from patrol_suv.py.

x = forward from the rear axle, y = left, z = up. Meters.
"""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix
import os
import patrol_suv as S
from patrol_suv import curve, SP, SX, SZ, smax, WB, TIRE_R

COLL = "ForgeVanguard"
WIND = [(a, b) for a, b in SP([(380, 184.5), (419, 206.8), (430, 206.2), (455, 206.4), (480, 208), (500, 210.5), (520, 214.5),
                               (535, 219.5), (550, 227), (570, 240)])]
TOP = curve([(-1.2, 1.592), (-.8, 1.646), (-.6, 1.671), (-.3, 1.700), (0, 1.718), (.4, 1.726), (1.0, 1.728), (1.30, 1.718), (1.55, 1.680), (1.745, 1.618)] + WIND, .035)
SIDE = curve([(0.10, .850), (0.20, .904), (0.32, .939), (0.46, .957), (0.62, .963), (0.80, .959), (0.92, .948), (1.00, .930),
              (1.08, .915), (1.15, .893), (1.22, .862), (1.35, .797), (1.50, .727), (1.62, .668), (1.75, .604)], .028)
CROWN = curve([(-1.3, .012), (-.5, .016), (.5, .026), (1.5, .028), (2.0, .046), (2.4, .030), (2.6, .028), (3.2, .032), (3.9, .050)], .10)
FILLET = curve([(-1.3, .06), (0, .070), (1.5, .062), (2.3, .05), (2.6, .075), (3.9, .100)], .12)

REAR = curve([(.20, -1.045), (.30, -1.085), (.42, -1.118), (.52, -1.122), (.64, -1.105), (.85, -1.088), (1.05, -1.078), (1.18, -1.055), (1.27, -.965),
              (1.45, -.815), (1.63, -.675), (1.74, -.642)], .022)

LIP = .968                  # least half width of the arch lip, before the trim thickness
GRILLE_TILE = .27           # one texture repeat: 8 cells across, 12 rows
TRACK = 1.715               # tire outer wall just inside the arch lip

def step(v, a, b):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def field(p):
    x, y, z = p[..., 0], np.abs(p[..., 1]), p[..., 2]
    up = step(z, 1.16, 1.30)
    bulge = np.exp(-((z - .62) / .40) ** 4) * (.022 * np.exp(-((x + .13) / .68) ** 4) + .028 * np.exp(-((x - WB - .14) / .68) ** 4))
    side = y - (SIDE(z) + S.PLAN(x) + bulge) + .010 * np.exp(-((z - .70) / .12) ** 2) * np.exp(-((x - 1.5) / 1.0) ** 4)
    top = (z - (TOP(x) - CROWN(x) * (y / .75) ** 2)) * .93
    front = x - (S.FRONT(z) - .25 * (y / .95) ** 3.2)
    rear = (REAR(z) + .15 * (1 - .60 * up) * (1 - step(z, 1.30, 1.60)) * (y / .95) ** 2.4) - x
    f = smax(side, top, FILLET(x))
    return smax(smax(f, front, .11), rear, .11 * (1 - up) + .035 * up - .025 * step(z, 1.55, 1.63))

S.field = field            # surf_x / surf_y / surf_z / grad in patrol_suv now follow the new body

def land(P, axis=None, it=25):
    """Drop points onto the body, along one axis or (None) along the surface normal."""
    P = np.array(P, float); shp = P.shape; P = P.reshape(-1, 3)
    m = np.ones(3) if axis is None else np.array([float(c in axis) for c in "xyz"])
    for _ in range(it):
        g = np.stack([(field(P + d) - field(P - d)) / 2e-3 for d in np.eye(3) * 1e-3], -1) * m
        s = (field(P) / np.maximum((g * g).sum(-1), .05))[:, None] * g
        P -= np.clip(s, -.08, .08)
    return P.reshape(shp)

# ---------------------------------------------------------------- edge-loop layout
# columns along the side: lower body, at the belt line, at the top of the windows
LOW = [-.95, -.90, -.74, -.62, -.42, -.21, 0, .145, .150, .30, .46, .62, .90, 1.135, 1.250, 1.255, 1.32, 1.60, 1.92, 2.18, 2.398, 2.403, 2.425,
       2.62, 2.82, 3.025, 3.22, 3.40, 3.53, 3.625]
BELT = [-.93, -.885, -.78, -.62, -.45, -.27, -.05, .118, .123, .30, .46, .62, .90, 1.135, 1.250, 1.255, 1.32, 1.60, 1.92, 2.18, 2.395, 2.400, 2.47,
        2.65, 2.84, 3.03, 3.20, 3.34, 3.44, 3.52]
HIGH = [-.700, -.660, -.52, -.40, -.15, .20, .33, .440, .445, .53, .62, .74, .94, 1.10, 1.200, 1.205, 1.26, 1.34, 1.42, 1.49, 1.530, 1.535, 1.610]
CAB, NC, J = 22, 29, 9
# rows up the side at five stations: sill, cladding, gap, panels, lamp, bar, belt
STN = [-.95, -.62, .62, 2.425, 3.025, 3.22, 3.625]
ROWZ = np.array([[.290, .40, .575, .640, .645, .71, .78, .862, .98, 1.085, 1.165, 1.270],
                 [.250, .37, .520, .600, .605, .69, .79, .90, 1.01, 1.100, 1.165, 1.265],
                 [.225, .34, .450, .480, .485, .60, .73, .87, 1.005, 1.09, 1.155, 1.245],
                 [.225, .34, .450, .480, .485, .60, .72, .85, .995, 1.05, 1.10, 1.155],
                 [.235, .35, .460, .510, .540, .63, .72, .85, .995, 1.045, 1.075, 1.145],
                 [.245, .35, .460, .520, .580, .66, .74, .84, .962, 1.002, 1.034, 1.115],
                 [.260, .35, .455, .510, .600, .686, .735, .79, .868, .936, 1.005, 1.046]])
TT = [0, .07, .37, .67, .94, 1]
TIP = -.815                 # spoiler trailing edge
FLARE_O, FLARE_I = .565, .465
LEG = {6: -.895, 7: -.885, 8: -.866, 9: -.825, 10: -.835}      # front edge of the tail lamp on the quarter panel

def rows_at(x):
    return np.array([np.interp(x, STN, ROWZ[:, k]) for k in range(12)])

def lay_out():
    """All patches as point grids. Shared borders are copied, so the weld is exact."""
    L = np.zeros((NC + 1, 12, 3))
    for i in range(NC + 1):
        z = rows_at(LOW[i])
        for k in range(12):
            L[i, k] = (LOW[i] + (BELT[i] - LOW[i]) * max(0, k - 8) / 3, .90, z[k])
    for k, x in LEG.items(): L[1, k, 0] = x
    L[1, 8, 2] = .945; L[2, 8, [0, 2]] = (-.800, 1.012); L[2, 9, 0] = -.715        # diagonal web between arm and lamp
    L[1:NC] = land(L[1:NC], "y")
    L[0, :, 0] -= .01; L[0, :, 1] = .90
    L[NC, :, 1] = .86
    L[0] = land(L[0], "xy"); L[NC] = land(L[NC], "xy")
    for i in range(CAB, NC + 1):
        L[i, 11] = land([BELT[i], .83 - .018 * step(BELT[i], 2.9, 3.6), L[i, 11, 2] + .01])
    G = np.zeros((CAB + 1, len(TT), 3))
    for i in range(CAB + 1):
        ztop = 1.634 - .030 * step(HIGH[i], 1.36, 1.66) - .048 * step(-HIGH[i], -.15, .62)
        for t, f in enumerate(TT):
            G[i, t] = (L[i, 11, 0] + (HIGH[i] - L[i, 11, 0]) * f, .82 - .13 * f, L[i, 11, 2] + (ztop - L[i, 11, 2]) * f)
    G[1:CAB, 1:] = land(G[1:CAB, 1:], "y"); G[0, 1:] = land(G[0, 1:], "xy"); G[CAB, 1:] = land(G[CAB, 1:])
    G[:, 0] = L[:CAB + 1, 11]
    # roof
    ry = [0, .11, .22, .33, .43, .51, .566, .572, .63]
    R = np.zeros((CAB + 1, J + 1, 3))
    for i in range(CAB + 1):
        e = G[i, -1]
        for j, y in enumerate(ry):
            R[i, j] = (e[0] + .05 * (i / CAB) ** 8 * (1 - (y / .68) ** 2), y * min(1, e[1] / .685), 1.70)
    R[1, :J, 0] = -.612
    R[1:, :J] = land(R[1:, :J], "z")
    R[0, :J, 0] = -.70; R[0, :J, 2] = G[0, -1, 2]; R[0, :J] = land(R[0, :J], "x")
    R[:, J] = G[:, -1]
    # spoiler: the roof surface simply carries on past the rear glass. rows: root, over the glass, short of the tip, tip
    T = np.zeros((4, J, 3)); T[0] = R[1, :J]
    for t, x in ((1, -.690), (2, -.760), (3, TIP)):
        T[t] = R[1, :J]; T[t, :, 0] = x; T[t, :, 2] += float(TOP(x) - TOP(-.612))
    T[1:, 8, 1] = R[1, 8, 1] - .004 * np.arange(1, 4)
    under = T[3].copy(); under[:, 2] -= .011; under[:, 0] += .004
    edge = np.array([G[1, -1], G[0, -1], (G[0, -1] * .42 + under[8] * .58) + [0, .006, 0], under[8]])
    # rear face and rear glass
    cz = np.array([.272, .385, .608, .668, .673, .74, .82, .895, 1.044, 1.068, 1.155, 1.250])
    gy = np.array([0, .080, .156, .30, .45, .60, .735, .741, .815])
    E = np.zeros((12, J + 1, 3)); E[:, J] = L[0]
    for k in range(12):
        yy = gy.copy()
        if k in (3, 4): yy[6:8] -= .022
        if k == 0: yy[1:6] = [.10, .21, .34, .49, .655]          # diffuser widens toward the ground
        if k >= 10: yy[5:9] = [.58, .70, .706, .775]
        for j in range(J):
            b = step(np.array(yy[j]), .45, .85)
            E[k, j] = (-1.0, yy[j], cz[k] * (1 - b) + L[0, k, 2] * b)
    E[:, :J] = land(E[:, :J], "x")
    HOLE = np.array([[[-1.1, y, .432] for y in (0, .075, .150, .225, .290)], [[-1.1, y, .532] for y in (0, .085, .170, .260, .345)]])
    HOLE = land(HOLE, "x")                              # hitch recess in the bumper
    W2 = np.zeros((len(TT), J + 1, 3)); W2[:, J] = G[0]; W2[0] = E[11]; W2[-1] = R[0]
    for t in range(1, len(TT) - 1):
        f = TT[t]; W2[t, :J] = E[11, :J] * (1 - f) + R[0, :J] * f
        W2[t, :J, 2] = G[0, t, 2] * .5 + W2[t, :J, 2] * .5
    W2[1:-1, :J] = land(W2[1:-1, :J], "x")
    # front face
    fz = np.array([.235, .335, .480, .585, .625, .680, .730, .790, .850, .928, 1.005, 1.010])
    fy = np.array([[0, .13, .27, .40, .550, .62, .68, .74, .80],       # skid, wider at the bottom
                   [0, .13, .26, .38, .505, .58, .66, .73, .80],       # skid top, foot of the intake
                   [0, .12, .24, .34, .400, .44, .58, .70, .80],       # intake top
                   [0, .12, .25, .36, .425, .480, .600, .705, .805],   # upper slot and fog opening
                   [0, .12, .25, .37, .425, .470, .590, .705, .805],
                   [0, .12, .25, .37, .430, .480, .585, .705, .805],
                   [0, .12, .24, .35, .420, .480, .60, .72, .81],      # grille foot
                   [0, .13, .27, .40, .490, .565, .66, .745, .81],
                   [0, .14, .28, .42, .53, .645, .71, .765, .81],      # widest, at the lamps' lower corners
                   [0, .12, .24, .36, .45, .565, .70, .750, .80],
                   [0, .10, .21, .31, .395, .490, .735, .741, .790],
                   [0, .12, .25, .38, .50, .62, .735, .741, .758]])
    FOG = {5: (.572, .600, .632), 6: (.508, .592, .668), 7: (.505, .592, .680), 8: (.505, .594, .686)}
    F = np.zeros((12, J + 1, 3)); F[:, J] = L[NC]
    for k in range(12):
        for j in range(J):
            b = step(np.array(fy[k, j]), .48, .88)
            F[k, j] = (3.7, fy[k, j], fz[k] * (1 - b) + L[NC, k, 2] * b)
            if j in FOG and k in (3, 4, 5): F[k, j, 2] = FOG[j][k - 3]
    F[:11, :J] = land(F[:11, :J], "x")
    g = S.grad(F[10, :J]); t = np.stack([-g[:, 2], 0 * g[:, 0], g[:, 0]], -1); t /= np.linalg.norm(t, axis=1)[:, None]
    F[11, :J] = land(F[10, :J] + t * .007)                 # hood edge runs parallel to the lamp and grille tops
    # hood
    n = NC - CAB; hy = [0, .14, .28, .42, .56, .68, .785, .791, .81]
    H = np.zeros((n + 1, J + 1, 3)); H[:, J] = L[CAB:, 11]; H[n] = F[11]
    for j in range(J):
        H[0, j] = (L[CAB, 11, 0] + .075 * (1 - (hy[j] / .84) ** 2), hy[j], 1.18)
    H[0, :J] = land(H[0, :J], "z")
    for i in range(1, n):
        f = (BELT[CAB + i] - BELT[CAB]) / (BELT[NC] - BELT[CAB])
        H[i, :J] = H[0, :J] * (1 - f) + F[11, :J] * f
    H[1:n, 8] = (H[1:n, 7] + H[1:n, 9]) / 2
    H[1:n, :J] = land(H[1:n, :J], "z")
    W = np.zeros((len(TT), J + 1, 3)); W[:, J] = G[CAB]; W[0] = H[0]; W[-1] = R[CAB]
    for t in range(1, len(TT) - 1):
        W[t, :J] = H[0, :J] * (1 - TT[t]) + R[CAB, :J] * TT[t]
    W[1:-1, :J] = land(W[1:-1, :J], "z")
    return dict(T=T, UNDER=under, EDGE=edge, HOLE=HOLE, L=L, G=G, R=R, E=E, W2=W2, F=F, H=H, W=W)

# ---------------------------------------------------------------- which quad is which part
def tag_low(i, k):
    if i < 3:
        if k < 2: return "Trim"
        if k == 9 or (i == 0 and k in (7, 8)) or (i == 1 and k == 8): return "TailLens"
    elif 11 <= i < CAB:
        if k < 2: return "Trim"
        if i in (14, 20): return "Gap"
    elif i == 7: return "Gap"
    elif i >= 26 and k in (8, 9): return "HeadLens"
    return "Paint"

def tag_glass(i, t):
    if i in (7, 14): return "Gap"
    return "Glass" if t in (1, 2, 3) and (2 <= i <= 4 or 9 <= i <= 12 or 16 <= i <= 18) else "Pillar"

def tag_rear(k, j):
    if k == 0 and j < 5: return "Diffuser"
    if k < 2: return "Trim"
    if j >= 7 and k in (7, 8, 9): return "TailLens"
    if k == 9: return "Bar"
    if (k == 3 and j <= 6) or (j == 6 and 3 <= k <= 8): return "Gap"
    if k == 7 and j < 2: return "Plate"
    return "Paint"

def tag_front(k, j):
    if k == 0: return "Skid" if j < 4 else "Trim"
    if k == 1 and j < 5: return "Vent"
    if k == 3 and j < 4: return "Vent"
    if k in (3, 4) and j in (5, 6, 7): return "Vent"
    if 6 <= k <= 9 and j < 5: return "Grille"
    if k in (8, 9): return "HeadLens"
    if k == 10 and j < 7: return "Gap"
    return "Paint"

DEPTH = {"Gap": -.006, "Trim": .008, "Flare": .022, "Grille": -.016, "Vent": -.045, "Skid": .012, "Plate": -.009, "TailLens": -.020, "HeadLens": -.026, "Bar": .012, "Diffuser": .014, "Recess": -.050}
OBJ = {"Paint": "Body", "Plate": "Body", "Gap": "Panel_Gaps", "Glass": "Glass", "Pillar": "Pillars_Black", "Bar": "Liftgate_Bar", "Trim": "Trim_Black",
       "Flare": "Trim_Black", "Vent": "Trim_Black", "Grille": "Grille", "Skid": "Skid_Plate", "Diffuser": "Rear_Diffuser", "Recess": "Trim_Black", "Spoil": "Spoiler", "HeadLens": "Headlight_L", "TailLens": "Taillight_L"}
MAT = {"Body": "Paint", "Panel_Gaps": "Trim", "Glass": "Glass", "Rear_Diffuser": "Skid", "Spoiler": "Gloss", "Pillars_Black": "Gloss", "Liftgate_Bar": "Gloss", "Trim_Black": "Trim", "Grille": "Grille",
       "Skid_Plate": "Silver", "Headlight_L": "LampHousing", "Taillight_L": "LampHousing"}
WELLS = []

SKIN = {}
def skin(bm):
    """Smooth, uncut copy of the body surface, used to seat the lamp parts exactly."""
    from mathutils.bvhtree import BVHTree
    me = bpy.data.meshes.new("_skin"); bm.to_mesh(me); o = bpy.data.objects.new("_skin", me); bpy.context.scene.collection.objects.link(o)
    o.modifiers.new("s", "SUBSURF").levels = 1
    dg = bpy.context.evaluated_depsgraph_get(); SKIN["tree"] = BVHTree.FromObject(o, dg)
    bpy.data.objects.remove(o, do_unlink=True); bpy.data.meshes.remove(me)

def build_shell():
    P = lay_out(); WELLS.clear()
    bm = bmesh.new(); cache = {}
    def vert(p):
        p = (float(p[0]), 0.0 if abs(p[1]) < 1e-4 else float(p[1]), float(p[2]))
        key = tuple(round(c, 5) for c in p)
        if key not in cache: cache[key] = bm.verts.new(p)
        return cache[key]
    tags = {}; aim = {}
    def quad(pts, tag, way=None):
        vs = [vert(p) for p in pts]
        if len(set(vs)) < 4: raise ValueError(f"collapsed quad in {tag}: {pts}")
        f = bm.faces.new(vs); tags[f] = tag
        if way: aim[f] = Vector(way)
    def sheet(A, fn, skip=lambda a, b: False):
        for a in range(A.shape[0] - 1):
            for b in range(A.shape[1] - 1):
                if not skip(a, b): quad((A[a, b], A[a + 1, b], A[a + 1, b + 1], A[a, b + 1]), fn(a, b))
    L = P["L"]
    sheet(L, tag_low, lambda i, k: k < 8 and (3 <= i < 11 or i >= CAB))
    sheet(P["G"], tag_glass)
    sheet(P["R"], lambda i, j: "Gap" if j == 6 and i > 1 else "Paint", lambda i, j: i == 0)
    T, B, D, R = P["T"], P["UNDER"], P["EDGE"], P["R"]
    for j in range(8):
        for t in range(3): quad((T[t, j], T[t + 1, j], T[t + 1, j + 1], T[t, j + 1]), "Paint", (0, 0, 1))
        quad((T[3, j], T[3, j + 1], B[j + 1], B[j]), "Spoil", (-1, 0, 0)); quad((B[j], B[j + 1], R[0, j + 1], R[0, j]), "Spoil", (0, 0, -1))
    for t in range(3): quad((T[t, 8], T[t + 1, 8], D[t + 1], D[t]), "Spoil", (0, 1, .2))
    quad((B[8], D[2], R[0, 9], R[0, 8]), "Spoil", (0, 0, -1))
    sheet(P["W2"], lambda t, j: "Glass" if 1 <= t <= 4 and j < 8 else "Pillar")
    sheet(P["W"], lambda t, j: "Glass" if 1 <= t <= 3 and j < 8 else "Pillar")
    sheet(P["H"], lambda i, j: "Gap" if j == 6 else "Paint")
    E, K = P["E"], P["HOLE"]
    sheet(E, tag_rear, lambda k, j: k == 1 and j < 5); sheet(P["F"], tag_front)
    for j in range(4):                        # bumper skin round the hitch recess
        quad((E[1, j], E[1, j + 1], K[0, j + 1], K[0, j]), "Trim"); quad((K[1, j], K[1, j + 1], E[2, j + 1], E[2, j]), "Trim")
        quad((K[0, j], K[0, j + 1], K[1, j + 1], K[1, j]), "Recess")
    quad((E[1, 4], E[1, 5], K[1, 4], K[0, 4]), "Trim"); quad((E[1, 5], E[2, 5], E[2, 4], K[1, 4]), "Trim")
    # wheel arches: rings of quads from the surrounding block to the opening
    for a, b, cx in ((3, 11, 0.0), (CAB, NC, WB)):
        edge = [L[a, k] for k in range(8)] + [L[i, 8] for i in range(a, b + 1)] + [L[b, k] for k in range(7, -1, -1)]
        rings = [np.array(edge)]
        for r in (FLARE_O, FLARE_I):
            ring = []
            rad = np.array([math.atan2(p[2] - TIRE_R, p[0] - cx) for p in edge]); rad[:2] = np.where(rad[:2] < 0, rad[:2] + 2 * math.pi, rad[:2])
            wt = np.ones(len(edge) - 1); wt[[3, len(wt) - 4]] = .2
            if cx == 0: wt[12] = .06
            cum = np.concatenate([[0], np.cumsum(wt)]); pin = [0, 12, 13, len(wt)] if cx == 0 else [0, len(wt)]
            even = np.interp(cum, cum[pin], rad[pin])       # even steps, door seam kept on its own line
            for p, an in zip(edge, .25 * rad + .75 * even):
                ring.append((cx + r * math.cos(an), p[1], TIRE_R + r * math.sin(an)))
            ring = land(ring, "y")
            if r == FLARE_I: ring[:, 1] = LIP + np.logaddexp(0, (ring[:, 1] - LIP) / .004) * .004      # soft floor, so the tire stays inside
            rings.append(ring)
        m = len(edge) - 1
        for q in range(m):
            t = "Paint"
            low_l, low_r = q < 2, q >= m - 2
            if low_l or (low_r and cx == 0) or (cx and q == m - 1): t = "Trim"
            if cx == 0 and q == 8 + 4: t = "Gap"
            quad((rings[0][q], rings[0][q + 1], rings[1][q + 1], rings[1][q]), t)
            quad((rings[1][q], rings[1][q + 1], rings[2][q + 1], rings[2][q]), "Flare")
        WELLS.append(rings[2] + S.grad(rings[2], 4e-3) * DEPTH["Flare"])      # same loop as the arch lip
    skin(bm)
    # face everything outward
    fs = list(bm.faces); bm.normal_update()
    N = S.grad(np.array([f.calc_center_median()[:] for f in fs]))
    bmesh.ops.reverse_faces(bm, faces=[f for f, n in zip(fs, N) if f.normal.dot(aim.get(f, Vector(n))) < 0])
    return bm, tags

def offset_parts(bm, tags):
    """Give each part its own depth and join the levels with one wall: no doubled faces."""
    out = bmesh.new(); ot = {}; copies = {}; crease = set()
    vs = list(bm.verts); nor = dict(zip(vs, S.grad(np.array([v.co[:] for v in vs]), 4e-3)))
    def cp(v, d):
        if (v, d) not in copies:
            q = v.co + Vector(nor[v]) * d
            if abs(v.co.y) < 1e-5: q.y = 0
            copies[v, d] = out.verts.new(q)
        return copies[v, d]
    dep = lambda f: DEPTH.get(tags[f], 0)
    for f in bm.faces:
        ot[out.faces.new([cp(v, dep(f)) for v in f.verts])] = tags[f]
    for e in bm.edges:
        if len(e.link_faces) != 2: continue
        hi, lo = sorted(e.link_faces, key=dep, reverse=True)
        a, b = next((l.vert, l.link_loop_next.vert) for l in hi.loops if l.edge == e)
        dh, dl = dep(hi), dep(lo)
        if dh != dl:
            own = tags[lo] if tags[lo] in ("Grille", "Vent", "Recess", "HeadLens", "TailLens") else tags[hi]
            ot[out.faces.new((cp(b, dh), cp(a, dh), cp(a, dl), cp(b, dl)))] = own
            crease |= {frozenset((cp(a, dh), cp(b, dh))), frozenset((cp(a, dl), cp(b, dl)))}
    return out, ot, crease

def finish(o, mirror=True, sub=1):
    if mirror:
        m = o.modifiers.new("Mirror", "MIRROR"); m.use_axis = (False, True, False); m.use_clip = True; m.merge_threshold = .0005
    if sub:
        m = o.modifiers.new("Subdivision", "SUBSURF"); m.levels = m.render_levels = sub

def build_body():
    bm, tags = build_shell()
    out, ot, crease = offset_parts(bm, tags); bm.free()
    owner = {f: OBJ[t] for f, t in ot.items()}
    border = lambda e: len(e.link_faces) == 1 or frozenset(e.verts) in crease or len({owner[f] for f in e.link_faces}) > 1
    pins = set()
    for v in out.verts:
        es = [e for e in v.link_edges if border(e) and not all(abs(q.co.y) < 1e-5 for q in e.verts)]
        if len(es) > 2: pins.add(v)
        elif len(es) == 2:
            a, b = ((e.other_vert(v).co - v.co).normalized() for e in es)
            nose = (v.co.x > 3.3 and abs(v.co.y) < .83) or (v.co.x < -1 and v.co.z < .56 and v.co.y < .70)       # grille, fog and intake corners stay crisp
            belt = abs(v.co.x - .12) < .04 and 1.2 < v.co.z < 1.3       # both sides of the door gap turn together
            if a.angle(-b, 0) > math.radians(26 if nose or belt else 48): pins.add(v)
    out.normal_update()
    posts = {frozenset(e.verts) for e in out.edges if all(v in pins for v in e.verts) and e.calc_length() < .05
             and frozenset(e.verts) not in crease and any(frozenset(q.verts) in crease for q in e.verts[0].link_edges)
             and any(frozenset(q.verts) in crease for q in e.verts[1].link_edges) and len(e.link_faces) == 2 and e.calc_face_angle(0) > .6}
    posts |= {frozenset(e.verts) for e in out.edges if len(e.link_faces) == 2 and all(owner[f] == "Spoiler" for f in e.link_faces) and e.calc_face_angle(0) > .5}
    posts |= {frozenset(e.verts) for e in out.edges if all(v in pins for v in e.verts) and e.calc_length() < .012}      # straight across a gap where it turns
    crease |= posts                           # corner posts of every recess stay square
    for name in dict.fromkeys(OBJ.values()):
        b2 = bmesh.new(); ce = b2.edges.layers.float.new("crease_edge"); cv = b2.verts.layers.float.new("crease_vert"); m = {}
        for f in out.faces:
            if owner[f] != name: continue
            for v in f.verts:
                if v not in m:
                    m[v] = b2.verts.new(v.co); m[v][cv] = 1.0 if v in pins else 0.0
            g = b2.faces.new([m[v] for v in f.verts]); g.smooth = True
        if name == "Grille":                  # flat front projection; GRILLE_TILE metres per repeat
            uv = b2.loops.layers.uv.new("UVMap")
            for f in b2.faces:
                for l in f.loops: l[uv].uv = (l.vert.co.y / GRILLE_TILE, l.vert.co.z / GRILLE_TILE)
        for e in out.edges:
            if frozenset(e.verts) in crease and all(v in m for v in e.verts):
                g = b2.edges.get([m[v] for v in e.verts])
                if g: g[ce] = 1.0; g.smooth = False
        o = S.add(name, MAT[name], b2); finish(o, mirror=name not in ("Taillight_L", "Headlight_L"))
    out.free()
    # wheel wells: tunnel plus flat back, all quads
    b = bmesh.new(); cv = b.verts.layers.float.new("crease_vert"); ce = b.edges.layers.float.new("crease_edge")
    for ring in WELLS:
        rows = [[b.verts.new((p[0], y if y else p[1], p[2])) for p in ring] for y in (0, .50)]; n = len(ring)
        for q in (0, n - 1): rows[0][q][cv] = rows[1][q][cv] = 1.0
        for q in range(n - 1): b.faces.new((rows[0][q], rows[0][q + 1], rows[1][q + 1], rows[1][q]))
        for q in range(n // 2 - (n % 2 == 0)):
            c = [rows[1][q], rows[1][q + 1], rows[1][n - 2 - q], rows[1][n - 1 - q]]
            if len(set(c)) == 4: b.faces.new(c)
            else: b.faces.new(list(dict.fromkeys(c)))
    b.normal_update()
    for e in b.edges:
        if all(abs(v.co.y - .50) < 1e-6 for v in e.verts) and len(e.link_faces) == 2 and abs(e.calc_face_angle(0)) > .8: e[ce] = 1.0; e.smooth = False
    for f in b.faces:
        f.smooth = True; c = f.calc_center_median(); cx = 0 if c.x < 1.5 else WB
        to = Vector((cx, .75, TIRE_R)) - c
        if f.normal.dot(to) < 0: f.normal_flip()
    finish(S.add("Wheel_Wells", "Trim", b), True, 1)

# ---------------------------------------------------------------- lamps and strips that sit IN the surface
def strip(name, material, pts, w, proud=.0025, sink=.004, axis="x", mirror=False, tall=False, slant=0):
    """Band that follows the body along pts (y,z for the ends, x,z for the side), w tall."""
    for s in ((1, -1) if mirror else (1,)):
        G = []
        for a, z in pts:
            col = []
            for q in (-w / 2, w / 2):
                dz = 0 if tall else q
                p = land([-1.0, abs(a) + (q if tall else q * slant), z + dz], "x") if axis == "rear" else land([3.7, abs(a), z + dz], "x") if axis == "x" else land([a, .9, z + dz], "y")
                n = S.grad(np.array([p]))[0]; p = p.copy()
                if axis != "y" and a < 0: p[1] *= -1; n[1] *= -1
                col.append((p, n))
            G.append(col)
        b = bmesh.new(); mk = lambda q, d: b.verts.new((q[0] + q[1] * d) * (1, s, 1))
        V = [[mk(c[0], -sink), mk(c[0], proud), mk(c[1], proud), mk(c[1], -sink)] for c in G]
        for u, v in zip(V, V[1:]):
            for i in range(4): b.faces.new((u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]))
        b.faces.new(V[0]); b.faces.new(V[-1]); bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
        S.add(name, material, b, 40)

def lin(a, b, n): return [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for t in np.linspace(0, 1, n)]

def build_rear_parts():
    # dark fins down the rear glass edges, deepest under the spoiler, gone by half glass height
    P = lay_out()
    for s in (1, -1):
        b = bmesh.new(); rows = []
        for f in np.linspace(0, 1, 6):
            z = 1.365 + (float(P["R"][0, 8, 2]) + .004 - 1.365) * f; yo = float(S.surf_y(-.60, z)) - .012 - .010 * f; h = .004 + .050 * f
            xo, xi = (float(S.surf_x(y, z, False)) for y in (yo, yo - .045))
            rows.append([b.verts.new((x, s * y, z + dz)) for x, y, dz in ((xo + .010, yo, 0), (xo - h, yo - .006, .010 * f), (xi - h, yo - .016 - .022 * (1 - f), .010 * f), (xi + .010, yo - .045, 0))])
        for u, v in zip(rows, rows[1:]):
            for i in range(4): b.faces.new((u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]))
        b.faces.new(rows[0]); b.faces.new(rows[-1]); bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Spoiler_Fins", "Gloss", b, 30)
    for s, side in ((1, "Blue"), (-1, "Red")):
        strip("Liftgate_Light_" + side, "Light" + side, lin((s * .172, 1.118), (s * .294, 1.118), 4), .026, .0125, .004, axis="rear")
        other = "Red" if side == "Blue" else "Blue"
        strip("Window_Light_" + other, "Light" + other, lin((s * .13, 1.545), (s * .27, 1.545), 4), .018, .002, axis="rear")
    strip("Liftgate_Handle", "Gloss", lin((-.052, 1.0585), (.052, 1.0585), 5), .019, .011, .004, axis="rear")      # dip in the bar's lower edge
    strip("Reflectors", "Reflector", lin((.42, .572), (.66, .572), 6), .032, .0085, .004, axis="rear", mirror=True)
    strip("Trim_Details", "Trim", lin((.38, .432), (.76, .432), 8), .062, .019, .004, axis="rear", mirror=True, slant=.55)      # stepped lower bumper either side of the hitch
    S.ribbon("Wiper", "Trim", [(S.surf_x(.02, 1.30, False) - .010, .02, 1.30), (S.surf_x(.30, 1.315, False) - .010, .30, 1.315)], .020, .010)
    # square receiver tube, open at the back, standing in its recess
    x0 = float(S.surf_x(0, .478, False)); b = bmesh.new(); q = []
    for h, d in ((.036, .062), (.036, -.004), (.026, -.004), (.026, .030)): q.append([b.verts.new((x0 + d, y * h, .478 + z * h)) for y, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    for u, v in zip(q, q[1:]):
        for i in range(4): b.faces.new((u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]))
    b.faces.new(q[-1]); b.faces.new(q[0]); bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Hitch_Receiver", "Trim", b, 30)
    for s in (1, -1):                         # tips set into the diffuser's outer ends
        x = float(S.surf_x(.52, .328, False)); b = S.lathe([(.046, -.050), (.046, .034), (.038, .034), (.037, -.024)], 24)
        b.transform(Matrix.Translation((x, s * .52, .328)) @ Matrix.Rotation(math.pi / 2, 4, "Z")); S.add("Exhaust_Tips", "Chrome", b, 40)
        b = S.lathe([(.0375, .028), (.0, .028)], 24); b.transform(Matrix.Translation((x, s * .52, .328)) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
        b.normal_update()
        for f in b.faces:
            if f.normal.x > 0: f.normal_flip()
        S.add("Trim_Details", "Trim", b)                       # dark inside the pipe

def build_side_parts():
    for s in (1, -1):
        for px, py in ((185.5, 209), (308, 215.5)):
            x, z = SX(px), SZ(py) - .02; y = S.surf_y(x, z)
            S.rbox("Door_Handles", "Gloss", (.205, .026, .032), (x, s * (y + .024), z), bevel=.010, seg=2)
            S.rbox("Door_Handles", "Gloss", (.10, .024, .022), (x + .01, s * (y - .0044), z), bevel=.003)
    for s, side in ((1, "L"), (-1, "R")):
        # solid sail at the foot of the A-pillar, following the glass
        b = bmesh.new(); g = []
        lo, hi = ((1.985, 1.200), (2.330, 1.180)), ((2.030, 1.330), (2.200, 1.262))
        for d in (.010, -.012):
            q = []
            for v in np.linspace(0, 1, 3):
                row = []
                for u in np.linspace(0, 1, 4):
                    x, z = ((lo[0][i] * (1 - u) + lo[1][i] * u) * (1 - v) + (hi[0][i] * (1 - u) + hi[1][i] * u) * v for i in (0, 1))
                    row.append(b.verts.new((x, s * (float(S.surf_y(x, z)) + d), z)))
                q.append(row)
            g.append(q)
        for q in g:
            for i in range(2):
                for j in range(3): b.faces.new((q[i][j], q[i + 1][j], q[i + 1][j + 1], q[i][j + 1]))
        ring = [(0, 0), (0, 1), (0, 2), (0, 3), (1, 3), (2, 3), (2, 2), (2, 1), (2, 0), (1, 0)]
        for (i, j), (k, l) in zip(ring, ring[1:] + ring[:1]): b.faces.new((g[0][i][j], g[0][k][l], g[1][k][l], g[1][i][j]))
        bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Mirror_" + side, "Gloss", b, 30)
        # deep foot and housing lofted as one piece: section by section outward
        y0 = float(S.surf_y(2.09, 1.225)); secs = [(None, 2.095, .130, 1.214, 1.262), (.030, 2.090, .135, 1.212, 1.270), (.048, 2.080, .170, 1.208, 1.345), (.066, 2.074, .180, 1.206, 1.366),
                (.140, 2.072, .176, 1.210, 1.358), (.205, 2.060, .152, 1.222, 1.332), (.240, 2.046, .122, 1.236, 1.308), (.252, 2.036, .092, 1.248, 1.294)]
        b = bmesh.new(); rows = []
        for dy, cx, w, z0, z1 in secs:
            x0, x1, c = cx - w / 2, cx + w / 2, min(.020, (z1 - z0) * .22)      # flat back for the glass, raked rounded front
            P = [(x0, z0 + c), (x0, z1 - c), (x0 + c * .6, z1), (x1 - w * .42, z1), (x1 - w * .14, z1 - (z1 - z0) * .22), (x1, z0 + (z1 - z0) * .42), (x1 - w * .06, z0 + c * .8), (x1 - w * .22, z0), (x0 + c * .6, z0)]
            P.append(((P[-1][0] + P[0][0]) / 2 - .002, (P[-1][1] + P[0][1]) / 2 - .002))
            rows.append([b.verts.new((x, s * (float(S.surf_y(x, z)) + .0115 if dy is None else y0 + dy), z)) for x, z in P])     # first ring lies on the sail
        n = len(rows[0])
        for u, v in zip(rows, rows[1:]):
            for i in range(n): b.faces.new((u[i], u[(i + 1) % n], v[(i + 1) % n], v[i]))
        for e in (rows[0], rows[-1]):              # quad caps
            for i in range(n // 2 - 1): b.faces.new((e[i], e[i + 1], e[n - 2 - i], e[n - 1 - i]))
        bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Mirror_" + side, "Gloss", b, 40)
        b = bmesh.new(); q = []
        for dy, z0, z1 in ((.076, 1.234, 1.340), (.140, 1.236, 1.332), (.200, 1.248, 1.306)): q.append([b.verts.new((x, s * (y0 + dy), z)) for x, z in ((1.9815, z0), (1.9815, z1), (1.990, z1), (1.990, z0))])
        for u, v in zip(q, q[1:]):
            for i in range(4): b.faces.new((u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]))
        b.faces.new(q[0]); b.faces.new(q[-1]); bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Mirror_Glass_" + side, "Chrome", b, 30)

def grille_material():
    """Mesh pattern comes from the textures, not geometry."""
    m = S.mat("Grille"); nt = m.node_tree; bs = next(k for k in nt.nodes if k.type == "BSDF_PRINCIPLED")
    for n in [k for k in nt.nodes if k.type in ("TEX_IMAGE", "NORMAL_MAP")]: nt.nodes.remove(n)
    folder = os.path.join(os.path.dirname(__file__), "textures")
    col, nor = nt.nodes.new("ShaderNodeTexImage"), nt.nodes.new("ShaderNodeTexImage"); nm = nt.nodes.new("ShaderNodeNormalMap")
    col.image = bpy.data.images.load(os.path.join(folder, "grille_color.png"), check_existing=True)
    nor.image = bpy.data.images.load(os.path.join(folder, "grille_normal.png"), check_existing=True); nor.image.colorspace_settings.name = "Non-Color"
    nt.links.new(col.outputs["Color"], bs.inputs["Base Color"]); nt.links.new(nor.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], bs.inputs["Normal"])

def front_slab(name, material, rows, out, back):
    """Closed slab following the nose. rows: lists of (y, z); out/back: distance in front of the body."""
    b = bmesh.new(); g = []
    for d in (out, back):
        g.append([[b.verts.new((float(S.surf_x(abs(y), z)) + d, y, z)) for y, z in r] for r in rows])
    n, m = len(rows), len(rows[0])
    for q in g:
        for i in range(n - 1):
            for j in range(m - 1): b.faces.new((q[i][j], q[i + 1][j], q[i + 1][j + 1], q[i][j + 1]))
    ring = [(0, j) for j in range(m)] + [(i, m - 1) for i in range(1, n)] + [(n - 1, j) for j in range(m - 2, -1, -1)] + [(i, 0) for i in range(n - 2, 0, -1)]
    for (i, j), (k, l) in zip(ring, ring[1:] + ring[:1]): b.faces.new((g[0][i][j], g[0][k][l], g[1][k][l], g[1][i][j]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); return S.add(name, material, b, 30)

def build_front_parts():
    grille_material()
    for s, m in ((1, "LightRed"), (-1, "LightBlue")):        # flush in the mesh
        ys = [s * y for y in (.215, .245, .275)]
        front_slab("Grille_Light_Red" if s > 0 else "Grille_Light_Blue", m, [[(y, z) for y in ys] for z in (.936, .954)], -.0195, -.030)
    # fog openings: one dark horizontal blade across each
    for s in (1, -1):
        ys = np.linspace(.525, .790, 6)
        front_slab("Fog_Blades", "LampTrim", [[(s * y, z0 + (z1 - z0) * (y - .525) / .265) for y in ys] for z0, z1 in ((.586, .566), (.612, .624))], -.010, -.044)
    for z in (.385, .430):
        S.ribbon("Trim_Details", "Trim", [(S.surf_x(abs(y), z) - .024, y, z) for y in np.linspace(-.43, .43, 9)], .012, .010)
    for y0 in (-.37, -.15, .15, .37):
        front_slab("Trim_Details", "Trim", [[(y0 + d, z) for d in (-.048, 0, .048)] for z in (.283, .300)], .005, -.004)
    front_slab("Plate_Bracket", "Trim", [[(y, z) for y in (-.155, 0, .155)] for z in (.338, .403, .468)], .016, -.046)

def build_equipment():
    x = SX(276); z0 = float(S.surf_z(x, 0)) + .019; hw = .55          # tray sits just clear of the roof crown
    S.rbox("Lightbar", "Trim", (.27, 2 * hw, .020), (x, 0, z0), bevel=.006)
    for s in (1, -1):
        zr = float(S.surf_z(x, .48)) - .004; h = z0 - .0103 - zr; S.rbox("Lightbar", "Trim", (.12, .06, h), (x, s * .48, zr + h / 2), bevel=.003)
    n = 10; w = 2 * (hw - .01) / n
    for i in range(n):
        y = -(hw - .01) + w * (i + .5); c = "Blue" if y < 0 else "Red"
        S.rbox("Lightbar_" + c, "Light" + c, (.25 if 0 < i < n - 1 else .20, w - .010, .048), (x, y, z0 + .0345), bevel=.010)
    for s in (1, -1):                         # small clear scene floods let into the front of the second lamp out from the middle
        S.rbox("Lightbar_Clear", "LampClear", (.012, .064, .022), (x + .122, s * w * 1.5, z0 + .0345), bevel=0)
    S.rbox("Lightbar", "Trim", (.255, 2 * hw - .01, .008), (x, 0, z0 + .0630), bevel=.003)
    b = bmesh.new(); rows = []; zb = float(S.surf_z(-.27, 0)) - .004                  # shark-fin antenna, one loft
    for h, x0, x1, t in ((0, -.085, .085, .027), (.025, -.080, .060, .022), (.050, -.074, .020, .013), (.062, -.070, -.008, .006)):
        rows.append([b.verts.new((-.27 + q, e * t, zb + h if h else float(S.surf_z(-.27 + q, e * t)) - .004)) for q, e in ((x0, -1), ((x0 + x1) / 2, -1), (x1, -.35), (x1, .35), ((x0 + x1) / 2, 1), (x0, 1))])
    for u, v in zip(rows, rows[1:]):
        for i in range(6): b.faces.new((u[i], u[(i + 1) % 6], v[(i + 1) % 6], v[i]))
    for q in (rows[0], rows[-1]): b.faces.new((q[0], q[1], q[4], q[5])); b.faces.new((q[1], q[2], q[3], q[4]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Roof_Antenna", "Gloss", b, 40)
    # spotlight: plate on the driver's A-pillar, post, round lamp
    px, pz = 2.375, 1.196; py = float(S.surf_y(px, pz)); nrm = Vector(S.grad(np.array([[px, py, pz]]))[0]).normalized()
    S.rbox("Spotlight", "Gloss", (.070, .042, .026), Vector((px, py, pz)) + nrm * -.003, rot=nrm.to_track_quat("Z", "X").to_euler(), bevel=.006)
    lx, ly, lz = 2.415, py + .085, 1.345
    b = bmesh.new(); rows = []; q = [Vector((px, py, pz)) + nrm * .0105, Vector((px, py, pz)) + nrm * .045, Vector((lx, ly, lz - .0745))]
    for i, c in enumerate(q):                 # post, one steady frame so it never twists
        d = (nrm, (nrm + (q[2] - q[1]).normalized()).normalized(), Vector((0, 0, 1)))[i]; u = (Vector((1, 0, 0)) - d * d.x).normalized(); v = u.cross(d)
        rows.append([b.verts.new(c + u * e * .013 + v * f * .013) for e, f in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    for u, v in zip(rows, rows[1:]):
        for i in range(4): b.faces.new((u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]))
    b.faces.new(rows[0]); b.faces.new(rows[-1]); bmesh.ops.recalc_face_normals(b, faces=b.faces[:]); S.add("Spotlight", "Gloss", b, 40)
    turn = Matrix.Translation((lx, ly, lz)) @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    b = S.lathe([(.0, -.070), (.034, -.064), (.058, -.040), (.070, .0), (.073, .030), (.073, .046), (.066, .050), (.064, .040), (.0, .038)], 24); b.transform(turn); S.add("Spotlight", "Gloss", b, 40)
    b = S.lathe([(.0, .048), (.040, .0465), (.0635, .042)], 24); b.transform(turn); S.add("Spotlight_Glass", "Chrome", b, 40)
    S.rbox("Underbody", "Trim", (4.3, 1.30, .05), (1.35, 0, .27), bevel=0)
    # cabin, same parts as before
    for size, loc, rot, bv in (((2.7, 1.4, .10), (1.15, 0, .55), 0, .02), ((.45, 1.40, .24), (2.05, 0, 1.00), 0, .05), ((.50, 1.30, .16), (.60, 0, .74), 0, .05), ((.15, 1.30, .56), (.16, 0, 1.03), -.28, .05)):
        S.rbox("Interior", "Interior", size, loc, rot=(0, rot, 0), bevel=bv)
    for y in (-.36, .36):
        S.rbox("Interior", "Interior", (.48, .48, .16), (1.60, y, .72), bevel=.05)
        S.rbox("Interior", "Interior", (.15, .46, .62), (1.16, y, 1.03), rot=(0, -.28, 0), bevel=.05)
        S.rbox("Interior", "Interior", (.09, .25, .15), (1.03, y, 1.44), rot=(0, -.2, 0), bevel=.03)

# ---------------------------------------------------------------- lamps: everything below sits inside the recessed housings
class Wrap:
    """Unrolls a body corner: s = metres round the corner from the car's middle outward, z = height."""
    def __init__(self, c, sx, z0):
        self.c, self.sx = c, sx
        self.th = np.linspace(math.radians(2), math.radians(100), 200)
        P = np.array([self.ray(t, z0) for t in self.th])
        self.s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    def ray(self, t, z):
        hit = SKIN["tree"].ray_cast(Vector((self.c[0], self.c[1], z)), Vector((self.sx * math.cos(t), math.sin(t), 0)))[0]
        if hit is None: raise ValueError(f"lamp ray missed at {math.degrees(t):.0f} deg, z {z:.2f}")
        return np.array(hit)
    def at(self, p):
        return float(np.interp(math.atan2(p[1] - self.c[1], self.sx * (p[0] - self.c[0])), self.th, self.s))
    def pt(self, s, z, d=0.0):
        q = self.ray(float(np.interp(s, self.s, self.th)), z)
        return q + S.grad(np.array([q]), 4e-3)[0] * d

def slab(name, material, W, rows, top, base):
    """Quad sheet through rows of (s, z) at depth top, with sides down to depth base."""
    b = bmesh.new(); T = [[b.verts.new(W.pt(s, z, top)) for s, z in r] for r in rows]; B = {}
    n, m = len(T), len(T[0])
    for i in range(n - 1):
        for j in range(m - 1): b.faces.new((T[i][j], T[i + 1][j], T[i + 1][j + 1], T[i][j + 1]))
    rim = [(i, 0) for i in range(n)] + [(n - 1, j) for j in range(1, m)] + [(i, m - 1) for i in range(n - 2, -1, -1)] + [(0, j) for j in range(m - 2, 0, -1)]
    low = [b.verts.new(W.pt(*rows[i][j], base)) for i, j in rim]
    for q in range(len(rim)):
        (i, j), (k, l) = rim[q], rim[(q + 1) % len(rim)]
        b.faces.new((T[i][j], T[k][l], low[(q + 1) % len(rim)], low[q]))
    bmesh.ops.recalc_face_normals(b, faces=b.faces[:])
    out = Vector((W.sx * .7, .7, 0)); b.normal_update()
    if sum((f.normal * f.calc_area()).dot(out) for f in list(b.faces)[:(n - 1) * (m - 1)]) < 0: bmesh.ops.reverse_faces(b, faces=b.faces[:])
    return S.add(name, material, b, 35)

def panel(name, material, W, c, top, base, n=5, m=3):
    """slab over four (s, z) corners: inner-low, outer-low, outer-high, inner-high."""
    c = [np.array(q) for q in c]
    return slab(name, material, W, [[(c[0] * (1 - u) + c[1] * u) * (1 - v) + (c[3] * (1 - u) + c[2] * u) * v for v in np.linspace(0, 1, m)] for u in np.linspace(0, 1, n)], top, base)

def line(name, material, W, path, w, top, base, corner=.02):
    """LED line of constant width along a path, corners rounded."""
    Q = [np.array(path[0], float)]
    for a, p, c in zip(path, path[1:], path[2:]):
        a, p, c = (np.array(v, float) for v in (a, p, c)); r0 = min(corner, np.linalg.norm(p - a) * .45, np.linalg.norm(c - p) * .45)
        u, v = (a - p) / np.linalg.norm(a - p), (c - p) / np.linalg.norm(c - p)
        if u @ v < -.98: Q.append(p); continue
        Q += [(p + u * r0) * (1 - t) ** 2 + p * 2 * t * (1 - t) + (p + v * r0) * t ** 2 for t in (0, .33, .67, 1)]
    Q.append(np.array(path[-1], float)); R = [Q[0]]
    for a, c in zip(Q, Q[1:]):
        k = max(1, int(np.linalg.norm(c - a) / .035)); R += [a + (c - a) * t / k for t in range(1, k + 1)]
    rows = []
    for i, q in enumerate(R):
        t = R[min(i + 1, len(R) - 1)] - R[max(i - 1, 0)]; t = t / np.linalg.norm(t); n = np.array([-t[1], t[0]]) * w / 2
        rows.append([q - n, q + n])
    return slab(name, material, W, rows, top, base)

def module(name, W, c, floor):
    """Square LED lamp: satin frame with a glass face set in it."""
    c = [np.array(q, float) for q in c]; mid = sum(c) / 4
    panel(name, "LampTrim", W, c, -.012, floor, n=3, m=3)
    f = [mid + (q - mid) * np.array([.80, .74]) for q in c]
    panel(name + "_Glass", "LampLens", W, f, -.008, -.012, n=3, m=3)

def build_lamps():
    P = lay_out(); L, F = P["L"], P["F"]
    # ---- head lamps
    W = Wrap((3.10, .33), 1, .94)
    edge = lambda k: [F[k, j] for j in range(5, 9)] + [L[i, k] for i in (29, 28, 27, 26)]
    lo, hi = ([(W.at(p), p[2]) for p in edge(k)] for k in (8, 10))
    zt = lambda s: float(np.interp(s, [q[0] for q in hi], [q[1] for q in hi])); zb = lambda s: float(np.interp(s, [q[0] for q in lo], [q[1] for q in lo]))
    s0, s1 = hi[0][0] + .022, hi[-1][0] - .035
    fl, N = -.026, "Headlight_L_LED"
    line(N, "HeadLED", W, [(s, zt(s) - .015) for s in np.linspace(s0, s1, 9)], .011, -.004, fl)
    sy = lambda y: W.at(W_at_y(W, y, .93))
    for y0, y1 in ((.632, .700), (.714, .780), (.794, .852)):
        a, c = sy(y0), sy(y1)
        module("Headlight_L_Lamps", W, [(a + .006, zb(a) + .020), (c + .006, zb(c) + .018), (c, zt(c) - .046), (a, zt(a) - .046)], fl)
    # dark silver blade under the LED and a plain reflector on the fender end
    line("Headlight_L_Trim", "LampTrim", W, [(s, zt(s) - .031) for s in np.linspace(s0 + .03, s1 - .03, 9)], .005, -.010, fl)
    a, b_ = sy(.845) + .022, s1 - .02
    panel("Headlight_L_Trim", "LampTrim", W, [(a, zb(a) + .016), (b_, zb(b_) + .014), (b_, zt(b_) - .040), (a, zt(a) - .042)], -.016, fl, n=6)
    # ---- tail lamps
    W = Wrap((-.60, .52), -1, 1.0); E = P["E"]; fl = -.020
    si = W.at(E[8, 7]); leg = lambda z: float(np.interp(z, [L[1, k, 2] for k in (7, 8, 9, 10)], [W.at(L[1, k]) for k in (7, 8, 9, 9)])); tip = W.at(L[3, 9])
    z0, z1 = float(E[7, 8, 2]), float(L[0, 10, 2]); za = float(L[2, 9, 2])
    e = .011
    zb = z0 + .040                        # lens stops here; below it is bare dark housing
    zs = np.linspace(zb, z1 - e, 6)
    slab("Taillight_L_Lens", "TailLens", W, [[(si + e + (leg(z) - e - si - e) * u, z) for z in zs] for u in np.linspace(0, 1, 9)], -.007, fl)
    panel("Taillight_L_Lens", "TailLens", W, [(leg(za) + .002, za + e), (tip - e, za + e), (tip - e, z1 - e), (leg(za) + .002, z1 - e)], -.007, fl, n=6)
    o = leg(1.0); N = "Taillight_L_LED"
    top, bot = z1 - .026, z0 + .027
    cw = .044; oz = lambda z: leg(z) - e - .006 - cw / 2
    line(N, "TailLED", W, [(si + .026, z1 - e - .006 - cw / 2), (oz(1.10), z1 - e - .006 - cw / 2), (oz(.96), .96), (oz(zb), zb + .004)], cw, -.002, -.008, corner=.045)
    line(N, "TailLED", W, [(leg(top) + .012, top - .006), (tip - .030, top - .006)], .014, -.002, -.008)
    line(N, "TailLED", W, [(si + .116, zb + .010), (si + .116, z1 - e - cw - .018)], .012, -.002, -.008)
    a, c = zb + .010, z1 - e - cw - .018
    panel("Taillight_L_Reverse", "LampClear", W, [(si + .028, a), (si + .100, a), (si + .100, c), (si + .028, c)], -.003, -.008, n=5, m=4)

def W_at_y(W, y, z):
    """Surface point straight ahead of y, as seen by the wrap."""
    lo, hi = W.th[0], W.th[-1]
    for _ in range(40):
        m = (lo + hi) / 2
        if W.ray(m, z)[1] < y: lo = m
        else: hi = m
    return W.ray(lo, z)

def mirror_lamps():
    """Right side shares the left side's mesh, flipped, so both sides always match."""
    for l in [o for o in S.COL.objects if o.name.startswith(("Headlight_L", "Taillight_L"))]:
        r = bpy.data.objects.new(l.name.replace("light_L", "light_R"), l.data); S.COL.objects.link(r); r.scale.y = -1
        if l.modifiers: finish(r, False)

RENAME = {"Headlight_L_Lamps": "Headlight_L_Trim", "Headlight_L_Lamps_Glass": "Headlight_L_Glass"}

def build_wheels():
    """One wheel (tire, black steel rim, chrome hub) shared by four objects. Outer face is +y."""
    b = bmesh.new(); mats = ["Rubber", "Rim", "Chrome"]
    def ring(r, y, n, a0=0): return [b.verts.new((r * math.cos(2 * math.pi * (i + a0) / n), y, r * math.sin(2 * math.pi * (i + a0) / n))) for i in range(n)]
    def spin(prof, n, m, cap=False, skip=lambda k, i: False):
        g = [ring(r, y, n) for r, y in prof]
        for k in range(len(g) - 1):
            for i in range(n):
                if not skip(k, i): f = b.faces.new((g[k][i], g[k][(i + 1) % n], g[k + 1][(i + 1) % n], g[k + 1][i])); f.material_index = m
        if cap:
            c = b.verts.new((0, prof[-1][1], 0))
            for i in range(n): f = b.faces.new((g[-1][i], g[-1][(i + 1) % n], c)); f.material_index = m
        return g
    half = [(.378, -.012), (.378, -.044), (.370, -.049), (.370, -.056), (.378, -.061), (.372, -.098), (.350, -.120), (.300, -.1275), (.248, -.106)]
    tread = [(r, y) for r, y in reversed(half)] + [(.370, -.006), (.370, .006)] + [(r, -y) for r, y in half]
    spin(tread, 35, 0)
    spin([(.248, .106), (.246, .115), (.234, .115), (.224, .098), (.214, .050), (.208, -.085), (.040, -.085)], 35, 1)      # lip, barrel, back plate
    spin([(.248, -.106), (.110, -.096)], 35, 1, cap=False); g = [v for v in b.verts][-35:]; c = b.verts.new((0, -.096, 0))      # inboard side, so nobody sees into the tire
    for i in range(35): f = b.faces.new((g[i], g[(i + 1) % 35], c)); f.material_index = 1
    hole = lambda k, i: k == 2 and i % 7 in (1, 2, 3, 4, 5)
    g = spin([(.2215, .0965), (.196, .062), (.186, .060), (.122, .068), (.094, .084), (.056, .088)], 35, 1, skip=hole)      # dished face
    for c in range(5):                                # give the five windows some depth
        loop = [(2, c * 7 + i) for i in range(1, 7)] + [(3, c * 7 + i) for i in range(6, 0, -1)]
        top = [g[k][i % 35] for k, i in loop]; low = [b.verts.new((v.co.x, v.co.y - .022, v.co.z)) for v in top]
        for i in range(12): f = b.faces.new((top[i], top[(i + 1) % 12], low[(i + 1) % 12], low[i])); f.material_index = 1
    spin([(.056, .0881), (.054, .106), (.040, .117), (.018, .121)], 20, 2, cap=True)
    for c in range(5):
        a = 2 * math.pi * (c + .5) / 5; q = [[b.verts.new((.075 * math.cos(a) + r * math.cos(h * math.pi / 3), y, .075 * math.sin(a) + r * math.sin(h * math.pi / 3))) for h in range(6)] for r, y in ((.010, .0875), (.010, .101))]
        for h in range(6): f = b.faces.new((q[0][h], q[0][(h + 1) % 6], q[1][(h + 1) % 6], q[1][h])); f.material_index = 2
        for w in ((0, 1, 2, 3), (0, 3, 4, 5)): f = b.faces.new([q[1][h] for h in w]); f.material_index = 2
    b.verts.ensure_lookup_table(); b.normal_update()
    bmesh.ops.remove_doubles(b, verts=b.verts[:], dist=1e-5); b.normal_update()
    # outward: away from the axis and the wheel's mid plane, window walls toward the window, barrel toward the axis
    for f in b.faces:
        c = f.calc_center_median(); r = math.hypot(c.x, c.z); rad = Vector((c.x, 0, c.z)).normalized() if r > 1e-4 else Vector((0, 1, 0)); n = f.normal
        if f.material_index == 0: want = Vector((0, c.y, 0)).normalized() * .6 + rad * (1 if r > .30 else .2)
        elif f.material_index == 1: want = None
        else: want = None
        if want is not None and n.dot(want) < 0: f.normal_flip()
    me = bpy.data.meshes.new("Wheel"); rest = [f for f in b.faces if f.material_index]; AX = [f for f in rest]
    for f in AX:
        c = f.calc_center_median(); r = math.hypot(c.x, c.z); rad = Vector((c.x, 0, c.z)) / max(r, 1e-6); n = f.normal
        if f.material_index == 2:
            a = round((math.atan2(c.z, c.x) / (2 * math.pi) * 5) - .5); o = Vector((.075 * math.cos(2 * math.pi * (a + .5) / 5), .085, .075 * math.sin(2 * math.pi * (a + .5) / 5)))
            want = (c - (o if r > .0595 else Vector((0, .085, 0))))
        elif c.y < -.0875: want = Vector((0, -1, 0))
        elif abs(n.y) > .35 or (r > .243 and c.y > .10): want = Vector((0, 1, 0)) if r < .243 or abs(n.y) > .5 else rad
        elif r > .19: want = -rad
        else:                                   # window walls face the middle of their window
            a = math.floor(((math.atan2(c.z, c.x) / (2 * math.pi)) % 1) * 5); m = 2 * math.pi * (a + .5) / 5
            want = Vector((.154 * math.cos(m), c.y, .154 * math.sin(m))) - c
        if n.dot(want) < 0: f.normal_flip()
    for f in b.faces: f.smooth = True
    b.to_mesh(me); b.free()
    for m in mats: me.materials.append(S.mat(m))
    me.set_sharp_from_angle(angle=math.radians(38))
    for n, x, s in (("FL", WB, 1), ("FR", WB, -1), ("RL", 0, 1), ("RR", 0, -1)):
        o = bpy.data.objects.new("Wheel_" + n, me); S.COL.objects.link(o); o.location = (x, s * S.TRACK / 2, TIRE_R)
        if s < 0: o.rotation_euler = (0, 0, math.pi)


def merge_parts():
    groups = {}
    for o in list(S.COL.objects):
        if o.modifiers or o.type != "MESH": continue
        base = o.name.split(".")[0]; groups.setdefault(RENAME.get(base, base), []).append(o)
    for name, obs in groups.items():
        mats = []; b = bmesh.new()
        for o in obs:
            m = o.data.materials[0]
            if m not in mats: mats.append(m)
            n = len(b.faces); b.from_mesh(o.data); b.faces.ensure_lookup_table()
            for f in b.faces[n:]: f.material_index = mats.index(m)
        for o in obs: bpy.data.objects.remove(o, do_unlink=True)
        bmesh.ops.remove_doubles(b, verts=b.verts[:], dist=2e-6)        # close lathe centres
        me = bpy.data.meshes.new(name); b.to_mesh(me); b.free()
        for m in mats: me.materials.append(m)
        o = bpy.data.objects.new(name, me); S.COL.objects.link(o)

def build_all():
    old = bpy.data.collections.get("PatrolSUV")
    if old:                                   # keep the first version, hidden
        old.name = "PatrolSUV_OLD_backup"; old.hide_render = old.hide_viewport = True
        for o in old.objects: o.name = "old_" + o.name
    c = bpy.data.collections.get(COLL)
    if c:
        for o in list(c.objects): bpy.data.objects.remove(o, do_unlink=True)
    else:
        c = bpy.data.collections.new(COLL); bpy.context.scene.collection.children.link(c)
    S.COL = c
    S.MATS["Silver"] = ((.62, .63, .64), .2, .40); S.MATS["Glass"] = ((.010, .012, .015), 0, .10); S.MATS["Gloss"] = ((.009, .009, .010), 0, .22)
    S.MATS.update({"LampHousing": ((.008, .008, .009), 0, .45), "LampTrim": ((.035, .035, .038), .3, .38), "LampLens": ((.055, .062, .070), .1, .08), "LampClear": ((.70, .71, .73), 0, .20),
                   "TailLens": ((.13, .002, .004), 0, .14), "HeadLED": ((1, 1, 1), 0, .2), "TailLED": ((.85, .0, .0), 0, .2)})
    S.MATS.update({"LightRed": ((.90, .0, .0), 0, .2), "LightBlue": ((.0, .03, .95), 0, .2), "TailLight": ((.80, .0, .0), 0, .2)})
    S.MATS["Skid"] = ((.23, .23, .24), .3, .40); S.MATS["Reflector"] = ((.42, .004, .004), 0, .30); S.MATS["Grille"] = ((.012, .012, .013), 0, .75)
    S.GLOW.update({"HeadLED": 5, "TailLED": .7, "LightRed": .9, "LightBlue": 1.1, "TailLight": .3})
    for n, spec in (("Glass", .18), ("Gloss", .22), ("Grille", .12), ("LightBlue", .15), ("LightRed", .15)):
        next(k for k in S.mat(n).node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Specular IOR Level"].default_value = spec
    S.TRACK = TRACK
    build_body(); build_rear_parts(); build_side_parts(); build_front_parts(); build_equipment(); build_lamps(); merge_parts(); mirror_lamps(); build_wheels()
    return report()

def report():
    dg = bpy.context.evaluated_depsgraph_get(); dg.update(); r = {}
    for o in S.COL.objects:
        e = o.evaluated_get(dg); m = e.to_mesh(); r[o.name] = sum(len(p.vertices) - 2 for p in m.polygons); e.to_mesh_clear()
    return r

S.VIEWS.update({"v_front34": ((8.2, -5.2, 1.55), (1.75, -.1, .80), 62), "v_rear34": ((-5.6, 5.0, 1.75), (.9, .1, .82), 52), "cu_mirror": ((4.6, -3.6, 1.6), (2.1, -.8, 1.2), 85)})
def sun():
    """High sun from the front, so the side glass doesn't mirror it as a white blotch."""
    o = bpy.data.objects.get("PSUV_Sun")
    if o: o.data.energy = 3.4
    if o: o.rotation_euler = Vector((.42, -.22, .88)).to_track_quat("Z", "Y").to_euler()
    # AgX bleaches bright red and blue toward white. Standard keeps the hue; the exposure holds the paint where AgX had it.
    sc = bpy.context.scene; sc.view_settings.view_transform = "Standard"; sc.view_settings.exposure = -.55
    ramp = next(k for k in sc.world.node_tree.nodes if k.type == "VALTORGB").color_ramp.elements
    for e, g in zip(ramp, (.11, .78, .72)): e.color = (g, g, g, 1)      # neutral sky, so white paint reads white
    ramp[0].color = (.10, .115, .10, 1)
    for n, d, e in (("PSUV_FillRear", (-.80, .35, .48), 1.9), ("PSUV_FillSide", (.10, .85, .50), .9)):     # shadow-side fill, kept out of reflections
        l = bpy.data.objects.get(n)
        if not l: l = bpy.data.objects.new(n, bpy.data.lights.new(n, "SUN")); sc.collection.objects.link(l)
        l.data.energy = e; l.data.angle = 1.4; l.visible_glossy = False; l.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler()

def shots(names=("v_front34", "v_rear34", "side", "rear"), folder="C:/Users/Kendrick T/AppData/Local/Temp/claude/s/961410192556/scratchpad", w=1000, h=560):
    S.stage(); sun()
    return S.shoot(names, folder, w, h)

S.VIEWS.update({"front": ((16.0, 0, 1.35), (3, 0, .88), 125), "cu_rear": ((-4.6, 3.0, 1.7), (-.75, .35, 1.15), 70), "cu_lamp": ((6.2, -2.9, 1.25), (3.5, -.6, .85), 95),
                "cu_bump": ((-3.6, 2.8, .75), (-.85, .6, .42), 75), "cu_spoil": ((-2.6, 3.2, 2.0), (-.6, .4, 1.62), 80), "cu_arch": ((8.2, -5.2, 1.55), (-.75, -.95, .5), 400)})

CROSS = {}
def check():
    """Mesh health after modifiers: flipped, bad winding, loose, non-manifold, zero area, self crossing, left/right difference."""
    from collections import Counter
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get(); trees = {}
    for o in S.COL.objects:
        e = o.evaluated_get(dg); b = bmesh.new(); b.from_mesh(e.to_mesh()); e.to_mesh_clear(); b.transform(o.matrix_world)
        if o.matrix_world.determinant() < 0: bmesh.ops.reverse_faces(b, faces=b.faces[:])
        b.normal_update(); fs = list(b.faces); t = trees[o.name] = BVHTree.FromBMesh(b)
        tri = sum(len(f.verts) - 2 for f in fs); ng = sum(len(p.vertices) > 4 for p in o.data.polygons)
        sh = {}
        def small(i):                           # the face pulled in 1.5%, so shared borders no longer count as a crossing
            if i not in sh: c = fs[i].calc_center_median(); sh[i] = [c + (v.co - c) * .985 for v in fs[i].verts]
            return sh[i]
        pair = [(i, j) for i, j in t.overlap(t) if i < j and not set(fs[i].verts) & set(fs[j].verts)]
        real = [(i, j) for i, j in pair if BVHTree.FromPolygons(small(i), [range(len(small(i)))]).overlap(BVHTree.FromPolygons(small(j), [range(len(small(j)))]))]
        cross = f"{len(real)} (touching {len(pair) - len(real)})"; CROSS[o.name] = [[fs[k].calc_center_median()[:] for k in q] for q in real]
        asym = max(t.find_nearest(Vector((v.co.x, -v.co.y, v.co.z)))[3] for v in b.verts)
        flip = 0
        if o.name in MAT or o.name in ("Taillight_R", "Headlight_R"):
            P = np.array([f.calc_center_median()[:] for f in fs]); N = S.grad(P); N[:, 1] = np.where(P[:, 1] < 0, -abs(N[:, 1]), N[:, 1])
            wedge = (o.name in ("Body", "Spoiler")) & (P[:, 0] < -.615) & (P[:, 2] > 1.585)
            N[wedge] = np.stack([P[wedge, 0] + .700, np.where(abs(P[wedge, 1]) > .60, np.sign(P[wedge, 1]) * .05, 0), (P[wedge, 2] - (1.606 - .12 * (P[wedge, 0] + .70))) * 2], -1)
            N[wedge] /= np.maximum(np.linalg.norm(N[wedge], axis=1), 1e-6)[:, None]
            flip = sum(f.normal.dot(Vector(n)) < -.3 for f, n in zip(fs, N))
        print(f"{o.name}: {tri} tris, ngons {ng}, flipped {flip}, winding {sum(len(e.link_faces) == 2 and not e.is_contiguous for e in b.edges)}, "
              f"loose {sum(not v.link_faces for v in b.verts)}, nonman {sum(len(e.link_faces) > 2 for e in b.edges)}, zero {sum(f.calc_area() < 1e-9 for f in fs)}, double {len(bmesh.ops.find_doubles(b, verts=b.verts[:], dist=1e-5)["targetmap"])}, cross {cross}, asym {asym:.4f}")
        b.free()
    return trees

S.VIEWS.update({"cu_head": ((7.4, -3.4, 1.15), (3.55, -.70, .92), 120), "cu_head_f": ((9.0, -.65, 1.05), (3.6, -.66, .90), 150), "cu_head_s": ((3.4, -7.0, 1.15), (3.4, -.8, .95), 150),
                "cu_tail": ((-3.9, 3.0, 1.35), (-.88, .78, 1.02), 110), "cu_tail_r": ((-7.5, .75, 1.10), (-1.0, .70, 1.02), 165), "cu_tail_s": ((-.80, 7.0, 1.2), (-.80, .85, 1.02), 150)})
