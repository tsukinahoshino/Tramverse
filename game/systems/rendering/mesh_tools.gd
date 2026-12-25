extends RefCounted
## Baut kleine Netze aus Quadern, Stäben und Flächen mit Farbe in den Eckpunkten. Godot zeichnet Vorderseiten im
## Uhrzeigersinn, deshalb dreht quad() die Reihenfolge passend zur Normale.

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()


func is_empty() -> bool:
	return _indices.is_empty()


func triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, colour: Color, uv := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])) -> void:
	var first := _vertices.size()
	_vertices.append_array([a, b, c])
	_normals.append_array([normal, normal, normal])
	_colours.append_array([colour, colour, colour])
	_uvs.append_array(uv)
	if (b - a).cross(c - a).dot(normal) > 0.0:
		_indices.append_array([first, first + 2, first + 1])
	else:
		_indices.append_array([first, first + 1, first + 2])


## Viereck a-b-c-d im Umlauf. uv von a bis d: (0,0), (1,0), (1,1), (0,1).
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, colour: Color) -> void:
	triangle(a, b, c, normal, colour, PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]))
	triangle(a, c, d, normal, colour, PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]))


func box(centre: Vector3, size: Vector3, colour: Color, turn := Basis.IDENTITY) -> void:
	var half := size / 2.0
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var normal := Vector3.ZERO
			normal[axis] = side
			var u := Vector3.ZERO
			var v := Vector3.ZERO
			u[(axis + 1) % 3] = half[(axis + 1) % 3]
			v[(axis + 2) % 3] = half[(axis + 2) % 3]
			var mid := normal * half[axis]
			quad(centre + turn * (mid - u - v), centre + turn * (mid + u - v), centre + turn * (mid + u + v), centre + turn * (mid - u + v),
				(turn * normal).normalized(), colour)


func rod(from: Vector3, to: Vector3, radius: float, colour: Color, sides := 6) -> void:
	var along := (to - from).normalized()
	var across := along.cross(Vector3.UP if absf(along.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := along.cross(across).normalized()
	for i in sides:
		var a := TAU * i / sides
		var b := TAU * (i + 1) / sides
		var p := across * cos(a) + up * sin(a)
		var q := across * cos(b) + up * sin(b)
		quad(from + p * radius, from + q * radius, to + q * radius, to + p * radius, (p + q).normalized(), colour)
		triangle(to, to + p * radius, to + q * radius, along, colour)
		triangle(from, from + q * radius, from + p * radius, -along, colour)


## Unregelmäßige Kugel für Laub: ein Ikosaeder, jede Ecke etwas verschoben.
func blob(centre: Vector3, radius: Vector3, colour: Color, random: RandomNumberGenerator, rough := 0.25) -> void:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var points: Array[Vector3] = []
	for p: Vector3 in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
			Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		points.append(centre + p.normalized() * radius * random.randf_range(1.0 - rough, 1.0 + rough))
	for face: Array in [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
			[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]:
		var a := points[face[0]]
		var b := points[face[1]]
		var c := points[face[2]]
		var shade := random.randf_range(0.82, 1.15)
		triangle(a, b, c, ((a + b + c) / 3.0 - centre).normalized(), Color(colour.r * shade, colour.g * shade, colour.b * shade, colour.a))


func build(material: Material, mesh: ArrayMesh = null) -> ArrayMesh:
	var made := mesh if mesh else ArrayMesh.new()
	if is_empty():
		return made
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	made.surface_set_material(made.get_surface_count() - 1, material)
	return made
