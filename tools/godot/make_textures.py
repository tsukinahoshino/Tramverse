#!/usr/bin/env python3
"""Erzeugt die PBR-Texturen der App: kachelbar, gerechnet, keine Fotos.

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


def asphalt(rng):
    base = noise(rng, 1.6)
    stones = blur(rng.random((SIZE, SIZE)).astype(np.float32), 0.8)
    stones = (stones - stones.mean()) / stones.std()
    colour = tint(0.9 + 0.2 * base, (80, 80, 83)) + tint(np.clip(stones - 1.1, 0, 2), (34, 33, 30)) - tint(np.clip(-stones - 1.3, 0, 2), (20, 20, 20))
    height = 0.55 + 0.06 * stones + 0.10 * base
    rough = 0.86 - 0.08 * np.clip(stones - 1.0, 0, 2) + 0.05 * (base - 0.5)
    return colour, height, rough, 6.0


def cobble(rng):
    edge, number = voronoi(rng, 16, 0.22)
    grain = noise(rng, 1.0)
    shade = rng.uniform(0.80, 1.16, number.max() + 1).astype(np.float32)[number]
    warm = rng.uniform(-1.0, 1.0, number.max() + 1).astype(np.float32)[number]
    stone = np.clip((edge - 0.05) / 0.11, 0.0, 1.0)
    colour = tint(shade * (0.86 + 0.28 * grain), (122, 115, 108)) + tint(warm, (9, 2, -6))
    joint = tint(0.85 + 0.3 * grain, (62, 56, 49))
    colour = colour * stone[:, :, None] + joint * (1.0 - stone[:, :, None])
    height = np.where(stone > 0, 0.35 + 0.5 * np.sqrt(np.clip(edge * 2.6, 0, 1)) + 0.10 * grain, 0.18 + 0.08 * grain)
    rough = np.where(stone > 0.5, 0.62 + 0.18 * grain, 0.95)
    return colour, blur(height.astype(np.float32), 1.0), rough, 16.0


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


def concrete(rng):
    large, fine = noise(rng, 2.2), noise(rng, 0.6)
    pores = (blur(rng.random((SIZE, SIZE)).astype(np.float32), 1.0) < 0.36).astype(np.float32)
    colour = tint(0.90 + 0.18 * large + 0.06 * (fine - 0.5) - 0.18 * pores, (156, 154, 149))
    height = 0.6 + 0.08 * fine - 0.25 * pores
    rough = 0.80 + 0.12 * (large - 0.5)
    return colour, height.astype(np.float32), rough, 4.0


def ballast(rng):
    edge, number = voronoi(rng, 30, 0.45)
    edge2, number2 = voronoi(rng, 22, 0.48)
    grain = noise(rng, 0.8)
    top = edge2 > edge * 1.25
    shade = np.where(top, rng.uniform(0.7, 1.25, number2.max() + 1)[number2], rng.uniform(0.55, 1.1, number.max() + 1)[number]).astype(np.float32)
    warm = rng.uniform(-1.0, 1.0, number.max() + 1).astype(np.float32)[number]
    lift = np.where(top, 0.35 + 0.65 * np.clip(edge2 * 2.2, 0, 1), 0.05 + 0.55 * np.clip(edge * 2.2, 0, 1)).astype(np.float32)
    colour = tint(shade * (0.55 + 0.5 * lift) * (0.85 + 0.3 * grain), (128, 120, 110)) + tint(warm, (12, 4, -4))
    return colour, lift + 0.08 * grain, np.full((SIZE, SIZE), 0.92, np.float32), 18.0


def grass(rng):
    large, mid = noise(rng, 2.0), noise(rng, 1.2)
    colour = tint(0.75 + 0.5 * mid, (64, 86, 40)) * (1.0 - large[:, :, None]) + tint(0.75 + 0.5 * mid, (96, 112, 52)) * large[:, :, None]
    colour = np.clip(colour, 0, 255).astype(np.uint8).copy()
    height = (0.2 * mid).astype(np.float32).copy()
    greens = ((58, 92, 36), (84, 124, 46), (112, 140, 62), (132, 138, 76), (70, 104, 40))
    for i in range(9000):                                   # Halme, am Rand auf der Gegenseite fortgesetzt
        x, y = rng.uniform(0, SIZE, 2)
        angle, long = rng.uniform(0, 2 * np.pi), rng.uniform(5, 13)
        x2, y2 = x + long * np.cos(angle), y + long * np.sin(angle)
        shade = tuple(int(v * rng.uniform(0.85, 1.15)) for v in greens[i % len(greens)])
        level = float(0.35 + 0.65 * i / 9000)
        for ox in (-SIZE, 0, SIZE):
            for oy in (-SIZE, 0, SIZE):
                if min(x, x2) + ox < SIZE and max(x, x2) + ox > 0 and min(y, y2) + oy < SIZE and max(y, y2) + oy > 0:
                    a, b = (int((x + ox) * 8), int((y + oy) * 8)), (int((x2 + ox) * 8), int((y2 + oy) * 8))
                    cv2.line(colour, a, b, shade, 1, cv2.LINE_AA, 3)
                    cv2.line(height, a, b, level, 1, cv2.LINE_8, 3)
    rough = np.full((SIZE, SIZE), 0.95, np.float32)
    return colour.astype(np.float32), blur(height, 0.7), rough, 7.0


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


def plaster(rng):
    large, fine = noise(rng, 2.0), noise(rng, 0.4)
    colour = tint(0.93 + 0.07 * large + 0.05 * (fine - 0.5), (236, 236, 234))
    height = 0.5 + 0.35 * fine + 0.1 * large
    rough = 0.90 + 0.06 * (fine - 0.5)
    return colour, height.astype(np.float32), rough, 3.5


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


MATERIALS = {"asphalt": asphalt, "kopfstein": cobble, "gehweg": paving, "beton": concrete, "schotter": ballast, "rasen": grass,
             "klinker": brick, "putz": plaster, "platte": panel}


def main(target):
    target.mkdir(parents=True, exist_ok=True)
    for seed, (name, make) in enumerate(MATERIALS.items()):
        colour, height, rough, strength = make(np.random.default_rng(1000 + seed))
        write(target, name, colour, np.asarray(height, np.float32), np.broadcast_to(np.asarray(rough, np.float32), (SIZE, SIZE)), strength)
        print(name)


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "game/systems/rendering/materials/textures")
