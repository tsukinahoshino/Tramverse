extends RefCounted
## Kreuzungen mit Straßenverkehr: fester Takt oder Vorrang für die Bahn. Ergebnis je Kreuzung ist der Zustand für den
## Querverkehr (go, amber, stop) und für die Bahnsignale Fahrt, Halt oder die Begriffe des Taktes.
##
## Beim Vorrang meldet sich ein Kurs für Signale oder für einzelne Übergänge an. Alle Übergänge einer Steuerung öffnen
## gemeinsam. Ein Signal zeigt nur Fahrt, wenn sich ein Kurs genau dafür angemeldet hat.
## Jedes Ende einer Fahrt läuft über „Halt erwarten“ (F 4) nach Halt (F 0).

## Nach Bahnfahrt bleibt der Querverkehr so lange stehen, vor ihr bekommt er so lange Gelb. Annahme beim festen Takt.
const CLEAR_S := 3.0
## So lange zeigt ein Signal „Halt erwarten“, bevor es auf Halt fällt, wenn das Programm kein transition_s nennt. Simulationswert.
const FADE_S := 3.0
## Hat ein Kurs das Signal passiert, aber nach dieser Zeit keinen Übergang erreicht, ist er abgebogen.
const LOST_S := 60.0


class Junction:
	var crossings: Array[StringName] = []
	var signals: Array[StringName] = []
	var program: Dictionary
	## Beim Vorrang: road, amber, clear_in, tram oder clear_out.
	var state := &"road"
	var timer := 0.0
	## Kurs -> Request.
	var requests := {}
	## Kurse, die gerade auf einem der Übergänge stehen.
	var busy := {}
	## Signal -> restliche Zeit mit „Halt erwarten“.
	var fading := {}
	## Signal -> true, solange es im letzten Tick Fahrt zeigte.
	var shown := {}


class Request:
	## Der Kurs steht noch mit offenen Türen am Halt davor: „Türen schließen“ (T).
	var doors := false
	## Signale voraus, für die der Kurs Fahrt braucht, mit seiner Richtung: left, right, straight oder leer.
	var signals := {}
	## Übergang -> true, sobald der Kurs ihn berührt hat.
	var needs := {}
	## Der Kurs hat einen Übergang berührt.
	var on := false
	## Sekunden seit der Vorbeifahrt am Signal, -1 vorher.
	var passed := -1.0
	## Über einen Meldepunkt angemeldet: gilt bis zur Durchfahrt oder zum Abmeldepunkt.
	var fixed := false


var junctions: Dictionary[StringName, Junction] = {}
## Begriffe, die eine Bahn fahren lassen oder gleich anhalten lassen, aus dem Signalkatalog des Pakets.
var _open_codes := {}


func setup(effects: Dictionary) -> void:
	for code: String in effects:
		if String(effects[code]).begins_with("proceed") or effects[code] == "expect_stop":
			_open_codes[code] = true


func add(id: StringName, crossings: Array[StringName], signals: Array[StringName], program: Dictionary) -> void:
	var j := Junction.new()
	j.crossings = crossings
	j.signals = signals
	j.program = program
	junctions[id] = j


## Anmeldung für ein Signal, einen Übergang oder, ohne beides, über einen Meldepunkt. true, wenn die Bahn schon fahren darf.
func request(id: StringName, course: StringName, signal_id := &"", crossing := &"", turn := &"", doors := false) -> bool:
	var j: Junction = junctions.get(id)
	if j == null or j.program.mode != "priority":
		return true
	if not j.requests.has(course):
		j.requests[course] = Request.new()
	var r: Request = j.requests[course]
	if signal_id != &"":
		r.signals[signal_id] = turn
		r.doors = doors
	elif crossing == &"":
		r.fixed = true
	elif not r.needs.has(crossing):
		r.needs[crossing] = false
	return j.state == &"tram"


## Der Kurs braucht das Signal oder den Übergang doch nicht. Befahrene Übergänge bleiben, bis er sie geräumt hat.
func withdraw(id: StringName, course: StringName, signal_id: StringName, crossing: StringName) -> void:
	var j: Junction = junctions.get(id)
	if j == null or not j.requests.has(course):
		return
	var r: Request = j.requests[course]
	r.signals.erase(signal_id)
	if not r.needs.get(crossing, true):
		r.needs.erase(crossing)
	_drop_empty(j, course)


func _drop_empty(j: Junction, course: StringName) -> void:
	var r: Request = j.requests[course]
	if r.signals.is_empty() and r.needs.is_empty() and not r.on and not r.fixed and r.passed < 0.0:
		j.requests.erase(course)


## Signale, auf die der Kurs zufährt.
func awaited(course: StringName) -> Array:
	var out := []
	for id in junctions:
		var r: Request = junctions[id].requests.get(course)
		if r != null:
			for signal_id: StringName in r.signals:
				out.append([id, signal_id])
	return out


## Die Spitze ist am Signal vorbei. Die Freigabe gilt weiter, bis die Übergänge geräumt sind.
func pass_signal(id: StringName, course: StringName, signal_id: StringName) -> void:
	var j := junctions[id]
	var r: Request = j.requests[course]
	r.signals.erase(signal_id)
	r.passed = 0.0
	if j.state == &"tram":
		j.fading[signal_id] = _transition(j)
	j.shown.erase(signal_id)


func forget(course: StringName) -> void:
	for j: Junction in junctions.values():
		j.requests.erase(course)
		j.busy.erase(course)


## touching: Elemente, die der Kurs berührt. passed: Steuerungen, an deren Abmeldepunkt er gerade vorbeigefahren ist.
func occupy(course: StringName, touching: Dictionary, passed: Array) -> void:
	for id in junctions:
		var j := junctions[id]
		var on := j.crossings.any(func(crossing: StringName) -> bool: return touching.has(crossing))
		if on:
			j.busy[course] = true
		else:
			j.busy.erase(course)
		var r: Request = j.requests.get(course)
		if r == null:
			continue
		for crossing: StringName in r.needs.keys():
			if touching.has(crossing):
				r.needs[crossing] = true
			elif r.needs[crossing]:
				r.needs.erase(crossing)
		if on:
			r.on = true
		elif (r.on or passed.has(id)) and r.needs.is_empty():
			# Geräumt. Ein weiteres Signal derselben Steuerung voraus hält die Anmeldung.
			r.on = false
			r.fixed = false
			r.passed = -1.0
			if passed.has(id):
				r.signals.clear()
			_drop_empty(j, course)


func tick(delta_s: float) -> void:
	for j: Junction in junctions.values():
		if j.program.mode != "priority":
			continue
		for signal_id: StringName in j.signals:
			var open := _proceeds(j, signal_id)
			if not open and j.shown.has(signal_id) and not j.fading.has(signal_id):
				j.fading[signal_id] = _transition(j)
			if open:
				j.shown[signal_id] = true
				j.fading.erase(signal_id)
			else:
				j.shown.erase(signal_id)
		for signal_id: StringName in j.fading.keys():
			j.fading[signal_id] -= delta_s
			if j.fading[signal_id] <= 0.0:
				j.fading.erase(signal_id)
		for course: StringName in j.requests.keys():
			var r: Request = j.requests[course]
			if r.passed >= 0.0 and not r.on:
				r.passed += delta_s
				if r.passed > LOST_S:
					r.passed = -1.0
					_drop_empty(j, course)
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
	# Vor eine Bahn, die schon auf einem Übergang steht, fährt niemand, egal was die Steuerung will.
	if not j.busy.is_empty():
		return &"stop"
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


## Beim Vorrang: Darf dieser Kurs über die Übergänge fahren?
func tram_open(id: StringName, course: StringName) -> bool:
	var j := junctions[id]
	return j.program.mode != "priority" or j.state == &"tram" and j.requests.has(course)


## Beim Vorrang: proceed, expect_stop oder stop für ein Signal.
func signal_state(id: StringName, signal_id: StringName) -> StringName:
	var j := junctions[id]
	if _proceeds(j, signal_id):
		return &"proceed"
	return &"expect_stop" if j.fading.has(signal_id) else &"stop"


func _proceeds(j: Junction, signal_id: StringName) -> bool:
	return j.state == &"tram" and j.requests.values().any(func(r: Request) -> bool: return r.signals.has(signal_id))


func _transition(j: Junction) -> float:
	return j.program.get("transition_s", FADE_S)


## Leuchtfelder neben dem Fahrsignal. request: Anforderung gespeichert, Fahrt folgt noch. doors: Türen schließen.
## turn: Richtung des Kurses, der hier angemeldet ist.
func lamps(id: StringName, signal_id: StringName) -> Dictionary:
	var j := junctions[id]
	var out := {"request": false, "doors": false, "turn": &""}
	for r: Request in j.requests.values():
		if r.signals.has(signal_id):
			out.request = out.request or j.state != &"tram"
			out.doors = out.doors or r.doors and j.state != &"road"
			if out.turn == &"":
				out.turn = r.signals[signal_id]
	return out


func reset() -> void:
	for j: Junction in junctions.values():
		j.state = &"road"
		j.timer = 0.0
		j.requests.clear()
		j.busy.clear()
		j.fading.clear()
		j.shown.clear()


func save() -> Dictionary:
	var out := {}
	for id in junctions:
		var j := junctions[id]
		var requests := {}
		for course: StringName in j.requests:
			var r: Request = j.requests[course]
			requests[course] = {"signals": r.signals.duplicate(), "doors": r.doors, "needs": r.needs.duplicate(), "on": r.on, "passed": r.passed, "fixed": r.fixed}
		out[String(id)] = {"state": String(j.state), "timer": j.timer, "requests": requests, "fading": j.fading.duplicate(), "shown": j.shown.keys()}
	return out


func restore(data: Dictionary) -> Error:
	reset()
	for key: String in data:
		if not junctions.has(StringName(key)):
			return ERR_INVALID_DATA
		var j := junctions[StringName(key)]
		j.state = StringName(data[key].state)
		j.timer = data[key].timer
		for signal_id: String in data[key].fading:
			j.fading[StringName(signal_id)] = data[key].fading[signal_id]
		for signal_id: String in data[key].get("shown", []):
			j.shown[StringName(signal_id)] = true
		for course: String in data[key].requests:
			var saved: Dictionary = data[key].requests[course]
			var r := Request.new()
			for signal_id: String in saved.signals:
				# Ältere Spielstände kennen nur die Namen ohne Richtung.
				r.signals[StringName(signal_id)] = StringName(saved.signals[signal_id]) if saved.signals is Dictionary else &""
			r.doors = saved.get("doors", false)
			for crossing: String in saved.needs:
				r.needs[StringName(crossing)] = bool(saved.needs[crossing])
			r.on = saved.on
			r.passed = saved.passed
			r.fixed = saved.fixed
			j.requests[StringName(course)] = r
	return OK
