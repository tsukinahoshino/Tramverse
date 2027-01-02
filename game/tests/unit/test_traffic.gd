extends "res://addons/gut/test.gd"
## KI-Verkehr, Fahrgäste, Straßenverkehr und Überwachung auf dem erfundenen Testfeld.

const Field := preload("res://tests/unit/field.gd")
const RoadTraffic := preload("res://systems/simulation/road_traffic.gd")
const DAY := "2026-05-04"

var field: Field
var simulation: TvSimulationApi
var messages: Array = []


func before_each() -> void:
	field = Field.new()
	simulation = field.systems.simulation
	messages = []
	simulation.message.connect(func(kind: StringName, data: Dictionary) -> void: messages.append([kind, data]))


func _run(seconds: float, each := Callable()) -> void:
	for i in roundi(seconds * 60.0):
		simulation.tick()
		if each.is_valid() and i % 30 == 0:
			each.call()


## Zwei Fahrzeuge dürfen sich nie überlappen und nie in Gegenrichtung im selben eingleisigen Abschnitt stehen.
func _conflicts(snap: TvSnapshot) -> Array:
	var out := []
	var section: Array = field.city.rows("SELECT segment_id FROM single_track_segment").map(
		func(r: Dictionary) -> int: return field.systems.track.segment_index(r.segment_id))
	var inside := {}
	for i in snap.vehicles.size():
		var a := snap.vehicles[i].occupied
		for k in range(0, a.size(), 3):
			if section.has(int(a[k])):
				var forward := snap.vehicles[i].front.facing_forward
				inside[i] = forward
		for j in range(i + 1, snap.vehicles.size()):
			var b := snap.vehicles[j].occupied
			for k in range(0, a.size(), 3):
				for m in range(0, b.size(), 3):
					if int(a[k]) == int(b[m]) and a[k + 1] < b[m + 2] - 0.5 and b[m + 1] < a[k + 2] - 0.5:
						out.append("Überlappung %s %s" % [snap.vehicles[i].course_id, snap.vehicles[j].course_id])
	if inside.size() > 1 and inside.values().min() != inside.values().max():
		out.append("Gegenverkehr im eingleisigen Abschnitt")
	return out


## Autos und Busse, deren Mitte in einem Wagen liegt.
func _cars_inside(snap: TvSnapshot) -> Array:
	var out := []
	for v in snap.vehicles:
		for k in range(0, v.occupied.size(), 3):
			var at := v.occupied[k + 1]
			while at <= v.occupied[k + 2]:
				var spot := field.systems.track.sample(PackedFloat64Array([v.occupied[k], at]))
				for i in range(0, snap.agents.size(), TvSnapshot.AGENT_STRIDE):
					if snap.agents[i] != 2.0 and absf(snap.agents[i + 1] - spot[0]) < 1.6 and absf(snap.agents[i + 2] - spot[1]) < 1.6:
						out.append("Auto in %s bei %.0f/%.0f" % [v.course_id, spot[0], spot[1]])
				at += 2.0
	return out


func test_ai_runs_the_timetable_without_conflicts() -> void:
	assert_eq(simulation.start(DAY, 18000 - 45), OK)
	simulation.set_traffic(true, true, 1.0)
	var found := []
	var seen := {}
	var most_agents := [0]
	var moved := {}
	_run(780.0, func() -> void:
		var snap := simulation.snapshot()
		found.append_array(_conflicts(snap))
		found.append_array(_cars_inside(snap))
		most_agents[0] = maxi(most_agents[0], snap.agents.size() / TvSnapshot.AGENT_STRIDE)
		for v in snap.vehicles:
			seen[v.course_id] = true
			moved[v.course_id] = maxf(moved.get(v.course_id, 0.0), v.travelled_m))
	assert_eq(found.slice(0, 5), [], "keine Konflikte")
	assert_eq(seen.size(), 2, "beide Kurse sind unterwegs")
	assert_gt(moved.values().min(), 900.0, "jeder Kurs ist mindestens eine Fahrt gefahren")
	assert_gt(most_agents[0], 0, "Autos und Fußgänger auf den Straßen")
	var delays: Array = [&"co-1", &"co-2"].map(func(c: StringName) -> int: return field.systems.timetable.delay_s(c))
	gut.p("Verspätungen der KI nach 13 Minuten: %s s" % str(delays))
	assert_lt(delays.max(), 240, "die KI hält den Fahrplan ungefähr")


func test_passengers_board_and_load_the_tram() -> void:
	assert_eq(simulation.start(DAY, 8 * 3600), OK)
	simulation.set_traffic(false, false, 2.0)
	var handle := simulation.take_control(&"frei/pt-ost")
	assert_gte(handle, 0)
	var command := TvDriveCommand.new()
	command.doors_release = true
	simulation.player_command(command)
	_run(12.0)
	var view := simulation.snapshot().guidance
	assert_gt(view.on_board, 0, "Fahrgäste sind eingestiegen")
	assert_gt(field.systems.vehicles.state(handle).mass_kg, 32000.0, "die Masse steigt mit den Fahrgästen")


func test_supervision_reports_speeding_and_score() -> void:
	assert_eq(simulation.start(DAY, 36000), OK)
	assert_gte(simulation.take_control(&"frei/pt-ost"), 0)
	var command := TvDriveCommand.new()
	command.drive = 1.0
	simulation.player_command(command)
	_run(40.0)
	var codes := messages.filter(func(m: Array) -> bool: return m[0] == &"violation").map(func(m: Array) -> StringName: return m[1].code)
	assert_has(codes, &"speed")
	var report := simulation.trip_report()
	assert_lt(report.score, 100)
	assert_has(report.violations, &"speed")


func test_weather_sets_the_rail_and_the_snapshot() -> void:
	assert_eq(simulation.start(DAY, 36000), OK)
	simulation.set_weather(&"fog")
	var snap := simulation.snapshot()
	assert_eq(snap.weather, &"fog")
	assert_eq(snap.rail, &"rain")
	simulation.set_weather(&"snow")
	assert_eq(simulation.snapshot().rail, &"snow")


func test_traffic_state_survives_saving() -> void:
	assert_eq(simulation.start(DAY, 18000 - 45), OK)
	simulation.set_traffic(true, false, 1.0)
	_run(90.0)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(simulation.save_state()))
	var one: TvSimulationApi = Field.new().systems.simulation
	var two: TvSimulationApi = Field.new().systems.simulation
	assert_eq(one.load_state(saved), OK)
	assert_eq(two.load_state(saved), OK)
	for i in 600:
		one.tick()
		two.tick()
	var a := one.snapshot()
	var b := two.snapshot()
	assert_eq(a.vehicles.size(), b.vehicles.size())
	for i in a.vehicles.size():
		assert_eq(a.vehicles[i].frames, b.vehicles[i].frames, "geladene Stände laufen gleich weiter")
	assert_eq(a.vehicles.size(), simulation.snapshot().vehicles.size())


## Straßen kennen einander als Anschluss. Nach der Fahrt muss trotzdem jede aus dem Speicher verschwinden.
func test_roads_leave_the_memory() -> void:
	var traffic := RoadTraffic.new()
	var field := Field.new()
	traffic.setup(field.city, field.systems.track)
	# Im Kreis verbunden, auch wenn die Testdaten nur offene Enden haben
	traffic.roads[0].ends[0].append([traffic.roads[-1], true, "kn", ""])
	traffic.roads[-1].ends[1].append([traffic.roads[0], false, "kn", ""])
	var left := traffic.roads.map(func(road: Object) -> WeakRef: return weakref(road))
	assert_gt(left.size(), 1)
	traffic = null
	assert_eq(left.filter(func(road: WeakRef) -> bool: return road.get_ref() != null).size(), 0)
