"""Prüft die Verträge selbst: Schemas, Beispielpaket, jede Regel mit einem Gegenbeispiel, SQLite-Rundlauf.

  python -m pytest tests            (oder: python tests/test_contracts.py)
  GODOT=/pfad/zu/godot python -m pytest tests     baut zusätzlich das Paket und testet in der Engine
"""
import contextlib
import copy
import hashlib
import json
import os
import pathlib
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from jsonschema import Draft202012Validator

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "tests")]
from roundtrip import by_id, read_back  # noqa: E402
from tramverse import contracts, network_db, package, rules  # noqa: E402

SOURCE = ROOT / "packages-src" / "testfeld-synthetic"
DATA, PROBLEMS = contracts.load_source(SOURCE)


def find(items, key):
    return next(i for i in items if i["id"] == key)


def seg(d, key):
    return find(d["track"]["segments"], key)


def sig(d, key):
    return find(d["signals"]["placements"], key)


def meta(d, key="mt-testfeld"):
    return find(d["provenance"]["metas"], key)


def real_city(d):
    d["package"]["city"]["fictional"] = False


def add_meta(d, key, **changes):
    d["provenance"]["metas"].append({**meta(d), "id": key, **changes})
    return key


def era_1980(d):
    d["package"]["epoch"].update(valid_from="1979-01-01", valid_to="1981-12-31", reference_date="1980-06-01", rulebook_id="ddr-sostrab-1976")
    d["signals"]["rulebook_id"] = "ddr-sostrab-1976"
    for m in d["provenance"]["metas"]:
        m["valid_from"] = "1975"


def odbl_stop(d):
    d["provenance"]["licenses"].append({"id": "lic-odbl", "spdx": "ODbL-1.0", "name": "ODbL", "url": None, "attribution": "© OpenStreetMap", "share_alike": True, "redistribution": "allowed", "commercial_use": "allowed"})
    d["provenance"]["sources"].append({**d["provenance"]["sources"][0], "id": "src-osm", "license_id": "lic-odbl"})
    d["track"]["stops"][0]["meta"] = add_meta(d, "mt-osm", source_ids=["src-osm"])


def many_surfaces(d):
    for c in d["city"]["chunks"]:
        for a in c["assets"]:
            if a["kind"] == "terrain":
                a["surfaces"] = 200


def second_service(d):
    d["timetable"]["services"].append({**d["timetable"]["services"][0], "id": "sv-zwei"})
    d["timetable"]["trips"][1]["service_id"] = "sv-zwei"


def second_vehicle(d):
    d["vehicles"]["vh-zwei"] = {**copy.deepcopy(d["vehicles"][VEH]), "id": "vh-zwei"}


def work_car(d, **changes):
    second_vehicle(d)
    d["vehicles"]["vh-zwei"]["work"] = {"fleet_number": "9", "home": d["package"]["city"]["name"], "designation": "Schleifwagen", "tasks": ["rail_grinding"], "meta": "mt-testfeld", **changes}
    return d["vehicles"]["vh-zwei"]


def coupled(d):
    second_vehicle(d)
    d["vehicles"][VEH]["coupling"] = {"unit": VEH, "count": 1}
    d["vehicles"]["vh-zwei"]["coupling"] = {"unit": VEH, "count": 2}


def hall(d, change=lambda hall: None):
    """Abstellhalle mit drei Gleisen, 60 m lang und 15 m breit."""
    num = lambda value: {"value": value, "meta": "mt-testfeld"}
    d["depot"] = {"format": "tramverse.depot", "format_version": contracts.VERSION, "package_id": d["package"]["package_id"], "name": "Betriebshof Testfeld, Abstellhalle",
                  "use": "stabling", "style": "concrete_beams", "exit_azimuth_deg": 90.0, "length_m": num(60.0), "width_m": num(15.0), "skew_m": 0.0,
                  "roof": {"profile": [[0.0, 7.0], [7.5, 8.0], [15.0, 7.0]], "meta": "mt-testfeld"}, "frames": {"z_m": [6.0, 12.0, 18.0], "meta": "mt-testfeld"},
                  "clear_m": num(6.0), "wire_m": num(5.5),
                  "tracks": [{"number": str(i + 1), "line": [[x, -2.0], [x, 58.0]], "meta": "mt-testfeld"} for i, x in enumerate((3.0, 7.5, 12.0))],
                  "stand": {"track": 1, "nose_m": 10.0, "meta": "mt-testfeld"}, "skylights": [], "look_meta": "mt-testfeld", "meta": "mt-testfeld"}
    change(d["depot"])


def unclear_model(d):
    d["provenance"]["licenses"].append({**d["provenance"]["licenses"][0], "id": "lic-cad", "redistribution": "unclear"})
    d["vehicles"][VEH]["reconstruction"]["license_id"] = "lic-cad"


def speed_gap(d):
    part = seg(d, "sg-s-1")["speed"]
    part.append({**part[0], "from_m": 210})
    part[0]["to_m"] = 200


def hanging_body(d):
    v = d["vehicles"][VEH]
    for b in v["bogies"]:
        b["body_id"] = "a"
    for j in v["joints"]:
        j["kind"] = "pivot"


VEH, CAB = "vh-testbahn", "cb-testbahn-a"
E, W = "Fehler", "Warnung"
control = lambda d, key: find(d["cabs"][CAB]["controls"], key)
road = lambda d, key: find(d["roads"]["roads"], key)
steer = lambda d, key: find(d["signals"]["controllers"], key)
# Code, erwartete Stufe im Kanal dev, Teil der Meldung, Eingriff ins gültige Beispiel. Jede Meldestelle in rules.py kommt vor.
MUTATIONS = [
    ("X1", E, "required property", lambda d: seg(d, "sg-s-1").pop("surface")),
    ("X2", E, "gehört zu", lambda d: d["signals"].update(package_id="anderes-paket")),
    ("X3", E, "doppelt", lambda d: d["track"]["stops"].append(copy.deepcopy(d["track"]["stops"][0]))),
    ("X4", E, "nicht gibt", lambda d: d["track"]["platforms"][0].update(stop_id="hs-gibt-es-nicht")),
    ("E1", E, "Stadt und Epoche", lambda d: d["package"]["epoch"].update(slug="current")),
    ("E1", E, "außerhalb der Epoche", lambda d: d["package"]["epoch"].update(reference_date="2027-06-01")),
    ("E2", E, "bestand am Stichtag nicht", lambda d: meta(d).update(valid_to="2025")),
    ("E2", W, "nicht belegt", lambda d: meta(d).update(valid_from=None, valid_to=None, captured_on=None)),
    ("E3", E, "weicht von der Epoche ab", lambda d: d["signals"].update(rulebook_id="ddr-sostrab-1976")),
    ("E3", E, "kein eingetragenes", lambda d: (d["package"]["epoch"].update(rulebook_id="db-ril-301"), d["signals"].update(rulebook_id="db-ril-301"))),
    ("E3", E, "galt am Stichtag nicht", lambda d: (d["package"]["epoch"].update(rulebook_id="ddr-sostrab-1976"), d["signals"].update(rulebook_id="ddr-sostrab-1976"))),
    ("E4", W, "fehlt der Signalkatalog", era_1980),
    ("P1", E, "zwei Quellen", lambda d: (meta(d).update(evidence="confirmed"), d["provenance"]["sources"][0].update(kind="web"))),
    ("P2", W, "Weitergabe", lambda d: d["provenance"]["licenses"][0].update(redistribution="unclear")),
    ("P2", E, "Quellenvermerk", lambda d: d["provenance"]["licenses"][0].update(spdx="CC-BY-4.0")),
    ("P3", W, "Bearbeitungsstand", lambda d: meta(d).update(workflow="in_review")),
    ("P3", E, "ohne Abnahme", lambda d: meta(d).pop("reviewed_by")),
    ("P4", W, "Share-Alike", odbl_stop),
    ("P5", E, "gehören zusammen", lambda d: d["track"]["feeding_sections"][0]["nominal_voltage_v"].update(value=None)),
    ("T1", E, "Segmentenden", lambda d: find(d["track"]["nodes"], "nd-e-1").update(kind="end")),
    ("T1", E, "Weichenliste", lambda d: d["track"]["switches"].remove(find(d["track"]["switches"], "sw-o"))),
    ("T2", E, "neben dem Endknoten", lambda d: find(d["track"]["nodes"], "nd-e-1")["position"].__setitem__(0, 816.6)),
    ("T2", E, "Höhenfehler", lambda d: find(d["track"]["nodes"], "nd-e-1")["position"].__setitem__(2, 2.2)),
    ("T3", E, "zwischen", lambda d: seg(d, "sg-e-2").update(start_azimuth_deg=67)),
    ("T3", E, "zur sg-depot", lambda d: seg(d, "sg-depot").update(start_azimuth_deg=275)),
    ("T4", E, "Lücke oder Überlappung", lambda d: seg(d, "sg-e-1")["gradient"].pop(2)),
    ("T4", E, "Neigung endet", lambda d: seg(d, "sg-e-1")["gradient"].pop()),
    ("T4", E, "sg-s-1: liegt außerhalb", lambda d: seg(d, "sg-s-1")["overhead"][0].update(to_m=999)),
    ("T4", E, "Geschwindigkeit forward hat", speed_gap),
    ("T4", E, "deckt das Segment nicht ab", lambda d: seg(d, "sg-s-1")["speed"][0].update(to_m=300)),
    ("T4", E, "Klothoide", lambda d: seg(d, "sg-e-1")["alignment"][1].update(radius_start_m=80)),
    ("T4", E, "cx-quer: liegt außerhalb", lambda d: d["track"]["crossings"][0]["tracks"][0].update(to_m=99)),
    ("T5", E, "Gegenverkehr", lambda d: d["track"].update(single_track_sections=[]) or steer(d, "ct-ss").update(target_id=None)),
    ("T6", W, "nicht belegt", lambda d: d["track"]["single_track_sections"][0].update(protection="unknown")),
    ("T6", E, "an keiner Steuerung", lambda d: d["track"]["single_track_sections"][0]["entries"][0].update(signal_id="sl-str-o")),
    ("T6", W, "sichert unsichtbar", lambda d: d["track"]["single_track_sections"][0]["entries"][0].update(signal_id=None)),
    ("T7", E, "Spitze und Zweige", lambda d: d["track"]["switches"][0]["tip"].update(end="end")),
    ("T7", E, "derselben Seite", lambda d: d["track"]["switches"][0]["branches"][0].update(side="left")),
    ("T7", E, "höchstens 15", lambda d: d["track"]["switches"][0]["branches"][0].update(max_speed_kmh=30)),
    ("T8", E, "Spurweite fehlt", lambda d: d["track"].update(gauge_mm={"value": None, "meta": add_meta(d, "mt-offen", evidence="unknown")})),
    ("T8", E, "nutzbare Länge", lambda d: d["track"]["platforms"][0]["usable_length_m"].update(value=100)),
    ("T8", E, "pf-west: liegt außerhalb", lambda d: d["track"]["platforms"][0]["spans"][0].update(to_m=999)),
    ("T8", E, "Halteplatz", lambda d: d["track"]["platforms"][0]["stop_point"].update(at_m=60)),
    ("T9", W, "eng", lambda d: seg(d, "sg-loop-west")["alignment"][0].update(radius_m=10)),
    ("T9", W, "steil", lambda d: seg(d, "sg-e-1")["gradient"][2].update(end_permille=120)),
    ("T10", E, "ms-a: liegt außerhalb", lambda d: d["track"]["masts"][0]["tracks"][0].update(at_m=999)),
    ("T10", E, "ohne Gegenstück", lambda d: d["track"]["masts"][2].update(partner_id=None)),
    ("T10", E, "ohne Gegenstück", lambda d: d["track"]["masts"][1].update(support="bracket")),
    ("S3", E, "erfundenen Gelände", lambda d: d["track"]["masts"][0].update(position_claim="original")),
    ("S1", E, "steht nicht im Katalog", lambda d: sig(d, "sl-w-ein")["heads"][0].update(aspects=["F 0", "F 9"])),
    ("S1", E, "ohne festen Standort", lambda d: sig(d, "sl-sh7-ost")["heads"][0].update(aspects=["Sh 5"], initial="Sh 5")),
    ("S1", E, "nur neben Lichtsignalen", lambda d: sig(d, "sl-sh7-ost")["heads"][0]["aspects"].append("dunkel")),
    ("S1", E, "Grundstellung", lambda d: sig(d, "sl-w-ein")["heads"][0].update(initial="F 5")),
    ("S2", E, "ohne Standortnachweis", lambda d: (real_city(d), sig(d, "sl-w-ein").update(position_claim="original"))),
    ("S3", E, "erfundenen Gelände", lambda d: sig(d, "sl-w-ein").update(position_claim="original")),
    ("S3", E, "echten Stadt", real_city),
    ("S3", W, "nicht bestätigt", lambda d: sig(d, "sl-w-ein").update(position_claim="unconfirmed")),
    ("S4", E, "value_kmh", lambda d: sig(d, "sl-g2-west").update(value_kmh=None)),
    ("S5", E, "kein passendes", lambda d: sig(d, "sl-g2-west").update(at_m=90)),
    ("S6", E, "ohne Steuerung", lambda d: sig(d, "sl-w-ein").update(controller_id=None)),
    ("S6", E, "kennt dieses Signal nicht", lambda d: steer(d, "ct-sw-d").update(signal_ids=[])),
    ("S6", E, "gibt es bei switch nicht", lambda d: steer(d, "ct-sw-d").update(crossing_ids=["cx-quer"])),
    ("S6", E, "ist schon gesteuert", lambda d: steer(d, "ct-str").update(crossing_ids=["cx-nord"])),
    ("S6", E, "braucht ein Ziel", lambda d: steer(d, "ct-sw-d").update(target_id="cx-quer")),
    ("S6", E, "als belegt bezeichnet", lambda d: steer(d, "ct-str").update(program_claim="documented")),
    ("S6", E, "geht dort nicht", lambda d: steer(d, "ct-str")["program"]["phases"][0]["aspects"].update({"sl-str-o": "F 5"})),
    ("S8", E, "Halt und Fahrt", lambda d: sig(d, "sl-w-ein")["heads"][0].update(aspects=["F 0", "F 4"])),
    ("S8", E, "passt zur Lage right", lambda d: sig(d, "sl-sw-d")["heads"][0].update(aspects=["W 11", "W 2"])),
    ("S8", E, "Abfahrt frei", lambda d: sig(d, "sl-ab-west")["heads"][0].update(aspects=["dunkel", "A 1"])),
    ("S7", E, "sl-w-ein: liegt außerhalb", lambda d: sig(d, "sl-w-ein").update(at_m=999)),
    ("S7", E, "dt-w-req: liegt außerhalb", lambda d: find(d["signals"]["detectors"], "dt-w-req").update(at_m=999)),
    ("F2", E, "keine Verbindung", lambda d: d["timetable"]["patterns"][0]["route"].pop(1)),
    ("F2", E, "nicht zugelassen", lambda d: d["timetable"]["patterns"][0]["route"][0].update(travel="backward")),
    ("F2", E, "nicht in Betrieb", lambda d: seg(d, "sg-s-1").update(status="out_of_service")),
    ("F3", E, "Reihenfolge oder Richtung", lambda d: d["timetable"]["patterns"][0]["platform_ids"].reverse()),
    ("F4", E, "Anzahl der Zeiten", lambda d: d["timetable"]["trips"][0]["calls"].pop()),
    ("F4", E, "rückwärts", lambda d: d["timetable"]["trips"][0]["calls"][1].reverse()),
    ("F5", E, "mindestens", lambda d: d["timetable"]["trips"][0]["calls"].__setitem__(1, [18005, 18065])),
    ("F6", E, "anderen Betriebstagen", second_service),
    ("F6", E, "vor dem Ende", lambda d: d["timetable"]["courses"][0]["trip_ids"].reverse()),
    ("F6", E, "beginnt nicht dort", lambda d: d["timetable"]["courses"][0].update(trip_ids=["tr-1", "tr-3"])),
    ("F7", E, "ohne passende Unterlage", lambda d: d["timetable"]["courses"][0].update(claim="documented")),
    ("F8", E, "andere Spurweite", lambda d: d["vehicles"][VEH]["gauge_mm"].update(value=1435)),
    ("V1", E, "mass_share", lambda d: d["vehicles"][VEH]["bodies"][0].update(mass_share=0.5)),
    ("V2", E, "Gelenke", lambda d: d["vehicles"][VEH]["joints"].pop()),
    ("V2", E, "auf keinem Drehgestell", hanging_body),
    ("V2", E, "unbekanntem Wagenkasten", lambda d: d["vehicles"][VEH]["bogies"][1].update(body_id="z")),
    ("V2", E, "anderen Fahrzeug", second_vehicle),
    ("V3", E, "Kennlinie", lambda d: d["vehicles"][VEH]["traction"]["effort"]["points"].pop()),
    ("V3", E, "Feststellbremse", lambda d: d["vehicles"][VEH]["brakes"].pop()),
    ("V4", E, "nicht fahrbereit", lambda d: d["vehicles"][VEH].update(mass_empty_kg={"value": None, "meta": add_meta(d, "mt-offen", evidence="unknown")})),
    ("V5", E, "ohne Quelle", lambda d: d["vehicles"][VEH]["reconstruction"].update(level=4, meta=add_meta(d, "mt-ohne-quelle", source_ids=[]))),
    ("V5", W, "Weitergabe des Modells", unclear_model),
    ("V5", W, "Platzhalter", real_city),
    ("F8", E, "fährt keinen Fahrgastkurs", lambda d: (work_car(d), d["timetable"]["courses"][0]["vehicle_ids"].append("vh-zwei"))),
    ("F8", E, "ist ein Sonderwagen", lambda d: (d["vehicles"][VEH]["operation"].update(assignment="special"), d["timetable"]["courses"][0].update(vehicle_ids=[VEH]))),
    ("V7", E, "andere Spurweite", lambda d: work_car(d).update(gauge_mm={**d["vehicles"][VEH]["gauge_mm"], "value": 1435})),
    ("V7", W, "Gast aus Cottbus", lambda d: work_car(d, home="Cottbus")),
    ("V9", E, "die der Wagen nicht hat", lambda d: work_car(d, attachments=[{"id": "pflug", "kind": "snowplow", "fleet_number": "8", "end": "front", "tasks": ["snow_clearing"], "meta": "mt-testfeld"}])),
    ("V10", E, "passt nicht zu 2 gekuppelten", coupled),
    ("V10", E, "lässt sich nicht kuppeln", lambda d: (coupled(d), d["vehicles"][VEH].pop("coupling"))),
    ("V6", W, "Kraftschluss", lambda d: d["vehicles"][VEH]["traction"]["effort"]["points"][0].__setitem__(1, 200)),
    ("C1", E, "Glocke fehlt", lambda d: d["cabs"][CAB]["controls"].remove(control(d, "glocke"))),
    ("C1", E, "nicht im Katalog", lambda d: control(d, "blinker-l").update(function="gibt-es-nicht")),
    ("C1", E, "doppelt belegt", lambda d: control(d, "blinker-l").update(function="indicator-right")),
    ("C2", E, "muss steigen", lambda d: control(d, "glocke").update(mapping=[[0, -1], [1, 1]])),
    ("C2", E, "Raststufe", lambda d: control(d, "fahrhebel").update(mapping=[[-0.5, -1], [0.5, 1]])),
    ("C3", E, "Taste W", lambda d: control(d, "notbremse")["keys"].update(press="W")),
    ("R1", E, "verlässt die Paketgrenzen", lambda d: d["roads"]["roads"][0]["points"][0].__setitem__(1, -50.0)),
    ("R2", E, "nicht queren kann", lambda d: d["roads"]["roads"][0]["crossings"][0].update(crossing_id="cx-quer")),
    ("R4", E, "passt nicht zusammen", lambda d: road(d, "rd-ast")["links"][0].update(enters_at="start")),
    ("R4", E, "gegen eine Einbahnstraße", lambda d: road(d, "rd-ast").update(both_ways=False)),
    ("R5", E, "nicht vollständig", lambda d: d["roads"]["roads"][0].update(lane_geometry={"width_m": 3.0, "forward_m": 1.0, "reverse_m": 0.0})),
    ("V11", E, "passen nicht zu den Wagen", lambda d: d["vehicles"][VEH]["visual"].setdefault("part_nodes", {}).update(fleet_numbers=[["WagenA/Wagennummer"]])),
    ("V11", E, "nicht unter den Wagennummern", lambda d: d["vehicles"][VEH]["operation"].update(fleet_names=[{"number": 9999, "name": "Test", "node": "WagenA/Wagenname", "meta": "mt-testfeld"}])),
    ("V8", E, "steht nicht im Katalog", lambda d: d["vehicles"][VEH]["operation"]["failures"].append("gibt-es-nicht")),
    ("R2", E, "außerhalb des Wegs", lambda d: d["roads"]["roads"][0]["crossings"][0].update(to_m=999)),
    ("R3", E, "echten Stadt", real_city),
    ("R3", E, "ohne Lagenachweis", lambda d: d["roads"]["roads"][0].update(claim="documented")),
    ("G1", E, "Bezugssysteme", lambda d: d["city"]["grid"].update(crs="EPSG:25832")),
    ("G1", E, "Paketgrenzen", lambda d: find(d["track"]["nodes"], "nd-q-s")["position"].__setitem__(2, 30.0)),
    ("G2", E, "gehört in Kachel", lambda d: d["city"]["buildings"][0].update(chunk_id="ch-2003-23200")),
    ("G2", E, "Uhrzeigersinn", lambda d: d["city"]["buildings"][0]["footprint"].reverse()),
    ("G3", W, "keine Assets", lambda d: d["city"]["chunks"][0].update(assets=[a for a in d["city"]["chunks"][0]["assets"] if a["lod"] != 2])),
    ("G3", W, "Stufe 0: triangles", lambda d: d["city"]["chunks"][1]["assets"][0].update(triangles=10 ** 6)),
    ("G3", W, "cl-500-5800: triangles", lambda d: d["city"]["clusters"][0]["asset"].update(triangles=10 ** 6)),
    ("G4", W, "surfaces", many_surfaces),
    ("G5", E, "Sichtbarkeit fehlt", lambda d: d["city"]["visibility"].pop(0)),
    ("H1", E, "bis zur rechten Wand", lambda d: hall(d, lambda h: h["roof"]["profile"].pop())),
    ("H1", E, "nicht übereinander", lambda d: hall(d, lambda h: h["wire_m"].update(value=6.4))),
    ("H1", E, "aufsteigend in der Halle", lambda d: hall(d, lambda h: h["frames"]["z_m"].append(61.0))),
    ("H2", E, "von links nach rechts", lambda d: hall(d, lambda h: h["tracks"].reverse())),
    ("H3", E, "gibt es nicht", lambda d: hall(d, lambda h: h["stand"].update(track=3))),
    ("H3", E, "gerades Gleis", lambda d: hall(d, lambda h: h["stand"].update(nose_m=40.0))),
]
# Hinweise, die auch in stabilen Paketen nur Warnungen sind
ADVICE = {"sichert unsichtbar", "eng", "steil", "Platzhalter", "Kraftschluss", "keine Assets"}


def check(data, channel="dev"):
    found = []
    for key in (*contracts.PACKAGE_FILES, *contracts.OPTIONAL_FILES, "provenance"):
        if key in data:
            found += contracts.schema_findings(data[key], key)
    for key in ("vehicles", "cabs"):
        for item in data[key].values():
            found += contracts.schema_findings(item, item["id"])
    return found or rules.check(data, channel)


def references(node):
    if isinstance(node, dict):
        yield from (v for k, v in node.items() if k == "$ref" and isinstance(v, str))
    for child in node.values() if isinstance(node, dict) else node if isinstance(node, list) else ():
        yield from references(child)


def whole_database(path):
    """Kennungen, Tabellen und alle Zeilen einer Datenbank. Sortiert, denn ANALYZE schreibt seine Statistik je nach SQLite in anderer Folge."""
    with contextlib.closing(sqlite3.connect(path)) as db:
        return [db.execute(f"PRAGMA {name}").fetchone()[0] for name in ("application_id", "user_version", "page_size", "encoding")], sorted(db.iterdump())


class Contracts(unittest.TestCase):
    def test_schemas_are_valid_and_references_resolve(self):
        paths = sorted((ROOT / "contracts" / "schemas").glob("*.schema.json"))
        self.assertEqual(len(paths), 13)
        for path in paths:
            with self.subTest(path.name):
                schema = contracts.read_json(path)
                self.assertEqual(schema["$schema"], "https://json-schema.org/draft/2020-12/schema")
                self.assertEqual(schema["$id"], "urn:tramverse:contracts:1:" + path.name.removesuffix(".schema.json"))
                Draft202012Validator.check_schema(schema)
                resolver = contracts.REGISTRY.resolver(schema["$id"])
                for reference in references(schema):
                    resolver.lookup(reference)

    def test_example_is_valid(self):
        self.assertEqual(PROBLEMS, [])
        for channel in ("dev", "beta", "stable"):
            self.assertEqual(rules.check(DATA, channel), [])

    def test_every_rule_catches_its_counterexample(self):
        for code, level, text, change in MUTATIONS:
            with self.subTest(code=code, text=text):
                data = copy.deepcopy(DATA)
                change(data)
                hit = lambda channel, want: any((f.code, f.level) == (code, want) and text in f"{f.where}: {f.text}" for f in check(data, channel))
                self.assertTrue(hit("dev", level))
                self.assertTrue(hit("stable", level if text in ADVICE else "Fehler"))

    def test_every_rule_has_a_counterexample(self):
        text = "".join((ROOT / "tools" / "tramverse" / f"{n}.py").read_text(encoding="utf-8") for n in ("rules", "contracts"))
        used = set(re.findall(r'"([XEPTSFVCGRH][0-9]+)"', text))
        self.assertEqual(used, {row[0] for row in MUTATIONS})

    def test_sqlite_loses_nothing_and_is_reproducible(self):
        with tempfile.TemporaryDirectory() as folder:
            # Das Rautezeichen gehört zum Pfad, auch beim Lesen als SQLite-URI.
            target = pathlib.Path(folder) / "#!sandbox"
            target.mkdir()
            paths = [network_db.compile_network(DATA, target / f"Netz #{i}.sqlite") for i in (1, 2)]
            self.assertEqual(*(hashlib.sha256(p.read_bytes()).hexdigest() for p in paths))
            for key, value in read_back(paths[0]).items():
                self.assertEqual(by_id(value), by_id(DATA[key]), key)

    def test_depot_hall_travels_with_the_package(self):
        data = copy.deepcopy(DATA)
        hall(data)
        for channel in ("dev", "stable"):
            self.assertEqual(check(data, channel), [])
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(read_back(network_db.compile_network(data, pathlib.Path(folder) / "network.sqlite"))["depot"], data["depot"])

    def test_engine_test_data_is_current(self):
        data = ROOT / "game" / "tests" / "data"
        with tempfile.TemporaryDirectory() as folder:
            built = network_db.compile_network(DATA, pathlib.Path(folder) / "network.sqlite")
            # Verglichen wird der ganze Inhalt. Die Bytes der Datei hängen von der SQLite-Version ab, auf GitHub läuft eine andere als hier.
            self.assertEqual(whole_database(built), whole_database(data / "network.sqlite"))
        self.assertEqual((SOURCE / "track.json").read_bytes(), (data / "track.json").read_bytes())

    def test_versions_match(self):
        major, minor, patch = map(int, contracts.VERSION.split("."))
        sql = (ROOT / "contracts" / "sql" / "network.sql").read_text(encoding="utf-8")
        self.assertIn(f"PRAGMA user_version = {major * 10000 + minor * 100 + patch};", sql)
        for path, text in (("game/core/tv_package_verifier.gd", f'CONTRACT_MAJOR := "{major}"'), ("native/tram_core/src/tv_database.cpp", f"CONTRACT_MAJOR = {major};")):
            self.assertTrue(text in (ROOT / path).read_text(encoding="utf-8"), path)

    def test_signal_catalog(self):
        catalog = contracts.catalog("signals.de-bostrab-1987.json")
        self.assertEqual(contracts.schema_findings(catalog, "catalog"), [])
        codes = [s["code"] for s in catalog["signals"]]
        self.assertEqual((len(codes), len(set(codes))), (68, 68))
        self.assertTrue(all(s["group"] in catalog["groups"] for s in catalog["signals"]))
        self.assertTrue(all((s["value"] == "speed_kmh") == (s["effect"] in ("speed", "expect_speed")) for s in catalog["signals"]))
        schema = contracts.read_json(ROOT / "contracts" / "schemas" / "signal-catalog.schema.json")
        self.assertEqual({s["effect"] for s in catalog["signals"]}, set(schema["properties"]["signals"]["items"]["properties"]["effect"]["enum"]))

    def test_signal_meaning_travels_with_the_package(self):
        types = contracts.signal_types("de-bostrab-1987")
        used = {a for s in DATA["signals"]["placements"] for h in s["heads"] for a in h["aspects"]}
        with tempfile.TemporaryDirectory() as folder:
            db = sqlite3.connect(network_db.compile_network(DATA, pathlib.Path(folder) / "network.sqlite"))
            rows = {r[0]: r[1:] for r in db.execute("SELECT code, form, effect, image, meaning FROM signal_type")}
            db.close()
        self.assertEqual(rows, {a: tuple(types[a][k] for k in ("form", "effect", "image", "meaning")) for a in used})

    def test_light_signal_without_known_purpose_stays_dark(self):
        """Ein belegter Standort ohne bekannte Aufgabe ist kein Fehler, solange das Signal dunkel bleibt."""
        data = copy.deepcopy(DATA)
        lost = {**copy.deepcopy(sig(data, "sl-vor-o")), "id": "sl-ohne-zweck", "controller_id": None}
        lost["heads"][0].update(aspects=["dunkel", "F 0", "F 1"], initial="dunkel")
        data["signals"]["placements"].append(lost)
        self.assertNotIn("S6", {f.code for f in rules.check(data, "dev")})

    def test_limits_come_from_the_rulebook(self):
        data = copy.deepcopy(DATA)
        era_1980(data)
        data["track"]["switches"][0]["branches"][0]["max_speed_kmh"] = 30
        codes = {f.code for f in rules.check(data, "dev")}
        self.assertNotIn("T7", codes)
        self.assertLessEqual({"S1", "E4"}, codes)

    def test_generated_files_are_current(self):
        before = {p: p.read_bytes() for p in SOURCE.rglob("*") if p.is_file()}
        subprocess.run([sys.executable, str(SOURCE / "generate.py")], check=True, capture_output=True)
        self.assertEqual(before, {p: p.read_bytes() for p in SOURCE.rglob("*") if p.is_file()})

    def test_provenance_files_merge(self):
        with tempfile.TemporaryDirectory() as folder:
            copy_to = pathlib.Path(folder) / "p"
            shutil.copytree(SOURCE, copy_to)
            path = copy_to / "provenance" / "fahrzeug.json"
            text = path.read_text(encoding="utf-8")
            path.write_text(text.replace("Eigene Projektdaten", "Andere Lizenz"), encoding="utf-8")
            self.assertIn("X3", {f.code for f in contracts.load_source(copy_to)[1]})
            path.write_text(text.replace("testfeld-synthetic\"", "anderes-paket\"", 1), encoding="utf-8")
            self.assertIn("X2", {f.code for f in contracts.load_source(copy_to)[1]})
            shutil.rmtree(copy_to / "provenance")
            self.assertIn("X1", {f.code for f in contracts.load_source(copy_to)[1]})

    def test_systems_do_not_know_each_other(self):
        for path in (ROOT / "game" / "systems").rglob("*.gd"):
            text = path.read_text(encoding="utf-8")
            own = path.relative_to(ROOT / "game" / "systems").parts[0]
            foreign = {m for m in re.findall(r"res://systems/([a-z]+)", text)} - {own}
            self.assertEqual(foreign, set(), path)
            self.assertNotIn("TvComposition", text, path)
            # Signalnamen hängen am Regelwerk der Epoche. Der Code richtet sich nach signal_type.effect.
            self.assertNotRegex(text, r'"(H|V|F|A|Z|G|Sh|R|St|W|Bü|So) [0-9]', path)

    def test_paths_cannot_leave_the_package(self):
        ok = re.compile(contracts.read_json(ROOT / "contracts" / "schemas" / "common.schema.json")["$defs"]["relativePath"]["pattern"])
        for good in ("network.sqlite", "vehicles/vh-1.json", "a/b..c/d"):
            self.assertRegex(good, ok)
        for bad in ("../x", "/etc/x", "a/../b", "a/./b", "a\\b", "C:/x", ".."):
            self.assertNotRegex(bad, ok)


@unittest.skipUnless(os.environ.get("GODOT"), "GODOT ist nicht gesetzt")
class Engine(unittest.TestCase):
    def run_in_godot(self, built, public_key):
        """Prüft ein gebautes Paket in der unveränderten App und gibt die letzte Zeile des Laufs zurück."""
        godot, game = os.environ["GODOT"], str(ROOT / "game")
        loaded = subprocess.run([godot, "--headless", "--path", game, "--import"], capture_output=True, text=True, timeout=300)
        self.assertEqual(loaded.returncode, 0, (loaded.stdout + loaded.stderr)[-2000:])
        run = subprocess.run([godot, "--headless", "--path", game, "--script", "res://tests/run_tests.gd", "--", str(built), str(public_key)], capture_output=True, text=True, timeout=300)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertNotIn("ERROR", run.stdout + run.stderr)
        return run.stdout.strip().splitlines()[-1]

    def changed_by_one_building(self, folder, godot, before, files):
        """Ein Haus wird höher. Ein Update darf dann nur das Pack seines Quadratkilometers neu laden."""
        source = folder / "source"
        shutil.copytree(SOURCE, source)
        city = contracts.read_json(source / "city.json")
        next(b for b in city["buildings"] if b["chunk_id"] == "ch-2004-23200")["lod1"]["height_m"] += 1
        (source / "city.json").write_text(json.dumps(city, ensure_ascii=False), encoding="utf-8")
        after = files(package.build(source, folder / "c", godot, folder / "keys" / "private.pem"))
        self.assertEqual(set(before), set(after))
        return {name.as_posix() for name in after if after[name] != before[name]}

    def test_build_is_reproducible_and_passes_in_godot(self):
        godot = os.environ["GODOT"]
        with tempfile.TemporaryDirectory() as folder:
            folder = pathlib.Path(folder)
            package.keygen(folder / "keys")
            os.environ["SOURCE_DATE_EPOCH"] = "1766664000"
            a, b = (package.build(SOURCE, folder / name, godot, folder / "keys" / "private.pem") for name in ("a", "b"))
            files = lambda at: {p.relative_to(at): p.read_bytes() for p in at.rglob("*") if p.is_file()}
            self.assertEqual(files(a), files(b))
            self.assertEqual({n.name for n in files(a) if n.suffix == ".pck"}, {"assets.android.pck", "assets.android.cl-500-5800.pck", "assets.android.cl-501-5800.pck"})
            self.assertEqual(self.changed_by_one_building(folder, godot, files(a), files), {"network.sqlite", "assets.android.cl-501-5800.pck", "manifest.json", "manifest.sig"})
            manifest = json.loads((a / "manifest.json").read_text(encoding="utf-8"))
            self.assertEqual(contracts.schema_findings(manifest, "manifest"), [])
            manifest["files"][0]["part"] = "luftbild"
            self.assertEqual(contracts.schema_findings(manifest, "manifest"), [])
            manifest["files"][0]["part"] = "gleise"
            self.assertTrue(contracts.schema_findings(manifest, "manifest"), "nur das Luftbild darf fehlen")
            print(self.run_in_godot(a, folder / "keys" / "public.pem"))

    def test_new_rulebook_needs_no_change_in_the_app(self):
        """Ein Regelwerk mit lauter anderen Signalnamen kommt nur über contracts/ und das Paket ins Spiel."""
        rename = lambda code: code if code == "dunkel" else f"Neu {code}"
        with tempfile.TemporaryDirectory() as folder:
            folder = pathlib.Path(folder)
            for part in ("contracts", "tools", "packages-src"):
                shutil.copytree(ROOT / part, folder / part)
            source, catalogs = folder / "packages-src" / "testfeld-synthetic", folder / "contracts" / "catalogs"

            def change(path, edit):
                data = contracts.read_json(path)
                edit(data)
                path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

            def new_names(d):
                d["rulebook_id"] = "neues-regelwerk"
                for s in d["placements"]:
                    for h in s["heads"]:
                        h.update(aspects=[rename(a) for a in h["aspects"]], initial=rename(h["initial"]))
                for c in d["controllers"]:
                    for phase in c["program"].get("phases", []):
                        phase["aspects"] = {k: rename(a) for k, a in phase["aspects"].items()}

            shutil.copy(catalogs / "signals.de-bostrab-1987.json", catalogs / "signals.neu.json")
            change(catalogs / "signals.neu.json", lambda d: (d.update(rulebook_id="neues-regelwerk"), [s.update(code=rename(s["code"])) for s in d["signals"]]))
            change(catalogs / "rulebooks.json", lambda d: d["rulebooks"].append({**d["rulebooks"][4], "id": "neues-regelwerk", "catalog": "signals.neu.json"}))
            change(source / "package.json", lambda d: d["epoch"].update(rulebook_id="neues-regelwerk"))
            change(source / "signals.json", new_names)
            package.keygen(folder / "keys")
            build = subprocess.run([sys.executable, str(folder / "tools" / "tv.py"), "build", str(source), "--key", str(folder / "keys" / "private.pem"), "--godot", os.environ["GODOT"], "--out", str(folder / "dist")], capture_output=True, text=True, timeout=300)
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            print(self.run_in_godot(next((folder / "dist" / "testfeld-synthetic").iterdir()), folder / "keys" / "public.pem"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
