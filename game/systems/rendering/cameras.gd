extends Node3D
## Fahrerstand, Fahrgastraum, Verfolger und freie Kamera.

const VIEWS: Array[StringName] = [&"cab", &"passenger", &"chase", &"free"]
const CHASE_MIN_M := 7.0
const CHASE_MAX_M := 90.0
## Höher über dem Wagen gilt die Sicht als frei. Traufhöhen kennt der Hausindex nicht.
const ROOF_M := 16.0
## Steht ein Haus im Weg, schwenkt der Verfolger in diesen Schritten zur Seite, bis so viel Platz ist.
const SWING_DEG := 10.0
const SWING_MAX_DEG := 70.0
const ROOM_M := 16.0
## Kopfbewegung im Fahrerstand. Abgestimmt nach Gefühl, nicht gemessen.
const HEAD_HZ := 1.6
const HEAD_DAMPING := 0.55
const HEAD_GIVE := Vector3(0.75, 1.0, 0.9)
const HEAD_MAX_M := 0.07
const TURN_IN_MAX_DEG := 9.0

var camera := Camera3D.new()
var view := &"chase"
var cab: TvCab
## Fester Standpunkt in der Halle, null ohne. Ziehen dreht den Blick ein Stück.
var fixed: Variant = null:
	set(value):
		fixed = value
		_look[&"fixed"] = Vector2.ZERO
## Liegt der Weltpunkt in einem Haus? Damit hält der Verfolger Abstand von Wänden.
var blocked := Callable()
var _room := 1000.0
var _swing := 0.0
var _swing_to := 0.0
var _seat: Node3D
var _eye := Vector3(0, 2.05, 1.35)
var _limits := Vector2(120, 50)
## Blick je Ansicht: nach rechts und nach oben in Grad.
var _look := {&"cab": Vector2(0, -12), &"passenger": Vector2(0, -4), &"chase": Vector2(9, 15), &"free": Vector2(0, -12)}
var _distance := 24.0
var _target := Vector3.ZERO
var _heading := 0.0
var _fresh := true
## Kopf des Fahrers als weiche Feder gegen die Kabine: Versatz in m (rechts, hoch, nach hinten), Blick in den Bogen in Grad.
var _head := Vector3.ZERO
var _head_v := Vector3.ZERO
var _turn_in := 0.0
var _nod := 0.0
var _felt := Vector3.ZERO


## Trägt den festen Standpunkt weiter, ohne den gedrehten Blick zurückzusetzen: für den Gang von Wagen zu Wagen.
func carry(place: Transform3D) -> void:
	var look: Vector2 = _look[&"fixed"] if fixed != null else Vector2.ZERO
	fixed = place
	_look[&"fixed"] = look


func _init() -> void:
	camera.near = 0.06
	camera.far = 1400.0
	camera.fov = 58.0
	add_child(camera)


func _ready() -> void:
	camera.make_current()


## look: Blick wieder nach vorn. Zieht der Fahrerstand nur in einen anderen Zug um, bleibt der Blick, wie er ist.
func sit(eye: Dictionary, body: Node3D, look := true) -> void:
	_seat = body
	_eye = Vector3(-eye.position_m[1], eye.position_m[2], eye.position_m[0])
	_limits = Vector2(eye.yaw_limit_deg, eye.pitch_limit_deg)
	if look:
		_look[&"cab"] = Vector2(0.0, eye.get("pitch_deg", -12.0))


## Ruhiger Standpunkt im Wagen mit dem jetzigen Blick, im Rahmen des ersten Kastens: cab oder passenger.
## Wo ein Fahrgast frei steht, sagt der Knoten „Fahrgastblick“ des Wagens. Ältere Pakete haben ihn nicht.
func inside(where: StringName, body: Node3D, length_m: float) -> Transform3D:
	var look: Vector2 = _look[where]
	var eye := _eye
	if where == &"passenger":
		var place := body.get_node_or_null(^"Fahrgastblick") as Node3D
		eye = place.position if place else Vector3(0.0, 1.98, length_m * 0.76)
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(look.y), -deg_to_rad(look.x), 0)), eye)


func set_view(next: StringName) -> void:
	if not VIEWS.has(next):
		return
	if next == &"free":       # beginnt dort, wo die vorige Kamera stand
		var angles := camera.global_basis.get_euler()
		_look[&"free"] = Vector2(-rad_to_deg(angles.y), clampf(rad_to_deg(angles.x), -80.0, 80.0))
		if is_inside():
			camera.global_position += Vector3(0, 4.0, 0)
	view = next
	_fresh = true


## Freie Kamera an diesem Weltpunkt.
func look_from(at: Vector3, azimuth_deg: float, pitch_deg: float) -> void:
	view = &"free"
	_look[&"free"] = Vector2(azimuth_deg, pitch_deg)
	camera.global_position = at
	camera.global_basis = Basis.from_euler(Vector3(deg_to_rad(pitch_deg), -deg_to_rad(azimuth_deg), 0))


## Kopfdrehung im Fahrerstand in Grad.
func cab_yaw() -> float:
	return _look[&"cab"].x


func is_inside() -> bool:
	return view == &"cab" or view == &"passenger"


func steer(turn: Vector2, zoom: float, move: Vector3) -> void:
	if fixed != null:
		_look[&"fixed"] = (_look[&"fixed"] + turn).clamp(Vector2(-55, -35), Vector2(55, 35))
		return
	var look: Vector2 = _look[view] + turn
	match view:
		&"cab":
			look = Vector2(clampf(look.x, -_limits.x, _limits.x), clampf(look.y, -_limits.y, _limits.y))
		&"passenger":
			look = Vector2(wrapf(look.x, -180.0, 180.0), clampf(look.y, -50.0, 50.0))
		&"chase":
			look = Vector2(wrapf(look.x, -180.0, 180.0), clampf(look.y, 2.0, 80.0))
			_distance = clampf(_distance / maxf(zoom, 0.01), CHASE_MIN_M, CHASE_MAX_M)
		&"free":
			look = Vector2(wrapf(look.x, -180.0, 180.0), clampf(look.y, -85.0, 85.0))
			camera.global_position += camera.global_basis * (move + Vector3(0, 0, -(zoom - 1.0) * 14.0))
			camera.global_position.y = maxf(camera.global_position.y, 0.6)
	_look[view] = look


func follow(tram: RefCounted, state: TvVehicleState) -> void:
	var look: Vector2 = _look[view]
	if cab:
		cab.visible = true
	if fixed != null:
		var aside: Vector2 = _look[&"fixed"]
		camera.global_transform = (fixed as Transform3D) * Transform3D(Basis.from_euler(Vector3(deg_to_rad(aside.y), -deg_to_rad(aside.x), 0)), Vector3.ZERO)
		camera.fov = 62.0
		return
	if view == &"free" or tram == null:
		camera.global_basis = Basis.from_euler(Vector3(deg_to_rad(look.y), -deg_to_rad(look.x), 0))
		camera.fov = 62.0
		return
	var turn := Basis.from_euler(Vector3(deg_to_rad(look.y), -deg_to_rad(look.x), 0))
	if view == &"cab" and _seat:
		_move_head(state)
		# Wer den Kopf dreht, schaut selbst; dann lenkt der Bogen den Blick nicht mehr.
		var own := clampf(1.0 - absf(look.x) / 25.0, 0.0, 1.0)
		var gaze := Basis.from_euler(Vector3(deg_to_rad(look.y + _nod), -deg_to_rad(look.x + _turn_in * own), deg_to_rad(-_head.x * 6.0)))
		camera.global_transform = _seat.global_transform * Transform3D(gaze, _eye + _head)
		camera.fov = 58.0
	elif view == &"passenger":
		camera.global_transform = (tram.bodies[0] as Node3D).global_transform * inside(view, tram.bodies[0], tram.profile.bodies[0].length_m.value)
		camera.fov = 66.0
	else:
		_chase(tram, state, look)


## Der Kopf bleibt beim Anfahren zurück, geht beim Bremsen nach vorn, im Bogen nach außen und gibt bei Stößen nach.
func _move_head(state: TvVehicleState) -> void:
	var delta := clampf(camera.get_process_delta_time() if camera.is_inside_tree() else 0.0, 0.0, 0.05)
	if state == null or delta <= 0.0:
		return
	var curve := -state.lateral_mps2 / maxf(state.speed_mps * state.speed_mps, 4.0)
	_turn_in = lerpf(_turn_in, clampf(curve * 340.0, -TURN_IN_MAX_DEG, TURN_IN_MAX_DEG) * signf(state.speed_mps), 1.0 - exp(-1.8 * delta))
	var bump := (state.sway[0] if state.sway.size() > 0 else 0.0)
	_felt = _felt.lerp(Vector3(state.lateral_mps2, 0.0, state.acceleration_mps2), 1.0 - exp(-14.0 * delta))
	var w := TAU * HEAD_HZ
	var rest := Vector3(_felt.x * HEAD_GIVE.x, -bump * w * w * 0.8, _felt.z * HEAD_GIVE.z)
	var steps := 1 + int(delta / 0.017)
	for i in steps:
		_head_v += (rest - w * w * _head - 2.0 * HEAD_DAMPING * w * _head_v) * delta / steps
		_head += _head_v * delta / steps
	_head = _head.limit_length(HEAD_MAX_M)
	_nod = _head.z * 28.0


## Verfolger: sieht auf die Fahrzeugmitte, dreht weich mit der Fahrtrichtung.
func _chase(tram: RefCounted, state: TvVehicleState, look: Vector2) -> void:
	var middle: Node3D = tram.bodies[tram.bodies.size() / 2]
	var length: float = tram.profile.bodies[tram.bodies.size() / 2].length_m.value
	_target = middle.global_transform * Vector3(0, 1.9, length / 2.0)
	var first: Vector3 = tram.bodies[0].global_position
	var way: Vector3 = first - tram.bodies[-1].global_position
	var heading := atan2(-way.x, -way.z)
	_heading = heading if _fresh else lerp_angle(_heading, heading, 1.0 - exp(-3.0 * camera.get_process_delta_time() if camera.is_inside_tree() else 0.0))
	_swing_to = _find_swing(look)
	_swing = _swing_to if _fresh else lerpf(_swing, _swing_to, 1.0 - exp(-2.0 * camera.get_process_delta_time() if camera.is_inside_tree() else 0.0))
	var turn := _chase_turn(look, _swing)
	var room := _free_way(turn * Vector3(0, 0, 1))
	# Vor einer Wand sofort heran, danach langsam wieder zurück.
	_room = room if _fresh or room < _room else lerpf(_room, room, 1.0 - exp(-1.5 * camera.get_process_delta_time() if camera.is_inside_tree() else 0.0))
	_fresh = false
	camera.global_position = _target + turn * Vector3(0, 0, minf(_distance, _room))
	camera.global_position.y = maxf(camera.global_position.y, 1.0)
	camera.look_at(_target)
	camera.fov = 58.0
	if state == null:
		return


func _chase_turn(look: Vector2, swing: float) -> Basis:
	return Basis.from_euler(Vector3(-deg_to_rad(look.y), _heading - deg_to_rad(look.x + swing), 0))


## Kleinster Schwenk mit genug Platz, sonst der mit dem meisten. Der bisherige gilt weiter, solange er reicht, damit die
## Kamera nicht zwischen beiden Seiten pendelt.
func _find_swing(look: Vector2) -> float:
	var wanted := minf(_distance, ROOM_M)
	var best := 0.0
	var most := 0.0
	var options := [0.0, _swing_to]
	for i in range(1, int(SWING_MAX_DEG / SWING_DEG) + 1):
		options.append_array([i * SWING_DEG, -i * SWING_DEG])
	for swing: float in options:
		var room := _free_way(_chase_turn(look, swing) * Vector3(0, 0, 1))
		if room >= wanted:
			return swing
		if room > most:
			most = room
			best = swing
	return best


## So weit reicht der Platz hinter der Fahrzeugmitte, bis ein Haus im Weg steht, höchstens bis zum eingestellten Abstand.
func _free_way(way: Vector3) -> float:
	if not blocked.is_valid():
		return _distance
	var reach := 3.0
	while reach < _distance + 1.0:
		var at := _target + way * reach
		if at.y > _target.y + ROOF_M:
			break
		if blocked.call(at):
			return maxf(reach - 1.5, 3.0)
		reach += 1.0
	return _distance
