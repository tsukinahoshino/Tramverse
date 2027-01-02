class_name ForcityCab
extends PlaceholderCab
## Pult der ForCity-Plus-Familie (46T, 47T, 48T), nach einem Foto aus einem 48T frei nachgebaut: großer Bildschirm vor dem Fahrer, rechts ein
## schräges Pult mit farbigen Tasten, Gefahrbremse und zweitem Bildschirm, links Armlehne mit Fahrhebel und Leiste mit Drehschaltern.
## Belegung und Beschriftung der Tasten, Maße und die Übertragung auf 46T und 47T sind angenommen.

const SHELL := Color("1b1c1f")
const SOFT := Color("26272b")
const GREY := Color("5c6066")
const LOCKER := Color("9a9c9b")
const TRIM := Color("c9c6b8")
const CLOTH := Color("77706a")
## Farbe der Leuchttasten auf dem rechten Pult.
const KEYS := {"doors-release": Color("35a35a"), "doors-close": Color("e0a72e"), "sanding": Color("d9dade"), "hazard": Color("c83a34"), "indicator-left": Color("35a35a"),
	"indicator-right": Color("35a35a"), "headlight": Color("3a6fc4"), "pantograph": Color("3a6fc4"), "interior-light": Color("d9c23a"), "door-front": Color("35a35a"),
	"switch-left": Color("d9dade"), "switch-straight": Color("d9dade"), "switch-right": Color("d9dade"), "wiper": Color("3a6fc4")}
const LEFT := ["reverser", "cab-key", "battery", "parking-brake"]
## Bild des Bordrechners, dieselbe Größe wie DEVICE_M in game/systems/vehicles/cab_view.gd.
const TERMINAL_M := Vector2(0.30, 0.169)
## Breite der Leiste mit den Drehschaltern.
const SILL_M := 0.20
const TEXTS := {"speed": Vector2(-0.205, 0.100), "line-voltage": Vector2(-0.205, 0.066), "traction-current": Vector2(-0.205, 0.032),
	"brake-effort": Vector2(0.098, 0.100), "battery": Vector2(0.098, 0.066)}

## So weit ist das rechte Pult zur Mitte gerückt.
var _inset := 0.0


func build(cab: Dictionary, material: Callable, attach: Callable, walls := PackedVector2Array()) -> Node3D:
	_material = material
	_attach = attach
	_walls = walls if walls.size() > 1 else PackedVector2Array([Vector2(0.12, 0.88), Vector2(2.0, 0.88)])
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var eye: Array = cab.eye.position_m
	var seat_z: float = eye[0]
	var top: float = eye[2] - 0.72
	var front := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-32)), Vector3(0, top + 0.105, 0.56))
	# x läuft am Pult entlang nach hinten, y aus der Fläche heraus, z zum Fahrer.
	var along := Vector3(0.52, 0, 0.855).normalized()
	var turned := Basis(along, Vector3.UP, along.cross(Vector3.UP))
	var right := Transform3D(turned * Basis(Vector3.RIGHT, deg_to_rad(20)), Vector3(0.68, top + 0.015, 0.87))
	# Der Kopf läuft nach vorn schmal zu: Das Tastenpult rückt so weit zur Mitte, dass keine Ecke durch die Wand steht.
	_inset = 0.0
	for along_m: float in [-0.45, -0.3, -0.15, 0.0, 0.15, 0.3, 0.45]:
		var edge := right * Vector3(along_m, 0.0, -0.16)
		_inset = maxf(_inset, edge.x + 0.01 - _half(edge.z))
	right.origin.x -= _inset
	var kit := MeshKit.new()
	_shell(kit, top)
	_partition(kit, eye[2])
	_screen(kit, front, Vector2(0.45, 0.27))
	_right_desk(kit, right, turned, top)
	var second := right * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(26)), Vector3(0.225, 0.075, -0.055))
	second.basis *= Basis(Vector3.RIGHT, deg_to_rad(-90))
	_screen(kit, second, Vector2(0.29, 0.18))
	var rest := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(5)), Vector3(-0.37, top + 0.02, seat_z - 0.10))
	_armrest(kit, rest)
	# Leiste mit den Drehschaltern, liegt an der linken Wand an
	var ahead := Vector3(SILL_M / 2.0 + 0.02 - _half(0.62), top + 0.01, 0.62)
	var behind := Vector3(SILL_M / 2.0 + 0.02 - _half(1.30), top + 0.01, 1.30)
	var beside := (behind - ahead).normalized()
	var sill := Transform3D(Basis(Vector3.UP.cross(beside), Vector3.UP, beside) * Basis(Vector3.BACK, deg_to_rad(-14)), (ahead + behind) / 2.0)
	kit.box("farbe", sill * Vector3(0, -0.05, 0), Vector3(SILL_M, 0.10, 0.74), SHELL, sill.basis)
	kit.box("farbe", sill * Vector3(0, 0.002, 0), Vector3(SILL_M - 0.04, 0.006, 0.70), SOFT, sill.basis)
	_terminal(kit, root, Vector3(eye[1], eye[2], eye[0]))
	var part := MeshInstance3D.new()
	part.mesh = kit.build(material)
	_attach.call(root, "Pultkoerper", part)

	var keys := 0
	var knobs := 0
	for control: Dictionary in cab.controls:
		var at := Transform3D.IDENTITY
		match control.function:
			"drive-brake":
				at = rest * Transform3D(Basis.IDENTITY, Vector3(0, 0.035, -0.20))
			"emergency-brake":
				at = right * Transform3D(Basis.IDENTITY, Vector3(-0.355, 0.004, 0.055))
			"bell":
				at.origin = Vector3(0.16, FLOOR_Y + 0.04, 0.90)
			"deadman":
				at.origin = Vector3(-0.14, FLOOR_Y + 0.04, 0.90)
			_:
				if control.function in LEFT:
					at = sill * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.005, -0.13 + 0.105 * knobs))
					knobs += 1
				else:
					@warning_ignore("integer_division")
					at = right * Transform3D(Basis.IDENTITY, Vector3(-0.285 + 0.052 * (keys % 6), 0.004, -0.075 + 0.055 * (keys / 6)))
					keys += 1
		_forcity_control(root, control, at)
	_instruments(root, cab, front, second)
	return root


## Gehäuse des Bordrechners links neben der Anzeige, Lage nach einem Foto aus dem 48T, Maße angenommen. Das Bild setzt die App an den Knoten
## Pult/ibis. Er rückt auf der Blicklinie so weit zum Fahrer, dass keine Ecke durch die geneigte Scheibe steht.
func _terminal(kit: MeshKit, root: Node3D, head: Vector3) -> void:
	var look := Basis(Vector3(0.9063, 0.0, -0.4226), Vector3(-0.1786, 0.9063, -0.3830), Vector3(0.3830, 0.4226, 0.8214)).orthonormalized()
	var size := Vector2(TERMINAL_M.x + 0.07, TERMINAL_M.y + 0.07)
	var at := Transform3D.IDENTITY
	for step in 20:
		at = Transform3D(look, head.lerp(Vector3(-0.66, 1.80, 0.55), 1.0 - 0.025 * step))
		var fits := true
		for back: float in [0.0, -0.112]:
			for high: float in [-size.y / 2.0, size.y / 2.0]:
				var corner := at * Vector3(-size.x / 2.0, high, back)
				fits = fits and -corner.x < _half(corner.z - 0.22) - 0.02      # oben liegt die Wand weiter hinten als auf Pulthöhe
		if fits:
			break
	kit.box("farbe", at * Vector3(0, 0, -0.057), Vector3(size.x, size.y, 0.11), Color("17181b"), at.basis)
	kit.box("farbe", at * Vector3(0, -size.y / 2.0 - 0.17, -0.062), Vector3(0.16, 0.34, 0.07), Color("17181b"), at.basis)
	for side: float in [-1.0, 1.0]:
		kit.box("farbe", at * Vector3(side * (size.x - 0.028) / 2.0, 0, 0.004), Vector3(0.028, size.y, 0.016), Color("2c2e33"), at.basis)
		kit.box("farbe", at * Vector3(0, side * (size.y - 0.028) / 2.0, 0.004), Vector3(size.x - 0.056, 0.028, 0.016), Color("2c2e33"), at.basis)
	var spot := Node3D.new()
	spot.transform = at
	_attach.call(root, "Pult/ibis", spot)


## Ablage unter der Scheibe, Träger des Bildschirms, Beinraum und Rollo an der Seitenscheibe.
func _shell(kit: MeshKit, top: float) -> void:
	_close(kit, top, SHELL, SHELL)
	_side_console(kit, -1.0, top - 0.06, 1.34, func(z: float) -> float: return minf(0.70, _half(z) - SILL_M), SHELL)
	# rechts läuft der Unterbau schräg hinter dem Tastenpult entlang bis an die Wand
	_side_console(kit, 1.0, top - 0.06, 1.30, func(z: float) -> float: return minf(0.446 - _inset + maxf(z - 0.485, 0.0) * 0.608, _half(z)), SHELL)
	var wide := _half(WALL_Z)
	kit.rod("farbe", Vector3(-wide, top + 0.012, WALL_Z + 0.01), Vector3(wide, top + 0.012, WALL_Z + 0.01), 0.028, SHELL, 12)
	for i in 24:
		kit.box("farbe", Vector3(-0.575 + 0.05 * i, top + 0.043, 0.32), Vector3(0.034, 0.004, 0.09), SOFT)
	kit.box("farbe", Vector3(0, top - 0.09, 0.47), Vector3(0.50, 0.24, 0.16), SHELL, Basis(Vector3.RIGHT, deg_to_rad(-12)))
	kit.box("farbe", Vector3(0, (FLOOR_Y + top - 0.12) / 2.0, 0.49), Vector3(0.50, top - 0.12 - FLOOR_Y, 0.12), SOFT)      # Sockel bis zum Boden
	kit.box("farbe", Vector3(0, FLOOR_Y + 0.05, 0.80), Vector3(0.62, 0.06, 0.34), GREY, Basis(Vector3.RIGHT, deg_to_rad(14)))      # Fußstütze


## Bildschirm in Gehäuse mit runder Oberkante. at: Mitte der Scheibe, +z zum Fahrer.
func _screen(kit: MeshKit, at: Transform3D, size: Vector2) -> void:
	kit.box("farbe", at * Vector3(0, 0, -0.030), Vector3(size.x + 0.07, size.y + 0.06, 0.050), SHELL, at.basis)
	kit.box("farbe", at * Vector3(0, 0, -0.006), Vector3(size.x + 0.030, size.y + 0.026, 0.010), GREY, at.basis)
	kit.box("farbe", at * Vector3(0, 0, -0.002), Vector3(size.x + 0.020, size.y + 0.018, 0.008), Color("101215"), at.basis)
	kit.box("farbe", at * Vector3(0, 0, 0.0005), Vector3(size.x, size.y, 0.004), SCREEN, at.basis)
	kit.rod("farbe", at * Vector3(-size.x / 2.0 - 0.035, size.y / 2.0 + 0.030, -0.028), at * Vector3(size.x / 2.0 + 0.035, size.y / 2.0 + 0.030, -0.028), 0.025, SHELL, 12)


func _right_desk(kit: MeshKit, right: Transform3D, turned: Basis, top: float) -> void:
	kit.box("farbe", right * Vector3(0, -0.035, 0), Vector3(0.90, 0.07, 0.32), SHELL, right.basis)
	kit.box("farbe", right * Vector3(-0.155, 0.001, 0.0), Vector3(0.52, 0.006, 0.27), GREY, right.basis)
	kit.rod("farbe", right * Vector3(-0.45, -0.025, 0.165), right * Vector3(0.45, -0.025, 0.165), 0.022, SOFT, 12)
	# heller Schrank darunter mit zwei Türen
	var middle := Vector3(0.71 - _inset, (FLOOR_Y + top - 0.09) / 2.0, 0.88)
	kit.box("farbe", middle, Vector3(0.86, top - 0.09 - FLOOR_Y, 0.24), LOCKER, turned)
	for x: float in [-0.21, 0.21]:
		kit.box("farbe", middle + turned * Vector3(x, 0, 0.121), Vector3(0.40, top - 0.15 - FLOOR_Y, 0.006), TRIM, turned)
		kit.box("farbe", middle + turned * Vector3(x * 0.25, 0.12, 0.128), Vector3(0.022, 0.07, 0.012), SHELL, turned)


func _armrest(kit: MeshKit, rest: Transform3D) -> void:
	kit.box("farbe", rest * Vector3(0, 0, 0.10), Vector3(0.105, 0.055, 0.46), SOFT, rest.basis)
	for x: float in [-0.052, 0.052]:
		kit.rod("farbe", rest * Vector3(x, 0.006, -0.13), rest * Vector3(x, 0.006, 0.33), 0.022, SOFT, 10)
	kit.box("farbe", rest * Vector3(0, 0.004, -0.20), Vector3(0.125, 0.075, 0.17), SHELL, rest.basis)
	kit.rod("farbe", rest * Vector3(0, 0.030, 0.02), rest * Vector3(0, 0.038, 0.02), 0.014, GREY, 14)
	kit.rod("farbe", rest * Vector3(-0.02, -0.02, 0.22), rest * Vector3(-0.02, -0.42, 0.26), 0.030, SHELL, 10)


func _forcity_control(root: Node3D, control: Dictionary, at: Transform3D) -> void:
	var kit := MeshKit.new()
	match control.function:
		"drive-brake":      # hoher Blockgriff mit heller Kappe
			kit.box("farbe", Vector3(0, 0.012, 0), Vector3(0.074, 0.024, 0.074), SOFT)
			kit.box("farbe", Vector3(0, 0.080, 0), Vector3(0.078, 0.125, 0.060), Color("121315"))
			kit.rod("farbe", Vector3(-0.039, 0.142, 0), Vector3(0.039, 0.142, 0), 0.030, Color("121315"), 16)
			kit.box("farbe", Vector3(0, 0.171, 0), Vector3(0.036, 0.004, 0.022), GREY)
		"emergency-brake":
			kit.box("farbe", Vector3(0, 0.004, 0), Vector3(0.076, 0.010, 0.076), Color("d9b32c"))
			kit.rod("farbe", Vector3(0, 0.008, 0), Vector3(0, 0.030, 0), 0.016, SHELL, 14)
			kit.rod("farbe", Vector3(0, 0.030, 0), Vector3(0, 0.046, 0), 0.030, Color("c22f36"), 22)
			kit.rod("farbe", Vector3(0, 0.046, 0), Vector3(0, 0.052, 0), 0.022, Color("c22f36"), 22)
		"bell", "deadman":
			kit.box("farbe", Vector3(0, 0.012, 0), Vector3(0.11, 0.022, 0.15), GREY)
			for i in 5:
				kit.box("farbe", Vector3(0, 0.025, -0.055 + 0.027 * i), Vector3(0.095, 0.005, 0.010), SHELL)
		_:
			if control.function in LEFT:
				kit.rod("farbe", Vector3(0, -0.002, 0), Vector3(0, 0.005, 0), 0.030, GREY, 20)
				kit.rod("farbe", Vector3(0, 0.004, 0), Vector3(0, 0.022, 0), 0.020, COLORS.get(control.function, SHELL) if control.function == "parking-brake" else SHELL, 16)
				kit.box("farbe", Vector3(0, 0.024, -0.009), Vector3(0.006, 0.005, 0.020), Color.WHITE)
			else:
				kit.box("farbe", Vector3(0, 0.001, 0), Vector3(0.044, 0.008, 0.044), SHELL)
				kit.box("farbe", Vector3(0, 0.008, 0), Vector3(0.034, 0.012, 0.034), KEYS.get(control.function, Color("d9dade")))
	_attach.call(root, control.node, _node(kit, at.origin, at.basis))


## Zeiger, Werte und Meldelampen auf dem großen Bildschirm, Halt und Uhr auf dem rechten.
func _instruments(root: Node3D, cab: Dictionary, front: Transform3D, second: Transform3D) -> void:
	var lamps := 0
	var free := 0
	for item: Dictionary in cab.instruments:
		var on := front
		var at := Vector3.ZERO
		if item.element == "needle":
			at = Vector3(0, 0.045, 0.018)
		elif item.element == "lamp":
			@warning_ignore("integer_division")
			at = Vector3(-0.150 + 0.075 * (lamps % 5), -0.058 - 0.043 * (lamps / 5), 0.006)
			lamps += 1
		elif item.function in ["next-stop", "time"]:
			on = second
			at = Vector3(-0.125, 0.055 if item.function == "time" else 0.010, 0.004)
		elif TEXTS.has(item.function):
			at = Vector3(TEXTS[item.function].x, TEXTS[item.function].y, 0.004)
		else:
			at = Vector3(0.098, 0.032 - 0.034 * free, 0.004)
			free += 1
		_instrument(root, item, on * at, on.basis)
		var made := root.get_node(NodePath(item.node))
		if made is Label3D:
			made.pixel_size = 0.00045
