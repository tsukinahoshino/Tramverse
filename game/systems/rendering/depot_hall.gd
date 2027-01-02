extends Node3D
## Halle für das Aufrüsten: Rahmen, Licht, Dachstand, Standpunkte und Wege. Nennt das Stadtpaket einen Betriebshof (depot.json), zeichnet
## depot_original.gd dessen Halle. Sonst steht der Wagen in einer ERFUNDENEN Abstellhalle, ein Schild an der Wand sagt das.
##
## Die Halle steht um den Wagen des Spielers, dort wo die Simulation ihn eingesetzt hat. Wagen und Halle liegen auf einer eigenen
## Sichtebene, die Kamera zeigt nur diese. So bleibt die Stadt draußen, ohne dass etwas ausgeblendet werden muss.
## Der Wagen wird gerade ausgerichtet gezeichnet, auch wenn das Gleis unter ihm einen Bogen hat.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const Original := preload("res://systems/rendering/depot_original.gd")
const Stroll := preload("res://systems/rendering/hall_stroll.gd")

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
## Der Gang neben dem Wagen in den Hallen nach dem Original, ab der Wagenseite.
const AISLE_M := 1.6
## Abstand der Füße vom Rand des Dachstands.
const DECK_RIM_M := 0.25
## Hinter dieser Tiefe beginnt der Gang im Wagen, davor sitzt der Fahrer.
const CAB_BACK_M := 2.3
const GATE_HIGH_M := 2.08
const DOOR_WALL := Color(0.66, 0.67, 0.64)
const DOOR := Color(0.30, 0.40, 0.38)
## Wagen, die zusätzlich in der Halle stehen.
const NEIGHBOURS := 5

## Halle nach dem Original oder null.
var original: Original
## Abgestellte Wagen: {profile, at}, at ist die Wagenspitze im Rahmen der Halle.
var neighbours: Array[Dictionary] = []
## Fahrdraht über der Schiene.
var wire_m := 5.2

var _profile: Dictionary
var _length := 30.0
var _gauge := 1.435
## Weg herein: außen, innen, in Augenhöhe.
var _entry := PackedVector3Array()
## Dachstand: linke und rechte Kante, Höhe, Anfang und Ende längs, Treppe von unten nach oben. beside: Sie steht neben der Lauffläche.
var _edge := 3.0
var _far_edge := RIGHT_M
var _deck_high := DECK_M
var _deck_span := Vector2.ZERO
var _steps := PackedVector3Array()
var _beside := false
var _bodies := PackedFloat64Array()       # Anfang jedes Kastens hinter der Spitze
var _bogies := PackedFloat64Array()
## Eigenes Umgebungslicht: gleichmäßig und ohne Himmel, Nebel und Tageszeit.
var air := Environment.new()
var _leaf: Node3D
var _marks: Dictionary[StringName, MeshInstance3D] = {}
## Möbel der erfundenen Halle von oben (x, z).
var _blocks: Array[Rect2] = []


## plan: depot.json des Stadtpakets, leer ohne. day: 1 am Tag, 0 in der Nacht. others: Profile der Wagen, die daneben stehen dürfen.
func build(profile: Dictionary, gauge_m: float, surfaces: Surfaces, plan := {}, day := 1.0, others: Array[Dictionary] = []) -> void:
	_profile = profile
	_gauge = gauge_m
	_length = profile.length_m.value
	var at := 0.0
	for body: Dictionary in profile.bodies:
		_bodies.append(at)
		at += body.length_m.value
	for bogie: Dictionary in profile.bogies:
		_bogies.append(bogie.offset_m.value)
	air.background_mode = Environment.BG_COLOR
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.93, 0.95, 1.0)
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.glow_enabled = true
	air.glow_intensity = 0.35
	if plan.is_empty():
		_invented(surfaces)
	else:
		_build_original(surfaces, plan, day, others)
	_on_layer(self)


func _build_original(surfaces: Surfaces, plan: Dictionary, day: float, others: Array[Dictionary]) -> void:
	original = Original.new()
	add_child(original)
	original.read(plan, _gauge)
	wire_m = original.wire_m
	original.position = Vector3(-original.own_x, 0.0, -original.nose_m)
	var cars := [[original.own_x, original.nose_m, original.nose_m + _length, _profile.width_m.value]]
	var next := 0
	for place: Array in original.places(_length):
		if others.is_empty() or neighbours.size() >= NEIGHBOURS:
			break
		for k in others.size():          # der nächste, der auf den Platz passt
			var car := others[(next + k) % others.size()]
			if place[1] + car.length_m.value < place[2]:
				next += k + 1
				neighbours.append({"profile": car, "at": Vector3(place[0], 0.0, place[1]) + original.position})
				cars.append([place[0], place[1], place[1] + car.length_m.value, car.width_m.value])
				break
	original.build(surfaces, day, cars)
	_entry = PackedVector3Array()
	for point in original.entry:
		_entry.append(point + original.position + Vector3(0, EYE_M, 0))
	_place_stand()
	var kit := MeshTools.new()
	if original.gallery.is_empty():
		_mobile_stand(kit)
	else:
		_stairs(kit)
	if original.out != Vector3.ZERO:
		_front_door(kit, original.door + original.position - original.out * 0.03, -original.out, false, "Werkstatt" if plan.use == "workshop" else "Abstellhalle")
	_mesh(kit, _painted())
	_lamps(0.34)
	air.background_color = original.sky
	air.ambient_light_energy = original.air_light


## Erfundene Halle für Städte ohne Angaben.
func _invented(surfaces: Surfaces) -> void:
	_entry = PackedVector3Array([Vector3(ENTRY_X, EYE_M, 0.55 - ROOM_AHEAD_M), Vector3(ENTRY_X + 0.5, EYE_M, 1.7 - ROOM_AHEAD_M)])
	_place_stand()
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
	var inward := ((_entry[1] - _entry[0]) * Vector3(1, 0, 1)).normalized()
	_front_door(kit, _entry[0] * Vector3(1, 0, 1) + inward * Stroll.GATE_M, inward, true, "Abstellhalle")
	_mesh(kit, _painted())
	_signs(front)
	_lights(front, back)
	surfaces.adopt(self, false)
	air.background_color = Color(0.05, 0.05, 0.06)
	air.ambient_light_energy = 0.42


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
	var from := _deck_span.x
	var to := _deck_span.y
	kit.box(Vector3((_edge + RIGHT_M) / 2.0, DECK_M - 0.04, (from + to) / 2.0), Vector3(RIGHT_M - _edge, 0.08, to - from), Color(0.45, 0.48, 0.50))
	for y: float in [DECK_M + 0.51, DECK_M + 1.01]:
		kit.rod(Vector3(_edge, y, from), Vector3(_edge, y, to), 0.022, YELLOW)
	for i in 6:
		var z := lerpf(from, to, i / 5.0)
		kit.rod(Vector3(_edge, DECK_M - 0.04, z), Vector3(_edge, DECK_M + 1.01, z), 0.022, YELLOW)
		kit.rod(Vector3(RIGHT_M - 0.5, 0.0, z), Vector3(RIGHT_M - 0.5, DECK_M - 0.04, z), 0.05, STEEL)
	_stairs(kit)
	# Geländer an beiden Enden des Stands, an der Treppe bleibt es offen
	for z: float in [from, to]:
		var until := STAIR_X - STAIR_WIDE_M / 2.0 if z == _steps[1].z else RIGHT_M
		for y: float in [DECK_M + 0.51, DECK_M + 1.01]:
			kit.rod(Vector3(_edge, y, z), Vector3(until, y, z), 0.022, YELLOW)


## Maße des Dachstands und seiner Treppe.
func _place_stand() -> void:
	_edge = _profile.width_m.value / 2.0 + 1.85
	var run := TREADS * TREAD_RUN_M
	var near := _pantograph_m()
	if original == null:
		# Die Treppe steht vorn, wenn dort neben Werkbank und Schrank Platz ist, sonst hinten.
		var from := maxf(near - 5.0, 2.0 - ROOM_AHEAD_M)
		_deck_span = Vector2(from, minf(from + DECK_LONG_M, _length + ROOM_BEHIND_M - 1.0))
		var ahead := from - run > -1.4
		_steps = PackedVector3Array([Vector3(STAIR_X, 0.0, from - run if ahead else _deck_span.y + run), Vector3(STAIR_X, DECK_M, from if ahead else _deck_span.y)])
	elif original.gallery.is_empty():
		_edge += 0.3
		_deck_high = minf(DECK_M, original.clear_m() - 2.2)
		run = roundi(_deck_high / (DECK_M / TREADS)) * TREAD_RUN_M
		_far_edge = _edge + 1.5
		_deck_span = Vector2(near - 6.0, near)
		_beside = true
		_steps = PackedVector3Array([Vector3(_far_edge + 0.44, 0.0, _deck_span.x), Vector3(_far_edge + 0.44, _deck_high, _deck_span.x + run)])
	else:
		_edge = original.gallery[2] - original.own_x
		_far_edge = original.gallery[3] - original.own_x
		_deck_span = Vector2(original.gallery[0], original.gallery[1]) - Vector2.ONE * original.nose_m
		var middle := (_edge + _far_edge) / 2.0
		_steps = PackedVector3Array([Vector3(middle, 0.0, _deck_span.x - run), Vector3(middle, _deck_high, _deck_span.x)])


## Fahrbarer Dachstand neben dem Wagen, angenommen: Lauffläche auf vier Stützen mit Rollen, Treppe an der freien Seite.
func _mobile_stand(kit: MeshTools) -> void:
	const ZINC := Color(0.56, 0.58, 0.60)
	var from := _deck_span.x
	var to := _deck_span.y
	var middle := Vector3((_edge + _far_edge) / 2.0, _deck_high - 0.03, (from + to) / 2.0)
	kit.box(middle, Vector3(_far_edge - _edge, 0.05, to - from), ZINC.darkened(0.22))
	for x: float in [_edge + 0.04, _far_edge - 0.04]:
		kit.box(Vector3(x, _deck_high - 0.12, middle.z), Vector3(0.07, 0.16, to - from), ZINC)
		kit.box(Vector3(x, 0.30, middle.z), Vector3(0.06, 0.06, to - from), ZINC)
		for z: float in [from + 0.08, to - 0.08]:
			kit.box(Vector3(x, _deck_high / 2.0 + 0.08, z), Vector3(0.07, _deck_high - 0.16, 0.07), ZINC)
			kit.rod(Vector3(x - 0.03, 0.08, z), Vector3(x + 0.03, 0.08, z), 0.08, Color(0.10, 0.10, 0.11), 10)
		kit.rod(Vector3(x, 0.32, from + 0.1), Vector3(x, _deck_high - 0.2, middle.z), 0.02, ZINC)
		kit.rod(Vector3(x, 0.32, to - 0.1), Vector3(x, _deck_high - 0.2, middle.z), 0.02, ZINC)
	for z: float in [from + 0.08, to - 0.08]:
		kit.box(Vector3(middle.x, 0.30, z), Vector3(_far_edge - _edge, 0.06, 0.06), ZINC)
	# Geländer rundum, offen bleibt es nur oben an der Treppe
	var gate := [_steps[1].z - 0.05, _steps[1].z + 0.85]
	for y: float in [0.51, 1.01]:
		kit.rod(Vector3(_edge + 0.04, _deck_high + y, from), Vector3(_edge + 0.04, _deck_high + y, to), 0.02, YELLOW)
		kit.rod(Vector3(_far_edge - 0.04, _deck_high + y, from), Vector3(_far_edge - 0.04, _deck_high + y, gate[0]), 0.02, YELLOW)
		kit.rod(Vector3(_far_edge - 0.04, _deck_high + y, gate[1]), Vector3(_far_edge - 0.04, _deck_high + y, to), 0.02, YELLOW)
		for z: float in [from, to]:
			kit.rod(Vector3(_edge + 0.04, _deck_high + y, z), Vector3(_far_edge - 0.04, _deck_high + y, z), 0.02, YELLOW)
	for x: float in [_edge + 0.04, _far_edge - 0.04]:
		for z: float in [from, gate[0], gate[1], to]:
			kit.rod(Vector3(x, _deck_high, z), Vector3(x, _deck_high + 1.01, z), 0.02, YELLOW)
	# Absatz zwischen Treppe und Lauffläche
	kit.box(Vector3(_far_edge + 0.44, _deck_high - 0.03, _steps[1].z + 0.42), Vector3(0.84, 0.05, 0.86), ZINC.darkened(0.22))
	for z: float in [_steps[1].z + 0.04, _steps[1].z + 0.82]:
		kit.box(Vector3(_far_edge + 0.84, _deck_high / 2.0, z), Vector3(0.06, _deck_high, 0.06), ZINC)
	for y: float in [0.51, 1.01]:
		kit.rod(Vector3(_far_edge + 0.84, _deck_high + y, _steps[1].z), Vector3(_far_edge + 0.84, _deck_high + y, _steps[1].z + 0.84), 0.02, YELLOW)
		kit.rod(Vector3(_far_edge, _deck_high + y, _steps[1].z + 0.84), Vector3(_far_edge + 0.84, _deck_high + y, _steps[1].z + 0.84), 0.02, YELLOW)
	_stairs(kit)


func _stairs(kit: MeshTools) -> void:
	var way := _steps[1] - _steps[0]
	var treads := roundi(way.y / (DECK_M / TREADS))
	for i in range(1, treads):
		var at := _steps[0] + way * (float(i) / treads)
		kit.box(at - Vector3(0, 0.015, 0), Vector3(STAIR_WIDE_M, 0.03, TREAD_RUN_M + 0.04), Color(0.45, 0.48, 0.50))
	var slope := Basis(Vector3.RIGHT, atan2(way.y, absf(way.z)) * (-1.0 if way.z > 0.0 else 1.0))
	for side: float in [-1.0, 1.0]:
		var aside := Vector3(side * (STAIR_WIDE_M / 2.0 + 0.025), 0, 0)
		kit.box(_steps[0] + way / 2.0 + aside - Vector3(0, 0.06, 0), Vector3(0.05, 0.20, way.length()), STEEL, slope)
		for lift: float in [0.50, 0.95]:
			kit.rod(_steps[0] + aside + Vector3(0, lift, 0), _steps[1] + aside + Vector3(0, lift, 0), 0.02, YELLOW)
		for share: float in [0.04, 0.5, 1.0]:
			kit.rod(_steps[0] + way * share + aside, _steps[0] + way * share + aside + Vector3(0, 0.95, 0), 0.02, YELLOW)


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
	_blocks = [Rect2(RIGHT_M - 0.85, front + 1.9, 0.85, 2.6), Rect2(RIGHT_M - 0.75, front + 5.4, 0.75, 1.2), Rect2(LEFT_M + 0.3, front + 2.3, 1.0, 4.4)]
	for i in 6:          # Stützen des Dachstands
		_blocks.append(Rect2(RIGHT_M - 0.55, lerpf(_deck_span.x, _deck_span.y, i / 5.0) - 0.05, 0.1, 0.1))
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
	_lamps(LIGHT)


## Die beiden gerichteten Lichter.
func _lamps(energy: float) -> void:
	for side: float in [-1.0, 1.0]:
		var light := DirectionalLight3D.new()
		light.basis = Basis.looking_at(Vector3(0.6 * side, -1.0, 0.45 * side))      # eines zum Tor, eines zur Rückwand, je eine Seitenwand
		light.light_energy = energy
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


## Fußgänger für diese Halle, er steht am Eingang. floors: Bodenhöhen im Gang des Wagens, siehe hall_stroll.gd. stuck: Tür, die klemmt, -1 ohne.
func stroller(floors: PackedFloat32Array, stuck := -1) -> Stroll:
	var out := Stroll.new()
	var unit := _length / float(_profile.get("coupling", {}).get("count", 1))
	out.car_half_m = _profile.width_m.value / 2.0
	out.floors = floors
	out.bogies = _bogies
	for i: int in _profile.doors.size():
		var door: Dictionary = _profile.doors[i]
		out.doors.append({"z": door.offset_m.value, "half": door.width_m.value / 2.0, "side": 1.0 if door.side == "right" else -1.0, "open": 0.0, "wanted": 0.0,
			"limit": 0.45 if i == stuck else 1.0, "used": false})
	# Der Gang beginnt hinter dem Fahrerraum und endet vor dem Heck oder dem zweiten Fahrerraum. In einem Zug bleibt es beim vorderen Wagen.
	# Liegt die erste Tür weit vorn, reicht er bis in ihren Türraum.
	var start := CAB_BACK_M
	for door in out.doors:
		start = minf(start, door.z + door.half - 0.25)
	out.aisle = Vector2(start, unit - (CAB_BACK_M if _profile.cabs.size() > 1 else 1.5))
	out.stairs = _steps
	out.stair_half_m = STAIR_WIDE_M / 2.0
	out.deck_m = _deck_high
	var platform := Rect2(_edge, _deck_span.x, _far_edge - _edge, _deck_span.y - _deck_span.x)
	out.decks.append(platform.grow(-DECK_RIM_M))
	var stair := Rect2(_steps[0].x - STAIR_WIDE_M / 2.0 - 0.05, minf(_steps[0].z, _steps[1].z), STAIR_WIDE_M + 0.1, absf(_steps[1].z - _steps[0].z))
	out.blocks.append(stair)
	if _beside:
		# Absatz am Ende der Treppe, von dort geht es durch die Lücke im Geländer auf die Lauffläche
		out.decks.append(Rect2(_far_edge - DECK_RIM_M - 0.05, _steps[1].z, 0.84 + 0.05, 0.62))
		out.blocks.append_array([platform, Rect2(_far_edge, _steps[1].z, 0.84, 0.86)])
	out.entry = _entry
	if original == null:
		out.span = Vector2(LEFT_M, RIGHT_M)
		out.front = Vector2(-ROOM_AHEAD_M, 0.0)
		out.back = Vector2(_length + ROOM_BEHIND_M, 0.0)
		out.blocks.append(Rect2(-out.car_half_m, 0.0, out.car_half_m * 2.0, _length))
		out.blocks.append_array(_blocks)
	else:
		var open := original.out == Vector3.ZERO
		var into := original.position
		var lean := original.lean()
		var room := Vector3(3.2, 1.6, 17.0) if open else Vector3.ZERO       # unter dem offenen Dach geht es ein Stück hinaus
		out.span = Vector2(into.x - room.x, into.x + original.width + room.y)
		out.front = Vector2(into.z - lean * into.x - room.z, lean)
		out.back = Vector2(into.z - lean * into.x + original.length + room.y, lean)
		for solid in original.solids:
			if solid.position.y < 1.4 and solid.end.y > 0.3:
				out.blocks.append(Rect2(solid.position.x + into.x, solid.position.z + into.z, solid.size.x, solid.size.z))
	if original and original.out != Vector3.ZERO:
		# Der Hof vor der Tür: zehn Meter zu beiden Seiten, vierzehn hinaus
		var door := original.door + original.position
		out.door_at = Vector2(door.x, door.z)
		out.yard_out = Vector2(original.out.x, original.out.z)
		var across := out.yard_out.orthogonal() * 10.0
		out.yard = Rect2(out.door_at - across, Vector2.ZERO).expand(out.door_at + across).expand(out.door_at - across + out.yard_out * 14.0).expand(out.door_at + across + out.yard_out * 14.0)
	out.has_gate = _leaf != null
	out.start()
	return out


## Tür bei at mit Blick dir hinein. walled: mit eigener Wand darum, nur von außen zu sehen. Die Hallen nach dem Original haben ihre eigene.
func _front_door(kit: MeshTools, at: Vector3, dir: Vector3, walled: bool, title: String) -> void:
	var right := dir.cross(Vector3.UP)
	var half := Stroll.GATE_HALF_M
	var wall := func(x0: float, x1: float, y0: float, y1: float) -> void:
		kit.quad(at + right * x0 + Vector3.UP * y0, at + right * x1 + Vector3.UP * y0, at + right * x1 + Vector3.UP * y1, at + right * x0 + Vector3.UP * y1, -dir, DOOR_WALL)
	if walled:
		wall.call(-9.0, -half, 0.0, 9.0)
		wall.call(half, 9.0, 0.0, 9.0)
		wall.call(-half, half, GATE_HIGH_M, 9.0)
	var turn := Basis(right, Vector3.UP, -dir)
	for side: float in [-1.0, 1.0]:
		kit.box(at + right * side * (half + 0.035) + Vector3.UP * (GATE_HIGH_M + 0.07) / 2.0, Vector3(0.07, GATE_HIGH_M + 0.07, 0.10), STEEL, turn)
	kit.box(at + Vector3.UP * (GATE_HIGH_M + 0.035), Vector3(half * 2.0 + 0.14, 0.07, 0.10), STEEL, turn)
	_leaf = Node3D.new()
	_leaf.transform = Transform3D(turn, at - right * half)
	add_child(_leaf)
	var door := MeshTools.new()
	door.box(Vector3(half, GATE_HIGH_M / 2.0, 0.0), Vector3(half * 2.0 - 0.01, GATE_HIGH_M - 0.01, 0.045), DOOR)
	door.box(Vector3(half, 0.14, 0.026), Vector3(half * 2.0 - 0.10, 0.24, 0.006), Color(0.62, 0.64, 0.66))
	for face: float in [-1.0, 1.0]:
		door.rod(Vector3(half * 2.0 - 0.10, 1.05, 0.02 * face), Vector3(half * 2.0 - 0.10, 1.05, 0.075 * face), 0.011, STEEL)
		door.rod(Vector3(half * 2.0 - 0.10, 1.05, 0.07 * face), Vector3(half * 2.0 - 0.24, 1.05, 0.07 * face), 0.011, STEEL)
	var made := MeshInstance3D.new()
	made.mesh = door.build(_painted())
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaf.add_child(made)
	var sign := Label3D.new()
	sign.text = "%s\nZutritt nur für Personal" % title
	sign.font_size = 40
	sign.pixel_size = 0.0016
	sign.outline_size = 0
	sign.modulate = Color(0.12, 0.14, 0.16)
	sign.double_sided = false
	sign.transform = Transform3D(turn, at + Vector3.UP * 1.62 - dir * 0.03)
	_leaf.add_child(sign)
	sign.transform = _leaf.transform.affine_inverse() * sign.transform


## Stellung der Hallentür, 0 zu bis 1 offen. Ist der Fahrer drinnen, verschwindet sie.
func swing(open: float, passed: bool) -> void:
	if _leaf:
		_leaf.visible = not passed
		(_leaf.get_child(0) as Node3D).rotation.y = deg_to_rad(100.0) * smoothstep(0.0, 1.0, open)
		(_leaf.get_child(1) as Node3D).visible = open < 0.02


## Ring am Boden, wo eine Stelle des Rundgangs zu prüfen ist.
func mark(place: StringName, shown: bool) -> void:
	if not _marks.has(place):
		var kit := MeshTools.new()
		for i in 28:
			var a := TAU * i / 28.0
			var b := TAU * (i + 0.72) / 28.0
			var point := func(angle: float, far: float) -> Vector3: return Vector3(cos(angle) * far, 0, sin(angle) * far)
			kit.quad(point.call(a, 0.46), point.call(b, 0.46), point.call(b, 0.56), point.call(a, 0.56), Vector3.UP, Color(1.0, 0.72, 0.16))
		var ring := MeshInstance3D.new()
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.vertex_color_use_as_albedo = true
		glow.cull_mode = BaseMaterial3D.CULL_DISABLED
		ring.mesh = kit.build(glow)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = _mark_at(place) + Vector3(0, 0.03, 0)
		add_child(ring)
		_on_layer(ring)
		_marks[place] = ring
	(_marks[place] as Node3D).visible = shown


func _mark_at(place: StringName) -> Vector3:
	var side: float = _profile.width_m.value / 2.0
	match place:
		&"front":
			return Vector3(0.0, 0.0, -2.4)
		&"doors":
			return Vector3(side + 1.0, 0.0, _door_m(1))
		&"running-gear":
			return Vector3(side + 1.0, 0.0, _bogies[0])
		&"roof":
			return _steps[0] - Vector3(0, 0, 0.7 * signf(_steps[1].z - _steps[0].z))
	return Vector3(side + 1.0, 0.0, _door_m(0))


## Lage der Tür mit dieser Nummer auf der rechten Seite, sonst der letzten davor.
func _door_m(number: int) -> float:
	var at := 2.5
	for door: Dictionary in _profile.doors:
		if door.side == "right" and number >= 0:
			at = door.offset_m.value
			number -= 1
	return at


## Standpunkt für eine Stelle des Rundgangs.
func spot(place: StringName) -> Transform3D:
	var side: float = _profile.width_m.value / 2.0
	var door: float = _profile.doors[mini(1, _profile.doors.size() - 1)].offset_m.value if not _profile.doors.is_empty() else 4.0
	var from := Vector3(3.0, 1.75, -4.6)
	var to := Vector3(-0.1, 1.45, 0.6)
	match place:
		&"doors":
			from = Vector3(side + (2.6 if original == null else AISLE_M), 1.7, door - 3.4)
			to = Vector3(side, 1.35, door + 0.9)
		&"running-gear":
			from = Vector3(side + 1.7, 0.5, _bogies[0] - 1.9)
			to = Vector3(side - 0.5, 0.30, _bogies[0] + 0.2)
		&"roof":
			from = Vector3(side + 1.5 if original == null else _edge + 0.15, _deck_high + 1.66, _pantograph_m() - 4.2)
			to = Vector3(0.0, 3.9 if original == null else 3.7, _pantograph_m() + 0.4)
	return Transform3D(Basis.IDENTITY, from).looking_at(to, Vector3.UP)
