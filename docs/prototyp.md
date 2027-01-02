# Stand: Brandenburg an der Havel, Potsdam, Frankfurt (Oder), Cottbus, Erfurt

Stand 27. Dezember 2026, App 0.1.1, Vertrag 1.9.0. In Potsdam fahren alle Linien (91, 92, 93, 94, 96, 98, 99) von Endstelle zu Endstelle, in Brandenburg die Linien 1 und 6, dazu der Ring um den Hauptbahnhof. Frankfurt (Oder), Cottbus und Erfurt sind Ausschnitte der Innenstadt: Die Linien beginnen und enden dort am Kartenrand.

![Fahrerstand vor einer Weiche, die Tafel oben zeigt die Wege und die jetzige Lage](img/prototyp-weiche.jpg)

## Starten

| Weg | Was zu tun ist |
| --- | --- |
| Godot 4.8 | `game/project.godot` öffnen und F5 drücken. Die C++-Bibliotheken und das fertige Paket für Frankfurt (Oder) liegen bei. Die anderen vier Städte sind zu groß für das Repository und werden aus `packages-src` gebaut, Potsdam aus `data/potsdam`, siehe „Selbst bauen“. |
| Android, Windows | APK und EXE selbst exportieren, siehe „Selbst bauen“. Gebaut am 27. Dezember 2026 mit Godot 4.8, ohne Städte: Die EXE fährt unter Wine 12, das APK ist signiert, lief aber noch auf keinem Gerät. |

Beim ersten Start wählst du deine Städte, siehe „Stadtpakete“. Danach läuft alles ohne Netz und ohne Konto.

## Spielmodi

Die Stadt wählst du oben auf der Startseite, ebenso bei Freier Fahrt, Fahrplan, Schichtdienst und Erkundung. Der Wechsel wirkt sofort, ohne Neustart. Beim ersten Öffnen einer Stadt prüft und kopiert die App ihr Paket.

| Modus | Inhalt |
| --- | --- |
| Freie Fahrt | Ohne Zeiten. Fahrweg, Tageszeit, Wetter, Verkehr, Fahrgäste und Weichenautomatik sind wählbar. |
| Fahrplan | In Brandenburg die Linien 1 und 6, in Potsdam sieben Linien, in Frankfurt (Oder) fünf, in Cottbus vier, in Erfurt sechs und zwei Nachtlinien, nach den offenen Fahrplandaten von VBB und VMT: Fahrt wählen, am ersten Halt beginnen oder am Hauptbahnhof oder Betriebshof übernehmen, Halte abfertigen, Fahrgastwechsel, Verspätung, Punkte, Abschlussbericht. |
| Karriere | Fünf Dienste, ab 60 Punkten ist der nächste offen. |
| Historisch | Es gibt noch kein historisches Paket. Die Seite erklärt, was dafür belegt sein muss. |
| Schichtdienst | Dienst antreten, zugeteilten Wagen prüfen und aufrüsten, nach Fahrplan fahren, abgelöst werden. Ersetzt den Betriebshof, die Abfahrtkontrolle gibt es dort auch einzeln. Siehe unten. |
| Arbeitswagen | 13 Arbeitstriebwagen: je drei in Brandenburg, Cottbus und Erfurt, je zwei in Frankfurt (Oder) und Potsdam. Die Seite listet alle Städte, ein Wagen aus einer anderen Stadt lädt deren Netz. Wagen, Auftrag und Fahrweg wählen, Gerät einschalten und die Strecke im Tempobereich abfahren. Siehe unten. |
| Abfahrtstafeln | Abfahrten offline für Brandenburg, Potsdam, Cottbus, Frankfurt (Oder) und Erfurt. |
| Erkundung | Freie Kamera über der Stadt, Bahnen und Straßenverkehr laufen. |
| Stadtpakete | Pakete laden, prüfen und entfernen. |

Jeder Fahrplan gilt nur an den Tagen, die das Paket nennt, in Brandenburg montags bis freitags vom 23. Dezember 2026 bis 30. April 2027, ohne Feiertage. An anderen Tagen nimmt die App den letzten Betriebstag davor, sonst den ersten im Paket. Quelle ist der GTFS-Datensatz des VBB, in Erfurt der des VMT, beide CC BY 4.0.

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
| Blick | ziehen, nach oben wischen schaut nach oben; zwei Finger zoomen | Maus ziehen, Mausrad |
| Gerät am Arbeitswagen | Tafel links antippen | E |
| Totmann | Hebel, Pedal oder Taste gedrückt halten; einstellbar: alle 20 Sekunden antippen | Q |
| Batterie, Fahrerstand, vordere Tür, Innenlicht (Schichtdienst) | Leiste unten | B, J, V, O |
| Enteisung (nur bei Frost) | Schneeflocke in der Leiste unten | N |
| Vorschläge auf der Tafel links, etwa Leitstelle rufen oder Tür sperren | antippen | 1, 2, 3 … |
| IBIS (am PC) | – | K |
| Kamera, Pause | oben rechts | C, Esc |
| Zu Fuß in der Halle: laufen, umsehen | Laufstick links, rechts ziehen | WASD, Maus |
| Zu Fuß: schneller, Tür oder Hinsetzen, in die Hocke, Beobachtung melden | Stick weit auslenken, Taster unten, antippen | Umschalt, E, C, 1 bis 5 |

Bei Dämmerung, Nacht, Regen, Schnee oder Nebel ist das Fahrlicht beim Übernehmen schon an, außer in der Abfahrtkontrolle. Unter Pause lassen sich Wetter (außer in der Karriere), Weichenautomatik, Grafik, Helligkeit und Lautstärke ändern, alles Weitere unter Einstellungen.

## Einstellungen

Erreichbar von der Startseite und aus der Pause. Jede Änderung gilt sofort und bleibt gespeichert.

| Einstellung | Bereich | Vorgabe |
| --- | --- | --- |
| Grafik | Niedrig, Mittel, Hoch, Ultra | Hoch am PC, Mittel auf Android |
| Auflösung der 3D-Ansicht, Helligkeit | 50 bis 100 %, 50 bis 200 % | 100 % |
| Anzeige (nur PC) | Fenster, Vollbild | Fenster |
| Höchste Bildrate | jeder Wert von 24 bis 360 oder ohne Grenze | 60 am PC, 30 auf Android |
| VSync (nur PC) | Aus, An. An begrenzt auf die Bildrate des Monitors | An |
| Bildrate anzeigen | Aus, An | Aus |
| Lautstärke | 0 bis 100 % | 100 % |
| Bedienflächen, Tempo beim Umsehen, Hebelseite | 70 bis 140 %, 30 bis 250 %, links oder rechts | 100 %, 100 %, rechts |
| Totmann, Einzeltüren, Störungen | siehe „Schichtdienst“ | aus |

Die Fahrphysik rechnet unabhängig von der Bildrate immer 60-mal je Sekunde.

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

- **Fahrleitung:** Masten als abgesetztes Rohr, Vieleck oder Schleuderbeton mit Ausleger, Isolatoren, Zugseil und Seitenhalter oder mit Querseilen, dazu Leuchten. Weiter weg steht eine einfachere Fassung.
- **Signale:** Köpfe mit Linsenring und Schute, Tafeln in Form und Farbe nach BOStrab Anlage 4. Die Maße sind angenommen.
- **Außenspiegel:** Im mobilen Renderer von Godot 4.8 stört eine zweite Ansicht das Hauptbild. Am Handy bleibt der Live-Spiegel deshalb nachts aus; am Tag sieht er keine Punktlampen.
- **Gleis:** Im Schotter offene Schienen mit Klemmen auf jeder Schwelle, sonst Rillenschienen. Schienen mit Kopf, Steg und Fuß, Borde und Schotterbett als durchgehende Profile, Schwellen und Schotter mit Relief.
- **Boden:** Das Luftbild bekommt aus der Nähe Asphalt-, Rasen- und Ziegelstruktur nach seiner Farbe. Diese Zuordnung ist geschätzt.
- **Grün:** Bäume und Sträucher aus Stamm und Blattkarten, die sich im Wind bewegen, Grasbüschel ab der Stufe Hoch. Art und Standort sind frei gesetzt.
- **Licht:** Das Umgebungslicht folgt dem Himmel, Fassaden haben Verwitterung und Schatten in den Laibungen. Nachts bleibt der Fahrerraum dunkel.
- **Verfolgerkamera:** Steht ein Haus im Weg, schwenkt sie zur freien Seite und rückt sonst näher heran.

## IBIS

Das Bordgerät steht am Fahrerpult. Am PC öffnet es sich mit K oder einem Klick, bedient wird es mit Maus und Zifferntasten:

1. Linie und Kurs eintragen. Beides steht auf dem Dienstzettel.
2. Route wählen. Passt die Linie nicht zum Halt, sagt das Gerät das.
3. Danach zeigt es die nächsten Halte mit Sollzeiten und Abweichung und sagt die Halte mit Gong an.

Auf Android ist das Gerät schon angemeldet. Der Aufbau folgt einem Foto aus dem Führerstand eines Brandenburger 48T, wo IBIS und Fahrplananzeige ein Gerät sind. Menüs, die das Foto nicht zeigt, sind angenommen, ebenso das Gerät in allen anderen Wagen.

## Schichtdienst

1. **Dienst wählen:** kurz (zwei Fahrten, Vorgabe), mittel (etwa 2 Stunden) oder voll (bis 8 Stunden mit Pause). Linie und Fahrten kommen aus dem Fahrplan im Paket.
2. **Wagen:** teilt seit 0.2.8 die Leitstelle zu. Wer in der Halle beginnt, kommt auf dem Hof an und bekommt dort ihren Anruf mit Wagen, Gleis, Linie und Abfahrt.
3. **Halle:** Rundgang zu Front, Türen, Fahrwerken, Dach und Innenraum, seit 0.2.7 selbst zu Fuß und in beliebiger Reihenfolge. Gelbe Ringe zeigen die Stellen, eine Liste hakt ab, was gesehen ist. Wagentüren und die Tür der Halle öffnest du selbst. Eine Stelle zählt, sobald du dort stehst und hinsiehst: vor der Front, an einer offenen Tür, in der Hocke neben einem Fahrwerk, auf dem Dachstand und nach einem Gang durch den Wagen. Auffälliges tippst du in der Liste an. Zuletzt setzt du dich auf den Fahrersitz; fehlt noch etwas, fragt die App nach. Die Halle ist je Stadt dem echten Betriebshof nachgebaut, daneben stehen weitere Wagen der Stadt. Was gemessen, aus Fotos geschätzt und angenommen ist, steht in `docs/geoimport.md` unter „Halle des Betriebshofs“.
4. **Aufrüsten:** 15 Schritte in fester Reihenfolge, von der Batterie über Stromabnehmer, Licht, Türen und Totmann bis zu Bremsprobe und Ziel. Die Uhr läuft bis zur Ausfahrt mit.
5. **Fahren:** nach Fahrplan. Am Endhalt kannst du bei der Leitstelle nachfragen und, wenn Zeit bleibt, Pause machen. Zwischen zwei Fahrten springt die Uhr zur nächsten Abfahrt, weil die Pakete nur einen Ausschnitt der Linien enthalten.
6. **Ablösung und Abrechnung:** Wagen sichern, Mängel übergeben. Die Abrechnung zählt Pünktlichkeit, Sicherheit und gefundene, übersehene und falsch gemeldete Mängel. An Endhalten lässt sich zwischenspeichern.

**Totmann.** Solange der Wagen rollt, muss er gehalten sein. Nach 2,5 Sekunden ohne Halten bremst der Wagen bis zum Stand, vorher warnt ein Ton. Die Pflicht zur Sicherheitsfahrschaltung steht in [§ 38 BOStrab](https://www.gesetze-im-internet.de/strabbo_1987/__38.html), die Zeiten sind angenommen.

**Türen.** Du gibst frei, Fahrgäste drücken selbst, jede Tür öffnet und schließt einzeln mit Warnton und Lichtschranke. Anfahren geht erst, wenn alle Türen zu sind und die Türschleife leuchtet. Der Spiegelblick zeigt die Seite des Wagens. Eine klemmende Tür lässt sich sperren.

Das gilt in allen Modi und für jeden Fahrgastwagen. Unter „Türen nach der Freigabe“ lässt sich stattdessen „Alle öffnen“ wählen, dann öffnet die Freigabe alle Türen zugleich. Ohne Fahrgäste und in der Abfahrtkontrolle öffnen sich ebenfalls alle.

**Geländer an Haltestellen.** Hinter jedem Bahnsteig steht ein Geländer aus zwei Rohren mit Pfosten alle 2 m, die Form folgt einem Foto aus Brandenburg. Dass es an jeder Haltestelle steht, ist eine Annahme; wo ein Gleis, ein Haus oder ein Überweg im Weg ist, bleibt eine Lücke.

**Fahrgastmonitor im 48T.** Im Fahrgastraum hängen zwei Monitore nach einem Foto aus Brandenburg: Linie, der nächste Halt mit Umstieg zur Straßenbahn, die zwei Halte danach und der Endhalt mit Fahrzeit. Werbung und Zeichen des Betriebs aus dem Foto fehlen, dort steht die Uhrzeit. Ihr Platz im Wagen ist angenommen, „Stopp“ leuchtet ab 220 m vor dem Halt.

**IBIS im 48T.** Das Gerät im 48T sieht aus wie auf einem Foto aus dem Brandenburger Führerstand: schiefergrauer Bildschirm, grüne Felder oben, Pfeile unten, daneben eine grüne, eine rote und zwei dunkle Tasten. Aufschriften und Belegung sind angenommen.

**Bordrechner der Erfurter Combinos.** Gehäuse, Lage und Farben der 26 Tasten und die grüne Anzeige folgen Fotos aus den Wagen 703 und 724. Sie zeigt zwei Zeilen zu 20 Zeichen. Abmelden, Ansage, Route, Auf und Ab, Ziffern, Löschen und Eingabe wirken wie bei den anderen Geräten, die drei Pfeiltasten fordern Weichen an. Wörter und Wirkung der Tasten sind größtenteils angenommen, drei blaue und eine grüne haben keine Wirkung.

**Türleuchten.** Škoda 46T, 47T und 48T und die Tramlinks haben Lichtleisten an der Schließkante: dunkel ohne Freigabe, grün bei Freigabe, grün blinkend beim Öffnen, rot blinkend beim Schließen. Danach bleiben nur die Türen rot, die offen waren, bis der Wagen anfährt. Am 48T folgen zweigeteilte Leiste, Taster mit Leuchtring, Blinktakt (0,30 s an, 0,37 s aus) und Warnton (1901 Hz, 8 Pulse je Sekunde, gut 2 s vor der Türbewegung) Videoaufnahmen aus einem Brandenburger 48T, ebenso die zwei Töne vor der Ansage (556 und 441 Hz). Der Piepton beim Drücken des Tasters ist zu hören, seine Höhe ist angenommen. Am Potsdamer Tramlink ist die Leiste nach einer Aufnahme von Wagen 442 durchgehend, der Taster sitzt am anderen Rand. An den anderen Wagen sind Lage und Form angenommen.

**Stromabnehmer.** Heben und Senken dauert 3,5 Sekunden und ist an allen Wagen zu sehen. Strom fließt erst, wenn die Wippe am Draht liegt. Die Zeit ist angenommen.

**Frost.** Das Wetter „Frost“ legt Raureif auf die Stadt und Eis auf den Fahrdraht, streckenweise unterschiedlich dick. Unter dickem Eis setzt der Strom für 0,3 bis 2,4 Sekunden aus: Lichtbogen am Bügel, 0 V im Pult, keine Zugkraft, im Fahrgastraum nur Notlicht. Die Enteisung braucht 8 Sekunden zum Aufwärmen, danach hält der Kontakt, und der Draht bleibt für alle Bahnen eine Viertelstunde frei. Arbeitswagen mit der Aufgabe „Fahrleitung enteisen“ schaffen dasselbe. KI-Bahnen enteisen von selbst. Dass Eis den Strom unterbricht und Betriebe den Draht enteisen, ist belegt, alle Zahlen sind Spielregel.

**Störungen.** 14 Arten stehen in `contracts/catalogs/faults.json`, jede mit Zeichen beim Rundgang oder beim Aufrüsten und mit Wirkung in der Fahrt: melden und reparieren, Wagen tauschen oder mit Einschränkung fahren. Übersehenes kann unterwegs zur Panne werden. Auch KI-Bahnen bleiben gelegentlich liegen.

**Krankmeldungen** betreffen Kolleginnen und Kollegen: Fahrten fallen aus, die Leitstelle bittet um eine Zusatzfahrt, oder die Ablösung kommt später.

Störungen, Pannen und Krankmeldungen stehen auf „Keine“, „Normal“ oder „Viele“. Der Totmann ist im Schichtdienst an und lässt sich abschalten, in den anderen Modi ist er aus und lässt sich einschalten. Dienstzuschnitt, Häufigkeiten, Arbeitszeiten und Reihenfolge sind Spielregel, keine Vorschrift eines Betriebs.

## Fahrgastwagen

| Wagen | Paket | Steuerung | Nummern laut Wagenparkliste |
| --- | --- | --- | --- |
| Škoda 48T | Brandenburg | Fahr-Brems-Hebel | – |
| Duewag MGT6D | Brandenburg | Fahr-Brems-Hebel | 100–105 |
| Tatra KTNF6 | Brandenburg | Pedale | 170, 176–178, 181–185 |
| Stadler Tramlink | Potsdam | Fahr-Brems-Hebel | – |
| Siemens Combino, kurz | Potsdam | Fahr-Brems-Hebel | 401–408 |
| Siemens Combino XL, siebenteilig | Potsdam | Fahr-Brems-Hebel | 409–416 |
| Stadler Variobahn | Potsdam | Fahr-Brems-Hebel | 421–438 |
| Tatra KT4DM, Solowagen | Potsdam | Pedale | 14 Wagen zwischen 148 und 256 |
| Škoda 46T | Frankfurt (Oder) | Fahr-Brems-Hebel | 311–323 |
| Škoda 47T | Cottbus | Fahr-Brems-Hebel | 1–20 |
| Tatra KTNF6 | Cottbus | Pedale | 19 Wagen, das Modell zeigt 148 |
| Stadler Tramlink, siebenteilig | Erfurt | Fahr-Brems-Hebel | 801–814 |
| Siemens Combino Advanced | Erfurt | Fahr-Brems-Hebel | 628–656 ohne 636 |
| Siemens Combino Classic, dreiteilig | Erfurt | Fahr-Brems-Hebel | 713–724 |

Bestand nach tram-info.de ([Brandenburg](https://www.tram-info.de/wagenp/brandenburg.php), [Potsdam](https://www.tram-info.de/wagenp/potsdam.php)). Die Pedale sind von der [Grundbauart Tatra](https://en.wikipedia.org/wiki/Tatra_KT4) übernommen, für die umgebauten Wagen aber nicht belegt. Welcher Wagen auf welcher Linie fuhr, ist nicht belegt. Einzelheiten stehen in `docs/fahrzeugmodelle.md`.

## Haltestellen

Je Bahnsteig stehen ein Mast mit Zeichen 224, Namensschild, Linien und beleuchtetem Fahrplankasten, ein Unterstand aus Glas mit Bank und Papierkorb, Leitstreifen und eine Anzeige mit den nächsten Abfahrten, Verspätungen und Ausfällen. Namen, Linien und Zeiten kommen aus dem Paket. Aussehen und Standorte sind angenommen, der Aufbau folgt grob dem [VBB-Handbuch](https://www.vbb.de/handbuch). Logos fehlen bewusst.

## Arbeitswagen

| Wagen | Bauart | Aufträge im Spiel | Fährt im Paket |
| --- | --- | --- | --- |
| Brandenburg 154, 174, 306 | KT4D, KT4DMC, T57 | enteisen, räumen, Dienstfahrt | Brandenburg |
| Cottbus 65, 92, 901 | KT4D, T57, T57 | enteisen, schleifen, schmieren, räumen, Dienstfahrt | Cottbus |
| Erfurt 1, 2, 4 | KT4D-C, T2D, KT4D | schmieren, enteisen, räumen, Fahrschule, Dienstfahrt | Erfurt |
| Frankfurt (Oder) 2, 501 | T57, T6A2M | räumen, schleifen, schmieren, Fahrleitung beobachten, enteisen | Frankfurt (Oder) |
| Potsdam 303, 400 | Windhoff SPF60, Combino-Prototyp | schleifen, Schnee räumen, Fahrschule, Fahrleitung beobachten | Potsdam |

- **Belegt:** Nummer, Bauart, Baujahr und Verwendung nach Wagenparklisten, dazu Hauptmaße der Bauart. Quellen stehen in `vehicles-src/atw-*/provenance.json`.
- **Angenommen:** Aussehen, Zubehör wie Pflug und Schleifgerät, Türen, Kennlinien. Beim Windhoff SPF60 stammen Maße und Masse vom ähnlichen SF60 der BVG, beim Combino-Prototyp ist die Länge nicht belegt. Beim Erfurter Wagen 4 sind auch die Farben angenommen.
- **Offen:** Beim Erfurter Wagen 2 widersprechen sich die Quellen zum Baujahr, deshalb fehlt es im Profil. Der Erfurter Turmwagen 21 (abgestellt) ist nicht gebaut.
- **Schneepflug 312 in Potsdam:** Er hängt bei „Schnee räumen“ am Tw 303 oder Tw 400 und senkt sich unter 15 km/h mit E. Tempo und Dauer sind Spielregel.
- **Fahrschule:** Das Fahrlehrerpult löst unterwegs Störungen und Gefahrbremsungen aus. Wer nach einer Störung innerhalb von 45 Sekunden hält, besteht die Übung.
- **Gäste:** Das Paketformat kann Wagen aus anderen Städten als Gast kennzeichnen. Seit alle Arbeitswagen ein eigenes Netz haben, nutzt das kein Paket mehr.
- **Spielregel:** Tempobereiche, Länge der Aufträge und Wirkung der Geräte. Betriebliche Vorgaben sind nicht belegt.

Neu erzeugen: Modelle mit `vehicles-src/blender/build_tramverse_fleet.py` (`TRAMVERSE_NUR=ATW` baut nur diese), danach `python tools/vehicle_profiles.py <Exportordner>` und den Import der betroffenen Stadt.

## Stadtpakete

Die App enthält nur das Spiel. Beim ersten Start wählst du die Städte, später unter „Städte“. Jede Stadt gibt es in zwei Größen:

| Auswahl | Inhalt |
| --- | --- |
| Kompakt | Gleise, Häuser, Wagen, Fahrplan, Boden mit grobem Luftbild |
| Voll | dazu das scharfe Luftbild rund um die Gleise |

Von Kompakt auf Voll lädt die App nur, was fehlt. Sie zeigt Größe und freien Speicher, reiht mehrere Städte hintereinander, hält an und setzt fort, prüft SHA-256 und Signatur und lehnt ältere Fassungen ab. Ändert sich die Stadt, in der du gerade fährst, gilt die neue Fassung nach einem Neustart.

Ohne eigene Adresse nimmt die App die Städte aus dem neuesten Release auf GitHub. „Stadtdatei öffnen“ übernimmt ein Archiv (`.tvpaket`) vom Gerät, am PC geht auch Hineinziehen. Ein eigenes Verzeichnis entsteht so:

```sh
python tools/tv.py catalog dist --out angebot
python tools/tv.py serve angebot --port 8000
```

Ein Archiv besteht aus der Kennung `TVPAKET1`, zwei Längen (je 4 Byte), Manifest, Signatur und den Dateien in fester Reihenfolge, Weglassbares am Ende. So reicht für Kompakt der vordere Teil.

## Haltestellen in Brandenburg

Nach Fotos vom Dezember 2026: hohes Schild mit runden Ecken am grünen Mast (Zeichen 224, Name der Haltestelle, je Zeile Linie und „Richtung …“, Ziele in Hohenstücken zusammengefasst) und zwei Bauarten von Wartehäuschen, eine mit silbernem Rahmen und gelben Glasstreifen, eine dunkle mit gewölbtem Dach und Leuchtkästen. Maße, Farben und welche Bauart an welchem Halt steht, sind angenommen. Die Liniennummern sind gelb (1) und grün (6) wie auf den Aushängen, Fahrten in den Betriebshof stehen nicht auf dem Schild. Werbung, Logos und Telefonnummern fehlen bewusst.

## Updates

Beim Start fragt die App über HTTPS bei GitHub nach einer neuen Fassung, höchstens alle 15 Minuten und abschaltbar, und lädt sie gleich herunter. Installiert wird nur, wenn du es auslöst. Das Verzeichnis im Release (`verzeichnis.json`) trägt dieselbe Signatur wie die Stadtpakete, die Datei selbst muss in Größe und SHA-256 dazu passen, geprüft wird vor dem Öffnen noch einmal. Unter Windows beginnt dann das Setup, unter Android fragt das System nach der Erlaubnis. Städte, Einstellungen und Spielstände bleiben liegen.

App und Städte liegen getrennt:

| Veröffentlichung | Inhalt |
| --- | --- |
| `v<Version>` | EXE, MSI, APK, `verzeichnis.json` und `verzeichnis.sig` für den App-Updater, Prüfsummen |
| `stadtdaten` (fest, für alle Versionen) | Stadtarchive für Android und Windows und das signierte `stadtverzeichnis.json` |

Die App holt die Städteliste immer aus `stadtdaten`. Archive heißen nach Version und Inhalt und werden nie überschrieben, ältere Einträge bleiben für ältere Apps. Je Stadt gilt die neueste Fassung, die zur App passt. Die zuletzt geprüfte Liste bleibt auf dem Gerät und gilt, wenn keine neue zu holen ist. Beim Übernehmen eines Downloads bleibt die alte Fassung liegen, bis die neue an ihrem Platz ist. Ein eigenes Verzeichnis (Feld in der App) darf wie bisher unsigniert sein, die Pakete darin nicht.

Beides funktioniert erst, wenn veröffentlicht ist.

## Was belegt ist und was nicht

| Bereich | Belegt | Abgeleitet | Angenommen oder Platzhalter |
| --- | --- | --- | --- |
| Gleis | Lage, Weichen, Kreuzungen, Spurweite (OpenStreetMap) | geglättete Trassierung, Fahrtrichtung aus der Lage zum Gegengleis | Weichenantrieb, Verschluss, Grundstellung |
| Halte | Name und Lage | Bahnsteigkante und nutzbare Länge an 16 von 22 Bahnsteigen | Haltepunkt 1,5 m vor dem Ende, Höhe 20 cm, übrige Bahnsteige |
| Geschwindigkeit | – | – | alles: 30 km/h Grundwert, Bögen nach 0,65 m/s² Seitenbeschleunigung, 15 km/h gegen die Spitze |
| Höhen | – | – | fehlen, das Gelände ist eben |
| Fahrleitungsmasten | – | – | 124 Masten stehen nach OSM und sind nicht bestätigt (Brandenburg 56, Cottbus 42, Potsdam 22, Frankfurt (Oder) 4). Getragenes Gleis, Querseile und fehlende Höhen (7,6 m) sind angenommen, alle übrigen Masten stehen nach Regel alle 30 m |
| Signale | – | – | in Brandenburg nur die Fahrsignale an der Neuendorfer Straße und in der Bauhofstraße („unbestätigt“); Ampelanlagen, Weichen und eingleisige Abschnitte arbeiten ohne Mast und erscheinen in der Anzeige als Simulationshilfe. In Potsdam stehen die Signale aus OSM mit dem Hinweis „unbestätigt“ |
| Fahrplan | Fahrzeiten der Linien (GTFS-Datensatz des VBB, CC BY 4.0) | Kurse | Fahrzeug je Kurs, Umläufe, Fahrgastzahlen |
| Straßenverkehr | Lage, Einbahnregeln, Tempo und Brücken der Straßen von der Bundesstraße bis zur Kreisstraße, Querungen mit dem Gleis (OpenStreetMap) | Höhe aus Geländemodell und Brückendecks | Spurlage, Vorfahrt nach Straßenart, Ampelplan der Straßenknoten, Menge und Mischung; kurze Stücke an Querungen von Straßen, die im Export fehlen |
| 48T | Länge, Breite, Leermasse, Leistung, Sitzplätze, Höchstgeschwindigkeit (Hersteller), Gelenk- und Achsabstände (Wikipedia, ungeprüft) | Überhang, größte Masse, Achslasten | Kennlinien, Laufwiderstand, rotierende Masse, Türlage, Pult, Modell, Töne |
| Stadt | Luftbild (DOP20) als Boden | Grundrisse aus der ALKIS-Gebäudekarte | Gebäudehöhen, Fassadenart (Putz, Klinker, Platte), Fahrdrahthöhe, Borde, Wartehäuschen, Bäume |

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

**Gleise.** In Pflaster, Asphalt und Beton liegen Rillenschienen mit schwarzer Vergussfuge auf beiden Seiten, im Schotter Vignolschienen auf Schwellen. Maße und Fugenbreite sind angenommen.

**Fahrgefühl.** An jeder Weiche bekommt der Aufbau einen Stoß je Fahrwerk, hörbar als Doppelschlag der Achsen. Der Kopf des Fahrers hängt an einer Feder: Er geht beim Anfahren zurück, beim Bremsen vor und schaut bis 9 Grad in den Bogen. Rollen, Motor, Getriebe, Quietschen in engen Bögen, Fahrtwind und Bremse sind eigene Töne aus `tools/godot/make_sounds.py`. Stärke und Klang sind gewählt, keine Aufnahme und keine Messung. Ausnahme ist der 48T: Rollgeräusch und Fahrton sind an zwei Videos aus Brandenburger Wagen gemessen (dumpfes Rollen, darüber der Sington, kein Getriebeton). Für 46T und 47T ist derselbe Klang angenommen. Er steigt beim Anfahren gleitend (bei etwa 50 km/h rund 600 Hz) und fällt beim Rollen und Bremsen wieder ab, dazu laufen zwei leise Töne um 4190 Hz um ein Drittel des Fahrtons auseinander. Die Zuordnung zum Tempo (43 Hz je m/s) beruht auf der geschätzten Angabe von etwa 50 km/h, die Lautstärken sind angenommen. Die KTNF6 haben einen eigenen Klang, nachgebaut nach einer YouTube-Aufnahme von Tw 178 in Brandenburg (die Aufnahme liegt nicht im Projekt): gemessenes Rollgeräusch und unter Zug und Strombremse ein Pfeifton mit zwei leiseren Tönen darüber. Die Zuordnung zum Tempo (115 Hz je m/s) und die Lautstärken sind angenommen, ebenso die Übertragung auf die Cottbuser KTNF6. Während der Stromabnehmer fährt, läuft ein Antriebston, am Draht und in der Ruhelage schlägt die Wippe an. Bei der Combino-Familie einschließlich Potsdam Tw 400 werden die nicht belegten generischen Motor- und Getriebetöne nicht abgespielt; Roll-, Funktions- und Warngeräusche bleiben erhalten.

**Entgleisen.** Aus Tempo, Krümmung und Überhöhung folgt die Querkraft je Fahrwerk. Hebt das innere Rad länger als 0,25 s ab, entgleist das Fahrzeug, rutscht mit Reibung 0,35 aus und die Fahrt ist zu Ende. Bei 1000 mm Spur und 25 m Radius liegt die Grenze bei rund 35 km/h. Auf dem Ring werden bei zulässiger Fahrt höchstens 17 % der Kippgrenze erreicht. Umkippen wird als Entgleisen dargestellt.

**Zusammenstoß.** Trifft ein Fahrzeugende auf eine andere Bahn, tauschen beide Impuls aus, die getroffene Bahn wird angeschoben. Ab 7 m/s Aufprall entgleisen beide. Das gilt auch an Kreuzungen und Weichen (`collisions.gd`). Das Gleisende wirkt wie ein fester Prellbock. Straßenfahrzeuge werden nach Masse, Tempo und Winkel weggeschoben, rutschen und drehen sich, die Bahn verliert Tempo und kann Schaden nehmen. Verformung wird nicht gerechnet. Danach ruft man die Leitstelle, Blaulicht kommt, das Gleis ist gesperrt und die KI-Bahnen warten. Fußgänger springen zurück; ein Personenunfall wird nicht gezeigt, das Bild blendet ab. Schwerpunkt, Federraten, Dämpfung, Stoßzahl und Grenzwerte sind Annahmen, kein Hersteller nennt sie.

**Ampeln für die Bahn.** Die Steuerung richtet sich nach den angemeldeten Wagen, es gibt keinen festen Takt. Mit angemeldetem IBIS meldet sich die Bahn je nach Stadt 200 bis 300 m vorher an (am PC mit Handbedienung erst nach dem Anmelden, sonst automatisch), ohne IBIS erst kurz vor dem Signal. Der Querverkehr bekommt Gelb, dann folgt die Räumzeit, dann Fahrt in der passenden Richtung. Endet die Fahrt, zeigt das Signal erst „Halt erwarten“. Liegt die Ampel bis 60 m hinter einem Halt, fordert die Bahn sie zur Abfahrtszeit an. Wo das Stadtprofil es vorsieht, haben Fahrsignale eigene Felder für „Anforderung gespeichert“ (A) und „Türen schließen“ (T). Alle Abstände und Schaltzeiten sind Simulationswerte, nicht die der Betriebe. Busse haben keine eigene Anmeldung.

**Verkehr.** Pkw, Transporter, Lkw, Busse und Fußgänger fahren und gehen auf den Straßen des Pakets, im Umkreis von 300 m, höchstens 40 Fahrzeuge. An Straßenknoten biegen sie ab, beachten Vorfahrt oder Ampel und fahren nur ein, wenn dahinter Platz ist. Vor dem Gleis halten sie an gesteuerten Übergängen bei Gelb und Rot, an den anderen, wenn eine Bahn kommt oder dort steht. KI-Bahnen halten vor Unfällen und Fahrzeugen auf dem Gleis. Die Verkehrsmenge folgt der Tageszeit. Im Schichtdienst machen Autofahrende selten Fehler, je nach Einstellung.

**Einsatzfahrzeuge.** Rettungswagen, Feuerwehr und Polizei fahren zu zufälligen Einsätzen und zu Unfällen, mit Blaulicht und Martinshorn. Andere machen Platz, KI-Bahnen warten.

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

### Schichtdienst, Unfälle, Straßenverkehr, 26. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Vertrag 1.5.0 mit Gegenbeispielen, Fahrdynamik, Fahrzeugmodelle, Import, Fahrplanwerkzeug, Paket-Manager | alle 124 Python-Tests bestanden |
| GUT-Tests, darunter 7 für Unfälle, 5 für Verkehr, 16 für Totmann, Türen und Störungen | 66 von 66 bestanden |
| `drive_tests.gd` mit allen 17 Wagen | 140.206 Prüfungen, kein Fehler. Gefahrbremswege unter BOStrab Anlage 2 |
| `shift_tests.gd`: Dienstplan, Halle, Aufrüsten, Fahrt, Ablösung, Krankmeldung, Wagentausch, Speichern | je Stadt 59 Prüfungen, kein Fehler |
| `app_tests.gd` | Potsdam 100, Brandenburg 124, beiliegendes Paket nach Vertrag 1.2.0 88 Prüfungen, kein Fehler |
| Dauerlauf mit echtem Straßennetz, 12 Läufe in beiden Städten | kein Unfall zwischen KI-Fahrzeugen, kein Dauerstau, längster Halt 100 s |
| Windows-Export unter Wine, ohne Grafikkarte | Dienst antreten, Halle und freie Fahrt in Potsdam laufen, kein Skriptfehler |
| Android-Export | gebaut, Signatur gültig, auf keinem Gerät gestartet |

### Potsdamer Fuhrpark (rc5.2), 27. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Vertrag, Import, Fahrplanwerkzeug, Fahrzeugmodelle, Fahrdynamik, Paket-Manager und Updater | alle Python-Tests bestanden |
| GUT-Tests mit Fuhrparkliste, Platzhalter-Szenen und Gerätesteuerung | 96 von 96 bestanden |
| `app_tests.gd`: Brandenburg 132, Potsdam 139, Frankfurt 123, Cottbus 132, Erfurt 141 | kein Fehler |
| `shift_tests.gd`: Brandenburg 382, Potsdam 594, Frankfurt 158, Cottbus 276, Erfurt 379 | kein Fehler |
| `drive_tests.gd` mit dem Combino XL | 212.321 Prüfungen, kein Fehler |
| `city_tests.gd` | 103 Prüfungen, kein Fehler |

### Schlanke App, Updater, IBIS (rc5.1), 27. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Vertrag, Import, Fahrplanwerkzeug, Fahrzeugmodelle, Fahrdynamik, Paket-Manager und Updater | alle Python-Tests bestanden |
| GUT-Tests | 86 von 86 bestanden |
| `app_tests.gd` | Brandenburg 131, Potsdam 127, Frankfurt (Oder) 122, Cottbus 131, Erfurt 130 Prüfungen, kein Fehler |
| `shift_tests.gd` | Brandenburg 382, Potsdam 488, Frankfurt (Oder) 158, Cottbus 276, Erfurt 379 Prüfungen, kein Fehler |
| `ibis_tests.gd` | Brandenburg 67, Potsdam 151, Frankfurt (Oder) 75, Cottbus 119, Erfurt 143 Prüfungen, kein Fehler |
| Paket-Manager gegen einen Testserver | beschädigtes, gefälschtes, älteres und unterbrochenes Archiv, falsche Plattform, Warteschlange, Entfernen: wie erwartet |
| Updater gegen einen nachgestellten GitHub-Server | neue, alte, fremd signierte und beschädigte Fassung, Verbindung ohne HTTPS: wie erwartet |
| Setup und MSI unter Wine 12 | ersetzen rc5, Deinstallation hinterlässt nichts |
| APK | 45 MB, bisherige Signatur, auf keinem Gerät gestartet |

| Stadt (Android) | Kompakt | Voll |
| --- | --- | --- |
| Potsdam | 79 MB | 182 MB |
| Brandenburg an der Havel | 37 MB | 84 MB |
| Erfurt | 26 MB | 51 MB |
| Cottbus | 17 MB | 33 MB |
| Frankfurt (Oder) | 11 MB | 25 MB |

### Ganz Potsdam, Türen, Stromabnehmer und Frost (rc5), 27. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Import von ganz Potsdam | Vertragsprüfung ohne Fehler, 442 Warnungen, alle 43 Fahrwege des Fahrplans gehen auf |
| Vergleich Frankfurt (Oder) vor und nach dem schnelleren Import | Dateien identisch |
| GUT-Tests | 83 von 83 bestanden |
| `app_tests.gd` | Brandenburg 131, Potsdam 127, Frankfurt (Oder) 122, Cottbus 131, Erfurt 130 Prüfungen, kein Fehler |
| `shift_tests.gd` | je Stadt 59 Prüfungen, kein Fehler |
| KI-Bahnen in Potsdam ohne Autos, vier Läufe von 90 Minuten an verschiedenen Enden des Netzes | keine Bahn steht länger als 150 s, keine Überlappung, kein überfahrenes Haltsignal. 182 von 193 Gleisstücken der Linien wurden befahren |
| KI-Bahnen bei Frost mit Einzeltüren in Potsdam und Brandenburg | ebenso, keine Bahn bleibt am Eis liegen |
| Dasselbe mit Autos ohne Frost, vier Läufe von 11 bis 12 Minuten | ebenso, kein Auto in einer Bahn |

### Hof, Anruf der Leitstelle, Pause am Endhalt (0.2.8), 2. Januar 2027

| Ausgeführt | Ergebnis |
| --- | --- |
| `shift_tests.gd` Brandenburg, mit Pause und Nachfragen am Endhalt | 382 Prüfungen, kein Fehler |
| `shift_tests.gd` Potsdam 677, Erfurt 770, Cottbus 278, Frankfurt (Oder) 173 Prüfungen | kein Fehler. Die Läufe begannen vor Pause und Nachfragen |
| `app_tests.gd` Erfurt | 152 Prüfungen, kein Fehler |
| GUT `test_hall_walk`: Hof, Tür, Wände, Rundgang | 5 bestanden |
| Ganze Testreihe (`pytest tests`), nur mit dem beiliegenden Paket Frankfurt (Oder) | 236 bestanden, 25 übersprungen, 5 Fehler: Die Hallendateien trugen noch Vertrag 1.16.0. Nach `tv_import.py depot` bestehen `test_geoimport.py` und `test_contracts.py`, die ganze Reihe ist danach nicht wiederholt |
| Bilder vom Hof in allen fünf Städten bei Tag, Erfurt auch nachts | angesehen. Nach der letzten Korrektur an der Tür in Frankfurt (Oder) gibt es kein neues Bild |

Pause und Nachfragen prüft der Test mit vorgestellter Uhr. Offen bleibt der Test auf einem echten Handy.

### Hallen, selbst laufen, Wagennummern, Innenkamera (0.2.7), 2. Januar 2027

Veröffentlicht, der volle Testlauf lief auf GitHub (266 bestanden). Die Tabelle zeigt den Stand der Übergabe davor.

| Ausgeführt | Ergebnis |
| --- | --- |
| `shift_tests.gd` mit Rundgang zu Fuß | Brandenburg 392, Potsdam 714, Erfurt 814, Cottbus 287, Frankfurt (Oder) 169 Prüfungen, kein Fehler |
| `ibis_tests.gd` Brandenburg | 67 Prüfungen, kein Fehler |
| `app_tests.gd` Erfurt | 152 Prüfungen, 1 Fehler: „Vorn am Wagen stehen Linie 3 und das Ziel“. Die Prüfung kannte die in Wörter geteilte Schrift auf gewölbten Fronten nicht. Sie ist angepasst, aber nicht wiederholt |
| `test_contracts.py` | 16 bestanden, 2 übersprungen |
| GUT einzeln: `test_hall_walk`, `test_hall_light`, `test_line_signs`, `test_car_numbers`, `test_passenger_view` | alle bestanden |
| Fahrgastraum der 32 Wagen in den fünf Städten (`saloon.gd`, beim Bau der Pakete) | keine Löcher mehr. Vorher sah man bei den nachgemessenen Bauarten am Gelenk, am Boden oder an den Fensterrahmen nach draußen |

Nach diesen Läufen änderten sich die Bodenhöhe am Anfang des Gangs (`saloon.gd`) und die Hilfezeile am PC (`stroll_pad.gd`).

**Nachprüfung unter Windows mit Godot 4.8, ohne Fenster**

| Ausgeführt | Ergebnis |
| --- | --- |
| Potsdam neu importiert | 0 Fehler, 486 Warnungen, davon 169 nur durch OSM belegte Signale (`unconfirmed`) |
| Frankfurt (Oder), beiliegendes Paket 0.1.5 ohne Depotdaten | `app_tests.gd` 124 und `shift_tests.gd` 169 Prüfungen, jeweils 0 Fehler |
| Zufallsbediener Frankfurt (Oder), Startwerte 1 und 2, je 40 Sekunden bei 20 Bildern/s | 0 Fehler und keine Leckmeldungen. Bei Startwert 1 zusätzlich 12 Stickrichtungen geprüft, 12 Bewegungen, horizontal bis 1,04 m vom Start |
| Gezielte Windows-Prüfung von Paketmanager, Verträgen und Geodaten | 11 Tests bestanden, darunter Paketwechsel und Rücklesen |

Die vollständige lokale Testreihe wurde vor Abschluss abgebrochen. Die gezielten Nachprüfungen decken die korrigierten Fehler ab. Die Prüfung aller fünf gebauten Stadtpakete bleibt dem GitHub-Bau vorbehalten.

Beim Hallenaufbau ohne Depotplan kam ein untypisiertes leeres Array an. Die Nachbarliste ist jetzt auch in diesem Fall typisiert. Die Fußsteuerung erzeugte zwei Knöpfe und eine Beschriftung doppelt. Nach der Korrektur meldete Godot beim Beenden keine verwaisten Elemente mehr. Der Schichttest setzt die Einzeltürbedienung selbst, auch wenn sie im Testprofil ausgeschaltet war. Der SQLite-Rücklesetest prüft jetzt auch Pfade mit Leerzeichen und Raute.

Offen bleibt der Test auf einem echten Handy, insbesondere das frühere Flackern in der Halle.

### Crashtest (0.2.6), 2. Januar 2027

Ein Zufallsbediener (`game/tests/stress/monkey.gd`) tippt, zieht, drückt Tasten, wechselt Modi, Wagen und Städte, bricht Ladevorgänge ab, dreht das Fenster und schickt die App in den Hintergrund. Gleicher Startwert heißt weitgehend gleiche Folge, nur Ladezeiten verschieben sie. Im fertigen Bau prüft GDScript leere Objekte nicht mehr, deshalb zählt im Test jede Fehlermeldung als möglicher Absturz.

| Ausgeführt | Vorher | Jetzt |
| --- | --- | --- |
| Zufällige Bedienung im fertigen Bau, je 4 Minuten | 3 von 5 Läufen in Erfurt stürzen ab (Speicherzugriffsfehler), darunter die Startwerte 21 und 23 | 21, 23, 45, 46 und 47 (Erfurt) sowie 44 und 48 (Frankfurt (Oder)) laufen ohne Absturz und ohne Fehlermeldung durch, kurz vor der Endfassung auch 41, 42 und 43 |
| 90 Spielminuten am Stück mit Kamerafahrt durch Erfurt | Speicher der Engine wächst von 398 auf 585 MB | von 398 auf 556 MB. Das hängt am Ort, nicht an der Zeit, siehe nächste Zeile |
| acht Runden über dieselben neun Stellen in Erfurt, zusammen 24 Spielminuten | – | 539,9 MB nach jeder Runde |
| 36 Neubauten der Spielwelt | 39 Objekte bleiben je Neubau liegen | 0 |
| zwölf Wechsel zwischen Erfurt und Frankfurt (Oder) mit Fahrt | – | je Stadt gleich viele Objekte und gleich viel Speicher |
| Dateien mit je einem falschen, fehlenden oder unsinnigen Wert: Einstellungen, Dienst, Manifest, Fahrzeugprofil, fremdes Stadtverzeichnis | 948 Fehlermeldungen | 0 |
| App beim Speichern abgeschossen (SIGKILL) | – | der letzte fertige oder der gerade geschriebene Stand gilt |
| App beim Einspielen einer Stadt abgeschossen | – | die alte oder die neue Fassung ist ganz da |
| C++-Teil mit 9.200 beschädigten Datenbanken und unsinnigen Werten, mit AddressSanitizer und UBSan | – | kein Speicherfehler |

Der Absturz: `operate()` am Pult wartet kurz und lässt die Taste dann los. Endet die Fahrt genau dazwischen, ist der Fahrerstand nicht mehr in der Szene, `get_tree()` liefert nichts und der Griff danach beendet die fertige App. Der Speicher: Wechselte eine Kachel ihre Stufe, bevor sie geladen war, hielt der Ladefaden sie für immer fest.

Startwert 44 beendete die App zunächst noch einmal: Der Zufallsbediener rief „Überbrücken“ in der Stadterkundung auf, wo es keinen eigenen Wagen gibt. Am Bildschirm ist das nicht zu erreichen, `_act()` prüft es jetzt trotzdem.

Simuliert, nicht am Gerät: Hintergrund, Zurück-Geste, Drehen und Speicherwarnung kommen als Meldung der Engine, nicht von Android. Offen: Verhalten auf einem echten Handy, Grafiktreiber, Wärme, und ab wann Android die App wegen Speichermangel beendet.

`tests/test_stress.py` läuft bei jedem Bau mit, mit `STRESS=5` fünfmal so lang.

### Flackern in der Abstellhalle (0.2.5), 2. Januar 2027

Bei offenen Türen flackerten am Handy die Halle, das Pult und das IBIS. Ursache: Der mobile Renderer von Godot 4.8 führt die Nummern der Lampen nur einmal je Bild, auch wenn der Außenspiegel ein zweites Bild rechnet. Die Hallenlampen lagen auf einer Sichtebene, die nur der Spiegel sah. Das Hauptbild rechnete sie deshalb in jedem zweiten Bild mit falschen Daten und sonst gar nicht.

| Prüfung, mobiler Renderer in der Testumgebung | Ergebnis |
| --- | --- |
| Erfurter Combino in der Halle, Tag, Türen zu | acht Bilder in Folge gleich hell |
| dasselbe mit offenen Türen, vorher | Helligkeit am Tor wechselt je Bild zwischen 0,417 und 0,533 |
| dasselbe mit offenen Türen, jetzt | 0 von 564.480 Bildpunkten ändern sich von Bild zu Bild |
| auf einem echten Handy | noch nicht geprüft |

Die Halle hat seitdem zwei gerichtete Lichter statt Lampen, und der Spiegel zeigt dort nur noch die Halle statt der Stadt dahinter.

### Fahrleitung, Tafeln, Fahrerstand und Einstellungen (rc4), 27. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Import der fünf Städte nach Vertrag 1.6.0 | Vertragsprüfung ohne Fehler, 124 kartierte Masten, 115 Signale und Tafeln |
| Vertrag, Fahrdynamik, Fahrzeugmodelle, Import, Fahrplanwerkzeug, Paket-Manager | alle Python-Tests bestanden |
| GUT-Tests, neu für Fahrleitung und Einstellungen | 78 von 78 bestanden |
| `app_tests.gd` | Brandenburg 123, Potsdam 119, Frankfurt (Oder) 118, Cottbus 123, Erfurt 122 Prüfungen, kein Fehler |
| `shift_tests.gd` | je Stadt 59 Prüfungen, kein Fehler |
| Flackern bei offener Tür, mobiler Renderer | vorher änderten sich nachts je Bild 23.000 von 352.000 Bildpunkten, jetzt höchstens 70 von 192.000 |

### Fünf Städte (erster Stand von rc3), 26. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| Import der fünf Städte | Vertragsprüfung ohne Fehler. Warnungen: Brandenburg 128, Potsdam 136, Frankfurt (Oder) 68, Cottbus 132, Erfurt 130 |
| Vertrag, Fahrdynamik, Fahrzeugmodelle, Import, Fahrplanwerkzeug, Paket-Manager | alle Python-Tests bestanden |
| GUT-Tests, neu für Dreiwegeweichen und schräge Gleiskreuzungen | 71 von 71 bestanden |
| Jede freie Fahrt aller Linien von einem einfachen Regler gefahren | alle kommen am letzten Halt an, keine Entgleisung |
| `app_tests.gd` | Brandenburg 120, Potsdam 116, Frankfurt (Oder) 115, Cottbus 120, Erfurt 103 Prüfungen, kein Fehler |
| `shift_tests.gd` | je Stadt 59 Prüfungen, kein Fehler |
| KI-Bahnen an allen Gleiskreuzungen, je 8 bis 12 Minuten | kein Stoß, keine Bahn steht länger als 150 s |
| Dauerlauf mit Straßenverkehr in den vier neuen Netzen, je 12 Minuten | kein Unfall, längster Halt 110 s, je Lauf bis zu vier kurze optische Überschneidungen von Autos an engen Kreuzungen |
| Paket nach Vertrag 1.2.0 | öffnet und fährt |
| Windows: Setup und MSI unter Wine 12, ohne Grafikkarte | installieren, starten und entfernen sich sauber, Fahrt in Potsdam beginnt, kein Skriptfehler |
| Android-Export | gebaut, Signatur gültig, auf keinem Gerät gestartet |

Dabei behoben: Blick beim senkrechten Wischen verkehrt herum, Bahnen streiften sich an spitzwinkligen Gleiskreuzungen, zwei Bahnen standen sich zwischen zwei eingleisigen Abschnitten in Brandenburg gegenüber.

Bekannt ist: Einsatzfahrzeuge und Busse in engen Kurven können sich mit anderen Fahrzeugen kurz optisch überschneiden. Auf einem künstlichen Straßengitter, das nur zum Testen dient, gab es in einem von drei Läufen einen Unfall mit Stau.

Die Städte laufen im Test mit einer vereinfachten Karte und Darstellung. `test_app` scheitert im Projektordner weiter an einem Knotennamen der Abfahrtstafel, der Test sucht ihn in der Testkopie anders.

### Stadtwahl und Erfurter Arbeitswagen (rc3), 27. Dezember 2026

| Prüfung | Ergebnis |
| --- | --- |
| `city_tests.gd`: alle fünf Städte in einem Programmlauf wechseln, je eine Fahrplanfahrt beginnen, alle 13 Arbeitswagen von einer Seite aus starten | 103 Prüfungen, kein Fehler |
| `app_tests.gd` | Brandenburg 121, Potsdam 117, Frankfurt (Oder) 116, Cottbus 121, Erfurt 120 Prüfungen, kein Fehler |
| `shift_tests.gd` | je Stadt 59 Prüfungen, kein Fehler |
| Vertrag, Fahrdynamik, Fahrzeugmodelle, Import, Fahrplanwerkzeug, Paket-Manager, GUT (71) | alle Tests bestanden |

Dabei behoben: Die App startete immer in Brandenburg, eine andere Stadt gab es nur unter „Stadtpakete“ und erst nach einem Neustart. Nach einem Update zeigte die Wagenliste bis zum ersten Öffnen einer Stadt noch das alte Paket.

**Nicht geprüft:** ein echtes Android-Gerät, ein echter Windows-PC, eine echte Grafikkarte, Bildrate, Speicherbedarf und Wärme auf einem Gerät, Ton. Alle Bilder stammen von einem Software-Renderer.

Beim Stand von Teil 3 liefen noch ein Linux- und ein Windows-Export (unter Wine) und ein x86-Bau in einem virtuellen Android-Gerät mit OpenGL. **Vulkan auf Android ist offen:** Mit dem Vulkan-Treiber des virtuellen Geräts stürzte die App damals ab, ohne Vulkan lief sie.

## Grenzen

- Der Updater lief hier gegen einen nachgestellten Server. Die Installation auf einem echten Android-Gerät und einem echten Windows-PC ist nicht geprüft.
- Das scharfe Luftbild lässt sich weglassen, einzelne Stadtteile nicht.

- Ohne Vulkan (OpenGL) gibt es keine Schatten, weil Godot die Szene mit Schatten dort deutlich zu hell zeichnet.
- Gleise sind höchstens 60 Promille steil, der Wert ist angenommen. Unter Bahnanlagen und großen Brücken fehlt das Bauwerk über dem Gleis.
- An der Glienicker Brücke wenden die Bahnen in einem Gleisdreieck und müssten dabei rückwärts fahren. Das entfällt: Die Fahrt endet am Ausstieg, die nächste beginnt am Einstieg.
- Es fahren höchstens acht KI-Bahnen gleichzeitig. In großen Netzen sind das die in deiner Nähe.
- Im Potsdamer Betriebshof liegen alle Gleise, dort fährt aber nichts. Die Fahrten beginnen am Halt „Abzweig Betriebshof ViP“.
- Das Umsetzen in den hinteren Fahrerstand entfällt, der 48T hat nur einen. Rückwärts fahren geht.
- Kein Signalstandort ist belegt. Potsdam, Cottbus und Erfurt zeigen die aus OpenStreetMap, Brandenburg und Frankfurt (Oder) keine. Erfundene Signale gibt es nur im Testfeld, das der App nicht beiliegt.
- Der Fahrstrom fällt am Streckentrenner nicht wirklich aus.
- Wohnstraßen fehlen, der Straßenexport enthält nur die größeren Straßen.
- Frankfurt (Oder) und Cottbus sind nur Innenstadt-Ausschnitte. Nicht jede Stadt hat an jedem Tag Fahrten. Ohne Fahrplan am gewählten Tag gibt es keinen Dienst.
- Die Potsdamer Tatras und der Erfurter Combino Classic fahren im Spiel allein, üblich sind Züge aus zwei Wagen.
- Dreiwegeweichen (Cottbus) sind zwei Weichen kurz hintereinander. Das Pult zeigt sie als eine und stellt beide zusammen.

## Selbst bauen

```sh
pip install -r tools/requirements.txt
python tools/fetch_gut.py
python tools/tv.py keygen ~/.tramverse-keys
python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data data/brandenburg-havel --out packages-src/brandenburg-havel-current
python tools/tv.py build packages-src/brandenburg-havel-current --key ~/.tramverse-keys/private.pem --godot <godot> --bundle
GODOT=<godot> python -m pytest tests
<godot> --headless --path game --export-debug Android Tramverse.apk
<godot> --headless --path game --export-release Windows Tramverse.exe
```

`--bundle` legt das Paket nach `game/packages` und tauscht den Prüfschlüssel der App gegen den zu deinem privaten Schlüssel. Der private Schlüssel bleibt außerhalb des Projekts. Für Android braucht Godot in den Editor-Einstellungen das Android-SDK und ein Java-SDK, sonst nichts: Die native Bibliothek liegt bei. Godot 4.8 verlangt im SDK `platform-tools`, `build-tools;36.1.0` und die Kommandozeilenwerkzeuge unter `cmdline-tools/latest`. Für `--export-release Android` gehört der Signaturschlüssel in `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` und `_PASSWORD`. Die Exportvorlagen lassen die Städte weg. `tools/tv.py catalog game/packages --out <ordner>` macht daraus Stadtarchive. Neben `Tramverse.exe` müssen `Tramverse.pck` und die DLL liegen bleiben.

Bilder aufnehmen: `game/tests/app_bilder.gd`.

### Automatischer Bau auf GitHub

Der Ablauf „Release bauen“ (`.github/workflows/release.yml`) baut aus `main` alle fünf Städte, führt die Tests aus und erzeugt APK, Setup-EXE, MSI, die Stadtarchive und die signierten Verzeichnisse; `tools/release/veroeffentlichen.sh` lädt erst die Städte hoch, prüft sie, ersetzt dann das Stadtverzeichnis und legt zuletzt die App an. Er startet nach jedem Push auf `main`, der App, Städte oder Bau ändert, und veröffentlicht, wenn alle Tests bestehen. `[kein release]` in der Commit-Nachricht lässt das aus. Ist die Version schon veröffentlicht, zählt `tools/release/version.py` die letzte Stelle hoch. Er legt den Tag `v<Version>` und das Release an, mit dem Text aus `docs/releases/<Version>.md`, sonst mit den Commits. Von Hand unter „Actions“ geht es auch, ohne Haken „Als Release veröffentlichen“ liegen die Dateien dann nur sieben Tage beim Lauf.

| Secret | Inhalt |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | der Android-Schlüsselspeicher, mit Base64 als Text |
| `ANDROID_KEYSTORE_PASSWORD` | das Passwort dazu, der Eintrag heißt `tramverse` |
| `PAKET_SCHLUESSEL` | Inhalt von `private.pem` für die Stadtpakete |

Mit anderen Schlüsseln nehmen installierte Apps weder Updates noch Stadtpakete an. Der Bau bricht deshalb ab, wenn ein Schlüssel nicht der bisherige ist. Dieselben Schritte laufen unter Linux auch ohne GitHub mit `tools/release/bauen.sh`.

## Änderungen am Vertrag

**1.16.1** (Klarstellung): `TvRenderApi.stroll_act` kennt `inside`, damit der Fahrer nach einem Wagentausch schon in der Halle steht. Am Format der Pakete ändert sich nichts.

**1.16.0** (Hallen der Betriebshöfe, Wagennummern, selbst laufen): Ein Paket kann `depot.json` mitbringen (Format `tramverse.depot`): Größe, schräge Stirnwand, Dachlinie, Binder, Gleise mit Nummern, Oberlichter, Platz des eigenen Wagens und die Bauart, nach der die App zeichnet. Die Datenbank hält es in der Tabelle `package` unter dem Schlüssel `depot`. Neu sind die Regeln H1 bis H3. Pakete ohne die Datei bleiben gültig, dort zeigt die App die erfundene Halle. Das Fahrzeugprofil kennt `visual.part_nodes.fleet_numbers` (Knoten mit der Wagennummer, je Wagen des Zugs eine Liste) und `operation.fleet_names` (getaufte Wagen), geprüft von Regel V11. In `TvRenderApi` lösen `start_stroll`, `stroll`, `stroll_act` und `mark_place` das bisherige `walk_hall` ab, den Stand des Fußgängers beschreibt `TvStroll`. Neu sind auch `set_fleet_number` und `fleet_number`. Der Gang zum gekuppelten Wagen bleibt bei `start_walk` und `walk_to`.

**1.9.0** (Anbaugeräte): Das Fahrzeugprofil kennt `work.attachments`, das sind Geräte ohne eigenen Antrieb wie der Schneepflug 312. Ihre Aufgaben müssen auch in `work.tasks` stehen (V9). Neu in `TvRenderApi` ist `show_attachment`. Ältere Pakete bleiben lesbar.

**1.8.0** (Städte zum Herunterladen): Ein Dateieintrag im Manifest kann mit `part: luftbild` als weglassbar gekennzeichnet sein. Fehlt so eine Datei, ist das Paket trotzdem gültig, ist sie da, muss sie stimmen. Das Fahrzeugprofil kennt `visual.door_light_form` (Leiste geteilt oder durchgehend) und `operation.converter_tone_hz` (fester Umrichterton, gemessen an der Variobahn 435). Das Verzeichnis hat das Format 2.0.0 mit einem Archiv je Plattform. Ältere Pakete bleiben lesbar, Apps bis 0.1.0-rc5 lesen das neue Verzeichnis nicht.

**1.7.0** (Türen, Stromabnehmer, Frost): Das Fahrzeugprofil kennt unter `part_nodes` die beweglichen `pantographs` und die `door_lights`, der Fahrerstand die Funktion `deicing`. Neu im Zustand sind `door_lights`, `pantograph_lift`, `wire_contact`, `wire_frozen`, `wire_ice`, `deicing` und `deicing_warmth`, neu in `TvVehicleApi` ist `set_frost`. Ältere Pakete bleiben lesbar, ihr Stromabnehmer springt weiter zwischen zwei Stellungen.

**1.6.0** (Fahrleitung): Der Gleisgraph kennt `masts`, dazu die Tabellen `mast` und `mast_track`: Standort, Bauform, Ausleger oder Querseil mit Partner, Höhe, getragene Gleise, Leuchte, Gewichte, Nummer und der Nachweis des Standorts wie bei Signalen (T10). Pakete nach 1.5.0 bleiben lesbar, die App stellt dort alle Masten nach Regel auf. Der Signalkatalog nennt in `glyph` jetzt auch das Bild fester Tafeln (`sign_…`), der Fahrerstand in `desk` die Form des Pults, `TvRenderApi` kennt `set_picture` für Auflösung und Helligkeit.

**1.5.0** (Schichtdienst): Das Fahrzeugprofil kennt `operation` mit Art des Totmanns, Türsteuerung und möglichen Störungen, die Störungen stehen in `contracts/catalogs/faults.json` (V8). Fahrerstand: Funktionen `battery`, `cab-key`, `door-front`, `interior-light`, Anzeigen `deadman`, `battery`, `fault`. Straßen können mit `links` an Knoten zusammenhängen, dazu die Tabelle `road_link` (R4). Neue Klassen `TvFault` und `TvOperationRules`. `TvVehicleState` nennt jede Tür einzeln, Batterie, Totmann, Störungen und Schaden. `TvSimulationApi` kennt `set_rules`, `set_faults`, `act`, `cancel_trips` und `set_hazards`, `TvRenderApi` `show_hall` und `mirror`. Verkehrsteilnehmer haben im Snapshot acht statt sechs Werte. Pakete nach 1.4.0 bleiben lesbar.

**1.4.0** (Arbeitswagen): Das Fahrzeugprofil kennt `work` mit Nummer, Heimatstadt, Verwendung und Aufgaben. Arbeitswagen fahren keinen Fahrgastkurs (F8) und brauchen die Spurweite des Netzes (V7). `take_control` nimmt ein Fahrzeug an, neu sind `TvRenderApi.set_work` und `TvVehicleState.knocks`. Ein Achsstand von 0 steht für einen einzelnen Radsatz. Pakete nach 1.3.0 bleiben lesbar.

**1.3.0** (Signaltechnik): Eine Steuerung kann mit `crossing_ids` mehrere Übergänge schalten, dazu die Tabelle `controller_crossing`. Lichtsignale ohne Steuerung sind erlaubt, wenn sie dunkel stehen. Pakete nach 1.2.0 bleiben lesbar.

**1.2.0** (Teil 4 und 5): Signale mit Wirkung, Sicherungstechnik (eingleisige Abschnitte, Vorrang an Kreuzungen), Straßen (`roads.json`), Fahrplan mit Kursen, neue Klassen `TvRouteElement` und `TvTrip`, Paket-Manager mit Download in `TvPackageApi`.

**1.1.0** (Teil 3): Alle Felder neu und freiwillig, Pakete nach 1.0.0 bleiben lesbar. Fahrzeugprofil: `brake_control` und `visual.part_nodes`. Fahrerstand: Funktion `parking-brake`, Anzeigen `stop-brake`, `parking-brake`, `emergency-brake`. Netze: Format TVM2 statt TVM1.
