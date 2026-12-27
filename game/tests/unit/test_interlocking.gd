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
	assert_eq(ids, [&"cx-nord", &"sw-w", &"ss-mitte", &"sw-o"], "Übergänge zählen nur mit Ampel")
	assert_eq([ahead[0].kind, ahead[0].entry, ahead[0].signalled], [&"road", &"ct-vorrang", true])
	var section: TvRouteElement = ahead.filter(func(e: TvRouteElement) -> bool: return e.id == &"ss-mitte")[0]
	assert_eq(section.entry, &"nd-sw-w")
	var switch: TvRouteElement = ahead[1]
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
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 311.0), _on(&"sg-s-1", 282.0, 311.0))
	_tick(0.5)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 1", "Fahrt bleibt, bis die Spitze vorbei ist")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 329.0), _on(&"sg-s-1", 300.0, 329.0))
	_tick(5.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"stop", "Der Querverkehr wartet, solange die Bahn quert")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 364.0), _on(&"sg-s-1", 335.0, 364.0))
	_tick(0.5)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 0")
	_tick(3.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"go")


## Zwei Übergänge an einer Steuerung: Der Steg liegt vor dem Signal, deshalb meldet sich der Kurs dort selbst an.
func test_crossings_of_one_control_open_together() -> void:
	assert_false(_reserve(&"k1", &"cx-steg"), "Noch hat der Querverkehr Grün")
	_tick(18.0)
	assert_true(_reserve(&"k1", &"cx-steg"))
	assert_true(signals.holds(&"k1", &"cx-nord"), "Beide Übergänge öffnen gemeinsam")
	assert_false(signals.holds(&"k2", &"cx-nord"), "Wer nicht angemeldet ist, darf nicht")
	assert_eq([signals.road_states()[&"cx-steg"], signals.road_states()[&"cx-nord"]], [&"stop", &"stop"])
	assert_eq(signals.aspects()[&"sl-vor-w/h1"], "F 0", "Die Gegenrichtung hat niemand angefordert")
	_reserve(&"k1", &"cx-nord")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 300.0), _on(&"sg-s-1", 271.0, 300.0))
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 328.0), _on(&"sg-s-1", 299.0, 328.0))
	_tick(5.0)
	assert_eq(signals.road_states()[&"cx-steg"], &"stop", "Zwischen den Übergängen bleibt die Freigabe")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 365.0), _on(&"sg-s-1", 336.0, 365.0))
	_tick(3.0)
	assert_eq([signals.road_states()[&"cx-steg"], signals.road_states()[&"cx-nord"]], [&"go", &"go"])


func test_signal_falls_back_over_expect_stop() -> void:
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 290.0), _on(&"sg-s-1", 261.0, 290.0))
	signals.request_signal(&"sl-vor-o", &"k1")
	_tick(18.0)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 1")
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 313.0), _on(&"sg-s-1", 284.0, 313.0))
	_tick(0.2)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 4", "Hinter der Bahn erst Halt erwarten")
	_tick(4.0)
	assert_eq(signals.aspects()[&"sl-vor-o/h1"], "F 0")
	assert_eq(signals.road_states()[&"cx-nord"], &"stop", "Die Freigabe gilt, bis die Bahn geräumt hat")
	assert_true(_reserve(&"k1", &"cx-nord"))


## Wer den Halt von Hand ein Stück überrollt, steht dicht vor dem Signal und muss trotzdem Fahrt bekommen.
func test_tram_past_its_stop_can_still_ask_for_the_signal() -> void:
	var run: Variant = load("res://systems/simulation/run.gd").new()
	run.course = &"k1"
	run.ai = false
	run.target = &"halt"
	var now := TvVehicleState.new()
	now.front = _front(&"sg-s-1", 300.0)
	now.travelled_m = 100.0
	run.target_at = 101.0
	run.read_signals(signals, now, false)
	assert_eq(run.asked, [] as Array[StringName], "Vor dem Halt noch nicht")
	run.target_at = 98.0
	run.read_signals(signals, now, false)
	assert_eq(run.asked, [&"sl-vor-o"] as Array[StringName])


func test_withdrawn_request_gives_the_road_back() -> void:
	signals.request_signal(&"sl-vor-o", &"k1")
	_reserve(&"k1", &"cx-nord")
	_tick(18.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"stop")
	signals.release(&"k1", [&"sl-vor-o", &"cx-nord"] as Array[StringName])
	_tick(3.0)
	assert_eq(signals.road_states()[&"cx-nord"], &"go")


func test_no_car_enters_while_a_tram_stands_on_the_crossing() -> void:
	signals.report_vehicle(&"k1", _front(&"sg-s-1", 325.0), _on(&"sg-s-1", 296.0, 325.0))
	_tick(0.1)
	assert_eq(signals.road_states()[&"cx-nord"], &"stop", "Auch ohne Anmeldung")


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
	for i in 180:
		other.tick(0.1)
	assert_eq(other.aspects()[&"sl-vor-w/h1"], "F 1", "Die Anmeldung am Signal bleibt")
	assert_false(other.reserve(&"k4", [&"ss-mitte"] as Array[StringName], {&"ss-mitte": &"nd-sw-w"}), "Die Warteschlange bleibt")


class SkewTrack extends "res://systems/track/track_stub.gd":
	## Zwei Gleise, die sich nach 100 m im Winkel von 12 Grad kreuzen.
	func segment_length_m(_index: int) -> float:
		return 200.0
	func sample(places: PackedFloat64Array) -> PackedFloat64Array:
		var out := PackedFloat64Array()
		for i in range(0, places.size(), 2):
			var along := places[i + 1] - 100.0
			var angle := deg_to_rad(12.0) if places[i] == 1.0 else 0.0
			out.append_array([sin(angle) * along, cos(angle) * along, 0.0, rad_to_deg(angle), 0.0, 0.0])
		return out


func test_skew_crossing_keeps_cars_apart() -> void:
	var control := preload("res://systems/signals/switch_control.gd").new()
	control._track = SkewTrack.new()
	var reach: Array = control._crossing_reach([[0, 98.0, 102.0], [1, 98.0, 102.0]])
	# 2,8 m seitlicher Abstand sind bei 12 Grad nach 13,5 m erreicht, sechs Meter weiter als eingetragen.
	for part: Array in reach:
		assert_between(part[1], 85.0, 87.0, "Anfang")
		assert_between(part[2], 113.0, 115.0, "Ende")


## Leuchtfelder A und T sowie „Halt erwarten“ auch dann, wenn die Anforderung zurückgenommen wird.
func test_lamps_and_transition() -> void:
	var junctions := preload("res://systems/signals/junctions.gd").new()
	junctions.setup({})
	junctions.add(&"ct-a", [&"cx-a"], [&"sl-a"], {"mode": "priority", "min_green_s": 2.0, "amber_s": 1.0, "clearance_s": 1.0, "transition_s": 4.0})
	junctions.request(&"ct-a", &"k1", &"sl-a", &"", &"left", true)
	var lamps := junctions.lamps(&"ct-a", &"sl-a")
	assert_eq([lamps.request, lamps.doors, lamps.turn], [true, false, &"left"], "Gespeichert, der Querverkehr hat noch Grün")
	for i in 30:
		junctions.tick(0.1)
	lamps = junctions.lamps(&"ct-a", &"sl-a")
	assert_eq([lamps.request, lamps.doors], [true, true], "Während der Räumzeit: A und T")
	for i in 30:
		junctions.tick(0.1)
	assert_eq(junctions.signal_state(&"ct-a", &"sl-a"), &"proceed")
	assert_false(junctions.lamps(&"ct-a", &"sl-a").request, "A erlischt mit der Fahrt")
	junctions.withdraw(&"ct-a", &"k1", &"sl-a", &"")
	junctions.tick(0.1)
	assert_eq(junctions.signal_state(&"ct-a", &"sl-a"), &"expect_stop", "F 4 vor F 0")
	for i in 45:
		junctions.tick(0.1)
	assert_eq(junctions.signal_state(&"ct-a", &"sl-a"), &"stop")
