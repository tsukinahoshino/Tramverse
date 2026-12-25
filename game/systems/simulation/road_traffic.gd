extends RefCounted
## Autos, Busse und Fußgänger auf den Straßen des Pakets (Tabelle road). An gesteuerten Kreuzungen halten sie bei Gelb
## und Rot, an den anderen, wenn eine Bahn kommt oder dort steht. Menge, Tempo, Busanteil und Spurlage sind Annahmen.
## Bahnen bremsen nicht für sie: Der Querverkehr gibt nach.

const CAR := 0
const BUS := 1
const PEDESTRIAN := 2

## Nur so nah am Mittelpunkt wird Verkehr geführt, so viele höchstens.
const RANGE_M := 300.0
const MAX_CARS := 40
const MAX_WALKERS := 50
const LANE_M := 1.75
const STOP_LINE_M := 2.0
## So nah darf eine fahrende Bahn an einer Kreuzung ohne Steuerung sein, bevor der Querverkehr wartet.
const APPROACH_M := 45.0
const ACCELERATION := 1.6
const BRAKING := 2.5
## Verkehrsdichte je Stunde.
const DAY := [0.15, 0.1, 0.1, 0.1, 0.15, 0.35, 0.75, 1.0, 0.9, 0.7, 0.65, 0.7, 0.8, 0.75, 0.75, 0.9, 1.0, 1.0, 0.8, 0.6, 0.45, 0.35, 0.25, 0.2]


class Road:
	var foot := false
	var speed := 8.3
	var both_ways := true
	var points: PackedVector3Array
	var lengths: PackedFloat64Array
	var total := 0.0
	var crossings: Array = []  # [Kreuzung, von, bis]
	var middle := Vector2.ZERO
	var wait := [0.0, 0.0]


class Agent:
	var road: Road
	var kind := CAR
	var forward := true
	var s := 0.0
	var speed := 0.0
	var cruise := 0.0
	var offset := 0.0
	var look := 0


var enabled := false
var roads: Array[Road] = []
var agents: Array[Agent] = []
## Kreuzung -> {position: Vector2, spans: PackedFloat64Array}
var _crossings := {}
var _rng := RandomNumberGenerator.new()


func setup(city: TvCityPackage, track: TvTrackApi) -> void:
	roads.clear()
	agents.clear()
	_crossings.clear()
	if city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'road'").is_empty():
		return
	for row in city.rows("SELECT id, kind, speed_kmh, both_ways, points FROM road ORDER BY id"):
		var road := Road.new()
		road.foot = row.kind == "foot"
		road.speed = 1.3 if road.foot else (row.speed_kmh if row.speed_kmh != null else 30.0) / 3.6
		road.both_ways = row.both_ways == 1
		for p: Array in JSON.parse_string(row.points):
			road.points.append(Vector3(p[0], p[1], p[2]))
		for i in road.points.size():
			if i > 0:
				road.total += Vector2(road.points[i].x, road.points[i].y).distance_to(Vector2(road.points[i - 1].x, road.points[i - 1].y))
			road.lengths.append(road.total)
		for item in city.rows("SELECT crossing_id, from_m, to_m FROM road_crossing WHERE road_id = ? ORDER BY seq", [row.id]):
			road.crossings.append([StringName(item.crossing_id), item.from_m, item.to_m])
		var half := road.total / 2.0
		road.middle = _point(road, half)[0]
		if road.total > 1.0:
			roads.append(road)
	for row in city.rows("SELECT crossing_id, segment_id, from_m, to_m FROM crossing_track ORDER BY crossing_id, seq"):
		var id := StringName(row.crossing_id)
		var index := track.segment_index(row.segment_id)
		var item: Dictionary = _crossings.get_or_add(id, {"spans": PackedFloat64Array(), "position": Vector2.ZERO, "count": 0})
		item.spans.append_array(PackedFloat64Array([index, row.from_m, row.to_m]))
		var at := track.sample(PackedFloat64Array([index, (row.from_m + row.to_m) / 2.0]))
		item.position = (item.position * item.count + Vector2(at[0], at[1])) / (item.count + 1)
		item.count += 1


func reset(seed_text: String, second: float, focus: Vector2) -> void:
	_rng.seed = hash(seed_text)
	agents.clear()
	for road in roads:
		road.wait = [_rng.randf_range(0.0, 8.0), _rng.randf_range(0.0, 8.0)]
	if enabled:
		for i in 200:
			tick(0.1, second, focus, {}, [])


## trams: je Bahn [Position, Richtung, Tempo, Belegung].
func tick(delta_s: float, second: float, focus: Vector2, road_states: Dictionary, trams: Array) -> void:
	if not enabled:
		return
	var density: float = DAY[floori(second / 3600.0) % 24]
	_spawn(delta_s, density, focus)
	var closed := {}
	for id: StringName in _crossings:
		closed[id] = road_states.get(id, &"go") != &"go" or not road_states.has(id) and _tram_near(_crossings[id], trams)
	var lanes := {}
	for agent in agents:
		lanes.get_or_add([agent.road, agent.forward], []).append(agent)
	for lane: Array in lanes.values():
		lane.sort_custom(func(a: Agent, b: Agent) -> bool: return a.s > b.s)
		var leader: Agent = null
		for agent: Agent in lane:
			_move(agent, leader, closed, delta_s)
			leader = agent
	var i := agents.size() - 1
	while i >= 0:
		var agent := agents[i]
		if agent.s >= agent.road.total or agent.road.middle.distance_to(focus) > RANGE_M + 60.0:
			agents.remove_at(i)
		i -= 1


func _spawn(delta_s: float, density: float, focus: Vector2) -> void:
	var cars := 0
	var walkers := 0
	for agent in agents:
		if agent.kind == PEDESTRIAN:
			walkers += 1
		else:
			cars += 1
	for road in roads:
		if road.middle.distance_to(focus) > RANGE_M:
			continue
		for way in 2 if road.both_ways or road.foot else 1:
			road.wait[way] -= delta_s * density
			if road.wait[way] > 0.0:
				continue
			road.wait[way] = _rng.randf_range(6.0, 30.0) if road.foot else _rng.randf_range(4.0, 25.0)
			if road.foot and walkers >= MAX_WALKERS or not road.foot and cars >= MAX_CARS:
				continue
			var forward: bool = way == 0
			if agents.any(func(a: Agent) -> bool: return a.road == road and a.forward == forward and a.s < 14.0 and a.kind != PEDESTRIAN):
				continue
			var agent := Agent.new()
			agent.road = road
			agent.forward = forward
			agent.kind = PEDESTRIAN if road.foot else BUS if _rng.randf() < 0.07 else CAR
			agent.cruise = road.speed * _rng.randf_range(0.85, 1.05)
			agent.speed = agent.cruise
			agent.offset = _rng.randf_range(-1.0, 1.0) if road.foot else LANE_M
			agent.look = _rng.randi_range(0, 7)
			agents.append(agent)
			if road.foot:
				walkers += 1
			else:
				cars += 1


func _tram_near(crossing: Dictionary, trams: Array) -> bool:
	for tram: Array in trams:
		var spans: PackedFloat64Array = tram[3]
		var zone: PackedFloat64Array = crossing.spans
		for i in range(0, spans.size(), 3):
			for j in range(0, zone.size(), 3):
				if spans[i] == zone[j] and spans[i + 2] > zone[j + 1] - 1.0 and spans[i + 1] < zone[j + 2] + 1.0:
					return true
		var to: Vector2 = crossing.position - tram[0]
		if tram[2] > 0.3 and to.length() < APPROACH_M and to.dot(tram[1]) > 0.0:
			return true
	return false


func _move(agent: Agent, leader: Agent, closed: Dictionary, delta_s: float) -> void:
	var allowed := agent.cruise
	var length := 0.5 if agent.kind == PEDESTRIAN else 11.0 if agent.kind == BUS else 4.5
	var front := agent.s
	for item: Array in agent.road.crossings:
		var from: float = item[1] if agent.forward else agent.road.total - item[2]
		var line := from - STOP_LINE_M - length / 2.0
		# Wer schon hinter der Haltlinie ist, räumt.
		if closed.get(item[0], false) and front <= line + 0.3 and line - front >= agent.speed * agent.speed / (2.0 * 5.0) - 0.5:
			allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(line - front, 0.0)))
			break
	if leader != null and agent.kind != PEDESTRIAN:
		var ahead := leader.s - (11.0 if leader.kind == BUS else 4.5) - 2.0 - agent.s
		allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(ahead, 0.0)))
	agent.speed = move_toward(agent.speed, allowed, (ACCELERATION if allowed > agent.speed else 2.0 * BRAKING) * delta_s)
	agent.s += agent.speed * delta_s


## [Ort, Höhe, Richtung] an der Stelle d der Straße.
func _point(road: Road, d: float) -> Array:
	var i := 1
	while i < road.points.size() - 1 and road.lengths[i] < d:
		i += 1
	var a := road.points[i - 1]
	var b := road.points[i]
	var span := road.lengths[i] - road.lengths[i - 1]
	var t := 0.0 if span <= 0.0 else clampf((d - road.lengths[i - 1]) / span, 0.0, 1.0)
	var direction := Vector2(b.x - a.x, b.y - a.y).normalized()
	return [Vector2(a.x, a.y).lerp(Vector2(b.x, b.y), t), lerpf(a.z, b.z, t), direction]


## Zum Zeichnen: je Teilnehmer Art, Ost, Nord, Höhe, Azimut, Farbwahl wie in TvSnapshot.agents.
func picture() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for agent in agents:
		var at := _point(agent.road, agent.s if agent.forward else agent.road.total - agent.s)
		var direction: Vector2 = at[2] if agent.forward else -at[2]
		var right := Vector2(direction.y, -direction.x)
		var position: Vector2 = at[0] + right * agent.offset
		out.append_array(PackedFloat64Array([agent.kind, position.x, position.y, at[1], fposmod(rad_to_deg(atan2(direction.x, direction.y)), 360.0), agent.look]))
	return out
