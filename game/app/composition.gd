class_name TvComposition
extends RefCounted
## Einzige Stelle, die konkrete Klassen kennt. Die *_stub.gd bleiben als Platzhalter für Tests einzelner Systeme liegen.

const IMPLEMENTATIONS: Dictionary[StringName, GDScript] = {
	&"rendering": preload("res://systems/rendering/scene_view.gd"),
	&"vehicles": preload("res://systems/vehicles/rail_vehicles.gd"),
	&"track": preload("res://systems/track/track_network.gd"),
	&"signals": preload("res://systems/signals/switch_control.gd"),
	&"timetable": preload("res://systems/timetable/patterns.gd"),
	&"simulation": preload("res://systems/simulation/simulation.gd"),
	&"map": preload("res://systems/map/chunk_streaming.gd"),
	&"packages": preload("res://systems/packages/city_packages.gd"),
}

var rendering: TvRenderApi
var vehicles: TvVehicleApi
var track: TvTrackApi
var signals: TvSignalApi
var timetable: TvTimetableApi
var simulation: TvSimulationApi
var map: TvMapApi
var packages: TvPackageApi


## replace tauscht einzelne Umsetzungen aus, zum Beispiel gegen Platzhalter im Test.
func _init(replace := {}) -> void:
	for system in IMPLEMENTATIONS:
		set(system, replace.get(system, IMPLEMENTATIONS[system]).new())


## Verdrahtet die Systeme mit einem Stadtpaket. world ist der gemeinsame Elternknoten für Stadt und Fahrzeuge.
## OK oder der erste Fehler.
func open(city: TvCityPackage, world: Node3D) -> Error:
	for step: Callable in [
		func() -> Error: return track.setup(city),
		func() -> Error: return signals.setup(city, track),
		func() -> Error: return timetable.setup(city, track),
		func() -> Error: return vehicles.setup(city, track, signals),
		func() -> Error: return simulation.setup(city, track, signals, vehicles, timetable),
		func() -> Error: return map.setup(city, track, world),
		func() -> Error: return rendering.setup(city, track, map, world),
	]:
		var error: Error = step.call()
		if error != OK:
			return error
	return OK
