"""Gebäude aus CityGML 1.0/2.0 und CityJSON 1.x/2.0. Ergebnis: Flächen mit Art und Ringen in Paketkoordinaten."""
import io
import json
from dataclasses import dataclass, field

import numpy as np
from lxml import etree

from .common import GeoImportError, members
from .crs import parse_srs, strip_zone_prefix

GML = "http://www.opengis.net/gml"
KINDS = {"GroundSurface": "ground", "RoofSurface": "roof", "WallSurface": "wall", "ClosureSurface": "closure", "OuterCeilingSurface": "wall", "OuterFloorSurface": "ground"}
# AdV-Schlüssel der Dachform. An einer echten Datei gegenprüfen.
ROOF_TYPES = {"1000": "flat", "2100": "shed", "2200": "shed", "3100": "gable", "3200": "hip", "3300": "half_hip", "3400": "mansard", "3500": "pyramid", "3700": "dome"}


@dataclass
class Building:
    object_id: str
    name: str | None = None
    surfaces: list = field(default_factory=list)   # (Art | None, [Ring als (n,3)-Feld, …]) – erster Ring außen
    measured_height: float | None = None
    roof_code: str | None = None
    function: str | None = None                   # Nutzungsart, wie die Quelle sie nennt
    created: str | None = None
    lod: int = 2
    source_id: str = ""


def _local(element):
    return etree.QName(element).localname


def _ring(element):
    lists = element.findall(f".//{{{GML}}}posList")
    if lists:
        values = np.array(" ".join(p.text or "" for p in lists).split(), dtype=float)
    else:
        values = np.array(" ".join(p.text or "" for p in element.findall(f".//{{{GML}}}pos")).split(), dtype=float)
    if values.size < 9 or values.size % 3:
        return None
    ring = values.reshape(-1, 3)
    if np.allclose(ring[0], ring[-1]):
        ring = ring[:-1]
    return ring if len(ring) >= 3 else None


def _polygons(element):
    for polygon in element.iter(f"{{{GML}}}Polygon", f"{{{GML}}}Triangle", f"{{{GML}}}PolygonPatch"):
        outer = polygon.find(f"{{{GML}}}exterior")
        ring = None if outer is None else _ring(outer)
        if ring is None:
            continue
        holes = [r for r in (_ring(i) for i in polygon.findall(f"{{{GML}}}interior")) if r is not None]
        yield [ring, *holes]


def _child(element, name):
    for child in element:
        if isinstance(child.tag, str) and _local(child) == name:
            return child
    return None


def _text(element, name):
    child = _child(element, name)
    return child.text.strip() if child is not None and child.text else None


def _building(element, object_id, parent_name=None):
    b = Building(object_id=object_id, name=_text(element, "name") or parent_name, created=_text(element, "creationDate"),
                 function=_text(element, "function"))
    height = _text(element, "measuredHeight")
    b.measured_height = float(height) if height else None
    b.roof_code = _text(element, "roofType")
    for child in element:
        if isinstance(child.tag, str) and _local(child) == "boundedBy":
            for surface in child:
                kind = KINDS.get(_local(surface))
                if kind:
                    b.surfaces += [(kind, rings) for rings in _polygons(surface)]
    if not b.surfaces:  # LoD1: nur ein Körper ohne Flächenarten
        for tag, lod in (("lod2Solid", 2), ("lod2MultiSurface", 2), ("lod1Solid", 1), ("lod1MultiSurface", 1)):
            geometry = _child(element, tag)
            if geometry is not None:
                b.surfaces = [(None, rings) for rings in _polygons(geometry)]
                b.lod = lod
                break
    return b


def read_citygml(stream, name):
    """Liefert (srsName, [Building]). Externe Entitäten werden nicht aufgelöst."""
    srs, out = None, []
    context = etree.iterparse(stream, events=("end",), resolve_entities=False, no_network=True, load_dtd=False, huge_tree=False)
    for _, element in context:
        if not isinstance(element.tag, str):
            continue
        if srs is None and element.get("srsName"):
            srs = element.get("srsName")
        if _local(element) != "Building":
            continue
        if srs is None:
            holder = element.find(".//*[@srsName]")
            srs = holder.get("srsName") if holder is not None else None
        object_id = element.get(f"{{{GML}}}id") or f"{name}-{len(out) + 1}"
        main = _building(element, object_id)
        if main.surfaces:
            out.append(main)
        for number, part in enumerate(element.iter("{*}BuildingPart"), 1):
            b = _building(part, part.get(f"{{{GML}}}id") or f"{object_id}-teil-{number}", main.name)
            b.created = b.created or main.created
            if b.surfaces:
                out.append(b)
        element.clear()
    return srs, out


def _cityjson_surfaces(geometry, vertices):
    kind = geometry.get("type")
    boundaries = geometry.get("boundaries", [])
    semantics = geometry.get("semantics") or {}
    types = [s.get("type") for s in semantics.get("surfaces", [])]
    values = semantics.get("values")
    if kind == "Solid":
        surfaces = [s for shell in boundaries for s in shell]
        flat = [v for shell in values for v in (shell or [None] * len(boundaries[0]))] if values else [None] * len(surfaces)
    elif kind in ("MultiSurface", "CompositeSurface"):
        surfaces = boundaries
        flat = values or [None] * len(surfaces)
    else:
        return
    for surface, value in zip(surfaces, flat):
        rings = [vertices[np.array(r, dtype=int)] for r in surface if len(r) >= 3]
        if rings:
            yield (KINDS.get(types[value]) if value is not None else None), rings


def read_cityjson(stream, name):
    data = json.load(io.TextIOWrapper(stream, encoding="utf-8"))
    if data.get("type") != "CityJSON":
        raise GeoImportError(f"{name}: kein CityJSON")
    vertices = np.array(data.get("vertices", []), dtype=float).reshape(-1, 3)
    transform = data.get("transform")
    if transform:
        vertices = vertices * np.array(transform["scale"]) + np.array(transform["translate"])
    out = []
    objects = data.get("CityObjects", {})
    for key in sorted(objects):
        obj = objects[key]
        if obj.get("type") not in ("Building", "BuildingPart") or not obj.get("geometry"):
            continue
        parent = objects.get((obj.get("parents") or [None])[0], {})
        attributes = {**parent.get("attributes", {}), **obj.get("attributes", {})}
        geometry = max(obj["geometry"], key=lambda g: float(g.get("lod", 0)))
        height, roof = attributes.get("measuredHeight"), attributes.get("roofType")
        b = Building(object_id=key, name=attributes.get("name"), measured_height=float(height) if height else None,
                     roof_code=str(roof) if roof is not None else None, created=attributes.get("creationDate"),
                     function=str(attributes["function"]) if attributes.get("function") else None,
                     lod=int(float(geometry.get("lod", 2))))
        b.surfaces = list(_cityjson_surfaces(geometry, vertices))
        if b.surfaces:
            out.append(b)
    return (data.get("metadata") or {}).get("referenceSystem"), out


def read_buildings(path, declared_crs, declared_vertical, projector, report):
    """Alle Gebäude einer Datei oder eines Archivs, Lage im Paket-CRS."""
    for name, stream in members(path, (".gml", ".xml", ".json", ".cityjson")):
        reader = read_cityjson if name.lower().endswith((".json", ".cityjson")) else read_citygml
        srs, found = reader(stream, name)
        horizontal, vertical = parse_srs(srs)
        if horizontal is None:
            horizontal = declared_crs
            report.warn(f"{name}: Datei nennt kein Lagesystem, angenommen wird {declared_crs}")
        elif declared_crs and horizontal != declared_crs:
            report.warn(f"{name}: Datei nennt {horizontal}, in der Quelle steht {declared_crs}; die Datei gilt")
        if not horizontal:
            raise GeoImportError(f"{name}: Bezugssystem unbekannt, bitte crs in der Quelle angeben")
        if vertical and declared_vertical and vertical != declared_vertical:
            report.warn(f"{name}: Höhen in {vertical} statt {declared_vertical}; keine Umrechnung, Abweichung prüfen")
        for b in found:
            surfaces = []
            for kind, rings in b.surfaces:
                moved = []
                for ring in rings:
                    ring = strip_zone_prefix(ring.copy(), report, name)
                    ring[:, 0], ring[:, 1] = projector.to_target(horizontal, ring[:, 0], ring[:, 1])
                    moved.append(ring)
                surfaces.append((kind, moved))
            b.surfaces = surfaces
            yield b
