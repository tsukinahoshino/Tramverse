@abstract
class_name TvMapApi
extends RefCounted
## Kacheln laden und entladen, Weltursprung verschieben. Lieferant: Agent G.

@warning_ignore("unused_signal")
signal chunk_ready(chunk_id: StringName, lod: int, root: Node3D)
@warning_ignore("unused_signal")
signal chunk_released(chunk_id: StringName)
## Alle Weltpositionen verschieben sich um offset_m.
@warning_ignore("unused_signal")
signal origin_shifted(offset_m: Vector3)

## world ist der gemeinsame Elternknoten der Stadt. Darunter hängt die Kartenverwaltung ihre Kacheln.
@abstract func setup(city: TvCityPackage, track: TvTrackApi, world: Node3D) -> Error
## Ort und Tempo des Spielers. Daraus folgt, was als Nächstes geladen wird.
@abstract func set_focus(at: TvTrackPosition, speed_mps: float) -> void
## Wie set_focus, aber für einen Ort ohne Gleisbezug, etwa die freie Kamera: geladen wird die nächste Sichtzone.
@abstract func set_focus_point(east_m: float, north_m: float) -> void
## Einbindung in den Szenenbaum, höchstens budget_usec lang. Gibt die Zahl offener Aufträge zurück.
@abstract func update(budget_usec: int) -> int
@abstract func is_ready() -> bool
## Paketkoordinaten in Godot-Koordinaten: x = Ost, y = Höhe, z = -Nord, jeweils minus Weltursprung.
@abstract func to_world(east_m: float, north_m: float, height_m: float) -> Vector3
