extends Node
## PLATZHALTERTÖNE, im Programm berechnet. Keine Aufnahme eines echten Fahrzeugs.

const RATE := 22050

var _bell := AudioStreamPlayer.new()
var _motor := AudioStreamPlayer.new()
var _roll := AudioStreamPlayer.new()
var _chime := AudioStreamPlayer.new()
var _rung := false
var _next_ring := 0.0
var _opening := 0.0
var _next_chime := 0.0


func _init() -> void:
	for pair: Array in [[_bell, _wave(1.4, _bell_at, false)], [_motor, _wave(1.0, _motor_at, true)], [_roll, _noise(2.0)], [_chime, _wave(0.16, _chime_at, false)]]:
		pair[0].stream = pair[1]
		add_child(pair[0])


static func _wave(seconds: float, at: Callable, loop: bool) -> AudioStreamWAV:
	var count := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(at.call(float(i) / RATE), -1.0, 1.0) * 30000.0))
	return _stream(data, count, loop)


static func _stream(data: PackedByteArray, count: int, loop: bool) -> AudioStreamWAV:
	var made := AudioStreamWAV.new()
	made.format = AudioStreamWAV.FORMAT_16_BITS
	made.mix_rate = RATE
	made.data = data
	if loop:
		made.loop_mode = AudioStreamWAV.LOOP_FORWARD
		made.loop_end = count
	return made


static func _bell_at(t: float) -> float:
	var out := 0.0
	for part: Array in [[830.0, 0.42, 3.0], [1672.0, 0.26, 4.5], [2310.0, 0.18, 6.5], [3420.0, 0.10, 9.0]]:
		out += sin(TAU * part[0] * t) * part[1] * exp(-t * part[2])
	return out


## Ganze Zahl von Schwingungen je Sekunde, damit die Schleife nicht knackt.
static func _motor_at(t: float) -> float:
	return sin(TAU * 180.0 * t) * 0.30 + sin(TAU * 360.0 * t) * 0.18 + sin(TAU * 540.0 * t) * 0.10 + sin(TAU * 1260.0 * t) * 0.05


static func _chime_at(t: float) -> float:
	return sin(TAU * 1180.0 * t) * 0.35 * minf(1.0, (0.16 - t) * 40.0)


static func _noise(seconds: float) -> AudioStreamWAV:
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var count := int(seconds * RATE)
	var raw := PackedFloat32Array()
	raw.resize(count)
	var low := 0.0
	for pass_no in 2:      # zweiter Durchgang, damit Anfang und Ende zusammenpassen
		random.seed = 11
		for i in count:
			low += (random.randf_range(-1.0, 1.0) - low) * 0.09
			raw[i] = low
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		data.encode_s16(i * 2, int(clampf(raw[i] * 2.4, -1.0, 1.0) * 30000.0))
	return _stream(data, count, true)


func follow(state: TvVehicleState, view: StringName) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if state == null:
		for player: AudioStreamPlayer in [_motor, _roll]:
			player.stop()
		return
	var inside := view == &"cab" or view == &"passenger"
	if state.bell and now > _next_ring:
		_bell.volume_db = -5.0 if inside else -2.0
		_bell.play()
		_next_ring = now + 0.42
	elif not state.bell:
		_next_ring = minf(_next_ring, now + 0.05)
	var speed := absf(state.speed_mps)
	var effort := clampf((absf(state.traction_n) + state.brake_electric_n) / 50000.0, 0.0, 1.0)
	_loop(_motor, 0.55 + speed * 0.16, -34.0 + effort * 20.0 if speed > 0.1 else -80.0)
	_loop(_roll, 0.7 + speed * 0.035, -36.0 + minf(speed, 14.0) * 1.7 if speed > 0.2 else -80.0)
	if state.door_opening < _opening - 1e-4 and now > _next_chime:
		_chime.volume_db = -10.0
		_chime.play()
		_next_chime = now + 0.32
	_opening = state.door_opening


static func _loop(player: AudioStreamPlayer, pitch: float, volume: float) -> void:
	player.pitch_scale = clampf(pitch, 0.2, 4.0)
	player.volume_db = volume
	if volume <= -79.0:
		player.stop()
	elif not player.playing and player.is_inside_tree():
		player.play()
