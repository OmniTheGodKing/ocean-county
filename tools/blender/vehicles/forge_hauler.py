"""Forge Hauler 150: full-size crew-cab pickup (F-150 class). Original look-alike, no badges.
Used by: Pickup.
"""
from ocv import Vehicle


def build():
    v = Vehicle("forge_hauler", "Forge Hauler 150", length=5.9, width=2.03, height=1.95,
                wheelbase=3.68, front_overhang=0.95, track=1.7, tire_d=0.8, tire_w=0.3)

    # Hood + crew-cab lower body (stops at the cab back wall; the bed is built from boxes)
    v.body([
        (0.00, 0.46, 1.00, 0.88),
        (0.06, 0.34, 1.14, 0.98),
        (0.30, 0.32, 1.26, 1.01),
        (2.00, 0.32, 1.32, 1.015),
        (2.10, 0.32, 1.44, 1.015),
        (3.60, 0.32, 1.46, 1.015),
    ], shoulder=0.9, crown=0.02)

    v.greenhouse(x_ws=2.05, x_roof_f=2.6, x_roof_r=3.4, x_rear=3.58, z_belt=1.46, z_roof=1.91,
                 inset=0.16, pillars="Trim", b_pillar=True, c_pillar_x=[3.5])
    roofZ = v.meta["roofZ"]

    # Front: tall blunt grille, bold lamps, chunky bumper
    v.box("Trim", -0.03, 0.05, -0.72, 0.72, 0.62, 1.12)
    v.box("Chrome", -0.04, 0.0, -0.72, 0.72, 0.84, 0.90)
    v.box("Chrome", -0.04, 0.0, -0.72, 0.72, 1.07, 1.12)
    v.lamps("HeadLight", -0.03, 0.84, 1.06, 0.26, 0.14, front=True)
    v.lamps("LightWhite", -0.03, 0.84, 0.90, 0.26, 0.04, front=True)
    v.box("Chrome", -0.12, 0.10, -1.0, 1.0, 0.30, 0.56)         # chrome bumper
    v.box("Trim", -0.13, 0.08, -0.5, 0.5, 0.20, 0.30)
    v.box("LightAmber", -0.13, -0.08, 0.80, 0.95, 0.36, 0.42, mirror=True)

    # Bed: Paint walls, Trim floor, tailgate
    x0, x1 = 3.68, 5.9
    v.box("Trim", x0, x1 - 0.04, -0.93, 0.93, 0.98, 1.03)                 # floor
    v.box("Trim", x0, x1 - 0.04, -0.85, 0.85, 0.50, 0.98)                  # frame filler
    v.box("Paint", x0, x1 - 0.06, 0.93, 1.03, 0.55, 1.46, mirror=True)      # side walls (arches cut)
    v.box("Paint", x0, x0 + 0.1, -0.93, 0.93, 0.98, 1.50)                  # bulkhead
    v.box("Paint", x1 - 0.1, x1, -1.03, 1.03, 0.50, 1.40)                  # tailgate
    v.box("Chrome", x1 - 0.02, x1 + 0.035, -0.2, 0.2, 1.30, 1.37)           # tailgate handle
    v.box("Trim", x0, x1 - 0.06, 0.88, 0.935, 1.40, 1.50, mirror=True)      # wall caps
    v.box("Trim", x0 + 0.25, x1 - 0.2, -0.80, 0.80, 1.03, 1.04)             # liner strip
    v.lamps("TailLight", x1 + 0.01, 0.92, 1.18, 0.1, 0.24, front=False)
    v.box("Chrome", x1 - 0.12, x1 + 0.12, -1.0, 1.0, 0.26, 0.50)            # rear bumper
    v.box("Trim", x1 - 0.10, x1 + 0.10, -0.6, 0.6, 0.20, 0.26)

    # Side details: running boards, handles, mirrors (tow style)
    v.box("Trim", 2.0, 3.6, 1.015, 1.12, 0.40, 0.46, mirror=True)
    for xs in (2.35, 3.05):
        hw = v.half_width(xs, 1.3)
        v.box("Chrome", xs, xs + 0.17, hw, hw + 0.035, 1.3, 1.34, mirror=True)
    for xs in (2.7, 3.45):
        v.panel("Trim", xs, xs + 0.015, 0.50, 1.45, side=1, out=0.008)
        v.panel("Trim", xs, xs + 0.015, 0.50, 1.45, side=-1, out=0.008)
    v.box("Trim", 2.0, 2.14, 0.88, 1.18, 1.40, 1.62, mirror=True)
    v.beam("Trim", (2.1, 1.0, 1.52), (2.1, 1.08, 1.56), 0.04, mirror=True)
    v.box("Trim", 3.65, 3.67, -0.92, 0.92, 1.50, 1.60)
    v.antenna(3.3, 0.5, roofZ - 0.02, 0.4)

    v.panel("DecalDoorR", 2.3, 3.0, 0.78, 1.28, side=1, out=0.03)
    v.panel("DecalDoorL", 2.3, 3.0, 0.78, 1.28, side=-1, out=0.03)
    v.end_panel("DecalRear", 5.9, 0.6, 0.62, 1.16, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.55, 3.35)
    v.preview_paint = (0.18, 0.28, 0.20, 1)
    return v
