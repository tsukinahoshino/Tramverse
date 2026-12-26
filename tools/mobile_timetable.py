"""Build a self-contained offline departure board. No server or external assets."""
import json


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).replace("<", r"\u003c")


def build_index(data):
    meta = data["metadata"]
    cities = {"brandenburg-havel-current": "Brandenburg an der Havel",
              "potsdam-current": "Potsdam", "erfurt-current": "Erfurt",
              "frankfurt-oder-current": "Frankfurt (Oder)", "cottbus-current": "Cottbus"}
    days = {}
    for idx, (sid, service) in enumerate(data["services"].items()):
        dates = sorted({d for group in service["groups"].values() for d in group})
        days[sid] = (idx, dates)
    destinations = {}
    stations = {}
    for trip in data["trips"]:
        service, dates = days[trip["service_id"]]
        if not dates:
            continue
        route = trip["route_id"]
        line = data["routes"][route]["number"] or route
        end = trip["stop_ids"][-1]
        default = trip["destination"] or data["stops"][end]["name"] or end
        for i, stop_id in enumerate(trip["stop_ids"][:-1]):
            pickup = trip["pickup_types"][i] if "pickup_types" in trip else "0"
            if pickup == "1":
                continue
            head = (trip["stop_headsigns"][i] if "stop_headsigns" in trip else "") or default
            stop = data["stops"][stop_id]
            key = (line, head, stop["platform_code"], pickup)
            dest = destinations.setdefault(key, len(destinations))
            name = stop["name"] or stop_id
            stations.setdefault(name, []).append(
                [trip["calls"][i][1], service, dest, int(i in trip["approximate_indices"])])
    names = sorted(stations, key=str.casefold)
    index = dict(city=cities.get(meta["package_id"], meta["package_id"]), meta=meta,
                 dates=[dates for _, dates in days.values()], destinations=list(destinations),
                 names=names, omitted=len(data["incomplete_trips"]))
    return index, [compact(stations[name]) for name in names]


def godot_board(data):
    index, rows = build_index(data)
    return dict(index, departures=rows)


def render(data):
    index, rows = build_index(data)
    blocks = [f'<script type="application/json" id="s{i}">{row}</script>'
              for i, row in enumerate(rows)]
    with open(__file__[:-3]+".html", encoding="utf-8") as template:
        return template.read().replace("<!--BLOCKS-->", "".join(blocks)).replace("/*INDEX*/", compact(index))
