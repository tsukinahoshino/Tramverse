#!/usr/bin/env python3
"""Erzeugt gerechnete, kachelbare PBR-Texturen der App: Gehweg, Klinker und Platte. Fotos: photo_textures.py.

python3 tools/godot/make_textures.py [Zielordner]

Je Material zwei Bilder mit 512 Punkten: <name>_farbe.png (Grundfarbe, sRGB) und <name>_relief.png
(R und G Normale in x und y, B Rauheit, A Verschattung). Fester Zufallskeim, gleiche Ausgabe bei jedem Lauf.
Die Maße je Kachel stehen in game/systems/rendering/surfaces.gd.
"""
import sys
from pathlib import Path

import cv2
import numpy as np

SIZE = 512
ROOT = Path(__file__).resolve().parents[2]


def noise(rng, beta, size=SIZE):
    """Kachelbares Rauschen 0..1, Spektrum 1/f^beta (periodisch, weil über die Fourier-Transformierte erzeugt)."""
    fy, fx = np.meshgrid(np.fft.fftfreq(size), np.fft.fftfreq(size), indexing="ij")
    f = np.hypot(fx, fy)
    f[0, 0] = 1.0
    spectrum = np.fft.fft2(rng.standard_normal((size, size))) / f ** beta
    spectrum[0, 0] = 0.0
    out = np.real(np.fft.ifft2(spectrum))
    return ((out - out.min()) / (out.max() - out.min())).astype(np.float32)


def blur(image, sigma):
    pad = int(3 * sigma) + 1
    wide = np.pad(image, pad, mode="wrap")
    return cv2.GaussianBlur(wide, (0, 0), sigma)[pad:-pad, pad:-pad]


def voronoi(rng, cells, jitter=0.42):
    """Zellen auf einem Torus: (Abstand zur Fuge 0..1, Zellnummer). Für Pflaster und Schotter."""
    step = SIZE / cells
    centre = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells)), axis=-1) + 0.5 + rng.uniform(-jitter, jitter, (cells, cells, 2))) * step
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    cx, cy = (x // step).astype(int), (y // step).astype(int)
    first = np.full((SIZE, SIZE), np.inf, np.float32)
    second = np.full((SIZE, SIZE), np.inf, np.float32)
    number = np.zeros((SIZE, SIZE), np.int32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ix, iy = (cx + dx) % cells, (cy + dy) % cells
            px = centre[iy, ix, 0] + np.where(cx + dx < 0, -SIZE, np.where(cx + dx >= cells, SIZE, 0))
            py = centre[iy, ix, 1] + np.where(cy + dy < 0, -SIZE, np.where(cy + dy >= cells, SIZE, 0))
            d = np.hypot(x - px, y - py).astype(np.float32)
            closer = d < first
            second = np.where(closer, first, np.minimum(second, d))
            number = np.where(closer, iy * cells + ix, number)
            first = np.where(closer, d, first)
    edge = np.clip((second - first) / step, 0.0, 1.0)
    return edge, number


def write(folder, name, colour, height, rough, strength):
    """colour (n,n,3) RGB 0..255, height 0..1, rough 0..1; strength übersetzt Höhe in Neigung (in Bildpunkten)."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    length = np.sqrt(dx * dx + dy * dy + 1.0)
    nx, ny = -dx / length, -dy / length            # y zeigt im Bild nach unten
    occlusion = np.clip(1.0 - 2.2 * np.maximum(blur(height, 9.0) - height, 0.0), 0.35, 1.0)
    relief = np.dstack((nx * 0.5 + 0.5, ny * 0.5 + 0.5, np.clip(rough, 0.0, 1.0), occlusion))
    relief = np.round(relief * 255.0).astype(np.uint8)
    cv2.imwrite(str(folder / f"{name}_relief.png"), relief[:, :, [2, 1, 0, 3]])
    cv2.imwrite(str(folder / f"{name}_farbe.png"), np.clip(np.round(colour), 0, 255).astype(np.uint8)[:, :, ::-1])


def tint(value, rgb):
    return value[:, :, None] * np.array(rgb, np.float32)


def paving(rng):
    cells, step = 6, SIZE / 6
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    row = (y // step).astype(int)
    shifted = (x + (row % 2) * step / 2) % SIZE
    column = (shifted // step).astype(int)
    edge = np.minimum(np.minimum(shifted % step, step - shifted % step), np.minimum(y % step, step - y % step))
    slab = np.clip((edge - 1.2) / 1.5, 0.0, 1.0)
    grain = noise(rng, 1.2)
    shade = rng.uniform(0.92, 1.06, (cells, cells)).astype(np.float32)[row, column]
    colour = tint(shade * (0.9 + 0.2 * grain), (152, 148, 142))
    colour = colour * slab[:, :, None] + tint(0.9 + 0.2 * grain, (88, 84, 78)) * (1.0 - slab[:, :, None])
    height = 0.2 + 0.6 * slab + 0.08 * grain
    rough = np.where(slab > 0.5, 0.78 + 0.1 * grain, 0.95)
    return colour, height.astype(np.float32), rough, 9.0


def brick(rng):
    """Normalformat 24 × 7,1 cm mit 1 cm Fuge im Läuferverband, Kachel 1,5 m."""
    columns, rows = 6, 18
    wide, high = SIZE / columns, SIZE / rows
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    row = (y // high).astype(int)
    shifted = (x + (row % 2) * wide / 2) % SIZE
    column = (shifted // wide).astype(int)
    edge = np.minimum(np.minimum(shifted % wide, wide - shifted % wide), np.minimum(y % high, high - y % high))
    body = np.clip((edge - 1.4) / 1.4, 0.0, 1.0)
    grain = noise(rng, 0.9)
    shade = rng.uniform(0.82, 1.14, (rows, columns)).astype(np.float32)[row, column]
    dark = (rng.random((rows, columns)) < 0.14).astype(np.float32)[row, column]     # einzelne schärfer gebrannte Steine
    colour = tint(shade * (0.88 + 0.24 * grain), (152, 76, 56)) * (1.0 - 0.3 * dark[:, :, None])
    mortar = tint(0.9 + 0.2 * grain, (176, 168, 156))
    colour = colour * body[:, :, None] + mortar * (1.0 - body[:, :, None])
    height = 0.25 + 0.55 * body + 0.10 * grain
    rough = np.where(body > 0.5, 0.72 + 0.12 * grain - 0.2 * dark, 0.95)
    return colour, height.astype(np.float32), rough, 10.0


def panel(rng):
    """Waschbeton der Plattenbauten: helle Kiesel in Zement. Die Fugen zeichnet der Fassadenshader."""
    edge, number = voronoi(rng, 64, 0.45)
    large = noise(rng, 2.0)
    shade = rng.uniform(0.75, 1.2, number.max() + 1).astype(np.float32)[number]
    pebble = np.clip(edge * 3.0, 0, 1)
    colour = tint(0.92 + 0.16 * large, (184, 180, 170)) * (1.0 - pebble[:, :, None] * 0.7) + tint(shade, (186, 180, 168)) * pebble[:, :, None] * 0.7
    height = 0.3 + 0.5 * pebble
    rough = 0.82 + 0.1 * (large - 0.5)
    return colour, blur(height.astype(np.float32), 0.6), rough, 4.0


# Name -> Zufallskeim und Bauplan. Asphalt, Pflaster, Beton, Schotter, Rasen und Putz kommen aus photo_textures.py.
MATERIALS = {"gehweg": (1002, paving), "klinker": (1006, brick), "platte": (1008, panel)}


def main(target):
    target.mkdir(parents=True, exist_ok=True)
    for name, (seed, make) in MATERIALS.items():
        colour, height, rough, strength = make(np.random.default_rng(seed))
        write(target, name, colour, np.asarray(height, np.float32), np.broadcast_to(np.asarray(rough, np.float32), (SIZE, SIZE)), strength)
        print(name)


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "game/systems/rendering/materials/textures")
