extends TvTimetableApi
## Kurse und Aufträge eines Betriebstags. Hat das Paket keinen Fahrplan, wird jeder Fahrweg zu einer freien Fahrt ohne Zeiten.

const FREE := "frei/"

var _city: TvCityPackage
var _track: TvTrackApi
## Fahrweg -> TvDuty ohne Fahrt und Zeiten.
var _routes := {}
var _titles := {}
## Kurs -> Fahrten [Beginn, Ende, Fahrt, Fahrweg, Halte].
var _courses := {}
var _done := {}
var _delay := {}


func setup(city: TvCityPackage, track: TvTrackApi) -> Error:
	_city = city
	_track = track
	for row in city.rows("SELECT id, destination FROM pattern ORDER BY id"):
		var job := TvDuty.new()
		job.destination = row.destination
		for leg in city.rows("SELECT segment_id, travel FROM pattern_leg WHERE pattern_id = ? ORDER BY seq", [row.id]):
			job.route.append(track.segment_index(leg.segment_id))
			job.route_forward.append(int(leg.travel == "forward"))
		_routes[row.id] = job
	return OK


func open_day(service_date: String) -> PackedStringArray:
	_courses.clear()
	_titles.clear()
	_done.clear()
	_delay.clear()
	var weekday: int = Time.get_datetime_dict_from_datetime_string(service_date, true).weekday
	for row in _city.rows("SELECT c.id, c.number, s.id AS service, s.weekdays FROM course c JOIN service s ON s.id = c.service_id WHERE ? BETWEEN s.valid_from AND s.valid_to ORDER BY c.id", [service_date]):
		var runs: bool = String(row.weekdays)[(weekday + 6) % 7] == "1"
		for exception in _city.rows("SELECT runs FROM service_exception WHERE service_id = ? AND date = ?", [row.service, service_date]):
			runs = exception.runs == 1
		if not runs:
			continue
		var trips := []
		for trip in _city.rows("SELECT t.id, t.start_s, t.end_s, t.pattern_id FROM course_trip x JOIN trip t ON t.id = x.trip_id WHERE x.course_id = ? ORDER BY x.seq", [row.id]):
			trips.append({"id": trip.id, "start": trip.start_s, "end": trip.end_s, "pattern": trip.pattern_id,
				"calls": _city.rows("SELECT p.platform_id, k.arrival_s, k.departure_s FROM call k JOIN pattern_platform p ON p.pattern_id = ? AND p.seq = k.seq WHERE k.trip_id = ? ORDER BY k.seq", [trip.pattern_id, trip.id])})
		if not trips.is_empty():
			_courses[row.id] = trips
			_titles[row.id] = "Kurs %s" % row.number
	if _courses.is_empty():
		for pattern: String in _routes:
			var calls := []
			for stop in _city.rows("SELECT platform_id FROM pattern_platform WHERE pattern_id = ? ORDER BY seq", [pattern]):
				calls.append({"platform_id": stop.platform_id, "arrival_s": -1, "departure_s": -1})
			_courses[FREE + pattern] = [{"id": FREE + pattern, "start": 0, "end": 1 << 30, "pattern": pattern, "calls": calls}]
			_titles[FREE + pattern] = _routes[pattern].destination
	return PackedStringArray(_courses.keys())


func course_title(course_id: StringName) -> String:
	return _titles.get(String(course_id), "")


func duty(course_id: StringName, service_second: int) -> TvDuty:
	for trip: Dictionary in _courses.get(String(course_id), []):
		if service_second > trip.end:
			continue
		var plan: TvDuty = _routes[trip.pattern]
		var job := TvDuty.new()
		job.trip_id = trip.id
		job.destination = plan.destination
		job.route = plan.route
		job.route_forward = plan.route_forward
		var next: int = _done.get(String(course_id), 0)
		if next < trip.calls.size():
			job.next_platform_id = trip.calls[next].platform_id
			job.arrival_s = trip.calls[next].arrival_s
			job.departure_s = trip.calls[next].departure_s
		return job
	return null


func report_call(course_id: StringName, platform_id: StringName, service_second: int, departing: bool) -> void:
	var job := duty(course_id, service_second)
	if job == null:
		return
	var calls: Array = []
	for trip: Dictionary in _courses[String(course_id)]:
		if trip.id == job.trip_id:
			calls = trip.calls
	var from: int = _done.get(String(course_id), 0)
	for i in range(from, calls.size()):
		if calls[i].platform_id == platform_id:
			var planned: int = calls[i].departure_s if departing else calls[i].arrival_s
			if planned >= 0:
				_delay[String(course_id)] = service_second - planned
			if departing:
				_done[String(course_id)] = i + 1 if i + 1 < calls.size() or calls[0].platform_id != calls[-1].platform_id else 1   # Ring: nach dem letzten Halt von vorn
			return


func delay_s(course_id: StringName) -> int:
	return _delay.get(String(course_id), 0)


func save_state() -> Dictionary:
	return {"done": _done.duplicate(), "delay": _delay.duplicate()}


func load_state(state: Dictionary) -> Error:
	_done = {}
	for course: String in state.done:
		_done[course] = int(state.done[course])
	_delay = {}
	for course: String in state.delay:
		_delay[course] = int(state.delay[course])
	return OK
