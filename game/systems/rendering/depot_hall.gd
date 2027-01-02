extends Node3D
## Abstellhalle als Kulisse für das Aufrüsten. ERFUNDEN: Kein Betriebshof ist abgebildet, das Stadtpaket enthält auch keine Gleise dorthin.
##
## Die Halle steht um den Wagen des Spielers, dort wo die Simulation ihn eingesetzt hat. Wagen und Halle liegen auf einer eigenen
## Sichtebene, die Kamera zeigt nur diese. So bleibt die Stadt draußen, ohne dass etwas ausgeblendet werden muss.
## Der Wagen wird gerade ausgerichtet gezeichnet, auch wenn das Gleis unter ihm einen Bogen hat.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const LAYER := 1 << 19
const HEIGHT_M := 7.6
const ROOM_AHEAD_M := 9.0
const ROOM_BEHIND_M := 7.0
const LEFT_M := -7.4
const RIGHT_M := 5.6
const CONCRETE := Color(0.60, 0.59, 0.57)
const STEEL := Color(0.36, 0.40, 0.44)
const WALL := Color(0.76, 0.77, 0.74)
const RED := Color(0.62, 0.20, 0.18)
const YELLOW := Color(0.88, 0.70, 0.16)
## Stärke jedes der beiden gerichteten Lichter.
const LIGHT := 0.45
const EYE_M := 1.70
## Tür in der Stirnwand, durch die der Fahrer hereinkommt.
const ENTRY_X := -6.55
## Dacharbeitsstand: Lauffläche, Länge und Treppe.
const DECK_M := 3.29
const DECK_LONG_M := 10.0
const TREADS := 14
const TREAD_RUN_M := 0.21
const STAIR_X := 4.9
const STAIR_WIDE_M := 0.8

var _profile: Dictionary
var _length := 30.0
var _gauge := 1.435
var _bodies := PackedFloat64Array()       # Anfang jedes Kastens hinter der Spitze
var _bogies := PackedFloat64Array()
## Eigenes Umgebungslicht: gleichmäßig und ohne Himmel, Nebel und Tageszeit.
var air := Environment.new()


func build(profile: Dictionary, gauge_m: float, surfaces: Surfaces) -> void:
	_profile = profile
	_gauge = gauge_m
	_length = profile.length_m.value
	var at := 0.0
	for body: Dictionary in profile.bodies:
		_bodies.append(at)
		at += body.length_m.value
	for bogie: Dictionary in profile.bogies:
		_bogies.append(bogie.offset_m.value)
	var front := -ROOM_AHEAD_M
	var back := _length + ROOM_BEHIND_M
	var middle := (front + back) / 2.0
	var long := back - front
	_plain("beton", Vector3((LEFT_M + RIGHT_M) / 2.0, -0.012, middle), Vector2(RIGHT_M - LEFT_M, long), Vector3.UP, CONCRETE, 3.0)
	for side: Array in [[LEFT_M, Vector3.RIGHT], [RIGHT_M, Vector3.LEFT]]:
		_plain("putz", Vector3(side[0], HEIGHT_M / 2.0, middle), Vector2(long, HEIGHT_M), side[1], WALL, 4.0)
	_plain("putz", Vector3((LEFT_M + RIGHT_M) / 2.0, HEIGHT_M / 2.0, back), Vector2(RIGHT_M - LEFT_M, HEIGHT_M), Vector3.FORWARD, WALL, 4.0)
	var kit := MeshTools.new()
	_gate(kit, front)
	_roof(kit, front, back)
	_tracks(kit, front, back)
	_furniture(kit, front, back)
	_mesh(kit, _painted())
	_signs(front)
	_lights(front, back)
	surfaces.adopt(self, false)
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(0.05, 0.05, 0.06)
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.93, 0.95, 1.0)
	air.ambient_light_energy = 0.42
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.glow_enabled = true
	air.glow_intensity = 0.35
	_on_layer(self)


## Sichtebene für alles unter node.
static func _on_layer(node: Node) -> void:
	if node is VisualInstance3D and not node is Light3D:
		node.layers = LAYER
	for child in node.get_children():
		_on_layer(child)


## Wagen mit Fahrerstand in die Halle stellen oder wieder zurück.
static func dress(tram_scene: Node3D, inside: bool) -> void:
	for node in tram_scene.find_children("*", "VisualInstance3D", true, false):
		if not node is Light3D:
			node.layers = LAYER if inside else 1


static func _painted() -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.vertex_color_use_as_albedo = true
	made.vertex_color_is_srgb = true
	made.roughness = 0.62
	made.metallic_specular = 0.35
	made.cull_mode = BaseMaterial3D.CULL_DISABLED
	return made


func _mesh(kit: MeshTools, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = kit.build(material)
	add_child(part)
	return part


## Fläche mit Fototextur.
func _plain(texture: String, at: Vector3, size: Vector2, normal: Vector3, tint: Color, every_m: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_texture = Surfaces.texture(texture + "_farbe")
	material.normal_enabled = true
	material.normal_texture = Surfaces.texture(texture + "_relief")
	material.normal_scale = 0.6
	material.albedo_color = tint.lightened(0.25)
	material.roughness = 0.55 if normal == Vector3.UP else 0.85
	material.uv1_scale = Vector3(size.x / every_m, size.y / every_m, 1.0)
	var mesh := PlaneMesh.new() if normal == Vector3.UP else QuadMesh.new()
	mesh.size = size
	mesh.material = material
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	if normal != Vector3.UP:
		part.basis = Basis.looking_at(-normal, Vector3.UP)
	add_child(part)


## Tor aus Lamellen vor dem Wagen, daneben die Stirnwand.
func _gate(kit: MeshTools, front: float) -> void:
	for x: Array in [[LEFT_M, -5.9], [-2.7, -2.1], [2.1, RIGHT_M]]:
		kit.box(Vector3((x[0] + x[1]) / 2.0, HEIGHT_M / 2.0, front), Vector3(x[1] - x[0], HEIGHT_M, 0.24), WALL)
	for centre: float in [0.0, -4.3]:
		var half := 2.1 if centre == 0.0 else 1.6
		kit.box(Vector3(centre, 6.35, front), Vector3(half * 2.0, 2.5, 0.24), WALL)
		for i in 17:
			var shade := 0.94 + 0.06 * (i % 2)
			kit.box(Vector3(centre, 0.16 + 0.30 * i, front + 0.02), Vector3(half * 2.0, 0.285, 0.07), Color(0.55 * shade, 0.60 * shade, 0.64 * shade))
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(centre + side * half, 2.55, front + 0.10), Vector3(0.16, 5.1, 0.16), YELLOW)
			for i in 6:
				kit.box(Vector3(centre + side * half, 0.35 + 0.5 * i, front + 0.184), Vector3(0.162, 0.2, 0.01), Color(0.1, 0.1, 0.1))
	# Tür für Fußgänger links neben den Toren
	kit.box(Vector3(ENTRY_X, 1.07, front + 0.125), Vector3(1.04, 2.14, 0.03), STEEL)
	kit.box(Vector3(ENTRY_X, 1.03, front + 0.145), Vector3(0.92, 2.04, 0.03), Color(0.48, 0.55, 0.52))
	kit.box(Vector3(ENTRY_X + 0.37, 1.02, front + 0.20), Vector3(0.13, 0.025, 0.025), Color(0.16, 0.16, 0.17))
	kit.box(Vector3(ENTRY_X + 0.42, 1.02, front + 0.17), Vector3(0.025, 0.025, 0.06), Color(0.16, 0.16, 0.17))
	kit.box(Vector3(ENTRY_X, 2.42, front + 0.15), Vector3(0.62, 0.22, 0.05), Color(0.05, 0.42, 0.22))


func _roof(kit: MeshTools, front: float, back: float) -> void:
	var wide := RIGHT_M - LEFT_M
	var centre := (LEFT_M + RIGHT_M) / 2.0
	kit.box(Vector3(centre, HEIGHT_M + 0.06, (front + back) / 2.0), Vector3(wide, 0.10, back - front), Color(0.66, 0.68, 0.68))
	var count := maxi(3, roundi((back - front) / 5.0))
	for i in count + 1:
		var z := lerpf(front + 0.3, back - 0.3, float(i) / count)
		# Fachwerkbinder
		for y: float in [HEIGHT_M - 0.12, HEIGHT_M - 0.85]:
			kit.box(Vector3(centre, y, z), Vector3(wide, 0.10, 0.10), STEEL)
		for k in 9:
			var x := lerpf(LEFT_M, RIGHT_M, k / 9.0)
			var next := lerpf(LEFT_M, RIGHT_M, (k + 1) / 9.0)
			kit.rod(Vector3(x, HEIGHT_M - (0.12 if k % 2 == 0 else 0.85), z), Vector3(next, HEIGHT_M - (0.85 if k % 2 == 0 else 0.12), z), 0.03, STEEL)
		for x: float in [LEFT_M + 0.14, RIGHT_M - 0.14]:
			kit.box(Vector3(x, HEIGHT_M / 2.0, z), Vector3(0.24, HEIGHT_M, 0.24), STEEL)
			kit.box(Vector3(x, 0.9, z), Vector3(0.26, 0.5, 0.26), YELLOW)
	# Fahrdraht mit Haltern
	for x: float in [0.0, -4.3]:
		kit.rod(Vector3(x, 5.2, front), Vector3(x, 5.2, back), 0.012, Color(0.42, 0.28, 0.16))
		for i in count:
			var z := lerpf(front + 0.3, back - 0.3, (i + 0.5) / count)
			kit.rod(Vector3(x, 5.22, z), Vector3(x, HEIGHT_M - 0.85, z), 0.014, Color(0.2, 0.2, 0.2))
	# Dacharbeitsstand rechts mit Geländer
	var from := _deck().x
	var to := _deck().y
	var edge: float = _profile.width_m.value / 2.0 + 1.85
	kit.box(Vector3((edge + RIGHT_M) / 2.0, DECK_M - 0.04, (from + to) / 2.0), Vector3(RIGHT_M - edge, 0.08, to - from), Color(0.45, 0.48, 0.50))
	for y: float in [DECK_M + 0.51, DECK_M + 1.01]:
		kit.rod(Vector3(edge, y, from), Vector3(edge, y, to), 0.022, YELLOW)
	for i in 6:
		var z := lerpf(from, to, i / 5.0)
		kit.rod(Vector3(edge, DECK_M - 0.04, z), Vector3(edge, DECK_M + 1.01, z), 0.022, YELLOW)
		kit.rod(Vector3(RIGHT_M - 0.5, 0.0, z), Vector3(RIGHT_M - 0.5, DECK_M - 0.04, z), 0.05, STEEL)
	_stairs(kit, edge)


## Dacharbeitsstand neben dem Stromabnehmer: Anfang (x) und Ende (y) längs der Halle.
func _deck() -> Vector2:
	var from := maxf(_pantograph_m() - 5.0, 2.0 - ROOM_AHEAD_M)
	return Vector2(from, minf(from + DECK_LONG_M, _length + ROOM_BEHIND_M - 1.0))


## Treppe zum Dacharbeitsstand: unterste und oberste Stufe. Sie steht vorn, wenn dort neben Werkbank und Schrank Platz ist, sonst hinten.
func _stair() -> PackedVector3Array:
	var deck := _deck()
	var run := TREADS * TREAD_RUN_M
	var ahead := deck.x - run > -1.8
	return PackedVector3Array([Vector3(STAIR_X, 0.0, deck.x - run if ahead else deck.y + run), Vector3(STAIR_X, DECK_M, deck.x if ahead else deck.y)])


func _stairs(kit: MeshTools, edge: float) -> void:
	var ends := _stair()
	var way := ends[1] - ends[0]
	for i in range(1, TREADS):
		var at := ends[0] + way * (float(i) / TREADS)
		kit.box(at - Vector3(0, 0.015, 0), Vector3(STAIR_WIDE_M, 0.03, TREAD_RUN_M + 0.04), Color(0.45, 0.48, 0.50))
	var slope := Basis(Vector3.RIGHT, atan2(way.y, absf(way.z)) * (-1.0 if way.z > 0.0 else 1.0))
	for side: float in [-1.0, 1.0]:
		var aside := Vector3(side * (STAIR_WIDE_M / 2.0 + 0.025), 0, 0)
		kit.box(ends[0] + way / 2.0 + aside - Vector3(0, 0.06, 0), Vector3(0.05, 0.20, way.length()), STEEL, slope)
		for lift: float in [0.50, 0.95]:
			kit.rod(ends[0] + aside + Vector3(0, lift, 0), ends[1] + aside + Vector3(0, lift, 0), 0.02, YELLOW)
		for share: float in [0.04, 0.5, 1.0]:
			kit.rod(ends[0] + way * share + aside, ends[0] + way * share + aside + Vector3(0, 0.95, 0), 0.02, YELLOW)
	# Geländer an beiden Enden des Stands, an der Treppe bleibt es offen
	for z: float in [_deck().x, _deck().y]:
		var until := STAIR_X - STAIR_WIDE_M / 2.0 if z == ends[1].z else RIGHT_M
		for y: float in [DECK_M + 0.51, DECK_M + 1.01]:
			kit.rod(Vector3(edge, y, z), Vector3(until, y, z), 0.022, YELLOW)


func _pantograph_m() -> float:
	return _profile.pantographs[0].offset_m.value if not _profile.pantographs.is_empty() else _length / 2.0


func _tracks(kit: MeshTools, front: float, back: float) -> void:
	for centre: float in [0.0, -4.3]:
		for side: float in [-1.0, 1.0]:
			var x: float = centre + side * _gauge / 2.0
			kit.box(Vector3(x + side * 0.035, -0.002, (front + back) / 2.0), Vector3(0.07, 0.012, back - front), Color(0.66, 0.66, 0.68))
			kit.box(Vector3(x - side * 0.022, 0.0005, (front + back) / 2.0), Vector3(0.042, 0.002, back - front), Color(0.08, 0.08, 0.08))
		# gelbe Begrenzung
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(centre + side * 1.75, 0.001, (front + back) / 2.0), Vector3(0.09, 0.003, back - front), YELLOW)
	# abgedeckte Grube auf dem Nachbargleis
	for i in int((back - front) / 1.2):
		kit.box(Vector3(-4.3, 0.004, front + 0.8 + 1.2 * i), Vector3(_gauge - 0.16, 0.012, 1.12), Color(0.30, 0.31, 0.32))


func _furniture(kit: MeshTools, front: float, back: float) -> void:
	var x := RIGHT_M - 0.45
	# Werkbank, Schrank, Sandkisten, Schlauchtrommel, Feuerlöscher
	kit.box(Vector3(x, 0.86, front + 3.2), Vector3(0.75, 0.06, 2.4), Color(0.52, 0.38, 0.24))
	for z: float in [front + 2.1, front + 4.3]:
		kit.box(Vector3(x, 0.42, z), Vector3(0.65, 0.84, 0.08), STEEL)
	kit.box(Vector3(x, 1.02, front + 2.6), Vector3(0.22, 0.26, 0.40), RED)
	kit.box(Vector3(x - 0.05, 0.94, front + 3.6), Vector3(0.16, 0.10, 0.30), Color(0.15, 0.30, 0.45))
	kit.box(Vector3(x + 0.05, 1.0, front + 6.0), Vector3(0.6, 2.0, 1.1), Color(0.30, 0.42, 0.40))
	kit.box(Vector3(x - 0.26, 1.0, front + 6.0), Vector3(0.012, 1.86, 0.02), Color(0.12, 0.16, 0.16))
	for i in 3:
		kit.box(Vector3(LEFT_M + 0.8, 0.36, front + 3.0 + 1.5 * i), Vector3(0.9, 0.72, 1.2), Color(0.72, 0.60, 0.32))
		kit.box(Vector3(LEFT_M + 0.8, 0.75, front + 3.0 + 1.5 * i), Vector3(0.96, 0.06, 1.26), Color(0.55, 0.46, 0.26))
	for z: float in [front + 8.0, back - 4.0]:
		kit.rod(Vector3(RIGHT_M - 0.2, 0.75, z), Vector3(RIGHT_M - 0.2, 1.25, z), 0.08, Color(0.75, 0.08, 0.08), 10)
		kit.box(Vector3(RIGHT_M - 0.13, 1.75, z), Vector3(0.012, 0.26, 0.26), Color(0.75, 0.08, 0.08))
	# Lüftungsrohr und Leitungen
	kit.rod(Vector3(LEFT_M + 0.6, HEIGHT_M - 1.3, front), Vector3(LEFT_M + 0.6, HEIGHT_M - 1.3, back), 0.26, Color(0.68, 0.70, 0.71), 12)
	for i in 3:
		kit.rod(Vector3(RIGHT_M - 0.16, 3.6 + 0.12 * i, front), Vector3(RIGHT_M - 0.16, 3.6 + 0.12 * i, back), 0.025, [RED, YELLOW, STEEL][i])


func _signs(front: float) -> void:
	for sign: Array in [["GLEIS 1", Vector3(0, 5.45, front + 0.16), 0.0, 90, Color.WHITE], ["GLEIS 2", Vector3(-4.3, 5.45, front + 0.16), 0.0, 90, Color.WHITE],
			["ABSTELLHALLE · KULISSE, FREI ERFUNDEN", Vector3(RIGHT_M - 0.02, 2.7, 6.0), -90.0, 42, Color("3a3f44")], ["Vor der Ausfahrt: Türschleife, Totmann, Bremsprobe", Vector3(RIGHT_M - 0.02, 2.4, 6.0), -90.0, 30, Color("7a2a24")]]:
		var label := Label3D.new()
		label.text = sign[0]
		label.position = sign[1]
		label.rotation_degrees.y = sign[2]
		label.font_size = sign[3]
		label.pixel_size = 0.004
		label.outline_size = 0
		label.modulate = sign[4]
		label.shaded = true
		add_child(label)


## Leuchten unter dem Dach. Ihr Licht kommt aus zwei gerichteten Lichtern von schräg oben, nicht aus Lampen an jeder Leuchte: Der mobile
## Renderer von Godot 4.8 verwechselt Lampen, sobald der Außenspiegel ein zweites Bild rechnet. Mit offenen Türen flackerte dann die Halle samt
## Pult in jedem zweiten Bild. Gerichtetes Licht trifft das nicht, und es kostet weniger.
func _lights(front: float, back: float) -> void:
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color.WHITE
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.98, 0.92)
	glow.emission_energy_multiplier = 2.6
	var tube := BoxMesh.new()
	tube.size = Vector3(0.14, 0.06, 2.6)
	tube.material = glow
	var count := maxi(3, roundi((back - front) / 9.0))
	for i in count:
		var z := lerpf(front, back, (i + 0.5) / count)
		for x: float in [-2.3, 2.6]:
			var part := MeshInstance3D.new()
			part.mesh = tube
			part.position = Vector3(x, 6.2, z)
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(part)
	for side: float in [-1.0, 1.0]:
		var light := DirectionalLight3D.new()
		light.basis = Basis.looking_at(Vector3(0.6 * side, -1.0, 0.45 * side))      # eines zum Tor, eines zur Rückwand, je eine Seitenwand
		light.light_energy = LIGHT
		light.light_color = Color(1.0, 0.97, 0.90)
		light.layers = LAYER                    # Kameras draußen sehen es nicht
		light.light_cull_mask = LAYER
		light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		light.shadow_enabled = false
		add_child(light)


## Lage eines Kastens oder Drehgestells im geraden Wagen, im Rahmen der Halle.
func body_at(i: int) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0, _bodies[i]))


func bogie_at(i: int) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0, _bogies[i]))


## Weg zu Fuß von einer Stelle zur nächsten, Augenhöhe, im Rahmen der Halle. from leer: von der Tür in der Stirnwand. seat und room sind
## Fahrersitz und Standpunkt im Fahrgastraum. points: der Weg. dark: Zwischen diesen beiden Punkten geht es durch eine Tür, die zu bleibt.
func way(from: StringName, to: StringName, seat: Vector3, room: Vector3) -> Dictionary:
	if [from, to] == [&"interior", &"cab"]:
		# Durch die Tür des Fahrerraums, er beginnt knapp hinter dem Sitz.
		return {"points": PackedVector3Array([room, Vector3(0.1, 2.0, seat.z + 1.3), Vector3(0.05, 2.0, seat.z + 0.45), seat]), "dark": Vector2i(1, 2)}
	var there := _leg(from, seat, room)
	var here := _leg(to, seat, room)
	there.reverse()
	var out := {"points": there + here, "dark": Vector2i(-1, -1)}
	if to in [&"interior", &"cab"]:
		out.dark = Vector2i(there.size(), there.size() + 1)
	elif from in [&"interior", &"cab"]:
		out.dark = Vector2i(there.size() - 2, there.size() - 1)
	return out


## Von der freien Gasse rechts neben dem Wagen bis zur Stelle selbst.
func _leg(place: StringName, seat: Vector3, room: Vector3) -> PackedVector3Array:
	var side: float = _profile.width_m.value / 2.0
	match place:
		&"":
			return PackedVector3Array([Vector3(ENTRY_X + 0.5, EYE_M, 1.7 - ROOM_AHEAD_M), Vector3(ENTRY_X, EYE_M, 0.55 - ROOM_AHEAD_M)])
		&"running-gear":      # hinhocken
			var at := spot(place).origin
			return PackedVector3Array([Vector3(at.x + 0.15, EYE_M, at.z + 0.7 * signf(spot(&"doors").origin.z - at.z + 0.01)), at])
		&"roof":
			var ends := _stair()
			var along := signf(ends[1].z - ends[0].z)
			var at := spot(place).origin
			return PackedVector3Array([ends[0] + Vector3(-0.9, EYE_M, -0.7 * along), ends[0] + Vector3(0, EYE_M, 0), ends[1] + Vector3(0, EYE_M, 0),
				Vector3(STAIR_X - 0.7, DECK_M + EYE_M, ends[1].z + 0.5 * along), Vector3(side + 2.3, DECK_M + EYE_M, at.z), at])
		&"interior", &"cab":
			var door: float = _profile.doors[0].offset_m.value if not _profile.doors.is_empty() else 2.0
			var out := PackedVector3Array([Vector3(side + 0.8, EYE_M, door), Vector3(side - 0.6, 2.0, door)])
			if place == &"cab":
				out.append(seat)
			else:
				out.append_array([Vector3(0.0, 2.0, lerpf(door, room.z, 0.35)), room])
			return out
	return PackedVector3Array([spot(place).origin])


## Wohin der Blick unterwegs schon wandert: Ziel und Anteil.
func interest(place: StringName) -> Array:
	match place:
		&"front":
			return [Vector3(0, 1.6, 0.4), 0.5]
		&"doors", &"running-gear":
			return [spot(place) * Vector3(0, 0, -4.0), 0.3]
	return [Vector3.ZERO, 0.0]


## Standpunkt für eine Stelle des Rundgangs.
func spot(place: StringName) -> Transform3D:
	var side: float = _profile.width_m.value / 2.0
	var door: float = _profile.doors[mini(1, _profile.doors.size() - 1)].offset_m.value if not _profile.doors.is_empty() else 4.0
	var from := Vector3(3.0, 1.75, -4.6)
	var to := Vector3(-0.1, 1.45, 0.6)
	match place:
		&"doors":
			from = Vector3(side + 2.6, 1.7, door - 3.4)
			to = Vector3(side, 1.35, door + 0.9)
		&"running-gear":
			from = Vector3(side + 1.7, 0.5, _bogies[0] - 1.9)
			to = Vector3(side - 0.5, 0.30, _bogies[0] + 0.2)
		&"roof":
			from = Vector3(side + 1.5, 4.95, _pantograph_m() - 4.2)
			to = Vector3(0.0, 3.9, _pantograph_m() + 0.4)
	return Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
