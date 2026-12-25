extends RefCounted
## Scheibe vor dem Fahrerstand: Tropfen oder Flocken, das Wischblatt und die Spiegelung des Pults. Die Fläche hängt an
## der Kamera und füllt ihr Blickfeld; näheres Pult verdeckt sie.

const DISTANCE_M := 1.25

## Die Scheibe spiegelt das Pult. Nur ab der Grafikstufe Hoch, denn dafür wird das Bild zwischengespeichert.
var reflections := false
var _quad: MeshInstance3D
var _mesh := QuadMesh.new()
var _material := ShaderMaterial.new()
var _camera: Camera3D
var _wipe := 0.0
var _rest := 100.0
var _last := 0


func setup(camera: Camera3D) -> void:
	_camera = camera
	_material.shader = load("res://systems/rendering/shaders/windshield.gdshader")
	_material.render_priority = 100
	_mesh.material = _material
	_quad = MeshInstance3D.new()
	_quad.mesh = _mesh
	_quad.position = Vector3(0, 0, -DISTANCE_M)
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quad.visible = false
	camera.add_child(_quad)


## desk_line: Höhe der Pultkante im Bild, 0 oben und 1 unten, kleiner 0 ohne Pult im Blick.
func update(weather: StringName, wiper: bool, view: StringName, desk_line := -1.0) -> void:
	var now := Time.get_ticks_msec()
	var delta := clampf((now - _last) / 1000.0, 0.0, 0.1) if _last else 0.0
	_last = now
	if wiper:
		_wipe += delta
		_rest = 0.0
	else:
		_wipe = 0.0
		_rest = minf(_rest + delta, 100.0)
	var wet := weather == &"rain" or weather == &"snow"
	var mirror := reflections and desk_line >= 0.0
	_quad.visible = view == &"cab" and (wet or wiper or mirror)
	if not _quad.visible:
		return
	var height := 2.0 * DISTANCE_M * tan(deg_to_rad(_camera.fov) / 2.0)
	var size := _camera.get_viewport().get_visible_rect().size if _camera.is_inside_tree() else Vector2(16, 9)
	var aspect := size.x / maxf(size.y, 1.0)
	_mesh.size = Vector2(height * aspect, height)
	_material.set_shader_parameter("aspect", aspect)
	_material.set_shader_parameter("mirror_line", desk_line if mirror else -1.0)
	_material.set_shader_parameter("blade_in_view", wet or wiper)
	_material.set_shader_parameter("amount", 1.0 if wet else 0.0)
	_material.set_shader_parameter("snow", weather == &"snow")
	_material.set_shader_parameter("wiping", wiper)
	_material.set_shader_parameter("wipe_time", _wipe)
	_material.set_shader_parameter("rest_time", _rest)


func visible() -> bool:
	return _quad.visible
