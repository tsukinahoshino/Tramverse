extends RefCounted
## Fahrgastmonitor im 48T nach einem Foto aus Brandenburg: Linie, die nächsten Halte mit Fahrzeit, Endhalt und „Stopp“. Werbung und
## Zeichen des Betriebs aus dem Foto fehlen, an ihrer Stelle steht die Uhrzeit. Ort im Wagen ist angenommen, „Stopp“ leuchtet ab
## 220 m vor dem Halt, einen Haltewunsch rechnet die App nicht.

## So beginnt im Fahrplan die Kennung einer freien Fahrt, danach folgt der Fahrweg.
const FREE := "frei/"
const SIZE := Vector2i(1280, 360)
const WIDE_M := 1.06
const HIGH_M := WIDE_M * SIZE.y / SIZE.x
const HEIGHT_M := 2.28
const STOPP_M := 220.0
## Wagenkasten -> Anteil seiner Länge ab vorn.
const SPOTS := {0: 0.54, 2: 0.5}

var _city: TvCityPackage
var _others := {}                 # Halt -> Liniennummern
var _trips := {}                  # Fahrt -> {"stops": [[Halt, Name, Sekunde]], "line": String}
var _nodes: Array[Node3D] = []
var _viewport: SubViewport
var _board: Board
var _tram: Object


func setup(city: TvCityPackage) -> void:
	_city = city
	_others.clear()
	_trips.clear()
	for row in city.rows("SELECT DISTINCT p.stop_id, l.number FROM pattern_platform pp JOIN platform p ON p.id = pp.platform_id JOIN pattern t ON t.id = pp.pattern_id JOIN line l ON l.id = t.line_id ORDER BY length(l.number), l.number"):
		_others.get_or_add(row.stop_id, PackedStringArray()).append(row.number)


## tram: der eigene Wagen mit bodies und profile, oder null.
func follow(tram: Object, state: TvVehicleState, guidance: TvGuidance, service_second: float) -> void:
	if tram != _tram:
		_mount(tram)
	if _board == null or not is_instance_valid(_board):
		return
	var powered := state != null and state.battery_v > 0.0
	var view: Dictionary = {}
	if powered and guidance and guidance.trip_id != &"":
		var trip := _trip(guidance.trip_id)
		var at := clampi(guidance.call_index, 0, maxi(trip.stops.size() - 1, 0))
		view = {"line": trip.line, "rows": rows(trip.stops, at, _others, trip.line),
			"stopp": not guidance.at_stop and guidance.stop_m > 0.0 and guidance.stop_m < STOPP_M}
	if powered:
		@warning_ignore("integer_division")
		view["clock"] = "%02d:%02d" % [int(service_second) / 3600 % 24, int(service_second) / 60 % 60]
	if view != _board.view:
		_board.view = view
		_board.queue_redraw()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Zeilen der Anzeige: der nächste Halt, die zwei danach und der Endhalt. Je Zeile [Name, Minuten ab der ersten Zeile oder -1, Umstieg].
static func rows(stops: Array, at: int, others: Dictionary, line: String) -> Array:
	var picked: Array[int] = []
	for i in [at, at + 1, at + 2, stops.size() - 1]:
		if i >= 0 and i < stops.size() and not picked.has(i):
			picked.append(i)
	var out := []
	for i in picked:
		var minutes := -1
		if i != at and stops[i][2] >= 0 and stops[at][2] >= 0:
			minutes = maxi(roundi((stops[i][2] - stops[at][2]) / 60.0), 0)
		var change := Array(others.get(stops[i][0], PackedStringArray())).filter(func(number: String) -> bool: return number != line)
		out.append([stops[i][1], minutes, PackedStringArray(change)])
	return out


func _trip(trip_id: StringName) -> Dictionary:
	if _trips.has(trip_id):
		return _trips[trip_id]
	var id := String(trip_id)
	var pattern := id.trim_prefix(FREE)
	var times := []
	for row in _city.rows("SELECT pattern_id FROM trip WHERE id = ?", [id]):
		pattern = row.pattern_id
		times = _city.rows("SELECT arrival_s FROM call WHERE trip_id = ? ORDER BY seq", [id])
	var made := {"stops": [], "line": ""}
	for row in _city.rows("SELECT l.number FROM pattern p JOIN line l ON l.id = p.line_id WHERE p.id = ?", [pattern]):
		made.line = row.number
	var stops := _city.rows("SELECT s.id, s.name FROM pattern_platform pp JOIN platform p ON p.id = pp.platform_id JOIN stop s ON s.id = p.stop_id WHERE pp.pattern_id = ? ORDER BY pp.seq", [pattern])
	for i in stops.size():
		made.stops.append([stops[i].id, stops[i].name, times[i].arrival_s if i < times.size() else -1])
	_trips[trip_id] = made
	return made


func _mount(tram: Object) -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.queue_free()
	_nodes.clear()
	_board = null
	_viewport = null
	_tram = tram
	if tram == null or tram.profile.get("id", "") != "vh-skoda-48t":
		return
	for body: int in SPOTS:
		if body >= tram.bodies.size():
			continue
		var holder := Node3D.new()
		holder.name = "Fahrgastmonitor"
		holder.position = Vector3(0, HEIGHT_M, tram.profile.bodies[body].length_m.value * SPOTS[body])
		tram.bodies[body].add_child(holder)
		_nodes.append(holder)
		if _viewport == null:
			_viewport = SubViewport.new()
			_viewport.size = SIZE
			_viewport.disable_3d = true
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			_board = Board.new()
			_board.size = Vector2(SIZE)
			_viewport.add_child(_board)
			holder.add_child(_viewport)
		_build(holder)


func _build(holder: Node3D) -> void:
	var case := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(WIDE_M + 0.10, HIGH_M + 0.09, 0.07)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.02, 0.02, 0.022)
	black.roughness = 0.2
	box.material = black
	case.mesh = box
	holder.add_child(case)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_texture = _viewport.get_texture()
	lit.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for turn: float in [0.0, PI]:
		var face := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(WIDE_M, HIGH_M)
		quad.material = lit
		face.mesh = quad
		face.transform = Transform3D(Basis(Vector3.UP, turn), Vector3(0, 0, 0.037 if turn == 0.0 else -0.037))
		holder.add_child(face)


class Board extends Control:
	const GREEN := Color("00a651")
	const PAPER := Color("f2f2f2")
	const INK := Color("1c2233")
	const YELLOW := Color("f5b912")
	const RED := Color("e23b3b")
	const GREY := Color("55585e")
	var view := {}

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
		if view.is_empty():
			return
		draw_rect(Rect2(0, 0, 860, 360), GREEN)
		draw_rect(Rect2(860, 0, 420, 360), INK)
		_write(Vector2(1070, 215), view.get("clock", ""), 110, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		if not view.has("rows"):
			return
		var list: Array = view.rows
		draw_rect(Rect2(0, 88, 815, 182), PAPER)
		draw_rect(Rect2(0, 0, 135, 88), Color(0.82, 0.86, 0.82))
		draw_rect(Rect2(20, 8, 95, 72), YELLOW)
		_write(Vector2(67, 66), view.line, 60, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		var last := list.size() - 1
		var heights: Array[float] = [52.0, 138.0, 222.0, 324.0]
		var places: Array[float] = []
		for i in list.size():
			places.append(heights[3] if i == last and i > 0 else heights[i])
		draw_line(Vector2(160, places[0]), Vector2(160, places[last]), GREY, 14.0)
		for i in list.size():
			var y := places[i]
			var on_paper := y > 88.0 and y < 270.0
			var ink := INK if on_paper else Color.WHITE
			draw_circle(Vector2(160, y - 4), 15.0, Color.WHITE)
			draw_circle(Vector2(160, y - 4), 11.0, Color("a58a3a"))
			_write(Vector2(160, y + 3), "H", 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
			if list[i][1] >= 0:
				_write(Vector2(126, y + 8), "%d'" % list[i][1], 32, ink, HORIZONTAL_ALIGNMENT_RIGHT)
			_write(Vector2(212, y + 10), list[i][0], 46, ink, HORIZONTAL_ALIGNMENT_LEFT, 470)
			var change: PackedStringArray = list[i][2]
			if not change.is_empty() and i < last:
				draw_rect(Rect2(212, y + 20, 62, 26), RED)
				_write(Vector2(243, y + 41), "Tram", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
				for k in mini(change.size(), 6):
					draw_rect(Rect2(282 + 46 * k, y + 20, 40, 26), Color("0b6b45"))
					_write(Vector2(302 + 46 * k, y + 41), change[k], 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		if view.stopp:
			draw_rect(Rect2(690, 16, 140, 64), RED)
			_write(Vector2(760, 62), "Stopp", 40, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		draw_colored_polygon(PackedVector2Array([Vector2(700, 312), Vector2(720, 312), Vector2(744, 292), Vector2(744, 348), Vector2(720, 330), Vector2(700, 330)]), Color.BLACK)
		for r: float in [16.0, 30.0, 44.0]:
			draw_arc(Vector2(744, 320), r, -0.8, 0.8, 16, Color.BLACK, 6.0)

	func _write(at: Vector2, text: String, size_px: int, color: Color, align: HorizontalAlignment, room := 0.0) -> void:
		var font := ThemeDB.fallback_font
		var px := size_px
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if room > 0.0 and wide > room:
			px = floori(px * room / wide)
			wide = room
		var x := at.x - (wide if align == HORIZONTAL_ALIGNMENT_RIGHT else wide / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else 0.0)
		draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
