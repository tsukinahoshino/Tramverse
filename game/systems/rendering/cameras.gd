extends Node3D
## Fahrerstand, Fahrgastraum, Verfolger und freie Kamera.

const VIEWS: Array[StringName] = [&"cab", &"passenger", &"chase", &"free"]
const CHASE_MIN_M := 7.0
const CHASE_MAX_M := 90.0

var camera := Camera3D.new()
var view := &"chase"
var cab: TvCab
var _seat: Node3D
var _eye := Vector3(0, 2.05, 1.35)
var _limits := Vector2(120, 50)
## Blick je Ansicht: nach rechts und nach oben in Grad.
var _look := {&"cab": Vector2(0, -12), &"passenger": Vector2(0, -4), &"chase": Vector2(9, 15), &"free": Vector2(0, -12)}
var _distance := 24.0
var _target := Vector3.ZERO
var _heading := 0.0
var _fresh := true


func _init() -> void:
	camera.near = 0.06
	camera.far = 1400.0
	camera.fov = 58.0
	add_child(camera)


func _ready() -> void:
	camera.make_current()


func sit(eye: Dictionary, body: Node3D) -> void:
	_seat = body
	_eye = Vector3(-eye.position_m[1], eye.position_m[2], eye.position_m[0])
	_limits = Vector2(eye.yaw_limit_deg, eye.pitch_limit_deg)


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
	if view == &"free" or tram == null:
		camera.global_basis = Basis.from_euler(Vector3(deg_to_rad(look.y), -deg_to_rad(look.x), 0))
		camera.fov = 62.0
		return
	var turn := Basis.from_euler(Vector3(deg_to_rad(look.y), -deg_to_rad(look.x), 0))
	if view == &"cab" and _seat:
		camera.global_transform = _seat.global_transform * Transform3D(turn, _eye)
		camera.fov = 58.0
	elif view == &"passenger":
		var body: Node3D = tram.bodies[0]
		var length: float = tram.profile.bodies[0].length_m.value
		camera.global_transform = body.global_transform * Transform3D(turn, Vector3(-0.30, 1.98, length * 0.76))
		camera.fov = 66.0
	else:
		_chase(tram, state, look)


## Verfolger: sieht auf die Fahrzeugmitte, dreht weich mit der Fahrtrichtung.
func _chase(tram: RefCounted, state: TvVehicleState, look: Vector2) -> void:
	var middle: Node3D = tram.bodies[tram.bodies.size() / 2]
	var length: float = tram.profile.bodies[tram.bodies.size() / 2].length_m.value
	_target = middle.global_transform * Vector3(0, 1.9, length / 2.0)
	var first: Vector3 = tram.bodies[0].global_position
	var way: Vector3 = first - tram.bodies[-1].global_position
	var heading := atan2(-way.x, -way.z)
	_heading = heading if _fresh else lerp_angle(_heading, heading, 1.0 - exp(-3.0 * camera.get_process_delta_time() if camera.is_inside_tree() else 0.0))
	_fresh = false
	var turn := Basis.from_euler(Vector3(-deg_to_rad(look.y), _heading - deg_to_rad(look.x), 0))
	camera.global_position = _target + turn * Vector3(0, 0, _distance)
	camera.global_position.y = maxf(camera.global_position.y, 1.0)
	camera.look_at(_target)
	camera.fov = 58.0
	if state == null:
		return
