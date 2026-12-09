"""Brenner RT-P: police touring motorcycle (BMW R1250RT-P class). Original look-alike, no badges.
Model only for now (no bike physics). Two wheels in line (track 0), no arches.
"""
from ocv import Vehicle


def _slab(v, role, xb, xt, thick, yb, yt, zb, zt):
    """Slanted slab (windscreen): bottom edge at xb, top edge at xt."""
    verts = []
    for xi in (0, 1):
        for yi in (-1, 1):
            for zi in (0, 1):
                x = (xb if zi == 0 else xt) + xi * thick
                y = yi * (yb if zi == 0 else yt)
                verts.append(v.P(x, y, zb if zi == 0 else zt))
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    v._add_faces(role, verts, f)


def _ring(x, hw, zb, zm, zt, nose=0.6):
    return [(x, -hw * nose, zt), (x, hw * nose, zt), (x, hw, zm), (x, hw * 0.7, zb),
            (x, -hw * 0.7, zb), (x, -hw, zm)]


def build():
    v = Vehicle("brenner_rtp", "Brenner RT-P", length=2.22, width=0.98, height=1.43,
                wheelbase=1.51, front_overhang=0.35, track=0.0, tire_d=0.64, tire_w=0.16)
    v.no_arches = True

    # Fairing: angular loft from nose to cockpit
    v._loft("Paint", [_ring(0.42, 0.20, 0.72, 0.88, 1.04),
                      _ring(0.62, 0.30, 0.62, 0.92, 1.18),
                      _ring(0.95, 0.35, 0.55, 0.92, 1.20),
                      _ring(1.12, 0.33, 0.55, 0.90, 1.08)], cap=True)
    # Lower side panels / belly
    v.box("Paint", 0.75, 1.30, 0.28, 0.36, 0.38, 0.82, mirror=True)
    v.box("Trim", 0.75, 1.30, -0.28, 0.28, 0.32, 0.44)

    # Twin angular headlights + indicators
    v.lamps("HeadLight", 0.40, 0.12, 0.86, 0.16, 0.12, front=True)
    v.box("LightWhite", 0.395, 0.44, -0.04, 0.04, 0.90, 0.98)
    v.lamps("LightAmber", 0.52, 0.27, 0.95, 0.05, 0.05, front=True)
    # Fairing emergency lights
    v.box("LightRed", 0.50, 0.58, 0.14, 0.28, 1.06, 1.10)
    v.box("LightBlue", 0.50, 0.58, -0.28, -0.14, 1.06, 1.10)

    # Tall windscreen (Glass) + mirrors
    _slab(v, "Glass", 0.88, 1.08, 0.025, 0.28, 0.22, 1.16, 1.43)
    v.box("Paint", 0.95, 1.05, 0.33, 0.48, 1.10, 1.20, mirror=True)
    v.beam("Trim", (1.0, 0.30, 1.16), (1.0, 0.36, 1.18), 0.025, mirror=True)

    # Front wheel: fork, fender, brake
    ax = v.axle_f
    v.beam("Chrome", (ax + 0.02, 0.09, 0.32), (ax + 0.30, 0.09, 1.00), 0.05, mirror=True)
    v.box("Paint", ax - 0.30, ax + 0.30, -0.1, 0.1, 0.66, 0.72)
    v.box("Paint", ax - 0.28, ax - 0.20, -0.1, 0.1, 0.56, 0.66)
    v.cyl("Chrome", (ax, 0.0, 0.32), 0.04, 0.24, axis="y", segs=8)

    # Frame, engine, boxer heads
    v.box("Trim", 0.90, 1.40, -0.26, 0.26, 0.34, 0.66)
    v.cyl("Trim", (1.15, 0.34, 0.50), 0.115, 0.26, axis="y", segs=10, mirror=True)
    v.cyl("Chrome", (1.15, 0.45, 0.50), 0.10, 0.02, axis="y", segs=10, mirror=True)
    v.box("Chrome", 1.05, 1.25, 0.40, 0.47, 0.60, 0.70, mirror=True)  # valve covers
    v.beam("Trim", (0.70, 0.0, 1.00), (1.00, 0.0, 0.45), 0.05)

    # Tank / dash and handlebars
    v.box("Paint", 1.05, 1.52, -0.20, 0.20, 0.88, 1.10)
    v.box("Trim", 0.95, 1.12, -0.22, 0.22, 1.08, 1.18)  # dash
    v.beam("Trim", (1.12, -0.40, 1.12), (1.12, 0.40, 1.12), 0.03)
    v.cyl("Trim", (1.12, 0.41, 1.12), 0.022, 0.12, axis="y", segs=6, mirror=True)

    # Seat (wide) + passenger pad
    v.box("Trim", 1.38, 1.80, -0.22, 0.22, 0.80, 0.90)
    v.box("Trim", 1.74, 2.00, -0.17, 0.17, 0.82, 0.92)
    v.box("Paint", 1.50, 2.05, -0.16, 0.16, 0.68, 0.82)

    # Saddlebags (hard) with rear lights, rear fender, exhaust, footpegs
    v.box("Paint", 1.50, 2.15, 0.19, 0.47, 0.50, 0.90, mirror=True)
    v.box("Trim", 1.50, 2.15, 0.19, 0.47, 0.90, 0.92, mirror=True)
    v.box("LightRed", 2.14, 2.17, 0.25, 0.42, 0.72, 0.80)
    v.box("LightBlue", 2.14, 2.17, -0.42, -0.25, 0.72, 0.80)
    v.box("TailLight", 2.10, 2.15, -0.12, 0.12, 0.84, 0.92)
    ar = v.axle_r
    v.box("Paint", ar - 0.28, ar + 0.28, -0.1, 0.1, 0.66, 0.72)
    v.cyl("Chrome", (1.75, 0.38, 0.36), 0.05, 0.85, axis="x", segs=8)
    v.beam("Trim", (1.2, 0.2, 0.30), (1.4, 0.45, 0.30), 0.03, mirror=True)
    v.box("Trim", 1.28, 1.42, 0.38, 0.52, 0.28, 0.32, mirror=True)
    v.beam("Chrome", (ar - 0.05, 0.08, 0.32), (ar + 0.4, 0.08, 0.40), 0.04, mirror=True)  # swingarm
    v.antenna(1.9, 0.0, 0.98, 0.5)

    pol = v.livery("police")
    v.box(pol, 0.70, 1.05, 0.30, 0.314, 0.82, 0.98, mirror=True)
    v.box(pol, 1.55, 2.10, 0.468, 0.482, 0.66, 0.78, mirror=True)

    v.wheels(rim_frac=0.6)
    v.seat_rows(1.6)
    v.preview_paint = (0.95, 0.95, 0.96, 1)
    v.preview_accent = (0.03, 0.06, 0.2, 1)
    return v
