extends SceneTree
## Crashtest: zufällige, aber wiederholbare Bedienung der ganzen App, siehe tests/stress/monkey.gd.
##
## godot --headless --path game --fixed-fps 20 --script res://tests/stress_tests.gd -- <Paket> [Startwert] [Sekunden]

const Monkey := preload("res://tests/stress/monkey.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var city := args[0] if args.size() > 0 else "frankfurt-oder-current"
	var chance := int(args[1]) if args.size() > 1 else 1
	var seconds := float(args[2]) if args.size() > 2 else 60.0
	root.size = Vector2i(1600, 720)
	var saved := TvSettings.new()
	saved.load_file()
	saved.package = city
	saved.auto_update = false
	saved.save_file()
	var app: Node3D = load("res://app/main.tscn").instantiate()
	root.add_child(app)
	var end := Time.get_ticks_msec() + 120000
	while app._city == null or not app.menu.visible or app.menu.day == "":
		if Time.get_ticks_msec() > end:
			printerr("FEHLER  Die App startet nicht")
			quit(1)
			return
		await process_frame
	var monkey := Monkey.new()
	monkey.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(monkey)
	monkey.begin(app, chance, seconds)
	var result: Dictionary = await monkey.done
	print("Startwert %d, %d s: %s" % [chance, int(seconds), result.counts])
	print("Fahrten: %s" % result.modes)
	for error: Dictionary in result.errors:
		printerr("FEHLER  %d× %s %s%s\n        zuvor: %s" % [error.count, error.where, error.text, error.chain, error.doing])
	print("%d verschiedene Fehler" % result.errors.size())
	paused = false
	monkey.queue_free()
	app.queue_free()
	await process_frame
	await process_frame
	quit(1 if not result.errors.is_empty() else 0)
