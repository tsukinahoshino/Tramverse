extends RefCounted
## Linie und Ziel an den Leuchtfeldern der Wagen. Im Fahrzeugmodell steht eine feste Beschriftung; fährt der Wagen eine
## Linie, verdeckt dieses Skript sie und schreibt Linie und Ziel der Fahrt an dieselbe Stelle. Ohne Linie (Arbeitswagen,
## freie Fahrt) bleibt das Modell, wie es ist.

## So heißt die Fläche im gebauten Paket (tools/godot/model_vehicle.gd). Ältere Pakete kennen sie nicht.
const SURFACE := "anzeige"
const AMBER := Color(1.0, 0.62, 0.08)
## Erfurter Combino Advanced: grün; Potsdamer Tramlink: weiß.
## Erfurter Basic, Classic und Tramlink: orange.
const GREEN := Color(0.55, 1.0, 0.2)
const WHITE := Color(0.95, 0.98, 1.0)
## Ziele mit Park-and-ride-Zeichen in der Anzeige, belegt durch Fotos aus Erfurt.
const PARK_AND_RIDE := {"Urbicher Kreuz": "Urbicher Kreuz", "P+R-Platz Messe": "Messe"}
const FONT_PX := 64
## Ab dieser Breite steht neben der Nummer auch das Ziel.
const WIDE_M := 0.3

var _courses := {}
var _hidden := StandardMaterial3D.new()
var _plate := StandardMaterial3D.new()


func setup(city: TvCityPackage) -> void:
	_hidden.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hidden.albedo_color = Color(0, 0, 0, 0)
	_plate.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_plate.albedo_color = Color(0.02, 0.02, 0.02)
	_courses.clear()
	for row in city.rows("SELECT c.course_id, t.start_s, t.end_s, l.number, p.destination FROM course_trip c JOIN trip t ON t.id = c.trip_id JOIN pattern p ON p.id = t.pattern_id JOIN line l ON l.id = p.line_id ORDER BY c.course_id, c.seq"):
		_courses.get_or_add(StringName(row.course_id), []).append([row.start_s, row.end_s, row.number, row.destination])


## [Linie, Ziel] der Fahrt, die der Kurs zu dieser Zeit fährt oder als nächste beginnt.
func of_course(course: StringName, second: float) -> Array:
	var trips: Array = _courses.get(course, [])
	for trip: Array in trips:
		if second <= trip[1]:
			return [trip[2], trip[3]]
	return [trips[-1][2], trips[-1][3]] if not trips.is_empty() else ["", ""]


## Farbe folgt dem vom Modell gelieferten Leuchtfeld, auch bei dynamischem Fahrtziel.
static func display_color(surface: String) -> Color:
	match surface:
		"anzeige-gruen":
			return GREEN
		"anzeige-weiss":
			return WHITE
		_:
			return AMBER


## Die Leuchtfelder eines Wagenmodells: [Netz, Fläche, bisheriges Material, Schrift, Breite].
func fields(scene: Node3D) -> Array:
	var out := []
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for surface in part.mesh.get_surface_count():
			if (part.mesh as ArrayMesh) == null or not (part.mesh as ArrayMesh).surface_get_name(surface).begins_with(SURFACE):
				continue
			var points: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var box := AABB(points[0], Vector3.ZERO)
			for point in points:
				box = box.expand(point)
			var middle := box.get_center()
			# Nach außen heißt: weg von der Mitte des Wagenkastens. Der Ursprung des Netzes kann an einem Ende liegen.
			var outward := 1.0 if middle.z > part.mesh.get_aabb().get_center().z else -1.0
			var label := Label3D.new()
			label.font_size = FONT_PX
			label.outline_size = 0
			label.modulate = display_color((part.mesh as ArrayMesh).surface_get_name(surface))
			label.double_sided = false
			label.visible = false
			label.position = Vector3(middle.x, middle.y, (box.end.z if outward > 0.0 else box.position.z) + 0.012 * outward)
			label.rotation.y = 0.0 if outward > 0.0 else PI
			label.set_meta(&"height_m", box.size.y)
			# Schwarzer Kasten dahinter, sonst steht die Schrift frei auf der Scheibe.
			var back := MeshInstance3D.new()
			var plate := QuadMesh.new()
			plate.size = Vector2(maxf(box.size.x * 1.25, 0.3), box.size.y * 1.5)
			plate.material = _plate
			back.mesh = plate
			back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			back.position.z = -0.004
			label.add_child(back)
			part.add_child(label)
			out.append([part, surface, part.get_surface_override_material(surface), label, box.size.x])
	return out


func show(fields_of_tram: Array, line: String, destination: String) -> void:
	for field: Array in fields_of_tram:
		var label: Label3D = field[3]
		label.visible = line != ""
		field[0].set_surface_override_material(field[1], _hidden if label.visible else field[2])
		if not label.visible:
			continue
		var width: float = field[4]
		var park: bool = width >= WIDE_M and PARK_AND_RIDE.has(destination)
		label.text = "%s  %s" % [line, destination] if width >= WIDE_M else line
		if park:
			label.text = "%s  P+R %s" % [line, PARK_AND_RIDE[destination]]
		var font := label.font if label.font else ThemeDB.fallback_font
		var size := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX)
		var height: float = label.get_meta(&"height_m")
		label.pixel_size = minf(height * 1.25 / FONT_PX, (maxf(width, 0.22) if width < WIDE_M else width * 1.15) / size.x)
		_frame(label, font, line + "  " if park else "", size, park)


## Rahmen um „P+R“, vier schmale Streifen in der Schriftfarbe. Ein alter Rahmen wird entfernt.
func _frame(label: Label3D, font: Font, before: String, size: Vector2, wanted: bool) -> void:
	for old in label.find_children("PR_*", "MeshInstance3D", false, false):
		old.free()
	if not wanted:
		return
	var px := label.pixel_size
	var left := (-size.x / 2.0 + font.get_string_size(before, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x - 4.0) * px
	var width := (font.get_string_size("P+R", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x + 8.0) * px
	var high := FONT_PX * 0.86 * px
	var line := FONT_PX * 0.06 * px
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = label.modulate
	var bars := [[width, line, width / 2.0, high / 2.0], [width, line, width / 2.0, -high / 2.0],
		[line, high, 0.0, 0.0], [line, high, width, 0.0]]
	for i in bars.size():
		var bar := MeshInstance3D.new()
		bar.name = "PR_%d" % i
		var quad := QuadMesh.new()
		quad.size = Vector2(bars[i][0], bars[i][1])
		quad.material = glow
		bar.mesh = quad
		bar.position = Vector3(left + bars[i][2], bars[i][3], 0.001)
		label.add_child(bar)
