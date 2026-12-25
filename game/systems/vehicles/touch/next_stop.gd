extends "res://core/touch/touch_widget.gd"
## Nächster Halt mit Entfernung, Ziel und Uhrzeit.

var _name := ""
var _distance := 0.0
var _at_stop := false
var _destination := ""
var _clock := ""


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_stop(guidance: TvGuidance, clock: String) -> void:
	_name = guidance.stop_name if guidance else ""
	_distance = guidance.stop_m if guidance else 0.0
	_at_stop = guidance.at_stop if guidance else false
	_destination = guidance.destination if guidance else ""
	_clock = clock
	queue_redraw()


func _draw() -> void:
	plate(Rect2(Vector2.ZERO, size), PANEL, Color(GREEN, 0.9) if _at_stop else LINE, 16.0, 3.0 if _at_stop else 2.0)
	var pad := size.y * 0.12
	text(Vector2(pad, size.y * 0.19), "Nächster Halt" if not _at_stop else "Am Halteplatz", size.y * 0.135, GREEN if _at_stop else MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	text(Vector2(size.x - pad, size.y * 0.19), _clock, size.y * 0.16, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	var title := _name if _name != "" else "kein Halt voraus"
	fitted(Vector2(pad, size.y * 0.47), title, size.y * 0.235, size.x - pad * 2.0)
	var way := ""
	if _name != "":
		if _at_stop or absf(_distance) < 15.0:
			way = "%s m %s" % [String.num(absf(_distance), 1).replace(".", ","), "bis zum Haltepunkt" if _distance >= 0.0 else "darüber hinaus"]
		else:
			way = "%d m" % (roundi(_distance / 5.0) * 5)
	text(Vector2(pad, size.y * 0.72), way, size.y * 0.16, GREEN if _at_stop else TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	fitted(Vector2(pad, size.y * 0.89), _destination, size.y * 0.12, size.x - pad * 2.0, MUTED)
