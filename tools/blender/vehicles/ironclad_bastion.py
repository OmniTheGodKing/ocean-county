"""Ironclad Bastion: armored rescue vehicle (reference: Lenco BearCat G3, original shape).
Model only (SWAT, no team yet). Livery: slick (none).
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle


def build():
    v = Vehicle("ironclad_bastion", "Ironclad Bastion", length=6.1, width=2.4, height=2.7,
                wheelbase=3.7, front_overhang=1.2, track=1.9, tire_d=1.05, tire_w=0.34)

    # Small hood, then a tall slab-sided armored box
    v.body([
        (0.00, 0.50, 1.40, 1.08),
        (0.08, 0.45, 1.65, 1.17),
        (1.20, 0.45, 1.70, 1.20),
        (1.26, 0.45, 2.55, 1.20),
        (6.00, 0.45, 2.55, 1.20),
        (6.10, 0.55, 2.45, 1.16),
    ], shoulder=0.96, crown=0.02)
    v.meta["roofZ"] = 2.57

    # Flat vertical windshield with thick armor frames
    v.box("Glass", 1.17, 1.24, -0.85, 0.85, 1.85, 2.35)
    v.box("Interior", 1.24, 1.9, -0.8, 0.8, 1.7, 2.45)
    v.box("Trim", 1.13, 1.25, -1.0, 1.0, 1.72, 1.85)
    v.box("Trim", 1.13, 1.25, -1.0, 1.0, 2.35, 2.48)
    v.box("Trim", 1.13, 1.25, 0.85, 1.0, 1.72, 2.48, mirror=True)
    v.box("Trim", 1.13, 1.25, -0.04, 0.04, 1.72, 2.48)

    # Small armored side windows with thick frames (front and rear doors)
    for (a, b) in ((1.75, 2.25), (2.65, 3.15)):
        v.box("Trim", a - 0.1, b + 0.1, 1.2, 1.26, 1.8, 2.3, mirror=True)
        v.box("Glass", a, b, 1.26, 1.29, 1.9, 2.2, mirror=True)
    v.box("Trim", 2.4, 2.46, 1.2, 1.24, 0.6, 2.4, mirror=True)           # door seams
    v.box("Trim", 3.4, 3.46, 1.2, 1.24, 0.6, 2.4, mirror=True)
    v.box("Trim", 1.3, 6.0, 1.2, 1.235, 1.0, 1.06, mirror=True)           # armor plate seam
    for x in (4.2, 5.2):
        v.box("Trim", x, x + 0.05, 1.2, 1.24, 0.6, 2.4, mirror=True)
    v.box("Trim", 4.4, 5.0, 1.2, 1.26, 1.9, 2.2, mirror=True)           # firing-port slab

    # Front: ram plate, grille, headlights, steps
    v.box("Trim", -0.14, 0.1, -0.95, 0.95, 0.4, 1.1)
    v.box("Chrome", -0.16, -0.12, -0.9, 0.9, 0.6, 0.66)
    v.box("Trim", -0.03, 0.05, -0.6, 0.6, 1.15, 1.45)
    v.lamps("HeadLight", -0.03, 0.85, 1.38, 0.3, 0.16, front=True)
    v.lamps("LightWhite", -0.03, 0.55, 1.2, 0.12, 0.1, front=True)
    v.grille_lights(-0.16, 0.85, half=0.7, w=0.25, h=0.06)
    v.box("Trim", 1.9, 3.4, 1.2, 1.45, 0.38, 0.45, mirror=True)           # steps
    v.box("Trim", 1.9, 3.4, 1.4, 1.45, 0.45, 0.7, mirror=True)
    v.mirrors(1.3, 1.18, 1.75)

    # Rear: bumper, door lines, tail lamps
    v.box("Trim", 5.95, 6.25, -1.1, 1.1, 0.4, 0.75)
    v.box("Trim", 6.07, 6.12, -0.02, 0.02, 0.8, 2.4)
    v.box("Trim", 6.07, 6.12, -1.0, 1.0, 0.8, 0.86)
    v.box("Glass", 6.08, 6.13, -0.8, -0.1, 1.75, 2.1)
    v.box("Glass", 6.08, 6.13, 0.1, 0.8, 1.75, 2.1)
    v.lamps("TailLight", 6.1, 1.0, 1.0, 0.12, 0.35, front=False)

    # Roof: turret ring and hatch, small lightbar
    v.cyl("Trim", (4.0, 0.0, 2.62), 0.55, 0.14, axis="z", segs=14)
    v.cyl("Chrome", (4.0, 0.0, 2.69), 0.4, 0.06, axis="z", segs=14)
    v.box("Trim", 3.75, 4.25, -0.04, 0.04, 2.69, 2.7)
    v.lightbar(2.6, length=1.3, z=2.55, depth=0.26, height=0.08)

    v.livery("slick")
    v.panel("DecalDoorR", 1.55, 2.35, 0.95, 1.65, side=1, out=0.03)
    v.panel("DecalDoorL", 1.55, 2.35, 0.95, 1.65, side=-1, out=0.03)
    v.end_panel("DecalRear", 6.1, 0.7, 1.0, 1.6, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(1.9, 3.4)
    v.preview_paint = (0.1, 0.1, 0.12, 1)
    return v
