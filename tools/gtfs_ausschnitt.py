"""Fahrplan des Ausschnitts einer Stadt aus einem GTFS-Datensatz (VBB oder VMT). Schreibt je Linie, Richtung und Haltefolge eine CSV.

    python tools/gtfs_ausschnitt.py <stadt> <gtfs.zip> <JJJJ-MM-TT>

Der Tag gibt den Fahrplan vor. Danach trägt das Werkzeug "service" und "lines" in configs/import/<stadt>-current.json ein: alle Tage mit
genau demselben Fahrplan im Ausschnitt. Eine Fahrt behält nur die zusammenhängenden Halte im Ausschnitt. Welche Halte das sind, steht für
Potsdam hier, sonst ergibt es sich aus Lage und Namen der Halte in den OSM-Gleisen, auch die Zuordnung "stop_names". Die Datensätze liegen
nicht im Repository. Quellen: https://www.vbb.de/vbb-services/api-open-data/datensaetze/ und
https://www.vmt-thueringen.de/service/open-data/, beide CC BY 4.0.
"""
import argparse
import collections
import datetime as dt
import json
import math
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
from gtfs_to_tramverse import Feed, agencies, calendar, seconds  # noqa: E402
from tramverse.geoimport import osm  # noqa: E402
from tramverse.geoimport.common import expand, slug  # noqa: E402

# Je Stadt der Name im Datensatz und die Halte im Ausschnitt mit Kurznamen für die Dateien, None: aus den OSM-Gleisen.
REACH_M = 150.0       # so weit darf ein Halt im Datensatz von seinem OSM-Halt entfernt sein
CITIES = {
    "potsdam": ("potsdam", {"Hauptbahnhof/Friedrich-Engels-Str.": "engels", "S Potsdam Hauptbahnhof": "hbf", "Lange Brücke": "bruecke",
                            "Alter Markt/Landtag": "markt", "Platz der Einheit/West": "west", "Platz der Einheit/Bildungsforum": "forum",
                            "Platz der Einheit/Nord": "nord"}),
    "brandenburg-havel": ("brandenburg", None), "frankfurt-oder": ("frankfurt-oder", None), "cottbus": ("cottbus", None),
    "erfurt": ("erfurt", None),
}


PREFIX = re.compile(r"^(Potsdam|Brandenburg an der Havel|Brandenburg|Cottbus|Frankfurt \(Oder\)|Erfurt), ")


def plain(name):
    return PREFIX.sub("", name)


def key(name):
    """Name ohne Schreibweise: Strasse, Str. und Straße gelten als gleich, Leer- und Satzzeichen zählen nicht."""
    name = PREFIX.sub("", name).casefold().replace("straße", "str").replace("strasse", "str")
    return re.sub(r"[^a-z0-9äöüß]", "", name)


def osm_stops(config, folder):
    """[(Name, Länge, Breite)] der Halte im Ausschnitt."""
    west, south, east, north = config["bbox"]
    out = set()
    for entry in config["inputs"]:
        if entry["type"] == "osm":
            for path in expand(entry["files"], folder):
                for part in osm.read_osm(path):
                    out |= {(tags["name"], lon, lat) for lon, lat, tags in part.nodes.values()
                            if tags.get("railway") == "tram_stop" and tags.get("name") and west <= lon <= east and south <= lat <= north}
    return sorted(out)


def match(places, stops):
    """Halt im Datensatz -> OSM-Name: derselbe Name in der Nähe, sonst der nächste Halt."""
    out = {}
    for name, spots in sorted(places.items()):
        near = []
        for other, lon, lat in stops:
            away = min(math.hypot((lon - x) * 111320 * math.cos(math.radians(lat)), (lat - y) * 111320) for x, y in spots)
            if away <= REACH_M or key(other) == key(name) and away <= 3 * REACH_M:
                near.append((key(other) != key(name), away, other))
        if near:
            out[name] = min(near)[2]
    double = [v for v, n in collections.Counter(out.values()).items() if n > 1]
    if double:
        print("Achtung, mehrere Halte im Datensatz auf einen OSM-Halt:", {k: v for k, v in out.items() if v in double})
    return out


def read(path, city, stops, known=None):
    """Fahrten als (Linie, Ziel, Betriebstag, Haltefolge, Abfahrten) und der Kalender."""
    feed = Feed(path)
    operators, _single = agencies(feed, city, None)
    lines = {r["route_id"]: r["route_short_name"] for r in feed.rows("routes", "route_id route_type agency_id")
             if r["agency_id"] in operators and r["route_type"] in ("0", "900")}
    trips = {r["trip_id"]: (lines[r["route_id"]], r["service_id"]) for r in feed.rows("trips", "route_id trip_id service_id") if r["route_id"] in lines}
    calls = collections.defaultdict(list)
    for r in feed.rows("stop_times", "trip_id stop_id stop_sequence departure_time", selected=trips):
        calls[r["trip_id"]].append((int(r["stop_sequence"]), r["stop_id"], seconds(r["departure_time"])))
    used = {c[1] for rows in calls.values() for c in rows}
    names, places = {}, collections.defaultdict(set)
    for r in feed.rows("stops", "stop_id stop_name stop_lat stop_lon"):
        if r["stop_id"] in used:
            names[r["stop_id"]] = plain(r["stop_name"])
            places[plain(r["stop_name"])].add((float(r["stop_lon"]), float(r["stop_lat"])))
    if stops is None:
        stops = match(places, known)
    out = []
    for trip_id, rows in calls.items():
        rows = [(names[s], t) for _, s, t in sorted(rows)]
        inside = [i for i, (name, _) in enumerate(rows) if name in stops]
        if len(inside) < 2:
            continue
        runs = [[inside[0]]]                      # verlässt die Fahrt den Ausschnitt zwischendurch, zählt das längste Stück
        for i in inside[1:]:
            if i == runs[-1][-1] + 1:
                runs[-1].append(i)
            else:
                runs.append([i])
        part = [rows[i] for i in max(runs, key=len)]
        part = [part[0]] + [b for a, b in zip(part, part[1:]) if a[0] != b[0]]      # zwei Bahnsteige desselben Halts
        if len(part) < 2:
            continue
        line, service = trips[trip_id]
        out.append((line, rows[-1][0], service, tuple(n for n, _ in part), tuple(t for _, t in part)))
    return out, calendar(feed, {t[2] for t in out}, {}), stops


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("stadt", choices=CITIES)
    parser.add_argument("gtfs")
    parser.add_argument("tag", type=dt.date.fromisoformat)
    args = parser.parse_args()
    city, short = CITIES[args.stadt]
    folder = ROOT / "data" / args.stadt / "fahrplan"
    folder.mkdir(parents=True, exist_ok=True)
    path = ROOT / "configs" / "import" / f"{args.stadt}-current.json"
    config = json.loads(path.read_text(encoding="utf-8"))
    table = config["timetable"]
    trips, services, stops = read(args.gtfs, city, short, None if short else osm_stops(config, ROOT / "data" / args.stadt))
    if not short:
        table["stop_names"] = {name: other for name, other in sorted(stops.items()) if name != other}
        short = {name: slug(name).removesuffix("strasse").removesuffix("-str").strip("-")[:14].strip("-") for name in stops}
    publisher = "VMT" if table["source"]["preset"] == "vmt-gtfs" else "VBB"
    days = {sid: {d for group in s["groups"].values() for d in group} for sid, s in services.items()}
    per_day = collections.defaultdict(collections.Counter)
    for line, _goal, service, names, times in trips:
        for day in days[service]:
            per_day[day][line, names, times] += 1
    wanted = args.tag.isoformat()
    tables = collections.defaultdict(lambda: (set(), collections.Counter()))
    for line, goal, service, names, times in trips:
        if wanted in days[service]:
            rows, goals = tables[line, names]
            rows.add(times)
            goals[goal] += 1
    for old in folder.glob("linie*.csv"):
        old.unlink()
    lines = collections.defaultdict(list)
    clock = lambda t: f"{t // 3600 % 24:02d}:{t % 3600 // 60:02d}"
    for (line, names), (rows, goals) in sorted(tables.items()):
        ends = f"{short[names[0]]}-{short[names[-1]]}"
        file = next(f for f in (folder / f"linie{line}-{ends}{extra}.csv" for extra in ("", *(f"-{n}" for n in range(2, 99)))) if not f.exists())
        if file.stem in table.get("skip", {}):
            print(f"{file.name}: ausgelassen, {len(rows)} Fahrten. {table['skip'][file.stem]}")
            continue
        goal = goals.most_common(1)[0][0]
        text = [f"# Linie {line}, Fahrplan vom {args.tag:%d.%m.%Y}, Ausschnitt aus dem GTFS-Datensatz des {publisher}, CC BY 4.0",
                f"# Ziele laut Datensatz: {', '.join(f'{g} ({n})' for g, n in goals.most_common())}", ";".join(names)]
        text += [";".join(map(clock, times)) for times in sorted(rows)]
        file.write_text("\n".join(text) + "\n", encoding="utf-8")
        ends = file.stem.split("-", 1)[1]
        lines[line].append({"id": ends, "file": f"fahrplan/{file.name}", "destination": plain(goal),
                            "note": f"Ausschnitt der Fahrten von Linie {line}, Ziele laut Datensatz: {', '.join(f'{g} ({n})' for g, n in goals.most_common())}. "
                                    "Maschinell aus GTFS übernommen (tools/gtfs_ausschnitt.py)."})
        print(f"{file.name:32} {len(rows):4} Fahrten  Ziel {goal}  ({' > '.join(names)})")
    same = sorted(d for d in per_day if per_day[d] == per_day[wanted])
    weekdays = {dt.date.fromisoformat(d).weekday() for d in same}
    first, last = map(dt.date.fromisoformat, (same[0], same[-1]))
    every = [first + dt.timedelta(n) for n in range((last - first).days + 1)]
    gaps = [d.isoformat() for d in every if d.weekday() in weekdays and d.isoformat() not in same]
    print(f"Gleicher Fahrplan an {len(same)} Tagen, {first} bis {last}, Wochentage {sorted(weekdays)}\nentfällt an: {gaps}")
    print(f"Datensatz gilt {min(per_day)} bis {max(per_day)}")
    table["published"] = {"valid_from": min(per_day), "valid_to": max(per_day)}
    table["service"].update(weekdays=[n in weekdays for n in range(7)], valid_from=first.isoformat(), valid_to=last.isoformat(), removed=gaps)
    table["lines"] = [{"number": number, "directions": directions} for number, directions in sorted(lines.items(), key=lambda item: (len(item[0]), item[0]))]
    path.write_text(json.dumps(config, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
