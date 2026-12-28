extends RefCounted
## Signalmasten und Leuchtfelder. Belegte Standorte (original) stehen ohne Zusatz. Unbestätigte (unconfirmed) und
## erfundene (fictional) tragen aus der Nähe einen Hinweis. Ohne Angabe zum Standort gibt es keinen Mast, gesichert wird
## trotzdem.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const NOTES := {"unconfirmed": "laut OSM, unbestätigt", "fictional": "frei erfunden"}
const GLYPHS := {"bar_horizontal": 1, "bar_vertical": 2, "bar_right": 3, "bar_left": 4, "dot": 5, "triangle_down": 6, "letter_t": 7, "letter_a": 17,
	"lamp_white": 8, "ring": 9, "lamp_red": 10, "lamp_green": 11, "chevron_up": 12, "chevron_right": 13, "chevron_left": 14, "chevron_down": 15,
	"lamps_green_over_yellow": 16, "lamps_yellow_rising": 16, "lamps_green_rising": 16, "lamps_green_yellow_rising": 16,
	"chevron_up_bar": 112, "chevron_right_bar": 113, "chevron_left_bar": 114, "chevron_down_bar": 115,
	"lamp_red_blinking": 10, "lamp_white_blinking": 8}
const HOUSING := Color(0.04, 0.04, 0.045, 0.0)
const POLE := Color(0.33, 0.35, 0.37, 0.0)
const HEAD_M := 0.34
const WIRE_M := 5.5
const ALUMINIUM := Color(0.66, 0.67, 0.68, 0.0)
const CONCRETE := Color(0.58, 0.565, 0.535, 0.0)
const SIGN_BLUE := Color(0.03, 0.17, 0.52, 0.0)
const SIGN_YELLOW := Color(0.96, 0.70, 0.04, 0.0)
const SIGN_WHITE := Color(0.90, 0.90, 0.88, 0.0)
const SIGN_BLACK := Color(0.05, 0.05, 0.055, 0.0)
## So weit rechts neben dem Fahrdraht hängt ein Signal über dem Gleis, damit der Draht seine Leuchten nicht verdeckt. Annahme.
const BESIDE_WIRE_M := 0.45
const SIGN_RED := Color(0.66, 0.05, 0.04, 0.0)
const SIGN_GREEN := Color(0.02, 0.36, 0.14, 0.0)
## Bild der Tafel laut Signalkatalog -> [Breite, Höhe, Grund, Rand oder null, Schriftfarbe, Aufschrift oder leer für die Kennziffer].
## Farben und Bilder nach BOStrab Anlage 4, die Maße sind angenommen.
const PLATES := {"sign_yellow_value": [0.30, 0.36, SIGN_YELLOW, null, Color.BLACK, ""], "sign_white_e": [0.30, 0.36, SIGN_WHITE, null, Color.BLACK, "E"],
	"sign_framed_value": [0.30, 0.36, SIGN_WHITE, SIGN_BLACK, Color.BLACK, ""], "sign_framed_h": [0.30, 0.36, SIGN_WHITE, SIGN_BLACK, Color.BLACK, "H"],
	"sign_blue_s": [0.30, 0.30, SIGN_BLUE, null, Color.WHITE, "S"], "sign_blue_w": [0.30, 0.30, SIGN_BLUE, null, Color.WHITE, "W"],
	"sign_blue_t": [0.30, 0.30, SIGN_BLUE, null, Color.WHITE, "T"], "chevron_down_bar": [0.30, 0.30, SIGN_BLACK, null, Color.WHITE, ""],
	"sign_give_way": [0.34, 0.34, SIGN_YELLOW, SIGN_RED, Color.BLACK, ""], "sign_priority_tram": [0.34, 0.34, SIGN_YELLOW, SIGN_GREEN, Color.BLACK, ""],
	"sign_diamonds": [0.20, 0.72, SIGN_BLACK, null, Color.WHITE, ""], "sign_triangle_value": [0.0, 0.0, SIGN_YELLOW, null, Color.BLACK, ""]}

var _faces := {}          # "Signal/Kopf" -> [Material, angezeigter Begriff]
var _types := {}          # Begriff -> [glyph, form, effect]
var count := 0


func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D, surfaces: Surfaces) -> void:
	for row in city.rows("SELECT code, glyph, form, effect FROM signal_type"):
		_types[row.code] = [row.glyph if row.glyph != null else "", row.form, row.effect]
	var heads := {}
	for row in city.rows("SELECT signal_id, head_id, code, is_initial FROM signal_aspect ORDER BY signal_id, head_id, seq"):
		var list: Dictionary = heads.get_or_add(row.signal_id, {})
		if not list.has(row.head_id) or row.is_initial == 1:
			list[row.head_id] = row.code
	var housing := surfaces.shader("furniture")
	var noted: Array[Vector3] = []
	# Oberkante aller Signale einer Stelle: Der Hinweis steht über dem höchsten und verdeckt keins.
	var tops := {}
	for row in city.rows("SELECT segment_id, at_m, applies_to, side, height_m, id FROM signal"):
		var spot_key := [row.segment_id, row.at_m, row.applies_to]
		var base: float = (4.6 if row.side == "above" else 2.5) if row.height_m == null else row.height_m
		tops[spot_key] = maxf(tops.get(spot_key, 0.0), base + HEAD_M * heads.get(row.id, {}).size())
	for row in city.rows("SELECT id, segment_id, at_m, applies_to, mount, side, offset_m, height_m, value_kmh, position_claim FROM signal ORDER BY height_m DESC, id"):
		var spot := track.sample(PackedFloat64Array([track.segment_index(row.segment_id), row.at_m]))
		var a := deg_to_rad(spot[3]) + (0.0 if row.applies_to == "forward" else PI)
		var travel := Vector2(sin(a), cos(a))
		var right := Vector2(travel.y, -travel.x)
		var offset: float = 2.2 if row.offset_m == null else row.offset_m
		var sideways := BESIDE_WIRE_M if row.side == "above" else (offset if row.side == "right" else -offset)
		var at := Vector2(spot[0], spot[1]) + right * sideways
		var height: float = (4.6 if row.side == "above" else 2.5) if row.height_m == null else row.height_m
		var foot := map.to_world(at.x, at.y, spot[2])
		# +z des Signals zeigt dem ankommenden Fahrer entgegen.
		var toward := Vector3(-travel.x, 0, travel.y)
		var basis := Basis(Vector3.UP.cross(toward), Vector3.UP, toward)
		var node := Node3D.new()
		# Über dem Gleis hängt das Signal knapp vor dem Ausleger, nicht in ihm.
		node.transform = Transform3D(basis, foot + (toward * 0.13 if row.side == "above" else Vector3.ZERO))
		world.add_child(node)
		var codes: Dictionary = heads.get(row.id, {})
		var names := codes.keys()
		names.sort()
		var kit := MeshTools.new()
		if row.side == "above":
			for side: float in [-0.09, 0.09]:
				kit.rod(Vector3(side, height - 0.10, -0.03), Vector3(side * 0.3 - BESIDE_WIRE_M, WIRE_M + 0.02, -0.13), 0.007, POLE, 5)      # Klemme am Fahrdraht
				kit.rod(Vector3(side, height + 0.10, -0.03), Vector3(side, height + HEAD_M * (names.size() - 0.5) + 0.12, -0.10), 0.008, POLE, 5)
		else:
			_pole(kit, height + HEAD_M * names.size())
		var part := MeshInstance3D.new()
		var y := height + HEAD_M * (names.size() - 0.5)
		for head: String in names:
			var code: String = codes[head]
			var type: Array = _types.get(code, ["", "light", ""])
			var centre := Vector3(0, y, 0)
			y -= HEAD_M
			if type[1] == "board" or (type[0] as String).begins_with("number"):
				_board(node, kit, centre, code, type, row.value_kmh)
				continue
			_lamp(kit, centre, row.side != "above")
			var face := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(0.205, 0.205)
			var material := ShaderMaterial.new()
			material.shader = load("res://systems/rendering/shaders/glyph.gdshader")
			quad.material = material
			face.mesh = quad
			face.position = centre + Vector3(0, 0, 0.002)
			face.visibility_range_end = 350.0
			node.add_child(face)
			var key := "%s/%s" % [row.id, head]
			_faces[StringName(key)] = [material, ""]
			_show(StringName(key), code)
		part.mesh = kit.build(housing)
		part.visibility_range_end = 450.0
		node.add_child(part)
		# Zwei Signale am selben Mast teilen sich den Hinweis über dem oberen.
		if NOTES.has(row.position_claim) and not noted.any(func(p: Vector3) -> bool: return p.distance_to(foot) < 1.0):
			noted.append(foot)
			var note := Label3D.new()
			note.text = NOTES[row.position_claim]
			note.font_size = 40
			note.pixel_size = 0.0028
			note.modulate = Color(1.0, 0.85, 0.9)
			note.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			note.position = Vector3(0, tops[[row.segment_id, row.at_m, row.applies_to]] + 0.2, 0)
			note.visibility_range_end = 22.0
			node.add_child(note)
		count += 1


## Signalmast mit Betonfuß und Kappe. Das Rohr steht hinter den Signalen.
func _pole(kit: MeshTools, top: float) -> void:
	var at := Vector3(0, 0, -0.20)
	kit.turned(at - Vector3(0, 0.3, 0), at + Vector3.UP, PackedVector2Array([Vector2(0, 0.19), Vector2(0.33, 0.19), Vector2(0.35, 0.17), Vector2(0.35, 0.0)]), CONCRETE, 14)
	kit.turned(at, at + Vector3.UP, PackedVector2Array([Vector2(0.04, 0.0), Vector2(0.04, 0.12), Vector2(0.055, 0.12), Vector2(0.055, 0.072), Vector2(0.14, 0.055), Vector2(0.14, 0.051), Vector2(top, 0.051), Vector2(top + 0.02, 0.034), Vector2(top + 0.025, 0.0)]), POLE, 12)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		kit.rod(at + Vector3(corner.x * 0.074, 0.05, corner.y * 0.074), at + Vector3(corner.x * 0.074, 0.085, corner.y * 0.074), 0.011, POLE, 6)


## Leuchtfeld: Gehäuse, Linsenring und Schute, die oben weiter vorsteht als an den Seiten.
func _lamp(kit: MeshTools, centre: Vector3, on_mast: bool) -> void:
	kit.box(centre + Vector3(0, 0, -0.085), Vector3(0.29, HEAD_M - 0.012, 0.15), HOUSING)
	kit.box(centre + Vector3(0, 0, -0.006), Vector3(0.305, HEAD_M - 0.004, 0.012), HOUSING)
	kit.turned(centre + Vector3(0, 0, 0.001), centre + Vector3(0, 0, 1), PackedVector2Array([Vector2(0, 0.125), Vector2(0.010, 0.125), Vector2(0.010, 0.108), Vector2(0.0, 0.108)]), HOUSING, 20)
	var steps := 14
	for i in steps:
		var edge: Array[Vector3] = []
		for k: int in [i, i + 1]:
			var a := deg_to_rad(-25.0 + 230.0 * k / steps)
			var out := Vector3(cos(a), sin(a), 0) * 0.115
			var reach := 0.045 + 0.125 * maxf(0.0, sin(a))
			edge.append_array([centre + out, centre + out + Vector3(0, 0, reach)])
		var normal := ((edge[0] + edge[2]) / 2.0 - centre).normalized()
		kit.quad(edge[0], edge[1], edge[3], edge[2], normal, HOUSING)
		kit.quad(edge[0], edge[1], edge[3], edge[2], -normal, HOUSING)
	if on_mast:
		kit.box(centre + Vector3(0, 0, -0.185), Vector3(0.05, 0.045, 0.07), POLE)


## Tafeln und Kennziffern. Die Kennziffer nennt das Tempo durch zehn, bei 15 oder 25 km/h die volle Zahl.
func _board(node: Node3D, kit: MeshTools, centre: Vector3, code: String, type: Array, value: Variant) -> void:
	var glyph: String = type[0]
	var lit := glyph.begins_with("number")
	var plate: Array = PLATES.get(glyph, [0.32, 0.32, HOUSING if lit else SIGN_WHITE, null, Color.WHITE if lit else Color.BLACK, ""])
	var size := Vector2(plate[0], plate[1])
	var front := centre + Vector3(0, 0, 0.002)
	kit.box(centre + Vector3(0, 0, -0.185), Vector3(0.05, 0.10, 0.05), POLE)
	var digits := ""
	if value != null:
		digits = str(int(value / 10.0)) if int(value) % 10 == 0 else str(int(value))
	var text: String = plate[5] if plate[5] != "" else digits if digits != "" else code
	if glyph == "sign_triangle_value":      # Dreieck auf der Spitze
		var points: Array[Vector3] = [Vector3(-0.227, 0.131, 0), Vector3(0.227, 0.131, 0), Vector3(0, -0.262, 0)]
		for layer: Array in [[1.03, 0.0, ALUMINIUM, Vector3.BACK], [1.0, 0.003, SIGN_YELLOW, Vector3.BACK], [1.03, -0.004, ALUMINIUM, Vector3.FORWARD]]:
			kit.triangle(centre + points[0] * layer[0] + Vector3(0, 0, layer[1]), centre + points[1] * layer[0] + Vector3(0, 0, layer[1]), centre + points[2] * layer[0] + Vector3(0, 0, layer[1]), layer[3], layer[2])
		front += Vector3(0, 0.035, 0.003)
	else:
		kit.box(centre + Vector3(0, 0, -0.005), Vector3(size.x + 0.008, size.y + 0.008, 0.008), ALUMINIUM)
		kit.box(centre + Vector3(0, 0, 0.0005), Vector3(size.x, size.y, 0.004), plate[2] if plate[3] == null else plate[3])
		if plate[3] != null:
			kit.box(centre + Vector3(0, 0, 0.0025), Vector3(size.x - 0.045, size.y - 0.045, 0.004), plate[2])
			front.z += 0.003
	match glyph:
		"chevron_down_bar":      # Winkel mit der Spitze nach unten, darüber der Balken
			_stroke(kit, front, Vector2(-0.095, 0.075), Vector2(0.095, 0.075))
			_stroke(kit, front, Vector2(-0.092, 0.020), Vector2(0.006, -0.086))
			_stroke(kit, front, Vector2(0.092, 0.020), Vector2(-0.006, -0.086))
			return
		"sign_give_way":         # rot umrandetes Dreieck auf der Spitze
			var top := front.z + 0.001
			for layer: Array in [[1.0, 0.0, SIGN_RED], [0.6, 0.001, SIGN_YELLOW]]:
				var scale: float = layer[0]
				kit.triangle(centre + Vector3(-0.11 * scale, 0.065 * scale, top + layer[1]), centre + Vector3(0.11 * scale, 0.065 * scale, top + layer[1]), centre + Vector3(0, -0.125 * scale, top + layer[1]), Vector3.BACK, layer[2])
			return
		"sign_priority_tram":    # grünes Quadrat auf der Spitze, davor ein Wagen
			var at := front + Vector3(0, 0, 0.001)
			kit.quad(at + Vector3(-0.115, 0, 0), at + Vector3(0, -0.115, 0), at + Vector3(0.115, 0, 0), at + Vector3(0, 0.115, 0), Vector3.BACK, SIGN_GREEN)
			kit.box(centre + Vector3(0, -0.005, at.z + 0.001), Vector3(0.085, 0.075, 0.002), SIGN_BLACK)
			_stroke(kit, front + Vector3(0, 0, 0.003), Vector2(-0.030, 0.050), Vector2(0.030, 0.050), 0.010)
			return
		"sign_blue_t":
			_stroke(kit, front, Vector2(-0.09, 0.075), Vector2(0.09, 0.075), 0.040)
			_stroke(kit, front, Vector2(0, 0.075), Vector2(0, -0.10), 0.040)
			return
		"sign_diamonds":
			for i in 4:
				var at := front + Vector3(0, 0.255 - 0.17 * i, 0.001)
				kit.quad(at + Vector3(-0.062, 0, 0), at + Vector3(0, -0.075, 0), at + Vector3(0.062, 0, 0), at + Vector3(0, 0.075, 0), Vector3.BACK, SIGN_WHITE)
			return
	var label := Label3D.new()
	label.text = text
	label.font_size = 96 if text.length() == 1 else 68 if text.length() == 2 else 44
	label.pixel_size = 0.0027
	label.modulate = Color(1.0, 0.78, 0.2) if type[0] == "number_yellow" else plate[4]
	label.outline_size = 0
	label.position = front + Vector3(0, 0, 0.002)
	label.visibility_range_end = 200.0
	node.add_child(label)


## Weißer Strich auf einer Tafel.
func _stroke(kit: MeshTools, front: Vector3, a: Vector2, b: Vector2, thick := 0.030) -> void:
	var across := (b - a).normalized().orthogonal() * thick / 2.0
	var corners: Array[Vector3] = []
	for point: Vector2 in [a + across, a - across, b - across, b + across]:
		corners.append(front + Vector3(point.x, point.y, 0.002))
	kit.quad(corners[0], corners[1], corners[2], corners[3], Vector3.BACK, SIGN_WHITE)


func _show(key: StringName, code: String) -> void:
	var entry: Array = _faces[key]
	if entry[1] == code:
		return
	entry[1] = code
	var type: Array = _types.get(code, ["", "light", ""])
	var material: ShaderMaterial = entry[0]
	material.set_shader_parameter("glyph", GLYPHS.get(type[0], 0))
	material.set_shader_parameter("blink", (type[0] as String).ends_with("blinking"))


func update(aspects: Dictionary[StringName, String]) -> void:
	for key: StringName in _faces:
		if aspects.has(key):
			_show(key, aspects[key])


func aspect(key: StringName) -> String:
	return _faces[key][1] if _faces.has(key) else ""
