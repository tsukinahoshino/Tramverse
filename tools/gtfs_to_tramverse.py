"""Offline GTFS → Tramverse. See gtfs_to_tramverse.md for the graph interface."""
import argparse
import csv
import datetime as dt
import json
import math
import zipfile


CITIES = {
    "brandenburg": ("brandenburg-havel", "VBBr", "verkehrsbetriebe brandenburg"),
    "potsdam": ("potsdam", "ViP", "verkehrsbetrieb potsdam", "stadtwerke potsdam", "swp"),
    "frankfurt-oder": ("frankfurt-oder", "SVF", "stadtverkehrsgesellschaft mbh frankfurt",
                       "stadtverkehrsgesellschaft frankfurt"),
    "cottbus": ("cottbus", "CV", "cottbusverkehr gmbh"),
    "erfurt": ("erfurt", "EVAG", "erfurter verkehrsbetriebe"),
}
SOURCES = {
    "vbb": ("VBB Verkehrsverbund Berlin-Brandenburg GmbH", "https://unternehmen.vbb.de/gtfs"),
    "vmt": ("VMT GmbH", "https://www.vmt-thueringen.de/fileadmin/VMT_Redaktion/OPEN_DATA/VMT_GTFS.zip"),
}
DAYS = "monday tuesday wednesday thursday friday saturday sunday".split()
META = "mt-gtfs"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def seconds(value):
    if not value:
        return None
    h, m, s = value.split(":")
    check(h.isdecimal() and m.isdecimal() and s.isdecimal() and
          len(m) == len(s) == 2 and int(m) < 60 and int(s) < 60, f"Ungültige Zeit {value}")
    return int(h)*3600 + int(m)*60 + int(s)


def date(value):
    return dt.datetime.strptime(value, "%Y%m%d").date().isoformat()


def load(path):
    with open(path, encoding="utf-8-sig") as f:
        return json.load(f)


def save(outputs, force):
    # Validate all documents and destination conflicts before replacing any file.
    encoded = {path:data if isinstance(data,str) else json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
               for path,data in outputs.items()}
    for path in encoded:
        try:
            with open(path, "rb"):
                check(force, f"{path} existiert bereits")
        except FileNotFoundError:
            pass
    for path,text in encoded.items():
        with open(path, "w" if force else "x", encoding="utf-8") as f:
            f.write(text+"\n")


class Feed:
    def __init__(self, path):
        self.path = path
        self.zip = zipfile.ZipFile(path) if zipfile.is_zipfile(path) else None

    def rows(self, table, required, optional=False, selected=None):
        name = table + ".txt"
        if self.zip:
            files = [p for p in self.zip.namelist() if p.split("/")[-1] == name
                     and "__MACOSX" not in p]
            if not files and optional:
                return
            check(len(files) == 1, f"{name} fehlt oder mehrfach vorhanden")
            stream = self.zip.open(files[0])
        else:
            try:
                stream = open(self.path + "/" + name, "rb")
            except FileNotFoundError:
                if optional:
                    return
                raise
        with stream:
            reader = csv.reader((line.decode("utf-8-sig" if i==0 else "utf-8")
                                 for i,line in enumerate(stream)), strict=True)
            fields = next(reader, [])
            if fields:
                fields[0] = fields[0].lstrip("\ufeff")
            check(set(required.split()) <= set(fields) and len(set(fields)) == len(fields),
                  f"{name}: Spalten prüfen ({required})")
            index = fields.index("trip_id") if selected is not None else None
            for row in reader:
                if not row:
                    continue
                if len(row) != len(fields):
                    raise ValueError(f"{name}, Zeile {reader.line_num}: falsche Spaltenzahl")
                if selected is None or row[index] in selected:
                    yield dict(zip(fields, row))


def agencies(feed, city, custom):
    records = list(feed.rows("agency", "agency_name agency_timezone"))
    result = {}
    for a in records:
        key = a.get("agency_id", "")
        name = a["agency_name"].casefold()
        words = "".join(c if c.isalnum() else " " for c in name).split()
        if custom:
            match = custom.casefold() in (name, key.casefold())
        else:
            match = any(alias.casefold() in words if " " not in alias else alias in name
                        for alias in CITIES[city][1:])
        if match:
            check(a["agency_timezone"] == "Europe/Berlin", "Zeitzone nicht unterstützt")
            result[key] = a["agency_name"]
    check(result, f"Kein Betreiber für {city} gefunden")
    return result, len(records) == 1


def coordinates(row):
    lat, lon = row.get("stop_lat", row.get("lat")), row.get("stop_lon", row.get("lon"))
    if lat in (None, "") or lon in (None, ""):
        return None
    lat, lon = float(lat), float(lon)
    check(-90 <= lat <= 90 and -180 <= lon <= 180, "Ungültige WGS84-Koordinaten")
    return lat, lon


def haversine(a, b):
    x, y = map(math.radians, a)
    u, v = map(math.radians, b)
    h = math.sin((u-x)/2)**2 + math.cos(x)*math.cos(u)*math.sin((v-y)/2)**2
    return 12742000 * math.asin(math.sqrt(min(1, h)))


def match_stop(sid, stop, nodes, radius):
    pos = coordinates(stop)
    code = stop.get("platform_code") or None
    candidates = []
    for node in nodes:
        if not pos:
            break
        d = haversine(pos, node["_pos"])
        explicit = node.get("gtfs_stop_id")
        platform = node.get("platform_code")
        compatible = (not explicit or explicit == sid) and (
            not platform or not code or str(platform).casefold() == code.casefold())
        rank = 0 if explicit else 1 if platform and code else 2
        candidates.append((d, rank, compatible, node))
    candidates.sort(key=lambda c: c[0])
    near = [c for c in candidates if c[0] <= radius]
    valid = [c for c in near if c[2]]
    rank = min((v[1] for v in valid),default=None)
    if any(n.get("gtfs_stop_id")==sid for n in nodes):
        rank = 0
    best = [c for c in valid if c[1] == rank]
    chosen = best[0] if len(best) == 1 else None
    node = chosen[3] if chosen else {}
    distance = chosen[0] if chosen else candidates[0][0] if candidates else None
    status = ("matched" if chosen else "missing_stop" if not stop else
              "missing_coordinates" if not pos else "no_graph" if not nodes else
              "outside_radius" if not near else "ambiguous" if best else "conflict")
    issues = [] if chosen else [status]
    if len(near) > 1:
        issues.append("multiple_nearby")
    if distance is not None and distance > 35:
        issues.append("over_35m")
    return dict(stop_id=sid, name=stop.get("stop_name"), parent_station=stop.get("parent_station") or None,
                platform_code=code, coordinates=pos, track_node_id=node.get("track_node_id"),
                platform_id=node.get("platform_id"), status=status, warnings=issues,
                evidence="derived" if chosen else "unknown",
                distance_m=round(distance, 3) if distance is not None else None,
                candidates=[c[3]["track_node_id"] for c in near])


def calendar(feed, used, tags):
    data = {}
    for r in feed.rows("calendar", "service_id start_date end_date "+" ".join(DAYS), True):
        sid = r["service_id"]
        if sid in used:
            check(sid not in data and all(r[d] in ("0","1") for d in DAYS), f"calendar: {sid}")
            data[sid] = dict(valid_from=date(r["start_date"]), valid_to=date(r["end_date"]),
                             weekdays=[r[d] == "1" for d in DAYS], added=[], removed=[])
    for r in feed.rows("calendar_dates", "service_id date exception_type", True):
        sid = r["service_id"]
        if sid not in used:
            continue
        service = data.setdefault(sid, dict(weekdays=[False]*7, added=[], removed=[]))
        d = date(r["date"])
        check(r["exception_type"] in ("1","2") and d not in service["added"]+service["removed"],
              f"Kalenderausnahme {sid} {d}")
        service["added" if r["exception_type"] == "1" else "removed"].append(d)
    check(used <= data.keys(), f"Verkehrstage fehlen: {used-data.keys()}")
    for sid, s in data.items():
        s["added"].sort()
        s["removed"].sort()
        if "valid_from" not in s:
            check(s["added"], f"Keine Verkehrstage für {sid}")
            s.update(valid_from=min(s["added"]), valid_to=max(s["added"]))
        start, end = map(dt.date.fromisoformat, (s["valid_from"], s["valid_to"]))
        check(start <= end, "Kalenderzeitraum umgekehrt")
        active = set(s["added"])
        for i in range((end-start).days+1):
            d = start + dt.timedelta(days=i)
            if s["weekdays"][d.weekday()]:
                active.add(d.isoformat())
        active.difference_update(s["removed"])
        groups = {}
        for day in sorted(active):
            w = dt.date.fromisoformat(day).weekday()
            labels = tags.get(day, [])
            check(isinstance(labels, list) and set(labels) <= {"holiday","school","vacation"}
                  and not {"school","vacation"} <= set(labels), f"Tagesart {day}")
            group = "sunday_holiday" if w == 6 or "holiday" in labels else "saturday" if w == 5 else "weekday"
            for label in [group] + labels:
                groups.setdefault(label, []).append(day)
        s["groups"] = groups
    return data

def build_courses(trips, stops, graph, limit):
    """Preserve blocks, split disconnected legs and derive conservative fallback links."""
    tails, courses = {}, []
    depots = graph.get("depots", {})
    for trip in trips:
        calls = trip["calls"]
        first, last = trip["stop_ids"][0], trip["stop_ids"][-1]
        def terminal(s):
            return stops[s]["parent_station"] or s
        start, end = calls[0][1], calls[-1][0]
        block, service = trip["block_id"], trip["service_id"]
        key = (service, block, terminal(first))
        eligible = [c for c in tails.get(key, []) if 0 <= start-c["_end"] and
                    (block or start-c["_end"] <= limit)]
        if eligible:
            course = max(eligible, key=lambda c: c["_end"])
            tails[key].remove(course)
            course["turns"].append(dict(at=terminal(first), seconds=start-course["_end"]))
        else:
            course = dict(id=f"co-{len(courses)+1}", block_id=block, service_id=service,
                          claim="derived", trip_ids=[], turns=[], depot_trips=[])
            courses.append(course)
        course["trip_ids"].append(trip["trip_id"])
        course["_end"] = end
        tails.setdefault((service, block, terminal(last)), []).append(course)
        for sid, kind in [(first,"pull_out"), (last,"pull_in")]:
            if sid in depots:
                course["depot_trips"].append(dict(trip_id=trip["trip_id"], kind=kind,
                                                  depot=depots[sid], evidence="derived"))
    for course in courses:
        del course["_end"]
    return courses


def convert(feed, args):
    city = args.city
    package = args.package_id or CITIES[city][0]+"-current"
    operators, single = agencies(feed, city, args.custom_agency)
    routes = {}
    for r in feed.rows("routes", "route_id route_type"):
        operator = r.get("agency_id") or (next(iter(operators)) if single else "")
        if operator in operators and r["route_type"] in ("0", "900"):
            routes[r["route_id"]] = dict(agency_id=operator, number=r.get("route_short_name")
                                         or r.get("route_long_name"), route_type=int(r["route_type"]))
    check(routes, "Keine Tramlinien für den Betreiber")
    records = {}
    for r in feed.rows("trips", "route_id trip_id service_id"):
        if r["route_id"] not in routes:
            continue
        tid = r["trip_id"]
        check(tid and tid not in records, f"Doppelte oder leere Fahrt {tid}")
        records[tid] = dict(trip_id=tid, route_id=r["route_id"], service_id=r["service_id"],
                            destination=r.get("trip_headsign") or None, block_id=r.get("block_id") or None,
                            direction_id=r.get("direction_id") or None, calls=[])
    check(records, "Keine Fahrten")
    for r in feed.rows("frequencies", "trip_id", True, records):
        raise ValueError(f"Taktfahrt {r['trip_id']} ohne explizite Einzelzeiten nicht unterstützt")
    for r in feed.rows("stop_times", "trip_id stop_id stop_sequence arrival_time departure_time",
                       selected=records):
        records[r["trip_id"]]["calls"].append((int(r["stop_sequence"]), r["stop_id"],
            seconds(r["arrival_time"]), seconds(r["departure_time"]), r.get("timepoint") == "0",
            r.get("pickup_type") or "0", r.get("stop_headsign") or ""))
    trips, incomplete, ids = [], [], set()
    for t in records.values():
        rows = sorted(t["calls"])
        t["stop_ids"] = [c[1] for c in rows]
        ids.update(t["stop_ids"])
        t["calls"] = [[c[2], c[3]] for c in rows]
        t["approximate_indices"] = [i for i,c in enumerate(rows) if c[4]]
        if any(c[5] != "0" for c in rows):
            t["pickup_types"] = [c[5] for c in rows]
        if any(c[6] for c in rows):
            t["stop_headsigns"] = [c[6] for c in rows]
        flat = [v for call in t["calls"] for v in call]
        if (len(rows)<2 or len({c[0] for c in rows}) != len(rows)
                or None in flat or sorted(flat) != flat):
            t["issue"] = "missing_or_inconsistent_calls"
            incomplete.append(t)
        else:
            trips.append(t)
    trips.sort(key=lambda t:(t["calls"][0][1], t["trip_id"]))
    graph = load(args.stops) if args.stops else {}
    if isinstance(graph, list):
        graph = {"stops":graph}
    check(graph.get("package_id", package) == package, "Gleisgraph gehört zu anderem Paket")
    nodes = graph.get("stops", [])
    for node in nodes:
        node["_pos"] = coordinates(node)
        check(node.get("track_node_id") and node["_pos"], "Gleisknoten ohne ID oder Koordinaten")
    source_stops = {r["stop_id"]:r for r in feed.rows("stops","stop_id") if r["stop_id"] in ids}
    stops = {i:match_stop(i,source_stops.get(i,{}),nodes,args.radius) for i in sorted(ids)}
    services = calendar(feed,{t["service_id"] for t in records.values()},load(args.days) if args.days else {})
    info = next(feed.rows("feed_info","",True),{})
    official = args.source if args.source in SOURCES else None
    publisher, url = SOURCES.get(official,(info.get("feed_publisher_name"),args.source or info.get("feed_publisher_url")))
    license_name = args.license or info.get("feed_license") or ("CC-BY-4.0" if official else None)
    if official:
        check(not args.custom_agency and (official=="vmt") == (city=="erfurt"),"Quellenprofil passt nicht")
    valid_from = (date(info["feed_start_date"]) if info.get("feed_start_date") else
                  min(min([s["valid_from"]]+s["added"]) for s in services.values()))
    valid_to = (date(info["feed_end_date"]) if info.get("feed_end_date") else
                max(max([s["valid_to"]]+s["added"]) for s in services.values()))
    check(valid_from<=valid_to,"Ungültige Feed-Gültigkeit")
    metadata = dict(package_id=package, exported_at=dt.datetime.now(dt.timezone.utc).isoformat(),
        input=args.feed.replace(chr(92),"/").rstrip("/").split("/")[-1], publisher=publisher,
        source=url, operators=operators, license=license_name,
        license_evidence="user" if args.license else "feed" if info.get("feed_license") else
        "source_profile" if official else "unknown", feed_info=info, valid_from=valid_from,
        valid_to=valid_to, timezone="Europe/Berlin", radius_m=args.radius,
        day_tags=args.days is not None, depot_evidence="derived" if graph.get("depots") else "unknown")
    courses = build_courses(trips,stops,graph,args.max_turn)
    return dict(format="tramverse.gtfs-import",format_version="1.0.0",metadata=metadata,
                routes=routes,services=services,stops=stops,trips=trips,courses=courses,
                incomplete_trips=incomplete), graph


def report(data):
    stops = data["stops"]
    for s in stops.values():
        if s["warnings"]:
            print("WARN", s["stop_id"],s["name"],",".join(s["warnings"]),s["distance_m"],"m")
    lines = sorted({r["number"] or rid for rid,r in data["routes"].items()})
    matched = sum(s["status"]=="matched" for s in stops.values())
    print(data["metadata"]["package_id"],"Linien:",", ".join(lines),
          "| Kurse:",len(data["courses"]),"| Fahrten:",len(data["trips"]),
          "| Unvollständig:",len(data["incomplete_trips"]),
          "| Haltestellen/Steige:",matched,"zugeordnet,",len(stops)-matched,"offen")
    if not data["metadata"]["license"]:
        print("WARN Lizenz unbekannt · Quelle prüfen")
    if not data["metadata"]["day_tags"]:
        print("Hinweis: Feiertage, Schule und Ferien nicht gesondert belegt.")
    if not any(c["depot_trips"] for c in data["courses"]):
        print("Hinweis: Keine belegten Betriebshof-Fahrten.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("feed", help="GTFS-ZIP oder Verzeichnis")
    parser.add_argument("--city", choices=CITIES)
    parser.add_argument("--custom-agency",help="Exakter Name oder agency_id statt Preset")
    parser.add_argument("--package-id",help="Paket-ID für eigene Städte")
    parser.add_argument("--source",help="vbb oder vmt für offizielle Downloads, sonst eigene URL")
    parser.add_argument("--license")
    parser.add_argument("--stops", help="WGS84-Gleiszuordnung als JSON")
    parser.add_argument("--days", help="ISO-Datum auf Liste aus holiday, school, vacation")
    parser.add_argument("--radius",type=float,default=35)
    parser.add_argument("--max-turn",type=int,default=1800,help="Maximale abgeleitete Wendezeit (s)")
    parser.add_argument("--output-dir",default=".")
    parser.add_argument("--mobile",action="store_true",help="Offline-Abfahrtstafel für Smartphones ergänzen")
    parser.add_argument("--godot-dir",help="Zielordner für native Abfahrtstafeln im Spiel")
    parser.add_argument("--package-dir",help="Zusätzlich strikten Paketexport schreiben")
    parser.add_argument("--track",help="Tramverse track.json für den Paketexport")
    parser.add_argument("--retrieved-on",help="Abrufdatum der Quelldaten, JJJJ-MM-TT")
    parser.add_argument("--force",action="store_true",help="Vorhandene Ausgaben ersetzen")
    args = parser.parse_args()
    try:
        check(math.isfinite(args.radius) and args.radius>0 and args.max_turn>=0,"Radius/Wendezeit prüfen")
        check(args.city or (args.custom_agency and args.package_id),"--city oder --custom-agency mit --package-id erforderlich")
        if args.package_id is not None:
            check(1<=len(args.package_id)<=64 and all(args.package_id.split("-")) and
                  all(c in "abcdefghijklmnopqrstuvwxyz0123456789-" for c in args.package_id),"Paket-ID prüfen")
        feed = Feed(args.feed)
        try:
            data,graph = convert(feed,args)
        finally:
            if feed.zip:
                feed.zip.close()
        path=args.output_dir+"/"+data["metadata"]["package_id"]+"-timetable.json"
        report(data)
        outputs = {path:data}
        if args.godot_dir:
            from mobile_timetable import godot_board
            outputs[args.godot_dir+"/"+data["metadata"]["package_id"]+".json"] = godot_board(data)
        if args.mobile:
            from mobile_timetable import render
            outputs[path[:-5]+".html"] = render(data)
        if args.package_dir:
            outputs.update(package_export(data, graph, args))
        save(outputs,args.force)
    except (OSError,ValueError,TypeError,KeyError,csv.Error,zipfile.BadZipFile) as exc:
        parser.error(str(exc))


def identifier(prefix, raw):
    return prefix+"-"+raw.encode("utf-8").hex()


def check_path(route, pf, platforms, segments):
    legs = []
    end = None
    distance = 0
    for step in route:
        segment = segments[step["segment_id"]]
        way = step["travel"]
        check(set(step)=={"segment_id","travel"} and way in ("forward","backward")
              and segment["direction"] in (way,"both") and segment["status"]=="in_service",
              "Segment nicht befahrbar")
        start, finish = segment["from_node"], segment["to_node"]
        if way == "backward":
            start, finish = finish, start
        check(end is None or start == end, "Fahrweg unterbrochen")
        end = finish
        length = sum(part["length_m"] for part in segment["alignment"])
        legs.append((step["segment_id"],way,distance,length))
        distance += length
    last = -1
    for pid in pf:
        p = platforms[pid]
        point = p["stop_point"]
        for sid,way,offset,length in legs:
            if sid!=point["segment_id"] or p["travel"] not in (way,"both"):
                continue
            at = point["at_m"]
            check(0<=at<=length, f"Haltepunkt außerhalb des Segments: {pid}")
            mark = offset + (at if way=="forward" else length-at)
            if mark>last:
                last = mark
                break
        else:
            raise ValueError(f"Bahnsteigreihenfolge prüfen: {pid}")


def package_export(data, graph, args):
    """Build the closed 1.1 documents only for fully resolved, explicit paths."""
    m = data["metadata"]
    check(not data["incomplete_trips"] and data["trips"], "Unvollständige Fahrten")
    check(all(s["platform_id"] for s in data["stops"].values()), "Bahnsteige offen")
    check(args.track and args.retrieved_on, "--track und --retrieved-on für Paketexport erforderlich")
    track = load(args.track)
    check(track["package_id"] == m["package_id"], "Falscher Gleisgraph")
    platforms = {p["id"]:p for p in track["platforms"]}
    nodes = {p["id"] for p in track["nodes"]}
    segments = {p["id"]:p for p in track["segments"]}
    for s in data["stops"].values():
        check(s["track_node_id"] in nodes and s["platform_id"] in platforms,
              f"Gleisreferenz fehlt: {s['stop_id']}")
    check(m["source"] and m["publisher"] and m["license"], "Quellenangaben fehlen")
    license_id = m["license"]
    check(license_id in ("CC-BY-4.0","dl-de-by-2.0"), "Lizenz für Paket nicht konfiguriert")
    cc = license_id == "CC-BY-4.0"
    header = dict(format_version="1.1.0",package_id=m["package_id"])
    origin = dict(format="tramverse.provenance",**header,
        licenses=[dict(id="lic-gtfs",name=license_id,spdx=license_id if cc else None,
            url="https://creativecommons.org/licenses/by/4.0/" if cc else "https://www.govdata.de/dl-de/by-2-0",
            attribution=f"{m['publisher']} · {m['source']} · {license_id} · für Tramverse konvertiert",
            share_alike=False,redistribution="allowed",commercial_use="allowed")],
        sources=[dict(id="src-gtfs",kind="timetable",title=m["input"],publisher=m["publisher"],
            reference=m["source"],license_id="lic-gtfs",source_date=None,
            retrieved_on=dt.date.fromisoformat(args.retrieved_on).isoformat(),crs=None)],
        metas=[dict(id=META,source_ids=["src-gtfs"],evidence="derived",captured_on=m["exported_at"][:10],
            valid_from=m["valid_from"],valid_to=m["valid_to"],quality=4,workflow="in_review",
            note="GTFS · "+", ".join(m["operators"].values())+" · Kurse abgeleitet")])
    timetable = dict(format="tramverse.timetable",**header,timezone=m["timezone"],
                     services=[],lines=[],patterns=[],trips=[],courses=[])
    for sid, service in data["services"].items():
        timetable["services"].append(dict(id=identifier("sv",sid),label=sid,meta=META,
            **{k:v for k,v in service.items() if k!="groups"}))
    for rid, route in data["routes"].items():
        check(route["number"],f"Linienname fehlt: {rid}")
        timetable["lines"].append(dict(id=identifier("ln",rid),number=route["number"],meta=META))
    patterns = {}
    endpoints = {}
    for trip in data["trips"]:
        rid = trip["route_id"]
        pf = [data["stops"][s]["platform_id"] for s in trip["stop_ids"]]
        endpoints[trip["trip_id"]] = (platforms[pf[0]]["stop_id"],platforms[pf[-1]]["stop_id"])
        destination = trip["destination"] or data["stops"][trip["stop_ids"][-1]]["name"]
        check(destination,"Ziel fehlt")
        key = (rid,tuple(pf),destination)
        if key not in patterns:
            paths = [p["route"] for p in graph["paths"] if p["route_id"] == rid and p["platform_ids"] == pf]
            check(len(paths)==1 and paths[0], f"Fahrweg fehlt oder mehrdeutig: {rid} {pf}")
            check_path(paths[0],pf,platforms,segments)
            patterns[key] = f"pt-{len(patterns)+1}"
            timetable["patterns"].append(dict(id=patterns[key],line_id=identifier("ln",rid),
                platform_ids=pf,route=paths[0],destination=destination,meta=META))
        timetable["trips"].append(dict(id=identifier("tr",trip["trip_id"]),pattern_id=patterns[key],
            service_id=identifier("sv",trip["service_id"]),calls=trip["calls"],meta=META))
    vehicles = graph.get("vehicle_ids")
    check(vehicles and all(v.startswith("vh-") for v in vehicles),"Fahrzeugtypen fehlen")
    for c in data["courses"]:
        ids = c["trip_ids"]
        check(all(endpoints[a][1]==endpoints[b][0] for a,b in zip(ids,ids[1:])),"Kurs nicht zusammenhängend")
        timetable["courses"].append(dict(id=c["id"],number=c["block_id"] or c["id"],
            service_id=identifier("sv",c["service_id"]),trip_ids=[identifier("tr",i) for i in ids],
            vehicle_ids=vehicles,claim="derived",meta=META))
    return {args.package_dir+"/provenance/gtfs.json":origin,args.package_dir+"/timetable.json":timetable}


if __name__ == "__main__":
    main()
