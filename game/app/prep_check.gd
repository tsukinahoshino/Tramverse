extends RefCounted
## Verfolgt am Zustand des Wagens, welcher Schritt des Aufrüstens erledigt ist. Die Schritte stehen in TvShift.STEPS und gelten nur in ihrer
## Reihenfolge. Was der Spieler als Mangel meldet, überspringt skip().

signal advanced(step: int)

const MIN_BATTERY_V := 22.0

var step := 0
var skipped := {}
## Der Schlüssel steckt. Der Zustand des Wagens nennt ihn nicht, deshalb meldet main.gd den Befehl.
var cab_key := false
var _seen := {}
var _wait := 0.0


func finished() -> bool:
	return step >= TvShift.STEPS.size()


func current() -> StringName:
	return TvShift.STEPS[step][0] if not finished() else &""


func skip() -> void:
	skipped[step] = true
	_next()


## Linie und Ziel sind richtig eingestellt.
func confirm_sign() -> void:
	if current() == &"sign":
		_next()


func _next() -> void:
	step += 1
	_seen.clear()
	_wait = 0.0
	advanced.emit(step)


func watch(state: TvVehicleState, delta: float) -> void:
	if finished():
		return
	var ok := false
	match current():
		&"battery":
			ok = state.battery_v > 0.0
		&"voltage":
			_wait += delta
			ok = state.battery_v >= MIN_BATTERY_V and _wait > 1.5
		&"key":
			ok = cab_key and state.battery_v > 0.0
		&"pantograph":
			ok = state.pantograph and state.line_voltage_v > 0.0
		&"ready":
			ok = state.ready
		&"light":
			ok = state.headlight
		&"indicators":
			_mark(&"left", state.indicator_left)
			_mark(&"right", state.indicator_right)
			ok = _seen.has(&"left") and _seen.has(&"right")
		&"bell":
			ok = state.bell
		&"sand":
			ok = state.sanding
		&"doors":
			_mark(&"open", state.door_opening > 0.9)
			ok = _seen.has(&"open") and not state.doors_open
		&"parking":
			ok = not state.parking_brake
		&"reverser":
			ok = state.reverser == 1
		&"deadman":
			_mark(&"warned", state.deadman_warning)
			ok = _seen.has(&"warned") and state.deadman_braking
		&"brake":
			_mark(&"on", state.emergency_brake and not state.deadman_braking)
			ok = _seen.has(&"on") and not state.emergency_brake
	if ok:
		_next()


## Das Bedienelement, das jetzt dran ist, als [Funktion, Hinweis]. Leer, wenn nur zu schauen oder zu warten ist.
func wanted() -> Array:
	match current():
		&"battery":
			return [&"battery", "Batterie einschalten"]
		&"key":
			return [&"cab-key", "Schlüssel einschalten"]
		&"pantograph":
			return [&"pantograph", "Stromabnehmer heben"]
		&"light":
			return [&"headlight", "Fahrlicht einschalten"]
		&"indicators":
			return [&"indicator-right", "Blinker rechts"] if _seen.has(&"left") else [&"indicator-left", "Blinker links"]
		&"bell":
			return [&"bell", "Klingeln"]
		&"sand":
			return [&"sanding", "Sanden"]
		&"doors":
			return [&"doors-close", "Türen schließen"] if _seen.has(&"open") else [&"doors-release", "Türen freigeben"]
		&"reverser":
			return [&"reverser", "Auf V stellen"]
		&"parking":
			return [&"parking-brake", "Feststellbremse lösen"]
		&"deadman":
			return [&"deadman", "Halten und loslassen"]
		&"brake":
			return [&"emergency-brake", "Wieder lösen"] if _seen.has(&"on") else [&"emergency-brake", "Gefahrbremse"]
	return []


func _mark(name: StringName, seen: bool) -> void:
	if seen:
		_seen[name] = true

