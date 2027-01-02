extends RefCounted
## Lage aller Wagenkästen und Drehgestelle auf dem Gleis.
##
## Jedes Drehgestell steht mit zwei Radsätzen auf der Gleisachse, ihr Abstand ist der Achsstand als Sehne. Sein Drehzapfen liegt in der Mitte.
## Die Wagenkästen sind starre Körper. Ein Kasten mit zwei Auflagern (Drehzapfen oder Gelenk) liegt auf der Geraden durch beide.
## Der Abstand der Auflager am Kasten steht fest, also wird die Stelle des zweiten Drehgestells auf dem Gleis so lange verschoben, bis
## der räumliche Abstand stimmt. Das gilt in drei Dimensionen, Steigungen und Gefällewechsel sind damit enthalten.
##
## Womit begonnen wird, folgt aus dem Profil: mit einem Kasten, der auf zwei Drehgestellen liegt, sonst mit dem Kasten nahe der Mitte, der nur
## ein Drehgestell hat. Dessen Drehgestell gilt dann als starr, so wie das mittlere Laufdrehgestell mehrerer Niederflurbauarten.
##
## Eine Kupplung (joints mit kind "coupler") trennt das Profil in Wagen. Jeder Wagen stellt sich für sich aufs Gleis, der hintere rückt so nach,
## dass die Drehbolzen beider Kupplungen ihren festen Abstand behalten. Der Kasten reicht im Profil bis zur Kuppelebene.

const ITERATIONS := 12
const TOLERANCE_M := 1e-9
const SINGLE_AXLE_M := 0.25
## Drehbolzen der Kupplung vor der Kuppelebene, wie im Fahrzeugmodell. Annahme, model_vehicle.gd prüft sie beim Bau.
const COUPLER_M := 0.96
const COUPLER_TOLERANCE_M := 1e-8

## Je Kasten: Länge und Stelle seines Anfangs ab Fahrzeugspitze.
var _length := PackedFloat64Array()
var _begin := PackedFloat64Array()
## Je Drehgestell: Kasten, Drehzapfen ab Fahrzeugspitze, halber Achsstand.
var _pivot := PackedFloat64Array()
var _reach := PackedFloat64Array()
## Je Kasten seine Auflager auf Drehgestellen: [Drehgestell, Stelle im Kasten].
var _supports: Array[Array] = []
## Je Wagen: erster und letzter Kasten, Kasten und Drehgestell, mit denen die Rechnung beginnt.
var _units: Array[PackedInt32Array] = []
var _track: TvTrackApi
var _gauge_m: float
## Direkt nach dem Kuppeln stehen die Wagen noch etwas näher oder weiter auseinander als im Profil, in m. Der Rest wird herangezogen.
var stretch_m := 0.0
## Weg jedes Drehzapfens hinter der Spitze, dient als Startwert im nächsten Schritt.
var _behind := PackedFloat64Array()
var _query := PackedFloat64Array()
## Ergebnis je Drehgestell: vorderer und hinterer Radsatz, Drehzapfen, Querneigung.
var _axles: Array[PackedFloat64Array] = []


func _init(profile: Dictionary, track: TvTrackApi) -> void:
	_track = track
	_gauge_m = (profile.gauge_mm.value if profile.gauge_mm.value else 1435.0) / 1000.0
	var at := 0.0
	var number := {}
	for body: Dictionary in profile.bodies:
		number[body.id] = _length.size()
		_begin.append(at)
		_length.append(body.length_m.value)
		_supports.append([])
		at += body.length_m.value
	for bogie: Dictionary in profile.bogies:
		var i := _pivot.size()
		_pivot.append(bogie.offset_m.value)
		# Ein einzelner Radsatz hat keinen Achsstand. Seine Richtung gibt ein kurzes Stück Gleis vor.
		_reach.append(maxf(bogie.wheelbase_m.value / 2.0, SINGLE_AXLE_M))
		_behind.append(bogie.offset_m.value)
		_axles.append(PackedFloat64Array())
		var body: int = number[bogie.body_id]
		_supports[body].append([i, _pivot[i] - _begin[body]])
		if body + 1 < _length.size() and absf(_pivot[i] - _begin[body + 1]) < 0.01:   # Jakobsdrehgestell trägt beide Kästen
			_supports[body + 1].append([i, 0.0])
	_query.resize(4)
	var first := 0
	for body in _length.size():
		if body == _length.size() - 1 or profile.joints[body].kind == "coupler":
			_units.append(_unit(first, body))
			first = body + 1


## Womit die Rechnung eines Wagens beginnt, siehe oben.
func _unit(first: int, last: int) -> PackedInt32Array:
	var middle := (first + last) / 2.0
	var best := INF
	var start := first
	for body in range(first, last + 1):
		if _supports[body].is_empty():
			continue
		var rank := absf(body - middle) + (0.0 if _supports[body].size() >= 2 else 100.0)
		if rank < best:
			best = rank
			start = body
	return PackedInt32Array([first, last, start, _supports[start][0][0]])


## Abstand der ersten und letzten Achse von der Fahrzeugspitze.
func axle_range() -> Vector2:
	return Vector2(_pivot[0] - _reach[0], _pivot[-1] + _reach[-1])


## Querneigung des Gleises unter jedem Drehgestell in Grad, nach rechts positiv.
func leans() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for axle in _axles:
		out.append(axle[9] if axle.size() > 9 else 0.0)
	return out


## Stellen der Drehzapfen als Weg auf path, wenn die Spitze bei front_m steht.
func pivots(front_m: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for d in _behind:
		out.append(front_m - d)
	return out


## Rechnet alle Lagen. front_m ist die Spitze als Weg auf path. Ergebnis wie TvVehicleState.frames.
func solve(path: RefCounted, front_m: float) -> PackedFloat64Array:
	var bodies := _length.size()
	var ends: Array[PackedFloat64Array] = []
	ends.resize(bodies)
	_behind[_units[0][3]] = _pivot[_units[0][3]]
	_solve_unit(path, front_m, _units[0], ends)
	for k in range(1, _units.size()):
		_pull_up(path, front_m, _units[k], ends)
	var out := PackedFloat64Array()
	for body in bodies:
		out.append_array(ends[body])
		var lean := 0.0
		for support: Array in _supports[body]:
			lean += _axles[support[0]][9] / _supports[body].size()
		out.append(lean)
	for i in _pivot.size():
		out.append_array(_axles[i].slice(0, 6))
		out.append(_axles[i][9])
	return out


## Ein Wagen, dessen Bezugsdrehgestell schon seinen Platz hat.
func _solve_unit(path: RefCounted, front_m: float, unit: PackedInt32Array, ends: Array[PackedFloat64Array]) -> void:
	var first_body := unit[2]
	var reference := unit[3]
	_place(path, reference, front_m - _behind[reference])
	var supports: Array = _supports[first_body]
	var start := _axles[reference]
	if supports.size() >= 2:
		_slide(path, front_m, supports[1][0], start.slice(6, 9), absf(supports[1][1] - supports[0][1]), supports[1][1] > supports[0][1])
		var other: PackedFloat64Array = _axles[supports[1][0]]
		ends[first_body] = _line(first_body, start.slice(6, 9), supports[0][1], other.slice(6, 9), supports[1][1])
	else:
		# Starres Drehgestell: Die Kastenachse folgt der Sehne seiner Radsätze.
		var s: float = supports[0][1]
		ends[first_body] = _line(first_body, start.slice(0, 3), s - _reach[reference], start.slice(3, 6), s + _reach[reference])
	for body in range(first_body + 1, unit[1] + 1):
		ends[body] = _neighbour(path, front_m, body, ends[body - 1].slice(3, 6), 0.0, ends)
	for body in range(first_body - 1, unit[0] - 1, -1):
		ends[body] = _neighbour(path, front_m, body, ends[body + 1].slice(0, 3), _length[body], ends)


## Gekuppelter Wagen: rückt auf dem Gleis, bis die Drehbolzen der Kupplung den festen Abstand haben.
func _pull_up(path: RefCounted, front_m: float, unit: PackedInt32Array, ends: Array[PackedFloat64Array]) -> void:
	var fixed := _along(unit[0] - 1, ends[unit[0] - 1], _length[unit[0] - 1] - COUPLER_M)
	for k in ITERATIONS:
		_solve_unit(path, front_m, unit, ends)
		var error := _distance(_along(unit[0], ends[unit[0]], COUPLER_M), fixed) - 2.0 * COUPLER_M - stretch_m
		if absf(error) < COUPLER_TOLERANCE_M:
			return
		for i in _pivot.size():
			if _pivot[i] > _begin[unit[0]] and _pivot[i] < _begin[unit[1]] + _length[unit[1]]:
				_behind[i] -= error


## Punkt auf der Kastenachse, at_m hinter dem Anfang des Kastens.
func _along(body: int, line: PackedFloat64Array, at_m: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for axis in 3:
		out.append(line[axis] + (line[axis + 3] - line[axis]) * at_m / _length[body])
	return out


## Kasten neben einem schon bekannten. joint ist das gemeinsame Gelenk, joint_at seine Stelle im Kasten.
func _neighbour(path: RefCounted, front_m: float, body: int, joint: PackedFloat64Array, joint_at: float, ends: Array[PackedFloat64Array]) -> PackedFloat64Array:
	var support: Array = []
	for candidate: Array in _supports[body]:
		if absf(candidate[1] - joint_at) > 0.01 and (support.is_empty() or absf(candidate[1] - joint_at) > absf(support[1] - joint_at)):
			support = candidate
	if not support.is_empty():
		_slide(path, front_m, support[0], joint, absf(support[1] - joint_at), support[1] > joint_at)
		return _line(body, joint, joint_at, _axles[support[0]].slice(6, 9), support[1])
	# Schwebender Kasten: Das Drehgestell des übernächsten Kastens gibt das zweite Gelenk vor.
	var step := 1 if joint_at == 0.0 else -1
	var beyond := body + step
	var fixed: Array = _supports[beyond][0]
	var far := PackedFloat64Array()
	for i in ITERATIONS:
		var a := _axles[fixed[0]]
		if i == 0 or a.is_empty():
			_place(path, fixed[0], front_m - _behind[fixed[0]])
			a = _axles[fixed[0]]
		var line := _line(beyond, a.slice(0, 3), fixed[1] - _reach[fixed[0]], a.slice(3, 6), fixed[1] + _reach[fixed[0]])
		far = line.slice(0, 3) if step > 0 else line.slice(3, 6)
		var error := _distance(far, joint) - _length[body]
		if absf(error) < TOLERANCE_M:
			break
		_behind[fixed[0]] -= error * step
		_place(path, fixed[0], front_m - _behind[fixed[0]])
	ends[beyond] = far
	return _line(body, joint, joint_at, far, _length[body] - joint_at)


## Verschiebt Drehgestell i auf dem Gleis, bis sein Drehzapfen genau distance_m von fixed entfernt ist.
func _slide(path: RefCounted, front_m: float, i: int, fixed: PackedFloat64Array, distance_m: float, is_behind: bool) -> void:
	for k in ITERATIONS:
		_place(path, i, front_m - _behind[i])
		var error := _distance(_axles[i].slice(6, 9), fixed) - distance_m
		if absf(error) < TOLERANCE_M:
			return
		_behind[i] -= error if is_behind else -error


## Setzt beide Radsätze eines Drehgestells auf die Gleisachse. Der Bogen zwischen ihnen ist etwas länger als der Achsstand.
func _place(path: RefCounted, i: int, way_m: float) -> void:
	var half := _reach[i]
	var a := PackedFloat64Array()
	for k in 3:   # reicht auch für den langen Achsstand zweiachsiger Wagen
		path.locate(way_m + half, _query, 0)
		path.locate(way_m - half, _query, 2)
		a = _track.sample(_query)
		var chord := sqrt((a[0] - a[7]) ** 2 + (a[1] - a[8]) ** 2 + (a[2] - a[9]) ** 2)
		half *= 2.0 * _reach[i] / chord
	# Überhöhung ist links positiv eingetragen, wenn die in Kilometrierung linke Schiene höher liegt. Nach rechts geneigt zählt hier positiv.
	var way: float = path.locate(way_m, _query, 0)
	var lean := rad_to_deg(asin(clampf((a[6] + a[13]) / 2000.0 / _gauge_m, -0.3, 0.3))) * way
	_axles[i] = [a[0], a[1], a[2], a[7], a[8], a[9], (a[0] + a[7]) / 2.0, (a[1] + a[8]) / 2.0, (a[2] + a[9]) / 2.0, lean]


## Enden eines Kastens auf der Geraden durch p (bei Stelle s) und q (bei Stelle t).
func _line(body: int, p: PackedFloat64Array, s: float, q: PackedFloat64Array, t: float) -> PackedFloat64Array:
	var size := _distance(p, q) * (1.0 if t > s else -1.0)
	var out := PackedFloat64Array()
	for end: float in [0.0, _length[body]]:
		for axis in 3:
			out.append(p[axis] + (q[axis] - p[axis]) / size * (end - s))
	return out


static func _distance(p: PackedFloat64Array, q: PackedFloat64Array) -> float:
	return sqrt((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 + (p[2] - q[2]) ** 2)
