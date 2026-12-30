"""Betriebliche Angaben, die aus der Lage folgen: Fahrtrichtung, Geschwindigkeit im Bogen, Bahnsteige, Fahrwege."""
import math
from collections import defaultdict

import numpy as np

from .. import geometry as geo

SERVICE = {"crossover", "siding", "yard", "spur"}
LATERAL_MPS2 = 0.65        # Projektannahme für die zulässige Seitenbeschleunigung ohne Überhöhung
SWITCH_KMH = 15.0          # gegen die Spitze unverschlossener Weichen, § 50 BOStrab
FRONT_BEFORE_END_M = 1.5   # Annahme: so weit vor dem Bahnsteigende steht die Wagenspitze


def _cross(a, b):
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def _twin_ways(b):
    """(Wege in Gleispaaren zwischen denselben zwei Weichen, Wege in Wendeschleifen). Paare sind Ausweichen (Gegenrichtung) oder Aufstellgleise
    (gleiche Richtung). In einer Schleife sagt das Nachbargleis nichts über die Richtung: Sie kann rechts- oder linksherum befahren werden."""
    def follow(v, n):
        members, before, at = [b.adj[v][n]], v, n
        while len(b.adj[at]) == 2 and at != v:
            before, at = at, next(x for x in b.neighbours(at) if x != before)
            members.append(b.adj[before][at])
        return at, before, members

    out, loops = set(), set()
    for v, tip in b.switch_tip.items():
        legs = [follow(v, n) for n in b.neighbours(v) if n != tip]
        loops.update(e["way"] for end, _, members in legs if end == v for e in members)
        if len(legs) == 2 and legs[0][0] == legs[1][0] != v and all(b.switch_tip.get(end) not in (None, before) for end, before, _ in legs):
            out.update(e["way"] for _, _, members in legs for e in members)
    return out, loops


def infer_directions(b):
    """Zweigleisige Strecken: Das Gegengleis liegt in Fahrtrichtung links. Gibt (geprüfte, bestätigte) Wege mit bekannter Richtung zurück."""
    edges, seen = [], set()
    for u in sorted(b.adj, key=repr):
        for v in b.neighbours(u):
            e = b.adj[u][v]
            if e["from"] == u and id(e) not in seen:
                seen.add(id(e))
                edges.append((u, v, e))
    start = np.array([b.xy[u] for u, _, _ in edges])
    delta = np.array([b.xy[v] for _, v, _ in edges]) - start
    length = np.hypot(*delta.T)
    unit = delta / length[:, None]
    main = np.array([e["tags"].get("service") not in SERVICE for _, _, e in edges])
    left, right, total, by_way = defaultdict(float), defaultdict(float), defaultdict(float), defaultdict(list)
    for i, (_, _, e) in enumerate(edges):
        by_way[e["way"]].append(e)
        total[e["way"]] += length[i]
        if not main[i]:
            continue
        normal = np.array((-unit[i, 1], unit[i, 0]))
        parallel = main & (np.abs(_cross(unit[i], unit)) < math.sin(math.radians(25)))
        parallel[i] = False
        if not parallel.any():
            continue
        base, step = start[parallel], delta[parallel]
        det = _cross(normal, step)
        count = max(1, int(length[i] // 4))
        for k in range(count):
            w = base - (start[i] + delta[i] * (k + 0.5) / count)
            aside, at = _cross(w, step) / det, -_cross(normal, w) / det
            near = np.abs(aside[(at >= 0) & (at <= 1) & (np.abs(aside) >= 1.9) & (np.abs(aside) <= 7.0)])
            if near.size:
                sign = aside[(at >= 0) & (at <= 1) & (np.abs(aside) >= 1.9) & (np.abs(aside) <= 7.0)][np.argmin(near)]
                (left if sign > 0 else right)[e["way"]] += length[i] / count
    checked = agreed = 0
    twins, loops = _twin_ways(b)

    def into(e, v):
        return (e["direction"] == "backward") == (e["from"] == v)

    # Bei Gleispaaren zwischen zwei Weichen zählt zuerst, was die Strecke davor vorgibt. Erst dann gilt der Schluss vom Nachbargleis.
    for late in (False, True):
        for way, members in sorted(by_way.items()):
            if (way in twins) != late or members[0]["known"] == "derived" or way in loops:
                continue
            votes = left[way] + right[way]
            if votes < 0.3 * total[way] or max(left[way], right[way]) < 0.8 * votes:
                continue
            direction = "forward" if left[way] > right[way] else "backward"
            if members[0]["known"]:
                if members[0]["direction"] != "both":
                    checked += 1
                    agreed += members[0]["direction"] == direction
            elif members[0]["tags"].get("service") not in SERVICE:
                for e in members:
                    e["direction"], e["known"] = direction, "derived"
        # Lücken schließen: Wer in einen Knoten hineinfährt, fährt auf der anderen Seite heraus. Die Spitze einer Weiche wartet erst, bis beide
        # Zweige bekannt sind. Führt einer hinein und der andere heraus, zum Beispiel vor einer Wendeschleife, bleibt sie für beide Richtungen offen.
        patient, changed = True, True
        while changed or patient:
            patient, changed = patient and changed, False
            for v in sorted(b.adj, key=repr):
                near = b.neighbours(v)
                tip = b.switch_tip.get(v)
                pairs = [(near[0], near[1])] if len(near) == 2 else [(tip, n) for n in near if n != tip] if tip is not None else []
                for x, y in [p for pair in pairs for p in (pair, pair[::-1])]:
                    e, f = b.adj[v][x], b.adj[v][y]
                    if e["direction"] == "both" or f["direction"] != "both" or f["known"] or {e["tags"].get("service"), f["tags"].get("service")} & SERVICE:
                        continue
                    away = into(e, v)
                    if tip is not None and y == tip and len(near) > 2:
                        others = [b.adj[v][n] for n in near if n not in (tip, x) and b.adj[v][n]["tags"].get("service") not in SERVICE]
                        if any(o["direction"] != "both" and into(o, v) != away for o in others) or patient and any(o["direction"] == "both" for o in others):
                            continue
                    direction = "forward" if (f["from"] == v) == away else "backward"
                    for g in by_way[f["way"]]:
                        g["direction"], g["known"] = direction, "derived"
                    changed = True
    return checked, agreed


def speed_sections(alignment, base_kmh, lateral=LATERAL_MPS2):
    """[(von, bis, km/h)] lückenlos. Im Bogen begrenzt die Seitenbeschleunigung, gerundet auf 5 km/h nach unten."""
    length = geo.alignment_length(alignment)
    count = max(2, int(length) + 1)
    s = np.linspace(0.0, length, count)
    bend = np.array([abs(geo.sample((0.0, 0.0), 0.0, alignment, float(x))[3]) for x in s])
    reach = max(1, int(round(5.0 / (s[1] - s[0]))))
    padded = np.pad(bend, reach, mode="edge")
    bend = np.convolve(padded, np.ones(2 * reach + 1) / (2 * reach + 1), mode="valid")
    limit = np.clip(np.floor(3.6 * np.sqrt(lateral / np.maximum(bend, 1e-6)) / 5.0) * 5.0, 10.0, base_kmh)
    limit = np.min(np.lib.stride_tricks.sliding_window_view(np.pad(limit, 3, mode="edge"), 7), axis=1)
    runs = []
    for x, v in zip(s, limit):
        if runs and runs[-1][2] == v:
            runs[-1][1] = float(x)
        else:
            if runs:
                runs[-1][1] = float(x)
            runs.append([float(x), float(x), float(v)])
    runs[-1][1] = length
    while True:      # kurze schnelle Inseln lohnen kein Beschleunigen
        for i, (a, z, v) in enumerate(runs):
            around = [runs[j][2] for j in (i - 1, i + 1) if 0 <= j < len(runs)]
            if around and z - a < 15.0 and v > max(around):
                runs[i][2] = max(around)
                break
        else:
            break
        merged = [runs[0]]
        for run in runs[1:]:
            if run[2] == merged[-1][2]:
                merged[-1][1] = run[1]
            else:
                merged.append(run)
        runs = merged
    return [tuple(r) for r in runs]


def cap(sections, a, z, limit):
    """Höchstens limit zwischen a und z."""
    out = []
    for x, y, v in sections:
        for p, q, w in ((x, min(y, a), v), (max(x, a), min(y, z), min(v, limit)), (max(x, z), y, v)):
            if q - p > 1e-6:
                if out and out[-1][2] == w:
                    out[-1] = (out[-1][0], q, w)
                else:
                    out.append((p, q, w))
    return out


class Paths:
    """Fahrwege über den fertigen Gleisgraphen."""

    def __init__(self, track, length):
        self.segments = {s["id"]: s for s in track["segments"]}
        self.length = length
        self.links = defaultdict(list)
        self.joint = {}
        ends = defaultdict(list)
        for s in track["segments"]:
            ends[s["from_node"]].append((s["id"], "start"))
            ends[s["to_node"]].append((s["id"], "end"))
        for node in track["nodes"]:
            if node["kind"] == "joint" and len(ends[node["id"]]) == 2:
                a, b = ends[node["id"]]
                self.links[a].append(b)
                self.links[b].append(a)
                self.joint[a], self.joint[b] = b, a
        for switch in track["switches"]:
            tip = (switch["tip"]["segment_id"], switch["tip"]["end"])
            for branch in switch["branches"]:
                leg = (branch["segment_id"], branch["end"])
                self.links[tip].append(leg)
                self.links[leg].append(tip)

    def allowed(self, sid, travel):
        s = self.segments[sid]
        return s["status"] == "in_service" and s["direction"] in (travel, "both")

    def next(self, state):
        for sid, end in self.links[state[0], "end" if state[1] == "forward" else "start"]:
            yield sid, "forward" if end == "start" else "backward"

    def around(self, sid, at, travel, reach_m, step_m=0.5):
        """Stellen vor und hinter einer Stelle, nur über glatte Stöße: [(s, Segment, Meter, Fahrtrichtung)], s wächst in Fahrtrichtung."""
        def walk(state, offset, sign):
            out, s = [], 0.0
            while s <= reach_m:
                length = self.length[state[0]]
                forward = (state[1] == "forward") == (sign > 0)
                position = offset
                while 0.0 <= position <= length and s <= reach_m:
                    out.append((sign * s, state[0], position, state[1]))
                    position += step_m if forward else -step_m
                    s += step_m
                other = self.joint.get((state[0], "end" if forward else "start"))
                if other is None:
                    break
                rest = position - length if forward else -position
                enters_start = other[1] == "start"
                way = "forward" if enters_start == (sign > 0) else "backward"
                state = (other[0], way)
                offset = rest if enters_start else self.length[other[0]] - rest
            return out
        return [p for p in walk((sid, travel), at, -1)[:0:-1]] + walk((sid, travel), at, 1)

    def shortest(self, start, goals):
        """Kürzester Weg vom Zustand start (Segment, Richtung, Meter in Fahrtrichtung) zu einem Ziel gleicher Form."""
        # Gleise, die in beide Richtungen offen sind, sind Abstell- und Verbindungsgleise. Der Umweg über sie zählt dreifach.
        cost = lambda sid, metres: metres * (3.0 if self.segments[sid]["direction"] == "both" else 1.0)
        best = (math.inf, None)
        for goal in goals:
            if goal[:2] == start[:2] and goal[2] > start[2] + 1.0:
                best = min(best, (cost(start[0], goal[2] - start[2]), [start[:2]]), key=lambda x: x[0])
        dist, back, queue = {}, {}, []
        for state in self.next(start[:2]):
            if self.allowed(*state):
                dist[state], back[state] = cost(start[0], self.length[start[0]] - start[2]), None
                queue.append(state)
        while queue:
            state = min(queue, key=dist.get)
            queue.remove(state)
            for goal in goals:
                if goal[:2] == state and dist[state] + cost(state[0], goal[2]) < best[0]:
                    route, walk = [], state
                    while walk:
                        route.append(walk)
                        walk = back[walk]
                    best = (dist[state] + cost(state[0], goal[2]), [start[:2], *route[::-1]])
            for state2 in self.next(state):
                value = dist[state] + cost(state[0], self.length[state[0]])
                if self.allowed(*state2) and value < dist.get(state2, math.inf):
                    dist[state2], back[state2] = value, state
                    if state2 not in queue:
                        queue.append(state2)
        return best

    def marks(self, legs, platform_ids, track):
        """(Weg bis zu jedem Halt des Fahrwegs in Metern, höchstes zugelassenes Tempo darauf in m/s)."""
        spots, out, at, position = {p["id"]: p["stop_point"] for p in track["platforms"]}, [], 0, 0.0
        for leg in legs:
            sid = leg["segment_id"]
            while at < len(platform_ids) and spots[platform_ids[at]]["segment_id"] == sid:
                point = spots[platform_ids[at]]["at_m"]
                mark = position + (point if leg["travel"] == "forward" else self.length[sid] - point)
                if out and mark <= out[-1]:
                    break
                out.append(mark)
                at += 1
            position += self.length[sid]
        limits = [p["limit_kmh"] for leg in legs for p in self.segments[leg["segment_id"]]["speed"] if p["direction"] in (leg["travel"], "both")]
        return out, max(limits) / 3.6

    def linked(self, one, other, reach_m):
        """Führt vom Bahnsteig one vorwärts ein Weg zum Bahnsteig other?"""
        def spots(platform):
            point = platform["stop_point"]
            for travel in ("forward", "backward"):
                if platform["travel"] in (travel, "both") and self.allowed(point["segment_id"], travel):
                    yield point["segment_id"], travel, point["at_m"] if travel == "forward" else self.length[point["segment_id"]] - point["at_m"]
        goals = list(spots(other))
        return any(self.shortest(start, goals)[0] <= reach_m for start in spots(one))


def named_route(track, paths, names, report):
    """Fahrweg über Haltestellen in dieser Reihenfolge. (Segmentfolge, Bahnsteige) oder None."""
    stop_name = {s["id"]: s["name"] for s in track["stops"]}
    spots = defaultdict(list)
    for p in track["platforms"]:
        point = p["stop_point"]
        for travel in ("forward", "backward"):
            if p["travel"] in (travel, "both") and paths.allowed(point["segment_id"], travel):
                at = point["at_m"] if travel == "forward" else paths.length[point["segment_id"]] - point["at_m"]
                spots[stop_name[p["stop_id"]]].append((point["segment_id"], travel, at, p["id"]))
    for name in names:
        if not spots[name]:
            report.warn(f"Fahrweg: Haltestelle {name} gibt es im Ausschnitt nicht")
            return None
    # An jedem Halt zählt der Bahnsteig, mit dem der ganze Weg am kürzesten wird, nicht der nächste: Ab dort muss es richtig weitergehen.
    # Ein Ring soll an dem Bahnsteig enden, an dem er beginnt.
    ring = names[0] == names[-1]
    best = (math.inf, None, None)
    for starts in [[s] for s in spots[names[0]]] if ring else [spots[names[0]]]:
        ways = [(0.0, [s[:2]], [s[3]], s) for s in starts]
        for number, name in enumerate(names[1:], 1):
            onward = []
            for goal in starts if ring and number == len(names) - 1 else spots[name]:
                found = []
                for total, route, platforms, here in ways:
                    distance, part = paths.shortest(here[:3], [goal[:3]])
                    if part is not None:
                        found.append((total + distance, route + part[1:], [*platforms, goal[3]], goal))
                if found:
                    onward.append(min(found, key=lambda w: w[0]))
            ways = onward
        best = min([best, *(w[:3] for w in ways)], key=lambda w: w[0])
    if best[1] is None:
        report.warn(f"Fahrweg {names[0]} – {names[-1]}: keine Verbindung in zugelassener Richtung")
        return None
    route, platforms = best[1], best[2]
    spot = {p[3]: p for group in spots.values() for p in group}
    real = sum(paths.length[s] for s, _ in route[:-1]) - spot[platforms[0]][2] + spot[platforms[-1]][2]
    return [{"segment_id": s, "travel": t} for s, t in route], platforms, real


def platform_shapes(extract, world):
    """Bahnsteige aus OSM als Punktfolgen im Abstand von 0,5 m: [(Name, Tags, Punkte)]."""
    out = []
    for key in sorted(extract.ways):
        refs, tags = extract.ways[key]
        if "platform" not in (tags.get("railway"), tags.get("public_transport")) or tags.get("tram") == "no" or any(r not in world for r in refs):
            continue
        points = [np.array(world[r]) for r in refs]
        dense = [points[0]]
        for p, q in zip(points, points[1:]):
            count = max(1, int(np.hypot(*(q - p)) / 0.5))
            dense += [p + (q - p) * k / count for k in range(1, count + 1)]
        out.append((tags.get("name"), tags, np.array(dense)))
    return out


def shape_length(points):
    """Länge eines Bahnsteigs: offene Linie entlang gemessen, Fläche nach ihrer größten Ausdehnung."""
    if np.hypot(*(points[0] - points[-1])) < 0.5:
        return float(max(np.hypot(*(points - p).T).max() for p in points[::4]))
    return float(np.hypot(*np.diff(points, axis=0).T).sum())


def match_platform(paths, locate, shapes, name, sid, at, travel, reach_m=70.0, aside_m=5.5):
    """Bahnsteig an einer Haltestelle: (Seite, [(Segment, von, bis)], Haltepunkt, Länge, Kantenabstand, Tags) oder None. Rechts hat Vorrang."""
    line = paths.around(sid, at, travel, reach_m)
    pose = np.array([locate(s, m) for _, s, m, _ in line])
    azimuth = np.radians(pose[:, 2] + np.array([0.0 if t == "forward" else 180.0 for *_, t in line]))
    along = np.stack((np.sin(azimuth), np.cos(azimuth)), axis=1)
    pieces = {"right": [], "left": []}
    for shape_name, tags, points in shapes:
        if shape_name and shape_name != name:
            continue
        away = points[:, None] - pose[None, :, :2]
        nearest = np.argmin((away ** 2).sum(axis=2), axis=1)
        picked = away[np.arange(len(points)), nearest]
        lengthwise = (picked * along[nearest]).sum(axis=1)
        aside = _cross(along[nearest], picked)
        for side, sign in (("right", -1), ("left", 1)):
            good = (np.abs(lengthwise) < 0.6) & (aside * sign > 0.6) & (aside * sign < aside_m)
            if good.sum() >= 8:
                s = np.array([line[i][0] for i in nearest[good]])
                pieces[side].append((float(s.min()), float(s.max()), float(np.abs(aside[good]).min()), float(np.abs(aside[good]).max()), tags))
    for side in ("right", "left"):
        found = sorted(pieces[side])
        if not found:
            continue
        core = min(found, key=lambda p: max(p[0], -p[1], 0.0) * 10 + p[2])
        lo, hi = core[0], core[1]
        grown = True
        while grown:    # Jacobstraße besteht aus drei aneinandergesetzten Stücken
            grown = False
            for a, z, near, _, _ in found:
                if a - 3.0 <= hi and z + 3.0 >= lo and (a < lo or z > hi) and abs(near - core[2]) < 1.5:
                    lo, hi, grown = min(lo, a), max(hi, z), True
        if hi - lo < 8.0:
            continue
        spans = []
        for s, seg, m, _ in line:
            if lo - 1e-6 <= s <= hi + 1e-6:
                if spans and spans[-1][0] == seg:
                    spans[-1][1], spans[-1][2] = min(spans[-1][1], m), max(spans[-1][2], m)
                else:
                    spans.append([seg, m, m])
        spans = [tuple(s) for s in spans if s[2] - s[1] > 0.4]
        stop = min(line, key=lambda p: abs(p[0] - (hi - FRONT_BEFORE_END_M)))
        if not any(s[0] == stop[1] for s in spans):
            continue
        width = max(p[3] for p in found) - core[2]
        return side, spans, (stop[1], stop[2]), sum(s[2] - s[1] for s in spans), core[2], width, core[4]
    return None
