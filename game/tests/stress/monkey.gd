extends Node
## Bedient die ganze App zufällig, aber wiederholbar: gleicher Startwert, weitgehend gleiche Folge. Sie tippt, zieht, wechselt Modi und Wagen, bricht
## Ladevorgänge ab, schickt die App in den Hintergrund und dreht das Fenster.
##
## Jede Fehlermeldung zählt als Absturzgefahr: Im fertigen Bau prüft Godot vieles nicht mehr, was hier nur eine Meldung ist.

signal done(result: Dictionary)

## Knöpfe, die nach draußen führen, etwas laden oder löschen.
const HANDS_OFF := ["Entfernen", "Wirklich entfernen", "Jetzt installieren", "Seite im Browser", "Was ist neu", "Laden", "Auswahl laden", "Stadtdatei", "Neu starten",
	"Tramverse schließen", "Liste neu laden", "Jetzt nach Updates", "Noch einmal", "Erneut versuchen", "Hier fahren"]
const KEYS := [KEY_W, KEY_S, KEY_A, KEY_D, KEY_X, KEY_T, KEY_G, KEY_R, KEY_F, KEY_P, KEY_C, KEY_Q, KEY_B, KEY_J, KEY_V, KEY_O, KEY_E, KEY_K, KEY_M, KEY_N, KEY_H, KEY_L,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_0, KEY_9, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SPACE, KEY_BACKSPACE, KEY_ENTER, KEY_ESCAPE, KEY_DELETE, KEY_PAGEUP, KEY_PAGEDOWN]
const SIZES: Array[Vector2i] = [Vector2i(1600, 720), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(2400, 1080), Vector2i(720, 1600), Vector2i(640, 360), Vector2i(2576, 1159)]


class Ear extends Logger:
	var heard: Array[Dictionary] = []
	var doing := ""
	var _lock := Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, traces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var where := "%s:%d" % [file, line]
		var chain := ""
		for trace in traces:
			for i in mini(trace.get_frame_count(), 5):
				chain += " < %s:%d %s" % [trace.get_frame_file(i).get_file(), trace.get_frame_line(i), trace.get_frame_function(i)]
		_lock.lock()
		for known in heard:
			if known.where == where and known.chain == chain:
				known.count += 1
				_lock.unlock()
				return
		heard.append({"where": where, "text": rationale if rationale != "" else code, "chain": chain, "doing": doing, "count": 1})
		_lock.unlock()


var app: Node3D
var ear := Ear.new()
var dice := RandomNumberGenerator.new()
var seconds := 120.0
var counts := {}
var modes := {}
var _fingers := {}
var _began := 0
var _last: PackedStringArray = []
var _sheet: FileAccess
var _running := false


func begin(p_app: Node3D, seed_value: int, p_seconds: float, sheet := "user://affe.log") -> void:
	app = p_app
	dice.seed = seed_value
	seconds = p_seconds
	_sheet = FileAccess.open(sheet, FileAccess.WRITE)
	OS.add_logger(ear)
	_began = Time.get_ticks_msec()
	_running = true


func _tell(what: String) -> void:
	_last.append(what)
	if _last.size() > 60:
		_last.remove_at(0)
	ear.doing = " | ".join(_last.slice(-6))
	counts[what.get_slice(" ", 0)] = counts.get(what.get_slice(" ", 0), 0) + 1
	if _sheet:            # nach einem harten Absturz steht hier, was zuletzt geschah
		_sheet.store_line(what)
		_sheet.flush()


func _process(_delta: float) -> void:
	if not _running:
		return
	if Time.get_ticks_msec() - _began > seconds * 1000.0:
		_running = false
		_lift_all()
		_finish()
		return
	if app._current and app._current.player >= 0 and app.driving:
		var state: TvVehicleState = app._current.vehicles[app._current.player]
		if not is_finite(state.speed_mps) or not is_finite(state.travelled_m) or not app.systems.rendering._cameras.camera.global_position.is_finite():
			push_error("Unendliche oder fehlende Zahl im Wagen oder in der Kamera")
			_running = false
			_finish()
			return
	for i in dice.randi_range(0, 3):
		_act()


func _finish() -> void:
	OS.remove_logger(ear)
	done.emit({"counts": counts, "modes": modes, "errors": ear.heard, "last": _last})


func _act() -> void:
	var roll := dice.randf()
	if roll < 0.004:
		_background()
	elif roll < 0.006:
		var size := SIZES[dice.randi() % SIZES.size()]
		_tell("fenster %s" % size)
		get_window().size = size
	elif roll < 0.0075:
		var pause := dice.randi_range(80, 900)
		_tell("haenger %d" % pause)
		OS.delay_msec(pause)
	elif roll < 0.011 or app.menu.visible and roll < 0.022:
		_start_any()
	elif app.menu.visible:
		_menu()
	else:
		_drive()


func _background() -> void:
	_tell("hintergrund")
	for what: int in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		get_tree().root.propagate_notification(what)
	if dice.randf() < 0.3:
		get_tree().root.propagate_notification(NOTIFICATION_OS_MEMORY_WARNING)
	for what: int in [NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		get_tree().root.propagate_notification(what)


## Irgendeine Fahrt, auch mitten im Laden der vorigen.
func _start_any() -> void:
	var menu: TvMenu = app.menu
	if menu.timetable == null or menu.day == "":
		return
	var courses: Array = menu.timetable.free_courses()
	var session := {}
	match dice.randi() % 6:
		0, 1:
			if courses.is_empty():
				return
			session = menu.free_session(String(courses[dice.randi() % courses.size()]), &"free" if dice.randf() < 0.8 else &"depot")
			var cars: Array = menu.shifts.pool
			if not cars.is_empty():
				session.vehicle = cars[dice.randi() % cars.size()][0]
		2, 3:
			var trips := menu.timetable.trips()
			if trips.is_empty():
				return
			session = menu.trip_session(trips[dice.randi() % trips.size()], menu.day, &"timetable")
		4:
			session = {"mode": &"explore", "course": "", "date": menu.day, "second": dice.randi_range(0, 90000)}
		5:
			var pages: TvShiftPages = menu.shifts
			pages.show_choice()
			pages.new_shift()
			if pages.shift == null:
				return
			session = pages.hall_session() if dice.randf() < 0.6 else pages.trip_session()
	if dice.randf() < 0.3:
		session.second = dice.randi_range(0, 100000)
	modes[String(session.mode)] = modes.get(String(session.mode), 0) + 1
	_tell("start %s %s" % [session.mode, session.get("vehicle", "")])
	app.settings.weather = TvSettings.WEATHERS[dice.randi() % TvSettings.WEATHERS.size()]
	app.settings.passengers = dice.randi_range(0, 2)
	app.settings.traffic = dice.randf() < 0.5
	app.start(session)


func _allowed(button: BaseButton) -> bool:
	if not button.is_visible_in_tree() or button.disabled or button.is_queued_for_deletion():
		return false
	var text: String = button.text if button is Button else ""
	return not HANDS_OFF.any(func(begin: String) -> bool: return text.begins_with(begin))


func _menu() -> void:
	if dice.randf() < 0.04 and (app.menu._inner or app.menu._paused):
		_tell("zurueck")
		get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
		return
	if dice.randf() > 0.25:          # Seiten brauchen ein paar Bilder, bis sie stehen
		return
	var buttons: Array = app.menu.find_children("*", "BaseButton", true, false).filter(_allowed)
	var sliders: Array = app.menu.find_children("*", "Slider", true, false).filter(func(s: Slider) -> bool: return s.is_visible_in_tree())
	if not sliders.is_empty() and dice.randf() < 0.2:
		var slider: Slider = sliders[dice.randi() % sliders.size()]
		_tell("regler %s" % slider.name)
		slider.value = lerpf(slider.min_value, slider.max_value, dice.randf())
		return
	if buttons.is_empty():
		return
	var button: BaseButton = buttons[dice.randi() % buttons.size()]
	_tell("knopf %s" % (button.text.replace("\n", " / ") if button is Button else String(button.name)))
	if button is OptionButton:
		var choice: OptionButton = button
		if choice.item_count > 0:
			choice.select(dice.randi() % choice.item_count)
			choice.item_selected.emit(choice.selected)
	elif dice.randf() < 0.5:         # echter Tipp auf die Bildschirmstelle
		var at := button.get_global_rect().get_center()
		_press(9, at, true)
		_press(9, at, false)
	else:
		if button.toggle_mode:
			button.button_pressed = not button.button_pressed
		button.pressed.emit()


func _press(finger: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = get_tree().root.get_final_transform() * at
	event.pressed = down
	Input.parse_input_event(event)
	# Godot macht aus dem ersten Finger auch Mausklicks, Knöpfe hören auf die Maus
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = down
	click.position = event.position
	click.global_position = event.position
	Input.parse_input_event(click)


func _lift_all() -> void:
	for finger: int in _fingers.keys():
		_press(finger, _fingers[finger], false)
	_fingers.clear()


func _drive() -> void:
	var screen := Vector2(get_window().size)
	var roll := dice.randf()
	if roll < 0.34:
		var finger := dice.randi_range(0, 3)
		var at := Vector2(dice.randf() * screen.x, dice.randf() * screen.y)
		if app._cab and dice.randf() < 0.75:
			var items: Array = app._cab._items.filter(func(i: Object) -> bool: return i.widget != null and i.widget.is_visible_in_tree())
			if not items.is_empty():
				var item: Object = items[dice.randi() % items.size()]
				var box: Rect2 = item.widget.get_global_rect()
				at = box.position + box.size * Vector2(dice.randf(), dice.randf())
		_tell("tipp %d" % finger)
		_press(finger, at, true)
		_fingers[finger] = at
	elif roll < 0.55:
		if _fingers.is_empty():
			return
		var finger: int = _fingers.keys()[dice.randi() % _fingers.size()]
		var event := InputEventScreenDrag.new()
		event.index = finger
		event.relative = Vector2(dice.randfn(0.0, 90.0), dice.randfn(0.0, 90.0))
		_fingers[finger] += event.relative
		event.position = _fingers[finger]
		Input.parse_input_event(event)
		_tell("zug %d" % finger)
	elif roll < 0.72:
		if not _fingers.is_empty():
			var finger: int = _fingers.keys()[dice.randi() % _fingers.size()]
			# Manchmal geht das Loslassen verloren, etwa wenn ein Anruf kommt
			if dice.randf() < 0.95:
				_press(finger, _fingers[finger], false)
			_fingers.erase(finger)
	elif roll < 0.84:
		var event := InputEventKey.new()
		event.physical_keycode = KEYS[dice.randi() % KEYS.size()]
		event.keycode = event.physical_keycode
		event.pressed = dice.randf() < 0.6
		event.echo = event.pressed and dice.randf() < 0.1
		_tell("taste %s" % OS.get_keycode_string(event.physical_keycode))
		Input.parse_input_event(event)
	elif roll < 0.92 and app._cab:
		var item: Object = app._cab._items[dice.randi() % app._cab._items.size()]
		_tell("hebel %s" % item.function)
		if dice.randf() < 0.5 or item.widget == null:
			app._cab.operate(item.function)
		else:
			var value := dice.randf_range(-1.0, 1.0) if item.function in [&"drive-brake", &"reverser"] else float(dice.randi_range(0, 1))
			item.widget.value = value
			item.widget.value_changed.emit(value)
	elif roll < 0.95:
		var buttons: Array = app.find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool: return _allowed(b) and not app.menu.is_ancestor_of(b))
		if not buttons.is_empty():
			var button: BaseButton = buttons[dice.randi() % buttons.size()]
			_tell("feld %s" % (button.text.left(40) if button is Button else String(button.name)))
			if button.toggle_mode:
				button.button_pressed = not button.button_pressed
			button.pressed.emit()
	elif roll < 0.965:
		_tell("ansicht")
		app.next_view()
	elif roll < 0.975:
		_tell("pause")
		app.pause()
	elif roll < 0.980:
		_tell("ende")
		app._to_start()
	elif roll < 0.990:
		_tell("sprung")       # weit voraus, sonst bleibt der Affe am ersten Halt
		for i in dice.randi_range(60, 1200):
			app._physics_process(1.0 / 60.0)
	else:
		var action: Array = [[&"couple", 0], [&"change_car", 0], [&"walk", 0], [&"leave_stop", 0], [&"bypass", dice.randi_range(0, 3)]][dice.randi() % 5]
		_tell("handlung %s" % action[0])
		app._act(action[0], action[1])
