extends RefCounted
## Längsdynamik eines Fahrzeugs: Zugkraft, Bremsen, Haftung je Drehgestell, Neigung, Bogen- und Laufwiderstand.
##
## Alle Kräfte wirken am Radumfang und zählen in Blickrichtung positiv. Gerechnet wird mit dem Fahrzeug als einem Massenpunkt,
## Neigung, Bogen und Haftung aber je Drehgestell an seiner eigenen Stelle. Kennlinien und Massen kommen aus dem Profil.
## Was dort fehlt, ersetzen die Annahmen in DEFAULTS.

const Doors := preload("res://systems/vehicles/doors.gd")
const Faults := preload("res://systems/vehicles/faults.gd")

const GRAVITY := 9.81
const STANDSTILL_MPS := 0.05
const DEFAULTS := {"service_deceleration_mps2": 1.2, "emergency_wheel_deceleration_mps2": 1.9, "jerk_mps3": 1.2, "door_release_max_kmh": 3.0}
## Haftbeiwert trocken nach Curtius und Kniffler. Die Abschläge für Regen und Schnee und die Wirkung des Sands sind Annahmen.
const RAIL_FACTOR := {&"dry": 1.0, &"rain": 0.62, &"snow": 0.40}
const SAND_GAIN := 0.45
## Auch die Magnetschienenbremse greift auf nassem und verschneitem Kopf schlechter. Annahme.
const MAGNET_FACTOR := {&"dry": 1.0, &"rain": 0.85, &"snow": 0.70}
## Gleitende Räder übertragen weniger: Anteil bei großem Schlupf und Schlupf, bei dem die Hälfte des Abfalls erreicht ist.
const SLIDING_SHARE := 0.62
const SLIDING_MPS := 1.4
## Gleit- und Schleuderschutz: nimmt Kraft weg, solange die Räder gleiten, und gibt sie danach langsam wieder frei. Annahmen.
const GUARD_FALL_PER_S := 3.5
const GUARD_RISE_PER_S := 0.6
const GUARD_MIN := 0.25
const INTERNAL_OHM := 0.055
const DRIVE_EFFICIENCY := 0.88
## Reibung eines entgleisten Fahrzeugs auf Pflaster und Schotter. Annahme.
const DERAILED_FRICTION := 0.35
## Sicherheitsfahrschaltung: So lange warnt sie nach dem Loslassen, so oft muss sie im Tippbetrieb betätigt werden. Vorgeschrieben ist
## nach BOStrab § 38 nur, dass es sie gibt. Die Zeiten sind Annahmen.
## So lange hält die Bremse nach der Probe im Stand.
const DEADMAN_TEST_S := 2.0
const DEADMAN_RELEASE_S := 2.5
const DEADMAN_PULSE_S := 20.0
const DEADMAN_ANSWER_S := 3.0
## Umrichter braucht nach dem Heben des Stromabnehmers so lange. Annahme.
const CONVERTER_S := 3.0
const BATTERY_V := 24.0
## Heben und Senken des Stromabnehmers. Annahme.
const LIFT_S := 3.5
## Fährt der Wagen schneller als das, gehen die roten Türleuchten aus. Annahme.
const DOOR_LIGHTS_KMH := 5.0
## Eis am Fahrdraht: ab dieser Dicke reißt der Kontakt ab, höchstens so lange, danach fließt mindestens so lange wieder Strom. Die Enteisung
## braucht so lange zum Aufwärmen und lässt so viel Eis übrig. Alles Spielregel.
const ICE_FROM := 0.30
const ICE_GAP_S := 2.4
const ICE_HOLD_S := 2.5
const DEICING_S := 8.0
const DEICING_REST := 0.12

var mass_kg: float
var speed := 0.0
var acceleration := 0.0
var travelled := 0.0
var load_share := 0.0
var rail := &"dry"

var traction := 0.0
var electric := 0.0
var friction := 0.0
var magnetic := 0.0
var parking := 0.0
var slipping := false
var stop_brake := true
var parking_engaged := false
var emergency := false
var derailed := false
var reverser := 1
var sanding := false
var line_voltage := 0.0
var line_current := 0.0
var doors: Doors
var faults := Faults.new()
## Bauart, bei der der Fahrer alle Türen zugleich öffnet.
var _central := false
var rules := TvOperationRules.new()
var doors_released: bool:
	get: return doors.released
var door_opening: float:
	get: return doors.widest()
## Batterie eingeschaltet und nicht leer, Wagen bereit zum Fahren.
var powered := true
var ready := true
var battery_v := BATTERY_V
## Stromabnehmer: 0 unten bis 1 am Draht. Eis über dem Wagen setzt rail_vehicles.gd vor jedem Schritt.
var lift := -1.0
var wire_ice := 0.0
var warmth := 0.0
var contact: bool:
	get: return _contact
var deadman_warning := false
var deadman_braking := false

var _empty_kg: float
var _max_kg: float
var _rotating: float
var _top_kmh := 80.0
var _limits := {}
var _effort: PackedVector2Array
var _curves := {}
var _response := {}
var _share := PackedFloat64Array()
var _powered := PackedByteArray()
var _powered_share := 0.0
var _resistance: PackedFloat64Array
var _auxiliary_w: float
var _nominal_v := 600.0
## Geforderte Zugkraft und Bremskraft nach Ruckbegrenzung, vor der Haftung.
var _asked_traction := 0.0
var _asked_brake := 0.0
## Je Drehgestell: Zugkraft, elektrische und mechanische Bremskraft, Radgeschwindigkeit, Schutzfaktor, gleitet.
var _pull := PackedFloat64Array()
var _brake_e := PackedFloat64Array()
var _brake_f := PackedFloat64Array()
var _wheel := PackedFloat64Array()
var _guard := PackedFloat64Array()
var _slides := PackedByteArray()
var _converter := CONVERTER_S
var _drained := 0.0
var _deadman_s := 0.0
var _deadman_seen := false
var _deadman_primed := false
var _lever := 0.0
var _contact := true
var _ice_gap_s := 0.0
var _ice_hold_s := 0.0


func _init(profile: Dictionary, nominal_voltage_v: float) -> void:
	_empty_kg = profile.mass_empty_kg.value
	_max_kg = profile.mass_max_kg.value
	_rotating = profile.rotating_mass_factor.value
	_top_kmh = profile.max_speed_kmh.value
	if nominal_voltage_v > 0.0:
		_nominal_v = nominal_voltage_v
	line_voltage = _nominal_v
	for key: String in DEFAULTS:
		var given: Variant = profile.get("brake_control", {}).get(key, {}).get("value")
		_limits[key] = given if given != null else DEFAULTS[key]
	_central = profile.get("operation", {}).get("doors") == "central"
	_effort = _curve(profile.traction.effort)
	for brake: Dictionary in profile.brakes:
		_curves[brake.kind] = _curve(brake.effort)
		_response[brake.kind] = maxf(brake.response_s.value if brake.response_s.value != null else 0.5, 0.05)
	for bogie: Dictionary in profile.bogies:
		_share.append(bogie.load_share)
		_powered.append(int(bogie.powered))
		if bogie.powered:
			_powered_share += bogie.load_share
	for list: PackedFloat64Array in [_pull, _brake_e, _brake_f, _wheel, _guard]:
		list.resize(_share.size())
	_guard.fill(1.0)
	_slides.resize(_share.size())
	var r: Dictionary = profile.resistance
	_resistance = [r.a_n.value, r.b_n_per_kmh.value, r.c_n_per_kmh2.value, r.curve_n_m_per_kg.value]
	_auxiliary_w = (profile.traction.auxiliary_kw.value if profile.traction.auxiliary_kw.value != null else 20.0) * 1000.0
	doors = Doors.new(profile.get("doors", []))
	set_load(0.0)
	# Abgestellt mit eingelegter Haltestellenbremse.
	if _curves.has("friction"):
		for i in _share.size():
			_brake_f[i] = _curves["friction"][0].y * _share[i]


## Kennlinie in km/h und N.
static func _curve(source: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point: Array in source.points:
		out.append(Vector2(point[0], point[1] * 1000.0))
	return out


static func _at(curve: PackedVector2Array, kmh: float) -> float:
	for i in range(1, curve.size()):
		if kmh <= curve[i].x:
			return lerpf(curve[i - 1].y, curve[i].y, (kmh - curve[i - 1].x) / (curve[i].x - curve[i - 1].x))
	return curve[-1].y


static func _peak(curve: PackedVector2Array) -> float:
	var out := 0.0
	for point in curve:
		out = maxf(out, point.y)
	return out


## Setzt das Fahrzeug mit gelösten Bremsen in Bewegung, für Messfahrten.
func start_rolling(speed_mps: float) -> void:
	speed = speed_mps
	stop_brake = false
	_brake_f.fill(0.0)


func set_load(share: float) -> void:
	load_share = clampf(share, 0.0, 1.0)
	mass_kg = lerpf(_empty_kg, _max_kg, load_share)


## Träge Masse: Die Fahrgäste drehen sich nicht mit.
func inertia_kg() -> float:
	return mass_kg + _empty_kg * (_rotating - 1.0)


static func adhesion(speed_mps: float, condition: StringName, with_sand: bool) -> float:
	var dry := 0.161 + 7.5 / (absf(speed_mps) * 3.6 + 44.0)
	var here: float = dry * RAIL_FACTOR.get(condition, 1.0)
	return lerpf(here, dry, SAND_GAIN) if with_sand else here


func doors_locked() -> bool:
	return doors.locked()


func set_rules(next: TvOperationRules) -> void:
	rules = next
	doors.single = next.single_doors and not _central


func set_faults(list: Array[TvFault]) -> void:
	faults.apply(list, doors)


## Ein Schritt. grade: Steigung in Blickrichtung je Drehgestell (1 = 45 Grad), curvature: Betrag der Krümmung je Drehgestell in 1/m.
## Gibt den gefahrenen Weg in Blickrichtung zurück.
func step(command: TvDriveCommand, grade: PackedFloat64Array, curvature: PackedFloat64Array, delta: float) -> float:
	var kmh := absf(speed) * 3.6
	var standing := absf(speed) < STANDSTILL_MPS
	_supply(command, delta)
	doors.step(command.doors_release and command.cab_key, command.doors_close, command.door_front, powered, standing, kmh <= _limits["door_release_max_kmh"], delta)
	if kmh > DOOR_LIGHTS_KMH:
		doors.used.fill(0)
	if standing:
		reverser = command.reverser
	var weight := mass_kg * GRAVITY
	var inertia := inertia_kg()
	var gravity := 0.0
	var bend := 0.0
	for i in _share.size():
		gravity -= weight * _share[i] * grade[i] / sqrt(1.0 + grade[i] * grade[i])
		bend += mass_kg * _share[i] * curvature[i] * _resistance[3]
	var drag := _resistance[0] + _resistance[1] * kmh + _resistance[2] * kmh * kmh + bend + (weight * DERAILED_FRICTION if derailed else 0.0)

	# Sollwerte. Eine Gefahrbremsung löst sich erst im Stand und mit zurückgenommenem Befehl.
	emergency = command.emergency_brake or _deadman(command, standing, delta) or not standing and not (powered and command.cab_key) or emergency and not standing
	parking_engaged = command.parking_brake or standing and (command.reverser == 0 or not command.pantograph or not powered or not command.cab_key)
	sanding = (command.sanding and powered or emergency and not standing) and not faults.has(&"sand-empty")
	var may_pull := not derailed and doors_locked() and not emergency and not parking_engaged and ready and _contact and reverser != 0 and command.reverser == reverser
	var jerk: float = _limits["jerk_mps3"] * inertia * delta
	# Bei Höchstgeschwindigkeit regelt der Umrichter ab.
	var wanted_pull := command.drive * _at(_effort, kmh) * clampf((_top_kmh - kmh) / 2.0, 0.0, 1.0) if may_pull and command.brake <= 0.0 else 0.0
	_asked_traction = move_toward(_asked_traction, wanted_pull, jerk if wanted_pull > _asked_traction else jerk * 3.0)
	if emergency:
		_asked_brake = _limits["emergency_wheel_deceleration_mps2"] * inertia
	else:
		_asked_brake = move_toward(_asked_brake, command.brake * _limits["service_deceleration_mps2"] * inertia, jerk * (1.0 if command.brake > 0.0 else 3.0))

	# Haltestellenbremse: legt sich im Stand ein und löst erst, wenn die Zugkraft das Fahrzeug am Hang hält.
	if standing and _asked_traction <= 0.0:
		stop_brake = true
	elif _asked_traction > 0.0 and _asked_traction + gravity * reverser >= 0.0:
		stop_brake = false

	_wheels(command, kmh, weight, inertia, standing, delta)
	if derailed:     # Die Räder berühren keine Schiene mehr.
		traction = 0.0
		electric = 0.0
		friction = 0.0
	magnetic = move_toward(magnetic, _at(_curves["magnetic_track"], kmh) * MAGNET_FACTOR.get(rail, 1.0) if emergency and not derailed and _curves.has("magnetic_track") else 0.0,
		_peak(_curves["magnetic_track"]) / _response["magnetic_track"] * delta) if _curves.has("magnetic_track") else 0.0

	# Bewegungsgleichung. Bremsen und Widerstände wirken der Bewegung entgegen, im Stand nur bis zur Höhe der treibenden Kraft.
	var driving := traction + gravity
	var holding := electric + friction + parking + magnetic + drag
	var before := speed
	var force := 0.0
	if before == 0.0:
		force = 0.0 if absf(driving) <= holding else driving - signf(driving) * holding
	else:
		force = driving - signf(before) * holding
	speed = before + force / inertia * delta
	if before != 0.0 and signf(speed) != signf(before):
		speed = 0.0
	acceleration = (speed - before) / delta
	var way := (before + speed) / 2.0 * delta
	travelled += way
	_power(command, delta)
	return way


## Verteilt die Sollkräfte auf die Drehgestelle und begrenzt sie durch die Haftung.
func _wheels(command: TvDriveCommand, kmh: float, weight: float, inertia: float, standing: bool, delta: float) -> void:
	var grip := adhesion(speed, rail, sanding)
	var electric_peak := _peak(_curves["electrodynamic"]) if _curves.has("electrodynamic") else 0.0
	var friction_peak := _peak(_curves["friction"]) if _curves.has("friction") else 0.0
	var electric_max := _at(_curves["electrodynamic"], kmh) if electric_peak > 0.0 and command.pantograph and _contact else 0.0
	var friction_max := _at(_curves["friction"], kmh) * faults.brake_factor() if friction_peak > 0.0 else 0.0
	var spring_max := _at(_curves["spring_applied"], kmh) if _curves.has("spring_applied") else 0.0
	var spring_rate: float = _peak(_curves["spring_applied"]) / _response["spring_applied"] * delta if _curves.has("spring_applied") else 0.0
	parking = move_toward(parking, spring_max if parking_engaged else 0.0, spring_rate)
	var sum_pull := 0.0
	var sum_electric := 0.0
	var sum_friction := 0.0
	slipping = false
	var split := faults.has(&"motor-out")
	for i in _share.size():
		var normal := weight * _share[i]
		var limit := grip * normal
		var guard := _guard[i]
		var drives := _powered[i] == 1 and not (split and faults.has(&"motor-out", i))
		var pull := _asked_traction * _share[i] / _powered_share * reverser if drives else 0.0
		# Alle Drehgestelle bremsen im Verhältnis ihrer Last. Die elektrische Bremse geht vor, die Scheibenbremse füllt auf.
		var share := _asked_brake * _share[i] * guard
		var electric_i := minf(share, electric_max * _share[i] / _powered_share) if drives else 0.0
		if electric_peak > 0.0 and _powered[i] == 1:
			_brake_e[i] = move_toward(_brake_e[i], electric_i, electric_peak * _share[i] / _powered_share / _response["electrodynamic"] * delta)
			_brake_e[i] = minf(_brake_e[i], electric_max * _share[i] / _powered_share)
		var friction_i := clampf(share - _brake_e[i], 0.0, friction_max * _share[i])
		if stop_brake:
			friction_i = friction_max * _share[i]
		if friction_peak > 0.0:
			_brake_f[i] = move_toward(_brake_f[i], friction_i, friction_peak * _share[i] / _response["friction"] * delta)
		_pull[i] = pull * guard
		var braking := _brake_e[i] + _brake_f[i] + parking * _share[i]
		var direction := signf(speed)
		var asked := _pull[i] - direction * braking
		var factor := 1.0
		if standing:
			# Im Stand gibt es kein Gleiten beim Bremsen, wohl aber durchdrehende Räder beim Anfahren.
			_slides[i] = int(absf(_pull[i]) > limit)
			_wheel[i] = speed
			factor = minf(1.0, limit / maxf(absf(_pull[i]) if absf(_pull[i]) > braking else braking, 1.0))
		else:
			if _slides[i] == 0 and absf(asked) > limit:
				_slides[i] = 1
				_wheel[i] = speed
			if _slides[i] == 1:
				var slip := _wheel[i] - speed
				var way := signf(slip) if absf(slip) > 0.02 else signf(asked)
				var sliding := limit * (SLIDING_SHARE + (1.0 - SLIDING_SHARE) / (1.0 + absf(slip) / SLIDING_MPS))
				var inertia_wheel := maxf(_empty_kg * (_rotating - 1.0) * _share[i], 200.0)
				var next := _wheel[i] + (asked - way * sliding) / inertia_wheel * delta
				if direction != 0.0 and next * direction < 0.0 and way * direction < 0.0:
					next = 0.0       # blockiertes Rad dreht nicht rückwärts
				if signf(next - speed) != way or absf(asked) < sliding * 0.98 and absf(next - speed) < 0.05:
					_slides[i] = 0
					_wheel[i] = speed
				else:
					_wheel[i] = next
				# Solange die Räder gleiten, überträgt der Kontakt die Gleitreibung, egal wie viel gerade gefordert ist.
				factor = minf(3.0, sliding / maxf(absf(asked), 1.0))
			else:
				_wheel[i] = speed
		_guard[i] = clampf(guard - GUARD_FALL_PER_S * delta, GUARD_MIN, 1.0) if _slides[i] == 1 else minf(1.0, guard + GUARD_RISE_PER_S * delta)
		slipping = slipping or _slides[i] == 1
		sum_pull += _pull[i] * factor
		sum_electric += _brake_e[i] * factor
		sum_friction += _brake_f[i] * factor
	traction = sum_pull
	electric = sum_electric
	friction = sum_friction


## Batterie, Fahrdraht und Umrichter.
func _supply(command: TvDriveCommand, delta: float) -> void:
	# Beim Einsetzen steht der Stromabnehmer schon so, wie der Schalter es verlangt.
	lift = float(command.pantograph) if lift < 0.0 else move_toward(lift, float(command.pantograph), delta / LIFT_S)
	warmth = move_toward(warmth, float(command.deicing and powered and lift >= 1.0), delta / DEICING_S)
	_contact = lift >= 1.0 and faults.contact(travelled, speed) and _through_ice(delta)
	var weak := faults.has(&"battery-weak")
	_converter = minf(_converter + delta, CONVERTER_S) if lift >= 1.0 and command.battery and _drained < Faults.WEAK_BATTERY_S else 0.0
	var charging := _converter >= CONVERTER_S
	if weak and command.battery and not charging:
		_drained = minf(_drained + delta, Faults.WEAK_BATTERY_S)
	powered = command.battery and (charging or _drained < Faults.WEAK_BATTERY_S)
	ready = powered and command.cab_key and charging and not faults.has(&"converter-out")
	battery_v = 0.0 if not powered else BATTERY_V + 3.0 if charging and not weak else BATTERY_V if not weak else lerpf(Faults.WEAK_BATTERY_V, 16.0, _drained / Faults.WEAK_BATTERY_S)


## Kommt der Strom durch das Eis? Der Lichtbogen taut jede Stelle nach kurzer Zeit frei, deshalb bleibt niemand liegen.
func _through_ice(delta: float) -> bool:
	if _ice_gap_s > 0.0:
		_ice_gap_s -= delta
		_ice_hold_s = ICE_HOLD_S
		return false
	_ice_hold_s = maxf(0.0, _ice_hold_s - delta)
	var thick := wire_ice * lerpf(1.0, DEICING_REST, warmth)
	if thick <= ICE_FROM or _ice_hold_s > 0.0:
		return true
	_ice_gap_s = lerpf(0.3, ICE_GAP_S, (thick - ICE_FROM) / (1.0 - ICE_FROM))
	return false


## Sicherheitsfahrschaltung. true löst die Zwangsbremsung aus, sie hält bis zum Stand an.
func _deadman(command: TvDriveCommand, standing: bool, delta: float) -> bool:
	if rules.deadman == &"off":
		deadman_warning = false
		deadman_braking = false
		return not command.deadman
	var lever := command.drive - command.brake
	var answered := command.deadman if rules.deadman == &"hold" else command.deadman and not _deadman_seen or absf(lever - _lever) > 0.02
	_deadman_seen = command.deadman
	if absf(lever - _lever) > 0.02:
		_lever = lever
	var testing := rules.standing_test and standing and rules.deadman != &"off"
	if testing:
		_deadman_primed = _deadman_primed or command.deadman
		answered = command.deadman
		if deadman_braking and answered:
			deadman_braking = false
	elif standing:
		deadman_braking = false
	if standing and not (testing and _deadman_primed) or answered:
		_deadman_s = 0.0
	else:
		_deadman_s += delta
	var late := _deadman_s - (0.0 if rules.deadman == &"hold" or testing else DEADMAN_PULSE_S)
	var works := not faults.has(&"deadman-out")
	deadman_warning = works and late > 0.0 and not deadman_braking
	deadman_braking = deadman_braking or works and late > (DEADMAN_RELEASE_S if rules.deadman == &"hold" or testing else DEADMAN_ANSWER_S)
	if testing and deadman_braking and late > DEADMAN_RELEASE_S + DEADMAN_TEST_S:      # Probe bestanden, die Hände sind frei für den nächsten Handgriff
		_deadman_primed = false
		deadman_braking = false
	return deadman_braking


## Fahrdrahtspannung mit Spannungsabfall. Beim Bremsen fließt Strom zurück.
func _power(command: TvDriveCommand, _delta: float) -> void:
	if not _contact:
		line_voltage = 0.0
		line_current = 0.0
		return
	var mechanical := traction * speed
	var power := _auxiliary_w + (mechanical / DRIVE_EFFICIENCY if mechanical > 0.0 else 0.0) - electric * absf(speed) * DRIVE_EFFICIENCY
	# U = U0 - R I und P = U I
	var root := maxf(_nominal_v * _nominal_v - 4.0 * INTERNAL_OHM * power, 0.0)
	line_voltage = minf((_nominal_v + sqrt(root)) / 2.0, _nominal_v * 1.2)
	line_current = power / maxf(line_voltage, 1.0)


func save() -> Dictionary:
	return {"speed": speed, "travelled": travelled, "load": load_share, "reverser": reverser, "stop_brake": stop_brake, "emergency": emergency,
		"doors": doors.save(), "converter": _converter, "drained": _drained, "deadman_s": _deadman_s, "deadman": deadman_braking, "rules": rules.save(),
		"faults": faults.list.map(func(f: TvFault) -> Dictionary: return f.save()), "traction": _asked_traction, "brake": _asked_brake,
		"brake_e": Array(_brake_e), "brake_f": Array(_brake_f), "parking": parking, "magnetic": magnetic, "lift": lift, "warmth": warmth, "ice": [_ice_gap_s, _ice_hold_s], "guard": Array(_guard), "derailed": derailed}


func restore(state: Dictionary) -> void:
	speed = state.speed
	travelled = state.travelled
	set_load(state.load)
	reverser = int(state.reverser)
	stop_brake = state.stop_brake
	emergency = state.emergency
	set_rules(TvOperationRules.restore(state.get("rules", {})))
	var list: Array[TvFault] = []
	for item: Dictionary in state.get("faults", []):
		list.append(TvFault.restore(item))
	set_faults(list)
	if state.has("doors"):
		doors.restore(state.doors)
	_converter = state.get("converter", CONVERTER_S)
	_drained = state.get("drained", 0.0)
	lift = state.get("lift", -1.0)
	warmth = state.get("warmth", 0.0)
	_ice_gap_s = state.get("ice", [0.0, 0.0])[0]
	_ice_hold_s = state.get("ice", [0.0, 0.0])[1]
	_deadman_s = state.get("deadman_s", 0.0)
	deadman_braking = state.get("deadman", false)
	_asked_traction = state.traction
	_asked_brake = state.brake
	_brake_e = PackedFloat64Array(state.brake_e)
	_brake_f = PackedFloat64Array(state.brake_f)
	parking = state.parking
	magnetic = state.magnetic
	derailed = state.get("derailed", false)
	_guard = PackedFloat64Array(state.guard)
