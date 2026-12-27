"""Fahrleitungsmasten aus OSM (power=catenary_mast).

OSM nennt den Punkt, manchmal Bauform, Höhe und Art der Aufhängung. Welches Gleis ein Mast trägt, wohin sein Querseil führt
und wie hoch er ist, wenn nichts dasteht, folgt aus der Lage und ist angenommen. Jeder Standort bleibt unconfirmed.
"""
import math
import re

import numpy as np

# Weiter vom Gleis trägt ein Mast hier keinen Fahrdraht mehr.
REACH_M = 8.0
# Lichter Abstand eines Mastes zur Gleisachse. OSM-Punkte liegen teils näher, ein Mast stünde dort im Lichtraum.
CLEAR_M = 1.65
# So weit reicht ein Ausleger höchstens über das nächste Gleis hinaus zum zweiten.
SECOND_M = 7.2
SPAN_M = (4.0, 22.0)
TOP_M = 7.6
SHAPES = {"pipe": "tube", "tubular": "tube", "polygonal": "polygon", "spun": "spun_concrete"}
CROSS = ("head_span", "span_wire", "cross_span")
BRACKET = ("cantilever", "bracket", "flag")


def number(text):
    found = re.fullmatch(r"\s*(\d+(?:[.,]\d+)?)\s*m?\s*", text or "")
    return float(found.group(1).replace(",", ".")) if found else None


class Axes:
    """Gleisachsen als Punkte alle 50 cm: Ost, Nord, Richtung, Höhe, Segment, Meter."""

    def __init__(self, tracks, wired):
        self.names = sorted(wired)
        rows = [(*tracks.point(s, float(a)), i, float(a)) for i, s in enumerate(self.names) for a in np.linspace(0.0, tracks.length[s], max(2, int(tracks.length[s] * 2) + 1))]
        self.rows = np.array(rows) if rows else np.zeros((0, 6))

    def near(self, xy, reach):
        """Je Segment der nächste Punkt im Umkreis, geordnet nach Abstand: [(Abstand, Zeile)]."""
        gap = np.hypot(self.rows[:, 0] - xy[0], self.rows[:, 1] - xy[1])
        best = {}
        for k in np.nonzero(gap < reach)[0]:
            s = int(self.rows[k, 4])
            if s not in best or gap[k] < best[s][0]:
                best[s] = (float(gap[k]), self.rows[k])
        return sorted(best.values(), key=lambda b: (b[0], b[1][4]))


def side(row, xy):
    """Abstand quer zum Gleis, rechts positiv."""
    a = math.radians(row[2])
    return (xy[0] - row[0]) * math.cos(a) - (xy[1] - row[1]) * math.sin(a)


def clear(axes, xy):
    """Mast aus dem Lichtraum rücken. Zwischen zwei engen Gleisen bleibt nur die Mitte."""
    near = axes.near(xy, CLEAR_M)
    if not near:
        return xy
    row = near[0][1]
    a, q = math.radians(row[2]), side(row, xy)
    sign = 1.0 if q >= 0 else -1.0
    moved = (row[0] + sign * CLEAR_M * math.cos(a), row[1] - sign * CLEAR_M * math.sin(a))
    others = [r for _, r in axes.near(moved, CLEAR_M - 0.02) if abs(side(row, r[:2])) > 1.0]
    if others:
        return ((row[0] + others[0][0]) / 2, (row[1] + others[0][1]) / 2)
    return moved


def carried(axes, xy, double):
    """Zeilen der Gleise, die ein Ausleger trägt: das nächste und, wenn double, das parallele dahinter."""
    near = axes.near(xy, SECOND_M if double else REACH_M) or axes.near(xy, REACH_M)
    first = near[0][1]
    out = [first]
    if double:
        for _, row in near[1:]:
            turn = abs((row[2] - first[2] + 90) % 180 - 90)
            if turn < 12 and side(first, xy) * side(first, row[:2]) < 0 and abs(side(first, row[:2])) > 2.0:
                out.append(row)
                break
    return out


def build(tracks, track, projector, prov, report):
    wired = {s["id"] for s in track["segments"] if any(o["kind"] != "none" for o in s["overhead"])}
    found = sorted((n, tags) for n, (_, _, tags) in tracks.x.nodes.items() if tags.get("power") == "catenary_mast" and tracks.inside(n))
    if not found or not wired:
        return []
    sources = sorted({tracks.x.source_of[("n", n)] for n, _ in found})
    captured = tracks.x.timestamp[:10] if tracks.x.timestamp else None
    m_place = prov.meta("mast-osm", sources, "single_source", 4, "Maststandort laut OpenStreetMap, vor Ort nicht geprüft. Getragenes Gleis und Querseil folgen aus der Lage. Kein Standortnachweis.", captured)
    axes = Axes(tracks, wired)
    masts, moves = {}, []
    for n, tags in found:
        xy = tuple(float(v) for v in np.ravel(projector.wgs84([tracks.x.nodes[n][0]], [tracks.x.nodes[n][1]])))
        if not axes.near(xy, REACH_M):
            report.note(f"Mast {n}: weiter als {REACH_M:.0f} m vom nächsten Gleis mit Fahrdraht, weggelassen")
            continue
        spot = clear(axes, xy)
        if spot != xy:
            moves.append((math.dist(xy, spot), n))
        kind = tags.get("catenary_mast:supporting") or tags.get("design", "")
        shape = SHAPES.get(tags.get("structure"), "spun_concrete" if tags.get("material") == "concrete" else "unknown")
        lamp = "none"
        if tags.get("highway") == "street_lamp":
            lamp = "track" if tags.get("light:direction") == "to_street" else "away"
        masts[n] = {"xy": spot, "kind": "cross_span" if kind in CROSS else "bracket" if kind in BRACKET else "unknown", "shape": shape, "top": number(tags.get("height")),
                    "weights": tags.get("tensioning") == "weights", "lamp": lamp, "ref": tags.get("ref") or None, "partner": None}
    # Querseile: Partner steht auf der anderen Seite des Gleises, möglichst quer dazu.
    pairs = []
    for a in masts:
        row = axes.near(masts[a]["xy"], REACH_M)[0][1]
        for b in masts:
            gap = math.dist(masts[a]["xy"], masts[b]["xy"])
            if a >= b or "cross_span" not in (masts[a]["kind"], masts[b]["kind"]) or "bracket" in (masts[a]["kind"], masts[b]["kind"]) or not SPAN_M[0] <= gap <= SPAN_M[1]:
                continue
            across = abs(side(row, masts[a]["xy"]) - side(row, masts[b]["xy"]))
            if side(row, masts[a]["xy"]) * side(row, masts[b]["xy"]) < 0 and across > 0.9 * gap:
                pairs.append((gap, a, b))
    for gap, a, b in sorted(pairs):
        if masts[a]["partner"] is None and masts[b]["partner"] is None:
            masts[a]["partner"], masts[b]["partner"] = b, a
            masts[a]["kind"] = masts[b]["kind"] = "cross_span"
    alone = [n for n, m in masts.items() if m["kind"] == "cross_span" and m["partner"] is None]
    if alone:
        report.note(f"Masten mit Querseil ohne kartierten Partner: {', '.join(map(str, alone))}. Die App zeigt sie mit Ausleger")
    out = []
    for n, m in masts.items():
        if m["partner"]:
            # Alle Gleise zwischen den beiden Masten
            other = masts[m["partner"]]["xy"]
            steps = np.linspace(0.0, 1.0, 60)
            seen = {}
            for f in steps:
                p = (m["xy"][0] + (other[0] - m["xy"][0]) * f, m["xy"][1] + (other[1] - m["xy"][1]) * f)
                for gap, row in axes.near(p, 0.6):
                    if gap < seen.get(int(row[4]), (0.6,))[0]:
                        seen[int(row[4])] = (gap, f, row)
            rows = []
            for _, _, row in sorted(seen.values(), key=lambda s: (s[1], s[2][4])):
                if all(math.dist(row[:2], r[:2]) > 0.8 for r in rows):      # zwei Segmente an ihrem gemeinsamen Knoten
                    rows.append(row)
            rows = rows or carried(axes, m["xy"], False)
        else:
            # Beide Gleise nur, wenn auf der anderen Seite kein eigener Mast steht.
            first = axes.near(m["xy"], REACH_M)[0][1]
            facing = any(k != n and math.dist(o["xy"], m["xy"]) < 16.0 and side(first, o["xy"]) * side(first, m["xy"]) < 0 for k, o in masts.items())
            rows = carried(axes, m["xy"], not facing)
        height = {"value": m["top"], "meta": m_place} if m["top"] else {"value": TOP_M, "meta": prov.meta("mast-angenommen", [], "assumed", 5, "Masthöhe angenommen, OSM nennt keine.")}
        place = lambda k: f"ms-o{k}"
        out.append({"id": place(n), "position": [round(m["xy"][0] - tracks.origin["easting_m"], 3), round(m["xy"][1] - tracks.origin["northing_m"], 3), round(float(rows[0][3]), 3)],
                    "shape": m["shape"], "support": m["kind"], "height_m": height,
                    "tracks": [{"segment_id": axes.names[int(r[4])], "at_m": round(min(float(r[5]), tracks.length[axes.names[int(r[4])]]), 3)} for r in rows],
                    "partner_id": place(m["partner"]) if m["partner"] else None, "weights": m["weights"], "lamp": m["lamp"], "number": m["ref"], "position_claim": "unconfirmed", "meta": m_place})
    if moves:
        report.note(f"{len(moves)} Masten lagen laut OSM näher als {CLEAR_M} m an der Gleisachse und sind bis zu {max(moves)[0]:.2f} m nach außen gerückt")
    report.stats["Fahrleitungsmasten aus OSM (Standort unbestätigt)"] = len(out)
    report.stats["davon mit Querseil"] = sum(m["partner_id"] is not None for m in out)
    return out
