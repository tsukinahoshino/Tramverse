"""Gleishöhen fahrbar machen: Unterführungen und Brückenenden neu verbinden, Steigungen begrenzen.

Ein Geländemodell kennt an diesen Stellen nur den Damm darüber oder die Böschung daneben. Alle anderen Höhen bleiben, wie sie sind.
"""
import numpy as np

MAX_PERMILLE = 60.0       # angenommen, kein Nachweis der Strecken
EDGE_REACH_M = 6.0        # so nah am Ende einer Brücke oder eines Tunnels gilt die Geländehöhe nicht
ROUNDS = 6000


def level(track, structures, underpasses, locate, report, limit=MAX_PERMILLE):
    """Ändert Knotenhöhen und Neigungen in track.

    structures: Kennungen der Brücken- und Tunnelsegmente; underpasses: [(west, süd, ost, nord)];
    locate(Segment, Meter) -> (x, y) im selben Bezugssystem.
    """
    index = {n["id"]: i for i, n in enumerate(track["nodes"])}
    height = [n["position"][2] for n in track["nodes"]]
    ends = {e for s in track["segments"] if s["id"] in structures for e in (s["from_node"], s["to_node"])}
    steep = set()                             # nur dort, wo daneben wirklich eine zu steile Stufe liegt
    for s in track["segments"]:
        total = s["gradient"][-1]["to_m"]
        for part in s["gradient"]:
            if abs(part["start_permille"]) > limit:
                steep |= ({s["from_node"]} if part["from_m"] < 2 * EDGE_REACH_M else set()) | ({s["to_node"]} if total - part["to_m"] < 2 * EDGE_REACH_M else set())
    ends &= steep
    loose = [n["id"] in ends for n in track["nodes"]]
    chains, edges = [], []
    for s in track["segments"]:
        chain, h, total = [index[s["from_node"]]], height[index[s["from_node"]]], s["gradient"][-1]["to_m"]
        for part in s["gradient"]:
            h += part["start_permille"] / 1000 * (part["to_m"] - part["from_m"])
            if part is s["gradient"][-1]:
                chain.append(index[s["to_node"]])
            else:
                chain.append(len(height))
                height.append(h)
                at = part["to_m"]
                loose.append(s["from_node"] in ends and at < EDGE_REACH_M or s["to_node"] in ends and total - at < EDGE_REACH_M)
            edges.append((chain[-2], chain[-1], part["to_m"] - part["from_m"]))
        chains.append((s, chain))
        if underpasses:
            for i, metre in zip(chain, [0.0] + [p["to_m"] for p in s["gradient"]]):
                x, y = locate(s["id"], metre)
                loose[i] = loose[i] or any(w <= x <= e and b <= y <= n for w, b, e, n in underpasses)
    h, loose = np.array(height), np.array(loose, dtype=bool)
    before = h.copy()
    a, b = (np.array([e[k] for e in edges]) for k in (0, 1))
    run = np.maximum(np.array([e[2] for e in edges]), 1e-6)
    keep = a != b
    a, b, run = a[keep], b[keep], run[keep]
    size = len(h)
    spread = lambda va, vb: np.bincount(a, va, size) + np.bincount(b, vb, size)
    share = spread(1 / run, 1 / run)
    if loose.any() and not loose.all():      # gerade Verbindung zwischen den verlässlichen Höhen
        for _ in range(ROUNDS):
            mean = spread(h[b] / run, h[a] / run) / np.maximum(share, 1e-9)
            step = np.where(loose & (share > 0), mean - h, 0.0)
            h += step
            if np.abs(step).max() < 1e-5:
                break
    top = limit / 1000 * run
    if (np.abs(h[b] - h[a]) > top + 1e-4).any():
        ease = np.where(loose, 1.0, 0.25)      # die unsicheren Punkte geben zuerst nach
        for _ in range(ROUNDS):
            rise = h[b] - h[a]
            over = np.sign(rise) * np.maximum(np.abs(rise) - top * 0.995, 0.0)
            if np.abs(over).max() < 1e-4:
                break
            hit = (over != 0).astype(float)
            both = ease[a] + ease[b]
            h += spread(over * ease[a] / both, -over * ease[b] / both) / np.maximum(spread(hit, hit), 1.0)
    moved = np.abs(h - before)
    for n, i in index.items():
        track["nodes"][i]["position"][2] = round(float(h[i]), 4)
    changed = 0
    for s, chain in chains:
        if moved[chain].max() < 1e-4:
            continue
        changed += 1
        levels = [round(float(h[i]), 4) if i < len(index) else float(h[i]) for i in chain]
        for part, low, high in zip(s["gradient"], levels, levels[1:]):
            part["start_permille"] = part["end_permille"] = round((high - low) / (part["to_m"] - part["from_m"]) * 1000, 6)
    steepest = max((abs(p["start_permille"]) for s in track["segments"] for p in s["gradient"]), default=0.0)
    report.stats["Steilste Gleisneigung Promille"] = round(steepest, 1)
    if changed:
        report.stats["Segmente mit angeglichener Höhe"] = changed
        report.note(f"{changed} Segmente an Brückenenden, Unterführungen und zu steilen Stellen in der Höhe angeglichen, höchstens {moved.max():.1f} m. Grenze {limit:.0f} Promille angenommen")
