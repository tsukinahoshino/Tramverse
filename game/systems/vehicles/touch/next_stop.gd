extends "res://core/touch/touch_widget.gd"
## Nächster Halt mit Entfernung, Ziel und Uhrzeit.

var _name := ""
var _distance := 0.0
var _at_stop := false
var _destination := ""
var _clock := ""
var _line := ""
var _time := ""
var _delay := 0
var _scheduled := false


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_stop(guidance: TvGuidance, clock: String) -> void:
	_name = guidance.stop_name if guidance else ""
	_distance = guidance.stop_m if guidance else 0.0
	_at_stop = guidance.at_stop if guidance else false
	_destination = guidance.destination if guidance else ""
	_clock = clock
	_line = guidance.line if guidance else ""
	_scheduled = guidance != null and guidance.departure_s >= 0
	_delay = guidance.delay_s if guidance else 0
	_time = ""
	if _scheduled:
		_time = ("ab " if _at_stop else "an ") + _hm(guidance.departure_s if _at_stop else guidance.arrival_s)
	queue_redraw()


static func _hm(second: int) -> String:
	@warning_ignore("integer_division")
	var minutes := second / 60 % 1440
	@warning_ignore("integer_division")
	return "%02d:%02d" % [minutes / 60, minutes % 60]


## Verspätung als +m:ss. Grün, solange sie klein ist. Die Grenzen sind eine Spielregel, keine Dienstvorschrift.
static func delay_text(delay: int) -> String:
	@warning_ignore("integer_division")
	return "%s%d:%02d" % ["+" if delay > 0 else "−" if delay < 0 else "±", absi(delay) / 60, absi(delay) % 60]


func _draw() -> void:
	plate(Rect2(Vector2.ZERO, size), PANEL, Color(GREEN, 0.9) if _at_stop else LINE, 16.0, 3.0 if _at_stop else 2.0)
	var pad := size.y * 0.12
	text(Vector2(pad, size.y * 0.19), "Nächster Halt" if not _at_stop else "Am Halteplatz", size.y * 0.135, GREEN if _at_stop else MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	text(Vector2(size.x - pad, size.y * 0.19), _clock, size.y * 0.16, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	var title := _name if _name != "" else _destination if _destination.begins_with("IBIS") else "kein Halt voraus"
	fitted(Vector2(pad, size.y * 0.47), title, size.y * 0.235, size.x - pad * 2.0)
	var way := ""
	if _name != "":
		if _at_stop or absf(_distance) < 15.0:
			way = "%s m %s" % [String.num(absf(_distance), 1).replace(".", ","), "bis zum Haltepunkt" if _distance >= 0.0 else "darüber hinaus"]
		else:
			way = "%d m" % (roundi(_distance / 5.0) * 5)
	text(Vector2(pad, size.y * 0.72), way, size.y * 0.16, GREEN if _at_stop else TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	if _scheduled and _name != "":
		text(Vector2(size.x - pad, size.y * 0.72), _time, size.y * 0.16, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		var tint := GREEN if _delay >= -30 and _delay <= 60 else AMBER if _delay > -60 and _delay <= 180 else RED
		text(Vector2(size.x - pad, size.y * 0.89), delay_text(_delay), size.y * 0.13, tint, HORIZONTAL_ALIGNMENT_RIGHT)
	var line := "Linie %s › %s" % [_line, _destination] if _line != "" else "" if _destination.begins_with("IBIS") else _destination
	fitted(Vector2(pad, size.y * 0.89), line, size.y * 0.12, size.x - pad * 2.0 - (size.y * 0.5 if _scheduled else 0.0), MUTED)
