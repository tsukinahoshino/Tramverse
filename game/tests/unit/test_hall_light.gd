extends "res://addons/gut/test.gd"
## Der mobile Renderer von Godot 4.8 verwechselt Lampen, die nur der Außenspiegel sieht: Das Hauptbild flackert dann in jedem zweiten Bild.
## Lampen gehören deshalb auf die Sichtebene Mirror.LAMPS, und in der Halle gibt es gar keine.

const Hall := preload("res://systems/rendering/depot_hall.gd")
const Mirror := preload("res://systems/rendering/mirror.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const FOLDER := "res://systems/rendering/"

var hall: Hall
var mirror: Mirror
var body: Node3D
var profile: Dictionary


func before_each() -> void:
	profile = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/vehicles/vh-testbahn.json"))
	hall = Hall.new()
	add_child_autofree(hall)
	hall.build(profile, 1.435, Surfaces.new())
	mirror = Mirror.new()
	add_child_autofree(mirror)
	body = Node3D.new()
	add_child_autofree(body)


func _look(phone: bool, inside: bool, night := 0.0) -> Camera3D:
	var state := TvVehicleState.new()
	state.doors_open = true
	mirror._phone = phone
	mirror.follow(body, profile, state, true, night, hall if inside else null)
	return mirror.find_children("*", "Camera3D", true, false)[0]


func test_hall_is_lit_without_lamps() -> void:
	var lights := hall.find_children("*", "Light3D", true, false)
	assert_gt(lights.size(), 0)
	for light: Light3D in lights:
		assert_true(light is DirectionalLight3D, "%s ist eine Lampe" % light)
		assert_eq(light.layers, Hall.LAYER, "Die Hauptkamera sieht in der Halle nur diese Ebene")
		assert_eq(light.light_cull_mask, Hall.LAYER, "Hallenlicht trifft nur die Halle")


func test_mirror_sees_only_the_hall_inside() -> void:
	for phone: bool in [true, false]:
		var camera := _look(phone, true)
		assert_eq(camera.cull_mask, Hall.LAYER)
		assert_same(camera.environment, hall.air)


func test_mirror_outside_never_sees_lamps_on_a_phone() -> void:
	_look(true, true)
	var camera := _look(true, false)
	assert_eq(camera.cull_mask & Mirror.LAMPS, 0)
	assert_eq(camera.cull_mask & 1, 1)
	assert_null(camera.environment, "Draußen gilt wieder die Umgebung der Stadt")
	assert_eq(_look(false, false).cull_mask & Mirror.LAMPS, Mirror.LAMPS, "Am PC darf der Spiegel Lampen zeigen")


## Jede Lampe im Quelltext muss auf die Lampenebene. Wer eine neue anlegt, soll hier darüber stolpern.
func test_every_lamp_is_on_the_lamp_layer() -> void:
	var made := RegEx.create_from_string("(\\w+)(?::\\s*\\w+)?\\s*:?=\\s*(?:OmniLight3D|SpotLight3D)\\.new\\(\\)")
	var found := 0
	for file in DirAccess.get_files_at(FOLDER):
		if not file.ends_with(".gd"):
			continue
		var text := FileAccess.get_file_as_string(FOLDER + file)
		for hit in made.search_all(text):
			found += 1
			assert_true(RegEx.create_from_string("\\b%s\\.layers = (Mirror\\.)?LAMPS\\b" % hit.get_string(1)).search(text) != null, "%s: %s fehlt auf der Lampenebene" % [file, hit.get_string(1)])
	assert_gt(found, 4)
