# Shared tools for the detailed Blender props: materials, shapes, the police seal, texture baking and export for Studio.
# 1 unit = 1 stud, z is up. Everything is made here, nothing imported.
import bpy, bmesh, sys, math, os, json, struct
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
OUT = args[0]; os.makedirs(OUT, exist_ok=True)
FONT = "C:/Windows/Fonts/bahnschrift.ttf"
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
pr = bpy.context.preferences.addons["cycles"].preferences
try:
    pr.compute_device_type = "OPTIX"; pr.get_devices()
    for d in pr.devices: d.use = d.type == "OPTIX"
    scene.cycles.device = "GPU"
except Exception as e: print("CPU render:", e)

# ------------------------------------------------------------------ materials (procedural, in world space)
MATS = {}
class N:
    """Tiny node helper: keeps the base color, roughness, metal and bump sockets so they can be baked."""
    def __init__(s, name):
        s.m = bpy.data.materials.new(name); s.m.use_nodes = True; s.t = s.m.node_tree; s.t.nodes.clear()
        s.out = s.t.nodes.new("ShaderNodeOutputMaterial"); s.b = s.t.nodes.new("ShaderNodeBsdfPrincipled")
        s.t.links.new(s.b.outputs[0], s.out.inputs[0]); s.geo = s.t.nodes.new("ShaderNodeNewGeometry"); MATS[name] = s
    def node(s, kind, **kw):
        n = s.t.nodes.new(kind)
        for k, v in kw.items(): setattr(n, k, v)
        return n
    def link(s, a, b): s.t.links.new(a, b)
    def pos(s, sx, sy, sz, rot=(0, 0, 0)):
        n = s.node("ShaderNodeMapping"); n.inputs["Scale"].default_value = (sx, sy, sz); n.inputs["Rotation"].default_value = rot
        s.link(s.geo.outputs["Position"], n.inputs["Vector"]); return n.outputs[0]
    def noise(s, vec, scale=1, detail=6, rough=.55, dist=0):
        n = s.node("ShaderNodeTexNoise"); s.link(vec, n.inputs["Vector"])
        for k, v in (("Scale", scale), ("Detail", detail), ("Roughness", rough), ("Distortion", dist)): n.inputs[k].default_value = v
        return n.outputs[0]
    def ramp(s, fac, stops):
        n = s.node("ShaderNodeValToRGB"); e = n.color_ramp.elements
        while len(e) < len(stops): e.new(.5)
        for i, (p, c) in enumerate(stops): e[i].position = p; e[i].color = (*c, 1) if len(c) == 3 else c
        s.link(fac, n.inputs[0]); return n.outputs[0]
    def math(s, op, a, b=0.0, c=None):
        n = s.node("ShaderNodeMath", operation=op)
        for i, v in enumerate((a, b, c)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: s.link(v, n.inputs[i])
        return n.outputs[0]
    def scale_color(s, col, fac):
        n = s.node("ShaderNodeVectorMath", operation="SCALE"); s.link(col, n.inputs[0])
        if isinstance(fac, (int, float)): n.inputs["Scale"].default_value = fac
        else: s.link(fac, n.inputs["Scale"])
        return n.outputs[0]
    def rng(s, v, lo, hi, a=0.0, b=1.0):
        n = s.node("ShaderNodeMapRange"); s.link(v, n.inputs[0])
        for i, x in ((1, a), (2, b), (3, lo), (4, hi)): n.inputs[i].default_value = x
        return n.outputs[0]
    def set(s, color, rough, metal=0.0, bump=None, strength=.2, dist=.02):
        for k, v in (("Base Color", color), ("Roughness", rough), ("Metallic", metal)):
            i = s.b.inputs[k]
            if isinstance(v, (int, float)): i.default_value = v
            elif isinstance(v, tuple): i.default_value = (*v, 1)
            else: s.link(v, i)
        if bump is not None:
            n = s.node("ShaderNodeBump"); n.inputs["Strength"].default_value = strength; n.inputs["Distance"].default_value = dist
            s.link(bump, n.inputs["Height"]); s.link(n.outputs[0], s.b.inputs["Normal"])

def wood(name, along, dark, mid, light, rough=(.32, .5), size=1.0):
    m = N(name); k = [7 / size] * 3; k["xyz".index(along)] = .42 / size
    isl = m.geo.outputs["Random Per Island"]
    off = m.node("ShaderNodeVectorMath", operation="ADD"); m.link(m.pos(*k), off.inputs[0])
    c = m.node("ShaderNodeCombineXYZ"); m.link(m.math("MULTIPLY", isl, 37.0), c.inputs[0]); m.link(m.math("MULTIPLY", isl, 19.0), c.inputs[2]); m.link(c.outputs[0], off.inputs[1])
    big = m.noise(off.outputs[0], .55, 5, .6, .9)
    fk = [46 / size] * 3; fk["xyz".index(along)] = 1.1 / size
    fine = m.noise(m.pos(*fk), 1, 4, .7)
    rings = m.math("FRACT", m.math("MULTIPLY", big, 5.0)); rings = m.math("ABSOLUTE", m.math("SUBTRACT", rings, .5)); rings = m.math("MULTIPLY", rings, 2.0)
    g = m.math("ADD", m.math("MULTIPLY", rings, .45), m.math("ADD", m.math("MULTIPLY", big, .45), m.math("MULTIPLY", fine, .22)))
    col = m.ramp(g, [(.22, dark), (.5, mid), (.82, light)])
    pores = m.ramp(fine, [(.36, (.62,) * 3), (.47, (1,) * 3)])
    mix = m.node("ShaderNodeVectorMath", operation="MULTIPLY"); m.link(col, mix.inputs[0]); m.link(pores, mix.inputs[1])
    col = m.scale_color(mix.outputs[0], m.rng(isl, .8, 1.16))
    m.set(col, m.rng(fine, *rough), 0.0, m.math("ADD", fine, m.math("MULTIPLY", rings, .25)), .55, .035)
wood("Walnut", "z", (.075, .032, .014), (.17, .078, .034), (.3, .155, .075))
wood("WalnutX", "x", (.075, .032, .014), (.17, .078, .034), (.3, .155, .075), (.28, .42))
wood("Oak", "x", (.3, .18, .09), (.46, .3, .165), (.6, .43, .26), (.3, .44))

def marble():
    m = N("Stone"); p = m.pos(1, 1, 1, (.5, .3, .7))
    cloud = m.noise(p, .55, 8, .6, 1.2); v1 = m.noise(p, .42, 9, .58, 2.2); v2 = m.noise(p, 1.15, 7, .6, 1.8)
    vein = lambda v, w: m.rng(m.math("ABSOLUTE", m.math("SUBTRACT", v, .5)), 1, 0, 0, w)
    a = m.math("MULTIPLY", m.math("POWER", vein(v1, .035), 1.6), m.rng(cloud, .15, 1.0, .35, .65)); b = m.math("MULTIPLY", m.math("POWER", vein(v2, .016), 1.4), .45)
    f = m.math("MINIMUM", m.math("ADD", m.math("ADD", a, b), m.rng(cloud, 0, .2, .35, .75)), 1.0)
    m.set(m.ramp(f, [(0, (.76, .745, .71)), (.3, (.62, .605, .575)), (.65, (.36, .34, .32)), (1, (.2, .18, .165))]), m.rng(cloud, .1, .2, .3, .7))
marble()

def metal(name, col, rough, along="x", brushed=90):
    m = N(name); k = [brushed] * 3; k["xyz".index(along)] = 1.5
    n = m.noise(m.pos(*k), 1, 3, .6); blot = m.noise(m.pos(1, 1, 1), 1.7, 5, .6)
    m.set(m.scale_color(m.ramp(n, [(.3, tuple(c * .86 for c in col)), (.7, col)]), m.rng(blot, .9, 1.06, .3, .7)), m.math("ADD", m.rng(n, rough - .07, rough + .08, .3, .7), m.rng(blot, -.04, .06, .3, .7)), 1.0, n, .2, .01)
metal("Brass", (.78, .56, .27), .3)
metal("BrassText", (.86, .64, .33), .34)
metal("Steel", (.6, .61, .63), .28)
metal("SteelZ", (.6, .61, .63), .28, "z")

def coat(name, col, rough, grain=70, strength=.1, vary=.12):
    m = N(name); n = m.noise(m.pos(1, 1, 1), grain, 2, .6); blot = m.noise(m.pos(1, 1, 1), 1.3, 6, .62)
    m.set(m.scale_color(m.ramp(blot, [(.25, tuple(c * (1 - vary) for c in col)), (.75, col)]), 1.0), m.rng(blot, rough - .05, rough + .07, .3, .7), 0.0, n, strength * 2, .012)
coat("Navy", (.014, .03, .082), .36, 60, .05)
coat("NavyEnamel", (.01, .024, .085), .14, 20, 0.0)
coat("Dark", (.02, .021, .024), .46)
coat("Plastic", (.026, .027, .03), .42, 90, .14)
coat("PlasticLight", (.075, .078, .085), .4, 90, .1)
coat("Keys", (.04, .042, .047), .5, 90, .08)
coat("Rubber", (.016, .016, .017), .72, 60, .12)
coat("Glass", (.006, .008, .012), .07, 10, 0.0)
coat("Ceramic", (.78, .77, .74), .16, 6, 0.0, .04)
coat("Paper", (.8, .79, .76), .85, 40, .06, .05)
coat("Ink", (.02, .03, .06), .7, 40, .0)
coat("Coffee", (.035, .014, .006), .08, 6, 0.0)
coat("Plaster", (.56, .55, .525), .82, 26, .16, .06)
coat("Red", (.42, .03, .025), .35, 60, .04)

def fabric(name, a, b):
    m = N(name)
    sep = m.node("ShaderNodeSeparateXYZ"); m.link(m.geo.outputs["Position"], sep.inputs[0])
    u = m.math("SINE", m.math("MULTIPLY", sep.outputs[0], 105.0)); v = m.math("SINE", m.math("MULTIPLY", m.math("ADD", sep.outputs[1], sep.outputs[2]), 105.0))
    weave = m.rng(m.math("MULTIPLY", u, v), 0, 1, -1, 1); fuzz = m.noise(m.pos(1, 1, 1), 38, 4, .7); blot = m.noise(m.pos(1, 1, 1), 1.6, 5, .6)
    f = m.math("ADD", m.math("MULTIPLY", weave, .24), m.math("MULTIPLY", fuzz, .76))
    m.set(m.scale_color(m.ramp(f, [(.28, a), (.72, b)]), m.rng(blot, .82, 1.12, .3, .7)), m.rng(fuzz, .82, .95), 0.0, f, .8, .04)
fabric("Fabric", (.018, .026, .05), (.06, .078, .125))

def tiles():
    m = N("Floor"); br = m.node("ShaderNodeTexBrick", offset=0.0, squash=1.0); T = 2.5
    m.link(m.pos(1, 1, 1), br.inputs["Vector"])
    for k, v in (("Scale", 1), ("Mortar Size", .018), ("Mortar Smooth", .35), ("Brick Width", T), ("Row Height", T)): br.inputs[k].default_value = v
    br.inputs["Color1"].default_value = (0, 0, 0, 1); br.inputs["Color2"].default_value = (1, 1, 1, 1)
    # every tile gets its own cut of the stone
    sn = m.node("ShaderNodeVectorMath", operation="SNAP"); m.link(m.geo.outputs["Position"], sn.inputs[0]); sn.inputs[1].default_value = (T, T, 1)
    wn = m.node("ShaderNodeTexWhiteNoise"); m.link(sn.outputs[0], wn.inputs[0])
    add = m.node("ShaderNodeVectorMath", operation="MULTIPLY_ADD"); m.link(wn.outputs["Color"], add.inputs[0]); add.inputs[1].default_value = (30, 30, 30); m.link(m.geo.outputs["Position"], add.inputs[2])
    c = m.noise(add.outputs[0], .5, 9, .62, 1.4); v = m.noise(add.outputs[0], .7, 8, .6, 2.0); speck = m.noise(m.pos(1, 1, 1), 26, 3, .7)
    vein = m.math("POWER", m.rng(m.math("ABSOLUTE", m.math("SUBTRACT", v, .5)), 1, 0, 0, .03), 1.5)
    base = m.ramp(c, [(.25, (.2, .195, .185)), (.55, (.29, .283, .27)), (.8, (.37, .36, .345))])
    f = m.math("SUBTRACT", m.math("MULTIPLY", m.rng(speck, .93, 1.07, .3, .7), m.rng(wn.outputs["Value"], .93, 1.06)), m.math("MULTIPLY", vein, -.28))
    mix = m.node("ShaderNodeMix", data_type="RGBA"); cin = [i for i in mix.inputs if i.type == "RGBA"]; m.link(br.outputs["Fac"], mix.inputs[0]); m.link(m.scale_color(base, f), cin[0]); cin[1].default_value = (.1, .096, .09, 1)
    col = next(o for o in mix.outputs if o.type == "RGBA")
    scuff = m.noise(m.pos(1, 1, 1), 1.1, 7, .7)
    m.set(col, m.math("ADD", m.rng(scuff, .13, .3, .3, .72), m.math("MULTIPLY", br.outputs["Fac"], .5)), 0.0, m.math("SUBTRACT", 1.0, br.outputs["Fac"]), .6, .02)
tiles()

# ------------------------------------------------------------------ shapes
GROUPS = {}
def add(group, name, bm, mat, M=None):
    if M is not None: bm.transform(M)
    spun = bm.faces.layers.int.get("spun")  # lathe and text faces already point outward, the recalc can flip discs and round letters
    if spun: bm.faces.layers.int.remove(spun)
    else: bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    me.materials.append(MATS[mat].m); o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); GROUPS.setdefault(group, []).append(o); return o
T = lambda x, y, z: Matrix.Translation((x, y, z))
Rx = lambda d: Matrix.Rotation(math.radians(d), 4, "X"); Ry = lambda d: Matrix.Rotation(math.radians(d), 4, "Y"); Rz = lambda d: Matrix.Rotation(math.radians(d), 4, "Z")
def cube(size, bevel=.02, seg=2, drop=()):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if drop:  # faces nobody sees
        D = {"+x": (1, 0, 0), "-x": (-1, 0, 0), "+y": (0, 1, 0), "-y": (0, -1, 0), "+z": (0, 0, 1), "-z": (0, 0, -1)}
        bm.normal_update(); bmesh.ops.delete(bm, geom=[f for f in bm.faces if any(f.normal.dot(Vector(D[d])) > .9 for d in drop)], context="FACES_ONLY")
    if bevel: bmesh.ops.bevel(bm, geom=[e for e in bm.edges if len(e.link_faces) == 2], offset=bevel, segments=seg, profile=.5, affect="EDGES", clamp_overlap=True)
    return bm
def box(g, n, x, y, z, mat, bevel=.02, seg=2, drop=(), M=None):
    size = (x[1] - x[0], y[1] - y[0], z[1] - z[0]); c = T((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2)
    return add(g, n, cube(size, bevel, seg, drop), mat, (M @ c) if M is not None else c)
def lathe(profile, n=32):
    """profile: [(radius, z)], bottom to top, spun around z"""
    bm = bmesh.new(); rings = []; bm.faces.layers.int.new("spun")
    for r, z in profile:
        rings.append([bm.verts.new((0, 0, z))] if r < 1e-5 else [bm.verts.new((r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z)) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n; v = [a[i % len(a)], a[j % len(a)], b[j % len(b)], b[i % len(b)]]; u = []
            for q in v:
                if q not in u: u.append(q)
            if len(u) > 2: bm.faces.new(u)
    return bm
def tube(pts, r, n=8, closed=False):
    bm = bmesh.new(); P = [Vector(p) for p in pts]; rings = []; up = Vector((0, 0, 1))
    for i, p in enumerate(P):
        d = (P[(i + 1) % len(P)] if closed or i < len(P) - 1 else p) - (P[i - 1] if closed or i else p); d.normalize()
        s = d.cross(up)
        if s.length < .05: s = d.cross(Vector((1, 0, 0)))
        s.normalize(); t = s.cross(d); rr = r[i] if isinstance(r, (list, tuple)) else r
        rings.append([bm.verts.new(p + (s * math.cos(2 * math.pi * k / n) + t * math.sin(2 * math.pi * k / n)) * rr) for k in range(n)])
    for a, b in zip(rings, rings[1:] + (rings[:1] if closed else [])):
        for k in range(n): bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if not closed: bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    return bm
def soft(size, round_, cuts=2, bend=None, levels=2):
    """Padded shape: rounded box, subdivided, then pushed around by bend(Vector)->Vector"""
    bm = cube(size, round_, 3); me = bpy.data.meshes.new("t"); bm.to_mesh(me); bm.free()
    bm = bmesh.new(); bm.from_mesh(me)
    for _ in range(cuts): bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if e.calc_length() > min(size) * 1.2], cuts=1, use_grid_fill=True)
    if bend:
        for v in bm.verts: v.co = bend(v.co.copy())
    return bm
def text(g, name, body, size, depth, mat, M, spacing=1.0, res=3, bevel=.0):
    cu = bpy.data.curves.new(name, "FONT"); cu.body = body; cu.font = bpy.data.fonts.load(FONT, check_existing=True); cu.size = size; cu.align_x = "CENTER"; cu.align_y = "CENTER"
    cu.extrude = depth / 2; cu.bevel_depth = bevel; cu.bevel_resolution = 0; cu.resolution_u = res; cu.space_character = spacing
    o = bpy.data.objects.new(name, cu); bpy.context.collection.objects.link(o); bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o)
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4); bm.faces.layers.int.new("spun"); return add(g, name, bm, mat, M)
FACE = Rx(90)  # flat xy art -> upright, facing -y

def shield_outline(k=8):
    """City police shield, about 1.7 wide and 2 high, counterclockwise. Stars are for the county (sheriff), never for GPD"""
    half = [((0, 1.0), (.2, .84), (.44, .84)), ((.44, .84), (.64, .85), (.76, .97)), ((.76, .97), (.92, .62), (.84, .2)), ((.84, .2), (.74, -.5), (0, -1.0))]; P = []
    for a, b, c in half:
        for i in range(k): t = i / k; P.append(tuple((1 - t) ** 2 * a[j] + 2 * t * (1 - t) * b[j] + t * t * c[j] for j in (0, 1)))
    P.append((0, -1.0)); return (P + [(-x, y) for x, y in P[-2:0:-1]])[::-1]
def plate(g, name, pts, z0, z1, mat, M, edge=0.0):
    """Flat shape with a thickness, optionally with a soft top edge"""
    bm = bmesh.new(); n = len(pts); rings = []
    inner = []
    for i, (x, y) in enumerate(pts):
        (ax, ay), (bx, by) = pts[i - 1], pts[(i + 1) % n]; d = Vector((bx - ax, by - ay)); d.normalize(); inner.append((x - d.y * edge, y + d.x * edge))
    for r, z in ((pts, z0), (pts, z1 - edge)) + (((inner, z1),) if edge else ()): rings.append([bm.verts.new((x, y, z)) for x, y in r])
    for a, b in zip(rings, rings[1:]):
        for i in range(n): j = (i + 1) % n; bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(rings[-1]); bm.faces.layers.int.new("spun"); return add(g, name, bm, mat, M)
def shield(g, S, M, z=(0, .1, .13, .16), field="NavyEnamel", brass="Brass"):
    """GPD shield, S = half its height: brass rim, navy field, GPD lettering over the river bridge. z = base, rim, field, artwork heights"""
    out = [(x * S, y * S) for x, y in shield_outline()]; inn = [(x * .86, y * .86) for x, y in out]; e = min(.02 * S, (z[1] - z[0]) * .4)
    plate(g, "ShieldRim", out, z[0], z[1], brass, M, e); plate(g, "ShieldField", inn, z[1] - .001, z[2], field, M)
    art = lambda n, p: plate(g, n, [(x * S, y * S) for x, y in p], z[2] - .001, z[3], brass, M)
    art("Deck", [(-.66, .1), (.66, .1), (.66, .165), (-.66, .165)])
    arc = lambda r, h: [(r * math.cos(math.pi * i / 14), -.2 + h * math.sin(math.pi * i / 14)) for i in range(15)]
    art("Arch", arc(.58, .3) + arc(.5, .235)[::-1])
    for x in (-.4, -.2, 0, .2, .4): art("Hanger", [(x - .016, -.2 + .28 * math.sqrt(max(0, 1 - (x / .56) ** 2))), (x + .016, -.2 + .28 * math.sqrt(max(0, 1 - (x / .56) ** 2))), (x + .016, .101), (x - .016, .101)])
    for y, w in ((-.33, .48), (-.47, .36), (-.6, .22)):
        xs = [-w + 2 * w * i / 16 for i in range(17)]; wv = lambda x: y + .026 * math.sin(x * 22); art("Wave", [(x, wv(x) - .024) for x in xs] + [(x, wv(x) + .024) for x in xs[::-1]])
    text(g, "ShieldText", "GPD", .5 * S, z[3] - z[2] + .002, brass, M @ T(0, .43 * S, (z[2] + z[3]) / 2), 1.08, 3)

def badge(g, R, M):
    """Round seal: stepped brass ring, navy enamel, police shield, lettering around the ring"""
    U = M @ FACE
    add(g, "SealBack", lathe([(R * .99, 0), (R, .02 * R), (R, .07 * R), (R * .975, .1 * R), (R * .93, .1 * R), (R * .915, .075 * R), (R * .7, .075 * R), (R * .69, .1 * R), (R * .65, .1 * R), (R * .64, .06 * R)], 56), "Brass", U)
    add(g, "SealEnamel", lathe([(R * .645, .062 * R), (0, .062 * R)], 56), "NavyEnamel", U)
    add(g, "SealBand", lathe([(R * .912, .0765 * R), (R * .703, .0765 * R)], 56), "NavyEnamel", U)
    shield(g, .5 * R, U, (.06 * R, .1 * R, .112 * R, .128 * R))
    for word, mid, flip in (("GREENVILLE POLICE", 90, 1), ("DEPARTMENT", 270, -1)):
        step = 9.6
        for i, ch in enumerate(word):
            if ch == " ": continue
            a = mid - flip * (i - (len(word) - 1) / 2) * step; r = R * .806
            text(g, "SealText", ch, R * .155, .03 * R, "BrassText", U @ T(r * math.cos(math.radians(a)), r * math.sin(math.radians(a)), .08 * R) @ Rz(a - 90 if flip == 1 else a + 90), res=2)

# ------------------------------------------------------------------ repeating surfaces (walls, floors, slats): uv runs over a 10 x 10 stud texture
TILED = {}  # group -> texture name
def quads(g, tex, faces, mat):
    """faces: [(four corners counterclockwise from the visible side, four uvs)]"""
    me = bpy.data.meshes.new(g); me.from_pydata([p for f, _ in faces for p in f], [], [(i * 4, i * 4 + 1, i * 4 + 2, i * 4 + 3) for i in range(len(faces))])
    uv = me.uv_layers.new(name="uv").data
    for i, (_, t) in enumerate(faces):
        for k in range(4): uv[i * 4 + k].uv = t[k]
    me.materials.append(MATS[mat].m); o = bpy.data.objects.new(g, me); bpy.context.collection.objects.link(o); GROUPS.setdefault(g, []).append(o); TILED[g] = tex
def corners(x, y, z):
    (a, b), (c, d), (e, f) = x, y, z
    return {"x": [(a, d, e), (a, c, e), (a, c, f), (a, d, f)], "X": [(b, c, e), (b, d, e), (b, d, f), (b, c, f)], "y": [(a, c, e), (b, c, e), (b, c, f), (a, c, f)],
            "Y": [(b, d, e), (a, d, e), (a, d, f), (b, d, f)], "z": [(a, d, e), (b, d, e), (b, c, e), (a, c, e)], "Z": [(a, c, f), (b, c, f), (b, d, f), (a, d, f)]}
def slab(g, tex, mat, x, y, z, faces="xXyYzZ", size=10.0):
    """Box in world space with the texture laid flat on each side. Capital letter = the far side of that axis"""
    ax = {"x": (1, 2), "y": (0, 2), "z": (0, 1)}; C = corners(x, y, z)
    quads(g, tex, [(C[k], [(p[ax[k.lower()][0]] / size, p[ax[k.lower()][1]] / size) for p in C[k]]) for k in faces], mat)
import random
RND = random.Random(7)
def board(g, x, y, z, along, strips=20, tex="WoodStrip", mat="Walnut"):
    """One plank: every long side shows one strip of the plank texture"""
    C = corners(x, y, z); n = "xyz".index(along); out = []; k = RND.randrange(strips); off = RND.random()
    for key, pts in C.items():
        o = [i for i in range(3) if i != n and i != "xyz".index(key.lower())]
        if key.lower() == along: out.append((pts, [(off + .002 * i, (k + .5) / strips) for i in range(4)])); continue
        lo, hi = min(p[o[0]] for p in pts), max(p[o[0]] for p in pts)
        out.append((pts, [(p[n] / 10 + off, (k + .06 + .88 * (p[o[0]] - lo) / (hi - lo)) / strips) for p in pts]))
    quads(g, tex, out, mat)

# ------------------------------------------------------------------ join, smooth, place, bake
SET = {}; INST = {}  # group -> [Matrix], for pieces used more than once (modelled at the middle of the world)
def finish():
    for g, obs in GROUPS.items():
        if g in SET: continue
        bpy.ops.object.select_all(action="DESELECT")
        for o in obs: o.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        if len(obs) > 1: bpy.ops.object.join()
        o = bpy.context.object; o.name = g; SET[g] = o
        if g not in TILED and g != "FloorTiles":
            bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_mode(type="EDGE"); bpy.ops.mesh.select_all(action="DESELECT"); bpy.ops.mesh.edges_select_sharp(sharpness=math.radians(52)); bpy.ops.mesh.mark_sharp(); bpy.ops.object.mode_set(mode="OBJECT")
            w = o.modifiers.new("w", "WEIGHTED_NORMAL"); w.keep_sharp = True; w.weight = 50; bpy.ops.object.modifier_apply(modifier="w")
        for i, M in enumerate(INST.get(g, [])):
            if i == 0: o.matrix_world = M; continue
            c = o.copy(); bpy.context.collection.objects.link(c); c.matrix_world = M
        print("GROUP", g, "tris", sum(len(p.vertices) - 2 for p in o.data.polygons) * max(1, len(INST.get(g, []))), "size", [round(v, 2) for v in o.dimensions], flush=True)

def area(loc, target, size, power, col=(1, .93, .84)):
    l = bpy.data.lights.new("a", "AREA"); l.size = size; l.energy = power; l.color = col; o = bpy.data.objects.new("a", l); bpy.context.collection.objects.link(o); o.location = loc; o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
def world(strength=.35):
    wd = bpy.data.worlds.new("w"); scene.world = wd; wd.use_nodes = True; bg = next(n for n in wd.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.6, .7, .85, 1); bg.inputs[1].default_value = strength; return wd
def shoot(views, samples=64):
    """views: [(name, eye, target, lens)]"""
    cam = bpy.data.cameras.new("c"); co = bpy.data.objects.new("c", cam); bpy.context.collection.objects.link(co); scene.camera = co; scene.render.resolution_x, scene.render.resolution_y = 1500, 850; scene.cycles.samples = samples; scene.cycles.use_denoising = True
    for n, e, t, l in views:
        co.location = e; co.rotation_euler = (Vector(t) - Vector(e)).to_track_quat("-Z", "Y").to_euler(); cam.lens = l; scene.render.filepath = f"{OUT}/cy_{n}.png"; bpy.ops.render.render(write_still=True)

import numpy as np
SIZE = 1024; scene.render.bake.margin = 6; scene.render.bake.use_clear = True
def unwrap(g, o):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o; ls = o.data.uv_layers
    if "uv" not in ls: ls.new(name="uv")
    ls.active = ls["uv"]; ls["uv"].active_render = True
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    if g == "FloorTiles": bpy.ops.uv.unwrap()
    else:
        bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=.0015, area_weight=0.0); bpy.ops.object.mode_set(mode="OBJECT")
        ul = o.data.uv_layers.active.data  # plain dark surfaces and painted wall need far fewer pixels
        for p in o.data.polygons:
            k = {"Dark": .3, "Plaster": .3, "Rubber": .6, "WalnutX": .7, "BrassText": 3.5, **SCALE}.get(o.data.materials[p.material_index].name, 1)
            if k != 1:
                for li in p.loop_indices: ul[li].uv = ul[li].uv * k
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.pack_islands(rotate=True, margin=.002)
    bpy.ops.object.mode_set(mode="OBJECT")
SCALE = {}
def bake_one(o, kind, how, samples, color=False):
    mats = [s for s in MATS.values() if s.m.name in {m.name for m in o.data.materials}]
    img = bpy.data.images.new(f"{o.name}_{kind}", SIZE, SIZE, alpha=False); img.colorspace_settings.name = "sRGB" if color else "Non-Color"; made = []
    for s in mats:
        im = s.t.nodes.new("ShaderNodeTexImage"); im.image = img; s.t.nodes.active = im; made.append((s, im))
        if how == "EMIT":
            em = s.t.nodes.new("ShaderNodeEmission"); i = s.b.inputs[{"color": "Base Color", "rough": "Roughness", "metal": "Metallic"}[kind]]
            if i.is_linked: s.link(i.links[0].from_socket, em.inputs[0])
            else: v = i.default_value; em.inputs[0].default_value = tuple(v) if hasattr(v, "__len__") else (v, v, v, 1)
            s.link(em.outputs[0], s.out.inputs[0]); made.append((s, em))
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    scene.cycles.samples = samples; bpy.ops.object.bake(type=how)
    for s, n in made: s.t.nodes.remove(n)
    for s in mats: s.link(s.b.outputs[0], s.out.inputs[0])
    a = np.empty(SIZE * SIZE * 4, np.float32); img.pixels.foreach_get(a); return np.flipud(a.reshape(SIZE, SIZE, 4))[..., :3].copy()
def picture(path, a):
    h, w = a.shape[:2]; im = bpy.data.images.new("v", w, h); px = np.ones((h, w, 4), np.float32); px[..., :3] = np.flipud(a); im.pixels.foreach_set(px.ravel()); im.filepath_raw = path; im.file_format = "PNG"; im.save(); return im
q8 = lambda a: (np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)
def bake_maps(name, o, shade=True):
    """Color (with contact shadow mixed in), normal, roughness, metal -> <name>.tex"""
    col = bake_one(o, "color", "EMIT", 8, True); nor = bake_one(o, "normal", "NORMAL", 8); ro = bake_one(o, "rough", "EMIT", 8); me_ = bake_one(o, "metal", "EMIT", 4)
    if shade: col *= .42 + .58 * np.clip(bake_one(o, "ao", "AO", 96), 0, 1)
    open(f"{OUT}/{name}.tex", "wb").write(q8(col).tobytes() + q8(nor).tobytes() + q8(ro[..., :1]).tobytes() + q8(me_[..., :1]).tobytes())
    picture(f"{OUT}/atlas_{name}.png", np.concatenate([np.concatenate([col, nor], 1), np.concatenate([np.repeat(ro[..., :1], 3, 2), np.repeat(me_[..., :1], 3, 2)], 1)], 0)); print("BAKED", name, flush=True)
def write_mesh(name, o):
    me = o.data; me.calc_loop_triangles(); uv = me.uv_layers["uv"].data if "uv" in me.uv_layers else None; cn = me.corner_normals; V, Nn, U, F = {}, {}, {}, []
    def idx(d, k): return d.setdefault(k, len(d))
    for t in me.loop_triangles:
        f = []
        for li, vi in zip(t.loops, t.vertices):
            p = me.vertices[vi].co; n = cn[li].vector; w = uv[li].uv if uv else (0, 0)
            f.append((idx(V, (round(p[0], 4), round(p[2], 4), round(-p[1], 4))), idx(Nn, (round(n.x, 3), round(n.z, 3), round(-n.y, 3))), idx(U, (round(w[0], 5), round(1 - w[1], 5)))))
        if len({c[0] for c in f}) == 3: F.append(f)
    b = struct.pack("<4I", len(V), len(Nn), len(U), len(F)) + np.array(list(V), "<f4").tobytes() + np.array(list(Nn), "<f4").tobytes() + np.array(list(U), "<f4").tobytes() + np.array(F, "<u4").tobytes()
    open(f"{OUT}/{name}.mesh", "wb").write(b); return len(F)
