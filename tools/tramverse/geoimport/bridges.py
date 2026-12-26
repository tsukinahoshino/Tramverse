"""Brückendecks aus OSM-Wegen mit bridge=yes. Umriss: Weg mit angenommener Breite. Höhe: gerade zwischen den Widerlagern."""
import math

import numpy as np

from .dgm import Bridge
from .roads import RANK

TRACK_WIDTH_M = 4.4
LANE_M, SIDE_M = 3.25, 4.0        # je Fahrstreifen, dazu Geh- und Radwege auf beiden Seiten zusammen
ABUTMENT_M = 2.0                  # so weit vor dem Brückenende wird das Gelände abgelesen


def _crosses(a, b, c, d):
    side = lambda p, q, r: (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0


def _width(tags, tram):
    if tram:
        return TRACK_WIDTH_M
    try:
        return max(4.0, float(tags["width"].split()[0].replace(",", ".")))
    except (KeyError, ValueError, IndexError):
        pass
    try:
        lanes = max(1, int(tags.get("lanes", "")))
    except ValueError:
        lanes = 1 if tags.get("oneway") == "yes" else 2
    return lanes * LANE_M + SIDE_M


def _chains(ways):
    """Aneinanderstoßende Brückenwege zu Linienzügen verbinden: [(Knoten, Breite)]."""
    chains = [(list(nodes), width) for nodes, width in ways]
    joined = True
    while joined:
        joined = False
        for i, (one, width) in enumerate(chains):
            for k in range(i + 1, len(chains)):
                other, wide = chains[k]
                for left, right in ((one, other), (one, other[::-1]), (one[::-1], other), (one[::-1], other[::-1])):
                    if left[-1] == right[0] and len(set(left) & set(right)) == 1:
                        chains[i] = (left + right[1:], max(width, wide))
                        del chains[k]
                        joined = True
                        break
                if joined:
                    break
            if joined:
                break
    return chains


def from_osm(extracts, projector, terrain, report):
    """Decks unter Gleisen und unter Straßen. Straßenbrücken über einem Gleis bleiben weg: Das Gleis läge sonst obenauf."""
    where = {}
    for extract in extracts:
        for key, (lon, lat, _) in extract.nodes.items():
            if key not in where:
                x, y = projector.wgs84([lon], [lat])
                where[key] = np.array((float(x[0]), float(y[0])))
    ways, below = {"tram": {}, "road": {}}, []
    for extract in extracts:
        for key, (nodes, tags) in sorted(extract.ways.items()):
            nodes = [n for i, n in enumerate(nodes) if n in where and (i == 0 or n != nodes[i - 1])]
            if len(nodes) < 2:
                continue
            tram = tags.get("railway") == "tram"
            road = tags.get("highway", "").removesuffix("_link") in RANK
            if tags.get("bridge", "no") == "no":
                if tram and tags.get("tunnel", "no") == "no":
                    below += [(where[a], where[b]) for a, b in zip(nodes, nodes[1:])]
            elif tram or road:
                ways["tram" if tram else "road"][key] = (nodes, _width(tags, tram))
    out, missing, above = [], 0, 0
    for kind, found in ways.items():
        for nodes, width in _chains(list(found.values())):
            line = [where[n] for n in nodes]
            if kind == "road" and any(_crosses(a, b, c, d) for a, b in zip(line, line[1:]) for c, d in below):
                above += 1
                continue
            steps = [b - a for a, b in zip(line, line[1:])]
            unit = [s / math.hypot(*s) for s in steps]
            left = [np.array((-u[1], u[0])) for u in unit]
            normal = [left[0]]
            for a, b in zip(left, left[1:]):       # Gehrung, damit benachbarte Teile dieselben Ecken haben
                both = a + b
                normal.append(both / max(0.5, float(both @ both) / 2) if both @ both > 1e-6 else a)
            normal.append(left[-1])
            ends = []
            for point, out_dir, side in ((line[0], -unit[0], left[0]), (line[-1], unit[-1], left[-1])):
                probe = point + out_dir * ABUTMENT_M + side * np.linspace(-width / 2, width / 2, 7)[:, None]
                heights = terrain.sample(probe[:, 0], probe[:, 1])
                ends.append(float(np.nanmedian(heights)) if not np.isnan(heights).all() else None)
            if None in ends:
                missing += 1
                continue
            run = np.concatenate([[0.0], np.cumsum([math.hypot(*s) for s in steps])])
            level = ends[0] + (ends[1] - ends[0]) * run / run[-1]
            for i in range(len(steps)):
                if run[i + 1] - run[i] < 0.05:
                    continue
                a, b, half = line[i], line[i + 1], width / 2
                corners = [a + normal[i] * half, a - normal[i] * half, b - normal[i + 1] * half, b + normal[i + 1] * half]
                try:
                    out.append(Bridge(f"OSM {nodes[i]}–{nodes[i + 1]}", corners, terrain, [level[i], level[i + 1]]))
                except Exception:                  # enge Knicke geben kein konvexes Viereck, der Nachbar deckt sie ab
                    missing += 1
    report.stats["Brückendecks aus OSM"] = len(out)
    if above:
        report.note(f"{above} Straßenbrücken führen über ein Gleis und sind nicht dargestellt")
    if missing:
        report.note(f"{missing} Brückenteile ohne Gelände am Widerlager oder mit engem Knick ausgelassen")
    return out
