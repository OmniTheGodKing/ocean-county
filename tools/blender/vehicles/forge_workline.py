"""Forge Workline 26: 26 ft box truck (reference: conventional-cab straight truck, original shape).
Used by: BoxTruck. No livery.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ocv import Vehicle


def build():
    v = Vehicle("forge_workline", "Forge Workline 26", length=8.4, width=2.4, height=3.5,
                wheelbase=4.3, front_overhang=1.1, track=1.9, tire_d=0.95, tire_w=0.3)

    # Conventional cab with a hood
    v.body([
        (0.00, 0.50, 1.20, 0.98),
        (0.10, 0.45, 1.45, 1.06),
        (1.30, 0.45, 1.55, 1.10),
        (2.60, 0.45, 1.55, 1.10),
    ], shoulder=0.92, crown=0.02)
    v.greenhouse(x_ws=1.35, x_roof_f=1.85, x_roof_r=2.5, x_rear=2.56, z_belt=1.55, z_roof=2.5,
                 inset=0.12, pillars="Trim", b_pillar=False)

    # Chassis rails and the cube box
    v.box("Trim", 0.3, 8.0, -0.55, 0.55, 0.55, 0.85)
    v.box("Paint", 2.75, 8.4, -1.2, 1.2, 0.85, 3.5, mirror=False)
    v.box("Trim", 2.75, 8.4, -1.22, 1.22, 0.85, 0.95)
    v.box("Trim", 2.75, 8.4, -1.22, 1.22, 3.42, 3.5)
    for x in (2.75, 4.0, 5.2, 6.4, 7.6, 8.37):
        v.box("Trim", x, x + 0.04, 1.2, 1.235, 0.9, 3.45, mirror=True)
    v.box("Trim", 2.75, 8.4, 1.2, 1.235, 0.9, 0.96, mirror=True)

    # Roll-up rear door
    v.box("Trim", 8.38, 8.43, -1.05, 1.05, 1.0, 3.3)
    for k in range(1, 10):
        z = 1.0 + 2.3 * k / 10
        v.box("Chrome", 8.4, 8.44, -1.0, 1.0, z - 0.012, z + 0.012)
    v.box("Trim", 8.4, 8.47, -0.15, 0.15, 1.1, 1.2)
    # Step bumper and lamps
    v.box("Trim", 8.2, 8.62, -1.15, 1.15, 0.6, 0.85)
    v.box("Chrome", 8.4, 8.64, -0.5, 0.5, 0.58, 0.64)
    v.lamps("TailLight", 8.4, 1.0, 0.95, 0.1, 0.45, front=False)
    v.box("LightAmber", 8.38, 8.44, 0.8, 0.9, 2.9, 3.0, mirror=True)

    # Front: grille, headlights, bumper
    v.box("Trim", -0.03, 0.04, -0.5, 0.5, 0.6, 1.1)
    v.box("Chrome", -0.04, 0.0, -0.5, 0.5, 0.82, 0.88)
    v.lamps("HeadLight", -0.03, 0.78, 0.9, 0.3, 0.2, front=True)
    v.box("Chrome", -0.1, 0.15, -1.05, 1.05, 0.35, 0.6)
    v.mirrors(1.4, 1.07, 1.62)
    v.box("Trim", 1.3, 1.34, 1.1, 1.13, 0.55, 1.5, mirror=True)
    v.box("Trim", 2.5, 2.54, 1.1, 1.13, 0.55, 1.5, mirror=True)

    v.panel("DecalDoorR", 1.45, 2.4, 0.7, 1.2, side=1, out=0.03)
    v.panel("DecalDoorL", 1.45, 2.4, 0.7, 1.2, side=-1, out=0.03)
    v.end_panel("DecalRear", 8.4, 0.8, 0.7, 1.0, front=False, out=0.05)

    v.wheels(rim_frac=0.6, dual_rear=True)
    v.seat_rows(1.7)
    v.preview_paint = (0.9, 0.9, 0.9, 1)
    return v
