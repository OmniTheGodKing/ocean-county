"""Builds the Greenville blocks from the kit: OSM footprint -> module grid -> Buildify -> facade pass -> mesh chunks.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b tools/blender/map/greenville.blend \
      --python tools/blender/map/assemble.py

Buildify (its 'building' node group, unchanged) places one module per bay and floor, plus corners and roof edges.
It picks modules at random and can't tell a street from an alley, so dress() then picks the right piece for each spot
and drops whatever a neighbour hides. Writes assets/map/blocks/{kit,<block>}.json and <block>.glb.
Blender is in studs: x east, y north (Roblox z = -y), z up.
Everything is laid out on the 12-stud module, then each building is scaled and moved on the way out (cells.json, written by
tools/map/build_downtown.js). At 4/3 a module and a floor are 16 studs in the game.
"""
import importlib, json, math, os, sys
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, HERE)
import kit  # noqa: E402
import block_main_cedar as MC  # noqa: E402
import blocks_downtown  # noqa: E402

W = H = 12
STUD = .34                                   # metres
MAX_CHUNK = 19500
OUT = os.path.join(ROOT, "assets", "map", "blocks")
SIDES = {"S": 0, "E": 1, "N": 2, "W": 3}     # quarter turns from a wall facing south (-y)
OUTWARD = [(0, -1), (1, 0), (0, 1), (-1, 0)]
EPS = .05
BASE_Y = MC.BASE_Y
BLOCKS = [dict(name=MC.NAME, file=MC.FILE, replaces=MC.REPLACES, lots=MC.LOTS)] + blocks_downtown.BLOCKS
with open(os.path.join(HERE, "cells.json"), encoding="utf8") as _f:
    CELLS = json.load(_f)
SCALE = CELLS["scale"]
taken = set()                                # real footprints already used


def osm_size(centre):
    """Real width and depth in metres of the footprint at this spot, measured along its own longest edge."""
    o = next(x for x in bpy.data.objects if x.name.endswith(".osm_buildings"))
    f = min(o.data.polygons, key=lambda p: (p.center.xy - Vector(centre)).length)
    assert (f.center.xy - Vector(centre)).length < 12, f"no footprint near {centre}"
    P = [o.data.vertices[i].co.xy for i in f.vertices]
    e = max((P[i] - P[i - 1] for i in range(len(P))), key=lambda v: v.length).normalized()
    n = Vector((-e.y, e.x))
    span = lambda d: max(p.dot(d) for p in P) - min(p.dot(d) for p in P)
    # the street runs north-south on every footprint we use, so width is the extent closer to y
    a, b = span(e), span(n)
    return (a, b) if abs(e.y) > abs(e.x) else (b, a)


def osm_match(l):
    """Find an unused real building with this lot's street frontage and at least its depth. Returns (frontage, depth) in metres."""
    front, deep = (l["nx"], l["ny"]) if l["street"][0] in "NS" else (l["ny"], l["nx"])
    o = next(x for x in bpy.data.objects if x.name.endswith(".osm_buildings"))
    best = None
    for p in o.data.polygons:
        if p.index in taken or p.area < 80:
            continue
        a, b = osm_size(p.center.xy)
        for f, d in ((a, b), (b, a)):
            if round(f / STUD / W) == front and d / STUD / W > deep - .5:
                cost = d / STUD / W - deep + 4 * (1 - p.area / (a * b))      # closest depth, then the squarest outline
                if best is None or cost < best[0]:
                    best = (cost, p.index, (f, d))
    assert best, f'{l["name"]}: no real building {front} modules wide and {deep} deep'
    taken.add(best[1])
    return best[2]


def footprint(l):
    if not l.get("osm"):
        x0, z0 = l["at"]
        l = dict(l, nx=l.get("nx", l.get("depth")), ny=l.get("ny", l.get("street_len")))
        return dict(l, x0=x0, x1=x0 + l["nx"] * W, y1=-z0, y0=-z0 - l["ny"] * W, top=l["floors"] * H, real=osm_match(l))
    width, depth = osm_size(l["osm"])
    o = next(x for x in bpy.data.objects if x.name.endswith(".osm_buildings"))
    taken.add(min(o.data.polygons, key=lambda p: (p.center.xy - Vector(l["osm"])).length).index)
    if l["name"] not in ("Offices",):        # Offices is turned and trimmed both ways to fit the Cedar St side
        real = round(width / STUD / W)
        assert real == l["street_len"], f'{l["name"]}: real width {width:.1f} m is {real} modules, layout says {l["street_len"]}'
    assert depth / STUD / W > l["depth"] - .5, f'{l["name"]}: deeper than the real building'
    x0, z0 = l["at"]
    sx, sz = (l["depth"], l["street_len"])   # all fronts run north-south in plan
    return dict(l, x0=x0, x1=x0 + sx * W, y1=-z0, y0=-z0 - sz * W, nx=sx, ny=sz, top=l["floors"] * H, real=(width, depth))


def inside(b, x, y):
    return b["x0"] + EPS < x < b["x1"] - EPS and b["y0"] + EPS < y < b["y1"] - EPS


def buildify(b, scene):
    """Run Buildify on one footprint and return its placements: (kind, x, y, floor, quarter turns)."""
    me = bpy.data.meshes.new("FP_" + b["name"])
    me.from_pydata([(0, 0, 0), (b["nx"] * W, 0, 0), (b["nx"] * W, b["ny"] * W, 0), (0, b["ny"] * W, 0)], [], [(0, 1, 2, 3)])
    o = bpy.data.objects.new("FP_" + b["name"], me)
    o.location = (b["x0"], b["y0"], 0)
    bpy.data.collections["Footprints"].objects.link(o)
    g = bpy.data.node_groups["building"]
    m = o.modifiers.new("Buildify", "NODES")
    m.node_group = g
    for s in g.interface.items_tree:
        if s.item_type == "SOCKET" and s.in_out == "INPUT":
            v = {"Module width": float(W), "Module height": float(H), "Min number of floors": b["floors"] + 1, "Max number of floors": b["floors"] + 1}.get(s.name)  # it counts the roof edge as a floor
            if v is None and "Randomize" in s.name:
                v = True                      # off means "read floors from a Blosm attribute", and our snapped footprints have none
            if v is not None:
                set_input(m, s.identifier, v)
    o.update_tag()
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    out = []
    for i in dg.object_instances:
        if i.is_instance and i.parent and i.parent.original == o:
            M = i.matrix_world
            s = M.to_scale()
            assert max(abs(k - 1) for k in s) < 1e-3, f'{b["name"]}: Buildify stretched {i.object.name} to {s}'
            out.append((i.object.name, M.translation.x, M.translation.y, round(M.translation.z / H), round(M.to_euler().z / (math.pi / 2)) % 4))
    o.hide_render = True
    o.hide_set(True)                          # hidden objects give no instances, so only after reading them
    return out


def place(b):
    """Layout -> world for this building: the scale plus the shift of its block. Returns f(x, y, z) in Blender axes."""
    cx, cz = (b["x0"] + b["x1"]) / 2, -(b["y0"] + b["y1"]) / 2
    c = min(CELLS["cells"], key=lambda q: (q["x"] - cx) ** 2 + (q["z"] - cz) ** 2)["c"]
    return lambda x, y, z=0: (x * SCALE + c[0], y * SCALE - c[1], BASE_Y + z * SCALE)


def set_input(m, ident, v):
    try:
        m[ident] = v
    except Exception:
        getattr(m.properties.inputs, ident).value = v


def front_centre(b, out=0):
    """Middle of the front wall, pushed out from it."""
    r = SIDES[b["street"][0]]
    ox, oy = OUTWARD[r]
    cx, cy = (b["x0"] + b["x1"]) / 2, (b["y0"] + b["y1"]) / 2
    return {1: b["x1"], 3: b["x0"]}.get(r, cx) + ox * out, {0: b["y0"], 2: b["y1"]}.get(r, cy) + oy * out


def dress(b, spots, every):
    """Pick the final piece for each spot Buildify placed."""
    street = [SIDES[c] for c in b["street"]]
    others = [o for o in every if o is not b]
    touching = lambda x, y: next((o for o in others if inside(o, x, y)), None)
    P = []
    ground = b.get("ground", "shop")
    back = "window_bay" if b["window"] in ("window_pair", "civic_window") else b["window"]
    walls = [s for s in spots if s[0] in ("storefront_bay", "window_bay", "parapet_cornice")]
    corners = [s for s in spots if s[0] not in ("storefront_bay", "window_bay", "parapet_cornice")]
    per = 2 * (b["nx"] + b["ny"])
    assert len(walls) == per * (b["floors"] + 1), f'{b["name"]}: {len(walls)} wall spots, expected {per * (b["floors"] + 1)}'
    assert len(corners) == 4 * (b["floors"] + 1), f'{b["name"]}: {len(corners)} corner spots'
    party = {r for _, x, y, _, r in walls if touching(x + OUTWARD[r][0], y + OUTWARD[r][1])}
    for kind, x, y, f, r in walls:
        ox, oy = OUTWARD[r]
        near = touching(x + ox, y + oy)
        n = b["nx"] if r in (0, 2) else b["ny"]
        i = int({0: x - b["x0"], 1: y - b["y0"], 2: b["x1"] - x, 3: b["y1"] - y}[r] // W)   # left to right from outside
        if near and near["top"] > f * H + EPS:
            continue                          # a neighbour hides it
        if f == b["floors"]:
            p = "parapet_cornice" if r in street else "parapet_plain"
        elif r in party:
            p = "wall_blank"
        elif ground == "deck":
            p = "deck_entry" if f == 0 and r == street[0] and i in b["door"] else "deck_bay"
        elif f == 0 and r in street and ground != "shop":
            p = b["window"]
            if r == street[0] and i in b["door"]:
                p = "entry_bay" if ground == "home" else "door_bay"
            elif r == street[0] and i in b.get("bays", ()):
                p = "fire_door"
        elif f == 0 and r == street[0]:
            p = "door_bay" if i in b["door"] else "storefront_bay"
        elif f == 0 and r in street:          # side street: shop glass by the front corner, then plain windows
            by_corner = i == (0 if (r - 1) % 4 == street[0] else n - 1)
            p = "storefront_bay" if by_corner or b["floors"] == 1 else b["window"]
        elif f == 0:
            p = "service_door" if i == n // 2 else "wall_panel"
        elif r in street:
            p = b["window"]
        else:
            p = back
        P.append((p, x, y, f * H, r))
        if p == "storefront_bay" and b.get("awning"):
            P.append(("awning", x, y, 0, r))
    for _, x, y, f, _ in corners:
        # r = the wall that starts at this corner, q = the one that ends here (walking with the outside on the right)
        r = {(0, 0): 0, (1, 0): 1, (1, 1): 2, (0, 1): 3}[(int(x > (b["x0"] + b["x1"]) / 2), int(y > (b["y0"] + b["y1"]) / 2))]
        q = (r - 1) % 4
        along = lambda s: (-OUTWARD[s][1], OUTWARD[s][0])
        a = (x + along(r)[0] + OUTWARD[r][0], y + along(r)[1] + OUTWARD[r][1])
        c = (x - along(q)[0] + OUTWARD[q][0], y - along(q)[1] + OUTWARD[q][1])
        roof = f == b["floors"]
        hid = [bool(t and t["top"] + (4 if roof else 0) > f * H + EPS) for t in (touching(*a), touching(*c))]
        if all(hid):
            continue
        low = f == 0 and (r in street or q in street)
        if roof:
            p, turn = ("parapet_left", r) if hid[1] else ("parapet_right", q) if hid[0] else ("parapet_corner", r)
        else:
            k = "ground" if low else "upper"
            p, turn = (f"pier_left_{k}", r) if hid[1] else (f"pier_right_{k}", q) if hid[0] else (f"corner_{k}", r)
        P.append((p, x, y, f * H, turn))
    for i in range(b["nx"]):
        for j in range(b["ny"]):
            P.append(("roof_tile", b["x0"] + (i + .5) * W, b["y0"] + (j + .5) * W, b["top"], 0))
    cx, cy = (b["x0"] + b["x1"]) / 2, (b["y0"] + b["y1"]) / 2
    if ground == "civic":
        P.append(("portico", *front_centre(b), 0, street[0]))
    P.append(("roof_unit", cx - b["nx"] * 2, cy + b["ny"] * 1.5, b["top"], 0))
    if b["floors"] > 2:
        P.append(("roof_hatch", cx + 4, cy - b["ny"] * 2, b["top"], 1))
    return P


def chunks(pieces, K):
    """{slot: [list of piece indices per chunk]}. BlockPreview.luau uses the same rule."""
    out, count = {}, {}
    for n, p in enumerate(pieces):
        tri = {}
        for f, s in zip(*K[p[0]][1:]):
            tri[s] = tri.get(s, 0) + len(f) - 2
        for s, t in tri.items():
            if s not in out or count[s] + t > MAX_CHUNK:
                out.setdefault(s, []).append([])
                count[s] = 0
            out[s][-1].append(n)
            count[s] += t
    return out


def material(b, slot):
    color, _, _ = b["palette"][slot]
    m = bpy.data.materials.new(f'{b["name"]}_{slot}')
    m.use_nodes = True
    lin = [((c / 255 + .055) / 1.055) ** 2.4 if c > 10 else c / 3294.6 for c in color]
    n = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    n.inputs["Base Color"].default_value = (*lin, 1)
    n.inputs["Roughness"].default_value = .2 if slot == "Glass" else .8
    m.diffuse_color = (*lin, 1)
    return m


def build_meshes(b, pieces, K, coll):
    """One mesh object per chunk, seams between modules welded."""
    import bmesh
    stats = []
    out = place(b)
    for slot, groups in chunks(pieces, K).items():
        mat = material(b, slot)
        for c, idx in enumerate(groups):
            bm = bmesh.new()
            for n in idx:
                name, x, y, z, r = pieces[n]
                V, F, S = K[name]
                M = Matrix.Translation(out(x, y, z)) @ Matrix.Rotation(r * math.pi / 2, 4, "Z") @ Matrix.Scale(SCALE, 4)
                new = {}
                for f, s in zip(F, S):
                    if s == slot:
                        for i in f:
                            if i not in new:
                                new[i] = bm.verts.new(M @ Vector(V[i]))
                        bm.faces.new([new[i] for i in f])
            bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.002)
            nm = f'{b["name"].replace(" ", "")}_{slot}' + (f"_{c + 1}" if c else "")
            me = bpy.data.meshes.new(nm)
            bm.to_mesh(me)
            t = sum(len(f.verts) - 2 for f in bm.faces)
            bm.free()
            me.materials.append(mat)
            coll.objects.link(bpy.data.objects.new(nm, me))
            assert t <= 20000, f"{nm}: {t} triangles"
            stats.append((nm, t))
    return stats


def fresh(name, scene):
    c = bpy.data.collections.get(name)
    if c:
        for o in list(c.objects):
            bpy.data.objects.remove(o)
    else:
        c = bpy.data.collections.new(name)
        scene.collection.children.link(c)
    return c


def signs(b):
    if not b["sign"]:
        return []
    r = SIDES[b["street"][0]]
    ox, oy = OUTWARD[r]
    # shops use the fascia, porticos the entablature, everything else the wall just above the ground floor
    out, z, h = {"shop": (.42, 10.7, 1.4), "civic": (8.55, 25.5, 2), "deck": (.42, 14, 2.4)}.get(b.get("ground", "shop"), (.15, 13.2, 1.6))
    x, y = front_centre(b, out)
    wide = (b["ny"] if r % 2 else b["nx"]) * W - 4
    x, y, z = place(b)(x, y, z)
    color = [58, 52, 44] if b.get("ground") == "civic" else [250, 246, 234]
    return [dict(text=b["sign"], pos=[round(x, 3), round(z, 3), round(-y, 3)], dir=[ox, -oy], size=[round(min(wide, len(b["sign"]) * h * 1.07 + 2) * SCALE, 2), round(h * SCALE, 2)], color=color)]


def collision(b):
    """Simple boxes in studs: x, y, z centre, then size."""
    out = place(b)

    def add(x, y, z, sx, sy, sz):
        x, y, z = out(x, y, z)
        box.append([round(v, 3) for v in (x, z, -y, sx * SCALE, sz * SCALE, sy * SCALE)])
    box = []
    add((b["x0"] + b["x1"]) / 2, (b["y0"] + b["y1"]) / 2, (b["top"] + 2.8) / 2, b["x1"] - b["x0"], b["y1"] - b["y0"], b["top"] + 2.8)
    if b.get("ground") == "civic":           # portico floor and roof
        ew = SIDES[b["street"][0]] % 2
        for z, h in ((.6, 1.2), (25.5, 3)):
            x, y = front_centre(b, 4)
            add(x, y, z, 8 if ew else 48, 48 if ew else 8, h)
    return box


def run():
    scene = bpy.data.scenes.get("Greenville") or bpy.data.scenes.new("Greenville")
    bpy.context.window.scene = scene
    for n in ("Footprints", "Block", "Kit_Buildify"):
        fresh(n, scene)
    objs = kit.build_all()
    assert kit.check(), "kit check failed"
    K = {n: kit.evaluated(o) for n, o in objs.items()}
    # hand the kit to Buildify: one stand-in piece per role, no random props
    b = bpy.data.node_groups["building"]
    role = {}
    for key, piece in {"gw": "storefront_bay", "gp": "corner_ground", "mw": "window_bay", "mp": "corner_upper", "tw": "parapet_cornice", "tp": "parapet_corner", "none": None}.items():
        c = bpy.data.collections.get("BF_" + key) or bpy.data.collections.new("BF_" + key)
        for o in list(c.objects):
            c.objects.unlink(o)
        if piece:
            c.objects.link(objs[piece])
        role[key] = c
    for node, (w, p) in {"Group.001": ("gw", "gp"), "Group": ("mw", "mp"), "Group.002": ("tw", "tp")}.items():
        I = {s.name: s for s in b.nodes[node].inputs}
        I["Wall modules"].default_value, I["Pillar modules"].default_value = role[w], role[p]
        I["Offset from pillar"].default_value = 0
    for n in b.nodes:
        for s in n.inputs:
            if s.bl_idname.startswith("NodeSocketCollection") and (s.name == "Collection" or s.name.startswith("Details")):
                s.default_value = role["none"]
    every = [dict(footprint(l), block=n) for n, bl in enumerate(BLOCKS) for l in bl["lots"]]
    assert len({b["name"] for b in every}) == len(every), "two buildings share a name"
    for i, p in enumerate(every):
        for q in every[i + 1:]:
            assert p["x1"] <= q["x0"] or q["x1"] <= p["x0"] or p["y1"] <= q["y0"] or q["y1"] <= p["y0"], f'{p["name"]} overlaps {q["name"]}'
    os.makedirs(OUT, exist_ok=True)
    kit.export_json(os.path.join(OUT, "kit.json"))
    with open(os.path.join(OUT, "kit.json"), encoding="utf8") as f:
        kj = json.load(f)
    for p in kj["pieces"].values():
        p["v"] = [round(v * SCALE, 4) for v in p["v"]]
    with open(os.path.join(OUT, "kit.json"), "w", encoding="utf8") as f:
        json.dump(kj, f, separators=(",", ":"))
    grand, meshes, biggest = 0, 0, 0
    for n, bl in enumerate(BLOCKS):
        t, m, big = build_block(bl, [b for b in every if b["block"] == n], every, K, scene)
        grand, meshes, biggest = grand + t, meshes + m, max(biggest, big)
    print(f"DOWNTOWN {len(every)} buildings, {grand} tris, {meshes} meshes, biggest {biggest}")


def build_block(bl, lots, every, K, scene):
    data, total, biggest = {"name": bl["name"], "replaces": bl["replaces"], "buildings": []}, 0, 0
    coll = bpy.data.collections["Block"]
    before = set(coll.objects)
    for l in lots:
        pieces = dress(l, buildify(l, scene), every)
        st = build_meshes(l, pieces, K, coll)
        n = sum(t for _, t in st)
        total += n
        biggest = max(biggest, max(t for _, t in st))
        print(f'{l["name"]}: real {l["real"][0]:.0f}x{l["real"][1]:.0f} m -> {l["nx"]}x{l["ny"]} modules, {l["floors"]} floors, {len(pieces)} pieces, {n} tris, {len(st)} meshes')
        used = {s for p in pieces for s in K[p[0]][2]}
        ox, oy = l["x0"], l["y0"]
        wx, wy, _ = place(l)(ox, oy)
        data["buildings"].append(dict(
            name=l["name"], origin=[round(wx, 3), BASE_Y, round(-wy, 3)],
            palette={s: dict(color=list(v[0]), material=v[1], reflectance=v[2]) for s, v in l["palette"].items() if s in used},
            pieces=[[p, round((x - ox) * SCALE, 3), round((y - oy) * SCALE, 3), round(z * SCALE, 3), r] for p, x, y, z, r in pieces],
            collision=collision(l), signs=signs(l)))
    with open(os.path.join(OUT, bl["file"] + ".json"), "w", encoding="utf8") as f:
        json.dump(data, f, separators=(",", ":"))
    objs = [o for o in coll.objects if o not in before]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, bl["file"] + ".glb"), export_format="GLB", use_selection=True, use_active_scene=True, export_apply=True)
    print(f'BLOCK {bl["name"]}: {len(lots)} buildings, {total} tris, {len(objs)} meshes, biggest {biggest}')
    return total, len(objs), biggest


if __name__ == "__main__":
    run()
