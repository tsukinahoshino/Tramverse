"""Kacheln, Gebäude, Gleise, Bahnsteige und Sichtbarkeit. Die Netze gehen als .tvm-Dateien an tools/godot/build_assets.gd."""
import math
import zlib
from collections import defaultdict

import mapbox_earcut
import numpy as np

from .. import contracts, geometry as geo
from .buildings import ROOF_TYPES
from .common import GeoImportError, slug, unique
from .mesh import Mesh, Model
from . import road_mesh, station_railways, canopies
from .ortho import MARGIN_M, PIXELS, PIXELS_AWAY, PIXELS_FAR, texture_bytes

CHUNK = 250.0
STEPS = {0: 5.0, 1: 12.5, 2: 25.0}     # Geländeraster je Detailstufe in Metern
SKIRT_M = 4.0
VIEW_M, NEAR_M, MID_M = 900.0, 150.0, 450.0
STOREY_M = 3.0                          # Raster der Platzhalterfassade
# Querschnitt des Gleises, Maße sind Darstellung, keine Vermessung
BED_HALF_M, BED_LIFT_M = 1.05, 0.012
PAVED_HALF_M = 1.9                       # Pflaster reicht weiter, benachbarte Gleise schließen sich damit zur Fläche
RAIL_HEAD_M, GROOVE_M, RAIL_LIFT_M = 0.060, 0.036, 0.024
CLEAR_HALF_M = 1.6                      # so weit links und rechts der Achse darf kein Gebäude stehen
# Mit Geländemodell liegt das Gleis auf einem schmalen Band in Gleishöhe. Das gröbere Geländeraster bleibt knapp darunter.
FORMATION_HALF_M, FORMATION_DROP_M = 1.45, 0.30
CLEARANCE_M = {0: 0.05, 1: 0.12, 2: 0.25}
# Kein Boden über dem Gleis: geprüft an der Achse und an beiden Schienen, so weit bleiben Raster und Brückenplatte darunter
RAIL_REACH_M, BELOW_RAIL_M = 0.75, {0: 0.02, 1: 0.05}
BAND_TOLERANCE_M = 0.012                # so viel darf das Band eines Nachbargleises höher liegen, das Gleisbett deckt es ab
BED_UNDER_RAIL_M = 0.006                # so weit unter jedem Schienenkopf bleibt das Gleisbett, auch unter fremden
PLATFORM_CLEAR_M = 0.20                 # Abstand der Bahnsteigplatte zu fremden Schienen
PLATFORM_SECTION_M = 2.5
PLATFORM_MIN_FIT_WIDTH_M = 1.5           # Modellannahme: bei Verlegung einer unbekannten Kante keine schmale Restplatte
PLATFORM_FIT_MAX_SHIFT_M = 35.0          # OSM-Halteposition muss in der neuen Modellspanne bleiben
PLATFORM_FIT_END_MARGIN_M = 0.5
RAIL_TERRAIN_STEP_M = 0.20               # zusätzliche Prüfpunkte exakt an den Schienenköpfen
PLATE_CELL_M = 4.0                      # Feldgröße der Brückenplatten
# Vor jedem Widerlager läuft die Platte ein Stück weiter und taucht ins Gelände ein. Das grobe Raster ist dort eingedrückt.
APPROACH_M, APPROACH_SINK_M, APPROACH_DROP_M = 5.0, 0.10, 0.60
DECK_M, UNDER_DECK_M = 1.2, 0.5         # Dicke des Brückendecks (angenommen), Mindestabstand zum Gelände darunter
WIRE_HEIGHT_M, WIRE_BAND_M = 5.5, 0.15  # Höhe angenommen, solange die Daten keine nennen. Band mit weichem Rand, der Draht selbst steckt in der Textur
PLATFORM_EDGE_M, PLATFORM_HEIGHT_M = 1.25, 0.20
BED = {"asphalt": (92, 92, 94), "concrete": (150, 149, 145), "paving": (126, 120, 114), "grass": (96, 116, 72), "ballast": (112, 106, 100), "unknown": (108, 107, 106)}
SLAB_M, JOINT_M, JOINT = 1.2, 0.015, (84, 82, 78)
STEEL, GROOVE, WIRE = (176, 176, 180), (38, 36, 35), (30, 30, 32)
SLAB, EDGE, KERB = (158, 154, 148), (236, 234, 226), (128, 125, 121)
OPEN_GROUND = (122, 126, 112)
# Neutrale Platzhaltertöne. Sie bilden keine echte Fassade ab.
# Töne für den Fassadenshader der App; er liest die Bauart an ihnen ab.
PUTZ = ((222, 214, 200), (208, 200, 188), (226, 220, 210), (214, 204, 184), (230, 224, 216), (206, 196, 192), (214, 196, 164), (196, 205, 190))
KLINKER = ((150, 82, 64), (132, 70, 56))
PLATTE = ((184, 180, 172), (170, 170, 166), (192, 186, 176))
# Amtliches LoD2, Potsdam: sechs identifizierte Teile des ehem. Rathauses Babelsberg
# (heute Kulturhaus). Die Betreiberquelle bestätigt roten Backstein, nicht den exakten
# RGB-Wert oder die Fensterteilung: https://kulturhausbabelsberg.de/de/anfahrt/
RATHAUS_BABELSBERG_PARTS = frozenset({
    "UUID_df8104c5-add8-4280-ae21-64ca84616888",
    "GUID_1476444944285_13683891", "GUID_1476444944285_13683892",
    "GUID_1476444944285_13683893", "GUID_1476444944285_13683888",
    "GUID_1476444944285_13683890",
})


def signed_area(ring):
    x, y = ring[:, 0], ring[:, 1]
    return float(np.dot(x, np.roll(y, -1)) - np.dot(np.roll(x, -1), y)) / 2


def centroid(ring):
    x, y = ring[:, 0], ring[:, 1]
    cross = x * np.roll(y, -1) - np.roll(x, -1) * y
    area = cross.sum() / 2
    return float(((x + np.roll(x, -1)) * cross).sum() / (6 * area)), float(((y + np.roll(y, -1)) * cross).sum() / (6 * area))


def _newell(ring):
    n = np.zeros(3)
    for p, q in zip(ring, np.roll(ring, -1, axis=0)):
        n += ((p[1] - q[1]) * (p[2] + q[2]), (p[2] - q[2]) * (p[0] + q[0]), (p[0] - q[0]) * (p[1] + q[1]))
    length = np.linalg.norm(n)
    return n / length if length > 1e-9 else None


def _earcut(rings2d):
    ends = np.cumsum([len(r) for r in rings2d]).astype(np.uint32)
    return mapbox_earcut.triangulate_float64(np.vstack(rings2d), ends).reshape(-1, 3).tolist()


def _clean(ring):
    """Doppelte und auf einer Geraden liegende Punkte entfernen."""
    keep = [p for i, p in enumerate(ring) if np.hypot(*(p - ring[i - 1])) > 0.05]
    changed = True
    while changed and len(keep) > 3:
        changed = False
        for i in range(len(keep)):
            a, b, c = keep[i - 1], keep[i], keep[(i + 1) % len(keep)]
            u, v = b - a, c - b
            if abs(u[0] * v[1] - u[1] * v[0]) <= 0.02 * np.hypot(*(c - a)):
                del keep[i]
                changed = True
                break
    return np.array(keep)


def footprint(building):
    """(Grundriss CCW als (n,2), tiefster Punkt, höchster Punkt) oder None."""
    points = np.vstack([r for _, rings in building.surfaces for r in rings])
    low, high = float(points[:, 2].min()), float(points[:, 2].max())
    ground = [rings[0] for kind, rings in building.surfaces if kind == "ground"]
    if not ground:
        ground = [rings[0] for _, rings in building.surfaces if np.ptp(rings[0][:, 2]) < 0.05 and abs(rings[0][:, 2].mean() - low) < 0.1]
    if not ground:
        return None
    ring = _clean(max(ground, key=lambda r: abs(signed_area(r[:, :2])))[:, :2])
    if len(ring) < 3 or abs(signed_area(ring)) < 1.0:
        return None
    return (ring if signed_area(ring) > 0 else ring[::-1]), low, high


def _facade(building):
    """Farbton je Gebäude. Welche Bauart ein Haus wirklich hat, ist nicht erfasst – die Zuteilung ist eine Annahme
    nach Grundriss und Nutzung: lange, schmale Wohnzeilen als Plattenbau, ein Teil der übrigen Häuser als Klinker
    (bei öffentlichen öfter), der Rest als Putz."""
    if building["source"].object_id in RATHAUS_BABELSBERG_PARTS:
        return KLINKER[0]  # gleichmäßiger, belegter Materialtyp statt zufälligem Putz
    seed = zlib.crc32(building["id"].encode())
    box = oriented_box(building["ring"])
    short, long = sorted((np.linalg.norm(box[1] - box[0]), np.linalg.norm(box[3] - box[0])))
    function = (building["source"].function or "").lower()
    public = function.startswith("öffentlich")
    homes = function.startswith("wohn")
    if homes and long >= 35.0 and 9.0 <= short <= 16.0 and building["area"] >= 0.85 * long * short:
        colours = PLATTE
    elif seed % (2 if public else 6) == 0:
        colours = KLINKER
    else:
        colours = PUTZ
    return colours[seed // 7 % len(colours)]


def _roof_uv(points):
    """Lage im Luftbild der Kachel, das rundum MARGIN_M übersteht."""
    size = CHUNK + 2 * MARGIN_M
    return [((float(p[0]) + MARGIN_M) / size, 1.0 - (MARGIN_M - float(p[2])) / size) for p in points]


def add_block(model, ring, low, high, corner, roof="farbe", color=(200, 196, 190), holes=(), wall="wand"):
    """Grundriss (CCW, Ost/Nord relativ zum Ursprung) mal Höhe."""
    local = [r - corner for r in (ring, *holes)]
    storeys = max(1, round((high - low) / STOREY_M))
    for outline in local:
        for p, q in zip(outline, np.roll(outline, -1, axis=0)):
            edge = q - p
            size = float(np.linalg.norm(edge))
            if size < 1e-3:
                continue
            normal = np.array((edge[1], 0.0, edge[0])) / size   # außen rechts der Kante, in Godot z = -Nord
            points = [(p[0], low, -p[1]), (p[0], high, -p[1]), (q[0], high, -q[1]), (q[0], low, -q[1])]
            axes = max(1, round(size / STOREY_M)) if size > 1.6 else 0
            model[wall].face(points, [(0, 1, 2), (0, 2, 3)], normal, color, [(0.0, storeys), (0.0, 0.0), (axes, 0.0), (axes, storeys)])
    if roof:
        points = [(p[0], high, -p[1]) for p in np.vstack(local)]
        model[roof].face(points, _earcut(local), (0.0, 1.0, 0.0), (150, 146, 142) if roof == "farbe" else (255, 255, 255), _roof_uv(points))


def oriented_box(ring):
    """Kleinstes umschließendes Rechteck an einer der Grundrisskanten, CCW."""
    best = None
    for p, q in zip(ring, np.roll(ring, -1, axis=0)):
        u = (q - p) / (np.linalg.norm(q - p) or 1.0)
        axes = np.array([u, (-u[1], u[0])])
        turned = ring @ axes.T
        low, high = turned.min(axis=0), turned.max(axis=0)
        area = float(np.prod(high - low))
        if best is None or area < best[0]:
            corners = np.array([low, (high[0], low[1]), high, (low[0], high[1])])
            best = (area, corners @ axes)
    return best[1]


def add_solid(model, building, origin, corner, low, roof, color):
    """Alle Flächen der Quelle außer der Bodenfläche."""
    shift = np.array((origin["easting_m"] + corner[0], origin["northing_m"] + corner[1], origin["height_m"]))
    for kind, rings in building.surfaces:
        if kind in ("ground", "closure"):
            continue
        local = [r - shift for r in rings]
        normal = _newell(local[0])
        if normal is None:
            continue
        drop = int(np.argmax(np.abs(normal)))
        flat = [np.delete(r, drop, axis=1) for r in local]
        triangles = _earcut(flat)
        if not triangles:
            continue
        stacked = np.vstack(local)
        points = stacked[:, [0, 2, 1]] * (1.0, 1.0, -1.0)
        facing = (normal[0], normal[2], -normal[1])
        if abs(normal[2]) > 0.3 or kind == "roof":
            model[roof].face(points, triangles, facing, (150, 146, 142) if roof == "farbe" else (255, 255, 255), _roof_uv(points))
            continue
        along = np.array((-normal[1], normal[0])) / (math.hypot(normal[0], normal[1]) or 1.0)
        reach = stacked[:, :2] @ along
        size = float(np.ptp(reach))
        axes = max(1, round(size / STOREY_M)) if size > 1.6 else 0
        up = float(stacked[:, 2].max()) - low
        storeys = max(1, round(up / STOREY_M))
        model["wand"].face(points, triangles, facing, color,
                           [(float((r - reach.min()) / (size or 1.0) * axes), float((1.0 - (h - low) / (up or 1.0)) * storeys)) for r, h in zip(reach, stacked[:, 2])])


def lower_below(points, triangles, rails, margin):
    """Senkt Ecken so weit ab, dass kein Dreieck höher als margin unter einem Gleispunkt liegt.

    points: (n,3) Ost, Nord, Höhe; rails: (m,3) im selben System. Sinken alle drei Ecken um den Überstand, sinkt auch die
    Fläche dazwischen mindestens so weit. Flächen ohne Überstand bleiben unverändert.
    """
    points, triangles = np.asarray(points, dtype=float), np.asarray(triangles, dtype=int)
    if not len(rails) or not len(triangles):
        return points
    low, high = points[:, :2].min(axis=0), points[:, :2].max(axis=0)
    rails = rails[((rails[:, :2] >= low) & (rails[:, :2] <= high)).all(axis=1)]
    a, b, c = (points[triangles[:, i]] for i in range(3))
    area = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
    kept = np.abs(area) > 1e-9
    triangles, a, b, c, area = triangles[kept], a[kept], b[kept], c[kept], area[kept]
    left, right = np.minimum(np.minimum(a[:, 0], b[:, 0]), c[:, 0]), np.maximum(np.maximum(a[:, 0], b[:, 0]), c[:, 0])
    lower, upper = np.minimum(np.minimum(a[:, 1], b[:, 1]), c[:, 1]), np.maximum(np.maximum(a[:, 1], b[:, 1]), c[:, 1])
    drop = np.zeros(len(points))
    for i in range(0, len(rails), 256):
        x, y, level = (rails[i:i + 256, k, None] for k in range(3))
        # Nur Dreiecke, deren Umriss den Bereich dieser Gleispunkte berührt
        near = np.nonzero((right >= x.min() - 1e-3) & (left <= x.max() + 1e-3) & (upper >= y.min() - 1e-3) & (lower <= y.max() + 1e-3))[0]
        if not len(near):
            continue
        p, q, r, size = a[near], b[near], c[near], area[near]
        u = ((q[:, 0] - x) * (r[:, 1] - y) - (q[:, 1] - y) * (r[:, 0] - x)) / size
        v = ((r[:, 0] - x) * (p[:, 1] - y) - (r[:, 1] - y) * (p[:, 0] - x)) / size
        w = 1.0 - u - v
        over = np.where((u >= -1e-9) & (v >= -1e-9) & (w >= -1e-9), u * p[:, 2] + v * q[:, 2] + w * r[:, 2] - (level - margin), 0.0).max(axis=0)
        for hit in np.nonzero(over > 0.0)[0]:
            corners = triangles[near[hit]]
            drop[corners] = np.maximum(drop[corners], over[hit])
    out = points.copy()
    out[:, 2] -= drop
    return out


def grid_triangles(rows, columns):
    """Dreiecke eines Rasters mit zeilenweise nummerierten Punkten, geteilt wie in add_terrain."""
    at = np.arange(rows * columns).reshape(rows, columns)
    a, b, c, d = at[:-1, :-1].ravel(), at[:-1, 1:].ravel(), at[1:, 1:].ravel(), at[1:, :-1].ravel()
    return np.concatenate([np.stack([a, b, c], axis=1), np.stack([a, c, d], axis=1)])


class Ground:
    """Geländehöhen relativ zum Ursprung; Lücken werden mit dem Median gefüllt und gezählt."""

    def __init__(self, terrain, origin, fallback, report, axis=None):
        """axis: Punkte der Gleisachsen (Ost, Nord, Höhe) relativ zum Ursprung, neben Brücken."""
        self.terrain, self.origin, self.fallback, self.report, self.axis = terrain, origin, fallback, report, axis

    def fit(self, corner, local, heights, clearance):
        """Raster neben dem Gleis auf Gleishöhe ziehen und unter Brückendecks drücken."""
        step = local[1] - local[0]
        x, y = np.meshgrid(local + corner[0], local + corner[1])
        deck = self.terrain.deck(x + self.origin["easting_m"], y + self.origin["northing_m"]) - self.origin["height_m"]
        heights = np.where(np.isnan(deck), heights, np.minimum(heights, deck - UNDER_DECK_M))
        reach = 3.0 * step
        near = self.axis[((self.axis[:, :2] > corner - reach) & (self.axis[:, :2] < corner + local[-1] + reach)).all(axis=1)]
        if not len(near):
            return heights
        flat = np.stack([x.ravel(), y.ravel()], axis=1)
        distance, level = np.empty(len(flat)), np.empty(len(flat))
        for i in range(0, len(flat), 512):
            away = ((flat[i:i + 512, None] - near[None, :, :2]) ** 2).sum(axis=2)
            nearest = away.argmin(axis=1)
            distance[i:i + 512], level[i:i + 512] = np.sqrt(away[np.arange(len(nearest)), nearest]), near[nearest, 2]
        free = np.isnan(level)      # Brückenpunkte tragen NaN: dort bleibt das Gelände, wie es ist
        weight = np.where(free, 0.0, np.clip(2.0 - distance / (1.5 * step), 0.0, 1.0)).reshape(heights.shape)
        return heights * (1 - weight) + np.where(free, 0.0, level - clearance).reshape(heights.shape) * weight

    def grid(self, corner, step, size=CHUNK):
        count = int(round(size / step)) + 1
        local = np.linspace(0.0, size, count)
        east, north = np.meshgrid(local + corner[0] + self.origin["easting_m"], local + corner[1] + self.origin["northing_m"])
        if self.terrain is None:
            return local, np.full(east.shape, self.fallback), 0
        heights = self.terrain.sample(east, north) - self.origin["height_m"]
        missing = int(np.isnan(heights).sum())
        return local, np.where(np.isnan(heights), self.fallback, heights), missing


def formation_pieces(track, origin):
    """Gleisstücke je Detailstufe und Kachel: {Stufe: {Kachel: [(Anfang, Ende)]}}."""
    at, out = _axis(track, origin), {0: defaultdict(list), 1: defaultdict(list)}
    for s in track["segments"]:
        for lod, sagitta in ((0, 0.02), (1, 0.08)):
            rows = [at(s["id"], m) for m in track_stations(s, sagitta)]
            for a, b in zip(rows, rows[1:]):
                out[lod][_tile((a[0] + b[0]) / 2, origin)].append((a, b))
    return out


def add_formation(mesh, pieces, corner, rails):
    """Band in Gleishöhe mit abfallenden Rändern, eingefärbt mit dem Luftbild. An Weichen weicht es dem Nachbargleis aus."""
    edge, foot = FORMATION_HALF_M, FORMATION_HALF_M + 0.25
    corners = np.array([(*(p + left * offset), h - low) for a, b in pieces
                        for inner, outer, low_in, low_out in ((-edge, edge, 0.0, 0.0), (edge, foot, 0.0, FORMATION_DROP_M), (-foot, -edge, FORMATION_DROP_M, 0.0))
                        for (p, left, h), offset, low in ((a, inner, low_in), (b, inner, low_in), (b, outer, low_out), (a, outer, low_out))])
    if not len(corners):
        return
    # Gemeinsame Ecken sinken gemeinsam, sonst reißt das Band auf.
    _, first, same = np.unique(corners.round(3), axis=0, return_index=True, return_inverse=True)
    same = same.reshape(-1, 4)
    corners = lower_below(corners[first], np.concatenate([same[:, [0, 1, 2]], same[:, [0, 2, 3]]]), rails, -BAND_TOLERANCE_M)[same]
    for quad in corners:
        points = [(q[0] - corner[0], q[2], corner[1] - q[1]) for q in quad]
        mesh.face(points, [(0, 1, 2), (0, 2, 3)], (0.0, 1.0, 0.0), (255, 255, 255), _roof_uv(points))


def bridge_plate(bridge, terrain, origin, rails, margin):
    """Ecken der Platte als (Reihe, Spalte, 3), Ost, Nord, Höhe relativ zum Ursprung. Reihen laufen von Widerlager zu Widerlager.

    An den Enden senkt sich das Gleis oft schon neben der gerade verbundenen Platte ab, dort gibt die Platte nach.
    """
    shift = np.array((origin["easting_m"], origin["northing_m"], origin["height_m"] + CLEARANCE_M[0]))
    a, b, c, d = bridge.corners
    along = math.hypot(*(bridge.corners[[0, 1]].mean(axis=0) - bridge.corners[[2, 3]].mean(axis=0)))
    across = max(math.hypot(*(b - a)), math.hypot(*(c - d)))
    rows, columns = (max(1, math.ceil(size / PLATE_CELL_M)) + 1 for size in (along, across))
    shares = np.concatenate([[-APPROACH_M / along], np.linspace(0.0, 1.0, rows), [1.0 + APPROACH_M / along]])
    points = np.array([[bridge.place(s, u) for u in np.linspace(0.0, 1.0, columns)] for s in shares])
    for row in (points[0], points[-1]):
        ground = terrain.sample(row[:, 0], row[:, 1]) - APPROACH_SINK_M
        row[:, 2] = np.clip(np.where(np.isnan(ground), row[:, 2], ground), row[:, 2] - APPROACH_DROP_M, row[:, 2])
    rows, points = rows + 2, points.reshape(-1, 3) - shift
    return lower_below(points, grid_triangles(rows, columns), rails, margin).reshape(rows, columns, 3)


def add_bridges(models, looks, plates, origin, corner, key):
    """Brückendecks als Platten: oben das Luftbild, Rand und Unterseite schlicht. Pfeiler und Geländer fehlen.

    plates: je Detailstufe die Ecken aller Platten aus bridge_plate.
    """
    found = False
    for lod in models:
        for plate in plates[lod]:
            rows, columns = plate.shape[0] - 1, plate.shape[1] - 1
            first, last = _tile(plate[..., :2].min(axis=(0, 1)), origin), _tile(plate[..., :2].max(axis=(0, 1)), origin)
            if not (first[0] <= key[0] <= last[0] and first[1] <= key[1] <= last[1]):
                continue
            for r in range(rows):
                for c in range(columns):
                    quad = plate[[r, r, r + 1, r + 1], [c, c + 1, c + 1, c]]
                    if _tile(quad[:, :2].mean(axis=0), origin) != key:
                        continue
                    found = True
                    top = [(q[0] - corner[0], q[2], corner[1] - q[1]) for q in quad]
                    bottom = [(x, y - DECK_M, z) for x, y, z in top]
                    models[lod][looks[lod]].face(top, [(0, 1, 2), (0, 2, 3)], (0.0, 1.0, 0.0), (255, 255, 255), _roof_uv(top))
                    if lod == 2:
                        continue
                    models[lod]["farbe"].face(bottom, [(0, 1, 2), (0, 2, 3)], (0.0, -1.0, 0.0), KERB)
                    centre = np.mean(top, axis=0)
                    for i, outer in enumerate((r == 0, c == columns - 1, r == rows - 1, c == 0)):
                        if not outer:
                            continue
                        j = (i + 1) % 4
                        edge = np.array(top[j]) - top[i]
                        normal = np.array((-edge[2], 0.0, edge[0])) / (math.hypot(edge[0], edge[2]) or 1.0)
                        normal *= np.sign(normal @ ((np.array(top[i]) + top[j]) / 2 - centre)) or 1.0
                        models[lod]["farbe"].face([top[i], top[j], bottom[j], bottom[i]], [(0, 1, 2), (0, 2, 3)], tuple(map(float, normal)), SLAB)
    return found


def add_terrain(mesh, local, heights, offset=(0.0, 0.0), skirt=True, color=(255, 255, 255)):
    n = len(local)
    points = np.array([(local[i] + offset[0], heights[j, i], -(local[j] + offset[1])) for j in range(n) for i in range(n)])
    first = len(mesh.positions)
    mesh.positions += [tuple(map(float, p)) for p in points]
    mesh.colors += [color] * len(points)
    mesh.uvs += _roof_uv([(local[i], 0.0, -local[j]) for j in range(n) for i in range(n)])
    dz, dx = np.gradient(heights, local[1] - local[0])
    normals = np.dstack((-dx, np.ones_like(dx), dz))
    normals /= np.linalg.norm(normals, axis=2, keepdims=True)
    mesh.normals += [tuple(map(float, v)) for v in normals.reshape(-1, 3)]
    for j in range(n - 1):
        for i in range(n - 1):
            a, b, c, d = first + j * n + i, first + j * n + i + 1, first + (j + 1) * n + i + 1, first + (j + 1) * n + i
            mesh.indices += [a, c, b, a, d, c]   # von oben gesehen im Uhrzeigersinn
    if not skirt:
        return
    edges = (([(i, 0) for i in range(n)], (0, 0, 1)), ([(n - 1, j) for j in range(n)], (1, 0, 0)),
             ([(i, n - 1) for i in range(n - 1, -1, -1)], (0, 0, -1)), ([(0, j) for j in range(n - 1, -1, -1)], (-1, 0, 0)))
    for cells, normal in edges:
        for (i0, j0), (i1, j1) in zip(cells, cells[1:]):
            p, q = points[j0 * n + i0], points[j1 * n + i1]
            below = np.array((0.0, SKIRT_M, 0.0))
            mesh.face([p, q, q - below, p - below], [(0, 1, 2), (0, 2, 3)], normal, color, [(0.001, 0.001)] * 4)


def track_stations(segment, sagitta_m, longest_m=12.0):
    """Stützstellen, zwischen denen die Sehne höchstens sagitta_m neben dem Bogen liegt."""
    out, at = [0.0], 0.0
    for e in segment["alignment"]:
        radius = min((r for r in (e.get("radius_m"), e.get("radius_start_m"), e.get("radius_end_m")) if r), default=None)
        step = longest_m if radius is None else min(longest_m, math.sqrt(8 * radius * sagitta_m))
        count = max(1, math.ceil(e["length_m"] / step))
        out += [at + e["length_m"] * (i + 1) / count for i in range(count)]
        at += e["length_m"]
    extra = [g["from_m"] for g in segment["gradient"][1:]]
    return sorted({round(s, 6) for s in out + extra})


def _axis(track, origin):
    """Funktion (Segment, Meter) -> (Punkt Ost/Nord, Einheitsvektor nach links, Höhe)."""
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    segments = {s["id"]: s for s in track["segments"]}

    def at(sid, metre):
        s = segments[sid]
        start = positions[s["from_node"]]
        x, y, azimuth, _ = geo.sample(tuple(start[:2]), s["start_azimuth_deg"], s["alignment"], metre)
        a = math.radians(azimuth)
        return np.array((x, y)), np.array((-math.cos(a), math.sin(a))), start[2] + geo.height_change(s["gradient"], metre)
    return at


def _axis_points(track, step_m=1.0):
    """Punkte der Gleisachsen (Ost, Nord relativ zum Ursprung)."""
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    for s in track["segments"]:
        length = geo.alignment_length(s["alignment"])
        for metre in np.linspace(0.0, length, max(2, int(length / step_m) + 1)):
            yield geo.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], float(metre))


def _touches(ring, points, distance):
    """Liegt einer der Punkte im Vieleck oder näher als distance an seinem Rand? points muss nach Ost sortiert sein."""
    low, high = ring.min(axis=0) - distance, ring.max(axis=0) + distance
    near = points[np.searchsorted(points[:, 0], low[0]):np.searchsorted(points[:, 0], high[0], "right")]
    near = near[(near[:, 1] >= low[1]) & (near[:, 1] <= high[1])]
    if not len(near):
        return False
    a, b = ring, np.roll(ring, -1, axis=0)
    d = b - a
    t = np.clip(((near[:, None] - a) * d).sum(axis=2) / np.maximum((d * d).sum(axis=1), 1e-9), 0.0, 1.0)
    if (np.hypot(*np.moveaxis(near[:, None] - (a + d * t[..., None]), 2, 0)) < distance).any():
        return True
    x, y = near[:, :1], near[:, 1:]
    crosses = ((a[:, 1] > y) != (b[:, 1] > y)) & (x < (b[:, 0] - a[:, 0]) * (y - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1.0, b[:, 1] - a[:, 1]) + a[:, 0])
    return bool((crosses.sum(axis=1) % 2 == 1).any())


def _tile(point, origin):
    return int((point[0] + origin["easting_m"]) // CHUNK), int((point[1] + origin["northing_m"]) // CHUNK)


def add_strip(mesh, a, b, inner, outer, lift, corner, color):
    """Waagerechter Streifen zwischen den Querabständen inner und outer (links positiv) von Station a nach b."""
    points = []
    for (p, left, h), offset in ((a, inner), (b, inner), (b, outer), (a, outer)):
        q = p + left * offset - corner
        points.append((q[0], h + lift, -q[1]))
    mesh.face(points, [(0, 1, 2), (0, 2, 3)], (0.0, 1.0, 0.0), color)


def add_wire(mesh, a, b, height, corner):
    """Fahrdraht als liegendes und stehendes Band. Quer über das Band läuft u von 0 bis 1, längs bleibt v gleich."""
    across, half = [(0.0, 0.5), (0.0, 0.5), (1.0, 0.5), (1.0, 0.5)], WIRE_BAND_M / 2
    flat, upright = [], []
    for (p, left, h), side in ((a, -1.0), (b, -1.0), (b, 1.0), (a, 1.0)):
        q = p + left * half * side - corner
        flat.append((q[0], h + height, -q[1]))
        upright.append((p[0] - corner[0], h + height + half * side, corner[1] - p[1]))
    mesh.face(flat, [(0, 1, 2), (0, 2, 3)], (0.0, 1.0, 0.0), WIRE, across)
    mesh.face(upright, [(0, 1, 2), (0, 2, 3)], (a[1][0], 0.0, -a[1][1]), WIRE, across)


def visual_grass_spans(track, entries):
    """Prüft bezeugte, nur abschnittsweise grüne Bettungen auf unveränderten Gleisachsen.

    Das Segment behält bei gemischtem Belag seinen bisherigen Oberflächenwert.
    Grenzen sind Modellannahmen; kein Einfluss auf Fahrweg, Tempo oder Fahrphysik.
    """
    segments = {segment["id"]: segment for segment in track["segments"]}
    out = defaultdict(list)
    for entry in entries:
        sid = entry["segment_id"]
        segment = segments.get(sid)
        if segment is None or segment["track_body"] != "separate" or segment["surface"] != "unknown":
            raise GeoImportError(f"Rasengleis-Teilabschnitt {sid}: kein eigener Bahnkörper mit unbekanntem Belag")
        a, b = float(entry["from_m"]), float(entry["to_m"])
        if not math.isfinite(a) or not math.isfinite(b) or not (0 <= a < b <= geo.alignment_length(segment["alignment"])):
            raise GeoImportError(f"Rasengleis-Teilabschnitt {sid}: Metergrenzen unzulässig")
        if entry.get("evidence") != "assumed" or not entry.get("source"):
            raise GeoImportError(f"Rasengleis-Teilabschnitt {sid}: Modellherkunft fehlt")
        out[sid].append((a, b))
    for sid, spans in out.items():
        spans.sort()
        if any(a[1] > b[0] for a, b in zip(spans, spans[1:])):
            raise GeoImportError(f"Rasengleis-Teilabschnitt {sid}: überlappende Metergrenzen")
    return dict(out)


def bed_sections(a, b, base, spans):
    """Nur die Bettung an den angegebenen Grenzen teilen, nicht Schienen oder Fahrdraht."""
    cuts = [a] + sorted({p for span in spans for p in span if a < p < b}) + [b]
    return [(u, v, "grass" if any(x <= (u + v) / 2 < y for x, y in spans) else base)
            for u, v in zip(cuts, cuts[1:])]


def build_track(track, origin, gauge_m, near=True, grass_spans=None):
    """Gleis je Kachel: {Kachel: Model}. Aus der Nähe mit feinen Bögen, Rillen und Fahrdraht, sonst nur Bettung und Schienen."""
    at, out = _axis(track, origin), defaultdict(Model)
    offset = np.array((origin["easting_m"], origin["northing_m"]))
    beds, heads = defaultdict(list), rail_heads(track, origin, gauge_m)      # Bettflächen je Kachel und Farbe
    for s in track["segments"]:
        stations = track_stations(s, 0.004 if near else 0.03)
        wired = next((o for o in s["overhead"] if o["kind"] != "none"), None)
        wire = ((wired["contact_wire_height_m"] or {}).get("value") or WIRE_HEIGHT_M) if wired else None
        spans = (grass_spans or {}).get(s["id"], ())
        previous_m = stations[0]
        previous = at(s["id"], previous_m)
        for metre in stations[1:]:
            here = at(s["id"], metre)
            key = _tile((previous[0] + here[0]) / 2, origin)
            corner = np.array((key[0] * CHUNK, key[1] * CHUNK)) - offset
            model = out[key]
            for u, v, surface in bed_sections(previous_m, metre, s["surface"], spans):
                a = previous if u == previous_m else at(s["id"], u)
                b = here if v == metre else at(s["id"], v)
                half = PAVED_HALF_M if surface == "paving" else BED_HALF_M
                bed_key = _tile((a[0] + b[0]) / 2, origin)
                beds[bed_key, BED[surface]].append([(*(p + left * reach), h + BED_LIFT_M) for (p, left, h), reach in
                                                   ((a, -half), (b, -half), (b, half), (a, half))])
            for side in (-1.0, 1.0):
                inner = side * gauge_m / 2           # Fahrkante
                add_strip(model["schiene"], previous, here, inner, inner + side * RAIL_HEAD_M, RAIL_LIFT_M, corner, STEEL)
                if near:
                    add_strip(model["farbe"], previous, here, inner - side * GROOVE_M, inner, RAIL_LIFT_M - 0.006, corner, GROOVE)
            if wire and near:
                add_wire(model["fahrdraht"], previous, here, wire, corner)
            previous, previous_m = here, metre
        if near and s["surface"] == "concrete":
            _slab_joints(out, at, s["id"], stations[-1], origin, offset, gauge_m)
    add_beds(out, beds, heads, offset)
    return out


def rail_heads(track, origin, gauge_m, step_m=0.5):
    """Schienenköpfe aller Gleise als (n,3) Ost, Nord, Achshöhe, etwa alle halbe Meter."""
    at, out = _axis(track, origin), []
    for s in track["segments"]:
        length = geo.alignment_length(s["alignment"])
        for metre in np.linspace(0.0, length, max(2, math.ceil(length / step_m) + 1)):
            p, left, h = at(s["id"], float(metre))
            out += [(*(p + left * side), h) for side in (-(gauge_m + RAIL_HEAD_M) / 2, (gauge_m + RAIL_HEAD_M) / 2)]
    return np.array(out).reshape(-1, 3)


def platform_reach(a, b, side, reach, heads):
    """So weit darf die Platte von a nach b seitlich reichen, ohne über eine fremde Schiene zu ragen."""
    along = b[0] - a[0]
    length = math.hypot(*along) or 1.0
    # Nur lokale Köpfe prüfen. Die Begrenzung ist konservativ, auch bei schrägen Gleisen.
    reach_bound = length + reach + PLATFORM_CLEAR_M + 1.0
    local = ((np.abs(heads[:, 0] - a[0][0]) <= reach_bound)
             & (np.abs(heads[:, 1] - a[0][1]) <= reach_bound))
    heads = heads[local]
    q = heads[:, :2] - a[0]
    on, out = q @ along / length, q @ (a[1] * side)
    # Ab 0,9 m neben der Achse kann es nur ein zweites Gleis sein. Gleise in anderer Höhe (Brücke) zählen nicht.
    foreign = (on > -0.3) & (on < length + 0.3) & (out > 0.9) & (out < reach + PLATFORM_CLEAR_M) & (np.abs(heads[:, 2] - a[2]) < 1.0)
    return min(reach, out[foreign].min() - PLATFORM_CLEAR_M) if foreign.any() else reach


def platform_sections(at, part):
    """Genaue Unterteilung, die Prüfung und Zeichnung gemeinsam verwenden."""
    start, end = part["from_m"], part["to_m"]
    count = max(1, math.ceil((end - start) / PLATFORM_SECTION_M))
    return [at(part["segment_id"], start + (end - start) * i / count) for i in range(count + 1)]


def platform_min_reach(at, spans, side, reach, heads):
    """Kleinste freie Breite sämtlicher Teilstücke einer Modellspanne."""
    return min((platform_reach(a, b, side, reach, heads)
                for part in spans for row in [platform_sections(at, part)]
                for a, b in zip(row, row[1:])), default=0.0)


def apply_platform_span_overrides(track, origin, widths, entries, report, prov=None, source_ids=None):
    """Luftbildbasierte Modellspannen, ohne einen neuen amtlichen Haltepunkt zu behaupten."""
    if not entries:
        return
    platforms = {p["id"]: p for p in track["platforms"]}
    segments = {s["id"]: s for s in track["segments"]}
    at = _axis(track, origin)
    gauge = (track["gauge_mm"]["value"] or 1435) / 1000
    heads = rail_heads(track, origin, gauge)
    seen = set()
    for entry in entries:
        pid, sid = entry["platform_id"], entry["segment_id"]
        p, seg = platforms.get(pid), segments.get(sid)
        a, b, width = float(entry["from_m"]), float(entry["to_m"]), float(entry["width_m"])
        if pid in seen or p is None or seg is None or p["travel"] != "forward" or p["stop_point"]["segment_id"] != sid:
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: Haltepunkt oder Richtung nicht eindeutig")
        if not all(math.isfinite(x) for x in (a, b, width)) or not (0 <= a < b <= geo.alignment_length(seg["alignment"])) or not 1.5 <= width <= 6.0:
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: ungültige Spanne/Breite")
        if p["usable_length_m"]["value"] is not None or pid in widths or not a <= p["stop_point"]["at_m"] <= b:
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: belegte Kante überschrieben oder Haltepunkt außerhalb")
        if entry.get("evidence") != "assumed" or not entry.get("source"):
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: Quelle fehlt")
        # Kandidaten sind ausdrücklich keine Runtime-Haltebefehle. Die bisherige Wagenfront bleibt bis zur
        # Implementierung der geordneten Doppelhalte-Logik erhalten.
        if any(not a < float(x) < b for x in entry.get("candidate_berths_m", [])):
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: Halteplatzkandidat außerhalb")
        span = {"segment_id": sid, "from_m": a, "to_m": b}
        side = 1.0 if p["side"] == "left" else -1.0
        reach = platform_min_reach(at, [span], side, PLATFORM_EDGE_M + width, heads)
        if reach < PLATFORM_EDGE_M + width - 0.001:
            raise GeoImportError(f"Bahnsteigkorrektur {pid}: zu wenig Abstand zu einem Nachbargleis")
        p["spans"] = [span]
        widths[pid] = width
        if prov:
            p["meta"] = prov.meta(f"bahnsteig-modell-{pid}", source_ids or [], "assumed", 4,
                                  f"{entry['source']}. Aus Luftbild angenäherte Modellspanne {b-a:.1f} m, Breite {width:.1f} m; nutzbare Länge, Höhe und Betriebs-Halteplätze nicht vermessen.")
        report.count("Bahnsteigspannen aus Luftbild angenähert")
        report.note(f"{pid}: Modellspanne {b-a:.1f} m; reale Haltepositionen nicht nachgewiesen, bisheriger Haltepunkt erhalten")
        seen.add(pid)


def fit_assumed_platforms(track, origin, widths, report, prov=None):
    """Verlege nur konfliktbehaftete, angenommene Bahnsteige auf durchgehende freie Gleisabschnitte.

    OSM-Haltepunkte sind keine belegten Wagenfrontpositionen. Liegt die bisher
    angenommene Spanne auf einer Weiche, wird ein gleich langes, mindestens
    1,5 m breites Modell am selben Streckenabschnitt gesucht. Die ursprüngliche
    Position bleibt innerhalb des Bahnsteigs, Seite, Richtung, IDs und
    Quellenbezug bleiben erhalten. Keine Umdeutung belegter Kanten oder Längen.
    """
    gauge = (track["gauge_mm"]["value"] or 1435) / 1000
    heads = rail_heads(track, origin, gauge)
    at = _axis(track, origin)
    lengths = {s["id"]: geo.alignment_length(s["alignment"]) for s in track["segments"]}
    for platform in track["platforms"]:
        side = 1 if platform["side"] == "left" else -1
        if platform["travel"] == "backward":
            side = -side
        outer = PLATFORM_EDGE_M + widths.get(platform["id"], 2.0)
        if platform_min_reach(at, platform["spans"], side, outer, heads) >= PLATFORM_EDGE_M + 0.30:
            continue
        pid = platform["id"]
        if platform["usable_length_m"]["value"] is not None or pid in widths or platform["travel"] == "both":
            report.warn(f"{pid}: Bahnsteigkante kollidiert mit Gleis; Lage und nutzbare Länge müssen geprüft werden")
            continue
        point = platform["stop_point"]
        sid, old = point["segment_id"], point["at_m"]
        length = sum(s["to_m"] - s["from_m"] for s in platform["spans"])
        # Der Haltepunkt ist das vordere Ende in Fahrtrichtung. Suche nur auf
        # demselben Segment und begrenzt um die bisherige Position.
        low = max(PLATFORM_FIT_END_MARGIN_M, old - length)
        high = min(lengths[sid] - PLATFORM_FIT_END_MARGIN_M - length, old)
        if length <= 0.4 or high < low:
            report.warn(f"{pid}: kein durchgehender Platz für die angenommene Bahnsteiglänge; Lage prüfen")
            continue
        # Auf 0,1 m nach innen runden, damit Rundung der JSON-Werte keine
        # Teilstücke in die Weiche verschiebt.
        first, last = math.ceil(low * 10), math.floor(high * 10)
        forward = platform["travel"] == "forward"
        starts = sorted((i / 10 for i in range(first, last + 1)),
                        key=lambda v: (abs(v + (length if forward else 0.0) - old), v))
        for start in starts:
            end = start + length
            front = end if forward else start
            if abs(front - old) > PLATFORM_FIT_MAX_SHIFT_M:
                continue
            span = {"segment_id": sid, "from_m": round(start, 4), "to_m": round(end, 4)}
            if platform_min_reach(at, [span], side, outer, heads) < PLATFORM_EDGE_M + PLATFORM_MIN_FIT_WIDTH_M:
                continue
            platform["spans"] = [span]
            platform["stop_point"] = {"segment_id": sid, "at_m": span["to_m"] if forward else span["from_m"]}
            note = (f"Angenommene Modellspanne {length:.1f} m am selben Gleis, ursprünglicher "
                    f"Haltepunkt {sid} bei {old:.4f} m, Wagenfront um {front-old:+.1f} m verschoben; genaue Kante unbekannt")
            if prov is not None:
                source = prov.metas[platform["meta"]]
                platform["meta"] = prov.meta(f"{pid}-modellspanne", source["source_ids"], "assumed",
                                             source["quality"], note, source["captured_on"])
            report.count("Angenommene Bahnsteigspannen ohne Lücken neu eingepasst")
            report.note(f"{pid}: {note}")
            break
        else:
            report.warn(f"{pid}: keine durchgehende freie Modellspanne in der Nähe; Lage prüfen")


def add_beds(out, beds, heads, offset):
    """Legt das Gleisbett. Wo es über einen Schienenkopf reichte (höheres Nachbargleis an Weichen), sinkt es darunter."""
    for (key, color), quads in beds.items():
        corners = np.array(quads).reshape(-1, 3)
        # Gemeinsame Ecken sinken gemeinsam, sonst reißt das Bett auf.
        _, first, same = np.unique(corners.round(3), axis=0, return_index=True, return_inverse=True)
        same = same.reshape(-1, 4)
        low = lower_below(corners[first], np.concatenate([same[:, [0, 1, 2]], same[:, [0, 2, 3]]]), heads, -(RAIL_LIFT_M - BED_UNDER_RAIL_M))
        place = np.array((key[0] * CHUNK, key[1] * CHUNK)) - offset
        for quad in low[same]:
            points = [(q[0] - place[0], q[2], place[1] - q[1]) for q in quad]
            out[key]["belag"].face(points, [(0, 1, 2), (0, 2, 3)], (0.0, 1.0, 0.0), color)


def _slab_joints(out, at, sid, length, origin, offset, gauge_m):
    """Fugen der Gleisplatten: quer alle SLAB_M, längs neben den Schienen und in der Mitte. Plattenmaß angenommen."""
    for metre in np.arange(0.0, length, SLAB_M):
        a, b = at(sid, float(metre)), at(sid, float(min(metre + SLAB_M, length)))
        key = _tile((a[0] + b[0]) / 2, origin)
        corner = np.array((key[0] * CHUNK, key[1] * CHUNK)) - offset
        mesh = out[key]["farbe"]
        inner = gauge_m / 2 - GROOVE_M
        add_strip(mesh, a, at(sid, float(min(metre + JOINT_M, length))), -BED_HALF_M, BED_HALF_M, BED_LIFT_M + 0.002, corner, JOINT)
        for beside in (-gauge_m / 2 - RAIL_HEAD_M - 0.28, 0.0, gauge_m / 2 + RAIL_HEAD_M + 0.28):
            if abs(beside) < inner or abs(beside) > gauge_m / 2 + RAIL_HEAD_M:
                add_strip(mesh, a, b, beside - JOINT_M / 2, beside + JOINT_M / 2, BED_LIFT_M + 0.002, corner, JOINT)


def build_platforms(track, origin, widths, back="slab", gauge_m=1.435):
    """Bahnsteige als Platten neben dem Gleis. Höhe und Kantenabstand sind angenommen."""
    at, out = _axis(track, origin), defaultdict(Model)
    offset = np.array((origin["easting_m"], origin["northing_m"]))
    heads = rail_heads(track, origin, gauge_m)
    for platform in track["platforms"]:
        side = 1.0 if platform["side"] == "left" else -1.0
        if platform["travel"] == "backward":
            side = -side
        height = (platform["height_mm"]["value"] or PLATFORM_HEIGHT_M * 1000) / 1000
        width = widths.get(platform["id"], 2.0)
        for part in platform["spans"]:
            row = platform_sections(at, part)
            count = len(row) - 1
            for number, (a, b) in enumerate(zip(row, row[1:])):
                key = _tile((a[0] + b[0]) / 2, origin)
                corner = np.array((key[0] * CHUNK, key[1] * CHUNK)) - offset
                mesh, slab = out[key]["farbe"], out[key]["belag"]
                reach = platform_reach(a, b, side, PLATFORM_EDGE_M + width, heads)
                if reach < PLATFORM_EDGE_M + 0.30:      # kein Platz für eine Platte, hier kreuzt ein Gleis
                    continue
                near, line, far = side * PLATFORM_EDGE_M, side * (PLATFORM_EDGE_M + 0.30), side * reach
                add_strip(mesh, a, b, near, line, height, corner, EDGE)
                if back == "paving" and reach - PLATFORM_EDGE_M > 1.8:
                    # Vorn Platten, dahinter Kopfsteinpflaster.
                    seam = side * (PLATFORM_EDGE_M + 1.5)
                    add_strip(slab, a, b, line, seam, height, corner, SLAB)
                    add_strip(slab, a, b, seam, far, height, corner, BED["paving"])
                else:
                    add_strip(slab, a, b, line, far, height, corner, SLAB)
                for reach, sign in ((near, -side), (far, side)):
                    p, q = a[0] + a[1] * reach - corner, b[0] + b[1] * reach - corner
                    mesh.face([(p[0], a[2], -p[1]), (p[0], a[2] + height, -p[1]), (q[0], b[2] + height, -q[1]), (q[0], b[2], -q[1])],
                              [(0, 1, 2), (0, 2, 3)], (a[1][0] * sign, 0.0, -a[1][1] * sign), KERB)
                for end, here, sign in ((0, a, -1.0), (count - 1, b, 1.0)):
                    if number == end:
                        p, q = here[0] + here[1] * near - corner, here[0] + here[1] * far - corner
                        along = np.array((here[1][1], -here[1][0])) * sign
                        mesh.face([(p[0], here[2], -p[1]), (p[0], here[2] + height, -p[1]), (q[0], here[2] + height, -q[1]), (q[0], here[2], -q[1])],
                                  [(0, 1, 2), (0, 2, 3)], (along[0], 0.0, -along[1]), KERB)
    return out


def chunk_name(key):
    return f"ch-{key[0]}-{key[1]}"


def build(package_id, track, found, terrain, origin, area, prov, out, report, format_version, ortho=None, platform_width=None, keep=None, near_track=None, platform_back="slab", grass_spans=None, roads=None, station_details=None):
    """Schreibt die Netze nach <out>/geometry und gibt city.json sowie die benutzten Kacheln zurück."""
    budgets = contracts.read_json(contracts.CONTRACTS / "budgets.android.json")["per_chunk"]
    node_heights = [n["position"][2] for n in track["nodes"]]
    offset = np.array((origin["easting_m"], origin["northing_m"]))
    levels, rail_points, plates = None, np.empty((0, 3)), {}
    if terrain:
        at = _axis(track, origin)
        lengths = {s["id"]: geo.alignment_length(s["alignment"]) for s in track["segments"]}
        rows = [at(sid, float(m)) for sid, length in lengths.items() for m in np.linspace(0.0, length, max(2, int(length) + 1))]
        levels = np.array([(*p, h) for p, _, h in rows])
        rail_points = np.array([(*(p + left * side), h) for p, left, h in rows for side in (-RAIL_REACH_M, 0.0, RAIL_REACH_M)])
        # Die groben Achs- und Randpunkte allein treffen bei Weichen nicht
        # die Schienenköpfe. Zusätzliche dichte Punkte in echter Spurweite
        # sichern sowohl Geländeraster als auch Gleisband gegen Überdeckung.
        gauge_m = (track["gauge_mm"]["value"] or 1435) / 1000
        rail_points = np.vstack((rail_points, rail_heads(track, origin, gauge_m, RAIL_TERRAIN_STEP_M)))
        # Unter breiter Pflasterung taucht das Gelände weiter ab, sonst deckt das Luftbild sie zu.
        wide = [at(s["id"], float(m)) for s in track["segments"] if s["surface"] == "paving" for m in np.linspace(0.0, lengths[s["id"]], max(2, int(lengths[s["id"]]) + 1))]
        if wide:
            rail_points = np.vstack((rail_points, np.array([(*(p + left * side), h) for p, left, h in wide for side in (-PAVED_HALF_M, PAVED_HALF_M)])))
        plates = {lod: [bridge_plate(b, terrain, origin, rail_points, BELOW_RAIL_M.get(lod, BELOW_RAIL_M[1])) for b in terrain.bridges] for lod in STEPS}
        levels[~np.isnan(terrain.deck(*(levels[:, :2] + offset).T)), 2] = np.nan
    ground = Ground(terrain, origin, float(np.median(node_heights)), report, levels)
    meta_ids = {}

    axis = np.array(sorted(p[:2] for p in _axis_points(track)))
    road_pieces = road_mesh.ribbons(roads or [], origin, axis)
    prepared, used_ids, skipped, blocking, seen = defaultdict(list), set(), 0, 0, {}
    for building, source_id in found:
        if seen.setdefault(building.object_id, source_id) != source_id:       # dasselbe Haus aus einer zweiten Datei
            report.count("Gebäude aus sich überschneidenden Dateien, nur einmal übernommen")
            continue
        shape = footprint(building)
        if shape is None:
            skipped += 1
            continue
        ring, low, high = shape
        relative = ring - offset
        cx, cy = centroid(relative)
        if not (area[0] <= cx + origin["easting_m"] <= area[2] and area[1] <= cy + origin["northing_m"] <= area[3]):
            continue
        if _touches(relative, axis, CLEAR_HALF_M):
            blocking += 1
            continue
        height = high - low if high - low > 0.5 else (building.measured_height or 0)
        if height <= 0:
            skipped += 1
            continue
        key = (int((cx + origin["easting_m"]) // CHUNK), int((cy + origin["northing_m"]) // CHUNK))
        if keep is not None and key not in keep:
            continue
        meta = prov.meta(f"gebaeude-{slug(source_id[4:])}", [source_id], *prov.grade([source_id]),
                         prov.remark(source_id) or "Gebäudemodell aus der genannten Quelle, Grundriss aus der Bodenfläche, maschinell übernommen und nicht vor Ort geprüft.",
                         building.created[:10] if building.created and len(building.created) >= 10 else None)
        meta_ids[source_id] = meta
        canopy = canopies.is_babelsberg(package_id, building)
        if canopy:
            meta = prov.meta("babelsberg-offenes-bahnsteigdach", [source_id], "assumed", 5, canopies.NOTE)
            report.note(canopies.NOTE)
        relative = np.round(relative, 3)
        prepared[key].append({"source": building, "ring": relative, "low": round(low - origin["height_m"], 3), "height": round(height, 3),
                              "area": abs(signed_area(relative)), "meta": meta, "open_canopy": canopy,
                              "id": unique(f"bd-{slug(building.object_id)}"[:80], used_ids)})
    if blocking:
        report.warn(f"{blocking} Gebäude ragen näher als {CLEAR_HALF_M} m an eine Gleisachse und fehlen im Paket – Durchfahrten und Brücken prüfen")
    if skipped:
        report.warn(f"{skipped} Gebäude ohne brauchbaren Grundriss oder ohne Höhe übersprungen")
    if prepared:
        report.note("Fassadenart (Putz, Klinker, Plattenbau) ist überwiegend eine Annahme nach Grundriss und Nutzung, nicht erfasst")
        if any(b["source"].object_id in RATHAUS_BABELSBERG_PARTS for group in prepared.values() for b in group):
            report.note("Rathaus Babelsberg: LoD2 der sechs identifizierten Bauteile; roter Backstein laut Betreiber (https://kulturhausbabelsberg.de/de/anfahrt/). Farbton, Fenster und Ornamentik bleiben Näherungen.")

    rails, rails_far = (build_track(track, origin, (track["gauge_mm"]["value"] or 1435) / 1000, near, grass_spans) for near in (True, False))
    decks = build_platforms(track, origin, platform_width or {}, platform_back, (track["gauge_mm"]["value"] or 1435) / 1000)
    pieces = formation_pieces(track, origin) if terrain else {}

    first = (int(area[0] // CHUNK), int(area[1] // CHUNK))
    last = (int((area[2] - 0.001) // CHUNK), int((area[3] - 0.001) // CHUNK))
    whole = {(x, y) for x in range(first[0], last[0] + 1) for y in range(first[1], last[1] + 1)}
    wanted = (whole if keep is None else keep) | set(rails) | set(prepared)
    terrain_meta = prov.meta("gelaende", terrain.source_ids, *prov.grade(terrain.source_ids), "Geländemodell aus der genannten Quelle, auf ein gröberes Raster abgetastet.") if terrain else None
    flat_meta = None
    track_meta = track["segments"][0]["meta"]
    deck_meta = prov.meta("bahnsteig-darstellung", sorted({s for p in track["platforms"] for s in prov.metas[p["meta"]]["source_ids"]}), "assumed", 5,
                          "Platzhalter: Bahnsteigplatte mit angenommener Höhe und angenommenem Kantenabstand.") if track["platforms"] else None
    road_meta = prov.meta("fahrbahn-darstellung", sorted({source for road in roads or [] if road.get("lane_geometry") for source in prov.metas[road["meta"]]["source_ids"]}), "assumed", 5, "Fahrbahnoberfläche aus OSM-Achsen und Breitenmodell, keine Vermessung. Amtliches Luftbild als Straßenbelag, falls verfügbar; keine erfundenen Markierungen. Nur abseits Gleise und Brücken.") if road_pieces else None
    ortho_sources = sorted(set(ortho.source_of.values())) if ortho else []
    available_station_details = [e for e in station_details or []
                                 if ortho and set(e["ortho_tiles"]) <= {p.name for p in ortho.tiles.values()}]
    railway_models = station_railways.models(available_station_details, terrain, origin)
    station_photo_sources = {ortho.source_of[k] for k, p in ortho.tiles.items()
                             if any(p.name in e["ortho_tiles"] for e in available_station_details)} if ortho else set()
    railway_meta = prov.meta("babelsberg-eisenbahn", sorted({*terrain.source_ids, *station_photo_sources}), "assumed", 5,
                             "Eisenbahn-Gleisachsen manuell aus LGB-DOP abgelesen; Höhe aus LGB-DGM, Schienenkopf und Spurweite als Darstellungsmodell. Nur gesicherter sichtbarer Stationsabschnitt; keine Unterführung, Betriebslogik oder vermessene Ausstattung.") if railway_models else None
    chunks, buildings, gaps, pictured = [], [], 0, 0

    for key in sorted(wanted):
        cid = chunk_name(key)
        corner = np.array((key[0] * CHUNK, key[1] * CHUNK)) - offset
        assets, heights_seen = [], []

        def asset(kind, lod, name, model, metas, textures=0):
            path = f"chunks/{cid}/{name}.res"
            model.write(out / "geometry" / f"{path}.tvm")
            assets.append({"kind": kind, "lod": lod, "path": path, "triangles": model.triangles, "surfaces": 0 if kind == "occluder" else model.surfaces,
                           "texture_bytes": textures, "metas": metas})
            if model.heights:
                heights_seen.extend((min(model.heights), max(model.heights)))

        pixels = PIXELS if near_track is None or key in near_track else PIXELS_AWAY
        picture = ortho.picture(key, pixels) if ortho else None
        if picture:
            (out / "geometry" / "chunks" / cid).mkdir(parents=True, exist_ok=True)
            picture.save(out / "geometry" / "chunks" / cid / "luftbild.jpg", quality=88)
            sources = sorted({ortho.source_of[key]})
            pictured += 1
            photo_meta = prov.meta("luftbild", ortho_sources, *prov.grade(sources), "Amtliches Luftbild als Bodentextur, umgerechnet auf 0,32 m je Bildpunkt, abseits der Gleise auf 0,57 m.")
        near = f"luftbild:{cid}" if picture else "farbe"
        far_look = f"luftbild-fern:{cid}" if picture else "farbe"
        ground_color = (255, 255, 255) if picture else OPEN_GROUND
        covered, models, ground_grids = 0, {}, {}
        for lod, step in STEPS.items():
            local, heights, missing = ground.grid(corner, step if terrain else CHUNK)
            covered += heights.size - missing if terrain else 0
            gaps += missing if lod == 0 else 0
            models[lod] = Model()
            if terrain:
                heights = ground.fit(corner, local, heights, CLEARANCE_M[lod])
                if lod in BELOW_RAIL_M:      # das grobe Raster kann zwischen ungleich hohen Gleisen noch darüber liegen
                    x, y = np.meshgrid(local + corner[0], local + corner[1])
                    flat = np.stack([x.ravel(), y.ravel(), heights.ravel()], axis=1)
                    heights = lower_below(flat, grid_triangles(*heights.shape), rail_points, BELOW_RAIL_M[lod])[:, 2].reshape(heights.shape)
            ground_grids[lod] = (local, heights)
            add_terrain(models[lod][far_look if lod == 2 else near], local, heights, skirt=terrain is not None, color=ground_color)
        here = prepared.get(key, [])
        if terrain and not covered and not here and key not in rails:
            continue
        if not covered:
            flat_meta = flat_meta or prov.meta("gelaende-fehlt", [], "assumed", 5, "Kein Geländemodell für diese Kachel, ebene Ersatzfläche.")
        bridged = []
        if terrain:
            looks = {0: near, 1: near, 2: far_look}
            for lod in pieces:
                add_formation(models[lod][looks[lod]], pieces[lod].get(key, []), corner, rail_points)
            if add_bridges(models, looks, plates, origin, corner, key):
                bridged = [prov.meta("bruecken", sorted({*terrain.source_ids, *ortho_sources}), "assumed", 5,
                                     "Brückendeck: Umriss aus dem Luftbild abgelesen, Höhe zwischen den Widerlagern gerade verbunden, Dicke und Übergang zum Gelände angenommen. Pfeiler und Geländer fehlen.")]
        for lod in STEPS:
            asset("terrain", lod, f"terrain{lod}", models[lod], [terrain_meta if covered else flat_meta] + ([photo_meta] if picture else []) + bridged,
                  texture_bytes(PIXELS_FAR if lod == 2 else pixels) if picture else 0)

        fixed = [0, 0]        # Dreiecke, die in Detailstufe 0 und 1 immer dabei sind
        if key in rails:
            asset("track", 0, "gleis", rails[key], [track_meta])
            asset("track", 1, "gleis-fern", rails_far[key], [track_meta])
            fixed = [fixed[0] + rails[key].triangles, fixed[1] + rails_far[key].triangles]
        if key in decks:
            asset("street", 0, "bahnsteige", decks[key], [deck_meta])
            assets.append({**assets[-1], "lod": 1})
            fixed = [f + decks[key].triangles for f in fixed]

        if here:
            metas = sorted({b["meta"] for b in here})
            limit = budgets["0"]["triangles"] - models[0].triangles - fixed[0]
            solid = Model()
            for b in here:
                if b["open_canopy"]:
                    canopies.add(solid, b["source"], origin, corner)
                else:
                    add_solid(solid, b["source"], origin, corner, b["low"], near, _facade(b))
            detailed = 0 < solid.triangles <= limit
            if not detailed:
                report.warn(f"{cid}: LoD2 hätte {solid.triangles} Dreiecke, erlaubt sind {max(limit, 0)}; Nahbereich zeigt Blöcke")
                solid = Model()
                for b in here:
                    if b["open_canopy"]:
                        canopies.add(solid, b["source"], origin, corner, supports=False)
                    else:
                        add_block(solid, b["ring"], b["low"], b["low"] + b["height"], corner, near, _facade(b))
            asset("buildings", 0, "gebaeude", solid, metas)
            blocks = Model()
            for b in here:
                if b["open_canopy"]:
                    canopies.add(blocks, b["source"], origin, corner)
                else:
                    add_block(blocks, b["ring"], b["low"], b["low"] + b["height"], corner, near, _facade(b))
            limit = budgets["1"]["triangles"] - models[1].triangles - fixed[1]
            big = sorted(here, key=lambda b: -b["area"])
            if blocks.triangles > limit:
                blocks = Model()
                for b in big:
                    if b["open_canopy"]:
                        detail = Model()
                        canopies.add(detail, b["source"], origin, corner, supports=False)
                        if blocks.triangles + detail.triangles <= limit:
                            canopies.add(blocks, b["source"], origin, corner, supports=False)
                        continue
                    if blocks.triangles + 10 > limit:
                        break
                    add_block(blocks, oriented_box(b["ring"]), b["low"], b["low"] + b["height"], corner, near, _facade(b))
                report.note(f"{cid}: Mittelbereich vereinfacht auf Rechtecke der größten Gebäude")
            if blocks.triangles:
                asset("buildings", 1, "bloecke", blocks, metas)
            far, limit = Model(), budgets["2"]["triangles"] - models[2].triangles
            for b in big:
                if b["open_canopy"]:
                    detail = Model()
                    canopies.add(detail, b["source"], origin, corner, supports=False)
                    if far.triangles + detail.triangles <= limit:
                        canopies.add(far, b["source"], origin, corner, supports=False)
                    continue
                if far.triangles + 10 > limit:
                    break
                add_block(far, oriented_box(b["ring"]), b["low"], b["low"] + b["height"], corner, color=_facade(b), wall="farbe")
            if far.triangles:
                asset("buildings", 2, "fern", far, metas)
            occluder = Model()
            for b in big[:60]:
                if b["area"] >= 100 and not b["open_canopy"]:
                    add_block(occluder, b["ring"], b["low"], b["low"] + b["height"], corner, wall="farbe")
            if occluder.triangles:
                asset("occluder", 0, "verdeckung", occluder, metas)
            for b in here:
                source = b["source"]
                roofed = detailed and source.lod >= 2 and any(kind == "roof" for kind, _ in source.surfaces)
                buildings.append({"id": b["id"], "chunk_id": cid, "source_object_id": source.object_id, "name": source.name,
                                  "footprint": [[float(x), float(y)] for x, y in b["ring"]], "ground_height_m": b["low"],
                                  "lod1": {"height_m": b["height"]},
                                  "lod2": {"asset_path": f"chunks/{cid}/gebaeude.res", "roof_type": ROOF_TYPES.get(source.roof_code, "other")} if roofed else None,
                                  "meta": b["meta"]})
        if key in railway_models:
            model = railway_models[key]
            # Coarser terrain LOD underestimates the narrow measured embankment;
            # keep the steel detail only in the fine near mesh rather than float.
            for lod in (0,):
                already = [a for a in assets if a["lod"] == lod]
                if (sum(a["triangles"] for a in already) + model.triangles <= budgets[str(lod)]["triangles"]
                        and sum(a["surfaces"] for a in already) + model.surfaces <= budgets[str(lod)]["surfaces"]):
                    asset("street", lod, f"eisenbahn{lod}", model, [railway_meta])
                    report.count("Eisenbahn-Schienenkopf-Dreiecke", model.triangles)
        # Do not sacrifice existing rail, platform or building LOD for extra road surfaces.
        if key in road_pieces:
            nearby_buildings = [building["ring"] for dx in (-1,0,1) for dy in (-1,0,1) for building in prepared.get((key[0]+dx,key[1]+dy), [])]
            for lod in (0, 1):
                local, heights = ground_grids[lod]
                street = road_mesh.model(road_pieces[key], corner, local, heights, nearby_buildings, near if picture else None)
                already = [a for a in assets if a["lod"] == lod]
                if street.triangles and sum(a["triangles"] for a in already) + street.triangles <= budgets[str(lod)]["triangles"] and sum(a["surfaces"] for a in already) + street.surfaces <= budgets[str(lod)]["surfaces"]:
                    asset("street", lod, f"fahrbahn{lod}", street, [road_meta] + ([photo_meta] if picture else []))
                    report.count("Fahrbahndreiecke", street.triangles)
                elif street.triangles:
                    report.count("Fahrbahn bleibt im Luftbild (Kachelbudget)")
        chunks.append({"id": cid, "height_min_m": round(min(heights_seen), 3), "height_max_m": round(max(heights_seen), 3), "assets": assets, "instances": []})

    if gaps:
        report.warn(f"Geländemodell hat {gaps} Lücken im 5-m-Raster; dort steht die mittlere Gleishöhe")

    keys = {c["id"]: tuple(map(int, c["id"].split("-")[1:])) for c in chunks}
    groups = defaultdict(list)
    for cid, key in keys.items():
        groups[key[0] // 4, key[1] // 4].append(cid)
    clusters = []
    for group, ids in sorted(groups.items()):
        cluster_id = f"cl-{group[0]}-{group[1]}"
        base = np.array(keys[ids[0]]) * CHUNK - offset
        mesh, metas, candidates = Model(), set(), []
        for cid in ids:
            corner = np.array(keys[cid]) * CHUNK - offset
            local, heights, _ = ground.grid(corner, 50.0 if terrain else CHUNK)
            add_terrain(mesh["farbe"], local, heights, offset=corner - base, skirt=False, color=OPEN_GROUND)
            metas.update(next(a["metas"] for a in next(c for c in chunks if c["id"] == cid)["assets"] if a["kind"] == "terrain"))
            candidates += prepared.get(keys[cid], [])
        for b in sorted(candidates, key=lambda b: -b["area"]):
            if b["open_canopy"]:
                detail = Model()
                canopies.add(detail, b["source"], origin, base, supports=False)
                if mesh.triangles + detail.triangles <= 4000:
                    canopies.add(mesh, b["source"], origin, base, supports=False)
                    metas.add(b["meta"])
                continue
            if mesh.triangles + 10 > 4000:
                break
            add_block(mesh, oriented_box(b["ring"]), b["low"], b["low"] + b["height"], base, color=_facade(b), wall="farbe")
            metas.add(b["meta"])
        path = f"clusters/{cluster_id}/fern.res"
        mesh.write(out / "geometry" / f"{path}.tvm")
        clusters.append({"id": cluster_id, "chunk_ids": ids, "asset": {"kind": "far", "lod": 3, "path": path, "triangles": mesh.triangles,
                                                                        "surfaces": 1, "texture_bytes": 0, "metas": sorted(metas)}})

    city = {"format": "tramverse.city", "format_version": format_version, "package_id": package_id,
            "grid": {"chunk_size_m": 250, "cluster_size_m": 1000, "crs": prov.crs}, "chunks": chunks, "clusters": clusters,
            "prototypes": [], "buildings": buildings, "visibility": visibility(track, origin, keys)}
    if ortho:
        report.stats["Kacheln mit Luftbild"] = pictured
    report.stats.update({"Kacheln": len(chunks), "Gebäude": len(buildings), "Gebäude mit LoD2": sum(1 for b in buildings if b["lod2"])})
    return city


def visibility(track, origin, keys):
    """Je 50 m Gleis die Kacheln im Umkreis. Ohne Verdeckungsrechnung, also eher zu viel als zu wenig."""
    positions = {n["id"]: n["position"] for n in track["nodes"]}
    out = []
    for s in track["segments"]:
        if s["status"] != "in_service":
            continue
        length = geo.alignment_length(s["alignment"])
        count = max(1, math.ceil(length / 50.0))
        for i in range(count):
            a, b = length * i / count, length * (i + 1) / count
            x, y, _, _ = geo.sample(tuple(positions[s["from_node"]][:2]), s["start_azimuth_deg"], s["alignment"], (a + b) / 2)
            x, y = x + origin["easting_m"], y + origin["northing_m"]
            seen = []
            for cid, key in keys.items():
                dx = max(key[0] * CHUNK - x, 0.0, x - (key[0] + 1) * CHUNK)
                dy = max(key[1] * CHUNK - y, 0.0, y - (key[1] + 1) * CHUNK)
                d = math.hypot(dx, dy)
                if d <= VIEW_M:
                    seen.append([cid, 0 if d <= NEAR_M else 1 if d <= MID_M else 2])
            out.append({"segment_id": s["id"], "from_m": round(a, 6), "to_m": round(b, 6) if i + 1 < count else round(length, 6),
                        "chunks": seen, "clusters": []})
    return out
