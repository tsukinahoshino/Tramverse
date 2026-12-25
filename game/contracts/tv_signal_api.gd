@abstract
class_name TvSignalApi
extends RefCounted
## Signale, Weichenlagen und Sicherung eingleisiger Abschnitte. Lieferant: Agent D.

@warning_ignore("unused_signal")
signal aspect_changed(signal_id: StringName, head_id: StringName, aspect: String)
@warning_ignore("unused_signal")
signal switch_changed(switch_id: StringName, side: StringName)
## Ein Fahrzeug hat eine falsch liegende Weiche stumpf befahren und die Zungen umgestellt (Auffahren).
## forced ist true, wenn die Weiche verschlossen war: Dann ist sie beschädigt und lässt sich nicht mehr stellen.
@warning_ignore("unused_signal")
signal switch_trailed(switch_id: StringName, side: StringName, course_id: StringName, forced: bool)

@abstract func setup(city: TvCityPackage, track: TvTrackApi) -> Error
@abstract func tick(delta_s: float) -> void
## Gezeigter Begriff jedes veränderlichen Signalkopfs, wie in TvSnapshot.aspects. Neues Dictionary nur bei Änderung.
@abstract func aspects() -> Dictionary[StringName, String]
## Signale in Blickrichtung, nächstes zuerst.
@abstract func ahead(from: TvTrackPosition, distance_m: float) -> Array[TvSignalView]
## Lage jeder Weiche, wie in TvSnapshot.switch_sides. Neues Dictionary nur bei Änderung.
@abstract func switch_sides() -> Dictionary[StringName, StringName]
## Mögliche Lagen, jetzige Lage und ob sie sich gerade stellen lässt. null bei unbekannter Weiche. distance_m und wanted bleiben leer.
@abstract func switch_view(switch_id: StringName) -> TvSwitchView
## false, wenn die Weiche belegt, verschlossen oder nicht stellbar ist.
@abstract func request_switch(switch_id: StringName, side: StringName, course_id: StringName) -> bool
## Belegung melden, occupied wie in TvVehicleState. Die Simulation ruft das für jedes Fahrzeug in jedem Tick auf.
@abstract func report_vehicle(course_id: StringName, front: TvTrackPosition, occupied: PackedFloat64Array) -> void
## Darf der Kurs in den eingleisigen Abschnitt einfahren? Gilt auch ohne sichtbares Signal.
@abstract func may_enter(section_id: StringName, course_id: StringName) -> bool
## Belegungen, Anforderungen und Weichenlagen für den Spielstand, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
