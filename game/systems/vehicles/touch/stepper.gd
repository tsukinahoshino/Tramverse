extends "res://core/touch/touch_widget.gd"
## Schalter mit festen Stellungen nebeneinander, zum Beispiel der Fahrtrichtungswähler.

var positions: Array = []
var value := 0.0
var caption := ""


func _pressed(at: Vector2) -> void:
	if not enabled:
		Input.vibrate_handheld(60)
		return
	_choose(clampi(int(at.x / size.x * positions.size()), 0, positions.size() - 1))


func _choose(i: int) -> void:
	if positions[i].value != value:
		value = positions[i].value
		Input.vibrate_handheld(15)
		value_changed.emit(value)
	queue_redraw()


func nudge(direction: int) -> void:
	for i in positions.size():
		if positions[i].value == value and enabled:
			_choose(clampi(i + direction, 0, positions.size() - 1))
			return


func _draw() -> void:
	var tint := 1.0 if enabled else 0.45
	plate(Rect2(Vector2.ZERO, size), PANEL, LINE, size.y * 0.26)
	var step := size.x / positions.size()
	for i in positions.size():
		var cell := Rect2(step * i, 0, step, size.y * 0.72).grow(-5.0)
		var here: bool = positions[i].value == value
		if here:
			plate(cell, Color(ACCENT, 0.55 * tint), ACCENT, size.y * 0.2)
		text(Vector2(cell.get_center().x, size.y * 0.36), positions[i].label, size.y * 0.34, Color(TEXT, tint) if here else Color(MUTED, 0.55 * tint))
	text(Vector2(size.x / 2.0, size.y * 0.84), caption, size.y * 0.155, Color(TEXT, tint))
	draw_hint()
