extends Node3D
## Startpunkt: Menüs, Spielmodi, fester Takt der Simulation, Darstellung je Bild und Blicksteuerung.

## Obergrenze für das Einbinden von Kacheln je Bild, siehe contracts/budgets.android.json.
const STREAMING_BUDGET_USEC := 2000
const VIEWS: Array[StringName] = [&"cab", &"passenger", &"chase", &"free"]
const LOOK_DEG_PER_PX := 0.16
## Freie Kamera mit der Tastatur, Meter je Sekunde.
const FLY_MPS := 30.0
const CAREER_FILE := "user://karriere.cfg"
const OPENING := "user://stadt-wird-geladen"

var systems: TvComposition
var settings := TvSettings.new()
var menu := TvMenu.new()
var hud: TvHud
var view := &"cab"
var driving := false
## Laufende Fahrt wie in TvMenu beschrieben, leer im Menü.
var session := {}
var _city: TvCityPackage
var _world: Node3D
var _cab: TvCab
## Zuletzt gegebener Befehl des Fahrerstands.
var _sent: TvDriveCommand
var _ice_told_s := -1.0
## Auftrag im Modus „Arbeitswagen“, sonst null.
var _order: TvWorkOrder
## Geräte des Arbeitswagens, null in jeder anderen Fahrt.
var _equipment: ServiceEquipmentController
var _attachment := &""
var _braked := false
## Laufender Dienst, solange eine Fahrt oder die Halle dazu gehört.
var _shift: TvShift
var _hall: TvHallPanel
var ibis: TvIbis
var _ibis_panel: TvIbisPanel
## Endhalt einer Dienstfahrt: Bericht, bis alle ausgestiegen sind.
var _arrived := {}
## Breite und Länge des Pakets, für den Sonnenstand.
var _place := Vector2.ZERO
## Zählt jeden Beginn und jedes Ende. Wer beim Laden merkt, dass die Nummer weiter ist, hört auf: Eine andere Fahrt ist dran.
var _turn := 0
var _previous: TvSnapshot
var _current: TvSnapshot
var _fingers := {}
var _fps := Label.new()
## Gang von Wagen zu Wagen: gegangene Meter, -1 ohne. _walk_marks wie TvRenderApi.start_walk().
var _walk_m := -1.0
var _walk_marks := PackedFloat64Array()
var _walk_layer: CanvasLayer
var _walk_shade: ColorRect
## Zu Fuß in der Halle: Steuerung, null sonst. _sit_anyway: Der Spieler weiß schon, dass noch Stellen offen sind.
var _pad: TvStrollPad
var _sit_anyway := false
var _coupler := TvCouplerSettings.load_or_default()


func _ready() -> void:
	set_physics_process(false)
	set_process(false)
	settings.load_file()
	_show_fps()
	_apply_display()
	menu.settings = settings
	menu.scores = _load_scores()
	add_child(menu)
	menu.start_pressed.connect(start)
	menu.resume_pressed.connect(resume)
	menu.restart_pressed.connect(func() -> void: start(session))
	menu.quit_pressed.connect(_to_start)
	menu.settings_changed.connect(_apply_settings)
	menu.view_pressed.connect(next_view)
	systems = TvComposition.new()
	var found := systems.packages.installed()
	menu.packages = systems.packages
	menu.city_pressed.connect(_switch_city)
	_start_updater()
	systems.packages.finished.connect(func(_id: StringName, error: String) -> void:
		if error == "":
			menu.works = _all_works(systems.packages.installed()))
	get_window().files_dropped.connect(menu.open_files)
	if found.is_empty():
		menu.show_packages()
		return
	var chosen: Dictionary = found[0]
	for entry in found:
		if entry.package_id == settings.package:
			chosen = entry
	menu.works = _all_works(found)
	if FileAccess.file_exists(OPENING) and FileAccess.get_file_as_string(OPENING) == chosen.package_id:
		DirAccess.remove_absolute(OPENING)
		menu.show_rescue(chosen)
		return
	await _open_city(chosen)


func _start_updater() -> void:
	menu.updater = TvUpdater.new()
	menu.updater.settings = settings
	menu.updater.closing.connect(func() -> void: get_tree().quit())
	menu.updater.changed.connect(menu.update_found)
	menu.updater.check_now_and_then()


## Bindet ein Stadtpaket ein und zeigt then oder die Startseite. Die Stadt lässt sich jederzeit wechseln.
func _open_city(chosen: Dictionary, then := Callable()) -> void:
	menu.show_loading("%s wird geladen …" % chosen.city)
	_note_opening(chosen.package_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var city := systems.packages.mount(chosen.package_id)
	if city == null:
		_note_opening("")
		menu.show_error("Das Stadtpaket ist unvollständig oder verändert: %s" % systems.packages.verify(chosen.package_id))
		return
	_city = city
	menu.enter_city(chosen)
	menu.licenses = _licenses(chosen.attribution)
	menu.facts = _facts()
	menu.shifts.pool = _pool()
	_to_start()
	if then.is_valid() and menu.timetable != null:
		then.call()
	if menu.timetable != null and settings.package != chosen.package_id:      # erst jetzt: Scheitert das Laden, gilt beim nächsten Start die alte Wahl
		settings.package = chosen.package_id
		settings.save_file()
	for i in 3:      # Die Ansicht der neuen Stadt soll schon einmal gezeichnet sein
		await get_tree().process_frame
	_note_opening("")


## Merkt sich die Stadt, die gerade geladen wird. Liegt die Notiz beim nächsten Start noch da, wurde die App dabei beendet.
func _note_opening(package_id: String) -> void:
	if package_id == "":
		DirAccess.remove_absolute(OPENING)
		return
	var file := FileAccess.open(OPENING, FileAccess.WRITE)
	if file:
		file.store_string(package_id)


func _switch_city(package_id: String, then: Callable) -> void:
	for entry in systems.packages.installed():
		if entry.package_id == package_id:
			await _open_city(entry, then)
			return


## Was die Hinweise über dieses Paket sagen dürfen, aus dem Paket selbst gelesen.
func _facts() -> Dictionary:
	var first := func(sql: String) -> Variant:
		var rows := _city.rows(sql)
		return rows[0].value if not rows.is_empty() else null
	var lines := PackedStringArray()
	for row in _city.rows("SELECT DISTINCT l.number FROM line l JOIN pattern p ON p.line_id = l.id JOIN trip t ON t.pattern_id = p.id ORDER BY l.number"):
		lines.append(row.number)
	return {
		"city": JSON.parse_string(first.call("SELECT value FROM package WHERE key = 'city'")).name,
		"lines": lines,
		"timetable_by": first.call("SELECT publisher AS value FROM source WHERE kind = 'timetable' ORDER BY id LIMIT 1"),
		"flat": first.call("SELECT max(height_m) - min(height_m) AS value FROM node") == 0.0,
		"assumed_buildings": first.call("SELECT count(*) AS value FROM building b JOIN meta m ON m.id = b.meta_id WHERE m.evidence = 'assumed'") > 0,
		"masts": 0 if _city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'mast'").is_empty() else first.call("SELECT count(*) AS value FROM mast"),
		"unconfirmed_signals": first.call("SELECT count(*) AS value FROM signal WHERE position_claim = 'unconfirmed'"),
		"roads": first.call("SELECT count(*) AS value FROM sqlite_master WHERE name = 'road_link'") > 0 and first.call("SELECT count(*) AS value FROM road_link") > 0,
		"signals": first.call("SELECT count(*) AS value FROM signal"),
		"works": _works(),
	}


## Fahrgastwagen für die Zuteilung im Schichtdienst.
func _pool() -> Array:
	var out := []
	for id in _city.vehicle_ids():
		var profile := _city.vehicle(StringName(id))
		if not profile.has("work") and profile.get("capacity") != null:
			out.append([String(id), profile.type_name.trim_suffix(" (Platzhalter)"), TvShift.parts_of(profile)])
	return out


## Arbeitswagen des Pakets, eigene vor Gästen aus anderen Städten.
func _works() -> Array:
	var city: String = JSON.parse_string(_city.rows("SELECT value FROM package WHERE key = 'city'")[0].value).name
	var out := []
	for id in _city.vehicle_ids():
		var profile := _city.vehicle(StringName(id))
		if profile.has("work"):
			out.append(_work_entry(profile, city, menu.package.package_id))
	_sort_works(out)
	return out


## Arbeitswagen aller vorhandenen Städte, jeder einmal und möglichst in seiner Heimatstadt.
func _all_works(found: Array[Dictionary]) -> Array:
	var best := {}
	for entry in found:
		if entry.epoch != "heute" or entry.fictional:
			continue
		for profile in systems.packages.vehicles(entry.package_id):
			if profile.has("work"):
				var made := _work_entry(profile, entry.city, entry.package_id)
				if not made.tasks.is_empty() and (not best.has(made.id) or best[made.id].guest):
					best[made.id] = made
	var out := best.values()
	_sort_works(out)
	return out


func _work_entry(profile: Dictionary, city: String, package_id: String) -> Dictionary:
	return {"id": profile.id, "name": profile.type_name.trim_suffix(" (Platzhalter)"), "home": profile.work.home, "guest": profile.work.home != city, "package": package_id,
		"designation": profile.work.designation, "tasks": profile.work.tasks.map(func(task: String) -> StringName: return StringName(task)).filter(func(task: StringName) -> bool: return TvWorkOrder.TASKS.has(task)),
		"from": profile.build_years.from if profile.build_years else ""}


func _sort_works(list: Array) -> void:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return [int(a.guest), a.home, a.name] < [int(b.guest), b.home, b.name])


func _licenses(attribution: Array) -> String:
	var out := "Daten dieses Pakets\n"
	for line: String in attribution:
		out += "• %s\n" % line
	out += "\nDas Stadtpaket enthält eine aus OpenStreetMap abgeleitete Datenbank (Gleisgraph). Sie steht unter der ODbL 1.0 und liegt dem Quellpaket bei.\n"
	out += "\nProgramm\n• Godot Engine\n%s\n• SQLite, gemeinfrei\n• Fotos für Oberflächen und Laub: ambientCG.com, CC0\n" % Engine.get_license_text()
	return out


## Neue Welt mit frischen Systemen. Das Paket bleibt eingebunden.
func _build_world() -> bool:
	set_physics_process(false)
	set_process(false)
	if _world:
		_world.queue_free()
		remove_child(_world)
	_world = Node3D.new()
	add_child(_world)
	var packages := systems.packages
	systems = TvComposition.new()
	systems.packages = packages
	var error := systems.open(_city, _world)
	if error != OK:
		menu.timetable = null
		menu.show_error("Start fehlgeschlagen: %s" % error_string(error))
		return false
	menu.timetable = systems.timetable
	return true


## Betriebstage des Pakets. Ohne Wahl zählt der letzte bis heute, sonst der nächste danach.
func _read_calendar() -> void:
	var today := Time.get_date_string_from_system()
	var span: Dictionary = _city.rows("SELECT min(valid_from) AS first, max(valid_to) AS last FROM service")[0]
	menu.days = systems.timetable.service_days(span.first, span.last) if span.first != null else PackedStringArray()
	var day := ""
	for candidate in menu.days:
		if candidate <= today or day == "":
			day = candidate
	menu.day = day if day != "" else today
	var spatial: Dictionary = JSON.parse_string(_city.rows("SELECT value FROM package WHERE key = 'spatial'")[0].value)
	_place = TvSun.place(spatial.origin.easting_m, spatial.origin.northing_m)
	menu.dusk_s = TvSun.evening_s(menu.day, _place.x, _place.y, -2.0)


## Dämmerung, Dunkelheit oder schlechte Sicht am Beginn der Fahrt.
func _poor_light() -> bool:
	if StringName(session.get("weather", settings.weather)) in [&"rain", &"snow", &"fog"]:
		return true
	return TvSun.position(session.date, session.second, _place.x, _place.y).x < 3.0


func _to_start() -> void:
	_turn += 1
	driving = false
	session = {}
	get_tree().paused = false
	_drop_hud()
	if not _build_world():
		return
	_read_calendar()
	menu.show_start()


func _drop_hud() -> void:
	if hud:
		hud.queue_free()
		hud = null
	_hall = null
	ibis = null
	_ibis_panel = null
	_pad = null
	_arrived = {}
	_walk_m = -1.0
	if _walk_layer:
		_walk_layer.visible = false


## Beginnt eine Fahrt. next: mode, course, date, second und je nach Modus trip, weather, traffic, passengers, level.
func start(next: Dictionary) -> void:
	var chosen := next.duplicate()
	get_tree().paused = false
	driving = false
	set_physics_process(false)
	set_process(false)
	menu.show_loading("Strecke wird geladen …")
	_turn += 1
	var mine := _turn
	await get_tree().process_frame
	if mine != _turn:
		return
	_drop_hud()
	if not _build_world():
		return
	session = chosen
	var simulation := systems.simulation
	if simulation.start(session.date, session.second) != OK:
		menu.show_error("Für diese Fahrt fehlen Fahrwege im Paket.")
		return
	var exploring: bool = session.mode == &"explore"
	var in_hall: bool = session.mode == &"hall"
	_shift = menu.shifts.shift if in_hall or session.mode == &"shift" else null
	var rules := settings.rules(session.mode)
	rules.standing_test = in_hall or session.mode == &"depot"
	rules.whole_desk = rules.standing_test or _shift != null
	simulation.set_rules(rules)
	systems.rendering.set_fleet_number((_shift.car_number if _shift.real_number else 0) if _shift else int(session.get("number", 0)))
	var handle := -1
	if not exploring:
		if session.has("trip") and not systems.timetable.select(StringName(session.course), session.trip, int(session.get("call", 0))):
			menu.show_error("Diese Fahrt fährt an dem Tag nicht.")
			return
		handle = simulation.take_control(StringName(session.course), StringName(session.get("vehicle", "")))
		if handle < 0:
			menu.show_error("Dieser Fahrweg lässt sich nicht beginnen.")
			return
	_apply_settings()
	# Wer übernimmt, findet bei wenig Licht das Fahrlicht schon an. Nicht in der Abfahrtkontrolle: Dort ist es eine Aufgabe.
	if _shift:
		simulation.set_faults(_shift.faults)
		simulation.cancel_trips(_shift.cancelled)
	simulation.set_hazards(0.0 if in_hall or exploring or not settings.traffic else float(settings.trouble) if _shift or settings.realistic else 0.0)
	if not exploring and session.mode != &"depot" and not in_hall and (_shift or _poor_light()):
		var lights := TvDriveCommand.new()
		lights.headlight = true
		simulation.player_command(lights)
	var traffic: bool = session.get("traffic", settings.traffic)
	simulation.set_traffic(traffic, traffic, session.get("passengers", settings.passengers))
	if exploring:
		_place_camera()
	_current = simulation.snapshot()
	_previous = _current
	systems.rendering.apply(_previous, _current, 1.0)
	_cab = systems.vehicles.create_cab(handle, 0) if handle >= 0 else null
	if _cab:
		_cab.set_rules(rules)
		if in_hall:
			_cab.command_changed.connect(_hall_command)
			_cab.shut_down()
		else:
			_cab.command_changed.connect(func(command: TvDriveCommand) -> void:
				_sent = command
				_drive())
		systems.rendering.set_cab(StringName(session.course), _cab)
	view = &"free" if exploring else &"cab"
	if exploring:
		var at := systems.rendering.camera_point()
		systems.map.set_focus_point(at.x, at.y)
	else:
		systems.rendering.set_view(view)
		systems.map.set_focus(_current.vehicles[_current.player].front, 0.0)
	while systems.map.update(20000) > 0:
		await get_tree().process_frame
		if mine != _turn:
			return
	hud = TvHud.new()
	hud.facts = menu.facts
	add_child(hud)
	hud.pause_pressed.connect(pause)
	hud.view_pressed.connect(next_view)
	hud.tool_pressed.connect(toggle_tool)
	hud.checked.connect(func() -> void: hud.toast("Abfahrtkontrolle abgeschlossen. Der Wagen ist einsatzbereit.", 6.0))
	hud.action_chosen.connect(_act)
	simulation.message.connect(_on_message)
	_apply_settings()
	hud.set_mode(session.mode)
	_order = TvWorkOrder.new(StringName(session.task)) if session.has("task") else null
	_equipment = null
	if _order:
		_equip(_current.vehicles[_current.player].vehicle_id)
		hud.set_work(_order)
		hud.guest = session.get("guest", "")
	if _cab and _order == null:
		_start_ibis()
	if in_hall:
		_enter_hall()
	menu.visible = false
	driving = true
	set_physics_process(true)
	set_process(true)
	if _shift and not in_hall:
		if rules.deadman == &"hold":
			hud.toast("Totmann: Beim Fahren Hebel, Pedal oder Taste Q halten.", 6.0)
		else:
			hud.toast("Linie %s nach %s" % [_shift.line, systems.timetable.trip(_shift.trip_id()).destination], 5.0)
	elif not exploring and not in_hall:
		hud.toast("Hebel nach oben: fahren. Nach unten: bremsen. Ziehen dreht den Blick." if _order == null else "%s Gerät mit Taste E oder Tipp auf die Tafel." % TvWorkOrder.TASKS[_order.task][5], 6.0)


## Halle: Panel für Rundgang und Aufrüsten. Das Tor bleibt zu, deshalb kommt kein Fahrbefehl an.
func _enter_hall() -> void:
	_ibis_panel.visible = false
	_hall = TvHallPanel.new()
	hud.add_child(_hall)
	_sit_anyway = false
	_hall.ibis = null if ibis.logged_in() else ibis
	_hall.ibis_wanted.connect(func() -> void: _ibis_panel.open())
	_hall.control_wanted.connect(func(function: StringName, label: String) -> void: _cab.point_at(function, label))
	_hall.operate_wanted.connect(func(function: StringName) -> void: _cab.operate(function))
	_hall.finished.connect(func() -> void:
		get_tree().paused = true
		systems.simulation.set_faults(_shift.faults)
		menu.shifts.show_book())
	_hall.set_layout(settings.control_scale * TvSettings.device_scale())
	_hall.begin(_shift, menu.shifts.signs())
	_cab.set_overlay(false)
	# Die Halle entsteht erst mit einem Bild, danach steht der Spieler am Eingang.
	systems.rendering.show_hall(&"front")
	systems.rendering.apply(_previous, _current, 1.0)
	var jam := _shift.find(&"door-jam")
	systems.rendering.start_stroll(jam.part if jam else -1)
	if _shift.swaps > 0:      # Wer den Wagen tauscht, ist schon im Betriebshof
		systems.rendering.stroll_act(&"inside", -1)
	# Die Ringe am Wagen erscheinen erst, wenn die Leitstelle ihn zugeteilt hat
	_hall.answered.connect(func() -> void:
		for row: Array in TvShift.PLACES:
			systems.rendering.mark_place(row[0], true))
	_hall.place_seen.connect(func(place: StringName) -> void: systems.rendering.mark_place(place, false))
	_pad = TvStrollPad.new()
	_pad.acted.connect(_on_foot)
	_pad.number_pressed = _hall.toggle
	hud.add_child(_pad)
	hud.move_child(_pad, 0)
	_pad.look_speed = settings.look_speed
	_pad.set_layout(settings.control_scale * TvSettings.device_scale())
	var track := ""
	for row in _city.rows("SELECT value FROM package WHERE key = 'depot'"):        # nur Städte mit nachgebauter Halle
		var depot: Dictionary = JSON.parse_string(row.value)
		var number: Variant = depot.tracks[int(depot.stand.track)].get("number")
		if number != null:
			track = str(int(number))
		hud.toast(String(depot.name), 5.0)
	_hall.ring(menu.shifts.call_text(track), "%s%s" % [_shift.car_title(), "" if track == "" else " · Gleis %s" % track])


## Handlungstaste zu Fuß: Türen, Hocke, Fahrersitz.
func _on_foot(action: StringName, door: int) -> void:
	if action != &"sit":
		systems.rendering.stroll_act(action, door)
		return
	var open := _hall.missing()
	if not open.is_empty() and not _sit_anyway:
		_sit_anyway = true
		hud.toast("Noch nicht angesehen: %s. Noch einmal drücken, um trotzdem aufzurüsten." % ", ".join(open), 6.0)
		return
	systems.rendering.stroll_act(&"sit", -1)
	_pad.queue_free()
	_pad = null
	for row: Array in TvShift.PLACES:
		systems.rendering.mark_place(row[0], false)
	_hall.sit_down()
	systems.rendering.show_hall(&"cab")
	_cab.set_overlay(true)
	_ibis_panel.visible = true


## Bordrechner einrichten. Am PC meldet sich der Fahrer selbst an, am Handy und in Aufgaben ist das schon geschehen.
func _start_ibis() -> void:
	var by_hand: bool = settings.ibis_by_hand() and session.mode in [&"free", &"timetable", &"shift", &"hall"]
	var trip := systems.timetable.trip(_current.guidance.trip_id) if _current.guidance else null
	if trip == null:
		return
	ibis = TvIbis.new()
	ibis.signed_on.connect(_on_signed.bind(true))
	ibis.signed_off.connect(_on_signed.bind(false))
	ibis.announced.connect(func(text: String) -> void: hud.toast(text, 4.0))
	ibis.begin(systems.timetable, systems.simulation, StringName(session.course), trip, not by_hand or _shift != null and _shift.signed_on == trip.course_id)
	_ibis_panel = TvIbisPanel.new()
	hud.add_child(_ibis_panel)
	_ibis_panel.begin(ibis)
	_ibis_panel.set_classic(_desk(_current.vehicles[_current.player].vehicle_id) == "combino_erfurt")
	_ibis_panel.set_tiles(_current.vehicles[_current.player].vehicle_id == &"vh-skoda-48t")
	_ibis_panel.side_requested.connect(func(side: StringName) -> void: _cab.operate(StringName("switch-" + side)))
	_cab.show_device(_ibis_panel.picture())
	hud.offer_device(by_hand)
	hud.device_pressed.connect(_toggle_ibis)
	_apply_settings()


## Form des Pults nach cab.schema.json. Pakete vor Vertrag 1.14.0 kennen die der Erfurter Combinos noch nicht.
func _desk(vehicle_id: StringName) -> String:
	var cabs: Array = _city.vehicle(vehicle_id).get("cabs", [])
	var desk: String = _city.cab(StringName(cabs[0].cab_id)).get("desk", "standard") if not cabs.is_empty() else "standard"
	return "combino_erfurt" if vehicle_id == &"vh-combino-advanced-erfurt" else desk


func _on_signed(on: bool) -> void:
	systems.simulation.set_auto_switches(settings.auto_switches and on)
	if _shift and _current.guidance:
		var trip := systems.timetable.trip(_current.guidance.trip_id)
		_shift.signed_on = trip.course_id if on and trip else &""


func _toggle_ibis() -> void:
	if _ibis_panel and settings.ibis_by_hand() and _ibis_panel.visible:
		_ibis_panel.open(not _ibis_panel.is_open())


## Trifft der Finger das kleine Gerät am Pult?
func _on_device(at: Vector2) -> bool:
	var camera := get_viewport().get_camera_3d()
	var corners := _cab.device_corners() if _cab and _ibis_panel and view == &"cab" else PackedVector3Array()
	if camera == null or corners.is_empty():
		return false
	var shape := PackedVector2Array()
	for corner in corners:
		if camera.is_position_behind(corner):
			return false
		shape.append(camera.unproject_position(corner))
	return Geometry2D.is_point_in_polygon(at, shape)


func _hall_command(command: TvDriveCommand) -> void:
	var held := command.copy()
	held.drive = 0.0
	if _hall:
		_hall.prep.cab_key = command.cab_key
	systems.simulation.player_command(held)


## Handlung aus der Liste links im Bild.
func _act(action: StringName, value: int) -> void:
	if _current == null or _current.player < 0:
		return
	match action:
		&"leave_stop":
			_end_shift_trip()
		&"bypass":
			var state := _current.vehicles[_current.player]
			if value >= state.faults.size():           # Hat sich seit dem Antippen erledigt.
				return
			var id := state.faults[value].id
			if _shift:
				_shift.report(id, &"road")
			if systems.simulation.act(action, value):
				hud.toast("Umrichter läuft wieder an" if id == &"converter-out" else "Überbrückt. Der Mangel steht im Wagenbuch.", 3.0)
			else:
				hud.toast("Das hat nicht geklappt. Noch einmal versuchen.", 3.0)
		&"walk":
			_start_walk()
		_:
			systems.simulation.act(action, value)


## Aussteigen, am Zug entlanggehen und im anderen Wagen wieder einsteigen.
func _start_walk() -> void:
	if _cab == null or _walk_m >= 0.0 or _current.guidance == null or _current.guidance.walk == &"":
		return
	_begin_walk(systems.rendering.start_walk(_current.vehicles[_current.player].course_id, _current.guidance.walk))


func _begin_walk(marks: PackedFloat64Array) -> bool:
	if marks.is_empty():
		return false
	_walk_marks = marks
	_walk_m = 0.0
	_cab.set_overlay(false)
	hud.visible = false
	if _walk_layer == null:
		_walk_layer = CanvasLayer.new()
		_walk_layer.layer = 5
		_walk_shade = ColorRect.new()
		_walk_shade.color = Color(0, 0, 0, 0)
		_walk_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_walk_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_walk_layer.add_child(_walk_shade)
		var skip := TvLook.button("Überspringen", _end_walk)
		skip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 28)
		_walk_layer.add_child(skip)
		add_child(_walk_layer)
	_walk_layer.visible = true
	_walk_on(0.0)
	return true


func _walk_on(delta: float) -> void:
	_walk_m = minf(_walk_m + _coupler.walk_mps * delta, _walk_marks[0])
	systems.rendering.walk_to(_walk_m)
	# An den Türen wird es kurz dunkel, die Türen selbst bleiben zu.
	var door := minf(absf(_walk_m - _walk_marks[1] - 0.6), absf(_walk_m - _walk_marks[2] + 0.6))
	_walk_shade.color.a = clampf(1.4 - door, 0.0, 1.0)
	if _walk_m >= _walk_marks[0]:
		_end_walk()


func _end_walk() -> void:
	if _walk_m < 0.0:
		return
	_walk_m = -1.0
	_walk_layer.visible = false
	if systems.simulation.act(&"change_car"):
		_current = systems.simulation.snapshot()
		_previous = _current
		systems.rendering.apply(_previous, _current, 1.0)
		_drive()
	systems.rendering.walk_to(-1.0)
	systems.rendering.set_view(view)
	_cab.set_overlay(view == &"cab")
	hud.visible = true


## Dienstfahrt am Endhalt: erst alle aussteigen lassen, dann geht es weiter.
func _wait_at_end() -> void:
	var state := _current.vehicles[_current.player]
	var last := _shift.index + 1 >= _shift.trip_ids.size()
	if hud.actions.extra.is_empty():
		hud.toast("Endhalt. Alle aussteigen lassen%s." % (", Feststellbremse anziehen, Fahrerstand aus" if last else " und Türen schließen"), 7.0)
	var empty := _current.guidance == null or _current.guidance.on_board == 0
	var ready := empty and (state.parking_brake if last else not state.doors_open)
	hud.actions.extra = [[&"leave_stop", "Wagen übergeben" if last else "Zur nächsten Fahrt"]] if ready else [[&"leave_stop", "Halt vorzeitig verlassen"]]


func _end_shift_trip() -> void:
	if _arrived.is_empty():
		return
	var report := _arrived
	var state := _current.vehicles[_current.player]
	if _current.guidance and _current.guidance.on_board > 0:       # Leute im Wagen gelassen
		report.score = maxi(int(report.score) - 15, 0)
	_arrived = {}
	get_tree().paused = true
	_shift.finish_trip(report, state, floori(_current.service_second))
	_after_trip(report)


func _after_trip(report: Dictionary) -> void:
	if not _shift.done():
		menu.shifts.show_between(report)
	elif _shift.extra != &"" and _shift.extra_state == 0 and not report.get("abandoned", false):
		menu.shifts.show_extra(_after_trip.bind(report))
	else:
		menu.shifts.show_relief()


## Panne oder schwerer Unfall im Dienst.
func _strand(report: Dictionary, text: String) -> void:
	get_tree().paused = true
	_shift.abandon(report, floori(_current.service_second))
	menu.shifts.show_stranded(text)


## Geräte des übernommenen Arbeitswagens anlegen.
func _equip(vehicle_id: StringName) -> void:
	var data: Dictionary = _city.vehicle(vehicle_id)
	_equipment = ServiceEquipmentController.new(TramVehicleProfile.from_vehicle(data))
	_equipment.told.connect(func(text: String) -> void: hud.toast(text, 5.0))
	_equipment.faults_changed.connect(func(faults: Array[TvFault]) -> void: systems.simulation.set_faults(faults))
	_attachment = &""
	_braked = false
	for item: Dictionary in data.work.get("attachments", []):
		if item.tasks.has(String(_order.task)):
			_attachment = StringName(item.kind)
	systems.rendering.show_attachment(_attachment, 0.0)


## Befehl an den Wagen. Zieht das Fahrlehrerpult die Bremse, gilt sie vor dem Hebel.
func _drive() -> void:
	var command := _sent if _sent else TvDriveCommand.new()
	if _equipment and _equipment.brake_pulled:
		command = command.copy()
		command.emergency_brake = true
	if _walk_m >= 0.0:       # niemand am Pult
		command = command.copy()
		command.drive = 0.0
		command.parking_brake = true
	systems.simulation.player_command(command)


## Schaltet das Gerät des Arbeitswagens.
func toggle_tool() -> void:
	if _order and driving:
		var on := not _order.active
		var state := _current.vehicles[_current.player]
		if _attachment == &"snowplow" and not _equipment.set_snowplow(on, state) or _order.task == &"driver_training" and not _equipment.set_instructor(on, state) \
				or _order.task == &"rail_grinding" and not _equipment.set_grinder(on):
			return
		_order.active = on
		hud.toast("%s %s" % [_order.tool_name, "ein" if _order.active else "aus"], 1.6)


## Auftrag mitschreiben. Ist er fertig und der Wagen steht, folgt der Bericht.
func _work() -> void:
	var state := _current.vehicles[_current.player]
	_equipment.step(state, 1.0 / Engine.physics_ticks_per_second)
	if _braked != _equipment.brake_pulled:
		_braked = _equipment.brake_pulled
		_drive()
	if _attachment:
		systems.rendering.show_attachment(_attachment, _equipment.plow_drop)
	if _order.step(state):
		hud.toast("%s: Auftrag erledigt. Anhalten beendet ihn." % _order.title, 5.0)
	if _order.task == &"wire_deicing" and _sent:
		_sent.deicing = _order.active       # das Gerät des Arbeitswagens enteist den Draht auch für die Bahnen danach
	systems.rendering.set_work(_order.task if _order.working(state) else &"")
	if _order.finished() and absf(state.speed_mps) < 0.05:
		_finish_trip(systems.simulation.trip_report())


## Freie Kamera schräg über der ersten Haltestelle.
func _place_camera() -> void:
	var duty := systems.timetable.duty(StringName(systems.timetable.free_courses()[0]), session.second)
	var row: Dictionary = _city.rows("SELECT stop_segment, stop_at_m FROM platform WHERE id = ?", [String(duty.next_platform_id)])[0]
	var spot := systems.track.sample(PackedFloat64Array([systems.track.segment_index(row.stop_segment), row.stop_at_m]))
	systems.rendering.look_from(spot[0] - 45.0, spot[1] - 45.0, spot[2] + 40.0, 45.0, -30.0)
	systems.simulation.set_focus(spot[0], spot[1])


func _on_message(kind: StringName, data: Dictionary) -> void:
	# Ein Arbeitswagen bedient keine Haltestellen.
	if _order and (kind == &"stop_missed" or kind == &"stop_arrival" or data.get("code", &"") in [&"missed", &"early", &"doors"]):
		return
	if _hall:
		return
	if kind == &"crash" and _shift:
		_shift.crashes += 1
	if kind == &"stop_departure" and ibis:
		ibis.leave_stop()
	if kind == &"trip_end":
		if _shift:
			_arrived = data.report
		else:
			_finish_trip(data.report)
	elif kind == &"person":
		_person(data)
	elif kind == &"stranded":
		if _shift:
			_strand(data.report, "Der Wagen fährt nicht weiter. Die Werkstatt schleppt ihn ab.")
		else:
			get_tree().paused = true
			menu.show_report(data.report, false, session.mode, false, "Wagen liegen geblieben")
	elif kind == &"derailed" and _shift:
		_strand(data.report, "Der Wagen ist entgleist. Die Unfallhilfe gleist ihn wieder ein, du fährst mit einem anderen weiter.")
	elif kind == &"derailed":
		get_tree().paused = true
		menu.show_report(data.report, false, session.mode, true)
	elif hud:
		hud.tell(kind, data)


## Personenunfall: Das Bild blendet ab, gezeigt wird nichts. Die Fahrt endet hier.
func _person(data: Dictionary) -> void:
	get_tree().paused = true
	if _shift:
		_shift.crashes += 1
		_shift.abandon(data.report, floori(_current.service_second))
		menu.shifts.show_stranded("Personenunfall. Der Rettungsdienst ist da, die Strecke ist gesperrt. Du wirst abgelöst und betreut, die Fahrt endet hier.")
	else:
		menu.show_report(data.report, false, session.mode, false, "Personenunfall, Fahrt beendet")
	menu.fade_in()


## Fahrtabschluss: Punkte merken und Bericht zeigen.
func _finish_trip(report: Dictionary) -> void:
	if session.mode == &"career":
		var id: String = session.level
		menu.scores[id] = maxi(int(menu.scores.get(id, 0)), int(report.score))
		_save_scores()
	var more: bool = session.mode != &"career" and systems.timetable.duty(StringName(session.course), floori(_current.service_second)) != null
	get_tree().paused = true
	if _order:
		menu.show_work_report(_order.report().merged(_equipment.report()), report, more and not _order.finished())
		return
	menu.show_report(report, more, session.mode)


func _load_scores() -> Dictionary:
	var file := TvSafeFile.read_config(CAREER_FILE)
	var out := {}
	if file:
		for id in file.get_section_keys("punkte") if file.has_section("punkte") else PackedStringArray():
			out[id] = clampi(TvSafeFile.take(file, "punkte", id, 0), 0, 100)
	return out


func _save_scores() -> void:
	var file := ConfigFile.new()
	for id: String in menu.scores:
		file.set_value("punkte", id, menu.scores[id])
	var problem := TvSafeFile.write(CAREER_FILE, file.encode_to_text())
	if problem != OK:
		push_error("Punktestand nicht gespeichert (%s), der vorige bleibt" % error_string(problem))


func pause() -> void:
	if not driving or menu.visible:
		return
	get_tree().paused = true
	menu.show_pause(session.mode)


func resume() -> void:
	menu.visible = false
	get_tree().paused = false


func next_view() -> void:
	if not session.get("mode") in [&"explore", &"hall"]:
		set_view(VIEWS[(VIEWS.find(view) + 1) % VIEWS.size()])


func set_view(next: StringName) -> void:
	view = next
	systems.rendering.set_view(view)
	if hud:
		hud.show_view(view)


## Bildrate, Fenster und Ton. Gilt auch auf der Startseite, ohne geladene Stadt.
func _apply_display() -> void:
	Engine.max_fps = settings.max_fps
	AudioServer.set_bus_mute(0, settings.volume <= 0.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(settings.volume, 0.001)))
	_fps.visible = settings.show_fps
	if OS.has_feature("mobile") or DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	var mode := DisplayServer.window_get_mode()
	var full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if full != settings.fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)


## Zähler oben in der Mitte, auch über dem Menü.
func _show_fps() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	_fps.add_theme_font_size_override("font_size", 16)
	_fps.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_fps.add_theme_constant_override("outline_size", 5)
	_fps.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 4)
	_fps.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(_fps)
	add_child(layer)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.timeout.connect(func() -> void: _fps.text = "%d FPS" % Engine.get_frames_per_second())
	layer.add_child(timer)


func _apply_settings() -> void:
	systems.simulation.set_weather(session.get("weather", settings.weather))
	systems.simulation.set_auto_switches(settings.auto_switches and (ibis == null or ibis.logged_in()))
	systems.simulation.set_priority_radio(ibis == null or ibis.logged_in())
	systems.rendering.set_quality(settings.quality)
	systems.rendering.set_picture(settings.render_scale, settings.brightness)
	_apply_display()
	var scale_factor := settings.control_scale * TvSettings.device_scale()
	if _cab:
		_cab.set_layout(scale_factor, settings.lever_left)
	if hud:
		hud.set_layout(scale_factor)
	if _hall:
		_hall.set_layout(scale_factor)
	if _pad:
		_pad.set_layout(scale_factor)
		_pad.look_speed = settings.look_speed
	if _ibis_panel:
		_ibis_panel.set_layout(scale_factor)


func _physics_process(_delta: float) -> void:
	_previous = _current
	systems.simulation.tick()
	_current = systems.simulation.snapshot()
	if _current.player >= 0:
		var player := _current.vehicles[_current.player]
		systems.map.set_focus(player.front, player.speed_mps)
		if _order:
			_work()
		if player.wire_frozen and not player.wire_contact and not player.deicing and player.pantograph_lift >= 1.0 and _current.service_second > _ice_told_s:
			_ice_told_s = _current.service_second + 45.0
			hud.toast("Eis am Fahrdraht: Der Strom setzt kurz aus. Enteisung mit Taste N oder der Schneeflocke einschalten.", 5.0)
		if not _arrived.is_empty():
			_wait_at_end()
	elif _current.tick % 15 == 0:
		var at := systems.rendering.camera_point()
		systems.simulation.set_focus(at.x, at.y)
		systems.map.set_focus_point(at.x, at.y)


func _process(delta: float) -> void:
	systems.map.update(STREAMING_BUDGET_USEC)
	if _walk_m >= 0.0 and not get_tree().paused:
		_walk_on(delta)
	if _pad and _hall and not get_tree().paused:
		var on_foot := systems.rendering.stroll(_pad.move(), _pad.take_turn(), _pad.run(), delta)
		_pad.show_view(on_foot)
		_hall.show_stroll(on_foot)
	systems.rendering.apply(_previous, _current, Engine.get_physics_interpolation_fraction())
	if _cab and _current.player >= 0:
		_cab.show_state(_current.vehicles[_current.player])
		var guidance := _current.guidance
		if ibis:
			var state := _current.vehicles[_current.player]
			_ibis_panel.standing = state.speed_mps == 0.0
			ibis.power(state.battery_v > 0.0)
			ibis.follow(guidance, _shift.clock if _hall else _current.service_second)
			guidance = ibis.filter(guidance)
		_cab.show_guidance(null if _hall else guidance, _shift.clock if _hall else _current.service_second)
		_cab.show_mirror(systems.rendering.mirror())
	if _hall and _current.player >= 0 and not get_tree().paused:
		_hall.show_state(_current.vehicles[_current.player], delta)
	if hud:
		hud.show_frame(_current, session.get("passengers", settings.passengers) > 0)
	if session.get("mode") == &"explore" and not get_tree().paused:
		var move := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), 0.0,
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		if move != Vector3.ZERO:
			systems.rendering.steer_view(Vector2.ZERO, 1.0, move * FLY_MPS * delta)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			pause()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if menu.visible:
				menu.go_back()
			else:
				pause()


## Finger, die keine Bedienfläche treffen, drehen den Blick. Zwei Finger zoomen, in der freien Kamera verschieben sie auch.
func _unhandled_input(event: InputEvent) -> void:
	if not driving:
		return
	if event is InputEventScreenTouch:
		if event.pressed and _on_device(event.position):
			_toggle_ibis()
		elif event.pressed:
			_fingers[event.index] = event.position
		else:
			_fingers.erase(event.index)
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		if _fingers.size() == 1:
			# Nach oben wischen heißt nach oben schauen. In der Verfolgeransicht sinkt dafür die Kamera, deshalb das andere Vorzeichen.
			var turn := Vector2(-event.relative.x, -event.relative.y) if view != &"chase" else Vector2(-event.relative.x, event.relative.y) * 1.4
			systems.rendering.steer_view(turn * LOOK_DEG_PER_PX * settings.look_speed, 1.0, Vector3.ZERO)
		elif _fingers.size() == 2:
			var other: Vector2 = _fingers.values()[0] if _fingers.keys()[1] == event.index else _fingers.values()[1]
			var before: float = (_fingers[event.index] as Vector2).distance_to(other)
			var after: float = event.position.distance_to(other)
			systems.rendering.steer_view(Vector2.ZERO, after / maxf(before, 1.0), Vector3(-event.relative.x, event.relative.y, 0) * 0.02)
		_fingers[event.index] = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		systems.rendering.steer_view(Vector2.ZERO, 1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12, Vector3.ZERO)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_C:
			next_view()
		elif event.physical_keycode == KEY_K:
			_toggle_ibis()
		elif event.physical_keycode == KEY_E:
			toggle_tool()
		elif event.is_action(&"kuppeln") and _current and _current.player >= 0:
			systems.simulation.act(&"couple")
		elif event.physical_keycode == KEY_ESCAPE:
			pause()
