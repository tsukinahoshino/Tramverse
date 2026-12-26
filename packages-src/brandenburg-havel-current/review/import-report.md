# Importbericht Brandenburg an der Havel – Linien 1 und 6 (Prototyp)

Rohimport. Nichts davon ist abgenommen (workflow raw); ein Paket im Kanal stable lässt sich daraus nicht bauen.

## Zahlen

- Gleise bis zum Kartenrand verlängert: 4
- Rechtsfahrregel an Wegen mit bekannter Richtung bestätigt: 9 von 9
- Glättung: größte Verschiebung eines OSM-Punkts m: 0.37
- Glättung: mittlere Verschiebung m: 0.04
- Segmente ohne Richtungsangabe: 3
- Bahnsteige mit Kante aus OSM: 16
- Segmente: 47
- Gleislänge m: 6932.5
- Weichen: 18
- Kreuzungen: 73
- Haltestellen: 10
- Bahnsteige: 22
- größte Abweichung von der OSM-Linie m: 0.51
- kleinster rekonstruierter Radius m: 15.2
- Kacheln mit Luftbild: 20
- Kacheln: 35
- Gebäude: 2394
- Gebäude mit LoD2: 0
- Straßen aus OSM: 24
- Straßenknoten: 6
- Straßennetz km: 6.0
- Straßen- und Wegstücke an Querungen (angenommen): 19
- Signale aus OSM (Standort unbestätigt): 0
- Übergänge mit Ampelsteuerung: 4
- Fahrweg Ring im Uhrzeigersinn m: 2352
- Fahrweg Ring gegen den Uhrzeigersinn m: 2373
- Linie 1 nach Hauptbahnhof m: 2031
- Linie 1 nach Anton-Saefkow-Allee m: 1008
- Linie 6 nach Hohenstücken Nord m: 1298
- Linie 6 nach Hauptbahnhof m: 1575

## Warnungen

- Kein Geländemodell: alle Gleishöhen sind 0 und damit unbrauchbar
- 1 Gebäude ragen näher als 1.6 m an eine Gleisachse und fehlen im Paket – Durchfahrten und Brücken prüfen

## Hinweise

- Weg 1164838308: teilt sich die Kante 4829017450–12610053118 mit einer Gleisverbindung, das Streckengleis geht vor
- sg-o1617284560-o1617284581: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- sg-o4828485602-o4828485601: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- sg-o4828485603-o469477837: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- sg-o4828485604-o4828485605: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- sg-o4828485614-o4828485612: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- sg-o4829017455-o4829017454: Brücke – Höhe zwischen den Enden oder den Widerlagern gerade verbunden, nicht aus dem Geländemodell
- pf-hauptbahnhof-2: Kante laut OSM 0.6 m neben der Gleisachse, gezeichnet wird sie bei 1,25 m
- pf-steinstrasse-kino-2: Kante laut OSM 3.1 m neben der Gleisachse, gezeichnet wird sie bei 1,25 m
- pf-neustaedtischer-markt-3: Kante laut OSM 3.7 m neben der Gleisachse, gezeichnet wird sie bei 1,25 m
- Fassadenart (Putz, Klinker, Plattenbau) ist eine Annahme nach Grundriss und Nutzung, nicht erfasst
- Ampel ct-o12556134700: cx-o12556134700, cx-o12556136401, Bahnsignale nicht belegt, die Simulation sichert unsichtbar
- Ampel ct-o8712276027: cx-o8712276027, cx-o8712276028, Bahnsignale nicht belegt, die Simulation sichert unsichtbar
- Ampel an Knoten 3659420952: OSM trägt dort keinen Übergang ein, sondern crossing. Nicht gesteuert

## Quellen und Lizenzen

- src-333500-5808500: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 9537489f062d55e0…
- src-333500-5808750: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 11b9a516e912bc37…
- src-333750-5808500: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 be6613d1824dd0c0…
- src-333750-5808750: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 faa4198a342d8fcb…
- src-333750-5809000: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 aad17441745de843…
- src-333750-5809250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 2de86aec9936d5fb…
- src-334000-5808250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 4eeaf686c7cd2429…
- src-334000-5808500: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 06b8f15a865d0147…
- src-334000-5808750: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 71994505f8a37d4b…
- src-334000-5809000: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 74a87b4529ab0bc7…
- src-334000-5809250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 3fe9455b1d0f3977…
- src-334250-5808250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 25333a34a9f16463…
- src-334250-5808500: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 be34315430f85063…
- src-334250-5808750: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 95cf3cf38312ff22…
- src-334250-5809000: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 991ac99385cdcd93…
- src-334250-5809250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 dcaca439a5ee6f66…
- src-334500-5808250: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 c925d1dea545502a…
- src-334500-5808500: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 04f8140e902f54fb…
- src-334500-5808750: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 a5f0843812db4be4…
- src-334500-5809000: Digitale Orthophotos DOP20 Brandenburg (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 31edfc6a72268469…
- src-gebaeude-city: Gebäudekarte aus ALKIS (WMS-Bild), nachgezeichnet (Landesvermessung und Geobasisinformation Brandenburg (LGB)), abgerufen 2026-12-25, Lizenz lic-dl-de-by-lgb, SHA-256 122bcf0073d6cb72…
- src-gleise-osm: OpenStreetMap-Auszug (OpenStreetMap-Mitwirkende), abgerufen 2026-12-25, Lizenz lic-odbl-osm, SHA-256 f396801a7ad1efaf…
- src-linie1-bauhof-hbf: Fahrplandaten VBB (GTFS), Auszug (VBB Verkehrsverbund Berlin-Brandenburg GmbH), abgerufen 2026-12-26, Lizenz lic-cc-by-vbb, SHA-256 74a795f5877a026e…
- src-linie1-hbf-bauhof: Fahrplandaten VBB (GTFS), Auszug (VBB Verkehrsverbund Berlin-Brandenburg GmbH), abgerufen 2026-12-26, Lizenz lic-cc-by-vbb, SHA-256 63674754ed2133c8…
- src-linie6-haupt-hbf: Fahrplandaten VBB (GTFS), Auszug (VBB Verkehrsverbund Berlin-Brandenburg GmbH), abgerufen 2026-12-26, Lizenz lic-cc-by-vbb, SHA-256 b085735c71964aea…
- src-linie6-hbf-haupt: Fahrplandaten VBB (GTFS), Auszug (VBB Verkehrsverbund Berlin-Brandenburg GmbH), abgerufen 2026-12-26, Lizenz lic-cc-by-vbb, SHA-256 f58bd5024bd6c189…
- src-strassen-osm: OpenStreetMap-Auszug (OpenStreetMap-Mitwirkende), abgerufen 2026-12-26, Lizenz lic-odbl-osm, SHA-256 cd1f0158dfbe6b00…

## Namensnennung für die App

- Fahrplandaten: VBB Verkehrsverbund Berlin-Brandenburg GmbH 2026, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), gefiltert und umgerechnet
- © GeoBasis-DE/LGB 2026, dl-de/by-2-0 (https://www.govdata.de/dl-de/by-2-0), https://data.geobasis-bb.de (Daten geändert)
- © OpenStreetMap-Mitwirkende, ODbL 1.0 (https://www.openstreetmap.org/copyright)
