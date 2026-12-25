extends TvVehicleApi
## Schienenfahrzeuge: verbindet Fahrdynamik, Fahrweg und Gelenkkinematik je Fahrzeug.

const Path := preload("res://systems/vehicles/vehicle_path.gd")
const Articulation := preload("res://systems/vehicles/articulation.gd")
const Dynamics := preload("res://systems/vehicles/drive_dynamics.gd")
const CabView := preload("res://systems/vehicles/cab_view.gd")


class Car:
	var profile: Dictionary
	var length_m: float
	var path: Path
	var joints: Articulation
	var dynamics: Dynamics
	var command := TvDriveCommand.new()
	var state := TvVehicleState.new()
	## Spitze als Weg auf path.
	var front_m: float
	var tier := 0


var _city: TvCityPackage
var _track: TvTrackApi
var _signals: TvSignalApi
var _cars: Dictionary[int, Car] = {}
var _next := 0
var _rail := &"dry"
var _nominal_v := 0.0
var _query := PackedFloat64Array()


func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi) -> Error:
	_city = city
	_track = track
	_signals = signals
	for row in city.rows("SELECT nominal_voltage_v FROM feeding_section WHERE nominal_voltage_v IS NOT NULL ORDER BY id LIMIT 1"):
		_nominal_v = row.nominal_voltage_v
	return OK


func spawn(vehicle_id: StringName, course_id: StringName, front: TvTrackPosition) -> int:
	var profile := _city.vehicle(vehicle_id)
	if profile.is_empty():
		return -1
	var car := _build(profile)
	car.path = Path.new(_track, front)
	if not car.path.reach_rear(-car.length_m, _signals.switch_sides()):
		return -1     # hinter der Spitze ist nicht genug Gleis
	car.state.vehicle_id = vehicle_id
	car.state.course_id = course_id
	_cars[_next] = car
	_settle(car)
	_next += 1
	return _next - 1


func _build(profile: Dictionary) -> Car:
	var car := Car.new()
	car.profile = profile
	car.length_m = profile.length_m.value
	car.joints = Articulation.new(profile, _track)
	car.dynamics = Dynamics.new(profile, _nominal_v)
	car.dynamics.rail = _rail
	return car


func despawn(handle: int) -> void:
	_cars.erase(handle)


func set_command(handle: int, command: TvDriveCommand) -> void:
	_cars[handle].command = command


## Stufe 1: weit entfernte KI-Bahnen fahren mit voller Dynamik, rechnen aber keine Wagenlagen.
func set_tier(handle: int, tier: int) -> void:
	_cars[handle].tier = tier


func set_rail(condition: StringName) -> void:
	_rail = condition
	for car: Car in _cars.values():
		car.dynamics.rail = condition


func set_load(handle: int, share: float) -> void:
	_cars[handle].dynamics.set_load(share)


func tick(delta_s: float) -> void:
	for car: Car in _cars.values():
		_move(car, delta_s)
		_settle(car)


func _move(car: Car, delta: float) -> void:
	var pivots := car.joints.pivots(car.front_m)
	_query.resize(pivots.size() * 2)
	var ways := PackedFloat64Array()
	for i in pivots.size():
		ways.append(car.path.locate(pivots[i], _query, i * 2))
	var here := _track.sample(_query)
	var grade := PackedFloat64Array()
	var bend := PackedFloat64Array()
	for i in pivots.size():
		grade.append(here[i * TvTrackApi.SAMPLE_STRIDE + 4] * 0.001 * ways[i])
		bend.append(absf(here[i * TvTrackApi.SAMPLE_STRIDE + 5]))
	var wanted := car.front_m + car.dynamics.step(car.command, grade, bend, delta)
	var sides := _signals.switch_sides()
	var free := car.path.reach_front(wanted, sides) if wanted >= car.front_m else car.path.reach_rear(wanted - car.length_m, sides)
	if not free:      # Gleisende: Das Fahrzeug steht am letzten Meter.
		wanted = minf(wanted, car.path.front_m()) if wanted >= car.front_m else maxf(wanted, car.path.rear_m() + car.length_m)
		car.dynamics.speed = 0.0
	car.front_m = wanted


## Kinematik rechnen und den Zustand für alle anderen Systeme füllen.
func _settle(car: Car) -> void:
	var state := car.state
	var d := car.dynamics
	# Weit entfernte Bahnen werden nicht gezeichnet; ihre Wagenlagen bleiben stehen, bis sie wieder nah sind.
	if car.tier == 0 or state.frames.is_empty():
		state.frames = car.joints.solve(car.path, car.front_m)
	car.path.trim(car.front_m - car.length_m, car.front_m)
	state.front = car.path.position(car.front_m)
	var pivots := car.joints.pivots(car.front_m)
	state.bogies.resize(pivots.size() * 2)
	for i in pivots.size():
		car.path.locate(pivots[i], state.bogies, i * 2)
	state.occupied = car.path.spans(car.front_m - car.length_m, car.front_m)
	state.speed_mps = d.speed
	state.acceleration_mps2 = d.acceleration
	state.traction_n = d.traction
	state.brake_electric_n = d.electric
	state.brake_friction_n = d.friction
	state.brake_magnetic_n = d.magnetic
	state.brake_parking_n = d.parking
	state.brake_n = d.electric + d.friction + d.magnetic + d.parking
	state.line_voltage_v = d.line_voltage
	state.line_current_a = d.line_current
	state.doors_open = not d.doors_locked()
	state.doors_released = d.doors_released
	state.door_opening = d.door_opening
	state.wheel_slip = d.slipping
	state.reverser = d.reverser
	state.stop_brake = d.stop_brake
	state.parking_brake = d.parking_engaged
	state.emergency_brake = d.emergency
	state.sanding = d.sanding
	state.travelled_m = d.travelled
	state.mass_kg = d.mass_kg
	state.bell = car.command.bell
	state.indicator_left = car.command.indicator_left or car.command.hazard
	state.indicator_right = car.command.indicator_right or car.command.hazard
	state.headlight = car.command.headlight
	state.wiper = car.command.wiper
	state.pantograph = car.command.pantograph
	state.tier = car.tier


func state(handle: int) -> TvVehicleState:
	return _cars[handle].state if _cars.has(handle) else null


func create_cab(handle: int, end_index: int) -> TvCab:
	if not _cars.has(handle) or end_index >= _cars[handle].profile.cabs.size():
		return null
	var profile := _city.cab(_cars[handle].profile.cabs[end_index].cab_id)
	if profile.is_empty():
		return null
	var cab := CabView.new()
	cab.build(profile, _cars[handle].profile, _city.asset_root)
	return cab


func save_state() -> Dictionary:
	var out := {}
	for handle in _cars:
		var car := _cars[handle]
		out[str(handle)] = {"vehicle": car.state.vehicle_id, "course": car.state.course_id, "front_m": car.front_m, "path": car.path.save(), "dynamics": car.dynamics.save()}
	return {"next": _next, "rail": _rail, "cars": out}


func load_state(state_in: Dictionary) -> Error:
	var cars: Dictionary[int, Car] = {}
	for key: String in state_in.cars:
		var saved: Dictionary = state_in.cars[key]
		var profile := _city.vehicle(saved.vehicle)
		if profile.is_empty():
			return ERR_INVALID_DATA
		var car := _build(profile)
		car.path = Path.new(_track, TvTrackPosition.new())
		if car.path.restore(saved.path) != OK:
			return ERR_INVALID_DATA
		car.dynamics.restore(saved.dynamics)
		car.front_m = saved.front_m
		car.state.vehicle_id = saved.vehicle
		car.state.course_id = saved.course
		cars[key.to_int()] = car
	_cars = cars
	_next = int(state_in.next)
	set_rail(StringName(state_in.rail))
	for car: Car in _cars.values():
		_settle(car)
	return OK
