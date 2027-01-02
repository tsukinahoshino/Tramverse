"""Geodaten-Import mit erfundenen Eingaben. Echte LGB- oder OSM-Dateien sind hier nicht geprüft."""
import json
import math
import os
import pathlib
import shutil
import subprocess
import sys

import numpy as np
import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tests"))

import geofixtures as fx  # noqa: E402
from tramverse import contracts, geometry as geo, package, rules  # noqa: E402
from tramverse.geoimport import buildings, depot, dgm, mesh, operation, ortho, osm, roads, run as importer, scene, tracks  # noqa: E402
from tramverse.geoimport.common import GeoImportError, Report  # noqa: E402
from tramverse.geoimport.crs import Projector, parse_srs  # noqa: E402


@pytest.fixture(scope="module")
def imported(tmp_path_factory):
    folder = tmp_path_factory.mktemp("import")
    config = fx.write_all(folder)
    report = importer.run(config, folder / "data", folder / "source")
    data, found = contracts.load_source(folder / "source")
    assert data is not None, [str(f) for f in found]
    return folder, data, report


def load(folder, name):
    return json.loads((folder / "source" / name).read_text(encoding="utf-8"))


def errors(data, channel=None):
    return [str(f) for f in rules.check(data, channel) if f.level == "Fehler"]


def test_source_satisfies_contract(imported):
    assert errors(imported[1]) == []


def test_raw_import_cannot_be_released(imported):
    assert any(line.split()[1] == "P3" for line in errors(imported[1], "stable"))


def test_network(imported):
    track = load(imported[0], "track.json")
    assert len(track["segments"]) == 4
    assert len(track["switches"]) == 1
    assert [b["side"] for b in track["switches"][0]["branches"]] == ["straight", "right"]
    assert [c["kind"] for c in track["crossings"]] == ["tram"]
    assert {s["name"] for s in track["stops"]} == {"Testplatz West", "Testplatz Nordost", "Testhof"}
    assert next(s for s in track["stops"] if s["name"] == "Testplatz West")["external_ids"]["dhid"] == "de:00000:1"
    assert track["gauge_mm"]["value"] == 1000


def test_track_passes_through_source_points(imported):
    assert imported[2].stats["größte Abweichung von der OSM-Linie m"] < 1.0


def test_heights_follow_terrain(imported):
    track = load(imported[0], "track.json")
    for node in track["nodes"]:
        east, north, h = node["position"]
        assert h == pytest.approx(fx.height(fx.E0 + east, fx.N0 + north) - 30.0, abs=0.02)
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    for s in track["segments"]:
        assert positions[s["from_node"]][2] + geo.height_change(s["gradient"]) == pytest.approx(positions[s["to_node"]][2], abs=0.01)


def ground_faces(folder, lod=0):
    """Alle Dreiecke der Geländenetze, Godot-Achsen, relativ zum Ursprung der Testdaten."""
    out = []
    for path in sorted((folder / "geometry" / "chunks").glob(f"ch-*/terrain{lod}.res.tvm")):
        _, x, y = path.parent.name.split("-")
        corner = np.array(((int(x) - 2000) * 250.0, 0.0, -(int(y) - 23200) * 250.0))
        out += [points[index] + corner for _, points, _, index in mesh.read(path)]
    return np.concatenate(out)


def test_ground_never_covers_the_rails(imported):
    """Das 5-m-Raster darf das Gleis nirgends überragen, das Band darunter liegt auf Gleishöhe."""
    track = load(imported[0], "track.json")
    at = scene._axis(track, {"easting_m": 500000, "northing_m": 5800000})
    checked = 0
    every = ground_faces(imported[0] / "source")
    low, high = every[:, :, [0, 2]].min(axis=1), every[:, :, [0, 2]].max(axis=1)
    for s in track["segments"]:
        length = geo.alignment_length(s["alignment"])
        for metre in np.arange(3.0, length - 3.0, 7.3):
            point, _, level = at(s["id"], float(metre))
            x, z = point[0], -point[1]
            faces = every[((low <= (x, z)) & (high >= (x, z))).all(axis=1)]
            a, b, c = faces[:, 0], faces[:, 1], faces[:, 2]
            det = (b[:, 2] - c[:, 2]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 2] - c[:, 2])
            flat = np.abs(det) > 1e-9
            a, b, c, det = a[flat], b[flat], c[flat], det[flat]
            u = ((b[:, 2] - c[:, 2]) * (x - c[:, 0]) + (c[:, 0] - b[:, 0]) * (z - c[:, 2])) / det
            v = ((c[:, 2] - a[:, 2]) * (x - c[:, 0]) + (a[:, 0] - c[:, 0]) * (z - c[:, 2])) / det
            hit = (u >= 0) & (v >= 0) & (u + v <= 1)
            heights = u[hit] * a[hit, 1] + v[hit] * b[hit, 1] + (1 - u[hit] - v[hit]) * c[hit, 1]
            assert level - 0.004 < heights.max() < level + scene.BED_LIFT_M, (s["id"], metre)      # die Bettung liegt um BED_LIFT_M darüber
            checked += 1
    assert checked > 50


def test_bridge_carries_the_track(imported, tmp_path):
    """Ein Graben quer zum Gleis: Mit beschriebener Brücke bleibt das Gleis oben, ohne sie fällt es hinein."""
    ditch = dgm.Terrain([dgm.Tile(np.where(np.abs(np.arange(200) - 100) < 20, 20.0, 35.0)[None, :].repeat(200, axis=0).astype(np.float32), 500000.5, 5800199.5, 1.0, "EPSG:25833")],
                        Projector("EPSG:25833"))
    assert ditch.rail_level(500100.0, 5800100.0) == pytest.approx(20.0)
    ditch.bridges = [dgm.Bridge("Test", [[500070, 5800090], [500070, 5800110], [500130, 5800110], [500130, 5800090]], ditch)]
    assert ditch.bridges[0].levels == [35.0, 35.0]
    assert ditch.rail_level(500100.0, 5800100.0) == pytest.approx(35.0)
    assert ditch.rail_level(500100.0, 5800120.0) == pytest.approx(20.0)      # neben dem Deck
    assert ditch.sample(500100.0, 5800100.0) == pytest.approx(20.0)          # das Gelände selbst bleibt unverändert
    with pytest.raises(GeoImportError, match="konvex"):
        dgm.Bridge("verdreht", [[500070, 5800090], [500130, 5800110], [500070, 5800110], [500130, 5800090]], ditch)
    with pytest.raises(GeoImportError, match="fehlt das Gelände"):
        dgm.Bridge("daneben", [[500900, 5800090], [500900, 5800110], [500960, 5800110], [500960, 5800090]], ditch)


def test_no_ground_above_the_rails():
    """Am Brückenende senkt sich das Gleis, die Platte gibt dort nach und bleibt sonst, wie sie ist."""
    square = np.array([[0, 0, 5.0], [10, 0, 5.0], [0, 10, 5.0], [10, 10, 5.0], [50, 50, 5.0]])
    triangles = [[0, 1, 3], [0, 3, 2]]
    rail = np.array([[8.0, 2.0, 4.8]])
    lowered = scene.lower_below(square, triangles, rail, 0.02)
    assert lowered[[0, 1, 3], 2] == pytest.approx([4.78] * 3)
    assert lowered[[2, 4], 2] == pytest.approx([5.0, 5.0]), "nur das Dreieck über dem Gleis sinkt"
    assert (scene.lower_below(square, triangles, rail + (0, 0, 1.0), 0.02) == square).all()
    assert (scene.lower_below(square, triangles, np.empty((0, 3)), 0.02) == square).all()


def test_bridge_plate_gives_way_at_its_end():
    ground = dgm.Terrain([dgm.Tile(np.full((200, 200), 35.0, dtype=np.float32), 500000.5, 5800199.5, 1.0, "EPSG:25833")], Projector("EPSG:25833"))
    bridge = dgm.Bridge("Test", [[500070, 5800090], [500070, 5800110], [500130, 5800110], [500130, 5800090]], ground)
    origin = {"easting_m": 500000.0, "northing_m": 5800000.0, "height_m": 0.0}
    rails = np.array([(x, 100.0, 35.0 - max(0.0, x - 120.0) * 0.02) for x in range(60, 141)])      # senkt sich auf den letzten 10 m
    plate = scene.bridge_plate(bridge, ground, origin, rails, 0.02)
    assert plate[0, 0, 0] == pytest.approx(65.0) and plate[-1, 0, 0] == pytest.approx(135.0), "Übergang an beiden Enden"
    level = {round(x, 1): z for x, z in zip(plate[:, 2, 0], plate[:, 2, 2])}
    assert level[70.0] == pytest.approx(34.95) and level[130.0] < 34.8 - 0.02 + 1e-6
    assert (plate[[0, -1], :, 2] < 34.91).all(), "die Enden liegen unter dem Gelände"


def test_bridge_in_the_package(imported, tmp_path):
    folder, _, _ = imported
    corners = [[500100, 5800490], [500100, 5800510], [500200, 5800510], [500200, 5800490]]
    config = changed_config(folder, tmp_path, lambda c: c.update(bridges=[{"name": "Testbrücke", "corners": corners}]))
    report = importer.run(config, folder / "data", tmp_path / "bridge")
    data, _ = contracts.load_source(tmp_path / "bridge")
    assert errors(data) == []
    assert "Brücke Testbrücke, Höhe an den Widerlagern m" in report.stats
    provenance = json.loads((tmp_path / "bridge" / "provenance" / "import.json").read_text(encoding="utf-8"))
    meta = next(m for m in provenance["metas"] if m["id"] == "mt-bruecken")
    assert meta["evidence"] == "assumed"


def test_nothing_unconfirmed_is_claimed(imported):
    folder = imported[0]
    assert load(folder, "signals.json")["placements"] == []
    track = load(folder, "track.json")
    assert all(p["usable_length_m"]["value"] is None and p["height_mm"]["value"] is None for p in track["platforms"])
    assert all(sw["locked"] is None and sw["drive"] == "unknown" for sw in track["switches"])
    metas = load(folder, "provenance/import.json")["metas"]
    assert {m["workflow"] for m in metas} == {"raw"}
    assert all(m["evidence"] != "confirmed" for m in metas), "erfundene Quellen dürfen nie als belegt gelten"


def test_meshes_face_outwards_and_match_index(imported):
    folder = imported[0]
    city = load(folder, "city.json")
    assets = [a for c in city["chunks"] for a in c["assets"]] + [c["asset"] for c in city["clusters"]]
    for asset in assets:
        surfaces = mesh.read(folder / "source" / "geometry" / (asset["path"] + ".tvm"))
        assert sum(len(s[3]) for s in surfaces) == asset["triangles"], asset["path"]
        assert asset["kind"] == "occluder" or len(surfaces) == asset["surfaces"], asset["path"]
        for material, positions, normals, triangles in surfaces:
            a, b, c = (positions[triangles[:, i]] for i in range(3))
            turn = (np.cross(b - a, c - a) * normals[triangles].mean(axis=1)).sum(axis=1)
            assert (turn <= 1e-3).all(), f"{asset['path']} {material}: Rückseite vorn"


def test_lod2_keeps_roof(imported):
    city = load(imported[0], "city.json")
    assert [b["lod2"]["roof_type"] for b in city["buildings"]] == ["gable"] * 3
    assert all(b["lod1"]["height_m"] == pytest.approx(12.0, abs=0.01) for b in city["buildings"])


def test_odbl_copy_and_attribution(imported):
    folder = imported[0]
    assert "Open Database License" in (folder / "source" / "publish" / "odbl" / "LIZENZ.txt").read_text(encoding="utf-8")
    assert any("OpenStreetMap" in l["attribution"] for l in load(folder, "provenance/import.json")["licenses"])


def test_second_run_is_identical(imported, tmp_path):
    folder = imported[0]
    importer.run(folder / "config.json", folder / "data", tmp_path / "again")
    for name in ("track.json", "city.json", "timetable.json", "provenance/import.json"):
        assert (tmp_path / "again" / name).read_bytes() == (folder / "source" / name).read_bytes(), name


def test_foreign_folder_is_not_overwritten(imported, tmp_path):
    (tmp_path / "wichtig.txt").write_text("x")
    with pytest.raises(GeoImportError, match="nichts wird gelöscht"):
        importer.run(imported[0] / "config.json", imported[0] / "data", tmp_path)
    assert (tmp_path / "wichtig.txt").is_file()


def changed_config(folder, tmp_path, change):
    config = json.loads((folder / "config.json").read_text(encoding="utf-8"))
    change(config)
    path = tmp_path / "config.json"
    path.write_text(json.dumps(config), encoding="utf-8")
    return path


def test_google_content_is_refused(imported, tmp_path):
    path = changed_config(imported[0], tmp_path, lambda c: c["inputs"][2].update(reference="https://tile.googleapis.com/v1/3dtiles"))
    with pytest.raises(GeoImportError, match="Google"):
        importer.run(path, imported[0] / "data", tmp_path / "out")


def test_missing_retrieval_date_is_not_guessed(imported, tmp_path):
    path = changed_config(imported[0], tmp_path, lambda c: c["inputs"][0].update(retrieved_on=None))
    with pytest.raises(GeoImportError, match="retrieved_on"):
        importer.run(path, imported[0] / "data", tmp_path / "out")


def read(path):
    report = Report()
    return list(buildings.read_buildings(path, "EPSG:25833", "EPSG:7837", Projector("EPSG:25833"), report)), report


def test_cityjson_matches_citygml(tmp_path):
    fx.write_citygml(tmp_path / "a.zip")
    fx.write_cityjson(tmp_path / "b.json")
    for x, y in zip(read(tmp_path / "a.zip")[0], read(tmp_path / "b.json")[0]):
        first, second = scene.footprint(x), scene.footprint(y)
        assert sorted(map(tuple, first[0].round(2))) == sorted(map(tuple, second[0].round(2)))
        assert first[1:] == pytest.approx(second[1:], abs=0.002)


def test_external_entities_are_not_resolved(tmp_path):
    secret = tmp_path / "geheim.txt"
    secret.write_text("GEHEIM")
    path = tmp_path / "evil.gml"
    path.write_text(f'<?xml version="1.0"?><!DOCTYPE a [<!ENTITY x SYSTEM "{secret.as_uri()}">]>'
                    '<a xmlns:gml="http://www.opengis.net/gml"><Building><gml:name>&x;</gml:name></Building></a>')
    _, found = buildings.read_citygml(open(path, "rb"), "evil.gml")
    assert all("GEHEIM" not in str(b.name) for b in found)


def test_srs_names():
    assert parse_srs("urn:adv:crs:ETRS89_UTM33*DE_DHHN2016_NH") == ("EPSG:25833", "EPSG:7837")
    assert parse_srs("urn:ogc:def:crs,crs:EPSG::25832,crs:EPSG::7837") == ("EPSG:25832", "EPSG:7837")
    assert parse_srs("https://www.opengis.net/def/crs/EPSG/0/25833") == ("EPSG:25833", None)


def test_xyz_terrain_matches_geotiff(tmp_path):
    path = tmp_path / "dgm.xyz"
    east, north = np.meshgrid(fx.E0 + np.arange(50) + 0.5, fx.N0 + np.arange(50) + 0.5)
    np.savetxt(path, np.column_stack((east.ravel(), north.ravel(), fx.height(east, north).ravel())), fmt="%.3f")
    terrain = dgm.Terrain(list(dgm.read_tiles(path, "EPSG:25833", Report())), Projector("EPSG:25833"))
    assert terrain.sample(fx.E0 + 20.25, fx.N0 + 30.75) == pytest.approx(fx.height(fx.E0 + 20.25, fx.N0 + 30.75), abs=0.005)
    assert np.isnan(terrain.sample(fx.E0 + 500, fx.N0 + 10))


def test_geojson_shares_nodes(tmp_path):
    path = tmp_path / "g.geojson"
    line = lambda points: {"type": "Feature", "properties": {"railway": "tram"}, "geometry": {"type": "LineString", "coordinates": points}}
    path.write_text(json.dumps({"type": "FeatureCollection", "features": [line([[12.5, 52.4], [12.501, 52.4]]), line([[12.501, 52.4], [12.502, 52.4001]])]}))
    extract = next(osm.read_osm(path))
    assert len(extract.nodes) == 3 and extract.ways[1][0][-1] == extract.ways[2][0][0]


@pytest.mark.parametrize("p1,t1", [((40, 10), (1, 0)), ((30, 30), (0, 1)), ((0, 24), (-1, 0)), ((50, 0), (1, 0)), ((20, -5), (0.6, -0.8))])
def test_biarc_is_tangent_and_ends_on_target(p1, t1):
    alignment = tracks.merge_elements(tracks.biarc((0.0, 0.0), (1.0, 0.0), p1, t1))
    x, y, azimuth, _ = geo.sample((0.0, 0.0), 90.0, alignment, geo.alignment_length(alignment))
    assert math.hypot(x - p1[0], y - p1[1]) < 1e-3
    assert geo.angle_between(azimuth, math.degrees(math.atan2(*t1))) < 0.01


def test_turning_loop_with_tight_radius(imported, tmp_path):
    """Wendeschleife mit 22 m Radius: Weiche an beiden Schleifenenden, ein Segment kehrt um."""
    nodes = {1: (100.0, 500.0), 2: (200.0, 500.0), 3: (300.0, 500.0)}
    for k in range(1, 12):
        a = math.radians(-90 + 30 * k)
        nodes[10 + k] = (340 + 22 * math.cos(a), 522 + 22 * math.sin(a))
    ways = [[1, 2, 3], [3, *range(11, 22), 3]]
    elements = []
    for key, (x, y) in nodes.items():
        lon, lat = fx.TO_WGS.transform(fx.E0 + x, fx.N0 + y)
        tags = {"railway": "tram_stop", "name": f"Halt {key}"} if key in (2, 16) else {}
        elements.append({"type": "node", "id": key, "lon": lon, "lat": lat, "tags": tags})
    elements += [{"type": "way", "id": i, "nodes": w, "tags": {"railway": "tram"}} for i, w in enumerate(ways, 1)]
    (tmp_path / "osm.json").write_text(json.dumps({"elements": elements}))
    path = changed_config(imported[0], tmp_path, lambda c: c.update(inputs=[{**c["inputs"][0], "files": [str(tmp_path / "osm.json")]}]))
    importer.run(path, tmp_path, tmp_path / "out")
    data, found = contracts.load_source(tmp_path / "out")
    assert data is not None, [str(f) for f in found]
    bad = [e for e in errors(data) if e.split()[1] in ("T1", "T2", "T3", "T4")]
    assert bad == []


HALT = lambda name: {"railway": "tram_stop", "name": name}


def run_plan(imported, tmp_path, nodes, ways, **changes):
    """Importiert einen Gleisplan in Metern. nodes: Nummer -> (x, y[, Tags]), ways: (Nummern, Tags). Zwei Halte braucht jeder Plan."""
    elements = []
    for key, (x, y, *tags) in nodes.items():
        lon, lat = fx.TO_WGS.transform(fx.E0 + x, fx.N0 + y)
        elements.append({"type": "node", "id": key, "lon": lon, "lat": lat, "tags": tags[0] if tags else {}})
    elements += [{"type": "way", "id": i, "nodes": refs, "tags": {"railway": "tram", **tags}} for i, (refs, tags) in enumerate(ways, 1)]
    (tmp_path / "plan.json").write_text(json.dumps({"elements": elements}))
    path = changed_config(imported[0], tmp_path, lambda c: c.update(inputs=[{**c["inputs"][0], "files": [str(tmp_path / "plan.json")]}], **changes))
    report = importer.run(path, tmp_path, tmp_path / "out")
    data, found = contracts.load_source(tmp_path / "out")
    assert data is not None, [str(f) for f in found]
    return data, report


def _streets(tmp_path, nodes, ways):
    """Erfundenes Straßennetz als GeoJSON, wie overpass-turbo es ausgibt."""
    at = {key: [round(v, 7) for v in fx.TO_WGS.transform(fx.E0 + x, fx.N0 + y)] for key, (x, y, *_) in nodes.items()}
    features = [{"type": "Feature", "id": f"way/{i}", "properties": tags, "geometry": {"type": "LineString", "coordinates": [at[n] for n in refs]}} for i, (refs, tags) in enumerate(ways, 1)]
    features += [{"type": "Feature", "id": f"node/{key}", "properties": tags[0], "geometry": {"type": "Point", "coordinates": at[key]}} for key, (_, _, *tags) in nodes.items() if tags]
    (tmp_path / "strassen.geojson").write_text(json.dumps({"type": "FeatureCollection", "features": features}))


def test_road_network_from_osm(imported, tmp_path):
    """Hauptstraße über das Gleis mit Nebenstraße, Ampelknoten, Einbahnstraße, geteilter Fahrbahn und einem Weg, der die Karte verlässt."""
    rails = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (200, 500, {"railway": "tram_level_crossing"}), 3: (300, 500), 102: (330, 500, HALT("B")), 4: (400, 500)}
    main, side = {"highway": "secondary", "maxspeed": "50"}, {"highway": "residential"}
    _streets(tmp_path, {1: (200, 400), 2: (200, 450), 3: (200, 540), 4: (200, 640, {"highway": "traffic_signals"}), 5: (200, 720), 6: (300, 640), 7: (120, 640), 8: (120, 540),
                        9: (300, 540), 10: (310, 540), 11: (310, 640), 12: (305, 760), 13: (205, 580.02), 14: (200, 5000)},
             [([1, 2, 3], main), ([3, 4], main), ([4, 5], main), ([5, 14], main), ([7, 4, 6], main), ([8, 7], side), ([8, 3], {**side, "oneway": "yes"}), ([3, 9], side),
              ([9, 6], {**side, "oneway": "yes"}), ([11, 10], {**side, "oneway": "yes"}), ([9, 10], side), ([6, 11], main), ([11, 12], {**side, "maxspeed": "walk"}),
              ([1, 13], {"highway": "footway"}), ([1, 12], {**main, "tunnel": "yes"})])
    data, report = run_plan(imported, tmp_path, rails, [([1, 101, 2, 3, 102, 4], {})], roads={"note": "angenommen", "files": [str(tmp_path / "strassen.geojson")], "retrieved_on": "2026-01-01"})
    roads = {r["id"]: r for r in data["roads"]["roads"] if r["kind"] == "car"}
    assert not [e for e in errors(data) if e.split()[1].startswith("R")]
    find = lambda a, b: next(r for r in roads.values() if {tuple(round(v / 25) for v in r["points"][k][:2]) for k in (0, -1)} == {tuple(round(v / 25) for v in p) for p in (a, b)})
    origin = data["package"]["spatial"]["origin"]
    shift = (fx.E0 - origin["easting_m"], fx.N0 - origin["northing_m"])
    place = lambda x, y: (x + shift[0], y + shift[1])
    south = find(place(200, 400), place(200, 540))         # über den Zwischenknoten 2 zusammengefasst
    assert south["both_ways"] and south["speed_kmh"] == 50 and [c["crossing_id"] for c in south["crossings"]] == ["cx-o2"]
    assert abs(sum(south["crossings"][0][k] for k in ("from_m", "to_m")) / 2 - (100 if south["points"][0][1] < south["points"][-1][1] else 40)) < 1.0
    assert {l["control"] for l in south["links"]} == {"free"}
    oneway = find(place(120, 540), place(200, 540))
    assert not oneway["both_ways"] and {l["leaves_at"] for l in oneway["links"]} == {"end"} and {l["control"] for l in oneway["links"]} == {"yield"}
    lights = {l["control"] for r in roads.values() for l in r.get("links", []) if r in (find(place(200, 540), place(200, 640)),) and l["junction"] not in {x["junction"] for x in south["links"]}}
    assert lights == {"signals"}
    # Die Knoten 6/11 und 9/10 liegen zehn Meter auseinander und werden je einer.
    assert all(sum(math.dist(a[:2], b[:2]) for a, b in zip(r["points"], r["points"][1:])) > 12 for r in roads.values())
    assert max(p[1] for r in roads.values() for p in r["points"]) <= data["package"]["spatial"]["extent"]["max_n"]
    assert any(r["speed_kmh"] == 7 for r in roads.values())
    assert report.stats["Straßen aus OSM"] == len(roads)


def test_missing_street_file_keeps_assumed_pieces(imported, tmp_path):
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (200, 500, {"railway": "tram_level_crossing"}), 3: (300, 500), 102: (330, 500, HALT("B")), 4: (400, 500)}
    data, report = run_plan(imported, tmp_path, nodes, [([1, 101, 2, 3, 102, 4], {})], roads={"note": "angenommen", "files": ["osm/fehlt.geojson"]})
    assert [r["claim"] for r in data["roads"]["roads"]] == ["assumed"]
    assert any("Straßennetz fehlt" in n for n in report.notes)


def test_neighbouring_crossings(imported, tmp_path):
    """Zwei zweigleisige Strecken kreuzen sich: vier Kreuzungen, die direkt aneinander grenzen."""
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (150, 500), 3: (153, 500), 102: (190, 500, HALT("B")), 4: (200, 500), 5: (100, 503), 6: (150, 503), 7: (153, 503), 8: (200, 503),
             9: (150, 450), 10: (153, 450), 11: (150, 550), 12: (153, 550)}
    data, _ = run_plan(imported, tmp_path, nodes, [([1, 101, 2, 3, 102, 4], {}), ([5, 6, 7, 8], {}), ([9, 2, 6, 11], {}), ([10, 3, 7, 12], {})], infer_directions=False)
    crossings = [c for c in data["track"]["crossings"] if c["kind"] == "tram"]
    assert len(crossings) == 4 and all(len(c["tracks"]) == 2 for c in crossings)
    assert [e for e in errors(data) if e.split()[1].startswith("T") and e.split()[1] != "T5"] == []


def test_directions_follow_right_hand_traffic(imported, tmp_path):
    """Gegengleis links heißt: in Wegrichtung befahren. Eine belegte Richtung geht vor, Gleisverbindungen bleiben offen."""
    nodes = {1: (100, 500), 101: (150, 500, HALT("A")), 2: (300, 500), 102: (380, 500, HALT("B")), 3: (400, 500), 4: (320, 503.2), 5: (100, 503.2), 6: (400, 503.2)}
    data, _ = run_plan(imported, tmp_path, nodes, [([1, 101, 2, 102, 3], {}), ([5, 4, 6], {}), ([2, 4], {"service": "crossover"})])
    placed = {s["id"]: s for s in data["track"]["segments"]}
    where = {n["id"]: n["position"] for n in data["track"]["nodes"]}
    east = lambda s: where[s["to_node"]][0] > where[s["from_node"]][0]
    south = [s for s in placed.values() if where[s["from_node"]][1] < 501.5 and where[s["to_node"]][1] < 501.5]
    north = [s for s in placed.values() if where[s["from_node"]][1] > 501.5 and where[s["to_node"]][1] > 501.5]
    assert south and all(s["direction"] == "forward" and east(s) for s in south)       # Südgleis: Gegengleis liegt links, also nach Osten
    assert north and all(s["direction"] == "forward" and not east(s) for s in north)
    assert [s["direction"] for s in placed.values() if s not in south + north] == ["both"]
    metas = {m["id"]: m for m in data["provenance"]["metas"]}
    assert {metas[s["meta"]]["evidence"] for s in south + north} == {"derived"}


def test_parallel_tracks_in_one_direction(imported, tmp_path):
    """Zwei Gleise zwischen denselben zwei Weichen: Kommt die Strecke davor nur in einer Richtung an, fahren beide dorthin."""
    nodes = {1: (100, 500), 101: (120, 500, HALT("A")), 2: (200, 500), 3: (260, 500), 102: (280, 500, HALT("B")), 4: (330, 500), 5: (420, 500),
             6: (100, 503.2), 7: (200, 503.2), 9: (275, 503.2), 10: (315, 503.2), 11: (260, 500)}
    ways = [([1, 101, 2], {}), ([2, 3], {}), ([3, 102, 4], {}), ([3, 9, 10, 4], {}), ([4, 5], {}), ([7, 6], {})]
    data, _ = run_plan(imported, tmp_path, nodes, ways)
    where = {n["id"]: n["position"][0] for n in data["track"]["nodes"]}
    east = [s for s in data["track"]["segments"] if max(where[s["from_node"]], where[s["to_node"]]) > 201]
    assert len(east) >= 4 and all((s["direction"] == "forward") == (where[s["to_node"]] > where[s["from_node"]]) and s["direction"] != "both" for s in east)


LIGHT = lambda group, states, **more: {"railway": "signal", f"railway:signal:{group}": f"DE-BOStrab:{group[0].replace('m', 'f').replace('s', 'w')}",
                                       f"railway:signal:{group}:form": "light", f"railway:signal:{group}:states": ";".join("DE-BOStrab:" + s for s in states.split(";")), "railway:signal:direction": "forward", **more}


def test_signals_from_osm(imported, tmp_path):
    """Fahr- und Weichensignal, Streckentrenner und ein Signal ohne erkennbare Aufgabe, dazu eine Ampel ohne Signal am Gegengleis."""
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (150, 500, LIGHT("main", "f0;f1;f4")), 3: (160, 500, {"railway": "tram_crossing", "crossing": "traffic_signals"}),
             4: (170, 500, {"railway": "tram_level_crossing"}), 5: (180, 500, {"railway": "tram_crossing", "crossing:signals": "yes"}), 6: (195, 500, {"railway": "tram_crossing"}),
             7: (220, 500, LIGHT("switch", "w12;w13;w0")), 8: (260, 500), 9: (300, 500), 102: (330, 500, HALT("B")), 10: (350, 500, LIGHT("main", "f0;f1")), 11: (400, 500),
             12: (290, 495), 13: (330, 480), 14: (240, 500, {"railway": "signal", "railway:signal:electricity": "DE-BOStrab:st7", "railway:signal:electricity:form": "sign"}),
             15: (265, 500, {"railway": "signal", "railway:signal:tram": "st7"}),
             20: (400, 503.2), 21: (180, 503.2, {"railway": "tram_crossing", "crossing": "traffic_signals"}), 22: (100, 503.2), 30: (380, 500, {"railway": "signal", "railway:signal:main": "DE-ESO:ks"})}
    data, report = run_plan(imported, tmp_path, nodes, [([1, 101, 2, 3, 4, 5, 6, 7, 14, 15, 8, 9, 102, 10, 30, 11], {}), ([8, 12, 13], {}), ([20, 21, 22], {})],
                            roads={"note": "angenommen"})
    signals = {s["id"]: s for s in data["signals"]["placements"]}
    control = {c["id"]: c for c in data["signals"]["controllers"]}
    assert set(signals) == {"sl-o2", "sl-o7-w", "sl-o14", "sl-o10", "sl-o15"}
    assert signals["sl-o15"]["heads"][0]["aspects"] == ["St 7"]
    assert {s["position_claim"] for s in signals.values()} == {"unconfirmed"}
    assert signals["sl-o2"]["heads"] == [{"id": "fahrt", "aspects": ["F 0", "F 1", "F 4"], "initial": "F 0"}]
    junction = control[signals["sl-o2"]["controller_id"]]
    # Bis zum letzten Übergang mit Ampel, samt Gegengleis an derselben Straße. Der ungeregelte dahinter gehört nicht dazu.
    assert {junction["target_id"], *junction["crossing_ids"]} == {"cx-o3", "cx-o4", "cx-o5", "cx-o21"}
    assert junction["program_claim"] == "generic" and junction["kind"] == "road_intersection"
    switch = control[signals["sl-o7-w"]["controller_id"]]
    assert (switch["kind"], switch["target_id"], signals["sl-o7-w"]["heads"][0]["aspects"]) == ("switch", "sw-o8", ["W 12", "W 13"])
    assert [b["side"] for b in data["track"]["switches"][0]["branches"]] == ["left", "right"]
    assert signals["sl-o14"]["heads"][0]["aspects"] == ["St 7"] and signals["sl-o14"]["controller_id"] is None
    assert signals["sl-o10"]["controller_id"] is None and signals["sl-o10"]["heads"][0]["initial"] == "dunkel"
    notes = " ".join(report.notes)
    assert "Begriff w0" in notes and "Fahrsignal 10: kein Übergang" in notes and "Signal 30: kein Straßenbahnsignal" in notes
    places = {n["id"]: n["position"][0] for n in data["track"]["nodes"]}
    segment = {s["id"]: s for s in data["track"]["segments"]}
    for s in signals.values():      # alle gelten nach Osten
        run = segment[s["segment_id"]]
        assert (places[run["to_node"]] > places[run["from_node"]]) == (s["applies_to"] == "forward")
    assert not [e for e in errors(data) if e.split()[1].startswith("S")]
    assert [e for e in errors(data, "stable") if e.split()[1] == "S3"], "unbestätigte Signale kommen in keine stabile Version"


def test_boards_from_osm(imported, tmp_path):
    """Tempotafel, Weichenkontakt und eine zweite Tafel dahinter: Seite, Wert und Tempo kommen aus OSM."""
    slow = lambda kmh, **more: {"railway": "signal", "railway:signal:speed_limit": "DE-BOStrab:g2a", "railway:signal:speed_limit:speed": str(kmh), "railway:signal:direction": "forward", **more}
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (150, 500, slow(20, **{"railway:signal:position": "left"})), 3: (190, 500, slow(15)),
             4: (240, 500, {"railway": "signal", "railway:signal:switch": "DE-BOStrab:st2", "railway:signal:position": "overhead"}), 5: (250, 500, slow("signals")),
             102: (330, 500, HALT("B")), 6: (400, 500), 7: (100, 503.2), 8: (400, 503.2)}
    data, report = run_plan(imported, tmp_path, nodes, [([1, 101, 2, 3, 4, 5, 102, 6], {}), ([8, 7], {})])
    signals = {s["id"]: s for s in data["signals"]["placements"]}
    assert {k: (s["heads"][0]["aspects"], s["value_kmh"], s["side"]) for k, s in signals.items()} == {
        "sl-o2": (["G 2 a"], 20, "above"), "sl-o3": (["G 2 a"], 15, "right"), "sl-o4": (["St 2"], None, "above")}, "links steht das Gegengleis im Weg"
    assert "Signal 5: G 2 a ohne lesbare Geschwindigkeit" in " ".join(report.notes)
    slowed = [p for s in data["track"]["segments"] for p in s["speed"] if p["meta"] == "mt-tempo-tafel" or p["meta"].endswith("tempo-tafel")]
    length = {limit: sum(p["to_m"] - p["from_m"] for p in slowed if p["limit_kmh"] == limit) for limit in (20, 15)}
    assert length[20] == pytest.approx(40, abs=1) and length[15] == pytest.approx(100, abs=1)
    assert not errors(data)


def test_masts_from_osm(imported, tmp_path):
    """Ausleger über beide Gleise, Querseil mit Partner, Mast im Lichtraum und ein Mast ohne Gleis in der Nähe."""
    pole = lambda **more: {"power": "catenary_mast", **more}
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 102: (330, 500, HALT("B")), 2: (400, 500), 3: (100, 503.2), 4: (400, 503.2),
             10: (150, 497, pole(structure="tubular", height="8.5", highway="street_lamp", ref="7", **{"catenary_mast:supporting": "cantilever"})),
             11: (200, 497, pole(material="concrete", **{"catenary_mast:supporting": "span_wire"})), 12: (200, 506.2, pole()),
             13: (250, 499.2, pole()), 14: (300, 470, pole())}
    data, report = run_plan(imported, tmp_path, nodes, [([1, 101, 102, 2], {}), ([4, 3], {})])
    masts = {m["id"]: m for m in data["track"]["masts"]}
    assert set(masts) == {"ms-o10", "ms-o11", "ms-o12", "ms-o13"}
    a, b, c, d = (masts[k] for k in sorted(masts))
    assert (a["shape"], a["support"], a["lamp"], a["number"], a["height_m"]["value"], len(a["tracks"])) == ("tube", "bracket", "away", "7", 8.5, 2)
    assert (b["partner_id"], c["partner_id"], b["support"], c["support"], b["shape"]) == ("ms-o12", "ms-o11", "cross_span", "cross_span", "spun_concrete")
    assert len(b["tracks"]) == len(c["tracks"]) == 2 and b["height_m"]["value"] == 7.6
    assert {m["position_claim"] for m in masts.values()} == {"unconfirmed"}
    assert d["position"][1] - a["position"][1] == pytest.approx(1.35, abs=0.1), "aus dem Lichtraum gerückt, 1,65 m neben das Gleis"
    assert "Mast 14: weiter als 8 m" in " ".join(report.notes)
    assert not errors(data)
    assert [e for e in errors(data, "stable") if "ms-o10" in e], "unbestätigte Masten kommen in keine stabile Version"


def test_signal_direction_follows_the_way(imported, tmp_path):
    """Der Weg ist gegen die Fahrtrichtung gezeichnet, das Signal gilt laut OSM entgegen der Wegrichtung."""
    main = {**LIGHT("main", "f0;f1"), "railway:signal:direction": "backward"}
    nodes = {1: (100, 500), 101: (110, 500, HALT("A")), 2: (150, 500, main), 3: (160, 500, {"railway": "tram_level_crossing"}), 102: (330, 500, HALT("B")), 4: (400, 500), 5: (100, 503.2), 6: (400, 503.2)}
    data, report = run_plan(imported, tmp_path, nodes, [([4, 102, 3, 2, 101, 1], {"oneway": "-1"}), ([6, 5], {})])
    signal = data["signals"]["placements"][0]
    where = {n["id"]: n["position"][0] for n in data["track"]["nodes"]}
    segment = next(s for s in data["track"]["segments"] if s["id"] == signal["segment_id"])
    assert (where[segment["to_node"]] > where[segment["from_node"]]) == (signal["applies_to"] == "forward")
    assert data["signals"]["controllers"][0]["target_id"] == "cx-o3"
    assert not [w for w in report.warnings if "gegen die angenommene Fahrtrichtung" in w]


def test_geojson_keeps_node_numbers(tmp_path):
    """Export aus overpass-turbo.eu: Wege treffen sich über gleiche Koordinaten, eingetragene Knoten behalten ihre Nummer."""
    line = lambda i, *points: {"type": "Feature", "id": f"way/{i}", "properties": {"railway": "tram"}, "geometry": {"type": "LineString", "coordinates": points}}
    stop = {"type": "Feature", "id": "node/2261350036", "properties": {"railway": "tram_stop", "name": "A"}, "geometry": {"type": "Point", "coordinates": [13.02, 52.4]}}
    path = tmp_path / "export.geojson"
    path.write_text(json.dumps({"type": "FeatureCollection", "features": [line(1, [13.01, 52.4], [13.02, 52.4]), line(2, [13.02, 52.4], [13.03, 52.4]), stop]}))
    extract = next(osm.read_osm(path))
    (first, _), (second, _) = extract.ways[1], extract.ways[2]
    assert first[-1] == second[0] == 2261350036 and extract.nodes[2261350036][2]["name"] == "A"
    assert len(extract.nodes) == 3


def test_smoothing_keeps_points_and_radius(imported, tmp_path):
    """Verwackelter Bogen mit 30 m Radius: Nach der Glättung hält er den Mindestradius und bleibt an den Punkten."""
    rng = np.random.default_rng(3)
    nodes = {}
    for k in range(41):
        s = k * 5.0
        x, y = (s, 0.0) if s < 60 else (60 + 30 * math.sin((s - 60) / 30), 30 - 30 * math.cos((s - 60) / 30)) if s < 60 + 30 * math.pi / 2 else (90, 30 + s - 60 - 30 * math.pi / 2)
        dx, dy = rng.normal(0, 0.15, 2)
        nodes[k + 1] = (100 + x + dx, 400 + y + dy, *([HALT("A")] if k == 4 else [HALT("B")] if k == 36 else []))
    raw, _ = run_plan(imported, tmp_path, nodes, [(list(nodes), {})])
    data, report = run_plan(imported, tmp_path, nodes, [(list(nodes), {})], smooth_track={"min_radius_m": 20, "tolerance_m": 0.5})
    tightest = lambda d: min(e["radius_m"] for s in d["track"]["segments"] for e in s["alignment"] if e["kind"] == "arc")
    assert tightest(raw) < 15 < 19 < tightest(data)
    assert report.stats["Glättung: größte Verschiebung eines OSM-Punkts m"] <= 0.5
    segment = data["track"]["segments"][0]
    start = next(n["position"] for n in data["track"]["nodes"] if n["id"] == segment["from_node"])
    line = np.array([geo.sample(tuple(start[:2]), segment["start_azimuth_deg"], segment["alignment"], float(a))[:2] for a in np.arange(0, geo.alignment_length(segment["alignment"]), 0.25)])
    origin = data["package"]["spatial"]["origin"]
    points = np.array([(x + fx.E0 - origin["easting_m"], y + fx.N0 - origin["northing_m"]) for x, y, *_ in nodes.values()])
    assert np.min(np.hypot(*(points[:, None] - line[None]).transpose(2, 0, 1)), axis=1).max() < 0.65


def test_platform_side_and_named_route(imported, tmp_path):
    """Bahnsteig aus zwei Stücken rechts am Gleis, Fahrweg über benannte Halte, Tempo im engen Bogen."""
    nodes = {1: (100, 500), 2: (200, 500, {"railway": "tram_stop", "name": "Alt"}), 3: (300, 500), 4: (322, 509), 5: (331, 531), 6: (331, 600, {"railway": "tram_stop", "name": "Neu"}), 7: (331, 700),
             20: (165, 498.2), 21: (185, 498.2), 22: (185.5, 498.2), 23: (203, 498.2)}
    steig = {"railway": "platform", "name": "Alt", "public_transport": "platform"}
    data, report = run_plan(imported, tmp_path, nodes, [([1, 2, 3, 4, 5, 6, 7], {"oneway": "yes"}), ([20, 21], steig), ([22, 23], steig)],
                            routes=[{"id": "test", "label": "Test", "via": ["Alt", "Neu"]}])
    names = {s["id"]: s["name"] for s in data["track"]["stops"]}
    alt = next(p for p in data["track"]["platforms"] if names[p["stop_id"]] == "Alt")
    assert alt["side"] == "right" and alt["usable_length_m"]["value"] == pytest.approx(38, abs=1.5)
    assert alt["stop_point"]["at_m"] == pytest.approx(alt["spans"][-1]["to_m"] - operation.FRONT_BEFORE_END_M, abs=0.6)
    pattern = data["timetable"]["patterns"][0]
    assert pattern["id"] == "pt-test" and [names[next(p["stop_id"] for p in data["track"]["platforms"] if p["id"] == i)] for i in pattern["platform_ids"]] == ["Alt", "Neu"]
    speeds = [s["limit_kmh"] for seg in data["track"]["segments"] for s in seg["speed"]]
    assert min(speeds) <= 15 and max(speeds) == 30 and all(s["basis"] == "assumed" for seg in data["track"]["segments"] for s in seg["speed"])


def test_aerial_images_join_at_chunk_borders(tmp_path):
    from PIL import Image
    for key, color in (((500000, 5800000), (200, 0, 0)), ((500250, 5800000), (0, 200, 0)), ((500000, 5800250), (0, 0, 200))):
        Image.new("RGB", (250, 250), color).save(tmp_path / f"{key[0]}_{key[1]}.png")
    photos = ortho.Ortho([(p, "src") for p in sorted(tmp_path.glob("*.png"))])
    picture = np.asarray(photos.picture((2000, 23200), pixels=290))
    assert tuple(picture[145, 145]) == (200, 0, 0)
    assert tuple(picture[145, 285]) == (0, 200, 0)      # rechts die Nachbarkachel im Osten
    assert tuple(picture[4, 145]) == (0, 0, 200)        # oben die im Norden
    assert photos.picture((2001, 23201)) is None
    with pytest.raises(GeoImportError):
        (tmp_path / "bild.png").write_bytes(b"")
        ortho.Ortho([(tmp_path / "bild.png", "src")])


def test_vehicles_come_from_the_library(imported, tmp_path):
    path = changed_config(imported[0], tmp_path, lambda c: c.update(vehicles=["skoda-48t"]))
    importer.run(path, imported[0] / "data", tmp_path / "out")
    data, _ = contracts.load_source(tmp_path / "out")
    assert data["vehicles"]["vh-skoda-48t"]["reconstruction"]["level"] == 5
    assert [e for e in errors(data) if e.split()[1][0] in "VC"] == []
    with pytest.raises(GeoImportError):
        importer.run(changed_config(imported[0], tmp_path, lambda c: c.update(vehicles=["gibt-es-nicht"])), imported[0] / "data", tmp_path / "out2")


def test_hall_is_measured_from_building_and_tracks(imported, tmp_path):
    spec, inputs = fx.write_hall(tmp_path)
    config = {**importer.load_config(imported[0] / "config.json"), "depot": spec, "inputs": inputs}
    package_id = load(imported[0], "package.json")["package_id"]
    hall, proof = depot.build(config, tmp_path, package_id, contracts.VERSION, Report())
    assert (hall["length_m"]["value"], hall["width_m"]["value"], hall["exit_azimuth_deg"], hall["skew_m"]) == (60.0, 15.0, 90.0, 0.0)
    assert hall["roof"]["profile"] == [[0.0, 7.0], [7.5, 8.5], [15.0, 7.0]]
    # links ist Norden, die Ausfahrt liegt im Osten. Gleis 3 läuft gleich zur Wand, Gleis 4 liegt nicht in der Halle
    assert [t["number"] for t in hall["tracks"]] == ["1", "2", "3"]
    assert [t["line"][0][0] for t in hall["tracks"]] == pytest.approx([4.0, 7.6, 11.4], abs=0.02)
    assert hall["tracks"][1]["line"][-1][1] == pytest.approx(58.0, abs=0.1) and hall["stand"]["track"] == 1
    assert len(hall["yard"]["lines"]) == 4 and len(hall["skylights"]) == 4
    used = {hall[k]["meta"] for k in ("length_m", "clear_m", "stand", "roof", "yard")} | {hall["look_meta"]} | {t["meta"] for t in hall["tracks"]}
    assert used <= {m["id"] for m in proof["metas"]} and next(m for m in proof["metas"] if m["id"] == hall["stand"]["meta"])["evidence"] == "assumed"
    source = tmp_path / "source"
    shutil.copytree(imported[0] / "source", source)
    importer._depot(source, hall, proof)
    data, found = contracts.load_source(source)
    assert data is not None, [str(f) for f in found]
    assert [e for e in errors(data) if e.split()[1][0] in "HX"] == []
    with pytest.raises(GeoImportError, match="TEST9"):
        depot.build({**config, "depot": {**spec, "objects": ["TEST9"]}}, tmp_path, package_id, contracts.VERSION, Report())


@pytest.mark.parametrize("city", ["brandenburg-havel", "cottbus", "erfurt", "frankfurt-oder", "potsdam"])
def test_halls_of_the_cities_are_current(city):
    """Die Halle im Paket ist das, was die Konfiguration aus den Daten ergibt."""
    source = ROOT / "packages-src" / f"{city}-current"
    if not (source / "depot.json").is_file():
        pytest.skip("Paketquelle ist hier nicht importiert")
    config = importer.load_config(ROOT / "configs" / "import" / f"{city}-current.json")
    hall, proof = depot.build(config, ROOT / "data" / city, f"{city}-current", importer.FORMAT, Report())
    assert hall == json.loads((source / "depot.json").read_text(encoding="utf-8"))
    assert proof == json.loads((source / "provenance" / "betriebshof.json").read_text(encoding="utf-8"))


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_godot_builds_imported_package(imported, tmp_path):
    keys = package.keygen(tmp_path / "keys")
    folder = package.build(imported[0] / "source", tmp_path / "out", os.environ["GODOT"], keys / "private.pem")
    assert (folder / "manifest.sig").is_file()
    assert list(folder.glob("assets.android.cl-*.pck"))


def test_command_line(tmp_path):
    config = fx.write_all(tmp_path)
    tool = [sys.executable, str(ROOT / "tools" / "tv_import.py")]
    done = subprocess.run([*tool, "run", str(config), "--data", str(tmp_path / "data"), "--out", str(tmp_path / "s")], capture_output=True, text=True)
    assert done.returncode == 0, done.stdout + done.stderr
    assert "0 Fehler" in done.stdout
    tiles = subprocess.run([*tool, "tiles", str(config)], capture_output=True, text=True, check=True).stdout.split()
    assert "33499-5800" in tiles and "33500-5800" in tiles
    assert 'way["railway"="tram"]' in subprocess.run([*tool, "overpass", str(config)], capture_output=True, text=True, check=True).stdout


def test_street_below_a_bridge_stays_on_the_ground():
    """Das Deck gilt für den Brückenweg und nicht für die Straße, die darunter kreuzt."""
    class Land:
        sample = staticmethod(lambda x, y: np.full(np.shape(x), 32.0))
        deck = staticmethod(lambda x, y: np.where(np.abs(x) < 20, 38.0, np.nan))
    origin = {"easting_m": 0.0, "northing_m": 0.0, "height_m": 30.0}
    decks = [((-20.0, 0.0), (20.0, 0.0))]
    assert roads._heights([(-30.0, 0.0), (-10.0, 0.0), (10.0, 0.0), (30.0, 0.0)], decks, Land, origin) == [2.0, 8.0, 8.0, 2.0]
    assert roads._heights([(0.0, -15.0), (0.0, 0.0), (0.0, 15.0)], decks, Land, origin) == [2.0, 2.0, 2.0]


def test_closed_streets_and_uncovered_crossings():
    assert roads._closed({"access": "yes", "motor_vehicle": "no"}) and not roads._closed({"access": "no", "motor_vehicle": "destination"})
    net = [{"points": [[0, 0, 0], [100, 0, 0]], "crossings": [{"crossing_id": "cx-a"}]}]
    piece = lambda name, y, kind="car": {"kind": kind, "points": [[50, y, 0], [80, y, 0]], "crossings": [{"crossing_id": name}]}
    left = roads.uncovered([piece("cx-a", 50), piece("cx-b", 4), piece("cx-c", 50), piece("cx-d", 50, "foot")], net)
    assert [s["crossings"][0]["crossing_id"] for s in left] == ["cx-c"]


def test_track_reaches_the_map_edge(imported, tmp_path):
    """Ohne den Schalter endet das Gleis am letzten Punkt vor dem Rand, mit ihm am Rand."""
    config = json.loads((imported[0] / "config.json").read_text(encoding="utf-8"))
    lon, lat = fx.TO_WGS.transform(fx.E0 + 20, fx.N0 + 500)
    config["bbox"][0] = lon                       # zwischen den Punkten bei 0 m und 60 m, der Halt liegt bei 60 m
    west = {}
    for reach in (False, True):
        config["track_to_edge"] = reach
        path = tmp_path / f"{reach}.json"
        path.write_text(json.dumps(config), encoding="utf-8")
        importer.run(path, imported[0] / "data", tmp_path / str(reach))
        data, _ = contracts.load_source(tmp_path / str(reach))
        assert errors(data) == []
        nodes = json.loads((tmp_path / str(reach) / "track.json").read_text(encoding="utf-8"))["nodes"]
        west[reach] = min(nodes, key=lambda n: n["position"][0])
    assert west[True]["kind"] == west[False]["kind"] == "boundary"
    assert west[False]["position"][0] - west[True]["position"][0] == pytest.approx(40.0, abs=0.5)


def test_lights_and_bare_boards_as_osm_writes_them():
    """Schreibweisen aus Erfurt: Ampel als level_crossing=traffic_signals oder crossing:light am Gleisübergang."""
    from tramverse.geoimport.signals import has_lights
    assert has_lights({"railway": "tram_level_crossing", "level_crossing": "traffic_signals"})
    assert has_lights({"railway": "tram_level_crossing", "crossing:light": "yes"})
    assert not has_lights({"railway": "tram_crossing", "crossing": "uncontrolled"})


def test_bed_stays_below_every_rail_head():
    import numpy as np
    from tramverse.geoimport import scene

    out = scene.defaultdict(scene.Model)
    quad = [(0.0, -1.0, 0.4), (2.0, -1.0, 0.4), (2.0, 1.0, 0.4), (0.0, 1.0, 0.4)]     # höheres Nachbargleis
    heads = np.array([(1.0, 0.0, 0.0)])
    scene.add_beds(out, {((0, 0), (1, 2, 3)): [quad]}, heads, np.zeros(2))
    heights = [v[1] for v in out[0, 0]["belag"].positions]
    assert max(heights) <= scene.RAIL_LIFT_M - scene.BED_UNDER_RAIL_M + 1e-9


def test_platform_stops_before_a_second_track():
    import numpy as np
    from tramverse.geoimport import scene

    a, b = (np.array((0.0, 0.0)), np.array((0.0, 1.0)), 0.0), (np.array((2.0, 0.0)), np.array((0.0, 1.0)), 0.0)
    assert scene.platform_reach(a, b, 1.0, 3.25, np.array([(1.0, 0.5, 0.0)])) == 3.25          # eigene Schiene
    assert abs(scene.platform_reach(a, b, 1.0, 3.25, np.array([(1.0, 2.5, 0.0)])) - 2.3) < 1e-9
    assert scene.platform_reach(a, b, 1.0, 3.25, np.array([(1.0, 2.5, 5.0)])) == 3.25          # Gleis auf einer Brücke


def _crossing_platform_track():
    """Tramgleis ostwärts, das Nachbargleis schneidet die angenommene Platte."""
    nodes = [{"id": "a", "position": [0.0, 0.0, 0.0]},
             {"id": "b", "position": [80.0, 0.0, 0.0]},
             {"id": "c", "position": [10.0, -6.0, 0.0]},
             {"id": "d", "position": [22.0, 6.0, 0.0]}]
    seg = lambda sid, l, a, b, az: {"id": sid, "from_node": a, "to_node": b, "start_azimuth_deg": az,
                                    "alignment": [{"kind": "line", "length_m": l}], "gradient": []}
    return {"nodes": nodes, "segments": [seg("main", 80.0, "a", "b", 90.0),
                                          seg("cross", math.sqrt(288.0), "c", "d", 45.0)],
            "gauge_mm": {"value": 1000},
            "platforms": [{"id": "pf-test", "side": "right", "travel": "forward",
                           "usable_length_m": {"value": None}, "height_mm": {"value": None},
                           "spans": [{"segment_id": "main", "from_m": 5.0, "to_m": 35.0}],
                           "stop_point": {"segment_id": "main", "at_m": 35.0}}]}


def test_assumed_platform_fitted_before_rendering_no_missing_sections():
    track = _crossing_platform_track()
    origin = {"easting_m": 0.0, "northing_m": 0.0}
    p = track["platforms"][0]
    at = scene._axis(track, origin)
    heads = scene.rail_heads(track, origin, 1.0)
    assert scene.platform_min_reach(at, p["spans"], -1, 3.25, heads) < 1.55
    report = Report()
    scene.fit_assumed_platforms(track, origin, {}, report)
    span = p["spans"][0]
    assert span["to_m"] - span["from_m"] == pytest.approx(30.0)
    assert span["from_m"] <= 35.0 <= span["to_m"]
    assert p["stop_point"] == {"segment_id": "main", "at_m": span["to_m"]}
    assert p["usable_length_m"]["value"] is None
    assert scene.platform_min_reach(at, p["spans"], -1, 3.25, heads) >= 2.75
    assert report.stats["Angenommene Bahnsteigspannen ohne Lücken neu eingepasst"] == 1
    # Derselbe Fit ist idempotent.
    before = json.dumps(track, sort_keys=True)
    scene.fit_assumed_platforms(track, origin, {}, Report())
    assert json.dumps(track, sort_keys=True) == before
    model = scene.build_platforms(track, origin, {}, gauge_m=1.0)
    # Jedes 2,5-m-Stück besitzt eine Kante (2 Dreiecke pro Stück).
    edge = [m["farbe"] for m in model.values()]
    assert sum(len(m.positions) for m in edge) >= 4 * (30.0 / scene.PLATFORM_SECTION_M)


def test_platform_with_measured_length_is_not_relocated():
    track = _crossing_platform_track()
    track["platforms"][0]["usable_length_m"]["value"] = 30.0
    before = json.dumps(track, sort_keys=True)
    report = Report()
    scene.fit_assumed_platforms(track, {"easting_m": 0.0, "northing_m": 0.0}, {"pf-test": 2.0}, report)
    assert json.dumps(track, sort_keys=True) == before
    assert any("Lage und nutzbare Länge" in warning for warning in report.warnings)


def test_dense_terrain_rail_heads_use_actual_gauge():
    track = _crossing_platform_track()
    track["segments"] = track["segments"][:1]
    heads = scene.rail_heads(track, {"easting_m": 0.0, "northing_m": 0.0}, 1.0, scene.RAIL_TERRAIN_STEP_M)
    assert np.max(np.diff(heads[::2, 0])) <= scene.RAIL_TERRAIN_STEP_M + 1e-8
    assert np.allclose(np.abs(heads[:, 1]), (1.0 + scene.RAIL_HEAD_M) / 2)
    # Kleiner Geländegrat am inneren Kopf: grobe Randpunkte (±0,75 m)
    # und Achse treffen ihn nicht; die dichten echten Köpfe senken ihn ab.
    points = np.array([[10.05, 0.48, 0.10], [10.35, 0.48, 0.10], [10.2, 0.60, 0.10]])
    low = scene.lower_below(points, [[0, 1, 2]], heads, scene.BELOW_RAIL_M[0])
    assert np.max(low[:, 2]) <= -scene.BELOW_RAIL_M[0] + 1e-8


def test_platform_span_override_keeps_stop_and_unknown_dimensions():
    track = _crossing_platform_track()
    p = track["platforms"][0]
    # The crossing cuts the original section; a collision-free span must be used.
    p["stop_point"]["at_m"] = 60.0
    p["spans"] = [{"segment_id": "main", "from_m": 40.0, "to_m": 60.0}]
    origin = {"easting_m": 0.0, "northing_m": 0.0}
    entry = {"platform_id": "pf-test", "segment_id": "main", "from_m": 31.0, "to_m": 77.0,
             "width_m": 3.0, "evidence": "assumed", "source": "Testluftbild", "candidate_berths_m": [45.0, 75.0]}
    widths = {}
    scene.apply_platform_span_overrides(track, origin, widths, [entry], Report())
    assert widths == {"pf-test": 3.0}
    assert p["stop_point"]["at_m"] == 60.0
    assert p["usable_length_m"]["value"] is None
    assert p["spans"] == [{"segment_id": "main", "from_m": 31.0, "to_m": 77.0}]
    scene.fit_assumed_platforms(track, origin, widths, Report())
    assert p["spans"][0]["to_m"] == 77.0
    assert p["height_mm"]["value"] is None
    with pytest.raises(GeoImportError):
        scene.apply_platform_span_overrides(track, origin, {}, [{**entry, "from_m": 5.0}], Report())


def test_visual_grass_spans_are_bounded_and_do_not_change_track():
    track = _crossing_platform_track()
    for s in track["segments"]:
        s.update(surface="unknown", track_body="separate", overhead=[])
    entries = [{"segment_id": "main", "from_m": 8.0, "to_m": 19.0, "source": "Testluftbild", "evidence": "assumed"},
               {"segment_id": "main", "from_m": 23.0, "to_m": 32.0, "source": "Testluftbild", "evidence": "assumed"}]
    original = json.dumps(track, sort_keys=True)
    spans = scene.visual_grass_spans(track, entries)
    assert scene.bed_sections(0.0, 40.0, "unknown", spans["main"]) == [
        (0.0, 8.0, "unknown"), (8.0, 19.0, "grass"), (19.0, 23.0, "unknown"),
        (23.0, 32.0, "grass"), (32.0, 40.0, "unknown")]
    assert json.dumps(track, sort_keys=True) == original
    for change in ({"segment_id": "nicht-da"}, {"from_m": -1}, {"to_m": 81}, {"evidence": "original"}, {"source": ""}):
        with pytest.raises(GeoImportError):
            scene.visual_grass_spans(track, [{**entries[0], **change}])
    with pytest.raises(GeoImportError):
        scene.visual_grass_spans(track, [entries[0], {**entries[1], "from_m": 18}])
    origin = {"easting_m": 0.0, "northing_m": 0.0}
    plain = scene.build_track(track, origin, 1.0, True)
    painted = scene.build_track(track, origin, 1.0, True, spans)
    assert set(plain) == set(painted)
    for key in plain:
        assert plain[key]["schiene"].positions == painted[key]["schiene"].positions
        assert plain[key]["farbe"].positions == painted[key]["farbe"].positions
    assert json.dumps(track, sort_keys=True) == original
