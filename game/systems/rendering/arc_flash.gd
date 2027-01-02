extends Node3D
## Lichtbogen am Stromabnehmer: ein flackerndes blaues Licht und ein heller Kern, wenn Eis den Kontakt unterbricht.

const Mirror := preload("res://systems/rendering/mirror.gd")

var _light := OmniLight3D.new()
var _core := MeshInstance3D.new()


func _init() -> void:
	_light.light_color = Color(0.62, 0.80, 1.0)
	_light.omni_range = 14.0
	_light.shadow_enabled = false
	_light.layers = Mirror.LAMPS
	add_child(_light)
	var ball := SphereMesh.new()
	ball.radius = 0.06
	ball.height = 0.12
	ball.radial_segments = 8
	ball.rings = 4
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.albedo_color = Color(0.80, 0.92, 1.0)
	look.emission_enabled = true
	look.emission = Color(0.62, 0.80, 1.0)
	look.emission_energy_multiplier = 6.0
	ball.material = look
	_core.mesh = ball
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_core)
	visible = false


## at: Mitte der Wippe in Weltkoordinaten, across: Richtung quer zum Wagen.
func burn(on: bool, at := Vector3.ZERO, across := Vector3.RIGHT, night := 0.0) -> void:
	visible = on and randf() < 0.7
	if visible:
		global_position = at + across * randf_range(-0.35, 0.35)
		_light.light_energy = randf_range(0.4, 1.0) * lerpf(1.5, 5.0, night)
		_core.scale = Vector3(randf_range(0.6, 2.6), randf_range(0.5, 1.2), randf_range(0.6, 1.6))
