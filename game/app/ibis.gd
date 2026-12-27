class_name TvIbis
extends RefCounted
## Bordrechner (IBIS): Anmeldung mit Linie und Kurs, Wahl der Route, Halte mit Zeiten und Ansagen. Nur Zustand und Regeln, gezeichnet wird er in
## ibis_screen.gd. Ohne Anmeldung kennt der Wagen weder seinen nächsten Halt noch seinen Fahrweg.
##
## Aufbau nach einem Foto aus dem 48T in Brandenburg, dort sind IBIS und Fahrplananzeige ein Gerät. Texte und Abläufe sind angenommen.

signal changed
## Linie und Kurs stimmen und eine Route steht fest.
signal signed_on
signal signed_off
## Haltansage: Gong und Text.
signal announced(text: String)

const OFF := &"off"
const LOGIN := &"login"
const ROUTE := &"route"
const RUN := &"run"
## So viele Zeilen passen in die Listen.
const ROWS := 5

var state := OFF
## Was auf dem Dienstzettel steht.
var own_line := ""
var own_course := ""
var own_destination := ""
## Freie Fahrt: Linie und Route sind frei, der Kurs ist beliebig.
var free := false
var line := ""
var course := ""
## Eingabefeld der Anmeldung: 0 Linie, 1 Kurs.
var field := 0
var note := ""
## Routen der Linie als [TvTrip, von hier aus befahrbar].
var routes: Array = []
var choice := 0
## Halte der laufenden Fahrt als [Name, Zeit oder -1, vorbei].
var stops: Array = []
var destination := ""
var clock := "--:--"
var delay_s := 0
var scheduled := false
var scroll := 0

var _trip_id := &""
var _free_trips: Array[TvTrip] = []
var _courses := {}
var _lines := {}
var _simulation: TvSimulationApi
var _timetable: TvTimetableApi
var _powered := false
var _logged_in := false
var _announce_next := false
var _last_view := []


## course_id: Kurs des Spielers. automatic: Das Gerät meldet sich selbst an.
func begin(timetable: TvTimetableApi, simulation: TvSimulationApi, course_id: StringName, trip: TvTrip, automatic: bool) -> void:
	_timetable = timetable
	_simulation = simulation
	free = trip.line == ""
	own_line = trip.pattern_line
	own_destination = trip.destination
	own_course = "01"
	for id in timetable.free_courses():
		var way := timetable.trip(StringName(id))
		if way.pattern_line.is_valid_int() or way.pattern_line.trim_prefix("N").is_valid_int():       # Prüffahrwege haben keine Liniennummer
			_free_trips.append(way)
			_lines[way.pattern_line] = true
	if not free:
		own_course = _number(timetable.course_title(course_id))
		for other in timetable.trips():
			_courses[_key(other.pattern_line, _number(timetable.course_title(other.course_id)))] = true
	_trip_id = trip.trip_id
	if automatic:
		line = own_line
		course = own_course
		_sign_on()


static func _number(title: String) -> String:
	return title.get_slice("/", title.get_slice_count("/") - 1).trim_prefix("Kurs ").strip_edges()


static func _key(p_line: String, p_course: String) -> String:
	return "%s/%d" % [p_line, p_course.to_int()]


func logged_in() -> bool:
	return _logged_in


## Batterie an oder aus. Eine Anmeldung bleibt gespeichert.
func power(on: bool) -> void:
	if on == _powered:
		return
	_powered = on
	state = OFF if not on else RUN if _logged_in else LOGIN
	changed.emit()


## Tasten: "0" bis "9", N, clear, ok, up, down, line, course, route, announce, back, sign_off und row:<Nummer>.
func press(key: String) -> void:
	if state == OFF:
		return
	note = ""
	if key.begins_with("row:"):
		_row(key.trim_prefix("row:").to_int())
	else:
		match state:
			LOGIN:
				_type(key)
			ROUTE:
				_choose(key)
			RUN:
				_operate(key)
	changed.emit()


func _type(key: String) -> void:
	match key:
		"up", "line":
			field = 0
		"down", "course":
			field = 1
		"clear":
			if field == 1 and course == "":
				field = 0
			elif field == 0:
				line = line.left(-1)
			else:
				course = course.left(-1)
		"ok":
			_submit()
		"N":
			if field == 0:
				line = "N"
		_:
			if key.is_valid_int() and key.length() == 1:
				if field == 0 and line.trim_prefix("N").length() < 2:
					line += key
				elif field == 1 and course.length() < 3:
					course += key


func _submit() -> void:
	if field == 0:
		if line == "":
			note = "Linie eingeben"
		elif not _lines.has(line):
			note = "Linie %s ist unbekannt" % line
		else:
			field = 1
		return
	if course == "":
		note = "Kurs eingeben"
	elif not _lines.has(line):
		note = "Linie %s ist unbekannt" % line
		field = 0
	elif free:
		_open_routes()
	elif _key(line, course) == _key(own_line, own_course):
		_sign_on()
	elif _courses.has(_key(line, course)):
		note = "Kurs %s/%02d ist schon besetzt" % [line, course.to_int()]
	else:
		note = "Kurs %s/%02d fährt heute nicht" % [line, course.to_int()]


func _open_routes() -> void:
	state = ROUTE
	routes = []
	for way in _free_trips:
		if way.pattern_line == line:
			routes.append([way, way.trip_id == _trip_id or _simulation.change_route(way.trip_id, true)])
	routes.sort_custom(func(a: Array, b: Array) -> bool: return a[1] and not b[1])
	choice = 0
	for i in routes.size():
		if routes[i][0].trip_id == _trip_id:
			choice = i
	if not routes.any(func(entry: Array) -> bool: return entry[1]):
		note = "Linie %s fährt hier nicht ab" % line


func _choose(key: String) -> void:
	match key:
		"up":
			choice = maxi(choice - 1, 0)
		"down":
			choice = mini(choice + 1, routes.size() - 1)
		"clear", "back":
			state = RUN if _logged_in else LOGIN
		"ok":
			if not routes[choice][1]:
				note = "Diese Route beginnt nicht hier"
			elif routes[choice][0].trip_id != _trip_id and not _simulation.change_route(routes[choice][0].trip_id):
				note = "Route ist von hier nicht möglich"
				routes[choice][1] = false
			else:
				_trip_id = routes[choice][0].trip_id
				_sign_on()


func _row(row: int) -> void:
	if state == ROUTE and first_row() + row < routes.size():
		choice = first_row() + row


## Erste sichtbare Zeile der Routenliste.
func first_row() -> int:
	return clampi(choice - 2, 0, maxi(routes.size() - ROWS, 0))


func _operate(key: String) -> void:
	match key:
		"up":
			scroll = maxi(scroll - 1, 0)
		"down":
			scroll = mini(scroll + 1, maxi(stops.size() - ROWS, 0))
		"announce", "ok":
			_announce()
		"route":
			if free:
				_open_routes()
			else:
				note = "Die Route kommt vom Fahrplan"
		"sign_off", "clear":
			_logged_in = false
			line = ""
			course = ""
			field = 0
			state = LOGIN
			signed_off.emit()


func _sign_on() -> void:
	_logged_in = true
	scroll = 0
	_last_view = []
	if _powered:
		state = RUN
	signed_on.emit()


func _announce() -> void:
	for stop: Array in stops:
		if not stop[2]:
			announced.emit(("Endhalt: %s. Bitte alle aussteigen." if stop == stops[-1] else "Nächster Halt: %s") % stop[0])
			return


## Der Wagen hat einen Halt verlassen, die Ansage für den nächsten folgt.
func leave_stop() -> void:
	_announce_next = _logged_in


## Jedes Bild. Die Halte kommen aus dem Fahrplan, der nächste aus der Führung.
func follow(guidance: TvGuidance, service_second: float) -> void:
	var minutes := floori(service_second / 60.0) % 1440
	@warning_ignore("integer_division")
	var now := "%02d:%02d" % [minutes / 60, minutes % 60]
	var trip := _timetable.trip(guidance.trip_id) if guidance and guidance.trip_id != &"" else null
	var view := [now, trip.trip_id if trip else &"", guidance.call_index if guidance else 0, guidance.delay_s if guidance else 0]
	if view == _last_view:
		return
	var moved: bool = _last_view.is_empty() or view[1] != _last_view[1] or view[2] != _last_view[2]
	_last_view = view
	clock = now
	if trip:
		_trip_id = trip.trip_id
		own_destination = trip.destination
		destination = trip.destination
		scheduled = trip.line != ""
		delay_s = guidance.delay_s
		stops = []
		for i in trip.names.size():
			stops.append([trip.names[i], (trip.departures[i] if i < trip.names.size() - 1 else trip.arrivals[i]) if scheduled else -1, i < guidance.call_index])
		if moved:
			scroll = clampi(guidance.call_index, 0, maxi(stops.size() - ROWS, 0))
			if _announce_next:
				_announce_next = false
				_announce()
	changed.emit()


## Was der Fahrer ohne Anmeldung von der Führung sieht: Tempo, Signale und Weichen, aber keinen Halt und kein Ziel.
func filter(guidance: TvGuidance) -> TvGuidance:
	if guidance == null or _logged_in and _powered:
		return guidance
	var out := TvGuidance.new()
	for part: String in ["limit_kmh", "next_limit_kmh", "next_limit_m", "switch_ahead", "hold_m", "hold_reason", "signal_ahead", "guard_kind", "guard_m", "guard_open", "priority", "insulator_m", "on_board", "capacity", "waiting", "boarding"]:
		out.set(part, guidance.get(part))
	out.destination = "IBIS: nicht angemeldet"
	return out
