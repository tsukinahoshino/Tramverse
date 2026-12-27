"""Startet die ganze App ohne Fenster und bedient sie. Der Ablauf steht in game/tests/app_tests.gd."""
import os
import pathlib
import subprocess

import pytest

CITIES = ["brandenburg-havel-current", "potsdam-current", "frankfurt-oder-current", "cottbus-current", "erfurt-current"]
GAME = pathlib.Path(__file__).resolve().parents[1] / "game"


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
@pytest.mark.parametrize("city", CITIES)
def test_app_drives_and_pauses(city):
    if not (GAME / "packages" / city).is_dir():
        pytest.skip(f"Paket {city} ist nicht gebaut")
    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/app_tests.gd", "--", city], capture_output=True, text=True, timeout=300)
    output = run.stdout + run.stderr
    assert run.returncode == 0, output[-3000:]
    assert "ERROR" not in output and "leaked" not in output, output[-3000:]
    print(run.stdout.strip().splitlines()[-1])


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
@pytest.mark.parametrize("city", CITIES)
def test_whole_shift(city):
    """Ein ganzer Dienst vom Dienstplan bis zur Abrechnung, Ablauf in game/tests/shift_tests.gd."""
    if not (GAME / "packages" / city).is_dir():
        pytest.skip(f"Paket {city} ist nicht gebaut")
    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/shift_tests.gd", "--", city], capture_output=True, text=True, timeout=500)
    output = run.stdout + run.stderr
    assert run.returncode == 0, output[-3000:]
    assert "SCRIPT ERROR" not in output, output[-3000:]
    print(run.stdout.strip().splitlines()[-1])


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_switching_between_all_cities():
    """Stadtwahl, Fahrplanfahrt und Arbeitswagen aller Städte in einem Programmlauf, Ablauf in game/tests/city_tests.gd."""
    if not all((GAME / "packages" / city).is_dir() for city in CITIES):
        pytest.skip("Nicht alle fünf Pakete sind gebaut")
    subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/city_tests.gd"], capture_output=True, text=True, timeout=500)
    output = run.stdout + run.stderr
    assert run.returncode == 0, output[-3000:]
    assert "SCRIPT ERROR" not in output, output[-3000:]
    print(run.stdout.strip().splitlines()[-1])
