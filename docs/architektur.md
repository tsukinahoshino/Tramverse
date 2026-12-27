# Tramverse – Teil 1: Systemarchitektur, Datenformate & Agenten-Schnittstellen

Stand: 25. Dezember 2026. Bei Widerspruch gelten die Dateien in `contracts/` und `game/contracts/`.

## Kurzfassung

Tramverse wird ein Godot-4.8-Projekt mit acht getrennten Systemen, einem kleinen C++-Kern und Stadtpaketen, die nur Daten enthalten. Eine neue Stadt oder Epoche ist ein neues Paket, kein neuer Code.

| Thema | Festlegung |
| --- | --- |
| Renderer | Mobile auf Android, Forward+ auf Windows |
| Sprache | GDScript, C++ nur für SQLite und Gleisgeometrie |
| Fahrphysik | Bewegung entlang des Gleises, keine Starrkörper |
| Daten | JSON als Quelle, SQLite und Godot-Pack im Paket |
| Nachweise | jedes Objekt trägt Quelle, Lizenz und Belegstufe, Unbekanntes bleibt leer |
| Epochen | ein Paket ist eine Stadt an einem Stichtag |
| Signale | BOStrab, Anlage 4, in der Ausgabe der Epoche |
| Pakete | signiert, vor dem Einbinden vollständig geprüft |
| Android | Sichtbarkeit entlang der Gleise vorab berechnet, Budgets vor dem ersten Gerätetest prüfbar |

Seit Teil 3 gilt Vertrag 1.1.0, die Ergänzungen stehen in `docs/prototyp.md`. Die verbindlichen Dateien liegen im Vertragspaket `tramverse-teil1.zip`: Schemas, SQL, Signalkatalog, Schnittstellen, Prüfwerkzeug, ein frei erfundenes Testfeld und ein Projektgerüst mit Platzhaltern für alle Systeme.

Das Gerüst, das Prüfwerkzeug und der C++-Kern laufen in Godot 4.8 unter Linux. Auf einem Android-Gerät ist noch nichts gemessen, alle Leistungsbudgets sind Startwerte. Als Erstes braucht das Projekt ein Referenzgerät.

## Leitplanken und Nachweisstufen

Jede Angabe im Projekt sagt, worauf sie sich stützt. Was unbekannt ist, bleibt leer. Annahmen sind erlaubt, heißen aber auch so.

| Nachweis (`evidence`) | Bedeutung | Mindestbeleg |
| --- | --- | --- |
| `confirmed` | belegt | amtliche Quelle, Betreiberunterlage, Vermessung, Archivgut oder zwei unabhängige Quellen |
| `single_source` | eine Quelle | eine genannte Quelle |
| `derived` | berechnet | Quelle der Eingangsdaten |
| `disputed` | widersprüchlich | jede Aussage mit ihrer Quelle |
| `assumed` | Annahme | keiner, Qualität bestenfalls Stufe 4 |
| `unknown` | unbekannt | der Wert ist `null` |

Ein echter Fall für `disputed`: Eine [ältere Fassung des Wikipedia-Artikels](https://dewiki.de/Lexikon/Stra%C3%9Fenbahn_Brandenburg_an_der_Havel) nennt für Brandenburg 600 V Fahrleitungsspannung, die [aktuelle](https://de.wikipedia.org/wiki/Stra%C3%9Fenbahn_Brandenburg_an_der_Havel) 750 V. Beide Angaben bleiben gespeichert, bis eine Betreiberunterlage entscheidet.

### Regeln für Signale

- Ein Signal heißt nur dann `original`, wenn sein Standort durch Betreiberplan, Vermessung, Foto oder Archivgut belegt ist.
- Unbestätigte Standorte (`unconfirmed`, zum Beispiel nur aus OpenStreetMap) dürfen in Entwicklungspakete, nie in stabile Pakete. Die App zeichnet sie mit dem Hinweis „laut OSM, unbestätigt“.
- Fehlt jede Angabe zum Standort, sichert die Simulation den eingleisigen Abschnitt, die Weiche oder den Übergang mit Ampel unsichtbar. Die Fahrfreigabe erscheint in der Oberfläche als Simulationshilfe. So entsteht kein erfundenes Signal.
- Steuerprogramme von Ampelanlagen gelten als `generic`, solange keine Unterlage vorliegt.

## Technologieentscheidung

Tramverse nutzt Godot 4.8, stabil seit dem [10. Dezember 2026](https://godotengine.org/download/archive/). Zwei Lücken schließt die Architektur selbst: Godot lädt große Welten nicht von allein in Kacheln, und Positionen werden weit weg vom Ursprung ungenau.

| Kriterium | Befund in Godot 4.8 | Folge für Tramverse |
| --- | --- | --- |
| Android-Performance | Der Mobile-Renderer ist für neuere Handys mit Vulkan gedacht, Forward+ ist dort [schlecht optimiert](https://docs.godotengine.org/en/4.8/tutorials/rendering/renderers.html). | Mobile auf Android |
| Große Stadtwelten | Vorhanden sind [Sichtweiten je Objekt](https://docs.godotengine.org/en/4.8/tutorials/3d/visibility_ranges.html), automatische Mesh-LoDs, [MultiMesh](https://docs.godotengine.org/en/4.8/tutorials/performance/using_multimesh.html) und Verdeckung. | eigenes Kachelsystem, das diese Bausteine steuert |
| Physik | [Jolt ist seit 4.6 Standard](https://docs.godotengine.org/en/4.8/classes/class_projectsettings.html) für neue Projekte. | Jolt nur neben dem Gleis, Bahnen rechnen eindimensional |
| Karten-Streaming | Laden im Hintergrund geht, der [Szenenbaum ist aber nicht threadsicher](https://docs.godotengine.org/en/4.8/tutorials/performance/thread_safe_apis.html). | Vorbereiten im Hintergrund, Einbinden im Hauptthread mit Zeitbudget |
| Touchsteuerung | Bedienoberflächen und Mehrfingereingabe sind eingebaut. | Bedienelemente entstehen aus dem Fahrerstandsprofil |
| Windows-Portierung | Dasselbe Projekt läuft mit Forward+. | nur Texturen brauchen ein eigenes Asset-Pack |
| Speicherverbrauch | ETC2 und ASTC sind vorhanden. Das neue Textur-Streaming ist [experimentell](https://docs.godotengine.org/en/4.8/tutorials/rendering/texture_streaming.html). | ETC2 und ASTC ab Phase 1, Textur-Streaming erst nach Messung |
| Erweiterbarkeit | Packs lassen sich zur Laufzeit einbinden, laut Doku aber [mit Sicherheitsrisiko](https://docs.godotengine.org/en/4.8/tutorials/export/exporting_pcks.html). | signierte Pakete nur mit Daten |

### Renderer

| Plattform | Renderer | Texturen |
| --- | --- | --- |
| Android, nur arm64 | Mobile mit Vulkan | ETC2, ASTC |
| Windows, x86-64 | Forward+ | S3TC, BPTC |
| Android ohne passenden Vulkan-Treiber | Godot fällt auf Compatibility zurück | ETC2, ohne Leistungszusage |

Der Mobile-Renderer kennt laut [Vergleichstabelle](https://docs.godotengine.org/en/4.8/tutorials/rendering/renderers.html) weder SSAO noch Spiegelungen im Bildraum, volumetrischen Nebel oder TAA. Das Aussehen der Stadt darf davon nicht abhängen. Je Mesh wirken höchstens 8 Punkt- und 8 Spotlichter. Zusammengefasste Kachel-Meshes bekommen Straßenlaternen deshalb über selbstleuchtende Materialien und gebackenes Licht.

Android wird nur für arm64 gebaut. Die Verdeckungsberechnung stützt sich auf Embree, und Godot baut dieses Modul für 32-Bit-ARM [nicht mit](https://github.com/godotengine/godot/blob/4.8-stable/modules/raycast/config.py).

### GDScript und C++

GDScript ist die Regel, C++ die begründete Ausnahme. Die C++-Bibliothek `tram_core` übernimmt zwei Aufgaben: Sie liest SQLite, was Godot nicht mitbringt, und sie wertet die Gleisgeometrie aus.

| Gleisrechnung für 60 Fahrzeuge mit je 4 Drehgestellen | Zeit je Tick |
| --- | --- |
| GDScript | 163 µs |
| C++, alle Stellen in einem Aufruf | 7,6 µs |
| C++, jede Stelle einzeln gerufen | 53 µs |

Gemessen im Release-Build von Godot 4.8 unter Linux auf einem Xeon mit 2,3 GHz, nicht auf Android. Für 60 Fahrzeuge würde hier auch GDScript reichen. C++ ist wegen SQLite ohnehin nötig, und der Blockaufruf ist 21-mal schneller. Darum nimmt `TvTrackApi.sample()` immer viele Stellen auf einmal.

Ein weiteres System wandert erst nach C++, wenn eine Messung auf dem Referenzgerät zeigt, dass es sein Zeitbudget reißt. Kandidat ist das Entpacken von Kacheln.

### Fahrphysik auf dem Gleis

Eine Straßenbahn ist kein Starrkörper, sondern eine Bewegung auf einer Linie. Ihr Zustand besteht aus Segment, Meter und Geschwindigkeit. Drehgestelle sitzen auf der Trassierung, die Lage der Wagenkästen folgt aus den Drehgestellen und Gelenken.

- Die Bahn kann nicht entgleisen, springen oder sich aufschaukeln.
- Gleiche Eingaben ergeben gleiche Fahrten. Das macht Bremswege testbar, auch ohne Grafik.
- Die Position hängt nicht an Weltkoordinaten und übersteht jede Verschiebung des Ursprungs.

## Systemarchitektur

Die Simulation gibt nach jedem Tick einen unveränderlichen Snapshot heraus, und nur daraus entsteht das Bild. So läuft sie auch in Tests ohne Grafik und später unverändert unter Windows. Der Snapshot enthält immer den vollständigen Stand, deshalb geht auch bei niedriger Bildrate kein Signalwechsel verloren.

![Architektur: Simulation, Bild und Welt, darunter das Stadtpaket. Nur der Snapshot verbindet Simulation und Darstellung.](img/architektur.png)

Auch die Kartenverwaltung liest `network.sqlite`, dort steht der Kachelindex.

### Regeln zwischen den Systemen

1. Ein System kennt andere nur über die Schnittstellen in `game/contracts`. Ein Test sucht nach direkten Verweisen. Feste Daten wie Haltestellen oder Signalstandorte liest jedes System selbst mit `TvCityPackage.rows()` aus `network.sqlite`.
2. Nur `game/app/composition.gd` kennt konkrete Klassen. Dort ersetzt ein fertiges System seinen Platzhalter.
3. Für jedes System gibt es ab dem ersten Tag einen Platzhalter. Jede Rolle kann mit der ganzen App arbeiten, bevor die anderen liefern.
4. Ein Tick läuft immer in dieser Reihenfolge: Fahrplan, Signale, Fahrzeuge, Belegung, Snapshot.
5. Änderungen an `[rendering]` und `[physics]` in `project.godot` sind Vertragsänderungen.

### Schnittstellen

Die Klassen in `game/contracts` übergeben nur, was sich im Betrieb ändert oder gerechnet wird.

| Klasse | Liefert | Genutzt von |
| --- | --- | --- |
| `TvCityPackage` | feste Daten des Pakets: Abfragen, Fahrzeugprofile, Fahrerstände | allen Systemen |
| `TvTrackApi` | Lage, Neigung, Krümmung, Weiterfahrt über Weichen, Tempolimit | A, B, D, E, F, G |
| `TvSignalApi` | gezeigte Signale, Signale voraus mit Wirkung, Weichenlage, freie Einfahrt | B, F |
| `TvTimetableApi` | Kurse des Tages, Auftrag je Kurs, Verspätung | F |
| `TvVehicleApi` | Zustand je Fahrzeug, Fahrerstand für den Spieler (`TvCab`) | F |
| `TvSimulationApi` | Takt, Snapshot, Übernahme eines Kurses, Spielstand | App |
| `TvMapApi` | geladene Kacheln, Umrechnung in Godot-Koordinaten | A, App |
| `TvRenderApi` | Bild aus Snapshots, Qualitätsstufe, Messwerte | App |
| `TvPackageApi` | Pakete laden, prüfen, einbinden, entfernen | App |

### Threads

| Thread | Aufgabe | Grenze |
| --- | --- | --- |
| Hauptthread | Simulation, Einbinden von Kacheln, Zeichnen | Simulation höchstens 4 ms, Einbinden höchstens 2 ms je Bild |
| ein Ladethread | Meshes, Texturen und Szenen laden | immer nur einer, wie die [Godot-Doku](https://docs.godotengine.org/en/4.8/tutorials/performance/thread_safe_apis.html) empfiehlt |
| Arbeitsthread | Download, Prüfsummen | berührt nie den Szenenbaum |

Die Zeitgrenzen sind Startwerte. Das getrennte Render-Threading von Godot bleibt aus, weil es in 4.8 noch als experimentell mit bekannten Abstürzen gilt.

### Weltursprung

Godot rechnet Positionen mit 32 Bit. Für die Ich-Perspektive empfiehlt die Doku höchstens [2 bis 4 km Abstand](https://docs.godotengine.org/en/4.8/tutorials/physics/large_world_coordinates.html) vom Ursprung. Die Kartenverwaltung verschiebt den Ursprung deshalb in 1-km-Schritten, sobald der Spieler mehr als 2 km entfernt ist, und meldet das mit `origin_shifted`. Die Simulation merkt davon nichts, weil sie in Segment und Meter rechnet.

### Ordner

```text
tramverse/
├─ contracts/            Verträge: gelten für alle, ändern nur nach Regel
│  ├─ schemas/           JSON-Schemas (Draft 2020-12)
│  ├─ sql/network.sql    Laufzeitformat des Pakets
│  ├─ catalogs/          Signalkataloge, Regelwerke, Fahrerstandsfunktionen
│  └─ budgets.android.json
├─ game/                 Godot-Projekt
│  ├─ app/               Startszene und Verdrahtung
│  ├─ contracts/         abstrakte Klassen und Datenobjekte
│  ├─ core/              Paketprüfung
│  ├─ systems/
│  │  ├─ rendering/  vehicles/  track/  signals/
│  │  └─ timetable/  simulation/  map/  packages/
│  └─ tests/             Prüfungen in der Engine, Benchmark
├─ native/tram_core/     C++-Kern (GDExtension)
├─ packages-src/         Quelldaten je Stadtpaket
│  └─ testfeld-synthetic/
├─ tools/                prüfen, übersetzen, packen, signieren
└─ tests/                Prüfungen der Verträge
```

## Agenten A–H

Jede Rolle besitzt genau ein System und schreibt nur in ihre Ordner. Die Zuordnung der Buchstaben ist ein Vorschlag: Der Auftrag nennt acht Agenten und acht Systeme, aber keine Zuordnung.

| Rolle | System | Schreibt in | Liefert | Abnahme durch |
| --- | --- | --- | --- | --- |
| A | Rendering | `systems/rendering`, `tools/godot` | `TvRenderApi`, Materialien, Licht, Qualitätsstufen | G |
| B | Fahrzeuge | `systems/vehicles`, `vehicles/*.json`, `cabs/*.json` | `TvVehicleApi`, Fahrzeugprofile, Fahrerstände, Touchbedienung | F |
| C | Gleise | `systems/track`, `native/tram_core`, `track.json` | `TvTrackApi`, C++-Kern, Gleisgraph | D |
| D | Signale | `systems/signals`, `signals.json`, Signalkataloge | `TvSignalApi`, Signalstandorte, Weichen, Sicherung | C |
| E | Fahrpläne | `systems/timetable`, `timetable.json` | `TvTimetableApi`, Linien, Kurse, Zeiten | H |
| F | Simulation | `systems/simulation`, `app`, `contracts`, `tests` | `TvSimulationApi`, Zusammenbau, Pflege der Verträge | B |
| G | Kartenverwaltung | `systems/map`, `city.json` | `TvMapApi`, Kacheln, Gebäude, Sichtbarkeit | A |
| H | Paket-Manager | `systems/packages`, `core`, `tools/tramverse`, `package.json` | `TvPackageApi`, Paketbau, Signatur, Lizenzliste | E |

Herkunftsangaben pflegt jede Rolle in ihrer eigenen Datei unter `provenance/`. Das Werkzeug führt sie zusammen. So arbeiten nie zwei Rollen an derselben Datei.

### Arbeitsregeln

1. Arbeit beginnt am Platzhalter des eigenen Systems. Er wird ersetzt, sobald alle Prüfungen bestehen.
2. Niemand nimmt die eigene Arbeit ab. Die Partnerrolle prüft in einer frischen Sitzung, gern mit einem anderen Werkzeug.
3. Ein Bericht trennt ausgeführte Prüfungen, simulierte Prüfungen und offene Punkte.
4. Die Rollen dürfen parallel oder nacheinander laufen. Wer mit einem einzigen Agenten arbeitet, folgt der Reihenfolge im Phasenplan.

### Verträge ändern

1. Die Rolle, die etwas braucht, beschreibt Änderung und Grund. Die Änderung berührt nur `contracts/`, `game/contracts/` und das Testfeld.
2. F prüft die Folgen für alle anderen. Bricht etwas Bestehendes, entscheidet die Projektleitung.
3. `contracts/VERSION` steigt: letzte Stelle für Klarstellungen, mittlere für neue optionale Felder, erste für alles, was alte Pakete unbrauchbar macht.
4. Schemas, SQL, Schnittstellen, Testfeld und Gegenbeispiele ändern sich im selben Schritt.

## Gemeinsame Datenregeln

Gearbeitet wird in JSON, ausgeliefert wird SQLite plus ein Godot-Pack. Die verbindlichen Definitionen liegen in `contracts/`, die folgenden Abschnitte erklären sie.

| Format | Wofür | Warum |
| --- | --- | --- |
| JSON mit Schema | Quelle für Gleise, Signale, Fahrplan, Stadt, Fahrzeuge | lesbar, vergleichbar in Git, von jedem Werkzeug prüfbar |
| SQLite | `network.sqlite` im Paket | eine Datei, schnelle Abfragen, Verweise werden von der Datenbank erzwungen |
| Godot-Pack | Meshes, Texturen, skriptfreie Szenen | lädt im Hintergrund, je Plattform passend komprimiert |
| eigene Godot-Resource-Klassen | nicht als Austauschformat | würden Pakete an Skripte der App binden |

### Einheiten und Namen

- Jedes Feld mit Einheit trägt sie im Namen: `_m`, `_mm`, `_kmh`, `_permille`, `_kg`, `_s`.
- Im Spiel gilt dasselbe. Fahrzustände stehen in SI-Einheiten wie `speed_mps`, Streckendaten behalten die Einheit der Quelldatei.
- Kennungen beginnen mit ihrer Art: `sg-` Segment, `nd-` Knoten, `sw-` Weiche, `pf-` Bahnsteig, `sl-` Signal, `ch-` Kachel. Ein Verweis auf die falsche Art fällt schon im Schema auf.
- Daten dürfen ungenau sein: `1979`, `1979-10` oder `1979-10-04`. Fehlende Genauigkeit wird nie aufgefüllt.

### Koordinaten

Alle Positionen gelten relativ zum Paketursprung, auch die Höhen. Der Ursprung liegt auf vollen Kilometern des amtlichen Gitters.

```text
Godot x = Ost  - Weltursprung Ost
Godot y = Höhe - Weltursprung Höhe
Godot z = -(Nord - Weltursprung Nord)
Azimut  = 0 Nord, 90 Ost, im Uhrzeigersinn. Linksbögen haben positive Krümmung.
```

| Stadt | Lage | Höhe | Maßstabsfehler des Gitters | Spurweite |
| --- | --- | --- | --- | --- |
| Brandenburg an der Havel | EPSG:25833 | EPSG:7837 | -0,06 m je km | [1000 mm](https://de.wikipedia.org/wiki/Straßenbahn_Brandenburg_an_der_Havel) |
| Potsdam | EPSG:25833 | EPSG:7837 | -0,19 m je km | [1435 mm](https://wikiwand.com/en/articles/Trams_in_Potsdam) |
| Frankfurt (Oder) | EPSG:25833 | EPSG:7837 | -0,39 m je km | [1000 mm](https://structurae.net/de/bauwerke/strassenbahn-frankfurt-oder) |
| Erfurt | EPSG:25832 | EPSG:7837 | -0,15 m je km | [1000 mm](https://en.wikipedia.org/wiki/Erfurt_tramway) |

Spurweite und Gitterzone sind Daten des Pakets, nie Konstanten im Code. Der Maßstabsfehler ist klein genug, um ihn zu ignorieren.

### Herkunft

Die geforderten Metadaten sind Pflichtfelder. Ein unbekannter Wert steht als `null` da, er darf nicht fehlen.

| Gefordert | Feld | Ort |
| --- | --- | --- |
| Herkunft | `source_ids` | `metas` |
| Lizenz | `license_id`, `redistribution`, `share_alike`, `attribution` | `sources`, `licenses` |
| Erfassungsdatum | `captured_on` | `metas` |
| Gültigkeitszeitraum | `valid_from`, `valid_to` | `metas` |
| Bezugssystem | `crs.horizontal`, `crs.vertical` | `sources` |
| Qualitätsstufe | `quality`: 1 amtlich oder Betreiberplan, 2 eigene Vermessung, 3 aus Luftbild oder Geländemodell, 4 geschätzt oder Gemeinschaftsdaten, 5 Platzhalter | `metas` |
| Bearbeitungsstand | `workflow`: `raw`, `in_progress`, `in_review`, `accepted`, `superseded` | `metas` |

### Datenquellen und Lizenzen

| Quelle | Lizenz | Folge |
| --- | --- | --- |
| Gebäude LoD2, Brandenburg | [dl-de/by-2-0](https://gdk.gdi-de.org/geonetwork/srv/api/records/2ef7fbb4-310f-4618-9a07-486cf14ecf38) | Vermerk „© GeoBasis-DE/LGB, dl-de/by-2-0, (Daten geändert)“ |
| Geodaten, Thüringen | [dl-de/by-2-0](https://inspire-geoportal.ec.europa.eu/srv/api/records/a2fa4037-b178-4533-96c3-903711658761) | Vermerk „GDI-Th“ mit Jahr des Bezugs |
| Fahrplan des VBB als GTFS | auf der [Datenseite](https://unternehmen.vbb.de/en/digital-services/datasets) nicht genannt | vor der Nutzung klären |
| OpenStreetMap | ODbL, mit Weitergabe unter gleichen Bedingungen | nur für ganze Objektarten verwenden, nie mit anderen Quellen mischen |

Die letzte Regel folgt den [Leitlinien der OSM-Stiftung](https://osmfoundation.org/wiki/Community_Guidelines/Horizontal_Map_Layers_-_Guideline): Stammt eine Objektart vollständig aus anderen Quellen, greift die ODbL dort nicht. Das Werkzeug meldet Mischungen. Eine Rechtsberatung ersetzt das nicht.

### Epochen

- Ein Paket enthält genau eine Stadt in genau einer Epoche mit einem Stichtag.
- Jedes Objekt muss am Stichtag bestanden haben. Belegt wird das durch den Gültigkeitszeitraum oder ein Erfassungsdatum innerhalb der Epoche.
- Ein Objekt, das nachweislich nicht in die Epoche passt, stoppt den Bau in jedem Kanal. Ein offener Nachweis stoppt nur stabile Pakete.
- Epochen teilen sich keine Dateien. Wer dasselbe Haus in zwei Epochen braucht, führt es zweimal, jeweils mit eigenem Nachweis.

### Prüfregeln für alle Dateien

| Code | Regel |
| --- | --- |
| X1 bis X4 | Schema erfüllt, alles gehört zum selben Paket, Kennungen eindeutig, Verweise gehen auf |
| P1 | `confirmed` hat einen amtlichen Nachweis oder zwei Quellen |
| P2 | Weitergabe ist geklärt, Quellenvermerk vorhanden |
| P3 | eine andere Rolle hat abgenommen |
| P4 | keine Objektart mischt Quellen mit und ohne Share-Alike |
| P5 | `null` und `unknown` treten nur zusammen auf |
| E1 | Stichtag liegt in der Epoche, die Kennung besteht aus Stadt und Epoche |
| E2 | jedes Objekt bestand am Stichtag |
| E3 | das Signalregelwerk galt am Stichtag |

## Gleisgraph

Ein Segment beschreibt seine Lage mit Geraden, Bögen und Klothoiden, nicht mit Punktketten. Daraus folgen Radius, Neigung und Querbeschleunigung an jeder Stelle exakt, und das Werkzeug kann nachrechnen, ob das Segment am Endknoten ankommt.

Schema: `contracts/schemas/track-graph.schema.json`, Lieferant C.

| Struktur | Wichtigste Felder | Besonderheit |
| --- | --- | --- |
| Knoten | `kind`, `position` | `joint` verbindet zwei Segmente, `switch` drei oder vier, `end` und `boundary` schließen ab |
| Segment | `alignment`, `gradient`, `cant`, `direction`, `track_body`, `surface`, `status` | `status` trennt Betrieb, stillgelegt und Betriebshof am Stichtag |
| Kurvenradien | `radius_m`, bei Klothoiden Anfang und Ende | `null` steht für Gerade |
| Neigung | Promille am Anfang und Ende je Abschnitt | muss das Segment lückenlos abdecken |
| Geschwindigkeit | `limit_kmh`, `direction`, `basis` | `posted` verlangt ein passendes Geschwindigkeitssignal an der Stelle |
| Weiche | `tip`, `branches`, `drive`, `locked` | nicht genannte Übergänge sind nicht befahrbar |
| Kreuzung | `kind`, Sperrbereich je Gleis | Gleis, Eisenbahn, Straße oder Fußweg |
| Eingleisiger Abschnitt | `segment_ids`, `protection`, `entries` | Einfahrt ohne belegtes Signal hat `signal_id: null` |
| Haltestelle, Bahnsteig | `spans`, `side`, `usable_length_m`, `height_mm`, `stop_point` | Länge und Höhe jeweils mit Nachweis |
| Oberleitung | `kind`, `feeding_section_id`, `contact_wire_height_m` | Spannung gehört zum Speiseabschnitt |

```json
{
  "id": "sg-e-1", "from_node": "nd-sw-w", "to_node": "nd-e-1", "start_azimuth_deg": 90,
  "alignment": [
    { "kind": "line", "length_m": 60 },
    { "kind": "clothoid", "length_m": 15, "radius_start_m": null, "radius_end_m": 80, "turn": "left" },
    { "kind": "arc", "length_m": 20, "radius_m": 80, "turn": "left" }
  ],
  "gradient": [ { "from_m": 0, "to_m": 95, "start_permille": 0, "end_permille": 20 } ],
  "direction": "both", "track_body": "separate", "surface": "grass", "status": "in_service",
  "meta": "mt-testfeld"
}
```

Gekürztes Beispiel aus dem Testfeld, `speed` und `overhead` fehlen hier.

### Was das Werkzeug prüft

| Code | Regel |
| --- | --- |
| T1 | Zahl der Segmentenden passt zur Knotenart |
| T2 | Trassierung trifft den Endknoten auf 10 cm in der Lage und 5 cm in der Höhe |
| T3 | kein Knick über 0,5° an Knoten und über 2° an Weichen |
| T4 | Neigung und Geschwindigkeit ohne Lücke, alle Abschnitte innerhalb des Segments |
| T5 | Betrieb in beide Richtungen nur in einem eingleisigen Abschnitt |
| T6 | jede Einfahrt hängt an der Steuerung dieses Abschnitts |
| T7 | Weichenzweige stimmen, nicht verschlossene Weichen gegen die Spitze höchstens 15 km/h |
| T8 | Bahnsteiglänge und Halteplatz passen zum Gleis, Spurweite ist bekannt |
| T9 | Hinweis bei Radius unter 15 m oder Neigung über 100 ‰ |
| T10 | Fahrleitungsmasten tragen Gleise, die es gibt, ein Querseil hat an beiden Enden denselben Partner |

Die 15 km/h und die Regel gegen ungesicherten Gegenverkehr folgen [§ 50](https://www.gesetze-im-internet.de/strabbo_1987/__50.html) und [§ 49 BOStrab](https://www.gesetze-im-internet.de/strabbo_1987/__49.html). Für ältere Regelwerke ist der Grenzwert nicht belegt, dort prüft das Werkzeug ihn nicht. Toleranzen und Warnschwellen sind Projektannahmen.

## Stadt und Gebäude

Die Stadt besteht aus Kacheln von 250 × 250 m im amtlichen Gitter. Die Größe teilt amtliche Kacheln von 1 km und [2 km](https://sg.geodatenzentrum.de/web_public/gdz/dokumentation/deu/lod2-de.pdf) ohne Rest, jede Kachel gehört also zu genau einem Quelldatensatz.

Schema: `contracts/schemas/city.schema.json`, Lieferant G. Die Kennung `ch-2001-23200` bedeutet: Ost 2001 × 250 m, Nord 23200 × 250 m.

| Stufe | Inhalt | Startwert für die Entfernung |
| --- | --- | --- |
| 0 | LoD2-Gebäude mit Dachform und Texturen, Straße, Gleis und Fahrdraht, Masten, Bäume | bis 150 m |
| 1 | LoD2 vereinfacht, zusammengefasst | bis 450 m |
| 2 | LoD1-Blockmodelle, eine Materialfläche | bis 900 m |
| 3 | Fernansicht aus 4 × 4 Kacheln | darüber |

| Struktur | Wichtigste Felder |
| --- | --- |
| Kachel | Höhenbereich, Assets je Stufe, Instanzgruppen |
| Asset | `kind`, `lod`, `path`, `triangles`, `surfaces`, `texture_bytes`, `metas` |
| Gebäude | `source_object_id`, `footprint`, `ground_height_m`, `lod1.height_m`, `lod2.asset_path`, `lod2.roof_type`, `meta` |
| Instanzgruppe | Prototyp, Anzahl, Rohdatei mit 12 Zahlen je Instanz, `position_claim` |
| Sichtbarkeit | Gleisabschnitt, dazu sichtbare Kacheln mit Stufe und Fernansichten |

- **LoD1 entsteht von selbst.** Grundriss mal Höhe reicht für das Blockmodell. Der Paketbau erzeugt es und nutzt dieselbe Form als Verdeckungskörper.
- **LoD2 ist eine Referenz.** `asset_path` zeigt ins Asset-Pack, `source_object_id` auf das Objekt im amtlichen Datensatz.
- **Der Index ist die Budgetgrundlage.** Dreiecke, Flächen und Texturgröße stehen in `city.json`. Der Paketbau vergleicht Dreiecke und Flächen mit den echten Dateien und bricht bei Abweichungen ab.
- **Auch Masten und Laternen brauchen einen Standortnachweis.** `position_claim` gilt wie bei Signalen.

| Code | Regel |
| --- | --- |
| G1 | Gitter und Paket haben dasselbe Bezugssystem, alles liegt in den Paketgrenzen |
| G2 | Gebäude stehen in der Kachel ihres Schwerpunkts, Grundriss gegen den Uhrzeigersinn |
| G3 | Kachel und Fernansicht halten ihr Budget ein |
| G4 | an jeder Stelle der Strecke passt alles Geladene zusammen ins Budget |
| G5 | jedes befahrene Segment hat lückenlose Sichtbarkeitsdaten |

## Fahrzeuge und Fahrerstand

Jede technische Zahl eines Fahrzeugs steht als Paar aus Wert und Nachweis im Profil. Fehlt eine für die Fahrt nötige Zahl, meldet das Werkzeug das Fahrzeug als nicht fahrbereit.

Schemas: `vehicle.schema.json` und `cab.schema.json`, Lieferant B.

| Bereich | Felder |
| --- | --- |
| Maße und Masse | `length_m`, `width_m`, `height_m`, `gauge_mm`, `mass_empty_kg`, `mass_max_kg`, `rotating_mass_factor`, `capacity` |
| Antrieb | `control`, `power_continuous_kw`, `effort` als Zugkraft über der Geschwindigkeit, `auxiliary_kw` |
| Bremsen | je Bremse `kind`, `effort` als Kennlinie, `response_s`, `used_in` für Betrieb, Gefahr und Feststellen |
| Fahrwiderstand | F = a + b·v + c·v², dazu Bogenwiderstand |
| Gelenkkinematik | `bodies`, `bogies` mit Lage und Lastanteil, `joints` mit Bauart und größtem Knickwinkel |
| Darstellung | Szene ohne Skripte, Zuordnung von Kästen und Drehgestellen zu Szenenknoten |

### Rekonstruktionsstatus

Stufe 1 und 5 kommen aus dem Auftrag, 2 bis 4 sind ein Vorschlag.

| Stufe | Bedeutung | Pflicht |
| --- | --- | --- |
| 1 | Original-CAD | Rechteinhaber und Aktenzeichen der Erlaubnis |
| 2 | Aufmaß oder Scan am Original | Rechteinhaber und Aktenzeichen der Erlaubnis |
| 3 | Rekonstruktion nach maßhaltigen Unterlagen | Quelle |
| 4 | Rekonstruktion nach Fotos | Quelle |
| 5 | Platzhalter | Anzeige in der App |

Ein Modell ohne geklärte Weitergabe kommt in kein stabiles Paket, egal wie gut es ist.

### Bedienelemente je Fahrzeug

Die Simulation kennt nur einheitliche Befehle wie Fahren, Bremsen oder Türen freigeben. Das Fahrerstandsprofil übersetzt die Hebel, Pedale und Taster eines Fahrzeugs dorthin. Touchfläche und Tastatur entstehen aus demselben Profil.

```json
{
  "id": "fahrhebel", "function": "drive-brake", "element": "lever", "node": "Desk/fahrhebel",
  "motion": { "kind": "rotate", "axis": "x", "min": -40, "max": 40 },
  "positions": [ { "value": -1, "label": "B4" }, { "value": 0, "label": "0" }, { "value": 1, "label": "F4" } ],
  "returns_to": null,
  "mapping": [ [-1, -1], [0, 0], [1, 1] ],
  "touch": { "widget": "slider_vertical", "zone": "left", "order": 0 },
  "keys": { "increase": "W", "decrease": "S" },
  "meta": "mt-testbahn"
}
```

- `mapping` ist die Kennlinie vom Element zum Befehl. Zwei Pedale statt eines Hebels sind zwei Elemente mit `drive` und `brake`.
- `positions` sind Raststufen. Stufenlose Elemente lassen die Liste leer.
- Der Katalog `cab-functions.json` nennt 19 Funktionen. Pflicht sind nur Fahren, Bremsen und Glocke, weil historische Wagen vieles nicht haben.

| Code | Regel |
| --- | --- |
| V1, V2 | Anteile ergeben 1, Gelenke verbinden alle Kästen, jeder Kasten liegt auf oder schwebt zwischen Nachbarn |
| V3 | Kennlinien beginnen bei 0 und reichen bis zur Höchstgeschwindigkeit, Gefahr- und Feststellbremse sind da |
| V4 | alle für die Fahrt nötigen Werte sind bekannt |
| V5 | Rekonstruktion hat Quelle und geklärte Weitergabe |
| V6 | Hinweis, wenn die Zugkraft mehr als 0,35 Kraftschluss braucht |
| C1 bis C3 | Pflichtfunktionen vorhanden, Kennlinien steigen, keine doppelte Taste oder Touchfläche |

### Fahrzeuge für Brandenburg an der Havel

Für das aktuelle Paket kommen nach heutigem Stand Škoda 48T, MGT6D und KTNF6 in Frage. Škoda nennt für den [48T](https://www.skodagroup.com/de/press-release/verkehrsbetriebe-brandenburg-an-der-havel-bestellen-vier-weitere-strassenbahnen-bei-skoda-group) 28,96 m Länge, 2,30 m Breite, 37 t Leergewicht und 80 km/h. Zugkraft- und Bremskennlinien stehen dort nicht, sie müssen beim Betreiber oder Hersteller angefragt werden.

## Fahrplan und Signale

### Fahrplan

Ein Kurs ist die Kette aller Fahrten eines Fahrzeugs an einem Betriebstag. Schema: `timetable.schema.json`, Lieferant E.

| Struktur | Inhalt |
| --- | --- |
| Betriebstag | Wochentage, Gültigkeit, zusätzliche und ausfallende Tage |
| Linie | Nummer, wie sie am Fahrzeug steht |
| Fahrweg | Ziel, Bahnsteige in Reihenfolge, Segmente mit Fahrtrichtung |
| Fahrt | je Halt Ankunft und Abfahrt in Sekunden seit Beginn des Betriebstags |
| Kurs | Fahrten in Reihenfolge, zugelassene Fahrzeuge, `claim` |

Zeiten dürfen über 24 Stunden laufen, eine Fahrt um 0:30 Uhr gehört zum Vortag. Kurse fehlen in offenen Fahrplandaten oft. Aus Fahrzeiten abgeleitete Kurse heißen `derived`, nur solche mit Unterlage `documented`.

Das Werkzeug prüft, ob der Fahrweg über erlaubte Weichenverbindungen führt (F2), ob die Bahnsteige in dieser Reihenfolge daran liegen (F3), ob die Zeiten vorwärts laufen (F4), ob die Fahrzeit bei zulässiger Geschwindigkeit überhaupt möglich ist (F5) und ob die Fahrten eines Kurses aneinanderpassen (F6 bis F8).

### Signale

Maßgeblich ist die BOStrab, nicht die DS 301. Straßenbahnsignale stehen in [Anlage 4 der BOStrab](https://www.gesetze-im-internet.de/strabbo_1987/anlage_4.html). Die DS 301 war das Signalbuch der Eisenbahn im Gebiet der früheren Bundesbahn. Brandenburg und Thüringen gehörten zum [Bereich der DV 301](https://ril301.techtoto.dev/301_0001_Vorbemerkungen.html), und seit dem 14. Dezember 2008 gilt für beide Bereiche die [Richtlinie 301](https://www.dbinfrago.com/resource/blob/13699534/f8aa2f00d7c281a066d7846bbeb1e41a/Ril-301-INB-2027-data.pdf). Eisenbahnsignale kommen in Tramverse nur dort vor, wo Straßenbahn und Eisenbahn sich berühren.

Für historische Pakete zählt das Regelwerk der Epoche. Die DDR hatte eigene Ausgaben der BOStrab mit eigener Signalordnung.

| Regelwerk | Gilt für Stichtage | Signalkatalog |
| --- | --- | --- |
| BOStrab von 1937 | [1. April 1938](https://de.wikipedia.org/wiki/Straßenbahn-Bau-_und_Betriebsordnung) bis 1959 | fehlt |
| BOStrab der DDR von 1959 | 1959 bis 1969 | fehlt |
| BOStrab der DDR vom 25. März 1969, [Anlage 3 SO Strab](http://www.meyer-strassenbahn.de/bostrab/bostrab1969.html) | 1969 bis 1976 | fehlt |
| BOStrab der DDR vom [22. Januar 1976](https://dewiki.de/Lexikon/Straßenbahnsignale_in_Deutschland), Anlage 3 SO Strab | 1976 bis 2. Oktober 1990 | fehlt |
| BOStrab von 1987, Anlage 4 | ab [3. Oktober 1990](https://de.wikipedia.org/wiki/Straßenbahn-Bau-_und_Betriebsordnung) | fertig, 63 Signale |

Ohne Katalog kann ein Paket keine Signale enthalten (S1) und nicht stabil erscheinen (E4). Den Katalog der passenden DDR-Ausgabe liefert Rolle D, bevor das historische Paket beginnt.

**Signale reisen mit dem Paket.** Der Katalog nennt zu jedem Begriff das Bild, die Bedeutung und eine Wirkung wie `stop`, `expect_stop` oder `switch_right`. Der Paketbau legt die benutzten Begriffe samt Signalbild ins Paket. Der Simulatorkern kennt nur die Wirkungen, nie einen Signalnamen. Ein neues Regelwerk braucht deshalb keine neue App, solange die vorhandenen Wirkungen reichen. Zur Probe tauscht ein Test alle 63 Namen aus: Das Paket lässt sich bauen und in der unveränderten App öffnen.

| Struktur | Inhalt |
| --- | --- |
| Standort | Segment, Meter, Fahrtrichtung, Seite, Abstand zum Gleis, Höhe, `position_claim` |
| Signalkopf | mögliche Begriffe aus dem Katalog oder `dunkel`, zum Beispiel `F 0`, `F 4`, `F 1` |
| Kontakt | Anforderung, Freimeldung oder Weichenanforderung |
| Steuerung | eingleisiger Abschnitt, Weiche, Kreuzung, Bahnübergang, Block oder Abfahrt |

Eine Kreuzung mit Ampel hat oft mehrere Übergänge. `target_id` nennt den ersten, `crossing_ids` (seit 1.3.0) die übrigen. Alle sperren und öffnen gemeinsam, jeder Übergang gehört zu höchstens einer Steuerung. Ein Lichtsignal ohne bekannten Zweck hat keine Steuerung und steht in Grundstellung `dunkel`.

Zwei Regeln der Verordnung gelten fest: Einstellige Kennziffern der Signale G 1, G 2 und G 4 gelten mit dem zehnfachen Wert. In `value_kmh` steht immer die geltende Geschwindigkeit. Fahrsignale vor eingleisigen Abschnitten dürfen nach [§ 21](https://www.gesetze-im-internet.de/strabbo_1987/__21.html) nur eine Richtung freigeben, und das nur bei freiem Abschnitt.

| Code | Regel |
| --- | --- |
| S1 | Begriff steht im Katalog der Epoche und ist kein Hand- oder Tonsignal |
| S2 | `original` nur mit Standortnachweis |
| S3 | unbestätigt oder erfunden nie in stabilen Paketen echter Städte |
| S4, S5 | Geschwindigkeitssignale tragen einen Wert und passen zum Gleisgraphen |
| S6 | wechselnde Signale haben eine Steuerung oder bleiben dunkel, belegte Programme eine Unterlage, jeder Übergang höchstens eine Steuerung |
| S7 | Signal und Kontakt liegen auf ihrem Segment |
| S8 | Signale können alles zeigen, was ihre Steuerung braucht: Halt und Fahrt, jede Weichenlage, die Abfahrt |

## Stadtpaket und Manifest

Ein Stadtpaket ist ein signierter Ordner, der ohne weitere Pakete und ohne Netz spielbar ist. Die Kennung besteht aus Stadt und Epoche: `brandenburg-havel-current`, `brandenburg-havel-historical`.

```text
brandenburg-havel-current/1.0.0/
├─ manifest.json          Beschreibung, wird unverändert signiert
├─ manifest.sig           Signatur
├─ network.sqlite         Gleise, Signale, Fahrplan, Kachelindex, Nachweise
├─ vehicles/*.json        Fahrzeugprofile
├─ cabs/*.json            Fahrerstände
├─ assets.android.pck     Gemeinsames: Fahrzeuge, Masten, Signalbilder
├─ assets.android.*.pck   ein Pack je Quadratkilometer, dazu *-luftbild.pck (weglassbar)
└─ assets.windows*.pck    dasselbe für Windows, ab Phase 6
```

Schema: `package-manifest.schema.json`, Lieferant H.

| Block im Manifest | Inhalt |
| --- | --- |
| `package_id`, `version`, `channel` | Kennung, Version nach SemVer, `dev`, `beta` oder `stable` |
| `city`, `epoch` | Stadt, Bundesland, Zeitraum, Stichtag, Signalregelwerk |
| `spatial` | Bezugssysteme, Ursprung, Ausdehnung |
| `compatibility` | Vertragsversion, kleinste App-Version, Godot-Version der Packs |
| `files` | je Datei Pfad, Rolle, Plattform, Größe, SHA-256, `part: luftbild` für Weglassbares |
| `sizes`, `attribution`, `build` | Downloadgröße je Plattform, Quellenvermerke für die App, Werkzeugversion und Commit |

![Installation eines Stadtpakets: laden, vier Prüfungen, umschalten. Jede fehlgeschlagene Prüfung verwirft den Zwischenordner.](img/paket-installation.png)

### Warum die vierte Prüfung nötig ist

Godot bindet Packs mit `load_resource_pack(pack, false)` ein, damit sie nichts überschreiben. Das reicht nicht. Im exportierten Release-Build von Godot 4.8 konnte ein Test-Pack trotzdem ein Skript der App entfernen. Laut [Quelltext](https://github.com/godotengine/godot/blob/4.8-stable/core/io/file_access_pack.cpp) wirken auch Delta-Einträge unabhängig von diesem Schalter. Deshalb liest `TvPackIndex` das Inhaltsverzeichnis vor dem Einbinden selbst.

### Regeln

- **Nur Daten.** Skripte und Bibliotheken sind verboten, der Paketbau durchsucht auch Szenen danach. Das passt zur [Google-Play-Regel](https://support.google.com/googleplay/android-developer/answer/9888379), nach der Apps keinen ausführbaren Code von außerhalb nachladen dürfen.
- **Ein Paket je Programmstart.** Godot kann ein Pack nicht wieder lösen. Der Wechsel der Stadt startet die App neu.
- **Gleiche Eingabe, gleiche Bytes.** Der Paketbau ist reproduzierbar, ein Update lädt nur Dateien mit neuer Prüfsumme. Die Assets sind dafür je Quadratkilometer geteilt. Ändert sich ein Haus, laden nur das Pack seines Feldes, die Datenbank und das Manifest neu.
- **Der private Schlüssel** liegt nie im Repository.
- **Zwei Vertriebswege** sind möglich: eigener Server oder Google Play. Play erlaubt [1,5 GB je Asset-Pack](https://support.google.com/googleplay/android-developer/answer/9859372) und 100 Packs je App.

## Android: Performance und Streaming

Die Bahn verlässt ihr Gleis nie. Deshalb steht schon beim Paketbau fest, was von jeder Stelle aus zu sehen ist. Außenkameras bleiben dafür in der Nähe der Bahn. Die App lädt nur das, und das Werkzeug rechnet das Budget für die ganze Strecke durch, bevor ein Handy im Spiel ist.

### Zielwerte

Alle Zahlen sind Startwerte ohne Messung. Phase 1 misst auf dem Referenzgerät und ersetzt sie in `contracts/budgets.android.json`.

| Größe | Startwert |
| --- | --- |
| Bildzeit | 95 % der Bilder unter 33,3 ms, zehn Minuten Fahrt am Stück |
| gleichzeitig geladene Dreiecke | 600.000 |
| Materialflächen, also Zeichenaufrufe | 500 |
| Texturspeicher | 288 MiB, davon 96 MiB stadtweit geteilt |
| Simulation je Tick | 4 ms |
| Kacheln einbinden je Bild | 2 ms |

Zum Vergleich: Google Play wertet eine Sitzung als langsam, wenn mehr als ein Viertel der Bilder [über 50 ms](https://developer.android.com/games/optimize/vitals/slow-session) braucht. Eine zweite Kennzahl liegt bei 34 ms.

### Kachel-Streaming

1. **Vorberechnen.** `visibility` nennt für je rund 50 m Gleis die sichtbaren Kacheln mit Detailstufe.
2. **Vorausladen.** Der Fahrweg ist bekannt. Geladen wird, was in den nächsten 20 Sekunden sichtbar wird, mindestens 300 m. Bei 70 km/h dauert eine Kachel 12,9 s, bei 50 km/h 18 s.
3. **Laden im Hintergrund.** Ein Ladethread holt zuerst Gelände und Blockmodelle, dann die feineren Stufen.
4. **Einbinden in Portionen.** Der Hauptthread fügt höchstens 2 ms je Bild ein, der Rest wartet auf das nächste Bild.
5. **Entladen mit Verzögerung.** Eine Kachel geht erst, wenn sie 10 Sekunden nicht mehr gebraucht wurde. Bei Speicherdruck geht die entfernteste zuerst.
6. **Nie ein Loch.** Fehlt eine Stufe noch, bleibt die gröbere stehen.

### Detailstufen und Verdeckung

- Zwischen den Stufen wird hart mit etwas Spielraum umgeschaltet. Weiches Überblenden macht Objekte vorübergehend durchsichtig und [kostet Leistung](https://docs.godotengine.org/en/4.8/tutorials/3d/visibility_ranges.html).
- Fahrzeuge und Prototypen nutzen zusätzlich die automatischen Mesh-LoDs von Godot.
- Die LoD1-Blockmodelle dienen als Verdeckungskörper, einer je Kachel, nie bewegt.
- Die Verdeckungsberechnung ist anfangs aus. Sie kostet CPU-Zeit, und laut [Godot-Doku](https://docs.godotengine.org/en/4.8/classes/class_projectsettings.html) bringen Detailstufen in großen offenen Szenen meist mehr. Eingeschaltet wird sie dort, wo eine Messung in engen Straßen einen Gewinn zeigt.

### MultiMesh

Masten, Laternen, Bäume und Poller liegen je Prototyp und Kachel in einem MultiMesh. Godot kann einzelne Instanzen [nicht ausblenden](https://docs.godotengine.org/en/4.8/tutorials/performance/using_multimesh.html), deshalb bekommt jede Kachel ihr eigenes. Die Rohdaten gehen ohne Umwandlung als Block an die Grafik.

### Texturen

| Format, 2048 × 2048 mit Mipmaps | Größe | Verwendung |
| --- | --- | --- |
| unkomprimiert | 21,3 MiB | nie |
| ETC2 ohne Transparenz | 2,7 MiB | Fassaden, Straßen |
| ASTC 6 × 6 | 2,4 MiB | Atlanten mit Transparenz |
| ASTC 4 × 4 | 5,3 MiB | Fahrerstand, Instrumente |

- Fassaden kommen aus gemeinsamen Atlanten statt aus einem Bild je Haus.
- Materialien hängen am Mesh, nicht als Überschreibung am Knoten. Nur dann kann Godot die nötigen [Pipelines schon beim Laden](https://docs.godotengine.org/en/4.8/tutorials/performance/pipeline_compilations.html) übersetzen, und die Fahrt ruckelt nicht.
- Das Textur-Streaming aus 4.8 bleibt aus, bis eine Messung es rechtfertigt.

### Auflösung und Bildtakt

Bei Überlast sinkt zuerst die 3D-Auflösung auf bis zu 70 %, mit bilinearer Skalierung. FSR wirkt nur im Forward+-Renderer. Den gleichmäßigen Bildtakt übernimmt Swappy, das in Godot für Android voreingestellt ist.

### Verkehr außerhalb des Sichtbereichs

| Stufe | Wer | Was gerechnet wird | Takt |
| --- | --- | --- | --- |
| 0 | eigenes Fahrzeug und Bahnen in Sicht | volle Fahrdynamik, Gelenke, Türen | 60 je Sekunde |
| 1 | Bahnen in geladenen Kacheln außer Sicht | Fahrdynamik ohne Gelenke | 10 je Sekunde |
| 2 | übriges Netz | Fahrplan, Belegung, Verspätung | 1 je Sekunde |

Alle Stufen teilen denselben Zustand aus Segment, Meter und Tempo. Ein Wechsel erzeugt deshalb keinen Sprung. Autos und Fußgänger gibt es nur im Nahbereich, mit fester Obergrenze und aus einem festen Zufallswert, damit dieselbe Fahrt gleich bleibt.

In Brandenburg sind die Bahnen nicht der Engpass. Auf dem Test-PC kostet die Gleisrechnung für 60 Fahrzeuge 7,6 µs je Tick. Das Budget gehört der Grafik.

### Vorgaben von Google Play

Ab dem 1. Februar 2027 lassen sich Updates ohne Unterstützung für [16-KB-Speicherseiten](https://developer.android.com/guide/practices/page-sizes) nicht mehr veröffentlichen. Die 64-Bit-Bibliotheken der offiziellen Godot-Vorlage und `tram_core` sind bereits so ausgerichtet.

## Entwicklungsplan in sechs Phasen

Die nächste Phase beginnt erst, wenn der Nachweis der vorigen vorliegt. Zeitangaben fehlen bewusst, dafür gibt es noch keine Erfahrungswerte.

![Rollen A bis H in den sechs Phasen: wer führt, wer mitarbeitet und welcher Nachweis die Phase abschließt.](img/phasen.png)

### Phase 1: Grundlagen

Eine Platzhalterbahn fährt über das Testfeld, auf dem Entwicklungsrechner und auf dem Referenzgerät.

- **Reihenfolge für einen einzelnen Agenten:** C, F, B, G, A, H
- **Ergebnis:** Repository mit automatischer Prüfung bei jedem Push, `TvTrackApi` auf dem C++-Kern, einfache Fahrdynamik, Kamera, Kacheln des Testfelds, Android-Build für arm64
- **Abnahme:** Die Benchmark-Szene lief auf dem Referenzgerät und die Budgets sind gemessen statt angenommen. Zehn Minuten Fahrt halten die Bildzeit. Alle Prüfungen sind grün.

### Phase 2: Fahren und Sichern

Das Fahrzeug verhält sich wie sein Profil, und kein Zug fährt in einen belegten eingleisigen Abschnitt.

- **Reihenfolge:** B, D, C, F, A
- **Ergebnis:** Zugkraft, Bremsen, Widerstand, Gelenke, Fahrerstand mit Touch und Tastatur, Signalbilder nach BOStrab, Weichen, Sicherung
- **Abnahme:** Der Bremsweg weicht höchstens 2 % von der Rechnung aus dem Profil ab. 1.000 simulierte Begegnungen im eingleisigen Abschnitt enden ohne Konflikt. Jede Funktion des Fahrerstands geht per Touch und Tastatur.

### Phase 3: Erste echte Strecke

Ein zusammenhängender Abschnitt in Brandenburg entsteht aus echten Geodaten. Vorher müssen Stichtag und Quellen feststehen.

- **Reihenfolge:** G, A, C, D, B, H
- **Ergebnis:** Import der LoD2-Gebäude und des Geländes, Trassierung aus belegten Quellen, Signale nur mit Standortnachweis, Lizenzliste in der App, `brandenburg-havel-current` im Kanal `dev`
- **Abnahme:** Das Werkzeug meldet keinen Fehler. Jedes Objekt hat Nachweis und Lizenz. Die Strecke hält das gemessene Budget auf dem Referenzgerät.

### Phase 4: Betrieb und Pakete

Das Netz lebt nach Fahrplan, und Stadtpakete lassen sich laden, aktualisieren und entfernen.

- **Reihenfolge:** E, H, F, D, A
- **Ergebnis:** Linien und Kurse, Bahnen nach Fahrplan in drei Detailstufen, Verspätungen, Download mit Fortsetzung, Spielstand, Kanal `beta`
- **Abnahme:** Ein ganzer Betriebstag läuft im Zeitraffer ohne Blockade durch. Ein installiertes Paket ist im Flugmodus spielbar. Beschädigte, gefälschte und abgebrochene Downloads werden auf dem Gerät sauber abgelehnt.

### Phase 5: Epochen und Erweiterbarkeit

`brandenburg-havel-historical` läuft als zweites Paket. Zwei kurze Proben zeigen, dass andere Städte passen: Potsdam wegen der Normalspur, Erfurt wegen der anderen Gitterzone.

- **Reihenfolge:** D, G, B, C, E, A, H
- **Ergebnis:** Signalkatalog der passenden DDR-Ausgabe, historische Fahrzeuge und Netz, Proben von je einigen hundert Metern, erste Veröffentlichung im Kanal `stable`
- **Abnahme:** Alle drei neuen Pakete entstehen ohne eine Änderung in `game/` oder `native/`. Die Epochenprüfung findet nichts.

### Phase 6: Windows-Port

Dieselben Paketversionen laufen auf Windows mit Forward+.

- **Reihenfolge:** A, C, B, H, F
- **Ergebnis:** `tram_core` für Windows, Asset-Packs mit S3TC und BPTC, Tastatur und Gamepad, höhere Qualitätsstufen, Installationspaket
- **Abnahme:** Alle Prüfungen laufen unter Windows. Ein Spielstand vom Handy lässt sich auf dem PC fortsetzen. Der Referenz-PC hält 60 Bilder je Sekunde.

Danach sind Potsdam, Frankfurt (Oder) und Erfurt reine Inhaltsarbeit.

## Prüfstand

Ausgeführt wurde alles am 25. Dezember 2026 auf einem Linux-Rechner ohne Grafikkarte mit der offiziellen Godot-Version 4.8.

| Prüfung | Ergebnis |
| --- | --- |
| Schemas | 11 Schemas entsprechen JSON Schema Draft 2020-12, alle Verweise lösen auf |
| Beispielpaket | Testfeld ohne Fehler und Warnungen, auch im Kanal `stable` |
| Regeln | 51 Codes mit 104 Gegenbeispielen. Jede der 103 Meldestellen wurde einzeln abgeschaltet, jedes Mal schlug ein Test an |
| SQLite | 53 Tabellen, JSON nach SQLite und zurück ohne Verlust, zwei Übersetzungen bytegleich |
| Paketbau | zwei Bauten bytegleich samt Signatur, ein geändertes Haus ändert nur das Pack seines Quadratkilometers, Datenbank und Manifest |
| Paketprüfung | fremder Schlüssel, unpassende Versionen, gekipptes Bit, geändertes Manifest, fehlende und zusätzliche Datei, drei schädliche Packs: alle abgelehnt |
| Neues Regelwerk | alle Signalnamen ausgetauscht, Paket gebaut und in der unveränderten App geöffnet |
| Engine | 118 Prüfungen in Godot 4.8 bestanden, ohne gebauten C++-Kern sind es 81. Darunter 600 Ticks mit allen Platzhaltern |
| C++-Kern | gleiche Werte wie GDScript an 5.000 zufälligen Stellen, Datenbank nur lesend und aus zwei Threads zugleich, Bau für Linux und Android arm64 |

**Nicht geprüft**

- Auf einem Android-Gerät und unter Windows lief noch nichts. Die Android-Bibliothek ist gebaut, aber nie gestartet worden.
- Zur Grafik gibt es keine Messung. Alle Budgets sind Annahmen.
- Es sind keine echten Stadtdaten eingelesen. Das Testfeld ist frei erfunden.
- Download, Fortsetzung und Umschalten von Paketen sind beschrieben, aber nicht umgesetzt.
- Der Signalkatalog ist gegen zwei Textfassungen der Verordnung abgeglichen, nicht gegen die amtlichen Zeichnungen. Die Zuordnung zu Wirkungen wie `stop` ist eigene Auslegung.
- Lizenzfragen hat niemand rechtlich geprüft.

## Offene Entscheidungen und Risiken

Phase 1 braucht das Referenzgerät und ein Ja zu den Rollen. Alles andere hat Zeit bis Phase 3, nur die Anfrage beim Betreiber sollte früh raus.

| Entscheidung | Gebraucht ab | Empfehlung |
| --- | --- | --- |
| Referenzgerät für Android | Phase 1 | ein vorhandenes Handy der Mittelklasse mit Vulkan, danach nicht mehr wechseln |
| Rollen A–H und Rekonstruktionsstufen 2 bis 4 | Phase 1 | Vorschlag übernehmen oder korrigieren |
| Anfrage bei der VBBr | Phase 3 | Signal- und Gleispläne, Geschwindigkeiten, Kurse, Spannung, Erlaubnis für Fahrzeugmodelle, Logos und Lackierung |
| Stichtag für `current` | Phase 3 | Tag der Datenerhebung. Der Ast zur Quenzbrücke ist seit [Dezember 2019](https://de.wikipedia.org/wiki/Straßenbahn_Brandenburg_an_der_Havel) ohne Betrieb und bekommt `out_of_service` |
| OpenStreetMap für die Gleise | Phase 3 | nein. Aus amtlichen Daten trassieren, dann bleibt der Gleisgraph frei von Share-Alike |
| Vertrieb der Pakete | Phase 4 | eigener Server zuerst, Google Play als zweite Quelle hinter derselben Schnittstelle. Das Format der Paketliste legt H dabei fest |
| Datenformat für Ton und Straßenverkehr | Phase 4 | fehlt noch, kommt als optionale Erweiterung des Vertrags |
| Stichtag für `historical` | Phase 5 | ein Tag in den 1980er-Jahren |

Für die 1980er spricht dreierlei: Es gilt durchgehend ein Signalregelwerk, die Ausgabe von 1976. Der [KT4D fährt seit dem 4. Oktober 1979](https://de.wikipedia.org/wiki/Straßenbahn_Brandenburg_an_der_Havel), Gotha-Wagen sind noch im Einsatz. Und die Überlandstrecke nach Kirchmöser gehört noch zum Netz, sie endete am 28. September 2002.

| Risiko | Woran es auffällt | Ausweg |
| --- | --- | --- |
| Grafik sprengt das Budget | Messung in Phase 1 über 33,3 ms | Entfernungen der Detailstufen senken, 3D-Auflösung senken, Compatibility vergleichen |
| Signalstandorte bleiben unbelegt | viele Meldungen S3 | unbelegte Signale weglassen und unsichtbar sichern, gezielt nachfragen |
| Kennlinien fehlen | Meldung V4 | begründete Annahme als `assumed`, in der App sichtbar |
| Rechte am Fahrzeugmodell ungeklärt | Meldung V5 | eigene Rekonstruktion ohne Logos und Herstellerzeichen |
| Neue Godot-Version ändert Verhalten | Prüfungen in der Engine schlagen fehl | Version bleibt festgeschrieben, ein Wechsel ist eine Vertragsänderung |
