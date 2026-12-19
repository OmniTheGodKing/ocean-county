"""Classic clothing templates (585 x 559) with the cloth look baked in.

The garment is modeled as unrolled relief: every panel is a dense mesh with real seams, hems, pockets, collar and
creases. Cycles lights that relief with soft sky light and a gentle top light, and the result is multiplied into the
cloth color. Panels wrap round the limb (the relief is periodic in x), so folds carry over the corners.

Units are template pixels. Right limb strips run L, B, R, F like the template. The left limb runs F, L, B, R, which
is the same strip mirrored, so it is built right handed with another seed and flipped.
"""
import math
import os

import bpy
import numpy as np

import uni_lib as U

K = 5  # relief samples per template pixel
PAD = 14  # extra pixels around a panel so light is right at its edges
TW, TH = 585, 559


# ---------------------------------------------------------------- relief
class Relief:
    def __init__(self, w, h, seed, wrap=True):
        self.w, self.h, self.wrap = w, h, wrap
        self.rng = np.random.default_rng(seed)
        self.x, self.y = np.meshgrid((np.arange((w + 2 * PAD) * K) + 0.5) / K - PAD, (np.arange((h + 2 * PAD) * K) + 0.5) / K - PAD)
        self.z = np.zeros_like(self.x)
        self.tint = np.ones_like(self.x)  # cloth color multiplier

    def dx(self, x0):
        d = self.x - x0
        return (d + self.w / 2) % self.w - self.w / 2 if self.wrap else d

    def waves(self, amp, sx, sy, n=14):
        """Broad soft undulation, periodic in x."""
        for _ in range(n):
            kx = round(self.rng.normal(0, self.w / sx)) / self.w
            ky = self.rng.normal(0, 1 / sy)
            self.z += amp / math.sqrt(n) * np.sin(2 * math.pi * (kx * self.x + ky * self.y) + self.rng.uniform(0, 6.28))

    def crease(self, x0, y0, x1, y1, w, amp, bend=0.0):
        """One soft fold: a ridge with a shallow trough on its lower side, fading at both ends."""
        mx, my = (x0 + x1) / 2, (y0 + y1) / 2
        lx, ly = x1 - x0, y1 - y0
        L = math.hypot(lx, ly)
        tx, ty = lx / L, ly / L
        px, py = self.dx(mx), self.y - my
        s = px * tx + py * ty
        d = -px * ty + py * tx - bend * (1 - (2 * s / L) ** 2)
        fade = np.clip(1 - (2 * np.abs(s) / L) ** 2.4, 0, 1)
        ww = w * (0.55 + 0.45 * fade)
        self.z += amp * fade * (np.exp(-((d / ww) ** 2)) - 0.55 * np.exp(-(((d - 1.7 * ww) / (1.3 * ww)) ** 2)))

    def raise_(self, mask, h):
        self.z += mask * h

    def box(self, x0, y0, x1, y1, r=1.0, soft=0.5):
        """Mask of a rounded box with a soft edge."""
        cx, cy, hx, hy = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
        qx, qy = np.abs(self.dx(cx)) - hx, np.abs(self.y - cy) - hy
        d = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r
        return 1 / (1 + np.exp(np.clip(d / (soft * 0.3), -40, 40)))

    def line(self, pts, w, amp):
        """Seam: negative amp sinks, positive raises."""
        d = np.full_like(self.x, 1e9)
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            px, py = self.dx(x0), self.y - y0
            lx, ly = x1 - x0, y1 - y0
            t = np.clip((px * lx + py * ly) / (lx * lx + ly * ly), 0, 1)
            d = np.minimum(d, np.hypot(px - t * lx, py - t * ly))
        self.z += amp * np.exp(-((d / w) ** 2))
        return d

    def stitches(self, pts, light=1.35, w=0.3, step=2.4):
        """Dashed thread: a hair raised and lighter than the cloth."""
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            L = math.hypot(x1 - x0, y1 - y0)
            tx, ty = (x1 - x0) / L, (y1 - y0) / L
            px, py = self.dx(x0), self.y - y0
            s, d = px * tx + py * ty, np.abs(-px * ty + py * tx)
            on = np.exp(-((d / w) ** 2)) * (s > 0) * (s < L) * np.clip(1.6 * np.sin(s / step * 2 * math.pi) + 0.7, 0, 1)
            self.z += 0.16 * on
            self.tint += (light - 1) * on

    def button(self, x, y, r):
        d = np.hypot(self.dx(x), self.y - y)
        self.z += 0.7 / (1 + np.exp(np.clip((d - r) / 0.1, -40, 40))) - 0.3 * np.exp(-(((d - r * 0.45) / 0.35) ** 2))
        self.tint *= 1 + 0.5 / (1 + np.exp(np.clip((d - r) / 0.1, -40, 40)))

    def light(self, depth=1.7):
        """Render the relief from straight above. Returns (shade, tint) at template resolution."""
        ny, nx = self.z.shape
        co = np.stack([self.x, -self.y, self.z * depth], -1).reshape(-1, 3).astype(np.float32)
        i = np.arange(ny * nx).reshape(ny, nx)
        quads = np.stack([i[1:, :-1], i[1:, 1:], i[:-1, 1:], i[:-1, :-1]], -1).reshape(-1, 4)
        me = bpy.data.meshes.new("relief")
        me.vertices.add(len(co))
        me.vertices.foreach_set("co", co.ravel())
        me.loops.add(quads.size)
        me.loops.foreach_set("vertex_index", quads.ravel().astype(np.int32))
        me.polygons.add(len(quads))
        me.polygons.foreach_set("loop_start", (np.arange(len(quads)) * 4).astype(np.int32))
        me.polygons.foreach_set("use_smooth", np.ones(len(quads), bool))
        me.update()
        o = bpy.data.objects.new("relief", me)
        sc = bpy.context.scene
        sc.collection.objects.link(o)
        m = bpy.data.materials.new("relief")
        m.use_nodes = True
        b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = (0.25, 0.25, 0.25, 1)
        b.inputs["Roughness"].default_value = 1
        b.inputs["Specular IOR Level"].default_value = 0
        me.materials.append(m)
        cam = bpy.data.cameras.new("c")
        cam.type = "ORTHO"
        cam.ortho_scale = max(self.w, self.h)
        cam.clip_end = 500
        c = bpy.data.objects.new("c", cam)
        c.location = (self.w / 2, -self.h / 2, 100)
        sc.collection.objects.link(c)
        sc.camera = c
        sun = bpy.data.lights.new("s", "SUN")
        sun.energy = 1.9
        sun.angle = math.radians(50)
        s = bpy.data.objects.new("s", sun)
        s.rotation_euler = (math.radians(-52), 0, 0)  # light comes from the top of the template
        sc.collection.objects.link(s)
        w = sc.world or bpy.data.worlds.new("w")
        sc.world = w
        w.use_nodes = True
        bg = next(x for x in w.node_tree.nodes if x.type == "BACKGROUND")
        bg.inputs[0].default_value = (1, 1, 1, 1)
        bg.inputs[1].default_value = 1.0
        q = 4
        sc.render.resolution_x, sc.render.resolution_y = self.w * q, self.h * q
        sc.render.resolution_percentage = 100
        sc.cycles.samples = 96
        sc.cycles.use_denoising = True
        sc.view_settings.view_transform = "Raw"
        sc.render.image_settings.file_format = "OPEN_EXR"
        path = os.path.join(bpy.app.tempdir, "relief.exr")
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)
        im = bpy.data.images.load(path)
        a = U.px(im)[::-1, :, 0].copy()
        bpy.data.images.remove(im)
        for x in (o, c, s):
            bpy.data.objects.remove(x)
        bpy.data.meshes.remove(me)
        print("cloth panel", self.w, self.h, __import__("time").strftime("%H:%M:%S"))
        a = a.reshape(self.h, q, self.w, q).mean((1, 3))
        t = self.tint[PAD * K : -PAD * K, PAD * K : -PAD * K].reshape(self.h, K, self.w, K).mean((1, 3))
        return a / np.median(a), t


def weave(shape, rng):
    """Fine cloth grain at template resolution: twill diagonal plus thread noise."""
    y, x = np.mgrid[: shape[0], : shape[1]]
    tw = 0.5 + 0.5 * np.sin((x + y) * math.pi * 2 / 3.0)
    n = rng.normal(0, 1, shape)
    n2 = (n + np.roll(n, 1, 0) + np.roll(n, 1, 1)) / 3
    return 1 + 0.07 * (tw - 0.5) + 0.05 * n2


class Template:
    def __init__(self, color):
        self.c = np.array(color)
        self.rgb = np.ones((TH, TW, 3)) * self.c
        self.a = np.zeros((TH, TW))
        self.rng = np.random.default_rng(5)

    def put(self, x, y, shade, tint, gamma=1.0, rows=None, gain=1.0):
        """Paste a panel with a one pixel bleed. rows=(first, last) keeps only those panel rows opaque."""
        h, w = shade.shape
        v = np.clip(shade, 0.15, 2.4) ** gamma * tint * weave(shade.shape, self.rng) * gain
        v = np.pad(v, 1, mode="edge")
        a = np.ones((h, w))
        if rows:
            a[:] = 0
            a[rows[0] : rows[1]] = 1
        a = np.pad(a, 1, mode="edge")
        ys, xs = slice(max(0, y - 1), min(TH, y + h + 1)), slice(max(0, x - 1), min(TW, x + w + 1))
        oy, ox = ys.start - (y - 1), xs.start - (x - 1)
        v = v[oy : oy + ys.stop - ys.start, ox : ox + xs.stop - xs.start]
        a = a[oy : oy + v.shape[0], ox : ox + v.shape[1]]
        self.rgb[ys, xs] = self.c * v[..., None]
        self.a[ys, xs] = a

    def save(self, path):
        U.save_png(self.rgb[::-1], path, linear_in=True, alpha=self.a[::-1])
        print("cloth saved", path)


# rows of the limb strips (0 at template row 355)
def leg_row(z):
    return float(np.interp(z, [0, 0.3, 1.178, 2.1875], [128, 112, 62.5, 0]))


def arm_row(z):
    return float(np.interp(z, [2.0, 2.3, 3.035, 3.953], [128, 112, 62.5, 0]))


def torso_row(z):
    return float(np.interp(z, [2.0, 2.4, 4.0], [128, 95, 0]))


# ---------------------------------------------------------------- trousers
def groove(r, x0, y0, x1, y1, depth, w=0.75):
    """The cloth sinks where a pocket is sewn down, which is what draws its outline."""
    o = w * 0.8
    r.line([(x0 - o, y0 - o), (x1 + o, y0 - o), (x1 + o, y1 + o), (x0 - o, y1 + o), (x0 - o, y0 - o)], w, -depth)
    keep = r.z.copy()
    d = r.line([(x0 + o, y0 + o), (x1 - o, y0 + o), (x1 - o, y1 - o), (x0 + o, y1 - o), (x0 + o, y0 + o)], w, 0.0)
    r.z = keep
    r.tint *= 1 + 0.3 * np.exp(-((d / w) ** 2))  # rubbed edge


def leg_panel(seed):
    """Strip L (inner), B, R (outer), F: 0-64, 64-128, 128-192, 192-256."""
    r = Relief(256, 128, seed)
    g = r.rng
    r.waves(1.3, 46, 60)
    j = lambda s: g.uniform(-s, s)
    # break over the boot: stacked shallow folds round the lower leg
    for x, y, L, sl in ((224, 84, 46, 5), (214, 77, 34, -6), (238, 91, 40, -4), (96, 86, 50, -5), (84, 78, 34, 6), (112, 92, 36, 4), (30, 88, 44, 5), (40, 79, 30, -5), (160, 86, 46, 4), (172, 92, 36, -5), (150, 78, 28, -5)):
        x, y = x + j(4), y + j(1.5)
        r.crease(x - L / 2, y - sl, x + L / 2, y + sl, 2.6 + j(0.5), 1.25 + j(0.25), bend=2.5 + j(1.5))
    # knee: soft at the front, tighter behind
    for x, y, L, sl in ((222, 56, 44, 5), (236, 66, 36, -7), (206, 64, 26, 6)):
        r.crease(x - L / 2, y - sl, x + L / 2, y + sl, 3.4, 0.9, bend=3)
    for x, y, L, sl in ((96, 55, 52, 4), (90, 62, 44, -5), (104, 68, 40, 5), (34, 60, 36, 7)):
        r.crease(x - L / 2, y - sl, x + L / 2, y + sl, 2.8, 1.0, bend=2)
    # pull lines from the crotch
    for x0, y0, x1, y1, a in ((252, 6, 214, 22, 1.1), (254, 14, 222, 38, 1.0), (4, 8, 30, 30, 1.0), (66, 8, 100, 26, 1.1), (66, 18, 92, 44, 0.9), (200, 14, 236, 10, 0.7)):
        r.crease(x0, y0, x1, y1, 2.6, a, bend=j(2))
    # long drape
    for x in (208, 240, 80, 112, 20, 46):
        r.crease(x + j(4), 24 + j(8), x + j(7), 84 + j(6), 5.0, 0.8, bend=j(4))
    # pressed front crease and seams
    r.line([(224, 0), (224, 100)], 0.55, 0.45)
    r.line([(96, 0), (96, 100)], 0.55, 0.35)
    for x in (32, 160):
        r.line([(x, -14), (x, 142)], 0.45, -0.9)
        r.stitches([(x + 1.8, 0), (x + 1.8, 98)], 1.25)
    # knee panel seams
    for a, b in ((194, 254),):
        r.line([(a, 47), (b, 47)], 0.4, -0.45)
        r.line([(a, 74), (b, 74)], 0.4, -0.45)
    # cargo pocket with bellows edge, then the flap
    py0, py1 = leg_row(1.70), leg_row(1.08)
    fy0, fy1 = leg_row(1.75), leg_row(1.53)
    m = r.box(108, py0, 212, py1, 2.0, 0.8)
    r.z = r.z * (1 - 0.55 * m)
    groove(r, 108, py0, 212, py1, 1.1)
    r.raise_(m, 2.6)
    r.line([(110.2, py0 + 10), (110.2, py1 - 2.2), (209.8, py1 - 2.2), (209.8, py0 + 10)], 0.4, -0.55)
    r.stitches([(111.8, py0 + 10), (111.8, py1 - 3.8), (208.2, py1 - 3.8), (208.2, py0 + 10)], 1.3)
    for x in (134, 186):  # corner pleats, where the pocket turns round the leg
        r.line([(x, fy1), (x, py1 - 3)], 0.5, -0.4)
    r.crease(122, 56, 150, 62, 2.4, 0.6, 1)
    r.crease(168, 60, 200, 53, 2.6, 0.6, 1)
    f = r.box(106.5, fy0, 213.5, fy1, 1.4, 0.7)
    groove(r, 106.5, fy0, 213.5, fy1, 1.2)
    r.raise_(f, 2.2)
    r.stitches([(109, fy0 + 1.6), (211, fy0 + 1.6)], 1.3)
    r.stitches([(108.4, fy0 + 1), (108.4, fy1 - 1.6), (211.6, fy1 - 1.6), (211.6, fy0 + 1)], 1.3)
    # hem band
    hy0, hy1 = leg_row(0.56), leg_row(0.3)
    h = r.box(-200, hy0, 600, hy1, 0.5, 0.6) if False else 1 / (1 + np.exp(np.clip((hy0 - r.y) / 0.16, -40, 40))) / (1 + np.exp(np.clip((r.y - hy1) / 0.16, -40, 40)))
    r.z *= 1 - 0.5 * h
    r.raise_(h, 1.3)
    r.stitches([(0, hy0 + 1.4), (255.9, hy0 + 1.4)], 1.3)
    return r


def torso_panel(kind, seed):
    """Strip R, F, L, B: 0-64, 64-192, 192-256, 256-384."""
    r = Relief(384, 128, seed)
    g = r.rng
    j = lambda s: g.uniform(-s, s)
    r.waves(1.0, 60, 50)
    if kind == "pants":
        y0 = torso_row(2.36)
        band = 1 / (1 + np.exp(np.clip((y0 - r.y) / 0.16, -40, 40))) / (1 + np.exp(np.clip((r.y - y0 - 12) / 0.16, -40, 40)))
        r.raise_(band, 1.2)
        r.stitches([(0, y0 + 10.5), (383.9, y0 + 10.5)], 1.3)
        r.line([(128, y0 + 12), (128, 142)], 0.5, -0.9)
        r.stitches([(136, y0 + 12), (136, 122), (128, 127)], 1.3)
        r.line([(320, y0 + 12), (320, 142)], 0.5, -0.9)
        for s in (-1, 1):
            r.line([(128 + s * 34, y0 + 12), (128 + s * 58, 130)], 0.5, -1.0)
        return r
    # shirt: placket, collar, chest pockets, yoke
    for x in (70, 186, 262, 378):
        for k in range(3):
            y = 30 + 22 * k + j(6)
            s = 1 if x in (70, 262) else -1
            r.crease(x, y, x + s * (30 + j(8)), y + 12 + j(6), 2.8, 1.0 + j(0.2), bend=j(3))
    for x in (12, 32, 52, 204, 224, 244):
        r.crease(x + j(4), 20 + j(6), x + j(8), 84 + j(8), 3.4, 1.0, bend=j(4))
    for x, y in ((24, 30), (42, 46), (216, 30), (234, 46), (30, 66), (228, 66)):
        r.crease(x - 18, y, x + 18, y + 8 + j(4), 2.6, 0.9, bend=2)
    for x in (290, 320, 350):
        r.crease(x + j(6), 30, x + j(10), 88, 4.5, 0.9, bend=j(5))
    p = r.box(121, -20, 135, 99, 0.6, 0.6)
    r.z *= 1 - 0.5 * p
    r.raise_(p, 1.1)
    r.stitches([(122.6, 0), (122.6, 95)], 1.35)
    r.stitches([(133.4, 0), (133.4, 95)], 1.35)
    for y in (10, 24, 38, 52, 66, 80):
        r.button(128, y, 1.7)
    for s in (-1, 1):
        a, b = sorted((128 + s * 14, 128 + s * 48))
        m = r.box(a, 30, b, 64, 1.6, 0.7)
        r.z *= 1 - 0.5 * m
        r.raise_(m, 1.1)
        r.stitches([(a + 1.6, 40), (a + 1.6, 62.4), (b - 1.6, 62.4), (b - 1.6, 40)], 1.3)
        f = r.box(a - 1, 28, b + 1, 41, 1.6, 0.7)
        r.raise_(f, 1.1)
        r.stitches([(a + 0.6, 29.6), (b - 0.6, 29.6)], 1.3)
        r.stitches([(a + 0.6, 39.4), (b - 0.6, 39.4)], 1.3)
        r.button((a + b) / 2, 36.5, 1.5)
        # collar points
        c = r.box(*sorted((128 + s * 6, 128 + s * 28)), 11, 0, 0) if False else None
        u = (r.dx(128) * s - 5) / 25.0
        edge = 17 - 13 * np.clip(u, 0, 1.2) ** 1.0
        m = 1 / (1 + np.exp(np.clip(-(u * 25) / 0.16, -40, 40))) / (1 + np.exp(np.clip((r.y - edge) / 0.2, -40, 40)))
        r.raise_(m, 1.6)
    # back yoke and centre pleat
    r.line([(256, 17), (384, 17)], 0.45, -0.8)
    r.stitches([(257, 18.6), (383, 18.6)], 1.3)
    for x in (314, 326):
        r.line([(x, 18), (x, 95)], 0.6, -0.8)
    for x in (32, 224):
        r.line([(x, 0), (x, 98)], 0.45, -0.8)
    return r


def sleeve_panel(seed):
    """Strip L (torso side), B, R (outer), F."""
    r = Relief(256, 128, seed)
    g = r.rng
    j = lambda s: g.uniform(-s, s)
    r.waves(1.2, 50, 44)
    # folds fan out from the armpit and hang from the shoulder corner
    for x0, y0, x1, y1, a in ((254, 22, 214, 34, 1.15), (255, 30, 222, 47, 1.0), (252, 14, 206, 19, 0.8), (66, 22, 108, 35, 1.15), (65, 31, 98, 47, 1.0), (68, 13, 112, 18, 0.8), (150, 8, 146, 46, 0.7), (176, 10, 182, 44, 0.7), (200, 10, 204, 46, 0.8), (118, 10, 116, 46, 0.8)):
        r.crease(x0 + j(2), y0 + j(2), x1 + j(4), y1 + j(3), 3.0, a, bend=j(3))
    for x, y, L in ((224, 50, 36), (96, 50, 38), (160, 49, 30)):
        r.crease(x - L / 2 + j(4), y - 2, x + L / 2, y + 2, 2.4, 0.8, bend=2)
    r.line([(32, 0), (32, 70)], 0.45, -0.8)
    # armhole seam close to the torso
    for x in (251.5, 68.5):
        r.line([(x, 0), (x, 40)], 0.5, -0.8)
    # hem
    y0, y1 = arm_row(3.21), arm_row(3.03)
    h = 1 / (1 + np.exp(np.clip((y0 - r.y) / 0.16, -40, 40)))
    r.z *= 1 - 0.5 * h
    r.raise_(h, 1.3)
    r.stitches([(0, y0 + 1.5), (255.9, y0 + 1.5)], 1.35)
    return r


def flat_panel(w, h, seed, detail=None):
    r = Relief(w, h, seed, wrap=False)
    r.waves(0.7, 40, 40)
    if detail:
        detail(r)
    return r


def make(C, out):
    os.makedirs(out, exist_ok=True)
    print("cloth device", U.cycles())

    def limb(T, build, seed, **kw):
        for left in (False, True):
            s, t = build(seed + left).light()
            if left:
                s, t = s[:, ::-1], t[:, ::-1]
            xs = (308, 374, 440, 506) if left else (19, 85, 151, 217)
            for i, x in enumerate(xs):
                T.put(x, 355, s[:, i * 64 : i * 64 + 64], t[:, i * 64 : i * 64 + 64], **kw)

    def torso(T, kind, seed, **kw):
        s, t = torso_panel(kind, seed).light()
        for x, a, b in ((165, 0, 64), (231, 64, 192), (361, 192, 256), (427, 256, 384)):
            T.put(x, 74, s[:, a:b], t[:, a:b], **kw)

    def flat(T, x, y, w, h, seed, detail=None, **kw):
        s, t = flat_panel(w, h, seed, detail).light()
        T.put(x, y, s, t, **kw)

    # trousers
    c = U.srgb(C["pants"]["lift"] if "lift" in C["pants"] else C["pants"]["color"])
    T = Template(c)
    g = C["pants"].get("contrast", 1.25)
    limb(T, leg_panel, 11, gamma=g)
    torso(T, "pants", 21, gamma=g)
    for i, (x, y, w) in enumerate(((231, 8, 128), (231, 204, 128), (217, 289, 64), (217, 485, 64), (308, 289, 64), (308, 485, 64))):
        flat(T, x, y, w, 64, 40 + i, gamma=g)
    T.save(os.path.join(out, "pants.png"))

    # shirt: ends at the belt and at the sleeve hem, trousers and skin show through below
    T = Template(U.srgb(C["shirt"]["color"]))
    g = C["shirt"].get("contrast", 1.2)
    limb(T, sleeve_panel, 61, gamma=g, rows=(0, int(round(arm_row(3.035)))))
    torso(T, "shirt", 71, gamma=g, rows=(0, int(round(torso_row(2.45)))))

    def top(r):  # shoulder seams
        for s in (-1, 1):
            r.line([(64 + s * 22, 22), (64 + s * 64, 26)], 0.5, -0.8)

    flat(T, 231, 8, 128, 64, 80, top, gamma=g)
    for i, (x, seam) in enumerate(((217, 60.5), (308, 3.5))):
        flat(T, x, 289, 64, 64, 81 + i, lambda r, q=seam: r.line([(q, 0), (q, 64)], 0.5, -0.9), gamma=g)
    T.save(os.path.join(out, "shirt.png"))
