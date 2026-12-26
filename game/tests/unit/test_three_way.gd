extends GutTest
## Dreiwegeweiche aus zwei Weichen im Abstand von 2 m.

const ThreeWay := preload("res://systems/simulation/three_way.gd")

const ROWS := [{"id": "a", "tip_segment": "zu", "side": "left", "segment_id": "links"}, {"id": "a", "tip_segment": "zu", "side": "straight", "segment_id": "kurz"},
	{"id": "b", "tip_segment": "kurz", "side": "right", "segment_id": "rechts"}, {"id": "b", "tip_segment": "kurz", "side": "straight", "segment_id": "gerade"},
	{"id": "c", "tip_segment": "gerade", "side": "left", "segment_id": "x"}, {"id": "c", "tip_segment": "gerade", "side": "right", "segment_id": "y"}]


class Track extends "res://systems/track/track_stub.gd":
	const NAMES := ["zu", "links", "kurz", "gerade", "rechts", "x", "y"]
	func segment_index(id: StringName) -> int:
		return NAMES.find(String(id))
	func segment_length_m(index: int) -> float:
		return 2.0 if index == 2 else 80.0


class Signals extends "res://systems/signals/signals_stub.gd":
	var sides := {&"a": &"left", &"b": &"straight"}
	var blocked := &""
	func switch_view(id: StringName) -> TvSwitchView:
		var view := TvSwitchView.new()
		view.switch_id = id
		view.side = sides[id]
		view.sides.assign([&"left", &"straight"] if id == &"a" else [&"straight", &"right"])
		view.reason = &"occupied" if blocked == id else &""
		view.settable = view.reason == &""
		return view
	func request_switch(id: StringName, side: StringName, _course: StringName) -> bool:
		if blocked == id:
			return false
		sides[id] = side
		return true


var _ways: ThreeWay
var _signals: Signals


func before_each() -> void:
	_ways = ThreeWay.new()
	_ways.setup(ROWS, Track.new())
	_signals = Signals.new()


func _view(wanted: Dictionary[StringName, StringName]) -> TvSwitchView:
	var view := _signals.switch_view(&"a")
	_ways.merge(view, _signals, wanted)
	return view


func test_only_close_switches_belong_together() -> void:
	assert_eq(_ways.ways.keys(), [&"a"], "b und c liegen 80 m auseinander")


func test_shows_and_sets_three_ways() -> void:
	var view := _view({&"a": &"straight", &"b": &"right"})
	assert_eq(view.sides, [&"left", &"straight", &"right"] as Array[StringName])
	assert_eq([view.side, view.wanted], [&"left", &"right"])
	assert_true(_ways.request(&"a", view.wanted, _signals, &"k"))
	assert_eq(_signals.sides, {&"a": &"straight", &"b": &"right"})
	assert_eq(_view({}).side, &"right")
	assert_true(_ways.request(&"a", &"straight", _signals, &"k"))
	assert_eq(_view({}).side, &"straight")


func test_blocked_second_switch_blocks_the_whole() -> void:
	_signals.blocked = &"b"
	assert_false(_view({}).settable)
	assert_false(_ways.request(&"a", &"right", _signals, &"k"))
	assert_eq(_signals.sides[&"a"], &"left", "Die erste bleibt liegen, wenn die zweite sich nicht stellen lässt")
