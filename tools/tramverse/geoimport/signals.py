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
# Eine Geschwindigkeitstafel gilt bis zur nächsten, höchstens aber so weit. Wo die Beschränkung endet, nennt OSM oft nicht.
POSTED_M = 100.0
PRIORITY = {"mode": "priority", "min_green_s": 5, "amber_s": 3, "clearance_s": 3, "announce_m": 200, "transition_s": 3}
# request: Feld „A 5“ am Fahrsignal, doors: Feld „T“. min_green_choices: je Anlage ein anderer Wert.
PROFILE = {"program": {}, "request": False, "doors": False, "min_green_choices": []}
# Ein Fahrsignal ohne bekannte Bilder bekommt die Richtungen, in die es binnen TURN_M weitergeht. Ab TURN_DEG gilt das als Abbiegen.
TURN_M, TURN_DEG = 60.0, 25.0
WAYS = ("left", "straight", "right")
LAMPS = (("request", "anforderung", "A 5"), ("doors", "abfertigung", "A 1"))
CROSSINGS = ("road", "pedestrian")
# Feste Tafeln: OSM-Gruppe -> Anhang der Kennung, wenn am selben Punkt schon etwas steht
BOARDS = {"electricity": "-e", "speed_limit": "-g", "speed_limit_distant": "-gv", "stop": "-h", "crossing_distant": "-bv", "switch": "-k",
          "minor": "-n", "tram": "-t", "traversable": "-v", "passing": "-p"}
# Leuchten, deren Schaltung die Simulation nicht kennt. Sie stehen am Ort, bleiben aber dunkel.
UNLIT = {"crossing": "-ue", "departure": "-a"}
GROUPS = ("main", *BOARDS, *UNLIT)
# Kennungen anderer Regelwerke in OSM. So 5a ist eine Potsdamer Abwandlung von So 5.
ALIASES = {"DE-ESO:ne5": RULES + "ne5", "DE-ESO:lf7": RULES + "lf7", "DE-ViP:so5a": RULES + "so5"}


def has_lights(tags):
    return (tags.get("crossing") == "traffic_signals" or tags.get("level_crossing") == "traffic_signals" or tags.get("crossing:signals") == "yes"
            or tags.get("railway") in ("level_crossing", "tram_level_crossing") and tags.get("crossing:light") == "yes")


class Builder:
    def __init__(self, tracks, track, paths, rulebook_id, roads, prov, report, profile=None):
        # Ampelprofil der Stadt aus der Importbeschreibung. Alle Werte sind Simulationswerte.
        self.profile = {**PROFILE, **(profile or {})}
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

    def place_board(self, tags, spot, preset):
        """Seite laut OSM, sonst preset. Eine Seite, auf der ein anderes Gleis im Weg ist, bleibt frei: Die Tafel hängt dann über dem Gleis."""
        wanted = tags.get("railway:signal:position")
        if wanted not in ("left", "right"):
            return preset if wanted is None else ("overhead", "above", 0.0, OVERHEAD_M)
        x, y, azimuth, _ = self.t.point(spot[0], spot[1])
        a = math.radians(azimuth + (0 if spot[2] == "forward" else 180))
        sign = 1 if wanted == "right" else -1
        others = self.axes[self.axes[:, 2] != self.index[spot[0]]]
        if np.hypot(others[:, 0] - x - sign * math.cos(a) * OFFSET_M, others[:, 1] - y + sign * math.sin(a) * OFFSET_M).min(initial=math.inf) > MAST_CLEAR_M:
            return "mast", wanted, OFFSET_M, HEIGHT_M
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

    def turns(self, spot):
        """In welche Richtungen es hinter dieser Stelle weitergeht: Teilmenge von left, straight, right."""
        sid, at, travel = spot
        heading = lambda s, m, way: self.t.point(s, m)[2] + (0 if way == "forward" else 180)
        first = heading(sid, at, travel)
        found, queue = set(), [(sid, travel, at, TURN_M)]
        while queue:
            here, way, start, left = queue.pop()
            forward = way == "forward"
            room = self.t.length[here] - start if forward else start
            onward = [s for s in self.paths.next((here, way)) if self.paths.allowed(*s)]
            if left <= room or not onward:
                end = start + min(left, room) if forward else start - min(left, room)
                change = (heading(here, end, way) - first + 180) % 360 - 180
                found.add("right" if change > TURN_DEG else "left" if change < -TURN_DEG else "straight")
                continue
            queue += [(*s, 0.0 if s[1] == "forward" else self.t.length[s[0]], left - room) for s in onward]
        return found

    def drive_heads(self, node, tags, spot):
        """Signalgeber eines Fahrsignals. Fehlen Bilder in OSM, ergänzt der Import Halt, Halt erwarten und die Richtungen voraus."""
        known = self.aspects(node, "main", tags)
        code = {self.types[c]["effect"]: c for c in self.types if self.types[c]["group"] == "F"}
        stop, expect = code["stop"], code["expect_stop"]
        go = [c for c in known if self.types[c]["effect"].startswith("proceed")]
        split = "pro Abbiegerichtung" in tags.get("note", "")
        unknown = stop not in known or not go
        if unknown or split:
            ahead = self.turns(spot)
            go += [code[f"proceed_{way}"] for way in WAYS if way in ahead and code[f"proceed_{way}"] not in go]
            self.report.note(f"Fahrsignal {node}: Signalbilder unvollständig in OSM, nach dem Gleisverlauf angenommen: {', '.join([stop, expect, *go])}")
        go.sort(key=lambda c: WAYS.index(self.types[c]["effect"].removeprefix("proceed_")) if self.types[c]["effect"].removeprefix("proceed_") in WAYS else 1)
        if split and len(go) > 1:       # je Richtung ein eigener Geber
            return [{"id": f"fahrt-{i + 1}" if i else "fahrt", "aspects": [stop, expect, c], "initial": stop} for i, c in enumerate(go)]
        aspects = [stop, expect, *go] if unknown else known
        return [{"id": "fahrt", "aspects": aspects, "initial": stop}]

    def placement(self, node, suffix, spot, mount, heads, controller=None):
        kind, side, offset, height = mount
        return {"id": f"sl-{self.t.label(node)}{suffix}", "segment_id": spot[0], "at_m": round(spot[1], 4), "applies_to": spot[2], "mount": kind, "side": side,
                "offset_m": {"value": offset, "meta": self.m_mast()}, "height_m": {"value": round(height, 2), "meta": self.m_mast()},
                "heads": heads, "value_kmh": None, "controller_id": controller, "position_claim": "unconfirmed", "meta": self.m_signal()}

    def build(self, seen=()):
        placed, moving, points = [], [], []
        for item in self.t.candidates:
            node, tags = item["osm_node"], item["tags"]
            for key, value in sorted(tags.items()):
                if value in ALIASES:
                    self.report.note(f"Signal {node}: {value} als {ALIASES[value].removeprefix(RULES)} geführt")
                    tags = {**tags, key: ALIASES[value]}
            groups = {g: v for g in GROUPS if (v := tags.get(f"railway:signal:{g}", "")).startswith(RULES)}
            # Manche Tafeln stehen ohne Regelwerk als railway:signal:tram=st7 in OSM.
            if re.fullmatch(r"(st|sh|so|g) ?\d+ ?a?", bare := tags.get("railway:signal:tram", "")):
                groups["tram"] = RULES + bare
            # Tempotafeln der Verkehrsbetriebe stehen teils ohne Signalcode in OSM. Welche Tafel es ist, ist angenommen.
            if not groups and "Verkehrsbetriebe" in tags.get("operator", "") and tags.get("railway:signal:speed_limit:speed", "").isdigit():
                groups["speed_limit"] = RULES + "g2a"
                self.report.note(f"Signal {node}: Tempotafel ohne Signalcode, als G 2 a angenommen")
            if not groups:
                self.report.note(f"Signal {node}: kein Straßenbahnsignal der übernommenen Gruppen, übersprungen")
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
            mount = self.place_board(tags, spot, self.mast(*spot))
            name = f"sl-{self.t.label(node)}"
            if "main" in groups:
                near[name] = self.guards(node, spot)
                heads = self.drive_heads(node, tags, spot)
                if not near[name]:
                    heads = [{**head, "aspects": [DARK, *head["aspects"]], "initial": DARK} for head in heads]
                    self.report.note(f"Fahrsignal {node}: kein Übergang bis zum nächsten Halt oder Signal. Aufgabe unbekannt, das Signal bleibt dunkel")
                placed.append(self.placement(node, "", spot, mount, heads))
            if "switch" in groups and not self.contact(groups["switch"]):
                above = (*mount[:3], mount[3] + HEAD_M) if "main" in groups else mount
                self.points_signal(node, tags, spot, above, placed, controllers)
            self.unlit(node, tags, groups, spot, mount, placed)
            self.boards(node, tags, groups, spot, mount, placed)
        self.post_speeds(placed)
        for name, spot, keys, signal in seen:
            name = f"sl-{name}"
            # dazu die Übergänge aus OSM, die zwischen Signal und Kreuzung liegen
            keys = list(dict.fromkeys([*keys, *(key for _, kind, key in self.ahead(*spot, signal["before_m"] + SEEN_REACH_M) if kind == "crossing")]))
            near[name] = keys
            meta = self.t.prov.meta("signal-gesehen", [], "assumed", 5, signal["note"])
            heads = self.drive_heads(name, {}, spot)
            placed.append({**self.placement(0, "", spot, self.mast(*spot), heads), "id": name, "meta": meta})
        controllers += self.junctions(near, placed)
        self.lamps(placed)
        placed.sort(key=lambda s: s["id"])
        self.report.stats["Signale aus OSM (Standort unbestätigt)"] = len(placed)
        self.report.stats["Übergänge mit Ampelsteuerung"] = sum(1 + len(c.get("crossing_ids", [])) for c in controllers if c["target_id"].startswith("cx-"))
        return {"placements": placed, "detectors": [], "controllers": sorted(controllers, key=lambda c: c["id"])}

    def contact(self, value):
        """St 2, Weichenkontakt: eine Tafel, obwohl OSM sie in der Gruppe Weichensignal führt."""
        return self.types.get(self.codes.get(value.removeprefix(RULES).lower()), {}).get("form") == "board"

    def boards(self, node, tags, groups, spot, mount, placed):
        """Feste Tafeln: Fahrleitung, Geschwindigkeit, Haltetafel, Überwachungssignal. Mehrere am selben Punkt hängen untereinander."""
        lights = [g for g in ("main", "switch", *UNLIT) if g in groups and any(p["id"].startswith(f"sl-{self.t.label(node)}") for p in placed)]
        hung = len(lights)
        for group, suffix in BOARDS.items():
            if group not in groups or group == "switch" and not self.contact(groups[group]):
                continue
            code = self.codes.get(re.sub(r"\s", "", groups[group].removeprefix(RULES)).lower())
            entry = self.types.get(code)
            if entry is None or entry["form"] != "board":
                self.report.note(f"Signal {node}: Tafel {groups[group]} steht nicht im Signalkatalog, übersprungen")
                continue
            value = None
            if entry.get("value") == "speed_kmh":
                given = tags.get(f"railway:signal:{group}:speed", "")
                if not given.isdigit() or int(given) == 0:
                    self.report.note(f"Signal {node}: {code} ohne lesbare Geschwindigkeit, übersprungen")
                    continue
                value = int(given)
            at = mount if tags.get("railway:signal:position") or group != "electricity" else ("overhead", "above", 0.0, OVERHEAD_M)
            drop = at[3] - (HEAD_M * hung if at[0] == "mast" else -HEAD_M * hung)
            placed.append({**self.placement(node, suffix if len(groups) > 1 else "", spot, (*at[:3], drop), [{"id": "tafel", "aspects": [code], "initial": code}]), "value_kmh": value})
            hung += 1

    def unlit(self, node, tags, groups, spot, mount, placed):
        """Überwachungssignal am Bahnübergang und Abfahrsignal: dunkel aufgestellt, weil ihre Schaltung nicht belegt ist."""
        for group, suffix in UNLIT.items():
            if group not in groups:
                continue
            code = self.codes.get(re.sub(r"\s", "", groups[group].removeprefix(RULES)).lower())
            found = self.aspects(node, group, tags)
            aspects = list(dict.fromkeys([DARK, *([code] if code else []), *found]))
            aspects = [a for a in aspects if a == DARK or self.types[a]["form"] != "board"]
            if len(aspects) == 1:
                self.report.note(f"Signal {node}: {groups[group]} ohne bekanntes Leuchtbild, übersprungen")
                continue
            self.report.note(f"Signal {node}: {groups[group]} steht dunkel da, die Schaltung ist nicht belegt")
            placed.append(self.placement(node, suffix if len(groups) > 1 else "", spot, mount, [{"id": group, "aspects": aspects, "initial": DARK}]))

    def post_speeds(self, placed):
        """Das Tempo hinter einer Tafel G 2 a oder G 4 sinkt auf ihren Wert, damit Schild und Anzeige im Fahrerstand zusammenpassen."""
        marks = defaultdict(list)
        for s in placed:
            code = s["heads"][0]["aspects"][0]
            if self.types[code]["effect"] in ("speed", "speed_end"):
                marks[s["segment_id"], s["applies_to"]].append((s["at_m"], s["value_kmh"]))
        count = 0
        for (sid, travel), boards in sorted(marks.items()):
            for at, limit in boards:
                if limit is None:
                    continue
                queue, seen, count = [(sid, travel, at, POSTED_M)], set(), count + 1
                while queue:
                    here, way, start, left = queue.pop()
                    forward = way == "forward"
                    end = min(self.t.length[here], start + left) if forward else max(0.0, start - left)
                    following = [m for m, _ in marks.get((here, way), []) if (m > start + 0.01 if forward else m < start - 0.01)]
                    stop = (min(following) if forward else max(following)) if following else None
                    if stop is not None and abs(stop - start) < abs(end - start):
                        end = stop
                    self.lower(here, way, min(start, end), max(start, end), limit)
                    left -= abs(end - start)
                    if left > 0.5 and end != stop:
                        for state in self.paths.next((here, way)):
                            if self.paths.allowed(*state) and state not in seen:
                                seen.add(state)
                                queue.append((*state, 0.0 if state[1] == "forward" else self.t.length[state[0]], left))
        if count:
            self.report.stats["Geschwindigkeitstafeln mit Wirkung auf das Tempo"] = count

    def lower(self, sid, travel, a, z, limit):
        """Höchstens limit zwischen a und z in einer Fahrtrichtung."""
        segment = self.paths.segments[sid]
        if segment["direction"] != travel or z - a < 0.5:
            return
        meta = self.t.prov.meta("tempo-tafel", [], "assumed", 5, "Tempo nach einer Geschwindigkeitstafel aus OSM. Reichweite bis zur nächsten Tafel, höchstens 100 m, angenommen.")
        out = []
        for part in segment["speed"]:
            x, y = part["from_m"], part["to_m"]
            for p, q, inside in ((x, min(y, a), False), (max(x, a), min(y, z), True), (max(x, z), y, False)):
                if q - p > 1e-3:
                    lowered = inside and part["limit_kmh"] > limit
                    piece = {**part, "from_m": round(p, 6), "to_m": round(q, 6), **({"limit_kmh": float(limit), "meta": meta} if lowered else {})}
                    if out and (out[-1]["limit_kmh"], out[-1]["meta"]) == (piece["limit_kmh"], piece["meta"]):
                        out[-1]["to_m"] = piece["to_m"]
                    else:
                        out.append(piece)
        segment["speed"] = out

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
        if switch is not None and shown and len(shown) < len(switch["branches"]) and shown <= {b["side"] for b in switch["branches"]}:
            aspects = [DARK, *aspects]       # die andere Lage zeigt das Signal nicht an
        elif switch is None or len(shown) != len(switch["branches"]):
            if aspects:
                self.report.note(f"Weichensignal {node}: {'keine Weiche voraus' if switch is None else 'passt nicht zur nächsten Weiche ' + key}, das Signal bleibt dunkel")
                placed.append(self.placement(node, "-w", spot, mount, [{"id": "weiche", "aspects": [DARK, *aspects], "initial": DARK}]))
            return
        sides = [b["side"] for b in switch["branches"]]
        if not shown <= set(sides):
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

    def program(self, key):
        out = {**PRIORITY, **self.profile["program"]}
        if choices := self.profile["min_green_choices"]:
            out["min_green_s"] = choices[int(self.node_of[key]) % len(choices)]
        return out

    def lamps(self, placed):
        """Zusatzfelder A und T an Fahrsignalen mit Ampelsteuerung, soweit das Stadtprofil sie vorsieht. Annahme je Mast."""
        for s in placed:
            if s["controller_id"] and s["heads"][0]["id"] == "fahrt" and str(s["controller_id"]).startswith("ct-"):
                s["heads"] += [{"id": head, "aspects": [DARK, code], "initial": DARK} for wanted, head, code in LAMPS
                               if self.profile[wanted] and code in self.types]
        # Ein Weichensignal am selben Punkt hängt über allen Gebern.
        by_id = {s["id"]: s for s in placed}
        for s in placed:
            points = by_id.get(s["id"] + "-w")
            if points and s["heads"][0]["id"] == "fahrt" and s["mount"] == "overhead":
                points["height_m"]["value"] = round(s["height_m"]["value"] + HEAD_M * len(s["heads"]), 2)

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
                        "signal_ids": signals, "detector_ids": [], "program_claim": "generic", "program": self.program(first), "meta": self.m_program()})
            self.report.note(f"Ampel {name}: {', '.join(keys)}, " + (f"Signale {', '.join(signals)}" if signals else "Bahnsignale nicht belegt, die Simulation sichert unsichtbar"))
        for node, (_, _, tags) in sorted(self.t.x.nodes.items()):
            if has_lights(tags) and self.t.inside(node) and node in self.t.place and f"cx-{self.t.label(node)}" not in root:
                self.report.note(f"Ampel an Knoten {node}: OSM trägt dort keinen Übergang ein, sondern {tags.get('railway') or tags.get('highway')}. Nicht gesteuert")
        return out


def build(tracks, track, paths, rulebook_id, roads, prov, report, profile=None, seen=()):
    return Builder(tracks, track, paths, rulebook_id, roads, prov, report, profile).build(seen)


# Ein gesehener Übergang umfasst jedes Gleis, das so nah am genannten Punkt vorbeiführt.
SEEN_REACH_M = 14.0


def seen_crossings(tracks, track, junctions, projector, meta):
    """Vor Ort oder auf einem Bild gesehene Ampelkreuzungen, die OSM nicht als Übergang führt (Importbeschreibung,
    seen_signals). Trägt die Übergänge in track ein und gibt je Signal (Kennung, Gleislage, Übergänge, Angaben) zurück."""
    def local(lat, lon):
        x, y = (float(np.ravel(v)[0]) for v in projector.wgs84([lon], [lat]))
        return np.array((x, y))

    out = []
    for junction in junctions:
        centre = local(junction["lat"], junction["lon"])
        keys, through = [], {}
        for sid, length in sorted(tracks.length.items()):
            steps = np.linspace(0, length, max(2, int(length * 2)))
            points = np.array([tracks.point(sid, float(a))[:2] for a in steps])
            gaps = np.hypot(*(points - centre).T)
            best = int(gaps.argmin())
            if gaps[best] > SEEN_REACH_M:
                continue
            at = float(steps[best])
            key = f"cx-{junction['id']}-{len(keys) + 1}"
            track["crossings"].append({"id": key, "kind": "road", "protection": "signals", "meta": meta,
                                       "tracks": [{"segment_id": sid, "from_m": round(max(0.0, at - 5.0), 4), "to_m": round(min(length, at + 5.0), 4)}]})
            keys.append(key)
            through[sid] = (at, steps, points)
        if not keys:
            raise ValueError(f"seen_signals {junction['id']}: am Punkt liegt kein Gleis")
        for signal in junction["signals"]:
            start = local(*signal["from"])
            sid, gap = min(((sid, float(np.hypot(*(points - start).T).min())) for sid, (_, _, points) in through.items()), key=lambda v: v[1])
            at, steps, points = through[sid]
            before = float(steps[int(np.hypot(*(points - start).T).argmin())])
            travel = "forward" if before < at else "backward"
            here = at - signal["before_m"] if travel == "forward" else at + signal["before_m"]
            out.append((signal["id"], (sid, min(tracks.length[sid], max(0.0, here)), travel), keys, signal))
    return out
