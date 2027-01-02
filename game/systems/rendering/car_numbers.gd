extends RefCounted
## Wagennummern: Jede Bahn trägt eine echte Nummer ihrer Bauart, keine zwei Bahnen dieselbe. Im Modell steht eine feste Nummer an ihrem
## Platz; dieses Skript ersetzt sie durch die zugeteilte, in gleicher Höhe, Farbe und Wölbung. Getaufte Wagen zeigen dazu ihren Namen.

const FONT_PX := 48
## Weiter weg sind die Ziffern kleiner als ein Bildpunkt.
const SEEN_M := 70.0

var _city: TvCityPackage
var _known: Dictionary[String, PackedInt32Array] = {}
var _meshes := {}


func setup(city: TvCityPackage) -> void:
	_city = city
	_known.clear()
	_meshes.clear()


## Alle Nummern der Bauart. Ein gekuppelter Zug nimmt die seiner einzelnen Wagen.
func of_type(profile: Dictionary) -> PackedInt32Array:
	var id := String(profile.id)
	if not _known.has(id):
		var unit := String(profile.get("coupling", {}).get("unit", id))
		var from := profile if unit == id or not _city.vehicle_ids().has(unit) else _city.vehicle(StringName(unit))
		_known[id] = PackedInt32Array(from.get("operation", {}).get("fleet_numbers", {}).get("value", []).map(func(n: Variant) -> int: return int(n)))
	return _known[id]


## Nummern für die Wagen einer Bahn, 0 ohne. wish: gewünschte Nummer des vorderen Wagens, 0 ohne. taken: schon vergebene Nummern.
## Dieselbe Bahn (key) bekommt möglichst immer dieselbe.
func choose(profile: Dictionary, key: String, wish: int, taken: Array) -> PackedInt32Array:
	var all := of_type(profile)
	var out := PackedInt32Array()
	for car in (profile.visual.get("part_nodes", {}).get("fleet_numbers", []) as Array).size():
		if car == 0 and all.has(wish):
			out.append(wish)
			continue
		var pick := 0
		for i in all.size():
			var number := all[(key.hash() + i) % all.size()]
			if not taken.has(number) and not out.has(number) and number != wish:
				pick = number
				break
		out.append(pick)
	return out


## Schreibt die Nummern an den Wagen und zeigt den Namen des getauften.
func dress(scene: Node3D, profile: Dictionary, numbers: PackedInt32Array) -> void:
	var rows: Array = profile.visual.get("part_nodes", {}).get("fleet_numbers", [])
	for car in rows.size():
		for path: String in rows[car]:
			var plate := scene.get_node_or_null(path) as MeshInstance3D
			if plate == null:
				continue
			plate.visible = car < numbers.size() and numbers[car] > 0
			if not plate.visible:
				continue
			if not plate.has_meta(&"pattern"):
				plate.set_meta(&"pattern", plate.mesh)
				plate.visibility_range_end = SEEN_M
			var key := [profile.id, path, numbers[car]]
			if not _meshes.has(key):
				_meshes[key] = _written(plate.get_meta(&"pattern"), path.get_slice("_", path.get_slice_count("_") - 1), str(numbers[car]))
			plate.mesh = _meshes[key]
	for entry: Dictionary in profile.get("operation", {}).get("fleet_names", []):
		var sign := scene.get_node_or_null(entry.node) as Node3D
		if sign:
			sign.visible = numbers.has(int(entry.number))


## Name eines getauften Wagens, leer ohne.
static func name_of(profile: Dictionary, number: int) -> String:
	for entry: Dictionary in profile.get("operation", {}).get("fleet_names", []):
		if int(entry.number) == number:
			return entry.name
	return ""


## Dasselbe Schild mit anderer Nummer. Jede Seite des Wagens (Blickrichtung der Ziffern) bekommt ihre eigene, angelegt an die Wölbung dort.
static func _written(pattern: Mesh, old: String, number: String) -> ArrayMesh:
	var out := ArrayMesh.new()
	for surface in pattern.get_surface_count():
		var arrays := pattern.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var sides := {}
		var paint := {}        # vorn und an der Seite kann die Nummer verschiedene Farben haben
		for i in points.size():
			var n := normals[i]
			var face := Vector3(signf(n.x), 0, 0) if absf(n.x) > absf(n.z) else Vector3(0, 0, signf(n.z))
			(sides.get_or_add(face, []) as Array).append(points[i])
			paint.get_or_add(face, colors[i] if not colors.is_empty() else Color.BLACK)
		var v := PackedVector3Array()
		var m := PackedVector3Array()
		var c := PackedColorArray()
		var index := PackedInt32Array()
		for face: Vector3 in sides:
			_write(sides[face], face, old, number, paint[face], v, m, c, index)
		var made := []
		made.resize(Mesh.ARRAY_MAX)
		made[Mesh.ARRAY_VERTEX] = v
		made[Mesh.ARRAY_NORMAL] = m
		made[Mesh.ARRAY_COLOR] = c
		made[Mesh.ARRAY_INDEX] = index
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made)
		out.surface_set_material(surface, pattern.surface_get_material(surface))
	return out


static func _write(points: Array, face: Vector3, old: String, number: String, color: Color, v: PackedVector3Array, m: PackedVector3Array, c: PackedColorArray, index: PackedInt32Array) -> void:
	var right := Vector3.UP.cross(face)
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for p: Vector3 in points:
		var at := Vector2(p.dot(right), p.y)
		low = low.min(at)
		high = high.max(at)
	var middle := (low + high) / 2.0
	var bend := _surface(points, face, right, middle)
	var before := _glyphs(old)
	var now := _glyphs(number)
	var size: Vector2 = before[1].size
	var scale := Vector2((high.x - low.x) / size.x, (high.y - low.y) / size.y)
	var centre: Vector2 = now[1].get_center()
	var first := v.size()
	for p: Vector3 in now[0]:
		var x := (p.x - centre.x) * scale.x
		var y := (p.y - centre.y) * scale.y
		var depth := bend.x + bend.y * x + bend.z * x * x + bend.w * y
		v.append(right * (middle.x + x) + Vector3.UP * (middle.y + y) + face * depth)
		m.append((face - right * (bend.y + 2.0 * bend.z * x) - Vector3.UP * bend.w).normalized())
		c.append(color)
	for i: int in now[2]:
		index.append(first + i)


## Ziffern als Dreiecke: [Punkte, Umriss, Reihenfolge].
static func _glyphs(text: String) -> Array:
	var mesh := TextMesh.new()
	mesh.text = text
	mesh.font = ThemeDB.fallback_font
	mesh.font_size = FONT_PX
	mesh.depth = 0.0
	mesh.curve_step = 4.0
	var arrays := mesh.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var box := Rect2(points[0].x, points[0].y, 0, 0)
	for p in points:
		box = box.expand(Vector2(p.x, p.y))
	return [points, box, arrays[Mesh.ARRAY_INDEX]]


## Ausgleichsfläche unter den alten Ziffern: Tiefe = x + y·s + z·s² + w·h, s seitlich und h hoch ab der Mitte.
static func _surface(points: Array, face: Vector3, right: Vector3, middle: Vector2) -> Vector4:
	var sums := Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
	var target := Vector4.ZERO
	for p: Vector3 in points:
		var s := p.dot(right) - middle.x
		var row := Vector4(1.0, s, s * s, p.y - middle.y)
		for k in 4:
			sums[k] += row * row[k]
		target += row * p.dot(face)
	# Ein Hauch Dämpfung hält die Lösung auch bei schmalen Ziffern stabil
	for k in 4:
		sums[k][k] += 1e-6 * points.size()
	return sums.inverse() * target
