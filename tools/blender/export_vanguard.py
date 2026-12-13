"""Export the Forge Vanguard for Roblox: one mesh per color and light role, named the way the game reads them.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/export_vanguard.py [-- --no-render]

Copies the finished parts out of forge_vanguard.blend into an empty scene, so the .blend is only ever read.
Scale, origin, axes, markers and FBX settings come from ocv.py, same as every other vehicle.
Writes assets/vehicles/fbx|meta|previews for forge_vanguard and its line in src/shared/VehicleModels.luau.
"""
import bmesh
import bpy
import json
import math
import os
import re
import sys
from types import SimpleNamespace
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import ocv  # noqa: E402

ID, NAME = "forge_vanguard", "Forge Vanguard Utility"
OUT = os.path.join(ROOT, "assets", "vehicles")
MAX_TRIS = 20000                        # Roblox import limit per mesh
WB = 3.025                              # wheelbase; the model has the rear axle at x 0, front toward +x, driver's side +y
SEG = .108                              # lightbar lamp pitch, five lamps a side counted out from the middle
SEATS = (1.60, .60)                     # seat cushion centres
S = ocv.S
# model metres -> ocv frame in studs: +x right, +y front, wheelbase midpoint at the origin
TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
# the shared wheel has its outer face on +y; the game expects it on +x (right side) and turns it for the left
WHEEL_TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, 1, 0, 0), (-1, 0, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)))

BY_MATERIAL = {
    "Paint": "Paint", "Glass": "Glass", "Trim": "Trim", "LampTrim": "Trim", "Gloss": "Gloss", "Silver": "Silver", "Skid": "SilverDark",
    "Interior": "Interior", "Grille": "Grille", "LampHousing": "LampHousing", "TailLens": "TailLens", "Reflector": "Reflector",
    "LampLens": "HeadLight", "LampClear": "ReverseLight",
}
BY_OBJECT = {
    "Exhaust_Tips": "Chrome", "Mirror_Glass_L": "MirrorGlass", "Mirror_Glass_R": "MirrorGlass", "Spotlight_Glass": "SpotLens",
    "Headlight_L_LED": "SignalFL", "Headlight_R_LED": "SignalFR", "Taillight_L_LED": "BrakeL", "Taillight_R_LED": "BrakeR",
    "Lightbar_Clear": "LightWhite", "Grille_Light_Red": "LightRed_Front", "Grille_Light_Blue": "LightBlue_Front",
    "Window_Light_Red": "LightRed_Rear", "Liftgate_Light_Red": "LightRed_Rear",
    "Window_Light_Blue": "LightBlue_Rear", "Liftgate_Light_Blue": "LightBlue_Rear",
}
WHEEL_PARTS = {"Rubber": "Wheel", "Rim": "WheelRim", "Chrome": "WheelHub"}
DECALS = ("DecalDoorL", "DecalDoorR", "DecalRear")
REQUIRED = ["Paint", "Glass", "Trim", "Gloss", "Silver", "SilverDark", "Chrome", "Interior", "Grille", "LampHousing", "TailLens", "Reflector", "MirrorGlass",
            "HeadLight", "SignalFL", "SignalFR", "BrakeL", "BrakeR", "ReverseLight", "LightWhite", "SpotLens",
            "LightRed_BarInner", "LightRed_BarOuter", "LightBlue_BarInner", "LightBlue_BarOuter",
            "LightRed_Front", "LightBlue_Front", "LightRed_Rear", "LightBlue_Rear", "Wheel", "WheelRim", "WheelHub",
            *DECALS, "MarkFront", "MarkRear"]
# preview colors (the game sets its own); they also land in the FBX as plain diffuse colors
LOOK = {  # color, metallic, roughness, glow
    "Paint": ((.86, .87, .88), 0, .22, 0), "Glass": ((.010, .012, .015), 0, .10, 0), "Trim": ((.022, .022, .024), 0, .55, 0),
    "Gloss": ((.009, .009, .010), 0, .22, 0), "Silver": ((.62, .63, .64), .2, .40, 0), "SilverDark": ((.23, .23, .24), .3, .40, 0), "Chrome": ((.75, .75, .77), 1, .12, 0),
    "Interior": ((.02, .02, .022), 0, .8, 0), "Grille": ((.012, .012, .013), 0, .75, 0), "LampHousing": ((.008, .008, .009), 0, .45, 0),
    "TailLens": ((.13, .002, .004), 0, .14, 0), "Reflector": ((.42, .004, .004), 0, .30, 0), "MirrorGlass": ((.75, .75, .77), 1, .12, 0),
    "HeadLight": ((.055, .062, .070), .1, .08, 0), "Signal": ((1, 1, 1), 0, .2, 5), "Brake": ((.85, 0, 0), 0, .2, .7),
    "ReverseLight": ((.70, .71, .73), 0, .20, 0), "LightWhite": ((.70, .71, .73), 0, .20, 0), "SpotLens": ((.75, .75, .77), 1, .12, 0),
    "LightRed": ((.90, 0, 0), 0, .2, .9), "LightBlue": ((0, .03, .95), 0, .2, 1.1), "WheelRim": ((.012, .012, .013), .4, .32, 0),
    "WheelHub": ((.75, .75, .77), 1, .12, 0), "Wheel": ((.016, .016, .017), 0, .8, 0), "Decal": ((.9, .9, .9), 0, .5, 0), "Mark": ((1, 0, 1), 0, .5, 0),
}


def look(part):
    key = next(k for k in sorted(LOOK, key=len, reverse=True) if part.startswith(k))
    m = bpy.data.materials.get("FV_" + part) or bpy.data.materials.new("FV_" + part)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    c, metal, rough, glow = LOOK[key]
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    b.inputs["Emission Color"].default_value = (*c, 1)
    b.inputs["Emission Strength"].default_value = glow
    m.diffuse_color = (*c, 1)
    return m


def part_of(obj, mat, centre):
    """The one part a face belongs to. centre is in model metres."""
    if obj.startswith("Wheel_F") or obj.startswith("Wheel_R"):
        return WHEEL_PARTS[mat]
    if obj in ("Lightbar_Red", "Lightbar_Blue"):
        return f"Light{obj[9:]}_Bar{'Inner' if abs(centre.y) < 2 * SEG else 'Outer'}"
    if obj in BY_OBJECT:
        return BY_OBJECT[obj]
    if mat not in BY_MATERIAL:
        raise ValueError(f"{obj}: no export part for material {mat}")
    return BY_MATERIAL[mat]


def load_source():
    """Append the finished car (copies in memory, nothing is written back)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(os.path.join(HERE, "forge_vanguard.blend"), link=False) as (src, dst):
        dst.collections = ["ForgeVanguard"]
    col = dst.collections[0]
    bpy.context.scene.collection.children.link(col)
    bpy.context.view_layer.update()
    return col


def collect(col):
    """Split every part by role and join by role. Returns {part: bmesh in studs}, plus the source triangle count."""
    dg = bpy.context.evaluated_depsgraph_get()
    parts, source = {}, 0
    for o in sorted(col.objects, key=lambda o: o.name):
        wheel = re.fullmatch(r"Wheel_[FR][LR]", o.name)
        if wheel and o.name != "Wheel_FL":
            continue                                        # same mesh four times, the game wants one
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
        if wheel:
            world, to = Matrix.Identity(4), WHEEL_TO_STUDS
        else:
            world, to = o.matrix_world.copy(), TO_STUDS
        me.transform(world)
        if world.determinant() < 0:
            me.flip_normals()                               # mirrored lamps: faces back to front after the flip
        mats = [m.name.split(".")[0].removeprefix("PSUV_") for m in me.materials]
        roles = [part_of(o.name, mats[p.material_index], p.center) for p in me.polygons]
        source += sum(len(p.vertices) - 2 for p in me.polygons)
        me.transform(to)
        for role in sorted(set(roles)):
            b = bmesh.new()
            b.from_mesh(me)
            b.faces.ensure_lookup_table()
            bmesh.ops.delete(b, geom=[f for f, r in zip(b.faces[:], roles) if r != role], context="FACES")
            for f in b.faces:
                f.material_index = 0
            tmp = bpy.data.meshes.new("tmp")
            b.to_mesh(tmp)
            b.free()
            parts.setdefault(role, bmesh.new()).from_mesh(tmp)
            bpy.data.meshes.remove(tmp)
        bpy.data.meshes.remove(me)
    return parts, source


def centre_on_axle(b):
    """The game places wheel parts by their bounding box centre. Five lug nuts and a one-sided hub pull that off the
    axle, so one triangle on the inboard side squares the box up. It faces into the wheel, so it never shows."""
    x, y, z = (max(abs(v.co[i]) for v in b.verts) for i in range(3))
    f = b.faces.new([b.verts.new(p) for p in ((-x, -y, -z), (-x, y, -z), (-x, 0, z))])
    f.normal_update()
    if f.normal.x < 0:
        f.normal_flip()


def decal_panels(parts):
    """Flat text panels just off the surface. Doors: front doors, between the seams, under the handle. Rear: liftgate under the plate."""
    side = [v.co for v in parts["Paint"].verts]

    def box(a, b, c, d, pick):                              # furthest paint inside a window, in metres
        return max(pick(co) for co in side if a < co.y / S + WB / 2 < b and c < co.z / S < d)
    x0, x1, z0, z1 = 1.32, 2.33, .62, 1.02
    out = box(x0 - .1, x1 + .1, z0 - .1, z1 + .05, lambda c: abs(c.x)) + .012 * S
    Y = lambda x: (x - WB / 2) * S
    made = {}
    for name, s in (("DecalDoorR", 1), ("DecalDoorL", -1)):
        q = [(s * out, Y(x), z * S) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]
        made[name] = (q, Vector((s, 0, 0)))
    hw, r0, r1 = .52, .715, .865
    back = max(-c.y for c in side if abs(c.x) / S < hw + .05 and r0 - .03 < c.z / S < r1 + .03) + .012 * S
    made["DecalRear"] = ([(y * S, -back, z * S) for y, z in ((-hw, r0), (hw, r0), (hw, r1), (-hw, r1))], Vector((0, -1, 0)))
    for name, (q, want) in made.items():
        b = parts[name] = bmesh.new()
        f = b.faces.new([b.verts.new(p) for p in q])
        f.normal_update()
        if f.normal.dot(want) < 0:
            f.normal_flip()


def measure(parts):
    """Chassis numbers from the geometry itself, in studs (front is -Z in Roblox, +y here)."""
    skip = {"Wheel", "WheelRim", "WheelHub", "MarkFront", "MarkRear", *DECALS}
    bar = {"LightWhite", *(p for p in parts if "_Bar" in p)}
    car = {p: [v.co for v in b.verts] for p, b in parts.items() if p not in skip}
    allv = [c for vs in car.values() for c in vs]
    front, rear = max(c.y for c in allv), min(c.y for c in allv)
    width = 2 * max(abs(c.x) for p in ("Paint", "Trim") for c in car[p])            # without mirrors, like the other cars
    bar_y = [c.y for p in bar for c in car[p]]
    lo, hi = min(bar_y) - .05 * S, max(bar_y) + .05 * S
    height = max(c.z for p, vs in car.items() if p not in bar for c in vs if not (lo < c.y < hi))     # antenna tip, lightbar left out
    wheel = [v.co for v in parts["Wheel"].verts]
    r3 = lambda x: round(x, 3)
    return {
        "name": NAME, "length": r3(front - rear), "width": r3(width), "height": r3(height),
        "frontAxleZ": r3(-WB / 2 * S), "rearAxleZ": r3(WB / 2 * S), "trackHalf": r3(TRACK / 2 * S),
        "wheelRadius": r3(max(c.z for c in wheel)), "wheelWidth": r3(max(c.x for c in wheel) - min(c.x for c in wheel)),
        "frontZ": r3(-front), "rearZ": r3(-rear), "seatRowsZ": [r3((WB / 2 - x) * S) for x in SEATS], "dualRear": False,
        "roofY": r3(max(c.z for c in car["Paint"])), "lightbarZ": r3(-(min(bar_y) + max(bar_y)) / 2), "liveries": ["slick"],
    }


def build(parts, meta):
    """Objects under an empty named after the model, same layout ocv.finish() makes."""
    for name, y in (("MarkFront", -meta["frontZ"]), ("MarkRear", -meta["rearZ"])):
        b = parts[name] = bmesh.new()
        bmesh.ops.create_cube(b, size=.1, matrix=Matrix.Translation((0, y, .05)))
    missing, extra = set(REQUIRED) - set(parts), set(parts) - set(REQUIRED)
    assert not missing and not extra, f"parts missing {missing}, unexpected {extra}"
    col = bpy.data.collections.new(ID)
    bpy.context.scene.collection.children.link(col)
    root = bpy.data.objects.new(ID, None)
    col.objects.link(root)
    tris = {}
    for name in REQUIRED:
        me = bpy.data.meshes.new(name)
        parts[name].to_mesh(me)
        parts[name].free()
        if name != "Grille":
            while me.uv_layers:
                me.uv_layers.remove(me.uv_layers[0])
        me.materials.clear()
        me.materials.append(look(name))
        o = bpy.data.objects.new(name, me)
        assert o.name == name, f"name taken: {name} became {o.name}"
        col.objects.link(o)
        o.parent = root
        o.hide_render = name.startswith(("Mark", "Decal"))
        tris[name] = sum(len(p.vertices) - 2 for p in me.polygons)
        assert 0 < tris[name] < MAX_TRIS, f"{name}: {tris[name]} tris"
    return col, root, tris


def preview(col, root, meta):
    """Same studio render as the other vehicles, with the wheels on."""
    show = bpy.data.collections.new(ID + "_preview")
    bpy.context.scene.collection.children.link(show)
    for name in ("Wheel", "WheelRim", "WheelHub"):
        src = bpy.data.objects[name]
        src.hide_render = True
        for z in (meta["frontAxleZ"], meta["rearAxleZ"]):
            for s in (1, -1):
                o = bpy.data.objects.new("WheelPreview", src.data)
                o.location = (s * meta["trackHalf"], -z, meta["wheelRadius"])
                o.rotation_euler = (0, 0, 0 if s > 0 else math.pi)
                show.objects.link(o)
    v = SimpleNamespace(L=meta["length"] / S, H=meta["height"] / S, root=root, collection=col, preview=show)
    ocv.render_preview(v, os.path.join(OUT, "previews", ID + ".png"))
    ocv.render_preview(v, os.path.join(OUT, "previews", ID + "_rear.png"), size=600, direction=(-1.1, -1.2, .5))


def write_luau(m):
    """Replace this model's line only, in build.py's format."""
    num = lambda x: repr(float(x)).rstrip("0").rstrip(".")
    line = (f'\t{ID} = {{ name = "{m["name"]}", length = {num(m["length"])}, width = {num(m["width"])}, height = {num(m["height"])}, '
            f'frontAxleZ = {num(m["frontAxleZ"])}, rearAxleZ = {num(m["rearAxleZ"])}, trackHalf = {num(m["trackHalf"])}, '
            f'wheelRadius = {num(m["wheelRadius"])}, wheelWidth = {num(m["wheelWidth"])}, frontZ = {num(m["frontZ"])}, rearZ = {num(m["rearZ"])}, '
            f'seatRowsZ = {{ {", ".join(num(z) for z in m["seatRowsZ"])} }}, roofY = {num(m["roofY"])}, lightbarZ = {num(m["lightbarZ"])}, '
            f'dualRear = false, liveries = {{ {", ".join(chr(34) + x + chr(34) for x in m["liveries"])} }} }},')
    path = os.path.join(ROOT, "src", "shared", "VehicleModels.luau")
    with open(path, newline="") as f:
        text = f.read()
    text, n = re.subn(rf"(?m)^\t{ID} = .*?(?=\r?$)", lambda _: line, text)
    assert n == 1, f"{ID} found {n} times in VehicleModels.luau"
    with open(path, "w", newline="") as f:
        f.write(text)


def main():
    global TRACK
    col = load_source()
    TRACK = 2 * abs(next(o for o in col.objects if o.name == "Wheel_FL").matrix_world.translation.y)
    parts, source = collect(col)
    got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces)
    assert got == source, f"triangles lost or doubled: {source} in, {got} out"
    for o in list(col.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(col)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me)
    for name in ("WheelRim", "WheelHub"):
        centre_on_axle(parts[name])
    decal_panels(parts)
    meta = measure(parts)
    out, root, tris = build(parts, meta)
    meta["tris"] = sum(tris.values())
    ocv.export_fbx(SimpleNamespace(root=root), os.path.join(OUT, "fbx", ID + ".fbx"))
    with open(os.path.join(OUT, "meta", ID + ".json"), "w") as f:
        json.dump(meta, f, indent=1)
    write_luau(meta)
    if "--no-render" not in sys.argv:
        preview(out, root, meta)
    print(f"[{ID}] ok: {meta['tris']} tris in {len(tris)} parts")
    print(json.dumps(tris))
    print(json.dumps(meta))


if __name__ == "__main__":
    main()
