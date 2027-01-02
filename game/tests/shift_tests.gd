extends SceneTree
## Spielt einen ganzen Dienst durch: Dienstplan, Halle, Aufrüsten, Mängelbuch, zwei Fahrten mit Totmann und Einzeltüren, Endhalt,
## Speichern, Ablösung und Abrechnung. Dazu Wagentausch, Panne und Leitstelle.
##
## godot --headless --path game --script res://tests/shift_tests.gd [-- <Paket>]

const OnFoot := preload("res://tests/on_foot.gd")
const Driver := preload("res://systems/simulation/driver.gd")

var _checks := 0
var _failures := 0
var _aborted := false
var _app: Node3D
var _city := "brandenburg-havel-current"
var _errors: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FEHLER  ", text)


func _wait(until: Callable, seconds: float) -> bool:
	# Karten und Fahrzeugmodelle werden asynchron geladen. Auf belasteten
	# Test-Rechnern kann das länger dauern als auf dem Entwicklungsgerät.
	# Dieser Wächter betrifft nur das Laden, nie die Fahrzeit oder Verspätung.
	var end := Time.get_ticks_msec() + seconds * 1000.0 * 3.0
	while not until.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


## Bei fehlendem Ladevorgang den Test mit der echten Ursache beenden,
## statt anschließend ein nicht vorhandenes Fahrzeug zu bedienen.
func _ready(until: Callable, seconds: float, description: String) -> bool:
	var ok := await _wait(until, seconds)
	_check(ok, description)
	if not ok:
		_aborted = true
		printerr("Ladezeit-Wächter beendet den Schichttest: ", description)
		quit(1)
	return ok


func _state() -> TvVehicleState:
	return _app._current.vehicles[_app._current.player]


func _texts(node: Node) -> String:
	var out := ""
	if node is Label or node is Button:
		out += node.text + "\n"
	for child in node.get_children():
		if not child.is_queued_for_deletion():
			out += _texts(child)
	return out


## Drückt den ersten Knopf unter node, dessen Text mit begin anfängt.
func _press(node: Node, begin: String) -> bool:
	for child in node.find_children("*", "Button", true, false):
		# Beobachtungen tragen am PC ihre Zahlentaste vor dem Text
		if (child.text.begins_with(begin) or child.toggle_mode and child.text.contains(begin)) and not child.disabled and not child.is_queued_for_deletion():
			if child.toggle_mode:
				child.button_pressed = not child.button_pressed
			child.pressed.emit()
			return true
	return false


func _cab_item(function: StringName) -> Object:
	return _app._cab._items.filter(func(i: Object) -> bool: return i.function == function)[0]


## Bedienelement stellen, wie es ein Finger täte.
func _put(function: StringName, value: float) -> void:
	var item := _cab_item(function)
	item.widget.value = value
	item.widget.value_changed.emit(value)


## Fahren mit Hebel oder Fahrpedal, je nach Pult.
func _pull(value: float) -> void:
	var lever: bool = _app._cab._items.any(func(i: Object) -> bool: return i.function == &"drive-brake")
	_put(&"drive-brake" if lever else &"drive", value)


func _ticks(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		_app._physics_process(1.0 / 60.0)


func _run() -> void:
	root.size = Vector2i(1600, 720)
	if not OS.get_cmdline_user_args().is_empty():
		_city = OS.get_cmdline_user_args()[0]
	var saved := TvSettings.new()
	saved.load_file()
	saved.package = _city
	saved.save_file()
	_logic()
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	if not await _ready(func() -> bool: return _app._city != null and _app.menu.visible and _app.menu.day != "", 40.0, "Paket ist offen"):
		return
	_app.settings.weather = &"clear"
	_app.settings.traffic = false
	_app.settings.passengers = 1
	_app.settings.auto_switches = true
	_app.settings.ibis_manual = false
	_app.settings.shift_length = 0
	_app.settings.trouble = 1
	_app.settings.realistic_shift = true
	_app.settings.deadman_pulse = false
	# Die Prüfung der strengen Regeln darf nicht von einem früheren Spiel abhängen.
	_app.settings.doors_by_passengers = true
	_app.menu.shifts.remove()
	_check(_app.menu.shifts.pool.size() >= 1, "Fahrgastwagen für die Zuteilung: %d" % _app.menu.shifts.pool.size())
	await _choice()
	if _aborted:
		return
	await _desks()
	if _aborted:
		return
	_app.settings.realistic_shift = true
	await _hall()
	if _aborted:
		return
	await _trips()
	if _aborted:
		return
	await _breakdown()
	if _aborted:
		return
	_app.queue_free()
	await process_frame
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


## Regeln des Diensts ohne Oberfläche, mit vielen Zufallszahlen.
func _logic() -> void:
	var trips: Array[TvTrip] = []
	for i in 80:
		var trip := TvTrip.new()
		trip.trip_id = StringName("t%d" % i)
		trip.course_id = StringName("c%d" % i)
		trip.line = "6"
		trip.destination = ["Nord", "Süd"][i % 2]
		trip.start_s = 18000 + 600 * i
		trip.end_s = trip.start_s + 400
		trip.platform_ids = [&"a", &"b"]
		trip.names = PackedStringArray(["A", "B"])
		trips.append(trip)
	var parts := {"doors": 4, "driven": [0, 2], "faults": TvFault.CATALOG.keys()}
	var pool := [["vh-a", "Wagen A", parts], ["vh-b", "Wagen B", parts], ["vh-c", "Wagen C", parts]]
	var seen := {}
	var ill := 0
	var clean := 0
	var hall := 0
	for seed_value in 400:
		var shift := TvShift.new()
		_check_quiet(shift.plan("2026-05-04", trips, "6", 18000, seed_value % 3, 1, pool, seed_value), "Dienst %d lässt sich planen" % seed_value)
		seen[shift.vehicle] = seen.get(shift.vehicle, 0) + 1
		ill += int(shift.sick > 0)
		clean += int(shift.faults.is_empty())
		hall += int(shift.starts_in_hall)
		var mine := {}
		for id in shift.trip_ids:
			_check_quiet(not mine.has(id) and not shift.cancelled.has(id), "Keine Fahrt doppelt und keine eigene fällt aus")
			mine[id] = true
		var first := int(String(shift.trip_ids[0]).substr(1))
		var last := int(String(shift.trip_ids[-1]).substr(1))
		var span := (last - first) * 600 + 400
		_check_quiet([shift.trip_ids.size() == 2, span <= 7200 and span > 5400, span <= 28800 and span > 25000][seed_value % 3], "Länge %d: %d Fahrten über %d s" % [seed_value % 3, shift.trip_ids.size(), span])
		for fault in shift.faults:
			_check_quiet(fault.part < 4, "Störung an einem vorhandenen Teil")
			var shown := false
			for row: Array in TvShift.PLACES:
				shown = shown or shift.observations(row[0]).any(func(o: Array) -> bool: return o[1] == fault.id)
			shown = shown or TvShift.STEPS.any(func(s: Array) -> bool: return s[2] == fault.id)
			_check_quiet(shown, "%s ist beim Prüfen zu erkennen" % fault.id)
		var state: Dictionary = JSON.parse_string(JSON.stringify(shift.save()))
		_check_quiet(state.rng == str(shift._rng.state), "Zufall bleibt beim Speichern erhalten")
	_check(_errors.is_empty(), "400 Dienste: %s" % ", ".join(_errors.slice(0, 4)))
	_check(seen.size() == 3 and seen.values().min() > 90, "Alle Wagen kommen dran (%s)" % seen)
	_check(ill > 250 and ill < 390, "Krankmeldungen an %d von 400 Tagen" % ill)
	_check(clean > 80 and clean < 170, "%d von 400 Wagen ohne Mangel" % clean)
	_check(hall > 260 and hall < 340, "%d von 400 Diensten beginnen in der Halle" % hall)
	var calm := TvShift.new()
	calm.plan("2026-05-04", trips, "6", 18000, 0, 0, pool, 5)
	_check(calm.faults.is_empty() and calm.sick == 0, "Ohne Störungen bleibt alles heil und gesund")


func _check_quiet(ok: bool, text: String) -> void:
	if not ok:
		_errors.append(text)


func _hall() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	pages.show_choice()
	await process_frame
	_check(_texts(_app.menu).contains("Dienst antreten") and _texts(_app.menu).contains("Totmann"), "Seite Schichtdienst mit Härtegrad")
	pages.seed_value = 11
	pages.new_shift()
	await process_frame
	var shift := pages.shift
	shift.starts_in_hall = true
	shift.faults = [TvFault.new(&"wiper-out"), TvFault.new(&"bell-out"), TvFault.new(&"flat-wheel")]
	pages.show_plan()
	await process_frame
	_check(_texts(_app.menu).contains("Ablösung um") and _texts(_app.menu).contains("Die Leitstelle teilt ihn dir zu") and not _texts(_app.menu).contains(shift.car_title()), "Dienstplan nennt Fahrten und Ablösung, den Wagen noch nicht")
	_check(_press(_app.menu, "Auf den Hof"), "Knopf zum Betriebshof")
	if not await _ready(func() -> bool: return _app.driving, 40.0, "Halle wird geladen"):
		return
	var hall: TvHallPanel = _app._hall
	_check(hall != null and hall.walking(), "Rundgang beginnt")
	_check(_app._pad != null and _app.systems.rendering._stroll != null and _app.systems.rendering._cameras.fixed != null, "Der Spieler steht zu Fuß am Eingang")
	_check(hall.calling() and _texts(hall).contains("Die Leitstelle ruft an"), "Auf dem Hof ruft die Leitstelle an")
	_check(_press(hall, "Annehmen") and _texts(hall).contains(shift.car_title()) and _texts(hall).contains("Linie %s" % shift.line), "Sie nennt Wagen und Linie")
	await process_frame
	_check(_press(hall, "Verstanden") and not hall.calling(), "Aufgelegt")
	await process_frame
	_check(not _press(hall, "Weiter") and _texts(hall).contains("Öffne eine Wagentür") and _texts(hall).contains(shift.car_title()), "Kein Weiter, das Feld nennt Wagen und Aufgaben")
	_app.hud.show_frame(_app.systems.simulation.snapshot(), true)
	_check(not _app.hud.status.visible, "In der Halle keine Hinweise vom Streckengleis")
	_ticks(0.5)
	_check(_state().battery_v == 0.0 and not _state().pantograph and _state().parking_brake, "Der Wagen steht abgerüstet da")
	await _round_trip(hall)
	_check(_app._pad == null and not hall.walking() and _app.systems.rendering._stroll == null and _app.systems.rendering._cameras.fixed == null, "Der Fahrer sitzt auf seinem Platz")
	_check(shift.reported.has(&"wiper-out") and shift.false_alarms == 1 and not shift.reported.has(&"flat-wheel"), "Gemeldet ist nur der Wischer")
	await process_frame
	var prep: RefCounted = hall.prep
	var from: float = _state().travelled_m
	var stuck := ""
	while not prep.finished() and stuck == "":
		var step: StringName = prep.current()
		match step:
			&"battery": _put(&"battery", 1.0)
			&"key": _put(&"cab-key", 1.0)
			&"pantograph": _put(&"pantograph", 1.0)
			&"light": _put(&"headlight", 1.0)
			&"indicators":
				_put(&"indicator-left", 1.0)
				_step(hall, 0.3)
				_put(&"indicator-left", 0.0)
				_put(&"indicator-right", 1.0)
				_step(hall, 0.3)
				_put(&"indicator-right", 0.0)
			&"bell":
				_put(&"bell", 1.0)
				_step(hall, 0.4)
				_put(&"bell", 0.0)
				_check(prep.current() == &"bell", "Die stumme Klingel hält den Schritt auf")
				hall.complain()
			&"sand":
				_put(&"sanding", 1.0)
				_step(hall, 0.3)
				_put(&"sanding", 0.0)
			&"doors":
				_put(&"doors-release", 1.0)
				_step(hall, 0.2)
				_put(&"doors-release", 0.0)
				_step(hall, 3.0)
				_check(_state().door_opening == 1.0, "Bei der Probe gehen alle Türen auf")
				_put(&"doors-close", 1.0)
				_step(hall, 0.2)
				_put(&"doors-close", 0.0)
				_step(hall, 6.0)
			&"reverser": _put(&"reverser", 1.0)
			&"parking": _put(&"parking-brake", 0.0)
			&"deadman":
				_put(&"deadman", 1.0)
				_app._cab._hold_deadman()
				_step(hall, 1.0)
				_pull(1.0)
				_step(hall, 2.0)
				_check(_state().travelled_m == from, "Das Hallentor ist zu, der Wagen bleibt stehen")
				_pull(0.0)
				_put(&"deadman", 0.0)
				_app._cab._hold_deadman()
				_step(hall, 4.0)
			&"brake":
				_put(&"deadman", 1.0)
				_app._cab._hold_deadman()
				_step(hall, 0.5)
				_put(&"emergency-brake", 1.0)
				_step(hall, 0.5)
				_put(&"emergency-brake", 0.0)
			&"sign":
				await process_frame
				_check(_press(hall, "%s %s" % [shift.line, hall.signs[1]]) and prep.current() == &"sign", "Ein falsches Ziel gilt nicht")
				await process_frame
				_check(_press(hall, "%s %s" % [shift.line, hall.signs[0]]), "Ziel eingestellt")
		_step(hall, 4.0)
		if not prep.finished() and prep.current() == step:
			stuck = step
	_check(stuck == "", "Aufrüsten bis zum Ende, hängt bei: %s" % stuck)
	await process_frame
	_check(paused and _app.menu.visible and _texts(_app.menu).contains("Mängelbuch"), "Mängelbuch öffnet sich")
	_check(not shift.may_leave(), "Ohne Klingel keine Ausfahrt")
	var before: int = shift.clock
	_app.menu.find_child("Reparatur_bell-out", true, false).pressed.emit()
	await process_frame
	_check(shift.find(&"bell-out") == null and shift.may_leave() and shift.clock == before + 300, "Repariert, das kostet fünf Minuten")
	_check(_press(_app.menu, "Ausfahrt"), "Ausfahrt frei")
	if not await _ready(func() -> bool: return _app.driving, 40.0, "Die erste Fahrt beginnt"):
		return
	_check(shift.missed == ([&"flat-wheel"] as Array[StringName]), "Übersehen: Flachstelle")


## Im Dienst teilt die Leitstelle zu: Die Wagenwahl der Freien Fahrt gilt dort nicht.
func _choice() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	if pages.pool.size() < 2:
		return
	_app.menu._car = pages.pool[0][0]
	var seen := {}
	for seed_value in 12:
		pages.seed_value = seed_value
		pages.new_shift()
		seen[pages.shift.vehicle] = true
		_check_quiet(pages.shift.wish == &"", "Dienst %d ohne Wunsch" % seed_value)
	await process_frame
	_check(seen.size() > 1, "Trotz Wahl in der Freien Fahrt kommen verschiedene Wagen (%d)" % seen.size())
	var before := [pages.shift.vehicle, pages.shift.car_number]
	pages.shift.swap_vehicle()
	_check([pages.shift.vehicle, pages.shift.car_number] != before, "Ersatz ist ein anderer Wagen")
	pages.write()
	var back := pages.read()
	_check(back != null and back.vehicle == pages.shift.vehicle, "Der Wagen bleibt gespeichert")
	_app.menu._car = ""


## Am Endhalt: bei der Leitstelle nachfragen und Pause machen, wenn Zeit ist.
func _terminus() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	var shift := pages.shift
	_check(_press(_app.menu, "Bei der Leitstelle nachfragen"), "Nachfragen am Endhalt")
	await process_frame
	_check(_texts(_app.menu).contains("bis zur Ablösung"), "Die Leitstelle nennt den Stand: %s" % [pages.service_news()])
	_check(_press(_app.menu, "Zurück"), "Zurück zum Endhalt")
	await process_frame
	var saved := shift.clock
	var trip := pages._trip(shift.trip_id())
	shift.clock = trip.start_s - 900
	pages.show_between({})
	await process_frame
	_check(_press(_app.menu, "Pause machen"), "Bei genug Zeit gibt es eine Pause")
	await process_frame
	_check(shift.clock == trip.start_s - TvShift.PLATFORM_LEAD_S and _texts(_app.menu).contains("12 min Pause"), "Die Uhr läuft bis kurz vor die Abfahrt")
	_check(_press(_app.menu, "Zurück"), "Zurück")
	await process_frame
	_check(not _texts(_app.menu).contains("Pause machen"), "Danach ist keine Zeit für eine zweite")
	shift.clock = saved
	pages.show_between({})
	await process_frame


## Ein Finger auf der Bildschirmstelle.
func _touch(at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.position = root.get_final_transform() * at
	event.pressed = pressed
	root.push_input(event)


## Der Rundgang mit Laufstick und Handlungstaste, so wie ihn ein Spieler macht.
func _round_trip(hall: TvHallPanel) -> void:
	var foot := OnFoot.new(_app)
	var view: Object = _app.systems.rendering
	var room: Node3D = view._hall
	var side: float = room._profile.width_m.value / 2.0 + 0.75
	if view._stroll.has_gate:
		var gate: Vector3 = view._stroll.entry[1]
		if view._stroll.yard_out != Vector2.ZERO:
			var step: Vector2 = view._stroll.door_at + view._stroll.yard_out * 1.2
			_check(foot.walk_to(Vector3(step.x, 0, step.y)), "Über den Hof zur Tür")
			gate = Vector3(view._stroll.door_at.x, 0, view._stroll.door_at.y)
		var way := Vector2(gate.x - view._stroll.feet.x, gate.z - view._stroll.feet.z)
		_check(foot.use(&"gate", atan2(-way.x, -way.y)), "Die Hallentür geht von Hand auf")
	_check(foot.walk_to(room._entry[1]) and foot.walk_to(Vector3(2.4, 0, -3.4)), "Vom Eingang vor den Wagen")
	await process_frame
	_check(hall._here == &"front" and _press(hall, TvFault.CATALOG[&"wiper-out"].sign), "Der Wischer fällt vorn auf")
	_check(not room._marks[&"front"].visible and room._marks[&"roof"].visible, "Der Ring vor dem Wagen ist weg, der am Dachstand noch da")
	_check(foot.walk_to(Vector3(side + 0.3, 0, -0.9)) and foot.walk_to(Vector3(side, 0, room._door_m(1))), "Zur zweiten Tür")
	var number := -1
	_check(foot.use(&"open", PI / 2.0), "Sie geht von Hand auf")
	for i in view._stroll.doors.size():
		if view._stroll.doors[i].open > 0.99:
			number = i
	var moved: bool = number >= 0 and view._hall_tram.leaves.any(func(leaf: Array) -> bool: return leaf[5] == number and (leaf[0] as Node3D).position.distance_to(leaf[1]) > 0.3)
	_check(moved and hall._here == &"doors", "Die Türblätter fahren auf, die Tür ist zu prüfen")
	_check(foot.use(&"close", PI / 2.0), "Und wieder zu")
	_check(foot.walk_to(Vector3(side, 0, room._bogies[0])) and hall._here == &"", "Am Fahrwerk, noch im Stehen")
	_app._pad._crouch.pressed.emit()
	for i in 40:
		_app._process(1.0 / 60.0)
	_check(hall._here == &"running-gear" and view._cameras.camera.global_position.y - room.global_position.y < 0.9, "In der Hocke sieht er das Fahrwerk")
	_app._pad._crouch.pressed.emit()
	var along := signf(room._steps[1].z - room._steps[0].z)
	var up := true
	for goal: Vector3 in [Vector3(room._edge - 0.45, 0, room._steps[0].z - along), room._steps[0] - Vector3(0, 0, 0.8 * along), room._steps[1] + Vector3(0, 0, 0.35 * along)]:
		up = up and foot.walk_to(goal)
	await process_frame
	_check(up and hall._here == &"roof" and _press(hall, "Das Schleifstück ist ganz"), "Über die Treppe auf den Dachstand, dort ein falscher Alarm")
	var down := true
	for goal: Vector3 in [room._steps[0] - Vector3(0, 0, 0.9 * along), Vector3(room._edge - 0.45, 0, room._steps[0].z - along), Vector3(side, 0, room._door_m(0))]:
		down = down and foot.walk_to(goal)
	_check(down and hall.missing() == PackedStringArray(["Innenraum"]), "Hinunter und zur vorderen Tür, es fehlt nur der Innenraum")
	_check(foot.use(&"open", PI / 2.0) and foot.walk_to(Vector3(0, 0, room._door_m(0))) and hall._here == &"interior", "Tür auf und eingestiegen")
	_check(hall.missing().is_empty() and foot.walk_to(Vector3(0, 0, view._stroll.aisle.x + 0.3)), "Nach vorn zum Fahrerraum")
	_check(foot.use(&"sit", 0.0, 0.0), "Hinsetzen")
	_app._process(1.0 / 60.0)


## Aufrüsten mit jedem Wagen, nur mit Fingertipps auf das hervorgehobene Bedienelement. Der Totmann ist dabei für unterwegs ausgeschaltet.
func _desks() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	_app.settings.realistic_shift = false
	for entry: Array in pages.pool:
		pages.seed_value = 3
		pages.new_shift()
		pages.shift.choose(StringName(entry[0]))
		pages.shift.starts_in_hall = true
		pages.shift.faults = []
		pages.show_plan()
		await process_frame
		_check(_press(_app.menu, "Auf den Hof"), "%s: Knopf zum Betriebshof" % entry[1])
		if not await _ready(func() -> bool: return _app.driving and _app._hall != null, 60.0, "%s: Halle wird geladen" % entry[1]):
			return
		var hall: TvHallPanel = _app._hall
		await process_frame
		OnFoot.new(_app).sit_down()
		_check_quiet(not hall.walking(), "Sitzt am Pult")
		for window: Vector2i in [Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 720)]:
			root.size = window
			await process_frame
			await process_frame
			for item: Object in _app._cab._items:
				if item.widget == null or not item.widget.visible:
					continue
				var at: Vector2 = item.widget.get_global_rect().get_center()
				_check(not hall._panel.get_global_rect().has_point(at), "%s, %s: Das Feld verdeckt %s" % [entry[1], window, item.function])
			for function: StringName in [&"battery", &"cab-key", &"deadman"]:
				_check(_cab_item(function).widget.is_visible_in_tree(), "%s, %s: %s ist zu sehen" % [entry[1], window, function])
		var stuck := ""
		var tries := 0
		while not hall.prep.finished() and stuck == "":
			var step: StringName = hall.prep.current()
			_step(hall, 0.1)
			await process_frame
			var next: Array = hall.prep.wanted()
			if step == &"sign":
				_press(hall, "%s %s" % [pages.shift.line, hall.signs[0]])
				await process_frame
			elif next.is_empty():
				_step(hall, 4.0)
			else:
				var widget: Control = _cab_item(next[0]).widget
				_check(widget.hint.begins_with(next[1]) and _press_text(hall, next[1]), "%s: %s ist hervorgehoben" % [entry[1], next[1]])
				var at: Vector2 = widget.get_global_rect().get_center() + (Vector2(widget.size.x * 0.35, 0.0) if step == &"reverser" else Vector2.ZERO)
				_touch(at, true)
				_check(widget.finger == 3, "%s: %s nimmt den Finger an, dort liegt %s" % [entry[1], next[1], _covering(at)])
				await process_frame
				await process_frame
				_step(hall, 0.8)
				_touch(at, false)
				await create_timer(0.2).timeout
				_step(hall, 6.0)
			tries += 1
			if tries > 40:
				stuck = step
		_check(stuck == "", "%s: Aufrüsten bis zum Ende, hängt bei: %s" % [entry[1], stuck])
		await process_frame
		_app._to_start()
		await process_frame
	pages.remove()


## Bedienflächen an einer Bildschirmstelle, für die Fehlersuche.
func _covering(at: Vector2) -> String:
	return ", ".join(root.find_children("*", "Control", true, false).filter(func(c: Control) -> bool: return c.is_visible_in_tree() and c.mouse_filter == Control.MOUSE_FILTER_STOP and c.get_global_rect().has_point(at)).map(func(c: Control) -> String: return "%s %s" % [c.name, c.get_global_rect()]))


func _press_text(node: Node, begin: String) -> bool:
	return node.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text.begins_with(begin) and not b.is_queued_for_deletion())


## Zeit in der Halle: Simulation und Prüfliste.
func _step(hall: TvHallPanel, seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		_app._physics_process(1.0 / 60.0)
		hall.show_state(_state(), 1.0 / 60.0)


## Fährt den Spielerwagen mit den Regeln der KI bis zum Ende der Fahrt, als hielte jemand den Totmann. Höchstens zehn Minuten Verspätung.
func _drive() -> bool:
	var simulation: Object = _app.systems.simulation
	var wall_start := Time.get_ticks_msec()
	var trip: TvTrip = _app.systems.timetable.trip(simulation._runs[simulation._player_course].trip_id)
	# Zehn Minuten echte Verspätung am Ziel; Antrittspuffer und späte Starts
	# verändern nur die verbleibende Simulationszeit, nicht die Zielzeit.
	var limit_s := maxf(0.0, trip.end_s + 600.0 - _app._current.service_second)
	for i in roundi(limit_s * 60.0):
		var run: Object = simulation._runs[simulation._player_course]
		var now := _state()
		var command: TvDriveCommand = Driver.command(run, now, _app._current.service_second, run.gap_at - now.travelled_m, 1000.0, false, 1.0 / 60.0)
		command.headlight = true
		_app._cab.command_changed.emit(command)
		_app._physics_process(1.0 / 60.0)
		if not _app._arrived.is_empty():
			print("Ankunft ", trip.trip_id, ": ", i / 60.0, " s simuliert, ", (Time.get_ticks_msec() - wall_start) / 1000.0, " s Echtzeit")
			return true
		if i % 3600 == 0 and OS.has_environment("LAUT"):
			print(i / 60, " s ", run.phase, " v=", now.speed_mps, " Ziel ", run.target, " ", run.target_at - now.travelled_m, " Türen ", now.doors, now.doors_released, " Bord ", run.on_board, "/", run.alighting, " einst ", run.boarding, " halt ", run.hold_distance(now), " Lücke ", run.gap_at - now.travelled_m, " Zeit ", _app._current.service_second, " ab ", run.job.departure_s if run.job else -1, " tot ", now.deadman_braking, now.emergency_brake)
		if i % 600 == 0:
			await process_frame
	printerr("Simuliertes Zeitlimit für ", trip.trip_id, " überschritten: ", limit_s, " s (", (Time.get_ticks_msec() - wall_start) / 1000.0, " s Echtzeit)")
	return false


func _trips() -> void:
	var pages: TvShiftPages = _app.menu.shifts
	var shift := pages.shift
	for number in 2:
		_app.set_physics_process(false)
		_ticks(0.1)
		_check(_state().vehicle_id == shift.vehicle and _state().faults.size() == shift.faults.size(), "Fahrt %d: richtiger Wagen mit seinen Mängeln" % (number + 1))
		_check(_app.systems.simulation._rules.single_doors and _app.systems.simulation._rules.deadman == &"hold", "Strenge Regeln gelten")
		_check(await _drive(), "Fahrt %d kommt an" % (number + 1))
		if _app._arrived.is_empty():
			return
		var last := number == 1
		var command := TvDriveCommand.new()
		command.brake = 1.0
		command.doors_release = true
		command.headlight = true
		for i in 3600:
			command.doors_close = not last and _app._current.guidance.on_board == 0
			command.parking_brake = last and _app._current.guidance.on_board == 0
			_app._cab.command_changed.emit(command)
			_app._physics_process(1.0 / 60.0)
			if not _app.hud.actions.extra.is_empty() and _app.hud.actions.extra[0][1] != "Halt vorzeitig verlassen":
				break
		_app.hud.show_frame(_app._current, true)
		_check(_app._current.guidance.on_board == 0, "Am Endhalt sind alle ausgestiegen")
		var wanted := "Wagen übergeben" if last else "Zur nächsten Fahrt"      # davor kann noch „Rampe anlegen“ stehen
		_check(_press(_app.hud, "1  " + wanted) or _press(_app.hud, "2  " + wanted), "Handlung am Endhalt (%s)" % [_app.hud.actions.extra])
		await process_frame
		if not last:
			_check(_texts(_app.menu).contains("Endhalt") and shift.index == 1, "Bericht am Endhalt")
			var again := pages.read()
			_check(again != null and again.index == 1 and again.vehicle == shift.vehicle and again.reports.size() == 1, "Der Stand ist gespeichert und lesbar")
			await _terminus()
			if _aborted:
				return
			_check(_press(_app.menu, "Weiter"), "Weiter zur nächsten Fahrt")
			if not await _ready(func() -> bool: return _app.driving, 40.0, "Die nächste Fahrt beginnt"):
				return
	if _texts(_app.menu).contains("Personalausfall"):
		_check(_press(_app.menu, "Nein"), "Zusatzfahrt abgelehnt")
		await process_frame
	_check(_texts(_app.menu).contains("Schichtablösung"), "Die Ablösung ist da")
	_app.menu.find_child("Mangel_flat-wheel", true, false).button_pressed = true
	_check(_press(_app.menu, "Wagen übergeben"), "Übergabe")
	await process_frame
	_check(_texts(_app.menu).contains("Feierabend") and shift.reported.has(&"flat-wheel") and shift.missed.is_empty(), "Abrechnung, die Flachstelle ist nachgemeldet")
	_check(shift.reports.size() == 2 and shift.reports[0].score > 50, "Punkte: %s" % [shift.reports.map(func(r: Dictionary) -> int: return r.score)])
	_check(pages.read() == null, "Der Spielstand ist nach dem Dienst weg")


func _breakdown() -> void:
	_app._to_start()
	await process_frame
	var pages: TvShiftPages = _app.menu.shifts
	pages.seed_value = 5
	pages.new_shift()
	var shift := pages.shift
	shift.faults = [TvFault.new(&"converter-out")]
	shift.damage = 0.0
	shift.swap_vehicle()
	_check(shift.swaps == 1, "Wagentausch")
	shift.faults = [TvFault.new(&"converter-out")]
	pages.start_trip()
	if not await _ready(func() -> bool: return _app.driving, 40.0, "Fahrt mit gestörtem Umrichter"):
		return
	_app.set_physics_process(false)
	_ticks(1.0)
	_app.hud.show_frame(_app._current, true)
	_check(_app.hud.actions.known.has(&"converter-out") and _press(_app.hud, "2  Leitstelle rufen"), "Leitstelle lässt sich rufen")
	for i in 60:
		_ticks(1.0)
		if paused:
			break
	await process_frame
	_check(_app.menu.visible and _texts(_app.menu).contains("Ersatzwagen") and shift.broken_down == 1 and shift.index == 1, "Ersatzwagen zur nächsten Fahrt")
	pages.remove()
	_app._to_start()
	await process_frame
