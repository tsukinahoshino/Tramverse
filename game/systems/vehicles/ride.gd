extends RefCounted
## Federung und Querkräfte: Der Aufbau wankt, nickt und federt über den Fahrwerken und kippt im Bogen, wenn das Fahrzeug zu schnell ist.
##
## Je Fahrwerk schwingen Höhe, Seite und Wankwinkel als gedämpfte Feder. Darüber liegt eine zweite, harte Feder: Sie gibt Schläge
## vom Rad kurz und trocken weiter, das spürt man als Ruckeln. Die Werte der Wagenkastenenden entstehen daraus durch Verbinden der
## Fahrwerke. Zwei Nachbarkästen teilen sich den Wert am Gelenk, deshalb bleibt es geschlossen.
## Kein Hersteller nennt Federraten oder Schwerpunkthöhen. Alle Konstanten sind Annahmen für Niederflurwagen, nur die Spurweite kommt aus dem Profil.

const GRAVITY := 9.81
const HEAVE_HZ := 1.4
const HEAVE_DAMPING := 0.2
const ROLL_HZ := 0.9
const ROLL_DAMPING := 0.25
## Wankwinkel im Verhältnis zur Schräglage der Kraft (Neigungskoeffizient).
const SOFTNESS := 0.3
## Schwerpunkt über Schienenoberkante und über dem Wankpunkt der Federung.
const CENTRE_M := 1.4
const ARM_M := 0.9
## Schienenkopfbreite: Die Aufstandspunkte liegen um so viel weiter auseinander als die Spurweite.
const RAIL_HEAD_M := 0.07
## So lange muss die innere Schiene entlastet sein, bis das Fahrzeug entgleist.
const LIFT_S := 0.25
## Aufprall, ab dem das Fahrzeug aus dem Gleis springt.
const DERAIL_IMPACT_MPS := 7.0
## Lage nach dem Entgleisen: seitlich, abgesunken, geneigt.
const OFF_SIDE_M := 0.35
const OFF_DROP_M := 0.12
const OFF_LEAN_DEG := 4.0
const OFF_S := 0.6
## Gleislagefehler: Wellenlänge und Höhe in m.
const WAVES := [[3.1, 0.0006], [7.3, 0.0012], [12.7, 0.0018]]
const JOLT_S := 0.12
## Querfederung zwischen Fahrwerk und Aufbau, begrenzt durch Anschläge.
const SIDE_HZ := 1.1
const SIDE_DAMPING := 0.28
const SIDE_STOP_M := 0.03
## Harte Feder zwischen Rad und Fahrwerk.
const SHAKE_HZ := 4.2
const SHAKE_DAMPING := 0.18
## Schlag eines Radsatzes am Herzstück je m/s Fahrt, höchstens bis KNOCK_MPS: weiche Feder, harte Feder, zur Seite (alles m/s) und Wanken in
## Grad/s. Die Weichenzunge schlägt mit BLADE davon, eine Gleiskreuzung wie ein Herzstück.
const KNOCK_HEAVE := 0.0016
const KNOCK_SHAKE := 0.017
const KNOCK_SIDE := 0.007
const KNOCK_ROLL := 0.20
const KNOCK_MPS := 12.0
const BLADE := 0.45
## Kurzer Widerstand beim Einlaufen des Rads in die Lücke: So stark bremst ein Schlag den Aufbau in m/s² je m/s.
const KNOCK_TUG := 0.05
const TUG_S := 0.09

var derailed := false
## Größte unausgeglichene Querbeschleunigung aller Fahrwerke, nach rechts positiv.
var lateral_mps2 := 0.0
## Entlastung der bogeninneren Schiene: 0 gleich verteilt, ab 1 hebt das Rad ab.
var unloading := 0.0
## Wie TvVehicleState.sway.
var sway := PackedFloat64Array()
## Zahl der Schläge seit dem Einsetzen: je Radsatz einer an der Zunge, einer am Herzstück. force: Stärke des letzten, 0 bis 1.
var knocks := 0
var force := 0.0

var _pivot := PackedFloat64Array()
var _ends := PackedFloat64Array()
var _middle := 0.0
var _spread := 0.0
var _base_m: float
var _heave := PackedFloat64Array()
var _heave_v := PackedFloat64Array()
var _roll := PackedFloat64Array()
var _roll_v := PackedFloat64Array()
var _lifted := 0.0
var _side := 1.0
var _off := 0.0
var _side_at := PackedFloat64Array()
var _side_v := PackedFloat64Array()
var _shake := PackedFloat64Array()
var _shake_v := PackedFloat64Array()
var _wheelbase := PackedFloat64Array()
var _segment := PackedInt32Array()
var _at_m := PackedFloat64Array()
## Zweite Radsätze, die noch über die Stelle rollen: [Fahrwerk, restlicher Weg in m, Stärke].
var _due: Array[Array] = []
var _tug_s := 0.0
var _tug := 0.0
var _jolt := 0.0
var _jolt_s := 0.0


func _init(profile: Dictionary) -> void:
	_base_m = (profile.gauge_mm.value if profile.gauge_mm.value else 1435.0) / 1000.0 + RAIL_HEAD_M
	var at := 0.0
	_ends.append(at)
	for body: Dictionary in profile.bodies:
		at += body.length_m.value
		_ends.append(at)
	for bogie: Dictionary in profile.bogies:
		_pivot.append(bogie.offset_m.value)
		_wheelbase.append(bogie.wheelbase_m.value)
		_middle += bogie.offset_m.value * bogie.load_share
	for i in _pivot.size():
		_spread += profile.bogies[i].load_share * (_pivot[i] - _middle) ** 2
	for list: PackedFloat64Array in [_heave, _heave_v, _roll, _roll_v, _side_at, _side_v, _shake, _shake_v]:
		list.resize(_pivot.size())
	_write()


## Stoß durch Aufprall. change: Geschwindigkeitsänderung in Blickrichtung, impact: Annäherung beim Aufprall, beides in m/s.
func hit(change: float, impact: float) -> void:
	if _jolt_s <= 0.0 or absf(change) > absf(_jolt) * JOLT_S:
		_jolt = change / JOLT_S
		_jolt_s = JOLT_S
	if impact > DERAIL_IMPACT_MPS:
		derailed = true


## switches: Segmentpaar (kleinerer Index zuerst) -> 1 bei Fahrt über eine Weichenzunge. frogs: Segment -> Meter der Herzstücke und Kreuzungen. at: Segment und Meter je Fahrwerk. curvature: Krümmung in Blickrichtung je Fahrwerk, links positiv. lean_deg: Querneigung des Gleises.
func step(speed: float, acceleration: float, at: PackedFloat64Array, curvature: PackedFloat64Array, lean_deg: PackedFloat64Array, delta: float, switches := {}, frogs := {}) -> void:
	_roll_over(at, absf(speed), absf(speed) * delta, switches, frogs)
	if _jolt_s > 0.0:
		_jolt_s -= delta
		acceleration += _jolt
	if _tug_s > 0.0:
		_tug_s -= delta
		acceleration -= _tug * signf(speed)
	var heave_w := TAU * HEAVE_HZ
	var roll_w := TAU * ROLL_HZ
	var side_w := TAU * SIDE_HZ
	var shake_w := TAU * SHAKE_HZ
	lateral_mps2 = 0.0
	unloading = 0.0
	for i in _pivot.size():
		var push := speed * speed * curvature[i] + GRAVITY * sin(deg_to_rad(lean_deg[i]))
		if absf(push) > absf(lateral_mps2):
			lateral_mps2 = push
		unloading = maxf(unloading, absf(push) * CENTRE_M / (GRAVITY * _base_m / 2.0))
		# Beim Bremsen taucht die Front ein. Im Stand gibt es keine Anregung durch das Gleis.
		var pitch := acceleration * ARM_M * (_middle - _pivot[i]) / maxf(_spread, 1.0)
		var bump := _unevenness(at[i * 2], at[i * 2 + 1])
		_heave_v[i] += (pitch - heave_w * heave_w * (_heave[i] - bump) - 2.0 * HEAVE_DAMPING * heave_w * _heave_v[i]) * delta
		_heave[i] += _heave_v[i] * delta
		var target := rad_to_deg(SOFTNESS * push / GRAVITY)
		_roll_v[i] += (roll_w * roll_w * (target - _roll[i]) - 2.0 * ROLL_DAMPING * roll_w * _roll_v[i]) * delta
		_roll[i] += _roll_v[i] * delta
		# Im Bogen drückt es den Aufbau nach außen, dazu kommt die leichte Schlängelbewegung im Spurspiel.
		var drift := 0.7 * _unevenness(at[i * 2] + 0.7, at[i * 2 + 1]) * minf(absf(speed) / 3.0, 1.0)
		_side_v[i] += (push - side_w * side_w * (_side_at[i] - drift) - 2.0 * SIDE_DAMPING * side_w * _side_v[i]) * delta
		_side_at[i] += _side_v[i] * delta
		if absf(_side_at[i]) > SIDE_STOP_M:
			_side_at[i] = clampf(_side_at[i], -SIDE_STOP_M, SIDE_STOP_M)
			_side_v[i] *= -0.15
		_shake_v[i] += (-shake_w * shake_w * _shake[i] - 2.0 * SHAKE_DAMPING * shake_w * _shake_v[i]) * delta
		_shake[i] += _shake_v[i] * delta
	_lifted = _lifted + delta if unloading >= 1.0 else 0.0
	if not derailed:
		_side = signf(lateral_mps2) if lateral_mps2 != 0.0 else 1.0
		derailed = _lifted >= LIFT_S
	if derailed:
		_off = move_toward(_off, 1.0, delta / OFF_S)
	_write()


## Sucht Weichenzungen, Herzstücke und Kreuzungen, über die ein Fahrwerk in diesem Tick gerollt ist. Der zweite Radsatz folgt nach dem Achsstand.
func _roll_over(at: PackedFloat64Array, speed: float, way: float, switches: Dictionary, frogs: Dictionary) -> void:
	for i in range(_due.size() - 1, -1, -1):
		_due[i][1] -= way
		if _due[i][1] <= 0.0:
			_knock(_due[i][0], _due[i][2], speed)
			_due.remove_at(i)
	var known := _segment.size() == _pivot.size()
	_segment.resize(_pivot.size())
	_at_m.resize(_pivot.size())
	for i in _pivot.size():
		var now := int(at[i * 2])
		var here := at[i * 2 + 1]
		var before := _segment[i]
		var from := _at_m[i]
		_segment[i] = now
		_at_m[i] = here
		if not known or speed <= 0.3:
			continue
		if now != before:
			if switches.has(Vector2i(mini(now, before), maxi(now, before))):
				_hit(i, BLADE, speed)
		elif frogs.has(now):
			for frog: float in frogs[now]:
				if (from < frog) != (here < frog):
					_hit(i, 1.0, speed)


func _hit(bogie: int, strength: float, speed: float) -> void:
	_knock(bogie, strength, speed)
	_due.append([bogie, _wheelbase[bogie], strength])


## Schlag eines Radsatzes von unten und zur Seite.
func _knock(bogie: int, strength: float, speed: float) -> void:
	knocks += 1
	var hard := minf(speed, KNOCK_MPS) * strength
	force = hard / KNOCK_MPS
	var aside := 1.0 if knocks % 4 < 2 else -1.0
	_heave_v[bogie] += KNOCK_HEAVE * hard
	_shake_v[bogie] += KNOCK_SHAKE * hard
	_side_v[bogie] += KNOCK_SIDE * hard * aside
	_roll_v[bogie] += KNOCK_ROLL * hard * aside
	_tug = KNOCK_TUG * hard
	_tug_s = TUG_S


static func _unevenness(segment: float, at_m: float) -> float:
	var out := 0.0
	for wave: Array in WAVES:
		out += wave[1] * sin(TAU * at_m / wave[0] + segment)
	return out


## Wert an einer Stelle des Fahrzeugs: Gerade durch die beiden nächsten Fahrwerke, auch über die Enden hinaus.
func _between(values: PackedFloat64Array, along: float) -> float:
	if _pivot.size() == 1:
		return values[0]
	var i := 1
	while i < _pivot.size() - 1 and along > _pivot[i]:
		i += 1
	return values[i - 1] + (values[i] - values[i - 1]) * (along - _pivot[i - 1]) / (_pivot[i] - _pivot[i - 1])


func _write() -> void:
	var out := PackedFloat64Array()
	var drop := -OFF_DROP_M * _off
	var side := OFF_SIDE_M * _off * _side
	var lean := OFF_LEAN_DEG * _off * _side
	var high := _heave.duplicate()
	for i in high.size():
		high[i] += _shake[i]
	for body in _ends.size() - 1:
		out.append_array([_between(high, _ends[body]) + drop, _between(high, _ends[body + 1]) + drop, side + _between(_side_at, _ends[body]), side + _between(_side_at, _ends[body + 1]),
			_between(_roll, (_ends[body] + _ends[body + 1]) / 2.0) + lean])
	for i in _pivot.size():
		out.append_array([drop, drop, side, side, lean])
	sway = out


func save() -> Dictionary:
	return {"derailed": derailed, "side": _side}


func restore(state: Dictionary) -> void:
	derailed = state.get("derailed", false)
	_side = state.get("side", 1.0)
	_off = 1.0 if derailed else 0.0
	_write()
