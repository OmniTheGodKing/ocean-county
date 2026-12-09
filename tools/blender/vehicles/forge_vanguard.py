"""Forge Vanguard Utility: soft crossover police utility (reference: Ford PI Utility 2020+).
Original look-alike, no badges or logos. Used by: CSHP_SUV.
"""
from ocv import Vehicle, lerp


def mount_mirrors(v, x, z, tall=0.15, out=0.23):
    y0 = v.half_width(x, z - 0.08) - 0.05
    v.box("Trim", x, x + 0.11, y0, y0 + out, z - 0.10, z - 0.10 + tall, mirror=True)


def seam(v, x, z0, z1, role="Trim", w=0.03):
    y1 = v.half_width(x, z0) + 0.025
    y0 = v.half_width(x, z1) - 0.02
    v.box(role, x, x + w, y0, y1, z0, z1, mirror=True)


def cabin(v, x_ws, x_rf, x_rr, x_rear, roof_f, roof_r, inset, xb, xc):
    """Greenhouse with a beltline that follows the body top (rising toward the rear) and a roof
    that drops toward the rear. Returns (belt(x), roofz(x), hwb(x))."""
    belt = v.top_z
    hwb = lambda x: v.half_width(x, belt(x)) - 0.02

    def roofz(x):
        t = max(0.0, min(1.0, (x - x_rf) / (x_rr - x_rf)))
        return lerp(roof_f, roof_r, t)

    def ring(x, zt, it):
        zb = belt(x) + (0.02 if it == 0 else 0.0)
        hb = hwb(x)
        ht = hb - it
        return [(x, hb, zb), (x, ht, zt), (x, -ht, zt), (x, -hb, zb)]

    rings = [ring(x_ws, belt(x_ws) + 0.02, 0), ring(x_rf, roof_f, inset),
             ring(x_rr, roof_r, inset), ring(x_rear, belt(x_rear) + 0.02, 0)]
    v._loft("Glass", rings, cap=True)
    t = 0.035
    hf, hr = hwb(x_rf) - inset, hwb(x_rr) - inset
    verts = [v.P(x_rf - 0.03, -hf - 0.01, roof_f + t), v.P(x_rr + 0.03, -hr - 0.01, roof_r + t),
             v.P(x_rr + 0.03, hr + 0.01, roof_r + t), v.P(x_rf - 0.03, hf + 0.01, roof_f + t),
             v.P(x_rf - 0.03, -hf - 0.01, roof_f - 0.01), v.P(x_rr + 0.03, -hr - 0.01, roof_r - 0.01),
             v.P(x_rr + 0.03, hr + 0.01, roof_r - 0.01), v.P(x_rf - 0.03, hf + 0.01, roof_f - 0.01)]
    v._add_faces("Paint", verts, [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)])
    pw = 0.07
    v.beam("Trim", (x_ws, hwb(x_ws) + 0.01, belt(x_ws)), (x_rf, hwb(x_rf) - inset + 0.01, roof_f), pw, mirror=True)
    v.beam("Trim", (x_rear, hwb(x_rear) + 0.01, belt(x_rear)), (x_rr, hwb(x_rr) - inset + 0.01, roof_r), pw * 1.6, mirror=True)
    for x, k in ((xb, 1.3), (xc, 1.6)):
        v.beam("Trim", (x, hwb(x) + 0.015, belt(x)), (x, hwb(x) - inset + 0.015, roofz(x)), pw * k, mirror=True)
    # roof rails
    xa, xz = x_rf + 0.2, x_rr - 0.1
    for x0, x1 in ((xa, xz),):
        v.beam("Trim", (x0, hwb(x0) - inset - 0.1, roofz(x0) + t + 0.012),
               (x1, hwb(x1) - inset - 0.1, roofz(x1) + t + 0.012), 0.035, mirror=True)
    hi = min(hwb(x_rf), hwb(x_rr)) - inset - 0.05
    v.box("Interior", x_rf, x_rr, -hi, hi, belt(x_rf) - 0.3, roof_r - 0.08)
    v.meta["roofX"] = (x_rf, x_rr)
    return belt, roofz, hwb


def slab(v, role, pts, hwb, inset, thick=0.03, out=0.012):
    """Thin prism on the side glass plane. pts = (x, z, t) with t=0 at the beltline, 1 at the roof."""
    n = len(pts)
    for s in (1, -1):
        verts = [v.P(x, s * (hwb(x) - inset * tt + out), z) for x, z, tt in pts] + \
                [v.P(x, s * (hwb(x) - inset * tt + out - thick), z) for x, z, tt in pts]
        faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
        v._add_faces(role, verts, faces)


def build():
    v = Vehicle("forge_vanguard", "Forge Vanguard Utility", length=5.05, width=2.00, height=1.77,
                wheelbase=3.03, front_overhang=0.95, track=1.70, tire_d=0.76, tire_w=0.26)
    v.body([
        (0.00, 0.36, 0.88, 0.78),
        (0.06, 0.30, 0.95, 0.88),
        (0.25, 0.27, 1.00, 0.93),
        (0.70, 0.27, 1.04, 0.96),
        (1.45, 0.28, 1.08, 0.98),
        (3.00, 0.30, 1.11, 0.99),
        (4.50, 0.30, 1.15, 0.98),
        (4.95, 0.36, 1.16, 0.94),
        (5.05, 0.44, 1.08, 0.86),
    ], shoulder=0.82, crown=0.03)

    inset = 0.13
    belt, roofz, hwb = cabin(v, 1.45, 2.30, 4.20, 4.95, 1.70, 1.62, inset, xb=3.10, xc=3.95)
    v.meta["roofZ"] = roofz(3.0) + 0.035
    # blacked-out D pillar
    slab(v, "Trim", [(4.0, belt(4.0) + 0.02, 0), (4.0, roofz(4.0), 1), (4.20, 1.62, 1), (4.95, belt(4.95) + 0.02, 0)],
         hwb, inset)

    # Front: wide lower intake, slim headlights
    v.box("Trim", -0.03, 0.05, -0.78, 0.78, 0.38, 0.64)
    v.box("Trim", -0.03, 0.05, -0.45, 0.45, 0.68, 0.80)
    v.box("Chrome", -0.04, 0.0, -0.45, 0.45, 0.74, 0.76)
    v.lamps("HeadLight", -0.03, 0.62, 0.84, 0.36, 0.09, front=True)
    v.lamps("LightWhite", -0.03, 0.76, 0.70, 0.05, 0.14, front=True)
    v.box("Trim", -0.05, 0.12, -0.84, 0.84, 0.28, 0.40)
    v.grille_lights(-0.04, 0.70, half=0.4)

    # Rear: full-width light bar, black bumper
    v.box("TailLight", 5.00, 5.08, -0.78, 0.78, 0.90, 0.98)
    v.box("Trim", 4.93, 5.10, -0.90, 0.90, 0.30, 0.50)
    v.rear_deck_lights(4.97, 1.10, half=0.5, w=0.25)

    # Police upfit
    v.pushbar(z_low=0.32, z_high=0.86, half=0.46, depth=0.14)
    v.lightbar(3.0, length=1.2, style="split")
    v.spotlight(1.50, hwb(1.5) + 0.0, belt(1.5) + 0.04)
    mount_mirrors(v, 1.58, belt(1.58))
    v.antenna(3.9, 0.25, roofz(3.9) + 0.035)
    v.antenna(4.0, -0.25, roofz(4.0) + 0.035, 0.35)
    v.box("Trim", 1.5, 3.55, 0.95, 1.01, 0.32, 0.36, mirror=True)  # sill (clear of arches)

    seam(v, 3.10, 0.50, 1.08)
    seam(v, 1.60, 0.50, 1.08)
    bw = v.livery("bw")
    v.stripe(bw, 1.60, 3.45, 0.50, 1.08)
    v.stripe(bw, 3.45, 4.05, 0.90, 1.08)   # above the rear arch
    v.hood_cover(bw, 0.20, 1.45)
    st = v.livery("stripe")
    v.stripe(st, 0.10, 4.95, 0.90, 1.02)
    tt = v.livery("twotone")
    v.stripe(tt, 0.30, 4.95, 0.90, 1.08)
    v.hood_cover(tt, 0.30, 1.45)
    v.livery("slick")

    v.panel("DecalDoorR", 1.75, 2.95, 0.52, 0.86, side=1, out=0.04)
    v.panel("DecalDoorL", 1.75, 2.95, 0.52, 0.86, side=-1, out=0.04)
    v.end_panel("DecalRear", 5.05, 0.5, 0.52, 0.84, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.45, 3.45)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
