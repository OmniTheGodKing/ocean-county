"""Export the Danton Striker for Roblox: one mesh per color and light role, named the way the game reads them.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/export_striker.py [-- --no-render]

Builds the car from danton_striker.py, so there is no .blend to keep in step. Measuring, markers, the Luau line and
the FBX settings come from export_vanguard.py and ocv.py. Stored surface normals are carried over.
Writes assets/vehicles/fbx/danton_striker.fbx and .glb, meta, previews, and its line in src/shared/VehicleModels.luau.
The front light blade and the amber piece are SignalFL / SignalFR, the way the Vanguard does its lamps. The rear plate is left out: the game adds its own.
Livery_sheriff is the sheriff's door slab, a copy of both doors' skin just off the paint; the game drops it on slick cars.
LiveryTrim_sheriff is the gold line round that slab (sheriff only). The push bar is its own part, Fixed_PushBar; the wheel centre cap is WheelHub.
"""
import bmesh, bpy, json, os, re, sys
import numpy as np
from types import SimpleNamespace
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import danton_striker as D  # noqa: E402
import export_vanguard as V  # noqa: E402
import ocv  # noqa: E402

S = ocv.S
V.ID, V.NAME, V.WB, V.TRACK, V.SEATS = "danton_striker", "Danton Striker Pursuit", D.WB, D.TRACK, (1.45, .50)
V.TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -D.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
V.REQUIRED = ["Fixed_Amber", "LampGlass", "BarGlass", "Livery_sheriff", "LiveryTrim_sheriff", "Fixed_PushBar", *V.REQUIRED]
V.LOOK.update({"Fixed_Amber": ((.76, .19, .01), 0, .25, 0), "LampGlass": ((.30, .32, .34), 0, .05, 0), "BarGlass": ((.80, .82, .85), 0, .05, 0), "Interior": ((.06, .06, .065), 0, .8, 0), "HeadLight": ((.62, .65, .68), .2, .10, 0),
               "Signal": ((.85, .87, .90), 0, .2, .4), "LampHousing": ((.010, .010, .011), 0, .30, 0),
               "Paint": ((0, .021, .091), 0, .22, 0), "Livery_sheriff": ((.80, .80, .80), 0, .22, 0),
               "LiveryTrim_sheriff": ((.584, .372, .042), .35, .30, 0), "Fixed_PushBar": V.LOOK["Trim"]})      # previews: navy car, white sheriff doors
SEE_THROUGH = {"LampGlass": .25, "BarGlass": .22, "Glass": .70}
MATERIALS = {"Paint": "Paint", "Glass": "Glass", "Trim": "Trim", "Gloss": "Gloss", "Interior": "Interior", "Grille": "Grille", "LampGlass": "LampGlass", "BarGlass": "BarGlass",
             "LampTrim": "SilverDark", "LampChrome": "Silver", "Steel": "Chrome", "LampLens": "HeadLight", "LampClear": "ReverseLight", "TailLens": "TailLens", "Reflector": "Reflector", "LightAmber": "Fixed_Amber", "LiverySheriff": "Livery_sheriff", "LiveryTrimSheriff": "LiveryTrim_sheriff"}
OBJECTS = {"Lamp_Housings": "LampHousing", "Push_Bumper": "Fixed_PushBar", "Mirror_Glass": "MirrorGlass", "Spotlight_Glass": "SpotLens", "Lightbar_Clear": "LightWhite",
           "Push_Light_Red": "LightRed_Front", "Push_Light_Blue": "LightBlue_Front", "Deck_Light_Red": "LightRed_Rear", "Deck_Light_Blue": "LightBlue_Rear"}
SIDED = {"Headlight_DRL": "SignalF", "Headlight_Amber": "SignalF", "Taillight_LED": "Brake"}       # split down the middle, +y is the driver's left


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


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True); D.build_all(); col = D.S.COL
    parts, source = collect(col); got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces)
    assert got == source, f"triangles lost or doubled: {source} in, {got} out"
    for o in list(col.objects): bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes): bpy.data.meshes.remove(me)
    for name in ("WheelRim", "WheelHub"): V.centre_on_axle(parts[name])
    decal_panels(parts); meta = V.measure(parts); meta["liveries"] = ["slick", "sheriff"]; out, root, tris = V.build(parts, meta)
    for o in root.children:                             # put the stored normals back as real split normals
        me = o.data; a = me.attributes.get("n0")
        if a is None: continue
        n = np.empty(len(me.loops) * 3, np.float32); a.data.foreach_get("vector", n); n = n.reshape(-1, 3); me.attributes.remove(a); f = np.repeat(np.array([p.normal[:] for p in me.polygons]), [p.loop_total for p in me.polygons], axis=0)
        n = np.where((np.linalg.norm(n, axis=1) < .5)[:, None], f, n); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set(n.tolist())
    for name, alpha in SEE_THROUGH.items():
        m = bpy.data.objects[name].data.materials[0]; next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = alpha
    meta["tris"] = sum(tris.values()); fbx = os.path.join(V.OUT, "fbx", V.ID + ".fbx"); ocv.export_fbx(SimpleNamespace(root=root), fbx)
    bpy.ops.export_scene.gltf(filepath=fbx[:-4] + ".glb", export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False)
    with open(os.path.join(V.OUT, "meta", V.ID + ".json"), "w") as f: json.dump(meta, f, indent=1)
    V.write_luau(meta)
    if "--no-render" not in sys.argv: V.preview(out, root, meta)
    print(f"[{V.ID}] ok: {meta['tris']} tris in {len(tris)} parts"); print(json.dumps(tris)); print(json.dumps(meta))


if __name__ == "__main__":
    main()
