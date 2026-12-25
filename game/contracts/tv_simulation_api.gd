@abstract
class_name TvSimulationApi
extends RefCounted
## Uhr, Reihenfolge der Ticks, Detailstufen und Spielstand. Lieferant: Agent F.

const TICK_S := 1.0 / 60.0

## Ereignis für den Spieler. kind ist stop_arrival, stop_departure, stop_missed, switch_set, switch_refused, switch_trailed,
## switch_damaged oder track_end. data enthält je nach Art name, side, reason und offset_m.
@warning_ignore("unused_signal")
signal message(kind: StringName, data: Dictionary)

@abstract func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error
@abstract func start(service_date: String, service_second: int) -> Error
## Genau ein Schritt von TICK_S. Reihenfolge: Fahrplan, Signale, Fahrzeuge, Belegung, Snapshot.
@abstract func tick() -> void
@abstract func snapshot() -> TvSnapshot
## Übernimmt einen Kurs. Gibt die Fahrzeugnummer zurück oder -1.
@abstract func take_control(course_id: StringName) -> int
@abstract func release_control() -> void
@abstract func player_command(command: TvDriveCommand) -> void
## Schienenzustand (dry, rain, snow) und Beladung des Spielerfahrzeugs von 0 bis 1.
@abstract func set_conditions(rail: StringName, load_share: float) -> void
## Stellt die nächste Weiche von selbst nach dem Fahrweg des Kurses.
@abstract func set_auto_switches(enabled: bool) -> void
## Ganzer Spielstand. Fasst die Teile der anderen Systeme zusammen, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
