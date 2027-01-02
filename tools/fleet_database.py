"""Schreibt die Potsdamer Fuhrparkliste game/fleet/vehicles_potsdam.json aus den Fahrzeugprofilen unter vehicles-src/.

  python tools/fleet_database.py

Maßgeblich bleiben die Profile. Nur Fahrzeuge ohne Profil (Zweiwege-Rangierwagen, Lore, Schneepflug) stehen hier unter EXTRA. estimated ist wahr, wenn der Nachweis im Profil
„assumed“ oder „unknown“ heißt. Danach baut game/fleet/build_placeholders.gd die Platzhalter-Szenen.
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "game" / "fleet" / "vehicles_potsdam.json"
FLAGS = {"snow_clearing": "snowplow", "rail_grinding": "rail_grinder", "wire_inspection": "catenary_observation", "driver_training": "driving_school"}
MORE = {
    "transphoto-333": ("Potsdam 333", "https://transphoto.org/vehicle/218826/?lang=en"),
    "windhoff-zrw": ("Zweiwege-Rangierfahrzeuge", "https://windhoffsg.com/index.php/fahrzeuge/zweiwege-rangierfahrzeuge/"),
    "leipzig-rw15": ("Rangierwagen in Leipzig", "https://l-nv.info/pages/nahverkehr/strassenbahn/sonstige-fahrzeuge/rangierwagen.php"),
    "tram2000-potsdam": ("Arbeitswagen der Potsdamer Straßenbahn", "https://www.tram2000.de/wagenpark/arbeitswagen/"),
}
# Kennung: Profil, Einsatzart, Zustand, Hinweis. Reihenfolge wie im Auftrag.
FLEET = {
    "potsdam_combino_5": ("combino-potsdam", "passenger", "in_service", "Fünfteilig, Einrichtungswagen, drei Fahrwerke."),
    "potsdam_combino_xl_7": ("combino-xl-potsdam", "passenger", "in_service", "Siebenteilig, Einrichtungswagen, vier Fahrwerke. Wagenteil 4 (Sänfte) und 5 (Fahrwerk) kamen beim Umbau 2017 bis 2018 dazu."),
    "potsdam_combino_prototype_400": ("atw-potsdam-400", "special", "in_service",
                                      "Zweirichtungswagen, Türen beidseitig. Seit März 2026 Arbeitswagen für Fahrschule und Fahrleitungsbeobachtung, früher Versuchswagen für autonomes Fahren."),
    "potsdam_variobahn": ("variobahn-potsdam", "passenger", "in_service", "Fünfteilig, Einrichtungswagen."),
    "potsdam_tramlink": ("tramlink-potsdam", "passenger", "in_service", "13 Wagen bestellt (441 bis 453), am 13. Dezember 2026 fahren 441 und 442."),
    "potsdam_kt4dm": ("kt4dm-potsdam", "passenger", "in_service", "Verstärker im Berufs- und Schülerverkehr, meist zu zweit gekuppelt."),
    "potsdam_kt4d_001": ("kt4d-001-potsdam", "historical", "in_service", "Prototyp des KT4D von 1972, heute historischer Wagen für Sonderfahrten. Nur Potsdam."),
    "potsdam_driving_school_301": ("atw-potsdam-301", "historical", "museum", "Fahrschul- und Beobachtungswagen bis 2023, heute Eisenbahnmuseum Weimar."),
    "potsdam_rail_grinder_303": ("atw-potsdam-303", "service", "in_service",
                                 "Alle Maße und Leistungen stammen vom Schwestertyp SF60 der BVG und gelten hier als Schätzung. Nimmt den Schneepflug 312 auf."),
}
# Am Potsdamer Wagen nicht belegt, auch wenn das Profil eine Quelle zum Schwestertyp nennt.
SISTER = {"potsdam_rail_grinder_303"}
SHUNTER = "Windhoff ZRW 15 AEM: akku-elektrischer Zweiwege-Rangierwagen, nur im Betriebshof. Laut Transphoto Ende November 2026 nach Chemnitz abgegeben. Leermasse und Leistung vom Leipziger Schwestertyp RW 15 AEM."
EXTRA = {
    "potsdam_shunter_333": dict(type_name="Windhoff Tele-Trac ZRW 15 AEM", manufacturer="Windhoff", category="service", status="transferred", years=[2001, 2001], number="333", note=SHUNTER,
                                size=(3.6, 1.9, 2.3), mass=7500, speed=6, power=7.5, bogies=[(1.8, 1.8, True)], flags=["two_way_shunter"], both=True, energy="battery",
                                sources=["tram2000-potsdam", "transphoto-333", "windhoff-zrw", "leipzig-rw15"]),
    "potsdam_flatbed_313": dict(type_name="Lore 313", manufacturer=None, category="service", status="unconfirmed", years=[1965, 1965], number="313",
                                note="Antriebslose Transportlore, 1965 für die BVB gebaut, seit 2007 in Potsdam. Die Quelle trägt den Stand 2009 bis 2019. Maße sind nicht gefunden und geschätzt.",
                                size=(6.0, 2.1, 1.0), mass=None, speed=None, power=0, bogies=[(3.0, 2.4, False)], flags=[], both=True, energy="none", sources=["tram2000-potsdam"]),
    "potsdam_snowplow_312": dict(type_name="Anbau-Schneepflug 312", manufacturer="BVG", category="service", status="unconfirmed", years=[1992, 1992], number="312",
                                 note="Anbaugerät ohne Räder und Antrieb, meist am Tw 303 oder Tw 400. Die Quelle trägt den Stand 2009 bis 2019. Maße sind nicht gefunden und geschätzt.",
                                 size=(0.6, 2.12, 0.9), mass=None, speed=None, power=0, bogies=[], flags=["snowplow"], both=False, energy="none", sources=["tram2000-potsdam"]),
}
# Wo der Auftrag und die Quellen auseinandergehen. Eingetragen ist jeweils die Quelle.
DIFFERENCES = [
    ("potsdam_combino_xl_7", "Länge", "rund 40,0 m", "41,63 m", "siemens-combino"),
    ("potsdam_combino_5", "Baujahre 401 bis 408", "1998 bis 2001", "1998 bis 1999, bis 2001 kamen 409 bis 416", "traminfo-potsdam"),
    ("potsdam_combino_prototype_400", "Aufbau und Farbe", "fünfteilig, 30,5 m, rot-blau", "vier Wagenteile auf fünf Achsen, weiß-grün, Länge nicht belegt", "traminfo-potsdam"),
    ("potsdam_tramlink", "Türen", "8 Doppeltüren", "2 Einzel- und 6 Doppeltüren", "stadler-tlvip"),
    ("potsdam_kt4dm", "Nummern", "zum Beispiel 176", "148 bis 161 und 248 bis 256, eine 176 gibt es in Potsdam nicht", "traminfo-potsdam"),
    ("potsdam_driving_school_301", "Verbleib", "im Bestand", "seit 2023 im Eisenbahnmuseum Weimar", "traminfo-potsdam"),
    ("potsdam_shunter_333", "Verbleib", "im Bestand", "laut Transphoto Ende November 2026 nach Chemnitz abgegeben", "transphoto-333"),
    (None, "Fahrspannung", "600 V Gleichspannung", "750 V Gleichspannung im Datenblatt des Tramlink", "stadler-tlvip"),
]


def from_profile(ident, sources):
    folder, category, status, note = FLEET[ident]
    data = json.loads((ROOT / "vehicles-src" / folder / "vehicle.json").read_text(encoding="utf-8"))
    proof = json.loads((ROOT / "vehicles-src" / folder / "provenance.json").read_text(encoding="utf-8"))
    metas = {m["id"]: m for m in proof["metas"]}
    names = {}
    for source in proof["sources"]:
        key = "stadler-tlvip" if "stadler" in source["reference"].lower() and source["reference"].endswith(".pdf") else source["id"].removeprefix("src-")
        names[source["id"]] = key
        sources[key] = {"title": source["title"], "reference": source["reference"]}
    used = set()

    def number(item):
        meta = metas[item["meta"]]
        used.update(names[s] for s in meta["source_ids"])
        return {"value": item["value"], "estimated": meta["evidence"] in ("assumed", "unknown") or ident in SISTER, "sources": [names[s] for s in meta["source_ids"]]}

    work = data.get("work")
    numbers = [work["fleet_number"]] if work else ["001"] if ident == "potsdam_kt4d_001" else [str(n) for n in (range(441, 454) if ident == "potsdam_tramlink" else data["operation"]["fleet_numbers"]["value"])]
    tasks = work["tasks"] if work else []
    return {
        "id": ident, "type_name": data["type_name"].removesuffix(" (Platzhalter)"), "manufacturer": data["manufacturer"], "category": category, "status": status, "fleet_numbers": numbers,
        "build_years": [int(data["build_years"]["from"]), int(data["build_years"]["to"])] if data["build_years"] else None, "gauge_mm": 1435, "energy": "overhead",
        "bidirectional": len({d["side"] for d in data["doors"]}) == 2, "profile": f"vehicles-src/{folder}",
        "length_m": number(data["length_m"]), "width_m": number(data["width_m"]), "height_m": number(data["height_m"]), "mass_empty_kg": number(data["mass_empty_kg"]),
        "seated": number(data["capacity"]["seated"]), "standing": number(data["capacity"]["standing"]), "max_speed_kmh": number(data["max_speed_kmh"]),
        "power_kw": number(data["traction"]["power_continuous_kw"]), "service_deceleration_mps2": number(data["brake_control"]["service_deceleration_mps2"]),
        "emergency_deceleration_mps2": number(data["brake_control"]["emergency_wheel_deceleration_mps2"]),
        "bodies": [{"length_m": number(b["length_m"])} for b in data["bodies"]],
        "bogies": [{"offset_m": number(b["offset_m"]), "wheelbase_m": number(b["wheelbase_m"]), "powered": b["powered"]} for b in data["bogies"]],
        "pantographs": [{"offset_m": number(p["offset_m"])} for p in data["pantographs"]],
        "doors": [{"side": d["side"], "offset_m": number(d["offset_m"]), "width_m": number(d["width_m"])} for d in data["doors"]],
        "equipment": flags(FLAGS[t] for t in tasks if t in FLAGS), "attachments": [a["fleet_number"] for a in work.get("attachments", [])] if work else [],
        "sources": sorted(used | {names[s] for s in metas[data["meta"]]["source_ids"]}), "note": note}


def from_extra(ident, sources):
    e = EXTRA[ident]
    for key in e["sources"]:
        sources.setdefault(key, {"title": MORE[key][0], "reference": MORE[key][1]})
    guess = lambda value: {"value": value, "estimated": True, "sources": []}
    length, width, height = e["size"]
    known = {"value": 0, "estimated": False, "sources": e["sources"][:1]}
    return {
        "id": ident, "type_name": e["type_name"], "manufacturer": e["manufacturer"], "category": e["category"], "status": e["status"], "fleet_numbers": [e["number"]], "build_years": e["years"],
        "gauge_mm": 1435, "energy": e["energy"], "bidirectional": e["both"], "profile": None, "length_m": guess(length), "width_m": guess(width), "height_m": guess(height),
        "mass_empty_kg": guess(e["mass"]), "seated": known, "standing": known, "max_speed_kmh": guess(e["speed"]), "power_kw": guess(e["power"]) if e["power"] else known,
        "service_deceleration_mps2": guess(None), "emergency_deceleration_mps2": guess(None), "bodies": [{"length_m": guess(length)}],
        "bogies": [{"offset_m": guess(at), "wheelbase_m": guess(base), "powered": powered} for at, base, powered in e["bogies"]], "pantographs": [], "doors": [],
        "equipment": flags(e["flags"]), "attachments": [], "sources": sorted(e["sources"]), "note": e["note"]}


def flags(active):
    active = set(active)
    return {name: name in active for name in ("snowplow", "rail_grinder", "catenary_observation", "driving_school", "two_way_shunter")}


def fleet():
    sources = {}
    vehicles = [from_profile(i, sources) for i in FLEET] + [from_extra(i, sources) for i in EXTRA]
    return {"format": "tramverse.fleet", "format_version": "1.0.0", "city": "Potsdam", "operator": "ViP Verkehrsbetrieb Potsdam GmbH", "as_of": "2026-12-27", "gauge_mm": 1435,
            "voltage_v": {"value": 750, "estimated": False, "sources": ["stadler-tlvip"]},
            "note": "Erzeugt von tools/fleet_database.py, nicht von Hand ändern. estimated: Schätzung oder unbekannt (value null).",
            "vehicles": vehicles, "differences": [dict(zip(("vehicle", "field", "given", "found", "source"), row)) for row in DIFFERENCES], "sources": dict(sorted(sources.items()))}


if __name__ == "__main__":
    data = fleet()
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"{len(data['vehicles'])} Fahrzeuge geschrieben: {OUT.relative_to(ROOT)}")
