class_name TvIbisPanel
extends Control
## Das IBIS im Spiel: großes Gerät zum Bedienen mit Maus und Zifferntasten, der Dienstzettel und das Bild für das kleine Gerät am Pult.

signal closed
## Weichentaste am klassischen Gerät: left, straight oder right.
signal side_requested(side: StringName)

const Screen := preload("res://app/ibis_screen.gd")
const KEYS := {KEY_ENTER: "ok", KEY_KP_ENTER: "ok", KEY_DELETE: "clear", KEY_PAGEUP: "up", KEY_PAGEDOWN: "down", KEY_N: "N"}
const PICTURE := Vector2i(800, 450)

var ibis: TvIbis
## Mit der Rücktaste löschen geht nur im Stand, sonst bleibt sie die Gefahrbremse.
var standing := true
var _screen := Screen.new()
var _slip := PanelContainer.new()
var _slip_text := TvLook.label("", 19, Color("2b2a26"))
var _view := SubViewport.new()
var _small := Screen.new()
var _gong := AudioStreamPlayer.new()
var _scale := 1.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.size = PICTURE
	_view.disable_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_small.size = PICTURE
	_view.add_child(_small)
	add_child(_view)
	_slip.add_theme_stylebox_override("panel", TvLook.box(Color("f3ecd2"), Color("c9bd93"), 4, 12))
	_slip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slip_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_slip.add_child(_slip_text)
	add_child(_slip)
	_screen.visible = false
	_screen.side_requested.connect(side_requested.emit)
	add_child(_screen)
	_gong.stream = _make_gong()
	_gong.volume_db = -9.0
	add_child(_gong)
	resized.connect(_arrange)


func begin(p_ibis: TvIbis) -> void:
	ibis = p_ibis
	_screen.ibis = ibis
	_small.ibis = ibis
	ibis.changed.connect(_refresh)
	ibis.announced.connect(func(_text: String) -> void: _gong.play())
	_refresh()


## Gerätebauart, siehe TvIbisScreen.classic.
func set_classic(on: bool) -> void:
	_screen.classic = on
	_small.classic = on
	if ibis:
		_refresh()


## Gerät des 48T, siehe TvIbisScreen.tiles.
func set_tiles(on: bool) -> void:
	_screen.tiles = on
	_small.tiles = on
	if ibis:
		_refresh()


func picture() -> Texture2D:
	return _view.get_texture()


func is_open() -> bool:
	return _screen.visible


func open(shown := true) -> void:
	_screen.visible = shown
	_refresh()
	if not shown:
		closed.emit()


func set_layout(scale_factor: float) -> void:
	_scale = scale_factor
	_arrange()


func _refresh() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_slip.visible = not ibis.logged_in() and ibis.state != TvIbis.OFF
	_slip_text.text = "%s\nLinie %s   Kurs %02d\nZiel %s%s" % ["Freie Fahrt, Vorschlag" if ibis.free else "Dienstzettel", ibis.own_line, ibis.own_course.to_int(), ibis.own_destination,
		"" if is_open() else "\nIBIS öffnen: Taste K oder antippen"]
	_arrange()


func _arrange() -> void:
	var u := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.5, 2.0)
	_screen.size = Screen.BASE * u * 0.84
	# In der Mitte über dem Pult: links und rechts bleiben Türen, Klingel und Fahrhebel frei.
	_screen.position = Vector2((size.x - _screen.size.x) / 2.0, size.y - _screen.size.y - 84.0 * u)
	_slip_text.add_theme_font_size_override("font_size", roundi(18.0 * u))
	_slip.reset_size()
	_slip.position = Vector2((size.x - _slip.size.x) / 2.0, (_screen.position.y - _slip.size.y - 10.0 * u)) if is_open() else Vector2(size.x - _slip.size.x - 16.0, 134.0 * u)


func _input(event: InputEvent) -> void:
	if not is_open() or not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var code: Key = event.physical_keycode
	var key := ""
	if code >= KEY_0 and code <= KEY_9:
		key = str(code - KEY_0)
	elif code >= KEY_KP_0 and code <= KEY_KP_9:
		key = str(code - KEY_KP_0)
	elif code == KEY_BACKSPACE and standing and ibis.state == TvIbis.LOGIN:
		key = "clear"
	elif code == KEY_ESCAPE or code == KEY_K:
		get_viewport().set_input_as_handled()
		open(false)
		return
	elif KEYS.has(code) and (code != KEY_N or ibis.state == TvIbis.LOGIN):
		key = KEYS[code]
	if key != "":
		get_viewport().set_input_as_handled()
		ibis.press(key)


## Zwei Töne vor der Ansage. Tonhöhen, Abstand und Ausklingen gemessen in einem 48T in Brandenburg.
static func _tone(pitch: float, t: float) -> float:
	return (0.8 * sin(TAU * pitch * t) + 0.2 * sin(TAU * pitch * 2.0 * t) * exp(-6.0 * t)) * exp(-3.6 * t) * minf(t * 300.0, 1.0)


## Zweiklang vor der Ansage, hier gerechnet.
static func _make_gong() -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	data.resize(int(rate * 1.5) * 2)
	for i in int(rate * 1.5):
		var t := float(i) / rate
		var level := _tone(556.0, t)
		if t > 0.33:
			level += _tone(441.0, t - 0.33)
		data.encode_s16(i * 2, int(clampf(level * 0.5, -1.0, 1.0) * 32000.0))
	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.mix_rate = rate
	out.data = data
	return out
