extends TvRenderApi
## Darstellung: Fahrzeuge, Kameras, Himmel und Wetter, Haltestellennamen, Weichenpfeile und Geräusche. Alles folgt den Snapshots.

const Sounds := preload("res://systems/rendering/sounds.gd")
const Cameras := preload("res://systems/rendering/cameras.gd")

const RAIL_LOOK := {
	&"dry": {"sky": Color("7fa9d6"), "horizon": Color("cfdbe6"), "sun": 0.80, "ambient": 0.80, "fog": 0.0006},
	&"rain": {"sky": Color("7d8790"), "horizon": Color("aab2b8"), "sun": 0.15, "ambient": 0.86, "fog": 0.0020},
	&"snow": {"sky": Color("a9b2bc"), "horizon": Color("dfe4e8"), "sun": 0.25, "ambient": 1.0, "fog": 0.0030}}
const ARROW_COLOR := Color("e58fae")
const LABEL_FAR_M := 180.0


class Tram:
	var profile: Dictionary
	var scene: Node3D
	var bodies: Array[Node3D] = []
	var bogies: Array[Node3D] = []
	var wheelsets: Array[Array] = []
	var wheel_radius: Array[float] = []
	## [Knoten, Ruhelage, Richtung, Weg, nach außen]
	var leaves: Array[Array] = []
	var parts := {}
	var frames := PackedFloat64Array()


var _city: TvCityPackage
var _track: TvTrackApi
var _map: TvMapApi
var _world: Node3D
var _trams: Dictionary[StringName, Tram] = {}
var _cameras: Cameras
var _sounds: Sounds
var _sun: DirectionalLight3D
var _environment: Environment
var _sky: ProceduralSkyMaterial
var _drops: CPUParticles3D
var _rail := &""
var _arrows := {}
var _sides: Dictionary[StringName, StringName] = {}
var _labels: Array[Label3D] = []
var _quality := 1


func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D) -> Error:
	_city = city
	_track = track
	_map = map
	_world = world
	_light()
	_cameras = Cameras.new()
	world.add_child(_cameras)
	_sounds = Sounds.new()
	world.add_child(_sounds)
	_stops()
	_switches()
	set_quality(_quality)
	return OK


func _light() -> void:
	_sun = DirectionalLight3D.new()
	_environment = Environment.new()
	_sky = ProceduralSkyMaterial.new()
	_sun.rotation_degrees = Vector3(-46, 38, 0)
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = 90.0
	_sun.shadow_bias = 0.06
	_sun.light_color = Color("fff6e6")
	_world.add_child(_sun)
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	_sky.sun_angle_max = 4.0
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color("dfe3e6")
	_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR      # Luftbild und Farben bleiben, wie sie sind
	_environment.fog_enabled = true
	_environment.fog_aerial_perspective = 0.0
	_environment.fog_sky_affect = 0.0
	var holder := WorldEnvironment.new()
	holder.environment = _environment
	_world.add_child(holder)
	_weather(&"dry")


func _weather(rail: StringName) -> void:
	_rail = rail
	var look: Dictionary = RAIL_LOOK.get(rail, RAIL_LOOK[&"dry"])
	_sky.sky_top_color = look.sky
	_sky.sky_horizon_color = look.horizon
	_sky.ground_horizon_color = look.horizon
	_sky.ground_bottom_color = Color("6f7568")
	_sun.light_energy = look.sun
	_environment.ambient_light_energy = look.ambient
	_environment.fog_density = look.fog
	_environment.fog_light_color = look.horizon
	if _drops:
		_drops.queue_free()
		_drops = null
	if rail == &"dry":
		return
	var snow := rail == &"snow"
	_drops = CPUParticles3D.new()
	_drops.amount = [250, 500, 900][_quality]
	_drops.lifetime = 4.0 if snow else 0.9
	_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_drops.emission_box_extents = Vector3(16, 1, 16)
	_drops.direction = Vector3.DOWN
	_drops.spread = 12.0 if snow else 3.0
	_drops.gravity = Vector3.ZERO
	_drops.initial_velocity_min = 2.0 if snow else 13.0
	_drops.initial_velocity_max = 3.0 if snow else 16.0
	_drops.local_coords = false
	var flake := BoxMesh.new()
	flake.size = Vector3(0.035, 0.035, 0.035) if snow else Vector3(0.008, 0.42, 0.008)
	var look_of := StandardMaterial3D.new()
	look_of.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look_of.albedo_color = Color(1, 1, 1, 0.9) if snow else Color(0.82, 0.88, 0.95, 0.38)
	look_of.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = look_of
	_drops.mesh = flake
	_world.add_child(_drops)


## Name und Haltepunkt jedes Bahnsteigs. Der Haltepunkt ist im Paket als Annahme gekennzeichnet.
func _stops() -> void:
	var rows := _city.rows("SELECT p.id, s.name, p.stop_segment, p.stop_at_m, p.side, p.travel FROM platform p JOIN stop s ON s.id = p.stop_id")
	var places := PackedFloat64Array()
	for row in rows:
		places.append_array([_track.segment_index(row.stop_segment), row.stop_at_m])
	var spots := _track.sample(places)
	var line := BoxMesh.new()
	line.size = Vector3(2.0, 0.012, 0.16)
	line.material = _plain(ARROW_COLOR, 0.8)
	for i in rows.size():
		var k := i * TvTrackApi.SAMPLE_STRIDE
		var at := _map.to_world(spots[k], spots[k + 1], spots[k + 2])
		var turn := Basis(Vector3.UP, -deg_to_rad(spots[k + 3]))
		var side := 1.0 if rows[i].side == "right" else -1.0
		if rows[i].travel == "backward":
			side = -side
		var label := Label3D.new()
		label.text = rows[i].name
		label.font_size = 72
		label.pixel_size = 0.006
		label.outline_size = 18
		label.modulate = Color("fff4f8")
		label.outline_modulate = Color("5a2f42")
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = at + turn * Vector3(side * 2.6, 3.1, 0)
		label.visibility_range_end = LABEL_FAR_M
		_world.add_child(label)
		_labels.append(label)
		var mark := MeshInstance3D.new()
		mark.mesh = line
		mark.transform = Transform3D(turn, at + Vector3(0, 0.035, 0))
		mark.visibility_range_end = 120.0
		_world.add_child(mark)


static func _plain(color: Color, glow := 0.0) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = color
	made.roughness = 0.8
	if glow > 0.0:
		made.emission_enabled = true
		made.emission = color
		made.emission_energy_multiplier = glow
	return made


## Pfeil vor jeder Weichenspitze, der in den eingestellten Zweig zeigt. Eine Spielhilfe, kein Signal.
func _switches() -> void:
	var shapes := {&"left": _arrow(-0.55), &"straight": _arrow(0.0), &"right": _arrow(0.55)}
	for row in _city.rows("SELECT id, tip_segment, tip_end FROM switch"):
		var segment := _track.segment_index(row.tip_segment)
		var length := _track.segment_length_m(segment)
		var before := minf(3.0, length)
		var spot := _track.sample(PackedFloat64Array([segment, length - before if row.tip_end == "end" else before]))
		var azimuth := deg_to_rad(spot[3]) + (0.0 if row.tip_end == "end" else PI)
		var nodes := {}
		for side: StringName in shapes:
			var node := MeshInstance3D.new()
			node.mesh = shapes[side]
			node.transform = Transform3D(Basis(Vector3.UP, -azimuth), _map.to_world(spot[0], spot[1], spot[2]) + Vector3(0, 0.05, 0))
			node.visibility_range_end = 160.0
			node.visible = false
			_world.add_child(node)
			nodes[side] = node
		_arrows[StringName(row.id)] = nodes


static func _arrow(bend: float) -> ArrayMesh:
	var foot := Vector2(0, 1.6)
	var knee := Vector2(0, 0.3)
	var way := Vector2.UP.rotated(bend)
	var tip := knee + way * 1.3
	var w := 0.13
	var points: PackedVector2Array = []
	for quad: Array in [[foot + Vector2(-w, 0), foot + Vector2(w, 0), knee + Vector2(w, 0), knee + Vector2(-w, 0)],
			[knee - way.orthogonal() * w, knee + way.orthogonal() * w, tip + way.orthogonal() * w, tip - way.orthogonal() * w]]:
		points.append_array([quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]])
	points.append_array([tip + way.orthogonal() * 0.38, tip + way * 0.62, tip - way.orthogonal() * 0.38])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for p in points:
		vertices.append(Vector3(p.x, 0, p.y))
		normals.append(Vector3.UP)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var look := _plain(ARROW_COLOR, 1.2)
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, look)
	return mesh


func apply(previous: TvSnapshot, current: TvSnapshot, alpha: float) -> void:
	if current.rail != _rail:
		_weather(current.rail)
	if not is_same(_sides, current.switch_sides):
		_sides = current.switch_sides
		for id: StringName in _arrows:
			for side: StringName in _arrows[id]:
				_arrows[id][side].visible = _sides.get(id, &"") == side
	var seen := {}
	for i in current.vehicles.size():
		var now := current.vehicles[i]
		seen[now.course_id] = true
		if not _trams.has(now.course_id):
			_trams[now.course_id] = _tram(now.vehicle_id)
		var before := now
		if i < previous.vehicles.size() and previous.vehicles[i].course_id == now.course_id and previous.vehicles[i].frames.size() == now.frames.size():
			before = previous.vehicles[i]
		_pose(_trams[now.course_id], before, now, alpha)
	for course: StringName in _trams.keys():
		if not seen.has(course):
			_trams[course].scene.queue_free()
			_trams.erase(course)
	var player := current.vehicles[current.player] if current.player >= 0 and current.player < current.vehicles.size() else null
	_cameras.follow(_trams.get(player.course_id) if player else null, player)
	_sounds.follow(player, _cameras.view)
	if _drops:
		# Aus dem Fahrerstand fällt der Niederschlag erst vor der Scheibe, im Fahrgastraum gar nicht.
		var ahead := -_cameras.camera.global_basis.z
		ahead.y = 0.0
		_drops.global_position = _cameras.camera.global_position + ahead.normalized() * (18.0 if _cameras.view == &"cab" else 5.0) + Vector3(0, 7, 0)
		_drops.visible = _cameras.view != &"passenger"


func _tram(vehicle_id: StringName) -> Tram:
	var tram := Tram.new()
	tram.profile = _city.vehicle(vehicle_id)
	var visual: Dictionary = tram.profile.visual
	tram.scene = (load(_city.asset_root + visual.scene) as PackedScene).instantiate()
	_world.add_child(tram.scene)
	for body: Dictionary in tram.profile.bodies:
		tram.bodies.append(tram.scene.get_node(visual.body_nodes[body.id]))
	var parts: Dictionary = visual.get("part_nodes", {})
	for bogie: Dictionary in tram.profile.bogies:
		tram.bogies.append(tram.scene.get_node(visual.bogie_nodes[bogie.id]))
		tram.wheelsets.append(parts.get("wheelsets", {}).get(bogie.id, []).map(func(path: String) -> Node: return tram.scene.get_node(path)))
		tram.wheel_radius.append(bogie.wheel_diameter_mm.value / 2000.0)
	for door: Dictionary in tram.profile.doors:
		var leaves: Array = parts.get("doors", {}).get(door.id, [])
		for i in leaves.size():
			var node: Node3D = tram.scene.get_node(leaves[i])
			var way := -1.0 if i == 0 and leaves.size() > 1 else 1.0
			tram.leaves.append([node, node.position, way, door.width_m.value / leaves.size() * 0.96, 1.0 if door.side == "right" else -1.0])
	for name: String in ["pantograph_raised", "pantograph_lowered", "headlights", "taillights", "brakelights", "indicators_left", "indicators_right"]:
		tram.parts[name] = parts.get(name, []).map(func(path: String) -> Node: return tram.scene.get_node(path))
	return tram


func _pose(tram: Tram, before: TvVehicleState, now: TvVehicleState, alpha: float) -> void:
	tram.frames.resize(now.frames.size())
	for i in now.frames.size():
		tram.frames[i] = lerpf(before.frames[i], now.frames[i], alpha)
	for i in tram.bodies.size():
		tram.bodies[i].global_transform = _frame(tram.frames, i, 0.0)
	var travelled := lerpf(before.travelled_m, now.travelled_m, alpha)
	for i in tram.bogies.size():
		tram.bogies[i].global_transform = _frame(tram.frames, tram.bodies.size() + i, 0.5)
		for wheel: Node3D in tram.wheelsets[i]:
			wheel.rotation.x = -fmod(travelled / tram.wheel_radius[i], TAU)
	var opening := lerpf(before.door_opening, now.door_opening, alpha)
	for leaf in tram.leaves:
		var out: float = minf(opening * 4.0, 1.0) * 0.075
		leaf[0].position = leaf[1] + Vector3(leaf[4] * out, 0, leaf[2] * leaf[3] * maxf(0.0, (opening - 0.12) / 0.88))
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4
	for pair: Array in [["pantograph_raised", now.pantograph], ["pantograph_lowered", not now.pantograph], ["headlights", now.headlight], ["taillights", now.headlight],
			["brakelights", now.brake_n > 4000.0 or now.stop_brake], ["indicators_left", now.indicator_left and blink], ["indicators_right", now.indicator_right and blink]]:
		for node: Node3D in tram.parts[pair[0]]:
			node.visible = pair[1]


## Lage eines Rahmens: Ursprung bei share zwischen vorderem (0) und hinterem Punkt (1), -z zeigt nach vorn.
func _frame(frames: PackedFloat64Array, i: int, share: float) -> Transform3D:
	var k := i * TvVehicleState.FRAME_STRIDE
	var front := _map.to_world(frames[k], frames[k + 1], frames[k + 2])
	var rear := _map.to_world(frames[k + 3], frames[k + 4], frames[k + 5])
	var back := (rear - front).normalized()
	var right := Vector3.UP.cross(back).normalized()
	var turn := Basis(right, back.cross(right), back)
	return Transform3D(turn.rotated(back, -deg_to_rad(frames[k + 6])), front.lerp(rear, share))


func set_cab(course_id: StringName, cab: TvCab) -> void:
	if _cameras.cab and _cameras.cab != cab:
		_cameras.cab.queue_free()
	_cameras.cab = cab
	if cab == null or not _trams.has(course_id):
		return
	var tram := _trams[course_id]
	var entry: Dictionary = tram.profile.cabs[0]
	var body := tram.bodies[0] if entry.position == "front" else tram.bodies[-1]
	if cab.get_parent():
		cab.get_parent().remove_child(cab)
	body.add_child(cab)
	_cameras.sit(_city.cab(entry.cab_id).eye, body)
	_cameras.set_view(&"cab")


func set_view(view: StringName) -> void:
	_cameras.set_view(view)


func steer_view(turn_deg: Vector2, zoom: float, move_m: Vector3) -> void:
	_cameras.steer(turn_deg, zoom, move_m)


func set_quality(level: int) -> void:
	_quality = clampi(level, 0, 2)
	# Im OpenGL-Renderer (Handys ohne Vulkan) zeichnet Godot ein schattenwerfendes Licht in einem zweiten
	# Durchgang dazu; die Szene wird dadurch deutlich heller als unter Vulkan. Deshalb dort ohne Schatten.
	_sun.shadow_enabled = _quality > 0 and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	_sun.directional_shadow_max_distance = 60.0 if _quality == 1 else 120.0
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][_quality], true)
	if _world and _world.is_inside_tree():
		var view := _world.get_viewport()
		view.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][_quality]
		view.scaling_3d_scale = [0.67, 0.85 if OS.has_feature("mobile") else 1.0, 1.0][_quality]
	if _drops:
		_weather(_rail)


func stats() -> Dictionary:
	return {"frame_ms": 1000.0 / maxf(Engine.get_frames_per_second(), 1.0), "triangles": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "texture_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)}
