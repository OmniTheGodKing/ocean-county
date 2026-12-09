"""Ocean County vehicle generator library (runs inside Blender 5.x).

Every vehicle is built from code so it can be rebuilt, tweaked and re-exported any time.
Specs live in tools/blender/vehicles/<model_id>.py and call the Vehicle API below.

Coordinates in the API are METERS, the way you'd read a spec sheet:
  x = distance back from the front bumper (0 = front tip, grows toward the rear)
  y = sideways from the centerline (+ = right side)
  z = height above the ground
Most helpers take y as a half-width and mirror to both sides.

Output is in STUDS at 0.34 m per stud (Roblox characters are about 5 studs tall),
with the wheelbase midpoint at the origin, ground at Z = 0 and the front toward +Y.
FBX export converts to Roblox axes (Y up, front toward -Z).

Mesh parts are merged per ROLE. The role is the object name Roblox sees, and the server
colors and flashes parts by that name (see src/server/VehicleService.luau):
  Paint      body color (config color / Mod Shop paint)
  Accent     livery color (config accent): doors, stripes, two-tone panels
  Glass, Trim (black plastic), Chrome, Interior, Rubber, Rim
  HeadLight, TailLight, LightWhite, LightAmber   always-neon lamps
  LightRed, LightBlue   emergency lights (flash in alternation)
  DecalDoorL, DecalDoorR, DecalHood, DecalRear   flat panels the server writes livery text on
  Wheel      one wheel at the origin, cloned onto every physics wheel by the server
  MarkFront, MarkRear   tiny markers the server uses to line the mesh up with the chassis
"""

import bpy
import bmesh
import json
import math
import os
from mathutils import Vector, Matrix

M_PER_STUD = 0.34
S = 1.0 / M_PER_STUD

ROLE_COLORS = {
    "Paint": (0.85, 0.85, 0.86, 1), "Accent": (0.05, 0.08, 0.2, 1),
    "Glass": (0.05, 0.07, 0.09, 1), "Trim": (0.03, 0.03, 0.03, 1),
    "Chrome": (0.75, 0.75, 0.78, 1), "Interior": (0.06, 0.06, 0.07, 1),
    "Rubber": (0.02, 0.02, 0.02, 1), "Rim": (0.55, 0.56, 0.58, 1),
    "HeadLight": (1.0, 0.97, 0.88, 1), "TailLight": (0.8, 0.02, 0.02, 1),
    "LightWhite": (1, 1, 1, 1), "LightAmber": (1.0, 0.55, 0.0, 1),
    "LightRed": (1.0, 0.05, 0.05, 1), "LightBlue": (0.05, 0.25, 1.0, 1),
    "DecalDoorL": (0.9, 0.9, 0.9, 1), "DecalDoorR": (0.9, 0.9, 0.9, 1),
    "DecalHood": (0.9, 0.9, 0.9, 1), "DecalRear": (0.9, 0.9, 0.9, 1),
    "Wheel": (0.02, 0.02, 0.02, 1), "Mark": (1, 0, 1, 1),
}
EMISSIVE = {"HeadLight", "TailLight", "LightWhite", "LightAmber", "LightRed", "LightBlue"}
CUT_BY_ARCHES = {"Paint", "Accent", "Trim"}

MAX_TRIS_PER_PART = 9000  # Roblox MeshPart limit is 20k; stay well under


def lerp(a, b, t):
    return a + (b - a) * t


class Vehicle:
    def __init__(self, model_id, name, length, width, height, wheelbase, front_overhang,
                 track, tire_d, tire_w=0.26, clearance=0.2):
        self.id = model_id
        self.name = name
        self.L, self.W, self.H = length, width, height
        self.wb = wheelbase
        self.fo = front_overhang            # front bumper to front axle
        self.track = track
        self.tire_r = tire_d / 2
        self.tire_w = tire_w
        self.clearance = clearance
        self.axle_f = front_overhang
        self.axle_r = front_overhang + wheelbase
        self.mid = (self.axle_f + self.axle_r) / 2
        self.parts = {}                     # role -> bmesh
        self.stations = None                # lower body loft stations
        self.arches = []                    # (x, radius) cut out of body roles
        self.seats = []                     # rows: x positions
        self.meta = {}
        self.no_arches = False
        self.liveries = []                  # livery names this model ships (Livery_<name> parts)
        self.preview_livery = None          # which one the preview render shows
        self.preview_paint = (0.9, 0.9, 0.91, 1)
        self.preview_accent = (0.03, 0.05, 0.16, 1)

    def livery(self, name):
        """Start a livery variant. Geometry added with role=self.livery('bw') goes in Livery_bw.
        The server keeps only the livery the vehicle config asks for and colors it with accent."""
        if name not in self.liveries:
            self.liveries.append(name)
        if self.preview_livery is None:
            self.preview_livery = name
        return "Livery_" + name

    # -- coordinate helpers ------------------------------------------------
    def P(self, x, y, z):
        """Meters (spec frame) -> studs (Blender frame)."""
        return Vector(((y) * S, (self.mid - x) * S, z * S))

    def bm(self, role):
        if role not in self.parts:
            self.parts[role] = bmesh.new()
        return self.parts[role]

    # -- raw geometry --------------------------------------------------------
    def _add_faces(self, role, verts, faces, smooth=False):
        b = self.bm(role)
        vs = [b.verts.new(v) for v in verts]
        for f in faces:
            try:
                face = b.faces.new([vs[i] for i in f])
                face.smooth = smooth
            except ValueError:
                pass

    def box(self, role, x0, x1, y0, y1, z0, z1, mirror=False):
        """Axis-aligned box in meters. mirror=True also adds it at -y."""
        def one(ya, yb):
            v = [self.P(x, y, z) for x in (x0, x1) for y in (ya, yb) for z in (z0, z1)]
            # index = xi*4 + yi*2 + zi
            f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
            self._add_faces(role, v, f)
        one(y0, y1)
        if mirror:
            one(-y1, -y0)

    def beam(self, role, p0, p1, thick, mirror=False):
        """Square bar between two meter-space points (pillars, push bars, ladders)."""
        def one(a, b):
            A, B = self.P(*a), self.P(*b)
            d = (B - A)
            if d.length < 1e-6:
                return
            d.normalize()
            up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
            s1 = d.cross(up).normalized() * (thick * S / 2)
            s2 = d.cross(s1).normalized() * (thick * S / 2)
            v = [A + s1 + s2, A + s1 - s2, A - s1 - s2, A - s1 + s2,
                 B + s1 + s2, B + s1 - s2, B - s1 - s2, B - s1 + s2]
            f = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
            self._add_faces(role, v, f)
        one(p0, p1)
        if mirror:
            one((p0[0], -p0[1], p0[2]), (p1[0], -p1[1], p1[2]))

    def cyl(self, role, center, radius, length, axis="y", segs=16, mirror=False):
        """Cylinder in meters. axis: 'x' (along car), 'y' (sideways), 'z' (up)."""
        def one(c):
            C = self.P(*c)
            r, h = radius * S, length * S / 2
            if axis == "y":
                u, v, a = Vector((0, 1, 0)), Vector((0, 0, 1)), Vector((1, 0, 0))
            elif axis == "x":
                u, v, a = Vector((1, 0, 0)), Vector((0, 0, 1)), Vector((0, 1, 0))
            else:
                u, v, a = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
            ring = [(math.cos(2 * math.pi * i / segs), math.sin(2 * math.pi * i / segs)) for i in range(segs)]
            verts = [C + (u * c_ + v * s_) * r - a * h for c_, s_ in ring] + \
                    [C + (u * c_ + v * s_) * r + a * h for c_, s_ in ring]
            faces = [tuple(range(segs))[::-1], tuple(range(segs, 2 * segs))]
            for i in range(segs):
                j = (i + 1) % segs
                faces.append((i, j, segs + j, segs + i))
            self._add_faces(role, verts, faces, smooth=True)
        one(center)
        if mirror:
            one((center[0], -center[1], center[2]))

    def panel(self, role, x0, x1, z0, z1, y=None, side=1, out=0.012):
        """Flat panel hugging the body side (y=None: follows the body surface)."""
        xm, zm = (x0 + x1) / 2, (z0 + z1) / 2
        yy = (y if y is not None else self.half_width(xm, zm)) + out
        v = [self.P(x, side * yy, z) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]
        f = [(3, 2, 1, 0)] if side > 0 else [(0, 1, 2, 3)]  # outward normals (Roblox draws one side)
        self._add_faces(role, v, f)

    def top_panel(self, role, x0, x1, hw, z=None, out=0.012):
        xm = (x0 + x1) / 2
        zz = (z if z is not None else self.top_z(xm)) + out
        v = [self.P(x, y, zz) for x, y in ((x0, -hw), (x1, -hw), (x1, hw), (x0, hw))]
        self._add_faces(role, v, [(0, 1, 2, 3)])

    def end_panel(self, role, x, hw, z0, z1, front=True, out=0.012):
        xx = x - out if front else x + out
        v = [self.P(xx, y, z) for y, z in ((-hw, z0), (hw, z0), (hw, z1), (-hw, z1))]
        self._add_faces(role, v, [(3, 2, 1, 0)] if front else [(0, 1, 2, 3)])

    # -- body loft -----------------------------------------------------------
    def body(self, stations, role="Paint", shoulder=0.85, crown=0.03):
        """Lower body loft. stations: list of (x, z_bottom, z_top, half_width), front to rear.
        shoulder: how much the top edge pulls in (1 = square box, 0.8 = rounded)."""
        self.stations = stations
        self.shoulder = shoulder
        rings = [self._section(*st, shoulder=shoulder, crown=crown) for st in stations]
        self._loft(role, rings, cap=True)

    def _section(self, x, z0, z1, hw, shoulder=0.85, crown=0.03):
        h = z1 - z0
        half = [
            (hw * 0.9, z0),
            (hw, z0 + 0.18 * h),
            (hw, z0 + 0.72 * h),
            (hw * (1 - (1 - shoulder) * 0.35), z0 + 0.93 * h),
            (hw * shoulder, z1),
        ]
        pts = [(0, z0)] + half + [(0, z1 + crown)] + [(-y, z) for y, z in reversed(half)]
        return [(x, y, z) for y, z in pts]

    def _loft(self, role, rings, cap=True, smooth=False):
        b = self.bm(role)
        n = len(rings[0])
        vr = [[b.verts.new(self.P(*p)) for p in r] for r in rings]
        for a, c in zip(vr, vr[1:]):
            for i in range(n):
                j = (i + 1) % n
                try:
                    f = b.faces.new((a[i], a[j], c[j], c[i]))
                    f.smooth = smooth
                except ValueError:
                    pass
        if cap:
            for ring, rev in ((vr[0], True), (vr[-1], False)):
                try:
                    b.faces.new(ring[::-1] if rev else ring)
                except ValueError:
                    pass

    def _station_at(self, x):
        st = self.stations
        if x <= st[0][0]:
            return st[0]
        for a, c in zip(st, st[1:]):
            if a[0] <= x <= c[0]:
                t = (x - a[0]) / max(1e-6, c[0] - a[0])
                return tuple(lerp(a[i], c[i], t) for i in range(4))
        return st[-1]

    def half_width(self, x, z):
        """Body half-width at a point (meters), for hugging panels and stripes."""
        _, z0, z1, hw = self._station_at(x)
        sec = self._section(x, z0, z1, hw, shoulder=self.shoulder)
        side = [(p[1], p[2]) for p in sec[1:6]]
        if z <= side[0][1]:
            return side[0][0]
        for (ya, za), (yb, zb) in zip(side, side[1:]):
            if za <= z <= zb:
                return lerp(ya, yb, (z - za) / max(1e-6, zb - za))
        return side[-1][0]

    def top_z(self, x):
        return self._station_at(x)[2]

    def stripe(self, role, x0, x1, z0, z1, steps=10, out=0.014):
        """Livery band on both sides that follows the body curve (doors, stripes, two-tone)."""
        for side in (1, -1):
            v, f = [], []
            R = 7  # rows, so the band wraps the bulge of the body side
            for i in range(steps + 1):
                x = lerp(x0, x1, i / steps)
                for k in range(R):
                    z = lerp(z0, z1, k / (R - 1))
                    v.append(self.P(x, side * (self.half_width(x, z) + out), z))
            for i in range(steps):
                for k in range(R - 1):
                    a, b_, c, d = i * R + k, (i + 1) * R + k, (i + 1) * R + k + 1, i * R + k + 1
                    f.append((d, c, b_, a) if side > 0 else (a, b_, c, d))
            self._add_faces(role, v, f)

    def hood_cover(self, role, x0, x1, steps=8, out=0.014):
        """Livery over the top of the hood/trunk between x0 and x1 (e.g. black hood)."""
        v, f = [], []
        for i in range(steps + 1):
            x = lerp(x0, x1, i / steps)
            _, z0, z1, hw = self._station_at(x)
            sec = self._section(x, z0, z1, hw, shoulder=self.shoulder)
            top = [sec[4], sec[5], sec[6], sec[7], sec[8]]  # shoulder-to-shoulder over the top
            for p in top:
                v.append(self.P(p[0], p[1], p[2] + out))
        n = 5
        for i in range(steps):
            for j in range(n - 1):
                a = i * n + j
                f.append((a, a + 1, a + n + 1, a + n))
        self._add_faces(role, v, f)

    # -- greenhouse ----------------------------------------------------------
    def greenhouse(self, x_ws, x_roof_f, x_roof_r, x_rear, z_belt, z_roof, inset=0.12,
                   pillars="Trim", roof_role="Paint", b_pillar=True, c_pillar_x=None, hw_belt=None):
        """Cabin glass with a painted roof and pillars.
        x_ws: windshield base, x_roof_f/x_roof_r: roof edges, x_rear: rear glass base.
        inset: how much the roof pulls in from the beltline on each side (tumblehome)."""
        def hwb(x):
            return (hw_belt if hw_belt else self.half_width(x, z_belt)) - 0.02
        def ring(x, zt, in_t):
            hb = hwb(x)
            ht = hb - in_t
            return [(x, hb, z_belt), (x, ht, zt), (x, -ht, zt), (x, -hb, z_belt)]
        e = 0.02
        rings = [ring(x_ws, z_belt + e, 0.0), ring(x_roof_f, z_roof, inset),
                 ring(x_roof_r, z_roof, inset), ring(x_rear, z_belt + e, 0.0)]
        self._loft("Glass", rings, cap=True)
        # roof skin
        hf, hr = hwb(x_roof_f) - inset, hwb(x_roof_r) - inset
        t = 0.035
        v = [self.P(x_roof_f - 0.03, -hf - 0.01, z_roof + t), self.P(x_roof_r + 0.03, -hr - 0.01, z_roof + t),
             self.P(x_roof_r + 0.03, hr + 0.01, z_roof + t), self.P(x_roof_f - 0.03, hf + 0.01, z_roof + t),
             self.P(x_roof_f - 0.03, -hf - 0.01, z_roof - 0.01), self.P(x_roof_r + 0.03, -hr - 0.01, z_roof - 0.01),
             self.P(x_roof_r + 0.03, hr + 0.01, z_roof - 0.01), self.P(x_roof_f - 0.03, hf + 0.01, z_roof - 0.01)]
        self._add_faces(roof_role, v, [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)])
        # pillars
        pw = 0.07
        self.beam(pillars, (x_ws, hwb(x_ws) + 0.01, z_belt), (x_roof_f, hwb(x_roof_f) - inset + 0.01, z_roof), pw, mirror=True)
        self.beam(pillars, (x_rear, hwb(x_rear) + 0.01, z_belt), (x_roof_r, hwb(x_roof_r) - inset + 0.01, z_roof), pw * 1.6, mirror=True)
        if b_pillar:
            xb = lerp(x_roof_f, x_roof_r, 0.42)
            self.beam(pillars, (xb, hwb(xb) + 0.015, z_belt), (xb, hwb(xb) - inset + 0.015, z_roof), pw * 1.3, mirror=True)
        if c_pillar_x:
            for xc in c_pillar_x:
                self.beam(pillars, (xc, hwb(xc) + 0.015, z_belt), (xc, hwb(xc) - inset + 0.015, z_roof), pw * 1.6, mirror=True)
        # dark interior so the glass isn't hollow
        hi = min(hwb(x_roof_f), hwb(x_roof_r)) - inset - 0.05
        self.box("Interior", x_roof_f, x_roof_r, -hi, hi, z_belt - 0.3, z_roof - 0.08)
        self.meta["roofZ"] = z_roof + t
        self.meta["roofX"] = (x_roof_f, x_roof_r)
        self.meta["roofHalfWidth"] = min(hf, hr)

    # -- wheels --------------------------------------------------------------
    def wheels(self, rim_frac=0.62, rim_role="Rim", dual_rear=False):
        r, w = self.tire_r, self.tire_w
        self.arches = [(self.axle_f, r + 0.07), (self.axle_r, r + 0.07)]
        self.dual_rear = dual_rear
        # one exported wheel at the origin, axis along Blender X (sideways)
        b = bmesh.new()
        segs = 20
        def ring(radius, yoff):
            return [Vector((yoff * S, math.cos(2 * math.pi * i / segs) * radius * S,
                            math.sin(2 * math.pi * i / segs) * radius * S)) for i in range(segs)]
        prof = [(r * 0.86, -w / 2), (r, -w / 2 + 0.04), (r, w / 2 - 0.04), (r * 0.86, w / 2)]
        rings = [[b.verts.new(p) for p in ring(rad, yo)] for rad, yo in prof]
        for a, c in zip(rings, rings[1:]):
            for i in range(segs):
                j = (i + 1) % segs
                b.faces.new((a[i], a[j], c[j], c[i])).smooth = True
        self._wheel_tire = b
        rb = bmesh.new()
        rr = r * rim_frac
        for side in (1, -1):
            outer = [rb.verts.new(p) for p in ring(rr, side * (w / 2 - 0.01))]
            inner = [rb.verts.new(p) for p in ring(rr, side * (w / 2 - 0.07))]
            hub = rb.verts.new(Vector((side * (w / 2 + 0.005) * S, 0, 0)))
            for i in range(segs):
                j = (i + 1) % segs
                tri = (outer[i], outer[j], hub) if side > 0 else (outer[j], outer[i], hub)
                rb.faces.new(tri)
                rb.faces.new((inner[i], inner[j], outer[j], outer[i]) if side > 0 else (outer[i], outer[j], inner[j], inner[i]))
            for k in range(5):  # spokes
                ang = 2 * math.pi * k / 5
                d = Vector((0, math.cos(ang), math.sin(ang)))
                for q in (0.35, 0.8):
                    c = Vector((side * (w / 2 + 0.01) * S, 0, 0)) + d * rr * q * S
                    s_ = 0.035 * S
                    for dv in ((s_, s_, s_),):
                        pass
                    bmesh.ops.create_cube(rb, size=0.07 * S, matrix=Matrix.Translation(c))
        self._wheel_rim = rb
        self._rim_role = rim_role
        self.meta["wheelRadius"] = r * S
        self.meta["wheelWidth"] = w * S

    # -- common police / vehicle details ----------------------------------------
    def lightbar(self, x, length=1.3, z=None, depth=0.3, height=0.1, style="split"):
        """Low-profile roof bar centered at x. style 'split' = red driver side, blue passenger."""
        z = z if z is not None else self.meta.get("roofZ", self.H)
        hl = length / 2
        self.box("Trim", x - depth / 2, x + depth / 2, -hl, hl, z, z + 0.04)
        for i in (-1, 1):
            self.box("Trim", x - 0.06, x + 0.06, i * (hl - 0.25) - 0.04, i * (hl - 0.25) + 0.04, z - 0.03, z + 0.01)
        seg = (length - 0.1) / 6
        for k in range(6):
            y0 = -hl + 0.05 + k * seg
            role = "LightRed" if k < 3 else "LightBlue"
            if style == "white_center" and k in (2, 3):
                role = "LightWhite"
            self.box(role, x - depth / 2 + 0.015, x + depth / 2 - 0.015, y0 + 0.01, y0 + seg - 0.01, z + 0.04, z + 0.04 + height)
        self.meta["lightbarX"] = x

    def pushbar(self, z_low=0.35, z_high=0.95, half=0.42, depth=0.12):
        """Black push bumper ahead of the front bumper."""
        x = -depth
        self.beam("Trim", (x, half, z_low), (x, half, z_high), 0.07, mirror=True)
        self.beam("Trim", (x, -half, z_high - 0.08), (x, half, z_high - 0.08), 0.06)
        self.beam("Trim", (x, -half, (z_low + z_high) / 2), (x, half, (z_low + z_high) / 2), 0.06)
        self.beam("Trim", (x, half, z_low + 0.05), (0.05, half, z_low + 0.05), 0.06, mirror=True)
        self.box("LightRed", x - 0.035, x + 0.0, half - 0.12, half - 0.02, z_high - 0.22, z_high - 0.14)
        self.box("LightBlue", x - 0.035, x + 0.0, -half + 0.02, -half + 0.12, z_high - 0.22, z_high - 0.14)

    def grille_lights(self, x, z, half=0.25, w=0.12, h=0.04):
        self.box("LightRed", x - 0.02, x + 0.01, half - w, half, z, z + h)
        self.box("LightBlue", x - 0.02, x + 0.01, -half, -half + w, z, z + h)

    def rear_deck_lights(self, x, z, half=0.35, w=0.2, h=0.04):
        self.box("LightRed", x - 0.01, x + 0.02, half - w, half, z, z + h)
        self.box("LightBlue", x - 0.01, x + 0.02, -half, -half + w, z, z + h)

    def spotlight(self, x, y, z):
        self.cyl("Chrome", (x, y, z), 0.06, 0.14, axis="x", segs=10)
        self.beam("Trim", (x + 0.07, y, z), (x + 0.15, y - 0.06, z - 0.08), 0.025)

    def mirrors(self, x, y, z):
        self.box("Trim", x, x + 0.1, y, y + 0.2, z, z + 0.14, mirror=True)
        self.beam("Trim", (x + 0.05, y - 0.1, z + 0.03), (x + 0.05, y + 0.02, z + 0.06), 0.04, mirror=True)

    def antenna(self, x, y, z, length=0.45):
        self.beam("Trim", (x, y, z), (x + 0.03, y, z + length), 0.012)

    def lamps(self, role, x, y, z, w, h, front=True, mirror=True, depth=0.05):
        """Head/tail lamp pair. front=True places it on a forward-facing surface at x."""
        x0, x1 = (x - 0.01, x + depth) if front else (x - depth, x + 0.01)
        self.box(role, x0, x1, y - w / 2, y + w / 2, z, z + h, mirror=mirror)

    def seat_rows(self, *xs):
        self.seats = list(xs)

    # -- finishing -----------------------------------------------------------
    def finish(self, collection_name=None):
        """Turn the role meshes into Blender objects under an empty named after the model."""
        name = collection_name or self.id
        old = bpy.data.collections.get(name)
        if old:
            for o in list(old.objects):
                bpy.data.objects.remove(o, do_unlink=True)
            bpy.data.collections.remove(old)
        col = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(col)
        root = bpy.data.objects.new(self.id, None)
        col.objects.link(root)

        cutters = []
        if not self.no_arches:
            for (x, rad) in self.arches:
                c = bpy.data.objects.new("cut", bpy.data.meshes.new("cut"))
                bc = bmesh.new()
                bmesh.ops.create_cone(bc, cap_ends=True, segments=24, radius1=rad * S, radius2=rad * S,
                                      depth=self.W * 1.2 * S,
                                      matrix=Matrix.Translation(self.P(x, 0, self.tire_r)) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
                bc.to_mesh(c.data)
                bc.free()
                col.objects.link(c)
                c.hide_render = True
                cutters.append(c)

        objs = {}
        for role, b in self.parts.items():
            me = bpy.data.meshes.new(role)
            bmesh.ops.remove_doubles(b, verts=b.verts, dist=0.0005)
            if not (role.startswith("Livery_") or role.startswith("Decal")):  # open surfaces keep authored facing
                bmesh.ops.recalc_face_normals(b, faces=b.faces)
            b.to_mesh(me)
            ob = bpy.data.objects.new(role, me)
            col.objects.link(ob)
            ob.parent = root
            ob.data.materials.append(material(role))
            objs[role] = ob
            if role in CUT_BY_ARCHES and cutters:  # liveries are open surfaces: keep them clear of the arches instead
                for c in cutters:
                    m = ob.modifiers.new("arch", "BOOLEAN")
                    m.operation = "DIFFERENCE"
                    m.object = c
                    m.solver = "EXACT" if "EXACT" in [i.identifier for i in m.bl_rna.properties["solver"].enum_items] else m.solver
                bpy.context.view_layer.objects.active = ob
                for m in list(ob.modifiers):
                    with bpy.context.temp_override(object=ob):
                        bpy.ops.object.modifier_apply(modifier=m.name)
        for c in cutters:
            bpy.data.objects.remove(c, do_unlink=True)

        # Wheel tire + rim (exported as two parts at the origin; the server clones them onto
        # every physics wheel) and 4 preview copies (not exported)
        wme = bpy.data.meshes.new("Wheel")
        self._wheel_tire.to_mesh(wme)
        wheel = bpy.data.objects.new("Wheel", wme)
        wheel.data.materials.append(material("Rubber"))
        col.objects.link(wheel)
        wheel.parent = root
        rim_me = bpy.data.meshes.new("WheelRim")
        self._wheel_rim.to_mesh(rim_me)
        rim = bpy.data.objects.new("WheelRim", rim_me)
        rim.data.materials.append(material(self._rim_role))
        col.objects.link(rim)
        rim.parent = root
        preview = bpy.data.collections.new(name + "_preview")
        bpy.context.scene.collection.children.link(preview)
        tx = self.track / 2
        rear_ys = (tx, -tx, tx - self.tire_w - 0.02, -tx + self.tire_w + 0.02) if getattr(self, "dual_rear", False) else (tx, -tx)
        for (x, ys) in ((self.axle_f, (tx, -tx)), (self.axle_r, rear_ys)):
            for y in ys:
                for data in (wheel.data, rim.data):
                    inst = bpy.data.objects.new("WheelPreview", data)
                    inst.location = self.P(x, y, self.tire_r)
                    preview.objects.link(inst)

        # markers
        for nm, x in (("MarkFront", 0.0), ("MarkRear", self.L)):
            me = bpy.data.meshes.new(nm)
            bm_ = bmesh.new()
            bmesh.ops.create_cube(bm_, size=0.1, matrix=Matrix.Translation(self.P(x, 0, 0) + Vector((0, 0, 0.05))))
            bm_.to_mesh(me)
            bm_.free()
            ob = bpy.data.objects.new(nm, me)
            ob.data.materials.append(material("Mark"))
            col.objects.link(ob)
            ob.parent = root
            ob.hide_render = True

        self.root, self.collection, self.preview = root, col, preview
        return root

    def tri_report(self):
        out = {}
        for ob in self.root.children:
            if ob.type == "MESH":
                out[ob.name] = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        return out

    def metadata(self):
        """Numbers the server needs to fit the physics chassis to this mesh (studs, Roblox frame:
        front is -Z, so the front axle has a negative z)."""
        m = {
            "name": self.name,
            "length": round(self.L * S, 3), "width": round(self.W * S, 3), "height": round(self.H * S, 3),
            "frontAxleZ": round(-(self.wb / 2) * S, 3), "rearAxleZ": round((self.wb / 2) * S, 3),
            "trackHalf": round(self.track / 2 * S, 3),
            "wheelRadius": round(self.tire_r * S, 3), "wheelWidth": round(self.tire_w * S, 3),
            "frontZ": round(-(self.mid) * S, 3), "rearZ": round((self.L - self.mid) * S, 3),
            "seatRowsZ": [round((x - self.mid) * S, 3) for x in self.seats],
            "dualRear": bool(getattr(self, "dual_rear", False)),
        }
        if "roofZ" in self.meta:
            m["roofY"] = round(self.meta["roofZ"] * S, 3)
        if "lightbarX" in self.meta:
            m["lightbarZ"] = round((self.meta["lightbarX"] - self.mid) * S, 3)
        return m


_materials = {}


def material(role):
    key = "Mark" if role.startswith("Mark") else ("Accent" if role.startswith("Livery_") else role)
    if key in _materials and _materials[key].name in bpy.data.materials:
        return _materials[key]
    mat = bpy.data.materials.get("OCV_" + key) or bpy.data.materials.new("OCV_" + key)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    col = ROLE_COLORS.get(key, (0.5, 0.5, 0.5, 1))
    bsdf.inputs["Base Color"].default_value = col
    if key in EMISSIVE:
        for nm in ("Emission Color", "Emission"):
            if nm in bsdf.inputs:
                bsdf.inputs[nm].default_value = col
                break
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 2.0
    if key in ("Chrome", "Rim"):
        bsdf.inputs["Metallic"].default_value = 0.9
        bsdf.inputs["Roughness"].default_value = 0.25
    elif key == "Glass":
        bsdf.inputs["Roughness"].default_value = 0.05
    else:
        bsdf.inputs["Roughness"].default_value = 0.45
    mat.diffuse_color = col
    _materials[key] = mat
    return mat


def set_preview_colors(paint=None, accent=None):
    """Recolor the shared preview materials (exports don't care: the server colors parts)."""
    if paint:
        m = material("Paint")
        next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = paint
    if accent:
        m = material("Accent")
        next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = accent


def export_fbx(v, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    v.root.select_set(True)
    for ob in v.root.children:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = v.root
    bpy.ops.export_scene.fbx(
        filepath=path, use_selection=True, object_types={"EMPTY", "MESH"},
        apply_unit_scale=True, apply_scale_options="FBX_SCALE_UNITS", global_scale=1.0,
        axis_forward="-Z", axis_up="Y", mesh_smooth_type="FACE", use_mesh_modifiers=True,
        add_leaf_bones=False, bake_anim=False, path_mode="AUTO",
    )


def render_preview(v, path, size=900, direction=(1.0, 1.25, 0.55)):
    """Three-quarter studio render for review."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scn = bpy.context.scene
    try:
        scn.render.engine = "BLENDER_EEVEE_NEXT"
    except TypeError:
        try:
            scn.render.engine = "BLENDER_EEVEE"
        except TypeError:
            scn.render.engine = "BLENDER_WORKBENCH"
    scn.render.resolution_x = size
    scn.render.resolution_y = int(size * 0.62)
    scn.render.film_transparent = False
    if scn.world is None:
        scn.world = bpy.data.worlds.new("World")
    scn.world.use_nodes = True
    bg = next((n for n in scn.world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg:
        bg.inputs[0].default_value = (0.55, 0.6, 0.68, 1)
        bg.inputs[1].default_value = 1.0
    # ground
    g = bpy.data.objects.get("OCV_Ground")
    if not g:
        me = bpy.data.meshes.new("OCV_Ground")
        bg_ = bmesh.new()
        bmesh.ops.create_grid(bg_, x_segments=1, y_segments=1, size=120)
        bg_.to_mesh(me)
        g = bpy.data.objects.new("OCV_Ground", me)
        gm = bpy.data.materials.new("OCV_GroundMat")
        gm.use_nodes = True
        next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (0.25, 0.25, 0.26, 1)
        me.materials.append(gm)
        scn.collection.objects.link(g)
    # sun
    sun = bpy.data.objects.get("OCV_Sun")
    if not sun:
        sun = bpy.data.objects.new("OCV_Sun", bpy.data.lights.new("OCV_Sun", "SUN"))
        sun.data.energy = 3.5
        sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
        scn.collection.objects.link(sun)
    # camera, front three-quarter
    cam = bpy.data.objects.get("OCV_Cam")
    if not cam:
        cam = bpy.data.objects.new("OCV_Cam", bpy.data.cameras.new("OCV_Cam"))
        scn.collection.objects.link(cam)
    cam.data.lens = 50
    span = max(v.L, v.H * 2.2) * S
    target = Vector((0, 0, v.H * S * 0.45))
    direction = Vector(direction).normalized()
    cam.location = target + direction * span * 1.75
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scn.camera = cam
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)


def hide_all_but(v):
    keep = {v.collection.name, v.preview.name}
    for c in bpy.context.scene.collection.children:
        c.hide_render = c.name not in keep
        c.hide_viewport = c.name not in keep
