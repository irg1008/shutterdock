"""Write the outlines of the six aperture blades to blades.json. Needs shapely."""

import json
import math
import sys

from shapely.geometry import Point, Polygon

RIM, HOLE, GAP, CORNER = 1.0, 0.36, 0.028, 0.07


def corner(i):
    return HOLE * math.cos(math.radians(60 * i)), HOLE * math.sin(math.radians(60 * i))


blades = []
for i in range(6):
    a, b, c = corner(i), corner(i + 1), corner(i + 2)
    # Each blade fills the wedge between two sides of the hole, stretched out past the rim.
    along = [((q[0] - p[0]) / HOLE, (q[1] - p[1]) / HOLE) for p, q in ((a, b), (b, c))]
    far = [(b[0] + 5 * u[0], b[1] + 5 * u[1]) for u in along]
    shape = Polygon([b, *far]).intersection(Point(0, 0).buffer(RIM, 128))
    shape = shape.buffer(-GAP - CORNER, 32).buffer(CORNER, 32).simplify(0.0008)
    blades.append(list(shape.exterior.coords)[:-1])
json.dump(blades, open(sys.argv[1], "w"))
