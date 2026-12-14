# Furniture for the working rooms of GPD HQ (shared by OCSO and the jail), to the standard of front_desk.py and lobby.py.
# blender -b --factory-startup --python tools/blender/props/police_set.py -- <outdir> [render] [bake] [only=Desk,Steel,...]
# Each set shares one texture. Every prop is modelled at its own spot 40 studs apart, then cut loose around its own origin.
# Origin on the floor in the middle, front facing -y. Wall pieces have their back at y 0. Agency neutral: no badges or names.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from propkit import *

wood("WalnutY", "y", (.075, .032, .014), (.17, .078, .034), (.3, .155, .075), (.3, .44))
coat("White", (.72, .72, .7), .35, 40, .04, .04)
coat("Cork", (.36, .2, .095), .9, 34, .6, .35)
coat("Yellow", (.75, .5, .08), .8, 40, .05, .05)
coat("Sky", (.25, .42, .62), .8, 40, .05, .05)
coat("Cream", (.5, .465, .39), .5, 40, .04, .14)
coat("Cardboard", (.33, .205, .1), .88, 30, .25, .22)
coat("Tape", (.42, .3, .15), .3, 10, .0, .1)
coat("Laminate", (.4, .385, .355), .38, 120, .05, .06)
coat("Green", (.05, .16, .07), .5, 40, .05)
coat("Amber", (.6, .24, .03), .4, 40, .05)
fabric("SeatCloth", (.014, .026, .07), (.04, .07, .16))
def enamel(name, col):
    """Painted sheet steel: fine orange peel, a little uneven, rubbed shiny here and there"""
    m = N(name); peel = m.noise(m.pos(1, 1, 1), 55, 2, .5); blot = m.noise(m.pos(1, 1, 1), .8, 7, .66); rub = m.noise(m.pos(1, 1, 1), 3.1, 8, .7)
    m.set(m.scale_color(m.ramp(blot, [(.28, tuple(c * .86 for c in col)), (.72, col)]), m.rng(rub, .94, 1.05, .3, .7)), m.rng(rub, .3, .52, .32, .68), .0, peel, .16, .012)
enamel("SteelGrey", (.2, .215, .235)); enamel("SteelDark", (.052, .057, .066)); enamel("SteelBlue", (.03, .058, .12)); enamel("SteelRed", (.3, .022, .02))

STEP = 40.0; PROPS = {}; at = [0, None]
def prop(set_, name):
    """Start a prop: returns its group and its spot"""
    n = len([p for p in PROPS.values() if p[0] == set_]); PROPS[name] = (set_, n); return set_, T(n * STEP, 0, 0)
def B(g, M, n, x, y, z, mat, bevel=.02, seg=2, drop=()): return box(g, n, x, y, z, mat, bevel, seg, drop, M)
def screw(g, M): add(g, "Screw", lathe([(.035, 0), (.035, .012), (.02, .02), (0, .02)], 10), "Steel", M @ Rx(90))
def paper(g, M, w, h, mat="Paper", lines=True, turn=0):
    Q = M @ Rz(turn); add(g, "Sheet", cube((w, h, .014), 0), mat, Q @ T(0, 0, .007))
    if lines:
        add(g, "Head", cube((w * .6, .07, .002), 0, drop=("-z",)), "Ink", Q @ T(-w * .12, h * .4, .0155))
        for i in range(int(h * .62 / .1)): add(g, "Line", cube((w * (.78 if i % 4 else .55), .015, .002), 0, drop=("-z",)), "Ink", Q @ T(-.02, h * .28 - i * .1, .0155))

# ================================================================== Desk: desk with everything on it, and the chair
def desk(name, flip, second):
    g, M = prop("Desk", name); s_ = -1 if flip else 1; Z = 2.96
    X = lambda a, b: (a, b) if s_ > 0 else (-b, -a)
    B(g, M, "Top", (-3.25, 3.25), (-1.6, 1.6), (Z - .15, Z), "Oak", .022, 3)
    B(g, M, "EdgeBand", (-3.262, 3.262), (-1.612, 1.612), (Z - .128, Z - .028), "Dark", .012, 1, ("+z", "-z"))
    for y in (-1.3, 1.25): B(g, M, "Rail", (-3.0, 3.0), (y - .06, y + .06), (Z - .37, Z - .15), "SteelDark", .015, 1)
    for y in (-1.3, 1.25): B(g, M, "Leg", X(-3.12, -2.96), (y - .08, y + .08), (.06, Z - .15), "SteelDark", .02, 2)
    B(g, M, "Foot", X(-3.14, -2.94), (-1.5, 1.45), (.03, .14), "SteelDark", .025, 2)
    for y in (-1.35, 1.3): add(g, "Glide", lathe([(0, 0), (.08, 0), (.08, .04), (0, .04)], 14), "Rubber", M @ T(s_ * -3.04, y, 0))
    B(g, M, "Modesty", (-2.9, 2.9), (-1.38, -1.33), (.95, Z - .3), "SteelGrey", .012, 1)
    for x in (-2.6, 0, 2.6):
        for z in (1.1, Z - .45): screw(g, M @ T(x, -1.38, z))
    # pedestal: case, three drawers, bar pulls, lock, label holders
    B(g, M, "Case", X(1.5, 3.1), (-1.3, 1.36), (.12, Z - .16), "SteelGrey", .02, 2); B(g, M, "Plinth", X(1.56, 3.04), (-1.22, 1.28), (0, .13), "Rubber", .01, 1)
    for a, b in ((.17, 1.28), (1.32, 2.03), (2.07, Z - .2)):
        B(g, M, "Drawer", X(1.54, 3.06), (1.34, 1.43), (a, b), "SteelGrey", .022, 3)
        for e in (-.3, .3): add(g, "PullPost", lathe([(.028, 0), (.028, .1)], 8), "Steel", M @ T(s_ * 2.3 + e, 1.42, b - .17) @ Rx(-90))
        B(g, M, "Pull", (s_ * 2.3 - .4, s_ * 2.3 + .4), (1.5, 1.555), (b - .2, b - .14), "Steel", .02, 2)
    add(g, "Lock", lathe([(.055, 0), (.055, .02), (.04, .03), (0, .03)], 16), "Steel", M @ T(s_ * 2.86, 1.43, Z - .36) @ Rx(-90))
    B(g, M, "Label", (s_ * 2.3 - .22, s_ * 2.3 + .22), (1.43, 1.442), (.66, .84), "Paper", 0)
    D = M @ T(0, 0, Z)
    add(g, "Grommet", lathe([(.19, 0), (.19, .015), (.14, .02), (.14, .004), (0, .004)], 24), "Plastic", D @ T(s_ * .6, -1.25, 0))
    def monitor(x, y, turn):  # screen faces the worker (+y)
        Q = D @ T(x, y, 0) @ Rz(turn)
        add(g, "MonBase", cube((.95, .62, .05), .02, 2), "PlasticLight", Q @ T(0, 0, .025)); add(g, "MonNeck", cube((.22, .09, .95), .03, 2), "PlasticLight", Q @ T(0, -.1, .5) @ Rx(4))
        add(g, "MonShell", cube((2.4, .09, 1.42), .035, 3), "Plastic", Q @ T(0, .04, 1.22)); add(g, "MonHump", cube((1.35, .12, .8), .05, 3), "Plastic", Q @ T(0, -.05, 1.17))
        for i in range(7): add(g, "MonVent", cube((.9, .012, .018), 0), "Rubber", Q @ T(0, -.113, 1.34 + i * .03))
        add(g, "MonGlass", cube((2.3, .02, 1.31), .006, 1), "Glass", Q @ T(0, .085, 1.235))
    if second: monitor(-s_ * 1.75, -.75, -s_ * 12); monitor(s_ * .68, -.75, s_ * 10)
    else: monitor(-s_ * .5, -.75, 0)
    K = D @ T(-s_ * .5, .35, .005) @ Rx(-2.5); add(g, "KbBase", cube((1.75, .64, .055), .02, 2), "Plastic", K @ T(0, 0, .03))
    for r, keys in enumerate(([1] * 14, [1.5] + [1] * 11 + [1.5], [1.75] + [1] * 10 + [2.25], [2.25] + [1] * 9 + [2.75], [1.25] * 3 + [5.25] + [1.25] * 4)):
        u = 1.64 / sum(keys); x = -.82
        for w in keys: add(g, "Key", cube((w * u - .018, .1, .04), 0, drop=("-z",)), "Keys", K @ T(x + w * u / 2, .23 - r * .115, .072)); x += w * u
    add(g, "MousePad", cube((.8, .9, .018), .006, 1), "Rubber", D @ T(-s_ * .5 + 1.4, .4, .009))
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=1)
    for v in bm.verts: v.co = Vector((v.co.x * .125, v.co.y * .2, max(v.co.z, 0) ** .8 * .11 if v.co.z > 0 else 0))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4); add(g, "Mouse", bm, "Plastic", D @ T(-s_ * .5 + 1.4, .4, .018) @ Rz(8))
    # paper trays, files, phone, mug
    Q = D @ T(s_ * 2.55, -.55, 0)
    for k in range(3 if flip else 2):
        add(g, "Tray", cube((1.05, 1.35, .03), .012, 1), "SteelZ", Q @ T(0, 0, .05 + k * .3)); 
        for x in (-.51, .51): add(g, "TraySide", cube((.025, 1.35, .13), .008, 1), "SteelZ", Q @ T(x, 0, .1 + k * .3))
        for x in (-.48, .48):
            for y in (-.6, .6): add(g, "TrayPost", cube((.03, .03, .3), 0), "SteelZ", Q @ T(x, y, .16 + k * .3))
        for i in range(3): paper(g, Q @ T(0, 0, .066 + k * .3 + i * .015), .86, 1.14, ("Paper", "Cream", "Paper")[i], i == 2, (2, -3, 1)[i])
    paper(g, D @ T(s_ * 1.75, .75, 0), .95, 1.22, "Paper", True, -s_ * 8); add(g, "Pen", lathe([(0, 0), (.02, .05), (.026, .08), (.026, .66), (0, .7)], 10), "Navy", D @ T(s_ * 1.9, .9, .045) @ Rz(40) @ Rx(90))
    Q = D @ T(-s_ * 2.6, .45, 0); add(g, "Folder", cube((.98, 1.28, .03), .008, 1), "Navy", Q @ T(0, 0, .015) @ Rz(5)); add(g, "Folder", cube((.98, 1.28, .03), .008, 1), "Cream", Q @ T(.02, 0, .047) @ Rz(-4))
    Q = D @ T(s_ * 1.35, -.75, 0) if not second else D @ T(-s_ * 2.7, 1.25, 0)
    add(g, "Mug", lathe([(0, 0), (.15, 0), (.17, .02), (.175, .38), (.17, .4), (.155, .39), (.15, .32), (0, .315)], 24), "Ceramic" if flip else "Navy", Q); add(g, "Handle", tube([(.165 + .13 * math.sin(a), 0, .2 - .11 * math.cos(a)) for a in [i * math.pi / 7 for i in range(8)]], .024, 6), "Ceramic" if flip else "Navy", Q @ Rz(70))
    if not second:  # phone
        Q = D @ T(-s_ * 2.45, -.75, 0) @ Rz(s_ * 18); bm = cube((1.1, .95, .2), .035, 3)
        for v in bm.verts: v.co.z -= v.co.y * .22 if v.co.z > 0 else 0
        add(g, "Phone", bm, "Plastic", Q @ T(0, 0, .11)); Q = Q @ T(0, 0, .215) @ Rx(-12.5); add(g, "PhoneScreen", cube((.5, .24, .02), .008, 1), "Glass", Q @ T(.22, -.26, .005))
        for i in range(4):
            for j in range(3): add(g, "PhoneKey", cube((.1, .07, .03), .01, 1), "PlasticLight", Q @ T(.08 + j * .14, -.04 + i * .11, .01))
        add(g, "Handset", tube([(0, -.4, .02), (0, -.34, .06), (0, 0, .11), (0, .34, .06), (0, .4, .02)], [.085, .1, .07, .1, .085], 10), "Plastic", Q @ T(-.34, 0, .04))
desk("office_desk", False, False); desk("office_desk_b", True, True)

g, C = prop("Desk", "office_chair")  # the approved front desk chair, sitter faces -y
add(g, "Hub", lathe([(0, .3), (.16, .3), (.19, .36), (.17, .5), (.1, .54), (.1, .6)], 20), "Dark", C)
for i in range(5):
    L = C @ Rz(i * 72 + 12); bm = cube((1.02, .2, .13), .03, 2)
    for v in bm.verts:
        t = (v.co.x + .51) / 1.02; v.co.y *= 1 - .4 * t; v.co.z = v.co.z * (1 - .35 * t) - .1 * t * t
    add(g, "Leg", bm, "Dark", L @ T(.61, 0, .43)); add(g, "Stem", lathe([(.03, 0), (.03, .16)], 8), "Steel", L @ T(1.05, 0, .2))
    for s in (-1, 1): add(g, "Caster", lathe([(0, 0), (.1, 0), (.125, .015), (.125, .06), (.1, .075), (0, .075)], 14), "Rubber", L @ T(1.05, 0, .125) @ Rz(25) @ T(0, s * .055 - .0375, 0) @ Rx(-90))
add(g, "Gas", lathe([(.1, .54), (.1, 1.0), (.065, 1.01), (.065, 1.45)], 16), "SteelZ", C); add(g, "Mech", cube((.85, 1.0, .16), .05, 2), "Plastic", C @ T(0, .05, 1.5)); add(g, "Lever", tube([(.35, -.1, 0), (.75, -.1, 0), (.95, -.1, -.02)], .025, 6), "Plastic", C @ T(0, 0, 1.5))
def seat(v): v.z += .055 * math.cos(v.x * 1.5) * (1 if v.z > 0 else 0) - .07 * max(0, -v.y - .55) ** 1.3 * 2 + .06 * (v.x * .9) ** 2; return v
def back(v): h = v.z / 2.5; v.x *= 1 - .13 * max(0, h + .15) ** 2 * 2.2 - .05 * max(0, -h); v.y += .2 * math.sin(h * 3.0) * .55 - .16 * (v.x / .95) ** 2 + .1 * h; return v
add(g, "SeatPan", soft((1.95, 1.95, .1), .045, 2, lambda v: Vector((v.x, v.y, v.z + .055 * v.x ** 2 - .12 * max(0, -v.y - .55) ** 1.3))), "Plastic", C @ T(0, -.05, 1.63)); add(g, "Seat", soft((2.05, 2.05, .34), .15, 2, seat), "Fabric", C @ T(0, -.05, 1.83))
BK = C @ T(0, 1.12, 3.2); add(g, "BackFrame", soft((1.98, .1, 2.58), .045, 2, lambda v: back(v) + Vector((0, .13, 0))), "Plastic", BK); add(g, "BackPad", soft((1.84, .24, 2.42), .11, 2, back), "Fabric", BK)
add(g, "Spine", tube([(0, .35, 1.5), (0, .85, 1.5), (0, 1.22, 1.62), (0, 1.36, 1.95), (0, 1.38, 2.5), (0, 1.36, 3.0)], [.12, .12, .115, .105, .095, .07], 10), "Plastic", C)
for s in (-1, 1): add(g, "ArmPost", tube([(s * .6, .1, 1.52), (s * 1.0, .1, 1.53), (s * 1.17, .1, 1.64), (s * 1.2, .1, 1.95), (s * 1.2, .1, 2.5)], [.07, .07, .075, .075, .065], 8), "Plastic", C); add(g, "ArmPad", soft((.34, 1.15, .13), .055, 1), "Rubber", C @ T(s * 1.18, -.02, 2.56))

# ================================================================== Steel: cabinets, lockers, shelving, bench, gun rack
def cabinet(name, top):
    g, M = prop("Steel", name); B(g, M, "Case", (-.79, .79), (-.92, 1.0), (.12, 4.6), "SteelGrey", .025, 2); B(g, M, "Plinth", (-.74, .74), (-.86, .95), (0, .13), "Rubber", .01, 1)
    for k in range(4):
        z = .2 + k * 1.09; B(g, M, "Drawer", (-.74, .74), (-1.0, -.9), (z, z + 1.04), "SteelGrey", .026, 3)
        B(g, M, "PullCup", (-.3, .3), (-1.075, -.99), (z + .6, z + .68), "Steel", .025, 2); B(g, M, "PullBack", (-.3, .3), (-1.012, -.99), (z + .5, z + .68), "Dark", .004, 1)
        B(g, M, "LabelFrame", (-.28, .28), (-1.018, -.99), (z + .76, z + .95), "Steel", .008, 1); B(g, M, "Label", (-.24, .24), (-1.022, -1.01), (z + .79, z + .92), "Paper", 0); B(g, M, "LabelInk", (-.17, .1), (-1.0235, -1.02), (z + .845, z + .87), "Ink", 0)
        B(g, M, "Latch", (.4, .5), (-1.03, -.99), (z + .59, z + .67), "Plastic", .01, 1)
    add(g, "Lock", lathe([(.05, 0), (.05, .03), (.035, .04), (0, .04)], 14), "Steel", M @ T(.6, -1.0, 4.4) @ Rx(90))
    if top:
        for i in range(5): x = -.5 + i * .2; B(g, M, "Binder", (x, x + .17), (-.35, .6), (4.6, 5.65), ("Navy", "Dark", "Red", "Navy", "White")[i], .02, 2); B(g, M, "Spine", (x + .035, x + .135), (-.356, -.34), (5.15, 5.5), "Paper", 0)
        B(g, M, "Box", (.0 + .52, .78), (-.3, .5), (4.6, 4.95), "Cardboard", .012, 1)
cabinet("filing_cabinet", False); cabinet("filing_cabinet_b", True)
g, M = prop("Steel", "locker_bank"); W = .75  # one locker, 1.5 wide, stands in a row
B(g, M, "Case", (-W, W), (-.86, .95), (.3, 6.85), "SteelBlue", .012, 1); B(g, M, "Plinth", (-W, W), (-.78, .95), (0, .32), "Dark", .01, 1)
bm = cube((1.5, 1.83, .34), .01, 1)
for v in bm.verts: v.co.z += .16 * (v.co.y / .9) if v.co.z > 0 else 0  # sloped top, nothing gets left up there
add(g, "Slope", bm, "SteelBlue", M @ T(0, .04, 7.0)); B(g, M, "Door", (-.69, .69), (-.95, -.85), (.38, 6.76), "SteelBlue", .022, 2)
for z0 in (5.75, .75):
    for i in range(6): add(g, "Louvre", cube((.78, .06, .075), .018, 1), "SteelBlue", M @ T(0, -.955, z0 + i * .125) @ Rx(-28)); B(g, M, "Slot", (-.37, .37), (-.953, -.94), (z0 + i * .125 - .055, z0 + i * .125 - .025), "Rubber", 0)
B(g, M, "PlateBack", (-.26, .26), (-.966, -.945), (5.2, 5.46), "Steel", .012, 1); B(g, M, "Plate", (-.21, .21), (-.97, -.96), (5.24, 5.42), "Paper", 0); B(g, M, "PlateInk", (-.12, .12), (-.972, -.968), (5.3, 5.36), "Ink", 0)
B(g, M, "Recess", (.34, .6), (-.958, -.94), (3.2, 4.15), "Steel", .012, 1); B(g, M, "Handle", (.42, .52), (-1.05, -.95), (3.45, 3.95), "Steel", .03, 2)
add(g, "PadlockBody", cube((.2, .1, .22), .03, 2), "Brass", M @ T(.47, -1.03, 3.2)); add(g, "Shackle", tube([(-.06, 0, 0), (-.06, 0, .14), (-.03, 0, .2), (.03, 0, .2), (.06, 0, .14), (.06, 0, 0)], .018, 6), "Steel", M @ T(.47, -1.03, 3.3))
for z in (1.1, 3.6, 6.1): add(g, "Hinge", lathe([(.035, 0), (.035, .34)], 8), "Steel", M @ T(-.72, -.93, z))
g, M = prop("Steel", "storage_shelf")  # one bay, 4.4 wide
for x in (-2.1, 2.1):
    for y in (-.8, .8):
        B(g, M, "PostA", (x - .05, x + .05), (y - .012, y + .012), (0, 7.4), "SteelDark", .006, 1); B(g, M, "PostB", (x - .012 - math.copysign(.04, -x), x + .012 - math.copysign(.04, -x)), (y - .1 if y > 0 else y, y if y > 0 else y + .1), (0, 7.4), "SteelDark", .006, 1); B(g, M, "Foot", (x - .1, x + .1), (y - .1, y + .1), (0, .04), "Rubber", .01, 1)
        for i in range(17): B(g, M, "Hole", (x - .018, x + .018), (y + (-.0135 if y < 0 else .012), y + (-.012 if y < 0 else .0135)), (.5 + i * .4, .6 + i * .4), "Rubber", 0)
R_ = random.Random(5)
for i, z in enumerate((.45, 2.7, 4.95, 7.15)):
    B(g, M, "Deck", (-2.12, 2.12), (-.84, .84), (z - .05, z), "SteelGrey", .01, 1)
    for y in (-.84, .84): B(g, M, "Lip", (-2.12, 2.12), (y - .025, y + .025), (z - .17, z + .01), "SteelGrey", .012, 1)
    for x in (-1.5, 1.5): screw(g, M @ T(x, -.865, z - .08))
    if i == 3: continue
    x = -1.98
    for kind in (("box", "box", "tote"), ("binders", "box", "bag"), ("tote", "box", "box"))[i]:
        w = {"box": 1.3, "tote": 1.35, "binders": 1.2, "bag": 1.15}[kind]; Q = M @ T(x + w / 2, R_.uniform(-.06, .06), z) @ Rz(R_.uniform(-3, 3)); x += w + .05
        if kind == "box":  # file box: lid, hand hole, label
            h = R_.uniform(.95, 1.15); B(g, Q, "FileBox", (-w / 2 + .04, w / 2 - .04), (-.62, .62), (0, h), "Cardboard", .012, 1); B(g, Q, "Lid", (-w / 2 + .01, w / 2 - .01), (-.65, .65), (h - .26, h + .04), "Cardboard", .015, 1); B(g, Q, "HandHole", (-.2, .2), (-.626, -.61), (h - .46, h - .34), "Rubber", .004, 1); B(g, Q, "Label", (-.38, .38), (-.627, -.61), (.14, .48), "Paper", 0)
            for k in range(3): B(g, Q, "Ink", (-.31, .28 - k * .12), (-.629, -.62), (.4 - k * .1, .425 - k * .1), "Ink", 0)
        elif kind == "tote":
            c = "Navy" if i else "SteelGrey"; bm = cube((w - .1, 1.25, .95), .06, 3)
            for v in bm.verts: v.co.x *= 1 + .07 * v.co.z; v.co.y *= 1 + .05 * v.co.z
            add(g, "Tote", bm, c, Q @ T(0, 0, .48)); B(g, Q, "ToteLid", (-w / 2, w / 2), (-.69, .69), (.93, 1.04), "Dark", .03, 2); B(g, Q, "Clip", (-.14, .14), (-.73, -.66), (.78, 1.0), "PlasticLight", .015, 1); B(g, Q, "Label", (-.3, .3), (-.665, -.62), (.3, .56), "Paper", 0)
        elif kind == "binders":
            for k in range(6): B(g, Q, "Binder", (-.58 + k * .2, -.4 + k * .2), (-.5, .45), (0, 1.15 if k % 3 else 1.05), ("Navy", "Red", "Dark", "Navy", "Green", "White")[k], .02, 2); B(g, Q, "Spine", (-.54 + k * .2, -.44 + k * .2), (-.506, -.49), (.65, .95), "Paper", 0)
        else:  # sealed evidence bag
            add(g, "Bag", soft((w - .1, 1.0, .5), .18, 2, lambda v: Vector((v.x + .03 * math.sin(v.y * 9), v.y, v.z * (1 + .18 * math.sin(v.x * 7 + v.y * 5))))), "Cream", Q @ T(0, 0, .26)); add(g, "Seal", cube((w - .2, .18, .02), .006, 1), "Red", Q @ T(0, -.36, .5) @ Rx(18)); add(g, "Tag", cube((.5, .34, .012), 0), "Paper", Q @ T(0, .08, .56))
B(g, M, "BraceA", (-.03, .03), (.79, .805), (-2.9, 2.9), "SteelDark", 0, 1) if False else None
for s in (-1, 1): add(g, "Brace", cube((.07, .012, 6.4), 0), "SteelDark", M @ T(0, .82, 3.7) @ Ry(s * 40))
g, M = prop("Steel", "bench")  # 2 studs of bench, runs end to end
for i in range(3): B(g, M, "Slat", (-1.0, 1.0), (-.7 + i * .48, -.27 + i * .48), (1.58, 1.75), "WalnutX", .035, 2)
B(g, M, "Bearer", (-.06, .06), (-.62, .62), (1.46, 1.58), "SteelDark", .015, 1); B(g, M, "Post", (-.09, .09), (-.09, .09), (.1, 1.47), "SteelDark", .02, 2); B(g, M, "Foot", (-.12, .12), (-.6, .6), (0, .12), "SteelDark", .03, 2)
for y in (-.46, .02, .5): add(g, "Bolt", lathe([(.05, 0), (.045, .015), (0, .025)], 12), "Steel", M @ T(0, y, 1.75))

# ================================================================== Room: seating, boards, vending, bin, table, light
g, M = prop("Room", "side_chair")
for s in (-1, 1):
    add(g, "Frame", tube([(s * .92, -.85, .03), (s * .9, -.78, 1.55), (s * .9, .72, 1.5), (s * .95, .95, .03)], .055, 10), "Steel", M); add(g, "Upright", tube([(s * .9, .62, 1.5), (s * .88, .88, 2.1), (s * .84, 1.06, 3.3)], .055, 10), "Steel", M)
    for y in (-.85, .95): add(g, "Cap", lathe([(0, 0), (.08, 0), (.07, .09), (0, .09)], 12), "Rubber", M @ T(s * (.92 if y < 0 else .95), y, 0))
pad = lambda v: Vector((v.x, v.y, v.z + (.05 * math.cos(v.x * 1.5) * math.cos(v.y * 1.5) if v.z > 0 else 0) - .1 * max(0, -v.y - .5)))
bk = lambda v: Vector((v.x * (1 - .06 * max(0, v.z)), v.y + .1 * (v.x / .9) ** 2 * -1 + .06 * math.cos(v.z * 1.6) * (-1 if v.y < 0 else 1), v.z))
add(g, "SeatShell", cube((1.82, 1.72, .08), .035, 2), "Plastic", M @ T(0, -.03, 1.6)); add(g, "SeatPad", soft((1.78, 1.68, .26), .11, 2, pad), "SeatCloth", M @ T(0, -.04, 1.76))
Q = M @ T(0, .93, 2.85) @ Rx(-9); add(g, "BackShell", soft((1.8, .08, 1.5), .035, 2, bk), "Plastic", Q @ T(0, .1, 0)); add(g, "BackPad", soft((1.74, .2, 1.44), .09, 2, bk), "SeatCloth", Q)
def wallframe(g, M, w, h, mat, fr=.11):
    for s in (-1, 1): add(g, "FrameV", cube((fr, .14, h + fr), .02, 2), mat, M @ T(s * w / 2, -.07, 0)); add(g, "FrameH", cube((w + fr, .14, fr), .02, 2), mat, M @ T(0, -.07, s * h / 2))
g, M = prop("Room", "cork_board"); wallframe(g, M, 9, 4.6, "SteelZ"); add(g, "Cork", cube((9, .06, 4.6), 0, drop=("+y",)), "Cork", M @ T(0, -.04, 0))
R_ = random.Random(11)
for k, (x, z, w, h, c) in enumerate(((-3.7, .95, 1.15, 1.5, "Paper"), (-2.35, 1.2, 1.1, .85, "Yellow"), (-2.4, .05, 1.0, 1.2, "Paper"), (-3.75, -1.05, 1.1, 1.45, "Sky"), (-2.3, -1.4, 1.2, .9, "Paper"), (1.75, 1.05, 1.0, 1.35, "Paper"), (2.9, 1.2, 1.05, .9, "Cream"), (3.85, .75, .9, 1.2, "Paper"), (1.7, -.75, 1.1, 1.4, "Yellow"), (2.95, -.35, 1.0, 1.5, "Paper"), (3.9, -1.2, .95, 1.2, "Sky"))):
    Q = M @ T(x, -.076, z) @ Ry(R_.uniform(-3.5, 3.5)); add(g, "Note", cube((w, .01, h), 0, drop=("+y",)), c, Q); add(g, "Pin", lathe([(.05, 0), (.05, .04), (.02, .07), (0, .07)], 8), ("Red", "Green", "Navy")[k % 3], Q @ T(0, 0, h / 2 - .08) @ Rx(90)); add(g, "NoteHead", cube((w * .7, .004, .09), 0), "Ink", Q @ T(0, -.007, h / 2 - .24))
    for i in range(int((h - .45) / .11)): add(g, "NoteLine", cube((w * (.76 if i % 4 else .5), .004, .022), 0), "Ink", Q @ T(0, -.007, h / 2 - .4 - i * .11))
# district map in the middle: river, streets, pins
Q = M @ T(-.3, -.078, 0); add(g, "Map", cube((2.75, .01, 3.9), 0, drop=("+y",)), "Cream", Q); add(g, "River", cube((.42, .006, 3.8), 0), "Sky", Q @ T(.85, -.005, 0) @ Ry(7))
for i in range(6): add(g, "Street", cube((2.5, .005, .035 + .03 * (i % 3 == 0)), 0), "White", Q @ T(0, -.009, -1.6 + i * .62) @ Ry(2))
for i in range(5): add(g, "Avenue", cube((.035 + .03 * (i % 2), .005, 3.6), 0), "White", Q @ T(-1.1 + i * .5, -.0095, 0) @ Ry(2))
for x, z in ((-.8, 1.1), (-.2, .3), (.4, -.8), (-.95, -.5), (.1, 1.3)): add(g, "Pin", lathe([(.05, 0), (.05, .04), (.02, .07), (0, .07)], 8), "Red", Q @ T(x, 0, z) @ Rx(90))
g, M = prop("Room", "whiteboard"); wallframe(g, M, 9, 4.4, "SteelZ"); add(g, "Face", cube((9, .05, 4.4), 0, drop=("+y",)), "White", M @ T(0, -.04, 0)); B(g, M, "Ledge", (-2.2, 2.2), (-.42, -.1), (-2.34, -2.27), "SteelZ", .015, 1); B(g, M, "LedgeLip", (-2.2, 2.2), (-.44, -.41), (-2.34, -2.2), "SteelZ", .01, 1)
for x, c in ((-1.5, "Navy"), (-.8, "Red"), (-.1, "Dark")): add(g, "Marker", lathe([(0, 0), (.04, 0), (.04, .4), (.045, .4), (.045, .6), (0, .6)], 10), c, M @ T(x, -.27, -2.22) @ Ry(90))
B(g, M, "Eraser", (1.0, 1.6), (-.36, -.18), (-2.27, -2.12), "Dark", .03, 2); text(g, "Heading", "TODAY", .5, .004, "Navy", M @ T(-3.3, -.068, 1.65) @ FACE, 1.1, 2)
for i, (a, b) in enumerate(((1.6, 2.0), (2.2, 1.4), (1.3, 2.3), (1.9, 1.7), (2.4, 1.1))):
    for x, w, c in ((-4.0, a, "Navy"), (-.6, b, "Dark"), (2.4, .9, "Red" if i == 2 else "Dark")): add(g, "Stroke", tube([(x + w * t / 8, -.068, .95 - i * .55 + .035 * math.sin(t * 2.6 + i)) for t in range(9)], .014, 4), c, M)
for x in (-1.0, 2.0): add(g, "Rule", cube((.02, .004, 3.2), 0), "Navy", M @ T(x, -.068, -.3))
g, M = prop("Room", "vending_machine"); D_ = 1.3
for x in ((-1.6, -1.5), (1.5, 1.6)): B(g, M, "Side", x, (-D_, D_), (.2, 6.6), "SteelBlue", .03, 2)
B(g, M, "Top", (-1.6, 1.6), (-D_, D_), (6.45, 6.62), "SteelBlue", .04, 2); B(g, M, "Back", (-1.5, 1.5), (D_ - .1, D_), (.2, 6.5), "SteelBlue", 0); B(g, M, "Base", (-1.55, 1.55), (-1.2, 1.25), (.0, .22), "Rubber", .02, 1)
B(g, M, "Lower", (-1.55, 1.55), (-D_, -1.1), (.2, 1.75), "SteelBlue", .025, 2); B(g, M, "Column", (.78, 1.55), (-D_, -1.1), (1.7, 6.5), "SteelBlue", .025, 2); B(g, M, "Header", (-1.55, .8), (-D_, -1.1), (6.05, 6.5), "White", .025, 2); text(g, "HeaderText", "SNACKS", .3, .012, "Navy", M @ T(-.38, -1.305, 6.27) @ FACE, 1.15, 2)
B(g, M, "Liner", (-1.5, .8), (.2, .25), (1.7, 6.1), "White", 0)
for r in range(5):
    z = 1.85 + r * .84; B(g, M, "Shelf", (-1.48, .78), (-1.0, .2), (z - .04, z), "SteelZ", 0); B(g, M, "PriceStrip", (-1.48, .78), (-1.03, -1.0), (z - .07, z + .05), "White", 0)
    for k in range(5):
        x = -1.26 + k * .45; c = ("Red", "Yellow", "Sky", "Green", "Amber", "Navy", "Cream")[(r * 3 + k * 2) % 7]; B(g, M, "Price", (x - .07, x + .07), (-1.034, -1.03), (z - .045, z + .025), "Ink", 0)
        for d in (0, 1):
            Q = M @ T(x, -.86 + d * .3, z)
            if r < 3: add(g, "Snack", soft((.35, .16, .58), .06, 1, lambda v: Vector((v.x, v.y * (1 - .5 * abs(v.z) / .29), v.z))), c, Q @ T(0, 0, .3) @ Rx(6)); add(g, "SnackBand", cube((.26, .01, .14), 0), "White", Q @ T(0, -.085, .33) @ Rx(6))
            else: add(g, "Can", lathe([(0, 0), (.13, 0), (.15, .03), (.15, .5), (.12, .56), (0, .56)], 12), c, Q)
        add(g, "Coil", tube([(x + .16 * math.cos(a), -.95 + a * .028, z + .02 + .16 + .16 * math.sin(a)) for a in [i * .8 for i in range(24)]], .011, 4), "Steel", M)
B(g, M, "FlapFrame", (-1.15, .45), (-1.35, -1.28), (.55, 1.35), "Dark", .03, 2); B(g, M, "Flap", (-1.05, .35), (-1.37, -1.34), (.62, 1.28), "Plastic", .02, 2)
B(g, M, "Panel", (.9, 1.45), (-1.33, -1.28), (3.3, 5.1), "Dark", .02, 2); B(g, M, "Display", (.96, 1.39), (-1.34, -1.32), (4.75, 5.0), "Glass", .005, 1)
for i in range(4):
    for j in range(3): B(g, M, "Key", (.99 + j * .135, 1.09 + j * .135), (-1.35, -1.32), (4.5 - i * .14, 4.6 - i * .14), "PlasticLight", .01, 1)
B(g, M, "NoteSlot", (1.0, 1.35), (-1.35, -1.32), (3.7, 3.85), "Steel", .012, 1); B(g, M, "CoinReturn", (1.05, 1.3), (-1.35, -1.29), (2.5, 2.8), "Steel", .02, 2); B(g, M, "CardReader", (1.0, 1.35), (-1.39, -1.32), (3.4, 3.62), "Plastic", .02, 2)
g, M = prop("Room", "bin"); add(g, "Bin", lathe([(0, 0), (.5, 0), (.53, .03), (.64, 1.75), (.67, 1.77), (.67, 1.84), (.61, 1.84), (.58, 1.7), (.48, .2), (0, .2)], 28), "SteelDark", M); add(g, "Liner", lathe([(.685, 1.62), (.69, 1.86), (.6, 1.87), (.57, 1.5)], 28), "Dark", M)
for i in range(5): a = i * 1.9; add(g, "Scrap", soft((.4, .34, .3), .09, 1, lambda v: Vector((v.x + .05 * math.sin(v.y * 17 + a), v.y + .05 * math.sin(v.z * 19 + a), v.z + .04 * math.sin(v.x * 21)))), "Paper", M @ T(.26 * math.cos(a), .26 * math.sin(a), 1.35 + .08 * (i % 2)) @ Rz(a * 40))
g, M = prop("Room", "troffer"); fw, fd = 2.5, 5.0  # hangs in the ceiling grid: origin at ceiling height, the glowing panel is separate
for s in (-1, 1): B(g, M, "RimX", (s * 1.2 - .05, s * 1.2 + .05), (-2.5, 2.5), (-.05, .03), "White", .012, 1); B(g, M, "RimY", (-1.25, 1.25), (s * 2.45 - .05, s * 2.45 + .05), (-.05, .03), "White", .012, 1); B(g, M, "Fin", (s * .4 - .015, s * .4 + .015), (-2.4, 2.4), (-.02, .1), "White", 0)
for i in range(11): y = -2.2 + i * .44; B(g, M, "Louvre", (-1.15, 1.15), (y - .012, y + .012), (-.02, .1), "White", 0)

# ------------------------------------------------------------------ repeating surfaces, 10 x 10 studs a sheet
def carpet():
    m = N("CarpetTile"); chk = m.node("ShaderNodeTexChecker"); m.link(m.geo.outputs["Position"], chk.inputs[0]); chk.inputs["Scale"].default_value = .4; f = chk.outputs["Fac"]  # quarter-turned tiles, 2.5 studs
    wave = lambda a: m.noise(m.pos(*((3, 60, 1) if a else (60, 3, 1))), 1, 4, .7)
    mix = m.math("ADD", m.math("MULTIPLY", wave(0), f), m.math("MULTIPLY", wave(1), m.math("SUBTRACT", 1.0, f))); tuft = m.noise(m.pos(1, 1, 1), 34, 4, .75); h = m.math("ADD", m.math("MULTIPLY", mix, .55), m.math("MULTIPLY", tuft, .45))
    m.set(m.scale_color(m.ramp(h, [(.32, (.02, .026, .04)), (.5, (.048, .06, .085)), (.7, (.1, .118, .15))]), m.math("ADD", m.math("MULTIPLY", f, .1), .95)), .95, 0.0, h, .9, .05)
def acoustic():
    m = N("AcousticTile"); br = m.node("ShaderNodeTexBrick", offset=0.0, squash=1.0); m.link(m.pos(1, 1, 1), br.inputs["Vector"])
    for k, v in (("Scale", 1), ("Mortar Size", .05), ("Mortar Smooth", .1), ("Brick Width", 2.5), ("Row Height", 2.5)): br.inputs[k].default_value = v
    pit = m.rng(m.noise(m.pos(1, 1, 1), 13, 5, .8, .6), 0, 1, .36, .46); fine = m.noise(m.pos(1, 1, 1), 48, 2, .7); bar = br.outputs["Fac"]
    mix = m.node("ShaderNodeMix", data_type="RGBA"); cin = [i for i in mix.inputs if i.type == "RGBA"]; m.link(bar, mix.inputs[0]); m.link(m.ramp(pit, [(0, (.26, .255, .24)), (1, (.62, .61, .585))]), cin[0]); cin[1].default_value = (.7, .7, .68, 1)
    m.set(next(o for o in mix.outputs if o.type == "RGBA"), m.rng(bar, .95, .4), 0.0, m.math("ADD", m.math("MULTIPLY", m.math("ADD", pit, m.math("MULTIPLY", fine, .25)), m.math("SUBTRACT", 1.0, bar)), m.math("MULTIPLY", bar, 2.2)), .7, .04)
carpet(); acoustic()

only = next((a[5:].split(",") for a in args if a.startswith("only=")), None)
for g in list(GROUPS):
    if only and g not in only:
        for o in GROUPS.pop(g): bpy.data.objects.remove(o)
SCALE.update({"SteelDark": .5, "Steel": .8, "Cardboard": .8, "White": .6, "Cork": .7, "Cream": .8, "Paper": 1.3, "Ink": .5, "SteelBlue": .8, "Keys": 1.2, "SteelGrey": .8})
finish()

def cut(o, n):
    """One prop out of a finished set, back around its own origin"""
    c = o.copy(); c.data = o.data.copy(); bpy.context.collection.objects.link(c); bm = bmesh.new(); bm.from_mesh(c.data)
    cx = lambda f: f.calc_center_median().x; bmesh.ops.delete(bm, geom=[f for f in bm.faces if round(cx(f) / STEP) != n], context="FACES"); bm.transform(T(-n * STEP, 0, 0)); bm.to_mesh(c.data); bm.free(); return c

if "bake" in args:
    world().light_settings.distance = 2.5; meta = {}
    for g, o in SET.items():
        for k, q in SET.items(): q.hide_render = k != g  # the sets share the same spots, so they would shade each other
        unwrap(g, o); bake_maps(g, o)
    if not only:
        for tex in ("CarpetTile", "AcousticTile"):
            quads("sheet", None, [([(0, 0, -50), (10, 0, -50), (10, 10, -50), (0, 10, -50)], [(0, 0), (1, 0), (1, 1), (0, 1)])], tex); o = GROUPS.pop("sheet")[0]; scene.render.bake.margin = 0; bake_maps(tex, o, False); scene.render.bake.margin = 6; bpy.data.objects.remove(o); TILED.pop("sheet")
    for name, (g, n) in PROPS.items():
        if g not in SET: continue
        c = cut(SET[g], n); lo = [min(v.co[i] for v in c.data.vertices) for i in range(3)]; hi = [max(v.co[i] for v in c.data.vertices) for i in range(3)]; meta[name] = {"tex": g, "tris": write_mesh(name, c), "lo": [round(v, 3) for v in lo], "hi": [round(v, 3) for v in hi]}; bpy.data.objects.remove(c); print("PROP", name, meta[name], flush=True)
    old = json.load(open(f"{OUT}/props.json")) if only and os.path.exists(f"{OUT}/props.json") else {}; json.dump({**old, **meta}, open(f"{OUT}/props.json", "w"), indent=1)

if "render" in args:
    world(.7); cols = {g: i for i, g in enumerate(SET)}
    floor = box("F", "F", (-60, 200), (-30, 200), (-.2, 0), "Plaster", 0)
    for o in SET.values(): o.hide_render = True  # the sets share the same spots
    for g, o in SET.items():
        names = [(n, p) for p, (s, n) in PROPS.items() if s == g]; made = []; x = 0
        for n, p in names:
            c = cut(o, n); w = max(v.co.x for v in c.data.vertices) - min(v.co.x for v in c.data.vertices); z = {"cork_board": 5, "whiteboard": 5, "troffer": 3}.get(p, 0); c.matrix_world = T(x + w / 2, 60 * cols[g], z) @ Rz(180 if p.startswith("office_desk") else 0); x += w + 1.1; c.hide_render = False; made.append(c)
        for a, b, d, e in ((-.45, .45, 0, 2), (-1, 1, 2, 4), (-.6, .6, 4, 5.2)): box("Man", "Man", (x + 1 + a, x + 1 + b), (60 * cols[g] - .4, 60 * cols[g] + .4), (d, e), "PlasticLight", .08, 2)
        mid = x / 2 + .8; y = 60 * cols[g]; area((mid - 8, y - 10, 14), (mid, y, 2), 7, 2600); area((mid + 9, y - 6, 10), (mid, y, 3), 5, 900, (.85, .92, 1)); o.hide_render = True
        shoot(((g, (mid + x * .12, y - x * .95 - 4, 6.5), (mid, y, 2.6), 36),), 40)
