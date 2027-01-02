# Geodaten-Import

Das Werkzeug liest vorhandene Dateien und schreibt eine Paketquelle nach dem Vertrag des Projekts. Es lädt nichts herunter.

In Brandenburg stammen die Ampelangaben an vier Gleisquerungen (OSM-Knoten 469441593, 1507720622, 4386029567, 4386029568) aus einem erweiterten Export mit Datenstand 28.12.2026. Straßenbahnsignale nennt auch er keine.

## Bahnsteige

Nennt OSM eine Bahnsteigfläche oder -kante neben dem Gleis, gelten Lage, Seite und Länge von dort. Erfurt liest sie aus `data/erfurt/osm/bahnsteige.osm.json` (OpenStreetMap, ODbL 1.0, Datenstand 28.12.2026, 197 Bahnsteig-Ways; die Steignummer am Namen ist entfernt). Welche Fläche zu welchem Haltepunkt gehört, steht dort als `tramverse:halte` und stammt aus einer gelieferten Zuordnung, ebenso fünf Flächen ohne Knotenkennungen in OSM-Form. Ohne Angabe ist der Bahnsteig angenommen: Er endet am Halt, reicht notfalls ins Gleis davor und ist je Stadt so lang wie `platform_length_m` (Erfurt und Potsdam 45 m, sonst 32 m), passend zum längsten Wagen. Liegt eine angenommene Spanne auf einem anderen Gleis, sucht der Import vor der Fahrplanerzeugung eine gleich lange, durchgehende und mindestens 1,5 m breite Modellspanne auf demselben Segment. Der ursprüngliche Haltepunkt bleibt darin, die angenommene Wagenfront kann um höchstens 35 m verschoben werden. Die Herkunft bleibt assumed; genaue Kanten und gemessene nutzbare Längen werden nicht verändert. Findet der Import keinen brauchbaren Platz, meldet er die Stelle zur Prüfung. Für Gleisbetten und Geländeraster werden zusätzlich in tatsächlicher Spurweite dichte Schienenkopfpunkte ausgewertet. Die Höhe von 24 cm am Urbicher Kreuz ist angenommen, der EVAG-Niederflurplan nennt dort 24 und 25 cm.

`platform_span_overrides` erweitert ausschließlich angenommene, belegte Modellflächen auf demselben Segment. Die Angabe enthält Bahnsteig-ID, Segment, Meteranfang/-ende, Breite, Quelle und `evidence: assumed`. Der Stopppunkt sowie unbekannte vermessene Nutzlänge und Höhe bleiben unverändert. Der Import prüft die freie Fläche und schreibt `review/platform-span-overrides.json`. Fontanestraße: nach LGB-DOP und VBBr „8 vor Ort“ (Sommer 2015, S. 14) 70,5 bzw. 71 m Modelllänge; `candidate_berths_m` sind geometrische Prüfkandidaten, keine aktiven Haltepositionen oder implementierte Anschlusssteuerung.

## Boden am Gleis

Mit `street_track_surface` (Brandenburg: `concrete`) bekommt ein Gleis ohne Belagangabe diesen Belag, wenn eine Straßenachse höchstens 3,5 m daneben parallel läuft. Betonbettung zeigt Fugen im Plattenmaß 1,2 m. Mit `platform_back: paving` liegt ab 1,5 m hinter der Bahnsteigkante Kopfsteinpflaster. Beides ist angenommen, Anlass war ein Video aus Brandenburg. `paved_areas` setzt an gesehenen Stellen den Belag im Umkreis, zuerst am Gleisdreieck an der Jacobstraße.

## Gleishöhen nebeneinander

Jeder Gleisabschnitt folgt für sich dem Geländemodell. Liegen zwei Gleise so nah, dass sich ihre Schotterbetten überlappen (vor allem an Weichen), übernimmt das kürzere ab 2 m Achsabstand die Höhe des längeren, mit Übergang bis 3,5 m. Sonst verdeckt das höhere Bett die Schienen des tieferen. Brücken bleiben unverändert. Wo ein fester Knoten den Höhenunterschied vorgibt, bleibt ein Rest; dort sinkt das Bett des höheren Gleises unter die Schienenköpfe des tieferen (`add_beds`).

## Rasengleis

`grass_between` nennt je zwei Haltestellen und die Quelle. Der Import begrünt auf dem kürzesten Weg dazwischen jedes Gleis auf eigenem Bahnkörper ohne Belagangabe. Der Belag gilt je Gleisabschnitt, deshalb kann der Rasen über die Haltestellen hinausreichen.

`visual_grass_spans` begrenzt Rasengleis auf einzelne Meterintervalle bei langen Segmenten ohne Belagangabe. Quelle und `evidence: assumed` sind Pflicht, Überschneidungen und ungültige Grenzen werden abgelehnt. Nur die sichtbare Bettung ändert sich, nicht Fahrgraph, Fahrplan, Schienen oder Fahrdraht. Nah- und Fernmodell beachten dieselben Grenzen. Erfurt: TLBG DOP20 RGB/CIR vom 01.05.2024 (CC BY 4.0, Land Thüringen/TLBG), [EVAG-Bauhistorie](https://www.evag-erfurt.de/site/evag/get/documents_E-393310583/evag/documents/Sonstiges/EVAG-Weg-zum-Erfurt-CityTakt-1997-2007.pdf#page=2). Drei Abschnitte je Richtung zwischen Hauptfriedhof und Am Kreuzchen bzw. Richtung Volkenroder Weg; befestigte Querungen ausgespart, Luftbildgrenzen angenommen. Der historische Ringelberg-Nachweis genügt nicht für eine aktuelle Zuordnung. Prüfliste: `review/grass-spans.json`.

## Tempo und Signale ohne Angabe am Gleis

- **Tempo:** Nennt OSM am Gleis keines, gilt das belegte Tempo der Straße, wenn das Gleis auf mindestens 60 % seiner Länge höchstens 4 m neben deren Achse parallel läuft. Der Wert ist als angenommen geführt. Sonst gelten `speed_zones` oder `default_speed_kmh`. Tempotafeln entstehen daraus nicht.
- **Signale:** Aufgestellt wird nur, was OSM als Knoten am Gleis nennt. Überwachungssignale am Bahnübergang und Abfahrsignale stehen dunkel, weil ihre Schaltung nicht belegt ist. `DE-ESO:ne5` und `lf7` stehen als Ne 5 und Lf 7 im Katalog, `DE-ViP:so5a` wird als So 5 geführt. St 25 fehlt, seine Bedeutung ist nicht belegt.

## Stand der Prüfung

Mit echten Daten gelaufen, dargestellt mit einem Software-Renderer:

| Stadt | Umfang | Gleis | Weichen | Haltestellen | Fahrten am Tag |
| --- | --- | --- | --- | --- | --- |
| Brandenburg an der Havel | Linien 1 und 6 ganz | 32,3 km | 93 | 34 | 254 |
| Potsdam | ganzes Netz | 69,2 km | 158 | 69 | 865 |
| Frankfurt (Oder) | Innenstadt | 8,5 km | 17 | 13 | 452 |
| Cottbus | Innenstadt | 13,2 km | 42 | 15 | 563 |
| Erfurt | ganzes Netz | 98,4 km | 209 | 96 | 1281 |

Alle fünf mit OSM-Gleisen und -Straßen, Luftbild DOP20, Geländemodell DGM1, LoD2-Gebäuden und Fahrplan. Paketkoordinaten in Erfurt: EPSG:25832, sonst EPSG:25833.

## Datensätze Brandenburg an der Havel, Frankfurt (Oder), Cottbus, Erfurt

    python tools/osm_gleise.py <export.json> data/<stadt>/osm/netz.osm.json
    python tools/osm_strassen.py <export.json> configs/import/<stadt>-current.json data/<stadt>/osm/strassen.osm.json
    python tools/geodaten.py <stadt> <zwischenspeicher>
    python tools/gtfs_ausschnitt.py <stadt> <gtfs.zip> <datum>
    python tools/tv_import.py run configs/import/<stadt>-current.json --data data/<stadt> --out packages-src/<stadt>-current

| Eingabe | Herkunft | Lizenz |
|---|---|---|
| `osm/netz.osm.json`, `osm/strassen.osm.json` | OpenStreetMap, Exporte aus overpass-turbo.eu, Datenstand 26.12.2026 | ODbL 1.0 |
| `luftbild/*.jpg`, `gelaende/*.zip`, `gebaeude/*.zip` | DOP20, DGM1 und LoD2 der LGB, in Erfurt der GDI-Th. `tools/geodaten.py` lädt die amtlichen Kacheln und schneidet sie auf den Streifen am Gleis zu. Kacheln, die mehr als 30 m vom Gleis entfernt sind, bekommen das Luftbild mit halber Auflösung | dl-de/by-2-0, Erfurt CC BY 4.0 |
| `fahrplan/linie*.csv` | GTFS des VBB, in Erfurt des VMT, umgerechnet mit `tools/gtfs_ausschnitt.py` | CC BY 4.0 |

### Schalter für ganze Netze

| Schalter in `configs/import` | Wirkung |
| --- | --- |
| `corridor_m` | Nur Kacheln bis zu diesem Abstand vom Gleis kommen ins Paket |
| `bridges_from_osm` | Brückendecks aus OSM-Wegen mit `bridge`, Höhe gerade zwischen den Widerlagern |
| `crossings_from_roads` | Übergänge dort, wo Gleis und Straße in OSM denselben Punkt haben |
| `underpasses` | Rechtecke, in denen das Gleis unter einem Bauwerk liegt, das Geländemodell aber nur den Damm zeigt |
| `speed_zones` | Tempo nach Gebiet, sonst gilt `default_speed_kmh` |
| `opposite_stops` | Halte, die OSM nur an einem der beiden Gleise nennt |
| `timetable.skip` | Fahrwege, die im Ausschnitt nicht aufgehen, mit Grund |

Annahmen, die im Paket als solche gekennzeichnet sind:

- **Höhe:** Ein Gleis ist nirgends steiler als 60 Promille. Steilere Stellen entstehen im Geländemodell an Brückenenden und Dämmen und werden gestreckt (`grades.py`). Der Wert ist angenommen.
- **Frankfurt (Oder), Bahnhof:** Das Gleis unterquert die Bahnanlagen. Das Bauwerk darüber fehlt, das Gleis liegt dort im offenen Einschnitt.
- **Cottbus:** Neun Dreiwegeweichen stehen als je zwei Weichen im Abstand von 2 m im Netz. Sieben Signale gelten laut OSM gegen die angenommene Fahrtrichtung, das ist offen.
- **Erfurt:** Das ganze Netz. 50 km/h sind angenommen, in der Innenstadt 30 km/h. Die Fahrt der Linie 4 von Ringelberg über die Lutherkirche ist ausgelassen: Der Bogen am Krämpfertor geht in den Kartendaten nicht auf.
- **Tempo:** 50 km/h in Brandenburg außerhalb der Innenstadt, sonst 30 km/h.
- **Umläufe** sind aus dem Fahrplan abgeleitet. Endet eine Linie im Ausschnitt nicht, ist jede Fahrt ein eigener Umlauf.
- **Straßenbrücken über dem Gleis** fehlen, in Brandenburg sind es zwei.

## Datensatz Potsdam

    python tools/tv_import.py run configs/import/potsdam-current.json --data data/potsdam --out packages-src/potsdam-current

| Eingabe | Herkunft | Lizenz |
|---|---|---|
| `osm/netz.osm.json` | OpenStreetMap, Overpass-Export vom 26.12.2026, Gleise mit `tools/osm_gleise.py` herausgelöst, Tafeln aus einem Export der Innenstadt vom selben Tag ergänzt | ODbL 1.0 |
| `osm/masten.geojson`, `osm/strassen.osm.json` | derselbe Export, `tools/osm_masten.py` und `tools/osm_strassen.py` | ODbL 1.0 |
| `luftbild/*.jpg` | DOP20 der LGB, 284 Kacheln je 250 m | dl-de/by-2-0 |
| `gelaende/dgm1_*-ausschnitt.zip` | DGM1 der LGB | dl-de/by-2-0 |
| `gebaeude/lod2_*-ausschnitt.zip` | LoD2-Gebäude der LGB | dl-de/by-2-0 |
| `fahrplan/linie*.csv` | GTFS des VBB, umgerechnet mit `tools/gtfs_ausschnitt.py` | CC BY 4.0 |

`tools/geodaten.py potsdam <Zwischenspeicher>` lädt die amtlichen Kacheln und schneidet sie auf 100 m beiderseits der Gleise zu. Die Rohdaten liegen nicht im Repository, das fertige Quellpaket (über 300 MB) auch nicht.

Das Paket umfasst das ganze Netz: 69 km Gleis mit dem Betriebshof, 158 Weichen, 69 Haltestellen und alle sieben Linien von Endstelle zu Endstelle, auch die verkürzten Fahrten ab und bis Bisamkiez, Gaußstraße, Platz der Einheit, Hauptbahnhof und Betriebshof. Der Fahrplan gilt montags bis donnerstags in der Schulzeit 2027.

- **Umläufe:** Eine Fahrt schließt nur an, wenn vom Ankunfts- zum Abfahrtsbahnsteig vorwärts ein Gleis führt. An der Glienicker Brücke liegt ein Gleisdreieck, dort endet der Umlauf.
- **Leonardo-da-Vinci-Straße:** OSM nennt den Halt nur stadteinwärts. Der Bahnsteig am Gegengleis ist angenommen.
- **Tafeln der Fahrleitung:** Der große Export nennt sie nicht. Sie stammen aus einem älteren Export der Innenstadt, außerhalb fehlen sie. Gleiches gilt für die 22 Masten.
- **Deckungsgleiche Punkte:** Liegen zwei Gleispunkte näher als 5 cm beieinander, gilt nur einer, sonst wäre das Gleis dort unterbrochen.

Annahmen, die im Paket als solche gekennzeichnet sind:

- Welcher Wagen auf welchem Kurs fährt, ist nicht belegt. Die Simulation teilt aus Tramlink, Combino, Variobahn und KT4DM ein.
- Fahrtrichtungen nennt OSM hier nicht, sie sind abgeleitet. Alle Linienwege des Fahrplans gehen damit auf.
- Die Fahrpläne der Linien sind veröffentlicht, die Umläufe daraus abgeleitet.
- Lage und Dicke der Brückendecks sind aus Luftbild und Geländemodell geschätzt.
- Signalstandorte stammen aus OSM und sind nicht bestätigt, siehe „Signale“.

## Gelände und LoD2-Gebäude nachrüsten

    pip install -r tools/requirements.txt
    python tools/tv_import.py tiles    configs/import/brandenburg-havel-current.json
    python tools/tv_import.py overpass configs/import/brandenburg-havel-current.json

1. Die Kacheln aus `tiles` herunterladen:
   - Gebäude: https://data.geobasis-bb.de/geobasis/daten/3d_gebaeude/lod2_gml/ (`lod2_33333-5807.zip` usw.) nach `daten/lod2/`
   - Gelände: https://data.geobasis-bb.de/geobasis/daten/dgm/ (GeoTIFF oder XYZ, dieselben Kacheln) nach `daten/dgm/`
2. Die Ausgabe von `overpass` bei https://overpass-turbo.eu ausführen, die Rohdaten (JSON) als `daten/osm/gleise.json` speichern.
3. In der Konfiguration bei jeder Eingabe `retrieved_on` auf den Abruftag setzen (`JJJJ-MM-TT`). Ohne Datum bricht der Import ab.
4. Import und Paketbau:

       python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data daten --out packages-src/brandenburg-havel-current
       python tools/tv.py build packages-src/brandenburg-havel-current --out dist --key <private.pem> --godot <godot>

Nach jedem Lauf `review/vorschau.png` und `review/import-report.md` ansehen.

## Weitere Angaben in der Konfiguration

| Feld | Wirkung |
|---|---|
| `smooth_track` | glättet die OSM-Punkte: `min_radius_m`, `tolerance_m`. Ohne Angabe gehen die Bögen genau durch jeden Punkt |
| `track_to_edge` | Gleise laufen bis zum Kartenrand statt bis zum letzten OSM-Punkt davor (Vorgabe: nein). Nötig, wenn kurz vor dem Rand ein Halt liegt und dahinter sonst kein Zug passt |
| `infer_directions` | Fahrtrichtung aus der Lage zum Gegengleis, wo OSM keine nennt (Vorgabe: ja) |
| `routes` | benannte Prüffahrwege über Haltestellen, `via` in Fahrtreihenfolge |
| `vehicles` | Ordner unter `vehicles-src/`, die ins Paket kommen |
| `bridges` | Brücken als konvexe Vierecke `corners` (Ost, Nord in Metern, zwei Ecken je Widerlager). Das Gleis liegt dort auf der Verbindung der Widerlagerhöhen statt im Tal. `levels_m` setzt die beiden Höhen von Hand, etwa für eine Rampe in mehreren Teilen |
| `roads.files` | Overpass-JSON mit Straßen, Pfade ab dem Datenordner, siehe „Straßen“ |
| `timetable.stop_names` | Name im Fahrplan → Name in OSM, wenn beide denselben Halt verschieden schreiben |
| `timetable.published` | `valid_from`, `valid_to`: Zeitraum, für den der Fahrplan veröffentlicht ist, wenn er kürzer ist als die Epoche |
| Eingabe `ortho` | Luftbilder `<Ost>_<Nord>.jpg` im 250-m-Raster |

## Halle des Betriebshofs

Der Block `depot` in der Konfiguration beschreibt die Halle, in der der Schichtdienst beginnt. Der Import misst daraus `depot.json` (Format `tramverse.depot`, seit Vertrag 1.16.0) und schreibt die Nachweise nach `provenance/betriebshof.json`. Ohne den Block zeigt die App weiter die erfundene Halle. Nur die Halle neu schreiben, ohne den ganzen Import:

```
python tools/tv_import.py depot configs/import/erfurt-current.json --data data/erfurt --out packages-src/erfurt-current
```

| Feld | Wirkung |
|---|---|
| `objects` | Kennungen der Gebäude im amtlichen Gebäudemodell. Umriss, Länge, Breite, schräge Stirnwand und Dachlinie kommen daraus |
| `exit_azimuth_deg` | ungefähre Richtung der Ausfahrt, die genaue folgt den langen Wänden |
| `nave_m` | nur dieser Teil der Breite, wenn eine Wand die Halle teilt |
| `buildings`, `osm` | eigene Auszüge, wenn der Betriebshof außerhalb der Karte liegt (Frankfurt (Oder), Cottbus). Sonst gelten die Eingaben der Stadt |
| `tracks`, `tracks_note` | Gleise von Hand, wenn OSM unter dem Dach nur ungefähr stimmt (Potsdam). Gilt als angenommen |
| `frames`, `clear_m`, `wire_m`, `frame_note` | Binder (erster, Abstand, Zahl), Unterkante und Fahrdraht, mit Begründung und Fehler |
| `skylights`, `ortho` | Oberlichter, im Luftbild gemessen |
| `yard_m` | so weit vor der Ausfahrt liegen die Gleise nach OSM mit im Bild, wenn die Halle offen ist |
| `style`, `look_note`, `photos` | Bauart und Aussehen nach Fotos. Die Fotos werden nur angesehen und ausgemessen, sie liegen nicht im Repository |
| `stand` | Gleis und Platz des eigenen Wagens, immer angenommen |

Die Bauarten zeichnet `game/systems/rendering/depot_original.gd`. Die Regeln H1 bis H3 prüfen Dachlinie, Höhen, Binder, Reihenfolge der Gleise und ob der längste Wagen der Stadt auf geradem Gleis steht.

| Stadt | Halle | Gemessen | Aus Fotos geschätzt | Angenommen |
|---|---|---|---|---|
| Erfurt | Urbicher Kreuz, rechtes Schiff der Abstellhalle, 186,9 × 22,3 m, Gleise 40 bis 44 | Umriss, Dach, Trennwand, Lichtkuppeln, Gleise | Betonbalken alle 6,23 m, Unterkante 5,1 m, Lichtbänder, Falttore | |
| Potsdam | Fritz-Zubeil-Straße, 237,7 × 53,7 m, Gleise 49 bis 58 | Umriss, Dach, Kuppeln | Betonbinder mit fünf runden Öffnungen alle 12 m, Unterkante 5,4 m | Lage der Gleise: je fünf im gleichen Abstand. Die Quellen nennen 10 (OSM) und 12 Gleise (tram2000.de) |
| Brandenburg an der Havel | Upstallstraße, offenes Dach 126,3 × 18,0 m ohne Tore, Gleise 1 bis 5 | Umriss, Dach, Gleise, Vorfeld | Stahlbinder alle 6,3 m, Stützen, Unterkante 5,1 m | Innere Hälfte und Umgebung, das einzige Foto zeigt die Ausfahrt bei Nacht |
| Frankfurt (Oder) | Neuberesinchen, 126,1 × 28,3 m mit schrägen Stirnwänden, 7 Gleise ohne Nummern | Umriss, Dach, drei verglaste Firste, Gleise | grüne Fachwerkbinder alle 3,94 m, Unterkante 4,95 m, Tore | |
| Cottbus | Schmellwitz, Mittelschiff der Werkstatt, 92,8 × 25,8 m, 4 Gleise | Umriss, Dach, quer liegende Oberlichter, Gleise | Binder, Dacharbeitsbühnen, Fliesen, Glasbänder | Fahrdraht. Die Bahnen stehen in Cottbus im Freien, deshalb beginnt der Dienst in der Werkstatt. Der Wagen steht zur Ausfahrt gedreht, auf den Fotos fahren sie vorwärts hinein |

In allen fünf Hallen angenommen: der Platz des eigenen Wagens, der fahrbare Dachstand (in Cottbus gibt es feste Bühnen), genaue Lage der Leuchten, Ausstattung am Rand und welche Wagen nebenan stehen.

## Was herauskommt

| Pfad | Inhalt |
|---|---|
| `package.json`, `track.json`, `city.json`, `signals.json`, `timetable.json` | Paketquelle nach Vertrag |
| `provenance/import.json` | je Datei Quelle, Lizenz, Abrufdatum, SHA-256; je Objektgruppe Nachweis mit Qualitätsstufe |
| `geometry/*.tvm`, `luftbild.jpg` | fertige Netze (Format TVM2, siehe `mesh.py`) und Bodentexturen; `tools/godot/build_assets.gd` übernimmt sie |
| `geometry/vehicles/*/model.glb` | Fahrzeugmodelle aus `vehicles-src/`, siehe `docs/fahrzeugmodelle.md` |
| `publish/odbl/` | abgeleiteter Gleisgraph zur Weitergabe unter ODbL |
| `review/` | Importbericht, Lageplan, unbestätigte Signalpunkte |

## Signale

`signals.py` liest `railway=signal` mit Angaben nach `DE-BOStrab` und die Übergänge mit Ampel. Eisenbahnsignale (`DE-ESO`) lässt es weg.

| Aus OSM | Wird zu |
|---|---|
| Fahrsignal (`f0`, `f1` …) | Lichtsignal mit Steuerung für alle Übergänge mit Ampel bis zum nächsten Halt oder Signal, höchstens 90 m voraus; Übergänge derselben Straße am Gegengleis kommen dazu |
| Weichensignal (`w12` …) | Lichtsignal mit Steuerung für die nächste spitz befahrene Weiche |
| `st7`, `st2` | Tafeln „Streckentrenner“ und „Weichenkontakt“ |
| `g1a`, `g2a`, `g3`, `g4` | Geschwindigkeitstafeln. Hinter `g2a` und `g4` sinkt das Tempo auf den Wert der Tafel, bis zur nächsten Tafel, höchstens 100 m weit |
| `sh7`, `bü2` | Haltetafel und Überwachungssignal |
| Übergang mit Ampel, aber ohne Signal davor | Steuerung ohne Mast, die Anzeige nennt sie „Simulationshilfe“ |
| Fahrsignal ohne oder mit unvollständigen Signalbildern | Halt, Halt erwarten und die Richtungen, in die das Gleis weiterführt (angenommen). Nennt OSM einen Geber je Abbiegerichtung, entsteht je Richtung einer |
| `st23`, `st24a` | Vorfahrtstafeln, Bild nach der Erfurter Signalordnung (F 6, F 7) |
| Tempotafel der Verkehrsbetriebe ohne Signalcode | als `g2a` angenommen |
| Fahrsignal ohne erkennbaren Übergang | Signal ohne Aufgabe, bleibt dunkel, steht im Bericht |

Aus OSM stammen Lage, Fahrtrichtung und Begriffe. Nennt OSM die Seite (`position`), gilt sie; steht dort ein anderes Gleis im Weg, hängt die Tafel über dem Gleis. Angenommen sind sonst Mastseite, Abstand, Höhe, Zuordnung und Schaltzeiten (Vorrang für die Bahn, Straße mindestens 5 s grün, 3 s gelb, 3 s Räumzeit, 3 s „Halt erwarten“, Voranmeldung 200 m). Je Stadt weicht `signal_profile` in der Importbeschreibung davon ab: `program` überschreibt Werte, `min_green_choices` verteilt verschiedene Grünzeiten auf die Anlagen, `request` und `doors` geben Fahrsignalen mit Ampelsteuerung die Felder „A 5“ und „A 1“. Auch das sind Simulationswerte; belegt ist nur, dass die Erfurter Signalordnung „A 5“ kennt. Der Begriff `w0` steht weder in der BOStrab noch im OSM-Wiki und wird weggelassen.

| | Potsdam | Cottbus | Erfurt | Brandenburg |
|---|---|---|---|---|
| Fahrsignale | 129 | 11 | 2 | – |
| Weichensignale | 15 | 16 | 1 | – |
| Tafeln für Tempo | – | 18 | 6 | – |
| Tafeln der Fahrleitung | 19 | 25 | 1 | – |
| Gesteuerte Übergänge | 32 | 13 | 6 | 9 |

Was vor Ort oder auf einem Bild gesehen wurde und in OSM fehlt, steht unter `seen_signals` in der Importbeschreibung: die Kreuzung mit ihrem Punkt und je Fahrsignal ein Punkt auf der Zufahrt (`from`), der Abstand davor (`before_m`) und eine Notiz. Daraus werden Übergänge, eine Ampelsteuerung mit Vorrang und das Signal. Standort und Schaltung gelten als angenommen. In Brandenburg sind das die Fahrsignale an der Neuendorfer Straße vor der Luckenberger Straße und an der Zufahrt aus der Bauhofstraße zur Kreuzung mit der Jacobstraße.

Für Brandenburg und Frankfurt (Oder) kennt OSM kein Straßenbahnsignal (Stand 26.12.2026). Eingleisige Abschnitte und Weichen sichert dort die Simulation wie bisher. Signale der Gruppen Abfahrt, Bahnübergang und Schalten, deren Bild im Katalog fehlt, übergeht der Import mit einer Notiz im Bericht.

## Fahrleitungsmasten

`masts.py` liest `power=catenary_mast`. `tools/osm_masten.py` legt die Punkte einer Stadt aus einem OSM-Auszug als `osm/masten.geojson` ab, die Konfiguration nennt sie als zweite OSM-Datei. Erfurt hat keine.

| Aus OSM | Wird zu |
|---|---|
| Lage | Standort, `unconfirmed`. Punkte näher als 1,65 m an einer Gleisachse rücken nach außen |
| `structure`, `material` | Bauform: Rohr, Vieleck, Schleuderbeton oder unbekannt |
| `catenary_mast:supporting`, `design` | Ausleger oder Querseil. Beim Querseil sucht der Import den Partner gegenüber, höchstens 22 m entfernt |
| `height`, `ref`, `tensioning`, `highway=street_lamp` | Höhe (sonst 7,6 m angenommen), Nummer, Gewichte, Leuchte |

Ein Ausleger reicht über das zweite Gleis, wenn gegenüber kein eigener Mast steht. Masten weiter als 8 m vom Gleis bleiben weg. Wo keiner kartiert ist, stellt die App Masten nach Regel auf.

### Was ein Foto für ein belegtes Signal zeigen muss

1. **Standort:** Mast und Gleis zusammen mit etwas, das im Luftbild zu finden ist (Bordstein, Haltestelle, Hausecke, Weiche). Am besten dazu ein zweites Bild von der Seite.
2. **Richtung:** Blick auf die Signalfläche, wie ihn der Fahrer hat.
3. **Bauform:** Zahl und Anordnung der Leuchtfelder, bei Tafeln die Aufschrift.
4. **Begriffe:** nur die, die auf Bild oder Video wirklich leuchten.
5. **Angaben dazu:** Aufnahmedatum, Straße, Fahrtrichtung, Name des Fotografen und die Erlaubnis zur Nutzung.

Bitte vom Gehweg oder Bahnsteig fotografieren, nie aus dem Gleis. Ein Foto belegt Standort und Bauform, keine Schaltzeiten. Dafür braucht es Unterlagen des Betreibers oder der Stadt.

## Straßen

    python tools/osm_strassen.py <export.json> configs/import/potsdam-current.json data/potsdam/osm/strassen.osm.json

1. Straßen für das Rechteck des Pakets bei https://overpass-turbo.eu abfragen und als Rohdaten (JSON) speichern:

       [out:json][timeout:60];
       (way["highway"~"^(primary|secondary|tertiary|unclassified|residential|living_street)(_link)?$"]({{B}});
        node["highway"="traffic_signals"]({{B}}););
       out body; >; out skel qt;

2. Mit `tools/osm_strassen.py` auf das Paket zuschneiden, in `roads.files` eintragen, `retrieved_on` setzen und neu importieren.

| | Straßen | Knoten | Länge | angenommene Stücke |
| --- | --- | --- | --- | --- |
| Potsdam | 150 | 47 | 48,1 km | 1 |
| Brandenburg | 70 | 22 | 17,5 km | 23 |
| Frankfurt (Oder) | 36 | 8 | 7,1 km | 19 |
| Cottbus | 49 | 18 | 9,8 km | 0 |
| Erfurt | 63 | 19 | 12,9 km | 16 |

- **Aus OSM:** Lage, Einbahnregel, Tempo, Brücken, Sperrungen für Kraftfahrzeuge, Ampeln, Zusammenhang der Straßen.
- **Höhe:** aus dem Geländemodell. Auf ein Brückendeck kommen nur Wege, die in OSM als Brücke eingetragen sind, alle anderen laufen darunter durch.
- **Angenommen:** Vorfahrt nach Straßenart und ein fester Ampelplan an den Straßenknoten. Kreuzt eine Straße das Gleis, die im Export fehlt, bleibt dort ein kurzes Stück ohne Anschluss.
- Der vorliegende Export enthält Straßen von `motorway` bis `tertiary`. Wohnstraßen (`unclassified`, `residential`, `living_street`) fehlen noch.
- In Potsdam ist die Rampe zur Friedrich-List-Straße aus vier Brückenteilen gebaut. Ihre Höhen sind zwischen den Geländepunkten an beiden Enden gemittelt, die Breite von 10 m ist angenommen.

## Koordinaten

Vertrag: `[Ost, Nord, Höhe]` in Metern ab Paketursprung (EPSG:25833, Höhen DHHN2016). Godot: x = Ost, y = Höhe, z = −Nord.
WGS84 (OSM) und ETRS89 werden gleichgesetzt; der Fehler liegt unter einem Meter.
Erfurt: `crs.horizontal` = `EPSG:25832`, Profile `th-lod2` und `th-dgm`.

## Vorläufige Rekonstruktion

Alle Nachweise stehen auf `workflow: raw`; der Kanal `stable` lehnt sie ab.

- Kurven: Folge tangentialer Bögen, auf Wunsch vorher geglättet. Radien sind errechnet, keine Trassierungsdaten.
- Fahrtrichtung: abgeleitet. Laufen zwei Gleise zwischen denselben zwei Weichen, zählt zuerst die Richtung der Strecke davor: Kommt sie nur in einer an, sind es Aufstellgleise und keine Gegengleise. An den 9 Wegen mit bekannter Richtung stimmt die Regel überall.
- Neigung: aus dem Geländemodell. Brücken und Tunnel werden gerade verbunden.
- Boden am Gleis: Geländeraster, Brückenplatte und das Band des Nachbargleises werden abgesenkt, wo sie über eine Schiene ragen würden. Brückenplatten laufen an beiden Enden 5 m weiter und tauchen ins Gelände ein.
- Weichen: Antrieb und Verschluss unbekannt, 15 km/h angenommen.
- Tempo: immer `basis: assumed` (OSM `maxspeed`, sonst 30), in Bögen nach 0,65 m/s² Seitenbeschleunigung begrenzt.
- Bahnsteige: Kante und Länge aus OSM, wo eine Fläche oder Linie eingetragen ist, sonst 30 m rechts angenommen. Höhe leer.
- Gebäude näher als 1,6 m an einer Gleisachse bleiben weg, der Bericht nennt die Zahl.
- Fahrdraht: Höhe leer, ein einziger Speiseabschnitt.
- Signale: nur Standorte aus OSM, alle `unconfirmed`. Zuordnung, Masthöhe und Schaltzeiten sind angenommen.
- Fahrplan: Linien aus den Tabellen der Eingabe `timetable`, dazu Prüffahrwege.

## Nicht enthalten

Straßenflächen, Vegetation, Schienenprofil (Schienen und Rillen sind flache Bänder), Verdeckungsrechnung für die Sichtbarkeit.
Mit Geländemodell formt der Import unter jedem Gleis ein Band auf Gleishöhe, damit die Schiene im 5-m-Raster weder versinkt noch schwebt. Böschungen daneben sind dadurch leicht geglättet.
