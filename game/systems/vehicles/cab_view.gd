extends TvCab
## Fahrerstand: Pult als Platzhaltermodell und Touchflächen, beides aus dem Fahrerstandsprofil. Tastatur für Windows inbegriffen.

const Lever := preload("res://systems/vehicles/touch/lever.gd")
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
	&"hazard": ["hazard", "", "e5484f"], &"wiper": ["wiper", "", "7fb5e6"]}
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
	for control: Dictionary in profile.controls:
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
	_root.add_child(_next)
	_root.resized.connect(_arrange)
	_start_values()


## Grundstellung: Stromabnehmer oben, Fahrtrichtung vorwärts.
func _start_values() -> void:
	for item in _items:
		if item.function == &"pantograph":
			item.widget.value = 1.0
			_apply(item, 1.0, false)
		elif item.function == &"reverser":
			item.widget.value = 1.0
			_apply(item, 1.0, false)


func _widget(item: Item) -> Control:
	var touch: Dictionary = item.control.touch
	var made: Control
	match touch.widget:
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
	if side == &"":
		await get_tree().create_timer(Push.MIN_HOLD_S, false).timeout
		if _side_held:       # inzwischen wieder gedrückt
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
		if item.widget == null:
			continue
		match item.function:
			&"drive-brake", &"drive", &"brake":
				put.call(item.widget, -116.0, 0.0, 116.0, 420.0)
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
	put.call(_gauge, -116.0 - 12.0 - 216.0, 0.0, 216.0, 276.0)
	var from := area.position.x + 372.0 * u
	var room := area.size.x - (372.0 + 116.0 + 12.0 + 216.0 + 14.0) * u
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


func show_state(state: TvVehicleState) -> void:
	var kmh := state.speed_mps * 3.6
	_gauge.speed_kmh = absf(kmh)
	_gauge.effort = clampf((absf(state.traction_n) - state.brake_n) / _peak_n, -1.0, 1.0)
	_gauge.lamps = [
		["TÜREN", Gauge.GREEN, not state.doors_open], ["HALT", Gauge.AMBER, state.stop_brake], ["FEDER", Gauge.RED, state.parking_brake], ["GEFAHR", Gauge.RED, state.emergency_brake],
		["SCHLUPF", Gauge.AMBER, state.wheel_slip], ["SAND", Gauge.AMBER, state.sanding], ["E-BR.", Gauge.GREEN, state.brake_electric_n > 500.0], ["MG-BR.", Gauge.RED, state.brake_magnetic_n > 500.0]]
	_gauge.queue_redraw()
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


## Zeiger drehen um die z-Achse ihres Knotens, senkrecht nach oben ist die Mitte der Skala.
func _show_instrument(item: Dictionary, node: Node3D, rest: Transform3D, state: TvVehicleState, kmh: float) -> void:
	var lamp := func(on: bool) -> void: node.visible = on
	match item.function:
		"speed":
			if item.element == "needle":
				var share := clampf(absf(kmh) / item.range[1], 0.0, 1.0)
				node.transform = rest * Transform3D(Basis(Vector3.BACK, deg_to_rad(135.0 - 270.0 * share)), Vector3.ZERO)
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
		"indicator":
			lamp.call((state.indicator_left or state.indicator_right) and fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4)


func show_guidance(guidance: TvGuidance, service_second: float) -> void:
	_gauge.limit_kmh = guidance.limit_kmh if guidance else 0.0
	_gauge.next_kmh = guidance.next_limit_kmh if guidance and guidance.next_limit_m < 200.0 else 0.0
	_gauge.next_m = guidance.next_limit_m if guidance else 0.0
	_panel.show_view(guidance.switch_ahead if guidance and guidance.switch_ahead and guidance.switch_ahead.distance_m <= 150.0 else null)
	var minutes := floori(service_second / 60.0) % 1440
	@warning_ignore("integer_division")
	var clock := "%02d:%02d" % [minutes / 60, minutes % 60]
	_next.show_stop(guidance, clock)
	for entry in _instruments:
		if entry[0].function == "next-stop":
			entry[1].text = guidance.stop_name if guidance and guidance.stop_name != "" else "–"
		elif entry[0].function == "time":
			entry[1].text = clock


func _process(delta: float) -> void:
	for item in _items:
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
			elif event.pressed:
				_held[item] = 1.0 if role == "increase" else -1.0
			else:
				_held.erase(item)
