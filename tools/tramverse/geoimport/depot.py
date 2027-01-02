"""Halle des Betriebshofs (depot.json): Größe und Dach aus amtlichen Gebäudemodellen, Gleise aus OSM, Oberlichter aus dem Luftbild.

Was sich nicht messen lässt (Bauart, Binder, lichte Höhe), steht mit Foto und Abweichung in configs/import unter "depot".
Maße im Rahmen der Halle: x nach rechts mit Blick zur Ausfahrt, z von der Ausfahrt nach hinten.
"""
import math

import numpy as np

from . import osm
from .buildings import read_buildings
from .common import GeoImportError, expand
from .crs import Projector
from .provenance import LICENSES, PRESETS, Provenance

FILE = "depot.json"
PROOF = "betriebshof.json"
FACTS = {"id": "lic-fakten", "spdx": None, "name": "Einzelne technische Angaben, eigene Darstellung ohne Übernahme von Texten, Bildern oder Zeichnungen", "url": None,
         "attribution": "", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed"}
SHORTEST_TRACK_M = 20.0
# Weicht ein Gleis auf ganzer Länge weniger von der Hallenachse ab, liegt es gleichlaufend zu den Wänden.
STRAIGHT_M = 2.0


def _terms(key, retrieved_on):
    """Lizenz mit eigener Kennung je Abrufjahr: Die Nennung enthält das Jahr, dieselbe Kennung stünde sonst mit zwei Inhalten im Paket."""
    terms, year = LICENSES[key], retrieved_on[:4]
    if "{year}" not in terms["attribution"]:
        return terms
    return {**terms, "id": f"{terms['id']}-{year}", "attribution": terms["attribution"].replace("{year}", year)}


def _inputs(config, spec, kind):
    """Eigene Auszüge der Halle oder die Eingaben der Stadt."""
    if kind not in spec:
        return [e for e in config["inputs"] if e["type"] == kind]
    own = spec[kind]
    return [{**own, "license": _terms(PRESETS[own["preset"]]["license"], own["retrieved_on"])}]


def _building(config, spec, data_dir, projector, prov, report):
    """(Gebäudeteile, Quellen) der genannten Objekte."""
    wanted, found, sources = set(spec["objects"]), [], []
    for entry in _inputs(config, spec, "buildings"):
        for path in expand(entry["files"], data_dir):
            profile = {**PRESETS.get(entry.get("preset"), {}), **entry}
            parts = [b for b in read_buildings(path, profile.get("crs"), profile.get("vertical"), projector, report) if b.object_id in wanted]
            if parts:
                found += parts
                sources.append(prov.source(entry, path)[0])
    missing = wanted - {b.object_id for b in found}
    if missing:
        raise GeoImportError(f"Halle: Gebäude {', '.join(sorted(missing))} steht in keiner Datei")
    return found, sources


class Frame:
    """Rahmen der Halle. Die Achse folgt den langen Wänden, azimuth sagt nur, an welchem Ende die Ausfahrt liegt."""

    def __init__(self, parts, azimuth):
        points = np.vstack([ring[:, :2] for b in parts for kind, rings in b.surfaces if kind == "ground" for ring in rings[:1]])
        rough = np.array([math.sin(math.radians(azimuth)), math.cos(math.radians(azimuth))])
        axis = np.zeros(2)
        for b in parts:
            for kind, rings in b.surfaces:
                if kind != "ground":
                    continue
                for edge in np.roll(rings[0][:, :2], -1, axis=0) - rings[0][:, :2]:
                    along = edge @ rough
                    if abs(along) > 0.99 * np.linalg.norm(edge):      # höchstens 8° daneben
                        axis += edge * math.copysign(np.linalg.norm(edge), along)
        if not axis.any():
            raise GeoImportError("Halle: Keine Wand verläuft in Richtung der Ausfahrt")
        self.ahead = axis / np.linalg.norm(axis)
        self.right = np.array([self.ahead[1], -self.ahead[0]])
        across, along = points @ self.right, points @ self.ahead
        left, far = across.min(), across.max()
        self.width = float(far - left)
        near = lambda side: along[np.abs(across - side) < 1.0]
        self.origin = self.right * left + self.ahead * near(left).max()
        self.skew = float(near(left).max() - near(far).max())
        self.length = float(near(left).max() - near(left).min())
        self.azimuth = math.degrees(math.atan2(self.ahead[0], self.ahead[1])) % 360.0

    def place(self, points):
        """[x, z] je Punkt."""
        points = np.asarray(points, dtype=float)[:, :2] - self.origin
        return np.column_stack([points @ self.right, -(points @ self.ahead)])


def _profile(parts, frame):
    """Dachlinie quer zur Halle aus den Eckpunkten der Dachflächen."""
    floor = min(ring[:, 2].min() for b in parts for kind, rings in b.surfaces if kind == "ground" for ring in rings)
    corners = sorted((x, h) for b in parts for kind, rings in b.surfaces if kind == "roof" for ring in rings[:1]
                     for x, h in zip(frame.place(ring)[:, 0], ring[:, 2] - floor))
    groups = [[corners[0]]]
    for corner in corners[1:]:
        (groups[-1].append if corner[0] - groups[-1][-1][0] < 0.6 else lambda c: groups.append([c]))(corner)
    line = [tuple(np.mean(g, axis=0)) for g in groups]
    kept = [line[0]]
    for before, here, after in zip(line, line[1:], line[2:]):        # Punkte auf einer Geraden weglassen
        share = (here[0] - before[0]) / (after[0] - before[0])
        if abs(before[1] + (after[1] - before[1]) * share - here[1]) > 0.05:
            kept.append(here)
    return kept + [line[-1]]


def _inside(line, frame, left, right):
    """Teil des Linienzugs zwischen den Stirnwänden, von der Ausfahrt nach hinten. None, wenn das Gleis nicht in der Halle liegt."""
    deep = line[:, 1] - frame.skew * line[:, 0] / frame.width
    out = []
    for (a, b), (da, db) in zip(zip(line, line[1:]), zip(deep, deep[1:])):
        if max(da, db) <= 0.0 or min(da, db) >= frame.length:
            continue
        cut = lambda limit: float(np.clip((limit - da) / (db - da), 0.0, 1.0)) if abs(db - da) > 1e-9 else 0.0
        shares = sorted((cut(0.0), cut(frame.length))) if min(da, db) < 0.0 or max(da, db) > frame.length else (0.0, 1.0)
        for share in shares:
            point = a + (b - a) * share
            if not out or np.linalg.norm(point - out[-1]) > 0.01:
                out.append(point)
    if len(out) < 2 or sum(np.linalg.norm(b - a) for a, b in zip(out, out[1:])) < SHORTEST_TRACK_M:
        return None
    line = np.array(out if out[0][1] < out[-1][1] else out[::-1])
    return line if left < np.median(line[:, 0]) < right else None


def _tracks(config, spec, data_dir, projector, prov, frame, left, right):
    """Gleise in der Halle nach OSM, von links nach rechts."""
    found, sources = [], set()
    for entry in _inputs(config, spec, "osm"):
        for path in expand(entry["files"], data_dir):
            if path.suffix == ".geojson":
                continue
            for part in osm.read_osm(path):
                for nodes, tags in part.ways.values():
                    if tags.get("railway") != "tram" or len(nodes) < 2:
                        continue
                    xs, ys = projector.wgs84([part.nodes[n][0] for n in nodes], [part.nodes[n][1] for n in nodes])
                    line = _inside(frame.place(np.column_stack([xs, ys])), frame, left, right)
                    if line is not None:
                        if np.ptp(line[:, 0]) < STRAIGHT_M:       # gerades Gleis, nur ungenau gezeichnet
                            line = np.array([[line[[0, -1], 0].mean(), line[0, 1]], [line[[0, -1], 0].mean(), line[-1, 1]]])
                        found.append((tags.get("railway:track_ref") or tags.get("ref"), line))
                        sources.add(prov.source(entry, path)[0])
    return sorted(found, key=lambda t: np.median(t[1][:, 0])), sorted(sources)


def _yard(config, spec, data_dir, projector, prov, frame):
    """Gleise vor der Ausfahrt bis yard_m davor. Jeder Weg reicht so weit, wie er vor der Halle liegt."""
    lines, sources = [], set()
    for entry in _inputs(config, spec, "osm"):
        for path in expand(entry["files"], data_dir):
            if path.suffix == ".geojson":
                continue
            for part in osm.read_osm(path):
                for nodes, tags in part.ways.values():
                    if tags.get("railway") != "tram" or len(nodes) < 2:
                        continue
                    xs, ys = projector.wgs84([part.nodes[n][0] for n in nodes], [part.nodes[n][1] for n in nodes])
                    line = frame.place(np.column_stack([xs, ys]))
                    near = (line[:, 1] > -spec["yard_m"]) & (line[:, 1] < 0.0) & (np.abs(line[:, 0] - frame.width / 2.0) < spec["yard_m"])
                    for first, last in _runs(near):
                        # Ein Punkt davor und dahinter, damit das Gleis an Halle und Bildrand anschließt
                        piece = line[max(first - 1, 0):last + 2]
                        if len(piece) < 2 or piece[:, 1].max() > 5.0:      # Der Rest ist das Gleis in der Halle
                            continue
                        if piece[-1, 1] > piece[0, 1]:
                            piece = piece[::-1]
                        if piece[0, 1] > -3.0:
                            piece = np.vstack([[piece[0, 0], 0.0], piece])
                        lines.append(piece)
                        sources.add(prov.source(entry, path)[0])
    return lines, sorted(sources)


def _runs(flags):
    """(erste, letzte) Stelle jeder zusammenhängenden Folge von wahr."""
    edges = np.flatnonzero(np.diff(np.concatenate([[0], flags.astype(int), [0]])))
    return [(int(a), int(b) - 1) for a, b in zip(edges[::2], edges[1::2])]


def _list(value):
    return value if isinstance(value, list) else [value]


def build(config, data_dir, package_id, version, report):
    """(depot.json, Nachweise) oder (None, None), wenn die Konfiguration keine Halle nennt."""
    spec = config.get("depot")
    if not spec:
        return None, None
    prov = Provenance(package_id, version, report)
    projector = Projector(config["crs"]["horizontal"])
    parts, houses = _building(config, spec, data_dir, projector, prov, report)
    frame = Frame(parts, spec["exit_azimuth_deg"])
    left, right = spec.get("nave_m", [0.0, frame.width])
    photos = []
    for shot in spec["photos"]:
        prov.licenses[FACTS["id"]] = FACTS
        prov.sources[shot["id"]] = {"id": shot["id"], "kind": shot.get("kind", "photo"), "title": shot["title"], "publisher": shot["publisher"], "reference": shot["reference"],
                                    "license_id": FACTS["id"], "source_date": shot.get("source_date"), "retrieved_on": shot["retrieved_on"], "crs": None}
        photos.append(shot["id"])
    sky, profile = spec["ortho"], PRESETS[spec["ortho"]["preset"]]
    terms = _terms(profile["license"], sky["retrieved_on"])
    prov.licenses[terms["id"]] = terms
    prov.sources["src-halle-luftbild"] = {"id": "src-halle-luftbild", "kind": profile["kind"], "title": profile["title"], "publisher": profile["publisher"], "reference": profile["reference"],
                                          "license_id": terms["id"], "source_date": None, "retrieved_on": sky["retrieved_on"], "crs": {"horizontal": config["crs"]["horizontal"], "vertical": None}}
    size = prov.meta("halle-masse", houses, "derived", 2, "Umriss und Dachhöhen aus dem amtlichen Gebäudemodell in den Rahmen der Halle gedreht." + spec.get("size_note", ""))
    frames = prov.meta("halle-tragwerk", photos + spec.get("frame_sources", []), spec.get("frame_evidence", "derived"), 4, spec["frame_note"])
    light = prov.meta("halle-oberlichter", ["src-halle-luftbild"], "derived", 3, "Im Luftbild mit 20 cm Auflösung gemessen." + spec.get("skylight_note", ""))
    look = prov.meta("halle-aussehen", photos, "derived", 3, spec["look_note"])
    stand = prov.meta("halle-platz", [], "assumed", 5, "Gleis und Platz des eigenen Wagens sind frei gewählt." + spec.get("stand_note", ""))
    tracks, maps = _tracks(config, spec, data_dir, projector, prov, frame, left, right)
    rails = prov.meta("halle-gleise", maps, "single_source", 4, "Lage und Nummern der Gleise nach OSM, gleichlaufend zu den Wänden gelegt. Die Karte weicht davon bis zu 1 m ab." + spec.get("track_note", ""))
    lines = [{"number": number, "line": line - [left, 0.0], "meta": rails} for number, line in tracks]
    if "tracks" in spec:            # Lage in OSM unbrauchbar, zum Beispiel unter dem Dach nur geraten
        guess = prov.meta("halle-gleislage", maps + photos, "assumed", 4, spec["tracks_note"])
        lines = [{"number": t["number"], "line": np.array(t["line"]), "meta": guess} for t in spec["tracks"]]
    numbers = [t["number"] for t in lines]
    own = spec["stand"]["track"]
    roof = [[x - left, h] for x, h in _profile(parts, frame)]
    if "nave_m" in spec:            # nur ein Schiff
        heights = lambda x: float(np.interp(x, [p[0] for p in roof], [p[1] for p in roof]))
        roof = [[0.0, heights(0.0)]] + [p for p in roof if 0.5 < p[0] < right - left - 0.5] + [[right - left, heights(right - left)]]
    roof[0][0], roof[-1][0] = 0.0, right - left
    rounded = lambda points: [[round(float(a), 2), round(float(b), 2)] for a, b in points]
    first, every, count = spec["frames"]
    out = {"format": "tramverse.depot", "format_version": version, "package_id": package_id, "name": spec["name"], "use": spec["use"], "style": spec["style"],
           "exit_azimuth_deg": round(frame.azimuth, 1), "length_m": {"value": round(frame.length, 2), "meta": size}, "width_m": {"value": round(right - left, 2), "meta": size},
           "skew_m": round(frame.skew * (right - left) / frame.width, 2) if abs(frame.skew) > 0.3 else 0.0, "roof": {"profile": rounded(roof), "meta": size},
           "frames": {"z_m": [round(first + every * i, 2) for i in range(count)], "meta": frames},
           "clear_m": {"value": spec["clear_m"], "meta": frames}, "wire_m": {"value": spec["wire_m"], "meta": frames},
           "tracks": [{**t, "line": rounded(t["line"])} for t in lines],
           "stand": {"track": numbers.index(own) if isinstance(own, str) else own, "nose_m": spec["stand"]["nose_m"], "meta": stand},
           "skylights": [{"kind": s["kind"], "x_m": x, "z_m": z, "width_m": s["width_m"], "length_m": s["length_m"], "meta": light}
                         for s in spec["skylights"] for x in _list(s["x_m"]) for z in _list(s["z_m"])],
           "look_meta": look, "meta": size}
    if "yard_m" in spec:
        outside, maps = _yard(config, spec, data_dir, projector, prov, frame)
        for piece in outside:       # Das Gleis in der Halle liegt auf der Wandachse, das davor schließt genau daran an
            nearest = min(lines, key=lambda t: abs(t["line"][0][0] + left - piece[0, 0]))["line"][0][0] + left
            if piece[0, 1] == 0.0 and abs(nearest - piece[0, 0]) < 0.6:
                piece[:2, 0] = nearest
        out["yard"] = {"lines": [rounded(line - [left, 0.0]) for line in outside],
                       "meta": prov.meta("halle-vorfeld", maps, "single_source", 4, "Gleise vor der Ausfahrt nach OSM.")}
    report.stats["Halle des Betriebshofs"] = f"{spec['name']}, {out['length_m']['value']} × {out['width_m']['value']} m, {len(lines)} Gleise"
    return out, prov.document()
