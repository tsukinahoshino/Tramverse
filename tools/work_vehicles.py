"""Schreibt die Fahrzeugprofile der Arbeitstriebwagen nach vehicles-src/atw-<stadt>-<nummer>/.

  python tools/work_vehicles.py <Exportordner von build_tramverse_fleet.py>

Belegt sind Wagennummer, Bauart, Baujahr, Verwendung und die Hauptmaße der Bauart, siehe SOURCES und TYPES. Lagen von Türen,
Fahrwerken und Stromabnehmern stammen aus dem Modell und sind Annahmen. Kennlinien sind aus Masse und Leistung gerechnet, nicht belegt.
"""
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DAY = "2026-12-26"
CAB = ROOT / "vehicles-src" / "skoda-48t" / "cab.json"

SOURCES = {
    "traminfo-brandenburg": ("Wagenpark Brandenburg an der Havel", "tram-info.de", "https://www.tram-info.de/wagenp/brandenburg.php"),
    "traminfo-potsdam": ("Wagenpark Potsdam", "tram-info.de", "https://www.tram-info.de/wagenp/potsdam.php"),
    "traminfo-cottbus": ("Wagenpark Cottbus", "tram-info.de", "http://traminfo.de/wagenp/cottbus.php"),
    "tram-cottbus": ("Arbeitstriebwagen der Straßenbahn Cottbus", "tram-cottbus.de", "https://tram-cottbus.de/index.php?banner=tram&content=tram-tabelle-atw&files=tram"),
    "tram-ff": ("Wagenpark der Straßenbahn Frankfurt (Oder)", "tram-ff.de", "https://fahrzeuge.tram-ff.de/wagenparkdate.php?id=2025"),
    "tram2000": ("Arbeitswagen der Straßenbahn Brandenburg", "tram2000.de", "https://www.tram2000.de/wagenpark/arbeitswagen/"),
    "wiki-potsdam": ("Straßenbahn Potsdam", "Wikipedia", "https://de.wikipedia.org/wiki/Straßenbahn_Potsdam"),
    "wiki-t57": ("Gothawagen", "Wikipedia", "https://de.wikipedia.org/wiki/Gothawagen"),
    "wiki-kt4d": ("Tatra KT4", "Wikipedia", "https://de.wikipedia.org/wiki/Tatra_KT4"),
    "wiki-t6a2": ("Tatra T6A2", "Wikipedia", "https://de.wikipedia.org/wiki/Tatra_T6A2"),
    "bahninfo-sf60": ("Beitrag zum Windhoff SF60 der BVG", "bahninfo-forum.de", "https://bahninfo-forum.de/read.php?9%2C384426%2C384431="),
}
# Belegt je Bauart: Quelle, Hersteller, Leermasse, Höchstgeschwindigkeit, Leistung, Höhe. Die Namen in „offen“ sind Annahmen.
TYPES = {
    "T57": dict(source="wiki-t57", maker="VEB Waggonbau Gotha", mass=12700, speed=50, power=120, height=3.115, control="resistor", offen=("power",),
                note="Bauart T57: Länge 10,90 m, Breite 2,20 m, Höhe 3,115 m, Achsstand 3,20 m, Raddurchmesser 760 mm, 50 km/h, leer 12,0 bis 13,5 t, hier die Mitte. Der Umbau zum Arbeitswagen kann abweichen."),
    "KT4D": dict(source="wiki-kt4d", maker="ČKD Tatra", mass=20300, speed=55, power=160, height=3.10, control="chopper", offen=("control",),
                 note="Bauart KT4D: Länge 18,11 m, Breite 2,20 m, Höhe 3,10 m, Drehzapfenabstand 8,90 m, Achsstand 1,90 m, leer 20,3 t, 160 kW. Die Quellen nennen 55 bis 65 km/h, hier der kleinere Wert. Der Umbau zum Arbeitswagen kann abweichen."),
    "T6A2": dict(source="wiki-t6a2", maker="ČKD Tatra", mass=18300, speed=55, power=180, height=3.11, control="chopper", offen=("control",),
                 note="Bauart T6A2: Länge 14,50 m, Breite 2,20 m, Höhe 3,11 m, Drehzapfenabstand 6,70 m, Achsstand 1,90 m, leer 18,3 t, 180 kW, 55 km/h. Der Umbau zum Arbeitswagen kann abweichen."),
    "SPF60": dict(source="bahninfo-sf60", maker="Windhoff", mass=29500, speed=60, power=200, height=3.40, control="unknown", offen=("power", "height"),
                  note="Angaben zum SF60 der BVG, nicht zum Potsdamer Wagen: Länge 12,5 m, Drehzapfenabstand 6,4 m, Achsstand 1,8 m, 29,5 t, 60 km/h."),
    "Combino": dict(source="wiki-potsdam", maker="DUEWAG", mass=27000, speed=70, power=400, height=3.55, control="inverter", offen=("mass", "speed", "power", "height", "length"),
                    note="Combino-Prototyp: vier Segmente, fünf Achsen, ein Endteil mit einzelnem Radsatz, Breite 2,30 m."),
}
# Ordner: Name der Datei, Bauart, Anzeigename, Baujahr, Heimat, Nummer, Verwendung, Aufgaben, Quellen, Anmerkung
CARS = {
    "atw-brandenburg-154": ("ATW_Brandenburg_154", "KT4D", "KT4D Tw 154", "1990", "Brandenburg an der Havel", "154", "Schlepp- und Fahrleitungsenteisungswagen",
                            ["wire_deicing", "service_run"], ["traminfo-brandenburg", "tram2000"], "Orange, 1997 ex Cottbus 54, seit 2006 Arbeitswagen."),
    "atw-brandenburg-174": ("ATW_Brandenburg_174", "KT4D", "KT4DMC Tw 174", "1981", "Brandenburg an der Havel", "174", "Winterdienstwagen",
                            ["snow_clearing"], ["traminfo-brandenburg", "tram2000"], "Linke Seite rot-beige, rechte Seite beige-grün, 2025 zum Arbeitswagen umgebaut. Der sichtbare Schneepflug ist angenommen."),
    "atw-brandenburg-306": ("ATW_Brandenburg_306", "T57", "Gotha T57 Tw 306", "1959", "Brandenburg an der Havel", "306", "Werkstattwagen, abgestellt",
                            ["service_run"], ["traminfo-brandenburg", "tram2000"], "Orange, 1993 aus Tw 106 umgebaut. Laut Quelle abgestellt, im Spiel fahrbereit."),
    "atw-cottbus-65": ("ATW_Cottbus_65", "KT4D", "KT4D Tw 65", "1990", "Cottbus", "65", "Werkstatt- und Fahrleitungsenteisungswagen",
                       ["wire_deicing", "service_run"], ["traminfo-cottbus", "tram-cottbus"], "Rot-weiß, Enteisungsbügel auf dem hinteren Wagenteil, seit 2006 Arbeitswagen."),
    "atw-cottbus-92": ("ATW_Cottbus_92", "T57", "Gotha T57 Tw 92", "1957", "Cottbus", "92", "Reserve- und Rangierwagen, abgestellt",
                       ["service_run"], ["traminfo-cottbus", "tram-cottbus"], "Rot-weiß, ex Tw 49. Laut Quelle abgestellt, im Spiel fahrbereit."),
    "atw-cottbus-901": ("ATW_Cottbus_901", "T57", "Gotha T57 Tw 901", "1957", "Cottbus", "901", "Schmier- und Schleifwagen mit Schneepflug",
                        ["rail_grinding", "rail_lubrication", "snow_clearing"], ["traminfo-cottbus", "tram-cottbus"], "Orange, 1996 aus Tw 94 (ex 51) umgebaut."),
    "atw-frankfurt-2": ("ATW_Frankfurt_2", "T57", "Gotha T57 Tw 2", "1960", "Frankfurt (Oder)", "2", "Arbeitswagen mit Schweißgerät und Schneepflug",
                        ["snow_clearing", "service_run"], ["tram-ff"], "1995 aus Tw 32 umgebaut."),
    "atw-frankfurt-501": ("ATW_Frankfurt_501", "T6A2", "T6A2M Tw 501", "1988", "Frankfurt (Oder)", "501", "Schmier- und Schleifwagen mit Kanzel für die Fahrleitung",
                          ["rail_grinding", "rail_lubrication", "wire_inspection", "wire_deicing"], ["tram-ff"],
                          "Ex Berlin 5118, 2012 in Gera umgebaut, hinterer Stromabnehmer trägt Glycerin auf."),
    "atw-potsdam-303": ("ATW_Potsdam_303", "SPF60", "Windhoff SPF60 Tw 303", "1997", "Potsdam", "303", "Schienenpflege- und Schleifwagen",
                        ["rail_grinding"], ["traminfo-potsdam", "wiki-potsdam"], "Orange, vierachsig, Fahrerstand an beiden Enden."),
    "atw-potsdam-400": ("ATW_Potsdam_400", "Combino", "Combino-Prototyp Tw 400", "1996", "Potsdam", "400", "Fahrschule und Beobachtung der Fahrleitung",
                        ["driver_training", "wire_inspection"], ["traminfo-potsdam", "wiki-potsdam"], "Weiß-grün, seit März 2026 Arbeitswagen."),
}


def _read(path):
    """Abschnitte der Konfigurationsdatei aus dem Blender-Export."""
    out, now = {}, None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("["):
            now = out[line.strip("[]")] = {}
        elif "=" in line and not line.startswith(";"):
            key, value = line.split("=", 1)
            now[key] = json.loads(value)
    return out


def _effort(mass, power, top):
    """Anfahren mit rund 1,1 m/s² leer, darüber fällt die Zugkraft mit der Leistung."""
    peak = round(mass * 1.15 * 1.1 / 1000, 1)
    knee = max(5, min(top - 5, round(power * 3.6 / peak)))
    points = [[0, peak], [knee, peak]]
    points += [[v, round(peak * knee / v, 1)] for v in range(knee // 10 * 10 + 10, top + 1, 10) if v > knee]
    if points[-1][0] < top:
        points.append([top, round(peak * knee / top, 1)])
    return points


def _brakes(mass, top, meta):
    """Bremsen wie bei den übrigen Fahrzeugen des Projekts, mit der Masse skaliert. Erfüllt die Bremswege der BOStrab Anlage 2."""
    k = mass / 55900
    cut = lambda points: [[v, round(f * k, 1)] for v, f in points if v < top] + [[top, round(k * _at(points, top), 1)]]
    row = lambda i, kind, points, response, used: {"id": i, "kind": kind, "effort": {"points": cut(points), "meta": meta},
                                                    "response_s": {"value": response, "meta": meta}, "used_in": used}
    return [row("eb", "electrodynamic", [[0, 0], [2, 0], [7, 80], [40, 80], [50, 64], [60, 53.3], [70, 45.7]], 0.35, ["service", "emergency"]),
            row("sb", "friction", [[0, 90], [70, 90]], 0.5, ["service", "emergency"]),
            row("mg", "magnetic_track", [[0, 130], [10, 112], [20, 100], [40, 86], [60, 77], [70, 74]], 0.2, ["emergency"]),
            row("fs", "spring_applied", [[0, 68], [70, 68]], 1.0, ["parking"])]


def _at(points, v):
    for (a, fa), (b, fb) in zip(points, points[1:]):
        if a <= v <= b:
            return fa + (fb - fa) * (v - a) / (b - a)
    return points[-1][1]


def write(folder, exports):
    model, kind, name, year, home, number, use, tasks, sources, note = CARS[folder]
    t = TYPES[kind]
    parts = _read(exports / f"{model}_config.txt")
    car = parts["Fahrzeug"]
    key = folder.removeprefix("atw-").replace("-", "")
    fleet, build, assumed, unknown = (f"mt-{key}-{x}" for x in ("wagenpark", "bauart", "angenommen", "unbekannt"))
    num = lambda value, meta: {"value": value, "meta": meta}
    fact = lambda field: assumed if field in t["offen"] else build
    letters = "abcdefgh"
    wagons = [p for n, p in parts.items() if re.fullmatch(r"Wagon_\d+", n)]
    body_of = {f"Wagon_{i + 1:02d}": letters[i] for i in range(len(wagons))}
    length = car["laenge_m"]
    bogies = [p for n, p in parts.items() if re.fullmatch(r"Bogie_\d+", n)]
    carried = {b["wagen"] for b in bogies}
    # Ein Kasten ohne Fahrwerk hängt zur Hälfte an jedem Nachbarn.
    load = {}
    for i, w in enumerate(wagons):
        share = w["modul_laenge_m"] / length
        own = f"Wagon_{i + 1:02d}"
        for target in [own] if own in carried else [f"Wagon_{i:02d}", f"Wagon_{i + 2:02d}"]:
            load[target] = load.get(target, 0) + (share if own in carried else share / 2)
    bodies = [{"id": letters[i], "length_m": num(round(w["modul_laenge_m"], 4), assumed if len(wagons) > 2 else fact("length")),
               "mass_share": round(w["modul_laenge_m"] / length, 4)} for i, w in enumerate(wagons)]
    bodies[-1]["mass_share"] = round(1 - sum(b["mass_share"] for b in bodies[:-1]), 4)
    many = {w: sum(b["wagen"] == w for b in bogies) for w in carried}
    axles = [{"id": f"d{i + 1}", "body_id": body_of[b["wagen"]], "offset_m": num(round(b["offset_m"], 4), assumed), "wheelbase_m": num(b["achsstand_m"], fact("length")),
              "wheel_diameter_mm": num(round(b["raddurchmesser_m"] * 1000), build if kind == "T57" else assumed), "powered": b["angetrieben"],
              "load_share": round(load[b["wagen"]] / many[b["wagen"]], 4)} for i, b in enumerate(bogies)]
    axles[-1]["load_share"] = round(1 - sum(b["load_share"] for b in axles[:-1]), 4)
    hung = [f"Wagon_{i + 1:02d}" not in carried for i in range(len(wagons))]
    joints = [{"id": f"g{i + 1}", "front_body_id": letters[i], "rear_body_id": letters[i + 1], "kind": "suspended" if hung[i] or hung[i + 1] else "pivot",
               "max_yaw_deg": num(None, unknown), "max_pitch_deg": num(None, unknown)} for i in range(len(wagons) - 1)]
    node = lambda wagon: "Wagen" + body_of[wagon].upper()
    leaves = {}
    for n, p in parts.items():
        if re.fullmatch(r"Door_\d+", n):
            leaves.setdefault((p["wagen"], p["seite"], p["tuer"]), []).append(p)
    doors, door_nodes = [], {}
    half = length / 2
    for i, ((wagon, side, _), found) in enumerate(sorted(leaves.items(), key=lambda x: (x[0][1] != "rechts", min(p["offset_m"] for p in x[1])))):
        doors.append({"id": f"t{i + 1}", "body_id": body_of[wagon], "side": "right" if side == "rechts" else "left",
                      "offset_m": num(round(half - found[0]["tuermitte_godot"][2], 3), assumed),
                      "width_m": num(round(sum(p["blattbreite_m"] for p in found) + (0.012 if len(found) == 1 else 0.0), 3), assumed)})
        door_nodes[f"t{i + 1}"] = [f"{node(wagon)}/TuerT{i + 1}{'AB'[k]}" for k in range(len(found))]
    bars = [p for n, p in parts.items() if n.startswith("Pantograph_Base")]
    ends = {end: [node(w) for w in body_of if any(n.startswith(light) and p["wagen"] == w for n, p in parts.items())]
            for end, light in (("headlights", "Light_Front"), ("taillights", "Light_Rear"), ("brakelights", "Light_Brake"),
                               ("indicators_left", "Light_Blinker_L"), ("indicators_right", "Light_Blinker_R"))}
    names = {"headlights": "Scheinwerfer", "taillights": "Schlusslicht", "brakelights": "Bremslicht", "indicators_left": "BlinkerLinks", "indicators_right": "BlinkerRechts"}
    tail = [""] if len(bars) == 1 else [str(i + 1) for i in range(len(bars))]
    visual = {"scene": f"vehicles/vh-{folder}/model.scn", "body_nodes": {letters[i]: node(f"Wagon_{i + 1:02d}") for i in range(len(wagons))},
              "bogie_nodes": {a["id"]: "Drehgestell" + a["id"].upper() for a in axles},
              "part_nodes": {"doors": door_nodes, "wheelsets": {a["id"]: [f"Drehgestell{a['id'].upper()}/Achse{k + 1}" for k in range(b["achsen"])] for a, b in zip(axles, bogies)},
                             "pantograph_raised": [f"{node(p['wagen'])}/StromabnehmerOben{x}" for p, x in zip(bars, tail)],
                             "pantograph_lowered": [f"{node(p['wagen'])}/StromabnehmerUnten{x}" for p, x in zip(bars, tail)],
                             **{end: [f"{n}/{names[end]}" for n in found] for end, found in ends.items()}}}
    if not doors:
        visual["part_nodes"].pop("doors")
    drag = t["mass"] / 55900
    vehicle = {
        "format": "tramverse.vehicle", "format_version": "1.4.0", "id": f"vh-{folder}", "type_name": f"{name} (Platzhalter)", "manufacturer": t["maker"],
        "build_years": {"from": year, "to": year},
        "reconstruction": {"level": 5, "license_id": "lic-projekt", "rights_holder": None, "permission_reference": None, "meta": assumed},
        "gauge_mm": num(car["spurweite_mm"], fleet), "length_m": num(length, fact("length")), "width_m": num(car["breite_m"], build),
        "height_m": num(t["height"], fact("height")), "mass_empty_kg": num(t["mass"], fact("mass")), "mass_max_kg": num(t["mass"] + 2000, assumed),
        "rotating_mass_factor": num(1.1, assumed), "capacity": {"seated": num(0, assumed), "standing": num(0, assumed)}, "max_speed_kmh": num(t["speed"], fact("speed")),
        "work": {"fleet_number": number, "home": home, "designation": use, "tasks": tasks, "meta": fleet},
        "bodies": bodies, "bogies": axles, "joints": joints,
        "traction": {"control": t["control"], "power_continuous_kw": num(t["power"], fact("power")),
                     "effort": {"points": _effort(t["mass"], t["power"], t["speed"]), "meta": assumed}, "auxiliary_kw": num(10, assumed)},
        "brakes": _brakes(t["mass"], t["speed"], assumed),
        "brake_control": {"service_deceleration_mps2": num(1.2, assumed), "emergency_wheel_deceleration_mps2": num(1.9, assumed), "jerk_mps3": num(1.2, assumed), "door_release_max_kmh": num(3, assumed)},
        "resistance": {"a_n": num(round(3300 * drag), assumed), "b_n_per_kmh": num(round(22 * drag, 1), assumed), "c_n_per_kmh2": num(0.35, assumed), "curve_n_m_per_kg": num(3.5, assumed)},
        "pantographs": [{"id": "sa" if len(bars) == 1 else f"sa{i + 1}", "offset_m": num(round(p["offset_m"], 3), assumed), "working_height_min_m": num(4.0, assumed), "working_height_max_m": num(6.2, assumed)} for i, p in enumerate(bars)],
        "doors": doors, "cabs": [{"cab_id": f"cb-{folder}-a", "position": "front"}], "visual": visual, "meta": fleet}
    cab = json.loads(CAB.read_text(encoding="utf-8").replace("mt-48t-angenommen", assumed).replace("skoda-48t", folder))
    used = [*sources, t["source"]]
    entry = lambda i, src, evidence, quality, text: {"id": i, "source_ids": [f"src-{s}" for s in src], "evidence": evidence, "captured_on": DAY, "valid_from": None,
                                                     "valid_to": None, "quality": quality, "workflow": "raw", "note": text}
    licence = lambda i, text: {"id": i, "spdx": None, "name": text, "url": None, "attribution": "", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed"}
    provenance = {
        "format": "tramverse.provenance", "format_version": "1.1.0", "package_id": "fahrzeugvorlage",
        "licenses": [licence("lic-projekt", "Eigene Projektdaten"),
                     licence("lic-fakten", "Einzelne technische Angaben, eigene Darstellung ohne Übernahme von Texten, Bildern oder Zeichnungen")],
        "sources": [{"id": f"src-{s}", "kind": "web", "title": SOURCES[s][0], "publisher": SOURCES[s][1], "reference": SOURCES[s][2], "license_id": "lic-fakten",
                     "source_date": None, "retrieved_on": DAY, "crs": None} for s in dict.fromkeys(used)],
        "metas": [entry(fleet, sources, "single_source", 3, f"{name}, Baujahr {year}, {home}: {use}. {note}"),
                  entry(build, [t["source"]], "single_source", 4, t["note"]),
                  entry(assumed, [], "assumed", 5, "Annahme des Projekts, keine Herstellerangabe: Form, Türen, Fensterteilung, Zubehör, Lage von Fahrwerken und Stromabnehmern, "
                        "Kennlinien und Zuladung. Fahrgäste befördert der Wagen im Spiel nicht."),
                  entry(unknown, [], "unknown", 5, "Wert nicht gefunden.")]}
    out = ROOT / "vehicles-src" / folder
    out.mkdir(parents=True, exist_ok=True)
    for file, data in (("vehicle.json", vehicle), ("cab.json", cab), ("provenance.json", provenance)):
        (out / file).write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    shutil.copyfile(exports / f"{model}.glb", out / "model.glb")


if __name__ == "__main__":
    for folder in CARS:
        write(folder, pathlib.Path(sys.argv[1]))
    print(f"{len(CARS)} Arbeitstriebwagen geschrieben")
