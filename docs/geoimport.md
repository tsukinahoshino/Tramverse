# Geodaten-Import

Das Werkzeug liest vorhandene Dateien und schreibt eine Paketquelle nach Vertrag 1.1.0. Es lädt nichts herunter.

## Stand der Prüfung

Mit echten Daten gelaufen: OSM-Gleise, Luftbild DOP20 und Grundrisse aus der ALKIS-Karte für den Ring in Brandenburg an der Havel (`data/brandenburg-havel/`), dargestellt mit einem Software-Renderer.
Nur mit erfundenen Daten getestet (`tests/geofixtures.py`): Geländemodelle und CityGML-Gebäude.

## Der mitgelieferte Datensatz

    python tools/tv_import.py run configs/import/brandenburg-havel-current.json --data data/brandenburg-havel --out packages-src/brandenburg-havel-current

| Eingabe | Herkunft | Lizenz |
|---|---|---|
| `osm/gleise.osm.json` | OpenStreetMap über Overpass, Datenstand 25.12.2026; abgeschrieben und an allen 56 Weglängen geprüft (`osm/abschrift/`) | ODbL 1.0 |
| `luftbild/*.jpg` | DOP20 der LGB, 20 Kacheln je 250 m | dl-de/by-2-0 |
| `gebaeude/gebaeude.city.json` | aus der ALKIS-Gebäudekarte der LGB nachgezeichnet (`nachzeichnen.py`), Höhen pauschal | dl-de/by-2-0 |

Höhen fehlen: Die Geländemodelle ließen sich in der Bauumgebung nicht laden. Sobald Kacheln vorliegen, Eingaben `dgm` und `buildings` wie unten ergänzen, dann rechnet das Werkzeug Neigungen und ersetzt die Platzhaltergebäude.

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
| `infer_directions` | Fahrtrichtung aus der Lage zum Gegengleis, wo OSM keine nennt (Vorgabe: ja) |
| `routes` | benannte Prüffahrwege über Haltestellen, `via` in Fahrtreihenfolge |
| `vehicles` | Ordner unter `vehicles-src/`, die ins Paket kommen |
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

## Koordinaten

Vertrag: `[Ost, Nord, Höhe]` in Metern ab Paketursprung (EPSG:25833, Höhen DHHN2016). Godot: x = Ost, y = Höhe, z = −Nord.
WGS84 (OSM) und ETRS89 werden gleichgesetzt; der Fehler liegt unter einem Meter.
Erfurt: `crs.horizontal` = `EPSG:25832`, Profile `th-lod2` und `th-dgm`.

## Vorläufige Rekonstruktion

Alle Nachweise stehen auf `workflow: raw`; der Kanal `stable` lehnt sie ab.

- Kurven: Folge tangentialer Bögen, auf Wunsch vorher geglättet. Radien sind errechnet, keine Trassierungsdaten.
- Fahrtrichtung: abgeleitet. An den 9 Wegen mit bekannter Richtung stimmt die Regel überall.
- Neigung: aus dem Geländemodell. Brücken und Tunnel werden gerade verbunden.
- Weichen: Antrieb und Verschluss unbekannt, 15 km/h angenommen.
- Tempo: immer `basis: assumed` (OSM `maxspeed`, sonst 30), in Bögen nach 0,65 m/s² Seitenbeschleunigung begrenzt.
- Bahnsteige: Kante und Länge aus OSM, wo eine Fläche oder Linie eingetragen ist, sonst 30 m rechts angenommen. Höhe leer.
- Gebäude näher als 1,6 m an einer Gleisachse bleiben weg, der Bericht nennt die Zahl.
- Fahrdraht: Höhe leer, ein einziger Speiseabschnitt.
- Signale: keine im Paket.
- Fahrplan: nur Prüffahrwege, keine Linie.

## Nicht enthalten

Straßenflächen, Vegetation, Fahrdrahtmasten, Schienenprofil (Schienen und Rillen sind flache Bänder), Verdeckungsrechnung für die Sichtbarkeit.
Gehört das Gelände unter einem Gleis nicht exakt zur Gleishöhe, kann die Schiene im Raster versinken oder schweben.
