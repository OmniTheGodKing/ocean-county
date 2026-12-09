"""Shared helpers for the heavy-vehicle specs (fire, EMS, bus, trucks, armored).
Not a model (leading underscore, build.py skips it). Specs import it with a sys.path insert."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from mathutils import Vector  # noqa: E402


def rollup(v, x0, x1, z0, z1, y, mirror=True, slats=3):
    """Roll-up compartment door on a side face at |y|=y: Trim outline, Chrome shutter, Trim slat lines."""
    v.box("Trim", x0, x1, y, y + 0.03, z0, z1, mirror=mirror)
    v.box("Chrome", x0 + 0.06, x1 - 0.06, y + 0.03, y + 0.045, z0 + 0.06, z1 - 0.06, mirror=mirror)
    for k in range(1, slats + 1):
        z = z0 + (z1 - z0) * k / (slats + 1)
        v.box("Trim", x0 + 0.06, x1 - 0.06, y + 0.045, y + 0.06, z - 0.012, z + 0.012, mirror=mirror)
    zm = z0 + 0.08
    v.box("Trim", (x0 + x1) / 2 - 0.1, (x0 + x1) / 2 + 0.1, y + 0.045, y + 0.075, zm, zm + 0.04, mirror=mirror)


def amber_bar(v, x, half, z, depth=0.28, height=0.1, segs=5):
    """Static amber beacon bar (LightAmber only) centered at x on the roof at height z."""
    v.box("Trim", x - depth / 2, x + depth / 2, -half, half, z, z + 0.04)
    seg = (2 * half - 0.1) / segs
    for k in range(segs):
        y0 = -half + 0.05 + k * seg
        v.box("LightAmber", x - depth / 2 + 0.015, x + depth / 2 - 0.015, y0 + 0.01, y0 + seg - 0.01,
              z + 0.04, z + 0.04 + height)
    for sgn in (-1, 1):
        v.box("Trim", x - 0.05, x + 0.05, sgn * (half - 0.2) - 0.04, sgn * (half - 0.2) + 0.04, z - 0.04, z + 0.01)


def quad_out(v, role, pts, out):
    """Open quad (meter-space points) whose normal faces `out` (Blender-frame Vector)."""
    vs = [v.P(*p) for p in pts]
    n = (vs[1] - vs[0]).cross(vs[3] - vs[0])
    f = [(0, 1, 2, 3)] if n.dot(out) > 0 else [(3, 2, 1, 0)]
    v._add_faces(role, vs, f)


FRONT = Vector((0, 1, 0))   # Blender-frame direction of the vehicle's front
UP = Vector((0, 0, 1))
RIGHT = Vector((1, 0, 0))
