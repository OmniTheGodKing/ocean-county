"""Mannequin, pose, studio and cameras. Nothing here is exported.

Template rows per body part follow Roblox's own compositor meshes (content/avatar/compositing in Studio):
torso 74 to 202 with the waist at 169, arms 355 to 467 for the arm and 467 to 483 for the hand, elbow cap at 417.
Rows between those marks are spread evenly. Legs use the same split (no separate R15 leg file ships).
"""
import math
import random

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

from uni_lib import JOINT, cull, lathe, loft, obj_from_bm, prism, rrect, smooth_path, srgb, text, tube, frame, box

TW, TH = 585, 559
TORSO = dict(R=165, F=231, L=361, B=427, top=(231, 8), bottom=(231, 204))
RLIMB = dict(L=19, B=85, R=151, F=217, top=(217, 289), bottom=(217, 485))
LLIMB = dict(F=308, L=374, B=440, R=506, top=(308, 289), bottom=(308, 485))
ROWS = {
    "torso": [(4.0, 74), (2.4, 169), (2.0, 202)],
    "arm": [(3.953, 355), (3.035, 417.5), (2.3, 467), (2.0, 483)],
    "leg": [(2.1875, 355), (1.178, 417.5), (0.3, 467), (0.0, 483)],
}


def limb(name, cx, w, rows, rect, rad=0.05):
    """Rounded box with classic clothing UVs."""
    z1, z0 = rows[0][0], rows[-1][0]
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.transform(bm, matrix=Matrix.Translation((cx, 0, (z0 + z1) / 2)) @ Matrix.Diagonal((w, 1, z1 - z0, 1)), verts=bm.verts)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=rad, segments=6, profile=0.5, affect="EDGES")
    for z, _ in rows[1:-1]:
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, z), plane_no=(0, 0, 1))
    uv = bm.loops.layers.uv.new("UVMap")
    zs, vs = [r[0] for r in rows][::-1], [r[1] for r in rows][::-1]
    for f in bm.faces:
        f.smooth = True
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for l in f.loops:
            x, y, z = l.vert.co
            x = (x - cx) / w
            v = float(np.interp(z, zs, vs))
            if ax == 1 and n.y > 0:
                u = rect["F"] + (0.5 - x) * w * 64
            elif ax == 1:
                u = rect["B"] + (x + 0.5) * w * 64
            elif ax == 0 and n.x > 0:
                u = rect["R"] + (y + 0.5) * 64
            elif ax == 0:
                u = rect["L"] + (0.5 - y) * 64
            elif n.z > 0:
                u, v = rect["top"][0] + (0.5 - x) * w * 64, rect["top"][1] + (y + 0.5) * 64
            else:
                u, v = rect["bottom"][0] + (0.5 - x) * w * 64, rect["bottom"][1] + (0.5 - y) * 64
            l[uv].uv = (u / TW, 1 - v / TH)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def simple_mat(name, color, rough=0.6, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def cloth_mat(name, skin, layers):
    """Skin with clothing PNGs on top, in order, by alpha."""
    m = simple_mat(name, skin, 0.9)
    nt = m.node_tree
    b = next(x for x in nt.nodes if x.type == "BSDF_PRINCIPLED")
    prev = None
    for path in layers:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(path, check_existing=True)
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        ca, cb = [i for i in mix.inputs if i.type == "RGBA"][:2]
        nt.links.new(t.outputs["Alpha"], next(i for i in mix.inputs if i.type == "VALUE"))
        if prev is None:
            ca.default_value = (*skin, 1)
        else:
            nt.links.new(prev, ca)
        nt.links.new(t.outputs["Color"], cb)
        prev = next(o for o in mix.outputs if o.type == "RGBA")
    if prev is not None:
        nt.links.new(prev, b.inputs["Base Color"])
    return m


def mannequin(shirt=None, pants=None, skin="#C08A62", head=True, hair=True):
    """Dict of part group -> list of objects."""
    s = srgb(skin)
    out = dict(
        torso=[limb("m_torso", 0, 2, ROWS["torso"], TORSO)],
        rarm=[limb("m_rarm", 1.5, 1, ROWS["arm"], RLIMB)],
        larm=[limb("m_larm", -1.5, 1, ROWS["arm"], LLIMB)],
        rleg=[limb("m_rleg", 0.5, 1, ROWS["leg"], RLIMB)],
        lleg=[limb("m_lleg", -0.5, 1, ROWS["leg"], LLIMB)],
        head=[],
    )
    tm = cloth_mat("skin_torso", s, [p for p in (pants, shirt) if p])
    am = cloth_mat("skin_arm", s, [p for p in (shirt,) if p])
    lm = cloth_mat("skin_leg", s, [p for p in (pants,) if p])
    out["torso"][0].data.materials.append(tm)
    for k, m in (("rarm", am), ("larm", am), ("rleg", lm), ("lleg", lm)):
        out[k][0].data.materials.append(m)
    if head:
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((0, 0, 4.60)) @ Matrix.Diagonal((1.22, 1.2, 1.2, 1)), verts=bm.verts)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.17, segments=8, profile=0.5, affect="EDGES")
        h = obj_from_bm(bm, "m_head", simple_mat("skin_head", s, 0.7))
        out["head"].append(h)
        eye = simple_mat("eye", (0.004, 0.004, 0.005), 0.3)
        f = frame((0, 0.585, 0), 0)
        for a in (-0.15, 0.15):
            out["head"].append(prism(f, rrect(a, 4.62, 0.085, 0.24, 0.042, 8), 0, 0.02, 0.004, 2, eye))
    if hair:
        out["head"] += dreads()
    return out


def dreads():
    """Stand-in for the player's own hair so the picture reads like the design."""
    rnd = random.Random(7)
    black, tie = simple_mat("hair", (0.006, 0.006, 0.007), 0.75), simple_mat("tie", srgb("#CDBFAE"), 0.8)
    obs = []
    c = Vector((0, -0.02, 4.72))
    for (y0, y1, z0) in ((-0.64, 0.2, 4.45), (-0.64, 0.64, 4.92)):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.transform(bm, matrix=Matrix.Translation((0, (y0 + y1) / 2, (z0 + 5.26) / 2)) @ Matrix.Diagonal((1.29, y1 - y0, 5.26 - z0, 1)), verts=bm.verts)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.15, segments=6, profile=0.5, affect="EDGES")
        obs.append(obj_from_bm(bm, "cap", black))
    rows = ((9, 0.06, 0.40, 0.0), (17, 0.14, 0.62, 0.1), (24, 0.3, 0.80, 0.3), (28, 0.5, 0.86, 0.55), (24, 0.6, 0.80, 0.75))
    for n, r0, r1, drop in rows:
        for i in range(n):
            a = 2 * math.pi * (i + rnd.random() * 0.5) / n
            front = max(0.0, math.sin(a))
            d = 0.8 * drop * (0.75 + 0.5 * rnd.random()) * (1 - 0.8 * front)
            rr = 1.1 * r1 * (0.94 + 0.22 * rnd.random())
            u = Vector((math.cos(a), math.sin(a), 0))
            z0 = 5.42 - r0 * 0.42
            p = [c.xy.to_3d() + u * r0 + Vector((0, 0, z0)), c.xy.to_3d() + u * (r0 + rr) * 0.58 + Vector((0, 0, z0 + 0.05)), c.xy.to_3d() + u * rr + Vector((0, 0, z0 - 0.1 - d * 0.3)), c.xy.to_3d() + u * (rr + 0.07) + Vector((rnd.uniform(-0.08, 0.08), rnd.uniform(-0.04, 0.04), z0 - 0.17 - d))]
            q = smooth_path(p, 16)
            r = [0.07 * (0.93 + 0.1 * rnd.random()) for _ in q]
            r[0] *= 0.6
            r[-1] *= 0.7
            obs.append(tube(None, q, 0, 10, black, radii=r))
            if rnd.random() < 0.16:
                obs.append(tube(None, q[9:12], 0.08, 10, tie))
    return obs


PIVOT = dict(
    rarm=Vector((1.0, 0, JOINT["shoulder_z"])),
    larm=Vector((-1.0, 0, JOINT["shoulder_z"])),
    rleg=Vector((0.5, 0, JOINT["hip_z"])),
    lleg=Vector((-0.5, 0, JOINT["hip_z"])),
    head=Vector((0, 0, 4.0)),
)


def rot(p, deg, axis):
    return Matrix.Translation(p) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-p)


def pose(body, gear, arm_out=8.0, leg_out=6.0, swing=0.0, leg_swing=0.0, head_yaw=0.0):
    """Same joints the game uses. gear maps node name -> object. Feet stay flat on the ground."""
    ext = dict(
        rarm=["RightUpperArm"], larm=["LeftUpperArm"], rleg=["RightUpperLeg"], lleg=["LeftUpperLeg"], torso=["UpperTorso", "LowerTorso"], head=[],
    )
    M = dict(torso=Matrix.Identity(4))
    M["rarm"] = rot(PIVOT["rarm"], -arm_out, "Y") @ rot(PIVOT["rarm"], swing, "X")
    M["larm"] = rot(PIVOT["larm"], arm_out, "Y") @ rot(PIVOT["larm"], -swing, "X")
    M["rleg"] = rot(PIVOT["rleg"], -leg_out, "Y") @ rot(PIVOT["rleg"], -leg_swing, "X")
    M["lleg"] = rot(PIVOT["lleg"], leg_out, "Y") @ rot(PIVOT["lleg"], leg_swing, "X")
    M["head"] = rot(PIVOT["head"], head_yaw, "Z")
    low = 0.0
    for k, side, gk in (("rleg", -1, "RightFoot"), ("lleg", 1, "LeftFoot")):
        a = Vector((0.5 if k == "rleg" else -0.5, 0, JOINT["ankle_z"]))
        F = M[k] @ rot(a, (leg_out if k == "rleg" else -leg_out), "Y")
        if gk in gear:
            gear[gk].matrix_world = F @ gear[gk].matrix_world
        low = min(low, (F @ Vector((a.x, 0, 0))).z)
        M[k + "_foot"] = F
    for k, obs in body.items():
        for o in obs:
            o.matrix_world = M[k] @ o.matrix_world
    for k, names in ext.items():
        for n in names:
            if n in gear:
                gear[n].matrix_world = M[k] @ gear[n].matrix_world
    ground = min((F @ Vector((0, 0, 0))).z for F in (M["rleg_foot"], M["lleg_foot"]))
    return M, ground


def studio(floor=0.0, width=40):
    """Seamless warm grey sweep and soft lights, like the design's backdrop."""
    sc = bpy.context.scene
    w = sc.world or bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = next(x for x in w.node_tree.nodes if x.type == "BACKGROUND")
    bg.inputs[0].default_value = (*srgb("#D6CEC9"), 1)
    bg.inputs[1].default_value = 0.55
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, segments=64, radius=60)
    f = obj_from_bm(bm, "floor", simple_mat("floor", srgb("#CBC1BB"), 0.9))
    f.location.z = floor
    return f


def wall(direction, dist=9.0, floor=0.0):
    """A curved wall behind the subject, square to the camera."""
    d = Vector((direction.x, direction.y, 0)).normalized()
    s = Vector((-d.y, d.x, 0))
    bm = bmesh.new()
    prof = [(0, 0)] + [(dist - 3 + 3 * math.sin(t), 3 - 3 * math.cos(t)) for t in np.linspace(0, math.pi / 2, 16)] + [(dist, 30)]
    r = [[bm.verts.new(d * p + s * k + Vector((0, 0, floor + 0.001 + z))) for p, z in prof] for k in (-40, 40)]
    for i in range(len(prof) - 1):
        bm.faces.new((r[0][i], r[0][i + 1], r[1][i + 1], r[1][i]))
    o = obj_from_bm(bm, "wall", bpy.data.materials["floor"])
    return o


def area(loc, target, size, power, color=(1, 1, 1)):
    l = bpy.data.lights.new("area", "AREA")
    l.size = size
    l.energy = power
    l.color = color
    o = bpy.data.objects.new("area", l)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(o)
    return o


def shot(path, yaw, res, target=(0, 0, 2.6), dist=17.0, cam_z=3.0, height=6.2, samples=128, light=True, quality=93):
    """yaw is measured from straight ahead of the officer towards the officer's right (degrees).
    height is how many studs fit the picture height at the subject."""
    sc = bpy.context.scene
    r = math.radians(yaw)
    d = Vector((math.sin(r), math.cos(r), 0))
    t = Vector(target)
    cam = bpy.data.cameras.new("cam")
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    co.location = t + d * dist
    co.location.z = cam_z
    co.rotation_euler = (t - co.location).to_track_quat("-Z", "Y").to_euler()
    cam.sensor_fit = "VERTICAL"
    cam.angle = 2 * math.atan(height / 2 / dist)
    cam.clip_start = 0.05
    sc.camera = co
    extra = [co, wall(-d)]
    if light:
        s = Vector((-d.y, d.x, 0))  # viewer's right
        c = Vector((0, 0, 2.8))
        extra += [
            area(c + d * 7 - s * 5 + Vector((0, 0, 6)), c, 5, 620, (1, 0.985, 0.97)),
            area(c + d * 6 + s * 8 + Vector((0, 0, 1.5)), c, 6, 260, (0.95, 0.97, 1)),
            area(c - d * 4 + s * 6 + Vector((0, 0, 6)), c, 3, 300, (1, 1, 1)),
            area(c - d * 4 - s * 6 + Vector((0, 0, 5)), c, 3, 240, (1, 1, 1)),
        ]
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.image_settings.file_format = "JPEG" if path.endswith("jpg") else "PNG"
    sc.render.image_settings.quality = quality
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for o in extra:
        bpy.data.objects.remove(o)
