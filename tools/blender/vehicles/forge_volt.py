"""Forge Volt-E: electric crossover coupe (reference: Ford Mustang Mach-E).
Original look-alike, no badges or logos. Model only (community policing).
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
    v = Vehicle("forge_volt", "Forge Volt-E", length=4.71, width=1.88, height=1.62,
                wheelbase=2.98, front_overhang=0.87, track=1.62, tire_d=0.77, tire_w=0.26)
    v.body([
        (0.00, 0.32, 0.84, 0.82),
        (0.08, 0.27, 0.90, 0.90),
        (0.40, 0.25, 0.95, 0.93),
        (1.55, 0.27, 1.03, 0.94),
        (2.50, 0.28, 1.06, 0.94),
        (4.40, 0.30, 1.08, 0.94),
        (4.62, 0.36, 1.04, 0.90),
        (4.71, 0.44, 0.98, 0.86),
    ], shoulder=0.86, crown=0.02)

    v.greenhouse(x_ws=1.55, x_roof_f=2.30, x_roof_r=3.30, x_rear=4.55, z_belt=1.06, z_roof=1.58,
                 inset=0.18, pillars="Trim", b_pillar=True)

    # Front: closed panel, slim lights
    v.box("Trim", -0.02, 0.04, -0.60, 0.60, 0.46, 0.70)
    v.lamps("HeadLight", -0.03, 0.68, 0.78, 0.36, 0.06, front=True)
    v.lamps("LightWhite", -0.03, 0.0, 0.78, 0.5, 0.025, front=True, mirror=False)
    v.box("Trim", -0.05, 0.10, -0.80, 0.80, 0.27, 0.38)

    # Rear: wide tail bar
    v.box("TailLight", 4.66, 4.76, -0.80, 0.80, 0.84, 0.95)
    v.box("Trim", 4.60, 4.76, -0.84, 0.84, 0.32, 0.50)

    v.lightbar(2.8, length=1.0, depth=0.25, height=0.07, style="split")
    mount_mirrors(v, 1.62, 1.06)

    st = v.livery("stripe")
    v.stripe(st, 0.10, 4.62, 0.90, 1.0)
    v.livery("slick")

    v.panel("DecalDoorR", 1.6, 2.8, 0.50, 0.84, side=1, out=0.03)
    v.panel("DecalDoorL", 1.6, 2.8, 0.50, 0.84, side=-1, out=0.03)
    v.end_panel("DecalRear", 4.71, 0.5, 0.52, 0.80, front=False, out=0.03)

    v.wheels(rim_frac=0.62)
    v.seat_rows(2.1, 3.15)
    v.preview_paint = (0.9, 0.9, 0.91, 1)
    v.preview_accent = (0.03, 0.05, 0.16, 1)
    return v
