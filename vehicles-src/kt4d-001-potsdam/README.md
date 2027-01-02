# Potsdam Tw 001 (KT4D-Prototyp)

**Nur Potsdam.** Nicht als Gast in anderen Städten verwenden (Vorgabe der Projektleitung).

Fahrbar seit 0.2.2. Der Wagen ist ein Sonderwagen (`operation.assignment: special`): Kein Kurs bekommt ihn zugeteilt, er fährt nur auf Wunsch.

Töne: ausschließlich Originalaufnahmen, kein synthetischer Ersatz. Bis es Aufnahmen gibt, fährt er ohne Motorton.

Erzeugen: `TRAMVERSE_NUR=Potsdam_Tatra_KT4D_001 blender --background --python vehicles-src/blender/build_tramverse_fleet.py`, danach `python tools/vehicle_profiles.py <Exportordner>`.

Nach Fotos angenähert (tram2000.de, nur angesehen, nicht ins Repository oder ins Modell übernommen):
Farbflächen, Sicken, Wappen, Türfenster, Scherenstromabnehmer, Lampen, Zielschild „Kapellenberg“.
Belegt sind Baujahr 1972, 22,0 t, 160 kW, 38 Sitze und die Steuerung nach dem PCC-Prinzip, siehe `provenance.json`.
Von der KT4D-Serie übernommen und für den Prototyp nicht belegt: Länge 18,11 m, Breite 2,20 m,
Höhe 3,10 m, Tür- und Fahrwerkslagen. Innenraum und Pult sind angenähert.
