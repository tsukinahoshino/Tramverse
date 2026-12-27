extends RefCounted
## Türen eines Fahrzeugs: Freigabe, Türtaster, Lichtschranke, Warnton und Türschleife.
##
## Einfach (single false): Freigabe öffnet alle Türen, Schließen schließt alle nach dem Warnton.
## Einzeln (single true): Freigegebene Türen öffnet, wer den Taster drückt. Steht niemand mehr in der Lichtschranke, schließt jede Tür von
## selbst wieder. Erst „Türen zu“ nimmt die Freigabe zurück, erst danach kann die Türschleife schließen. Zeiten sind Annahmen.

const MOVE_S := 1.6
const WARNING_S := 2.2
const OPEN_S := 4.0
const SENSOR_S := 0.6
## So weit bleibt eine klemmende Tür offen. So oft öffnet eine Tür mit verschmutzter Lichtschranke wieder.
const JAM_AT := 0.45
const SENSOR_TRIES := 2

var single := false
var released := false
var opening := PackedFloat64Array()
## Türen, die der Fahrer abgesperrt hat, die klemmen oder deren Lichtschranke verschmutzt ist.
var locked_out := PackedByteArray()
var jammed := PackedByteArray()
var blind := PackedByteArray()
## War seit der letzten Freigabe offen. Diese Türen leuchten nach dem Schließen rot, bis der Wagen anfährt.
var used := PackedByteArray()
## Vordere Tür, -1 ohne Türen.
var front := -1

## Soll offen sein, Restzeit bis zum Schließen, Rest des Warntons, Fehlversuche, von Hand geöffnet.
var _open := PackedByteArray()
var _stay := PackedFloat64Array()
var _warn := PackedFloat64Array()
var _tries := PackedByteArray()
var _by_hand := false
## Nur einfach: gemeinsames Schließen läuft, Rest des Warntons.
var _closing := false
var _timer := 0.0
var _seen := [false, false, false]


func _init(doors: Array) -> void:
	for list: PackedFloat64Array in [opening, _stay, _warn]:
		list.resize(doors.size())
	for list: PackedByteArray in [locked_out, jammed, blind, used, _open, _tries]:
		list.resize(doors.size())
	for i in doors.size():
		if doors[i].side == "right" and (front < 0 or doors[i].offset_m.value < doors[front].offset_m.value):
			front = i


func widest() -> float:
	var out := 0.0
	for share in opening:
		out = maxf(out, share)
	return out


## Türschleife geschlossen: Alle Türen sind zu und keine ist freigegeben.
func locked() -> bool:
	return not released and widest() <= 0.0


## Leuchte je Tür, Werte TvVehicleState.DOOR_…
func lights(power: bool) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(opening.size())
	if not power:
		return out
	for i in opening.size():
		var closing := opening[i] > 0.0 and (_warn[i] > 0.0 or _open[i] == 0 or _closing)
		if locked_out[i] == 0:
			out[i] = TvVehicleState.DOOR_CLOSING if closing else TvVehicleState.DOOR_FREE if opening[i] > 0.0 or released and not _closing else TvVehicleState.DOOR_SHUT if used[i] == 1 else TvVehicleState.DOOR_DARK
	return out


## Läuft gerade der Warnton oder eine Tür zu?
func moving_shut() -> bool:
	if _closing:
		return true
	for i in opening.size():
		if _warn[i] > 0.0 or _open[i] == 0 and opening[i] > 0.0:
			return true
	return false


## Türtaster oder Lichtschranke. Ohne Freigabe hält nur, wer schon in der offenen Tür steht.
func request(i: int) -> void:
	if not single or i < 0 or i >= opening.size() or locked_out[i] == 1:
		return
	if released:
		_open[i] = 1
		_stay[i] = OPEN_S
		_warn[i] = 0.0
	elif opening[i] > 0.3 and _open[i] == 1:
		_stay[i] = SENSOR_S


## power: Batterie ist an. standing: Das Fahrzeug steht. may_release: langsam genug für die Freigabe.
func step(release: bool, close: bool, front_button: bool, power: bool, standing: bool, may_release: bool, delta: float) -> void:
	var edges := [release and not _seen[0], close and not _seen[1], front_button and not _seen[2]]
	_seen = [release, close, front_button]
	if not power:
		return
	if edges[0] and may_release:
		if not released:
			used.fill(0)
		released = true
		_closing = false
	if edges[2] and standing and front >= 0 and not released:
		_by_hand = _open[front] == 0
		_open[front] = int(_by_hand)
		_warn[front] = 0.0 if _by_hand else WARNING_S
	if single:
		_single(edges[1], standing, delta)
	else:
		_together(edges[1], standing, delta)


func _together(close: bool, standing: bool, delta: float) -> void:
	if close and released and not _closing:
		_closing = true
		_timer = WARNING_S
	if released and not _closing and standing:
		for i in opening.size():
			_open[i] = 1
			_move(i, true, delta)
	elif _closing:
		_timer -= delta
		if _timer <= 0.0:
			for i in opening.size():
				# Die Lichtschranke hat gemeldet: erst wieder ganz auf, dann der nächste Versuch.
				var again := _open[i] == 1 and _tries[i] > 0 and opening[i] < 1.0
				_open[i] = int(again)
				_move(i, again, delta)
			if widest() <= 0.0:
				released = false
				_closing = false
	elif not released:
		_by_front(delta)


func _by_front(delta: float) -> void:
	if front < 0:
		return
	if _open[front] == 1:
		_move(front, true, delta)
	else:
		_warn[front] -= delta
		if _warn[front] <= 0.0 and opening[front] > 0.0:
			_move(front, false, delta)


func _single(close: bool, standing: bool, delta: float) -> void:
	if close:
		released = false
		for i in opening.size():
			if _open[i] == 1 and not (_by_hand and i == front):
				_stay[i] = minf(_stay[i], SENSOR_S)
	for i in opening.size():
		if _open[i] == 1:
			if not standing and opening[i] <= 0.0:
				_open[i] = 0
				continue
			_move(i, true, delta)
			if opening[i] >= 1.0 and not (_by_hand and i == front):
				_stay[i] -= delta
				if _stay[i] <= 0.0:
					_open[i] = 0
					_warn[i] = WARNING_S
		elif opening[i] > 0.0:
			_warn[i] = maxf(_warn[i] - delta, 0.0)
			if _warn[i] <= 0.0:
				_move(i, false, delta)


func _move(i: int, up: bool, delta: float) -> void:
	if up:
		if locked_out[i] == 0:
			opening[i] = minf(1.0, opening[i] + delta / MOVE_S)
			used[i] = 1
		return
	var floor_at := JAM_AT if jammed[i] == 1 and locked_out[i] == 0 else 0.0
	if blind[i] == 1 and locked_out[i] == 0 and _tries[i] < SENSOR_TRIES and opening[i] < 0.5:
		_tries[i] += 1
		_open[i] = 1
		_stay[i] = SENSOR_S
		return
	opening[i] = maxf(minf(opening[i], floor_at), opening[i] - delta / MOVE_S)
	if opening[i] <= 0.0:
		_tries[i] = 0


## Absperren von Hand: Der Fahrer drückt die Tür zu, sie bleibt außer Betrieb.
func lock_out(i: int, on: bool) -> void:
	if i >= 0 and i < locked_out.size():
		locked_out[i] = int(on)
		if on:
			_open[i] = 0
			_warn[i] = 0.0


func save() -> Dictionary:
	return {"released": released, "opening": Array(opening), "open": Array(_open), "stay": Array(_stay), "warn": Array(_warn), "tries": Array(_tries), "used": Array(used),
		"by_hand": _by_hand, "closing": _closing, "timer": _timer}


func restore(state: Dictionary) -> void:
	released = state.released
	for pair: Array in [[opening, "opening"], [_stay, "stay"], [_warn, "warn"], [_open, "open"], [_tries, "tries"], [used, "used"]]:
		var from: Array = state.get(pair[1], [])
		for i in mini(from.size(), pair[0].size()):
			pair[0][i] = from[i]
	_by_hand = state.by_hand
	_closing = state.closing
	_timer = state.timer
