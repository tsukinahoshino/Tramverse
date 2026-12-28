@abstract
class_name TvPackageApi
extends RefCounted
## Stadtpakete laden, prüfen, einbinden und entfernen. Lieferant: Agent H.
##
## Heruntergeladene Pakete liegen unter user://packages/ und laufen ohne Netz und ohne Konto. Angenommen wird nur,
## was mit dem Schlüssel der App signiert ist; jede Datei trägt ihre SHA-256-Prüfsumme im Manifest.

## Verzeichnis eines Anbieters ist geladen. Je Eintrag package_id, version, title, city, epoch, bytes (voll), base_bytes (kompakt),
## url, content (Kennzahl des Inhalts), installed (Version oder leer), current (vorhandener Inhalt ist derselbe),
## partial_bytes (schon geladen) und problem (leer, wenn das Paket zur App passt).
@warning_ignore("unused_signal")
signal catalog_received(entries: Array[Dictionary], error: String)
@warning_ignore("unused_signal")
signal progress(package_id: StringName, done_bytes: int, total_bytes: int)
## error ist leer, wenn alles geklappt hat.
@warning_ignore("unused_signal")
signal finished(package_id: StringName, error: String)

## Je Paket: package_id, version, title, city, epoch, bytes (belegt), extra_bytes (weglassbarer Teil), full (Teil vorhanden), content,
## fictional, attribution und source (mitgeliefert oder geladen).
@abstract func installed() -> Array[Dictionary]
## Lädt das Verzeichnis von url, ohne Adresse das signierte offizielle. Scheitert das, kommen die Einträge des zuletzt geprüften
## zusammen mit dem Fehlertext.
@abstract func fetch_catalog(url: String) -> void
## Lädt ein Paket aus dem Archiv source_url (.tvpaket). Läuft schon ein Download, wartet es. Begonnene werden fortgesetzt.
## full: mit scharfem Luftbild. Ohne wird ein vorhandenes entfernt.
@abstract func install(package_id: StringName, source_url: String, full := true) -> void
## Übernimmt ein Archiv vom Gerät. finished nennt die Kennung des Pakets.
@abstract func install_file(path: String) -> void
## Pakete, deren Download noch wartet.
@abstract func waiting() -> Array[StringName]
## Freier Speicher für Pakete in Bytes, 0 wenn unbekannt.
@abstract func free_bytes() -> int
## Eine neue Fassung liegt bereit und gilt ab dem nächsten Start, weil die alte gerade eingebunden ist.
@abstract func waits_for_restart(package_id: StringName) -> bool
## Zum Entfernen beim nächsten Start vorgemerkt.
@abstract func removed_at_restart(package_id: StringName) -> bool
## Hält den Download an und nimmt einen wartenden aus der Reihe. Die geladenen Teile bleiben für das Fortsetzen liegen.
@abstract func cancel(package_id: StringName) -> void
## Paket, dessen Download gerade läuft, leer ohne Download.
@abstract func loading() -> StringName
## Schon geladene Bytes eines angefangenen Downloads.
@abstract func partial_bytes(package_id: String) -> int
## Fahrzeugprofile eines Pakets nach vehicle.schema.json, ohne es einzubinden.
@abstract func vehicles(package_id: StringName) -> Array[Dictionary]
## Leerer Text oder Grund der Ablehnung.
@abstract func verify(package_id: StringName) -> String
## Prüft ein Paket, bindet seine Assets ein und öffnet es. null bei Fehlern. Mehrere Pakete lassen sich nacheinander einbinden.
@abstract func mount(package_id: StringName) -> TvCityPackage
## Entfernt das geladene Paket und angefangene Downloads. ERR_BUSY, solange es eingebunden ist; dann geschieht es beim nächsten Start.
@abstract func remove(package_id: StringName) -> Error
