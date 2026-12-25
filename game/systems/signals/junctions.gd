extends RefCounted
## Kreuzungen mit Straßenverkehr: fester Takt oder Vorrang für die Bahn. Ergebnis je Kreuzung ist der Zustand für den
## Querverkehr (go, amber, stop) und für die Bahnsignale Fahrt, Halt oder die Begriffe des Taktes.

## Nach Bahnfahrt bleibt der Querverkehr so lange stehen, vor ihr bekommt er so lange Gelb. Annahme beim festen Takt.
const CLEAR_S := 3.0


class Junction:
	var crossing: StringName
	var signals: Array[StringName] = []
	var program: Dictionary
	## Beim Vorrang: road, amber, clear_in, tram oder clear_out.
	var state := &"road"
	var timer := 0.0
	## Kurs -> true, sobald er die Kreuzung berührt hat.
	var requests := {}


var junctions: Dictionary[StringName, Junction] = {}
## Begriffe, die eine Bahn fahren lassen oder gleich anhalten lassen, aus dem Signalkatalog des Pakets.
var _open_codes := {}


func setup(effects: Dictionary) -> void:
	for code: String in effects:
		if String(effects[code]).begins_with("proceed") or effects[code] == "expect_stop":
			_open_codes[code] = true


func add(id: StringName, crossing: StringName, signals: Array[StringName], program: Dictionary) -> void:
	var j := Junction.new()
	j.crossing = crossing
	j.signals = signals
	j.program = program
	junctions[id] = j


func request(id: StringName, course: StringName) -> void:
	var j: Junction = junctions.get(id)
	if j != null and j.program.mode == "priority" and not j.requests.has(course):
		j.requests[course] = false


func forget(course: StringName) -> void:
	for j: Junction in junctions.values():
		j.requests.erase(course)


## touching: Elemente, die der Kurs berührt. passed: Steuerungen, an deren Abmeldepunkt er gerade vorbeigefahren ist.
func occupy(course: StringName, touching: Dictionary, passed: Array) -> void:
	for id in junctions:
		var j := junctions[id]
		if not j.requests.has(course):
			continue
		if touching.has(j.crossing):
			j.requests[course] = true
		elif j.requests[course] or passed.has(id):
			j.requests.erase(course)


func tick(delta_s: float) -> void:
	for j: Junction in junctions.values():
		if j.program.mode != "priority":
			continue
		j.timer += delta_s
		var p := j.program
		match j.state:
			&"road":
				if not j.requests.is_empty() and j.timer >= p.min_green_s:
					_enter(j, &"amber")
			&"amber":
				if j.timer >= p.amber_s:
					_enter(j, &"clear_in")
			&"clear_in":
				if j.timer >= p.clearance_s:
					_enter(j, &"tram")
			&"tram":
				if j.requests.is_empty():
					_enter(j, &"clear_out")
			&"clear_out":
				if j.timer >= p.clearance_s:
					_enter(j, &"road")


func _enter(j: Junction, state: StringName) -> void:
	j.state = state
	j.timer = 0.0


## Phase eines festen Taktes zur Uhrzeit clock: [Nummer, verbraucht, übrig].
func _phase(program: Dictionary, clock: float) -> Array:
	var total := 0.0
	for phase: Dictionary in program.phases:
		total += phase.duration_s
	var t := fposmod(clock, total)
	for i in program.phases.size():
		var span: float = program.phases[i].duration_s
		if t < span:
			return [i, t, span - t]
		t -= span
	return [0, 0.0, 0.0]


func _open(phase: Dictionary) -> bool:
	return phase.aspects.values().any(func(code: String) -> bool: return _open_codes.has(code))


## Zustand für den Querverkehr: go, amber oder stop.
func road(id: StringName, clock: float) -> StringName:
	var j := junctions[id]
	if j.program.mode == "fixed_cycle":
		var at := _phase(j.program, clock)
		var phases: Array = j.program.phases
		if _open(phases[at[0]]):
			return &"stop"
		if at[1] < CLEAR_S and _open(phases[at[0] - 1]):
			return &"stop"
		if at[2] <= CLEAR_S and _open(phases[(at[0] + 1) % phases.size()]):
			return &"amber"
		return &"go"
	if j.program.mode == "priority":
		return &"go" if j.state == &"road" else &"amber" if j.state == &"amber" else &"stop"
	return &"go"


## Begriffe des Taktes je "Signal" oder "Signal/Kopf", leer beim Vorrang.
func phase_aspects(id: StringName, clock: float) -> Dictionary:
	var j := junctions[id]
	return j.program.phases[_phase(j.program, clock)[0]].aspects if j.program.mode == "fixed_cycle" else {}


## Beim Vorrang: Darf die Bahn fahren?
func tram_open(id: StringName) -> bool:
	return junctions[id].state == &"tram"


func reset() -> void:
	for j: Junction in junctions.values():
		j.state = &"road"
		j.timer = 0.0
		j.requests.clear()


func save() -> Dictionary:
	var out := {}
	for id in junctions:
		var j := junctions[id]
		out[String(id)] = {"state": String(j.state), "timer": j.timer, "requests": j.requests.duplicate()}
	return out


func restore(data: Dictionary) -> Error:
	reset()
	for key: String in data:
		if not junctions.has(StringName(key)):
			return ERR_INVALID_DATA
		var j := junctions[StringName(key)]
		j.state = StringName(data[key].state)
		j.timer = data[key].timer
		for course: String in data[key].requests:
			j.requests[StringName(course)] = bool(data[key].requests[course])
	return OK
