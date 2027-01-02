extends RefCounted
## Selbst zu Fuß durch die Halle: Der Spieler lenkt Schritt und Blick. Dieses Skript hält ihn auf dem Boden, lässt ihn nicht durch Wagen,
## Wände und Stützen, führt ihn über die Treppe auf den Dachstand und durch offene Türen in den Wagen. Es kennt keine Szene, nur Maße.
##
## Alle Lagen im Rahmen der Halle wie in depot_hall.gd: x rechts, z ab Wagenspitze nach hinten, Höhen ab Schienenoberkante.

const RADIUS_M := 0.26
const EYE_M := 1.70
const CROUCH_M := 0.62
const WALK_MPS := 1.9
const RUN_MPS := 3.8
## So schnell folgen Tempo, Hocke und Höhe, je Sekunde.
const EASE := 9.0
const STEP_M := 0.74
const FLOOR_STEP_M := 0.1
const BOB_M := 0.035
const PITCH_MAX := 1.35
## Eine Tür lässt sich aus dieser Entfernung bedienen und ab dieser Öffnung durchschreiten.
const REACH_M := 1.7
const OPEN_ENOUGH := 0.7
## Halbe Breite des Gangs zwischen den Sitzen.
const AISLE_M := 0.34
const NEAR_BOGIE_M := 2.6
## Hallentür: Abstand vom Eingang und halbe Breite.
const GATE_M := 1.15
const GATE_HALF_M := 0.50

## Füße, Blick nach links und nach oben in rad.
var feet := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var crouched := false
## ground, stairs, deck oder car.
var area := &"ground"
## Türen des Wagens: {z, half, side, open: 0 bis 1, wanted, limit, used}. open stellt step().
var doors: Array[Dictionary] = []
var bogies := PackedFloat64Array()
## Hindernisse auf dem Hallenboden von oben gesehen (x, z).
var blocks: Array[Rect2] = []
## Begehbare Fläche: x von bis, und die Stirnwände als [z bei x = 0, Steigung].
var span := Vector2(-7.0, 5.0)
var front := Vector2(-8.0, 0.0)
var back := Vector2(40.0, 0.0)
## Treppe von unten nach oben und die Flächen des Dachstands.
var stairs := PackedVector3Array()
var stair_half_m := 0.4
var decks: Array[Rect2] = []
var deck_m := 3.3
## Der eigene Wagen: halbe Breite, Bodenhöhen in der Gangmitte ab der Nase alle FLOOR_STEP_M (ein Wert: überall gleich), Gang von bis.
## Dahinter oder davor sind Fahrerraum und Heck.
var car_half_m := 1.15
var floors := PackedFloat32Array([0.36])
var aisle := Vector2(2.4, 28.0)
## Eingang: erster Punkt und Richtung herein. Mit has_gate steht dahinter eine Tür, die erst aufgehen muss.
var entry := PackedVector3Array()
var has_gate := false
var gate_open := 0.0
var gate_wanted := 0.0
## Hof vor der Halle: Mitte der Tür in der Wand, Richtung nach draußen (null: kein Hof) und die begehbare Fläche davor.
var door_at := Vector2.ZERO
var yard_out := Vector2.ZERO
var yard := Rect2()

var _speed := Vector2.ZERO
var _eye := EYE_M
var _rise := 0.0
var _stride := 0.0


## Ein Schritt in der Zeit. move: rechts und vorwärts, höchstens Länge 1. turn: Blick nach rechts und oben in Grad.
func step(move: Vector2, turn: Vector2, run: bool, delta: float) -> void:
	yaw = wrapf(yaw - deg_to_rad(turn.x), -PI, PI)
	pitch = clampf(pitch + deg_to_rad(turn.y), -PITCH_MAX, PITCH_MAX)
	var soft := 1.0 - exp(-EASE * delta)
	var pace := (RUN_MPS if run and not crouched else WALK_MPS) * (0.45 if crouched else 0.6 if area == &"stairs" else 1.0)
	_speed = _speed.lerp(move.limit_length(1.0) * pace, soft)
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	var way := (ahead * _speed.y + Vector2(-ahead.y, ahead.x) * _speed.x) * delta
	for door in doors:
		door.open = move_toward(door.open, minf(float(door.wanted), door.limit), delta / 1.4)
	gate_open = move_toward(gate_open, gate_wanted, delta / 1.1)
	var before := Vector2(feet.x, feet.z)
	# Kleine Teilstücke, damit bei ruckelndem Bild niemand durch eine Wand springt
	var parts := maxi(1, ceili(way.length() / 0.12))
	for i in parts:
		_go(way / parts)
	var gone := Vector2(feet.x, feet.z).distance_to(before)
	_stride += gone / STEP_M
	_eye = lerpf(_eye, CROUCH_M if crouched else EYE_M, soft)
	_rise = lerpf(_rise, feet.y, 1.0 - exp(-14.0 * delta))


## Augen mit Blick und leichtem Schritt.
func eyes() -> Transform3D:
	var bob := absf(sin(_stride * PI)) * BOB_M * clampf(_speed.length() / WALK_MPS, 0.0, 1.0)
	return Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0.0)), Vector3(feet.x, _rise + _eye + bob, feet.z))


## Anfang des Rundgangs: am Eingang, Blick hinein.
func start() -> void:
	place_at(entry[0] * Vector3(1, 0, 1), entry[1] * Vector3(1, 0, 1))


func place_at(at: Vector3, toward: Vector3) -> void:
	feet = at
	_rise = at.y
	area = &"ground"
	crouched = false
	_speed = Vector2.ZERO
	var look := toward - at
	yaw = atan2(-look.x, -look.z)
	pitch = 0.0


func steps() -> int:
	return floori(_stride)


## Prüfstelle, an der der Spieler gerade steht, leer ohne.
func place() -> StringName:
	match area:
		&"deck":
			return &"roof"
		&"car":
			return &"interior"
		&"ground":
			var beside := absf(feet.x) - car_half_m
			if feet.z < -0.5:
				return &"front" if Vector2(feet.x, feet.z).length() < 6.5 and absf(feet.x) < 4.0 else &""
			if beside > 2.6:
				return &""
			if crouched:
				for z in bogies:
					if absf(feet.z - z) < NEAR_BOGIE_M:
						return &"running-gear"
				return &""
			var near := _near_door()
			if near >= 0 and doors[near].used:
				return &"doors"
	return &""


## Was die Handlungstaste jetzt täte: [Art, Nummer der Tür], leer ohne.
func action() -> Array:
	if has_gate and gate_wanted < 0.5 and _at_gate():
		return [&"gate", -1]
	if area == &"car" and feet.z < aisle.x + 1.0 and cos(yaw) > 0.3:
		return [&"sit", -1]
	var near := _near_door()
	if near >= 0:
		return [&"close" if doors[near].wanted > 0.5 else &"open", near]
	if area == &"car" and feet.z < aisle.x + 1.6:
		return [&"sit", -1]
	return []


func use_gate() -> void:
	gate_wanted = 1.0


## Wer schon im Betriebshof ist, steht gleich drinnen, die Tür offen hinter sich.
func skip_gate() -> void:
	if not has_gate or entry.size() < 2:
		return
	gate_wanted = 1.0
	gate_open = 1.0
	place_at(entry[1] * Vector3(1, 0, 1), (entry[1] * 2.0 - entry[0]) * Vector3(1, 0, 1))


## Nah genug an der Hallentür, um sie zu öffnen.
func _at_gate() -> bool:
	var door := door_at
	if yard_out == Vector2.ZERO:
		var into := (entry[1] - entry[0]) * Vector3(1, 0, 1)
		door = Vector2(entry[0].x, entry[0].z) + Vector2(into.x, into.z).normalized() * GATE_M
	return Vector2(feet.x, feet.z).distance_to(door) < 2.2


func use_door(number: int) -> void:
	var door := doors[number]
	# Niemand schließt eine Tür, in der er steht
	if door.wanted > 0.5 and _in_doorway(door):
		return
	door.wanted = 0.0 if door.wanted > 0.5 else 1.0
	door.used = true


## Nächste Tür in Reichweite, die vor dem Spieler liegt, sonst -1.
func _near_door() -> int:
	if area != &"ground" and area != &"car":
		return -1
	var best := -1
	var least := REACH_M
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	for i in doors.size():
		var to := Vector2(doors[i].side * car_half_m - feet.x, doors[i].z - feet.z)
		var far := Vector2(maxf(absf(to.x) - 0.1, 0.0), maxf(absf(to.y) - doors[i].half, 0.0)).length()
		if signf(feet.x) != doors[i].side and area == &"ground":
			continue
		if far < least and (to.length() < 0.7 or ahead.dot(to.normalized()) > 0.25):
			least = far
			best = i
	return best


func _in_doorway(door: Dictionary) -> bool:
	return absf(feet.z - door.z) < door.half + 0.1 and absf(absf(feet.x) - car_half_m) < 0.45 and signf(feet.x) == door.side


func _go(way: Vector2) -> void:
	match area:
		&"ground":
			_on_ground(way)
		&"stairs":
			_on_stairs(way)
		&"deck":
			_on_deck(way)
		&"car":
			_in_car(way)


func _on_ground(way: Vector2) -> void:
	var at := Vector2(feet.x, feet.z) + way
	# Durch eine offene Tür in den Wagen
	for door in doors:
		if door.open >= OPEN_ENOUGH and absf(at.y - door.z) < door.half - 0.16 and at.x * door.side > 0.0 \
				and at.x * door.side < car_half_m + RADIUS_M + 0.05 and way.x * door.side < 0.0:
			area = &"car"
			crouched = false
			_in_car(way)
			return
	# Auf die Treppe nur von unten, zwischen den Wangen
	if stairs.size() == 2:
		var t := _up(at.y)
		if absf(at.x - stairs[0].x) < stair_half_m - 0.06 and t > -0.10 and t < 0.25 and way.y * signf(stairs[1].z - stairs[0].z) > 0.0:
			area = &"stairs"
			crouched = false
			_on_stairs(way)
			return
	for turn in 3:          # in Ecken drücken zwei Kanten gegeneinander
		for block in blocks:
			at = _out_of(at, block)
	# Zwischen Hof und Halle steht eine Wand, durch die es nur durch die offene Tür geht
	var from := Vector2(feet.x, feet.z)
	var along := yard_out.orthogonal()
	var was := (from - door_at).dot(yard_out)
	var open := yard_out != Vector2.ZERO and gate_open >= OPEN_ENOUGH
	var half := GATE_HALF_M - 0.14
	var passing := open and absf((at - door_at).dot(along)) <= half and absf((at - door_at).dot(yard_out)) < 0.6
	if not passing:
		if yard_out != Vector2.ZERO and was > 0.0:
			at = at.clamp(yard.position + Vector2.ONE * RADIUS_M, yard.end - Vector2.ONE * RADIUS_M)
		else:
			at.x = clampf(at.x, span.x + RADIUS_M, span.y - RADIUS_M)
			at.y = clampf(at.y, front.x + front.y * at.x + RADIUS_M, back.x + back.y * at.x - RADIUS_M)
		var now := (at - door_at).dot(yard_out)
		if yard_out != Vector2.ZERO and (was * now < 0.0 or absf(now) < RADIUS_M - 0.001):
			if open and absf((from - door_at).dot(along)) <= half and absf(was) < 0.6:
				at -= along * (at - from).dot(along)      # in der Tür: nur hindurch, nicht in den Rahmen
			else:
				at += yard_out * (signf(was) * RADIUS_M - now)
	for block in blocks:    # zwischen Wand und Hindernis ist kein Platz: stehen bleiben
		if _out_of(at, block).distance_to(at) > 0.03:
			return
	if has_gate and yard_out == Vector2.ZERO and not _through_gate(at):
		# am Türrahmen entlang: nur hinein oder nur zur Seite
		var into := (entry[1] - entry[0]) * Vector3(1, 0, 1)
		var deep := Vector2(into.x, into.z).normalized()
		var go := at - from
		at = from + deep * go.dot(deep)
		if not _through_gate(at):
			at = from + go - deep * go.dot(deep)
			if not _through_gate(at):
				return
	feet = Vector3(at.x, 0.0, at.y)


## Vor der Hallentür geht es nur durch die offene Tür weiter. Einen Schritt dahinter ist sie vergessen.
func _through_gate(at: Vector2) -> bool:
	var into := ((entry[1] - entry[0]) * Vector3(1, 0, 1)).normalized()
	var off := Vector3(at.x, 0, at.y) - entry[0] * Vector3(1, 0, 1)
	var deep := off.dot(into)
	if deep > GATE_M + 0.9:
		has_gate = false
		return true
	var aside := absf(off.cross(into).y)
	if deep > GATE_M - RADIUS_M and (gate_open < OPEN_ENOUGH or aside > GATE_HALF_M - 0.14):
		return false
	return deep > -0.6 and aside < 2.5


static func _out_of(at: Vector2, block: Rect2) -> Vector2:
	var near := at.clamp(block.position, block.end)
	var off := at - near
	var far := off.length()
	if far >= RADIUS_M:
		return at
	if far > 0.0001:
		return near + off / far * RADIUS_M
	var ways := [at.x - block.position.x, block.end.x - at.x, at.y - block.position.y, block.end.y - at.y]
	var least: float = ways.min()
	match ways.find(least):
		0: return Vector2(block.position.x - RADIUS_M, at.y)
		1: return Vector2(block.end.x + RADIUS_M, at.y)
		2: return Vector2(at.x, block.position.y - RADIUS_M)
	return Vector2(at.x, block.end.y + RADIUS_M)


## Anteil der Treppe bis zu dieser Tiefe, 0 unten und 1 oben.
func _up(z: float) -> float:
	return (z - stairs[0].z) / (stairs[1].z - stairs[0].z)


func _on_stairs(way: Vector2) -> void:
	var at := Vector2(feet.x, feet.z) + way
	at.x = clampf(at.x, stairs[0].x - stair_half_m + 0.24, stairs[0].x + stair_half_m - 0.24)
	var t := _up(at.y)
	if t < -0.10:
		area = &"ground"
		feet = Vector3(at.x, 0.0, at.y)
		return
	if t > 1.0:
		# Oben weiter, sobald die Fläche Platz bietet
		var on := at + Vector2(0, signf(stairs[1].z - stairs[0].z) * 0.02)
		area = &"deck"
		feet = Vector3(on.x, deck_m, on.y)
		return
	feet = Vector3(at.x, clampf(t, 0.0, 1.0) * deck_m, at.y)


func _on_deck(way: Vector2) -> void:
	var from := Vector2(feet.x, feet.z)
	var back_down := signf(stairs[0].z - stairs[1].z)
	var at := from + way
	if absf(at.x - stairs[1].x) < stair_half_m - 0.1 and _up(at.y) <= 1.0 and way.y * back_down > 0.0 and _up(at.y) > 0.9:
		area = &"stairs"
		_on_stairs(way)
		return
	for option: Vector2 in [at, Vector2(at.x, from.y), Vector2(from.x, at.y)]:
		if _on_any_deck(option):
			feet = Vector3(option.x, deck_m, option.y)
			return


func _on_any_deck(at: Vector2) -> bool:
	# Am Austritt der Treppe gibt es kein Geländer
	var gate := absf(at.x - stairs[1].x) < stair_half_m - 0.1 and absf(at.y - stairs[1].z) < 0.5 and _up(at.y) >= 1.0
	return gate or decks.any(func(deck: Rect2) -> bool: return deck.has_point(at))


func _in_car(way: Vector2) -> void:
	var from := Vector2(feet.x, feet.z)
	var at := from + way
	for option: Vector2 in [at, Vector2(at.x, from.y), Vector2(from.x, at.y)]:
		if not _inside(option):
			continue
		var out := absf(option.x) - car_half_m
		if out > RADIUS_M + 0.06:
			area = &"ground"
			feet = Vector3(option.x, 0.0, option.y)
			return
		feet = Vector3(option.x, floor_m(option.y) * (1.0 - smoothstep(-0.30, 0.10, out)), option.y)
		return
	# Wer nicht mehr im erlaubten Streifen steht (Tür ging zu), rückt zur Mitte
	if not _inside(from):
		var z := clampf(feet.z, aisle.x, aisle.y)
		feet = Vector3(move_toward(feet.x, 0.0, 0.06), floor_m(z), z)


## Boden im Wagen an dieser Stelle des Gangs. Vor dem Gang steht der Fahrersitz, dort gilt die Höhe am Anfang.
func floor_m(z: float) -> float:
	return floors[clampi(roundi(clampf(z, aisle.x, aisle.y) / FLOOR_STEP_M), 0, floors.size() - 1)]


func _inside(at: Vector2) -> bool:
	if absf(at.x) <= AISLE_M and at.y >= aisle.x and at.y <= aisle.y:
		return true
	for door in doors:
		if absf(at.y - door.z) < door.half - 0.12 and at.x * door.side > -AISLE_M:
			# im Türraum bis vor die Blätter, durch die offene Tür hinaus
			if at.x * door.side < car_half_m - 0.36 or door.open >= OPEN_ENOUGH:
				return true
	return false
