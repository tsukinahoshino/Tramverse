#!/usr/bin/env python3
"""Zeichnet Gebäudegrundrisse aus der amtlichen Gebäudekarte (ALKIS-WMS, Bild) nach und schreibt CityJSON.

Die Karte liefert Grundriss und grobe Nutzung über die Füllfarbe, aber keine Höhen. Die Höhen hier sind pauschal angenommen.
Das Ergebnis ist ein Platzhalter, bis die LoD2-Gebäude der LGB eingelesen sind.

Aufruf: nachzeichnen.py <Ordner mit <Ost>_<Nord>.png> <Ziel.city.json>
Bilder: je 416 m Kantenlänge, WMS https://isk.geobasis-bb.de/ows/alkis_wms, Ebene adv_alkis_gebaeude, Stil Farbe.
"""
import json
import pathlib
import sys

import cv2
import numpy as np

METRES, PIXELS, LEFT_PX = 416.0, 1096, 4.4     # Kantenlänge, Bildgröße, leerer Rand links im Bild
SCALE = METRES / PIXELS
GROUND_M = 30.0                                 # wie der Höhenbezug des Pakets: Gelände eben angenommen
# Füllfarbe (BGR): Bezeichnung, angenommene Höhe, angenommene Höhe kleiner Anbauten
KINDS = [((178, 178, 178), "Wohngebäude laut Karte", 11.0, 4.0), ((229, 229, 229), "Wirtschafts- oder Nebengebäude laut Karte", 4.5, 3.0),
         ((127, 132, 244), "öffentliches Gebäude laut Karte", 12.0, 5.0)]

folder, target = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
tiles = {tuple(map(int, p.stem.split("_"))): cv2.imread(str(p)) for p in sorted(folder.glob("*.png"))}
west, south = min(e for e, _ in tiles), min(n for _, n in tiles)
east, north = max(e for e, _ in tiles) + METRES, max(n for _, n in tiles) + METRES
mosaic = np.full((round((north - south) / SCALE), round((east - west) / SCALE), 3), 255, np.uint8)
for (e, n), image in tiles.items():
    x, y = round((e - west) / SCALE), round((north - n - METRES) / SCALE)
    part = image[:, int(LEFT_PX) + 1:]
    height, width = min(part.shape[0], mosaic.shape[0] - y), min(part.shape[1], mosaic.shape[1] - x - 1)
    mosaic[y:y + height, x + 1:x + 1 + width] = part[:height, :width]
for border in sorted({round((e - west) / SCALE) for e, _ in tiles} - {0}):   # am rechten Bildrand fehlen knapp fünf Spalten
    first = border + 1 - (int(LEFT_PX) + 1)
    mosaic[:, first:first + 3] = mosaic[:, first - 1:first]
    mosaic[:, first + 3:border + 1] = mosaic[:, border + 1:border + 2]
SHIFT_PX = int(LEFT_PX) + 1 - LEFT_PX - 1

vertices, index, objects = [], {}, {}


def vertex(x, y, z):
    key = (round(x * 100), round(y * 100), round(z * 100))
    if key not in index:
        index[key] = len(vertices)
        vertices.append(key)
    return index[key]


kernel = np.ones((3, 3), np.uint8)
for colour, label, height, small in KINDS:
    mask = (np.abs(mosaic.astype(int) - colour).max(axis=2) <= 14).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(mask, connectivity=4)
    for i in range(1, count):
        x, y, w, h, area = stats[i]
        if area * SCALE ** 2 < 10.0:
            continue
        part = np.zeros((h + 12, w + 12), np.uint8)
        part[6:-6, 6:-6] = labels[y:y + h, x:x + w] == i
        part = cv2.morphologyEx(part, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))   # Hausnummern
        part = cv2.dilate(part, kernel)                                              # halbe Umrisslinie
        contours = sorted(cv2.findContours(part, cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)[0], key=cv2.contourArea, reverse=True)
        rings = []
        for contour in contours:                 # zuerst der Umriss, dann Innenhöfe
            outline = cv2.approxPolyDP(contour, 1.5, True)[:, 0, :].astype(float)
            if len(outline) < 3 or cv2.contourArea(outline.astype(np.float32)) * SCALE ** 2 < (30.0 if rings else 12.0):
                break
            ring = np.stack((west + (outline[:, 0] - 6 + x + 0.5 + SHIFT_PX) * SCALE, north - (outline[:, 1] - 6 + y + 0.5) * SCALE), axis=1)
            signed = float(np.dot(ring[:, 0], np.roll(ring[:, 1], -1)) - np.dot(np.roll(ring[:, 0], -1), ring[:, 1])) / 2
            rings.append((ring if (signed > 0) == (not rings) else ring[::-1], abs(signed)))
        if not rings:
            continue
        top = GROUND_M + (height if rings[0][1] >= 45.0 else small)
        low = [[vertex(*p, GROUND_M) for p in ring] for ring, _ in rings]
        high = [[vertex(*p, top) for p in ring] for ring, _ in rings]
        if min(len(set(r)) for r in low) < 3:
            continue
        walls = [[[a[k], a[(k + 1) % len(a)], b[(k + 1) % len(a)], b[k]]] for a, b in zip(low, high) for k in range(len(a))]
        centre = rings[0][0].mean(axis=0)
        objects[f"karte-{centre[0]:.0f}-{centre[1]:.0f}-{len(objects)}"] = {
            "type": "Building", "attributes": {"function": label, "measuredHeight": round(top - GROUND_M, 1)},
            "geometry": [{"type": "MultiSurface", "lod": "1", "boundaries": [[r[::-1] for r in low], high, *walls],
                          "semantics": {"surfaces": [{"type": "GroundSurface"}, {"type": "RoofSurface"}, {"type": "WallSurface"}],
                                        "values": [0, 1] + [2] * len(walls)}}]}

target.write_text(json.dumps({
    "type": "CityJSON", "version": "2.0", "metadata": {"referenceSystem": "https://www.opengis.net/def/crs/EPSG/0/25833"},
    "transform": {"scale": [0.01, 0.01, 0.01], "translate": [0, 0, 0]}, "CityObjects": objects, "vertices": vertices}, ensure_ascii=False) + "\n", encoding="utf-8")
print(f"{len(objects)} Grundrisse, {len(vertices)} Punkte, {target.stat().st_size // 1024} KB")
if len(sys.argv) > 3:    # Prüfbild: nachgezeichnete Umrisse rot über der Karte
    for item in objects.values():
        for outline in item["geometry"][0]["boundaries"][1]:
            ring = np.array([vertices[v][:2] for v in outline]) / 100
            pixels = np.stack(((ring[:, 0] - west) / SCALE - 0.5 - SHIFT_PX, (north - ring[:, 1]) / SCALE - 0.5), axis=1)
            cv2.polylines(mosaic, [np.round(pixels).astype(int)], True, (0, 0, 220), 1)
    cv2.imwrite(sys.argv[3], mosaic)
