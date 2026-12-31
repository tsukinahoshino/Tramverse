extends RefCounted
## Fahrgäste warten an den Bahnsteigen und wechseln bei offenen Türen. Ankünfte, Tagesgang, Aussteigeranteil und
## Türdurchsatz sind Annahmen, keine Zählwerte.

const Run := preload("res://systems/simulation/run.gd")

## Ankünfte je Bahnsteig und Stunde zur Mittagszeit und der Tagesgang je Stunde.
const PER_HOUR := 30.0
## Spielmodell: Personen pro Sekunde und 0,65 m Türbreite. Kein gemessener VBBr-Wert.
const FLOW_PER_LANE_S := 0.8

## So oft braucht jemand an einem Halt die Rampe. Spielregel.
const RAMP_SHARE := 0.04
const DAY := [0.1, 0.05, 0.05, 0.05, 0.2, 0.5, 1.2, 2.0, 1.6, 1.0, 0.9, 1.0, 1.1, 1.2, 1.3, 1.6, 1.8, 1.7, 1.2, 0.8, 0.6, 0.5, 0.3, 0.2]

var level := 0.0
var waiting: Dictionary[StringName, float] = {}
var _rng := RandomNumberGenerator.new()


## Fahrzeugweite Rate aus der Summe der Türbreiten, bevor der Anteil offener Türen angewendet wird.

static func door_rate(width_m: float) -> float:
	return maxf(width_m / 0.65 * FLOW_PER_LANE_S, 0.5)


## Zu Betriebsbeginn warten so viele, wie in fünf Minuten ankommen.
func reset(platforms: Array, second: float, seed_text: String) -> void:
	_rng.seed = hash(seed_text)
	waiting.clear()
	for id: StringName in platforms:
		waiting[id] = _rate(second) * 300.0 * level


func _rate(second: float) -> float:
	return PER_HOUR * DAY[floori(second / 3600.0) % 24] / 3600.0


func tick(delta_s: float, second: float) -> void:
	var more := _rate(second) * level * delta_s
	for id in waiting:
		waiting[id] = minf(waiting[id] + more, 120.0)


func count(platform_id: StringName) -> int:
	return floori(waiting.get(platform_id, 0.0))


## Legt fest, wer an diesem Halt aussteigt und in welcher Reihenfolge die Türtaster gedrückt werden.
func prepare(run: Run, everyone_off: bool) -> void:
	if run.alighting < 0:
		run.alighting = run.on_board if everyone_off else roundi(run.on_board * _rng.randf_range(0.1, 0.35))
		run.exchange = 0.0
		run.order.clear()
		for i in run.widths.size():
			run.order.insert(_rng.randi_range(0, run.order.size()), i)
		if run.single and level > 0.0 and not everyone_off and _rng.randf() < RAMP_SHARE:
			run.ramp = 1


## Fahrgastwechsel eines Fahrzeugs am Bahnsteig: erst steigen Leute aus, dann ein. everyone_off am letzten Halt,
## may_board ohne nächste Fahrt false.
func exchange(run: Run, platform_id: StringName, everyone_off: bool, may_board: bool, delta_s: float, open_share := 1.0) -> void:
	prepare(run, everyone_off)
	run.exchange += run.doors_per_s * open_share * delta_s
	var people := floori(run.exchange)
	run.exchange -= people
	var out := mini(people, run.alighting)
	run.alighting -= out
	run.on_board -= out
	people -= out
	var boarding := mini(mini(people, count(platform_id)), run.capacity - run.on_board) if may_board else 0
	if boarding > 0:
		run.on_board += boarding
		waiting[platform_id] -= boarding
	run.boarding = run.alighting > 0 or may_board and count(platform_id) > 0 and run.on_board < run.capacity


## Türen zu oder Halt verlassen: Der nächste Halt zählt neu.
func close(run: Run) -> void:
	run.alighting = -1
	run.boarding = false


func save() -> Dictionary:
	return {"level": level, "seed": str(_rng.seed), "rng": str(_rng.state), "waiting": waiting.duplicate()}


func restore(state: Dictionary) -> void:
	level = state.level
	_rng.seed = int(state.seed)
	_rng.state = int(state.rng)
	waiting.clear()
	for id: String in state.waiting:
		waiting[StringName(id)] = state.waiting[id]
