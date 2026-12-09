"""Cityline 40: 40 ft low-floor transit bus (original shape). Used by: Bus. Liveries: stripe."""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle
from _truck_helpers import amber_bar


def build():
    v = Vehicle("cityline_40", "Cityline 40", length=12.2, width=2.6, height=3.2,
                wheelbase=7.0, front_overhang=2.6, track=2.1, tire_d=1.0, tire_w=0.3)

    v.body([
        (0.00, 0.50, 2.85, 1.18),
        (0.15, 0.35, 3.00, 1.30),
        (12.0, 0.35, 3.00, 1.30),
        (12.2, 0.50, 2.90, 1.22),
    ], shoulder=0.96, crown=0.02)

    # Front: big two-part windshield, destination sign, lamps, bumper
    v.box("Glass", -0.03, 0.04, 0.05, 1.08, 1.15, 2.7)
    v.box("Glass", -0.03, 0.04, -1.08, -0.05, 1.15, 2.7)
    v.box("Trim", -0.04, 0.04, -0.05, 0.05, 1.15, 2.72)
    v.box("LightAmber", -0.04, 0.03, -0.95, 0.95, 2.76, 2.88)
    v.box("Trim", -0.04, 0.04, -1.12, 1.12, 1.08, 1.15)
    v.lamps("HeadLight", -0.03, 0.95, 0.75, 0.3, 0.16, front=True)
    v.lamps("LightAmber", -0.03, 1.1, 0.55, 0.12, 0.1, front=True)
    v.box("Trim", -0.08, 0.2, -1.15, 1.15, 0.32, 0.55)
    v.box("Interior", 0.04, 1.0, -1.0, 1.0, 1.0, 2.6)
    v.mirrors(0.35, 1.27, 2.0)

    # Side window band with pillars, two doors on the curb side
    panes = [(1.9, 3.0), (3.1, 4.2), (4.3, 5.4), (5.5, 6.3), (7.5, 8.6), (8.7, 9.8), (9.9, 11.0), (11.1, 11.9)]
    for a, b in panes:
        v.box("Glass", a, b, 1.3, 1.33, 1.4, 2.5, mirror=True)
    v.box("Glass", 6.4, 7.4, -1.33, -1.3, 1.4, 2.5)        # left side has no door
    v.box("Glass", 0.7, 1.8, -1.33, -1.3, 1.4, 2.5)
    for (a, b) in ((0.6, 1.7), (6.4, 7.4)):                 # right-side doors
        v.box("Glass", a, b, 1.3, 1.34, 0.55, 2.55)
        v.box("Trim", (a + b) / 2 - 0.02, (a + b) / 2 + 0.02, 1.33, 1.36, 0.55, 2.55)
        v.box("Trim", a - 0.04, a, 1.3, 1.35, 0.5, 2.6)
        v.box("Trim", b, b + 0.04, 1.3, 1.35, 0.5, 2.6)
    v.box("Trim", 1.7, 12.0, 1.3, 1.325, 1.36, 1.4, mirror=True)

    # Roof pod at the rear (A/C), rear window, lamps
    v.box("Paint", 8.8, 11.4, -0.9, 0.9, 3.0, 3.2)
    v.box("Trim", 8.8, 11.4, -0.92, 0.92, 3.0, 3.04)
    v.box("Glass", 12.17, 12.23, -0.75, 0.75, 1.6, 2.5)
    v.box("Trim", 12.0, 12.28, -1.15, 1.15, 0.35, 0.6)
    v.lamps("TailLight", 12.2, 1.05, 0.9, 0.12, 0.55, front=False)
    v.lamps("LightAmber", 12.2, 0.9, 0.7, 0.1, 0.1, front=False)
    v.box("LightWhite", 12.17, 12.23, -0.2, 0.2, 0.75, 0.85)

    # Livery band, above the arches
    stripe = v.livery("stripe")
    v.stripe(stripe, 0.10, 12.1, 1.12, 1.3)

    v.panel("DecalDoorR", 3.5, 5.7, 0.5, 1.08, side=1, out=0.03)
    v.panel("DecalDoorL", 3.5, 5.7, 0.5, 1.08, side=-1, out=0.03)
    v.end_panel("DecalRear", 12.2, 0.8, 0.8, 1.4, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(1.2, 4.5)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.1, 0.35, 0.8, 1)
    return v
