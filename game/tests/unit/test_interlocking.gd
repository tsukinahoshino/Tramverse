extends "res://addons/gut/test.gd"
## Sicherungstechnik auf dem erfundenen Testfeld: eingleisiger Abschnitt, Weichenreservierung, Vorrang, Takt,
## Weichen- und Abfahrtsignal.

const Field := preload("res://tests/unit/field.gd")

var field: Field
var signals: TvSignalApi
var track: TvTrackApi


func before_each() -> void:
	field = Field.new()
	signals = field.systems.signals
	track = field.systems.track


func _tick(seconds: float) -> void:
	for i in roundi(seconds * 10.0):
		signals.tick(0.1)


func _on(segment: StringName, from: float, to: float) -> PackedFloat64Array:
	return PackedFloat64Array([track.segment_index(segment), from, to])


func _front(segment: StringName, at: float, forward := true) -> TvTrackPosition:
	return TvTrackPosition.new(track.segment_index(segment), at, forward)


func _reserve(course: StringName, id: StringName, entry := &"") -> bool:
	return signals.reserve(course, [id] as Array[StringName], {id: entry})


func test_elements_ahead_in_travel_order() -> void:
	var sides: Dictionary[StringName, StringName] = {&"sw-w": &"left"}
	var ahead := signals.elements_ahead(_front(&"sg-s-1", 300.0), 700.0, sides)
	var ids := ahead.map(func(e: TvRouteElement) -> StringName: return e.id)
	assert_eq(ids, [&"sw-w", &"ss-mitte", &"sw-o"], "Straßenkreuzungen reserviert niemand")
	var section: TvRouteElement = ahead.filter(func(e: TvRouteElement) -> bool: return e.id == &"ss-mitte")[0]
	assert_eq(section.entry, &"nd-sw-w")
	var switch: TvRouteElement = ahead[0]
	assert_eq(switch.side, &"left", "Stumpf befahren braucht die Weiche den eigenen Zweig")
	assert_false(switch.facing)
	assert_gt(100.0 + track.segment_length_m(track.segment_index(&"sg-s-2")) - switch.from_m, 10.0, "Wartepunkt hält Abstand zum Nachbargleis")


func test_single_track_one_direction_with_follow_on_and_queue() -> void:
	assert_true(_reserve(&"k1", &"ss-mitte", &"nd-sw-w"))
	assert_true(_reserve(&"k3", &"ss-mitte", &"nd-sw-w"), "Folgefahrt derselben Richtung")
	signals.release(&"k3", [&"ss-mitte"] as Array[StringName])
	assert_false(_reserve(&"k2", &"ss-mitte", &"nd-sw-o"), "Gegenrichtung wartet")
	assert_false(_reserve(&"k3", &"ss-mitte", &"nd-sw-w"), "Wer wartet, geht vor weiteren Folgefahrten")
	assert_false(signals.may_enter(&"ss-mitte", &"k2"))
	signals.report_vehicle(&"k1", null, _on(&"sg-e-1", 10.0, 40.0))
	signals.report_vehicle(&"k1", null, _on(&"sg-n-0", 2.0, 29.0))
	assert_false(_reserve(&"k2", &"ss-mitte", &"nd-sw-o"), "Nach dem Räumen erst die Räumzeit")
	_tick(5.0)
	assert_true(signals.holds(&"k2", &"ss-mitte"), "Danach kommt die wartende Richtung dran")


func test_entry_signal_follows_the_grant() -> void:
	var at := func() -> String: return signals.aspects()[&"sl-w-ein/h1"]
	_tick(0.1)
	assert_eq(at.call(), "F 0")
	signals.request_signal(&"sl-w-ein", &"k1")
	_tick(0.1)
	assert_eq(at.call(), "F 1", "Freigabe zeigt Fahrt")
	signals.report_vehicle(&"k1", null, _on(&"sg-e-1", 0.0, 5.0))
	_tick(0.1)
	assert_eq(at.call(), "F 0", "Ist der Kurs drin, zeigt die Einfahrt wieder Halt")


func test_detector_requests_the_section() -> void:
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 339.0), _on(&"sg-s-1", 310.0, 339.0))
	assert_false(signals.holds(&"k1", &"ss-mitte"))
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 341.0), _on(&"sg-s-1", 312.0, 341.0))
	assert_true(signals.holds(&"k1", &"ss-mitte"), "Meldepunkt fordert die Strecke an")


func test_switch_reservation_is_all_or_nothing() -> void:
	assert_true(_reserve(&"k1", &"sw-o"))
	assert_false(signals.reserve(&"k2", [&"sw-w", &"sw-o"] as Array[StringName], {}))
	assert_false(signals.holds(&"k2", &"sw-w"), "Nichts wird halb vergeben")
	assert_eq(signals.holder(&"k2", &"sw-o"), &"k1")
	assert_false(signals.request_switch(&"sw-o", &"left", &"k2"), "Fremde Fahrstraße lässt sich nicht stellen")
	assert_true(signals.request_switch(&"sw-o", &"left", &"k1"))
	signals.release(&"k1", [&"sw-o"] as Array[StringName])
	assert_true(_reserve(&"k2", &"sw-o"))


func test_switch_is_released_after_passing() -> void:
	assert_true(_reserve(&"k1", &"sw-w"))
	signals.report_vehicle(&"k1", null, _on(&"sg-e-1", 0.0, 29.0))
	assert_true(signals.holds(&"k1", &"sw-w"))
	signals.report_vehicle(&"k1", null, _on(&"sg-e-1", 10.0, 39.0))
	assert_false(signals.holds(&"k1", &"sw-w"), "Nach dem Räumen frei")


func test_removed_vehicle_frees_everything() -> void:
	signals.report_vehicle(&"k1", null, _on(&"sg-e-1", 10.0, 39.0))
	assert_true(_reserve(&"k1", &"sw-o"))
	signals.report_vehicle(&"k1", null, PackedFloat64Array())
	assert_true(signals.may_enter(&"ss-mitte", &"k2"))
	assert_true(_reserve(&"k2", &"sw-o"))


func test_priority_for_the_tram_at_the_road() -> void:
	assert_eq(signals.road_states()[&"cx-nord"], &"go")
	signals.request_signal(&"sl-vor-o", &"k1")
	_tick(2.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"go", "Erst die Mindestgrünzeit")
	_tick(11.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"amber")
	_tick(5.5)
	assert_eq(signals.road_states()[&"cx-nord"], &"stop")
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 1")
	signals.report_vehicle(&"k1", null, _on(&"sg-s-1", 300.0, 329.0))
	_tick(0.5)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 1", "Fahrt bleibt, solange die Bahn quert")
	signals.report_vehicle(&"k1", null, _on(&"sg-s-1", 335.0, 364.0))
	_tick(0.5)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 0")
	_tick(3.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"go")


func test_fixed_cycle_road_waits_around_the_tram_phase() -> void:
	var seen := []
	for i in 600:
		signals.tick(0.1)
		var state := [signals.road_states()[&"cx-strasse"], signals.aspects()[&"sl-str-o/h1"]]
		if seen.is_empty() or seen[-1] != state:
			seen.append(state)
		if state[1] == "F 1":
			assert_eq(state[0], &"stop", "Bei Fahrt für die Bahn steht der Querverkehr")
	var roads := seen.map(func(s: Array) -> StringName: return s[0])
	assert_has(roads, &"go")
	assert_has(roads, &"amber")


func test_switch_signal_shows_lock() -> void:
	_tick(0.1)
	assert_eq(signals.aspects()[&"sl-sw-d/h1"], "W 11", "Verschlossene Weiche geradeaus")


func test_departure_signal() -> void:
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 45.0), _on(&"sg-s-1", 16.0, 45.0))
	signals.report_departure(&"pf-west", &"k1")
	_tick(0.1)
	assert_eq(signals.aspects()[&"sl-ab-west/h1"], "A 2 b")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 55.0), _on(&"sg-s-1", 26.0, 55.0))
	_tick(0.2)
	assert_eq(signals.aspects()[&"sl-ab-west/h1"], "dunkel")


func test_state_survives_saving() -> void:
	_reserve(&"k1", &"ss-mitte", &"nd-sw-w")
	_reserve(&"k2", &"ss-mitte", &"nd-sw-o")
	_reserve(&"k1", &"sw-w")
	signals.request_signal(&"sl-vor-w", &"k3")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(signals.save_state()))
	var other: TvSignalApi = Field.new().systems.signals
	assert_eq(other.load_state(saved), OK)
	assert_true(other.holds(&"k1", &"ss-mitte"))
	assert_true(other.holds(&"k1", &"sw-w"))
	assert_false(other.reserve(&"k4", [&"ss-mitte"] as Array[StringName], {&"ss-mitte": &"nd-sw-w"}), "Die Warteschlange bleibt")
