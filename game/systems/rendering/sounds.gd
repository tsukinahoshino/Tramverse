extends Node
## PLATZHALTERTÖNE, gerechnet von tools/godot/make_sounds.py. Keine Aufnahme eines echten Fahrzeugs.
##
## Dauertöne laufen als Schleife, ihre Lautstärke und Tonhöhe folgen dem Zustand des Wagens. Kurze Töne werden angestoßen.

const FOLDER := "res://systems/rendering/sounds/"
const LOOPS := ["rollen_tief", "rollen_hoch", "motor", "getriebe", "quietschen", "sand", "schleifen", "wind", "regen", "flachstelle", "martinshorn", "lichtbogen", "umrichter", "buegel", "fahrton", "umrichter_oben", "rollen_skoda", "getriebe_tatra", "rollen_tatra"]
## Schleifen, die den Ton einer anderen mitbenutzen.
const SAME_FILE := {"umrichter_oben": "umrichter"}
## Am 48T neben dem Fahrton zwei leise Töne um diese Höhe, die mit dem Tempo auseinanderlaufen (gemessen).
const CARRIER_HZ := 4190.0
const SILENT_DB := -60.0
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
var _raised := true
var _lift := 1.0
var _knocks := -1
var _course := &""
var _speed := 0.0
var _speed_at := 0.0
var _contactor := false
var _siren_id := Vector2.INF
var _siren_m := 0.0
var _siren_pitch := 1.0
## Fester Ton des Umrichters in Hz aus dem Fahrzeugprofil, 0 ohne Angabe.
var converter_hz := 0.0
## Fahrton in Hz je m/s, 0 ohne Messung. Wagen mit Messung klingen nach ihr: eigenes Rollgeräusch, kein Motor- und Getriebeton.
var drive_hz_per_mps := 0.0
## Pfeifton der Tatra KTNF6 in Hz je m/s, 0 bei anderen Wagen. Gemessen am Verlauf, die Zuordnung zum Tempo ist angenommen.
var tatra_hz_per_mps := 0.0
## Generischer Motor- und Getriebeklang: die nicht belegten Töne der Combino-Familie bleiben stumm.
var traction_placeholder := true
## Türpieptöne (Warnton beim Schließen, Quittung am Türtaster). Tatra-Wagen klingen anders, ihr Ton ist nicht belegt.
var door_beeps := true
## Laufendes Gerät eines Arbeitswagens, siehe work_view.gd.
var work := &""


func _init() -> void:
	for name: String in LOOPS:
		var stream: AudioStreamWAV = load(FOLDER + SAME_FILE.get(name, name) + ".wav").duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
		_loops[name] = _player(stream)
		_level[name] = 0.0
	for name: String in ["schlag_1", "schlag_2", "schlag_3", "glocke", "tuer", "tuer_zu", "warnton", "taster", "totmann", "bremse", "blinker", "aufprall", "schuetz", "anschlag"]:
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
			if name != "regen" and name != "martinshorn":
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
		_raised = state.pantograph
		_lift = state.pantograph_lift
		_speed = state.speed_mps
		_contactor = state.battery_v > 0.0
	_run(state, inside, wet)
	_events(state, inside, now)


## Martinshorn des nächsten Einsatzfahrzeugs, mit Tonhöhe nach dem Dopplereffekt. Es bleibt stumm, sobald das Fahrzeug am Einsatzort steht.
func siren(agents: PackedFloat64Array, ear: Vector2, inside: bool, delta_s: float) -> void:
	var best := INF
	var at := Vector2.INF
	for i in range(0, agents.size(), TvSnapshot.AGENT_STRIDE):
		if int(agents[i + 6]) & TvSnapshot.LIGHT_BLUE:
			var spot := Vector2(agents[i + 1], agents[i + 2])
			if spot.distance_to(ear) < best:
				best = spot.distance_to(ear)
				at = spot
	if best > 320.0:
		_siren_id = Vector2.INF
		_loop("martinshorn", 0.0, _siren_pitch)
		return
	# Springt der Abstand, ist es ein anderes Fahrzeug oder eine andere Kamera.
	var moved := at.distance_to(_siren_id) if _siren_id != Vector2.INF else INF
	if moved < 3.0 and delta_s > 0.0:
		var away := clampf((best - _siren_m) / delta_s, -45.0, 45.0)
		_siren_pitch = lerpf(_siren_pitch, 343.0 / (343.0 + away), 1.0 - exp(-5.0 * delta_s))
	else:
		_siren_pitch = 1.0
	var still := moved < 0.02 * delta_s * 60.0
	_siren_id = at
	_siren_m = best
	_loop("martinshorn", 0.0 if still else (0.30 if inside else 0.55) * minf(1.0, 14.0 / maxf(best, 1.0)) + 0.02, _siren_pitch)


## Der Prototyp Tw 400 ist ebenfalls ein Combino, trägt aber eine ATW-ID. Der KT4D-Prototyp 001 bekommt nur Originalaufnahmen, bis
## dahin fährt auch er ohne Motorton.
static func has_traction_placeholder(vehicle_id: String) -> bool:
	return not vehicle_id.begins_with("vh-combino-") and vehicle_id not in ["vh-atw-potsdam-400", "vh-kt4d-001-potsdam"]


func _run(state: TvVehicleState, inside: bool, wet: bool) -> void:
	var speed := absf(state.speed_mps)
	var going := smoothstep(0.15, 1.2, speed)
	var muffled := 0.7 if inside else 1.0
	# Draußen sind die Räder heller zu hören, drinnen dröhnt der Wagenkasten.
	var measured := drive_hz_per_mps > 0.0
	var tatra := tatra_hz_per_mps > 0.0
	# Eigenes Rollgeräusch und eigener Ton statt der gerechneten Grundtöne.
	var own := measured or tatra
	# Gemessenes Rollgeräusch: schon langsam deutlich, mit dem Tempo etwas lauter und heller.
	_loop("rollen_skoda", going * (0.55 + minf(speed / 12.0, 1.0) * 0.45) * (1.0 if inside else 0.8) if measured else 0.0, 0.88 + speed * 0.014)
	_loop("rollen_tief", 0.0 if own else going * (0.10 + minf(speed / 16.0, 1.0) * 0.42) * (1.0 if inside else 0.7), 0.72 + speed * 0.022)
	_loop("rollen_hoch", 0.0 if own else going * minf(speed / 15.0, 1.0) ** 1.3 * 0.40 * muffled, 0.70 + speed * 0.026)
	_loop("wind", 0.0 if own else minf(speed / 18.0, 1.0) ** 2 * (0.10 if inside else 0.05))
	_loop("buegel", (0.14 if inside else 0.30) if state.pantograph_lift > 0.0 and state.pantograph_lift < 1.0 else 0.0)
	var effort := clampf((absf(state.traction_n) + state.brake_electric_n) / 55000.0, 0.0, 1.0)
	# Umrichter: beim Anfahren steigt der Ton in Gängen, wie es Schaltmuster tun. Reine Klangwahl.
	var step := 1.0
	for edge: float in [2.4, 5.2, 9.0]:
		if speed > edge:
			step *= 0.72
	var powered := state.line_voltage_v > 0.0
	var tone := speed * drive_hz_per_mps
	_loop("motor", 0.0 if own or not traction_placeholder else going * effort * 0.34 * muffled, (0.55 + speed * 0.34) * step)
	# Gleitender Ton: unter Zug und Strombremse deutlich, beim Rollen leise. Die Lautstärke ist nach Gehör angenommen.
	_loop("fahrton", going * (0.025 + effort * 0.035) * muffled if measured and powered else 0.0, tone / 400.0)
	if measured:
		var faint := going * (0.0015 + effort * 0.0015) * muffled if powered else 0.0
		_loop("umrichter", faint, (CARRIER_HZ - tone / 3.0) / 4000.0)
		_loop("umrichter_oben", faint, (CARRIER_HZ + tone / 3.0) / 4000.0)
	else:
		# Fester Ton nach Aufnahme, nur wo das Profil ihn nennt. Die Lautstärke ist angenommen.
		_loop("umrichter", going * (0.03 + effort * 0.05) * muffled if converter_hz > 0.0 and powered else 0.0, converter_hz / 4000.0)
		_loop("umrichter_oben", 0.0)
	_loop("getriebe", 0.0 if own or not traction_placeholder else going * (0.015 + effort * 0.10) * muffled, 0.16 + speed * 0.105)
	_loop("rollen_tatra", going * (0.50 + minf(speed / 12.0, 1.0) * 0.45) * (1.0 if inside else 0.8) if tatra else 0.0, 0.88 + speed * 0.014)
	# Nur unter Zug und Strombremse, beim Rollen ohne Strom still.
	_loop("getriebe_tatra", going * effort * 0.13 * muffled if tatra and powered else 0.0, speed * tatra_hz_per_mps / 400.0)
	var radius := speed * speed / maxf(absf(state.lateral_mps2), 0.001)
	var tight := smoothstep(SQUEAL_RADIUS_M, SQUEAL_RADIUS_M * 0.55, radius) * smoothstep(1.2, 3.5, speed)
	_loop("quietschen", tight * (0.02 if wet else 0.13) * muffled, 0.94 + speed * 0.012)
	var spraying := 0.16 if work in [&"rail_lubrication", &"wire_deicing"] else 0.0
	_loop("sand", maxf(0.10 if state.sanding else 0.0, spraying * going))
	_loop("lichtbogen", (0.20 if inside else 0.34) if state.wire_frozen and not state.wire_contact and state.pantograph_lift >= 1.0 else 0.0)
	# Flachstelle: ein Schlag je Umdrehung, die Schleife enthält einen Schlag.
	var flat := state.faults.any(func(f: TvFault) -> bool: return f.id == &"flat-wheel")
	_loop("flachstelle", going * 0.32 * muffled if flat else 0.0, clampf(speed / (TAU * 0.33) * _loops["flachstelle"].stream.get_length(), 0.1, 4.0))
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
		var loud := linear_to_db(clampf(state.knock_force, 0.10, 1.0)) - (5.0 if inside else 8.0)
		_shot("schlag_%d" % (state.knocks % 3 + 1), loud, randf_range(0.94, 1.06))
	_knocks = state.knocks
	# Aufprall: Das Tempo springt schneller, als jede Bremse es ändern kann.
	var jump := absf(state.speed_mps - _speed)
	if jump > 0.15 and jump / maxf(now - _speed_at, 0.016) > 7.0:
		_shot("aufprall", linear_to_db(clampf(jump / 3.0, 0.15, 1.0)) - (3.0 if inside else 1.0), randf_range(0.92, 1.05))
	_speed = state.speed_mps
	_speed_at = now
	if (state.battery_v > 0.0) != _contactor:
		_contactor = state.battery_v > 0.0
		_shot("schuetz", -12.0 if inside else -22.0)
	if state.pantograph != _raised:
		_raised = state.pantograph
		_shot("schuetz", -14.0 if inside else -10.0, 0.7)
	# Ende des Wegs: oben am Draht lauter als unten in der Ruhelage.
	if state.pantograph_lift != _lift and (state.pantograph_lift >= 1.0 or state.pantograph_lift <= 0.0):
		_shot("anschlag", (-13.0 if inside else -8.0) - (0.0 if state.pantograph_lift >= 1.0 else 4.0))
	_lift = state.pantograph_lift
	if state.stop_brake != _held:
		_shot("bremse", -17.0 if inside else -13.0, 1.0 if state.stop_brake else 1.15)
		_held = state.stop_brake
	var pushed := 0
	for i in state.doors.size():
		var change := state.doors[i] - _doors[i] if i < _doors.size() else 0.0
		var way := 0 if absf(change) < 1e-4 else 1 if change > 0.0 else -1
		if way != 0 and way != _ways.get(i, 0):
			_shot("tuer", (-15.0 if inside else -13.0) - minf(i, 4) * 1.5, (1.0 if way > 0 else 0.93) + 0.015 * i)
			pushed += int(way > 0 and state.doors[i] < 0.5)
		if way < 0 and state.doors[i] <= 0.0:
			_shot("tuer_zu", -12.0 - minf(i, 4) * 1.5)
		_ways[i] = way
	# Öffnen mehrere Türen im selben Augenblick, hat das Pult sie geöffnet und kein Fahrgast gedrückt.
	if pushed == 1 and door_beeps:
		_shot("taster", -20.0 if inside else -17.0)
	if door_beeps and state.doors_closing and now > _next_chime:
		_shot("warnton", -14.0)
		_next_chime = now + 0.492
	_doors = state.doors
	# Totmann: heller, schneller Ton, solange noch Zeit zum Zugreifen ist.
	if (state.deadman_warning or state.deadman_braking) and now > _next_alarm:
		_shot("totmann", -8.0 if inside else -16.0)
		_next_alarm = now + (0.24 if state.deadman_warning else 0.5)
	if (state.indicator_left or state.indicator_right) and inside and now > _next_tick:
		_shot("blinker", -20.0, 1.0 if int(now / 0.4) % 2 == 0 else 0.86)
		_next_tick = now + 0.4
