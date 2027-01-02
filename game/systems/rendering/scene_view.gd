extends TvRenderApi
## Darstellung: Fahrzeuge, Kameras, Himmel und Wetter, Haltestellen, Weichenpfeile und Geräusche. Alles folgt den Snapshots.

const Sounds := preload("res://systems/rendering/sounds.gd")
const Cameras := preload("res://systems/rendering/cameras.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const Atmosphere := preload("res://systems/rendering/atmosphere.gd")
const Details := preload("res://systems/rendering/track_details.gd")
const Vegetation := preload("res://systems/rendering/vegetation.gd")
const Traffic := preload("res://systems/rendering/traffic_view.gd")
const Signals := preload("res://systems/rendering/signal_view.gd")
const LineSigns := preload("res://systems/rendering/line_signs.gd")
const CarNumbers := preload("res://systems/rendering/car_numbers.gd")
const Windshield := preload("res://systems/rendering/windshield.gd")
const Work := preload("res://systems/rendering/work_view.gd")
const Hall := preload("res://systems/rendering/depot_hall.gd")
const StopView := preload("res://systems/rendering/stop_view.gd")
const Mirror := preload("res://systems/rendering/mirror.gd")
const Arc := preload("res://systems/rendering/arc_flash.gd")
const InCarScreen := preload("res://systems/rendering/in_car_screen.gd")
const Walk := preload("res://systems/rendering/walk.gd")

const ARROW_COLOR := Color("e58fae")
## Blinktakt beim Öffnen und Schließen, gemessen am 48T in Brandenburg.
const FLASH_S := 0.67
const FLASH_ON_S := 0.30
## Farben der Türleuchten nach TvVehicleState.DOOR_…, dunkel ohne Leuchte.
const DOOR_COLORS := {TvVehicleState.DOOR_FREE: Color(0.0, 0.72, 0.27), TvVehicleState.DOOR_CLOSING: Color(0.85, 0.04, 0.02), TvVehicleState.DOOR_SHUT: Color(0.85, 0.04, 0.02)}
## Drehpunkt der Wippe über der Schiene bei angelegtem Bügel: Die Schleifleisten liegen 10 cm höher und berühren so
## den Fahrdraht (Mitte 5,50 m, gezeichnet 2,4 cm dick) von unten, statt hindurchzuragen.
const WIPER_M := 5.388
## So hoch liegt der Draht über dem Drehpunkt der Wippe.
const HEAD_M := 0.112


class Tram:
	var profile: Dictionary
	var scene: Node3D
	var bodies: Array[Node3D] = []
	var bogies: Array[Node3D] = []
	var wheelsets: Array[Array] = []
	var wheel_radius: Array[float] = []
	## [Knoten, Ruhelage, Richtung, Weg, nach außen, Nummer der Tür]
	var leaves: Array[Array] = []
	var parts := {}
	## Je Stromabnehmer: [Unterarm, Oberarm, Wippe, Fuß, Länge unten, Länge oben, Wippe abgesenkt, Wippe gehoben, Ruhe-Knie, vordere Hälfte einer Schere]
	var arms: Array[Array] = []
	var lift := -1.0
	## Je Wagenende von vorn nach hinten: [Bugklappe, Kupplung, Drehsinn].
	var ends: Array[Array] = []
	## Je Kupplung zwischen zwei Wagen: [hinten am vorderen Wagen, vorn am hinteren Wagen].
	var couplers: Array[Array] = []
	## Leuchtfelder für Linie und Ziel und was gerade darauf steht.
	var signs: Array = []
	var sign_text := ["", ""]
	## Wagennummern von vorn nach hinten, leer bis zur Zuteilung.
	var numbers := PackedInt32Array()
	## Leuchten je Tür in der Reihenfolge des Profils.
	var lamps: Array[Array] = []
	## Separate rote Schließwarnleuchten auf den Türblättern der Potsdamer Combinos.
	var closing_lamps: Array[Array] = []
	var frames := PackedFloat64Array()
	var sway := PackedFloat64Array()
	## Höhe des Fahrdrahts, bis zu der der Bügel steigt.
	var wire_m := WIPER_M + HEAD_M


const WALK_SIDE_M := 1.95
const EYE_M := 1.70
var _walk: Walk
var _stroll: Hall.Stroll
var _coupler := TvCouplerSettings.load_or_default()
var _city: TvCityPackage
var _track: TvTrackApi
var _map: TvMapApi
var _world: Node3D
var _trams: Dictionary[StringName, Tram] = {}
var _cameras: Cameras
var _sounds: Sounds
var _surfaces := Surfaces.new()
var _atmosphere := Atmosphere.new()
var _details := Details.new()
var _vegetation := Vegetation.new()
var _traffic := Traffic.new()
var _signals := Signals.new()
var _line_signs := LineSigns.new()
var _car_numbers := CarNumbers.new()
## Gewünschte Nummer des eigenen Wagens, 0 ohne.
var _own_number := 0
var _windshield := Windshield.new()
var _work := Work.new()
## Paketkoordinaten des Weltursprungs, negativ.
var _zero := Vector2.ZERO
var _stop_view := StopView.new()
var _screen := InCarScreen.new()
var _mirror: Mirror
var _arc: Arc
var _door_looks := {}
var _closing_lens_dark := _plain(Color("721c15"))
var _closing_lens_lit := _plain(Color("ed2919"), 1.5)
var _closing_housing := _plain(Color("e6bd16"))
var _hall: Hall
## Halle des Betriebshofs aus dem Stadtpaket, leer ohne.
var _depot := {}
var _hall_place := &""
## Stelle, an der die Kamera schon steht, und der Wagen in der Halle.
var _hall_shown := &""
var _hall_tram: Tram
var _headlight: SpotLight3D
var _cab_lamp: OmniLight3D
## Gehäuse des Pults im eigenen Wagen. Solange der Fahrerstand darin hängt, ist es ausgeblendet.
var _empty_desk: Node3D
## Obere vordere Pultkante im Fahrerstand, für die Spiegelung in der Scheibe. INF ohne Pult.
var _desk_edge := Vector3.INF
var _night := -1.0
var _arrows := {}
var _sides: Dictionary[StringName, StringName] = {}
var _quality := 1
var _scale := 1.0


func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D) -> Error:
	_city = city
	_track = track
	_map = map
	_world = world
	var origin := Vector2.ZERO
	for row in city.rows("SELECT value FROM package WHERE key = 'spatial'"):
		var spatial: Dictionary = JSON.parse_string(row.value).origin
		origin = Vector2(spatial.easting_m, spatial.northing_m)
	for row in city.rows("SELECT value FROM package WHERE key = 'depot'"):
		var read: Variant = JSON.parse_string(row.value)
		_depot = read if read is Dictionary else {}
	_atmosphere.setup(world, origin.x, origin.y)
	_cameras = Cameras.new()
	world.add_child(_cameras)
	_sounds = Sounds.new()
	world.add_child(_sounds)
	_windshield.setup(_cameras.camera)
	_mirror = Mirror.new()
	world.add_child(_mirror)
	_arc = Arc.new()
	world.add_child(_arc)
	for state: int in DOOR_COLORS:
		# Ohne Sonnenlicht gerechnet, sonst bleicht der helle Tag die Farbe aus.
		var look := _plain(DOOR_COLORS[state])
		look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_door_looks[state] = look
		_door_looks[state].shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_door_looks[state].cull_mode = BaseMaterial3D.CULL_DISABLED       # auch von innen zu sehen
	_stops()
	_switches()
	_details.build(city, track, map, world, _surfaces)
	_stop_view.setup(city, _details.stop_places, world)
	_screen.setup(city)
	_vegetation.setup(_details, _surfaces)
	_cameras.blocked = func(point: Vector3) -> bool:
		var from: Vector3 = point - _map.to_world(0.0, 0.0, 0.0)
		return _details.in_house(Vector2(from.x, -from.z), 0.5)
	_traffic.setup(city, track, map, world, _surfaces)
	var zero := map.to_world(0.0, 0.0, 0.0)
	_zero = Vector2(zero.x, -zero.z)
	_signals.setup(city, track, map, world, _surfaces)
	_line_signs.setup(city)
	_car_numbers.setup(city)
	map.chunk_ready.connect(_on_chunk)
	set_quality(_quality)
	return OK


func _on_chunk(_chunk_id: StringName, lod: int, root: Node3D) -> void:
	_surfaces.adopt(root, true)
	if lod == 0:
		_vegetation.add_chunk(root)


## Weiße Linie am Haltepunkt jedes Bahnsteigs. Der Haltepunkt ist im Paket als Annahme gekennzeichnet.
func _stops() -> void:
	var rows := _city.rows("SELECT stop_segment, stop_at_m FROM platform")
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
	_atmosphere.update(current.service_date, current.service_second, current.weather)
	if absf(_atmosphere.night - _night) > 0.02:
		_night = _atmosphere.night
		_surfaces.set_night(_night)
	_vegetation.step()
	_traffic.update(current, _cameras.camera.global_position, _atmosphere.night)
	_signals.update(current.aspects)
	if not is_same(_sides, current.switch_sides):
		_sides = current.switch_sides
		for id: StringName in _arrows:
			for side: StringName in _arrows[id]:
				_arrows[id][side].visible = _sides.get(id, &"") == side
	var seen := {}
	for i in current.vehicles.size():
		var now := current.vehicles[i]
		seen[now.course_id] = true
		if _trams.has(now.course_id) and _trams[now.course_id].profile.id != String(now.vehicle_id):
			_exchange(now)
		if not _trams.has(now.course_id):
			_trams[now.course_id] = _tram(now.vehicle_id)
		var tram := _trams[now.course_id]
		# Weit entfernte Bahnen rechnet die Simulation vereinfacht; sie werden nicht gezeichnet.
		tram.scene.visible = now.tier == 0 or i == current.player
		if not tram.scene.visible:
			continue
		_number(tram, String(now.course_id), _own_number if i == current.player else 0)
		var before := now
		if i < previous.vehicles.size() and previous.vehicles[i].course_id == now.course_id and previous.vehicles[i].frames.size() == now.frames.size() \
				and previous.vehicles[i].tier == now.tier:
			before = previous.vehicles[i]
		_pose(tram, before, now, alpha)
		var told := [current.guidance.line, current.guidance.destination] if i == current.player and current.guidance else _line_signs.of_course(now.course_id, current.service_second)
		if now.battery_v <= 0.0:          # ohne Batterie bleiben die Anzeigen dunkel
			told = ["", "aus"]
		if told != tram.sign_text:
			tram.sign_text = told
			if told[1] == "aus":
				_line_signs.dark(tram.signs)
			else:
				_line_signs.show(tram.signs, told[0], told[1])
	for course: StringName in _trams.keys():
		if not seen.has(course):
			_trams[course].scene.queue_free()
			_trams.erase(course)
	var player := current.vehicles[current.player] if current.player >= 0 and current.player < current.vehicles.size() else null
	_in_hall(player)
	_cameras.follow(_trams.get(player.course_id) if player else null, player)
	_sounds.work = _work.task
	var own: Tram = _trams.get(player.course_id) if player else null
	_sounds.door_beeps = own == null or not String(own.profile.get("manufacturer", "")).contains("Tatra")
	_sounds.traction_placeholder = Sounds.has_traction_placeholder(String(own.profile.get("id", ""))) if own else true
	_sounds.converter_hz = own.profile.get("operation", {}).get("converter_tone_hz", {}).get("value", 0.0) if own else 0.0
	# Am 48T gemessen, für die Schwestern 46T und 47T übernommen (angenommen). 43 Hz je m/s setzt voraus, dass rund 600 Hz in der
	# zweiten Aufnahme etwa 50 km/h sind (Angabe geschätzt).
	_sounds.drive_hz_per_mps = 43.0 if own and String(own.profile.get("id", "")).begins_with("vh-skoda-4") else 0.0
	_sounds.tatra_hz_per_mps = 115.0 if own and String(own.profile.get("id", "")).begins_with("vh-ktnf6") else 0.0
	_sounds.follow(player, _cameras.view, current.weather)
	var ear := _cameras.camera.global_position
	_sounds.siren(current.agents, Vector2(ear.x, -ear.z) - _zero, _cameras.view == &"cab" or _cameras.view == &"passenger", _cameras.camera.get_process_delta_time())
	_work.follow(own.bodies if own else [], own.profile if own else {}, player)
	_mirror.follow(own.bodies[0] if own else null, own.profile if own else {}, player, _quality >= 1 and _cameras.view == &"cab", _atmosphere.night, _hall)
	_lights(player)
	_power_loss(own, player)
	_screen.follow(own, player, current.guidance, current.service_second)
	_stop_view.update(current, _cameras.camera.global_position, _atmosphere.night, _quality)
	_atmosphere.follow(_cameras.camera, _cameras.view)
	_windshield.update(current.weather, player != null and player.wiper, _cameras.view, _desk_line())


## Pultkante im Bild, 0 oben und 1 unten, sonst -1.
func _desk_line() -> float:
	var cab := _cameras.cab
	if _cameras.view != &"cab" or cab == null or not cab.is_inside_tree() or _desk_edge == Vector3.INF or absf(_cameras.cab_yaw()) > 40.0:
		return -1.0
	var camera := _cameras.camera
	var edge := cab.global_transform * _desk_edge
	if camera.is_position_behind(edge):
		return -1.0
	return camera.unproject_position(edge).y / camera.get_viewport().get_visible_rect().size.y


## Hülle aller Netze unter node, in dessen Koordinaten.
static func _bounds(node: Node, to := Transform3D.IDENTITY) -> AABB:
	var box := AABB()
	for child in node.get_children():
		var here: Transform3D = to * (child as Node3D).transform if child is Node3D else to
		var found := _bounds(child, here)
		if child is MeshInstance3D and (child as MeshInstance3D).mesh:
			var own: AABB = here * (child as MeshInstance3D).mesh.get_aabb()
			found = own if found.size == Vector3.ZERO else found.merge(own)
		if found.size != Vector3.ZERO:
			box = found if box.size == Vector3.ZERO else box.merge(found)
	return box


## Eis unterbricht den Strom: Lichtbogen an der Wippe, im Wagen nur Notlicht.
func _power_loss(own: Tram, player: TvVehicleState) -> void:
	var out := own != null and player.wire_frozen and not player.wire_contact and player.pantograph_lift >= 1.0
	var inside := _cameras.view == &"cab" or _cameras.view == &"passenger"
	_surfaces.set_power(0.35 if out and inside else 1.0)
	if out and not own.arms.is_empty():
		var head: Node3D = own.arms[0][2]
		_arc.burn(true, head.global_position + Vector3(0, 0.07, 0), head.global_basis.x, _atmosphere.night)
	else:
		_arc.burn(false)


## Scheinwerfer des eigenen Wagens als echtes Licht und nachts ein schwaches Licht im Fahrerstand.
func _lights(player: TvVehicleState) -> void:
	var tram: Tram = _trams.get(player.course_id) if player else null
	if tram == null:
		return
	if _headlight == null or not is_instance_valid(_headlight) or _headlight.get_parent() != tram.bodies[0]:
		_headlight = SpotLight3D.new()
		_headlight.layers = Mirror.LAMPS
		_headlight.position = Vector3(0, 1.0, -0.25)
		_headlight.rotation_degrees.x = -5.0
		_headlight.spot_range = 55.0
		_headlight.spot_angle = 30.0
		_headlight.spot_attenuation = 0.8
		_headlight.light_color = Color(1.0, 0.94, 0.82)
		_headlight.shadow_enabled = false
		tram.bodies[0].add_child(_headlight)
	_headlight.visible = player.headlight
	_headlight.light_energy = 0.8 + 5.0 * _atmosphere.night
	if _cab_lamp and is_instance_valid(_cab_lamp):
		_cab_lamp.visible = _atmosphere.night > 0.05 and _cameras.view == &"cab"
		_cab_lamp.light_energy = 0.04 * _atmosphere.night


func _tram(vehicle_id: StringName, home: Node3D = null) -> Tram:
	var tram := Tram.new()
	tram.profile = _city.vehicle(vehicle_id)
	var visual: Dictionary = tram.profile.visual
	tram.scene = (load(_city.asset_root + visual.scene) as PackedScene).instantiate()
	(home if home else _world).add_child(tram.scene)
	_surfaces.adopt(tram.scene, false)
	tram.signs = _line_signs.fields(tram.scene)
	for body: Dictionary in tram.profile.bodies:
		tram.bodies.append(tram.scene.get_node(visual.body_nodes[body.id]))
	for body in tram.bodies:
		for side: Array in [["Vorne", -1.0], ["Hinten", 1.0]]:
			if body.has_node("Bugklappe" + side[0]) and body.has_node("Kupplung" + side[0]):
				tram.ends.append([body.get_node("Bugklappe" + side[0]), body.get_node("Kupplung" + side[0]), side[1]])
	for i in tram.profile.joints.size():
		if tram.profile.joints[i].kind == "coupler":
			var pair := [tram.bodies[i].get_node_or_null("KupplungHinten"), tram.bodies[i + 1].get_node_or_null("KupplungVorne")]
			if pair[0] and pair[1]:
				tram.couplers.append(pair)
	var parts: Dictionary = visual.get("part_nodes", {})
	for bogie: Dictionary in tram.profile.bogies:
		tram.bogies.append(tram.scene.get_node(visual.bogie_nodes[bogie.id]))
		tram.wheelsets.append(parts.get("wheelsets", {}).get(bogie.id, []).map(func(path: String) -> Node: return tram.scene.get_node(path)))
		tram.wheel_radius.append(bogie.wheel_diameter_mm.value / 2000.0)
	for number: int in tram.profile.doors.size():
		var door: Dictionary = tram.profile.doors[number]
		var leaves: Array = parts.get("doors", {}).get(door.id, [])
		var warning: Array[MeshInstance3D] = []
		for i in leaves.size():
			var node: Node3D = tram.scene.get_node(leaves[i])
			var way := -1.0 if i == 0 and leaves.size() > 1 else 1.0
			tram.leaves.append([node, node.position, way, door.width_m.value / leaves.size() * 0.96, 1.0 if door.side == "right" else -1.0, number])
			if i == 0 and _combino_closing_lights(vehicle_id) and node is MeshInstance3D:
				warning.append(_closing_light(node, 1.0 if door.side == "right" else -1.0))
		tram.closing_lamps.append(warning)
		var lamps: Array = parts.get("door_lights", {}).get(door.id, [])
		tram.lamps.append(lamps.map(func(path: String) -> Node: return tram.scene.get_node(path)))
	for name: String in ["pantograph_raised", "pantograph_lowered", "headlights", "taillights", "brakelights", "indicators_left", "indicators_right"]:
		tram.parts[name] = parts.get(name, []).map(func(path: String) -> Node: return tram.scene.get_node(path))
	for paths: Array in parts.get("pantographs", []):
		var nodes := paths.map(func(path: String) -> Node: return tram.scene.get_node(path))
		var foot: Vector3 = nodes[0].position
		var knee: Vector3 = nodes[1].position
		var low: Vector3 = nodes[2].position
		# Ein Scherenstromabnehmer hat zusätzlich eine vordere Hälfte. Sie läuft gespiegelt mit, der Kopf steigt dann senkrecht.
		var front := [tram.scene.get_node_or_null(paths[0] + "Vorn"), tram.scene.get_node_or_null(paths[1] + "Vorn")]
		var scissor: bool = front[0] != null and front[1] != null
		tram.arms.append([nodes[0], nodes[1], nodes[2], foot, knee.distance_to(foot), low.distance_to(knee), low, Vector3(0, WIPER_M, low.z if scissor else foot.z + 0.20), knee, front if scissor else []])
	return tram


## Gelbe Rundfassungen am oberen Türblattrand, an der Schließkante:
## Je Tür eine Fassung auf dem vorderen Blatt, nach dem Foto von Tw 414
## (Siemens-Modernisierungsbroschüre 2016, Seite 1):
## https://assets.new.siemens.com/siemens/assets/api/uuid:a4fbdcdfeb2f996950fde697aba74c98ce679b89/combino-potsdam-brochure-de.pdf
## Rote Linse beim Schließen nach Nutzerbeschreibung, Durchmesser, Lage
## der Einzeltür und Leuchtverhalten (Dauerlicht) sind angenähert.
static func _combino_closing_lights(id: StringName) -> bool:
	return id in [&"vh-combino-potsdam", &"vh-combino-xl-potsdam"]


func _closing_light(leaf: MeshInstance3D, side: float) -> MeshInstance3D:
	var box := leaf.get_aabb()
	var at := Vector3(box.end.x if side > 0 else box.position.x, box.end.y - 0.085,
		box.end.z - 0.075)
	var bezel := _closing_disc(leaf, "Schliesswarnfassung", at + Vector3(side * 0.006, 0, 0), 0.043, 0.012, _closing_housing)
	bezel.rotation.z = -side * PI / 2.0
	var lens := _closing_disc(bezel, "Schliesswarnleuchte", Vector3.ZERO, 0.030, 0.008, _closing_lens_dark)
	# Die Fassung ist um z gedreht, also zeigt ihre lokale y-Achse nach außen.
	lens.position.y = 0.008
	return lens


static func _closing_disc(parent: Node3D, id: String, at: Vector3, radius: float, depth: float, look: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = id
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = depth
	shape.radial_segments = 20
	shape.rings = 1
	part.mesh = shape
	part.material_override = look
	part.position = at
	parent.add_child(part)
	return part


func _update_closing_lights(tram: Tram, before: TvVehicleState, now: TvVehicleState) -> void:
	for i in tram.closing_lamps.size():
		var opens := i < now.doors.size() and i < before.doors.size() and now.doors[i] > before.doors[i]
		var active := i < now.door_lights.size() and now.door_lights[i] == TvVehicleState.DOOR_CLOSING and not opens
		for lens: MeshInstance3D in tram.closing_lamps[i]:
			lens.material_override = _closing_lens_lit if active else _closing_lens_dark


## Stellt die Stromabnehmer: Die Wippe fährt zwischen Ruhelage und Draht, das Knie folgt aus den Längen beider Arme.
static func _raise(tram: Tram, lift: float) -> void:
	if lift == tram.lift:
		return
	tram.lift = lift
	var share := smoothstep(0.0, 1.0, lift)
	for arm in tram.arms:
		var foot: Vector3 = arm[3]
		var head: Vector3 = (arm[6] as Vector3).lerp(arm[7], share)
		var chord := head - foot
		var along: float = (arm[4] * arm[4] - arm[5] * arm[5] + chord.length_squared()) / (2.0 * chord.length())
		var way := chord.normalized()
		var knee := foot + way * along + Vector3(0, -way.z, way.y) * sqrt(maxf(arm[4] * arm[4] - along * along, 0.0))
		arm[0].rotation.x = _angle(knee - foot) - _angle(arm[8] - foot)
		arm[1].position = knee
		arm[1].rotation.x = _angle(head - knee) - _angle((arm[6] as Vector3) - (arm[8] as Vector3))
		arm[2].position = head
		if arm[9]:
			arm[9][0].rotation.x = -arm[0].rotation.x
			arm[9][1].rotation.x = -arm[1].rotation.x
			arm[9][1].position = Vector3(knee.x, knee.y, arm[9][0].position.z + foot.z - knee.z)


static func _angle(way: Vector3) -> float:
	return atan2(way.z, way.y)


func _pose(tram: Tram, before: TvVehicleState, now: TvVehicleState, alpha: float) -> void:
	tram.frames.resize(now.frames.size())
	for i in now.frames.size():
		tram.frames[i] = lerpf(before.frames[i], now.frames[i], alpha)
	tram.sway.resize(now.sway.size())
	for i in now.sway.size():
		tram.sway[i] = lerpf(before.sway[i], now.sway[i], alpha) if before.sway.size() == now.sway.size() else now.sway[i]
	for i in tram.bodies.size():
		tram.bodies[i].global_transform = _frame(tram.frames, tram.sway, i, 0.0)
	if tram.ends.size() == now.flaps.size():
		for i in tram.ends.size():
			var open := lerpf(before.flaps[i], now.flaps[i], alpha) if before.flaps.size() == now.flaps.size() else now.flaps[i]
			(tram.ends[i][0] as Node3D).basis = Basis(_coupler.flap_axis.normalized(), deg_to_rad(_coupler.flap_angle_deg) * tram.ends[i][2] * smoothstep(0.0, 1.0, open))
			(tram.ends[i][1] as Node3D).visible = open > 0.99
	for pair: Array in tram.couplers:
		_swing_coupler(pair[0], pair[1])
	var travelled := lerpf(before.travelled_m, now.travelled_m, alpha)
	for i in tram.bogies.size():
		tram.bogies[i].global_transform = _frame(tram.frames, tram.sway, tram.bodies.size() + i, 0.5)
		for wheel: Node3D in tram.wheelsets[i]:
			wheel.rotation.x = -fmod(travelled / tram.wheel_radius[i], TAU)
	for leaf in tram.leaves:
		var door: int = leaf[5]
		var opening := smoothstep(0.0, 1.0, lerpf(before.doors[door], now.doors[door], alpha)) if door < now.doors.size() and door < before.doors.size() else 0.0
		_slide(leaf, opening)
	_raise(tram, lerpf(before.pantograph_lift, now.pantograph_lift, alpha))
	var flash := fmod(Time.get_ticks_msec() / 1000.0, FLASH_S) < FLASH_ON_S
	for i in mini(tram.lamps.size(), now.door_lights.size()):
		var opens := i < now.doors.size() and i < before.doors.size() and now.doors[i] > before.doors[i]
		var shown := now.door_lights[i] if flash or not opens and now.door_lights[i] != TvVehicleState.DOOR_CLOSING else TvVehicleState.DOOR_DARK
		for lamp: MeshInstance3D in tram.lamps[i]:
			lamp.visible = shown != TvVehicleState.DOOR_DARK
			if lamp.visible:
				lamp.material_override = _door_looks[shown]
	_update_closing_lights(tram, before, now)
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4
	for pair: Array in [["pantograph_raised", now.pantograph_lift > 0.5], ["pantograph_lowered", now.pantograph_lift <= 0.5], ["headlights", now.headlight], ["taillights", now.headlight],
			["brakelights", now.brake_n > 4000.0 or now.stop_brake], ["indicators_left", now.indicator_left and blink], ["indicators_right", now.indicator_right and blink]]:
		for node: Node3D in tram.parts[pair[0]]:
			node.visible = pair[1]


## Der Kurs hat nach dem Kuppeln oder Trennen ein anderes Fahrzeug. Der Fahrerstand zieht um, wie er ist.
func _exchange(now: TvVehicleState) -> void:
	var old := _trams[now.course_id]
	var cab := _cameras.cab if _cameras.cab and old.scene.is_ancestor_of(_cameras.cab) else null
	var view := _cameras.view
	_trams[now.course_id] = _tram(now.vehicle_id)
	if cab:
		if is_instance_valid(_cab_lamp):
			_cab_lamp.queue_free()
		set_cab(now.course_id, cab)
		_cameras.set_view(view)
	old.scene.queue_free()


func start_walk(from_course: StringName, to_course: StringName) -> PackedFloat64Array:
	if not _trams.has(from_course) or not _trams.has(to_course):
		return PackedFloat64Array()
	var a := _trams[from_course]
	var b := _trams[to_course]
	var there := _way_out(a)
	var back := _way_out(b)
	var ahead := (b.bodies[0].global_position - a.bodies[0].global_position).dot(-a.bodies[0].global_basis.z) > 0.0
	# Neben dem eigenen Wagen zum Nachbarn: nach hinten bis zu dessen Front, nach vorn an seiner Seite entlang.
	var beside := _beside(b if ahead else a)
	if ahead:
		there.append(a.bodies[0].global_transform * Vector3(WALK_SIDE_M, EYE_M, -0.6))
		beside.reverse()
	there.append_array(beside)
	if not ahead:
		there.append(b.bodies[0].global_transform * Vector3(WALK_SIDE_M, EYE_M, -0.6))
	back.reverse()
	there.append_array(back)
	_walk = Walk.new(there)
	return PackedFloat64Array([_walk.length(), _walk.length(1), _walk.length(there.size() - 2)])


func start_stroll(stuck: int) -> bool:
	if _hall == null or _hall_tram == null:
		return false
	_stroll = _hall.stroller(_floors(_hall_tram), stuck)
	_strolled()
	return true


func stroll(move: Vector2, turn: Vector2, run: bool, delta: float) -> TvStroll:
	var out := TvStroll.new()
	if _stroll == null or _hall == null:
		return out
	_stroll.step(move, turn, run, delta)
	_strolled()
	out.place = _stroll.place()
	var next := _stroll.action()
	if not next.is_empty():
		out.action = next[0]
		out.door = next[1]
	out.crouched = _stroll.crouched
	out.steps = _stroll.steps()
	return out


func stroll_act(action: StringName, door: int) -> void:
	if _stroll == null:
		return
	match action:
		&"gate":
			_stroll.use_gate()
		&"inside":
			_stroll.skip_gate()
			_strolled()
		&"open", &"close":
			if door >= 0 and door < _stroll.doors.size():
				_stroll.use_door(door)
		&"crouch":
			_stroll.crouched = not _stroll.crouched and _stroll.area == &"ground"
		&"sit":
			_stroll = null
			_cameras.fixed = null
			_hall_shown = &""


func mark_place(place: StringName, shown: bool) -> void:
	if _hall:
		_hall.mark(place, shown)


## Kamera, Hallentür und Wagentüren nach dem Schritt des Spielers.
func _strolled() -> void:
	_cameras.carry(_hall.global_transform * _stroll.eyes())
	_cameras.view = &"passenger" if _stroll.area == &"car" else &"chase"
	_hall.swing(_stroll.gate_open, not _stroll.has_gate and _stroll.yard_out == Vector2.ZERO)


func _stroll_doors() -> void:
	for leaf in _hall_tram.leaves:
		_slide(leaf, smoothstep(0.0, 1.0, float(_stroll.doors[leaf[5]].open)))


## Türblatt: erst ein Stück nach außen, dann zur Seite.
static func _slide(leaf: Array, opening: float) -> void:
	var out: float = minf(opening * 4.0, 1.0) * 0.075
	leaf[0].position = leaf[1] + Vector3(leaf[4] * out, 0, leaf[2] * leaf[3] * maxf(0.0, (opening - 0.12) / 0.88))


## Bodenhöhen im Gang. Sie stehen am Knoten „Fahrgastblick“, ohne ihn gilt überall die gemessene Höhe der Türräume.
func _floors(tram: Tram) -> PackedFloat32Array:
	var place := tram.bodies[0].get_node_or_null(^"Fahrgastblick")
	if place and place.has_meta(&"boden"):
		return place.get_meta(&"boden")
	return PackedFloat32Array([_floor_m(tram)])


## Boden des Fahrgastraums über Schienenoberkante, am Modell in der Mitte der vorderen Türräume gemessen. Dort steht kein Sitz, und wo doch
## etwas liegt, zählt die tiefste Stelle.
func _floor_m(tram: Tram) -> float:
	var spots := {}
	var down := tram.bodies[0].global_transform
	for door: Dictionary in tram.profile.doors:
		if door.offset_m.value < tram.profile.bodies[0].length_m.value - 0.5:
			for aside: float in [-0.12, 0.0, 0.12]:
				spots[Vector2(aside, door.offset_m.value)] = 0.0
	for part: MeshInstance3D in tram.bodies[0].find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null or not part.visible:
			continue
		var into := part.global_transform.affine_inverse() * down
		var shape := part.mesh.generate_triangle_mesh()
		if shape == null:
			continue
		for spot: Vector2 in spots:
			var hit := shape.intersect_ray(into * Vector3(spot.x, 1.25, spot.y), into.basis * Vector3.DOWN)
			if not hit.is_empty():
				spots[spot] = maxf(spots[spot], (into.affine_inverse() * (hit.position as Vector3)).y)
	var found := spots.values().filter(func(high: float) -> bool: return high > 0.2)
	return found.min() if not found.is_empty() else 0.36


## Standpunkt an einer Stelle der Halle, auch im Wagen, im Rahmen der Halle.
func _stand(place: StringName) -> Transform3D:
	if place == &"cab" or place == &"interior":
		return _cameras.inside(&"cab" if place == &"cab" else &"passenger", _hall_tram.bodies[0], _hall_tram.profile.bodies[0].length_m.value)
	return _hall.spot(place)


## Fahrersitz, vordere Tür innen und außen.
func _way_out(tram: Tram) -> PackedVector3Array:
	var eye: Dictionary = _city.cab(tram.profile.cabs[0].cab_id).eye
	var to := tram.bodies[0].global_transform
	var door := 2.0
	for entry: Dictionary in tram.profile.doors:
		if entry.side == "right":
			door = entry.offset_m.value
			break
	return PackedVector3Array([to * Vector3(-eye.position_m[1], eye.position_m[2], eye.position_m[0]), to * Vector3(0.55, 2.0, door), to * Vector3(WALK_SIDE_M, EYE_M, door)])


## Punkte neben dem Wagen ab hinter der vorderen Tür bis zum Heck.
func _beside(tram: Tram) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in tram.bodies.size():
		var length: float = tram.profile.bodies[i].length_m.value
		if i > 0:
			out.append(tram.bodies[i].global_transform * Vector3(WALK_SIDE_M, EYE_M, 0.3))
		out.append(tram.bodies[i].global_transform * Vector3(WALK_SIDE_M, EYE_M, length - 0.3))
	return out


func walk_to(distance_m: float) -> void:
	if distance_m < 0.0 or _walk == null or not _walk.is_valid():
		_walk = null
		_cameras.fixed = null
		_hall_shown = &""
		return
	_cameras.carry(_walk.eyes(distance_m))


## Beide Kupplungen schwenken in ihren Drehbolzen aufeinander zu, so bleiben die Köpfe im Bogen zusammen.
static func _swing_coupler(front: Node3D, rear: Node3D) -> void:
	var back := (rear.global_position - front.global_position).normalized()
	for node: Node3D in [front, rear]:
		var up := (node.get_parent() as Node3D).global_basis.y
		var right := up.cross(back).normalized()
		node.global_basis = Basis(right, back.cross(right), back)


## Lage eines Rahmens: Ursprung bei share zwischen vorderem (0) und hinterem Punkt (1), -z zeigt nach vorn.
func _frame(frames: PackedFloat64Array, sway: PackedFloat64Array, i: int, share: float) -> Transform3D:
	var k := i * TvVehicleState.FRAME_STRIDE
	var front := _map.to_world(frames[k], frames[k + 1], frames[k + 2])
	var rear := _map.to_world(frames[k + 3], frames[k + 4], frames[k + 5])
	var lean := frames[k + 6]
	var s := i * TvVehicleState.SWAY_STRIDE
	if s < sway.size():
		var aside := Vector3.UP.cross(rear - front).normalized()
		front += aside * sway[s + 2] + Vector3(0, sway[s], 0)
		rear += aside * sway[s + 3] + Vector3(0, sway[s + 1], 0)
		lean += sway[s + 4]
	var back := (rear - front).normalized()
	var right := Vector3.UP.cross(back).normalized()
	var turn := Basis(right, back.cross(right), back)
	return Transform3D(turn.rotated(back, -deg_to_rad(lean)), front.lerp(rear, share))


func set_cab(course_id: StringName, cab: TvCab) -> void:
	if is_instance_valid(_empty_desk):
		_empty_desk.show()
	_empty_desk = null
	var moved := cab != null and _cameras.cab == cab
	if _cameras.cab and _cameras.cab != cab:
		_cameras.cab.queue_free()
	_cameras.cab = cab
	_desk_edge = Vector3.INF
	if cab == null or not _trams.has(course_id):
		return
	var tram := _trams[course_id]
	var entry: Dictionary = tram.profile.cabs[0]
	var body := tram.bodies[0] if entry.position == "front" else tram.bodies[-1]
	if cab.get_parent():
		cab.get_parent().remove_child(cab)
	body.add_child(cab)
	_surfaces.adopt(cab, false)
	_empty_desk = body.get_node_or_null("PultAussen")
	if _empty_desk:
		_empty_desk.hide()
	var desk := _bounds(cab)
	if desk.size != Vector3.ZERO:
		_desk_edge = Vector3(0, desk.end.y, desk.position.z)
	var eye: Dictionary = _city.cab(entry.cab_id).eye
	_cab_lamp = OmniLight3D.new()
	_cab_lamp.layers = Mirror.LAMPS
	_cab_lamp.light_color = Color(1.0, 0.86, 0.66)
	_cab_lamp.omni_range = 2.2
	_cab_lamp.position = Vector3(-eye.position_m[1], eye.position_m[2] + 0.2, eye.position_m[0] - 0.4)
	_cab_lamp.visible = false
	cab.add_child(_cab_lamp)
	_cameras.sit(eye, body, not moved)
	_cameras.set_view(&"cab")


func set_view(view: StringName) -> void:
	_cameras.set_view(view)


func steer_view(turn_deg: Vector2, zoom: float, move_m: Vector3) -> void:
	_cameras.steer(turn_deg, zoom, move_m)


func look_from(east_m: float, north_m: float, height_m: float, azimuth_deg: float, pitch_deg: float) -> void:
	_cameras.look_from(_map.to_world(east_m, north_m, height_m), azimuth_deg, pitch_deg)


func camera_point() -> Vector3:
	var at := _cameras.camera.global_position - _map.to_world(0.0, 0.0, 0.0)
	return Vector3(at.x, -at.z, at.y)


func set_quality(level: int) -> void:
	_quality = clampi(level, 0, 3)
	_atmosphere.set_quality(_quality)
	_windshield.reflections = _quality >= 2
	_details.set_quality(_quality)
	_vegetation.set_quality(_quality)
	if _world and _world.is_inside_tree():
		var view := _world.get_viewport()
		view.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_4X][_quality]
		view.scaling_3d_scale = [0.67, 0.85 if OS.has_feature("mobile") else 1.0, 1.0, 1.0][_quality] * _scale
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if _quality >= 3 else Viewport.SCREEN_SPACE_AA_DISABLED


func set_picture(scale: float, brightness: float) -> void:
	_scale = clampf(scale, 0.5, 1.0)
	_atmosphere.brightness = brightness
	set_quality(_quality)


func set_work(task: StringName) -> void:
	_work.task = task


func show_attachment(kind: StringName, drop: float) -> void:
	_work.attachment = kind
	_work.drop = drop


func show_hall(place: StringName) -> void:
	_hall_place = place


## Halle um den Wagen: Wagen gerade ausrichten, Kamera stellen, Sichtebene schalten.
func _in_hall(player: TvVehicleState) -> void:
	var tram: Tram = _trams.get(player.course_id) if player else null
	if _hall_place == &"" or tram == null:
		if _hall:
			_hall.queue_free()
			_hall = null
			_hall_tram = null
			_hall_shown = &""
			_stroll = null
			_cameras.fixed = null
			_cameras.camera.cull_mask = 0xFFFFF
			_cameras.camera.environment = null
			if tram:
				Hall.dress(tram.scene, false)
				_reach(tram, WIPER_M + HEAD_M)
		return
	if _hall == null:
		_hall = Hall.new()
		_world.add_child(_hall)
		var neighbours: Array[Dictionary] = []
		if _depot:
			neighbours = _hall_mates(tram.profile)
		_hall.build(tram.profile, _gauge_m(), _surfaces, _depot, 1.0 - clampf(_night, 0.0, 1.0), neighbours)
		_hall.global_transform = tram.bodies[0].global_transform
		_hall.global_basis = Basis(Vector3.UP, tram.bodies[0].global_rotation.y)
		var taken := Array(tram.numbers)
		for entry in _hall.neighbours:
			_park(entry, taken)
		_reach(tram, _hall.wire_m)
		_cameras.camera.cull_mask = Hall.LAYER
		_cameras.camera.environment = _hall.air
	Hall.dress(tram.scene, true)
	for i in tram.bodies.size():
		tram.bodies[i].global_transform = _hall.global_transform * _hall.body_at(i)
	for pair: Array in tram.couplers:
		_swing_coupler(pair[0], pair[1])
	for i in tram.bogies.size():
		tram.bogies[i].global_transform = _hall.global_transform * _hall.bogie_at(i)
	_hall_tram = tram
	if _stroll:           # zu Fuß lenkt der Spieler den Blick
		_stroll_doors()
		return
	if _hall_place in [&"cab", &"interior"]:
		_cameras.fixed = null
		_cameras.view = &"cab" if _hall_place == &"cab" else &"passenger"
	elif _hall_shown != _hall_place:
		_cameras.fixed = _hall.global_transform * _hall.spot(_hall_place)
	_hall_shown = _hall_place


## Teilt der Bahn eine Wagennummer zu, sobald sie zu sehen ist. Die gewünschte des eigenen Wagens geht vor: Wer sie trägt, bekommt eine andere.
func _number(tram: Tram, key: String, wish: int) -> void:
	if not tram.numbers.is_empty() and (wish == 0 or tram.numbers[0] == wish or not _car_numbers.of_type(tram.profile).has(wish)):
		return
	var taken := []
	for other: Tram in _trams.values():
		if other == tram:
			continue
		if wish > 0 and other.numbers.has(wish) and _car_numbers.of_type(other.profile) == _car_numbers.of_type(tram.profile):
			other.numbers = PackedInt32Array()
			continue
		taken.append_array(other.numbers)
	tram.numbers = _car_numbers.choose(tram.profile, key, wish, taken)
	_car_numbers.dress(tram.scene, tram.profile, tram.numbers)


func set_fleet_number(number: int) -> void:
	_own_number = number


func fleet_number(course_id: StringName) -> int:
	var tram: Tram = _trams.get(course_id)
	return tram.numbers[0] if tram and not tram.numbers.is_empty() else 0


## Bauarten, die in der Halle daneben stehen: was ohnehin geladen ist und der eigene Wagen. Reicht das nicht für zwei, kommen weitere der
## Stadt dazu. Einzelstücke stehen nie doppelt da.
func _hall_mates(own: Dictionary) -> Array[Dictionary]:
	var common := func(profile: Dictionary) -> bool: return not profile.has("work") and profile.get("operation", {}).get("assignment", "") != "special"
	var found: Dictionary[String, Dictionary] = {}
	for tram: Tram in _trams.values():
		if tram.profile.id != own.id and common.call(tram.profile):
			found[tram.profile.id] = tram.profile
	for id in _city.vehicle_ids():
		if found.size() >= (1 if common.call(own) else 2):
			break
		var profile := _city.vehicle(id)
		if profile.id != own.id and common.call(profile):
			found[profile.id] = profile
	var out: Array[Dictionary] = []
	out.assign(found.values())
	if common.call(own):
		out.append(own)
	return out


## Abgestellter Wagen in der Halle: Türen zu, Bügel unten, Licht aus. Er verschwindet mit ihr.
func _park(entry: Dictionary, taken: Array) -> void:
	var tram := _tram(StringName(entry.profile.id), _hall)
	# In der Halle zählen nur die Bahnen, die dort stehen. Die draußen sieht niemand.
	tram.numbers = _car_numbers.choose(tram.profile, str(entry.at), 0, taken)
	_car_numbers.dress(tram.scene, tram.profile, tram.numbers)
	taken.append_array(tram.numbers)
	var at: Vector3 = entry.at
	for i in tram.bodies.size():
		tram.bodies[i].global_transform = _hall.global_transform * Transform3D(Basis.IDENTITY, at)
		at.z += entry.profile.bodies[i].length_m.value
	for i in tram.bogies.size():
		tram.bogies[i].global_transform = _hall.global_transform * Transform3D(Basis.IDENTITY, entry.at + Vector3(0, 0, entry.profile.bogies[i].offset_m.value))
	for pair: Array in tram.couplers:
		_swing_coupler(pair[0], pair[1])
	for end in tram.ends:
		(end[1] as Node3D).visible = false
	_raise(tram, 0.0)
	_line_signs.dark(tram.signs)
	for name: String in tram.parts:
		for node: Node3D in tram.parts[name]:
			node.visible = name == "pantograph_lowered"
	for lamps in tram.lamps:
		for lamp: Node3D in lamps:
			lamp.visible = false
	Hall.dress(tram.scene, true)


## Fahrdraht, an den der Bügel sich legt: in der Halle hängt er tiefer als draußen.
static func _reach(tram: Tram, wire_m: float) -> void:
	if tram.wire_m == wire_m:
		return
	tram.wire_m = wire_m
	tram.lift = -1.0
	for arm in tram.arms:
		arm[7] = Vector3(arm[7].x, wire_m - HEAD_M, arm[7].z)


func _gauge_m() -> float:
	for row in _city.rows("SELECT gauge_mm FROM track_info"):
		return row.gauge_mm / 1000.0
	return 1.435


func mirror() -> Texture2D:
	return _mirror.picture()


func stats() -> Dictionary:
	return {"frame_ms": 1000.0 / maxf(Engine.get_frames_per_second(), 1.0), "triangles": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "texture_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)}
