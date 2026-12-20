"""Export the Danton Mesa Pursuit for Roblox: one mesh per colour and light role, named the way the game reads them.

  blender -b --factory-startup --python tools/blender/export_mesa.py -- export [--no-ao]
  blender -b --factory-startup --python tools/blender/export_mesa.py -- render <folder> <view ...> [--night] [--tag=gateD_] [--scale=1] [--samples=64]

export builds the car from danton_mesa_v3.py and writes assets/vehicles/fbx/danton_mesa.glb and .fbx, meta/danton_mesa.json and textures/danton_mesa/*.png.
It never touches src/: the line for VehicleModels.luau is printed. render reads the .glb back in, dresses it the way VehicleDressing does and draws it with
back faces hidden, so the pictures show what the game gets. Same helpers as export_striker.py; nothing is downloaded.
"""
import bmesh, bpy, json, math, os, re, struct, sys, time
import numpy as np
from types import SimpleNamespace
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_vanguard as V  # noqa: E402
import ocv  # noqa: E402
import vehicle_textures as T  # noqa: E402
import vehicle_skins as K  # noqa: E402

S = ocv.S
ID, NAME = "danton_mesa", "Danton Mesa Pursuit"
TEX_DIR = os.path.join(V.OUT, "textures", ID); GLB = os.path.join(V.OUT, "fbx", ID + ".glb")
PATCHES = ("Livery_cshp_Fender", "Livery_cshp_Quarter", "Livery_cshp_Rear")
ROLE = {"Paint": "Paint", "Black": "Gloss", "Band": "Gloss", "Rubber": "Gloss", "Trim": "Trim", "Glass": "Glass", "Grille": "Grille", "Dark": "Fixed_Dark", "Chrome": "Chrome", "Cap": "Chrome", "Silver": "Silver", "Reflector": "Silver", "Red": "Reflector",
        "Amber": "Fixed_Amber", "Mirror": "MirrorGlass", "PushBar": "Fixed_PushBar", "Interior": "Interior", "Seats": "Fixed_Seats", "Screen": "Fixed_Screen", "BarGlass": "BarGlass", "LampFrame": "SilverDark", "LEDWhite": "LightWhite", "SpotLens": "SpotLens", "Bezel": "LampHousing", "Lens": "LampGlass"}
OBJECT = {"Front_Lamp_Black": "LampHousing", "Front_Lamp_Optic": "HeadLight", "Front_Lamp_Glass": "HeadLight", "Rear_Lamp_Black": "LampHousing", "Rear_Lamp_Reflector": "ReverseLight", "Front_Fog_Optic": "SilverDark", "Sill_Chrome": "Silver",
          "Livery_Door": "Livery_cshp", "Livery_Fender": PATCHES[0], "Livery_Quarter": PATCHES[1], "Livery_Rear": PATCHES[2], "Front_Fog_Lens": "LampGlass"}
SIDED = {"Front_Lamp_Clear": "SignalF", "Rear_Lamp_TailRed": "Brake"}          # split down the middle, +y is the driver's left
WHEEL = {"Wheel_Steel_FL": "WheelRim", "Wheel_Bezel_FL": "WheelRim", "Wheel_WheelCap_FL": "WheelHub", "Tire_FL": "Wheel"}
BAR = ("Bar_Trim", "Bar_Gloss", "Bar_Fixed_Dark", "Bar_SilverDark", "Bar_BarGlass", "Bar_LightWhite")
ORDER = ["Paint", "Glass", "Trim", "Gloss", "Silver", "SilverDark", "Chrome", "Interior", "Grille", "LampHousing", "Reflector", "MirrorGlass", "LampGlass", "HeadLight", "SignalFL", "SignalFR", "BrakeL", "BrakeR", "ReverseLight", "SpotLens", *BAR,
         "LightRed_BarInner", "LightRed_BarOuter", "LightBlue_BarInner", "LightBlue_BarOuter", "LightRed_Front", "LightBlue_Front", "LightRed_Side", "LightBlue_Side", "LightRed_Rear", "LightBlue_Rear", "Wheel", "WheelRim", "WheelHub",
         "Fixed_Amber", "Fixed_Dark", "Fixed_PushBar", "Fixed_Seats", "Fixed_Screen", "Livery_cshp", *PATCHES, "DecalDoorL", "DecalDoorR", "DecalRear", "MarkFront", "MarkRear"]
PLASTIC = ("Trim", "Fixed_PushBar", "Interior", "Bar_Trim"); GLOSS = ("Gloss", "Bar_Gloss")
MAPPED = {*GLOSS, "Chrome", "Paint", "Wheel", "WheelRim", "WheelHub", "Livery_cshp", *PATCHES, *PLASTIC, "Fixed_Seats"}


def part_of(obj, mat, c):
    if obj in WHEEL: return WHEEL[obj]
    if obj in SIDED: return SIDED[obj] + ("L" if c.y > 0 else "R")
    if obj.startswith("Zone_"): return f"Light{mat[3:]}_{obj.split('_')[1]}"
    role = OBJECT.get(obj) or ROLE[mat]; return "Bar_" + role if obj.startswith(("Bar_", "Scene_")) else role          # the roof bar's shell and white lamps: the game drops them when the bar is off


def collect(objects):
    """Split every object by role and join by role: {part: bmesh in studs}, each corner keeping its normal in the layer n0."""
    parts, source = {}, 0
    for o in sorted(objects, key=lambda o: o.name):
        if re.fullmatch(r"(Wheel_.*|Tire)_(FR|RL|RR)", o.name) or o.name in ("Rear_Plate_Plate", "Rear_Lamp_Lens"): continue                  # the game adds its own plate; a clear cover over the tail bar only made the red milky
        me = o.data.copy(); wheel = o.name in WHEEL; to = V.WHEEL_TO_STUDS if wheel else V.TO_STUDS @ o.matrix_world
        nrm = np.array([c.vector[:] for c in me.corner_normals]) @ np.array(to.to_3x3().normalized()).T; mt = me.materials[0].name.split(".")[0]; roles = [part_of(o.name, mt, p.center) for p in me.polygons]
        if o.name == "Front_Lamp_Clear": roles = [r if {v % 5 for v in p.vertices} == {2, 3} else "LampHousing" for r, p in zip(roles, me.polygons)]; assert sum(r != "LampHousing" for r in roles) > 30       # only the middle strip of the running light is lamp, its edges are dark housing: a thinner line when off
        if o.name == "Spot_SpotLens": roles = ["SilverDark" if min(p.vertices) < 20 else r for r, p in zip(roles, me.polygons)]          # the outer ring is the lamp's bowl, so the spotlight isn't one flat white disc
        source += sum(len(p.vertices) - 2 for p in me.polygons)
        if "custom_normal" in me.attributes: me.attributes.remove(me.attributes["custom_normal"])
        keep = mt in ("Paint", "Livery", "Tire")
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
    """Flat text panels for packages that print their text in the game: front doors and the bumper under the liftgate."""
    side = [v.co.copy() for v in parts["Paint"].verts]; Y = lambda x: (x - V.WB / 2) * S; x0, x1, z0, z1 = 1.36, 2.36, .56, .92
    out = max(abs(c.x) for c in side if x0 < c.y / S + V.WB / 2 < x1 and z0 < c.z / S < z1) + .008 * S; made = {n: ([(s * out, Y(x), z * S) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))], Vector((s, 0, 0))) for n, s in (("DecalDoorR", 1), ("DecalDoorL", -1))}
    hw, r0, r1 = .46, .622, .703; back = max(-c.y for c in side if abs(c.x) / S < hw and r0 < c.z / S < r1) + .008 * S; made["DecalRear"] = ([(y * S, -back, z * S) for y, z in ((-hw, r0), (hw, r0), (hw, r1), (-hw, r1))], Vector((0, -1, 0)))
    for name, (q, want) in made.items():
        b = parts[name] = bmesh.new(); f = b.faces.new([b.verts.new(p) for p in q]); f.normal_update()
        if f.normal.dot(want) < 0: f.normal_flip()


def build_parts(parts, meta):
    for name, y in (("MarkFront", -meta["frontZ"]), ("MarkRear", -meta["rearZ"])): b = parts[name] = bmesh.new(); bmesh.ops.create_cube(b, size=.1, matrix=Matrix.Translation((0, y, .05)))
    assert set(parts) == set(ORDER), f"missing {set(ORDER) - set(parts)}, unexpected {set(parts) - set(ORDER)}"
    col = bpy.data.collections.new(ID); bpy.context.scene.collection.children.link(col); root = bpy.data.objects.new(ID, None); col.objects.link(root); tris = {}
    for name in ORDER:
        bmesh.ops.triangulate(parts[name], faces=parts[name].faces[:]); me = bpy.data.meshes.new(name); parts[name].to_mesh(me); parts[name].free(); me.materials.clear(); m = bpy.data.materials.new("Mesa_" + name); m.use_nodes = True; me.materials.append(m); o = bpy.data.objects.new(name, me); assert o.name == name, name
        col.objects.link(o); o.parent = root; tris[name] = len(me.polygons); assert 0 < tris[name] < V.MAX_TRIS, (name, tris[name]); a = me.attributes.get("n0")
        if a:                                                                # stored normals back as real split normals
            n = np.empty(len(me.loops) * 3, np.float32); a.data.foreach_get("vector", n); n = n.reshape(-1, 3); me.attributes.remove(a); f = np.repeat(np.array([p.normal[:] for p in me.polygons]), 3, axis=0); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set(np.where((np.linalg.norm(n, axis=1) < .5)[:, None], f, n).tolist())
    return root, tris


# ---------------------------------------------------------------- textures
def rim_maps(Z=512, seed=33):
    """Steel wheel drawn flat, .54 m across, near white so the game tints it: brake dust round the openings, worn edges; worn chrome for the cap in the corner."""
    m = K.rim_maps(Z, seed); yy, xx = np.mgrid[0:Z, 0:Z].astype(np.float32); x, y = (xx + .5) / Z - .5, (yy + .5) / Z - .5; R = np.hypot(x, y) * .54; a = np.arctan2(y, x); n1, n2, n3 = (T.fnoise(Z, Z, b, seed + i) for i, b in enumerate((2.0, 1.0, 0.0))); chrome = (xx < Z * .125) & (yy < Z * .125)
    m["color"] = m["color"] * .30 + .50 * .70 - .08; m["mr"] = m["mr"] * .3 + np.array([1, .48, .85]) * .7; spoke = .5 + .5 * np.cos(8 * a); dust = np.clip(.5 + .4 * n1, 0, 1) * T.smooth(R, .10, .21) * (.45 + .55 * (1 - spoke)); chips = (n3 > 2.8) * T.smooth(R, .22, .25); v = np.clip(.80 + .03 * n2 + .02 * n3 + .16 * dust + .10 * chips - .25 * T.smooth(R, .118, .100) * T.smooth(R, .085, .098), 0, 1)
    r = np.clip(.46 + .07 * n1 + .04 * n3 + .18 * dust - .10 * chips, .3, .9); m["color"] = np.where(chrome[..., None], m["color"], np.repeat(v[..., None], 3, -1)).astype(np.float32); m["mr"] = np.where(chrome[..., None], m["mr"], np.stack([r * 0 + 1, r, r * 0], -1)).astype(np.float32); hn = T.normal_map((n3 * .02 + n2 * .03).astype(np.float32), .54 / Z * 1000, .54 / Z * 1000, wrap_u=False); m["normal"] = np.where(chrome[..., None], m["normal"], hn).astype(np.float32); return m


def calm_plastic():
    """The shared moulded plastic with most of its blotches taken out: on this car's large black valances they read as stains."""
    m = K.plastic_maps(256); c, r, n = m["color"], m["mr"], m["normal"]; m["color"] = (c.mean((0, 1)) * .80 + (c - c.mean((0, 1))) * .20).astype(np.float32); r[..., 1] = .56 + (r[..., 1] - r[..., 1].mean()) * .15; n[..., :2] = .5 + (n[..., :2] - .5) * .5; return m


def gloss_maps(Z=16):
    """Gloss black trim and window surrounds: flat near-black, half metal, so it mirrors far less sky than plain plastic and stays as dark as the glass."""
    f = np.ones((Z, Z, 3), np.float32); return {"color": f * np.float32(.035), "mr": f * np.array([1, .07, .60], np.float32)}


def chrome_maps(Z=16):
    """Dull dark chrome for the exhaust tips and small trim: bright chrome mirrors the sky as flat blue-white in the game."""
    f = np.ones((Z, Z, 3), np.float32); return {"color": f * np.float32(.46), "mr": f * np.array([1, .42, .85], np.float32)}


def cloth_maps(Z=256, seed=51):
    """Tiling heavy woven seat cloth, black, a little worn."""
    yy, xx = np.mgrid[0:Z, 0:Z]; c = 2 * np.pi * 32 / Z; over = np.sin(xx * c) * np.sin(yy * c); H = .10 * np.abs(np.sin(xx * c / 2)) * (over > 0) + .10 * np.abs(np.sin(yy * c / 2)) * (over <= 0); n1, n0 = T.fnoise(Z, Z, 1.6, seed), T.fnoise(Z, Z, 0.0, seed + 1); col = np.clip(.190 + .020 * over + .016 * n1 + .010 * n0, 0, 1)
    return {"color": (np.repeat(col[..., None], 3, -1) * (1, 1, 1.05)).astype(np.float32), "mr": np.stack([np.ones((Z, Z)), np.clip(.90 + .03 * n1, 0, 1), np.zeros((Z, Z))], -1).astype(np.float32), "normal": T.normal_map((H + .02 * n0).astype(np.float32), .05 / Z * 1000, .05 / Z * 1000)}


def make_textures(root, meta, car):
    import mesa_livery as LIV
    t0 = time.time(); obj = lambda n: bpy.data.objects[n]; tex = lambda n: os.path.join(TEX_DIR, n + ".png"); log = lambda m: print(f"  [tex {time.time() - t0:5.1f}s] {m}", flush=True)
    for n in (*PLASTIC, *GLOSS, "Chrome"): K.box_uv(obj(n), .0667 * S)
    K.box_uv(obj("Fixed_Seats"), .06 * S); K.disc_uv(obj("WheelRim"), S, .27); K.chrome_uv(obj("WheelHub"), S)
    copies = []
    for n in ("Wheel", "WheelRim", "WheelHub"):
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1): o = bpy.data.objects.new("w_" + n, obj(n).data); o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); bpy.context.scene.collection.objects.link(o); copies.append(o)
    bpy.context.view_layer.update(); tree = T.scene_tree([o for o in root.children if not o.name.startswith(("Mark", "Decal", "Livery")) and o.name not in ("Glass", "LampGlass", "Bar_BarGlass")] + copies); wxy = [(s * meta["trackHalf"] / S, -z / S) for z in (meta["frontAxleZ"], meta["rearAxleZ"]) for s in (1, -1)]; front, rear = 2.40, -2.58
    size = 1024; n2 = lambda seed: np.clip(T.fnoise(size, size, 2.0, seed) * .5 + .5, 0, 1).astype(np.float32); half = lambda a: a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, -1).mean((1, 3)).astype(np.float32); out = {}

    def shade(objs, rays=20):
        U, P, N = (np.concatenate(v) for v in zip(*[T.mesh_triangles(o) for o in objs])); ok = np.abs(np.cross(U[:, 1] - U[:, 0], U[:, 2] - U[:, 0])) > 1e-9; pos, nrm, mask = T.rasterise(U[ok], P[ok], N[ok], size); ao = np.where(mask, 1.0, 1.0).astype(np.float32) if "--no-ao" in sys.argv else T.occlusion(tree, pos, nrm, mask, .40 * S, rays=rays, bias=.012)
        return pos, nrm, mask, np.where(mask, T.blur(ao * mask, 3) / np.maximum(T.blur(mask.astype(np.float32), 3), 1e-3), 1).astype(np.float32)
    pos, nrm, mask, ao = shade([obj("Paint")]); log(f"paint: {mask.mean() * 100:.0f}% of the sheet used"); g = K.grime(pos / S, wxy, .35 + .3 * n2(5), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.2
    v = (.92 + .05 * g) * (.50 + .50 * a); r = .11 + .18 * g; c = np.repeat(v[..., None], 3, -1).astype(np.float32); r = r.astype(np.float32); m2 = T.dilate([c, r], mask, 10); c[~m2] = .92; r[~m2] = .11
    pack = lambda r, me=0.0: np.stack([np.ones_like(r), np.clip(r, .05, 1), np.full_like(r, me) if np.isscalar(me) else me], -1).astype(np.float32); out["Paint"] = (T.save_image(tex("paint_color"), c, True), T.save_image(tex("paint_mr"), half(pack(r)), False), None)
    lv = [obj("Livery_cshp"), *[obj(n) for n in PATCHES]]; slab = T.rasterise(*T.mesh_triangles(lv[0]), size)[2]; pos, nrm, mask, ao = shade(lv); art, alpha = LIV.paint_art(slab); log("livery drawn"); g = K.grime(pos / S, wxy, .3 + .4 * n2(8), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.2; dirt = np.array([.20, .175, .145])
    k = (.30 * g)[..., None]; c = ((art * (1 - k) + dirt * k) * (.50 + .50 * a)[..., None]).astype(np.float32); silver = 1 - T.smooth(np.abs(art - np.array(LIV.SILVER)).max(-1), .03, .12); silver[LIV.TOP:] = 0; flake = T.fnoise(size, size, 0.0, 4); c = np.clip(c + (.012 * flake * silver)[..., None], 0, 1).astype(np.float32); r = (.36 * silver + .55 * (1 - silver) + .18 * g + .015 * flake * silver).astype(np.float32); r[LIV.TOP:] = .85; me = (.85 * silver * (1 - .6 * g)).astype(np.float32)          # metallic silver vinyl; ink, outlines and the small marks are matte, so they hold in the sun
    valid = slab.copy()
    for p in LIV.PATCHES.values():
        for rx, ry, rw, rh in p["rects"].values(): valid[ry:ry + rh, rx:rx + rw] = True
    v2 = T.dilate([c, r, me], valid, 10); c[~v2] = .6; r[~v2] = .35; alpha = np.where(valid, alpha, 0).astype(np.float32); out["Livery"] = (T.save_image(tex("livery_color"), np.concatenate([c, alpha[..., None]], -1), True), T.save_image(tex("livery_mr"), half(pack(r, me)), False), None)
    nm, co = car.tire_maps(1024); co = np.clip((co - .155) * .90 + .058, .016, 1); ty, tr = np.array(car.TREAD).T; tv = np.r_[0, np.cumsum(np.hypot(np.diff(ty), np.diff(tr)))]; R_ = np.interp((np.arange(1024) + .5) / 1024, tv / tv[-1], tr)[:, None]; dust = (T.smooth(R_, .325, .352) * (1 - T.smooth(R_, .362, .376)) * np.clip(n2(12) * .6 + .2, 0, 1) * .10)[..., None]; co = co * (1 - dust) + np.array([.33, .30, .26]) * dust; out["Tire"] = (T.save_image(tex("tire_color"), half(co.astype(np.float32)), True), T.save_image(tex("tire_mr"), half(pack((.80 + .04 * (n2(13) - .5)).astype(np.float32))), False), T.save_image(tex("tire_normal"), np.asarray(nm, np.float32), False))
    for key, fn, name in (("Rim", rim_maps, "rim"), ("Plastic", calm_plastic, "plastic"), ("Gloss", gloss_maps, "gloss"), ("Chrome", chrome_maps, "chrome"), ("Cloth", cloth_maps, "cloth")): m = fn(); out[key] = (T.save_image(tex(name + "_color"), m["color"], True), T.save_image(tex(name + "_mr"), m["mr"], False), T.save_image(tex(name + "_normal"), m["normal"], False) if "normal" in m else None); log(key)
    M = {k: T.pbr_material("Mesa_" + k + "Map", v[0], v[1], v[2], alpha=k == "Livery") for k, v in out.items()}
    use = {**{p: "Gloss" for p in GLOSS}, "Chrome": "Chrome", "Paint": "Paint", "Wheel": "Tire", "WheelRim": "Rim", "WheelHub": "Rim", "Fixed_Seats": "Cloth", "Livery_cshp": "Livery", **{p: "Livery" for p in PATCHES}, **{p: "Plastic" for p in PLASTIC}}
    for part, key in use.items(): me_ = obj(part).data; me_.materials.clear(); me_.materials.append(M[key])
    for o in copies: bpy.data.objects.remove(o, do_unlink=True)


def patch_glb(path):
    """The livery is cut out by its alpha, everything else is solid."""
    data = open(path, "rb").read(); magic, ver, total = struct.unpack("<4sII", data[:12]); n, kind = struct.unpack("<II", data[12:20]); js = json.loads(data[20:20 + n]); rest = data[20 + n:]
    for m in js["materials"]:
        if m["name"] == "Mesa_LiveryMap": m["alphaMode"] = "MASK"; m["alphaCutoff"] = .5
        else: m.pop("alphaMode", None)
    body = json.dumps(js, separators=(",", ":")).encode(); body += b" " * (-len(body) % 4); open(path, "wb").write(struct.pack("<4sII", magic, ver, 20 + len(body) + len(rest)) + struct.pack("<II", len(body), kind) + body + rest)


def export():
    t0 = time.time(); import danton_mesa_v3 as car; main = sys.modules["__main__"]; main.hollow, main.Curve, car.MAIN = car.hollow, car.Curve, 0                  # the panel cache was written from the car's own script
    car.build(); V.WB, V.TRACK, V.NAME, V.SEATS = car.WB, (car.TRACK_F + car.TRACK_R) / 2, NAME, (1.500, .56); V.TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -car.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
    objs = list(car.COL.objects); parts, source = collect(objs); got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces); assert got == source, (source, got); fin = max(v.co.z for o in objs if o.name == "Rails_Black" for v in o.data.vertices) * S
    for o in objs: bpy.data.objects.remove(o, do_unlink=True)
    for me in list(bpy.data.meshes): bpy.data.meshes.remove(me)
    for m in list(bpy.data.materials): bpy.data.materials.remove(m)
    for n in ("WheelRim", "WheelHub"): V.centre_on_axle(parts[n])
    decal_panels(parts); meta = V.measure({**parts, "LightWhite": parts["Bar_LightWhite"], "BarGlass": parts["Bar_BarGlass"]}); meta["height"] = round(fin, 3); meta["liveries"] = ["slick", "cshp"]; root, tris = build_parts(parts, meta); print(f"built in {time.time() - t0:.0f}s", flush=True)        # whips left out of the height: the game sizes the collision box with it
    make_textures(root, meta, car); meta["tris"] = sum(tris.values()); ocv.export_fbx(SimpleNamespace(root=root), GLB[:-4] + ".fbx"); bpy.ops.object.select_all(action="DESELECT"); root.select_set(True)
    for o in root.children: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False, export_tangents=True, export_texcoords=True, export_normals=True, export_image_format="AUTO"); patch_glb(GLB)
    json.dump(meta, open(os.path.join(V.OUT, "meta", ID + ".json"), "w"), indent=1); print("TRIS", meta["tris"], json.dumps(tris)); print("META", json.dumps(meta)); print(f"GLB {os.path.getsize(GLB) / 1e6:.1f} MB, {time.time() - t0:.0f}s")
    box = lambda n: (lambda c: [[round(float(v), 2) for v in (c.min(0) + c.max(0)) / 2], [round(float(v), 2) for v in c.max(0) - c.min(0)]])(np.array([v.co[:] for v in bpy.data.objects[n].data.vertices])); [print("AT", n, *box(n)) for n in ORDER if n.startswith(("Head", "Light", "Signal", "Brake", "Rev", "Spot"))]


# ---------------------------------------------------------------- pictures of the exported file
LOOK = {"Gloss": (14, 14, 17, .12), "Silver": (176, 179, 186, .30, 1), "SilverDark": (115, 115, 118, .35, 1), "Chrome": (190, 190, 195, .15, 1), "Grille": (14, 14, 15, .35), "LampHousing": (24, 24, 28, .30), "Reflector": (190, 28, 32, .2), "MirrorGlass": (200, 205, 212, .05, 1), "HeadLight": (222, 222, 212, .10), "Signal": (226, 228, 232, .2), "Brake": (95, 14, 14, .2),
        "ReverseLight": (214, 218, 222, .2), "LightWhite": (226, 228, 232, .2), "SpotLens": (226, 228, 232, .15), "LightRed": (255, 30, 30, .2), "LightBlue": (30, 80, 255, .2), "Fixed_Amber": (226, 120, 24, .25), "Fixed_Dark": (5, 5, 6, .9), "Fixed_Screen": (24, 38, 52, .1), "Glass": (12, 14, 16, .05), "LampGlass": (70, 75, 80, .05), "BarGlass": (210, 215, 220, .08)}
CLEAR = {"Glass": .85, "LampGlass": .30, "BarGlass": .12, "LightRed": .70, "LightBlue": .70}
TINT = {"Mesa_PaintMap": (20, 20, 22), "Mesa_RimMap": (24, 24, 26)}
NIGHT = {"HeadLight": ((1, .93, .80), 14), "Signal": ((1, .97, .90), 3), "Brake": ((1, .010, .008), 1.3), "LightRed": ((1, .006, .006), 2.6), "LightBlue": ((.004, .035, 1), 4.5)}
VIEWS = {"front34": ((-20.5, 25.5, 5.4), (0, .3, 2.75), 80, (1700, 950)), "rear34": ((-20, -24.5, 5.8), (0, -.2, 2.75), 80, (1700, 950)), "side": ((-46, 0, 4.0), (0, .2, 2.65), 92, (1900, 800)), "side_r": ((46, 0, 4.0), (0, .2, 2.65), 92, (1900, 800)), "front": ((-6.5, 20.5, 4.0), (-.4, 6.2, 2.15), 70, (1700, 1050)),
         "cabin": ((-8.6, 7.2, 5.5), (-.35, 1.1, 3.45), 62, (1700, 1050)), "cabin_in": ((-1.95, -1.1, 4.45), (-.3, 4.2, 3.1), 20, (1700, 1050)), "door": ((-13, .9, 3.0), (-2.7, -.6, 2.1), 70, (1700, 950)), "door_r": ((13, .9, 3.0), (2.7, -.6, 2.1), 70, (1700, 950)), "tail": ((-5, -18.5, 4.0), (0, -6.5, 2.7), 66, (1700, 1050)), "bar": ((-9, 11, 7.4), (0, .2, 5.4), 70, (1700, 950)), "wheel": ((-10.5, 8.6, 1.9), (-2.45, 4.5, 1.15), 70, (1300, 1300)), "low": ((-19, 4, .9), (0, 0, 1.6), 50, (1700, 850)), "push": ((-9.5, 14.5, 2.9), (-.8, 6.6, 1.9), 75, (1600, 1100)), "mirror": ((-9.5, 9.0, 4.3), (-2.8, 2.2, 3.7), 95, (1500, 1000))}


def render(folder, names, flags):
    import export_striker as ES                                                # only for hiding back faces
    night = "--night" in flags; val = lambda k, d: next((f[len(k) + 3:] for f in flags if f.startswith("--" + k + "=")), d); bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=GLB); sc = bpy.context.scene; meta = json.load(open(os.path.join(V.OUT, "meta", ID + ".json"))); lin = lambda c: tuple(((v / 255 + .055) / 1.055) ** 2.4 if v > 10 else v / 255 / 12.92 for v in c); obj = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
    for n, o in obj.items():
        if n.startswith(("Mark", "Decal")): o.hide_render = True; continue
        if n in MAPPED: continue
        k = next(k for k in sorted(LOOK, key=len, reverse=True) if n.removeprefix("Bar_").startswith(k)); v = LOOK[k]; m = bpy.data.materials.new("Look_" + n); m.use_nodes = True; b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (*lin(v[:3]), 1); b.inputs["Roughness"].default_value = v[3]; b.inputs["Metallic"].default_value = v[4] if len(v) > 4 else 0; b.inputs["Alpha"].default_value = CLEAR.get(k, 1)
        if night and k in NIGHT: b.inputs["Emission Color"].default_value = (*NIGHT[k][0], 1); b.inputs["Emission Strength"].default_value = NIGHT[k][1]; b.inputs["Alpha"].default_value = 1
        o.data.materials.clear(); o.data.materials.append(m)
    hub = obj["WheelHub"].data.materials[0].copy(); hub.name = "Hub"; obj["WheelHub"].data.materials[0] = hub
    for m, c in TINT.items(): T.preview_tint(bpy.data.materials[m], lin(c))
    for n in ("Wheel", "WheelRim", "WheelHub"):
        obj[n].hide_render = True
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1): o = bpy.data.objects.new("pv_" + n, obj[n].data); o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); sc.collection.objects.link(o)
    ES.cull_backfaces(); g = bpy.data.meshes.new("ground"); g.from_pydata([(-400, -400, 0), (400, -400, 0), (400, 400, 0), (-400, 400, 0)], [], [(0, 1, 2, 3)]); gm = bpy.data.materials.new("road"); gm.use_nodes = True; b = next(k for k in gm.node_tree.nodes if k.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.050, .050, .052, 1) if not night else (.035, .036, .04, 1); b.inputs["Roughness"].default_value = .9 if not night else .55; g.materials.append(gm); sc.collection.objects.link(bpy.data.objects.new("ground", g))
    w = bpy.data.worlds.new("sky"); sc.world = w; w.use_nodes = True; nt = w.node_tree; bg = next(k for k in nt.nodes if k.type == "BACKGROUND")
    if night: bg.inputs[0].default_value = (.10, .14, .26, 1); bg.inputs[1].default_value = .30
    else:
        sky = nt.nodes.new("ShaderNodeTexSky")
        try: sky.sky_type = "MULTIPLE_SCATTERING"
        except Exception: pass
        sky.sun_elevation = math.radians(40); sky.sun_rotation = math.radians(285); sky.sun_intensity = .45; sky.sun_size = math.radians(1.5); nt.links.new(sky.outputs[0], bg.inputs[0]); bg.inputs[1].default_value = .55
    a = np.linspace(0, 2 * np.pi, 901)[:-1]; hg = np.random.default_rng(4).uniform(9, 10, 900) + .6 * np.sin(a * 23) + .4 * np.sin(a * 61); P = [(150 * math.cos(t), 150 * math.sin(t), z) for t, h in zip(a, hg) for z in (-1, h)]; me = bpy.data.meshes.new("trees"); me.from_pydata(P, [], [(2 * i, 2 * ((i + 1) % 900), 2 * ((i + 1) % 900) + 1, 2 * i + 1) for i in range(900)]); tm = bpy.data.materials.new("trees"); tm.use_nodes = True; b = next(k for k in tm.node_tree.nodes if k.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.010, .014, .008, 1); b.inputs["Roughness"].default_value = 1; me.materials.append(tm); sc.collection.objects.link(bpy.data.objects.new("trees", me))        # a tree line, so paint and glass have something dark to mirror, as in the photos
    sc.render.engine = "CYCLES"; sc.cycles.samples = int(val("samples", 64)); sc.cycles.use_denoising = True; sc.view_settings.view_transform = "AgX"; sc.view_settings.look = "AgX - Medium High Contrast"; sc.view_settings.exposure = float(val("expo", -1.9 if not night else .5)); sc.render.image_settings.file_format = "JPEG"; sc.render.image_settings.quality = 92
    def lamp(kind, at, to, e, c, **k):
        l = bpy.data.lights.new("l", kind); l.energy = e; l.color = c; [setattr(l, a, v) for a, v in k.items()]; o = bpy.data.objects.new("l", l); sc.collection.objects.link(o); o.location = at; o.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    if night:                                                                # the light rig VehicleDressing adds: two beams, red and blue glow; plus a street lamp so the car can be read
        for s in (1, -1): lamp("SPOT", (s * 1.95, 7.75, 2.6), (s * 2.4, 40, -2), 26000, (1, .93, .82), spot_size=math.radians(62), spot_blend=.6, shadow_soft_size=.3)
        lamp("POINT", (-2.2, .4, 8.2), (0, 0, 0), 2200, (1, .03, .02), shadow_soft_size=1); lamp("POINT", (2.2, .4, 8.2), (0, 0, 0), 3000, (.03, .10, 1), shadow_soft_size=1); lamp("AREA", (-14, 4, 26), (0, 0, 2), 17000, (1, .86, .68), size=5); lamp("AREA", (16, -18, 22), (0, 0, 2), 13000, (.75, .85, 1), size=6)
    try:
        p = bpy.context.preferences.addons["cycles"].preferences
        for t in ("OPTIX", "CUDA", "HIP"):
            try: p.compute_device_type = t
            except TypeError: continue
            p.get_devices()
            if any(d.type == t for d in p.devices):
                for d in p.devices: d.use = d.type == t
                sc.cycles.device = "GPU"; break
    except Exception as e: print("CPU render:", e)
    if "--driver" in flags:                                                  # blocks the size of a seated Roblox character, where the game's seat goes, to check the fit
        dm = bpy.data.materials.new("dummy"); dm.use_nodes = True; b = next(k for k in dm.node_tree.nodes if k.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.8, .35, .05, 1); q = 1 / (4 / 3); sx, sy, sz = -meta["trackHalf"] * .42, -meta["seatRowsZ"][0], 1.9
        for size, at in (((2, 1, 2), (0, 0, 1.5)), ((1, 1, 2), (1.5, .1, 1.5)), ((1, 1, 2), (-1.5, .1, 1.5)), ((1.2, 1.2, 1.2), (0, 0, 3.1)), ((1, 2, 1), (.5, 1, .5)), ((1, 2, 1), (-.5, 1, .5))): me = bpy.data.meshes.new("d"); bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new("d", me); o.scale = [v * q * .99 for v in size]; o.location = (sx + at[0] * q, sy + at[1] * q, sz + at[2] * q); me.materials.append(dm); sc.collection.objects.link(o)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.clip_end = 900; cam.data.clip_start = .05; os.makedirs(folder, exist_ok=True); k = float(val("scale", 1))
    for n in names:
        eye, to, lens, (rw, rh) = VIEWS[n]; cam.location = eye; cam.data.lens = lens; cam.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat("-Z", "Y").to_euler(); sc.render.resolution_x, sc.render.resolution_y = int(rw * k), int(rh * k); sc.render.filepath = os.path.abspath(os.path.join(folder, val("tag", "gateD_") + n + ("_night" if night else "") + ".jpg")); bpy.ops.render.render(write_still=True); print("SHOT", n, flush=True)


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["export"]; fl = [v for v in a if v.startswith("--")]; a = [v for v in a if not v.startswith("--")]
    if a[0] == "export": export()
    else: render(a[1], a[2:], fl)
