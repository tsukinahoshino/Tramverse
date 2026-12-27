extends Control
## Grundlage aller Bedienflächen: verfolgt genau einen Finger. Mehrere Flächen lassen sich so gleichzeitig bedienen.
## Die Maus kommt als Finger 0 an (Projekteinstellung emulate_touch_from_mouse).

signal value_changed(value: float)

const PANEL := Color(0.08, 0.08, 0.11, 0.58)
const PANEL_DOWN := Color(0.22, 0.20, 0.26, 0.85)
const LINE := Color(1, 1, 1, 0.20)
const TEXT := Color(0.96, 0.95, 0.97)
const MUTED := Color(0.96, 0.95, 0.97, 0.55)
const ACCENT := Color("e58fae")
const GREEN := Color("5fcf8a")
const AMBER := Color("f0b64a")
const RED := Color("e5484f")

var finger := -1
var enabled := true
## Hinweis auf den nächsten Handgriff: pulsierender Rahmen und Name über der Fläche. draw_hint() zeichnet ihn.
var hint := "":
	set(value):
		if value != hint:
			hint = value
			z_index = 1 if hint != "" else 0
			queue_redraw()


## Größe einer Einheit der Bedienfläche. Reicht der Platz für die gewünschte Größe nicht, schrumpft alles gemeinsam.
static func unit(area: Vector2, wanted: float) -> float:
	return minf(wanted, minf(area.x / 860.0, area.y / 620.0))


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and finger == -1 and not event.canceled:
			finger = event.index
			_pressed(event.position)
		elif not event.pressed and event.index == finger:
			finger = -1
			_released(event.position)
		accept_event()
		queue_redraw()
	elif event is InputEventScreenDrag and event.index == finger:
		_dragged(event.position)
		accept_event()
		queue_redraw()


## Verlässt die App den Vordergrund, kommt kein Loslassen mehr an.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_VISIBILITY_CHANGED] and finger != -1:
		finger = -1
		_released(Vector2.ZERO)
		queue_redraw()


func _pressed(_at: Vector2) -> void:
	pass


func _dragged(_at: Vector2) -> void:
	pass


func _released(_at: Vector2) -> void:
	pass


func text(at: Vector2, content: String, size: float, color := TEXT, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := get_theme_default_font()
	var points := maxi(8, roundi(size))
	var width := font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var x := at.x - (width / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else width if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0)
	draw_string(font, Vector2(x, at.y + (font.get_ascent(points) - font.get_descent(points)) / 2.0), content, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)


## Einzeiliger Text, der bei Bedarf kleiner wird, damit er in width passt.
func fitted(at: Vector2, content: String, size: float, width: float, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := get_theme_default_font()
	var points := maxi(8, roundi(size))
	while points > 8 and font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > width:
		points -= 1
	text(at, content, points, color, align)


func plate(rect: Rect2, fill: Color, border := LINE, radius := 14.0, width := 2.0) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(roundi(width))
	box.set_corner_radius_all(roundi(minf(radius, minf(rect.size.x, rect.size.y) / 2.0)))
	box.anti_aliasing = true
	draw_style_box(box, rect)


func draw_hint() -> void:
	if hint == "":
		return
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 0.9)
	var gap := 3.0 + 4.0 * beat
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.border_color = Color(ACCENT, 1.0 - 0.5 * beat)
	box.set_border_width_all(3)
	box.set_corner_radius_all(roundi(minf(size.x, size.y) * 0.28 + gap))
	draw_style_box(box, Rect2(Vector2.ZERO, size).grow(gap))
	var wide := get_theme_default_font().get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 20.0
	# Am Bildrand rückt der Name nach innen.
	var left := clampf(size.x / 2.0 - wide / 2.0, 6.0 - global_position.x, maxf(6.0 - global_position.x, get_viewport_rect().size.x - 6.0 - wide - global_position.x))
	var label := Rect2(left, -42.0, wide, 28.0)
	plate(label, ACCENT, Color.TRANSPARENT, 9.0, 0.0)
	draw_colored_polygon([Vector2(size.x / 2.0 - 7.0, -14.5), Vector2(size.x / 2.0 + 7.0, -14.5), Vector2(size.x / 2.0, -7.0)], ACCENT)
	text(label.get_center(), hint, 16.0, Color("2a1420"))
