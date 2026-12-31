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
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", "res://tests/app_tests.gd", "--", city], capture_output=True, text=True, timeout=1800)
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
    # Zwei reale Fahrten dauern in der Simulation je bis zu 30–40 Minuten.
    # Der Szenentest begrenzt die *simulierte* Verspätung separat auf zehn
    # Minuten. Das äußere Limit ist nur ein Wächter für festhängende Prozesse.
    env = {**os.environ, "LAUT": "1"}
    try:
        run = subprocess.run(
            [os.environ["GODOT"], "--headless", "--path", str(GAME), "--script",
             "res://tests/shift_tests.gd", "--", city],
            capture_output=True, text=True, timeout=3600, env=env,
        )
    except subprocess.TimeoutExpired as exc:
        stdout = exc.stdout or b""
        stderr = exc.stderr or b""
        if isinstance(stdout, bytes):
            stdout = stdout.decode(errors="replace")
        if isinstance(stderr, bytes):
            stderr = stderr.decode(errors="replace")
        pytest.fail(f"Schichttest-Prozess nach 3600 Echtzeitsekunden beendet: {city}\n{(stdout + stderr)[-4000:]}")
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
