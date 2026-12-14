"""Export the Keystone Guardian Pumper for Roblox: one mesh per color and light role, named the way the game reads them.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/export_guardian.py [-- --no-render]

Builds the truck from keystone_guardian.py, which already makes one mesh per role, so this only turns it to the game's
axes and scale, squares up the wheels, adds the markers and writes the files. Surface normals are carried over.
Writes assets/vehicles/fbx/keystone_guardian.fbx and .glb, meta, previews, and its line in src/shared/VehicleModels.luau.
The front wheel is Wheel, WheelRim, WheelHub. The rear dual pair is WheelRear, WheelRimRear, WheelHubRear, centered
between the two tires; its sideways position (rearTrack in VehicleDressing.luau) is printed at the end.
"""
import bmesh, bpy, json, math, os, random, sys
from types import SimpleNamespace
from mathutils import Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import keystone_guardian as G  # noqa: E402
import export_vanguard as V  # noqa: E402
import ocv  # noqa: E402

S, R3 = ocv.S, lambda x: round(x, 3)
V.ID, V.NAME, V.WB = "keystone_guardian", "Keystone Guardian Pumper", G.WB
TRACK_F, TRACK_R, SEATS = 1.085, .885, (4.98, 3.52)                 # half tracks, seat cushion centers
PLATE = (0, -2.385, .495, .33, .165)                                 # license plate: y, x, center height, width, height
TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -G.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
V.LOOK.clear(); V.LOOK.update({k: (c, m, r, glow) for k, (c, m, r, _, glow) in G.LOOK.items()})
V.LOOK.update({k: (*v, 0) for k, v in G.FIXED.items()}); V.LOOK.update({"Decal": ((.9, .9, .9), 0, .5, 0), "Mark": ((1, 0, 1), 0, .5, 0)})
WHEELS = ("Wheel", "WheelRim", "WheelHub"); REAR = tuple(w + "Rear" for w in WHEELS)
ZONES = [f"Light{c}_{z}" for c in ("Red", "Blue") for z in ("BarInner", "BarOuter", "Front", "Rear")] + ["LightRed_Side"]
REQUIRED = {"Paint", "Livery_stripe", "Glass", "Trim", "Gloss", "Chrome", "Silver", "SilverDark", "Interior", "Grille", "LampHousing", "TailLens", "Reflector", "MirrorGlass",
            "HeadLight", "SignalFL", "SignalFR", "BrakeL", "BrakeR", "ReverseLight", "LightWhite", "LightAmber", "LampGlass", "BarGlass", "Plate",
            *V.DECALS, *WHEELS, *REAR, *ZONES, *G.FIXED}


def square_up(o):
    """The game places wheel parts by their bounding box center, so a lopsided rim or hub gets one hidden triangle (see export_vanguard)."""
    co = [v.co for v in o.data.vertices]
    if max(abs(max(c[i] for c in co) + min(c[i] for c in co)) for i in range(3)) < .002: return
    assert "Rim" in o.name or "Hub" in o.name, f"{o.name} is not centered on the axle"
    n = [c.vector.copy() for c in o.data.corner_normals]; b = bmesh.new(); b.from_mesh(o.data); V.centre_on_axle(b); b.to_mesh(o.data); b.free()
    n += [(1, 0, 0)] * (len(o.data.loops) - len(n)); o.data.normals_split_custom_set(n)


def measure(obs):
    """Chassis numbers in studs (front is -Z in Roblox, +y here)."""
    at = {o.name: [v.co for v in o.data.vertices] for o in obs}; car = {k: v for k, v in at.items() if not k.startswith(("Wheel", "Decal"))}
    ys = [c.y for v in car.values() for c in v]; bar = [c.y for c in car["BarGlass"]]; w = [c for c in at["Wheel"]]
    front = [c.z for c in car["Livery_stripe"] if c.y > min(bar)]
    return {
        "name": V.NAME, "length": R3(max(ys) - min(ys)), "width": R3(2 * max(abs(c.x) for p in ("Paint", "Livery_stripe", "Plate") for c in car[p])),
        "height": R3(max(c.z for k, v in car.items() if k != "BarGlass" for c in v if not min(bar) < c.y < max(bar))),
        "frontAxleZ": R3(-G.WB / 2 * S), "rearAxleZ": R3(G.WB / 2 * S), "trackHalf": R3(TRACK_F * S),
        "wheelRadius": R3(max(c.z for c in w)), "wheelWidth": R3(max(c.x for c in w) - min(c.x for c in w)), "frontZ": R3(-max(ys)), "rearZ": R3(-min(ys)),
        "seatRowsZ": [R3((G.WB / 2 - x) * S) for x in SEATS], "dualRear": False, "roofY": R3(max(front)), "lightbarZ": R3(-(min(bar) + max(bar)) / 2), "liveries": ["stripe"],
    }


def preview(col, root, meta):
    show = bpy.data.collections.new(V.ID + "_preview"); bpy.context.scene.collection.children.link(show)
    for names, z, x in ((WHEELS, meta["frontAxleZ"], TRACK_F * S), (REAR, meta["rearAxleZ"], TRACK_R * S)):
        for name in names:
            src = bpy.data.objects[name]; src.hide_render = True
            for s in (1, -1): o = bpy.data.objects.new("WheelPreview", src.data); o.location = (s * x, -z, meta["wheelRadius"]); o.rotation_euler = (0, 0, 0 if s > 0 else math.pi); show.objects.link(o)
    v = SimpleNamespace(L=meta["length"] / S, H=meta["height"] / S, root=root, collection=col, preview=show); path = os.path.join(V.OUT, "previews", V.ID)
    ocv.render_preview(v, path + ".png"); ocv.render_preview(v, path + "_rear.png", size=600, direction=(-1.1, -1.2, .5))


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True); random.seed(7); G.build_all(); obs = [G.finish(n) for n in sorted(G.PARTS)]
    got = {o.name for o in obs}; assert got == REQUIRED, f"parts missing {REQUIRED - got}, unexpected {got - REQUIRED}"
    col = bpy.data.collections.new(V.ID); bpy.context.scene.collection.children.link(col); root = bpy.data.objects.new(V.ID, None); col.objects.link(root)
    for o in obs: o.data.transform(V.WHEEL_TO_STUDS if o.name.startswith("Wheel") else TO_STUDS); o.data.update()
    for o in obs:
        if o.name.startswith("Wheel"): square_up(o)
    meta = measure(obs)
    for name, y in (("MarkFront", -meta["frontZ"]), ("MarkRear", -meta["rearZ"])):
        b = bmesh.new(); bmesh.ops.create_cube(b, size=.1, matrix=Matrix.Translation((0, y, .05))); me = bpy.data.meshes.new(name); b.to_mesh(me); b.free(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); obs.append(o)
    tris = {}
    for o in obs:
        me = o.data; me.materials.clear(); me.materials.append(V.look(o.name)); o.parent = root; col.objects.link(o); bpy.context.scene.collection.objects.unlink(o); o.hide_render = o.name.startswith(("Mark", "Decal"))
        while me.uv_layers and o.name not in ("Grille", "Plate"): me.uv_layers.remove(me.uv_layers[0])      # Plate keeps its box mapping, 1 unit = 1 m
        tris[o.name] = sum(len(p.vertices) - 2 for p in me.polygons); assert 0 < tris[o.name] < V.MAX_TRIS, f"{o.name}: {tris[o.name]} tris"
    for name, alpha in (("LampGlass", .25), ("BarGlass", .22), ("Glass", .70)): next(k for k in bpy.data.objects[name].data.materials[0].node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = alpha
    meta["tris"] = sum(tris.values()); fbx = os.path.join(V.OUT, "fbx", V.ID + ".fbx"); ocv.export_fbx(SimpleNamespace(root=root), fbx)
    bpy.ops.export_scene.gltf(filepath=fbx[:-4] + ".glb", export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False)
    with open(os.path.join(V.OUT, "meta", V.ID + ".json"), "w") as f: json.dump(meta, f, indent=1)
    V.write_luau(meta)
    if "--no-render" not in sys.argv: preview(col, root, meta)
    srgb = lambda c: round(255 * (12.92 * c if c <= .0031308 else 1.055 * c ** (1 / 2.4) - .055))
    placed = meta["tris"] + sum(tris[w] for w in WHEELS + REAR); y, x, z, w, h = PLATE
    print(f"[{V.ID}] ok: {meta['tris']} tris in {len(tris)} parts, {placed} with all wheels on"); print(json.dumps(tris)); print(json.dumps(meta))
    print("fixed", {k[6:]: tuple(srgb(c) for c in v[0]) for k, v in G.FIXED.items()})
    print("style", {"rearTrack": R3(TRACK_R * S), "plateY": R3(z * S), "plateSize": (R3(w * S), R3(h * S)), "plateZ": R3((G.WB / 2 - x) * S), "seat cushion top m": 1.42})


if __name__ == "__main__":
    main()
