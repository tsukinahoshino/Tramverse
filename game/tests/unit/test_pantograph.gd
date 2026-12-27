extends "res://addons/gut/test.gd"
## Stromabnehmer: Antriebston während der Fahrt des Bügels, Anschlag an beiden Enden.

const Sounds := preload("res://systems/rendering/sounds.gd")


func _state(lift: float) -> TvVehicleState:
	var state := TvVehicleState.new()
	state.course_id = &"co-test"
	state.pantograph = lift > 0.5
	state.pantograph_lift = lift
	return state


func test_drive_runs_while_moving_and_stops_at_both_ends() -> void:
	var sounds: Node = add_child_autofree(Sounds.new())
	sounds.follow(_state(1.0), &"cab")
	assert_false(sounds._shots["anschlag"].playing, "stehender Bügel ist still")
	for i in 5:
		await get_tree().process_frame
		sounds.follow(_state(0.5), &"cab")
	assert_gt(sounds._level["buegel"], 0.0, "beim Fahren läuft der Antrieb")
	sounds.follow(_state(0.0), &"cab")
	assert_true(sounds._shots["anschlag"].playing, "unten setzt die Wippe auf")
	for i in 90:
		await get_tree().process_frame
		sounds.follow(_state(0.0), &"cab")
	assert_false(sounds._loops["buegel"].playing, "danach ist es still")
