# GPD lobby around the approved front desk: tall stone hall at the entrance, low walnut ceiling over the desk and waiting area.
# blender -b --factory-startup --python tools/blender/props/lobby.py -- <outdir> [bake] [render] [game]
# game = the version that goes in the station: openings for the working side doors, no painted-on doors or entrance frame.
# x is right as you walk in, +y is toward the back wall (y 6), z up. The desk (front_desk.py) sits at x 11.5.
# In the building: building z = -x, building x = 37.9 - y.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from propkit import *
import front_desk  # the desk is only here to cast its contact shadow, its own bake stays as approved

DESK = 11.5
HW, BW = 20.1, 5.9       # side walls, stone face of the back wall
RY, RH = -12.0, 14.2     # where the low ceiling ends, how high it is
FY, TOP = -29.9, 36.6    # front wall, high ceiling
PW, GY = 16.67, -39.8    # entrance opening half width, glass line
GAME = "game" in args; SIDE = (-25.15, 2.5, 8.4)  # garage and briefing doors: middle, half width, top (interiors/gpd.js)

# ------------------------------------------------------------------ extra materials
def blocks(name, w, h, joint, stops, rough, grout, bump=.4, speck=(.95, 1.05), vein=0.0):
    """Cut stone in a straight grid. Every block is its own cut, so the 10 stud texture repeats without a seam"""
    m = N(name); br = m.node("ShaderNodeTexBrick", offset=0.0, squash=1.0); m.link(m.pos(1, 1, 1), br.inputs["Vector"])
    for k, v in (("Scale", 1), ("Mortar Size", joint), ("Mortar Smooth", .3), ("Brick Width", w), ("Row Height", h)): br.inputs[k].default_value = v
    sn = m.node("ShaderNodeVectorMath", operation="SNAP"); m.link(m.geo.outputs["Position"], sn.inputs[0]); sn.inputs[1].default_value = (w, h, 1)
    wn = m.node("ShaderNodeTexWhiteNoise"); m.link(sn.outputs[0], wn.inputs[0])
    ad = m.node("ShaderNodeVectorMath", operation="MULTIPLY_ADD"); m.link(wn.outputs["Color"], ad.inputs[0]); ad.inputs[1].default_value = (30, 30, 30); m.link(m.geo.outputs["Position"], ad.inputs[2])
    st = m.node("ShaderNodeVectorMath", operation="MULTIPLY"); m.link(ad.outputs[0], st.inputs[0]); st.inputs[1].default_value = (.55, 1.5, 1)
    c = m.noise(st.outputs[0], .8, 9, .62, .7); s = m.noise(m.pos(1, 1, 1), 22, 4, .7)
    f = m.math("MULTIPLY", m.rng(s, speck[0], speck[1], .3, .7), m.rng(wn.outputs["Value"], .93, 1.05))
    mix = m.node("ShaderNodeMix", data_type="RGBA"); ci = [i for i in mix.inputs if i.type == "RGBA"]; m.link(br.outputs["Fac"], mix.inputs[0]); m.link(m.scale_color(m.ramp(c, stops), f), ci[0]); ci[1].default_value = (*grout, 1)
    h_ = m.math("ADD", m.math("SUBTRACT", 1.0, br.outputs["Fac"]), m.math("MULTIPLY", s, .12))
    m.set(next(o for o in mix.outputs if o.type == "RGBA"), m.rng(c, rough[0], rough[1], .3, .7), 0.0, h_, bump, .03)
blocks("Lime", 5, 2.5, .022, [(.25, (.5, .45, .365)), (.5, (.6, .55, .46)), (.78, (.69, .645, .555))], (.42, .6), (.2, .175, .14))

def plaster_tile():
    """Painted wall that repeats every 10 studs: noise read on a 4D donut"""
    m = N("PlasterT"); sep = m.node("ShaderNodeSeparateXYZ"); m.link(m.geo.outputs["Position"], sep.inputs[0]); k = 2 * math.pi / 10; r = 10 / (2 * math.pi)
    u, v = (m.math("MULTIPLY", sep.outputs[i], k) for i in (0, 1)); c = m.node("ShaderNodeCombineXYZ")
    for i, e in enumerate((m.math("COSINE", u), m.math("SINE", u), m.math("COSINE", v))): m.link(m.math("MULTIPLY", e, r), c.inputs[i])
    w = m.math("MULTIPLY", m.math("SINE", v), r)
    def nz(scale, detail):
        n = m.node("ShaderNodeTexNoise", noise_dimensions="4D"); m.link(c.outputs[0], n.inputs["Vector"]); m.link(w, n.inputs["W"]); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail; return n.outputs[0]
    g = nz(14, 4); b = nz(.5, 5); m.set(m.ramp(b, [(.3, (.6, .585, .545)), (.7, (.665, .65, .61))]), m.rng(b, .72, .86, .3, .7), 0.0, g, .3, .02)
plaster_tile()
wood("WalnutY", "y", (.075, .032, .014), (.17, .078, .034), (.3, .155, .075), (.3, .44))
SCALE.update({"Bronze": .3, "Cork": .6, "White": .5, "Cream": .8})
coat("NavyStone", (.016, .032, .085), .13, 12, .02, .35)
coat("Cream", (.5, .465, .39), .2, 10, .02, .14)
coat("Bronze", (.05, .042, .036), .38, 50, .05)
coat("Cork", (.36, .2, .095), .9, 34, .6, .35)
coat("White", (.72, .72, .7), .35, 40, .04, .04)
coat("Soil", (.03, .018, .01), .95, 14, 1.0, .5)
coat("Stem", (.12, .16, .05), .6, 20, .2, .3)
coat("Yellow", (.75, .5, .08), .8, 40, .05, .05)
coat("Sky", (.25, .42, .62), .8, 40, .05, .05)
def leaf():
    m = N("Leaf"); r = m.geo.outputs["Random Per Island"]; n = m.noise(m.pos(1, 1, 1), 5, 6, .65)
    m.set(m.scale_color(m.ramp(n, [(.25, (.018, .06, .018)), (.55, (.035, .115, .03)), (.8, (.075, .19, .05))]), m.rng(r, .7, 1.3)), m.rng(n, .3, .46), 0.0, n, .25, .02)
leaf()
fabric("SeatCloth", (.014, .026, .07), (.04, .07, .16))
fabric("RugField", (.02, .032, .07), (.05, .07, .13)); fabric("RugEdge", (.3, .24, .14), (.5, .42, .28))

def flag_art(kind, w=760, h=400):
    a = np.zeros((h, w, 3), np.float32); yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    def star(cx, cy, R, c):
        ang = np.arctan2(xx - cx, -(yy - cy)); d = np.hypot(xx - cx, yy - cy); t = np.abs((ang / (2 * math.pi / 5)) % 1 - .5) * 2  # 1 at a tip, 0 in a notch
        th = (1 - t) * math.pi / 5; ri = R * .382; e = R * ri * math.sin(math.pi / 5) / (ri * np.sin(math.pi / 5 - th) + R * np.sin(th)); a[d < e] = c
    if kind == "us":
        a[:] = np.where((np.floor(yy / (h / 13)) % 2 == 0)[..., None], (.5, .02, .035), (.8, .79, .77)); ch, cw = h * 7 / 13, w * .4; a[(yy < ch) & (xx < cw)] = (.016, .03, .12)
        for r in range(9):
            for c in range(6 if r % 2 == 0 else 5): star(cw * (c * 2 + (1 if r % 2 == 0 else 2)) / 12, ch * (r + 1) / 10, h * .0308, (.8, .79, .77))
    else:
        a[:] = (.014, .03, .1); a[yy > h * .8] = (.6, .4, .12); a[(yy > h * .7) & (yy < h * .76)] = (.6, .4, .12); 
        def inside(k, cx, cy):  # shield shape, k = half height in pixels
            hit = np.zeros((h, w), bool); P = [(cx + x * k, cy - y * k) for x, y in shield_outline()]
            for (x0, y0), (x1, y1) in zip(P, P[1:] + P[:1]):
                if y0 != y1: hit ^= ((y0 > yy) != (y1 > yy)) & (xx < (x1 - x0) * (yy - y0) / (y1 - y0) + x0)
            return hit
        a[inside(h * .31, w * .5, h * .36)] = (.6, .4, .12); a[inside(h * .255, w * .5, h * .36)] = (.014, .03, .1); a[inside(h * .15, w * .5, h * .36)] = (.6, .4, .12)
    im = bpy.data.images.new("flag_" + kind, w, h, float_buffer=True); im.colorspace_settings.name = "Non-Color"; px = np.ones((h, w, 4), np.float32); px[..., :3] = np.flipud(a); im.pixels.foreach_set(px.ravel())
    m = N("Flag_" + kind); t = m.node("ShaderNodeTexImage"); t.image = im; uv = m.node("ShaderNodeUVMap"); uv.uv_map = "src"; m.link(uv.outputs[0], t.inputs[0])
    m.set(m.scale_color(t.outputs[0], m.rng(m.noise(m.pos(1, 1, 1), 60, 2, .6), .9, 1.06, .3, .7)), .62, 0.0, m.noise(m.pos(1, 1, 1), 90, 2, .6), .2, .01)
flag_art("us"); flag_art("gpd")

# ------------------------------------------------------------------ shell: stone, plaster, floor, walnut
S = lambda x, y, z, f: slab("ShellStone", "Lime", "Lime", x, y, z, f)
P = lambda x, y, z, f: slab("ShellPlaster", "PlasterT", "PlasterT", x, y, z, f)
for x, z in (((-HW, -2.75), (0, RH + .4)), ((-2.75, 2.75), (8.35, RH + .4)), ((2.75, 5.25), (0, RH + .4)), ((17.75, HW), (0, RH + .4)), ((5.25, 17.75), (9.7, RH + .4))): S(x, (BW, BW + .3), z, "yxXz")
for s, f in ((-1, "X"), (1, "x")):
    x = (-HW - .3, -HW) if s < 0 else (HW, HW + .3)
    if GAME: d0, d1 = SIDE[0] - SIDE[1], SIDE[0] + SIDE[1]; S(x, (FY, d0), (0, RH + .4), f); S(x, (d1, BW), (0, RH + .4), f); S(x, (d0, d1), (SIDE[2], RH + .4), f)
    else: S(x, (FY, BW), (0, RH + .4), f)
    P(x, (FY, RY + .01), (RH + .4, TOP), f)
    S((s * PW, s * HW) if s > 0 else (-HW, -PW), (FY - .3, FY), (0, TOP), "Y")          # front wall each side of the entrance
    S((PW, PW + .3) if s > 0 else (-PW - .3, -PW), (GY - .4, FY), (0, TOP), f)
    for y in (RY - .55, (RY + FY) / 2, FY + .55):  # stone piers up the side walls of the hall
        a, b = sorted((s * (HW - .35), s * HW)); S((a, b), (y - .55, y + .55), (0, TOP), "xyY" if s > 0 else "XyY")
S((-HW, HW), (RY, RY + .6), (15.3, TOP), "y")
P((-HW, HW), (FY, RY), (TOP, TOP + .3), "z"); P((-PW, PW), (GY - .4, FY), (TOP, TOP + .3), "z")
for y in (RY - .5, -18, -24, FY + .5): P((-HW, HW), (y - .45, y + .45), (TOP - 1.3, TOP), "zyY")
for x in (-13.4, -4.8, 4.8, 13.4): P((x - .45, x + .45), (FY, RY), (TOP - 1.29, TOP), "zxX")
F = lambda x, y: slab("ShellFloor", "Floor", "Floor", x, y, (-.2, 0), "Z")
F((-HW, HW), (FY, BW + .1)); F((-PW, PW), (GY - .6, FY)); F((-2.6, 2.6), (BW + .1, 8))
n = 66
for i in range(n):
    x = -HW + .3 + i * (2 * HW - .6) / (n - 1); board("ShellWood", (x - .16, x + .16), (RY + .1, BW), (RH, RH + .34), "y")
for k in range(4): board("ShellWood", (-HW, HW), (RY - .35, RY + .2), (RH - .45 + k * .49, RH + .03 + k * .49), "x")   # edge of the low ceiling
for s in (-1, 1):
    for i in range(11): x = s * (10.6 + i * .86); board("ShellWood", (x - .17, x + .17), (RY - .5, RY), (15.75, TOP - 1.3), "z")
for x0 in (-HW, 0): slab("CeilingBack", "PlasterT", "Dark", (x0, x0 + HW), (RY, BW), (RH + .36, RH + .6), "z")
slab("CeilingBack", "PlasterT", "Dark", (-HW, HW), (BW - .04, BW), (RH, RH + .4), "y")
for s, f in ((-1, "X"), (1, "x")): a, b = sorted((s * (HW - .04), s * HW)); slab("CeilingBack", "PlasterT", "Dark", (a, b), (RY + .2, BW), (RH, RH + .4), f)

# ------------------------------------------------------------------ fixtures: trims, signs, seal, entrance frame, light housings
g = "Fixtures"; GL = "Glow"
MATS["GlowM"] = N("GlowM"); MATS["GlowM"].set((1, .9, .75), 1.0)
def skirt(x, y, d):  box(g, "Skirting", x, y, (0, .55), "Bronze", .02, 1, d)
skirt((-HW, -2.95), (BW - .1, BW), ("+y", "-z")); skirt((2.95, HW), (BW - .1, BW), ("+y", "-z"))
for s in (-1, 1):
    a, b = sorted((s * (HW - .1), s * HW)); 
    for c, d in (((FY, SIDE[0] - SIDE[1] - .15), (SIDE[0] + SIDE[1] + .15, BW)) if GAME else ((FY, BW),)): skirt((a, b), (c, d), ("+x" if s > 0 else "-x", "-z"))
    a, b = sorted((s * PW, s * (PW - .1))); skirt((a, b), (GY, FY), ("+x" if s > 0 else "-x", "-z"))
    a, b = sorted((s * (HW - .42), s * HW)); box(g, "Belt", (a, b), (FY, RY - .35), (RH + .15, RH + .6), "Brass", .04, 2, ("+x" if s > 0 else "-x",))
    for y in (-16.9, -25.2):  # tall slot lights between the piers
        a, b = sorted((s * (HW - .14), s * HW)); d = ("+x" if s > 0 else "-x",)
        for e in (-1, 1): box(g, "SlotSide", (a, b), (y + e * .34 - .07, y + e * .34 + .07), (17, 32.4), "Brass", .02, 1, d)
        for z in (17, 32.4): box(g, "SlotEnd", (a, b), (y - .41, y + .41), (z - .07, z + .07), "Brass", .02, 1, d)
        a, b = sorted((s * (HW - .05), s * HW)); box(GL, "Slot", (a, b), (y - .28, y + .28), (17.07, 32.33), "GlowM", 0, 1, d)
for z in (RH - .5, RH + 1.52): box(g, "EdgeTrim", (-HW, HW), (RY - .42, RY - .3), (z - .05, z + .05), "Brass", .015, 1, ("-x", "+x"))
box(GL, "EdgeLed", (-HW, HW), (RY - .1, RY), (RH - .5, RH - .44), "GlowM", 0)
text("Signs", "HallName", "GREENVILLE POLICE DEPARTMENT", 1.55, .08, "Bronze", T(0, RY - .06, 17.9) @ FACE, 1.06, 3, .012)
badge("Signs", 3.5, T(0, RY - .02, 23.6))
for s, y, w in ((-1, -16.75, "HONOR"), (-1, -25.15, "SERVICE"), (1, -16.75, "COMMUNITY"), (1, -25.15, "COURAGE")): text("Signs", "WallText", w, 1.15, .07, "Bronze", T(s * (HW - .05), y, 10.6) @ Rz(-90 * s) @ FACE, 1.1, 3)

# ring lights
for R, z, dx, dy in ((4.6, 25.5, 0, 0), (3.3, 28, .9, -.6), (2.1, 30.3, -.8, .7)):
    M = T(dx, -21 + dy, z); add(g, "Ring", lathe([(R - .17, .02), (R - .17, .5), (R - .13, .54), (R + .13, .54), (R + .17, .5), (R + .17, .02)], 72), "Brass", M); add(GL, "RingGlow", lathe([(R - .15, .03), (R - .15, 0), (R + .15, 0), (R + .15, .03)], 72), "GlowM", M)
    for k in range(3): a = k * 2.094 + R; add(g, "Cable", tube([(R * math.cos(a), R * math.sin(a), .5), (R * .25 * math.cos(a), R * .25 * math.sin(a), TOP - z)], .022, 5), "Steel", M)
add(g, "Rose", lathe([(0, 0), (1.5, 0), (1.6, .06), (1.6, .2)], 40), "Brass", T(0, -21, TOP - .2))
CANS = [(x, y) for y in (3.2, -2.6, -8.6) for x in (-16.2, -9.8, -3.2, 3.2, 9.8, 16.2)]
for x, y in CANS:
    add(g, "Can", lathe([(.3, .12), (.3, .0), (.42, -.03), (.45, .0), (.45, .12)], 24), "Brass", T(x, y, RH - .06)); add(GL, "CanGlow", lathe([(0, .03), (.3, .03)], 20), "GlowM", T(x, y, RH - .06))
# staff door, shut. Walnut leaf, narrow window, kick plate
if not GAME:
    for s in (-1, 1): box(g, "DoorJamb", (s * 2.6 - .17, s * 2.6 + .17), (BW - .14, BW + .5), (0, 8.5), "Bronze", .03, 2, ("-z",))
    box(g, "DoorHead", (-2.76, 2.76), (BW - .14, BW + .5), (8.2, 8.52), "Bronze", .03, 2); y = BW + .24
    for a, b, c, d in ((-2.43, .75, .03, 8.2), (1.55, 2.43, .03, 8.2), (.75, 1.55, .03, 3.2), (.75, 1.55, 7.2, 8.2)): box(g, "DoorLeaf", (a, b), (y, y + .2), (c, d), "Walnut", 0, 1, ("+y",))
    box(g, "DoorGlass", (.75, 1.55), (y + .08, y + .12), (3.2, 7.2), "Glass", 0)
    for a, b, c, d in ((.68, .78, 3.13, 7.27), (1.52, 1.62, 3.13, 7.27), (.68, 1.62, 3.12, 3.22), (.68, 1.62, 7.18, 7.28)): box(g, "DoorBead", (a, b), (y - .04, y + .02), (c, d), "Brass", .012, 1)
    box(g, "Kick", (-2.35, 2.35), (y - .02, y + .02), (.1, 1.0), "Steel", .008, 1); add(g, "Rosette", lathe([(0, 0), (.14, 0), (.14, .05), (0, .07)], 24), "Steel", T(2.0, y, 3.5) @ Rx(90))
    add(g, "Lever", tube([(0, 0, 0), (0, -.2, 0), (-.06, -.25, 0), (-.5, -.26, 0)], [.05, .05, .05, .04], 10), "Steel", T(2.0, y, 3.5))
box(g, "Reader", (3.1, 3.5), (BW - .1, BW), (3.7, 4.4), "Plastic", .03, 2, ("+y",)); box(GL, "ReaderLed", (3.2, 3.4), (BW - .11, BW - .09), (4.2, 4.24), "GlowM", 0)
text("Signs", "DoorSign", "POLICE ONLY", .46, .06, "Bronze", T(0, BW - .05, 9.1) @ FACE, 1.1, 3)
# entrance: bronze frame and four glass doors (the panes are real Roblox glass)
if not GAME:
    fr = lambda x, z, d=.45: box(g, "Frame", x, (GY - d / 2, GY + d / 2), z, "Bronze", .025, 1)
    for x in (-PW + .2, -11.6, 11.6, PW - .2): fr((x - .16, x + .16), (0, TOP - .05))
    for x in (-6.5, 6.5): fr((x - .2, x + .2), (0, TOP - .05), .6)
    fr((-.16, .16), (0, TOP - .05))
    for z in (14.7, 21.4, 28): fr((-PW, PW), (z - .14, z + .14), .4)
    fr((-6.5, 6.5), (8.55, 8.95), .6); fr((-PW, -6.6), (.0, .3), .5); fr((6.6, PW), (.0, .3), .5); fr((-PW, PW), (TOP - .35, TOP), .5)
    for s in (-1, 1):
        for k in (0, 1):
            x0 = s * (.2 + k * 3.08); x1 = s * (.2 + (k + 1) * 3.03); a, b = sorted((x0, x1)); q = lambda x, z: box(g, "DoorFrame", x, (GY - .09, GY + .09), z, "Bronze", .02, 1)
            q((a, a + .24), (.05, 8.5)); q((b - .24, b), (.05, 8.5)); q((a, b), (.05, .62)); q((a, b), (8.2, 8.5)); xh = (b - .5) if (k == 0) == (s > 0) else (a + .5)
            for e in (-1, 1): add(g, "PullBar", tube([(xh, GY + e * .1, 3.1), (xh, GY + e * .34, 3.1), (xh, GY + e * .36, 3.2), (xh, GY + e * .36, 5.6), (xh, GY + e * .34, 5.7), (xh, GY + e * .1, 5.7)], .05, 8), "Brass")
# wall screen frame, left wall
M = T(-HW, -3.9, 8.2) @ Rz(90); add(g, "Tv", cube((6.4, .22, 3.7), .04, 2), "Plastic", M @ T(0, -.13, 0)); add(g, "TvGlass", cube((6.24, .02, 3.54), 0), "Glass", M @ T(0, -.245, 0))

# ------------------------------------------------------------------ floor art: the seal set in the hall floor, rug, door mat
g = "FloorArt"; C = T(0, -21, 0)
flat = lambda n, r0, r1, z, mt: add(g, n, lathe([(r1, 0), (r1, z), (r0, z)], 72), mt, C)
flat("Edge", 5.72, 5.9, .03, "Brass"); flat("Band", 4.2, 5.72, .022, "NavyStone"); flat("Inner", 4.05, 4.2, .03, "Brass"); flat("Field", 0, 4.05, .022, "Cream")
shield(g, 3.1, C, (0, .03, .038, .046), "NavyStone")
for word, mid, flip in (("GREENVILLE POLICE", 90, 1), ("DEPARTMENT", 270, -1)):
    for i, ch in enumerate(word):
        if ch == " ": continue
        a = mid - flip * (i - (len(word) - 1) / 2) * 9.4; r = 4.96; text(g, "SealText", ch, 1.0, .012, "Brass", C @ T(r * math.cos(math.radians(a)), r * math.sin(math.radians(a)), .027) @ Rz(a - 90 if flip == 1 else a + 90), res=3)
box(g, "RugEdge", (-17.1, -9.9), (-10.7, 2.9), (0, .034), "RugEdge", .01, 1, ("-z",)); box(g, "Rug", (-16.7, -10.3), (-10.3, 2.5), (0, .044), "RugField", .008, 1, ("-z",))
box(g, "Mat", (-6.3, 6.3), (GY + .9, GY + 5.9), (0, .02), "Rubber", .006, 1, ("-z",))
for i in range(32): y = GY + 1.02 + i * .153; box(g, "MatRib", (-6.2, 6.2), (y, y + .085), (.015, .042), "Dark", 0, 1, ("-z",))

# ------------------------------------------------------------------ waiting bench: three padded seats on a steel beam (front is -y)
g = "Bench"
box(g, "Beam", (-3.15, 3.15), (-.13, .13), (1.02, 1.24), "Dark", .03, 2)
for s in (-1, 1):
    box(g, "Post", (s * 2.1 - .1, s * 2.1 + .1), (-.1, .1), (.12, 1.05), "SteelZ", .02, 2)
    bm = cube((.26, 2.0, .13), .04, 2)
    for v in bm.verts: v.co.z += -.05 * (v.co.y / 1.0) ** 2 if v.co.z > 0 else 0
    add(g, "Foot", bm, "Steel", T(s * 2.1, .1, .085))
pad = lambda v: Vector((v.x, v.y, v.z + (.05 * math.cos(v.x * 1.6) * math.cos(v.y * 1.6) if v.z > 0 else 0) - .09 * max(0, -v.y - .5)))
bk = lambda v: Vector((v.x * (1 - .05 * max(0, v.z)), v.y - .07 * (v.x / .9) ** 2 + .05 * math.cos(v.z * 1.5) * (-1 if v.y < 0 else 1), v.z))
for i in (-1, 0, 1):
    x = i * 2.1
    add(g, "SeatShell", cube((1.84, 1.8, .09), .04, 2), "WalnutY", T(x, -.1, 1.36)); add(g, "SeatPad", soft((1.8, 1.76, .3), .12, 2, pad), "SeatCloth", T(x, -.12, 1.55))
    B = T(x, .86, 2.75) @ Rx(-11); add(g, "BackShell", cube((1.82, .08, 1.9), .035, 2), "Walnut", B @ T(0, .13, 0)); add(g, "BackPad", soft((1.78, .24, 1.84), .1, 2, bk), "SeatCloth", B)
    add(g, "Bracket", tube([(0, 0, 0), (0, .62, .06), (0, .84, .3), (0, 1.06, 1.2)], [.075, .075, .07, .05], 8), "Dark", T(x, 0, 1.2))
for i in range(4):
    x = -3.15 + i * 2.1; add(g, "Arm", tube([(x, .05, 1.2), (x, .05, 2.05), (x, -.02, 2.2), (x, -.1, 2.25)], .045, 8), "SteelZ"); add(g, "ArmTop", cube((.2, 1.25, .09), .035, 2), "WalnutY", T(x, -.2, 2.3))
INST[g] = [T(x, y, 0) @ Rz(r) for x, y, r in ((-18.4, -.1, 90), (-18.4, -7.7, 90), (-8.7, -.1, -90), (-8.7, -7.7, -90), (-18.3, -16.75, 90), (18.3, -16.75, -90))]

# ------------------------------------------------------------------ plant: real leaves in a stone planter
g = "Plant"; R_ = random.Random(3)
add(g, "Pot", lathe([(0, 0), (.72, 0), (.76, .04), (1.0, 1.75), (1.02, 1.8), (.98, 1.84), (.9, 1.83), (.87, 1.6)], 40), "Cream"); add(g, "Soil", lathe([(.88, 1.62), (.5, 1.68), (0, 1.7)], 24), "Soil")
add(g, "PotBand", lathe([(.955, 1.36), (.975, 1.37), (.99, 1.5), (.975, 1.51)], 40), "Brass")
def leaf_at(base, yaw, length, width, droop, rise):
    bm = bmesh.new(); L = []; n = 6
    for i in range(n + 1):
        t = i / n; w = width * math.sin(math.pi * (t ** .75)) ** .8 * (1 - .12 * t) if 0 < i < n else .004
        out = length * t * math.cos(rise) + .1 * droop * t * t; z = length * t * math.sin(rise) - droop * t * t * length
        L.append([(out, s * w, z + .17 * abs(s) * w + (.03 * math.sin(t * 9 + s) * abs(s))) for s in (-1, 0, 1)])
    for flip in (0, 1):
        V = [[bm.verts.new((p[0], p[1], p[2] - (.006 if flip else 0))) for p in r] for r in L]
        for a, b in zip(V, V[1:]):
            for k in range(2): q = (a[k], b[k], b[k + 1], a[k + 1]); bm.faces.new(q[::-1] if flip else q)
    bm.faces.layers.int.new("spun"); add(g, "Leaf", bm, "Leaf", T(*base) @ Rz(yaw))
for i in range(30):
    a = i * 137.5; k = i / 29; h = 2.5 + 3.1 * k; r = .16 + .2 * R_.random(); ar = math.radians(a); lean = (1 - k) * .75 + .12
    x, y = math.cos(ar), math.sin(ar); tip = (x * lean, y * lean, h); add(g, "Stem", tube([(x * r * .6, y * r * .6, 1.6), (x * lean * .45, y * lean * .45, 1.6 + (h - 1.6) * .6), tip], [.04, .032, .02], 5), "Stem")
    leaf_at(tip, a + R_.uniform(-14, 14), R_.uniform(1.25, 1.75) * (1.08 - .25 * k), R_.uniform(.3, .4), R_.uniform(.35, .65) * (1 - .45 * k), R_.uniform(.35, .6) + .75 * k)
INST[g] = [T(x, y, 0) @ Rz(r) for x, y, r in ((-18.5, 4.3, 0), (18.4, -10.9, 80), (-18.3, -28.2, 160), (18.3, -28.2, 250))]

# ------------------------------------------------------------------ flags by the staff door
g = "Flags"
for x0, kind, turn in ((-4.15, "us", 1), (4.15, "gpd", -1)):
    M = T(x0, 4.9, 0); add(g, "Stand", lathe([(0, 0), (.62, 0), (.66, .04), (.64, .1), (.3, .2), (.12, .32), (.09, .6), (0, .6)], 32), "Brass", M); add(g, "Pole", tube([(0, 0, .4), (0, 0, 8.9)], .065, 12), "Walnut", M)
    add(g, "Finial", lathe([(.07, 8.85), (.13, 8.9), (.07, 8.98), (.15, 9.12), (.17, 9.25), (.12, 9.38), (.03, 9.56), (0, 9.6)], 16), "Brass", M)
    nu, nv = 22, 34; H, L = 3.0, 4.7; G_ = []
    for i in range(nu + 1):
        u = i / nu; s = u * L; row = []
        for j in range(nv + 1):
            v = j / nv; b = min(1, s / 1.3); out = .07 + 1.15 * (1 - math.exp(-s / .95)) * (.28 + .72 * (1 - v)); z = 8.7 - v * H * (1 - .62 * b) - max(0, s - .35 * (1 - v)) * .9
            row.append((turn * out, (.2 * b + .03) * math.sin(v * 15 + u * 2.2) + .05 * b * math.sin(v * 31 + u * 5) - .05, z))
        G_.append(row)
    bm = bmesh.new(); ul = bm.loops.layers.uv.new("src")
    for flip in (0, 1):
        e = .012 if flip else 0; V = [[bm.verts.new((p[0], p[1] + e, p[2])) for p in r] for r in G_]
        for i in range(nu):
            for j in range(nv):
                q = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
                if (turn < 0) != bool(flip): q = q[::-1]
                f = bm.faces.new([V[a][b] for a, b in q])
                for lp, (a, b) in zip(f.loops, q): lp[ul].uv = (a / nu, 1 - b / nv)
    bm.faces.layers.int.new("spun"); add(g, "Cloth", bm, "Flag_" + kind, M)

# ------------------------------------------------------------------ smaller furniture
g = "Furnish"; M = T(-13.5, -3.9, 0) @ Rz(90)
add(g, "TableTop", cube((4.6, 2.1, .16), .05, 3), "WalnutY", M @ T(0, 0, 1.42)); add(g, "TableShelf", cube((4.1, 1.6, .07), .02, 1), "Glass", M @ T(0, 0, .55))
for sx in (-1, 1):
    for sy in (-1, 1): add(g, "TableLeg", cube((.13, .13, 1.35), .02, 1), "Bronze", M @ T(sx * 2.0, sy * .82, .68))
    add(g, "TableRail", cube((.08, 1.6, .1), .02, 1), "Bronze", M @ T(sx * 2.0, 0, .52))
for i, (x, y, r, c) in enumerate(((-1.3, .2, 8, "Navy"), (-1.22, .16, -12, "Cream"), (.2, -.3, 20, "Sky"), (1.5, .25, -6, "Red"), (1.44, .2, 10, "Yellow"))): add(g, "Magazine", cube((.82, 1.08, .035), .008, 1), c, M @ T(x, y, 1.52 + (.036 if i in (1, 4) else 0)) @ Rz(r)); add(g, "MagStrip", cube((.6, .18, .004), 0), "Paper", M @ T(x, y, 1.54 + (.036 if i in (1, 4) else 0)) @ Rz(r) @ T(0, .33, 0))
# notice board on the back wall
M = T(-11.6, BW, 5.4); add(g, "Cork", cube((6.3, .08, 3.5), 0), "Cork", M @ T(0, -.05, 0))
for s in (-1, 1): add(g, "BoardV", cube((.2, .18, 3.9), .03, 2), "Walnut", M @ T(s * 3.2, -.09, 0)); add(g, "BoardH", cube((6.6, .18, .2), .03, 2), "WalnutX", M @ T(0, -.09, s * 1.85))
NOTES = ((-2.4, .6, 1.0, 1.35, "Paper", 2), (-1.15, .85, 1.0, .8, "Yellow", -3), (-1.2, -.35, 1.1, 1.3, "Paper", 1), (.1, .5, 1.15, 1.55, "Sky", -1), (1.35, .75, 1.0, 1.1, "Paper", 3), (2.45, .6, .95, 1.4, "Cream", -2), (-2.4, -1.0, 1.0, .9, "Cream", -2), (.1, -.98, 1.2, .8, "Paper", 2), (1.4, -.6, 1.05, 1.3, "Yellow", -1), (2.5, -.85, .9, 1.1, "Paper", 2))
for x, z, w, h, c, r in NOTES:
    Q = M @ T(x, -.1, z) @ Ry(r); add(g, "Note", cube((w, .012, h), 0), c, Q); add(g, "Pin", lathe([(.05, 0), (.05, .04), (.02, .07), (0, .07)], 8), "Red", Q @ T(0, 0, h / 2 - .08) @ Rx(90)); add(g, "NoteHead", cube((w * .7, .004, .09), 0), "Ink", Q @ T(0, -.008, h / 2 - .26))
    for i in range(int((h - .5) / .11)): add(g, "NoteLine", cube((w * (.76 if i % 4 else .5), .004, .022), 0), "Dark", Q @ T(0, -.008, h / 2 - .42 - i * .11))
text("Signs", "BoardTitle", "COMMUNITY NOTICES", .42, .05, "Bronze", M @ T(0, -.04, 2.35) @ FACE, 1.08, 3)
# water cooler
M = T(-16.4, 5.15, 0); add(g, "Cooler", cube((1.25, 1.2, 4.1), .08, 3), "White", M @ T(0, 0, 2.07)); add(g, "CoolerFace", cube((1.02, .05, 2.2), .02, 1), "SteelZ", M @ T(0, -.6, 1.3)); add(g, "CoolerNiche", cube((.95, .04, 1.1), .02, 1), "Dark", M @ T(0, -.6, 3.05))
add(g, "CoolerTray", cube((.8, .3, .07), .02, 1), "Steel", M @ T(0, -.68, 2.56));
for s, c in ((-1, "Sky"), (1, "Red")): add(g, "Tap", tube([(s * .2, -.6, 3.3), (s * .2, -.76, 3.3), (s * .2, -.78, 3.14)], .045, 8), "Steel", M); add(g, "TapKey", cube((.16, .06, .1), .015, 1), c, M @ T(s * .2, -.63, 3.48))
# litter bin
add(g, "Bin", lathe([(0, 0), (.55, 0), (.57, .03), (.57, 2.2), (.54, 2.26), (.4, 2.3), (.36, 2.28), (.34, 2.0)], 32), "SteelZ", T(-14.8, 5.1, 0)); add(g, "BinDark", lathe([(.36, 2.05), (0, 2.05)], 20), "Dark", T(-14.8, 5.1, 0)); add(g, "BinBand", lathe([(.575, .0), (.585, .02), (.585, .22), (.575, .24)], 32), "Rubber", T(-14.8, 5.1, 0))
# queue posts and belts: a line between the desk and the way to the staff door
QX, QY = 4.6, (-1.6, -4.9, -8.2)
for i, y in enumerate(QY):
    add(g, "QBase", lathe([(0, 0), (.58, 0), (.6, .03), (.58, .09), (.2, .16), (.1, .2), (0, .2)], 32), "Dark", T(QX, y, 0)); add(g, "QPost", lathe([(.085, .15), (.085, 3.1)], 16), "SteelZ", T(QX, y, 0)); add(g, "QHead", lathe([(.085, 2.85), (.135, 2.87), (.135, 3.22), (.12, 3.26), (0, 3.27)], 20), "Dark", T(QX, y, 0))
    if i < 2: add(g, "Belt", cube((.025, y - QY[i + 1] - .2, .19), 0), "Navy", T(QX, (y + QY[i + 1]) / 2, 3.06))

# ------------------------------------------------------------------ contact shadow sheet: thin see-through skin over the big surfaces
g = "Shade"; e = .03
slab("ShadeFloor", None, "Cream", (-HW, HW), (FY, BW), (0, .052), "Z"); slab("ShadeFloor", None, "Cream", (-PW, PW), (GY, FY), (0, .052), "Z")
slab(g, None, "Cream", (-HW, 5.2), (BW - e, BW), (.56, RH), "y"); slab(g, None, "Cream", (17.8, HW), (BW - e, BW), (.56, RH), "y"); slab(g, None, "Cream", (5.2, 17.8), (BW - e, BW), (9.8, RH), "y")
for s, f in ((-1, "X"), (1, "x")): a, b = sorted((s * (HW - e), s * HW)); slab(g, None, "Cream", (a, b), (FY, BW), (.56, 14.3), f)
slab(g, None, "Cream", (-10.3, 10.3), (RY - e, RY), (15.8, TOP), "y")

INST.update({k: [T(DESK, 0, 0)] for k in ("DeskFront", "DeskTop", "DeskProps", "Chair", "Wall", "WallSigns")})
for o in GROUPS.pop("FloorTiles"): bpy.data.objects.remove(o)
finish()
DESKSET = ("DeskFront", "DeskTop", "DeskProps", "Chair", "Wall", "WallSigns")

def hide(on):
    for k in ("Shade", "ShadeFloor"): SET[k].hide_render = on

if "bake" in args:
    world().light_settings.distance = 4.5
    # repeating textures, baked off a flat 10 x 10 stud sheet out of everyone's way
    for tex, mat in (("Lime", "Lime"),) if GAME else (("Lime", "Lime"), ("PlasterT", "PlasterT"), ("Floor", "Floor"), ("WoodStrip", "WalnutX")):
        rows = 20 if tex == "WoodStrip" else 1; quads("sheet", None, [([(0, 10 * k / rows, -50), (10, 10 * k / rows, -50), (10, 10 * (k + 1) / rows, -50), (0, 10 * (k + 1) / rows, -50)], [(0, k / rows), (1, k / rows), (1, (k + 1) / rows), (0, (k + 1) / rows)]) for k in range(rows)], mat)
        o = GROUPS.pop("sheet")[0]; scene.render.bake.margin = 0; bake_maps(tex, o, False); scene.render.bake.margin = 6; bpy.data.objects.remove(o)
    TILED.pop("sheet"); meta = {"groups": {}}
    for g, o in SET.items():
        if GAME and g not in ("Fixtures", "ShellStone"): continue
        pl = [[round(M.translation.x, 4), round(M.translation.z, 4), round(-M.translation.y, 4), round(math.degrees(M.to_euler().z), 3)] for M in INST.get(g, [Matrix()])]
        if g in DESKSET: meta["groups"][g] = {"at": pl, "tex": g}; continue
        if g == "Glow": meta["groups"][g] = {"at": pl, "neon": [255, 226, 186]}
        elif g == "CeilingBack": meta["groups"][g] = {"at": pl, "color": [22, 20, 19]}
        elif g in ("Shade", "ShadeFloor"):
            unwrap(g, o)
            ao = np.clip(bake_one(o, "ao", "AO", 200)[..., :1], 0, 1); open(f"{OUT}/{g}.tex", "wb").write(q8(np.clip(((1 - ao) * 1.06 - .06) * (1.7 if g == "ShadeFloor" else 1), 0, 1) ** .85 * .92).tobytes()); picture(f"{OUT}/atlas_{g}.png", np.repeat(ao, 3, 2)); meta["groups"][g] = {"at": pl, "shade": g}
        elif g in TILED: meta["groups"][g] = {"at": pl, "tex": TILED[g]}
        else: unwrap(g, o); hide(True); bake_maps(g, o); hide(False); meta["groups"][g] = {"at": pl, "tex": g}
        print("MESH", g, write_mesh(g, o), flush=True)
    json.dump(meta, open(f"{OUT}/scene.json", "w"))

if "render" in args:
    hide(True); scene.world or world(); world(.6)
    for g, n in (("GlowM", 6),): s = MATS[g]; em = s.t.nodes.new("ShaderNodeEmission"); em.inputs[0].default_value = (1, .85, .65, 1); em.inputs[1].default_value = n; s.link(em.outputs[0], s.out.inputs[0])
    for x, y in CANS[::2]: area((x, y, RH - .4), (x, y, 0), .8, 160)
    area((0, -21, 24), (0, -21, 0), 8, 2600); area((0, -22, 33), (0, -12, 22), 8, 1500); area((0, -36, 30), (0, -20, 4), 10, 1800, (.9, .95, 1))
    shoot((("entry", (0, -38, 5.6), (0, -12, 11), 20), ("wait", (-2, -13, 6), (-14, 1, 3.6), 22), ("flags", (0, -5, 5.5), (0, 6, 5), 26), ("plant", (-13, 0, 5), (-18.5, 4.3, 3.2), 30), ("bench", (-12, -4.5, 4.4), (-18.4, .2, 2), 32)), 48)
