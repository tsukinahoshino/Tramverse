extends "res://addons/gut/test.gd"
## Wegeführung im Gleisgraphen des Testfelds: Weichen spitz und stumpf, rückwärts, Netzende, Abstände voraus.

const Field := preload("res://tests/unit/field.gd")

var track: TvTrackApi
var field: Field


func before_each() -> void:
	field = Field.new()
	track = field.systems.track


func _length(segment: StringName) -> float:
	return track.segment_length_m(track.segment_index(segment))


func _at(segment: StringName, metres: float, forward := true) -> TvTrackPosition:
	return TvTrackPosition.new(track.segment_index(segment), metres, forward)


func _sides(values := {}) -> Dictionary[StringName, StringName]:
	var out: Dictionary[StringName, StringName] = {}
	for key: StringName in values:
		out[key] = values[key]
	return out


func _name(position: TvTrackPosition) -> StringName:
	return track.segment_id(position.segment)


func test_trailing_point_ignores_the_side() -> void:
	for side: StringName in [&"left", &"right"]:
		var reached := track.advance(_at(&"sg-s-1", 0.0), _length(&"sg-s-1") + _length(&"sg-s-2") + 1.0, _sides({&"sw-w": side}))
		assert_eq(_name(reached), &"sg-e-1", "stumpf führen beide Zweige in die Spitze (%s)" % side)
		assert_almost_eq(reached.offset_m, 1.0, 0.001)
		assert_true(reached.facing_forward)


func test_facing_point_follows_the_side() -> void:
	var from := _at(&"sg-e-2", _length(&"sg-e-2") - 2.0)
	var right := track.advance(from, 5.0, _sides({&"sw-o": &"right"}))
	assert_eq(_name(right), &"sg-loop-ost-1")
	assert_almost_eq(right.offset_m, 3.0, 0.001)
	assert_true(right.facing_forward)
	var left := track.advance(from, 5.0, _sides({&"sw-o": &"left"}))
	assert_eq(_name(left), &"sg-loop-ost-2", "der linke Zweig wird gegen seine Zählrichtung befahren")
	assert_almost_eq(left.offset_m, _length(&"sg-loop-ost-2") - 3.0, 0.001)
	assert_false(left.facing_forward)


func test_backwards_through_a_point() -> void:
	var from := _at(&"sg-e-1", 1.0)
	var to_left := track.advance(from, -3.0, _sides({&"sw-w": &"left"}))
	assert_eq(_name(to_left), &"sg-s-2")
	assert_almost_eq(to_left.offset_m, _length(&"sg-s-2") - 2.0, 0.001)
	assert_true(to_left.facing_forward, "die Blickrichtung bleibt beim Zurücksetzen nach vorn")
	assert_eq(_name(track.advance(from, -3.0, _sides({&"sw-w": &"right"}))), &"sg-n-0")


func test_there_and_back_again() -> void:
	var sides := _sides({&"sw-w": &"left", &"sw-o": &"right"})
	var from := _at(&"sg-s-1", 120.0)
	var there := track.advance(from, 900.0, sides)
	var back := track.advance(there, -900.0, sides)
	assert_eq(_name(back), &"sg-s-1")
	assert_almost_eq(back.offset_m, 120.0, 0.01)
	assert_eq(back.facing_forward, from.facing_forward)


func test_end_of_the_line_holds() -> void:
	var reached := track.advance(_at(&"sg-depot", 1.0), 10000.0, _sides())
	assert_eq(_name(reached), &"sg-depot")
	assert_almost_eq(reached.offset_m, _length(&"sg-depot"), 0.001)


func test_objects_ahead_are_sorted_and_follow_the_points() -> void:
	var ahead := track.objects_ahead(_at(&"sg-e-2", 0.0), 400.0, _sides({&"sw-o": &"right"}))
	assert_gt(ahead.size(), 1)
	for i in range(1, ahead.size()):
		assert_true(ahead[i - 1].distance_m <= ahead[i].distance_m, "nächstes zuerst")
	var switches := ahead.filter(func(o: TvTrackObject) -> bool: return o.kind in [&"facing", &"trailing"])
	assert_eq(switches[0].id, &"sw-o")
	assert_eq(switches[0].kind, &"facing")
	assert_almost_eq(switches[0].distance_m, _length(&"sg-e-2"), 0.001)
	var stops := ahead.filter(func(o: TvTrackObject) -> bool: return o.kind == &"stop").map(func(o: TvTrackObject) -> StringName: return o.id)
	assert_has(stops, &"pf-ost", "Halteplatz hinter der Weiche liegt auf dem rechten Zweig")
	var other := track.objects_ahead(_at(&"sg-e-2", 0.0), 400.0, _sides({&"sw-o": &"left"}))
	assert_does_not_have(other.map(func(o: TvTrackObject) -> StringName: return o.id), &"pf-ost")
