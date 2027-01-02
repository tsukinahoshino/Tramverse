extends Node3D
## Halle eines Betriebshofs nach dem Original. Maße, Gleise, Binder und Oberlichter stehen im Stadtpaket (depot.json), das Aussehen zeichnet diese
## Datei je Bauart nach Fotos. Welche Quelle was belegt, steht in den Nachweisen des Pakets unter mt-halle-…, geschätzt sind vor allem Leuchten,
## Leitungen und Ausstattung. Der fahrbare Dachstand aus depot_hall.gd ist angenommen, nur Cottbus hat belegte Dacharbeitsbühnen.
##
## Rahmen: x nach rechts mit Blick zur Ausfahrt, z von der Ausfahrt nach hinten, Null an der linken Ecke der Ausfahrt. Licht von Oberlichtern,
## Toren und Leuchten ist in die Farben des Bodens eingerechnet, Lampen gibt es keine (siehe depot_hall.gd).

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const Vegetation := preload("res://systems/rendering/vegetation.gd")

const CELL_M := Vector2(1.5, 2.4)
const RAIL_TOP := 0.006
const BLACK := Color(0.07, 0.07, 0.075)
## Öffnung der Tür vom Hof in der Wand: halbe Breite und Höhe.
const DOOR_HALF_M := 0.57
const DOOR_HIGH_M := 2.15
## So weit reicht der Hof vor der Wand bis zum Zaun.
const YARD_M := 24.0
const GREEN_SIGN := Color(0.03, 0.45, 0.24)
## Mittlere Helligkeit der Fototexturen, damit die Eckfarben so herauskommen, wie sie hier stehen.
const MEAN := {"beton": 0.61, "asphalt": 0.352, "putz": 0.81}

var width := 0.0
var length := 0.0
var wire_m := 5.2
var nose_m := 0.0
var own_x := 0.0
## Gleisachsen quer zur Halle auf Höhe des eigenen Wagens.
var tracks := PackedFloat64Array()
## Weg des Fahrers herein: Ankunft auf dem Hof, erster Punkt drinnen.
var entry := PackedVector3Array()
## Tür vom Hof: Mitte in der Wand und Richtung nach draußen. out ist null unter einem offenen Dach, dorthin geht er einfach so.
var door := Vector3.ZERO
var out := Vector3.ZERO
## Wo die Wand für die Tür offen ist: x in der Stirnwand an der Ausfahrt, z in der linken Längswand.
var _door_x := -100.0
var _door_z := -100.0
## Halbe Breite der Öffnung, quer zur Halle gemessen: in einer schrägen Wand etwas weniger.
var _half := DOOR_HALF_M
## Dacharbeitsbühne der Werkstatt: Anfang und Ende längs, linke und rechte Kante. Leer: Es gibt nur den fahrbaren Stand.
var gallery := PackedFloat64Array()
## Stützen und Geräte, um die der Fahrer herumläuft.
var solids: Array[AABB] = []
var air_light := 0.42
var sky := Color(0.05, 0.05, 0.06)

var _surfaces: Surfaces
var _plan: Dictionary
var _gauge := 1.0
var _day := 1.0
var _skew := 0.0
var _turn := Basis.IDENTITY
var _profile := PackedVector2Array()
var _frames := PackedFloat64Array()
var _clear := 5.0
var _paint := MeshTools.new()
var _sheet := MeshTools.new()
var _ground := MeshTools.new()
var _plaster := MeshTools.new()
var _tubes := MeshTools.new()
var _panes := MeshTools.new()
var _shade := MeshTools.new()


## plan: depot.json des Stadtpakets. Danach stehen Maße, Gleise und der Platz des eigenen Wagens fest.
func read(plan: Dictionary, gauge_m: float) -> void:
	_plan = plan
	_gauge = gauge_m
	width = plan.width_m.value
	length = plan.length_m.value
	wire_m = plan.wire_m.value
	_skew = plan.skew_m
	_clear = plan.clear_m.value
	_turn = Basis(Vector3.UP, -atan2(_skew, width))
	_frames = PackedFloat64Array(plan.frames.z_m)
	for point: Array in plan.roof.profile:
		_profile.append(Vector2(point[0], point[1]))
	nose_m = plan.stand.nose_m
	for track: Dictionary in plan.tracks:
		tracks.append(_across(track.line, nose_m + 5.0))
	own_x = tracks[int(plan.stand.track)]


## So weit liegt die Stirnwand je Meter nach rechts weiter hinten.
func lean() -> float:
	return _skew / width


## Freie Plätze für abgestellte Wagen: [x, z vorn, z hinten], die auffälligsten zuerst. Rechts neben dem eigenen Wagen bleibt es frei, dort
## läuft der Fahrer, und dort steht der Dachstand.
func places(own_length: float) -> Array:
	var own := int(_plan.stand.track)
	var out := []
	for i in tracks.size():
		var line: Array = _plan.tracks[i].line
		var stop: float = line[-1][1] - 1.0
		for point: Array in line:
			if point[1] > nose_m + 10.0 and absf(point[0] - tracks[i]) > 0.05:
				stop = minf(stop, point[1] - 14.0)
		var aside := tracks[i] - own_x
		var from := nose_m + fmod(i * 1.37, 1.9)
		if i == own:
			from = nose_m + own_length + 1.6
		elif aside > 0.0 and aside < 7.2:
			from = nose_m + own_length + 5.0
		# Wagen hinter Wagen, dazwischen ein Schritt Platz
		while from + 15.0 < minf(stop, nose_m + own_length + 75.0):
			out.append([tracks[i], from, stop])
			from += 46.0
	out.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[0] - own_x) * 0.8 + (a[1] - nose_m) * 0.5 < absf(b[0] - own_x) * 0.8 + (b[1] - nose_m) * 0.5)
	return out


## day: 1 am Tag, 0 in der Nacht. cars: Standflächen der Wagen als [x, z vorn, z hinten, Breite].
func build(surfaces: Surfaces, day: float, cars: Array) -> void:
	_surfaces = surfaces
	_day = day
	var style: StringName = _plan.style
	_way_in(style)
	match style:
		&"concrete_beams":
			_concrete_beams()
		&"concrete_gable":
			_concrete_gable()
		&"open_truss":
			_open_truss()
		&"green_truss":
			_green_truss()
		&"workshop_truss":
			_workshop()
	if out != Vector3.ZERO:
		_yard()
	for car: Array in cars:
		_car_shadow(car)
		solids.append(AABB(Vector3(car[0] - car[3] / 2.0, 0.0, car[1]), Vector3(car[3], 3.6, car[2] - car[1])))
	_finish(style)


func clear_m() -> float:
	return _clear


# --- Weg herein ----------------------------------------------------------------------------------------------------------

## Wo der Fahrer vom Hof hereinkommt: durch eine Schlupftür im Tor an der Ausfahrt, in Potsdam durch die Tür in der linken Wand am Ende
## des Überwegs. Tür und Hof sind angenommen, nur das offene Dach in Brandenburg ist belegt.
func _way_in(style: StringName) -> void:
	match style:
		&"concrete_beams":
			_door_x = tracks[1] + 0.6
		&"green_truss":
			_door_x = tracks[2] + 0.5
		&"workshop_truss":
			_door_x = (tracks[0] + tracks[1]) / 2.0
		&"concrete_gable":
			_door_z = nose_m - 2.1
			door = Vector3(0.0, 0.0, _door_z)
			out = Vector3.LEFT
		&"open_truss":
			entry = PackedVector3Array([Vector3(own_x - 5.6, 0.0, -14.0), Vector3(own_x - 3.0, 0.0, -1.2)])
			return
	_half = DOOR_HALF_M * width / Vector2(width, _skew).length()
	if _door_x >= 0.0:
		door = _at(_door_x, 0.0, 0.0)
		out = _turn * Vector3.FORWARD
	entry = PackedVector3Array([door + out * 10.0, door - out * 1.4])
	sky = Color(0.62, 0.72, 0.86).darkened(0.92 * (1.0 - _day))


## Teile eines Wandstücks [längs von, längs bis, Höhe von, Höhe bis], ohne die Türöffnung um at.
func _open(a0: float, a1: float, y0: float, y1: float, at: float) -> Array:
	var from := at - _half
	var to := at + _half
	if a1 <= from or a0 >= to or y0 >= DOOR_HIGH_M:
		return [[a0, a1, y0, y1]]
	var parts := []
	if a0 < from:
		parts.append([a0, from, y0, y1])
	if a1 > to:
		parts.append([to, a1, y0, y1])
	if y1 > DOOR_HIGH_M:
		parts.append([maxf(a0, from), minf(a1, to), DOOR_HIGH_M, y1])
	return parts


## Hof vor einer geschlossenen Halle: Pflaster, die Gleise vor den Toren, ein Zaun und dahinter Bäume. Alles davon ist angenommen.
func _yard() -> void:
	var light := lerpf(0.30, 1.0, _day)
	var shade := func(colour: Color) -> Color: return Color(colour.r * light, colour.g * light, colour.b * light)
	var along := out.cross(Vector3.UP)
	var side := out.x < -0.5
	var from := -40.0 if side else -_door_x - 14.0
	var to := 40.0 if side else width - _door_x + 14.0
	var at := func(a: float, away: float, y: float) -> Vector3: return door + along * a + out * away + Vector3(0, y, 0)
	var plate := func(near: float, far: float, y: float, colour: Color) -> void:
		_paint.quad(at.call(from, near, y), at.call(to, near, y), at.call(to, far, y), at.call(from, far, y), Vector3.UP, colour)
	plate.call(0.0, YARD_M, -0.008, shade.call(Color(0.40, 0.39, 0.36)))
	plate.call(YARD_M, YARD_M + 50.0, -0.010, shade.call(Color(0.24, 0.30, 0.13)))
	for i in int(YARD_M / 4.0):
		plate.call(4.0 * i + 3.98, 4.0 * i + 4.02, -0.005, shade.call(Color(0.28, 0.27, 0.25)))
	var gates: Array[Vector3] = []
	if side:
		gates = [Vector3(0.0, 0.0, 4.43), Vector3(0.0, 0.0, 11.43)]
	else:
		for x in tracks:
			gates.append(_at(x, 0.0, 0.0))
	for start in gates:
		var end := start + out * YARD_M
		_rail_pair(PackedVector2Array([Vector2(start.x, start.z), Vector2(end.x, end.z)]), shade.call(Color(0.36, 0.33, 0.30)), null, 0.002)
	var steel: Color = shade.call(Color(0.34, 0.36, 0.38))
	for i in int((to - from) / 2.5) + 1:
		_paint.box(at.call(from + 2.5 * i, YARD_M, 0.9), Vector3(0.08, 1.8, 0.08), steel)
	for y: float in [0.5, 1.6]:
		_paint.rod(at.call(from, YARD_M, y), at.call(to, YARD_M, y), 0.025, steel, 4)
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var places: Array[Vector3] = []
	for i in 30:
		places.append(at.call(random.randf_range(from, to), YARD_M + random.randf_range(6.0, 34.0), 0.0))
	_grove(places, random)


## Bäume an diesen Stellen.
func _grove(places: Array[Vector3], random: RandomNumberGenerator) -> void:
	var trees := MultiMesh.new()
	trees.transform_format = MultiMesh.TRANSFORM_3D
	trees.use_colors = true        # nachts stehen sie im Dunkeln, das Licht der Halle reicht nicht bis dorthin
	trees.mesh = Vegetation._plant_mesh(Vegetation.SHAPES[0], _surfaces.bark(), _surfaces.foliage("laub", 0.05), random)
	trees.instance_count = places.size()
	for i in places.size():
		trees.set_instance_transform(i, Transform3D(Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * random.randf_range(1.0, 1.7)), places[i]))
		trees.set_instance_color(i, Color(_day, _day, _day))
	var grove := MultiMeshInstance3D.new()
	grove.multimesh = trees
	add_child(grove)


# --- Werkzeug ------------------------------------------------------------------------------------------------------------

static func _across(line: Array, z: float) -> float:
	for i in line.size() - 1:
		if z <= line[i + 1][1]:
			return lerpf(line[i][0], line[i + 1][0], clampf((z - line[i][1]) / maxf(line[i + 1][1] - line[i][1], 0.001), 0.0, 1.0))
	return line[-1][0]


## Punkt der Halle. Stirnwände und Binder laufen schräg, wenn die Halle es tut.
func _at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z + _skew * x / width)


## Quader quer zur Halle, gleichlaufend zu den Stirnwänden.
func _bar(x0: float, x1: float, y: float, z: float, high: float, deep: float, colour: Color) -> void:
	_paint.box((_at(x0, y, z) + _at(x1, y, z)) / 2.0, Vector3(_at(x0, y, z).distance_to(_at(x1, y, z)), high, deep), colour, _turn)


## Quader längs der Halle von Stirnwand zu Stirnwand.
func _beam(x: float, y: float, wide: float, high: float, colour: Color, z0 := 0.0, z1 := -1.0) -> void:
	_paint.box(_at(x, y, (z0 + (length if z1 < 0.0 else z1)) / 2.0), Vector3(wide, high, (length if z1 < 0.0 else z1) - z0), colour)


func _post(x: float, z: float, wide: float, deep: float, high: float, colour: Color) -> void:
	_paint.box(_at(x, high / 2.0, z), Vector3(wide, high, deep), colour, _turn)
	solids.append(AABB(_at(x - wide / 2.0, 0.0, z) - Vector3(0, 0, deep / 2.0), Vector3(wide, high, deep)))


## Fläche mit Textur. Die Rippen eines Trapezblechs laufen von a nach d.
static func _face(kit: MeshTools, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, colour: Color, every_m := 0.25) -> void:
	kit.blend(a, b, c, d, normal, PackedColorArray([colour, colour, colour, colour]), Vector2.ZERO, every_m)


func _roof_m(x: float) -> float:
	for i in _profile.size() - 1:
		if x <= _profile[i + 1].x:
			return lerpf(_profile[i].y, _profile[i + 1].y, (x - _profile[i].x) / (_profile[i + 1].x - _profile[i].x))
	return _profile[-1].y


## Dachhaut von unten, under_m unter der Dachfläche. along: Rippen längs der Halle, sonst quer. gaps: [x0, x1, z0, z1] bleiben offen.
func _deck(under_m: float, colour: Color, along: bool, gaps: Array = []) -> void:
	for i in _profile.size() - 1:
		var a := _profile[i]
		var b := _profile[i + 1]
		var normal := Vector3(b.y - a.y, -(b.x - a.x), 0.0).normalized()
		var cuts: Array[float] = [0.0, length]
		for gap: Array in gaps:
			if gap[0] < b.x and gap[1] > a.x:
				cuts.append_array([gap[2], gap[3]])
		cuts.sort()
		for k in cuts.size() - 1:
			if cuts[k + 1] - cuts[k] < 0.01:
				continue
			var middle := (cuts[k] + cuts[k + 1]) / 2.0
			var spans := [[a.x, b.x]]
			for gap: Array in gaps:
				if middle > gap[2] and middle < gap[3]:
					var left := []
					for span: Array in spans:
						if gap[0] > span[0] + 0.01:
							left.append([span[0], minf(span[1], gap[0])])
						if gap[1] < span[1] - 0.01:
							left.append([maxf(span[0], gap[1]), span[1]])
					spans = left.filter(func(s: Array) -> bool: return s[1] - s[0] > 0.01)
			for span: Array in spans:
				var corner := func(x: float, z: float) -> Vector3: return _at(x, _roof_m(x) - under_m, z)
				if along:
					_face(_sheet, corner.call(span[0], cuts[k]), corner.call(span[1], cuts[k]), corner.call(span[1], cuts[k + 1]), corner.call(span[0], cuts[k + 1]), normal, colour)
				else:
					_face(_sheet, corner.call(span[0], cuts[k]), corner.call(span[0], cuts[k + 1]), corner.call(span[1], cuts[k + 1]), corner.call(span[1], cuts[k]), normal, colour)


## Boden. light: Helligkeit je Stelle, 1 ist die angegebene Farbe.
func _floor(texture: String, every_m: float, colour: Color, light: Callable) -> void:
	var mean: float = MEAN.get(texture, 1.0)
	var tint := Color(colour.r / mean, colour.g / mean, colour.b / mean)
	var nx := ceili(width / CELL_M.x)
	var nz := ceili(length / CELL_M.y)
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var shades: Array[Color] = []
	for iz in nz + 1:
		for ix in nx + 1:
			var x := width * ix / nx
			var z := length * iz / nz
			# Zwischen den Schienen dunkler: Bremsstaub und Öl.
			var track := 0.0
			for centre in tracks:
				track = maxf(track, 1.0 - absf(x - centre) / 1.1)
			var bright: float = light.call(x, z) * (1.0 - 0.14 * maxf(track, 0.0)) * random.randf_range(0.94, 1.05)
			shades.append(Color(minf(tint.r * bright, 1.0), minf(tint.g * bright, 1.0), minf(tint.b * bright, 1.0)))
	for iz in nz:
		for ix in nx:
			var x0 := width * ix / nx
			var x1 := width * (ix + 1) / nx
			var z0 := length * iz / nz
			var z1 := length * (iz + 1) / nz
			var k := iz * (nx + 1) + ix
			_ground.blend(_at(x0, 0, z0), _at(x1, 0, z0), _at(x1, 0, z1), _at(x0, 0, z1), Vector3.UP,
				PackedColorArray([shades[k], shades[k + 1], shades[k + nx + 2], shades[k + nx + 1]]), Vector2(x0, z0), every_m)


## Rillenschienen aller Gleise, bündig im Boden. bed: heller Streifen neben der Schiene oder null.
func _rails(steel: Color, bed: Variant = null) -> void:
	for track: Dictionary in _plan.tracks:
		_rail_pair(_smooth(track.line), steel, bed)


func _rail_pair(line: PackedVector2Array, steel: Color, bed: Variant = null, y := RAIL_TOP) -> void:
	for side: float in [-1.0, 1.0]:
		if bed is Color:
			_ribbon(line, side * (_gauge / 2.0 + 0.03), 0.36, y - 0.004, bed)
		_ribbon(line, side * (_gauge / 2.0 + 0.032), 0.062, y, steel)
		_ribbon(line, side * (_gauge / 2.0 - 0.022), 0.046, y - 0.001, BLACK)
		_ribbon(line, side * (_gauge / 2.0 - 0.052), 0.016, y, steel.darkened(0.2))


## Gleisachse als dichte Punktfolge: Bögen ausgerundet, gerade Stücke ganz.
static func _smooth(line: Array) -> PackedVector2Array:
	var raw := PackedVector2Array()
	for point: Array in line:
		raw.append(Vector2(point[0], point[1]))
	if raw.size() < 3:
		return raw
	var out := PackedVector2Array([raw[0]])
	for i in raw.size() - 1:
		var a := raw[maxi(i - 1, 0)]
		var d := raw[mini(i + 2, raw.size() - 1)]
		var far := raw[i].distance_to(raw[i + 1])
		var count := 1 if far > 60.0 else maxi(1, ceili(far / 1.2))
		for k in range(1, count + 1):
			out.append(raw[i].cubic_interpolate_in_time(raw[i + 1], a, d, float(k) / count, far, -raw[i].distance_to(a), far + raw[i + 1].distance_to(d)) if k < count else raw[i + 1])
	return out


## Flaches Band neben der Gleisachse.
func _ribbon(line: PackedVector2Array, aside: float, wide: float, y: float, colour: Color) -> void:
	var sides: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
	for i in line.size():
		var way := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
		var across := Vector2(way.y, -way.x)
		sides[0].append(line[i] + across * (aside - wide / 2.0))
		sides[1].append(line[i] + across * (aside + wide / 2.0))
	for i in line.size() - 1:
		var flat := func(p: Vector2) -> Vector3: return Vector3(p.x, y, p.y)
		_paint.quad(flat.call(sides[0][i]), flat.call(sides[1][i]), flat.call(sides[1][i + 1]), flat.call(sides[0][i + 1]), Vector3.UP, colour)


## Fahrdraht über jedem Gleis mit Querseil unter den Bindern.
func _wires(span_y: float) -> void:
	for track: Dictionary in _plan.tracks:
		var line := _smooth(track.line)
		for i in line.size() - 1:
			_paint.rod(Vector3(line[i].x, wire_m, line[i].y), Vector3(line[i + 1].x, wire_m, line[i + 1].y), 0.009, Color(0.30, 0.22, 0.15), 4)
	for i in range(0, _frames.size(), 2):
		for x in tracks:
			_paint.rod(_at(x, wire_m + 0.02, _frames[i]), _at(x, span_y, _frames[i]), 0.014, Color(0.16, 0.16, 0.17), 4)
			_paint.box(_at(x, wire_m + 0.14, _frames[i]), Vector3(0.06, 0.10, 0.06), Color(0.42, 0.22, 0.14))


## Leuchtstofflampe. hung: Länge der Aufhängung nach oben.
func _tube(at: Vector3, lengthwise: bool, hung := 0.0, size := 1.5) -> void:
	var box := Vector3(0.13, 0.05, size) if lengthwise else Vector3(size, 0.05, 0.13)
	_paint.box(at + Vector3(0, 0.045, 0), box * Vector3(1.15 if lengthwise else 1.0, 1.0, 1.0 if lengthwise else 1.15), Color(0.80, 0.81, 0.80))
	_tubes.box(at, box, Color.WHITE)
	if hung > 0.0:
		for side: float in [-0.38, 0.38]:
			var up := at + (Vector3(0, 0, side * size) if lengthwise else Vector3(side * size, 0, 0))
			_paint.rod(up, up + Vector3(0, hung, 0), 0.008, Color(0.62, 0.63, 0.64), 4)


func _sign(text: String, at: Vector3, towards: Vector3, pixels: int, colour: Color, plate: Variant = null, size := Vector2(0.62, 0.40)) -> void:
	if plate is Color:
		_paint.box(at - towards * 0.015, Vector3(size.x, size.y, 0.02), plate, Basis(Vector3.UP, atan2(towards.x, towards.z)))
	var label := Label3D.new()
	label.text = text
	label.position = at + towards * 0.006
	label.rotation.y = atan2(towards.x, towards.z)
	label.font_size = pixels
	label.pixel_size = 0.004
	label.outline_size = 0
	label.modulate = colour
	label.shaded = true
	label.double_sided = false
	add_child(label)


## Verglastes Falttor in der Stirnwand z, Mitte x. Blick von innen.
func _gate(x: float, z: float, wide: float, high: float, leaves: int, rows: int, frame: Color, inward: float) -> void:
	var cut := _door_x if z < 1.0 else -100.0
	var left := x - wide / 2.0
	for i in leaves + 1:
		var bar := left + wide * i / leaves
		for part: Array in _open(bar - 0.045, bar + 0.045, 0.0, high, cut):
			_bar(part[0], part[1], (part[2] + part[3]) / 2.0, z + 0.05 * inward, part[3] - part[2], 0.09, frame)
	for i in rows + 1:
		var y := 0.06 + (high - 0.12) * i / rows
		var thick := 0.11 if i in [0, rows] else 0.065
		for part: Array in _open(left, left + wide, y - thick / 2.0, y + thick / 2.0, cut):
			_bar(part[0], part[1], (part[2] + part[3]) / 2.0, z + 0.05 * inward, part[3] - part[2], 0.07, frame)
	var turned := (_turn * Vector3(0, 0, inward)).normalized()
	# Das unterste Feld ist geschlossen.
	var sill := (high - 0.12) / rows + 0.06
	for part: Array in _open(left, left + wide, 0.0, sill, cut):
		_bar(part[0], part[1], (part[2] + part[3]) / 2.0, z, part[3] - part[2], 0.05, frame.darkened(0.12))
	for part: Array in _open(left, left + wide, sill, high, cut):
		var pane := [_at(part[0], part[2], z), _at(part[1], part[2], z), _at(part[1], part[3], z), _at(part[0], part[3], z)]
		if inward > 0.0 or z > 1.0:
			_panes.quad(pane[0], pane[1], pane[2], pane[3], turned, Color(0.30, 0.34, 0.34))
		else:      # von draußen ist das Glas dunkel
			_paint.quad(pane[0], pane[1], pane[2], pane[3], turned, Color(0.17, 0.21, 0.24).darkened(0.7 * (1.0 - _day)))
	# Dasselbe Tor von der Hofseite
	if out != Vector3.ZERO and z < 1.0 and inward > 0.0:
		_gate(x, -0.03, wide, high, leaves, rows, frame, -1.0)


## Wandfläche in der Stirnwand z von x0 bis x1, y0 bis y1.
func _end_wall(x0: float, x1: float, y0: float, y1: float, z: float, inward: float, colour: Color, kit: MeshTools = _plaster, every_m := 3.0) -> void:
	for part: Array in _open(x0, x1, y0, y1, _door_x if z < 1.0 else -100.0):
		_face(kit, _at(part[0], part[2], z), _at(part[1], part[2], z), _at(part[1], part[3], z), _at(part[0], part[3], z), (_turn * Vector3(0, 0, inward)).normalized(),
			colour if kit != _plaster else _plastered(colour), every_m)


## Längswand bei x. facing: 1 zeigt nach rechts in die Halle.
func _side_wall(x: float, facing: float, y0: float, y1: float, colour: Color, kit: MeshTools = _plaster, every_m := 3.0, z0 := 0.0, z1 := -1.0) -> void:
	var to := length if z1 < 0.0 else z1
	for part: Array in _open(z0, to, y0, y1, _door_z if x == 0.0 else -100.0):
		_face(kit, _at(x, part[2], part[0]), _at(x, part[2], part[1]), _at(x, part[3], part[1]), _at(x, part[3], part[0]), Vector3(facing, 0, 0),
			colour if kit != _plaster else _plastered(colour), every_m)


static func _plastered(colour: Color) -> Color:
	return Color(minf(colour.r / MEAN.putz, 1.0), minf(colour.g / MEAN.putz, 1.0), minf(colour.b / MEAN.putz, 1.0))


## Tageslicht auf dem Boden unter den Oberlichtern, 0 bis etwa 1.
func _from_above(x: float, z: float, reach: float) -> float:
	var sum := 0.0
	for light: Dictionary in _plan.skylights:
		var dx := maxf(absf(x - light.x_m) - light.width_m / 2.0, 0.0)
		var dz := maxf(absf(z - _skew * x / width - (light.z_m - _skew * light.x_m / width)) - light.length_m / 2.0, 0.0)
		if dx < reach * 2.0 and dz < reach * 2.0:
			sum += exp(-(dx * dx + dz * dz) / (reach * reach))
	return minf(sum, 1.3) * _day


## Weicher Schatten unter einem Wagen.
func _car_shadow(car: Array) -> void:
	var half: float = car[3] / 2.0
	var dark := Color(0, 0, 0, 0.62)
	var none := Color(0, 0, 0, 0)
	var x := [car[0] - half - 0.55, car[0] - half + 0.15, car[0] + half - 0.15, car[0] + half + 0.55]
	var z := [car[1] - 0.5, car[1] + 0.25, car[2] - 0.25, car[2] + 0.5]
	for i in 3:
		for k in 3:
			var at := func(a: int, b: int) -> Color: return dark if a in [1, 2] and b in [1, 2] else none
			_shade.blend(Vector3(x[i], 0.012, z[k]), Vector3(x[i + 1], 0.012, z[k]), Vector3(x[i + 1], 0.012, z[k + 1]), Vector3(x[i], 0.012, z[k + 1]), Vector3.UP,
				PackedColorArray([at.call(i, k), at.call(i + 1, k), at.call(i + 1, k + 1), at.call(i, k + 1)]))


## Sonnenlicht durch verglaste Firste: helle Felder mit schmalen Sprossen, an den Seiten weich. Nur am Tag.
func _sun_patch(x: float, z: float, wide: float, long: float, bars: int) -> void:
	if _day < 0.35:
		return
	var light := Color(1.0, 0.96, 0.86, 0.17 * _day)
	var none := Color(1.0, 0.96, 0.86, 0.0)
	var across := [[0.0, 0.22, none, light], [0.22, 0.78, light, light], [0.78, 1.0, light, none]]
	for i in bars:
		var from := z + long * i / bars
		var to := from + long / bars * 0.88
		for part: Array in across:
			var a := x + wide * float(part[0])
			var b := x + wide * float(part[1])
			var lean := func(at: float) -> float: return (at - x) * 0.35
			_shade.blend(_at(a, 0.010, from + lean.call(a)), _at(b, 0.010, from + lean.call(b)), _at(b, 0.010, to + lean.call(b)), _at(a, 0.010, to + lean.call(a)), Vector3.UP,
				PackedColorArray([part[2], part[3], part[3], part[2]]))


func _extinguisher(at: Vector3, facing: float) -> void:
	_paint.rod(at + Vector3(facing * 0.11, 0.55, 0), at + Vector3(facing * 0.11, 1.05, 0), 0.075, Color(0.74, 0.07, 0.07), 8)
	_paint.box(at + Vector3(facing * 0.012, 1.55, 0), Vector3(0.012, 0.24, 0.24), Color(0.74, 0.07, 0.07))


func _finish(style: StringName) -> void:
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.62
	paint.metallic_specular = 0.3
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sheet := paint.duplicate() as StandardMaterial3D
	sheet.albedo_texture = _ribs()
	sheet.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var ground := paint.duplicate() as StandardMaterial3D
	ground.albedo_texture = _tiles() if style == &"workshop_truss" else Surfaces.texture("asphalt_farbe" if style == &"concrete_gable" else "beton_farbe")
	ground.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ground.roughness = 0.5 if style == &"workshop_truss" else 0.8
	var plaster := paint.duplicate() as StandardMaterial3D
	plaster.albedo_texture = Surfaces.texture("putz_farbe")
	plaster.roughness = 0.9
	var tubes := StandardMaterial3D.new()
	tubes.emission_enabled = true
	tubes.emission = Color(1.0, 0.985, 0.94)
	tubes.emission_energy_multiplier = 2.4
	var panes := paint.duplicate() as StandardMaterial3D
	panes.roughness = 0.2
	panes.emission_enabled = true
	panes.emission = Color(0.90, 0.96, 1.0)
	panes.emission_energy_multiplier = lerpf(0.015, 0.98, _day)
	var shade := StandardMaterial3D.new()
	shade.vertex_color_use_as_albedo = true
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.render_priority = -1
	for pair: Array in [[_ground, ground], [_plaster, plaster], [_sheet, sheet], [_paint, paint], [_tubes, tubes], [_panes, panes], [_shade, shade]]:
		if (pair[0] as MeshTools).is_empty():
			continue
		var part := MeshInstance3D.new()
		part.mesh = (pair[0] as MeshTools).build(pair[1])
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)


## Trapezblech von unten, eine Wiederholung je Rippe.
static func _ribs() -> ImageTexture:
	var image := Image.create(32, 4, false, Image.FORMAT_RGB8)
	for x in 32:
		var shade := 1.0 if x < 13 else 0.58 if x < 16 else 0.80 if x < 28 else 0.68
		for y in 4:
			image.set_pixel(x, y, Color(shade, shade, shade))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Rote Bodenfliesen 20 × 10 cm, eine Wiederholung sind 1,6 m.
static func _tiles() -> ImageTexture:
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var image := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for row in 16:
		for column in 8:
			var shade := random.randf_range(0.90, 1.06)
			for y in 16:
				for x in 32:
					var joint := x == 0 or y == 0
					image.set_pixel((column * 32 + x + (16 if row % 2 else 0)) % 256, row * 16 + y, Color(0.72, 0.72, 0.72) if joint else Color(minf(shade, 1.0), minf(shade, 1.0), minf(shade, 1.0)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# --- Erfurt: freitragende Betonbalken, Falttore an beiden Enden ------------------------------------------------------------

func _concrete_beams() -> void:
	const CONCRETE := Color(0.485, 0.46, 0.415)
	const CREAM := Color(0.80, 0.775, 0.70)
	const BLUE_GREY := Color(0.43, 0.475, 0.52)
	const GREEN := Color(0.05, 0.30, 0.22)
	var deck := _profile[0].y - 0.28
	air_light = lerpf(0.34, 0.40, _day)
	var gaps := []
	for light: Dictionary in _plan.skylights:
		gaps.append([light.x_m - light.width_m / 2.0, light.x_m + light.width_m / 2.0, light.z_m - light.length_m / 2.0, light.z_m + light.length_m / 2.0])
		_dome(light, deck, 0.30, CONCRETE)
	_deck(0.28, Color(0.33, 0.32, 0.295), true, gaps)
	for z in _frames:
		_bar(0.0, width, (_clear + deck) / 2.0, z, deck - _clear, 0.34, CONCRETE)
		_bar(0.0, width, _clear + 0.03, z, 0.06, 0.37, CONCRETE.lightened(0.14))
		for x: float in [0.13, width - 0.13]:
			_paint.box(_at(x, 2.1 / 2.0, z), Vector3(0.26, 2.1, 0.42), BLUE_GREY.lightened(0.16))
			_paint.box(_at(x, (2.1 + _clear) / 2.0, z), Vector3(0.26, _clear - 2.1, 0.42), CREAM.lightened(0.10))
	# Wände: links die Trennwand zum anderen Schiff, rechts die Außenwand mit schmalen hohen Fenstern
	for side: Array in [[0.0, 1.0], [width, -1.0]]:
		_side_wall(side[0], side[1], 0.0, 2.1, BLUE_GREY)
		_side_wall(side[0], side[1], 2.1, deck, CREAM)
	for i in range(1, _frames.size(), 3):
		var z := _frames[i] + 1.15
		_panes.quad(_at(width - 0.02, 1.0, z - 0.45), _at(width - 0.02, 1.0, z + 0.45), _at(width - 0.02, 5.0, z + 0.45), _at(width - 0.02, 5.0, z - 0.45), Vector3.LEFT, Color(0.35, 0.40, 0.40))
		for edge: float in [-0.45, 0.0, 0.45]:
			_paint.box(_at(width - 0.05, 3.0, z + edge), Vector3(0.07, 4.1, 0.06), GREEN)
		for y: float in [1.0, 2.3, 3.6, 5.0]:
			_paint.box(_at(width - 0.05, y, z), Vector3(0.07, 0.06, 0.96), GREEN)
	# Falttore je Gleis, dazwischen Stützen, darüber die geschlossene Wand
	for end: Array in [[0.0, 1.0], [length, -1.0]]:
		_end_wall(0.0, width, 4.75, deck, end[0], end[1], CREAM)
		_end_wall(0.0, width, 0.0, 4.75, end[0], end[1], CREAM.darkened(0.15))
		for i in tracks.size():
			_gate(tracks[i], end[0] + 0.03 * end[1], 3.35, 4.7, 4, 4, GREEN, end[1])
			_sign(str(_plan.tracks[i].number), _at(tracks[i], 5.12, end[0] + 0.05 * end[1]), Vector3(0, 0, end[1]), 84, Color.WHITE, Color(0.05, 0.22, 0.55), Vector2(0.56, 0.44))
	_floor("beton", 4.0, Color(0.52, 0.49, 0.435), func(x: float, z: float) -> float:
		return 0.80 + 0.30 * _from_above(x, z, 2.6) + _day * (0.42 * exp(-z / 7.0) + 0.42 * exp(-(length - z) / 7.0) + 0.16 * exp(-(width - x) / 2.5)))
	_rails(Color(0.36, 0.33, 0.30))
	# Schlitzrinnen links und rechts neben dem mittleren Gleis
	for i: int in [1, 2]:
		var x := (tracks[i] + tracks[i + 1]) / 2.0
		_beam(x, 0.002, 0.26, 0.006, Color(0.34, 0.325, 0.30))
		_beam(x, 0.003, 0.19, 0.007, Color(0.155, 0.15, 0.145))
	# Vier Lichtbänder auf Kabelbahnen, dazu Wandleuchten
	var middle := (tracks[1] + tracks[3]) / 2.0
	for x: float in [middle - 6.5, middle - 2.3, middle + 2.3, middle + 6.5]:
		_beam(x, _clear - 0.05, 0.13, 0.05, Color(0.30, 0.30, 0.29))
		for i in _frames.size() + 1:
			_tube(_at(x, _clear - 0.14, (_frames[i - 1] if i > 0 else 0.0) + 3.1), true)
	for side: Array in [[0.45, 1.0], [width - 0.45, -1.0]]:
		_beam(side[0], 4.42, 0.09, 0.05, Color(0.32, 0.32, 0.31))
		for i in _frames.size():
			_tube(_at(side[0], 4.34, _frames[i] + 1.4), true)
			_tube(_at(side[0], 4.34, _frames[i] + 4.5), true)
	# Steckdosen an Stangen, Fluchtwegschilder
	for i in range(0, _frames.size(), 2):
		for x: float in [middle - 5.8, middle - 1.75, middle + 1.75, middle + 5.8]:
			if absf(x - own_x) < 2.5 and _frames[i] > nose_m - 6.0 and _frames[i] < nose_m + 45.0:
				continue          # neben dem eigenen Wagen hochgezogen, dort wird geprüft
			_paint.rod(_at(x, 1.85, _frames[i] + 0.3), _at(x, _clear, _frames[i] + 0.3), 0.016, Color(0.66, 0.67, 0.66), 5)
			_paint.box(_at(x, 1.72, _frames[i] + 0.3), Vector3(0.17, 0.26, 0.17), Color(0.80, 0.63, 0.10))
			_paint.box(_at(x, 1.70, _frames[i] + 0.205), Vector3(0.08, 0.08, 0.02), BLACK)
			solids.append(AABB(_at(x - 0.1, 1.55, _frames[i] + 0.2), Vector3(0.2, 0.35, 0.2)))
	for z: float in [nose_m + 34.0, nose_m + 84.0]:
		_exit_sign(Vector3(middle - 4.1, 3.9, z))
		_exit_sign(Vector3(middle + 4.1, 3.9, z))
	for z: float in [20.0, 70.0, 120.0]:
		_extinguisher(_at(0.0, 0.0, z), 1.0)
		_extinguisher(_at(width, 0.0, z + 8.0), -1.0)
	_wires(_clear)
	# Abgestelltes Material an der Außenwand, wie auf den Fotos
	for i in 5:
		_paint.box(_at(width - 1.0, 0.45, nose_m + 66.0 + 2.2 * i), Vector3(1.1, 0.9 + 0.35 * (i % 3), 1.6), Color(0.62, 0.45, 0.26).darkened(0.08 * (i % 2)))


func _exit_sign(at: Vector3) -> void:
	_paint.box(at, Vector3(0.56, 0.26, 0.03), GREEN_SIGN)
	_paint.box(at + Vector3(0.06, 0, -0.017), Vector3(0.24, 0.05, 0.004), Color.WHITE)
	_paint.box(at + Vector3(-0.14, 0, -0.017), Vector3(0.09, 0.15, 0.004), Color.WHITE)
	for side: float in [-0.2, 0.2]:
		_paint.rod(at + Vector3(side, 0.13, 0), at + Vector3(side, _clear - at.y, 0), 0.008, Color(0.66, 0.67, 0.66), 4)


## Feld aus Lichtkuppeln von unten: Kranz und helle Flächen, geteilt in Kuppeln von höchstens 2,2 m.
func _dome(light: Dictionary, deck: float, curb: float, colour: Color) -> void:
	var half := Vector2(light.width_m, light.length_m) / 2.0
	var x: float = light.x_m
	var z: float = light.z_m
	var columns := ceili(light.width_m / 2.2)
	var rows := ceili(light.length_m / 2.2)
	for i in columns + 1:
		_paint.box(Vector3(x - half.x + light.width_m * i / columns, deck + curb / 2.0, z), Vector3(0.10, curb, light.length_m), colour)
	for i in rows + 1:
		_paint.box(Vector3(x, deck + curb / 2.0, z - half.y + light.length_m * i / rows), Vector3(light.width_m, curb, 0.10), colour)
	_panes.quad(Vector3(x - half.x, deck + curb, z - half.y), Vector3(x + half.x, deck + curb, z - half.y), Vector3(x + half.x, deck + curb, z + half.y), Vector3(x - half.x, deck + curb, z + half.y),
		Vector3.DOWN, Color(0.40, 0.44, 0.46))


# --- Potsdam: Satteldachbinder aus Beton mit runden Öffnungen ---------------------------------------------------------------

func _concrete_gable() -> void:
	const CONCRETE := Color(0.615, 0.59, 0.53)
	const STEEL := Color(0.20, 0.205, 0.215)
	const WALL := Color(0.74, 0.735, 0.71)
	const GREEN := Color(0.03, 0.30, 0.24)
	const YELLOW := Color(0.80, 0.60, 0.08)
	air_light = lerpf(0.30, 0.36, _day)
	var under := 0.26
	var gaps := []
	for light: Dictionary in _plan.skylights:
		gaps.append([light.x_m - light.width_m / 2.0, light.x_m + light.width_m / 2.0, light.z_m - light.length_m / 2.0, light.z_m + light.length_m / 2.0])
		_dome(light, _roof_m(light.x_m) - under - 0.30, 0.42, STEEL.lightened(0.2))
	_deck(under, Color(0.64, 0.615, 0.545), false, gaps)
	var naves := (_profile.size() - 1) / 2
	for nave in naves:
		var left := _profile[nave * 2].x
		var ridge := _profile[nave * 2 + 1].x
		var right := _profile[nave * 2 + 2].x
		for z in _frames:
			_gable_beam(left, ridge, right, z, under, CONCRETE)
		for share: float in [-0.97, -0.667, -0.333, 0.0, 0.333, 0.667, 0.97]:
			var x := ridge + share * (right - ridge if share > 0.0 else ridge - left)
			_beam(x, _roof_m(x) - under - 0.17, 0.05, 0.32, STEEL)
			_beam(x, _roof_m(x) - under - 0.33, 0.17, 0.03, STEEL.lightened(0.06))
		# Einzeln hängende Lampen zwischen den Gleisen
		for i in 4:
			var x := (tracks[nave * 5 + i] + tracks[nave * 5 + i + 1]) / 2.0
			for k in int(length / 6.0):
				_tube(Vector3(x, 5.95, 3.0 + 6.0 * k), true, _roof_m(x) - under - 5.95)
	# Stützen zwischen den Schiffen, Wände mit Fenstern unter der Traufe
	for i in range(1, _profile.size() - 1):
		if _profile[i].y < _profile[i - 1].y:
			for z in _frames:
				_post(_profile[i].x, z, 0.44, 0.44, _clear + 0.1, CONCRETE.darkened(0.06))
	for side: Array in [[0.0, 1.0], [width, -1.0]]:
		_side_wall(side[0], side[1], 0.0, _profile[0].y - under, WALL)
		for k in _frames.size():
			_paint.box(_at(side[0] + side[1] * 0.14, (_clear + 0.1) / 2.0, _frames[k]), Vector3(0.28, _clear + 0.1, 0.44), CONCRETE.darkened(0.06))
			if k % 2 == 0 and _frames[k] > 30.0:
				_window(side[0] + side[1] * 0.02, side[1], 3.3, 4.9, _frames[k] + 3.0, _frames[k] + 9.0, 4, STEEL)
	for end: Array in [[0.0, 1.0], [length, -1.0]]:
		for i in _profile.size() - 1:
			_end_gable(_profile[i], _profile[i + 1], end[0], end[1], under, WALL)
	# Ausfahrt und Einfahrt liegen seitlich: Die Weichen führen durch Falttore in der linken Wand
	for z: float in [4.43, 11.43, length - 4.7, length - 12.7]:
		_paint.box(Vector3(0.02, 2.4, z), Vector3(0.10, 4.9, 4.1), CONCRETE.darkened(0.2))
		_panes.quad(Vector3(0.08, 1.2, z - 1.9), Vector3(0.08, 1.2, z + 1.9), Vector3(0.08, 4.7, z + 1.9), Vector3(0.08, 4.7, z - 1.9), Vector3.RIGHT, Color(0.30, 0.34, 0.34))
		_paint.box(Vector3(0.10, 0.6, z), Vector3(0.06, 1.2, 3.8), GREEN.darkened(0.1))
		for i in 5:
			_paint.box(Vector3(0.12, 2.35, z - 1.9 + 0.95 * i), Vector3(0.08, 4.7, 0.10), GREEN)
		for y: float in [0.08, 1.2, 2.35, 3.5, 4.65]:
			_paint.box(Vector3(0.12, y, z), Vector3(0.07, 0.09, 3.8), GREEN)
		if z < length / 2.0:      # die beiden Tore zum Hof auch von draußen
			_paint.box(Vector3(-0.04, 2.35, z), Vector3(0.04, 4.7, 3.8), Color(0.17, 0.21, 0.24).darkened(0.7 * (1.0 - _day)))
			_paint.box(Vector3(-0.07, 0.6, z), Vector3(0.04, 1.2, 3.8), GREEN.darkened(0.1))
			for i in 5:
				_paint.box(Vector3(-0.09, 2.35, z - 1.9 + 0.95 * i), Vector3(0.06, 4.7, 0.10), GREEN)
			for y: float in [0.08, 1.2, 2.35, 3.5, 4.65]:
				_paint.box(Vector3(-0.09, y, z), Vector3(0.05, 0.09, 3.8), GREEN)
	_floor("asphalt", 3.0, Color(0.26, 0.215, 0.175), func(x: float, z: float) -> float:
		return 0.86 + 0.48 * _from_above(x, z, 4.2) + _day * (0.22 * exp(-x / 3.0) + 0.22 * exp(-(width - x) / 3.0) + (0.8 * exp(-Vector2(x, (z - 7.0) / 1.6).length() / 5.0))))
	_rails(Color(0.34, 0.205, 0.125))
	# Überweg vor den Wagen: helles Feld zwischen gelben Linien
	var cross := nose_m - 2.1
	_paint.box(Vector3(width / 2.0, 0.001, cross), Vector3(width - 0.4, 0.006, 2.0), Color(0.53, 0.515, 0.49))
	for side: float in [-1.06, 1.06]:
		_paint.box(Vector3(width / 2.0, 0.002, cross + side), Vector3(width - 0.4, 0.007, 0.12), YELLOW)
	_rails(Color(0.34, 0.205, 0.125))
	# Gleisnummern an den Bindern, hängende blaue Steckdosen mit Pfeil
	for i in tracks.size():
		for k in _frames.size():
			if _frames[k] > nose_m - 20.0 and _frames[k] < nose_m + 40.0:
				_sign(str(_plan.tracks[i].number), Vector3(tracks[i] - 0.5, _clear + 0.19, _frames[k] - 0.235), Vector3.FORWARD, 62, BLACK, Color(0.66, 0.66, 0.64), Vector2(0.40, 0.30))
	for i in tracks.size() - 1:
		if i % 5 == 4:
			continue
		for k in 6:
			var at := Vector3((tracks[i] + tracks[i + 1]) / 2.0 + 0.55, 3.35, nose_m + 3.0 + 24.0 * k)
			if absf(at.x - own_x) < 3.0 and k < 2:
				continue          # neben dem eigenen Wagen hochgezogen
			_paint.rod(at, Vector3(at.x, _roof_m(at.x) - under, at.z), 0.010, BLACK, 4)
			_paint.box(at, Vector3(0.20, 0.20, 0.20), Color(0.08, 0.24, 0.60))
			_paint.box(at + Vector3(0, -0.12, 0), Vector3(0.15, 0.06, 0.15), Color(0.72, 0.74, 0.76))
			_paint.box(at + Vector3(0, 0.36, 0), Vector3(0.12, 0.34, 0.03), Color(0.78, 0.80, 0.78))
			_paint.box(at + Vector3(0, 0.36, -0.017), Vector3(0.08, 0.10, 0.004), GREEN_SIGN)
	for z: float in [44.0, 104.0, 164.0]:
		_extinguisher(Vector3(0.0, 0.0, z), 1.0)
	_wires(_clear)


## Satteldachbinder: Steg mit fünf runden Öffnungen, breiter Untergurt mit Staub auf der Kante.
func _gable_beam(left: float, ridge: float, right: float, z: float, under: float, colour: Color) -> void:
	const WEB := 0.09
	const SIDES := 10
	var holes := []
	for k: int in [-2, -1, 0, 1, 2]:
		holes.append([ridge + 3.05 * k, [0.52, 0.46, 0.34][absi(k)]])
	var low := _clear + 0.36
	var top := func(x: float) -> float: return _roof_m(x) - under
	var flat := func(x: float, y: float, side: float) -> Vector3: return Vector3(x, y, z + WEB * side)
	var cut := func(a: float, b: float, y0: float, y1: float, y2: float, y3: float) -> void:
		for side: float in [-1.0, 1.0]:
			_paint.quad(flat.call(a, y0, side), flat.call(b, y1, side), flat.call(b, y2, side), flat.call(a, y3, side), Vector3(0, 0, side), colour)
	var at := left
	for hole: Array in holes:
		var centre: float = hole[0]
		var r: float = hole[1]
		var y: float = (low + float(top.call(centre))) / 2.0 + 0.06
		if centre - r > at:
			var stops := [at, centre - r] if at >= ridge or centre - r <= ridge else [at, ridge, centre - r]
			for i in stops.size() - 1:
				cut.call(stops[i], stops[i + 1], low, low, top.call(stops[i + 1]), top.call(stops[i]))
		for i in SIDES:
			var a := PI * (1.0 - float(i) / SIDES)
			var b := PI * (1.0 - float(i + 1) / SIDES)
			var p := Vector2(centre + cos(a) * r, sin(a) * r)
			var q := Vector2(centre + cos(b) * r, sin(b) * r)
			cut.call(p.x, q.x, y + p.y, y + q.y, top.call(q.x), top.call(p.x))
			cut.call(p.x, q.x, low, low, y - q.y, y - p.y)
			for half: float in [-1.0, 1.0]:
				_paint.quad(flat.call(p.x, y + half * p.y, -1.0), flat.call(q.x, y + half * q.y, -1.0), flat.call(q.x, y + half * q.y, 1.0), flat.call(p.x, y + half * p.y, 1.0),
					Vector3(centre - p.x, -half * p.y, 0).normalized() if p.y > 0.0 or centre != p.x else Vector3.RIGHT, colour.lightened(0.12))
		at = centre + r
	cut.call(at, right, low, low, top.call(right), top.call(at))
	_paint.box(Vector3((left + right) / 2.0, _clear + 0.17, z), Vector3(right - left, 0.34, 0.42), colour.lightened(0.05))
	for side: float in [-1.0, 1.0]:
		_paint.quad(Vector3(left, _clear + 0.345, z + side * 0.21), Vector3(right, _clear + 0.345, z + side * 0.21), Vector3(right, low + 0.02, z + side * WEB), Vector3(left, low + 0.02, z + side * WEB),
			Vector3(0, 0.9, side * 0.3).normalized(), Color(0.40, 0.29, 0.20))
	# Obergurt unter der Dachhaut
	for half: Array in [[left, ridge], [ridge, right]]:
		var a := Vector3(half[0], float(top.call(half[0])) - 0.09, z)
		var b := Vector3(half[1], float(top.call(half[1])) - 0.09, z)
		_paint.box((a + b) / 2.0, Vector3(a.distance_to(b), 0.18, 0.32), colour, Basis(Vector3.BACK, atan2(b.y - a.y, b.x - a.x)))


func _end_gable(a: Vector2, b: Vector2, z: float, inward: float, under: float, colour: Color) -> void:
	var top := func(x: float) -> float: return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x)) - under
	for part: Array in _open(a.x, b.x, 0.0, DOOR_HIGH_M + 1.0, _door_x if z < 1.0 else -100.0):
		_face(_plaster, Vector3(part[0], part[2], z), Vector3(part[1], part[2], z), Vector3(part[1], top.call(part[1]), z), Vector3(part[0], top.call(part[0]), z),
			Vector3(0, 0, inward), _plastered(colour), 3.0)


## Fensterband in einer Längswand.
func _window(x: float, facing: float, y0: float, y1: float, z0: float, z1: float, fields: int, frame: Color) -> void:
	_panes.quad(_at(x, y0, z0), _at(x, y0, z1), _at(x, y1, z1), _at(x, y1, z0), Vector3(facing, 0, 0), Color(0.34, 0.38, 0.40))
	for i in fields + 1:
		_paint.box(_at(x + facing * 0.02, (y0 + y1) / 2.0, lerpf(z0, z1, float(i) / fields)), Vector3(0.06, y1 - y0, 0.07), frame)
	for y: float in [y0, y1]:
		_paint.box(_at(x + facing * 0.02, y, (z0 + z1) / 2.0), Vector3(0.07, 0.07, z1 - z0), frame)


# --- Brandenburg an der Havel: offenes Dach auf Fachwerkbindern -------------------------------------------------------------

func _open_truss() -> void:
	const STEEL := Color(0.155, 0.165, 0.165)
	const CONCRETE := Color(0.62, 0.61, 0.575)
	const UNDERSIDE := Color(0.70, 0.68, 0.60)
	const PAVING := Color(0.42, 0.41, 0.39)
	air_light = lerpf(0.24, 0.62, _day)
	sky = Color(0.03, 0.035, 0.05).lerp(Color(0.66, 0.74, 0.82), _day)
	var under := 0.22
	var gaps := []
	for light: Dictionary in _plan.skylights:
		gaps.append([light.x_m - light.width_m / 2.0, light.x_m + light.width_m / 2.0, light.z_m - light.length_m / 2.0, light.z_m + light.length_m / 2.0])
		_lantern(light, under, UNDERSIDE)
	_deck(under, UNDERSIDE, false, gaps)
	var ridge := _profile[1].x
	var nodes := [0.62, 2.55, 4.15, 5.8, 7.45, ridge]
	for z in _frames:
		for side: float in [-1.0, 1.0]:
			var place := func(i: int) -> Vector3:
				var x: float = nodes[i] if side < 0.0 else width - nodes[i]
				return Vector3(x, _clear + 0.07 if i % 2 == 0 else _roof_m(x) - under - 0.20, z)
			for i in nodes.size() - 1:
				_paint.rod(place.call(i), place.call(i + 1), 0.052, STEEL, 4)
			var edge := 0.10 if side < 0.0 else width - 0.10
			var inner := Vector3(ridge, _roof_m(ridge) - under - 0.14, z)
			var outer := Vector3(edge, _roof_m(edge) - under - 0.10, z)
			_paint.box((inner + outer) / 2.0, Vector3(inner.distance_to(outer), 0.16, 0.16), STEEL, Basis(Vector3.BACK, atan2(outer.y - inner.y, outer.x - inner.x)))
			_paint.rod(place.call(0), outer, 0.045, STEEL, 4)
			_post(0.62 if side < 0.0 else width - 0.62, z, 0.34, 0.46, _clear, CONCRETE)
		_bar(0.62, width - 0.62, _clear + 0.07, z, 0.15, 0.16, STEEL)
	# Pfetten, Traufe und Blende
	for i in 9:
		var x := 0.25 + (width - 0.5) * i / 8.0
		_beam(x, _roof_m(x) - under - 0.06, 0.07, 0.12, Color(0.50, 0.49, 0.45))
	for x: float in [-0.05, width + 0.05]:
		_beam(x, _roof_m(clampf(x, 0.0, width)) - 0.12, 0.10, 0.36, Color(0.60, 0.61, 0.60))
	for z: float in [-0.05, length + 0.05]:
		for i in _profile.size() - 1:
			var a := Vector3(_profile[i].x, _profile[i].y - 0.12, z)
			var b := Vector3(_profile[i + 1].x, _profile[i + 1].y - 0.12, z)
			_paint.box((a + b) / 2.0, Vector3(a.distance_to(b) + 0.05, 0.36, 0.10), Color(0.60, 0.61, 0.60), Basis(Vector3.BACK, atan2(b.y - a.y, b.x - a.x)))
	# Gleisnummern am ersten Binder, von außen zu lesen, und dieselben innen
	for i in tracks.size():
		for towards: float in [-1.0, 1.0]:
			_sign(str(_plan.tracks[i].number), Vector3(tracks[i], _clear + 0.18, _frames[0] + 0.12 * towards), Vector3(0, 0, towards), 84, Color.WHITE, BLACK, Vector2(0.46, 0.46))
	# Leuchten unter den Bindern
	for x: float in [1.45, (tracks[1] + tracks[2]) / 2.0, (tracks[2] + tracks[3]) / 2.0, width - 1.45]:
		for i in _frames.size() - 1:
			_tube(Vector3(x, _clear - 0.06, _frames[i] + 1.6), true)
			_tube(Vector3(x, _clear - 0.06, _frames[i] + 4.6), true)
	_floor("beton", 3.0, PAVING, func(x: float, z: float) -> float:
		var open := minf(minf(x, width - x), minf(z, length - z))
		return lerpf(0.95, 0.80 + 0.45 * exp(-open / 3.0) + 0.35 * _from_above(x, z, 2.5), _day))
	_outside(PAVING, STEEL, CONCRETE, UNDERSIDE)
	_rails(Color(0.38, 0.35, 0.31))
	_wires(_clear)


## Aufgesetzte Laterne: Öffnung im Dach mit Lichtbändern an beiden Seiten.
func _lantern(light: Dictionary, under: float, colour: Color) -> void:
	var half: float = light.width_m / 2.0
	var z: float = light.z_m
	var long: float = light.length_m
	for side: float in [-1.0, 1.0]:
		var x: float = light.x_m + side * half
		var base := _roof_m(x) - under
		_panes.quad(Vector3(x, base + 0.12, z - long / 2.0), Vector3(x, base + 0.12, z + long / 2.0), Vector3(x, base + 0.72, z + long / 2.0), Vector3(x, base + 0.72, z - long / 2.0), Vector3(-side, 0, 0), Color(0.40, 0.44, 0.46))
		_paint.box(Vector3(x, base + 0.06, z), Vector3(0.08, 0.14, long), Color(0.40, 0.40, 0.38))
		for i in int(long / 2.0) + 1:
			_paint.box(Vector3(x - side * 0.02, base + 0.42, z - long / 2.0 + 2.0 * i), Vector3(0.05, 0.62, 0.05), Color(0.40, 0.40, 0.38))
	var high := _roof_m(light.x_m) - under + 0.66
	_face(_sheet, Vector3(light.x_m - half, high, z - long / 2.0), Vector3(light.x_m - half, high, z + long / 2.0), Vector3(light.x_m + half, high, z + long / 2.0), Vector3(light.x_m + half, high, z - long / 2.0), Vector3.DOWN, colour)


## Hof rund um die offene Halle: Pflaster, Wiese, das Busdach daneben und Bäume. Vereinfacht, nur die Lage von Dach und Wiese ist belegt.
func _outside(paving: Color, steel: Color, concrete: Color, underside: Color) -> void:
	var light := lerpf(0.35, 1.18, _day)
	var stone := Color(paving.r * light, paving.g * light, paving.b * light)
	var grass := Color(0.20, 0.25, 0.10) * lerpf(0.25, 1.0, _day)
	var plate := func(x0: float, x1: float, z0: float, z1: float, colour: Color) -> void:
		_paint.quad(Vector3(x0, -0.01, z0), Vector3(x1, -0.01, z0), Vector3(x1, -0.01, z1), Vector3(x0, -0.01, z1), Vector3.UP, colour)
	plate.call(-60.0, width + 2.4, -34.0, length + 30.0, stone)
	# Nahe der Ausfahrt mit Textur, dort kommt der Fahrer herein
	var near := stone / MEAN.beton
	_ground.blend(Vector3(-30.0, -0.006, -34.0), Vector3(width + 2.4, -0.006, -34.0), Vector3(width + 2.4, -0.006, 0.0), Vector3(-30.0, -0.006, 0.0), Vector3.UP,
		PackedColorArray([near, near, near, near]), Vector2(-30.0, -34.0), 3.0)
	plate.call(-90.0, 110.0, -120.0, -34.0, grass)
	plate.call(width + 2.4, 110.0, -34.0, length + 30.0, grass)
	plate.call(-90.0, 110.0, length + 30.0, length + 130.0, grass)
	for line: Array in _plan.get("yard", {}).get("lines", []):
		_rail_pair(_smooth(line), Color(0.36, 0.33, 0.29) * Color(light, light, light), null, 0.002)
	# Busdach links, im Luftbild 61 m lang ab Höhe der Ausfahrt
	for z in range(-6, 56, 6):
		_paint.box(Vector3(-5.6, 2.3, z), Vector3(0.36, 4.6, 0.46), concrete)
		_paint.box(Vector3(-15.0, 4.75, z), Vector3(19.0, 0.16, 0.16), steel)
		_paint.box(Vector3(-15.0, 5.5, z), Vector3(19.0, 0.16, 0.16), steel)
		for k in 6:
			_paint.rod(Vector3(-5.6 - 3.1 * k, 4.75 if k % 2 == 0 else 5.5, z), Vector3(-8.7 - 3.1 * k, 5.5 if k % 2 == 0 else 4.75, z), 0.05, steel, 4)
	_paint.box(Vector3(-15.0, 5.75, 23.0), Vector3(21.0, 0.30, 62.0), underside.darkened(0.25))
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var places: Array[Vector3] = []
	for i in 44:
		var x := random.randf_range(width + 13.0, width + 45.0) if i < 30 else random.randf_range(-60.0, 75.0)
		places.append(Vector3(x, 0, random.randf_range(-30.0, length + 35.0) if i < 30 else random.randf_range(-90.0, -52.0)))
	_grove(places, random)


# --- Frankfurt (Oder): grüne Fachwerkbinder, verglaste Firste ---------------------------------------------------------------

func _green_truss() -> void:
	const GREEN := Color(0.025, 0.36, 0.23)
	const PANEL := Color(0.62, 0.635, 0.62)
	const WALL := Color(0.56, 0.58, 0.56)
	air_light = lerpf(0.30, 0.50, _day)
	var deck := _profile[0].y - 0.30
	var gaps := []
	for light: Dictionary in _plan.skylights:
		var shift: float = _skew * light.x_m / width
		gaps.append([light.x_m - light.width_m / 2.0, light.x_m + light.width_m / 2.0, light.z_m - shift - light.length_m / 2.0, light.z_m - shift + light.length_m / 2.0])
		_glass_ridge(light, deck, GREEN)
	_deck(0.30, PANEL, true, gaps)
	# Binder: Unter- und Obergurt, dazwischen V-Streben, deren Spitzen an den Kanten der Firste hängen
	var module := 7.3
	var half := module / 4.0
	for z in _frames:
		_bar(0.0, width, _clear + 0.11, z, 0.22, 0.20, GREEN)
		_bar(0.0, width, _clear + 0.005, z, 0.02, 0.24, GREEN.lightened(0.08))
		_bar(0.0, width, deck - 0.12, z, 0.16, 0.16, GREEN)
		var x := -0.15
		var low := false
		while x < width:
			var next := minf(x + half * 1.0, width)
			_paint.rod(_at(maxf(x, 0.0), _clear + 0.2 if low else deck - 0.16, z), _at(next, deck - 0.16 if low else _clear + 0.2, z), 0.062, GREEN, 4)
			low = not low
			x += half
	for light: Dictionary in _plan.skylights:
		for side: float in [-1.0, 1.0]:
			_beam(light.x_m + side * (light.width_m / 2.0 + 0.08), deck - 0.10, 0.14, 0.20, GREEN)
	for x: float in [3.6, 10.8, 18.1, 25.4]:
		_beam(x, deck - 0.07, 0.10, 0.14, GREEN)
	# Wände aus Profilblech mit grünen Stützen
	for side: Array in [[0.0, 1.0], [width, -1.0]]:
		_side_wall(side[0], side[1], 0.0, 1.0, Color(0.50, 0.49, 0.46))
		_side_wall(side[0], side[1], 1.0, deck, WALL, _sheet, 0.25)
		_beam(side[0] + side[1] * 0.06, 2.9, 0.10, 0.12, GREEN)
		for i in range(1, _frames.size(), 2):
			_paint.box(_at(side[0] + side[1] * 0.14, _clear / 2.0, _frames[i]), Vector3(0.24, _clear, 0.22), GREEN)
	for i in range(3, _frames.size() - 3, 6):
		_window(0.02, 1.0, 2.9, 4.5, _frames[i] + 0.3, _frames[i] + 7.5, 6, GREEN)
	for end: Array in [[0.0, 1.0], [length, -1.0]]:
		_end_wall(0.0, width, 4.65, deck, end[0], end[1], WALL, _sheet, 0.25)
		_end_wall(0.0, width, 0.0, 4.65, end[0], end[1], WALL.darkened(0.25), _sheet, 0.25)
		for x in tracks:
			_gate(x, end[0] + 0.03 * end[1], 3.15, 4.6, 4, 5, GREEN, end[1])
	# Lampen quer zum Gleis unter jedem zweiten Binder
	for i in range(0, _frames.size(), 2):
		for k in tracks.size() - 1:
			var at := _at((tracks[k] + tracks[k + 1]) / 2.0, _clear - 0.34, _frames[i])
			_paint.box(at + Vector3(0, 0.045, 0), Vector3(1.5, 0.05, 0.15), Color(0.74, 0.75, 0.74), _turn)
			_tubes.box(at, Vector3(1.5, 0.05, 0.13), Color.WHITE, _turn)
			for side: float in [-0.5, 0.5]:
				_paint.rod(at + _turn * Vector3(side, 0.05, 0), at + _turn * Vector3(side * 0.7, 0.36, 0), 0.006, BLACK, 4)
	# Rohre und Kabelbahn
	_beam(5.0, _clear + 0.42, 0.16, 0.16, Color(0.52, 0.53, 0.54))
	_beam(5.25, _clear + 0.42, 0.10, 0.10, Color(0.60, 0.60, 0.60))
	_beam(12.2, _clear + 0.34, 0.30, 0.06, Color(0.44, 0.45, 0.45))
	_floor("beton", 3.5, Color(0.335, 0.298, 0.255), func(x: float, z: float) -> float:
		var along := z - _skew * x / width
		return 0.82 + 0.34 * _from_above(x, z, 2.4) + _day * (0.35 * exp(-along / 5.0) + 0.35 * exp(-(length - along) / 5.0)))
	for light: Dictionary in _plan.skylights:
		for k in 6:
			_sun_patch(light.x_m + 1.4, 6.0 + 21.0 * k, 2.3, 7.5, 9)
	for i in int(length / 7.9):
		_bar(0.0, width, 0.002, 7.9 * i + 2.0, 0.004, 0.025, Color(0.24, 0.215, 0.19))
	_rails(Color(0.34, 0.30, 0.255))
	for z: float in [30.0, 75.0]:
		_extinguisher(_at(0.0, 0.0, z), 1.0)
		_extinguisher(_at(width, 0.0, z), -1.0)
	_wires(_clear)


## Verglaster First längs der Halle.
func _glass_ridge(light: Dictionary, deck: float, green: Color) -> void:
	var half: float = light.width_m / 2.0
	var shift: float = _skew * light.x_m / width
	var z0: float = light.z_m - shift - light.length_m / 2.0
	var z1: float = z0 + light.length_m
	var high := deck + 0.85
	for side: float in [-1.0, 1.0]:
		var x: float = light.x_m + side * half
		_panes.quad(_at(x, deck, z0), _at(x, deck, z1), _at(light.x_m, high, z1), _at(light.x_m, high, z0), Vector3(-side * 0.58, -0.81, 0), Color(0.42, 0.46, 0.47))
		for i in int(light.length_m / 0.99) + 1:
			_paint.rod(_at(x, deck - 0.02, z0 + 0.99 * i), _at(light.x_m, high - 0.02, z0 + 0.99 * i), 0.022, Color(0.72, 0.74, 0.73), 4)
	_paint.box(_at(light.x_m, high - 0.03, (z0 + z1) / 2.0), Vector3(0.10, 0.08, light.length_m), Color(0.72, 0.74, 0.73))
	for z: float in [z0, z1]:
		_paint.triangle(_at(light.x_m - half, deck, z), _at(light.x_m + half, deck, z), _at(light.x_m, high, z), Vector3(0, 0, 1.0 if z == z0 else -1.0), green.lightened(0.1))


# --- Cottbus: Werkstatt mit quer liegenden Oberlichtern ---------------------------------------------------------------------

func _workshop() -> void:
	const PLASTER := Color(0.66, 0.67, 0.68)
	const PILLAR := Color(0.47, 0.48, 0.50)
	const WHITE := Color(0.78, 0.785, 0.78)
	const DARK := Color(0.20, 0.20, 0.215)
	const ZINC := Color(0.56, 0.58, 0.60)
	air_light = lerpf(0.34, 0.54, _day)
	var under := 0.30
	var gaps := []
	for light: Dictionary in _plan.skylights:
		gaps.append([light.x_m - light.width_m / 2.0, light.x_m + light.width_m / 2.0, light.z_m - light.length_m / 2.0, light.z_m + light.length_m / 2.0])
		_cross_ridge(light, _profile[1].y - under, DARK)
	_deck(under, Color(0.55, 0.55, 0.53), false, gaps)
	for i in 6:
		var x := lerpf(_profile[1].x, _profile[2].x, i / 5.0)
		_beam(x, _profile[1].y - under - 0.11, 0.10, 0.22, DARK)
	# Wände: links grauer Putz mit Pfeilern, rechts weiße Ziegel mit kleinen Fenstern, darüber auf beiden Seiten hohe Glasbänder
	var band := _profile[1].y - 0.35
	_side_wall(0.0, 1.0, 0.0, band, PLASTER)
	_side_wall(width, -1.0, 0.0, band, WHITE)
	for side: Array in [[0.0, 1.0], [width, -1.0]]:
		_paint.box(_at(side[0] + side[1] * 0.09, band - 0.62, length / 2.0), Vector3(0.18, 1.24, length), PILLAR.lightened(0.14 if side[1] > 0.0 else 0.38))
		_window(side[0] + side[1] * 0.05, side[1], band + 0.05, _profile[0].y - under - 0.05, 0.2, length - 0.2, int(length / 1.2), ZINC)
		for z in _frames:
			_paint.box(_at(side[0] + side[1] * 0.20, band / 2.0, z), Vector3(0.40, band, 0.46), PILLAR if side[1] > 0.0 else PILLAR.lightened(0.30))
	for i in range(0, _frames.size() - 1):
		_window(width - 0.03, -1.0, 3.75, 4.75, _frames[i] + 1.6, _frames[i] + 2.9, 1, ZINC)
		if i % 3 == 1:
			_window(width - 0.03, -1.0, 0.1, 2.5, _frames[i] + 1.0, _frames[i] + 4.6, 4, ZINC)
	# Stirnwände: an der Ausfahrt hohe verglaste Tore, hinten geschlossen
	for end: Array in [[0.0, 1.0], [length, -1.0]]:
		for i in _profile.size() - 1:
			_end_gable(_profile[i], _profile[i + 1], end[0], end[1], under, PLASTER)
	for x in tracks:
		_gate(x, 0.04, 3.9, 5.2, 4, 5, ZINC, 1.0)
	_floor("fliesen", 1.6, Color(0.335, 0.185, 0.135), func(x: float, z: float) -> float:
		return 0.84 + 0.20 * _from_above(x, z, 2.6) + _day * (0.34 * exp(-z / 6.0) + 0.16 * exp(-x / 3.0) + 0.16 * exp(-(width - x) / 3.0)))
	_rails(Color(0.44, 0.43, 0.42), Color(0.40, 0.39, 0.38))
	# Dacharbeitsbühnen zwischen den Gleisen: verzinkte Roste auf dunklen Trägern
	var stop: float = _plan.tracks[int(_plan.stand.track)].line[-1][1]
	gallery = PackedFloat64Array([nose_m - 3.4, stop, own_x + 3.05, own_x + 4.62])
	_gallery(gallery[0], stop, gallery[2], gallery[3], ZINC, DARK)
	_gallery(gallery[0], stop, tracks[2] + 1.5, tracks[3] - 1.5, ZINC, DARK)
	# Spinde und Schränke unter der Bühne, weiter hinten Werkbänke
	for i in 9:
		_paint.box(_at(gallery[3] - 0.30, 0.95, nose_m + 13.0 + 1.25 * i), Vector3(0.50, 1.9, 1.2), Color(0.50, 0.53, 0.56) if i % 4 else Color(0.70, 0.68, 0.60))
	solids.append(AABB(_at(gallery[3] - 0.56, 0.0, nose_m + 12.3), Vector3(0.55, 1.9, 11.4)))
	# Deckenstrahlplatten über der Bühne, darunter Leuchten
	for i in range(1, _frames.size(), 1):
		for x: float in [own_x + 3.4, tracks[3] - 2.4]:
			for k in 4:
				_paint.box(_at(x - 0.36 + 0.24 * k, 5.75, _frames[i] - 3.0), Vector3(0.20, 0.03, 2.9), Color(0.76, 0.77, 0.76))
			_tube(_at(x, 2.95, _frames[i] - 3.0), true)
	_beam(own_x + 1.35, 6.05, 0.24, 0.24, Color(0.66, 0.67, 0.68))
	# Halle hinter den Gleisenden: Material und der gelbe Kran
	_paint.box(_at(width / 2.0, 5.62, stop + 9.0), Vector3(width - 6.5, 0.34, 0.30), Color(0.82, 0.62, 0.12))
	for i in 7:
		_paint.box(_at(4.0 + 2.9 * i, 0.55, stop + 5.0 + 1.3 * (i % 3)), Vector3(1.7, 1.1, 1.1), [Color(0.36, 0.40, 0.43), Color(0.56, 0.45, 0.28), Color(0.20, 0.33, 0.28)][i % 3])
	for i in range(2, _frames.size(), 4):
		_extinguisher(_at(0.42, 0.0, _frames[i]), 1.0)
	_wires(5.95)


## Oberlicht quer zur Halle: verglaster First, darunter ein weißes Dreigurtfachwerk aus Rohren.
func _cross_ridge(light: Dictionary, deck: float, dark: Color) -> void:
	const TUBE := Color(0.76, 0.77, 0.77)
	var x0: float = light.x_m - light.width_m / 2.0
	var x1: float = light.x_m + light.width_m / 2.0
	var half: float = light.length_m / 2.0
	var high := deck + 0.80
	for side: float in [-1.0, 1.0]:
		var z: float = light.z_m + side * half
		_panes.quad(Vector3(x0, deck + 0.05, z), Vector3(x1, deck + 0.05, z), Vector3(x1, high, light.z_m), Vector3(x0, high, light.z_m), Vector3(0, -0.8, -side * 0.6), Color(0.42, 0.46, 0.47))
		_paint.box(Vector3((x0 + x1) / 2.0, deck - 0.06, z + side * 0.05), Vector3(x1 - x0, 0.26, 0.12), dark)
	for x: float in [x0, x1]:
		_paint.triangle(Vector3(x, deck, light.z_m - half), Vector3(x, deck, light.z_m + half), Vector3(x, high, light.z_m), Vector3(1.0 if x == x0 else -1.0, 0, 0), TUBE.darkened(0.2))
	_paint.rod(Vector3(x0 - 0.4, _clear + 0.06, light.z_m), Vector3(x1 + 0.4, _clear + 0.06, light.z_m), 0.058, TUBE, 7)
	var count := 10
	for i in count:
		var a := lerpf(x0, x1, float(i) / count)
		var b := lerpf(x0, x1, float(i + 1) / count)
		for side: float in [-1.0, 1.0]:
			var z: float = light.z_m + side * half
			_paint.rod(Vector3(a, deck - 0.05, z), Vector3((a + b) / 2.0, _clear + 0.08, light.z_m), 0.034, TUBE, 5)
			_paint.rod(Vector3((a + b) / 2.0, _clear + 0.08, light.z_m), Vector3(b, deck - 0.05, z), 0.034, TUBE, 5)


func _gallery(z0: float, z1: float, x0: float, x1: float, zinc: Color, dark: Color) -> void:
	const FLOOR := 3.29
	var middle := (z0 + z1) / 2.0
	_paint.box(Vector3((x0 + x1) / 2.0, FLOOR - 0.02, middle), Vector3(x1 - x0, 0.04, z1 - z0), zinc.darkened(0.25))
	for x: float in [x0 + 0.06, x1 - 0.06]:
		_paint.box(Vector3(x, FLOOR - 0.17, middle), Vector3(0.10, 0.26, z1 - z0), zinc if x < (x0 + x1) / 2.0 else dark)
		for y: float in [0.12, 0.55, 1.05]:
			_paint.box(Vector3(x, FLOOR + y, middle), Vector3(0.045, 0.05 if y > 0.2 else 0.14, z1 - z0), zinc)
	for i in int((z1 - z0) / 1.5) + 1:
		for x: float in [x0 + 0.06, x1 - 0.06]:
			_paint.box(Vector3(x, FLOOR + 0.52, z0 + 1.5 * i), Vector3(0.05, 1.06, 0.05), zinc)
		_paint.box(Vector3((x0 + x1) / 2.0, FLOOR - 0.14, z0 + 1.5 * i), Vector3(x1 - x0, 0.16, 0.08), dark)
	for i in int((z1 - z0) / 6.0) + 1:
		var z := minf(z0 + 0.6 + 6.0 * i, z1 - 0.2)
		_paint.box(Vector3(x1 - 0.22, (FLOOR - 0.3) / 2.0, z), Vector3(0.20, FLOOR - 0.3, 0.20), dark)
		solids.append(AABB(Vector3(x1 - 0.32, 0, z - 0.1), Vector3(0.2, FLOOR, 0.2)))
