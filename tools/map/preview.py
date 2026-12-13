# blender -b --factory-startup --python tools/map/preview.py -- parts.json outdir [view ...]
# Renders the generated downtown parts so the map can be looked at without Roblox Studio.
import bpy, json, sys, math
from mathutils import Matrix, Vector
a = sys.argv[sys.argv.index("--") + 1:]
data = json.load(open(a[0])); out = a[1]; only = a[2:]
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
A = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))  # Roblox (x,y,z) -> Blender (x,-z,y)
def shape(k):
    if k == "B": v = [(x, y, z) for x in (-.5, .5) for y in (-.5, .5) for z in (-.5, .5)]; return v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    if k == "W": return [(-.5, -.5, -.5), (.5, -.5, -.5), (-.5, -.5, .5), (.5, -.5, .5), (-.5, .5, .5), (.5, .5, .5)], [(0, 1, 3, 2), (2, 3, 5, 4), (0, 4, 5, 1), (0, 2, 4), (1, 5, 3)]
    if k == "Cylinder":
        n = 16; v = [(x, .5 * math.cos(i * 2 * math.pi / n), .5 * math.sin(i * 2 * math.pi / n)) for x in (-.5, .5) for i in range(n)]
        return v, [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(i, i + n, (i + 1) % n + n, (i + 1) % n) for i in range(n)]
    n, m = 12, 7; v = [(.5 * math.sin(math.pi * j / m) * math.cos(2 * math.pi * i / n), .5 * math.cos(math.pi * j / m), .5 * math.sin(math.pi * j / m) * math.sin(2 * math.pi * i / n)) for j in range(m + 1) for i in range(n)]
    return v, [(j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i) for j in range(m) for i in range(n)]
S = {k: shape(k) for k in ("B", "W", "Cylinder", "Ball")}
bk = {}
for q in data:
    if q["t"] >= 1 and not q.get("x"): continue
    if q["t"] < 1: bk.setdefault((tuple(q["c"]), q["m"], round(q["t"], 1)), []).append(q)
def lin(c): c /= 255; return c / 12.92 if c < .04 else ((c + .055) / 1.055) ** 2.4
for (c, m, t), qs in bk.items():
    V, F = [], []
    for q in qs:
        v, f = S[q["k"]]; b = len(V); R = Matrix(q["r"]); P = Vector(q["p"])
        V += [tuple(A @ (R @ Vector((p[0] * q["s"][0], p[1] * q["s"][1], p[2] * q["s"][2])) + P)) for p in v]; F += [tuple(i + b for i in g) for g in f]
    me = bpy.data.meshes.new("m"); me.from_pydata(V, [], F); me.update(); o = bpy.data.objects.new("o", me); bpy.context.collection.objects.link(o)
    mt = bpy.data.materials.new("x"); mt.use_nodes = True; n = next(n for n in mt.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    col = (*[lin(k) for k in c], 1); n.inputs["Base Color"].default_value = col; n.inputs["Roughness"].default_value = .15 if m == "Glass" else .8
    if m == "Neon": n.inputs["Emission Color"].default_value = col; n.inputs["Emission Strength"].default_value = 1.5
    if t: n.inputs["Alpha"].default_value = 1 - t
    me.materials.append(mt)
    # recalc normals outward
    import bmesh; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
for q in data:
    if not q.get("x"): continue
    cu = bpy.data.curves.new("t", "FONT"); cu.body = q["x"]["text"]; cu.align_x = "CENTER"; cu.align_y = "CENTER"; o = bpy.data.objects.new("t", cu); bpy.context.collection.objects.link(o); bpy.context.view_layer.update()
    k = min(q["s"][0] * .92 / max(o.dimensions.x, .01), q["s"][1] * .8 / max(o.dimensions.y, .01)); R = Matrix(q["r"])
    rt, up, bk_ = [A @ R.col[i] for i in range(3)]; f = -bk_; p = A @ Vector(q["p"]) + f * (q["s"][2] / 2 + .04)
    o.matrix_world = Matrix(((-rt.x * k, up.x * k, f.x * k, p.x), (-rt.y * k, up.y * k, f.y * k, p.y), (-rt.z * k, up.z * k, f.z * k, p.z), (0, 0, 0, 1)))
    mt = bpy.data.materials.new("t"); mt.use_nodes = True; n = next(n for n in mt.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); n.inputs["Base Color"].default_value = (*[lin(c) for c in q["x"]["color"]], 1); cu.materials.append(mt)
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, -804, -4)); w = bpy.context.object; w.scale = (1400, 198, 1); mt = bpy.data.materials.new("w"); mt.use_nodes = True; n = next(n for n in mt.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); n.inputs["Base Color"].default_value = (.05, .16, .22, 1); n.inputs["Roughness"].default_value = .12; w.data.materials.append(mt)
sun = bpy.data.lights.new("s", "SUN"); sun.energy = 3.6; sun.angle = .01; so = bpy.data.objects.new("s", sun); so.rotation_euler = (math.radians(48), math.radians(12), math.radians(55)); bpy.context.collection.objects.link(so)
wd = bpy.data.worlds.new("w"); bpy.context.scene.world = wd; wd.use_nodes = True; bg = next(n for n in wd.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.42, .62, .9, 1); bg.inputs[1].default_value = .75
sc = bpy.context.scene; sc.render.resolution_x, sc.render.resolution_y = 1500, 850; sc.view_settings.view_transform = "Standard"
cam = bpy.data.cameras.new("c"); cam.clip_start = 2; cam.clip_end = 6000; co = bpy.data.objects.new("c", cam); bpy.context.collection.objects.link(co); sc.camera = co
VIEWS = {  # eye, target (Roblox coords), lens
    "overview": ((620, 620, 900), (-20, 0, 60), 30), "hq": ((50, 22, -315), (-100, 20, -385), 24), "hq_lot": ((-190, 60, -205), (-110, 10, -350), 24), "street": ((-14, 7, 330), (2, 16, 0), 24),
    "square": ((190, 40, 40), (95, 4, -90), 24), "river": ((-250, 50, 960), (30, 10, 640), 26), "signal": ((-14, 6, 130), (0, 13, 50), 28), "top": ((0, 1700, 60.1), (0, 0, 60), 34), "south": ((-260, 260, 1500), (60, 0, 1120), 28), "west": ((-380, 120, 380), (-620, 0, 60), 22), "east": ((380, 130, 420), (620, 0, 60), 22), "north": ((-60, 150, -300), (-200, 0, -560), 22), "side": ((-242, 8, 150), (-236, 14, -60), 24)}
for k, (e, t, l) in VIEWS.items():
    if only and k not in only: continue
    E, T = A @ Vector(e), A @ Vector(t); co.location = E; co.rotation_euler = (T - E).to_track_quat("-Z", "Y").to_euler(); cam.lens = l; sc.render.filepath = f"{out}/dt_{k}.png"; bpy.ops.render.render(write_still=True); print("VIEW", k)
