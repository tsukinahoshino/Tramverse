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
| Arbeitswagen | Zehn Arbeitstriebwagen, acht in Brandenburg und zwei in Potsdam. Wagen, Auftrag und Fahrweg wählen, Gerät einschalten und die Strecke im Tempobereich abfahren. Siehe unten. |
| Abfahrtstafeln | Abfahrten offline für Brandenburg, Potsdam, Cottbus, Frankfurt (Oder) und Erfurt. |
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
| Gerät am Arbeitswagen | Tafel links antippen | E |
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

Der Mobile-Renderer, den Android nimmt, kann weder SSAO noch SSIL. Asphalt, Kopfsteinpflaster, Beton, Schotter, Rasen, Putz, Rinde und Laub stammen aus Fotos von [ambientCG](https://ambientcg.com) (CC0) und werden mit `tools/godot/photo_textures.py` umgerechnet. Gehweg, Klinker und Platte rechnet `tools/godot/make_textures.py`. Keins der Fotos zeigt Brandenburg oder Potsdam, dafür gibt es nur das Luftbild.

- **Gleis:** Schienen mit Kopf, Steg und Fuß, Borde und Schotterbett als durchgehende Profile, Schwellen und Schotter mit Relief.
- **Boden:** Das Luftbild bekommt aus der Nähe Asphalt-, Rasen- und Ziegelstruktur nach seiner Farbe. Diese Zuordnung ist geschätzt.
- **Grün:** Bäume und Sträucher aus Stamm und Blattkarten, die sich im Wind bewegen, Grasbüschel ab der Stufe Hoch. Art und Standort sind frei gesetzt.
- **Licht:** Das Umgebungslicht folgt dem Himmel, Fassaden haben Verwitterung und Schatten in den Laibungen. Nachts bleibt der Fahrerraum dunkel.
- **Verfolgerkamera:** Steht ein Haus im Weg, schwenkt sie zur freien Seite und rückt sonst näher heran.

## Arbeitswagen

| Wagen | Bauart | Aufträge im Spiel | Fährt im Paket |
| --- | --- | --- | --- |
| Brandenburg 154, 174, 306 | KT4D, KT4DMC, T57 | enteisen, räumen, Dienstfahrt | Brandenburg |
| Cottbus 65, 92, 901 | KT4D, T57, T57 | enteisen, schleifen, schmieren, räumen, Dienstfahrt | Brandenburg, als Gast |
| Frankfurt (Oder) 2, 501 | T57, T6A2M | räumen, schleifen, schmieren, Fahrleitung beobachten, enteisen | Brandenburg, als Gast |
| Potsdam 303, 400 | Windhoff SPF60, Combino-Prototyp | schleifen, Fahrschule, Fahrleitung beobachten | Potsdam |

- **Belegt:** Nummer, Bauart, Baujahr und Verwendung nach Wagenparklisten, dazu Hauptmaße der Bauart. Quellen stehen in `vehicles-src/atw-*/provenance.json`.
- **Angenommen:** Aussehen, Zubehör wie Pflug und Schleifgerät, Türen, Kennlinien. Beim Windhoff SPF60 stammen Maße und Masse vom ähnlichen SF60 der BVG, beim Combino-Prototyp ist die Länge nicht belegt.
- **Gäste:** Für Cottbus und Frankfurt (Oder) gibt es noch kein Gleisnetz im Spiel. Ihre Wagen passen zur Spurweite 1000 mm und fahren deshalb in Brandenburg. Menü und Fahrt sagen, dass sie dort nie fuhren. In stabilen Paketen verbietet Regel V7 Gäste.
- **Spielregel:** Tempobereiche, Länge der Aufträge und Wirkung der Geräte. Betriebliche Vorgaben sind nicht belegt.

Neu erzeugen: Modelle mit `vehicles-src/blender/build_tramverse_fleet.py` (`TRAMVERSE_NUR=ATW` baut nur diese), danach `python tools/vehicle_profiles.py <Exportordner>` und den Import beider Städte.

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
| Signale | – | – | in Brandenburg keine sichtbar, die Standorte sind nicht belegt; zwei Ampelanlagen, Weichen und eingleisige Abschnitte arbeiten ohne Mast und erscheinen in der Anzeige als Simulationshilfe. In Potsdam stehen die Signale aus OSM mit dem Hinweis „laut OSM, unbestätigt“ |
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

**Fahrgefühl.** An jeder Weiche bekommt der Aufbau einen Stoß je Fahrwerk, hörbar als Doppelschlag der Achsen. Der Kopf des Fahrers hängt an einer Feder: Er geht beim Anfahren zurück, beim Bremsen vor und schaut bis 9 Grad in den Bogen. Rollen, Motor, Getriebe, Quietschen in engen Bögen, Fahrtwind und Bremse sind eigene Töne aus `tools/godot/make_sounds.py`. Stärke und Klang sind gewählt, keine Aufnahme und keine Messung.

**Entgleisen.** Aus Tempo, Krümmung und Überhöhung folgt die Querkraft je Fahrwerk. Hebt das innere Rad länger als 0,25 s ab, entgleist das Fahrzeug, rutscht mit Reibung 0,35 aus und die Fahrt ist zu Ende. Bei 1000 mm Spur und 25 m Radius liegt die Grenze bei rund 35 km/h. Auf dem Ring werden bei zulässiger Fahrt höchstens 17 % der Kippgrenze erreicht. Umkippen wird als Entgleisen dargestellt.

**Zusammenstoß.** Trifft ein Fahrzeugende auf eine andere Bahn, tauschen beide Impuls aus, die getroffene Bahn wird angeschoben. Ab 7 m/s Aufprall entgleisen beide. Das Gleisende wirkt wie ein fester Prellbock. An Kreuzungen und beim Einfahren aus einem Weichenzweig gibt es noch keinen Aufprall, ebenso nicht mit Autos. Schwerpunkt, Federraten, Dämpfung, Stoßzahl und Grenzwerte sind Annahmen, kein Hersteller nennt sie.

**Verkehr.** Autos, Busse und Fußgänger halten an gesteuerten Kreuzungen bei Gelb und Rot, an den anderen, wenn eine Bahn den Übergang in 8 Sekunden erreicht oder dort steht. Kreuzt eine Straße ein Gleis ohne eingetragenen Übergang, gilt dasselbe. Bahnen bremsen nicht für sie. Unter sich kennen die Autos keine Vorfahrt. Verkehr läuft nur im Umkreis von 300 m. In Brandenburg fährt er nur auf kurzen Stücken an den Querungen, ein Straßennetz gibt es noch nicht. Gesteuert sind die Übergänge, an denen OSM eine Ampel nennt: 43 in Potsdam, 4 in Brandenburg. Die Schaltzeiten sind angenommen, die Bahn hat Vorrang.

**Signale.** Die Bahn meldet sich vor der Kreuzung an, das Signal wechselt von Halt auf Fahrt, wenn die Straße geräumt ist. Hinter der Bahn zeigt es kurz „Halt erwarten“, dann Halt. Ein überfahrenes Haltsignal kostet Punkte. Wo kein Mast steht, zeigt die Anzeige das Signalbild mit dem Zusatz „Simulationshilfe“, das Überfahren kostet dort nichts. Vor einem Streckentrenner erinnert die Anzeige daran, den Fahrstrom kurz abzuschalten.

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

### Signaltechnik, 26. Dezember 2026

Ausgeführt in einer Testkopie, in der beide Städte mit einem Testschlüssel gebündelt sind:

| Prüfung | Ergebnis |
| --- | --- |
| Vertrag, Import, Fahrplanwerkzeug, Paket-Manager, Fahrzeugmodelle, Fahrdynamik | alle Python-Tests bestanden |
| `drive_tests.gd` | 46.449 Prüfungen, kein Fehler |
| `app_tests.gd` mit Potsdam, mit Brandenburg und mit dem beiliegenden Paket nach Vertrag 1.2.0 | je 84 Prüfungen, kein Fehler |
| KI-Betrieb in Potsdam, acht Zeitfenster von 18 bis 20 Minuten zwischen 5 und 23 Uhr | keine Bahn steht länger als 150 s, keine Überlappung, kein überfahrenes Haltsignal, kein Auto in einer Bahn |
| KI-Betrieb in Brandenburg, vier Zeitfenster von 1 bis 2 Stunden | dasselbe |
| Fahrt von Hand mit einfachem Regler, Auswahl der freien Kurse, mit und ohne bediente Halte | höchstens 16 s Stillstand, das ist der Fahrgastwechsel |

### Grafik, Fahrgefühl, Arbeitswagen, 26. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Vertrag 1.4.0 mit Gegenbeispielen, Paket-Manager, Fahrzeugmodelle, Import, Fahrplanwerkzeug, Fahrdynamik, GUT | alle Python-Tests bestanden |
| `drive_tests.gd` mit allen zehn Arbeitswagen | 87.334 Prüfungen, kein Fehler. Gelenke und Radsätze sitzen auf 1 µm, Gefahrbremswege unter BOStrab Anlage 2 |
| Weichenschläge auf beiden Ringen | je Fahrwerk und Weiche genau einer (18 und 24) |
| `app_tests.gd` | Potsdam 100, Brandenburg 124, beiliegendes Paket nach Vertrag 1.2.0 88 Prüfungen, kein Fehler |
| KI-Betrieb: Potsdam zweimal 18 Minuten, Brandenburg zweimal 60 Minuten | keine Bahn steht länger als 150 s, keine Überlappung, kein überfahrenes Haltsignal |
| Windows-Export unter Wine 12, ohne Grafikkarte | startet, fährt in Potsdam an, kein Skriptfehler |
| Android-Export | gebaut, Signatur gültig, auf keinem Gerät gestartet |

Die Städte laufen im Test mit einer vereinfachten Karte und Darstellung. `test_app` scheitert im Projektordner weiter an einem Knotennamen der Abfahrtstafel, der Test sucht ihn in der Testkopie anders.

**Nicht geprüft:** ein echtes Android-Gerät, ein echter Windows-PC, eine echte Grafikkarte, Bildrate, Speicherbedarf und Wärme auf einem Gerät, Ton. Alle Bilder stammen von einem Software-Renderer.

Beim Stand von Teil 3 liefen noch ein Linux- und ein Windows-Export (unter Wine) und ein x86-Bau in einem virtuellen Android-Gerät mit OpenGL. **Vulkan auf Android ist offen:** Mit dem Vulkan-Treiber des virtuellen Geräts stürzte die App damals ab, ohne Vulkan lief sie.

## Grenzen

- Ohne Vulkan (OpenGL) gibt es keine Schatten, weil Godot die Szene mit Schatten dort deutlich zu hell zeichnet.
- Steigungen rechnet und prüft das Testfeld (20 Promille). In Brandenburg fehlen die Höhen.
- Das Umsetzen in den hinteren Fahrerstand entfällt, der 48T hat nur einen. Rückwärts fahren geht.
- Kein Signalstandort ist belegt. Potsdam zeigt die aus OpenStreetMap, Brandenburg keine. Erfundene Signale gibt es nur im Testfeld, das der App nicht beiliegt.
- Der Fahrstrom fällt am Streckentrenner nicht wirklich aus.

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

**1.5.0** (Schichtdienst): Das Fahrzeugprofil kennt `operation` mit Art des Totmanns, Türsteuerung und möglichen Störungen, die Störungen stehen in `contracts/catalogs/faults.json` (V8). Fahrerstand: Funktionen `battery`, `cab-key`, `door-front`, `interior-light`, Anzeigen `deadman`, `battery`, `fault`. Straßen können mit `links` an Knoten zusammenhängen, dazu die Tabelle `road_link` (R4). Neue Klassen `TvFault` und `TvOperationRules`. `TvVehicleState` nennt jede Tür einzeln, Batterie, Totmann, Störungen und Schaden. `TvSimulationApi` kennt `set_rules`, `set_faults`, `act`, `cancel_trips` und `set_hazards`, `TvRenderApi` `show_hall` und `mirror`. Verkehrsteilnehmer haben im Snapshot acht statt sechs Werte. Pakete nach 1.4.0 bleiben lesbar.

**1.4.0** (Arbeitswagen): Das Fahrzeugprofil kennt `work` mit Nummer, Heimatstadt, Verwendung und Aufgaben. Arbeitswagen fahren keinen Fahrgastkurs (F8) und brauchen die Spurweite des Netzes (V7). `take_control` nimmt ein Fahrzeug an, neu sind `TvRenderApi.set_work` und `TvVehicleState.knocks`. Ein Achsstand von 0 steht für einen einzelnen Radsatz. Pakete nach 1.3.0 bleiben lesbar.

**1.3.0** (Signaltechnik): Eine Steuerung kann mit `crossing_ids` mehrere Übergänge schalten, dazu die Tabelle `controller_crossing`. Lichtsignale ohne Steuerung sind erlaubt, wenn sie dunkel stehen. Pakete nach 1.2.0 bleiben lesbar.

**1.2.0** (Teil 4 und 5): Signale mit Wirkung, Sicherungstechnik (eingleisige Abschnitte, Vorrang an Kreuzungen), Straßen (`roads.json`), Fahrplan mit Kursen, neue Klassen `TvRouteElement` und `TvTrip`, Paket-Manager mit Download in `TvPackageApi`.

**1.1.0** (Teil 3): Alle Felder neu und freiwillig, Pakete nach 1.0.0 bleiben lesbar. Fahrzeugprofil: `brake_control` und `visual.part_nodes`. Fahrerstand: Funktion `parking-brake`, Anzeigen `stop-brake`, `parking-brake`, `emergency-brake`. Netze: Format TVM2 statt TVM1.
