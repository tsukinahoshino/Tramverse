extends "res://core/touch/touch_widget.gd"
## Tacho mit zulässiger Geschwindigkeit, Zug- und Bremskraft und Meldelampen.

const FROM := deg_to_rad(135.0)
const SWEEP := deg_to_rad(270.0)

var top_kmh := 80.0
var speed_kmh := 0.0
var limit_kmh := 0.0
var next_kmh := 0.0
var next_m := 0.0
## Kraft bezogen auf die größte Zugkraft, negativ beim Bremsen.
var effort := 0.0
## [Text, Farbe, an]
var lamps: Array[Array] = []


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _angle(kmh: float) -> float:
	return FROM + SWEEP * clampf(kmh / top_kmh, 0.0, 1.0)


func _draw() -> void:
	var radius := size.x / 2.0
	var middle := Vector2(radius, radius)
	draw_circle(middle, radius, Color(0.07, 0.07, 0.09, 0.72))
	draw_arc(middle, radius * 0.93, FROM, FROM + SWEEP, 48, Color(1, 1, 1, 0.16), radius * 0.07, true)
	if limit_kmh > 0.0:
		draw_arc(middle, radius * 0.93, FROM, _angle(limit_kmh), 48, Color(GREEN, 0.75), radius * 0.07, true)
		if next_kmh > 0.0:
			draw_arc(middle, radius * 0.93, _angle(next_kmh), _angle(limit_kmh), 24, Color(AMBER, 0.9), radius * 0.07, true)
	for kmh in range(0, int(top_kmh) + 1, 10):
		var way := Vector2.from_angle(_angle(kmh))
		draw_line(middle + way * radius * 0.86, middle + way * radius * (0.74 if kmh % 20 == 0 else 0.80), TEXT, 2.5 if kmh % 20 == 0 else 1.5, true)
		if kmh % 20 == 0:
			text(middle + way * radius * 0.60, str(kmh), radius * 0.15, MUTED)
	var hand := Vector2.from_angle(_angle(speed_kmh))
	var over := limit_kmh > 0.0 and speed_kmh > limit_kmh + 1.0
	draw_line(middle + hand * radius * 0.34, middle + hand * radius * 0.90, RED if over else ACCENT, radius * 0.045, true)
	text(middle + Vector2(0, -radius * 0.02), "%d" % roundi(speed_kmh), radius * 0.46, RED if over else TEXT)
	text(middle + Vector2(0, radius * 0.27), "km/h", radius * 0.13, MUTED)
	if limit_kmh > 0.0:      # Nachweis im Paket: angenommen. Deshalb kein Signalbild, nur ein Hinweis.
		text(middle + Vector2(0, radius * 0.50), "max. %d" % roundi(limit_kmh), radius * 0.15, TEXT)
		if next_kmh > 0.0:
			text(middle + Vector2(0, radius * 0.68), "%d in %d m" % [roundi(next_kmh), roundi(next_m / 5.0) * 5], radius * 0.13, AMBER)
	var bar := Rect2(radius * 0.45, size.x * 0.93, radius * 1.1, radius * 0.07)
	draw_rect(bar, Color(0, 0, 0, 0.55))
	var centre := bar.position.x + bar.size.x / 2.0
	draw_rect(Rect2(centre, bar.position.y, bar.size.x / 2.0 * effort, bar.size.y).abs(), GREEN if effort > 0.0 else AMBER)
	var x := 0.0
	var width := size.x / 4.0
	for i in lamps.size():
		@warning_ignore("integer_division")
		var cell := Rect2(x + width * (i % 4), size.x * 1.02 + (i / 4) * radius * 0.25, width, radius * 0.23).grow(-2.0)
		plate(cell, Color(lamps[i][1], 0.9) if lamps[i][2] else Color(0.09, 0.09, 0.12, 0.55), Color(1, 1, 1, 0.12), 5.0, 1.0)
		fitted(cell.get_center(), lamps[i][0], radius * 0.105, cell.size.x - 4.0, Color(0.06, 0.05, 0.07) if lamps[i][2] else Color(MUTED, 0.45), HORIZONTAL_ALIGNMENT_CENTER)
