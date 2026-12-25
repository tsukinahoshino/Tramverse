extends TvSimulationApi
## Uhr, Tick-Reihenfolge, Übernahme eines Kurses, Halte und Weichenanforderung.
##
## Bis Phase 3 fährt nur der übernommene Kurs. Er wird beim Übernehmen an seinem ersten Halt eingesetzt.

const SIGHT_M := 900.0
## So weit vorher nimmt eine Weiche eine Anforderung an, so weit vorher stellt die Automatik.
const REQUEST_M := 150.0
const AUTO_M := 70.0
## Fenster um den Halteplatz, in dem ein Halt zählt: so weit davor und so weit darüber hinaus.
const STOP_EARLY_M := 12.0
const STOP_LATE_M := 3.0
## Angenommene Verzögerung beim Vorausschauen auf niedrigere Geschwindigkeiten.
const PLAN_MPS2 := 0.8

var _city: TvCityPackage
var _track: TvTrackApi
var _signals: TvSignalApi
var _vehicles: TvVehicleApi
var _timetable: TvTimetableApi
var _courses: Dictionary[StringName, int] = {}
var _date := ""
var _second := 0.0
var _tick := 0
var _player := -1
var _player_course := &""
var _command := TvDriveCommand.new()
var _rail := &"dry"
var _load := 0.0
var _auto := false
var _platforms := {}
## Weiche -> gewünschte Seite nach dem Fahrweg des Spielers.
var _wanted := {}
var _last_request := &""
var _length_m := 0.0
var _guidance: TvGuidance
var _limit := 0.0
var _limit_rise_at := INF
## Angesteuerter Halt: Kennung, Stelle auf der Wegzählung des Fahrzeugs, Türen waren dort offen.
var _target := &""
var _target_at := 0.0
var _served := &""
var _arrived := false
var _at_end := false


func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error:
	_city = city
	_track = track
	_signals = signals
	_vehicles = vehicles
	_timetable = timetable
	for row in city.rows("SELECT p.id, s.name, p.stop_segment, p.stop_at_m, p.travel FROM platform p JOIN stop s ON s.id = p.stop_id"):
		_platforms[StringName(row.id)] = row
	_signals.switch_trailed.connect(_on_trailed)
	return OK


func start(service_date: String, service_second: int) -> Error:
	_date = service_date
	_second = service_second
	_tick = 0
	for handle: int in _courses.values():
		_vehicles.despawn(handle)
	_courses.clear()
	release_control()
	return OK if not _timetable.open_day(service_date).is_empty() else ERR_DOES_NOT_EXIST


func tick() -> void:
	_tick += 1
	_second += TICK_S
	if _player >= 0:
		_request_switches()
		_vehicles.set_command(_player, _command)
	_signals.tick(TICK_S)
	_vehicles.tick(TICK_S)
	for course in _courses:
		var now := _vehicles.state(_courses[course])
		_signals.report_vehicle(course, now.front, now.occupied)
	if _player >= 0:
		_guide()


func snapshot() -> TvSnapshot:
	var picture := TvSnapshot.new()
	picture.tick = _tick
	picture.service_date = _date
	picture.service_second = _second
	picture.aspects = _signals.aspects()
	picture.switch_sides = _signals.switch_sides()
	picture.rail = _rail
	picture.guidance = _guidance
	for course in _courses:
		if _courses[course] == _player:
			picture.player = picture.vehicles.size()
		picture.vehicles.append(_vehicles.state(_courses[course]).copy())
	return picture


func take_control(course_id: StringName) -> int:
	var job := _timetable.duty(course_id, floori(_second))
	if job == null:
		return -1
	if not _courses.has(course_id):
		var handle := _place(course_id, job)
		if handle < 0:
			return -1
		_courses[course_id] = handle
	_player = _courses[course_id]
	_player_course = course_id
	_command = TvDriveCommand.new()
	_vehicles.set_load(_player, _load)
	_plan(job)
	_target = &""
	_served = &""
	_arrived = false
	_limit = 0.0
	_limit_rise_at = INF
	var now := _vehicles.state(_player)
	_length_m = 0.0
	for i in range(0, now.occupied.size(), 3):
		_length_m += now.occupied[i + 2] - now.occupied[i + 1]
	_signals.report_vehicle(course_id, now.front, now.occupied)
	_guide()
	return _player


## Setzt das Fahrzeug mit der Spitze an den ersten Halteplatz des Auftrags, in Richtung des Fahrwegs.
func _place(course_id: StringName, job: TvDuty) -> int:
	if not _platforms.has(job.next_platform_id) or job.route.is_empty():
		return -1
	var platform: Dictionary = _platforms[job.next_platform_id]
	var segment := _track.segment_index(platform.stop_segment)
	var forward: bool = platform.travel != "backward"
	for i in job.route.size():
		if job.route[i] == segment:
			forward = job.route_forward[i] == 1
			break
	var vehicle := &""
	for row in _city.rows("SELECT vehicle_id FROM course_vehicle WHERE course_id = ? ORDER BY seq LIMIT 1", [course_id]):
		vehicle = row.vehicle_id
	if vehicle == &"":
		var known := _city.vehicle_ids()
		if known.is_empty():
			return -1
		vehicle = known[0]
	return _vehicles.spawn(vehicle, course_id, TvTrackPosition.new(segment, platform.stop_at_m, forward))


## Aus der Segmentfolge des Fahrwegs folgt, wie jede Weiche auf dem Weg liegen muss.
func _plan(job: TvDuty) -> void:
	_wanted.clear()
	var follows := {}
	for i in job.route.size():
		follows.get_or_add(job.route[i], []).append(job.route[(i + 1) % job.route.size()])
	for row in _city.rows("SELECT w.id, w.tip_segment, b.side, b.segment_id FROM switch w JOIN switch_branch b ON b.switch_id = w.id"):
		if follows.get(_track.segment_index(row.tip_segment), []).has(_track.segment_index(row.segment_id)):
			_wanted[StringName(row.id)] = StringName(row.side)


func release_control() -> void:
	_player = -1
	_player_course = &""
	_guidance = null


func player_command(command: TvDriveCommand) -> void:
	_command = command


func set_conditions(rail: StringName, load_share: float) -> void:
	_rail = rail
	_load = load_share
	_vehicles.set_rail(rail)
	if _player >= 0:
		_vehicles.set_load(_player, load_share)


func set_auto_switches(enabled: bool) -> void:
	_auto = enabled


func _request_switches() -> void:
	var asked := _command.switch_request
	var edge := asked != &"" and asked != _last_request
	_last_request = asked
	var next := _guidance.switch_ahead if _guidance else null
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


## Sicht nach vorn, Halte und zulässige Geschwindigkeit für den Spieler.
func _guide() -> void:
	var now := _vehicles.state(_player)
	var ahead := _track.objects_ahead(now.front, SIGHT_M, _signals.switch_sides())
	var view := TvGuidance.new()
	var job := _timetable.duty(_player_course, floori(_second))
	view.destination = job.destination if job else ""
	_speed(now, ahead, view)
	_stops(now, ahead, view)
	for item in ahead:
		if item.kind == &"facing":
			view.switch_ahead = _signals.switch_view(item.id)
			view.switch_ahead.distance_m = item.distance_m
			view.switch_ahead.wanted = _wanted.get(item.id, &"")
			break
	var end := ahead.filter(func(item: TvTrackObject) -> bool: return item.kind == &"end")
	var blocked: bool = not end.is_empty() and end[0].distance_m < 0.01
	if blocked and not _at_end:
		message.emit(&"track_end", {})
	_at_end = blocked
	_guidance = view


## Eine höhere Geschwindigkeit gilt erst, wenn das ganze Fahrzeug den langsameren Abschnitt verlassen hat.
func _speed(now: TvVehicleState, ahead: Array[TvTrackObject], view: TvGuidance) -> void:
	var here := _track.speed_limit_kmh(now.front)
	if _limit == 0.0 or here <= _limit:
		_limit = here
		_limit_rise_at = INF
	elif _limit_rise_at == INF:
		_limit_rise_at = now.travelled_m + _length_m
	elif now.travelled_m >= _limit_rise_at:
		_limit = here
		_limit_rise_at = INF
	view.limit_kmh = _limit
	# Von mehreren niedrigeren Geschwindigkeiten zählt die, für die am frühesten gebremst werden muss.
	var lowest := INF
	for item in ahead:
		if item.kind == &"speed" and item.value < _limit:
			var now_at_most := sqrt((item.value / 3.6) ** 2 + 2.0 * PLAN_MPS2 * item.distance_m)
			if now_at_most < lowest:
				lowest = now_at_most
				view.next_limit_kmh = item.value
				view.next_limit_m = item.distance_m


func _stops(now: TvVehicleState, ahead: Array[TvTrackObject], view: TvGuidance) -> void:
	var next: TvTrackObject = null
	for item in ahead:
		if item.kind == &"stop" and not (item.id == _served and item.distance_m < STOP_EARLY_M + 3.0):
			next = item
			break
	var gap := _target_at - now.travelled_m
	if _target == &"" or gap > 0.5 or next != null and next.id == _target:
		if next == null:
			_target = &""
		else:
			_target = next.id
			_target_at = now.travelled_m + next.distance_m
	elif gap < -STOP_LATE_M - 5.0:
		if not _arrived:
			message.emit(&"stop_missed", {"name": _platforms[_target].name})
		_target = &""
		_arrived = false
		return
	if _target == &"":
		return
	gap = _target_at - now.travelled_m
	var inside := gap <= STOP_EARLY_M and gap >= -STOP_LATE_M
	view.stop_id = _target
	view.stop_name = _platforms[_target].name
	view.stop_m = gap
	view.at_stop = inside and now.speed_mps == 0.0
	if view.at_stop and now.door_opening > 0.5 and not _arrived:
		_arrived = true
		_timetable.report_call(_player_course, _target, floori(_second), false)
		message.emit(&"stop_arrival", {"name": view.stop_name, "offset_m": gap})
	elif _arrived and absf(now.speed_mps) > 0.5:
		_timetable.report_call(_player_course, _target, floori(_second), true)
		message.emit(&"stop_departure", {"name": view.stop_name})
		_served = _target
		_target = &""
		_arrived = false


func save_state() -> Dictionary:
	return {
		"date": _date, "second": _second, "tick": _tick, "rail": _rail, "load": _load, "player": _player_course, "courses": _courses.duplicate(),
		"stop": {"target": _target, "at": _target_at, "served": _served, "arrived": _arrived},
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
	_courses.clear()
	for course: String in state.courses:
		_courses[StringName(course)] = int(state.courses[course])
	release_control()
	if state.player != "":
		if take_control(StringName(state.player)) < 0:
			return ERR_INVALID_DATA
		_target = StringName(state.stop.target)
		_target_at = state.stop.at
		_served = StringName(state.stop.served)
		_arrived = state.stop.arrived
		_guide()
	return OK
