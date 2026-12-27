extends TvSimulationApi
## Platzhalter mit der verbindlichen Tick-Reihenfolge. Hält jeden Kurs am Tempolimit.

var _track: TvTrackApi
var _signals: TvSignalApi
var _vehicles: TvVehicleApi
var _timetable: TvTimetableApi
var _courses: Dictionary[StringName, int] = {}
var _date := ""
var _second := 0.0
var _tick := 0
var _player := -1
var _player_command := TvDriveCommand.new()


func setup(_city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error:
	_track = track
	_signals = signals
	_vehicles = vehicles
	_timetable = timetable
	return OK


func start(service_date: String, service_second: int) -> Error:
	_date = service_date
	_second = service_second
	for course in _timetable.open_day(service_date):
		_courses[course] = _vehicles.spawn(&"vh-stub", course, TvTrackPosition.new())
	return OK


func tick() -> void:
	_tick += 1
	_second += TICK_S
	for course in _courses:
		if _timetable.duty(course, floori(_second)) != null:
			_drive(_courses[course])
	_signals.tick(TICK_S)
	_vehicles.tick(TICK_S)
	for course in _courses:
		var now := _vehicles.state(_courses[course])
		_signals.report_vehicle(course, now.front, now.occupied)


func _drive(handle: int) -> void:
	if handle == _player:
		_vehicles.set_command(handle, _player_command)
		return
	var now := _vehicles.state(handle)
	var command := TvDriveCommand.new()
	command.drive = 1.0 if now.speed_mps * 3.6 < _track.speed_limit_kmh(now.front) else 0.0
	_vehicles.set_command(handle, command)


func snapshot() -> TvSnapshot:
	var picture := TvSnapshot.new()
	picture.tick = _tick
	picture.service_date = _date
	picture.service_second = _second
	picture.aspects = _signals.aspects()
	picture.switch_sides = _signals.switch_sides()
	for course in _courses:
		if _courses[course] == _player:
			picture.player = picture.vehicles.size()
		picture.vehicles.append(_vehicles.state(_courses[course]).copy())
	return picture


func take_control(course_id: StringName, _vehicle_id := &"") -> int:
	_player = _courses.get(course_id, -1)
	return _player


func release_control() -> void:
	_player = -1


func player_command(command: TvDriveCommand) -> void:
	_player_command = command


func set_conditions(_rail: StringName, _load_share: float) -> void:
	pass


func change_route(_trip_id: StringName, _only_check := false) -> bool:
	return false


func set_priority_radio(_enabled: bool) -> void:
	pass


func set_auto_switches(_enabled: bool) -> void:
	pass


func set_weather(_weather: StringName) -> void:
	pass


func set_traffic(_trams: bool, _road: bool, _passengers: float) -> void:
	pass


func set_focus(_east: float, _north: float) -> void:
	pass


func set_rules(_rules: TvOperationRules) -> void:
	pass


func set_faults(_faults: Array[TvFault]) -> void:
	pass


func act(_action: StringName, _value := 0) -> bool:
	return false


func cancel_trips(_trip_ids: Array[StringName]) -> void:
	pass


func set_hazards(_level: float) -> void:
	pass


func trip_report() -> Dictionary:
	return {}


func save_state() -> Dictionary:
	return {
		"date": _date, "second": _second, "tick": _tick,
		"signals": _signals.save_state(), "vehicles": _vehicles.save_state(), "timetable": _timetable.save_state(),
	}


func load_state(state: Dictionary) -> Error:
	_date = state.date
	_second = state.second
	_tick = state.tick
	for part: Array in [[_signals, state.signals], [_vehicles, state.vehicles], [_timetable, state.timetable]]:
		var error: Error = part[0].load_state(part[1])
		if error != OK:
			return error
	return OK
