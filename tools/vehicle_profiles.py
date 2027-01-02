"""Schreibt Fahrzeugprofile, Fahrerstände und Nachweise nach vehicles-src/: Arbeitstriebwagen (CARS) und Fahrgastwagen (PASSENGER).

  python tools/vehicle_profiles.py <Exportordner von build_tramverse_fleet.py>

Vorhandene Ordner anderer Fahrzeuge bleiben unberührt. Belegt sind Wagennummer, Bauart, Baujahr, Verwendung und die Hauptmaße der Bauart, siehe SOURCES und TYPES. Lagen von Türen,
Fahrwerken und Stromabnehmern stammen aus dem Modell und sind Annahmen. Kennlinien sind aus Masse und Leistung gerechnet, nicht belegt.
"""
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
DAY = "2026-12-26"
# Quellen, die erst später dazukamen
# Fotos des Pults, nur angesehen und ausgemessen: Kennung, Titel, Herausgeber, Fundstelle, Aufnahmedatum
DESK_PHOTOS = [("pult-724", "Fahrerstand des Combino 724, Foto von Christian Meinelt", "strassenbahn-erfurt.de", "https://www.strassenbahn-erfurt.de/wagenpark/combino/advanced3/", None),
               ("pult-703", "Führerstand des Erfurter Combino (Bambino) 703, Foto von Martin", "strassenbahn-cottbus.startbilder.de",
                "https://strassenbahn-cottbus.startbilder.de/bild/strassenbahnen~gaestefahrzeuge~niederflurfahrzeuge/7956/fuehrerstand-des-erfurter-combino-bambino-703.html", "2003-06-29")]
LATER = dict.fromkeys(("siemens-combino", "potsdam-combino", "tram2000-potsdam"), "2026-12-27")
LATER.update(dict.fromkeys(("sporvognsrejser-001", "online-kt4d", "historische-potsdam", "siemens-erfurt", "bahn-erfurt-basic"), "2027-01-02"))
CAB = ROOT / "vehicles-src" / "skoda-48t" / "cab.json"

SOURCES = {
    "traminfo-brandenburg": ("Wagenpark Brandenburg an der Havel", "tram-info.de", "https://www.tram-info.de/wagenp/brandenburg.php"),
    "traminfo-potsdam": ("Wagenpark Potsdam", "tram-info.de", "https://www.tram-info.de/wagenp/potsdam.php"),
    "traminfo-cottbus": ("Wagenpark Cottbus", "tram-info.de", "http://traminfo.de/wagenp/cottbus.php"),
    "tram-cottbus": ("Arbeitstriebwagen der Straßenbahn Cottbus", "tram-cottbus.de", "https://tram-cottbus.de/index.php?banner=tram&content=tram-tabelle-atw&files=tram"),
    "tram-ff": ("Wagenpark der Straßenbahn Frankfurt (Oder)", "tram-ff.de", "https://fahrzeuge.tram-ff.de/wagenparkdate.php?id=2025"),
    "tram2000": ("Arbeitswagen der Straßenbahn Brandenburg", "tram2000.de", "https://www.tram2000.de/wagenpark/arbeitswagen/"),
    "tram2000-potsdam": ("Arbeitswagen der Potsdamer Straßenbahn", "tram2000.de", "https://www.tram2000.de/wagenpark/arbeitswagen/"),
    "siemens-combino": ("Combino Potsdam, Verlängerung, Broschüre MOUT-B10032-00-00AT", "Siemens AG",
                        "https://assets.new.siemens.com/siemens/assets/api/uuid:a4fbdcdfeb2f996950fde697aba74c98ce679b89/combino-potsdam-brochure-de.pdf"),
    "potsdam-combino": ("Die Verlängerung der Combino", "strassenbahn-potsdam.de", "https://strassenbahn-potsdam.de/beschreibungen/combino/combino-verlaengerung.php"),
    "wiki-potsdam": ("Straßenbahn Potsdam", "Wikipedia", "https://de.wikipedia.org/wiki/Straßenbahn_Potsdam"),
    "wiki-t57": ("Gothawagen", "Wikipedia", "https://de.wikipedia.org/wiki/Gothawagen"),
    "wiki-kt4d": ("Tatra KT4", "Wikipedia", "https://de.wikipedia.org/wiki/Tatra_KT4"),
    "wiki-t6a2": ("Tatra T6A2", "Wikipedia", "https://de.wikipedia.org/wiki/Tatra_T6A2"),
    "wiki-mgt6d": ("Duewag MGT6D", "Wikipedia", "https://de.wikipedia.org/wiki/Duewag_MGT6D"),
    "wiki-combino": ("Siemens Combino", "Wikipedia", "https://de.wikipedia.org/wiki/Siemens_Combino"),
    "sporvognsrejser-001": ("Potsdam articulated tram 001", "sporvognsrejser.dk", "https://sporvognsrejser.dk/tram/potsdam-articulated-tram-001"),
    "online-kt4d": ("Tatra-Straßenbahn, Typ KT4D", "strassenbahn-online.de", "https://www.strassenbahn-online.de/Betriebshof/Tatra/KT4D/index.html"),
    "historische-potsdam": ("Potsdam-Museum lädt zum Tatra-Talk", "Historische Straßenbahn Potsdam e.V.",
                            "https://www.historische-strassenbahn-potsdam.de/2025/09/14/klare-kante-potsdam-musem-l%C3%A4dt-zum-tatra-talk"),
    "wiki-variobahn": ("Variobahn", "Wikipedia", "https://de.wikipedia.org/wiki/Variobahn"),
    "traminfo-erfurt": ("Wagenpark Erfurt", "tram-info.de", "https://www.tram-info.de/wagenp/erfurt.php"),
    "bahn-erfurt": ("Wagenpark Arbeitswagen", "strassenbahn-erfurt.de", "https://www.strassenbahn-erfurt.de/wagenpark/arbeitswagen/"),
    "siemens-erfurt": ("Stadt- und Straßenbahnen, Referenzliste, S. 11: Combino Erfurt", "Siemens AG",
                       "https://wp.tram-bus-basel.ch/wp-content/uploads/2019/05/combino_referenzen.pdf#page=11"),
    "bahn-erfurt-basic": ("Wagenpark Combino Basic, Sanierung und Fotos", "strassenbahn-erfurt.de",
                          "https://www.strassenbahn-erfurt.de/wagenpark/combino/basic/"),
    "bahn-erfurt-advanced3": ("Wagenpark Combino Advanced dreiteilig", "strassenbahn-erfurt.de", "https://www.strassenbahn-erfurt.de/wagenpark/combino/advanced3/"),
    "wiki-erfurt": ("Straßenbahn Erfurt", "Wikipedia", "https://de.wikipedia.org/wiki/Straßenbahn_Erfurt"),
    "wiki-t262": ("Gothawagen T2-62", "Wikipedia", "https://de.wikipedia.org/wiki/Gothawagen_T2-62"),
    "wiki-forcity": ("Škoda ForCity", "Wikipedia", "https://de.wikipedia.org/wiki/Škoda_ForCity"),
    "wiki-cottbus": ("Straßenbahn Cottbus", "Wikipedia", "https://de.wikipedia.org/wiki/Straßenbahn_Cottbus"),
    "wiki-frankfurt": ("Straßenbahn Frankfurt (Oder)", "Wikipedia", "https://de.wikipedia.org/wiki/Straßenbahn_Frankfurt_(Oder)"),
    "railvolution-46t": ("First ForCity trams in Frankfurt an der Oder in service", "Railvolution",
                         "https://www.railvolution.net/news/first-forcity-trams-in-frankfurt-an-der-oder-in-service"),
    "wiki-tramlink": ("Vossloh Tramlink", "Wikipedia", "https://de.wikipedia.org/wiki/Vossloh_Tramlink"),
    "sporvognsrejser": ("Erfurt low-floor articulated tram 721", "sporvognsrejser.dk", "https://en.sporvognsrejser.dk/tram/erfurt-low-floor-articulated-tram-721"),
    "bahninfo-sf60": ("Beitrag zum Windhoff SF60 der BVG", "bahninfo-forum.de", "https://bahninfo-forum.de/read.php?9%2C384426%2C384431="),
}
# Belegt je Bauart: Quelle, Hersteller, Leermasse, Höchstgeschwindigkeit, Leistung, Höhe. Die Namen in „offen“ sind Annahmen.
TYPES = {
    "T57": dict(source="wiki-t57", maker="VEB Waggonbau Gotha", mass=12700, speed=50, power=120, height=3.115, control="resistor", offen=("power",),
                note="Bauart T57: Länge 10,90 m, Breite 2,20 m, Höhe 3,115 m, Achsstand 3,20 m, Raddurchmesser 760 mm, 50 km/h, leer 12,0 bis 13,5 t, hier die Mitte. Der Umbau zum Arbeitswagen kann abweichen."),
    "T2D": dict(source="wiki-t262", maker="ČKD Tatra", mass=12500, speed=50, power=120, height=3.115, control="resistor", offen=(),
                note="Bauart T2-62/T2D: Länge 10,90 m, Breite 2,20 m, Höhe 3,115 m, Achsstand 3,20 m, Raddurchmesser 760 mm, 50 km/h, 120 kW, leer 12,5 t, Einrichtungswagen. "
                     "Der Umbau zum Arbeitswagen kann abweichen."),
    "KT4D": dict(source="wiki-kt4d", maker="ČKD Tatra", mass=20300, speed=55, power=160, height=3.10, control="chopper", offen=("control",),
                 note="Bauart KT4D: Länge 18,11 m, Breite 2,20 m, Höhe 3,10 m, Drehzapfenabstand 8,90 m, Achsstand 1,90 m, leer 20,3 t, 160 kW. Die Quellen nennen 55 bis 65 km/h, hier der kleinere Wert. Der Umbau zum Arbeitswagen kann abweichen."),
    "T6A2": dict(source="wiki-t6a2", maker="ČKD Tatra", mass=18300, speed=55, power=180, height=3.11, control="chopper", offen=("control",),
                 note="Bauart T6A2: Länge 14,50 m, Breite 2,20 m, Höhe 3,11 m, Drehzapfenabstand 6,70 m, Achsstand 1,90 m, leer 18,3 t, 180 kW, 55 km/h. Der Umbau zum Arbeitswagen kann abweichen."),
    "SPF60": dict(source="bahninfo-sf60", maker="Windhoff", mass=29500, speed=60, power=200, height=3.40, control="unknown", offen=("power", "height"),
                  note="Angaben zum SF60 der BVG, nicht zum Potsdamer Wagen: Länge 12,5 m, Drehzapfenabstand 6,4 m, Achsstand 1,8 m, 29,5 t, 60 km/h."),
    "Combino": dict(source="wiki-potsdam", maker="DUEWAG", mass=27000, speed=70, power=400, height=3.55, control="inverter", offen=("mass", "speed", "power", "height", "length"),
                    note="Combino-Prototyp: vier Segmente, fünf Achsen, ein Endteil mit einzelnem Radsatz, Breite 2,30 m."),
}
# Fahrgastwagen. powered: angetriebene Fahrwerke von vorn, wo das Modell anderes sagt. deadman: Womit der Totmann gehalten wird, angenommen.
TYPES |= {
    "MGT6D": dict(source="wiki-mgt6d", maker="Duewag", mass=32000, speed=70, power=420, height=3.377, control="inverter", offen=(), seated=68, standing=98, powered=(0, 2),
                  deadman="lever", auxiliary=25, jerk=1.1,
                  note="Bauart MGT6D in der Bochumer Ausführung, Plätze für Brandenburg: Länge 28,62 m, Breite 2,30 m, Höhe 3,377 m, leer rund 32 t, 70 km/h, 4 x 105 kW Dauerleistung, "
                       "Drehstromantrieb, 68 Sitz- und 98 Stehplätze.",
                  guess="welche Fahrwerke angetrieben sind (die beiden äußeren) und der Fahrerstand."),
    "KTNF6": dict(source="wiki-kt4d", maker="ČKD Tatra, umgebaut", mass=30300, speed=55, power=200, height=3.10, control="chopper",
                  offen=("height", "length", "power", "speed", "control", "seated", "standing", "mass", "width"), seated=55, standing=95, powered=(0, 3), deadman="pedal", auxiliary=20, jerk=1.6, service=1.3,
                  note="Umbau des KT4D mit niederflurigem Mittelteil: rund 8 m länger und etwa 10 t schwerer als der KT4D (18,11 m, 20,3 t), Motoren mit 50 bis 54 kW statt 45 kW, 17 Sitzplätze im Mittelteil.",
                  guess="Leermasse aus KT4D plus 10 t, Leistung aus vier Motoren mit 50 kW, Höhe und Höchstgeschwindigkeit wie beim KT4D, die übrigen Plätze und die Lage der Fahrwerke. "
                        "Pedale statt Fahrhebel sind von der Grundbauart Tatra übernommen."),
    "Combino5": dict(source="siemens-combino", more=("wiki-combino", "potsdam-combino"), maker="Siemens (Duewag)", mass=35000, speed=70, power=480, height=3.51, control="inverter",
                     offen=("control",), seated=68, standing=108, deadman="lever", auxiliary=30, service=1.25,
                     note="Siemens-Broschüre zum fünfteiligen Wagen: Achsfolge Bo' 2' Bo', 30.520 mm lang, 2.300 mm breit, 4 x 120 kW, 176 Plätze, davon 68 Sitze, leer rund 35 t. "
                          "Höhe 3.510 mm und 70 km/h nach den Seiten zur Potsdamer Straßenbahn. Eine von ihnen nennt 4 x 100 kW und 31 t, hier gilt der Hersteller.",
                     guess="die Bauart der Antriebssteuerung."),
    "Combino7": dict(source="siemens-combino", more=("potsdam-combino",), maker="Siemens", mass=45000, speed=70, power=480, height=3.51, control="inverter",
                     offen=("control",), seated=77, standing=169, deadman="lever", auxiliary=45, service=1.25,
                     note="Siemens-Broschüre zum siebenteiligen Wagen: Achsfolge Bo' 2' 2' Bo', 41.630 mm lang, 2.300 mm breit, 4 x 120 kW, 246 Plätze, davon 77 Sitze, leer rund 45 t. Die beiden "
                          "neuen Teile stammen vom Avenio M. Höhe 3.510 mm und 70 km/h nach einer Seite zur Potsdamer Straßenbahn, die neuen Teile sind höher.",
                     guess="die Bauart der Antriebssteuerung und die genaue Höhe der beiden neuen Teile."),
    "Variobahn": dict(source="wiki-variobahn", maker="Stadler Pankow", mass=39000, speed=70, power=360, height=3.50, control="inverter",
                      offen=("mass", "speed", "power", "height", "length", "seated", "standing", "control"), seated=61, standing=115, deadman="lever", auxiliary=35, jerk=1.0,
                      note="Potsdamer Variobahn: Breite 2,30 m, Fußboden 350 mm, durchgehend niederflurig, getriebelose Radnabenmotoren, gebaut 2011 bis 2014. Die Quelle nennt 29,62 m Länge, das Modell hat 29,97 m.",
                      guess="Länge, Leermasse, Leistung, Höchstgeschwindigkeit, Plätze und Höhe."),
    "KT4DM": dict(source="wiki-kt4d", maker="ČKD Tatra, modernisiert", mass=20300, speed=55, power=160, height=3.10, control="chopper", offen=("seated", "standing", "speed"), seated=38, standing=61,
                  deadman="pedal", auxiliary=15, jerk=1.6, service=1.3,
                  note="Bauart KT4D: Länge 18,11 m, Breite 2,20 m, Höhe 3,10 m, leer 20,3 t, vier Motoren mit zusammen 160 kW Stundenleistung. Die Potsdamer Wagen bekamen eine Choppersteuerung, "
                       "neue Schwenktüren und einen erneuerten Fahrerraum. Die Quelle nennt 55 bis 65 km/h, hier der kleinere Wert.",
                  guess="Plätze und Pedale statt Fahrhebel, übernommen von der Grundbauart Tatra. Im Spiel fährt der Wagen allein, in Potsdam sind Züge aus zwei Wagen üblich."),
}
TYPES |= {
    "KT4D001": dict(source="sporvognsrejser-001", more=("online-kt4d", "wiki-kt4d"), maker="ČKD Tatra", mass=22000, speed=55, power=160, height=3.10, control="resistor",
                    offen=("speed", "height", "length", "width", "standing"), seated=38, standing=61, deadman="pedal", auxiliary=10, jerk=1.6, service=1.3, doors="central",
                    note="Prototyp des KT4D: 22,0 t, 160 kW, 38 gepolsterte Sitzplätze im Wagen 8001, dem späteren 001, Fahr- und Bremssteuerung nach dem PCC-Prinzip mit Teilen von T3D und T4D.",
                    guess="Länge 18,11 m und Breite 2,20 m von der Serie (eine Quelle nennt 18,20 m), Höhe, Höchstgeschwindigkeit, Stehplätze, Pedale und dass der Fahrer alle Türen zugleich öffnet."),
    "46T": dict(source="wiki-forcity", more=("railvolution-46t",), maker="Škoda Transportation", mass=37000, speed=80, power=400, height=3.60, control="inverter",
                offen=("mass", "power", "height", "seated", "standing", "control"), seated=51, standing=100, powered=(0, 2), deadman="lever", auxiliary=35, jerk=1.1, service=1.3,
                note="Škoda 46T: dreiteilig, Länge 28,96 m, Breite 2,30 m, 80 km/h, Einrichtungswagen, 70 % Niederflur, angetriebene Drehgestelle in den beiden Endwagen.",
                guess="Leermasse, Leistung und Plätze, übernommen vom Schwesterfahrzeug 48T, und die Höhe."),
    "47T": dict(source="wiki-cottbus", more=("wiki-forcity",), maker="Škoda Transportation", mass=38000, speed=80, power=400, height=3.60, control="inverter",
                offen=("mass", "speed", "power", "height", "control"), seated=61, standing=97, powered=(0, 2), deadman="lever", auxiliary=35, jerk=1.1, service=1.3,
                note="Škoda 47T: dreiteilig, Länge 28,96 m, Breite 2,40 m, 61 feste Sitzplätze und 158 Fahrgäste, angetriebene Drehgestelle in den beiden Endwagen.",
                guess="Leermasse, Leistung, Höchstgeschwindigkeit und Höhe, abgeleitet vom Schwesterfahrzeug 48T."),
    "TramlinkEF": dict(source="wiki-tramlink", maker="Stadler", mass=55900, speed=70, power=600, height=3.60, control="inverter",
                       offen=("mass", "speed", "power", "height", "length", "seated", "standing", "control"), seated=102, standing=146, deadman="lever", auxiliary=45, service=1.25,
                       note="Tramlink für Erfurt: Einrichtungswagen, rund 42 m lang, Breite 2,30 m, 248 Fahrgäste.",
                       guess="Leermasse, Leistung und Höchstgeschwindigkeit, übernommen vom Potsdamer Tramlink, dazu Höhe, genaue Länge und die Aufteilung in 102 Sitz- und 146 Stehplätze."),
    "Combino5B": dict(source="siemens-erfurt", maker="Siemens", mass=34000, speed=70, power=400, height=3.50, control="inverter",
                      offen=("height", "control", "mass", "seated", "standing"), seated=60, standing=120,
                      deadman="lever", auxiliary=30, service=1.25, powered=(0, 2),
                      note="Herstellerbroschüre S. 11: 31,48 m über Puffer, 2,30 m breit, 1000 mm, 70 km/h, 4 x 100 kW, Achsfolge Bo 2 Bo. Für die fünfteilig gelieferte Baureihe 2000–2005 nennt Siemens 34 t und 180 Plätze davon 60 Sitze.",
                      guess="Masse und Plätze sind die Herstellerwerte der ursprünglichen Baureihe; aktuelle Werte nach Sanierung sind nicht gesondert belegt. Höhe, Antriebssteuerung, genaue Kopf- und Dachgeometrie, Stromabnehmerlage und Pult sind angenähert. Alleinbetrieb im Spiel."),
    "Combino5A": dict(source="wiki-combino", maker="Siemens", mass=36000, speed=70, power=400, height=3.50, control="inverter",
                      offen=("mass", "speed", "power", "height", "length", "seated", "standing", "control", "width"), seated=60, standing=110, deadman="lever", auxiliary=30, service=1.25,
                      note="Combino Advanced in Erfurt: 29 fünfteilige Einrichtungswagen, gebaut 2002 bis 2005.",
                      guess="Leermasse, Leistung, Höchstgeschwindigkeit, Plätze, Höhe, Breite und die Länge von 31,48 m."),
    "Combino3": dict(source="sporvognsrejser", more=("wiki-combino",), maker="Siemens", mass=23500, speed=70, power=200, height=3.50, control="inverter",
                     offen=("mass", "power", "height", "length", "control"), seated=37, standing=68, deadman="lever", auxiliary=20, service=1.25,
                     note="Combino Classic in Erfurt: dreiteiliger Einrichtungswagen, 20,0 m lang, 2,30 m breit, 70 km/h, 37 Sitz- und 68 Stehplätze, gebaut 2011 bis 2012.",
                     guess="Leermasse, Leistung, Höhe und die Länge von 20,04 m im Modell. Im Spiel fährt der Wagen allein."),
    "Combino3A": dict(source="wiki-combino", maker="Siemens", mass=23500, speed=70, power=200, height=3.50, control="inverter",
                      offen=("mass", "speed", "power", "height", "length", "seated", "standing", "control", "width"), seated=37, standing=68, deadman="lever", auxiliary=20, service=1.25,
                      note="Combino Advanced in Erfurt: zwölf dreiteilige Einrichtungswagen, gebaut 2002 bis 2005.",
                      guess="Leermasse, Leistung, Höchstgeschwindigkeit, Plätze, Höhe, Breite und die Länge von 20,04 m, übernommen vom Combino Classic. Im Spiel fährt der Wagen allein."),
}
COMBINO_DRAWING = ("siemens-combino", "Aus der Seitenansicht in der Broschüre gemessen, Maßstab über die Gesamtlänge von 41,63 m, Genauigkeit etwa 5 cm: Länge der Wagenteile, Lage der Fahrwerke, Türen und des "
                   "Stromabnehmers. Die Lagen sind symmetrisch gerundet.")
# Ordner: Daten eines Fahrgastwagens. drawing: Quelle und Text, wenn Lagen aus einer Zeichnung gemessen sind. numbers: Wagen, die laut Liste vom Dezember 2026 im Linienverkehr und nicht abgestellt sind.
PASSENGER = {
    "mgt6d-brandenburg": dict(model="BRB_DUEWAG_MGT6D", kind="MGT6D", name="Duewag MGT6D", home="Brandenburg an der Havel", years=None, numbers=[*range(100, 106)],
                              sources=["traminfo-brandenburg"], note="sechs Wagen im Linienverkehr, Nummern 100 bis 105, Stand 9. Dezember 2026."),
    "ktnf6-brandenburg": dict(model="BRB_Tatra_KTNF6", kind="KTNF6", name="Tatra KTNF6", home="Brandenburg an der Havel", years=None, numbers=[170, 176, 177, 178, 181, 182, 183, 184, 185],
                              sources=["traminfo-brandenburg"], note="zehn Wagen im Linienverkehr, davon 172 abgestellt, Stand 9. Dezember 2026. Das Modell trägt immer die Nummer 183."),
    "skoda-46t-frankfurt": dict(model="FFO_Skoda_46T", kind="46T", name="Škoda ForCity Plus 46T", home="Frankfurt (Oder)", years={"from": "2024", "to": "2025"}, numbers=[*range(311, 324)],
                                sources=["railvolution-46t", "wiki-frankfurt"], note="13 Wagen, Nummern 311 bis 323, im Fahrgastbetrieb seit Juni 2025. Eine Wagenparkliste vom 31.12.2025 führt sie noch nicht auf."),
    "skoda-47t-cottbus": dict(model="CB_Skoda_47T", kind="47T", name="Škoda ForCity Plus 47T", home="Cottbus", years={"from": "2024", "to": "2026"}, numbers=[*range(1, 21)],
                              sources=["traminfo-cottbus", "wiki-cottbus"], note="22 Wagen, Nummern 1 bis 22, davon 21 und 22 noch ohne Einsatz, zwei weitere ohne Nummernangabe abgestellt, Stand 9. Dezember 2026."),
    "ktnf6-cottbus": dict(model="CB_Tatra_KTNF6", kind="KTNF6", name="Tatra KTNF6", home="Cottbus", years=None,
                          numbers=[109, 129, 130, 133, 134, 135, 136, 138, 140, 141, 143, 145, 146, 148, 149, 168, 169, 170],
                          sources=["traminfo-cottbus"], note="19 Wagen im Linienverkehr, davon 147 abgestellt, Stand 9. Dezember 2026. Das Modell trägt immer die Nummer 148, seine Farben sind angenommen."),
    "tramlink-erfurt": dict(model="Erfurt_Stadler_Tramlink", kind="TramlinkEF", name="Stadler Tramlink", home="Erfurt", years={"from": "2021", "to": "2022"}, numbers=[*range(801, 815)],
                            sources=["traminfo-erfurt", "wiki-tramlink"], note="siebenteilig, Nummern 801 bis 814, einer davon abgestellt, 815 noch ohne Einsatz, Stand Dezember 2026."),
    "combino-basic-erfurt": dict(model="Erfurt_Combino_Basic_5Teilig", kind="Combino5B", name="Siemens Combino Basic", home="Erfurt",
                                 years={"from": "2000", "to": "2000"}, numbers=[*range(621, 627)],
                                 sources=["bahn-erfurt-basic", "traminfo-erfurt"], note="Fünfteilig, Serie 621 bis 627, derzeit sechs im Einsatz; 627 laut Wagenpark abgestellt zur HU. Die 2000er Serie erhielt 2008 LED-Anzeigen. Modell nach der rot-weißen Ausführung, ohne Werbefolien."),
    "combino-advanced-erfurt": dict(model="Erfurt_Combino_Advanced_5Teilig", kind="Combino5A", name="Siemens Combino Advanced", home="Erfurt", years={"from": "2002", "to": "2005"},
                                    numbers=[n for n in range(628, 657) if n != 636], sources=["traminfo-erfurt", "wiki-combino"], note="fünfteilig, Nummern 628 bis 656, davon 636 abgestellt, Stand Dezember 2026."),
    "combino-advanced3-erfurt": dict(model="Erfurt_Combino_Advanced_3Teilig", kind="Combino3A", unit="combino-advanced3-erfurt", name="Siemens Combino Advanced dreiteilig", home="Erfurt", years={"from": "2002", "to": "2005"},
                                     numbers=[*range(701, 713)], sources=["traminfo-erfurt", "bahn-erfurt-advanced3"], note="dreiteilig, Nummern 701 bis 712, laut tram-info.de keiner abgestellt, Stand Dezember 2026."),
    "combino-classic-erfurt": dict(model="Erfurt_Combino_Classic_3Teilig", kind="Combino3", unit="combino-classic-erfurt", name="Siemens Combino Classic", home="Erfurt", years={"from": "2011", "to": "2012"}, numbers=[*range(713, 725)],
                                   sources=["traminfo-erfurt", "wiki-combino"], note="dreiteilig, Nummern 713 bis 724, Stand Dezember 2026."),
    # Doppeltraktion: units gekuppelte Wagen derselben Bauart. Keine eigenen Wagennummern, sonst zählte die Zuteilung dieselben Wagen doppelt.
    "combino-advanced3-doppel-erfurt": dict(model="Erfurt_Combino_Advanced_Doppeltraktion", kind="Combino3A", units=2, unit="combino-advanced3-erfurt", name="Siemens Combino Advanced Doppeltraktion", home="Erfurt",
                                            years={"from": "2002", "to": "2005"}, numbers=[], sources=["traminfo-erfurt", "bahn-erfurt-advanced3"],
                                            note="zwei dreiteilige Wagen der Reihe 701 bis 712, mit Scharfenbergkupplung verbunden."),
    "combino-classic-doppel-erfurt": dict(model="Erfurt_Combino_Classic_Doppeltraktion", kind="Combino3", units=2, unit="combino-classic-erfurt", name="Siemens Combino Classic Doppeltraktion", home="Erfurt",
                                          years={"from": "2011", "to": "2012"}, numbers=[], sources=["traminfo-erfurt", "wiki-combino"],
                                          note="zwei dreiteilige Wagen der Reihe 713 bis 724, mit Scharfenbergkupplung verbunden."),
    "combino-potsdam": dict(model="Potsdam_Combino_5Teilig", kind="Combino5", name="Siemens Combino", home="Potsdam", years={"from": "1998", "to": "1999"}, numbers=[*range(401, 409)],
                            sources=["traminfo-potsdam"], note="Wagen 401 bis 408, Stand 13. Dezember 2026. Die Wagen 409 bis 416 sind verlängert, siehe Combino XL.", drawing=COMBINO_DRAWING),
    "combino-xl-potsdam": dict(model="Potsdam_Combino_XL", kind="Combino7", name="Siemens Combino XL", home="Potsdam", years={"from": "2000", "to": "2001"}, numbers=[*range(409, 417)],
                               sources=["traminfo-potsdam"], note="Wagen 409 bis 416, gebaut 2000 bis 2001, 2017 bis 2018 um zwei Wagenteile verlängert, siebenteilig und achtachsig, Stand 13. Dezember 2026.",
                               drawing=COMBINO_DRAWING),
    "variobahn-potsdam": dict(model="Potsdam_Stadler_Variobahn", kind="Variobahn", name="Stadler Variobahn", home="Potsdam", years={"from": "2011", "to": "2014"}, numbers=[*range(421, 439)],
                              sources=["traminfo-potsdam"], note="18 Wagen im Linienverkehr, Nummern 421 bis 438, Stand 13. Dezember 2026.",
                              tone=(3985, "video-variobahn-435", "Videoaufnahme der Variobahn 435 an einer Haltestelle in Potsdam", "2026-12-27",
                                    "Umrichterton gemessen: 4020 Hz beim Näherkommen, 3950 Hz beim Entfernen, ohne Dopplereffekt rund 3985 Hz.")),
    "kt4d-001-potsdam": dict(model="Potsdam_Tatra_KT4D_001", kind="KT4D001", name="Tatra KT4D Prototyp 001", home="Potsdam", years={"from": "1972", "to": "1972"}, numbers=[1], special=True,
                             sources=["online-kt4d", "historische-potsdam", "sporvognsrejser-001"],
                             note="Wagen 001, 1972 in Prag gebaut, ab Dezember 1974 in Potsdam, bis 1989 im Linienverkehr, 1998 bis 2001 restauriert, heute historischer Wagen für Sonderfahrten. "
                                  "Nur für Potsdam, nicht als Gast in anderen Städten."),
    "kt4dm-potsdam": dict(model="Potsdam_Tatra_KT4DM_Solo", kind="KT4DM", name="Tatra KT4DM", home="Potsdam", years=None, numbers=[148, 149, 152, 153, 156, 157, 159, 161, 248, 249, 251, 252, 253, 256],
                          sources=["traminfo-potsdam", "wiki-potsdam"],
                          note="18 Wagen, davon 151, 154, 254 und 255 abgestellt, Stand 13. Dezember 2026. Die Wagenparkliste nennt sie KT4DC und KT4DCG. Das Modell trägt immer die Nummer 161."),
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
    "atw-potsdam-301": ("ATW_Potsdam_301", "KT4D", "KT4DMF Tw 301", "1987", "Potsdam", "301", "Fahrschule und Beobachtung der Fahrleitung",
                        ["driver_training", "wire_inspection"], ["traminfo-potsdam", "tram2000-potsdam"],
                        "1990 aus Tw 067 umgebaut, seit 2023 im Eisenbahnmuseum Weimar. Er steht deshalb in keinem Stadtpaket mit Stand 2026. Form und Lage der Kanzel sind angenommen."),
    "atw-potsdam-303": ("ATW_Potsdam_303", "SPF60", "Windhoff SPF60 Tw 303", "1997", "Potsdam", "303", "Schienenpflege- und Schleifwagen",
                        ["rail_grinding", "snow_clearing"], ["traminfo-potsdam", "wiki-potsdam", "tram2000-potsdam"], "Orange, vierachsig, Fahrerstand an beiden Enden."),
    "atw-potsdam-400": ("ATW_Potsdam_400", "Combino", "Combino-Prototyp Tw 400", "1996", "Potsdam", "400", "Fahrschule und Beobachtung der Fahrleitung",
                        ["driver_training", "wire_inspection", "snow_clearing"], ["traminfo-potsdam", "wiki-potsdam", "tram2000-potsdam"], "Weiß-grün, seit März 2026 Arbeitswagen."),
    "atw-erfurt-1": ("ATW_Erfurt_1", "KT4D", "KT4D-C Tw 1", "1979", "Erfurt", "1", "Mess-, Fahrschul- und Schmierwagen",
                     ["rail_lubrication", "wire_deicing", "snow_clearing", "driver_training"], ["bahn-erfurt", "wiki-erfurt"],
                     "Rot-weiß, mit Schienenschmieranlage, Enteisungsbügel und Vorrichtung für einen Schneepflug, bis 2010 Arbeitswagen 430."),
    "atw-erfurt-2": ("ATW_Erfurt_2", "T2D", "T2D Tw 2", None, "Erfurt", "2", "Werkstattwagen mit Schneepflug und Schienenschmieranlage",
                     ["snow_clearing", "rail_lubrication", "service_run"], ["bahn-erfurt", "wiki-erfurt"],
                     "Orange, ex Halle 827, seit 1989 ex Erfurt 140. Die Liste nennt Baujahr 1976, die Bauart wurde aber nur bis 1968 gebaut, deshalb bleibt es offen."),
    "atw-erfurt-4": ("ATW_Erfurt_4", "KT4D", "KT4D Tw 4", "1987", "Erfurt", "4", "Mess-, Fahrschul-, Schienenreinigungs- und Schmierwagen",
                     ["rail_lubrication", "driver_training", "service_run"], ["wiki-erfurt"],
                     "Bis 2014 Sonderfahrtswagen 520, von 2014 bis 2022 umgebaut. Lackierung und Zubehör sind angenommen."),
}


# Anbaugeräte: Nummer, Quelle und Anmerkung. Sichtbar nur bei den genannten Aufgaben.
ATTACHMENTS = {folder: [{"id": "schneepflug-312", "kind": "snowplow", "fleet_number": "312", "end": "front", "tasks": ["snow_clearing"]}] for folder in ("atw-potsdam-303", "atw-potsdam-400")}
ATTACHMENT_NOTE = ("tram2000-potsdam", "Anbau-Schneepflug 312, 1992 bei der BVG gebaut, meist am Schleifwagen 303 oder am Combino-Prototyp 400. Die Seite trägt den Stand 2009 bis 2019, ob der Pflug noch da ist, "
                   "ist nicht belegt. Form und Lage im Spiel sind angenommen.")
# Störungen, die jede Bauart treffen können. Häufigkeit und Auswahl sind Spielregel.
FAILURES = ["door-jam", "door-sensor", "sand-empty", "headlight-out", "indicator-out", "bell-out", "wiper-out", "battery-weak", "motor-out", "brake-weak",
            "flat-wheel", "pantograph-worn", "deadman-out", "converter-out"]
# Wagen mit Lichtleisten an den Türen, nach Angabe eines Fahrgasts. Lage und Form sind angenommen.
DOOR_LIGHTS = {"skoda-46t-frankfurt", "skoda-47t-cottbus", "tramlink-erfurt"}


# Wagen mit dem Pult der Erfurter Combinos. Belegt ist es für die Wagen 703 und 724, bei den übrigen Bauarten angenommen.
ERFURT_DESK = {"combino-basic-erfurt", "combino-advanced-erfurt", "combino-advanced3-erfurt", "combino-classic-erfurt", "combino-advanced3-doppel-erfurt", "combino-classic-doppel-erfurt"}
# Fotos, aus denen Farben und Front des Modells stammen: Kennung, Titel, Seite, Aufnahmetag, abgerufen am 2. Januar 2027. Die Fotos liegen nicht im Repository.
FORCITY_SIDE = ("transphoto-47t-seite", "Cottbus, Škoda 47T Nr. 1 und 2 gekuppelt, Seitenansicht", "https://transphoto.org/photo/2068283/", "2025-01-29")
LOOK_PHOTOS = {
    "skoda-46t-frankfurt": [("transphoto-46t", "Frankfurt (Oder), Škoda 46T Nr. 313 und 314 im Betriebshof Neuberesinchen", "https://transphoto.org/photo/2143033/", None), FORCITY_SIDE],
    "skoda-47t-cottbus": [("transphoto-47t", "Cottbus, Škoda 47T Nr. 1", "https://transphoto.org/photo/1958172/", "2024-06-06"), FORCITY_SIDE],
    "skoda-48t": [("transphoto-48t", "Brandenburg an der Havel, Škoda 48T Nr. 110", "https://transphoto.org/photo/2162324/", "2025-08-15"), FORCITY_SIDE],
}
LOOK_NOTE = ("Farben, Eckpfosten, Zielfeld, Maske, Lampen und Form der Front nach Fotos. Die Höhen und Tiefen sind aus der Seitenansicht des 47T ausgemessen, Maßstab ist eine "
             "angenommene Dachkante von 3,20 m. Die Farbwerte sind geschätzt. Im Modell steht die Nummer {}, das Spiel setzt die des Wagens ein.")
# Fotos, nach denen die Wagennummern am Modell sitzen: Kennung, Wagen auf dem Bild, Seite, Aufnahme. Abgerufen am 2. Januar 2027, nicht im Repository.
NUMBER_PHOTOS = {
    "combino-basic-erfurt": [("624", "2164186")], "combino-advanced-erfurt": [("645", "1923184"), ("648", "2341846")], "combino-advanced3-erfurt": [("701", "2293552")],
    "combino-classic-erfurt": [("718", "2326465"), ("724", "2269204")], "combino-advanced3-doppel-erfurt": [("701", "2293552")], "combino-classic-doppel-erfurt": [("718", "2326465"), ("724", "2269204")],
    "tramlink-erfurt": [("805", "2302535")], "combino-potsdam": [("404", "2039840")], "combino-xl-potsdam": [("412", "1944933"), ("414", "2201620")],
    "variobahn-potsdam": [("425", "2201615")], "tramlink-potsdam": [("441", "2223941")], "mgt6d-brandenburg": [("103", "2300016")],
}
# Bedienelemente des Aufrüstens, siehe _desk(). Die Vorlage bringt sie mit, Arbeitswagen haben sie nicht.
PREPARE = {"deadman", "battery", "cab-key", "door-front", "interior-light", "fault"}


def _desk(cab, t, meta):
    """Fahrerstand eines Fahrgastwagens: Schalter des Aufrüstens, neue Lampen und bei Tatra Pedale statt Hebel."""
    cab["format_version"] = "1.6.0" if "desk" in cab else "1.5.0"
    slide, turn = ({"kind": "slide", "axis": "y", "min": 0, "max": -0.004}, {"kind": "rotate", "axis": "x", "min": -20, "max": 20})
    row = lambda name, function, element, motion, back, touch, keys: {
        "id": name, "function": function, "element": element, "node": f"Pult/{name}", "motion": motion, "positions": [], "returns_to": back,
        "mapping": [[0, 0], [1, 1]], "touch": touch, "keys": keys, "meta": meta}
    at = lambda widget, zone, order: {"widget": widget, "zone": zone, "order": order}
    controls = cab["controls"] = [c for c in cab["controls"] if c["function"] not in PREPARE]
    cab["instruments"] = [i for i in cab["instruments"] if i["function"] not in PREPARE]
    if t["deadman"] == "pedal":
        tread = {"kind": "rotate", "axis": "x", "min": 0, "max": -22}
        controls[0:1] = [row("fahrpedal", "drive", "pedal", tread, 0, at("slider_vertical", "right", 0), {"increase": "W"}),
                         row("bremspedal", "brake", "pedal", tread, 0, at("slider_vertical", "right", 2), {"increase": "S"})]
        for control in controls:
            if control["function"] == "bell":        # bei Tatra ein Taster am Pult
                control["element"] = "button"
    controls += [row("totmann", "deadman", "pedal", {"kind": "rotate", "axis": "x", "min": 0, "max": -12}, 0, at("hold_button", "left", 4), {"press": "Q"}),
                 row("batterie", "battery", "switch", turn, None, at("toggle", "bottom", 8), {"press": "B"}),
                 row("schluessel", "cab-key", "rotary", {"kind": "rotate", "axis": "y", "min": 0, "max": 80}, None, at("toggle", "bottom", 9), {"press": "J"}),
                 row("tuer-vorn", "door-front", "button", slide, 0, at("button", "bottom", 10), {"press": "V"}),
                 row("innenlicht", "interior-light", "switch", turn, None, at("toggle", "bottom", 11), {"press": "O"})]
    cab["instruments"] += [{"id": f"m-{name}", "function": function, "element": element, "node": f"Pult/m-{name}", "range": None, "unit": unit, "meta": meta}
                           for name, function, element, unit in (("totmann", "deadman", "lamp", None), ("batterie", "battery", "digital", "V"), ("stoerung", "fault", "lamp", None))]


def _erfurt_desk(cab, photos):
    """Pult nach den Fotos der Wagen 703 und 724: andere Bauteile, Tacho bis 100 km/h und nur die Anzeigen, die es dort gibt. Gebaut in tools/godot/combino_erfurt_cab.gd."""
    cab["format_version"], cab["desk"] = "1.14.0", "combino_erfurt"
    cab["eye"] = {"position_m": [1.38, 0.0, 1.95], "yaw_limit_deg": 120, "pitch_limit_deg": 60, "pitch_deg": -16}
    turn = {"kind": "rotate", "axis": "y", "min": 0, "max": 60}
    for control in cab["controls"]:
        function = control["function"]
        if function in ("bell", "parking-brake"):        # Tasten am Pult
            control["element"], control["motion"] = "button", {"kind": "slide", "axis": "y", "min": 0, "max": -0.002}
        elif function in ("pantograph", "battery", "headlight", "interior-light", "indicator-left", "indicator-right"):
            control["element"], control["motion"] = "rotary", {**turn, "max": {"indicator-left": 45, "indicator-right": -45}.get(function, 60)}
            if function == "indicator-right":            # derselbe Griff wie links
                control["node"] = "Pult/blinker-links/blinker-rechts"
        elif control["element"] == "button":
            control["motion"] = {**control["motion"], "max": -0.012 if function == "emergency-brake" else -0.002}
        if function in ("drive-brake", "reverser", "emergency-brake", "doors-release", "doors-close", "door-front", "bell", "wiper", "indicator-left", "indicator-right", "hazard"):
            control["meta"] = photos
    lamp = lambda name, function: {"id": f"m-{name}", "function": function, "element": "lamp", "node": f"Pult/m-{name}", "range": None, "unit": None, "meta": cab["meta"]}
    dial = next(i for i in cab["instruments"] if i["element"] == "needle")
    cab["instruments"] = [{**dial, "range": [0, 100], "sweep_deg": [-105, 105], "meta": photos},
                          {"id": "uhr", "function": "time", "element": "digital", "node": "Pult/uhr", "range": None, "unit": None, "meta": photos},
                          {"id": "bordnetz", "function": "battery", "element": "digital", "node": "Pult/bordnetz", "range": [0, 32], "unit": None, "meta": cab["meta"]},
                          *(lamp(*row) for row in (("tueren", "doors-closed"), ("freigabe", "doors-released"), ("blinker", "indicator"), ("warnblinker", "hazard"), ("federspeicher", "parking-brake"),
                                                   ("stoerung", "fault"), ("sand", "sanding"), ("haltebremse", "stop-brake"), ("schlupf", "wheel-slip"), ("totmann", "deadman")))]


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


def _brakes(mass, top, meta, full=0):
    """Bremsen wie bei den übrigen Fahrzeugen des Projekts, mit der Masse skaliert. Erfüllt die Bremswege der BOStrab Anlage 2."""
    k = max(mass / 55900, full / 74350)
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


def _coupled(t, units):
    """Werte eines Zuges aus gleichen gekuppelten Wagen: Massen, Leistung und Plätze addieren sich."""
    total = {key: t[key] * units for key in ("mass", "power", "seated", "standing", "auxiliary")}
    return {**t, **total, "offen": (*t["offen"], "mass", "power", "length", "seated", "standing"), "note": f"Je Wagen: {t['note'].replace(' Im Spiel fährt der Wagen allein.', '')}",
            "guess": f"{t['guess'].replace(' Im Spiel fährt der Wagen allein.', '')} Masse, Leistung und Plätze sind die Werte von {units} Wagen zusammen. Länge der Kupplung, "
                     "gleichzeitig gehobene Stromabnehmer und die gemeinsame Steuerung aller Wagen vom vorderen Fahrerstand aus sind angenommen."}


def look(folder, key, number):
    """Nachweise für Farben und Front nach Fotos: (Quellen, Herkunftsangabe)."""
    photos = [{"id": f"src-{i}", "kind": "web", "title": title, "publisher": "transphoto.org", "reference": link, "license_id": "lic-fakten", "source_date": day,
               "retrieved_on": "2027-01-02", "crs": None} for i, title, link, day in LOOK_PHOTOS[folder]]
    return photos, {"id": f"mt-{key}-aussehen", "source_ids": [photo["id"] for photo in photos], "evidence": "derived", "captured_on": "2027-01-02", "valid_from": None, "valid_to": None,
                    "quality": 4, "workflow": "raw", "note": LOOK_NOTE.format(number)}


def numbers(folder, key):
    """Nachweise für die Lage der Wagennummern."""
    photos = [{"id": f"src-nummer-{number}", "kind": "web", "title": f"{PASSENGER.get(folder, {}).get('home', 'Potsdam')}, Wagen {number}", "publisher": "transphoto.org",
               "reference": f"https://transphoto.org/photo/{photo}/", "license_id": "lic-fakten", "source_date": None, "retrieved_on": "2027-01-02", "crs": None} for number, photo in NUMBER_PHOTOS[folder]]
    return photos, {"id": f"mt-{key}-nummernlage", "source_ids": [photo["id"] for photo in photos], "evidence": "derived", "captured_on": "2027-01-02", "valid_from": None, "valid_to": None,
                    "quality": 4, "workflow": "raw", "note": "Platz, Farbe und Größe der Wagennummer nach Fotos geschätzt, auf die übrigen Wagen der Bauart übertragen. Schriftart angenähert."}


def refresh(out, name, photos, meta, exports=None):
    """Nachweise in einem von Hand gepflegten Ordner erneuern, auf Wunsch auch das Modell."""
    provenance = json.loads((out / "provenance.json").read_text(encoding="utf-8"))
    provenance["sources"] = [s for s in provenance["sources"] if s["id"] not in meta["source_ids"]] + photos
    provenance["metas"] = [m for m in provenance["metas"] if m["id"] != meta["id"]] + [meta]
    (out / "provenance.json").write_text(json.dumps(provenance, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    shutil.copyfile(exports / f"{name}.glb", out / "model.glb")


def template(exports):
    """Der 48T ist die Vorlage: Daten und Nachweise stehen von Hand in seinem Ordner, von hier kommen nur das Modell und die Nachweise zu seinem Aussehen."""
    out = ROOT / "vehicles-src" / "skoda-48t"
    refresh(out, "BRB_Skoda_48T", *look("skoda-48t", "48t", "110"), exports)


def write(folder, exports):
    guest = PASSENGER.get(folder)
    if guest:
        model, kind, name, home, sources, note = (guest[k] for k in ("model", "kind", "name", "home", "sources", "note"))
    else:
        model, kind, name, year, home, number, use, tasks, sources, note = CARS[folder]
    t = TYPES[kind]
    units = guest.get("units", 1) if guest else 1
    if units > 1:
        t = _coupled(t, units)
    parts = _read(exports / f"{model}_config.txt")
    car = parts["Fahrzeug"]
    key = folder.removeprefix("atw-").replace("-", "")
    fleet, build, assumed, unknown = (f"mt-{key}-{x}" for x in ("wagenpark", "bauart", "angenommen", "unbekannt"))
    num = lambda value, meta: {"value": value, "meta": meta}
    drawn = f"mt-{key}-zeichnung" if guest and "drawing" in guest else assumed
    fact = lambda field: assumed if field in t["offen"] else build
    letters = "abcdefgh"
    wagons = [p for n, p in parts.items() if re.fullmatch(r"Wagon_\d+", n)]
    body_of = {f"Wagon_{i + 1:02d}": letters[i] for i in range(len(wagons))}
    length = car["laenge_m"]
    # Gekuppelte Wagen: Der Kasten reicht im Profil bis zur Kuppelebene, sonst wäre die Kette der Kästen dort unterbrochen.
    per_unit, gap = len(wagons) // units, car["kuppelabstand_m"] / 2
    for i, w in enumerate(wagons):
        w["modul_laenge_m"] += gap * ((i % per_unit == 0 and i > 0) + (i % per_unit == per_unit - 1 and i < len(wagons) - 1))
    bogies = [p for n, p in parts.items() if re.fullmatch(r"Bogie_\d+", n)]
    carried = {b["wagen"] for b in bogies}
    # Ein Kasten ohne Fahrwerk hängt zur Hälfte an jedem Nachbarn.
    load = {}
    for i, w in enumerate(wagons):
        share = w["modul_laenge_m"] / length
        own = f"Wagon_{i + 1:02d}"
        for target in [own] if own in carried else [f"Wagon_{i:02d}", f"Wagon_{i + 2:02d}"]:
            load[target] = load.get(target, 0) + (share if own in carried else share / 2)
    bodies = [{"id": letters[i], "length_m": num(round(w["modul_laenge_m"], 4), drawn if len(wagons) > 2 else fact("length")),
               "mass_share": round(w["modul_laenge_m"] / length, 4)} for i, w in enumerate(wagons)]
    bodies[-1]["mass_share"] = round(1 - sum(b["mass_share"] for b in bodies[:-1]), 4)
    many = {w: sum(b["wagen"] == w for b in bogies) for w in carried}
    axles = [{"id": f"d{i + 1}", "body_id": body_of[b["wagen"]], "offset_m": num(round(b["offset_m"], 4), drawn), "wheelbase_m": num(b["achsstand_m"], drawn if drawn != assumed else fact("length")),
              "wheel_diameter_mm": num(round(b["raddurchmesser_m"] * 1000), build if kind in ("T57", "T2D") else assumed), "powered": i in t["powered"] if "powered" in t else b["angetrieben"],
              "load_share": round(load[b["wagen"]] / many[b["wagen"]], 4)} for i, b in enumerate(bogies)]
    axles[-1]["load_share"] = round(1 - sum(b["load_share"] for b in axles[:-1]), 4)
    hung = [f"Wagon_{i + 1:02d}" not in carried for i in range(len(wagons))]
    joints = [{"id": f"g{i + 1}", "front_body_id": letters[i], "rear_body_id": letters[i + 1], "kind": "coupler" if (i + 1) % per_unit == 0 else "suspended" if hung[i] or hung[i + 1] else "pivot",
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
                      "offset_m": num(round(half - found[0]["tuermitte_godot"][2], 3), drawn),
                      "width_m": num(round(sum(p["blattbreite_m"] for p in found) + (0.012 if len(found) == 1 else 0.0), 3), assumed)})
        door_nodes[f"t{i + 1}"] = [f"{node(wagon)}/TuerT{i + 1}{'AB'[k]}" for k in range(len(found))]
    bars = [p for n, p in parts.items() if n.startswith("Pantograph_Base")]
    ends = {end: [node(w) for w in body_of if any(n.startswith(light) and p["wagen"] == w for n, p in parts.items())]
            for end, light in (("headlights", "Light_Front"), ("taillights", "Light_Rear"), ("brakelights", "Light_Brake"),
                               ("indicators_left", "Light_Blinker_L"), ("indicators_right", "Light_Blinker_R"))}
    names = {"headlights": "Scheinwerfer", "taillights": "Schlusslicht", "brakelights": "Bremslicht", "indicators_left": "BlinkerLinks", "indicators_right": "BlinkerRechts"}
    tail = [""] if len(bars) == 1 else [str(i + 1) for i in range(len(bars))]
    plates = [[f"{node(p['wagen'])}/Wagennummer{'AB'[i] if len(found) > 1 else ''}_{p['nummer']}" for i, p in enumerate(found)] for found in
              ([p for n, p in parts.items() if re.fullmatch(r"Nummer_\d+", n) and p["zug"] == unit] for unit in range(units)) if found]
    visual = {"scene": f"vehicles/vh-{folder}/model.scn", "body_nodes": {letters[i]: node(f"Wagon_{i + 1:02d}") for i in range(len(wagons))},
              "bogie_nodes": {a["id"]: "Drehgestell" + a["id"].upper() for a in axles},
              "part_nodes": {"doors": door_nodes, "wheelsets": {a["id"]: [f"Drehgestell{a['id'].upper()}/Achse{k + 1}" for k in range(b["achsen"])] for a, b in zip(axles, bogies)},
                             "pantographs": [[f"{node(p['wagen'])}/{part}{x}" for part in ("Unterarm", "Oberarm", "Wippe")] for p, x in zip(bars, tail)],
                             **({"fleet_numbers": plates} if plates else {}),
                             **({"door_lights": {d: [f"{path}/Leuchte" for path in paths] for d, paths in door_nodes.items()}} if folder in DOOR_LIGHTS else {}),
                             **{end: [f"{n}/{names[end]}" for n in found] for end, found in ends.items()}}}
    if not doors:
        visual["part_nodes"].pop("doors")
    drag = t["mass"] / 55900
    vehicle = {
        "format": "tramverse.vehicle", "format_version": "1.9.0" if folder in ATTACHMENTS else "1.13.0" if guest and "unit" in guest else "1.12.0" if guest and guest.get("special") else "1.7.0", "id": f"vh-{folder}", "type_name": f"{name} (Platzhalter)", "manufacturer": t["maker"],
        "build_years": guest["years"] if guest else {"from": year, "to": year} if year else None,
        "reconstruction": {"level": 5, "license_id": "lic-projekt", "rights_holder": None, "permission_reference": None, "meta": assumed},
        "gauge_mm": num(car["spurweite_mm"], fleet), "length_m": num(length, fact("length")), "width_m": num(car["breite_m"], fact("width")),
        "height_m": num(t["height"], fact("height")), "mass_empty_kg": num(t["mass"], fact("mass")), "mass_max_kg": num(t["mass"] + (75 * (t["seated"] + t["standing"]) if guest else 2000), assumed),
        "rotating_mass_factor": num(1.1, assumed), "capacity": {"seated": num(t["seated"], fact("seated")), "standing": num(t["standing"], fact("standing"))} if guest else {"seated": num(0, assumed), "standing": num(0, assumed)}, "max_speed_kmh": num(t["speed"], fact("speed")),
        **({"operation": {"deadman": t["deadman"], "doors": t.get("doors", "request"), "failures": FAILURES, **({"assignment": "special"} if guest.get("special") else {}), **({"fleet_numbers": {"value": guest["numbers"], "meta": fleet}} if guest["numbers"] else {}),
                         **({"converter_tone_hz": num(guest["tone"][0], f"mt-{key}-umrichter")} if "tone" in guest else {}), "meta": assumed}} if guest else
           {"work": {"fleet_number": number, "home": home, "designation": use, "tasks": tasks, "meta": fleet,
                      **({"attachments": [{**a, "meta": f"mt-{key}-anbau"} for a in ATTACHMENTS[folder]]} if folder in ATTACHMENTS else {})}}),
        **({"coupling": {"unit": f"vh-{guest['unit']}", "count": units}} if guest and "unit" in guest else {}),
        "bodies": bodies, "bogies": axles, "joints": joints,
        "traction": {"control": t["control"], "power_continuous_kw": num(t["power"], fact("power")),
                     "effort": {"points": _effort(t["mass"], t["power"], t["speed"]), "meta": assumed}, "auxiliary_kw": num(t.get("auxiliary", 10), assumed)},
        "brakes": _brakes(t["mass"], t["speed"], assumed, t["mass"] + 75 * (t["seated"] + t["standing"]) if guest else 0),
        "brake_control": {"service_deceleration_mps2": num(t.get("service", 1.2), assumed), "emergency_wheel_deceleration_mps2": num(1.9, assumed), "jerk_mps3": num(t.get("jerk", 1.2), assumed), "door_release_max_kmh": num(3, assumed)},
        "resistance": {"a_n": num(round(3300 * drag), assumed), "b_n_per_kmh": num(round(22 * drag, 1), assumed), "c_n_per_kmh2": num(0.35, assumed), "curve_n_m_per_kg": num(3.5, assumed)},
        "pantographs": [{"id": "sa" if len(bars) == 1 else f"sa{i + 1}", "offset_m": num(round(p["offset_m"], 3), drawn), "working_height_min_m": num(4.0, assumed), "working_height_max_m": num(6.2, assumed)} for i, p in enumerate(bars)],
        "doors": doors, "cabs": [{"cab_id": f"cb-{folder}-a", "position": "front"}], "visual": visual, "meta": fleet}
    cab = json.loads(CAB.read_text(encoding="utf-8").replace("mt-48t-angenommen", assumed).replace("skoda-48t", folder))
    if kind not in ("46T", "47T"):      # das Pult der ForCity-Plus-Wagen gehört nur dorthin
        cab.pop("desk", None)
    if guest:
        _desk(cab, t, assumed)
        if folder in ERFURT_DESK:
            _erfurt_desk(cab, f"mt-{key}-pult")
    else:
        cab["format_version"] = "1.1.0"
        cab["controls"] = [c for c in cab["controls"] if c["function"] not in PREPARE]
        cab["instruments"] = [i for i in cab["instruments"] if i["function"] not in PREPARE]
    used = [*sources, t["source"], *t.get("more", ())]
    entry = lambda i, src, evidence, quality, text: {"id": i, "source_ids": [f"src-{s}" for s in src], "evidence": evidence, "captured_on": max([DAY, *(LATER.get(s, DAY) for s in src)]), "valid_from": None,
                                                     "valid_to": None, "quality": quality, "workflow": "raw", "note": text}
    licence = lambda i, text: {"id": i, "spdx": None, "name": text, "url": None, "attribution": "", "share_alike": False, "redistribution": "allowed", "commercial_use": "allowed"}
    provenance = {
        "format": "tramverse.provenance", "format_version": "1.1.0", "package_id": "fahrzeugvorlage",
        "licenses": [licence("lic-projekt", "Eigene Projektdaten"),
                     licence("lic-fakten", "Einzelne technische Angaben, eigene Darstellung ohne Übernahme von Texten, Bildern oder Zeichnungen")],
        "sources": [{"id": f"src-{s}", "kind": "web", "title": SOURCES[s][0], "publisher": SOURCES[s][1], "reference": SOURCES[s][2], "license_id": "lic-fakten",
                     "source_date": None, "retrieved_on": LATER.get(s, DAY), "crs": None} for s in dict.fromkeys(used)],
        "metas": [entry(fleet, sources, "single_source", 3, f"{name}, {home}: {note}" if guest else f"{name}, " + (f"Baujahr {year}, " if year else "") + f"{home}: {use}. {note}"),
                  entry(build, [t["source"], *t.get("more", ())], "single_source", 4, t["note"]),
                  entry(assumed, [], "assumed", 5, "Annahme des Projekts, keine Herstellerangabe: Form, Türen, Fensterteilung, Zubehör, Lage von Fahrwerken und Stromabnehmern, "
                        "Kennlinien und Zuladung." + (f" Dazu {t['guess']}" if guest else " Fahrgäste befördert der Wagen im Spiel nicht.")
                        + (" Lichtleisten an den Türen: Farben und Verhalten nach Angabe eines Fahrgasts, Lage und Form angenommen." if folder in DOOR_LIGHTS else "")),
                  entry(unknown, [], "unknown", 5, "Wert nicht gefunden.")]}
    if folder in ERFURT_DESK:
        seen = "Wagen 724" if "classic" in folder else "Wagen 703" if "advanced3" in folder else None
        provenance["sources"] += [{"id": f"src-{s}", "kind": "web", "title": title, "publisher": who, "reference": link, "license_id": "lic-fakten", "source_date": day, "retrieved_on": "2027-01-02", "crs": None}
                                  for s, title, who, link, day in DESK_PHOTOS]
        provenance["metas"].append({**entry(f"mt-{key}-pult", [s for s, *_ in DESK_PHOTOS], "derived" if seen else "assumed", 4 if seen else 5,
                                            (f"Anordnung nach Fotos der Wagen 703 und 724, davon diese Bauart: {seen}. " if seen else "Übertragen vom Pult der Wagen 703 und 724, für diese Bauart liegt kein Foto vor. ")
                                            + "Lage der Platten und Tasten aus beiden Fotos ausgemessen, Maßstab ist ein angenommener Tastenring von 30 mm. Die Fotos liegen nicht im Repository."), "captured_on": "2027-01-02"})
    if folder in NUMBER_PHOTOS:
        photos, meta = numbers(folder, key)
        provenance["sources"] += photos
        provenance["metas"].append(meta)
    if folder in LOOK_PHOTOS:
        photos, meta = look(folder, key, {"skoda-46t-frankfurt": "313", "skoda-47t-cottbus": "1"}[folder])
        provenance["sources"] += photos
        provenance["metas"].append(meta)
    if drawn != assumed:
        provenance["metas"].append(entry(drawn, [guest["drawing"][0]], "derived", 4, guest["drawing"][1]))
    if folder in ATTACHMENTS:
        provenance["metas"].append(entry(f"mt-{key}-anbau", [ATTACHMENT_NOTE[0]], "single_source", 4, ATTACHMENT_NOTE[1]))
    if guest and "tone" in guest:
        _, source, title, day, text = guest["tone"]
        provenance["sources"].append({"id": f"src-{source}", "kind": "photo", "title": title, "publisher": "Tramverse", "reference": "Aufnahme vor Ort, nicht im Repository",
                                      "license_id": "lic-projekt", "source_date": day, "retrieved_on": day, "crs": None})
        provenance["metas"].append({**entry(f"mt-{key}-umrichter", [source], "single_source", 4, text), "captured_on": day})
    out = ROOT / "vehicles-src" / folder
    out.mkdir(parents=True, exist_ok=True)
    for file, data in (("vehicle.json", vehicle), ("cab.json", cab), ("provenance.json", provenance)):
        (out / file).write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    shutil.copyfile(exports / f"{model}.glb", out / "model.glb")


if __name__ == "__main__":
    exports = pathlib.Path(sys.argv[1])
    done = [folder for folder in [*CARS, *PASSENGER] if (exports / f"{(CARS.get(folder) or [PASSENGER.get(folder, {}).get('model')])[0]}.glb").is_file()]
    for folder in done:
        write(folder, exports)
    if (exports / "Potsdam_Stadler_Tramlink.glb").is_file():        # ebenfalls von Hand gepflegt
        refresh(ROOT / "vehicles-src" / "tramlink-potsdam", "Potsdam_Stadler_Tramlink", *numbers("tramlink-potsdam", "tlp"), exports)
        done.append("tramlink-potsdam")
    if (exports / "BRB_Skoda_48T.glb").is_file():
        template(exports)
        done.append("skoda-48t")
    print("geschrieben:", ", ".join(done))
