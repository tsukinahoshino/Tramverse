@abstract
class_name TvSimulationApi
extends RefCounted
## Uhr, Reihenfolge der Ticks, Detailstufen und Spielstand. Lieferant: Agent F.

const TICK_S := 1.0 / 60.0

## Ereignis für den Spieler. kind ist stop_arrival, stop_departure, stop_missed, switch_set, switch_refused, switch_trailed,
## switch_damaged, track_end, warning, violation, impact, derailed oder trip_end. data enthält je nach Art name, side, reason,
## offset_m, code (bei warning und violation), speed_mps (bei impact) oder report (bei trip_end und derailed, wie trip_report()).
@warning_ignore("unused_signal")
signal message(kind: StringName, data: Dictionary)

@abstract func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error
@abstract func start(service_date: String, service_second: int) -> Error
## Genau ein Schritt von TICK_S. Reihenfolge: Fahrplan, Signale, Fahrzeuge, Belegung, Snapshot.
@abstract func tick() -> void
@abstract func snapshot() -> TvSnapshot
## Übernimmt einen Kurs. vehicle_id ersetzt das Fahrzeug des Kurses, zum Beispiel durch einen Arbeitswagen. Gibt die Fahrzeugnummer zurück oder -1.
@abstract func take_control(course_id: StringName, vehicle_id := &"") -> int
@abstract func release_control() -> void
@abstract func player_command(command: TvDriveCommand) -> void
## Schienenzustand (dry, rain, snow) und Beladung des Spielerfahrzeugs von 0 bis 1.
@abstract func set_conditions(rail: StringName, load_share: float) -> void
## Stellt die nächste Weiche von selbst nach dem Fahrweg des Kurses.
@abstract func set_auto_switches(enabled: bool) -> void
## Wetter: clear, cloudy, rain, snow oder fog. Setzt den Schienenzustand.
@abstract func set_weather(weather: StringName) -> void
## KI-Straßenbahnen nach Fahrplan, Straßenverkehr und Fahrgäste (0 keine, 1 normal, 2 viele).
@abstract func set_traffic(trams: bool, road: bool, passengers: float) -> void
## Mittelpunkt für Verkehr und Detailstufen in Paketkoordinaten, sonst das Fahrzeug des Spielers.
@abstract func set_focus(east: float, north: float) -> void
## Bewertung der laufenden oder zuletzt beendeten Fahrt des Spielers, leer ohne Fahrt.
@abstract func trip_report() -> Dictionary
## Ganzer Spielstand. Fasst die Teile der anderen Systeme zusammen, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
