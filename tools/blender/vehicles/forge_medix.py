"""Forge Medix Type III: van-chassis ambulance (reference: Ford E-450 Type III, original shape).
Used by: OCEMS_Ambulance. Liveries: stripe (orange band).
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle
from _truck_helpers import rollup


def build():
    v = Vehicle("forge_medix", "Forge Medix Type III", length=7.2, width=2.4, height=3.2,
                wheelbase=4.5, front_overhang=1.0, track=1.85, tire_d=0.85, tire_w=0.3)

    # Van cab with a short sloped hood, then the square patient box
    v.body([
        (0.00, 0.40, 1.00, 0.98),
        (0.08, 0.35, 1.15, 1.06),
        (0.90, 0.35, 1.25, 1.08),
        (2.30, 0.35, 1.25, 1.08),
        (2.36, 0.55, 3.05, 1.20),
        (7.10, 0.55, 3.05, 1.20),
        (7.20, 0.60, 2.95, 1.17),
    ], shoulder=0.95, crown=0.02)
    v.greenhouse(x_ws=0.95, x_roof_f=1.65, x_roof_r=2.2, x_rear=2.28, z_belt=1.25, z_roof=2.2,
                 inset=0.12, pillars="Trim", b_pillar=False)

    # Front: grille, headlights, bumper
    v.box("Trim", -0.03, 0.04, -0.5, 0.5, 0.55, 0.95)
    v.box("Chrome", -0.04, 0.0, -0.5, 0.5, 0.74, 0.78)
    v.lamps("HeadLight", -0.03, 0.78, 0.82, 0.32, 0.16, front=True)
    v.box("Chrome", -0.1, 0.15, -1.05, 1.05, 0.3, 0.55)
    v.grille_lights(-0.04, 0.62, half=0.42)
    v.mirrors(1.0, 1.04, 1.32)

    # Cab doors
    v.box("Trim", 1.0, 1.04, 1.06, 1.09, 0.5, 1.2, mirror=True)
    v.box("Trim", 2.2, 2.24, 1.06, 1.09, 0.5, 1.2, mirror=True)

    # Box: side door, windows, compartment doors, rear double doors
    v.box("Trim", 2.75, 3.65, 1.2, 1.23, 0.75, 2.55, mirror=True)         # entry door frame
    v.box("Paint", 2.82, 3.58, 1.23, 1.245, 0.82, 2.48, mirror=True)
    v.box("Glass", 2.95, 3.45, 1.245, 1.26, 1.75, 2.35, mirror=True)
    for (a, b) in ((4.0, 4.8), (4.95, 5.75)):
        v.box("Glass", a, b, 1.2, 1.225, 1.95, 2.45, mirror=True)
    rollup(v, 6.05, 6.9, 1.6, 2.4, 1.2, slats=2)
    v.box("Trim", 7.19, 7.23, -1.05, 1.05, 0.75, 2.55)                    # rear door frame
    v.box("Trim", 7.19, 7.25, -0.02, 0.02, 0.75, 2.55)
    for yy in (-0.5, 0.5):
        v.box("Glass", 7.2, 7.25, yy - 0.32, yy + 0.32, 1.7, 2.4)
    v.box("Chrome", 7.19, 7.27, 0.35, 0.45, 1.4, 1.55)
    v.box("Chrome", 7.19, 7.27, -0.45, -0.35, 1.4, 1.55)

    # Rear: bumper, tail lamps
    v.box("Chrome", 7.0, 7.3, -1.1, 1.1, 0.35, 0.6)
    v.lamps("TailLight", 7.2, 1.08, 0.95, 0.1, 0.5, front=False)

    # Emergency lighting: lightbar at the box front, box corner lights, rear deck pair
    v.lightbar(2.55, length=1.9, z=3.05, depth=0.3, height=0.1)
    v.box("LightRed", 2.34, 2.4, 1.1, 1.22, 2.7, 2.95)
    v.box("LightBlue", 2.34, 2.4, -1.22, -1.1, 2.7, 2.95)
    v.box("LightRed", 7.15, 7.22, 1.05, 1.2, 2.6, 2.9)
    v.box("LightBlue", 7.15, 7.22, -1.2, -1.05, 2.6, 2.9)
    v.box("LightAmber", 7.19, 7.24, 0.6, 0.9, 2.65, 2.75)
    v.box("LightAmber", 7.19, 7.24, -0.9, -0.6, 2.65, 2.75)
    v.box("Chrome", 3.8, 5.0, -0.25, 0.25, 3.05, 3.12)                   # roof vent

    # Livery: orange band along cab and box, above the arches
    stripe = v.livery("stripe")
    v.stripe(stripe, 0.10, 2.28, 1.0, 1.18)
    v.stripe(stripe, 2.38, 7.15, 1.0, 1.45)

    v.panel("DecalDoorR", 1.1, 2.1, 0.55, 0.95, side=1, out=0.03)
    v.panel("DecalDoorL", 1.1, 2.1, 0.55, 0.95, side=-1, out=0.03)
    v.end_panel("DecalRear", 7.2, 0.9, 0.85, 1.35, front=False, out=0.03)

    v.wheels(rim_frac=0.6, dual_rear=True)
    v.seat_rows(1.3, 2.1)
    v.preview_paint = (0.95, 0.95, 0.96, 1)
    v.preview_accent = (0.95, 0.4, 0.05, 1)
    return v
