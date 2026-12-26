extends RefCounted
## Federung und Querkräfte: Der Aufbau wankt, nickt und federt über den Fahrwerken und kippt im Bogen, wenn das Fahrzeug zu schnell ist.
##
## Je Fahrwerk schwingen Höhe und Wankwinkel als gedämpfte Feder. Die Werte der Wagenkastenenden entstehen daraus durch Verbinden der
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
## Stoß beim Überfahren einer Weiche: senkrechte Geschwindigkeit je m/s Fahrt und Wanken in Grad/s je m/s, beides höchstens bis KNOCK_MPS.
const KNOCK_HEAVE := 0.0022
const KNOCK_ROLL := 0.055
const KNOCK_MPS := 12.0

var derailed := false
## Größte unausgeglichene Querbeschleunigung aller Fahrwerke, nach rechts positiv.
var lateral_mps2 := 0.0
## Entlastung der bogeninneren Schiene: 0 gleich verteilt, ab 1 hebt das Rad ab.
var unloading := 0.0
## Wie TvVehicleState.sway.
var sway := PackedFloat64Array()
## Zahl der Fahrwerke, die seit dem Einsetzen über ein Weichenherz gerollt sind.
var knocks := 0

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
var _segment := PackedInt32Array()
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
		_middle += bogie.offset_m.value * bogie.load_share
	for i in _pivot.size():
		_spread += profile.bogies[i].load_share * (_pivot[i] - _middle) ** 2
	for list: PackedFloat64Array in [_heave, _heave_v, _roll, _roll_v]:
		list.resize(_pivot.size())
	_write()


## Stoß durch Aufprall. change: Geschwindigkeitsänderung in Blickrichtung, impact: Annäherung beim Aufprall, beides in m/s.
func hit(change: float, impact: float) -> void:
	if _jolt_s <= 0.0 or absf(change) > absf(_jolt) * JOLT_S:
		_jolt = change / JOLT_S
		_jolt_s = JOLT_S
	if impact > DERAIL_IMPACT_MPS:
		derailed = true


## switches: Segmentpaar (kleinerer Index zuerst) -> 1 bei Fahrt über eine Weiche. at: Segment und Meter je Fahrwerk. curvature: Krümmung in Blickrichtung je Fahrwerk, links positiv. lean_deg: Querneigung des Gleises.
func step(speed: float, acceleration: float, at: PackedFloat64Array, curvature: PackedFloat64Array, lean_deg: PackedFloat64Array, delta: float, switches := {}) -> void:
	_knock(at, absf(speed), switches)
	if _jolt_s > 0.0:
		_jolt_s -= delta
		acceleration += _jolt
	var heave_w := TAU * HEAVE_HZ
	var roll_w := TAU * ROLL_HZ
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
	_lifted = _lifted + delta if unloading >= 1.0 else 0.0
	if not derailed:
		_side = signf(lateral_mps2) if lateral_mps2 != 0.0 else 1.0
		derailed = _lifted >= LIFT_S
	if derailed:
		_off = move_toward(_off, 1.0, delta / OFF_S)
	_write()


## Ein Fahrwerk, das an einer Weiche das Segment wechselt, bekommt einen Schlag von unten und einen zur Seite.
func _knock(at: PackedFloat64Array, speed: float, switches: Dictionary) -> void:
	var known := _segment.size() == _pivot.size()
	_segment.resize(_pivot.size())
	for i in _pivot.size():
		var now := int(at[i * 2])
		var before := _segment[i]
		_segment[i] = now
		if known and now != before and speed > 0.3 and switches.has(Vector2i(mini(now, before), maxi(now, before))):
			knocks += 1
			var hard := minf(speed, KNOCK_MPS)
			_heave_v[i] += KNOCK_HEAVE * hard
			_roll_v[i] += KNOCK_ROLL * hard * (1.0 if knocks % 2 == 0 else -1.0)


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
	for body in _ends.size() - 1:
		out.append_array([_between(_heave, _ends[body]) + drop, _between(_heave, _ends[body + 1]) + drop, side, side,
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
