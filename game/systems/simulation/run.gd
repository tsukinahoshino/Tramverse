extends RefCounted
## Ein Kurs auf der Strecke, gefahren vom Spieler oder von der KI: Vorschau, Halte, Reservierungen und Haltepunkte.

const ThreeWay := preload("res://systems/simulation/three_way.gd")

const SIGHT_M := 900.0
## Fenster um den Halteplatz, in dem ein Halt zählt: so weit davor und so weit darüber hinaus.
const STOP_EARLY_M := 12.0
const STOP_LATE_M := 3.0
## Angenommene Verzögerung beim Vorausschauen auf niedrigere Geschwindigkeiten.
const PLAN_MPS2 := 0.8
## So weit voraus wird reserviert: Anhalteweg mit dieser Verzögerung plus Zuschlag, höchstens LOOK_MAX_M.
const RESERVE_MPS2 := 0.7
const RESERVE_MARGIN_M := 25.0
const LOOK_MAX_M := 150.0
## Passt zwischen zwei Elemente kein Fahrzeug, werden sie zusammen reserviert.
const GAP_M := 8.0
## So nah vor einem Bahnsignal an einer Straßenkreuzung meldet sich der Kurs an.
const REQUEST_M := 80.0
## So weit hinter einem Halt darf eine Ampel liegen, damit sie schon mit der Abfertigung angefordert wird.
const DISPATCH_M := 60.0
## Richtungswechsel, ab dem ein Kurs als abbiegend gilt, gemessen über TURN_M hinter dem Signal.
const TURN_DEG := 25.0
const TURN_M := 45.0

var course: StringName
## IBIS angemeldet: Voranmeldung an Ampeln möglich.
var radio := true
## Am Halt, Abfahrtszeit erreicht.
var dispatch := false
## Anmeldung an Ampeln für die Anzeige, siehe TvGuidance.priority.
var priority: StringName
var handle := -1
var ai := true
var length_m := 0.0
var capacity := 0
## Der Fahrer öffnet bei dieser Bauart alle Türen zugleich.
var central := false
## Fahrgäste, die pro Sekunde durch alle Türen passen.
var doors_per_s := 1.0
var on_board := 0
## Abgestellter Wagen nach dem Trennen eines Zuges: kein Auftrag, kein Fahrer.
var parked := false
## Für die Anzeige, siehe TvGuidance.coupling und walk.
var coupling := &""
var walk := &""
var taken_over := false            # gerade unterwegs übernommen
## Der laufende Halt ist der letzte der Fahrt.
var last_stop := false
## Bruchteile beim Fahrgastwechsel und noch Aussteigende am jetzigen Halt.
var exchange := 0.0
var alighting := -1
var boarding := false
## Einzeltüren: Der Halt zählt schon mit der Freigabe. widths: Breite je Tür, order: in dieser Reihenfolge drücken Fahrgäste die Taster.
var single := false
var widths := PackedFloat64Array()
var order: Array = []
## Rampe: 0 nicht gebraucht, 1 angefragt, 2 wird angelegt. ramp_s: Rest.
var ramp := 0
var ramp_s := 0.0
## Alle Fahrgäste sollen aussteigen, egal wo.
var clearing := false
## Nur KI: Panne bis zu dieser Sekunde.
var broken_until := -1.0

var trip_id: StringName
var job: TvDuty
## Bahnsteige, an denen die Fahrt noch hält. Leer: an allen.
var serves := {}
## Weiche -> gewünschte Seite nach dem Fahrweg.
var wanted: Dictionary[StringName, StringName] = {}
## Dreiwegeweichen des Netzes, für alle Kurse dieselben.
var three_way: ThreeWay

var limit := 0.0
var limit_rise_at := INF
var target := &""
var target_at := 0.0
var served := &""
var arrived := false
var view := TvGuidance.new()
var held: Array[StringName] = []
## Haltepunkte der Sicherung und eines Signals als Weg des Fahrzeugs, INF ohne.
var hold_at := INF
var hold_reason := &""
var hold_id := &""
## Fahrzeug voraus als Weg des Fahrzeugs, INF ohne.
var gap_at := INF
var signal_hold_at := INF
## Signale an Kreuzungen, für die der Kurs angemeldet ist.
var asked: Array[StringName] = []
## Nächste Sicherung ohne Signal am Gleis: [Art, Weg des Fahrzeugs, frei]. Leer ohne.
var guard := []

## Nur KI: dwell, leave oder run, mit Zeit im Zustand und Standzeit.
var phase := &"dwell"
var dwell := 0.0
var still := 0.0


## Übernimmt einen Auftrag: Ziel, gewünschte Weichenlagen aus der Segmentfolge und die Halte.
func set_job(p_job: TvDuty, trip: TvTrip, switches: Array, track: TvTrackApi) -> void:
	job = p_job
	trip_id = p_job.trip_id
	serves.clear()
	if trip != null and trip.line != "":
		for i in range(p_job.call_index, trip.platform_ids.size()):
			serves[trip.platform_ids[i]] = true
	var follows := {}
	for i in p_job.route.size():
		follows.get_or_add(p_job.route[i], []).append(p_job.route[(i + 1) % p_job.route.size()])
	wanted.clear()
	for row: Dictionary in switches:
		if follows.get(track.segment_index(row.tip_segment), []).has(track.segment_index(row.segment_id)):
			wanted[StringName(row.id)] = StringName(row.side)


## Die Weichenlagen, mit denen die Vorschau rechnet: beim Spieler die echten, bei der KI die, die sie stellen wird.
func sides(signals: TvSignalApi) -> Dictionary[StringName, StringName]:
	var out := signals.switch_sides()
	if ai and not wanted.is_empty():
		out = out.duplicate()
		out.merge(wanted, true)
	return out


## Tempo, Halte und Weiche nach vorn.
func look(track: TvTrackApi, signals: TvSignalApi, now: TvVehicleState) -> void:
	var path_sides := sides(signals)
	var ahead := track.objects_ahead(now.front, SIGHT_M, path_sides)
	var out := TvGuidance.new()
	out.destination = job.destination if job else ""
	_speed(track, now, ahead, out)
	view = out
	_stops_ahead(now, ahead)
	for item in ahead:
		if item.kind == &"facing":
			out.switch_ahead = signals.switch_view(item.id)
			out.switch_ahead.distance_m = item.distance_m
			out.switch_ahead.wanted = wanted.get(item.id, &"")
			if three_way:
				three_way.merge(out.switch_ahead, signals, wanted)
			break


## Eine höhere Geschwindigkeit gilt erst, wenn das ganze Fahrzeug den langsameren Abschnitt verlassen hat.
func _speed(track: TvTrackApi, now: TvVehicleState, ahead: Array[TvTrackObject], out: TvGuidance) -> void:
	var here := track.speed_limit_kmh(now.front)
	if limit == 0.0 or here <= limit:
		limit = here
		limit_rise_at = INF
	elif limit_rise_at == INF:
		limit_rise_at = now.travelled_m + length_m
	elif now.travelled_m >= limit_rise_at:
		limit = here
		limit_rise_at = INF
	out.limit_kmh = limit
	# Von mehreren niedrigeren Geschwindigkeiten zählt die, für die am frühesten gebremst werden muss.
	var lowest := INF
	for item in ahead:
		if item.kind == &"speed" and item.value < limit:
			var now_at_most := sqrt((item.value / 3.6) ** 2 + 2.0 * PLAN_MPS2 * item.distance_m)
			if now_at_most < lowest:
				lowest = now_at_most
				out.next_limit_kmh = item.value
				out.next_limit_m = item.distance_m


func _stops_ahead(now: TvVehicleState, ahead: Array[TvTrackObject]) -> void:
	var next: TvTrackObject = null
	for item in ahead:
		if item.kind == &"stop" and (serves.is_empty() or serves.has(item.id)) and not (item.id == served and item.distance_m < STOP_EARLY_M + 3.0):
			next = item
			break
	var gap := target_at - now.travelled_m
	if target == &"" or gap > 0.5 or next != null and next.id == target:
		if next == null:
			target = &""
		else:
			target = next.id
			target_at = now.travelled_m + next.distance_m


## Halt-Ereignis in diesem Tick: arrival, departure, missed oder leer. Ergänzt die Vorschau.
func stops(now: TvVehicleState) -> Array:
	if target == &"":
		return []
	var gap := target_at - now.travelled_m
	var id := target
	if gap < -STOP_LATE_M - 5.0 and not arrived:
		served = target
		target = &""
		return [&"missed", id]
	view.stop_id = target
	view.stop_m = gap
	view.at_stop = gap <= STOP_EARLY_M and gap >= -STOP_LATE_M and now.speed_mps == 0.0
	if view.at_stop and (now.door_opening > 0.5 or single and now.doors_released) and not arrived:
		arrived = true
		return [&"arrival", id, gap]
	if arrived and absf(now.speed_mps) > 0.5:
		served = target
		target = &""
		arrived = false
		return [&"departure", id]
	return []


## Reserviert Weichen, Kreuzungen und Abschnitte vor dem Fahrzeug und merkt sich den ersten Haltepunkt.
## Wer am Halt steht (active false), reserviert nichts Neues.
func reserve(signals: TvSignalApi, now: TvVehicleState, active: bool) -> void:
	var path_sides := sides(signals)
	var distance := minf(now.speed_mps * now.speed_mps / (2.0 * RESERVE_MPS2) + RESERVE_MARGIN_M, LOOK_MAX_M) if active else 0.0
	# Ampeln erfahren früher von der Bahn als Weichen: per IBIS voraus, bei der Abfertigung auch vom Halt aus.
	var road_distance := maxf(distance, DISPATCH_M) if dispatch else distance
	var look := maxf(road_distance + length_m + GAP_M + 40.0, LOOK_MAX_M + 150.0 if radio and active else 0.0)
	var elements: Array[TvRouteElement] = []
	if road_distance > 0.0:
		elements = signals.elements_ahead(now.front, look, path_sides)
	var roads: Array[TvRouteElement] = []
	var ids := {}
	for item in elements:
		if item.kind == &"road":
			roads.append(item)
		else:
			ids[item.id] = true
	elements = elements.filter(func(item: TvRouteElement) -> bool: return item.kind != &"road")
	var gone: Array[StringName] = []
	for id in held:
		if not ids.has(id) and not roads.any(func(item: TvRouteElement) -> bool: return item.id == id):
			gone.append(id)
	_give_back(signals, gone)
	_reserve_rails(signals, now, elements, distance)
	_reserve_roads(signals, now, roads, road_distance)


func _give_back(signals: TvSignalApi, gone: Array[StringName]) -> void:
	if gone.is_empty():
		return
	signals.release(course, gone)
	for id in gone:
		held.erase(id)


func _reserve_rails(signals: TvSignalApi, now: TvVehicleState, elements: Array[TvRouteElement], distance: float) -> void:
	guard = []
	hold_at = INF
	hold_reason = &""
	hold_id = &""
	var i := 0
	while i < elements.size() and elements[i].from_m <= distance:
		var block: Array[TvRouteElement] = [elements[i]]
		var end := elements[i].to_m
		i += 1
		while i < elements.size() and elements[i].from_m <= end + length_m + GAP_M:
			end = maxf(end, elements[i].to_m)
			block.append(elements[i])
			i += 1
		var block_ids: Array[StringName] = []
		var entries := {}
		for item in block:
			block_ids.append(item.id)
			if item.kind == &"section":
				entries[item.id] = item.entry
		if not signals.reserve(course, block_ids, entries):
			var blocking := block[0]
			for item in block:
				if signals.holder(course, item.id) != &"":
					blocking = item
					break
			hold_at = now.travelled_m + maxf(block[0].from_m, 0.0)
			hold_reason = blocking.kind
			hold_id = blocking.id
			return
		for item in block:
			if not held.has(item.id):
				held.append(item.id)
			if item.kind == &"section" and item.from_m > 0.0 and guard.is_empty():
				guard = [&"section", now.travelled_m + item.from_m, true]
			# Die KI stellt Weichen gegen die Spitze nach ihrem Fahrweg und elektrische Weichen stumpf in ihre Lage.
			if ai and item.kind == &"switch" and item.side != &"":
				signals.request_switch(item.id, item.side, course)


## Übergänge mit Ampel: anmelden, sobald der Anhalteweg sie erreicht, aber nicht hinter dem nächsten Halt oder einem
## Haltepunkt. Übergänge derselben Steuerung gehören zusammen. Ohne Fahrt hält der Kurs davor, auch wenn dort kein Signal
## belegt ist. Das ist eine Hilfe des Spiels, deshalb bleibt hold_id leer und die Überwachung wertet es nicht.
func _reserve_roads(signals: TvSignalApi, now: TvVehicleState, roads: Array[TvRouteElement], distance: float) -> void:
	var last := &""
	var wanted_roads := {}
	var limit_at := minf(hold_at, _stop_ahead_at(now))
	priority = &""
	for item in roads:
		var at := now.travelled_m + item.from_m
		if distance <= 0.0:
			break
		var early := item.from_m > distance and item.entry != last
		var announced := early and radio and not dispatch and item.from_m <= item.announce_m and at < limit_at
		if item.from_m > 0.0 and (at >= limit_at or early and not announced):
			# Hinter dem nächsten Halt: noch keine Anmeldung, aber wer durchfährt, soll rechtzeitig bremsen.
			if at >= limit_at and item.from_m <= distance and at < hold_at:
				if not item.signalled and guard.is_empty():
					guard = [&"road", at, false]
				hold_at = at
				hold_reason = &"road"
				hold_id = &""
			break
		last = item.entry
		wanted_roads[item.id] = true
		if not held.has(item.id):
			held.append(item.id)
		var open := signals.reserve(course, [item.id] as Array[StringName], {})
		if priority != &"stored":
			priority = &"open" if open else &"stored"
		# Voranmeldung: noch kein Haltepunkt, der Anhalteweg reicht noch nicht bis dorthin.
		if item.from_m < -0.5 or announced:
			continue
		if not item.signalled and (guard.is_empty() or guard[1] > at):
			guard = [&"road", at, open]
		if not open and at < hold_at:
			hold_at = maxf(at, now.travelled_m)
			hold_reason = &"road"
			hold_id = &""
	var gone: Array[StringName] = []
	for item in roads:
		if held.has(item.id) and not wanted_roads.has(item.id):
			gone.append(item.id)
	_give_back(signals, gone)


## Signale voraus: Anmeldung an Kreuzungen und Haltepunkt vor einem Halt zeigenden Signal.
func read_signals(signals: TvSignalApi, now: TvVehicleState, waiting_at_stop: bool, track: TvTrackApi = null) -> void:
	view.priority = priority
	signal_hold_at = INF
	view.signal_ahead = null
	view.insulator_m = -1.0
	var asks: Array[StringName] = []
	# Hinter dem nächsten Halt oder einem Haltepunkt braucht der Kurs noch keine Fahrt.
	var limit_at := minf(hold_at, _stop_ahead_at(now)) + 0.5
	for item in signals.ahead(now.front, LOOK_MAX_M):
		if item.effects.has("section_insulator") and view.insulator_m < 0.0:
			view.insulator_m = item.distance_m
		var relevant := false
		for effect in item.effects:
			relevant = relevant or effect == "stop" or effect == "expect_stop" or effect.begins_with("proceed")
		if not relevant or signal_hold_at < INF:
			continue
		if view.signal_ahead == null:
			view.signal_ahead = item
		var reach := DISPATCH_M if waiting_at_stop else LOOK_MAX_M if radio else REQUEST_M
		if (not waiting_at_stop or dispatch) and item.distance_m < reach and now.travelled_m + item.distance_m < limit_at and (item.controller_kind == &"road_intersection" or item.controller_kind == &"level_crossing"):
			signals.request_signal(item.signal_id, course, _turn(track, signals, now, item.distance_m), waiting_at_stop and now.doors_open)
			asks.append(item.signal_id)
		# "Halt erwarten": anhalten nur, wenn es noch ohne Gefahrbremsung geht.
		if item.effects.has("stop") or item.effects.has("expect_stop") and item.distance_m > now.speed_mps * now.speed_mps / 2.0:
			signal_hold_at = now.travelled_m + maxf(item.distance_m - 1.0, 0.0)
	var gone: Array[StringName] = []
	for id in asked:
		if not asks.has(id):
			gone.append(id)
	if not gone.is_empty():
		signals.release(course, gone)
	asked = asks


## Wohin der Kurs hinter einem Signal in distance_m fährt: left, right oder straight.
func _turn(track: TvTrackApi, signals: TvSignalApi, now: TvVehicleState, distance_m: float) -> StringName:
	if track == null:
		return &""
	var path_sides := sides(signals)
	var headings: Array[float] = []
	for at_m: float in [distance_m, distance_m + TURN_M]:
		var at := track.advance(now.front, at_m, path_sides)
		var row := track.sample(PackedFloat64Array([at.segment, at.offset_m]))
		headings.append(row[3] + (0.0 if at.facing_forward else 180.0))
	var change := wrapf(headings[1] - headings[0], -180.0, 180.0)
	return &"right" if change > TURN_DEG else &"left" if change < -TURN_DEG else &"straight"


## Weg bis zum Halt, der noch bevorsteht, sonst INF. Wer von Hand etwas zu weit gerollt ist, hat ihn hinter sich und muss
## sich vor der Kreuzung trotzdem anmelden können. Die KI hält genau, sie steht innerhalb der Toleranz noch am Halt.
func _stop_ahead_at(now: TvVehicleState) -> float:
	if dispatch and arrived:
		return INF
	if target == &"" or arrived or target_at - now.travelled_m < (-STOP_LATE_M if ai else -0.3):
		return INF
	return target_at


## Abstand zum nächsten Haltepunkt, INF ohne.
func hold_distance(now: TvVehicleState) -> float:
	return minf(hold_at, signal_hold_at) - now.travelled_m if minf(hold_at, signal_hold_at) < INF else INF


func save() -> Dictionary:
	return {"ai": ai, "parked": parked, "handle": handle, "on_board": on_board, "last": last_stop, "trip": trip_id, "exchange": exchange, "alighting": alighting, "limit": limit,
		"rise": limit_rise_at if limit_rise_at < INF else -1.0, "target": target, "at": target_at, "served": served, "arrived": arrived,
		"held": held.duplicate(), "asked": asked.duplicate(), "phase": phase, "dwell": dwell, "still": still, "length": length_m, "capacity": capacity, "doors": doors_per_s, "single": single, "central": central, "widths": Array(widths), "broken": broken_until, "clearing": clearing,
		"hold": hold_at if hold_at < INF else -1.0, "reason": hold_reason, "element": hold_id, "signal": signal_hold_at if signal_hold_at < INF else -1.0, "gap": gap_at if gap_at < INF else -1.0}


func restore(state: Dictionary) -> void:
	ai = state.ai
	parked = state.get("parked", false)
	handle = int(state.handle)
	on_board = int(state.on_board)
	last_stop = state.last
	trip_id = StringName(state.trip)
	exchange = state.exchange
	alighting = int(state.alighting)
	limit = state.limit
	limit_rise_at = state.rise if state.rise >= 0.0 else INF
	target = StringName(state.target)
	target_at = state.at
	served = StringName(state.served)
	arrived = state.arrived
	held.clear()
	for id: String in state.held:
		held.append(StringName(id))
	asked.clear()
	for id: String in state.get("asked", []):
		asked.append(StringName(id))
	phase = StringName(state.phase)
	dwell = state.dwell
	still = state.still
	length_m = state.length
	capacity = int(state.capacity)
	doors_per_s = state.doors
	single = state.get("single", false)
	widths = PackedFloat64Array(state.get("widths", []))
	central = state.get("central", false)
	broken_until = state.get("broken", -1.0)
	clearing = state.get("clearing", false)
	hold_at = state.hold if state.hold >= 0.0 else INF
	hold_reason = StringName(state.reason)
	hold_id = StringName(state.element)
	signal_hold_at = state.signal if state.signal >= 0.0 else INF
	gap_at = state.gap if state.gap >= 0.0 else INF
