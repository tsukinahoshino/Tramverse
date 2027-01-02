extends SceneTree
## Nimmt Bilder der laufenden App auf, zum Vergleichen und für die Dokumentation. Braucht ein Fenster und Vulkan.
##
## godot --path game --resolution 1600x720 --script res://tests/app_bilder.gd -- <Zielordner> <Auftrag> …
##
## Aufträge in Reihenfolge:
##   menu:<Seite>                      Menüseite, z. B. menu:show_start oder menu:show_timetable
##   frei:<Kurs oder Nummer>           freie Fahrt beginnen
##   fahrplan:<Sekunde>                erste Fahrt der Linie 6 ab dieser Sekunde
##   arbeit:<Ende der Kennung>:<Aufgabe>:<Nummer>   Arbeitswagen, geraet schaltet sein Gerät
##   karriere:<Stufe>  depot  erkunden:<Sekunde>
##   dienst:<Zufallszahl>              Schichtdienst planen, seite:<Name> nimmt die gezeigte Menüseite auf
##   halle                             in die Halle, stelle:<Name>:<Nummer> geht zur Stelle des Rundgangs und nimmt auf, Nummer 5 ist der Fahrerstand
##   ruesten:<Schritte>                so viele Schritte des Aufrüstens als erledigt gelten lassen
##   bild:<Name>:<Weg>:<Ansicht>[:drehen:heben]   bis zur Wegmarke fahren und aufnehmen
##   befehl:<Funktion>:<Wert>          z. B. befehl:wiper:1, gilt ab dem nächsten bild
##   wetter:<clear|cloudy|rain|snow|fog>  grafik:<0..3>  verkehr:<0|1>  warten:<Sekunden>  kamera:<Ost>:<Nord>:<Höhe>:<Azimut>:<Höhenwinkel>
## Ein einfacher Regler fährt die Bahn bis zur Wegmarke, das geht schneller als in Echtzeit.

const OnFoot := preload("res://tests/on_foot.gd")
var _app: Node3D
var _command := TvDriveCommand.new()
var _out := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Gezeichnet wird nur kurz vor einer Aufnahme. Beim Laden und Warten kostet das ohne Grafikkarte die meiste Zeit.
	RenderingServer.render_loop_enabled = false
	var args := OS.get_cmdline_user_args()
	_out = args[0]
	DirAccess.make_dir_recursive_absolute(_out)
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	while not (_app.menu.visible and _app.menu.day != ""):
		await process_frame
	_app.settings.weather = &"clear"
	_app.settings.traffic = false
	_app.settings.passengers = 1
	_app.settings.daytime = 0
	_app.settings.quality = TvSettings.default_quality()
	for token in args.slice(1):
		var part := token.split(":")
		match part[0]:
			"menu":
				if not _app.menu.visible:
					_app._to_start()
				_app.menu.call(part[1])
				await _settle(6)
				await _shot("menu-%s" % part[1])
			"frei":
				var course: String = part[1]
				if course.is_valid_int():
					_app.systems.timetable.open_day(_app.menu.day)
					course = _app.systems.timetable.free_courses()[course.to_int()]
				await _begin(_app.menu.free_session(course))
			"fahrplan":
				_app.systems.timetable.open_day(_app.menu.day)
				for trip in _app.systems.timetable.trips():
					if trip.start_s >= part[1].to_int():
						await _begin(_app.menu.trip_session(trip, _app.menu.day))
						break
			"karriere":
				await _begin(_app.menu.career_session(TvMenu.CAREER[part[1].to_int()]))
			"depot":
				var session: Dictionary = _app.menu.free_session(_app.systems.timetable.free_courses()[0], &"depot")
				session.merge({"traffic": false, "passengers": 0}, true)
				await _begin(session)
			"arbeit":
				var car: Dictionary = _app.menu.facts.works.filter(func(entry: Dictionary) -> bool: return entry.id.ends_with(part[1]))[0]
				await _begin(_app.menu.work_session(car, StringName(part[2]), _app.systems.timetable.free_courses()[part[3].to_int()]))
			"dienst":
				_app.menu.shifts.seed_value = part[1].to_int()
				_app.menu.shifts.new_shift()
				_app.menu.shifts.shift.starts_in_hall = true
				await _settle(4)
			"seite":
				await _settle(4)
				await _shot(part[1])
			"halle":
				await _begin(_app.menu.shifts.hall_session())
				_app._physics_process(1.0 / 60.0)
			"dienstfahrt":
				_app.menu.shifts.shift.leave()
				await _begin(_app.menu.shifts.trip_session())
			"stelle":
				var hall: TvHallPanel = _app._hall
				var number := part[2].to_int()
				if number < TvShift.PLACES.size():        # ein Bild der Stelle, ohne hinzulaufen
					_app.systems.rendering.stroll_act(&"sit", -1)
					_app.systems.rendering.show_hall(TvShift.PLACES[number][0])
					_app._pad.visible = false
					hall._here = TvShift.PLACES[number][0]
					hall._show()
				else:
					OnFoot.new(_app).sit_down()
				for i in 30:
					_app._physics_process(1.0 / 60.0)
				await _shot(part[1])
			"ruesten":
				_app._cab._put({&"battery": 1.0, &"cab-key": 1.0, &"pantograph": 1.0, &"reverser": 1.0, &"headlight": 1.0, &"parking-brake": 0.0, &"interior-light": 1.0})
				_app._cab.command_changed.emit(_app._cab._command)
				for i in part[1].to_int():
					_app._hall.prep._next()
				for i in 300:
					_app._physics_process(1.0 / 60.0)
				await _shot("ruesten-%s" % part[1])
			"geraet":
				_app.toggle_tool()
			"erkunden":
				await _begin({"mode": &"explore", "course": "", "date": _app.menu.day, "second": part[1].to_int()})
			"bild":
				await _picture(part)
			"wetter":
				_app.settings.weather = StringName(part[1])
				if _app.driving:
					_app._apply_settings()
			"grafik":
				_app.settings.quality = part[1].to_int()
				if _app.driving:
					_app._apply_settings()
			"verkehr":
				_app.settings.traffic = part[1] == "1"
			"zeit":
				_app.settings.daytime = part[1].to_int()
			"befehl":
				_command.apply(StringName(part[1]), part[2].to_float())
			"warten":
				var until := Time.get_ticks_msec() + int(part[1].to_float() * 1000.0)
				_app.set_physics_process(true)
				while Time.get_ticks_msec() < until:
					await process_frame
				_app.set_physics_process(false)
			"kamera":
				_app.systems.rendering.look_from(part[1].to_float(), part[2].to_float(), part[3].to_float(), part[4].to_float(), part[5].to_float())
				_app.systems.map.set_focus_point(part[1].to_float(), part[2].to_float())
				while _app.systems.map.update(50000) > 0:
					await process_frame
	quit()


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	await _settle(4)
	await RenderingServer.frame_post_draw
	var path := _out.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	RenderingServer.render_loop_enabled = false
	print(path, " ", _app.systems.rendering.stats() if _app.driving else {})


func _begin(session: Dictionary) -> void:
	if not _app.menu.visible:
		_app._to_start()
	await _app.start(session)
	while not _app.driving:
		await process_frame
	_app.set_physics_process(false)
	_command = TvDriveCommand.new()
	_command.headlight = _app._poor_light()
	if session.mode != &"explore":
		_app.systems.simulation.set_auto_switches(true)
		_app.systems.simulation.player_command(_command)


func _picture(part: PackedStringArray) -> void:
	var simulation: TvSimulationApi = _app.systems.simulation
	_drive(simulation, part[2].to_float())
	_app._previous = simulation.snapshot()
	simulation.tick()
	_app._current = simulation.snapshot()
	if _app._current.player >= 0:
		_app.systems.map.set_focus(_app._current.vehicles[_app._current.player].front, 0.0)
	while _app.systems.map.update(50000) > 0:
		await process_frame
	while _app.systems.rendering._vegetation.busy():
		await process_frame
	if _app._current.player >= 0:
		_app.set_view(StringName(part[3]))
	if part.size() > 5:
		_app.systems.rendering.steer_view(Vector2(part[4].to_float(), part[5].to_float()), 1.0, Vector3.ZERO)
	if _app._order:      # Funken und Schnee brauchen etwas Anlauf
		_app._work()
		await _settle(2)
		for emitter: CPUParticles3D in _app.systems.rendering._work._emitters:
			emitter.speed_scale = 8.0
	await _settle(7)
	_app.hud._toast.visible = false
	await _shot(part[1])


func _drive(simulation: TvSimulationApi, goal: float) -> void:
	for i in 60 * 1500:
		var picture := simulation.snapshot()
		if picture.player < 0:
			return
		var now := picture.vehicles[picture.player]
		var view := picture.guidance
		if now.travelled_m >= goal:
			return
		var allowed := view.limit_kmh / 3.6
		if _app._order:
			allowed = minf(allowed, (_app._order.high_kmh - 1.0) / 3.6)
			_app._order.step(now)
		if view.next_limit_kmh > 0.0:
			allowed = minf(allowed, sqrt((view.next_limit_kmh / 3.6) ** 2 + 1.6 * maxf(view.next_limit_m - 3.0, 0.0)))
		if view.hold_m >= 0.0:
			allowed = minf(allowed, sqrt(1.4 * maxf(view.hold_m - 2.0, 0.0)))
		var gap := allowed - 0.3 - now.speed_mps
		_command.drive = clampf(gap * 0.8, 0.0, 1.0)
		_command.brake = clampf(-gap * 0.9, 0.0, 1.0)
		simulation.tick()
