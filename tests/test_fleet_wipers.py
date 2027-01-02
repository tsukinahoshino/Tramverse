"""Regression: the exported front meshes contain distinct arms and parked blades."""
import json
import struct
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "vehicles-src"
PARKED = {
    "skoda-48t": "right",
    "skoda-46t-frankfurt": "right",
    "skoda-47t-cottbus": "right",
    "combino-classic-erfurt": "left",
    "combino-advanced-erfurt": "left",
    "combino-advanced3-erfurt": "left",
    "combino-basic-erfurt": "left",
    "mgt6d-brandenburg": "right",
    "variobahn-potsdam": "right",
    "tramlink-erfurt": "left",
    "tramlink-potsdam": "right",
    "ktnf6-brandenburg": "double",
    "ktnf6-cottbus": "left",
    "kt4dm-potsdam": "left",
    "atw-potsdam-400": "left",
}


def front_geometry(path):
    with path.open("rb") as fp:
        magic, version, _ = struct.unpack("<4sII", fp.read(12))
        assert magic == b"glTF" and version == 2
        n, kind = struct.unpack("<II", fp.read(8))
        assert kind == 0x4E4F534A
        glb = json.loads(fp.read(n))
    wagon = next(node for node in glb["nodes"] if node.get("name") == "Wagon_01")
    return {
        glb["materials"][p["material"]]["name"]: glb["accessors"][p["attributes"]["POSITION"]]
        for p in glb["meshes"][wagon["mesh"]]["primitives"]
    }


class FleetWiperTests(unittest.TestCase):
    def test_reference_specific_parked_wipers(self):
        for profile, side in PARKED.items():
            with self.subTest(profile=profile):
                geometry = front_geometry(ROOT / profile / "model.glb")
                arm = geometry["Metall_Wischerarm"]
                blade = geometry["Gummi_Wischerblatt"]
                self.assertGreaterEqual(arm["count"], 100)
                self.assertGreaterEqual(blade["count"], 100)
                self.assertGreater(blade["max"][1] - blade["min"][1], 0.3)
                # Front as seen by an observer, glTF x points to observer's right.
                if side == "left":
                    self.assertLess(blade["max"][0], -0.2)
                elif side == "right":
                    self.assertGreater(blade["min"][0], 0.2)
                else:
                    self.assertGreaterEqual(blade["count"], 400)
                    self.assertGreaterEqual(arm["count"], 400)
                    self.assertLess(blade["min"][0], 0.1)
                    self.assertGreater(blade["max"][0] - blade["min"][0], 0.35)
