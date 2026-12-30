extends RefCounted
## Haltestellen: Mast mit Zeichen 224, Namensschild und Fahrplankasten am Haltepunkt, Unterstand mit Bank und Papierkorb, elektronische
## Abfahrtsanzeige und Leitstreifen je Bahnsteig. Namen, Linien und Abfahrten stehen im Paket. Form, Farben und Standorte sind Annahmen des
## Projekts, der Aufbau folgt grob dem VBB-Handbuch zur Fahrgastinformation. Logos fehlen bewusst.
##
## Die festen Teile zeichnet track_details.gd als MultiMesh. Schriften und Licht gibt es nur an den Halten nahe der Kamera.

const Mirror := preload("res://systems/rendering/mirror.gd")
const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const STEEL := Color(0.24, 0.26, 0.28, 0.0)
const LIGHT_STEEL := Color(0.55, 0.57, 0.59, 0.0)
const SIGN_GREEN := Color(0.02, 0.36, 0.17, 0.0)
const SIGN_YELLOW := Color(0.98, 0.78, 0.04, 0.0)
const PLATE := Color(0.76, 0.76, 0.74, 0.0)
const LED := Color(1.0, 0.66, 0.12)
const INK := Color("14181c")
const REACH_M := 70.0
const ROWS := 3
const NAME_WIDE := 1.25
const RAILING_M := 2.0
const RAILING_RAILS: Array[float] = [0.46, 1.00]
const RAILING_DARK := Color(0.13, 0.14, 0.15, 0.0)
# Brandenburg nach Fotos vom Dezember 2026. Maße, Farben und welches Häuschen an welchem Halt steht, sind angenommen.
const BB_GREEN := Color(0.07, 0.32, 0.25, 0.0)
const BB_FRAME := Color(0.64, 0.66, 0.60, 0.0)
const BB_WHITE := Color(0.90, 0.90, 0.88, 0.0)
const BB_SILVER := Color(0.50, 0.52, 0.53, 0.0)
const BB_DARK := Color(0.045, 0.055, 0.085, 0.0)
const BB_WIDE := 0.62
const BB_X := -0.40            # Mitte des Schilds neben dem Mast, vom Gleis weg
const BB_ROWS := 3
const BB_ROW_M := 0.22
## Farben der Liniennummern nach den Aushängen in Brandenburg.
const BB_LINE_COLOURS := {"1": Color("e6b400"), "6": Color("006600")}

## Ein Bahnsteig: Lage der Teile in Weltkoordinaten, x zum Gleis, z entlang der Kante.
class Place:
	var id := &""
	var name := ""
	var lines := ""
	var ways: Array = []            # [Linie, Ziel] für das Brandenburger Schild
	var mast := Transform3D()
	var board := Transform3D()
	var shelter := Transform3D()
	var has_shelter := false


## Schriften und Lampe für einen nahen Bahnsteig, wandert mit der Kamera weiter.
class Front:
	var place: Place = null
	var root := Node3D.new()
	var names: Array[Label3D] = []
	var lines: Array[Label3D] = []
	var targets: Array[Label3D] = []       # Ziele auf dem Brandenburger Schild
	var numbers: Array[Array] = []         # je Seite die farbigen Liniennummern dort
	var plans: Array[Label3D] = []
	var columns: Array[Array] = []        # je Seite [Linie, Ziel, Minuten]
	var clocks: Array[Label3D] = []
	var heads: Array[Array] = []          # je Seite [Name, Spaltentitel links, Spaltentitel rechts] der Brandenburger Anzeige
	var lamp := OmniLight3D.new()


var places: Array[Place] = []
var _fronts: Array[Front] = []
var _minute := -1
var _shown := {}
var _brandenburg := false


## Brandenburg hat eigene Schilder und Wartehäuschen.
static func is_brandenburg(city: TvCityPackage) -> bool:
	return city.rows("SELECT value FROM package WHERE key = 'package_id'").any(func(row: Dictionary) -> bool: return String(row.value).begins_with("brandenburg-havel"))


func setup(city: TvCityPackage, made: Array[Place], world: Node3D) -> void:
	places = made
	_brandenburg = is_brandenburg(city)
	var ways := {}
	for row in city.rows("SELECT DISTINCT p.platform_id, l.number, t.destination FROM pattern_platform p JOIN pattern t ON t.id = p.pattern_id JOIN line l ON l.id = t.line_id WHERE EXISTS (SELECT 1 FROM trip x WHERE x.pattern_id = t.id) AND p.seq < (SELECT max(q.seq) FROM pattern_platform q WHERE q.pattern_id = t.id) ORDER BY length(l.number), l.number, t.destination"):
		ways.get_or_add(row.platform_id, []).append([row.number, row.destination])
	var lines := {}
	for row in city.rows("SELECT DISTINCT p.platform_id, l.number FROM pattern_platform p JOIN pattern t ON t.id = p.pattern_id JOIN line l ON l.id = t.line_id WHERE EXISTS (SELECT 1 FROM trip x WHERE x.pattern_id = t.id) ORDER BY length(l.number), l.number"):
		lines.get_or_add(row.platform_id, PackedStringArray()).append(row.number)
	for row in city.rows("SELECT p.id, s.name FROM platform p JOIN stop s ON s.id = p.stop_id"):
		for place in places:
			if place.id == StringName(row.id):
				place.name = row.name
				var list: PackedStringArray = lines.get(row.id, PackedStringArray())
				place.ways = ways.get(row.id, [])
				place.lines = "  ".join(list.slice(0, 7)) + ("  …" if list.size() > 7 else "") if not list.is_empty() else "Straßenbahn"
	for i in 3:
		_fronts.append(_front(world))


func _front(world: Node3D) -> Front:
	var made := Front.new()
	world.add_child(made.root)
	for face: float in [-1.0, 1.0]:
		made.names.append(_label(made.root, 64, 0.0021, INK, HORIZONTAL_ALIGNMENT_CENTER))
		made.lines.append(_label(made.root, 56, 0.0021, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
		made.plans.append(_label(made.root, 32, 0.00095, INK, HORIZONTAL_ALIGNMENT_LEFT))
		made.targets.append(_label(made.root, 30, 0.0019, INK, HORIZONTAL_ALIGNMENT_LEFT))
		var digits: Array[Label3D] = []
		for slot in BB_ROWS:
			digits.append(_label(made.root, 64, 0.0019, INK, HORIZONTAL_ALIGNMENT_LEFT))
		made.numbers.append(digits)
		var row: Array[Label3D] = []
		for column in 3:
			row.append(_label(made.root, 44, 0.0019, LED, HORIZONTAL_ALIGNMENT_RIGHT if column == 2 else HORIZONTAL_ALIGNMENT_LEFT))
		made.columns.append(row)
		made.clocks.append(_label(made.root, 30, 0.0019, LED, HORIZONTAL_ALIGNMENT_RIGHT))
		var head: Array[Label3D] = []
		for slot in 3:
			head.append(_label(made.root, 44 if slot == 0 else 30, 0.0019, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT if slot == 2 else HORIZONTAL_ALIGNMENT_LEFT))
		made.heads.append(head)
	made.lamp.omni_range = 6.5
	made.lamp.light_color = Color(1.0, 0.95, 0.86)
	made.lamp.shadow_enabled = false
	made.lamp.layers = Mirror.LAMPS
	made.root.add_child(made.lamp)
	made.root.visible = false
	return made


static func _label(root: Node3D, size: int, pixel: float, color: Color, align: HorizontalAlignment) -> Label3D:
	var made := Label3D.new()
	made.font_size = size
	made.pixel_size = pixel
	made.modulate = color
	made.outline_size = 0
	made.double_sided = false
	made.horizontal_alignment = align
	made.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	made.visibility_range_end = REACH_M
	root.add_child(made)
	return made


## camera: Standpunkt der Kamera, night 0 bis 1, level Grafikstufe.
func update(snapshot: TvSnapshot, camera: Vector3, night: float, level: int) -> void:
	var near: Array = []
	for place in places:
		var away := place.mast.origin.distance_to(camera)
		if away < REACH_M:
			near.append([away, place])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	near = near.slice(0, 1 if level == 0 else 2 if level == 1 else 3)
	var wanted := near.map(func(entry: Array) -> Place: return entry[1])
	for front in _fronts:
		if not wanted.has(front.place):
			front.place = null
			front.root.visible = false
	for place: Place in wanted:
		if _fronts.any(func(front: Front) -> bool: return front.place == place):
			continue
		for front in _fronts:
			if front.place == null:
				_move(front, place)
				_minute = -1
				break
	for front in _fronts:
		front.lamp.light_energy = 1.7 * night
		front.lamp.visible = night > 0.05 and front.place != null and front.place.has_shelter
	var minute := int(snapshot.service_second / 10.0)
	if minute != _minute or not is_same(_shown, snapshot.departures):
		_minute = minute
		_shown = snapshot.departures
		for front in _fronts:
			if front.place:
				_write(front, snapshot.departures.get(front.place.id, []), snapshot.service_second)


func _move(front: Front, place: Place) -> void:
	front.place = place
	front.root.visible = true
	front.lamp.position = place.shelter * Vector3(-0.1, 2.2, 0)
	for i in 2:
		var face := -1.0 if i == 0 else 1.0
		var turn := Basis(Vector3.UP, 0.0 if face > 0.0 else PI)
		if _brandenburg:
			_write_sign(front, i, place, turn, face)
		else:
			_lay(front.names[i], place.mast * Transform3D(turn, Vector3(-NAME_WIDE / 2.0 - 0.06, 2.60, face * 0.021)))
			front.names[i].text = place.name
			_fit(front.names[i], NAME_WIDE - 0.10)
			front.names[i].vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_lay(front.lines[i], place.mast * Transform3D(turn, Vector3(-NAME_WIDE / 2.0 - 0.06, 2.38, face * 0.021)))
			front.lines[i].text = place.lines
			_fit(front.lines[i], NAME_WIDE - 0.12)
			front.lines[i].vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_lay(front.plans[i], place.mast * Transform3D(turn, Vector3(-0.33 - face * 0.205, 1.80, face * 0.046)))
		# Brandenburg: Name und Spaltentitel stehen über den Zeilen, die Uhr fehlt (Foto Jacobstraße).
		var top := 2.975 if _brandenburg else 3.085
		for column in 3:
			_lay(front.columns[i][column], place.board * Transform3D(turn, Vector3(face * [-0.70, -0.44, 0.70][column], top, face * 0.087)))
		for slot in 3:
			var head: Label3D = front.heads[i][slot]
			head.visible = _brandenburg
			head.text = [place.name, "Linie  Ziel", "Abfahrt"][slot]
			_lay(head, place.board * Transform3D(turn, Vector3(face * [-0.70, -0.70, 0.70][slot], [3.165, 3.055, 3.055][slot], face * 0.087)))
		front.clocks[i].visible = not _brandenburg
		_lay(front.clocks[i], place.board * Transform3D(turn, Vector3(face * 0.70, 2.695, face * 0.087)))


## Brandenburger Schild: Name, darunter je Zeile Linie und Ziel.
func _write_sign(front: Front, i: int, place: Place, turn: Basis, face: float) -> void:
	_lay(front.names[i], place.mast * Transform3D(turn, Vector3(BB_X, 2.79, face * 0.030)))
	front.names[i].text = place.name
	_fit(front.names[i], BB_WIDE - 0.08)
	front.names[i].vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var numbers := PackedStringArray()
	var targets := PackedStringArray()
	var shown := {}
	for way: Array in posted(place.ways):
		var row := [way[0], direction_of(way[1])]
		if shown.size() < BB_ROWS and not shown.has(row):
			shown[row] = true
			numbers.append(row[0])
			targets.append(row[1].replace("Richtung ", "Richtung\n"))
	# Die längste Zeile bestimmt die Schriftgröße, der Zeilenabstand bleibt bei den Strichen des Schilds.
	var wide := 1.0
	for text in targets:
		for line in text.split("\n"):
			wide = maxf(wide, ThemeDB.fallback_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x)
	var label := front.targets[i]
	label.font_size = 40
	label.pixel_size = minf(0.0019, (BB_WIDE - 0.18) / wide)
	# Je Zeile des Schilds zwei Schriftzeilen.
	label.line_spacing = BB_ROW_M / 2.0 / label.pixel_size - ThemeDB.fallback_font.get_height(label.font_size)
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.text = "\n".join(targets)
	_lay(label, place.mast * Transform3D(turn, Vector3(BB_X - face * (BB_WIDE / 2.0 - 0.15), 2.68, face * 0.030)))
	front.lines[i].text = "\n".join(numbers)      # nur noch zum Nachlesen, die Nummern stehen einzeln und farbig
	front.lines[i].visible = false
	for slot in BB_ROWS:
		var digit: Label3D = front.numbers[i][slot]
		digit.text = numbers[slot] if slot < numbers.size() else ""
		digit.modulate = BB_LINE_COLOURS.get(digit.text, INK)
		digit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_lay(digit, place.mast * Transform3D(turn, Vector3(BB_X - face * (BB_WIDE / 2.0 - 0.04), 2.68 - BB_ROW_M * (slot + 0.5), face * 0.030)))


## Fahrten in den Betriebshof stehen nicht auf den Aushängen, außer es ist an dem Steig die einzige Richtung der Linie.
static func posted(ways: Array) -> Array:
	return ways.filter(func(way: Array) -> bool:
		return not "Betriebshof" in way[1] or not ways.any(func(other: Array) -> bool: return other[0] == way[0] and not "Betriebshof" in other[1]))


## Wie die Richtung auf dem Schild steht: Was in Hohenstücken endet, heißt einfach so.
static func direction_of(destination: String) -> String:
	return "Richtung " + ("Hohenstücken" if "Hohenstücken" in destination else destination)


## Lange Texte werden kleiner statt über das Schild zu laufen.
static func _fit(label: Label3D, room_m: float) -> void:
	var wide := ThemeDB.fallback_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
	label.pixel_size = minf(0.0021, room_m / maxf(wide, 1.0))


static func _lay(label: Label3D, at: Transform3D) -> void:
	label.global_transform = at.orthonormalized()


## list: [Linie, Ziel, Planzeit, Verspätung, fällt aus], nach Zeit geordnet.
func _write(front: Front, list: Array, second: float) -> void:
	var texts := ["", "", ""]
	var ordered := list.duplicate()
	ordered.sort_custom(func(a: Array, b: Array) -> bool: return a[2] + maxi(a[3], 0) < b[2] + maxi(b[3], 0))
	for entry: Array in ordered.slice(0, ROWS):
		var minutes := floori((entry[2] + maxi(entry[3], 0) - second) / 60.0)
		texts[0] += "%s\n" % entry[0]
		texts[1] += "%s\n" % shorten(entry[1], 17 if not entry[4] else 13)
		texts[2] += "%s\n" % ("fällt aus" if entry[4] else "sofort" if minutes < 1 else ("%d'" if _brandenburg else "%d min") % minutes if minutes < 60 else clock(entry[2]))
	if ordered.is_empty():
		texts[1] = "Zurzeit keine Abfahrt"
	var ways := {}
	for entry: Array in ordered:
		ways.get_or_add("%s  %s" % [entry[0], shorten(entry[1], 24)], PackedStringArray()).append(clock(entry[2]))
	var plan := "Abfahrten  %s\n" % shorten(front.place.name, 22)
	for way: String in ways.keys().slice(0, 4):
		var times: PackedStringArray = ways[way]
		plan += "\n%s\n%s\n" % [way, "  ".join(times.slice(0, 6))] + ("%s\n" % "  ".join(times.slice(6, 12)) if times.size() > 6 else "")
	for i in 2:
		for column in 3:
			front.columns[i][column].text = texts[column].strip_edges(false, true)
		front.clocks[i].text = clock(int(second))
		front.plans[i].text = plan


static func shorten(text: String, count: int) -> String:
	return text if text.length() <= count else text.left(count - 1).strip_edges() + "."


static func clock(second: int) -> String:
	@warning_ignore("integer_division")
	return "%02d:%02d" % [second / 3600 % 24, second / 60 % 60]


## Texte der Tafel eines Bahnsteigs, wenn er gerade gezeigt wird. Für Tests.
func shown(id: StringName) -> PackedStringArray:
	for front in _fronts:
		if front.place and front.place.id == id:
			return PackedStringArray([front.names[0].text, front.lines[0].text, front.columns[0][0].text, front.columns[0][1].text, front.columns[0][2].text, front.plans[0].text])
	return PackedStringArray()


# --- Feste Teile ----------------------------------------------------------------------------------------------------------

## Mast: H-Zeichen, Namensschild mit Linienband und beleuchteter Fahrplankasten, alles von beiden Seiten lesbar. Das Schild ragt vom Gleis weg.
static func mast_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	kit.rod(Vector3.ZERO, Vector3(0, 3.42, 0), 0.038, LIGHT_STEEL, 12)
	kit.rod(Vector3.ZERO, Vector3(0, 0.02, 0), 0.11, STEEL, 14)
	var centre := Vector3(-0.27, 3.12, 0)
	kit.rod(Vector3(0, 3.12, 0), centre, 0.014, LIGHT_STEEL, 6)
	kit.rod(centre - Vector3(0, 0, 0.014), centre + Vector3(0, 0, 0.014), 0.235, SIGN_GREEN, 36)
	kit.rod(centre - Vector3(0, 0, 0.017), centre + Vector3(0, 0, 0.017), 0.205, SIGN_YELLOW, 36)
	for face: float in [-1.0, 1.0]:
		var at := centre + Vector3(0, 0, face * 0.0185)
		for side: float in [-1.0, 1.0]:
			kit.box(at + Vector3(side * 0.071, 0, 0), Vector3(0.046, 0.24, 0.003), SIGN_GREEN)
		kit.box(at, Vector3(0.10, 0.044, 0.003), SIGN_GREEN)
	# Namensschild und Linienband
	var middle := -NAME_WIDE / 2.0 - 0.06
	kit.box(Vector3(middle, 2.60, 0), Vector3(NAME_WIDE, 0.21, 0.036), PLATE)
	kit.box(Vector3(middle, 2.38, 0), Vector3(NAME_WIDE, 0.19, 0.036), Color(0.10, 0.20, 0.34, 0.0))
	kit.box(Vector3(middle, 2.715, 0), Vector3(NAME_WIDE + 0.02, 0.018, 0.046), STEEL)
	kit.box(Vector3(middle, 2.275, 0), Vector3(NAME_WIDE + 0.02, 0.018, 0.046), STEEL)
	# Fahrplankasten mit Rahmen, Blatt und Lichtleiste
	kit.box(Vector3(-0.33, 1.46, 0), Vector3(0.52, 0.80, 0.080), STEEL)
	for face: float in [-1.0, 1.0]:
		kit.box(Vector3(-0.33, 1.44, face * 0.0415), Vector3(0.45, 0.70, 0.004), PLATE)
		kit.box(Vector3(-0.33, 1.822, face * 0.046), Vector3(0.45, 0.018, 0.012), Color(0.95, 0.95, 0.88, 0.5))
	kit.rod(Vector3(-0.60, 0, 0), Vector3(-0.60, 1.86, 0), 0.022, LIGHT_STEEL, 8)
	return kit.build(material)


## Brandenburg: grüner Mast, daneben ein hohes Schild mit runden Ecken, oben Zeichen 224, darunter Name und Linien. Unten der Fahrplankasten.
static func bb_mast_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	kit.rod(Vector3.ZERO, Vector3(0, 3.45, 0), 0.048, BB_GREEN, 14)
	_rounded(kit, Vector3(BB_X, 2.675, 0), Vector2(BB_WIDE + 0.04, 1.49), 0.09, 0.050, BB_FRAME)
	_rounded(kit, Vector3(BB_X, 2.675, 0), Vector2(BB_WIDE, 1.45), 0.075, 0.053, BB_WHITE)
	for high: float in [2.10, 2.75, 3.30]:
		kit.box(Vector3(BB_X / 4.0 + 0.01, high, 0), Vector3(0.09, 0.05, 0.035), BB_SILVER)
	var centre := Vector3(BB_X, 3.15, 0)
	kit.rod(centre - Vector3(0, 0, 0.028), centre + Vector3(0, 0, 0.028), 0.19, SIGN_GREEN, 36)
	kit.rod(centre - Vector3(0, 0, 0.029), centre + Vector3(0, 0, 0.029), 0.16, SIGN_YELLOW, 36)
	for face: float in [-1.0, 1.0]:
		var at := centre + Vector3(0, 0, face * 0.0295)
		for side: float in [-1.0, 1.0]:
			kit.box(at + Vector3(side * 0.057, 0, 0), Vector3(0.038, 0.19, 0.002), SIGN_GREEN)
		kit.box(at, Vector3(0.08, 0.036, 0.002), SIGN_GREEN)
		kit.box(Vector3(BB_X, 2.885, face * 0.027), Vector3(BB_WIDE, 0.020, 0.002), INK)
		for row in BB_ROWS:
			kit.box(Vector3(BB_X, 2.695 - BB_ROW_M * row, face * 0.027), Vector3(BB_WIDE - 0.04, 0.006, 0.002), INK)
	# Fahrplankasten am selben Mast
	kit.box(Vector3(-0.33, 1.46, 0), Vector3(0.52, 0.80, 0.080), BB_FRAME)
	for face: float in [-1.0, 1.0]:
		kit.box(Vector3(-0.33, 1.44, face * 0.0415), Vector3(0.45, 0.70, 0.004), PLATE)
		kit.box(Vector3(-0.33, 1.822, face * 0.046), Vector3(0.45, 0.018, 0.012), Color(0.95, 0.95, 0.88, 0.5))
	for high: float in [1.15, 1.75]:
		kit.box(Vector3(-0.055, high, 0), Vector3(0.05, 0.04, 0.035), BB_SILVER)
	return kit.build(material)


static func _rounded(kit: MeshTools, centre: Vector3, size: Vector2, radius: float, depth: float, colour: Color) -> void:
	kit.box(centre, Vector3(size.x - 2.0 * radius, size.y, depth), colour)
	kit.box(centre, Vector3(size.x, size.y - 2.0 * radius, depth), colour)
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			var at := centre + Vector3(x * (size.x / 2.0 - radius), y * (size.y / 2.0 - radius), 0)
			kit.rod(at - Vector3(0, 0, depth / 2.0), at + Vector3(0, 0, depth / 2.0), radius, colour, 16)


## Brandenburger Wartehäuschen, gleiche Grundfläche wie shelter_mesh(). dark: dunkler Rahmen, gewölbtes Dach, drei Leuchtkästen.
## Sonst silberner Rahmen, flaches Dach und ein Infokasten am Ende. Die Leuchtkästen zeigen Farbflächen, keine Werbung.
static func bb_shelter_mesh(material: Material, dark: bool) -> ArrayMesh:
	var kit := MeshTools.new()
	var frame := BB_DARK if dark else BB_SILVER
	for z: float in [-2.0, -0.67, 0.67, 2.0]:
		kit.box(Vector3(-0.72, 1.22, z), Vector3(0.06, 2.44, 0.05), frame)
	for z: float in [-2.0, 2.0]:
		kit.box(Vector3(0.52, 1.22, z), Vector3(0.05, 2.44, 0.05), frame)
		kit.box(Vector3(-0.10, 2.40, z), Vector3(1.24, 0.05, 0.04), frame)
	for high: float in [0.20, 2.36]:
		kit.box(Vector3(-0.72, high, 0), Vector3(0.04, 0.05, 4.0), frame)
	if dark:
		# Gewölbtes Dach aus drei Feldern
		kit.box(Vector3(-0.02, 2.55, 0), Vector3(0.90, 0.07, 4.40), frame)
		for side: float in [-1.0, 1.0]:
			var tilt := Basis(Vector3(0, 0, 1), -side * 0.16)
			kit.box(Vector3(-0.02 + side * 0.64, 2.51, 0), Vector3(0.42, 0.07, 4.40), frame, tilt)
		kit.box(Vector3(0.05, 2.49, 0), Vector3(0.10, 0.02, 3.4), Color(0.85, 0.90, 1.0, 0.5))
		var panels := [[-1.34, Color(0.45, 0.62, 0.95, 0.5), Color(0.95, 0.62, 0.45, 0.5)], [0.92, Color(0.75, 0.85, 1.0, 0.5), Color(0.40, 0.75, 0.80, 0.5)], [1.62, Color(0.55, 0.70, 0.98, 0.5), Color(0.90, 0.80, 0.55, 0.5)]]
		for panel: Array in panels:
			kit.box(Vector3(-0.69, 1.32, panel[0]), Vector3(0.09, 1.78, 0.66), frame)
			for face: float in [-1.0, 1.0]:
				kit.box(Vector3(-0.69 + face * 0.047, 1.32, panel[0]), Vector3(0.004, 1.64, 0.56), panel[1])
				kit.box(Vector3(-0.69 + face * 0.050, 1.45, panel[0] + 0.06), Vector3(0.004, 0.72, 0.30), panel[2])
	else:
		kit.box(Vector3(-0.02, 2.49, 0), Vector3(1.60, 0.09, 4.36), frame)
		kit.box(Vector3(-0.02, 2.44, 0), Vector3(1.48, 0.02, 4.22), BB_WHITE)
		kit.box(Vector3(0.05, 2.425, 0), Vector3(0.10, 0.02, 3.4), Color(0.98, 0.96, 0.90, 0.5))
		# Infokasten am Ende, quer zum Gleis
		kit.box(Vector3(-0.22, 1.22, 1.90), Vector3(0.74, 1.62, 0.09), frame)
		for face: float in [-1.0, 1.0]:
			kit.box(Vector3(-0.22, 1.24, 1.90 + face * 0.047), Vector3(0.62, 1.40, 0.004), Color(0.86, 0.88, 0.90, 0.5))
			for i in 10:
				kit.box(Vector3(-0.22, 1.80 - 0.11 * i, 1.90 + face * 0.050), Vector3(0.50 if i % 3 else 0.36, 0.022, 0.002), Color(0.40, 0.42, 0.46, 0.0))
	# Bank auf zwei Böcken und Papierkorb
	for i in 3:
		kit.box(Vector3(-0.58 + 0.12 * i, 0.47, 0.0), Vector3(0.095, 0.030, 1.6), frame if dark else BB_SILVER)
	for z: float in [-0.6, 0.6]:
		kit.box(Vector3(-0.46, 0.23, z), Vector3(0.30, 0.44, 0.045), frame)
	kit.rod(Vector3(0.20, 0.28, -2.36), Vector3(0.20, 0.82, -2.36), 0.16, BB_DARK, 16)
	kit.rod(Vector3(0.20, 0.0, -2.36), Vector3(0.20, 0.28, -2.36), 0.03, frame, 8)
	return kit.build(material)


## Glas dazu. Das helle Häuschen hat zwei gelbe Streifen an der Rückwand, das dunkle Glas nur in der Mitte und an den Seiten.
static func bb_glass_mesh(material: Material, dark: bool) -> ArrayMesh:
	var kit := MeshTools.new()
	var clear := Color(0.55, 0.66, 0.68, 0.14)
	var yellow := Color(0.95, 0.66, 0.05, 0.92)
	for z: float in [0.0] if dark else [-1.335, 0.0, 1.335]:
		_pane(kit, Vector3(-0.72, 1.28, z), Vector3(0, 0, 1.24), 2.08, Vector3.RIGHT, clear)
		if not dark:
			for high: float in [1.02, 1.12]:
				_pane(kit, Vector3(-0.716, high, z), Vector3(0, 0, 1.10), 0.035, Vector3.RIGHT, yellow)
	for z: float in [-2.0, 2.0]:
		_pane(kit, Vector3(-0.10, 1.28, z), Vector3(1.16, 0, 0), 2.08, Vector3(0, 0, -signf(z)), clear)
	return kit.build(material)


## Zweiseitige Abfahrtsanzeige auf einem Mast.
## brandenburg: grüner Mast und höheres Feld mit Platz für den Namen.
static func board_mesh(material: Material, brandenburg := false) -> ArrayMesh:
	var kit := MeshTools.new()
	var more := 0.16 if brandenburg else 0.0
	kit.rod(Vector3(-0.92, 0, 0), Vector3(-0.92, 3.30 if brandenburg else 3.20, 0), 0.055, Color(0.13, 0.42, 0.20, 0.0) if brandenburg else STEEL, 12)
	kit.box(Vector3(-0.86, 2.86, 0), Vector3(0.14, 0.10, 0.09), STEEL)
	kit.box(Vector3(0, 2.86, 0), Vector3(1.62, 0.60 + more, 0.15), STEEL)
	kit.box(Vector3(0, 3.175 + more / 2.0, 0), Vector3(1.68, 0.035, 0.24), Color(0.17, 0.18, 0.20, 0.0))
	for face: float in [-1.0, 1.0]:
		kit.box(Vector3(0, 2.85, face * 0.078), Vector3(1.50, 0.50 + more, 0.008), Color(0.02, 0.021, 0.024, 0.0))
	return kit.build(material)


## Unterstand 4,2 m lang, offen zum Gleis: schlanke Stützen, flaches Dach mit Lichtband, Bank mit Lehnen, Papierkorb.
static func shelter_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var roof := Color(0.30, 0.32, 0.34, 0.0)
	kit.box(Vector3(-0.02, 2.50, 0), Vector3(1.62, 0.05, 4.36), roof)
	kit.box(Vector3(-0.02, 2.46, 0), Vector3(1.50, 0.05, 4.24), Color(0.80, 0.81, 0.80, 0.0))
	for side: float in [-1.0, 1.0]:      # Dachkante mit Tropfblech
		kit.box(Vector3(-0.02 + side * 0.80, 2.475, 0), Vector3(0.03, 0.12, 4.38), STEEL)
		kit.box(Vector3(-0.02, 2.475, side * 2.17), Vector3(1.60, 0.12, 0.03), STEEL)
	kit.box(Vector3(0.05, 2.425, 0), Vector3(0.10, 0.02, 3.4), Color(0.98, 0.96, 0.90, 0.5))
	for z: float in [-2.0, -0.67, 0.67, 2.0]:
		kit.box(Vector3(-0.72, 1.22, z), Vector3(0.06, 2.44, 0.05), STEEL)
	for z: float in [-2.0, 2.0]:
		kit.box(Vector3(0.52, 1.22, z), Vector3(0.05, 2.44, 0.05), STEEL)
		kit.box(Vector3(-0.10, 2.40, z), Vector3(1.24, 0.05, 0.04), STEEL)
	for high: float in [0.20, 2.36]:
		kit.box(Vector3(-0.72, high, 0), Vector3(0.04, 0.05, 4.0), STEEL)
	# Bank: Latten aus Holz auf drei Böcken, mit Armlehnen
	var wood := Color(0.47, 0.31, 0.18, 0.0)
	for i in 4:
		kit.box(Vector3(-0.60 + 0.105 * i, 0.47, 0.45), Vector3(0.085, 0.030, 2.2), wood)
	for i in 2:
		kit.box(Vector3(-0.655, 0.70 + 0.13 * i, 0.45), Vector3(0.025, 0.10, 2.2), wood)
	for z: float in [-0.55, 0.45, 1.45]:
		kit.box(Vector3(-0.45, 0.23, z), Vector3(0.36, 0.44, 0.045), STEEL)
		kit.rod(Vector3(-0.60, 0.68, z), Vector3(-0.26, 0.68, z), 0.016, STEEL, 6)
		kit.rod(Vector3(-0.27, 0.46, z), Vector3(-0.27, 0.68, z), 0.013, STEEL, 6)
	# Aushang an der Rückwand
	kit.box(Vector3(-0.675, 1.42, -1.33), Vector3(0.035, 1.04, 0.78), STEEL)
	kit.box(Vector3(-0.655, 1.42, -1.33), Vector3(0.006, 0.94, 0.68), PLATE)
	kit.box(Vector3(-0.651, 1.83, -1.33), Vector3(0.004, 0.08, 0.62), Color(0.10, 0.20, 0.34, 0.0))
	for i in 9:
		kit.box(Vector3(-0.651, 1.72 - 0.085 * i, -1.33 - (0.0 if i % 3 else 0.06)), Vector3(0.004, 0.018, 0.56 if i % 3 else 0.44), Color(0.45, 0.47, 0.50, 0.0))
	# Papierkorb neben dem Unterstand
	kit.rod(Vector3(0.30, 0.28, -2.42), Vector3(0.30, 0.86, -2.42), 0.17, STEEL, 16)
	kit.rod(Vector3(0.30, 0.86, -2.42), Vector3(0.30, 0.90, -2.42), 0.185, LIGHT_STEEL, 16)
	kit.rod(Vector3(0.30, 0.0, -2.42), Vector3(0.30, 0.28, -2.42), 0.03, STEEL, 8)
	return kit.build(material)


## Glasflächen mit einem hellen Streifen in Augenhöhe, damit niemand dagegenläuft.
static func glass_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var clear := Color(0.55, 0.66, 0.68, 0.16)
	var frosted := Color(0.92, 0.95, 0.96, 0.55)
	for z: float in [-1.335, 0.0, 1.335]:
		_pane(kit, Vector3(-0.72, 1.28, z), Vector3(0, 0, 1.24), 2.08, Vector3.RIGHT, clear)
		for i in 9:
			_pane(kit, Vector3(-0.717, 1.50, z - 0.52 + 0.13 * i), Vector3(0, 0, 0.06), 0.06, Vector3.RIGHT, frosted)
	for z: float in [-2.0, 2.0]:
		_pane(kit, Vector3(-0.10, 1.28, z), Vector3(1.16, 0, 0), 2.08, Vector3(0, 0, -signf(z)), clear)
		for i in 8:
			_pane(kit, Vector3(-0.56 + 0.13 * i, 1.50, z - signf(z) * 0.003), Vector3(0.06, 0, 0), 0.06, Vector3(0, 0, -signf(z)), frosted)
	return kit.build(material)


static func _pane(kit: MeshTools, centre: Vector3, wide: Vector3, high: float, normal: Vector3, colour: Color) -> void:
	var up := Vector3(0, high / 2.0, 0)
	kit.quad(centre - wide / 2.0 - up, centre + wide / 2.0 - up, centre + wide / 2.0 + up, centre - wide / 2.0 + up, normal, colour)


## Geländer hinter dem Bahnsteig nach einem Foto aus Brandenburg: zwei dunkle Rohre, Pfosten mit grauen Muffen. Ein Feld ist 2 m lang
## und hat seinen Pfosten am Anfang, railing_end_mesh() schließt eine Reihe ab. An welchen Halten eines steht, ist angenommen.
static func railing_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	_post(kit, -RAILING_M / 2.0)
	for high: float in RAILING_RAILS:
		kit.rod(Vector3(0, high, -RAILING_M / 2.0), Vector3(0, high, RAILING_M / 2.0), 0.030, RAILING_DARK, 10)
	return kit.build(material)


static func railing_end_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	_post(kit, RAILING_M / 2.0)
	return kit.build(material)


static func _post(kit: MeshTools, z: float) -> void:
	kit.rod(Vector3(0, 0, z), Vector3(0, RAILING_RAILS[1], z), 0.032, RAILING_DARK, 10)
	for high: float in RAILING_RAILS:
		kit.rod(Vector3(0, high - 0.055, z), Vector3(0, high + 0.045, z), 0.042, LIGHT_STEEL, 10)
		kit.rod(Vector3(0, high, z - 0.075), Vector3(0, high, z + 0.075), 0.039, LIGHT_STEEL, 10)


## Leitstreifen aus weißen Rippenplatten 60 cm hinter der Kante, dazu die helle Warnlinie. x ab Gleisachse, height über der Achse.
static func guide_profile(edge_m: float, height: float) -> Array:
	var out := []
	var y := height + 0.006
	for i in 5:
		var x := edge_m + 0.62 + 0.062 * i
		out.append([Vector2(x, y), Vector2(x + 0.036, y), Vector2(0, 1), Color(0.88, 0.88, 0.85, 0.0)])
	return out
