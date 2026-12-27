"""Fahrleitungsmasten aus einem GeoJSON-Export für eine Stadt herauslösen.

    python tools/osm_masten.py <mast-kandidaten.geojson> data/<stadt>/osm/masten.geojson <Datenstand, z. B. 2026-12-25T21:21:35Z>

Behält Punkte mit power=catenary_mast und ihre OSM-Merkmale. Merkmale anderer Werkzeuge fallen weg.
Quelle: © OpenStreetMap-Mitwirkende, ODbL 1.0.
"""
import json
import pathlib
import sys

if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    source, target, stamp = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
    rows = []
    for feature in json.loads(source.read_text(encoding="utf-8"))["features"]:
        given = feature["properties"]
        tags = {k: str(v) for k, v in sorted((given.get("tags") or given).items()) if not k.startswith(("@", "tramverse")) and not isinstance(v, (dict, list)) and v is not None}
        if tags.get("power") != "catenary_mast" or feature["geometry"]["type"] != "Point":
            continue
        rows.append({"type": "Feature", "id": feature["id"], "properties": tags, "geometry": {"type": "Point", "coordinates": feature["geometry"]["coordinates"][:2]}})
    rows.sort(key=lambda f: int(f["id"].split("/")[1]))
    head = {"type": "FeatureCollection", "copyright": "© OpenStreetMap-Mitwirkende, ODbL 1.0, https://www.openstreetmap.org/copyright", "timestamp": stamp}
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(head, ensure_ascii=False)[:-1] + ', "features": [\n' + ",\n".join(json.dumps(r, ensure_ascii=False) for r in rows) + "\n]}\n", encoding="utf-8")
    print(len(rows), "Masten")
