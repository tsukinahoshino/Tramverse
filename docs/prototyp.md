# Prototyp Teil 4 und 5: Brandenburg an der Havel, Linie 6 und Ring

Stand 25. Dezember 2026, App 0.1.0, Vertrag 1.2.0, Stadtpaket 0.2.0. Fahrbar sind der Ring um den Hauptbahnhof in beide Richtungen, die Linie 6 in beide Richtungen, soweit sie im Kartenausschnitt liegt, und die Abzweige bis zum Kartenrand.

![Fahrerstand vor einer Weiche, die Tafel oben zeigt die Wege und die jetzige Lage](img/prototyp-weiche.jpg)

## Starten

| Weg | Was zu tun ist |
| --- | --- |
| Godot 4.8 | `game/project.godot` öffnen und F5 drücken. Die C++-Bibliotheken und das Stadtpaket liegen bei. |
| Android, Windows | APK und EXE selbst exportieren, siehe „Selbst bauen“. Gebaut am 26. Dezember 2026 mit Godot 4.8, beiden Städten und einem Testschlüssel: Die EXE fährt unter Wine 12, das APK ist signiert, lief aber noch auf keinem Gerät. |

Beim ersten Start kopiert die App das Paket in ihren Datenordner und prüft Signatur und Prüfsummen. Danach läuft alles ohne Netz und ohne Konto.

## Spielmodi

| Modus | Inhalt |
| --- | --- |
| Freie Fahrt | Ohne Zeiten. Fahrweg, Tageszeit, Wetter, Verkehr, Fahrgäste und Weichenautomatik sind wählbar. |
| Fahrplan | Linie 6 Montag bis Freitag nach den Zeiten der VBBr: Fahrt wählen, Halte abfertigen, Fahrgastwechsel, Verspätung, Punkte, Abschlussbericht. |
| Karriere | Fünf Dienste, ab 60 Punkten ist der nächste offen. |
| Historisch | Es gibt noch kein historisches Paket. Die Seite erklärt, was dafür belegt sein muss. |
| Betriebshof | Abfahrtkontrolle am Fahrzeug. Die Liste ist eine Spielregel. |
| Arbeitswagen | Noch nicht spielbar, weil Fahrzeug und Einsatz nicht belegt sind. |
| Erkundung | Freie Kamera über der Stadt, Bahnen und Straßenverkehr laufen. |
| Stadtpakete | Pakete laden, prüfen und entfernen. |

Der Fahrplan gilt vom 13. bis 31. Dezember 2026. Außerhalb davon nimmt die App den letzten Betriebstag im Paket. **Die Nutzungsrechte an den Fahrplantabellen der VBBr sind nicht geklärt.** Vor einer Veröffentlichung des Pakets ist die Erlaubnis einzuholen.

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

Bei Dämmerung, Nacht, Regen, Schnee oder Nebel ist das Fahrlicht beim Übernehmen schon an, außer in der Abfahrtkontrolle. Unter Pause lassen sich Wetter (außer in der Karriere), Weichenautomatik, Größe der Bedienflächen, Hebelseite, Grafik und Ton ändern.

![Fahrerstand bei Regen mit Wischer und Tropfen auf der Scheibe](img/prototyp-fahrerstand.jpg)

![Außenkamera am Neustädtischen Markt; das Fahrzeugmodell ist ein Platzhalter](img/prototyp-aussen.jpg)

## Grafik

| Stufe | Unterschied |
| --- | --- |
| Niedrig | ohne Schatten, Glühen und 3D-Schienen, 67 % Bildauflösung |
| Mittel (Vorgabe Android) | Schatten, Glühen, 3D-Schienen, Kantenglättung 2×, auf Handys 85 % Bildauflösung |
| Hoch (Vorgabe Windows) | dazu Kontaktschatten (SSAO), Kantenglättung 4×, volle Auflösung, Spiegelung des Pults in der Frontscheibe |
| Ultra | dazu indirektes Licht (SSIL, nur Forward+), FXAA, größere Sichtweiten |

Der Mobile-Renderer, den Android nimmt, kann weder SSAO noch SSIL. Texturen für Asphalt, Kopfsteinpflaster, Gehweg, Beton, Schotter, Rasen, Klinker, Putz und Platte rechnet `tools/godot/make_textures.py` (Farbe, Normale, Rauheit, Verschattung). Es sind keine Fotos.

## Stadtpakete

Unter „Stadtpakete“ nimmt die App die Adresse eines Paketverzeichnisses. Sie zeigt Version, Epoche und Größe, lädt mit Fortschritt, setzt abgebrochene Downloads fort, prüft SHA-256 und Signatur, lehnt ältere Versionen ab und entfernt Pakete wieder. Ein eigenes Verzeichnis entsteht so:

```sh
python tools/tv.py catalog dist
python tools/tv.py serve dist --port 8000
```

Einen öffentlichen Paketserver gibt es nicht. Je Programmstart wird ein Paket eingebunden; ein Wechsel braucht einen Neustart.

## Was belegt ist und was nicht

| Bereich | Belegt | Abgeleitet | Angenommen oder Platzhalter |
| --- | --- | --- | --- |
| Gleis | Lage, Weichen, Kreuzungen, Spurweite (OpenStreetMap) | geglättete Trassierung, Fahrtrichtung aus der Lage zum Gegengleis | Weichenantrieb, Verschluss, Grundstellung |
| Halte | Name und Lage | Bahnsteigkante und nutzbare Länge an 16 von 22 Bahnsteigen | Haltepunkt 1,5 m vor dem Ende, Höhe 20 cm, übrige Bahnsteige |
| Geschwindigkeit | – | – | alles: 30 km/h Grundwert, Bögen nach 0,65 m/s² Seitenbeschleunigung, 15 km/h gegen die Spitze |
| Höhen | – | – | fehlen, das Gelände ist eben |
| Signale | – | – | in Brandenburg keine sichtbar, die Standorte sind nicht belegt; die Sicherung läuft unsichtbar |
| Fahrplan | Fahrzeiten der Linie 6 (VBBr) | Kurse | Fahrzeug je Kurs, Umläufe, Fahrgastzahlen |
| Straßenverkehr | Stellen, an denen Straßen und Wege das Gleis queren (OpenStreetMap) | – | kurze Straßenstücke quer zum Gleis, höchstens 35 m je Seite; Menge, Tempo, Busanteil, Spurlage |
| 48T | Länge, Breite, Leermasse, Leistung, Sitzplätze, Höchstgeschwindigkeit (Hersteller), Gelenk- und Achsabstände (Wikipedia, ungeprüft) | Überhang, größte Masse, Achslasten | Kennlinien, Laufwiderstand, rotierende Masse, Türlage, Pult, Modell, Töne |
| Stadt | Luftbild (DOP20) als Boden | Grundrisse aus der ALKIS-Gebäudekarte | Gebäudehöhen, Fassadenart (Putz, Klinker, Platte), Fahrdrahthöhe, Masten, Borde, Wartehäuschen, Bäume |

Die App nennt die Platzhalter dauerhaft oben rechts, am Fahrzeug und unter „Hinweise und Lizenzen“. Im Paket trägt jeder Wert seinen Nachweis (`meta_id`). Die Gebäude sind **kein LoD2**: Sie sind aus dem Kartenbild nachgezeichnet und haben feste angenommene Höhen.

**Gleislage gegen das Luftbild.** Von 696 Messfenstern zeigen 158 ein eindeutiges Schienenpaar. Bei der Hälfte davon liegt die Achse höchstens 0,25 m daneben, bei 75 % höchstens 0,5 m, bei 95 % höchstens 1,3 m. Ein Bildpunkt misst 0,26 m. Werte und Skript: `data/brandenburg-havel/pruefung/`. OpenStreetMap kann selbst aus Luftbildern stammen, deshalb gilt die Lage weiter als einfach belegt.

## Aufbau

| Thema | Datei |
| --- | --- |
| Gleisgraph, Weichenwege, Objekte voraus | `game/systems/track/track_network.gd`, Geometrie in `native/tram_core` |
| Weichen, eingleisige Abschnitte, Vorrang an Kreuzungen | `game/systems/signals/` |
| Gelenkkinematik, Fahrdynamik und Haftung | `game/systems/vehicles/articulation.gd`, `drive_dynamics.gd` |
| Federung, Querkräfte, Entgleisen, Zusammenstoß | `game/systems/vehicles/ride.gd`, `rail_vehicles.gd` |
| Fahrerstand und Touch | `game/systems/vehicles/cab_view.gd`, `touch/`, `game/core/touch/` |
| Takt, KI-Bahnen, Fahrgäste, Straßenverkehr, Bewertung | `game/systems/simulation/` |
| Fahrplan | `game/systems/timetable/` |
| Licht, Wetter, Materialien, Streckendetails | `game/systems/rendering/`, Shader in `shaders/` |
| Menüs, HUD | `game/app/` |
| Kacheln, Pakete, Download | `game/systems/map/chunk_streaming.gd`, `game/systems/packages/` |
| Stadtdaten und Import | `data/brandenburg-havel/`, `configs/import/`, `docs/geoimport.md` |

**Kinematik.** Jeder Radsatz steht auf der Gleisachse, der Achsstand ist die Sehne zwischen beiden. Die Wagenkästen sind starr und in den Gelenken geschlossen. Das Mittelteil folgt seinem starren Drehgestell, die Endwagen liegen auf Gelenk und Drehzapfen. Der Rechenweg gilt auch für Jakobsdrehgestelle und schwebende Kästen.

**Auffahren.** Kommt ein Fahrzeug stumpf aus dem Zweig, der nicht eingestellt ist, stellen die Räder die Weiche um. Eine Rückfallweiche geht danach in ihre Grundstellung zurück. Eine verschlossene Weiche ist beschädigt und lässt sich nicht mehr stellen.

**Bremsen.** Alle Drehgestelle bremsen im Verhältnis ihrer Last. Die elektrodynamische Bremse geht vor und klingt unter 7 km/h aus, die Scheibenbremse füllt auf. Bei Gefahr kommen Magnetschienenbremse und Sand dazu. Die Haltestellenbremse legt sich im Stand ein, sperrt mit den Türen das Anfahren und löst erst, wenn die Zugkraft das Fahrzeug am Hang hält. Der Federspeicher wirkt als Feststellbremse.

**Haftung und Sicht.** Trocken nach Curtius und Kniffler, bei Regen 62 %, bei Schnee 40 % davon. Die Abschläge sind Annahmen. Übersteigt die geforderte Kraft die Haftung, gleiten oder schleudern die Räder dieses Drehgestells, bis der Schutz die Kraft zurücknimmt. Die Sicht sinkt bei Regen auf 500 m, bei Schnee auf 300 m, bei Nebel auf 80 m. Bei Schnee und Nebel fahren die KI-Bahnen deshalb langsamer.

**Federung.** Jeder Aufbau federt, nickt und wankt über seinen Fahrwerken (`ride.gd`). Im Bogen lehnt er sich nach außen, beim Bremsen taucht die Front ein, kleine Gleislagefehler regen ihn an. Auf dem Brandenburger Ring sind es bei zulässiger Fahrt höchstens 1,2 Grad und 11 mm. Die Kamera im Fahrerstand sitzt im Aufbau und bewegt sich mit.

**Entgleisen.** Aus Tempo, Krümmung und Überhöhung folgt die Querkraft je Fahrwerk. Hebt das innere Rad länger als 0,25 s ab, entgleist das Fahrzeug, rutscht mit Reibung 0,35 aus und die Fahrt ist zu Ende. Bei 1000 mm Spur und 25 m Radius liegt die Grenze bei rund 35 km/h. Auf dem Ring werden bei zulässiger Fahrt höchstens 17 % der Kippgrenze erreicht. Umkippen wird als Entgleisen dargestellt.

**Zusammenstoß.** Trifft ein Fahrzeugende auf eine andere Bahn, tauschen beide Impuls aus, die getroffene Bahn wird angeschoben. Ab 7 m/s Aufprall entgleisen beide. Das Gleisende wirkt wie ein fester Prellbock. An Kreuzungen und beim Einfahren aus einem Weichenzweig gibt es noch keinen Aufprall, ebenso nicht mit Autos. Schwerpunkt, Federraten, Dämpfung, Stoßzahl und Grenzwerte sind Annahmen, kein Hersteller nennt sie.

**Verkehr.** Autos, Busse und Fußgänger halten an gesteuerten Kreuzungen bei Gelb und Rot, an den anderen, wenn eine Bahn kommt oder dort steht. Bahnen bremsen nicht für sie. Unter sich kennen die Autos keine Vorfahrt. Verkehr läuft nur im Umkreis von 300 m. In Brandenburg fährt er nur auf kurzen Stücken an den Querungen, ein Straßennetz gibt es noch nicht. Gesteuerte Kreuzungen hat nur das Testfeld, in Brandenburg sind weder Ampeln noch Signale belegt.

## Geprüft

Ausgeführt am 25. Dezember 2026 unter Linux mit Godot 4.8 stable: 61 Python-Tests. Sie starten in der Engine 22.382 Einzelprüfungen für Gleis, Fahrzeug und Bedienflächen, 36 GUT-Tests (Routing, Weichenreservierung, Fahrplan, Verkehr, Paketprüfung), 59 Prüfungen an der ganzen App und einen Durchlauf des Paket-Managers mit Testserver (Laden, Abbrechen, Fortsetzen, manipulierte Dateien, offline, Entfernen).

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
| Bilder bei Tag, Dämmerung, Nacht, Regen, Schnee, Nebel | mit Software-Vulkan gerendert und angesehen |

Die Bremskennlinien sind so gewählt, dass sie die BOStrab einhalten. Die Tabelle belegt also die Rechnung, nicht das echte Fahrzeug.

**Nicht geprüft:** ein echtes Android-Gerät, ein echter Windows-PC, eine echte Grafikkarte, Exporte dieses Standes, Bildrate, Speicherbedarf und Wärme auf einem Gerät, Ton. Alle Bilder stammen von einem Software-Renderer.

Beim Stand von Teil 3 liefen noch ein Linux- und ein Windows-Export (unter Wine) und ein x86-Bau in einem virtuellen Android-Gerät mit OpenGL. **Vulkan auf Android ist offen:** Mit dem Vulkan-Treiber des virtuellen Geräts stürzte die App damals ab, ohne Vulkan lief sie.

## Grenzen

- Ohne Vulkan (OpenGL) gibt es keine Schatten, weil Godot die Szene mit Schatten dort deutlich zu hell zeichnet.
- Steigungen rechnet und prüft das Testfeld (20 Promille). In Brandenburg fehlen die Höhen.
- Das Umsetzen in den hinteren Fahrerstand entfällt, der 48T hat nur einen. Rückwärts fahren geht.
- Sichtbare Signale gibt es nur im erfundenen Testfeld, dort mit der Aufschrift „frei erfunden“. Das Testfeld liegt der App nicht bei.

## Selbst bauen

```sh
pip install -r tools/requirements.txt
python tools/fetch_gut.py
python tools/tv.py keygen ~/.tramverse-keys
python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data data/brandenburg-havel --out packages-src/brandenburg-havel-current
python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot <godot> --bundle
GODOT=<godot> python -m pytest tests
<godot> --headless --path game --export-debug Android Tramverse-Prototyp.apk
<godot> --headless --path game --export-release Windows Tramverse.exe
```

`--bundle` legt das Paket nach `game/packages` und tauscht den Prüfschlüssel der App gegen den zu deinem privaten Schlüssel. Der private Schlüssel bleibt außerhalb des Projekts. Für Android braucht Godot in den Editor-Einstellungen das Android-SDK und ein Java-SDK, sonst nichts: Die native Bibliothek liegt bei. Godot 4.8 verlangt im SDK `platform-tools`, `build-tools;36.1.0` und die Kommandozeilenwerkzeuge unter `cmdline-tools/latest`. Für `--export-release Android` gehört der Signaturschlüssel in `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` und `_PASSWORD`. Neben `Tramverse.exe` müssen `Tramverse.pck` und die DLL liegen bleiben.

Bilder aufnehmen: `game/tests/app_bilder.gd`.

## Änderungen am Vertrag

**1.2.0** (Teil 4 und 5): Signale mit Wirkung, Sicherungstechnik (eingleisige Abschnitte, Vorrang an Kreuzungen), Straßen (`roads.json`), Fahrplan mit Kursen, neue Klassen `TvRouteElement` und `TvTrip`, Paket-Manager mit Download in `TvPackageApi`.

**1.1.0** (Teil 3): Alle Felder neu und freiwillig, Pakete nach 1.0.0 bleiben lesbar. Fahrzeugprofil: `brake_control` und `visual.part_nodes`. Fahrerstand: Funktion `parking-brake`, Anzeigen `stop-brake`, `parking-brake`, `emergency-brake`. Netze: Format TVM2 statt TVM1.
