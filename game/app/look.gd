class_name TvLook
extends RefCounted
## Farben und Formen der Menüs.

const ACCENT := Color("e58fae")
const INK := Color("f6f3f7")
const SOFT := Color("c9c2cf")
const PANEL := Color(0.10, 0.09, 0.13, 0.94)
const FIELD := Color(1, 1, 1, 0.07)


static func box(fill: Color, border := Color.TRANSPARENT, radius := 14, pad := 16) -> StyleBoxFlat:
	var made := StyleBoxFlat.new()
	made.bg_color = fill
	made.border_color = border
	made.set_border_width_all(2 if border.a > 0.0 else 0)
	made.set_corner_radius_all(radius)
	made.content_margin_left = pad
	made.content_margin_right = pad
	made.content_margin_top = pad * 0.6
	made.content_margin_bottom = pad * 0.6
	return made


static func theme() -> Theme:
	var made := Theme.new()
	made.default_font_size = 22
	made.set_stylebox("panel", "PanelContainer", box(PANEL, Color(1, 1, 1, 0.10), 22, 26))
	made.set_stylebox("normal", "Button", box(FIELD, Color(1, 1, 1, 0.16)))
	made.set_stylebox("hover", "Button", box(Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.28)))
	made.set_stylebox("pressed", "Button", box(Color(ACCENT, 0.42), ACCENT))
	made.set_stylebox("hover_pressed", "Button", box(Color(ACCENT, 0.50), ACCENT))
	made.set_stylebox("disabled", "Button", box(Color(1, 1, 1, 0.03)))
	made.set_stylebox("focus", "Button", box(Color.TRANSPARENT, Color(1, 1, 1, 0.5)))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		made.set_color(state, "Button", INK)
	made.set_color("font_color", "Label", INK)
	made.set_color("default_color", "RichTextLabel", INK)
	made.set_constant("separation", "VBoxContainer", 12)
	made.set_constant("separation", "HBoxContainer", 10)
	made.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.14), Color.TRANSPARENT, 6, 5))
	made.set_stylebox("grabber_area", "HSlider", box(ACCENT, Color.TRANSPARENT, 6, 5))
	made.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, Color.TRANSPARENT, 6, 5))
	return made


static func label(content: String, size := 22, color := INK) -> Label:
	var made := Label.new()
	made.text = content
	made.add_theme_font_size_override("font_size", size)
	made.add_theme_color_override("font_color", color)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return made


static func megabytes(bytes: int) -> String:
	return "%s GB" % String.num(bytes / 1e9, 1).replace(".", ",") if bytes >= 1e9 else "%d MB" % ceili(bytes / 1e6)


static func button(content: String, action: Callable, main := false) -> Button:
	var made := Button.new()
	made.text = content
	made.custom_minimum_size = Vector2(0, 60)
	made.focus_mode = Control.FOCUS_ALL
	if main:
		made.add_theme_stylebox_override("normal", box(ACCENT))
		made.add_theme_stylebox_override("hover", box(ACCENT.lightened(0.12)))
		made.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.15)))
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			made.add_theme_color_override(state, Color("2a1420"))
	made.pressed.connect(action)
	return made


## Auswahl aus wenigen Möglichkeiten nebeneinander, mit columns > 0 in einem Raster.
static func choice(names: Array, current: int, action: Callable, columns := 0) -> Container:
	var row: Container = GridContainer.new() if columns > 0 else HBoxContainer.new()
	if columns > 0:
		(row as GridContainer).columns = columns
		row.add_theme_constant_override("h_separation", 10)
		row.add_theme_constant_override("v_separation", 10)
	var group := ButtonGroup.new()
	for i in names.size():
		var made := Button.new()
		made.text = names[i]
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = i == current
		made.custom_minimum_size = Vector2(0, 54)
		made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		made.pressed.connect(func() -> void: action.call(i))
		row.add_child(made)
	return row


## Nur am PC kann sich das Programm selbst wieder öffnen.
static func can_restart() -> bool:
	return OS.has_feature("windows") or OS.has_feature("linux")


static func restart(node: Node) -> void:
	if can_restart():
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
	node.get_tree().quit()
