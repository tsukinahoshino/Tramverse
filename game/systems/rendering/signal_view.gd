extends RefCounted
## Signalmasten und Leuchtfelder. Belegte Standorte (original) stehen ohne Zusatz. Unbestätigte (unconfirmed) und
## erfundene (fictional) tragen aus der Nähe einen Hinweis. Ohne Angabe zum Standort gibt es keinen Mast, gesichert wird
## trotzdem.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const NOTES := {"unconfirmed": "laut OSM, unbestätigt", "fictional": "frei erfunden"}
const GLYPHS := {"bar_horizontal": 1, "bar_vertical": 2, "bar_right": 3, "bar_left": 4, "dot": 5, "triangle_down": 6, "letter_t": 7,
	"lamp_white": 8, "ring": 9, "lamp_red": 10, "lamp_green": 11, "chevron_up": 12, "chevron_right": 13, "chevron_left": 14, "chevron_down": 15,
	"lamps_green_over_yellow": 16, "lamps_yellow_rising": 16, "lamps_green_rising": 16, "lamps_green_yellow_rising": 16,
	"chevron_up_bar": 112, "chevron_right_bar": 113, "chevron_left_bar": 114, "chevron_down_bar": 115,
	"lamp_red_blinking": 10, "lamp_white_blinking": 8}
const HOUSING := Color(0.04, 0.04, 0.045, 0.0)
const POLE := Color(0.33, 0.35, 0.37, 0.0)
const HEAD_M := 0.34
const SIGN_BLUE := Color(0.02, 0.14, 0.45, 0.0)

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
	for row in city.rows("SELECT id, segment_id, at_m, applies_to, mount, side, offset_m, height_m, value_kmh, position_claim FROM signal ORDER BY height_m DESC, id"):
		var spot := track.sample(PackedFloat64Array([track.segment_index(row.segment_id), row.at_m]))
		var a := deg_to_rad(spot[3]) + (0.0 if row.applies_to == "forward" else PI)
		var travel := Vector2(sin(a), cos(a))
		var right := Vector2(travel.y, -travel.x)
		var offset: float = 2.2 if row.offset_m == null else row.offset_m
		var sideways := 0.0 if row.side == "above" else (offset if row.side == "right" else -offset)
		var at := Vector2(spot[0], spot[1]) + right * sideways
		var height: float = (4.6 if row.side == "above" else 2.5) if row.height_m == null else row.height_m
		var foot := map.to_world(at.x, at.y, spot[2])
		# +z des Signals zeigt dem ankommenden Fahrer entgegen.
		var toward := Vector3(-travel.x, 0, travel.y)
		var basis := Basis(Vector3.UP.cross(toward), Vector3.UP, toward)
		var node := Node3D.new()
		node.transform = Transform3D(basis, foot)
		world.add_child(node)
		var codes: Dictionary = heads.get(row.id, {})
		var names := codes.keys()
		names.sort()
		var kit := MeshTools.new()
		if row.side == "above":
			kit.rod(Vector3(0, height + HEAD_M * names.size() / 2.0, 0), Vector3(0, height + HEAD_M * names.size() / 2.0 + 0.9, 0), 0.02, POLE)
		else:
			kit.rod(Vector3.ZERO, Vector3(0, height, -0.09), 0.055, POLE, 8)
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
			kit.box(centre + Vector3(0, 0, -0.07), Vector3(0.32, HEAD_M - 0.02, 0.13), HOUSING)
			kit.box(centre + Vector3(0, 0.15, 0.03), Vector3(0.32, 0.015, 0.09), HOUSING)     # Schute
			var face := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(0.26, 0.26)
			var material := ShaderMaterial.new()
			material.shader = load("res://systems/rendering/shaders/glyph.gdshader")
			quad.material = material
			face.mesh = quad
			face.position = centre + Vector3(0, -0.005, 0.0)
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
			note.position = Vector3(0, height + HEAD_M * names.size() + 0.2, 0)
			note.visibility_range_end = 22.0
			node.add_child(note)
		count += 1


## Tafeln und Kennziffern: helle bzw. dunkle Platte mit Text.
func _board(node: Node3D, kit: MeshTools, centre: Vector3, code: String, type: Array, value: Variant) -> void:
	var lit := (type[0] as String).begins_with("number")
	# Streckentrenner: quadratische blaue Tafel mit weißem T.
	var insulator: bool = type[2] == "section_insulator"
	var colour := HOUSING if lit else SIGN_BLUE if insulator else Color(0.92, 0.92, 0.90, 0.0)
	kit.box(centre + Vector3(0, 0, -0.03), Vector3(0.32, 0.32, 0.05), colour)
	var text := Label3D.new()
	text.text = "T" if insulator else str(int(value)) if value != null else code
	text.font_size = 88 if insulator else 64
	text.pixel_size = 0.0027
	text.modulate = (Color(1.0, 0.78, 0.2) if type[0] == "number_yellow" else Color.WHITE) if lit else Color.WHITE if insulator else Color(0.05, 0.05, 0.05)
	text.outline_size = 0
	text.position = centre + Vector3(0, 0, 0.001)
	text.visibility_range_end = 200.0
	node.add_child(text)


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
