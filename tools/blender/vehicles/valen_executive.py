"""Valen Executive: luxury sedan (E-class / 5-series class). Original look-alike, no badges.
Used by: LuxurySedan.
"""
from ocv import Vehicle


def build():
    v = Vehicle("valen_executive", "Valen Executive", length=5.0, width=1.9, height=1.47,
                wheelbase=2.95, front_overhang=0.95, track=1.62, tire_d=0.72, tire_w=0.24)

    v.body([
        (0.00, 0.38, 0.66, 0.70),
        (0.07, 0.28, 0.80, 0.86),
        (0.40, 0.25, 0.88, 0.92),
        (1.30, 0.25, 0.98, 0.94),
        (2.80, 0.25, 1.02, 0.95),
        (4.50, 0.27, 1.03, 0.94),
        (4.85, 0.33, 0.98, 0.89),
        (5.00, 0.42, 0.90, 0.82),
    ], shoulder=0.86, crown=0.025)

    v.greenhouse(x_ws=1.45, x_roof_f=2.3, x_roof_r=3.65, x_rear=4.25, z_belt=1.02, z_roof=1.435,
                 inset=0.24, pillars="Chrome", b_pillar=True)
    roofZ = v.meta["roofZ"]

    # Front: tall chrome grille with slats, slim sharp lamps, big lower intake
    v.box("Trim", -0.02, 0.05, -0.38, 0.38, 0.48, 0.70)
    v.box("Chrome", -0.04, 0.03, -0.42, 0.42, 0.70, 0.73)
    v.box("Chrome", -0.04, 0.03, -0.42, -0.38, 0.48, 0.73)
    v.box("Chrome", -0.04, 0.03, 0.38, 0.42, 0.48, 0.73)
    v.box("Chrome", -0.04, 0.03, -0.42, 0.42, 0.46, 0.49)
    for k in range(3):
        v.box("Chrome", -0.03, 0.03, -0.38, 0.38, 0.53 + k * 0.06, 0.55 + k * 0.06)
    v.lamps("HeadLight", -0.02, 0.69, 0.68, 0.40, 0.09, front=True)
    v.lamps("LightWhite", -0.02, 0.69, 0.62, 0.40, 0.025, front=True)
    v.box("Trim", -0.04, 0.10, -0.80, 0.80, 0.29, 0.46)
    v.box("Chrome", -0.05, 0.08, -0.80, 0.80, 0.455, 0.475)
    v.box("Chrome", -0.05, 0.08, -0.60, 0.60, 0.285, 0.30)
    v.box("LightAmber", -0.04, 0.02, 0.62, 0.78, 0.33, 0.37, mirror=True)

    # Rear: full-width taillight strip, chrome bumper trim and twin exhausts
    v.lamps("TailLight", 5.01, 0.70, 0.84, 0.36, 0.11, front=False)
    v.box("TailLight", 4.98, 5.03, -0.34, 0.34, 0.86, 0.89)
    v.box("Chrome", 4.99, 5.03, -0.34, 0.34, 0.82, 0.84)
    v.box("Trim", 4.92, 5.08, -0.82, 0.82, 0.32, 0.52)
    v.box("Chrome", 4.93, 5.09, -0.82, 0.82, 0.52, 0.55)
    v.cyl("Chrome", (5.04, 0.45, 0.36), 0.045, 0.1, axis="x", segs=8, mirror=True)

    # Chrome: window surround, sill, door strips, handles
    v.box("Chrome", 1.35, 4.2, 0.94, 0.965, 1.015, 1.04, mirror=True)
    v.box("Chrome", 1.45, 3.4, 0.945, 0.97, 0.30, 0.33, mirror=True)
    v.box("Chrome", 1.45, 3.4, 0.95, 0.975, 0.84, 0.855, mirror=True)
    for xs in (1.8, 3.0):
        hw = v.half_width(xs, 0.9)
        v.box("Chrome", xs, xs + 0.16, hw, hw + 0.03, 0.91, 0.94, mirror=True)
    for xs in (1.45, 2.6, 3.8):
        v.panel("Trim", xs, xs + 0.015, 0.40, 1.0, side=1, out=0.008)
        v.panel("Trim", xs, xs + 0.015, 0.40, 1.0, side=-1, out=0.008)
    v.box("Paint", 1.5, 1.68, 0.78, 1.10, 1.0, 1.12, mirror=True)
    v.beam("Trim", (1.58, 0.92, 1.03), (1.58, 0.98, 1.06), 0.03, mirror=True)
    v.antenna(4.25, 0.0, 1.03, 0.2)

    v.panel("DecalDoorR", 1.65, 2.55, 0.50, 0.88, side=1, out=0.025)
    v.panel("DecalDoorL", 1.65, 2.55, 0.50, 0.88, side=-1, out=0.025)
    v.end_panel("DecalRear", 5.0, 0.35, 0.60, 0.80, front=False, out=0.03)

    v.wheels(rim_frac=0.66)
    v.seat_rows(2.0, 3.15)
    v.preview_paint = (0.10, 0.11, 0.14, 1)
    return v
