extends RefCounted
## Sträucher und Bäume dort, wo das Luftbild der Kachel Grün zeigt, nahe am Gleis und nicht in Häusern.
## Die Stellen sind aus dem Bild geschätzt, keine erfassten Bäume.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const Details := preload("res://systems/rendering/track_details.gd")

const SPACING_M := 4.5
const NEAR_M := 3.2
const FAR_M := 45.0
const MAX_TREES := 110
const MAX_BUSHES := 220

var _details: Details
var _meshes: Array[ArrayMesh] = []
var _quality := 1
var _waiting: Array[Array] = []      # [Knoten der Kachel, Geländenetz]


func setup(details: Details, surfaces: Surfaces) -> void:
	_details = details
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var material := surfaces.shader("furniture")
	var leaf := Color(0.25, 0.38, 0.16, 0.0)
	var trunk := Color(0.30, 0.22, 0.15, 0.0)
	for kind in 3:           # Laubbaum, schmaler Baum, Strauch
		var kit := MeshTools.new()
		if kind == 0:
			kit.rod(Vector3.ZERO, Vector3(0, 2.6, 0), 0.14, trunk)
			kit.blob(Vector3(0, 3.9, 0), Vector3(1.7, 1.45, 1.7), leaf, random)
			kit.blob(Vector3(0.9, 3.2, 0.3), Vector3(1.0, 0.9, 1.0), leaf.darkened(0.15), random)
			kit.blob(Vector3(-0.7, 3.4, -0.6), Vector3(1.1, 0.95, 1.1), leaf.lightened(0.08), random)
		elif kind == 1:
			kit.rod(Vector3.ZERO, Vector3(0, 1.8, 0), 0.10, trunk)
			kit.blob(Vector3(0, 3.0, 0), Vector3(0.9, 1.7, 0.9), leaf.darkened(0.08), random)
		else:
			kit.blob(Vector3(0, 0.35, 0), Vector3(0.75, 0.55, 0.75), leaf.darkened(0.1), random, 0.35)
			kit.blob(Vector3(0.45, 0.25, 0.2), Vector3(0.45, 0.4, 0.45), leaf.lightened(0.05), random, 0.35)
		_meshes.append(kit.build(material))


func set_quality(level: int) -> void:
	_quality = level


## Merkt die Kachel vor; gepflanzt wird in step(), eine Kachel je Bild.
func add_chunk(root: Node3D) -> void:
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", false, false):
		if node.mesh and node.mesh.resource_path.get_file().begins_with("terrain"):
			_waiting.append([root, node])
			return


func step() -> void:
	while not _waiting.is_empty():
		var entry: Array = _waiting.pop_front()
		if _quality > 0 and is_instance_valid(entry[0]) and is_instance_valid(entry[1]):
			_plant(entry[0], entry[1])
			return


func _plant(root: Node3D, terrain: MeshInstance3D) -> void:
	var material := terrain.mesh.surface_get_material(0) as StandardMaterial3D
	if material == null or material.albedo_texture == null:
		return
	var picture := material.albedo_texture.get_image()
	if picture == null or (picture.is_compressed() and picture.decompress() != OK):
		return
	# Lage -> Bildpunkt aus den Texturkoordinaten des Geländenetzes
	var arrays := terrain.mesh.surface_get_arrays(0)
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
	random.seed = root.name.hash()
	var lists: Array[Array] = [[], [], []]
	var span := points[high].x - points[low].x
	var trees := 0
	var bushes := 0
	var thin := 1.0 if _quality >= 2 else 0.55
	for gx in int(span / SPACING_M):
		for gz in int(span / SPACING_M):
			var local := Vector3(points[low].x + (gx + random.randf()) * SPACING_M, 0.0, points[south].z - (gz + random.randf()) * SPACING_M)
			var keep := random.randf()
			var size := random.randf_range(0.75, 1.3)
			var turn := random.randf() * TAU
			var world := root.position + local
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
			lists[kind].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(size, size * random.randf_range(0.85, 1.2), size)), local))
	for kind in 3:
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
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _quality >= 2 and kind < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = [0.0, 220.0, 380.0, 600.0][_quality]
		root.add_child(node)


static func _green(picture: Image, uv: Vector2) -> bool:
	var x := int(uv.x * picture.get_width())
	var y := int(uv.y * picture.get_height())
	if x < 0 or y < 0 or x >= picture.get_width() or y >= picture.get_height():
		return false
	var c := picture.get_pixel(x, y)
	return c.g > c.r * 1.04 and c.g > c.b * 1.08 and c.g > 0.16 and c.g < 0.62
