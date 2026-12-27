extends RefCounted
## Sichtbare Arbeit eines Arbeitswagens: Funken unter dem Schleifgerät, Schnee vor dem Pflug, Sprühnebel am Bügel oder an der Schiene.
## Lage und Aussehen sind frei gesetzt, kein Gerät ist nach Unterlagen gebaut.

## Aufgabe -> Farbe, Leuchten, Zahl der Teilchen, Lebensdauer, Größe in m, Schwerkraft, Streuung in Grad, Anfangsgeschwindigkeit
const LOOKS := {
	&"rail_grinding": [Color(1.0, 0.62, 0.18), 6.0, 90, 0.45, 0.012, -7.0, 26.0, 4.2],
	&"snow_clearing": [Color(0.95, 0.97, 1.0, 0.75), 0.0, 120, 0.9, 0.055, -5.0, 34.0, 3.4],
	&"rail_lubrication": [Color(0.75, 0.80, 0.86, 0.35), 0.0, 30, 0.35, 0.018, -4.0, 14.0, 1.6],
	&"wire_deicing": [Color(0.86, 0.92, 1.0, 0.45), 0.0, 40, 0.8, 0.014, -6.0, 40.0, 1.0],
}
## Unter dieser Geschwindigkeit ruht das Gerät sichtbar.
const MOVING_MPS := 0.8
## So hoch hängt der gehobene Pflug. Farbe wie bei den fest gebauten Pflügen der anderen Arbeitswagen.
const PLOW_LIFT_M := 0.22
## So weit vor dem Wagen sitzt der Pflug, damit die Kupplung dahinter Platz hat.
const PLOW_REACH_M := 0.28
const PLOW_COLOR := Color("d8641c")

var task := &""
## Anbaugerät nach work.attachments im Fahrzeugprofil und seine Stellung, 0 gehoben bis 1 gesenkt.
var attachment := &""
var drop := 0.0
var _shown := &""
var _body: Node3D
var _tools: Array[Node3D] = []
var _hung := &""
var _emitters: Array[CPUParticles3D] = []


## bodies sind die Wagenkästen des Spielerfahrzeugs, ihr Ursprung liegt vorn.
func follow(bodies: Array, profile: Dictionary, state: TvVehicleState) -> void:
	if bodies.is_empty() or state == null:
		_clear()
		return
	var first: Node3D = bodies[0]
	_hang(bodies, profile)
	if task != _shown or first != _body or (_body and not is_instance_valid(_body)):
		_clear()
		_shown = task
		_body = first
		if LOOKS.has(task):
			_make(bodies, profile)
	var going := absf(state.speed_mps) > MOVING_MPS
	for emitter in _emitters:
		emitter.emitting = going


func _clear() -> void:
	for emitter in _emitters:
		if is_instance_valid(emitter):
			emitter.queue_free()
	_emitters.clear()
	_shown = &""
	_body = null


## Anbaugerät bauen, wechseln und bewegen. Gehoben hängt der Pflug höher über der Schiene.
func _hang(bodies: Array, profile: Dictionary) -> void:
	if attachment != _hung or not _tools.is_empty() and not is_instance_valid(_tools[0]):
		for tool in _tools:
			if is_instance_valid(tool):
				tool.queue_free()
		_tools.clear()
		_hung = attachment
		for item: Dictionary in profile.get("work", {}).get("attachments", []):
			if StringName(item.kind) != attachment:
				continue
			if item.end != "rear":
				_tools.append(_plow(bodies[0], 0.0, -1.0))
			if item.end != "front":
				_tools.append(_plow(bodies[-1], profile.bodies[-1].length_m.value, 1.0))
	for tool in _tools:
		tool.position.y = lerpf(PLOW_LIFT_M, 0.0, drop)


## Räumschild aus Tafeln, Trägern und Kantenstäben. way: -1 vorn, 1 hinten.
func _plow(body: Node3D, at_m: float, way: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Anbauschneepflug"
	root.position = Vector3(0, PLOW_LIFT_M, at_m)
	var part := func(size: Vector3, place: Vector3, color: Color, tilt := 0.0) -> void:
		var shape := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = size
		var skin := StandardMaterial3D.new()
		skin.albedo_color = color
		skin.roughness = 0.7
		skin.metallic_specular = 0.2
		box.material = skin
		shape.mesh = box
		shape.position = Vector3(place.x, place.y, (place.z + PLOW_REACH_M) * way)
		shape.rotation.x = tilt * way
		root.add_child(shape)
	part.call(Vector3(2.12, 0.22, 0.05), Vector3(0, 0.17, 0.44), PLOW_COLOR, 0.35)
	part.call(Vector3(2.12, 0.26, 0.05), Vector3(0, 0.38, 0.47), PLOW_COLOR, -0.10)
	part.call(Vector3(2.12, 0.12, 0.05), Vector3(0, 0.54, 0.52), PLOW_COLOR, 0.55)
	part.call(Vector3(2.12, 0.07, 0.03), Vector3(0, 0.07, 0.40), Color("2c2e30"), 0.35)
	for side: float in [-1.0, 1.0]:
		part.call(Vector3(0.09, 0.09, 0.50 + PLOW_REACH_M), Vector3(side * 0.55, 0.36, 0.20 - PLOW_REACH_M / 2.0), Color("2c2e30"))
		part.call(Vector3(0.02, 0.42, 0.02), Vector3(side * 1.03, 0.80, 0.47), Color("c8281e"))
	body.add_child(root)
	return root


func _make(bodies: Array, profile: Dictionary) -> void:
	var length: float = profile.bodies[0].length_m.value
	match task:
		&"rail_grinding", &"rail_lubrication":
			for side: float in [-1.0, 1.0]:
				_emit(bodies[0], Vector3(side * 0.60, 0.06, length * 0.5), Vector3(side * 0.25, 0.25, 1.0), Vector3(0.03, 0.01, 0.25))
		&"snow_clearing":
			for side: float in [-1.0, 1.0]:
				_emit(bodies[0], Vector3(side * 0.75, 0.18, -0.80 if attachment == &"snowplow" else -0.25), Vector3(side * 1.0, 0.8, -0.35), Vector3(0.30, 0.08, 0.10))
		&"wire_deicing":
			# Der hintere Stromabnehmer trägt das Mittel auf.
			var at: float = profile.pantographs[-1].offset_m.value
			for i in bodies.size() - 1:
				at -= profile.bodies[i].length_m.value
			_emit(bodies[-1], Vector3(0, 5.45, at), Vector3(0, -0.2, 1.0), Vector3(0.35, 0.02, 0.05))


func _emit(body: Node3D, at: Vector3, way: Vector3, spread: Vector3) -> void:
	var look: Array = LOOKS[task]
	var emitter := CPUParticles3D.new()
	emitter.position = at
	emitter.amount = look[2]
	emitter.lifetime = look[3]
	emitter.local_coords = false
	emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	emitter.emission_box_extents = spread
	emitter.direction = way.normalized()
	emitter.spread = look[6]
	emitter.initial_velocity_min = look[7] * 0.5
	emitter.initial_velocity_max = look[7]
	emitter.gravity = Vector3(0, look[5], 0)
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grain := BoxMesh.new()
	# Funken ziehen einen Strich, Schnee und Tropfen nicht.
	grain.size = Vector3(look[4], look[4] * (7.0 if task == &"rail_grinding" else 1.0), look[4])
	emitter.particle_flag_align_y = task == &"rail_grinding"
	var skin := StandardMaterial3D.new()
	skin.albedo_color = look[0]
	skin.metallic_specular = 0.0
	skin.roughness = 1.0
	if look[0].a < 1.0:
		skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if look[1] > 0.0:
		skin.emission_enabled = true
		skin.emission = look[0]
		skin.emission_energy_multiplier = look[1]
	grain.material = skin
	emitter.mesh = grain
	emitter.emitting = false
	body.add_child(emitter)
	_emitters.append(emitter)
