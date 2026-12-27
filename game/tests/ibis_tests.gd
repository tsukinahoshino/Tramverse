extends SceneTree
## Bordrechner: Anmeldung in freier Fahrt und nach Fahrplan, Routenwahl, Halte, Ansagen, Bedienung mit Maus und Tasten, Schichtdienst.
##
## godot --headless --path game --script res://tests/ibis_tests.gd [-- <Paket>]

var _checks := 0
var _failures := 0
var _app: Node3D
var _city := "brandenburg-havel-current"
var _said: Array[String] = []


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


## Simulation und ein Bild der App, ohne auf die Uhr zu warten.
func _ticks(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		_app._physics_process(1.0 / 60.0)
	_app._process(1.0 / 60.0)


func _begin(session: Dictionary) -> void:
	await _app.start(session)
	_check(await _wait(func() -> bool: return _app.driving, 60.0), "Fahrt beginnt: %s" % session.course)
	_app.set_physics_process(false)
	_said.clear()
	_app.ibis.announced.connect(func(text: String) -> void: _said.append(text))
	_ticks(0.2)
	await process_frame


func _touch(at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 2
	event.position = root.get_final_transform() * at
	event.pressed = pressed
	root.push_input(event)


## Tippt auf eine Taste des großen Geräts.
func _tap(key: String) -> void:
	_app._ibis_panel._screen.queue_redraw()
	await process_frame
	await process_frame
	var spot: Vector2 = _app._ibis_panel._screen.spot(key)
	_check(spot != Vector2.INF, "Taste %s ist da" % key)
	if spot == Vector2.INF:
		return
	_touch(_app._ibis_panel._screen.global_position + spot, true)
	_touch(_app._ibis_panel._screen.global_position + spot, false)


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = pressed
		root.push_input(event)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	if not OS.get_cmdline_user_args().is_empty():
		_city = OS.get_cmdline_user_args()[0]
	var saved := TvSettings.new()
	saved.load_file()
	saved.package = _city
	saved.save_file()
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	_check(await _wait(func() -> bool: return _app._city != null and _app.menu.visible and _app.menu.day != "", 40.0), "Paket ist offen")
	_app.settings.weather = &"clear"
	_app.settings.traffic = false
	_app.settings.passengers = 0
	_app.settings.auto_switches = true
	_app.settings.ibis_manual = true
	_app.settings.trouble = 0
	await _free()
	await _routes()
	await _timetable()
	await _shift()
	_app.queue_free()
	await process_frame
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


func _free() -> void:
	var courses: PackedStringArray = _app.systems.timetable.free_courses()
	var own: String = Array(courses).filter(func(id: String) -> bool: return _app.systems.timetable.trip(StringName(id)).pattern_line.is_valid_int())[0]
	await _begin(_app.menu.free_session(own))
	var ibis: TvIbis = _app.ibis
	var panel: TvIbisPanel = _app._ibis_panel
	_check(ibis.free and ibis.state == TvIbis.LOGIN and not ibis.logged_in() and panel._slip.visible, "Freie Fahrt beginnt ohne Anmeldung, der Zettel nennt einen Vorschlag")
	_check(not _app.systems.simulation._auto, "Ohne Anmeldung stellt sich keine Weiche von selbst")
	var hidden := ibis.filter(_app._current.guidance)
	_check(hidden.stop_name == "" and hidden.limit_kmh == _app._current.guidance.limit_kmh, "Ohne Anmeldung kein nächster Halt, aber das Tempo")
	_check(_app._cab.device_corners().size() == 4, "Gerät steht am Pult")
	# Das kleine Gerät antippen
	var middle := Vector3.ZERO
	for corner: Vector3 in _app._cab.device_corners():
		middle += corner / 4.0
	_check(_app._on_device(root.get_camera_3d().unproject_position(middle)) and not _app._on_device(Vector2(5, 5)), "Das Gerät am Pult lässt sich treffen")
	_key(KEY_K)
	_check(panel.is_open(), "Taste K öffnet das IBIS")
	# Falsche Linie mit der Maus, dann löschen
	await _tap("7")
	await _tap("7")
	await _tap("ok")
	_check(ibis.line == "77" and ibis.note.contains("unbekannt") and ibis.field == 0, "Linie 77 gibt es nicht")
	_key(KEY_DELETE)
	_key(KEY_BACKSPACE)
	_check(ibis.line == "" and not _app._cab._command.emergency_brake, "Löschen im Stand löst keine Gefahrbremse aus")
	for digit in ibis.own_line:
		_key((KEY_0 + digit.to_int()) as Key)
	_key(KEY_ENTER)
	_check(ibis.field == 1, "Danach ist der Kurs dran")
	await _tap("5")
	await _tap("ok")
	_check(ibis.state == TvIbis.ROUTE and ibis.routes[ibis.choice][0].trip_id == StringName(own), "Routenliste, die jetzige ist gewählt")
	await _tap("ok")
	_check(ibis.logged_in() and ibis.state == TvIbis.RUN and _app.systems.simulation._auto, "Angemeldet, Weichen folgen dem Fahrweg")
	_ticks(0.1)
	await process_frame
	_check(not panel._slip.visible and ibis.filter(_app._current.guidance).stop_name == _app._current.guidance.stop_name, "Nächster Halt erscheint, der Zettel ist weg")
	_check(ibis.stops.size() == _app._current.guidance.call_index + ibis.stops.filter(func(s: Array) -> bool: return not s[2]).size(), "Halteliste passt zum nächsten Halt")
	await _tap("announce")
	_check(_said.size() == 1 and _said[0].contains(ibis.stops.filter(func(s: Array) -> bool: return not s[2])[0][0]), "Ansage nennt den nächsten Halt: %s" % ", ".join(_said))
	# Batterie aus und an: Die Anmeldung bleibt.
	ibis.power(false)
	_check(ibis.state == TvIbis.OFF and ibis.filter(_app._current.guidance).stop_name == "", "Ohne Batterie bleibt der Bildschirm dunkel")
	ibis.power(true)
	_check(ibis.state == TvIbis.RUN, "Mit Batterie läuft er weiter")
	await _tap("sign_off")
	_check(not ibis.logged_in() and ibis.state == TvIbis.LOGIN and not _app.systems.simulation._auto, "Abgemeldet")
	_key(KEY_ESCAPE)
	_check(not panel.is_open() and not paused, "Esc schließt nur das Gerät")
	_app.settings.ibis_manual = false
	await _begin(_app.menu.free_session(own))
	_check(_app.ibis.logged_in() and not _app.hud._device.visible, "Vorkonfiguriert ist das Gerät sofort angemeldet, wie am Handy")
	_app.settings.ibis_manual = true


## Umstellen auf jede andere Route, die von hier aus geht. Danach führt der Fahrweg wirklich dorthin.
func _routes() -> void:
	var timetable: TvTimetableApi = _app.systems.timetable
	var simulation: TvSimulationApi = _app.systems.simulation
	var changed := 0
	for id in Array(timetable.free_courses()).slice(0, 3):
		await _begin(_app.menu.free_session(id))
		simulation = _app.systems.simulation
		timetable = _app.systems.timetable
		var origin := _state().front
		for other in timetable.free_courses():
			if other == id or not simulation.change_route(StringName(other), true):
				continue
			_check(simulation.change_route(StringName(other)), "%s umstellen auf %s" % [id, other])
			_ticks(0.1)
			var duty := timetable.duty(StringName(id), 40000)
			var trip := timetable.trip(StringName(other))
			_check(duty.trip_id == StringName(other) and _app._current.guidance.destination == trip.destination, "Ziel ist jetzt %s" % trip.destination)
			_check(duty.route.has(origin.segment) and trip.platform_ids.has(duty.next_platform_id), "%s führt über diese Stelle" % other)
			var kept: Dictionary = JSON.parse_string(JSON.stringify(timetable.save_state()))
			_check(timetable.load_state(kept) == OK and timetable.duty(StringName(id), 40000).trip_id == StringName(other), "Umgestellte Route bleibt im Spielstand")
			changed += 1
		_check(not simulation.change_route(&"frei/gibt-es-nicht"), "Unbekannte Route")
	print("Umgestellt: %d" % changed)
	_check(changed > 0, "Mindestens eine Route lässt sich umstellen")


func _timetable() -> void:
	var trips: Array[TvTrip] = _app.systems.timetable.trips()
	_app.systems.timetable.open_day(_app.menu.day)
	trips = _app.systems.timetable.trips()
	if trips.is_empty():
		return
	var at := trips.size() / 2
	var trip := trips[at]
	await _begin(_app.menu.trip_session(trip, _app.menu.day))
	var ibis: TvIbis = _app.ibis
	_check(not ibis.free and ibis.own_line == trip.line and ibis.own_course.is_valid_int(), "Dienstzettel: Linie %s Kurs %s" % [ibis.own_line, ibis.own_course])
	var codes := {}
	for other: TvTrip in trips:
		codes[other.course_id] = TvIbis._key(other.pattern_line, TvIbis._number(_app.systems.timetable.course_title(other.course_id)))
	var different := {}
	for code: String in codes.values():
		different[code] = true
	_check(different.size() == codes.size(), "Linie und Kurs sind eindeutig: %d Kurse, %d Nummern" % [codes.size(), different.size()])
	_app._toggle_ibis()
	var other_course := 0
	var free_number := 0
	for number in range(1, 1000):
		if not ibis._courses.has("%s/%d" % [trip.line, number]):
			free_number = number
		if ibis._courses.has("%s/%d" % [trip.line, number]) and number != ibis.own_course.to_int():
			other_course = number
	for entry: Array in [[free_number, "fährt heute nicht"], [other_course, "besetzt"], [ibis.own_course.to_int(), ""]]:
		if entry[0] == 0:
			continue
		ibis.press("line")
		while ibis.line != "":
			ibis.press("clear")
		for digit in trip.line:
			ibis.press(digit)
		ibis.press("ok")
		while ibis.course != "":
			ibis.press("clear")
		for digit in str(entry[0]):
			ibis.press(digit)
		ibis.press("ok")
		_check(ibis.logged_in() == (entry[1] == "") and (entry[1] == "" or ibis.note.contains(entry[1])), "Linie %s Kurs %d: %s" % [trip.line, entry[0], ibis.note])
	_ticks(0.1)
	_check(ibis.scheduled and ibis.destination == trip.destination and ibis.stops.size() == trip.names.size() and ibis.stops[0][1] == trip.departures[0], "Fahrplan steht im Gerät")
	ibis.press("route")
	_check(ibis.state == TvIbis.RUN and ibis.note != "", "Im Fahrplan ist die Route fest")
	_app._on_message(&"stop_departure", {"name": trip.names[0]})
	_app._current.guidance.call_index += 1
	_app._process(0.0)
	_check(_said.size() == 1 and _said[0].contains(trip.names[1]), "Nach der Abfahrt folgt die Ansage: %s" % ", ".join(_said))


## Schichtdienst: In der Halle anmelden, die erste Fahrt beginnt angemeldet, ein anderer Wagen nicht.
func _shift() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	_app._to_start()
	pages.seed_value = 5
	pages.new_shift()
	if pages.shift == null:
		return
	pages.shift.faults = []
	await _begin(pages.hall_session())
	var hall: TvHallPanel = _app._hall
	_check(not _app._ibis_panel.visible and hall.ibis == _app.ibis, "Beim Rundgang ist das IBIS nicht im Bild")
	for i in TvShift.PLACES.size():
		await process_frame
		for button: Button in hall.find_children("Weiter", "Button", true, false):
			if not button.is_queued_for_deletion():
				button.pressed.emit()
				break
	_check(_app._ibis_panel.visible and _app.ibis.state == TvIbis.OFF, "Ohne Batterie ist das Gerät aus")
	_app._cab.operate(&"battery")
	_ticks(0.5)
	_check(_app.ibis.state == TvIbis.LOGIN, "Mit Batterie fragt es nach Linie und Kurs")
	while hall.prep.current() != &"sign":
		hall.prep._next()
	await process_frame
	_check(hall.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "IBIS öffnen"), "Letzter Schritt führt zum IBIS")
	for digit in _app.ibis.own_line:
		_app.ibis.press(digit)
	_app.ibis.press("ok")
	for digit in _app.ibis.own_course:
		_app.ibis.press(digit)
	_app.ibis.press("ok")
	_ticks(0.1)
	await process_frame
	_check(hall.prep.finished() and paused and _app.menu.visible, "Die Anmeldung schließt das Aufrüsten ab")
	pages.shift.leave()
	await _begin(pages.trip_session())
	_check(_app.ibis.logged_in(), "Auf der ersten Fahrt ist der Wagen noch angemeldet")
	pages.shift.swap_vehicle()
	_check(pages.shift.signed_on == &"", "Ein anderer Wagen braucht eine neue Anmeldung")
	pages.remove()
