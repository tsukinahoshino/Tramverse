extends RefCounted
## Straßenfahrzeuge und Fußgänger aus dem Snapshot und die Wartenden an den Bahnsteigen. Die Figuren sind schlicht und
## stellen keine echten Fahrzeuge oder Personen dar.

const Mirror := preload("res://systems/rendering/mirror.gd")
const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Models := preload("res://systems/rendering/road_models.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const PLATFORM_EDGE_M := 1.25
const MAX_PER_PLATFORM := 16
const PAINT := [Color(0.72, 0.73, 0.75), Color(0.16, 0.17, 0.20), Color(0.70, 0.12, 0.12), Color(0.12, 0.27, 0.55), Color(0.90, 0.90, 0.88),
	Color(0.20, 0.40, 0.28), Color(0.55, 0.56, 0.58), Color(0.82, 0.58, 0.14)]
const CLOTH := [Color(0.20, 0.22, 0.30), Color(0.55, 0.18, 0.20), Color(0.18, 0.36, 0.52), Color(0.34, 0.34, 0.34), Color(0.78, 0.70, 0.55),
	Color(0.24, 0.42, 0.28), Color(0.62, 0.40, 0.60), Color(0.90, 0.60, 0.20)]

var _map: TvMapApi
## Netz je Teilnehmer: drei Bauformen Pkw, dann Bus, Fußgänger, Transporter, Lkw, Rettungswagen, Löschfahrzeug, Polizei.
const FIRST_MESH := [0, 3, 4, 5, 6, 7, 8, 9]
const WALKER := 4

var _moving: Array[MultiMeshInstance3D] = []
var _flashes: Array[OmniLight3D] = []             # Blaulicht der nächsten zwei Einsatzfahrzeuge
var _standing: MultiMeshInstance3D
var _spots := {}                                  # Bahnsteig -> Array[Transform3D]
var _waiting: Dictionary = {}


func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D, surfaces: Surfaces) -> void:
	_map = map
	var material := surfaces.shader("furniture")
	var paint := surfaces.shader("traffic")
	for mesh: ArrayMesh in [Models.car(paint, 0), Models.car(paint, 1), Models.car(paint, 2), Models.bus(paint), _person(material), Models.van(paint, false),
			Models.truck(paint, false), Models.van(paint, true), Models.truck(paint, true), Models.car(paint, 1, Models.SILVER, true)]:
		_moving.append(_multi(mesh, world))
	for i in 2:
		var flash := OmniLight3D.new()
		flash.light_color = Color(0.25, 0.42, 1.0)
		flash.omni_range = 16.0
		flash.visible = false
		flash.layers = Mirror.LAMPS
		world.add_child(flash)
		_flashes.append(flash)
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
			var metre := clampf(row.stop_at_m + way * (2.4 + i * 0.85 + random.randf() * 0.6), row.from_m, row.to_m)
			var spot := track.sample(PackedFloat64Array([segment, metre]))
			var a := deg_to_rad(spot[3])
			var out := Vector2(-cos(a), sin(a)) * side
			var at := Vector2(spot[0], spot[1]) + out * (PLATFORM_EDGE_M + 0.45 + random.randf() * 1.0)
			# Gesicht ungefähr zum Gleis
			var facing := atan2(-out.x, -out.y) + random.randf_range(-0.6, 0.6)
			list.append(Transform3D(Basis(Vector3.UP, -facing), _map.to_world(at.x, at.y, spot[2] + height)))
		_spots[StringName(row.id)] = list


## camera: Standpunkt der Kamera. night: 0 Tag bis 1 Nacht.
func update(snapshot: TvSnapshot, camera := Vector3.ZERO, night := 0.0) -> void:
	var lists: Array[Array] = []
	for i in _moving.size():
		lists.append([])
	var blue: Array[Vector3] = []
	for i in range(0, snapshot.agents.size(), TvSnapshot.AGENT_STRIDE):
		var kind := int(snapshot.agents[i])
		var look := int(snapshot.agents[i + 5])
		var lights := int(snapshot.agents[i + 6])
		var at := _map.to_world(snapshot.agents[i + 1], snapshot.agents[i + 2], snapshot.agents[i + 3])
		var turn := Basis(Vector3.UP, -deg_to_rad(snapshot.agents[i + 4])) * Basis(Vector3.BACK, deg_to_rad(snapshot.agents[i + 7]))
		var mesh: int = FIRST_MESH[kind] + (look % 3 if kind == 0 else 0)
		lists[mesh].append([Transform3D(turn, at), look, 1.0 + lights])
		if lights & TvSnapshot.LIGHT_BLUE:
			blue.append(at)
	for mesh in _moving.size():
		var multi := _moving[mesh].multimesh
		if multi.instance_count < lists[mesh].size():
			multi.instance_count = lists[mesh].size() + 16
		multi.visible_instance_count = lists[mesh].size()
		var colours := CLOTH if mesh == WALKER else PAINT
		for i in lists[mesh].size():
			multi.set_instance_transform(i, lists[mesh][i][0])
			multi.set_instance_custom_data(i, Color(colours[lists[mesh][i][1] % colours.size()], lists[mesh][i][2]))
	blue.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(camera) < b.distance_squared_to(camera))
	var beat := fmod(Time.get_ticks_msec() / 500.0, 1.0)
	for i in _flashes.size():
		_flashes[i].visible = i < blue.size() and blue[i].distance_to(camera) < 150.0
		if _flashes[i].visible:
			_flashes[i].global_position = blue[i] + Vector3(0, 3.4, 0)
			_flashes[i].light_energy = (0.6 + 3.4 * night) * (1.0 if beat < 0.28 or beat > 0.5 and beat < 0.78 else 0.05)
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
	var number := func(from: int, to: int) -> int:
		var out := 0
		for i in range(from, to):
			out += _moving[i].multimesh.visible_instance_count
		return out
	return {"cars": number.call(0, 3), "buses": number.call(3, 4), "walkers": number.call(4, 5), "vans": number.call(5, 7), "urgent": number.call(7, 10),
		"waiting": _standing.multimesh.visible_instance_count}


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
