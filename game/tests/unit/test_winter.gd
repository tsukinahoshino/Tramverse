extends GutTest
## Türleuchten, Stromabnehmer, Eis am Fahrdraht und Enteisung.

const Doors := preload("res://systems/vehicles/doors.gd")
const Dynamics := preload("res://systems/vehicles/drive_dynamics.gd")
const WireIce := preload("res://systems/vehicles/wire_ice.gd")
const STEP := 1.0 / 60.0

var _flat := PackedFloat64Array()


func _doors(single: bool) -> Doors:
	var out := Doors.new([1, 2, 3].map(func(i: int) -> Dictionary: return {"side": "right", "offset_m": {"value": float(i)}}))
	out.single = single
	return out


func _step(doors: Doors, seconds: float, release := false, close := false) -> void:
	for i in roundi(seconds / STEP):
		doors.step(release, close, false, true, true, true, STEP)


func test_door_lights_show_only_used_doors_red() -> void:
	var doors := _doors(true)
	assert_eq(doors.lights(true), PackedByteArray([0, 0, 0]), "Ohne Freigabe dunkel")
	_step(doors, 0.1, true)
	assert_eq(doors.lights(true), PackedByteArray([1, 1, 1]), "Freigegeben: alle grün")
	doors.request(1)
	_step(doors, 2.0)
	assert_eq(doors.opening[1], 1.0)
	assert_eq(doors.opening[0], 0.0, "Nur die gedrückte Tür geht auf")
	_step(doors, 0.1, false, true)
	_step(doors, 1.5)
	assert_eq(doors.lights(true), PackedByteArray([0, 2, 0]), "Schließt: nur die offene blinkt")
	_step(doors, 5.0)
	assert_true(doors.locked())
	assert_eq(doors.lights(true), PackedByteArray([0, 3, 0]), "Rot nur an der Tür, die offen war")
	assert_eq(doors.lights(false), PackedByteArray([0, 0, 0]), "Ohne Strom dunkel")
	var other := _doors(true)
	other.restore(JSON.parse_string(JSON.stringify(doors.save())))
	assert_eq(other.lights(true), doors.lights(true), "Der Spielstand behält die Leuchten")


func test_all_doors_open_together_when_chosen() -> void:
	var doors := _doors(false)
	_step(doors, 0.1, true)
	_step(doors, 2.0)
	assert_eq(Array(doors.opening), [1.0, 1.0, 1.0])
	_step(doors, 0.1, false, true)
	assert_eq(doors.lights(true), PackedByteArray([2, 2, 2]))
	_step(doors, 5.0)
	assert_eq(doors.lights(true), PackedByteArray([3, 3, 3]))


func _car() -> Dynamics:
	var file := FileAccess.open("res://tests/data/vehicles/vh-testbahn.json", FileAccess.READ)
	var profile: Dictionary = JSON.parse_string(file.get_as_text())
	_flat.resize(profile.bogies.size())
	return Dynamics.new(profile, 750.0)


func _run(car: Dynamics, command: TvDriveCommand, seconds: float) -> int:
	var dark := 0
	for i in roundi(seconds / STEP):
		car.step(command, _flat, _flat, STEP)
		dark += int(car.line_voltage == 0.0)
	return dark


func test_pantograph_needs_time_to_rise() -> void:
	var car := _car()
	var command := TvDriveCommand.new()
	_run(car, command, 0.1)
	assert_eq(car.lift, 1.0, "Beim Einsetzen liegt der Stromabnehmer schon an")
	command.pantograph = false
	_run(car, command, 1.0)
	assert_between(car.lift, 0.5, 0.9)
	assert_eq(car.line_voltage, 0.0, "Schon beim Absenken fließt kein Strom")
	_run(car, command, 4.0)
	assert_eq(car.lift, 0.0)
	command.pantograph = true
	_run(car, command, 2.0)
	assert_eq(car.line_voltage, 0.0)
	_run(car, command, 6.0)
	assert_gt(car.line_voltage, 0.0)
	assert_true(car.ready)


func test_ice_interrupts_power_and_deicing_helps() -> void:
	var command := TvDriveCommand.new()
	command.drive = 0.6
	var free := _car()
	assert_eq(_run(free, command, 30.0), 0)
	var iced := _car()
	iced.wire_ice = 1.0
	var dark := _run(iced, command, 30.0)
	assert_between(dark, 300, 1200, "Aussetzer, aber nie dauerhaft")
	assert_gt(iced.travelled, 20.0, "Niemand bleibt liegen")
	assert_lt(iced.travelled, free.travelled)
	command.deicing = true
	var warm := _car()
	warm.wire_ice = 1.0
	_run(warm, command, Dynamics.DEICING_S + 3.0)
	assert_eq(_run(warm, command, 20.0), 0, "Warme Enteisung hält den Kontakt")


func test_ice_wears_off_and_returns() -> void:
	var ice := WireIce.new()
	assert_eq(ice.at(3, 100.0), 0.0, "Ohne Frost kein Eis")
	ice.on = true
	var thick := 0.0
	var spot := Vector2.ZERO
	var iced := 0
	for segment in 20:
		for metre in range(0, 400, 5):
			var here := ice.at(segment, metre)
			assert_between(here, 0.0, 1.0)
			iced += int(here > Dynamics.ICE_FROM)
			if here > thick:
				thick = here
				spot = Vector2(segment, metre)
	assert_between(iced / 1600.0, 0.15, 0.6, "Nur ein Teil der Strecke ist vereist")
	var cell := WireIce.cell(int(spot.x), spot.y)
	ice.leave(cell, false)
	assert_almost_eq(ice.at(int(spot.x), spot.y), thick * WireIce.SCRAPED, 0.001)
	ice.leave(cell, true)
	assert_eq(ice.at(int(spot.x), spot.y), 0.0, "Enteist")
	var other := WireIce.new()
	other.restore(JSON.parse_string(JSON.stringify(ice.save())))
	assert_eq(other.at(int(spot.x), spot.y), 0.0)
	ice.tick(WireIce.FREE_S + WireIce.GROW_S)
	assert_almost_eq(ice.at(int(spot.x), spot.y), thick, 0.001, "Danach wächst das Eis wieder")
