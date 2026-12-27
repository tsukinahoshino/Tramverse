extends "res://core/touch/touch_widget.gd"
## Taster, Haltetaster und Schalter.

const SYMBOLS := preload("res://core/touch/symbols.gd")

## So lange gilt ein Druck mindestens. Kurzes Antippen kann sonst zwischen zwei Ticks der Simulation verschwinden.
const MIN_HOLD_S := 0.15

## button (kurzer Impuls), hold_button (solange gedrückt) oder toggle (wechselt).
var mode := "button"
var symbol := ""
var caption := ""
var color := ACCENT
var value := 0.0
## Rückmeldung aus der Simulation: Lampe im Taster.
var lit := false
var blinking := false
var _pressed_at := 0.0
var _down := false


func _pressed(_at: Vector2) -> void:
	press()


func press() -> void:
	if not enabled:
		return
	Input.vibrate_handheld(15)
	_down = true
	_pressed_at = Time.get_ticks_msec() / 1000.0
	_set_value(1.0 - value if mode == "toggle" else 1.0)


func _released(_at: Vector2) -> void:
	release()


func release() -> void:
	_down = false
	if mode == "toggle":
		return
	var rest := MIN_HOLD_S - (Time.get_ticks_msec() / 1000.0 - _pressed_at)
	if rest > 0.0 and is_inside_tree():
		await get_tree().create_timer(rest, false).timeout
		if _down:
			return
	_set_value(0.0)


func _set_value(next: float) -> void:
	if next == value:
		return
	value = next
	value_changed.emit(value)
	queue_redraw()


func show_feedback(is_lit: bool, is_blinking := false) -> void:
	if is_lit != lit or is_blinking != blinking:
		lit = is_lit
		blinking = is_blinking
		queue_redraw()
	elif blinking:
		queue_redraw()


func _draw() -> void:
	var down := value > 0.5 or finger != -1
	var glow := lit and (not blinking or fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.4)
	var fill := PANEL_DOWN if down else PANEL
	if glow:
		fill = Color(color, 0.55)
	var tint := Color(1, 1, 1, 1.0 if enabled else 0.35)
	plate(Rect2(Vector2.ZERO, size), fill, Color(color, 0.9) if down or lit else LINE, minf(size.x, size.y) * 0.28, 2.0 if down or lit else 1.0)
	var small := caption != ""
	SYMBOLS.paint(self, symbol, Rect2(size.x * 0.2, size.y * (0.13 if small else 0.2), size.x * 0.6, size.y * (0.5 if small else 0.6)), (TEXT if glow or down else color.lerp(TEXT, 0.45)) * tint)
	if small:
		text(Vector2(size.x / 2.0, size.y * 0.81), caption, size.y * 0.145, TEXT * tint)
	draw_hint()
