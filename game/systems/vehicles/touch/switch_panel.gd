extends "res://core/touch/touch_widget.gd"
## Nächste Weiche: mögliche Wege, jetzige Lage, Vorgabe des Fahrwegs. Antippen fordert eine Lage an.

signal side_requested(side: StringName)

const NAMES := {&"left": "links", &"straight": "gerade", &"right": "rechts"}
const REASONS := {&"occupied": "belegt", &"locked": "verschlossen", &"damaged": "beschädigt"}
const ALL: Array[StringName] = [&"left", &"straight", &"right"]

var view: TvSwitchView
var _down := &""


func show_view(next: TvSwitchView) -> void:
	view = next
	visible = view != null
	queue_redraw()


func _cells() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var width := size.x / 3.0
	for i in 3:
		out.append(Rect2(width * i, size.y * 0.30, width, size.y * 0.70).grow(-5.0))
	return out


func _pressed(at: Vector2) -> void:
	var cells := _cells()
	for i in 3:
		if cells[i].has_point(at) and view and view.sides.has(ALL[i]):
			_down = ALL[i]
			Input.vibrate_handheld(20)
			side_requested.emit(_down)


func _released(_at: Vector2) -> void:
	_down = &""
	side_requested.emit(&"")


func _draw() -> void:
	if view == null:
		return
	plate(Rect2(Vector2.ZERO, size), PANEL, LINE, 16.0)
	var head := "Weiche in %d m" % (roundi(view.distance_m / 5.0) * 5 if view.distance_m > 10.0 else roundi(view.distance_m))
	if view.reason != &"":
		head += " · " + REASONS.get(view.reason, "")
	text(Vector2(size.x / 2.0, size.y * 0.16), head, size.y * 0.15, TEXT if view.settable else AMBER)
	var cells := _cells()
	for i in 3:
		var side := ALL[i]
		var there := view.sides.has(side)
		var here := view.side == side
		var wanted := view.wanted == side
		var tint := 1.0 if there else 0.18
		plate(cells[i], Color(GREEN, 0.40) if here else PANEL_DOWN if _down == side else Color(0, 0, 0, 0.25 * tint), ACCENT if wanted else Color(1, 1, 1, 0.22 * tint), 12.0, 4.0 if wanted else 1.5)
		_arrow(cells[i], side, Color(TEXT, tint))
		if there:
			text(Vector2(cells[i].get_center().x, cells[i].end.y - size.y * 0.10), "Fahrweg" if wanted else NAMES[side], size.y * 0.105, ACCENT if wanted else MUTED)


func _arrow(cell: Rect2, side: StringName, color: Color) -> void:
	var foot := Vector2(cell.get_center().x, cell.position.y + cell.size.y * 0.70)
	var knee := foot - Vector2(0, cell.size.y * 0.24)
	var way := Vector2(0, -1) if side == &"straight" else Vector2(-0.8, -0.6) if side == &"left" else Vector2(0.8, -0.6)
	var tip := knee + way * cell.size.y * 0.30
	var width := cell.size.y * 0.075
	draw_polyline([foot, knee, tip], color, width, true)
	var across := way.orthogonal()
	draw_colored_polygon([tip + way * width * 2.0, tip + across * width * 1.6, tip - across * width * 1.6], color)
