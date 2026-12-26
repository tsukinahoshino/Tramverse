extends "res://core/touch/touch_widget.gd"
## Auftrag des Arbeitswagens über der Fahrt: Fortschritt, Tempobereich und Schalter für das Gerät. Antippen schaltet.

signal toggled

var order: TvWorkOrder
var _speed := 0.0
var _advice := ""
var _works := false


func show_state(state: TvVehicleState) -> void:
	_speed = absf(state.speed_mps) * 3.6
	_advice = order.advice(state)
	_works = order.working(state)
	queue_redraw()


func _pressed(_at: Vector2) -> void:
	toggled.emit()


func _draw() -> void:
	if order == null:
		return
	var row := size.y / 4.0
	var pad := row * 0.5
	var color := GREEN if _works or order.finished() else AMBER if order.active else MUTED
	plate(Rect2(Vector2.ZERO, size), PANEL_DOWN if finger != -1 else PANEL, color, 14.0, 2.0)
	fitted(Vector2(pad, row * 0.72), order.title, row * 0.66, size.x * 0.55)
	fitted(Vector2(size.x - pad, row * 0.72), "%d von %d m" % [roundi(order.covered_m()), roundi(order.target_m)], row * 0.60, size.x * 0.38, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	fitted(Vector2(pad, row * 1.62), _advice, row * 0.54, size.x - pad * 2.0, color if color != MUTED else TEXT)
	# Tempobereich als Balken, die Marke ist das eigene Tempo
	var bar := Rect2(pad, row * 2.35, size.x - pad * 2.0, row * 0.26)
	var top := order.high_kmh * 1.5
	draw_rect(bar, Color(1, 1, 1, 0.16))
	draw_rect(Rect2(bar.position.x + bar.size.x * order.low_kmh / top, bar.position.y, bar.size.x * (order.high_kmh - order.low_kmh) / top, bar.size.y), Color(GREEN, 0.55))
	var mark := bar.position.x + bar.size.x * minf(_speed / top, 1.0)
	draw_line(Vector2(mark, bar.position.y - row * 0.14), Vector2(mark, bar.end.y + row * 0.14), TEXT, 3.0)
	# Fortschritt
	var way := Rect2(pad, row * 3.15, size.x - pad * 2.0, row * 0.34)
	draw_rect(way, Color(1, 1, 1, 0.16))
	draw_rect(Rect2(way.position, Vector2(way.size.x * order.covered_m() / order.target_m, way.size.y)), color if color != MUTED else ACCENT)
