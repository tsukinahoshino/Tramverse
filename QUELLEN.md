# Quellen und Lizenzen

| Was | Wo | Nennung |
| --- | --- | --- |
| Gleise, Straßen, Haltestellen, Signale | `data/*/osm`, `packages-src`, `game/packages` | © OpenStreetMap-Mitwirkende, [ODbL 1.0](https://www.openstreetmap.org/copyright). Die abgeleitete Datenbank liegt je Stadt in `packages-src/*/publish/odbl` |
| Gebäude, Gelände, Luftbild in Brandenburg an der Havel, Potsdam, Frankfurt (Oder), Cottbus | `data/*/gebaeude`, `data/*/gelaende`, `data/*/luftbild`, `packages-src`, `game/packages` | © GeoBasis-DE/LGB 2026, [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0), https://data.geobasis-bb.de (Daten geändert) |
| Gebäude, Gelände, Luftbild in Erfurt | `data/erfurt`, `packages-src/erfurt-current`, `game/packages/erfurt-current` | © GDI-Th 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), https://www.geoportal-th.de (Daten geändert) |
| Fahrpläne und Abfahrtstafeln Brandenburg, Potsdam, Cottbus, Frankfurt (Oder) | `data/*/fahrplan`, `game/app/boards`, `packages-src`, `game/packages` | Fahrplandaten: VBB Verkehrsverbund Berlin-Brandenburg GmbH 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet |
| Fahrplan und Abfahrtstafel Erfurt | `data/erfurt/fahrplan`, `game/app/boards/erfurt-current.json`, `packages-src/erfurt-current`, `game/packages/erfurt-current` | Fahrplandaten: VMT GmbH 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet |
| Straßenbahnglocke (allgemein, nicht fahrzeugtypspezifisch) | `game/systems/rendering/sounds/glocke.wav` | Profispiesser, [FXSaSc Berlin Tram Train Ring Bell Alexanderplatz.wav](https://freesound.org/people/Profispiesser/sounds/543825/), 10.11.2020, [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/); echte Aufnahme am Berliner Alexanderplatz (Zoom H6 XY, rechter Kanal). Ausschnitt 0,485–1,650 s der öffentlichen HQ-MP3-Vorschau, Mono PCM 16 Bit / 32 kHz, Schnitt, kurze Randfades und Pegelanpassung. Fahrzeugtyp unbekannt. |
| Fotos für Oberflächen | `game/systems/rendering/materials/textures` | [ambientCG](https://ambientcg.com), CC0 |
| godot-cpp, in den Bibliotheken unter `game/bin` | nicht im Repository, `native/fetch_deps.sh` holt es | © Godot Engine contributors, [MIT](https://github.com/godotengine/godot-cpp/blob/master/LICENSE.md) |
| SQLite, in den Bibliotheken unter `game/bin` | wie oben | gemeinfrei |

Technische Daten der Fahrzeuge sind Fakten aus öffentlichen Quellen. Welche Quelle welchen Wert belegt und was angenommen ist, steht je Fahrzeug in `vehicles-src`.
