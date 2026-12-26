extends "res://core/touch/touch_widget.gd"
## Fahr- oder Bremspedal. Je höher der Finger, desto weiter ist es getreten. Losgelassen geht es von selbst zurück.

const BACK_PER_S := 3.0

var value := 0.0
var caption := ""
var color := GREEN
var held := false       # Taste gedrückt


func _pressed(at: Vector2) -> void:
	_from_finger(at)


func _dragged(at: Vector2) -> void:
	_from_finger(at)


func _from_finger(at: Vector2) -> void:
	set_value(inverse_lerp(size.y * 0.88, size.y * 0.16, at.y))


func set_value(wanted: float) -> void:
	var next := clampf(wanted, 0.0, 1.0)
	if next != value:
		value = next
		value_changed.emit(value)
		queue_redraw()


func nudge(step: float) -> void:
	set_value(value + step)


func _process(delta: float) -> void:
	if finger == -1 and not held and value > 0.0:
		set_value(value - BACK_PER_S * delta)


func _draw() -> void:
	plate(Rect2(Vector2.ZERO, size), PANEL, LINE, size.x * 0.24)
	var well := Rect2(size.x * 0.14, size.y * 0.10, size.x * 0.72, size.y * 0.78)
	draw_rect(well, Color(0, 0, 0, 0.35))
	draw_rect(Rect2(well.position.x, well.end.y - well.size.y * value, well.size.x, well.size.y * value), Color(color, 0.55))
	var plate_box := Rect2(well.position.x, well.end.y - (well.size.y - size.y * 0.14) * value - size.y * 0.18, well.size.x, size.y * 0.18)
	plate(plate_box, Color("3b3843") if finger == -1 else Color("55505f"), color if value > 0.0 else Color(1, 1, 1, 0.5), size.x * 0.08, 3.0)
	for i in 3:
		var y := plate_box.position.y + plate_box.size.y * (0.3 + 0.2 * i)
		draw_line(Vector2(plate_box.position.x + size.x * 0.10, y), Vector2(plate_box.end.x - size.x * 0.10, y), Color(1, 1, 1, 0.25), 2.0)
	text(Vector2(size.x / 2.0, size.y * 0.945), caption, size.x * 0.145, color if value > 0.0 else MUTED)
