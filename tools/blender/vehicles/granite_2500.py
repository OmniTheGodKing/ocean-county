"""Granite 2500 HD: heavy-duty crew cab pickup (reference: Ram 2500 4x4 crew cab).
Original look-alike, no badges or logos. Used by: OCSO_Truck.
"""
from ocv import Vehicle


def mount_mirrors(v, x, z, tall=0.15, out=0.23):
    """Mirror on the door just behind the A-pillar base, buried 0.05 m into the body."""
    y0 = v.half_width(x, z - 0.08) - 0.05
    v.box("Trim", x, x + 0.11, y0, y0 + out, z - 0.10, z - 0.10 + tall, mirror=True)


def seam(v, x, z0, z1, role="Trim", w=0.03):
    """Thin door seam line standing 0.025 m proud of the body side."""
    y1 = v.half_width(x, z0) + 0.025
    y0 = v.half_width(x, z1) - 0.02
    v.box(role, x, x + w, y0, y1, z0, z1, mirror=True)


def build():
    v = Vehicle("granite_2500", "Granite 2500 HD", length=6.10, width=2.08, height=2.0,
                wheelbase=3.80, front_overhang=1.05, track=1.74, tire_d=0.85, tire_w=0.32, clearance=0.32)
    cab_end, belt = 4.10, 1.50
    v.body([
        (0.00, 0.58, 1.26, 0.92),
        (0.12, 0.52, 1.34, 0.98),
        (0.50, 0.50, 1.32, 0.98),
        (1.35, 0.50, 1.34, 0.98),
        (1.50, 0.50, belt, 0.98),
        (cab_end, 0.50, belt, 0.98),
    ], shoulder=0.92, crown=0.02)
    v.greenhouse(x_ws=1.50, x_roof_f=2.15, x_roof_r=3.90, x_rear=4.07, z_belt=belt, z_roof=1.96,
                 inset=0.13, pillars="Trim", b_pillar=True)

    # Raised hood bulge above the fender line
    v.box("Paint", 0.35, 1.38, -0.5, 0.5, 1.30, 1.44)

    # Bed (2.0 m)
    v.box("Paint", cab_end, 6.10, 0.89, 1.0, 0.60, belt, mirror=True)
    v.box("Paint", cab_end, cab_end + 0.1, -1.0, 1.0, 1.0, belt + 0.06)
    v.box("Paint", 6.00, 6.10, -1.0, 1.0, 0.65, belt)
    v.box("Trim", cab_end, 6.02, -0.9, 0.9, 0.98, 1.04)
    v.box("Trim", 4.35, 5.4, 0.72, 0.9, 1.04, 1.16, mirror=True)
    v.box("Trim", 4.10, 6.10, 0.88, 1.02, belt - 0.02, belt + 0.02, mirror=True)
    v.box("Trim", 5.98, 6.18, -1.0, 1.0, 0.38, 0.62)
    v.lamps("TailLight", 6.11, 0.95, 0.9, 0.08, 0.36, front=False)
    v.lamps("TailLight", 6.11, -0.95, 0.9, 0.08, 0.36, front=False, mirror=False)

    # Chunky square flares
    for ax in (v.axle_f, v.axle_r):
        v.box("Trim", ax - 0.70, ax + 0.70, 0.96, 1.05, 0.62, 1.22, mirror=True)

    # Front: tall vertical-bar grille, small headlights outboard
    v.box("Trim", -0.03, 0.06, -0.68, 0.68, 0.70, 1.28)
    for i in range(-3, 4):
        v.box("Chrome", -0.04, 0.0, i * 0.19 - 0.025, i * 0.19 + 0.025, 0.74, 1.24)
    v.lamps("HeadLight", -0.03, 0.82, 0.98, 0.2, 0.12, front=True)
    v.lamps("LightAmber", -0.03, 0.82, 0.80, 0.2, 0.05, front=True)
    v.box("Trim", -0.08, 0.14, -0.96, 0.96, 0.34, 0.66)
    v.grille_lights(-0.04, 0.74, half=0.5)

    v.pushbar(z_low=0.40, z_high=1.12, half=0.52, depth=0.16)
    v.lightbar(3.2, length=1.35)
    mount_mirrors(v, 1.6, belt, tall=0.22, out=0.28)
    v.antenna(3.6, 0.3, v.meta["roofZ"])

    seam(v, 2.9, 0.62, 1.46)
    seam(v, 1.62, 0.62, 1.46)
    bw = v.livery("bw")
    v.stripe(bw, 1.62, 4.05, 0.65, belt - 0.01)
    v.hood_cover(bw, 0.2, 1.45)
    v.box(bw, 0.36, 1.37, -0.49, 0.49, 1.31, 1.45)
    st = v.livery("stripe")
    v.stripe(st, 0.10, cab_end - 0.05, 1.18, 1.32)
    v.livery("slick")

    v.panel("DecalDoorR", 1.75, 2.85, 0.65, 1.12, side=1, out=0.04)
    v.panel("DecalDoorL", 1.75, 2.85, 0.65, 1.12, side=-1, out=0.04)
    v.end_panel("DecalRear", 6.10, 0.5, 0.75, 1.15, front=False, out=0.04)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.3, 3.3)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
