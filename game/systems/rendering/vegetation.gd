extends RefCounted
## Sträucher und Bäume dort, wo das Luftbild der Kachel Grün zeigt, nahe am Gleis und nicht in Häusern.
## Die Stellen sind aus dem Bild geschätzt, keine erfassten Bäume.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const Details := preload("res://systems/rendering/track_details.gd")

const SPACING_M := 4.5
const GRID_M := 5.0
const NEAR_M := 3.2
const FAR_M := 45.0
const MAX_TREES := 110
const MAX_BUSHES := 220
const MAX_TUFTS := 5200
const TUFT_FAR_M := 11.0
## Stammhöhe, Kronenmitte, Kronenhalbmesser, Zahl der Karten, Kartengröße: Laubbaum, schmaler Baum, Strauch
const SHAPES := [[2.4, 4.9, Vector3(2.3, 2.3, 2.3), 170, 1.35], [1.9, 4.4, Vector3(1.35, 2.7, 1.35), 130, 1.15], [0.0, 0.55, Vector3(0.95, 0.65, 0.95), 46, 0.75]]

var _details: Details
var _meshes: Array[ArrayMesh] = []
var _quality := 1
var _waiting: Array[Array] = []      # [Knoten der Kachel, Geländenetz]
var _job := {}                       # läuft gerade: task, root, lists


func setup(details: Details, surfaces: Surfaces) -> void:
	_details = details
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var bark := surfaces.bark()
	var leaves := surfaces.foliage("laub", 0.07)
	for shape: Array in SHAPES:
		_meshes.append(_plant_mesh(shape, bark, leaves, random))
	_meshes.append(_tuft_mesh(surfaces.foliage("halme", 0.05), random))


## Baum oder Strauch: Stamm mit Ästen, dazu Karten mit Blattbild, dicht am Rand der Krone und dunkler im Inneren.
static func _plant_mesh(shape: Array, bark: Material, leaves: Material, random: RandomNumberGenerator) -> ArrayMesh:
	var trunk_m: float = shape[0]
	var centre := Vector3(0, shape[1], 0)
	var crown: Vector3 = shape[2]
	var wood := MeshTools.new()
	if trunk_m > 0.0:
		_limb(wood, Vector3.ZERO, Vector3(0.05, trunk_m, 0.03), 0.17, 0.12)
		_limb(wood, Vector3(0.05, trunk_m, 0.03), centre + Vector3(0, crown.y * 0.55, 0), 0.12, 0.03)
		for i in 7:
			var way := TAU * i / 7.0 + random.randf_range(-0.3, 0.3)
			var from := Vector3(0.05, trunk_m * random.randf_range(0.85, 1.25), 0.03)
			_limb(wood, from, centre + Vector3(cos(way) * crown.x * 0.7, random.randf_range(-0.3, 0.4) * crown.y, sin(way) * crown.z * 0.7), 0.06, 0.015)
	var mesh := wood.build(bark)
	var kit := MeshTools.new()
	# Beulen in der Krone, damit der Umriss nicht wie eine Kugel aussieht.
	var bumps: Array[Vector3] = []
	for i in 6:
		bumps.append(Vector3(random.randf_range(-1, 1), random.randf_range(-0.5, 1), random.randf_range(-1, 1)).normalized())
	for i in int(shape[3]):
		var out := Vector3(random.randf_range(-1, 1), random.randf_range(-0.8, 1), random.randf_range(-1, 1)).normalized()
		var swell := 0.80
		for bump in bumps:
			swell = maxf(swell, 0.80 + 0.32 * smoothstep(0.55, 1.0, out.dot(bump)))
		var depth := pow(random.randf(), 0.45)
		var at := centre + out * crown * depth * swell
		var size := random.randf_range(0.75, 1.15) * float(shape[4])
		var turn := Basis.from_euler(Vector3(random.randf_range(-0.9, 0.9), random.randf() * TAU, random.randf() * TAU)) * size / 2.0
		var shade := lerpf(0.42, 1.0, smoothstep(0.35, 1.0, depth)) * lerpf(0.72, 1.05, smoothstep(-0.8, 0.7, out.y))
		kit.quad(at + turn * Vector3(-1, 1, 0), at + turn * Vector3(1, 1, 0), at + turn * Vector3(1, -1, 0), at + turn * Vector3(-1, -1, 0),
			(out + Vector3(0, 0.35, 0)).normalized(), Color(shade, shade, shade, clampf(at.y / 5.0, 0.15, 1.0)))
	return kit.build(leaves, mesh)


static func _limb(kit: MeshTools, from: Vector3, to: Vector3, thick: float, thin: float) -> void:
	var along := (to - from).normalized()
	var across := along.cross(Vector3.UP if absf(along.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := along.cross(across).normalized()
	var high := from.distance_to(to)
	for i in 7:
		var p := across * cos(TAU * i / 7.0) + up * sin(TAU * i / 7.0)
		var q := across * cos(TAU * (i + 1) / 7.0) + up * sin(TAU * (i + 1) / 7.0)
		var corners := [from + p * thick, from + q * thick, to + q * thin, to + p * thin]
		var round := TAU * thick / 7.0
		var uvs := [Vector2(round * i, 0), Vector2(round * (i + 1), 0), Vector2(round * (i + 1), high), Vector2(round * i, high)]
		for face: Array in [[0, 1, 2], [0, 2, 3]]:
			kit.triangle(corners[face[0]], corners[face[1]], corners[face[2]], (p + q).normalized(), Color.WHITE, PackedVector2Array([uvs[face[0]], uvs[face[1]], uvs[face[2]]]))


static func _tuft_mesh(material: Material, random: RandomNumberGenerator) -> ArrayMesh:
	var kit := MeshTools.new()
	for i in 5:
		var side := Vector3.RIGHT.rotated(Vector3.UP, PI * i / 5.0)
		var at := Vector3(random.randf_range(-0.22, 0.22), -0.02, random.randf_range(-0.22, 0.22))
		var high := random.randf_range(0.16, 0.30)
		var up := Vector3(random.randf_range(-0.05, 0.05), high, random.randf_range(-0.05, 0.05))
		var half := side * random.randf_range(0.16, 0.24)
		# Wurzeln stehen fest, nur die Spitzen gehen im Wind.
		var first := kit._vertices.size()
		kit.quad(at - half + up, at + half + up, at + half, at - half, Vector3.UP, Color(1, 1, 1, 1))
		for k in range(first, kit._vertices.size()):
			if kit._uvs[k].y > 0.5:
				kit._colours[k] = Color(0.55, 0.55, 0.55, 0.0)
	return kit.build(material)


func set_quality(level: int) -> void:
	_quality = level


## Merkt die Kachel vor. Die Plätze rechnet ein Nebenthread, step() holt sie ab und setzt sie ein.
func add_chunk(root: Node3D) -> void:
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", false, false):
		if node.mesh and node.mesh.resource_path.get_file().begins_with("terrain"):
			_waiting.append([root, node])
			return


func step() -> void:
	if _job:
		if not WorkerThreadPool.is_task_completed(_job.task):
			return
		WorkerThreadPool.wait_for_task_completion(_job.task)
		if is_instance_valid(_job.root):
			_set_out(_job.root, _job.lists, _job.span)
		_job = {}
		return
	while not _waiting.is_empty():
		var entry: Array = _waiting.pop_front()
		if _quality > 0 and is_instance_valid(entry[0]) and is_instance_valid(entry[1]):
			_plant(entry[0], entry[1])
			return


func busy() -> bool:
	return not (_job.is_empty() and _waiting.is_empty())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _job:
		WorkerThreadPool.wait_for_task_completion(_job.task)


func _plant(root: Node3D, terrain: MeshInstance3D) -> void:
	var material := terrain.mesh.surface_get_material(0) as StandardMaterial3D
	if material == null or material.albedo_texture == null:
		return
	var picture := material.albedo_texture.get_image()
	if picture == null:
		return
	_job = {"root": root, "lists": [], "span": 0.0}
	_job.task = WorkerThreadPool.add_task(_find_places.bind(_job, picture, terrain.mesh.surface_get_arrays(0), root.position, root.name.hash(), _quality))


## Läuft im Nebenthread: liest nur das Bild, das Netz und die fertigen Listen der Gleisdetails.
func _find_places(job: Dictionary, picture: Image, arrays: Array, origin: Vector3, seed_value: int, quality: int) -> void:
	if picture.is_compressed() and picture.decompress() != OK:
		return
	# Lage -> Bildpunkt aus den Texturkoordinaten des Geländenetzes
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var low := 0
	var high := 0
	var south := 0
	var north := 0
	for i in points.size():
		if points[i].x < points[low].x: low = i
		if points[i].x > points[high].x: high = i
		if points[i].z > points[south].z: south = i
		if points[i].z < points[north].z: north = i
	var u_per_m := (uvs[high].x - uvs[low].x) / maxf(points[high].x - points[low].x, 1.0)
	var v_per_m := (uvs[north].y - uvs[south].y) / minf(points[north].z - points[south].z, -1.0)
	var random := RandomNumberGenerator.new()
	random.seed = seed_value
	var ground := _heights(points)
	var lists: Array[Array] = [[], [], [], []]
	var span := points[high].x - points[low].x
	var trees := 0
	var bushes := 0
	var thin := 1.0 if quality >= 2 else 0.55
	for gx in int(span / SPACING_M):
		for gz in int(span / SPACING_M):
			var local := Vector3(points[low].x + (gx + random.randf()) * SPACING_M, 0.0, points[south].z - (gz + random.randf()) * SPACING_M)
			var keep := random.randf()
			var size := random.randf_range(0.75, 1.3)
			var turn := random.randf() * TAU
			var world := origin + local
			var at := Vector2(world.x, -world.z)
			if keep > thin or not _details.track_within(at, FAR_M) or not _details.clear_of_track(at, NEAR_M):
				continue
			var uv := Vector2(uvs[low].x + (local.x - points[low].x) * u_per_m, uvs[south].y + (local.z - points[south].z) * v_per_m)
			if not _green(picture, uv):
				continue
			if _details.in_house(at, 1.5) or not _details.clear_of_platforms(at, 3.0):
				continue
			var wide := _green(picture, uv + Vector2(3.0 * u_per_m, 0)) and _green(picture, uv - Vector2(3.0 * u_per_m, 0))
			var kind := 2
			if wide and keep < 0.30 and trees < MAX_TREES and _details.clear_of_track(at, 5.5):
				kind = 1 if turn > 4.4 else 0
				trees += 1
			elif bushes < MAX_BUSHES and keep > 0.45:
				bushes += 1
			else:
				continue
			local.y = _height(ground, local.x, local.z) - 0.05
			lists[kind].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(size, size * random.randf_range(0.85, 1.2), size)), local))
	if quality >= 2:
		var corner := origin + Vector3(points[low].x, 0, points[south].z)
		for axis: Vector2 in _details.axes_in(Rect2(corner.x, -corner.z, span, span)):
			for k in 5:
				var out := Vector2.from_angle(random.randf() * TAU) * random.randf_range(1.6, TUFT_FAR_M)
				var at := axis + out
				var local := Vector3(at.x, 0, -at.y) - origin
				var turn := random.randf() * TAU
				var size := random.randf_range(0.7, 1.35)
				if lists[3].size() >= MAX_TUFTS or not _green(picture, Vector2(uvs[low].x + (local.x - points[low].x) * u_per_m, uvs[south].y + (local.z - points[south].z) * v_per_m)):
					continue
				if not _details.clear_of_track(at, 1.55) or not _details.clear_of_platforms(at, 1.8) or _details.in_house(at):
					continue
				local.y = _height(ground, local.x, local.z)
				lists[3].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(size, size, size)), local))
	job.span = span
	job.lists = lists


func _set_out(root: Node3D, lists: Array, span: float) -> void:
	for kind in lists.size():
		if lists[kind].is_empty():
			continue
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = _meshes[kind]
		multi.instance_count = lists[kind].size()
		for i in lists[kind].size():
			multi.set_instance_transform(i, lists[kind][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _quality >= 2 and kind < 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = [0.0, 220.0, 380.0, 600.0][_quality] if kind < 3 else 90.0 + 0.7 * span
		root.add_child(node)


## Geländehöhen am 5-m-Raster: Feld -> Höhe. Der erste Punkt gilt, Dächer und Schürzen kommen im Netz später.
static func _heights(points: PackedVector3Array) -> Dictionary:
	var out := {}
	for p in points:
		var key := Vector2i(roundi(p.x / GRID_M), roundi(p.z / GRID_M))
		if absf(p.x - key.x * GRID_M) < 0.01 and absf(p.z - key.y * GRID_M) < 0.01 and not out.has(key):
			out[key] = p.y
	return out


static func _height(ground: Dictionary, x: float, z: float) -> float:
	var key := Vector2i(floori(x / GRID_M), floori(z / GRID_M))
	var fx := x / GRID_M - key.x
	var fz := z / GRID_M - key.y
	var near: float = ground.get(key, 0.0)
	var a := lerpf(near, ground.get(key + Vector2i(1, 0), near), fx)
	var b := lerpf(ground.get(key + Vector2i(0, 1), near), ground.get(key + Vector2i(1, 1), near), fx)
	return lerpf(a, b, fz)


static func _green(picture: Image, uv: Vector2) -> bool:
	var x := int(uv.x * picture.get_width())
	var y := int(uv.y * picture.get_height())
	if x < 0 or y < 0 or x >= picture.get_width() or y >= picture.get_height():
		return false
	var c := picture.get_pixel(x, y)
	return c.g > c.r * 1.04 and c.g > c.b * 1.08 and c.g > 0.16 and c.g < 0.62
