"""Streifen entlang der Gleise: welche 250-m-Kacheln ein Paket braucht. Lange Strecken kämen sonst auf ein Vielfaches an Fläche."""
import math

CHUNK = 250


def cells(points, reach_m):
    """Kacheln (Ost // 250, Nord // 250), deren Rechteck höchstens reach_m von einem der Punkte entfernt ist."""
    out = set()
    for x, y in points:
        for i in range(int((x - reach_m) // CHUNK), int((x + reach_m) // CHUNK) + 1):
            for j in range(int((y - reach_m) // CHUNK), int((y + reach_m) // CHUNK) + 1):
                dx = max(i * CHUNK - x, 0.0, x - (i + 1) * CHUNK)
                dy = max(j * CHUNK - y, 0.0, y - (j + 1) * CHUNK)
                if math.hypot(dx, dy) <= reach_m:
                    out.add((i, j))
    return out


def along(line, step=10.0):
    """Punkte auf einem Linienzug, höchstens step Meter auseinander."""
    for (ax, ay), (bx, by) in zip(line, line[1:]):
        count = max(1, math.ceil(math.hypot(bx - ax, by - ay) / step))
        for i in range(count):
            yield ax + (bx - ax) * i / count, ay + (by - ay) * i / count
    yield line[-1]


def clip(line, keep, offset):
    """Teile eines Linienzugs, die in den Kacheln keep liegen. line in Paketkoordinaten, offset ist der Ursprung."""
    parts, current = [], []
    for a, b in zip(line, line[1:]):
        cuts = {0.0, 1.0}
        for axis in (0, 1):
            low, high = sorted((a[axis] + offset[axis], b[axis] + offset[axis]))
            for n in range(int(low // CHUNK) + 1, int(high // CHUNK) + 1):
                share = (n * CHUNK - offset[axis] - a[axis]) / (b[axis] - a[axis])
                if 0.0 < share < 1.0:
                    cuts.add(share)
        cuts = sorted(cuts)
        at = lambda t: a if t == 0.0 else b if t == 1.0 else (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        for s, t in zip(cuts, cuts[1:]):
            x, y = at((s + t) / 2)
            if (int((x + offset[0]) // CHUNK), int((y + offset[1]) // CHUNK)) in keep:
                current = current or [at(s)]
                current.append(at(t))
            elif current:
                parts.append(current)
                current = []
    if current:
        parts.append(current)
    return parts
