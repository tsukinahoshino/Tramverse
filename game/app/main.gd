extends Node3D
## Startpunkt: Menüs, fester Takt der Simulation, Darstellung je Bild und Blicksteuerung.

## Obergrenze für das Einbinden von Kacheln je Bild, siehe contracts/budgets.android.json.
const STREAMING_BUDGET_USEC := 2000
const START_S := 36000
const VIEWS: Array[StringName] = [&"cab", &"passenger", &"chase", &"free"]
const LOOK_DEG_PER_PX := 0.16

var systems: TvComposition
var settings := TvSettings.new()
var menu := TvMenu.new()
var hud: TvHud
var view := &"cab"
var driving := false
var _city: TvCityPackage
var _package := &""
var _course := ""
var _world: Node3D
var _cab: TvCab
var _previous: TvSnapshot
var _current: TvSnapshot
var _fingers := {}


func _ready() -> void:
	set_physics_process(false)
	set_process(false)
	settings.load_file()
	menu.settings = settings
	add_child(menu)
	menu.start_pressed.connect(start)
	menu.resume_pressed.connect(resume)
	menu.restart_pressed.connect(func() -> void: start(_course))
	menu.quit_pressed.connect(_to_start)
	menu.settings_changed.connect(_apply_settings)
	menu.view_pressed.connect(next_view)
	systems = TvComposition.new()
	var found := systems.packages.installed()
	if found.is_empty():
		menu.show_error("Kein Stadtpaket gefunden. Es gehört nach game/packages, siehe docs/prototyp.md.")
		return
	menu.package = found[0]
	_package = found[0].package_id
	menu.show_loading("Stadtpaket wird geprüft …")
	await get_tree().process_frame
	await get_tree().process_frame
	_city = systems.packages.mount(_package)
	if _city == null:
		menu.show_error("Das Stadtpaket ist unvollständig oder verändert: %s" % systems.packages.verify(_package))
		return
	menu.licenses = _licenses(found[0].attribution)
	if not _build_world():
		return
	_to_start()


func _licenses(attribution: Array) -> String:
	var out := "Daten dieses Pakets\n"
	for line: String in attribution:
		out += "• %s\n" % line
	out += "\nDas Stadtpaket enthält eine aus OpenStreetMap abgeleitete Datenbank (Gleisgraph). Sie steht unter der ODbL 1.0 und liegt dem Quellpaket bei.\n"
	out += "\nProgramm\n• Godot Engine\n%s\n• SQLite, gemeinfrei\n" % Engine.get_license_text()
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
	if error == OK:
		error = systems.simulation.start(Time.get_date_string_from_system(), START_S)
	if error != OK:
		error = systems.simulation.start(String(_city.rows("SELECT valid_from FROM service LIMIT 1")[0].valid_from), START_S) if error == ERR_DOES_NOT_EXIST else error
	if error != OK:
		menu.show_error("Start fehlgeschlagen: %s" % error_string(error))
		return false
	menu.courses.clear()
	for id in systems.timetable.open_day(Time.get_date_string_from_system()):
		menu.courses.append([id, systems.timetable.course_title(id)])
	return true


func _to_start() -> void:
	driving = false
	get_tree().paused = false
	if hud:
		hud.queue_free()
		hud = null
	_build_world()
	menu.show_start()


func start(course: String) -> void:
	_course = course
	get_tree().paused = false
	menu.show_loading("Strecke wird geladen …")
	await get_tree().process_frame
	if not _build_world():
		return
	_apply_settings()
	var handle := systems.simulation.take_control(course)
	if handle < 0:
		menu.show_error("Dieser Fahrweg lässt sich nicht beginnen.")
		return
	_current = systems.simulation.snapshot()
	_previous = _current
	systems.rendering.apply(_previous, _current, 1.0)
	_cab = systems.vehicles.create_cab(handle, 0)
	if _cab:
		_cab.command_changed.connect(systems.simulation.player_command)
		systems.rendering.set_cab(course, _cab)
	view = &"cab"
	systems.rendering.set_view(view)
	systems.map.set_focus(_current.vehicles[_current.player].front, 0.0)
	while systems.map.update(20000) > 0:
		await get_tree().process_frame
	if hud:
		hud.queue_free()
	hud = TvHud.new()
	add_child(hud)
	hud.pause_pressed.connect(pause)
	hud.view_pressed.connect(next_view)
	systems.simulation.message.connect(hud.tell)
	_apply_settings()
	menu.visible = false
	driving = true
	set_physics_process(true)
	set_process(true)
	hud.toast("Hebel nach oben: fahren. Nach unten: bremsen. Ziehen dreht den Blick.", 6.0)


func pause() -> void:
	if not driving or menu.visible:
		return
	get_tree().paused = true
	menu.show_pause()


func resume() -> void:
	menu.visible = false
	get_tree().paused = false


func next_view() -> void:
	set_view(VIEWS[(VIEWS.find(view) + 1) % VIEWS.size()])


func set_view(next: StringName) -> void:
	view = next
	systems.rendering.set_view(view)
	if hud:
		hud.show_view(view)


func _apply_settings() -> void:
	systems.simulation.set_conditions(settings.rail, settings.load_share)
	systems.simulation.set_auto_switches(settings.auto_switches)
	systems.rendering.set_quality(settings.quality)
	AudioServer.set_bus_mute(0, not settings.sound)
	var scale_factor := settings.control_scale * TvSettings.device_scale()
	if _cab:
		_cab.set_layout(scale_factor, settings.lever_left)
	if hud:
		hud.set_layout(scale_factor)


func _physics_process(_delta: float) -> void:
	_previous = _current
	systems.simulation.tick()
	_current = systems.simulation.snapshot()
	var focus := maxi(_current.player, 0)
	if focus < _current.vehicles.size():
		systems.map.set_focus(_current.vehicles[focus].front, _current.vehicles[focus].speed_mps)


func _process(_delta: float) -> void:
	systems.map.update(STREAMING_BUDGET_USEC)
	systems.rendering.apply(_previous, _current, Engine.get_physics_interpolation_fraction())
	if _cab and _current.player >= 0:
		_cab.show_state(_current.vehicles[_current.player])
		_cab.show_guidance(_current.guidance, _current.service_second)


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
		if event.pressed:
			_fingers[event.index] = event.position
		else:
			_fingers.erase(event.index)
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		if _fingers.size() == 1:
			systems.rendering.steer_view(Vector2(event.relative.x, -event.relative.y) * LOOK_DEG_PER_PX * (-1.0 if view != &"chase" else -1.4), 1.0, Vector3.ZERO)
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
		elif event.physical_keycode == KEY_ESCAPE:
			pause()
