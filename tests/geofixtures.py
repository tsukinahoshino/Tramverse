"""Erfundene Eingabedateien für den Import: Gelände, Gebäude, Gleise. Kein Bezug zu einem echten Ort."""
import json
import pathlib
import zipfile

import numpy as np
import tifffile
from pyproj import Transformer

E0, N0 = 500000.0, 5800000.0
TO_WGS = Transformer.from_crs("EPSG:25833", "EPSG:4326", always_xy=True)


def height(east, north):
    return 30.0 + 0.004 * (east - E0) + 0.5 * np.sin((north - N0) / 120.0)


def write_dgm(path):
    east = E0 + np.arange(1000) + 0.5
    north = N0 + 1000 - np.arange(1000) - 0.5
    values = height(*np.meshgrid(east, north)).astype(np.float32)
    keys = (1, 1, 0, 2, 1025, 0, 1, 1, 3072, 0, 1, 25833)
    tifffile.imwrite(path, values, extratags=[(33550, "d", 3, (1.0, 1.0, 0.0), False), (33922, "d", 6, (0.0, 0.0, 0.0, E0, N0 + 1000, 0.0), False),
                                              (34735, "H", len(keys), keys, False), (42113, "s", 0, "-9999", False)], compression="deflate")


def _polygon(points):
    text = " ".join(f"{x:.3f} {y:.3f} {z:.3f}" for x, y, z in [*points, points[0]])
    return f"<gml:Polygon><gml:exterior><gml:LinearRing><gml:posList>{text}</gml:posList></gml:LinearRing></gml:exterior></gml:Polygon>"


def house(east, north, width=20.0, depth=12.0, eaves=8.0, ridge=4.0):
    """Satteldachhaus als Liste (Art, Ring); Ringe von außen gesehen gegen den Uhrzeigersinn."""
    z = float(height(east, north))
    w, e, s, n, m = east, east + width, north, north + depth, north + depth / 2
    top, peak = z + eaves, z + eaves + ridge
    return [
        ("GroundSurface", [(w, s, z), (w, n, z), (e, n, z), (e, s, z)]),
        ("WallSurface", [(w, s, z), (e, s, z), (e, s, top), (w, s, top)]),
        ("WallSurface", [(e, n, z), (w, n, z), (w, n, top), (e, n, top)]),
        ("WallSurface", [(e, s, z), (e, n, z), (e, n, top), (e, m, peak), (e, s, top)]),
        ("WallSurface", [(w, n, z), (w, s, z), (w, s, top), (w, m, peak), (w, n, top)]),
        ("RoofSurface", [(w, s, top), (e, s, top), (e, m, peak), (w, m, peak)]),
        ("RoofSurface", [(w, m, peak), (e, m, peak), (e, n, top), (w, n, top)]),
    ]


HOUSES = [(E0 + 180, N0 + 530), (E0 + 320, N0 + 455), (E0 + 620, N0 + 530)]


def write_citygml(path, houses=HOUSES):
    parts = []
    for number, (east, north, *size) in enumerate(houses, 1):
        surfaces = "".join(f"<bldg:boundedBy><bldg:{kind}><bldg:lod2MultiSurface><gml:MultiSurface><gml:surfaceMember>{_polygon(ring)}"
                           f"</gml:surfaceMember></gml:MultiSurface></bldg:lod2MultiSurface></bldg:{kind}></bldg:boundedBy>" for kind, ring in house(east, north, *size))
        parts.append(f'<core:cityObjectMember><bldg:Building gml:id="TEST{number}"><core:creationDate>2026-01-15</core:creationDate>'
                     f"<bldg:roofType>3100</bldg:roofType><bldg:measuredHeight>12.0</bldg:measuredHeight>{surfaces}</bldg:Building></core:cityObjectMember>")
    text = ('<?xml version="1.0" encoding="UTF-8"?><core:CityModel xmlns:core="http://www.opengis.net/citygml/1.0" '
            'xmlns:bldg="http://www.opengis.net/citygml/building/1.0" xmlns:gml="http://www.opengis.net/gml">'
            '<gml:boundedBy><gml:Envelope srsName="urn:adv:crs:ETRS89_UTM33*DE_DHHN2016_NH" srsDimension="3"/></gml:boundedBy>'
            + "".join(parts) + "</core:CityModel>")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("lod2_test.gml", text)


def write_cityjson(path, houses=HOUSES):
    vertices, objects = [], {}
    for number, (east, north) in enumerate(houses, 1):
        boundaries, kinds = [], []
        for kind, ring in house(east, north):
            start = len(vertices)
            vertices += [[round((p[0] - E0) * 1000), round((p[1] - N0) * 1000), round(p[2] * 1000)] for p in ring]
            boundaries.append([list(range(start, len(vertices)))])
            kinds.append({"type": kind})
        objects[f"TEST{number}"] = {"type": "Building", "attributes": {"roofType": "3100"},
                                    "geometry": [{"type": "MultiSurface", "lod": "2", "boundaries": boundaries,
                                                  "semantics": {"surfaces": kinds, "values": list(range(len(kinds)))}}]}
    path.write_text(json.dumps({"type": "CityJSON", "version": "2.0", "CityObjects": objects, "vertices": vertices,
                                "transform": {"scale": [0.001] * 3, "translate": [E0, N0, 0]},
                                "metadata": {"referenceSystem": "https://www.opengis.net/def/crs/EPSG/0/25833"}}), encoding="utf-8")


def _curve():
    """Gleisverlauf Ost, dann Linksbogen (R = 120 m) um 30 Grad, dann gerade weiter."""
    points = [(x, 500.0) for x in (0, 60, 150, 250, 350)]
    for k in range(1, 7):
        a = np.radians(5 * k)
        points.append((350 + 120 * np.sin(a), 500 + 120 * (1 - np.cos(a))))
    x, y = points[-1]
    for d in (60, 150, 250):
        points.append((x + d * np.cos(np.radians(30)), y + d * np.sin(np.radians(30))))
    return points


def layout():
    """Knoten und Wege in Metern ab (E0, N0)."""
    nodes, ways = {}, []

    def add(key, point, tags=None):
        nodes[key] = (point, tags or {})
        return key

    main = [add(100 + i, p) for i, p in enumerate(_curve())]
    nodes[101] = (nodes[101][0], {"railway": "tram_stop", "name": "Testplatz West", "ref:IFOPT": "de:00000:1"})
    nodes[103] = (nodes[103][0], {"railway": "switch"})
    nodes[113] = (nodes[113][0], {"railway": "tram_stop", "name": "Testplatz Nordost"})
    tags = {"railway": "tram", "gauge": "1000", "electrified": "contact_line", "voltage": "600", "embedded": "yes", "surface": "asphalt"}
    ways.append((1, main, tags))
    # Abzweig nach rechts ab Knoten 103
    branch = [103, add(200, (280.0, 497.0)), add(201, (310.0, 488.0)), add(202, (345.0, 476.0)), add(203, (420.0, 450.0))]
    nodes[202] = (nodes[202][0], {"railway": "tram_stop", "name": "Testhof"})
    ways.append((2, branch, {**tags, "maxspeed": "20", "oneway": "yes"}))
    # Querendes Gleis: Kreuzung im Knoten 102
    cross = [add(300, (150.0, 420.0)), 102, add(301, (150.0, 580.0))]
    ways.append((3, cross, {"railway": "tram", "gauge": "1000"}))
    return nodes, ways


def write_overpass(path):
    nodes, ways = layout()
    elements = []
    for key, ((x, y), tags) in sorted(nodes.items()):
        lon, lat = TO_WGS.transform(E0 + x, N0 + y)
        elements.append({"type": "node", "id": key, "lon": lon, "lat": lat, **({"tags": tags} if tags else {})})
    elements += [{"type": "way", "id": key, "nodes": refs, "tags": tags} for key, refs, tags in ways]
    path.write_text(json.dumps({"osm3s": {"timestamp_osm_base": "2026-12-01T00:00:00Z"}, "elements": elements}), encoding="utf-8")


def write_hall(folder):
    """Abstellhalle 60 × 15 m mit Ausfahrt nach Osten, drei Gleise darin und eins daneben. Gibt den Block "depot" und die Eingaben dafür zurück."""
    write_citygml(folder / "halle.zip", [(E0 + 180, N0 + 700, 60.0, 15.0, 7.0, 1.5)])
    lines = [("1", 711.0, 711.0), ("2", 707.4, 707.4), ("3", 703.3, 703.9), ("4", 690.0, 690.0)]      # Gleis 3 ist schräg gezeichnet
    elements = []
    for i, (number, west, east) in enumerate(lines):
        for k, (x, y) in enumerate(((182.0, west), (239.0, east), (270.0, east))):
            lon, lat = TO_WGS.transform(E0 + x, N0 + y)
            elements.append({"type": "node", "id": 10 * i + k + 1, "lon": lon, "lat": lat})
        elements += [{"type": "way", "id": 1000 + 10 * i + k, "nodes": [10 * i + k + 1, 10 * i + k + 2], "tags": {"railway": "tram", "railway:track_ref": number}} for k in (0, 1)]
    (folder / "halle.json").write_text(json.dumps({"osm3s": {"timestamp_osm_base": "2026-12-01T00:00:00Z"}, "elements": elements}), encoding="utf-8")
    own = {"preset": "synthetic", "retrieved_on": "2026-12-25"}
    spec = {"name": "Betriebshof Importtest, Abstellhalle", "use": "stabling", "style": "concrete_beams", "exit_azimuth_deg": 88.0, "objects": ["TEST1"], "frames": [5.0, 5.0, 11], "clear_m": 6.0,
            "wire_m": 5.5, "frame_note": "Erfunden.", "look_note": "Erfunden.", "stand": {"track": "2", "nose_m": 10.0}, "yard_m": 40.0, "ortho": {"preset": "lgb-dop", "retrieved_on": "2026-12-25"},
            "skylights": [{"kind": "dome", "x_m": [4.0, 11.0], "z_m": [10.0, 30.0], "width_m": 1.5, "length_m": 1.5}],
            "photos": [{"id": "src-halle-bild", "title": "Erfunden", "publisher": "Test", "reference": "-", "retrieved_on": "2026-12-25"}]}
    inputs = [{"type": "buildings", "files": ["halle.zip"], **own},
              {"type": "osm", "files": ["halle.json"], "crs": "EPSG:4326", "license": "odbl-osm", "title": "Erfundene Hallengleise", **own}]
    return spec, inputs


def bbox():
    lon, lat = TO_WGS.transform([E0 - 20, E0 + 1000], [N0 + 100, N0 + 900])
    return [lon[0], lat[0], lon[1], lat[1]]


def write_all(folder):
    """Schreibt Daten und Konfiguration, gibt den Pfad der Konfiguration zurück."""
    folder = pathlib.Path(folder)
    data = folder / "data"
    data.mkdir(parents=True, exist_ok=True)
    write_dgm(data / "dgm_test.tif")
    write_citygml(data / "lod2_test.zip")
    write_overpass(data / "osm_test.json")
    config = {
        "package": {"title": "Importtest (frei erfunden)", "version": "0.1.0"},
        "city": {"slug": "importtest", "name": "Importtest", "country": "DE", "state": None, "fictional": True},
        "epoch": {"slug": "synthetic", "label": "ohne Vorbild", "valid_from": "2026-01-01", "valid_to": "2026-12-31",
                  "reference_date": "2026-06-01", "rulebook_id": "de-bostrab-1987"},
        "crs": {"horizontal": "EPSG:25833", "vertical": "EPSG:7837"},
        "origin": {"easting_m": 500000, "northing_m": 5800000, "height_m": 30.0},
        "bbox": bbox(), "default_speed_kmh": 30, "gauge_mm": 1000,
        "inputs": [
            {"type": "osm", "files": ["osm_test.json"], "preset": "synthetic", "crs": "EPSG:4326", "retrieved_on": "2026-12-25",
             "license": "odbl-osm", "title": "Erfundene Testgleise"},
            {"type": "dgm", "files": ["dgm_test.tif"], "preset": "synthetic", "retrieved_on": "2026-12-25"},
            {"type": "buildings", "files": ["lod2_test.zip"], "preset": "synthetic", "retrieved_on": "2026-12-25"},
        ],
    }
    path = folder / "config.json"
    path.write_text(json.dumps(config, ensure_ascii=False, indent=1), encoding="utf-8")
    return path
