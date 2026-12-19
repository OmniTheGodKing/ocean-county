"""Procedural PBR textures for the vehicle models. Pure numpy plus Blender's text, images and BVH; nothing downloaded.

Conventions (kept for every vehicle that reuses this):
- arrays are float32, shape (rows, cols, channels), row 0 = V 0 = the BOTTOM of the image, the way Blender stores pixels
- colour maps are sRGB 0..1, normal maps are OpenGL (green = +V), roughness/metal travel in one image: G = roughness, B = metalness
- text comes from Blender's bundled Inter font (open licence), emboldened with the text object's offset: a heavy geometric sans
- images are written as PNG under assets/vehicles/textures/<model>/ and loaded back, so the glTF exporter embeds those bytes
"""
import bmesh, bpy, math, os
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


# ---------------------------------------------------------------- noise and filters (all wrap around, so they tile)
def fnoise(h, w, beta=2.0, seed=0, cutoff=None):
    """Periodic 1/f^beta noise, unit variance. beta 0 = white grain, 2 = soft clouds."""
    rng = np.random.default_rng(seed)
    f = np.fft.rfft2(rng.standard_normal((h, w)))
    fy = np.fft.fftfreq(h)[:, None]; fx = np.fft.rfftfreq(w)[None, :]
    r = np.sqrt(fx * fx + fy * fy); r[0, 0] = 1
    f *= r ** (-beta / 2)
    if cutoff: f *= np.exp(-(r / cutoff) ** 2)
    f[0, 0] = 0
    n = np.fft.irfft2(f, s=(h, w)); return (n / n.std()).astype(np.float32)


def blur(a, sigma):
    """Gaussian blur, wrapping."""
    if sigma <= 0: return a
    h, w = a.shape[:2]; fy = np.fft.fftfreq(h)[:, None]; fx = np.fft.rfftfreq(w)[None, :]
    k = np.exp(-2 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    if a.ndim == 2: return np.fft.irfft2(np.fft.rfft2(a) * k, s=(h, w)).astype(np.float32)
    return np.stack([blur(a[..., i], sigma) for i in range(a.shape[2])], -1)


def smooth(t, a, b):
    t = np.clip((t - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def normal_map(height, mm_u, mm_v, wrap_u=True):
    """OpenGL normal map from a height field in mm; mm_u / mm_v = mm per texel across / up the image."""
    p = np.pad(height, ((1, 1), (0, 0)), mode="edge")
    dy = (p[2:] - p[:-2]) / (2 * mm_v)
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * mm_u) if wrap_u else np.gradient(height, axis=1) / mm_u
    n = np.stack([-dx, -dy, np.ones_like(height)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return (n * .5 + .5).astype(np.float32)


def dilate(arrs, mask, n=8):
    """Grow covered texels outward n pixels (padding against mip and filter bleed). Changes arrs in place; returns the grown mask."""
    mask = mask.copy()
    for _ in range(n):
        if mask.all(): break
        acc = [np.zeros_like(a) for a in arrs]; cnt = np.zeros(mask.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            m = np.roll(np.roll(mask, dy, 0), dx, 1)
            for a, s in zip(arrs, acc): s += np.roll(np.roll(a, dy, 0), dx, 1) * (m[..., None] if a.ndim == 3 else m)
            cnt += m
        grow = (~mask) & (cnt > 0)
        for a, s in zip(arrs, acc): a[grow] = (s / np.maximum(cnt, 1)[..., None] if a.ndim == 3 else s / np.maximum(cnt, 1))[grow]
        mask |= grow
    return mask


# ---------------------------------------------------------------- polygon filling
def fill(segs, h, w, ss=3):
    """Fill closed outlines given as DIRECTED segments (m, 2, 2) in pixel coordinates (x right, y up), nonzero winding rule, so overlapping
    contours (font glyphs) merge and holes must run the opposite way (poly_segs(outer, holes=...)). Returns coverage 0..1."""
    segs = np.asarray(segs, np.float64) * ss; H, W = h * ss, w * ss
    xa, ya, xb, yb = segs[:, 0, 0], segs[:, 0, 1], segs[:, 1, 0], segs[:, 1, 1]
    keep = ya != yb; xa, ya, xb, yb = xa[keep], ya[keep], xb[keep], yb[keep]; sgn = np.where(yb > ya, 1, -1).astype(np.int32)
    lo, hi = np.minimum(ya, yb), np.maximum(ya, yb)
    r0 = np.ceil(lo - .5).astype(np.int64); r1 = np.ceil(hi - .5).astype(np.int64); cnt = np.maximum(r1 - r0, 0)
    idx = np.repeat(np.arange(len(xa)), cnt)
    rows = r0[idx] + np.arange(cnt.sum()) - np.repeat(np.cumsum(cnt) - cnt, cnt)
    x = xa[idx] + (rows + .5 - ya[idx]) / (yb[idx] - ya[idx]) * (xb[idx] - xa[idx])
    col = np.ceil(x - .5).astype(np.int64); ok = (rows >= 0) & (rows < H)
    acc = np.zeros((H, W + 1), np.int32); np.add.at(acc, (rows[ok], np.clip(col[ok], 0, W)), sgn[idx][ok])
    m = (np.cumsum(acc, 1)[:, :W] != 0).astype(np.float32)
    return m.reshape(h, ss, w, ss).mean((1, 3))


def poly_segs(*polys, holes=()):
    """Closed polygons (n,2) -> directed segments; holes run the other way."""
    out = []
    for p, h in [(p, False) for p in polys] + [(p, True) for p in holes]:
        p = np.asarray(p, float)[::-1 if h else 1]; out.append(np.stack([p, np.roll(p, -1, 0)], 1))
    return np.concatenate(out)


def circle(cx, cy, r, n=96): a = np.linspace(0, 2 * np.pi, n, endpoint=False); return np.stack([cx + r * np.cos(a), cy + r * np.sin(a)], -1)


def star(cx, cy, r, inner=.40, rot=0.0):
    a = np.pi / 2 + rot + np.arange(10) * np.pi / 5; rr = np.where(np.arange(10) % 2 == 0, r, r * inner)
    return np.stack([cx + rr * np.cos(a), cy + rr * np.sin(a)], -1)


def subdivide(segs, step):
    """Split segments so none is longer than step (needed before bending them)."""
    segs = np.asarray(segs, float); L = np.linalg.norm(segs[:, 1] - segs[:, 0], axis=1); n = np.maximum(np.ceil(L / step).astype(int), 1)
    t = np.concatenate([np.arange(k) / k for k in n]); i = np.repeat(np.arange(len(segs)), n); k = np.repeat(n, n)
    a = segs[i, 0] + (segs[i, 1] - segs[i, 0]) * t[:, None]; b = segs[i, 0] + (segs[i, 1] - segs[i, 0]) * (t + 1 / k)[:, None]
    return np.stack([a, b], 1)


# ---------------------------------------------------------------- text
_FONT = []
CAP = []


FONT_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts", "Montserrat-Black.ttf")      # OFL, see fonts/README.txt


def _font():
    if not _FONT:
        try: _FONT.append(bpy.data.fonts.load(FONT_FILE))
        except Exception as e: print("font not loaded, using Blender default:", e); _FONT.append(None)
    return _FONT[0]


def _outline(text, bold):
    c = bpy.data.curves.new("txt", "FONT"); c.body = text; c.size = 1; c.resolution_u = 10; c.offset = bold; c.space_character = 1.0
    if _font(): c.font = _font()
    o = bpy.data.objects.new("txt", c); bpy.context.scene.collection.objects.link(o)
    me = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); b = bmesh.new(); b.from_mesh(me); b.verts.ensure_lookup_table()
    islands, seen = [], set()
    for f in b.faces:                                       # connected pieces = letters (and the dots of i)
        if f in seen: continue
        stack, part = [f], []; seen.add(f)
        while stack:
            g = stack.pop(); part.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h not in seen: seen.add(h); stack.append(h)
        segs = []                                           # every loop edge, directed with the face, flipped so all faces run counter-clockwise: shared edges cancel
        for g in part:
            ls = [l.vert.co[:2] for l in g.loops]; ls = ls[::-1] if g.normal.z < 0 else ls
            segs += [[ls[k], ls[(k + 1) % len(ls)]] for k in range(len(ls))]
        islands.append(np.array(segs, float))
    b.free(); bpy.data.objects.remove(o); bpy.data.curves.remove(c)
    return [s for s in islands if len(s)]


def glyphs(text, bold=.045, tracking=0.0):
    """Letters of text as outlines in cap-height units (cap height 1, baseline 0, starting at x 0).
    Returns list of dicts {segs, x0, x1}, ordered left to right, plus the total width."""
    if not CAP:
        h = np.concatenate(_outline("H", 0)); CAP.append(h[..., 1].max() - h[..., 1].min())
    isl = _outline(text, bold); items = sorted(({"segs": s / CAP[0], "x0": s[..., 0].min() / CAP[0], "x1": s[..., 0].max() / CAP[0]} for s in isl), key=lambda d: d["x0"])
    out = []
    for it in items:                                        # dots and accents sit inside their letter
        for o in out:
            if it["x0"] >= o["x0"] - .02 and it["x1"] <= o["x1"] + .02:
                o["segs"] = np.concatenate([o["segs"], it["segs"]]); break
        else: out.append(it)
    if tracking:
        for k, it in enumerate(out): it["segs"] = it["segs"] + np.array([k * tracking, 0.0]); it["x0"] += k * tracking; it["x1"] += k * tracking
    return out, max(it["x1"] for it in out)


def text_segs(text, height, x=0.0, y=0.0, bold=.045, tracking=0.0, align="left", stretch=1.0):
    """Outlines of a line of text, `height` px tall caps, left/center/right of x, baseline at y."""
    gl, w = glyphs(text, bold, tracking); w *= height * stretch
    ox = x - (w / 2 if align == "center" else w if align == "right" else 0)
    segs = np.concatenate([g["segs"] for g in gl]) * np.array([height * stretch, height]) + np.array([ox, y])
    return segs, w, [(ox + g["x0"] * height * stretch, ox + g["x1"] * height * stretch) for g in gl]


# ---------------------------------------------------------------- images and materials
def save_image(path, arr, srgb):
    """Write float array (rows bottom first) as PNG and load it back. Returns the bpy image."""
    h, w, c = arr.shape; rgba = np.ones((h, w, 4), np.float32); rgba[..., :c] = np.clip(arr, 0, 1)
    name = os.path.basename(path); old = bpy.data.images.get(name)
    if old: bpy.data.images.remove(old)
    img = bpy.data.images.new(name, w, h, alpha=c == 4, float_buffer=False); img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
    img.pixels.foreach_set(rgba.ravel()); os.makedirs(os.path.dirname(path), exist_ok=True)
    img.filepath_raw = path; img.file_format = "PNG"; img.save(); bpy.data.images.remove(img)
    img = bpy.data.images.load(path); img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"; return img


def pbr_material(name, color, mr, normal=None, alpha=None, tint=(1, 1, 1)):
    """Principled material wired the way the glTF exporter reads it: base colour image, metallicRoughness image (G, B), normal image."""
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); b = nt.nodes.new("ShaderNodeBsdfPrincipled"); nt.links.new(b.outputs[0], out.inputs[0])
    def tex(img, loc):
        n = nt.nodes.new("ShaderNodeTexImage"); n.image = img; n.location = loc; n.interpolation = "Linear"; n.extension = "REPEAT"; return n
    c = tex(color, (-600, 300)); nt.links.new(c.outputs["Color"], b.inputs["Base Color"])
    if alpha: nt.links.new(c.outputs["Alpha"], b.inputs["Alpha"])
    r = tex(mr, (-600, 0)); s = nt.nodes.new("ShaderNodeSeparateColor"); nt.links.new(r.outputs["Color"], s.inputs[0])
    nt.links.new(s.outputs["Green"], b.inputs["Roughness"]); nt.links.new(s.outputs["Blue"], b.inputs["Metallic"])
    if normal:
        n = tex(normal, (-600, -300)); nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(n.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    m.use_backface_culling = True
    if alpha: m.surface_render_method = "DITHERED"
    return m


def preview_tint(mat, rgb):
    """Render-only: multiply the base colour image (the exported file is already written, so the game still gets white)."""
    nt = mat.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"); l = b.inputs["Base Color"].links[0]; src = l.from_socket
    mx = nt.nodes.new("ShaderNodeMix"); mx.data_type = "RGBA"; mx.blend_type = "MULTIPLY"; mx.inputs[0].default_value = 1; mx.inputs[7].default_value = (*rgb, 1)
    nt.links.new(src, mx.inputs[6]); nt.links.new(mx.outputs[2], b.inputs["Base Color"])


# ---------------------------------------------------------------- rasterising a mesh into texture space
def rasterise(tris_uv, tris_pos, tris_nrm, size):
    """Per-texel 3D position, normal and coverage for triangles laid out in UV (0..1).
    tris_uv (n,3,2), tris_pos (n,3,3), tris_nrm (n,3,3). Returns pos (S,S,3), nrm (S,S,3), mask (S,S) bool."""
    pos = np.zeros((size, size, 3), np.float32); nrm = np.zeros((size, size, 3), np.float32); mask = np.zeros((size, size), bool)
    for uv, P, N in zip(tris_uv, tris_pos, tris_nrm):
        p = uv * size; x0, x1 = int(np.floor(p[:, 0].min() - .5)), int(np.ceil(p[:, 0].max() + .5)); y0, y1 = int(np.floor(p[:, 1].min() - .5)), int(np.ceil(p[:, 1].max() + .5))
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, size - 1), min(y1, size - 1)
        if x1 < x0 or y1 < y0: continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
        d = (p[1, 1] - p[2, 1]) * (p[0, 0] - p[2, 0]) + (p[2, 0] - p[1, 0]) * (p[0, 1] - p[2, 1])
        if abs(d) < 1e-9: continue
        a = ((p[1, 1] - p[2, 1]) * (gx - p[2, 0]) + (p[2, 0] - p[1, 0]) * (gy - p[2, 1])) / d
        b = ((p[2, 1] - p[0, 1]) * (gx - p[2, 0]) + (p[0, 0] - p[2, 0]) * (gy - p[2, 1])) / d; c = 1 - a - b
        e = -.02; ins = (a >= e) & (b >= e) & (c >= e)
        if not ins.any(): continue
        a, b, c = [np.clip(t, 0, 1)[ins] for t in (a, b, c)]; s = a + b + c; a, b, c = a / s, b / s, c / s
        yy, xx = np.nonzero(ins); yy += y0; xx += x0
        pos[yy, xx] = a[:, None] * P[0] + b[:, None] * P[1] + c[:, None] * P[2]; n = a[:, None] * N[0] + b[:, None] * N[1] + c[:, None] * N[2]
        nrm[yy, xx] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9); mask[yy, xx] = True
    return pos, nrm, mask


def occlusion(tree, pos, nrm, mask, dist, rays=10, seed=1, bias=.004):
    """Ambient occlusion per covered texel: 1 = open, 0 = shut in. Cosine-weighted rays, distance in scene units."""
    rng = np.random.default_rng(seed); ys, xs = np.nonzero(mask); P = pos[ys, xs].astype(float); N = nrm[ys, xs].astype(float)
    up = np.where(np.abs(N[:, 2:3]) < .9, np.array([[0, 0, 1.0]]), np.array([[1.0, 0, 0]])); T = np.cross(N, up); T /= np.linalg.norm(T, axis=1, keepdims=True); B = np.cross(N, T)
    hit = np.zeros(len(P), np.float32)
    for k in range(rays):                                   # stratified over the hemisphere, rotated per texel
        u = (k + rng.random(len(P))) / rays; ph = rng.random(len(P)) * 2 * np.pi; r = np.sqrt(u); z = np.sqrt(1 - u)
        D = (T * (r * np.cos(ph))[:, None] + B * (r * np.sin(ph))[:, None] + N * z[:, None])
        for i in range(len(P)):
            if tree.ray_cast(Vector(P[i] + N[i] * bias), Vector(D[i]), dist)[0] is not None: hit[i] += 1
    out = np.ones(mask.shape, np.float32); out[ys, xs] = 1 - hit / rays; return out


def scene_tree(objs):
    """BVH of the evaluated, world-space triangles of the objects."""
    dg = bpy.context.evaluated_depsgraph_get(); V, F = [], []
    for o in objs:
        me = o.evaluated_get(dg).to_mesh(); me.calc_loop_triangles(); base = len(V)
        V += [tuple(o.matrix_world @ v.co) for v in me.vertices]; F += [tuple(base + i for i in t.vertices) for t in me.loop_triangles]
    return BVHTree.FromPolygons(V, F)


def mesh_triangles(obj, uv_name="UVMap"):
    """World-space triangle arrays (uv, position, normal) of an object with a UV layer."""
    me = obj.data; me.calc_loop_triangles(); uv = me.uv_layers[uv_name].data; M = obj.matrix_world; R = M.to_3x3()
    U, P, N = [], [], []
    for t in me.loop_triangles:
        U.append([uv[l].uv[:] for l in t.loops]); P.append([(M @ me.vertices[v].co)[:] for v in t.vertices]); N.append([(R @ Vector(t.split_normals[i]))[:] for i in range(3)])
    return np.array(U), np.array(P), np.array(N)
