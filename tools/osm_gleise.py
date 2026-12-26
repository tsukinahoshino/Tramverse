"""Straßenbahngleise samt Halten und Signalen aus einem Overpass-Export (JSON) für eine Stadt herauslösen.

    python tools/osm_gleise.py <export.json> data/<stadt>/osm/netz.osm.json [<auszug.osm> …]

Behält alle Wege mit railway=tram und deren Knoten. Weitere Auszüge (OSM-XML) steuern nur Merkmale zu Knoten auf diesen Wegen bei, zum
Beispiel Übergänge, wenn der große Export sie nicht nennt. Quelle: © OpenStreetMap-Mitwirkende, ODbL 1.0.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from tramverse.geoimport import osm  # noqa: E402

if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    source, target, *more = map(pathlib.Path, sys.argv[1:])
    data = json.loads(source.read_text(encoding="utf-8"))
    nodes, ways = {}, {}
    for item in data["elements"]:
        if item["type"] == "node":               # Overpass nennt Knoten mit und ohne Tags doppelt
            old = nodes.setdefault(item["id"], {k: item[k] for k in ("type", "id", "lat", "lon")})
            if item.get("tags"):
                old["tags"] = item["tags"]
        elif item["type"] == "way" and item.get("tags", {}).get("railway") == "tram":
            ways[item["id"]] = {k: item[k] for k in ("type", "id", "nodes", "tags")}
    used = sorted({n for w in ways.values() for n in w["nodes"]})
    added = 0
    for path in more:
        for part in osm.read_osm(path):
            for n in used:
                tags = part.nodes.get(n, (0, 0, {}))[2]
                if tags and not nodes[n].get("tags"):
                    nodes[n]["tags"] = tags
                    added += 1
    head = json.dumps({k: data[k] for k in ("version", "generator", "osm3s") if k in data}, ensure_ascii=False)
    rows = ",\n".join(json.dumps(e, ensure_ascii=False) for e in [nodes[n] for n in used] + [w for _, w in sorted(ways.items())])
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(f'{head[:-1]}, "elements": [\n{rows}\n]}}\n', encoding="utf-8")
    print(len(ways), "Wege,", len(used), "Knoten,", added, "Merkmale ergänzt")
