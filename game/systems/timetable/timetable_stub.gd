extends TvTimetableApi
## Platzhalter: ein Kurs, der ohne Halt fährt.


func setup(_city: TvCityPackage, _track: TvTrackApi) -> Error:
	return OK


func open_day(_service_date: String) -> PackedStringArray:
	return ["co-stub"]


func free_courses() -> PackedStringArray:
	return ["co-stub"]


func service_days(from: String, _to: String) -> PackedStringArray:
	return [from]


func trips() -> Array[TvTrip]:
	return []


func trip(_trip_id: StringName) -> TvTrip:
	return null


func select(_course_id: StringName, _trip_id: StringName, _call_index := 0) -> bool:
	return false


func reroute(_course_id: StringName, _trip_id: StringName, _place: TvTrackPosition, _only_check := false) -> bool:
	return false


func course_title(_course_id: StringName) -> String:
	return "Testgleis"


func duty(_course_id: StringName, _service_second: int) -> TvDuty:
	var job := TvDuty.new()
	job.trip_id = &"tr-stub"
	job.destination = "Testgleis"
	job.route = [0]
	job.route_forward = [1]
	return job


func report_call(_course_id: StringName, _platform_id: StringName, _service_second: int, _departing: bool) -> void:
	pass


func delay_s(_course_id: StringName) -> int:
	return 0

func save_state() -> Dictionary:
	return {}


func load_state(_state: Dictionary) -> Error:
	return OK
