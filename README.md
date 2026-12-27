# Tramverse

Originalgetreuer Straßenbahn-Simulator in Godot 4.8, zuerst für Android, später für Windows. Eine Stadt in einer Epoche ist ein herunterladbares Paket. Der Simulatorkern ändert sich dafür nicht.

Dieser Stand fährt nach Fahrplan oder frei in fünf Städten, mit KI-Bahnen, Fahrgästen, Wetter, Tageszeiten, Schichtdienst und Paket-Manager: Potsdam mit dem ganzen Straßenbahnnetz (Linien 91 bis 99), Brandenburg an der Havel mit den ganzen Linien 1 und 6, dazu Innenstadt-Ausschnitte von Frankfurt (Oder), Cottbus und Erfurt. Fahrzeugmodelle, Fassaden, Kennlinien und Geschwindigkeiten sind Platzhalter oder Annahmen. Auf einem echten Gerät lief dieser Stand noch nicht.

`game/project.godot` in Godot 4.8 öffnen und F5 drücken. Bibliotheken und das fertige Paket für Frankfurt (Oder) liegen bei, signiert mit einem Testschlüssel. Brandenburg, Cottbus und Erfurt liegen als Quellpaket in `packages-src` und werden mit `tools/tv.py build … --bundle` gebaut. Potsdam wird vorher mit `tools/tv_import.py` aus `data/potsdam` erzeugt (gut zwei Minuten). Zusammen wären sie fast 900 MB groß. EXE und APK enthalten keine Stadt, die App lädt sie beim ersten Start. Wer eigene Pakete baut, erzeugt ein eigenes Schlüsselpaar, siehe unten.

- `docs/prototyp.md`: Starten, Spielmodi, Bedienen, Grafik, Pakete, was belegt ist, Prüfergebnisse, Grenzen
- `docs/geoimport.md`: Geodaten einlesen
- `docs/fahrzeugmodelle.md`: Fahrzeugmodelle aus Blender einbauen
- `docs/architektur.md`: Entscheidungen, Formate, Phasenplan
- `AGENTS.md`: Rollen A bis H und Arbeitsregeln
- `contracts/`: Schemas, SQL, Kataloge, Budgets
- `packages-src/<stadt>-current/`: Stadtpakete aus dem Import, nicht von Hand ändern
- `packages-src/testfeld-synthetic/`: frei erfundenes Testgelände, erzeugt von `generate.py`
- `QUELLEN.md`: Herkunft und Lizenzen der Daten, Bilder und Bibliotheken
- `vehicles-src/`: Fahrzeuge mit Fahrerstand und Nachweisen, unabhängig von der Stadt
- `data/<stadt>/`: zugeschnittene Rohdaten, Herkunft in `docs/geoimport.md`
- `tools/installer/`: baut aus dem Windows-Export ein Setup (`.exe`) und ein `.msi`

## Werkzeuge

Gebraucht werden Python ab 3.11 und Godot 4.8.

```sh
pip install -r tools/requirements.txt
python tools/fetch_gut.py
python tools/tv.py validate packages-src/testfeld-synthetic
python -m pytest tests
```

Mit gesetztem `GODOT` baut der Testlauf zusätzlich Pakete, fährt beide Ringe in der Engine, lässt die GUT-Tests laufen, spielt den Paket-Manager gegen einen Testserver durch und bedient die ganze App ohne Fenster:

```sh
GODOT=/pfad/zu/godot python -m pytest tests
```

Paket von Hand bauen. Der private Schlüssel bleibt außerhalb des Repositorys:

```sh
python tools/tv.py keygen ~/.tramverse-keys
python tools/tv.py build packages-src/testfeld-synthetic --key ~/.tramverse-keys/private.pem --godot /pfad/zu/godot
```

## C++-Kern

`tram_core` liest `network.sqlite` und rechnet die Gleisgeometrie. Fertige Bibliotheken für Linux, Windows und Android arm64 liegen in `game/bin`. Neu bauen muss nur, wer den Kern ändert. Gebraucht werden SCons und ein C++-Compiler, für Android dazu das NDK 29.0.14206865, für Windows MinGW-w64.

```sh
native/fetch_deps.sh
cd native/tram_core
scons platform=linux arch=x86_64 target=template_release
scons platform=android arch=arm64 target=template_release ANDROID_HOME=$ANDROID_HOME ndk_version=29.0.14206865
scons platform=windows arch=x86_64 target=template_release use_mingw=yes
```

Alle drei Befehle sind unter Linux erprobt. Gestartet wurden die Linux-Bibliothek, unter Wine die für Windows und für Android nur ein x86-Bau in einem virtuellen Gerät, die arm64-Bibliothek noch nicht.

## Messen

`game/tests/benchmark.tscn` vergleicht GDScript und C++ und misst die Prüfsummen. Für das Referenzgerät als Startszene exportieren, Exportfilter `*.json, *.sqlite`. Die Werte stehen im Bild und im Log.

## Lizenz und Quellen

Für den Quelltext, die Fahrzeugmodelle und die Töne ist noch keine Lizenz festgelegt, sie bleiben bis dahin urheberrechtlich geschützt. Die Daten haben eigene Lizenzen, die Nennungen stehen in `QUELLEN.md`.

Tramverse ist ein privates Projekt. Es steht in keiner Verbindung zu den Verkehrsbetrieben, zum VBB oder zu den Fahrzeugherstellern.
