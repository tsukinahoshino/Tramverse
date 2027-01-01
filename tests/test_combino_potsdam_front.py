"""Regression for the two real Potsdam series models: faceted face, visible wiper, three lights."""
import json
import pathlib
import struct

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def gltf(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    return json.loads(raw[20:20 + size]), raw[28 + size:]


def vertices(model, raw, node, mat):
    """Actual exported vertex coordinates relative to the owning mesh node."""
    mesh = model["meshes"][node["mesh"]]
    result = []
    for primitive in mesh["primitives"]:
        if model["materials"][primitive["material"]]["name"] != mat:
            continue
        accessor = model["accessors"][primitive["attributes"]["POSITION"]]
        view = model["bufferViews"][accessor["bufferView"]]
        assert accessor["type"] == "VEC3" and accessor["componentType"] == 5126
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", 12)
        result += [struct.unpack_from("<fff", raw, offset+i*stride) for i in range(accessor["count"])]
    return result


@pytest.mark.parametrize("name", ["combino-potsdam", "combino-xl-potsdam"])
def test_front_details_in_exported_model(name):
    model, raw = gltf(ROOT / "vehicles-src" / name / "model.glb")
    front = next(n for n in model["nodes"] if n["name"] == "Wagon_01")
    light = next(model["nodes"][i] for i in front["children"]
                 if model["nodes"][i]["name"].startswith("Light_Front"))
    # One switchable mesh includes two low headlamps and one centered upper one.
    a = vertices(model, raw, light, "Licht_Weiss")
    py = light["translation"][1]
    high = [v for v in a if v[1] + py > 2.8]
    low = [v for v in a if v[1] + py < 1.1]
    assert high and max(abs(v[0]) for v in high) < 0.1
    assert min(v[0] for v in low) < -0.5 and max(v[0] for v in low) > 0.5
    assert len(high) + len(low) == len(a)
    # Separate physical double arm and blade (not just painted textures).
    arms = vertices(model, raw, front, "Metall_Wischerarm")
    blade = vertices(model, raw, front, "Gummi_Wischerblatt")
    assert len(arms) > 60 and len(blade) >= 16
    assert max(v[1] for v in arms) - min(v[1] for v in arms) > 0.35
    assert max(v[1] for v in blade) - min(v[1] for v in blade) > 0.85
    # Glass front is a near-plane sloping backwards with height, not curved around the nose.
    glass = [v for v in vertices(model, raw, front, "Glas_Getoent")
             if abs(v[0]) < 0.86 and v[2] > 5.2]
    assert len(glass) >= 12 and max(v[0] for v in glass) - min(v[0] for v in glass) > 1.5
    residual = [v[2] + (0.59 / 1.32) * v[1] for v in glass]
    assert max(residual) - min(residual) < 0.025
