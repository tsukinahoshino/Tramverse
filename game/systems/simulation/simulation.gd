extends TvSimulationApi
## Uhr, Tick-Reihenfolge, Kurse, Verkehr und Überwachung.
##
## Der übernommene Kurs und, wenn eingeschaltet, die übrigen Kurse des Betriebstags fahren auf denselben Regeln:
## Vorschau, Reservierung von Weichen und Abschnitten, Halt an Signalen und Abstand zum Fahrzeug voraus.

const Run := preload("res://systems/simulation/run.gd")
const ThreeWay := preload("res://systems/simulation/three_way.gd")
const Driver := preload("res://systems/simulation/driver.gd")
const Passengers := preload("res://systems/simulation/passengers.gd")
const Road := preload("res://systems/simulation/road_traffic.gd")
const Collisions := preload("res://systems/simulation/collisions.gd")
const Supervision := preload("res://systems/simulation/supervision.gd")

## So weit vorher nimmt eine Weiche eine Anforderung an, so weit vorher stellt die Automatik.
const REQUEST_M := 150.0
const AUTO_M := 70.0
## KI-Bahnen erscheinen so lange vor ihrer Abfahrt am ersten Halt, höchstens so viele zugleich.
const SPAWN_BEFORE_S := 60
const MAX_AI := 8
const LEAVE_M := 2500.0              # weiter weg darf eine KI-Bahn einer näheren Platz machen …
const LEAVE_GAIN_M := 1000.0         # … wenn sie so viel weiter weg ist
const ARRIVE_M := 300.0              # näher taucht dabei keine auf
## Bleibt der Wagen länger am Endhalt stehen, räumt er ihn (Abstellen ist eine Annahme).
const LAYOVER_S := 300
## Steht eine KI so lange fest und weit weg, wird sie entfernt, damit sich nichts verklemmt.
const STUCK_S := 180.0
## So lange dauert das Anlegen der Rampe. Spielregel.
const RAMP_S := 18.0
## Leitstelle: bis Hilfe da ist und alles geräumt hat. Spielregel, in Wirklichkeit dauert das viel länger.
const HELP_S := 50.0
## Unfälle werden nur so nah am Mittelpunkt gerechnet. Danach steht eine KI-Bahn so lange, bis die Stelle geräumt ist; beim Spieler
## räumt die Leitstelle auf Anruf, sonst erst spät von selbst.
const CRASH_M := 350.0
const CLEAR_AFTER_S := 100.0
const CLEAR_LATE_S := 420.0
## Schaden und Ruck zählen wie beim Stoß zweier gleich schwerer Bahnen: Dort ist der Aufprall doppelt so groß wie die Tempoänderung.
const STIFF := 2.0
## Ab diesem Schaden fährt der Wagen nicht weiter.
const WRECK_DAMAGE := 0.6
## So weit offen bleibt eine klemmende Tür, wie in systems/vehicles/doors.gd.
const JAM_AT := 0.45
## Ab diesem Abstand zum Mittelpunkt werden Bahnen vereinfacht.
const FAR_M := 400.0
## Wetter -> [Schienenzustand, Sichtweite in m]. Nasse Schienen bei Nebel und ebenso glatte bei Frost sind eine Annahme.
const WEATHER: Dictionary = {&"clear": [&"dry", 2000.0], &"frost": [&"rain", 1500.0], &"cloudy": [&"dry", 2000.0], &"rain": [&"rain", 500.0], &"snow": [&"snow", 300.0], &"fog": [&"rain", 80.0]}

var _city: TvCityPackage
var _track: TvTrackApi
var _signals: TvSignalApi
var _vehicles: TvVehicleApi
var _timetable: TvTimetableApi
var _runs: Dictionary[StringName, Run] = {}
var _date := ""
var _second := 0.0
var _tick := 0
var _player_course := &""
var _command := TvDriveCommand.new()
var _weather := &"clear"
var _rail := &"dry"
var _load := 0.0
var _auto := false
var _radio := true
var _platforms := {}
var _switch_rows: Array = []
var _three_way := ThreeWay.new()
var _trams := false
var _passengers := Passengers.new()
var _road := Road.new()
var _supervision := Supervision.new()
## Fahrten, die die KI nicht mehr einsetzt.
var _finished := {}
var _focus := Vector2(INF, INF)
var _last_request := &""
var _doors_close_seen := false
var _at_end := false
var _wrecked := false
var _rules := TvOperationRules.new()
var _cancelled := {}
var _hazards := 0.0
var _rng := RandomNumberGenerator.new()
## Störungen, von deren Wirkung der Spieler schon weiß.
var _known_faults := {}
var _deadman := &""
var _help_s := -1.0
var _road_hit := -1000
var _departures: Dictionary[StringName, Array] = {}
## Fahrgastwagen für Kurse ohne Fahrzeugangabe, jede Bauart so oft, wie sie Wagen hat. Arbeitswagen fährt nur, wer sie wählt.
var _fleet: Array[StringName] = []
## Zahl der Wagen je Bauart, soweit ihre Nummern bekannt sind.
var _numbered: Dictionary[StringName, int] = {}
var _report := {}
var _coupler := TvCouplerSettings.load_or_default()
const PARKED := "abgestellt-"


func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi, vehicles: TvVehicleApi, timetable: TvTimetableApi) -> Error:
	_city = city
	_fleet.clear()
	_numbered.clear()
	for id in city.vehicle_ids():
		var profile := city.vehicle(id)
		if not profile.has("work") and profile.get("operation", {}).get("assignment") != "special":
			var cars: int = profile.get("operation", {}).get("fleet_numbers", {}).get("value", []).size()
			if cars > 0:
				_numbered[StringName(id)] = cars
			for i in maxi(cars, 1):
				_fleet.append(StringName(id))
	_track = track
	_signals = signals
	_vehicles = vehicles
	_timetable = timetable
	for row in city.rows("SELECT p.id, s.name, p.stop_segment, p.stop_at_m, p.travel FROM platform p JOIN stop s ON s.id = p.stop_id ORDER BY p.id"):
		_platforms[StringName(row.id)] = row
	_switch_rows = city.rows("SELECT w.id, w.tip_segment, b.side, b.segment_id FROM switch w JOIN switch_branch b ON b.switch_id = w.id ORDER BY w.id, b.side")
	_three_way.setup(_switch_rows, track)
	_road.setup(city, track)
	_signals.switch_trailed.connect(_on_trailed)
	return OK


func start(service_date: String, service_second: int) -> Error:
	_date = service_date
	_second = service_second
	_tick = 0
	for run: Run in _runs.values():
		_vehicles.despawn(run.handle)
	_runs.clear()
	_finished.clear()
	_cancelled.clear()
	_known_faults.clear()
	_help_s = -1.0
	_rng.seed = hash(service_date) + service_second
	_report = {}
	_wrecked = false
	release_control()
	_signals.reset(service_second)
	var courses := _timetable.open_day(service_date)
	_passengers.reset(_platforms.keys(), _second, service_date)
	_road.reset(service_date, _second, _centre())
	if courses.is_empty():
		return ERR_DOES_NOT_EXIST
	_schedule()
	_write_departures()
	return OK


func tick() -> void:
	_tick += 1
	_second += TICK_S
	if _trams and _tick % 60 == 0:
		_schedule()
	var slot := _tick % 6
	var index := 0
	for run: Run in _runs.values():
		if run.parked:
			continue
		var now := _vehicles.state(run.handle)
		var player := run.course == _player_course
		if index % 6 == slot:
			run.radio = run.course != _player_course or _radio
			run.reserve(_signals, now, not _waits(run, now))
			run.gap_at = now.travelled_m + _gap(run, now)
			if run.ai and _road.enabled:
				run.gap_at = minf(run.gap_at, now.travelled_m + _road_gap(run, now))
			if not player:
				run.look(_track, _signals, now)
				run.read_signals(_signals, now, _waits(run, now), _track)
		index += 1
		if player:
			_request_switches(run)
			_vehicles.set_command(run.handle, _command)
		else:
			var wet := _weather == &"rain" or _weather == &"snow"
			var command := Driver.command(run, now, _second, run.gap_at - now.travelled_m, WEATHER[_weather][1], wet, TICK_S)
			command.deicing = now.wire_frozen
			_vehicles.set_command(run.handle, command)
	_signals.tick(TICK_S)
	_vehicles.tick(TICK_S)
	_touch_couplers()
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		_signals.report_vehicle(run.course, now.front, now.occupied)
	for run: Run in _runs.values():
		if not run.parked:
			_operate(run, _vehicles.state(run.handle))
	if slot == 0:
		_passengers.tick(TICK_S * 6.0, _second)
		_tiers()
	if _tick % 600 == 0:
		_write_departures()
	if _road.enabled and _tick % 30 == 10:
		_watch_road()
	if _tick % 60 == 15 and _hazards > 0.0:
		_break_down()
	_crashes()
	_road.tick(TICK_S, _second, _centre(), _signals.road_states(), _tram_view())
	_retire()


## Steht der Kurs am Halt und fertigt ab? Dann reserviert er noch nichts.
func _waits(run: Run, now: TvVehicleState) -> bool:
	if run.ai:
		return run.phase == &"dwell"
	return run.arrived and now.doors_open


## Vorschau, Halte, Fahrgastwechsel und beim Spieler die Überwachung.
func _operate(run: Run, now: TvVehicleState) -> void:
	var player := run.course == _player_course
	if player:
		run.look(_track, _signals, now)
	var event := run.stops(now)
	if run.view.stop_id != &"":
		run.view.stop_name = _platforms[run.view.stop_id].name
	if not event.is_empty():
		_stop_event(run, event, player)
	# Abfahrtsignal: zur Planzeit, ohne Fahrplan sobald die Türen zu sind.
	run.dispatch = false
	if run.arrived and now.speed_mps == 0.0:
		var planned := run.job.departure_s if run.job else -1
		if planned >= 0 and _second >= planned or planned < 0 and not now.doors_open:
			_signals.report_departure(run.target, run.course)
			run.dispatch = run.radio
	_board(run, now)
	if player:
		run.read_signals(_signals, now, _waits(run, now), _track)
		_fill(run, now)


func _stop_event(run: Run, event: Array, player: bool) -> void:
	var id: StringName = event[1]
	var name: String = _platforms[id].name
	var second := floori(_second)
	var departure_s := run.job.departure_s if run.job else -1
	match event[0]:
		&"arrival":
			run.last_stop = run.job != null and run.job.final and run.job.next_platform_id == id
			_timetable.report_call(run.course, id, second, false)
			if player:
				_supervision.arrival(event[2], _timetable.delay_s(run.course))
				message.emit(&"stop_arrival", {"name": name, "offset_m": event[2]})
		&"departure":
			_timetable.report_call(run.course, id, second, true)
			_passengers.close(run)
			if player:
				if run.ramp == 1:
					run.ramp = 0
					_emit(_supervision.note(&"ramp", true))
				_emit(_supervision.departure(departure_s, _second))
				message.emit(&"stop_departure", {"name": name})
		&"missed":
			_timetable.report_call(run.course, id, second, true)
			_passengers.close(run)
			if player:
				message.emit(&"stop_missed", {"name": name})
				_emit(_supervision.stop_missed())
	_refresh_job(run)


## Nach einem Halt kann die nächste Fahrt beginnen oder der Kurs zu Ende sein.
func _refresh_job(run: Run) -> void:
	var job := _timetable.duty(run.course, floori(_second))
	var before := run.trip_id
	var trip := _timetable.trip(job.trip_id) if job else null
	if job != null:
		run.set_job(job, trip, _switch_rows, _track)
	else:
		run.job = null
	if job != null and job.trip_id == before:
		return
	# Die Fahrt ist zu Ende.
	var old := _timetable.trip(before)
	if old == null or old.line == "":
		return
	_finished[before] = true
	if run.course == _player_course:
		_report = _supervision.report()
		message.emit(&"trip_end", {"report": _report})
		if trip != null:
			_supervision.reset(trip.line, trip.destination)


func _emit(events: Array) -> void:
	for event: Array in events:
		message.emit(event[0], {"code": event[1]})


func _board(run: Run, now: TvVehicleState) -> void:
	if run.ramp == 2:
		run.ramp_s -= TICK_S
		_vehicles.request_door(run.handle, _ramp_door(run))
		if run.ramp_s <= 0.0:
			run.ramp = 0
			run.on_board += int(run.on_board < run.capacity)
			message.emit(&"ramp", {"code": &"done"})
	# Bei der Türprobe und ohne Fahrgäste drückt niemand. Dann gelten alle Taster als gedrückt.
	if run.single and now.doors_released and (_rules.standing_test or _passengers.level <= 0.0):
		for i in run.widths.size():
			_vehicles.request_door(run.handle, i)
	if _passengers.level <= 0.0 and not run.clearing:
		run.boarding = false
		return
	if run.single:
		_board_singly(run, now)
		return
	if now.door_opening > 0.5 and run.target != &"" and run.arrived:
		var before := run.on_board
		# Am letzten Halt steigen alle aus. Einsteigen kann, wer mit der nächsten Fahrt weiterfährt.
		_passengers.exchange(run, run.target, run.last_stop, run.job != null, TICK_S)
		if run.on_board != before and run.capacity > 0:
			_vehicles.set_load(run.handle, float(run.on_board) / run.capacity)
	elif not now.doors_released:
		run.boarding = false


## Einzeltüren: Wer wechseln will, drückt den Taster und hält die Lichtschranke besetzt. Es passt nur hindurch, was offen ist.
func _board_singly(run: Run, now: TvVehicleState) -> void:
	if not (run.arrived or run.clearing) or not now.doors_released and now.door_opening <= 0.3:
		run.boarding = false
		return
	var was := run.ramp
	_passengers.prepare(run, run.last_stop or run.clearing)
	if run.ramp == 1 and was == 0:
		message.emit(&"ramp", {"code": &"asked"})
	var may_board := run.job != null and now.doors_released and not run.clearing
	var wanting := run.alighting + (mini(_passengers.count(run.target), run.capacity - run.on_board) if may_board else 0)
	var open := 0.0
	var all := 0.0
	var used := 0
	for i: int in run.order:
		all += run.widths[i]
		if i < now.doors.size() and now.doors[i] > 0.8:
			open += run.widths[i]
		if used < ceili(wanting / 4.0) and not _shut_out(now, i):
			_vehicles.request_door(run.handle, i)
			used += 1
	var before := run.on_board
	_passengers.exchange(run, run.target, run.last_stop or run.clearing, may_board, TICK_S, open / maxf(all, 0.1))
	if run.on_board != before and run.capacity > 0:
		_vehicles.set_load(run.handle, float(run.on_board) / run.capacity)
	if run.clearing and run.on_board == 0:
		run.clearing = false
		message.emit(&"cleared", {})


static func _shut_out(now: TvVehicleState, door: int) -> bool:
	return now.faults.any(func(f: TvFault) -> bool: return f.bypassed and f.part == door and TvFault.CATALOG[f.id].place == &"doors")


## Tür für die Rampe: die zweite, weil vorn meist der Fahrerstand im Weg ist.
static func _ramp_door(run: Run) -> int:
	return mini(1, run.widths.size() - 1)


## Meldet, sobald eine Störung zu spüren ist.
func _notice_faults(run: Run, now: TvVehicleState) -> void:
	for fault in now.faults:
		if fault.bypassed or _known_faults.has(fault.id):
			continue
		var felt := false
		match fault.id:
			&"door-jam":
				felt = fault.part < now.doors.size() and is_equal_approx(now.doors[fault.part], JAM_AT)
			&"door-sensor":
				felt = fault.part < now.doors.size() and not now.doors_released and now.doors[fault.part] > 0.5
			&"sand-empty":
				felt = _command.sanding
			&"headlight-out":
				felt = false       # nur von außen zu sehen
			&"indicator-out":
				felt = _command.indicator_left and fault.part == 0 or _command.indicator_right and fault.part == 1
			&"bell-out":
				felt = _command.bell
			&"wiper-out":
				felt = _command.wiper
			&"battery-weak":
				felt = now.battery_v > 0.0 and now.battery_v < 19.0
			&"motor-out":
				felt = _command.drive > 0.7 and now.speed_mps > 4.0
			&"brake-weak":
				felt = now.emergency_brake and now.speed_mps > 2.0
			&"flat-wheel":
				felt = now.speed_mps > 5.0
			&"pantograph-worn":
				felt = now.line_voltage_v == 0.0 and _command.pantograph and now.speed_mps > 3.0
			&"converter-out":
				felt = _command.battery and _command.cab_key and _command.pantograph
		if felt:
			_known_faults[fault.id] = true
			message.emit(&"fault", {"id": fault.id, "part": fault.part})


## KI-Bahnen bleiben selten für ein paar Minuten liegen.
func _break_down() -> void:
	for run: Run in _runs.values():
		if run.ai and run.broken_until < _second and _rng.randf() < 0.0006 * _hazards:
			run.broken_until = _second + _rng.randf_range(60.0, 240.0)


## Nächste Abfahrten je Bahnsteig für die Anzeigetafeln.
func _write_departures() -> void:
	var out: Dictionary[StringName, Array] = {}
	for trip in _timetable.trips():
		var run: Run = _runs.get(trip.course_id)
		var running := run != null and run.trip_id == trip.trip_id
		var delay := _timetable.delay_s(trip.course_id) if running else 0
		if trip.end_s < _second - 1800 or trip.start_s > _second + 5400:
			continue
		for i in trip.platform_ids.size() - 1:
			if trip.departures[i] + maxi(delay, 0) < _second or trip.departures[i] > _second + 5400 or running and run.job != null and run.job.call_index > i:
				continue
			out.get_or_add(trip.platform_ids[i], []).append([trip.line, trip.destination, trip.departures[i], delay, _cancelled.has(trip.trip_id)])
	for id in out:
		out[id].sort_custom(func(a: Array, b: Array) -> bool: return a[2] < b[2])
		out[id] = out[id].slice(0, 4)
	_departures = out


## Fahrplan und Sicherung in die Vorschau des Spielers eintragen und die Fahrt überwachen.
func _fill(run: Run, now: TvVehicleState) -> void:
	var view := run.view
	var job := run.job
	view.destination = job.destination if job else ""
	view.trip_id = run.trip_id
	var trip := _timetable.trip(run.trip_id)
	view.line = trip.line if trip else ""
	view.call_index = job.call_index if job else 0
	view.arrival_s = job.arrival_s if job else -1
	view.departure_s = job.departure_s if job else -1
	view.delay_s = _timetable.delay_s(run.course)
	if view.at_stop and job != null and job.next_platform_id == run.target and view.departure_s >= 0:
		view.delay_s = maxi(0, floori(_second) - view.departure_s)
	view.on_board = run.on_board
	view.capacity = run.capacity
	view.waiting = _passengers.count(view.stop_id)
	view.boarding = run.boarding
	_offer(run, now)
	var hold := run.hold_distance(now)
	var gap := run.gap_at - now.travelled_m
	if gap < hold and gap < Run.LOOK_MAX_M:
		view.hold_m = gap
		view.hold_reason = &"vehicle"
	elif hold < INF:
		view.hold_m = hold
		view.hold_reason = &"signal" if run.signal_hold_at < run.hold_at else run.hold_reason
	view.guard_kind = &""
	if not run.guard.is_empty() and run.guard[1] >= now.travelled_m - 0.5:
		view.guard_kind = run.guard[0]
		view.guard_m = maxf(run.guard[1] - now.travelled_m, 0.0)
		view.guard_open = run.guard[2]
	_emit(_supervision.check(run, now, _signals, gap, _second, TICK_S))
	_notice_faults(run, now)
	if _help_s >= 0.0:
		_help(run, now)
	var deadman := &"brake" if now.deadman_braking else &"release" if now.deadman_warning else &""
	if deadman != _deadman:
		_deadman = deadman
		if deadman != &"":
			message.emit(&"deadman", {"code": deadman})
	if now.impact_mps > 0.3 and _tick - _road_hit > 60:
		message.emit(&"impact", {"speed_mps": now.impact_mps})
	if now.derailed and now.speed_mps == 0.0 and not _wrecked:
		_wrecked = true
		_report = _supervision.report()
		message.emit(&"derailed", {"report": _report})
	var blocked := _track_end(run, now)
	if blocked and not _at_end:
		message.emit(&"track_end", {})
	_at_end = blocked


func _track_end(run: Run, now: TvVehicleState) -> bool:
	if absf(now.speed_mps) > 0.0:
		return false
	var ahead := _track.objects_ahead(now.front, 1.0, _signals.switch_sides())
	return ahead.any(func(item: TvTrackObject) -> bool: return item.kind == &"end" and item.distance_m < 0.01)


## Freier Weg vor der Spitze bis zum nächsten anderen Fahrzeug, INF ohne.
func _gap(run: Run, now: TvVehicleState) -> float:
	if _runs.size() < 2:
		return INF
	var others: Array[PackedFloat64Array] = []
	for other: Run in _runs.values():
		if other != run:
			others.append(_vehicles.state(other.handle).occupied)
	var sides := run.sides(_signals)
	var at := now.front
	var passed := 0.0
	var best := INF
	while passed <= Run.LOOK_MAX_M and best == INF:
		var forward := at.facing_forward
		for spans in others:
			for i in range(0, spans.size(), 3):
				if int(spans[i]) != at.segment:
					continue
				if forward and spans[i + 2] >= at.offset_m:
					best = minf(best, passed + maxf(spans[i + 1] - at.offset_m, 0.0))
				elif not forward and spans[i + 1] <= at.offset_m:
					best = minf(best, passed + maxf(at.offset_m - spans[i + 2], 0.0))
		var room := _track.segment_length_m(at.segment) - at.offset_m if forward else at.offset_m
		var next := _track.advance(at, room + 1e-6, sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	return best


## Freier Weg einer KI-Bahn bis zu Autos auf dem Gleis, Unfällen oder Übergängen mit Blaulicht. Was zu dicht liegt, um noch zu halten, zählt nicht.
func _road_gap(run: Run, now: TvVehicleState) -> float:
	var spans := _road.blocked()
	if spans.is_empty():
		return INF
	var sides := run.sides(_signals)
	var at := now.front
	var passed := 0.0
	var need := now.speed_mps * now.speed_mps / 2.4
	while passed <= 120.0:
		var forward := at.facing_forward
		var best := INF
		for part in spans:
			for i in range(0, part.size(), 3):
				if int(part[i]) == at.segment:
					var gap := part[i + 1] - at.offset_m if forward else at.offset_m - part[i + 2]
					if gap > 0.0 and passed + gap >= need:
						best = minf(best, passed + gap)
		if best < INF:
			return best
		var room := _track.segment_length_m(at.segment) - at.offset_m if forward else at.offset_m
		var next := _track.advance(at, room + 1e-6, sides)
		if next.segment == at.segment:
			break
		passed += room
		at = next
	return INF


## Stöße mit Straßenfahrzeugen und zwischen Bahnen auf kreuzenden Gleisen.
func _crashes() -> void:
	var near: Array = []       # [Kurs, Zustand, Stücke, Ort der Spitze]
	var centre := _centre()
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		var tip := _position(now.front)
		if tip.distance_to(centre) < CRASH_M:
			near.append([run, now, [], tip])
	for agent in _road.agents if _road.enabled else []:
		if agent.wreck != null:
			Collisions.slide(agent.wreck, TICK_S)
	for i in near.size():
		var run: Run = near[i][0]
		var now: TvVehicleState = near[i][1]
		var reach: float = run.length_m + 12.0
		if _road.enabled:
			for agent in _road.agents:
				var place := _road.place_of(agent)
				if place[0].distance_to(near[i][3]) < reach:
					_touch_road(near[i], agent, place)
		for k in range(i + 1, near.size()):
			if near[k][3].distance_to(near[i][3]) < reach + near[k][0].length_m and (absf(now.speed_mps) > 0.05 or absf(near[k][1].speed_mps) > 0.05):
				_touch_tram(near[i], near[k])


func _pieces(entry: Array) -> Array:
	if entry[2].is_empty():
		entry[2] = Collisions.pieces(_track, entry[1].occupied, entry[1].front)
	return entry[2]


func _touch_road(entry: Array, agent: Road.Agent, place: Array) -> void:
	var run: Run = entry[0]
	var now: TvVehicleState = entry[1]
	var half_long: float = Road.LENGTH[agent.kind] / 2.0
	var half_broad: float = Road.WIDTH[agent.kind] / 2.0
	var best: Array = []
	for piece: Collisions.Piece in _pieces(entry):
		if absf(piece.height - place[1]) > Road.LEVEL_M:
			continue
		var found := Collisions.touch(piece, Collisions.HALF_TRAM_M, place[0], place[2], half_long, half_broad)
		if not found.is_empty() and (best.is_empty() or found[1] > best[1]):
			best = [found[0], found[1], piece]
	if best.is_empty():
		return
	if agent.kind == Road.PEDESTRIAN:
		# Gezeigt wird nichts: Das Bild blendet ab, die Fahrt endet.
		if absf(now.speed_mps) > 1.5 and best[0].dot(best[2].along) * now.speed_mps > 0.5:
			_road.agents.erase(agent)
			if run.course == _player_course:
				_emit(_supervision.note(&"person", true))
				_report = _supervision.report()
				message.emit(&"person", {"report": _report})
		return
	var fresh: bool = agent.wreck == null
	var wreck: Collisions.Wreck = agent.wreck
	if fresh:
		wreck = Collisions.Wreck.new()
		wreck.position = place[0]
		wreck.height = place[1]
		wreck.heading = atan2(place[2].x, place[2].y)
		wreck.velocity = place[2] * agent.speed
	var result := Collisions.hit(wreck, Road.MASS[agent.kind], half_long, half_broad, best[2], best[0], now.speed_mps, now.mass_kg)
	if fresh and result[1] < 0.3:
		return                 # nur nebeneinander, kein Stoß
	agent.wreck = wreck
	wreck.position += best[0] * best[1] * 0.8
	if result[1] > 0.0:
		if run.course == _player_course:
			_road_hit = _tick
		_vehicles.strike(run.handle, result[0], absf(result[0]) * STIFF)
	if not fresh:
		return
	if run.course == _player_course:
		_road_hit = _tick
		_emit(_supervision.note(&"traffic", true))
		message.emit(&"crash", {"code": &"bus" if agent.kind == Road.BUS else &"truck" if agent.kind in [Road.TRUCK, Road.FIRE] else &"car", "speed_mps": result[1]})
	else:
		run.broken_until = maxf(run.broken_until, _second + CLEAR_AFTER_S)
	_road.call_out(Road.POLICE, wreck.position)
	if result[1] > 4.0:
		_road.call_out(Road.AMBULANCE, wreck.position)


func _touch_tram(one: Array, two: Array) -> void:
	for a: Collisions.Piece in _pieces(one):
		for b: Collisions.Piece in _pieces(two):
			if a.middle.distance_squared_to(b.middle) > 36.0 or absf(a.along.dot(b.along)) > 0.995:
				continue           # Hintereinander und auf Nachbargleisen rechnet rail_vehicles.gd oder gar nichts
			var found := Collisions.touch(a, Collisions.HALF_CLASH_M, b.middle, b.along, b.half, Collisions.HALF_CLASH_M)
			if found.is_empty() or _same_track(one[1].occupied, two[1].occupied):
				continue
			var result := Collisions.clash(a, one[1].speed_mps, one[1].mass_kg, b, two[1].speed_mps, two[1].mass_kg, found[0])
			if result.is_empty():
				continue
			_vehicles.strike(one[0].handle, result[0], result[2])
			_vehicles.strike(two[0].handle, result[1], result[2])
			for entry: Array in [one, two]:
				if entry[0].course == _player_course:
					if result[2] > 0.5:
						message.emit(&"crash", {"code": &"tram", "speed_mps": result[2]})
				else:
					entry[0].broken_until = maxf(entry[0].broken_until, _second + CLEAR_AFTER_S)
			return


func _same_track(a: PackedFloat64Array, b: PackedFloat64Array) -> bool:
	for i in range(0, a.size(), 3):
		for k in range(0, b.size(), 3):
			if a[i] == b[k]:
				return true
	return false


## Einsatzfahrzeuge beim Spieler ansagen und werten, ob er sie aufhält. Alte Unfallstellen räumt jemand von selbst.
func _watch_road() -> void:
	var player: Run = _runs.get(_player_course)
	for agent in _road.agents.duplicate():
		if agent.wreck != null and agent.wreck.age_s > (CLEAR_AFTER_S if player == null or agent.wreck.position.distance_to(_centre()) > 150.0 else CLEAR_LATE_S):
			_road.clear_scene(agent.wreck.position, 30.0)
			return
		if player == null or not agent.urgent or agent.on_scene:
			continue
		var now := _vehicles.state(player.handle)
		var away: float = _road.place_of(agent)[0].distance_to(_position(now.front))
		if agent.told == 0 and away < 130.0:
			agent.told = 1
			message.emit(&"siren", {})
		elif agent.told == 1 and agent.held_s > 3.0 and away < 60.0 and absf(now.speed_mps) > 1.0:
			agent.told = 2
			_emit(_supervision.note(&"siren", true))


func _platform_at(platform_id: StringName) -> Array:
	var platform: Dictionary = _platforms[platform_id]
	var segment := _track.segment_index(platform.stop_segment)
	var row := _track.sample(PackedFloat64Array([segment, platform.stop_at_m]))
	var azimuth: float = row[3] + (180.0 if platform.travel == "backward" else 0.0)
	var heading := Vector2.ZERO if platform.travel == "both" else Vector2(sin(deg_to_rad(azimuth)), cos(deg_to_rad(azimuth)))
	return [Vector2(row[0], row[1]), heading]


func _position(front: TvTrackPosition) -> Vector2:
	var row := _track.sample(PackedFloat64Array([front.segment, front.offset_m]))
	return Vector2(row[0], row[1])


## Ist am Bahnsteig Platz für ein weiteres Fahrzeug?
func _free(platform_id: StringName) -> bool:
	return _blocking(platform_id).is_empty()


func _blocking(platform_id: StringName) -> Array[Run]:
	var at := _platform_at(platform_id)
	var out: Array[Run] = []
	for run: Run in _runs.values():
		var front := _vehicles.state(run.handle).front
		var row := _track.sample(PackedFloat64Array([front.segment, front.offset_m]))
		var azimuth: float = row[3] + (0.0 if front.facing_forward else 180.0)
		var heading := Vector2(sin(deg_to_rad(azimuth)), cos(deg_to_rad(azimuth)))
		if Vector2(row[0], row[1]).distance_to(at[0]) < 45.0 and (at[1] == Vector2.ZERO or heading.dot(at[1]) > 0.5):
			out.append(run)
	return out


## Setzt KI-Kurse ein, deren Fahrt gerade beginnt oder schon unterwegs ist.
func _schedule() -> void:
	if not _trams:
		return
	var running: Array[Run] = []
	for run: Run in _runs.values():
		if run.ai:
			running.append(run)
	var centre := _centre()
	var open: Array = []                        # [Entfernung, Fahrt, Auftrag, Halt]
	for trip in _timetable.trips():
		if trip.start_s - SPAWN_BEFORE_S > _second:
			break
		if trip.end_s <= _second + 60.0 or _finished.has(trip.trip_id) or _cancelled.has(trip.trip_id) or _runs.has(trip.course_id) or trip.course_id == _player_course:
			continue
		var job := _timetable.duty(trip.course_id, floori(_second))
		if job == null or job.trip_id != trip.trip_id or job.call_index > 0:
			continue
		# Unterwegs: an den zuletzt verlassenen Halt setzen.
		var at := 0
		for i in trip.departures.size() - 1:
			if trip.departures[i] <= _second:
				at = i
		open.append([_platform_at(trip.platform_ids[at])[0].distance_to(centre), trip, job, at])
	# Im großen Netz fahren mehr Bahnen als gerechnet werden. Dann zählen die in der Nähe, und eine weit entfernte macht einer näheren Platz.
	open.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry: Array in open:
		var trip: TvTrip = entry[1]
		var platform := trip.platform_ids[entry[3]]
		if not _free(platform):
			continue
		if running.size() >= MAX_AI:
			var last: Run = null
			var away := maxf(LEAVE_M, entry[0] + LEAVE_GAIN_M)
			for run in running:
				var distance := _position(_vehicles.state(run.handle).front).distance_to(centre)
				if distance > away:
					last = run
					away = distance
			if last == null or entry[0] < ARRIVE_M:
				continue
			running.erase(last)
			_remove(last)
		var run := _spawn(trip.course_id, platform, entry[2], true)
		if run == null:
			_finished[trip.trip_id] = true
			continue
		if entry[3] > 0:
			_timetable.report_call(trip.course_id, platform, floori(_second), true)
			_refresh_job(run)
			run.target = &""
			run.served = platform
			run.look(_track, _signals, _vehicles.state(run.handle))
			run.phase = &"leave"
		running.append(run)


## Setzt ein Fahrzeug mit der Spitze an den Halteplatz, in Richtung des Fahrwegs.
func _spawn(course_id: StringName, platform_id: StringName, job: TvDuty, ai: bool, vehicle := &"") -> Run:
	if not _platforms.has(platform_id) or job.route.is_empty():
		return null
	var platform: Dictionary = _platforms[platform_id]
	var segment := _track.segment_index(platform.stop_segment)
	var forward: bool = platform.travel != "backward"
	for i in job.route.size():
		if job.route[i] == segment:
			forward = job.route_forward[i] == 1
			break
	if vehicle == &"":
		for row in _city.rows("SELECT vehicle_id FROM course_vehicle WHERE course_id = ? ORDER BY seq LIMIT 1", [course_id]):
			vehicle = row.vehicle_id
	if vehicle == &"":
		if _fleet.is_empty():
			return null
		vehicle = _pick(course_id)
	var handle := _vehicles.spawn(vehicle, course_id, TvTrackPosition.new(segment, platform.stop_at_m, forward))
	if handle < 0:
		return null
	_vehicles.set_rail(_rail)
	var run := Run.new()
	run.three_way = _three_way
	run.course = course_id
	run.handle = handle
	run.ai = ai
	_measure(run)
	var now := _vehicles.state(handle)
	if ai:
		_seat(run)
	_runs[course_id] = run
	run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
	_signals.report_vehicle(course_id, now.front, now.occupied)
	run.look(_track, _signals, now)
	return run


## Bauart für einen Kurs ohne Angabe. Von keiner Bauart fahren mehr Wagen, als es mit echter Nummer gibt.
func _pick(course_id: StringName) -> StringName:
	var out := {}
	for run: Run in _runs.values():
		var id := _vehicles.state(run.handle).vehicle_id
		out[id] = out.get(id, 0) + 1
	var at := String(course_id).hash() % _fleet.size()
	for i in _fleet.size():
		var id := _fleet[(at + i) % _fleet.size()]
		if not _numbered.has(id) or out.get(id, 0) < _numbered[id]:
			return id
	return _fleet[at]


## Plätze, Türen und Länge des Fahrzeugs, das der Kurs gerade hat.
func _measure(run: Run) -> void:
	var now := _vehicles.state(run.handle)
	var profile := _city.vehicle(now.vehicle_id)
	if profile.has("capacity") and profile.capacity != null:
		run.central = profile.get("operation", {}).get("doors") == "central"
		run.capacity = int(profile.capacity.seated.value) + int(profile.capacity.standing.value)
	var width := 0.0
	run.widths.clear()
	run.order.clear()
	for door: Dictionary in profile.get("doors", []):
		width += door.width_m.value
		run.widths.append(door.width_m.value)
	run.doors_per_s = Passengers.door_rate(width)
	run.length_m = 0.0
	for i in range(0, now.occupied.size(), 3):
		run.length_m += now.occupied[i + 2] - now.occupied[i + 1]


func _remove(run: Run) -> void:
	_signals.report_vehicle(run.course, null, PackedFloat64Array())
	_vehicles.despawn(run.handle)
	_runs.erase(run.course)


## Fahrgäste, die beim Einsetzen schon an Bord sind.
func _seat(run: Run) -> void:
	if _passengers.level > 0.0:
		run.on_board = roundi(run.capacity * 0.15 * _passengers.level)
		_vehicles.set_load(run.handle, float(run.on_board) / maxi(run.capacity, 1))


## Entfernt KI-Kurse am Ende der Fahrten, in langen Wendezeiten oder wenn sie weit weg feststecken.
func _retire() -> void:
	if _tick % 60 != 30:
		return
	for run: Run in _runs.values():
		if not run.ai:
			continue
		var now := _vehicles.state(run.handle)
		run.still = run.still + 1.0 if absf(now.speed_mps) < 0.1 else 0.0
		var done := run.job == null and run.phase == &"dwell" and run.dwell > 15.0
		var layover := run.job != null and run.job.call_index == 0 and run.job.departure_s - _second > LAYOVER_S and run.dwell > 15.0
		var stuck := run.still > STUCK_S and _position(now.front).distance_to(_centre()) > 150.0 and (run.job == null or _second > run.job.departure_s + STUCK_S)
		if done or layover or stuck:
			if stuck and run.job != null:
				_finished[run.trip_id] = true
			_remove(run)


func _centre() -> Vector2:
	if _player_course != &"" and _runs.has(_player_course):
		return _position(_vehicles.state(_runs[_player_course].handle).front)
	if _focus.x < INF:
		return _focus
	for run: Run in _runs.values():
		return _position(_vehicles.state(run.handle).front)
	return Vector2.ZERO


func _tiers() -> void:
	var centre := _centre()
	for run: Run in _runs.values():
		var far := run.ai and _position(_vehicles.state(run.handle).front).distance_to(centre) > FAR_M
		_vehicles.set_tier(run.handle, 1 if far else 0)


## Bahnen, wie der Straßenverkehr sie sieht.
func _tram_view() -> Array:
	var out := []
	if not _road.enabled:
		return out
	for run: Run in _runs.values():
		var now := _vehicles.state(run.handle)
		out.append([now.front, absf(now.speed_mps), now.occupied, run.sides(_signals), now.doors_open])
	return out


func snapshot() -> TvSnapshot:
	var picture := TvSnapshot.new()
	picture.tick = _tick
	picture.service_date = _date
	picture.service_second = _second
	picture.aspects = _signals.aspects()
	picture.switch_sides = _signals.switch_sides()
	picture.road_states = _signals.road_states()
	picture.rail = _rail
	picture.weather = _weather
	picture.agents = _road.picture()
	picture.departures = _departures
	for id: StringName in _passengers.waiting:
		if _passengers.count(id) > 0:
			picture.waiting[id] = _passengers.count(id)
	for run: Run in _runs.values():
		if run.course == _player_course:
			picture.player = picture.vehicles.size()
			picture.guidance = run.view
		picture.vehicles.append(_vehicles.state(run.handle).copy())
	return picture


func take_control(course_id: StringName, vehicle_id := &"") -> int:
	var job := _timetable.duty(course_id, floori(_second))
	if job == null:
		return -1
	var run: Run = _runs.get(course_id)
	if run != null and vehicle_id != &"" and _vehicles.state(run.handle).vehicle_id != vehicle_id:
		_remove(run)
		run = null
	if run == null:
		for other in _blocking(job.next_platform_id):
			if other.ai:
				_remove(other)
		run = _spawn(course_id, job.next_platform_id, job, false, vehicle_id)
		if run == null:
			return -1
	run.ai = false
	run.taken_over = job.call_index > 0
	run.broken_until = -1.0
	run.single = _rules.single_doors and not run.central
	_vehicles.set_rules(run.handle, _rules)
	_known_faults.clear()
	_player_course = course_id
	_command = TvDriveCommand.new()
	_doors_close_seen = false
	if _passengers.level <= 0.0:
		_vehicles.set_load(run.handle, _load)
	var now := _vehicles.state(run.handle)
	run.limit = 0.0
	run.limit_rise_at = INF
	run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
	_signals.report_vehicle(course_id, now.front, now.occupied)
	var trip := _timetable.trip(job.trip_id)
	_supervision.reset(trip.line if trip else "", job.destination)
	run.look(_track, _signals, now)
	_operate(run, now)
	return run.handle


func change_route(trip_id: StringName, only_check := false) -> bool:
	var run: Run = _runs.get(_player_course)
	if run == null or not _timetable.reroute(_player_course, trip_id, _vehicles.state(run.handle).front, only_check):
		return false
	if not only_check:
		_refresh_job(run)
	return true


func release_control() -> void:
	if _player_course != &"" and _runs.has(_player_course):
		var run: Run = _runs[_player_course]
		_report = _supervision.report()
		_vehicles.set_rules(run.handle, TvOperationRules.new())
		run.single = false
		if _trams:
			run.ai = true
			run.phase = &"leave"
		else:
			_vehicles.set_command(run.handle, TvDriveCommand.new())
	_player_course = &""


func player_command(command: TvDriveCommand) -> void:
	var run: Run = _runs.get(_player_course)
	if command.doors_close and not _doors_close_seen and run != null and run.boarding and not run.single:
		_emit(_supervision.doors_closed_early())
	_doors_close_seen = command.doors_close
	_command = command


func set_conditions(rail: StringName, load_share: float) -> void:
	_rail = rail
	_load = load_share
	_vehicles.set_rail(rail)
	var run: Run = _runs.get(_player_course)
	if run != null and _passengers.level <= 0.0:
		_vehicles.set_load(run.handle, load_share)


func set_weather(weather: StringName) -> void:
	_weather = weather if WEATHER.has(weather) else &"clear"
	set_conditions(WEATHER[_weather][0], _load)
	_vehicles.set_frost(_weather == &"frost")


func set_traffic(trams: bool, road: bool, passengers: float) -> void:
	var was := _road.enabled
	_trams = trams
	_road.enabled = road
	_passengers.level = passengers
	if not trams:
		for run: Run in _runs.values():
			if run.ai:
				_remove(run)
	if passengers <= 0.0:
		_passengers.waiting.clear()
	elif _date != "":
		_passengers.reset(_platforms.keys(), _second, _date)
	if _runs.has(_player_course) and _runs[_player_course].taken_over:       # Wer unterwegs übernimmt, bekommt keinen leeren Wagen.
		_seat(_runs[_player_course])
		_runs[_player_course].taken_over = false
	if road and not was and _date != "":
		_road.reset(_date, _second, _centre())
	if not road:
		_road.agents.clear()
	# Sofort einsetzen, nicht erst beim nächsten vollen Takt.
	if trams and _date != "":
		_schedule()


func set_focus(east: float, north: float) -> void:
	_focus = Vector2(east, north)


func set_priority_radio(enabled: bool) -> void:
	_radio = enabled


func set_auto_switches(enabled: bool) -> void:
	_auto = enabled


func set_rules(rules: TvOperationRules) -> void:
	_rules = rules
	var run: Run = _runs.get(_player_course)
	if run != null:
		run.single = rules.single_doors and not run.central
		_vehicles.set_rules(run.handle, rules)


func set_faults(faults: Array[TvFault]) -> void:
	var run: Run = _runs.get(_player_course)
	if run != null:
		_vehicles.set_faults(run.handle, faults)


func act(action: StringName, value := 0) -> bool:
	var run: Run = _runs.get(_player_course)
	if run == null:
		return false
	var now := _vehicles.state(run.handle)
	if now.speed_mps != 0.0:
		return false
	match action:
		&"couple":
			return _couple(run, now)
		&"change_car":
			return _change_car(run, now)
		&"bypass":
			return _bypass(run, now, value)
		&"ramp":
			if run.ramp != 1 or not now.doors_released:
				return false
			run.ramp = 2
			run.ramp_s = RAMP_S
			message.emit(&"ramp", {"code": &"busy"})
			return true
		&"clear_train":
			if not now.doors_released or run.on_board == 0:
				return false
			run.clearing = true
			run.alighting = run.on_board
			return true
		&"call_control":
			if _help_s >= 0.0:
				return false
			_help_s = HELP_S if _needs_help(now) or _wrecks_near(now) else 0.05
			message.emit(&"helped", {"code": &"called"})
			return true
	return false


# --- Kuppeln, Trennen, Umsteigen -------------------------------------------------------------------------------------------

## Was der Spieler gerade tun kann. Trennen und Aussteigen nur mit angezogener Feststellbremse und geschlossenen Türen.
func _offer(run: Run, now: TvVehicleState) -> void:
	if now.speed_mps != 0.0 or now.doors_open or now.derailed:
		run.coupling = &""
		run.walk = &""
	elif _tick % 12 == 0:
		run.coupling = &""
		if now.units == 2:
			run.coupling = &"uncouple" if now.parking_brake else &""
		elif now.units == 1:
			if now.flaps[0] > 0.5 or now.flaps[1] > 0.5:
				run.coupling = &"retract"
			elif not _vehicles.neighbour(run.handle).is_empty():
				run.coupling = &"prepare"
		var other := _parked_near(now) if now.parking_brake else null
		run.walk = other.course if other else &""
	run.view.coupling = run.coupling
	run.view.walk = run.walk


func _parked_near(now: TvVehicleState) -> Run:
	var best: Run = null
	var least := _coupler.walk_reach_m
	for other: Run in _runs.values():
		if other.parked:
			var away := _position(_vehicles.state(other.handle).front).distance_to(_position(now.front))
			if away < least:
				least = away
				best = other
	return best


func _couple(run: Run, now: TvVehicleState) -> bool:
	_offer_now(run, now)
	match run.coupling:
		&"uncouple":
			return _uncouple(run)
		&"prepare":
			var found := _vehicles.neighbour(run.handle)
			_vehicles.set_flap(run.handle, not found[1], true)
			_vehicles.set_flap(found[0], found[1], true)
			message.emit(&"coupling", {"code": &"ready", "ahead": found[1]})
			return true
		&"retract":
			for handle: int in [run.handle] + _vehicles.neighbour(run.handle).slice(0, 1):
				_vehicles.set_flap(handle, false, false)
				_vehicles.set_flap(handle, true, false)
			message.emit(&"coupling", {"code": &"closed"})
			return true
	# Nichts zu kuppeln: sagen, woran es liegt.
	var code := &"alone"
	if now.speed_mps != 0.0:
		code = &"moving"
	elif now.doors_open:
		code = &"doors"
	elif now.units == 2:
		code = &"brake"
	message.emit(&"coupling", {"code": code})
	return false


## Wie _offer(), aber sofort und nicht erst beim nächsten Takt.
func _offer_now(run: Run, now: TvVehicleState) -> void:
	var tick := _tick
	_tick = 0
	_offer(run, now)
	_tick = tick


func _uncouple(run: Run) -> bool:
	var number := 1
	while _runs.has(StringName(PARKED + str(number))):
		number += 1
	var course := StringName(PARKED + str(number))
	var handle := _vehicles.uncouple(run.handle, course)
	if handle < 0:
		return false
	var left := Run.new()
	left.course = course
	left.handle = handle
	left.ai = false
	left.parked = true
	left.three_way = _three_way
	_runs[course] = left
	_measure(left)
	_park(handle)
	_measure(run)
	run.on_board = mini(run.on_board, run.capacity)      # wer hinten saß, geht nach vorn oder steigt aus
	_vehicles.set_load(run.handle, float(run.on_board) / maxi(run.capacity, 1))
	_vehicles.set_load(handle, 0.0)
	message.emit(&"coupling", {"code": &"uncoupled"})
	return true


## Berühren sich die ausgefahrenen Kupplungen langsam, rasten sie von selbst ein.
func _touch_couplers() -> void:
	var run: Run = _runs.get(_player_course)
	if run == null:
		return
	var now := _vehicles.state(run.handle)
	if now.units != 1 or now.flaps[0] < 1.0 and now.flaps[1] < 1.0:
		return
	var before := now.travelled_m
	var gone := _vehicles.couple(run.handle)
	if gone < 0:
		return
	for other: Run in _runs.values():
		if other.handle == gone and other != run:
			_signals.report_vehicle(other.course, null, PackedFloat64Array())
			_runs.erase(other.course)
	_measure(run)
	if _vehicles.state(run.handle).travelled_m > before + 1.0:       # Die neue Spitze liegt weiter vorn, der Halt dazwischen zählt nicht als verpasst
		_lose_stop(run)
	message.emit(&"coupling", {"code": &"coupled"})


func _lose_stop(run: Run) -> void:
	run.served = run.target if run.target != &"" else run.served
	run.target = &""
	run.arrived = false
	run.gap_at = INF
	run.limit = 0.0
	run.limit_rise_at = INF
	run.look(_track, _signals, _vehicles.state(run.handle))


## Der Fahrer ist beim abgestellten Wagen angekommen. Kurs und Auftrag gehen mit ihm, der bisherige Wagen bleibt abgestellt.
func _change_car(run: Run, now: TvVehicleState) -> bool:
	var other := _parked_near(now)
	if other == null or now.doors_open:
		return false
	var handle := run.handle
	run.handle = other.handle
	other.handle = handle
	_vehicles.assign(run.handle, run.course)
	_vehicles.assign(other.handle, other.course)
	_park(other.handle)
	_vehicles.set_rules(run.handle, _rules)
	for one: Run in [run, other]:
		_measure(one)
	run.on_board = 0
	_known_faults.clear()
	for id in run.held + run.asked:
		_signals.release(run.course, [id] as Array[StringName])
	run.held.clear()
	run.asked.clear()
	_lose_stop(run)
	for one: Run in [run, other]:
		var state := _vehicles.state(one.handle)
		_signals.report_vehicle(one.course, state.front, state.occupied)
	message.emit(&"coupling", {"code": &"changed"})
	return true


## Abgestellt: Feststellbremse an, Bügel unten, alles aus.
func _park(handle: int) -> void:
	var command := TvDriveCommand.new()
	command.parking_brake = true
	command.reverser = 0
	command.pantograph = false
	command.battery = false
	command.cab_key = false
	command.interior_light = false
	_vehicles.set_command(handle, command)


func _wrecks_near(now: TvVehicleState) -> bool:
	return _road.agents.any(func(a: Road.Agent) -> bool: return a.wreck != null and a.wreck.position.distance_to(_position(now.front)) < 60.0)


func _needs_help(now: TvVehicleState) -> bool:
	return now.derailed or now.damage > 0.0 or now.faults.any(func(f: TvFault) -> bool: return not f.bypassed)


## Hilfe ist da: Räumen, kleine Schäden beheben oder den Wagen abschleppen.
func _help(run: Run, now: TvVehicleState) -> void:
	_help_s -= TICK_S
	if _help_s > 0.0:
		return
	_help_s = -1.0
	var wrecks := _wrecks_near(now)
	if wrecks:
		_road.clear_scene(_position(now.front), 60.0)
	if not _needs_help(now):
		if wrecks:
			message.emit(&"helped", {"code": &"done"})
			return
		message.emit(&"helped", {"code": &"nothing"})
		return
	var stuck := now.derailed or now.damage >= WRECK_DAMAGE
	var left: Array[TvFault] = []
	for fault in now.faults:
		if fault.bypassed or fault.id != &"battery-weak":
			left.append(fault)
		stuck = stuck or not fault.bypassed and TvFault.CATALOG[fault.id].unfit and _known_faults.has(fault.id)
	if stuck:
		_report = _supervision.report()
		message.emit(&"stranded", {"report": _report})
		return
	_vehicles.set_faults(run.handle, left)
	message.emit(&"helped", {"code": &"done"})


func _bypass(run: Run, now: TvVehicleState, value: int) -> bool:
	if value < 0 or value >= now.faults.size():
		return false
	var fault := now.faults[value]
	if fault.bypassed or not TvFault.CATALOG[fault.id].bypass:
		return false
	var next: Array[TvFault] = []
	for other in now.faults:
		if other != fault:
			next.append(other)
		elif fault.id != &"converter-out":
			next.append(TvFault.new(fault.id, fault.part, true))
	# Zurücksetzen des Umrichters gelingt nicht immer.
	if fault.id == &"converter-out" and _rng.randf() < 0.4:
		return false
	_vehicles.set_faults(run.handle, next)
	_known_faults.erase(fault.id)
	return true


func cancel_trips(trip_ids: Array[StringName]) -> void:
	_cancelled.clear()
	for id in trip_ids:
		_cancelled[id] = true
	_write_departures()


func set_hazards(level: float) -> void:
	_hazards = level
	_road.errors = level


func trip_report() -> Dictionary:
	return _supervision.report() if _player_course != &"" else _report


func _request_switches(run: Run) -> void:
	var asked := _command.switch_request
	var edge := asked != &"" and asked != _last_request
	_last_request = asked
	var next := run.view.switch_ahead
	if edge:
		var reason := &""
		if next == null or next.distance_m > REQUEST_M:
			reason = &"none"
		elif not next.sides.has(asked):
			reason = &"side"
		elif not _three_way.request(next.switch_id, asked, _signals, _player_course):
			reason = next.reason if next.reason != &"" else &"occupied"
		message.emit(&"switch_set" if reason == &"" else &"switch_refused", {"side": asked, "reason": reason})
	elif _auto and next != null and next.wanted != &"" and next.side != next.wanted and next.settable and next.distance_m < AUTO_M:
		if _three_way.request(next.switch_id, next.wanted, _signals, _player_course):
			message.emit(&"switch_set", {"side": next.wanted, "reason": &"auto"})


func _on_trailed(_switch_id: StringName, side: StringName, course_id: StringName, forced: bool) -> void:
	if course_id == _player_course:
		message.emit(&"switch_damaged" if forced else &"switch_trailed", {"side": side})


func save_state() -> Dictionary:
	var runs := {}
	for run: Run in _runs.values():
		runs[String(run.course)] = run.save()
	return {
		"date": _date, "second": _second, "tick": _tick, "rail": _rail, "load": _load, "weather": _weather, "player": _player_course,
		"trams": _trams, "road": _road.enabled, "runs": runs, "finished": _finished.keys(), "cancelled": _cancelled.keys(), "rules": _rules.save(), "hazards": _hazards,
		"passengers": _passengers.save(), "supervision": _supervision.save(),
		"signals": _signals.save_state(), "vehicles": _vehicles.save_state(), "timetable": _timetable.save_state(),
	}


func load_state(state: Dictionary) -> Error:
	if _timetable.open_day(state.date).is_empty():
		return ERR_INVALID_DATA
	for part: Array in [[_signals, state.signals], [_vehicles, state.vehicles], [_timetable, state.timetable]]:
		var error: Error = part[0].load_state(part[1])
		if error != OK:
			return error
	_date = state.date
	_second = state.second
	_tick = int(state.tick)
	_rail = StringName(state.rail)
	_load = state.load
	_weather = StringName(state.weather)
	_trams = state.trams
	_road.enabled = state.road
	_passengers.restore(state.passengers)
	_supervision.restore(state.supervision)
	_finished.clear()
	for id: String in state.finished:
		_finished[StringName(id)] = true
	_cancelled.clear()
	for id: String in state.get("cancelled", []):
		_cancelled[StringName(id)] = true
	_rules = TvOperationRules.restore(state.get("rules", {}))
	_hazards = state.get("hazards", 0.0)
	_road.errors = _hazards
	_runs.clear()
	_player_course = StringName(state.player)
	for course: String in state.runs:
		var run := Run.new()
		run.three_way = _three_way
		run.course = StringName(course)
		run.restore(state.runs[course])
		var job := _timetable.duty(run.course, floori(_second))
		if job != null:
			run.set_job(job, _timetable.trip(job.trip_id), _switch_rows, _track)
		_runs[run.course] = run
		run.look(_track, _signals, _vehicles.state(run.handle))
	_road.reset(_date, _second, _centre())
	_write_departures()
	var player: Run = _runs.get(_player_course)
	if player != null:
		_operate(player, _vehicles.state(player.handle))
	return OK
