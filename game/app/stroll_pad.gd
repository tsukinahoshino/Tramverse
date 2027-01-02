class_name TvStrollPad
extends Control
## Steuerung zu Fuß: am Handy Laufstick links und Wischen zum Umsehen, am PC WASD und Maus. Dazu Tasten für Türen, Hocke und Fahrersitz.

## gate, open, close, sit oder crouch, dazu die Nummer der Tür.
signal acted(action: StringName, door: int)

## Halbmesser des Laufsticks bei 720 Punkten Bildhöhe, am Handy rund 1 cm.
const STICK := 112.0
## Über den Rand hinaus gezogen heißt rennen.
const RUN_AT := 1.45
const LOOK_DEG_PER_PX := 0.16
const MOUSE_DEG_PER_PX := 0.11
const LABELS := {&"gate": "Hallentür öffnen", &"open": "Tür öffnen", &"close": "Tür schließen", &"sit": "Auf den Fahrersitz setzen"}
## Diese Tasten gehören dem Fußgänger. Sonst bediente W zugleich den Fahrhebel.
const KEYS: Array[Key] = [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_LEFT, KEY_DOWN, KEY_RIGHT, KEY_SHIFT, KEY_E, KEY_C, KEY_SPACE, KEY_Q, KEY_R, KEY_F, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]

var look_speed := 1.0
## Am Handy Stick und Knöpfe, am PC Tastenhinweise und gefangene Maus.
var by_touch := OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
## Zahlentaste am PC: Beobachtung an- oder abwählen.
var number_pressed := Callable()

var _unit := 1.0
var _stick_finger := -1
var _stick_from := Vector2.ZERO
var _stick := Vector2.ZERO
var _look_finger := -1
var _turn := Vector2.ZERO
var _view := TvStroll.new()
var _act := Button.new()
var _crouch := Button.new()
var _hint := Label.new()


func _init() -> void:
	name = "Fusssteuerung"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = TvLook.theme()
	_act = TvLook.button("", func() -> void: _do(_view.action, _view.door), true)
	_act.name = "Handlung"
	_crouch = TvLook.button("", func() -> void: _do(&"crouch", -1))
	_crouch.name = "Hocke"
	for made: Button in [_act, _crouch]:
		made.focus_mode = Control.FOCUS_NONE
		add_child(made)
	_crouch.add_theme_stylebox_override("normal", TvLook.box(Color(0.12, 0.10, 0.15, 0.86), Color(TvLook.ACCENT, 0.75), 12, 14))
	_hint = TvLook.label("WASD gehen · Umschalt rennen · Maus umsehen · E Tür und Einsteigen · C hinhocken · Esc gibt die Maus frei", 15, TvLook.INK)
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF      # eine Zeile, sonst schrumpft sie auf die Breite eines Buchstabens
	_hint.add_theme_color_override("font_outline_color", Color(0.10, 0.09, 0.13, 0.85))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.visible = not by_touch
	add_child(_hint)
	resized.connect(_arrange)


func _ready() -> void:
	_grab(true)
	show_view(_view)


func _exit_tree() -> void:
	_grab(false)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PAUSED:
			_let_go()
			_grab(false)
		NOTIFICATION_UNPAUSED:
			_grab(true)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_let_go()


func set_layout(scale_factor: float) -> void:
	_unit = clampf(scale_factor * size.y / 720.0, 0.62, 1.5)
	_arrange()


## Gehen nach rechts und vorwärts, höchstens Länge 1.
func move() -> Vector2:
	if _stick != Vector2.ZERO:
		return Vector2(_stick.x, -_stick.y).limit_length(1.0)
	if not is_inside_tree() or get_tree().paused:
		return Vector2.ZERO
	var key := func(a: Key, b: Key) -> float: return float(Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b))
	return Vector2(key.call(KEY_D, KEY_RIGHT) - key.call(KEY_A, KEY_LEFT), key.call(KEY_W, KEY_UP) - key.call(KEY_S, KEY_DOWN)).limit_length(1.0)


func run() -> bool:
	return _stick.length() > RUN_AT or Input.is_physical_key_pressed(KEY_SHIFT)


## Blickdrehung seit dem letzten Aufruf in Grad.
func take_turn() -> Vector2:
	var out := _turn * look_speed
	_turn = Vector2.ZERO
	return out


func show_view(view: TvStroll) -> void:
	_view = view
	_act.visible = view.action != &""
	_act.text = LABELS.get(view.action, "") + ("" if by_touch else "   [E]")
	_crouch.visible = view.place != &"roof" and view.place != &"interior"
	_crouch.text = ("Aufstehen" if view.crouched else "Hinhocken") + ("" if by_touch else "   [C]")
	_arrange()


func _do(action: StringName, door: int) -> void:
	if action != &"":
		acted.emit(action, door)


func _arrange() -> void:
	var low := size.y - 22.0 * _unit
	_act.add_theme_font_size_override("font_size", roundi(21.0 * clampf(_unit, 0.75, 1.3)))
	_crouch.add_theme_font_size_override("font_size", roundi(18.0 * clampf(_unit, 0.75, 1.3)))
	_act.custom_minimum_size = Vector2(340.0, 78.0) * _unit
	_crouch.custom_minimum_size = Vector2(190.0, 70.0) * _unit
	for made: Button in [_act, _crouch]:
		made.reset_size()
	_act.position = Vector2(size.x / 2.0 - _act.size.x / 2.0, low - _act.size.y - (0.0 if by_touch else 30.0))
	_crouch.position = Vector2(size.x - _crouch.size.x - 22.0 * _unit, low - _crouch.size.y - (0.0 if by_touch else 30.0))
	_hint.reset_size()
	_hint.position = Vector2(size.x / 2.0 - _hint.size.x / 2.0, size.y - _hint.size.y - 6.0)
	queue_redraw()


func _draw() -> void:
	if not by_touch:
		return
	var at := _stick_from if _stick_finger >= 0 else _rest()
	var radius := STICK * _unit
	var held := _stick_finger >= 0
	draw_circle(at, radius, Color(0.10, 0.09, 0.13, 0.42 if held else 0.30))
	draw_arc(at, radius, 0.0, TAU, 48, Color(TvLook.ACCENT, 0.9 if held else 0.55), 2.5 * _unit, true)
	draw_circle(at + _stick.limit_length(1.0) * radius * 0.62, radius * 0.40, Color(1, 1, 1, 0.55 if held else 0.35))


func _rest() -> Vector2:
	return Vector2(40.0 + STICK, 0.0) * _unit + Vector2(0, size.y - (46.0 + STICK) * _unit)


func _grab(on: bool) -> void:
	if not by_touch and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func _let_go() -> void:
	_stick_finger = -1
	_look_finger = -1
	_stick = Vector2.ZERO
	queue_redraw()


func _input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn += Vector2(event.relative.x, -event.relative.y) * MOUSE_DEG_PER_PX
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		if event.physical_keycode == KEY_ESCAPE and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_grab(false)        # Beim nächsten Druck öffnet sich die Pause
			get_viewport().set_input_as_handled()
		elif event.physical_keycode in KEYS:
			if event.pressed and not event.echo:
				match event.physical_keycode:
					KEY_E, KEY_SPACE:
						_do(_view.action, _view.door)
					KEY_C:
						_do(&"crouch", -1)
					KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
						if number_pressed.is_valid():
							number_pressed.call(int(event.physical_keycode) - int(KEY_1))
			get_viewport().set_input_as_handled()


## Was kein Knopf und kein Feld genommen hat: links unten der Stick, überall sonst der Blick.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if not by_touch and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
				_grab(true)
			if by_touch and _stick_finger < 0 and event.position.x < size.x * 0.42 and event.position.y > size.y * 0.30:
				_stick_finger = event.index
				_stick_from = event.position
			elif _look_finger < 0:
				_look_finger = event.index
		elif event.index == _stick_finger:
			_stick_finger = -1
			_stick = Vector2.ZERO
		elif event.index == _look_finger:
			_look_finger = -1
		queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _stick_finger:
			_stick = (event.position - _stick_from) / (STICK * _unit)
			if _stick.length() < 0.12:
				_stick = Vector2.ZERO
			queue_redraw()
		elif event.index == _look_finger:
			_turn += Vector2(event.relative.x, -event.relative.y) * LOOK_DEG_PER_PX
		get_viewport().set_input_as_handled()
