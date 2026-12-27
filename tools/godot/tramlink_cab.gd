class_name TramlinkCab
extends ForcityCab
## Pult des Stadler Tramlink, nach einem Foto frei nachgebaut: großer Bildschirm in der Mitte, links davon die Tachoanzeige, rechts im schrägen
## Pultflügel das IBIS, bündig eingelassen und von Tasten umgeben, links Fahrhebel auf der Armlehne. Maße, Belegung und Beschriftung sind angenommen.

## Combino Advanced Erfurt, nach Foto: IBIS in der Mitte statt des großen Bildschirms, rechts nur Tasten.
var centre_device := false

## Glas des IBIS, wie TvCabView.DEVICE_M.
const IBIS_M := Vector2(0.30, 0.169)
## Tasten am rechten und linken Flügel: Funktion -> Platz auf der Fläche (x nach rechts, y nach oben).
const RIGHT_KEYS := {"switch-left": Vector2(-0.07, 0.125), "switch-straight": Vector2(0.0, 0.125), "switch-right": Vector2(0.07, 0.125),
	"doors-release": Vector2(-0.14, -0.125), "doors-close": Vector2(-0.085, -0.125), "door-front": Vector2(-0.030, -0.125),
	"indicator-left": Vector2(0.030, -0.125), "indicator-right": Vector2(0.085, -0.125), "hazard": Vector2(0.14, -0.125),
	"headlight": Vector2(0.195, 0.055), "interior-light": Vector2(0.195, -0.005), "wiper": Vector2(0.195, -0.065)}
const LEFT_KEYS := {"emergency-brake": Vector2(0.075, 0.080), "sanding": Vector2(0.0, 0.085), "pantograph": Vector2(-0.075, 0.085),
	"reverser": Vector2(-0.075, 0.005), "cab-key": Vector2(0.0, 0.005), "battery": Vector2(0.075, 0.005), "parking-brake": Vector2(-0.075, -0.075)}
## Werte auf dem mittleren Bildschirm.
const MIDDLE_TEXTS := {"next-stop": Vector2(-0.165, 0.100), "time": Vector2(0.075, 0.100), "speed": Vector2(-0.165, 0.062), "line-voltage": Vector2(-0.165, 0.030),
	"traction-current": Vector2(-0.165, -0.002), "brake-effort": Vector2(0.045, 0.062), "battery": Vector2(0.045, 0.030)}


func build(cab: Dictionary, material: Callable, attach: Callable, walls := PackedVector2Array()) -> Node3D:
	_material = material
	_attach = attach
	_walls = walls if walls.size() > 1 else PackedVector2Array([Vector2(0.12, 0.88), Vector2(2.0, 0.88)])
	var root := Node3D.new()
	root.name = "Fahrerstand"
	var eye: Array = cab.eye.position_m
	var seat_z: float = eye[0]
	var top: float = eye[2] - 0.72
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-34))
	var middle := Transform3D(tilt, Vector3(-0.02, top + 0.13, 0.56))
	var right := Transform3D(Basis(Vector3.UP, deg_to_rad(-30)) * tilt, Vector3(0.47, top + 0.16, 0.66))
	var left := Transform3D(Basis(Vector3.UP, deg_to_rad(30)) * tilt, Vector3(-0.50, top + 0.13, 0.66))
	var kit := MeshKit.new()
	_close(kit, top, SHELL, SHELL)
	for side: float in [-1.0, 1.0]:
		_side_console(kit, side, top - 0.10, 1.25, func(_z: float) -> float: return 0.70, SHELL)
	_partition(kit, eye[2])
	# Unterbau unter Mitte und Flügeln, dazwischen der Fußraum
	for side: float in [-1.0, 1.0]:
		kit.box("farbe", Vector3(side * 0.56, (FLOOR_Y + top) / 2.0, 0.58), Vector3(0.40, top - FLOOR_Y, 0.22), SHELL, Basis(Vector3.UP, -side * deg_to_rad(30)))
	kit.box("farbe", Vector3(0, top - 0.02, 0.48), Vector3(0.66, 0.10, 0.16), SHELL)
	kit.box("farbe", Vector3(0, FLOOR_Y + 0.02, 0.82), Vector3(0.52, 0.02, 0.44), LOCKER, Basis(Vector3.RIGHT, deg_to_rad(8)))      # Trittblech
	_panel(kit, middle, Vector2(0.66, 0.34))
	_panel(kit, right, Vector2(0.46, 0.34))
	_panel(kit, left, Vector2(0.28, 0.30))
	if not centre_device:
		_screen(kit, middle * Transform3D(Basis.IDENTITY, Vector3(0.09, 0.005, 0.040)), Vector2(0.37, 0.25))
	# IBIS: Glas bündig im Flügel, ringsum ein flacher Rahmen
	var ibis := right * Transform3D(Basis.IDENTITY, Vector3(-0.025, 0.0, 0.022))
	if centre_device:
		ibis = middle * Transform3D(Basis.IDENTITY, Vector3(0.07, 0.025, 0.022))
	for side: float in [-1.0, 1.0]:
		kit.box("farbe", ibis * Vector3(side * (IBIS_M.x / 2.0 + 0.011), 0, 0), Vector3(0.022, IBIS_M.y + 0.044, 0.014), RIM, ibis.basis)
		kit.box("farbe", ibis * Vector3(0, side * (IBIS_M.y / 2.0 + 0.011), 0), Vector3(IBIS_M.x, 0.022, 0.014), RIM, ibis.basis)
	kit.box("farbe", ibis * Vector3(0, 0, -0.008), Vector3(IBIS_M.x, IBIS_M.y, 0.006), SCREEN, ibis.basis)
	var part := MeshInstance3D.new()
	part.mesh = kit.build(material)
	_attach.call(root, "Pultkoerper", part)
	var spot := Node3D.new()
	spot.transform = ibis
	_attach.call(root, "Pult/ibis", spot)

	var rest := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(5)), Vector3(-0.40, top - 0.02, seat_z - 0.08))
	var arm := MeshKit.new()
	_armrest(arm, rest)
	var armrest := MeshInstance3D.new()
	armrest.mesh = arm.build(material)
	_attach.call(root, "Armlehne", armrest)
	var spare := 0
	for control: Dictionary in cab.controls:
		var at := Transform3D.IDENTITY
		var on := right
		var place := Vector2.ZERO
		match control.function:
			"drive-brake":
				at = rest * Transform3D(Basis.IDENTITY, Vector3(0, 0.035, -0.20))
			"bell":
				at.origin = Vector3(0.16, FLOOR_Y + 0.05, 0.90)
			"deadman":
				at.origin = Vector3(-0.14, FLOOR_Y + 0.05, 0.90)
			_:
				if LEFT_KEYS.has(control.function):
					on = left
					place = LEFT_KEYS[control.function]
				elif RIGHT_KEYS.has(control.function):
					place = RIGHT_KEYS[control.function]
				else:
					place = Vector2(-0.195, 0.055 - 0.060 * spare)
					spare += 1
				if centre_device and on == right:
					place.y *= 0.5
				# Tasten stehen mit ihrer Höhe (+y) senkrecht aus der Fläche.
				at = on * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90)), Vector3(place.x, place.y, 0.022))
		_forcity_control(root, control, at)
	var lamps := 0
	var free := 0
	var screen := middle * Transform3D(Basis.IDENTITY, Vector3(0.09, 0.005, 0.044))
	for item: Dictionary in cab.instruments:
		var on := screen
		var at := Vector3.ZERO
		if item.element == "needle":
			on = middle
			at = Vector3(-0.225, 0.04, 0.045)
		elif item.element == "lamp":
			@warning_ignore("integer_division")
			at = Vector3(-0.130 + 0.065 * (lamps % 5), -0.052 - 0.040 * (lamps / 5), 0.004)
			if centre_device:
				on = middle
				@warning_ignore("integer_division")
				at = Vector3(-0.045 + 0.055 * (lamps % 5), -0.095 - 0.035 * (lamps / 5), 0.016)
			lamps += 1
		elif MIDDLE_TEXTS.has(item.function):
			at = Vector3(MIDDLE_TEXTS[item.function].x, MIDDLE_TEXTS[item.function].y, 0.003)
		else:
			at = Vector3(0.045, -0.002 - 0.030 * free, 0.003)
			free += 1
		if centre_device and item.element != "needle" and item.element != "lamp":
			# Ohne großen Bildschirm stehen die Werte unter dem Tacho und über dem IBIS.
			on = middle
			at = Vector3(-0.02, 0.150, 0.016) if item.function == "next-stop" else Vector3(0.17, 0.150, 0.016) if item.function == "time" else Vector3(-0.29, -0.050 - 0.022 * (free % 6), 0.016)
			free += int(item.function not in ["next-stop", "time"])
		_instrument(root, item, on * at, on.basis)
		var made := root.get_node(NodePath(item.node))
		if made is Label3D:
			made.pixel_size = 0.00040
	return root


## Pultfläche mit abgesetztem Rand. at: Mitte, +z zum Fahrer.
func _panel(kit: MeshKit, at: Transform3D, size: Vector2) -> void:
	kit.box("farbe", at * Vector3(0, 0, -0.030), Vector3(size.x + 0.03, size.y + 0.03, 0.060), SHELL, at.basis)
	kit.box("farbe", at * Vector3(0, 0, 0.006), Vector3(size.x, size.y, 0.014), GREY.darkened(0.45), at.basis)
	kit.rod("farbe", at * Vector3(-size.x / 2.0, size.y / 2.0 + 0.012, -0.020), at * Vector3(size.x / 2.0, size.y / 2.0 + 0.012, -0.020), 0.026, SOFT, 12)
