# Fahrzeugmodelle

Ein Fahrzeug bekommt sein Modell aus `vehicles-src/<Name>/model.glb`. Fehlt die Datei, baut der Paketbau wie bisher das Platzhaltermodell aus dem Profil.

1. `tools/tv_import.py` kopiert `model.glb` nach `<Paketquelle>/geometry/vehicles/<Kennung>/model.glb`.
2. `tools/godot/build_assets.gd` ruft dafür `model_vehicle.gd` auf. Es dreht das Modell um 180° in die Achsen des Spiels, benennt die Teile nach `visual` im Profil und speichert `model.scn`.
3. Das Spiel lädt `model.scn` unverändert. Vertrag, Pakete und Spielcode wissen nichts von GLB.

Lagen im Modell und im Profil dürfen höchstens 2 cm abweichen. Sonst bricht der Bau ab und nennt die Stelle, zum Beispiel `Mitte der Tür t2 liegt bei 7.350 m statt 7.650 m`. Maßgeblich ist immer das Profil.

## Aufbau der GLB-Datei

Front nach +z, y nach oben, Ursprung in Fahrzeugmitte auf Schienenoberkante, kein Knoten gedreht oder skaliert.

| Knoten | Bedeutung |
| --- | --- |
| `Wagon_01` … | Wagenkasten von vorn nach hinten. Ursprung im Gelenk: `Wagon_01` im hinteren, alle anderen im vorderen |
| `Bogie_01` … mit `Wheel_01` … | Fahrwerk und Einzelräder. Räder derselben Achse werden ein Radsatz |
| `Bellows_01` … | Faltenbalg mit Ursprung im Gelenk. Er wird geteilt, jede Hälfte folgt ihrem Wagenkasten |
| `Door_01` … | ein Türblatt je Knoten, als Kind des Wagenkastens. Die Zuordnung folgt aus Lage und Seite |
| `Pantograph_Base`, `_LowerArm`, `_UpperArm`, `_Head` | Ursprünge in den Gelenken. Daraus entstehen je Stromabnehmer drei bewegliche Knoten (`part_nodes.pantographs`: Unterarm, Oberarm, Wippe, von vorn nach hinten), die App rechnet jede Stellung zwischen Dach und Draht. Nennt ein Profil stattdessen `pantograph_raised` und `pantograph_lowered`, entstehen zwei feste Stellungen |
| `Light_Front`, `Light_Rear`, `Light_Brake`, `Light_Blinker_L`, `Light_Blinker_R` | Leuchten, vom Spiel geschaltet |
| `Cockpit_Interior` | nur Boden, Sitz und Rückwand. Das Pult kommt aus `cab.scn`. Bei den Erfurter Combinos bleibt der Knoten ungenutzt, siehe „Führerstand der Erfurter Combinos“ |
| `Coupler_01` … | Kupplung, fest am Wagenkasten. An gekuppelten Enden und hinter einer Bugklappe ein eigener Knoten `KupplungVorne` oder `KupplungHinten` im Drehbolzen, den das Spiel ein- und ausblendet und zum Nachbarwagen schwenkt |
| `Flap_01` … | Bugklappe vor der Kupplung, Ursprung in ihrer Drehachse an der Oberkante. Wird `BugklappeVorne` oder `BugklappeHinten` unter dem Wagenkasten, geschlossen gebaut |
| `Zierde_01` … | Aufsatzteile am Wagenkasten, zum Beispiel Sicken und Wappen |
| `Pantograph_FrontLowerArm`, `Pantograph_FrontUpperArm` | nur beim Scherenstromabnehmer: vordere Hälfte, Spiegelbild der hinteren. Im Paket heißen die Knoten wie Unter- und Oberarm mit angehängtem `Vorn` |

Farben landen in den Eckpunkten, damit alle Fahrzeuge die Materialien des Pakets teilen. Erlaubt sind Materialnamen mit den Anfängen aus `MATERIALS` in `model_vehicle.gd`. Texturen werden nicht übernommen.

## Modelle erzeugen

```sh
TRAMVERSE_EXPORT=/tmp/fuhrpark blender --background --python vehicles-src/blender/build_tramverse_fleet.py
cp /tmp/fuhrpark/BRB_Skoda_48T.glb vehicles-src/skoda-48t/model.glb
cp /tmp/fuhrpark/BRB_Skoda_48T.glb packages-src/brandenburg-havel-current/geometry/vehicles/vh-skoda-48t/model.glb
python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot /pfad/zu/godot --bundle
```

Der zweite Kopierschritt ersetzt den Import, solange sich nur das Modell ändert. Beim Import geschieht er von selbst.

Für die Tramlink gilt dasselbe mit `Potsdam_Stadler_Tramlink.glb`, `vehicles-src/tramlink-potsdam` und `packages-src/potsdam-current/geometry/vehicles/vh-tramlink-potsdam`.

Nennt das Profil `part_nodes.door_lights`, setzt der Paketbau eine zweigeteilte Lichtleiste mit schwarzer Fassung auf die Schließkante jedes Türblatts und daneben den Türtaster. Beides steht nicht in der GLB-Datei.

Den Innenraum des Fahrerstands baut `tools/godot/build_assets.gd` beim Paketbau: Es misst die Innenkontur des Wagenmodells und schließt Boden, Seitenwände und Rückwand daran an, damit neben dem Pult kein Gleis durchscheint.

Für die Arbeitstriebwagen schreibt `tools/vehicle_profiles.py <Exportordner>` Modell, Profil, Fahrerstand und Nachweise in einem Zug.

Das Skript baut 26 Fahrzeuge, mit `TRAMVERSE_NUR=<Namensanfang>` nur einen Teil. Neben jeder GLB-Datei liegt `<Name>_config.txt` mit allen Lagen ab Fahrzeugspitze, daraus lassen sich `bodies`, `bogies`, `doors` und `pantographs` eines neuen Profils füllen.

## Stand

Eingebaut sind 14 Fahrzeuge für Fahrgäste und 13 Arbeitstriebwagen (`atw-*`, siehe `docs/prototyp.md`). Alle bleiben bei Rekonstruktionsstufe 5 und tragen die Aufschrift „PLATZHALTERMODELL · kein Original“, weil Kopfform, Innenraum und Pult Annahmen sind.

| Fahrzeug | Paket | Belegt | Angenommen |
| --- | --- | --- | --- |
| Škoda 48T | `brandenburg-havel-current` | siehe `vehicles-src/skoda-48t/provenance.json` | Formen, Farbflächen, Kennlinien |
| Pult von 46T, 47T und 48T | alle drei | Anordnung nach einem Foto aus einem 48T: Bildschirm in der Mitte, Tastenpult mit zweitem Bildschirm rechts, Fahrhebel auf der linken Armlehne | Maße, Belegung der Tasten, Übertragung auf 46T und 47T. Gebaut in `tools/godot/forcity_cab.gd`, das Foto liegt nicht im Repository |
| Stadler Tramlink Potsdam | `potsdam-current` | Hauptmaße, Türzahl, Raddurchmesser, Leistung und Höchstgeschwindigkeit laut Datenblatt TLViP0325d; Lage von Modulen, Türen, Fahrwerken und Stromabnehmer aus dessen Seitenansicht gemessen (etwa 2 cm genau) | Kennlinien, Fahrwiderstand, welches Fahrwerk antriebslos ist, Farbtöne, Pult |
| Duewag MGT6D | `brandenburg-havel-current` | Bestand (100–105), Länge 28,62 m, Breite, Höhe, Leermasse, Leistung, 70 km/h, Plätze | Türen, Lage und Antrieb der Fahrwerke, Kennlinien, Pult |
| Tatra KTNF6 | `brandenburg-havel-current` | Bestand, Umbau aus dem KT4D: rund 8 m länger, etwa 10 t schwerer, Motoren 50 bis 54 kW | Länge 26 m und Leermasse daraus, Höhe, Tempo, Plätze, Pedale |
| Siemens Combino | `potsdam-current` | Bestand (401–408), 30,52 m, 35 t, 4 x 120 kW, 176 Plätze laut Siemens-Broschüre MOUT-B10032-00-00AT; Lage von Wagenteilen, Türen, Fahrwerken und Stromabnehmer aus deren Seitenansicht gemessen (etwa 5 cm genau) | Kennlinien, Türbreiten, Pult |
| Siemens Combino XL | `potsdam-current` | Bestand (409–416), 41,63 m, 45 t, 4 x 120 kW, 246 Plätze laut derselben Broschüre; Lagen ebenso gemessen. Die Teile 4 und 5 stammen vom Avenio M und sind höher | Kennlinien, genaue Höhe der neuen Teile, Türbreiten, Pult |
| Stadler Variobahn | `potsdam-current` | Bestand (421–438), Breite 2,30 m, Fußboden 350 mm. Die Quelle nennt 29,62 m Länge, das Modell hat 29,97 m | Leermasse, Leistung, Tempo, Plätze, Höhe, Pult |
| Tatra KT4DM | `potsdam-current` | Bestand, Maße, Leermasse und Leistung der Bauart KT4D | Plätze, Pedale, Kennlinien |
| Škoda 46T | `frankfurt-oder-current` | Bestand (311–323), Länge 28,96 m, Breite 2,30 m, 80 km/h | Leermasse, Leistung und Plätze vom 48T, Höhe, Türen, Pult |
| Škoda 47T | `cottbus-current` | Bestand (1–22, davon 21 und 22 ohne Einsatz), Länge 28,96 m, Breite 2,40 m, 61 Sitzplätze, 158 Fahrgäste | Leermasse, Leistung, Tempo und Höhe vom 48T, Türen, Pult |
| Tatra KTNF6 Cottbus | `cottbus-current` | Bestand (19 Wagen), Umbau aus dem KT4D | wie beim Brandenburger KTNF6, dazu die Farben |
| Stadler Tramlink Erfurt | `erfurt-current` | Bestand (801–814), siebenteilig, rund 42 m, Breite 2,30 m, 248 Fahrgäste | Leermasse, Leistung und Tempo vom Potsdamer Tramlink, Aufteilung der Plätze, Pult |
| Siemens Combino Advanced | `erfurt-current` | Bestand (628–656), fünfteilig, Baujahre. Pult siehe unten | Leermasse, Leistung, Tempo, Plätze, Maße |
| Siemens Combino Classic | `erfurt-current` | Bestand (713–724), dreiteilig, 20 m, 2,30 m breit, 70 km/h, 37 Sitz- und 68 Stehplätze. Pult nach Fotos, siehe unten | Leermasse, Leistung, Höhe |

Die Potsdamer Serien-Combinos (5- und 7-teilig) haben eine neu modellierte breitere, geneigte und gefaste Front, einen seitlich geparkten Doppelarmwischer sowie das dritte rechteckige Spitzenlicht über der Zielanzeige. Das Licht wird zusammen mit den unteren Scheinwerfern geschaltet. Sichtreferenzen: [ViP-Investitionspaket 2016, S. 10–11](https://www.potsdam.de/system/files/documents/20160531investitionspaket_vipflyer_0.pdf) und Fotos [Tw 410](https://commons.wikimedia.org/wiki/File:Potsdam_tram_2026_03.jpg) sowie [Tw 415](https://commons.wikimedia.org/wiki/File:Potsdam_tram_2026_01.jpg), Smiley.toerist, 7. Oktober 2026, CC BY-SA 4.0. Nur Merkmale beobachtet, keine Fotos oder Zeichnungstexturen übernommen. Winkel, Maße und Parklage sind angenähert; keine Vermessung. Die übrigen Combino-Varianten bleiben unverändert.

Potsdamer Pult beider Serienlängen: Im [Siemens-Firmenvideo des Versuchswagens 400 von 2018](https://video.golem.de/auto/21831/autonome-tram-in-potsdam-firmenvideo.html) sind ein türkises Pult, Rundtacho links neben dem zentralen Display und Tastenfeld rechts erkennbar. Der Serienwagen 415 hat auf dem Foto ein türkises Pult. Die gesonderte Pultgeometrie in `tools/godot/combino_potsdam_cab.gd` orientiert sich an diesen Merkmalen, ohne Sonderautomatik des Versuchswagens zu übernehmen. Exakte Tasten, Hebellage, Maße und Serienpult sind weiterhin nicht belegt; die Funktionsknoten bleiben erhalten.

Die Modelle tragen eine feste Beschriftung am Leuchtfeld. Auf einer Linie deckt das Spiel sie ab, siehe „Liniennummer und Ziel“. Die ForCity Plus haben vorn ein drittes Spitzenlicht über der Zielanzeige; die genaue Lage ist angenommen.

## Fuhrparkliste Potsdam

`game/fleet/vehicles_potsdam.json` nennt alle elf Potsdamer Fahrzeuge und Geräte mit Nummern, Maßen, Fahrwerken, Gelenken, Türen, Leistung und Ausrüstung. Jeder Wert trägt `estimated` und seine Quellen, unter `differences` steht, wo der Auftrag von den Quellen abweicht. Die Liste entsteht aus den Profilen und wird nicht von Hand geändert:

```sh
python tools/fleet_database.py
godot --headless --path game --script res://fleet/build_placeholders.gd
```

Der zweite Schritt baut je Fahrzeug eine Szene nach `game/fleet/potsdam/`: Wagenteile als Gelenkkette mit dem Ursprung im Gelenkpunkt, Drehzapfen, Türpunkte und Hüllkörper. Ein Blender-Modell ersetzt später nur die Kinder von `Huelle`. Das Spiel lädt diese Szenen nicht, sie bleiben aus den Apps heraus.

| Klasse | Aufgabe |
| --- | --- |
| `TramVehicleProfile` | Fahrzeugdaten als Godot-Resource, aus der Liste oder aus dem Profil eines Stadtpakets |
| `ServiceEquipmentController` | Schleifgerät, Schneepflug, Übungen des Fahrlehrerpults, Zweiwegebetrieb. Die App nutzt ihn für jeden Arbeitswagen |

Nicht im Potsdamer Paket mit Stand 2026: der Fahrschulwagen 301 (seit 2023 im Museum, Profil und Modell liegen in `vehicles-src/atw-potsdam-301`), der Rangierwagen 333 (laut Transphoto Ende November 2026 abgegeben) und die Lore 313 (kein Beleg nach 2019). Vom Zweiwegebetrieb gibt es deshalb nur die Logik.

## Liniennummer und Ziel

Die Beschriftung der Leuchtfelder im Modell (Material `LED_Bernstein`, im gebauten Paket die Fläche `anzeige`) gilt nur ohne Linie. Fährt der Wagen eine Linie, schreibt `game/systems/rendering/line_signs.gd` Linie und Ziel der Fahrt darüber, hinten nur die Nummer.

## Doppeltraktion

Zwei gekuppelte Wagen sind im Spiel ein Fahrzeug mit einem Gelenk der Art `coupler` (Vertrag seit 1.0, bisher ungenutzt). Erfurt hat zwei solche Züge: `combino-advanced3-doppel-erfurt` und `combino-classic-doppel-erfurt`. Beide stehen in der Fahrzeugwahl, KI-Kurse bekommen sie selten.

- **Modell:** `build_tramverse_fleet.py` baut mit `wagen=2` beide Wagen mit Kupplung nur dazwischen. Ändert sich die Front, Farbe oder Anzeige des einzelnen Wagens, auch den Doppelzug neu exportieren.
- **Profil:** `units=2` in `tools/vehicle_profiles.py` verdoppelt Masse, Leistung und Plätze. Die Kästen an der Kupplung reichen bis zur Kuppelebene.
- **Fahren:** `articulation.gd` stellt jeden Wagen für sich aufs Gleis und hält die Drehbolzen auf 1,92 m Abstand. Alle Türen, Motoren und Bremsen folgen dem vorderen Fahrerstand.
- **Kupplung:** breiter Scharfenbergkopf mit Kontaktkasten darunter, schwarze Plane über der Kupplung des vorderen Wagens und durchhängendes Kabel, nach einem Foto der Wagen 713 und 723 von Bernd Kittendorf (2014). Nur angesehen, Maße geschätzt.
- **Angenommen:** Länge der Kupplung, gleichzeitig gehobene Stromabnehmer, volle Steuerung aller Türen. Wagennummern tragen die Züge nicht.

### Kuppeln, Trennen und Flügeln

- **Profil:** `coupling` nennt den einzelnen Wagen (`unit`) und die Zahl der Wagen im Zug (`count`, 1 oder 2). Gleicher `unit` heißt: Die Wagen passen zusammen. `tools/vehicle_profiles.py` schreibt es aus `unit=` und `units=`. Beide Fassungen müssen im Paket liegen (Regel V10).
- **Klappen:** Je Wagen zwei, ihr Stand steht in `TvVehicleState.flaps` (0 zu, 1 offen, von vorn nach hinten). Die Kupplung ist nur hinter einer ganz offenen Klappe zu sehen. Beim Trennen verschwindet sie zuerst, dann schließt die Klappe.
- **Werte:** Drehachse, Winkel, Dauer, Höchsttempo beim Kuppeln, Suchweite und Gehtempo stehen in `game/contracts/kupplung.tres` (`TvCouplerSettings`) und lassen sich im Inspektor ändern. Alle sind angenommen.
- **Ablauf im Spiel:** Feststellbremse anziehen, dann „Wagen trennen“ (Taste M, Aktion `kuppeln`). Der hintere Wagen bleibt als Kurs `abgestellt-1` stehen. „Kupplung vorbereiten“ öffnet die einander zugewandten Klappen. Berühren sich die Köpfe mit höchstens 1,5 m/s, rasten sie ein. Dass die echte Kupplung von selbst einrastet, folgt der Bauart Scharfenberg, das Tempo ist angenommen.
- **Wagen wechseln:** „Zum anderen Wagen gehen“ führt aus der vorderen Tür am Zug entlang zur vorderen Tür des anderen. Kurs und Auftrag gehen mit.
- **Angenommen:** dass Erfurter Combinos eine Klappe statt einer festen Schürze haben, ihre Form, und wer an welcher Endhaltestelle trennt.

## Führerstand der Erfurter Combinos

`desk: combino_erfurt` (Vertrag 1.14.0) baut `tools/godot/combino_erfurt_cab.gd`. Alle sechs Erfurter Combino-Profile nutzen es, auch die Doppelzüge.

- **Vorlage:** zwei Fotos, nur angesehen und ausgemessen: [Wagen 724](https://www.strassenbahn-erfurt.de/wagenpark/combino/advanced3/) von Christian Meinelt und [Wagen 703](https://strassenbahn-cottbus.startbilder.de/bild/strassenbahnen~gaestefahrzeuge~niederflurfahrzeuge/7956/fuehrerstand-des-erfurter-combino-bambino-703.html) von Martin, 29. Juni 2003. Beide zeigen dasselbe Pult.
- **Nach den Fotos:** Fahrhebel mit Kugelgriff auf der linken Konsole, dahinter die gesprenkelte Platte mit zwei Schaltern, Rundtacho und Bordrechner in der Mitte, das rote Schild darunter, rechts der geknickte Flügel mit drei Reihen zu acht Plätzen und dem Not-Halt, Trittbrett, Kästen und Sitzbezug.
- **Maßstab:** ein angenommener Tastenring von 30 mm. Beide Fotos ergeben damit dieselben Lagen auf etwa 2 cm.
- **Angenommen:** die Schalterplatte links, viele Wörter auf den Tasten und ihre Wirkung, die zwei roten Tasten über dem Tacho als Feststellbremse und Störungsleuchte, der Fußschalter als Totmann, die Spannung im Fenster des Tachos und seine schwache Beleuchtung, Armlehne, Sitzgestell, Rückwand und Rollo. Vom fünfteiligen Advanced und vom Basic gibt es kein Foto, sie bekommen dasselbe Pult.
- **Ohne Wirkung:** Fernlicht, Funk, Spiegel und weitere Tasten sind nur nachgebildet.
- **Knoten im Wagen:** `Fahrerplatz` (Boden, Wände, Sitz, Rückwand, Rollo) und `PultAussen` (Gehäuse des Pults), beim Doppelzug auch im hinteren Wagen. Sitzt der Spieler im Wagen, blendet die App dort `PultAussen` aus und hängt `cab.scn` ein. Ab 90 m Abstand sind beide ausgeblendet.
- **Beschriftung und Muster:** `tools/godot/pult_erfurt.webp`, gezeichnet von `pult_erfurt.py`. Aus den Fotos ist kein Bildmaterial übernommen.

## Sonderwagen

`operation.assignment: special` (Vertrag 1.12.0) kennzeichnet Wagen, die kein Kurs und kein Dienst zugeteilt bekommt. Sie fahren nur, wenn jemand sie auswählt. Der erste ist der KT4D-Prototyp 001 in Potsdam, siehe `vehicles-src/kt4d-001-potsdam/README.md`.

## Vorbildbezogene Wischer und Türwarnleuchten

Für zwölf weitere Fahrgastprofile und den Potsdamer Tw 400 enthält das Frontnetz separate Doppelarm-Wischer und Gummiblätter in der nach Vorbildfotos bestimmten Parklage; Brandenburg KTNF6 besitzt zwei. Die zwei Potsdamer Serien-Combinos behalten ihre bereits vorhandenen Wischer. Die Spitzenleuchten und einzelne Kopfformen wurden ebenfalls korrigiert, soweit die Bildreferenzen dies erlauben. Die übrigen Arbeitswagen, genaue Rückseiten und alle Maße bleiben ungeprüft. Siehe [Bildreferenzen und Grenzen](wischer-referenzen.md). Die Potsdamer Combinos besitzen jetzt an jeder Türöffnung eine gelb gefasste rote Leuchte auf dem beweglichen Türblatt; diese leuchtet nur in der Schließphase. Test: `godot --headless --path game --script res://tests/combino_door_warning_tests.gd` (Potsdam-Paket erforderlich).

### Erfurt Basic und Tramlink-Zielanzeigen

Der Erfurter Combino Basic (Serie 621–627, Baujahr 2000, fünf Teile) hat ein
eigenes Modell, Fahrzeugprofil und einen vorläufigen Fahrerstand. Der heutige
Zustand mit orangefarbenen LED-Zielen nach der Sanierung 2008 orientiert sich
am [Erfurter Wagenpark](https://www.strassenbahn-erfurt.de/wagenpark/combino/basic/)
und Fotos der Wagen 622/624. Die Maße über Puffer, Spurweite, Antriebsleistung
und Höchstgeschwindigkeit stammen aus der [Siemens-Referenzbroschüre, S. 11](https://wp.tram-bus-basel.ch/wp-content/uploads/2019/05/combino_referenzen.pdf#page=11).
Die Kopf-, Tür-, Dach- und Wischergeometrie ist angenähert. Der fünfteilige Basic
fährt im Spiel vorerst allein; die aktuelle Zuladung nach der Sanierung ist nicht vermessen.

Für Potsdams Tramlink sind weiße Ziele belegt, siehe [Stadler: erster Linienbetrieb, Tw 442](https://www.stadlerrail.com/en/media/media-releases/new-tramlink-trams-begin-passenger-service-in-potsdam).
Erfurts Tramlink behält die orangefarbenen Anzeigen, etwa [EVAG Tw 801](https://www.steigerwaldstadion-erfurt.de/pb/arena/home/anreise%2B_%2Bunterkunft).
Das GLB-Material `LED_Weiss` wird als `anzeige-weiss` in das Paket übernommen.
Die dynamische Anzeige verwendet dieselbe Farbe; andere Materialien und Anzeigefarben ändern sich nicht.
