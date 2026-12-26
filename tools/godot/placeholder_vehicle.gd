class_name PlaceholderVehicle
extends RefCounted
## Baut aus einem Fahrzeugprofil ein PLATZHALTERMODELL: Maße, Drehgestelle, Gelenke und Türen stimmen mit dem Profil überein,
## Form, Farben und Einrichtung sind frei erfunden und zeigen kein echtes Fahrzeug.
##
## Örtliche Achsen: x rechts, y über Schienenoberkante, z nach hinten. Der Ursprung eines Wagenkastens liegt an seinem vorderen Ende.

const LABEL := "PLATZHALTERMODELL · kein Original"
const PAINT := Color("e9e7ea")
const ACCENT := Color("d98aa8")
const TRIM := Color("4a4650")
const INSIDE := Color("dcd9d6")
const FLOOR := Color("6d6a70")
const SEAT := Color("7d6f93")
const POLE := Color("d8b34a")
const DARK := Color("26252a")
const STEEL := Color("7a7a80")
const SKIRT_Y := 0.24
const SILL_Y := 0.98
const HEAD_Y := 2.46
const EAVE_Y := 3.08
const CEILING_Y := 2.38
const LOW_FLOOR_Y := 0.35
const NOSE_M := 1.7
const GAP_M := 0.28

var _profile: Dictionary
var _material: Callable
var _attach: Callable
var _half: float
var _roof: float


## attach(root, path, node) hängt einen Knoten samt Zwischenknoten ein.
func build(profile: Dictionary, material: Callable, attach: Callable) -> Node3D:
	_profile = profile
	_material = material
	_attach = attach
	_half = profile.width_m.value / 2.0
	_roof = profile.height_m.value - 0.32
	var root := Node3D.new()
	root.name = "Vehicle"
	var parts: Dictionary = profile.visual.get("part_nodes", {})
	var front := 0.0
	for i in profile.bodies.size():
		var body: Dictionary = profile.bodies[i]
		_body(root, body, front, i == 0, i == profile.bodies.size() - 1, parts)
		front += body.length_m.value
	for bogie: Dictionary in profile.bogies:
		_bogie(root, bogie, parts)
	return root


## Aufschrift an der Seitenwand. Jedes Fahrzeug mit Rekonstruktionsstufe 5 trägt sie.
static func hint(at: Vector3, side: float) -> Label3D:
	var label := Label3D.new()
	label.text = LABEL
	label.font_size = 48
	label.pixel_size = 0.0036
	label.modulate = Color("5b4a55")
	label.outline_size = 0
	label.position = at
	label.rotation.y = side * PI / 2.0
	return label


func _mesh(kit: MeshKit) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = kit.build(_material)
	return part


## Halbe Breite des Kastens z Meter hinter der Front, mit verjüngtem Bug.
func _width_at(z: float) -> float:
	var t := clampf(z / NOSE_M, 0.0, 1.0)
	return _half * lerpf(0.76, 1.0, sin(t * PI / 2.0))


## Punkt der Außenhaut. nose ist 1 am Bug, -1 am Heck, 0 dazwischen; length die Kastenlänge.
func _skin(side: float, z: float, y: float, length: float, first: bool, last: bool) -> Vector3:
	var from_end := INF
	if first and z < NOSE_M:
		from_end = z
	if last and length - z < NOSE_M:
		from_end = length - z
	if from_end == INF:
		return Vector3(side * _half, y, z)
	var rake := maxf(0.0, y - 1.05) * 0.26 * (1.0 - from_end / NOSE_M)
	var shifted := from_end + 0.16 * (1.0 - from_end / NOSE_M) + rake
	return Vector3(side * _width_at(from_end), y, shifted if first and z < NOSE_M else length - shifted)


func _body(root: Node3D, body: Dictionary, front: float, first: bool, last: bool, parts: Dictionary) -> void:
	var length: float = body.length_m.value
	var from := 0.0 if first else GAP_M
	var to := length if last else length - GAP_M
	var path: String = _profile.visual.body_nodes[body.id]
	var node := Node3D.new()
	node.position.z = front
	_attach.call(root, path, node)
	var kit := MeshKit.new()
	var doors := {-1.0: [], 1.0: []}
	for door: Dictionary in _profile.doors:
		if door.body_id == body.id:
			doors[1.0 if door.side == "right" else -1.0].append([door.offset_m.value - front - door.width_m.value / 2.0, door.offset_m.value - front + door.width_m.value / 2.0, door])
	for side: float in [-1.0, 1.0]:
		_side(kit, side, from, to, length, first, last, doors[side])
	_roof_and_floor(kit, body, front, from, to, length, first, last)
	for end: Array in [[first, from, -1.0], [last, to, 1.0]]:
		if end[0]:
			_nose(kit, length, end[2] < 0.0)
		else:
			_gangway(kit, end[1], end[2])
	var shell := _mesh(kit)
	_attach.call(root, path + "/Kasten", shell)
	for side: float in [-1.0, 1.0]:
		for entry: Array in doors[side]:
			_door(root, entry, side, parts.get("doors", {}).get(entry[2].id, []))
		var label := hint(Vector3(side * (_half + 0.012), 2.74, length / 2.0), side)
		_attach.call(root, path + ("/HinweisRechts" if side > 0.0 else "/HinweisLinks"), label)
	if first:
		_lamps(root, parts.get("headlights", []), "licht-weiss", 0.13, 0.76, 0.62, Vector2(0.24, 0.15))
	if last:
		_lamps(root, parts.get("taillights", []), "licht-rot", length - 0.13, 0.80, 0.70, Vector2(0.12, 0.10))
		_lamps(root, parts.get("brakelights", []), "licht-rot", length - 0.13, 0.92, 0.70, Vector2(0.22, 0.08))
	for pair: Array in [["indicators_left", -1.0], ["indicators_right", 1.0]]:
		for item: String in parts.get(pair[0], []):
			if item.begins_with(path + "/"):
				var lamp := MeshKit.new()
				var z := 0.34 if first else length - 0.34
				var at := _skin(pair[1], z, 0.80, length, first, last)
				lamp.box("licht-gelb", at + Vector3(pair[1] * 0.01, 0, 0), Vector3(0.05, 0.10, 0.18), Color.WHITE)
				var part := _mesh(lamp)
				part.visible = false
				_attach.call(root, item, part)
	for entry: Dictionary in _profile.pantographs:
		if entry.offset_m.value >= front and entry.offset_m.value < front + length:
			_pantograph(root, entry.offset_m.value - front, parts)


## Eine Längsseite: Schürze, Fensterband, Oberteil. Türöffnungen bleiben frei.
func _side(kit: MeshKit, side: float, from: float, to: float, length: float, first: bool, last: bool, doors: Array) -> void:
	var marks: Array[float] = [from, to]
	if first:
		marks.append_array([0.4, 0.85, 1.3, NOSE_M])
	if last:
		marks.append_array([length - 0.4, length - 0.85, length - 1.3, length - NOSE_M])
	for door: Array in doors:
		marks.append_array([door[0], door[1]])
	marks.sort()
	var steps: Array[float] = []
	for i in marks.size() - 1:
		var size := marks[i + 1] - marks[i]
		if size < 0.01:
			continue
		var is_door := doors.any(func(d: Array) -> bool: return absf(d[0] - marks[i]) < 0.01)
		var pieces := 1 if is_door else maxi(1, ceili(size / 1.55))
		for k in pieces:
			steps.append(marks[i] + size * k / pieces)
	steps.append(marks[-1])
	var out := Vector3(side, 0, 0)
	for i in steps.size() - 1:
		var a := steps[i]
		var b := steps[i + 1]
		var is_door := doors.any(func(d: Array) -> bool: return a > d[0] - 0.01 and b < d[1] + 0.01)
		var at := func(z: float, y: float, inset := 0.0) -> Vector3:
			var p := _skin(side, z, y, length, first, last)
			return p - Vector3(side * inset, 0, 0)
		kit.quad("lack", at.call(a, HEAD_Y), at.call(b, HEAD_Y), at.call(b, EAVE_Y), at.call(a, EAVE_Y), out, PAINT)
		kit.quad("innen", at.call(a, HEAD_Y - 0.1, 0.05), at.call(b, HEAD_Y - 0.1, 0.05), at.call(b, EAVE_Y, 0.05), at.call(a, EAVE_Y, 0.05), -out, INSIDE)
		if is_door:
			for z: float in [a, b]:
				kit.quad("farbe", at.call(z, SKIRT_Y), at.call(z, HEAD_Y), at.call(z, HEAD_Y, 0.07), at.call(z, SKIRT_Y, 0.07), Vector3(0, 0, 1 if z == a else -1), TRIM)
			kit.quad("farbe", at.call(a, SKIRT_Y), at.call(b, SKIRT_Y), at.call(b, LOW_FLOOR_Y - 0.05), at.call(a, LOW_FLOOR_Y - 0.05), out, TRIM)
			continue
		kit.quad("lack", at.call(a, SKIRT_Y), at.call(b, SKIRT_Y), at.call(b, 0.62), at.call(a, 0.62), out, ACCENT)
		kit.quad("lack", at.call(a, 0.62), at.call(b, 0.62), at.call(b, SILL_Y), at.call(a, SILL_Y), out, PAINT)
		kit.quad("innen", at.call(a, SKIRT_Y, 0.05), at.call(b, SKIRT_Y, 0.05), at.call(b, SILL_Y, 0.05), at.call(a, SILL_Y, 0.05), -out, INSIDE)
		kit.quad("farbe", at.call(a, SILL_Y), at.call(b, SILL_Y), at.call(b, SILL_Y, 0.05), at.call(a, SILL_Y, 0.05), Vector3.UP, TRIM)
		var post := minf(0.055, (b - a) * 0.2)
		for edge: Array in [[a, a + post], [b - post, b]]:
			kit.quad("farbe", at.call(edge[0], SILL_Y), at.call(edge[1], SILL_Y), at.call(edge[1], HEAD_Y), at.call(edge[0], HEAD_Y), out, DARK)
			kit.quad("innen", at.call(edge[0], SILL_Y, 0.05), at.call(edge[1], SILL_Y, 0.05), at.call(edge[1], HEAD_Y, 0.05), at.call(edge[0], HEAD_Y, 0.05), -out, INSIDE)
		kit.quad("glas", at.call(a + post, SILL_Y, 0.02), at.call(b - post, SILL_Y, 0.02), at.call(b - post, HEAD_Y, 0.02), at.call(a + post, HEAD_Y, 0.02), out, Color.WHITE)


## Bug oder Heck: Schürze, Scheibe, Dachblende.
func _nose(kit: MeshKit, length: float, is_front: bool) -> void:
	var out := Vector3(0, 0, -1.0 if is_front else 1.0)
	var bands: Array[float] = [SKIRT_Y, 0.62, 1.05, 2.68, EAVE_Y]
	var colors: Array[Color] = [ACCENT, PAINT, Color.WHITE, DARK]
	var point := func(t: float, y: float) -> Vector3:
		var edge := _skin(1.0, 0.0 if is_front else length, y, length, is_front, not is_front)
		var bulge := 0.16 * (1.0 - t * t)
		return Vector3(edge.x * t, y, edge.z - bulge if is_front else edge.z + bulge)
	var cuts: Array[float] = [-1.0, -0.5, 0.0, 0.5, 1.0]
	for k in 4:
		for i in 4:
			var glass := k == 2
			kit.quad("glas" if glass else "lack" if k < 2 else "farbe", point.call(cuts[i], bands[k]), point.call(cuts[i + 1], bands[k]),
				point.call(cuts[i + 1], bands[k + 1]), point.call(cuts[i], bands[k + 1]), out, colors[k])
			if not glass:
				var back := -out * 0.05
				kit.quad("farbe", point.call(cuts[i], bands[k]) + back, point.call(cuts[i + 1], bands[k]) + back,
					point.call(cuts[i + 1], bands[k + 1]) + back, point.call(cuts[i], bands[k + 1]) + back, -out, TRIM)
	var rim := _skin(1.0, 0.0 if is_front else length, EAVE_Y, length, is_front, not is_front)
	for i in 4:    # Stirn des Daches
		kit.quad("lack", point.call(cuts[i], EAVE_Y), point.call(cuts[i + 1], EAVE_Y), Vector3((rim.x - 0.22) * cuts[i + 1], _roof, rim.z),
			Vector3((rim.x - 0.22) * cuts[i], _roof, rim.z), out + Vector3.UP, PAINT)
	for side: float in [-1.0, 1.0]:    # Holme neben der Scheibe
		var low: Vector3 = point.call(side, 1.05)
		var high: Vector3 = point.call(side, 2.68)
		kit.rod("farbe", low, high, 0.045, DARK, 6, false)


func _roof_and_floor(kit: MeshKit, body: Dictionary, front: float, from: float, to: float, length: float, first: bool, last: bool) -> void:
	var stations: Array[float] = [from, to]
	if first:
		stations.append_array([0.4, 0.85, 1.3, NOSE_M])
	if last:
		stations.append_array([length - 0.4, length - 0.85, length - 1.3, length - NOSE_M])
	stations.sort()
	for i in stations.size() - 1:
		var a := stations[i]
		var b := stations[i + 1]
		for side: float in [-1.0, 1.0]:
			var p := _skin(side, a, EAVE_Y, length, first, last)
			var q := _skin(side, b, EAVE_Y, length, first, last)
			var up := Vector3(-side * 0.22, _roof - EAVE_Y, 0)
			kit.quad("lack", p, q, q + up, p + up, Vector3(side, 1, 0), PAINT)
			kit.quad("lack", p + up, q + up, Vector3(0, _roof, q.z), Vector3(0, _roof, p.z), Vector3.UP, Color("c9c6ca"))
			kit.quad("innen", Vector3(p.x - side * 0.05, CEILING_Y, p.z), Vector3(q.x - side * 0.05, CEILING_Y, q.z), Vector3(0, CEILING_Y + 0.03, q.z), Vector3(0, CEILING_Y + 0.03, p.z), Vector3.DOWN, Color("efedea"))
			kit.quad("farbe", Vector3(p.x, SKIRT_Y, p.z), Vector3(q.x, SKIRT_Y, q.z), Vector3(0, SKIRT_Y, q.z), Vector3(0, SKIRT_Y, p.z), Vector3.DOWN, DARK)
	for x: float in [-0.45, 0.45]:
		kit.box("licht-innen", Vector3(x, CEILING_Y - 0.005, (from + to) / 2.0), Vector3(0.12, 0.02, (to - from) * 0.86), Color.WHITE)
	for z: float in [from + (to - from) * 0.3, from + (to - from) * 0.72]:   # Dachkästen
		if not _profile.pantographs.any(func(p: Dictionary) -> bool: return absf(p.offset_m.value - front - z) < 1.6):
			kit.box("farbe", Vector3(0, _roof + 0.12, z), Vector3(1.5, 0.22, minf(2.0, (to - from) * 0.28)), Color("b7b4b8"))
	_interior(kit, body, front, from, to, length, first, last)


## Fußbodenhöhe über dem Kastenabschnitt: niederflurig, über Drehgestellen angehoben.
func _floor_y(body: Dictionary, front: float, z: float, first: bool, last: bool, length: float) -> float:
	if first and z < 1.95 or last and length - z < 0.9:
		return 0.72
	for bogie: Dictionary in _profile.bogies:
		if bogie.body_id == body.id and absf(bogie.offset_m.value - front - z) < bogie.wheelbase_m.value / 2.0 + 0.45:
			return 0.72 if bogie.powered else 0.50
	return LOW_FLOOR_Y


func _interior(kit: MeshKit, body: Dictionary, front: float, from: float, to: float, length: float, first: bool, last: bool) -> void:
	var step := 0.25
	var z := from
	var begin := from
	var height := _floor_y(body, front, from + 0.01, first, last, length)
	while z < to - 0.001:
		z = minf(z + step, to)
		var here := _floor_y(body, front, minf(z + 0.01, to), first, last, length)
		if here != height or z >= to - 0.001:
			var a := maxf(begin, 0.25) if first else begin
			var b := minf(z, length - 0.25) if last else z
			var w := minf(_width_at(a) if first else _half, _width_at(length - b) if last else _half) - 0.05
			kit.quad("innen", Vector3(-w, height, a), Vector3(w, height, a), Vector3(w, height, b), Vector3(-w, height, b), Vector3.UP, FLOOR)
			if z < to - 0.001:
				var riser := 1.0 if here > height else -1.0
				kit.quad("innen", Vector3(-w, height, z), Vector3(w, height, z), Vector3(w, here, z), Vector3(-w, here, z), Vector3(0, 0, -riser), TRIM)
			begin = z
			height = here
	var doors: Array = _profile.doors.filter(func(d: Dictionary) -> bool: return d.body_id == body.id)
	var blocked := func(side: float, at: float) -> bool:
		return doors.any(func(d: Dictionary) -> bool: return (1.0 if d.side == "right" else -1.0) == side and absf(d.offset_m.value - front - at) < d.width_m.value / 2.0 + 0.35)
	var row := (2.5 if first else from + 0.75)
	var turn := 1.0
	while row < (length - 1.4 if last else to - 0.6):
		var y := _floor_y(body, front, row, first, last, length)
		for side: float in [-1.0, 1.0]:
			if blocked.call(side, row):
				continue
			for x: float in ([0.42, 0.88] if y > LOW_FLOOR_Y or side < 0.0 else [0.88]):
				_seat(kit, Vector3(side * x, y, row), turn)
		row += 0.82
		turn = -turn
	for d: Dictionary in doors:
		for edge: float in [-1.0, 1.0]:
			var at: float = d.offset_m.value - front + edge * (d.width_m.value / 2.0 + 0.12)
			if at > from + 0.1 and at < to - 0.1:
				var x := (1.0 if d.side == "right" else -1.0) * 0.72
				kit.rod("innen", Vector3(x, _floor_y(body, front, at, first, last, length), at), Vector3(x, CEILING_Y, at), 0.018, POLE, 6, false)
	if first:    # Trennwand hinter dem Fahrer
		var w := _half - 0.06
		var wall := 2.0
		for side: float in [-1.0, 1.0]:
			kit.box("innen", Vector3(side * (w + 0.36) / 2.0, (0.72 + 1.45) / 2.0, wall), Vector3(w - 0.36, 1.45 - 0.72, 0.05), INSIDE)
			kit.box("glas", Vector3(side * (w + 0.36) / 2.0, (1.45 + CEILING_Y) / 2.0, wall), Vector3(w - 0.40, CEILING_Y - 1.47, 0.02), Color.WHITE)
			kit.box("farbe", Vector3(side * 0.36, (0.72 + CEILING_Y) / 2.0, wall), Vector3(0.05, CEILING_Y - 0.72, 0.06), TRIM)
		kit.box("farbe", Vector3(0, 0.72 + 0.4, 1.78), Vector3(0.46, 0.10, 0.44), DARK)      # Fahrersitz
		kit.box("farbe", Vector3(0, 0.72 + 0.75, 1.93), Vector3(0.44, 0.60, 0.08), DARK)


func _seat(kit: MeshKit, at: Vector3, turn: float) -> void:
	kit.box("innen", at + Vector3(0, 0.43, 0), Vector3(0.41, 0.07, 0.42), SEAT)
	kit.box("innen", at + Vector3(0, 0.76, 0.20 * turn), Vector3(0.41, 0.60, 0.06), SEAT)
	kit.box("farbe", at + Vector3(0, 0.20, 0), Vector3(0.10, 0.40, 0.10), TRIM)


## Übergang am Gelenk: Stirnrahmen und halber Faltenbalg. Beide Hälften überlappen sich in der Gelenkmitte.
func _gangway(kit: MeshKit, at: float, direction: float) -> void:
	var out := Vector3(0, 0, direction)
	var w := _half - 0.02
	var inner := 0.62
	for side: float in [-1.0, 1.0]:
		kit.quad("farbe", Vector3(side * inner, SKIRT_Y, at), Vector3(side * w, SKIRT_Y, at), Vector3(side * w, EAVE_Y, at), Vector3(side * inner, EAVE_Y, at), out, TRIM)
		kit.quad("innen", Vector3(side * inner, SKIRT_Y, at), Vector3(side * w, SKIRT_Y, at), Vector3(side * w, EAVE_Y, at), Vector3(side * inner, EAVE_Y, at), -out, INSIDE)
	kit.quad("farbe", Vector3(-w, 2.25, at), Vector3(w, 2.25, at), Vector3(w, EAVE_Y, at), Vector3(-w, EAVE_Y, at), out, TRIM)
	kit.quad("innen", Vector3(-w, 2.25, at), Vector3(w, 2.25, at), Vector3(w, EAVE_Y, at), Vector3(-w, EAVE_Y, at), -out, INSIDE)
	var reach := GAP_M + 0.10
	var folds := 5
	for i in folds:
		var a := at + direction * reach * i / folds
		var b := at + direction * reach * (i + 1) / folds
		var bulge := 0.0 if i % 2 == 0 else 0.035
		for ring: Array in [[1.04 + bulge, 2.92 + bulge, 1.0, DARK], [0.66, 2.24, -1.0, Color("55525a")]]:
			var x: float = ring[0]
			var top: float = ring[1]
			for side: float in [-1.0, 1.0]:
				kit.quad("farbe", Vector3(side * x, 0.36, a), Vector3(side * x, 0.36, b), Vector3(side * x, top, b), Vector3(side * x, top, a), Vector3(side * ring[2], 0, 0), ring[3])
			kit.quad("farbe", Vector3(-x, top, a), Vector3(x, top, a), Vector3(x, top, b), Vector3(-x, top, b), Vector3(0, ring[2], 0), ring[3])
	kit.quad("innen", Vector3(-0.66, 0.352, at), Vector3(0.66, 0.352, at), Vector3(0.66, 0.352, at + direction * reach), Vector3(-0.66, 0.352, at + direction * reach), Vector3.UP, FLOOR)


## Türblätter als eigene Knoten, damit die Darstellung sie verschieben kann.
func _door(root: Node3D, entry: Array, side: float, nodes: Array) -> void:
	var count := maxi(1, nodes.size())
	for i in count:
		var a: float = lerpf(entry[0], entry[1], float(i) / count) + 0.01
		var b: float = lerpf(entry[0], entry[1], float(i + 1) / count) - 0.01
		var kit := MeshKit.new()
		var x := side * (_half - 0.03)
		var low := LOW_FLOOR_Y - 0.04
		var high := HEAD_Y - 0.02
		var middle := (a + b) / 2.0
		for frame: Array in [[Vector3(x, (low + high) / 2.0, a + 0.03), Vector3(0.04, high - low, 0.06)], [Vector3(x, (low + high) / 2.0, b - 0.03), Vector3(0.04, high - low, 0.06)],
				[Vector3(x, low + 0.10, middle), Vector3(0.04, 0.20, b - a)], [Vector3(x, high - 0.05, middle), Vector3(0.04, 0.10, b - a)]]:
			kit.box("farbe", frame[0], frame[1], ACCENT.darkened(0.12))
		kit.box("glas", Vector3(x, (low + high) / 2.0 + 0.05, middle), Vector3(0.012, high - low - 0.30, b - a - 0.12), Color.WHITE)
		_attach.call(root, nodes[i] if i < nodes.size() else "%s/Tuer_%s" % [_profile.visual.body_nodes[entry[2].body_id], entry[2].id], _mesh(kit))


func _lamps(root: Node3D, nodes: Array, material: String, z: float, y: float, x: float, size: Vector2) -> void:
	for item: String in nodes:
		var kit := MeshKit.new()
		for side: float in [-1.0, 1.0]:
			kit.box(material, Vector3(side * x, y, z), Vector3(size.x, size.y, 0.10), Color.WHITE)
		var part := _mesh(kit)
		part.visible = false
		_attach.call(root, item, part)


func _pantograph(root: Node3D, z: float, parts: Dictionary) -> void:
	var base := _roof + 0.10
	for state: Array in [["pantograph_raised", 5.5, true], ["pantograph_lowered", base + 0.22, false]]:
		for item: String in parts.get(state[0], []):
			var kit := MeshKit.new()
			var top: float = state[1]
			kit.box("farbe", Vector3(0, base, z + 0.3), Vector3(1.1, 0.08, 1.3), STEEL)
			var knee := Vector3(0, lerpf(base, top, 0.48), z - (0.85 if state[2] else 1.0))
			kit.rod("farbe", Vector3(0, base + 0.05, z + 0.85), knee, 0.04, STEEL, 6)
			for side: float in [-1.0, 1.0]:
				kit.rod("farbe", knee, Vector3(side * 0.28, top - 0.05, z + 0.15), 0.022, STEEL, 6)
			kit.rod("farbe", Vector3(-0.80, top - 0.02, z + 0.15), Vector3(0.80, top - 0.02, z + 0.15), 0.025, DARK, 6)
			var part := _mesh(kit)
			part.visible = state[2]
			_attach.call(root, item, part)


## Ursprung in Schienenhöhe in der Mitte zwischen den Radsätzen, Radsätze drehen um ihre eigene x-Achse.
func _bogie(root: Node3D, bogie: Dictionary, parts: Dictionary) -> void:
	var path: String = _profile.visual.bogie_nodes[bogie.id]
	var node := Node3D.new()
	node.position.z = bogie.offset_m.value
	_attach.call(root, path, node)
	var radius: float = bogie.wheel_diameter_mm.value / 2000.0
	var reach: float = bogie.wheelbase_m.value / 2.0
	var gauge: float = (_profile.gauge_mm.value if _profile.gauge_mm.value else 1435.0) / 1000.0
	var frame := MeshKit.new()
	for side: float in [-1.0, 1.0]:
		frame.box("farbe", Vector3(side * (gauge / 2.0 + 0.17), radius + 0.02, 0), Vector3(0.12, 0.16, reach * 2.0 + 0.5), DARK)
		frame.box("farbe", Vector3(side * (gauge / 2.0 + 0.03), 0.10, 0), Vector3(0.07, 0.10, 0.9), Color("5a4a40"))   # Magnetschienenbremse
	frame.box("farbe", Vector3(0, radius + 0.05, 0), Vector3(gauge, 0.14, 0.4), DARK)
	_attach.call(root, path + "/Rahmen", _mesh(frame))
	var names: Array = parts.get("wheelsets", {}).get(bogie.id, [])
	for i in 2:
		var kit := MeshKit.new()
		for side: float in [-1.0, 1.0]:
			var x := side * (gauge / 2.0 + 0.035)
			kit.rod("farbe", Vector3(x - 0.045, 0, 0), Vector3(x + 0.045, 0, 0), radius, Color("8b8b92"), 18)
			kit.box("farbe", Vector3(side * (gauge / 2.0 + 0.085), 0, 0), Vector3(0.02, radius * 1.5, 0.07), DARK)
		kit.rod("farbe", Vector3(-gauge / 2.0, 0, 0), Vector3(gauge / 2.0, 0, 0), 0.06, DARK, 8, false)
		var wheel := _mesh(kit)
		wheel.position = Vector3(0, radius, -reach if i == 0 else reach)
		_attach.call(root, names[i] if i < names.size() else "%s/Achse%d" % [path, i + 1], wheel)
