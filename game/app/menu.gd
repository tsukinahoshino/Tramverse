class_name TvMenu
extends CanvasLayer
## Startmenü, Pausemenü, Einstellungen, Hinweise und Lizenzen.

signal start_pressed(course: String)
signal resume_pressed
signal restart_pressed
signal quit_pressed
signal settings_changed
signal view_pressed

const RAILS := [&"dry", &"rain", &"snow"]
const NOTICE := "Prototyp. Gleislage, Weichen und Haltestellen folgen OpenStreetMap, Boden und Grundrisse amtlichen Karten. Fahrzeug, Fahrerstand, Fassaden, Gebäudehöhen, Fahrdraht, Töne, Kennlinien und Geschwindigkeiten sind Platzhalter oder Annahmen. Höhen fehlen, das Gelände ist eben. Signale fehlen, weil ihre Standorte nicht belegt sind."

var settings: TvSettings
var courses: Array[Array] = []
var package := {}
var licenses := ""
var _shade := ColorRect.new()
var _center := MarginContainer.new()
var _course := 0
var _paused := false
var _inner := false


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_shade.color = Color(0.06, 0.05, 0.08, 0.62)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.theme = TvLook.theme()
	for side: String in ["left", "right", "top", "bottom"]:
		_center.add_theme_constant_override("margin_" + side, 26)
	add_child(_center)


func _page(title: String, subtitle: String, columns: Array[Control]) -> void:
	for child in _center.get_children():
		_center.remove_child(child)
		child.queue_free()
	var panel := PanelContainer.new()
	var body := VBoxContainer.new()
	panel.add_child(body)
	body.add_child(TvLook.label(title, 34))
	if subtitle != "":
		body.add_child(TvLook.label(subtitle, 19, TvLook.SOFT))
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 26)
	body.add_child(row)
	for column in columns:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(column)
		row.add_child(scroll)
	_center.add_child(panel)
	_inner = false
	visible = true


func _column(parts: Array) -> VBoxContainer:
	var made := VBoxContainer.new()
	for part: Control in parts:
		made.add_child(part)
	return made


func _conditions() -> Array:
	return [
		TvLook.label("Schienen", 18, TvLook.SOFT),
		TvLook.choice(["Trocken", "Regen", "Schnee"], RAILS.find(settings.rail), func(i: int) -> void: _change(func() -> void: settings.rail = RAILS[i])),
		TvLook.label("Beladung", 18, TvLook.SOFT),
		TvLook.choice(["Leer", "Mittel", "Voll"], 0 if settings.load_share < 0.2 else 1 if settings.load_share < 0.7 else 2, func(i: int) -> void: _change(func() -> void: settings.load_share = [0.0, 0.3, 1.0][i])),
		TvLook.label("Weichen", 18, TvLook.SOFT),
		TvLook.choice(["Von Hand", "Nach Fahrweg"], int(settings.auto_switches), func(i: int) -> void: _change(func() -> void: settings.auto_switches = i == 1)),
	]


func _display() -> Array:
	var size := HSlider.new()
	size.min_value = 0.7
	size.max_value = 1.4
	size.step = 0.05
	size.value = settings.control_scale
	size.custom_minimum_size = Vector2(0, 44)
	size.value_changed.connect(func(value: float) -> void: _change(func() -> void: settings.control_scale = value))
	return [
		TvLook.label("Größe der Bedienflächen", 18, TvLook.SOFT), size,
		TvLook.label("Fahrhebel", 18, TvLook.SOFT),
		TvLook.choice(["Links", "Rechts"], 0 if settings.lever_left else 1, func(i: int) -> void: _change(func() -> void: settings.lever_left = i == 0)),
		TvLook.label("Grafik", 18, TvLook.SOFT),
		TvLook.choice(["Sparsam", "Mittel", "Hoch"], settings.quality, func(i: int) -> void: _change(func() -> void: settings.quality = i)),
		TvLook.label("Ton", 18, TvLook.SOFT),
		TvLook.choice(["Aus", "An"], int(settings.sound), func(i: int) -> void: _change(func() -> void: settings.sound = i == 1)),
	]


func _change(action: Callable) -> void:
	action.call()
	settings.save_file()
	settings_changed.emit()


func show_start() -> void:
	_paused = false
	_shade.color.a = 1.0
	var names := courses.map(func(c: Array) -> String: return c[1])
	var routes := VBoxContainer.new()
	var group := ButtonGroup.new()
	for i in names.size():
		var made := TvLook.button(names[i], func() -> void: _course = i)
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = i == _course
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		routes.add_child(made)
	var left: Array = [TvLook.label("Fahrweg (freie Fahrt, kein Fahrplan)", 18, TvLook.SOFT), routes]
	left.append_array([TvLook.button("Losfahren", func() -> void: start_pressed.emit(courses[_course][0]), true),
		TvLook.button("Einstellungen", _show_settings), TvLook.button("Hinweise und Lizenzen", _show_info)])
	left.append(TvLook.label(NOTICE, 16, TvLook.SOFT))
	_page("Tramverse", package.get("title", ""), [_column(left), _column([TvLook.button("Fahrpläne", _show_board)] + _conditions())])


func show_pause() -> void:
	_paused = true
	_shade.color.a = 0.62
	var left: Array = [TvLook.button("Weiter", func() -> void: resume_pressed.emit(), true), TvLook.button("Kamera wechseln", func() -> void: view_pressed.emit()),
		TvLook.button("Fahrt neu beginnen", func() -> void: restart_pressed.emit()), TvLook.button("Zum Startmenü", func() -> void: quit_pressed.emit()),
		TvLook.button("Hinweise und Lizenzen", _show_info)]
	left.insert(2, TvLook.button("Fahrpläne", _show_board))
	_page("Pause", package.get("title", ""), [_column(left), _column(_conditions()), _column(_display())])


func _show_board() -> void:
	var board := preload("res://app/board.gd").new()
	board.name = "DepartureBoard"
	_page("Fahrpläne", "Offline · Sollzeiten nach Ortszeit des Geräts · Freie Fahrt bleibt unabhängig",
		[board, board.results])
	_inner = true
	board.setup(_back)


func _back() -> void:
	if _paused:
		show_pause()
	else:
		show_start()


func _show_settings() -> void:
	_page("Einstellungen", "", [_column(_display() + [TvLook.button("Zurück", _back, true)])])
	_inner = true


func _show_info() -> void:
	var keys := "Tastatur: W/S Fahrhebel, Rücktaste Gefahrbremse, Leertaste Klingel, X Sand, T/G Türen, R/F Fahrtrichtung, P Feststellbremse, Pfeile Weiche, C Kamera, Esc Pause. Blick: ziehen, zoomen mit zwei Fingern oder Mausrad."
	_page("Hinweise und Lizenzen", "", [_column([TvLook.label(NOTICE, 18), TvLook.label(keys, 18, TvLook.SOFT), TvLook.button("Zurück", _back, true)]), _column([TvLook.label(licenses, 16, TvLook.SOFT)])])
	_inner = true


func show_loading(text: String) -> void:
	_shade.color.a = 1.0
	_page("Tramverse", package.get("title", ""), [_column([TvLook.label(text, 24)])])


func show_error(text: String) -> void:
	_shade.color.a = 1.0
	_page("Das hat nicht geklappt", "", [_column([TvLook.label(text, 22)])])


## Zurück-Taste: Unterseite verlassen, Pause beenden oder im Startmenü die App schließen.
func go_back() -> void:
	if _inner:
		_back()
	elif _paused:
		resume_pressed.emit()
	else:
		get_tree().quit()
