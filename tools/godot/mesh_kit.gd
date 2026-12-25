class_name MeshKit
extends RefCounted
## Sammelt Flächen nach Material und baut daraus ein ArrayMesh. Die Richtung nach außen bestimmt die Vorderseite.

var _surfaces := {}


func quad(material: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3, color: Color) -> void:
	polygon(material, [a, b, c, d], outward, color)


## Ebenes, nach außen gewölbtes Vieleck.
func polygon(material: String, points: Array[Vector3], outward: Vector3, color: Color) -> void:
	var normal := Vector3.ZERO
	for i in range(1, points.size() - 1):
		normal += (points[i] - points[0]).cross(points[i + 1] - points[0])
	if normal.length_squared() < 1e-14:
		return
	normal = normal.normalized()
	var flip := normal.dot(outward) > 0.0
	if not flip:
		normal = -normal
	var into: Dictionary = _surfaces.get_or_add(material, {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()})
	var first: int = into.v.size()
	for p in points:
		into.v.append(p)
		into.n.append(normal)
		into.c.append(color)
	for i in range(1, points.size() - 1):
		into.i.append_array([first, first + i + 1, first + i] if flip else [first, first + i, first + i + 1])


func box(material: String, center: Vector3, size: Vector3, color: Color, turn := Basis.IDENTITY) -> void:
	var h := size / 2.0
	for axis in 3:
		for direction: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = direction
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = h[(axis + 2) % 3]
			var m := n * h[axis]
			quad(material, center + turn * (m - u - v), center + turn * (m + u - v), center + turn * (m + u + v), center + turn * (m - u + v), turn * n, color)


## Stab mit rundem Querschnitt zwischen zwei Punkten.
func rod(material: String, from: Vector3, to: Vector3, radius: float, color: Color, sides := 8, caps := true) -> void:
	var along := (to - from).normalized()
	var u := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized() * radius
	var v := along.cross(u).normalized() * radius
	var ring: Array[Vector3] = []
	for i in sides:
		ring.append(u * cos(TAU * i / sides) + v * sin(TAU * i / sides))
	for i in sides:
		var p := ring[i]
		var q := ring[(i + 1) % sides]
		quad(material, from + p, to + p, to + q, from + q, p + q, color)
	if caps:
		var start: Array[Vector3] = []
		var end: Array[Vector3] = []
		for p in ring:
			start.append(from + p)
			end.append(to + p)
		polygon(material, start, -along, color)
		polygon(material, end, along, color)


func is_empty() -> bool:
	return _surfaces.is_empty()


## materials: Name -> Material.
func build(materials: Callable) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for material: String in _surfaces:
		var from: Dictionary = _surfaces[material]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = from.v
		arrays[Mesh.ARRAY_NORMAL] = from.n
		arrays[Mesh.ARRAY_COLOR] = from.c
		arrays[Mesh.ARRAY_INDEX] = from.i
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, materials.call(material))
	return mesh
