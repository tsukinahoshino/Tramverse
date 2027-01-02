extends SceneTree
## Startet die ganze App ohne Fenster und bedient sie: Paket einbinden, Menüseiten, freie Fahrt mit Hebel, Klingel, Weiche,
## Kamera, Pause und Neustart, dann Fahrplan mit Fahrgästen, Karriere, Abfahrtkontrolle, Erkundung und Fahrtabschluss.
##
## godot --headless --path game --script res://tests/app_tests.gd [-- <Paket>]

## Je Stadtpaket: Kurs der freien Fahrt, Zahl der Fahrwege, erster Betriebstag, Linie der Karriere.
const CITIES := {
	"brandenburg-havel-current": ["frei/pt-ring-uhrzeigersinn", 9, "2026-12-23", "1"],
	"potsdam-current": ["frei/pt-runde", 44, "2027-01-04", "96"],
	"frankfurt-oder-current": ["frei/pt-linie-2", 12, "2027-01-04", "2"],
	"cottbus-current": ["frei/pt-linie-4", 18, "2026-12-23", "4"],
	"erfurt-current": ["frei/pt-3-anger-urbicher-kreuz", 95, "2026-11-03", "3"],
}

## Arbeitswagen je Stadtpaket, Gäste eingeschlossen.
const WORKS := {"brandenburg-havel-current": 3, "potsdam-current": 2, "frankfurt-oder-current": 2, "cottbus-current": 3, "erfurt-current": 3}

var _checks := 0
var _failures := 0
var _app: Node3D
var _city := "brandenburg-havel-current"
var _want: Array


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


## In jeder Ansicht nach oben und nach unten wischen: Der Blick geht mit dem Finger.
func _swipes() -> void:
	var camera: Camera3D = _app.systems.rendering._cameras.camera
	var at := Vector2(root.size) * Vector2(0.5, 0.35)
	for i in 4:
		for up: bool in [true, false]:
			await process_frame
			var before := -camera.global_basis.z.y
			var to := at + Vector2(0, -90 if up else 90)
			_touch(5, at, true)
			_drag(5, at, to)
			_touch(5, to, false)
			_check(await _wait(func() -> bool: return absf(-camera.global_basis.z.y - before) > 0.03, 2.0), "Wischen bewegt den Blick (%s)" % _app.view)
			_check((-camera.global_basis.z.y > before) == up, "Nach %s wischen heißt nach %s schauen (%s)" % (["oben", "oben", _app.view] if up else ["unten", "unten", _app.view]))
		_app.next_view()
		await process_frame


func _middle(id: String) -> Vector2:
	return (_app._cab._root.find_child(id, true, false) as Control).get_global_rect().get_center()


## Sichtbarer Text aller Beschriftungen und Knöpfe unter node.
func _texts(node: Node) -> String:
	var out := ""
	if node is Label or node is Button:
		out += node.text + "\n"
	for child in node.get_children():
		if not child.is_queued_for_deletion():
			out += _texts(child)
	return out


func _start(session: Dictionary) -> bool:
	# Karten- und Fahrzeugressourcen werden asynchron geladen. Der Wächter
	# bewertet ausschließlich das Laden, nicht Fahrphysik oder Spielzeit.
	var started := Time.get_ticks_msec()
	_app.start(session)
	var ok := await _wait(func() -> bool: return _app.driving, 120.0)
	print("Fahrt geladen: ", ok, ", ", (Time.get_ticks_msec() - started) / 1000.0, " s Echtzeit")
	return ok


func _tap(id: String, finger := 3) -> void:
	var at := _middle(id)
	_touch(finger, at, true)
	_touch(finger, at, false)


func _run() -> void:
	root.size = Vector2i(1600, 720)
	if not OS.get_cmdline_user_args().is_empty():
		_city = OS.get_cmdline_user_args()[0]
	_want = CITIES[_city]
	var saved := TvSettings.new()
	saved.load_file()
	var before_test := saved.package
	saved.package = _city
	saved.save_file()
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	_check(await _wait(func() -> bool: return _app._city != null and _app.menu.visible and _app.menu.day != "", 120.0), "Paket wird geprüft und eingebunden")
	_check(_app.menu.package.package_id == _city, "Das gewählte Stadtpaket ist offen")
	_app.settings.auto_switches = false
	_app.settings.weather = &"clear"
	_app.settings.traffic = false
	_app.settings.ibis_manual = false
	_app.settings.passengers = 0
	_app.settings.daytime = 0
	_check(_app.systems.timetable.free_courses().size() == _want[1], "Fahrwege der freien Fahrt (%d)" % _app.systems.timetable.free_courses().size())
	_check(_app.menu.days.size() > 0 and _app.menu.day >= _want[2], "Betriebstage (%s)" % _app.menu.day)

	# Jede Seite öffnet sich, mit Zurück oder Start.
	for page: Array in [["show_free", "Losfahren"], ["show_timetable", "Dienst beginnen"], ["show_career", "Einweisung"], ["show_historic", "historisches Paket"],
			["show_shift", "Dienst antreten"], ["show_explore", "Erkunden"], ["show_packages", "Du entscheidest, was auf deinem Gerät liegt"],
			["_show_settings", "Ultra"], ["_show_info", "OpenStreetMap"], ["show_start", "Erkundung"]]:
		_app.menu.call(page[0])
		await process_frame
		_check(_app.menu.visible and _texts(_app.menu).contains(page[1]), "Seite %s zeigt „%s“" % [page[0], page[1]])
		if page[0] in ["show_free", "show_timetable"]:
			await process_frame
			var starts: Array = _app.menu._center.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == page[1])
			_check(starts.size() == 1 and root.get_visible_rect().grow(-20.0).encloses(starts[0].get_global_rect()), "„%s“ ist ohne Rollen erreichbar" % page[1])

	_check(await _start(_app.menu.free_session(_want[0])), "Die Fahrt beginnt, wenn die Kacheln geladen sind")
	_check(_app.systems.map.is_ready() and _app._world.get_child_count() > 20, "Stadt und Fahrzeug stehen in der Szene")
	_check(_app.view == &"cab" and _app._cab.is_inside_tree(), "Die Kamera sitzt im Fahrerstand")
	_check(_state().speed_mps == 0.0 and _app._current.guidance.at_stop, "Das Fahrzeug steht am Halteplatz")

	# Hebel nach oben oder Fahrpedal treten, dabei mit dem zweiten Finger klingeln.
	var pedals: bool = _app._cab._root.find_child("fahrpedal", true, false) != null
	var lever := _middle("fahrpedal" if pedals else "fahrbremshebel")
	_touch(0, lever, true)
	_drag(0, lever, lever - Vector2(0, 140))
	_touch(1, _middle("glocke"), true)
	_check(await _wait(func() -> bool: return _state().bell, 2.0), "Die Klingel kommt in der Simulation an")
	_touch(1, _middle("glocke"), false)
	_check(await _wait(func() -> bool: return _state().speed_mps > 2.0, 8.0), "Das Fahrzeug fährt los")
	_check(not _state().headlight, "Bei Tag und klarem Wetter bleibt das Fahrlicht aus")
	_check(await _wait(func() -> bool: return not _state().bell, 2.0), "Loslassen beendet das Klingeln")

	# Weiche von Hand: Die nächste Weiche liegt nach dem Fahrweg richtig, also einmal umstellen und zurück.
	var view: TvSwitchView = _app._current.guidance.switch_ahead
	_check(view != null and view.sides.size() == 2, "Voraus liegt eine Weiche")
	if view and view.settable:
		var before := view.side
		var other: StringName = view.sides[0] if view.sides[1] == before else view.sides[1]
		var panel: Control = _app._cab._panel
		var cell: Rect2 = panel._cells()[panel.ALL.find(other)]
		var at := panel.global_position + cell.get_center()
		_touch(2, at, true)
		_touch(2, at, false)
		if view.distance_m > 200.0:      # außer Reichweite: Der Wunsch wird abgelehnt
			await create_timer(0.5).timeout
			_check(_app._current.switch_sides[view.switch_id] == before, "Eine Weiche in %d m lässt sich noch nicht stellen" % view.distance_m)
		else:
			_check(await _wait(func() -> bool: return _app._current.switch_sides[view.switch_id] == other, 2.0), "Antippen stellt die Weiche um")
			await create_timer(0.3).timeout
			at = panel.global_position + (panel._cells()[panel.ALL.find(before)] as Rect2).get_center()
			_touch(2, at, true)
			_touch(2, at, false)
			_check(await _wait(func() -> bool: return _app._current.switch_sides[view.switch_id] == before, 2.0), "und wieder zurück")

	# Hebel nach unten oder Bremspedal bis zum Stand.
	if pedals:
		_touch(0, lever - Vector2(0, 140), false)
		lever = _middle("bremspedal")
		_touch(0, lever, true)
		_drag(0, lever, lever - Vector2(0, 60))
	else:
		_drag(0, lever - Vector2(0, 140), lever + Vector2(0, 170))
	_check(await _wait(func() -> bool: return _state().speed_mps == 0.0, 12.0), "Nach unten ziehen bremst bis zum Stand")
	_touch(0, lever + Vector2(0, -60 if pedals else 170), false)
	_check(_state().stop_brake, "Im Stand hält die Haltestellenbremse")

	for i in 4:
		_app.next_view()
		await process_frame
		await process_frame
		_check(_app.systems.rendering._cameras.view == _app.view, "Kamera %s" % _app.view)
	_check(_app.view == &"cab", "Vier Kameras im Kreis")
	await _swipes()

	_app.pause()
	var tick: int = _app._current.tick
	_app.menu._show_board()
	await process_frame
	var board: Variant = _app.menu._center.find_children("*", "VBoxContainer", true, false).filter(func(n: Node) -> bool: return n.get_script() == load("res://app/board.gd"))[0]
	for index in 5:
		board._load_city(index)
		board._start = Time.get_unix_time_from_datetime_string("2026-12-28T08:00:00")
		board._filter("Hauptbahnhof" if index == 0 or index == 4 else "Hbf")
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
	_app.settings.weather = &"snow"
	_app._apply_settings()
	_app.resume()
	_check(await _wait(func() -> bool: return _app._current.rail == &"snow" and _app._current.tick > tick, 2.0), "Weiter mit Schnee auf den Schienen")
	_app.settings.weather = &"frost"
	_app._apply_settings()
	_check(await _wait(func() -> bool: return _state().wire_frozen, 2.0), "Bei Frost liegt Eis am Fahrdraht")
	var heat: Array = _app._cab._items.filter(func(item: Object) -> bool: return item.function == &"deicing")
	_check(await _wait(func() -> bool: return heat.size() == 1 and heat[0].widget.visible, 1.0), "Dann gibt es den Schalter für die Enteisung")
	heat[0].widget.value_changed.emit(1.0)
	_check(await _wait(func() -> bool: return _state().deicing and _state().deicing_warmth > 0.0, 2.0), "Die Enteisung heizt")
	_app.settings.weather = &"clear"
	_app._apply_settings()
	_check(await _wait(func() -> bool: return not heat[0].widget.visible, 2.0), "Ohne Frost verschwindet der Schalter")
	_check(await _start(_app.session), "Neu beginnen")
	_check(_state().travelled_m == 0.0, "setzt das Fahrzeug zurück")
	_app._to_start()
	await process_frame
	_check(not _app.driving and _app.menu.visible and _app.session.is_empty(), "Zurück im Startmenü")

	await _timetable()
	await _career_depot_explore()
	await _works()
	await _coupling()
	await _lights()
	await _derail()
	_app.queue_free()
	await process_frame
	# Gestoppte Töne gibt der Tonserver erst beim nächsten Mischen frei. Ohne Pause meldet Godot sie beim Beenden als nicht freigegeben.
	await create_timer(0.5).timeout
	saved.load_file()
	saved.package = before_test
	saved.save_file()
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


## Jeder Arbeitswagen des Pakets fährt los. Mit einem davon ein ganzer Auftrag bis zum Bericht.
func _works() -> void:
	_app.settings.traffic = false
	var cars: Array = _app.menu.facts.works
	_app.menu.show_works()
	await process_frame
	# Pakete vor Vertrag 1.4.0 kennen keine Arbeitswagen.
	if int(_app._city.rows("PRAGMA user_version")[0].user_version) < 10400:
		_check(cars.is_empty() and _app.menu.facts.works.is_empty(), "Ein älteres Paket hat keinen Arbeitswagen")
		return
	if WORKS[_city] == 0:
		_check(cars.is_empty() and _texts(_app.menu).contains("kein Arbeitswagen belegt"), "Eine Stadt ohne Arbeitswagen sagt das")
		return
	_check(_texts(_app.menu).contains("eine Spielregel") and _texts(_app.menu).contains("Losfahren"), "Die Seite nennt Wagen und Auftrag")
	_check(cars.size() == WORKS[_city], "%d Arbeitswagen im Paket" % WORKS[_city])
	for car: Dictionary in cars:
		_check(await _start(_app.menu.work_session(car, car.tasks[0], _want[0])), "%s lässt sich übernehmen" % car.name)
		_check(_state().vehicle_id == StringName(car.id) and _app.hud.work != null and (_app.hud.guest != "") == car.guest, "%s steht im Gleis, ein Gast ist gekennzeichnet" % car.name)
		var from: float = _state().travelled_m
		_app._cab.command_changed.emit(_go(1.0))
		_check(await _wait(func() -> bool: return _state().travelled_m > from + 3.0, 15.0), "%s fährt an" % car.name)
		_check(not _state().derailed, "%s bleibt im Gleis" % car.name)
	await _equipment(cars)
	_check(await _start(_app.menu.work_session(cars[-1], cars[-1].tasks[0], _want[0])), "Der letzte Wagen lässt sich noch einmal übernehmen")
	var order: TvWorkOrder = _app._order
	_check(not order.working(_state()) and order.covered_m() == 0.0, "Ohne eingeschaltetes Gerät zählt nichts")
	_app.toggle_tool()
	order.target_m = 40.0
	_check(await _wait(func() -> bool:
		var kmh := absf(_state().speed_mps) * 3.6
		_app._cab.command_changed.emit(_go(1.0 if kmh < order.low_kmh + 3.0 else 0.0))
		return order.finished(), 40.0), "Der Auftrag wird im Tempobereich fertig")
	_app._cab.command_changed.emit(_go(-1.0))
	_check(await _wait(func() -> bool: return paused and _texts(_app.menu).contains("Auftrag erledigt"), 15.0), "Nach dem Anhalten kommt der Bericht")
	_app._to_start()
	await process_frame


## Anbau-Schneepflug und Fahrlehrerpult, wo ein Wagen der Stadt sie hat.
func _press(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event)


## Doppelzug mit der Taste trennen, zum anderen Wagen gehen und dort wieder ankuppeln. Nur in Paketen mit kuppelbaren Wagen.
func _coupling() -> void:
	var train := "vh-combino-classic-doppel-erfurt"
	if not _app._city.vehicle_ids().has(train) or not _app._city.vehicle(train).has("coupling"):
		return
	_app.settings.traffic = false
	_app.settings.passengers = 0
	var next: Dictionary = _app.menu.free_session(_want[0])
	next.vehicle = train
	_check(await _start(next), "Der Doppelzug steht bereit")
	_check(_state().units == 2 and Array(_state().flaps) == [0.0, 1.0, 1.0, 0.0], "Nur die inneren Bugklappen sind offen")
	_press(KEY_M)
	_check(_app._current.vehicles.size() == 1, "Ohne Feststellbremse trennt sich nichts")
	_app._cab.operate(&"parking-brake")
	_check(await _wait(func() -> bool: return _app._current.guidance.coupling == &"uncouple", 3.0), "Mit Feststellbremse wird das Trennen angeboten")
	_press(KEY_M)
	_check(await _wait(func() -> bool: return _app._current.vehicles.size() == 2 and _state().units == 1, 2.0), "Die Taste trennt den Zug")
	_check(await _wait(func() -> bool: return Array(_state().flaps) == [0.0, 0.0], 5.0), "Die Bugklappe schließt sich")
	_check(await _wait(func() -> bool: return _app._current.guidance.walk != &"", 2.0), "Der andere Wagen ist zu Fuß erreichbar")
	var place := _state().front.offset_m
	_app._start_walk()
	_check(await _wait(func() -> bool: return _app._walk_m > 1.5, 6.0) and _app.systems.rendering._cameras.fixed != null and not _app.hud.visible, "Der Fahrer geht am Zug entlang")
	_app._end_walk()
	_check(_app.hud.visible and _app.systems.rendering._cameras.fixed == null and absf(_state().front.offset_m - place) > 15.0, "Er sitzt im anderen Wagen")
	_check(await _wait(func() -> bool: return _app._current.guidance.coupling == &"prepare", 3.0), "Dort lässt sich die Kupplung vorbereiten")
	_press(KEY_M)
	_check(await _wait(func() -> bool: return _app._current.vehicles.size() == 1 and _state().units == 2, 6.0), "Klappen auf, die Wagen kuppeln wieder")
	_app._to_start()
	await process_frame


func _equipment(cars: Array) -> void:
	for car: Dictionary in cars:
		var profile: Dictionary = _app._city.vehicle(StringName(car.id))
		if profile.is_empty():
			continue        # ein Gast aus einem anderen Paket
		if profile.work.has("attachments"):
			_check(await _start(_app.menu.work_session(car, &"snow_clearing", _want[0])), "%s fährt mit Schneepflug vor" % car.name)
			await create_timer(0.2).timeout
			var plow: Node3D = _app._world.find_child("Anbauschneepflug", true, false)
			var lifted := plow.position.y if plow else 0.0
			_check(lifted > 0.1, "Der Pflug hängt gehoben am Wagen")
			_app.toggle_tool()
			_check(await _wait(func() -> bool: return plow.position.y < 0.01, 6.0), "und senkt sich")
		if car.tasks.has(&"driver_training"):
			_check(await _start(_app.menu.work_session(car, &"driver_training", _want[0])), "%s beginnt die Fahrschule" % car.name)
			_app.toggle_tool()
			var tool: ServiceEquipmentController = _app._equipment
			_app._cab.command_changed.emit(_go(1.0))
			await _wait(func() -> bool: return absf(_state().speed_mps) > 3.0, 20.0)
			_check(tool.trigger_fault(&"converter-out") and await _wait(func() -> bool: return _state().faults.size() == 1, 1.0), "Die Übungsstörung kommt im Wagen an")
			_app._cab.command_changed.emit(_go(-1.0))
			_check(await _wait(func() -> bool: return tool.passed == 1 and _state().faults.is_empty(), 25.0), "Anhalten besteht die Übung")
			_app._cab.command_changed.emit(_go(1.0))
			await _wait(func() -> bool: return absf(_state().speed_mps) > 3.0, 20.0)
			_check(tool.trigger_brake() and await _wait(func() -> bool: return _state().emergency_brake, 1.0), "Das Pult zieht die Gefahrbremse gegen den Hebel")
			_check(await _wait(func() -> bool: return not tool.brake_pulled and absf(_state().speed_mps) < 0.5, 20.0), "Sie hält bis zum Stand und löst dann")


func _go(lever: float) -> TvDriveCommand:
	var command := TvDriveCommand.new()
	command.apply(&"drive-brake", lever)
	return command


## Fahrlicht beim Übernehmen: nachts schon an, in der Abfahrtkontrolle nicht.
func _lights() -> void:
	_app.settings.traffic = false
	_app.settings.passengers = 0
	var night: Dictionary = _app.menu.free_session(_app.systems.timetable.free_courses()[0])
	night.second = 23 * 3600
	_check(await _start(night), "Nachtfahrt beginnt")
	_check(await _wait(func() -> bool: return _state().headlight, 2.0), "Nachts ist das Fahrlicht schon an")
	var item: Object = _app._cab._items.filter(func(i: Object) -> bool: return i.function == &"headlight")[0]
	_check(await _wait(func() -> bool: return item.value > 0.5, 2.0), "Der Schalter zeigt es")
	_tap("fahrlicht")
	_check(await _wait(func() -> bool: return not _state().headlight, 2.0), "und löscht es wieder")
	var depot: Dictionary = _app.menu.free_session(_app.systems.timetable.free_courses()[0], &"depot")
	depot.second = 23 * 3600
	_check(await _start(depot), "Abfahrtkontrolle bei Nacht beginnt")
	await create_timer(0.3).timeout
	_check(not _state().headlight, "Dort schaltet man selbst ein")
	_app._to_start()
	await process_frame


## Entgleist beendet das Fahrzeug die Fahrt mit einem Bericht.
func _derail() -> void:
	_check(await _start(_app.menu.free_session(_want[0])), "Fahrt vor dem Entgleisen beginnt")
	var car: Object = _app.systems.vehicles._cars.values()[0]
	car.dynamics.start_rolling(5.0)
	car.ride.hit(0.0, 10.0)
	_check(await _wait(func() -> bool: return paused and _texts(_app.menu).contains("Fahrzeug entgleist"), 12.0), "Nach dem Entgleisen erscheint der Bericht")
	_check(_state().derailed and _state().speed_mps == 0.0 and _texts(_app.menu).contains("Entgleisung (1)"), "Das Fahrzeug steht neben dem Gleis, der Bericht nennt es")
	_app.resume()
	_app._to_start()
	await process_frame


## Ein Kurs nach Fahrplan mit Fahrgästen und übrigen Bahnen.
func _timetable() -> void:
	_app.settings.weather = &"clear"
	_app.settings.traffic = true
	_app.settings.passengers = 2
	_app.systems.timetable.open_day(_app.menu.day)
	var trip: TvTrip = null
	for candidate in _app.systems.timetable.trips():
		if candidate.start_s >= 39600:
			trip = candidate
			break
	_check(trip != null, "Am Bezugstag fährt eine Bahn")
	if trip == null:
		return
	_check(await _start(_app.menu.trip_session(trip, _app.menu.day)), "Der Fahrplandienst beginnt")
	var guidance: TvGuidance = _app._current.guidance
	_check(guidance.line == trip.line and guidance.departure_s == trip.departures[0] and guidance.destination == trip.destination, "Anzeige mit Linie, Ziel und Abfahrtszeit")
	_check(_app._current.service_second < trip.start_s and guidance.at_stop, "Dienstbeginn vor der Abfahrt am ersten Halt")
	_tap("tueren-frei")
	_check(await _wait(func() -> bool: return _app._current.guidance.on_board > 0, 10.0), "Fahrgäste steigen ein")
	_check(_app.hud.status.visible and _app.hud.status.rows() >= 1, "Fahrgäste stehen in der Anzeige")
	_signals()
	_app._finish_trip(_app.systems.simulation.trip_report())
	await process_frame
	_check(paused and _app.menu.visible and _texts(_app.menu).contains("von 100 Punkten"), "Fahrtabschluss hält an und zeigt die Punkte")
	_app.resume()
	_app._to_start()
	await process_frame
	await _takeover()


## Übernahme: am ersten Halt immer, unterwegs nur am Hauptbahnhof oder Betriebshof.
func _takeover() -> void:
	_app.systems.timetable.open_day(_app.menu.day)
	var trip: TvTrip = null
	for candidate in _app.systems.timetable.trips():
		var from := TvMenu.takeovers(candidate)
		if from[0] != 0 or Array(from).any(func(i: int) -> bool: return i > 0 and not (candidate.names[i].contains("Hauptbahnhof") or candidate.names[i].contains("Betriebshof")) or i >= candidate.names.size() - 1):
			_check(false, "Übernahme nur an festen Punkten (%s)" % candidate.trip_id)
			return
		if trip == null and candidate.start_s >= 39600 and from.size() > 1:
			trip = candidate
	if trip == null:
		return
	var at := TvMenu.takeovers(trip)[1]
	_check(not _app.systems.timetable.select(trip.course_id, trip.trip_id, trip.names.size() - 1), "Am letzten Halt beginnt kein Dienst")
	_check(await _start(_app.menu.trip_session(trip, _app.menu.day, &"timetable", at)), "Übernahme an %s" % trip.names[at])
	var guidance: TvGuidance = _app._current.guidance
	_check(guidance.at_stop and guidance.departure_s == trip.departures[at] and guidance.destination == trip.destination, "Übernahme vor der Abfahrt am Halt")
	_check(await _wait(func() -> bool: return _app._current.guidance.on_board > 0, 2.0), "Bei der Übernahme sitzen schon Fahrgäste im Wagen")
	_app._to_start()
	await process_frame


## Signale: gezeichnet und beschriftet, wenn das Paket welche nennt, sonst sagt der Hinweis, dass keine sichtbar sind.
func _signals() -> void:
	var placed: int = _app._city.rows("SELECT count(*) AS n FROM signal")[0].n
	var unconfirmed: int = _app._city.rows("SELECT count(*) AS n FROM signal WHERE position_claim = 'unconfirmed'")[0].n
	var signs := root.find_children("*", "Label3D", true, false).filter(func(n: Label3D) -> bool: return n.text == "unbestätigt")
	_check((signs.size() > 0) == (unconfirmed > 0), "Unbestätigte Signale sind beschriftet (%d Schilder, %d Signale)" % [signs.size(), unconfirmed])
	_check(_app.menu._notice().contains("Signale stehen nach OpenStreetMap") == (unconfirmed > 0), "Der Hinweis nennt unbestätigte Signale")
	_check(_app.menu._notice().contains("Fahrleitungsmasten stehen nach OpenStreetMap") == (_app.menu.facts.masts > 0), "Der Hinweis nennt kartierte Masten")
	var details: RefCounted = _app.systems.rendering._details
	_check(details._groups.get("own_near", []).size() >= int(_app.menu.facts.masts), "Alle kartierten Masten stehen (%d)" % _app.menu.facts.masts)
	_check(_app.menu._notice().contains("keine sichtbaren Signale") == (placed == 0), "Der Hinweis nennt fehlende Signale")


func _career_depot_explore() -> void:
	var career: Dictionary = _app.menu.career_session(TvMenu.CAREER[0])
	_check(not career.is_empty() and await _start(career), "Erster Karrieredienst beginnt")
	_check(_app._current.guidance.line == _want[3] and _app._current.weather == &"clear" and _app._current.vehicles.size() == 1, "Einweisung ohne andere Bahnen")
	await process_frame
	# Auf einer gewölbten Front steht jedes Wort für sich, das erste ist die Linie.
	var shown := root.find_children("*", "Label3D", true, false).filter(func(n: Label3D) -> bool: return n.visible and (n.text.begins_with(_want[3] + "  ")
		or n.has_node(^"Wort_0") and n.get_node(^"Wort_0").text == _want[3] and n.find_children("Wort_*", "Label3D", false, false).size() > 1))
	_check(shown.size() >= 1, "Vorn am Wagen stehen Linie %s und das Ziel" % _want[3])
	_app._to_start()
	await process_frame

	var depot: Dictionary = _app.menu.free_session(_app.systems.timetable.free_courses()[0], &"depot")
	depot.merge({"traffic": false, "passengers": 0}, true)
	_check(await _start(depot), "Abfahrtkontrolle beginnt")
	_check(_app.hud.checklist != null, "Kontrollliste steht")
	_touch(1, _middle("glocke"), true)
	_check(await _wait(func() -> bool: return _app.hud.checklist.done.has(&"bell"), 2.0), "Klingeln hakt den Punkt ab")
	_touch(1, _middle("glocke"), false)
	_app._to_start()
	await process_frame

	_app.settings.traffic = true
	_app.settings.passengers = 1
	# 10:45: laut Fahrplan sind gerade Bahnen unterwegs.
	_check(await _start({"mode": &"explore", "course": "", "date": _app.menu.day, "second": 38700}), "Erkundung beginnt")
	_check(_app._current.player == -1 and _app._cab == null and _app.view == &"free", "Freie Kamera ohne Fahrzeug")
	_check(await _wait(func() -> bool: return _app._current.vehicles.size() > 0 and not _app._current.agents.is_empty(), 20.0), "Bahnen nach Fahrplan und Straßenverkehr sind unterwegs")
	var before: Vector3 = _app.systems.rendering.camera_point()
	_app.systems.rendering.steer_view(Vector2.ZERO, 1.0, Vector3(0, 0, -10))
	_check(_app.systems.rendering.camera_point().distance_to(before) > 5.0, "Die Kamera lässt sich bewegen")
	_app._to_start()
	await process_frame
