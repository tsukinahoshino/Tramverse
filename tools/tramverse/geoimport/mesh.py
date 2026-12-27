"""Netze für tools/godot/build_assets.gd, Format TVM2.

Aufbau: "TVM2", Länge des Kopfes (u32), Kopf als JSON (mit Leerzeichen auf vier Byte aufgefüllt), dann je Fläche hintereinander
Positionen und Normalen (float32 × 3), bei uv Texturkoordinaten (float32 × 2), Farben (u8 × 4), Indizes (int32). Alles little endian.
Koordinaten sind örtliche Godot-Koordinaten (x Ost, y Höhe, z -Nord), die Vorderseite läuft im Uhrzeigersinn.
"""
import json
import struct

import numpy as np

GREY = (170, 170, 165)


class Mesh:
    """Eine Fläche mit einem Material."""

    def __init__(self):
        self.positions, self.normals, self.indices, self.uvs, self.colors = [], [], [], [], []

    @property
    def triangles(self):
        return len(self.indices) // 3

    def face(self, points, triangles, normal, color=GREY, uvs=None):
        """points als (n,3) in Godot-Koordinaten; jedes Dreieck wird zur Außennormale passend gedreht."""
        first = len(self.positions)
        points = [tuple(map(float, p)) for p in points]
        nx, ny, nz = map(float, normal)
        self.positions += points
        self.normals += [(nx, ny, nz)] * len(points)
        self.colors += [color] * len(points)
        self.uvs += uvs if uvs is not None else [(0.0, 0.0)] * len(points)
        for a, b, c in triangles:
            (x, y, z), (bx, by, bz), (cx, cy, cz) = points[a], points[b], points[c]
            bx, by, bz, cx, cy, cz = bx - x, by - y, bz - z, cx - x, cy - y, cz - z
            turn = (by * cz - bz * cy) * nx + (bz * cx - bx * cz) * ny + (bx * cy - by * cx) * nz
            self.indices += [first + a, first + c, first + b] if turn > 0 else [first + a, first + b, first + c]


class Model(dict):
    """Netz aus mehreren Flächen, Schlüssel ist das Material. Leere Flächen fallen beim Schreiben weg."""

    def __missing__(self, material):
        self[material] = Mesh()
        return self[material]

    @property
    def triangles(self):
        return sum(m.triangles for m in self.values())

    @property
    def surfaces(self):
        return sum(1 for m in self.values() if m.indices)

    @property
    def heights(self):
        return [p[1] for m in self.values() for p in m.positions]

    def write(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        used = {k: m for k, m in self.items() if m.indices}
        head = json.dumps({"surfaces": [{"material": k, "vertices": len(m.positions), "indices": len(m.indices), "uv": any(uv != (0.0, 0.0) for uv in m.uvs)}
                                        for k, m in used.items()]}, separators=(",", ":")).encode("ascii")
        head += b" " * (-len(head) % 4)
        with open(path, "wb") as out:
            out.write(b"TVM2" + struct.pack("<I", len(head)) + head)
            for m in used.values():
                out.write(np.asarray(m.positions, dtype="<f4").tobytes())
                out.write(np.asarray(m.normals, dtype="<f4").tobytes())
                if any(uv != (0.0, 0.0) for uv in m.uvs):
                    out.write(np.asarray(m.uvs, dtype="<f4").tobytes())
                colors = np.full((len(m.colors), 4), 255, np.uint8)
                colors[:, :3] = m.colors
                out.write(colors.tobytes())
                out.write(np.asarray(m.indices, dtype="<i4").tobytes())


def read(path):
    """[(Material, Positionen, Normalen, Dreiecke)] einer Datei."""
    raw = path.read_bytes()
    assert raw[:4] == b"TVM2"
    size, = struct.unpack_from("<I", raw, 4)
    at, out = 8 + size, []
    for s in json.loads(raw[8:at])["surfaces"]:
        n = s["vertices"]
        positions = np.frombuffer(raw, "<f4", n * 3, at).reshape(-1, 3)
        normals = np.frombuffer(raw, "<f4", n * 3, at + n * 12).reshape(-1, 3)
        at += n * (36 if s["uv"] else 28)
        out.append((s["material"], positions, normals, np.frombuffer(raw, "<i4", s["indices"], at).reshape(-1, 3)))
        at += s["indices"] * 4
    assert at == len(raw)
    return out
