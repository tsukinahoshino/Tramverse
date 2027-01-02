extends TvVehicleApi
## Schienenfahrzeuge: verbindet Fahrdynamik, Fahrweg und Gelenkkinematik je Fahrzeug.

const Path := preload("res://systems/vehicles/vehicle_path.gd")
const Articulation := preload("res://systems/vehicles/articulation.gd")
const Dynamics := preload("res://systems/vehicles/drive_dynamics.gd")
const Ride := preload("res://systems/vehicles/ride.gd")
const CabView := preload("res://systems/vehicles/cab_view.gd")
const WireIce := preload("res://systems/vehicles/wire_ice.gd")


class Car:
	var profile: Dictionary
	var length_m: float
	var path: Path
	var joints: Articulation
	var dynamics: Dynamics
	var ride: Ride
	## Aufprall in diesem Tick, m/s.
	var impact := 0.0
	var damage := 0.0
	var command := TvDriveCommand.new()
	var state := TvVehicleState.new()
	## Spitze als Weg auf path.
	var front_m: float
	var tier := 0
	## Kuppeln: Kennung des einzelnen Wagens, Zahl der Wagen, Klappen und ihre Sollstellung von vorn nach hinten.
	var unit := &""
	var units := 0
	var flaps := PackedFloat64Array()
	var flaps_wanted := PackedByteArray()
	## Erster Stromabnehmer ab Vorderkante und der Abschnitt des Fahrdrahts, den er gerade berührt.
	var pantograph_m := 0.0
	var wire := Vector2i(-1, -1)


var _city: TvCityPackage
var _track: TvTrackApi
var _signals: TvSignalApi
var _cars: Dictionary[int, Car] = {}
var _next := 0
var _rail := &"dry"
var _nominal_v := 0.0
var _query := PackedFloat64Array()
var _spot := PackedFloat64Array([0.0, 0.0])
## Segmentpaare, zwischen denen eine Weiche liegt, kleinerer Index zuerst.
var _switches := {}
## Segment -> Meter, an denen ein Rad über eine Lücke der Schiene rollt: Herzstücke und Kreuzungen mit anderen Gleisen.
var _frogs := {}
var _ice := WireIce.new()
## Einzelner Wagen -> Profil des Zuges aus zwei davon.
var _pairs: Dictionary[StringName, StringName] = {}
var _coupler := TvCouplerSettings.load_or_default()

## Stoßzahl eines Aufpralls. Unter SOFT_MPS federn die Fahrzeuge nicht zurück. Annahmen.
const RESTITUTION := 0.1
## So weit hinter der Weiche wird das Herzstück gesucht.
const FROG_MAX_M := 45.0
const FROG_STEP_M := 0.5
const SOFT_MPS := 0.5
## Ab diesem Aufprall bleibt Schaden, so viel mehr macht den Wagen unbrauchbar. Annahmen.
const DAMAGE_FROM_MPS := 1.5
const DAMAGE_FULL_MPS := 9.0


func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi) -> Error:
	_city = city
	_track = track
	_signals = signals
	for row in city.rows("SELECT nominal_voltage_v FROM feeding_section WHERE nominal_voltage_v IS NOT NULL ORDER BY id LIMIT 1"):
		_nominal_v = row.nominal_voltage_v
	for row in city.rows("SELECT a.idx AS a, b.idx AS b FROM switch s JOIN segment a ON s.node_id IN (a.from_node, a.to_node) JOIN segment b ON s.node_id IN (b.from_node, b.to_node) WHERE a.idx < b.idx"):
		_switches[Vector2i(row.a, row.b)] = 1
	_find_frogs(city)
	_pairs.clear()
	for id in city.vehicle_ids():
		var coupling: Dictionary = city.vehicle(StringName(id)).get("coupling", {})
		if coupling.get("count", 0) == 2:
			_pairs[StringName(coupling.unit)] = StringName(id)
	return OK


## Das Herzstück liegt dort, wo sich die inneren Schienen zweier Zweige kreuzen: wo ihre Gleisachsen um die Spurweite auseinander sind.
## Die Stelle folgt also aus dem Gleisplan. An Gleiskreuzungen rollt jedes Rad über zwei Lücken, je eine Schiene des anderen Gleises.
func _find_frogs(city: TvCityPackage) -> void:
	var gauge := 1.435
	for row in city.rows("SELECT gauge_mm FROM track_info LIMIT 1"):
		gauge = row.gauge_mm / 1000.0
	var ends := {}
	for row in city.rows("SELECT b.switch_id, s.idx, b.segment_end FROM switch_branch b JOIN segment s ON s.id = b.segment_id ORDER BY b.switch_id, b.side"):
		ends.get_or_add(row.switch_id, []).append([row.idx, row.segment_end == "start"])
	var steps := int(FROG_MAX_M / FROG_STEP_M)
	for id: String in ends:
		var points := []
		for branch: Array in ends[id]:
			var query := PackedFloat64Array()
			var length := _track.segment_length_m(branch[0])
			for i in steps:
				var way := minf(i * FROG_STEP_M, length)
				query.append_array([branch[0], way if branch[1] else length - way])
			points.append([query, _track.sample(query), length])
		for a in points.size():
			for b in range(a + 1, points.size()):
				for i in range(1, steps):
					if i * FROG_STEP_M > minf(points[a][2], points[b][2]):
						break
					var k := i * TvTrackApi.SAMPLE_STRIDE
					if Vector2(points[a][1][k], points[a][1][k + 1]).distance_to(Vector2(points[b][1][k], points[b][1][k + 1])) >= gauge:
						for one: Array in [points[a], points[b]]:
							_frogs.get_or_add(int(one[0][i * 2]), []).append(one[0][i * 2 + 1])
						break
	for row in city.rows("SELECT s.idx, t.from_m, t.to_m FROM crossing c JOIN crossing_track t ON t.crossing_id = c.id JOIN segment s ON s.id = t.segment_id WHERE c.kind = 'tram'"):
		var middle: float = (row.from_m + row.to_m) / 2.0
		_frogs.get_or_add(int(row.idx), []).append_array([middle - gauge / 2.0, middle + gauge / 2.0])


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
	car.ride = Ride.new(profile)
	car.pantograph_m = profile.pantographs[0].offset_m.value if profile.get("pantographs", []) else car.length_m / 2.0
	var coupling: Dictionary = profile.get("coupling", {})
	if not coupling.is_empty():
		car.unit = StringName(coupling.unit)
		car.units = int(coupling.count)
		car.flaps.resize(car.units * 2)
		car.flaps_wanted.resize(car.units * 2)
		for i in range(1, car.flaps.size() - 1):       # ein Zug kommt mit offenen inneren Klappen aufs Gleis
			car.flaps[i] = 1.0
			car.flaps_wanted[i] = 1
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


## Frost: Am Fahrdraht liegt Eis.
func set_frost(on: bool) -> void:
	if on != _ice.on:
		_ice.on = on
		_ice.clear()


func set_load(handle: int, share: float) -> void:
	_cars[handle].dynamics.set_load(share)


func set_rules(handle: int, rules: TvOperationRules) -> void:
	_cars[handle].dynamics.set_rules(rules)


func request_door(handle: int, door: int) -> void:
	_cars[handle].dynamics.doors.request(door)


func set_faults(handle: int, faults: Array[TvFault]) -> void:
	_cars[handle].dynamics.set_faults(faults)


func strike(handle: int, change_mps: float, impact_mps: float) -> void:
	var car := _cars[handle]
	_strike(car, car.dynamics.speed + change_mps, impact_mps)


func tick(delta_s: float) -> void:
	_ice.tick(delta_s)
	for car: Car in _cars.values():
		for i in car.flaps.size():
			car.flaps[i] = move_toward(car.flaps[i], float(car.flaps_wanted[i]), delta_s / _coupler.flap_s)
		car.joints.stretch_m = move_toward(car.joints.stretch_m, 0.0, 0.2 * delta_s)
		_move(car, delta_s)
		_settle(car)
	_impacts()
	for car: Car in _cars.values():
		car.state.impact_mps = car.impact
		car.impact = 0.0       # Stöße zwischen zwei Ticks zählen zum nächsten


func _move(car: Car, delta: float) -> void:
	var pivots := car.joints.pivots(car.front_m)
	_query.resize(pivots.size() * 2)
	var ways := PackedFloat64Array()
	for i in pivots.size():
		ways.append(car.path.locate(pivots[i], _query, i * 2))
	var here := _track.sample(_query)
	var grade := PackedFloat64Array()
	var bend := PackedFloat64Array()
	var turn := PackedFloat64Array()
	for i in pivots.size():
		turn.append(here[i * TvTrackApi.SAMPLE_STRIDE + 5] * ways[i])
		grade.append(here[i * TvTrackApi.SAMPLE_STRIDE + 4] * 0.001 * ways[i])
		bend.append(absf(here[i * TvTrackApi.SAMPLE_STRIDE + 5]))
	_touch_wire(car)
	var wanted := car.front_m + car.dynamics.step(car.command, grade, bend, delta)
	if car.tier == 0:
		car.ride.step(car.dynamics.speed, car.dynamics.acceleration, _query, turn, car.joints.leans(), delta, _switches, _frogs)
		car.dynamics.derailed = car.ride.derailed
	var sides := _signals.switch_sides()
	var free := car.path.reach_front(wanted, sides) if wanted >= car.front_m else car.path.reach_rear(wanted - car.length_m, sides)
	if not free:      # Gleisende: Das Fahrzeug steht am letzten Meter.
		wanted = minf(wanted, car.path.front_m()) if wanted >= car.front_m else maxf(wanted, car.path.rear_m() + car.length_m)
		_strike(car, 0.0, absf(car.dynamics.speed))
	car.front_m = wanted


## Eis an der Stelle, die das Schleifstück gerade berührt.
func _touch_wire(car: Car) -> void:
	car.dynamics.wire_ice = 0.0
	if not _ice.on:
		return
	car.path.locate(car.front_m - car.pantograph_m, _spot, 0)
	var here := WireIce.cell(int(_spot[0]), _spot[1])
	if car.wire != here:
		if car.wire.x >= 0 and car.dynamics.lift >= 1.0:
			_ice.leave(car.wire, car.dynamics.warmth > 0.5)
		car.wire = here
	car.dynamics.wire_ice = _ice.at(int(_spot[0]), _spot[1])


func _strike(car: Car, speed: float, impact: float) -> void:
	car.ride.hit(speed - car.dynamics.speed, impact)
	car.dynamics.speed = speed
	car.dynamics.derailed = car.ride.derailed
	car.impact = maxf(car.impact, impact)
	car.damage = minf(1.0, car.damage + maxf(0.0, impact - DAMAGE_FROM_MPS) / DAMAGE_FULL_MPS)


## Zusammenstöße: Trifft ein Fahrzeugende auf ein anderes Fahrzeug, tauschen beide Impuls aus und drücken sich nicht ineinander.
## Gilt auf demselben Gleis. Kreuzende Gleise sind verschiedene Segmente, dort gibt es keinen Aufprall.
func _impacts() -> void:
	for car: Car in _cars.values():
		var going := signf(car.dynamics.speed)
		if going == 0.0:
			continue
		var way := car.path.locate(car.front_m if going > 0.0 else car.front_m - car.length_m, _spot, 0) * going
		for other: Car in _cars.values():
			if other == car or car.tier > 0 and other.tier > 0:
				continue
			var depth := _overlap(other.state.occupied, way)
			if depth < 0.0:
				continue
			# Alles in Fahrtrichtung des auffahrenden Fahrzeugs gerechnet.
			var side := other.path.facing_on(int(_spot[0])) * way
			var mine := absf(car.dynamics.speed)
			var theirs := other.dynamics.speed * side
			var closing := mine - theirs
			if closing > 0.0:
				var total := car.dynamics.mass_kg + other.dynamics.mass_kg
				var push := closing * (1.0 + (RESTITUTION if closing > SOFT_MPS else 0.0)) / total
				_strike(car, (mine - push * other.dynamics.mass_kg) * going, closing)
				_strike(other, (theirs + push * car.dynamics.mass_kg) * side, closing)
			var back := car.front_m - depth * going
			var sides := _signals.switch_sides()
			if depth < 0.5 and car.path.reach_rear(back - car.length_m, sides) and car.path.reach_front(back, sides):
				car.front_m = back
				_settle(car)
			break


## Wie tief die Stelle _spot in belegtem Gleis steckt, gemessen gegen die Fahrtrichtung way. Negativ: gar nicht.
func _overlap(occupied: PackedFloat64Array, way: float) -> float:
	for i in range(0, occupied.size(), 3):
		if occupied[i] == _spot[0] and _spot[1] > occupied[i + 1] and _spot[1] < occupied[i + 2]:
			return _spot[1] - occupied[i + 1] if way > 0.0 else occupied[i + 2] - _spot[1]
	return -1.0


## Kinematik rechnen und den Zustand für alle anderen Systeme füllen.
func _settle(car: Car) -> void:
	var state := car.state
	var d := car.dynamics
	# Weit entfernte Bahnen werden nicht gezeichnet; ihre Wagenlagen bleiben stehen, bis sie wieder nah sind.
	if car.tier == 0 or state.frames.is_empty():
		state.frames = car.joints.solve(car.path, car.front_m)
	car.path.trim(car.front_m - car.length_m - maxf(car.joints.stretch_m, 0.0), car.front_m)
	state.front = car.path.position(car.front_m)
	var pivots := car.joints.pivots(car.front_m)
	state.bogies.resize(pivots.size() * 2)
	for i in pivots.size():
		car.path.locate(pivots[i], state.bogies, i * 2)
	state.occupied = car.path.spans(car.front_m - car.length_m, car.front_m)
	state.sway = car.ride.sway
	state.lateral_mps2 = car.ride.lateral_mps2
	state.knocks = car.ride.knocks
	state.knock_force = car.ride.force
	state.unloading = car.ride.unloading
	state.derailed = car.ride.derailed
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
	state.doors = d.doors.opening.duplicate()
	state.doors_closing = d.doors.moving_shut()
	state.door_lights = d.doors.lights(d.powered)
	state.battery_v = d.battery_v
	state.ready = d.ready
	state.deadman_warning = d.deadman_warning
	state.deadman_braking = d.deadman_braking
	state.faults = d.faults.list
	state.damage = car.damage
	state.wheel_slip = d.slipping
	state.reverser = d.reverser
	state.stop_brake = d.stop_brake
	state.parking_brake = d.parking_engaged
	state.emergency_brake = d.emergency
	state.sanding = d.sanding
	state.travelled_m = d.travelled
	state.mass_kg = d.mass_kg
	state.bell = car.command.bell and d.powered and not d.faults.has(&"bell-out")
	state.indicator_left = (car.command.indicator_left or car.command.hazard) and d.powered and not d.faults.has(&"indicator-out", 0)
	state.indicator_right = (car.command.indicator_right or car.command.hazard) and d.powered and not d.faults.has(&"indicator-out", 1)
	state.headlight = car.command.headlight and d.powered
	state.interior_light = car.command.interior_light and d.powered
	state.wiper = car.command.wiper and d.powered and not d.faults.has(&"wiper-out")
	state.pantograph = car.command.pantograph
	state.pantograph_lift = maxf(d.lift, 0.0)
	state.wire_contact = d.contact
	state.wire_frozen = _ice.on
	state.wire_ice = d.wire_ice
	state.deicing = car.command.deicing and d.powered
	state.deicing_warmth = d.warmth
	state.units = car.units
	state.flaps = car.flaps.duplicate()
	state.tier = car.tier


# --- Kuppeln ---------------------------------------------------------------------------------------------------------------

func neighbour(handle: int) -> Array:
	var car: Car = _cars.get(handle)
	if car == null or car.units != 1 or not _pairs.has(car.unit):
		return []
	var way := _around(car)
	var best := []
	for key in _cars:
		var other := _cars[key]
		if other == car or other.units != 1 or other.unit != car.unit or other.dynamics.speed != 0.0 or other.dynamics.derailed:
			continue
		var ahead: float = way.way_of(other.path.position(other.front_m - other.length_m)) - car.front_m
		var behind: float = car.front_m - car.length_m - way.way_of(other.path.position(other.front_m))
		for found: Array in [[key, true, ahead], [key, false, behind]]:
			if found[2] >= 0.0 and found[2] <= _coupler.prepare_m and (best.is_empty() or found[2] < best[2]):
				best = found
	return best


## Fahrweg des Wagens, nach beiden Seiten so weit verlängert, wie ein Nachbar stehen darf.
func _around(car: Car) -> Path:
	var way: Path = car.path.copy()
	var sides := _signals.switch_sides()
	way.reach_front(car.front_m + _coupler.prepare_m, sides)
	way.reach_rear(car.front_m - car.length_m - _coupler.prepare_m, sides)
	return way


func set_flap(handle: int, rear: bool, open: bool) -> void:
	var car := _cars[handle]
	if car.units > 0:
		car.flaps_wanted[car.flaps_wanted.size() - 1 if rear else 0] = int(open)


func couple(handle: int) -> int:
	var found := neighbour(handle)
	if found.is_empty():
		return -1
	var car := _cars[handle]
	var other := _cars[found[0]]
	var lead: Car = other if found[1] else car
	var tail: Car = car if found[1] else other
	var profile := _city.vehicle(_pairs[car.unit])
	var close: float = profile.length_m.value - lead.length_m - tail.length_m       # Lücke, bei der sich die Köpfe berühren
	if found[2] > close + 0.01 or absf(car.dynamics.speed) > _coupler.contact_mps or lead.flaps[1] < 1.0 or tail.flaps[0] < 1.0:
		return -1
	# Der Fahrweg des Zuges: vorn der des ersten Wagens, hinten der des zweiten.
	var way := _around(car)
	var path: Path = lead.path.copy()
	if lead == other:
		if not path.join_rear(way):
			return -1
	else:
		path = way
		path.trim(car.front_m - car.length_m - found[2] - 0.001, car.front_m)
		if not path.join_rear(tail.path):
			return -1
	var train := _build(profile)
	train.path = path
	train.front_m = lead.front_m
	train.joints.stretch_m = found[2] - close
	var moving := car.dynamics.speed * car.dynamics.mass_kg / (car.dynamics.mass_kg + other.dynamics.mass_kg)
	var mixed := _merged(car.dynamics.save(), lead.dynamics.save(), tail.dynamics.save(), lead)
	mixed.speed = moving
	if lead == other:
		mixed.travelled += found[2] + lead.length_m
	train.dynamics.restore(mixed)
	train.ride.hit(moving - car.dynamics.speed, 0.0)
	train.damage = maxf(car.damage, other.damage)
	train.flaps[0] = lead.flaps[0]
	train.flaps[3] = tail.flaps[1]
	train.command = car.command
	train.state.vehicle_id = _pairs[car.unit]
	train.state.course_id = car.state.course_id
	_cars[handle] = train
	_cars.erase(found[0])
	_settle(train)
	return found[0]


## Zustand des Zuges: Schalter und Batterie vom Wagen mit Fahrer (base), Türen, Drehgestelle und Störungen der Reihe nach von beiden.
func _merged(base: Dictionary, lead: Dictionary, tail: Dictionary, first: Car) -> Dictionary:
	var out := base.duplicate(true)
	for key: String in ["brake_e", "brake_f", "guard"]:
		out[key] = lead[key] + tail[key]
	for key: String in ["opening", "open", "stay", "warn", "tries", "used"]:
		out.doors[key] = lead.doors[key] + tail.doors[key]
	out.load = (lead.load + tail.load) / 2.0
	out.lift = minf(lead.lift, tail.lift)
	out.parking = lead.parking + tail.parking
	out.faults = lead.faults.duplicate(true)
	for fault: Dictionary in tail.faults:
		var moved := fault.duplicate()
		moved.part = _shifted(StringName(fault.id), int(fault.part), first.profile, 1)
		if moved.part >= 0 and moved.part != int(fault.part) or not out.faults.any(func(f: Dictionary) -> bool: return f.id == fault.id):
			out.faults.append(moved)
	return out


## Nummer des Bauteils nach dem Kuppeln (way 1) oder Trennen (way -1). Türen und Drehgestelle zählen durch den ganzen Zug.
static func _shifted(id: StringName, part: int, unit: Dictionary, way: int) -> int:
	if id == &"door-jam" or id == &"door-sensor":
		return part + way * unit.doors.size()
	return part + way * unit.bogies.size() if id == &"motor-out" else part


func uncouple(handle: int, course_id: StringName) -> int:
	var train: Car = _cars.get(handle)
	if train == null or train.units != 2 or train.dynamics.speed != 0.0 or train.dynamics.derailed or not train.dynamics.doors_locked():
		return -1
	var profile := _city.vehicle(train.unit)
	if profile.is_empty():
		return -1
	var whole := train.dynamics.save()
	var made: Array[Car] = []
	for k in 2:
		var car := _build(profile)
		car.path = train.path.copy()
		car.front_m = train.front_m - k * (train.length_m - car.length_m + train.joints.stretch_m)
		car.dynamics.restore(_part_of(whole, k, profile))
		car.damage = train.damage
		car.command = train.command
		car.state.vehicle_id = train.unit
		car.state.course_id = train.state.course_id if k == 0 else course_id
		# Erst verschwindet die Kupplung, dann schließt die Klappe.
		car.flaps = train.flaps.slice(k * 2, k * 2 + 2)
		car.flaps_wanted[1 if k == 0 else 0] = 0
		car.flaps_wanted[k] = train.flaps_wanted[k * 3]
		made.append(car)
	_cars[handle] = made[0]
	_cars[_next] = made[1]
	_next += 1
	for car in made:
		_settle(car)
	return _next - 1


func _part_of(whole: Dictionary, k: int, unit: Dictionary) -> Dictionary:
	var out := whole.duplicate(true)
	var bogies: int = unit.bogies.size()
	var doors: int = unit.doors.size()
	for key: String in ["brake_e", "brake_f", "guard"]:
		out[key] = whole[key].slice(k * bogies, (k + 1) * bogies)
	for key: String in ["opening", "open", "stay", "warn", "tries", "used"]:
		out.doors[key] = whole.doors[key].slice(k * doors, (k + 1) * doors)
	out.parking = whole.parking / 2.0
	out.faults = []
	for fault: Dictionary in whole.faults:
		var id := StringName(fault.id)
		var count := doors if id == &"door-jam" or id == &"door-sensor" else bogies if id == &"motor-out" else 0
		if count > 0 and int(fault.part) / count != k or count == 0 and k == 1:       # was den ganzen Zug betraf, bleibt beim vorderen Wagen
			continue
		var moved := fault.duplicate()
		if k == 1:
			moved.part = _shifted(id, int(fault.part), unit, -1)
		out.faults.append(moved)
	return out


func assign(handle: int, course_id: StringName) -> void:
	_cars[handle].state.course_id = course_id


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
		out[str(handle)] = {"vehicle": car.state.vehicle_id, "course": car.state.course_id, "front_m": car.front_m, "path": car.path.save(), "dynamics": car.dynamics.save(), "ride": car.ride.save(), "damage": car.damage,
			"flaps": Array(car.flaps), "flaps_wanted": Array(car.flaps_wanted), "stretch": car.joints.stretch_m}
	return {"next": _next, "rail": _rail, "ice": _ice.save(), "cars": out}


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
		car.ride.restore(saved.get("ride", {}))
		car.front_m = saved.front_m
		car.damage = saved.get("damage", 0.0)
		car.joints.stretch_m = saved.get("stretch", 0.0)
		if saved.get("flaps", []).size() == car.flaps.size():
			car.flaps = PackedFloat64Array(saved.flaps)
			car.flaps_wanted = PackedByteArray(saved.flaps_wanted)
		car.state.vehicle_id = saved.vehicle
		car.state.course_id = saved.course
		cars[key.to_int()] = car
	_cars = cars
	_next = int(state_in.next)
	set_rail(StringName(state_in.rail))
	_ice.restore(state_in.get("ice", {}))
	for car: Car in _cars.values():
		_settle(car)
	return OK
