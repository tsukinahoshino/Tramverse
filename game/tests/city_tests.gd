extends SceneTree
## Wechselt in der laufenden App durch alle mitgelieferten Städte: Stadtwahl auf der Startseite, Fahrplan mit begonnener Fahrt,
## alle Arbeitswagen von einer Seite aus.
##
## godot --headless --path game --script res://tests/city_tests.gd

var _checks := 0
var _failures := 0
var _app: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FEHLER: ", text)


func _wait(until: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if until.call():
			return true
		await process_frame
	return until.call()


func _press(caption: String) -> bool:
	for button: Button in _app.menu._center.find_children("*", "Button", true, false):
		if button.text == caption and not button.disabled:
			button.pressed.emit()
			return true
	return false


func _has(caption: String) -> bool:
	return _app.menu._center.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == caption)


func _run() -> void:
	root.size = Vector2i(1600, 720)
	var saved := TvSettings.new()
	saved.load_file()
	var before := saved.package
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	_check(await _wait(func() -> bool: return _app.menu.day != "" and _has("Fahrplan\nLinie und Kurs nach Zeit"), 60.0), "Die Startseite erscheint")
	_app.settings.traffic = false
	var cities: Array = _app.menu._cities()
	_check(cities.size() == 5, "Fünf Städte stehen zur Wahl (%d)" % cities.size())
	cities.reverse()
	for entry: Dictionary in cities:
		var row: Node = _app.menu._center.find_child("Stadtwahl", true, false)
		_check(row != null and root.get_visible_rect().encloses((row as Control).get_global_rect()), "Die Stadtwahl ist ohne Rollen zu sehen")
		if _app.menu.package.package_id != entry.package_id:
			_check(_press(entry.city), "%s ist wählbar" % entry.city)
		_check(await _wait(func() -> bool: return _app.menu.package.package_id == entry.package_id and _has("Fahrplan\nLinie und Kurs nach Zeit"), 60.0), "%s ist geladen" % entry.city)
		_app.menu.show_timetable()
		await process_frame
		_check(_app.menu._center.find_child("Stadtwahl", true, false) != null and _has("Dienst beginnen"), "%s hat einen Fahrplan" % entry.city)
		_check(_press("Dienst beginnen"), "%s: Dienst beginnen" % entry.city)
		_check(await _wait(func() -> bool: return _app.driving, 60.0), "%s: die Fahrt beginnt" % entry.city)
		_check(_app.session.get("mode") == &"timetable", "%s: im Fahrplanmodus" % entry.city)
		_app._to_start()
		await process_frame
	# Jeder Arbeitswagen von derselben Seite aus, mit Wechsel in seine Stadt.
	var works: Array = _app.menu.works
	_check(works.size() == 13, "Alle Arbeitswagen sind gelistet (%d)" % works.size())
	for car: Dictionary in works:
		_app.menu.show_works()
		await process_frame
		_check(_press(car.name), "%s ist wählbar" % car.name)
		_check(await _wait(func() -> bool: return _app.menu.package.package_id == car.package and _app.menu._work_car == car.id and _has("Losfahren"), 60.0), "%s: seine Stadt ist geladen" % car.name)
		_check(_press("Losfahren"), "%s: Losfahren" % car.name)
		_check(await _wait(func() -> bool: return _app.driving, 60.0), "%s: die Fahrt beginnt" % car.name)
		_check(_app._current.vehicles[_app._current.player].vehicle_id == StringName(car.id), "%s steht im Gleis" % car.name)
		_app._to_start()
		await process_frame
	_app.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	saved.load_file()
	saved.package = before
	saved.save_file()
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)
