"""Police gear, cabin and livery sheets for the Forge Regent Interceptor (forge_regent.py calls fit() at the end of its build).

The building blocks and the roof bar come from danton_mesa_gear.py (imported, never changed); everything else is placed for this sedan.
Frame: x forward from the rear axle, y left (driver's side), z up, metres. Red lamps driver's side, blue passenger's side.
Object names are <Area>_<Material>; export_regent.py turns them into the part names the game reads.
"""
import math
import numpy as np
import danton_mesa_gear as D
from danton_mesa_gear import bend, brick, frame, head, leds, rows, tube, unit

M = S = None                                                                  # the car module's names and its feature lines, set by fit()
E = np.eye(3)
SIDES = ((1, "LEDRed"), (-1, "LEDBlue"))


# ---------------------------------------------------------------- outside
def push_bar():
    """Compact centre push bumper: two flat uprights with rubber faces, two cross tubes, a light between them. Headlamps and grille corners stay clear."""
    put = M.put; Y0 = .285; nx = lambda z: float(M.from_front(Y0, z)[0]); side = bend([(nx(.33) - .02, .300), (3.905, .300), (3.945, .345), (3.952, .60), (3.935, .760), (3.890, .835)], .05, 2)
    w = np.interp(np.linspace(0, 1, len(side)), [0, .12, .85, 1], [.020, .034, .034, .018]); d = M.unit_(np.gradient(side, axis=0)); n = np.stack([-d[:, 1], d[:, 0]], 1); A, B = side + n * w[:, None], side - n * w[:, None]; h = .0065
    put("Push", "PushBar", M.loft([np.array([(a[0], Y0 - h, a[1]), (a[0], Y0 + h, a[1]), (b[0], Y0 + h, b[1]), (b[0], Y0 - h, b[1])]) for a, b in zip(A, B)], caps=True))
    face = lambda z: float(np.interp(z, [.345, .60, .760], [3.945, 3.952, 3.935])) + .034; q = [(face(z), Y0, z) for z in (.370, .48, .60, .735)]; put("Push", "PushBar", tube(q, .019, 8, .80))                       # rubber
    for z, r in ((.725, .0175), (.415, .0175)): put("Push", "PushBar", tube([(face(z) - .030 - .004 * (y / Y0) ** 2, y, z) for y in (-Y0, 0, Y0)], r, 8), 1)
    put("Push", "PushBar", brick((.010, Y0 * 2, .070), (3.930, 0, .350), frame(0, .10), .004), 1)
    for s, c in SIDES: head("Zone_Front", c, (3.972, s * .088, .765), E, 5, .0285, "Push", .034, .030)


def grille_lights():
    """Two small heads in the top corners of the grille, as most of these cars carry them."""
    for s, c in SIDES:
        p = M.from_front(.315, .715); n = unit(M.normal(p[None])[0] + (1.2, 0, 0)); f = rows([n[0], s * n[1], n[2]])[0]; l = unit(np.cross((0, 0, 1), f)); head("Zone_Front", c, p * (1, s, 1) + f * .004, np.stack([f, l, np.cross(f, l)]), 4, .0245, "Gear", .032, .020)


def light_bar():
    D.BAR_X = 1.20; D.BAR_Z = float(M.from_top(D.BAR_X, 0)[2]) + .020; D.light_bar()


def spotlight():
    """Pillar spotlight, driver's side, on a short neck out of the foot of the windshield pillar."""
    put = M.put; p = M.from_side(2.235, 1.135); n = M.normal(p[None])[0]; lamp = np.array([2.300, p[1] + .088, 1.215]); A = frame(.08, .02); up = unit(np.cross(n, np.cross((0, 0, 1), n)))
    put("Spot", "Black", brick((.060, .042, .018), p + n * .006, np.stack([unit(np.cross(up, n)), up, n]), .005), 1); put("Spot", "Black", tube([p + n * .010, p + n * .045 + (0, 0, .010), lamp + (-.028, 0, -.070), lamp + (-.028, 0, -.038)], .0090, 8, ref=(1, 0, 0)), 1)
    ring = lambda d, r: M.oval(lamp + A[0] * d, A[1], A[2], r, r, 20); put("Spot", "Black", M.loft([ring(d, r) for d, r in ((-.066, .018), (-.054, .045), (-.026, .066), (.016, .0725), (.033, .0720), (.028, .065))]), 1); put("Spot", "Black", M.loft([ring(-.066, .018), ring(-.0665, .009)], out=-A[0], cap=True), 1)
    put("Spot", "LampFrame", M.loft([ring(.0285, .0655), ring(.032, .043)], out=A[0]), 1); put("Spot", "SpotLens", M.loft([ring(.032, .043), ring(.0345, .015)], out=A[0], cap=True), 1)


def side_gear():
    """LED runner under each sill, a light in the face of each mirror, pucks and whips."""
    put = M.put; x0, x1 = .66, 2.26; z = lambda x: .256 - .012 * (x - .66) / 1.6; y = lambda x: float(M.from_side(x, z(x))[1])
    for s in (1, -1):
        a, b = (x0, y(x0), z(x0)), (x1, y(x1), z(x1)); put("Runner", "Trim", M.loft([np.array([(q[0], s * (q[1] + v), q[2] + w) for v, w in ((-.010, -.017), (.018, -.014), (.018, .014), (-.010, .017))]) for q in (a, b)], caps=True), 1); m = 5; w = (x1 - x0 - .04) / m; A = frame(s * math.pi / 2, .06)
        for k in range(m): x = x0 + .02 + w * (k + .5); leds("Zone_Side", "LEDRed" if (k % 2 == 0) == (s > 0) else "LEDBlue", (x, s * (y(x) + .0185), z(x)), A, 4, .064, (.055, .016))
        A = frame(s * .42, -.10); leds("Zone_Side", "LEDRed" if s > 0 else "LEDBlue", (2.1985, s * .975, 1.062), A, 4, .0240, (.0195, .015), .006)
    e = lambda p, h, r, n, k=0: M.oval(p + (-h * k if h > .05 else 0, 0, h), E[0], E[1], r, r, n)
    p = M.from_top(.62, .17); put("Antennas", "Black", M.loft([e(p, h, r, 12) for h, r in ((-.004, .042), (.016, .041), (.027, .028))], out=(0, 0, 1), cap=True), 1)
    for x, yy in ((-.62, .42), (.46, -.26)): p = M.from_top(x, yy); put("Antennas", "Black", M.loft([e(p, h, r, 6, .12) for h, r in ((-.004, .019), (.024, .015), (.034, .0042), (.42, .0024))], out=(0, 0, 1), cap=True), 1)


def rear_lights():
    """Two heads at the top edge of the back glass and one each side of the number plate."""
    for s, c in SIDES:
        for y in (.105, .300):
            p = M.on_cab[0](np.array([[.018 + .12 * y * y, y, 1.4]]))[0]; f = unit(rows([-1, 0, .16])[0]); l = unit(np.cross((0, 0, 1), f)); head("Zone_Rear", c, p * (1, s, 1) + (-.020, 0, .014), np.stack([f, l, np.cross(f, l)]), 5, .0275, "Gear", .030, .040)
        p = M.from_rear(.232, .490); f = unit(M.normal(p[None])[0] * (1, s, 1) + (-1.0, 0, 0)); l = unit(np.cross((0, 0, 1), f)); u = np.cross(f, l); head("Zone_Rear", c, p * (1, s, 1) + f * .013, np.stack([f, u, -l]), 3, .027, "Gear", .028, .018)


# ---------------------------------------------------------------- cabin
SEAT, BENCH = (1.440, .355, .535), .50                                        # top of the driver's cushion, middle of the hips; middle of the rear bench


def cabin():
    """Closed, simple and dark: lining, dash, wheel, two bucket seats, console with laptop and radio, cage, bench, parcel shelf."""
    put = M.put; I = lambda g, s=1: put("Cabin", "Interior", g, s); C_ = lambda g, s=1: put("Cabin", "Seats", g, s); mid = np.array((1.2, 0, .95)); inn = lambda x, z, d: float(M.from_side(x, z)[1]) - d
    face = lambda g, to=mid: (g[0], [f if a @ (np.asarray(to) - np.asarray(g[0])[f].mean(0)) > 0 else f[::-1] for f, a in zip(g[1], M.areas(np.asarray(g[0]), g[1]))])
    for p in M.PARTS:                                                         # inside of the window frames, and of the body round them
        if p.name not in ("Window_Frame", "Quarter", "Roof"): continue
        P, N = p.P, p.N; F = [f[::-1] for f in p.F if p.name == "Window_Frame" or (p.name == "Roof" and P[f][:, 0].min() > 1.60) or (p.name == "Quarter" and P[f][:, 2].min() > 1.10 and P[f][:, 0].min() > -.60)]; u = sorted({v for f in F for v in f}); k = {v: i for i, v in enumerate(u)}; I((P[u] - N[u] * .014, [[k[v] for v in f] for f in F]), 2)
    belt = lambda x: float(np.interp(x, [-.05, .112, 1.224, 2.322, 2.5], [1.130, 1.121, 1.077, .996, 1.0])); R = []
    for x, z0, w in ((2.56, .40, .62), (2.30, .30, .66), (1.60, .29, .72), (1.00, .29, .72), (.60, .30, .70), (.40, .42, .58), (-.02, .50, .58)): b = belt(x); R.append(np.array([(x, 0, z0), (x, w, z0), (x, min(w + .06, inn(x, .60, .07)) if x > .45 else .60, z0 + .10), (x, inn(x, .88, .075), b - .16), (x, inn(x, b - .04, .030), b - .035), (x, inn(x, b - .006, .012), b + .004)]))
    I(face(M.loft(R, closed=False)), 2); X_, Y_ = (1.78, 1.45, 1.0, .55, .14), (0, .22, .42, .54, .59)
    I(face(M.loft([np.array([M.from_top(x + (.10 * (1 - (y / .59) ** 2) if x > 1.7 else 0), y) - (0, 0, .022) for y in Y_]) for x in X_], closed=False)), 2); I(face(M.loft([np.array([(2.56, y, z) for y in (0, .35, .62)]) for z in (.40, .98)], closed=False)), 2)
    I(M.loft([np.array([(x, y * w, z) for y in (-1, 0, 1)]) for x, w, z in ((.16, .70, 1.085), (-.20, .68, 1.100), (-.60, .60, 1.150))], closed=False, out=(0, 0, 1)), 1); I(M.loft([np.array([(x, y, z) for y in (-.62, 0, .62)]) for x, z in ((.16, 1.085), (.06, .50))], closed=False, out=(1, 0, 0)), 1)
    # dash: one profile across the car, hooded over the gauges
    def dash(y):
        h = .032 * (1 - float(M.step(abs(y - SEAT[1]), .13, .22))); k = .03 * (abs(y) / .74) ** 4; return np.array([(x, y * (.88 if x > 2.45 else 1), z - k) for x, z in ((2.600, 1.030), (2.42, 1.034), (2.25, 1.030 + h * .4), (2.10, 1.005 + h), (2.040 - h * .8, .975 + h), (2.035, .925), (2.075, .84), (2.035, .74), (2.11, .60), (2.50, .56))])
    I(M.loft([dash(y) for y in (-.74, -.52, -.12, .12, .20, .30, .42, .51, .60, .74)], closed=False, out=(-.5, 0, .8)), 1)
    A = frame(math.pi, .12); put("Cabin", "Screen", brick((.010, .215, .135), (2.034, 0, .905), A), 1); A = frame(math.pi, .30); put("Cabin", "Screen", brick((.008, .250, .062), (2.024, SEAT[1], .965), A), 1)
    # steering wheel
    c = np.array([1.895, SEAT[1], .895]); T = frame(math.pi, .40); r, n, m = .182, 18, 5; a = np.arange(n) * 2 * np.pi / n; b = np.arange(m) * 2 * np.pi / m; P = np.array([c + T[0] * .0160 * math.sin(v) + (T[1] * math.cos(u) + T[2] * math.sin(u)) * (r + .0160 * math.cos(v)) for u in a for v in b]); F = [[i * m + j, (i + 1) % n * m + j, (i + 1) % n * m + (j + 1) % m, i * m + (j + 1) % m] for i in range(n) for j in range(m)]
    q = np.array([c + (T[1] * math.cos(u) + T[2] * math.sin(u)) * r for u in a]); s = M.areas(P, F[:1])[0] @ (P[F[0]].mean(0) - (q[0] + q[1]) / 2); I((P, F if s > 0 else [f[::-1] for f in F])); I(brick((.045, .135, .100), c + T[0] * .004, T, .015)); I(brick((.014, .345, .028), c, T)); I(brick((.014, .030, .165), c - T[2] * .083, T)); I(tube([c - T[0] * .02, (2.10, SEAT[1], .81)], .032, 8))
    # bucket seats
    sec = lambda w, t, b: [(-w, -t * .6), (-w * .6, -t), (w * .6, -t), (w, -t * .6), (w, b), (w * .78, b + .010), (w * .56, 0), (-w * .56, 0), (-w * .78, b + .010), (-w, b)]; x0, y0, z0 = SEAT
    C_(M.loft([np.array([(x0 + x, y0 + u, z0 + z + v) for u, v in sec(w, .12, b)]) for x, z, w, b in ((-.275, -.005, .210, .015), (-.18, -.008, .235, .038), (.06, .004, .245, .042), (.19, .012, .235, .025), (.235, -.012, .217, .004))], caps=True), 2); B = []
    for h, w, b, l in ((0, .212, .035, 0), (.15, .236, .052, .012), (.34, .240, .052, 0), (.48, .218, .032, -.008), (.555, .162, .010, -.014), (.575, .112, 0, -.026)): x = x0 - .215 - h * .34 + l; B.append(np.array([(x + v, y0 + u, z0 + .02 + h) for u, v in sec(w, .105 - .06 * h, b)]))
    C_(M.loft(B, caps=True), 2); C_(brick((.080, .245, .155), (x0 - .430, y0, z0 + .675), frame(0, .22), .025), 2); I(brick((.020, .13, .07), (x0 - .418, y0, z0 + .595), frame(0, .22)), 2); I(brick((.42, .38, .12), (x0 - .03, y0, z0 - .165)), 2)
    # console, laptop turned to the driver, radio
    I(M.loft([np.array([(x, y, z) for y, z in ((-.100, .29), (-.092, t), (.092, t), (.100, .29))]) for x, t in ((1.05, .60), (1.45, .62), (1.78, .61), (2.07, .72))], caps=True)); I(tube([(1.80, -.02, .60), (1.80, -.02, .785)], .018, 8, ref=(1, 0, 0)))
    T = frame(math.pi - .32, 0); b = np.array([1.80, -.02, .795]); I(brick((.23, .320, .022), b, T, .006)); U = frame(math.pi - .32, .28); s = b - T[0] * .130 + U[2] * .112; I(brick((.014, .320, .215), s, U, .004)); put("Cabin", "Screen", brick((.004, .292, .182), s + U[0] * .0085, U), 1)
    for x, z in ((1.58, .637), (1.44, .645)): I(brick((.110, .160, .045), (x, 0, z), E, .006)); put("Cabin", "Screen", brick((.048, .068, .004), (x, .025, z + .024)), 1)
    # cage behind the front seats
    x1, zb, zt, w, foot = .955, .29, 1.425, .60, .86; I(brick((.020, w * 2 + .06, foot - zb), (x1, 0, (foot + zb) / 2))); I(tube(bend([(x1, -w, foot - .02), (x1, -w, 1.14), (x1, -.50, zt), (x1, .50, zt), (x1, w, 1.14), (x1, w, foot - .02)], .10, 2), .014, 6, ref=(1, 0, 0))); I(brick((.026, w * 2, .028), (x1, 0, foot + .01)))
    for y in np.linspace(-.46, .46, 9): I(M.loft([np.array([(x1 + a, y + b, z) for a, b in ((.005, 0), (-.003, .005), (-.003, -.005))]) for z in (foot, zt - .01)]))
    C_(M.loft([np.array([(BENCH + x, y, z - k) for x, z in ((.23, .31), (.255, .44), (.22, .520), (0, .500), (-.14, .520), (-.205, .66), (-.290, .97), (-.315, 1.040), (-.355, 1.030), (-.355, .31))]) for y, k in ((-.66, .03), (-.60, 0), (-.34, .020), (-.07, 0), (.07, 0), (.34, .020), (.60, 0), (.66, .03))], caps=True)); I(brick((.028, .22, .060), (1.93, 0, 1.325), frame(math.pi, .1), .010))


# ---------------------------------------------------------------- livery
def livery():
    """Printed sheets lying 2 to 3 mm off the paint: both doors below the glass, and windows cut out of quarter and boot lid.
    They are copies of the panels' own faces, so paint never pokes through. UVs come from where a point is on the car (regent_livery.py)."""
    import bmesh, regent_livery as A; from mathutils import Vector; make = {}
    for p in M.PARTS:
        if p.name in ("Door_Front", "Door_Rear"):
            for s in (1, -1): make.setdefault("Door", []).append(((p.P + p.N * .0028) * (1, s, 1), p.F if s > 0 else [f[::-1] for f in p.F], p.N * (1, s, 1), None))
            continue
        for kind, w in A.PATCHES.items():
            if p.name != {"quarter": "Quarter", "strip": "Quarter", "trunk": "Trunk"}[kind]: continue
            ax = 1 if "y" in w else 0; lo, hi = w["y" if ax else "x"]; b = bmesh.new(); PW, FW, _ = p.whole(); vs = [b.verts.new(q) for q in PW]; [b.faces.new([vs[v] for v in f]) for f in FW]
            cut = lambda co, no: bmesh.ops.bisect_plane(b, geom=b.verts[:] + b.edges[:] + b.faces[:], dist=1e-5, plane_co=co, plane_no=no, clear_outer=True)
            for v, no in ((lo, -1), (hi, 1)): co, d = Vector(), Vector(); co[ax], d[ax] = v, no; cut(co, d)
            for v, no in zip(w["z"], (-1, 1)): cut((0, 0, v), (0, 0, no))
            bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS"); b.verts.index_update(); Q = np.array([v.co[:] for v in b.verts]); G = [[v.index for v in f.verts] for f in b.faces]; b.free(); N = M.normal(M.land(Q))
            for s in (1,) if ax else (1, -1): make.setdefault({"quarter": "Quarter", "strip": "Quarter", "trunk": "Rear"}[kind], []).append(((Q + N * .0022) * (1, s, 1), G if s > 0 else [g[::-1] for g in G], N * (1, s, 1), kind))
    for nm, gs in make.items():
        P, F = M.join2(*[g[:2] for g in gs]); N = np.concatenate([g[2] for g in gs]); o = M.obj("Livery_" + nm, P, F, N, "Livery"); uv = np.concatenate([A.slab_uv(g[0]) if g[3] is None else A.patch_uv(g[3], g[0]) for g in gs]); vi = np.empty(len(o.data.loops), int); o.data.loops.foreach_get("vertex_index", vi); o.data.uv_layers.new(name="UV").data.foreach_set("uv", uv[vi].astype(np.float32).ravel())


def fit(car, lines):
    """car: the names of forge_regent.py."""
    global M, S; S = lines
    from types import SimpleNamespace
    M = D.M = SimpleNamespace(**car); M.TONE.update(D.TONE); push_bar(); grille_lights(); light_bar(); spotlight(); side_gear(); rear_lights(); cabin(); livery()
