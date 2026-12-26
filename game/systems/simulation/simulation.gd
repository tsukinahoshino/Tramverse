extends TvSimulationApi
## Uhr, Tick-Reihenfolge, Kurse, Verkehr und Überwachung.
##
## Der übernommene Kurs und, wenn eingeschaltet, die übrigen Kurse des Betriebstags fahren auf denselben Regeln:
## Vorschau, Reservierung von Weichen und Abschnitten, Halt an Signalen und Abstand zum Fahrzeug voraus.

const Run := preload("res://systems/simulation/run.gd")
const Driver := preload("res://systems/simulation/driver.gd")
const Passengers := preload("res://systems/simulation/passengers.gd")
const RoadTraffic := preload("res://systems/simulation/road_traffic.gd")
const Supervision := preload("res://systems/simulation/supervision.gd")

## So weit vorher nimmt eine Weiche eine Anforderung an, so weit vorher stellt die Automatik.
const REQUEST_M := 150.0
const AUTO_M := 70.0
## KI-Bahnen erscheinen so lange vor ihrer Abfahrt am ersten Halt, höchstens so viele zugleich.
const SPAWN_BEFORE_S := 60
const MAX_AI := 8
## Bleibt der Wagen länger am Endhalt stehen, räumt er ihn (Abstellen ist eine Annahme).
const LAYOVER_S := 300
## Steht eine KI so lange fest und weit weg, wird sie entfernt, damit sich nichts verklemmt.
const STUCK_S := 180.0
## Ab diesem Abstand zum Mittelpunkt werden Bahnen vereinfacht.
const FAR_M := 400.0
## Wetter -> [Schienenzustand, Sichtweite in m]. Nasse Schienen bei Nebel sind eine Annahme.
const WEATHER: Dictionary = {&"clear": [&"dry", 2000.0], &"cloudy": [&"dry", 2000.0], &"rain": [&"rain", 500.0], &"snow": [&"snow", 300.0], &"fog": [&"rain", 80.0]}

var _city: TvCityPackage
var _track: TvTrackApi
var _signals: TvSignalApi
var _vehicles: TvVehicleApi
var _timetable: TvTimetableApi
var _runs: Dictionary[StringName, Run] = {}
var _date := ""
var _second := 0.0
var _tick := 0
var _player_course := &""
var _command := TvDriveCommand.new()
var _weather := &"clear"
var _rail := &"dry"
var _load := 0.0
var _auto := false
var _platforms := {}
var _switch_rows: Array = []
var _trams := false
var _passengers := Passengers.new()
var _road := RoadTraffic.new()
var _supervision := Supervision.new()
## Fahrten, die die KI nicht mehr einsetzt.
var _finished := {}
var _focus := Vector2(INF, INF)
var _last_request := &""
var _doors_close_seen := false
var _at_end := false
var _wrecked := false
var _report := {}


func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error:
	_city = city
	_track = track
	_signals = signals
	_vehicles = vehicles
	_timetable = timetable
	for row in city.rows("SELECT p.id, s.name, p.stop_segment, p.stop_at_m, p.travel FROM platform p JOIN stop s ON s.id = p.stop_id ORDER BY p.id"):
		_platforms[StringName(row.id)] = row
	_switch_rows = city.rows("SELECT w.id, w.tip_segment, b.side, b.segment_id FROM switch w JOIN switch_branch b ON b.switch_id = w.id ORDER BY w.id, b.side")
	_road.setup(city, track)
	_signals.switch_trailed.connect(_on_trailed)
	return OK


func start(service_date: String, service_second: int) -> Error:
	_date = service_date
	_second = service_second
	_tick = 0
	for run: Run in _runs.values():
		_vehicles.despawn(run.handle)
	_runs.clear()
	_finished.clear()
	_report = {}
	_wrecked = false
	release_control()
	_signals.reset(service_second)
	var courses := _timetable.open_day(service_date)
	_passengers.reset(_platforms.keys(), _second, service_date)
	_road.reset(service_date, _second, _centre())
	if courses.is_empty():
		return ERR_DOES_NOT_EXIST
	_schedule()
	return OK


func tick() -> void:
	_tick += 1
	_second += TICK_S
	if _trams and _tick % 60 == 0:
		_schedule()
	var slot := _tick % 6
	var index := 0
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		var player := run.course == _player_course
		if index % 6 == slot:
			run.reserve(_signals, now, not _waits(run, now))
			run.gap_at = now.travelled_m + _gap(run, now)
			if not player:
				run.look(_track, _signals, now)
				run.read_signals(_signals, now, _waits(run, now))
		index += 1
		if player:
			_request_switches(run)
			_vehicles.set_command(run.handle, _command)
		else:
			var wet := _weather == &"rain" or _weather == &"snow"
			_vehicles.set_command(run.handle, Driver.command(run, now, _second, run.gap_at - now.travelled_m, WEATHER[_weather][1], wet, TICK_S))
	_signals.tick(TICK_S)
	_vehicles.tick(TICK_S)
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		_signals.report_vehicle(run.course, now.front, now.occupied)
	for run: Run in _runs.values():
		_operate(run, _vehicles.state(run.handle))
	if slot == 0:
		_passengers.tick(TICK_S * 6.0, _second)
		_tiers()
	_road.tick(TICK_S, _second, _centre(), _signals.road_states(), _tram_view())
	_retire()


## Steht der Kurs am Halt und fertigt ab? Dann reserviert er noch nichts.
func _waits(run: Run, now: TvVehicleState) -> bool:
	if run.ai:
		return run.phase == &"dwell"
	return run.arrived and now.doors_open


## Vorschau, Halte, Fahrgastwechsel und beim Spieler die Überwachung.
func _operate(run: Run, now: TvVehicleState) -> void:
	var player := run.course == _player_course
	if player:
		run.look(_track, _signals, now)
	var event := run.stops(now)
	if run.view.stop_id != &"":
		run.view.stop_name = _platforms[run.view.stop_id].name
	if not event.is_empty():
		_stop_event(run, event, player)
	# Abfahrtsignal: zur Planzeit, ohne Fahrplan sobald die Türen zu sind.
	if run.arrived and now.speed_mps == 0.0:
		var planned := run.job.departure_s if run.job else -1
		if planned >= 0 and _second >= planned or planned < 0 and not now.doors_open:
			_signals.report_departure(run.target, run.course)
	_board(run, now)
	if player:
		run.read_signals(_signals, now, _waits(run, now))
		_fill(run, now)


func _stop_event(run: Run, event: Array, player: bool) -> void:
	var id: StringName = event[1]
	var name: String = _platforms[id].name
	var second := floori(_second)
	var departure_s := run.job.departure_s if run.job else -1
	match event[0]:
		&"arrival":
			run.last_stop = run.job != null and run.job.final and run.job.next_platform_id == id
			_timetable.report_call(run.course, id, second, false)
			if player:
				_supervision.arrival(event[2], _timetable.delay_s(run.course))
				message.emit(&"stop_arrival", {"name": name, "offset_m": event[2]})
		&"departure":
			_timetable.report_call(run.course, id, second, true)
			_passengers.close(run)
			if player:
				_emit(_supervision.departure(departure_s, _second))
				message.emit(&"stop_departure", {"name": name})
		&"missed":
			_timetable.report_call(run.course, id, second, true)
			_passengers.close(run)
			if player:
				message.emit(&"stop_missed", {"name": name})
				_emit(_supervision.stop_missed())
	_refresh_job(run)


## Nach einem Halt kann die nächste Fahrt beginnen oder der Kurs zu Ende sein.
func _refresh_job(run: Run) -> void:
	var job := _timetable.duty(run.course, floori(_second))
	var before := run.trip_id
	var trip := _timetable.trip(job.trip_id) if job else null
	if job != null:
		run.set_job(job, trip, _switch_rows, _track)
	else:
		run.job = null
	if job != null and job.trip_id == before:
		return
	# Die Fahrt ist zu Ende.
	var old := _timetable.trip(before)
	if old == null or old.line == "":
		return
	_finished[before] = true
	if run.course == _player_course:
		_report = _supervision.report()
		message.emit(&"trip_end", {"report": _report})
		if trip != null:
			_supervision.reset(trip.line, trip.destination)


func _emit(events: Array) -> void:
	for event: Array in events:
		message.emit(event[0], {"code": event[1]})


func _board(run: Run, now: TvVehicleState) -> void:
	if _passengers.level <= 0.0:
		run.boarding = false
		return
	if now.door_opening > 0.5 and run.target != &"" and run.arrived:
		var before := run.on_board
		# Am letzten Halt steigen alle aus. Einsteigen kann, wer mit der nächsten Fahrt weiterfährt.
		_passengers.exchange(run, run.target, run.last_stop, run.job != null, TICK_S)
		if run.on_board != before and run.capacity > 0:
			_vehicles.set_load(run.handle, float(run.on_board) / run.capacity)
	elif not now.doors_released:
		run.boarding = false


## Fahrplan und Sicherung in die Vorschau des Spielers eintragen und die Fahrt überwachen.
func _fill(run: Run, now: TvVehicleState) -> void:
	var view := run.view
	var job := run.job
	view.destination = job.destination if job else ""
	view.trip_id = run.trip_id
	var trip := _timetable.trip(run.trip_id)
	view.line = trip.line if trip else ""
	view.call_index = job.call_index if job else 0
	view.arrival_s = job.arrival_s if job else -1
	view.departure_s = job.departure_s if job else -1
	view.delay_s = _timetable.delay_s(run.course)
	if run.arrived and view.departure_s >= 0:
		view.delay_s = maxi(view.delay_s, floori(_second) - view.departure_s)
	view.on_board = run.on_board
	view.capacity = run.capacity
	view.waiting = _passengers.count(view.stop_id)
	view.boarding = run.boarding
	var hold := run.hold_distance(now)
	var gap := run.gap_at - now.travelled_m
	if gap < hold and gap < Run.LOOK_MAX_M:
		view.hold_m = gap
		view.hold_reason = &"vehicle"
	elif hold < INF:
		view.hold_m = hold
		view.hold_reason = &"signal" if run.signal_hold_at < run.hold_at else run.hold_reason
	view.guard_kind = &""
	if not run.guard.is_empty() and run.guard[1] >= now.travelled_m - 0.5:
		view.guard_kind = run.guard[0]
		view.guard_m = maxf(run.guard[1] - now.travelled_m, 0.0)
		view.guard_open = run.guard[2]
	_emit(_supervision.check(run, now, _signals, gap, _second, TICK_S))
	if now.impact_mps > 0.3:
		message.emit(&"impact", {"speed_mps": now.impact_mps})
	if now.derailed and now.speed_mps == 0.0 and not _wrecked:
		_wrecked = true
		_report = _supervision.report()
		message.emit(&"derailed", {"report": _report})
	var blocked := _track_end(run, now)
	if blocked and not _at_end:
		message.emit(&"track_end", {})
	_at_end = blocked


func _track_end(run: Run, now: TvVehicleState) -> bool:
	if absf(now.speed_mps) > 0.0:
		return false
	var ahead := _track.objects_ahead(now.front, 1.0, _signals.switch_sides())
	return ahead.any(func(item: TvTrackObject) -> bool: return item.kind == &"end" and item.distance_m < 0.01)


## Freier Weg vor der Spitze bis zum nächsten anderen Fahrzeug, INF ohne.
func _gap(run: Run, now: TvVehicleState) -> float:
	if _runs.size() < 2:
		return INF
	var others: Array[PackedFloat64Array] = []
	for other: Run in _runs.values():
		if other != run:
			others.append(_vehicles.state(other.handle).occupied)
	var sides := run.sides(_signals)
	var at := now.front
	var passed := 0.0
	var best := INF
	while passed <= Run.LOOK_MAX_M and best == INF:
		var forward := at.facing_forward
		for spans in others:
			for i in range(0, spans.size(), 3):
				if int(spans[i]) != at.segment:
					continue
				if forward and spans[i + 2] >= at.offset_m:
					best = minf(best, passed + maxf(spans[i + 1] - at.offset_m, 0.0))
				elif not forward and spans[i + 1] <= at.offset_m:
					best = minf(best, passed + maxf(at.offset_m - spans[i + 2], 0.0))
		var room := _track.segment_length_m(at.segment) - at.offset_m if forward else at.offset_m
		var next := _track.advance(at, room + 1e-6, sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	return best


func _platform_at(platform_id: StringName) -> Array:
	var platform: Dictionary = _platforms[platform_id]
	var segment := _track.segment_index(platform.stop_segment)
	var row := _track.sample(PackedFloat64Array([segment, platform.stop_at_m]))
	var azimuth: float = row[3] + (180.0 if platform.travel == "backward" else 0.0)
	var heading := Vector2.ZERO if platform.travel == "both" else Vector2(sin(deg_to_rad(azimuth)), cos(deg_to_rad(azimuth)))
	return [Vector2(row[0], row[1]), heading]


func _position(front: TvTrackPosition) -> Vector2:
	var row := _track.sample(PackedFloat64Array([front.segment, front.offset_m]))
	return Vector2(row[0], row[1])


## Ist am Bahnsteig Platz für ein weiteres Fahrzeug?
func _free(platform_id: StringName) -> bool:
	return _blocking(platform_id).is_empty()


func _blocking(platform_id: StringName) -> Array[Run]:
	var at := _platform_at(platform_id)
	var out: Array[Run] = []
	for run: Run in _runs.values():
		var front := _vehicles.state(run.handle).front
		var row := _track.sample(PackedFloat64Array([front.segment, front.offset_m]))
		var azimuth: float = row[3] + (0.0 if front.facing_forward else 180.0)
		var heading := Vector2(sin(deg_to_rad(azimuth)), cos(deg_to_rad(azimuth)))
		if Vector2(row[0], row[1]).distance_to(at[0]) < 45.0 and (at[1] == Vector2.ZERO or heading.dot(at[1]) > 0.5):
			out.append(run)
	return out


## Setzt KI-Kurse ein, deren Fahrt gerade beginnt oder schon unterwegs ist.
func _schedule() -> void:
	if not _trams:
		return
	var count := 0
	for run: Run in _runs.values():
		count += int(run.ai)
	for trip in _timetable.trips():
		if trip.start_s - SPAWN_BEFORE_S > _second or count >= MAX_AI:
			break
		if trip.end_s <= _second + 60.0 or _finished.has(trip.trip_id) or _runs.has(trip.course_id) or trip.course_id == _player_course:
			continue
		var job := _timetable.duty(trip.course_id, floori(_second))
		if job == null or job.trip_id != trip.trip_id or job.call_index > 0:
			continue
		# Unterwegs: an den zuletzt verlassenen Halt setzen.
		var at := 0
		for i in trip.departures.size() - 1:
			if trip.departures[i] <= _second:
				at = i
		var platform := trip.platform_ids[at]
		if not _free(platform):
			continue
		var run := _spawn(trip.course_id, platform, job, true)
		if run == null:
			_finished[trip.trip_id] = true
			continue
		if at > 0:
			_timetable.report_call(trip.course_id, platform, floori(_second), true)
			_refresh_job(run)
			run.target = &""
			run.served = platform
			run.look(_track, _signals, _vehicles.state(run.handle))
			run.phase = &"leave"
		count += 1


## Setzt ein Fahrzeug mit der Spitze an den Halteplatz, in Richtung des Fahrwegs.
func _spawn(course_id: StringName, platform_id: StringName, job: TvDuty, ai: bool, vehicle := &"") -> Run:
	if not _platforms.has(platform_id) or job.route.is_empty():
		return null
	var platform: Dictionary = _platforms[platform_id]
	var segment := _track.segment_index(platform.stop_segment)
	var forward: bool = platform.travel != "backward"
	for i in job.route.size():
		if job.route[i] == segment:
			forward = job.route_forward[i] == 1
			break
	if vehicle == &"":
		for row in _city.rows("SELECT vehicle_id FROM course_vehicle WHERE course_id = ? ORDER BY seq LIMIT 1", [course_id]):
			vehicle = row.vehicle_id
	if vehicle == &"":
		# Ohne Angabe im Kurs das erste Fahrzeug für Fahrgäste. Arbeitswagen fährt nur, wer sie wählt.
		for id in _city.vehicle_ids():
			if not _city.vehicle(id).has("work"):
				vehicle = id
				break
		if vehicle == &"":
			return null
	var handle := _vehicles.spawn(vehicle, course_id, TvTrackPosition.new(segment, platform.stop_at_m, forward))
	if handle < 0:
		return null
	_vehicles.set_rail(_rail)
	var run := Run.new()
	run.course = course_id
	run.handle = handle
	run.ai = ai
	var profile := _city.vehicle(vehicle)
	if profile.has("capacity") and profile.capacity != null:
		run.capacity = int(profile.capacity.seated.value) + int(profile.capacity.standing.value)
	var width := 0.0
	for door: Dictionary in profile.get("doors", []):
		width += door.width_m.value
	run.doors_per_s = maxf(width / 0.65 * 0.5, 0.5)
	var now := _vehicles.state(handle)
	for i in range(0, now.occupied.size(), 3):
		run.length_m += now.occupied[i + 2] - now.occupied[i + 1]
	if _passengers.level > 0.0 and ai:
		run.on_board = roundi(run.capacity * 0.15 * _passengers.level)
		_vehicles.set_load(handle, float(run.on_board) / maxi(run.capacity, 1))
	_runs[course_id] = run
	run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
	_signals.report_vehicle(course_id, now.front, now.occupied)
	run.look(_track, _signals, now)
	return run


func _remove(run: Run) -> void:
	_signals.report_vehicle(run.course, null, PackedFloat64Array())
	_vehicles.despawn(run.handle)
	_runs.erase(run.course)


## Entfernt KI-Kurse am Ende der Fahrten, in langen Wendezeiten oder wenn sie weit weg feststecken.
func _retire() -> void:
	if _tick % 60 != 30:
		return
	for run: Run in _runs.values():
		if not run.ai:
			continue
		var now := _vehicles.state(run.handle)
		run.still = run.still + 1.0 if absf(now.speed_mps) < 0.1 else 0.0
		var done := run.job == null and run.phase == &"dwell" and run.dwell > 15.0
		var layover := run.job != null and run.job.call_index == 0 and run.job.departure_s - _second > LAYOVER_S and run.dwell > 15.0
		var stuck := run.still > STUCK_S and _position(now.front).distance_to(_centre()) > 150.0 and (run.job == null or _second > run.job.departure_s + STUCK_S)
		if done or layover or stuck:
			if stuck and run.job != null:
				_finished[run.trip_id] = true
			_remove(run)


func _centre() -> Vector2:
	if _player_course != &"" and _runs.has(_player_course):
		return _position(_vehicles.state(_runs[_player_course].handle).front)
	if _focus.x < INF:
		return _focus
	for run: Run in _runs.values():
		return _position(_vehicles.state(run.handle).front)
	return Vector2.ZERO


func _tiers() -> void:
	var centre := _centre()
	for run: Run in _runs.values():
		var far := run.ai and _position(_vehicles.state(run.handle).front).distance_to(centre) > FAR_M
		_vehicles.set_tier(run.handle, 1 if far else 0)


## Bahnen, wie der Straßenverkehr sie sieht.
func _tram_view() -> Array:
	var out := []
	if not _road.enabled:
		return out
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		out.append([now.front, absf(now.speed_mps), now.occupied, run.sides(_signals), now.doors_open])
	return out


func snapshot() -> TvSnapshot:
	var picture := TvSnapshot.new()
	picture.tick = _tick
	picture.service_date = _date
	picture.service_second = _second
	picture.aspects = _signals.aspects()
	picture.switch_sides = _signals.switch_sides()
	picture.road_states = _signals.road_states()
	picture.rail = _rail
	picture.weather = _weather
	picture.agents = _road.picture()
	for id: StringName in _passengers.waiting:
		if _passengers.count(id) > 0:
			picture.waiting[id] = _passengers.count(id)
	for run: Run in _runs.values():
		if run.course == _player_course:
			picture.player = picture.vehicles.size()
			picture.guidance = run.view
		picture.vehicles.append(_vehicles.state(run.handle).copy())
	return picture


func take_control(course_id: StringName, vehicle_id := &"") -> int:
	var job := _timetable.duty(course_id, floori(_second))
	if job == null:
		return -1
	var run: Run = _runs.get(course_id)
	if run != null and vehicle_id != &"" and _vehicles.state(run.handle).vehicle_id != vehicle_id:
		_remove(run)
		run = null
	if run == null:
		for other in _blocking(job.next_platform_id):
			if other.ai:
				_remove(other)
		run = _spawn(course_id, job.next_platform_id, job, false, vehicle_id)
		if run == null:
			return -1
	run.ai = false
	_player_course = course_id
	_command = TvDriveCommand.new()
	_doors_close_seen = false
	if _passengers.level <= 0.0:
		_vehicles.set_load(run.handle, _load)
	var now := _vehicles.state(run.handle)
	run.limit = 0.0
	run.limit_rise_at = INF
	run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
	_signals.report_vehicle(course_id, now.front, now.occupied)
	var trip := _timetable.trip(job.trip_id)
	_supervision.reset(trip.line if trip else "", job.destination)
	run.look(_track, _signals, now)
	_operate(run, now)
	return run.handle


func release_control() -> void:
	if _player_course != &"" and _runs.has(_player_course):
		var run: Run = _runs[_player_course]
		_report = _supervision.report()
		if _trams:
			run.ai = true
			run.phase = &"leave"
		else:
			_vehicles.set_command(run.handle, TvDriveCommand.new())
	_player_course = &""


func player_command(command: TvDriveCommand) -> void:
	var run: Run = _runs.get(_player_course)
	if command.doors_close and not _doors_close_seen and run != null and run.boarding:
		_emit(_supervision.doors_closed_early())
	_doors_close_seen = command.doors_close
	_command = command


func set_conditions(rail: StringName, load_share: float) -> void:
	_rail = rail
	_load = load_share
	_vehicles.set_rail(rail)
	var run: Run = _runs.get(_player_course)
	if run != null and _passengers.level <= 0.0:
		_vehicles.set_load(run.handle, load_share)


func set_weather(weather: StringName) -> void:
	_weather = weather if WEATHER.has(weather) else &"clear"
	set_conditions(WEATHER[_weather][0], _load)


func set_traffic(trams: bool, road: bool, passengers: float) -> void:
	var was := _road.enabled
	_trams = trams
	_road.enabled = road
	_passengers.level = passengers
	if not trams:
		for run: Run in _runs.values():
			if run.ai:
				_remove(run)
	if passengers <= 0.0:
		_passengers.waiting.clear()
	elif _date != "":
		_passengers.reset(_platforms.keys(), _second, _date)
	if road and not was and _date != "":
		_road.reset(_date, _second, _centre())
	if not road:
		_road.agents.clear()
	# Sofort einsetzen, nicht erst beim nächsten vollen Takt.
	if trams and _date != "":
		_schedule()


func set_focus(east: float, north: float) -> void:
	_focus = Vector2(east, north)


func set_auto_switches(enabled: bool) -> void:
	_auto = enabled


func trip_report() -> Dictionary:
	return _supervision.report() if _player_course != &"" else _report


func _request_switches(run: Run) -> void:
	var asked := _command.switch_request
	var edge := asked != &"" and asked != _last_request
	_last_request = asked
	var next := run.view.switch_ahead
	if edge:
		var reason := &""
		if next == null or next.distance_m > REQUEST_M:
			reason = &"none"
		elif not next.sides.has(asked):
			reason = &"side"
		elif not _signals.request_switch(next.switch_id, asked, _player_course):
			reason = next.reason if next.reason != &"" else &"occupied"
		message.emit(&"switch_set" if reason == &"" else &"switch_refused", {"side": asked, "reason": reason})
	elif _auto and next != null and next.wanted != &"" and next.side != next.wanted and next.settable and next.distance_m < AUTO_M:
		if _signals.request_switch(next.switch_id, next.wanted, _player_course):
			message.emit(&"switch_set", {"side": next.wanted, "reason": &"auto"})


func _on_trailed(_switch_id: StringName, side: StringName, course_id: StringName, forced: bool) -> void:
	if course_id == _player_course:
		message.emit(&"switch_damaged" if forced else &"switch_trailed", {"side": side})


func save_state() -> Dictionary:
	var runs := {}
	for run: Run in _runs.values():
		runs[String(run.course)] = run.save()
	return {
		"date": _date, "second": _second, "tick": _tick, "rail": _rail, "load": _load, "weather": _weather, "player": _player_course,
		"trams": _trams, "road": _road.enabled, "runs": runs, "finished": _finished.keys(),
		"passengers": _passengers.save(), "supervision": _supervision.save(),
		"signals": _signals.save_state(), "vehicles": _vehicles.save_state(), "timetable": _timetable.save_state(),
	}


func load_state(state: Dictionary) -> Error:
	if _timetable.open_day(state.date).is_empty():
		return ERR_INVALID_DATA
	for part: Array in [[_signals, state.signals], [_vehicles, state.vehicles], [_timetable, state.timetable]]:
		var error: Error = part[0].load_state(part[1])
		if error != OK:
			return error
	_date = state.date
	_second = state.second
	_tick = int(state.tick)
	_rail = StringName(state.rail)
	_load = state.load
	_weather = StringName(state.weather)
	_trams = state.trams
	_road.enabled = state.road
	_passengers.restore(state.passengers)
	_supervision.restore(state.supervision)
	_finished.clear()
	for id: String in state.finished:
		_finished[StringName(id)] = true
	_runs.clear()
	_player_course = StringName(state.player)
	for course: String in state.runs:
		var run := Run.new()
		run.course = StringName(course)
		run.restore(state.runs[course])
		var job := _timetable.duty(run.course, floori(_second))
		if job != null:
			run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
		_runs[run.course] = run
		run.look(_track, _signals, _vehicles.state(run.handle))
	_road.reset(_date, _second, _centre())
	var player: Run = _runs.get(_player_course)
	if player != null:
		_operate(player, _vehicles.state(player.handle))
	return OK
