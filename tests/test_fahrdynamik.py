"""Rechnet Fahrten des 48T-Profils unabhängig nach und vergleicht sie mit der Engine.

Die Engine rechnet mit 60 Schritten je Sekunde und verteilt Kräfte auf Drehgestelle. Hier läuft dieselbe Bewegungsgleichung mit
1 ms Schrittweite nach Runge-Kutta, aus denselben Kennlinien, aber ohne eine Zeile gemeinsamen Code.
"""
import json
import os
import pathlib
import subprocess

import numpy as np
import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
PROFILE = json.loads((ROOT / "vehicles-src" / "skoda-48t" / "vehicle.json").read_text(encoding="utf-8"))
MASS = PROFILE["mass_empty_kg"]["value"]
INERTIA = MASS * PROFILE["rotating_mass_factor"]["value"]
BRAKES = {b["kind"]: b for b in PROFILE["brakes"]}


def curve(points, kmh):
    x, y = np.array(points, dtype=float).T
    return float(np.interp(kmh, x, y)) * 1000.0


def drag(v, bend=0.0):
    r, k = PROFILE["resistance"], v * 3.6
    return r["a_n"]["value"] + r["b_n_per_kmh"]["value"] * k + r["c_n_per_kmh2"]["value"] * k * k + r["curve_n_m_per_kg"]["value"] * MASS * bend


def integrate(force, v, until, step=0.001, limit=300.0):
    """Weg und Zeit, bis until(v) gilt. force(v, t) in Fahrtrichtung."""
    way, t = 0.0, 0.0
    rate = lambda u, s: force(max(u, 0.0), s) / INERTIA
    while not until(v) and t < limit:
        k1 = rate(v, t)
        k2 = rate(v + step / 2 * k1, t + step / 2)
        k3 = rate(v + step / 2 * k2, t + step / 2)
        k4 = rate(v + step * k3, t + step)
        new = v + step / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
        way += step * (v + new) / 2
        v, t = new, t + step
    return way, t, v


def build_up(kind, t):
    return min(1.0, t / BRAKES[kind]["response_s"]["value"])


def emergency(v, t):
    """Radbremsen bis zur Sollverzögerung, dazu die Magnetschienenbremse. Die Scheibenbremse füllt auf, was der elektrischen fehlt."""
    k = v * 3.6
    powered = sum(b["load_share"] for b in PROFILE["bogies"] if b["powered"])
    wanted = PROFILE["brake_control"]["emergency_wheel_deceleration_mps2"]["value"] * INERTIA
    electric_all = BRAKES["electrodynamic"]["effort"]["points"]
    total = 0.0
    for bogie in PROFILE["bogies"]:
        share = bogie["load_share"]
        electric = 0.0
        if bogie["powered"]:
            peak = max(p[1] for p in electric_all) * 1000.0 * share / powered
            electric = min(wanted * share, curve(electric_all, k) * share / powered, peak * build_up("electrodynamic", t))
        cap = curve(BRAKES["friction"]["effort"]["points"], k) * share
        total += electric + min(wanted * share - electric, cap, cap * build_up("friction", t))
    magnet = BRAKES["magnetic_track"]["effort"]["points"]
    total += min(curve(magnet, k), max(p[1] for p in magnet) * 1000.0 * build_up("magnetic_track", t))
    return -(total + drag(v))


@pytest.fixture(scope="module")
def measured(tmp_path_factory):
    if not os.environ.get("GODOT"):
        pytest.skip("GODOT nicht gesetzt")
    if not (ROOT / "game" / "packages" / "brandenburg-havel-current").is_dir():
        pytest.skip("Paket brandenburg-havel-current ist nicht gebaut")
    target = tmp_path_factory.mktemp("werte") / "werte.json"
    game = str(ROOT / "game")
    subprocess.run([os.environ["GODOT"], "--headless", "--path", game, "--import"], capture_output=True, text=True, timeout=300)
    run = subprocess.run([os.environ["GODOT"], "--headless", "--path", game, "--script", "res://tests/drive_tests.gd", "--", str(target)], capture_output=True, text=True, timeout=600)
    assert run.returncode == 0, run.stdout[-3000:] + run.stderr[-3000:]
    print(run.stdout.strip().splitlines()[-1])
    return json.loads(target.read_text(encoding="utf-8"))


def test_engine_checks_pass(measured):
    assert set(measured) >= {"gelenkfehler_testbahn_m", "frei/pt-ring-uhrzeigersinn", "frei/pt-ring-gegen-uhrzeigersinn"}


def test_acceleration(measured):
    pull = lambda v, t: curve(PROFILE["traction"]["effort"]["points"], v * 3.6) - drag(v)
    _, t40, _ = integrate(pull, 20 / 3.6, lambda v: v >= 40 / 3.6)
    _, t60, _ = integrate(pull, 40 / 3.6, lambda v: v >= 60 / 3.6)
    marks = measured["beschleunigung_s"]
    assert marks["40.0"] - marks["20.0"] == pytest.approx(t40, rel=0.02)
    assert marks["60.0"] - marks["40.0"] == pytest.approx(t60, rel=0.02)


@pytest.mark.parametrize("kmh", [20, 30, 40, 50, 60, 70])
def test_emergency_distance(measured, kmh):
    way, _, _ = integrate(emergency, kmh / 3.6, lambda v: v <= 0.0)
    assert measured[f"gefahrbremsweg_{kmh}_m"] == pytest.approx(way, rel=0.02)


def test_coasting_and_curve(measured):
    before, after = measured["ausrollen_10_s_mps"]
    # Die Zugkraft klingt mit begrenztem Ruck ab, deshalb zählt nur der Unterschied zwischen Bogen und Gerade streng.
    _, _, v = integrate(lambda u, t: -drag(u), before, lambda u: False, limit=10.0)
    assert after == pytest.approx(v, rel=0.02)
    straight, curved = measured["bogen_25_m_mps"]
    for bend, result in ((0.0, straight), (0.04, curved)):
        _, _, v = integrate(lambda u, t: -drag(u, bend), 5.0, lambda u: False, limit=5.0)
        assert result == pytest.approx(v, rel=0.01)


def test_downhill(measured):
    slope = 0.06 / np.hypot(1.0, 0.06)
    _, _, v = integrate(lambda u, t: MASS * 9.81 * slope - drag(u), 3.0, lambda u: False, limit=5.0)
    assert measured["gefaelle_60_promille_mps"] == pytest.approx(v, rel=0.01)
