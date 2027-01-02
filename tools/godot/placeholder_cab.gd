class_name PlaceholderCab
extends RefCounted
## Baut aus einem Fahrerstandsprofil ein PLATZHALTERPULT: Jedes Bedienelement und jede Anzeige bekommt einen Knoten,
## Anordnung und Form sind frei erfunden. Achsen und Ursprung wie beim vorderen Wagenkasten.

const FLOOR_Y := 0.72
const DIAL_M := 0.062
## Plätze der Ziffernanzeigen auf der Tafel, alle oberhalb der Tastenleiste am unteren Bildrand.
const TEXT_AT := {"next-stop": Vector2(0.13, 0.185), "speed": Vector2(0.13, 0.151), "time": Vector2(0.31, 0.151), "line-voltage": Vector2(0.13, 0.117),
	"brake-effort": Vector2(0.31, 0.117), "traction-current": Vector2(0.13, 0.083)}
const DESK := Color("35363a")
const PANEL := Color("1d1e21")
const RIM := Color("47494e")
const SCREEN := Color("0a0d10")
const CONSOLE := Color("2b2c30")
const COLORS := {"emergency-brake": Color("c22f36"), "bell": Color("d9a93c"), "sanding": Color("8a8f98"), "doors-release": Color("3f9a63"), "doors-close": Color("c98b34"),
	"hazard": Color("c4423d"), "drive": Color("3f9a63"), "brake": Color("c98b34"), "deadman": Color("5f636b"), "battery": Color("d9a93c"), "cab-key": Color("c9ccd1"), "parking-brake": Color("b0486a")}

## Tiefen, an denen die Innenkontur gemessen wird, und Abstand der Verkleidung zur Außenhaut.
const DEPTHS: Array[float] = [0.12, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]
const WALL_M := 0.03
const WALL_Z := 0.44

var _material: Callable
var _attach: Callable
## Innenkontur: x Tiefe hinter der Front, y halbe Breite.
var _walls := PackedVector2Array()
## Ende der Wandverkleidung links und rechts, denn Türen bleiben frei, und Tiefe der Trennwand.
var _wall_end := {-1.0: 2.0, 1.0: 2.0}
var _rear := 2.0


## Misst am fertigen Wagenmodell, wie breit der Kopf zwischen Boden und Pultkante innen ist. Je Tiefe zählt die schmalste Höhe.
static func outline(vehicle: Node3D, high: float) -> PackedVector2Array:
	var faces := PackedVector3Array()
	_faces(vehicle, Transform3D.IDENTITY, high, faces)
	var found := PackedVector2Array()
	for z in DEPTHS:
		var narrow := INF
		for step in 5:
			var y := lerpf(FLOOR_Y + 0.05, high - 0.02, step / 4.0)
			for side: float in [-1.0, 1.0]:
				var out := 0.0
				for i in range(0, faces.size(), 3):
					if minf(faces[i].z, minf(faces[i + 1].z, faces[i + 2].z)) > z or maxf(faces[i].z, maxf(faces[i + 1].z, faces[i + 2].z)) < z:
						continue
					var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(side * 3.0, y, z), Vector3(-side, 0, 0), faces[i], faces[i + 1], faces[i + 2])
					if hit != null:
						out = maxf(out, (hit as Vector3).x * side)
				narrow = minf(narrow, out)
		if narrow > 0.3:
			found.append(Vector2(z, narrow - WALL_M))
	return found


## Frontscheibe in der Wagenmitte: [Unterkante, Oberkante, Tiefe unten, Tiefe oben].
static func windscreen(vehicle: Node3D) -> Array:
	var low := Vector3(0, INF, 0)
	var high := Vector3(0, -INF, 0)
	for part: MeshInstance3D in vehicle.find_children("*", "MeshInstance3D", true, false):
		var to := Transform3D.IDENTITY
		var node: Node = part
		while node != vehicle:
			if node is Node3D:
				to = (node as Node3D).transform * to
			node = node.get_parent()
		for i in part.mesh.get_surface_count():
			var look := part.mesh.surface_get_material(i)
			if look == null or look.resource_path.get_file() != "glas.res":
				continue
			var arrays := part.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = to * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] else PackedInt32Array(range(points.size()))
			for c in range(0, corners.size(), 3):
				var a := points[corners[c]]
				var b := points[corners[c + 1]]
				var d := points[corners[c + 2]]
				# nur Flächen der Frontscheibe: vorn und quer zur Fahrt, nicht die schrägen Ecken
				if maxf(a.z, maxf(b.z, d.z)) > 1.0 or absf((b - a).cross(d - a).normalized().x) > 0.5:
					continue
				for q: Vector3 in [a, b, d]:
					if q.y < low.y - 0.0005 or (q.y < low.y + 0.0005 and absf(q.x) < absf(low.x)):
						low = q
					if q.y > high.y + 0.0005 or (q.y > high.y - 0.0005 and absf(q.x) < absf(high.x)):
						high = q
	return [low.y, high.y, low.z, high.z] if high.y - low.y > 0.5 else [1.25, 2.47, 0.10, 0.35]


static func _faces(node: Node, to: Transform3D, high: float, into: PackedVector3Array) -> void:
	for child in node.get_children():
		var here: Transform3D = to * (child as Node3D).transform if child is Node3D else to
		if child is MeshInstance3D and (child as MeshInstance3D).mesh:
			var all: PackedVector3Array = here * (child as MeshInstance3D).mesh.get_faces()
			for i in range(0, all.size(), 3):
				var box := AABB(all[i], Vector3.ZERO).expand(all[i + 1]).expand(all[i + 2])
				if box.position.z < DEPTHS[-1] + 0.1 and box.end.z > 0.0 and box.position.y < high and box.end.y > FLOOR_Y:
					into.append_array(all.slice(i, i + 3))
		_faces(child, here, high, into)


## Türen des vordersten Kastens: Vor einer Fahrgasttür endet der Fahrerraum, vor einer eigenen Tür des Fahrerraums nur die Verkleidung.
func fit(doors: Array) -> void:
	for door: Dictionary in doors:
		var start: float = door.offset_m.value - door.width_m.value / 2.0 - 0.02
		var side := 1.0 if door.side == "right" else -1.0
		if start < 2.0:
			_wall_end[side] = minf(_wall_end[side], maxf(start, 0.5))
			if start > 1.5:
				_rear = minf(_rear, start)
	for side: float in _wall_end:
		_wall_end[side] = minf(_wall_end[side], _rear)


## Halbe Innenbreite in der Tiefe z.
func _half(z: float) -> float:
	if z <= _walls[0].x:
		return _walls[0].y
	for i in _walls.size() - 1:
		if z <= _walls[i + 1].x:
			return lerpf(_walls[i].y, _walls[i + 1].y, inverse_lerp(_walls[i].x, _walls[i + 1].x, z))
	return _walls[-1].y


## Tiefen der Kontur zwischen from und to, mit beiden Enden.
func _steps(from: float, to: float) -> Array[float]:
	var steps: Array[float] = [from]
	for point in _walls:
		if point.x > from + 0.001 and point.x < to - 0.001:
			steps.append(point.x)
	steps.append(to)
	return steps


## Fläche mit zwei Seiten, damit sie auch durch die Scheiben von außen dicht aussieht.
func _sheet(kit: MeshKit, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3, color: Color) -> void:
	kit.quad("farbe", a, b, c, d, outward, color)
	kit.quad("farbe", a, b, c, d, -outward, color)


## Boden, Wände bis zur Pultkante, Ablage bis an die Scheibe und die Wand vor dem Fußraum, passend zum Wagenkasten.
func _close(kit: MeshKit, top: float, color: Color, shelf: Color) -> void:
	var front := maxf(_walls[0].x, 0.12)
	var steps := _steps(front, _rear)
	for i in steps.size() - 1:
		var z := steps[i]
		var next := steps[i + 1]
		_sheet(kit, Vector3(-_half(z), FLOOR_Y, z), Vector3(_half(z), FLOOR_Y, z), Vector3(_half(next), FLOOR_Y, next), Vector3(-_half(next), FLOOR_Y, next), Vector3.UP, color)
	for side: float in [-1.0, 1.0]:
		steps = _steps(front, _wall_end[side])
		for i in steps.size() - 1:
			var z := steps[i]
			var next := steps[i + 1]
			_sheet(kit, Vector3(side * _half(z), FLOOR_Y, z), Vector3(side * _half(next), FLOOR_Y, next), Vector3(side * _half(next), top + 0.04, next),
				Vector3(side * _half(z), top + 0.04, z), Vector3(-side, 0, 0), color)
	steps = _steps(front, WALL_Z + 0.02)
	for i in steps.size() - 1:
		var z := steps[i]
		var next := steps[i + 1]
		_sheet(kit, Vector3(-_half(z), top + 0.04, z), Vector3(_half(z), top + 0.04, z), Vector3(_half(next), top + 0.04, next), Vector3(-_half(next), top + 0.04, next), Vector3.UP, shelf)
	for z: float in [front, WALL_Z]:
		_sheet(kit, Vector3(-_half(z), FLOOR_Y, z), Vector3(_half(z), FLOOR_Y, z), Vector3(_half(z), top + 0.04, z), Vector3(-_half(z), top + 0.04, z), Vector3.BACK, color)


## Trennwand zum Fahrgastraum, darüber bleibt der Blick nach hinten frei.
func _partition(kit: MeshKit, eye_y: float) -> void:
	var z := _rear
	var wide := _half(z)
	_sheet(kit, Vector3(-wide, FLOOR_Y, z), Vector3(wide, FLOOR_Y, z), Vector3(wide, eye_y - 0.30, z), Vector3(-wide, eye_y - 0.30, z), Vector3.FORWARD, CONSOLE)
	kit.rod("farbe", Vector3(-wide, eye_y - 0.30, z), Vector3(wide, eye_y - 0.30, z), 0.018, RIM, 10)


## Geschlossener Unterbau neben dem Fahrer, von der Fußraumwand bis zur Tiefe rear und bis an die Seitenwand. inner: Tiefe -> Innenkante.
func _side_console(kit: MeshKit, side: float, high: float, rear: float, inner: Callable, color: Color) -> void:
	rear = minf(rear, _wall_end[side])
	var steps := _steps(WALL_Z, rear)
	for i in steps.size() - 1:
		var z := steps[i]
		var next := steps[i + 1]
		var near := Vector3(side * float(inner.call(z)), high, z)
		var far := Vector3(side * float(inner.call(next)), high, next)
		var drop := Vector3(0, FLOOR_Y - high, 0)
		kit.quad("farbe", near, Vector3(side * _half(z), high, z), Vector3(side * _half(next), high, next), far, Vector3.UP, color)
		kit.quad("farbe", near, far, far + drop, near + drop, Vector3(-side, 0, 0.3), color)
	var x: float = inner.call(rear)
	kit.quad("farbe", Vector3(side * x, FLOOR_Y, rear), Vector3(side * _half(rear), FLOOR_Y, rear), Vector3(side * _half(rear), high, rear), Vector3(side * x, high, rear), Vector3.BACK, color)


## walls: Innenkontur aus outline(), ohne Modell gilt ein gerader, schmaler Kasten.
func build(cab: Dictionary, material: Callable, attach: Callable, walls := PackedVector2Array()) -> Node3D:
	_material = material
	_attach = attach
	_walls = walls if walls.size() > 1 else PackedVector2Array([Vector2(0.12, 0.88), Vector2(2.0, 0.88)])
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var eye: Array = cab.eye.position_m
	var top: float = eye[2] - 0.70
	var kit := MeshKit.new()
	_close(kit, top, PANEL, CONSOLE)
	_partition(kit, eye[2])
	for side: float in [-1.0, 1.0]:
		_side_console(kit, side, top - 0.10, 1.25, func(_z: float) -> float: return 0.68, CONSOLE)
	var wide := minf(0.86, _half(0.42))
	# Pult: vorn flach, zum Fahrer hin geneigt
	kit.box("farbe", Vector3(0, (FLOOR_Y + top - 0.10) / 2.0, 0.50), Vector3(2.0 * wide - 0.10, top - 0.10 - FLOOR_Y, 0.28), DESK)
	kit.quad("farbe", Vector3(-wide, top + 0.04, 0.42), Vector3(wide, top + 0.04, 0.42), Vector3(wide, top - 0.05, 0.98), Vector3(-wide, top - 0.05, 0.98), Vector3.UP, DESK)
	kit.quad("farbe", Vector3(-wide, top - 0.05, 0.98), Vector3(wide, top - 0.05, 0.98), Vector3(wide, top - 0.13, 0.98), Vector3(-wide, top - 0.13, 0.98), Vector3.BACK, PANEL)
	kit.quad("farbe", Vector3(-wide, top - 0.13, 0.98), Vector3(wide, top - 0.13, 0.98), Vector3(wide, top - 0.13, 0.42), Vector3(-wide, top - 0.13, 0.42), Vector3.DOWN, PANEL)
	# Runde Vorderkante mit Handauflage
	kit.rod("farbe", Vector3(-wide, top - 0.075, 0.985), Vector3(wide, top - 0.075, 0.985), 0.030, RIM, 14)
	# Ablage unter der Scheibe mit Lüftungsschlitzen
	for i in 20:
		kit.box("farbe", Vector3(-0.57 + 0.06 * i, top + 0.043, 0.33), Vector3(0.042, 0.004, 0.10), PANEL)
	# Seitenkonsolen, zum Fahrer gedreht
	for side: float in [-1.0, 1.0]:
		var turn := Basis(Vector3.UP, side * deg_to_rad(-24))
		kit.box("farbe", Vector3(side * 0.80, top - 0.07, 0.98), Vector3(0.26, 0.10, 0.50), CONSOLE, turn)
		kit.box("farbe", Vector3(side * 0.80, top - 0.018, 0.98), Vector3(0.23, 0.006, 0.46), DESK, turn)
	# Anzeigentafel mit Blendschirm: Rahmen, eingelassene dunkle Felder, Schrauben
	var panel_low := Vector3(0, top + 0.03, 0.55)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-28))
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.10, -0.012), Vector3(1.04, 0.25, 0.05), RIM, tilt)
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.10, 0.004), Vector3(0.99, 0.215, 0.024), PANEL, tilt)
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.236, 0.030), Vector3(1.06, 0.014, 0.12), CONSOLE, tilt)
	for side: float in [-1.0, 1.0]:
		kit.box("farbe", panel_low + tilt * Vector3(side * 0.524, 0.115, 0.022), Vector3(0.014, 0.245, 0.10), CONSOLE, tilt)
		for high: float in [0.012, 0.195]:
			kit.rod("farbe", panel_low + tilt * Vector3(side * 0.483, high, 0.014), panel_low + tilt * Vector3(side * 0.483, high, 0.019), 0.0045, RIM, 8)
	for field: Array in [[-0.342, 0.135, 0.25, 0.125], [0.29, 0.116, 0.37, 0.185]]:
		kit.box("farbe", panel_low + tilt * Vector3(field[0], field[1], 0.013), Vector3(field[2] + 0.014, field[3] + 0.014, 0.008), RIM, tilt)
		kit.box("farbe", panel_low + tilt * Vector3(field[0], field[1], 0.0165), Vector3(field[2], field[3], 0.003), SCREEN, tilt)
	var part := MeshInstance3D.new()
	part.mesh = kit.build(material)
	_attach.call(root, "Pultkoerper", part)
	var order := {"left": 0, "right": 0, "bottom": 0, "top": 0}
	for control: Dictionary in cab.controls:
		var zone: String = control.touch.zone
		var i: int = order[zone]
		order[zone] += 1
		var at := Vector3.ZERO
		match zone:
			"right":
				at = Vector3(0.44 + 0.17 * (i % 2), 0, 0.86 - 0.14 * floorf(i / 2.0))
			"left":
				at = Vector3(-0.42 - 0.13 * (i % 3), 0, 0.88 - 0.13 * floorf(i / 3.0))
			"bottom":
				at = Vector3(-0.33 + 0.085 * (i % 8), 0, 0.90 - 0.075 * floorf(i / 8.0))
			_:
				at = Vector3(-0.10 + 0.10 * i, 0, 0.74)
		at.y = top + 0.04 - (at.z - 0.42) / 0.56 * 0.09
		if control.function in ["drive", "brake", "deadman"] and control.element == "pedal":      # Fußpedale auf dem Boden
			at = Vector3({"brake": -0.02, "drive": 0.18, "deadman": -0.24}[control.function], FLOOR_Y + 0.04, 0.92)
		_control(root, control, at)
	var lamps := 0
	var across := 4 if cab.instruments.filter(func(item: Dictionary) -> bool: return item.element == "lamp").size() <= 8 else 5
	var rows := 0
	for item: Dictionary in cab.instruments:
		var place := Vector3.ZERO
		if item.element == "needle":
			place = Vector3(0, 0.134, 0.02)
		elif item.element == "lamp":
			place = Vector3(-0.42 + 0.052 * (lamps % 4) if across == 4 else -0.438 + 0.048 * (lamps % 5), 0.165 - 0.055 * floorf(float(lamps) / across), 0.02)
			lamps += 1
		else:
			var free := Vector2(0.31, 0.083 - 0.034 * rows)
			rows += int(not TEXT_AT.has(item.function))
			var spot: Vector2 = TEXT_AT.get(item.function, free)
			place = Vector3(spot.x, spot.y, 0.02)
		_instrument(root, item, panel_low + tilt * place, tilt)
	return root


func _node(kit: MeshKit, at: Vector3, turn := Basis.IDENTITY) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = kit.build(_material)
	part.transform = Transform3D(turn, at)
	return part


func _control(root: Node3D, control: Dictionary, at: Vector3) -> void:
	var kit := MeshKit.new()
	var color: Color = COLORS.get(control.function, Color("9a98a0"))
	match control.element:
		"lever":
			kit.rod("farbe", Vector3(0, -0.005, 0), Vector3(0, 0.022, 0), 0.040, Color("17181a"), 16)
			kit.rod("farbe", Vector3(0, 0.02, 0), Vector3(0, 0.045, 0), 0.026, Color("26272a"), 14)
			kit.rod("farbe", Vector3(0, 0.04, 0), Vector3(0, 0.17, 0), 0.009, Color("b4b6ba"), 10)
			kit.rod("farbe", Vector3(-0.034, 0.185, 0), Vector3(0.034, 0.185, 0), 0.021, Color("17181a"), 14)
			kit.rod("farbe", Vector3(0, 0.15, 0), Vector3(0, 0.185, 0), 0.016, Color("17181a"), 12)
			if control.function == "drive-brake":
				# Kulisse mit Strichen für die Fahr- und Bremsstufen
				for i in 7:
					kit.box("farbe", Vector3(0.062, 0.004, -0.06 + 0.02 * i), Vector3(0.016 if i == 3 else 0.010, 0.002, 0.0025), Color("d9dade"))
		"switch":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.035, 0), 0.007, color, 6)
		"rotary":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.022, 0), 0.021, Color("1f1e22"), 12)
			kit.box("farbe", Vector3(0, 0.026, -0.008), Vector3(0.008, 0.012, 0.034), Color.WHITE)
		"pedal":
			kit.box("farbe", Vector3(0, 0.012, 0), Vector3(0.07, 0.024, 0.09), color)
		_:
			var wide := 0.034 if control.function == "emergency-brake" else 0.018
			kit.rod("farbe", Vector3(0, -0.004, 0), Vector3(0, 0.006, 0), wide * 1.28, Color("6b6e74") if wide < 0.03 else Color("d9b32c"), 18)
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.013 if wide < 0.03 else 0.034, 0), wide, color, 18)
	_attach.call(root, control.node, _node(kit, at))


## Zeiger drehen um ihre z-Achse, Lampen schaltet die App über die Sichtbarkeit, Ziffern sind Label3D.
func _instrument(root: Node3D, item: Dictionary, at: Vector3, tilt: Basis) -> void:
	match item.element:
		"needle":
			var dial := MeshKit.new()
			dial.rod("farbe", Vector3(0, 0, -0.014), Vector3(0, 0, -0.002), DIAL_M * 1.10, Color("5a5d63"), 36)
			dial.rod("farbe", Vector3(0, 0, -0.012), Vector3(0, 0, -0.0012), DIAL_M, Color("15171a"), 36)
			for i in 17:
				var fine := deg_to_rad(225.0 - 270.0 * i / 16.0)
				var mark := Vector3(cos(fine), sin(fine), 0)
				dial.rod("farbe", mark * DIAL_M * 0.86, mark * DIAL_M * 0.94, 0.0009, Color("c9ccd1"), 4, false)
			for i in 9:
				var angle := deg_to_rad(225.0 - 270.0 * i / 8.0)
				var way := Vector3(cos(angle), sin(angle), 0)
				dial.rod("farbe", way * DIAL_M * 0.76 + Vector3(0, 0, -0.003), way * DIAL_M * 0.93 + Vector3(0, 0, -0.003), 0.0016, Color("f1f2f4"), 4, false)
			_attach.call(root, item.node + "-blatt", _node(dial, at, tilt))
			var needle := MeshKit.new()
			needle.box("farbe", Vector3(0, DIAL_M * 0.33, 0.002), Vector3(0.0032, DIAL_M * 0.92, 0.002), Color("ff5a3c"))
			needle.rod("farbe", Vector3(0, 0, 0), Vector3(0, 0, 0.005), 0.007, Color("26252a"), 10)
			_attach.call(root, item.node, _node(needle, at, tilt))
		"lamp":
			var lamp := MeshKit.new()
			var glow := {"doors-closed": "licht-gruen", "battery": "licht-gruen", "fault": "licht-gelb", "wheel-slip": "licht-gelb", "sanding": "licht-gelb", "indicator": "licht-gelb"}
			lamp.box(glow.get(item.function, "licht-rot"), Vector3.ZERO, Vector3(0.040, 0.030, 0.008), Color.WHITE)
			var part := _node(lamp, at, tilt)
			part.visible = false
			var socket := MeshKit.new()
			socket.box("farbe", Vector3(0, 0, -0.004), Vector3(0.046, 0.036, 0.006), Color("55525a"))
			_attach.call(root, item.node + "-fassung", _node(socket, at, tilt))
			_attach.call(root, item.node, part)
		_:
			var text := Label3D.new()
			text.text = "–"
			text.font_size = 40
			text.pixel_size = 0.0006
			text.modulate = Color("9fe0b4")
			text.outline_size = 0
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			text.transform = Transform3D(tilt, at)
			_attach.call(root, item.node, text)
