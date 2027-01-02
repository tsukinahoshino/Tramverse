extends TvVehicleApi
## Platzhalter: Punktmasse mit fester Beschleunigung und Bremse, ohne Fahrzeugdaten.

const RATE_MPS2 := 1.0
const LENGTH_M := 30.0

var _track: TvTrackApi
var _signals: TvSignalApi
var _states: Dictionary[int, TvVehicleState] = {}
var _commands: Dictionary[int, TvDriveCommand] = {}
var _next := 0


func setup(_city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi) -> Error:
	_track = track
	_signals = signals
	return OK


func spawn(vehicle_id: StringName, course_id: StringName, front: TvTrackPosition) -> int:
	var created := TvVehicleState.new()
	created.vehicle_id = vehicle_id
	created.course_id = course_id
	created.front = front
	_states[_next] = created
	_commands[_next] = TvDriveCommand.new()
	_next += 1
	return _next - 1


func despawn(handle: int) -> void:
	_states.erase(handle)
	_commands.erase(handle)


func set_command(handle: int, command: TvDriveCommand) -> void:
	_commands[handle] = command


func set_tier(handle: int, tier: int) -> void:
	_states[handle].tier = tier


func set_rail(_condition: StringName) -> void:
	pass


func set_frost(_on: bool) -> void:
	pass


func set_load(_handle: int, _share: float) -> void:
	pass


func set_rules(_handle: int, _rules: TvOperationRules) -> void:
	pass


func request_door(_handle: int, _door: int) -> void:
	pass


func set_faults(_handle: int, _faults: Array[TvFault]) -> void:
	pass


func strike(_handle: int, _change_mps: float, _impact_mps: float) -> void:
	pass


func neighbour(_handle: int) -> Array:
	return []


func set_flap(_handle: int, _rear: bool, _open: bool) -> void:
	pass


func couple(_handle: int) -> int:
	return -1


func uncouple(_handle: int, _course_id: StringName) -> int:
	return -1


func assign(handle: int, course_id: StringName) -> void:
	_states[handle].course_id = course_id


func tick(delta_s: float) -> void:
	for handle in _states:
		var now := _states[handle]
		var wanted := _commands[handle]
		now.acceleration_mps2 = RATE_MPS2 * (wanted.drive - wanted.brake)
		var before := now.speed_mps
		now.speed_mps = maxf(0.0, before + now.acceleration_mps2 * delta_s)
		now.front = _track.advance(now.front, (before + now.speed_mps) * 0.5 * delta_s, _signals.switch_sides())
		now.bogies = [now.front.segment, now.front.offset_m]
		now.occupied = [now.front.segment, maxf(0.0, now.front.offset_m - LENGTH_M), now.front.offset_m]


func state(handle: int) -> TvVehicleState:
	return _states.get(handle)


func create_cab(_handle: int, _end_index: int) -> TvCab:
	return null


func save_state() -> Dictionary:
	return {}


func load_state(_state: Dictionary) -> Error:
	return OK
