extends SceneTree
## Nimmt Bilder der laufenden App auf, zum Vergleichen und für die Dokumentation. Braucht ein Fenster und Vulkan.
##
## godot --path game --resolution 1600x720 --script res://tests/app_bilder.gd -- <Zielordner> <Kurs> <Weg:Ansicht[:drehen:heben[:schiene]]> …
## Beispiel: … -- /tmp/bilder frei/pt-ring-uhrzeigersinn 0:cab 345:chase:30:5 520:cab:0:0:rain
## Ein einfacher Regler fährt die Bahn bis zur Wegmarke, das geht schneller als in Echtzeit.

var _app: Node3D
var _command := TvDriveCommand.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_app = load("res://app/main.tscn").instantiate()
	root.add_child(_app)
	while _app.menu.courses.is_empty():
		await process_frame
	await _app.start(args[1])
	_app.set_physics_process(false)
	var simulation: TvSimulationApi = _app.systems.simulation
	simulation.set_auto_switches(true)
	simulation.player_command(_command)
	for token in args.slice(2):
		var part := token.split(":")
		simulation.set_conditions(StringName(part[4]) if part.size() > 4 else &"dry", 0.3)
		_drive(simulation, part[0].to_float())
		_app._previous = simulation.snapshot()
		simulation.tick()
		_app._current = simulation.snapshot()
		_app.systems.map.set_focus(_app._current.vehicles[0].front, 0.0)
		while _app.systems.map.update(50000) > 0:
			await process_frame
		_app.set_view(StringName(part[1]))
		if part.size() > 3:
			_app.systems.rendering.steer_view(Vector2(part[2].to_float(), part[3].to_float()), 1.0, Vector3.ZERO)
		for i in 8:
			await process_frame
		_app.hud._toast.visible = false
		await RenderingServer.frame_post_draw
		var path := args[0].path_join("%s-%s.png" % [part[0], part[1]])
		root.get_texture().get_image().save_png(path)
		print(path, " ", _app.systems.rendering.stats())
	quit()


func _drive(simulation: TvSimulationApi, goal: float) -> void:
	for i in 60 * 1500:
		var picture := simulation.snapshot()
		var now := picture.vehicles[picture.player]
		var view := picture.guidance
		if now.travelled_m >= goal:
			return
		var allowed := view.limit_kmh / 3.6
		if view.next_limit_kmh > 0.0:
			allowed = minf(allowed, sqrt((view.next_limit_kmh / 3.6) ** 2 + 1.6 * maxf(view.next_limit_m - 3.0, 0.0)))
		var gap := allowed - 0.3 - now.speed_mps
		_command.drive = clampf(gap * 0.8, 0.0, 1.0)
		_command.brake = clampf(-gap * 0.9, 0.0, 1.0)
		simulation.tick()
