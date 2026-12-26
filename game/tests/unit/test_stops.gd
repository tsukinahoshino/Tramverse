extends "res://addons/gut/test.gd"
## Haltestellen am Testfeld: jeder Bahnsteig bekommt einen Mast abseits vom Gleis, Schild und Anzeige zeigen die Daten des Pakets.

const StopView := preload("res://systems/rendering/stop_view.gd")
const Details := preload("res://systems/rendering/track_details.gd")

const Field := preload("res://tests/unit/field.gd")

var _field: Field
var _systems: Object
var _world: Node3D


func before_each() -> void:
	_field = Field.new()
	_systems = _field.systems
	_world = Node3D.new()
	add_child_autofree(_world)


func _details() -> Details:
	var details := Details.new()
	details.build(_field.city, _systems.track, _systems.map, _world, preload("res://systems/rendering/surfaces.gd").new())
	return details


func test_every_platform_has_a_clear_mast() -> void:
	var details := _details()
	var platforms: Array = _field.city.rows("SELECT id FROM platform")
	assert_gt(platforms.size(), 1)
	assert_eq(details.stop_places.size(), platforms.size())
	for place in details.stop_places:
		var at: Vector3 = place.mast.origin - _systems.map.to_world(0.0, 0.0, 0.0)
		assert_true(details.clear_of_track(Vector2(at.x, -at.z), 1.5), "%s steht frei vom Gleis" % place.id)
		assert_false(details.in_house(Vector2(at.x, -at.z)))


func test_board_shows_line_destination_delay_and_cancellation() -> void:
	var details := _details()
	var view := StopView.new()
	view.setup(_field.city, details.stop_places, _world)
	var place: Object = details.stop_places[0]
	var picture := TvSnapshot.new()
	picture.service_second = 36000.0
	picture.departures = {place.id: [["6", "Nord mit einem sehr langen Namen", 36600, 0, true], ["2", "Süd", 36060, 180, false], ["6", "Nord", 36020, 0, false]]}
	view.update(picture, place.mast.origin + Vector3(0, 2, 5), 0.0, 2)
	var shown := view.shown(place.id)
	assert_eq(shown[0], place.name)
	assert_eq(shown[2], "6\n2\n6")
	assert_eq(shown[3].get_slice("\n", 0), "Nord")
	assert_eq(shown[4], "sofort\n4 min\nfällt aus")
	assert_true(shown[3].get_slice("\n", 2).length() <= 13)
	assert_string_contains(shown[5], "10:01")
	view.update(picture, place.mast.origin + Vector3(500, 2, 5), 0.0, 2)
	assert_eq(view.shown(place.id).size(), 0, "Weit weg gibt es keine Schrift")
