extends "res://core/touch/touch_widget.gd"
## Das Gerät als Bild: schwarzes Gehäuse, blauer Bildschirm, rechts vier runde Tasten. Dasselbe Bild steht klein am Pult und groß zum Bedienen.

const BASE := Vector2(800.0, 450.0)
const SCREEN := Rect2(26, 26, 636, 398)
const BLUE := Color("2b4fa3")
const DEEP := Color("1d3878")
const CASE := Color("17181b")
const WHITE := Color("f4f7ff")
const PALE := Color("b9c8ee")
const GOOD := Color("1fae54")
const BAD := Color("d8402f")
const LATE := Color("d98a1f")
const BUTTONS := [["up", 92.0], ["down", 180.0], ["ok", 268.0], ["clear", 356.0]]

var ibis: TvIbis:
	set(value):
		ibis = value
		ibis.changed.connect(queue_redraw)
var _spots: Array = []      # [Rect2 im Maß von BASE, Taste]
var _held := ""


func _pressed(at: Vector2) -> void:
	var spot := at * BASE.x / size.x
	for entry: Array in _spots:
		if (entry[0] as Rect2).has_point(spot):
			_held = entry[1]
			ibis.press(entry[1])
			return


func _released(_at: Vector2) -> void:
	_held = ""


## Mitte einer Taste in Koordinaten der Fläche, für Prüfungen. INF, wenn es sie gerade nicht gibt.
func spot(key: String) -> Vector2:
	for entry: Array in _spots:
		if entry[1] == key:
			return (entry[0] as Rect2).get_center() * size.x / BASE.x
	return Vector2.INF


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * size.x / BASE.x)
	_spots = []
	plate(Rect2(Vector2.ZERO, BASE), CASE, Color("3a3c42"), 26.0, 2.0)
	for entry: Array in BUTTONS:
		_round(entry[0], entry[1])
	if ibis == null or ibis.state == TvIbis.OFF:
		draw_rect(SCREEN, Color("08090c"))
		return
	draw_rect(SCREEN, BLUE)
	match ibis.state:
		TvIbis.LOGIN:
			_login()
		TvIbis.ROUTE:
			_route()
		TvIbis.RUN:
			_run()
	if ibis.note != "":
		var bar := Rect2(SCREEN.position.x, 172, SCREEN.size.x, 40)
		draw_rect(bar, BAD)
		text(bar.get_center(), ibis.note, 23, WHITE)


func _round(key: String, y: float) -> void:
	var at := Vector2(731, y)
	var down := _held == key
	draw_circle(at, 33, Color("33353b"), true, -1.0, true)
	draw_circle(at, 28, Color("c9ccd2") if not down else Color("8f939c"), true, -1.0, true)
	var ink := Color("1b1c20")
	match key:
		"up":
			draw_colored_polygon([at + Vector2(-11, 7), at + Vector2(11, 7), at + Vector2(0, -10)], ink)
		"down":
			draw_colored_polygon([at + Vector2(-11, -7), at + Vector2(11, -7), at + Vector2(0, 10)], ink)
		"ok":
			text(at, "OK", 21, ink)
		"clear":
			text(at, "C", 25, ink)
	_spots.append([Rect2(at - Vector2(36, 40), Vector2(72, 80)), key])


## Kopf: links Uhr und Lage, in der Mitte der Titel, rechts die Anmeldung.
func _head(title: String, left: Array, left_color: Color, right: Array, right_color: Color) -> void:
	for side: Array in [[Rect2(26, 26, 122, 84), left, left_color], [Rect2(540, 26, 122, 84), right, right_color]]:
		draw_rect(side[0], side[2])
		var middle: Vector2 = side[0].get_center()
		fitted(middle - Vector2(0, 16), side[1][0], 27, 112, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		fitted(middle + Vector2(0, 20), side[1][1], 20, 112, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	fitted(Vector2(344, 68), title, 29, 370, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _soft(area: Rect2, title: String, key: String, fill := DEEP, points := 24.0) -> void:
	plate(area, fill.lightened(0.25) if _held == key else fill, Color(PALE, 0.7), 8.0, 2.0)
	text(area.get_center(), title, points, WHITE)
	_spots.append([area, key])


func _login() -> void:
	_head("Anmeldung", [ibis.clock, "bereit"], GOOD, ["Kein", "Kurs"], BAD)
	for i in 2:
		var area := Rect2(150 + i * 200, 126, 188, 84)
		var here := ibis.field == i
		text(area.position + Vector2(4, 12), ["Linie", "Kurs"][i], 20, PALE, HORIZONTAL_ALIGNMENT_LEFT)
		var box := Rect2(area.position + Vector2(0, 28), Vector2(area.size.x, 54))
		plate(box, DEEP, WHITE if here else Color(PALE, 0.5), 5.0, 3.0 if here else 1.5)
		var value: String = [ibis.line, ibis.course][i]
		text(box.get_center(), value + ("_" if here and value.length() < 3 else ""), 34, WHITE)
		_spots.append([area, ["line", "course"][i]])
	for i in 10:
		@warning_ignore("integer_division")
		_soft(Rect2(42 + (i % 5) * 80, 226 + (i / 5) * 66, 72, 58), str((i + 1) % 10), str((i + 1) % 10), DEEP, 28)
	_soft(Rect2(446, 226, 92, 58), "N", "N")
	_soft(Rect2(554, 226, 92, 58), "C", "clear")
	_soft(Rect2(446, 292, 200, 58), "Weiter" if ibis.field == 0 else "Anmelden", "ok", GOOD.darkened(0.2))
	text(Vector2(344, 386), "Linie und Kurs stehen auf dem Dienstzettel" if not ibis.free else "Freie Fahrt: Linie wählen, Kurs beliebig", 19, PALE)


func _route() -> void:
	_head("Route wählen", [ibis.clock, "Linie %s" % ibis.line], GOOD, ["Kurs", "%02d" % ibis.course.to_int()], DEEP)
	var first := ibis.first_row()
	for i in mini(TvIbis.ROWS, ibis.routes.size() - first):
		var entry: Array = ibis.routes[first + i]
		var area := Rect2(42, 122 + i * 46, 604, 42)
		var here := first + i == ibis.choice
		plate(area, WHITE if here else DEEP, Color(PALE, 0.4), 5.0, 1.0)
		var ink := BLUE.darkened(0.3) if here else WHITE
		fitted(area.position + Vector2(14, 21), "%s › %s" % [entry[0].names[0], entry[0].destination], 22, 430, Color(ink, 1.0 if entry[1] else 0.45), HORIZONTAL_ALIGNMENT_LEFT)
		text(area.position + Vector2(592, 21), "%d Halte" % entry[0].names.size() if entry[1] else "nicht von hier", 17, Color(ink, 0.75 if entry[1] else 0.45), HORIZONTAL_ALIGNMENT_RIGHT)
		_spots.append([area, "row:%d" % i])
	_soft(Rect2(42, 364, 292, 48), "Zurück", "back")
	_soft(Rect2(354, 364, 292, 48), "Übernehmen", "ok", GOOD.darkened(0.2))


static func _hm(second: int) -> String:
	@warning_ignore("integer_division")
	var minutes := second / 60 % 1440
	@warning_ignore("integer_division")
	return "%02d:%02d" % [minutes / 60, minutes % 60]


func _run() -> void:
	var late := ibis.delay_s
	@warning_ignore("integer_division")
	var state := "freie Fahrt" if not ibis.scheduled else "%s%d:%02d" % ["+" if late > 0 else "−" if late < 0 else "±", absi(late) / 60, absi(late) % 60]
	var tint := GOOD if not ibis.scheduled or late >= -30 and late <= 60 else LATE if late > -60 and late <= 180 else BAD
	_head("%s  %s" % [ibis.line, ibis.destination], [ibis.clock, state], tint, ["Linie %s" % ibis.line, "Kurs %02d" % ibis.course.to_int()], DEEP)
	var seen := false
	for i in ibis.stops.size():
		var stop: Array = ibis.stops[i]
		var next: bool = not stop[2] and not seen
		seen = seen or not stop[2]
		var row := i - ibis.scroll
		if row < 0 or row >= TvIbis.ROWS:
			continue
		var area := Rect2(42, 120 + row * 47, 604, 43)
		if next:
			draw_rect(area, WHITE)
		var ink := BLUE.darkened(0.35) if next else Color(PALE, 0.55) if stop[2] else WHITE
		if row < TvIbis.ROWS - 1 and i < ibis.stops.size() - 1:
			draw_line(area.position + Vector2(20, 21), area.position + Vector2(20, 68), Color(PALE, 0.6), 3.0)
		draw_circle(area.position + Vector2(20, 21), 8.0, ink, true, -1.0, true)
		fitted(area.position + Vector2(44, 21), stop[0], 25, 450, ink, HORIZONTAL_ALIGNMENT_LEFT)
		if stop[1] >= 0:
			text(area.position + Vector2(592, 21), _hm(stop[1]), 24, ink, HORIZONTAL_ALIGNMENT_RIGHT)
	_soft(Rect2(42, 366, 192, 46), "Ansage", "announce")
	_soft(Rect2(248, 366, 192, 46), "Route", "route")
	_soft(Rect2(454, 366, 192, 46), "Abmelden", "sign_off")
