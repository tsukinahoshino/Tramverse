extends RefCounted
## Ein Gang zu Fuß: Weg aus Punkten in Augenhöhe, Schritte, Treppen und ein Blick, der vorausgeht. Alle Werte sind nach Gefühl abgestimmt.
##
## Gerechnet wird in Metern Weg, nicht in Sekunden. So sieht ein Gang bei jeder Bildrate gleich aus.

const STEP_M := 0.72
const TREAD_M := 0.235
## Ein Meter Höhe kostet so viel Zeit wie so viele Meter Weg.
const CLIMB := 1.6
const BOB_M := 0.055
const SWAY_M := 0.030
## So schnell holt der Blick auf, je Meter, und höchstens so viele Grad je Meter.
const FOLLOW := 3.2
const TURN_MAX_DEG := 120.0
## Ab hier geht der Blick schon zum Ziel, danach schwingt er noch aus.
const ARRIVE_M := 2.4
const SETTLE_M := 0.8

var _points := PackedVector3Array()
var _reach := PackedFloat64Array([0.0])
var _steps := PackedFloat64Array([0.0])
var _ends := false
var _end := Vector2.ZERO
var _interest := Vector3.INF
var _pull := 0.0
## Blickrichtung: Drehung um die Hochachse und Neigung, in rad.
var _gaze := Vector2.ZERO
var _at := 0.0


## from und to: Blick am Anfang und am Ziel, null geht einfach dem Weg nach.
func _init(points: PackedVector3Array, from: Variant = null, to: Variant = null) -> void:
	for point in points:
		if _points.is_empty() or point.distance_to(_points[-1]) > 0.01:
			_points.append(point)
	for i in _points.size() - 1:
		var way := _points[i + 1] - _points[i]
		var flat := Vector2(way.x, way.z).length()
		_reach.append(_reach[-1] + flat + absf(way.y) * CLIMB)
		# Treppe: ein Schritt je Stufe. Beim Hinhocken und Aufstehen stehen die Füße.
		var stairs := absf(way.y) > 1.5
		_steps.append(_steps[-1] + (absf(way.y) / TREAD_M if stairs else flat / STEP_M if absf(way.y) < flat * 0.3 else 0.0))
	if to is Basis:
		_ends = true
		_end = _angles(to)
	_gaze = _angles(from) if from is Basis else _wanted(0.0)


## Der Blick wandert unterwegs ein Stück zu diesem Punkt, share 0 bis 1.
func watch(point: Vector3, share: float) -> void:
	_interest = point
	_pull = share


func is_valid() -> bool:
	return _points.size() > 1


## Länge des Gangs bis zum Punkt i, ohne Angabe bis zum Ende samt Ausschwingen.
func length(i := -1) -> float:
	return _reach[i] if i >= 0 else _reach[-1] + (SETTLE_M if _ends else 0.0)


static func _angles(turn: Basis) -> Vector2:
	var euler := turn.get_euler()
	return Vector2(euler.y, euler.x)


func _between(distance: float, values: PackedFloat64Array) -> float:
	for i in _reach.size() - 1:
		if distance <= _reach[i + 1]:
			return lerpf(values[i], values[i + 1], (distance - _reach[i]) / maxf(_reach[i + 1] - _reach[i], 0.001))
	return values[-1]


func point(distance: float) -> Vector3:
	var left := clampf(distance, 0.0, _reach[-1])
	for i in _points.size() - 1:
		if left <= _reach[i + 1]:
			return _points[i].lerp(_points[i + 1], (left - _reach[i]) / maxf(_reach[i + 1] - _reach[i], 0.001))
	return _points[-1]


## Wohin der Blick an dieser Stelle will.
func _wanted(distance: float) -> Vector2:
	if _ends and distance > _reach[-1] - ARRIVE_M:
		return _end
	var here := point(distance - 0.4)
	var way := point(distance + 1.6) - here
	var flat := Vector2(way.x, way.z).length()
	if flat < 0.05:
		return _gaze
	var out := Vector2(atan2(-way.x, -way.z), clampf(atan2(way.y, flat) * 0.55, -0.5, 0.35) - 0.04)
	if _pull > 0.0 and _interest != Vector3.INF:
		var there := _interest - here
		out.x = lerp_angle(out.x, atan2(-there.x, -there.z), _pull)
	return out


## Lage der Augen nach distance Metern. Aufrufe mit wachsender Strecke, der Blick braucht seinen Weg bis hierher.
func eyes(distance: float) -> Transform3D:
	var goal := clampf(distance, 0.0, length())
	while _at < goal:
		var part := minf(goal - _at, 0.05)
		_at += part
		var want := _wanted(_at)
		var most := deg_to_rad(TURN_MAX_DEG) * part
		_gaze.x = wrapf(_gaze.x + clampf(angle_difference(_gaze.x, want.x) * minf(FOLLOW * part, 1.0), -most, most), -PI, PI)
		_gaze.y = lerpf(_gaze.y, want.y, minf(FOLLOW * part, 1.0))
	# Schritte: Der Kopf hebt sich mit jedem Schritt und pendelt von Fuß zu Fuß.
	var step := _between(minf(goal, _reach[-1]), _steps) * PI
	var soft := clampf(minf(goal, _reach[-1] - goal), 0.0, 1.0)
	var turn := Basis.from_euler(Vector3(_gaze.y, _gaze.x, 0.0))
	var at := point(goal) + Vector3.UP * absf(sin(step)) * BOB_M * soft + turn.x * sin(step) * SWAY_M * soft
	return Transform3D(turn * Basis(Vector3.BACK, sin(step) * 0.008 * soft), at)
