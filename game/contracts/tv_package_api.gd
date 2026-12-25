@abstract
class_name TvPackageApi
extends RefCounted
## Stadtpakete laden, prüfen, einbinden und entfernen. Lieferant: Agent H.

@warning_ignore("unused_signal")
signal progress(package_id: StringName, done_bytes: int, total_bytes: int)
## error ist leer, wenn alles geklappt hat.
@warning_ignore("unused_signal")
signal finished(package_id: StringName, error: String)

## Je Paket: package_id, version, title, city, epoch, bytes, fictional.
@abstract func installed() -> Array[Dictionary]
@abstract func install(package_id: StringName, source_url: String) -> void
@abstract func cancel(package_id: StringName) -> void
## Leerer Text oder Grund der Ablehnung.
@abstract func verify(package_id: StringName) -> String
## Prüft ein Paket, bindet seine Assets ein und öffnet es. null bei Fehlern. Je Programmstart ein Paket.
@abstract func mount(package_id: StringName) -> TvCityPackage
@abstract func remove(package_id: StringName) -> Error
