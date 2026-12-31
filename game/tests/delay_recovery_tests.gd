extends SceneTree

const Field := preload("res://tests/unit/field.gd")
const Passengers := preload("res://systems/simulation/passengers.gd")
const Run := preload("res://systems/simulation/run.gd")
const DAY := "2026-06-02"

var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, description: String) -> void:
	checks += 1
	print(("OK " if ok else "FEHLER ") + description)
	failures += int(not ok)

func _run() -> void:
	var trip := TvTrip.new()
	trip.start_s = 18000
	trip.departures = PackedInt32Array([18000, 18300])
	var shift := TvShift.new()
	shift.clock = 17400
	_check(shift.start_second(trip) == 17820, "3 min Startpuffer bei pünktlichem Dienst")
	shift.clock = 17970
	_check(shift.start_second(trip) == 17970, "Rangieren und Kontrolle verbrauchen Puffer, ohne die Uhr zurückzustellen")
	shift.clock = 18020
	_check(shift.start_second(trip) == 18020, "Echte 20 s Verspätung bei Dienstbeginn bleibt erhalten")
	trip.start_s = 18300
	_check(shift.start_second(trip) == 18120, "Wendezeit kann bestehende Verspätung vor nächster Abfahrt abbauen")
	var menu := TvMenu.new()
	root.add_child(menu)
	_check(menu.trip_session(trip, DAY, &"shift").second == 17820, "Fahrplanstart bekommt denselben Puffer")
	_check(menu.trip_session(trip, DAY, &"shift", 1).second == 18240, "Unterwegs-Übernahme behält 60 s")
	menu.free()

	var waiting := Passengers.new()
	var run := Run.new()
	run.widths = PackedFloat64Array([1.3,1.3])
	run.capacity = 80
	run.on_board = 6
	run.alighting = 6
	run.doors_per_s = Passengers.door_rate(2.6)
	waiting.waiting[&"p"] = 24.0
	var elapsed := 0.0
	for i in 1800:
		waiting.exchange(run, &"p", false, true, 1.0 / 60.0, 0.5)
		elapsed += 1.0 / 60.0
		if not run.boarding:
			break
	_check(run.on_board == 24 and waiting.count(&"p") == 0 and run.alighting == 0, "Fahrgastwechsel vollständig; keine Fahrgäste gelöscht")
	_check(elapsed > 16.0 and elapsed < 21.0, "30 Personen über eine offene 1,3-m-Tür: %.2f s statt 30 s bei alter Modellrate" % elapsed)
	var before := run.on_board
	waiting.waiting[&"p"] = 4.0
	waiting.exchange(run, &"p", false, true, 2.0, 0.0)
	_check(run.on_board == before and waiting.count(&"p") == 4, "Mit geschlossenen Türen kein Fahrgastwechsel")

	var field := Field.new()
	var simulation := field.systems.simulation
	var timetable := field.systems.timetable
	_check(simulation.start(DAY, 17970) == OK, "Testfeld startet")
	var scheduled := timetable.trip(&"tr-1")
	var dep := scheduled.departures[0]
	scheduled.arrivals[0] = dep - 60
	_check(timetable.select(scheduled.course_id, scheduled.trip_id, 0), "Fahrt ausgewählt")
	simulation.set_traffic(false, false, 1.0)
	_check(simulation.take_control(scheduled.course_id) >= 0, "Wagen an Starthaltestelle übernommen")
	var command := TvDriveCommand.new()
	command.doors_release = true
	command.brake = 1.0
	simulation.player_command(command)
	for i in 300:
		simulation.tick()
	var snapshot := simulation.snapshot()
	_check(snapshot.guidance.at_stop and snapshot.guidance.delay_s == 0, "Noch verfügbare Abfahrtsreserve trotz später Ankunft: kein falsches Plus")
	for i in 2100:
		simulation.tick()
	snapshot = simulation.snapshot()
	_check(snapshot.guidance.delay_s == maxi(0, floori(snapshot.service_second) - dep), "Nach Abfahrtszeit: tatsächliche Verspätung bleibt sichtbar")
	var status := preload("res://app/hud_status.gd").new()
	status.show_guidance(snapshot.guidance, true, dep - 50.0)
	_check(status._lines.any(func(row: Array) -> bool: return row[0] == "Abfahrt in 0:50"), "HUD zeigt verfügbaren Zeitpuffer")
	status.free()

	# The core timetable determines delay per event, not by summing prior delays.
	timetable.open_day(DAY)
	scheduled = timetable.trip(&"tr-1")
	timetable.report_call(scheduled.course_id, scheduled.platform_ids[0], scheduled.departures[0] + 30, true)
	_check(timetable.delay_s(scheduled.course_id) == 30, "Tatsächliche +30 s beim Abfahren")
	timetable.report_call(scheduled.course_id, scheduled.platform_ids[1], scheduled.arrivals[1] - 5, false)
	timetable.report_call(scheduled.course_id, scheduled.platform_ids[1], scheduled.departures[1], true)
	_check(timetable.delay_s(scheduled.course_id) == 0, "Bei real aufgeholter Zeit wieder pünktlich, keine aufsummierte Altverspätung")
	print("%d Prüfungen, %d Fehler" % [checks, failures])
	quit(1 if failures else 0)
