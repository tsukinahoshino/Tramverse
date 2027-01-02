extends "res://core/touch/touch_widget.gd"
## Das Gerät als Bild: schwarzes Gehäuse, blauer Bildschirm, rechts vier runde Tasten. Dasselbe Bild steht klein am Pult und groß zum Bedienen.

## Die drei Pfeiltasten des klassischen Geräts stellen Weichen. Diese Belegung ist angenommen.
signal side_requested(side: StringName)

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
## Klassisches Gerät der Erfurter Combinos mit Flüssigkristallanzeige, zwei Zeilen zu 20 Zeichen, und 26 Tasten. Lage, Farben und Zeichen der Tasten nach Fotos
## der Wagen 703 und 724. Was dort nicht zu lesen ist, ist angenommen: fast alle Wörter auf den Tasten, ihre Wirkung und die Texte der Anzeige.
var classic := false:
	set(value):
		classic = value
		queue_redraw()

## Gerät des 48T nach einem Foto aus einem Brandenburger Wagen: schiefergrauer Bildschirm, zwei grüne Felder oben, Pfeile unten, rechts
## eine grüne, eine rote und zwei dunkle Tasten. Die Schrift ist auf dem Foto nicht lesbar, Aufschriften und Tastenbelegung sind angenommen.
var tiles := false:
	set(value):
		tiles = value
		queue_redraw()

const SLATE := Color("47597a")
const SLATE_DEEP := Color("344463")
const TILE := Color("2fb653")
const CYAN := Color("62c8ee")
## [Taste, Farbe] von oben nach unten.
const TILE_BUTTONS := [["ok", Color("1f9d55")], ["clear", Color("c8323a")], ["up", Color("2c2e33")], ["down", Color("2c2e33")]]
const GLASS := Color("8f9f2a")
const INK := Color("1c2408")
const DotFont := preload("res://app/dot_font.gd")
const LCD := Rect2(91, 104, 396, 74)
const LETTERS := 20
const KEY_RED := Color("c8403a")
const KEY_PLUM := Color("9a4a8e")
const KEY_BLUE := Color("1f5cb0")
const KEY_GREEN := Color("2c9a56")
const KEY_GREY := Color("64666a")
## [Taste, Aufschrift, Mitte x, Mitte y, Farbe]. Aufschriften mit # sind Zeichen, siehe _sign().
const PAD := [["sign_off", "Abm.", 78, 254, KEY_RED], ["switch-left", "#left", 149, 254, KEY_BLUE], ["switch-straight", "#up", 219, 254, KEY_BLUE], ["switch-right", "#right", 289, 254, KEY_BLUE],
	["announce", "Ansage", 360, 254, KEY_GREEN], ["announce", "#stop", 431, 254, KEY_GREEN], ["up", "#rise", 501, 254, KEY_GREEN],
	["N", "Nacht\nN", 78, 327, KEY_PLUM], ["", "#ring", 149, 327, KEY_BLUE], ["", "#star", 219, 327, KEY_BLUE], ["", "#square", 289, 327, KEY_BLUE], ["route", "Route", 360, 327, KEY_GREEN], ["", "#nostop", 431, 327, KEY_GREEN], ["down", "#fall", 501, 327, KEY_GREEN],
	["1", "Linie\n1", 571, 116, KEY_GREY], ["2", "Kurs\n2", 641, 116, KEY_GREY], ["3", "Ziel\n3", 711, 116, KEY_GREY], ["4", "Zone\n4", 571, 187, KEY_GREY], ["5", "Zeit\n5", 641, 187, KEY_GREY], ["6", "Datum\n6", 711, 187, KEY_GREY],
	["7", "Tarif\n7", 571, 254, KEY_GREY], ["8", "Test\n8", 641, 254, KEY_GREY], ["9", "Typ\n9", 711, 254, KEY_GREY], ["clear", "Löschen", 571, 327, KEY_BLUE], ["0", "Hand\n0", 641, 327, KEY_GREY], ["ok", "Ein-\ngabe", 711, 327, KEY_BLUE]]

var _spots: Array = []      # [Rect2 im Maß von BASE, Taste]
var _held := ""


func _pressed(at: Vector2) -> void:
	var spot := at * BASE.x / size.x
	for entry: Array in _spots:
		if (entry[0] as Rect2).has_point(spot):
			_held = entry[1]
			if entry[1].begins_with("switch-"):
				side_requested.emit(StringName(entry[1].trim_prefix("switch-")))
			else:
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
	if classic:
		_classic()
		return
	for i in BUTTONS.size():
		if tiles:
			_round(TILE_BUTTONS[i][0], BUTTONS[i][1], TILE_BUTTONS[i][1])
		else:
			_round(BUTTONS[i][0], BUTTONS[i][1])
	if ibis == null or ibis.state == TvIbis.OFF:
		draw_rect(SCREEN, Color("08090c"))
		return
	draw_rect(SCREEN, SLATE if tiles else BLUE)
	match ibis.state:
		TvIbis.LOGIN:
			_login()
		TvIbis.ROUTE:
			_route()
		TvIbis.RUN:
			if tiles:
				_run_tiles()
			else:
				_run()
	if ibis.note != "":
		var bar := Rect2(SCREEN.position.x, 172, SCREEN.size.x, 40)
		draw_rect(bar, BAD)
		text(bar.get_center(), ibis.note, 23, WHITE)


func _classic() -> void:
	var on := ibis != null and ibis.state != TvIbis.OFF
	draw_rect(Rect2(20, 52, 760, 348), Color("0b0c0d"))
	plate(Rect2(38, 70, 720, 312), Color("25272a"), Color("3c3e42"), 6.0, 2.0)
	plate(Rect2(44, 76, 488, 142), Color("6d7177"), Color("85898f"), 3.0, 2.0)
	draw_rect(LCD.grow(5), Color("1a1c12"))
	draw_rect(LCD, GLASS if on else Color("3a4016"))
	for i in 5:
		text(Vector2(112 + i * 86, 201), ["LINIE", "KURS", "ROUTE", "ZIEL", "ZEIT"][i], 12, Color("dfe2e6"))
	for key: Array in PAD:
		var area := Rect2(key[2] - 31, key[3] - 30, 62, 60)
		var fill: Color = key[4]
		plate(area, fill.lightened(0.25) if _held != "" and _held == key[0] else fill, fill.darkened(0.45), 5.0, 2.5)
		draw_line(area.position + Vector2(6, 4), area.position + Vector2(56, 4), Color(1, 1, 1, 0.20), 2.0)
		var words: PackedStringArray = key[1].split("\n")
		if words[0].begins_with("#"):
			_sign(words[0].trim_prefix("#"), area.get_center())
		elif words.size() == 1:
			text(area.get_center(), words[0], 15, WHITE)
		elif words[1].length() == 1:
			text(area.get_center() - Vector2(0, 16), words[0], 14, Color("e4e6e9"))
			text(area.get_center() + Vector2(0, 10), words[1], 27, WHITE)
		else:
			text(area.get_center() - Vector2(0, 9), words[0], 16, WHITE)
			text(area.get_center() + Vector2(0, 9), words[1], 16, WHITE)
		if on and key[0] != "":
			_spots.append([area.grow(4), key[0]])
	if not on:
		return
	var lines := _classic_lines()
	for i in 2:
		_dots(LCD.position + Vector2(5, 6 + i * 33), lines[i])
	if ibis.state == TvIbis.ROUTE:       # Antippen wählt die gezeigte Route
		_spots.append([LCD, "row:%d" % (ibis.choice - ibis.first_row())])


## Zwei Zeilen zu 20 Zeichen.
func _classic_lines() -> PackedStringArray:
	if ibis.note != "":
		var words := ibis.note.split(" ")
		var first := ""
		while not words.is_empty() and (first + " " + words[0]).strip_edges().length() <= LETTERS:
			first = (first + " " + words[0]).strip_edges()
			words.remove_at(0)
		return [first, " ".join(words)]
	match ibis.state:
		TvIbis.LOGIN:
			return [_ends("Anmeldung", ibis.clock), "Linie:%s Kurs:%s" % [(ibis.line + ("_" if ibis.field == 0 else "")).rpad(4), ibis.course + ("_" if ibis.field == 1 else "")]]
		TvIbis.ROUTE:
			if ibis.routes.is_empty():
				return ["Linie %s" % ibis.line, "keine Route"]
			var entry: Array = ibis.routes[ibis.choice]
			return [_ends("Linie %s" % ibis.line, "Route %d/%d" % [ibis.choice + 1, ibis.routes.size()]), ("" if entry[1] else "* ") + entry[0].destination]
	var late := roundi(ibis.delay_s / 60.0)
	var next := ["Fahrt beendet", -1, false]
	var ahead := ibis.stops.filter(func(stop: Array) -> bool: return not stop[2])
	if not ahead.is_empty():
		next = ahead[clampi(ibis.scroll - (ibis.stops.size() - ahead.size()), 0, ahead.size() - 1)]
	return [_ends("%s %s" % [ibis.line, ibis.destination], "" if not ibis.scheduled else "%+d" % late if late != 0 else "±0"), _ends(next[0], _hm(next[1]) if next[1] >= 0 else "")]


static func _ends(left: String, right: String) -> String:
	var room := LETTERS - right.length() - int(right != "")
	return left.left(room).rpad(room) + (" " + right if right != "" else "")


func _dots(at: Vector2, line: String) -> void:
	var pitch := Vector2(3.24, 4.1)
	for i in mini(line.length(), LETTERS):
		var columns := DotFont.columns(line[i])
		for x in DotFont.WIDE:
			for y in DotFont.HIGH:
				if columns[x] >> y & 1:
					draw_rect(Rect2(at + Vector2(i * 6 + x, y) * pitch, pitch - Vector2(0.4, 0.5)), INK)


## Zeichen auf den Tasten des klassischen Geräts.
func _sign(name: String, at: Vector2) -> void:
	match name:
		"left", "right":
			var s := -1.0 if name == "left" else 1.0
			draw_polyline([at + Vector2(s * -2, -13), at + Vector2(s * 14, 0), at + Vector2(s * -2, 13)], WHITE, 3.0, true)
			draw_line(at + Vector2(s * -14, -13), at + Vector2(s * -14, 13), WHITE, 3.0)
		"up":
			draw_polyline([at + Vector2(-13, 3), at + Vector2(0, -13), at + Vector2(13, 3)], WHITE, 3.0, true)
			draw_line(at + Vector2(0, -10), at + Vector2(0, 14), WHITE, 3.0)
		"rise":
			draw_polyline([at + Vector2(-12, 9), at + Vector2(12, 9), at + Vector2(0, -11), at + Vector2(-12, 9)], WHITE, 3.0, true)
		"fall":
			draw_polyline([at + Vector2(-12, -9), at + Vector2(12, -9), at + Vector2(0, 11), at + Vector2(-12, -9)], WHITE, 3.0, true)
		"stop", "nostop":
			draw_arc(at, 17.0, 0.0, TAU, 28, WHITE, 2.5, true)
			text(at, "H", 20, WHITE)
			if name == "nostop":
				draw_line(at + Vector2(-15, 15), at + Vector2(15, -15), WHITE, 2.5)
		"ring":
			draw_arc(at, 12.0, 0.0, TAU, 24, WHITE, 3.0, true)
		"star":
			for i in 3:
				var way := Vector2.from_angle(PI * i / 3.0) * 12.0
				draw_line(at - way, at + way, WHITE, 3.0, true)
		"square":
			draw_rect(Rect2(at - Vector2(11, 11), Vector2(22, 22)), WHITE, false, 3.0)


func _round(key: String, y: float, fill := Color("c9ccd2")) -> void:
	var at := Vector2(731, y)
	var down := _held == key
	draw_circle(at, 33, Color("33353b"), true, -1.0, true)
	draw_circle(at, 28, fill if not down else fill.darkened(0.3), true, -1.0, true)
	var ink := Color("1b1c20") if fill.get_luminance() > 0.5 else WHITE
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


func _tile_key(area: Rect2, title: String, key: String, points := 22.0) -> void:
	plate(area, SLATE_DEEP.lightened(0.25) if _held == key else SLATE_DEEP, Color(PALE, 0.35), 6.0, 1.5)
	text(area.get_center(), title, points, WHITE)
	_spots.append([area, key])


## Fahrtseite des 48T: oben Kurs, nächster Halt und Verspätung, darunter die folgenden Halte, unten die Pfeile.
func _run_tiles() -> void:
	var late := ibis.delay_s
	@warning_ignore("integer_division")
	var state := "frei" if not ibis.scheduled else "%s%d:%02d" % ["+" if late > 0 else "−" if late < 0 else "±", absi(late) / 60, absi(late) % 60]
	var tint := TILE if not ibis.scheduled or late >= -30 and late <= 60 else LATE if late > -60 and late <= 180 else BAD
	draw_rect(Rect2(30, 30, 138, 98), TILE)
	fitted(Vector2(99, 54), "Kurs %02d" % ibis.course.to_int(), 24, 126, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	for i in 3:
		draw_circle(Vector2(64 + i * 35, 98), 14.0, WHITE, true, -1.0, true)
	draw_rect(Rect2(520, 30, 138, 98), tint)
	fitted(Vector2(589, 54), "Linie %s" % ibis.line, 24, 126, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	fitted(Vector2(589, 98), state, 34, 126, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var ahead: Array = []
	for i in range(ibis.scroll, ibis.stops.size()):
		if not ibis.stops[i][2]:
			ahead.append(ibis.stops[i])
	draw_rect(Rect2(174, 30, 340, 98), Color("6f8fc4"))
	if not ahead.is_empty():
		fitted(Vector2(344, 62), ahead[0][0], 30, 326, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		if ahead[0][1] >= 0:
			text(Vector2(344, 104), _hm(ahead[0][1]), 30, Color("d5f1ff"))
	else:
		fitted(Vector2(344, 78), ibis.destination, 30, 326, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	for row in mini(ahead.size() - 1, 4):
		var stop: Array = ahead[row + 1]
		var y := 162.0 + row * 52.0
		draw_line(Vector2(42, y + 25), Vector2(646, y + 25), Color(PALE, 0.25), 1.5)
		draw_circle(Vector2(60, y), 10.0, WHITE, true, -1.0, true)
		fitted(Vector2(92, y), stop[0], 27, 430, WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		if stop[1] >= 0:
			text(Vector2(640, y), _hm(stop[1]), 27, CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	_tile_key(Rect2(32, 366, 84, 52), "◀", "up", 28)
	_tile_key(Rect2(122, 366, 148, 52), "Ansage", "announce")
	_tile_key(Rect2(276, 366, 136, 52), "Route", "route")
	_tile_key(Rect2(418, 366, 148, 52), "Abmelden", "sign_off")
	_tile_key(Rect2(572, 366, 84, 52), "▶", "down", 28)

