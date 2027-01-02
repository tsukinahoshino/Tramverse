"""Verify the display material on the exported vehicle GLB, separately from the runtime renderer."""
import json
import struct
from pathlib import Path
import pytest

ROOT = Path(__file__).resolve().parents[1] / "vehicles-src"


@pytest.mark.parametrize(("vehicle", "expected"), [
    ("tramlink-potsdam", "LED_Weiss"),
    ("tramlink-erfurt", "LED_Bernstein"),
    ("combino-basic-erfurt", "LED_Bernstein"),
    ("combino-classic-erfurt", "LED_Bernstein"),
    ("combino-advanced-erfurt", "LED_Gruen"),
    ("combino-advanced3-erfurt", "LED_Gruen"),
])
def test_display_material_matches_variant(vehicle, expected):
    raw = (ROOT / vehicle / "model.glb").read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    glb = json.loads(raw[20:20 + size])
    assert {mat["name"] for mat in glb["materials"] if mat["name"].startswith("LED_")} == {expected}
    if expected == "LED_Weiss":
        mat = next(mat for mat in glb["materials"] if mat["name"] == expected)
        assert min(mat["emissiveFactor"]) >= 0.9
