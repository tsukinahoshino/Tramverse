"""Regressionen für Antrittspuffer, Fahrgastwechsel und tatsächliche Abfahrtsverspätung."""
import os
import pathlib
import subprocess

import pytest

GAME = pathlib.Path(__file__).resolve().parents[1] / "game"


@pytest.mark.skipif(not os.environ.get("GODOT"), reason="GODOT nicht gesetzt")
def test_delay_recovery():
    imported = subprocess.run(
        [os.environ["GODOT"], "--headless", "--path", str(GAME), "--import"],
        capture_output=True, text=True, timeout=300,
    )
    assert imported.returncode == 0, imported.stdout + imported.stderr
    result = subprocess.run(
        [os.environ["GODOT"], "--headless", "--path", str(GAME), "--script",
         "res://tests/delay_recovery_tests.gd"],
        capture_output=True, text=True, timeout=300,
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output
    assert "17 Prüfungen, 0 Fehler" in output, output
    assert "SCRIPT ERROR" not in output and "leaked" not in output, output
