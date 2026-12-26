# Quellen und Lizenzen

| Was | Wo | Nennung |
| --- | --- | --- |
| Gleise, Straßen, Haltestellen, Signale | `data/*/osm`, `packages-src`, `game/packages` | © OpenStreetMap-Mitwirkende, [ODbL 1.0](https://www.openstreetmap.org/copyright). Die abgeleitete Datenbank liegt je Stadt in `packages-src/*/publish/odbl` |
| Gebäude, Gelände, Luftbild | `data/*/gebaeude`, `data/*/gelaende`, `data/*/luftbild`, `packages-src`, `game/packages` | © GeoBasis-DE/LGB 2026, [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0), https://data.geobasis-bb.de (Daten geändert) |
| Fahrpläne Brandenburg und Potsdam, Abfahrtstafeln Brandenburg, Potsdam, Cottbus, Frankfurt (Oder) | `data/*/fahrplan`, `game/app/boards`, `packages-src`, `game/packages` | Fahrplandaten: VBB Verkehrsverbund Berlin-Brandenburg GmbH 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet |
| Abfahrtstafel Erfurt | `game/app/boards/erfurt-current.json` | Fahrplandaten: VMT GmbH 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet |
| Fotos für Oberflächen | `game/systems/rendering/materials/textures` | [ambientCG](https://ambientcg.com), CC0 |
| godot-cpp, in den Bibliotheken unter `game/bin` | nicht im Repository, `native/fetch_deps.sh` holt es | © Godot Engine contributors, [MIT](https://github.com/godotengine/godot-cpp/blob/master/LICENSE.md) |
| SQLite, in den Bibliotheken unter `game/bin` | wie oben | gemeinfrei |

Technische Daten der Fahrzeuge sind Fakten aus öffentlichen Quellen. Welche Quelle welchen Wert belegt und was angenommen ist, steht je Fahrzeug in `vehicles-src`.
