"""OSM-Straßenbahnwege -> Gleisgraph nach contracts/schemas/track-graph.schema.json.

OSM liefert Linienzüge mit Knicken. Der Vertrag verlangt Geraden und Bögen ohne Knick. Jede OSM-Kante wird deshalb
durch zwei tangential anschließende Kreisbögen (Biarc) ersetzt, die genau durch die OSM-Punkte gehen.
Die so entstehenden Radien sind Rekonstruktionen, keine Trassierungsdaten.
"""
import math
import re
from collections import Counter, defaultdict

import numpy as np

from .. import geometry as geo
from . import fit, operation
from .common import GeoImportError, slug, unique

THREE_WAY_DEG, THREE_WAY_M = 35.0, 2.0      # Öffnung und angenommener Abstand der beiden Zungen einer Dreiwegeweiche
LONG_M = 25.0                    # ab dieser Länge kann eine OSM-Kante als Gerade gelten
STRAIGHT_DEG = 8.0               # … wenn auch an ihren Enden kaum geknickt wird
PLATFORM_M = 30.0                # angenommene Bahnsteiglänge ohne Kante in OSM, je Stadt über platform_length_m änderbar
PLATFORM_TURN_DEG = 20.0         # weiter wird ein Bahnsteig nicht um die Ecke ins Gleis davor verlängert
STOP_SNAP_M = 10.0
GRADIENT_STEP_M = 10.0
LEVEL_M, FREE_M = 2.0, 3.5       # bis zum ersten Achsabstand liegen zwei Gleise gleich hoch, ab dem zweiten jedes für sich
LEVEL_STEP_M = 2.0
LEVEL_KEEP_M = 0.005             # so genau bildet das gespeicherte Profil die angeglichenen Höhen ab
LEVEL_MOST_M = 0.5               # mehr Höhenunterschied heißt: zwei Ebenen, nicht angleichen
SWITCH_SPEED_KMH = 15            # Annahme, passend zu nicht verschlossenen Weichen nach Regel T7


def _unit(v):
    n = math.hypot(*v)
    return (v[0] / n, v[1] / n) if n else (1.0, 0.0)


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1])


def _angle(a, b):
    """Winkel von a nach b, links positiv."""
    return math.atan2(a[0] * b[1] - a[1] * b[0], a[0] * b[0] + a[1] * b[1])


def _arc_to(p, t, q):
    """Bogen ab p mit Tangente t durch q: (Länge, Radius | None, Drehsinn)."""
    chord = _sub(q, p)
    length = math.hypot(*chord)
    alpha = _angle(t, chord)
    if abs(alpha) < 1e-6:
        return length, None, None
    return length * alpha / math.sin(alpha), length / (2 * math.sin(abs(alpha))), "left" if alpha > 0 else "right"


def biarc(p0, t0, p1, t1):
    """Zwei Bögen von (p0, t0) nach (p1, t1). Gibt eine Liste aus (Länge, Radius, Drehsinn) zurück."""
    v = _sub(p1, p0)
    if abs(_angle(t0, v)) < 1e-6 and abs(_angle(t1, v)) < 1e-6:
        return [(math.hypot(*v), None, None)]
    denom = 2.0 * (1.0 - (t0[0] * t1[0] + t0[1] * t1[1]))
    vt = v[0] * (t0[0] + t1[0]) + v[1] * (t0[1] + t1[1])
    vv = v[0] * v[0] + v[1] * v[1]
    if denom < 1e-12:
        along = v[0] * t1[0] + v[1] * t1[1]
        if along <= 0:
            raise GeoImportError("Gleisverlauf kehrt um, Daten prüfen")
        d = vv / (4.0 * along)
    else:
        d = (-vt + math.sqrt(vt * vt + denom * vv)) / denom
    q0 = (p0[0] + d * t0[0], p0[1] + d * t0[1])
    q1 = (p1[0] - d * t1[0], p1[1] - d * t1[1])
    joint = ((q0[0] + q1[0]) / 2, (q0[1] + q1[1]) / 2)
    return [_arc_to(p0, t0, joint), _arc_to(joint, _unit(_sub(q1, q0)), p1)]


def merge_elements(parts):
    out = []
    for length, radius, turn in parts:
        if length < 1e-7:
            continue
        if out and out[-1][2] == turn and (radius is None or abs(out[-1][1] - radius) <= 1e-4 * radius):
            out[-1] = (out[-1][0] + length, out[-1][1], turn)
        else:
            out.append((length, radius, turn))
    return [{"kind": "line", "length_m": round(l, 9)} if r is None else {"kind": "arc", "length_m": round(l, 9), "radius_m": round(r, 6), "turn": t} for l, r, t in out]


def _flip(direction):
    return {"forward": "backward", "backward": "forward", "both": "both"}[direction]


def _direction(tags):
    """(zugelassene Richtung zur Wegrichtung, aus der Quelle belegt?)"""
    if tags.get("oneway") in ("yes", "1", "true"):
        return "forward", True
    if tags.get("oneway") == "-1":
        return "backward", True
    preferred = tags.get("railway:preferred_direction")
    if preferred in ("forward", "backward", "both"):
        return preferred, True
    return "both", False


def _number(text):
    try:
        return float(str(text).split(";")[0].replace(",", "."))
    except ValueError:
        return None


# Näher liegende Punkte gelten als derselbe.
SAME_POINT_M = 0.05

# Getrennte Punkte zum Ein- und Aussteigen gehören zu einer Haltestelle.
STOP_PART = re.compile(r"\s*\((?:Einstieg|Ausstieg|Ankunft|Abfahrt)\)$")

# Kürzere Reste bis zum Kartenrand entfallen.
EDGE_MIN_M = 2.0


def _thin_profile(stations, heights, tolerance):
    """Kennungen der Stützstellen, die ein Höhenprofil auf tolerance genau halten (Douglas-Peucker)."""
    keep, open_spans = {0, len(stations) - 1}, [(0, len(stations) - 1)]
    while open_spans:
        i, k = open_spans.pop()
        worst, at = tolerance, None
        for j in range(i + 1, k):
            line = heights[i] + (heights[k] - heights[i]) * (stations[j] - stations[i]) / (stations[k] - stations[i])
            if abs(heights[j] - line) > worst:
                worst, at = abs(heights[j] - line), j
        if at is not None:
            keep.add(at)
            open_spans += [(i, at), (at, k)]
    return sorted(keep)


def level_tracks(segments, position, fixed=()):
    """Gleise, deren Schotterbetten sich überlappen, auf eine Höhe bringen, vor allem an Weichen.

    Jedes Segment folgt für sich dem Geländemodell, nebeneinander liegen sie dadurch um Zentimeter versetzt, und das höhere Bett
    verdeckt die Schienen des tieferen. Das längere Segment gibt die Höhe vor, Knotenhöhen bleiben, Brücken (fixed) auch."""
    cells = defaultdict(list)             # 4-m-Raster -> [(Ost, Nord, Höhe)] der schon festen Gleise
    for segment in sorted(segments, key=lambda s: (-geo.alignment_length(s["alignment"]), s["id"])):
        length = geo.alignment_length(segment["alignment"])
        start = position[segment["from_node"]]
        parts = segment["gradient"]
        base = lambda m: start[2] + geo.height_change(parts, m)
        stations = sorted({p["from_m"] for p in parts} | {length} | {float(m) for m in np.arange(0.0, length, LEVEL_STEP_M)})
        stations = [m for i, m in enumerate(stations) if i == 0 or m - stations[i - 1] > 0.01]
        stations[-1] = length
        points = [geo.sample(tuple(start[:2]), segment["start_azimuth_deg"], segment["alignment"], m)[:2] for m in stations]
        heights = [base(m) for m in stations]
        changed = False
        for i in range(1, len(stations) - 1):
            x, y = points[i]
            own, nearest, total, weight = heights[i], FREE_M, 0.0, 0.0
            for cx in (-1, 0, 1):
                for cy in (-1, 0, 1):
                    for ox, oy, oh in cells.get((int(x // 4) + cx, int(y // 4) + cy), ()):
                        d = math.hypot(x - ox, y - oy)
                        if d < FREE_M and abs(oh - own) < LEVEL_MOST_M:
                            nearest = min(nearest, d)
                            w = 1.0 / (d + 0.2) ** 2
                            total, weight = total + oh * w, weight + w
            if weight and segment["id"] not in fixed:
                pull = min(1.0, (FREE_M - nearest) / (FREE_M - LEVEL_M))
                heights[i] = own + pull * (total / weight - own)
                changed = changed or abs(heights[i] - own) > 0.002
        if changed:
            segment["gradient"] = []
            keep = _thin_profile(stations, heights, LEVEL_KEEP_M)
            for i, k in zip(keep, keep[1:]):
                a, b = stations[i], stations[k]
                g = round((heights[k] - heights[i]) / (b - a) * 1000, 6)
                segment["gradient"].append({"from_m": round(a, 6), "to_m": round(b, 6), "start_permille": g, "end_permille": g})
            # Was weiter unten gilt, ist das vereinfachte Profil, das im Paket steht.
            heights = [float(h) for h in np.interp(stations, [stations[i] for i in keep], [heights[i] for i in keep])]
        # Auch die Stützstellen dazwischen eintragen, damit ein schräg kreuzendes Gleis sie findet.
        for i in range(len(stations) - 1):
            for t in (0.0, 0.5):
                x, y = (points[i][k] + t * (points[i + 1][k] - points[i][k]) for k in (0, 1))
                cells[int(x // 4), int(y // 4)].append((x, y, heights[i] + t * (heights[i + 1] - heights[i])))
        x, y = points[-1]
        cells[int(x // 4), int(y // 4)].append((x, y, heights[-1]))


def single_track_groups(segments):
    """Eingleisige Gleise, die ohne Weiche aneinanderstoßen, bilden einen Abschnitt, sonst stünden sich zwei Bahnen darin gegenüber.

    Je Abschnitt (Segmente, Einfahrtsknoten). Ein Abschnitt hat laut Vertrag zwei Einfahrten, an Weichen beginnt deshalb ein neuer."""
    both = {s["id"]: s for s in segments if s["status"] == "in_service" and s["direction"] == "both"}
    at = {}
    for s in segments:
        for node in (s["from_node"], s["to_node"]):
            at.setdefault(node, []).append(s["id"])
    joint = {node for node, ids in at.items() if len(ids) == 2 and ids[0] != ids[1] and all(sid in both for sid in ids)}
    out, seen = [], set()
    for first in both:
        if first in seen:
            continue
        group, waiting = [], [first]
        seen.add(first)
        while waiting:
            sid = waiting.pop(0)
            group.append(sid)
            for node in (both[sid]["from_node"], both[sid]["to_node"]):
                for other in at[node] if node in joint else ():
                    if other not in seen:
                        seen.add(other)
                        waiting.append(other)
        nodes = dict.fromkeys(n for sid in group for n in (both[sid]["from_node"], both[sid]["to_node"]))
        ends = [n for n in nodes if n not in joint]
        out.append((group, ends or list(nodes)[:2]))          # ein Ring ohne Weiche hat kein Ende
    return out


class TrackBuilder:
    def __init__(self, extract, projector, bbox, terrain, prov, origin, config, report):
        self.x, self.prov, self.report, self.terrain = extract, prov, report, terrain
        self.origin, self.config = origin, config
        self.bbox = bbox
        ids = sorted(extract.nodes)
        if ids:
            lon = [extract.nodes[i][0] for i in ids]
            lat = [extract.nodes[i][1] for i in ids]
            east, north = projector.wgs84(lon, lat)
            self.world = {i: (float(e), float(n)) for i, e, n in zip(ids, east, north)}
        else:
            self.world = {}
        self.street_speed = config.get("street_speed")
        self.speed_zones = []
        for zone in config.get("speed_zones", []):
            (w, e), (s, n) = projector.wgs84([zone["bbox"][0], zone["bbox"][2]], [zone["bbox"][1], zone["bbox"][3]])
            self.speed_zones.append((float(w), float(s), float(e), float(n), zone["speed_kmh"]))
        self.segments_out = []
        self.chains = []
        self.smoothed_from = {}
        self.platform_width = {}

    # --- Graph ------------------------------------------------------------------
    def inside(self, node_id):
        lon, lat, _ = self.x.nodes[node_id]
        w, s, e, n = self.bbox
        return w <= lon <= e and s <= lat <= n

    def _to_edge(self, refs):
        """Wo ein Weg den Ausschnitt verlässt, endet das Gleis am Rand statt am letzten Punkt davor. Der neue Punkt liegt auf der Geraden."""
        out = refs[:1]
        for u, v in zip(refs, refs[1:]):
            if u in self.world and v in self.world and self.inside(u) != self.inside(v):
                a, b = (u, v) if self.inside(u) else (v, u)
                (lon, lat, _), (far_lon, far_lat, _) = self.x.nodes[a], self.x.nodes[b]
                w, s, e, n = self.bbox
                share = min([(edge - at) / (to - at) for at, to, low, high in ((lon, far_lon, w, e), (lat, far_lat, s, n))
                             for edge in (low, high) if to != at and (edge - at) / (to - at) >= 0.0 and not low <= to <= high])
                share *= 1.0 - 1e-9          # sicher innerhalb
                near, far = self.world[a], self.world[b]
                point = (near[0] + share * (far[0] - near[0]), near[1] + share * (far[1] - near[1]))
                if math.dist(near, point) >= EDGE_MIN_M:
                    key = min(0, min(k for k in self.x.nodes if isinstance(k, int))) - 1
                    self.x.nodes[key] = (lon + share * (far_lon - lon), lat + share * (far_lat - lat), {})
                    self.world[key] = point
                    self.report.count("Gleise bis zum Kartenrand verlängert")
                    out.append(key)
            out.append(v)
        return out

    def _merge_twins(self):
        """Zwei Punkte eines Weges an derselben Stelle rissen das Gleis auf. Der freie Punkt entfällt, seine Merkmale gehen auf den Nachbarn über."""
        uses = Counter(n for refs, tags in self.x.ways.values() if tags.get("railway") == "tram" for n in set(refs))
        for way_id, (refs, tags) in list(self.x.ways.items()):
            if tags.get("railway") != "tram":
                continue
            out = refs[:1]
            for v in refs[1:]:
                u = out[-1]
                if u == v or u not in self.world or v not in self.world or math.dist(self.world[u], self.world[v]) >= SAME_POINT_M:
                    out.append(v)
                    continue
                gone, kept = (v, u) if uses[v] == 1 and v != refs[-1] else (u, v)
                if uses[gone] != 1 or gone == refs[0] or self.x.nodes[gone][2] and self.x.nodes[kept][2]:
                    out.append(v)
                    continue
                lon, lat, own = self.x.nodes[kept]
                self.x.nodes[kept] = (lon, lat, own or self.x.nodes[gone][2])
                self.x.nodes[gone] = (*self.x.nodes[gone][:2], {})
                if ("n", gone) in self.x.source_of:
                    self.x.source_of[("n", kept)] = self.x.source_of[("n", gone)]
                out[-1] = kept
                self.report.count("Deckungsgleiche Gleispunkte zusammengelegt")
            self.x.ways[way_id] = (out, tags)

    def graph(self):
        areas = [w for w, (_, tags) in self.x.ways.items() if tags.get("railway") == "tram" and ("landuse" in tags or tags.get("area") == "yes")]
        for way_id in areas:                      # Umriss eines Gleisfelds, kein Gleis
            del self.x.ways[way_id]
            self.report.note(f"Weg {way_id}: Fläche statt Gleis, übersprungen")
        self._merge_twins()
        self.xy, self.adj, self.tags_of, self.cut = {}, defaultdict(dict), {}, set()
        for way_id in sorted(self.x.ways):
            refs, tags = self.x.ways[way_id]
            kind = tags.get("railway")
            if kind == "tram" and self.config.get("track_to_edge"):
                refs = self._to_edge(refs)
            if kind != "tram":
                if kind in ("construction", "disused", "abandoned", "proposed", "razed") and "tram" in (tags.get(kind), tags.get(f"{kind}:railway")):
                    self.report.count(f"Wege übersprungen ({kind})")
                continue
            direction, known = _direction(tags)
            source = self.x.source_of.get(("w", way_id))
            for u, v in zip(refs, refs[1:]):
                if u == v or u not in self.world or v not in self.world:
                    continue
                if not (self.inside(u) and self.inside(v)):
                    self.cut.update(n for n in (u, v) if self.inside(n))
                    continue
                edge = {"from": u, "tags": tags, "way": way_id, "direction": direction, "known": known, "source": source}
                if v in self.adj[u] and self.adj[u][v]["tags"].get("service") in operation.SERVICE and tags.get("service") not in operation.SERVICE:
                    self.report.note(f"Weg {way_id}: teilt sich die Kante {u}–{v} mit einer Gleisverbindung, das Streckengleis geht vor")
                elif math.dist(self.world[u], self.world[v]) < SAME_POINT_M or v in self.adj[u]:
                    self.report.warn(f"Weg {way_id}: doppelte oder deckungsgleiche Punkte bei Knoten {u}")
                    continue
                self.adj[u][v] = self.adj[v][u] = edge
        for node in [n for n in self.adj if not self.adj[n]]:
            del self.adj[node]
        if not self.adj:
            raise GeoImportError("Keine Straßenbahngleise (railway=tram) im gewählten Ausschnitt")
        for node in self.adj:
            self.xy[node] = self.world[node]
            self.tags_of[node] = self.x.nodes[node][2]
        self.crossing_keys = defaultdict(list)
        for node in sorted(n for n in self.adj if len(self.adj[n]) >= 4):
            self._split(node)

    def _three_way(self, node, near):
        """Dreiwegeweiche in zwei einfache Weichen zerlegen: Der äußere Zweig geht kurz vor den beiden anderen ab."""
        d = {n: _unit(_sub(self.xy[n], self.xy[node])) for n in near}
        fits = [n for n in near if all(abs(_angle(d[n], d[m])) > math.radians(180 - THREE_WAY_DEG) for m in near if m != n)]
        if len(fits) != 1:
            return False
        tip, = fits
        ahead = (-d[tip][0], -d[tip][1])
        legs = sorted((n for n in near if n != tip), key=lambda n: _angle(ahead, d[n]))
        if _angle(d[legs[0]], d[legs[2]]) > math.radians(THREE_WAY_DEG):
            return False
        first = legs[0] if _angle(d[legs[0]], d[legs[1]]) > _angle(d[legs[1]], d[legs[2]]) else legs[2]
        back = min(THREE_WAY_M, math.dist(self.xy[node], self.xy[tip]) / 2)
        key = (node, 1)
        self.xy[key], self.tags_of[key] = (self.xy[node][0] + d[tip][0] * back, self.xy[node][1] + d[tip][1] * back), {}
        for n in (tip, first):                    # hängen jetzt am vorgezogenen Punkt
            edge = self.adj[node].pop(n)
            del self.adj[n][node]
            if n == tip:
                link = dict(edge)
                link["from"] = node if edge["from"] == node else key
                self.adj[node][key] = self.adj[key][node] = link
            if edge["from"] == node:
                edge["from"] = key
            self.adj[key][n] = self.adj[n][key] = edge
        self.report.count("Dreiwegeweichen, angenommen als zwei Weichen hintereinander")
        return True

    def _split(self, node):
        near = self.neighbours(node)
        pairs = None
        if len(near) == 4:
            d = {n: _unit(_sub(self.xy[n], self.xy[node])) for n in near}
            first = near[0]
            partner = max(near[1:], key=lambda n: abs(_angle(d[first], d[n])))
            rest = [n for n in near if n not in (first, partner)]
            options = [[(first, partner), tuple(rest)]]
            # Passt der gerade Gegenüber zum ersten Ende nicht zu den übrigen beiden, kann eine andere Paarung beide gerade führen.
            options += [[(first, other), tuple(n for n in near[1:] if n != other)] for other in near[1:] if other != partner]
            straight = [min(abs(_angle(d[a], d[b])) for a, b in option) for option in options]
            best = 0 if straight[0] > math.radians(150) else max(range(len(options)), key=straight.__getitem__)
            if straight[best] > math.radians(150):
                pairs = options[best]
        if pairs is None and len(near) == 4 and self._three_way(node, near):
            return
        if pairs is None:
            self.report.warn(f"Knoten {node}: {len(near)} Gleisenden lassen sich nicht zuordnen, Gleise dort getrennt – von Hand nacharbeiten")
            pairs = [(n,) for n in near]
        elif self.tags_of[node].get("railway") == "switch":
            self.report.warn(f"Knoten {node}: Kreuzungsweiche wird als Kreuzung übernommen – von Hand nacharbeiten")
        for number, group in enumerate(pairs, 1):
            key = (node, number)
            self.xy[key], self.tags_of[key] = self.xy[node], self.tags_of[node]
            for n in group:
                edge = self.adj[node][n]
                if edge["from"] == node:
                    edge["from"] = key
                self.adj[key][n] = self.adj[n][key] = edge
                del self.adj[n][node]
            if len(group) == 2:
                self.crossing_keys[node].append(key)
        del self.adj[node]

    @staticmethod
    def osm_id(vertex):
        """OSM-Nummer eines Knotens, None bei Zwischenpunkten der Glättung."""
        if isinstance(vertex, tuple):
            return None if vertex[0] == "fit" else vertex[0]
        return vertex

    @classmethod
    def label(cls, vertex):
        """o und OSM-Nummer oder p und laufende Nummer, wenn die Quelle keine OSM-Nummer nennt."""
        number = cls.osm_id(vertex)
        return f"p{-number}" if isinstance(number, int) and number < 0 else f"o{number}"

    def neighbours(self, v):
        return sorted(self.adj[v], key=repr)

    # --- Tangenten --------------------------------------------------------------
    def _straight(self, a, b):
        return math.dist(self.xy[a], self.xy[b]) >= LONG_M and max(self.bend[a], self.bend[b]) < math.radians(STRAIGHT_DEG)

    def _through(self, a, v, b):
        """Tangente im Punkt v für die Durchfahrt a -> v -> b."""
        u1, u2 = _unit(_sub(self.xy[v], self.xy[a])), _unit(_sub(self.xy[b], self.xy[v]))
        l1, l2 = math.dist(self.xy[a], self.xy[v]), math.dist(self.xy[v], self.xy[b])
        if abs(_angle(u1, u2)) < 1e-6:
            return u1
        first = self._straight(a, v) and l1 > 2 * l2
        second = self._straight(v, b) and l2 > 2 * l1
        if first != second:
            return u1 if first else u2
        # Tangente des Kreises durch a, v, b
        return _unit((l2 * u1[0] + l1 * u2[0], l2 * u1[1] + l1 * u2[1]))

    def _ahead(self, v, n, distance=10.0):
        """Punkt etwa distance Meter weit in Richtung n."""
        previous, current, run = v, n, math.dist(self.xy[v], self.xy[n])
        while run < distance and len(self.adj[current]) == 2:
            following = next(x for x in self.adj[current] if x != previous)
            run += math.dist(self.xy[current], self.xy[following])
            previous, current = current, following
        return self.xy[current]

    def tangents(self):
        self.bend = {}
        for v in self.adj:
            if len(self.adj[v]) == 2:
                a, b = self.neighbours(v)
                self.bend[v] = abs(_angle(_sub(self.xy[v], self.xy[a]), _sub(self.xy[b], self.xy[v])))
            else:
                self.bend[v] = 0.0
        self.out = {}
        self.switch_tip = {}
        for v in sorted(self.adj, key=repr):
            near = self.neighbours(v)
            if len(near) == 2:
                a, b = near
                t = self._through(a, v, b)
                self.out[v, b], self.out[v, a] = t, (-t[0], -t[1])
            elif len(near) == 3:
                d = {n: _unit(_sub(self._ahead(v, n), self.xy[v])) for n in near}
                tip = max(near, key=lambda n: min(abs(_angle(d[n], d[m])) for m in near if m != n))
                if min(abs(_angle(d[tip], d[m])) for m in near if m != tip) < math.radians(150):
                    self.report.warn(f"Knoten {self.osm_id(v)}: Weichenspitze nicht eindeutig – prüfen")
                branches = [n for n in near if n != tip]
                main = max(branches, key=lambda n: abs(_angle(d[tip], d[n])))
                t = self._through(tip, v, main)
                self.out[v, tip] = (-t[0], -t[1])
                for n in branches:
                    self.out[v, n] = t
                self.switch_tip[v] = tip
        for v in sorted(self.adj, key=repr):
            if len(self.adj[v]) != 1:
                continue
            n = next(iter(self.adj[v]))
            chord = _unit(_sub(self.xy[n], self.xy[v]))
            if (n, v) in self.out and len(self.adj[n]) > 1:
                arriving = (-self.out[n, v][0], -self.out[n, v][1])   # Fahrtrichtung v -> n am Punkt n
                dot = arriving[0] * chord[0] + arriving[1] * chord[1]
                self.out[v, n] = (2 * dot * chord[0] - arriving[0], 2 * dot * chord[1] - arriving[1])
            else:
                self.out[v, n] = chord

    # --- Ketten zwischen Netzknoten ----------------------------------------------
    def signature(self, u, v):
        e = self.adj[u][v]
        t = e["tags"]
        direction = e["direction"] if e["from"] == u else _flip(e["direction"])
        return (direction, "depot" if t.get("service") == "yard" else "in_service", t.get("maxspeed"), t.get("bridge"), t.get("tunnel"),
                t.get("electrified"), t.get("voltage"), t.get("surface"), t.get("embedded"), bool(t.get("highway")), e["source"], e["known"])

    def walk(self):
        breaks = {v for v in self.adj if len(self.adj[v]) != 2}
        for v in self.adj:
            if len(self.adj[v]) == 2:
                a, b = self.neighbours(v)
                if self.signature(a, v) != self.signature(v, b):
                    breaks.add(v)
        done = set()

        def follow(start, second):
            chain = [start, second]
            done.add(frozenset((start, second)))
            while chain[-1] not in breaks and chain[-1] != start:
                following = next(x for x in self.adj[chain[-1]] if x != chain[-2])
                done.add(frozenset((chain[-1], following)))
                chain.append(following)
            return chain

        chains = []
        for start in sorted(breaks, key=repr):
            for n in self.neighbours(start):
                if frozenset((start, n)) not in done:
                    chains.append(follow(start, n))
        for v in sorted(self.adj, key=repr):  # Ringe ohne einen einzigen Netzknoten
            for n in self.neighbours(v):
                if frozenset((v, n)) not in done:
                    breaks.add(v)
                    chains.append(follow(v, n))
        final = []
        for chain in chains:
            if chain[0] == chain[-1] and len(chain) > 2:  # Schleife auf denselben Knoten: in der Mitte teilen
                middle = len(chain) // 2
                breaks.add(chain[middle])
                final += [chain[:middle + 1], chain[middle:]]
            else:
                final.append(chain)
        for chain in final:
            if self.signature(chain[0], chain[1])[0] == "backward":
                chain.reverse()
        self.chains, self.breaks = sorted(final, key=repr), breaks

    # --- Höhe ---------------------------------------------------------------------
    def node_heights(self, vertices):
        east = np.array([self.xy[v][0] for v in vertices])
        north = np.array([self.xy[v][1] for v in vertices])
        if self.terrain is None:
            self.report.warn("Kein Geländemodell: alle Gleishöhen sind 0 und damit unbrauchbar")
            return {v: 0.0 for v in vertices}, set(vertices)
        values = self.terrain.rail_level(east, north) - self.origin["height_m"]
        missing = {v for v, h in zip(vertices, values) if np.isnan(h)}
        known = [float(h) for h in values if not np.isnan(h)]
        fallback = float(np.median(known)) if known else 0.0
        if missing:
            self.report.warn(f"{len(missing)} Gleisknoten liegen außerhalb des Geländemodells, Höhe dort nur geschätzt")
        return {v: round(fallback if np.isnan(h) else float(h), 4) for v, h in zip(vertices, values)}, missing

    def gradient(self, start_xy, azimuth, alignment, length, h0, h1, linear):
        if linear and self.terrain is not None and self.terrain.bridges:      # beschriebene Brücke: das Deck gibt die Höhe vor
            x, y, _, _ = geo.sample(start_xy, azimuth, alignment, length / 2)
            linear = bool(np.isnan(self.terrain.deck(x, y)))
        count = 1 if linear or self.terrain is None else max(1, math.ceil(length / GRADIENT_STEP_M))
        s = np.linspace(0.0, length, count + 1)
        heights = np.linspace(h0, h1, count + 1)
        if count > 1:
            points = [geo.sample(start_xy, azimuth, alignment, float(x)) for x in s]
            raw = self.terrain.rail_level([p[0] for p in points], [p[1] for p in points]) - self.origin["height_m"]
            good = ~np.isnan(raw)
            if good.any():
                raw = np.interp(s, s[good], raw[good])
                padded = np.pad(raw, 2, mode="edge")
                heights = np.convolve(padded, np.ones(5) / 5, mode="valid")
            heights[0], heights[-1] = h0, h1
        parts = []
        for i in range(count):
            a, b = round(float(s[i]), 6), round(float(s[i + 1]), 6) if i + 1 < count else round(length, 6)
            g = round(float((heights[i + 1] - heights[i]) / (s[i + 1] - s[i]) * 1000), 6)
            parts.append({"from_m": a, "to_m": b, "start_permille": g, "end_permille": g})
        return parts

    # --- Ausgabe ------------------------------------------------------------------
    def build(self):
        self.graph()
        self.tangents()
        if self.config.get("infer_directions", True):
            checked, agreed = operation.infer_directions(self)
            if checked:
                self.report.stats["Rechtsfahrregel an Wegen mit bekannter Richtung bestätigt"] = f"{agreed} von {checked}"
            if agreed < checked:
                self.report.warn(f"Rechtsfahrregel widerspricht {checked - agreed} Wegen mit bekannter Richtung – Fahrtrichtungen prüfen")
        smooth = self.config.get("smooth")
        if smooth:
            worst, typical, tightest = fit.smooth(self, smooth["min_radius_m"], smooth["tolerance_m"])
            self.report.stats["Glättung: größte Verschiebung eines OSM-Punkts m"] = round(worst, 2)
            self.report.stats["Glättung: mittlere Verschiebung m"] = round(typical, 2)
            self.tangents()
        self.walk()
        captured = self.x.timestamp[:10] if self.x.timestamp else None
        if not captured:
            self.report.warn("OSM-Daten ohne Zeitstempel: Stand unbekannt, bitte source_date in der Quelle eintragen")
        osm_sources = sorted({e["source"] for near in self.adj.values() for e in near.values()})
        dgm_sources = self.config["dgm_sources"]
        meta = self.prov.meta
        m_track = meta("gleis-osm", osm_sources + dgm_sources, "single_source", 4,
                       "Lage aus OpenStreetMap, Radien rekonstruiert, Höhe aus dem Geländemodell. Bahnkörper nicht belegt.", captured)
        m_derived = meta("gleis-osm-richtung", osm_sources + dgm_sources, "derived", 4,
                         "Wie gleis-osm. Die Fahrtrichtung steht nicht in OSM, sie ist aus der Lage zum Gegengleis abgeleitet (Rechtsverkehr).", captured)
        m_unknown = meta("unbekannt", [], "unknown", 5, "Wert nicht belegt.")
        m_speed = meta("tempo-angenommen", [], "assumed", 5, "Geschwindigkeit angenommen, kein Nachweis.")
        m_street = meta("tempo-strasse", osm_sources, "assumed", 4, "Am Gleis nennt OSM kein Tempo. Übernommen ist das der Straße, in der es liegt. Dass es dort liegt, folgt aus dem Abstand und ist angenommen.", captured)
        m_switch = meta("weiche-angenommen", osm_sources, "assumed", 4, "Weichenlage aus OSM, Antrieb, Verschluss und Weichentempo nicht belegt.", captured)
        m_single = meta("richtung-offen", [], "assumed", 5, "Fahrtrichtung nicht in der Quelle, als zweirichtig übernommen.")

        ends = sorted({v for c in self.chains for v in (c[0], c[-1])}, key=repr)
        heights, _ = self.node_heights(ends)
        node_id, used = {}, set()
        nodes = []
        for v in ends:
            node_id[v] = unique(f"nd-{self.label(v)}", used)
            degree = len(self.adj[v])
            kind = "switch" if degree == 3 else "joint" if degree == 2 else "boundary" if self.osm_id(v) in self.cut else "end"
            e, n = self.xy[v]
            nodes.append({"id": node_id[v], "kind": kind, "meta": m_track,
                          "position": [round(e - self.origin["easting_m"], 4), round(n - self.origin["northing_m"], 4), heights[v]]})
        position = {n["id"]: n["position"] for n in nodes}

        segments, self.place, self.segment_end, seg_used, self.structures = [], defaultdict(list), {}, set(), set()
        deviations, radii, speeds = [], [], {}
        for chain in self.chains:
            direction, status, maxspeed, bridge, tunnel, electrified, voltage, surface, embedded, highway, _, known = self.signature(chain[0], chain[1])
            second = next(self.label(v) for v in chain[1:] if self.osm_id(v) is not None)
            sid = unique(f"sg-{self.label(chain[0])}-{second}", seg_used)
            parts, marks = [], [0.0]
            headings = [self.out[u, v] for u, v in zip(chain, chain[1:])] + [(-self.out[chain[-1], chain[-2]][0], -self.out[chain[-1], chain[-2]][1])]
            knots = range(len(chain))
            if smooth:
                fixed = [i for i, v in enumerate(chain) if self.osm_id(v) in self.crossing_keys or self.tags_of[v].get("railway") == "tram_stop"]
                knots = fit.thin([self.xy[v] for v in chain], headings, fixed, {i for i in (0, len(chain) - 1) if chain[i] in self.switch_tip}, biarc)
            for i, j in zip(knots, knots[1:]):
                pieces = biarc(self.xy[chain[i]], headings[i], self.xy[chain[j]], headings[j])
                parts += pieces
                share = np.cumsum([math.dist(self.xy[u], self.xy[v]) for u, v in zip(chain[i:j], chain[i + 1:j + 1])])
                marks += [marks[i] + float(x) / float(share[-1]) * sum(p[0] for p in pieces) for x in share]
            alignment = merge_elements(parts)
            length = geo.alignment_length(alignment)
            a, b = node_id[chain[0]], node_id[chain[-1]]
            tx, ty = self.out[chain[0], chain[1]]
            azimuth = round(math.degrees(math.atan2(tx, ty)) % 360.0, 9) % 360.0
            start = tuple(position[a][:2])
            start_world = (start[0] + self.origin["easting_m"], start[1] + self.origin["northing_m"])
            x, y, _, _ = geo.sample(start, azimuth, alignment, length)
            gap = math.hypot(x - position[b][0], y - position[b][1])
            if gap > 0.05:
                self.report.warn(f"{sid}: Rechenfehler der Trassierung {gap:.3f} m")
            raw_line = [v for v in chain if v in self.smoothed_from] if smooth else chain
            deviations.append((self._deviation(start_world, azimuth, alignment, length, raw_line), sid))
            radii += [(e["radius_m"], sid) for e in alignment if e["kind"] == "arc"]
            limit = _number(maxspeed) if maxspeed else None
            if not limit or limit > 120:
                east, north, _, _ = geo.sample(start_world, azimuth, alignment, length / 2)
                zone = next((kmh for w, s, e, n, kmh in self.speed_zones if w <= east <= e and s <= north <= n), None)
                street = None
                if zone is None and self.street_speed:
                    street = self.street_speed([geo.sample(start_world, azimuth, alignment, float(s))[:2]
                                                for s in np.linspace(0.0, length, max(3, int(length / 5) + 1))])
                limit = zone or street or self.config["default_speed_kmh"]
                speed_meta, limit = m_street if street else m_speed, float(limit)
                if street:
                    self.report.count("Segmente mit Tempo der Straße daneben (angenommen)")
            else:
                speed_meta = m_track
            sections = operation.speed_sections(alignment, limit)
            electric = electrified != "no"
            surfaces = {"asphalt": "asphalt", "concrete": "concrete", "paving_stones": "paving", "sett": "paving", "concrete:plates": "concrete", "grass": "grass", "gravel": "ballast"}
            travel = "both" if direction == "both" else "forward"
            bed = surfaces.get(surface, "unknown")
            if bed == "unknown" and self.config.get("in_road") and not (bridge or tunnel) and self.config["in_road"](
                    [geo.sample(start_world, azimuth, alignment, float(s))[:2] for s in np.linspace(0.0, length, max(3, int(length / 5) + 1))]):
                bed = self.config["street_track_surface"]
                self.report.count("Segmente in der Fahrbahn, Belag angenommen")
            for area in self.config.get("paved_areas", []):     # vor Ort gesehener Belag geht vor
                if any(math.hypot(*_sub(geo.sample(start_world, azimuth, alignment, float(s))[:2], area[:2])) <= area[2]
                       for s in np.linspace(0.0, length, max(3, int(length / 3) + 1))):
                    bed = area[3]
                    self.report.count("Segmente mit vor Ort gesehenem Belag")
            segments.append({
                "id": sid, "from_node": a, "to_node": b, "start_azimuth_deg": azimuth, "alignment": alignment,
                "gradient": self.gradient(start_world, azimuth, alignment, length, position[a][2], position[b][2], bool(bridge or tunnel)),
                "direction": travel, "track_body": "street" if embedded == "yes" or highway else "separate", "surface": bed, "status": status,
                "speed": sections,
                "overhead": [{"from_m": 0, "to_m": round(length, 6), "kind": "trolley_wire" if electric else "none",
                              "feeding_section_id": "fd-import" if electric else None,
                              "contact_wire_height_m": {"value": None, "meta": m_unknown} if electric else None}],
                "meta": m_derived if known == "derived" else m_track})
            speeds[sid] = (sections, speed_meta if len(sections) == 1 else m_speed, travel, length)
            if bridge or tunnel:
                self.structures.add(sid)
                self.report.note(f"{sid}: {'Brücke' if bridge else 'Tunnel'} – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell")
            if not known and status == "in_service":
                self.report.count("Segmente ohne Richtungsangabe")
            for v, s in zip(chain, marks):
                if self.osm_id(v) is not None:
                    self.place[self.osm_id(v)].append((sid, min(s, length), v))
            self.segment_end[chain[0], chain[1]] = (sid, "start")
            self.segment_end[chain[-1], chain[-2]] = (sid, "end")
        level_tracks(segments, position, self.structures)
        self.segments_out = segments
        self.length = {s["id"]: geo.alignment_length(s["alignment"]) for s in segments}
        self.by_id = {s["id"]: s for s in segments}
        self.position = position

        switches = []
        for v, tip in sorted(self.switch_tip.items(), key=repr):
            if v not in node_id:
                continue
            tip_end = self.segment_end[v, tip]
            forward = (-self.out[v, tip][0], -self.out[v, tip][1])
            angles = {n: _angle(forward, _unit(_sub(self._ahead(v, n, 15.0), self.xy[v]))) for n in self.neighbours(v) if n != tip}
            left, right = sorted(angles, key=lambda n: -angles[n])
            limit = math.radians(2)
            if abs(angles[left]) <= limit < abs(angles[right]):
                sides = {left: "straight", right: "right"}
            elif abs(angles[right]) <= limit < abs(angles[left]):
                sides = {left: "left", right: "straight"}
            elif angles[left] * angles[right] < 0:
                sides = {left: "left", right: "right"}
            elif angles[left] > 0:
                sides = {left: "left", right: "straight"}
            else:
                sides = {left: "straight", right: "right"}
            switches.append({"id": f"sw-{node_id[v][3:]}", "node_id": node_id[v], "tip": {"segment_id": tip_end[0], "end": tip_end[1]},
                             "drive": "unknown", "locked": None, "default_side": None, "meta": m_switch,
                             "branches": [{"segment_id": self.segment_end[v, n][0], "end": self.segment_end[v, n][1], "side": sides[n],
                                           "max_speed_kmh": SWITCH_SPEED_KMH} for n in (left, right)]})

        for switch in switches:   # gegen die Spitze gilt das Weichentempo
            sid, end = switch["tip"]["segment_id"], switch["tip"]["end"]
            facing = {"end": "forward", "start": "backward"}[end]
            if speeds[sid][2] not in (facing, "both"):
                continue
            length = speeds[sid][3]
            zones = [(sid, max(0.0, length - 2.0) if end == "end" else 0.0, length if end == "end" else min(2.0, length))]
            zones += [(b["segment_id"], *((0.0, min(10.0, speeds[b["segment_id"]][3])) if b["end"] == "start" else
                                         (max(0.0, speeds[b["segment_id"]][3] - 10.0), speeds[b["segment_id"]][3]))) for b in switch["branches"]]
            for zone, a, z in zones:
                speeds[zone] = (operation.cap(speeds[zone][0], a, z, operation.SWITCH_KMH), m_speed, *speeds[zone][2:])
        for s in segments:
            sections, used_meta, travel, length = speeds[s["id"]]
            marks = [0] + [round(z, 4) for _, z, _ in sections[:-1]] + [round(length, 6)]
            s["speed"] = [{"from_m": a, "to_m": z, "direction": travel, "limit_kmh": v, "basis": "assumed", "meta": used_meta}
                          for a, z, (_, _, v) in zip(marks, marks[1:], sections)]

        def span(node, sid, at, half):
            return {"segment_id": sid, "from_m": round(max(0.0, at - half), 4), "to_m": round(min(self.length[sid], at + half), 4)}

        crossings = []
        for node, keys in sorted(self.crossing_keys.items()):
            spots = [self.place[node][i] for i in range(len(self.place[node]))]
            tracks, seen = [], set()
            for sid, at, v in spots:
                if v in keys and v not in seen:
                    seen.add(v)
                    tracks.append(span(node, sid, at, 2.0))
            if len(tracks) == 2:
                crossings.append({"id": f"cx-{self.label(node)}", "kind": "tram", "tracks": tracks, "protection": "unknown", "meta": m_track})
        for node in sorted(self.place):
            kind = {"tram_level_crossing": "road", "level_crossing": "road", "tram_crossing": "pedestrian", "crossing": "pedestrian"}.get(self.x.nodes[node][2].get("railway"))
            if kind:
                sid, at, _ = self.place[node][0]
                # Derselbe OSM-Knoten kann zugleich Gleiskreuzung und Überweg sein.
                suffix = "-weg" if any(c["id"] == f"cx-{self.label(node)}" for c in crossings) else ""
                crossings.append({"id": f"cx-{self.label(node)}{suffix}", "kind": kind, "tracks": [span(node, sid, at, 5.0)], "protection": "unknown", "meta": m_track})

        paths = operation.Paths({"nodes": nodes, "segments": segments, "switches": switches}, self.length)
        stops, platforms = self._stops(m_track, m_unknown, captured, osm_sources, paths)
        sections = [{"id": "ss-" + group[0][3:], "segment_ids": group, "protection": "unknown", "entries": [{"node_id": n, "signal_id": None} for n in entries], "meta": m_single}
                    for group, entries in single_track_groups(segments)]

        gauges = {g for e in (e for near in self.adj.values() for e in near.values()) if (g := _number(e["tags"].get("gauge", ""))) is not None}
        if len(gauges) == 1:
            gauge = {"value": gauges.pop(), "meta": m_track}
        else:
            if gauges:
                self.report.warn(f"Verschiedene Spurweiten in OSM: {sorted(gauges)}")
            fallback = self.config.get("gauge_mm")
            gauge = {"value": fallback, "meta": meta("spurweite-angenommen", [], "assumed", 4, "Spurweite aus der Importkonfiguration.")} if fallback else {"value": None, "meta": m_unknown}
        volts = {v for near in self.adj.values() for e in near.values() if (v := _number(e["tags"].get("voltage", ""))) is not None}
        voltage_value = {"value": volts.pop(), "meta": m_track} if len(volts) == 1 else {"value": None, "meta": m_unknown}

        self.candidates = self._signal_candidates()
        worst = max(deviations, default=(0.0, ""))
        tight = min(radii, default=(None, ""))
        self.report.stats.update({
            "Segmente": len(segments), "Gleislänge m": round(sum(self.length.values()), 1), "Weichen": len(switches), "Kreuzungen": len(crossings),
            "Haltestellen": len(stops), "Bahnsteige": len(platforms), "größte Abweichung von der OSM-Linie m": round(worst[0], 2),
            "kleinster rekonstruierter Radius m": None if tight[0] is None else round(tight[0], 1)})
        if worst[0] > 1.0:
            self.report.warn(f"{worst[1]} weicht {worst[0]:.2f} m von der OSM-Linie ab – prüfen")
        return {"nodes": nodes, "segments": segments, "switches": switches, "crossings": crossings, "single_track_sections": sections,
                "stops": stops, "platforms": platforms, "gauge_mm": gauge,
                "feeding_sections": [{"id": "fd-import", "nominal_voltage_v": voltage_value,
                                      "meta": meta("speiseabschnitt-angenommen", [], "assumed", 5, "Speiseabschnitte unbekannt, alles in einem.")}]}

    def _deviation(self, start, azimuth, alignment, length, chain):
        points = np.array([self.smoothed_from.get(v, self.xy[v]) for v in chain])
        a, d = points[:-1], points[1:] - points[:-1]
        square = np.maximum((d * d).sum(axis=1), 1e-12)
        worst = 0.0
        for s in np.arange(0.0, length, 0.5):
            x, y, _, _ = geo.sample(start, azimuth, alignment, float(s))
            t = np.clip(((np.array((x, y)) - a) * d).sum(axis=1) / square, 0, 1)
            worst = max(worst, float(np.min(np.hypot(*(a + d * t[:, None] - (x, y)).T))))
        return worst

    def point(self, sid, at):
        """(Ost, Nord, Azimut, Höhe relativ) an der Stelle at eines Segments."""
        s = self.by_id[sid]
        p = self.position[s["from_node"]]
        x, y, azimuth, _ = geo.sample((p[0] + self.origin["easting_m"], p[1] + self.origin["northing_m"]), s["start_azimuth_deg"], s["alignment"], at)
        return x, y, azimuth, p[2] + geo.height_change(s["gradient"], at)

    def nearest(self, xy):
        best = (math.inf, None, 0.0)
        for sid, length in self.length.items():
            for at in np.linspace(0.0, length, max(2, int(length) + 1)):
                x, y, _, _ = self.point(sid, float(at))
                d = math.hypot(x - xy[0], y - xy[1])
                if d < best[0]:
                    best = (d, sid, float(at))
        return best

    def _opposite(self, sid, at):
        """Stelle auf dem Nachbargleis querab, (Segment, Meter) oder None."""
        x, y = self.point(sid, at)[:2]
        best = (7.0, None)
        for other, segment in self.by_id.items():
            if other == sid or segment["status"] != "in_service":
                continue
            for metre in np.linspace(0.0, self.length[other], max(2, int(self.length[other]) + 1)):
                there = self.point(other, float(metre))
                away = math.hypot(there[0] - x, there[1] - y)
                if 1.9 < away < best[0]:
                    best = (away, (other, float(metre)))
        return best[1]

    def _stops(self, m_track, m_unknown, captured, osm_sources, paths):
        marks = []
        for node in sorted(self.x.nodes):
            tags = self.x.nodes[node][2]
            if not (tags.get("railway") == "tram_stop" or tags.get("public_transport") == "stop_position" and tags.get("tram") == "yes") or not self.inside(node):
                continue
            if node in self.place:
                sid, at, _ = self.place[node][0]
            else:
                d, sid, at = self.nearest(self.world[node])
                if d > STOP_SNAP_M:
                    self.report.note(f"Haltestellenpunkt {node} ({tags.get('name')}) liegt {d:.0f} m vom Gleis, übersprungen")
                    continue
            if any(m[0] == sid and abs(m[1] - at) < 5.0 for m in marks):
                continue
            marks.append((sid, at, node, tags))
        for name in self.config.get("opposite_stops", []):       # OSM nennt den Halt nur an einem der beiden Gleise
            for sid, at, node, tags in [m for m in marks if m[3].get("name") == name]:
                other = self._opposite(sid, at)
                if other:
                    marks.append((*other, node, {k: v for k, v in tags.items() if k in ("name", "railway")}))
                    self.report.note(f"{name}: Halt am Gegengleis angenommen, OSM nennt nur eine Richtung")
        if not marks:
            return [], []
        assumed = lambda: self.prov.meta("bahnsteig-angenommen", osm_sources, "assumed", 4,
                                         "Halteplatz aus OSM. Lage und Länge der Bahnsteigspanne sowie die Seite sind angenommen.", captured)
        mapped = lambda: self.prov.meta("bahnsteig-osm", osm_sources, "derived", 4,
                                        "Bahnsteigkante aus OSM auf das Gleis bezogen. Der Haltepunkt der Wagenspitze ist angenommen: 1,5 m vor dem Bahnsteigende.", captured)
        shapes = operation.platform_shapes(self.x, self.world)
        locate = lambda s, m: self.point(s, m)[:3]
        stops, platforms, stop_ids, used, self.platform_width = {}, [], set(), set(), {}
        for sid, at, node, tags in marks:
            name = STOP_PART.sub("", tags.get("name") or "") or f"Haltestelle {node}"
            travel = self.by_id[sid]["direction"]
            # Nennt die Quelle zu diesem Haltepunkt eine Bahnsteigfläche, gilt nur sie, auch unter anderem Namen und über 70 m Länge.
            own = [(None, t, points) for _, t, points in shapes if str(node) in t.get("tramverse:halte", "").split(";")]
            match = operation.match_platform(paths, locate, own or shapes, name, sid, at, "forward" if travel == "both" else travel, 140.0 if own else 70.0, 9.0 if own else 5.5)
            if own and match:
                # Der Weg zur Zuordnung endet an Weichen. Fehlt dadurch ein großes Stück, reicht der Bahnsteig ins gerade Gleis davor.
                whole = max(operation.shape_length(points) for _, _, points in own)
                if match[3] < 0.8 * whole:
                    spans, stop_sid, stop_at = self._assumed_platform(match[2][0], match[2][1], travel, whole)
                    match = (match[0], spans, (stop_sid, stop_at), sum(z - a for _, a, z in spans), *match[4:])
            dhid = tags.get("ref:IFOPT") or (match and match[6].get("ref:IFOPT"))
            if name not in stops:
                stops[name] = {"id": unique(f"hs-{slug(name)}", stop_ids), "name": name, "external_ids": {"dhid": None, "gtfs": []}, "meta": m_track}
            if dhid and not stops[name]["external_ids"]["dhid"]:
                stops[name]["external_ids"]["dhid"] = ":".join(dhid.split(":")[:3])
            pid = unique("pf-" + stops[name]["id"][3:], used)
            label = tags.get("ref") or None
            twin = match and next((p for p in platforms if p["stop_id"] == stops[name]["id"] and p["stop_point"]["segment_id"] == match[2][0]
                                   and abs(p["stop_point"]["at_m"] - match[2][1]) < 3.0), None)
            if twin:      # zwei OSM-Punkte an derselben Bahnsteigkante
                if match[3] > twin["usable_length_m"]["value"]:
                    twin["usable_length_m"]["value"] = round(match[3], 1)
                    twin["spans"] = [{"segment_id": s, "from_m": round(a, 4), "to_m": round(z, 4)} for s, a, z in match[1]]
                    twin["stop_point"] = {"segment_id": match[2][0], "at_m": round(match[2][1], 4)}
                twin["label"] = twin["label"] or label
                continue
            if match:
                side, spans, (stop_sid, stop_at), length, offset, width, _ = match
                platforms.append({"id": pid, "stop_id": stops[name]["id"], "label": label,
                                  "spans": [{"segment_id": s, "from_m": round(a, 4), "to_m": round(z, 4)} for s, a, z in spans], "side": side, "travel": travel,
                                  "usable_length_m": {"value": round(length, 1), "meta": mapped()}, "height_mm": self._known_height(name, label, osm_sources, captured, m_unknown),
                                  "stop_point": {"segment_id": stop_sid, "at_m": round(stop_at, 4)}, "meta": mapped()})
                self.platform_width[pid] = max(1.5, min(6.0, width))
                if offset < 1.0 or offset > 3.0:
                    self.report.note(f"{pid}: Kante laut OSM {offset:.1f} m neben der Gleisachse, gezeichnet wird sie bei 1,25 m")
                continue
            spans, stop_sid, stop_at = self._assumed_platform(sid, at, travel)
            height = self._known_height(name, label, osm_sources, captured, m_unknown)
            platforms.append({"id": pid, "stop_id": stops[name]["id"], "label": label,
                              "spans": [{"segment_id": s, "from_m": round(a, 4), "to_m": round(z, 4)} for s, a, z in spans], "side": "right", "travel": travel,
                              "usable_length_m": {"value": None, "meta": m_unknown}, "height_mm": height,
                              "stop_point": {"segment_id": stop_sid, "at_m": round(stop_at, 4)}, "meta": assumed()})
        self.report.stats["Bahnsteige mit Kante aus OSM"] = len(self.platform_width)
        return list(stops.values()), platforms

    def _before(self, sid):
        """Das Gleis, das möglichst gerade in den Anfang von sid führt, oder None."""
        segment = self.by_id[sid]
        fits = []
        for other in self.segments_out:
            if other["to_node"] != segment["from_node"] or other["id"] == sid:
                continue
            end = geo.sample((0.0, 0.0), other["start_azimuth_deg"], other["alignment"], self.length[other["id"]])[2]
            turn = abs((end - segment["start_azimuth_deg"] + 180.0) % 360.0 - 180.0)
            if turn <= PLATFORM_TURN_DEG:
                fits.append((turn, other["id"]))
        return min(fits)[1] if fits else None

    def _known_height(self, name, label, sources, captured, m_unknown):
        value = self.config.get("platforms", {}).get(name, {}).get(label, {}).get("height_mm")
        if value is None:
            return {"value": None, "meta": m_unknown}
        return {"value": value, "meta": self.prov.meta("bahnsteig-hoehe", sources, "assumed", 4,
                                                       "Laut EVAG-Niederflurplan 24 oder 25 cm, welcher Steig welchen Wert hat ist nicht zugeordnet.", captured)}

    def _assumed_platform(self, sid, at, travel, length_m=None):
        """Spannen (längste zuerst) und Halteplatz eines Bahnsteigs ohne Kante in OSM. Er endet am Halt und reicht zurück."""
        wanted, length = length_m or self.config.get("platform_m") or PLATFORM_M, self.length[sid]
        if travel == "both":
            lo, hi = max(0.0, at - wanted / 2), min(length, at + wanted / 2)
            return [(sid, lo, hi)], sid, min(max(at, lo), hi)
        before = self._before(sid)
        if at < 1.0:                        # Halt am Abschnittsanfang: dahinter liegt das Gleis davor, falls es eines gibt
            if not before:
                return [(sid, 0.0, min(length, wanted))], sid, at
            sid, at = before, self.length[before]
        stop_sid, stop_at, rest, spans, seen = sid, at, wanted, [], set()
        while True:
            seen.add(sid)
            lo = max(0.0, at - rest)
            spans.append((sid, lo, at))
            rest -= at - lo
            sid = self._before(sid) if rest > 0.5 else None
            if not sid or sid in seen:
                break
            at = self.length[sid]
        return sorted(spans, key=lambda s: s[1] - s[2]), stop_sid, stop_at

    def _signal_candidates(self):
        """Alle Signalpunkte aus OSM. Was davon ins Paket kommt, entscheidet signals.py, die ganze Liste liegt im Prüfordner."""
        out = []
        for node in sorted(self.x.nodes):
            lon, lat, tags = self.x.nodes[node]
            if self.inside(node) and (tags.get("railway") == "signal" or any(k.startswith("railway:signal") for k in tags)):
                out.append({"osm_node": node, "lon": lon, "lat": lat, "tags": tags, "status": "unbestätigt"})
        return out


def test_route(track, tracks_builder):
    """Längster kürzester Fahrweg zwischen zwei Bahnsteigen, als Prüffahrweg. Kein Linienverlauf."""
    segments = {s["id"]: s for s in track["segments"]}
    length = tracks_builder.length
    links = defaultdict(list)
    ends = defaultdict(list)
    for s in track["segments"]:
        ends[s["from_node"]].append((s["id"], "start"))
        ends[s["to_node"]].append((s["id"], "end"))
    for node in track["nodes"]:
        if node["kind"] == "joint" and len(ends[node["id"]]) == 2:
            a, b = ends[node["id"]]
            links[a].append(b)
            links[b].append(a)
    for switch in track["switches"]:
        tip = (switch["tip"]["segment_id"], switch["tip"]["end"])
        for branch in switch["branches"]:
            leg = (branch["segment_id"], branch["end"])
            links[tip].append(leg)
            links[leg].append(tip)

    def usable(sid, travel):
        return segments[sid]["status"] == "in_service" and segments[sid]["direction"] in (travel, "both")

    def offset(platform, travel):
        point = platform["stop_point"]
        return point["at_m"] if travel == "forward" else length[point["segment_id"]] - point["at_m"]

    at_segment = defaultdict(list)
    for p in track["platforms"]:
        at_segment[p["stop_point"]["segment_id"]].append(p)
    best = (0.0, None)
    for start in track["platforms"]:
        for travel in ("forward", "backward"):
            sid = start["stop_point"]["segment_id"]
            if start["travel"] not in (travel, "both") or not usable(sid, travel):
                continue
            first = (sid, travel)
            dist, back, queue = {first: -offset(start, travel)}, {first: None}, [first]
            while queue:
                state = min(queue, key=dist.get)
                queue.remove(state)
                leave = (state[0], "end" if state[1] == "forward" else "start")
                for other, end in links[leave]:
                    nxt = (other, "forward" if end == "start" else "backward")
                    value = dist[state] + length[state[0]]
                    if usable(*nxt) and value < dist.get(nxt, math.inf):
                        dist[nxt], back[nxt] = value, state
                        queue.append(nxt)
            for state, value in dist.items():
                for p in at_segment[state[0]]:
                    total = value + offset(p, state[1])
                    if p["stop_id"] != start["stop_id"] and p["travel"] in (state[1], "both") and total > best[0]:
                        route, walk = [], state
                        while walk:
                            route.append(walk)
                            walk = back[walk]
                        best = (total, route[::-1])
    if best[1] is None:
        return None
    route, at, stops, seen = best[1], 0.0, [], set()
    marks = []
    for sid, travel in route:
        for p in at_segment[sid]:
            if p["travel"] in (travel, "both"):
                marks.append((at + offset(p, travel), p))
        at += length[sid]
    first_at = offset(at_segment[route[0][0]][0], route[0][1]) if at_segment[route[0][0]] else 0.0
    for where, p in sorted(marks, key=lambda m: m[0]):
        if p["stop_id"] not in seen:
            seen.add(p["stop_id"])
            stops.append(p["id"])
    if len(stops) < 2:
        return None
    return [{"segment_id": s, "travel": t} for s, t in route], stops
