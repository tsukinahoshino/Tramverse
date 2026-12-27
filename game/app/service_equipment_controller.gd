class_name ServiceEquipmentController
extends RefCounted
## Geräte eines Arbeits- oder Fahrschulwagens: Schleifgerät, Schneepflug, Störungen vom Fahrlehrerpult und Zweiwegebetrieb.
## Welche Strecke zählt, rechnet TvWorkOrder. Alle Grenzen und Zeiten hier sind Spielregel, betriebliche Vorgaben sind nicht belegt.

## Hinweis für die Anzeige.
signal told(text: String)
## Die Störungen des Wagens haben sich geändert, die Simulation braucht die neue Liste.
signal faults_changed(faults: Array[TvFault])

## Störungen, die das Fahrlehrerpult auslösen kann.
const TRAINING_FAULTS: Array[StringName] = [&"converter-out", &"motor-out", &"bell-out", &"headlight-out", &"wiper-out", &"sand-empty"]
## So lange bleibt Zeit, den Wagen nach einer Störung anzuhalten.
const TRAINING_LIMIT_S := 45.0
const TRAINING_HALT_S := 2.0
## Strecke bis zur nächsten Übung.
const TRAINING_GAP_M := [180.0, 380.0]
## Über diesem Tempo lässt sich der Pflug weder senken noch heben, Bewegung in Sekunden.
const PLOW_SWITCH_KMH := 15.0
const PLOW_MOVE_S := 2.5
const STILL_MPS := 0.05

var profile: TramVehicleProfile
var grinder_running := false
var plow_wanted := false
## 0 gehoben, 1 gesenkt.
var plow_drop := 0.0
## Straßenräder unten: Der Zweiwegewagen kann das Gleis verlassen. Nur im Betriebshof und nur im Stand.
var road_mode := false
var instructor := false
var exercise: TvFault
var brake_pulled := false
var passed := 0
var missed := 0
var _random := RandomNumberGenerator.new()
var _next_m := INF
var _since_s := 0.0
var _halt_s := 0.0


func _init(p_profile: TramVehicleProfile, random_seed := 0) -> void:
	profile = p_profile
	if random_seed:
		_random.seed = random_seed


func set_grinder(on: bool) -> bool:
	if not profile.has_equipment(&"rail_grinder"):
		return _refuse("Dieser Wagen hat kein Schleifgerät.")
	grinder_running = on
	return true


func set_snowplow(on: bool, state: TvVehicleState) -> bool:
	if not profile.has_equipment(&"snowplow"):
		return _refuse("An diesem Wagen hängt kein Schneepflug.")
	if absf(state.speed_mps) * 3.6 > PLOW_SWITCH_KMH:
		return _refuse("Pflug nur unter %d km/h bewegen." % roundi(PLOW_SWITCH_KMH))
	plow_wanted = on
	return true


## Das Pult schaltet die Übungen ein. Sie kommen dann von selbst, trigger_fault() und trigger_brake() lösen sie von Hand aus.
func set_instructor(on: bool, state: TvVehicleState) -> bool:
	if not profile.has_equipment(&"driving_school"):
		return _refuse("Dieser Wagen hat kein Fahrlehrerpult.")
	instructor = on
	_next_m = state.travelled_m + _random.randf_range(TRAINING_GAP_M[0], TRAINING_GAP_M[1]) if on else INF
	if not on:
		_end_exercise()
	return true


func trigger_fault(id := &"") -> bool:
	if not instructor or exercise or brake_pulled:
		return false
	if id != &"" and not TRAINING_FAULTS.has(id):
		return false
	exercise = TvFault.new(id if id != &"" else TRAINING_FAULTS[_random.randi_range(0, TRAINING_FAULTS.size() - 1)])
	_since_s = 0.0
	_halt_s = 0.0
	told.emit("Übung: %s. Halte sicher an." % TvFault.CATALOG[exercise.id].label)
	faults_changed.emit([exercise] as Array[TvFault])
	return true


func trigger_brake() -> bool:
	if not instructor or exercise or brake_pulled:
		return false
	brake_pulled = true
	_halt_s = 0.0
	told.emit("Das Fahrlehrerpult hat die Gefahrbremse ausgelöst.")
	return true


## in_depot sagt, ob der Wagen auf dem Gelände des Betriebshofs steht.
func set_road_mode(on: bool, state: TvVehicleState, in_depot: bool) -> bool:
	if not profile.has_equipment(&"two_way_shunter"):
		return _refuse("Nur der Zweiwege-Rangierwagen kann das Gleis verlassen.")
	if not in_depot:
		return _refuse("Der Zweiwegebetrieb geht nur im Betriebshof.")
	if absf(state.speed_mps) > STILL_MPS:
		return _refuse("Zum Umsetzen muss der Wagen stehen.")
	road_mode = on
	return true


## Einmal je Tick.
func step(state: TvVehicleState, delta: float) -> void:
	plow_drop = move_toward(plow_drop, 1.0 if plow_wanted else 0.0, delta / PLOW_MOVE_S)
	_halt_s = _halt_s + delta if absf(state.speed_mps) < STILL_MPS else 0.0
	if brake_pulled:
		if _halt_s >= TRAINING_HALT_S:
			brake_pulled = false
			_plan(state)
			told.emit("Bremse gelöst, weiterfahren.")
	elif exercise:
		_since_s += delta
		if _halt_s >= TRAINING_HALT_S:
			passed += 1
			told.emit("Gut reagiert: nach %d Sekunden gehalten. Die Störung ist behoben." % roundi(_since_s - TRAINING_HALT_S))
			_end_exercise()
			_plan(state)
		elif _since_s > TRAINING_LIMIT_S:
			missed += 1
			told.emit("Zu lange weitergefahren. Die Störung ist zurückgenommen.")
			_end_exercise()
			_plan(state)
	elif instructor and state.travelled_m >= _next_m:
		if _random.randf() < 0.25:
			trigger_brake()
		else:
			trigger_fault()


func report() -> Dictionary:
	return {"passed": passed, "missed": missed}


func _plan(state: TvVehicleState) -> void:
	_next_m = state.travelled_m + _random.randf_range(TRAINING_GAP_M[0], TRAINING_GAP_M[1])


func _end_exercise() -> void:
	brake_pulled = false
	if exercise:
		exercise = null
		faults_changed.emit([] as Array[TvFault])


func _refuse(text: String) -> bool:
	told.emit(text)
	return false
