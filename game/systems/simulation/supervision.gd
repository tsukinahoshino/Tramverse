extends RefCounted
## Überwacht die Fahrt des Spielers: Tempo, Halt zeigende Signale, Fahrstraßen ohne Freigabe, Abstand und Abfertigung.
## Daraus entsteht die Fahrtbewertung. Grenzwerte und Punkte sind Annahmen und keine Dienstvorschrift.

const Run := preload("res://systems/simulation/run.gd")

const WARN_KMH := 5.0
const FAIL_KMH := 10.0
const FAIL_S := 3.0
const EARLY_S := 30
const IMPACT_MPS := 0.3

var line := ""
var destination := ""
var violations: Array[StringName] = []
var warnings: Array[StringName] = []
var served := 0
var missed := 0
var offsets := 0.0
var delay_s := 0
var max_delay_s := 0

var _over := 0.0
var _speeding := 0
var _armed_signal := &""
var _armed_hold := INF
var _armed_id := &""
var _close := false
var _crashed := false
var _last_route := -100.0
var _derailed := false
var _deadman := false


func reset(p_line: String, p_destination: String) -> void:
	line = p_line
	destination = p_destination
	violations.clear()
	warnings.clear()
	served = 0
	missed = 0
	offsets = 0.0
	delay_s = 0
	max_delay_s = 0
	_over = 0.0
	_speeding = 0
	_armed_signal = &""
	_armed_hold = INF
	_armed_id = &""
	_close = false
	_crashed = false
	_last_route = -100.0
	_derailed = false
	_deadman = false


func _violate(code: StringName, out: Array) -> void:
	violations.append(code)
	out.append([&"violation", code])


func _warn(code: StringName, out: Array) -> void:
	warnings.append(code)
	out.append([&"warning", code])


## Ereignisse dieses Ticks als [Art, Kennung]. gap: Abstand zum Fahrzeug voraus.
func check(run: Run, now: TvVehicleState, signals: TvSignalApi, gap: float, second: float, delta: float) -> Array:
	var out := []
	var kmh := absf(now.speed_mps) * 3.6
	var limit := run.view.limit_kmh
	if limit > 0.0 and kmh > limit + FAIL_KMH:
		_over += delta
		if _over >= FAIL_S and _speeding < 2:
			_speeding = 2
			_violate(&"speed", out)
	elif limit > 0.0 and kmh > limit + WARN_KMH:
		_over = 0.0
		if _speeding == 0:
			_speeding = 1
			_warn(&"speed", out)
	elif kmh < limit + 1.0:
		_over = 0.0
		_speeding = 0

	# Halt zeigendes Signal überfahren: Es stand kurz davor auf Halt und liegt jetzt hinter der Spitze.
	var ahead := run.view.signal_ahead
	if _armed_signal != &"" and (ahead == null or ahead.signal_id != _armed_signal) and now.speed_mps > 0.1:
		_armed_signal = &""
		_last_route = second
		_violate(&"signal", out)
	if ahead != null and ahead.distance_m < 6.0 and ahead.effects.has("stop"):
		_armed_signal = ahead.signal_id
	elif ahead != null and ahead.signal_id == _armed_signal:
		_armed_signal = &""

	# Über den Haltepunkt der Sicherung hinaus, ohne dass die Fahrstraße frei wurde.
	if _armed_id != &"" and signals.holds(run.course, _armed_id):
		_armed_id = &""
	if _armed_id != &"" and now.travelled_m > _armed_hold + 1.0:
		_armed_id = &""
		if second - _last_route > 3.0:
			_violate(&"route", out)
	if run.hold_at < INF and run.hold_id != &"" and run.hold_at - now.travelled_m < 3.0 and run.hold_at - now.travelled_m > -0.5:
		_armed_hold = run.hold_at
		_armed_id = run.hold_id

	if now.deadman_braking and not _deadman:
		_warn(&"deadman", out)
	_deadman = now.deadman_braking
	if now.derailed and not _derailed:
		_derailed = true
		_violate(&"derailment", out)
	if now.impact_mps > IMPACT_MPS or gap < 0.3 and absf(now.speed_mps) > 0.1:
		if not _crashed:
			_crashed = true
			_violate(&"collision", out)
	elif gap < 4.0 and now.speed_mps > 1.5:
		if not _close:
			_close = true
			_warn(&"distance", out)
	elif gap > 10.0:
		_close = false
		_crashed = false
	return out


func arrival(offset_m: float, delay: int) -> void:
	served += 1
	offsets += absf(offset_m)
	delay_s = delay
	max_delay_s = maxi(max_delay_s, delay)


func departure(planned_s: int, second: float) -> Array:
	var out := []
	if planned_s >= 0 and second < planned_s - EARLY_S:
		_warn(&"early", out)
	return out


func doors_closed_early() -> Array:
	var out := []
	_warn(&"doors", out)
	return out


## Verstoß oder Hinweis, den die Simulation selbst feststellt.
func note(code: StringName, violation: bool) -> Array:
	var out := []
	_crashed = _crashed or code == &"traffic"      # der Stoß selbst zählt nicht noch einmal
	if violation:
		_violate(code, out)
	else:
		_warn(code, out)
	return out


func stop_missed() -> Array:
	var out := []
	missed += 1
	_violate(&"missed", out)
	return out


func score() -> int:
	var points := 100 - 15 * violations.size() - 5 * warnings.size() - maxi(0, absi(delay_s) - 60) / 15
	return clampi(points, 0, 100)


func report() -> Dictionary:
	return {"line": line, "destination": destination, "served": served, "missed": missed,
		"offset_m": offsets / served if served > 0 else 0.0, "delay_s": delay_s, "max_delay_s": max_delay_s,
		"violations": violations.duplicate(), "warnings": warnings.duplicate(), "score": score()}


func save() -> Dictionary:
	return {"report": report(), "offsets": offsets, "speeding": _speeding}


func restore(state: Dictionary) -> void:
	var r: Dictionary = state.report
	reset(r.line, r.destination)
	served = int(r.served)
	missed = int(r.missed)
	delay_s = int(r.delay_s)
	max_delay_s = int(r.max_delay_s)
	offsets = state.offsets
	_speeding = int(state.speeding)
	for code: String in r.violations:
		violations.append(StringName(code))
	for code: String in r.warnings:
		warnings.append(StringName(code))
