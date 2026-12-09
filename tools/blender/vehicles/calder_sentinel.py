"""Calder Sentinel PPV: full-size police SUV (reference: 2021+ Chevrolet Tahoe PPV).
Original look-alike: proportions from the real truck, no badges, logos or exact grille shape.
Used by: GPD_SUV, OCSO_SUV.
"""
from ocv import Vehicle


def build():
    v = Vehicle("calder_sentinel", "Calder Sentinel PPV", length=5.35, width=2.06, height=1.93,
                wheelbase=3.07, front_overhang=0.97, track=1.74, tire_d=0.80, tire_w=0.28)

    # Lower body: blunt nose, long flat hood, slab sides, square rear
    v.body([
        (0.00, 0.36, 1.02, 0.93),
        (0.07, 0.30, 1.12, 1.00),
        (0.30, 0.28, 1.20, 1.02),
        (1.75, 0.30, 1.25, 1.03),
        (4.90, 0.33, 1.24, 1.03),
        (5.25, 0.40, 1.20, 1.01),
        (5.35, 0.48, 1.12, 0.96),
    ], shoulder=0.9, crown=0.02)

    # Cabin: steep windshield, long flat roof, near-vertical hatch glass
    v.greenhouse(x_ws=1.78, x_roof_f=2.55, x_roof_r=5.10, x_rear=5.28, z_belt=1.24, z_roof=1.86,
                 inset=0.13, pillars="Trim", c_pillar_x=[4.15])

    # Front fascia: big blacked-out grille, slim headlights on top, black lower bumper
    v.box("Trim", -0.03, 0.04, -0.62, 0.62, 0.58, 0.98)            # grille
    v.box("Chrome", -0.04, 0.0, -0.62, 0.62, 0.79, 0.82)           # grille bar
    v.lamps("HeadLight", -0.03, 0.76, 0.94, 0.34, 0.08, front=True)  # slim LED headlights
    v.lamps("LightWhite", -0.03, 0.80, 0.70, 0.05, 0.22, front=True)  # vertical DRL
    v.box("Trim", -0.06, 0.12, -0.98, 0.98, 0.26, 0.52)             # lower bumper
    v.grille_lights(-0.04, 0.64, half=0.45)

    # Rear: tall corner taillights, black bumper
    v.lamps("TailLight", 5.36, 0.90, 0.78, 0.12, 0.42, front=False)
    v.box("Trim", 5.25, 5.42, -0.98, 0.98, 0.30, 0.55)
    v.rear_deck_lights(5.27, 1.70, half=0.55, w=0.3)                 # rear glass lights

    # Police upfit
    v.pushbar(z_low=0.30, z_high=1.02, half=0.48, depth=0.16)
    v.lightbar(3.05, length=1.37, style="white_center")
    v.spotlight(2.0, 1.08, 1.32)
    v.mirrors(2.05, 1.03, 1.28)
    v.antenna(4.6, 0.25, v.meta["roofZ"])
    v.antenna(4.8, -0.25, v.meta["roofZ"], 0.35)

    # Side trim: black running board and door handles
    v.box("Trim", 1.75, 3.95, 0.98, 1.10, 0.33, 0.38, mirror=True)

    # Liveries (server keeps the one the config asks for, colored with the config accent)
    bw = v.livery("bw")              # black-and-white: doors + hood in accent
    v.stripe(bw, 1.50, 3.52, 0.34, 1.23)
    v.hood_cover(bw, 0.30, 1.72)
    stripe = v.livery("stripe")      # body color with a bold side band
    v.stripe(stripe, 0.10, 5.25, 0.90, 1.08)
    v.livery("slick")                # no livery geometry: unmarked

    # Door text panels (server writes POLICE / SHERIFF on these)
    v.panel("DecalDoorR", 2.05, 3.30, 0.80, 1.12, side=1, out=0.03)
    v.panel("DecalDoorL", 2.05, 3.30, 0.80, 1.12, side=-1, out=0.03)
    v.end_panel("DecalRear", 5.35, 0.5, 0.92, 1.12, front=False, out=0.03)

    v.wheels(rim_frac=0.6)
    v.seat_rows(2.55, 3.55)
    v.preview_paint = (0.92, 0.92, 0.93, 1)
    v.preview_accent = (0.02, 0.02, 0.025, 1)
    return v
