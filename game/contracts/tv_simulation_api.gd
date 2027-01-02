@abstract
class_name TvSimulationApi
extends RefCounted
## Uhr, Reihenfolge der Ticks, Detailstufen und Spielstand. Lieferant: Agent F.

const TICK_S := 1.0 / 60.0

## Ereignis für den Spieler. kind ist stop_arrival, stop_departure, stop_missed, switch_set, switch_refused, switch_trailed,
## switch_damaged, track_end, warning, violation, impact, derailed oder trip_end. data enthält je nach Art name, side, reason,
## offset_m, code (bei warning und violation), speed_mps (bei impact) oder report (bei trip_end und derailed, wie trip_report()).
## Ab Vertrag 1.5.0 dazu: deadman (code release oder brake), fault (id, part: eine Störung wirkt zum ersten Mal), ramp (code asked, busy oder
## done), crash (code car, bus, truck oder tram, speed_mps), person (jemand ist ins Gleis geraten, das Spiel zeigt nichts davon), siren
## (Einsatzfahrzeug in der Nähe), helped (Leitstelle hat geräumt), stranded (Wagen fährt nicht weiter) und cleared (Fahrgäste ausgestiegen).
## Ab 1.13.0: coupling mit code ready (ahead: der andere steht voraus), closed, coupled, uncoupled oder changed. Ging nichts, nennt code den Grund:
## moving, doors, brake (Feststellbremse fehlt) oder alone (kein passender Wagen in der Nähe).
@warning_ignore("unused_signal")
signal message(kind: StringName, data: Dictionary)

@abstract func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error
@abstract func start(service_date: String, service_second: int) -> Error
## Genau ein Schritt von TICK_S. Reihenfolge: Fahrplan, Signale, Fahrzeuge, Belegung, Snapshot.
@abstract func tick() -> void
@abstract func snapshot() -> TvSnapshot
## Übernimmt einen Kurs. vehicle_id ersetzt das Fahrzeug des Kurses, zum Beispiel durch einen Arbeitswagen. Gibt die Fahrzeugnummer zurück oder -1.
@abstract func take_control(course_id: StringName, vehicle_id := &"") -> int
## Freie Fahrt des Spielers auf einen anderen Fahrweg umstellen, siehe TvTimetableApi.reroute(). Fahrten nach Fahrplan bleiben, wie sie sind.
@abstract func change_route(trip_id: StringName, only_check := false) -> bool
@abstract func release_control() -> void
@abstract func player_command(command: TvDriveCommand) -> void
## Schienenzustand (dry, rain, snow) und Beladung des Spielerfahrzeugs von 0 bis 1.
@abstract func set_conditions(rail: StringName, load_share: float) -> void
## Stellt die nächste Weiche von selbst nach dem Fahrweg des Kurses.
@abstract func set_auto_switches(enabled: bool) -> void
## false: Das IBIS des Spielerwagens ist nicht angemeldet, Ampeln erfahren erst kurz davor von ihm.
@abstract func set_priority_radio(enabled: bool) -> void
## Wetter: clear, cloudy, rain, snow oder fog. Setzt den Schienenzustand.
@abstract func set_weather(weather: StringName) -> void
## KI-Straßenbahnen nach Fahrplan, Straßenverkehr und Fahrgäste (0 keine, 1 normal, 2 viele).
@abstract func set_traffic(trams: bool, road: bool, passengers: float) -> void
## Mittelpunkt für Verkehr und Detailstufen in Paketkoordinaten, sonst das Fahrzeug des Spielers.
@abstract func set_focus(east: float, north: float) -> void
## Totmann und Türen für den Wagen des Spielers, gilt auch nach einem Wagentausch.
@abstract func set_rules(rules: TvOperationRules) -> void
## Störungen am Wagen des Spielers.
@abstract func set_faults(faults: Array[TvFault]) -> void
## Handlung außerhalb des Pults. false, wenn sie gerade nicht geht. action: bypass (value: Nummer der Störung in TvVehicleState.faults),
## ramp (Rampe anlegen), clear_train (Fahrgäste aussteigen lassen), call_control (Leitstelle rufen, Unfall oder Panne räumen lassen).
## Ab 1.13.0: couple (je nach TvGuidance.coupling trennen, Klappen öffnen oder schließen), change_car (in den abgestellten Wagen umsteigen).
@abstract func act(action: StringName, value := 0) -> bool
## Fahrten, die heute ausfallen, zum Beispiel weil Personal fehlt.
@abstract func cancel_trips(trip_ids: Array[StringName]) -> void
## Häufigkeit von Fehlern im Straßenverkehr und von Pannen der KI-Bahnen: 0 keine, 1 normal, 2 viele.
@abstract func set_hazards(level: float) -> void
## Bewertung der laufenden oder zuletzt beendeten Fahrt des Spielers, leer ohne Fahrt.
@abstract func trip_report() -> Dictionary
## Ganzer Spielstand. Fasst die Teile der anderen Systeme zusammen, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
