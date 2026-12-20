"""Police uniform gear as low poly game pieces plus high poly sources for baking.

Every function takes the agency config C (see gpd_officer.py), so color, lettering and emblem are parameters.
FRONT, BACK and RIGHT are frames through the middle of the body: n is the distance from the body's center line,
a is the viewer's right and b is height above the ground. So on FRONT, a = -0.4 is the officer's right chest.
"""
import math

import numpy as np

from uni_lib import *  # noqa: F401,F403

FRONT, BACK, RIGHT = frame((0, 0, 0), 0), frame((0, 0, 0), 180), frame((0, 0, 0), 90)


def make_materials(C):
    M = {}
    c = C["carrier"]
    M["cordura"] = material("cordura", srgb(c["cordura"]), 0.78, kind="cordura", edge=0.9)
    M["web"] = material("web", srgb(c["webbing"]), 0.66, kind="web", edge=1.0)
    M["thread"] = material("thread", srgb(c["thread"]), 0.8, kind="flat")
    M["panel"] = material("panel", srgb(c["panel"]), 0.85, kind="cordura", bump=0.6)
    M["letters"] = material("letters", srgb(c["letters"]), 0.55, kind="flat", var=0.0, edge=0.0)
    b = C["belt"]
    M["belt"] = material("belt", srgb(b["belt"]), 0.4, kind="plastic", bump=0.8)
    M["leather"] = material("leather", srgb(b["leather"]), 0.3, kind="plastic", bump=0.7, edge=1.3)
    M["polymer"] = material("polymer", srgb(b["polymer"]), 0.35, kind="plastic", bump=0.6, edge=1.4)
    M["gun"] = material("gun", srgb(b["gun"]), 0.2, metal=0.0, kind="plastic", bump=0.2, edge=1.8)
    M["slide"] = material("slide", srgb(b.get("slide", "#16171A")), 0.6, metal=0.25, kind="metal", bump=0.3, var=0.05, edge=0.7)
    M["frame"] = material("frame", srgb(b.get("frame", "#2A2C31")), 0.62, kind="plastic", bump=0.4, var=0.05, edge=0.9)
    M["grip_tex"] = material("grip_tex", srgb(b.get("frame", "#2A2C31")), 0.8, kind="plastic", bump=4.0, var=0.05, edge=0.5)
    M["shell"] = material("shell", srgb(b.get("shell", "#0F1012")), 0.45, kind="plastic", bump=1.8, var=0.07, edge=1.2)
    M["mag"] = material("mag", srgb("#33353B"), 0.5, kind="plastic", bump=0.6, var=0.05, edge=1.0)
    M["grip"] = material("grip", srgb(b["polymer"]), 0.42, kind="plastic", bump=2.0, edge=1.2)
    M["case"] = material("case", srgb("#2B2D32"), 0.45, kind="plastic", bump=0.8, edge=1.2)
    M["record"] = material("record", srgb("#D8242A"), 0.3, kind="flat", var=0, edge=0)
    M["pit"] = material("pit", srgb("#060607"), 0.9, kind="flat")
    M["yellow"] = material("yellow", srgb("#FFD516"), 0.42, kind="plastic", bump=0.5, var=0.08, edge=0.15)
    M["steel"] = material("steel", srgb("#B9BCC2"), 0.28, metal=1.0, kind="metal", var=0.1)
    M["steel_dark"] = material("steel_dark", srgb("#6E7076"), 0.3, metal=0.8, kind="metal", var=0.1)
    M["glass"] = material("glass", srgb("#11172B"), 0.08, kind="flat", edge=0)
    M["bulb"] = material("bulb", srgb("#DDE3EA"), 0.12, kind="flat", edge=0)
    e = C["emblem"]
    M["metal"] = material("badge_metal", srgb(e["metal"]), 0.34, metal=0.55, kind="metal", var=0.08, edge=0.35)
    M["metal_dark"] = material("badge_dark", srgb(e["metal_dark"]), 0.45, metal=0.7, kind="metal", var=0.08)
    M["plate"] = material("plate", srgb(e["plate"]), 0.4, metal=0.4, kind="metal", var=0.06, edge=0.2)
    M["enamel"] = material("enamel", srgb(e["field"]), 0.25, kind="flat", var=0.05)
    M["patch_field"] = material("patch_field", srgb(e["field"]), 0.85, kind="twill", var=0.08)
    M["patch_thread"] = material("patch_thread", srgb(e["thread"]), 0.7, kind="twill", bump=0.5, var=0.05, edge=0.2)
    M["shirt"] = material("shirt", srgb(C["shirt"]["color"]), 0.9, kind="twill", var=0.12, edge=0.4)
    M["trouser"] = material("trouser", srgb(C["pants"]["lift"]), 0.9, kind="twill", var=0.12, edge=0.5)
    M["trouser_thread"] = material("trouser_thread", srgb([x * 1.5 for x in C["pants"]["lift"]]), 0.9, kind="flat")
    M["shirt_thread"] = material("shirt_thread", srgb(C["shirt"]["thread"]), 0.9, kind="flat")
    M["button"] = material("button", srgb("#1D1F26"), 0.35, kind="flat")
    M["boot"] = material("boot", srgb(b["boot"]), 0.34, kind="plastic", bump=0.9, edge=1.1)
    M["cap"] = material("cap", srgb(b["boot"]), 0.24, kind="plastic", bump=0.35, edge=0.6)
    M["sole"] = material("sole", srgb(b["sole"]), 0.6, kind="plastic", bump=1.2, edge=1.0)
    M["lace"] = material("lace", srgb(b["lace"]), 0.7, kind="web")
    return M


# ---------------------------------------------------------------- emblem (city shield, bridge, waves)
def shield_outline(a, b, w, h):
    half = [(0, 1), (0.2, 0.9), (0.45, 0.82), (0.7, 0.785), (0.95, 0.775), (0.985, 0.5), (0.95, 0.2), (0.86, -0.1), (0.7, -0.4), (0.47, -0.67), (0.23, -0.87), (0, -1)]
    pts = half + [(-x, y) for x, y in half[-2:0:-1]]
    return [(a + x * w / 2, b + y * h / 2) for x, y in pts][::-1]


def bridge_and_waves(m, a, b, w, h, n, lift, mat, label, font="Montserrat-Bold.ttf", line=0.05):
    """The GPD mark inside a shield that is w x h: letters, arched bridge, three waves."""
    X = lambda u: a + u * w / 2
    Y = lambda v: b + v * h / 2
    t = line * w
    out = [text(m, label, a, Y(0.49), w * 0.56, h * 0.145, n, n + lift, mat, font)]
    deck = [(X(u), Y(0.14 - 0.07 * (abs(u) / 0.84) ** 2)) for u in np.linspace(-0.84, 0.84, 17)]
    out.append(ribbon(m, deck, t * 1.15, n, n + lift * 1.35, mat))
    rail = [(X(u), Y(0.255 - 0.07 * (abs(u) / 0.8) ** 2)) for u in np.linspace(-0.8, 0.8, 17)]
    out.append(ribbon(m, rail, t * 0.45, n, n + lift * 0.8, mat))
    arch = [(X(0.56 * math.cos(s)), Y(-0.2 + 0.3 * math.sin(s))) for s in np.linspace(math.pi * 0.98, math.pi * 0.02, 21)]
    out.append(ribbon(m, arch, t * 1.1, n, n + lift, mat))
    for u in (-0.62, 0.62):
        out.append(ribbon(m, [(X(u), Y(0.12)), (X(u), Y(-0.2))], t * 1.3, n, n + lift * 1.18, mat))
    for v, uu, per in ((-0.34, 0.6, 2.5), (-0.5, 0.46, 2.0), (-0.66, 0.29, 1.5)):
        wv = [(X(u), Y(v + 0.035 * math.sin((u / uu + 1) * math.pi * per))) for u in np.linspace(-uu, uu, 41)]
        out.append(ribbon(m, wv, t, n, n + lift, mat))
    return out


def sleeve_patch(M, C, m, w, h, n0):
    low = prism(m, shield_outline(0, 0, w, h), n0 - 0.02, n0 + 0.022, 0.008, 1)
    hi = [prism(m, shield_outline(0, 0, w, h), n0 - 0.02, n0 + 0.016, 0.004, 2, M["patch_field"])]
    rim = shield_outline(0, 0, w * 0.93, h * 0.935)
    hi.append(ribbon(m, rim, w * 0.075, n0 + 0.008, n0 + 0.026, M["patch_thread"], closed=True, bev=0.006))
    hi += bridge_and_waves(m, 0, -h * 0.01, w * 0.86, h * 0.86, n0 + 0.012, 0.009, M["patch_thread"], C["emblem"]["letters"])
    return low, hi


def chest_badge(M, C, m, w, h, n0):
    def outline(s):
        half = [(0, 1.0), (0.13, 0.9), (0.3, 0.94), (0.46, 0.8), (0.66, 0.82), (0.86, 0.95), (1.0, 0.74), (0.93, 0.52), (0.97, 0.2), (0.9, -0.12), (0.74, -0.42), (0.5, -0.69), (0.25, -0.87), (0, -1)]
        pts = half + [(-x, y) for x, y in half[-2:0:-1]]
        return [(x * w / 2 * s, y * h / 2 * s) for x, y in pts][::-1]

    low = prism(m, outline(1), n0 - 0.02, n0 + 0.035, 0.016, 1)
    hi = [prism(m, outline(1), n0 - 0.02, n0 + 0.03, 0.014, 4, M["metal"])]
    inner = shield_outline(0, -h * 0.01, w * 0.68, h * 0.7)
    hi.append(prism(m, inner, n0 + 0.02, n0 + 0.034, 0.002, 1, M["enamel"]))
    hi.append(ribbon(m, inner, w * 0.035, n0 + 0.024, n0 + 0.042, M["metal"], closed=True, bev=0.004))
    # beaded rim between the edge and the enamel
    o = np.array(outline(0.87))
    d = np.vstack([o, o[:1]])
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(d, axis=0), axis=1))])
    for k in np.linspace(0, s[-1], 46, endpoint=False):
        p = [float(np.interp(k, s, d[:, j])) for j in (0, 1)]
        hi.append(lathe(m @ Matrix.Translation((p[0], p[1], n0 + 0.026)), [(0.0085, 0), (0.007, 0.007), (0, 0.011)], 8, M["metal"]))
    hi += bridge_and_waves(m, 0, -h * 0.015, w * 0.62, h * 0.64, n0 + 0.03, 0.01, M["metal"], C["emblem"]["letters"], line=0.06)
    return low, hi


# A new agency adds its drawing here and names it in its config: emblem=dict(patch="...", badge="...").
# Both take (M, C, frame, width, height, n0) and return (low, [high]).
PATCHES = dict(bridge_shield=sleeve_patch)
BADGES = dict(bridge_shield=chest_badge)


# ---------------------------------------------------------------- carrier
def molle_row(M, m, a, b, n, w, h, pitch=0.19, t=0.02):
    """One webbing strap with its bar tacks."""
    hi = [box(m, a, b, n - 0.01, w, h, t + 0.01, 0.008, 3, M["web"])]
    k = max(1, round(w / pitch))
    for i in range(k + 1):
        x = a - w / 2 + 0.015 + (w - 0.03) * i / k
        hi.append(box(m, x, b, n + t - 0.004, 0.014, h * 0.94, 0.009, 0.003, 1, M["thread"]))
    for s in (-1, 1):
        hi.append(stitch(m, [(a - w / 2 + 0.02, b + s * h * 0.4), (a + w / 2 - 0.02, b + s * h * 0.4)], n + t, M["thread"], h=0.003))
    return hi


def half_outline(pts):
    """Right half (a >= 0, bottom to top to middle) mirrored into a full outline."""
    return pts + [(-x, y) for x, y in pts[::-1] if x > 1e-6]


SHELL_FRONT = half_outline([(0.81, 2.41), (0.86, 2.46), (0.86, 3.05), (0.845, 3.15), (0.805, 3.27), (0.765, 3.42), (0.75, 3.58), (0.755, 3.74), (0.78, 3.88), (0.8, 4.0), (0.43, 4.0), (0.415, 3.9), (0.37, 3.8), (0.29, 3.725), (0.17, 3.675), (0.0, 3.66)])
SHELL_BACK = half_outline([(0.85, 2.41), (0.9, 2.46), (0.9, 3.06), (0.88, 3.18), (0.84, 3.3), (0.81, 3.44), (0.8, 3.6), (0.8, 3.8), (0.8, 4.0), (0.43, 4.0), (0.40, 3.93), (0.32, 3.885), (0.0, 3.875)])


def inset(pts, d):
    """Moves an outline inwards by d."""
    p = np.array(pts, float)
    out = []
    k = len(p)
    area = sum(p[i][0] * p[(i + 1) % k][1] - p[(i + 1) % k][0] * p[i][1] for i in range(k))
    s = 1 if area > 0 else -1
    for i in range(k):
        e0, e1 = p[i] - p[i - 1], p[(i + 1) % k] - p[i]
        e0, e1 = e0 / np.linalg.norm(e0), e1 / np.linalg.norm(e1)
        n0, n1 = np.array([-e0[1], e0[0]]) * s, np.array([-e1[1], e1[0]]) * s
        n = (n0 + n1) / np.linalg.norm(n0 + n1)
        out.append(tuple(p[i] + n * d / max(0.5, float(n @ n0))))
    return out


def shoulder_path(x, zf, zb, lift=0.0, top=4.055):
    """Strap path over one shoulder, from height zf at the front to zb at the back."""
    y = 0.6 + lift
    t = top + lift
    pts = [((x, y, zf), (0, 1, 0)), ((x, y, 3.93), (0, 1, 0.08)), ((x, y - 0.035, t - 0.055), (0, 1, 0.8)), ((x, y - 0.13, t - 0.005), (0, 0.25, 1)), ((x, 0.2, t), (0, 0, 1))]
    back = [((x, -0.2, t), (0, 0, 1)), ((x, -y + 0.13, t - 0.005), (0, -0.25, 1)), ((x, -y + 0.035, t - 0.055), (0, -1, 0.8)), ((x, -y, 3.93), (0, -1, 0.08)), ((x, -y, zb), (0, -1, 0))]
    return pts + back


def build_carrier(g, M, C):
    N = "UpperTorso"
    L = C["carrier"]
    # shells
    lo = prism(FRONT, SHELL_FRONT, 0.44, 0.6, 0.03, 1)
    hi = [prism(FRONT, SHELL_FRONT, 0.44, 0.6, 0.03, 5, M["cordura"])]
    hi.append(ribbon(FRONT, inset(SHELL_FRONT, 0.018), 0.034, 0.58, 0.611, M["web"], closed=True, bev=0.01))
    hi.append(stitch(FRONT, inset(SHELL_FRONT, 0.05), 0.599, M["thread"], closed=True))
    for b, w in ((3.03, 1.64), (2.82, 1.64), (2.61, 1.64)):
        hi += molle_row(M, FRONT, 0, b, 0.6, w, 0.13)
    # button placket from collar to the lettering, as in the design
    hi.append(box(FRONT, 0, 3.535, 0.595, 0.13, 0.33, 0.013, 0.006, 3, M["shirt"]))
    for s in (-1, 1):
        hi.append(stitch(FRONT, [(s * 0.05, 3.38), (s * 0.05, 3.68)], 0.607, M["shirt_thread"], h=0.003))
    for b in (3.45, 3.61):
        hi.append(lathe(FRONT @ Matrix.Translation((0, b, 0.606)), [(0.024, 0), (0.024, 0.008), (0.019, 0.012), (0.016, 0.008), (0, 0.008)], 20, M["button"]))
    g.add("front_shell", N, lo, hi, 1.0)

    lo = prism(BACK, SHELL_BACK, 0.44, 0.6, 0.03, 1)
    hi = [prism(BACK, SHELL_BACK, 0.44, 0.6, 0.03, 5, M["cordura"])]
    hi.append(ribbon(BACK, inset(SHELL_BACK, 0.018), 0.034, 0.58, 0.611, M["web"], closed=True, bev=0.01))
    hi.append(stitch(BACK, inset(SHELL_BACK, 0.05), 0.599, M["thread"], closed=True))
    for s in (-1, 1):
        hi.append(stitch(BACK, [(s * 0.68, 3.12), (s * 0.68, 2.52)], 0.599, M["thread"]))
    g.add("back_shell", N, lo, hi, 0.95)

    # webbing rows that stand proud of the shell
    def row(name, m, a, b, w, h, uv=0.85):
        g.add(name, N, box(m, a, b, 0.585, w, h, 0.04, 0.008, 1), molle_row(M, m, a, b, 0.602, w, h, t=0.022), uv)

    row("row_front", FRONT, 0, 3.24, 1.55, 0.17)
    row("row_back_1", BACK, 0, 2.965, 1.72, 0.185)
    row("row_back_2", BACK, 0, 2.63, 1.72, 0.185)
    row("row_back_top", BACK, 0, 3.79, 0.7, 0.13)

    # lettering panels
    def label(name, m, b, w, h, tw, th, uv):
        n = 0.62
        low = box(m, 0, b, 0.59, w, h, 0.055, 0.012, 1)
        hi = [box(m, 0, b, 0.59, w, h, 0.05, 0.012, 4, M["panel"])]
        e = rrect(0, b, w - 0.035, h - 0.035, 0.012, 2)
        hi.append(ribbon(m, e, 0.022, 0.635, 0.645, M["web"], closed=True, bev=0.004))
        hi.append(stitch(m, rrect(0, b, w - 0.075, h - 0.075, 0.012, 2), 0.64, M["thread"], closed=True, h=0.003))
        hi.append(text(m, L["text"], 0, b, tw, th, n, 0.6475, M["letters"], space=1.03, bold=0.006))
        g.add(name, N, low, hi, uv)

    # each agency can give its own text size (width, height), the panel follows it
    (fw, fh), (bw, bh) = L.get("front", (0.75, 0.185)), L.get("back", (1.07, 0.335))
    label("label_front", FRONT, 3.24, fw + 0.16, fh + 0.09, fw, fh, 2.2)
    label("label_back", BACK, 3.4, bw + 0.24, bh + 0.185, bw, bh, 1.75)

    # shoulder straps: pad, lower webbing, ladder buckles
    lo, hi = [], []
    for s in (-1, 1):
        x = s * 0.63
        p = shoulder_path(x, 3.87, 3.83)
        lo.append(band(WORLD, p, 0.165, -0.06, 0.035, 0.012, 1))
        hi.append(band(WORLD, p, 0.165, -0.06, 0.035, 0.014, 4, M["cordura"]))
        for e in (-1, 1):
            q = [((v[0] + e * 0.135, v[1], v[2]), n) for v, n in p]
            hi.append(band(WORLD, q, 0.012, 0.02, 0.041, 0.004, 2, M["web"]))
        hi.append(band(WORLD, p, 0.075, 0.02, 0.05, 0.006, 2, M["web"]))
        for m, zc in ((FRONT, 3.845), (BACK, 3.8)):
            a = -x if m is FRONT else x
            lo.append(box(m, a, zc - 0.02, 0.6, 0.23, 0.15, 0.05, 0.012, 1))
            hi.append(box(m, a, zc - 0.02, 0.6, 0.2, 0.15, 0.035, 0.008, 3, M["web"]))
            for k in (-1, 1):
                hi.append(box(m, a, zc - 0.02 + k * 0.052, 0.61, 0.23, 0.034, 0.04, 0.01, 3, M["polymer"]))
                hi.append(box(m, a + k * 0.103, zc - 0.02, 0.61, 0.026, 0.14, 0.04, 0.008, 3, M["polymer"]))
    g.add("straps", N, lo, hi, 0.95)

    # cummerbund: wraps each side from behind the front shell to behind the back shell
    lo, hi = [], []
    for s in (-1, 1):
        def side(r, k, out):
            pts = [((s * 0.76, 0.5 + out, 0), (0, 1, 0))]
            for t in np.linspace(0, math.pi / 2, k):
                pts.append(((s * (1.0 - r + r * math.sin(t)), 0.5 - r + r * math.cos(t), 0), (s * math.sin(t), math.cos(t), 0)))
            for t in np.linspace(0, math.pi / 2, k):
                pts.append(((s * (1.0 - r + r * math.cos(t)), -0.5 + r - r * math.sin(t), 0), (s * math.cos(t), -math.sin(t), 0)))
            pts.append(((s * 0.76, -0.5 - out, 0), (0, -1, 0)))
            return pts

        def lift(p, z):
            return [((v[0], v[1], z), n) for v, n in p]

        up = (0, 0, 1)
        lo.append(band(WORLD, lift(side(0.06, 3, 0), 2.8), 0.34, -0.03, 0.04, 0.01, 1, side=up))
        hi.append(band(WORLD, lift(side(0.06, 6, 0), 2.8), 0.34, -0.03, 0.034, 0.01, 3, M["cordura"], side=up))
        for z in (3.03, 2.8, 2.57):
            hi.append(band(WORLD, lift(side(0.06, 6, 0), z), 0.072, 0.02, 0.046, 0.006, 2, M["web"], side=up))
            for m in (RIGHT,):
                mm = m if s > 0 else frame((0, 0, 0), -90)
                for a in np.linspace(-0.4, 0.4, 5):
                    hi.append(box(mm, a, z, 1.035, 0.014, 0.135, 0.016, 0.003, 1, M["thread"]))
            for mm, sg in ((FRONT, -s), (BACK, s)):
                hi.append(box(mm, sg * 0.93, z, 0.535, 0.014, 0.135, 0.016, 0.003, 1, M["thread"]))
    g.add("cummerbund", N, lo, hi, 0.75)


def build_collar(g, M, C):
    """Shirt collar that stands above the carrier: two leaves and the stand behind the neck."""
    lo, hi = [], []
    for s in (-1, 1):
        leaf = [(s * 0.045, 3.955), (s * 0.17, 3.80), (s * 0.275, 3.725), (s * 0.40, 3.87), (s * 0.47, 4.0), (s * 0.42, 4.05), (s * 0.2, 4.035)]
        if s < 0:
            leaf = leaf[::-1]
        lo.append(prism(FRONT, leaf, 0.49, 0.565, 0.015, 1))
        hi.append(prism(FRONT, leaf, 0.49, 0.565, 0.015, 4, M["shirt"]))
        q = inset(leaf, 0.035)
        hi.append(stitch(FRONT, q, 0.564, M["shirt_thread"], closed=True, h=0.003))
        # top roll that runs back under the head
        path = [((s * 0.43, 0.53, 3.995), (0, 0.3, 1)), ((s * 0.48, 0.3, 4.02), (0, 0, 1)), ((s * 0.48, -0.3, 4.02), (0, 0, 1)), ((s * 0.43, -0.5, 4.0), (0, -0.3, 1))]
        lo.append(band(WORLD, path, 0.07, -0.05, 0.03, 0.015, 1))
        hi.append(band(WORLD, path, 0.07, -0.05, 0.03, 0.015, 4, M["shirt"]))
    back = rrect(0, 3.965, 0.94, 0.18, 0.02, 2)
    lo.append(prism(BACK, rrect(0, 3.965, 0.94, 0.18, 0.02, 1), 0.46, 0.555, 0.015, 1))
    hi.append(prism(BACK, back, 0.46, 0.555, 0.015, 4, M["shirt"]))
    hi.append(stitch(BACK, [(-0.45, 3.9), (0.45, 3.9)], 0.554, M["shirt_thread"], h=0.003))
    # collar button under the chin
    lo.append(prism(FRONT, rect(0, 3.885, 0.13, 0.19), 0.49, 0.52, 0.006, 1))
    hi.append(prism(FRONT, rect(0, 3.885, 0.13, 0.19), 0.49, 0.518, 0.006, 2, M["shirt"]))
    hi.append(lathe(FRONT @ Matrix.Translation((0, 3.87, 0.516)), [(0.022, 0), (0.022, 0.007), (0.016, 0.01), (0, 0.008)], 20, M["button"]))
    g.add("collar", "UpperTorso", lo, hi, 1.0)


def build_chest(g, M, C):
    N = "UpperTorso"
    # body camera, center of the chest: tall chamfered case, lens pod on top, big round record button (no brand name)
    m = FRONT @ Matrix.Translation((0, 3.565, 0.6))
    P, w, h = M["polymer"], 0.14, 0.215
    case = [(-w + 0.045, h), (-w, h - 0.05), (-w, h - 0.17), (-w + 0.008, h - 0.19), (-w + 0.008, -h + 0.05), (-w + 0.04, -h), (w - 0.04, -h), (w - 0.008, -h + 0.05), (w - 0.008, h - 0.19), (w, h - 0.17), (w, h - 0.05), (w - 0.045, h)]
    pod = [(-0.055, h - 0.012), (-0.082, h - 0.075), (-0.055, h - 0.145), (0.055, h - 0.145), (0.082, h - 0.075), (0.055, h - 0.012)]
    lo = [prism(m, case, -0.06, 0.085, 0.016, 1), prism(m, pod, 0.07, 0.105, 0.01, 1)]
    hi = [prism(m, case, -0.06, 0.085, 0.016, 5, M["case"]), prism(m, pod, 0.07, 0.105, 0.01, 4, M["case"])]
    c = m @ Matrix.Translation((0, h - 0.078, 0.1))
    lo.append(lathe(c, [(0.042, 0), (0.04, 0.014), (0, 0.016)], 14))
    hi.append(lathe(c, [(0.044, 0), (0.043, 0.014), (0.036, 0.016), (0.032, 0.006)], 40, M["pit"]))
    hi.append(lathe(c, [(0.034, 0), (0.033, 0.008), (0.018, 0.013), (0, 0.0145)], 40, M["glass"]))
    c = m @ Matrix.Translation((0, -0.075, 0.08))
    lo.append(lathe(c, [(0.104, 0), (0.1, 0.016), (0, 0.018)], 20))
    hi.append(lathe(c, [(0.106, 0), (0.104, 0.014), (0.098, 0.018), (0.092, 0.015), (0.09, 0.008), (0.086, 0.008), (0.083, 0.016), (0, 0.018)], 64, P))
    for a0 in (90, 210, 330):  # record light, three short arcs
        arc = [(0.088 * math.cos(math.radians(a0 + x)), 0.088 * math.sin(math.radians(a0 + x))) for x in np.linspace(-20, 20, 9)]
        hi.append(ribbon(c, arc, 0.007, 0.006, 0.0165, M["record"]))
    for s in (-1, 1):
        for b in (h - 0.045, -h + 0.04, 0.035):
            hi.append(lathe(m @ Matrix.Translation((s * 0.112, b, 0.083)), [(0.009, 0), (0.008, 0.004), (0, 0.003)], 12, M["pit"]))
    g.add("bodycam", N, lo, hi, 1.6)

    # nameplate: blank on purpose, the game writes the name
    m = FRONT @ Matrix.Translation((-0.435, 3.585, 0.6))
    lo = box(m, 0, 0, -0.01, 0.53, 0.155, 0.04, 0.01, 1)
    hi = [box(m, 0, 0, -0.01, 0.53, 0.155, 0.04, 0.01, 4, M["plate"]), ribbon(m, rrect(0, 0, 0.5, 0.125, 0.01, 3), 0.007, 0.026, 0.0345, M["metal_dark"], closed=True)]
    g.add("nameplate", N, lo, hi, 1.7)

    m = FRONT @ Matrix.Translation((0.385, 3.595, 0.6)) @ Matrix.Rotation(0, 4, "Z")
    lo, hi = BADGES[C["emblem"]["badge"]](M, C, m, 0.41, 0.455, 0.005)
    g.add("badge", N, lo, hi, 3.0)


MIC = (0.69, 3.92)


def build_mic(g, M, C):
    """Speaker mic clipped to the left strap, coiled cord down the front and another over the shoulder down the back."""
    N = "UpperTorso"
    m = frame((-MIC[0], 0.655, MIC[1]), 0, tilt=8, roll=-4) @ Matrix.Scale(1.12, 4)
    out = [(-0.135, -0.1), (-0.07, -0.17), (0.07, -0.17), (0.135, -0.1), (0.15, 0.06), (0.135, 0.15), (0.1, 0.175), (-0.1, 0.175), (-0.135, 0.15), (-0.15, 0.06)]
    lo = [prism(m, out, 0.0, 0.14, 0.025, 1)]
    hi = [prism(m, out, 0.0, 0.14, 0.025, 5, M["polymer"])]
    for k in range(6):
        hi.append(box(m, 0, 0.115 - k * 0.032, 0.133, 0.2 - 0.006 * k, 0.015, 0.013, 0.004, 2, M["pit"]))
        hi.append(box(m, 0, 0.1 - k * 0.032, 0.133, 0.21 - 0.006 * k, 0.012, 0.016, 0.004, 2, M["gun"]))
    hi.append(box(m, 0, -0.115, 0.133, 0.075, 0.03, 0.012, 0.004, 2, M["gun"]))
    lo.append(box(m, -0.155, 0.0, 0.03, 0.035, 0.15, 0.07, 0.01, 1))
    hi.append(box(m, -0.155, 0.0, 0.03, 0.035, 0.15, 0.07, 0.012, 4, M["grip"]))
    c = m @ Matrix.Translation((0, -0.16, 0.07)) @ Matrix.Rotation(math.radians(90), 4, "X")
    lo.append(lathe(c, [(0.05, -0.02), (0.042, 0.05), (0.028, 0.12)], 8))
    hi.append(lathe(c, [(0.05, -0.02), (0.048, 0.015), (0.04, 0.018), (0.044, 0.05), (0.036, 0.053), (0.037, 0.085), (0.03, 0.088), (0.028, 0.12)], 32, M["polymer"]))
    g.add("mic", N, lo, hi, 1.15)

    def coil(name, pts, pitch, r0, r1, uv, sides=5):
        length = float(np.sum(np.linalg.norm(np.diff(smooth_path(pts, 200), axis=0), axis=1)))
        turns = int(length / pitch)

        def make(per, sd, mat=None):
            k = turns * per + 1
            rad = [r0 + (r1 - r0) * (0.5 - 0.5 * math.cos(2 * math.pi * i / per)) for i in range(k)]
            return tube(WORLD, smooth_path(pts, k), 0, sd, mat, radii=rad, slant=0.12)

        g.add(name, N, make(2, sides), make(12, 24, M["polymer"]), uv, sharp=180)

    x, z = -MIC[0], MIC[1]
    coil("cord_front", [(x - 0.012, 0.715, z - 0.27), (x - 0.06, 0.70, z - 0.5), (x - 0.11, 0.66, z - 0.75), (x - 0.135, 0.635, z - 1.0), (x - 0.16, 0.60, z - 1.36)], 0.068, 0.034, 0.05, 0.95)
    coil("cord_back", [(-0.63, 0.42, 4.125), (-0.60, 0.1, 4.152), (-0.57, -0.3, 4.15), (-0.59, -0.575, 4.06), (-0.635, -0.675, 3.83), (-0.69, -0.69, 3.5), (-0.765, -0.685, 3.15), (-0.85, -0.665, 2.82), (-0.90, -0.61, 2.5), (-0.92, -0.56, 2.36)], 0.074, 0.031, 0.048, 0.85)


# ---------------------------------------------------------------- duty belt
def flap_pouch(g, M, name, m, w, h, d, uv=1.0, snap=0.018, snap_mat="steel", flap=0.55, depth0=0.0):
    """Closed leather pouch with a rounded flap. m sits at the pouch center, n = 0 at the belt."""
    body = rrect(0, 0, w, h, (0.05, 0.05, 0.03, 0.03), 2)
    fl = rrect(0, h / 2 - h * flap / 2 + 0.008, w + 0.016, h * flap + 0.016, (w * 0.42, w * 0.42, 0.03, 0.03), 4)
    lo = [prism(m, body, depth0, d, 0.028, 1), prism(m, fl, depth0 + 0.02, d + 0.022, 0.018, 1)]
    hi = [prism(m, rrect(0, 0, w, h, (0.05, 0.05, 0.03, 0.03), 5), depth0, d, 0.028, 5, M["leather"])]
    f2 = rrect(0, h / 2 - h * flap / 2 + 0.008, w + 0.016, h * flap + 0.016, (w * 0.42, w * 0.42, 0.03, 0.03), 10)
    hi.append(prism(m, f2, depth0 + 0.02, d + 0.02, 0.016, 5, M["leather"]))
    hi.append(stitch(m, inset(f2, 0.024), d + 0.0195, M["thread"], closed=True, h=0.003, w=0.008))
    bb = h / 2 - h * flap + snap + 0.028
    c = m @ Matrix.Translation((0, bb, d + 0.018))
    if snap > 0.03:
        lo.append(lathe(c, [(snap, 0), (snap * 0.8, 0.018), (0, 0.024)], 12))
    hi.append(lathe(c, [(snap * 1.15, 0), (snap * 1.1, 0.006), (snap, 0.007), (snap * 0.85, 0.018), (snap * 0.4, 0.024), (0, 0.025)], 32, M[snap_mat]))
    g.add(name, "LowerTorso", lo, hi, uv)


def ring_path(r, k, hx=1.0, hy=0.5, z=0.0):
    out = []
    for cx, cy, st in ((hx - r, hy - r, 0), (-hx + r, hy - r, 90), (-hx + r, -hy + r, 180), (hx - r, -hy + r, 270)):
        for t in np.linspace(0, 90, k):
            s = math.radians(st + t)
            out.append(((cx + r * math.cos(s), cy + r * math.sin(s), z), (math.cos(s), math.sin(s), 0)))
    return out


BELT_Z = 2.235


def build_belt(g, M, C):
    N = "LowerTorso"
    z = BELT_Z
    up = (0, 0, 1)
    lo = band(WORLD, ring_path(0.07, 3, z=z), 0.135, -0.04, 0.055, 0.012, 1, closed=True, side=up)
    hi = [band(WORLD, ring_path(0.07, 8, z=z), 0.135, -0.04, 0.052, 0.012, 4, M["belt"], closed=True, side=up)]
    for e in (-0.108, 0.108):
        hi.append(band(WORLD, ring_path(0.07, 8, z=z + e), 0.005, 0.04, 0.057, 0.002, 1, M["thread"], closed=True, side=up))
    g.add("belt", N, lo, hi, 0.7)

    # side release buckle
    m = FRONT @ Matrix.Translation((0.085, z, 0.55))
    P = M["polymer"]
    lo = [box(m, 0, 0, -0.01, 0.40, 0.27, 0.075, 0.018, 1)]
    hi = [box(m, 0, 0, -0.01, 0.40, 0.27, 0.05, 0.015, 4, P), box(m, 0, 0, 0.0, 0.2, 0.235, 0.065, 0.012, 4, P)]
    for s in (-1, 1):
        hi.append(box(m, s * 0.165, 0, 0.0, 0.06, 0.275, 0.065, 0.012, 4, P))
        for t in (-1, 1):
            hi.append(box(m, s * 0.115, t * 0.095, 0.0, 0.07, 0.05, 0.062, 0.012, 4, P))
        hi.append(box(m, s * 0.118, 0, 0.033, 0.028, 0.12, 0.01, 0.003, 1, M["pit"]))
        hi.append(box(m, s * 0.055, 0, 0.058, 0.012, 0.16, 0.012, 0.004, 2, M["gun"]))
    hi.append(box(m, 0, 0, 0.058, 0.05, 0.02, 0.012, 0.004, 2, M["steel"]))
    g.add("buckle", N, lo, hi, 1.0)

    # double magazine holder, open top: two polymer sleeves, the magazines stand out with their base plates up
    m = FRONT @ Matrix.Translation((-0.62, 0, 0))
    P, n0 = M["polymer"], 0.55
    lo = [box(m, 0, 2.185, n0, 0.215, 0.25, 0.028, 0.008, 1)]
    hi = [box(m, 0, 2.185, n0, 0.215, 0.25, 0.028, 0.008, 3, P)]
    for s in (-1, 0, 1):  # side walls and the middle wall
        lo.append(box(m, s * 0.1, 2.16, n0, 0.016, 0.2, 0.135, 0.006, 1))
        hi.append(box(m, s * 0.1, 2.16, n0, 0.016, 0.2, 0.135, 0.006, 3, P))
    for a in (-0.05, 0.05):
        lo.append(box(m, a, 2.12, n0 + 0.118, 0.1, 0.12, 0.018, 0.008, 1))  # low front wall, the magazine shows above it
        hi.append(box(m, a, 2.12, n0 + 0.118, 0.1, 0.12, 0.018, 0.008, 4, P))
        lo.append(box(m, a, 2.07, n0, 0.1, 0.02, 0.135, 0.004, 1))
        hi.append(box(m, a, 2.07, n0, 0.1, 0.02, 0.135, 0.004, 2, P))
        hi.append(box(m, a, 2.13, n0 + 0.134, 0.05, 0.035, 0.004, 0.002, 1, M["pit"]))  # drain slot
    for s in (-1, 1):  # tension screws
        c = m @ Matrix.Translation((s * 0.108, 2.12, n0 + 0.07)) @ Matrix.Rotation(math.radians(90 * s), 4, "Y")
        hi.append(lathe(c, [(0.014, 0), (0.013, 0.006), (0.006, 0.008), (0, 0.008)], 16, M["steel_dark"]))
    g.add("mag_holder", N, lo, hi, 1.1)
    lo, hi = [], []
    for a in (-0.05, 0.05):
        lo.append(box(m, a, 2.225, n0 + 0.03, 0.07, 0.31, 0.09, 0.008, 1))
        hi.append(box(m, a, 2.225, n0 + 0.03, 0.07, 0.31, 0.09, 0.008, 3, M["mag"]))
        lo.append(box(m, a, 2.392, n0 + 0.022, 0.084, 0.03, 0.122, 0.008, 1))  # base plate with the front lip
        hi.append(box(m, a, 2.392, n0 + 0.022, 0.084, 0.03, 0.122, 0.008, 3, M["frame"]))
        hi.append(box(m, a, 2.408, n0 + 0.04, 0.05, 0.004, 0.07, 0.002, 1, M["pit"]))
        hi.append(box(m, a, 2.31, n0 + 0.118, 0.022, 0.1, 0.004, 0.002, 1, M["frame"]))  # spine rib
    g.add("magazines", N, lo, hi, 1.2)

    # double handcuff case, open top, two pairs of steel cuffs stand up out of it
    m = FRONT @ Matrix.Translation((-0.3, 0, 0))
    hw, d = 0.125, 0.16
    lo = [box(m, 0, 2.18, n0, 2 * hw, 0.24, 0.028, 0.008, 1), box(m, 0, 2.07, n0, 2 * hw, 0.02, d, 0.004, 1), box(m, 0, 2.15, n0 + d - 0.018, 2 * hw, 0.18, 0.018, 0.008, 1)]
    hi = [box(m, 0, 2.18, n0, 2 * hw, 0.24, 0.028, 0.008, 3, P), box(m, 0, 2.07, n0, 2 * hw, 0.02, d, 0.004, 2, P), box(m, 0, 2.15, n0 + d - 0.018, 2 * hw, 0.18, 0.018, 0.008, 4, P)]
    for s in (-1, 1):
        lo.append(box(m, s * (hw - 0.008), 2.16, n0, 0.016, 0.2, d, 0.006, 1))
        hi.append(box(m, s * (hw - 0.008), 2.16, n0, 0.016, 0.2, d, 0.006, 3, P))
        hi.append(lathe(m @ Matrix.Translation((s * 0.085, 2.12, n0 + d)), [(0.013, 0), (0.012, 0.005), (0.006, 0.007), (0, 0.007)], 16, M["steel_dark"]))
    hi.append(stitch(m, rect(0, 2.15, 0.2, 0.13), n0 + d - 0.0005, M["thread"], closed=True, h=0.003))
    g.add("cuff_case", N, lo, hi, 1.1)
    lo, hi = [], []
    ring = lambda k, r, a0, b0: [(a0 + r * math.cos(2 * math.pi * i / k), b0 + r * math.sin(2 * math.pi * i / k)) for i in range(k)]
    for nn, sh in ((n0 + 0.055, -0.006), (n0 + 0.11, 0.008)):
        for a in (-0.043, 0.043):
            lo.append(ribbon(m, ring(14, 0.062, a + sh, 2.265), 0.028, nn - 0.012, nn + 0.012, closed=True))
            hi.append(ribbon(m, ring(56, 0.062, a + sh, 2.265), 0.022, nn - 0.011, nn + 0.011, M["steel"], closed=True, bev=0.004))
            hi.append(box(m, a + sh, 2.205, nn - 0.014, 0.05, 0.05, 0.028, 0.006, 2, M["steel"]))  # lock body, mostly inside the case
        lo.append(box(m, sh, 2.33, nn - 0.012, 0.045, 0.03, 0.024, 0.006, 1))
        hi.append(box(m, sh, 2.33, nn - 0.012, 0.045, 0.03, 0.024, 0.006, 3, M["steel"]))  # hinge between the two cuffs
        hi.append(box(m, sh, 2.33, nn + 0.012, 0.02, 0.012, 0.003, 0.001, 1, M["pit"]))
    g.add("handcuffs", N, lo, hi, 1.3)

    for side, a in ((FRONT, 0.42), (BACK, -0.6), (BACK, -0.2), (BACK, 0.2), (BACK, 0.6)):  # belt keepers
        m = side @ Matrix.Translation((a, z, 0.53))
        g.add("keeper", N, box(m, 0, 0, 0, 0.06, 0.3, 0.045, 0.01, 1), [box(m, 0, 0, 0, 0.06, 0.3, 0.045, 0.01, 4, M["leather"])], 0.6)

    # radio in its case on the front left corner, the cords end here
    m = frame((-0.93, 0.60, z - 0.02), -24)
    lo = [box(m, 0, -0.02, -0.12, 0.2, 0.36, 0.2, 0.025, 1), box(m, 0, 0.24, -0.1, 0.165, 0.3, 0.14, 0.02, 1), lathe(m @ Matrix.Translation((0.045, 0.38, -0.03)) @ Matrix.Rotation(math.radians(-90), 4, "X"), [(0.022, 0), (0.018, 0.13), (0, 0.14)], 7)]
    hi = [box(m, 0, -0.02, -0.12, 0.2, 0.36, 0.2, 0.025, 5, M["leather"]), box(m, 0, 0.24, -0.1, 0.165, 0.3, 0.14, 0.02, 5, M["polymer"]), lathe(m @ Matrix.Translation((0.045, 0.38, -0.03)) @ Matrix.Rotation(math.radians(-90), 4, "X"), [(0.022, 0), (0.018, 0.13), (0, 0.14)], 24, M["grip"])]
    hi.append(box(m, 0, 0.12, 0.06, 0.207, 0.035, 0.03, 0.008, 3, M["leather"]))
    hi.append(stitch(m, rect(0, -0.04, 0.15, 0.27), 0.0795, M["thread"], closed=True, h=0.003))
    hi.append(box(m, 0, 0.27, 0.035, 0.11, 0.09, 0.01, 0.004, 2, M["glass"]))
    hi.append(box(m, 0, 0.175, 0.035, 0.11, 0.06, 0.011, 0.004, 2, M["grip"]))
    g.add("radio", N, lo, hi, 0.85)


# ---------------------------------------------------------------- duty pistol in a hooded duty holster
# Pistol space: u runs from the back of the slide to the muzzle, v toward the sights, w to the pistol's right.
SLIDE = dict(l=0.46, h=0.088, w=0.037)
FRAME_W = 0.034
FRAME = [(0.0, 0.0), (0.44, 0.0), (0.44, -0.04), (0.145, -0.044), (0.133, -0.09), (0.118, -0.14), (0.1, -0.19), (0.082, -0.24), (0.064, -0.285), (0.068, -0.3),
         (-0.095, -0.3), (-0.09, -0.285), (-0.068, -0.2), (-0.046, -0.12), (-0.028, -0.068), (-0.044, -0.042), (-0.042, -0.024), (-0.012, -0.012), (0.0, -0.004)]
GRIP_PANEL = [(0.128, -0.085), (0.114, -0.135), (0.097, -0.185), (0.08, -0.232), (0.066, -0.27), (-0.078, -0.27), (-0.06, -0.2), (-0.041, -0.13), (-0.028, -0.085)]
GUARD = [(0.3, -0.036), (0.298, -0.08), (0.285, -0.118), (0.262, -0.132), (0.18, -0.132), (0.138, -0.108)]


def pistol(G, M):
    """Polymer striker pistol: flat sided slide, rear serrations, sights, railed dust cover, square trigger guard, textured grip."""
    sl, sh, sw = SLIDE["l"], SLIDE["h"], SLIDE["w"]
    slide = [(0.0, 0.0), (sl, 0.0), (sl, 0.066), (sl - 0.024, sh), (0.006, sh), (0.0, sh - 0.006)]
    base = [(-0.1, -0.298), (0.072, -0.298), (0.082, -0.312), (0.076, -0.326), (-0.106, -0.326), (-0.112, -0.31)]
    fw = FRAME_W
    lo = [prism(G, slide, -sw, sw, 0.008, 1, top_only=False), prism(G, FRAME, -fw, fw, 0.006, 1, top_only=False), prism(G, base, -fw - 0.004, fw + 0.004, 0.004, 1, top_only=False),
          ribbon(G, GUARD[::2] + GUARD[-1:], 0.02, -0.022, 0.022)]
    hi = [prism(G, slide, -sw, sw, 0.007, 3, M["slide"], top_only=False), prism(G, FRAME, -fw, fw, 0.006, 3, M["frame"], top_only=False),
          prism(G, base, -fw - 0.004, fw + 0.004, 0.004, 2, M["frame"], top_only=False), ribbon(G, smooth_path(GUARD, 16).tolist(), 0.018, -0.022, 0.022, M["frame"], bev=0.004)]
    hi.append(prism(G, GRIP_PANEL, -fw - 0.004, fw + 0.004, 0.004, 2, M["grip_tex"], top_only=False))  # stippled grip, both sides
    hi.append(ribbon(G, [(0.215, -0.044), (0.224, -0.075), (0.214, -0.104)], 0.012, -0.007, 0.007, M["frame"]))  # trigger
    for s in (-1, 1):
        for k in range(8):  # rear serrations, square to the bore
            u = 0.014 + k * 0.0085
            hi.append(box(G, u, 0.046, s * (sw + 0.0005) - 0.003, 0.0042, 0.068, 0.006, 0.0, 1, M["pit"]))
        hi.append(box(G, 0.39, -0.03, s * (fw + 0.0005) - 0.003, 0.09, 0.007, 0.006, 0.0, 1, M["pit"]))  # rail groove
        hi.append(box(G, 0.405, -0.03, s * (fw + 0.0005) - 0.003, 0.008, 0.02, 0.006, 0.0, 1, M["pit"]))  # rail cross slot
        hi.append(box(G, 0.035, sh + 0.009, s * 0.016 - 0.008, 0.022, 0.02, 0.016, 0.003, 2, M["slide"]))  # rear sight posts
    hi.append(box(G, 0.035, sh + 0.004, -0.024, 0.022, 0.01, 0.048, 0.002, 1, M["slide"]))
    hi.append(box(G, 0.43, sh + 0.008, -0.006, 0.014, 0.018, 0.012, 0.003, 2, M["slide"]))  # front sight
    hi.append(box(G, 0.17, sh - 0.004, 0.006, 0.1, 0.012, 0.03, 0.002, 1, M["pit"]))  # ejection port, right side
    hi.append(box(G, -0.0015, 0.045, -0.02, 0.004, 0.05, 0.04, 0.002, 1, M["frame"]))  # slide cover plate
    lo.append(box(G, 0.035, sh + 0.008, -0.024, 0.022, 0.018, 0.048, 0.0, 1))
    lo.append(box(G, 0.43, sh + 0.008, -0.006, 0.014, 0.018, 0.012, 0.0, 1))
    return lo, hi


SHELL = [(0.085, -0.062), (0.125, -0.068), (0.128, -0.15), (0.158, -0.168), (0.305, -0.162), (0.338, -0.115), (0.39, -0.082), (0.5, -0.076), (0.525, -0.05),
         (0.525, 0.112), (0.505, 0.134), (0.105, 0.134), (0.085, 0.118)]
SHELL_W = 0.076
HOOD = [(-0.068, 0.018), (-0.068, 0.1), (-0.056, 0.13), (-0.03, 0.138), (0.03, 0.138), (0.056, 0.13), (0.068, 0.1), (0.068, 0.018),
        (0.046, 0.018), (0.046, 0.094), (0.036, 0.114), (-0.036, 0.114), (-0.046, 0.094), (-0.046, 0.018)]
LEVER = [(0.018, 0.012), (0.078, 0.012), (0.09, -0.03), (0.076, -0.062), (0.032, -0.068), (0.012, -0.04)]


def holster_shell(G, M):
    """Molded shell round the slide and trigger guard, hood over the back of the slide, thumb release behind it."""
    W, S = SHELL_W, M["shell"]
    lo = [prism(G, SHELL, -W, W, 0.03, 1, top_only=False)]
    hi = [prism(G, SHELL, -W, W, 0.03, 6, S, top_only=False)]
    hi.append(prism(G, rrect(0.31, 0.058, 0.39, 0.1, 0.035, 6), W - 0.01, W + 0.009, 0.012, 4, S))  # molded over the slide
    hi.append(prism(G, rrect(0.228, -0.112, 0.14, 0.075, 0.03, 6), W - 0.01, W + 0.006, 0.01, 4, S))  # and over the trigger guard
    hi.append(box(G, 0.527, 0.03, -0.032, 0.006, 0.07, 0.064, 0.003, 1, M["pit"]))  # open muzzle end
    for p in ((0.42, -0.04), (0.2, 0.1)):
        hi.append(lathe(G @ Matrix.Translation((*p, W - 0.001)), [(0.012, 0), (0.011, 0.004), (0.006, 0.006), (0, 0.005)], 14, M["steel_dark"]))
    hd = G @ Matrix.Rotation(math.pi / 2, 4, "Y")  # x = -w, y = v, z = u
    lo.append(prism(hd, HOOD, 0.016, 0.082, 0.008, 1, top_only=False))
    hi.append(prism(hd, HOOD, 0.016, 0.082, 0.008, 3, S, top_only=False))
    arm = [(0.03, 0.034), (0.118, 0.036), (0.136, 0.056), (0.118, 0.076), (0.03, 0.084)]
    lo.append(prism(G, arm, W - 0.012, W + 0.016, 0.006, 1, top_only=False))
    hi.append(prism(G, arm, W - 0.012, W + 0.016, 0.006, 3, S, top_only=False))
    hi.append(lathe(G @ Matrix.Translation((0.12, 0.056, W + 0.014)), [(0.022, 0), (0.021, 0.006), (0.012, 0.01), (0, 0.01)], 24, M["steel_dark"]))
    lo.append(prism(G, LEVER, W - 0.03, W - 0.006, 0.006, 1, top_only=False))
    hi.append(prism(G, LEVER, W - 0.03, W - 0.006, 0.006, 3, M["polymer"], top_only=False))
    for k in range(4):  # thumb ribs
        hi.append(box(G, 0.03 + k * 0.014, -0.03, W - 0.008, 0.006, 0.06, 0.006, 0.002, 1, M["polymer"]))
    return lo, hi


HOLSTER = dict(a=0.08, b=2.14, roll=4.0, scale=1.3, thick=1.12)  # slide axis position on the right side, muzzle canted a little forward


def build_holster(g, M, C):
    """Right side of the belt, grip to the rear, muzzle down, hung below the belt on a drop adapter.
    Kendrick, 2026-12-20: gun on the right side, taser on the left side. Clipping into the arm is fine."""
    N, H = "LowerTorso", HOLSTER
    R = frame((0, 0, 0), 90)  # a forward, b up, n out from the body center
    P = M["polymer"]
    ac = H["a"] + 0.06
    # drop adapter: belt loop over the belt, a short plate down from it, the shell bolts to the plate
    lo = [box(R, ac, 2.235, 1.055, 0.24, 0.33, 0.03, 0.01, 1), box(R, ac, 2.385, 0.975, 0.24, 0.032, 0.11, 0.008, 1), box(R, ac, 1.93, 1.075, 0.19, 0.37, 0.026, 0.01, 1)]
    hi = [box(R, ac, 2.235, 1.055, 0.24, 0.33, 0.03, 0.01, 4, P), box(R, ac, 2.385, 0.975, 0.24, 0.032, 0.11, 0.008, 3, P), box(R, ac, 1.93, 1.075, 0.19, 0.37, 0.026, 0.01, 4, P)]
    for q in ((-0.075, 2.31), (0.075, 2.31), (-0.075, 2.15), (0.075, 2.15)):
        hi.append(lathe(R @ Matrix.Translation((ac + q[0], q[1], 1.084)), [(0.016, 0), (0.015, 0.005), (0.008, 0.008), (0, 0.007)], 16, M["steel_dark"]))
    for b in (2.235,):
        hi.append(box(R, ac, b, 1.083, 0.1, 0.05, 0.004, 0.002, 1, M["pit"]))  # lightening slot
    g.add("holster_mount", N, lo, hi, 0.9)
    nc = 1.101 + SHELL_W * H["thick"]
    G = R @ Matrix.Translation((H["a"], H["b"], nc)) @ Matrix.Rotation(math.radians(H["roll"]), 4, "Z") @ Matrix.Diagonal((H["scale"], H["scale"], H["thick"], 1)) @ Matrix.Rotation(-math.pi / 2, 4, "Z")
    lo, hi = holster_shell(G, M)
    g.add("holster", N, lo, hi, 1.1)
    lo, hi = pistol(G, M)
    g.add("pistol", N, lo, hi, 1.2)


def build_taser(g, M, C):
    """Ten shot conducted energy weapon: yellow slab body, black ribbed cartridge block, black grip with an open loop base.
    Muzzle down in a low cut sheath on the left side of the belt, grip to the front for a cross draw."""
    N, k = "LowerTorso", 0.78
    d = 0.078
    m = frame((-1.06 - (d + 0.03) * k, -0.02, 2.13), -90) @ Matrix.Scale(k, 4)
    Y, P = M["yellow"], M["polymer"]
    body = [(0.16, 0.40), (0.16, -0.48), (0.03, -0.48), (-0.18, -0.46), (-0.195, -0.23), (-0.195, -0.07), (-0.15, 0.0), (-0.045, 0.06), (-0.045, 0.36), (-0.02, 0.42), (0.13, 0.425)]
    grip = [(0.02, 0.18), (0.02, 0.40), (-0.05, 0.43), (-0.29, 0.475), (-0.31, 0.225), (-0.06, 0.175)]
    loop = [(-0.28, 0.475), (-0.37, 0.485), (-0.385, 0.47), (-0.385, 0.245), (-0.37, 0.23), (-0.28, 0.23)]
    cart = rrect(-0.075, -0.305, 0.21, 0.33, 0.02, 2)
    select = [(0.10, 0.33), (0.10, 0.20), (0.055, 0.15), (0.0, 0.17), (-0.01, 0.33), (0.04, 0.36)]
    trig = [(-0.04, 0.11), (-0.04, 0.145), (-0.13, 0.155), (-0.145, 0.135), (-0.09, 0.115)]

    def build(seg, hi):
        f = lambda x: x if hi else None
        out = [
            prism(m, body, -d, d, 0.022, seg, f(Y), top_only=False),
            prism(m, grip, -d * 0.86, d * 0.86, 0.024, seg, f(M["grip"]), top_only=False),
            prism(m, loop, -d * 0.82, d * 0.82, 0.012, seg, f(P), top_only=False),
            prism(m, cart, -d - 0.008, d + 0.012, 0.012, seg, f(P), top_only=False),
        ]
        for y in (0.36, -0.42):  # sights
            out.append(box(m, 0.168, y, -0.035, 0.035, 0.1, 0.07, 0.008, seg, f(P)))
        return out

    lo, hi = build(1, False), build(5, True)
    for y in (-0.21, -0.275, -0.34):  # cartridge ribs
        hi.append(box(m, -0.07, y, d + 0.004, 0.13, 0.036, 0.02, 0.008, 3, M["pit"]))
    hi.append(prism(m, select, d - 0.01, d + 0.012, 0.01, 4, P))
    hi.append(box(m, 0.05, 0.25, d + 0.004, 0.035, 0.09, 0.016, 0.006, 3, M["grip"]))
    hi.append(box(m, 0.115, -0.30, d - 0.005, 0.012, 0.2, 0.009, 0.002, 1, M["pit"]))  # top slot
    hi.append(prism(m, trig, -0.03, 0.03, 0.006, 3, P, top_only=False))
    lo.append(prism(m, trig, -0.03, 0.03, 0.0, 1, top_only=False))
    for i in range(4):  # grip ridges
        hi.append(box(m, -0.10 - i * 0.048, 0.33, d * 0.8, 0.014, 0.17, 0.01, 0.004, 3, M["grip"]))
    hi.append(prism(m, rrect(-0.335, 0.357, 0.045, 0.15, 0.015, 4), d * 0.75, d * 0.86, 0.0, 1, M["pit"]))  # loop opening
    g.add("taser", N, lo, hi, 1.3)

    # sheath, cut low on the outside so the yellow and the cartridge show
    back = [(-0.21, -0.56), (0.18, -0.56), (0.205, -0.53), (0.205, 0.16), (0.18, 0.19), (-0.02, 0.19), (-0.22, -0.05), (-0.235, -0.53)]
    front = [(-0.21, -0.56), (0.18, -0.56), (0.205, -0.53), (0.205, 0.04), (0.17, 0.05), (0.11, -0.12), (0.03, -0.27), (-0.235, -0.31), (-0.235, -0.53)]
    z0, z1 = -d - 0.03, d + 0.035
    lo = [prism(m, back, z0, z0 + 0.06, 0.014, 1, top_only=False), prism(m, front, z0 + 0.03, z1, 0.026, 2, top_only=False)]
    hi = [prism(m, back, z0, z0 + 0.06, 0.014, 4, P, top_only=False), prism(m, front, z0 + 0.03, z1, 0.026, 6, P, top_only=False)]
    hi.append(ribbon(m, [(-0.2, -0.335), (0.035, -0.295), (0.125, -0.13), (0.175, 0.015)], 0.014, z1 - 0.008, z1 + 0.008, P))
    hi.append(box(m, -0.01, -0.505, z1 - 0.008, 0.34, 0.016, 0.015, 0.005, 2, P))
    for q in ((-0.15, -0.42), (0.13, -0.42)):
        hi.append(lathe(m @ Matrix.Translation((*q, z1 - 0.002)), [(0.016, 0), (0.014, 0.007), (0, 0.006)], 14, M["gun"]))
    g.add("taser_holster", N, lo, hi, 0.9)


# ---------------------------------------------------------------- sleeve and boots
def build_sleeve(g, M, C):
    """Right sleeve. The left one is the same mesh turned half way round, so the patch never mirrors."""
    N = "RightUpperArm"
    T = lambda p: [((v[0] + 1.5, v[1], v[2]), n) for v, n in p]
    up = (0, 0, 1)
    z = 3.115
    lo = band(WORLD, T(ring_path(0.05, 3, 0.5, 0.5, z)), 0.085, -0.03, 0.022, 0.01, 1, closed=True, side=up)
    hi = [band(WORLD, T(ring_path(0.05, 8, 0.5, 0.5, z)), 0.085, -0.03, 0.02, 0.01, 4, M["shirt"], closed=True, side=up)]
    hi.append(band(WORLD, T(ring_path(0.05, 8, 0.5, 0.5, z + 0.058)), 0.004, 0.01, 0.0225, 0.001, 1, M["shirt_thread"], closed=True, side=up))
    g.add("sleeve_hem", N, lo, hi, 0.6)
    m = RIGHT @ Matrix.Translation((0.0, 3.545, 2.0))
    lo, hi = PATCHES[C["emblem"]["patch"]](M, C, m, 0.53, 0.58, 0.0)
    g.add("patch", N, lo, hi, 2.6)


# boot outline: (height, how far the toe reaches). Low round toe, then a steep instep that carries the laces.
BOOT = [(0.085, 0.84), (0.13, 0.875), (0.18, 0.88), (0.225, 0.855), (0.26, 0.80), (0.283, 0.73), (0.30, 0.67), (0.335, 0.62), (0.375, 0.575), (0.42, 0.535)]
BOOT_HW = 0.515
CAP_Y = 0.655


TOE_Y = 0.44  # the avatar's own foot is a 1 x 1 block, so the boot only starts to narrow at its front edge


def toe_power(front):
    """1 is an ellipse, smaller is squarer. The instep has to stay square to cover the corners of the foot block."""
    return float(np.interp(front - TOE_Y, [0.09, 0.33], [0.6, 1.15]))


def foot_outline(hw, back, front, rb, k):
    """Square heel with corner radius rb, sides that run into a round toe. Counter clockwise from above."""
    y0, pw = TOE_Y, toe_power(front)
    pts = []
    for i in range(2 * k + 1):
        t = math.pi * i / (2 * k)
        c, s = math.cos(t), math.sin(t)
        pts.append((0.5 + math.copysign(abs(c) ** pw, c) * hw, y0 + (front - y0) * abs(s) ** pw))
    q = max(2, k // 2)
    for cx, st in ((0.5 - hw + rb, 180), (0.5 + hw - rb, 270)):
        for i in range(q + 1):
            t = math.radians(st + 90 * i / q)
            pts.append((cx + rb * math.cos(t), back + rb + rb * math.sin(t)))
    return pts


def boot_at(z, grow=0.0):
    """Half width, heel and toe position at height z."""
    front = float(np.interp(z, [b[0] for b in BOOT], [b[1] for b in BOOT])) + grow
    e = float(np.clip((z - 0.34) / 0.08, 0, 1)) ** 2  # the top edge rolls in to the trousers
    return BOOT_HW + grow - 0.01 * e, -0.525 - grow + 0.015 * e, front


def boot_ring(z, k, grow=0.0):
    hw, back, front = boot_at(z, grow)
    return [(x, y, z) for x, y in foot_outline(hw, back, front, 0.11, k)]


def boot_width(z, y, grow=0.0):
    """Half width of the toe part at height z and depth y, 0 in front of the boot."""
    hw, _, front = boot_at(z, grow)
    y0, pw = TOE_Y, toe_power(front)
    if y <= y0:
        return hw
    if y >= front:
        return 0.0
    s = ((y - y0) / (front - y0)) ** (1 / pw)
    return hw * math.sqrt(max(0.0, 1 - s * s)) ** pw


def boot_seam(e):
    """Texture seam for the boot upper: round both open ends and up one corner of the heel."""
    a, b = (v.co for v in e.verts)
    ends = any(abs(a.z - z) < 1e-4 and abs(b.z - z) < 1e-4 for z in (BOOT[0][0], BOOT[-1][0])) and any(abs(f.normal.z) > 0.999 for f in e.link_faces)
    corner = 0.5 - BOOT_HW + 0.11
    return ends or (abs(a.x - corner) < 0.012 and abs(b.x - corner) < 0.012 and max(a.y, b.y) < -0.45 and abs(a.z - b.z) > 1e-3)


def sole_seam(e):
    """Texture seam for a sole block: round the flat top and bottom and up the inside, next to the other foot."""
    a, b = (v.co for v in e.verts)
    flat = [abs(f.normal.z) > 0.99 for f in e.link_faces]
    return any(flat) != all(flat) or (max(a.x, b.x) < 0.02 and abs(a.z - b.z) > 0.01 and max(abs(a.x - b.x), abs(a.y - b.y)) < 0.02)


def build_boot(g, M, C):
    """Right boot. The left one is its mirror image."""
    N = "RightFoot"
    top = BOOT[-1][0]
    lo = [loft(WORLD, [boot_ring(z, 7) for z, _ in BOOT])]
    hi = [loft(WORLD, [boot_ring(z, 24) for z in np.linspace(BOOT[0][0], top, 60)], M["boot"])]

    def surf(x, y):
        zs = np.linspace(BOOT[0][0], top, 500)
        return max([z for z in zs if boot_width(z, y) >= abs(x - 0.5)] or [zs[0]])

    # toe cap: a second skin in front of CAP_Y, and one even welt along its edge
    zc = max(z for z in np.linspace(0.085, top, 2000) if boot_at(z, 0.006)[2] > CAP_Y)

    def cap_ring(z):  # only the part of the outline in front of CAP_Y, closed by a straight back
        hw, _, front = boot_at(z, 0.006)
        pw = toe_power(front)
        a0 = math.asin(min(1.0, ((CAP_Y - TOE_Y) / (front - TOE_Y)) ** (1 / pw)))
        return [(0.5 + math.copysign(abs(math.cos(t)) ** pw, math.cos(t)) * hw, TOE_Y + (front - TOE_Y) * math.sin(t) ** pw, z) for t in np.linspace(a0, math.pi - a0, 49)]

    cap = [cap_ring(z) for z in np.linspace(BOOT[0][0], zc - 0.001, 50)]
    hi.append(loft(WORLD, cap, M["cap"]))
    side = [(boot_width(z, CAP_Y, 0.006), z) for z in zc - (zc - 0.09) * np.linspace(1, 0, 120) ** 2]
    seam = [(0.5 + w, CAP_Y, z) for w, z in side] + [(0.5 - w, CAP_Y, z) for w, z in side[::-1][1:]]
    hi.append(tube(WORLD, smooth_path(seam[::4] + seam[-1:], 90), 0.0125, 12, M["boot"]))
    for s in (1,):
        line = [(0.5 + (x - 0.5) * 1.02, y - 0.03, z + 0.008) for x, y, z in smooth_path(seam[::4] + seam[-1:], 60)]
        for i in range(2, 56, 2):
            hi.append(tube(WORLD, [line[i], line[i + 1]], 0.005, 6, M["lace"]))
    # tongue, laces and eyelets on the instep
    tongue = [(0.5, y, surf(0.5, y) - 0.004) for y in np.linspace(0.535, 0.65, 8)]
    hi.append(band(WORLD, [(p, (0, 0.6, 0.8)) for p in tongue], 0.1, -0.01, 0.012, 0.005, 2, M["boot"]))
    rows = (0.553, 0.592, 0.631)
    laces = [], []
    up = Vector((0, 0.65, 0.76))
    P = lambda dx, y, k: tuple(Vector((0.5 + dx, y, surf(0.5 + dx, y))) + up * k)
    for y in rows:
        line = [P(-0.2, y, -0.008), P(-0.15, y, 0.014), P(0.15, y, 0.014), P(0.2, y, -0.008)]
        laces[0].append(tube(WORLD, line, 0.016, 5))
        laces[1].append(tube(WORLD, line, 0.016, 12, M["lace"]))
        for s in (-1, 1):
            e = Vector(P(s * 0.2, y, -0.002))
            hi.append(lathe(Matrix.Translation(e) @ up.to_track_quat("Z", "Y").to_matrix().to_4x4(), [(0.019, 0), (0.017, 0.009), (0.008, 0.009), (0.007, 0.002), (0, 0.002)], 16, M["steel_dark"]))
    for y0, y1 in zip(rows, rows[1:]):
        for s in (-1, 1):
            hi.append(tube(WORLD, [P(-s * 0.15, y0, 0.006), P(s * 0.15, y1, 0.006)], 0.009, 8, M["lace"]))
    # side panel seams and heel counter
    xx = 0.5 + BOOT_HW
    for mm, n in ((RIGHT, xx), (frame((0, 0, 0), -90), BOOT_HW - 0.5)):
        s = 1 if mm is RIGHT else -1
        q = lambda p: [(a * s, b) for a, b in p]
        hi.append(ribbon(mm, q([(0.26, 0.1), (0.21, 0.22), (0.14, 0.37)]), 0.014, n - 0.01, n + 0.007, M["boot"]))
        for d in (0.02, 0.045):
            hi.append(stitch(mm, q([(0.26 - d, 0.12), (0.21 - d, 0.22), (0.14 - d, 0.36)]), n - 0.0005, M["lace"], h=0.005))
        heel = smooth_path(q([(-0.16, 0.1), (-0.19, 0.2), (-0.27, 0.27), (-0.41, 0.29)]), 16).tolist()
        hi.append(ribbon(mm, heel, 0.014, n - 0.01, n + 0.007, M["boot"]))
        hi.append(stitch(mm, [(a - s * 0.02, b - 0.016) for a, b in heel], n - 0.0005, M["lace"], h=0.005))
    hi.append(ribbon(BACK, [(0.12, 0.29), (0.88, 0.29)], 0.014, 0.515, 0.532, M["boot"]))
    hi.append(stitch(BACK, [(0.12, 0.27), (0.88, 0.27)], 0.5245, M["lace"], h=0.005))
    hi.append(prism(BACK, rect(0.5, 0.345, 0.16, 0.13), 0.5, 0.536, 0.008, 3, M["boot"]))  # pull tab
    # one seam up the inside of the heel, so no texture edge crosses the toe
    g.add("boot_upper", N, lo, hi, 1.15, seam=boot_seam)
    g.add("laces", N, *laces, 1.1)

    # trouser hem over the boot, barely thicker than the cloth
    T = lambda p: [((max(v[0] + 0.5, 0.004), v[1], v[2]), n) for v, n in p]
    zc, up_ = 0.465, (0, 0, 1)
    lo = band(WORLD, T(ring_path(0.05, 3, 0.5, 0.5, zc)), 0.075, -0.03, 0.018, 0.007, 1, closed=True, side=up_)
    hi = [band(WORLD, T(ring_path(0.05, 8, 0.5, 0.5, zc)), 0.075, -0.03, 0.017, 0.007, 4, M["trouser"], closed=True, side=up_)]
    hi.append(band(WORLD, T(ring_path(0.05, 8, 0.5, 0.5, zc + 0.052)), 0.004, 0.01, 0.0195, 0.001, 1, M["trouser_thread"], closed=True, side=up_))
    g.add("trouser_cuff", N, lo, hi, 0.6)

    # sole: welt all round, then a separate heel block and front tread with a gap between them
    SF, SH = 0.902, 0.532

    def welt(z, k, e):
        return [(x, y, z) for x, y in foot_outline(SH + e, -0.545 - e, SF + e, 0.11, k)]

    def tread(z, k, e):
        return [(x, y, z) for x, y in foot_outline(SH + e, -0.03 - e, SF + e, 0.03, k)]

    def heel_(z, k, e):
        return [(x, y, z) for x, y in rrect(0.5, -0.365, 2 * (SH + e), 0.36 + 2 * e, (0.11, 0.11, 0.03, 0.03), k)]

    S = M["sole"]
    lo = loft(WORLD, [welt(0.07, 7, -0.008), welt(0.118, 7, 0.0), welt(0.135, 7, -0.016)])
    hi = [loft(WORLD, [welt(z, 24, e) for z, e in ((0.07, -0.01), (0.078, -0.01), (0.084, 0.0), (0.118, 0.0), (0.129, -0.006), (0.135, -0.018))], S)]
    hi.append(stitch(WORLD, [(x, y) for x, y, _ in welt(0, 24, -0.02)], 0.1335, M["lace"], closed=True, h=0.004))
    g.add("boot_welt", N, lo, hi, 0.85, seam=sole_seam)
    lo = [loft(WORLD, [tread(0.0, 7, -0.01), tread(0.08, 7, -0.002)]), loft(WORLD, [heel_(0.0, 3, -0.006), heel_(0.08, 3, 0.0)])]
    hi = [loft(WORLD, [tread(0.0, 24, -0.01), tread(0.08, 24, -0.002)], S), loft(WORLD, [heel_(0.0, 10, -0.006), heel_(0.08, 10, 0.0)], S)]
    # lug gaps as dark slots round the edge
    for ring, cnt in ((tread(0, 24, -0.008), 26), (heel_(0, 10, -0.005), 16)):
        p = np.array([(q[0], q[1]) for q in ring])
        d = np.vstack([p, p[:1]])
        s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(d, axis=0), axis=1))])
        for k in np.linspace(0, s[-1], cnt, endpoint=False):
            q = np.array([np.interp(k, s, d[:, j]) for j in (0, 1)])
            e = np.array([np.interp((k + 0.01) % s[-1], s, d[:, j]) for j in (0, 1)]) - q
            hi.append(box(Matrix.Translation((q[0], q[1], 0)) @ Matrix.Rotation(math.atan2(e[1], e[0]), 4, "Z"), 0, 0, 0.0, 0.034, 0.05, 0.046, 0.004, 1, M["pit"]))
    g.add("boot_sole", N, lo, hi, 0.85, seam=sole_seam)


POCKET = dict(z0=1.10, z1=1.66, flap0=1.50, flap1=1.69, wrap=0.22)  # heights above the ground, reach round the front and back


def build_pocket(g, M, C):
    """Right cargo pocket: a shallow pad wrapped round the outside of the thigh with a flap over it. Left is the mirror."""
    P, up = POCKET, (0, 0, 1)

    def path(z, reach, k, t):
        r, e = 0.05, 1.0 - reach
        p = [((e, 0.5, z), (0, 1, 0), t * 0.35), ((e + 0.02, 0.5, z), (0, 1, 0), t)]
        for a in np.linspace(0, math.pi / 2, k):
            p.append(((1 - r + r * math.sin(a), 0.5 - r + r * math.cos(a), z), (math.sin(a), math.cos(a), 0), t))
        q = [((v[0], -v[1], z), (n[0], -n[1], 0), tt) for v, n, tt in p[::-1]]
        return p + q

    lo, hi = [], []
    for z0, z1, reach, t in ((P["z0"], P["z1"], P["wrap"], 0.04), (P["flap0"], P["flap1"], P["wrap"] + 0.012, 0.058)):
        zm, h = (z0 + z1) / 2, (z1 - z0) / 2
        lo.append(band(WORLD, path(zm, reach, 3, t), h, -0.03, t, 0.02, 1, side=up))
        hi.append(band(WORLD, path(zm, reach, 10, t), h, -0.03, t, 0.018, 5, M["trouser"], side=up))
        for s in (-1, 1) if t > 0.05 else (-1,):  # seam rows along the edges
            e = zm + s * (h - 0.035)
            hi.append(stitch(RIGHT, [(-0.44, e), (0.44, e)], 1 + t - 0.0005, M["trouser_thread"], h=0.004))
            hi.append(stitch(FRONT, [(-0.94, e), (-1 + reach - 0.05, e)], 0.5 + t - 0.0005, M["trouser_thread"], h=0.004))
            hi.append(stitch(BACK, [(0.94, e), (1 - reach + 0.05, e)], 0.5 + t - 0.0005, M["trouser_thread"], h=0.004))
    t = 0.04
    for a in (-0.4, 0.4):  # pleats beside the corners
        hi.append(ribbon(RIGHT, [(a, P["z0"] + 0.03), (a, P["flap0"] + 0.02)], 0.022, 1 + t - 0.01, 1 + t + 0.009, M["trouser"], bev=0))
    for m, s in ((FRONT, -1), (BACK, 1)):
        x = s * (1 - P["wrap"] + 0.045)
        hi.append(stitch(m, [(x, P["z0"] + 0.04), (x, P["flap0"])], 0.5 + t - 0.0005, M["trouser_thread"], h=0.004))
    g.add("cargo_pocket", "RightUpperLeg", lo, hi, 0.75)


def build_all(C):
    """Returns the three atlas groups for one officer."""
    M = make_materials(C)
    torso, belt, limbs = Group("torso"), Group("belt"), Group("limbs")
    build_carrier(torso, M, C)
    build_collar(torso, M, C)
    build_chest(torso, M, C)
    build_mic(torso, M, C)
    build_belt(belt, M, C)
    build_holster(belt, M, C)
    build_taser(belt, M, C)
    build_sleeve(limbs, M, C)
    build_boot(limbs, M, C)
    build_pocket(limbs, M, C)
    return [torso, belt, limbs]
