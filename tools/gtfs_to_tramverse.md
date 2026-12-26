# GTFS für Tramverse

Python 3.11 oder neuer. Der Konverter arbeitet offline mit den sechs Standardmodulen csv, json, zipfile, math, argparse und datetime. Die Tests im Repository verwenden zusätzlich dessen vorhandene Testumgebung.

## Aufruf

Aus dem Repository mit bereits heruntergeladenen ZIPs oder entpackten GTFS-Verzeichnissen starten. Der Zielordner muss existieren. Ohne `--force` bleiben bestehende Ausgaben geschützt.

```powershell
python tools/gtfs_to_tramverse.py vbb.zip --source vbb --city brandenburg --stops brandenburg-stops.json
python tools/gtfs_to_tramverse.py vbb.zip --source vbb --city potsdam --stops potsdam-stops.json
python tools/gtfs_to_tramverse.py vbb.zip --source vbb --city cottbus --stops cottbus-stops.json
python tools/gtfs_to_tramverse.py vbb.zip --source vbb --city frankfurt-oder --stops frankfurt-oder-stops.json
python tools/gtfs_to_tramverse.py vmt.zip --source vmt --city erfurt --stops erfurt-stops.json
python tools/gtfs_to_tramverse.py feed --custom-agency "Name oder ID" --package-id beispiel-current --source https://example.org/feed --license dl-de-by-2.0
```

Die Stadtprofile filtern nach Betreiber und Typ 0 oder 900. Liniennummern werden nicht fest vorgegeben. `--custom-agency` ersetzt den Namensfilter. Bei einer eigenen Stadt auch `--package-id` angeben. Der Paketvertrag legt Europe/Berlin fest.

`--source vbb` und `--source vmt` bestätigen die Herkunft aus dem jeweiligen offiziellen Download und setzen Herausgeber, URL und CC-BY-4.0. Nur bei passenden Originalarchiven nutzen. Alternativ eine URL und `--license` angeben. Ohne diese Angaben nutzt das Werkzeug verfügbare Feed-Metadaten. Eine fehlende Lizenz bleibt unbekannt. Das GTFS-Format garantiert kein Lizenzfeld.

- [VBB Verkehrsverbund Berlin-Brandenburg GmbH](https://unternehmen.vbb.de/digitale-services/datensaetze/) · [Download](https://unternehmen.vbb.de/gtfs)
- [VMT GmbH](https://www.vmt-thueringen.de/service/open-data/) · [Download](https://www.vmt-thueringen.de/fileadmin/VMT_Redaktion/OPEN_DATA/VMT_GTFS.zip)
- [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) · Bearbeitung durch Filterung, Zeitumrechnung und Kursableitung. Für eigene Graphen deren Quellen und Nutzungsrechte separat nachweisen.

## Stadtdatei und Fahrplan

`--output-dir` bestimmt das Ziel für `<package_id>-timetable.json`. Dieses eigenständige Importdokument trägt `format=tramverse.gtfs-import` und enthält den Header `metadata`, Linien nach route_id, Dienste nach service_id, Steige nach stop_id, chronologische Fahrten, Kurse und unvollständige Fahrten. Godot 4 kann das Dokument mit `JSON.parse_string(FileAccess.get_file_as_string(path))` laden. IDs sind Strings. Die Spiellaufzeit von Tramverse verwendet die weiter unten beschriebene Paketübersetzung und die gebaute Netzwerkdatenbank.

- `trips[].stop_ids[i]` gehört zu `calls[i]` mit Ankunft und Abfahrt in Sekunden ab Betriebstag. 25:10:00 bleibt 90600. Zeiten mit timepoint=0 sind über approximate_indices gekennzeichnet. Fehlende, rückläufige oder nicht eindeutige Zeiten werden nicht interpoliert. Die Fahrt bleibt in incomplete_trips. Taktvorlagen in frequencies.txt für ausgewählte Fahrten stoppen den Export.
- Die Dienstgruppen enthalten ISO-Kalendertage nach Anwendung aller Hinzufügungen und Ausnahmen. `--days tage.json` ergänzt belegte regionale Zuordnungen, beispielsweise `{"2026-12-25":["holiday","vacation"]}`. Erlaubt sind holiday, school und vacation. Feiertage gehören dann auch zu sunday_holiday. Ohne Zusatzdaten wird kein Ausnahmegrund geraten.
- Ein Kurs gilt nur innerhalb derselben service_id und block_id. Ohne block_id werden passende Fahrten am selben Endpunkt mit der kürzesten nichtnegativen Wendezeit bis `--max-turn 1800` Sekunden verkettet. Übereinstimmung erfordert gleiche parent_station oder ersatzweise gleiche stop_id. Blocklücken ohne Anschluss führen zu getrennten Kursen. Kurs-IDs sind lokal, keine tatsächlichen Dienstnummern. turns enthält Zeitabstände aus dem Feed.
- Betriebshofbewegungen werden nur ausgewiesen, wenn eine vorhandene Fahrt am ausdrücklich zugeordneten Betriebshof beginnt oder endet. Keine Leerfahrten oder erdachten Zeiten. Eine benachbarte öffentliche Haltestelle belegt keine Betriebshoffahrt.

## Gleiszuordnung

`--stops` akzeptiert ein Array oder das folgende Objekt. Das Beispiel ist synthetisch. Die Eingabe verwendet WGS84 in Dezimalgrad. Lokale Meterkoordinaten der Tramverse-Gleisdatei dürfen nicht als Breiten- und Längengrad eingelesen werden.

```json
{
  "package_id": "beispiel-current",
  "stops": [
    {"track_node_id":"nd-a","platform_id":"pf-a","lat":52.0,"lon":13.0,"gtfs_stop_id":"A","platform_code":"1"},
    {"track_node_id":"nd-b","platform_id":"pf-b","lat":52.001,"lon":13.0,"gtfs_stop_id":"B"}
  ],
  "depots": {"A":"Testbetriebshof"},
  "vehicle_ids": ["vh-test"],
  "paths": [
    {"route_id":"R","platform_ids":["pf-a","pf-b"],"route":[{"segment_id":"sg-test","travel":"forward"}]}
  ]
}
```

Haversine-Abstand mit `--radius 35` Metern. Explizite GTFS-ID vor passendem Steigcode vor rein räumlicher Zuordnung. Gleichrangige Alternativen bleiben offen. Bei mehreren nahen Knoten und über 35 m wird auch bei erfolgreicher Auflösung gewarnt. distance_m bezieht sich bei offenen Fällen auf den nächsten Knoten. Ohne Graph sind alle Zuordnungen offen. Keine Koordinaten werden ergänzt.

## Paketexport für Vertrag 1.1.0

Der Vertrag verbietet zusätzliche Headerfelder und verlangt vollständige Fahrwege. Deswegen entstehen bei `--package-dir` zusätzlich eine strikte timetable.json und provenance/gtfs.json. In einem leeren Arbeitsordner mit bestehendem Unterordner provenance ausführen. Die normalen Stadtdateien getrennt halten.

```powershell
python tools/gtfs_to_tramverse.py vbb.zip --city potsdam --source vbb --stops potsdam-stops.json --track track.json --package-dir staging --retrieved-on 2026-12-25
```

Das Abrufdatum durch das tatsächliche Datum ersetzen. Für jede Kombination aus route_id und geordneter Bahnsteigliste ist ein eindeutiger Fahrweg erforderlich. Fahrzeugfreigaben, Strecken und Bahnsteige liefert der zuständige Stadtgraph. Der Export kontrolliert Referenzen, Richtung, Status, zusammenhängende Segmente und Haltepositionen. Vor dem Paketbau beide Dateien in die vorgesehene Paketquelle übernehmen und mit `python tools/tv.py validate <Paketquelle>` auch Spurweite, Geschwindigkeiten, Weichen und übrige Paketregeln prüfen. Generierte Paketordner nicht von Hand überschreiben. Die Mehrdateiausgabe ist bei Datenträgerfehlern nicht atomar.

Tests aus dem Repository mit `python -m pytest tests/test_gtfs_to_tramverse.py`.

## Smartphone · lokale Abfahrtstafel

```sh
python tools/gtfs_to_tramverse.py vbb.zip --city potsdam --source vbb --mobile
```

Die beiden Vorlagen mobile_timetable.py und mobile_timetable.html neben dem Konverter lassen. Pro Stadt entsteht zusätzlich eine eigenständige Datei wie potsdam-current-timetable.html. Nur diese HTML-Datei aufs Gerät kopieren und in einem Browser mit JavaScript öffnen. Manche Dateivorschauen, insbesondere unter iOS, führen kein JavaScript aus. Keine Installation, kein Abruf von Fahrplandaten und kein Standortzugriff. Das HTML gehört außerhalb der Godot-Stadtpakete.

Die Suche fasst gleichnamige Haltestellen zusammen. Die Liste zeigt bei vorhandenen Angaben den Steig. Das Zeitfenster beginnt bei der gewählten Berliner Ortszeit, „Jetzt“ aktualisiert sie einmalig. Die nächsten 24 Fahrplanstunden berücksichtigen Nachtfahrten früherer Betriebstage. Bei Zeitumstellung werden doppelte Ortszeiten nicht unterschieden. Ohne Echtzeitdaten sind Verspätungen und kurzfristige Ausfälle unbekannt. Außerhalb der Gültigkeit ein passendes Datum auswählen.

Die mobile Ansicht nutzt nur vollständige Fahrten, überspringt letzte Halte und pickup_type=1 und berücksichtigt stop_headsign. Bei Bedarf enthalten die Importfahrten die zusätzlichen Arrays pickup_types und stop_headsigns in Haltereihenfolge. Der Paketvertrag bleibt unverändert. Die Abfahrtslisten sind je Haltestellenname in separaten Datenblöcken eingebettet. Der Browser lädt die gesamte Datei, parst aber nur die gewählte Liste und baut je Schritt maximal zwölf weitere Zeilen auf.
