"""Kaido Arc: compact sedan (Corolla/Civic class). Original look-alike, no badges.
Used by: EconomySedan.
"""
from ocv import Vehicle


def build():
    v = Vehicle("kaido_arc", "Kaido Arc", length=4.6, width=1.8, height=1.43,
                wheelbase=2.7, front_overhang=0.88, track=1.55, tire_d=0.64, tire_w=0.2)

    v.body([
        (0.00, 0.34, 0.60, 0.70),
        (0.06, 0.26, 0.70, 0.82),
        (0.30, 0.22, 0.78, 0.87),
        (1.00, 0.22, 0.88, 0.89),
        (2.40, 0.22, 0.93, 0.90),
        (4.20, 0.24, 0.94, 0.89),
        (4.50, 0.30, 0.90, 0.85),
        (4.60, 0.38, 0.82, 0.78),
    ], shoulder=0.88, crown=0.02)

    v.greenhouse(x_ws=1.05, x_roof_f=1.95, x_roof_r=3.4, x_rear=4.0, z_belt=0.93, z_roof=1.395,
                 inset=0.2, pillars="Trim", b_pillar=True)

    # Front: slim grille, swept headlights, lower intake, chrome bar
    v.box("Trim", -0.02, 0.05, -0.42, 0.42, 0.40, 0.56)
    v.box("Chrome", -0.03, 0.03, -0.42, 0.42, 0.575, 0.60)
    v.lamps("HeadLight", -0.02, 0.60, 0.60, 0.36, 0.11, front=True)
    v.lamps("LightAmber", -0.02, 0.77, 0.50, 0.08, 0.06, front=True)
    v.box("Trim", -0.04, 0.10, -0.72, 0.72, 0.26, 0.40)
    v.box("Trim", -0.045, 0.05, -0.55, 0.55, 0.28, 0.38)
    v.box("Chrome", -0.05, 0.0, -0.18, 0.18, 0.46, 0.49)
    v.box("LightWhite", -0.04, 0.02, 0.44, 0.58, 0.28, 0.33, mirror=True)  # fog lamps

    # Rear
    v.lamps("TailLight", 4.61, 0.66, 0.74, 0.3, 0.12, front=False)
    v.box("TailLight", 4.58, 4.63, -0.30, 0.30, 0.78, 0.82)
    v.box("Trim", 4.52, 4.68, -0.76, 0.76, 0.28, 0.48)
    v.box("Chrome", 4.55, 4.66, -0.16, 0.16, 0.50, 0.53)

    # Side details
    for xs in (1.5, 2.75):
        for s in (1, -1):
            hw = v.half_width(xs, 0.85)
            v.box("Chrome", xs, xs + 0.14, hw, hw + 0.03, 0.83, 0.86) if s > 0 else v.box("Chrome", xs, xs + 0.14, -hw - 0.03, -hw, 0.83, 0.86)
    for xs in (1.22, 2.25, 3.5):
        v.panel("Trim", xs, xs + 0.015, 0.38, 0.92, side=1, out=0.008)
        v.panel("Trim", xs, xs + 0.015, 0.38, 0.92, side=-1, out=0.008)
    v.box("Trim", 0.9, 3.7, 0.89, 0.93, 0.20, 0.26, mirror=True)  # rocker
    # mirrors (body colour)
    v.box("Paint", 1.18, 1.32, 0.74, 1.03, 0.92, 1.03, mirror=True)
    v.beam("Trim", (1.25, 0.86, 0.95), (1.25, 0.92, 0.98), 0.03, mirror=True)
    # chrome window surround along the belt
    v.box("Chrome", 1.1, 4.0, 0.89, 0.915, 0.925, 0.945, mirror=True)
    # roof antenna
    v.antenna(4.0, 0.0, v.meta["roofZ"] - 0.02, 0.25)

    v.panel("DecalDoorR", 1.3, 2.2, 0.50, 0.84, side=1, out=0.025)
    v.panel("DecalDoorL", 1.3, 2.2, 0.50, 0.84, side=-1, out=0.025)
    v.end_panel("DecalRear", 4.6, 0.35, 0.58, 0.76, front=False, out=0.03)

    v.wheels(rim_frac=0.62)
    v.seat_rows(1.85, 2.95)
    v.preview_paint = (0.12, 0.38, 0.72, 1)
    return v
