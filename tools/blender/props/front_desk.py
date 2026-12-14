# GPD front desk set piece: desk, computer, chair, and the bit of wall and floor around it.
# blender -b --factory-startup --python tools/blender/props/front_desk.py -- <outdir> [render] [bake]
#   render  Cycles pictures in <outdir>        bake  texture atlases + mesh data for Studio in <outdir>
# 1 unit = 1 stud. z is up, visitors stand on the -y side. All shapes and textures are made here, nothing imported.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from propkit import *

# ------------------------------------------------------------------ the desk
g = "DeskFront"
box(g, "ToeKick", (-5.5, 5.5), (-1.3, -.95), (0, .36), "Dark", .01, 1)
box(g, "Backing", (-5.62, 5.62), (-1.42, -1.2), (.32, 3.42), "Dark", .015, 1)
for s in (-1, 1):
    for i in range(16):
        x = s * (1.98 + i * .232); box(g, "Slat", (x - .078, x + .078), (-1.58, -1.4), (.34, 3.4), "Walnut", .018, 2, ("+y",))
    box(g, "TrimV", (s * 1.8 - .035, s * 1.8 + .035), (-1.63, -1.4), (.34, 3.4), "Brass", .01, 1, ("+y",))
box(g, "SealPanel", (-1.75, 1.75), (-1.57, -1.38), (.34, 3.4), "Navy", .025, 3, ("+y",))
box(g, "TrimLow", (-5.6, 5.6), (-1.64, -1.36), (.3, .36), "Brass", .012, 1)
badge(g, 1.12, T(0, -1.57, 1.9))

g = "DeskTop"
W, TOP = 5.95, 3.72
box(g, "Counter", (-W, W), (-2.05, -.62), (TOP - .26, TOP), "Stone", .035, 3)
for s in (-1, 1): box(g, "StoneLeg", (s * W - (.26 if s > 0 else 0), s * W + (.26 if s < 0 else 0)), (-2.05, -.62), (0, TOP - .262), "Stone", .03, 2, ("+z",))
box(g, "WorkTop", (-5.68, 5.68), (-1.2, 1.55), (2.62, 2.78), "Oak", .03, 3)
for s in (-1, 1):
    box(g, "SidePanel", (s * 5.6 - .06, s * 5.6 + .06), (-1.18, 1.48), (0, 2.62), "WalnutX", .015, 1)
    x0 = 4.0 if s > 0 else -5.5; box(g, "Pedestal", (x0, x0 + 1.5), (-.9, 1.38), (.12, 2.6), "Navy", .02, 2)
    for k, (a, b) in enumerate(((.18, 1.18), (1.22, 1.86), (1.9, 2.54))):
        box(g, "Drawer", (x0 + .05, x0 + 1.45), (1.36, 1.45), (a, b), "Navy", .018, 2); box(g, "Pull", (x0 + .45, x0 + 1.05), (1.44, 1.52), (b - .16, b - .1), "Steel", .012, 2)
box(g, "Riser", (-5.5, 5.5), (-1.2, -1.02), (2.78, TOP - .26), "WalnutX", .01, 1)

# ------------------------------------------------------------------ things on the desk
g = "DeskProps"
def monitor(x, y, turn):
    M = T(x, y, 2.78) @ Rz(turn)  # screen faces the worker (+y)
    add(g, "MonBase", cube((.95, .62, .05), .02, 2), "PlasticLight", M @ T(0, 0, .025)); add(g, "MonNeck", cube((.22, .09, .95), .03, 2), "PlasticLight", M @ T(0, -.1, .5) @ Rx(4))
    add(g, "MonJoint", lathe([(0, 0), (.16, 0), (.16, .14), (0, .14)], 20), "PlasticLight", M @ T(0, -.16, 1.1) @ Rx(-90))
    add(g, "MonShell", cube((2.45, .09, 1.45), .035, 3), "Plastic", M @ T(0, .04, 1.2)); add(g, "MonHump", cube((1.35, .12, .8), .05, 3), "Plastic", M @ T(0, -.05, 1.15))
    for i in range(9): add(g, "MonVent", cube((.9, .012, .018), 0), "Rubber", M @ T(0, -.113, 1.3 + i * .025))
    add(g, "MonGlass", cube((2.37, .02, 1.35), .006, 1), "Glass", M @ T(0, .085, 1.215)); add(g, "MonLed", cube((.05, .012, .012), 0), "Ceramic", M @ T(1.1, .092, .5))
monitor(-1.35, -.45, 7); monitor(1.3, -.45, -7)
K = T(-.05, .55, 2.785) @ Rx(-2.5)
add(g, "KbBase", cube((2.05, .72, .06), .02, 2), "Plastic", K @ T(0, 0, .03))
for r, keys in enumerate(([1] * 15, [1.5] + [1] * 12 + [1.5], [1.75] + [1] * 11 + [2.25], [2.25] + [1] * 10 + [2.75], [1.25] * 3 + [6.25] + [1.25] * 4)):
    u = 1.92 / sum(keys); x = -.96
    for w in keys:
        bm = cube((w * u - .016, .112, .05), 0, drop=("-z",))
        for v in bm.verts:
            if v.co.z > 0: v.co.x -= math.copysign(.011, v.co.x); v.co.y *= .8
        add(g, "Key", bm, "Keys", K @ T(x + w * u / 2, .26 - r * .128, .082)); x += w * u
bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=1)
for v in bm.verts: v.co = Vector((v.co.x * .135, v.co.y * .22, max(v.co.z, 0) ** .8 * .12 if v.co.z > 0 else 0))
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4); add(g, "Mouse", bm, "Plastic", T(1.35, .6, 2.785) @ Rz(8)); add(g, "Wheel", lathe([(0, 0), (.04, 0), (.04, .03), (0, .03)], 14), "Rubber", T(1.335, .53, 2.885) @ Ry(90))
add(g, "Mat", cube((.85, .95, .02), .008, 1), "Rubber", T(1.35, .58, 2.782))
# desk phone
P = T(-3.1, .35, 2.78) @ Rz(16); slope = P @ T(0, 0, .16) @ Rx(-14)
bm = cube((1.15, 1.0, .22), .035, 3)
for v in bm.verts: v.co.z += .0 if v.co.z < 0 else -v.co.y * .24
add(g, "PhoneBody", bm, "Plastic", P @ T(0, 0, .12)); deck = P @ T(0, 0, .235) @ Rx(-13.5)
add(g, "PhoneScreen", cube((.52, .26, .02), .008, 1), "Glass", deck @ T(.22, -.28, .005));
for i in range(4):
    for j in range(3): add(g, "PhoneKey", cube((.1, .075, .035), .012, 1), "PlasticLight", deck @ T(.08 + j * .14, -.05 + i * .115, .01))
for i in range(5): add(g, "PhoneLine", cube((.05, .06, .03), .01, 1), "Red" if i == 1 else "PlasticLight", deck @ T(.51, -.05 + i * .09, .01))
hand = deck @ T(-.36, 0, .1)
add(g, "Handset", tube([(0, -.42, 0), (0, -.36, .05), (0, -.2, .09), (0, 0, .1), (0, .2, .09), (0, .36, .05), (0, .42, 0)], [.085, .1, .075, .068, .075, .1, .085], 12), "Plastic", hand)
for s in (-1, 1): add(g, "Cup", lathe([(0, 0), (.12, 0), (.135, .03), (.13, .1), (.08, .13), (0, .13)], 20), "Plastic", hand @ T(0, s * .37, -.07))
coil = [(-.36 - .0 + .055 * math.cos(i * .9), .5 + i * .0062, .0 + .055 * math.sin(i * .9)) for i in range(70)]
add(g, "Cord", tube(coil, .016, 5), "Rubber", P @ T(0, -.02, .07))
# mug, pens, papers
M = T(2.55, .15, 2.78)
add(g, "Mug", lathe([(0, 0), (.15, 0), (.17, .02), (.175, .4), (.17, .415), (.155, .41), (.15, .33)], 32), "Ceramic", M); add(g, "MugBand", lathe([(.1752, .16), (.1775, .165), (.1782, .25), (.176, .255)], 32), "Navy", M)
add(g, "Coffee", lathe([(.152, .335), (0, .335)], 24), "Coffee", M); add(g, "MugHandle", tube([(.165 + .14 * math.sin(a), 0, .21 - .12 * math.cos(a)) for a in [i * math.pi / 9 for i in range(10)]], .024, 8), "Ceramic", M @ Rz(35))
M = T(3.35, -.6, 2.78); add(g, "PenCup", lathe([(0, 0), (.16, 0), (.165, .015), (.165, .46), (.15, .465), (.145, .05), (0, .05)], 24), "SteelZ", M)
for a, m_, l in ((12, "Navy", .75), (135, "Dark", .7), (250, "Red", .72)): add(g, "Pen", lathe([(0, 0), (.02, .05), (.028, .08), (.028, l - .05), (.02, l), (0, l)], 10), m_, M @ Rz(a) @ T(.05, 0, .05) @ Ry(9))
for i, (a, mt) in enumerate(((3, "Paper"), (-2, "Paper"), (5, "Paper"))): add(g, "Sheet", cube((.95, 1.25, .018), 0), mt, T(3.15, .62, 2.79 + i * .018) @ Rz(a))
for i in range(9): add(g, "Line", cube((.7 if i else .4, .016, .002), 0, drop=("-z",)), "Ink", T(3.15, .62, 2.836) @ Rz(5) @ T(-.15 if not i else 0, -.48 + i * .1, 0) @ Rz(180))
add(g, "FileTray", cube((1.15, 1.45, .04), .015, 1), "SteelZ", T(4.75, .2, 2.8));
for i in range(3): add(g, "Folder", cube((.98, 1.3, .035), .01, 1), ("Navy", "Oak", "Navy")[i], T(4.75, .2, 2.84 + i * .04) @ Rz((-2, 3, 1)[i]))
# on the counter: service bell and name block
B = T(3.9, -1.5, TOP); add(g, "BellBase", lathe([(0, 0), (.27, 0), (.28, .02), (.27, .05), (.2, .065), (0, .065)], 36), "Dark", B)
add(g, "Bell", lathe([(.235, .07), (.24, .085), (.228, .15), (.18, .225), (.1, .268), (.03, .28), (0, .28)], 36), "Brass", B); add(g, "BellKnob", lathe([(.018, .27), (.018, .32), (.045, .33), (.045, .345), (0, .355)], 18), "Brass", B)
S = T(-3.6, -1.45, TOP)
bm = cube((2.0, .36, .42), 0)
for v in bm.verts:
    if v.co.z > 0: v.co.y = v.co.y * .25 + .06
bmesh.ops.bevel(bm, geom=list(bm.edges), offset=.012, segments=2, profile=.5, affect="EDGES"); add(g, "NameBlock", bm, "Walnut", S @ T(0, 0, .21))
tilt = math.degrees(math.atan2(.195, .42)); face = S @ T(0, -.094, .21) @ Rx(-tilt)
add(g, "NamePlate", cube((1.86, .014, .34), .005, 1), "Brass", face @ T(0, -.004, 0)); text(g, "NameText", "FRONT DESK", .24, .012, "Ink", face @ T(0, -.014, 0) @ FACE, 1.08)

# ------------------------------------------------------------------ chair, turned a little, facing the desk
g = "Chair"; C = T(.15, 2.75, 0) @ Rz(-14)
add(g, "Hub", lathe([(0, .3), (.16, .3), (.19, .36), (.17, .5), (.1, .54), (.1, .6)], 24), "Dark", C)
for i in range(5):
    L = C @ Rz(i * 72 + 12); bm = cube((1.02, .2, .13), .03, 2)
    for v in bm.verts:
        t = (v.co.x + .51) / 1.02; v.co.y *= 1 - .4 * t; v.co.z = v.co.z * (1 - .35 * t) - .1 * t * t
    add(g, "Leg", bm, "Dark", L @ T(.61, 0, .43)); add(g, "Stem", lathe([(.03, 0), (.03, .16)], 10), "Steel", L @ T(1.05, 0, .2))
    for s in (-1, 1): add(g, "Caster", lathe([(0, 0), (.1, 0), (.125, .015), (.125, .06), (.1, .075), (0, .075)], 20), "Rubber", L @ T(1.05, 0, .125) @ Rz(25) @ T(0, s * .055 - .0375, 0) @ Rx(-90))
    add(g, "Fork", cube((.2, .07, .1), .025, 2), "Plastic", L @ T(1.05, 0, .24) @ Rz(25))
add(g, "Gas", lathe([(.1, .54), (.1, 1.0), (.065, 1.01), (.065, 1.45)], 20), "SteelZ", C); add(g, "Boot", lathe([(.135, .54), (.12, .95), (.1, .97)], 20), "Plastic", C)
add(g, "Mech", cube((.85, 1.0, .16), .05, 3), "Plastic", C @ T(0, .05, 1.5)); add(g, "Lever", tube([(.35, -.1, 0), (.75, -.1, 0), (.95, -.1, -.02)], .025, 8), "Plastic", C @ T(0, 0, 1.5))
def seat(v):
    v.z += .055 * math.cos(v.x * 1.5) * (1 if v.z > 0 else 0) - .07 * max(0, -v.y - .55) ** 1.3 * 2 + .06 * (v.x * .9) ** 2; return v
add(g, "SeatPan", soft((1.95, 1.95, .1), .045, 2, lambda v: Vector((v.x, v.y, v.z + .055 * (v.x) ** 2 - .12 * max(0, -v.y - .55) ** 1.3))), "Plastic", C @ T(0, -.05, 1.63))
add(g, "Seat", soft((2.05, 2.05, .34), .15, 3, seat), "Fabric", C @ T(0, -.05, 1.83))
def back(v):  # local x across, z up, y is thickness. Lumbar curve plus a wrap around the sitter
    h = v.z / 2.5; v.x *= 1 - .13 * max(0, h + .15) ** 2 * 2.2 - .05 * max(0, -h); v.y += .2 * math.sin(h * 3.0) * .55 - .16 * (v.x / .95) ** 2 + .1 * h; return v
BK = C @ T(0, 1.12, 3.2)
add(g, "BackFrame", soft((1.98, .1, 2.58), .045, 3, lambda v: back(v) + Vector((0, .13, 0))), "Plastic", BK); add(g, "BackPad", soft((1.84, .24, 2.42), .11, 3, back), "Fabric", BK)
add(g, "Spine", tube([(0, .35, 1.5), (0, .85, 1.5), (0, 1.22, 1.62), (0, 1.36, 1.95), (0, 1.38, 2.5), (0, 1.36, 3.0)], [.12, .12, .115, .105, .095, .07], 12), "Plastic", C)
for s in (-1, 1):
    add(g, "ArmPost", tube([(s * .6, .1, 1.52), (s * 1.0, .1, 1.53), (s * 1.17, .1, 1.64), (s * 1.2, .1, 1.95), (s * 1.2, .1, 2.5)], [.07, .07, .075, .075, .065], 10), "Plastic", C); add(g, "ArmPad", soft((.34, 1.15, .13), .055, 2), "Rubber", C @ T(s * 1.18, -.02, 2.56))

# ------------------------------------------------------------------ wall behind, and the floor
WY = 6.0; g = "Wall"
box(g, "WallBase", (-9, 9), (WY, WY + .3), (0, 11), "Plaster", 0, 1, ("+y",))
box(g, "Skirting", (-9, 9), (WY - .09, WY), (0, .5), "Dark", .02, 2, ("+y",))
for i in range(4):
    for a, b in ((.62, 4.2), (4.26, 9.6)): x = -6.12 + i * 3.06; box(g, "Panel", (x + .03, x + 3.03), (WY - .14, WY), (a, b), "Walnut", .018, 2, ("+y",))
for s in (-1, 1): box(g, "PanelTrim", (s * 6.2 - .05, s * 6.2 + .05), (WY - .18, WY), (.5, 9.7), "Brass", .012, 1, ("+y",))
box(g, "PanelCap", (-6.25, 6.25), (WY - .2, WY), (9.64, 9.76), "Brass", .015, 2, ("+y",))
g = "WallSigns"
text(g, "Letters", "GREENVILLE POLICE", .92, .1, "Steel", T(0, WY - .24, 5.15) @ FACE, 1.06, 4, .008); badge(g, 1.35, T(0, WY - .14, 7.55))
g = "FloorTiles"; bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=.5); bmesh.ops.scale(bm, vec=(18, 14, 1), verts=bm.verts); add(g, "Floor", bm, "Floor", T(0, -1, 0))

if __name__ == "__main__":
    finish()
    if "render" in args:
        world(); area((-4, -6, 10.5), (0, 0, 1), 4, 900); area((5, -3, 10.5), (0, 2, 1), 4, 700); area((0, 4.5, 10.6), (0, 6, 4), 5, 260)
        shoot((("visitor", (-5.5, -9.5, 5.6), (0, 1, 3), 32), ("front", (0, -11, 4.6), (0, 0, 3.6), 30), ("worker", (4.6, 5.6, 5.8), (-.3, 0, 2.4), 30), ("close", (-1.5, -5, 4.6), (1.5, -1, 2.6), 35)))
    if "bake" in args:
        for g, o in SET.items(): unwrap(g, o); bake_maps(g, o); write_mesh(g, o)
