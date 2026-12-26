"""Fahrzeugmodelle: Import übernimmt model.glb, der Paketbau macht daraus die Szene, die das Profil beschreibt.

  GODOT=/pfad/zu/godot python -m pytest tests/test_fahrzeugmodell.py
"""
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

LIBRARY = ROOT / "vehicles-src" / "skoda-48t"
PLACE = pathlib.PurePath("geometry/vehicles/vh-skoda-48t/model.glb")
needs_godot = pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")


def test_import_takes_the_model(tmp_path):
    for name in ("vehicles", "cabs", "provenance"):
        (tmp_path / name).mkdir()
    importer._vehicles(tmp_path, ["skoda-48t"], "brandenburg-havel-current")
    assert (tmp_path / PLACE).read_bytes() == (LIBRARY / "model.glb").read_bytes()


def test_city_package_has_the_model_of_the_library():
    copy = ROOT / "packages-src" / "brandenburg-havel-current" / PLACE
    assert copy.read_bytes() == (LIBRARY / "model.glb").read_bytes(), "Modell geändert? Neu importieren, siehe docs/fahrzeugmodelle.md"


def test_model_is_plain_data():
    raw = (LIBRARY / "model.glb").read_bytes()
    assert raw[:4] == b"glTF"
    head = json.loads(raw[20:20 + struct.unpack("<I", raw[12:16])[0]])
    assert not head.get("images") and not head.get("extensionsRequired")
    for node in head["nodes"]:
        assert node.get("rotation", [0, 0, 0, 1]) == [0, 0, 0, 1] and node.get("scale", [1, 1, 1]) == [1, 1, 1], node["name"]


def build(folder, change=lambda profile: None):
    """Testfeld mit dem Škoda 48T als zweitem Fahrzeug."""
    source = folder / "quelle"
    shutil.copytree(ROOT / "packages-src" / "testfeld-synthetic", source)
    profile = json.loads((LIBRARY / "vehicle.json").read_text(encoding="utf-8"))
    change(profile)
    (source / "vehicles" / "vh-skoda-48t.json").write_text(json.dumps(profile), encoding="utf-8")
    shutil.copy(LIBRARY / "cab.json", source / "cabs" / "cb-skoda-48t-a.json")
    (source / PLACE).parent.mkdir(parents=True)
    shutil.copy(LIBRARY / "model.glb", source / PLACE)
    target = folder / "assets.android.pck"
    package._assets(source, target, os.environ["GODOT"], "android")
    return target


@needs_godot
def test_model_becomes_the_scene_of_the_profile(tmp_path):
    """Der Bau prüft selbst jede Lage und jeden Knotennamen. Zweimal gebaut kommt dasselbe heraus."""
    (tmp_path / "a").mkdir()
    (tmp_path / "b").mkdir()
    assert build(tmp_path / "a").read_bytes() == build(tmp_path / "b").read_bytes()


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
