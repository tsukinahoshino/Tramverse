extends "res://core/touch/touch_widget.gd"
## Kurze Abfahrtkontrolle ohne Dienst: Die Punkte haken sich ab, sobald das Fahrzeug die Handlung zeigt.
## Welche Prüfungen ein Betrieb wirklich verlangt, ist nicht belegt; die Liste ist eine Spielregel.

signal completed

const ITEMS: Array = [[&"light", "Fahrlicht einschalten"], [&"bell", "Klingel prüfen"], [&"indicators", "Blinker links und rechts"], [&"sand", "Sander prüfen"],
	[&"doors", "Türen öffnen und schließen"], [&"parking", "Feststellbremse an und lösen"], [&"pantograph", "Stromabnehmer ab und an"], [&"drive", "Anfahren und anhalten"]]

var done := {}
var _seen := {}


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_state(state: TvVehicleState) -> void:
	if state.bell:
		_tick(&"bell")
	if state.headlight:
		_tick(&"light")
	if state.sanding:
		_tick(&"sand")
	_seen[&"left"] = _seen.get(&"left", false) or state.indicator_left
	_seen[&"right"] = _seen.get(&"right", false) or state.indicator_right
	if _seen[&"left"] and _seen[&"right"]:
		_tick(&"indicators")
	_cycle(&"doors", state.door_opening > 0.99, state.door_opening == 0.0 and not state.doors_released)
	_cycle(&"parking", state.parking_brake, not state.parking_brake)
	_cycle(&"pantograph", not state.pantograph, state.pantograph and state.line_voltage_v > 0.0)
	_cycle(&"drive", absf(state.speed_mps) > 1.5, state.speed_mps == 0.0)


## Erst der erste Zustand, dann der zweite.
func _cycle(item: StringName, first: bool, second: bool) -> void:
	if first:
		_seen[item] = true
	elif second and _seen.get(item, false):
		_tick(item)


func _tick(item: StringName) -> void:
	if done.has(item):
		return
	done[item] = true
	queue_redraw()
	if done.size() == ITEMS.size():
		completed.emit()


func _draw() -> void:
	var row := size.y / 5.2
	plate(Rect2(Vector2.ZERO, size), PANEL, Color(GREEN, 0.9) if done.size() == ITEMS.size() else LINE, 14.0, 2.0)
	text(Vector2(size.x / 2.0, row * 0.6), "Abfahrtkontrolle %d/%d" % [done.size(), ITEMS.size()], row * 0.62, TEXT)
	for i in ITEMS.size():
		@warning_ignore("integer_division")
		var at := Vector2(row * 0.5 + (i / 4) * size.x / 2.0, row * (i % 4 + 1.7))
		var ok: bool = done.has(ITEMS[i][0])
		fitted(at, ("[x] " if ok else "[  ] ") + ITEMS[i][1], row * 0.55, size.x / 2.0 - row * 0.8, GREEN if ok else MUTED)
