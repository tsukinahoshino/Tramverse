extends "res://addons/gut/test.gd"
## Fuhrparkliste Potsdam, Platzhalter-Szenen und Geräte der Arbeitswagen.

const LIST := "res://fleet/vehicles_potsdam.json"
const T := 1.0 / 60.0

var fleet := {}
var told: Array[String] = []
var faults: Array[TvFault] = []


func before_each() -> void:
	fleet = {}
	for profile in TramVehicleProfile.load_fleet(LIST):
		fleet[profile.id] = profile
	told.clear()
	faults.clear()


func test_numbers_separate_the_combinos() -> void:
	assert_eq(fleet.size(), 12)
	assert_eq(Array(fleet.potsdam_combino_5.fleet_numbers), range(401, 409).map(str))
	assert_eq(Array(fleet.potsdam_combino_xl_7.fleet_numbers), range(409, 417).map(str))
	assert_eq(Array(fleet.potsdam_combino_prototype_400.fleet_numbers), ["400"])
	var seen := {}
	for profile: TramVehicleProfile in fleet.values():
		assert_has(TramVehicleProfile.CATEGORIES, profile.category)
		for number in profile.fleet_numbers:
			assert_does_not_have(seen, number, "Nummer %s steht nur einmal in der Liste" % number)
			seen[number] = true


func test_xl_has_two_more_bodies() -> void:
	var short: TramVehicleProfile = fleet.potsdam_combino_5
	var long: TramVehicleProfile = fleet.potsdam_combino_xl_7
	assert_eq([short.body_lengths_m.size(), long.body_lengths_m.size()], [5, 7])
	assert_eq([short.bogie_offsets_m.size(), long.bogie_offsets_m.size()], [3, 4])
	assert_eq([short.doors.size(), long.doors.size()], [6, 8])
	assert_almost_eq(long.length_m, 41.63, 0.001)
	assert_true(long.seated == 77 and long.seated + long.standing == 246)
	assert_false(short.bidirectional or long.bidirectional)
	assert_true(fleet.potsdam_combino_prototype_400.bidirectional)


func test_scenes_match_the_list() -> void:
	for profile: TramVehicleProfile in fleet.values():
		var root: Node3D = (load("res://fleet/potsdam/%s.tscn" % profile.id) as PackedScene).instantiate()
		add_child_autofree(root)
		var end := 0.0
		for i in profile.body_lengths_m.size():
			var body: Node3D = root.find_child("Wagenteil%d" % (i + 1), true, false)
			assert_almost_eq(body.global_position.z, end, 0.001, "%s: Gelenk %d" % [profile.id, i])
			end += profile.body_lengths_m[i]
			var form: CollisionShape3D = body.get_node("Begrenzung/Form")
			var box: BoxShape3D = form.shape
			assert_almost_eq(box.size.x, profile.width_m, 0.001)
			assert_lte(form.global_position.z + box.size.z / 2.0, end + 0.001)
		assert_almost_eq(end, profile.length_m, 0.011, "%s: Wagenteile ergeben die Länge" % profile.id)
		for k in profile.bogie_offsets_m.size():
			assert_almost_eq((root.find_child("Drehzapfen%d" % (k + 1), true, false) as Node3D).global_position.z, profile.bogie_offsets_m[k], 0.001)
		for k in profile.doors.size():
			var door: Node3D = root.find_child("Tuer%d" % (k + 1), true, false)
			assert_almost_eq(door.global_position.z, profile.doors[k].offset_m, 0.001)
			assert_eq(signf(door.global_position.x), 1.0 if profile.doors[k].side == &"right" else -1.0)


func test_joint_turns_everything_behind_it() -> void:
	var root := TramPlaceholderBuilder.build(fleet.potsdam_combino_xl_7)
	add_child_autofree(root)
	var third: Node3D = root.find_child("Wagenteil3", true, false)
	var last: Node3D = root.find_child("Wagenteil7", true, false)
	var before := last.global_position
	third.rotation.y = deg_to_rad(10.0)
	assert_almost_eq(last.global_position.distance_to(third.global_position), before.distance_to(third.global_position), 0.001)
	assert_gt(last.global_position.distance_to(before), 1.0)


func test_estimates_are_marked() -> void:
	assert_false(fleet.potsdam_combino_xl_7.is_estimated("length_m"))
	for id in ["potsdam_shunter_333", "potsdam_flatbed_313", "potsdam_snowplow_312", "potsdam_rail_grinder_303"]:
		assert_true(fleet[id].is_estimated("length_m"), "%s: Die Länge ist geschätzt" % id)
	assert_eq(fleet.potsdam_flatbed_313.mass_empty_kg, 0.0, "Unbekannt bleibt unbekannt")


func _tool(id: String) -> ServiceEquipmentController:
	var out := ServiceEquipmentController.new(fleet[id], 7)
	out.told.connect(func(text: String) -> void: told.append(text))
	out.faults_changed.connect(func(list: Array[TvFault]) -> void: faults = list)
	return out


func _at(speed_mps: float, travelled_m := 0.0) -> TvVehicleState:
	var state := TvVehicleState.new()
	state.speed_mps = speed_mps
	state.travelled_m = travelled_m
	return state


func _steps(tool: ServiceEquipmentController, state: TvVehicleState, seconds: float) -> void:
	for i in ceili(seconds / T):
		tool.step(state, T)


func test_snowplow_moves_only_slowly() -> void:
	var tool := _tool("potsdam_rail_grinder_303")
	assert_false(tool.set_snowplow(true, _at(8.0)))
	assert_true(tool.set_snowplow(true, _at(2.0)))
	_steps(tool, _at(2.0), 1.0)
	assert_between(tool.plow_drop, 0.3, 0.5)
	_steps(tool, _at(2.0), 2.0)
	assert_eq(tool.plow_drop, 1.0)
	assert_false(_tool("potsdam_combino_5").set_snowplow(true, _at(0.0)), "Ein Linienwagen trägt keinen Pflug")
	assert_true(_tool("potsdam_combino_prototype_400").set_snowplow(true, _at(0.0)), "Tw 400 kann den Pflug führen")


func test_grinder_needs_the_grinding_car() -> void:
	assert_true(_tool("potsdam_rail_grinder_303").set_grinder(true))
	assert_false(_tool("potsdam_combino_prototype_400").set_grinder(true))


func test_instructor_faults() -> void:
	var tool := _tool("potsdam_driving_school_301")
	assert_false(tool.trigger_fault(&"bell-out"), "Ohne eingeschaltetes Pult keine Übung")
	assert_true(tool.set_instructor(true, _at(0.0)))
	assert_false(tool.trigger_fault(&"door-jam"), "Nur Übungsstörungen")
	assert_true(tool.trigger_fault(&"converter-out"))
	assert_eq(faults.map(func(f: TvFault) -> StringName: return f.id), [&"converter-out"])
	_steps(tool, _at(5.0), 5.0)
	_steps(tool, _at(0.0), 2.1)
	assert_true(faults.is_empty() and tool.exercise == null and tool.passed == 1, "Wer anhält, besteht")
	tool.trigger_fault()
	_steps(tool, _at(5.0), 46.0)
	assert_true(faults.is_empty() and tool.missed == 1, "Wer weiterfährt, nicht")
	assert_true(tool.trigger_brake())
	_steps(tool, _at(3.0), 5.0)
	assert_true(tool.brake_pulled, "Die Bremse hält bis zum Stand")
	_steps(tool, _at(0.0), 2.1)
	assert_false(tool.brake_pulled)
	assert_false(_tool("potsdam_rail_grinder_303").set_instructor(true, _at(0.0)))


func test_instructor_acts_on_its_own() -> void:
	var tool := _tool("potsdam_driving_school_301")
	tool.set_instructor(true, _at(0.0))
	tool.step(_at(5.0, 100.0), T)
	assert_true(tool.exercise == null and not tool.brake_pulled)
	tool.step(_at(5.0, 400.0), T)
	assert_true(tool.exercise != null or tool.brake_pulled)
	tool.trigger_fault()
	tool.set_instructor(false, _at(5.0))
	assert_true(faults.is_empty() and tool.exercise == null and not tool.brake_pulled, "Ausschalten beendet jede Übung")


func test_two_way_mode_only_in_the_depot() -> void:
	var tool := _tool("potsdam_shunter_333")
	assert_false(tool.set_road_mode(true, _at(0.0), false))
	assert_false(tool.set_road_mode(true, _at(1.0), true))
	assert_true(tool.set_road_mode(true, _at(0.0), true) and tool.road_mode)
	assert_true(tool.set_road_mode(false, _at(0.0), true) and not tool.road_mode)
	assert_false(_tool("potsdam_rail_grinder_303").set_road_mode(true, _at(0.0), true))
	assert_eq(told.size(), 3)
