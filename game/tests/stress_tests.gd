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
	# Der erste Startwert prüft den Laufstick auch auf Rechnern ohne Touchscreen.
	if chance == 1 and not await _walk(app, chance):
		printerr("FEHLER  Rundgang mit dem Laufstick")
		app.queue_free()
		await process_frame
		quit(1)
		return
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


func _walk(app: Node3D, seed_value: int) -> bool:
	var pages: TvShiftPages = app.menu.shifts
	pages.show_choice()
	pages.seed_value = seed_value
	pages.new_shift()
	if pages.shift == null:
		return false
	pages.shift.starts_in_hall = true
	app.start(pages.hall_session())
	var deadline := Time.get_ticks_msec() + 120000
	while not app.driving or app._pad == null:
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	var pad: TvStrollPad = app._pad
	var touch := pad.by_touch
	pad.by_touch = true
	var walk: Object = app.systems.rendering._stroll
	if walk == null:
		return false
	var start := Vector2(walk.feet.x, walk.feet.z)
	var farthest := 0.0
	var moved := 0
	var dice := RandomNumberGenerator.new()
	dice.seed = seed_value
	var origin := pad.size * Vector2(0.18, 0.65)
	for i in 12:
		var press := InputEventScreenTouch.new()
		press.position = origin
		press.pressed = true
		root.push_input(press, true)
		var drag := InputEventScreenDrag.new()
		drag.relative = Vector2.RIGHT.rotated(dice.randf_range(0.0, TAU)) * dice.randf_range(60.0, 130.0)
		drag.position = origin + drag.relative
		root.push_input(drag, true)
		var expected := Vector2(drag.relative.x, -drag.relative.y).normalized()
		if pad.move().normalized().dot(expected) < 0.99:
			return false
		var before := Vector2(walk.feet.x, walk.feet.z)
		for frame in 5:
			await process_frame
			if not walk.feet.is_finite():
				return false
			farthest = maxf(farthest, start.distance_to(Vector2(walk.feet.x, walk.feet.z)))
		var displacement := Vector2(walk.feet.x, walk.feet.z) - before
		if displacement.dot(Vector2(expected.x, -expected.y).rotated(-walk.yaw)) > 0.01:
			moved += 1
		var release := InputEventScreenTouch.new()
		release.position = drag.position
		root.push_input(release, true)
		if pad.move() != Vector2.ZERO:
			return false
	pad.by_touch = touch
	# Wände und Wagen können einzelne Wege versperren.
	print("Laufstick: 12 Richtungen, %d Wege, horizontal bis %.2f m vom Start" % [moved, farthest])
	return moved >= 6 and farthest > 0.1
