#!/usr/bin/env python3
"""Setzt die Abschrift der Overpass-Antwort vom 25.12.2026 zu einer Overpass-JSON-Datei zusammen und prüft sie.

Die Antwort ließ sich hier nur als Text im Browser lesen, deshalb diese Abschrift. Probe: Die Länge jedes Weges muss mit der
Länge übereinstimmen, die der Server selbst berechnet hat (laengen.txt). Ein Zahlendreher in einer Koordinate fällt so auf.
"""
import json
import math
import pathlib

HERE = pathlib.Path(__file__).parent
RADIUS_M = 40000000 / (2 * math.pi)  # so rechnet Overpass


def tags(text, separator):
    return dict(part.split("=", 1) for part in text.split(separator) if part)


def distance(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (*a, *b))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * RADIUS_M * math.asin(math.sqrt(h))


nodes, ways = {}, {}
for part in (HERE / "knoten.txt").read_text().strip().split(";"):
    key, lat, lon = part.split()
    nodes[int(key)] = (float(lat), float(lon))
for line in (HERE / "wege.txt").read_text().splitlines():
    key, refs = line.split(":")
    ways[int(key)] = [int(n) for n in refs.split()]
common, way_tags = {}, {}
for line in (HERE / "wege-tags.txt").read_text().splitlines():
    key, rest = line.split(" ", 1)
    if key == "*":
        common = tags(rest, " ")
    else:
        way_tags[int(key)] = tags(rest, " ")
node_tags = {int(line.split(" ", 1)[0]): tags(line.split(" ", 1)[1], "|") for line in (HERE / "knoten-tags.txt").read_text(encoding="utf-8").splitlines()}

expected = {int(k): float(v) for k, v in (line.split() for line in (HERE / "laengen.txt").read_text().splitlines())}
assert set(expected) == set(ways) and set(node_tags) <= set(nodes) and set(way_tags) <= set(ways)
worst = max(abs(sum(distance(nodes[a], nodes[b]) for a, b in zip(refs, refs[1:])) - expected[key]) for key, refs in ways.items())
assert worst < 0.01, f"Abschrift weicht {worst:.3f} m ab"

elements = [{"type": "node", "id": key, "lat": lat, "lon": lon, **({"tags": node_tags[key]} if key in node_tags else {})} for key, (lat, lon) in sorted(nodes.items())]
extra = 0
for line in (HERE / "bahnsteige.txt").read_text(encoding="utf-8").splitlines():
    key, name, more, points = line.split("|")
    refs = []
    for point in points.split(","):
        lat, lon = map(float, point.split())
        extra += 1
        refs.append(-extra)   # Knoten-IDs der Bahnsteige sind nicht mitgeschrieben, negative IDs stehen dafür
        elements.append({"type": "node", "id": -extra, "lat": lat, "lon": lon})
    if refs and points.split(",")[0] == points.split(",")[-1]:
        elements.pop()
        refs[-1] = refs[0]
    ways[int(key)] = refs
    way_tags[int(key)] = {"railway": "platform", "public_transport": "platform", "tram": "yes", "name": name, **tags(more, ";")} if "ref=3;4" not in more else \
        {"railway": "platform", "public_transport": "platform", "tram": "yes", "name": name, "ref": "3;4"}
elements += [{"type": "way", "id": key, "nodes": refs, "tags": {**(common if way_tags.get(key, {}).get("railway") != "platform" else {}), **way_tags.get(key, {})}} for key, refs in sorted(ways.items())]
out = HERE.parent / "gleise.osm.json"
out.write_text(json.dumps({"version": 0.6, "generator": "Overpass API (Abschrift)", "osm3s": {"timestamp_osm_base": "2026-12-25T14:15:26Z",
               "copyright": "The data included in this document is from www.openstreetmap.org. The data is made available under ODbL."},
               "elements": elements}, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
print(f"{out.name}: {len(nodes)} Gleisknoten, {len(expected)} Gleiswege, größte Längenabweichung {worst * 1000:.1f} mm")
