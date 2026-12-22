"""Export the Danton Saber Interceptor for Roblox: one mesh per colour and light role, named the way the game reads them.

  blender -b --factory-startup --python tools/blender/export_saber.py -- export [--no-ao]
  blender -b --factory-startup --python tools/blender/export_saber.py -- render <folder> <view ...> [--night] [--tag=gateD_] [--scale=1] [--samples=64]

export builds the car (danton_saber.py with danton_saber_gear.py) and writes assets/vehicles/fbx/danton_saber.glb and .fbx, meta/danton_saber.json and
textures/danton_saber/*.png. CSHP livery as on the mesa (saber_livery.py). Part names, materials and the review pictures are the ones of export_mesa.py, which is imported and not changed. Never touches src/.
"""
import bmesh, bpy, json, math, os, re, sys, time
import numpy as np
from types import SimpleNamespace
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_mesa as X  # noqa: E402
from export_mesa import K, S, T, V, ocv  # noqa: E402
import saber_livery as LIV  # noqa: E402

ID, NAME = "danton_saber", "Danton Saber Interceptor"
TEX_DIR = os.path.join(V.OUT, "textures", ID); GLB = os.path.join(V.OUT, "fbx", ID + ".glb")
PATCHES = X.PATCHES
ROLE = {**X.ROLE, "Bezel": "Grille", "Housing": "LampHousing", "Clear": "SilverDark", "Pipe": "Chrome", "Optic": "HeadLight"}
OBJECT = {"Rear_Lamp_Clear": "ReverseLight", "Livery_Door": "Livery_cshp", "Livery_Fender": PATCHES[0], "Livery_Quarter": PATCHES[1], "Livery_Rear": PATCHES[2]}
SIDED = {"Front_Signal_Clear": "SignalF", "Rear_Lamp_TailRed": "Brake"}         # +y is the driver's left
WHEEL = {"Wheel_Steel_FL": "WheelRim", "Wheel_Dark_FL": "WheelRim", "Wheel_Trim_FL": "WheelRim", "Wheel_WheelCap_FL": "WheelHub", "Tire_FL": "Wheel"}
ORDER = list(X.ORDER)
MAPPED = set(X.MAPPED)


def part_of(obj, mat, c):
    if obj in WHEEL: return WHEEL[obj]
    if obj in SIDED: return SIDED[obj] + ("L" if c.y > 0 else "R")
    if obj.startswith("Zone_"): return f"Light{mat[3:]}_{obj.split('_')[1]}"
    role = OBJECT.get(obj) or ROLE[mat]; return "Bar_" + role if obj.startswith(("Bar_", "Scene_")) else role


def collect(objects):
    """Split every object by role and join by role: {part: bmesh in studs}, each corner keeping its normal in the layer n0."""
    parts, source = {}, 0
    for o in sorted(objects, key=lambda o: o.name):
        if re.fullmatch(r"(Wheel_.*|Tire)_(FR|RL|RR)", o.name) or o.name in ("Rear_Plate_Plate", "Rear_Lamp_Lens"): continue                  # the game adds its own plate; a clear cover over the tail lamps only makes the red milky
        me = o.data.copy(); to = V.WHEEL_TO_STUDS if o.name in WHEEL else V.TO_STUDS @ o.matrix_world; nrm = np.array([c.vector[:] for c in me.corner_normals]) @ np.array(to.to_3x3().normalized()).T; mt = me.materials[0].name.split(".")[0]; roles = [part_of(o.name, mt, p.center) for p in me.polygons]; source += sum(len(p.vertices) - 2 for p in me.polygons)
        if "custom_normal" in me.attributes: me.attributes.remove(me.attributes["custom_normal"])
        keep = mt in ("Livery", "Tire")
        while me.uv_layers and not keep: me.uv_layers.remove(me.uv_layers[0])
        if keep: me.uv_layers[0].name = "UVMap"
        me.attributes.new("n0", "FLOAT_VECTOR", "CORNER").data.foreach_set("vector", nrm.astype(np.float32).ravel()); me.transform(to)
        for role in sorted(set(roles)):
            b = bmesh.new(); b.from_mesh(me); b.faces.ensure_lookup_table(); bmesh.ops.delete(b, geom=[f for f, r in zip(b.faces[:], roles) if r != role], context="FACES")
            for f in b.faces: f.material_index = 0
            tmp = bpy.data.meshes.new("tmp"); b.to_mesh(tmp); b.free(); parts.setdefault(role, bmesh.new()).from_mesh(tmp); bpy.data.meshes.remove(tmp)
        bpy.data.meshes.remove(me)
    return parts, source


def decal_panels(parts):
    """Flat text panels for packages that print their text in the game: front doors and the bumper under the boot lid."""
    side = [v.co.copy() for v in parts["Paint"].verts]; Y = lambda x: (x - V.WB / 2) * S; x0, x1, z0, z1 = .90, 1.80, .45, .80
    out = max(abs(c.x) for c in side if x0 < c.y / S + V.WB / 2 < x1 and z0 < c.z / S < z1) + .008 * S; made = {n: ([(s * out, Y(x), z * S) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))], Vector((s, 0, 0))) for n, s in (("DecalDoorR", 1), ("DecalDoorL", -1))}
    hw, r0, r1 = .30, .695, .760; back = max(-c.y for c in side if abs(c.x) / S < hw and r0 < c.z / S < r1) + .008 * S; made["DecalRear"] = ([(y * S, -back, z * S) for y, z in ((-hw, r0), (hw, r0), (hw, r1), (-hw, r1))], Vector((0, -1, 0)))
    for name, (q, want) in made.items():
        b = parts[name] = bmesh.new(); f = b.faces.new([b.verts.new(p) for p in q]); f.normal_update()
        if f.normal.dot(want) < 0: f.normal_flip()


def make_textures(root, meta, car):
    t0 = time.time(); obj = lambda n: bpy.data.objects[n]; tex = lambda n: os.path.join(TEX_DIR, n + ".png"); log = lambda m: print(f"  [tex {time.time() - t0:5.1f}s] {m}", flush=True); os.makedirs(TEX_DIR, exist_ok=True)
    for n in (*X.PLASTIC, *X.GLOSS, "Chrome"): K.box_uv(obj(n), .0667 * S)
    K.box_uv(obj("Fixed_Seats"), .06 * S); K.disc_uv(obj("WheelRim"), S, .27); K.chrome_uv(obj("WheelHub"), S); K.unwrap_mirrored(obj("Paint"), S); log("paint unwrapped"); copies = []
    for n in ("Wheel", "WheelRim", "WheelHub"):
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1): o = bpy.data.objects.new("w_" + n, obj(n).data); o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); bpy.context.scene.collection.objects.link(o); copies.append(o)
    bpy.context.view_layer.update(); tree = T.scene_tree([o for o in root.children if not o.name.startswith(("Mark", "Decal", "Livery", "Bar_", "Light")) and o.name not in ("Glass", "LampGlass")] + copies); wxy = [(s * meta["trackHalf"] / S, -z / S) for z in (meta["frontAxleZ"], meta["rearAxleZ"]) for s in (1, -1)]; front, rear = 2.42, -2.72
    size = 1024; n2 = lambda seed: np.clip(T.fnoise(size, size, 2.0, seed) * .5 + .5, 0, 1).astype(np.float32); half = lambda a: a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, -1).mean((1, 3)).astype(np.float32); out = {}

    def shade(objs, rays=20):
        U, P, N = (np.concatenate(v) for v in zip(*[T.mesh_triangles(o) for o in objs])); ok = np.abs(np.cross(U[:, 1] - U[:, 0], U[:, 2] - U[:, 0])) > 1e-9; pos, nrm, mask = T.rasterise(U[ok], P[ok], N[ok], size); ao = np.ones(mask.shape, np.float32) if "--no-ao" in sys.argv else T.occlusion(tree, pos, nrm, mask, .30 * S, rays=rays, bias=.012)
        return pos, mask, np.where(mask, T.blur(ao * mask, 3) / np.maximum(T.blur(mask.astype(np.float32), 3), 1e-3), 1).astype(np.float32)
    pack = lambda r, me=0.0: np.stack([np.ones_like(r), np.clip(r, .05, 1), np.full_like(r, me)], -1).astype(np.float32); dirt = np.array([.40, .365, .32])
    # paint: near white, the game tints it; a thin warm film low down, no blotches
    pos, mask, ao = shade([obj("Paint")]); log(f"paint: {mask.mean() * 100:.0f}% of the sheet used"); g = K.grime(pos / S, wxy, .42 + .16 * n2(5), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.1; k = (.20 * g)[..., None]; film = lambda c, k: c * (1 - k) + dirt * k
    c = (film(np.float32(.955), k) * (.62 + .38 * a)[..., None]).astype(np.float32); r = (.11 + .22 * g).astype(np.float32); m2 = T.dilate([c, r], mask, 10); c[~m2] = .95; r[~m2] = .11; out["Paint"] = (T.save_image(tex("paint_color"), c, True), T.save_image(tex("paint_mr"), half(pack(r)), False), None)
    # livery: gloss vinyl under the same film
    pos, mask, ao = shade([obj(n) for n in ("Livery_cshp", *PATCHES)]); slab = T.rasterise(*T.mesh_triangles(obj("Livery_cshp")), size)[2]; art, alpha = LIV.paint_art(slab); log("livery drawn"); g = K.grime(pos / S, wxy, .42 + .16 * n2(8), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.1; k = (.16 * g)[..., None]; c = (film(art, k) * (.62 + .38 * a)[..., None]).astype(np.float32); r = (.24 + .20 * g).astype(np.float32); v2 = T.dilate([c, r], mask, 10); c[~v2] = art[~v2]; r[~v2] = .24
    out["Livery"] = (T.save_image(tex("livery_color"), np.concatenate([c, alpha[..., None]], -1), True), T.save_image(tex("livery_mr"), half(pack(r)), False), None)
    nm, co = car.tire_maps(1024); co = np.clip((co - .155) * .80 + .045, .016, 1); ty, tr = np.array(car.TREAD).T; tv = np.r_[0, np.cumsum(np.hypot(np.diff(ty), np.diff(tr)))]; R_ = np.interp((np.arange(1024) + .5) / 1024, tv / tv[-1], tr)[:, None]; dust = (T.smooth(R_, .305, .330) * (1 - T.smooth(R_, .340, .354)) * np.clip(n2(12) * .6 + .2, 0, 1) * .07)[..., None]; co = co * (1 - dust) + np.array([.33, .30, .26]) * dust
    out["Tire"] = (T.save_image(tex("tire_color"), half(co.astype(np.float32)), True), T.save_image(tex("tire_mr"), half(pack((.80 + .04 * (n2(13) - .5)).astype(np.float32))), False), T.save_image(tex("tire_normal"), np.asarray(nm, np.float32), False))
    for key, fn, name in (("Rim", X.rim_maps, "rim"), ("Plastic", X.calm_plastic, "plastic"), ("Gloss", X.gloss_maps, "gloss"), ("Chrome", X.chrome_maps, "chrome"), ("Cloth", X.cloth_maps, "cloth")): m = fn(); out[key] = (T.save_image(tex(name + "_color"), m["color"], True), T.save_image(tex(name + "_mr"), m["mr"], False), T.save_image(tex(name + "_normal"), m["normal"], False) if "normal" in m else None); log(key)
    M = {k: T.pbr_material("Mesa_" + k + "Map", v[0], v[1], v[2], alpha=k == "Livery") for k, v in out.items()}; use = {**{p: "Gloss" for p in X.GLOSS}, "Chrome": "Chrome", "Paint": "Paint", "Wheel": "Tire", "WheelRim": "Rim", "WheelHub": "Rim", "Fixed_Seats": "Cloth", **{p: "Livery" for p in ("Livery_cshp", *PATCHES)}, **{p: "Plastic" for p in X.PLASTIC}}
    for part, key in use.items(): me_ = obj(part).data; me_.materials.clear(); me_.materials.append(M[key])
    for o in copies: bpy.data.objects.remove(o, do_unlink=True)


def export():
    t0 = time.time(); import danton_saber as car
    car.build(); V.WB, V.TRACK, V.NAME, V.SEATS = car.WB, (car.TRACK_F + car.TRACK_R) / 2, NAME, (1.000, .30); V.TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -car.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
    objs = list(car.COL.objects); parts, source = collect(objs); got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces); assert got == source, (source, got); fin = max(v.co.z for o in objs if o.name == "Roof_Fin_Black" for v in o.data.vertices) * S
    for o in objs: bpy.data.objects.remove(o, do_unlink=True)
    for me in list(bpy.data.meshes): bpy.data.meshes.remove(me)
    for m in list(bpy.data.materials): bpy.data.materials.remove(m)
    for n in ("WheelRim", "WheelHub"): V.centre_on_axle(parts[n])
    decal_panels(parts); meta = V.measure({**parts, "LightWhite": parts["Bar_LightWhite"], "BarGlass": parts["Bar_BarGlass"]}); meta["height"] = max(round(fin, 3), meta["roofY"]); meta["liveries"] = ["slick", "cshp"]; X.ID, X.ORDER = ID, ORDER; root, tris = X.build_parts(parts, meta); print(f"built in {time.time() - t0:.0f}s", flush=True)       # whips left out of the height: the game sizes the collision box with it
    print("TRIS", sum(tris.values()), json.dumps(tris)); make_textures(root, meta, car); meta["tris"] = sum(tris.values()); ocv.export_fbx(SimpleNamespace(root=root), GLB[:-4] + ".fbx"); bpy.ops.object.select_all(action="DESELECT"); root.select_set(True)
    for o in root.children: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False, export_tangents=True, export_texcoords=True, export_normals=True, export_image_format="AUTO"); X.patch_glb(GLB)
    json.dump(meta, open(os.path.join(V.OUT, "meta", ID + ".json"), "w"), indent=1); print("META", json.dumps(meta)); print(f"GLB {os.path.getsize(GLB) / 1e6:.1f} MB, {time.time() - t0:.0f}s")
    box = lambda n: (lambda c: [[round(float(v), 2) for v in (c.min(0) + c.max(0)) / 2], [round(float(v), 2) for v in c.max(0) - c.min(0)]])(np.array([v.co[:] for v in bpy.data.objects[n].data.vertices])); [print("AT", n, *box(n)) for n in ORDER if n.startswith(("Head", "Light", "Signal", "Brake", "Rev", "Spot"))]


def render(folder, names, flags):
    """The mesa's review pictures with this car's file and parts, black paint as on the mesa."""
    X.ID, X.GLB, X.MAPPED = ID, GLB, MAPPED; low = lambda v: ((v[0][0], v[0][1], v[0][2] * .80), (v[1][0], v[1][1], v[1][2] * .80), *v[2:]); X.VIEWS = {k: low(v) for k, v in {**X.VIEWS, "rear": ((-3.5, -27, 5.5), (0, 0, 2.3), 80, (1600, 1050)), "top": ((0, .3, 44), (0, 0, 1.5), 85, (1100, 1700))}.items()}; X.render(folder, names, flags)


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:]; flags = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    if a[0] == "export": export()
    else: render(a[1], a[2:], flags)
