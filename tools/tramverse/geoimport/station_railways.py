"""Non-driveable railway details derived from dated orthophotos and measured terrain.

These are deliberately separate from the playable tram graph / traffic graph.
Coordinates are manually digitized; rail head geometry is illustrative.
"""
import math
from collections import defaultdict

import numpy as np

from .mesh import Model

CHUNK = 250
GAUGE_M = 1.435
HEAD_WIDTH_M = 0.065
HEAD_LIFT_M = 0.13


def _sections(a, b):
    """Split a rail ribbon at exact chunk borders."""
    cuts = {0.0, 1.0}
    for axis in (0, 1):
        if abs(b[axis] - a[axis]) < 1e-8:
            continue
        lo, hi = sorted((a[axis], b[axis]))
        for line in range(math.floor(lo / CHUNK) + 1, math.ceil(hi / CHUNK)):
            cuts.add((line * CHUNK - a[axis]) / (b[axis] - a[axis]))
    ts = sorted(cuts)
    for start, end in zip(ts, ts[1:]):
        yield a + (b - a) * start, a + (b - a) * end


def models(entries, terrain, origin):
    out = defaultdict(Model)
    if terrain is None:
        return out
    for entry in entries:
        for trace in entry["centerlines_utm"]:
            points = np.asarray(trace, dtype=float)
            for a, b in zip(points, points[1:]):
                normal = np.array([-(b-a)[1], (b-a)[0]]) / np.linalg.norm(b-a)
                for q, r in _sections(a, b):
                    # Retain measured DGM heights; a small illustrative steel head
                    # is lifted above the laser-derived formation.
                    heights = terrain.sample(np.array([q[0], r[0]]),
                                             np.array([q[1], r[1]]))
                    if not np.all(np.isfinite(heights)):
                        continue
                    y0, y1 = heights - origin["height_m"] + HEAD_LIFT_M
                    key = tuple(np.floor((q + r) / 2 / CHUNK).astype(int))
                    corner = np.array(key) * CHUNK
                    for side in (-1, 1):
                        left = normal * (side * GAUGE_M / 2 - HEAD_WIDTH_M / 2)
                        right = normal * (side * GAUGE_M / 2 + HEAD_WIDTH_M / 2)
                        xy = (q + left - corner, q + right - corner,
                              r + right - corner, r + left - corner)
                        vertices = [(p[0], h, -p[1]) for p, h in zip(xy, (y0, y0, y1, y1))]
                        out[key]["farbe"].face(vertices, [(0, 1, 2), (0, 2, 3)],
                                                (0, 1, 0), (153, 151, 148))
    return out
