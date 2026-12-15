"""Export the Forge Medix Type III for Roblox: one mesh per color and light role, named the way the game reads them.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b --factory-startup \
      --python tools/blender/export_medix.py [-- --no-render]

Builds the ambulance from forge_medix.py, where every mesh already carries its game name. Markers, the Luau line and the
FBX settings come from export_vanguard.py and ocv.py. Stored surface normals are carried over.
The rear duals go out as WheelRear, WheelRimRear and WheelHubRear: one finished pair, centered on the middle of the pair,
outer face toward +x (right side). Chassis numbers are measured here because the mirrors and lamps would skew the shared ones.
Writes assets/vehicles/fbx/forge_medix.fbx and .glb, meta, previews, and its line in src/shared/VehicleModels.luau.
"""
import bmesh, bpy, json, os, re, sys
import numpy as np
from types import SimpleNamespace
from mathutils import Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forge_medix as D  # noqa: E402
import export_vanguard as V  # noqa: E402
import ocv  # noqa: E402

S = ocv.S
SEATS = (3.03, 1.90)                                                  # front seats, attendant's seat in the box
V.ID, V.NAME, V.WB, V.TRACK = "forge_medix", "Forge Medix Type III", D.WB, 2 * D.FY0
TO_STUDS = Matrix.Scale(S, 4) @ Matrix(((0, -1, 0, 0), (1, 0, 0, -D.WB / 2), (0, 0, 1, 0), (0, 0, 0, 1)))
RENAME = {"WheelRearRim": "WheelRimRear", "WheelRearHub": "WheelHubRear"}
SEE_THROUGH = {"LampGlass": .25, "Glass": .70}


def collect():
    """{game part: bmesh in studs}, each corner keeping its normal in the layer n0."""
    parts, source = {}, 0
    for n in sorted(D.PARTS):
        o = D.finish(n); me = o.data; to = V.WHEEL_TO_STUDS if n.startswith("Wheel") else TO_STUDS
        nrm = np.array([c.vector[:] for c in me.corner_normals]) @ np.array(to.to_3x3().normalized()).T; source += sum(len(p.vertices) - 2 for p in me.polygons)
        if "custom_normal" in me.attributes: me.attributes.remove(me.attributes["custom_normal"])
        while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
        me.attributes.new("n0", "FLOAT_VECTOR", "CORNER").data.foreach_set("vector", nrm.astype(np.float32).ravel()); me.transform(to); me.materials.clear()
        b = parts[RENAME.get(n, n)] = bmesh.new(); b.from_mesh(me); bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
    return parts, source


def measure(parts):
    """Chassis numbers in studs (front is -Z in Roblox, +y here)."""
    P = {n: np.array([v.co[:] for v in b.verts]) for n, b in parts.items()}; body = np.concatenate([p for n, p in P.items() if not n.startswith(("Wheel", "Decal"))]); r = lambda x: round(float(x), 3)
    front, rear, w = body[:, 1].max(), body[:, 1].min(), P["Wheel"]; bar = np.concatenate([p for n, p in P.items() if "_Bar" in n]); ax = D.WB / 2 * S; sk = np.concatenate([P["Paint"], P["Livery_stripe"]]); cab = sk[sk[:, 1] > (D.CABX + .1 - D.WB / 2) * S]      # cab sheet is all livery now
    return {"name": V.NAME, "length": r(front - rear), "width": r(2 * np.abs(P["Plate"][:, 0]).max()), "height": r(body[:, 2].max()), "frontAxleZ": r(-ax), "rearAxleZ": r(ax), "trackHalf": r(D.FY0 * S),
            "wheelRadius": r(w[:, 2].max()), "wheelWidth": r(np.ptp(w[:, 0])), "frontZ": r(-front), "rearZ": r(-rear), "seatRowsZ": [r((D.WB / 2 - x) * S) for x in SEATS], "dualRear": False,
            "roofY": r(cab[:, 2].max()), "lightbarZ": r(-(bar[:, 1].min() + bar[:, 1].max()) / 2), "liveries": ["stripe"]}


def preview(out, root, meta):
    show = bpy.data.collections.new(V.ID + "_preview"); bpy.context.scene.collection.children.link(show)
    for name in ("Wheel", "WheelRim", "WheelHub", "WheelRear", "WheelRimRear", "WheelHubRear"):
        src = bpy.data.objects[name]; src.hide_render = True; back = name.endswith("Rear")
        for s in (1, -1):
            o = bpy.data.objects.new("WheelPreview", src.data); o.location = (s * (D.RY0 if back else D.FY0) * S, -meta["rearAxleZ" if back else "frontAxleZ"], D.HUB * S); o.rotation_euler = (0, 0, 0 if s > 0 else D.pi); show.objects.link(o)
    v = SimpleNamespace(L=meta["length"] / S, H=meta["height"] / S, root=root, collection=out, preview=show); png = os.path.join(V.OUT, "previews", V.ID)
    ocv.render_preview(v, png + ".png"); ocv.render_preview(v, png + "_rear.png", size=600, direction=(-1.1, -1.2, .5))


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True); D.build_all(); parts, source = collect()
    got = sum(len(f.verts) - 2 for b in parts.values() for f in b.faces); assert got == source, f"triangles lost or doubled: {source} in, {got} out"
    for n, b in parts.items():                                        # the game places wheels by their box centre
        if n.startswith("Wheel"): c = [max(v.co[i] for v in b.verts) + min(v.co[i] for v in b.verts) for i in range(3)]; assert max(map(abs, c)) < .02, f"{n} off centre by {c}"
    V.REQUIRED = [*sorted(parts), "MarkFront", "MarkRear"]
    for n in parts:  # preview looks from the build script's own table
        k = next((k for k in (n, n.replace("Rear", ""), n.split("_")[0]) if k in D.LOOK or k in D.FIXED), None)
        if k: q = D.LOOK.get(k) or (*D.FIXED[k], 1, 0); V.LOOK[n] = (q[0], q[1], q[2], q[4])
    meta = measure(parts); out, root, tris = V.build(parts, meta)
    for o in root.children:                                           # put the stored normals back as real split normals
        me = o.data; a = me.attributes.get("n0")
        if a is None: continue
        n = np.empty(len(me.loops) * 3, np.float32); a.data.foreach_get("vector", n); n = n.reshape(-1, 3); me.attributes.remove(a); f = np.repeat(np.array([p.normal[:] for p in me.polygons]), [p.loop_total for p in me.polygons], axis=0)
        n = np.where((np.linalg.norm(n, axis=1) < .5)[:, None], f, n); me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set(n.tolist())
    for name, alpha in SEE_THROUGH.items(): next(k for k in bpy.data.objects[name].data.materials[0].node_tree.nodes if k.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = alpha
    meta["tris"] = sum(tris.values()); meta["rearPairX"] = round(D.RY0 * S, 3); fbx = os.path.join(V.OUT, "fbx", V.ID + ".fbx"); ocv.export_fbx(SimpleNamespace(root=root), fbx)
    bpy.ops.export_scene.gltf(filepath=fbx[:-4] + ".glb", export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_animations=False)
    with open(os.path.join(V.OUT, "meta", V.ID + ".json"), "w") as f: json.dump(meta, f, indent=1)
    V.write_luau(meta)
    if "--no-render" not in sys.argv: preview(out, root, meta)
    print(f"[{V.ID}] ok: {meta['tris']} tris in {len(tris)} parts"); print(json.dumps(tris)); print(json.dumps(meta))


if __name__ == "__main__":
    main()
