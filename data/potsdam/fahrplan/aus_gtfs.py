"""Fahrplan des Potsdamer Ausschnitts aus dem GTFS-Datensatz des VBB. Schreibt je Linie, Richtung und Haltefolge eine CSV.

    python data/potsdam/fahrplan/aus_gtfs.py <vbb.zip> <JJJJ-MM-TT>

Der Tag gibt den Fahrplan vor. Am Ende stehen die übrigen Tage mit genau demselben Fahrplan im Ausschnitt, daraus folgt
"service" in der Konfiguration. Eine Fahrt behält nur die zusammenhängenden Halte im Ausschnitt. Der Datensatz selbst
(77 MB) liegt nicht im Repository. Quelle: https://www.vbb.de/vbb-services/api-open-data/datensaetze/, CC BY 4.0.
"""
import argparse
import collections
import datetime as dt
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "tools"))
from gtfs_to_tramverse import Feed, agencies, calendar, seconds  # noqa: E402

STOPS = {"Hauptbahnhof/Friedrich-Engels-Str.", "S Potsdam Hauptbahnhof", "Lange Brücke", "Alter Markt/Landtag", "Platz der Einheit/West",
         "Platz der Einheit/Bildungsforum", "Platz der Einheit/Nord"}
SHORT = {"Hauptbahnhof/Friedrich-Engels-Str.": "engels", "S Potsdam Hauptbahnhof": "hbf", "Alter Markt/Landtag": "markt", "Platz der Einheit/West": "west",
         "Platz der Einheit/Bildungsforum": "forum", "Platz der Einheit/Nord": "nord", "Lange Brücke": "bruecke"}


def plain(name):
    return name.removeprefix("Potsdam, ")


def read(path):
    """Fahrten als (Linie, Ziel, Betriebstag, Haltefolge, Abfahrten) und der Kalender."""
    feed = Feed(path)
    operators, _single = agencies(feed, "potsdam", None)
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
        inside = [i for i, (name, _) in enumerate(rows) if name in STOPS]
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
    parser.add_argument("gtfs")
    parser.add_argument("tag", type=dt.date.fromisoformat)
    args = parser.parse_args()
    trips, services = read(args.gtfs)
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
    for old in HERE.glob("linie*.csv"):
        old.unlink()
    clock = lambda t: f"{t // 3600 % 24:02d}:{t % 3600 // 60:02d}"
    for (line, names), (rows, goals) in sorted(tables.items()):
        file = HERE / f"linie{line}-{SHORT[names[0]]}-{SHORT[names[-1]]}.csv"
        if file.exists():
            raise SystemExit(f"{file.name}: zwei Haltefolgen mit denselben Enden")
        goal = goals.most_common(1)[0][0]
        text = [f"# Linie {line}, Fahrplan vom {args.tag:%d.%m.%Y}, Ausschnitt aus dem GTFS-Datensatz des VBB, CC BY 4.0",
                f"# Ziele laut Datensatz: {', '.join(f'{g} ({n})' for g, n in goals.most_common())}", ";".join(names)]
        text += [";".join(map(clock, times)) for times in sorted(rows)]
        file.write_text("\n".join(text) + "\n", encoding="utf-8")
        print(f"{file.name:32} {len(rows):4} Fahrten  Ziel {goal}  ({' > '.join(names)})")
    same = sorted(d for d in per_day if per_day[d] == per_day[wanted])
    weekdays = {dt.date.fromisoformat(d).weekday() for d in same}
    first, last = map(dt.date.fromisoformat, (same[0], same[-1]))
    every = [first + dt.timedelta(n) for n in range((last - first).days + 1)]
    gaps = [d.isoformat() for d in every if d.weekday() in weekdays and d.isoformat() not in same]
    print(f"Gleicher Fahrplan an {len(same)} Tagen, {first} bis {last}, Wochentage {sorted(weekdays)}\nentfällt an: {gaps}")
    print(f"Datensatz gilt {min(per_day)} bis {max(per_day)}")


if __name__ == "__main__":
    main()
