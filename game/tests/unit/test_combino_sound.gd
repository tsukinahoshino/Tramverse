extends "res://addons/gut/test.gd"
## Der ungemessene Motor-/Getriebeton wird nur bei Combino unterdrückt.
const Sounds := preload("res://systems/rendering/sounds.gd")

func test_combino_family_ids() -> void:
	for id in ["vh-combino-potsdam", "vh-combino-xl-potsdam", "vh-combino-advanced-erfurt", "vh-combino-classic-erfurt", "vh-combino-advanced3-erfurt", "vh-combino-basic-erfurt", "vh-atw-potsdam-400", "vh-kt4d-001-potsdam"]:
		assert_false(Sounds.has_traction_placeholder(id), id)
	for id in ["vh-skoda-48t", "vh-tramlink-potsdam", "vh-variobahn-potsdam", "vh-ktnf6-brandenburg", "vh-atw-potsdam-303"]:
		assert_true(Sounds.has_traction_placeholder(id), id)

func _frame(sounds: Node, state: TvVehicleState, times: int) -> void:
	for i in times:
		await get_tree().process_frame
		sounds.follow(state, &"cab")

func test_only_generic_traction_muted() -> void:
	var sounds: Node = add_child_autofree(Sounds.new())
	var state := TvVehicleState.new()
	state.course_id = &"co-test"
	state.speed_mps = 8.0
	state.traction_n = 40000.0
	state.line_voltage_v = 750.0
	sounds.traction_placeholder = false
	await _frame(sounds, state, 10)
	assert_eq(sounds._level["motor"], 0.0)
	assert_eq(sounds._level["getriebe"], 0.0)
	assert_gt(sounds._level["rollen_tief"], 0.0, "roll sound remains")
	state.bell = true
	sounds.follow(state, &"cab")
	assert_true(sounds._shots["glocke"].playing, "bell remains")
	sounds.traction_placeholder = true
	await _frame(sounds, state, 10)
	assert_gt(sounds._level["motor"], 0.0, "other trams keep motor")
	assert_gt(sounds._level["getriebe"], 0.0, "other trams keep gear")
