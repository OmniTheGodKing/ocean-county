"""Kaido Meridian: midsize sedan (Camry/Accord class). Original look-alike, no badges.
Used by: Sedan, FamilySedan, Taxi (livery "taxi").
"""
from ocv import Vehicle


def build():
    v = Vehicle("kaido_meridian", "Kaido Meridian", length=4.9, width=1.86, height=1.45,
                wheelbase=2.8, front_overhang=0.95, track=1.6, tire_d=0.68, tire_w=0.22)

    v.body([
        (0.00, 0.36, 0.62, 0.72),
        (0.06, 0.27, 0.72, 0.85),
        (0.35, 0.24, 0.80, 0.90),
        (1.15, 0.24, 0.90, 0.92),
        (2.60, 0.24, 0.96, 0.93),
        (4.45, 0.26, 0.97, 0.92),
        (4.78, 0.32, 0.93, 0.88),
        (4.90, 0.40, 0.84, 0.80),
    ], shoulder=0.88, crown=0.02)

    v.greenhouse(x_ws=1.2, x_roof_f=2.1, x_roof_r=3.25, x_rear=4.3, z_belt=0.96, z_roof=1.415,
                 inset=0.2, pillars="Trim")
    roofZ = v.meta["roofZ"]

    # Front: wide chrome-barred grille, swept lamps
    v.box("Trim", -0.02, 0.05, -0.55, 0.55, 0.42, 0.60)
    v.box("Chrome", -0.03, 0.03, -0.55, 0.55, 0.60, 0.63)
    v.box("Chrome", -0.03, 0.03, -0.55, 0.55, 0.50, 0.52)
    v.lamps("HeadLight", -0.02, 0.69, 0.62, 0.38, 0.11, front=True)
    v.lamps("LightWhite", -0.02, 0.69, 0.55, 0.38, 0.03, front=True)
    v.box("Trim", -0.04, 0.10, -0.76, 0.76, 0.27, 0.42)
    v.box("Trim", -0.045, 0.05, -0.60, 0.60, 0.29, 0.40)
    v.box("LightAmber", -0.04, 0.02, 0.58, 0.72, 0.30, 0.34, mirror=True)

    # Rear
    v.lamps("TailLight", 4.91, 0.70, 0.78, 0.32, 0.13, front=False)
    v.box("TailLight", 4.88, 4.93, -0.36, 0.36, 0.82, 0.86)
    v.box("Trim", 4.82, 4.98, -0.80, 0.80, 0.30, 0.50)
    v.box("Chrome", 4.85, 4.96, -0.2, 0.2, 0.52, 0.55)

    # Side details
    for xs in (1.6, 2.9):
        hw = v.half_width(xs, 0.88)
        v.box("Chrome", xs, xs + 0.14, hw, hw + 0.03, 0.86, 0.89, mirror=True)
    for xs in (1.3, 2.45, 3.7):
        v.panel("Trim", xs, xs + 0.015, 0.40, 0.95, side=1, out=0.008)
        v.panel("Trim", xs, xs + 0.015, 0.40, 0.95, side=-1, out=0.008)
    v.box("Trim", 1.0, 3.9, 0.92, 0.96, 0.22, 0.28, mirror=True)
    v.box("Paint", 1.28, 1.44, 0.76, 1.07, 0.94, 1.06, mirror=True)
    v.beam("Trim", (1.35, 0.9, 0.98), (1.35, 0.96, 1.01), 0.03, mirror=True)
    v.box("Chrome", 1.2, 4.1, 0.92, 0.945, 0.955, 0.975, mirror=True)
    v.antenna(4.1, 0.0, roofZ - 0.02, 0.25)

    # Taxi livery: checker band above the arch tops + roof sign (all accent)
    taxi = v.livery("taxi")
    n = 18
    x0, x1 = 1.45, 3.85
    seg = (x1 - x0) / n
    for i in range(n):
        xa = x0 + i * seg
        if i % 2 == 0:
            v.stripe(taxi, xa, xa + seg, 0.80, 0.88, steps=1)
        else:
            v.stripe(taxi, xa, xa + seg, 0.88, 0.96, steps=1)
    v.box(taxi, 2.55, 2.95, -0.24, 0.24, roofZ, roofZ + 0.14)
    v.box(taxi, 2.62, 2.88, -0.16, 0.16, roofZ - 0.01, roofZ + 0.02)

    # Door panels (taxi number / text) clear of the arches
    v.panel("DecalDoorR", 1.5, 2.45, 0.46, 0.78, side=1, out=0.025)
    v.panel("DecalDoorL", 1.5, 2.45, 0.46, 0.78, side=-1, out=0.025)
    v.end_panel("DecalRear", 4.9, 0.35, 0.60, 0.78, front=False, out=0.03)

    v.wheels(rim_frac=0.62)
    v.seat_rows(1.95, 3.05)
    v.preview_paint = (0.98, 0.78, 0.08, 1)
    v.preview_accent = (0.04, 0.04, 0.05, 1)
    return v
