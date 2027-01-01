extends SceneTree
## Echte Potsdam-Freifahrt mit Berührungen am Fahrpult:
## godot --headless --path game --script res://tests/combino_door_warning_tests.gd

var _app: Node3D
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FEHLER ", message)


func _wait(until: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while not until.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _state() -> TvVehicleState:
	return _app._current.vehicles[_app._current.player]


func _tap(id: String) -> void:
	var item := _app._cab._root.find_child(id, true, false) as Control
	var at := item.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 3
		event.position = at
		event.pressed = down
		root.push_input(event)


func _active(tram: Object, wanted: bool) -> bool:
	for lamps: Array in tram.closing_lamps:
		for lens: MeshInstance3D in lamps:
			if (lens.material_override as StandardMaterial3D).emission_enabled != wanted:
				return false
	return true


func _run() -> void:
	root.size = Vector2i(1600, 720)
	var saved := TvSettings.new()
	saved.load_file()
	var before := saved.package
	saved.package = "potsdam-current"
	saved.save_file()
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	if not await _wait(func() -> bool: return _app._city != null and _app.menu.visible and _app.menu.day != "", 30.0):
		_check(false, "Potsdam-Paket einbinden")
	else:
		_app.settings.traffic = false
		_app.settings.passengers = 0
		_app.settings.doors_by_passengers = false
		for model: String in ["vh-combino-potsdam", "vh-combino-xl-potsdam"]:
			var session: Dictionary = _app.menu.free_session("frei/pt-runde")
			session.vehicle = model
			_app.start(session)
			if not await _wait(func() -> bool: return _app.driving, 30.0):
				_check(false, "Fahrt beginnt: " + model)
				break
			_check(_state().vehicle_id == StringName(model), "Gewählter Wagen: " + model)
			var tram: Object = _app.systems.rendering._trams[_state().course_id]
			var total := 0
			for i in tram.profile.doors.size():
				var door: Dictionary = tram.profile.doors[i]
				var paths: Array = tram.profile.visual.part_nodes.doors[door.id]
				var lamps: Array = tram.closing_lamps[i]
				_check(lamps.size() == 1, "Warnleuchte pro Tür: " + door.id)
				total += lamps.size()
				for j in lamps.size():
					var leaf := tram.scene.get_node(paths[j]) as MeshInstance3D
					var bezel := (lamps[j] as Node3D).get_parent() as MeshInstance3D
					_check(bezel.get_parent() == leaf, "Warnfassung bewegt sich mit dem Türblatt")
					_check(bezel.position.y > leaf.get_aabb().end.y - 0.15, "Warnfassung oben")
					_check(bezel.position.z > leaf.get_aabb().end.z - 0.15, "Warnfassung an der Schließkante")
					var side := 1.0 if door.side == "right" else -1.0
					var outside := leaf.get_aabb().end.x if side > 0 else leaf.get_aabb().position.x
					_check(side * (bezel.position.x - outside) > 0.0 and bezel.basis.y.x * side > 0.99, "Leuchtfläche nach außen")
			_check(total == (6 if model == "vh-combino-potsdam" else 8), "Anzahl " + model)
			_check(_active(tram, false), "Zu: Warnlicht aus")
			_tap("tueren-frei")
			_check(await _wait(func() -> bool: return _state().door_opening >= 0.99, 8.0), "Alle Türen öffnen")
			_check(_active(tram, false), "Offen: Warnlicht aus")
			_tap("tueren-zu")
			_check(await _wait(func() -> bool: return _state().doors_closing and _active(tram, true), 4.0), "Schließwarnung: rote Lampen an")
			_check(await _wait(func() -> bool: return _state().door_opening > 0.1 and _state().door_opening < 0.99 and _active(tram, true), 6.0), "Während des Schließens: Lampen an")
			_check(await _wait(func() -> bool: return not _state().doors_open and _active(tram, false), 8.0), "Geschlossen: Warnlicht aus")
			print(model, ": ", total, " Warnleuchten, Öffnen/Schließen geprüft")
			_app._to_start()
			await process_frame
	_app.queue_free()
	await process_frame
	saved.load_file()
	saved.package = before
	saved.save_file()
	print(_failures, " Fehler")
	quit(1 if _failures else 0)
