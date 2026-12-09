"""Calder Ridgeback 1500 PPV: crew cab police pickup (reference: Chevrolet Silverado 1500 PPV).
Original look-alike, no badges or logos. Used by: GPD_Truck.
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
    v = Vehicle("calder_ridgeback", "Calder Ridgeback 1500 PPV", length=5.89, width=2.07, height=1.96,
                wheelbase=3.74, front_overhang=0.98, track=1.76, tire_d=0.80, tire_w=0.30)
    cab_end, belt = 4.14, 1.34
    v.body([
        (0.00, 0.46, 1.05, 0.92),
        (0.10, 0.40, 1.16, 0.98),
        (0.45, 0.38, 1.20, 1.00),
        (1.40, 0.40, 1.24, 1.00),
        (1.55, 0.40, belt, 1.00),
        (cab_end, 0.40, belt, 1.00),
    ], shoulder=0.92, crown=0.02)
    # crew cab: windshield base to cab back is 2.6 m, two side windows per side
    v.greenhouse(x_ws=1.55, x_roof_f=2.25, x_roof_r=3.95, x_rear=4.10, z_belt=belt, z_roof=1.90,
                 inset=0.13, pillars="Trim", b_pillar=True)

    # Bed (1.75 m): open box, Paint walls flush with the cab beltline, Trim floor
    v.box("Paint", cab_end, 5.89, 0.91, 1.03, 0.50, belt, mirror=True)
    v.box("Paint", cab_end, cab_end + 0.1, -1.03, 1.03, 0.95, belt + 0.06)
    v.box("Paint", 5.80, 5.89, -1.03, 1.03, 0.55, belt)       # tailgate
    v.box("Trim", cab_end, 5.82, -0.92, 0.92, 0.88, 0.94)      # floor
    v.box("Trim", 4.3, 5.15, 0.72, 0.92, 0.94, 1.06, mirror=True)  # wheel wells
    v.box("Trim", 4.14, 5.89, 0.90, 1.04, belt - 0.02, belt + 0.02, mirror=True)  # bed rail cap
    v.box("Trim", 5.78, 5.96, -0.98, 0.98, 0.34, 0.56)         # rear bumper
    v.lamps("TailLight", 5.90, 0.955, 0.78, 0.08, 0.34, front=False)
    v.lamps("TailLight", 5.90, -0.955, 0.78, 0.08, 0.34, front=False, mirror=False)

    # Square flares
    for ax in (v.axle_f, v.axle_r):
        v.box("Trim", ax - 0.6, ax + 0.6, 0.99, 1.035, 0.50, 1.0, mirror=True)

    # Front: wide horizontal grille under slim headlights, low flat hood
    v.box("Trim", -0.03, 0.05, -0.70, 0.70, 0.60, 0.92)
    for z in (0.70, 0.80):
        v.box("Chrome", -0.04, 0.0, -0.70, 0.70, z, z + 0.04)
    v.lamps("HeadLight", -0.03, 0.62, 0.96, 0.56, 0.08, front=True)
    v.lamps("LightAmber", -0.03, 0.86, 0.62, 0.12, 0.05, front=True)
    v.box("Trim", -0.08, 0.12, -0.96, 0.96, 0.30, 0.54)
    v.grille_lights(-0.04, 0.64, half=0.5)

    v.pushbar(z_low=0.34, z_high=0.96, half=0.5, depth=0.16)
    v.lightbar(3.1, length=1.3)
    mount_mirrors(v, 1.65, belt, tall=0.2, out=0.26)
    v.antenna(3.5, 0.3, v.meta["roofZ"])

    seam(v, 2.95, 0.50, 1.30)
    seam(v, 1.62, 0.50, 1.30)
    bw = v.livery("bw")
    v.stripe(bw, 1.62, 4.10, 0.50, belt - 0.01)
    v.hood_cover(bw, 0.15, 1.40)
    st = v.livery("stripe")
    v.stripe(st, 0.10, cab_end - 0.05, 1.02, 1.14)
    v.livery("slick")

    v.panel("DecalDoorR", 1.75, 2.9, 0.52, 0.96, side=1, out=0.04)
    v.panel("DecalDoorL", 1.75, 2.9, 0.52, 0.96, side=-1, out=0.04)
    v.end_panel("DecalRear", 5.89, 0.5, 0.62, 1.0, front=False, out=0.04)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.4, 3.4)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
