"""Greenville Police officer: clothing templates, gear meshes and pictures.

  blender -b --factory-startup --python gpd_officer.py -- cloth          shirt.png and pants.png
  blender -b --factory-startup --python gpd_officer.py -- gear           atlases, gpd_gear.glb, manifest.json
  blender -b --factory-startup --python gpd_officer.py -- render [names] pictures in docs/previews/uniforms
  blender -b --factory-startup --python gpd_officer.py -- count          triangle counts only

Another agency is another config like GPD below. The carrier, belt and gear code never mentions GPD.
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.stdout.reconfigure(line_buffering=True)
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import uni_lib as U  # noqa: E402

GPD = dict(
    id="gpd",
    shirt=dict(contrast=2.8, color="#0C1425", thread="#141D34"),
    pants=dict(color="#000000", lift=(27, 27, 29), contrast=5.5, folds=1.5),
    carrier=dict(cordura="#0F1012", webbing="#151618", thread="#2A2B2F", panel="#0B0B0D", letters="#E6B04C", text="POLICE", front=(0.75, 0.185), back=(1.07, 0.335)),
    belt=dict(belt="#111113", leather="#101012", polymer="#101113", gun="#1C1D21", boot="#0F0F11", sole="#0D0D0E", lace="#3A3A3F"),
    emblem=dict(patch="bridge_shield", badge="bridge_shield", letters="GPD", field="#0E1E40", thread="#DDAE4E", metal="#E9C069", metal_dark="#7A5818", plate="#E6BC62"),
    name_example="CARTER",  # render only, the mesh stays blank
)

AGENCIES = dict(gpd=GPD)  # add the next agency here and pick it with UNI_AGENCY=ocso

ARGS = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else ["count"]
C = AGENCIES[os.environ.get("UNI_AGENCY", "gpd")]
OUT = os.path.join(U.APP, "assets", "uniforms", C["id"])
PREV = os.path.join(U.APP, "docs", "previews", "uniforms")
GLB = os.path.join(OUT, C["id"] + "_gear.glb")


def clean():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)


def to_roblox(v):
    """Blender studs to Roblox studs: x stays, up is y, forward is -z."""
    return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]


def gear(count_only=False):
    import gear_parts as G
    import studio as S

    clean()
    groups = G.build_all(C)
    if count_only:
        total = 0
        for g in groups:
            for p in g.pieces:
                U.finish_low(p["low"], p["sharp"])
                n = U.tris(p["low"].data)
                total += n * (2 if g.name == "limbs" else 1)
                print("TRI %-8s %-18s %5d  high %7d  open %d" % (g.name, p["name"], n, sum(U.tris(h.data) for h in p["high"]), U.open_edges(p["low"].data)))
        print("TRI total", total)
        for n in ("holster", "pistol", "taser_holster"):
            o = next(p["low"] for p in groups[1].pieces if p["name"] == n)
            print("TRI %s reaches x = %.3f, the arm starts at 1.0" % (n, max(abs(v.co.x) for v in o.data.vertices)))
        return
    print("device", U.cycles())
    if bpy.context.scene.world is None:
        bpy.context.scene.world = bpy.data.worlds.new("w")
    body = S.mannequin(hair=False)
    occ = [o for v in body.values() for o in v]
    os.makedirs(OUT, exist_ok=True)
    nodes, bases = {}, {}
    for g in groups:
        t = time.time()
        others = [p["low"] for h in groups if h is not g for p in h.pieces]
        bases[g.name] = U.bake_group(g, occ + (others if g.name != "limbs" else []), OUT)
        print("baked", g.name, round(time.time() - t, 1), "s")
    for g in groups:
        mt = U.game_material(C["id"] + "_" + g.name, bases[g.name])
        by = {}
        for p in g.pieces:
            by.setdefault(p["node"], []).append(p["low"])
        for node, obs in by.items():
            for o in obs:
                o.data.materials.clear()
                o.data.materials.append(mt)
                o.data.polygons.foreach_set("material_index", [0] * len(o.data.polygons))
            nodes[node] = U.join(obs, node)
    # left side: the arm turns half way round, the boot and pocket mirror
    la = U.dup(nodes["RightUpperArm"])
    la.name = "LeftUpperArm"
    la.data.transform(Matrix.Rotation(3.141592653589793, 4, "Z"))
    nodes["LeftUpperArm"] = la
    for part in ("UpperLeg", "Foot"):
        lf = U.dup(nodes["Right" + part])
        lf.name = "Left" + part
        mirror(lf)
        nodes["Left" + part] = lf
    manifest = dict(
        agency=C["id"],
        units="studs, Roblox axes (+Y up, facing -Z, right is +X)",
        rig="standard R15 block body, sizes from Studio's characterR15.rbxm",
        textures={g.name: {k: "%s_%s.png" % (g.name, k) for k in ("color", "normal", "roughness", "metalness")} for g in groups},
        note="offset is the mesh bounding box center measured from the body part center. Weld the MeshPart there.",
        nodes={},
    )
    total = 0
    for name, o in nodes.items():
        c = Vector(U.RIG[name]["center"])
        o.data.transform(Matrix.Translation(-c))
        o.matrix_world = Matrix.Translation(c)
        co = [v.co for v in o.data.vertices]
        lo = Vector([min(v[i] for v in co) for i in range(3)])
        hi = Vector([max(v[i] for v in co) for i in range(3)])
        sz = hi - lo
        n = U.tris(o.data)
        total += n
        atlas = o.data.materials[0].name.split("_", 1)[1]
        manifest["nodes"][name] = dict(bodyPart=name, offset=to_roblox((lo + hi) / 2), size=[round(sz[0], 4), round(sz[2], 4), round(sz[1], 4)], triangles=n, textures=atlas, openEdges=U.open_edges(o.data))
    manifest["triangles"] = total
    m = C["id"]
    np_c = Vector((0.435, 0.635, 3.585)) - Vector(U.RIG["UpperTorso"]["center"])
    manifest["nameplate"] = dict(bodyPart="UpperTorso", offset=to_roblox(np_c), size=[0.49, 0.12], faces="front", note="blank, the game writes the name here")
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
    U.select(list(nodes.values()), nodes["UpperTorso"])
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_tangents=True, export_animations=False, export_image_format="AUTO")
    for k, v in manifest["nodes"].items():
        print("NODE", k, v["triangles"], "open", v["openEdges"], "offset", v["offset"], "size", v["size"])
    print("NODE total", total, "glb", os.path.getsize(GLB))


def mirror(o):
    """Mirror across x = 0 and keep the faces and custom normals pointing out."""
    me = o.data
    n = [tuple(c.vector) for c in me.corner_normals]
    starts = [(p.loop_start, p.loop_total) for p in me.polygons]
    me.transform(Matrix.Diagonal((-1, 1, 1, 1)))
    me.flip_normals()
    new = [None] * len(n)
    for s, k in starts:  # flip_normals keeps the first corner and reverses the rest
        old = [s] + list(range(s + k - 1, s, -1))
        for i, j in enumerate(old):
            x, y, z = n[j]
            new[s + i] = (-x, y, z)
    me.normals_split_custom_set(new)


SHOTS = {
    # name: yaw, (w, h), target, height in studs, samples
    "front34": (38, (1100, 1400), (0, 0, 2.62), 6.1),
    "back34": (218, (1100, 1400), (0, 0, 2.62), 6.1),
    "front": (0, (1100, 1400), (0, 0, 2.62), 6.1),
    "back": (180, (1100, 1400), (0, 0, 2.62), 6.1),
    "right": (90, (1100, 1400), (0, 0, 2.62), 6.1),
    "left": (270, (1100, 1400), (0, 0, 2.62), 6.1),
    "chest": (22, (1400, 1200), (0, 0.5, 3.3), 2.0),
    "belt": (20, (1400, 1000), (0.1, 0.5, 2.25), 1.75),
    "belt_back": (200, (1400, 1000), (0, -0.5, 2.5), 2.1),
    "holster": (28, (1200, 1200), (0.75, 0.1, 2.05), 2.1),
    "taser": (-28, (1200, 1200), (-0.75, 0.1, 2.05), 2.1),
    "gun_side": (70, (1200, 1200), (1.1, 0, 2.0), 2.3),
    "holster_side": (82, (1200, 1200), (1.2, 0.0, 2.05), 1.25),
    "taser_side": (-70, (1200, 1200), (-1.1, 0, 2.0), 2.3),
    "patch": (80, (1100, 1100), (1.9, 0, 3.4), 1.35),
    "boots": (35, (1400, 1000), (0.1, 0.4, 0.35), 2.0),
    "game720": (30, (1280, 720), (0, 0, 2.9), 13.0),
    "walk": (48, (1100, 1400), (0, 0, 2.62), 6.1),
}


def render(names, samples=160, body_only=False):
    import studio as S

    clean()
    print("device", U.cycles())
    shirt, pants = os.path.join(OUT, "shirt.png"), os.path.join(OUT, "pants.png")
    ok = os.path.exists(shirt)
    names = names or list(SHOTS)

    def setup(**kw):
        clean()
        body = S.mannequin(shirt if ok else None, pants if ok else None)
        g = {}
        if not body_only:
            bpy.ops.import_scene.gltf(filepath=GLB)
            g = {o.name.split(".")[0]: o for o in bpy.context.selected_objects if o.type == "MESH"}
            for o in g.values():  # flatten the importer's axis parent
                mw = o.matrix_world.copy()
                o.parent = None
                o.matrix_world = mw
            for m in {m for o in g.values() for m in o.data.materials}:
                U.cull(m)
            t = U.text(U.frame((0, 0, 0), 0), C["name_example"], -0.435, 3.584, 0.385, 0.098, 0.6, 0.6345, S.simple_mat("name", (0.01, 0.009, 0.008), 0.5), space=1.1)
            body["torso"].append(t)
        _, ground = S.pose(body, g, **kw)
        S.studio(ground)

    posed = None
    for n in names:
        kw = dict(swing=32, leg_swing=28, arm_out=2, leg_out=1) if n == "walk" else dict(arm_out=40) if n.endswith("_side") else {}
        if posed != kw:
            setup(**kw)
            posed = kw
        yaw, res, tgt, h = SHOTS[n]
        t = time.time()
        close = h < 3
        S.shot(os.path.join(PREV if not os.environ.get("UNI_OUT") else os.environ["UNI_OUT"], "%s_%s.jpg" % (C["id"], n)), yaw, res, tgt, dist=8 if close else (26 if n == "game720" else 17), cam_z=tgt[2] + (0.9 if close else 0.5 if n != "game720" else 3.5), height=h, samples=samples)
        print("shot", n, round(time.time() - t, 1), "s")


if __name__ == "__main__":
    cmd = ARGS[0]
    if cmd == "cloth":
        import cloth

        clean()
        cloth.make(C, OUT)
    elif cmd == "gear":
        gear()
    elif cmd == "render":
        render(ARGS[1:], int(os.environ.get("UNI_SAMPLES", 160)), bool(os.environ.get("UNI_BODY")))
    else:
        gear(True)
    print("UNI DONE", cmd)
