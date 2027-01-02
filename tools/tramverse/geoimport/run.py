"""Ablauf eines Imports: Konfiguration lesen, Daten einlesen, Paketquelle schreiben, Prüfunterlagen ablegen."""
import heapq
from collections import defaultdict
import glob
import json
import math
import pathlib
import shutil

import numpy as np
from PIL import Image, ImageDraw

from .. import contracts
from . import bridges as bridges_mod, buildings as buildings_mod, corridor, depot as depot_mod, grades, masts as masts_mod, operation, osm, roads as roads_mod, scene, signals as signals_mod, timetable as timetable_mod
from .common import GeoImportError, Report, expand
from .crs import Projector
from .dgm import Bridge, Terrain, read_tiles
from .ortho import NEAR_TRACK_M, Ortho
from .provenance import PRESETS, Provenance
from .tracks import TrackBuilder, test_route

FORMAT = contracts.VERSION
MARKER = ".geoimport"      # nur Ordner mit dieser Datei werden überschrieben


def load_config(path):
    config = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
    missing = [k for k in ("package", "city", "epoch", "crs", "origin", "bbox", "inputs") if k not in config]
    if missing:
        raise GeoImportError(f"In der Konfiguration fehlt: {', '.join(missing)}")
    w, s, e, n = config["bbox"]
    if not (w < e and s < n and -180 <= w <= 180 and -90 <= s <= 90):
        raise GeoImportError("bbox erwartet [West, Süd, Ost, Nord] in Grad")
    kinds = [i["type"] for i in config["inputs"]]
    if "osm" not in kinds:
        raise GeoImportError("Ohne OSM-Eingabe gibt es keine Gleise")
    if set(kinds) - {"osm", "dgm", "buildings", "ortho"}:
        raise GeoImportError("inputs.type ist osm, dgm, buildings oder ortho")
    return config


def _read_roads(config, data_dir, prov, report):
    """(Auszug, Quellen) aus roads.files, None ohne Datei. Die Datei ist freiwillig: Ohne sie bleiben die angenommenen Stücke."""
    spec = config.get("roads") or {}
    files = [f for f in spec.get("files", []) if glob.glob(str(pathlib.Path(data_dir) / f))]
    if not files:
        if spec.get("files"):
            report.note(f"Straßennetz fehlt ({', '.join(spec['files'])}), Verkehr fährt nur auf angenommenen Stücken an Querungen")
        return None
    extract, sources = osm.Extract(), []
    for path in expand(files, data_dir):
        parts = list(osm.read_osm(path))
        captured = max((part.timestamp[:10] for part in parts if part.timestamp), default=None)
        extra = path.name in {pathlib.Path(name).name for name in spec.get("traffic_extra_files", [])}
        source_id, _ = prov.source({"preset": "osm", "retrieved_on": spec.get("traffic_extra_retrieved_on", spec.get("retrieved_on")) if extra else spec.get("retrieved_on"), "source_date": captured}, path)
        sources.append(source_id)
        for part in parts:
            extract.merge(part, source_id)
    return extract, sources


def _mark_crossings(extract, streets, report):
    """Punkte, die Gleis und Straße in OSM gemeinsam haben, sind Übergänge, auch wenn der Export die Kennzeichnung nicht enthält."""
    shared = {n for nodes, tags in streets.ways.values() if tags.get("highway", "").removesuffix("_link") in roads_mod.RANK for n in nodes}
    count = 0
    for nodes, tags in extract.ways.values():
        if tags.get("railway") != "tram":
            continue
        for before, n, after in zip([None, *nodes], nodes, [*nodes[1:], None]):
            if n in shared and before not in shared and after not in shared and not extract.nodes[n][2].get("railway"):
                extract.add_node(n, *extract.nodes[n][:2], {"railway": "level_crossing"})
                count += 1
    if count:
        report.stats["Übergänge aus gemeinsamen Punkten von Gleis und Straße"] = count


def _roads(streets, projector, origin, terrain, area, track, prov, report, keep=None, detailed=False):
    """Straßennetz aus dem Auszug."""
    if not streets:
        return []
    extract, sources = streets
    meta = prov.meta("strassen", sources, *prov.grade(sources), "Straßenachsen, Einbahnstraßen, Tempo und Ampelstandorte aus OSM. Vorfahrt nach Straßenart, Ampelplan "
                     "und Verkehrsmenge sind angenommen. Fahrbahnbreiten aus width, sonst modelliert aus lanes/Straßenklasse. Kurze Knotenabschnitte werden für die Verkehrssimulation vereinfacht.")
    local = (area[0] - origin["easting_m"], area[1] - origin["northing_m"], area[2] - origin["easting_m"], area[3] - origin["northing_m"])
    return roads_mod.network(extract, projector, origin, terrain, local, track, meta, report, keep, detailed=detailed)


def _dump(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def _prepare(out):
    out = pathlib.Path(out)
    if out.exists() and any(out.iterdir()) and not (out / MARKER).is_file():
        raise GeoImportError(f"{out} ist nicht leer und stammt nicht vom Import; nichts wird gelöscht")
    for name in ("geometry", "provenance", "vehicles", "cabs", "review", "publish"):
        shutil.rmtree(out / name, ignore_errors=True)
    for name in ("provenance", "vehicles", "cabs", "review"):
        (out / name).mkdir(parents=True, exist_ok=True)
    (out / MARKER).write_text("Erzeugt von tools/tv_import.py. Änderungen gehen beim nächsten Import verloren.\n", encoding="utf-8")
    return out


def _grass(track, lengths, first, last):
    """Rasen auf dem eigenen Bahnkörper zwischen zwei Haltestellen, je Richtung auf dem kürzesten Weg. Gibt die neuen Segmente zurück."""
    ids = {s["name"]: s["id"] for s in track["stops"]}
    segments = {s["id"]: s for s in track["segments"]}
    near = defaultdict(list)
    for s in track["segments"]:
        near[s["from_node"]].append(s)
        near[s["to_node"]].append(s)
    at = {name: [p["stop_point"]["segment_id"] for p in track["platforms"] if p["stop_id"] == ids[name]] for name in (first, last)}
    found = set()
    for start, goals in [(s, set(at[last])) for s in at[first]] + [(s, set(at[first])) for s in at[last]]:
        queue, seen = [(0.0, start, [start])], set()
        while queue:
            far, sid, path = heapq.heappop(queue)
            if sid in goals:
                found.update(path)
                break
            if sid in seen:
                continue
            seen.add(sid)
            for node in (segments[sid]["from_node"], segments[sid]["to_node"]):
                for s in near[node]:
                    heapq.heappush(queue, (far + lengths[s["id"]], s["id"], path + [s["id"]]))
    green = [segments[s] for s in found if segments[s]["track_body"] == "separate" and segments[s]["surface"] == "unknown"]
    for s in green:
        s["surface"] = "grass"
    return len(green)


def run(config_path, data_dir, out_dir):
    config = load_config(config_path)
    report = Report()
    package_id = f"{config['city']['slug']}-{config['epoch']['slug']}"
    origin = config["origin"]
    projector = Projector(config["crs"]["horizontal"])
    prov = Provenance(package_id, FORMAT, report)
    prov.crs = config["crs"]["horizontal"]

    west, south, east, north = config["bbox"]
    xs, ys = projector.wgs84([west, east, east, west], [south, south, north, north])
    area = (float(min(xs)), float(min(ys)), float(max(xs)), float(max(ys)))

    extract, tiles, dgm_sources, building_inputs, photos = osm.Extract(), [], [], [], []
    for entry in config["inputs"]:
        for path in expand(entry["files"], data_dir):
            source_id, profile = prov.source(entry, path)
            if entry["type"] == "osm":
                for part in osm.read_osm(path):
                    extract.merge(part, source_id)
                    extract.timestamp = extract.timestamp or part.timestamp or profile.get("source_date")
            elif entry["type"] == "dgm":
                tiles += list(read_tiles(path, profile.get("crs"), report))
                dgm_sources.append(source_id)
            elif entry["type"] == "ortho":
                photos.append((path, source_id))
            else:
                building_inputs.append((path, source_id, profile))
    streets = _read_roads(config, data_dir, prov, report)
    traffic_streets = streets
    extra = (config.get("roads") or {}).get("traffic_extra_files", [])
    if extra:
        traffic_streets = _read_roads({"roads": {**config["roads"], "files": [*extra, *config["roads"]["files"]]}}, data_dir, prov, report)
    if streets and config.get("crossings_from_roads"):
        _mark_crossings(extract, streets[0], report)
    terrain = Terrain(tiles, projector) if tiles else None
    if terrain:
        terrain.source_ids = dgm_sources
        terrain.bridges = [Bridge(b["name"], b["corners"], terrain, b.get("levels_m")) for b in config.get("bridges", [])]
        named = len(terrain.bridges)
        if config.get("bridges_from_osm"):
            terrain.bridges += bridges_mod.from_osm([extract] + ([streets[0]] if streets else []), projector, terrain, report)
        for bridge in terrain.bridges[:named]:
            report.stats[f"Brücke {bridge.name}, Höhe an den Widerlagern m"] = " und ".join(f"{h:.1f}" for h in bridge.levels)

    paved = []
    for spot in config.get("paved_areas", []):
        x, y = projector.wgs84([spot["lon"]], [spot["lat"]])
        paved.append((float(x[0]), float(y[0]), spot["radius_m"], spot["surface"]))
    builder = TrackBuilder(extract, projector, config["bbox"], terrain, prov, origin,
                           {"dgm_sources": dgm_sources, "default_speed_kmh": config.get("default_speed_kmh", 30), "speed_zones": config.get("speed_zones", []),
                            "street_speed": roads_mod.shared_speed(streets[0], projector) if streets else None, "opposite_stops": config.get("opposite_stops", []), "gauge_mm": config.get("gauge_mm"),
                            "in_road": roads_mod.in_road(streets[0], projector) if streets and config.get("street_track_surface") else None,
                            "street_track_surface": config.get("street_track_surface"), "paved_areas": paved,
                            "platform_m": config.get("platform_length_m"), "platforms": config.get("platforms", {}),
                            "infer_directions": config.get("infer_directions", True), "track_to_edge": config.get("track_to_edge", False), "smooth": config.get("smooth_track")}, report)
    track = builder.build()
    for pair in config.get("grass_between", []):
        report.count("Segmente mit Rasengleis, Lage angenommen", _grass(track, builder.length, *pair["stops"]))
    grass_entries = config.get("visual_grass_spans", [])
    grass_spans = scene.visual_grass_spans(track, grass_entries)
    if grass_entries:
        report.count("Rasengleis-Teilabschnitte nach Luftbild (Grenzen angenommen)", len(grass_entries))
        report.note("Gemischte Beläge bleiben im Gleisgraphen unbekannt; nur die Bettung der bezeugten Meterabschnitte wird grün dargestellt. Gleisachse, Fahrplan und Tempolimits bleiben unverändert.")
    if terrain:
        below = []
        for place in config.get("underpasses", []):
            w, s, e, n = place["bbox"]
            xs, ys = projector.wgs84([w, e, e, w], [s, s, n, n])
            below.append((min(xs), min(ys), max(xs), max(ys)))
            report.note(f"Unterführung {place['name']}: Gleishöhe gerade verbunden, das Bauwerk darüber fehlt")
        grades.level(track, builder.structures, below, lambda s, m: builder.point(s, m)[:2], report)
    # Vor Fahrplan und Darstellung gemeinsam korrigieren, nicht nur die
    # Platte in der Darstellung auslassen: Haltepunkt und Spanne bleiben konsistent.
    platform_overrides = config.get("platform_span_overrides", [])
    scene.apply_platform_span_overrides(track, origin, builder.platform_width, platform_overrides,
                                        report, prov, [source_id for _, source_id in photos])
    scene.fit_assumed_platforms(track, origin, builder.platform_width, report, prov)
    track["masts"] = masts_mod.build(builder, track, projector, prov, report)
    along = [builder.point(s, float(m))[:2] for s, length in builder.length.items() for m in np.linspace(0.0, length, max(2, int(length / 10) + 1))]
    keep = corridor.cells(along, config["corridor_m"]) if config.get("corridor_m") else None

    def found():
        for path, source_id, profile in building_inputs:
            for b in buildings_mod.read_buildings(path, profile.get("crs"), profile.get("vertical"), projector, report):
                yield b, source_id

    out = _prepare(out_dir)
    head = lambda name: {"format": f"tramverse.{name}", "format_version": FORMAT, "package_id": package_id}
    paths = operation.Paths(track, builder.length)
    seen = signals_mod.seen_crossings(builder, track, config.get("seen_signals", []), projector,
                                      prov.meta("uebergang-gesehen", [], "assumed", 5, "Ampelkreuzung nach einem Bild, in OSM kein Übergang. Ausdehnung angenommen."))
    network = _roads(traffic_streets, projector, origin, terrain, area, track, prov, report, keep, detailed=(config.get("roads") or {}).get("detailed", False)) if config.get("roads") else []
    visuals = []
    if traffic_streets and (config.get("roads") or {}).get("detailed") and network:
        visual_area = tuple(value - origin[name] for value,name in zip(area,("easting_m","northing_m","easting_m","northing_m")))
        visuals = roads_mod.visual_network(traffic_streets[0], projector, origin, terrain, visual_area, network[0]["meta"], keep)
    city = scene.build(package_id, track, found(), terrain, origin, area, prov, out, report, FORMAT, Ortho(photos) if photos else None, builder.platform_width, keep, corridor.cells(along, NEAR_TRACK_M), config.get("platform_back", "slab"), grass_spans, visuals, config.get("station_railways", []))

    stubs = []
    if config.get("roads"):
        sources = {s for c in track["crossings"] for s in prov.metas.get(c["meta"], {}).get("source_ids", [])}
        meta = prov.meta("querungen", sources, "assumed", 5, config["roads"]["note"])
        stubs = roads_mod.build(track, [b["footprint"] for b in city["buildings"]], meta, config["roads"].get("reach_m", roads_mod.REACH_M))
        if config["roads"].get("detailed"):
            # Keine erfundenen Kfz-Straßen im detaillierten Netz: fehlende
            # Straßengeometrie bleibt eine Datenlücke, nicht eine angenommene Fahrspur.
            stubs = [s for s in stubs if s["kind"] == "foot"]
        if network:                # Nur alte Pakete dürfen angenommene Kfz-Querungsstücke nutzen.
            walks = [s for s in stubs if s["kind"] == "foot"] + ([] if config["roads"].get("detailed") else roads_mod.uncovered(stubs, network))
            for number, walk in enumerate(walks, len(network) + 1):
                walk["id"] = f"rd-{number:03d}"
            stubs = network + walks
        report.stats["Straßen- und Wegstücke an Querungen (angenommen)"] = len(stubs) - len(network)
    routes = []
    signals = signals_mod.build(builder, track, paths, config["epoch"]["rulebook_id"], stubs, prov, report, config.get("signal_profile"), seen)
    for wanted in config.get("routes", []):
        found_route = operation.named_route(track, paths, wanted["via"], report)
        if found_route:
            routes.append((f"pt-{wanted['id']}", f"Prüffahrweg {wanted['label']}", found_route[0], found_route[1]))
            report.stats[f"Fahrweg {wanted['label']} m"] = round(found_route[2])
    if not routes:
        longest = test_route(track, builder)
        if longest:
            last = next(p for p in track["platforms"] if p["id"] == longest[1][-1])
            routes.append(("pt-pruef", f"Prüffahrweg bis {next(s['name'] for s in track['stops'] if s['id'] == last['stop_id'])}", *longest))
    timetable = None
    if routes:
        meta = prov.meta("prueffahrweg", [], "assumed", 5, "Prüffahrweg aus dem Importwerkzeug. Keine Linie, kein Fahrplan.")
        year = config["epoch"]["reference_date"][:4]
        timetable = {**head("timetable"), "timezone": "Europe/Berlin",
                     "services": [{"id": "sv-pruef", "label": "Prüfbetrieb", "weekdays": [True] * 7, "valid_from": f"{year}-01-01",
                                   "valid_to": f"{year}-12-31", "added": [], "removed": [], "meta": meta}],
                     "lines": [{"id": "ln-import", "number": "IMPORT", "meta": meta}],
                     "patterns": [{"id": key, "line_id": "ln-import", "destination": label, "platform_ids": platforms, "route": legs, "meta": meta}
                                  for key, label, legs, platforms in routes],
                     "trips": [], "courses": []}
    else:
        report.warn("Kein befahrbarer Weg zwischen zwei Haltestellen: timetable.json fehlt, die Quelle ist unvollständig")
    if timetable and config.get("timetable"):
        found_table = timetable_mod.build(config, data_dir, track, paths, prov, report)
        if found_table:
            for key in ("services", "lines", "patterns", "trips", "courses"):
                timetable[key] = timetable[key] + found_table[key]

    lows = [c["height_min_m"] for c in city["chunks"]] + [n["position"][2] for n in track["nodes"]]
    highs = [c["height_max_m"] for c in city["chunks"]] + [n["position"][2] for n in track["nodes"]]
    corners = [tuple(map(int, c["id"].split("-")[1:])) for c in city["chunks"]]
    east_rel = [n["position"][0] for n in track["nodes"]] + [c[0] * 250 - origin["easting_m"] for c in corners] + [(c[0] + 1) * 250 - origin["easting_m"] for c in corners]
    north_rel = [n["position"][1] for n in track["nodes"]] + [c[1] * 250 - origin["northing_m"] for c in corners] + [(c[1] + 1) * 250 - origin["northing_m"] for c in corners]
    package = {**head("package-source"), "version": config["package"].get("version", "0.1.0"), "channel": "dev", "title": config["package"]["title"],
               "city": config["city"], "epoch": config["epoch"],
               "spatial": {"crs_horizontal": config["crs"]["horizontal"], "crs_vertical": config["crs"]["vertical"], "origin": origin,
                           "extent": {"min_e": math.floor(min(east_rel)), "min_n": math.floor(min(north_rel)), "min_h": math.floor(min(lows)),
                                      "max_e": math.ceil(max(east_rel)), "max_n": math.ceil(max(north_rel)), "max_h": math.ceil(max(highs))}},
               "compatibility": {"contract": FORMAT, "app_min": "0.2.1" if (config.get("roads") or {}).get("detailed") else "0.1.0", "app_max_exclusive": None, "godot": "4.8"}}

    _dump(out / "package.json", package)
    _dump(out / "track.json", {**head("track-graph"), **track})
    _dump(out / "signals.json", {**head("signals"), "rulebook_id": config["epoch"]["rulebook_id"], **signals})
    if timetable:
        _dump(out / "timetable.json", timetable)
    else:
        (out / "timetable.json").unlink(missing_ok=True)
    _dump(out / "city.json", city)
    if config.get("roads"):
        _dump(out / "roads.json", {**head("roads"), "roads": stubs})
    else:
        (out / "roads.json").unlink(missing_ok=True)
    document = prov.document()
    _dump(out / "provenance" / "import.json", document)
    _depot(out, *depot_mod.build(config, data_dir, package_id, FORMAT, report))
    _vehicles(out, config.get("vehicles", []), package_id)
    if platform_overrides:
        _dump(out / "review" / "platform-span-overrides.json", platform_overrides)
    if grass_entries:
        _dump(out / "review" / "grass-spans.json", grass_entries)
    _dump(out / "review" / "signals-candidates.json", builder.candidates)
    if signals["placements"]:
        report.warn(f"{len(signals['placements'])} Signale stehen nur nach OSM im Paket (unconfirmed). Die App kennzeichnet sie, eine stabile Version braucht Nachweise")
    _odbl(out, track, signals, document, package_id)
    _preview(out / "review" / "vorschau.png", track, city, origin)
    _report(out / "review" / "import-report.md", config, report, document)
    return report


def _depot(out, hall, proof):
    """Halle des Betriebshofs mit eigener Nachweisdatei."""
    for path, data in ((out / depot_mod.FILE, hall), (out / "provenance" / depot_mod.PROOF, proof)):
        if data:
            _dump(path, data)
        else:
            path.unlink(missing_ok=True)


def depot(config_path, data_dir, out_dir):
    """Nur die Halle in eine fertige Paketquelle schreiben. Das Ergebnis ist dasselbe wie nach einem ganzen Import."""
    config = load_config(config_path)
    report, out = Report(), pathlib.Path(out_dir)
    if not (out / MARKER).is_file():
        raise GeoImportError(f"{out} stammt nicht vom Import")
    package = json.loads((out / "package.json").read_text(encoding="utf-8"))
    _depot(out, *depot_mod.build(config, data_dir, package["package_id"], FORMAT, report))
    package["version"], package["compatibility"]["contract"] = config["package"]["version"], FORMAT
    _dump(out / "package.json", package)
    return report


def _vehicles(out, names, package_id):
    """Fahrzeuge aus vehicles-src/ übernehmen. Sie gehören zu keiner Stadt und stehen deshalb nur einmal im Projekt."""
    for name in names:
        folder = contracts.ROOT / "vehicles-src" / name
        if not (folder / "vehicle.json").is_file():
            raise GeoImportError(f"Fahrzeug {name} gibt es unter vehicles-src nicht")
        for kind, file in (("vehicles", "vehicle.json"), ("cabs", "cab.json")):
            data = json.loads((folder / file).read_text(encoding="utf-8"))
            _dump(out / kind / f"{data['id']}.json", data)
            if kind == "vehicles" and (folder / "model.glb").is_file():
                target = (out / "geometry" / data["visual"]["scene"]).with_suffix(".glb")
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(folder / "model.glb", target)
        _dump(out / "provenance" / f"fahrzeug-{name}.json", {**json.loads((folder / "provenance.json").read_text(encoding="utf-8")), "package_id": package_id})


def _odbl(out, track, signals, document, package_id):
    """Abgeleitete OSM-Daten gehören unter die ODbL und müssen weitergegeben werden können."""
    if not any(l["id"] == "lic-odbl-osm" for l in document["licenses"]):
        return
    folder = out / "publish" / "odbl"
    _dump(folder / "gleisgraph.json", {"package_id": package_id, **track})
    if signals["placements"] or signals["controllers"]:
        _dump(folder / "signale.json", {"package_id": package_id, **signals})
    (folder / "LIZENZ.txt").write_text(
        "Gleisgraph, Masten und Signale sind aus OpenStreetMap-Daten abgeleitet und stehen unter der Open Database License 1.0.\n"
        "© OpenStreetMap-Mitwirkende, https://www.openstreetmap.org/copyright\n"
        "https://opendatacommons.org/licenses/odbl/1-0/\n"
        "Höhen stammen zusätzlich aus den im Paket genannten Geländedaten:\n"
        + "".join(f"- {l['attribution']}\n" for l in document["licenses"] if l["id"] != "lic-odbl-osm" and l["attribution"]), encoding="utf-8")


def _preview(path, track, city, origin):
    """Lageplan zur Sichtprüfung: Gebäude grau, Gleise rot, Bahnsteigpunkte blau."""
    from .. import geometry as geo
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    lines = []
    for s in track["segments"]:
        length = geo.alignment_length(s["alignment"])
        lines.append([geo.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], float(a))[:2]
                      for a in np.linspace(0, length, max(2, int(length / 2)))])
    points = np.array([p for line in lines for p in line])
    low, high = points.min(axis=0) - 100, points.max(axis=0) + 100
    scale = 1600 / max(high - low)
    size = tuple(int(v) for v in np.ceil((high - low) * scale))
    image = Image.new("RGB", size, "white")
    draw = ImageDraw.Draw(image)
    px = lambda p: ((p[0] - low[0]) * scale, (high[1] - p[1]) * scale)
    for b in city["buildings"]:
        draw.polygon([px(p) for p in b["footprint"]], fill=(205, 205, 205), outline=(150, 150, 150))
    for line in lines:
        draw.line([px(p) for p in line], fill=(190, 30, 45), width=3)
    by_id = {s["id"]: s for s in track["segments"]}
    for platform in track["platforms"]:
        point = platform["stop_point"]
        s = by_id[point["segment_id"]]
        x, y = geo.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], point["at_m"])[:2]
        cx, cy = px((x, y))
        draw.ellipse((cx - 6, cy - 6, cx + 6, cy + 6), fill=(30, 80, 200))
    image.save(path)


def _report(path, config, report, document):
    lines = [f"# Importbericht {config['package']['title']}", "",
             "Rohimport. Nichts davon ist abgenommen (workflow raw); ein Paket im Kanal stable lässt sich daraus nicht bauen.", "", "## Zahlen", ""]
    lines += [f"- {k}: {v}" for k, v in report.stats.items()]
    lines += ["", "## Warnungen", ""] + ([f"- {w}" for w in report.warnings] or ["- keine"])
    lines += ["", "## Hinweise", ""] + ([f"- {n}" for n in report.notes] or ["- keine"])
    lines += ["", "## Quellen und Lizenzen", ""]
    lines += [f"- {s['id']}: {s['title']} ({s['publisher']}), abgerufen {s['retrieved_on']}, Lizenz {s['license_id']}, SHA-256 {s['file_sha256'][:16]}…"
              for s in document["sources"]]
    lines += ["", "## Namensnennung für die App", ""] + [f"- {l['attribution']}" for l in document["licenses"] if l["attribution"]]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
