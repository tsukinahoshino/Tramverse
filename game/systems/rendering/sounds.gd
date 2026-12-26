extends Node
## PLATZHALTERTÖNE, gerechnet von tools/godot/make_sounds.py. Keine Aufnahme eines echten Fahrzeugs.
##
## Dauertöne laufen als Schleife, ihre Lautstärke und Tonhöhe folgen dem Zustand des Wagens. Kurze Töne werden angestoßen.

const FOLDER := "res://systems/rendering/sounds/"
const LOOPS := ["rollen_tief", "rollen_hoch", "motor", "getriebe", "quietschen", "sand", "schleifen", "wind", "regen"]
const SILENT_DB := -60.0
## Abstand der Achsen im Drehgestell für den Doppelschlag an Weichen.
const AXLES_M := 1.85
## Enge Bögen quietschen, trocken und oberhalb von Schritttempo.
const SQUEAL_RADIUS_M := 42.0

var _loops := {}             # Name -> AudioStreamPlayer
var _shots := {}             # Name -> AudioStreamPlayer
var _level := {}             # Name -> Lautstärke 0..1, geglättet
var _next_ring := 0.0
var _next_chime := 0.0
var _next_tick := 0.0
var _opening := 0.0
var _doors := PackedFloat64Array()
var _ways := {}
var _next_alarm := 0.0
var _held := true
var _knocks := -1
var _echoes: Array[Vector2] = []      # Zeitpunkt und Lautstärke in dB der zweiten Achse
var _course := &""
## Laufendes Gerät eines Arbeitswagens, siehe work_view.gd.
var work := &""


func _init() -> void:
	for name: String in LOOPS:
		var stream: AudioStreamWAV = load(FOLDER + name + ".wav").duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
		_loops[name] = _player(stream)
		_level[name] = 0.0
	for name: String in ["schlag_1", "schlag_2", "schlag_3", "glocke", "tuer", "tuer_zu", "warnton", "totmann", "bremse", "blinker"]:
		_shots[name] = _player(load(FOLDER + name + ".wav"))
	for name: String in ["schlag_1", "schlag_2", "schlag_3"]:
		_shots[name].max_polyphony = 4


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var made := AudioStreamPlayer.new()
	made.stream = stream
	add_child(made)
	return made


func _shot(name: String, volume_db: float, pitch := 1.0) -> void:
	var player: AudioStreamPlayer = _shots[name]
	if not player.is_inside_tree():
		return
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


## level 0..1 linear, wird geglättet, damit nichts knackt.
func _loop(name: String, level: float, pitch := 1.0) -> void:
	var player: AudioStreamPlayer = _loops[name]
	var delta := player.get_process_delta_time() if player.is_inside_tree() else 0.0
	_level[name] = lerpf(_level[name], clampf(level, 0.0, 1.5), 1.0 - exp(-9.0 * delta))
	var volume := linear_to_db(maxf(_level[name], 0.0001))
	player.pitch_scale = clampf(pitch, 0.1, 4.0)
	player.volume_db = volume
	if volume <= SILENT_DB:
		player.stop()
	elif not player.playing and player.is_inside_tree():
		player.play()


func follow(state: TvVehicleState, view: StringName, weather := &"clear") -> void:
	var inside := view == &"cab" or view == &"passenger"
	var wet := weather == &"rain" or weather == &"snow"
	_loop("regen", (0.16 if inside else 0.10) if weather == &"rain" else 0.0)
	if state == null:
		for name: String in LOOPS:
			if name != "regen":
				_loop(name, 0.0)
		return
	var now := Time.get_ticks_msec() / 1000.0
	if state.course_id != _course:       # anderer Wagen: Zähler und Türen nicht als Ereignis werten
		_course = state.course_id
		_knocks = state.knocks
		_opening = state.door_opening
		_doors = state.doors
		_ways.clear()
		_held = state.stop_brake
	_run(state, inside, wet)
	_events(state, inside, now)


func _run(state: TvVehicleState, inside: bool, wet: bool) -> void:
	var speed := absf(state.speed_mps)
	var going := smoothstep(0.15, 1.2, speed)
	var muffled := 0.7 if inside else 1.0
	# Draußen sind die Räder heller zu hören, drinnen dröhnt der Wagenkasten.
	_loop("rollen_tief", going * (0.10 + minf(speed / 16.0, 1.0) * 0.42) * (1.0 if inside else 0.7), 0.72 + speed * 0.022)
	_loop("rollen_hoch", going * minf(speed / 15.0, 1.0) ** 1.3 * 0.40 * muffled, 0.70 + speed * 0.026)
	_loop("wind", minf(speed / 18.0, 1.0) ** 2 * (0.10 if inside else 0.05))
	var effort := clampf((absf(state.traction_n) + state.brake_electric_n) / 55000.0, 0.0, 1.0)
	# Umrichter: beim Anfahren steigt der Ton in Gängen, wie es Schaltmuster tun. Reine Klangwahl.
	var step := 1.0
	for edge: float in [2.4, 5.2, 9.0]:
		if speed > edge:
			step *= 0.72
	_loop("motor", going * effort * 0.34 * muffled, (0.55 + speed * 0.34) * step)
	_loop("getriebe", going * (0.015 + effort * 0.10) * muffled, 0.16 + speed * 0.105)
	var radius := speed * speed / maxf(absf(state.lateral_mps2), 0.001)
	var tight := smoothstep(SQUEAL_RADIUS_M, SQUEAL_RADIUS_M * 0.55, radius) * smoothstep(1.2, 3.5, speed)
	_loop("quietschen", tight * (0.02 if wet else 0.13) * muffled, 0.94 + speed * 0.012)
	var spraying := 0.16 if work in [&"rail_lubrication", &"wire_deicing"] else 0.0
	_loop("sand", maxf(0.10 if state.sanding else 0.0, spraying * going))
	_loop("schleifen", minf(state.brake_magnetic_n / 40000.0, 1.0) * 0.5 * going + (0.25 if state.derailed and speed > 0.2 else 0.0)
		+ (0.10 if state.wheel_slip else 0.0) + going * (0.42 if work == &"rail_grinding" else 0.30 if work == &"snow_clearing" else 0.0) * muffled,
		(1.25 if work == &"rail_grinding" else 0.45 if work == &"snow_clearing" else 0.75) + speed * 0.03)


func _events(state: TvVehicleState, inside: bool, now: float) -> void:
	var speed := absf(state.speed_mps)
	if state.bell and now > _next_ring:
		_shot("glocke", -9.0 if inside else -5.0)
		_next_ring = now + 0.42
	elif not state.bell:
		_next_ring = minf(_next_ring, now + 0.05)
	if state.knocks > _knocks and _knocks >= 0:
		var loud := linear_to_db(clampf(speed / 14.0, 0.12, 1.0)) - (5.0 if inside else 8.0)
		_shot("schlag_%d" % (state.knocks % 3 + 1), loud, randf_range(0.94, 1.06))
		_echoes.append(Vector2(now + AXLES_M / maxf(speed, 1.0), loud - 1.5))
	_knocks = state.knocks
	while not _echoes.is_empty() and _echoes[0].x <= now:
		var echo: Vector2 = _echoes.pop_front()
		_shot("schlag_%d" % (randi() % 3 + 1), echo.y, randf_range(0.94, 1.06))
	if state.stop_brake != _held:
		_shot("bremse", -17.0 if inside else -13.0, 1.0 if state.stop_brake else 1.15)
		_held = state.stop_brake
	for i in state.doors.size():
		var change := state.doors[i] - _doors[i] if i < _doors.size() else 0.0
		var way := 0 if absf(change) < 1e-4 else 1 if change > 0.0 else -1
		if way != 0 and way != _ways.get(i, 0):
			_shot("tuer", (-15.0 if inside else -13.0) - minf(i, 4) * 1.5, (1.0 if way > 0 else 0.93) + 0.015 * i)
		if way < 0 and state.doors[i] <= 0.0:
			_shot("tuer_zu", -12.0 - minf(i, 4) * 1.5)
		_ways[i] = way
	if state.doors_closing and now > _next_chime:
		_shot("warnton", -14.0)
		_next_chime = now + 0.32
	_doors = state.doors
	# Totmann: heller, schneller Ton, solange noch Zeit zum Zugreifen ist.
	if (state.deadman_warning or state.deadman_braking) and now > _next_alarm:
		_shot("totmann", -8.0 if inside else -16.0)
		_next_alarm = now + (0.24 if state.deadman_warning else 0.5)
	if (state.indicator_left or state.indicator_right) and inside and now > _next_tick:
		_shot("blinker", -20.0, 1.0 if int(now / 0.4) % 2 == 0 else 0.86)
		_next_tick = now + 0.4
