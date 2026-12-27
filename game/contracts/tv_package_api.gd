@abstract
class_name TvPackageApi
extends RefCounted
## Stadtpakete laden, prüfen, einbinden und entfernen. Lieferant: Agent H.
##
## Heruntergeladene Pakete liegen unter user://packages/ und laufen ohne Netz und ohne Konto. Angenommen wird nur,
## was mit dem Schlüssel der App signiert ist; jede Datei trägt ihre SHA-256-Prüfsumme im Manifest.

## Verzeichnis eines Anbieters ist geladen. Je Eintrag package_id, version, title, city, epoch, bytes, base_url,
## installed (Version oder leer), partial_bytes (schon geladen) und problem (leer, wenn das Paket zur App passt).
@warning_ignore("unused_signal")
signal catalog_received(entries: Array[Dictionary], error: String)
@warning_ignore("unused_signal")
signal progress(package_id: StringName, done_bytes: int, total_bytes: int)
## error ist leer, wenn alles geklappt hat.
@warning_ignore("unused_signal")
signal finished(package_id: StringName, error: String)

## Je Paket: package_id, version, title, city, epoch, bytes, fictional, attribution und source (mitgeliefert oder geladen).
@abstract func installed() -> Array[Dictionary]
## Lädt das Verzeichnis (verzeichnis.json) von url.
@abstract func fetch_catalog(url: String) -> void
## Lädt ein Paket aus dem Ordner source_url (dort liegen manifest.json und manifest.sig). Begonnene Downloads werden fortgesetzt.
@abstract func install(package_id: StringName, source_url: String) -> void
## Hält den Download an. Die geladenen Teile bleiben für das Fortsetzen liegen.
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
## Entfernt das geladene Paket und angefangene Downloads. ERR_BUSY, solange es eingebunden ist.
@abstract func remove(package_id: StringName) -> Error
