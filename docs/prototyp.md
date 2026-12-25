# Prototyp Teil 3: Brandenburg an der Havel, Hauptbahnhof und Ring

Stand 25. Dezember 2026, App 0.1.0, Vertrag 1.1.0. Fahrbar ist der Ring vom Hauptbahnhof über Große Gartenstraße, Jacobstraße, Steinstraße, Neustädtischer Markt und Geschwister-Scholl-Straße, in beide Richtungen, dazu die Abzweige bis zum Kartenrand.

![Fahrerstand vor einer Weiche, die Tafel oben zeigt die Wege und die jetzige Lage](img/prototyp-weiche.jpg)

## Starten

| Weg | Was zu tun ist |
| --- | --- |
| Android | `Tramverse-Prototyp.apk` auf das Gerät kopieren und öffnen, Installation aus dieser Quelle erlauben. Ab Android 7, 64 Bit (arm64). Die App ist mit einem Testschlüssel signiert. |
| Windows | ZIP entpacken, `Tramverse.exe` starten. DLL und `.pck` müssen daneben liegen. |
| Godot 4.8 | `game/project.godot` öffnen und F5 drücken. Die C++-Bibliotheken und das Stadtpaket liegen bei. |

Beim ersten Start kopiert die App das Paket in ihren Datenordner und prüft Signatur und Prüfsummen. Danach läuft alles offline.

## Bedienen

| Bedienung | Touch | Tastatur |
| --- | --- | --- |
| Fahr- und Bremshebel | Hebel rechts ziehen, er rastet bei 0 ein | W, S |
| Gefahrbremse | roter Taster, noch einmal antippen löst sie im Stand | Rücktaste |
| Klingel, Sand | gedrückt halten | Leertaste, X |
| Türen freigeben, schließen | Taster links | T, G |
| Fahrtrichtung | R, 0, V, nur im Stand | F, R |
| Weiche | Weg auf der Tafel oben antippen, ab 150 m davor | Pfeile links, hoch, rechts |
| Feststellbremse, Stromabnehmer, Licht, Blinker, Warnblinker, Wischer | Leiste unten | P, U, L, Komma, Punkt, H, I |
| Blick | ziehen; zwei Finger zoomen | Maus ziehen, Mausrad |
| Kamera, Pause | oben rechts | C, Esc |

Unter Pause lassen sich Schienenzustand, Beladung, Weichenautomatik, Größe der Bedienflächen, Hebelseite, Grafik und Ton ändern.

![Fahrerstand vor der Haltestelle Große Gartenstraße](img/prototyp-fahrerstand.jpg)

![Außenkamera kurz vor dem Hauptbahnhof; das Fahrzeugmodell ist ein Platzhalter](img/prototyp-aussen.jpg)

## Was belegt ist und was nicht

| Bereich | Belegt | Abgeleitet | Angenommen oder Platzhalter |
| --- | --- | --- | --- |
| Gleis | Lage, Weichen, Kreuzungen, Spurweite (OpenStreetMap) | geglättete Trassierung, Fahrtrichtung aus der Lage zum Gegengleis | Weichenantrieb, Verschluss, Grundstellung |
| Halte | Name und Lage | Bahnsteigkante und nutzbare Länge an 16 von 22 Bahnsteigen | Haltepunkt 1,5 m vor dem Ende, Höhe 20 cm, übrige Bahnsteige |
| Geschwindigkeit | – | – | alles: 30 km/h Grundwert, Bögen nach 0,65 m/s² Seitenbeschleunigung, 15 km/h gegen die Spitze |
| Höhen | – | – | fehlen, das Gelände ist eben |
| Signale | – | – | keine im Spiel, die Standorte sind nicht belegt |
| Fahrplan | – | – | freie Fahrt auf zwei Prüffahrwegen, keine Linie |
| 48T | Länge, Breite, Leermasse, Leistung, Sitzplätze, Höchstgeschwindigkeit (Hersteller), Gelenk- und Achsabstände (Wikipedia, ungeprüft) | Überhang, größte Masse, Achslasten | Kennlinien, Laufwiderstand, rotierende Masse, Türlage, Pult, Modell, Töne |
| Stadt | Luftbild (DOP20) als Boden | Grundrisse aus der ALKIS-Gebäudekarte | Gebäudehöhen, Fassaden, Fahrdrahthöhe |

Die App nennt die Platzhalter dauerhaft oben rechts, am Fahrzeug und unter „Hinweise und Lizenzen“. Im Paket trägt jeder Wert seinen Nachweis (`meta_id`).

**Gleislage gegen das Luftbild.** Von 696 Messfenstern zeigen 158 ein eindeutiges Schienenpaar. Bei der Hälfte davon liegt die Achse höchstens 0,25 m daneben, bei 75 % höchstens 0,5 m, bei 95 % höchstens 1,3 m. Ein Bildpunkt misst 0,26 m. Werte und Skript: `data/brandenburg-havel/pruefung/`. OpenStreetMap kann selbst aus Luftbildern stammen, deshalb gilt die Lage weiter als einfach belegt.

## Aufbau

| Thema | Datei |
| --- | --- |
| Gleisgraph, Weichenwege, Objekte voraus | `game/systems/track/track_network.gd`, Geometrie in `native/tram_core` |
| Weichen: Stellen, Sperren, Auffahren, Rückfall | `game/systems/signals/switch_control.gd` |
| Gelenkkinematik | `game/systems/vehicles/articulation.gd`, `vehicle_path.gd` |
| Fahrdynamik und Haftung | `game/systems/vehicles/drive_dynamics.gd` |
| Fahrerstand und Touch | `game/systems/vehicles/cab_view.gd`, `touch/`, `game/core/touch/` |
| Takt, Halte, Führung | `game/systems/simulation/simulation.gd` |
| Kameras, Wetter, Töne | `game/systems/rendering/` |
| Kacheln, Pakete | `game/systems/map/chunk_streaming.gd`, `game/systems/packages/city_packages.gd` |
| Fahrzeugdaten | `vehicles-src/skoda-48t/` |
| Stadtdaten und Import | `data/brandenburg-havel/`, `configs/import/`, `docs/geoimport.md` |

**Kinematik.** Jeder Radsatz steht auf der Gleisachse, der Achsstand ist die Sehne zwischen beiden. Die Wagenkästen sind starr und in den Gelenken geschlossen. Das Mittelteil folgt seinem starren Drehgestell, die Endwagen liegen auf Gelenk und Drehzapfen. Der Rechenweg gilt auch für Jakobsdrehgestelle und schwebende Kästen.

**Auffahren.** Kommt ein Fahrzeug stumpf aus dem Zweig, der nicht eingestellt ist, stellen die Räder die Weiche um. Eine Rückfallweiche geht danach in ihre Grundstellung zurück. Eine verschlossene Weiche ist beschädigt und lässt sich nicht mehr stellen.

**Bremsen.** Alle Drehgestelle bremsen im Verhältnis ihrer Last. Die elektrodynamische Bremse geht vor und klingt unter 7 km/h aus, die Scheibenbremse füllt auf. Bei Gefahr kommen Magnetschienenbremse und Sand dazu. Die Haltestellenbremse legt sich im Stand ein, sperrt mit den Türen das Anfahren und löst erst, wenn die Zugkraft das Fahrzeug am Hang hält. Der Federspeicher wirkt als Feststellbremse.

**Haftung.** Trocken nach Curtius und Kniffler, bei Regen 62 %, bei Schnee 40 % davon. Die Abschläge sind Annahmen. Übersteigt die geforderte Kraft die Haftung, gleiten oder schleudern die Räder dieses Drehgestells, bis der Schutz die Kraft zurücknimmt.

## Geprüft

Ausgeführt am 25. Dezember 2026 unter Linux mit Godot 4.8 stable: 59 Python-Tests, dazu in der Engine 22.382 Einzelprüfungen für Gleis, Fahrzeug und Bedienflächen und 22 an der ganzen App.

| Prüfung | Ergebnis |
| --- | --- |
| Gelenke, Achsstände, Kastenlängen auf beiden Ringen | Fehler höchstens 0,00024 mm |
| Ausdrehwinkel der Drehgestelle | höchstens 7,9° (laut Quelle möglich: 15°), Mittelteil 0° |
| Knick im Gelenk | höchstens 17,5° |
| Runde mit neun Halten, einfacher Regler | 8:46 und 9:02 Minuten, kein Halt verpasst |
| Vergleich mit eigener Runge-Kutta-Rechnung in Python | Zeiten, Wege und Geschwindigkeiten auf 2 % gleich |
| Gefahrbremsweg leer, trocken, aus 30, 50, 70 km/h | 10,8 m, 30,5 m, 60,8 m; BOStrab Anlage 2 erlaubt 17, 39, 69 m |
| Ausfall je einer Bremse | Wege unter Tabelle 1 derselben Anlage |
| Gefahrbremsweg aus 50 km/h bei Regen, Schnee | 33,5 m, 38,7 m |
| 60 Promille, voll beladen | hält, fährt ohne Zurückrollen an |
| Hebel und Klingel mit zwei Fingern, 24 Anordnungen der Bedienflächen | gleichzeitig bedienbar, keine Überdeckung |
| Linux-Export | mit OpenGL gestartet, mit Maus und Tastatur gefahren |
| Windows-Export | unter Wine 12.0-rc3 mit OpenGL gestartet und gefahren; mit Software-Vulkan stürzte Wine bei einem früheren Stand beim Losfahren ab |
| Android, virtuelles Gerät (Android 11, x86_64-Bau, OpenGL) | Installation, Paketprüfung, Start, Türen, Anfahren, Gefahrbremse, Pause und Kamerawechsel per Touch (Stand vor den letzten beiden Anzeigekorrekturen: Schatten und Weichentafel) |
| Android-APK für Handys (arm64) | gebaut, Signatur geprüft, nirgends gestartet |

Die Bremskennlinien sind so gewählt, dass sie die BOStrab einhalten. Die Tabelle belegt also die Rechnung, nicht das echte Fahrzeug.

**Nicht geprüft:** ein echtes Android-Gerät, die arm64-APK überhaupt, ein echter Windows-PC, eine echte Grafikkarte, Bildrate, Wärme, Ton. Alle Bilder stammen von einem Software-Renderer.

**Vulkan auf Android ist offen.** Mit dem Vulkan-Treiber des virtuellen Geräts stürzte die App ab, ohne Vulkan lief sie. Handys mit Vulkan nehmen den Mobile-Renderer, und der lief auf Android noch nie. Ob der Absturz am Treiber des virtuellen Geräts liegt, ist nicht geklärt.

## Grenzen

- Kein weiterer Verkehr, keine Fahrgäste, kein Straßenverkehr.
- Ohne Vulkan (OpenGL) gibt es keine Schatten, weil Godot die Szene mit Schatten dort deutlich zu hell zeichnet.
- Steigungen rechnet und prüft das Testfeld (20 Promille). In Brandenburg fehlen die Höhen.
- Das Umsetzen in den hinteren Fahrerstand entfällt, der 48T hat nur einen. Rückwärts fahren geht.
- Fahrleitungsmasten und Bäume fehlen, weil Standorte fehlen.
- Je Programmstart lässt sich ein Paket einbinden. Eine Paketauswahl folgt mit dem Paket-Manager.

## Selbst bauen

```sh
pip install -r tools/requirements.txt
python tools/tv.py keygen ~/.tramverse-keys
python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data data/brandenburg-havel --out packages-src/brandenburg-havel-current
python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot <godot> --bundle
GODOT=<godot> python -m pytest tests
<godot> --headless --path game --export-debug Android Tramverse-Prototyp.apk
<godot> --headless --path game --export-release Windows Tramverse.exe
```

`--bundle` legt das Paket nach `game/packages` und tauscht den Prüfschlüssel der App gegen den zu deinem privaten Schlüssel. Der private Schlüssel bleibt außerhalb des Projekts. Für Android braucht Godot in den Editor-Einstellungen das Android-SDK und ein Java-SDK, sonst nichts: Die native Bibliothek liegt bei.

Bilder aufnehmen: `game/tests/app_bilder.gd`.

## Änderungen am Vertrag 1.1.0

Alle Felder sind neu und freiwillig, Pakete nach 1.0.0 bleiben lesbar.

- Fahrzeugprofil: `brake_control` (Sollverzögerungen, Ruck, Türfreigabe) und `visual.part_nodes` (Türen, Radsätze, Lampen, Stromabnehmer).
- Fahrerstand: Funktion `parking-brake`, Anzeigen `stop-brake`, `parking-brake`, `emergency-brake`.
- GDScript: `TvVehicleState.frames` und die Bremsanteile, `TvTrackApi.objects_ahead`, `TvSignalApi.switch_view` und `switch_trailed`, `TvSimulationApi.message`, `set_conditions` und `set_auto_switches`, `TvRenderApi.set_view` und `steer_view`, `TvSnapshot.rail` und `guidance`, neue Klassen `TvTrackObject`, `TvSwitchView`, `TvGuidance`.
- Fahrzeuge liegen einmal unter `vehicles-src/` und kommen beim Import ins Paket.
- Netze: Format TVM2 mit Farben, Texturen und mehreren Flächen statt TVM1.

## Native Fahrpläne in der Android-App

Im Startmenü oder während der Pause **Fahrpläne** antippen, Stadt wählen und Haltestelle suchen. Die Tafel beginnt bei der lokalen Gerätezeit (für die vier Städte die deutsche Ortszeit verwenden). Die Tasten verschieben den Beginn um Stunden und Tage innerhalb der Gültigkeit. „(+1)“ steht für den Folgetag. Zurück führt wieder ins Start- oder Pausenmenü. Die Sollzeiten sind offline und von der Simulationsuhr unabhängig. Die drei zusätzlichen Städte enthalten nur Fahrpläne. Der Brandenburg-Ring bleibt freie Fahrt.

Zur Aktualisierung aus dem Projektstamm für jede Stadt den GTFS-Konverter ausführen, zum Beispiel:

```sh
python tools/gtfs_to_tramverse.py vbb.zip --source vbb --city potsdam --godot-dir game/app/boards --force
godot --headless --path game --import
godot --headless --path game --script res://tests/app_tests.gd
godot --headless --path game --export-debug Android ../Tramverse-Android-arm64.apk
```

Der Schalter --force ersetzt auch die jeweilige Importdatei. Bei aktualisierten Fahrplänen das Testdatum in game/tests/app_tests.gd gegen die Gültigkeit prüfen. Die signierten Stadtpakete bleiben getrennt. Git muss die Originalbytes unter game/packages erhalten. Für Android braucht Godot 4.8 passende Exportvorlagen, JDK und Android-SDK mit Build-Tools 36.1.0. Der Testexport verwendet einen lokalen Debug-Schlüssel. Ein installiertes Paket mit gleicher App-ID und anderer Signatur lässt sich damit nicht aktualisieren.

Daten aus den offiziellen [VBB](https://unternehmen.vbb.de/digitale-services/datensaetze/)- und [VMT](https://www.vmt-thueringen.de/service/open-data/)-Feeds unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), nach Stadt und Straßenbahn gefiltert und für die Anzeige umgerechnet. Betreiber, Datum und Datenquelle stehen pro Stadt in den JSON-Metadaten.
