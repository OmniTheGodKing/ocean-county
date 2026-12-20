"""Shared helpers for uniform gear: geometry, materials, high to low baking, glb export.

Space: studs, Blender Z up, ground at z = 0, officer faces +Y, officer's right is +X.
The glTF exporter turns that into Roblox space (+Y up, facing -Z, right = +X).

Every builder works in a local frame (a, b, n): a = viewer's right, b = up, n = out of the surface.
"""
import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
FONTS = os.path.join(APP, "tools", "blender", "fonts")

# Standard blocky R15. Source: content/avatar/characterR15.rbxm in the installed Roblox Studio
# (version-f4c79f07a7ec40d0), read with "rojo build". Centers are height above the sole of the foot.
RIG = {
    "Head": dict(size=(2, 1, 1), center=(0, 0, 4.5)),  # the visible head is the 1.25 scale head mesh
    "UpperTorso": dict(size=(2, 1.6, 1), center=(0, 0, 3.2)),
    "LowerTorso": dict(size=(2, 0.4001, 1), center=(0, 0, 2.2)),
    "RightUpperArm": dict(size=(1, 1.1687, 1), center=(1.5, 0, 3.3687)),
    "LeftUpperArm": dict(size=(1, 1.1687, 1), center=(-1.5, 0, 3.3687)),
    "RightLowerArm": dict(size=(1, 1.0519, 1), center=(1.5, 0, 2.7759)),
    "LeftLowerArm": dict(size=(1, 1.0519, 1), center=(-1.5, 0, 2.7759)),
    "RightHand": dict(size=(1, 0.3, 1), center=(1.5, 0, 2.15)),
    "LeftHand": dict(size=(1, 0.3, 1), center=(-1.5, 0, 2.15)),
    "RightUpperLeg": dict(size=(1, 1.2166, 1), center=(0.5, 0, 1.5792)),
    "LeftUpperLeg": dict(size=(1, 1.2166, 1), center=(-0.5, 0, 1.5792)),
    "RightLowerLeg": dict(size=(1, 1.1931, 1), center=(0.5, 0, 0.7991)),
    "LeftLowerLeg": dict(size=(1, 1.1931, 1), center=(-0.5, 0, 0.7991)),
    "RightFoot": dict(size=(1, 0.3, 1), center=(0.5, 0, 0.15)),
    "LeftFoot": dict(size=(1, 0.3, 1), center=(-0.5, 0, 0.15)),
}
# Joint heights from the same file (rig attachments)
JOINT = dict(shoulder_z=3.763, shoulder_x=1.0, elbow_z=3.035, wrist_z=2.275, hip_z=2.0, hip_x=0.5, knee_z=1.178, ankle_z=0.252, neck_z=4.0, waist_z=2.4)


def srgb(h):
    """'#RRGGBB' or 0-255 triple to linear rgb."""
    if isinstance(h, str):
        h = [int(h[i : i + 2], 16) for i in (1, 3, 5)]
    c = np.array(h, float) / 255
    return tuple(float(x) for x in np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4))


def frame(origin, angle=0.0, tilt=0.0, roll=0.0):
    """Frame on a vertical surface. angle 0 faces front, 90 the officer's right, 180 back (degrees).
    tilt leans the top back, roll turns it in its own plane."""
    r = math.radians(angle)
    n = Vector((math.sin(r), math.cos(r), 0))
    b = Vector((0, 0, 1))
    a = b.cross(n)
    m = Matrix((a, b, n)).transposed().to_4x4()
    m = Matrix.Translation(Vector(origin)) @ m
    return m @ Matrix.Rotation(math.radians(-tilt), 4, "X") @ Matrix.Rotation(math.radians(roll), 4, "Z")


WORLD = Matrix.Identity(4)


# ---------------------------------------------------------------- meshes
def obj_from_bm(bm, name, mat=None, smooth=True, m=None):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if m is not None:
        bmesh.ops.transform(bm, matrix=m, space=Matrix.Identity(4), verts=bm.verts)
        if m.determinant() < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    if mat:
        me.materials.append(mat)
    return o


def bevel(bm, w, seg, angle=28):
    if w <= 0 or seg <= 0:
        return
    bm.normal_update()
    e = [x for x in bm.edges if len(x.link_faces) == 2 and x.calc_face_angle(0) > math.radians(angle)]
    bmesh.ops.bevel(bm, geom=e, offset=w, segments=seg, profile=0.5, affect="EDGES", clamp_overlap=True)


def box(m, a, b, n, sa, sb, sn, bev=0.0, seg=1, mat=None, taper=(1, 1), name="box"):
    """Box centered at (a, b) that rises from n to n + sn. taper scales the outer face."""
    bm = bmesh.new()
    v = []
    for k, t in ((0, (1, 1)), (1, taper)):
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            v.append(bm.verts.new((a + sx * sa / 2 * t[0], b + sy * sb / 2 * t[1], n + k * sn)))
    for f in ((3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
        bm.faces.new([v[i] for i in f])
    bevel(bm, bev, seg)
    return obj_from_bm(bm, name, mat, m=m)


def prism(m, pts, n0, n1, bev=0.0, seg=1, mat=None, top_only=True, scale_top=1.0, name="prism"):
    """Extrudes a 2D outline along n. Bevels the outer rim (top_only) or both rims."""
    bm = bmesh.new()
    c = np.mean(np.array(pts), axis=0)
    lo = [bm.verts.new((p[0], p[1], n0)) for p in pts]
    hi = [bm.verts.new((c[0] + (p[0] - c[0]) * scale_top, c[1] + (p[1] - c[1]) * scale_top, n1)) for p in pts]
    k = len(pts)
    bot = bm.faces.new(lo[::-1])
    top = bm.faces.new(hi)
    for i in range(k):
        bm.faces.new((lo[i], lo[(i + 1) % k], hi[(i + 1) % k], hi[i]))
    if bev > 0 and seg > 0:
        bm.normal_update()
        e = list(top.edges) + ([] if top_only else list(bot.edges))
        bmesh.ops.bevel(bm, geom=e, offset=bev, segments=seg, profile=0.5, affect="EDGES", clamp_overlap=True)
    return obj_from_bm(bm, name, mat, m=m)


def lathe(m, prof, seg=12, mat=None, sx=1.0, phase=0.0, name="lathe"):
    """Revolves (radius, height) pairs around the local n axis."""
    bm = bmesh.new()
    rings = []
    for r, h in prof:
        if r <= 1e-6:
            rings.append([bm.verts.new((0, 0, h))])
        else:
            rings.append([bm.verts.new((r * sx * math.cos(2 * math.pi * (i + phase) / seg), r * math.sin(2 * math.pi * (i + phase) / seg), h)) for i in range(seg)])
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            if len(r0) == 1:
                bm.faces.new((r0[0], r1[i], r1[j]))
            elif len(r1) == 1:
                bm.faces.new((r0[i], r0[j], r1[0]))
            else:
                bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    for r in (rings[0], rings[-1]):
        if len(r) > 1:
            bm.faces.new(r)
    return obj_from_bm(bm, name, mat, m=m)


def loft(m, rings, mat=None, name="loft"):
    """Closed skin over rings of equal length, capped at both ends."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    k = len(vs[0])
    for r0, r1 in zip(vs, vs[1:]):
        for i in range(k):
            bm.faces.new((r0[i], r0[(i + 1) % k], r1[(i + 1) % k], r1[i]))
    bm.faces.new(vs[0])
    bm.faces.new(vs[-1])
    return obj_from_bm(bm, name, mat, m=m)


def band(m, path, half_w, t0, t1, bev=0.0, seg=1, mat=None, closed=False, side=(1, 0, 0), name="band"):
    """A strap: follows a path of (point, outward normal[, own t1]), width along side, thickness t0..t1 along the normal."""
    bm = bmesh.new()
    s = Vector(side) * half_w
    rings = []
    top = t1
    for p, nrm, *own in path:
        p, nrm, t1 = Vector(p), Vector(nrm).normalized(), own[0] if own else top
        rings.append([bm.verts.new(p - s + nrm * t0), bm.verts.new(p + s + nrm * t0), bm.verts.new(p + s + nrm * t1), bm.verts.new(p - s + nrm * t1)])
    k = len(rings)
    rails = []
    for i in range(k if closed else k - 1):
        r0, r1 = rings[i], rings[(i + 1) % k]
        for j in range(4):
            bm.faces.new((r0[j], r0[(j + 1) % 4], r1[(j + 1) % 4], r1[j]))
        rails += [(r0[2], r1[2]), (r0[3], r1[3])]
    if not closed:
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
    if bev > 0 and seg > 0:
        e = [bm.edges.get(x) for x in rails]
        bmesh.ops.bevel(bm, geom=[x for x in e if x], offset=bev, segments=seg, profile=0.5, affect="EDGES", clamp_overlap=True)
    return obj_from_bm(bm, name, mat, m=m)


def smooth_path(pts, n):
    """Catmull-Rom through pts, n points evenly spaced by length."""
    p = np.array(pts, float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0, 1, 40, endpoint=False):
            out.append(0.5 * (2 * p[i] + (p[i + 1] - p[i - 1]) * t + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t * t + (3 * p[i] - p[i - 1] - 3 * p[i + 1] + p[i + 2]) * t**3))
    out.append(p[-2])
    out = np.array(out)
    d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(out, axis=0), axis=1))])
    s = np.linspace(0, d[-1], n)
    return np.stack([np.interp(s, d, out[:, i]) for i in range(out.shape[1])], 1)


def tube(m, pts, r, sides=6, mat=None, radii=None, slant=0.0, name="tube"):
    """Round tube along points. radii gives one radius per point, slant tips the rings like a coil."""
    pts = [Vector(p) for p in pts]
    rings = []
    ref = None
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        if ref is None:
            ref = t.orthogonal().normalized()
        ref = (ref - t * ref.dot(t)).normalized()
        o = t.cross(ref)
        rr = radii[i] if radii is not None else r
        rings.append([p + ref * math.cos(2 * math.pi * k / sides) * rr + o * math.sin(2 * math.pi * k / sides) * rr + t * slant * rr * math.cos(2 * math.pi * k / sides) for k in range(sides)])
    return loft(m, rings, mat, name)


def ribbon(m, pts, w, n0, n1, mat=None, closed=False, bev=0.0, name="ribbon"):
    """Flat line of width w along 2D points, raised from n0 to n1."""
    p = np.array(pts, float)
    k = len(p)
    off = []
    for i in range(k):
        a = p[(i - 1) % k] if closed or i > 0 else p[i]
        b = p[(i + 1) % k] if closed or i < k - 1 else p[i]
        d0, d1 = p[i] - a, b - p[i]
        l0, l1 = np.linalg.norm(d0), np.linalg.norm(d1)
        d0 = d0 / l0 if l0 else d1 / l1
        d1 = d1 / l1 if l1 else d0
        t = d0 + d1
        t /= np.linalg.norm(t)
        nn = np.array([-t[1], t[0]])
        off.append(nn * (w / 2) / max(0.45, float(nn @ np.array([-d0[1], d0[0]]))))
    off = np.array(off)
    bm = bmesh.new()
    if closed:
        vs = [[bm.verts.new((*q, n)) for q in pp] for pp, n in ((p - off, n0), (p + off, n0), (p + off, n1), (p - off, n1))]
        for j in range(4):
            for i in range(k):
                bm.faces.new((vs[j][i], vs[j][(i + 1) % k], vs[(j + 1) % 4][(i + 1) % k], vs[(j + 1) % 4][i]))
        if bev:
            bevel(bm, bev, 2, 60)
        return obj_from_bm(bm, name, mat, m=m)
    outline = np.vstack([p + off, (p - off)[::-1]])
    lo = [bm.verts.new((*q, n0)) for q in outline]
    hi = [bm.verts.new((*q, n1)) for q in outline]
    kk = len(outline)
    for i in range(k - 1):
        j = kk - 1 - i
        bm.faces.new((lo[i], lo[i + 1], lo[j - 1], lo[j]))
        bm.faces.new((hi[i], hi[i + 1], hi[j - 1], hi[j]))
    for i in range(kk):
        bm.faces.new((lo[i], lo[(i + 1) % kk], hi[(i + 1) % kk], hi[i]))
    return obj_from_bm(bm, name, mat, m=m)


def stitch(m, pts, n, mat, closed=False, dash=0.034, gap=0.02, w=0.0095, h=0.005):
    """A row of raised thread dashes along 2D points."""
    p = np.array(pts, float)
    if closed:
        p = np.vstack([p, p[:1]])
    d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    cnt = max(1, int(d[-1] / (dash + gap)))
    bm = bmesh.new()

    def at(s):
        return np.array([np.interp(s, d, p[:, j]) for j in (0, 1)])

    for i in range(cnt):
        s = (i + 0.5) * d[-1] / cnt
        c = at(s)
        e = at(min(s + 0.01, d[-1])) - at(max(s - 0.01, 0))
        e /= np.linalg.norm(e) or 1
        q = np.array([-e[1], e[0]])
        v = [bm.verts.new((*(c + e * sx * dash / 2 + q * sy * w / 2), n + hh)) for hh, ss in ((-0.004, 1), (h, 0.7)) for sx, sy in ((-ss, -ss), (ss, -ss), (ss, ss), (-ss, ss))]
        for f in ((3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            bm.faces.new([v[j] for j in f])
    return obj_from_bm(bm, "stitch", mat, m=m)


def rect(a, b, w, h):
    return [(a - w / 2, b - h / 2), (a + w / 2, b - h / 2), (a + w / 2, b + h / 2), (a - w / 2, b + h / 2)]


def rrect(a, b, w, h, r, k=4):
    """Rounded rectangle outline. r is one radius or (bottom left, bottom right, top right, top left)."""
    rr = r if isinstance(r, (tuple, list)) else (r,) * 4
    out = []
    for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1))):
        q = rr[i]
        if q <= 1e-6:
            out.append((a + sx * w / 2, b + sy * h / 2))
            continue
        cx, cy = a + sx * (w / 2 - q), b + sy * (h / 2 - q)
        st = math.pi + i * math.pi / 2
        for j in range(k + 1):
            t = st + j * math.pi / 2 / k
            out.append((cx + q * math.cos(t), cy + q * math.sin(t)))
    return out


def text(m, s, a, b, width, height, n0, n1, mat, font="Oswald-Bold.ttf", space=1.0, bold=0.0):
    """Text fitted to width x height, centered on (a, b). bold thickens the strokes."""
    cu = bpy.data.curves.new("txt", "FONT")
    cu.body = s
    cu.font = bpy.data.fonts.load(os.path.join(FONTS, font), check_existing=True)
    cu.space_character = space
    cu.resolution_u = 8
    cu.extrude = 0.5
    cu.offset = bold
    o = bpy.data.objects.new("txt", cu)
    bpy.context.scene.collection.objects.link(o)
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(o)
    co = np.array([v.co for v in me.vertices])
    lo, hi = co.min(0), co.max(0)
    for v in me.vertices:
        c = np.array(v.co)
        v.co = (a + ((c[0] - lo[0]) / (hi[0] - lo[0]) - 0.5) * width, b + ((c[1] - lo[1]) / (hi[1] - lo[1]) - 0.5) * height, n0 if c[2] < 0 else n1)
    me.transform(m)
    me.materials.clear()
    me.materials.append(mat)
    o = bpy.data.objects.new("text", me)
    bpy.context.scene.collection.objects.link(o)
    return o


# ---------------------------------------------------------------- materials
def material(name, color, rough=0.6, metal=0.0, kind="plastic", bump=1.0, var=0.18, edge=0.5):
    """Procedural high poly material. kind: cordura, web, twill, plastic, metal, flat."""
    mt = bpy.data.materials.new(name)
    mt.use_nodes = True
    nt = mt.node_tree
    N, L = nt.nodes, nt.links
    bs = next(x for x in N if x.type == "BSDF_PRINCIPLED")
    out = next(x for x in N if x.type == "OUTPUT_MATERIAL")
    tc = N.new("ShaderNodeAttribute")  # rest position, see rest(): stays put when pieces are pulled apart
    tc.attribute_name = "rest"

    def noise(scale, detail=3.0):
        t = N.new("ShaderNodeTexNoise")
        t.inputs["Scale"].default_value = scale
        t.inputs["Detail"].default_value = detail
        L.new(tc.outputs["Vector"], t.inputs["Vector"])
        return t.outputs[0]

    def math_(op, a, b=None, clamp=False):
        t = N.new("ShaderNodeMath")
        t.operation = op
        t.use_clamp = clamp
        for i, x in enumerate((a, b)):
            if x is None:
                continue
            if isinstance(x, (int, float)):
                t.inputs[i].default_value = x
            else:
                L.new(x, t.inputs[i])
        return t.outputs[0]

    # brightness: broad variation, fine grain, lighter worn edges
    v = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", noise(5.0), 0.5), var * 2.0), 1.0)
    v = math_("ADD", v, math_("MULTIPLY", math_("SUBTRACT", noise(60.0, 1.0), 0.5), var))
    geo = N.new("ShaderNodeNewGeometry")
    pt = math_("MULTIPLY", math_("SUBTRACT", geo.outputs["Pointiness"], 0.515), 14.0, clamp=True)
    v = math_("ADD", v, math_("MULTIPLY", pt, edge))
    h = None
    sep = N.new("ShaderNodeSeparateXYZ")
    L.new(tc.outputs["Vector"], sep.inputs[0])
    x, y, z = sep.outputs
    dist, strength = 0.004, 0.0
    if kind in ("cordura", "web", "twill"):
        f = {"cordura": 300.0, "web": 260.0, "twill": 330.0}[kind]
        u = math_("ADD", x, y)
        s1 = math_("SINE", math_("MULTIPLY", u, f))
        s2 = math_("SINE", math_("MULTIPLY", z, f))
        if kind == "web":
            h = math_("MULTIPLY", math_("ADD", math_("MULTIPLY", s2, 0.7), math_("MULTIPLY", s1, 0.3)), 0.5)
        elif kind == "twill":
            h = math_("MULTIPLY", math_("SINE", math_("MULTIPLY", math_("ADD", u, z), f)), 0.5)
        else:
            h = math_("MULTIPLY", math_("MULTIPLY", s1, s2), 0.6)
        v = math_("ADD", v, math_("MULTIPLY", h, 0.14 if kind == "twill" else 0.28))
        strength = 0.35 * bump
    elif kind == "plastic":
        h = noise(140.0, 2.0)
        strength = 0.25 * bump
    elif kind == "metal":
        h = noise(40.0, 2.0)
        strength = 0.15 * bump
    col = N.new("ShaderNodeMix")
    col.data_type = "RGBA"
    col.blend_type = "MULTIPLY"
    for i in col.inputs:
        if i.type == "VALUE":
            i.default_value = 1.0
    ca, cb = [i for i in col.inputs if i.type == "RGBA"][:2]
    ca.default_value = (*color, 1)
    cmb = N.new("ShaderNodeCombineColor")
    for i in range(3):
        L.new(v, cmb.inputs[i])
    L.new(cmb.outputs[0], cb)
    colout = next(o for o in col.outputs if o.type == "RGBA")
    L.new(colout, bs.inputs["Base Color"])
    ro = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", noise(18.0), 0.5), 0.2), rough, clamp=True)
    L.new(ro, bs.inputs["Roughness"])
    bs.inputs["Metallic"].default_value = metal
    if h is not None:
        bp = N.new("ShaderNodeBump")
        bp.inputs["Distance"].default_value = dist
        bp.inputs["Strength"].default_value = strength
        L.new(h, bp.inputs["Height"])
        L.new(bp.outputs[0], bs.inputs["Normal"])
    em = N.new("ShaderNodeEmission")
    mt["metal"] = metal
    for k, nd in (("_c", colout.node), ("_r", ro.node), ("_e", em), ("_b", bs), ("_o", out)):
        mt[k] = nd.name
    return mt


def set_pass(mt, which):
    """Point the material output at color, rough, metal or the real shader."""
    nt = mt.node_tree
    c, r, e, b, o = (nt.nodes[mt[k]] for k in ("_c", "_r", "_e", "_b", "_o"))
    if which == "shader":
        nt.links.new(b.outputs[0], o.inputs[0])
        return
    sock = e.inputs["Color"]
    for l in list(sock.links):
        nt.links.remove(l)
    if which == "color":
        nt.links.new(next(x for x in c.outputs if x.type == "RGBA"), sock)
    elif which == "rough":
        nt.links.new(r.outputs[0], sock)
    else:
        sock.default_value = (mt["metal"],) * 3 + (1,)
    nt.links.new(e.outputs[0], o.inputs[0])


# ---------------------------------------------------------------- pieces and groups
class Group:
    """Everything that shares one atlas. node says which body part a low mesh follows."""

    def __init__(self, name, size=1024):
        self.name, self.size, self.pieces = name, size, []

    def add(self, name, node, low, high, uv=1.0, sharp=62, seam=None):
        low = low if isinstance(low, list) else [low]
        high = high if isinstance(high, list) else [high]
        self.pieces.append(dict(name=name, node=node, low=join(low, name), high=[h for h in high if h], uv=uv, sharp=sharp, seam=seam))


def join(objs, name):
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs, selected_objects=objs):
            bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def tris(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def finish_low(o, sharp=62):
    """Triangulate, smooth with weighted normals so one bevel segment reads as a round edge."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces, ngon_method="BEAUTY")
    bm.to_mesh(o.data)
    bm.free()
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.set_sharp_from_angle(angle=math.radians(sharp))
    w = o.modifiers.new("w", "WEIGHTED_NORMAL")
    w.keep_sharp = True
    w.weight = 80
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear()
    o.data = me


def select(objs, active):
    for x in bpy.context.view_layer.objects:
        x.select_set(False)
    for x in objs:
        x.select_set(True)
    bpy.context.view_layer.objects.active = active


def note(*a):
    import time

    print("baked ..", time.strftime("%H:%M:%S"), *a)


def unwrap_group(g):
    """Unwrap each low piece, even out density, weight by piece, pack. Returns the pulled apart bake target."""
    copies = []
    for i, p in enumerate(g.pieces):
        finish_low(p["low"], p["sharp"])
        o = p["low"]
        while o.data.uv_layers:
            o.data.uv_layers.remove(o.data.uv_layers[0])
        o.data.uv_layers.new(name="UVMap")
        select([o], o)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        if p["seam"]:  # hand placed seams, given as a test on each edge
            bm = bmesh.from_edit_mesh(o.data)
            bm.normal_update()
            for e in bm.edges:
                e.seam = bool(p["seam"](e))
            bmesh.update_edit_mesh(o.data)
            print("seam edges", sum(e.seam for e in bm.edges))
            bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.001)
        else:
            bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.0, area_weight=0.6)
        bpy.ops.object.mode_set(mode="OBJECT")
        # scale so uv length equals studs, then apply the piece weight
        me = o.data
        uv = np.empty(len(me.loops) * 2, np.float32)
        me.uv_layers[0].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        me.calc_loop_triangles()
        a3 = sum(t.area for t in me.loop_triangles)
        auv = 0.0
        for t in me.loop_triangles:
            a, b, c = (uv[j] for j in t.loops)
            auv += abs((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])) / 2
        uv *= math.sqrt(a3 / max(auv, 1e-9)) * p["uv"] * 0.1
        for f in me.polygons:  # faces pressed against the body or the carrier get next to no texture
            c, n = f.center, f.normal
            if abs(c.y) < 0.606 and abs(c.x) < 1.0 and n.y * (1 if c.y > 0 else -1) < -0.95 and p["node"] != "RightFoot":
                uv[list(f.loop_indices)] *= 0.15
        me.uv_layers[0].data.foreach_set("uv", uv.ravel())
        c = dup(o)
        c.data.transform(Matrix.Translation((i * 6.0, 0, 0)))
        copies.append(c)
    note("unwrapped", g.name)
    t = join(copies, g.name + "_target")
    select([t], t)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(margin_method="FRACTION", margin=0.0035, rotate=True, scale=True, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    note("packed")
    uv = np.empty(len(t.data.loops) * 2, np.float32)
    t.data.uv_layers[0].data.foreach_get("uv", uv)
    k = 0
    for p in g.pieces:  # joined in piece order, so loops line up
        d = p["low"].data
        d.uv_layers[0].data.foreach_set("uv", uv[k : k + len(d.loops) * 2])
        k += len(d.loops) * 2
    assert k == len(uv)
    return t


def px(im):
    a = np.empty(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(im.size[1], im.size[0], 4)


def save_png(arr, path, linear_in=False, alpha=None):
    """arr rows bottom up, float 0..1. linear_in converts to sRGB first."""
    a = np.clip(arr[..., :3], 0, 1)
    if linear_in:
        a = np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)
    h, w = a.shape[:2]
    im = bpy.data.images.new("save", w, h, alpha=alpha is not None, is_data=True)
    full = np.ones((h, w, 4), np.float32)
    full[..., :3] = a
    if alpha is not None:
        full[..., 3] = alpha
    im.pixels.foreach_set(full.ravel())
    im.file_format = "PNG"
    im.filepath_raw = path
    im.save()
    bpy.data.images.remove(im)


def cycles(samples=16, denoise=False):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    pr = bpy.context.preferences.addons["cycles"].preferences
    dev = "CPU"
    if not os.environ.get("UNI_CPU"):
        for t in ("OPTIX", "CUDA"):
            try:
                pr.compute_device_type = t
                pr.get_devices()
                if any(d.type == t for d in pr.devices):
                    for d in pr.devices:
                        d.use = d.type == t
                    dev = "GPU"
                    break
            except TypeError:
                pass
    sc.cycles.device = dev
    sc.cycles.samples = samples
    sc.cycles.use_denoising = denoise
    sc.view_settings.view_transform = "Standard"
    return dev


SS = 2  # bake at twice the size, then average down for clean edges


def rest(me):
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    me.attributes.new("rest", "FLOAT_VECTOR", "POINT").data.foreach_set("vector", co)


def bake_group(g, occluders, out_dir, ao_color=0.75):
    """High to low with the pieces pulled apart, then scene occlusion with them back together."""
    target = unwrap_group(g)
    sc = bpy.context.scene
    parts = []
    for i, p in enumerate(g.pieces):
        for h in p["high"]:
            rest(h.data)
            h.data.transform(Matrix.Translation((i * 6.0, 0, 0)))
            parts.append(h)
    highs = [join(parts, g.name + "_high")]
    note("high joined")
    mats = {m for h in highs for m in h.data.materials if m}
    bm = bpy.data.materials.new("bake_" + g.name)
    bm.use_nodes = True
    node = bm.node_tree.nodes.new("ShaderNodeTexImage")
    bm.node_tree.nodes.active = node

    def use(o):
        o.data.materials.clear()
        o.data.materials.append(bm)
        o.data.polygons.foreach_set("material_index", [0] * len(o.data.polygons))

    use(target)
    for o in sc.objects:
        o.hide_render = not (o in highs or o is target)
    b = sc.render.bake
    b.use_selected_to_active = True
    b.cage_extrusion = 0.045
    b.max_ray_distance = 0.11
    b.margin = 8 * SS
    b.margin_type = "EXTEND"
    b.use_clear = True
    # Own cage: pushed out along area weighted normals, so rays stay square to the big faces and lettering stays straight
    cage = dup(target)
    acc = np.zeros((len(cage.data.vertices), 3))
    for f in cage.data.polygons:
        for v in f.vertices:
            acc[v] += np.array(f.normal) * f.area**2
    acc /= np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-12)
    for v in cage.data.vertices:
        v.co += Vector(acc[v.index] * 0.045)
    cage.hide_render = True
    b.use_cage = True
    b.cage_object = cage
    res = {}

    def run(kind, name, samples, sel, active):
        im = bpy.data.images.new(g.name + name, g.size * SS, g.size * SS, alpha=False, float_buffer=True, is_data=True)
        node.image = im
        sc.cycles.samples = samples
        select(sel, active)
        active.select_set(True)
        bpy.ops.object.bake(type=kind)
        res[name] = px(im).reshape(g.size, SS, g.size, SS, 4).mean((1, 3))
        node.image = None
        bpy.data.images.remove(im)
        note(name)

    for which in ("color", "rough", "metal"):
        for m in mats:
            set_pass(m, which)
        run("EMIT", which, 8, highs, target)
    for m in mats:
        set_pass(m, "shader")
    run("NORMAL", "normal", 16, highs, target)
    sc.world.light_settings.distance = 0.3
    run("AO", "ao_fine", 64, highs, target)
    # occlusion between pieces and against the body, in place
    for h in highs:
        h.hide_render = True
    target.hide_render = True
    real = join([dup(p["low"]) for p in g.pieces], g.name + "_real")
    use(real)
    for o in occluders:
        o.hide_render = False
    real.hide_render = False
    b.use_selected_to_active = False
    b.use_cage = False
    b.cage_object = None
    bpy.data.objects.remove(cage)
    sc.world.light_settings.distance = 0.5
    run("AO", "ao_big", 96, [real], real)
    nv = res["normal"][..., :3] * 2 - 1
    res["normal"][..., :3] = nv / np.maximum(np.linalg.norm(nv, axis=2, keepdims=True), 1e-4) * 0.5 + 0.5
    ao = np.clip(res["ao_fine"][..., :1], 0, 1) ** 1.1 * (0.35 + 0.65 * np.clip(res["ao_big"][..., :1], 0, 1))
    color = res["color"][..., :3] * (1 - ao_color + ao_color * ao)
    rough = np.clip(res["rough"][..., :1] + (1 - ao) * 0.15, 0, 1)
    os.makedirs(out_dir, exist_ok=True)
    base = os.path.join(out_dir, g.name)
    save_png(color, base + "_color.png", linear_in=True)
    save_png(res["normal"], base + "_normal.png")
    save_png(np.repeat(rough, 3, 2), base + "_roughness.png")
    save_png(res["metal"], base + "_metalness.png")
    for h in highs:
        bpy.data.objects.remove(h)
    bpy.data.objects.remove(target)
    bpy.data.objects.remove(real)
    for im in [i for i in bpy.data.images if i.name.startswith(g.name)]:
        bpy.data.images.remove(im)
    return base


def dup(o):
    c = o.copy()
    c.data = o.data.copy()
    bpy.context.scene.collection.objects.link(c)
    return c


def game_material(name, base):
    """Plain glTF material from the baked maps."""
    mt = bpy.data.materials.new(name)
    mt.use_nodes = True
    mt.use_backface_culling = True
    nt = mt.node_tree
    N, L = nt.nodes, nt.links
    bs = next(x for x in N if x.type == "BSDF_PRINCIPLED")

    def img(suffix, data):
        t = N.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(base + suffix)
        t.image.colorspace_settings.name = "Non-Color" if data else "sRGB"
        return t.outputs[0]

    L.new(img("_color.png", False), bs.inputs["Base Color"])
    L.new(img("_roughness.png", True), bs.inputs["Roughness"])
    L.new(img("_metalness.png", True), bs.inputs["Metallic"])
    nm = N.new("ShaderNodeNormalMap")
    L.new(img("_normal.png", True), nm.inputs["Color"])
    L.new(nm.outputs[0], bs.inputs["Normal"])
    return mt


def cull(mt):
    """Cycles draws both sides, Roblox does not: make back faces invisible."""
    nt = mt.node_tree
    N, L = nt.nodes, nt.links
    out = next(x for x in N if x.type == "OUTPUT_MATERIAL")
    src = out.inputs[0].links[0].from_socket
    mix, tr, geo = N.new("ShaderNodeMixShader"), N.new("ShaderNodeBsdfTransparent"), N.new("ShaderNodeNewGeometry")
    L.new(geo.outputs["Backfacing"], mix.inputs[0])
    L.new(src, mix.inputs[1])
    L.new(tr.outputs[0], mix.inputs[2])
    L.new(mix.outputs[0], out.inputs[0])


def open_edges(me):
    """Edges not shared by an even number of faces, matched by position. 0 means every piece is closed."""
    from collections import Counter

    c = Counter()
    co = [tuple(round(x, 5) for x in v.co) for v in me.vertices]
    for p in me.polygons:
        vs = [co[i] for i in p.vertices]
        for i in range(len(vs)):
            c[frozenset((vs[i], vs[(i + 1) % len(vs)]))] += 1
    return sum(1 for k, n in c.items() if len(k) == 2 and n % 2)
