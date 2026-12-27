extends "res://addons/gut/test.gd"
## Totmann, Einzeltüren, Aufrüsten und Störungen auf dem erfundenen Testfeld.

const Field := preload("res://tests/unit/field.gd")
const Doors := preload("res://systems/vehicles/doors.gd")
const DAY := "2026-05-04"
const T := 1.0 / 60.0

var field: Field
var simulation: TvSimulationApi
var handle := -1
var command: TvDriveCommand
var messages: Array = []


func before_each() -> void:
	field = Field.new()
	simulation = field.systems.simulation
	messages = []
	simulation.message.connect(func(kind: StringName, data: Dictionary) -> void: messages.append([kind, data]))
	command = TvDriveCommand.new()


func _begin(rules: TvOperationRules, second := 36000, passengers := 0.0) -> void:
	assert_eq(simulation.start(DAY, second), OK)
	simulation.set_traffic(false, false, passengers)
	simulation.set_rules(rules)
	handle = simulation.take_control(&"frei/pt-ost")
	assert_gte(handle, 0)
	simulation.player_command(command)


func _run(seconds: float, until := Callable()) -> float:
	for i in roundi(seconds * 60.0):
		simulation.tick()
		if until.is_valid() and until.call():
			return i / 60.0
	return seconds


func _now() -> TvVehicleState:
	return field.systems.vehicles.state(handle)


func _faults(id: StringName, part := -1) -> void:
	var list: Array[TvFault] = [TvFault.new(id, part)]
	simulation.set_faults(list)


func _codes(kind: StringName) -> Array:
	return messages.filter(func(m: Array) -> bool: return m[0] == kind).map(func(m: Array) -> StringName: return m[1].get("code", m[1].get("id", &"")))


func test_deadman_warns_then_stops_from_any_speed() -> void:
	for kmh: float in [8.0, 25.0, 45.0]:
		_begin(TvOperationRules.new(&"hold"))
		command.deadman = true
		command.drive = 1.0
		_run(60.0, func() -> bool: return _now().speed_mps * 3.6 >= kmh)
		command.drive = 0.0
		command.deadman = false
		var warned := _run(1.0, func() -> bool: return _now().deadman_warning)
		assert_lt(warned, 0.1, "Warnton sofort bei %d km/h" % kmh)
		assert_false(_now().emergency_brake, "erst warnen, dann bremsen")
		var braked := _run(5.0, func() -> bool: return _now().deadman_braking)
		assert_almost_eq(braked, 2.5, 0.1)
		# Wieder zugreifen löst die Bremsung nicht, sie läuft bis zum Stand.
		command.deadman = true
		_run(20.0, func() -> bool: return _now().speed_mps == 0.0)
		assert_eq(_now().speed_mps, 0.0, "steht")
		_run(0.1)
		assert_false(_now().deadman_braking, "im Stand gelöst")
		command.drive = 0.5
		_run(4.0)
		assert_gt(_now().speed_mps, 0.5, "fährt wieder an")
		command.drive = 0.0
	assert_has(_codes(&"deadman"), &"release")
	assert_has(_codes(&"deadman"), &"brake")
	assert_has(simulation.trip_report().warnings, &"deadman")


func test_deadman_answered_in_time_does_not_brake() -> void:
	_begin(TvOperationRules.new(&"hold"))
	command.deadman = true
	command.drive = 0.6
	_run(6.0)
	command.deadman = false
	_run(1.5)
	command.deadman = true
	_run(3.0)
	assert_false(_now().emergency_brake)
	assert_gt(_now().speed_mps, 3.0)


func test_deadman_pulse_needs_a_new_press() -> void:
	_begin(TvOperationRules.new(&"pulse"))
	command.drive = 0.3
	command.deadman = true       # dauernd gedrückt zählt nur einmal
	_run(4.0)
	command.drive = 0.0
	var warned := _run(30.0, func() -> bool: return _now().deadman_warning)
	assert_between(warned, 15.0, 21.0)
	command.deadman = false
	_run(0.2)
	command.deadman = true
	_run(0.1)
	assert_false(_now().deadman_warning, "Antippen quittiert")


func test_single_doors_open_on_request_and_release_interlocks_traction() -> void:
	_begin(TvOperationRules.new(&"off", true), 8 * 3600, 2.0)
	command.doors_release = true
	_run(0.2)
	command.doors_release = false
	_run(6.0)
	assert_gt(_now().door_opening, 0.9, "Fahrgäste öffnen selbst")
	assert_gt(simulation.snapshot().guidance.on_board, 0)
	command.drive = 1.0
	_run(3.0)
	assert_eq(_now().speed_mps, 0.0, "keine Zugkraft mit Freigabe")
	command.drive = 0.0
	command.doors_close = true
	_run(0.2)
	command.doors_close = false
	_run(12.0, func() -> bool: return not _now().doors_open)
	assert_false(_now().doors_open, "Türschleife geschlossen")
	command.drive = 1.0
	_run(3.0)
	assert_gt(_now().speed_mps, 1.0)
	command.doors_release = true
	_run(1.0)
	assert_eq(_now().door_opening, 0.0, "in Fahrt keine Freigabe")


func test_single_doors_close_by_themselves() -> void:
	var doors := Doors.new(field.city.vehicle(&"vh-testbahn").doors)
	doors.single = true
	doors.step(true, false, false, true, true, true, T)
	doors.request(2)
	for i in 120:
		doors.step(false, false, false, true, true, true, T)
	assert_eq(Array(doors.opening), [0.0, 0.0, 1.0, 0.0], "nur die gewünschte Tür")
	for i in 600:
		doors.step(false, false, false, true, true, true, T)
	assert_eq(doors.widest(), 0.0, "schließt nach der Wartezeit")
	assert_false(doors.locked(), "bleibt freigegeben")
	doors.request(2)
	for i in 300:
		doors.request(2)
		doors.step(false, i == 100, false, true, true, true, T)
	assert_eq(doors.opening[2], 1.0, "die Lichtschranke hält sie offen")
	for i in 300:
		doors.step(false, false, false, true, true, true, T)
	assert_true(doors.locked())


func test_front_door_opens_alone() -> void:
	_begin(TvOperationRules.new(&"off", true))
	command.door_front = true
	_run(3.0)
	assert_eq(Array(_now().doors), [1.0, 0.0, 0.0, 0.0])
	command.door_front = false
	_run(0.2)
	command.door_front = true
	_run(4.0)
	assert_false(_now().doors_open)


func test_jammed_door_blocks_departure_until_it_is_locked_out() -> void:
	for single: bool in [false, true]:
		_begin(TvOperationRules.new(&"off", single), 8 * 3600, 2.0)
		_faults(&"door-jam", 1)
		command.doors_release = true
		_run(0.2)
		command.doors_release = false
		_run(20.0, func() -> bool: return _now().doors[1] >= 1.0)
		assert_eq(_now().doors[1], 1.0)
		command.doors_close = true
		_run(20.0)
		assert_true(_now().doors_open, "Türschleife bleibt offen")
		assert_has(_codes(&"fault"), &"door-jam")
		assert_true(simulation.act(&"bypass", 0))
		_run(3.0)
		assert_false(_now().doors_open, "abgesperrt geht es weiter")
		assert_true(_now().faults[0].bypassed)
		command.doors_close = false


func test_dirty_light_barrier_needs_several_tries() -> void:
	_begin(TvOperationRules.new())
	_faults(&"door-sensor", 0)
	command.doors_release = true
	_run(3.0)
	command.doors_release = false
	command.doors_close = true
	var took := _run(30.0, func() -> bool: return not _now().doors_open)
	assert_between(took, 5.0, 20.0)


func test_cold_car_needs_every_step() -> void:
	command.battery = false
	command.cab_key = false
	command.pantograph = false
	command.reverser = 0
	command.parking_brake = true
	command.bell = true
	command.headlight = true
	_begin(TvOperationRules.new(&"hold", true))
	_run(1.0)
	assert_eq(_now().battery_v, 0.0)
	assert_false(_now().bell or _now().headlight or _now().ready)
	command.deadman = true
	command.drive = 1.0
	for step: Array in [["battery", true], ["cab_key", true], ["reverser", 1], ["parking_brake", false], ["pantograph", true]]:
		command.set(step[0], step[1])
		_run(1.0)
		assert_eq(_now().speed_mps, 0.0, "steht noch nach %s" % step[0])
	assert_true(_now().bell and _now().headlight)
	_run(9.5)
	assert_true(_now().ready)
	assert_gt(_now().speed_mps, 1.0, "nach dem Hochlauf des Umrichters fährt er")


func test_weak_battery_runs_empty_without_pantograph() -> void:
	command.pantograph = false
	_begin(TvOperationRules.new())
	_faults(&"battery-weak")
	_run(2.0)
	assert_lt(_now().battery_v, 21.0)
	_run(80.0)
	assert_eq(_now().battery_v, 0.0, "leer")
	command.pantograph = true
	_run(10.0)
	assert_false(_now().ready, "ohne Batterie hilft auch der Stromabnehmer nicht")


## Fährt an, bremst, misst Zeit bis 30 km/h und Bremsweg.
func _measure(id: StringName, part := -1) -> Array:
	command = TvDriveCommand.new()
	_begin(TvOperationRules.new())
	if id != &"":
		_faults(id, part)
	command.drive = 1.0
	var up := _run(60.0, func() -> bool: return _now().speed_mps * 3.6 >= 30.0)
	command.drive = 0.0
	command.emergency_brake = true
	var from := _now().travelled_m
	_run(30.0, func() -> bool: return _now().speed_mps == 0.0)
	return [up, _now().travelled_m - from]


func test_faults_change_the_ride() -> void:
	var good := _measure(&"")
	var motor := _measure(&"motor-out", 0)
	var brake := _measure(&"brake-weak")
	assert_gt(motor[0], good[0] * 1.6, "mit einem Triebdrehgestell zieht er halb so stark")
	assert_gt(brake[1], good[1] * 1.02, "der Bremsweg wird länger")
	gut.p("gut %s, Motor %s, Bremse %s" % [good, motor, brake])


func test_worn_pantograph_and_broken_converter() -> void:
	_begin(TvOperationRules.new())
	_faults(&"pantograph-worn")
	command.drive = 0.7
	_run(30.0)
	assert_has(_codes(&"fault"), &"pantograph-worn")
	_faults(&"converter-out")
	command.drive = 0.0
	command.brake = 1.0
	_run(20.0)
	command.brake = 0.0
	command.drive = 1.0
	_run(4.0)
	assert_eq(_now().speed_mps, 0.0)
	var tries := 0
	while not _now().faults.is_empty() and tries < 20:
		simulation.act(&"bypass", 0)
		tries += 1
	_run(4.0)
	assert_gt(_now().speed_mps, 0.5, "nach dem Rücksetzen fährt er (%d Versuche)" % tries)


func test_deadman_fault_is_silent() -> void:
	_begin(TvOperationRules.new(&"hold"))
	_faults(&"deadman-out")
	command.deadman = true
	command.drive = 0.6
	_run(5.0)
	command.deadman = false
	_run(5.0)
	assert_false(_now().deadman_warning or _now().deadman_braking)


func test_clear_train_and_ramp() -> void:
	_begin(TvOperationRules.new(&"off", true), 8 * 3600, 2.0)
	command.doors_release = true
	_run(12.0)
	assert_gt(simulation.snapshot().guidance.on_board, 3)
	assert_true(simulation.act(&"clear_train"))
	_run(40.0, func() -> bool: return not _codes(&"cleared").is_empty())
	assert_false(_codes(&"cleared").is_empty())
	assert_false(simulation.act(&"ramp"), "ohne Anfrage keine Rampe")


func test_operation_state_survives_saving() -> void:
	_begin(TvOperationRules.new(&"hold", true), 8 * 3600, 1.0)
	_faults(&"door-jam", 2)
	command.doors_release = true
	_run(3.0)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(simulation.save_state()))
	var other: TvSimulationApi = Field.new().systems.simulation
	assert_eq(other.load_state(saved), OK)
	other.player_command(command)
	for i in 300:
		other.tick()
		simulation.tick()
	var a := simulation.snapshot().vehicles[0]
	var b := other.snapshot().vehicles[0]
	assert_eq(a.doors, b.doors)
	assert_eq(b.faults.size(), 1)
	assert_eq(b.faults[0].id, &"door-jam")


func test_departure_boards_show_cancelled_trips() -> void:
	assert_eq(simulation.start(DAY, 18000), OK)
	var boards := simulation.snapshot().departures
	assert_gt(boards.size(), 0)
	var trips := field.systems.timetable.trips()
	simulation.cancel_trips([trips[0].trip_id] as Array[StringName])
	var rows: Array = simulation.snapshot().departures[trips[0].platform_ids[0]]
	assert_true(rows[0][4], "Ausfall steht auf der Tafel")
	simulation.set_traffic(true, false, 0.0)
	_run(30.0)
	assert_false(simulation.snapshot().vehicles.any(func(v: TvVehicleState) -> bool: return v.course_id == trips[0].course_id), "fährt nicht")
