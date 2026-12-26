"""Straßen und Ampeln aus einem Overpass-Export (JSON) auf den Ausschnitt eines Pakets zuschneiden.

    python tools/osm_strassen.py <export.json> configs/import/potsdam-current.json data/potsdam/osm/strassen.osm.json

Behält Wege mit Straßenart nach roads.RANK, die den Ausschnitt berühren (bbox der Konfiguration mit MARGIN_DEG Rand), deren Knoten und die
Ampeln darauf. Werte und OSM-Nummern bleiben unverändert. Quelle: © OpenStreetMap-Mitwirkende, ODbL 1.0.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from tramverse.geoimport.roads import RANK  # noqa: E402

MARGIN_DEG = 0.002


def cut(data, bbox):
    west, south, east, north = bbox[0] - MARGIN_DEG, bbox[1] - MARGIN_DEG, bbox[2] + MARGIN_DEG, bbox[3] + MARGIN_DEG
    nodes, ways = {}, {}
    for item in data["elements"]:
        if item["type"] == "node":               # Overpass nennt Knoten mit und ohne Tags doppelt
            old = nodes.setdefault(item["id"], {k: item[k] for k in ("type", "id", "lat", "lon")})
            if item.get("tags"):
                old["tags"] = item["tags"]
        elif item["type"] == "way" and item.get("tags", {}).get("highway", "").removesuffix("_link") in RANK:
            ways[item["id"]] = {k: item[k] for k in ("type", "id", "nodes", "tags")}
    inside = lambda n: west <= n["lon"] <= east and south <= n["lat"] <= north
    ways = [w for _, w in sorted(ways.items()) if any(inside(nodes[n]) for n in w["nodes"])]
    used = sorted({n for w in ways for n in w["nodes"]})
    return {**{k: data[k] for k in ("version", "generator", "osm3s") if k in data}, "elements": [nodes[n] for n in used] + ways}


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    source, config, target = map(pathlib.Path, sys.argv[1:])
    out = cut(json.loads(source.read_text(encoding="utf-8")), json.loads(config.read_text(encoding="utf-8"))["bbox"])
    head = json.dumps({k: v for k, v in out.items() if k != "elements"}, ensure_ascii=False)
    rows = ",\n".join(json.dumps(e, ensure_ascii=False) for e in out["elements"])
    target.write_text(f'{head[:-1]}, "elements": [\n{rows}\n]}}\n', encoding="utf-8")
    print(sum(e["type"] == "way" for e in out["elements"]), "Wege,", sum(e["type"] == "node" for e in out["elements"]), "Knoten")
