extends "res://addons/gut/test.gd"
## Führerstand der Erfurter Combinos: Tacho, Meldeleuchten und der Bordrechner mit Tastenfeld.

const IDS: Array[String] = ["combino-classic-erfurt", "combino-classic-doppel-erfurt", "combino-advanced3-erfurt", "combino-advanced3-doppel-erfurt", "combino-advanced-erfurt", "combino-basic-erfurt"]
const DESK := "user://erfurt-pult.scn"

var cab: TvCab
var desk: Node
var told: Array[StringName] = []


static func _source(id: String, file: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../vehicles-src/%s/%s.json" % [id, file])))


## Leeres Pult mit allen Knoten, die das Profil nennt. Die echte Form baut tools/godot beim Paketbau.
func _make_desk(profile: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Fahrerstand"
	for item: Dictionary in profile.controls + profile.instruments:
		var parent: Node = root
		var names: PackedStringArray = item.node.split("/")
		for i in names.size():
			var found := parent.get_node_or_null(names[i])
			if found == null:
				found = Label3D.new() if i == names.size() - 1 and item.element in ["digital", "display"] else Node3D.new()
				found.name = names[i]
				parent.add_child(found)
				found.owner = root
			parent = found
	var scene := PackedScene.new()
	scene.pack(root)
	assert_eq(ResourceSaver.save(scene, DESK), OK)
	root.free()


func before_each() -> void:
	var profile := _source("combino-classic-erfurt", "cab")
	_make_desk(profile)
	profile.scene = DESK.get_file()
	cab = load("res://systems/vehicles/cab_view.gd").new()
	cab.build(profile, _source("combino-classic-erfurt", "vehicle"), "user://")
	add_child_autofree(cab)
	desk = cab.find_child("Fahrerstand", true, false)
	told.clear()
	cab.command_changed.connect(func(command: TvDriveCommand) -> void: told.append(command.switch_request))


func after_all() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DESK))


func _needle_deg() -> float:
	return rad_to_deg(desk.get_node("Pult/tacho").transform.basis.get_euler().z)


func test_every_erfurt_combino_has_the_new_desk() -> void:
	for id in IDS:
		var profile := _source(id, "cab")
		assert_eq(profile.get("desk", ""), "combino_erfurt", id)
		assert_lt(profile.eye.pitch_deg, -12.0, "%s: der Blick geht beim Hinsetzen zum Pult" % id)


func test_needle_follows_the_sweep_of_the_profile() -> void:
	var state := TvVehicleState.new()
	for pair: Array in [[0.0, 105.0], [50.0, 0.0], [100.0, -105.0], [130.0, -105.0]]:
		state.speed_mps = pair[0] / 3.6
		cab.show_state(state)
		assert_almost_eq(_needle_deg(), float(pair[1]), 0.05, "%d km/h" % pair[0])


func test_lamps_and_voltage() -> void:
	var state := TvVehicleState.new()
	state.battery_v = 24.3
	cab.show_state(state)
	assert_eq(desk.get_node("Pult/bordnetz").text, "24.3")
	assert_true(desk.get_node("Pult/m-tueren").visible)
	assert_false(desk.get_node("Pult/m-freigabe").visible)
	state.doors_released = true
	state.doors_open = true
	cab.show_state(state)
	assert_false(desk.get_node("Pult/m-tueren").visible)
	assert_true(desk.get_node("Pult/m-freigabe").visible)
	state.battery_v = 0.0
	cab.show_state(state)
	assert_false(desk.get_node("Pult/m-freigabe").visible, "Ohne Batterie bleibt das Pult dunkel")
	assert_eq(desk.get_node("Pult/bordnetz").text, "")


## Die rote Leuchte gehört zum Warnblinker, ein einzelner Blinker lässt sie aus.
func test_hazard_lamp_needs_both_indicators() -> void:
	var state := TvVehicleState.new()
	for both: bool in [false, true]:
		state.indicator_left = true
		state.indicator_right = both
		var seen := [false, false]
		var until := Time.get_ticks_msec() + 900
		while Time.get_ticks_msec() < until:
			cab.show_state(state)
			seen[0] = seen[0] or desk.get_node("Pult/m-blinker").visible
			seen[1] = seen[1] or desk.get_node("Pult/m-warnblinker").visible
			await get_tree().process_frame
		assert_eq(seen, [true, both])


func test_switch_key_holds_and_lets_go() -> void:
	cab.operate(&"switch-left")
	assert_eq(told, [&"left"] as Array[StringName])
	await wait_seconds(1.2)
	assert_eq(told[-1], &"")


func test_keypad_shows_two_lines_of_twenty_and_reports_the_arrow_keys() -> void:
	var screen: Control = load("res://app/ibis_screen.gd").new()
	screen.size = Vector2(800, 450)
	screen.classic = true
	var ibis := TvIbis.new()
	ibis.clock = "11:04"
	ibis.line = "3"
	ibis.course = "01"
	ibis.destination = "Europaplatz über Anger und Rieth"
	ibis.stops = [["Hauptbahnhof mit langem Zusatz", 40020, false]]
	ibis.scheduled = true
	ibis.delay_s = -3600
	screen.ibis = ibis
	add_child_autofree(screen)
	for state: StringName in [TvIbis.LOGIN, TvIbis.ROUTE, TvIbis.RUN]:
		ibis.state = state
		for line: String in screen._classic_lines():
			assert_lte(line.length(), 20, line)
	ibis.note = "Diese Linie gibt es hier leider nicht"
	assert_lte(screen._classic_lines()[0].length(), 20)
	screen.queue_redraw()
	await wait_process_frames(3)
	var sides: Array[StringName] = []
	screen.side_requested.connect(func(side: StringName) -> void: sides.append(side))
	for side: String in ["left", "straight", "right"]:
		assert_ne(screen.spot("switch-" + side), Vector2.INF, side)
		screen._pressed(screen.spot("switch-" + side))
	assert_eq(sides, [&"left", &"straight", &"right"] as Array[StringName])
	for key in "0123456789":
		assert_ne(screen.spot(key), Vector2.INF, "Taste " + key)


## Ein Druck wirkt kurz nach. Ist der Fahrerstand dann schon weg, weil die Fahrt endet, darf niemand mehr nach der Uhr greifen: Im fertigen
## Bau beendete das die App.
func test_a_press_outlives_the_cab() -> void:
	for function: StringName in [&"switch-left", &"bell"]:
		cab.operate(function)
	remove_child(cab)
	cab.operate(&"switch-left")      # auch wer jetzt noch bedient, richtet nichts an
	cab._on_side(&"")
	await wait_seconds(0.9)
	assert_true(is_instance_valid(cab))
	add_child(cab)
