extends RefCounted
## Der Fahrweg unter dem Fahrzeug, vom Schluss bis zur Spitze. Nur er weiß, über welchen Weichenzweig der hintere Teil läuft.
##
## Eine Stelle ist ein Weg in Metern, der in Blickrichtung wächst. Vorn und hinten wächst der Fahrweg erst, wenn das Fahrzeug dort ankommt.
## Bis dahin darf eine Weiche ihre Lage noch ändern.

const NUDGE_M := 1e-7

var _track: TvTrackApi
## Je Stück: Segment, 1 wenn es in Blickrichtung zum to_node läuft, Weg am Anfang.
var _segment := PackedInt32Array()
var _forward := PackedByteArray()
var _start := PackedFloat64Array()


func _init(track: TvTrackApi, at: TvTrackPosition) -> void:
	_track = track
	_segment.append(at.segment)
	_forward.append(int(at.facing_forward))
	_start.append(-at.offset_m if at.facing_forward else at.offset_m - track.segment_length_m(at.segment))


## Ende des bekannten Fahrwegs vorn.
func front_m() -> float:
	return _start[-1] + _track.segment_length_m(_segment[-1])


func rear_m() -> float:
	return _start[0]


## Verlängert nach vorn bis way_m. Gibt false zurück, wenn das Netz vorher endet.
func reach_front(way_m: float, sides: Dictionary[StringName, StringName]) -> bool:
	while front_m() < way_m:
		var length := _track.segment_length_m(_segment[-1])
		var forward := _forward[-1] == 1
		var end := length if forward else 0.0
		var next := _track.advance(TvTrackPosition.new(_segment[-1], end, forward), NUDGE_M, sides)
		if next.segment == _segment[-1] and absf(next.offset_m - end) < NUDGE_M / 2.0:
			return false
		_start.append(front_m())
		_segment.append(next.segment)
		_forward.append(int(next.facing_forward))
	return true


func reach_rear(way_m: float, sides: Dictionary[StringName, StringName]) -> bool:
	while rear_m() > way_m:
		var forward := _forward[0] == 1
		var end := 0.0 if forward else _track.segment_length_m(_segment[0])
		var next := _track.advance(TvTrackPosition.new(_segment[0], end, forward), -NUDGE_M, sides)
		if next.segment == _segment[0] and absf(next.offset_m - end) < NUDGE_M / 2.0:
			return false
		_start.insert(0, _start[0] - _track.segment_length_m(next.segment))
		_segment.insert(0, next.segment)
		_forward.insert(0, int(next.facing_forward))
	return true


## Vergisst, was außerhalb des Fahrzeugs liegt.
func trim(rear: float, front: float) -> void:
	while _segment.size() > 1 and _start[1] <= rear:
		_segment.remove_at(0)
		_forward.remove_at(0)
		_start.remove_at(0)
	while _segment.size() > 1 and _start[-1] >= front:
		_segment.remove_at(_segment.size() - 1)
		_forward.remove_at(_forward.size() - 1)
		_start.remove_at(_start.size() - 1)


## Schreibt Segmentindex und Meter einer Stelle nach into[at], into[at + 1]. Gibt 1.0 zurück, wenn das Segment vorwärts läuft, sonst -1.0.
func locate(way_m: float, into: PackedFloat64Array, at: int) -> float:
	var i := _start.size() - 1
	while i > 0 and way_m < _start[i]:
		i -= 1
	var along := way_m - _start[i]
	into[at] = _segment[i]
	into[at + 1] = along if _forward[i] == 1 else _track.segment_length_m(_segment[i]) - along
	return 1.0 if _forward[i] == 1 else -1.0


## 1.0, wenn das Fahrzeug auf diesem Segment zum to_node schaut, -1.0 andersherum, 0.0, wenn es nicht darauf steht.
func facing_on(segment: int) -> float:
	var i := _segment.find(segment)
	return 0.0 if i < 0 else 1.0 if _forward[i] == 1 else -1.0


func position(way_m: float) -> TvTrackPosition:
	var i := _start.size() - 1
	while i > 0 and way_m < _start[i]:
		i -= 1
	var along := way_m - _start[i]
	var forward := _forward[i] == 1
	return TvTrackPosition.new(_segment[i], along if forward else _track.segment_length_m(_segment[i]) - along, forward)


## Eigenständige Kopie, zum Vorausschauen oder für einen zweiten Wagen.
func copy() -> RefCounted:
	var out: RefCounted = (get_script() as GDScript).new(_track, TvTrackPosition.new())
	out._segment = _segment.duplicate()
	out._forward = _forward.duplicate()
	out._start = _start.duplicate()
	return out


## Weg einer Gleisstelle auf diesem Fahrweg, nur bei gleicher Blickrichtung. INF, wenn sie nicht darauf liegt.
func way_of(at: TvTrackPosition) -> float:
	for i in range(_segment.size() - 1, -1, -1):
		if _segment[i] == at.segment and (_forward[i] == 1) == at.facing_forward:
			return _start[i] + (at.offset_m if at.facing_forward else _track.segment_length_m(at.segment) - at.offset_m)
	return INF


## Hängt hinten die Stücke an, über die other weiter zurückreicht. false, wenn beide nicht auf demselben Gleis stehen.
func join_rear(other: RefCounted) -> bool:
	for i in range(other._segment.size() - 1, -1, -1):
		if other._segment[i] == _segment[0] and other._forward[i] == _forward[0]:
			for k in range(i - 1, -1, -1):
				_start.insert(0, _start[0] - _track.segment_length_m(other._segment[k]))
				_segment.insert(0, other._segment[k])
				_forward.insert(0, other._forward[k])
			return true
	return false


## Belegte Abschnitte von der Spitze zum Schluss: Segmentindex, von Meter, bis Meter.
func spans(rear: float, front: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in range(_start.size() - 1, -1, -1):
		var length := _track.segment_length_m(_segment[i])
		var a := maxf(rear - _start[i], 0.0)
		var b := minf(front - _start[i], length)
		if b > a:
			out.append_array([_segment[i], a, b] if _forward[i] == 1 else [_segment[i], length - b, length - a])
	return out


func save() -> Dictionary:
	return {"segments": Array(_segment).map(func(i: int) -> String: return _track.segment_id(i)), "forward": Array(_forward), "start": Array(_start)}


func restore(state: Dictionary) -> Error:
	var segments := PackedInt32Array()
	for id: String in state.segments:
		var index := _track.segment_index(id)
		if index < 0:
			return ERR_INVALID_DATA
		segments.append(index)
	_segment = segments
	_forward = PackedByteArray(state.forward)
	_start = PackedFloat64Array(state.start)
	return OK
