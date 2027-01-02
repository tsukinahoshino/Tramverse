"""Fahrzeugmodelle: Import übernimmt model.glb, der Paketbau macht daraus die Szene, die das Profil beschreibt.

  GODOT=/pfad/zu/godot python -m pytest tests/test_fahrzeugmodell.py
"""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import sys

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse import package  # noqa: E402
from tramverse.geoimport import run as importer  # noqa: E402

LIBRARY = ROOT / "vehicles-src"
CITIES = {"brandenburg-havel-current": ["skoda-48t", "mgt6d-brandenburg", "ktnf6-brandenburg"],
          "potsdam-current": ["tramlink-potsdam", "combino-potsdam", "combino-xl-potsdam", "variobahn-potsdam", "kt4dm-potsdam"],
          "frankfurt-oder-current": ["skoda-46t-frankfurt"], "cottbus-current": ["skoda-47t-cottbus", "ktnf6-cottbus"],
          "erfurt-current": ["tramlink-erfurt", "combino-advanced-erfurt", "combino-classic-erfurt", "combino-advanced3-erfurt", "combino-basic-erfurt"]}
VEHICLES = {name: f"vh-{name}" for names in CITIES.values() for name in names}
# Doppeltraktion: zwei gekuppelte Wagen als ein Fahrzeug
COUPLED = ["combino-advanced3-doppel-erfurt", "combino-classic-doppel-erfurt"]
CITIES["erfurt-current"] += COUPLED
CITIES["potsdam-current"].append("kt4d-001-potsdam")
VEHICLES |= {name: f"vh-{name}" for name in [*COUPLED, "kt4d-001-potsdam"]}
both = pytest.mark.parametrize("name", VEHICLES)
needs_godot = pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")


def place(name):
    return pathlib.PurePath("geometry/vehicles") / VEHICLES[name] / "model.glb"


@both
def test_import_takes_the_model(tmp_path, name):
    for folder in ("vehicles", "cabs", "provenance"):
        (tmp_path / folder).mkdir()
    importer._vehicles(tmp_path, [name], "stadt-current")
    assert (tmp_path / place(name)).read_bytes() == (LIBRARY / name / "model.glb").read_bytes()


@pytest.mark.parametrize("city, name", [(city, name) for city, names in CITIES.items() for name in names]
                         + [("potsdam-current", "atw-potsdam-400")])
def test_city_package_has_the_model_of_the_library(city, name):
    # Potsdam (ganzes Netz) liegt nicht im Repository, der Import erzeugt es. Dort darf vorher nichts liegen.
    if not (ROOT / "packages-src" / city / "city.json").is_file():
        pytest.skip("Quellpaket nicht importiert")
    copy = ROOT / "packages-src" / city / "geometry" / "vehicles" / f"vh-{name}" / "model.glb"
    library = LIBRARY / name / "model.glb"
    # Vergleiche Prüfsummen statt einer vollständigen Binär-Diff-Ausgabe im CI-Log.
    assert hashlib.sha256(copy.read_bytes()).hexdigest() == hashlib.sha256(library.read_bytes()).hexdigest(), (
        f"{city}/{name}: Modell geändert? Neu importieren, siehe docs/fahrzeugmodelle.md"
    )


@both
def test_model_is_plain_data(name):
    raw = (LIBRARY / name / "model.glb").read_bytes()
    assert raw[:4] == b"glTF"
    head = json.loads(raw[20:20 + struct.unpack("<I", raw[12:16])[0]])
    assert not head.get("images") and not head.get("extensionsRequired")
    for node in head["nodes"]:
        assert node.get("rotation", [0, 0, 0, 1]) == [0, 0, 0, 1] and node.get("scale", [1, 1, 1]) == [1, 1, 1], node["name"]


def build(folder, change=lambda profile: None, name="skoda-48t", keep_model=False):
    """Testfeld mit einem weiteren Fahrzeug aus der Sammlung."""
    source = folder / "quelle"
    shutil.copytree(ROOT / "packages-src" / "testfeld-synthetic", source)
    profile = json.loads((LIBRARY / name / "vehicle.json").read_text(encoding="utf-8"))
    change(profile)
    (source / "vehicles" / f"{VEHICLES[name]}.json").write_text(json.dumps(profile), encoding="utf-8")
    cab = profile["cabs"][0]["cab_id"]
    shutil.copy(LIBRARY / name / "cab.json", source / "cabs" / f"{cab}.json")
    if not keep_model:
        (source / place(name)).parent.mkdir(parents=True)
        shutil.copy(LIBRARY / name / "model.glb", source / place(name))
    target = folder / "assets.android.pck"
    package._assets(source, target, os.environ["GODOT"], "android")
    return target


@needs_godot
@both
def test_model_becomes_the_scene_of_the_profile(tmp_path, name):
    """Der Bau prüft selbst jede Lage und jeden Knotennamen. Zweimal gebaut kommt dasselbe heraus."""
    (tmp_path / "a").mkdir()
    (tmp_path / "b").mkdir()
    assert build(tmp_path / "a", name=name).read_bytes() == build(tmp_path / "b", name=name).read_bytes()


@needs_godot
@pytest.mark.parametrize("change, message", [
    (lambda p: p["doors"][1]["offset_m"].update(value=7.65), "Mitte der Tür t2"),
    (lambda p: p["doors"][0].update(side="left"), "Tür t1 hat 0 Blätter"),
    (lambda p: p["bogies"][0]["offset_m"].update(value=4.7), "Bogie_01 liegt bei"),
    (lambda p: p["bogies"][2]["wheel_diameter_mm"].update(value=700), "Radachse von Bogie_03"),
    (lambda p: p["gauge_mm"].update(value=1435), "Spurweite von Bogie_01"),
    (lambda p: p["pantographs"][0]["offset_m"].update(value=12.0), "Stromabnehmer bei"),
    (lambda p: p["visual"]["part_nodes"].update(pantograph_raised=["WagenA/StromabnehmerOben"]), "Wagon_01 hat kein Pantograph_Base"),
], ids=["tuer", "seite", "drehgestell", "rad", "spurweite", "stromabnehmer", "fehlt"])
def test_wrong_model_stops_the_build(tmp_path, change, message):
    with pytest.raises(package.BuildError, match=message):
        build(tmp_path, change)


@needs_godot
def test_hole_in_the_saloon_stops_the_build(tmp_path):
    """Ohne Faltenbalg sieht der Fahrgast am Gelenk ins Freie."""
    def without_bellows(profile):
        file = tmp_path / "quelle" / place("skoda-48t")
        file.parent.mkdir(parents=True)
        raw = (LIBRARY / "skoda-48t" / "model.glb").read_bytes()
        file.write_bytes(raw.replace(b'"Bellows_01"', b'"Versteckt1"'))

    with pytest.raises(package.BuildError, match="Verkleidung innen nicht dicht"):
        build(tmp_path, without_bellows, keep_model=True)


def test_fleet_list_follows_the_profiles():
    import fleet_database
    text = fleet_database.OUT.read_text(encoding="utf-8")
    fresh = fleet_database.fleet()
    assert json.loads(text) == json.loads(json.dumps(fresh)), "python tools/fleet_database.py laufen lassen"
    scenes = {file.stem for file in (ROOT / "game" / "fleet" / "potsdam").glob("*.tscn")}
    assert scenes == {vehicle["id"] for vehicle in fresh["vehicles"]}
    for vehicle in fresh["vehicles"]:
        assert set(vehicle["sources"]) <= set(fresh["sources"]), vehicle["id"]
        assert vehicle["category"] in ("passenger", "service", "special", "historical")
    assert {row["source"] for row in fresh["differences"]} <= set(fresh["sources"])
