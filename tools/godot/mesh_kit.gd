class_name MeshKit
extends RefCounted
## Sammelt Flächen nach Material und baut daraus ein ArrayMesh. Die Richtung nach außen bestimmt die Vorderseite.

## Ab diesem Knick zwischen zwei Abschnitten eines Profils bleibt die Kante hart.
const CREASE_DEG := 34.0

var _surfaces := {}


func _into(material: String) -> Dictionary:
	return _surfaces.get_or_add(material, {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array(), "u": PackedVector2Array(), "picture": false})


func quad(material: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3, color: Color) -> void:
	polygon(material, [a, b, c, d], outward, color)


## Ebenes, nach außen gewölbtes Vieleck. uv: Bildlage je Punkt.
func polygon(material: String, points: Array[Vector3], outward: Vector3, color: Color, uv := PackedVector2Array()) -> void:
	var normal := Vector3.ZERO
	for i in range(1, points.size() - 1):
		normal += (points[i] - points[0]).cross(points[i + 1] - points[0])
	if normal.length_squared() < 1e-14:
		return
	normal = normal.normalized()
	var flip := normal.dot(outward) > 0.0
	if not flip:
		normal = -normal
	var into := _into(material)
	into.picture = into.picture or not uv.is_empty()
	var first: int = into.v.size()
	for k in points.size():
		into.v.append(points[k])
		into.n.append(normal)
		into.c.append(color)
		into.u.append(Vector2.ZERO if uv.is_empty() else uv[k])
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


## Teilt ein Profil an harten Kanten. Runde Stellen bleiben zusammen und werden weich schattiert.
static func _smooth_parts(profile: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var part := PackedVector2Array([profile[0]])
	for i in range(1, profile.size()):
		part.append(profile[i])
		if i < profile.size() - 1 and absf((profile[i] - profile[i - 1]).angle_to(profile[i + 1] - profile[i])) > deg_to_rad(CREASE_DEG):
			out.append(part)
			part = PackedVector2Array([profile[i]])
	out.append(part)
	return out


## Netz aus Punktreihen mit weichen Normalen: rows[Weg][Profil]. Vorn ist die Seite, in die Profilrichtung x Wegrichtung zeigt. closed schließt den Weg zum Ring,
## picture(Weg, Profil) liefert die Bildlage.
func grid(material: String, rows: Array[PackedVector3Array], color: Color, closed := false, picture := Callable()) -> void:
	var into := _into(material)
	into.picture = into.picture or picture.is_valid()
	var first: int = into.v.size()
	var wide := rows[0].size()
	var count := rows.size()
	var normals := PackedVector3Array()
	normals.resize(count * wide)
	for i in count if closed else count - 1:
		var j := (i + 1) % count
		for k in wide - 1:
			var a := rows[i][k]
			var b := rows[i][k + 1]
			var c := rows[j][k + 1]
			var d := rows[j][k]
			var n := (b - a).cross(c - a) + (c - a).cross(d - a)
			for at: int in [i * wide + k, i * wide + k + 1, j * wide + k + 1, j * wide + k]:
				normals[at] += n
			into.i.append_array([first + i * wide + k, first + j * wide + k + 1, first + i * wide + k + 1, first + i * wide + k, first + j * wide + k, first + j * wide + k + 1])
	for i in count:
		for k in wide:
			into.v.append(rows[i][k])
			into.n.append(normals[i * wide + k].normalized())
			into.c.append(color)
			into.u.append(picture.call(i, k) if picture.is_valid() else Vector2.ZERO)


## Drehkörper um die y-Achse von at. Das Profil [Radius, Höhe] läuft außen hoch und dann zur Mitte, seine rechte Seite ist die Außenseite.
func lathe(material: String, profile: PackedVector2Array, at: Transform3D, color: Color, sides := 18) -> void:
	for part in _smooth_parts(profile):
		var rows: Array[PackedVector3Array] = []
		for i in sides:
			var turn := TAU * i / sides
			var row := PackedVector3Array()
			for p in part:
				row.append(at * Vector3(cos(turn) * p.x, p.y, sin(turn) * p.x))
			rows.append(row)
		grid(material, rows, color, true)


## Zieht ein Profil an Rahmen entlang: x des Profils liegt auf der x-Achse des Rahmens, y auf seiner y-Achse. Die rechte Seite des Profils ist die Außenseite.
func sweep(material: String, profile: PackedVector2Array, path: Array[Transform3D], color: Color) -> void:
	var onward := path[1].origin - path[0].origin
	var back := path[0].basis.x.cross(path[0].basis.y).dot(onward) < 0.0
	for part in _smooth_parts(profile):
		var rows: Array[PackedVector3Array] = []
		for i in path.size():
			var row := PackedVector3Array()
			for p in part:
				row.append(path[path.size() - 1 - i if back else i] * Vector3(p.x, p.y, 0))
			rows.append(row)
		grid(material, rows, color)


## Ebene Platte mit beliebigem Umriss in der x-y-Ebene von at, Vorderseite nach +z. picture(Punkt) liefert die Bildlage.
func plate(material: String, outline: PackedVector2Array, at: Transform3D, color: Color, picture := Callable()) -> void:
	var into := _into(material)
	into.picture = into.picture or picture.is_valid()
	var first: int = into.v.size()
	for p in outline:
		into.v.append(at * Vector3(p.x, p.y, 0))
		into.n.append(at.basis.z.normalized())
		into.c.append(color)
		into.u.append(picture.call(p) if picture.is_valid() else Vector2.ZERO)
	var corners := Geometry2D.triangulate_polygon(outline)
	for t in range(0, corners.size(), 3):
		var a := outline[corners[t]]
		var turned := (outline[corners[t + 1]] - a).cross(outline[corners[t + 2]] - a) > 0.0
		into.i.append_array([first + corners[t], first + corners[t + 2], first + corners[t + 1]] if turned else [first + corners[t], first + corners[t + 1], first + corners[t + 2]])


## Runde Ecken für einen Umriss. Gleicher Radius überall, kurze Seiten begrenzen ihn.
static func rounded(corners: PackedVector2Array, radius: float, steps := 4) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in corners.size():
		var here := corners[i]
		var before := corners[i - 1] - here
		var after := corners[(i + 1) % corners.size()] - here
		var cut := minf(radius, minf(before.length(), after.length()) * 0.48)
		var from := here + before.normalized() * cut
		var to := here + after.normalized() * cut
		for k in steps + 1:
			var t := float(k) / steps
			out.append(from.lerp(here, t).lerp(here.lerp(to, t), t))
	return out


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
		if from.picture:
			arrays[Mesh.ARRAY_TEX_UV] = from.u
		arrays[Mesh.ARRAY_INDEX] = from.i
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, materials.call(material))
	return mesh
