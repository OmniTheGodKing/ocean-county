"""Police gear, cabin, underbody and livery meshes for the Danton Mesa (danton_mesa_v3.py calls fit() at the end of its build).

Same frame as the car: x forward from the rear axle, y left (driver's side), z up, metres, PHOTO heights (the car drops everything by RIDE later).
Red lamps sit on the driver's side, blue on the passenger's side, as on every car in the game. Object names are <Area>_<Material>; export_mesa.py
turns them into the part names the game reads. Lamp areas: Zone_BarInner, Zone_BarOuter, Zone_Front, Zone_Side, Zone_Rear, Scene, Spot.
"""
import math
import numpy as np

M = None                                                                      # the car module's own names (put, loft, land ...), set by fit()
TONE = {"LEDRed": (.50, .012, .016, .25), "LEDBlue": (.012, .05, .55, .25), "LEDWhite": (.72, .73, .75, .2), "SpotLens": (.78, .79, .82, .12), "BarGlass": (.80, .82, .85, .05), "PushBar": (.016, .016, .017, .55), "Interior": (.045, .045, .048, .8),
        "Seats": (.030, .030, .033, .9), "Livery": (.60, .61, .63, .35), "Screen": (.02, .05, .09, .1), "LampFrame": (.10, .10, .11, .35)}
E = np.eye(3)
rows = lambda *a: np.array(a, float)


def unit(v): v = np.asarray(v, float); return v / max(np.linalg.norm(v), 1e-12)


def frame(yaw=0.0, pitch=0.0):
    """Three axes of a part: forward, left, up, after a turn to the left and then nose up."""
    c, s, d, t = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch); f = rows([c * d, s * d, t])[0]; l = rows([-s, c, 0])[0]; return np.stack([f, l, np.cross(f, l)])


def brick(size, at, A=E, bevel=0.0):
    """Box on the axes A, optionally with bevelled edges along its length and at its ends."""
    h = np.asarray(size, float) / 2; at = np.asarray(at, float)
    if not bevel: return M.loft([np.array([at + A.T @ (h * (sx, sy, sz)) for sy, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]) for sx in (-1, 1)], caps=True)
    b = min(bevel, h.min() * .98); oct_ = lambda a, b_, c: ((-a + c, -b_), (a - c, -b_), (a, -b_ + c), (a, b_ - c), (a - c, b_), (-a + c, b_), (-a, b_ - c), (-a, -b_ + c))
    return M.loft([np.array([at + A.T @ rows([x, y, z])[0] for y, z in oct_(h[1] - i, h[2] - i, b * .9)]) for x, i in ((-h[0], b), (-h[0] + b, 0), (h[0] - b, 0), (h[0], b))], caps=True)


def tube(path, r, n=8, flat=1.0, ref=(0, 1.0, 0), caps=True):
    """Round (or flattened) bar along a path. r is a number or one per point; flat squeezes it along ref."""
    P = np.asarray(path, float); r = np.broadcast_to(np.asarray(r, float), (len(P),)); d = np.gradient(P, axis=0); u = np.asarray(ref, float); R = []; a = (np.arange(n) + .5) * 2 * np.pi / n
    for p, t, q in zip(P, d, r):
        t = unit(t); u = unit(u - t * (u @ t)); w = np.cross(t, u); R.append(p + np.outer(np.cos(a) * q * flat, u) + np.outer(np.sin(a) * q, w))
    return M.loft(R, caps=caps)


def bend(pts, r, n=3):
    """Path with its inner corners rounded."""
    P = np.asarray(pts, float); o = [P[0]]
    for a, b, c in zip(P, P[1:], P[2:]):
        u, v = a - b, c - b; lu, lv = np.linalg.norm(u), np.linalg.norm(v); p, q = b + u / lu * min(r, .45 * lu), b + v / lv * min(r, .45 * lv); o += [p * (1 - t) ** 2 + 2 * b * t * (1 - t) + q * t * t for t in np.linspace(0, 1, n + 1)]
    return np.array(o + [P[-1]])


def leds(zone, colour, at, A, n, pitch=.026, size=(.020, .018), out=.004, rows_=1):
    """A row of LED lenses standing on a plane: at = middle of the plane, A = its axes (first one points out)."""
    for k in range(n):
        c = np.asarray(at) + A[1] * pitch * (k - (n - 1) / 2) + A[0] * out / 2; h = np.array([size[0] / 2, size[1] / 2]); R = [np.array([c + A[0] * d + A[1] * h[0] * u * f + A[2] * h[1] * v * f for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]) for d, f in ((-out, 1), (out / 2, 1), (out, .72))]
        M.put(zone, colour, M.loft(R, out=A[0], cap=True), 1)


def head(zone, colour, at, A, n, pitch=.026, housing="Gear", high=.030, deep=.020):
    """One warning light: black housing with a row of LEDs."""
    w = n * pitch + .014; M.put(housing, "Black", brick((deep, w, high), np.asarray(at) - A[0] * deep / 2, A, .004), 1); leds(zone, colour, at, A, n, pitch, (pitch * .80, high * .62))


# ---------------------------------------------------------------- outside
PB_Y = .445                                                                   # push bar uprights


def push_bar():
    """Two bowed uprights, cross members, wraps that run under the headlamps and back round the corner, lights between the uprights."""
    put = M.put; nx = lambda y, z: float(M.from_front(y, z)[0]); up = bend([(nx(PB_Y, .34) + .02, PB_Y, .325), (4.070, PB_Y, .345), (4.098, PB_Y, .52), (4.092, PB_Y, .80), (4.050, PB_Y, .985), (3.955, PB_Y, 1.105)], .13, 3)
    w = np.interp(np.linspace(0, 1, len(up)), [0, .06, .90, 1], [.028, .046, .046, .024]); put("Push", "PushBar", tube(up, w, 10, .66))
    for z, d in ((.36, .05), (.62, .05)): x = nx(PB_Y - .03, z); put("Push", "PushBar", brick((4.075 - x + .03, .012, d), ((4.075 + x - .03) / 2, PB_Y - .012, z)))
    half = lambda x, z, n=4: [(x - .012 * (y / PB_Y) ** 2, y, z) for y in np.linspace(-PB_Y, PB_Y, n)]
    put("Push", "PushBar", tube(half(4.092, .80), .019, 8), 1); put("Push", "PushBar", tube(half(4.098, .47), .019, 8), 1); put("Push", "PushBar", M.loft([np.array([(x, y, z) for x, z in ((4.062, .352), (4.084, .350), (4.094, .415), (4.072, .417))]) for y in (-PB_Y, PB_Y)], caps=True), 1)
    # wraps: out of the upright below the headlamp, round the corner, down, and back in front of the fog pocket
    def off(y, z, d): p = M.from_front(y, z); n = M.normal(p[None])[0] * (1, 1, 0); return p + unit(n) * d
    q = [(4.080, PB_Y, .800), off(.58, .795, .062), off(.72, .790, .060), off(.82, .782, .060), off(.885, .772, .058)]; a = M.from_side(3.665, .70); b = M.from_side(3.665, .56); q += [a + (0.02, .062, 0), b + (.035, .064, 0)]
    q += [off(.80, .470, .058), off(.68, .462, .060), off(.56, .466, .060), (4.085, PB_Y, .470)]; put("Push", "PushBar", tube(bend(q, .055, 2), .0215, 6))
    # light head across the top, one lamp on the outside of each upright
    put("Push", "Black", brick((.050, .86, .030), (4.030, 0, .928), E), 1); put("Push", "Black", brick((.030, .60, .050), (4.030, 0, .955), E, .006), 1)
    for s, c in ((1, "LEDRed"), (-1, "LEDBlue")):
        for y in (.085, .250): leds("Zone_Front", c, (4.045, s * y, .955), E, 5, .0285, (.0235, .026))
        A = frame(s * 1.15, 0); head("Zone_Front", c, np.array([4.088, s * (PB_Y + .046), .640]), A @ np.diag([1, 1, 1]), 3, .026, "Push")


BAR_X, BAR_W, BAR_Z = 1.43, .615, 1.812


def light_bar():
    """Low roof bar: tray, dark spine, clear covers with seams, five lamps a side facing each way, alley lamp in each end, two feet."""
    put = M.put; mid = lambda y: BAR_X - .050 * (abs(y) / BAR_W) ** 2; deep = lambda y: .142 - .034 * float(M.step(abs(y), .44, .61)); Z = BAR_Z
    ys = [-.612, -.585, -.44, -.22, 0, .22, .44, .585, .612]; put("Bar", "Trim", M.loft([np.array([(mid(y) + sx * deep(y) * (.90 if abs(y) > .6 else 1), y, z) for sx, z in ((1, Z), (1, Z + .016), (-1, Z + .016), (-1, Z))]) for y in ys], caps=True), 1)
    sec = [(.985, .016), (.975, .046), (.90, .060), (.70, .066), (-.70, .066), (-.90, .060), (-.975, .046), (-.985, .016)]; cov = lambda y, k=1.0, h=1.0: np.array([(mid(y) + deep(y) * a * k, y, Z + .016 + (z - .016) * h) for a, z in sec])
    put("Bar", "BarGlass", M.loft([cov(-.201), cov(.201)], closed=False), 1)
    for s in (1, -1):
        R = [cov(s * .209), cov(s * .34), cov(s * .46), cov(s * .570), cov(s * .600, .95, .94), cov(s * .612, .84, .70)]; P, F = M.loft(R, closed=False); n = len(sec); F.append([5 * n + j for j in (range(n) if s > 0 else range(n)[::-1])]); f = F[-1]; F[-1] = f if M.areas(P, [f])[0][1] * s > 0 else f[::-1]; put("Bar", "BarGlass", (P, F), 1)
        put("Bar", "Trim", M.loft([np.array([(mid(.205) + (x - mid(.205)) * 1.012, s * y, Z + .016 + (z - Z - .016) * 1.03) for x, _, z in cov(.205)]) for y in (.2015, .2085)], caps=True), 1)
    put("Bar", "Dark", M.loft([np.array([(mid(y) + x, y, Z + z) for x, z in ((.080, .016), (.080, .054), (-.080, .054), (-.080, .016))]) for y in (-.56, -.30, 0, .30, .56)], caps=True), 1)
    for s, c in ((1, "LEDRed"), (-1, "LEDBlue")):
        for k in range(5):
            y = s * (.106 * (k + .5) + .012 * (k > 1)); yaw = math.atan(.10 * abs(y) / BAR_W ** 2) * s
            for f in (1, -1):
                A = frame((0 if f > 0 else math.pi) + yaw * f, 0); at = np.array([mid(y) + f * .086, y, Z + .035]); clear = f > 0 and k == 2; put("Bar", "LampFrame", brick((.010, .092, .033), at - A[0] * .004, A), 1)
                leds("Scene" if clear else "Zone_BarInner" if k < 2 else "Zone_BarOuter", "LEDWhite" if clear else c, at + A[0] * .001, A, 3, .0285, (.0245, .023))
        leds("Zone_BarOuter", c, (mid(.57), s * .565, Z + .035), frame(s * math.pi / 2), 4, .028, (.022, .022))
        zr = lambda y: float(M.from_top(mid(.5), y)[2]); x0 = mid(.5); put("Bar", "Black", M.loft([np.array([(x0 + sx * h, s * v, z) for sx, v, z in ((1, .47, a), (1, .555, b), (-1, .555, b), (-1, .47, a))]) for h, a, b in ((.060, zr(.47) - .004, zr(.555) - .004), (.056, zr(.47) + .010, zr(.555) + .012), (.040, Z - .004, Z - .004), (.040, Z + .004, Z + .004))]), 1)


def spotlight():
    """Pillar spotlight on the driver's side: lamp on a goose neck out of the foot of the windshield pillar."""
    put = M.put; p = M.from_side(2.315, 1.385); n = M.normal(p[None])[0]; lamp = np.array([2.375, p[1] + .085, 1.500]); A = frame(.10, .02)
    put("Spot", "Black", brick((.075, .050, .020), p + n * .006, np.stack([unit(np.cross((0, 1, .3), n)) * 1, unit(np.cross(n, np.cross((0, 1, .3), n))), n]), .006), 1)
    put("Spot", "Black", tube([p + n * .010, p + n * .050 + (.0, 0, .012), lamp + (-.030, 0, -.075), lamp + (-.030, 0, -.040)], .0095, 8, ref=(1, 0, 0)), 1)
    ring = lambda d, r: M.oval(lamp + A[0] * d, A[1], A[2], r, r, 20); put("Spot", "Black", M.loft([ring(d, r) for d, r in ((-.072, .020), (-.060, .048), (-.030, .070), (.018, .0775), (.036, .0770), (.030, .069))]), 1); put("Spot", "Black", M.loft([ring(-.072, .020), ring(-.0725, .010)], out=-A[0], cap=True), 1)
    put("Spot", "SpotLens", M.loft([ring(.0305, .0695), ring(.036, .045), ring(.0375, .016)], out=A[0], cap=True), 1)


def side_gear():
    """LED runner under each sill, a light in the face of each mirror, whip and puck antennas."""
    put = M.put; x0, x1 = .72, 2.38; y = float(M.from_side(1.5, .345)[1]) + .004
    for s in (1, -1):
        put("Runner", "Trim", brick((x1 - x0, .030, .036), ((x0 + x1) / 2, s * (y + .010), .322), E, .006), 1); m = 6; w = (x1 - x0 - .04) / m; A = frame(s * math.pi / 2, .12)
        for k in range(m): leds("Zone_Side", "LEDRed" if (k % 2 == 0) == (s > 0) else "LEDBlue", (x0 + .02 + w * (k + .5), s * (y + .0255), .323), A, 4, .060, (.052, .017))
        A = frame(s * .216, -.10); leds("Zone_Side", "LEDRed" if s > 0 else "LEDBlue", (2.2075, s * .998, 1.283), A, 4, .0255, (.0205, .017), .006)
    for x, y in ((.62, .20), (.30, -.22)): p = M.from_top(x, y); put("Antennas", "Black", M.loft([M.oval(p + (0, 0, h), E[0], E[1], r, r, 12) for h, r in ((-.004, .046), (.018, .045), (.030, .030))], out=(0, 0, 1), cap=True), 1)
    for x, y in ((.05, .30), (.05, -.30)): p = M.from_top(x, y); put("Antennas", "Black", M.loft([M.oval(p + (-h * .10 if h > .05 else 0, 0, h), E[0], E[1], r, r, 6) for h, r in ((-.004, .020), (.026, .016), (.036, .0042), (.40, .0024))], out=(0, 0, 1), cap=True), 1)


def rear_lights():
    """Two heads tucked under the spoiler against the back glass, and one each side of the number plate."""
    for s, c in ((1, "LEDRed"), (-1, "LEDBlue")):
        for y in (.13, .33): p = M.from_rear(y, 1.600); n = unit(M.normal(p[None])[0]); n = n * (1, s, 1); f = unit(n + (-.5, 0, 0)); l = unit(np.cross((0, 0, 1), f)); head("Zone_Rear", c, p * (1, s, 1) + f * .026, np.stack([f, l, np.cross(f, l)]), 5, .028, "Gear", .032, .030)
        p = M.from_rear(.225, 1.085); f = rows([-1, 0, .05])[0]; f = unit(f); l = unit(np.cross((0, 0, 1), f)); A = np.stack([f, l, np.cross(f, l)]); at = np.array([p[0] + float(M.hollow(.225, 1.085)), s * .205, 1.085]) + f * .014; R = np.stack([A[0], A[2], -A[1]]); head("Zone_Rear", c, at, R, 3, .027, "Gear", .028, .020)


def underbody():
    """One dark belly pan from chin to tail, wheel wells closed on the inside, nothing to see through."""
    z = lambda x: np.interp(x, [-.95, -.55, .20, 2.6, 3.5, 3.82], [.425, .405, .292, .285, .290, .300]); w = lambda x: .60 if (-.555 < x < .595 or abs(x - M.WB) < .575) else .835 if -.1 < x < 3.0 else .70
    xs = [-.95, -.62, -.5551, -.5549, .5949, .5951, 2.4679, 2.4681, 3.6179, 3.6181, 3.82]; P = np.array([(x, s * w(x), z(x)) for x in xs for s in (1, -1)]); F = [[2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2] for i in range(len(xs) - 1)]; A = M.areas(P, F); put = M.put; put("Belly", "Dark", (P, [f if a[2] < 0 else f[::-1] for f, a in zip(F, A)]), 1)
    for x0 in (.0, M.WB):
        a = np.linspace(0, np.pi, 13); q = np.array([(x0 + .02 * (x0 < 1) + .577 * math.cos(t), .601, .42 + .507 * math.sin(t)) for t in a] + [(x0 + .02 * (x0 < 1) - .577, .601, .405 if x0 < 1 else .28), (x0 + .02 * (x0 < 1) + .577, .601, .28)]); f = list(range(len(q))); put("Belly", "Dark", (q, [f if M.areas(q, [f])[0][1] > 0 else f[::-1]]))
        for s in (-1, 1): x = x0 + .02 * (x0 < 1) + s * .575; y1 = .80 if x < 0 or x > 3.2 else .895; zl = .405 if x < 0 else .28; q = np.array([(x, .60, zl), (x, y1, zl), (x, y1, .46), (x, .60, .46)]); put("Belly", "Dark", (q, [[0, 1, 2, 3] if M.areas(q, [[0, 1, 2, 3]])[0][0] * -s > 0 else [3, 2, 1, 0]]))


# ---------------------------------------------------------------- cabin
SEAT = (1.500, .365, .700)                                                    # top of the driver's cushion (photo height), middle of the driver's hips
BENCH = .62


def cabin(parts):
    """Closed, simple and dark: lining, dash, wheel, two bucket seats, console with laptop and radio, cage, bench, cargo floor."""
    put = M.put; I = lambda g, s=1: put("Cabin", "Interior", g, s); inn = lambda x, z, d: float(M.from_side(x, z)[1]) - d
    # back of the side skins above the belt: pillars and window frames seen from inside
    belt = lambda x: float(np.interp(x, [-.9, -.58, -.52, -.01, .18, .42, 1.192, 1.372, 2.6], [1.350, 1.380, 1.330, 1.335, 1.302, 1.2945, 1.268, 1.262, 1.236]))
    for p in parts:
        if isinstance(p, tuple) or p.name not in ("Door_Front", "Door_Rear", "Quarter", "Pillar_B_Front", "Pillar_B_Rear"): continue
        P, N = np.asarray(p.P0 if hasattr(p, "P0") else p.P), np.asarray(p.N0 if hasattr(p, "N0") else p.N); F = [list(f) for f in (p.F0 if hasattr(p, "F0") else p.F[:p.skin])]; F = [f[::-1] for f in F if P[f][:, 2].mean() > belt(P[f][:, 0].mean()) - .012 and P[f][:, 0].min() > -.98]
        if F: u = sorted({v for f in F for v in f}); k = {v: i for i, v in enumerate(u)}; I((P[u] - N[u] * .020 + (np.asarray(p.out)[u] * .007 if len(p.out) == len(P) else 0), [[k[v] for v in f] for f in F]), 2)
    face = lambda g, to: (g[0], [f if a @ (np.asarray(to) - np.asarray(g[0])[f].mean(0)) > 0 else f[::-1] for f, a in zip(g[1], M.areas(np.asarray(g[0]), g[1]))]); mid = (1.3, 0, 1.05)
    R = []
    for x, z0, w in ((2.62, .47, .70), (2.30, .42, .74), (1.60, .42, .76), (1.0, .42, .76), (.52, .42, .74), (.50, .70, .58), (.10, .86, .58), (-.45, .86, .58), (-.80, .86, .58)):
        b = belt(x); z1 = max(z0 + .05, .60) if x > .51 else z0 + .05; R.append(np.array([(x, 0, z0), (x, w, z0), (x, min(inn(x, .9, .08), w + .08) if x > .51 else .60, z1), (x, inn(x, 1.0, .085), b - .20), (x, inn(x, b - .05, .050), b - .055), (x, inn(x, b, .016), b + .004)]))
    I(face(M.loft(R, closed=False), mid), 2)
    X_, Y_ = (1.86, 1.5, 1.0, .5, 0, -.40, -.58), (0, .22, .44, .56, .625); I(face(M.loft([np.array([M.from_top(x + (.36 * (.43 - y * y) + .035 if x > 1.8 else 0), y * (1 if x > .2 else .95)) - (0, 0, .012 if x > 1.8 else .032) for y in Y_]) for x in X_], closed=False), mid), 2)
    I(face(M.loft([np.array([(x, y, z) for y in (0, .4, .66)]) for x, z in ((-.80, .86), (-.82, 1.20), (-.80, 1.345))], closed=False), mid), 2); I(face(M.loft([np.array([(2.62, y, z) for y in (0, .4, .74)]) for z in (.42, 1.23)], closed=False), mid), 2)
    o = M.whole(LINES["WS"]); put("Cabin", "Dark", M.loft([M.inset(o, -.016, .016), M.inset(o, .020, .016)], out=(1, 0, 1)), 1)                  # closes the joint round the windshield
    # dash: one profile across the car, hooded over the gauges
    def dash(y):
        h = .040 * (1 - float(M.step(abs(y - SEAT[1]), .13, .22))); k = .03 * (abs(y) / .78) ** 4; return np.array([(x, y * (.90 if x > 2.7 else 1), z - k) for x, z in ((2.79, 1.238), (2.60, 1.232), (2.42, 1.225 + h * .3), (2.20, 1.195 + h), (2.135 - h * .8, 1.165 + h), (2.130, 1.110), (2.165, 1.02), (2.125, .90), (2.20, .74), (2.60, .70))])
    I(M.loft([dash(y) for y in (-.80, -.55, -.12, .12, .20, .30, .43, .52, .60, .80)], closed=False, out=(-.5, 0, .8)), 1)
    A = frame(math.pi, .12); put("Cabin", "Screen", brick((.010, .235, .145), (2.128, 0, 1.085), A), 1); A = frame(math.pi, .30); put("Cabin", "Screen", brick((.008, .270, .070), (2.117, SEAT[1], 1.148), A), 1)
    # steering wheel
    c = np.array([1.975, SEAT[1], 1.085]); T = frame(math.pi, .42); r, n, m = .185, 18, 5; a = np.arange(n) * 2 * np.pi / n; b = np.arange(m) * 2 * np.pi / m; P = np.array([c + T[0] * .0165 * math.sin(v) + (T[1] * math.cos(u) + T[2] * math.sin(u)) * (r + .0165 * math.cos(v)) for u in a for v in b]); F = [[i * m + j, (i + 1) % n * m + j, (i + 1) % n * m + (j + 1) % m, i * m + (j + 1) % m] for i in range(n) for j in range(m)]; C = np.array([c + (T[1] * math.cos(u) + T[2] * math.sin(u)) * r for u in a]); s = M.areas(P, F[:1])[0] @ (P[F[0]].mean(0) - (C[0] + C[1]) / 2); I((P, F if s > 0 else [f[::-1] for f in F]))
    I(brick((.050, .140, .105), c + T[0] * .004, T, .016)); I(brick((.014, .350, .030), c, T)); I(brick((.014, .032, .170), c - T[2] * .085, T)); I(tube([c - T[0] * .02, (2.20, SEAT[1], .99)], .034, 8))
    # bucket seats: section with bolsters, swept along cushion and back; cut low at the sides so a driver fits
    S_ = lambda g, s=1: put("Cabin", "Seats", g, s); sec = lambda w, t, b: [(-w, -t * .6), (-w * .6, -t), (w * .6, -t), (w, -t * .6), (w, b), (w * .78, b + .010), (w * .56, 0), (-w * .56, 0), (-w * .78, b + .010), (-w, b)]
    x0, y0, z0 = SEAT; S_(M.loft([np.array([(x0 + x, y0 + u, z0 + z + v) for u, v in sec(w, .12, b)]) for x, z, w, b in ((-.275, -.005, .215, .015), (-.18, -.008, .240, .040), (.06, .004, .250, .045), (.19, .012, .240, .026), (.235, -.012, .222, .004))], caps=True), 2); B = []
    for h, w, b, l in ((0, .215, .035, 0), (.15, .240, .055, .012), (.34, .245, .055, 0), (.50, .222, .035, -.008), (.585, .165, .010, -.014), (.605, .115, 0, -.026)): x = x0 - .225 - h * .30 + l; B.append(np.array([(x + v, y0 + u, z0 + .02 + h) for u, v in sec(w, .115 - .06 * h, b)]))
    S_(M.loft(B, caps=True), 2); S_(brick((.085, .255, .170), (x0 - .425, y0, z0 + .715), frame(0, .20), .026), 2)
    for d in (-.06, .06): I(brick((.011, .011, .09), (x0 - .410, y0 + d, z0 + .615), frame(0, .20)), 2)
    I(brick((.42, .40, .16), (x0 - .03, y0, z0 - .19)), 2)
    # console, laptop turned to the driver, radio heads with a mike on its cord
    I(M.loft([np.array([(x, y, z) for y, z in ((-.110, .42), (-.100, t), (.100, t), (.110, .42))]) for x, t in ((1.12, .74), (1.50, .76), (1.82, .74), (2.16, .86))], caps=True)); I(tube([(1.86, -.02, .74), (1.86, -.02, .955)], .019, 8, ref=(1, 0, 0)))
    T = frame(math.pi - .32, 0); b = np.array([1.86, -.02, .965]); I(brick((.24, .330, .022), b, T, .006)); U = frame(math.pi - .32, .28); s = b - T[0] * .135 + U[2] * .118; I(brick((.014, .330, .225), s, U, .004)); put("Cabin", "Screen", brick((.004, .302, .192), s + U[0] * .0085, U), 1)
    for x, z in ((1.64, .775), (1.50, .785)): I(brick((.115, .170, .050), (x, 0, z), E, .006)); put("Cabin", "Screen", brick((.050, .070, .004), (x, .025, z + .0265)), 1)
    I(brick((.030, .050, .080), (1.72, .118, .80), frame(.2, .1), .008)); I(tube([(1.72, .118, .76), (1.69, .128, .68), (1.63, .118, .67), (1.60, .095, .75)], .006, 5))
    # cage behind the front seats: steel kick panel, frame, uprights; a second frame in front of the cargo floor
    for x1, zb, zt, w, foot in ((1.005, .42, 1.700, .66, 1.02), (.085, .88, 1.680, .60, 1.12)):
        I(brick((.020, w * 2, foot - zb), (x1, 0, (foot + zb) / 2))); I(tube(bend([(x1, -w, foot - .02), (x1, -w, 1.36), (x1, -.545, zt), (x1, .545, zt), (x1, w, 1.36), (x1, w, foot - .02)], .10, 2), .015, 6, ref=(1, 0, 0))); I(brick((.026, w * 2, .030), (x1, 0, foot + .01)))
        for y in np.linspace(-.50, .50, 9): I(M.loft([np.array([(x1 + a, y + b, z) for a, b in ((.005, 0), (-.003, .005), (-.003, -.005))]) for z in (foot, zt - .01)]))
    # moulded prisoner bench
    S_(M.loft([np.array([(BENCH + x, y, z - k) for x, z in ((.23, .44), (.255, .60), (.22, .685), (0, .665), (-.14, .690), (-.215, .84), (-.315, 1.17), (-.345, 1.235), (-.385, 1.225), (-.385, .44))]) for y, k in ((-.70, .03), (-.64, 0), (-.36, .022), (-.08, 0), (.08, 0), (.36, .022), (.64, 0), (.70, .03))], caps=True))
    I(brick((.42, .74, .22), (-.42, 0, .97), E, .02)); I(brick((.22, .30, .10), (-.36, .18, 1.13), E, .01)); I(brick((.030, .23, .065), (1.99, 0, 1.600), frame(math.pi, .1), .010))   # radio and gear boxes in the cargo area, rear view mirror


def livery(parts):
    """Printed sheets lying 2 to 3 mm off the paint: both doors below the glass, and small windows cut out of fender, quarter, bumper and liftgate.
    They are copies of the panels' own faces, so paint never pokes through. UVs come from where a point is on the car (mesa_livery.py)."""
    import bmesh, bpy, mesa_livery as A; from mathutils import Vector; ride = M.RIDE; make = {}
    for p in parts:
        if isinstance(p, tuple) or p.mat != "Paint": continue
        P, F = np.asarray(p.P), [list(f) for f in p.F[:p.skin]]
        if p.name in ("Door_Front", "Door_Rear"):
            F = [f for f in F if P[f][:, 2].max() < 1.262]; u = sorted({v for f in F for v in f}); k = {v: i for i, v in enumerate(u)}; Q, N = P[u], np.asarray(p.N)[u]; G = [[k[v] for v in f] for f in F]
            if p.name in SMOOTH: Q, G, N = M.finer(type("S", (), dict(P=Q, F=G, skin=len(G)))(), 1)
            for s in (1, -1): make.setdefault("Door", []).append(((Q + N * .0030) * (1, s, 1), G if s > 0 else [g[::-1] for g in G], N * (1, s, 1)))
            continue
        for kind, w in A.PATCHES.items():
            if p.name != {"fender": "Fender", "quarter": "Quarter", "bumper": "Bumper_Rear", "gate": "Liftgate"}[kind]: continue
            ax = 1 if "y" in w else 0; lo, hi = w["y" if ax else "x"]
            if ax: lo, hi = -hi, -lo                                          # the window is written as seen from behind: right is -y
            b = bmesh.new(); vs = [b.verts.new(q) for q in P]; [b.faces.new([vs[v] for v in f]) for f in F if len(set(f)) > 2]
            for co, no in ((lo, -1), (hi, 1)): c = Vector(); c[ax] = co; d = Vector(); d[ax] = no; bmesh.ops.bisect_plane(b, geom=b.verts[:] + b.edges[:] + b.faces[:], dist=1e-5, plane_co=c, plane_no=d, clear_outer=True)
            for co, no in ((w["z"][0] + ride, -1), (w["z"][1] + ride, 1)): bmesh.ops.bisect_plane(b, geom=b.verts[:] + b.edges[:] + b.faces[:], dist=1e-5, plane_co=(0, 0, co), plane_no=(0, 0, no), clear_outer=True)
            bmesh.ops.remove_doubles(b, verts=b.verts[:], dist=1e-5); bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS"); b.verts.index_update(); Q = np.array([v.co[:] for v in b.verts]).reshape(-1, 3); G = [[v.index for v in f.verts] for f in b.faces]; b.free()
            if not G: continue
            N = M.normal(M.land(Q))
            for s in (1,) if ax else (1, -1): make.setdefault({"fender": "Fender", "quarter": "Quarter"}.get(kind, "Rear"), []).append(((Q + N * .0022) * (1, s, 1), G if s > 0 else [g[::-1] for g in G], N * (1, s, 1), kind))
    for nm, gs in make.items():
        P, F = M.join2(*[(g[0], g[1]) for g in gs]); N = np.concatenate([g[2] for g in gs]); o = M.obj("Livery_" + nm, P, F, N, "Livery"); uv = np.concatenate([(A.slab_uv(g[0] - (0, 0, ride)) if nm == "Door" else A.patch_uv(g[3], g[0] - (0, 0, ride))) for g in gs]); vi = np.empty(len(o.data.loops), int); o.data.loops.foreach_get("vertex_index", vi); o.data.uv_layers.new(name="UV").data.foreach_set("uv", uv[vi].astype(np.float32).ravel())


SMOOTH = ("Door_Front", "Door_Rear")                                          # livery sheets split once more, so their highlights run clean


LINES = None


def fit(car, lines):
    """car: the namespace of danton_mesa_v3."""
    global M, LINES; LINES = lines
    from types import SimpleNamespace
    M = SimpleNamespace(**car); M.TONE.update(TONE); push_bar(); light_bar(); spotlight(); side_gear(); rear_lights(); underbody(); cabin(M.PARTS); livery(M.PARTS)
