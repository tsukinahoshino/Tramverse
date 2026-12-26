#!/usr/bin/env python3
"""Setzt Fototexturen von ambientCG (CC0) in das Format der App um und baut Blattwerk für Bäume und Gras.

python3 tools/godot/photo_textures.py <Ordner mit den ZIP-Dateien> [Zielordner]

Die Quelldateien liegen nicht im Projekt: https://ambientcg.com/get?file=<Name>_1K-JPG.zip, bei LeafSet024 _1K-PNG.zip,
abgelegt als <Name>.zip. Das Format von _farbe und _relief beschreibt make_textures.py. Jede Farbe wird auf die mittlere
Helligkeit der gerechneten Vorlage gebracht, darauf sind die Shader abgestimmt.
"""
import sys
import zipfile
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
TARGET = ROOT / "game/systems/rendering/materials/textures"
# Name -> Quelle, mittlere Helligkeit (linear), Farbsättigung, Seitenlänge
MATERIALS = {
    "asphalt": ("Asphalt031", 0.105, 1.0, 1024),
    "kopfstein": ("PavingStones119", 0.16, 0.7, 1024),
    "beton": ("Concrete034", 0.33, 1.0, 512),
    "schotter": ("Gravel022", 0.135, 0.75, 1024),
    "rasen": ("Grass004", 0.085, 0.85, 1024),
    "putz": ("Plaster001", 0.62, 0.6, 512),
    "rinde": ("Bark012", 0.11, 0.6, 512),
}


def write(path, picture):
    cv2.imwrite(str(path), np.round(np.clip(picture, 0.0, 1.0) * 255.0).astype(np.uint8), [cv2.IMWRITE_WEBP_QUALITY, 90])


def linear(srgb):
    return np.where(srgb <= 0.04045, srgb / 12.92, ((srgb + 0.055) / 1.055) ** 2.4)


def coded(value):
    value = np.clip(value, 0.0, 1.0)
    return np.where(value <= 0.0031308, value * 12.92, 1.055 * value ** (1 / 2.4) - 0.055)


def picture(folder, name, kind):
    """Bild aus dem Archiv als 0..1 in BGR(A) oder None."""
    with zipfile.ZipFile(folder / f"{name}.zip") as archive:
        for entry in archive.namelist():
            if entry.rsplit(".", 1)[0].endswith(f"_{kind}") and entry.lower().endswith((".jpg", ".png")):
                data = cv2.imdecode(np.frombuffer(archive.read(entry), np.uint8), cv2.IMREAD_COLOR)
                return data.astype(np.float32) / 255.0
    return None


def material(folder, target, name, source, brightness, saturation, size):
    colour = cv2.resize(linear(picture(folder, source, "Color")), (size, size), interpolation=cv2.INTER_AREA)
    grey = colour @ np.array((0.0722, 0.7152, 0.2126), np.float32)
    colour = grey[..., None] + (colour - grey[..., None]) * saturation
    colour *= brightness / grey.mean()
    normal = cv2.resize(picture(folder, source, "NormalDX"), (size, size), interpolation=cv2.INTER_AREA)
    rough = cv2.resize(picture(folder, source, "Roughness")[..., 0], (size, size), interpolation=cv2.INTER_AREA)
    shade = picture(folder, source, "AmbientOcclusion")
    shade = np.ones((size, size), np.float32) if shade is None else cv2.resize(shade[..., 0], (size, size), interpolation=cv2.INTER_AREA)
    relief = np.dstack((rough, normal[..., 1], normal[..., 2], shade))           # B Rauheit, G und R Normale, A Verschattung
    write(target / f"{name}_farbe.webp", coded(colour))
    write(target / f"{name}_relief.webp", relief)


def paste(sheet, leaf, x, y, turn, size, shade):
    """Ein Blatt mit Deckkraft auf das Blatt sheet legen."""
    n = leaf.shape[0]
    move = cv2.getRotationMatrix2D((n / 2, n / 2), turn, size / n)
    move[:, 2] += (x - n / 2, y - n / 2)
    layer = cv2.warpAffine(leaf, move, sheet.shape[1::-1], flags=cv2.INTER_AREA)
    cover = layer[..., 3:]
    sheet[..., :3] = sheet[..., :3] * (1 - cover) + layer[..., :3] * shade * cover
    sheet[..., 3:] = np.maximum(sheet[..., 3:], cover)


def foliage(folder, target):
    """laub.webp: ein Zweigbüschel aus einzelnen Blättern. halme.webp: ein Grasbüschel, gezeichnet."""
    rng = np.random.default_rng(5)
    colour, cover = picture(folder, "LeafSet024", "Color"), picture(folder, "LeafSet024", "Opacity")[..., :1]
    third = colour.shape[0] // 3
    leaves = [np.dstack((colour * cover, cover))[r * third:(r + 1) * third, c * third:(c + 1) * third] for r in range(3) for c in range(3)]
    size = 512
    sheet = np.zeros((size, size, 4), np.float32)
    for i in range(430):
        reach = size * 0.44 * np.sqrt(rng.random())
        way = rng.random() * 2 * np.pi
        lumps = 0.80 + 0.2 * np.sin(way * 5 + 1.3)
        leaf = leaves[rng.integers(9)].copy()
        paste(sheet, leaf, size / 2 + np.cos(way) * reach * lumps, size / 2 + np.sin(way) * reach * lumps, rng.uniform(0, 360),
              rng.uniform(30, 50), 0.40 + 0.5 * i / 430 + rng.uniform(-0.08, 0.08))
    save(target / "laub.webp", sheet)
    sheet = np.zeros((256, 256, 4), np.float32)
    for i in range(70):
        foot, lean, high = rng.uniform(50, 206), rng.uniform(-60, 60), rng.uniform(90, 240)
        t = np.linspace(0, 1, 14)
        x, y = foot + lean * t ** 2, 255 - high * t
        wide = 4.2 * (1 - t ** 1.6) + 0.6
        ring = np.concatenate((np.stack((x - wide / 2, y), 1), np.stack((x + wide / 2, y), 1)[::-1]))
        tone = rng.uniform(0.55, 1.0) * np.array((0.20, 0.44, 0.34)) + rng.uniform(0, 0.10)
        cv2.fillPoly(sheet, [np.round(ring * 16).astype(np.int32)], (*map(float, tone), 1.0), cv2.LINE_AA, 4)
    save(target / "halme.webp", sheet)


def save(path, sheet):
    """Farbe unter den durchsichtigen Rand ziehen, sonst entstehen dunkle Säume."""
    cover = sheet[..., 3:]
    colour = np.where(cover > 0.05, sheet[..., :3] / np.maximum(cover, 0.05), 0.0).astype(np.float32)
    known = (cover > 0.3).astype(np.float32)
    wide, weight = colour * known, known[..., 0]
    for sigma in (3, 9, 27, 81):
        soft = cv2.GaussianBlur(wide, (0, 0), sigma) / np.maximum(cv2.GaussianBlur(weight, (0, 0), sigma), 1e-4)[..., None]
        reach = cv2.GaussianBlur(weight, (0, 0), sigma) > 0.02
        fresh = reach & (known[..., 0] < 0.5)
        colour[fresh] = soft[fresh]
        known[fresh] = 1.0
    write(path, np.dstack((colour, sheet[..., 3])))


def main(folder, target):
    for name, (source, brightness, saturation, size) in MATERIALS.items():
        material(folder, target, name, source, brightness, saturation, size)
    foliage(folder, target)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]) if len(sys.argv) > 2 else TARGET)
