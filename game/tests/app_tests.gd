extends SceneTree
## Startet die ganze App ohne Fenster und bedient sie: Paket einbinden, losfahren, fahren, klingeln, Weiche, Kamera, Pause, Neustart, Startmenü.
##
## godot --headless --path game --script res://tests/app_tests.gd

const COURSE := "frei/pt-ring-uhrzeigersinn"

var _checks := 0
var _failures := 0
var _app: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FEHLER  ", text)


func _wait(until: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while not until.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _state() -> TvVehicleState:
	return _app._current.vehicles[_app._current.player]


func _touch(index: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	root.push_input(event)


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = to
	event.relative = to - from
	root.push_input(event)


func _middle(id: String) -> Vector2:
	return (_app._cab._root.find_child(id, true, false) as Control).get_global_rect().get_center()


func _run() -> void:
	root.size = Vector2i(1600, 720)
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	_check(await _wait(func() -> bool: return _app._city != null and _app.menu.courses.size() == 2, 30.0), "Paket wird geprüft und eingebunden, zwei Fahrwege stehen bereit")
	_app.settings.auto_switches = false
	_app.settings.rail = &"dry"
	_app.start(COURSE)
	_check(await _wait(func() -> bool: return _app.driving, 30.0), "Die Fahrt beginnt, wenn die Kacheln geladen sind")
	_check(_app.systems.map.is_ready() and _app._world.get_child_count() > 20, "Stadt und Fahrzeug stehen in der Szene")
	_check(_app.view == &"cab" and _app._cab.is_inside_tree(), "Die Kamera sitzt im Fahrerstand")
	_check(_state().speed_mps == 0.0 and _app._current.guidance.at_stop, "Das Fahrzeug steht am Halteplatz")

	# Hebel nach oben, dabei mit dem zweiten Finger klingeln.
	var lever := _middle("fahrbremshebel")
	_touch(0, lever, true)
	_drag(0, lever, lever - Vector2(0, 140))
	_touch(1, _middle("glocke"), true)
	_check(await _wait(func() -> bool: return _state().bell, 2.0), "Die Klingel kommt in der Simulation an")
	_touch(1, _middle("glocke"), false)
	_check(await _wait(func() -> bool: return _state().speed_mps > 2.0, 8.0), "Das Fahrzeug fährt los")
	_check(await _wait(func() -> bool: return not _state().bell, 2.0), "Loslassen beendet das Klingeln")

	# Weiche von Hand: Die nächste Weiche liegt nach dem Fahrweg richtig, also einmal umstellen und zurück.
	var view: TvSwitchView = _app._current.guidance.switch_ahead
	_check(view != null and view.sides.size() == 2, "Vor dem Hauptbahnhof liegt eine Weiche voraus")
	if view and view.settable:
		var before := view.side
		var other: StringName = view.sides[0] if view.sides[1] == before else view.sides[1]
		var panel: Control = _app._cab._panel
		var cell: Rect2 = panel._cells()[panel.ALL.find(other)]
		var at := panel.global_position + cell.get_center()
		_touch(2, at, true)
		_touch(2, at, false)
		_check(await _wait(func() -> bool: return _app._current.switch_sides[view.switch_id] == other, 2.0), "Antippen stellt die Weiche um")
		await create_timer(0.3).timeout
		at = panel.global_position + (panel._cells()[panel.ALL.find(before)] as Rect2).get_center()
		_touch(2, at, true)
		_touch(2, at, false)
		_check(await _wait(func() -> bool: return _app._current.switch_sides[view.switch_id] == before, 2.0), "und wieder zurück")

	# Hebel nach unten bis zum Stand.
	_drag(0, lever - Vector2(0, 140), lever + Vector2(0, 170))
	_check(await _wait(func() -> bool: return _state().speed_mps == 0.0, 12.0), "Nach unten ziehen bremst bis zum Stand")
	_touch(0, lever + Vector2(0, 170), false)
	_check(_state().stop_brake, "Im Stand hält die Haltestellenbremse")

	for i in 4:
		_app.next_view()
		await process_frame
		await process_frame
		_check(_app.systems.rendering._cameras.view == _app.view, "Kamera %s" % _app.view)
	_check(_app.view == &"cab", "Vier Kameras im Kreis")

	_app.pause()
	var tick: int = _app._current.tick
	_app.menu._show_board()
	await process_frame
	var board: Variant = _app.menu._center.find_child("DepartureBoard", true, false)
	for index in 4:
		board._load_city(index)
		board._start = Time.get_unix_time_from_datetime_string("2026-12-28T08:00:00")
		board._filter("Hauptbahnhof" if index == 0 or index == 3 else "Hbf")
		_check(board._rows.size() > 8, "Offline-Abfahrten für Stadt %d" % index)
		board._turn(1)
		_check(board._page == 1, "Nächste Abfahrten")
		board._shift(-1000 * 86400)
		_check(Time.get_date_string_from_unix_time(board._start) == board._city.meta.valid_from, "Gültigkeitsgrenze")
		board._filter("nicht vorhanden xyz")
		_check(board._rows.is_empty(), "Keine falschen Suchergebnisse")
	_app.menu.go_back()
	_check(paused and not _app.menu._inner, "Zurück aus Fahrplan bleibt in Pause")
	await create_timer(0.3).timeout
	_check(paused and _app.menu.visible and _app._current.tick == tick, "Pause hält die Simulation an")
	_app.settings.rail = &"snow"
	_app._apply_settings()
	_app.resume()
	_check(await _wait(func() -> bool: return _app._current.rail == &"snow" and _app._current.tick > tick, 2.0), "Weiter mit Schnee auf den Schienen")
	_app.start(COURSE)
	_check(await _wait(func() -> bool: return _app.driving and _state().travelled_m == 0.0, 30.0), "Neu beginnen setzt das Fahrzeug zurück")
	_app._to_start()
	await process_frame
	_check(not _app.driving and _app.menu.visible, "Zurück im Startmenü")
	_app.queue_free()
	await process_frame
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)
