"""Granite 7400 Plow: municipal dump truck with a front plow (original shape).
Used by: PlowTruck. Liveries: chevron (diagonal accent stripes on the blade).
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle
from _truck_helpers import amber_bar, quad_out, FRONT


def build():
    v = Vehicle("granite_plow", "Granite 7400 Plow", length=8.2, width=2.5, height=3.2,
                wheelbase=4.5, front_overhang=1.7, track=2.0, tire_d=1.0, tire_w=0.32)

    # Cab with hood (the plow sits ahead of the bumper at x 0..0.8)
    v.body([
        (0.90, 0.55, 1.35, 1.00),
        (1.00, 0.50, 1.62, 1.12),
        (2.20, 0.50, 1.70, 1.15),
        (3.30, 0.50, 1.70, 1.15),
    ], shoulder=0.92, crown=0.02)
    v.greenhouse(x_ws=2.2, x_roof_f=2.6, x_roof_r=3.25, x_rear=3.32, z_belt=1.7, z_roof=2.8,
                 inset=0.12, pillars="Trim", b_pillar=False)

    # Front fascia and bumper
    v.box("Trim", 0.87, 0.94, -0.55, 0.55, 0.6, 1.2)
    v.box("Chrome", 0.86, 0.9, -0.55, 0.55, 0.9, 0.95)
    v.lamps("HeadLight", 0.88, 0.85, 1.0, 0.3, 0.2, front=True)
    v.box("Trim", 0.8, 1.05, -1.15, 1.15, 0.38, 0.62)
    v.mirrors(2.25, 1.12, 1.8)
    v.box("Trim", 2.15, 2.19, 1.13, 1.16, 0.55, 1.65, mirror=True)
    v.box("Trim", 3.28, 3.32, 1.13, 1.16, 0.55, 1.65, mirror=True)

    # Chassis and dump bed (open top: floor + walls + tailgate + raised headboard)
    v.box("Trim", 1.0, 8.0, -0.65, 0.65, 0.65, 1.0)
    U = [(-1.25, 1.0), (1.25, 1.0), (1.25, 2.6), (1.17, 2.6), (1.17, 1.25), (-1.17, 1.25), (-1.17, 2.6), (-1.25, 2.6)]
    v._loft("Paint", [[(x, y, z) for (y, z) in U] for x in (3.75, 8.2)], cap=True)
    v.box("Paint", 3.4, 3.78, -1.26, 1.26, 1.2, 3.1)
    v.box("Interior", 3.75, 8.1, -1.18, 1.18, 1.25, 1.3)
    for x in (4.4, 5.4, 6.4, 7.4):
        v.box("Trim", x, x + 0.06, 1.25, 1.28, 1.0, 2.6, mirror=True)
    v.box("Trim", 3.5, 8.2, 1.25, 1.28, 2.55, 2.6, mirror=True)
    v.box("Trim", 8.2, 8.26, -1.2, 1.2, 1.3, 2.5)
    v.lamps("TailLight", 8.2, 1.05, 0.8, 0.1, 0.35, front=False)
    v.box("Trim", 8.0, 8.3, -1.15, 1.15, 0.55, 0.85)
    v.box("LightWhite", 8.2, 8.26, -0.15, 0.15, 0.62, 0.7)
    amber_bar(v, 2.75, 0.8, 2.8)                                           # cab amber lightbar
    v.box("LightAmber", 3.5, 3.6, 0.9, 1.05, 3.1, 3.2, mirror=True)

    # Plow blade: curved moldboard, angled in plan, with push frame
    blade_hw = 1.5
    ys = [-1.5 + 3.0 * i / 6 for i in range(7)]
    def px(y, base):
        return base + (y + blade_hw) * 0.12
    prof = [(0.22, 0.40), (0.02, 0.85), (-0.04, 1.30), (0.10, 1.30), (0.22, 0.85), (0.34, 0.40)]
    rings = [[(px(y, x), y, z) for (x, z) in prof] for y in ys]
    v._loft("Paint", rings, cap=True)

    def front_x(y, z):
        if z <= 0.85:
            t = (z - 0.40) / 0.45
            bx = 0.22 + (0.02 - 0.22) * t
        else:
            t = (z - 0.85) / 0.45
            bx = 0.02 + (-0.04 - 0.02) * t
        return px(y, bx) - 0.02
    chev = v.livery("chevron")
    stripe_w, slant = 0.42, 0.55
    k = -blade_hw - 0.2
    while k < blade_hw:
        pts = []
        for (ya, z) in ((k, 0.5), (k + stripe_w, 0.5), (k + stripe_w + slant, 1.2), (k + slant, 1.2)):
            yy = max(-blade_hw + 0.02, min(blade_hw - 0.02, ya))
            pts.append((front_x(yy, z), yy, z))
        quad_out(v, chev, pts, FRONT)
        k += 0.75
    for sgn in (-1, 1):
        v.beam("Trim", (0.35 + 0.12 * (sgn * 0.5 + 1.5), sgn * 0.5, 0.7), (1.0, sgn * 0.55, 0.8), 0.1)
        v.beam("Trim", (0.3 + 0.12 * (sgn * 1.0 + 1.5), sgn * 1.0, 1.1), (0.95, sgn * 0.9, 0.9), 0.07)
    v.beam("Trim", (0.34, -1.5, 0.45), (0.34 + 0.36, 1.5, 0.45), 0.05)
    v.box("Trim", 0.2, 0.55, -blade_hw - 0.02, -blade_hw + 0.0, 0.4, 0.5)
    v.beam("Chrome", (0.2, -1.45, 0.38), (0.55, 1.45, 0.38), 0.04)       # cutting edge

    v.panel("DecalDoorR", 2.3, 3.2, 0.75, 1.25, side=1, out=0.03)
    v.panel("DecalDoorL", 2.3, 3.2, 0.75, 1.25, side=-1, out=0.03)
    v.end_panel("DecalRear", 8.2, 0.8, 1.4, 2.0, front=False, out=0.08)

    v.wheels(rim_frac=0.6, dual_rear=True)
    v.seat_rows(2.5)
    v.preview_paint = (0.95, 0.6, 0.05, 1)
    v.preview_accent = (0.08, 0.08, 0.1, 1)
    return v
