"""Keystone Guardian Pumper: custom US fire pumper (reference: Pierce Enforcer style, original shape).
Used by: OCFD_Engine. Liveries: stripe.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle
from _truck_helpers import rollup


def build():
    v = Vehicle("keystone_guardian", "Keystone Guardian Pumper", length=10.0, width=2.6, height=3.3,
                wheelbase=5.2, front_overhang=1.4, track=2.1, tire_d=1.05, tire_w=0.34)

    # Tall cab-forward crew cab, then a wider square apparatus body
    v.body([
        (0.30, 0.55, 3.10, 1.10),
        (3.00, 0.55, 3.10, 1.10),
        (3.06, 0.55, 2.60, 1.30),
        (9.90, 0.55, 2.60, 1.30),
        (10.0, 0.60, 2.50, 1.27),
    ], shoulder=0.93, crown=0.02)
    v.meta["roofZ"] = 3.12

    # Cab glass: big flat windshield, two door windows per side
    v.box("Glass", 0.26, 0.33, -0.95, 0.95, 1.85, 2.95)
    v.box("Trim", 0.25, 0.32, -0.02, 0.02, 1.85, 2.95)
    v.box("Interior", 0.33, 1.0, -0.9, 0.9, 1.4, 2.9)
    for (a, b) in ((0.95, 1.75), (2.0, 2.8)):
        v.box("Glass", a, b, 1.07, 1.125, 1.85, 2.7, mirror=True)
    for x in (0.9, 1.85, 2.9):
        v.box("Trim", x - 0.03, x + 0.03, 1.08, 1.12, 0.7, 2.8, mirror=True)
    v.box("Trim", 0.3, 3.0, 1.09, 1.125, 1.2, 1.22, mirror=True)

    # Front: chrome bumper, grille, lamps
    v.box("Chrome", 0.0, 0.3, -1.2, 1.2, 0.5, 0.82)
    v.box("Trim", 0.0, 0.3, -1.2, 1.2, 0.3, 0.5)
    v.box("Trim", 0.26, 0.31, -0.4, 0.4, 0.85, 1.5)
    v.box("Chrome", 0.25, 0.3, -0.4, 0.4, 1.15, 1.2)
    v.lamps("HeadLight", 0.27, 0.85, 1.0, 0.4, 0.22, front=True)
    v.lamps("LightWhite", 0.27, 0.85, 1.3, 0.4, 0.07, front=True)
    v.grille_lights(0.26, 1.58, half=0.9, w=0.3, h=0.08)

    # Apparatus body: roll-up compartment doors, pump panel behind the cab
    for (a, b) in ((3.2, 4.05), (5.7, 6.8), (6.9, 8.0), (8.1, 9.2)):
        rollup(v, a, b, 1.4, 2.3, 1.3)
    v.box("Chrome", 4.2, 5.5, 1.3, 1.34, 1.4, 2.35, mirror=True)         # pump panel
    v.box("Trim", 4.3, 5.4, 1.34, 1.37, 1.5, 2.25, mirror=True)
    for gx in (4.5, 4.85, 5.2):
        v.cyl("Chrome", (gx, 1.385, 2.0), 0.09, 0.03, axis="y", segs=10)
        v.cyl("LightWhite", (gx, 1.405, 1.65), 0.05, 0.03, axis="y", segs=8)
    v.box("Trim", 4.2, 5.5, 1.3, 1.36, 1.0, 1.1, mirror=True)           # pump step edge

    # Hose bed and ladder
    v.box("Trim", 3.4, 9.6, -1.0, 1.0, 2.6, 2.72)
    for x in (3.9, 5.0, 6.1, 7.2, 8.3, 9.4):
        v.box("Chrome", x - 0.04, x + 0.04, -0.6, 0.6, 2.72, 2.78)
    v.beam("Chrome", (3.5, 0.55, 2.86), (9.5, 0.55, 2.86), 0.09, mirror=True)
    for x in (3.9, 5.7, 7.5, 9.3):
        v.beam("Chrome", (x, 0.55, 2.72), (x, 0.55, 2.86), 0.06, mirror=True)
    k = 3.7
    while k < 9.4:
        v.beam("Chrome", (k, -0.55, 2.86), (k, 0.55, 2.86), 0.045)
        k += 0.6

    # Rear: step, tail lamps, corner warning lights
    v.box("Chrome", 9.8, 10.0, -1.2, 1.2, 0.4, 0.7)
    v.lamps("TailLight", 10.0, 1.05, 1.0, 0.16, 0.5, front=False)
    v.box("LightRed", 9.88, 10.02, 1.15, 1.28, 2.1, 2.3)
    v.box("LightBlue", 9.88, 10.02, -1.28, -1.15, 2.1, 2.3)
    v.box("LightRed", 3.04, 3.12, 1.2, 1.3, 2.3, 2.45)
    v.box("LightBlue", 3.04, 3.12, -1.3, -1.2, 2.3, 2.45)

    # Roof lightbar and mirrors
    v.lightbar(1.5, length=1.8, z=3.12, depth=0.34, height=0.12)
    v.mirrors(0.84, 1.08, 1.95)
    v.box("Chrome", 0.35, 0.45, -1.05, 1.05, 3.1, 3.14)

    # Livery: white band along the whole body, above the arches
    stripe = v.livery("stripe")
    v.stripe(stripe, 0.30, 9.98, 1.2, 1.34)

    v.panel("DecalDoorR", 0.95, 1.8, 1.38, 1.78, side=1, out=0.03)
    v.panel("DecalDoorL", 0.95, 1.8, 1.38, 1.78, side=-1, out=0.03)
    v.end_panel("DecalRear", 10.0, 0.9, 1.0, 1.5, front=False, out=0.03)

    v.wheels(rim_frac=0.6, dual_rear=True)
    v.seat_rows(1.2, 2.3)
    v.preview_paint = (0.75, 0.04, 0.04, 1)
    v.preview_accent = (0.95, 0.95, 0.95, 1)
    return v
