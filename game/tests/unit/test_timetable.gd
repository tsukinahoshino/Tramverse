extends "res://addons/gut/test.gd"
## Fahrplanlogik auf dem Testfeld: Betriebstage, Fahrten nach Abfahrt, Aufträge, Halte, Verspätung, Spielstand.

const Field := preload("res://tests/unit/field.gd")
const DAY := "2026-06-02"      # ein Dienstag

var field: Field
var timetable: TvTimetableApi


func before_each() -> void:
	field = Field.new()
	timetable = field.systems.timetable
	timetable.open_day(DAY)


func _call(platform: StringName, second: int, departing: bool) -> void:
	timetable.report_call(&"co-1", platform, second, departing)


func test_service_days_stay_inside_validity() -> void:
	var days := timetable.service_days("2025-12-30", "2026-01-02")
	assert_eq(days, PackedStringArray(["2026-01-01", "2026-01-02"]))
	assert_eq(timetable.service_days("2027-01-01", "2027-01-05"), PackedStringArray())


func test_trips_are_ordered_by_departure() -> void:
	var trips := timetable.trips()
	assert_gt(trips.size(), 3)
	for i in range(1, trips.size()):
		assert_true(trips[i - 1].start_s <= trips[i].start_s)
	for trip in trips:
		assert_eq(trip.platform_ids.size(), trip.arrivals.size())
		assert_eq(trip.arrivals.size(), trip.departures.size())
		assert_eq(trip.start_s, trip.departures[0], trip.trip_id)


func test_day_without_service_offers_free_runs_only() -> void:
	var courses := timetable.open_day("2030-01-01")
	assert_eq(courses, timetable.free_courses())
	assert_eq(timetable.trips().size(), 0)


func test_duty_walks_through_the_stops_and_measures_delay() -> void:
	var trip := timetable.trip(&"tr-1")
	var job := timetable.duty(&"co-1", trip.start_s - 30)
	assert_eq(job.trip_id, &"tr-1")
	assert_eq(job.call_index, 0)
	assert_eq(job.next_platform_id, trip.platform_ids[0])
	_call(trip.platform_ids[0], trip.departures[0] + 20, true)
	assert_eq(timetable.delay_s(&"co-1"), 20, "verspätet abgefahren")
	job = timetable.duty(&"co-1", trip.start_s + 30)
	assert_eq(job.call_index, 1)
	_call(trip.platform_ids[1], trip.arrivals[1] - 15, false)
	assert_eq(timetable.delay_s(&"co-1"), -15, "verfrüht angekommen")
	assert_eq(timetable.duty(&"co-1", trip.arrivals[1]).call_index, 1, "erst die Abfahrt schaltet weiter")


func test_after_the_last_stop_the_next_trip_begins() -> void:
	var trip := timetable.trip(&"tr-1")
	for i in trip.platform_ids.size():
		if i > 0:
			_call(trip.platform_ids[i], trip.arrivals[i], false)
		if i < trip.platform_ids.size() - 1:
			_call(trip.platform_ids[i], trip.departures[i], true)
	var job := timetable.duty(&"co-1", trip.end_s + 10)
	assert_eq(job.trip_id, &"tr-2")
	assert_eq(job.call_index, 0)


func test_saved_progress_comes_back() -> void:
	var trip := timetable.trip(&"tr-1")
	_call(trip.platform_ids[0], trip.departures[0] + 42, true)
	var state: Dictionary = JSON.parse_string(JSON.stringify(timetable.save_state()))
	timetable.open_day(DAY)
	assert_eq(timetable.delay_s(&"co-1"), 0, "ein neuer Tag beginnt von vorn")
	assert_eq(timetable.load_state(state), OK)
	assert_eq(timetable.delay_s(&"co-1"), 42)
	assert_eq(timetable.duty(&"co-1", trip.start_s + 60).call_index, 1)
