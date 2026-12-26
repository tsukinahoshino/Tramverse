# Geodaten-Import

Das Werkzeug liest vorhandene Dateien und schreibt eine Paketquelle nach dem Vertrag des Projekts. Es lädt nichts herunter.

## Stand der Prüfung

Mit echten Daten gelaufen, dargestellt mit einem Software-Renderer:

- Ring in Brandenburg an der Havel (`data/brandenburg-havel/`): OSM-Gleise, Luftbild DOP20, Grundrisse aus der ALKIS-Karte
- Hauptbahnhof bis Platz der Einheit in Potsdam (`data/potsdam/`): OSM-Gleise, Luftbild DOP20, Geländemodell DGM1, LoD2-Gebäude, Fahrplan aus dem VBB-GTFS

## Datensatz Brandenburg an der Havel

    python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data data/brandenburg-havel --out packages-src/brandenburg-havel-current

| Eingabe | Herkunft | Lizenz |
|---|---|---|
| `osm/gleise.osm.json` | OpenStreetMap über Overpass, Datenstand 25.12.2026; abgeschrieben und an allen 56 Weglängen geprüft (`osm/abschrift/`) | ODbL 1.0 |
| `osm/strassen.osm.json` | OpenStreetMap über Overpass, Datenstand 26.12.2026, zugeschnitten mit `tools/osm_strassen.py`, siehe „Straßen“ | ODbL 1.0 |
| `luftbild/*.jpg` | DOP20 der LGB, 20 Kacheln je 250 m | dl-de/by-2-0 |
| `fahrplan/linie*.csv` | GTFS des VBB, Linien 1 und 6, umgerechnet mit `tools/gtfs_ausschnitt.py` | CC BY 4.0 |
| `gebaeude/gebaeude.city.json` | aus der ALKIS-Gebäudekarte der LGB nachgezeichnet (`nachzeichnen.py`), Höhen pauschal | dl-de/by-2-0 |

Höhen fehlen noch. Eingaben `dgm` und `buildings` wie unten ergänzen, dann rechnet das Werkzeug Neigungen und ersetzt die Platzhaltergebäude. In Potsdam ist das so gemacht.

## Datensatz Potsdam

    python tools/tv_import.py run configs/import/potsdam-current.json --data data/potsdam --out packages-src/potsdam-current

| Eingabe | Herkunft | Lizenz |
|---|---|---|
| `osm/gleise.geojson` | OpenStreetMap, Export aus overpass-turbo.eu mit der Abfrage aus `tv_import.py overpass`, Datenstand 26.12.2026 | ODbL 1.0 |
| `osm/strassen.osm.json` | wie in Brandenburg | ODbL 1.0 |
| `luftbild/*.jpg` | DOP20 der LGB, 30 Kacheln je 250 m | dl-de/by-2-0 |
| `gelaende/dgm1-ausschnitt.zip` | DGM1 der LGB | dl-de/by-2-0 |
| `gebaeude/lod2_*-ausschnitt.zip` | LoD2-Gebäude der LGB | dl-de/by-2-0 |
| `fahrplan/linie*.csv` | GTFS des VBB, umgerechnet mit `tools/gtfs_ausschnitt.py` | CC BY 4.0 |

`data/potsdam/zuschneiden.py` schneidet die amtlichen Kacheln auf das Rechteck 367500–368750 Ost, 5806000–5807500 Nord zu. Die Rohdaten liegen nicht im Repository.

Der Ausschnitt hat 6,2 km Gleis, 22 Weichen und 9 Haltestellen. Die Wendeschleifen am Hauptbahnhof und am Platz der Einheit stehen so in OSM, der Prüffahrweg „Runde“ nutzt beide (2,8 km). GeoJSON nennt in Wegen keine Knotennummern. Punkte ohne eigenen Eintrag heißen deshalb `p` und laufende Nummer statt `o` und OSM-Nummer.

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
| `st7` | Tafel „Streckentrenner“ über dem Gleis |
| Übergang mit Ampel, aber ohne Signal davor | Steuerung ohne Mast, die Anzeige nennt sie „Simulationshilfe“ |
| Fahrsignal ohne erkennbaren Übergang | Signal ohne Aufgabe, bleibt dunkel, steht im Bericht |

Aus OSM stammen Lage, Fahrtrichtung und Begriffe. Angenommen sind Mastseite, Abstand, Höhe, Zuordnung und Schaltzeiten (Vorrang für die Bahn, Straße mindestens 5 s grün, 3 s gelb, 3 s Räumzeit). Der Begriff `w0` steht weder in der BOStrab noch im OSM-Wiki und wird weggelassen.

| | Potsdam | Brandenburg |
|---|---|---|
| Fahrsignale | 16, davon 4 ohne erkennbare Aufgabe | – |
| Weichensignale | 4 | – |
| Tafeln St 7 | 16 | – |
| Gesteuerte Übergänge | 43 | 4 |

Für Brandenburg kennt OSM kein Straßenbahnsignal (Stand 26.12.2026). Eingleisige Abschnitte und Weichen sichert dort die Simulation wie bisher.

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
| Potsdam | 34 | 12 | 7,3 km | 40 |
| Brandenburg | 24 | 6 | 6,0 km | 19 |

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

Straßenflächen, Vegetation, Fahrdrahtmasten, Schienenprofil (Schienen und Rillen sind flache Bänder), Verdeckungsrechnung für die Sichtbarkeit.
Mit Geländemodell formt der Import unter jedem Gleis ein Band auf Gleishöhe, damit die Schiene im 5-m-Raster weder versinkt noch schwebt. Böschungen daneben sind dadurch leicht geglättet.
