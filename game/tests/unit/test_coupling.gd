extends "res://addons/gut/test.gd"
## Kuppeln, Trennen und Umsteigen mit dem Erfurter Combino auf dem Testfeld.

const SOLO := &"vh-combino-classic-erfurt"
const PAIR := &"vh-combino-classic-doppel-erfurt"
const TICK := 1.0 / 60.0


## Das Testfeld kennt zusätzlich die beiden Wagen aus vehicles-src.
class City:
	extends TvCityPackage
	var extra := {}

	func vehicle(id: StringName) -> Dictionary:
		return extra[id] if extra.has(id) else super.vehicle(id)

	func vehicle_ids() -> PackedStringArray:
		return super.vehicle_ids() + PackedStringArray(extra.keys())


var city: City
var systems: TvComposition


func before_each() -> void:
	city = City.new()
	assert_eq(city.open("res://tests/data", ""), OK)
	for id: StringName in [SOLO, PAIR]:
		var file := ProjectSettings.globalize_path("res://").path_join("../vehicles-src/%s/vehicle.json" % String(id).trim_prefix("vh-"))
		city.extra[id] = JSON.parse_string(FileAccess.get_file_as_string(file))
	systems = TvComposition.new({&"map": load("res://systems/map/map_stub.gd"), &"rendering": load("res://systems/rendering/rendering_stub.gd")})
	assert_eq(systems.open(city, null), OK)


func _train() -> int:
	return systems.vehicles.spawn(PAIR, &"k1", TvTrackPosition.new(systems.track.segment_index(&"sg-s-1"), 60.0, true))


func _run(seconds: float) -> void:
	for i in int(seconds / TICK):
		systems.vehicles.tick(TICK)


func _command(drive: float, brake := 0.0, reverser := 1) -> TvDriveCommand:
	var out := TvDriveCommand.new()
	out.drive = drive
	out.brake = brake
	out.reverser = reverser
	return out


func test_train_starts_with_open_inner_flaps_only() -> void:
	var state := systems.vehicles.state(_train())
	assert_eq(state.units, 2)
	assert_eq(Array(state.flaps), [0.0, 1.0, 1.0, 0.0])
	var alone := systems.vehicles.state(systems.vehicles.spawn(SOLO, &"k2", TvTrackPosition.new(systems.track.segment_index(&"sg-n-1"), 40.0, true)))
	assert_eq(Array(alone.flaps), [0.0, 0.0])


func test_uncouple_leaves_both_cars_where_they_stood() -> void:
	var handle := _train()
	_run(1.0)
	var before := systems.vehicles.state(handle).frames.duplicate()
	var rear := systems.vehicles.uncouple(handle, &"hinten")
	assert_gt(rear, handle)
	var one := systems.vehicles.state(handle)
	var two := systems.vehicles.state(rear)
	assert_eq([one.vehicle_id, two.vehicle_id, one.course_id, two.course_id], [SOLO, SOLO, &"k1", &"hinten"])
	# Die Nase des hinteren Wagens: Im Zug beginnt sein Kasten an der Kuppelebene, allein einen halben Meter dahinter.
	var nose := Vector2(two.frames[0], two.frames[1])
	assert_almost_eq(nose.distance_to(Vector2(before[21], before[22])), 0.5, 0.01)
	assert_almost_eq(Vector2(one.frames[0], one.frames[1]).distance_to(Vector2(before[0], before[1])), 0.0, 0.01)
	assert_almost_eq(float(systems.vehicles.neighbour(handle)[2]), 1.0, 0.01, "ein Meter zwischen den Nasen")
	_run(2.2)
	assert_eq(Array(one.flaps) + Array(two.flaps), [1.0, 1.0, 1.0, 1.0].map(func(_v: float) -> float: return 0.0), "die Klappen schließen wieder")


func test_cars_couple_again_on_slow_contact() -> void:
	var handle := _train()
	_run(1.0)
	var rear := systems.vehicles.uncouple(handle, &"hinten")
	var parked := _command(0.0, 0.0, 0)
	parked.parking_brake = true
	systems.vehicles.set_command(rear, parked)
	systems.vehicles.set_command(handle, _command(0.5))
	_run(4.0)
	systems.vehicles.set_command(handle, _command(0.0, 1.0))
	_run(5.0)
	var found := systems.vehicles.neighbour(handle)
	assert_eq(found.slice(0, 2), [rear, false])
	assert_gt(float(found[2]), 3.0)
	assert_eq(systems.vehicles.couple(handle), -1, "zu weit weg")
	systems.vehicles.set_flap(handle, true, true)
	systems.vehicles.set_flap(rear, false, true)
	_run(2.2)
	var gone := -1
	for i in 60 * 60:
		var slow := systems.vehicles.state(handle).speed_mps > -0.7
		systems.vehicles.set_command(handle, _command(0.25 if slow else 0.0, 0.0, -1))
		systems.vehicles.tick(TICK)
		gone = systems.vehicles.couple(handle)
		if gone >= 0:
			break
	assert_eq(gone, rear, "die Kupplung rastet ein")
	assert_null(systems.vehicles.state(rear))
	var state := systems.vehicles.state(handle)
	assert_eq([state.vehicle_id, state.units, state.doors.size(), state.bogies.size()], [PAIR, 2, 8, 8])
	assert_eq(Array(state.flaps), [0.0, 1.0, 1.0, 0.0])
	# Gemeinsam weiter: Der hintere Wagen folgt, der Abstand der Kästen stimmt.
	systems.vehicles.set_command(handle, _command(0.0, 1.0))
	_run(4.0)
	systems.vehicles.set_command(handle, _command(0.5))
	_run(6.0)
	assert_gt(state.speed_mps if state.speed_mps > 0.0 else systems.vehicles.state(handle).speed_mps, 2.0)
	var f := systems.vehicles.state(handle).frames
	assert_almost_eq(Vector3(f[17], f[18], f[19]).distance_to(Vector3(f[21], f[22], f[23])), 0.0, 0.05, "an der Kuppelebene zusammen")


func test_too_fast_or_closed_flaps_do_not_couple() -> void:
	var handle := _train()
	_run(1.0)
	var rear := systems.vehicles.uncouple(handle, &"hinten")
	_run(2.2)
	assert_eq(systems.vehicles.couple(handle), -1, "geschlossene Klappen")
	systems.vehicles.set_flap(handle, true, true)
	_run(2.2)
	assert_eq(systems.vehicles.couple(handle), -1, "nur eine Klappe offen")
	systems.vehicles.set_flap(rear, false, true)
	_run(2.2)
	assert_eq(systems.vehicles.couple(handle), rear)


func test_saved_game_keeps_train_and_flaps() -> void:
	var handle := _train()
	_run(1.0)
	systems.vehicles.uncouple(handle, &"hinten")
	_run(1.0)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(systems.vehicles.save_state()))
	var flaps := Array(systems.vehicles.state(handle).flaps)
	assert_eq(systems.vehicles.load_state(saved), OK)
	for i in 2:
		assert_almost_eq(float(systems.vehicles.state(handle).flaps[i]), float(flaps[i]), 0.001)
	assert_between(float(flaps[1]), 0.3, 0.7)


func test_faults_go_with_their_car() -> void:
	var handle := _train()
	var list: Array[TvFault] = [TvFault.new(&"door-jam", 5), TvFault.new(&"door-sensor", 1)]
	systems.vehicles.set_faults(handle, list)
	_run(1.0)
	var rear := systems.vehicles.uncouple(handle, &"hinten")
	assert_eq(systems.vehicles.state(handle).faults.map(func(x: TvFault) -> Array: return [x.id, x.part]), [[&"door-sensor", 1]])
	assert_eq(systems.vehicles.state(rear).faults.map(func(x: TvFault) -> Array: return [x.id, x.part]), [[&"door-jam", 1]])


func test_service_uncouple_walk_and_couple() -> void:
	var sim := systems.simulation
	var day := ""
	for d in 400:
		day = Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string("2026-01-01") + d * 86400)
		if not systems.timetable.open_day(day).is_empty():
			break
	var trip: TvTrip = systems.timetable.trips()[0]
	assert_eq(sim.start(day, trip.start_s - 120), OK)
	sim.set_traffic(false, false, 0.0)
	var heard := []
	sim.message.connect(func(kind: StringName, data: Dictionary) -> void:
		if kind == &"coupling":
			heard.append(data.code))
	var handle := sim.take_control(trip.course_id, PAIR)
	assert_gt(handle, -1)
	var hold := _command(0.0)
	hold.parking_brake = true
	sim.player_command(hold)
	for i in 180:
		sim.tick()
	assert_eq(sim.snapshot().guidance.coupling, &"uncouple")
	assert_true(sim.act(&"couple"))
	assert_eq(sim.snapshot().vehicles.size(), 2)
	for i in 180:
		sim.tick()
	var view := sim.snapshot()
	assert_eq(view.guidance.coupling, &"prepare")
	assert_eq(view.guidance.walk, &"abgestellt-1")
	var front := view.vehicles[view.player].front
	assert_true(sim.act(&"change_car"))
	view = sim.snapshot()
	assert_ne(view.vehicles[view.player].front.offset_m, front.offset_m, "der Spieler sitzt jetzt im anderen Wagen")
	assert_eq(view.vehicles[view.player].course_id, trip.course_id)
	for i in 30:
		sim.tick()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(sim.save_state()))
	assert_eq(sim.load_state(saved), OK)
	sim.player_command(hold)
	for i in 30:
		sim.tick()
	assert_true(sim.act(&"couple"), "Klappen öffnen")
	for i in 180:
		sim.tick()
	assert_eq(sim.snapshot().vehicles.size(), 1, "bei einem Meter Abstand rasten die Köpfe sofort ein")
	assert_eq(sim.snapshot().vehicles[0].units, 2)
	assert_eq(heard, [&"uncoupled", &"changed", &"ready", &"coupled"])
