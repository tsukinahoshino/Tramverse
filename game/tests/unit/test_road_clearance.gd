extends "res://addons/gut/test.gd"
const Road := preload("res://systems/simulation/road_traffic.gd")

func _rail(traffic: Road, x: float, y: float, body: String, surface: String, z := 0.0) -> void:
	for m in range(0, 61, 2):
		var p := Vector2(x, y + m)
		var cell := Vector2i(floori(p.x / Road.GRID_M), floori(p.y / Road.GRID_M))
		traffic._grid.get_or_add(cell, []).append([0, float(m), p, Vector2(0, 1), z, body, surface])

func _way(x: float, east := false) -> Road.Road:
	var road := Road.Road.new()
	road.points = PackedVector3Array([Vector3(x, 0, 0), Vector3(x + (60 if east else 0), 0 if east else 60, 0)])
	road.lengths = PackedFloat64Array([0, 60])
	road.total = 60.0
	road.detailed = true
	return road

func test_babelsberg_adjacent_rail_blocks_only_unsafe_lane() -> void:
	var traffic := Road.new()
	var road := _way(0)
	traffic.roads = [road]
	_rail(traffic, 3.34, 0, "separate", "unknown")
	traffic._guard_roads()
	assert_eq(road.permitted, [false, true], "adjacent rail cannot carry cars; legal opposite lane stays")
	assert_true(road.careful)
	traffic.enabled = true
	traffic.reset("Babelsberg", 12*3600.0, Vector2(0,30))
	var safe_seen := 0
	var unsafe := 0
	for i in 400:
		traffic.tick(0.1, 12*3600.0, Vector2(0,30), {}, [])
		for agent in traffic.agents:
			safe_seen += 1
			unsafe += int(agent.forward)
	assert_eq(unsafe,0)
	assert_gt(safe_seen,0)

func test_grass_protected_even_on_centreline() -> void:
	var traffic := Road.new()
	var road := _way(0)
	traffic.roads = [road]
	_rail(traffic, 0, 0, "separate", "grass")
	traffic._guard_roads()
	assert_eq(road.permitted, [false, false])

func test_shared_paved_and_transverse_crossing_remain() -> void:
	var traffic := Road.new()
	var shared := _way(0)
	var crossing := _way(-30, true)
	traffic.roads = [shared,crossing]
	_rail(traffic, 0, 0, "street", "asphalt")
	traffic._guard_roads()
	assert_eq(shared.permitted, [true,true])
	assert_eq(crossing.permitted,[true,true])

func test_four_lanes_outside_track_and_bridge() -> void:
	var traffic := Road.new()
	var road := _way(0)
	road.lane_offsets = [5.0,5.0]
	road.width_m = 13.3
	traffic.roads = [road]
	_rail(traffic, 0, 0, "independent", "ballast")
	_rail(traffic, 5,0,"independent","ballast", 6.0)
	traffic._guard_roads()
	assert_eq(road.permitted,[true,true])

func test_emergency_cannot_pull_onto_reservation() -> void:
	var traffic := Road.new()
	var road := _way(0)
	traffic.roads = [road]
	_rail(traffic,4.75,0,"separate","unknown")
	traffic._guard_roads()
	assert_eq(road.permitted,[true,true])
	assert_true(road.careful)
	var agent := TrafficAgent(road)
	agent.pull = 1.0
	assert_eq(traffic._side(agent,road,true),1.75)

func TrafficAgent(road: Road.Road) -> Road.Agent:
	var agent := Road.Agent.new()
	agent.road = road
	return agent
