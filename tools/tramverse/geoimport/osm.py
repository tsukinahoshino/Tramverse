"""OSM-Daten aus OSM-XML, Overpass-JSON oder GeoJSON als Knoten (mit Tags) und Wege."""
import io
import json
from dataclasses import dataclass, field

from lxml import etree

from .common import GeoImportError, members


@dataclass
class Extract:
    nodes: dict = field(default_factory=dict)   # id -> (lon, lat, tags)
    ways: dict = field(default_factory=dict)    # id -> (Knoten-IDs, tags)
    timestamp: str | None = None
    source_of: dict = field(default_factory=dict)  # Weg- oder Knoten-ID -> Quellen-ID

    def add_node(self, key, lon, lat, tags):
        old = self.nodes.get(key)
        self.nodes[key] = (lon, lat, {**(old[2] if old else {}), **tags})

    def merge(self, other, source_id):
        for key, (lon, lat, tags) in other.nodes.items():
            self.add_node(key, lon, lat, tags)
            self.source_of.setdefault(("n", key), source_id)
        for key, way in other.ways.items():
            self.ways[key] = way
            self.source_of[("w", key)] = source_id


def _xml(stream):
    out = Extract()
    newest = None
    for _, element in etree.iterparse(stream, events=("end",), resolve_entities=False, no_network=True, load_dtd=False):
        if element.tag == "meta" and element.get("osm_base"):
            out.timestamp = element.get("osm_base")
        if element.tag not in ("node", "way"):
            continue
        tags = {t.get("k"): t.get("v") for t in element.findall("tag")}
        newest = max(filter(None, (newest, element.get("timestamp"))), default=None)
        if element.tag == "node":
            out.add_node(int(element.get("id")), float(element.get("lon")), float(element.get("lat")), tags)
        else:
            out.ways[int(element.get("id"))] = ([int(n.get("ref")) for n in element.findall("nd")], tags)
        element.clear()
    out.timestamp = out.timestamp or newest
    return out


def _overpass(data):
    out = Extract(timestamp=(data.get("osm3s") or {}).get("timestamp_osm_base"))
    for item in data["elements"]:
        if item["type"] == "node":
            out.add_node(item["id"], item["lon"], item["lat"], item.get("tags", {}))
        elif item["type"] == "way" and "nodes" in item:
            out.ways[item["id"]] = (item["nodes"], item.get("tags", {}))
    return out


def _geojson(data):
    """GeoJSON kennt in Wegen keine Knoten-IDs: Punkte mit gleicher Koordinate (7 Nachkommastellen) sind derselbe Knoten.

    Knoten mit eigenem Eintrag behalten ihre OSM-Nummer, die übrigen bekommen eine laufende negative Nummer.
    """
    out = Extract(timestamp=data.get("timestamp"))
    index = {}
    known = {}
    for feature in data["features"]:
        geometry = feature.get("geometry") or {}
        raw = str(feature.get("id") or (feature.get("properties") or {}).get("@id") or "")
        if geometry.get("type") == "Point" and raw.startswith("node/") and raw[5:].isdigit():
            lon, lat = geometry["coordinates"][:2]
            known.setdefault((round(lon, 7), round(lat, 7)), int(raw[5:]))

    def node(lon, lat, tags=None):
        key = (round(lon, 7), round(lat, 7))
        if key not in index:
            index[key] = known.get(key) or -(len(index) + 1)
        out.add_node(index[key], lon, lat, tags or {})
        return index[key]

    for number, feature in enumerate(data["features"], 1):
        geometry = feature.get("geometry") or {}
        properties = feature.get("properties") or {}
        tags = {k: str(v) for k, v in (properties.get("tags") or properties).items() if v is not None and not isinstance(v, (dict, list))}
        raw = str(feature.get("id") or properties.get("@id") or "")
        way_id = int(raw.split("/")[-1]) if raw.split("/")[-1].isdigit() else number
        if geometry.get("type") == "Point":
            node(*geometry["coordinates"][:2], tags)
        elif geometry.get("type") in ("LineString", "MultiLineString"):
            lines = [geometry["coordinates"]] if geometry["type"] == "LineString" else geometry["coordinates"]
            for part, line in enumerate(lines):
                out.ways[way_id if part == 0 else way_id * 1000 + part] = ([node(*c[:2]) for c in line], tags)
    return out


def read_osm(path):
    for name, stream in members(path, (".osm", ".xml", ".json", ".geojson")):
        if name.lower().endswith((".osm", ".xml")):
            yield _xml(stream)
            continue
        data = json.load(io.TextIOWrapper(stream, encoding="utf-8"))
        if "elements" in data:
            yield _overpass(data)
        elif data.get("type") == "FeatureCollection":
            yield _geojson(data)
        else:
            raise GeoImportError(f"{name}: weder Overpass-JSON noch GeoJSON")
