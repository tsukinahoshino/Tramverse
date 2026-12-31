extends TvTimetableApi
## Kurse und Aufträge eines Betriebstags. Jeder Fahrweg ist außerdem als freie Fahrt ohne Zeiten fahrbar.

const FREE := "frei/"
## So weit hinter dem Halteplatz gilt ein Halt beim Umstellen noch als der nächste, und so nah davor steht der Wagen schon an ihm.
const AT_STOP_M := 3.0
const BEFORE_STOP_M := 12.0

var _city: TvCityPackage
var _track: TvTrackApi
## Fahrweg -> {route, forward, destination, line, platforms, names}
var _patterns := {}
var _titles := {}
## Kurs -> Fahrten [TvTrip, Fahrweg].
var _courses := {}
var _trips := {}
var _scheduled := PackedStringArray()
## Kurs -> [Fahrt, nächster Halt]. Fehlt, solange der Kurs noch nicht begonnen hat.
var _progress := {}
## Umgestellter freier Kurs -> Fahrweg.
var _routes := {}
var _delay := {}


func setup(city: TvCityPackage, track: TvTrackApi) -> Error:
	_city = city
	_track = track
	for row in city.rows("SELECT p.id, p.destination, l.number FROM pattern p JOIN line l ON l.id = p.line_id ORDER BY p.id"):
		var pattern := {"route": PackedInt32Array(), "forward": PackedByteArray(), "destination": row.destination, "line": row.number,
			"platforms": [] as Array[StringName], "names": PackedStringArray()}
		for leg in city.rows("SELECT segment_id, travel FROM pattern_leg WHERE pattern_id = ? ORDER BY seq", [row.id]):
			pattern.route.append(track.segment_index(leg.segment_id))
			pattern.forward.append(int(leg.travel == "forward"))
		for stop in city.rows("SELECT pp.platform_id, s.name FROM pattern_platform pp JOIN platform p ON p.id = pp.platform_id JOIN stop s ON s.id = p.stop_id WHERE pp.pattern_id = ? ORDER BY pp.seq", [row.id]):
			pattern.platforms.append(StringName(stop.platform_id))
			pattern.names.append(stop.name)
		_patterns[row.id] = pattern
	_free_runs()
	return OK


func _free_runs() -> void:
	for id: String in _patterns:
		var pattern: Dictionary = _patterns[id]
		var trip := _trip(FREE + id, FREE + id, id)
		for i in pattern.platforms.size():
			trip.arrivals.append(-1)
			trip.departures.append(-1)
		_courses[FREE + id] = [[trip, id]]
		_titles[FREE + id] = pattern.destination
		_trips[FREE + id] = trip


func _trip(trip_id: String, course_id: String, pattern_id: String) -> TvTrip:
	var pattern: Dictionary = _patterns[pattern_id]
	var trip := TvTrip.new()
	trip.pattern_id = pattern_id
	trip.pattern_line = pattern.line
	trip.trip_id = trip_id
	trip.course_id = course_id
	trip.line = "" if trip_id.begins_with(FREE) else pattern.line
	trip.destination = pattern.destination
	trip.platform_ids = pattern.platforms
	trip.names = pattern.names
	return trip


## Läuft der Dienst an diesem Datum?
func _runs(service: Dictionary, date: String, exceptions: Dictionary) -> bool:
	if date < service.valid_from or date > service.valid_to:
		return false
	if exceptions.has(date):
		return exceptions[date]
	var weekday: int = Time.get_datetime_dict_from_datetime_string(date, true).weekday
	return String(service.weekdays)[(weekday + 6) % 7] == "1"


## Dienst -> [Zeile, Ausnahmen].
func _services() -> Dictionary:
	var out := {}
	for row in _city.rows("SELECT id, weekdays, valid_from, valid_to FROM service"):
		var exceptions := {}
		for item in _city.rows("SELECT date, runs FROM service_exception WHERE service_id = ?", [row.id]):
			exceptions[item.date] = item.runs == 1
		out[row.id] = [row, exceptions]
	return out


func service_days(from: String, to: String) -> PackedStringArray:
	var used := {}
	for row in _city.rows("SELECT DISTINCT service_id FROM course"):
		used[row.service_id] = true
	var services := _services()
	var out := PackedStringArray()
	var day := Time.get_unix_time_from_datetime_string(from)
	var end := Time.get_unix_time_from_datetime_string(to)
	while day <= end:
		var date := Time.get_date_string_from_unix_time(day)
		for id: String in used:
			if _runs(services[id][0], date, services[id][1]):
				out.append(date)
				break
		day += 86400
	return out


func open_day(service_date: String) -> PackedStringArray:
	_courses.clear()
	_titles.clear()
	_trips.clear()
	_progress.clear()
	_routes.clear()
	_delay.clear()
	_scheduled.clear()
	_free_runs()
	var services := _services()
	for row in _city.rows("SELECT id, number, service_id FROM course ORDER BY id"):
		if not services.has(row.service_id) or not _runs(services[row.service_id][0], service_date, services[row.service_id][1]):
			continue
		var list := []
		for item in _city.rows("SELECT t.id, t.start_s, t.end_s, t.pattern_id FROM course_trip x JOIN trip t ON t.id = x.trip_id WHERE x.course_id = ? ORDER BY x.seq", [row.id]):
			var trip := _trip(item.id, row.id, item.pattern_id)
			trip.start_s = item.start_s
			trip.end_s = item.end_s
			for call in _city.rows("SELECT arrival_s, departure_s FROM call WHERE trip_id = ? ORDER BY seq", [item.id]):
				trip.arrivals.append(call.arrival_s)
				trip.departures.append(call.departure_s)
			list.append([trip, item.pattern_id])
			_trips[item.id] = trip
		if not list.is_empty():
			_courses[row.id] = list
			_titles[row.id] = "Kurs %s" % row.number
			_scheduled.append(row.id)
	return _scheduled.duplicate() if not _scheduled.is_empty() else free_courses()


func free_courses() -> PackedStringArray:
	var out := PackedStringArray()
	for id: String in _patterns:
		out.append(FREE + id)
	return out


func trips() -> Array[TvTrip]:
	var out: Array[TvTrip] = []
	for course in _scheduled:
		for item: Array in _courses[course]:
			out.append(item[0])
	out.sort_custom(func(a: TvTrip, b: TvTrip) -> bool: return a.start_s < b.start_s or a.start_s == b.start_s and a.trip_id < b.trip_id)
	return out


func trip(trip_id: StringName) -> TvTrip:
	return _trips.get(String(trip_id))


func select(course_id: StringName, trip_id: StringName, call_index := 0) -> bool:
	var list: Array = _courses.get(String(course_id), [])
	for i in list.size():
		if list[i][0].trip_id == trip_id:
			if call_index < 0 or call_index > 0 and call_index >= list[i][0].platform_ids.size() - 1:
				return false
			_progress[String(course_id)] = [i, call_index]
			_delay.erase(String(course_id))
			return true
	return false


## Fahrwegstück jedes Halts, der Reihe nach. Leer, wenn ein Halt nicht am Fahrweg liegt.
func _stop_legs(pattern: Dictionary) -> Array:
	var out := []
	var leg := 0
	var before := -INF
	for id: StringName in pattern.platforms:
		var spot: Dictionary = _city.rows("SELECT stop_segment, stop_at_m FROM platform WHERE id = ?", [String(id)])[0]
		var segment := _track.segment_index(spot.stop_segment)
		while leg < pattern.route.size():
			var along: float = spot.stop_at_m if pattern.forward[leg] else -spot.stop_at_m
			if pattern.route[leg] == segment and along > before:
				out.append([leg, along])
				before = along
				break
			leg += 1
			before = -INF
		if leg == pattern.route.size():
			return []
	return out


func reroute(course_id: StringName, trip_id: StringName, place: TvTrackPosition, only_check := false) -> bool:
	var course := String(course_id)
	if not course.begins_with(FREE) or not _courses.has(course) or not String(trip_id).begins_with(FREE) or not _trips.has(String(trip_id)):
		return false
	var id := String(trip_id).trim_prefix(FREE)
	var pattern: Dictionary = _patterns[id]
	var legs := _stop_legs(pattern)
	for leg: int in pattern.route.size():
		if pattern.route[leg] != place.segment or bool(pattern.forward[leg]) != place.facing_forward:
			continue
		var along := place.offset_m if place.facing_forward else -place.offset_m
		for next in legs.size():
			if legs[next][0] < leg or legs[next][0] == leg and legs[next][1] < along - AT_STOP_M:
				continue
			if next == legs.size() - 1 and legs[next][0] == leg and legs[next][1] < along + BEFORE_STOP_M:
				break       # steht schon am letzten Halt
			if not only_check:
				_courses[course] = [[_trips[String(trip_id)], id]]
				_titles[course] = pattern.destination
				_progress[course] = [0, next]
				_routes[course] = id
			return true
	return false


func course_title(course_id: StringName) -> String:
	return _titles.get(String(course_id), "")


## [Fahrt, nächster Halt] des Kurses oder leer.
func _position(course: String, service_second: int) -> Array:
	var list: Array = _courses.get(course, [])
	var at: Array = _progress.get(course, [])
	if at.is_empty():
		for i in list.size():
			if list[i][0].end_s < 0 or service_second <= list[i][0].end_s:
				return [i, 0]
		return []
	if at[1] >= list[at[0]][0].platform_ids.size() and not course.begins_with(FREE):
		return [at[0] + 1, 0] if at[0] + 1 < list.size() else []
	return at


func duty(course_id: StringName, service_second: int) -> TvDuty:
	var course := String(course_id)
	var at := _position(course, service_second)
	if at.is_empty():
		return null
	var current: TvTrip = _courses[course][at[0]][0]
	var pattern: Dictionary = _patterns[_courses[course][at[0]][1]]
	var job := TvDuty.new()
	job.trip_id = current.trip_id
	job.destination = current.destination
	job.route = pattern.route
	job.route_forward = pattern.forward
	var next: int = at[1]
	job.call_index = next
	job.arrival_s = -1
	job.departure_s = -1
	if next < current.platform_ids.size():
		job.next_platform_id = current.platform_ids[next]
		job.arrival_s = current.arrivals[next]
		job.departure_s = current.departures[next]
		job.final = next == current.platform_ids.size() - 1
	return job


func report_call(course_id: StringName, platform_id: StringName, service_second: int, departing: bool) -> void:
	var course := String(course_id)
	var at := _position(course, service_second)
	if at.is_empty():
		return
	var current: TvTrip = _courses[course][at[0]][0]
	for i in range(at[1], current.platform_ids.size()):
		if current.platform_ids[i] != platform_id:
			continue
		var planned: int = current.departures[i] if departing else current.arrivals[i]
		if planned >= 0:
			_delay[course] = service_second - planned
		var last := i == current.platform_ids.size() - 1
		if departing:
			# Ringe fangen nach dem letzten Halt von vorn an.
			var ring := current.platform_ids[0] == current.platform_ids[-1]
			_progress[course] = [at[0], 1 if last and ring and course.begins_with(FREE) else i + 1]
		elif last and not course.begins_with(FREE):
			_progress[course] = [at[0], i + 1]
		else:
			_progress[course] = [at[0], i]
		return


func delay_s(course_id: StringName) -> int:
	return _delay.get(String(course_id), 0)


func save_state() -> Dictionary:
	return {"progress": _progress.duplicate(true), "delay": _delay.duplicate(), "routes": _routes.duplicate()}


func load_state(state: Dictionary) -> Error:
	var saved_routes: Variant = state.get("routes", {})
	var saved_progress: Variant = state.get("progress")
	var saved_delay: Variant = state.get("delay")
	if not saved_routes is Dictionary or not saved_progress is Dictionary or not saved_delay is Dictionary:
		return ERR_INVALID_DATA
	var routes := {}
	var lists := {}
	for course: Variant in saved_routes:
		var id: Variant = saved_routes[course]
		if not id is String or not _patterns.has(id) or not _courses.has(course) or not _trips.has(FREE + id):
			return ERR_INVALID_DATA
		routes[course] = id
		lists[course] = [[_trips[FREE + id], id]]
	var progress := {}
	for course: Variant in saved_progress:
		var at: Variant = saved_progress[course]
		if not _courses.has(course) or not at is Array or at.size() != 2 or not _is_index(at[0]) or not _is_index(at[1]):
			return ERR_INVALID_DATA
		var list: Array = lists.get(course, _courses[course])
		# Hinter dem letzten Halt steht der Zeiger eine Stelle weiter.
		if int(at[0]) >= list.size() or int(at[1]) > list[int(at[0])][0].platform_ids.size():
			return ERR_INVALID_DATA
		progress[course] = [int(at[0]), int(at[1])]
	var delay := {}
	for course: Variant in saved_delay:
		var late: Variant = saved_delay[course]
		if not (late is int or late is float):
			return ERR_INVALID_DATA
		delay[course] = int(late)
	_routes = routes
	for course: String in routes:
		_courses[course] = lists[course]
		_titles[course] = _patterns[routes[course]].destination
	_progress = progress
	_delay = delay
	return OK


static func _is_index(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value == floorf(value)
