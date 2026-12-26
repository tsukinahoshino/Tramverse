"""Digitales Geländemodell aus GeoTIFF- oder XYZ-Kacheln als ein Raster."""
import io

import numpy as np
import tifffile

from .common import GeoImportError, members
from .crs import strip_zone_prefix


class Tile:
    def __init__(self, values, x0, y0, step, crs):
        self.values = values      # Zeile 0 liegt im Norden
        self.x0, self.y0 = x0, y0  # Mitte der Zelle links oben
        self.step = step
        self.crs = crs


def read_geotiff(stream, crs, name):
    with tifffile.TiffFile(io.BytesIO(stream.read())) as tif:
        page = tif.pages[0]
        tags = page.tags
        if 33550 not in tags or 33922 not in tags:
            raise GeoImportError(f"{name}: GeoTIFF ohne Lageangaben (ModelPixelScale/ModelTiepoint)")
        sx, sy = tags[33550].value[0], tags[33550].value[1]
        i, j, _, x, y, _ = tags[33922].value[:6]
        if abs(sx - sy) > 1e-9:
            raise GeoImportError(f"{name}: Rasterzellen sind nicht quadratisch")
        point = False
        found = None
        if 34735 in tags:
            keys = tags[34735].value
            for k in range(4, len(keys), 4):
                if keys[k] == 1025:
                    point = keys[k + 3] == 2
                if keys[k] == 3072 and keys[k + 1] == 0:
                    found = f"EPSG:{keys[k + 3]}"
        if found and crs and found != crs:
            raise GeoImportError(f"{name}: Datei sagt {found}, die Quelle ist als {crs} beschrieben")
        values = np.array(page.asarray(), dtype=np.float32)
        if values.ndim != 2:
            raise GeoImportError(f"{name}: erwartet wird ein Höhenraster mit einem Kanal")
        if 42113 in tags:
            nodata = float(str(tags[42113].value).strip("\x00 "))
            values[values == np.float32(nodata)] = np.nan
    values[values <= -9000] = np.nan
    shift = 0.0 if point else 0.5
    return Tile(values, x + (shift - i) * sx, y - (shift - j) * sy, sx, found or crs)


def read_xyz(stream, crs, name, report):
    data = np.loadtxt(io.TextIOWrapper(stream, encoding="ascii", errors="strict"), ndmin=2)
    if data.shape[1] < 3 or len(data) < 4:
        raise GeoImportError(f"{name}: erwartet werden Zeilen mit Ost Nord Höhe")
    data = strip_zone_prefix(data[:, :3].copy(), report, name)
    xs, ys = np.unique(data[:, 0]), np.unique(data[:, 1])
    if len(xs) < 2 or len(ys) < 2:
        raise GeoImportError(f"{name}: kein Raster")
    step = float(min(np.diff(xs).min(), np.diff(ys).min()))
    col = (data[:, 0] - xs[0]) / step
    row = (ys[-1] - data[:, 1]) / step
    if np.abs(col - np.rint(col)).max() > 1e-6 or np.abs(row - np.rint(row)).max() > 1e-6:
        raise GeoImportError(f"{name}: Punkte liegen nicht auf einem regelmäßigen Gitter")
    col, row = np.rint(col).astype(int), np.rint(row).astype(int)
    values = np.full((row.max() + 1, col.max() + 1), np.nan, dtype=np.float32)
    z = data[:, 2].astype(np.float32)
    z[z <= -9000] = np.nan
    values[row, col] = z
    return Tile(values, float(xs[0]), float(ys[-1]), step, crs)


def read_tiles(path, crs, report):
    for name, stream in members(path, (".tif", ".tiff", ".xyz")):
        if name.lower().endswith(".xyz"):
            yield read_xyz(stream, crs, name, report)
        else:
            yield read_geotiff(stream, crs, name)


class Bridge:
    """Brückendeck als Viereck. Ecke 1 und 2 liegen am einen Widerlager, 3 und 4 am anderen, dort gilt das Gelände.

    Geländemodelle enden am Widerlager, die Höhe dazwischen ist gerade verbunden. Für Teile gebogener Brücken, die nicht am Widerlager
    enden, stehen die Höhen beider Enden in levels_m.
    """

    def __init__(self, name, corners, terrain, levels_m=None):
        self.name = name
        self.corners = np.array(corners, dtype=float)
        if self.corners.shape != (4, 2):
            raise GeoImportError(f"Brücke {name}: erwartet werden vier Ecken [Ost, Nord]")
        a, b, c, d = self.corners
        ring = np.array([a, b, c, d])
        turns = np.array([np.cross(np.append(ring[(i + 1) % 4] - ring[i], 0), np.append(ring[(i + 2) % 4] - ring[(i + 1) % 4], 0))[2] for i in range(4)])
        if not ((turns > 0).all() or (turns < 0).all()):
            raise GeoImportError(f"Brücke {name}: die Ecken bilden kein konvexes Viereck")
        self.levels = [float(v) for v in levels_m or []]
        if len(self.levels) == 2:
            return
        self.levels = []
        for p, q in ((a, b), (d, c)):
            line = p + (q - p) * np.linspace(0.1, 0.9, 9)[:, None]
            heights = terrain.sample(line[:, 0], line[:, 1])
            if np.isnan(heights).any():
                raise GeoImportError(f"Brücke {name}: am Widerlager fehlt das Gelände")
            self.levels.append(float(np.median(heights)))

    def place(self, along, across):
        """Punkt im Deck, beide Anteile von 0 bis 1. (Ost, Nord, Höhe)"""
        a, b, c, d = self.corners
        point = (a + (b - a) * across) * (1 - along) + (d + (c - d) * across) * along
        return point[0], point[1], self.levels[0] + (self.levels[1] - self.levels[0]) * along

    def sample(self, east, north):
        """Deckhöhe, NaN außerhalb."""
        points = np.stack([np.asarray(east, dtype=float), np.asarray(north, dtype=float)], axis=-1)
        a, b, c, d = self.corners
        cross = lambda p, q: (q[0] - p[0]) * (points[..., 1] - p[1]) - (q[1] - p[1]) * (points[..., 0] - p[0])
        sides = np.stack([cross(a, b), cross(b, c), cross(c, d), cross(d, a)])
        inside = (sides >= -1e-9).all(axis=0) | (sides <= 1e-9).all(axis=0)
        reach = lambda p, q: np.abs(cross(p, q)) / np.hypot(*(q - p))      # Abstände zu beiden Widerlagern
        near, far = reach(a, b), reach(c, d)
        share = near / np.maximum(near + far, 1e-9)
        return np.where(inside, self.levels[0] + (self.levels[1] - self.levels[0]) * share, np.nan)


class Terrain:
    """Mosaik aller Kacheln im Gitter der Quelle. Abgefragt wird in Koordinaten des Pakets."""

    MAX_CELLS = 120_000_000

    def __init__(self, tiles, projector):
        if not tiles:
            raise GeoImportError("Keine Geländekacheln")
        self.projector = projector
        self.crs, self.step = tiles[0].crs, tiles[0].step
        for t in tiles:
            if t.crs != self.crs or abs(t.step - self.step) > 1e-9:
                raise GeoImportError("Geländekacheln haben verschiedene Bezugssysteme oder Gitterweiten")
        self.x0 = min(t.x0 for t in tiles)
        self.y0 = max(t.y0 for t in tiles)
        x1 = max(t.x0 + (t.values.shape[1] - 1) * t.step for t in tiles)
        y1 = min(t.y0 - (t.values.shape[0] - 1) * t.step for t in tiles)
        cols, rows = int(round((x1 - self.x0) / self.step)) + 1, int(round((self.y0 - y1) / self.step)) + 1
        if rows * cols > self.MAX_CELLS:
            raise GeoImportError("Geländeausschnitt zu groß, bitte weniger Kacheln wählen")
        self.source_ids = []
        self.bridges = []
        self.values = np.full((rows, cols), np.nan, dtype=np.float32)
        for t in tiles:
            col, row = (t.x0 - self.x0) / self.step, (self.y0 - t.y0) / self.step
            if abs(col - round(col)) > 1e-6 or abs(row - round(row)) > 1e-6:
                raise GeoImportError("Geländekacheln liegen nicht im selben Gitter")
            col, row = int(round(col)), int(round(row))
            window = self.values[row:row + t.values.shape[0], col:col + t.values.shape[1]]
            window[:] = np.where(np.isnan(t.values), window, t.values)

    def deck(self, east, north):
        """Höhe des Brückendecks, NaN neben allen Brücken."""
        out = np.full(np.shape(east), np.nan)
        for bridge in self.bridges:
            out = np.fmax(out, bridge.sample(east, north))
        return out

    def rail_level(self, east, north):
        """Höhe, auf der ein Gleis liegt: auf Brücken das Deck, sonst das Gelände."""
        deck = self.deck(east, north)
        return np.where(np.isnan(deck), self.sample(east, north), deck)

    def sample(self, east, north):
        """Bilinear interpoliert. NaN, wo keine Daten sind. Am Rand zählt die äußerste Zelle bis zu eine halbe Zelle weit."""
        x, y = self.projector.from_target(self.crs, east, north)
        col, row = (np.asarray(x) - self.x0) / self.step, (self.y0 - np.asarray(y)) / self.step
        rows, cols = self.values.shape
        inside = (col >= -0.5 - 1e-6) & (col <= cols - 0.5 + 1e-6) & (row >= -0.5 - 1e-6) & (row <= rows - 0.5 + 1e-6)
        col, row = np.clip(col, 0, cols - 1), np.clip(row, 0, rows - 1)
        c0, r0 = np.minimum(col.astype(int), max(cols - 2, 0)), np.minimum(row.astype(int), max(rows - 2, 0))
        c1, r1 = np.minimum(c0 + 1, cols - 1), np.minimum(r0 + 1, rows - 1)
        fx, fy = col - c0, row - r0
        total = weight = 0.0
        for r, c, w in ((r0, c0, (1 - fx) * (1 - fy)), (r0, c1, fx * (1 - fy)), (r1, c0, (1 - fx) * fy), (r1, c1, fx * fy)):
            value = self.values[r, c]
            good = ~np.isnan(value)
            total = total + np.where(good, np.nan_to_num(value) * w, 0.0)
            weight = weight + np.where(good, w, 0.0)
        with np.errstate(invalid="ignore", divide="ignore"):
            out = np.where(inside & (weight > 0.25), total / weight, np.nan)
        return out
