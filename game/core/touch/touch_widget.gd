extends Control
## Grundlage aller Bedienflächen: verfolgt genau einen Finger. Mehrere Flächen lassen sich so gleichzeitig bedienen.
## Die Maus kommt als Finger 0 an (Projekteinstellung emulate_touch_from_mouse).

signal value_changed(value: float)

const PANEL := Color(0.09, 0.09, 0.12, 0.62)
const PANEL_DOWN := Color(0.22, 0.20, 0.26, 0.85)
const LINE := Color(1, 1, 1, 0.28)
const TEXT := Color(0.96, 0.95, 0.97)
const MUTED := Color(0.96, 0.95, 0.97, 0.55)
const ACCENT := Color("e58fae")
const GREEN := Color("5fcf8a")
const AMBER := Color("f0b64a")
const RED := Color("e5484f")

var finger := -1
var enabled := true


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
