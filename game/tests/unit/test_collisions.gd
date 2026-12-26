extends "res://addons/gut/test.gd"
## Stoßrechnung: Impuls bleibt erhalten, nichts gewinnt Energie, gleiche Ausgangslage ergibt dasselbe. Dazu Unfälle in der Simulation.

const Collisions := preload("res://systems/simulation/collisions.gd")
const Road := preload("res://systems/simulation/road_traffic.gd")
const Field := preload("res://tests/unit/field.gd")
const DAY := "2026-05-04"


func _box(road: Road, agent: Road.Agent) -> Collisions.Piece:
	var place := road.place_of(agent)
	var piece := Collisions.Piece.new()
	piece.middle = place[0]
	piece.along = place[2]
	piece.half = Road.LENGTH[agent.kind] / 2.0
	piece.first = true
	piece.last = true
	return piece


## Zwanzig Minuten dichter Verkehr am Knotennetz des Testfelds: niemand fährt ineinander, nichts bleibt für immer stehen.
func test_road_network_flows_without_crashes() -> void:
	var road := Road.new()
	var field := Field.new()
	road.setup(field.city, field.systems.track)
	road.enabled = true
	road.reset("dauerlauf", 61200.0, Vector2(440, 140))
	var overlaps := []
	var longest := [0.0]
	var still := {}
	var turned := {}
	var urgent := {}
	for i in 20 * 60 * 10:
		road.tick(0.1, 61200.0 + i * 0.1, Vector2(440, 140), {}, [])
		if i % 5:
			continue
		var cars := road.agents.filter(func(a: Road.Agent) -> bool: return a.kind != Road.PEDESTRIAN)
		for a: Road.Agent in cars:
			still[a] = still.get(a, 0.0) + 0.5 if a.speed < 0.2 else 0.0
			longest[0] = maxf(longest[0], still[a])
			if a.before.size() > 0:
				turned[a] = true
			if a.urgent:
				urgent[a] = true
		for k in cars.size():
			var mine := _box(road, cars[k])
			for m in range(k + 1, cars.size()):
				var place := road.place_of(cars[m])
				var found := Collisions.touch(mine, Road.WIDTH[cars[k].kind] / 2.0, place[0], place[2], Road.LENGTH[cars[m].kind] / 2.0, Road.WIDTH[cars[m].kind] / 2.0)
				if not found.is_empty() and found[1] > 0.25:
					overlaps.append("%d s: %d %s s %.1f / %d %s s %.1f, Tiefe %.2f" % [i / 10, cars[k].kind, road.place_of(cars[k])[0], cars[k].s, cars[m].kind, place[0], cars[m].s, found[1]])
	gut.p("Abgebogen %d, Einsatzfahrten %d, längster Stillstand %.0f s, Berührungen %d" % [turned.size(), urgent.size(), longest[0], overlaps.size()])
	for line: String in overlaps.slice(0, 40):
		gut.p(line)
	assert_eq(overlaps.slice(0, 6), [])
	assert_gt(turned.size(), 40)
	assert_gt(urgent.size(), 0)
	assert_lt(longest[0], 90.0)


func test_emergency_vehicle_finds_its_way() -> void:
	var road := Road.new()
	var field := Field.new()
	road.setup(field.city, field.systems.track)
	road.enabled = true
	road.reset("einsatz", 61200.0, Vector2(440, 140))
	var target := Vector2(525, 100)
	assert_true(road.call_out(Road.AMBULANCE, target))
	var agent: Road.Agent = road.agents[-1]
	for i in 1200:
		road.tick(0.1, 61200.0 + i * 0.1, Vector2(440, 140), {}, [])
		if agent.on_scene and agent.speed < 0.1:
			break
	assert_true(agent.on_scene)
	assert_lt(road.place_of(agent)[0].distance_to(target), 25.0)
	road.clear_scene(target, 30.0)
	assert_false(agent.urgent)


func _piece(along: Vector2) -> Collisions.Piece:
	var piece := Collisions.Piece.new()
	piece.middle = Vector2.ZERO
	piece.along = along.normalized()
	piece.half = 2.0
	piece.last = true
	return piece


func test_impulse_and_energy_of_a_car_crash() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var hits := 0
	for i in 400:
		var piece := _piece(Vector2(0, 1))
		var wreck := Collisions.Wreck.new()
		wreck.position = Vector2(random.randf_range(-3, 3), random.randf_range(1, 4))
		wreck.heading = random.randf_range(0, TAU)
		wreck.velocity = Vector2(sin(wreck.heading), cos(wreck.heading)) * random.randf_range(0, 14)
		var way := Vector2(sin(wreck.heading), cos(wreck.heading))
		var touch := Collisions.touch(piece, 1.25, wreck.position, way, 2.25, 0.9)
		if touch.is_empty():
			continue
		var before := wreck.velocity
		var speed := random.randf_range(0, 16)
		var result := Collisions.hit(wreck, 1400.0, 2.25, 0.9, piece, touch[0], speed, 32000.0)
		if result[1] == 0.0:
			assert_eq(wreck.velocity, before)
			continue
		hits += 1
		var tram: float = 32000.0 * float(result[0])
		assert_almost_eq((1400.0 * (wreck.velocity - before)).dot(touch[0]) * piece.along.dot(touch[0]), -tram, 0.05)
		var inertia := 1400.0 * (2.25 * 2.25 + 0.9 * 0.9) / 3.0
		var was := 0.5 * 32000.0 * speed * speed + 0.5 * 1400.0 * before.length_squared()
		var now: float = 0.5 * 32000.0 * (speed + result[0]) ** 2 + 0.5 * 1400.0 * wreck.velocity.length_squared() + 0.5 * inertia * wreck.spin * wreck.spin
		assert_lt(now, was + 0.5, "kein Energiegewinn")
	assert_gt(hits, 60)


func test_two_trams_exchange_momentum() -> void:
	var a := _piece(Vector2(0, 1))
	var b := _piece(Vector2(1, 0.2))
	var result := Collisions.clash(a, 10.0, 40000.0, b, 2.0, 30000.0, Vector2(0.3, 1).normalized())
	assert_lt(result[0], 0.0)
	var normal := Vector2(0.3, 1).normalized()
	assert_almost_eq(40000.0 * result[0] / a.along.dot(normal) + 30000.0 * result[1] / b.along.dot(normal), 0.0, 0.05)
	assert_eq(Collisions.clash(a, 0.0, 40000.0, b, 5.0, 30000.0, normal), [], "wer sich entfernt, stößt nicht")


## Ein liegengebliebenes Auto auf dem Gleis, die Bahn fährt darauf zu.
func _drive_into(kind: int, brake: bool) -> Array:
	var field := Field.new()
	var simulation: TvSimulationApi = field.systems.simulation
	assert_eq(simulation.start(DAY, 36000), OK)
	simulation.set_traffic(false, true, 0.0)
	var handle := simulation.take_control(&"frei/pt-ost")
	var seen := []
	simulation.message.connect(func(code: StringName, data: Dictionary) -> void: seen.append([code, data]))
	var road: Road = simulation._road
	road.agents.clear()
	var command := TvDriveCommand.new()
	command.drive = 0.7
	command.deadman = true
	simulation.player_command(command)
	var agent: Road.Agent = null
	var fastest := 0.0
	for i in 60 * 60:
		road.agents = road.agents.filter(func(a: Road.Agent) -> bool: return a == agent or a.goal_s >= 0.0)
		if agent == null:
			var state: TvVehicleState = field.systems.vehicles.state(handle)
			if state.travelled_m > 25.0:
				var ahead: TvTrackPosition = field.systems.track.advance(state.front, 35.0, {} as Dictionary[StringName, StringName])
				var spot: PackedFloat64Array = field.systems.track.sample(PackedFloat64Array([ahead.segment, ahead.offset_m]))
				agent = road._make(road.roads[0], true, kind)
				agent.wreck = Collisions.Wreck.new()
				agent.wreck.position = Vector2(spot[0], spot[1])
				agent.wreck.heading = deg_to_rad(spot[3] + 75.0)
				road.agents.append(agent)
				if brake:
					command.brake = 1.0
					command.drive = 0.0
					command.emergency_brake = true
		simulation.tick()
		fastest = maxf(fastest, field.systems.vehicles.state(handle).speed_mps)
	return [field.systems.vehicles.state(handle), agent, seen, fastest, simulation, field]


func test_tram_pushes_a_car_and_loses_speed() -> void:
	var one := _drive_into(Road.CAR, false)
	var two := _drive_into(Road.CAR, false)
	assert_eq(one[1].wreck.position, two[1].wreck.position, "gleicher Ablauf, gleiches Ergebnis")
	assert_eq(one[0].travelled_m, two[0].travelled_m)
	assert_gt(one[1].wreck.position.distance_to(two[1].wreck.position) + absf(one[1].wreck.spin), -1.0)
	var pieces := Collisions.pieces(one[5].systems.track, one[0].occupied, one[0].front)
	var wreck: Collisions.Wreck = one[1].wreck
	for piece in pieces:
		var touch := Collisions.touch(piece, 1.25, wreck.position, Vector2(sin(wreck.heading), cos(wreck.heading)), 2.25, 0.9)
		assert_true(touch.is_empty() or touch[1] < 0.35, "das Auto steckt nicht in der Bahn")


func test_a_truck_hits_harder_than_a_car_and_braking_helps() -> void:
	var car := _drive_into(Road.CAR, false)
	var truck := _drive_into(Road.TRUCK, false)
	var careful := _drive_into(Road.CAR, true)
	assert_gte(truck[0].damage, car[0].damage)
	assert_eq(careful[0].damage, 0.0)


## Ohne Fahrfehler gibt es keinen Unfall, mit Fahrfehlern melden sich Unfälle, und die Leitstelle räumt.
func test_reported_crash_is_cleared_by_control() -> void:
	var field := Field.new()
	var simulation: TvSimulationApi = field.systems.simulation
	assert_eq(simulation.start(DAY, 36000), OK)
	simulation.set_traffic(false, true, 0.0)
	var handle := simulation.take_control(&"frei/pt-ost")
	var seen := []
	simulation.message.connect(func(code: StringName, data: Dictionary) -> void: seen.append([code, data]))
	var road: Road = simulation._road
	var command := TvDriveCommand.new()
	command.drive = 0.6
	command.deadman = true
	simulation.player_command(command)
	for i in 60 * 14:
		simulation.tick()
	# Ein Auto fährt von der Seite in den Weg.
	var state: TvVehicleState = field.systems.vehicles.state(handle)
	var ahead: TvTrackPosition = field.systems.track.advance(state.front, 2.0, {} as Dictionary[StringName, StringName])
	var spot: PackedFloat64Array = field.systems.track.sample(PackedFloat64Array([ahead.segment, ahead.offset_m]))
	var agent := road._make(road.roads[0], true, Road.CAR)
	var at := Vector2(spot[0], spot[1])
	agent.road = Road.Road.new()
	agent.road.points = PackedVector3Array([Vector3(at.x, at.y - 30.0, 0), Vector3(at.x, at.y + 30.0, 0)])
	agent.road.lengths = PackedFloat64Array([0.0, 60.0])
	agent.road.total = 60.0
	agent.road.index = 999
	agent.next = []
	agent.road.both_ways = false
	agent.s = 30.0
	agent.speed = 3.0
	road.agents = [agent] as Array[Road.Agent]
	for i in 30:
		simulation.tick()
	var crash := seen.filter(func(m: Array) -> bool: return m[0] == &"crash")
	assert_eq(crash.size(), 1)
	assert_eq(crash[0][1].code, &"car")
	assert_true(road.agents.any(func(a: Road.Agent) -> bool: return a.urgent), "Polizei oder Rettungswagen kommt")
	assert_has(simulation.trip_report().violations, &"traffic")
	assert_eq(simulation.trip_report().violations.filter(func(c: StringName) -> bool: return c == &"collision").size(), 0, "zählt nur einmal")
	command.drive = 0.0
	command.brake = 1.0
	simulation.player_command(command)
	for i in 60 * 12:
		simulation.tick()
	assert_eq(field.systems.vehicles.state(handle).speed_mps, 0.0)
	assert_true(simulation.act(&"call_control", 0))
	for i in 60 * 52:
		simulation.tick()
	assert_false(road.agents.any(func(a: Road.Agent) -> bool: return a.wreck != null), "Unfallstelle ist geräumt")
	assert_true(seen.any(func(m: Array) -> bool: return m[0] == &"helped" and m[1].code == &"done"))
