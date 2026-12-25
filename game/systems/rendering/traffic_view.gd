extends RefCounted
## Autos, Busse, Fußgänger aus dem Snapshot und die Wartenden an den Bahnsteigen. Die Figuren sind schlicht und
## stellen keine echten Fahrzeuge oder Personen dar.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const PLATFORM_EDGE_M := 1.25
const MAX_PER_PLATFORM := 16
const PAINT := [Color(0.72, 0.73, 0.75), Color(0.16, 0.17, 0.20), Color(0.70, 0.12, 0.12), Color(0.12, 0.27, 0.55), Color(0.90, 0.90, 0.88),
	Color(0.20, 0.40, 0.28), Color(0.55, 0.56, 0.58), Color(0.82, 0.58, 0.14)]
const CLOTH := [Color(0.20, 0.22, 0.30), Color(0.55, 0.18, 0.20), Color(0.18, 0.36, 0.52), Color(0.34, 0.34, 0.34), Color(0.78, 0.70, 0.55),
	Color(0.24, 0.42, 0.28), Color(0.62, 0.40, 0.60), Color(0.90, 0.60, 0.20)]

var _map: TvMapApi
var _moving: Array[MultiMeshInstance3D] = []      # Auto, Bus, Fußgänger
var _standing: MultiMeshInstance3D
var _spots := {}                                  # Bahnsteig -> Array[Transform3D]
var _waiting: Dictionary = {}


func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D, surfaces: Surfaces) -> void:
	_map = map
	var material := surfaces.shader("furniture")
	for mesh: ArrayMesh in [_car(material), _bus(material), _person(material)]:
		_moving.append(_multi(mesh, world))
	_standing = _multi(_person(material), world)
	_places(city, track)


func _multi(mesh: ArrayMesh, world: Node3D) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = true
	multi.mesh = mesh
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	# Die Lage ändert sich laufend; ohne feste Box würde Godot Instanzen falsch ausblenden.
	node.custom_aabb = AABB(Vector3(-4000, -20, -4000), Vector3(8000, 100, 8000))
	world.add_child(node)
	return node


## Plätze für Wartende: am Halteplatz rückwärts, hinter der Bahnsteigkante.
func _places(city: TvCityPackage, track: TvTrackApi) -> void:
	for row in city.rows("SELECT p.id, p.side, p.travel, p.stop_at_m, p.height_mm, s.segment_id, s.from_m, s.to_m FROM platform p JOIN platform_span s ON s.platform_id = p.id AND s.segment_id = p.stop_segment"):
		if _spots.has(StringName(row.id)):
			continue
		var segment := track.segment_index(row.segment_id)
		var side := 1.0 if row.side == "left" else -1.0
		if row.travel == "backward":
			side = -side
		var way := -1.0 if row.travel != "backward" else 1.0
		var height: float = 0.2 if row.height_mm == null else row.height_mm / 1000.0
		var random := RandomNumberGenerator.new()
		random.seed = String(row.id).hash()
		var list: Array[Transform3D] = []
		for i in MAX_PER_PLATFORM:
			var metre := clampf(row.stop_at_m + way * (1.5 + i * 0.85 + random.randf() * 0.6), row.from_m, row.to_m)
			var spot := track.sample(PackedFloat64Array([segment, metre]))
			var a := deg_to_rad(spot[3])
			var out := Vector2(-cos(a), sin(a)) * side
			var at := Vector2(spot[0], spot[1]) + out * (PLATFORM_EDGE_M + 0.45 + random.randf() * 1.0)
			# Gesicht ungefähr zum Gleis
			var facing := atan2(-out.x, -out.y) + random.randf_range(-0.6, 0.6)
			list.append(Transform3D(Basis(Vector3.UP, -facing), _map.to_world(at.x, at.y, spot[2] + height)))
		_spots[StringName(row.id)] = list


func update(snapshot: TvSnapshot) -> void:
	var lists: Array[Array] = [[], [], []]
	for i in range(0, snapshot.agents.size(), TvSnapshot.AGENT_STRIDE):
		var kind := int(snapshot.agents[i])
		var at := _map.to_world(snapshot.agents[i + 1], snapshot.agents[i + 2], snapshot.agents[i + 3])
		lists[kind].append([Transform3D(Basis(Vector3.UP, -deg_to_rad(snapshot.agents[i + 4])), at), int(snapshot.agents[i + 5])])
	for kind in 3:
		var multi := _moving[kind].multimesh
		if multi.instance_count < lists[kind].size():
			multi.instance_count = lists[kind].size() + 16
		multi.visible_instance_count = lists[kind].size()
		var colours := CLOTH if kind == 2 else PAINT
		for i in lists[kind].size():
			multi.set_instance_transform(i, lists[kind][i][0])
			multi.set_instance_custom_data(i, Color(colours[lists[kind][i][1] % colours.size()], 1.0))
	if snapshot.waiting != _waiting:
		_waiting = snapshot.waiting.duplicate()
		_stand()


func _stand() -> void:
	var list := []
	var n := 0
	for id: StringName in _waiting:
		var spots: Array = _spots.get(id, [])
		for i in mini(_waiting[id], spots.size()):
			list.append([spots[i], (String(id).hash() + i * 5) % CLOTH.size()])
	var multi := _standing.multimesh
	if multi.instance_count < list.size():
		multi.instance_count = list.size() + 32
	multi.visible_instance_count = list.size()
	for entry: Array in list:
		multi.set_instance_transform(n, entry[0])
		multi.set_instance_custom_data(n, Color(CLOTH[posmod(entry[1], CLOTH.size())], 1.0))
		n += 1


func counts() -> Dictionary:
	return {"cars": _moving[0].multimesh.visible_instance_count, "buses": _moving[1].multimesh.visible_instance_count,
		"walkers": _moving[2].multimesh.visible_instance_count, "waiting": _standing.multimesh.visible_instance_count}


## -z ist vorn, Ursprung am Boden in der Mitte. Alpha 1: Lackfarbe der Instanz, 0.5: nachts leuchtend.
static func _car(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var body := Color(1, 1, 1, 1)
	var glass := Color(0.09, 0.11, 0.13, 0.0)
	var dark := Color(0.08, 0.08, 0.09, 0.0)
	kit.box(Vector3(0, 0.62, 0), Vector3(1.78, 0.52, 4.3), body)
	kit.box(Vector3(0, 1.12, 0.25), Vector3(1.66, 0.48, 2.25), glass)
	kit.box(Vector3(0, 1.40, 0.30), Vector3(1.62, 0.09, 1.75), body)
	_wheels(kit, 0.80, [-1.40, 1.40], 0.33, dark)
	_lights(kit, 2.16, 0.68, 0.62, 0.13)
	return kit.build(material)


static func _bus(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var body := Color(1, 1, 1, 1)
	var glass := Color(0.09, 0.11, 0.13, 0.0)
	var dark := Color(0.08, 0.08, 0.09, 0.0)
	kit.box(Vector3(0, 0.95, 0), Vector3(2.5, 1.10, 11.0), body)
	kit.box(Vector3(0, 1.98, 0), Vector3(2.46, 0.95, 10.8), glass)
	kit.box(Vector3(0, 2.62, 0), Vector3(2.5, 0.34, 11.0), body)
	for z: float in [-5.45, -2.6, 0.2, 3.0, 5.45]:
		kit.box(Vector3(0, 1.98, z), Vector3(2.52, 0.96, 0.10), body)
	_wheels(kit, 1.12, [-3.6, 3.4], 0.50, dark)
	_lights(kit, 5.52, 0.95, 0.90, 0.18)
	return kit.build(material)


static func _wheels(kit: MeshTools, x: float, rows: Array, radius: float, colour: Color) -> void:
	for z: float in rows:
		for side: float in [-1.0, 1.0]:
			kit.rod(Vector3(side * (x - 0.12), radius, z), Vector3(side * (x + 0.12), radius, z), radius, colour, 10)


static func _lights(kit: MeshTools, end: float, x: float, y: float, size: float) -> void:
	for side: float in [-1.0, 1.0]:
		kit.box(Vector3(side * x, y, -end), Vector3(size * 1.6, size, 0.04), Color(1.0, 0.95, 0.82, 0.5))
		kit.box(Vector3(side * x, y, end), Vector3(size * 1.6, size, 0.04), Color(0.75, 0.05, 0.04, 0.5))


static func _person(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var coat := Color(1, 1, 1, 1)
	var legs := Color(0.20, 0.21, 0.26, 0.0)
	var skin := Color(0.72, 0.55, 0.44, 0.0)
	var hair := Color(0.20, 0.15, 0.11, 0.0)
	for side: float in [-0.09, 0.09]:
		kit.rod(Vector3(side, 0, 0), Vector3(side, 0.85, 0), 0.065, legs, 6)
	kit.box(Vector3(0, 1.14, 0), Vector3(0.40, 0.60, 0.23), coat)
	for side: float in [-0.25, 0.25]:
		kit.rod(Vector3(side, 1.40, 0), Vector3(side * 1.08, 0.80, -0.02), 0.045, coat, 5)
	kit.rod(Vector3(0, 1.45, 0), Vector3(0, 1.52, 0), 0.05, skin)
	var random := RandomNumberGenerator.new()
	random.seed = 3
	kit.blob(Vector3(0, 1.64, 0), Vector3(0.12, 0.13, 0.12), skin, random, 0.04)
	kit.blob(Vector3(0, 1.70, 0.02), Vector3(0.13, 0.09, 0.13), hair, random, 0.08)
	return kit.build(material)
