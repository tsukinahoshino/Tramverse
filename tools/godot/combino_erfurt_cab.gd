class_name CombinoErfurtCab
extends PlaceholderCab
## Fahrerplatz der Erfurter Combinos, nach zwei Fotos des Originals:
## Wagen 724 von Christian Meinelt, https://www.strassenbahn-erfurt.de/wagenpark/combino/advanced3/ ("Fahrerstand"), und
## Wagen 703 von Martin, 29.06.2003, https://strassenbahn-cottbus.startbilder.de (Bild 7956). Beide zeigen dasselbe Pult.
## Lage der Platten, Tasten, Kanten und Wände ist aus beiden Fotos zusammen ausgemessen, Maßstab ist der Ring der Tasten mit angenommenen 30 mm.
## Das Ergebnis geht auf: Boden, Wand und Fensterunterkante liegen dort, wo der Wagen sie hat. Genauigkeit etwa 2 cm, hinten und außerhalb der Bilder geschätzt.
## Angenommen: Schalterplatte links, Belegung der beiden roten Tasten und des Fußtasters, Sitzgestell, Rückwand, Rollo, Übertragung auf die übrigen Combinos.
##
## Alle Lagen in den Achsen des Wagens: x nach rechts, y über Schienenoberkante, z ab Fahrzeugspitze nach hinten.

const SHEET := Vector2(2048, 1024)
## Felder in pult_erfurt.webp, dieselben Zahlen wie in pult_erfurt.py.
const KEYS_AT := Rect2(0, 0, 1188, 527)
const SIDE_AT := Rect2(1196, 0, 852, 184)
const STICKER_AT := Rect2(1196, 372, 852, 68)
const NAMES_AT := Rect2(1196, 448, 320, 64)
const DIAL_AT := Rect2(0, 536, 488, 488)
const CLOTH_AT := Rect2(496, 536, 488, 488)
const STONE_AT := Rect2(992, 536, 320, 420)
const TREAD_AT := Rect2(1320, 536, 240, 240)
const CAPS_AT := Rect2(1568, 536, 60, 60)

const SHELL_DARK := Color("3a3b3b")
const FRAME := Color("2a2a2a")
const GLOSS := Color("151413")
const RING := Color("dfe0e1")
const KNOB := Color("151514")
const WALL := Color("b3aea3")
const WALL_LOW := Color("9b968b")
const BOX_TOP := Color("dcdcda")
const SILL := Color("928e85")
const FLOOR := Color("45443f")
const STEEL := Color("c6c8cb")
const BLIND := Color("c5c2bd")

const DECK_Y := 0.58
## Drehpunkt des Fahrhebels und Halbmesser seiner Nabe. Sichtbar ist davon nur die Kuppe.
const HUB := Vector3(-0.3350, 1.4600, 1.0540)
const HUB_M := 0.0624
## Linke rote Taste: Ursprung der mittleren Platte.
const HERE := Vector3(-0.16, 1.485, 0.77)
const CREST_Y := 1.540
const CREST_Z := 0.735
const SILL_Y := 1.262
const FRONT_WALL_Z := 0.482
const REAR_Z := 1.70
## Mitte der 24 Plätze auf der rechten Platte in m ab der ersten Taste: x je Reihe, darunter y der Reihen.
const KEY_ROWS := [[0.0004, 0.0431, 0.0858, 0.1285, 0.1723, 0.2150, 0.2577, 0.3007], [0.0008, 0.0477, 0.0946, 0.1415, 0.1880, 0.2356, 0.2832, 0.3290],
	[0.0018, 0.0463, 0.0907, 0.1355, 0.1796, 0.2248, 0.2692, 0.3140]]
const ROW_Y: Array[float] = [0.0, -0.0580, -0.1162]
## Kappe je Platz, siehe linsen() in pult_erfurt.py. -1: Drehschalter, -2: Blindkappe, -3: Spiegelhebel.
const CAPS := [[0, 1, 2, 3, 4, -1, 5, -1], [6, 7, 8, 9, 10, -2, -3, 11], [12, 13, 14, -2, 15, -1, 16, 17]]
## Funktion -> [Reihe, Platz]
const ON_KEYS := {"door-front": [0, 3], "wiper": [0, 5], "doors-release": [1, 0], "doors-close": [1, 3], "bell": [2, 4], "indicator-left": [2, 5], "indicator-right": [2, 5], "hazard": [2, 7]}
const LAMPS_ON_KEYS := {"doors-closed": [0, 0, "licht-gruen"], "doors-released": [1, 0, "licht-blau"], "indicator": [2, 6, "licht-gruen"], "hazard": [2, 7, "licht-rot"]}
## Schalterplatte links: Funktion -> Lage in mm ab der hinteren unteren Ecke.
const ON_SIDE := {"pantograph": Vector2(30, 33), "battery": Vector2(69.5, 33), "headlight": Vector2(109, 33), "interior-light": Vector2(148.5, 33), "sanding": Vector2(190, 33)}
const LAMPS_ON_SIDE := {"sanding": [Vector2(190, 33), "licht-gelb"], "stop-brake": [Vector2(221.3, 33), "licht-gelb"], "wheel-slip": [Vector2(252.6, 33), "licht-gelb"], "deadman": [Vector2(283.9, 33), "licht-rot"]}

var middle := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-33.85)), HERE)
var right := Transform3D(Basis(Vector3(0.7940, 0.1295, 0.5939), Vector3(0.229, 0.841, -0.490), Vector3(-0.563, 0.525, 0.638)).orthonormalized(), Vector3(0.267, 1.485, 0.803))
var side := Transform3D(Basis.IDENTITY, Vector3.ZERO)


func _init() -> void:
	# Die linke Platte steigt zum Fenster an. Ihre x-Achse zeigt nach vorn, y die Schräge hinauf.
	var onward := Vector3(0.045, 0, -0.35).normalized()
	var up := Vector3(-0.070, 0.050, 0)
	up = (up - onward * up.dot(onward)).normalized()
	side = Transform3D(Basis(onward, up, onward.cross(up)), Vector3(-0.508, 1.4905, 1.205))


static func _in(field: Rect2, share: Vector2) -> Vector2:
	return (field.position + field.size * share) / SHEET


## Bildlage in m ab links oben, per_m: Bildpunkte je Meter.
static func _by_size(field: Rect2, origin: Vector2, per_m: float) -> Callable:
	return func(p: Vector2) -> Vector2: return (field.position + Vector2(p.x - origin.x, origin.y - p.y) * per_m) / SHEET


## Platz auf einer Platte, x und y in m. Die y-Achse des Teils steht senkrecht aus der Platte, -z zeigt nach oben.
static func _upright(on: Transform3D, x: float, y: float, raised := 0.0) -> Transform3D:
	return on * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(x, y, raised))


## Knicklinie zwischen mittlerer und rechter Platte: x-Wert in der Platte on auf ihrer Höhe s.
func _fold(on: Transform3D, s: float) -> float:
	var along := middle.basis.z.cross(right.basis.z)
	var start := Vector3(0.2296, 1.485, 0.77)
	var a := on.affine_inverse() * start
	var b := on.affine_inverse() * (start + along)
	return a.x + (b.x - a.x) * (s - a.y) / (b.y - a.y)


# --- Gehäuse ----------------------------------------------------------------------------------------------------------

## Tiefe der Oberkante an der Stelle x. Links läuft sie im Bogen zur Seitenwand.
static func _crest_z(x: float) -> float:
	return CREST_Z + 0.727 * minf(x + 0.20, 0.0) ** 2


## Rahmen entlang der Oberkante: x zeigt zum Fahrer, y nach oben.
func _crest() -> Array[Transform3D]:
	var path: Array[Transform3D] = []
	var wall := -_half(1.0) + 0.004
	for i in 11:
		var x := lerpf(wall, -0.20, i / 10.0)
		var turn := atan(1.454 * (x + 0.20))
		path.append(Transform3D(Basis(Vector3(-sin(turn), 0, cos(turn)), Vector3.UP, Vector3(cos(turn), 0, sin(turn))), Vector3(x, CREST_Y, _crest_z(x))))
	var mid := Basis(Vector3.BACK, Vector3.UP, Vector3.RIGHT)
	var bend := right * Vector3(_fold(right, 0.065), 0.065, 0)
	path.append(Transform3D(mid, Vector3(bend.x - 0.035, CREST_Y, CREST_Z)))
	var inward := Vector3(-0.599, 0, 0.8007)
	for i in 5:
		var share := (i + 0.5) / 5.0
		var facing := Vector3.BACK.slerp(inward, share)
		var from := Vector3(bend.x - 0.035, CREST_Y, CREST_Z)
		var to := right * Vector3(_fold(right, 0.065) + 0.035, 0.065, 0)
		var at := from.lerp(bend, share).lerp(bend.lerp(to, share), share)
		path.append(Transform3D(Basis(facing, Vector3.UP, facing.cross(Vector3.UP)), at))
	for x: float in [_fold(right, 0.065) + 0.035, 0.20, 0.4140]:
		path.append(Transform3D(Basis(inward, Vector3.UP, inward.cross(Vector3.UP)), right * Vector3(x, 0.065, 0)))
	return path


## Rahmen entlang der Unterkante: x steht senkrecht aus der Platte, y zeigt in ihr nach oben.
func _rim() -> Array[Transform3D]:
	var path: Array[Transform3D] = []
	var as_rim := func(on: Transform3D, x: float) -> Transform3D: return Transform3D(Basis(on.basis.z, on.basis.y, on.basis.x), on * Vector3(x, 0, 0))
	path.append(as_rim.call(middle, -0.100))
	var a: Transform3D = as_rim.call(middle, _fold(middle, -0.170) - 0.030)
	var b: Transform3D = as_rim.call(right, _fold(right, -0.170) + 0.030)
	path.append(a)
	for share: float in [0.3, 0.5, 0.7]:
		path.append(Transform3D(Basis(a.basis.x.slerp(b.basis.x, share), a.basis.y.slerp(b.basis.y, share), a.basis.z), a.origin.lerp(b.origin, share) + (a.basis.x + b.basis.x).normalized() * 0.004))
	path.append(b)
	# runde Ecke am rechten Ende
	for corner: Vector2 in [Vector2(0.3560, 0), Vector2(0.3660, 0.0030), Vector2(0.3730, 0.0090), Vector2(0.3775, 0.0180)]:
		path.append(as_rim.call(right * Transform3D(Basis.IDENTITY, Vector3(0, corner.y, 0)), corner.x))
	return path


const HOOD: Array[Vector2] = [Vector2(0.016, -0.027), Vector2(0.024, -0.0255), Vector2(0.0295, -0.019), Vector2(0.028, -0.009), Vector2(0.020, -0.002), Vector2(0.006, 0.0015),
	Vector2(-0.012, -0.0005), Vector2(-0.035, -0.006), Vector2(-0.060, -0.018), Vector2(-0.080, -0.038), Vector2(-0.092, -0.070), Vector2(-0.100, -0.130), Vector2(-0.105, -0.290)]
const RIM_EDGE: Array[Vector2] = [Vector2(-0.212, -0.0645), Vector2(-0.040, -0.180), Vector2(-0.028, -0.1865), Vector2(-0.014, -0.1865), Vector2(-0.002, -0.181), Vector2(0.006, -0.171),
	Vector2(0.008, -0.161), Vector2(0.005, -0.153), Vector2(0.000, -0.149)]


func _housing(kit: MeshKit) -> void:
	var crest := _crest()
	var rim := _rim()
	kit.sweep("farbe", PackedVector2Array(HOOD), crest, SHELL_DARK)
	kit.sweep("farbe", PackedVector2Array(RIM_EDGE), rim, SHELL_DARK)
	# Schluss am rechten Ende
	var edge := PackedVector3Array()
	for p in RIM_EDGE:
		edge.append(rim[-1] * Vector3(p.x, p.y, 0))
	for p in HOOD:
		edge.append(crest[-1] * Vector3(p.x, p.y, 0))
	_cap(kit, edge, right.basis.x, SHELL_DARK)
	# Unterlage beider Platten bis in die Knicklinie
	kit.plate("farbe", PackedVector2Array([Vector2(-0.100, 0.044), Vector2(-0.100, -0.158), Vector2(_fold(middle, -0.158), -0.158), Vector2(_fold(middle, 0.044), 0.044)]), middle * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.0012)), SHELL_DARK)
	kit.plate("farbe", PackedVector2Array([Vector2(_fold(right, 0.044), 0.044), Vector2(_fold(right, -0.158), -0.158), Vector2(0.3750, -0.158), Vector2(0.4150, 0.044)]), right * Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.0012)), SHELL_DARK)
	# Steg links neben der Tachoplatte und rechts neben der Tastenplatte, beide stehen etwas vor
	var lift := Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.006))
	kit.plate("farbe", PackedVector2Array([Vector2(-0.100, 0.040), Vector2(-0.100, -0.160), Vector2(-0.042, -0.160), Vector2(-0.042, 0.040)]), middle * lift, FRAME)
	kit.quad("farbe", middle * Vector3(-0.042, 0.040, 0.006), middle * Vector3(-0.042, -0.160, 0.006), middle * Vector3(-0.036, -0.160, -0.001), middle * Vector3(-0.036, 0.040, -0.001), middle.basis.x, FRAME)
	kit.plate("farbe", PackedVector2Array([Vector2(0.384, 0.040), Vector2(0.3455, -0.160), Vector2(0.3560, -0.166), Vector2(0.3660, -0.163), Vector2(0.3735, -0.157), Vector2(0.3785, -0.148), Vector2(0.4150, 0.045)]), right * lift, SHELL_DARK)
	kit.quad("farbe", right * Vector3(0.384, 0.040, 0.006), right * Vector3(0.3455, -0.160, 0.006), right * Vector3(0.3425, -0.160, 0), right * Vector3(0.381, 0.040, 0), -right.basis.x, SHELL_DARK)
	_console(kit)


## Schließt einen Umriss aus Raumpunkten, outward zeigt nach außen.
func _cap(kit: MeshKit, edge: PackedVector3Array, outward: Vector3, color: Color) -> void:
	var z := outward.normalized()
	var x := Vector3.UP.cross(z).normalized()
	var on := Transform3D(Basis(x, z.cross(x), z), edge[0])
	var flat := PackedVector2Array()
	for p in edge:
		var q := on.affine_inverse() * p
		flat.append(Vector2(q.x, q.y))
	var corners := Geometry2D.triangulate_polygon(flat)
	for t in range(0, corners.size(), 3):
		kit.polygon("farbe", [edge[corners[t]], edge[corners[t + 1]], edge[corners[t + 2]]], z, color)


## Innere Kante der linken Konsole: x bei der Tiefe z.
static func _inner(z: float) -> float:
	return -0.258 - 0.106 * (z - 0.746)


## Linke Konsole mit Fahrhebel: runde Innenkante, ebene Oberseite und die Schräge hinauf zum Fenster.
func _console(kit: MeshKit) -> void:
	var rear := 1.47
	var facing := Vector3(1, 0, 0.106).normalized()
	var path: Array[Transform3D] = []
	for z: float in [0.742, 0.95, 1.20, rear]:
		path.append(Transform3D(Basis(facing, Vector3.UP, facing.cross(Vector3.UP)), Vector3(_inner(z), 1.487, z)))
	var profile := PackedVector2Array([Vector2(-0.20, -0.230), Vector2(-0.012, -0.230), Vector2(-0.004, -0.227), Vector2(0, -0.219), Vector2(0, -0.028)])
	for i in range(1, 7):
		var turn := PI / 2.0 * i / 6.0
		profile.append(Vector2(-0.028 + 0.028 * cos(turn), -0.028 + 0.028 * sin(turn)))
	kit.sweep("farbe", profile, path, SHELL_DARK)
	# Fuge des Deckels
	var seam := Color("15171a")
	kit.box("farbe", Vector3(_inner(0.829) + 0.0004, 1.392, 0.829), Vector3(0.0016, 0.136, 0.0016), seam)
	kit.box("farbe", Vector3(_inner(1.145) + 0.0002, 1.324, 1.145), Vector3(0.0016, 0.0016, 0.632), seam, Basis(Vector3.UP, atan(-0.106)))
	# Oberseite und Schräge: innere Kurve auf Konsolenhöhe, äußere kurz unter der Oberkante
	var low: Array[Vector2] = [Vector2(-0.258, 0.772), Vector2(-0.330, 0.774), Vector2(-0.398, 0.788), Vector2(-0.437, 0.806), Vector2(-0.455, 0.835), Vector2(-0.463, 0.875), Vector2(-0.469, 0.920), Vector2(-0.510, 1.205), Vector2(-0.544, rear)]
	var high: Array[Vector2] = []
	for x: float in [-0.258, -0.330, -0.400, -0.460, -0.505]:
		high.append(Vector2(x, _crest_z(x) + 0.016))
	high.append_array([Vector2(-0.530, 0.868), Vector2(-0.541, 0.920), Vector2(-0.580, 1.205), Vector2(-0.614, rear)])
	var top := PackedVector2Array()
	for z: float in [rear, 1.10, 0.772]:
		top.append(Vector2(_inner(z) - 0.0278, -z))
	for p in low.slice(1):
		top.append(Vector2(p.x, -p.y))
	kit.plate("farbe", _turned(top), Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 1.487, 0)), SHELL_DARK)
	var rows: Array[PackedVector3Array] = []
	for i in low.size():
		var a := low[i]
		var b := high[i]
		rows.append(PackedVector3Array([Vector3(a.x, 1.487, a.y), Vector3(lerpf(a.x, b.x, 0.16), 1.4895, lerpf(a.y, b.y, 0.16)), Vector3(lerpf(a.x, b.x, 0.9), 1.5335, lerpf(a.y, b.y, 0.9)), Vector3(b.x, 1.5385, b.y)]))
	kit.grid("farbe", rows, SHELL_DARK)
	# Ablage zwischen Schräge, Oberkante und Seitenwand
	var wall := -_half(1.0) + 0.004
	var shelf := PackedVector2Array()
	for p in high:
		shelf.append(Vector2(p.x, -p.y))
	shelf.append(Vector2(wall, -rear))
	for i in 9:
		var x := lerpf(wall, -0.258, i / 8.0)
		shelf.append(Vector2(x, -(_crest_z(x) + 0.004)))
	kit.plate("farbe", _turned(shelf), Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 1.5385, 0)), SHELL_DARK)
	# hinteres Ende
	var end := PackedVector3Array([Vector3(wall, 1.257, rear), Vector3(_inner(rear), 1.257, rear), Vector3(_inner(rear), 1.462, rear), Vector3(_inner(rear) - 0.028, 1.487, rear), Vector3(low[-1].x, 1.487, rear),
		Vector3(high[-1].x, 1.5385, rear), Vector3(wall, 1.5385, rear)])
	_cap(kit, end, Vector3.BACK, SHELL_DARK)


## Umriss gegen den Uhrzeigersinn, egal wie er notiert ist.
static func _turned(outline: PackedVector2Array) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(outline):
		return outline
	outline.reverse()
	return outline


# --- Umgebung, auch von außen zu sehen ---------------------------------------------------------------------------------

## Boden, Wände, Sitz, Rückwand und Rollo. Steht im Wagen selbst, damit auch fremde Bahnen einen Fahrerplatz haben.
## glass: [Unterkante, Oberkante der Frontscheibe, Tiefe unten, Tiefe oben].
func surroundings(material: Callable, walls: PackedVector2Array, glass: Array) -> MeshInstance3D:
	_material = material
	_walls = walls
	var kit := MeshKit.new()
	_shell_floor(kit)
	_sill(kit, glass)
	_cabinets(kit)
	_seat(kit)
	_rear_wall(kit)
	_blind(kit, glass)
	return _node(kit, Vector3.ZERO)


## Nur das Gehäuse des Pults, für alle Wagen, in denen niemand sitzt.
func from_outside(material: Callable, walls: PackedVector2Array) -> MeshInstance3D:
	_material = material
	_walls = walls
	var kit := MeshKit.new()
	_housing(kit)
	kit.plate("farbe", _middle_outline(), middle, GLOSS)
	kit.plate("farbe", _right_outline(), right, FRAME)
	return _node(kit, Vector3.ZERO)


func _shell_floor(kit: MeshKit) -> void:
	var steps := _steps(FRONT_WALL_Z, REAR_Z)
	for i in steps.size() - 1:
		var z := steps[i]
		var next := steps[i + 1]
		kit.quad("farbe", Vector3(-_half(z), DECK_Y, z), Vector3(_half(z), DECK_Y, z), Vector3(_half(next), DECK_Y, next), Vector3(-_half(next), DECK_Y, next), Vector3.UP, FLOOR)
		for s: float in [-1.0, 1.0]:
			if s > 0.0 and next > _wall_end[1.0] + 0.01:
				continue
			kit.quad("farbe", Vector3(s * _half(z), DECK_Y, z), Vector3(s * _half(next), DECK_Y, next), Vector3(s * _half(next), SILL_Y, next), Vector3(s * _half(z), SILL_Y, z), Vector3(-s, 0, 0), WALL_LOW)


## Helle Ablage zwischen Pult und Frontscheibe. Dahinter die Wand vor dem Fußraum.
func _sill(kit: MeshKit, glass: Array) -> void:
	var y: float = minf(glass[0] + 0.012, SILL_Y + 0.02)
	var front: float = glass[2] + 0.03
	var depth := [front, 0.20, 0.32, FRONT_WALL_Z]
	for i in 3:
		var z: float = depth[i]
		var next: float = depth[i + 1]
		if next <= z:
			continue
		kit.quad("farbe", Vector3(-_half(z), y, z), Vector3(_half(z), y, z), Vector3(_half(next), y, next), Vector3(-_half(next), y, next), Vector3.UP, SILL)
	# links und in der Mitte reicht sie bis hinter das Pult
	var back := PackedVector3Array()
	for frame in _crest():
		var p := frame * Vector3(-0.085, 0, 0)
		back.append(Vector3(clampf(p.x, 0.006 - _half(p.z), _half(p.z) - 0.006), p.y, p.z))
	for i in back.size() - 1:
		var a := back[i]
		var b := back[i + 1]
		if maxf(a.z, b.z) > FRONT_WALL_Z:
			kit.quad("farbe", Vector3(a.x, y, FRONT_WALL_Z), Vector3(b.x, y, FRONT_WALL_Z), Vector3(b.x, y, maxf(b.z, FRONT_WALL_Z)), Vector3(a.x, y, maxf(a.z, FRONT_WALL_Z)), Vector3.UP, SILL)
	# Lüftungsschlitze vor der Scheibe
	for i in 26:
		kit.box("farbe", Vector3(-0.65 + 0.052 * i, y + 0.0008, front + 0.05), Vector3(0.036, 0.0016, 0.012), Color("2b2a28"))
	var wide := _half(FRONT_WALL_Z)
	kit.quad("farbe", Vector3(-wide, DECK_Y, FRONT_WALL_Z), Vector3(wide, DECK_Y, FRONT_WALL_Z), Vector3(wide, y, FRONT_WALL_Z), Vector3(-wide, y, FRONT_WALL_Z), Vector3.BACK, WALL)


func _cabinets(kit: MeshKit) -> void:
	var gap := Color("5d5b56")
	var z := FRONT_WALL_Z + 0.001
	# Fugen und Schrauben der Wand rechts
	kit.box("farbe", Vector3(0.42, 0.702, z), Vector3(0.40, 0.003, 0.002), gap)
	kit.box("farbe", Vector3(0.467, 0.641, z), Vector3(0.003, 0.122, 0.002), gap)
	for at: Vector2 in [Vector2(0.248, 0.685), Vector2(0.44, 0.680), Vector2(0.495, 0.680), Vector2(0.245, 0.60), Vector2(0.44, 0.60), Vector2(0.60, 0.60)]:
		kit.rod("farbe", Vector3(at.x, at.y, z), Vector3(at.x, at.y, z + 0.003), 0.007, Color("3c3b39"), 10)
	# weißer Kasten links im Fußraum
	var left := -_half(0.6)
	kit.box("farbe", Vector3((left - 0.285) / 2.0, (DECK_Y + 0.935) / 2.0, 0.66), Vector3(-0.285 - left, 0.935 - DECK_Y, 0.36), BOX_TOP)
	# Schrank unter der Konsole mit Tür
	var rear := 1.47
	left = -_half(1.1)
	kit.box("farbe", Vector3((left - 0.302) / 2.0, (DECK_Y + 1.257) / 2.0, (0.855 + rear) / 2.0), Vector3(-0.302 - left, 1.257 - DECK_Y, rear - 0.855), WALL)
	for bar: Array in [[0.879, 1.43, 1.196], [0.879, 1.43, 0.63]]:
		kit.box("farbe", Vector3(-0.3015, bar[2], (bar[0] + bar[1]) / 2.0), Vector3(0.003, 0.003, bar[1] - bar[0]), gap)
	for at: float in [0.879, 1.43]:
		kit.box("farbe", Vector3(-0.3015, 0.913, at), Vector3(0.003, 0.566, 0.003), gap)
	kit.rod("farbe", Vector3(-0.302, 1.145, 0.905), Vector3(-0.297, 1.145, 0.905), 0.008, Color("3c3b39"), 12)
	# Trittbrett, zum Fahrer hin geneigt
	var high := Vector3(0, 0.820, FRONT_WALL_Z + 0.004)
	var low := Vector3(0, 0.700, 0.815)
	var tread := _tread()
	kit.plate("pult-erfurt", PackedVector2Array([Vector2(-0.240, -0.176), Vector2(0.240, -0.176), Vector2(0.240, 0.176), Vector2(-0.240, 0.176)]), tread, Color.WHITE,
		func(p: Vector2) -> Vector2: return _in(TREAD_AT, Vector2(0.02, 0.02) + Vector2(p.x + 0.24, 0.176 - p.y) / 0.5))
	for s: float in [-1.0, 1.0]:
		var x: float = tread.origin.x + s * 0.240
		kit.polygon("farbe", [Vector3(x, DECK_Y, high.z), Vector3(x, high.y, high.z), Vector3(x, low.y, low.z), Vector3(x, DECK_Y, low.z)], Vector3(s, 0, 0), BOX_TOP)
	var x := tread.origin.x
	kit.quad("farbe", Vector3(x - 0.24, DECK_Y, low.z), Vector3(x + 0.24, DECK_Y, low.z), Vector3(x + 0.24, low.y, low.z), Vector3(x - 0.24, low.y, low.z), Vector3.BACK, BOX_TOP)
	kit.box("farbe", tread * Vector3(0, -0.170, 0.004), Vector3(0.480, 0.012, 0.008), Color("b9b9b7"), tread.basis)
	# Halteblech am oberen Rand
	kit.box("chrom", tread * Vector3(-0.115, 0.158, 0.020), Vector3(0.034, 0.005, 0.040), STEEL, tread.basis)
	kit.box("chrom", tread * Vector3(-0.115, 0.148, 0.040), Vector3(0.034, 0.024, 0.004), STEEL, tread.basis)
	# Feuerlöscher rechts unter dem Pult
	var stand := Transform3D(Basis.IDENTITY, Vector3(0.625, DECK_Y, 0.85))
	kit.lathe("lack", PackedVector2Array([Vector2(0.060, 0), Vector2(0.074, 0.012), Vector2(0.075, 0.030), Vector2(0.075, 0.300), Vector2(0.070, 0.335), Vector2(0.050, 0.362), Vector2(0.026, 0.374), Vector2(0.0, 0.376)]), stand, Color("b3161c"), 20)
	kit.lathe("farbe", PackedVector2Array([Vector2(0.024, 0.370), Vector2(0.024, 0.420), Vector2(0.0, 0.422)]), stand, KNOB, 12)
	kit.box("farbe", stand.origin + Vector3(-0.02, 0.440, 0.02), Vector3(0.020, 0.014, 0.110), KNOB, Basis(Vector3.RIGHT, deg_to_rad(12)))
	kit.box("farbe", stand.origin + Vector3(-0.02, 0.415, 0.02), Vector3(0.018, 0.010, 0.100), Color("8d9093"))
	kit.rod("farbe", stand.origin + Vector3(0.03, 0.40, 0.0), stand.origin + Vector3(0.078, 0.20, 0.03), 0.010, KNOB, 8)
	for i in 5:
		var turn := deg_to_rad(100.0 + 16.0 * i)
		var next := deg_to_rad(116.0 + 16.0 * i)
		kit.quad("farbe", stand.origin + Vector3(cos(turn) * 0.0756, 0.10, sin(turn) * 0.0756), stand.origin + Vector3(cos(next) * 0.0756, 0.10, sin(next) * 0.0756), stand.origin + Vector3(cos(next) * 0.0756, 0.27, sin(next) * 0.0756),
			stand.origin + Vector3(cos(turn) * 0.0756, 0.27, sin(turn) * 0.0756), Vector3(cos(turn), 0, sin(turn)), Color("dedfe0"))


## Fläche des Trittbretts: x nach rechts, y zur Wand hinauf.
static func _tread() -> Transform3D:
	var high := Vector3(-0.025, 0.820, FRONT_WALL_Z + 0.004)
	var low := Vector3(-0.025, 0.700, 0.815)
	var up := (high - low).normalized()
	return Transform3D(Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up)), (high + low) / 2.0)


## Sitz mit schwarzer Schale. Bezug nach den Fotos.
func _seat(kit: MeshKit) -> void:
	var middle_x := -0.02
	_cushion(kit, [Vector2(1.452, 1.118), Vector2(1.40, 1.140), Vector2(1.30, 1.148), Vector2(1.18, 1.152), Vector2(1.08, 1.156), Vector2(1.015, 1.150), Vector2(0.985, 1.128), Vector2(0.982, 1.100), Vector2(0.995, 1.072)], middle_x, 0.228, 0.050)
	_cushion(kit, [Vector2(1.600, 1.800), Vector2(1.572, 1.812), Vector2(1.548, 1.795), Vector2(1.535, 1.700), Vector2(1.512, 1.560), Vector2(1.478, 1.400), Vector2(1.462, 1.280), Vector2(1.468, 1.180), Vector2(1.484, 1.130)], middle_x, 0.225)
	# Schale und Kopfstütze
	_soft_box(kit, Vector3(middle_x, 1.068, 1.225), Vector3(0.460, 0.060, 0.460), 0.020, KNOB)
	var lean := Basis(Vector3.RIGHT, deg_to_rad(9))
	_soft_box(kit, Vector3(middle_x, 1.470, 1.585), Vector3(0.460, 0.720, 0.070), 0.030, KNOB, lean)
	_soft_box(kit, Vector3(middle_x, 1.905, 1.618), Vector3(0.280, 0.190, 0.080), 0.034, KNOB, lean)
	# Federung mit Faltenbalg bis auf den Boden
	for i in 4:
		_soft_box(kit, Vector3(middle_x, 1.020 - 0.048 * i, 1.240), Vector3(0.330, 0.050, 0.330), 0.018, Color("1c1c1b"))
	kit.box("farbe", Vector3(middle_x, (DECK_Y + 0.85) / 2.0, 1.240), Vector3(0.300, 0.85 - DECK_Y, 0.300), Color("282827"))
	kit.box("farbe", Vector3(middle_x, DECK_Y + 0.012, 1.240), Vector3(0.400, 0.024, 0.420), Color("2e2e2c"))
	# Armlehne links hinter dem Fahrhebel
	_soft_box(kit, Vector3(-0.405, 1.505, 1.300), Vector3(0.090, 0.046, 0.300), 0.020, Color("222221"))


## Kasten mit runden Kanten, Länge entlang x.
static func _soft_box(kit: MeshKit, center: Vector3, size: Vector3, radius: float, color: Color, turn := Basis.IDENTITY) -> void:
	var outline := MeshKit.rounded(PackedVector2Array([Vector2(size.z, -size.y) / 2.0, Vector2(size.z, size.y) / 2.0, Vector2(-size.z, size.y) / 2.0, Vector2(-size.z, -size.y) / 2.0]), radius)
	outline.append(outline[0])
	var path: Array[Transform3D] = []
	var tight := 1.0 - radius / maxf(size.y, size.z)
	for end: Array in [[-0.5, tight, 0.0], [-0.5, 1.0, 0.7], [0.5, 1.0, -0.7], [0.5, tight, 0.0]]:
		path.append(Transform3D(turn * Basis(Vector3.BACK * float(end[1]), Vector3.UP * float(end[1]), Vector3.LEFT), center + turn * Vector3(size.x * float(end[0]) + radius * float(end[2]), 0, 0)))
	kit.sweep("farbe", outline, path, color)
	for end: int in [0, 3]:
		var ring: Array[Vector3] = []
		for p in outline.slice(0, -1):
			ring.append(path[end] * Vector3(p.x, p.y, 0))
		kit.polygon("farbe", ring, turn * Vector3(-1.0 if end == 0 else 1.0, 0, 0), color)


## Polster aus einem Längsschnitt [z, y], an den Seiten gerundet.
func _cushion(kit: MeshKit, line: Array, x: float, half: float, wider := 0.0) -> void:
	var along: Array[float] = [0.0]
	for i in range(1, line.size()):
		along.append(along[-1] + (line[i] as Vector2).distance_to(line[i - 1]))
	var outline := PackedVector2Array(line)
	var inner := Vector2.ZERO
	for p in outline:
		inner += p / outline.size()
	# Stützstellen quer: am Rand sinkt die Fläche ab
	var across := [[1.0, 0.050], [0.985, 0.022], [0.93, 0.006], [0.80, 0.0], [0.0, 0.003], [-0.80, 0.0], [-0.93, 0.006], [-0.985, 0.022], [-1.0, 0.050]]
	var rows: Array[PackedVector3Array] = []
	for a: Array in across:
		var row := PackedVector3Array()
		for i in outline.size():
			var before := outline[maxi(i - 1, 0)]
			var after := outline[mini(i + 1, outline.size() - 1)]
			var normal := (after - before).orthogonal().normalized()
			if normal.dot(outline[i] - inner) < 0.0:
				normal = -normal
			var p := outline[i] - normal * float(a[1])
			row.append(Vector3(x + (half + wider * (1.0 - float(i) / outline.size())) * float(a[0]), p.y, p.x))
		rows.append(row)
	kit.grid("stoff-erfurt", rows, Color.WHITE, false, func(i: int, k: int) -> Vector2: return _in(CLOTH_AT, Vector2(0.01 + 0.49 * (float(across[i][0]) + 1.0), clampf(0.02 + along[k] / 0.78, 0.02, 0.98))))


## Wand zum Fahrgastraum mit Tür. Dass sie hell ist, mit Fenster in der Tür, zeigen Innenfotos der Wagen 701 und 713, Maße geschätzt.
func _rear_wall(kit: MeshKit) -> void:
	var wide := _half(REAR_Z)
	var window := Rect2(-0.16, 1.42, 0.36, 0.80)
	var narrow := Rect2(0.42, 1.42, 0.20, 0.80)
	var top := 2.72
	for face: Array in [[REAR_Z, Vector3.FORWARD, "farbe", Color("c9c8c3")], [REAR_Z + 0.03, Vector3.BACK, "innen", Color("dcd9d6")]]:
		var z: float = face[0]
		var piece := func(x0: float, x1: float, y0: float, y1: float) -> void:
			if x1 > x0 and y1 > y0:
				kit.quad(face[2], Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z), face[1], face[3])
		var low := DECK_Y if z == REAR_Z else 0.34
		piece.call(-wide, wide, low, window.position.y)
		piece.call(-wide, wide, window.end.y, top)
		piece.call(-wide, window.position.x, window.position.y, window.end.y)
		piece.call(window.end.x, narrow.position.x, window.position.y, window.end.y)
		piece.call(narrow.end.x, wide, window.position.y, window.end.y)
	for hole: Rect2 in [window, narrow]:
		for s: float in [-1.0, 1.0]:
			kit.box("farbe", Vector3(hole.get_center().x + s * hole.size.x / 2.0, hole.get_center().y, REAR_Z + 0.015), Vector3(0.026, hole.size.y + 0.026, 0.050), Color("1d1f22"))
			kit.box("farbe", Vector3(hole.get_center().x, hole.get_center().y + s * hole.size.y / 2.0, REAR_Z + 0.015), Vector3(hole.size.x, 0.026, 0.050), Color("1d1f22"))
		kit.quad("glas", Vector3(hole.position.x, hole.position.y, REAR_Z + 0.015), Vector3(hole.end.x, hole.position.y, REAR_Z + 0.015), Vector3(hole.end.x, hole.end.y, REAR_Z + 0.015), Vector3(hole.position.x, hole.end.y, REAR_Z + 0.015), Vector3.BACK, Color.WHITE)
	# Türfuge, Klinke und Lüftungsgitter zum Fahrgastraum hin
	for z: float in [REAR_Z - 0.0005, REAR_Z + 0.0305]:
		for x: float in [-0.27, 0.31]:
			kit.box("farbe", Vector3(x, 1.50, z), Vector3(0.004, 1.80, 0.002), Color("76746f"))
		kit.box("farbe", Vector3(0.02, 2.40, z), Vector3(0.58, 0.004, 0.002), Color("76746f"))
	kit.box("chrom", Vector3(0.25, 1.24, REAR_Z - 0.030), Vector3(0.110, 0.018, 0.018), STEEL)
	kit.rod("chrom", Vector3(0.29, 1.24, REAR_Z - 0.030), Vector3(0.29, 1.24, REAR_Z), 0.010, STEEL, 10)
	for i in 9:
		kit.box("farbe", Vector3(-0.08, 0.62 + 0.022 * i, REAR_Z + 0.032), Vector3(0.20, 0.008, 0.004), Color("6f6e6b"))


## Kasten der Zielanzeige und halb eingezogenes Rollo davor. Helle Rollos sind auf Außenfotos der Wagen 724 zu sehen.
func _blind(kit: MeshKit, glass: Array) -> void:
	var low: float = glass[0]
	var high: float = glass[1]
	var at := func(y: float) -> float: return lerpf(glass[2], glass[3], (y - low) / (high - low))
	var wide := 0.84
	var under := 2.455
	# Kasten hinter dem oberen Scheibenrand: vorn schwarz, zum Fahrer hin hell
	var top := maxf(high, 2.78)
	var front_low := Vector3(0, under, at.call(under) + 0.045)
	var front_high := Vector3(0, top, at.call(top) + 0.045)
	var back_low := Vector3(0, under, front_low.z + 0.16)
	var back_high := Vector3(0, top, front_high.z + 0.20)
	if high > 2.6:       # Die Anzeige steht hinter der Frontscheibe. Bei den übrigen Köpfen deckt sie die Maske ab.
		_strip(kit, front_low, front_high, wide, Vector3(0, 0, -1), GLOSS)
	_strip(kit, back_low, back_high, wide, Vector3(0, 0, 1), Color("c4c3be"))
	_strip(kit, front_low, back_low, wide, Vector3.DOWN, Color("b4b3ae"))
	# Rollo: Tuch parallel zur Scheibe, unten eine Leiste
	var roll := Vector3(0, under - 0.010, at.call(under) + 0.105)
	kit.rod("farbe", roll + Vector3(-0.80, 0, 0), roll + Vector3(0.80, 0, 0), 0.024, Color("a9a7a2"), 14)
	var end_y := under - 0.125
	var end := Vector3(0, end_y, at.call(end_y) + 0.082)
	_strip(kit, end, roll + Vector3(0, 0, -0.022), 0.78, Vector3(0, 0, 1), BLIND)
	_strip(kit, end, roll + Vector3(0, 0, -0.022), 0.78, Vector3(0, 0, -1), BLIND)
	kit.rod("farbe", end + Vector3(-0.78, 0, 0), end + Vector3(0.78, 0, 0), 0.007, Color("8b8a86"), 8)


static func _strip(kit: MeshKit, low: Vector3, high: Vector3, half: float, outward: Vector3, color: Color) -> void:
	kit.quad("farbe", low + Vector3(-half, 0, 0), low + Vector3(half, 0, 0), high + Vector3(half, 0, 0), high + Vector3(-half, 0, 0), outward, color)


# --- Platten ----------------------------------------------------------------------------------------------------------

func _middle_outline() -> PackedVector2Array:
	return MeshKit.rounded(PackedVector2Array([Vector2(-0.036, 0.036), Vector2(-0.036, -0.150), Vector2(_fold(middle, -0.150) - 0.010, -0.150), Vector2(_fold(middle, 0.036) - 0.010, 0.036)]), 0.013)


func _right_outline() -> PackedVector2Array:
	return MeshKit.rounded(PackedVector2Array([Vector2(_fold(right, 0.038) + 0.006, 0.038), Vector2(_fold(right, -0.142) + 0.006, -0.142), Vector2(0.3455, -0.142), Vector2(0.3815, 0.038)]), 0.012)


func build(cab: Dictionary, material: Callable, attach: Callable, walls := PackedVector2Array()) -> Node3D:
	_material = material
	_attach = attach
	_walls = walls if walls.size() > 1 else PackedVector2Array([Vector2(0.12, 0.88), Vector2(2.0, 0.98)])
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var kit := MeshKit.new()
	_housing(kit)
	_dials(kit)
	_keys(kit, String(cab.vehicle_id).contains("advanced"))
	_left_plates(kit)
	_attach.call(root, "Pultkoerper", _node(kit, Vector3.ZERO))
	var device := Node3D.new()       # Das Gerät ist 215 mm breit, das Bild der App 300 mm.
	device.transform = middle * Transform3D(Basis.from_scale(Vector3.ONE * 0.715), Vector3(0.2415, -0.0625, 0.0142))
	_attach.call(root, "Pult/ibis", device)
	for control: Dictionary in cab.controls:
		_place_control(root, control)
	for item: Dictionary in cab.instruments:
		_place_instrument(root, item)
	return root


## Mittlere Platte: schwarz glänzend, Tacho, zwei rote Tasten, IBIS und Aufkleber.
func _dials(kit: MeshKit) -> void:
	kit.plate("pult-glanz", _middle_outline(), middle, GLOSS)
	# heller Rand unten und rechts
	var outline := _middle_outline()
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if a.y > 0.030 and b.y > 0.030 or a.x < -0.030 and b.x < -0.030:
			continue
		kit.rod("farbe", middle * Vector3(a.x, a.y, 0.0002), middle * Vector3(b.x, b.y, 0.0002), 0.0020, Color("6b6c6d"), 4, false)
	for at: Vector2 in [Vector2(-0.0213, 0.018), Vector2(0.1278, 0.0198), Vector2(0.3858, 0.019), Vector2(-0.022, -0.1413), Vector2(0.1278, -0.1416), Vector2(0.3567, -0.1423)]:
		_screw(kit, middle, at)
	# Tacho: Gehäusering und Blatt
	var dial := _upright(middle, 0.0473, -0.0748)
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0645, 0), Vector2(0.0645, 0.0085), Vector2(0.0625, 0.0115), Vector2(0.0605, 0.0115), Vector2(0.0588, 0.0095), Vector2(0.0588, 0.003)]), dial, Color("0e0f10"), 48)
	var face := PackedVector2Array()
	for i in 40:
		face.append(Vector2(cos(TAU * i / 40.0), sin(TAU * i / 40.0)) * 0.0592)
	kit.plate("tacho-erfurt", face, middle * Transform3D(Basis.IDENTITY, Vector3(0.0473, -0.0748, 0.0034)), Color.WHITE, _by_size(DIAL_AT, Vector2(-0.061, 0.061), 4000.0))
	# Ringe der roten Tasten und ihre Namen
	kit.plate("pult-erfurt", PackedVector2Array([Vector2(-0.018, 0.0165), Vector2(0.0185, 0.0165), Vector2(0.0185, 0.0325), Vector2(-0.018, 0.0325)]), middle * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.0004)), Color.WHITE,
		_by_size(NAMES_AT, Vector2(-0.020, 0.0330), 4000.0))
	kit.plate("pult-erfurt", PackedVector2Array([Vector2(0.074, 0.0165), Vector2(0.110, 0.0165), Vector2(0.110, 0.0280), Vector2(0.074, 0.0280)]), middle * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.0004)), Color.WHITE,
		_by_size(NAMES_AT, Vector2(0.032, 0.0330), 4000.0))
	_ring(kit, _upright(middle, 0.0, 0.0))
	_ring(kit, _upright(middle, 0.092, 0.001))
	_lens(kit, _upright(middle, 0.092, 0.001, 0.0032), 19)
	# Bordrechner: erhabener Rahmen, das Bild kommt von der App
	var case := middle * Transform3D(Basis.IDENTITY, Vector3(0.2435, -0.0560, 0))
	kit.box("farbe", case * Vector3(0, 0, 0.005), Vector3(0.239, 0.128, 0.010), Color("17181a"), case.basis)
	var bezel := middle * Transform3D(Basis.IDENTITY, Vector3(0.2415, -0.0625, 0))
	kit.box("farbe", bezel * Vector3(0, 0, 0.0070), Vector3(0.2150, 0.1215, 0.0140), Color("101113"), bezel.basis)
	# Aufkleber
	kit.plate("pult-erfurt", PackedVector2Array([Vector2(0.1310, -0.1525), Vector2(0.3455, -0.1525), Vector2(0.3455, -0.1355), Vector2(0.1310, -0.1355)]), middle * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.0006)), Color.WHITE,
		func(p: Vector2) -> Vector2: return _in(STICKER_AT, Vector2(0.004, 0.02) + Vector2((p.x - 0.1310) / 0.2145, (-0.1355 - p.y) / 0.0170) * Vector2(0.992, 0.96)))


## Rechte Platte: 24 Plätze in drei Reihen.
func _keys(kit: MeshKit, white_key: bool) -> void:
	kit.plate("pult-erfurt", _right_outline(), right, Color.WHITE, _by_size(KEYS_AT, Vector2(-0.045, 0.045), 2700.0))
	for at: Vector2 in [Vector2(-0.0205, 0.028), Vector2(0.334, -0.136), Vector2(-0.015, -0.137)]:
		_screw(kit, right, at)
	for r in 3:
		for c in 8:
			var at := _upright(right, KEY_ROWS[r][c], ROW_Y[r])
			var cap: int = CAPS[r][c]
			if cap == -2 and r == 1 and white_key:
				cap = 23
			if cap == -2:
				kit.lathe("farbe", PackedVector2Array([Vector2(0.0170, 0), Vector2(0.0170, 0.0025), Vector2(0.0150, 0.0058), Vector2(0.0105, 0.0082), Vector2(0.0050, 0.0094), Vector2(0, 0.0097)]), at, Color("1a1b1d"), 24)
			elif cap == -3:
				_mirror_stick(kit, at)
			else:
				_ring(kit, at)
				if cap == -1:
					kit.lathe("farbe", PackedVector2Array([Vector2(0.0105, 0.0010), Vector2(0, 0.0011)]), at, KNOB, 18)
				if not ON_KEYS.values().has([r, c]) or cap < 0:
					if cap >= 0:
						_lens(kit, at * Transform3D(Basis.IDENTITY, Vector3(0, 0.0032, 0)), cap)
	# Drehschalter für die Spiegel, ohne Funktion im Spiel
	_knob(kit, _upright(right, KEY_ROWS[0][7], ROW_Y[0]))
	# Sockel des Not-Halts
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0200, 0), Vector2(0.0200, 0.0260), Vector2(0.0170, 0.0290), Vector2(0.0150, 0.0290)]), _upright(right, 0.3650, 0.001), KNOB, 24)
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0158, 0.0280), Vector2(0.0158, 0.0400), Vector2(0.0140, 0.0410)]), _upright(right, 0.3650, 0.001), Color("d8a51e"), 24)


## Konsole links: graue Steinplatte mit Schloss und Richtungsschalter, Kulisse des Fahrhebels, Schalterplatte an der Schräge.
func _left_plates(kit: MeshKit) -> void:
	var flat := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 1.4880, 0))       # x nach rechts, y nach vorn
	var stone := PackedVector2Array([Vector2(-0.2795, -0.784), Vector2(-0.3995, -0.781), Vector2(-0.4350, -0.796), Vector2(-0.4540, -0.832), Vector2(-0.4560, -0.905), Vector2(-0.4030, -0.991), Vector2(-0.3125, -0.991)])
	kit.plate("pult-erfurt", _turned(stone), flat, Color.WHITE, _by_size(STONE_AT, Vector2(-0.470, -0.781), 1600.0))
	# Kulisse: halbrunde Nabe mit Schlitz und Strichen für die Stufen
	var hub := HUB
	for s: float in [-1.0, 1.0]:
		var x := hub.x + s * 0.0225
		var fan: Array[Vector3] = []
		for i in 17:
			var turn := PI * i / 16.0
			fan.append(Vector3(x + s * 0.0060, hub.y + HUB_M * sin(turn), hub.z - HUB_M * cos(turn)))
		kit.polygon("farbe", fan, Vector3(s, 0, 0), KNOB)
		for i in 16:
			kit.quad("farbe", fan[i], fan[i + 1], fan[i + 1] - Vector3(s * 0.0150, 0, 0), fan[i] - Vector3(s * 0.0150, 0, 0), fan[i] - Vector3(x, hub.y, hub.z), KNOB)
	for i in 16:       # Boden des Schlitzes
		var a := PI * i / 16.0
		var b := PI * (i + 1) / 16.0
		kit.quad("farbe", hub + Vector3(-0.016, (HUB_M - 0.005) * sin(a), -(HUB_M - 0.005) * cos(a)), hub + Vector3(-0.016, (HUB_M - 0.005) * sin(b), -(HUB_M - 0.005) * cos(b)), hub + Vector3(0.016, (HUB_M - 0.005) * sin(b), -(HUB_M - 0.005) * cos(b)), hub + Vector3(0.016, (HUB_M - 0.005) * sin(a), -(HUB_M - 0.005) * cos(a)),
			Vector3(0, sin(a), -cos(a)), Color("08090a"))
	for s: float in [-1.0, 1.0]:       # Keile: nach vorn Bremsen, nach hinten Fahren, in der Mitte die Nullstellung
		kit.polygon("farbe", [Vector3(-0.2975 - 0.0012, 1.4876, hub.z + s * 0.010), Vector3(-0.2975 + 0.0012, 1.4876, hub.z + s * 0.010), Vector3(-0.2975 - s * 0.005 + 0.0028, 1.4876, hub.z + s * 0.058), Vector3(-0.2975 - s * 0.005 - 0.0028, 1.4876, hub.z + s * 0.058)],
			Vector3.UP, Color("dddedf"))
	# Schalterplatte
	kit.plate("pult-erfurt", MeshKit.rounded(PackedVector2Array([Vector2(0, 0), Vector2(0.3500, 0), Vector2(0.3500, 0.0470), Vector2(0.3250, 0.0750), Vector2(0, 0.0750)]), 0.009), side, Color.WHITE, _by_size(SIDE_AT, Vector2(0, 0.0750), 2430.0))
	for at: Vector2 in [Vector2(0.3400, 0.0110), Vector2(0.3180, 0.0650), Vector2(0.0080, 0.0650), Vector2(0.0080, 0.0100)]:
		_screw(kit, side, at)
	for at: Vector2 in ON_SIDE.values():
		_ring(kit, _upright(side, at.x / 1000.0, at.y / 1000.0))
	for entry: Array in LAMPS_ON_SIDE.values():
		if not ON_SIDE.values().has(entry[0]):
			_ring(kit, _upright(side, entry[0].x / 1000.0, entry[0].y / 1000.0))
			_lens(kit, _upright(side, entry[0].x / 1000.0, entry[0].y / 1000.0, 0.0032), 21 if entry[1] == "licht-gelb" else 22)


# --- Kleinteile -------------------------------------------------------------------------------------------------------

## Weißer Ring einer Taste, 31 mm.
static func _ring(kit: MeshKit, at: Transform3D) -> void:
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0164, 0.0), Vector2(0.0164, 0.0008)]), at, Color("0c0d0e"), 24)
	kit.lathe("pult-glanz", PackedVector2Array([Vector2(0.0156, 0.0), Vector2(0.0156, 0.0026), Vector2(0.0150, 0.0040), Vector2(0.0138, 0.0048), Vector2(0.0122, 0.0047), Vector2(0.0110, 0.0038), Vector2(0.0104, 0.0024), Vector2(0.0104, 0.0008)]), at, RING, 24)


## Farbige Kappe mit Zeichen, leicht gewölbt.
static func _lens(kit: MeshKit, at: Transform3D, cap: int) -> void:
	@warning_ignore("integer_division")
	var field := Rect2(CAPS_AT.position + Vector2(cap % 8, cap / 8) * CAPS_AT.size, CAPS_AT.size)
	var rows: Array[PackedVector3Array] = []
	var rings: Array[float] = [1.0, 0.72, 0.38, 0.0]
	for i in 20:
		var turn := TAU * i / 20.0
		var row := PackedVector3Array()
		for share in rings:
			row.append(at * Vector3(cos(turn) * 0.0103 * share, 0.0008 * (1.0 - share * share), sin(turn) * 0.0103 * share))
		rows.append(row)
	kit.grid("pult-erfurt", rows, Color.WHITE, true, func(i: int, k: int) -> Vector2:
		var turn := TAU * i / 20.0
		return _in(field, Vector2(0.5, 0.5) + Vector2(cos(turn), sin(turn)) * rings[k] * 0.47))


static func _screw(kit: MeshKit, on: Transform3D, at: Vector2) -> void:
	var here := _upright(on, at.x, at.y)
	kit.lathe("chrom", PackedVector2Array([Vector2(0.0038, 0), Vector2(0.0036, 0.0010), Vector2(0.0018, 0.0012), Vector2(0.0016, 0.0002), Vector2(0, 0.0002)]), here, Color("9da0a4"), 12)


## Schwarzer Drehschalter mit langem Griff, -z ist oben.
static func _knob(kit: MeshKit, at: Transform3D) -> void:
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0102, 0.0010), Vector2(0.0102, 0.0090), Vector2(0.0095, 0.0105), Vector2(0, 0.0108)]), at, KNOB, 20)
	kit.box("farbe", at * Vector3(0, 0.0125, 0.0070), Vector3(0.0082, 0.0190, 0.0330), KNOB, at.basis)
	kit.box("farbe", at * Vector3(0, 0.0222, 0.0195), Vector3(0.0016, 0.0006, 0.0070), Color("e6e7e8"), at.basis)


## Hebel für die Spiegel in quadratischer Fassung.
static func _mirror_stick(kit: MeshKit, at: Transform3D) -> void:
	kit.box("farbe", at * Vector3(0, 0.0020, 0), Vector3(0.0385, 0.0040, 0.0385), Color("0d0e0f"), at.basis)
	for s: float in [-1.0, 1.0]:
		kit.box("farbe", at * Vector3(s * 0.0172, 0.0050, 0), Vector3(0.0040, 0.0030, 0.0385), Color("1c1d1f"), at.basis)
		kit.box("farbe", at * Vector3(0, 0.0050, s * 0.0172), Vector3(0.0304, 0.0030, 0.0040), Color("1c1d1f"), at.basis)
	kit.lathe("farbe", PackedVector2Array([Vector2(0.0125, 0.0040), Vector2(0.0110, 0.0068), Vector2(0.0060, 0.0085), Vector2(0.0052, 0.0125), Vector2(0.0068, 0.0160), Vector2(0.0060, 0.0178), Vector2(0, 0.0182)]), at, Color("18191b"), 20)


func _put(root: Node3D, path: String, kit: MeshKit, at: Transform3D) -> MeshInstance3D:
	var part := _node(kit, at.origin, at.basis)
	_attach.call(root, path, part)
	return part


func _place_control(root: Node3D, control: Dictionary) -> void:
	var kit := MeshKit.new()
	var here := Transform3D.IDENTITY
	match control.function:
		"drive-brake":
			# Kegeliger Schaft mit Manschette und Kugel, an der Nabe ein heller Zeiger.
			kit.lathe("pult-glanz", PackedVector2Array([Vector2(0.0120, 0.0540), Vector2(0.0112, 0.0830), Vector2(0.0094, 0.0935), Vector2(0.0102, 0.0960), Vector2(0.0102, 0.0985), Vector2(0.0080, 0.1005), Vector2(0.0080, 0.1060)]), Transform3D.IDENTITY, KNOB, 20)
			var ball := PackedVector2Array()
			for i in 12:
				var turn := deg_to_rad(-68.0 + 158.0 * i / 11.0)
				ball.append(Vector2(maxf(0.0205 * cos(turn), 0.0), 0.1245 + 0.0205 * sin(turn)))
			kit.lathe("pult-glanz", ball, Transform3D.IDENTITY, KNOB, 24)
			kit.box("farbe", Vector3(0.0292, 0.0420, 0), Vector3(0.0006, 0.0360, 0.0016), Color("e9e6da"))
			_put(root, control.node, kit, Transform3D(Basis.IDENTITY, HUB))
			return
		"emergency-brake":
			kit.lathe("pult-glanz", PackedVector2Array([Vector2(0.0120, 0.0400), Vector2(0.0125, 0.0520), Vector2(0.0195, 0.0560), Vector2(0.0205, 0.0600), Vector2(0.0205, 0.0655), Vector2(0.0185, 0.0695), Vector2(0.0120, 0.0712), Vector2(0, 0.0716)]),
				Transform3D.IDENTITY, Color("b81c24"), 28)
			for i in 3:       # Drehpfeile auf der Kappe
				for k in 4:
					var a := deg_to_rad(120.0 * i + 14.0 * k)
					var b := deg_to_rad(120.0 * i + 14.0 * (k + 1))
					kit.quad("farbe", Vector3(cos(a) * 0.0132, 0.07135, sin(a) * 0.0132), Vector3(cos(a) * 0.0164, 0.0707, sin(a) * 0.0164), Vector3(cos(b) * 0.0164, 0.0707, sin(b) * 0.0164), Vector3(cos(b) * 0.0132, 0.07135, sin(b) * 0.0132), Vector3.UP, Color("f0eeee"))
			_put(root, control.node, kit, _upright(right, 0.3650, 0.001))
			return
		"parking-brake":
			_lens(kit, Transform3D.IDENTITY, 18)
			_put(root, control.node, kit, _upright(middle, 0, 0, 0.0036))
			return
		"reverser":
			kit.lathe("pult-glanz", PackedVector2Array([Vector2(0.0170, 0), Vector2(0.0170, 0.0030), Vector2(0.0150, 0.0045), Vector2(0.0120, 0.0045)]), Transform3D.IDENTITY, RING, 24)
			kit.lathe("farbe", PackedVector2Array([Vector2(0.0125, 0.0010), Vector2(0.0125, 0.0100), Vector2(0.0110, 0.0118), Vector2(0, 0.0120)]), Transform3D.IDENTITY, KNOB, 22)
			kit.box("farbe", Vector3(0, 0.0140, -0.0085), Vector3(0.0105, 0.0180, 0.0420), KNOB)
			kit.box("farbe", Vector3(0, 0.0232, -0.0240), Vector3(0.0018, 0.0006, 0.0080), Color("e6e7e8"))
			_put(root, control.node, kit, Transform3D(Basis.IDENTITY, Vector3(-0.3240, 1.4880, 0.8920)))
			return
		"cab-key":
			kit.lathe("chrom", PackedVector2Array([Vector2(0.0135, 0), Vector2(0.0135, 0.0070), Vector2(0.0118, 0.0090), Vector2(0.0060, 0.0090), Vector2(0.0055, 0.0070), Vector2(0, 0.0070)]), Transform3D.IDENTITY, STEEL, 24)
			kit.box("chrom", Vector3(0, 0.0180, 0), Vector3(0.0026, 0.0220, 0.0100), STEEL)
			kit.box("farbe", Vector3(0, 0.0350, 0), Vector3(0.0070, 0.0200, 0.0240), KNOB)
			_put(root, control.node, kit, Transform3D(Basis.IDENTITY, Vector3(-0.4020, 1.4880, 0.8940)))
			return
		"deadman":
			# Fußtaster auf dem Trittbrett mit erhabenen Ringen
			kit.plate("farbe", MeshKit.rounded(PackedVector2Array([Vector2(-0.050, -0.034), Vector2(-0.030, -0.054), Vector2(0.030, -0.054), Vector2(0.050, -0.034), Vector2(0.050, 0.052), Vector2(-0.050, 0.052)]), 0.014),
				Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0.0060, 0)), Color("141517"))
			for r: float in [0.008, 0.016, 0.024, 0.032]:
				kit.lathe("farbe", PackedVector2Array([Vector2(r + 0.0022, 0.0060), Vector2(r + 0.0014, 0.0090), Vector2(r - 0.0014, 0.0090), Vector2(r - 0.0022, 0.0060)]), Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.008)), Color("8a8c8f"), 24)
			_put(root, control.node, kit, _upright(_tread(), 0.170, 0.030))
			return
		"switch-left", "switch-straight", "switch-right":
			# Die drei Pfeiltasten des Bordrechners. Ihr Bild zeichnet die App, der Knoten hält nur den Platz.
			kit.box("farbe", Vector3.ZERO, Vector3(0.0155, 0.0010, 0.0155), Color("1d58a8"))
			_put(root, control.node, kit, _upright(middle, {"switch-left": 0.1747, "switch-straight": 0.1933, "switch-right": 0.2118}[control.function], -0.0702, 0.0132))
			return
	if ON_SIDE.has(control.function):
		var spot: Vector2 = ON_SIDE[control.function] / 1000.0
		here = _upright(side, spot.x, spot.y)
		if control.function == "sanding":
			_lens(kit, Transform3D(Basis.IDENTITY, Vector3(0, 0.0036, 0)), 20)
		else:
			_knob(kit, Transform3D.IDENTITY)
	elif ON_KEYS.has(control.function):
		var place: Array = ON_KEYS[control.function]
		here = _upright(right, KEY_ROWS[place[0]][place[1]], ROW_Y[place[0]])
		match control.function:
			"indicator-left":       # Ein Griff für beide Richtungen: links dreht diesen Knoten, rechts den darin.
				var turn := Node3D.new()
				turn.transform = here
				_attach.call(root, control.node, turn)
				return
			"indicator-right":
				_knob(kit, Transform3D.IDENTITY)
				here = Transform3D.IDENTITY
			"wiper":
				_knob(kit, Transform3D.IDENTITY)
			_:
				_lens(kit, Transform3D(Basis.IDENTITY, Vector3(0, 0.0036, 0)), CAPS[place[0]][place[1]])
	else:
		push_error("Erfurter Pult: kein Platz für %s" % control.function)
	_put(root, control.node, kit, here)


func _place_instrument(root: Node3D, item: Dictionary) -> void:
	var at := Transform3D.IDENTITY
	match item.element:
		"needle":
			var needle := MeshKit.new()
			needle.box("zeiger", Vector3(0, 0.0215, 0.0012), Vector3(0.0016, 0.0490, 0.0008), Color("eceae0"))
			needle.lathe("farbe", PackedVector2Array([Vector2(0.0050, 0), Vector2(0.0050, 0.0030), Vector2(0, 0.0034)]), Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO), Color("1a1b1d"), 16)
			_put(root, item.node, needle, middle * Transform3D(Basis.IDENTITY, Vector3(0.0473, -0.0748, 0.0050)))
			return
		"lamp":
			if LAMPS_ON_KEYS.has(item.function):
				var place: Array = LAMPS_ON_KEYS[item.function]
				at = _upright(right, KEY_ROWS[place[0]][place[1]], ROW_Y[place[0]])
				_glow(root, item.node, at, place[2])
			elif LAMPS_ON_SIDE.has(item.function):
				var place: Array = LAMPS_ON_SIDE[item.function]
				_glow(root, item.node, _upright(side, place[0].x / 1000.0, place[0].y / 1000.0), place[1])
			else:
				_glow(root, item.node, _upright(middle, 0.0 if item.function == "parking-brake" else 0.092, 0.0), "licht-rot")
			return
	var text := Label3D.new()
	text.text = "–"
	text.font_size = 48
	text.pixel_size = 0.00013
	text.outline_size = 0
	text.modulate = Color("b9d24a") if item.function == "time" else Color("1c2412")
	text.transform = middle * Transform3D(Basis.IDENTITY, Vector3(0.0473 + (-0.0110 if item.function == "time" else 0.0305), -0.0748 - 0.0175, 0.0040))
	_attach.call(root, item.node, text)


## Leuchtende Kappe, die App schaltet sie über die Sichtbarkeit.
func _glow(root: Node3D, path: String, at: Transform3D, material: String) -> void:
	var kit := MeshKit.new()
	kit.lathe(material, PackedVector2Array([Vector2(0.0092, 0), Vector2(0.0080, 0.0007), Vector2(0.0045, 0.0013), Vector2(0, 0.0015)]), Transform3D.IDENTITY, Color.WHITE, 18)
	var part := _put(root, path, kit, at * Transform3D(Basis.IDENTITY, Vector3(0, 0.0036, 0)))
	part.visible = false
