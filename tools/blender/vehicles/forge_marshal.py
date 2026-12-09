"""Forge Marshal: boxy full-size three-box sedan (reference: Ford Crown Victoria Police Interceptor).
Original look-alike, no badges or logos. Used by: OCSO_Sedan.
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
    v = Vehicle("forge_marshal", "Forge Marshal", length=5.38, width=1.99, height=1.45,
                wheelbase=2.91, front_overhang=1.0, track=1.62, tire_d=0.69, tire_w=0.25)
    v.body([
        (0.00, 0.34, 0.88, 0.90),
        (0.08, 0.30, 0.96, 0.97),
        (0.40, 0.28, 0.98, 0.98),
        (1.75, 0.30, 1.00, 0.98),
        (1.95, 0.30, 1.06, 0.98),
        (4.00, 0.30, 1.07, 0.98),
        (5.15, 0.33, 1.07, 0.98),
        (5.30, 0.38, 1.05, 0.95),
        (5.38, 0.45, 1.00, 0.90),
    ], shoulder=0.92, crown=0.015)

    v.greenhouse(x_ws=2.00, x_roof_f=2.55, x_roof_r=3.95, x_rear=4.35, z_belt=1.06, z_roof=1.41,
                 inset=0.12, pillars="Trim", b_pillar=True, c_pillar_x=[3.9])

    # Front: rectangular headlights, 3-bar grille, black bumper
    v.box("Trim", -0.03, 0.05, -0.45, 0.45, 0.52, 0.80)
    for z in (0.56, 0.64, 0.72):
        v.box("Chrome", -0.04, 0.0, -0.40, 0.40, z, z + 0.03)
    v.lamps("HeadLight", -0.03, 0.70, 0.72, 0.40, 0.16, front=True)
    v.lamps("LightAmber", -0.03, 0.70, 0.62, 0.40, 0.05, front=True)
    v.box("Trim", -0.07, 0.14, -0.95, 0.95, 0.28, 0.50)
    v.grille_lights(-0.04, 0.84, half=0.3)

    # Rear: wide horizontal taillights, black bumper
    v.lamps("TailLight", 5.39, 0.60, 0.80, 0.58, 0.14, front=False)
    v.box("Trim", 5.25, 5.45, -0.95, 0.95, 0.30, 0.55)
    v.rear_deck_lights(4.42, 1.08, half=0.5, w=0.3)

    # Police upfit
    v.pushbar(z_low=0.32, z_high=0.9, half=0.46, depth=0.14)
    v.lightbar(3.25, length=1.4, depth=0.32, style="split")
    for sy in (1, -1):
        v.spotlight(2.02, sy * 0.99, 1.12)
    mount_mirrors(v, 2.08, 1.06)
    v.antenna(4.7, 0.3, 1.07)
    v.antenna(4.9, -0.3, 1.07, 0.4)
    v.antenna(3.3, 0.25, v.meta["roofZ"])

    bw = v.livery("bw")
    v.stripe(bw, 1.95, 3.45, 0.50, 1.05)
    v.stripe(bw, 3.45, 4.05, 0.82, 1.05)
    v.hood_cover(bw, 0.15, 1.75)
    v.hood_cover(bw, 4.45, 5.28)
    st = v.livery("stripe")
    v.stripe(st, 0.10, 5.28, 0.88, 1.0)
    v.livery("slick")

    v.panel("DecalDoorR", 2.2, 3.2, 0.50, 0.84, side=1, out=0.03)
    v.panel("DecalDoorL", 2.2, 3.2, 0.50, 0.84, side=-1, out=0.03)
    v.end_panel("DecalRear", 5.38, 0.5, 0.55, 0.77, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.65, 3.55)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
