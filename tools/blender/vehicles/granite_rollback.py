"""Granite 5500 Rollback: flatbed tow truck (reference: rollback wrecker, original shape).
Used by: TowTruck. Liveries: stripe.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle
from _truck_helpers import amber_bar


def build():
    v = Vehicle("granite_rollback", "Granite 5500 Rollback", length=8.5, width=2.4, height=2.7,
                wheelbase=4.8, front_overhang=1.1, track=1.9, tire_d=0.95, tire_w=0.3)

    # Heavy pickup-style crew cab with a long hood
    v.body([
        (0.00, 0.50, 1.20, 0.98),
        (0.10, 0.45, 1.38, 1.06),
        (1.20, 0.45, 1.42, 1.10),
        (2.45, 0.45, 1.42, 1.10),
    ], shoulder=0.92, crown=0.02)
    v.greenhouse(x_ws=1.25, x_roof_f=1.75, x_roof_r=2.3, x_rear=2.42, z_belt=1.42, z_roof=2.4,
                 inset=0.12, pillars="Trim", b_pillar=True)

    # Front fascia
    v.box("Trim", -0.03, 0.04, -0.5, 0.5, 0.58, 1.05)
    v.box("Chrome", -0.04, 0.0, -0.5, 0.5, 0.78, 0.83)
    v.lamps("HeadLight", -0.03, 0.78, 0.88, 0.3, 0.18, front=True)
    v.box("Chrome", -0.1, 0.15, -1.05, 1.05, 0.33, 0.58)
    v.mirrors(1.3, 1.07, 1.55)
    v.box("Trim", 1.2, 1.24, 1.08, 1.11, 0.5, 1.4, mirror=True)
    v.box("Trim", 2.4, 2.44, 1.08, 1.11, 0.5, 1.4, mirror=True)

    # Flat deck: frame, slab, side rails, headboard, winch
    v.box("Trim", 0.5, 7.9, -0.6, 0.6, 0.55, 0.85)
    v.box("Trim", 2.55, 8.5, -1.2, 1.2, 0.95, 1.12)
    v.box("Chrome", 2.55, 8.5, -1.22, -1.1, 1.12, 1.2)
    v.box("Chrome", 2.55, 8.5, 1.1, 1.22, 1.12, 1.2)
    v.box("Chrome", 8.4, 8.5, -1.2, 1.2, 1.12, 1.2)
    v.box("Paint", 2.55, 8.5, 1.15, 1.2, 0.72, 0.95, mirror=True)         # deck apron
    for k in range(0, 8):
        x = 3.0 + k * 0.75
        v.box("Trim", x, x + 0.06, -1.0, 1.0, 1.12, 1.15)
    v.box("Chrome", 2.55, 2.75, -1.2, 1.2, 1.2, 2.0)                      # headboard
    v.box("Trim", 2.5, 2.55, -1.1, 1.1, 1.25, 1.95)
    v.beam("Chrome", (2.65, 0.0, 1.2), (2.65, 0.0, 2.1), 0.1)
    v.cyl("Trim", (3.0, 0.0, 1.35), 0.2, 0.9, axis="y", segs=12)          # winch drum
    v.cyl("Chrome", (3.0, 0.0, 1.35), 0.12, 1.0, axis="y", segs=10)
    v.beam("Chrome", (3.0, 0.5, 1.35), (8.0, 0.0, 1.17), 0.025)           # cable
    for x, y in ((3.3, 0.45), (3.3, -0.45)):
        v.beam("Trim", (x, y, 1.12), (x + 0.3, y, 1.3), 0.06)

    # Rear: tail lamps, bumper and amber beacons
    v.box("Trim", 8.3, 8.55, -1.15, 1.15, 0.55, 0.85)
    v.lamps("TailLight", 8.5, 1.0, 0.75, 0.1, 0.35, front=False)
    v.lamps("LightAmber", 8.5, 0.6, 0.75, 0.1, 0.2, front=False)
    amber_bar(v, 1.75, 0.7, 2.4)                                          # cab amber lightbar (static)
    v.box("LightAmber", 8.45, 8.52, 0.8, 0.95, 1.2, 1.35, mirror=True)
    v.box("LightWhite", 2.48, 2.54, -0.9, -0.6, 2.1, 2.2)

    # Livery band on cab and deck apron, clear of arches
    stripe = v.livery("stripe")
    v.stripe(stripe, 0.10, 2.42, 1.1, 1.26)
    v.box(stripe, 2.7, 5.2, 1.2, 1.215, 0.82, 0.92, mirror=True)
    v.box(stripe, 6.6, 8.4, 1.2, 1.215, 0.82, 0.92, mirror=True)

    v.panel("DecalDoorR", 1.35, 2.3, 0.65, 1.02, side=1, out=0.03)
    v.panel("DecalDoorL", 1.35, 2.3, 0.65, 1.02, side=-1, out=0.03)
    v.end_panel("DecalRear", 8.5, 0.6, 0.55, 0.75, front=False, out=0.12)

    v.wheels(rim_frac=0.6, dual_rear=True)
    v.seat_rows(1.5, 2.2)
    v.preview_paint = (0.85, 0.75, 0.1, 1)
    v.preview_accent = (0.1, 0.1, 0.12, 1)
    return v
