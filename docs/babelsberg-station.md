# S-Bahnhof Babelsberg: Quellengebundene Darstellung

## Gesichert

- EPSG:25833, NHN-Höhen. Die beiden lokal archivierten LGB-Luftbildkacheln
  `370000_5806250.jpg` und `370250_5806250.jpg` zeigen vier Eisenbahngleise,
  den zentralen überdachten Bahnsteig und an beiden Enden Zugangsgebäude bzw.
  Straßenunterführungen. Die Dateien sind je 976 × 976 Pixel für 250 × 250 m.
  Der Zusatz in der Importkonfiguration bildet den mittleren Abschnitt ab:
  UTM-Ost etwa 370128–370307, Nord etwa 5806256–5806297.
- LGB-LoD2-Ausschnitt `lod2_370-5806-ausschnitt.zip`: Die sieben
  Objekte `DEBBAL540000qigK/L/F/G/I/J/H` sind bereits in der Stadt
  enthalten. Das lange zentrale Objekt qigG hat Ausdehnung Ost 370140,37–370303,29,
  Nord 5806267,68–5806294,34; Grundhöhe 37,718 m NHN,
  Höhendifferenz der erfassten Geometrie 5,482 m.
  Grundlage sind die CityGML-Objekte, nicht generische Gebäudemaße.
- LGB-DGM `dgm1_370-5806-ausschnitt.zip` belegt die erhöhte
  Eisenbahntrasse. An den aus dem Luftbild abgelesenen Achsen liegen
  die abgefragten Höhen etwa 37,6–38,3 m NHN.
- Keine Eisenbahn-Achsen in den vorhandenen OSM-Extrakten:
  `netz.osm.json` enthält ausschließlich Straßenbahngleise;
  Straßenextrakte erfassen keine Eisenbahngleise.

## Neue Geometrie

Vier Achsen wurden im sichtbaren Luftbildabschnitt manuell in acht
Stützpunkten je Gleis digitalisiert, ungefähr auf die Bildauflösung
(0,256 m pro Pixel). Die tatsächliche Lageunsicherheit ist wegen Schatten,
Ablesung und Bildgeometrie größer als die notierten Dezimalstellen.
Schienenkopfbreite, Spurweite und Höhenaufsatz sind Darstellungsparameter,
keine bestätigte Vermessung. Die Schienen erscheinen nur in Nah-LOD,
damit sie nicht über dem gröberen Gelände schweben. Die vorhandene
LoD2-Geometrie der Station bleibt unverändert. Kein Eingriff in Fahrwege,
Verkehr, Trams, Fahrplan oder Signale.

## Grenzen

Die sieben vorhandenen LoD2-Gebäude sind erfasste Volumenkörper:
offene Bahnsteigüberdachung, Stützen, Fassaden, Treppen, Brückenunterseiten,
Ausstattung sowie genaue Bahnsteigkanten und Höhen sind damit nicht
nachgewiesen. Der neue Gleisabschnitt endet vor beiden Unterführungen,
deren Geometrie eine eigene Erhebung benötigt. Keine erfundenen
Stützen, Treppen, Eingänge oder Bahnsteighöhen ergänzen.

## Datenidentität

SHA-256 der verwendeten Dateien:
- DOP 370000_5806250.jpg: 6a740447892e9b514f50b76c574c65edb8cc4ea59306c630786371a1f41d902e
- DOP 370250_5806250.jpg: dc15166f792c19a6aa52122c912ccc9fd72eabe20a2e552969f174066ce1812e
- DGM dgm1_370-5806-ausschnitt.zip: 79a25187c68ff64250bac9ecf82068f9a34681a5b80bb4d22336d086d6f4bd96
