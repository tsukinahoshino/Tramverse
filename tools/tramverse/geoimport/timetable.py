"""Fahrpläne aus Tabellen des Betreibers übernehmen.

Je Datei eine Richtung: Zeilen mit # sind Anmerkungen, dann die Haltestellennamen, dann je Fahrt eine Zeile mit
Abfahrtszeiten HH:MM, getrennt durch Semikolon. Zeiten vor 3 Uhr zählen zum Vortag. Der Fahrweg folgt aus den Namen.
Umläufe stehen nicht in solchen Tabellen. Sie werden aus Ankunft und nächster Abfahrt an der Wendestelle abgeleitet.
"""
import re

from . import operation
from .common import GeoImportError, expand, slug

NIGHT_END_S = 3 * 3600
TURN_REACH_M = 2000.0            # so lang darf der Weg durch eine Wendeanlage höchstens sein


def read(path):
    """(Haltestellennamen, Fahrten als Sekunden je Halt) aus einer Datei."""
    lines = [line.strip() for line in path.read_text(encoding="utf-8").splitlines()]
    lines = [line for line in lines if line and not line.startswith("#")]
    if len(lines) < 2:
        raise GeoImportError(f"{path.name}: Kopfzeile oder Fahrten fehlen")
    names = [name.strip() for name in lines[0].split(";")]
    rows = []
    for number, line in enumerate(lines[1:], 2):
        times = []
        for cell in line.split(";"):
            found = re.fullmatch(r"([0-2]?\d):([0-5]\d)", cell.strip())
            if not found:
                raise GeoImportError(f"{path.name}, Zeile {number}: {cell!r} ist keine Uhrzeit")
            seconds = int(found.group(1)) * 3600 + int(found.group(2)) * 60
            night = seconds < NIGHT_END_S or times and times[0] >= 86400       # wer nachts losfährt, kommt auch nachts an
            times.append(seconds + 86400 if night else seconds)
        if len(times) != len(names):
            raise GeoImportError(f"{path.name}, Zeile {number}: {len(times)} Zeiten für {len(names)} Haltestellen")
        if any(b < a for a, b in zip(times, times[1:])):
            raise GeoImportError(f"{path.name}, Zeile {number}: Zeiten laufen rückwärts")
        rows.append(spread(times))
    return names, rows


def spread(times):
    """Der Fahrplan kennt nur ganze Minuten. Halte mit derselben Minute verteilen sich gleichmäßig auf sie."""
    out, i = list(times), 0
    while i < len(times):
        end = i
        while end + 1 < len(times) and times[end + 1] == times[i]:
            end += 1
        for k in range(i, end + 1):
            out[k] = times[i] + 60 * (k - i) // (end - i + 1)
        i = end + 1
    return out


def by_distance(times, marks, fastest_mps):
    """Reicht die gleichmäßige Verteilung für einen Abschnitt nicht, zählt innerhalb der Minute die Entfernung.

    marks: Weg bis zu jedem Halt. Die Fahrplanminute bleibt immer erhalten."""
    out, i = list(times), 0
    while i < len(out):
        minute, end = out[i] // 60, i
        while end + 1 < len(out) and out[end + 1] // 60 == minute:
            end += 1
        after = min(end + 1, len(out) - 1)
        if after > i and any((marks[k + 1] - marks[k]) / fastest_mps > out[k + 1] - out[k] for k in range(i, after)):
            for k in range(i + 1, end + 1):
                out[k] = minute * 60 + min(59, round(60 * (marks[k] - marks[i]) / (marks[after] - marks[i])))
        i = end + 1
    return out


def courses(trips, turn_at, turnaround_s, longest_s, linked=lambda last, following: True):
    """Fahrten zu Umläufen verketten: an eine Ankunft an einer Wendestelle schließt die nächste freie Abfahrt dort an.

    trips: [{id, first, last, start, end}]. Jede Fahrt kommt genau einmal vor. Wendestellen sind nur Haltestellen im
    Ausschnitt, an denen der Wagen wirklich umkehrt: Wo er den Ausschnitt verlässt, ist sein weiterer Weg unbekannt.
    linked(Fahrt, nächste Fahrt) sagt, ob der Wagen vom Ankunfts- zum Abfahrtsbahnsteig vorwärts weiterfahren kann.
    """
    taken = set()
    out = []
    for trip in sorted(trips, key=lambda t: (t["start"], t["id"])):
        if trip["id"] in taken:
            continue
        chain = [trip]
        taken.add(trip["id"])
        while True:
            last = chain[-1]
            follow = [t for t in trips if t["id"] not in taken and last["last"] in turn_at and t["first"] == last["last"]
                      and last["end"] + turnaround_s <= t["start"] <= last["end"] + longest_s and linked(last, t)]
            if not follow:
                break
            best = min(follow, key=lambda t: (t["start"], t["id"]))
            chain.append(best)
            taken.add(best["id"])
        out.append([t["id"] for t in chain])
    return out


def build(config, data_dir, track, paths, prov, report):
    """Linien, Fahrwege, Fahrten und Umläufe aus der Konfiguration "timetable". None ohne befahrbaren Fahrweg."""
    spec = config["timetable"]
    service = spec["service"]
    out = {"services": [], "lines": [], "patterns": [], "trips": [], "courses": []}
    sources, trips = [], []
    for line in spec["lines"]:
        line_id = f"ln-{slug(line['number'])}"
        line_sources = []
        for direction in line["directions"]:
            paths_found = expand([direction["file"]], data_dir)
            if len(paths_found) != 1:
                raise GeoImportError(f"Fahrplandatei {direction['file']} nicht eindeutig")
            path = paths_found[0]
            source_id, _profile = prov.source(spec["source"], path)
            line_sources.append(source_id)
            names, rows = read(path)
            names = [spec.get("stop_names", {}).get(name, name) for name in names]
            route = operation.named_route(track, paths, names, report)
            if not route:
                report.warn(f"Linie {line['number']} Richtung {direction['destination']}: kein Fahrweg, Richtung fehlt")
                continue
            legs, platforms, length = route
            marks, fastest = paths.marks(legs, platforms, track)
            rows = [by_distance(times, marks, fastest) for times in rows]
            key = f"{slug(line['number'])}-{direction['id']}"
            meta = prov.meta(f"fahrplan-{key}", [source_id], "single_source", 3, direction["note"], captured_on=spec["source"]["retrieved_on"])
            # Der Fahrplan kann früher gelten als sein erster Betriebstag, zum Beispiel wenn erst nach den Ferien so gefahren wird.
            span = spec.get("published", service)
            prov.metas[meta].update(valid_from=span["valid_from"], valid_to=span["valid_to"])
            out["patterns"].append({"id": f"pt-{key}", "line_id": line_id, "destination": direction["destination"],
                                    "platform_ids": platforms, "route": legs, "meta": meta})
            report.stats[f"Linie {line['number']} nach {direction['destination']} m"] = round(length)
            for times in rows:
                clock = f"{times[0] % 86400 // 3600:02d}{times[0] % 3600 // 60:02d}"
                trip_id = f"tr-{key}-{clock}"
                out["trips"].append({"id": trip_id, "pattern_id": f"pt-{key}", "service_id": f"sv-{service['id']}",
                                     "calls": [[t, t] for t in times], "meta": meta})
                trips.append({"id": trip_id, "first": names[0], "last": names[-1], "start": times[0], "end": times[-1], "line": line["number"],
                              "from": platforms[0], "to": platforms[-1]})
        if line_sources:
            sources += line_sources
            meta = prov.meta(f"linie-{slug(line['number'])}", line_sources, "single_source", 3, f"Linie {line['number']} laut Fahrplantabelle.",
                             captured_on=spec["source"]["retrieved_on"])
            out["lines"].append({"id": line_id, "number": line["number"], "meta": meta})
    if not out["trips"]:
        return None
    meta = prov.meta("betriebstage", sources, "single_source", 3, service["note"], captured_on=spec["source"]["retrieved_on"])
    out["services"].append({"id": f"sv-{service['id']}", "label": service["label"], "weekdays": service["weekdays"],
                            "valid_from": service["valid_from"], "valid_to": service["valid_to"], "added": service.get("added", []),
                            "removed": service.get("removed", []), "meta": meta})
    chain = spec["courses"]
    meta = prov.meta("umlaeufe", sources, "assumed", 5, chain["note"])
    spots, reach = {p["id"]: p for p in track["platforms"]}, {}

    def linked(last, following):
        ends = last["to"], following["from"]
        if ends not in reach:
            reach[ends] = ends[0] == ends[1] or paths.linked(spots[ends[0]], spots[ends[1]], TURN_REACH_M)
        return reach[ends]

    for line in spec["lines"]:
        of_line = [t for t in trips if t["line"] == line["number"]]
        for number, trip_ids in enumerate(courses(of_line, chain["turn_at"], chain["turnaround_min_s"], chain["turnaround_max_s"], linked), 1):
            out["courses"].append({"id": f"co-{slug(line['number'])}-{number:02d}", "number": f"{line['number']}/{number:02d}",
                                   "service_id": f"sv-{service['id']}", "trip_ids": trip_ids, "vehicle_ids": [chain["vehicle"]],
                                   "claim": "assumed", "meta": meta})
    return out
