"""Crashtest: zufällige Bedienung der ganzen App und ein harter Abbruch mitten im Speichern, Einspielen und Laden.

Die Abläufe stehen in game/tests/stress_tests.gd und game/tests/kill_tests.gd. Mehr Runden: STRESS=<Faktor>.
"""
import os
import pathlib
import random
import shutil
import subprocess
import sys
import time

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from tramverse import catalog, package  # noqa: E402
from test_paketmanager import _build  # noqa: E402

GAME = ROOT / "game"
CITY = "frankfurt-oder-current"
MORE = int(os.environ.get("STRESS", "1"))

pytestmark = pytest.mark.skipif(not os.environ.get("GODOT") or sys.platform == "win32", reason="GODOT nicht gesetzt oder Windows")


def _command(script, *args):
    return [os.environ["GODOT"], "--headless", "--path", str(GAME), "--script", f"res://tests/{script}", "--", *map(str, args)]


def _env(tmp_path):
    return {**os.environ, "XDG_DATA_HOME": str(tmp_path / "daten")}


def _check(tmp_path, *args):
    run = subprocess.run(_command("kill_tests.gd", *args), capture_output=True, text=True, timeout=120, env=_env(tmp_path))
    output = run.stdout + run.stderr
    assert run.returncode == 0 and "SCRIPT ERROR" not in output, output[-3000:]
    return run.stdout


@pytest.fixture(scope="module", autouse=True)
def _imported():
    if os.environ.get("GODOT"):
        subprocess.run([os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"], capture_output=True, timeout=300)


def test_kill_while_saving(tmp_path):
    """Einstellungen und Dienst: Nach dem Abschuss gilt der letzte fertige Stand oder der gerade geschriebene."""
    chance = random.Random(4)
    (tmp_path / "daten").mkdir()
    for _ in range(12 * MORE):
        run = subprocess.Popen(_command("kill_tests.gd", "speichern"), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=_env(tmp_path))
        last, end = 0, None
        for line in run.stdout:
            if line.strip().isdigit():
                last = int(line)
                end = end or time.monotonic() + chance.uniform(0.0, 0.4)
                if time.monotonic() > end:
                    break
        run.kill()
        for line in run.stdout:          # was vor dem Abschuss noch im Rohr war
            last = int(line) if line.endswith("\n") and line.strip().isdigit() else last
        run.wait()
        assert last > 0
        _check(tmp_path, "gespeichert", last)


def _install(tmp_path, file, stop_after=None):
    """Spielt eine Stadtdatei ein, auf Wunsch nur so viele Sekunden lang. Ergebnis: Dauer ab Beginn der Arbeit."""
    command = _command("kill_tests.gd", "einspielen", tmp_path / "nutzer", tmp_path / "schluessel" / "public.pem", file)
    run = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=_env(tmp_path))
    for line in run.stdout:
        if line.startswith("los"):
            break
    began = time.monotonic()
    if stop_after is not None:
        time.sleep(stop_after)
        run.kill()
    else:
        assert "in Ordnung" in run.stdout.readline()
    took = time.monotonic() - began
    run.wait()
    return took


def test_kill_while_installing(tmp_path):
    """Eine neue Fassung einspielen: Danach ist die alte oder die neue ganz da, nie eine halbe."""
    keys = package.keygen(tmp_path / "schluessel")
    (tmp_path / "daten").mkdir()
    old, new = (catalog.archive(_build(tmp_path, None, version, version, keys / "private.pem"), "windows", tmp_path / f"{version}.tvpaket") for version in ("0.1.0", "0.2.0"))
    work = tmp_path / "nutzer"
    _install(tmp_path, old)
    shutil.copytree(work, tmp_path / "vorher")
    longest = _install(tmp_path, new)
    chance = random.Random(7)
    seen = {"0.1.0": 0, "0.2.0": 0}
    assert "Fassung 0.2.0" in _check(tmp_path, "eingespielt", work, keys / "public.pem")
    fresh = True
    for _ in range(16 * MORE):
        if fresh:
            shutil.rmtree(work)
            shutil.copytree(tmp_path / "vorher", work)
        _install(tmp_path, new, chance.uniform(0.0, longest))
        version = _check(tmp_path, "eingespielt", work, keys / "public.pem").split("Fassung ")[1].split()[0]
        seen[version] += 1
        fresh = version == "0.2.0"          # sonst macht der nächste Versuch mit dem angefangenen weiter
    print(f"Einspielen dauert {longest:.2f} s, nach dem Abschuss da: {seen}")
    assert seen["0.1.0"] > 0, "kein Abbruch mittendrin getroffen"


@pytest.mark.parametrize("seed", range(1, 1 + 2 * MORE))
def test_random_use(tmp_path, seed):
    """Zufällige Bedienung. Jede Fehlermeldung zählt, denn im fertigen Bau kann daraus ein Absturz werden."""
    (tmp_path / "daten").mkdir()
    run = subprocess.run([*_command("stress_tests.gd", CITY, seed, 40)[:4], "--fixed-fps", "20", *_command("stress_tests.gd", CITY, seed, 40)[4:]],
                         capture_output=True, text=True, timeout=600, env=_env(tmp_path))
    output = run.stdout + run.stderr
    assert run.returncode == 0 and "SCRIPT ERROR" not in output, output[-4000:]
    print(run.stdout.strip().splitlines()[-2])
