extends TvSignalApi
## Platzhalter: keine Signale, keine Weichen, freie Fahrt.

var _aspects: Dictionary[StringName, String] = {}
var _sides: Dictionary[StringName, StringName] = {}


func setup(_city: TvCityPackage, _track: TvTrackApi) -> Error:
	return OK


func tick(_delta_s: float) -> void:
	pass


func aspects() -> Dictionary[StringName, String]:
	return _aspects


func ahead(_from: TvTrackPosition, _distance_m: float) -> Array[TvSignalView]:
	return []


func switch_sides() -> Dictionary[StringName, StringName]:
	return _sides


func switch_view(_switch_id: StringName) -> TvSwitchView:
	return null


func request_switch(_switch_id: StringName, _side: StringName, _course_id: StringName) -> bool:
	return false


func report_vehicle(_course_id: StringName, _front: TvTrackPosition, _occupied: PackedFloat64Array) -> void:
	pass


func may_enter(_section_id: StringName, _course_id: StringName) -> bool:
	return true


func reset(_service_second: float) -> void:
	pass


func elements_ahead(_from: TvTrackPosition, _distance_m: float, _sides_ahead: Dictionary[StringName, StringName]) -> Array[TvRouteElement]:
	return []


func reserve(_course_id: StringName, _ids: Array[StringName], _entries: Dictionary) -> bool:
	return true


func release(_course_id: StringName, _ids: Array[StringName]) -> void:
	pass


func holds(_course_id: StringName, _id: StringName) -> bool:
	return true


func holder(_course_id: StringName, _id: StringName) -> StringName:
	return &""


func request_signal(_signal_id: StringName, _course_id: StringName, _turn := &"", _doors_open := false) -> void:
	pass


func report_departure(_platform_id: StringName, _course_id: StringName) -> void:
	pass


func road_states() -> Dictionary[StringName, StringName]:
	var none: Dictionary[StringName, StringName] = {}
	return none


func save_state() -> Dictionary:
	return {}


func load_state(_state: Dictionary) -> Error:
	return OK
