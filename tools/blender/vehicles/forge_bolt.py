"""Forge Bolt GT: sports coupe (Mustang class, original). No badges.
Used by: Sports (livery "stripes").
"""
from ocv import Vehicle


def build():
    v = Vehicle("forge_bolt", "Forge Bolt GT", length=4.8, width=1.92, height=1.4,
                wheelbase=2.72, front_overhang=0.9, track=1.6, tire_d=0.72, tire_w=0.28)

    v.body([
        (0.00, 0.36, 0.58, 0.74),
        (0.06, 0.27, 0.70, 0.87),
        (0.35, 0.22, 0.80, 0.93),
        (1.00, 0.22, 0.90, 0.93),
        (1.80, 0.22, 0.97, 0.94),
        (3.50, 0.22, 1.00, 0.96),
        (4.35, 0.24, 1.00, 0.97),
        (4.70, 0.32, 0.96, 0.92),
        (4.80, 0.40, 0.88, 0.84),
    ], shoulder=0.84, crown=0.02)

    # fastback: roof slopes all the way down to the deck
    v.greenhouse(x_ws=1.75, x_roof_f=2.45, x_roof_r=3.7, x_rear=4.3, z_belt=0.99, z_roof=1.365,
                 inset=0.3, pillars="Trim", b_pillar=False, c_pillar_x=None)
    roofZ = v.meta["roofZ"]

    # Front: low wide mouth, angry narrow lamps, splitter
    v.box("Trim", -0.02, 0.05, -0.62, 0.62, 0.40, 0.58)
    v.box("Chrome", -0.03, 0.03, -0.62, 0.62, 0.58, 0.60)
    v.lamps("HeadLight", -0.02, 0.74, 0.60, 0.30, 0.10, front=True)
    v.lamps("LightWhite", -0.02, 0.74, 0.55, 0.30, 0.025, front=True)
    v.box("Trim", -0.06, 0.12, -0.90, 0.90, 0.24, 0.40)   # splitter
    v.box("Trim", -0.07, 0.06, -0.84, 0.84, 0.20, 0.25)
    v.box("LightAmber", -0.04, 0.02, 0.62, 0.78, 0.30, 0.36, mirror=True)
    # hood vents
    for s in (-1, 1):
        v.box("Trim", 1.0, 1.55, s * 0.30 - 0.12, s * 0.30 + 0.12, 0.99, 1.0)

    # Rear: wide light bar, diffuser, quad pipes, small ducktail
    v.lamps("TailLight", 4.81, 0.70, 0.83, 0.38, 0.11, front=False)
    v.box("TailLight", 4.78, 4.83, -0.32, 0.32, 0.85, 0.88)
    v.box("Trim", 4.70, 4.90, -0.86, 0.86, 0.26, 0.50)
    v.box("Trim", 4.60, 4.82, -0.78, 0.78, 0.94, 0.99)  # ducktail lip
    v.cyl("Chrome", (4.86, 0.35, 0.34), 0.05, 0.12, axis="x", segs=8, mirror=True)
    v.cyl("Chrome", (4.86, 0.50, 0.34), 0.05, 0.12, axis="x", segs=8, mirror=True)

    # Doors: only 2, long, handles, scoop
    for s in (1, -1):
        v.panel("Trim", 1.75, 1.765, 0.42, 0.98, side=s, out=0.008)
        v.panel("Trim", 3.05, 3.065, 0.42, 0.98, side=s, out=0.008)
        v.panel("Trim", 3.55, 3.85, 0.62, 0.74, side=s, out=0.01)  # side scoop
    hw = v.half_width(2.7, 0.88)
    v.box("Chrome", 2.7, 2.86, hw, hw + 0.03, 0.88, 0.91, mirror=True)
    v.box("Trim", 1.0, 3.9, 0.94, 0.99, 0.20, 0.26, mirror=True)
    v.box("Paint", 1.78, 1.96, 0.78, 1.10, 0.97, 1.09, mirror=True)
    v.beam("Trim", (1.88, 0.92, 1.01), (1.88, 0.97, 1.04), 0.03, mirror=True)

    # Twin racing stripes: hood, roof, deck
    st = v.livery("stripes")
    import ocv as _o

    def ribbon(x0, x1, y0, y1, steps):
        for sgn in (1, -1):
            verts, faces = [], []
            for i in range(steps + 1):
                x = _o.lerp(x0, x1, i / steps)
                _, z0, z1, hw_ = v._station_at(x)
                for y in (y0, y1):
                    ya = y * sgn
                    zz = z1 + 0.02 * (1 - abs(ya) / (hw_ * v.shoulder)) + 0.012
                    verts.append(v.P(x, ya, zz))
            for i in range(steps):
                a = i * 2
                faces.append((a, a + 1, a + 3, a + 2) if sgn > 0 else (a + 2, a + 3, a + 1, a))
            v._add_faces(st, verts, faces)

    for (ya, yb) in ((0.10, 0.24),):
        ribbon(0.20, 1.72, ya, yb, 8)
        ribbon(4.30, 4.72, ya, yb, 3)
        for sgn in (1, -1):
            y0, y1 = sorted((ya * sgn, yb * sgn))
            v.box(st, 2.40, 3.65, y0, y1, roofZ, roofZ + 0.012)

    v.panel("DecalDoorR", 2.1, 2.95, 0.52, 0.86, side=1, out=0.025)
    v.panel("DecalDoorL", 2.1, 2.95, 0.52, 0.86, side=-1, out=0.025)

    v.wheels(rim_frac=0.68)
    v.seat_rows(2.2, 3.2)
    v.preview_paint = (0.72, 0.08, 0.10, 1)
    v.preview_accent = (0.95, 0.95, 0.95, 1)
    return v
