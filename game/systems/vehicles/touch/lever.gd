extends "res://core/touch/touch_widget.gd"
## Kombinierter Fahr- und Bremshebel. Oben fahren, unten bremsen, in der Mitte rastet er ein.
## Der Hebel folgt dem Finger relativ, er springt beim Antippen nicht.

const SNAP := 0.08

var value := 0.0
var positions: Array = []
var _grab := 0.0
var _from := 0.0


func _pressed(at: Vector2) -> void:
	_grab = at.y
	_from = value


func _dragged(at: Vector2) -> void:
	_set_value(_from - (at.y - _grab) / (_reach() * 2.0) * 2.0)


func _released(_at: Vector2) -> void:
	pass


func _reach() -> float:
	return size.y * 0.5 - size.x * 0.42


func _set_value(wanted: float) -> void:
	var next := clampf(wanted, -1.0, 1.0)
	if absf(next) < SNAP:
		if value != 0.0:
			Input.vibrate_handheld(12)
		next = 0.0
	if next != value:
		value = next
		value_changed.emit(value)
	queue_redraw()


## Bewegt den Hebel mit der Tastatur. An der Nullstellung hält er an.
func nudge(step: float) -> void:
	var next := clampf(value + step, -1.0, 1.0)
	if signf(next) != signf(value) and value != 0.0:
		next = 0.0
	value = next
	value_changed.emit(value)
	queue_redraw()


func reset() -> void:
	value = 0.0
	value_changed.emit(value)
	queue_redraw()


func _draw() -> void:
	var middle := size / 2.0
	var reach := _reach()
	plate(Rect2(Vector2.ZERO, size), PANEL, LINE, size.x * 0.28)
	var slot := size.x * 0.16
	draw_rect(Rect2(middle.x - slot / 2.0, middle.y - reach, slot, reach * 2.0), Color(0, 0, 0, 0.45))
	if value > 0.0:
		draw_rect(Rect2(middle.x - slot / 2.0, middle.y - reach * value, slot, reach * value), GREEN)
	elif value < 0.0:
		draw_rect(Rect2(middle.x - slot / 2.0, middle.y, slot, -reach * value), AMBER)
	for stop: Dictionary in positions:
		var y: float = middle.y - reach * stop.value
		draw_line(Vector2(middle.x - size.x * 0.30, y), Vector2(middle.x + size.x * 0.30, y), LINE, 2.0)
	text(Vector2(middle.x, size.x * 0.20), "FAHREN", size.x * 0.135, GREEN if value > 0.0 else MUTED)
	text(Vector2(middle.x, size.y - size.x * 0.20), "BREMSEN", size.x * 0.135, AMBER if value < 0.0 else MUTED)
	var knob := Rect2(size.x * 0.08, middle.y - reach * value - size.x * 0.21, size.x * 0.84, size.x * 0.42)
	plate(knob, Color("3b3843") if finger == -1 else Color("55505f"), ACCENT if finger != -1 else Color(1, 1, 1, 0.5), size.x * 0.12, 3.0)
	text(knob.get_center(), "0" if value == 0.0 else ("F %d" if value > 0.0 else "B %d") % roundi(absf(value) * 100.0), size.x * 0.22)
