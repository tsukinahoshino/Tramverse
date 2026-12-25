"""Kurze Straßen- und Wegstücke an belegten Querungen, wenn keine Straßendaten vorliegen.

Belegt ist nur, dass dort jemand das Gleis quert. Richtung (quer zum Gleis), Länge und Verkehr sind Annahmen. Die
Stücke enden vor Gebäuden, damit niemand durch Wände fährt.
"""
import math

from .. import geometry

REACH_M = 35.0
MIN_HALF_M = 8.0
## Querungen derselben Art in diesem Abstand gehören zu einem Stück, zum Beispiel über beide Richtungsgleise.
MERGE_M = 12.0
SPAN_M = 4.0
BUILDING_GAP_M = 1.0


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
            height = positions[s["from_node"]][2]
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
                crossings.append({"crossing_id": point["id"], "from_m": round(max(0.0, along - SPAN_M), 2), "to_m": round(min(length, along + SPAN_M), 2)})
        foot = group[0]["kind"] == "pedestrian"
        out.append({"id": f"rd-{len(out) + 1:03d}", "kind": "foot" if foot else "car",
                    "points": [[round(start[0], 2), round(start[1], 2), round(h, 2)], [round(end[0], 2), round(end[1], 2), round(h, 2)]],
                    "speed_kmh": None, "both_ways": True, "crossings": sorted(crossings, key=lambda c: c["from_m"]), "claim": "assumed", "meta": meta})
    return out
