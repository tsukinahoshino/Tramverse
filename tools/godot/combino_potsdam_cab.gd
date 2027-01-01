class_name CombinoPotsdamCab
extends PlaceholderCab
## Annäherung an das Potsdamer Pult beider Serienlängen, kein maßhaltiges Original:
## Siemens-Firmenvideo 2018 (Versuchswagen 400, mit Sonderausrüstung):
## https://video.golem.de/auto/21831/autonome-tram-in-potsdam-firmenvideo.html
## Dort sichtbar: türkisgrünes Pult, analoger Rundtacho links neben dem mittleren
## Bildschirm, rechts ein Tastenfeld. Die zusätzliche Automatik-Bedieneinheit
## gehört NICHT zum Serienpult. Der genaue Serienstand, Maße und Tastenbelegung
## sind nicht nachgewiesen; Funktionszuordnung bleibt angenommen.
## Siemens-Modernisierungsbroschüre (XL fügt Mittelmodule hinzu):
## https://assets.new.siemens.com/siemens/assets/api/uuid:a4fbdcdfeb2f996950fde697aba74c98ce679b89/combino-potsdam-brochure-de.pdf

const TURQUOISE := Color("206866")
const LIGHT_HOUSING := Color("a3a5a3")
const DARK_TRIM := Color("303539")


func build(cab: Dictionary, material: Callable, attach: Callable, walls := PackedVector2Array()) -> Node3D:
	_material = material
	_attach = attach
	_walls = walls if walls.size() > 1 else PackedVector2Array([Vector2(0.12, 0.88), Vector2(2.0, 0.88)])
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var eye: Array = cab.eye.position_m
	var top: float = eye[2] - 0.70
	var half := minf(0.82, _half(0.55))
	var kit := MeshKit.new()
	_close(kit, top, LIGHT_HOUSING, TURQUOISE)
	# Die bestehende Fahrzeuggeometrie enthält die verglaste Trennwand.
	# Pult um den Fahrer mit seitlichen Sockeln und freiem Fußraum.
	for side: float in [-1.0, 1.0]:
		_side_console(kit, side, top - 0.17, 1.37, func(_z: float) -> float: return 0.59, LIGHT_HOUSING)
		kit.box("farbe", Vector3(side * (half - 0.12), top - 0.26, 0.63), Vector3(0.21, 0.46, 0.32), LIGHT_HOUSING)
	var mid := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-38)), Vector3(-0.02, top + 0.13, 0.60))
	var right := Transform3D(Basis(Vector3.UP, deg_to_rad(-19)) * mid.basis, Vector3(half * 0.67, top + 0.11, 0.68))
	var width := minf(0.74, half * 0.98)
	_bank(kit, mid, Vector2(width, 0.27))
	_bank(kit, right, Vector2(minf(0.40, half * 0.58), 0.26))
	var screen := mid * Transform3D(Basis.IDENTITY, Vector3(0.10, 0, 0.013))
	kit.box("farbe", screen * Vector3(0, 0, -0.003), Vector3(0.36, 0.235, 0.017), DARK_TRIM, screen.basis)
	kit.box("farbe", screen * Vector3(0, 0, 0.007), Vector3(0.32, 0.20, 0.006), SCREEN, screen.basis)
	# Linker waagerechter Pultflügel; Fahrhebel vom rechten Rand auf die
	# innere Seite dieses Flügels. Serienbedienung im Spiel unverändert.
	kit.box("farbe", Vector3(-half * 0.76, top - 0.045, 0.97), Vector3(0.30, 0.12, 0.62), TURQUOISE)
	kit.box("farbe", Vector3(-0.42, top - 0.025, 1.08), Vector3(0.15, 0.11, 0.36), DARK_TRIM)
	kit.box("farbe", Vector3(0, FLOOR_Y + 0.018, 0.89), Vector3(0.48, 0.022, 0.35), DARK_TRIM)
	var body := MeshInstance3D.new()
	body.mesh = kit.build(material)
	_attach.call(root, "Pultkoerper", body)
	# Das vorhandene, separat gerenderte IBIS-Gehäuse bleibt erhalten (links).
	var left_index := 0
	var right_index := 0
	for control: Dictionary in cab.controls:
		var at := Vector3.ZERO
		var on_right := false
		match control.function:
			"drive-brake":
				at = Vector3(-0.42, top + 0.03, 1.08)
			"bell", "deadman":
				at = Vector3(0.16 if control.function == "bell" else -0.14, FLOOR_Y + 0.04, 0.92)
			"emergency-brake", "sanding", "reverser", "parking-brake", "pantograph", "battery", "cab-key":
				at = Vector3(-half * 0.76 + 0.10 * (left_index % 3 - 1), top + 0.015, 0.74 + 0.125 * floorf(left_index / 3.0))
				left_index += 1
			_:
				at = right * Vector3(-0.12 + 0.08 * (right_index % 4), 0.085 - 0.085 * floorf(right_index / 4.0), 0.015)
				right_index += 1
				on_right = true
		_control(root, control, at)
		if on_right:
			var node := root.get_node(NodePath(control.node)) as Node3D
			node.basis = right.basis * Basis(Vector3.RIGHT, deg_to_rad(90))
	var lamps := 0
	var labels := 0
	for item: Dictionary in cab.instruments:
		var panel := mid
		var pos := Vector3.ZERO
		match item.element:
			"needle":
				pos = Vector3(-0.19, 0.005, 0.025)
			"lamp":
				panel = screen
				pos = Vector3(-0.12 + 0.06 * (lamps % 5), -0.075 - 0.027 * floorf(lamps / 5.0), 0.016)
				lamps += 1
			_:
				panel = screen
				pos = Vector3(-0.145 + 0.15 * (labels % 2), 0.075 - 0.038 * floorf(labels / 2.0), 0.016)
				labels += 1
		_instrument(root, item, panel * pos, panel.basis)
		var made := root.get_node(NodePath(item.node))
		if made is Label3D:
			made.pixel_size = 0.00036
	return root


func _bank(kit: MeshKit, at: Transform3D, size: Vector2) -> void:
	kit.box("farbe", at * Vector3(0, 0, -0.035), Vector3(size.x, size.y, 0.07), TURQUOISE, at.basis)
	kit.box("farbe", at * Vector3(0, 0, 0.002), Vector3(size.x - 0.016, size.y - 0.016, 0.010), DARK_TRIM.lerp(TURQUOISE, 0.3), at.basis)
