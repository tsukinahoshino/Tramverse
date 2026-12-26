class_name PlaceholderCab
extends RefCounted
## Baut aus einem Fahrerstandsprofil ein PLATZHALTERPULT: Jedes Bedienelement und jede Anzeige bekommt einen Knoten,
## Anordnung und Form sind frei erfunden. Achsen und Ursprung wie beim vorderen Wagenkasten.

const FLOOR_Y := 0.72
const DIAL_M := 0.062
## Plätze der Ziffernanzeigen auf der Tafel, alle oberhalb der Tastenleiste am unteren Bildrand.
const TEXT_AT := {"next-stop": Vector2(0.13, 0.185), "speed": Vector2(0.13, 0.151), "time": Vector2(0.31, 0.151), "line-voltage": Vector2(0.13, 0.117),
	"brake-effort": Vector2(0.31, 0.117), "traction-current": Vector2(0.13, 0.083)}
const DESK := Color("35363a")
const PANEL := Color("1d1e21")
const RIM := Color("47494e")
const SCREEN := Color("0a0d10")
const CONSOLE := Color("2b2c30")
const COLORS := {"emergency-brake": Color("c22f36"), "bell": Color("d9a93c"), "sanding": Color("8a8f98"), "doors-release": Color("3f9a63"), "doors-close": Color("c98b34"),
	"hazard": Color("c4423d"), "drive": Color("3f9a63"), "brake": Color("c98b34"), "deadman": Color("5f636b"), "battery": Color("d9a93c"), "cab-key": Color("c9ccd1"), "parking-brake": Color("b0486a")}

var _material: Callable
var _attach: Callable


func build(cab: Dictionary, material: Callable, attach: Callable) -> Node3D:
	_material = material
	_attach = attach
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var eye: Array = cab.eye.position_m
	var top: float = eye[2] - 0.70
	var kit := MeshKit.new()
	# Pult: vorn flach, zum Fahrer hin geneigt
	kit.box("farbe", Vector3(0, (FLOOR_Y + top - 0.10) / 2.0, 0.50), Vector3(1.62, top - 0.10 - FLOOR_Y, 0.28), DESK)
	kit.quad("farbe", Vector3(-0.86, top + 0.04, 0.42), Vector3(0.86, top + 0.04, 0.42), Vector3(0.86, top - 0.05, 0.98), Vector3(-0.86, top - 0.05, 0.98), Vector3.UP, DESK)
	kit.quad("farbe", Vector3(-0.86, top - 0.05, 0.98), Vector3(0.86, top - 0.05, 0.98), Vector3(0.86, top - 0.13, 0.98), Vector3(-0.86, top - 0.13, 0.98), Vector3.BACK, PANEL)
	kit.quad("farbe", Vector3(-0.86, top - 0.13, 0.98), Vector3(0.86, top - 0.13, 0.98), Vector3(0.86, top - 0.13, 0.42), Vector3(-0.86, top - 0.13, 0.42), Vector3.DOWN, PANEL)
	# Runde Vorderkante mit Handauflage
	kit.rod("farbe", Vector3(-0.86, top - 0.075, 0.985), Vector3(0.86, top - 0.075, 0.985), 0.030, RIM, 14)
	# Ablage unter der Scheibe mit Lüftungsschlitzen
	kit.box("farbe", Vector3(0, top + 0.035, 0.30), Vector3(1.72, 0.02, 0.26), CONSOLE)
	for i in 26:
		kit.box("farbe", Vector3(-0.75 + 0.06 * i, top + 0.047, 0.26), Vector3(0.042, 0.004, 0.10), PANEL)
	# Seitenkonsolen, zum Fahrer gedreht
	for side: float in [-1.0, 1.0]:
		var turn := Basis(Vector3.UP, side * deg_to_rad(-24))
		kit.box("farbe", Vector3(side * 0.80, top - 0.07, 0.98), Vector3(0.26, 0.10, 0.50), CONSOLE, turn)
		kit.box("farbe", Vector3(side * 0.80, top - 0.018, 0.98), Vector3(0.23, 0.006, 0.46), DESK, turn)
	# Anzeigentafel mit Blendschirm: Rahmen, eingelassene dunkle Felder, Schrauben
	var panel_low := Vector3(0, top + 0.03, 0.55)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-28))
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.10, -0.012), Vector3(1.04, 0.25, 0.05), RIM, tilt)
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.10, 0.004), Vector3(0.99, 0.215, 0.024), PANEL, tilt)
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.236, 0.030), Vector3(1.06, 0.014, 0.12), CONSOLE, tilt)
	for side: float in [-1.0, 1.0]:
		kit.box("farbe", panel_low + tilt * Vector3(side * 0.524, 0.115, 0.022), Vector3(0.014, 0.245, 0.10), CONSOLE, tilt)
		for high: float in [0.012, 0.195]:
			kit.rod("farbe", panel_low + tilt * Vector3(side * 0.483, high, 0.014), panel_low + tilt * Vector3(side * 0.483, high, 0.019), 0.0045, RIM, 8)
	for field: Array in [[-0.342, 0.135, 0.25, 0.125], [0.29, 0.116, 0.37, 0.185]]:
		kit.box("farbe", panel_low + tilt * Vector3(field[0], field[1], 0.013), Vector3(field[2] + 0.014, field[3] + 0.014, 0.008), RIM, tilt)
		kit.box("farbe", panel_low + tilt * Vector3(field[0], field[1], 0.0165), Vector3(field[2], field[3], 0.003), SCREEN, tilt)
	var part := MeshInstance3D.new()
	part.mesh = kit.build(material)
	_attach.call(root, "Pultkoerper", part)
	var order := {"left": 0, "right": 0, "bottom": 0, "top": 0}
	for control: Dictionary in cab.controls:
		var zone: String = control.touch.zone
		var i: int = order[zone]
		order[zone] += 1
		var at := Vector3.ZERO
		match zone:
			"right":
				at = Vector3(0.44 + 0.17 * (i % 2), 0, 0.86 - 0.14 * floorf(i / 2.0))
			"left":
				at = Vector3(-0.42 - 0.13 * (i % 3), 0, 0.88 - 0.13 * floorf(i / 3.0))
			"bottom":
				at = Vector3(-0.33 + 0.085 * (i % 8), 0, 0.90 - 0.075 * floorf(i / 8.0))
			_:
				at = Vector3(-0.10 + 0.10 * i, 0, 0.74)
		at.y = top + 0.04 - (at.z - 0.42) / 0.56 * 0.09
		if control.function in ["drive", "brake", "deadman"] and control.element == "pedal":      # Fußpedale auf dem Boden
			at = Vector3({"brake": -0.02, "drive": 0.18, "deadman": -0.24}[control.function], FLOOR_Y + 0.04, 0.92)
		_control(root, control, at)
	var lamps := 0
	var across := 4 if cab.instruments.filter(func(item: Dictionary) -> bool: return item.element == "lamp").size() <= 8 else 5
	var rows := 0
	for item: Dictionary in cab.instruments:
		var place := Vector3.ZERO
		if item.element == "needle":
			place = Vector3(0, 0.134, 0.02)
		elif item.element == "lamp":
			place = Vector3(-0.42 + 0.052 * (lamps % 4) if across == 4 else -0.438 + 0.048 * (lamps % 5), 0.165 - 0.055 * floorf(float(lamps) / across), 0.02)
			lamps += 1
		else:
			var free := Vector2(0.31, 0.083 - 0.034 * rows)
			rows += int(not TEXT_AT.has(item.function))
			var spot: Vector2 = TEXT_AT.get(item.function, free)
			place = Vector3(spot.x, spot.y, 0.02)
		_instrument(root, item, panel_low + tilt * place, tilt)
	return root


func _node(kit: MeshKit, at: Vector3, turn := Basis.IDENTITY) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = kit.build(_material)
	part.transform = Transform3D(turn, at)
	return part


func _control(root: Node3D, control: Dictionary, at: Vector3) -> void:
	var kit := MeshKit.new()
	var color: Color = COLORS.get(control.function, Color("9a98a0"))
	match control.element:
		"lever":
			kit.rod("farbe", Vector3(0, -0.005, 0), Vector3(0, 0.022, 0), 0.040, Color("17181a"), 16)
			kit.rod("farbe", Vector3(0, 0.02, 0), Vector3(0, 0.045, 0), 0.026, Color("26272a"), 14)
			kit.rod("farbe", Vector3(0, 0.04, 0), Vector3(0, 0.17, 0), 0.009, Color("b4b6ba"), 10)
			kit.rod("farbe", Vector3(-0.034, 0.185, 0), Vector3(0.034, 0.185, 0), 0.021, Color("17181a"), 14)
			kit.rod("farbe", Vector3(0, 0.15, 0), Vector3(0, 0.185, 0), 0.016, Color("17181a"), 12)
			if control.function == "drive-brake":
				# Kulisse mit Strichen für die Fahr- und Bremsstufen
				for i in 7:
					kit.box("farbe", Vector3(0.062, 0.004, -0.06 + 0.02 * i), Vector3(0.016 if i == 3 else 0.010, 0.002, 0.0025), Color("d9dade"))
		"switch":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.035, 0), 0.007, color, 6)
		"rotary":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.022, 0), 0.021, Color("1f1e22"), 12)
			kit.box("farbe", Vector3(0, 0.026, -0.008), Vector3(0.008, 0.012, 0.034), Color.WHITE)
		"pedal":
			kit.box("farbe", Vector3(0, 0.012, 0), Vector3(0.07, 0.024, 0.09), color)
		_:
			var wide := 0.034 if control.function == "emergency-brake" else 0.018
			kit.rod("farbe", Vector3(0, -0.004, 0), Vector3(0, 0.006, 0), wide * 1.28, Color("6b6e74") if wide < 0.03 else Color("d9b32c"), 18)
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.013 if wide < 0.03 else 0.034, 0), wide, color, 18)
	_attach.call(root, control.node, _node(kit, at))


## Zeiger drehen um ihre z-Achse, Lampen schaltet die App über die Sichtbarkeit, Ziffern sind Label3D.
func _instrument(root: Node3D, item: Dictionary, at: Vector3, tilt: Basis) -> void:
	match item.element:
		"needle":
			var dial := MeshKit.new()
			dial.rod("farbe", Vector3(0, 0, -0.014), Vector3(0, 0, -0.002), DIAL_M * 1.10, Color("5a5d63"), 36)
			dial.rod("farbe", Vector3(0, 0, -0.012), Vector3(0, 0, -0.0012), DIAL_M, Color("15171a"), 36)
			for i in 17:
				var fine := deg_to_rad(225.0 - 270.0 * i / 16.0)
				var mark := Vector3(cos(fine), sin(fine), 0)
				dial.rod("farbe", mark * DIAL_M * 0.86, mark * DIAL_M * 0.94, 0.0009, Color("c9ccd1"), 4, false)
			for i in 9:
				var angle := deg_to_rad(225.0 - 270.0 * i / 8.0)
				var way := Vector3(cos(angle), sin(angle), 0)
				dial.rod("farbe", way * DIAL_M * 0.76 + Vector3(0, 0, -0.003), way * DIAL_M * 0.93 + Vector3(0, 0, -0.003), 0.0016, Color("f1f2f4"), 4, false)
			_attach.call(root, item.node + "-blatt", _node(dial, at, tilt))
			var needle := MeshKit.new()
			needle.box("farbe", Vector3(0, DIAL_M * 0.33, 0.002), Vector3(0.0032, DIAL_M * 0.92, 0.002), Color("ff5a3c"))
			needle.rod("farbe", Vector3(0, 0, 0), Vector3(0, 0, 0.005), 0.007, Color("26252a"), 10)
			_attach.call(root, item.node, _node(needle, at, tilt))
		"lamp":
			var lamp := MeshKit.new()
			var glow := {"doors-closed": "licht-gruen", "battery": "licht-gruen", "fault": "licht-gelb", "wheel-slip": "licht-gelb", "sanding": "licht-gelb", "indicator": "licht-gelb"}
			lamp.box(glow.get(item.function, "licht-rot"), Vector3.ZERO, Vector3(0.040, 0.030, 0.008), Color.WHITE)
			var part := _node(lamp, at, tilt)
			part.visible = false
			var socket := MeshKit.new()
			socket.box("farbe", Vector3(0, 0, -0.004), Vector3(0.046, 0.036, 0.006), Color("55525a"))
			_attach.call(root, item.node + "-fassung", _node(socket, at, tilt))
			_attach.call(root, item.node, part)
		_:
			var text := Label3D.new()
			text.text = "–"
			text.font_size = 40
			text.pixel_size = 0.0006
			text.modulate = Color("9fe0b4")
			text.outline_size = 0
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			text.transform = Transform3D(tilt, at)
			_attach.call(root, item.node, text)
