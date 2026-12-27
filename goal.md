# Tramverse – Ziel für Version 1.0

## Priorität und Abgrenzung

Zuerst den Release-Kandidaten korrekt abschließen: alle vorgesehenen Städte, regulärer Liniendienst, Arbeitswagen und vorhandene Spielfunktionen müssen nachweislich funktionieren. Keine voreilige Veröffentlichung. Danach die nachstehenden Ziele auf `feature/updater` umsetzen und erst nach Abnahme mit Main zusammenführen. Keine bestehende Funktion entfernen oder durch einen Platzhalter ersetzen. `AGENTS.md`, `contracts/` und vorhandene Architektur beachten.

## 1. Kleine Basis-App, einzeln installierbare Städte

- Godot 4.8 und den bestehenden C++/SQLite-Simulatorkern beibehalten, kein Engine-Wechsel. Android (ARM64) und Windows (x64) gleichwertig unterstützen.
- Basis-App enthält Engine, Fahrphysik, Benutzeroberfläche, Paketverwaltung und notwendige gemeinsame Ressourcen, **nicht alle kompletten Stadtpakete**. Beim ersten Start verständliche Stadtwahl mit Größe, Version und verfügbarem Speicher. Eventuelles kleines Testgebiet klar getrennt.
- Kleiner Downloader bzw. bestehender Stadtpaket-Manager: Stadt auswählen, herunterladen, installieren, aktivieren, aktualisieren, einzeln deinstallieren und erneut installieren. Verwendbare Pakete offline fahrbar halten. Nutzer entscheidet, was auf seinem Gerät liegt; kein Zwangsdownload aller Städte.
- Vorhandenen Paket-Manager erweitern, nicht parallel einen konkurrierenden Import- oder Downloadpfad bauen. Falls ein separater PC-Installer sinnvoll ist, nur die Basis-App installieren und denselben Paketkatalog verwenden. Auf Android Installation der App und der datenseitigen Stadtpakete trennen.
- Städte nur nach Bedarf laden; aktive Stadt, Paketstatus, Downloadfortschritt, Pause/Fortsetzen und freie Speicherkapazität sichtbar machen. Kein Löschen fremder Dateien oder Spielstände. Stadtwechsel klar und bequem; bei technisch notwendigem Neustart explizit anbieten.
- Paket = genau eine Stadt und Epoche. Orte, Gleise, Fahrplan, ATWs, Signale, Fahrzeuge und Herkunft vollständig zusammenhalten. Brandenburg Linien 1 und 6 auf ganzer Länge; Potsdam, Frankfurt (Oder), Cottbus, Erfurt vorerst vorhandene Innenstadt-Ausschnitte. Magdeburg als nächste Erweiterung, Dresden später optional.
- Alle Daten vor Import nach Quellen/Lizenzen prüfen. Unbestätigte OSM-Signalstandorte und angenommene Geschwindigkeiten als solche kennzeichnen; keine erfundenen Originale.

## 2. Saubere Datenpipeline

JSON bleibt ein nachvollziehbares **Quell- und Austauschformat** für Geodaten, Fahrzeugprofile und Manifeste. Im Spiel keine unnötigen großen JSON-Dateien pro Frame parsen oder halten. Gleisgraph, Zeitpläne und andere relationale Laufzeitdaten bereits beim Paketbau in validierte SQLite-Datenbanken kompilieren; Geometrie, Texturen und Modelle als optimierte Godot-PCK-Ressourcen (plattformgerecht). Kachelweise laden, LODs, Texture Compression, MultiMesh/Batches und Speicherbudgets gezielt messen. Bestehende Verträge und Signaturprüfung erhalten; kein pauschales Umschreiben des Datenformats ohne reproduzierbaren Befund.

## 3. App-Updater, getrennt von Stadtpaketen

- Android und Windows: Updateprüfung gegen einen Release-Katalog mit Version, Kanal (Beta/RC/stabil), Plattform, Architektur, Größe, Hash und kryptographisch verifizierbarer Signatur. Keine unbeaufsichtigte Installation, keine beliebigen ausführbaren Downloads. Nur vertrauenswürdige HTTPS-Quellen; Signaturen und SHA-256 vor Installation verifizieren.
- App-Updates unabhängig von Stadtpaket-Updates. Ladefehler, unterbrochene Downloads und unzureichenden Speicher behandeln. Atomar vorbereiten, vorherige funktionsfähige Version/Paketdaten bis zur erfolgten Prüfung erhalten; Nutzer vor inkompatiblen Änderungen warnen. Auf Android Installation über die reguläre Systembestätigung, unveränderte Paket-ID und dauerhaft gleiche APK-Signatur verwenden. Auf Windows einen geprüften MSI/EXE-Installer nutzen.
- Private Schlüssel niemals ins Repository, in Release-Dateien oder Logs schreiben. Öffentliche Prüf-Schlüssel und signierte Manifeste sind normal. Keine Schlüsselrotation ohne ausdrückliche Entscheidung und dokumentierten Migrationsweg.
- Ab Version 1.0 sichtbarer App-Name **Tramverse**, nicht „Tramverse Prototyp“. Android-Paket-ID für Updates beibehalten; bestehende Nutzerdaten und Spielfortschritt nicht unbeabsichtigt löschen.

## Nächste Schritte nach 0.1.0-rc5.1: Klang nach Aufnahmen

- **Tatra Potsdam (KT4DM):** Aufnahmen fehlen noch: Anfahren, Bremsen, Türen mit Warnton, Klingel. Danach Töne und Türen des Wagens daran anpassen.
- **Klang im Fahrgastraum für alle Straßenbahnen:** je Bauart eigene Töne innen (Fahren, Bremsen, Türen, Ansagegong) statt der heutigen gemeinsamen Platzhalter. Aufnahmen aus dem Wagen fehlen noch für alle Bauarten außer kurzen Stücken aus dem 48T.
- **Schon ausgewertet:** 48T (Türleiste, Warnton, Gong), Tramlink 442 (Türleiste, Taster), Variobahn 435 (Umrichterton). Der verlängerte Combino 412 war für eine Auswertung zu weit weg, seine Bauform ist seit rc5.2 im Spiel.
- Regeln: Aufnahmen kommen nicht ins Repository. Gemessenes wird als Quelle im Nachweis eingetragen, alles andere bleibt als Annahme gekennzeichnet.

## 4. Abnahme

- Basis-App ohne vollständige Stadtpakete startet auf Android und Windows; jede Stadt lässt sich separat installieren, verifizieren, aktivieren, offline fahren, entfernen und erneut installieren.
- Jede Stadt im normalen Fahrplan/Liniendienst mit allen tatsächlich vorhandenen Linien und den zugeordneten Arbeitswagen auswählbar und fahrbar; keine bloßen Einträge in Menüs. Fehlende Originaldaten ausdrücklich dokumentieren.
- Tests: beschädigte Signatur/Datei, falsche Plattform/Version, Abbruch, Resume, zu wenig Speicher, Neustart, Offline-Betrieb, erneute Installation, Erhalt von Einstellungen und Spielständen; keine falsche Erfolgsmeldung.
- Echte Android-Gerätemessung von Startzeit, RAM, Speicherplatz und FPS; Windows-Installer und APK auf realen Geräten prüfen. Testnachweise und offene Einschränkungen dokumentieren. Keine Release- oder Fortschrittsbehauptungen ohne Beleg.

### Messwert als Ausgangspunkt (RC3-Testbuild 0.1.0-rc3, Commit 6cc0e86)

Vollständig gebündelte ARM64-Test-APK: **317,5 MB**. Komprimierte Anteile: Brandenburg 109,0 MB, Erfurt 59,0 MB, Cottbus 42,6 MB, Frankfurt (Oder) 31,7 MB, Potsdam 29,9 MB, Engine/native Bibliotheken 25,3 MB, übrige App 19,8 MB. Daraus folgt ein realistisches Ziel, die Basis-App ohne Stadtpakete im Bereich der App-/Engine-Größe zu halten; exakte Zielgröße messen statt behaupten. Diese Messung ist ein lokaler Testbuild, keine Aussage über finalen Download, installierte Größe oder Geräte-RAM.
