# Regeln für Agenten

Tramverse ist ein Straßenbahn-Simulator in Godot 4.8. Architektur und Begründungen stehen in `docs/architektur.md`. Bei Widerspruch gelten die Dateien in `contracts/` und `game/contracts/`.

## Leitplanken

- Keine erfundenen Angaben über Originale. Unbekannt heißt `null` mit `evidence: unknown`, Annahmen heißen `assumed`.
- Ein Signal ist nur `original`, wenn sein Standort belegt ist. Nennt nur OpenStreetMap den Standort, heißt er `unconfirmed`: In Entwicklungspaketen ist das Signal sichtbar und als „laut OSM, unbestätigt“ beschriftet, in stabilen Paketen verboten. Ohne jede Angabe gibt es kein sichtbares Signal, die Simulation sichert unsichtbar. Erfundene Signale gibt es in echten Städten nie.
- Ein Paket ist genau eine Stadt in genau einer Epoche. Jedes Objekt muss am Stichtag bestanden haben. Einzige Ausnahme: Arbeitswagen aus einer anderen Stadt derselben Epoche dürfen in Entwicklungspaketen als gekennzeichnete Gäste stehen (Regel V7), solange ihre Stadt kein Paket hat.
- Pakete enthalten nur Daten, nie Skripte oder Bibliotheken.
- Berichte trennen ausgeführte Prüfungen, simulierte Prüfungen und Offenes. Nie einen Test melden, der nicht lief.

## Rollen

Jede Rolle schreibt nur in ihre Ordner. Abnahme macht immer die Partnerrolle, in einer frischen Sitzung.

| Rolle | System | Schreibt in | Abnahme |
| --- | --- | --- | --- |
| A | Rendering | `game/systems/rendering`, `tools/godot` | G |
| B | Fahrzeuge | `game/systems/vehicles`, `vehicles-src`, `packages-src/testfeld-synthetic/{vehicles,cabs}` | F |
| C | Gleise | `game/systems/track`, `native/tram_core`, `packages-src/*/track.json` | D |
| D | Signale | `game/systems/signals`, `packages-src/*/signals.json`, `contracts/catalogs/signals.*` | C |
| E | Fahrpläne | `game/systems/timetable`, `packages-src/*/timetable.json` | H |
| F | Simulation | `game/systems/simulation`, `game/app`, `game/contracts`, `contracts`, `tests`, `game/tests` | B |
| G | Kartenverwaltung | `game/systems/map`, `tools/tramverse/geoimport`, `configs/import`, `data` | A |
| H | Paket-Manager | `game/systems/packages`, `game/core`, `tools/tramverse`, `packages-src/*/package.json` | E |

Herkunftsangaben stehen je Rolle in einer eigenen Datei unter `packages-src/*/provenance/`. Die Rollen dürfen parallel oder nacheinander laufen, auch in einem einzigen Agenten.

## Arbeiten

1. Alle Systeme haben seit Teil 3 eine Umsetzung, welche gilt, steht in `game/app/composition.gd`. Die `*_stub.gd` bleiben für Tests einzelner Systeme und müssen bei Vertragsänderungen mitziehen.
2. Andere Systeme erreichst du nur über `game/contracts`. Direkte Verweise bricht ein Test ab. Feste Daten liest du selbst mit `TvCityPackage.rows()`, die Tabellen stehen in `contracts/sql/network.sql`.
3. Nach C++ wandert nur, was nach einer Messung auf dem Referenzgerät sein Zeitbudget reißt.
4. Vor jeder Übergabe läuft `GODOT=<godot> python -m pytest tests`. Wer nur Fahrzeug oder Gleis ändert, prüft vorab mit `game/tests/drive_tests.gd`, wer Oberfläche oder Ablauf ändert, mit `game/tests/app_tests.gd`.
5. `packages-src/*-current` und `game/packages` sind Ergebnisse. Änderungen gehören in `configs/import`, `data` oder `vehicles-src`, danach neu importieren und mit `--bundle` bauen. Im Repository liegt nur das fertige Paket für Frankfurt (Oder), die anderen stehen in `.gitignore`. Von Potsdam (ganzes Netz) fehlt auch das Quellpaket: erst `python tools/tv_import.py run configs/import/potsdam-current.json --data data/potsdam --out packages-src/potsdam-current`, sonst scheitern Tests, die es lesen.

6. Änderungen gehen direkt auf `main`. Vor jedem Push `git fetch`, nie mit Gewalt überschreiben.
7. Keine neuen Signierschlüssel erstellen und private Schlüssel nie ins Repository, in Logs oder Release-Dateien schreiben. Releases baut `.github/workflows/release.yml`, siehe `docs/prototyp.md`.

## Verträge ändern

1. Bedarf und Grund beschreiben. Die Änderung berührt nur `contracts/`, `game/contracts/`, Testfeld und Tests.
2. F prüft die Folgen für alle Rollen. Bricht sie Bestehendes, entscheidet die Projektleitung.
3. `contracts/VERSION` erhöhen: letzte Stelle Klarstellung, mittlere neues optionales Feld, erste alles, was alte Pakete unbrauchbar macht. `PRAGMA user_version` in `network.sql` zieht mit.
4. Jede neue Meldestelle in `tools/tramverse/rules.py` bekommt ein Gegenbeispiel in `tests/test_contracts.py`.

## Stolperfallen

- Signalnamen wie `F 0` gehören nie in den Code, sie hängen am Regelwerk der Epoche. Maßgeblich ist `effect` in der Tabelle `signal_type`.
- Ein Paket öffnet sich nur mit gebautem `tram_core`, sonst meldet `TvCityPackage.open()` den Fehler `ERR_UNAVAILABLE`.
- Höhen gelten relativ zum Paketursprung, nicht über Normalhöhennull.
- Azimut zählt von Nord im Uhrzeigersinn, Krümmung ist links positiv, Godots z zeigt nach Süden.
- Felder tragen ihre Einheit im Namen. Fahrzustände stehen in SI, Streckendaten behalten die Einheit der Quelldatei (km/h, Promille).
- `load_resource_pack(pack, false)` verhindert nicht, dass ein Pack Dateien der App entfernt. Vorher immer `TvPackageVerifier.verify()`.
- Godot 4.8 stürzt beim Import ab, wenn es eine Erweiterung neu entdeckt. `scons` trägt `tram_core` deshalb vorab in `game/.godot/extension_list.cfg` ein. Nach dem Löschen von `game/.godot` also zuerst `scons` starten.
- `replace_files`, Entfernen und Patchen verhalten sich im Projektordner anders als im exportierten Build. Solche Tests im Export wiederholen.

- `ResourceLoader.load_threaded_request()` blockiert Godot 4.8 auf Geräten mit zwei Kernen: Die Aufträge füllen den Arbeitervorrat und warten auf den Hauptfaden, der beim Übersetzen von Shadern auf denselben Vorrat wartet. Die Kartenverwaltung lädt deshalb in einem eigenen Faden.
- Ein Faden, dessen Funktion zu einem `RefCounted` gehört, hält dieses Objekt am Leben. Ladefäden gehören in ein eigenes Objekt.
- Kurzes Antippen kann vollständig zwischen zwei Ticks fallen. Taster halten ihren Wert deshalb mindestens 0,15 s.
- Matte Materialien brauchen `metallic_specular = 0`, sonst spiegelt flach gesehener Boden den Himmel.
- `%e` gibt es in GDScript nicht, `String.num_scientific()` nehmen.

## Geodaten-Import

`tools/tramverse/geoimport/` und `tools/tv_import.py` gehören Agent G (Stadt und Karten). Anleitung und Prüfstand: `docs/geoimport.md`. Netze unter `<Paketquelle>/geometry/` übernimmt `tools/godot/build_assets.gd`. Fahrzeugmodelle: `docs/fahrzeugmodelle.md`.
