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
| `Pantograph_Base`, `_LowerArm`, `_UpperArm`, `_Head` | Ursprünge in den Gelenken. Mehrere Stromabnehmer auf einem Kasten bekommen je einen Knoten im Profil, von vorn nach hinten. Die gehobene und die abgesenkte Stellung werden daraus gerechnet |
| `Light_Front`, `Light_Rear`, `Light_Brake`, `Light_Blinker_L`, `Light_Blinker_R` | Leuchten, vom Spiel geschaltet |
| `Cockpit_Interior` | nur Boden, Sitz und Rückwand. Das Pult kommt aus `cab.scn` |
| `Coupler_01` … | Kupplung, fest am Wagenkasten |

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

Für die Arbeitstriebwagen schreibt `tools/vehicle_profiles.py <Exportordner>` Modell, Profil, Fahrerstand und Nachweise in einem Zug.

Das Skript baut 24 Fahrzeuge, mit `TRAMVERSE_NUR=<Namensanfang>` nur einen Teil. Neben jeder GLB-Datei liegt `<Name>_config.txt` mit allen Lagen ab Fahrzeugspitze, daraus lassen sich `bodies`, `bogies`, `doors` und `pantographs` eines neuen Profils füllen.

## Stand

Eingebaut sind zwei Fahrzeuge für Fahrgäste und zehn Arbeitstriebwagen (`atw-*`, siehe `docs/prototyp.md`). Alle bleiben bei Rekonstruktionsstufe 5 und tragen die Aufschrift „PLATZHALTERMODELL · kein Original“, weil Kopfform, Innenraum und Pult Annahmen sind.

| Fahrzeug | Paket | Belegt | Angenommen |
| --- | --- | --- | --- |
| Škoda 48T | `brandenburg-havel-current` | siehe `vehicles-src/skoda-48t/provenance.json` | Formen, Farbflächen, Kennlinien |
| Stadler Tramlink Potsdam | `potsdam-current` | Hauptmaße, Türzahl, Raddurchmesser, Leistung und Höchstgeschwindigkeit laut Datenblatt TLViP0325d; Lage von Modulen, Türen, Fahrwerken und Stromabnehmer aus dessen Seitenansicht gemessen (etwa 2 cm genau) | Kennlinien, Fahrwiderstand, welches Fahrwerk antriebslos ist, Farbtöne, Pult |

Der Zieltext steckt fest im Modell: Der 48T zeigt immer „6 Hauptbahnhof“, die Tramlink „Potsdam“.

| Modell | Fehlt für den Einbau |
| --- | --- |
| MGT6D, KTNF6 (Brandenburg) | Profil mit Massen, Kennlinien und Nachweisen, Fahrerstand. |
| Combino, Variobahn, KT4DM (Potsdam) | Profil und Fahrerstand. Das Stadtpaket gibt es |
| 46T, 47T, Combino, Tramlink (Frankfurt, Cottbus, Erfurt) | dasselbe, dazu ein Stadtpaket |
