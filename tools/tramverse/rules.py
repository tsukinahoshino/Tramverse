"""Regeln über Dateigrenzen hinweg. Jede Regel hat einen Code, der auch im Architektur-Dokument steht."""
import re
import datetime as dt
import math
from collections import defaultdict

from . import geometry as geo
from .contracts import CONTRACTS, DARK, Finding, catalog, read_json, rulebook, signal_types

# Toleranzen des Vertrags
POSITION_TOL_M = 0.10
HEIGHT_TOL_M = 0.05
JOINT_TOL_DEG = 0.5
SWITCH_TOL_DEG = 2.0
EPS = 0.001
# Warnschwellen, reine Projektannahmen
RADIUS_WARN_M = 15.0
GRADIENT_WARN_PERMILLE = 100.0
ADHESION_WARN = 0.35
SIGN_TOL_M = 5.0

POSITION_PROOF = {"operator_document", "survey", "photo", "archive", "official_geodata"}
STRONG_PROOF = {"operator_document", "survey", "official_geodata", "law", "archive"}
PROCEED = {"proceed", "proceed_straight", "proceed_right", "proceed_left", "proceed_limited"}
CONTROLLER_TARGET = {"single_track": "ss-", "switch": "sw-", "road_intersection": "cx-", "level_crossing": "cx-", "departure": "pf-"}


def _bounds(partial):
    """Frühester und spätester Tag einer Datumsangabe mit Jahr, Monat oder Tag."""
    parts = [int(p) for p in partial.split("-")]
    if len(parts) == 3:
        day = dt.date(*parts)
        return day, day
    if len(parts) == 2:
        first = dt.date(parts[0], parts[1], 1)
        return first, (first.replace(day=28) + dt.timedelta(days=4)).replace(day=1) - dt.timedelta(days=1)
    return dt.date(parts[0], 1, 1), dt.date(parts[0], 12, 31)


class Checker:
    def __init__(self, data, channel=None):
        self.d = data
        self.found = []
        self.channel = channel or data["package"]["channel"]
        self.fictional = data["package"]["city"]["fictional"]
        track = data["track"]
        self.seg = {s["id"]: s for s in track["segments"]}
        self.node = {n["id"]: n for n in track["nodes"]}
        self.length = {i: geo.alignment_length(s["alignment"]) for i, s in self.seg.items()}
        self.meta = {m["id"]: m for m in data["provenance"]["metas"]}
        self.source = {s["id"]: s for s in data["provenance"]["sources"]}
        self.license = {l["id"]: l for l in data["provenance"]["licenses"]}
        self.signal = {s["id"]: s for s in data["signals"]["placements"]}
        self.platform = {p["id"]: p for p in track["platforms"]}

    # --- Meldungen
    def error(self, code, where, text):
        self.found.append(Finding(code, "Fehler", where, text))

    def warn(self, code, where, text):
        self.found.append(Finding(code, "Warnung", where, text))

    def policy(self, code, where, text):
        """Fehler für stabile Pakete, sonst Warnung."""
        (self.error if self.channel == "stable" else self.warn)(code, where, text)

    def run(self):
        if not self.references():
            return self.found
        for rule in (self.package, self.provenance, self.track_geometry, self.track_operation, self.signals, self.timetable, self.roads, self.vehicles, self.cabs, self.city, self.depot):
            rule()
        return self.found

    # --- X: Kennungen und Verweise
    def references(self):
        d, t = self.d, self.d["track"]
        pools = {
            "nd": t["nodes"], "sg": t["segments"], "sw": t["switches"], "cx": t["crossings"], "ss": t["single_track_sections"], "hs": t["stops"], "pf": t["platforms"], "fd": t["feeding_sections"], "ms": t.get("masts", []),
            "sl": d["signals"]["placements"], "dt": d["signals"]["detectors"], "ct": d["signals"]["controllers"],
            "sv": d["timetable"]["services"], "ln": d["timetable"]["lines"], "pt": d["timetable"]["patterns"], "tr": d["timetable"]["trips"], "co": d["timetable"]["courses"],
            "ch": d["city"]["chunks"], "cl": d["city"]["clusters"], "pr": d["city"]["prototypes"], "bd": d["city"]["buildings"],
            "rd": d.get("roads", {}).get("roads", []),
            "src": d["provenance"]["sources"], "lic": d["provenance"]["licenses"], "mt": d["provenance"]["metas"],
            "vh": list(d["vehicles"].values()), "cb": list(d["cabs"].values()),
        }
        known = {}
        for prefix, items in pools.items():
            seen = set()
            for item in items:
                if item["id"] in seen:
                    self.error("X3", item["id"], "Kennung doppelt vergeben")
                seen.add(item["id"])
            known[prefix] = seen
        package_id = d["package"]["package_id"]
        for key in ("provenance", "track", "signals", "timetable", "city", "roads", "depot"):
            if key in d and d[key]["package_id"] != package_id:
                self.error("X2", key, f"gehört zu {d[key]['package_id']}, nicht zu {package_id}")

        self.used_meta = defaultdict(set)

        def walk(value, where, top):
            if isinstance(value, dict):
                label = value["id"] if isinstance(value.get("id"), str) else where
                for key, child in value.items():
                    if key in ("id", "claims") or top == "provenance" and key == "reviewed_by":
                        continue
                    walk(child, label, top)
            elif isinstance(value, list):
                for child in value:
                    walk(child, where, top)
            elif isinstance(value, str):
                prefix, dash, _ = value.partition("-")
                if dash and prefix in known and " " not in value and "/" not in value and "." not in value:
                    if value not in known[prefix]:
                        self.error("X4", where, f"Verweis auf {value}, das es nicht gibt")
                    elif prefix == "mt":
                        self.used_meta[value].add(where)

        for key in ("provenance", "track", "signals", "timetable", "city", "roads", "depot", "vehicles", "cabs"):
            if key in d:
                walk(d[key], key, key)
        return not self.found

    # --- E: Epoche und Paket
    def package(self):
        p, ep = self.d["package"], self.d["package"]["epoch"]
        ref = dt.date.fromisoformat(ep["reference_date"])
        if p["package_id"] != f"{p['city']['slug']}-{ep['slug']}":
            self.error("E1", "package", "package_id muss aus Stadt und Epoche bestehen")
        if not ep["valid_from"] <= ep["reference_date"] <= ep["valid_to"]:
            self.error("E1", "package", "Stichtag liegt außerhalb der Epoche")
        if self.d["signals"]["rulebook_id"] != ep["rulebook_id"]:
            self.error("E3", "signals", "Signalregelwerk weicht von der Epoche ab")
        book = self.book = rulebook(ep["rulebook_id"])
        self.catalog = signal_types(ep["rulebook_id"])
        if book is None or book["scope"] != "tram":
            self.error("E3", "package", f"Regelwerk {ep['rulebook_id']} ist kein eingetragenes Straßenbahn-Regelwerk")
            return
        start, end = book["valid_from"], book["valid_to"]
        if start and ref < _bounds(start)[0] or end and end != "open" and ref > _bounds(end)[1]:
            self.error("E3", "package", f"Regelwerk {book['id']} galt am Stichtag nicht")
        if not book["catalog"]:
            self.policy("E4", "package", f"für {book['id']} fehlt der Signalkatalog")

    def epoch_state(self, meta):
        """True belegt, False widerlegt, None offen."""
        ep = self.d["package"]["epoch"]
        ref = dt.date.fromisoformat(ep["reference_date"])
        start, end, seen = meta["valid_from"], meta["valid_to"], meta["captured_on"]
        if start and _bounds(start)[0] > ref or end and end != "open" and _bounds(end)[1] < ref:
            return False
        if start and end:
            return True
        if seen:
            first, last = _bounds(seen)
            if first >= dt.date.fromisoformat(ep["valid_from"]) and last <= dt.date.fromisoformat(ep["valid_to"]):
                return True
        return None

    # --- P: Herkunft
    def provenance(self):
        for mid, users in sorted(self.used_meta.items()):
            m = self.meta[mid]
            some = ", ".join(sorted(users)[:3])
            kinds = {self.source[s]["kind"] for s in m["source_ids"]}
            if m["evidence"] == "confirmed" and len(m["source_ids"]) < 2 and not kinds & STRONG_PROOF:
                self.error("P1", mid, "confirmed braucht zwei Quellen oder einen amtlichen Nachweis")
            state = self.epoch_state(m)
            if state is False:
                self.error("E2", mid, f"bestand am Stichtag nicht, benutzt von {some}")
            elif state is None:
                self.policy("E2", mid, f"Bestand am Stichtag nicht belegt, benutzt von {some}")
            if m["workflow"] != "accepted":
                self.policy("P3", mid, f"Bearbeitungsstand ist {m['workflow']}")
            elif not m.get("reviewed_by"):
                self.error("P3", mid, "accepted ohne Abnahme durch eine andere Rolle")
            for sid in m["source_ids"]:
                lic = self.license[self.source[sid]["license_id"]]
                if lic["redistribution"] != "allowed":
                    self.policy("P2", mid, f"Weitergabe für {sid} ist {lic['redistribution']}")
                if lic["spdx"] and not lic["attribution"]:
                    self.error("P2", lic["id"], "Quellenvermerk fehlt")
        layers = {"nodes": "track", "segments": "track", "stops": "track", "platforms": "track", "placements": "signals", "trips": "timetable", "buildings": "city"}
        for layer, file in layers.items():
            flags = set()
            for item in self.d[file][layer]:
                for sid in self.meta[item["meta"]]["source_ids"]:
                    flags.add(self.license[self.source[sid]["license_id"]]["share_alike"])
            if len(flags) > 1:
                self.policy("P4", layer, "mischt Quellen mit und ohne Share-Alike-Lizenz")

        def values(node, where):
            if isinstance(node, dict):
                if set(node) == {"value", "meta"}:
                    unknown = self.meta[node["meta"]]["evidence"] == "unknown"
                    if (node["value"] is None) != unknown:
                        self.error("P5", where, "null und evidence = unknown gehören zusammen")
                    return
                label = node["id"] if isinstance(node.get("id"), str) else where
                for key, child in node.items():
                    values(child, f"{label}.{key}")
            elif isinstance(node, list):
                for child in node:
                    values(child, where)

        for key in ("track", "signals", "vehicles"):
            values(self.d[key], key)

    # --- T: Gleis
    def ends(self):
        """Segmentenden je Knoten: (Segment, start|end, Azimut aus dem Knoten heraus)."""
        if hasattr(self, "_ends"):
            return self._ends
        out = defaultdict(list)
        for sid, s in self.seg.items():
            start = self.node[s["from_node"]]["position"]
            _, _, end_az, _ = geo.sample(start[:2], s["start_azimuth_deg"], s["alignment"], self.length[sid])
            out[s["from_node"]].append((sid, "start", s["start_azimuth_deg"]))
            out[s["to_node"]].append((sid, "end", (end_az + 180.0) % 360.0))
        self._ends = out
        return out

    def links(self):
        """Erlaubte Übergänge: (Segment, Ende) -> [(Segment, Ende)]."""
        if hasattr(self, "_links"):
            return self._links
        out = defaultdict(list)
        for nid, n in self.node.items():
            here = [(s, e) for s, e, _ in self.ends()[nid]]
            if n["kind"] == "joint" and len(here) == 2:
                out[here[0]].append(here[1])
                out[here[1]].append(here[0])
        for sw in self.d["track"]["switches"]:
            tip = (sw["tip"]["segment_id"], sw["tip"]["end"])
            for b in sw["branches"]:
                leg = (b["segment_id"], b["end"])
                out[tip].append(leg)
                out[leg].append(tip)
        self._links = out
        return out

    def track_geometry(self):
        track = self.d["track"]
        switch_nodes = defaultdict(list)
        for sw in track["switches"]:
            switch_nodes[sw["node_id"]].append(sw)
        for sid, s in self.seg.items():
            length = self.length[sid]
            a, b = self.node[s["from_node"]]["position"], self.node[s["to_node"]]["position"]
            x, y, _, _ = geo.sample(a[:2], s["start_azimuth_deg"], s["alignment"], length)
            gap = math.hypot(x - b[0], y - b[1])
            if gap > POSITION_TOL_M:
                self.error("T2", sid, f"Trassierung endet {gap:.2f} m neben dem Endknoten")
            dh = a[2] + geo.height_change(s["gradient"]) - b[2]
            if abs(dh) > HEIGHT_TOL_M:
                self.error("T2", sid, f"Neigung ergibt {dh:+.2f} m Höhenfehler am Endknoten")
            at = 0.0
            for part in s["gradient"]:
                if abs(part["from_m"] - at) > EPS or part["to_m"] <= part["from_m"]:
                    self.error("T4", sid, f"Neigung hat bei {at:.1f} m eine Lücke oder Überlappung")
                at = part["to_m"]
                if max(abs(part["start_permille"]), abs(part["end_permille"])) > GRADIENT_WARN_PERMILLE:
                    self.warn("T9", sid, "ungewöhnlich steil, bitte prüfen")
            if abs(at - length) > EPS:
                self.error("T4", sid, f"Neigung endet bei {at:.3f} m, Segment bei {length:.3f} m")
            for part in [*s.get("cant", []), *s["speed"], *s["overhead"]]:
                self.inside("T4", sid, sid, part["from_m"], part["to_m"])
            for travel in ("forward", "backward"):
                if s["direction"] not in (travel, "both"):
                    continue
                parts = sorted((p for p in s["speed"] if p["direction"] in (travel, "both")), key=lambda p: p["from_m"])
                at = 0.0
                for p in parts:
                    if abs(p["from_m"] - at) > EPS:
                        self.error("T4", sid, f"Geschwindigkeit {travel} hat bei {at:.1f} m eine Lücke oder Überlappung")
                    at = p["to_m"]
                if abs(at - length) > EPS:
                    self.error("T4", sid, f"Geschwindigkeit {travel} deckt das Segment nicht ab")
            for e in s["alignment"]:
                radii = [e[k] for k in ("radius_m", "radius_start_m", "radius_end_m") if e.get(k)]
                if radii and min(radii) < RADIUS_WARN_M:
                    self.warn("T9", sid, f"Radius {min(radii)} m ist ungewöhnlich eng")
                if e["kind"] == "clothoid" and e["radius_start_m"] == e["radius_end_m"]:
                    self.error("T4", sid, "Klothoide ohne Krümmungsänderung")
        for nid, n in self.node.items():
            ends = self.ends()[nid]
            want = {"joint": {2}, "end": {1}, "boundary": {1}, "switch": {3, 4}}[n["kind"]]
            if len(ends) not in want:
                self.error("T1", nid, f"{n['kind']} mit {len(ends)} Segmentenden")
                continue
            if n["kind"] == "joint":
                bend = 180.0 - geo.angle_between(ends[0][2], ends[1][2])
                if bend > JOINT_TOL_DEG:
                    self.error("T3", nid, f"Knick von {bend:.2f}° zwischen {ends[0][0]} und {ends[1][0]}")
            if (n["kind"] == "switch") != (len(switch_nodes[nid]) == 1):
                self.error("T1", nid, "Knotenart und Weichenliste passen nicht zusammen")
        for sw in track["switches"]:
            azimuth = {(s, e): az for s, e, az in self.ends()[sw["node_id"]]}
            legs = [(b["segment_id"], b["end"]) for b in sw["branches"]]
            tip = (sw["tip"]["segment_id"], sw["tip"]["end"])
            if set(azimuth) != {tip, *legs} or len(legs) + 1 != len(azimuth):
                self.error("T7", sw["id"], "Spitze und Zweige stimmen nicht mit den Segmenten am Knoten überein")
                continue
            if len({b["side"] for b in sw["branches"]}) != len(legs):
                self.error("T7", sw["id"], "zwei Zweige auf derselben Seite")
            for leg in legs:
                bend = 180.0 - geo.angle_between(azimuth[tip], azimuth[leg])
                if bend > SWITCH_TOL_DEG:
                    self.error("T3", sw["id"], f"Knick von {bend:.2f}° zur {leg[0]}")
            limit = self.book and self.book["unlocked_facing_kmh"]
            if limit and not sw["locked"]:
                for b in sw["branches"]:
                    if b["max_speed_kmh"] > limit:
                        self.error("T7", sw["id"], f"nicht verschlossene Weiche, gegen die Spitze höchstens {limit} km/h")
        if track["gauge_mm"]["value"] is None:
            self.error("T8", "track", "Spurweite fehlt")

    def inside(self, code, where, sid, a, b=None):
        end = b if b is not None else a
        if end > self.length[sid] + EPS or b is not None and b <= a:
            self.error(code, where, f"liegt außerhalb von {sid} ({self.length[sid]:.2f} m)")
            return False
        return True

    def track_operation(self):
        track = self.d["track"]
        member = defaultdict(list)
        for sec in track["single_track_sections"]:
            for sid in sec["segment_ids"]:
                member[sid].append(sec["id"])
            if sec["protection"] == "unknown":
                self.policy("T6", sec["id"], "Sicherung des eingleisigen Abschnitts nicht belegt")
            if sec["protection"] == "signals":
                control = {i for c in self.d["signals"]["controllers"] if c["kind"] == "single_track" and c["target_id"] == sec["id"] for i in c["signal_ids"]}
                for entry in sec["entries"]:
                    if entry["signal_id"] is None:
                        self.warn("T6", sec["id"], f"Einfahrt {entry['node_id']} ohne belegtes Signal, die Simulation sichert unsichtbar")
                    elif entry["signal_id"] not in control:
                        self.error("T6", sec["id"], f"{entry['signal_id']} hängt an keiner Steuerung dieses Abschnitts")
        for sid, s in self.seg.items():
            if s["status"] == "in_service" and s["direction"] == "both" and len(member[sid]) != 1:
                self.error("T5", sid, "Betrieb in beide Richtungen ohne eingleisigen Abschnitt, Gegenverkehr wäre ungesichert")
        for cx in track["crossings"]:
            for part in cx["tracks"]:
                self.inside("T4", cx["id"], part["segment_id"], part["from_m"], part["to_m"])
        for p in track["platforms"]:
            total = 0.0
            for part in p["spans"]:
                if self.inside("T8", p["id"], part["segment_id"], part["from_m"], part["to_m"]):
                    total += part["to_m"] - part["from_m"]
            usable = p["usable_length_m"]["value"]
            if usable is not None and usable > total + 0.5:
                self.error("T8", p["id"], f"nutzbare Länge {usable} m, eingetragen sind {total:.1f} m")
            point = p["stop_point"]
            if not any(part["segment_id"] == point["segment_id"] and part["from_m"] - EPS <= point["at_m"] <= part["to_m"] + EPS for part in p["spans"]):
                self.error("T8", p["id"], "Halteplatz liegt nicht am Bahnsteig")

        masts = {m["id"]: m for m in track.get("masts", [])}
        for m in masts.values():
            self.claim(m["id"], m["position_claim"], m["meta"])
            for part in m["tracks"]:
                self.inside("T10", m["id"], part["segment_id"], part["at_m"])
            if m["partner_id"] and (m["support"] != "cross_span" or masts[m["partner_id"]]["partner_id"] != m["id"]):
                self.error("T10", m["id"], "Querseil ohne Gegenstück am Partnermast")

    # --- S: Signale
    def claim(self, where, claim, meta_id):
        meta = self.meta[meta_id]
        if claim == "original":
            kinds = {self.source[s]["kind"] for s in meta["source_ids"]}
            if self.fictional:
                self.error("S3", where, "original in einem erfundenen Gelände")
            elif meta["evidence"] not in ("confirmed", "single_source") or not kinds & POSITION_PROOF:
                self.error("S2", where, "als original bezeichnet, aber ohne Standortnachweis")
        elif claim == "unconfirmed":
            self.policy("S3", where, "Standort nicht bestätigt")
        elif not self.fictional:
            self.error("S3", where, "erfundener Standort in einer echten Stadt")

    def signals(self):
        sig = self.d["signals"]
        signs = defaultdict(list)
        controller = {c["id"]: c for c in sig["controllers"]}
        for s in sig["placements"]:
            self.inside("S7", s["id"], s["segment_id"], s["at_m"])
            self.claim(s["id"], s["position_claim"], s["meta"])
            needs_value = False
            for head in s["heads"]:
                forms = {self.catalog[a]["form"] for a in head["aspects"] if a in self.catalog and a != DARK["code"]}
                if DARK["code"] in head["aspects"] and not (forms and forms <= {"light", "light_or_sound"}):
                    self.error("S1", s["id"], "dunkel gibt es nur neben Lichtsignalen")
                for aspect in head["aspects"]:
                    entry = self.catalog.get(aspect)
                    if entry is None:
                        self.error("S1", s["id"], f"Signalbegriff {aspect} steht nicht im Katalog {sig['rulebook_id']}")
                    elif entry["form"] in ("hand", "sound"):
                        self.error("S1", s["id"], f"{aspect} ist ein Hand- oder Tonsignal ohne festen Standort")
                    elif entry["value"] == "speed_kmh":
                        needs_value = True
                        if entry["effect"] == "speed" and s["value_kmh"]:
                            signs[(s["segment_id"], s["applies_to"])].append((s["at_m"], s["value_kmh"]))
                if head["initial"] not in head["aspects"]:
                    self.error("S1", s["id"], "Grundstellung fehlt in den Begriffen")
                # Ein Lichtsignal, dessen Aufgabe niemand kennt, darf stehen, bleibt aber dunkel.
                if len(head["aspects"]) > 1 and s["controller_id"] is None and head["initial"] != DARK["code"]:
                    self.error("S6", s["id"], "wechselnder Begriff ohne Steuerung")
            if needs_value != (s["value_kmh"] is not None):
                self.error("S4", s["id"], "value_kmh fehlt oder ist überflüssig")
            if s["controller_id"] and s["id"] not in controller[s["controller_id"]]["signal_ids"]:
                self.error("S6", s["id"], "Steuerung kennt dieses Signal nicht")
        for det in sig["detectors"]:
            self.inside("S7", det["id"], det["segment_id"], det["at_m"])
        guarded = {}
        for c in sig["controllers"]:
            prefix = CONTROLLER_TARGET.get(c["kind"])
            if "crossing_ids" in c and prefix != "cx-":
                self.error("S6", c["id"], f"weitere Übergänge gibt es bei {c['kind']} nicht")
            elif prefix == "cx-":
                for crossing in (c["target_id"], *c.get("crossing_ids", [])):
                    if guarded.setdefault(crossing, c["id"]) != c["id"] or crossing in c.get("crossing_ids", []) and crossing == c["target_id"]:
                        self.error("S6", c["id"], f"{crossing} ist schon gesteuert")
            if prefix and not (c["target_id"] or "").startswith(prefix):
                self.error("S6", c["id"], f"{c['kind']} braucht ein Ziel mit {prefix}")
            if c["program_claim"] == "documented" and not {self.source[s]["kind"] for s in self.meta[c["meta"]]["source_ids"]} & {"operator_document", "archive"}:
                self.error("S6", c["id"], "Programm als belegt bezeichnet, aber ohne Betreiber- oder Archivunterlage")
            self.displays(c)
            for phase in c["program"].get("phases", []):
                for key, aspect in phase["aspects"].items():
                    sid = key.split("/")[0]
                    if sid not in c["signal_ids"] or aspect not in {a for h in self.signal[sid]["heads"] for a in h["aspects"]}:
                        self.error("S6", c["id"], f"Phase setzt {aspect} an {key}, das geht dort nicht")
        for sid, s in self.seg.items():
            for p in s["speed"]:
                if p["basis"] != "posted":
                    continue
                for travel in ("forward", "backward") if p["direction"] == "both" else (p["direction"],):
                    begin = p["from_m"] if travel == "forward" else p["to_m"]
                    if any(abs(at - begin) <= SIGN_TOL_M and v == p["limit_kmh"] for at, v in signs[(sid, travel)]):
                        continue
                    if not self.continues(sid, travel, begin, p["limit_kmh"]):
                        self.error("S5", sid, f"{p['limit_kmh']} km/h gilt als beschildert, aber bei {begin:.0f} m steht kein passendes Geschwindigkeitssignal")

    def displays(self, c):
        """Können die Signale einer Steuerung zeigen, was sie anzeigen soll? Ohne Signale sichert die Simulation unsichtbar."""
        shows = {s: {self.catalog[a]["effect"] for h in self.signal[s]["heads"] for a in h["aspects"] if a in self.catalog} for s in c["signal_ids"]}
        if not shows:
            return
        if c["kind"] == "switch":
            # Ein Signal, das auch dunkel sein kann und wenigstens eine Lage anzeigt, lässt die andere dunkel.
            partial = any("dunkel" in h["aspects"] for s in c["signal_ids"] for h in self.signal[s]["heads"]) and any(
                e.startswith("switch_") for effects in shows.values() for e in effects)
            for sw in (w for w in self.d["track"]["switches"] if w["id"] == c["target_id"]):
                for side in (b["side"] for b in sw["branches"]):
                    wanted = {f"switch_{side}{end}" for end, locked in (("", False), ("_locked", True)) if sw["locked"] in (locked, None)}
                    if not partial and not any(wanted & effects for effects in shows.values()):
                        self.error("S8", c["id"], f"kein Signalbegriff passt zur Lage {side} und zum Verschluss von {sw['id']}")
        elif c["kind"] == "departure":
            if not any("depart" in effects for effects in shows.values()):
                self.error("S8", c["id"], "kein Signalbegriff gibt die Abfahrt frei")
        else:
            main = [("stop" in effects, bool(effects & PROCEED)) for effects in shows.values() if effects & (PROCEED | {"stop"})]
            if not main or (True, False) in main or (False, True) in main:
                self.error("S8", c["id"], "nicht jedes Signal kann Halt und Fahrt zeigen")

    def continues(self, sid, travel, begin, limit):
        """Gilt dieselbe beschilderte Geschwindigkeit schon unmittelbar davor?"""
        def limit_at(seg, way, at_begin):
            for p in self.seg[seg]["speed"]:
                edge = p["from_m"] if at_begin else p["to_m"]
                want = 0.0 if at_begin else self.length[seg]
                if p["basis"] == "posted" and p["direction"] in (way, "both") and abs(edge - want) <= EPS:
                    return p["limit_kmh"]
            return None

        for p in self.seg[sid]["speed"]:
            before = p["to_m"] if travel == "forward" else p["from_m"]
            if p["basis"] == "posted" and p["limit_kmh"] == limit and p["direction"] in (travel, "both") and abs(before - begin) <= EPS:
                return True
        at_start = travel == "forward" and begin <= EPS
        at_end = travel == "backward" and abs(begin - self.length[sid]) <= EPS
        if not (at_start or at_end):
            return False
        for seg, end in self.links()[(sid, "start" if at_start else "end")]:
            if limit_at(seg, "forward" if end == "end" else "backward", end == "start") == limit:
                return True
        return False

    # --- R: Straßen
    def roads(self):
        crossing = {c["id"]: c for c in self.d["track"]["crossings"]}
        extent = self.d["package"]["spatial"]["extent"]
        road_of = {r["id"]: r for r in self.d.get("roads", {}).get("roads", [])}
        for road in road_of.values():
            length = sum(math.dist(a, b) for a, b in zip(road["points"], road["points"][1:]))
            lane = road.get("lane_geometry")
            if lane and (road["kind"] != "car" or max(lane["forward_m"], lane["reverse_m"]) + 1.25 > lane["width_m"] / 2 + EPS):
                self.error("R5", road["id"], "Fahrspur liegt nicht vollständig innerhalb der modellierten Fahrbahnbreite")
            outside = [p for p in road["points"] if not (extent["min_e"] <= p[0] <= extent["max_e"] and extent["min_n"] <= p[1] <= extent["max_n"])]
            if length < 1.0 or outside:
                self.error("R1", road["id"], "Weg ist kürzer als 1 m oder verlässt die Paketgrenzen")
            for item in road["crossings"]:
                kind = crossing[item["crossing_id"]]["kind"]
                if kind not in (("road",) if road["kind"] == "car" else ("road", "pedestrian")):
                    self.error("R2", road["id"], f"{item['crossing_id']} ist eine Kreuzung der Art {kind}, die dieser Weg nicht queren kann")
                if not 0.0 <= item["from_m"] < item["to_m"] <= length + EPS:
                    self.error("R2", road["id"], f"Gleisbereich bei {item['crossing_id']} liegt außerhalb des Wegs")
            if road["claim"] == "fictional" and not self.fictional:
                self.error("R3", road["id"], "erfundener Weg in einer echten Stadt")
            if road["claim"] == "documented" and not {self.source[s]["kind"] for s in self.meta[road["meta"]]["source_ids"]} & POSITION_PROOF:
                self.error("R3", road["id"], "Weg als belegt bezeichnet, aber ohne Lagenachweis")
            for link in road.get("links", []):
                other = road_of[link["to_road_id"]]
                here, there = road["points"][0 if link["leaves_at"] == "start" else -1], other["points"][0 if link["enters_at"] == "start" else -1]
                if other["kind"] != road["kind"] or math.dist(here[:2], there[:2]) > 1.0:
                    self.error("R4", road["id"], f"Anschluss an {other['id']} passt nicht zusammen")
                if link["leaves_at"] == "start" and not road["both_ways"] or link["enters_at"] == "end" and not other["both_ways"]:
                    self.error("R4", road["id"], f"Anschluss an {other['id']} führt gegen eine Einbahnstraße")

    # --- F: Fahrplan
    def timetable(self):
        tt = self.d["timetable"]
        pattern, path = {p["id"]: p for p in tt["patterns"]}, {}
        for pt in tt["patterns"]:
            at, legs = 0.0, []
            for i, leg in enumerate(pt["route"]):
                sid, way = leg["segment_id"], leg["travel"]
                if self.seg[sid]["direction"] not in (way, "both"):
                    self.error("F2", pt["id"], f"{sid} ist in Richtung {way} nicht zugelassen")
                if self.seg[sid]["status"] != "in_service":
                    self.error("F2", pt["id"], f"{sid} ist am Stichtag nicht in Betrieb")
                if i:
                    last = pt["route"][i - 1]
                    leave = (last["segment_id"], "end" if last["travel"] == "forward" else "start")
                    enter = (sid, "start" if way == "forward" else "end")
                    if enter not in self.links()[leave]:
                        self.error("F2", pt["id"], f"von {last['segment_id']} nach {sid} gibt es keine Verbindung")
                legs.append((sid, way, at))
                at += self.length[sid]
            marks, reach = [], -1.0
            for pid in pt["platform_ids"]:
                p = self.platform[pid]
                point = p["stop_point"]
                options = [start + (point["at_m"] if way == "forward" else self.length[sid] - point["at_m"]) for sid, way, start in legs
                           if sid == point["segment_id"] and p["travel"] in (way, "both")]
                options = [o for o in options if o > reach]
                if not options:
                    self.error("F3", pt["id"], f"{pid} liegt nicht in dieser Reihenfolge oder Richtung am Fahrweg")
                    break
                reach = options[0]
                marks.append(reach)
            limits = [p["limit_kmh"] for sid, way, _ in legs for p in self.seg[sid]["speed"] if p["direction"] in (way, "both")]
            path[pt["id"]] = (marks, max(limits))
        trips = {}
        for tr in tt["trips"]:
            marks, limit = path[tr["pattern_id"]]
            calls = tr["calls"]
            if len(calls) != len(pattern[tr["pattern_id"]]["platform_ids"]):
                self.error("F4", tr["id"], "Anzahl der Zeiten passt nicht zu den Haltestellen")
                continue
            flat = [t for call in calls for t in call]
            if flat != sorted(flat):
                self.error("F4", tr["id"], "Zeiten laufen rückwärts")
                continue
            for i in range(1, len(marks)):
                run = calls[i][0] - calls[i - 1][1]
                need = (marks[i] - marks[i - 1]) / (limit / 3.6)
                if run < need:
                    self.error("F5", tr["id"], f"Halt {i + 1}: {run} s Fahrzeit, mindestens {need:.0f} s nötig")
            trips[tr["id"]] = tr
        gauge = self.d["track"]["gauge_mm"]["value"]
        for co in tt["courses"]:
            last = None
            for tid in co["trip_ids"]:
                tr = trips.get(tid)
                if tr is None:
                    continue
                if tr["service_id"] != co["service_id"]:
                    self.error("F6", co["id"], f"{tid} fährt an anderen Betriebstagen")
                if last:
                    here = self.platform[pattern[last["pattern_id"]]["platform_ids"][-1]]["stop_id"]
                    there = self.platform[pattern[tr["pattern_id"]]["platform_ids"][0]]["stop_id"]
                    if tr["calls"][0][1] < last["calls"][-1][0]:
                        self.error("F6", co["id"], f"{tid} beginnt vor dem Ende von {last['id']}")
                    if here != there:
                        self.error("F6", co["id"], f"{tid} beginnt nicht dort, wo {last['id']} endet")
                last = tr
            if co["claim"] == "documented" and not {self.source[s]["kind"] for s in self.meta[co["meta"]]["source_ids"]} & {"operator_document", "archive", "timetable"}:
                self.error("F7", co["id"], "Kurs als belegt bezeichnet, aber ohne passende Unterlage")
            for vid in co["vehicle_ids"]:
                veh = self.d["vehicles"][vid]
                if veh["gauge_mm"]["value"] != gauge:
                    self.error("F8", co["id"], f"{vid} hat eine andere Spurweite als das Netz")
                if "work" in veh:
                    self.error("F8", co["id"], f"{vid} ist ein Arbeitswagen und fährt keinen Fahrgastkurs")
                if veh.get("operation", {}).get("assignment") == "special":
                    self.error("F8", co["id"], f"{vid} ist ein Sonderwagen und fährt nur auf Wunsch")

    # --- V: Fahrzeuge
    def vehicles(self):
        faults = {f["id"] for f in catalog("faults.json")["faults"]}
        for vid, v in self.d["vehicles"].items():
            for key, share in (("bodies", "mass_share"), ("bogies", "load_share")):
                total = sum(x[share] for x in v[key])
                if abs(total - 1.0) > EPS:
                    self.error("V1", vid, f"{share} ergibt {total:.3f} statt 1")
            order = [b["id"] for b in v["bodies"]]
            chain = [(j["front_body_id"], j["rear_body_id"]) for j in v["joints"]]
            if chain != list(zip(order, order[1:])):
                self.error("V2", vid, "Gelenke verbinden die Wagenkästen nicht lückenlos von vorn nach hinten")
            carried = {b["body_id"] for b in v["bogies"]} | {j["rear_body_id"] for j in v["joints"] if j["kind"] == "jacobs"}
            for i, body in enumerate(order):
                hung = 0 < i < len(order) - 1 and all(j["kind"] == "suspended" for j in v["joints"] if body in (j["front_body_id"], j["rear_body_id"]))
                if body not in carried and not hung:
                    self.error("V2", vid, f"Wagenkasten {body} liegt auf keinem Drehgestell")
            if {b["body_id"] for b in v["bogies"]} - set(order):
                self.error("V2", vid, "Drehgestell an unbekanntem Wagenkasten")
            top = v["max_speed_kmh"]["value"]
            curves = [("Zugkraft", v["traction"]["effort"]["points"])] + [(b["id"], b["effort"]["points"]) for b in v["brakes"]]
            for name, points in curves:
                speeds = [p[0] for p in points]
                if speeds != sorted(set(speeds)) or speeds[0] != 0 or top and speeds[-1] < top:
                    self.error("V3", vid, f"Kennlinie {name} muss bei 0 beginnen, steigen und bis zur Höchstgeschwindigkeit reichen")
            if not any("emergency" in b["used_in"] for b in v["brakes"]) or not any("parking" in b["used_in"] for b in v["brakes"]):
                self.error("V3", vid, "Gefahr- oder Feststellbremse fehlt")
            needed = {k: v[k] for k in ("length_m", "mass_empty_kg", "mass_max_kg", "rotating_mass_factor", "max_speed_kmh")} | v["resistance"]
            for key, item in needed.items():
                if item["value"] is None:
                    self.error("V4", vid, f"{key} ist unbekannt, so ist das Fahrzeug nicht fahrbereit")
            if "work" in v:
                if v["gauge_mm"]["value"] != self.d["track"]["gauge_mm"]["value"]:
                    self.error("V7", vid, "Arbeitswagen hat eine andere Spurweite als das Netz")
                if v["work"]["home"] != self.d["package"]["city"]["name"]:
                    self.policy("V7", vid, f"Gast aus {v['work']['home']}, gehört nicht zu dieser Stadt, die App zeigt das an")
                for tool in v["work"].get("attachments", []):
                    for task in set(tool["tasks"]) - set(v["work"]["tasks"]):
                        self.error("V9", vid, f"Anbaugerät {tool['id']} gehört zur Aufgabe {task}, die der Wagen nicht hat")
            for name in v.get("operation", {}).get("failures", []):
                if name not in faults:
                    self.error("V8", vid, f"Störung {name} steht nicht im Katalog")
            plates = v.get("visual", {}).get("part_nodes", {}).get("fleet_numbers")
            if plates and (len(plates) != v.get("coupling", {}).get("count", 1) or any(not re.fullmatch(r".+_[0-9]+", path) for row in plates for path in row)):
                self.error("V11", vid, "Wagennummern passen nicht zu den Wagen des Zugs oder ein Knoten endet nicht auf seine Nummer")
            known = v.get("operation", {}).get("fleet_numbers", {}).get("value", [])
            for entry in v.get("operation", {}).get("fleet_names", []):
                if entry["number"] not in known:
                    self.error("V11", vid, f"Wagen {entry['number']} trägt einen Namen, steht aber nicht unter den Wagennummern")
            if "coupling" in v:
                unit, count = self.d["vehicles"].get(v["coupling"]["unit"]), v["coupling"]["count"]
                couplers = sum(j["kind"] == "coupler" for j in v["joints"])
                if unit is None:
                    pass        # meldet schon X4
                elif unit.get("coupling") != {"unit": v["coupling"]["unit"], "count": 1}:
                    self.error("V10", vid, f"Der einzelne Wagen {v['coupling']['unit']} lässt sich nicht kuppeln")
                elif couplers != count - 1 or any(len(v[key]) != count * len(unit[key]) for key in ("bodies", "bogies", "doors")):
                    self.error("V10", vid, f"passt nicht zu {count} gekuppelten Wagen {unit['id']}")
            rec = v["reconstruction"]
            if rec["level"] <= 4 and not self.meta[rec["meta"]]["source_ids"]:
                self.error("V5", vid, f"Rekonstruktionsstufe {rec['level']} ohne Quelle")
            if self.license[rec["license_id"]]["redistribution"] != "allowed":
                self.policy("V5", vid, "Weitergabe des Modells nicht erlaubt oder ungeklärt")
            if rec["level"] == 5 and not self.fictional:
                self.warn("V5", vid, "Platzhalter, die App zeigt das an")
            mass = v["mass_empty_kg"]["value"]
            if mass:
                load = mass * 9.81 * sum(b["load_share"] for b in v["bogies"] if b["powered"])
                peak = max(p[1] for p in v["traction"]["effort"]["points"]) * 1000
                if load and peak / load > ADHESION_WARN:
                    self.warn("V6", vid, f"Zugkraft braucht einen Kraftschluss von {peak / load:.2f}")
            for ref in v["cabs"]:
                if self.d["cabs"][ref["cab_id"]]["vehicle_id"] != vid:
                    self.error("V2", vid, f"{ref['cab_id']} gehört zu einem anderen Fahrzeug")

    # --- C: Fahrerstände
    def cabs(self):
        functions = {f["id"]: f for f in catalog("cab-functions.json")["functions"]}
        for cid, cab in self.d["cabs"].items():
            used = [c["function"] for c in cab["controls"]]
            for name in used:
                if name not in functions:
                    self.error("C1", cid, f"Funktion {name} steht nicht im Katalog")
            if len(set(used)) != len(used):
                self.error("C1", cid, "eine Funktion ist doppelt belegt")
            if not ("drive-brake" in used or {"drive", "brake"} <= set(used)) or "bell" not in used:
                self.error("C1", cid, "Fahren, Bremsen oder Glocke fehlt")
            keys, places = defaultdict(list), defaultdict(list)
            for c in cab["controls"]:
                xs = [m[0] for m in c["mapping"]]
                low, high = functions.get(c["function"], {"range": [-1, 1]})["range"]
                if xs != sorted(set(xs)) or not all(low <= m[1] <= high for m in c["mapping"]):
                    self.error("C2", cid, f"{c['id']}: Kennlinie muss steigen und im Bereich {low} bis {high} liegen")
                if any(not xs[0] <= p["value"] <= xs[-1] for p in c["positions"]):
                    self.error("C2", cid, f"{c['id']}: Raststufe außerhalb der Kennlinie")
                for key in c["keys"].values():
                    keys[key].append(c["id"])
                places[(c["touch"]["zone"], c["touch"]["order"])].append(c["id"])
            for what, table in (("Taste", keys), ("Platz", places)):
                for key, ids in table.items():
                    if len(ids) > 1:
                        self.error("C3", cid, f"{what} {key} doppelt belegt: {', '.join(ids)}")

    # --- G: Stadt
    def city(self):
        city, spatial = self.d["city"], self.d["package"]["spatial"]
        size = city["grid"]["chunk_size_m"]
        origin = spatial["origin"]
        if city["grid"]["crs"] != spatial["crs_horizontal"]:
            self.error("G1", "city", "Kachelraster und Paket haben verschiedene Bezugssysteme")
        ext = spatial["extent"]
        for nid, n in self.node.items():
            if not all(ext[f"min_{axis}"] <= value <= ext[f"max_{axis}"] for axis, value in zip("enh", n["position"])):
                self.error("G1", nid, "liegt außerhalb der Paketgrenzen, Höhen gelten relativ zum Ursprung")
        for b in city["buildings"]:
            area = cx = cy = 0.0
            ring = b["footprint"]
            for (x0, y0), (x1, y1) in zip(ring, ring[1:] + ring[:1]):
                cross = x0 * y1 - x1 * y0
                area += cross / 2
                cx += (x0 + x1) * cross / 6
                cy += (y0 + y1) * cross / 6
            if area <= 0:
                self.error("G2", b["id"], "Grundriss ist leer oder läuft im Uhrzeigersinn")
                continue
            want = f"ch-{int((origin['easting_m'] + cx / area) // size)}-{int((origin['northing_m'] + cy / area) // size)}"
            if want != b["chunk_id"]:
                self.error("G2", b["id"], f"gehört in Kachel {want}")
        budget = read_json(CONTRACTS / "budgets.android.json")
        proto = {p["id"]: p for p in city["prototypes"]}
        load = {}
        for c in city["chunks"]:
            for item in c["instances"]:
                self.claim(f"{c['id']}/{item['prototype_id']}", item["position_claim"], item["meta"])
            for lod in (0, 1, 2):
                assets = [a for a in c["assets"] if a["lod"] == lod and a["kind"] != "occluder"]
                cost = [sum(a[k] for a in assets) for k in ("triangles", "surfaces", "texture_bytes")]
                if lod == 0:
                    cost[0] += sum(i["count"] * proto[i["prototype_id"]]["triangles"] for i in c["instances"])
                    cost[1] += len(c["instances"])
                load[(c["id"], lod)] = cost
                if not assets:
                    self.warn("G3", c["id"], f"keine Assets für Detailstufe {lod}")
                self.compare("G3", f"{c['id']} Stufe {lod}", cost, budget["per_chunk"][str(lod)])
        far = {c["id"]: [c["asset"][k] for k in ("triangles", "surfaces", "texture_bytes")] for c in city["clusters"]}
        for cid, cost in far.items():
            self.compare("G3", cid, cost, budget["per_cluster"])
        seen = defaultdict(list)
        for vis in city["visibility"]:
            seen[vis["segment_id"]].append((vis["from_m"], vis["to_m"]))
            parts = [load[(c, lod)] for c, lod in vis["chunks"]] + [far[c] for c in vis["clusters"]]
            total = [sum(col) for col in zip(*parts)] if parts else [0, 0, 0]
            total[2] += budget["resident"]["shared_texture_bytes"]
            self.compare("G4", f"{vis['segment_id']} ab {vis['from_m']:.0f} m", total, budget["resident"])
        for sid, s in self.seg.items():
            if s["status"] == "in_service":
                at = 0.0
                for a, b in sorted(seen[sid]):
                    if abs(a - at) > EPS:
                        break
                    at = b
                if abs(at - self.length[sid]) > EPS:
                    self.error("G5", sid, f"Sichtbarkeit fehlt ab {at:.0f} m")

    # --- H: Halle des Betriebshofs
    def depot(self):
        hall = self.d.get("depot")
        if not hall:
            return
        width, length, tracks = hall["width_m"]["value"], hall["length_m"]["value"], hall["tracks"]
        line = hall["roof"]["profile"]
        if line[0][0] != 0.0 or line[-1][0] != width or any(a[0] >= b[0] for a, b in zip(line, line[1:])):
            self.error("H1", "depot", "Die Dachlinie muss von der linken bis zur rechten Wand laufen")
        if not hall["wire_m"]["value"] <= hall["clear_m"]["value"] < min(h for _, h in line):
            self.error("H1", "depot", "Fahrdraht, Unterkante der Binder und Dach liegen nicht übereinander")
        frames = hall["frames"]["z_m"]
        if any(a >= b for a, b in zip(frames, frames[1:])) or frames[0] < 0.0 or frames[-1] > length:
            self.error("H1", "depot", "Die Binder müssen aufsteigend in der Halle liegen")
        at = lambda line, z: next((a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) for a, b in zip(line, line[1:]) if a[1] <= z <= b[1] and b[1] > a[1]), None)
        across = [at(t["line"], length / 2.0 if t["line"][-1][1] > length / 2.0 else t["line"][-1][1]) for t in tracks]
        if None in across or any(a >= b for a, b in zip(across, across[1:])) or across[0] < 0.0 or across[-1] > width:
            self.error("H2", "depot", "Die Gleise müssen von links nach rechts in der Halle liegen")
        stand = hall["stand"]
        if stand["track"] >= len(tracks):
            self.error("H3", "depot", f"Gleis {stand['track']} für den eigenen Wagen gibt es nicht")
            return
        # Der Wagen steht gerade, also muss es auch das Gleis unter ihm sein.
        own = tracks[stand["track"]]["line"]
        need = max((v["length_m"]["value"] for v in self.d["vehicles"].values() if "work" not in v), default=0.0)
        along = [at(own, stand["nose_m"] + need * share / 8.0) for share in range(9)]
        if None in along or max(along) - min(along) > 0.1:
            self.error("H3", "depot", f"Ab {stand['nose_m']} m fehlen {need:.1f} m gerades Gleis für den längsten Wagen")

    def compare(self, code, where, cost, limit):
        for name, value in zip(("triangles", "surfaces", "texture_bytes"), cost):
            if value > limit[name]:
                self.policy(code, where, f"{name} {value:,} über dem Budget {limit[name]:,}".replace(",", "."))


def check(data, channel=None):
    return Checker(data, channel).run()
