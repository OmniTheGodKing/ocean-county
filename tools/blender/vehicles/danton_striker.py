"""Danton Striker Pursuit: low wide 4-door pursuit sedan (reference: Dodge Charger Pursuit 2015-2023).
Original look-alike, no badges or logos. Used by: GPD_Sedan, CSHP_Interceptor, SBI_Unmarked.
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


def slab(v, role, pts, belt, roof, inset, thick=0.03, out=0.012):
    def y_at(x, z):
        return v.half_width(x, belt) - 0.02 - inset * (z - belt) / (roof - belt)
    n = len(pts)
    for s in (1, -1):
        verts = [v.P(x, s * (y_at(x, z) + out), z) for x, z in pts] + \
                [v.P(x, s * (y_at(x, z) + out - thick), z) for x, z in pts]
        faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
        v._add_faces(role, verts, faces)


def build():
    v = Vehicle("danton_striker", "Danton Striker Pursuit", length=5.09, width=1.90, height=1.48,
                wheelbase=3.06, front_overhang=0.97, track=1.60, tire_d=0.70, tire_w=0.26)
    v.body([
        (0.00, 0.30, 0.84, 0.80),
        (0.10, 0.26, 0.92, 0.90),
        (0.45, 0.24, 0.98, 0.94),
        (1.90, 0.26, 1.04, 0.95),
        (3.90, 0.27, 1.05, 0.95),
        (4.30, 0.28, 1.07, 0.95),
        (4.80, 0.30, 1.08, 0.94),
        (5.00, 0.38, 1.05, 0.90),
        (5.09, 0.45, 1.00, 0.86),
    ], shoulder=0.93, crown=0.02)

    belt, roof, inset = 1.04, 1.43, 0.17
    v.greenhouse(x_ws=1.90, x_roof_f=2.55, x_roof_r=3.50, x_rear=4.15, z_belt=belt, z_roof=roof,
                 inset=inset, pillars="Trim", b_pillar=True)
    # body-colored C pillar sloping down to a short raised deck
    slab(v, "Paint", [(3.45, belt + 0.02), (3.45, roof), (4.15, belt + 0.02)], belt, roof, inset, thick=0.04)

    # Front
    v.box("Trim", -0.03, 0.05, -0.62, 0.62, 0.38, 0.62)
    v.box("Trim", -0.03, 0.05, -0.40, 0.40, 0.66, 0.74)
    v.lamps("HeadLight", -0.03, 0.62, 0.76, 0.44, 0.07, front=True)
    v.lamps("LightWhite", -0.03, 0.62, 0.70, 0.44, 0.03, front=True)
    v.box("Trim", -0.05, 0.12, -0.82, 0.82, 0.26, 0.36)
    v.grille_lights(-0.04, 0.68, half=0.34)

    # Rear: tail band on the deck
    v.box("TailLight", 5.07, 5.14, -0.78, 0.78, 0.88, 0.95)
    v.box("Trim", 5.00, 5.15, -0.84, 0.84, 0.32, 0.50)
    v.rear_deck_lights(4.70, 1.08, half=0.45, w=0.3)

    # Police upfit
    v.pushbar(z_low=0.30, z_high=0.64, half=0.4, depth=0.12)
    v.lightbar(3.0, length=1.2, depth=0.25, height=0.08, style="split")
    v.spotlight(1.95, v.half_width(1.95, 1.0) + 0.0, 1.08)
    mount_mirrors(v, 2.0, belt)
    v.antenna(4.2, 0.25, 1.07)
    v.antenna(4.3, -0.25, 1.07, 0.35)

    # door seams: front door, B pillar, rear door end
    seam(v, 1.95, 0.46, 1.0)
    seam(v, 2.95, 0.46, 1.0)
    seam(v, 3.62, 0.80, 1.0)

    bw = v.livery("bw")
    v.stripe(bw, 1.98, 3.55, 0.46, 1.03)      # front + rear door
    v.stripe(bw, 3.55, 3.90, 0.80, 1.03)      # rear door above the arch
    v.hood_cover(bw, 0.20, 1.85)
    v.hood_cover(bw, 4.35, 4.95)
    st = v.livery("stripe")
    v.stripe(st, 0.10, 5.05, 0.84, 0.96)
    tt = v.livery("twotone")
    v.stripe(tt, 0.30, 5.0, 0.84, 1.04)
    v.hood_cover(tt, 0.30, 1.85)
    v.livery("slick")

    v.panel("DecalDoorR", 2.0, 2.9, 0.46, 0.80, side=1, out=0.04)
    v.panel("DecalDoorL", 2.0, 2.9, 0.46, 0.80, side=-1, out=0.04)
    v.end_panel("DecalRear", 5.09, 0.5, 0.52, 0.82, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.5, 3.35)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
