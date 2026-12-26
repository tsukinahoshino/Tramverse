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
## Ohne Steuerung wartet der Querverkehr, wenn eine Bahn den Übergang erreicht, bevor er ihn geräumt hätte, mindestens
## aber in dieser Zeit. Steht sie mit geschlossenen Türen, kann sie jederzeit anfahren, dann zählt der Mindestabstand.
const APPROACH_S := 8.0
const APPROACH_MAX_S := 16.0
## Damit rechnet der Querverkehr: Die Bahn beschleunigt so, aus dem Halt kommen die Türen dazu.
const TRAM_ACCELERATION := 1.0
const TRAM_DOORS_S := 4.0
## Reserve beim Räumen, wer aus dem Stand anfährt, braucht mehr.
const CLEAR_S := 3.0
const CLEAR_FROM_REST_S := 6.0
const APPROACH_MIN_M := 25.0
## Liegen zwei Gleise auf einer Straße dichter beieinander, passt kein Fahrzeug dazwischen. Dann wartet es vor beiden.
const ROOM_CAR_M := 16.0
const ROOM_FOOT_M := 3.0
## So nah an der Straßenmitte zählt ein Gleis als gekreuzt, auch wenn die Daten dort keinen Übergang nennen: Spurversatz
## und je eine halbe Breite von Bus und Bahn. Darf GRID_M nicht übersteigen.
const TRACK_M := 4.2
const GRID_M := 4.5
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
	var crossings: Array = []  # [Übergänge, von, bis]: dicht liegende sind zusammengefasst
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
## Übergang -> Gleisstücke [Segment, von, bis, …]
var _crossings := {}
## Segment -> [[von, bis, Übergang]]
var _on_segment := {}
var _track: TvTrackApi
## Übergang -> Sekunden, bis eine Bahn dort ist. 0, wenn sie darauf steht oder jederzeit kommen kann.
var _near := {}
var _count := 0
var _rng := RandomNumberGenerator.new()


func setup(city: TvCityPackage, track: TvTrackApi) -> void:
	roads.clear()
	agents.clear()
	_crossings.clear()
	_on_segment.clear()
	_track = track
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
			road.crossings.append([[StringName(item.crossing_id)], item.from_m, item.to_m])
		var half := road.total / 2.0
		road.middle = _point(road, half)[0]
		if road.total > 1.0:
			roads.append(road)
	for row in city.rows("SELECT crossing_id, segment_id, from_m, to_m FROM crossing_track ORDER BY crossing_id, seq"):
		var id := StringName(row.crossing_id)
		var index := track.segment_index(row.segment_id)
		_add_span(id, index, row.from_m, row.to_m)
	_find_tracks(city)
	for road in roads:
		_merge(road)


func _add_span(id: StringName, segment: int, from: float, to: float) -> void:
	(_crossings.get_or_add(id, []) as Array).append_array([segment, from, to])
	_on_segment.get_or_add(segment, []).append([from, to, id])


## Gleise, die eine Straße kreuzt, ohne dass die Daten dort einen Übergang nennen: Auch da lässt man die Bahn vor.
func _find_tracks(city: TvCityPackage) -> void:
	var grid := {}
	for row in city.rows("SELECT idx FROM segment ORDER BY idx"):
		var at := 0.0
		var length := _track.segment_length_m(row.idx)
		while at <= length:
			var spot := _track.sample(PackedFloat64Array([row.idx, at]))
			grid.get_or_add(Vector2i(floori(spot[0] / GRID_M), floori(spot[1] / GRID_M)), []).append([row.idx, at, Vector2(spot[0], spot[1])])
			at += 2.0
	for number in roads.size():
		var road := roads[number]
		# Segment -> [Straße von, Straße bis, Gleis von, Gleis bis]
		var found := {}
		for step in ceili(road.total) + 1:
			var here: Vector2 = _point(road, minf(step, road.total))[0]
			var cell := Vector2i(floori(here.x / GRID_M), floori(here.y / GRID_M))
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					for item: Array in grid.get(cell + Vector2i(dx, dy), []):
						if here.distance_to(item[2]) > TRACK_M:
							continue
						var range_of: Array = found.get_or_add(item[0], [float(step), float(step), item[1], item[1]])
						range_of[1] = float(step)
						range_of[2] = minf(range_of[2], item[1])
						range_of[3] = maxf(range_of[3], item[1])
		for segment: int in found:
			var part: Array = found[segment]
			var known := road.crossings.any(func(c: Array) -> bool:
				return _crossings.get(c[0][0], []).size() >= 3 and _crossings[c[0][0]][0] == segment and part[2] < _crossings[c[0][0]][2] and part[3] > _crossings[c[0][0]][1])
			if known:
				continue
			var id := StringName("gleis/%d/%d" % [number, segment])
			_add_span(id, segment, part[2] - 3.0, part[3] + 3.0)
			road.crossings.append([[id], maxf(part[0] - 1.0, 0.0), minf(part[1] + 1.0, road.total)])


func _merge(road: Road) -> void:
	road.crossings.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var room := ROOM_FOOT_M if road.foot else ROOM_CAR_M
	var out := []
	for item: Array in road.crossings:
		if not out.is_empty() and item[1] - out[-1][2] < room:
			out[-1][0].append_array(item[0])
			out[-1][2] = maxf(out[-1][2], item[2])
		else:
			out.append(item)
	road.crossings = out


func reset(seed_text: String, second: float, focus: Vector2) -> void:
	_rng.seed = hash(seed_text)
	agents.clear()
	for road in roads:
		road.wait = [_rng.randf_range(0.0, 8.0), _rng.randf_range(0.0, 8.0)]
	if enabled:
		for i in 200:
			tick(0.1, second, focus, {}, [])


## trams: je Bahn [Spitze, Tempo, Belegung, Weichenlagen auf ihrem Weg, Türen offen].
func tick(delta_s: float, second: float, focus: Vector2, road_states: Dictionary, trams: Array) -> void:
	if not enabled:
		return
	var density: float = DAY[floori(second / 3600.0) % 24]
	var closed := {}
	if _count % 6 == 0:
		_find_near(trams)
	_count += 1
	for id: StringName in _crossings:
		closed[id] = (0.0 if road_states[id] != &"go" else INF) if road_states.has(id) else _near.get(id, INF)
	_spawn(delta_s, density, focus, closed)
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


func _spawn(delta_s: float, density: float, focus: Vector2, closed: Dictionary) -> void:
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
			# Beginnt die Straße dicht vor dem Gleis, kommt nur jemand dazu, wenn frei ist.
			if _blocked_at_start(agent, closed):
				continue
			agent.offset = _rng.randf_range(-1.0, 1.0) if road.foot else LANE_M
			agent.look = _rng.randi_range(0, 7)
			agents.append(agent)
			if road.foot:
				walkers += 1
			else:
				cars += 1


func _length(agent: Agent) -> float:
	return 0.5 if agent.kind == PEDESTRIAN else 11.0 if agent.kind == BUS else 4.5


func _shut(agent: Agent, item: Array, closed: Dictionary) -> bool:
	var clear: float = (item[2] - item[1] + _length(agent)) / agent.cruise + (CLEAR_S if agent.speed > agent.cruise / 2.0 else CLEAR_FROM_REST_S)
	var needed := clampf(clear, APPROACH_S, APPROACH_MAX_S)
	return item[0].any(func(id: StringName) -> bool: return closed.get(id, INF) < needed)


## Weg bis zum Gleis, auf dem noch angehalten werden kann.
func _stopping_m(agent: Agent) -> float:
	return agent.speed * agent.speed / (4.0 * BRAKING)


func _blocked_at_start(agent: Agent, closed: Dictionary) -> bool:
	for item: Array in agent.road.crossings:
		var from: float = item[1] if agent.forward else agent.road.total - item[2]
		if _shut(agent, item, closed) and from - _length(agent) / 2.0 - STOP_LINE_M < _stopping_m(agent):
			return true
	return false


func _find_near(trams: Array) -> void:
	_near.clear()
	for tram: Array in trams:
		var spans: PackedFloat64Array = tram[2]
		for i in range(0, spans.size(), 3):
			for part: Array in _on_segment.get(int(spans[i]), []):
				if spans[i + 2] > part[0] - 1.0 and spans[i + 1] < part[1] + 1.0:
					_near[part[2]] = 0.0
		var sudden := 0.0 if tram[4] else APPROACH_MIN_M
		var speed: float = tram[1]
		var reach := speed * APPROACH_MAX_S + TRAM_ACCELERATION * APPROACH_MAX_S * APPROACH_MAX_S / 2.0
		var at: TvTrackPosition = tram[0]
		var passed := 0.0
		while passed < reach:
			for part: Array in _on_segment.get(at.segment, []):
				var gap: float = part[0] - at.offset_m if at.facing_forward else at.offset_m - part[1]
				var far: float = part[1] - at.offset_m if at.facing_forward else at.offset_m - part[0]
				if far > 0.0 and passed + gap < reach:
					var way := passed + gap
					var eta := 0.0
					if way > 0.0 and way >= sudden:
						eta = (sqrt(speed * speed + 2.0 * TRAM_ACCELERATION * way) - speed) / TRAM_ACCELERATION + (TRAM_DOORS_S if tram[4] else 0.0)
					_near[part[2]] = minf(_near.get(part[2], INF), eta)
			var room := _track.segment_length_m(at.segment) - at.offset_m if at.facing_forward else at.offset_m
			var next := _track.advance(at, room + 1e-6, tram[3])
			if next.segment == at.segment:
				break
			passed += room
			at = next


func _move(agent: Agent, leader: Agent, closed: Dictionary, delta_s: float) -> void:
	var allowed := agent.cruise
	var length := _length(agent)
	var front := agent.s
	for item: Array in agent.road.crossings:
		var from: float = item[1] if agent.forward else agent.road.total - item[2]
		var to: float = item[2] if agent.forward else agent.road.total - item[1]
		var line := from - STOP_LINE_M - length / 2.0
		# Wer auf dem Gleis ist oder nicht mehr davor anhalten kann, räumt.
		var gap := from - front - length / 2.0
		if gap <= 0.0 or gap < _stopping_m(agent) - 0.1:
			continue
		var shut := _shut(agent, item, closed)
		# Niemand fährt auf die Gleise, wenn dahinter kein Platz ist.
		if not shut and leader != null and agent.kind != PEDESTRIAN:
			shut = leader.speed < 2.0 and leader.s > from and leader.s - (11.0 if leader.kind == BUS else 4.5) < to + length
		if shut:
			allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(line - front, 0.0)))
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
		out.append_array(PackedFloat64Array([agent.kind, position.x, position.y, at[1], fposmod(rad_to_deg(atan2(direction.x, direction.y)), 360.0), agent.look, 0, 0]))
	return out
