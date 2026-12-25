extends TvTrackApi
## Gleisnetz als gerichteter Graph. Die Geometrie rechnet der C++-Kern, Verknüpfungen, Weichen und Tempo stehen hier.
##
## Jedes Segment hat zwei Enden, kodiert als Segmentindex * 2 (Anfang) und Segmentindex * 2 + 1 (Ende). _links nennt je Ende,
## an welchem Ende des Nachbarn es weitergeht. An einer Weichenspitze hängt das von ihrer Lage ab, siehe _switch_at.

const END := -1
const EPS_M := 1e-9

var _kernel: RefCounted
var _length: PackedFloat64Array
var _links: PackedInt32Array
## Weichen in fester Reihenfolge und je Weiche: Seite -> Ende des Zweigs.
var _switch_ids: Array[StringName] = []
var _branches: Array[Dictionary] = []
## Spitze -> Weichennummer; Zweigende -> [Weichennummer, Seite].
var _switch_at := {}
var _branch_at := {}
## Je Segment Abschnitte [von, bis, Richtung (1 vorwärts, -1 rückwärts, 0 beide), km/h].
var _speeds: Array[Array] = []
## Je Segment Halteplätze [Meter, Richtung, Bahnsteig].
var _stops: Array[Array] = []


func setup(city: TvCityPackage) -> Error:
	if not ClassDB.class_exists(&"TvTrackKernel"):
		return ERR_UNAVAILABLE
	_kernel = ClassDB.instantiate(&"TvTrackKernel")
	var error: Error = _kernel.load_network(city.folder.path_join("network.sqlite"))
	if error != OK:
		return error
	var count: int = _kernel.segment_count()
	_length.resize(count)
	_links.resize(count * 2)
	_links.fill(END)
	_speeds.resize(count)
	_stops.resize(count)
	var at_node := {}
	for i in count:
		_length[i] = _kernel.segment_length_m(i)
	for row in city.rows("SELECT s.idx, s.from_node, s.to_node FROM segment s ORDER BY s.idx"):
		at_node.get_or_add(row.from_node, PackedInt32Array()).append(row.idx * 2)
		at_node.get_or_add(row.to_node, PackedInt32Array()).append(row.idx * 2 + 1)
	for row in city.rows("SELECT id FROM node WHERE kind = 'joint'"):
		var ends: PackedInt32Array = at_node[row.id]
		_links[ends[0]] = ends[1]
		_links[ends[1]] = ends[0]
	for row in city.rows("SELECT id, tip_segment, tip_end FROM switch ORDER BY id"):
		var tip := _end(row.tip_segment, row.tip_end)
		_switch_at[tip] = _switch_ids.size()
		_switch_ids.append(StringName(row.id))
		_branches.append({})
		for branch in city.rows("SELECT side, segment_id, segment_end FROM switch_branch WHERE switch_id = ? ORDER BY seq", [row.id]):
			var leg := _end(branch.segment_id, branch.segment_end)
			_branches[-1][StringName(branch.side)] = leg
			_branch_at[leg] = [_switch_ids.size() - 1, StringName(branch.side)]
			_links[leg] = tip
	for row in city.rows("SELECT segment_id, from_m, to_m, direction, limit_kmh FROM speed ORDER BY segment_id, from_m"):
		_speeds[segment_index(row.segment_id)].append([row.from_m, row.to_m, _way(row.direction), row.limit_kmh])
	for row in city.rows("SELECT id, stop_segment, stop_at_m, travel FROM platform ORDER BY id"):
		_stops[segment_index(row.stop_segment)].append([row.stop_at_m, _way(row.travel), StringName(row.id)])
	return OK


static func _way(direction: String) -> int:
	return 1 if direction == "forward" else -1 if direction == "backward" else 0


func _end(segment: String, end: String) -> int:
	return segment_index(segment) * 2 + (1 if end == "end" else 0)


func segment_count() -> int:
	return _length.size()


func segment_index(id: StringName) -> int:
	return _kernel.segment_index(id)


func segment_id(index: int) -> StringName:
	return _kernel.segment_id(index)


func segment_length_m(index: int) -> float:
	return _length[index]


func sample(positions: PackedFloat64Array) -> PackedFloat64Array:
	return _kernel.sample(positions)


## Wohin es am Ende end weitergeht: Ende des nächsten Segments oder END.
func _follow(end: int, switch_sides: Dictionary[StringName, StringName]) -> int:
	if not _switch_at.has(end):
		return _links[end]
	var number: int = _switch_at[end]
	var legs := _branches[number]
	var side: StringName = switch_sides.get(_switch_ids[number], &"straight")
	return legs[side] if legs.has(side) else legs.values()[0]


func advance(from: TvTrackPosition, distance_m: float, switch_sides: Dictionary[StringName, StringName]) -> TvTrackPosition:
	var ahead := distance_m >= 0.0
	var segment := from.segment
	var offset := from.offset_m
	var forward := from.facing_forward == ahead
	var rest := absf(distance_m)
	while true:
		var room := _length[segment] - offset if forward else offset
		if rest <= room:
			offset += rest if forward else -rest
			break
		var next := _follow(segment * 2 + int(forward), switch_sides)
		if next == END:
			offset = _length[segment] if forward else 0.0
			break
		rest -= room
		segment = next >> 1
		forward = next & 1 == 0
		offset = 0.0 if forward else _length[segment]
	return TvTrackPosition.new(segment, offset, forward == ahead)


func speed_limit_kmh(at: TvTrackPosition) -> float:
	return _limit(at.segment, at.offset_m, 1 if at.facing_forward else -1)


func _limit(segment: int, offset: float, way: int) -> float:
	var found := 0.0
	for part: Array in _speeds[segment]:
		if offset >= part[0] - EPS_M and offset <= part[1] + EPS_M and part[2] in [0, way]:
			# An der Grenze gilt der Abschnitt, in den hineingefahren wird.
			if found == 0.0 or way > 0 and offset >= part[0] - EPS_M:
				found = part[3]
	return found


func objects_ahead(from: TvTrackPosition, distance_m: float, switch_sides: Dictionary[StringName, StringName]) -> Array[TvTrackObject]:
	var out: Array[TvTrackObject] = []
	var segment := from.segment
	var offset := from.offset_m
	var forward := from.facing_forward
	var passed := 0.0
	var limit := speed_limit_kmh(from)
	while passed <= distance_m:
		var way := 1 if forward else -1
		var here: Array[TvTrackObject] = []
		for stop: Array in _stops[segment]:
			var to_stop: float = (stop[0] - offset) * way
			if to_stop >= 0.0 and stop[1] in [0, way]:
				here.append(TvTrackObject.new(&"stop", stop[2], passed + to_stop))
		for part: Array in _speeds[segment]:
			if part[2] in [0, way]:
				var begin: float = ((part[0] if forward else part[1]) - offset) * way
				if begin >= 0.0:
					here.append(TvTrackObject.new(&"speed", &"", passed + begin, part[3]))
		here.sort_custom(func(a: TvTrackObject, b: TvTrackObject) -> bool: return a.distance_m < b.distance_m)
		for item in here:
			if item.kind == &"speed":
				if item.value == limit:
					continue
				limit = item.value
			out.append(item)
		passed += _length[segment] - offset if forward else offset
		var end := segment * 2 + int(forward)
		var next := _follow(end, switch_sides)
		if next == END:
			out.append(TvTrackObject.new(&"end", &"", passed))
			break
		if _switch_at.has(end):
			out.append(TvTrackObject.new(&"facing", _switch_ids[_switch_at[end]], passed))
		elif _branch_at.has(end):
			var branch: Array = _branch_at[end]
			out.append(TvTrackObject.new(&"trailing", _switch_ids[branch[0]], passed, 0.0, branch[1]))
		segment = next >> 1
		forward = next & 1 == 0
		offset = 0.0 if forward else _length[segment]
	while not out.is_empty() and out[-1].distance_m > distance_m:
		out.pop_back()
	return out
