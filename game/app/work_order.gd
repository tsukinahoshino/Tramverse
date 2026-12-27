class_name TvWorkOrder
extends RefCounted
## Auftrag eines Arbeitswagens: welche Strecke mit laufendem Gerät im Tempobereich gefahren ist.
## Tempobereiche und Länge der Aufträge sind eine Spielregel. Betriebliche Vorgaben sind nicht belegt.

## Aufgabe -> Titel, Gerät, kleinstes und größtes Tempo in km/h, Länge in m, Erklärung
const TASKS := {
	&"rail_grinding": ["Schienen schleifen", "Schleifgerät", 8.0, 25.0, 800.0, "Riffeln abtragen. Gleichmäßig rollen, nicht stehen bleiben."],
	&"rail_lubrication": ["Schienen schmieren", "Schmiergerät", 5.0, 30.0, 800.0, "Film auf die Fahrkante legen, vor allem in Bögen."],
	&"wire_deicing": ["Fahrleitung enteisen", "Enteisung", 5.0, 30.0, 1000.0, "Mittel auf den Fahrdraht auftragen, bevor er vereist."],
	&"wire_inspection": ["Fahrleitung beobachten", "Beobachtung", 3.0, 20.0, 800.0, "Langsam fahren, damit die Kanzel den Fahrdraht im Blick behält."],
	&"snow_clearing": ["Schnee räumen", "Schneepflug", 10.0, 35.0, 1000.0, "Pflug senken und mit Schwung räumen."],
	&"driver_training": ["Fahrschule", "Bewertung", 5.0, 50.0, 1500.0, "Ruhig fahren. Bei einer Übung vom Fahrlehrerpult sicher anhalten."],
	&"service_run": ["Dienstfahrt", "Einsatz", 3.0, 50.0, 1000.0, "Wagen und Mannschaft zur Einsatzstelle bringen."],
}
## Abgearbeitete Strecke zählt in Stücken dieser Länge, jedes nur einmal.
const PIECE_M := 5.0

var task: StringName
var title: String
var tool_name: String
var low_kmh: float
var high_kmh: float
var target_m: float
var active := false
## Laufendes Gerät hebt sich bei zu hohem Tempo selbst. So oft ist das passiert.
var lifted := 0
var _pieces := {}
var _too_fast := false


func _init(p_task: StringName) -> void:
	task = p_task
	var row: Array = TASKS[task]
	title = row[0]
	tool_name = row[1]
	low_kmh = row[2]
	high_kmh = row[3]
	target_m = row[4]


func covered_m() -> float:
	return minf(_pieces.size() * PIECE_M, target_m)


func finished() -> bool:
	return covered_m() >= target_m


## Arbeitet das Gerät gerade?
func working(state: TvVehicleState) -> bool:
	var speed := absf(state.speed_mps) * 3.6
	return active and speed >= low_kmh and speed <= high_kmh and not state.derailed


## Einmal je Tick. Meldet true, wenn der Auftrag gerade fertig geworden ist.
func step(state: TvVehicleState) -> bool:
	var fast := active and absf(state.speed_mps) * 3.6 > high_kmh + 3.0
	if fast and not _too_fast:
		lifted += 1
	_too_fast = fast
	if finished() or not working(state):
		return false
	_pieces["%d/%d" % [state.front.segment, floori(state.front.offset_m / PIECE_M)]] = true
	return finished()


## Kurzer Satz zum Zustand für die Anzeige.
func advice(state: TvVehicleState) -> String:
	var speed := absf(state.speed_mps) * 3.6
	if finished():
		return "Fertig. Anhalten beendet den Auftrag."
	if not active:
		return "%s ist aus. Taste E oder tippen schaltet ein." % tool_name
	if speed < low_kmh:
		return "Zu langsam, mindestens %d km/h" % roundi(low_kmh)
	if speed > high_kmh:
		return "Zu schnell, höchstens %d km/h" % roundi(high_kmh)
	return "%s läuft" % tool_name


func report() -> Dictionary:
	return {"title": title, "covered_m": covered_m(), "target_m": target_m, "finished": finished(), "lifted": lifted, "tool": tool_name}
