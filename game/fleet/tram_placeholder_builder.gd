class_name TramPlaceholderBuilder
extends RefCounted
## Baut aus einem TramVehicleProfile eine Platzhalter-Szene mit Gelenkkette, Drehzapfen, Türpunkten und Hüllkörpern.
## Achsen wie im Spiel: Spitze bei z = 0, nach hinten steigt z, y ist die Höhe über Schienenoberkante, x zeigt nach rechts.
## Ein Blender-Modell ersetzt später je Wagenteil nur die Kinder von „Huelle“, alle Lagen bleiben.

const FLOOR_M := 0.30
const BELLOWS_M := 0.12
const WHEEL_RADIUS_M := 0.30
## Ohne belegte Höhe zeichnet der Platzhalter diese.
const FALLBACK_HEIGHT_M := 1.0
const COLORS := {&"passenger": Color("dfe5df"), &"special": Color("9fc48f"), &"service": Color("d8641c"), &"historical": Color("d9c79a")}
const DARK := Color("3a3d40")


static func build(profile: TramVehicleProfile) -> Node3D:
	var root := Node3D.new()
	root.name = String(profile.id).to_pascal_case()
	root.set_meta("fleet_id", String(profile.id))
	root.set_meta("fleet_numbers", profile.fleet_numbers)
	root.set_meta("estimated", profile.estimated)
	var parent := root
	var start := 0.0
	var height := (profile.height_m if profile.height_m > 0.0 else FALLBACK_HEIGHT_M)
	for i in profile.body_lengths_m.size():
		# Jeder Wagenteil hängt drehbar am Gelenk des vorderen, der Ursprung liegt genau im Gelenkpunkt.
		var body := _child(parent, "Wagenteil%d" % (i + 1), Vector3(0, 0, profile.joint_offsets_m[i - 1] - start if i else 0.0))
		start = profile.joint_offsets_m[i - 1] if i else 0.0
		var length := profile.body_lengths_m[i]
		_shell(body, profile, length, height, i)
		for k in profile.bogie_offsets_m.size():
			if _holds(profile, i, profile.bogie_offsets_m[k]):
				_bogie(body, profile, k, profile.bogie_offsets_m[k] - start)
		for k in profile.doors.size():
			var door := profile.doors[k]
			if _holds(profile, i, door.offset_m):
				var side := 1.0 if door.side == &"right" else -1.0
				var point := Marker3D.new()
				point.set_meta("width_m", door.width_m)
				_child(body, "Tuer%d" % (k + 1), Vector3(side * profile.width_m / 2.0, FLOOR_M, door.offset_m - start), point)
		for k in profile.pantograph_offsets_m.size():
			if _holds(profile, i, profile.pantograph_offsets_m[k]):
				_child(body, "Stromabnehmer%d" % (k + 1), Vector3(0, height, profile.pantograph_offsets_m[k] - start), Marker3D.new())
		parent = body
	_equipment(root, profile, height)
	for node in root.find_children("*", "", true, false):
		node.owner = root
	return root


## Liegt eine Stelle auf Wagenteil i? Das letzte Teil nimmt auch sein hinteres Ende.
static func _holds(profile: TramVehicleProfile, i: int, at_m: float) -> bool:
	var from := profile.joint_offsets_m[i - 1] if i else 0.0
	return at_m >= from and (i == profile.body_lengths_m.size() - 1 or at_m < from + profile.body_lengths_m[i])


static func _child(parent: Node, name: String, place: Vector3, node: Node3D = null) -> Node3D:
	var out := node if node else Node3D.new()
	out.name = name
	out.position = place
	parent.add_child(out)
	return out


static func _shell(body: Node3D, profile: TramVehicleProfile, length: float, height: float, index: int) -> void:
	var last := profile.body_lengths_m.size() - 1
	var front := BELLOWS_M if index > 0 else 0.0
	var rear := BELLOWS_M if index < last else 0.0
	var box := Vector3(profile.width_m, height - FLOOR_M if height > FLOOR_M * 2.0 else height, length - front - rear)
	var middle := Vector3(0, height - box.y / 2.0, front + box.z / 2.0)
	var hull := _child(body, "Huelle", Vector3.ZERO)
	_box(hull, "Kasten", box, middle, COLORS[profile.category])
	if rear > 0.0:
		_box(hull, "Faltenbalg", Vector3(box.x * 0.92, box.y * 0.92, BELLOWS_M * 2.0), Vector3(0, middle.y, length), DARK)
	var area := Area3D.new()
	area.monitoring = false
	_child(body, "Begrenzung", middle, area)
	var form := BoxShape3D.new()
	form.size = box
	form.resource_scene_unique_id = "form%d" % (index + 1)
	var shape := CollisionShape3D.new()
	shape.shape = form
	_child(area, "Form", Vector3.ZERO, shape)


static func _bogie(body: Node3D, profile: TramVehicleProfile, k: int, at_m: float) -> void:
	var pivot := _child(body, "Drehzapfen%d" % (k + 1), Vector3(0, WHEEL_RADIUS_M, at_m))
	pivot.set_meta("powered", profile.bogie_powered[k])
	var half := profile.bogie_wheelbases_m[k] / 2.0
	for end: float in ([-1.0, 1.0] if half > 0.0 else [0.0]):
		var axle := _child(pivot, "Achse%d" % (1 if end <= 0.0 else 2), Vector3(0, 0, end * half))
		for side: float in [-1.0, 1.0]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = WHEEL_RADIUS_M
			wheel.bottom_radius = WHEEL_RADIUS_M
			wheel.height = 0.10
			wheel.radial_segments = 20
			wheel.material = _skin(DARK)
			var disc := MeshInstance3D.new()
			disc.mesh = wheel
			disc.rotation.z = PI / 2.0
			_child(axle, "RadRechts" if side > 0.0 else "RadLinks", Vector3(side * profile.gauge_mm / 2000.0, 0, 0), disc)


## Punkte für die Sonderausrüstung, die Lage ist angenommen.
static func _equipment(root: Node3D, profile: TramVehicleProfile, height: float) -> void:
	var first := root.get_node("Wagenteil1")
	var length := profile.body_lengths_m[0]
	if profile.has_equipment(&"rail_grinder"):
		_box(_child(first, "Schleifgeraet", Vector3(0, 0, length / 2.0)), "Rahmen", Vector3(1.6, 0.18, 1.1), Vector3(0, 0.18, 0), DARK)
	if profile.has_equipment(&"snowplow") and profile.bogie_offsets_m.size() > 0:
		_child(first, "AnbaupunktSchneepflug", Vector3(0, 0.35, 0), Marker3D.new())
	if profile.has_equipment(&"catenary_observation"):
		_box(_child(first, "Beobachtungskanzel", Vector3(0, height, minf(length * 0.7, 6.6))), "Glas", Vector3(1.1, 0.4, 1.3), Vector3(0, 0.2, 0), Color("6b8791"))
	if profile.has_equipment(&"driving_school"):
		_child(first, "Fahrlehrerpult", Vector3(0.55, FLOOR_M + 0.9, 1.9), Marker3D.new())
	if profile.has_equipment(&"two_way_shunter"):
		_child(first, "Strassenraeder", Vector3(0, 0, length / 2.0), Marker3D.new())


static func _box(parent: Node, name: String, size: Vector3, place: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _skin(color)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	_child(parent, name, place, part)


static func _skin(color: Color) -> StandardMaterial3D:
	var out := StandardMaterial3D.new()
	out.albedo_color = color
	out.metallic_specular = 0.0
	return out
