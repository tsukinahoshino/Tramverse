extends TvCab
## Fahrerstand: Pult als Platzhaltermodell und Touchflächen, beides aus dem Fahrerstandsprofil. Tastatur für Windows inbegriffen.

const Lever := preload("res://systems/vehicles/touch/lever.gd")
const Pedal := preload("res://systems/vehicles/touch/pedal.gd")
const DoorStrip := preload("res://systems/vehicles/touch/door_strip.gd")
const Push := preload("res://core/touch/push.gd")
const Stepper := preload("res://systems/vehicles/touch/stepper.gd")
const Gauge := preload("res://systems/vehicles/touch/gauge.gd")
const SwitchPanel := preload("res://systems/vehicles/touch/switch_panel.gd")
const NextStop := preload("res://systems/vehicles/touch/next_stop.gd")

## Aussehen je Funktion: Bildzeichen, Beschriftung, Farbe. Das Profil bestimmt, welche Funktionen es gibt.
const LOOK := {
	&"bell": ["bell", "Klingel", "f0b64a"], &"sanding": ["sand", "Sanden", "c9cdd6"], &"doors-release": ["doors-open", "Türen frei", "5fcf8a"],
	&"doors-close": ["doors-close", "Türen zu", "f0b64a"], &"emergency-brake": ["emergency", "Gefahr", "e5484f"], &"parking-brake": ["parking", "", "e5484f"],
	&"pantograph": ["pantograph", "", "7fb5e6"], &"headlight": ["light", "", "7fb5e6"], &"indicator-left": ["left", "", "5fcf8a"], &"indicator-right": ["right", "", "5fcf8a"],
	&"hazard": ["hazard", "", "e5484f"], &"wiper": ["wiper", "", "7fb5e6"], &"deadman": ["deadman", "Totmann", "5fcf8a"], &"battery": ["battery", "", "f0b64a"], &"cab-key": ["key", "", "f0b64a"],
	&"door-front": ["door-front", "", "5fcf8a"], &"interior-light": ["lamp", "", "7fb5e6"], &"deicing": ["frost", "", "8fd3f0"]}
## Bedienelemente des Schichtdiensts. Fehlen sie im Fahrerstandsprofil, zum Beispiel in Paketen nach Vertrag 1.4.0, ergänzt sie der Fahrerstand
## ohne Modell am Pult.
const SHIFT := {&"deadman": ["hold_button", "Q"], &"battery": ["toggle", "B"], &"cab-key": ["toggle", "J"], &"door-front": ["button", "V"], &"interior-light": ["toggle", "O"], &"deicing": ["toggle", "N"]}
## Namen für Hinweise und Kurzinfos.
const NAMES := {&"bell": "Klingel", &"sanding": "Sander", &"doors-release": "Türen freigeben", &"doors-close": "Türen schließen", &"emergency-brake": "Gefahrbremse", &"parking-brake": "Feststellbremse",
	&"pantograph": "Stromabnehmer", &"headlight": "Fahrlicht", &"indicator-left": "Blinker links", &"indicator-right": "Blinker rechts", &"hazard": "Warnblinker", &"wiper": "Scheibenwischer",
	&"deadman": "Totmann", &"battery": "Batterie", &"cab-key": "Schlüssel", &"door-front": "Vordere Tür", &"interior-light": "Innenlicht", &"deicing": "Enteisung", &"reverser": "Fahrtrichtung"}
## So lange hält operate() einen Taster gedrückt.
const OPERATE_S := 0.7
const LEVER_KEYS_PER_S := 0.9

class Item:
	var control: Dictionary
	var function: StringName
	var widget: Control
	var node: Node3D
	var rest: Transform3D
	var value := 0.0
	var touched := false       # vom Spieler bedient, seit er den Wagen hat


var _profile: Dictionary
var _peak_n := 1.0
var _items: Array[Item] = []
var _instruments: Array[Array] = []
var _command := TvDriveCommand.new()
var _layer := CanvasLayer.new()
var _root := Control.new()
var _gauge := Gauge.new()
var _panel := SwitchPanel.new()
var _next := NextStop.new()
var _scale := 1.0
var _lever_left := false
var _held := {}
var _side_held := false
var _rules := TvOperationRules.new()
var _strip := DoorStrip.new()
var _mirror := TextureRect.new()
## Fahrpedal und Bremspedal statt eines Hebels.
var _pedals := false
var _powered := true
## Bordgerät links am Pult.
var _device: Node3D
var _device_face: MeshInstance3D
var _frozen := false


func build(profile: Dictionary, vehicle: Dictionary, asset_root: String) -> void:
	_profile = profile
	for point: Array in vehicle.traction.effort.points:
		_peak_n = maxf(_peak_n, point[1] * 1000.0)
	var desk: Node3D = null
	if ResourceLoader.exists(asset_root + profile.scene):
		desk = (load(asset_root + profile.scene) as PackedScene).instantiate()
		add_child(desk)
	_layer.layer = 5
	add_child(_layer)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)
	var has_switches := false
	for control: Dictionary in profile.controls + _missing(profile.controls):
		var item := Item.new()
		item.control = control
		item.function = StringName(control.function)
		if desk and desk.has_node(control.node):
			item.node = desk.get_node(control.node)
			item.rest = item.node.transform
		if item.function in [&"switch-left", &"switch-straight", &"switch-right"]:
			has_switches = true       # die drei Taster sitzen gemeinsam auf der Weichentafel
		else:
			item.widget = _widget(item)
			_root.add_child(item.widget)
		_items.append(item)
	if has_switches:
		_panel.side_requested.connect(_on_side)
		_panel.visible = false
		_root.add_child(_panel)
	_gauge.top_kmh = vehicle.max_speed_kmh.value
	for item: Dictionary in profile.instruments:
		if item.function == "speed" and item.range != null:
			_gauge.top_kmh = item.range[1]
		if desk and desk.has_node(item.node):
			var part: Node3D = desk.get_node(item.node)
			_instruments.append([item, part, part.transform])
	_root.add_child(_gauge)
	_root.add_child(_strip)
	_mirror.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mirror.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_mirror.flip_h = true
	_mirror.clip_contents = true
	_mirror.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mirror.visible = false
	var frame := Panel.new()
	var border := StyleBoxFlat.new()
	border.draw_center = false
	border.border_color = Color("17181a")
	border.set_border_width_all(6)
	border.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", border)
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mirror.add_child(frame)
	_root.add_child(_mirror)
	_root.add_child(_next)
	_root.resized.connect(_arrange)
	_put({&"pantograph": 1.0, &"reverser": 1.0, &"battery": 1.0, &"cab-key": 1.0, &"interior-light": 1.0})
	set_rules(_rules)


static func _missing(controls: Array) -> Array:
	var keys := []
	for control: Dictionary in controls:
		keys.append_array(control.keys.values())
	var out := []
	for function: StringName in SHIFT:
		if not controls.any(func(c: Dictionary) -> bool: return c.function == function):
			out.append({"id": String(function), "function": String(function), "element": "button", "node": "-", "motion": {}, "positions": [], "returns_to": 0, "mapping": [[0, 0], [1, 1]],
				"touch": {"widget": SHIFT[function][0]}, "keys": {} if keys.has(SHIFT[function][1]) else {"press": SHIFT[function][1]}})
	return out


## Stellt Bedienelemente, ohne dass sie jemand anfasst.
func _put(values: Dictionary) -> void:
	for item in _items:
		if values.has(item.function) and item.widget:
			item.widget.value = values[item.function]
			_apply(item, item.widget.value, false)
			item.widget.queue_redraw()


func shut_down() -> void:
	_put({&"battery": 0.0, &"cab-key": 0.0, &"pantograph": 0.0, &"reverser": 0.0, &"parking-brake": 1.0, &"interior-light": 0.0, &"headlight": 0.0})
	command_changed.emit(_command)


## Totmann, Batterie, Schlüssel und Einzeltüren gibt es nur, wenn die Regeln sie verlangen, die Enteisung nur bei Frost. Sonst bleibt das Pult übersichtlich.
func set_rules(rules: TvOperationRules) -> void:
	_rules = rules
	var full := rules.deadman != &"off" or rules.whole_desk
	for item in _items:
		if item.widget == null:
			continue
		if item.function == &"deadman":
			item.widget.visible = rules.deadman != &"off"
		elif item.function == &"deicing":
			item.widget.visible = _frozen
		elif item.function == &"door-front":
			item.widget.visible = full or rules.single_doors
		elif SHIFT.has(item.function):
			item.widget.visible = full
	_strip.visible = full or rules.single_doors
	if rules.deadman == &"off":
		_command.deadman = true
	_arrange()


func _widget(item: Item) -> Control:
	var touch: Dictionary = item.control.touch
	var made: Control
	match touch.widget:
		"slider_vertical", "slider_horizontal" when item.function == &"drive" or item.function == &"brake":
			_pedals = true
			made = Pedal.new()
			made.caption = "FAHREN" if item.function == &"drive" else "BREMSEN"
			made.color = Pedal.GREEN if item.function == &"drive" else Pedal.AMBER
		"slider_vertical", "slider_horizontal":
			made = Lever.new()
			made.positions = item.control.positions
		"stepper":
			made = Stepper.new()
			made.positions = item.control.positions
			made.caption = "Fahrtrichtung"
		_:
			made = Push.new()
			made.mode = touch.widget
			var look: Array = LOOK.get(item.function, ["", item.control.id, "e58fae"])
			made.symbol = look[0]
			made.caption = look[1]
			made.color = Color(look[2])
	made.name = item.control.id
	if NAMES.has(item.function) and not OS.has_feature("mobile"):
		made.tooltip_text = NAMES[item.function] + _key_text(item)
	made.value_changed.connect(func(value: float) -> void:
		item.touched = true
		_apply(item, value))
	return made


## Stellung des Elements über die Stützpunkte des Profils in einen Befehl übersetzen.
func _apply(item: Item, value: float, tell := true) -> void:
	item.value = value
	var out := value
	var points: Array = item.control.mapping
	for i in range(1, points.size()):
		if value <= points[i][0] or i == points.size() - 1:
			out = lerpf(points[i - 1][1], points[i][1], clampf((value - points[i - 1][0]) / (points[i][0] - points[i - 1][0]), 0.0, 1.0))
			break
	if item.function == &"deadman":
		return        # gilt zusammen mit Hebel und Pedalen, siehe _hold_deadman
	_command.apply(item.function, out)
	if item.node:
		var motion: Dictionary = item.control.motion
		var share := (value + 1.0) / 2.0 if not item.control.positions.is_empty() else value
		var amount := lerpf(motion.min, motion.max, share)
		var axis := Vector3(float(motion.axis == "x"), float(motion.axis == "y"), float(motion.axis == "z"))
		item.node.transform = item.rest * (Transform3D(Basis(axis, deg_to_rad(-amount)), Vector3.ZERO) if motion.kind == "rotate" else Transform3D(Basis.IDENTITY, axis * amount))
	if tell:
		command_changed.emit(_command)


## Eine Anforderung gilt mindestens so lange wie ein Tastendruck, damit die Simulation sie sieht.
func _on_side(side: StringName) -> void:
	_side_held = side != &""
	if side == &"" and (not await _wait(Push.MIN_HOLD_S) or _side_held):       # Fahrerstand weg oder inzwischen wieder gedrückt
		return
	_command.switch_request = side
	command_changed.emit(_command)


func set_layout(scale_factor: float, lever_left: bool) -> void:
	_scale = scale_factor
	_lever_left = lever_left
	_arrange()


## Sicherer Bereich ohne Kameraloch und runde Ecken, umgerechnet auf die Oberfläche.
func _safe_area() -> Rect2:
	var whole := Rect2(Vector2.ZERO, _root.size)
	if not OS.has_feature("mobile") or not is_inside_tree():
		return whole
	var pixels := Rect2(DisplayServer.get_display_safe_area())
	var turn := get_viewport().get_screen_transform().affine_inverse()
	return whole.intersection(turn * Rect2(pixels.position - Vector2(DisplayServer.window_get_position()), pixels.size))


func _arrange() -> void:
	var area := _safe_area().grow(-16.0)
	if area.size.x < 100.0:
		return
	var u := Gauge.unit(area.size, _scale)
	var put := func(widget: Control, x: float, y: float, w: float, h: float) -> void:   # x von der Hebelseite aus gesehen rechts, y von unten
		widget.size = Vector2(w, h) * u
		var left := area.position.x + x * u if x >= 0.0 else area.end.x + x * u
		if _lever_left:
			left = area.position.x + area.end.x - left - w * u
		widget.position = Vector2(left, area.end.y - (y + h) * u)
	var strip: Array[Control] = []
	for item in _items:
		if item.widget == null or not item.widget.visible:
			continue
		match item.function:
			&"drive-brake":
				put.call(item.widget, -116.0, 0.0, 116.0, 420.0)
			&"drive":
				put.call(item.widget, -116.0, 0.0, 116.0, 290.0)
			&"brake":
				put.call(item.widget, -116.0 - 12.0 - 110.0, 0.0, 110.0, 290.0)
			&"deadman":
				put.call(item.widget, 0.0, 242.0, 110.0, 110.0)
			&"emergency-brake":
				put.call(item.widget, -116.0 - 12.0 - 100.0, 300.0, 100.0, 100.0)
			&"bell":
				put.call(item.widget, 0.0, 0.0, 126.0, 126.0)
			&"doors-release":
				put.call(item.widget, 138.0, 0.0, 104.0, 104.0)
			&"doors-close":
				put.call(item.widget, 252.0, 0.0, 104.0, 104.0)
			&"sanding":
				put.call(item.widget, 0.0, 138.0, 92.0, 92.0)
			&"reverser":
				put.call(item.widget, 138.0, 116.0, 218.0, 74.0)
			_:
				strip.append(item.widget)
	var right := 116.0 + (122.0 if _pedals else 0.0)
	var more := 28.0 if _rules.deadman != &"off" or _rules.whole_desk else 0.0
	put.call(_gauge, -right - 12.0 - 216.0, 0.0, 216.0, 276.0 + more)
	put.call(_strip, 138.0, 202.0, 218.0, 56.0)
	# Der Spiegel nimmt den Platz über dem Tacho, soweit einer ist.
	var high := 276.0 + more + 12.0
	put.call(_mirror, -right - 12.0 - 216.0, high, 216.0, clampf(area.size.y / u - high - 150.0, 90.0, 190.0))
	var from := area.position.x + 372.0 * u
	var room := area.size.x - (372.0 + right + 12.0 + 216.0 + 14.0) * u
	var cell := 60.0 * u
	var columns := clampi(int(room / cell), 2, maxi(strip.size(), 2))
	if _lever_left:
		from = area.end.x - 372.0 * u - minf(room, columns * cell) - maxf(0.0, (room - columns * cell) / 2.0)
	else:
		from += maxf(0.0, (room - columns * cell) / 2.0)
	for i in strip.size():
		strip[i].size = Vector2.ONE * (cell - 6.0)
		@warning_ignore("integer_division")
		strip[i].position = Vector2(from + (i % columns) * cell, area.end.y - (i / columns + 1) * cell)
	_next.size = Vector2(330.0, 112.0) * u
	_next.position = area.position
	_panel.size = Vector2(312.0, 150.0) * u
	_panel.position = Vector2(maxf(area.get_center().x - _panel.size.x / 2.0, _next.position.x + _next.size.x + 10.0), area.position.y)
	for child in _root.get_children():
		child.queue_redraw()


static func _key_text(item: Item) -> String:
	var key: String = item.control.keys.get("press", item.control.keys.get("increase", ""))
	return " · Taste %s" % key if key != "" else ""


func point_at(function: StringName, label: String) -> void:
	for item in _items:
		if item.widget:
			item.widget.hint = label + ("" if OS.has_feature("mobile") else _key_text(item)) if item.function == function else ""


func operate(function: StringName) -> void:
	for item in _items:
		if item.function != function:
			continue
		if item.widget == null:       # Weichentaster haben keine eigene Fläche
			_on_side(StringName(String(function).trim_prefix("switch-")))
			if await _wait(OPERATE_S):
				_on_side(&"")
			return
		if item.widget is Stepper:
			item.widget.nudge(1)
		elif item.widget is Push:
			item.widget.press()
			if item.widget.mode == "toggle" or await _wait(OPERATE_S):
				item.widget.release()
		return


## Kurze Pause. false, wenn der Fahrerstand nicht mehr in der Szene ist, etwa weil gerade eine andere Fahrt beginnt. Dort gibt es keine
## Uhr, und der Griff danach beendete die fertige App.
func _wait(seconds: float) -> bool:
	if not is_inside_tree():
		return false
	await get_tree().create_timer(seconds, false).timeout
	return is_inside_tree()


func set_overlay(shown: bool) -> void:
	_layer.visible = shown


## Größe des Bildschirms. Der Platz links neben der Anzeige folgt einem Foto aus dem 48T in Brandenburg, in den übrigen Wagen ist er
## angenommen. Es steht etwas höher als dort, damit die Bedienflächen es nicht verdecken.
## Ein Knoten Pult/ibis im Modell geht vor. Dann ist das Gehäuse schon Teil des Pults und hier kommt nur das Bild dazu.
const DEVICE_M := Vector2(0.30, 0.169)
const DEVICE_AT := Transform3D(Basis(Vector3(0.9063, 0.0, -0.4226), Vector3(-0.1786, 0.9063, -0.3830), Vector3(0.3830, 0.4226, 0.8214)), Vector3(-0.66, 1.80, 0.55))


func show_device(picture: Texture2D) -> void:
	if picture == null:
		if _device:
			_device.queue_free()
			_device = null
		return
	if _device == null:
		_device = Node3D.new()
		_device.transform = DEVICE_AT.orthonormalized()
		var place := find_child("ibis", true, false) as Node3D
		if place:
			_device.transform = place.transform
		add_child(_device)
		if place == null:
			var dark := StandardMaterial3D.new()
			dark.albedo_color = Color("17181b")
			dark.roughness = 0.7
			# Potsdamer Combino, nach Foto: hellgraues Gehäuse mit Tasten links neben dem Glas.
			var vehicle := String(_profile.get("vehicle_id", ""))
			var pale := vehicle.begins_with("vh-combino") and vehicle.ends_with("potsdam")
			var rim := StandardMaterial3D.new()
			rim.albedo_color = Color("b9bbb6") if pale else Color("2c2e33")
			rim.roughness = 0.55
			var wide := DEVICE_M.x + 0.07
			var high := DEVICE_M.y + 0.07
			# Pultaufbau, in dem das Gerät sitzt, und sein Sockel bis aufs Pult. Maße angenommen.
			_block(Vector3(wide, high, 0.11), Vector3(0.0, 0.0, -0.057), dark)
			_block(Vector3(wide, 0.34, 0.10), Vector3(0.0, -high / 2.0 - 0.17, -0.062), dark)
			# Erhabener Rahmen ringsum, der Bildschirm liegt darin vertieft.
			for side: float in [-1.0, 1.0]:
				_block(Vector3(0.028, high, 0.016), Vector3(side * (wide - 0.028) / 2.0, 0.0, 0.004), rim)
				_block(Vector3(wide - 0.056, 0.028, 0.016), Vector3(0.0, side * (high - 0.028) / 2.0, 0.004), rim)
			if pale:
				_block(Vector3(0.05, high, 0.016), Vector3(-wide / 2.0 - 0.025, 0.0, 0.004), rim)
				for i in 3:
					_block(Vector3(0.022, 0.022, 0.008), Vector3(-wide / 2.0 - 0.022, 0.05 - 0.05 * i, 0.015), dark)
		_device_face = MeshInstance3D.new()
		var face := QuadMesh.new()
		face.size = DEVICE_M
		_device_face.mesh = face
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if _profile.get("desk", "") == "combino_erfurt":       # Tastenfeld statt Bildschirm: Es braucht Licht von außen und leuchtet nur schwach selbst
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			glow.metallic_specular = 0.2
			glow.emission_enabled = true
			glow.emission_energy_multiplier = 0.45
		_device_face.material_override = glow
		_device.add_child(_device_face)
	var look := _device_face.material_override as StandardMaterial3D
	look.albedo_texture = picture
	look.emission_texture = picture


func _block(size: Vector3, at: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	part.mesh = box
	part.position = at
	part.material_override = material
	_device.add_child(part)


func device_corners() -> PackedVector3Array:
	var out := PackedVector3Array()
	if _device and _device_face.is_inside_tree():
		for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			out.append(_device_face.global_transform * Vector3(corner.x * DEVICE_M.x / 2.0, corner.y * DEVICE_M.y / 2.0, 0.0))
	return out


func show_mirror(picture: Texture2D) -> void:
	_mirror.texture = picture
	_mirror.visible = picture != null


func show_state(state: TvVehicleState) -> void:
	var kmh := state.speed_mps * 3.6
	if state.wire_frozen != _frozen:
		_frozen = state.wire_frozen
		set_rules(_rules)
	_gauge.speed_kmh = absf(kmh)
	_gauge.effort = clampf((absf(state.traction_n) - state.brake_n) / _peak_n, -1.0, 1.0)
	_gauge.lamps = [
		["TÜREN", Gauge.GREEN, not state.doors_open], ["HALT", Gauge.AMBER, state.stop_brake], ["FEDER", Gauge.RED, state.parking_brake], ["GEFAHR", Gauge.RED, state.emergency_brake],
		["SCHLUPF", Gauge.AMBER, state.wheel_slip], ["SAND", Gauge.AMBER, state.sanding], ["E-BR.", Gauge.GREEN, state.brake_electric_n > 500.0], ["MG-BR.", Gauge.RED, state.brake_magnetic_n > 500.0]]
	if _strip.visible:
		var broken := {}
		for fault in state.faults:
			if fault.part >= 0 and (fault.bypassed and TvFault.CATALOG[fault.id].place == &"doors" or fault.id == &"door-jam" and fault.part < state.doors.size() and state.doors[fault.part] > 0.0):
				broken[fault.part] = true
		_strip.show_doors(state.doors, state.doors_released, not state.doors_open, broken)
	if _rules.deadman != &"off" or _rules.whole_desk:
		_gauge.lamps.append_array([["TOTM.", Gauge.RED, state.deadman_warning or state.deadman_braking], ["BATT.", Gauge.RED if state.battery_v < 21.0 else Gauge.GREEN, state.battery_v > 0.0],
			["STÖR.", Gauge.AMBER, state.damage > 0.5 or state.faults.any(func(f: TvFault) -> bool: return not f.bypassed and (f.id == &"converter-out" or f.id == &"motor-out"))], ["BEREIT", Gauge.GREEN, state.ready]])
	_gauge.queue_redraw()
	_powered = state.battery_v > 0.0
	var standing := absf(state.speed_mps) < 0.05
	for item in _items:
		match item.function:
			&"doors-release":
				item.widget.show_feedback(state.doors_released, state.door_opening > 0.0 and state.door_opening < 1.0)
			&"doors-close":
				item.widget.show_feedback(state.doors_released and _command.doors_close or state.door_opening > 0.0 and state.door_opening < 1.0, true)
			&"emergency-brake":
				item.widget.show_feedback(state.emergency_brake, true)
			&"parking-brake":
				item.widget.show_feedback(state.parking_brake)
			&"pantograph":
				item.widget.show_feedback(state.line_voltage_v > 0.0)
			&"sanding":
				item.widget.show_feedback(state.sanding)
			&"headlight":
				# Beim Übernehmen kann das Licht schon an sein. Bis zum ersten Tastendruck zeigt der Schalter den Wagen.
				if not item.touched and state.headlight != (item.value > 0.5):
					item.widget.value = 1.0 if state.headlight else 0.0
					_apply(item, item.widget.value, false)
				item.widget.show_feedback(item.value > 0.5)
			&"deadman":
				item.widget.show_feedback(_command.deadman or state.deadman_warning, state.deadman_warning)
			&"battery":
				item.widget.show_feedback(state.battery_v > 0.0)
			&"cab-key":
				item.widget.show_feedback(_command.cab_key and state.battery_v > 0.0)
			&"interior-light":
				item.widget.show_feedback(state.interior_light)
			&"deicing":       # blinkt, bis das Schleifstück warm ist
				item.widget.show_feedback(state.deicing, state.deicing_warmth < 1.0)
			&"wiper":
				item.widget.show_feedback(item.value > 0.5)
			&"indicator-left":
				item.widget.show_feedback(state.indicator_left, true)
			&"indicator-right":
				item.widget.show_feedback(state.indicator_right, true)
			&"hazard":
				item.widget.show_feedback(item.value > 0.5, true)
			&"reverser":
				if item.widget.enabled != standing:
					item.widget.enabled = standing
					item.widget.queue_redraw()
	for entry in _instruments:
		_show_instrument(entry[0], entry[1], entry[2], state, kmh)


## Zeiger drehen um die z-Achse ihres Knotens. Den Bereich nennt sweep_deg im Profil, im Uhrzeigersinn ab oben.
func _show_instrument(item: Dictionary, node: Node3D, rest: Transform3D, state: TvVehicleState, kmh: float) -> void:
	if state.battery_v <= 0.0:       # ohne Batterie bleibt das Pult dunkel
		if item.element == "lamp":
			node.visible = false
		elif item.element != "needle":
			node.text = ""
		return
	var lamp := func(on: bool) -> void: node.visible = on
	match item.function:
		"speed":
			if item.element == "needle":
				var share := clampf(absf(kmh) / item.range[1], 0.0, 1.0)
				var sweep: Array = item.get("sweep_deg", [-135.0, 135.0])
				node.transform = rest * Transform3D(Basis(Vector3.BACK, deg_to_rad(-lerpf(sweep[0], sweep[1], share))), Vector3.ZERO)
			else:
				node.text = "%d km/h" % roundi(absf(kmh))
		"line-voltage":
			node.text = "%d V" % roundi(state.line_voltage_v)
		"traction-current":
			node.text = "%d A" % roundi(state.line_current_a)
		"brake-effort":
			node.text = "%d kN Bremse" % roundi(state.brake_n / 1000.0)
		"doors-closed":
			lamp.call(not state.doors_open)
		"doors-released":
			lamp.call(state.doors_released)
		"stop-brake":
			lamp.call(state.stop_brake)
		"parking-brake":
			lamp.call(state.parking_brake)
		"emergency-brake":
			lamp.call(state.emergency_brake)
		"sanding":
			lamp.call(state.sanding)
		"wheel-slip":
			lamp.call(state.wheel_slip)
		"deadman":
			lamp.call(state.deadman_warning or state.deadman_braking)
		"battery":
			node.text = ("%.1f V Batterie" if item.unit != null else "%.1f") % state.battery_v
		"fault":
			lamp.call(state.damage > 0.5 or state.faults.any(func(f: TvFault) -> bool: return not f.bypassed and f.id in [&"converter-out", &"motor-out"]))
		"indicator":
			lamp.call((state.indicator_left or state.indicator_right) and fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4)
		"hazard":
			lamp.call(state.indicator_left and state.indicator_right and fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4)


func show_guidance(guidance: TvGuidance, service_second: float) -> void:
	_gauge.limit_kmh = guidance.limit_kmh if guidance else 0.0
	_gauge.next_kmh = guidance.next_limit_kmh if guidance and guidance.next_limit_m < 200.0 else 0.0
	_gauge.next_m = guidance.next_limit_m if guidance else 0.0
	_panel.show_view(guidance.switch_ahead if guidance and guidance.switch_ahead and guidance.switch_ahead.distance_m <= 150.0 else null)
	var minutes := floori(service_second / 60.0) % 1440
	@warning_ignore("integer_division")
	var clock := "%02d:%02d" % [minutes / 60, minutes % 60]
	_next.visible = guidance != null
	_next.show_stop(guidance, clock)
	for entry in _instruments:
		if not _powered:
			break
		if entry[0].function == "next-stop":
			entry[1].text = guidance.stop_name if guidance and guidance.stop_name != "" else "–"
		elif entry[0].function == "time":
			entry[1].text = clock


## Der Totmann gilt als gehalten, wenn der Finger auf ihm, am Fahrhebel oder auf einem Pedal liegt oder eine Fahrtaste gedrückt ist.
func _hold_deadman() -> void:
	if _rules.deadman == &"off":
		return
	var held := false
	for item in _items:
		if item.function == &"deadman":
			held = held or item.widget.value > 0.5
		elif _rules.deadman == &"hold" and (item.widget is Lever or item.widget is Pedal):
			held = held or item.widget.finger != -1 or _held.has(item) or item.widget is Pedal and item.widget.held
	if held != _command.deadman:
		_command.deadman = held
		command_changed.emit(_command)


func _process(delta: float) -> void:
	_hold_deadman()
	for item in _items:
		if item.widget and item.widget.hint != "":
			item.widget.queue_redraw()
		if item.widget is Pedal and item.widget.held:
			item.widget.nudge(LEVER_KEYS_PER_S * delta)
		if item.widget is Lever and _held.has(item):
			item.widget.nudge(_held[item] * LEVER_KEYS_PER_S * delta)
			if item.widget.value == 0.0:
				_held.erase(item)      # an der Nullstellung neu ansetzen


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	for item in _items:
		var keys: Dictionary = item.control.keys
		for role: String in keys:
			if event.physical_keycode != OS.find_keycode_from_string(keys[role]):
				continue
			get_viewport().set_input_as_handled()
			if role == "press":
				if item.widget == null:
					_on_side(StringName(String(item.function).trim_prefix("switch-")) if event.pressed else &"")
				elif event.pressed:
					item.widget.press()
				else:
					item.widget.release()
			elif item.widget is Stepper:
				if event.pressed:
					item.widget.nudge(1 if role == "increase" else -1)
			elif item.widget is Pedal:
				item.widget.held = event.pressed
			elif event.pressed:
				_held[item] = 1.0 if role == "increase" else -1.0
			else:
				_held.erase(item)
