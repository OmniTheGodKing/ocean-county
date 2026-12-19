"""Export the Danton Striker for Roblox: one mesh per color and light role, named the way the game reads them.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/export_striker.py [-- --no-render] [--no-ao]

Builds the car from danton_striker.py, so there is no .blend to keep in step. Measuring, markers, the Luau line and
the FBX settings come from export_vanguard.py and ocv.py. Stored surface normals are carried over.
Writes assets/vehicles/fbx/danton_striker.fbx and .glb (textures embedded), meta, previews, textures/danton_striker/*.png,
and its line in src/shared/VehicleModels.luau.

Textures (see vehicle_textures.py, vehicle_tire.py, vehicle_skins.py, vehicle_livery.py; all drawn by code, nothing downloaded):
  Paint            greyscale, tintable: road film, baked ambient occlusion, soft roughness. One half unwrapped, the other mirrored onto it.
  Livery_sheriff   the whole printed livery (white door slab, gold edge line, OCEAN COUNTY / SHERIFF, star with crest), own island per side
  Livery_sheriff_Fender / _Quarter / _Rear   small printed marks hugging the paint, cut out of the same image by alpha
  Wheel            modelled pursuit tire + color / normal / roughness (sidewall lettering, sipes, dust)
  WheelRim, WheelHub  painted steel (greyscale, tintable) and worn chrome, one image set
  Trim, Fixed_PushBar, Interior   one tiling black plastic
The front light blade and the amber piece are SignalFL / SignalFR, the way the Vanguard does its lamps. The rear plate is left out: the game adds its own.
Livery_sheriff is the sheriff's door slab, a copy of both doors' skin just off the paint; the game drops it on slick cars. The gold line is in the print,
so there is no LiveryTrim_sheriff any more. The push bar is its own part, Fixed_PushBar; the wheel centre cap is WheelHub.
"""
import bmesh, bpy, json, math, os, re, struct, sys, time
import numpy as np
from types import SimpleNamespace
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import danton_striker as D  # noqa: E402
import export_vanguard as V  # noqa: E402
import ocv  # noqa: E402
import vehicle_textures as T  # noqa: E402
import vehicle_skins as K  # noqa: E402
import vehicle_tire as TT  # noqa: E402
import vehicle_livery as LIV  # noqa: E402

S = ocv.S
V.ID, V.NAME, V.WB, V.TRACK, V.SEATS = "danton_striker", "Danton Striker Pursuit", D.WB, D.TRACK, (1.45, .50)
V.TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -D.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
PATCHES = ["Livery_sheriff_Fender", "Livery_sheriff_Quarter", "Livery_sheriff_Rear"]
V.REQUIRED = ["Fixed_Amber", "LampGlass", "BarGlass", "Livery_sheriff", *PATCHES, "Fixed_PushBar", *V.REQUIRED]
V.LOOK.update({"Fixed_Amber": ((.76, .19, .01), 0, .25, 0), "LampGlass": ((.30, .32, .34), 0, .05, 0), "BarGlass": ((.80, .82, .85), 0, .05, 0), "Interior": ((.06, .06, .065), 0, .8, 0), "HeadLight": ((.62, .65, .68), .2, .10, 0),
               "Signal": ((.85, .87, .90), 0, .2, .4), "LampHousing": ((.010, .010, .011), 0, .30, 0),
               "Paint": ((0, .021, .091), 0, .38, 0), "Livery_sheriff": ((.80, .80, .80), 0, .36, 0), "Fixed_PushBar": V.LOOK["Trim"]})      # previews: navy car, white sheriff doors
SEE_THROUGH = {"LampGlass": .25, "BarGlass": .22, "Glass": .70}
MATERIALS = {"Paint": "Paint", "Glass": "Glass", "Trim": "Trim", "Gloss": "Gloss", "Interior": "Interior", "Grille": "Grille", "LampGlass": "LampGlass", "BarGlass": "BarGlass",
             "LampTrim": "SilverDark", "LampChrome": "Silver", "Steel": "Chrome", "LampLens": "HeadLight", "LampClear": "ReverseLight", "TailLens": "TailLens", "Reflector": "Reflector", "LightAmber": "Fixed_Amber", "LiverySheriff": "Livery_sheriff",
             "LiveryPatch": "Livery_sheriff_Rear"}
OBJECTS = {"Lamp_Housings": "LampHousing", "Push_Bumper": "Fixed_PushBar", "Mirror_Glass": "MirrorGlass", "Spotlight_Glass": "SpotLens", "Lightbar_Clear": "LightWhite",
           "Push_Light_Red": "LightRed_Front", "Push_Light_Blue": "LightBlue_Front", "Deck_Light_Red": "LightRed_Rear", "Deck_Light_Blue": "LightBlue_Rear",
           "Livery_Fender": "Livery_sheriff_Fender", "Livery_Quarter": "Livery_sheriff_Quarter", "Livery_Rear": "Livery_sheriff_Rear"}
SIDED = {"Headlight_DRL": "SignalF", "Headlight_Amber": "SignalF", "Taillight_LED": "Brake"}       # split down the middle, +y is the driver's left
KEEP_UV = {"Wheel", "WheelRim", "WheelHub", "Livery_sheriff", *PATCHES}
PLASTIC = ("Trim", "Fixed_PushBar", "Interior")
TEX_DIR = os.path.join(V.OUT, "textures", "danton_striker")
TINT = {"Paint": (0, .021, .091), "WheelRim": (.016, .016, .018)}                                   # preview colours of the tintable parts (the game sets its own)


def part_of(obj, mat, c):
    if obj.startswith("Wheel_F"): return V.WHEEL_PARTS[mat]
    if obj in ("Lightbar_Red", "Lightbar_Blue"): return f"Light{obj[9:]}_Bar{'Inner' if abs(c.y) < .222 else 'Outer'}"
    if obj in SIDED: return SIDED[obj] + ("L" if c.y > 0 else "R")
    return OBJECTS.get(obj) or MATERIALS[mat]


def collect(col):
    """Split every object by role and join by role: {part: bmesh in studs}, each corner keeping its normal in the layer n0."""
    parts, source = {}, 0
    dg = bpy.context.evaluated_depsgraph_get()
    for o in sorted(col.objects, key=lambda o: o.name):
        if o.name == "Plate" or re.fullmatch(r"Wheel_(FR|RL|RR)", o.name): continue
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg); wheel = o.name == "Wheel_FL"
        to = V.WHEEL_TO_STUDS if wheel else V.TO_STUDS @ o.matrix_world
        nrm = np.array([c.vector[:] for c in me.corner_normals]) @ np.array(to.to_3x3().normalized()).T
        mats = [m.name.split(".")[0].removeprefix("PSUV_") for m in me.materials]; roles = [part_of(o.name, mats[p.material_index], p.center) for p in me.polygons]
        source += sum(len(p.vertices) - 2 for p in me.polygons)
        if "custom_normal" in me.attributes: me.attributes.remove(me.attributes["custom_normal"])
        if not (wheel or o.name.startswith("Livery_")):
            while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
        me.attributes.new("n0", "FLOAT_VECTOR", "CORNER").data.foreach_set("vector", nrm.astype(np.float32).ravel()); me.transform(to)
        for role in sorted(set(roles)):
            b = bmesh.new(); b.from_mesh(me); b.faces.ensure_lookup_table()
            bmesh.ops.delete(b, geom=[f for f, r in zip(b.faces[:], roles) if r != role], context="FACES")
            for f in b.faces: f.material_index = 0
            tmp = bpy.data.meshes.new("tmp"); b.to_mesh(tmp); b.free(); parts.setdefault(role, bmesh.new()).from_mesh(tmp); bpy.data.meshes.remove(tmp)
        bpy.data.meshes.remove(me)
    return parts, source


def decal_panels(parts):
    """Flat text panels just off the paint: front doors under the handle inside the pressing, and the trunk face under the light band."""
    side = [v.co.copy() for v in parts["Paint"].verts]; Y = lambda x: (x - D.WB / 2) * S
    x0, x1, z0, z1 = 1.26, 2.08, .50, .80
    out = max(abs(c.x) for c in side if x0 < c.y / S + D.WB / 2 < x1 and z0 < c.z / S < z1) + .006 * S
    made = {n: ([(s * out, Y(x), z * S) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))], Vector((s, 0, 0))) for n, s in (("DecalDoorR", 1), ("DecalDoorL", -1))}
    hw, r0, r1 = .42, .792, .895; back = max(-c.y for c in side if abs(c.x) / S < hw and r0 - .004 < c.z / S < r1) + .006 * S
    made["DecalRear"] = ([(y * S, -back, z * S) for y, z in ((-hw, r0), (hw, r0), (hw, r1), (-hw, r1))], Vector((0, -1, 0)))
    for name, (q, want) in made.items():
        b = parts[name] = bmesh.new(); f = b.faces.new([b.verts.new(p) for p in q]); f.normal_update()
        if f.normal.dot(want) < 0: f.normal_flip()


def build_parts(parts, meta):
    """export_vanguard.build() with one change: parts that carry a texture keep their UV layer."""
    for name, y in (("MarkFront", -meta["frontZ"]), ("MarkRear", -meta["rearZ"])):
        b = parts[name] = bmesh.new(); bmesh.ops.create_cube(b, size=.1, matrix=Matrix.Translation((0, y, .05)))
    missing, extra = set(V.REQUIRED) - set(parts), set(parts) - set(V.REQUIRED)
    assert not missing and not extra, f"parts missing {missing}, unexpected {extra}"
    col = bpy.data.collections.new(V.ID); bpy.context.scene.collection.children.link(col); root = bpy.data.objects.new(V.ID, None); col.objects.link(root); tris = {}
    for name in V.REQUIRED:
        if name in PLASTIC or name.startswith("Wheel"): bmesh.ops.triangulate(parts[name], faces=parts[name].faces[:])      # tangents need triangles
        me = bpy.data.meshes.new(name); parts[name].to_mesh(me); parts[name].free()
        if name != "Grille" and name not in KEEP_UV:
            while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
        me.materials.clear(); me.materials.append(V.look(name)); o = bpy.data.objects.new(name, me); assert o.name == name, f"name taken: {name} became {o.name}"
        col.objects.link(o); o.parent = root; o.hide_render = name.startswith(("Mark", "Decal")); tris[name] = sum(len(p.vertices) - 2 for p in me.polygons)
        assert 0 < tris[name] < V.MAX_TRIS, f"{name}: {tris[name]} tris"
    return col, root, tris


# ---------------------------------------------------------------- textures
def make_textures(root, meta, ao_rays=12):
    """Bake every image, build the materials and put them on the parts. Returns {material name: [images]}."""
    t0 = time.time(); obj = lambda n: bpy.data.objects[n]; tex = lambda n: os.path.join(TEX_DIR, n + ".png")
    log = lambda m: print(f"  [tex {time.time() - t0:5.1f}s] {m}", flush=True)
    # --- unwraps
    miss = K.unwrap_mirrored(obj("Paint"), S); log(f"paint unwrapped, {miss} faces matched by nearest")
    for n in PLASTIC: K.box_uv(obj(n), .20 / 3 * S)                     # tile 67 mm: three times finer than before
    K.disc_uv(obj("WheelRim"), S); K.chrome_uv(obj("WheelHub"), S)
    # --- occlusion scene: the car, plus the four wheels in place
    wheels = bpy.data.collections.new("ao_wheels"); bpy.context.scene.collection.children.link(wheels); copies = []
    for n in ("Wheel", "WheelRim", "WheelHub"):
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1):
                o = bpy.data.objects.new("w_" + n, obj(n).data); o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); wheels.objects.link(o); copies.append(o)
    bpy.context.view_layer.update()
    car = [o for o in root.children if not o.name.startswith(("Mark", "Decal", "Livery")) and o.name not in ("Glass", "LampGlass", "BarGlass")]
    tree = T.scene_tree(car + copies); log("occlusion scene built")
    wxy = [(s * meta["trackHalf"] / S, -z / S) for z in (meta["frontAxleZ"], meta["rearAxleZ"]) for s in (1, -1)]; front, rear = -meta["frontZ"] / S, meta["rearZ"] / S
    dist = .40 * S; size = 1024; n2 = lambda seed: (np.clip(T.fnoise(size, size, 2.0, seed) * .5 + .5, 0, 1)).astype(np.float32)

    def shade_maps(objs, only_half=False, rays=ao_rays):
        U, P, N = [], [], []
        for o in objs:
            u, p, n = T.mesh_triangles(o)
            if only_half: k = p[:, :, 0].mean(1) >= -1e-6; u, p, n = u[k], p[k], n[k]
            U.append(u); P.append(p); N.append(n)
        pos, nrm, mask = T.rasterise(np.concatenate(U), np.concatenate(P), np.concatenate(N), size)
        ao = T.occlusion(tree, pos, nrm, mask, dist, rays=rays) if "--no-ao" not in sys.argv else np.where(mask, 1.0, 1.0).astype(np.float32)
        ao = np.where(mask, T.blur(ao * mask, .9) / np.maximum(T.blur(mask.astype(np.float32), .9), 1e-3), 1).astype(np.float32)           # the rays are a little noisy
        return pos, nrm, mask, ao
    out = {}; half = lambda a: a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, -1).mean((1, 3)).astype(np.float32)          # 1024 -> 512: roughness is smooth, 512 does
    # --- paint
    pos, nrm, mask, ao = shade_maps([obj("Paint")], only_half=True); log(f"paint raster+AO, {mask.mean() * 100:.0f}% of the image used")
    g = K.grime(pos / S, wxy, n2(5), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.25
    v = (.915 + .05 * g + .02 * (n2(6) - .5)) * (.50 + .50 * a); rough = .39 + .22 * g + .10 * (1 - a) + .03 * (n2(7) - .5)
    color = np.repeat(v[..., None], 3, -1).astype(np.float32); rough = rough.astype(np.float32)
    mask2 = T.dilate([color, rough], mask, 10); color[~mask2] = .9; rough[~mask2] = .4
    mr = np.stack([np.ones((size, size)), rough, np.zeros((size, size))], -1).astype(np.float32)
    out["Paint"] = (T.save_image(tex("paint_color"), color, True), T.save_image(tex("paint_mr"), half(mr), False), None)
    # --- livery
    lv = [obj("Livery_sheriff"), *[obj(n) for n in PATCHES]]
    slab_mask = T.rasterise(*T.mesh_triangles(lv[0]), size)[2]
    pos, nrm, mask, ao = shade_maps(lv, rays=ao_rays); log("livery raster+AO")
    art, alpha = LIV.paint_art(slab_mask); log("livery art")
    g = K.grime(pos / S, wxy, n2(8), front, rear) * mask; a = np.clip(ao, 0, 1) ** 1.25; shade = (1 - .22 * g) * (.50 + .50 * a)
    color = (art * shade[..., None]).astype(np.float32); rough = (.36 + .20 * g + .10 * (1 - a)).astype(np.float32)
    valid = slab_mask.copy()
    for p in LIV.PATCHES.values():
        for (rx, ry, rw, rh) in p["rects"].values(): valid[ry:ry + rh, rx:rx + rw] = True
    valid2 = T.dilate([color, rough], valid, 10); color[~valid2] = .9; rough[~valid2] = .4
    alpha = alpha.astype(np.float32); alpha[~valid] = 0                                      # the slab is cut out by alpha too: smooth edge, no ragged skin
    rgba = np.concatenate([color, alpha[..., None]], -1); mr = np.stack([np.ones((size, size)), rough, np.zeros((size, size))], -1).astype(np.float32)
    out["Livery"] = (T.save_image(tex("livery_color"), rgba, True), T.save_image(tex("livery_mr"), half(mr), False), None)
    # --- tire, rim, plastic
    for key, fn, name in (("Tire", TT.tire_maps, "tire"), ("Rim", lambda: K.rim_maps(512), "rim"), ("Plastic", lambda: K.plastic_maps(256), "plastic")):
        m = fn()
        if key == "Tire": m["color"], m["mr"] = half(m["color"]), half(m["mr"])                                  # normal stays 1024, the rest 512
        out[key] = (T.save_image(tex(name + "_color"), m["color"], True), T.save_image(tex(name + "_mr"), m["mr"], False), T.save_image(tex(name + "_normal"), m["normal"], False)); log(key)
    # --- materials
    M = {"Paint": T.pbr_material("Striker_Paint", out["Paint"][0], out["Paint"][1]),
         "LiveryPatch": T.pbr_material("Striker_LiveryPatch", out["Livery"][0], out["Livery"][1], alpha=True), "Tire": T.pbr_material("Striker_Tire", *(out["Tire"][i] for i in (0, 1, 2))),
         "Rim": T.pbr_material("Striker_Rim", *(out["Rim"][i] for i in (0, 1, 2))), "Plastic": T.pbr_material("Striker_Plastic", *(out["Plastic"][i] for i in (0, 1, 2)))}
    use = {"Paint": "Paint", "Livery_sheriff": "LiveryPatch", "Wheel": "Tire", "WheelRim": "Rim", "WheelHub": "Rim", **{p: "LiveryPatch" for p in PATCHES}, **{p: "Plastic" for p in PLASTIC}}
    for part, key in use.items(): me = obj(part).data; me.materials.clear(); me.materials.append(M[key])
    for o in copies: bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(wheels); log("materials set")
    return M, out


def patch_glb(path):
    """Force the cut-out livery patches to alphaMode MASK, whatever the exporter picked."""
    data = open(path, "rb").read(); magic, ver, total = struct.unpack("<4sII", data[:12]); n, kind = struct.unpack("<II", data[12:20]); js = json.loads(data[20:20 + n]); rest = data[20 + n:]
    for m in js["materials"]:
        if m["name"] == "Striker_LiveryPatch": m["alphaMode"] = "MASK"; m["alphaCutoff"] = .5
        elif m["name"].startswith("Striker_"): m.pop("alphaMode", None)
    body = json.dumps(js, separators=(",", ":")).encode(); body += b" " * (-len(body) % 4)
    open(path, "wb").write(struct.pack("<4sII", magic, ver, 12 + 8 + len(body) + len(rest)) + struct.pack("<II", len(body), kind) + body + rest)
    return js


# ---------------------------------------------------------------- review renders (never part of the game files)
def cull_backfaces():
    """Roblox draws only the front of every face. Cycles ignores the material's culling flag, so every material gets Geometry.Backfacing -> Transparent:
    a tire (or patch, rim, hub) that is inside out then shows holes in the review renders, just like in the game."""
    for m in bpy.data.materials:
        if not m.use_nodes: continue
        nt = m.node_tree; out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output), None)
        if out is None or not out.inputs["Surface"].links: continue
        src = out.inputs["Surface"].links[0].from_socket; mix = nt.nodes.new("ShaderNodeMixShader"); geo = nt.nodes.new("ShaderNodeNewGeometry"); clear = nt.nodes.new("ShaderNodeBsdfTransparent")
        nt.links.new(geo.outputs["Backfacing"], mix.inputs[0]); nt.links.new(src, mix.inputs[1]); nt.links.new(clear.outputs[0], mix.inputs[2]); nt.links.new(mix.outputs[0], out.inputs["Surface"])


def render_views(root, meta, names, folder, samples=48):
    sc = bpy.context.scene; wheels = bpy.data.collections.new("pv_wheels"); sc.collection.children.link(wheels)
    for n in ("Wheel", "WheelRim", "WheelHub"):
        src = bpy.data.objects[n]; src.hide_render = True
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1):
                o = bpy.data.objects.new("pv_" + n, src.data); o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); wheels.objects.link(o)
    hub = bpy.data.materials["Striker_Rim"].copy(); hub.name = "Striker_Hub"; bpy.data.objects["WheelHub"].data.materials[0] = hub          # chrome: no tint
    for mname, rgb in (("Striker_Paint", TINT["Paint"]), ("Striker_Rim", TINT["WheelRim"])): T.preview_tint(bpy.data.materials[mname], rgb)
    if "--no-cull" not in sys.argv: cull_backfaces()
    g = bpy.data.meshes.new("ground"); b = bmesh.new(); bmesh.ops.create_grid(b, x_segments=1, y_segments=1, size=400); b.to_mesh(g); b.free()
    gm = bpy.data.materials.new("road"); gm.use_nodes = True; bs = next(k for k in gm.node_tree.nodes if k.type == "BSDF_PRINCIPLED"); bs.inputs["Base Color"].default_value = (.075, .075, .08, 1); bs.inputs["Roughness"].default_value = .92
    g.materials.append(gm); go = bpy.data.objects.new("ground", g); sc.collection.objects.link(go)
    w = bpy.data.worlds.new("sky"); sc.world = w; w.use_nodes = True; nt = w.node_tree; bg = next(k for k in nt.nodes if k.type == "BACKGROUND"); sky = nt.nodes.new("ShaderNodeTexSky")
    try:
        sky.sky_type = "MULTIPLE_SCATTERING"
    except Exception: pass
    sky.sun_elevation = math.radians(42); sky.sun_rotation = math.radians(250); sky.air_density = 1.0; sky.sun_intensity = .45; sky.sun_size = math.radians(1.2); nt.links.new(sky.outputs[0], bg.inputs[0]); bg.inputs[1].default_value = 1.0
    sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.view_settings.view_transform = "AgX"; sc.view_settings.exposure = float(os.environ.get("EXPO", "-1.0"))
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
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.clip_end = 400
    yf = lambda xm: (xm - D.WB / 2) * S                                   # model metres along the car -> studs along y
    VIEWS = {"side": ((44, 0, 4.2), (0, 0, 2.0), 95, (1400, 560)), "side_l": ((-44, 0, 4.2), (0, 0, 2.0), 95, (1400, 560)), "front34": ((20, 25, 6.0), (0, 0, 2.0), 50, (1300, 740)), "rear34": ((-20, -24, 6.0), (0, 0, 2.0), 50, (1300, 740)),
             "tire": ((8.6, 10.8, 2.0), (2.5, 4.5, 1.0), 62, (1100, 760)), "tire_side": ((10, 4.5, 1.2), (2.4, 4.5, 1.05), 62, (1100, 760)),
             "door_r": ((11, -.7, 2.6), (2.65, -.4, 1.9), 62, (1400, 640)), "door_l": ((-11, -.7, 2.6), (-2.65, -.4, 1.9), 62, (1400, 640)),
             "star": ((6.2, yf(2.05) + 1.0, 2.5), (2.65, yf(2.05), 1.9), 75, (1100, 760)), "rear": ((0, -16.5, 3.6), (0, -7.5, 2.3), 50, (1200, 740)),
             "fender": ((8.0, yf(2.75) + 3.0, 3.0), (2.7, yf(2.75), 2.6), 75, (1200, 700)), "quarter": ((-8.0, yf(-.1) - 3, 3.0), (-2.6, yf(-.1), 2.7), 75, (1200, 700)),
             "pushbar": ((4.5, 12.0, 2.6), (0, 6.4, 1.5), 60, (1200, 760)), "wheel_l": ((-10, 4.5, 1.2), (-2.4, 4.5, 1.05), 62, (1100, 760))}
    os.makedirs(folder, exist_ok=True); made = []
    for n in names:
        eye, to, lens, (rw, rh) = VIEWS[n]; cam.location = Vector(eye); cam.data.lens = lens; cam.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        sc.render.resolution_x, sc.render.resolution_y = rw, rh; sc.render.filepath = os.path.join(folder, f"striker_{n}.png"); bpy.ops.render.render(write_still=True); made.append(sc.render.filepath)
    return made


def main():
    t0 = time.time()
    bpy.ops.wm.read_factory_settings(use_empty=True); D.build_all(); col = D.S.COL
    parts, source = collect(col); got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces)
    assert got == source, f"triangles lost or doubled: {source} in, {got} out"
    for o in list(col.objects): bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes): bpy.data.meshes.remove(me)
    for name in ("WheelRim", "WheelHub"): V.centre_on_axle(parts[name])
    decal_panels(parts); meta = V.measure(parts); meta["liveries"] = ["slick", "sheriff"]; out, root, tris = build_parts(parts, meta)
    for o in root.children:                             # put the stored normals back as real split normals
        me = o.data; a = me.attributes.get("n0")
        if a is None: continue
        n = np.empty(len(me.loops) * 3, np.float32); a.data.foreach_get("vector", n); n = n.reshape(-1, 3); me.attributes.remove(me.attributes["n0"]); f = np.repeat(np.array([p.normal[:] for p in me.polygons]), [p.loop_total for p in me.polygons], axis=0)
        n = np.where((np.linalg.norm(n, axis=1) < .5)[:, None], f, n); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set(n.tolist())
    print(f"built in {time.time() - t0:.0f}s", flush=True)
    for name, alpha in SEE_THROUGH.items():
        m = bpy.data.objects[name].data.materials[0]; next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = alpha
    M, imgs = make_textures(root, meta)
    meta["tris"] = sum(tris.values()); fbx = os.path.join(V.OUT, "fbx", V.ID + ".fbx"); ocv.export_fbx(SimpleNamespace(root=root), fbx)
    bpy.ops.object.select_all(action="DESELECT"); root.select_set(True)
    for o in root.children: o.select_set(True)
    glb = fbx[:-4] + ".glb"
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False, export_tangents=True, export_texcoords=True, export_normals=True, export_image_format="AUTO")
    js = patch_glb(glb)
    with open(os.path.join(V.OUT, "meta", V.ID + ".json"), "w") as f: json.dump(meta, f, indent=1)
    V.write_luau(meta)
    if "--save-blend" in sys.argv: bpy.ops.wm.save_as_mainfile(filepath=sys.argv[sys.argv.index("--save-blend") + 1], compress=True)
    if "--no-render" not in sys.argv:
        names = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")] if "--" in sys.argv else []
        made = render_views(root, meta, names or ["side", "front34", "rear34", "tire", "door_r", "door_l", "star", "rear"], os.path.join(V.OUT, "previews", "realism"))
        print("renders", made)
    print(f"[{V.ID}] ok: {meta['tris']} tris in {len(tris)} parts, {time.time() - t0:.0f}s"); print(json.dumps(tris)); print(json.dumps(meta))
    print("MATERIALS", [(m["name"], m.get("alphaMode"), list(m.get("pbrMetallicRoughness", {}).keys()), "normalTexture" in m) for m in js["materials"] if m["name"].startswith("Striker_")])


if __name__ == "__main__":
    main()
