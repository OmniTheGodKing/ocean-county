# Second furniture set: armory, custody, break room and garage. Same standard and rules as police_set.py, which it borrows from.
# blender -b --factory-startup --python tools/blender/props/police_set2.py -- <outdir> [render] [bake] [only=Guard,...]
# Origin on the floor in the middle, front facing -y. Agency neutral: no badges or names.
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
src = open(os.path.join(HERE, "police_set.py")).read()
exec(src[:src.index("# ================================================================== Desk")])  # materials and helpers
metal("Gunmetal", (.06, .062, .068), .42); coat("Poly", (.018, .018, .019), .6, 110, .2); coat("Stainless", (.46, .47, .48), .3, 6, 0, .05)
metal("Brushed", (.3, .31, .33), .42, "x", 70); coat("Quilt", (.1, .14, .2), .9, 50, .3, .2); coat("MattBlue", (.05, .075, .12), .62, 30, .15, .15); coat("Cabinet", (.42, .4, .36), .42, 60, .04, .05)
coat("Counter", (.07, .07, .072), .22, 8, .02, .3); coat("LedGreen", (.05, .8, .15), .4, 10); fabric("SofaCloth", (.04, .045, .055), (.1, .112, .135))
def posts(g, M, w, d, h, mat="SteelDark", r=.07):
    for x in (-1, 1):
        for y in (-1, 1): B(g, M, "Leg", (x * w - r, x * w + r), (y * d - r, y * d + r), (.03, h), mat, .02, 2); add(g, "Glide", lathe([(0, 0), (r, 0), (r, .04), (0, .04)], 12), "Rubber", M @ T(x * w, y * d, 0))

# ================================================================== Guard: armory and evidence
def rifle(g, M, kind):
    """Long gun standing on its stock, muzzle up, seen from its side. About 4.1 tall"""
    Q = M
    if kind == "rifle":
        bm = cube((.16, .62, .95), .05, 2)
        for v in bm.verts: v.co.y += -.1 * v.co.z if v.co.y < 0 else .0
        add(g, "Stock", bm, "Poly", Q @ T(0, .02, .5)); add(g, "ButtPad", cube((.17, .66, .07), .02, 1), "Rubber", Q @ T(0, .03, .03)); add(g, "Buffer", lathe([(.07, 0), (.07, .6)], 12), "Gunmetal", Q @ T(0, .1, .9))
        add(g, "Receiver", cube((.17, .36, .95), .035, 2), "Gunmetal", Q @ T(0, .04, 1.72)); add(g, "Rail", cube((.1, .06, 1.75), .01, 1), "Gunmetal", Q @ T(0, .25, 2.15))
        for i in range(14): add(g, "RailSlot", cube((.11, .03, .035), 0), "Rubber", Q @ T(0, .275, 1.4 + i * .115))
        add(g, "Grip", cube((.13, .52, .22), .05, 2), "Poly", Q @ T(0, -.3, 1.38) @ Rx(-22)); add(g, "Guard", tube([(0, -.13, 1.5), (0, -.3, 1.55), (0, -.3, 1.72), (0, -.13, 1.78)], .022, 6), "Gunmetal", Q)
        bm = cube((.11, .72, .3), .03, 2)
        for v in bm.verts: v.co.z += .22 * v.co.y ** 2
        add(g, "Mag", bm, "Gunmetal", Q @ T(0, -.44, 1.98)); add(g, "Handguard", lathe([(.1, 0), (.125, .02), (.125, 1.0), (.1, 1.03)], 14), "Poly", Q @ T(0, .06, 2.2))
        for i in range(6): add(g, "Vent", cube((.26, .05, .09), .01, 1), "Rubber", Q @ T(0, .06, 2.32 + i * .145))
        add(g, "Barrel", lathe([(.04, 0), (.04, .62), (.06, .63), (.06, .84), (.03, .85), (0, .85)], 12), "Gunmetal", Q @ T(0, .06, 3.2)); add(g, "FrontSight", cube((.04, .2, .1), .01, 1), "Gunmetal", Q @ T(0, .2, 3.33))
        add(g, "Optic", lathe([(.09, 0), (.11, .02), (.11, .34), (.09, .36)], 14), "Gunmetal", Q @ T(0, .38, 1.62)); add(g, "OpticFoot", cube((.08, .12, .2), .01, 1), "Gunmetal", Q @ T(0, .3, 1.8)); add(g, "Sling", tube([(.1, .12, .35), (.13, -.06, 1.1), (.13, -.1, 2.1), (.1, 0, 2.95)], .022, 5), "Rubber", Q)
    else:  # pump shotgun
        bm = cube((.17, .6, 1.25), .07, 3)
        for v in bm.verts: v.co.y = v.co.y * (1 - .32 * (v.co.z / 1.25 + .5)) + .05
        add(g, "Stock", bm, "Walnut", Q @ T(0, 0, .68)); add(g, "ButtPad", cube((.18, .62, .08), .03, 2), "Rubber", Q @ T(0, .05, .04)); add(g, "Receiver", cube((.17, .34, .8), .05, 2), "Gunmetal", Q @ T(0, .06, 1.66))
        add(g, "Guard", tube([(0, -.1, 1.34), (0, -.26, 1.4), (0, -.26, 1.58), (0, -.1, 1.64)], .022, 6), "Gunmetal", Q); add(g, "Port", cube((.175, .12, .3), .01, 1), "Rubber", Q @ T(0, .1, 1.72))
        add(g, "Barrel", lathe([(.05, 0), (.05, 2.1), (.035, 2.1), (.035, 1.9)], 12), "Gunmetal", Q @ T(0, .16, 2.0)); add(g, "Tube", lathe([(.052, 0), (.052, 1.55), (0, 1.57)], 12), "Gunmetal", Q @ T(0, .02, 2.0)); add(g, "Pump", lathe([(.07, 0), (.1, .03), (.1, .62), (.07, .65)], 12), "Walnut", Q @ T(0, .02, 2.35))
        for i in range(7): add(g, "PumpRib", lathe([(.102, 0), (.11, .015), (.102, .03)], 12), "Walnut", Q @ T(0, .02, 2.43 + i * .075))
        add(g, "Bead", lathe([(0, 0), (.02, 0), (.02, .04), (0, .04)], 8), "Brass", Q @ T(0, .21, 4.0) @ Rx(-90))
g, M = prop("Guard", "gun_rack")  # one bay of four, 4.4 wide, back at y .55
B(g, M, "Back", (-2.2, 2.2), (.42, .55), (.3, 6.9), "SteelDark", .02, 1); B(g, M, "Base", (-2.2, 2.2), (-.6, .55), (0, .42), "SteelDark", .03, 2); B(g, M, "Mat", (-2.1, 2.1), (-.52, .4), (.42, .46), "Rubber", .01, 1); B(g, M, "Top", (-2.2, 2.2), (-.6, .55), (6.75, 6.95), "SteelDark", .03, 2)
for x in (-2.16, 2.16): B(g, M, "Side", (x - .05, x + .05), (-.58, .5), (.4, 6.8), "SteelDark", .015, 1)
for i in range(26):
    for k in (0, 1): B(g, M, "Slot", (-1.95 + i * .156, -1.87 + i * .156), (.408, .425), (5.2 + k * .6, 5.6 + k * .6), "Rubber", 0)
B(g, M, "Rest", (-2.1, 2.1), (-.1, .42), (3.35, 3.5), "Gunmetal", .02, 1); B(g, M, "LockBar", (-2.12, 2.12), (-.42, -.34), (2.95, 3.1), "Brushed", .025, 2); B(g, M, "LockBox", (1.75, 2.1), (-.52, -.3), (2.8, 3.25), "SteelDark", .03, 2); add(g, "Key", lathe([(.06, 0), (.06, .03), (.03, .04), (0, .04)], 12), "Brass", M @ T(1.92, -.52, 3.02) @ Rx(90))
for i, k in enumerate(("rifle", "shotgun", "rifle", "rifle")):
    x = -1.62 + i * 1.02; rifle(g, M @ T(x, .0, .46), k)
    for s in (-1, 1): B(g, M, "Yoke", (x + s * .17 - .035, x + s * .17 + .035), (-.3, .1), (3.35, 3.56), "Rubber", .015, 1)
    B(g, M, "Tag", (x - .2, x + .2), (-.615, -.6), (.12, .3), "Paper", 0); B(g, M, "TagInk", (x - .12, x + .12), (-.617, -.61), (.19, .23), "Ink", 0)
for i in range(3): add(g, "AmmoBox", cube((.8, .6, .5), .03, 1), ("Green", "Cardboard", "Green")[i], M @ T(-1.4 + i * 1.1, -.05, 7.2)); add(g, "AmmoLid", cube((.84, .64, .07), .02, 1), ("Green", "Cardboard", "Green")[i], M @ T(-1.4 + i * 1.1, -.05, 7.46)); B(g, M, "AmmoLabel", (-1.65 + i * 1.1, -1.15 + i * 1.1), (-.356, -.35), (7.05, 7.25), "Paper", 0)

g, M = prop("Guard", "evidence_table"); B(g, M, "Top", (-3.5, 3.5), (-1.5, 1.5), (2.96, 3.1), "Brushed", .03, 2); B(g, M, "Shelf", (-3.2, 3.2), (-1.2, 1.2), (.7, .78), "Brushed", .015, 1); posts(g, M, 3.25, 1.25, 2.96, "Brushed")
for y in (-1.25, 1.25): B(g, M, "Apron", (-3.2, 3.2), (y - .04, y + .04), (2.72, 2.96), "Brushed", .01, 1)
def bag(x, y, w, h, turn, what):
    Q = M @ T(x, y, 3.1) @ Rz(turn); add(g, "Bag", soft((w, h, .16), .06, 2, lambda v: Vector((v.x, v.y, v.z * (1 + .35 * math.sin(v.x * 6 + v.y * 4)) + .03))), "Cream", Q @ T(0, 0, .06)); add(g, "Seal", cube((w * .98, .14, .02), .005, 1), "Red", Q @ T(0, h * .4, .13)); add(g, "Form", cube((w * .62, h * .42, .012), 0), "Paper", Q @ T(0, -h * .12, .165))
    for i in range(4): add(g, "FormLine", cube((w * (.5 - .06 * (i % 2)), .018, .004), 0), "Ink", Q @ T(0, h * .03 - i * h * .085, .172))
bag(-2.3, .1, 1.1, 1.45, 8, 0); bag(-.95, -.1, 1.0, 1.3, -6, 1)
Q = M @ T(1.0, .25, 3.1); add(g, "Scale", cube((1.2, 1.0, .22), .05, 2), "PlasticLight", Q @ T(0, 0, .11)); add(g, "Pan", cube((1.0, .7, .05), .02, 1), "Brushed", Q @ T(0, .1, .25)); add(g, "ScaleFace", cube((.5, .02, .12), 0), "Glass", Q @ T(0, -.505, .11) )
Q = M @ T(2.4, -.1, 3.1) @ Rz(-4); add(g, "Case", cube((1.4, 1.0, .5), .07, 3), "Poly", Q @ T(0, 0, .25)); add(g, "CaseSeam", cube((1.41, 1.01, .03), 0), "Rubber", Q @ T(0, 0, .3)); add(g, "CaseHandle", tube([(-.25, -.5, .25), (-.25, -.62, .25), (.25, -.62, .25), (.25, -.5, .25)], .04, 8), "Poly", Q)
for x in (-.45, .45): add(g, "CaseLatch", cube((.16, .05, .2), .015, 1), "Steel", Q @ T(x, -.51, .3))
for x, h, c in ((-2.2, 1.0, "Cardboard"), (-.6, .8, "Cardboard"), (1.5, .9, "Navy")): add(g, "Box", cube((1.35, 1.1, h), .02, 1), c, M @ T(x, 0, .78 + h / 2)); add(g, "BoxLid", cube((1.42, 1.17, .22), .02, 1), c, M @ T(x, 0, .78 + h - .06)); B(g, M, "BoxLabel", (x - .35, x + .35), (-.556, -.54), (.95, 1.25), "Paper", 0)

g, M = prop("Guard", "radio_charger")  # shelf at 3.8, six radios
B(g, M, "Shelf", (-3, 3), (-.7, .7), (3.68, 3.8), "SteelDark", .02, 2)
for x in (-2.3, 2.3): add(g, "Bracket", tube([(x, .66, 2.9), (x, .62, 3.0), (x, -.5, 3.66)], .05, 6), "SteelDark", M)
for x0 in (-1.45, 1.45):
    bm = cube((2.75, 1.05, .5), .06, 2)
    for v in bm.verts: v.co.z += .12 * v.co.y if v.co.z > 0 else 0
    add(g, "Charger", bm, "Plastic", M @ T(x0, 0, 4.05))
for i in range(6):
    x = -2.35 + i * .9 + (.2 if i > 2 else 0); Q = M @ T(x, .05, 4.25) @ Rx(-6); add(g, "Pocket", cube((.58, .5, .06), .02, 1), "Rubber", Q @ T(0, 0, .02))
    add(g, "Radio", cube((.44, .3, 1.0), .05, 3), "Poly", Q @ T(0, 0, .52)); add(g, "Grille", cube((.32, .02, .3), .005, 1), "Rubber", Q @ T(0, -.155, .42))
    for k in range(5): add(g, "GrilleBar", cube((.3, .012, .02), 0), "PlasticLight", Q @ T(0, -.168, .31 + k * .055))
    add(g, "Screen", cube((.28, .015, .17), .004, 1), "Glass", Q @ T(0, -.155, .74)); add(g, "Antenna", lathe([(.05, 0), (.045, .1), (.03, .7), (0, .72)], 10), "Rubber", Q @ T(-.12, .03, 1.02)); add(g, "Knob", lathe([(.05, 0), (.05, .1), (.035, .12), (0, .12)], 10), "PlasticLight", Q @ T(.1, .03, 1.02)); add(g, "Led", cube((.07, .02, .05), .005, 1), "LedGreen" if i != 3 else "Amber", M @ T(x, -.535, 4.05))
    if i % 2 == 0: add(g, "MicCord", tube([(.23, 0, .8), (.36, -.05, .7), (.34, -.08, .3), (.24, -.1, .1)], .018, 5), "Rubber", Q)

# ================================================================== Custody: booking desk, height chart, interview table, bunk, toilet
g, M = prop("Custody", "booking_desk")  # 14.5 wide, visitors at -y
B(g, M, "Body", (-7, 7), (-.9, .9), (.35, 3.35), "SteelBlue", .03, 2); B(g, M, "Kick", (-6.9, 6.9), (-.75, .85), (0, .36), "Brushed", .01, 1); B(g, M, "Top", (-7.25, 7.25), (-1.35, .95), (3.36, 3.6), "Brushed", .05, 3)
for i in range(6): x = -5.83 + i * 2.33; B(g, M, "Panel", (x - 1.08, x + 1.08), (-.96, -.88), (.55, 3.15), "SteelBlue", .03, 2)
B(g, M, "Rail", (-7, 7), (-1.18, -1.1), (.62, .74), "Brushed", .03, 2); B(g, M, "CuffBar", (-6.2, -3.6), (-1.28, -1.18), (2.6, 2.7), "Steel", .045, 3)
for x in (-6.1, -3.7): B(g, M, "CuffPost", (x - .06, x + .06), (-1.26, -.9), (2.58, 2.72), "Steel", .02, 1)
B(g, M, "WorkTop", (-7, 7), (.6, 2.3), (2.62, 2.78), "Laminate", .03, 2)
for x in (-6.9, 0, 6.9): B(g, M, "Gable", (x - .07, x + .07), (.9, 2.2), (0, 2.62), "SteelGrey", .015, 1)
for x0 in (-4.6, 4.6):
    B(g, M, "Pedestal", (x0 - .75, x0 + .75), (.95, 2.15), (.08, 2.6), "SteelGrey", .02, 2)
    for a, b in ((.14, 1.2), (1.24, 1.88), (1.92, 2.54)): B(g, M, "Drawer", (x0 - .7, x0 + .7), (2.13, 2.21), (a, b), "SteelGrey", .02, 2); B(g, M, "Pull", (x0 - .3, x0 + .3), (2.21, 2.28), (b - .17, b - .11), "Steel", .015, 2)
def screen(x, turn):
    Q = M @ T(x, 1.15, 2.78) @ Rz(turn); add(g, "MonBase", cube((.9, .55, .05), .02, 2), "PlasticLight", Q @ T(0, 0, .025)); add(g, "MonNeck", cube((.2, .09, .8), .03, 2), "PlasticLight", Q @ T(0, -.08, .42)); add(g, "MonShell", cube((2.3, .09, 1.38), .035, 3), "Plastic", Q @ T(0, .04, 1.12)); add(g, "MonGlass", cube((2.2, .02, 1.27), .006, 1), "Glass", Q @ T(0, .085, 1.135))
    K = M @ T(x, 1.85, 2.79); add(g, "KbBase", cube((1.7, .55, .05), .02, 2), "Plastic", K @ T(0, 0, .025))
    for r in range(4):
        for k in range(14): add(g, "Key", cube((.095, .1, .03), 0, drop=("-z",)), "Keys", K @ T(-.75 + k * .115, .18 - r * .12, .062))
screen(-3.4, 8); screen(3.4, -8)
Q = M @ T(.4, 1.5, 2.78); add(g, "Scanner", cube((1.3, 1.0, .5), .06, 3), "PlasticLight", Q @ T(0, 0, .25)); add(g, "ScanGlass", cube((.8, .6, .03), .01, 1), "Glass", Q @ T(0, -.05, .51)); add(g, "ScanLed", cube((.3, .02, .04), 0), "LedGreen", Q @ T(0, .51, .35))
for i in range(3): paper(g, M @ T(-5.6 + i * .1, 1.5, 2.78 + i * .015), .9, 1.2, "Paper", i == 2, 4 * i)
for i, x in enumerate((5.2, 6.3)): B(g, M, "Tray", (x - .5, x + .5), (-.95, .25), (3.6, 3.66), "Plastic", .02, 1); [B(g, M, "TrayLip", (x - .5 + a, x - .46 + a), (-.95, .25), (3.6, 3.82), "Plastic", .01, 1) for a in (0, .96)]; [B(g, M, "TrayEnd", (x - .5, x + .5), (y, y + .04), (3.6, 3.82), "Plastic", .01, 1) for y in (-.95, .21)]
add(g, "Wallet", cube((.45, .32, .08), .03, 2), "Walnut", M @ T(5.1, -.4, 3.7) @ Rz(20)); add(g, "Phone", cube((.3, .6, .05), .03, 2), "Glass", M @ T(6.2, -.35, 3.69) @ Rz(-12)); add(g, "Keyring", tube([(.1 * math.cos(a), .1 * math.sin(a), 0) for a in [i * .7 for i in range(9)]], .012, 5, True), "Steel", M @ T(6.5, .0, 3.69))
add(g, "Pen", lathe([(0, 0), (.026, .06), (.026, .62), (0, .68)], 8), "Navy", M @ T(-.5, -.6, 3.63) @ Rz(30) @ Rx(90)); paper(g, M @ T(-.9, -.7, 3.6), .85, 1.1, "Paper", True, -6)

g, M = prop("Custody", "height_chart")  # board 5 x 7, origin on the floor, back at y .04
B(g, M, "Board", (-2.5, 2.5), (-.06, .04), (.3, 7.3), "White", .02, 1)
for i in range(29):  # a long mark every foot. A player is 5.2 studs, about 5'9", so a foot is .9 studs
    z = .9 + i * .225; big = i % 4 == 0; B(g, M, "Mark", (-2.35, 2.35) if big else (-2.35, -1.5), (-.066, -.058), (z - (.018 if big else .01), z + (.018 if big else .01)), "Dark" if big else "Ink", 0)
    if not big: B(g, M, "Mark", (1.5, 2.35), (-.066, -.058), (z - .01, z + .01), "Ink", 0)
    if big and i < 28:  # the top label would stick out over the board
        for x in (-1.95, 1.95): B(g, M, "NumBack", (x - .3, x + .3), (-.067, -.06), (z + .04, z + .4), "White", 0); text(g, "Num", str(1 + i // 4) + "'0\"", .3, .004, "Dark", M @ T(x, -.07, z + .16) @ FACE, 1, 2)
for x in (-2.42, 2.42): B(g, M, "Edge", (x - .06, x + .06), (-.09, .04), (.25, 7.35), "Brushed", .015, 1)

g, M = prop("Custody", "interview_table"); B(g, M, "Top", (-3, 3), (-1.7, 1.7), (2.78, 2.95), "Brushed", .05, 3); B(g, M, "Apron", (-2.5, 2.5), (-1.2, 1.2), (2.6, 2.78), "SteelDark", .02, 1)
for x in (-1, 1): B(g, M, "Column", (x * 2 - .2, x * 2 + .2), (-.3, .3), (.12, 2.62), "SteelDark", .03, 2); B(g, M, "Foot", (x * 2 - .25, x * 2 + .25), (-1.4, 1.4), (0, .14), "SteelDark", .04, 2); [add(g, "Bolt", lathe([(.08, 0), (.07, .04), (0, .05)], 6), "Steel", M @ T(x * 2, y, .14)) for y in (-1.2, 1.2)]
add(g, "CuffBar", tube([(-.6, .9, 2.94), (-.6, .9, 3.12), (-.5, .9, 3.2), (.5, .9, 3.2), (.6, .9, 3.12), (.6, .9, 2.94)], .06, 10), "Steel", M)
for s in (-1, 1): B(g, M, "BarPlate", (s * .6 - .2, s * .6 + .2), (.72, 1.08), (2.94, 2.98), "Steel", .015, 1)
Q = M @ T(-1.5, -.6, 2.95); add(g, "Folder", cube((1.0, 1.3, .035), .01, 1), "Cream", Q @ T(0, 0, .018) @ Rz(7)); paper(g, Q @ T(.05, .02, .036), .86, 1.12, "Paper", True, 3); add(g, "Recorder", cube((.5, .75, .16), .04, 2), "Plastic", M @ T(1.6, -.7, 3.03) @ Rz(-10)); add(g, "RecLed", cube((.06, .06, .02), 0), "Red", M @ T(1.5, -.45, 3.115)); add(g, "Cup", lathe([(0, 0), (.14, 0), (.19, .42), (.2, .43), (.175, .42), (.13, .05), (0, .05)], 20), "White", M @ T(.9, .3, 2.95))

g, M = prop("Custody", "cell_bunk")  # head at +y
for z in (1.4, 4.9):
    B(g, M, "Pan", (-1.4, 1.4), (-3.2, 3.2), (z - .06, z + .04), "SteelGrey", .02, 1)
    for s in (-1, 1): B(g, M, "SideRail", (s * 1.4 - .05, s * 1.4 + .05), (-3.2, 3.2), (z - .16, z + .22), "SteelGrey", .025, 2); B(g, M, "EndRail", (-1.4, 1.4), (s * 3.2 - .05, s * 3.2 + .05), (z - .16, z + .22), "SteelGrey", .025, 2)
    add(g, "Mattress", soft((2.62, 6.2, .4), .12, 2, lambda v: Vector((v.x, v.y, v.z + (.025 * math.sin(v.y * 4.2) if v.z > 0 else 0)))), "MattBlue", M @ T(0, 0, z + .24))
    for i in range(5): add(g, "Welt", cube((2.63, .03, .01), 0), "Navy", M @ T(0, -2.4 + i * 1.2, z + .445))
    add(g, "Pillow", soft((1.8, .95, .34), .14, 2, lambda v: Vector((v.x, v.y, v.z * (1.15 - .3 * (v.x / .9) ** 2)))), "White", M @ T(.05, 2.45, z + .58) @ Rz(4)); add(g, "Blanket", soft((2.7, 1.5, .24), .08, 2, lambda v: Vector((v.x, v.y + .04 * math.sin(v.x * 5), v.z + .03 * math.sin(v.x * 3 + v.y * 6)))), "Quilt", M @ T(0, -2.2, z + .52))
for x in (-1.46, 1.46):
    for y in (-3.2, 3.2): B(g, M, "Post", (x - .09, x + .09), (y - .09, y + .09), (.04, 5.7), "SteelGrey", .025, 2); B(g, M, "Plate", (x - .2, x + .2), (y - .2, y + .2), (0, .05), "SteelGrey", .01, 1)
for i in range(4): B(g, M, "Rung", (1.42, 1.54), (-2.95, -1.95), (2.0 + i * .75, 2.1 + i * .75), "SteelGrey", .03, 2)
B(g, M, "LadderSide", (1.42, 1.54), (-1.98, -1.88), (1.5, 5.2), "SteelGrey", .025, 2)

g, M = prop("Custody", "cell_toilet")  # back at y 1.1
B(g, M, "Cabinet", (-.8, .8), (.1, 1.1), (0, 3.0), "Stainless", .06, 3); bm = cube((1.6, .3, .85), .03, 2)
for v in bm.verts: v.co.y -= .12 if v.co.z > 0 else 0
add(g, "Splash", bm, "Stainless", M @ T(0, 1.0, 3.35)); add(g, "Basin", lathe([(.62, .02), (.6, .04), (.52, 0), (.42, -.22), (.12, -.3), (0, -.3)], 28), "Brushed", M @ T(0, .52, 3.02)); add(g, "BasinRim", lathe([(.6, 0), (.66, 0), (.66, .05), (.6, .05)], 28), "Stainless", M @ T(0, .52, 3.0)); add(g, "Drain", lathe([(.07, 0), (.07, .015), (0, .015)], 12), "Dark", M @ T(0, .52, 2.73))
add(g, "Spout", tube([(0, .9, 3.35), (0, .75, 3.42), (0, .62, 3.36)], [.06, .05, .045], 10), "Steel", M)
for x in (-.3, .3): add(g, "Button", lathe([(.08, 0), (.08, .04), (.06, .06), (0, .06)], 14), "Steel", M @ T(x, .84, 3.5) @ Rx(90))
bm = lathe([(.0, 0), (.42, 0), (.5, .06), (.55, .6), (.66, 1.18), (.68, 1.26), (.64, 1.32), (.5, 1.32), (.44, 1.24), (.34, .9), (.14, .74), (0, .72)], 32)
for v in bm.verts: v.co.y *= 1.18
add(g, "Bowl", bm, "Stainless", M @ T(0, -.42, 0)); add(g, "BowlNeck", cube((.95, .7, 1.1), .12, 3), "Stainless", M @ T(0, .1, .6)); add(g, "Water", lathe([(.3, 0), (0, 0)], 20), "Glass", M @ T(0, -.42, .86)); add(g, "Flush", lathe([(.11, 0), (.11, .04), (.08, .06), (0, .06)], 16), "Steel", M @ T(.5, .1, 2.2) @ Rx(90)); add(g, "Roll", lathe([(.07, 0), (.2, 0), (.2, .4), (.07, .4)], 18), "Paper", M @ T(-.6, .0, 2.0) @ Ry(90))

# ================================================================== Rest: break room, briefing, garage
def table(name, w, d, top, wood_):
    g, M = prop("Rest", name); B(g, M, "Top", (-w / 2, w / 2), (-d / 2, d / 2), (2.74, 2.91), top, .03, 3)
    for y in (-1, 1): B(g, M, "Apron", (-w / 2 + .3, w / 2 - .3), (y * (d / 2 - .22) - .04, y * (d / 2 - .22) + .04), (2.5, 2.74), "SteelDark", .01, 1)
    posts(g, M, w / 2 - .22, d / 2 - .22, 2.74); return g, M
table("table", 6, 3.2, "Laminate", 0)
g, M = prop("Rest", "podium"); bm = cube((2.2, 1.5, 3.4), .03, 2)
B(g, M, "Base", (-1.25, 1.25), (-.85, .85), (0, .22), "Dark", .03, 2); add(g, "Body", bm, "Walnut", M @ T(0, 0, 1.9)); B(g, M, "PanelTrim", (-.85, .85), (-.79, -.74), (.6, 3.2), "WalnutY", .03, 2)
for a, b, c, d in ((-.95, -.87, .5, 3.3), (.87, .95, .5, 3.3), (-.95, .95, 3.22, 3.3), (-.95, .95, .5, .58)): B(g, M, "Bead", (a, b), (-.79, -.745), (c, d), "Brass", .01, 1)
add(g, "Desk", cube((2.5, 1.95, .14), .03, 2), "WalnutX", M @ T(0, .05, 3.72) @ Rx(-10)); add(g, "Stop", cube((2.3, .07, .12), .02, 1), "WalnutX", M @ T(0, .92, 3.62) @ Rx(-10)); add(g, "Gooseneck", tube([(.7, -.7, 3.8), (.7, -.72, 4.3), (.62, -.6, 4.62), (.5, -.35, 4.75)], .028, 8), "Dark", M); add(g, "Mic", lathe([(.03, 0), (.06, .03), (.07, .2), (.04, .26), (0, .27)], 12), "Rubber", M @ T(.5, -.36, 4.75) @ Rx(-70)); paper(g, M @ T(-.2, .1, 3.8) @ Rx(-10), .95, 1.2, "Paper", True, 180)
g, M = prop("Rest", "sofa")  # 6.4 wide, sits facing -y
B(g, M, "Plinth", (-3.1, 3.1), (-1.15, 1.35), (.22, .6), "Dark", .03, 2); add(g, "FrontRail", soft((5.4, 2.3, .52), .08, 1), "SofaCloth", M @ T(0, .05, .84))
for x in (-2.8, 2.8):
    for y in (-.95, 1.15): add(g, "Foot", lathe([(0, 0), (.1, 0), (.14, .24), (0, .24)], 14), "Walnut", M @ T(x, y, 0))
puff = lambda v: Vector((v.x, v.y, v.z + (.07 * math.cos(v.x * 1.5) * math.cos(v.y * 1.3) if v.z > 0 else 0)))
for i in (-1, 0, 1):
    add(g, "Cushion", soft((1.7, 2.1, .62), .18, 2, puff), "SofaCloth", M @ T(i * 1.73, -.22, 1.32)); add(g, "BackCushion", soft((1.68, .62, 1.6), .22, 2, lambda v: Vector((v.x, v.y - (.08 * math.cos(v.x * 1.5) * math.cos(v.z * 1.5) if v.y < 0 else 0), v.z))), "SofaCloth", M @ T(i * 1.73, .72, 2.35) @ Rx(-9))
add(g, "BackFrame", soft((6.3, .45, 2.5), .12, 2), "SofaCloth", M @ T(0, 1.22, 1.75))
for s in (-1, 1): add(g, "Arm", soft((.58, 2.65, 1.75), .16, 2), "SofaCloth", M @ T(s * 2.92, .08, 1.35))
add(g, "Throw", soft((.95, .4, .95), .16, 2, lambda v: Vector((v.x * (1 - .12 * abs(v.z)), v.y * (1.2 - .5 * v.x ** 2 - .5 * v.z ** 2), v.z))), "SeatCloth", M @ T(-2.0, .15, 2.1) @ Rx(-18) @ Ry(8))
g, M = prop("Rest", "kitchen_run"); W = 5.5  # 11 wide of cabinets, fridge on the -x end (matches the stand-in), back at y 1.1
B(g, M, "Toe", (-W, W), (-.85, 1.1), (0, .32), "Dark", .01, 1); B(g, M, "Carcass", (-W, W), (-1.02, 1.1), (.32, 3.08), "Cabinet", .01, 1); B(g, M, "Top", (-W - .04, W + .04), (-1.2, 1.1), (3.08, 3.28), "Counter", .03, 3); B(g, M, "Upstand", (-W, W), (1.02, 1.1), (3.28, 3.7), "Counter", .015, 1)
for i in range(6):
    x = -W + .917 + i * 1.833; B(g, M, "Door", (x - .88, x + .88), (-1.1, -1.01), (.4, 2.32 if i in (0, 1, 4, 5) else 3.0), "Cabinet", .02, 2)
    if i in (0, 1, 4, 5): B(g, M, "Drawer", (x - .88, x + .88), (-1.1, -1.01), (2.38, 3.0), "Cabinet", .02, 2); B(g, M, "Pull", (x - .35, x + .35), (-1.2, -1.14), (2.68, 2.74), "Steel", .02, 2)
    B(g, M, "PullV", (x + (.65 if i % 2 == 0 else -.65) - .03, x + (.65 if i % 2 == 0 else -.65) + .03), (-1.2, -1.14), (1.6, 2.2), "Steel", .02, 2)
    B(g, M, "Upper", (x - .9, x + .9), (-.05, 1.1), (5.9, 8.1), "Cabinet", .01, 1); B(g, M, "UpperDoor", (x - .88, x + .88), (-.13, -.04), (5.93, 8.07), "Cabinet", .02, 2); B(g, M, "PullV", (x + (.65 if i % 2 == 0 else -.65) - .03, x + (.65 if i % 2 == 0 else -.65) + .03), (-.23, -.17), (6.1, 6.7), "Steel", .02, 2)
B(g, M, "SinkRim", (-.95, .95), (-.75, .6), (3.27, 3.31), "Steel", .012, 1); B(g, M, "SinkBowl", (-.82, .82), (-.62, .42), (3.29, 3.318), "Dark", .004, 1); add(g, "Tap", tube([(0, .75, 3.28), (0, .75, 4.1), (0, .62, 4.35), (0, .3, 4.38), (0, .12, 4.2)], .055, 10), "Steel", M); add(g, "TapLever", tube([(.0, .75, 3.6), (.3, .7, 3.72)], .035, 8), "Steel", M)
Q = M @ T(4.5, .25, 3.28); add(g, "CoffeeBase", cube((.95, 1.1, .16), .04, 2), "Plastic", Q @ T(0, 0, .08)); add(g, "CoffeeBack", cube((.95, .4, 1.35), .05, 2), "Plastic", Q @ T(0, .34, .75)); add(g, "CoffeeHead", cube((.97, 1.05, .36), .06, 2), "Plastic", Q @ T(0, 0, 1.36)); add(g, "Pot", lathe([(0, 0), (.3, 0), (.36, .1), (.34, .42), (.24, .58), (.26, .62), (0, .62)], 22), "Glass", Q @ T(0, -.12, .17)); add(g, "PotHandle", tube([(0, -.4, .55), (0, -.62, .5), (0, -.62, .25), (0, -.44, .2)], .035, 7), "Plastic", Q @ T(0, 0, .17)); add(g, "Led", cube((.08, .02, .05), 0), "Red", Q @ T(.3, -.53, 1.36))
Q = M @ T(2.7, .25, 3.28); add(g, "Micro", cube((1.8, 1.25, 1.05), .05, 2), "Brushed", Q @ T(0, 0, .56)); add(g, "MicroDoor", cube((1.25, .05, .85), .02, 2), "Glass", Q @ T(-.22, -.63, .56)); add(g, "MicroPanel", cube((.36, .05, .85), .015, 1), "Plastic", Q @ T(.65, -.63, .56)); [add(g, "MicroKey", cube((.08, .02, .06), 0), "PlasticLight", Q @ T(.55 + a * .1, -.66, .3 + b * .11)) for a in range(3) for b in range(4)]
for i, c in enumerate(("Ceramic", "Navy", "Red", "Ceramic")): add(g, "Mug", lathe([(0, 0), (.15, 0), (.175, .03), (.175, .38), (.155, .39), (.15, .3), (0, .3)], 18), c, M @ T(-3.2 + i * .46, .55 - .12 * (i % 2), 3.28)); add(g, "MugHandle", tube([(.16 + .12 * math.sin(a), 0, .2 - .11 * math.cos(a)) for a in [k * math.pi / 5 for k in range(6)]], .024, 5), c, M @ T(-3.2 + i * .46, .55 - .12 * (i % 2), 3.28) @ Rz(-60))
add(g, "Towels", lathe([(.06, 0), (.3, 0), (.3, 1.0), (.06, 1.0)], 22), "Paper", M @ T(-3.9, .4, 3.32)); add(g, "TowelPost", lathe([(.35, 0), (.35, .04), (.04, .05), (.04, 1.15), (0, 1.17)], 18), "Steel", M @ T(-3.9, .4, 3.28)); add(g, "Fruit", lathe([(0, 0), (.3, 0), (.5, .28), (.52, .3), (.46, .28), (.28, .06), (0, .05)], 24), "Walnut", M @ T(-4.8, -.3, 3.28))
for a in range(4): add(g, "Apple", lathe([(0, 0), (.1, .01), (.17, .12), (.14, .26), (.05, .29), (0, .26)], 14), ("Red", "Green", "Amber", "Red")[a], M @ T(-4.8 + .18 * math.cos(a * 1.6), -.3 + .18 * math.sin(a * 1.6), 3.36))
Q = M @ T(-7.0, 0, 0); B(g, Q, "Fridge", (-1.3, 1.3), (-.95, 1.1), (.15, 6.6), "Stainless", .05, 3); B(g, Q, "FridgeFoot", (-1.2, 1.2), (-.85, 1.0), (0, .18), "Dark", .01, 1)
for a, b in ((.22, 4.35), (4.42, 6.55)): B(g, Q, "FridgeDoor", (-1.3, 1.3), (-1.12, -.98), (a, b), "Stainless", .045, 3)
for a, b in ((2.6, 4.1), (4.65, 5.7)): add(g, "FridgeBar", tube([(-1.02, -1.12, a), (-1.02, -1.3, a + .04), (-1.02, -1.3, b - .04), (-1.02, -1.12, b)], .045, 8), "Steel", Q)
paper(g, Q @ T(.3, -1.125, 5.3) @ Rx(90), .8, 1.0, "Yellow", True, 3); add(g, "Magnet", lathe([(.07, 0), (.07, .03), (0, .03)], 10), "Red", Q @ T(.3, -1.14, 5.72) @ Rx(90))
g, M = prop("Rest", "workbench"); B(g, M, "Top", (-4.5, 4.5), (-1.2, 1.2), (2.96, 3.25), "Oak", .03, 2); posts(g, M, 4.25, 1.0, 2.96, "SteelDark", .1); B(g, M, "Shelf", (-4.2, 4.2), (-.9, 1.0), (.6, .7), "SteelDark", .015, 1); B(g, M, "Drawers", (2.2, 4.1), (-1.05, .9), (1.5, 2.96), "SteelRed", .02, 2)
for k in range(3): z = 1.56 + k * .46; B(g, M, "Drawer", (2.26, 4.04), (-1.14, -1.04), (z, z + .42), "SteelRed", .02, 2); B(g, M, "Pull", (2.4, 3.9), (-1.2, -1.14), (z + .32, z + .37), "Steel", .012, 1)
B(g, M, "Peg", (-4.5, 4.5), (1.08, 1.16), (4.1, 7.8), "SteelGrey", .015, 1)
for i in range(22):
    for j in range(9): B(g, M, "Hole", (-4.25 + i * .4, -4.2 + i * .4), (1.074, 1.082), (4.35 + j * .4, 4.4 + j * .4), "Rubber", 0)
P_ = lambda x, z: M @ T(x, .98, z)
for i in range(5): l = 1.5 - i * .17; add(g, "Wrench", cube((.1, .04, l), .015, 1), "Steel", P_(-3.9 + i * .36, 6.5 - (l - 1.5) / 2)); add(g, "WrenchEnd", lathe([(.07, 0), (.14, 0), (.14, .05), (.07, .05)], 12), "Steel", P_(-3.9 + i * .36, 6.5 - (l - 1.5) / 2 - l / 2) @ Rx(90)); add(g, "WrenchJaw", cube((.24, .05, .16), .02, 1), "Steel", P_(-3.9 + i * .36, 6.5 - (l - 1.5) / 2 + l / 2))
for i, c in enumerate(("Red", "Yellow", "Red", "Navy")): add(g, "DriverHandle", lathe([(0, 0), (.08, .02), (.09, .3), (.06, .42), (0, .42)], 10), c, P_(-1.6 + i * .34, 6.6)); add(g, "DriverShaft", lathe([(.025, -.7), (.025, 0)], 8), "Steel", P_(-1.6 + i * .34, 6.6))
add(g, "HammerHandle", lathe([(.06, 0), (.075, .5), (.05, 1.3), (0, 1.32)], 10), "Oak", P_(.3, 5.6)); add(g, "HammerHead", cube((.62, .16, .2), .04, 2), "Gunmetal", P_(.3, 6.95))
add(g, "Saw", cube((1.5, .03, .4), 0), "Steel", P_(1.7, 6.7) @ Ry(8)); add(g, "SawGrip", cube((.4, .1, .5), .08, 2), "Walnut", P_(2.6, 6.6)); add(g, "Hose", tube([(.45 * math.cos(a) * (1 + .03 * (i % 3)), -.05 - i * .004, .45 * math.sin(a)) for i, a in enumerate([k * .5 for k in range(38)])], .045, 6), "Amber", P_(3.6, 6.4))
for i, c in enumerate(("Red", "Amber", "Navy", "White")): add(g, "Spray", lathe([(0, 0), (.15, 0), (.15, .62), (.08, .7), (.08, .8), (0, .8)], 14), c, M @ T(-4.1 + i * .4, .7, 3.25))
Q = M @ T(-2.6, -.6, 3.25); add(g, "ViseBase", lathe([(.42, 0), (.42, .08), (.25, .12), (.25, .3), (0, .3)], 18), "SteelBlue", Q); add(g, "ViseBody", cube((.5, 1.0, .4), .06, 2), "SteelBlue", Q @ T(0, .1, .48)); [add(g, "Jaw", cube((.8, .16, .42), .03, 2), "SteelBlue", Q @ T(0, y, .7)) for y in (-.35, .1)]; add(g, "Screw", lathe([(.05, 0), (.05, .6)], 10), "Steel", Q @ T(0, -.4, .48) @ Rx(90)); add(g, "ViseBar", tube([(-.45, -.95, .48), (.45, -.95, .48)], .03, 8), "Steel", Q)
add(g, "Drill", cube((.3, .95, .35), .08, 2), "Amber", M @ T(.4, -.3, 3.85)); add(g, "DrillGrip", cube((.26, .3, .55), .07, 2), "Poly", M @ T(.4, .0, 3.5)); add(g, "DrillBattery", cube((.4, .55, .2), .04, 2), "Poly", M @ T(.4, .0, 3.35)); add(g, "Chuck", lathe([(.11, 0), (.12, .15), (.05, .28), (.02, .5), (0, .5)], 12), "Gunmetal", M @ T(.4, -.77, 3.85) @ Rx(90))
for x, w, c in ((-3.1, 1.4, "SteelRed"), (-1.2, 1.2, "Cardboard"), (.6, 1.5, "Poly")): add(g, "Bin", cube((w, 1.3, .8), .05, 2), c, M @ T(x, 0, 1.1)); add(g, "BinLid", cube((w + .06, 1.36, .1), .03, 1), c, M @ T(x, 0, 1.52))
g, M = prop("Rest", "tool_chest"); B(g, M, "Case", (-2, 2), (-.95, .95), (.45, 4.15), "SteelRed", .04, 2); B(g, M, "TopMat", (-1.9, 1.9), (-.86, .86), (4.15, 4.19), "Rubber", .01, 1)
for k, h in enumerate((.95, .8, .62, .48, .42)): z = .52 + sum((.95, .8, .62, .48, .42)[:k]) + k * .04; B(g, M, "Drawer", (-1.9, 1.9), (-1.04, -.94), (z, z + h), "SteelRed", .025, 2); B(g, M, "Pull", (-1.8, 1.8), (-1.1, -1.02), (z + h - .12, z + h - .05), "Brushed", .015, 1)
for x in (-1.7, 1.7):
    for y in (-.7, .7): add(g, "Wheel", lathe([(0, 0), (.2, 0), (.22, .03), (.22, .15), (.2, .18), (0, .18)], 18), "Rubber", M @ T(x - .09, y, .22) @ Ry(90)); add(g, "Fork", cube((.28, .16, .22), .02, 1), "Steel", M @ T(x, y, .4))
add(g, "PushBar", tube([(2.0, -.6, 3.6), (2.25, -.6, 3.6), (2.25, .6, 3.6), (2.0, .6, 3.6)], .05, 8), "Steel", M); add(g, "Socket", cube((1.1, .7, .14), .04, 2), "Poly", M @ T(-1.0, .1, 4.26)); [add(g, "SocketBit", lathe([(.05, 0), (.07, 0), (.07, .12), (.04, .12)], 10), "Steel", M @ T(-1.4 + a * .16, -.05 + b * .2, 4.33)) for a in range(6) for b in range(2)]; add(g, "Rag", soft((.9, .7, .08), .03, 2, lambda v: Vector((v.x, v.y, v.z + .05 * math.sin(v.x * 9) * math.cos(v.y * 8)))), "Red", M @ T(.9, .1, 4.26) @ Rz(20))
g, M = prop("Rest", "extinguisher"); add(g, "Tank", lathe([(0, 0), (.27, 0), (.3, .04), (.3, 1.2), (.24, 1.36), (.1, 1.45), (.1, 1.52), (0, 1.52)], 28), "SteelRed", M @ T(0, 0, 2.9)); add(g, "Label", lathe([(.303, .45), (.304, .46), (.304, .95), (.303, .96)], 28), "Paper", M @ T(0, 0, 2.9)); add(g, "LabelBand", lathe([(.306, .78), (.307, .79), (.307, .88), (.306, .89)], 28), "Red", M @ T(0, 0, 2.9)); add(g, "Valve", cube((.16, .2, .2), .03, 2), "Brushed", M @ T(0, 0, 4.5)); add(g, "Lever", cube((.1, .5, .04), .015, 1), "Dark", M @ T(0, -.15, 4.66) @ Rx(12)); add(g, "Grip", cube((.1, .45, .05), .015, 1), "Dark", M @ T(0, -.15, 4.52)); add(g, "Gauge", lathe([(.07, 0), (.07, .04), (0, .04)], 14), "White", M @ T(.1, 0, 4.5) @ Ry(90)); add(g, "Hose", tube([(0, .1, 4.5), (.2, .2, 4.42), (.38, .1, 4.0), (.38, 0, 3.4)], .04, 8), "Rubber", M); add(g, "Nozzle", lathe([(.09, 0), (.05, .3), (.04, .34)], 12), "Rubber", M @ T(.38, 0, 3.1)); B(g, M, "Bracket", (-.1, .1), (.28, .36), (2.8, 4.3), "Steel", .01, 1); add(g, "Strap", lathe([(.31, 0), (.315, .01), (.315, .09), (.31, .1)], 28), "Steel", M @ T(0, 0, 3.2))

tail = src[src.index("only = next("):]
tail = tail.replace('    if not only:\n        for tex in ("CarpetTile"', '    if False:\n        for tex in ("CarpetTile"')
SCALE.update({"SteelRed": .8, "Brushed": .8, "Stainless": .8, "Cabinet": .6, "MattBlue": .7, "Laminate": .6, "Counter": .6, "Poly": .9, "SofaCloth": .8})
exec(tail)
