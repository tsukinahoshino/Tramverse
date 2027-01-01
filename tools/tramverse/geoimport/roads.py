"""Straßen für den Verkehr im Spiel.

network() baut aus OSM ein zusammenhängendes Netz mit Knoten, Einbahnstraßen, Vorfahrt und Ampeln. build() setzt dort, wo keine
Straßendaten vorliegen, kurze Stücke an belegte Querungen. Belegt ist dann nur, dass dort jemand das Gleis quert. Richtung (quer zum Gleis),
Länge und Verkehr sind Annahmen. Die Stücke enden vor Gebäuden, damit niemand durch Wände fährt.
"""
import math

import numpy as np
from scipy.spatial import cKDTree

from .. import geometry
from . import corridor

REACH_M = 35.0
MIN_HALF_M = 8.0
## Querungen derselben Art in diesem Abstand gehören zu einem Stück, zum Beispiel über beide Richtungsgleise.
MERGE_M = 12.0
SPAN_M = 4.0
BUILDING_GAP_M = 1.0


def _end(length, along):
    """Ende des Gleisbereichs auf Zentimeter, nie hinter dem Wegende."""
    return min(round(along + SPAN_M, 2), math.floor(length * 100.0) / 100.0)


def _inside(point, ring):
    x, y = point
    inside = False
    for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
    return inside


def _blocked(point, buildings):
    x, y = point
    for box, ring in buildings:
        if box[0] - BUILDING_GAP_M <= x <= box[2] + BUILDING_GAP_M and box[1] - BUILDING_GAP_M <= y <= box[3] + BUILDING_GAP_M:
            for dx, dy in ((0, 0), (BUILDING_GAP_M, 0), (-BUILDING_GAP_M, 0), (0, BUILDING_GAP_M), (0, -BUILDING_GAP_M)):
                if _inside((x + dx, y + dy), ring):
                    return True
    return False


def _free_length(center, direction, buildings, reach):
    d = 0.0
    while d < reach:
        step = d + 1.0
        if _blocked((center[0] + direction[0] * step, center[1] + direction[1] * step), buildings):
            break
        d = step
    return d


def build(track, footprints, meta, reach_m=REACH_M):
    """Straßenstücke nach roads.schema.json aus den Querungen der Arten road und pedestrian."""
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    segments = {s["id"]: s for s in track["segments"]}
    points = []
    for crossing in sorted(track["crossings"], key=lambda c: c["id"]):
        if crossing["kind"] not in ("road", "pedestrian"):
            continue
        for part in crossing["tracks"]:
            s = segments[part["segment_id"]]
            at = (part["from_m"] + part["to_m"]) / 2
            x, y, azimuth = geometry.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], at)[:3]
            height = positions[s["from_node"]][2] + geometry.height_change(s["gradient"], at)      # an der Querung, nicht am Segmentanfang
            points.append({"id": crossing["id"], "kind": crossing["kind"], "x": x, "y": y, "h": height, "azimuth": azimuth % 180.0})
    groups = []
    for point in points:
        for group in groups:
            first = group[0]
            turn = abs((point["azimuth"] - first["azimuth"] + 90) % 180 - 90)
            if point["kind"] == first["kind"] and math.hypot(point["x"] - first["x"], point["y"] - first["y"]) < MERGE_M and turn < 30:
                group.append(point)
                break
        else:
            groups.append([point])
    buildings = []
    for ring in footprints:
        ring = [(float(x), float(y)) for x, y in ring]
        xs, ys = [p[0] for p in ring], [p[1] for p in ring]
        buildings.append(((min(xs), min(ys), max(xs), max(ys)), ring))
    out = []
    for group in groups:
        cx = sum(p["x"] for p in group) / len(group)
        cy = sum(p["y"] for p in group) / len(group)
        h = sum(p["h"] for p in group) / len(group)
        across = math.radians(group[0]["azimuth"] + 90.0)
        direction = (math.sin(across), math.cos(across))
        ahead = _free_length((cx, cy), direction, buildings, reach_m)
        behind = _free_length((cx, cy), (-direction[0], -direction[1]), buildings, reach_m)
        if min(ahead, behind) < MIN_HALF_M:
            continue
        start = (cx - direction[0] * behind, cy - direction[1] * behind)
        end = (cx + direction[0] * ahead, cy + direction[1] * ahead)
        length = ahead + behind
        crossings = []
        for point in group:
            along = behind + (point["x"] - cx) * direction[0] + (point["y"] - cy) * direction[1]
            if point["id"] not in [c["crossing_id"] for c in crossings]:
                crossings.append({"crossing_id": point["id"], "from_m": round(max(0.0, along - SPAN_M), 2), "to_m": _end(length, along)})
        foot = group[0]["kind"] == "pedestrian"
        out.append({"id": f"rd-{len(out) + 1:03d}", "kind": "foot" if foot else "car",
                    "points": [[round(start[0], 2), round(start[1], 2), round(h, 2)], [round(end[0], 2), round(end[1], 2), round(h, 2)]],
                    "speed_kmh": None, "both_ways": True, "crossings": sorted(crossings, key=lambda c: c["from_m"]), "claim": "assumed", "meta": meta})
    return out


# --- Netz aus OSM -----------------------------------------------------------------------------------------------------------

RANK = {"motorway": 0, "trunk": 1, "primary": 2, "secondary": 3, "tertiary": 4, "unclassified": 5, "residential": 5, "living_street": 6}
SPEED_KMH = {"primary": 50, "secondary": 50, "tertiary": 50, "unclassified": 50, "residential": 30, "living_street": 10}
## Kürzere Stücke zwischen zwei Knoten gehören zum selben Knoten, sonst ist im Bogen kein Platz.
MIN_ROAD_M = 18.0
SIGNAL_REACH_M = 30.0
## Gleisquerungen gehören zu einer Straße, die so nah vorbeiführt.
CROSSING_M = 6.0
## So viel Abstand braucht ein angenommenes Stück zum Netz.
STUB_GAP_M = 8.0
## Wer so viel höher liegt, kreuzt nicht, sondern führt darüber hinweg.
LEVEL_M = 2.5
UTURN_DEG = 150.0


def _closed(tags):
    """Für Autos gesperrt. Die genauere Angabe gilt: motor_vehicle vor vehicle vor access."""
    value = next((tags[k] for k in ("motorcar", "motor_vehicle", "vehicle", "access") if k in tags), "yes")
    return value not in ("yes", "permissive", "designated", "destination", "customers")


def lane_geometry(tags, both_ways):
    """OSM lane/width, conservative default. Outside lane in direction of travel.
    Exact lane widths/edge markings not known: this is a geometric model, not a survey.
    """
    def count(value, fallback):
        try:
            return max(1, min(8, int(value)))
        except (ValueError, TypeError):
            return fallback
    lanes = count(tags.get("lanes"), 2 if both_ways else 1)
    if both_ways:
        lanes = max(2, lanes)
    try:
        width = float(tags.get("width", "").removesuffix("m").strip().replace(",", "."))
        if not math.isfinite(width) or not 2.5 <= width <= 30.0:
            raise ValueError()
    except (ValueError, TypeError):
        width = min(30.0, lanes * (3.25 if tags.get("highway") in ("residential", "living_street") else 3.5))
    lane = max(2.5, width / lanes)
    offset = round(max(0.0, min(width / 2 - 1.25, width / 2 - lane / 2)), 2) if lanes > 1 else 0.0
    surface = {"asphalt": "asphalt", "concrete": "concrete", "paving_stones": "paving", "sett": "paving", "cobblestone": "paving", "gravel": "gravel", "fine_gravel": "gravel", "unpaved": "gravel"}.get(tags.get("surface"), "unknown")
    return {"width_m": round(width, 2), "forward_m": offset, "reverse_m": offset if both_ways else 0.0, "surface": surface}


def _rank(tags):
    return RANK.get(tags["highway"].removesuffix("_link"), 9)


def _speed(tags, report):
    """(km/h, belegt)"""
    value = tags.get("maxspeed", "").removesuffix("km/h").strip()
    if value.isdigit() and 0 < int(value) <= 130:
        return int(value), True
    if value in ("walk", "DE:living_street"):
        return 7, True
    if value == "DE:urban":
        return 50, True
    if value:
        report.note(f"Tempoangabe {value} an einer Straße nicht verstanden, Annahme nach Straßenart")
    return SPEED_KMH.get(tags["highway"].removesuffix("_link"), 50), False


# Bis hierher neben der Straßenachse und höchstens so schräg dazu liegt ein Gleis in derselben Fahrbahn. Beides angenommen.
IN_ROAD_M, IN_ROAD_SHARE = 3.5, 0.7
SHARED_M, SHARED_DEG, SHARED_SHARE = 4.0, 20.0, 0.6


def shared_speed(extract, projector):
    """Sucht das belegte Straßentempo neben einem Gleis. Die Funktion nimmt Punkte in Projektionskoordinaten und gibt km/h oder None."""
    a, b, kmh = [], [], []
    for _, (nodes, tags) in sorted(extract.ways.items()):
        if tags.get("highway", "").removesuffix("_link") not in RANK or tags.get("tunnel") == "yes" or tags.get("bridge", "no") != "no" or not tags.get("maxspeed"):
            continue
        value, known = _speed(tags, _Quiet)
        line = [extract.nodes[n] for n in nodes if n in extract.nodes]
        if not known or len(line) < 2:
            continue
        x, y = projector.wgs84([p[0] for p in line], [p[1] for p in line])
        a += list(zip(x[:-1], y[:-1]))
        b += list(zip(x[1:], y[1:]))
        kmh += [value] * (len(line) - 1)
    a, b, kmh = np.array(a, float).reshape(-1, 2), np.array(b, float).reshape(-1, 2), np.array(kmh)
    along = b - a
    size = np.hypot(along[:, 0], along[:, 1])
    a, along, kmh, size = a[size > 0], along[size > 0], kmh[size > 0], size[size > 0]
    aligned = math.cos(math.radians(SHARED_DEG))

    def look(points):
        found = []
        for i, p in enumerate(points):
            ahead = np.subtract(points[min(i + 1, len(points) - 1)], points[max(i - 1, 0)])
            length = math.hypot(*ahead)
            if not length or not len(a):
                continue
            to = np.array(p) - a
            t = np.clip((to * along).sum(1) / size ** 2, 0.0, 1.0)
            gap = np.hypot(*(to - along * t[:, None]).T)
            gap[np.abs(along @ ahead) / (size * length) < aligned] = np.inf
            best = int(gap.argmin())
            if gap[best] <= SHARED_M:
                found.append(int(kmh[best]))
        if len(found) < SHARED_SHARE * len(points):
            return None
        return max(sorted(set(found)), key=found.count)

    return look


def in_road(extract, projector):
    """Liegt ein Gleis in der Fahrbahn? Nimmt Punkte in Projektionskoordinaten: eine Straßenachse läuft höchstens IN_ROAD_M daneben mit. Annahme."""
    a, b = [], []
    for _, (nodes, tags) in sorted(extract.ways.items()):
        if tags.get("highway", "").removesuffix("_link") not in RANK or tags.get("tunnel") == "yes" or tags.get("bridge", "no") != "no":
            continue
        line = [extract.nodes[n] for n in nodes if n in extract.nodes]
        if len(line) < 2:
            continue
        x, y = projector.wgs84([p[0] for p in line], [p[1] for p in line])
        a += list(zip(x[:-1], y[:-1]))
        b += list(zip(x[1:], y[1:]))
    a, b = np.array(a, float).reshape(-1, 2), np.array(b, float).reshape(-1, 2)
    along = b - a
    size = np.hypot(along[:, 0], along[:, 1])
    a, along, size = a[size > 0], along[size > 0], size[size > 0]
    aligned = math.cos(math.radians(SHARED_DEG))

    def look(points):
        found = 0
        for i, p in enumerate(points):
            ahead = np.subtract(points[min(i + 1, len(points) - 1)], points[max(i - 1, 0)])
            length = math.hypot(*ahead)
            if not length or not len(a):
                continue
            to = np.array(p) - a
            t = np.clip((to * along).sum(1) / size ** 2, 0.0, 1.0)
            gap = np.hypot(*(to - along * t[:, None]).T)
            gap[np.abs(along @ ahead) / (size * length) < aligned] = np.inf
            found += gap.min() <= IN_ROAD_M
        return found >= IN_ROAD_SHARE * len(points)

    return look


class _Quiet:
    @staticmethod
    def note(_text):
        pass


def _clip(points, area):
    """Zusammenhängende Teile eines Linienzugs im Rechteck, an der Grenze abgeschnitten."""
    west, south, east, north = area
    parts, open_part = [], []
    for a, b in zip(points, points[1:]):
        low, high = 0.0, 1.0
        dx, dy = b[0] - a[0], b[1] - a[1]
        for step, room_low, room_high in ((dx, west - a[0], east - a[0]), (dy, south - a[1], north - a[1])):
            if abs(step) < 1e-12:
                if room_low > 0 or room_high < 0:
                    low, high = 1.0, 0.0
                continue
            t0, t1 = sorted((room_low / step, room_high / step))
            low, high = max(low, t0), min(high, t1)
        if low >= high:
            if open_part:
                parts.append(open_part)
            open_part = []
            continue
        start = a if low == 0.0 else (a[0] + dx * low, a[1] + dy * low)
        end = b if high == 1.0 else (a[0] + dx * high, a[1] + dy * high)
        if not open_part or low > 0.0:
            if open_part:
                parts.append(open_part)
            open_part = [start]
        open_part.append(end)
        if high < 1.0:
            parts.append(open_part)
            open_part = []
    if open_part:
        parts.append(open_part)
    return parts


def _length(points):
    return sum(math.dist(a, b) for a, b in zip(points, points[1:]))


def _thin(points, tolerance=0.25):
    """Douglas-Peucker, Enden bleiben."""
    if len(points) < 3:
        return points
    (ax, ay), (bx, by) = points[0], points[-1]
    span = math.hypot(bx - ax, by - ay)
    far, where = 0.0, 0
    for i, (x, y) in enumerate(points[1:-1], 1):
        away = abs((bx - ax) * (ay - y) - (ax - x) * (by - ay)) / span if span > 1e-9 else math.hypot(x - ax, y - ay)
        if away > far:
            far, where = away, i
    if far <= tolerance:
        return [points[0], points[-1]]
    return _thin(points[:where + 1], tolerance)[:-1] + _thin(points[where:], tolerance)


def uncovered(stubs, roads):
    """Angenommene Straßenstücke an Querungen, die das Netz nicht erfasst (Straßenarten außerhalb des Exports)."""
    known = {c["crossing_id"] for r in roads for c in r["crossings"]}
    spots = [p for r in roads for a, b in zip(r["points"], r["points"][1:]) for p in _steps(a[:2], b[:2], 5.0)]
    tree = cKDTree(spots) if spots else None
    return [s for s in stubs if s["kind"] == "car" and not known & {c["crossing_id"] for c in s["crossings"]}
            and (tree is None or min(tree.query(_steps(s["points"][0][:2], s["points"][1][:2], 5.0))[0]) > STUB_GAP_M)]


def _steps(a, b, step_m):
    count = max(1, math.ceil(math.dist(a, b) / step_m))
    return [(a[0] + (b[0] - a[0]) * k / count, a[1] + (b[1] - a[1]) * k / count) for k in range(count + 1)]


def _heights(line, decks, terrain, origin):
    """Straßenhöhe je Punkt. Ein Deck zählt nur für Wege, die OSM als Brücke führt, und nicht für die Straße darunter."""
    if not terrain:
        return [0.0] * len(line)
    x, y = np.array(line).T
    ground = terrain.sample(x + origin["easting_m"], y + origin["northing_m"])
    deck = terrain.deck(x + origin["easting_m"], y + origin["northing_m"])
    out = []
    for i, p in enumerate(line):
        a, b = line[max(i - 1, 0)], line[min(i + 1, len(line) - 1)]
        way = (b[0] - a[0], b[1] - a[1])
        above = not math.isnan(deck[i]) and any(_beside(p, way, c, d) for c, d in decks)
        out.append(deck[i] if above else ground[i])
    return [float(h) - origin["height_m"] for h in out]


def _beside(p, way, a, b):
    """Liegt p auf der Strecke a-b und läuft way mit ihr?"""
    dx, dy = b[0] - a[0], b[1] - a[1]
    span = math.hypot(dx, dy)
    if span < 1e-6 or abs(way[0] * dx + way[1] * dy) < 0.8 * span * math.hypot(*way):
        return False
    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / span ** 2))
    return math.dist(p, (a[0] + dx * t, a[1] + dy * t)) < 3.0


def network(extract, projector, origin, terrain, area, track, meta, report, keep=None, detailed=False):
    """Straßen nach roads.schema.json aus OSM-Wegen. area: Rechteck in Koordinaten relativ zum Ursprung. keep: nur diese 250-m-Kacheln."""
    where, signal_nodes = {}, []
    for key, (lon, lat, tags) in extract.nodes.items():
        x, y = projector.wgs84([lon], [lat])
        where[key] = (float(x[0]) - origin["easting_m"], float(y[0]) - origin["northing_m"])
        if tags.get("highway") == "traffic_signals":
            signal_nodes.append(where[key])
    ways = []
    for key, (nodes, tags) in sorted(extract.ways.items()):
        kind = tags.get("highway", "")
        if kind.removesuffix("_link") not in RANK or tags.get("tunnel") in ("yes", "building_passage") or tags.get("area") == "yes" or _closed(tags):
            continue
        nodes = [n for i, n in enumerate(nodes) if n in where and (i == 0 or n != nodes[i - 1])]
        if len(nodes) >= 2:
            ways.append((key, nodes, tags))
    decks = [(where[a], where[b]) for _, nodes, tags in ways if tags.get("bridge", "no") != "no" for a, b in zip(nodes, nodes[1:])]
    uses = {}
    for _, nodes, _ in ways:
        for i, n in enumerate(nodes):
            uses[n] = uses.get(n, 0) + (2 if i in (0, len(nodes) - 1) else 1)
    # Kanten zwischen Knoten: [Anfang, Ende, Punkte, Tags]. Am Rand abgeschnittene Enden bekommen eigene Namen.
    edges = []
    for key, nodes, tags in ways:
        start = 0
        for i in range(1, len(nodes)):
            if i == len(nodes) - 1 or uses[nodes[i]] > 1:
                line = [where[n] for n in nodes[start:i + 1]]
                parts = _clip(line, area)
                if keep is not None:
                    parts = [p for part in parts for p in corridor.clip(part, keep, (origin["easting_m"], origin["northing_m"]))]
                for number, part in enumerate(parts):
                    a = nodes[start] if part[0] == line[0] else f"rand-{key}-{start}-{number}-a"
                    b = nodes[i] if part[-1] == line[-1] else f"rand-{key}-{start}-{number}-b"
                    edges.append([a, b, part, tags])
                start = i
    # Durchgehende Straßen: Knoten mit genau zwei gleichartigen Kanten verschwinden.
    keys = ("highway", "oneway", "maxspeed", "junction")
    if detailed:
        keys += ("lanes", "lanes:forward", "lanes:backward", "width", "surface", "bridge", "layer", "name")
    alike = lambda a, b: all(a.get(k) == b.get(k) for k in keys)
    merged = True
    while merged:
        merged = False
        at = {}
        for edge in edges:
            for end in {edge[0], edge[1]}:
                at.setdefault(end, []).append(edge)
        for node, list_ in at.items():
            if len(list_) != 2 or any(e[0] == e[1] for e in list_) or not alike(list_[0][3], list_[1][3]):
                continue
            one, two = list_
            directed = one[3].get("oneway", "no") != "no" or one[3].get("junction") == "roundabout"
            if one[1] != node:
                if two[1] == node:
                    one, two = two, one
                elif directed:
                    continue
                else:
                    one[:] = [one[1], one[0], one[2][::-1], one[3]]
            if two[0] != node:
                if directed:
                    continue
                two[:] = [two[1], two[0], two[2][::-1], two[3]]
            if one[0] == two[1]:
                continue
            one[:] = [one[0], two[1], one[2] + two[2][1:], one[3]]
            edges.remove(two)
            merged = True
            break
    # Dicht liegende Knoten zusammenfassen.
    leader = {}

    def head(node):
        while leader.get(node, node) != node:
            node = leader[node]
        return node

    degree = {}
    for a, b, _, _ in edges:
        degree[a] = degree.get(a, 0) + 1
        degree[b] = degree.get(b, 0) + 1
    kept = []
    node_positions = {node: point for a,b,points,_ in edges for node,point in ((a,points[0]),(b,points[-1]))}
    groups_of = {node: {node} for node in node_positions}
    for edge in edges:
        if _length(edge[2]) >= MIN_ROAD_M:
            kept.append(edge)
        elif degree[edge[0]] > 1 and degree[edge[1]] > 1 and head(edge[0]) != head(edge[1]):
            one,two = head(edge[0]),head(edge[1])
            if detailed:
                group = groups_of[one] | groups_of[two]
                # A connector wider than a compact junction is not proof of an
                # arbitrary shortcut. Keep traffic off that uncertain connection.
                if max(math.dist(node_positions[a], node_positions[b]) for a in group for b in group) > 8.0:
                    continue
                groups_of[one] = group
                del groups_of[two]
            leader[two] = one
    groups, spots = {}, {}
    for a, b, points, _ in kept:
        for node, spot in ((a, points[0]), (b, points[-1])):
            groups.setdefault(head(node), set()).add(node)
            spots[node] = spot
    centre = {key: (sum(spots[n][0] for n in nodes) / len(nodes), sum(spots[n][1] for n in nodes) / len(nodes)) for key, nodes in groups.items()}
    roads, ends = [], {}
    for a, b, points, tags in kept:
        a, b = head(a), head(b)
        points = _thin([centre[a], *points[1:-1], centre[b]])
        oneway = tags.get("oneway", "yes" if tags.get("junction") == "roundabout" else "no")
        if oneway == "-1":
            a, b, points = b, a, points[::-1]
        if _length(points) < (MIN_ROAD_M if detailed else MIN_ROAD_M * 0.7):
            continue
        dense = [points[0]]
        for p, q in zip(points, points[1:]):         # Das Gelände braucht Stützpunkte.
            count = max(1, math.ceil(math.dist(p, q) / 15.0))
            dense += [(p[0] + (q[0] - p[0]) * k / count, p[1] + (q[1] - p[1]) * k / count) for k in range(1, count + 1)]
        heights = _heights(dense, decks, terrain, origin)
        good = [h for h in heights if not math.isnan(h)]
        if not good:
            continue
        heights = [h if not math.isnan(h) else min(((abs(i - k), g) for k, g in enumerate(heights) if not math.isnan(g)))[1] for i, h in enumerate(heights)]
        speed, _ = _speed(tags, report)
        road = {"id": f"rd-{len(roads) + 1:03d}", "kind": "car", "points": [[round(x, 2), round(y, 2), round(h, 2)] for (x, y), h in zip(dense, heights)],
                "speed_kmh": speed, "both_ways": oneway in ("no", "0", "false", "reversible", "alternating"), "crossings": [], "claim": "derived", "meta": meta}
        if detailed:
            road["lane_geometry"] = lane_geometry(tags, road["both_ways"])
        roads.append(road)
        ends.setdefault(a, []).append((road, "start", _rank(tags)))
        ends.setdefault(b, []).append((road, "end", _rank(tags)))
    _connect(ends, centre, signal_nodes)
    _attach(roads, track)
    report.stats["Straßen aus OSM"] = len(roads)
    report.stats["Straßenknoten"] = sum(len(e) > 2 for e in ends.values())
    report.stats["Straßennetz km"] = round(sum(_length([p[:2] for p in r["points"]]) for r in roads) / 1000, 1)
    return roads


def visual_network(extract, projector, origin, terrain, area, meta, keep=None):
    """Original eligible OSM ways clipped to the rendered corridor. Never use
    averaged junction coordinates of the traffic graph for street surfaces."""
    where = {}
    x,y = projector.wgs84([row[0] for row in extract.nodes.values()], [row[1] for row in extract.nodes.values()])
    for node,e,n in zip(extract.nodes,x,y):
        where[node] = (float(e)-origin["easting_m"],float(n)-origin["northing_m"])
    roads = []
    decks = [(where[a],where[b]) for nodes,tags in extract.ways.values() if tags.get("bridge", "no") != "no" for a,b in zip(nodes,nodes[1:]) if a in where and b in where]
    for key,(nodes,tags) in sorted(extract.ways.items()):
        if tags.get("highway", "").removesuffix("_link") not in RANK or tags.get("tunnel") in ("yes","building_passage") or tags.get("area") == "yes" or _closed(tags):
            continue
        points = [where[n] for n in nodes if n in where]
        if len(points)<2: continue
        parts = _clip(points,area)
        if keep is not None:
            parts = [piece for part in parts for piece in corridor.clip(part,keep,(origin["easting_m"],origin["northing_m"]))]
        for part in parts:
            if len(part)<2 or _length(part)<0.3: continue
            heights = _heights(part,decks,terrain,origin)
            if not all(math.isfinite(h) for h in heights): continue
            direction = tags.get("oneway", "yes" if tags.get("junction")=="roundabout" else "no")
            roads.append({"kind":"car","meta":meta,"points":[[*p,h] for p,h in zip(part,heights)],"lane_geometry":lane_geometry(tags,direction in ("no","0","false","reversible","alternating"))})
    return roads


def _outward(road, end):
    """Richtung vom Knoten weg."""
    points = road["points"] if end == "start" else road["points"][::-1]
    far = next((p for p in points[1:] if math.dist(p[:2], points[0][:2]) > 8.0), points[-1])
    return math.degrees(math.atan2(far[0] - points[0][0], far[1] - points[0][1]))


def _connect(ends, centre, signal_nodes):
    for number, key in enumerate(sorted(ends, key=str), 1):
        here = ends[key]
        signals = len(here) > 2 and any(math.dist(centre[key], s) < SIGNAL_REACH_M for s in signal_nodes)
        best = min(rank for _, _, rank in here)
        equal = all(rank == best for _, _, rank in here)
        for road, end, rank in here:
            if end == "start" and not road["both_ways"]:
                continue           # hier kommt niemand an
            control = "signals" if signals else "free" if len(here) == 2 else "yield" if equal or rank > best else "free"
            options = [(other, there) for other, there, _ in here if other is not road and (there == "start" or other["both_ways"])]
            turn = lambda item: abs((_outward(*item) - _outward(road, end) + 180) % 360 - 180)
            onward = [item for item in options if turn(item) > 180 - UTURN_DEG] or options
            links = [{"leaves_at": end, "to_road_id": other["id"], "enters_at": there, "junction": f"kn-{number}", "control": control} for other, there in onward]
            if links:
                road.setdefault("links", []).extend(links)


def _attach(roads, track):
    """Belegte Querungen des Gleisgraphen den Straßen zuordnen. Übrige Gleise findet das Spiel selbst."""
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    segments = {s["id"]: s for s in track["segments"]}
    edges, centres = [], []
    for road in roads:
        along = 0.0
        for a,b in zip(road["points"], road["points"][1:]):
            span = math.dist(a[:2], b[:2])
            edges.append((road,a,b,span,along))
            centres.append(((a[0]+b[0])/2,(a[1]+b[1])/2))
            along += span
    tree = cKDTree(centres) if centres else None
    reach = CROSSING_M + max((edge[3] for edge in edges), default=0.0)/2
    for crossing in sorted(track["crossings"], key=lambda c: c["id"]):
        if crossing["kind"] != "road":
            continue
        best = {}
        for part in crossing["tracks"]:
            s = segments[part["segment_id"]]
            at = (part["from_m"] + part["to_m"]) / 2
            x, y = geometry.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], at)[:2]
            level = positions[s["from_node"]][2] + geometry.height_change(s["gradient"], at)
            nearest = None
            for index in sorted(tree.query_ball_point((x,y),reach)) if tree is not None else []:
                road,a,b,span,along = edges[index]
                t = max(0.0, min(1.0, ((x - a[0]) * (b[0] - a[0]) + (y - a[1]) * (b[1] - a[1])) / max(span * span, 1e-9)))
                away = math.hypot(a[0] + (b[0] - a[0]) * t - x, a[1] + (b[1] - a[1]) * t - y)
                if away < CROSSING_M and abs(a[2] - level) < LEVEL_M and (nearest is None or away < nearest[0]):
                    nearest = (away, road, along + span * t)
            if nearest:
                best.setdefault(nearest[1]["id"], (nearest[1], []))[1].append(nearest[2])
        for road, places in best.values():
            length = _length([p[:2] for p in road["points"]])
            road["crossings"].append({"crossing_id": crossing["id"], "from_m": round(max(0.0, min(places) - SPAN_M), 2), "to_m": _end(length, max(places))})
    for road in roads:
        road["crossings"].sort(key=lambda c: c["from_m"])
