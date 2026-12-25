"""Glättet den OSM-Linienzug zu einem fahrbaren Gleis.

OSM-Punkte streuen um wenige Dezimeter. Bögen, die genau durch jeden Punkt gehen, schlingern deshalb und haben stellenweise
Radien, die keine Bahn fahren kann. Gesucht ist die Linie mit der geringsten Krümmungsänderung, die nahe an den OSM-Punkten bleibt
und den Mindestradius einhält. Sie wird für das ganze Netz auf einmal gelöst, damit Weichenzweige an der Spitze dieselbe Richtung haben.
Das Ergebnis bleibt eine Rekonstruktion. Die Trassierung des Betreibers ist das nicht.
"""
import math

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.linalg import spsolve

STEP_M = 2.0
POINT_SIGMA_M = 0.25       # angenommene Streuung der OSM-Punkte
STIFFNESS = 12000.0        # Gewicht der Krümmungsänderung; glättet Wellen unter etwa 25 m
CHORD_FROM_M = 12.0        # längere OSM-Kanten gelten als gerade gemeint: ihre Zwischenpunkte zieht es schwach zur Sehne
CHORD_SIGMA_M = 0.4
ROUNDS = 40


def _curve(b, u, v, count):
    """count - 1 Zwischenpunkte auf einer kubischen Kurve, die die Richtungen an u und v übernimmt."""
    p, q = np.array(b.xy[u]), np.array(b.xy[v])
    size = np.hypot(*(q - p))
    t0, t1 = np.array(b.out[u, v]) * size, -np.array(b.out[v, u]) * size
    for i in range(1, count):
        t = i / count
        yield tuple((2 * t ** 3 - 3 * t ** 2 + 1) * p + (t ** 3 - 2 * t ** 2 + t) * t0 + (3 * t ** 2 - 2 * t ** 3) * q + (t ** 3 - t ** 2) * t1)


def _differences(t, order):
    """Faktoren der order-ten Ableitung aus order + 1 Stellen t."""
    return [math.factorial(order) / math.prod(t[i] - t[j] for j in range(order + 1) if j != i) for i in range(order + 1)]


def smooth(b, min_radius_m, tolerance_m):
    """Ersetzt b.adj und b.xy durch dichte, geglättete Punkte. Gibt (größte, mittlere) Verschiebung der OSM-Punkte zurück."""
    original = {v: np.array(b.xy[v], dtype=float) for v in b.adj}
    edges, seen = [], set()
    for u in sorted(b.adj, key=repr):
        for v in b.neighbours(u):
            if id(b.adj[u][v]) not in seen:
                seen.add(id(b.adj[u][v]))
                edges.append((u, v, b.adj[u][v]))
    adj, serial, chord = {v: {} for v in b.adj}, 0, {}
    for u, v, e in edges:
        size = math.dist(b.xy[u], b.xy[v])
        count = max(1, round(size / STEP_M))
        chain = [u]
        for number, point in enumerate(_curve(b, u, v, count), 1):
            serial += 1
            share = number / count
            if size > CHORD_FROM_M and 4.0 < share * size < size - 4.0:
                chord["fit", serial] = original[u] * (1 - share) + original[v] * share
            key = ("fit", serial)
            b.xy[key], b.tags_of[key], adj[key] = point, {}, {}
            chain.append(key)
        chain.append(v)
        forward = e["from"] == u
        for x, y in zip(chain, chain[1:]):
            adj[x][y] = adj[y][x] = {**e, "from": x if forward else y}
    through = {}
    for v in adj:
        near = sorted(adj[v], key=repr)
        if len(near) == 2:
            through[v] = [tuple(near)]
        elif len(near) == 3:
            # Nachbarn an der Weiche sind jetzt Zwischenpunkte: die Spitze ist der, der auf der Kante zur alten Spitze liegt
            tip_way = np.array(b.out[v, b.switch_tip[v]])
            tip = max(near, key=lambda n: float(np.dot(np.subtract(b.xy[n], b.xy[v]), tip_way)) / math.dist(b.xy[n], b.xy[v]))
            through[v] = [(tip, n) for n in near if n != tip]
    keys = sorted(adj, key=repr)
    index = {v: i for i, v in enumerate(keys)}
    position = np.array([b.xy[v] for v in keys], dtype=float)

    def follow(v, came):
        return [y if x == came else x for x, y in through.get(v, []) if came in (x, y)]

    quads, triples = set(), []
    for v in keys:
        for a, c in through.get(v, []):
            triples.append((a, v, c))
            for d in follow(c, v):
                quads.add(min((a, v, c, d), (d, c, v, a), key=repr))
            for d in follow(a, v):
                quads.add(min((d, a, v, c), (c, v, a, d), key=repr))
    quads = np.array([[index[x] for x in q] for q in sorted(quads, key=repr)])
    triples = np.array([[index[x] for x in t] for t in triples])
    data = np.array([index[v] for v in original] + [index[v] for v in chord])
    target = np.array(list(original.values()) + list(chord.values()))

    def lengths(group):
        return np.concatenate((np.zeros((len(group), 1)), np.cumsum(np.hypot(*np.moveaxis(np.diff(position[group], axis=1), 2, 0)), axis=1)), axis=1)

    t4, t3 = lengths(quads), lengths(triples)
    third = np.array([_differences(t, 3) for t in t4]) * np.sqrt(STIFFNESS * t4[:, 3] / 3)[:, None]
    second = np.array([_differences(t, 2) for t in t3])
    span = t3[:, 2] / 2
    weight = np.concatenate((np.full(len(original), 1.0 / POINT_SIGMA_M), np.full(len(chord), 1.0 / CHORD_SIGMA_M)))
    bend_limit = 1.0 / min_radius_m
    hold = np.zeros(len(triples))
    size = len(keys)
    rows4 = np.repeat(np.arange(len(quads)), 4)
    rows3 = np.repeat(np.arange(len(triples)), 3)
    base = coo_matrix((third.ravel(), (rows4, quads.ravel())), shape=(len(quads), size)).tocsr()
    bend = coo_matrix((second.ravel(), (rows3, triples.ravel())), shape=(len(triples), size)).tocsr()
    for _ in range(ROUNDS):
        curvature = bend @ position
        amount = np.hypot(*curvature.T)
        hold = np.where(amount > bend_limit * 0.995, np.maximum(hold * 1.6, 30.0), hold)
        goal = curvature * np.minimum(1.0, bend_limit * 0.97 / np.maximum(amount, 1e-9))[:, None]
        pull = hold ** 2 * span
        select = coo_matrix((weight ** 2, (data, data)), shape=(size, size)).tocsr()
        normal = select + base.T @ base + bend.T @ (bend.multiply(pull[:, None])).tocsr()
        right = np.zeros((size, 2))
        np.add.at(right, data, weight[:, None] ** 2 * target)
        right += bend.T @ (goal * pull[:, None])
        solved = spsolve(normal.tocsc(), right)
        moved = np.hypot(*(solved[data] - target).T)
        step = float(np.abs(solved - position).max())
        position = solved
        weight = np.where(moved > tolerance_m, np.minimum(weight * 1.15, 12.0 / POINT_SIGMA_M), weight)
        if step < 1e-3 and np.hypot(*(bend @ position).T).max() <= bend_limit * 1.005:
            break
    for v, p in zip(keys, position):
        b.xy[v] = (float(p[0]), float(p[1]))
    b.adj = adj
    b.smoothed_from = original
    amount = np.hypot(*(bend @ position).T)
    moved = moved[:len(original)]
    b.fit_check = [(keys[int(i)], float(a)) for i, a in zip(triples[:, 1], amount) if a > bend_limit * 1.01]
    return float(moved.max()), float(np.median(moved)), 1.0 / float(amount.max())


def thin(points, headings, keep, loose, biarc, tolerance_m=0.01, loose_m=0.06, reach=60):
    """Wählt aus dichten Punkten Stützstellen, zwischen denen ein Biarc höchstens tolerance_m abweicht. Gibt deren Nummern zurück.

    Neben Weichen (loose) darf es etwas mehr sein: Beide Zweige teilen sich dort eine Richtung, der Rest verteilt sich so auf mehr Länge.
    """
    chosen, i, last = [0], 0, len(points) - 1
    while i < last:
        limit = min([last, i + reach] + [k for k in keep if k > i])
        good = i + 1
        j = i + 2
        while j <= limit:
            if _worst(points, headings, i, j, biarc) > (loose_m if i in loose or j in loose else tolerance_m):
                if j not in loose:
                    break
                j += 1
                continue
            good = j
            j += 1
        chosen.append(good)
        i = good
    if last in loose and len(chosen) > 2 and last - chosen[-2] < 4 and chosen[-2] not in keep:
        k = next((k for k in range(max(chosen[-3] + 1, last - 6), chosen[-2]) if _worst(points, headings, chosen[-3], k, biarc) <= tolerance_m
                  and _worst(points, headings, k, last, biarc) <= loose_m), None)
        if k is not None:
            chosen[-2] = k
    return chosen


def _worst(points, headings, i, j, biarc):
    """Größter Abstand der Punkte zwischen i und j vom Biarc."""
    parts = biarc(points[i], headings[i], points[j], headings[j])
    x, y = points[i]
    angle = math.atan2(headings[i][1], headings[i][0])
    pieces, s = [], 0.0
    for length, radius, turn in parts:
        k = 0.0 if radius is None else (1.0 if turn == "left" else -1.0) / radius
        pieces.append((x, y, angle, k, length))
        x, y, angle = _on(x, y, angle, k, length)
    worst = 0.0
    for q in points[i + 1:j]:
        best = math.inf
        for x, y, angle, k, length in pieces:
            dx, dy = q[0] - x, q[1] - y
            if abs(k) < 1e-9:
                s = min(max(dx * math.cos(angle) + dy * math.sin(angle), 0.0), length)
            else:
                cx, cy = x - math.sin(angle) / k, y + math.cos(angle) / k
                s = min(max((math.atan2(q[1] - cy, q[0] - cx) - math.atan2(y - cy, x - cx) + math.pi) % (2 * math.pi) - math.pi, -math.pi), math.pi) / k
                s = min(max(s, 0.0), length)
            px, py, _ = _on(x, y, angle, k, s)
            best = min(best, math.hypot(q[0] - px, q[1] - py))
        worst = max(worst, best)
    return worst


def _on(x, y, angle, k, s):
    if abs(k) < 1e-9:
        return x + s * math.cos(angle), y + s * math.sin(angle), angle
    end = angle + k * s
    return x + (math.sin(end) - math.sin(angle)) / k, y - (math.cos(end) - math.cos(angle)) / k, end
