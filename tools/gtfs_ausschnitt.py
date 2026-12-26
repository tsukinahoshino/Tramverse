"""Fahrplan des Ausschnitts einer Stadt aus dem GTFS-Datensatz des VBB. Schreibt je Linie, Richtung und Haltefolge eine CSV.

    python tools/gtfs_ausschnitt.py <potsdam|brandenburg-havel> <vbb.zip> <JJJJ-MM-TT>

Der Tag gibt den Fahrplan vor. Danach trägt das Werkzeug "service" und "lines" in configs/import/<stadt>-current.json ein: alle Tage mit
genau demselben Fahrplan im Ausschnitt. Eine Fahrt behält nur die zusammenhängenden Halte im Ausschnitt. Der Datensatz selbst
(77 MB) liegt nicht im Repository. Quelle: https://www.vbb.de/vbb-services/api-open-data/datensaetze/, CC BY 4.0.
"""
import argparse
import collections
import datetime as dt
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
from gtfs_to_tramverse import Feed, agencies, calendar, seconds  # noqa: E402

# Je Stadt der Name im Datensatz und die Halte im Ausschnitt mit Kurznamen für die Dateien.
CITIES = {
    "potsdam": ("potsdam", {"Hauptbahnhof/Friedrich-Engels-Str.": "engels", "S Potsdam Hauptbahnhof": "hbf", "Lange Brücke": "bruecke",
                            "Alter Markt/Landtag": "markt", "Platz der Einheit/West": "west", "Platz der Einheit/Bildungsforum": "forum",
                            "Platz der Einheit/Nord": "nord"}),
    "brandenburg-havel": ("brandenburg", {"Brandenburg an der Havel, Hauptbahnhof": "hbf", "Blumenstr.": "blumen", "Große Gartenstr.": "garten",
                                          "Bauhofstr.": "bauhof", "Jacobstr.": "jacob", "Steinstr.": "stein", "Neustädtischer Markt": "markt",
                                          "Sankt-Annen-Str.": "annen", "Geschwister-Scholl-Str.": "scholl", "Hauptstr.": "haupt"}),
}


def plain(name):
    return name.removeprefix("Potsdam, ").removeprefix("Brandenburg, ")


def read(path, city, stops):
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
    names = {r["stop_id"]: plain(r["stop_name"]) for r in feed.rows("stops", "stop_id stop_name") if r["stop_id"] in used}
    out = []
    for trip_id, rows in calls.items():
        rows = [(names[s], t) for _, s, t in sorted(rows)]
        inside = [i for i, (name, _) in enumerate(rows) if name in stops]
        if len(inside) < 2:
            continue
        if inside != list(range(inside[0], inside[-1] + 1)):
            raise SystemExit(f"Fahrt {trip_id} verlässt den Ausschnitt zwischendurch")
        part = [rows[i] for i in inside]
        line, service = trips[trip_id]
        out.append((line, rows[-1][0], service, tuple(n for n, _ in part), tuple(t for _, t in part)))
    return out, calendar(feed, {t[2] for t in out}, {})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("stadt", choices=CITIES)
    parser.add_argument("gtfs")
    parser.add_argument("tag", type=dt.date.fromisoformat)
    args = parser.parse_args()
    city, short = CITIES[args.stadt]
    folder = ROOT / "data" / args.stadt / "fahrplan"
    folder.mkdir(parents=True, exist_ok=True)
    trips, services = read(args.gtfs, city, short)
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
        file = folder / f"linie{line}-{short[names[0]]}-{short[names[-1]]}.csv"
        if file.exists():
            raise SystemExit(f"{file.name}: zwei Haltefolgen mit denselben Enden")
        goal = goals.most_common(1)[0][0]
        text = [f"# Linie {line}, Fahrplan vom {args.tag:%d.%m.%Y}, Ausschnitt aus dem GTFS-Datensatz des VBB, CC BY 4.0",
                f"# Ziele laut Datensatz: {', '.join(f'{g} ({n})' for g, n in goals.most_common())}", ";".join(names)]
        text += [";".join(map(clock, times)) for times in sorted(rows)]
        file.write_text("\n".join(text) + "\n", encoding="utf-8")
        ends = file.stem.split("-", 1)[1]
        lines[line].append({"id": ends, "file": f"fahrplan/{file.name}", "destination": goal.removeprefix("Brandenburg an der Havel, "),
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
    path = ROOT / "configs" / "import" / f"{args.stadt}-current.json"
    config = json.loads(path.read_text(encoding="utf-8"))
    table = config["timetable"]
    table["published"] = {"valid_from": min(per_day), "valid_to": max(per_day)}
    table["service"].update(weekdays=[n in weekdays for n in range(7)], valid_from=first.isoformat(), valid_to=last.isoformat(), removed=gaps)
    table["lines"] = [{"number": number, "directions": directions} for number, directions in sorted(lines.items())]
    path.write_text(json.dumps(config, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
