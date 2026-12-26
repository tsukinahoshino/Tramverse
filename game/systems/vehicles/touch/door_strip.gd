extends "res://core/touch/touch_widget.gd"
## Türschleife: ein Feld je Tür von vorn nach hinten, darunter ob der Wagen abfahrbereit ist.

var doors := PackedFloat64Array()
var released := false
var closed := true
## Türen, die gestört oder abgesperrt sind.
var broken := {}


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_doors(p_doors: PackedFloat64Array, p_released: bool, p_closed: bool, p_broken: Dictionary) -> void:
	if p_doors != doors or p_released != released or p_closed != closed or p_broken != broken:
		doors = p_doors
		released = p_released
		closed = p_closed
		broken = p_broken
		queue_redraw()


func _draw() -> void:
	plate(Rect2(Vector2.ZERO, size), PANEL, GREEN if closed else AMBER, 10.0, 2.0)
	if doors.is_empty():
		return
	var width := (size.x - 12.0) / doors.size()
	for i in doors.size():
		var cell := Rect2(6.0 + width * i, 6.0, width, size.y * 0.52 - 6.0).grow(-2.0)
		var color := RED if broken.has(i) else GREEN if doors[i] <= 0.0 else AMBER
		draw_rect(cell, Color(color, 0.22))
		var leaf := cell.size.x * 0.5 * (1.0 - doors[i])
		draw_rect(Rect2(cell.position, Vector2(leaf, cell.size.y)), Color(color, 0.9))
		draw_rect(Rect2(cell.end.x - leaf + 1.0, cell.position.y, maxf(leaf - 1.0, 0.0), cell.size.y), Color(color, 0.9))
	var line := "Türschleife geschlossen" if closed else "Freigegeben" if released else "Türen schließen"
	fitted(Vector2(size.x / 2.0, size.y * 0.76), line, size.y * 0.26, size.x - 16.0, GREEN if closed else AMBER, HORIZONTAL_ALIGNMENT_CENTER)
