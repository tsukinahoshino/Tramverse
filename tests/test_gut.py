"""Unit-Tests mit GUT: Gleisgraph, Weichenreservierung, Fahrplan, Straßenverkehr und Paketprüfung (game/tests/unit)."""
import os
import pathlib
import subprocess

import pytest

GAME = pathlib.Path(__file__).resolve().parents[1] / "game"


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
@pytest.mark.skipif(not (GAME / "addons" / "gut").is_dir(), reason="GUT fehlt, holen mit: python tools/fetch_gut.py")
def test_gut_unit_tests():
    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "-s", "res://addons/gut/gut_cmdln.gd",
                          "-gdir=res://tests/unit", "-gexit"], capture_output=True, text=True, timeout=600)
    output = run.stdout + run.stderr
    assert run.returncode == 0 and "All tests passed" in run.stdout, output[-4000:]
    assert "SCRIPT ERROR" not in output, output[-4000:]
