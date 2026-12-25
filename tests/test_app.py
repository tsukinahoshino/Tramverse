"""Startet die ganze App ohne Fenster und bedient sie. Der Ablauf steht in game/tests/app_tests.gd."""
import os
import pathlib
import subprocess

import pytest

GAME = pathlib.Path(__file__).resolve().parents[1] / "game"


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
@pytest.mark.skipif(not (GAME / "packages" / "brandenburg-havel-current").is_dir(), reason="Paket brandenburg-havel-current ist nicht gebaut")
def test_app_drives_and_pauses():
    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/app_tests.gd"], capture_output=True, text=True, timeout=300)
    output = run.stdout + run.stderr
    assert run.returncode == 0, output[-3000:]
    assert "ERROR" not in output and "leaked" not in output, output[-3000:]
    print(run.stdout.strip().splitlines()[-1])
