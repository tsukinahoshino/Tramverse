#!/usr/bin/env python3
"""Übersetzt das erfundene Testfeld nach game/tests/data, wo die Tests in der Engine es lesen.

Aufruf nach jeder Änderung am Testfeld oder am Vertrag: python tools/testdata.py
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse import contracts, network_db  # noqa: E402

SOURCE, TARGET = ROOT / "packages-src" / "testfeld-synthetic", ROOT / "game" / "tests" / "data"

data, problems = contracts.load_source(SOURCE)
if problems:
    sys.exit("\n".join(map(str, problems)))
network_db.compile_network(data, TARGET / "network.sqlite")
shutil.copyfile(SOURCE / "track.json", TARGET / "track.json")
for kind in ("vehicles", "cabs"):
    for path in (SOURCE / kind).glob("*.json"):
        shutil.copyfile(path, TARGET / kind / path.name)
print(f"{TARGET} ist aktuell")
