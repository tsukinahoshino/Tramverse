extends RefCounted
## Autos, Busse, Lkw, Einsatzfahrzeuge und Fußgänger auf den Straßen des Pakets (Tabellen road, road_crossing, road_link). An gesteuerten
## Kreuzungen halten sie bei Gelb und Rot, an den anderen, wenn eine Bahn kommt oder dort steht. An Knoten biegen sie ab und beachten die
## Vorfahrt. Menge, Tempo, Mischung, Spurlage, Ampelplan und Einsätze sind Annahmen. Fahrfehler gibt es nur, wenn errors über 0 liegt.
## Stöße mit Bahnen rechnet collisions.gd.

const Collisions := preload("res://systems/simulation/collisions.gd")

const CAR := 0
const BUS := 1
const PEDESTRIAN := 2
const VAN := 3
const TRUCK := 4
const AMBULANCE := 5
const FIRE := 6
const POLICE := 7
## Je Art Länge, Breite und Masse, gerundete Annahmen.
const LENGTH := [4.5, 11.0, 0.5, 5.6, 8.5, 6.2, 8.0, 4.7]
const WIDTH := [1.8, 2.5, 0.5, 2.0, 2.5, 2.1, 2.5, 1.85]
const MASS := [1400.0, 14000.0, 75.0, 2600.0, 11000.0, 4500.0, 14000.0, 1900.0]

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
const ROAD_CELL_M := 128.0
## Tram half-width (1.35) + widest road vehicle half-width (1.25) + modelling buffer.
const PROTECTED_CLEAR_M := 2.95
const ADJACENT_AXIS_M := 2.8
const PARALLEL_DOT := 0.94
const ACCELERATION := 1.6
const BRAKING := 2.5
## Jeder entscheidet nur bei jedem dritten Tick neu, gefahren wird in jedem.
const THINK := 3
## Wer so viel höher oder tiefer ist, fährt auf oder unter einer Brücke.
const LEVEL_M := 2.5
## So weit neben der Fahrspur ist ein Gleis frei, und so nah liegt es darin.
const MERGE_FREE_M := 2.6
const MERGE_IN_M := 2.0
## Nach so langem Warten am Übergang reicht die knappe Lücke, später auch eine Bahn, die nicht losfährt.
const DARE_S := 12.0
const DARE_STANDING_S := 40.0
## Abbiegen: So weit vor und hinter dem Knoten liegt der Bogen.
const TURN_M := 7.0
## Verklemmt sich etwas, verschwindet, wer so lange steht, sobald niemand hinsieht.
const GIVE_UP_S := 100.0
const GIVE_UP_M := 70.0
const LINE_M := 10.5
## So nah vor dem Knoten weicht niemand mehr aus, sondern räumt nach vorn.
const CLEAR_AHEAD_M := 24.0
const BLINK_M := 35.0
## Ampelplan an Straßenknoten: zwei Richtungen im Wechsel.
const CYCLE_S := 60.0
const GREEN_S := 26.0
const FED_START_M := 32.0
const URGENT_SPEED := 1.35
const URGENT_EVERY_S := 420.0
## Vor Einsatzfahrzeugen räumen die anderen in diesem Abstand die Fahrbahnmitte.
const URGENT_AHEAD_M := 50.0
## Verkehrsdichte je Stunde.
const DAY := [0.15, 0.1, 0.1, 0.1, 0.15, 0.35, 0.75, 1.0, 0.9, 0.7, 0.65, 0.7, 0.8, 0.75, 0.75, 0.9, 1.0, 1.0, 0.8, 0.6, 0.45, 0.35, 0.25, 0.2]


class Road:
	var index := 0
	var foot := false
	var speed := 8.3
	var both_ways := true
	var lane_offsets := [1.75, 1.75]
	var width_m := 7.0
	var permitted := [true, true]
	var careful := false
	var detailed := false
	var points: PackedVector3Array
	var lengths: PackedFloat64Array
	var total := 0.0
	var crossings: Array = []  # [Übergänge, von, bis] oder [… , nur vorwärts/rückwärts]: dicht liegende sind zusammengefasst
	var shared: Array = []     # [von, bis]: hier liegt das Gleis in der Fahrbahn
	var wait := [0.0, 0.0]
	var ends := [[], []]       # je Fahrtrichtung die Anschlüsse am Ende: [Straße, vorwärts, Knoten, Regel]
	var fed := [false, false]  # je Fahrtrichtung: Kommt am Anfang Verkehr aus einem Anschluss?


class Agent:
	var road: Road
	var kind := CAR
	var forward := true
	var s := 0.0
	var speed := 0.0
	var pace := 1.0
	var cruise := 0.0
	var offset := 0.0          # Fußgänger: seitlich der Achse
	var middle := 0.0          # Einsatzfahrzeug: 0 eigene Spur, 1 Fahrbahnmitte
	var pull := 0.0            # 0 Fahrspur, 1 ganz rechts
	var look := 0
	var next: Array = []       # gewählter Anschluss
	var before: Array = []     # [Straße, vorwärts], woher er kam
	var waited := 0.0
	var barred := false        # im Knoten voraus ist ein Übergang gesperrt
	var dares := 0             # wartet schon lange: 1 fährt, wenn es knapp reicht, 2 auch vor einer stehenden Bahn
	var dares_to := 0.0        # bis zu dieser Stelle der Straße
	var held_up := false       # der Knoten voraus ist nicht frei
	var granted := false       # nach langem Warten hat ihn jemand hineingewinkt
	var still_s := 0.0         # steht so lange
	var allowed := -1.0        # zuletzt entschiedenes Tempo
	var turn := 0              # wann er wieder entscheidet
	var braking := false
	var blinker := 0
	var urgent := false
	var goal_s := -1.0         # Einsatzort auf der letzten Straße des Wegs
	var route: Array = []
	var on_scene := false
	var held_s := 0.0          # Einsatzfahrzeug wartet auf eine Bahn
	var told := 0
	var fault := 0             # 1 fährt zu knapp, 2 bleibt auf dem Gleis stehen
	var stall_s := 0.0
	var wreck: Collisions.Wreck = null


var enabled := false
## Anteil der Fahrfehler, 0 keine, 1 üblich im Schichtdienst.
var errors := 0.0
var roads: Array[Road] = []
var agents: Array[Agent] = []
## Übergang -> Gleisstücke [Segment, von, bis, …]
var _crossings := {}
## Segment -> [[von, bis, Übergang]]
var _on_segment := {}
var _track: TvTrackApi
## Übergang -> Sekunden, bis eine Bahn dort ist. 0, wenn sie darauf steht oder jederzeit kommen kann.
var _near := {}
## Dasselbe, wenn die Bahnen ihr Tempo halten: Danach richten sich Einsatzfahrzeuge und Leichtsinnige.
var _near_now := {}
var _grid := {}
var _guard_grid := {}
var _road_grid := {}
var _local_roads: Array[Road] = []
var _local_focus := Vector2(INF, INF)
var _holders := {}       # Knoten -> [[Teilnehmer, Straße, vorwärts, Abbiegewinkel]], wer gerade hindurchfährt
var _junctions := {}     # Knoten -> [[Straße, vorwärts, Regel, Phase]]
var _urgent_wait := URGENT_EVERY_S / 3.0
var _second := 0.0
var _tram_boxes: Array = []
var _count := 0
var _made := 0
var _fresh := false          # nach reset kennt der Verkehr die Bahnen noch nicht
var _rng := RandomNumberGenerator.new()


func setup(city: TvCityPackage, track: TvTrackApi) -> void:
	_part(roads)
	roads.clear()
	agents.clear()
	_crossings.clear()
	_on_segment.clear()
	_grid.clear()
	_guard_grid.clear()
	_road_grid.clear()
	_local_roads.clear()
	_local_focus = Vector2(INF, INF)
	_junctions.clear()
	_track = track
	if city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'road'").is_empty():
		return
	var by_id := {}
	var lane_data := {}
	if not city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'road_lane'").is_empty():
		for item in city.rows("SELECT road_id, width_m, forward_m, reverse_m FROM road_lane"):
			lane_data[item.road_id] = item
	for row in city.rows("SELECT id, kind, speed_kmh, both_ways, points FROM road ORDER BY id"):
		var road := Road.new()
		road.foot = row.kind == "foot"
		road.speed = 1.3 if road.foot else (row.speed_kmh if row.speed_kmh != null else 30.0) / 3.6
		road.both_ways = row.both_ways == 1
		road.lane_offsets = [LANE_M, LANE_M] if road.both_ways else [0.0, 0.0]
		road.width_m = 7.0 if road.both_ways else 3.5
		road.permitted = [true, road.both_ways or road.foot]
		if lane_data.has(row.id):
			var lane: Dictionary = lane_data[row.id]
			road.lane_offsets = [float(lane.forward_m), float(lane.reverse_m)]
			road.width_m = float(lane.width_m)
			road.detailed = true
		for p: Array in JSON.parse_string(row.points):
			road.points.append(Vector3(p[0], p[1], p[2]))
		for i in road.points.size():
			if i > 0:
				road.total += Vector2(road.points[i].x, road.points[i].y).distance_to(Vector2(road.points[i - 1].x, road.points[i - 1].y))
			road.lengths.append(road.total)
		for item in city.rows("SELECT crossing_id, from_m, to_m FROM road_crossing WHERE road_id = ? ORDER BY seq", [row.id]):
			road.crossings.append([[StringName(item.crossing_id)], item.from_m, item.to_m])
		if road.total > 1.0:
			road.index = roads.size()
			roads.append(road)
			by_id[row.id] = road
	_join(city, by_id)
	for row in city.rows("SELECT crossing_id, segment_id, from_m, to_m FROM crossing_track ORDER BY crossing_id, seq"):
		var id := StringName(row.crossing_id)
		var index := track.segment_index(row.segment_id)
		_add_span(id, index, row.from_m, row.to_m)
	_find_tracks(city)
	_guard_roads()
	_index_roads()
	for road in roads:
		_merge(road)


## Straßen nennen einander als Anschluss. Im Kreis hielten sie sich sonst nach jeder Fahrt gegenseitig im Speicher.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_part(roads)


## Statisch, weil sich ein Objekt beim Löschen nicht mehr selbst aufrufen kann.
static func _part(list: Array[Road]) -> void:
	for road in list:
		road.ends = [[], []]


## Anschlüsse und Knoten. Pakete vor 1.5.0 haben keine.
func _join(city: TvCityPackage, by_id: Dictionary) -> void:
	if city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'road_link'").is_empty():
		return
	for row in city.rows("SELECT road_id, leaves_at, to_road_id, enters_at, junction, control FROM road_link ORDER BY road_id, seq"):
		if not by_id.has(row.road_id) or not by_id.has(row.to_road_id):
			continue
		var from: Road = by_id[row.road_id]
		var to: Road = by_id[row.to_road_id]
		var forward: bool = row.leaves_at == "end"
		var onward: bool = row.enters_at == "start"
		if not forward and not from.both_ways or not onward and not to.both_ways:
			continue
		from.ends[0 if forward else 1].append([to, onward, row.junction, row.control])
		to.fed[0 if onward else 1] = true
		var list: Array = _junctions.get_or_add(row.junction, [])
		if not list.any(func(e: Array) -> bool: return e[0] == from and e[1] == forward):
			var way := _heading(from, forward, from.total)
			var phase := 0 if list.is_empty() or absf(way.dot(_heading(list[0][0], list[0][1], list[0][0].total))) > 0.7 else 1
			list.append([from, forward, row.control, phase])


## Fahrtrichtung an der Stelle s des Wegs.
func _heading(road: Road, forward: bool, s: float) -> Vector2:
	var way: Vector2 = _point(road, s if forward else road.total - s)[2]
	return way if forward else -way


func _add_span(id: StringName, segment: int, from: float, to: float) -> void:
	(_crossings.get_or_add(id, []) as Array).append_array([segment, from, to])
	_on_segment.get_or_add(segment, []).append([from, to, id])


## Gleise, die eine Straße kreuzt, ohne dass die Daten dort einen Übergang nennen: Auch da lässt man die Bahn vor.
func _find_tracks(city: TvCityPackage) -> void:
	var grid := _grid
	for row in city.rows("SELECT idx, track_body, surface FROM segment ORDER BY idx"):
		var length := _track.segment_length_m(row.idx)
		for step in ceili(length * 2.0) + 1:
			var at := minf(float(step) * 0.5, length)
			var spot := _track.sample(PackedFloat64Array([row.idx, at]))
			var a := deg_to_rad(spot[3])
			var key := Vector2i(floori(spot[0] / GRID_M), floori(spot[1] / GRID_M))
			var entry := [row.idx, at, Vector2(spot[0], spot[1]), Vector2(sin(a), cos(a)), spot[2], row.track_body, row.surface]
			_guard_grid.get_or_add(key, []).append(entry)
			if step % 4 == 0 or at == length:
				grid.get_or_add(key, []).append(entry)
	for number in roads.size():
		var road := roads[number]
		# Segment -> [Straße von, Straße bis, Gleis von, Gleis bis]
		var found := {}
		var along := {}      # Gleise längs der Straße: [von, bis, Gleis von, Gleis bis, seitlich von, seitlich bis]
		for step in ceili(road.total) + 1:
			var point := _point(road, minf(step, road.total))
			var here: Vector2 = point[0]
			var cell := Vector2i(floori(here.x / GRID_M), floori(here.y / GRID_M))
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					for item: Array in grid.get(cell + Vector2i(dx, dy), []):
						if here.distance_to(item[2]) > TRACK_M or absf(item[4] - point[1]) > LEVEL_M:
							continue
						# Läuft das Gleis längs, liegt es in der Fahrbahn. Dann fährt man dort mit der Bahn, statt sie zu kreuzen.
						if not road.foot and absf(item[3].dot(point[2])) > 0.94:
							var gap: Vector2 = item[2] - here
							var side: float = gap.dot(Vector2(point[2].y, -point[2].x))
							if item[5] == "independent" or item[6] in ["grass", "ballast"] or item[5] == "separate" and item[6] == "unknown" and absf(side) >= ADJACENT_AXIS_M:
								road.careful = true
								continue # never infer shared carriageway just from proximity
							var run: Array = along.get_or_add(item[0], [float(step), float(step), item[1], item[1], side, side, {}])
							run[1] = float(step)
							run[2] = minf(run[2], item[1])
							run[3] = maxf(run[3], item[1])
							run[4] = minf(run[4], side)
							run[5] = maxf(run[5], side)
							if not run[6].has(step) or absf(run[6][step][0]) > absf(side):
								run[6][step] = [side, item[1]]
							continue
						var range_of: Array = found.get_or_add(item[0], [float(step), float(step), item[1], item[1]])
						range_of[1] = float(step)
						range_of[2] = minf(range_of[2], item[1])
						range_of[3] = maxf(range_of[3], item[1])
		var lanes := {}
		for segment: int in along:
			var run: Array = along[segment]
			if run[1] - run[0] > (12.0 if run[5] - run[4] < 3.5 else 40.0):
				road.shared.append([run[0], run[1]])
				lanes[segment] = run[6]
			elif not found.has(segment):          # wechselt flach die Seite, also doch eine Kreuzung
				found[segment] = run
		_drop_parallel(road)
		for segment: int in found:
			var part: Array = found[segment]
			var known := road.crossings.any(func(c: Array) -> bool:
				return _crossings.get(c[0][0], []).size() >= 3 and _crossings[c[0][0]][0] == segment and part[2] < _crossings[c[0][0]][2] and part[3] > _crossings[c[0][0]][1])
			if known:
				continue
			var id := StringName("gleis/%d/%d" % [number, segment])
			_add_span(id, segment, part[2] - 3.0, part[3] + 3.0)
			road.crossings.append([[id], maxf(part[0] - 1.0, 0.0), minf(part[1] + 1.0, road.total)])
		for segment: int in lanes:
			_find_merges(road, segment, lanes)


## Wo ein Gleis schräg in eine Fahrspur läuft, hat die Bahn Vorrang: ein Übergang nur für diese Richtung.
func _protected_parallel(place: Array, axis: Vector2, axis_way: Vector2) -> bool:
	var here: Vector2 = place[0]
	var height: float = place[1]
	var heading: Vector2 = place[2]
	var cell := Vector2i(floori(here.x / GRID_M), floori(here.y / GRID_M))
	var guard := _guard_grid if not _guard_grid.is_empty() else _grid
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for item: Array in guard.get(cell + Vector2i(dx, dy), []):
				if absf(item[4] - height) > LEVEL_M or absf(item[3].dot(heading)) < PARALLEL_DOT:
					continue # transverse movement remains a crossing, not longitudinal use
				var delta: Vector2 = item[2] - here
				if absf(delta.dot(item[3])) > 2.0 or absf(delta.cross(item[3])) >= PROTECTED_CLEAR_M:
					continue
				var explicit: bool = item[5] == "independent" or item[6] in ["grass", "ballast"]
				var adjacent: bool = item[5] == "separate" and item[6] == "unknown" and absf((item[2] - axis).cross(axis_way)) >= ADJACENT_AXIS_M
				if explicit or adjacent:
					return true
	return false


## Conservative admission check for each directed lane. A road may keep its safe direction.
## New data has measured/source-derived axes and assumed lane widths. Ambiguous close parallel
## alignment is not sufficient proof that cars may drive on the tram reservation.
func _guard_roads() -> void:
	for road in roads:
		if road.foot:
			continue
		road.careful = road.careful or road.detailed
		# A very narrow two-way street cannot contain two of our widest vehicles.
		# Alternating single-lane traffic has no controller yet; admit one direction.
		if road.detailed and road.both_ways and float(road.lane_offsets[0]) + float(road.lane_offsets[1]) < 2.6:
			road.permitted[1] = false
		for way in 2 if road.both_ways else 1:
			if not road.permitted[way]:
				continue
			var forward: bool = way == 0
			for step in ceili(road.total / 0.5) + 1:
				var distance := minf(road.total, step * 0.5)
				var axis := _point(road, distance if forward else road.total - distance)
				var position := _lane(road, forward, distance, road.lane_offsets[way])
				if _protected_parallel(position, axis[0], axis[2]):
					road.permitted[way] = false
					road.careful = true
					break
				if not road.careful:
					# An emergency pull/outward or overtake/centre shift must not cross
					# the reservation even when the ordinary lane is valid.
					var far := maxf(road.lane_offsets[way], 1.6 + 1.25)
					if _protected_parallel(_lane(road, forward, distance, far), axis[0], axis[2]) or _protected_parallel(_lane(road, forward, distance, 0.0), axis[0], axis[2]):
						road.careful = true
		# on adjacent, narrow or shared roads, never pull out of the selected lane for an emergency vehicle
		road.careful = road.careful or road.detailed or not road.shared.is_empty() or road.width_m < 6.5
	for road in roads:
		if road.foot:
			continue
		for way in 2:
			if not road.permitted[way]:
				road.ends[way] = []
			else:
				road.ends[way] = road.ends[way].filter(func(link: Array) -> bool:
					return link[0].permitted[0 if link[1] else 1] and _safe_connection(road, way == 0, link))
	# Recompute feeds; a removed lane must not prevent spawning on a remaining legal way.
	for road in roads:
		road.fed = [false, false]
	for road in roads:
		for way in 2:
			for link: Array in road.ends[way]:
				link[0].fed[0 if link[1] else 1] = true


## Check the actual turning arc rather than just the two straight lanes. Ordinary
## transverse crossings are still permitted and keep their signal/yield logic.
func _safe_connection(from: Road, forward: bool, link: Array) -> bool:
	var to: Road = link[0]
	var onward: bool = link[1]
	var agent := Agent.new()
	agent.kind = TRUCK
	agent.road = from
	var a := from.lane_offsets[0 if forward else 1] as float
	var b := to.lane_offsets[0 if onward else 1] as float
	for k in range(13):
		var t := float(k) / 12.0
		var position := _bend(agent, from, forward, to, onward, t)
		var heading: Vector2 = position[2]
		var axis: Vector2 = position[0] - Vector2(heading.y, -heading.x) * lerpf(a, b, t)
		if _protected_parallel(position, axis, heading):
			return false
	return true


func _find_merges(road: Road, segment: int, lanes: Dictionary) -> void:
	var steps: Dictionary = lanes[segment]
	for forward: bool in [true, false] if road.both_ways else [true]:
		var lane: float = road.lane_offsets[0] if forward else -road.lane_offsets[1]
		var order: Array = steps.keys()
		order.sort()
		if not forward:
			order.reverse()
		var free := -1          # zuletzt frei, von hier an wird gewartet
		# Beginnt das Gleis mitten in der Straße, ist davor frei. Sonst setzt es ein anderes Segment fort.
		var before: int = order[0] - (4 if forward else -4)
		if before > 0 and before < road.total and not lanes.values().any(func(other: Dictionary) -> bool:
				return other != steps and range(-3, 5).any(func(k: int) -> bool: return absf(other.get(before + k, [INF])[0] - lane) < MERGE_FREE_M)):
			free = before
		for step: int in order:
			var apart := absf(steps[step][0] - lane)
			if apart > MERGE_FREE_M:
				free = step
			elif free >= 0 and apart < MERGE_IN_M:
				var from := maxf(free if forward else step - 2, 0.0)
				var to := minf(step + 2 if forward else free, road.total)
				free = -1
				var id := StringName("gleis/%d/%d/%d" % [road.index, segment, step])
				_add_span(id, segment, maxf(steps[step][1] - 10.0, 0.0), minf(steps[step][1] + 10.0, _track.segment_length_m(segment)))
				road.crossings.append([[id], from, to, forward])


## Übergänge aus den Daten, deren Gleise alle längs der Straße laufen, sind für diese Straße keine.
func _drop_parallel(road: Road) -> void:
	if road.shared.is_empty():
		return
	road.crossings = road.crossings.filter(func(item: Array) -> bool:
		var way: Vector2 = _point(road, (item[1] + item[2]) / 2.0)[2]
		var spans: Array = _crossings.get(item[0][0], [])
		for i in range(0, spans.size(), 3):
			var a := deg_to_rad(_track.sample(PackedFloat64Array([spans[i], (spans[i + 1] + spans[i + 2]) / 2.0]))[3])
			if absf(Vector2(sin(a), cos(a)).dot(way)) < 0.9:
				return true
		return spans.is_empty())


## Gleisstücke unter einem Punkt: [Segment, von, bis, …]
func spans_near(at: Vector2, height: float, reach: float) -> PackedFloat64Array:
	var found := {}
	var cell := Vector2i(floori(at.x / GRID_M), floori(at.y / GRID_M))
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for item: Array in _grid.get(cell + Vector2i(dx, dy), []):
				if at.distance_to(item[2]) < reach and absf(item[4] - height) < LEVEL_M:
					var part: Array = found.get_or_add(item[0], [item[1], item[1]])
					part[0] = minf(part[0], item[1])
					part[1] = maxf(part[1], item[1])
	var out := PackedFloat64Array()
	for segment: int in found:
		out.append_array(PackedFloat64Array([segment, found[segment][0] - 1.5, found[segment][1] + 1.5]))
	return out


## Wo KI-Bahnen halten sollen: vor Unfällen, Liegengebliebenen, Autos auf dem Gleis und vor Übergängen, über die Blaulicht kommt.
func blocked() -> Array[PackedFloat64Array]:
	var out: Array[PackedFloat64Array] = []
	for agent in agents:
		if agent.kind == PEDESTRIAN:
			continue
		if agent.wreck != null or agent.stall_s > 0.0 or agent.still_s > 1.0 or agent.dares == 2 and agent.s < agent.dares_to or _is_shared(agent):
			var place := place_of(agent)
			for along: float in [-0.4, 0.0, 0.4]:
				var spans := spans_near(place[0] + place[2] * along * LENGTH[agent.kind], place[1], WIDTH[agent.kind] / 2.0 + 1.35)
				if not spans.is_empty():
					out.append(spans)
		elif agent.urgent and not agent.on_scene:
			for item: Array in _ahead(agent):
				if item[1] - agent.s < 60.0 and item[2] > agent.s:
					for id: StringName in item[0]:
						out.append(PackedFloat64Array(_crossings[id]))
	return out


func _near_end(agent: Agent) -> bool:
	return not agent.next.is_empty() and agent.road.total - agent.s < CLEAR_AHEAD_M


func _is_shared(agent: Agent) -> bool:
	var at := agent.s if agent.forward else agent.road.total - agent.s
	return agent.road.shared.any(func(part: Array) -> bool: return at > part[0] - 2.0 and at < part[1] + 2.0)


func _merge(road: Road) -> void:
	road.crossings.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var room := ROOM_FOOT_M if road.foot else ROOM_CAR_M
	var out := []
	var last := {}          # Richtung -> letzter Übergang dieser Art
	for item: Array in road.crossings:
		var kind := 0 if item.size() < 4 else 1 if item[3] else 2
		var before: Array = last.get(kind, [])
		if not before.is_empty() and item[1] - before[2] < room:
			before[0].append_array(item[0])
			before[2] = maxf(before[2], item[2])
		else:
			out.append(item)
			last[kind] = item
	road.crossings = out


## Only roads near the simulation focus need a spawn timer. The full graph
## remains available for routing and emergency call-outs.
func _index_roads() -> void:
	for road in roads:
		for i in road.points.size() - 1:
			var a := Vector2(road.points[i].x, road.points[i].y)
			var b := Vector2(road.points[i+1].x, road.points[i+1].y)
			var low := Vector2i(floori(minf(a.x,b.x)/ROAD_CELL_M), floori(minf(a.y,b.y)/ROAD_CELL_M))
			var high := Vector2i(floori(maxf(a.x,b.x)/ROAD_CELL_M), floori(maxf(a.y,b.y)/ROAD_CELL_M))
			for x in range(low.x,high.x+1):
				for y in range(low.y,high.y+1):
					_road_grid.get_or_add(Vector2i(x,y), {}).set(road.index,road)


func _nearby_roads(focus: Vector2) -> Array[Road]:
	if _road_grid.is_empty():
		return roads # synthetic direct tests
	if focus.distance_to(_local_focus) < 40.0:
		return _local_roads
	_local_focus = focus
	var reach := RANGE_M + 90.0
	var low := Vector2i(floori((focus.x-reach)/ROAD_CELL_M), floori((focus.y-reach)/ROAD_CELL_M))
	var high := Vector2i(floori((focus.x+reach)/ROAD_CELL_M), floori((focus.y+reach)/ROAD_CELL_M))
	var candidates := {}
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			candidates.merge(_road_grid.get(Vector2i(x,y),{}))
	var order := candidates.keys()
	order.sort()
	_local_roads.clear()
	for key in order:
		_local_roads.append(candidates[key])
	return _local_roads


func reset(seed_text: String, second: float, focus: Vector2) -> void:
	_rng.seed = hash(seed_text)
	_local_focus = Vector2(INF, INF)
	agents.clear()
	_made = 0
	_count = 0
	_holders.clear()
	_near.clear()
	_near_now.clear()
	_urgent_wait = _rng.randf_range(0.2, 1.0) * URGENT_EVERY_S
	for road in roads:
		road.wait = [_rng.randf_range(0.0, 8.0), _rng.randf_range(0.0, 8.0)]
	if enabled:
		var kept := errors
		errors = 0.0
		for i in 200:
			tick(0.1, second, focus, {}, [])
		errors = kept
		_fresh = true


## trams: je Bahn [Spitze, Tempo, Belegung, Weichenlagen auf ihrem Weg, Türen offen].
func tick(delta_s: float, second: float, focus: Vector2, road_states: Dictionary, trams: Array) -> void:
	if not enabled:
		return
	_second = second
	var density: float = DAY[floori(second / 3600.0) % 24]
	var closed := {}
	if _count % 6 == 0:
		_find_near(trams)
		_place_trams(trams)
		_make_way()
	if _fresh and not trams.is_empty():
		_fresh = false
		_find_near(trams)
		agents = agents.filter(func(a: Agent) -> bool: return a.kind == PEDESTRIAN or not _ahead(a).any(func(c: Array) -> bool:
			return a.s < c[2] + _length(a) and c[1] - a.s - _length(a) / 2.0 < _stopping_m(a) + 1.0 and c[0].any(func(id: StringName) -> bool: return _near.get(id, INF) < APPROACH_S)))
	_count += 1
	for id: StringName in _crossings:
		closed[id] = (0.0 if road_states[id] != &"go" else INF) if road_states.has(id) else _near.get(id, INF)
	_spawn(delta_s, density, focus, closed)
	_send_urgent(delta_s, focus)
	var lanes := {}
	for agent in agents:
		if agent.wreck == null:
			lanes.get_or_add(agent.road.index * 2 + (0 if agent.forward else 1), []).append(agent)
	for lane: Array in lanes.values():
		lane.sort_custom(func(a: Agent, b: Agent) -> bool: return a.s > b.s)
	for lane: Array in lanes.values():
		for i in lane.size():
			var agent: Agent = lane[i]
			if delta_s > 0.05:
				_decide(agent, lane, i, lanes, closed, delta_s)
			elif agent.allowed < 0.0 or (agent.turn + _count) % THINK == 0:
				_decide(agent, lane, i, lanes, closed, delta_s * THINK)
			_drive(agent, delta_s)
	var i := agents.size() - 1
	while i >= 0:
		var agent := agents[i]
		if agent.wreck != null:
			agent.wreck.age_s += delta_s
		elif agent.s >= agent.road.total and not agent.next.is_empty():
			_go_on(agent)
		elif agent.s >= agent.road.total or i % 30 == _count % 30 and place_of(agent)[0].distance_to(focus) > (GIVE_UP_M if agent.still_s > GIVE_UP_S and not agent.on_scene else RANGE_M + 60.0):
			agents.remove_at(i)
		i -= 1


func _go_on(agent: Agent) -> void:
	agent.s -= agent.road.total
	agent.dares_to -= agent.road.total
	agent.before = [agent.road, agent.forward]
	agent.road = agent.next[0]
	agent.forward = agent.next[1]
	agent.waited = 0.0
	agent.granted = false
	_choose(agent)


## Der nächste Anschluss: beim Einsatz nach Weg, sonst zufällig, möglichst ohne Wenden.
func _choose(agent: Agent) -> void:
	agent.cruise = agent.road.speed * agent.pace
	agent.next = []
	if not agent.route.is_empty():
		agent.next = agent.route.pop_front()
		return
	if agent.goal_s >= 0.0:
		return
	var options: Array = agent.road.ends[0 if agent.forward else 1]
	var onward := options.filter(func(e: Array) -> bool: return e[0] != agent.road)
	if not onward.is_empty():
		options = onward
	if not options.is_empty():
		agent.next = options[_rng.randi_range(0, options.size() - 1)]


func _spawn(delta_s: float, density: float, focus: Vector2, closed: Dictionary) -> void:
	var cars := 0
	var walkers := 0
	for agent in agents:
		if agent.kind == PEDESTRIAN:
			walkers += 1
		else:
			cars += 1
	for road in _nearby_roads(focus):
		for way in 2 if road.both_ways or road.foot else 1:
			if not road.permitted[way]:
				continue
			road.wait[way] -= delta_s * density
			if road.wait[way] > 0.0:
				continue
			road.wait[way] = _rng.randf_range(6.0, 30.0) if road.foot else _rng.randf_range(4.0, 25.0)
			if road.foot and walkers >= MAX_WALKERS or not road.foot and cars >= MAX_CARS:
				continue
			var forward: bool = way == 0
			var away: float = _point(road, 0.0 if forward else road.total)[0].distance_to(focus)
			# Mitten im Netz taucht niemand auf: neu nur am Rand oder wo die Straße beginnt.
			var from := FED_START_M if road.fed[way] else 0.0      # nicht mitten auf dem Knoten
			if away > RANGE_M:
				from = _enters(road, forward, focus)
				if from < 0.0 or road.foot:
					continue
			elif road.fed[way] and away < RANGE_M * 0.6:
				continue
			if away <= RANGE_M and from > road.total / 2.0 or not _free_start(road, forward, from):
				continue
			var agent := _make(road, forward, PEDESTRIAN if road.foot else _any_kind())
			if errors > 0.0 and not road.crossings.is_empty() and agent.kind in [CAR, VAN]:
				var chance := _rng.randf() / errors
				agent.fault = 1 if chance < 0.012 else 2 if chance < 0.017 else 0
			agent.s = from
			# Beginnt die Straße dicht vor dem Gleis, kommt nur jemand dazu, wenn frei ist.
			if _blocked_at_start(agent, closed):
				continue
			agents.append(agent)
			if road.foot:
				walkers += 1
			else:
				cars += 1


## Wo eine lange Straße in Sichtweite kommt, -1 ohne solche Stelle.
func _enters(road: Road, forward: bool, focus: Vector2) -> float:
	var s := FED_START_M
	while s < road.total - 40.0:
		if _point(road, s if forward else road.total - s)[0].distance_to(focus) < RANGE_M:
			return s
		s += 12.0
	return -1.0


func _free_start(road: Road, forward: bool, at := 0.0) -> bool:
	return not agents.any(func(a: Agent) -> bool: return a.road == road and a.forward == forward and absf(a.s - at) < 18.0 and a.kind != PEDESTRIAN)


func _any_kind() -> int:
	var lot := _rng.randf()
	return BUS if lot < 0.06 else VAN if lot < 0.17 else TRUCK if lot < 0.23 else CAR


func _make(road: Road, forward: bool, kind: int) -> Agent:
	var agent := Agent.new()
	agent.road = road
	agent.forward = forward
	agent.kind = kind
	agent.pace = _rng.randf_range(0.85, 1.05)
	agent.look = _rng.randi_range(0, 7)
	agent.turn = _made % THINK
	_made += 1
	agent.offset = _rng.randf_range(-1.0, 1.0) if road.foot else 0.0
	_choose(agent)
	agent.speed = agent.cruise
	return agent


# --- Einsatzfahrzeuge -----------------------------------------------------------------------------------------------------

func _send_urgent(delta_s: float, focus: Vector2) -> void:
	_urgent_wait -= delta_s
	if _urgent_wait > 0.0:
		return
	_urgent_wait = _rng.randf_range(0.5, 1.5) * URGENT_EVERY_S
	var starts := []
	for road in _nearby_roads(focus):
		if road.foot:
			continue
		for way in 2 if road.both_ways else 1:
			if not road.permitted[way]:
				continue
			var away: float = _point(road, 0.0 if way == 0 else road.total)[0].distance_to(focus)
			if away < RANGE_M and (not road.fed[way] or away > RANGE_M * 0.5) and _free_start(road, way == 0):
				starts.append([road, way == 0])
	if not starts.is_empty():
		var start: Array = starts[_rng.randi_range(0, starts.size() - 1)]
		agents.append(_rush(start[0], start[1], [AMBULANCE, AMBULANCE, POLICE, FIRE][_rng.randi_range(0, 3)]))


func _rush(road: Road, forward: bool, kind: int) -> Agent:
	var agent := _make(road, forward, kind)
	agent.urgent = true
	agent.pace = URGENT_SPEED
	agent.cruise = road.speed * URGENT_SPEED
	agent.speed = agent.cruise
	return agent


## Schickt ein Einsatzfahrzeug auf dem kürzesten Weg zur Straße, die at am nächsten liegt. false, wenn keine in der Nähe ist.
func call_out(kind: int, at: Vector2) -> bool:
	var best: Array = []
	for road in roads:
		if road.foot or not road.permitted.has(true) or road.total < 8.0:
			continue
		for i in road.points.size() - 1:
			var a := Vector2(road.points[i].x, road.points[i].y)
			var spot := Geometry2D.get_closest_point_to_segment(at, a, Vector2(road.points[i + 1].x, road.points[i + 1].y))
			if best.is_empty() or spot.distance_to(at) < best[0]:
				best = [spot.distance_to(at), road, road.lengths[i] + spot.distance_to(a)]
	if best.is_empty() or best[0] > RANGE_M:
		return false
	var before := {}       # Spur -> [[Vorgänger, Anschluss]]
	for road in roads:
		for way in 2:
			for link: Array in road.ends[way]:
				before.get_or_add(link[0].index * 2 + (0 if link[1] else 1), []).append([road.index * 2 + way, link])
	var goal: Road = best[1]
	var way_to := {}       # Spur -> [Länge bis zum Einsatzort, nächster Anschluss, nächste Spur]
	var open := []
	for way in 2 if goal.both_ways else 1:
		if not goal.permitted[way]:
			continue
		way_to[goal.index * 2 + way] = [best[2] if way == 0 else goal.total - best[2], [], -1]
		open.append(goal.index * 2 + way)
	var pick := -1
	var last: int = open[0]
	while not open.is_empty():
		open.sort_custom(func(a: int, b: int) -> bool: return way_to[a][0] > way_to[b][0])
		var here: int = open.pop_back()
		last = here
		@warning_ignore("integer_division")
		var road := roads[here / 2]
		if (way_to[here][0] > 180.0 or not before.has(here)) and _free_start(road, here % 2 == 0):
			pick = here
			break
		for entry: Array in before.get(here, []):
			var length: float = way_to[here][0] + roads[entry[0] / 2].total
			if not way_to.has(entry[0]) or length < way_to[entry[0]][0]:
				if not way_to.has(entry[0]):
					open.append(entry[0])
				way_to[entry[0]] = [length, entry[1], here]
	if pick < 0:
		pick = last
	@warning_ignore("integer_division")
	var agent := _rush(roads[pick / 2], pick % 2 == 0, kind)
	agent.route.clear()
	var step := pick
	while way_to[step][2] >= 0:
		agent.route.append(way_to[step][1])
		step = way_to[step][2]
	agent.goal_s = maxf((best[2] if step % 2 == 0 else goal.total - best[2]) - 9.0 - 9.0 * agents.filter(func(a: Agent) -> bool: return a.goal_s >= 0.0).size(), 4.0)
	_choose(agent)
	agent.cruise = agent.road.speed * URGENT_SPEED
	agents.append(agent)
	return true


## Einsatz beendet: Wracks sind weg, die Einsatzfahrzeuge fahren ohne Blaulicht weiter.
func clear_scene(at: Vector2, reach: float) -> void:
	for i in range(agents.size() - 1, -1, -1):
		if agents[i].wreck != null and agents[i].wreck.position.distance_to(at) < reach:
			agents.remove_at(i)
		elif agents[i].goal_s >= 0.0:
			agents[i].goal_s = -1.0
			agents[i].on_scene = false
			agents[i].urgent = false
			agents[i].pace = 1.0
			agents[i].route.clear()
			_choose(agents[i])


## Alle paar Ticks: Wer Blaulicht hinter sich oder vor sich hat, fährt rechts heran.
func _make_way() -> void:
	var urgent := agents.filter(func(a: Agent) -> bool: return a.urgent and not a.on_scene and a.wreck == null)
	var places := urgent.map(func(a: Agent) -> Array: return place_of(a))
	for agent in agents:
		if agent.kind == PEDESTRIAN or agent.urgent or agent.wreck != null:
			continue
		agent.told = 0
		if urgent.is_empty():
			continue
		var place := place_of(agent)
		for i in urgent.size():
			var gap: Vector2 = place[0] - places[i][0]
			var along: float = gap.dot(places[i][2])
			if gap.length() < URGENT_AHEAD_M and along > -4.0 and absf(gap.dot(Vector2(places[i][2].y, -places[i][2].x))) < 9.0:
				agent.told = 1 if place[2].dot(places[i][2]) > 0.0 else 2


func _length(agent: Agent) -> float:
	return LENGTH[agent.kind]


func _shut(agent: Agent, item: Array, closed: Dictionary) -> bool:
	var clear: float = (item[2] - item[1] + _length(agent)) / maxf(agent.cruise, 1.0) + (CLEAR_S if agent.speed > agent.cruise / 2.0 else CLEAR_FROM_REST_S)
	if agent.urgent:
		return item[0].any(func(id: StringName) -> bool: return _near_now.get(id, INF) < clear)
	if agent.fault == 1:
		return item[0].any(func(id: StringName) -> bool: return _near_now.get(id, INF) < 2.2)
	if agent.dares > 0 and agent.s < agent.dares_to:
		return item[0].any(func(id: StringName) -> bool: return closed.get(id, INF) < clear and (agent.dares == 1 or _near_now.get(id, INF) < clear))
	var needed := clampf(clear, APPROACH_S, APPROACH_MAX_S)
	return item[0].any(func(id: StringName) -> bool: return closed.get(id, INF) < needed)


## Übergänge auf dem Weg, auch die auf der nächsten Straße: [Übergänge, von, bis] ab dem Anfang dieser Straße.
func _ahead(agent: Agent) -> Array:
	var out := []
	for item: Array in agent.road.crossings:
		if item.size() > 3 and item[3] != agent.forward:
			continue
		out.append([item[0], item[1], item[2]] if agent.forward else [item[0], agent.road.total - item[2], agent.road.total - item[1]])
	if not agent.next.is_empty() and agent.road.total - agent.s < 60.0:
		var road: Road = agent.next[0]
		for item: Array in road.crossings:
			if item.size() > 3 and item[3] != agent.next[1]:
				continue
			var from: float = item[1] if agent.next[1] else road.total - item[2]
			if from < 60.0:
				out.append([item[0], agent.road.total + from, agent.road.total + (item[2] if agent.next[1] else road.total - item[1])])
	return out


## Wie _ahead, aber Übergänge, zwischen denen das Fahrzeug nicht stehen kann, zählen als einer.
func _chained(agent: Agent) -> Array:
	var ways := _ahead(agent)
	if agent.kind == PEDESTRIAN or ways.size() < 2:
		return ways
	ways.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var out := [ways[0]]
	for i in range(1, ways.size()):
		var last: Array = out[-1]
		if ways[i][1] - STOP_LINE_M - _length(agent) < last[2]:
			out[-1] = [last[0] + ways[i][0], last[1], maxf(last[2], ways[i][2])]
		else:
			out.append(ways[i])
	return out


## Weg bis zum Gleis, auf dem noch angehalten werden kann.
func _stopping_m(agent: Agent) -> float:
	return agent.speed * agent.speed / (4.0 * BRAKING)


func _blocked_at_start(agent: Agent, closed: Dictionary) -> bool:
	for item: Array in _ahead(agent):
		if _shut(agent, item, closed) and item[1] - _length(agent) / 2.0 - STOP_LINE_M < _stopping_m(agent):
			return true
	return false


func _find_near(trams: Array) -> void:
	_near.clear()
	_near_now.clear()
	for tram: Array in trams:
		var spans: PackedFloat64Array = tram[2]
		for i in range(0, spans.size(), 3):
			for part: Array in _on_segment.get(int(spans[i]), []):
				if spans[i + 2] > part[0] - 1.0 and spans[i + 1] < part[1] + 1.0:
					_near[part[2]] = 0.0
					if tram[1] > 0.5:          # um eine stehende Bahn herum entscheidet _free_ahead
						_near_now[part[2]] = 0.0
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
					if speed > 0.5:
						_near_now[part[2]] = minf(_near_now.get(part[2], INF), maxf(way, 0.0) / speed)
			var room := _track.segment_length_m(at.segment) - at.offset_m if at.facing_forward else at.offset_m
			var next := _track.advance(at, room + 1e-6, tram[3])
			if next.segment == at.segment:
				break
			passed += room
			at = next


## Punkte entlang der Bahnen, für Straßen mit Gleis in der Fahrbahn.
func _place_trams(trams: Array) -> void:
	_tram_boxes.clear()
	for tram: Array in trams:
		var spans: PackedFloat64Array = tram[2]
		for i in range(0, spans.size(), 3):
			var count := maxi(1, ceili((spans[i + 2] - spans[i + 1]) / 4.0))
			for k in count + 1:
				var spot := _track.sample(PackedFloat64Array([spans[i], lerpf(spans[i + 1], spans[i + 2], float(k) / count)]))
				_tram_boxes.append(Vector3(spot[0], spot[1], spot[2]))


## Freie Strecke bis zu Wracks, Stehengebliebenen und Bahnen in der eigenen Spur.
func _free_ahead(agent: Agent) -> float:
	var best := INF
	var place: Array = []
	var spots := []
	for other in agents:
		if other.wreck != null and other != agent:
			spots.append([other.wreck.position, LENGTH[other.kind] / 2.0, other.wreck.height])
	if not _tram_boxes.is_empty() and (agent.urgent or agent.fault == 1 or agent.dares == 2 and agent.s < agent.dares_to or _is_shared(agent)):
		for spot: Vector3 in _tram_boxes:
			spots.append([Vector2(spot.x, spot.y), 1.0, spot.z])
	for entry: Array in spots:
		if place.is_empty():
			place = place_of(agent)
		var gap: Vector2 = entry[0] - place[0]
		var along: float = gap.dot(place[2])
		if along > 0.0 and along < 40.0 and absf(entry[2] - place[1]) < LEVEL_M and absf(gap.dot(Vector2(place[2].y, -place[2].x))) < 1.4 + WIDTH[agent.kind] / 2.0:
			best = minf(best, along - entry[1] - _length(agent) / 2.0)
	return best


## Erlaubtes Tempo aus Übergängen, Vorausfahrenden, Knoten und Blaulicht. delta_s ist die Zeit seit der letzten Entscheidung.
func _decide(agent: Agent, lane: Array, place: int, lanes: Dictionary, closed: Dictionary, delta_s: float) -> void:
	if agent.stall_s > 0.0:
		agent.stall_s -= delta_s
		agent.speed = 0.0
		agent.allowed = 0.0
		agent.blinker = 12
		return
	var allowed := agent.cruise
	var length := _length(agent)
	var front := agent.s
	var walking := agent.kind == PEDESTRIAN
	var room := INF          # Heck des Vorausfahrenden, ab Anfang dieser Straße
	var leader_speed := INF
	if not walking:
		var ahead: Agent = null
		var shift := 0.0
		for i in range(place - 1, -1, -1):
			if not (agent.urgent and lane[i].pull > 0.6 and not _near_end(lane[i]) and (agent.middle > 0.85 or lane[i].s - agent.s < (length + _length(lane[i])) / 2.0)):
				ahead = lane[i]
				break
		if ahead == null and not agent.next.is_empty():
			shift = agent.road.total
			for other: Agent in lanes.get(agent.next[0].index * 2 + (0 if agent.next[1] else 1), []):
				if other != agent and not (agent.urgent and other.pull > 0.6 and not _near_end(other)) and (ahead == null or other.s < ahead.s):
					ahead = other
		if ahead != null:
			room = ahead.s + shift - _length(ahead) / 2.0 - length / 2.0
			leader_speed = ahead.speed
	agent.barred = false
	for item: Array in _chained(agent):
		var from: float = item[1]
		var to: float = item[2]
		var line := from - STOP_LINE_M - length / 2.0
		var gap := from - front - length / 2.0
		if agent.fault == 2 and gap < -3.0 and front < to:
			agent.fault = 0
			agent.stall_s = _rng.randf_range(10.0, 25.0)
		# Eilt es, läuft man los.
		if walking and front > from - 0.5 and front < to and item[0].any(func(id: StringName) -> bool: return _near_now.get(id, INF) < 2.5):
			allowed = 4.0
		# Wer auf dem Gleis ist oder nicht mehr davor anhalten kann, räumt.
		if gap <= 0.0 or gap < _stopping_m(agent) - 0.1:
			continue
		var shut := _shut(agent, item, closed)
		if shut and not walking and not agent.urgent and agent.still_s > DARE_S and gap < 12.0:
			agent.dares = 2 if agent.still_s > DARE_STANDING_S else 1
			agent.dares_to = front + 30.0
			shut = _shut(agent, item, closed)
		# An einer stehenden Bahn vorbei geht es nur, wenn der Weg über das ganze Gleis frei ist.
		if not shut and agent.dares == 2 and front < agent.dares_to and _free_ahead(agent) < to - front + length / 2.0 + 3.0:
			shut = true
		# Liegt das Gleis im Knoten, wartet man vor dem Knoten und nicht mittendrin.
		if shut and not walking and not agent.next.is_empty() and from > agent.road.total - LINE_M and from < agent.road.total + LINE_M + length:
			var before := agent.road.total - LINE_M - length / 2.0 - 0.3
			if front < before + 0.5 and before - front > _stopping_m(agent) - 0.1:
				agent.barred = true
				line = minf(line, before)
		if agent.urgent:
			agent.held_s = agent.held_s + delta_s if shut and agent.speed < 2.0 else 0.0
			allowed = minf(allowed, maxf(5.0, sqrt(2.0 * BRAKING * gap)))
		# Niemand fährt auf die Gleise, wenn dahinter kein Platz ist.
		if not shut and not walking:
			shut = leader_speed < 2.0 and room + length / 2.0 > from and room - length / 2.0 < to
		# Auch nicht, wenn er vor dem Knoten dahinter warten müsste und dabei auf dem Gleis stünde.
		if not shut and agent.held_up and _waits_on(agent, item):
			shut = true
		if shut:
			allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(line - front, 0.0)))
	if not walking:
		allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(room - 2.0 - front, 0.0)))
		var free := _free_ahead(agent)
		if free < INF:
			allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(free - 3.0, 0.0)))
		agent.blinker = 0
		if not agent.next.is_empty():
			allowed = minf(allowed, _junction(agent, lanes, room, delta_s))
		if agent.goal_s >= 0.0 and agent.next.is_empty():
			allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(agent.goal_s - front, 0.0)))
			agent.on_scene = agent.on_scene or agent.goal_s - front < 1.0
		var tracks := agent.road.crossings.any(func(c: Array) -> bool:
			var at := agent.s if agent.forward else agent.road.total - agent.s
			return at > c[1] - length and at < c[2] + length)
		tracks = tracks or _near_end(agent) or not agent.before.is_empty() and agent.s < TURN_M + length
		if agent.urgent:
			# In der eigenen Spur, zum Überholen in die Mitte.
			var early := not agent.road.careful and front > 12.0 and agent.road.total - front > 48.0
			# Kommt jemand entgegen, der noch nicht Platz gemacht hat, bleibt es in der Spur.
			early = early and not lanes.get(agent.road.index * 2 + (1 if agent.forward else 0), []).any(func(o: Agent) -> bool:
				var at := agent.road.total - o.s
				return o.pull < 0.6 and at > front - length and at < front + 65.0)
			if agent.middle > 0.2:
				for o: Agent in lanes.get(agent.road.index * 2 + (1 if agent.forward else 0), []):
					var gap := agent.road.total - o.s - front - (length + _length(o)) / 2.0
					if o.pull < 0.6 and gap > -2.0 and gap < 45.0:
						allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(gap * 0.4 - 2.0, 0.0)))
			var passing := lane.any(func(o: Agent) -> bool: 
				return o != agent and (absf(o.s - front) < (length + _length(o)) / 2.0 + 2.0 or early and o.pull > 0.3 and o.s > front and o.s < front + 30.0 and not _near_end(o)))
			agent.middle = move_toward(agent.middle, 1.0 if passing else 0.0, delta_s * 0.7)
		# Fährt gerade jemand mit Blaulicht vorbei, bleibt man, wo man ist.
		elif agent.pull > 0.3 and lane.any(func(o: Agent) -> bool: return o.urgent and not o.on_scene and absf(o.s - front) < (length + _length(o)) / 2.0 + 3.0):
			agent.told = 1
			tracks = false
		tracks = tracks or agent.road.careful
		if agent.told > 0 and not tracks:
			allowed = minf(allowed, 1.0 if agent.told == 1 else 4.0)
		agent.pull = move_toward(agent.pull, 1.0 if agent.told > 0 and not tracks else 0.0, delta_s * 0.5)
	agent.allowed = allowed


func _drive(agent: Agent, delta_s: float) -> void:
	agent.braking = agent.allowed < agent.speed - 0.2 or agent.speed < 0.3
	agent.still_s = agent.still_s + delta_s if agent.speed < 0.2 else 0.0
	agent.speed = move_toward(agent.speed, agent.allowed, (ACCELERATION if agent.allowed > agent.speed else 2.0 * BRAKING) * delta_s)
	agent.s += agent.speed * delta_s


## Läge der Halteplatz vor dem Knoten auf diesem Übergang?
func _waits_on(agent: Agent, item: Array) -> bool:
	if agent.next.is_empty() or item[1] >= agent.road.total:
		return false
	var nose := agent.road.total - LINE_M
	return nose > item[1] - 0.5 and nose - _length(agent) < item[2] + 0.5


## Ab hier ist der letzte Knoten frei. Auf kurzen Stücken schon, wer vor dem nächsten Knoten wartet.
func _clears_at(agent: Agent) -> float:
	var free := LINE_M + _length(agent) / 2.0
	return free if agent.next.is_empty() else minf(free, agent.road.total - free - 1.0)


## Erlaubtes Tempo vor dem Knoten: Bogen, Vorfahrt, Ampel, Platz dahinter.
func _junction(agent: Agent, lanes: Dictionary, room: float, delta_s: float) -> float:
	var left := agent.road.total - agent.s
	if left > 45.0:
		return INF
	var way := _heading(agent.road, agent.forward, agent.road.total)
	var out := _heading(agent.next[0], agent.next[1], 0.0)
	var turn := way.angle_to(out)          # positiv nach links (Ost, Nord)
	if left < BLINK_M and absf(turn) > 0.45:
		agent.blinker = 4 if turn > 0.0 else 8
	var bend := 4.0 if absf(turn) > 1.0 else 7.0 if absf(turn) > 0.45 else INF
	var allowed := sqrt(bend * bend + 2.0 * BRAKING * maxf(left - TURN_M, 0.0)) if bend < INF else INF
	var line := left - LINE_M - _length(agent) / 2.0
	var hurry := agent.urgent or agent.told == 1
	var held: Array = _holders.get_or_add(agent.next[2], [])
	for i in range(held.size() - 1, -1, -1):
		var other: Agent = held[i][0]
		if other.wreck != null or not agents.has(other) or other.road != held[i][1] and other.s > _clears_at(other):
			held.remove_at(i)
	agent.held_up = false
	if line < -0.5 or held.any(func(h: Array) -> bool: return h[0] == agent):          # schon im Knoten
		return allowed
	var stop := agent.barred or room < agent.road.total + TURN_M + _length(agent) / 2.0
	var mine: Array = []
	var others: Array = _junctions.get(agent.next[2], [])
	for entry: Array in others:
		if entry[0] == agent.road and entry[1] == agent.forward:
			mine = entry
	if not hurry and agent.next[3] == "signals" and not mine.is_empty():
		var clock: float = fposmod(_second + float(hash(agent.next[2]) % 60), CYCLE_S) - mine[3] * CYCLE_S / 2.0
		stop = stop or clock < 0.0 or clock > GREEN_S
	var yielded_to: Agent = null
	for entry: Array in others:
		if stop:
			break
		if entry == mine:
			continue
		var from := _heading(entry[0], entry[1], entry[0].total)
		var side := way.angle_to(from)
		var facing := absf(side) > 2.4
		for other: Agent in lanes.get(entry[0].index * 2 + (0 if entry[1] else 1), []):
			var rest: float = other.road.total - other.s
			if rest > 40.0:
				break
			var theirs := from.angle_to(_heading(other.next[0], other.next[1], 0.0)) if not other.next.is_empty() else 0.0
			if facing and turn < 0.45 and theirs < 0.45:
				continue                    # Gegenverkehr geradeaus oder nach rechts stört nicht
			var soon := rest < other.speed * 4.0 + LINE_M + 3.0
			var first := false
			if hurry:
				first = false
			elif other.urgent or other.told == 1:
				first = soon
			elif agent.next[3] == "yield":
				first = soon and (entry[2] != "yield" or side > 0.45 and side < 2.4 or facing and turn > 0.45)
			else:
				first = soon and (facing and turn > 0.45 and theirs < 0.45 or entry[2] == agent.next[3] and entry[2] != "signals" and side > 0.45 and side < 2.4) and (other.speed > 1.0 or not facing)
			if first and not agent.granted:
				stop = true
				yielded_to = other
				break
	# Wer auf dem Gleis steht und eine Bahn kommen sieht, fährt weg, solange dahinter Platz ist.
	if stop and room >= agent.road.total + _length(agent) / 2.0 and _ahead(agent).any(func(c: Array) -> bool:
			return agent.s + _length(agent) / 2.0 > c[1] and agent.s - _length(agent) / 2.0 < c[2] and c[0].any(func(id: StringName) -> bool: return _near.get(id, INF) < 20.0)):
		stop = false
		agent.granted = true
	# Wer noch hindurchfährt und den Weg kreuzt, wird abgewartet.
	if not stop:
		for entry: Array in held:
			if entry[1] == agent.road and entry[2] == agent.forward:
				continue
			var from := _heading(entry[1], entry[2], entry[1].total)
			# Lange Fahrzeuge scheren auch beim Rechtsabbiegen aus.
			var wide := absf(turn) > 0.45 and _length(agent) > 7.0 or absf(entry[3]) > 0.45 and _length(entry[0]) > 7.0
			if absf(way.angle_to(from)) < 2.4 or turn > 0.45 or entry[3] > 0.45 or wide:
				stop = true
				break
	# Stehen alle, verständigt man sich. Sonst lässt einen irgendwann jemand hinein.
	agent.granted = agent.granted or agent.waited > 3.0 + agent.look and yielded_to != null and yielded_to.speed < 0.3 or agent.waited > 25.0
	agent.waited = agent.waited + delta_s if stop and agent.speed < 0.5 else 0.0
	agent.held_up = stop
	if not stop and (line < _stopping_m(agent) + 3.0 or agent.road.crossings.any(func(c: Array) -> bool: return _waits_on(agent, c if agent.forward else [c[0], agent.road.total - c[2], agent.road.total - c[1]]))):
		held.append([agent, agent.road, agent.forward, turn])
	if stop:
		allowed = minf(allowed, sqrt(2.0 * BRAKING * maxf(line - 0.3, 0.0)))
	elif agent.urgent:
		allowed = minf(allowed, maxf(6.0, sqrt(2.0 * BRAKING * maxf(line, 0.0))))
	return allowed


## Ort, Höhe und Fahrtrichtung eines Teilnehmers, im Knoten auf dem Abbiegebogen.
func place_of(agent: Agent) -> Array:
	if agent.wreck != null:
		return [agent.wreck.position, agent.wreck.height, Vector2(sin(agent.wreck.heading), cos(agent.wreck.heading))]
	var road := agent.road
	var turn := minf(TURN_M, road.total * 0.45)
	if not agent.next.is_empty() and road.total - agent.s < turn:
		return _bend(agent, road, agent.forward, agent.next[0], agent.next[1], 0.5 * (1.0 - (road.total - agent.s) / turn))
	if not agent.before.is_empty() and agent.s < turn:
		return _bend(agent, agent.before[0], agent.before[1], road, agent.forward, 0.5 + 0.5 * agent.s / turn)
	return _lane(road, agent.forward, agent.s, _side(agent, road, agent.forward))


## Abstand rechts der Straßenachse.
func _side(agent: Agent, road: Road, forward: bool) -> float:
	if agent.kind == PEDESTRIAN:
		return agent.offset
	var lane: float = road.lane_offsets[0 if forward else 1]
	if road.careful:
		return lane
	return lerpf(lane * (1.0 - agent.middle), minf(maxf(lane, 1.6 + WIDTH[agent.kind] / 2.0), road.width_m / 2.0 - WIDTH[agent.kind] / 2.0) if road.detailed else 1.6 + WIDTH[agent.kind] / 2.0, agent.pull)


func _lane(road: Road, forward: bool, s: float, side: float) -> Array:
	var at := _point(road, s if forward else road.total - s)
	var way: Vector2 = at[2] if forward else -at[2]
	return [at[0] + Vector2(way.y, -way.x) * side, at[1], way]


func _bend(agent: Agent, from: Road, from_way: bool, to: Road, to_way: bool, t: float) -> Array:
	var a := _lane(from, from_way, from.total - minf(TURN_M, from.total * 0.45), _side(agent, from, from_way))
	var b := _lane(to, to_way, minf(TURN_M, to.total * 0.45), _side(agent, to, to_way))
	var middle: Vector2 = (a[0] + b[0]) / 2.0
	var meet: Variant = Geometry2D.line_intersects_line(a[0], a[2], b[0], b[2])
	if meet != null and absf(a[2].cross(b[2])) > 0.2 and middle.distance_to(meet) < TURN_M * 2.0:
		middle = meet
	var at: Vector2 = a[0].lerp(middle, t).lerp(middle.lerp(b[0], t), t)
	var way: Vector2 = (middle - a[0]).lerp(b[0] - middle, t)
	return [at, lerpf(a[1], b[1], t), way.normalized() if way.length() > 0.01 else a[2]]


## [Ort, Höhe, Richtung] an der Stelle d der Straße.
func _point(road: Road, d: float) -> Array:
	var low := 1
	var high := road.points.size() - 1
	while low < high:
		var mid := floori((low + high) * 0.5)
		if road.lengths[mid] < d:
			low = mid + 1
		else:
			high = mid
	var i := low
	var a := road.points[i - 1]
	var b := road.points[i]
	var span := road.lengths[i] - road.lengths[i - 1]
	var t := 0.0 if span <= 0.0 else clampf((d - road.lengths[i - 1]) / span, 0.0, 1.0)
	var direction := Vector2(b.x - a.x, b.y - a.y).normalized()
	return [Vector2(a.x, a.y).lerp(Vector2(b.x, b.y), t), lerpf(a.z, b.z, t), direction]


## Zum Zeichnen: je Teilnehmer AGENT_STRIDE Werte wie in TvSnapshot.agents.
func picture() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for agent in agents:
		var place := place_of(agent)
		var lights := agent.blinker if agent.kind != PEDESTRIAN else 0
		if agent.urgent:
			lights |= TvSnapshot.LIGHT_BLUE
		if agent.braking and agent.kind != PEDESTRIAN:
			lights |= TvSnapshot.LIGHT_BRAKE
		out.append_array(PackedFloat64Array([agent.kind, place[0].x, place[0].y, place[1], fposmod(rad_to_deg(atan2(place[2].x, place[2].y)), 360.0), agent.look,
			lights if agent.wreck == null else 12, agent.wreck.roll if agent.wreck != null else 0.0]))
	return out
