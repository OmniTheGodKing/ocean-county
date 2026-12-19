"""Texture sets and UV helpers shared by the vehicle exports (Danton Striker first).

  plastic_maps()                 shared tiling fine-grain black plastic: Trim, push bar, interior
  rim_maps()                     painted steel wheel (greyscale, tintable) with a worn chrome patch in the corner for hub and lug nuts
  unwrap_mirrored(obj)           body UVs: unwrap one half at even density, give the other half the same islands
  box_uv(obj, tile)              plain box projection, for tiling textures
  disc_uv / chrome_uv(obj)       planar maps for the wheel
  grime(pos, ...)                road film and dust as a function of where a point is on the car (metres)
"""
import bmesh, bpy, math
import numpy as np
from mathutils import Vector
import vehicle_textures as T


# ---------------------------------------------------------------- UVs
def _loops(me):
    lv = np.zeros(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", lv); co = np.zeros(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", co); return lv, co.reshape(-1, 3)


def set_uv(me, uv):
    layer = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap"); layer.data.foreach_set("uv", np.asarray(uv, np.float32).ravel())


def box_uv(obj, tile_studs):
    me = obj.data; lv, co = _loops(me); P = co[lv]; uv = np.zeros((len(lv), 2), np.float32)
    nrm = np.zeros((len(me.polygons), 3), np.float32); me.polygons.foreach_get("normal", nrm.ravel())
    pl = np.concatenate([[p.index] * p.loop_total for p in me.polygons]); ax = np.abs(nrm[pl]).argmax(1)
    for a, (i, j) in enumerate(((1, 2), (0, 2), (0, 1))):
        m = ax == a; uv[m] = P[m][:, [i, j]] / tile_studs
    set_uv(me, uv)


def disc_uv(obj, S, rim_radius_m=.25):
    """Wheel face, planar along the axle (studs frame: axle = x). The face fills the image, radius rim_radius_m = half the width."""
    me = obj.data; lv, co = _loops(me); P = co[lv] / S; k = .5 / rim_radius_m; set_uv(me, np.stack([.5 + P[:, 1] * k, .5 + P[:, 2] * k], -1))


def chrome_uv(obj, S, base=(.06, .06), scale=.30):
    me = obj.data; lv, co = _loops(me); P = co[lv] / S; set_uv(me, np.stack([base[0] + P[:, 1] * scale, base[1] + P[:, 2] * scale], -1))


def unwrap_mirrored(obj, S, angle=62, margin=.004, belly=.35):
    """UVs for a mesh that is symmetric about x = 0 (studs frame): Smart UV Project on the x >= 0 half, then the other half takes the same texels.
    Islands that face down (the underside, nobody sees it) are shrunk by `belly` so the visible panels get the pixels."""
    me = obj.data; lv, co = _loops(me); key = lambda p: tuple(np.round(np.asarray(p, float), 3))
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    keep = [f for f in bm.faces if f.calc_center_median().x >= -1e-6]; drop = [f for f in bm.faces if f.calc_center_median().x < -1e-6]
    order = {f.index: n for n, f in enumerate(keep)}
    bmesh.ops.delete(bm, geom=drop, context="FACES"); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    tmp = bpy.data.meshes.new("half"); bm.to_mesh(tmp); bm.free(); ob = bpy.data.objects.new("half", tmp); bpy.context.scene.collection.objects.link(ob)
    for o in [x for x in bpy.context.view_layer.objects if x is not None]: o.select_set(False)
    bpy.context.view_layer.objects.active = ob; ob.select_set(True); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin, area_weight=.35, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale(); bpy.ops.object.mode_set(mode="OBJECT")
    uvh = np.array([d.uv[:] for d in tmp.uv_layers[0].data], np.float32); lvh, coh = _loops(tmp)
    cell = {}
    for p in tmp.polygons:                                   # islands = faces that share UV points
        for l in p.loop_indices: cell.setdefault(tuple(np.round(uvh[l], 5)), []).append(p.index)
    parent = list(range(len(tmp.polygons)))
    def find(a):
        while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
        return a
    for ps in cell.values():
        for q in ps[1:]: parent[find(q)] = find(ps[0])
    groups = {}
    for p in tmp.polygons: groups.setdefault(find(p.index), []).append(p)
    for g, ps in groups.items():                             # the underside is not seen: give those islands a fraction of the pixels
        area = sum(p.area for p in ps); nz = sum(p.normal.z * p.area for p in ps) / area
        if nz < -.45:
            ls = [l for p in ps for l in p.loop_indices]; c = uvh[ls].mean(0); uvh[ls] = c + (uvh[ls] - c) * belly
    tmp.uv_layers[0].data.foreach_set("uv", uvh.ravel())
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, rotate_method="ANY", scale=True, margin_method="ADD", margin=.003, shape_method="CONCAVE"); bpy.ops.object.mode_set(mode="OBJECT")
    uvh = np.array([d.uv[:] for d in tmp.uv_layers[0].data], np.float32)
    tri = sum(abs(np.cross(uvh[l[1]] - uvh[l[0]], uvh[l[2]] - uvh[l[0]])) / 2 for l in (list(t.loops) for t in (tmp.calc_loop_triangles() or tmp.loop_triangles)))
    print(f"[unwrap] {len(groups)} islands, {tri * 100:.0f}% of the UV square covered, uv range {uvh.min(0)} {uvh.max(0)}")
    halfuv = {}
    for p in tmp.polygons:
        c = np.mean([coh[v] for v in p.vertices], 0); halfuv[key(c)] = {key(coh[lvh[l]]): uvh[l] for l in p.loop_indices}
    out = np.zeros((len(me.loops), 2), np.float32); miss = 0
    for p in me.polygons:
        c = np.mean([co[v] for v in p.vertices], 0); mir = c[0] < -1e-6; ck = key(c * (np.array([-1, 1, 1]) if mir else 1)); d = halfuv.get(ck)
        if d is None:                                         # rounding: find the nearest half face
            miss += 1; ck = min(halfuv, key=lambda k: np.linalg.norm(np.array(k) - np.array(ck))); d = halfuv[ck]
        for l in p.loop_indices:
            q = co[lv[l]] * (np.array([-1, 1, 1]) if mir else 1); u = d.get(key(q))
            if u is None: u = d[min(d, key=lambda k: np.linalg.norm(np.array(k) - q))]
            out[l] = u
    set_uv(me, out); bpy.data.objects.remove(ob); bpy.data.meshes.remove(tmp)
    return miss


# ---------------------------------------------------------------- where the dirt is
def grime(pos_m, wheels, noise, front, rear):
    """0..1 road film for points (n,3) in metres (x right, y front, z up). wheels: [(x, y)] axle positions; noise: 0..1 field per point."""
    x, y, z = pos_m[..., 0], pos_m[..., 1], pos_m[..., 2]
    low = np.exp(-np.maximum(z - .14, 0) / .22) * (.55 + .45 * noise)                       # fine film along the sills and lower panels
    spray = np.zeros_like(z)
    for wx, wy in wheels:                                                                     # behind each wheel, thrown up the panel
        back = (wy - y) if wy > 0 else (wy - y)
        spray = np.maximum(spray, np.exp(-((back - .42) / .48) ** 2) * np.exp(-np.maximum(z - .25, 0) / .42) * (np.abs(x - wx) < .75))
    bumper = T.smooth(y, front - .9, front - .25) * np.exp(-np.maximum(z - .25, 0) / .26) + T.smooth(-y, -rear + .9, -rear + .25) * np.exp(-np.maximum(z - .30, 0) / .34)
    return np.clip(.78 * low + .55 * spray * (.6 + .4 * noise) + .6 * bumper * (.6 + .4 * noise), 0, 1)


# ---------------------------------------------------------------- tiling plastic
def plastic_maps(S=512, seed=21):
    g1, g2, g3 = (T.fnoise(S, S, b, seed + i) for i, b in enumerate((0.0, 1.4, 2.6)))
    fine = T.blur(g1, .7); H = (fine * .10 + T.blur(g1, 2.2) * .12 + g2 * .05) * .40               # mm: a fine molded grain, weak bump (the tile is laid 1/15 m across)
    grain = np.clip(.5 + .22 * fine + .1 * g2, 0, 1)
    col = np.clip(.060 + .020 * grain + .010 * g3 + .020 * (g1 > 2.6), 0, 1)                  # black, a hair lighter where it is worn
    color = np.repeat(col[..., None], 3, -1) * np.array([1, 1, 1.02]); color = np.clip(color, 0, 1).astype(np.float32)
    rough = np.clip(.60 + .10 * g2 + .07 * fine - .08 * (g1 > 2.6), .35, .85)
    mr = np.stack([np.ones((S, S)), rough, np.zeros((S, S))], -1).astype(np.float32)
    return {"color": color, "normal": T.normal_map(H.astype(np.float32), .2 / S * 1000, .2 / S * 1000), "mr": mr}


# ---------------------------------------------------------------- wheel
def rim_maps(S=1024, seed=33):
    """Painted steel wheel, drawn flat (centre of the image = the axle, .5 m across). Greyscale near-white so the game can tint it
    (black steel); brake dust shows as lighter. The corner patch (0..0.12) is worn chrome for the hub cap and lug nuts."""
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32); x = (xx + .5) / S - .5; y = (yy + .5) / S - .5
    R = np.hypot(x, y) * .5                                                                   # metres from the axle (1 uv = .5 m)
    n1, n2, n3 = (T.fnoise(S, S, b, seed + i) for i, b in enumerate((2.0, 1.0, 0.0)))
    ang = np.arctan2(y, x)
    # features of the model: holes at .1565, 18 of them, radius .0135; stamped rings
    holes = np.zeros_like(R)
    for k in range(18):
        a = 2 * math.pi * (k + .5) / 18; cx, cy = .1565 * math.cos(a), .1565 * math.sin(a); d = np.hypot(R * np.cos(ang) - cx, R * np.sin(ang) - cy); holes = np.maximum(holes, np.exp(-((d - .0135) / .006) ** 2))
    rings = sum(np.exp(-((R - q) / .0018) ** 2) for q in (.092, .112, .130, .182, .197, .212, .2285))
    dust = np.clip(.55 + .4 * n1, 0, 1) * T.smooth(R, .09, .20) * (.6 + .4 * np.cos(ang * 18) ** 2)                   # brake dust collects toward the spoke webs
    chips = (n3 > 2.7) * T.smooth(R, .19, .23) * .5
    val = .86 + .035 * n2 + .02 * n3 + .08 * dust - .20 * holes - .10 * rings * (n2 < 0.5) + .06 * chips
    val = np.where(R > .2345, .55, val)
    color = np.repeat(np.clip(val, 0, 1)[..., None], 3, -1).astype(np.float32)
    rough = np.clip(.50 + .09 * n1 + .05 * n3 + .12 * dust - .08 * rings - .12 * chips, .3, .85)
    metal = np.zeros_like(rough)
    H = (rings * .45 - holes * .3) + n3 * .04 + n2 * .03
    # chrome corner: worn, scratched, a little dull
    c0 = slice(0, int(S * .125)); sc = T.fnoise(S, S, 0.2, seed + 7)[c0, c0] * .5; scratch = np.maximum(0, T.blur(sc, .6)) * .5
    ch = .80 + .05 * n2[c0, c0] - .10 * scratch; color[c0, c0] = ch[..., None] * np.array([1, 1, 1.01]); rough[c0, c0] = np.clip(.22 + .08 * n2[c0, c0] + .20 * scratch + .06 * n3[c0, c0], .1, .6)
    metal[c0, c0] = .95; H[c0, c0] = scratch * .15
    mr = np.stack([np.ones((S, S)), rough, metal], -1).astype(np.float32)
    return {"color": np.clip(color, 0, 1), "normal": T.normal_map(H.astype(np.float32), .5 / S * 1000, .5 / S * 1000, wrap_u=False), "mr": mr}
