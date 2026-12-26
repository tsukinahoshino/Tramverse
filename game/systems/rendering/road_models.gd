extends RefCounted
## Straßenfahrzeuge ohne Vorbild und ohne Zeichen von Herstellern oder Behörden. -z ist vorn, Ursprung am Boden in der Mitte. Die Maße
## passen zu LENGTH und WIDTH in systems/simulation/road_traffic.gd. Die Bedeutung des Alphakanals steht in shaders/traffic.gdshader.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const PAINT := Color(1, 1, 1, 1.0)
const GLASS := Color(0.05, 0.06, 0.075, 0.1)
const BLACK := Color(0.055, 0.055, 0.06, 0.0)
const PLASTIC := Color(0.12, 0.12, 0.13, 0.0)
const RIM := Color(0.62, 0.63, 0.65, 0.0)
const LAMP := Color(1.0, 0.96, 0.86, 0.5)
const RED := Color(0.72, 0.03, 0.03, 0.3)
const AMBER_L := Color(1.0, 0.50, 0.05, 0.35)
const AMBER_R := Color(1.0, 0.50, 0.05, 0.40)
const BLUE_A := Color(0.10, 0.22, 0.75, 0.60)
const BLUE_B := Color(0.10, 0.22, 0.75, 0.65)
const WHITE := Color(0.74, 0.74, 0.72, 0.2)
const SIGNAL_RED := Color(0.62, 0.03, 0.03, 0.2)
const DEEP_BLUE := Color(0.03, 0.14, 0.42, 0.2)
const SILVER := Color(0.52, 0.54, 0.56, 0.2)
const YELLOW := Color(0.86, 0.90, 0.10, 0.2)


## Körper aus einem Seitenriss (z, y): unten breite wide, oberhalb von belt bis top schmaler werdend auf narrow. glazed: Kanten aus Glas.
static func _shell(kit: MeshTools, outline: Array, wide: float, narrow: float, belt: float, top: float, colour: Color, glazed: Array = []) -> void:
	var points := PackedVector2Array(outline)
	var half := func(y: float) -> float: return lerpf(wide, narrow, clampf((y - belt) / maxf(top - belt, 0.01), 0.0, 1.0)) / 2.0
	var order := Geometry2D.triangulate_polygon(points)
	var lean := Vector2(1.0, (wide - narrow) / 2.0 / maxf(top - belt, 0.01)).normalized()
	for side: float in [-1.0, 1.0]:
		for i in range(0, order.size(), 3):
			var corner := []
			for k in 3:
				var p := points[order[i + k]]
				corner.append(Vector3(side * half.call(p.y), p.y, p.x))
			kit.triangle(corner[0], corner[1], corner[2], Vector3(side * lean.x, lean.y, 0), colour)
	var middle := Vector2.ZERO
	for p in points:
		middle += p / points.size()
	for i in points.size():
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var normal := (b - a).orthogonal().normalized()
		if normal.dot((a + b) / 2.0 - middle) < 0.0:
			normal = -normal
		var x: float = half.call(a.y)
		var y: float = half.call(b.y)
		kit.quad(Vector3(-x, a.y, a.x), Vector3(x, a.y, a.x), Vector3(y, b.y, b.x), Vector3(-y, b.y, b.x), Vector3(0, normal.y, normal.x), GLASS if i in glazed else colour)


## Seitenfenster: dunkle Fläche knapp vor der Karosserie, gleiche Neigung wie _shell.
static func _window(kit: MeshTools, outline: Array, wide: float, narrow: float, belt: float, top: float, colour := GLASS) -> void:
	var points := PackedVector2Array(outline)
	var order := Geometry2D.triangulate_polygon(points)
	for side: float in [-1.0, 1.0]:
		for i in range(0, order.size(), 3):
			var corner := []
			for k in 3:
				var p := points[order[i + k]]
				corner.append(Vector3(side * (lerpf(wide, narrow, clampf((p.y - belt) / maxf(top - belt, 0.01), 0.0, 1.0)) / 2.0 + 0.008), p.y, p.x))
			kit.triangle(corner[0], corner[1], corner[2], Vector3(side, 0.1, 0).normalized(), colour)


static func _wheels(kit: MeshTools, wide: float, rows: Array, radius: float, breadth := 0.21) -> void:
	for z: float in rows:
		for side: float in [-1.0, 1.0]:
			var out := side * wide / 2.0
			kit.rod(Vector3(out - side * breadth, radius, z), Vector3(out + side * 0.01, radius, z), radius, BLACK, 16)
			kit.rod(Vector3(out, radius, z), Vector3(out + side * 0.018, radius, z), radius * 0.62, RIM, 12)
			kit.rod(Vector3(out, radius, z), Vector3(out + side * 0.026, radius, z), radius * 0.20, PLASTIC, 8)


## Scheinwerfer, Rücklichter, Blinker und Kennzeichenflächen.
static func _lamps(kit: MeshTools, front: float, back: float, x: float, front_y: float, back_y: float, size: Vector2) -> void:
	for side: float in [-1.0, 1.0]:
		var amber := AMBER_L if side < 0.0 else AMBER_R
		kit.box(Vector3(side * x, front_y, front), Vector3(size.x, size.y, 0.05), LAMP)
		kit.box(Vector3(side * (x + size.x * 0.62), front_y, front + 0.04), Vector3(size.x * 0.3, size.y, 0.10), amber)
		kit.box(Vector3(side * x, back_y, back), Vector3(size.x, size.y, 0.05), RED)
		kit.box(Vector3(side * (x + size.x * 0.62), back_y, back - 0.04), Vector3(size.x * 0.3, size.y, 0.10), amber)
	for z: float in [front - 0.012, back + 0.012]:
		kit.box(Vector3(0, front_y - 0.22, z), Vector3(0.52, 0.11, 0.03), WHITE)


static func _mirrors(kit: MeshTools, x: float, y: float, z: float, size: Vector3) -> void:
	for side: float in [-1.0, 1.0]:
		kit.box(Vector3(side * (x + size.x / 2.0), y, z), size, PLASTIC)


## Balken mit Blaulicht quer auf dem Dach.
static func _beacon(kit: MeshTools, y: float, z: float, wide: float) -> void:
	kit.box(Vector3(0, y + 0.02, z), Vector3(wide, 0.05, 0.24), PLASTIC)
	kit.box(Vector3(-wide * 0.29, y + 0.10, z), Vector3(wide * 0.40, 0.12, 0.22), BLUE_A)
	kit.box(Vector3(wide * 0.29, y + 0.10, z), Vector3(wide * 0.40, 0.12, 0.22), BLUE_B)


static func _stripe(kit: MeshTools, wide: float, y: float, high: float, from: float, to: float, colour: Color) -> void:
	for side: float in [-1.0, 1.0]:
		kit.box(Vector3(side * (wide / 2.0 + 0.004), y, (from + to) / 2.0), Vector3(0.012, high, to - from), colour)


## shape 0 Kompaktwagen, 1 Limousine, 2 Geländewagen
static func car(material: Material, shape: int, colour := PAINT, urgent := false) -> ArrayMesh:
	var kit := MeshTools.new()
	var wide := 1.80
	var tall: float = [1.46, 1.42, 1.66][shape]
	var belt: float = [0.94, 0.92, 1.04][shape]
	var floor_y: float = [0.24, 0.22, 0.32][shape]
	var nose: float = -2.25
	var tail := 2.25
	kit.box(Vector3(0, floor_y + 0.10, 0), Vector3(wide - 0.16, 0.16, 4.1), PLASTIC)
	var hood: float = belt - 0.10
	_shell(kit, [Vector2(nose + 0.05, floor_y + 0.06), Vector2(nose, floor_y + 0.26), Vector2(nose + 0.05, hood - 0.16), Vector2(nose + 0.30, hood - 0.04), Vector2(-1.02, belt), Vector2(tail - 0.35, belt + 0.02),
		Vector2(tail - 0.04, belt - 0.06), Vector2(tail, floor_y + 0.30), Vector2(tail - 0.05, floor_y + 0.06)], wide, wide - 0.10, belt - 0.25, belt, colour)
	var rear: float = [1.98, 1.30, 2.02][shape]        # Fuß und Oberkante der Heckscheibe
	var drop: float = [1.45, 0.72, 1.70][shape]
	var cabin := [Vector2(-1.08, belt - 0.01), Vector2(-0.32, tall - 0.05), Vector2(0.05, tall), Vector2(drop - 0.25, tall), Vector2(drop, tall - 0.05), Vector2(rear, belt - 0.01)]
	_shell(kit, cabin, wide - 0.12, wide - 0.50, belt, tall, colour, [0, 4])
	_window(kit, [Vector2(-0.84, belt + 0.04), Vector2(-0.26, tall - 0.10), Vector2(0.42, tall - 0.07), Vector2(0.42, belt + 0.04)], wide - 0.12, wide - 0.50, belt, tall)
	_window(kit, [Vector2(0.50, belt + 0.04), Vector2(0.50, tall - 0.07), Vector2(drop - 0.10, tall - 0.10), Vector2(rear - 0.28, belt + 0.04)], wide - 0.12, wide - 0.50, belt, tall)
	# Kühler, Stoßfänger, Türfugen, Griffe
	kit.box(Vector3(0, hood - 0.23, nose + 0.005), Vector3(0.82, 0.13, 0.05), BLACK)
	kit.box(Vector3(0, floor_y + 0.14, nose + 0.01), Vector3(1.40, 0.13, 0.07), BLACK)
	kit.box(Vector3(0, floor_y + 0.14, tail - 0.01), Vector3(1.46, 0.15, 0.07), PLASTIC)
	for z: float in [-0.86, 0.46, 1.32]:
		_stripe(kit, wide - 0.005, (belt + floor_y) / 2.0 + 0.05, belt - floor_y - 0.30, z - 0.006, z + 0.006, PLASTIC)
	for z: float in [0.28, 1.14]:
		_stripe(kit, wide - 0.06, belt - 0.09, 0.025, z - 0.09, z + 0.09, PLASTIC)
	var radius: float = [0.31, 0.32, 0.36][shape]
	for z: float in [-1.36, 1.34]:                       # Radkästen
		for side: float in [-1.0, 1.0]:
			kit.rod(Vector3(side * (wide / 2.0 - 0.25), radius + 0.02, z), Vector3(side * (wide / 2.0 + 0.004), radius + 0.02, z), radius + 0.055, BLACK, 18)
	_wheels(kit, wide + 0.01, [-1.36, 1.34], radius)
	_lamps(kit, nose + 0.035, tail - 0.02, 0.64, hood - 0.19, belt - 0.17, Vector2(0.30, 0.13))
	_mirrors(kit, wide / 2.0 - 0.06, belt + 0.07, -0.72, Vector3(0.18, 0.12, 0.10))
	if urgent:
		_stripe(kit, wide, belt - 0.22, 0.20, -2.0, 2.0, DEEP_BLUE)
		_stripe(kit, wide, belt - 0.36, 0.05, -2.0, 2.0, YELLOW)
		_beacon(kit, tall, 0.25, 1.16)
	return kit.build(material)


## Kastenwagen und Rettungswagen. box_high > 0: eigener Koffer hinter der Kabine.
static func van(material: Material, urgent: bool) -> ArrayMesh:
	var kit := MeshTools.new()
	var body := WHITE if urgent else PAINT
	var long := 6.2 if urgent else 5.6
	var wide := 2.0
	var nose := -long / 2.0
	var tail := long / 2.0
	var tall := 2.35
	var cabin_end := nose + 2.25
	kit.box(Vector3(0, 0.36, 0), Vector3(wide - 0.2, 0.22, long - 0.3), PLASTIC)
	var end := cabin_end if urgent else tail
	_shell(kit, [Vector2(nose + 0.04, 0.32), Vector2(nose, 0.60), Vector2(nose + 0.08, 0.98), Vector2(nose + 0.75, 1.26), Vector2(nose + 1.45, tall - 0.12), Vector2(nose + 1.85, tall), Vector2(end - 0.06, tall), Vector2(end, tall - 0.1), Vector2(end, 0.32)],
		wide, wide - 0.26, 1.2, tall, body, [3])
	_window(kit, [Vector2(nose + 0.92, 1.30), Vector2(nose + 1.40, 1.98), Vector2(nose + 2.05, 1.98), Vector2(nose + 2.05, 1.28)], wide, wide - 0.26, 1.2, tall)
	if urgent:
		var top := 2.72
		var box_wide := 2.12
		kit.box(Vector3(0, (top + 0.50) / 2.0, (cabin_end + tail) / 2.0 + 0.02), Vector3(box_wide, top - 0.50, tail - cabin_end - 0.04), body)
		_shell(kit, [Vector2(cabin_end - 0.9, tall - 0.04), Vector2(cabin_end + 0.02, top), Vector2(cabin_end + 0.02, tall - 0.04)], wide - 0.3, wide - 0.3, 0.0, top, body)
		_stripe(kit, box_wide, 1.12, 0.42, cabin_end + 0.05, tail - 0.05, SIGNAL_RED)
		_stripe(kit, box_wide, 0.84, 0.07, cabin_end + 0.05, tail - 0.05, YELLOW)
		_stripe(kit, wide, 0.98, 0.26, nose + 0.55, cabin_end, SIGNAL_RED)
		_stripe(kit, box_wide, 2.05, 0.46, cabin_end + 0.9, cabin_end + 2.0, GLASS)
		_stripe(kit, box_wide + 0.004, 1.65, 1.9, cabin_end + 0.62, cabin_end + 0.635, PLASTIC)
		for side: float in [-1.0, 1.0]:          # Hecktüren mit Fenster und Schrägstreifen
			kit.box(Vector3(side * 0.52, 2.0, tail + 0.004), Vector3(0.66, 0.52, 0.02), GLASS)
			kit.box(Vector3(side * 0.52, 1.10, tail + 0.004), Vector3(0.92, 0.42, 0.02), SIGNAL_RED)
			kit.box(Vector3(side * 0.90, top - 0.16, tail + 0.01), Vector3(0.18, 0.12, 0.04), BLUE_A if side < 0.0 else BLUE_B)
		kit.box(Vector3(0, 0.56, tail + 0.05), Vector3(1.9, 0.14, 0.14), PLASTIC)
		_beacon(kit, tall + 0.06, nose + 1.66, 1.5)
	else:
		_stripe(kit, wide, 0.72, 0.10, nose + 0.6, tail - 0.1, PLASTIC)
		for z: float in [nose + 2.14, nose + 3.30]:
			_stripe(kit, wide - 0.01, 1.05, 1.3, z - 0.006, z + 0.006, PLASTIC)
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(side * 0.44, 1.72, tail + 0.002), Vector3(0.62, 0.52, 0.02), GLASS)
	kit.box(Vector3(0, 0.76, nose - 0.0), Vector3(1.0, 0.16, 0.06), BLACK)
	kit.box(Vector3(0, 0.42, nose + 0.01), Vector3(1.8, 0.18, 0.08), PLASTIC)
	_wheels(kit, wide + 0.01, [nose + 0.95, tail - 1.25], 0.36, 0.24)
	_lamps(kit, nose + 0.03, tail + 0.02, 0.76, 0.88, 0.98, Vector2(0.24, 0.20))
	_mirrors(kit, wide / 2.0 - 0.02, 1.42, nose + 0.95, Vector3(0.20, 0.30, 0.10))
	return kit.build(material)


## Lkw mit Koffer oder Löschfahrzeug.
static func truck(material: Material, urgent: bool) -> ArrayMesh:
	var kit := MeshTools.new()
	var long := 8.0 if urgent else 8.5
	var wide := 2.5
	var nose := -long / 2.0
	var tail := long / 2.0
	var body := SIGNAL_RED if urgent else PAINT
	var cabin := 2.9 if urgent else 1.95
	kit.box(Vector3(0, 0.78, 0.2), Vector3(0.9, 0.26, long - 0.7), BLACK)
	_shell(kit, [Vector2(nose + 0.02, 0.52), Vector2(nose, 1.0), Vector2(nose + 0.06, 1.62), Vector2(nose + 0.20, 2.62), Vector2(nose + 0.45, 2.80), Vector2(nose + cabin, 2.80), Vector2(nose + cabin, 0.52)], wide - 0.06, wide - 0.18, 1.6, 2.8, body, [2])
	_window(kit, [Vector2(nose + 0.24, 1.58), Vector2(nose + 0.34, 2.42), Vector2(nose + 1.15, 2.42), Vector2(nose + 1.15, 1.58)], wide - 0.06, wide - 0.18, 1.6, 2.8)
	var start := nose + cabin + 0.10
	if urgent:
		_window(kit, [Vector2(nose + 1.45, 1.58), Vector2(nose + 1.45, 2.42), Vector2(nose + 2.55, 2.42), Vector2(nose + 2.55, 1.58)], wide - 0.06, wide - 0.18, 1.6, 2.8)
		kit.box(Vector3(0, 1.86, (start + tail) / 2.0), Vector3(wide, 1.96, tail - start), body)
		for i in 3:                                       # Rollläden
			var step := (tail - start - 0.3) / 3.0
			_stripe(kit, wide, 1.78, 1.45, start + 0.12 + step * i, start + step * (i + 1), SILVER)
			for k in 6:
				_stripe(kit, wide + 0.01, 1.16 + 0.24 * k, 0.012, start + 0.12 + step * i, start + step * (i + 1), PLASTIC)
		_stripe(kit, wide, 0.98, 0.10, nose + 0.1, tail, WHITE)
		kit.box(Vector3(0, 2.94, 1.2), Vector3(0.62, 0.10, 4.2), SILVER)       # Leiter
		for i in 9:
			kit.box(Vector3(0, 3.01, -0.7 + 0.48 * i), Vector3(0.56, 0.04, 0.05), SILVER)
		_beacon(kit, 2.80, nose + 0.9, 1.9)
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(side * 1.05, 2.88, tail - 0.15), Vector3(0.18, 0.16, 0.18), BLUE_A if side < 0.0 else BLUE_B)
		kit.box(Vector3(0, 1.75, tail + 0.004), Vector3(1.6, 1.5, 0.02), SILVER)
	else:
		kit.box(Vector3(0, 2.18, (start + tail) / 2.0), Vector3(wide, 2.45, tail - start), WHITE)
		for y: float in [0.99, 3.38]:
			_stripe(kit, wide, y, 0.06, start, tail, SILVER)
		kit.box(Vector3(0, 2.18, tail + 0.004), Vector3(0.02, 2.3, 0.02), PLASTIC)
		_stripe(kit, wide - 0.08, 0.66, 0.42, nose + 2.6, tail - 2.5, PLASTIC)      # Seitenschutz
	kit.box(Vector3(0, 0.98, nose - 0.005), Vector3(1.7, 0.42, 0.05), BLACK)
	kit.box(Vector3(0, 0.55, nose + 0.02), Vector3(wide - 0.1, 0.26, 0.10), PLASTIC)
	_wheels(kit, wide, [nose + 1.35, tail - 1.9], 0.50, 0.32)
	_lamps(kit, nose + 0.0, tail + 0.02, 0.92, 0.66, 0.80, Vector2(0.30, 0.16))
	_mirrors(kit, wide / 2.0 - 0.06, 2.0, nose + 0.12, Vector3(0.24, 0.52, 0.12))
	return kit.build(material)


static func bus(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var wide := 2.5
	var nose := -5.5
	var tail := 5.5
	kit.box(Vector3(0, 0.40, 0), Vector3(wide - 0.1, 0.26, 10.6), PLASTIC)
	_shell(kit, [Vector2(nose + 0.04, 0.36), Vector2(nose, 0.9), Vector2(nose + 0.05, 1.20), Vector2(nose + 0.22, 2.75), Vector2(nose + 0.50, 2.98), Vector2(tail - 0.2, 2.98), Vector2(tail, 2.75), Vector2(tail, 0.36)], wide, wide - 0.10, 1.2, 2.98, PAINT, [2])
	_window(kit, [Vector2(nose + 0.20, 1.12), Vector2(nose + 0.32, 2.48), Vector2(tail - 0.35, 2.48), Vector2(tail - 0.35, 1.12)], wide, wide - 0.10, 1.2, 2.98)
	for z: float in [-3.45, -2.05, -0.65, 0.75, 2.15, 3.55]:
		_stripe(kit, wide - 0.03, 1.80, 1.36, z - 0.025, z + 0.025, PLASTIC)
	for z: float in [-4.55, 0.05, 3.05]:                     # Türen rechts
		for half: float in [-0.31, 0.31]:
			kit.box(Vector3(wide / 2.0 + 0.004, 1.42, z + half), Vector3(0.02, 2.0, 0.60), GLASS)
			kit.box(Vector3(wide / 2.0 + 0.010, 1.42, z + half - 0.30), Vector3(0.02, 2.0, 0.03), PLASTIC)
	kit.box(Vector3(0, 2.72, nose + 0.20), Vector3(1.7, 0.24, 0.06), Color(1.0, 0.62, 0.10, 0.5))
	kit.box(Vector3(0, 3.06, 1.2), Vector3(1.7, 0.18, 2.6), WHITE)
	kit.box(Vector3(0, 1.95, tail + 0.004), Vector3(1.8, 0.85, 0.02), GLASS)
	kit.box(Vector3(0, 0.50, nose + 0.02), Vector3(wide - 0.1, 0.24, 0.08), PLASTIC)
	_wheels(kit, wide, [-2.75, 2.75], 0.48, 0.30)
	_lamps(kit, nose + 0.01, tail + 0.01, 0.98, 0.78, 0.95, Vector2(0.28, 0.18))
	_mirrors(kit, wide / 2.0 - 0.02, 2.20, nose + 0.02, Vector3(0.22, 0.46, 0.14))
	return kit.build(material)
