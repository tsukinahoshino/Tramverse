class_name PlaceholderCab
extends RefCounted
## Baut aus einem Fahrerstandsprofil ein PLATZHALTERPULT: Jedes Bedienelement und jede Anzeige bekommt einen Knoten,
## Anordnung und Form sind frei erfunden. Achsen und Ursprung wie beim vorderen Wagenkasten.

const FLOOR_Y := 0.72
const DIAL_M := 0.062
## Plätze der Ziffernanzeigen auf der Tafel, alle oberhalb der Tastenleiste am unteren Bildrand.
const TEXT_AT := {"next-stop": Vector2(0.13, 0.185), "speed": Vector2(0.13, 0.151), "time": Vector2(0.31, 0.151), "line-voltage": Vector2(0.13, 0.117),
	"brake-effort": Vector2(0.31, 0.117), "traction-current": Vector2(0.13, 0.083)}
const DESK := Color("3a383f")
const PANEL := Color("29282d")
const COLORS := {"emergency-brake": Color("c22f36"), "bell": Color("d9a93c"), "sanding": Color("8a8f98"), "doors-release": Color("3f9a63"), "doors-close": Color("c98b34"),
	"hazard": Color("c4423d"), "parking-brake": Color("b0486a")}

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
	# Anzeigentafel
	var panel_low := Vector3(0, top + 0.03, 0.55)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-28))
	kit.box("farbe", panel_low + tilt * Vector3(0, 0.10, 0), Vector3(0.96, 0.23, 0.03), PANEL, tilt)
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
				at = Vector3(-0.33 + 0.085 * i, 0, 0.90)
			_:
				at = Vector3(-0.10 + 0.10 * i, 0, 0.74)
		at.y = top + 0.04 - (at.z - 0.42) / 0.56 * 0.09
		_control(root, control, at)
	var lamps := 0
	var rows := 0
	for item: Dictionary in cab.instruments:
		var place := Vector3.ZERO
		if item.element == "needle":
			place = Vector3(0, 0.134, 0.02)
		elif item.element == "lamp":
			place = Vector3(-0.42 + 0.052 * (lamps % 4), 0.165 - 0.055 * floorf(lamps / 4.0), 0.02)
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
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.17, 0), 0.011, Color("a9a9b0"), 8)
			kit.rod("farbe", Vector3(0, 0.15, 0), Vector3(0, 0.23, 0), 0.024, Color("1f1e22"), 10)
		"switch":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.035, 0), 0.007, color, 6)
		"rotary":
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.022, 0), 0.021, Color("1f1e22"), 12)
			kit.box("farbe", Vector3(0, 0.026, -0.008), Vector3(0.008, 0.012, 0.034), Color.WHITE)
		"pedal":
			kit.box("farbe", Vector3(0, 0.012, 0), Vector3(0.07, 0.024, 0.09), color)
		_:
			var wide := 0.034 if control.function == "emergency-brake" else 0.018
			kit.rod("farbe", Vector3.ZERO, Vector3(0, 0.014 if wide < 0.03 else 0.03, 0), wide, color, 12)
	_attach.call(root, control.node, _node(kit, at))


## Zeiger drehen um ihre z-Achse, Lampen schaltet die App über die Sichtbarkeit, Ziffern sind Label3D.
func _instrument(root: Node3D, item: Dictionary, at: Vector3, tilt: Basis) -> void:
	match item.element:
		"needle":
			var dial := MeshKit.new()
			dial.rod("farbe", Vector3(0, 0, -0.012), Vector3(0, 0, -0.004), DIAL_M, Color("f4f2ee"), 28)
			for i in 9:
				var angle := deg_to_rad(225.0 - 270.0 * i / 8.0)
				var way := Vector3(cos(angle), sin(angle), 0)
				dial.rod("farbe", way * DIAL_M * 0.76 + Vector3(0, 0, -0.003), way * DIAL_M * 0.93 + Vector3(0, 0, -0.003), 0.0018, Color("26252a"), 4, false)
			_attach.call(root, item.node + "-blatt", _node(dial, at, tilt))
			var needle := MeshKit.new()
			needle.box("farbe", Vector3(0, DIAL_M * 0.33, 0.002), Vector3(0.004, DIAL_M * 0.88, 0.002), Color("c22f36"))
			needle.rod("farbe", Vector3(0, 0, 0), Vector3(0, 0, 0.005), 0.007, Color("26252a"), 10)
			_attach.call(root, item.node, _node(needle, at, tilt))
		"lamp":
			var lamp := MeshKit.new()
			var glow := {"doors-closed": "licht-gruen", "wheel-slip": "licht-gelb", "sanding": "licht-gelb", "indicator": "licht-gelb"}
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
