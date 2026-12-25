#!/usr/bin/env python3
"""Misst die Querabweichung der Gleisachsen von den Schienen im amtlichen Luftbild (DOP20).

Quer zum Gleis wird über je 30 m gemittelt und nach zwei hellen oder dunklen Linien im Abstand der Spurweite gesucht.
Aufruf: gleislage_messen.py <mosaik.png> <ost_links> <nord_oben> <pixel_je_m> <gleise.osm.json | track.json> [<package.json>]
Mit track.json und package.json einer Paketquelle misst das Skript die geglättete Achse, die das Spiel benutzt.
"""
import json
import pathlib
import sys

import cv2
import numpy as np
from pyproj import Transformer

GAUGE_M, WINDOW_M, STEP_M, SEARCH_M, FINE_M = 1.0, 30.0, 8.0, 1.6, 0.05

image, east0, north0, scale, osm = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
grey = cv2.cvtColor(cv2.imread(image), cv2.COLOR_BGR2GRAY).astype(np.float32)
to_grid = Transformer.from_crs("EPSG:4326", "EPSG:25833", always_xy=True)
data = json.load(open(osm, encoding="utf-8"))
if "segments" in data:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[3] / "tools"))
    from tramverse import geometry as geo
    origin = json.load(open(sys.argv[6], encoding="utf-8"))["spatial"]["origin"]
    start = {n["id"]: n["position"] for n in data["nodes"]}
    lines = {}
    for s in data["segments"]:
        at = np.arange(0.0, geo.alignment_length(s["alignment"]), 1.0)
        if len(at) > 3:
            lines[s["id"]] = np.array([geo.sample(tuple(start[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], float(a))[:2] for a in at]) + (origin["easting_m"], origin["northing_m"])
else:
    nodes = {e["id"]: to_grid.transform(e["lon"], e["lat"]) for e in data["elements"] if e["type"] == "node"}
    lines = {e["id"]: np.array([nodes[n] for n in e["nodes"]]) for e in data["elements"] if e["type"] == "way" and e["tags"].get("railway") == "tram"}
offsets = np.arange(-3.5, 3.5 + FINE_M / 2, FINE_M)
found, windows = [], 0
for key, line in lines.items():
    legs = np.hypot(*np.diff(line, axis=0).T)
    at = np.concatenate(([0], np.cumsum(legs)))
    for begin in np.arange(0, at[-1] - WINDOW_M, STEP_M):
        s = np.arange(begin, begin + WINDOW_M, 0.25)
        k = np.clip(np.searchsorted(at, s, "right") - 1, 0, len(legs) - 1)
        t = (s - at[k]) / legs[k]
        points = line[k] + (line[k + 1] - line[k]) * t[:, None]
        along = (line[k + 1] - line[k]) / legs[k][:, None]
        normal = np.stack((-along[:, 1], along[:, 0]), axis=1)
        grid = points[:, None] + normal[:, None] * offsets[None, :, None]
        x = ((grid[..., 0] - east0) * scale - 0.5).astype(np.float32)
        y = ((north0 - grid[..., 1]) * scale - 0.5).astype(np.float32)
        if x.min() < 2 or y.min() < 2 or x.max() > grey.shape[1] - 3 or y.max() > grey.shape[0] - 3:
            continue
        windows += 1
        profile = np.median(cv2.remap(grey, x, y, cv2.INTER_LINEAR), axis=0)
        profile -= cv2.GaussianBlur(profile[None], (0, 0), 0.45 / FINE_M)[0]
        profile = cv2.GaussianBlur(profile[None], (0, 0), 0.08 / FINE_M)[0]
        half = int(round(GAUGE_M / 2 / FINE_M))
        middle = np.arange(int((3.5 - SEARCH_M) / FINE_M), int((3.5 + SEARCH_M) / FINE_M) + 1)
        pair = np.minimum(np.abs(profile[middle - half]), np.abs(profile[middle + half])) * (np.sign(profile[middle - half]) == np.sign(profile[middle + half]))
        best = int(np.argmax(pair))
        others = np.abs(offsets[middle] - offsets[middle][best]) > 0.3
        if pair[best] > 4.0 and pair[best] > 1.5 * pair[others].max():   # nur eindeutige Schienenpaare zählen
            found.append((key, float(begin), float(offsets[middle][best])))
values = np.array([f[2] for f in found])
print(json.dumps({
    "fenster_geprueft": windows, "fenster_mit_eindeutigem_schienenpaar": len(values),
    "median_m": round(float(np.median(values)), 2), "median_betrag_m": round(float(np.median(np.abs(values))), 2),
    "anteil_unter_0_3_m": round(float(np.mean(np.abs(values) <= 0.3)), 2), "anteil_unter_0_5_m": round(float(np.mean(np.abs(values) <= 0.5)), 2),
    "95_prozent_unter_m": round(float(np.percentile(np.abs(values), 95)), 2)}, indent=1))
