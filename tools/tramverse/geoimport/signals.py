"""Signaltechnik aus OSM: Standorte der Straßenbahnsignale, wozu sie gehören und welche Übergänge eine Ampel haben.

OSM ist kein Standortnachweis im Sinne der Projektregeln. Jedes Signal bekommt deshalb position_claim unconfirmed und
kommt in keine stabile Version. Welchen Übergang oder welche Weiche ein Signal sichert, steht nicht in OSM. Das folgt
hier aus der Lage und steht mit jeder Annahme im Importbericht.
"""
import math
import re
from collections import defaultdict

import numpy as np

from .. import contracts

RULES = "DE-BOStrab:"
DARK = "dunkel"
# Ein Fahrsignal sichert die Übergänge mit Ampel bis hierher, aber nicht über den nächsten Halt oder das nächste Fahrsignal hinaus.
REACH_M = 90.0
# Nennt OSM voraus keine Ampel, zählen Übergänge bis hierher.
NEAR_M = 30.0
# So weit voraus liegt die Weiche eines Weichensignals höchstens.
SWITCH_REACH_M = 200.0
# Lichter Abstand eines Mastes zur Achse anderer Gleise.
MAST_CLEAR_M = 1.8
OFFSET_M, HEIGHT_M, HEAD_M = 2.2, 2.5, 0.36
OVERHEAD_M = 5.9       # über dem Fahrdraht
PRIORITY = {"mode": "priority", "min_green_s": 5, "amber_s": 3, "clearance_s": 3}
CROSSINGS = ("road", "pedestrian")


def has_lights(tags):
    return tags.get("crossing") == "traffic_signals" or tags.get("crossing:signals") == "yes" or tags.get("railway") == "level_crossing" and tags.get("crossing:light") == "yes"


class Builder:
    def __init__(self, tracks, track, paths, rulebook_id, roads, prov, report):
        self.t, self.track, self.paths, self.report = tracks, track, paths, report
        self.types = contracts.signal_types(rulebook_id)
        self.codes = {re.sub(r"\s", "", code).lower(): code for code in self.types}
        self.roads = roads
        captured = tracks.x.timestamp[:10] if tracks.x.timestamp else None
        sources = sorted({e["source"] for near in tracks.adj.values() for e in near.values()})
        self.m_signal = lambda: prov.meta("signal-osm", sources, "single_source", 4, "Standort und Signalbilder laut OpenStreetMap, vor Ort nicht geprüft. Kein Standortnachweis.", captured)
        self.m_mast = lambda: prov.meta("signal-mast-angenommen", [], "assumed", 5, "Abstand, Höhe, Seite und Bauform angenommen, OSM nennt sie nicht.")
        self.m_program = lambda: prov.meta("signal-steuerung-angenommen", sources, "assumed", 5,
                                           "Dass es eine Ampel oder ein Signal gibt, steht in OSM. Zuordnung, Anmeldung und Schaltzeiten sind angenommen.", captured)
        # Übergang -> OSM-Knoten und Lage im Gleis
        self.node_of = {f"cx-{tracks.label(node)}": node for node in tracks.place}
        self.at = defaultdict(list)     # Segment -> [(Meter, Art, Kennung)]
        for c in track["crossings"]:
            if c["kind"] in CROSSINGS:
                for span in c["tracks"]:
                    self.at[span["segment_id"]].append(((span["from_m"] + span["to_m"]) / 2, "crossing", c["id"]))
        for p in track["platforms"]:
            for travel in ("forward", "backward"):
                if p["travel"] in (travel, "both"):
                    self.at[p["stop_point"]["segment_id"]].append((p["stop_point"]["at_m"], "stop " + travel, p["id"]))
        self.tips = {(w["tip"]["segment_id"], w["tip"]["end"]): w for w in track["switches"]}
        self.lit = {cx for cx, node in self.node_of.items() if has_lights(tracks.x.nodes[node][2])}
        self.axes = np.array([(*tracks.point(s, float(a))[:2], i) for i, (s, length) in enumerate(sorted(tracks.length.items()))
                              for a in np.linspace(0, length, max(2, int(length)))])
        self.index = {s: i for i, s in enumerate(sorted(tracks.length))}

    # --- Lage und Richtung ---------------------------------------------------------
    def spot(self, node):
        """(Segment, Meter, Fahrtrichtung in Wegrichtung) eines Knotens am Gleis, sonst None."""
        for _, (refs, tags) in sorted(self.t.x.ways.items()):
            if node not in refs or tags.get("railway") != "tram" or node not in self.t.place:
                continue
            i = refs.index(node)
            for step in (1, -1):
                j = i + step
                while 0 <= j < len(refs):
                    for sid, at, _ in self.t.place.get(refs[j], ()):
                        for mine, here, _ in self.t.place[node]:
                            if mine == sid and abs(at - here) > 0.05:
                                return sid, here, "forward" if (at > here) == (step > 0) else "backward"
                    j += step
        return None

    def ahead(self, sid, at, travel, reach):
        """[(Abstand, Art, Kennung)] auf allen erlaubten Wegen voraus, je Weg bis zum nächsten Halt."""
        out, queue, seen = [], [(sid, travel, at, 0.0, None)], set()
        while queue:
            sid, travel, at, passed, stop = queue.pop(0)
            length = self.t.length[sid]
            ahead = lambda m: m - at if travel == "forward" else at - m
            found = sorted((ahead(m), kind, key) for m, kind, key in self.at[sid] if ahead(m) > 0.0)
            for gap, kind, key in found:
                if passed + gap > reach:
                    break
                if kind.startswith("stop"):
                    if kind == "stop " + travel and passed + gap > 2.0:
                        stop = passed + gap
                        break
                    continue
                if kind.startswith("signal") and kind != "signal " + travel:
                    continue
                out.append((passed + gap, kind.split()[0], key))
            passed += length - at if travel == "forward" else at
            if stop is not None or passed > reach:
                continue
            switch = self.tips.get((sid, "end" if travel == "forward" else "start"))
            if switch:
                out.append((passed, "switch", switch["id"]))
            for state in self.paths.next((sid, travel)):
                if self.paths.allowed(*state) and state not in seen:
                    seen.add(state)
                    queue.append((*state, 0.0 if state[1] == "forward" else self.t.length[state[0]], passed, None))
        return sorted(out)

    def mast(self, sid, at, travel):
        """(Bauform, Seite, Abstand, Höhe): rechts vom Gleis, über dem Gleis nur, wenn dort ein anderes Gleis liegt."""
        x, y, azimuth, _ = self.t.point(sid, at)
        a = math.radians(azimuth + (0 if travel == "forward" else 180))
        right = (math.cos(a), -math.sin(a))
        others = self.axes[self.axes[:, 2] != self.index[sid]]
        for side, sign in (("right", 1), ("left", -1)):
            p = (x + sign * right[0] * OFFSET_M, y + sign * right[1] * OFFSET_M)
            if np.hypot(others[:, 0] - p[0], others[:, 1] - p[1]).min() > MAST_CLEAR_M:
                return "mast", side, OFFSET_M, HEIGHT_M
        return "overhead", "above", 0.0, OVERHEAD_M

    # --- Aufbau ---------------------------------------------------------------------
    def aspects(self, node, group, tags):
        """Signalbilder aus railway:signal:<group>:states, unbekannte werden genannt und weggelassen."""
        out = []
        for state in tags.get(f"railway:signal:{group}:states", "").split(";"):
            key = state.strip().removeprefix(RULES).lower()
            if key in self.codes and self.codes[key] not in out:
                out.append(self.codes[key])
            elif key:
                self.report.note(f"Signal {node}: Begriff {key} steht nicht im Signalkatalog, weggelassen")
        return out

    def placement(self, node, suffix, spot, mount, heads, controller=None):
        kind, side, offset, height = mount
        return {"id": f"sl-{self.t.label(node)}{suffix}", "segment_id": spot[0], "at_m": round(spot[1], 4), "applies_to": spot[2], "mount": kind, "side": side,
                "offset_m": {"value": offset, "meta": self.m_mast()}, "height_m": {"value": round(height, 2), "meta": self.m_mast()},
                "heads": heads, "value_kmh": None, "controller_id": controller, "position_claim": "unconfirmed", "meta": self.m_signal()}

    def build(self):
        placed, moving, points = [], [], []
        for item in self.t.candidates:
            node, tags = item["osm_node"], item["tags"]
            groups = {g: v for g in ("main", "switch", "electricity") if (v := tags.get(f"railway:signal:{g}", "")).startswith(RULES)}
            if not groups:
                self.report.note(f"Signal {node}: kein Straßenbahnsignal der Gruppen Fahrsignal, Weichensignal oder Fahrleitung, übersprungen")
                continue
            spot = self.spot(node)
            if spot is None:
                self.report.note(f"Signal {node}: liegt an keinem übernommenen Gleis, übersprungen")
                continue
            sid, at, travel = spot
            wanted = tags.get("railway:signal:direction")
            if wanted == "backward":
                travel = "backward" if travel == "forward" else "forward"
            if not self.paths.allowed(sid, travel):
                if wanted:
                    self.report.warn(f"Signal {node}: gilt laut OSM gegen die angenommene Fahrtrichtung von {sid}. Fahrtrichtung oder Signal prüfen")
                travel = "forward" if travel == "backward" else "backward"
            points.append((node, tags, groups, (sid, at, travel)))
            if "main" in groups:
                self.at[sid].append((at, "signal " + travel, f"sl-{self.t.label(node)}"))
        controllers, near = [], {}
        for node, tags, groups, spot in points:
            mount = self.mast(*spot)
            name = f"sl-{self.t.label(node)}"
            if "main" in groups:
                aspects = self.aspects(node, "main", tags)
                effects = {self.types[a]["effect"] for a in aspects}
                stop = next((a for a in aspects if self.types[a]["effect"] == "stop"), None)
                if stop is None or not any(e.startswith("proceed") for e in effects):
                    self.report.warn(f"Signal {node}: OSM nennt nicht Halt und Fahrt, übersprungen")
                else:
                    near[name] = self.guards(node, spot)
                    head = {"id": "fahrt", "aspects": aspects, "initial": stop}
                    if not near[name]:
                        head = {"id": "fahrt", "aspects": [DARK, *aspects], "initial": DARK}
                        self.report.note(f"Fahrsignal {node}: kein Übergang bis zum nächsten Halt oder Signal. Aufgabe unbekannt, das Signal bleibt dunkel")
                    placed.append(self.placement(node, "", spot, mount, [head]))
            if "switch" in groups:
                above = (*mount[:3], mount[3] + HEAD_M) if "main" in groups else mount
                self.points_signal(node, tags, spot, above, placed, controllers)
            if "electricity" in groups:
                code = self.codes.get(groups["electricity"].removeprefix(RULES).lower())
                if code is None:
                    self.report.note(f"Signal {node}: Fahrleitungssignal {groups['electricity']} steht nicht im Signalkatalog, übersprungen")
                else:
                    placed.append(self.placement(node, "-e" if len(groups) > 1 else "", spot, ("overhead", "above", 0.0, OVERHEAD_M), [{"id": "tafel", "aspects": [code], "initial": code}]))
        controllers += self.junctions(near, placed)
        placed.sort(key=lambda s: s["id"])
        self.report.stats["Signale aus OSM (Standort unbestätigt)"] = len(placed)
        self.report.stats["Übergänge mit Ampelsteuerung"] = sum(1 + len(c.get("crossing_ids", [])) for c in controllers if c["target_id"].startswith("cx-"))
        return {"placements": placed, "detectors": [], "controllers": sorted(controllers, key=lambda c: c["id"])}

    def guards(self, node, spot):
        """Übergänge, die ein Fahrsignal sichert: bis zum letzten mit Ampel, ohne Ampel die nahen."""
        found = []
        for gap, kind, key in self.ahead(*spot, REACH_M):
            if kind == "signal":
                break
            if kind == "crossing":
                found.append((gap, key))
        last = max((gap for gap, key in found if key in self.lit), default=None)
        if last is not None:
            return [key for gap, key in found if gap <= last]
        out = [key for gap, key in found if gap <= NEAR_M]
        if out:
            self.report.note(f"Fahrsignal {node}: OSM nennt voraus keine Ampel. Angenommen ist, dass es {', '.join(out)} sichert")
        return out

    def points_signal(self, node, tags, spot, mount, placed, controllers):
        aspects = self.aspects(node, "switch", tags)
        if aspects and all(self.types[a]["form"] == "board" for a in aspects):      # feste Tafel, zum Beispiel W 14
            placed += [self.placement(node, f"-w{i}" if i else "-w", spot, mount, [{"id": "weiche", "aspects": [a], "initial": a}]) for i, a in enumerate(aspects)]
            return
        gap, key = next(((gap, key) for gap, kind, key in self.ahead(*spot, SWITCH_REACH_M) if kind == "switch"), (None, None))
        name = f"sl-{self.t.label(node)}-w"
        shown = {re.sub(r"^switch_|_locked$", "", self.types[a]["effect"]) for a in aspects}
        switch = next((w for w in self.track["switches"] if w["id"] == key), None)
        if switch is None or len(shown) != len(switch["branches"]):
            if aspects:
                self.report.note(f"Weichensignal {node}: {'keine Weiche voraus' if switch is None else 'passt nicht zur nächsten Weiche ' + key}, das Signal bleibt dunkel")
                placed.append(self.placement(node, "-w", spot, mount, [{"id": "weiche", "aspects": [DARK, *aspects], "initial": DARK}]))
            return
        sides = [b["side"] for b in switch["branches"]]
        if set(sides) != shown:
            # Die Zweige stehen von links nach rechts. Das Signal sagt, wie die Fahrtrichtungen dort heißen.
            order = [s for s in ("left", "straight", "right") if s in shown]
            for branch, side in zip(switch["branches"], order):
                branch["side"] = side
            self.report.note(f"{key}: Zweige heißen nach Weichensignal {node} jetzt {' und '.join(order)} statt {' und '.join(sides)}")
        self.report.note(f"Weichensignal {node}: gehört nach der Lage zu {key}, {gap:.0f} m voraus")
        known = next((c for c in controllers if c["target_id"] == key and c["kind"] == "switch"), None)
        if known is None:
            known = {"id": f"ct-{key}", "kind": "switch", "target_id": key, "signal_ids": [], "detector_ids": [], "program_claim": "generic",
                     "program": {"mode": "on_request", "release_delay_s": 0}, "meta": self.m_program()}
            controllers.append(known)
        known["signal_ids"].append(name)
        placed.append(self.placement(node, "-w", spot, mount, [{"id": "weiche", "aspects": aspects, "initial": aspects[0]}], known["id"]))

    def junctions(self, near, placed):
        """Übergänge zu Kreuzungen zusammenfassen: was ein Signal gemeinsam sichert und was an derselben Straße liegt."""
        root = {}

        def find(a):
            root.setdefault(a, a)
            while root[a] != a:
                a = root[a]
            return a

        def join(keys):
            for key in keys[1:]:
                root[max(find(keys[0]), find(key))] = min(find(keys[0]), find(key))

        crossing = {c["id"]: c for c in self.track["crossings"]}
        controlled = {key for keys in near.values() for key in keys} | {key for key in self.lit if key in crossing}
        for key in sorted(controlled):
            find(key)
        for keys in near.values():
            join(keys)
        for road in self.roads:
            keys = [c["crossing_id"] for c in road["crossings"]]
            if controlled & set(keys):
                join(keys)
        groups = defaultdict(list)
        for key in sorted(root):
            groups[find(key)].append(key)
            if key in self.lit:
                crossing[key]["protection"] = "signals"
        out = []
        for first, keys in sorted(groups.items()):
            name = "ct-" + first[3:]
            signals = sorted(s for s, guarded in near.items() if guarded and find(guarded[0]) == first)
            for s in placed:
                if s["id"] in signals:
                    s["controller_id"] = name
            level = all(self.t.x.nodes[self.node_of[k]][2].get("railway") == "level_crossing" for k in keys if k in self.lit) and any(k in self.lit for k in keys)
            out.append({"id": name, "kind": "level_crossing" if level else "road_intersection", "target_id": keys[0], **({"crossing_ids": keys[1:]} if keys[1:] else {}),
                        "signal_ids": signals, "detector_ids": [], "program_claim": "generic", "program": dict(PRIORITY), "meta": self.m_program()})
            self.report.note(f"Ampel {name}: {', '.join(keys)}, " + (f"Signale {', '.join(signals)}" if signals else "Bahnsignale nicht belegt, die Simulation sichert unsichtbar"))
        for node, (_, _, tags) in sorted(self.t.x.nodes.items()):
            if has_lights(tags) and self.t.inside(node) and node in self.t.place and f"cx-{self.t.label(node)}" not in root:
                self.report.note(f"Ampel an Knoten {node}: OSM trägt dort keinen Übergang ein, sondern {tags.get('railway') or tags.get('highway')}. Nicht gesteuert")
        return out


def build(tracks, track, paths, rulebook_id, roads, prov, report):
    return Builder(tracks, track, paths, rulebook_id, roads, prov, report).build()
