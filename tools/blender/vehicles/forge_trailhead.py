"""Forge Trailhead: small boxy SUV (Bronco Sport class). Original look-alike, no badges.
Used by: SUV (civilian), lifeguard livery later.
"""
from ocv import Vehicle


def build():
    v = Vehicle("forge_trailhead", "Forge Trailhead", length=4.39, width=1.88, height=1.78,
                wheelbase=2.67, front_overhang=0.88, track=1.62, tire_d=0.73, tire_w=0.26)

    v.body([
        (0.00, 0.42, 0.88, 0.80),
        (0.05, 0.32, 1.00, 0.92),
        (0.30, 0.28, 1.06, 0.94),
        (1.15, 0.28, 1.10, 0.94),
        (1.25, 0.28, 1.14, 0.94),
        (3.60, 0.30, 1.16, 0.94),
        (4.25, 0.36, 1.14, 0.93),
        (4.39, 0.44, 1.08, 0.90),
    ], shoulder=0.92, crown=0.015)

    v.greenhouse(x_ws=1.2, x_roof_f=1.55, x_roof_r=4.10, x_rear=4.30, z_belt=1.15, z_roof=1.74,
                 inset=0.1, pillars="Trim", b_pillar=True, c_pillar_x=[3.7])
    roofZ = v.meta["roofZ"]

    # Front: short blunt hood, round-ish lamps (octagon boxes), mesh grille
    v.box("Trim", -0.03, 0.05, -0.55, 0.55, 0.50, 0.90)
    v.box("Chrome", -0.04, 0.0, -0.55, 0.55, 0.66, 0.69)
    v.lamps("HeadLight", -0.03, 0.70, 0.74, 0.28, 0.28, front=True)
    v.lamps("LightWhite", -0.03, 0.70, 0.60, 0.20, 0.05, front=True)
    v.box("Trim", -0.07, 0.10, -0.92, 0.92, 0.28, 0.46)
    v.box("Chrome", -0.08, 0.0, -0.40, 0.40, 0.44, 0.47)
    v.box("LightAmber", -0.08, -0.03, 0.74, 0.88, 0.34, 0.40, mirror=True)
    v.box("Trim", 0.4, 1.2, -0.25, 0.25, 1.065, 1.08)  # hood vent

    # Squared flares over every wheel (cut to the arch by the build)
    for ax in (v.axle_f, v.axle_r):
        v.box("Trim", ax - 0.47, ax + 0.47, 0.935, 0.985, 0.30, 0.845, mirror=True)

    # Rear: tall lamps, flat tail, spare-less hatch, bumper
    v.lamps("TailLight", 4.40, 0.82, 0.80, 0.12, 0.42, front=False)
    v.box("Trim", 4.28, 4.46, -0.96, 0.96, 0.32, 0.56)
    v.box("Chrome", 4.38, 4.42, -0.2, 0.2, 1.05, 1.10)

    # Side details
    for xs in (1.55, 2.6):
        hw = v.half_width(xs, 0.95)
        v.box("Chrome", xs, xs + 0.15, hw, hw + 0.035, 0.95, 0.98, mirror=True)
    for xs in (1.35, 2.35, 3.2):
        v.panel("Trim", xs, xs + 0.015, 0.45, 1.14, side=1, out=0.008)
        v.panel("Trim", xs, xs + 0.015, 0.45, 1.14, side=-1, out=0.008)
    v.box("Trim", 1.35, 3.3, 0.94, 1.0, 0.28, 0.34, mirror=True)
    v.box("Paint", 1.28, 1.44, 0.80, 1.12, 1.10, 1.28, mirror=True)
    v.beam("Trim", (1.36, 0.93, 1.17), (1.36, 1.0, 1.2), 0.035, mirror=True)
    # roof rails
    for sg in (1, -1):
        v.box("Trim", 1.75, 3.95, sg * 0.68 - 0.025, sg * 0.68 + 0.025, roofZ, roofZ + 0.06)
    for xs in (1.9, 2.7, 3.5, 3.9):
        v.box("Trim", xs, xs + 0.05, -0.70, 0.70, roofZ + 0.05, roofZ + 0.07)
    v.antenna(4.0, 0.0, roofZ, 0.2)

    # Lifeguard: accent band above the arch tops, roof light bar (static, accent colored)
    lg = v.livery("lifeguard")
    v.stripe(lg, 1.38, 3.40, 0.88, 1.02)
    v.box(lg, 2.45, 2.85, -0.55, 0.55, roofZ + 0.07, roofZ + 0.15)

    v.panel("DecalDoorR", 1.45, 2.95, 0.56, 0.86, side=1, out=0.03)
    v.panel("DecalDoorL", 1.45, 2.95, 0.56, 0.86, side=-1, out=0.03)
    v.end_panel("DecalRear", 4.39, 0.5, 0.62, 0.98, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(1.9, 3.0)
    v.preview_paint = (1.0, 0.82, 0.05, 1)
    v.preview_accent = (0.04, 0.12, 0.35, 1)
    return v
