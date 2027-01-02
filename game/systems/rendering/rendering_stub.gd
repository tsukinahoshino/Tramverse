extends TvRenderApi
## Platzhalter: zeichnet nichts, zählt nur die Bilder.

var frames := 0


func setup(_city: TvCityPackage, _track: TvTrackApi, _map: TvMapApi, _world: Node3D) -> Error:
	return OK


func apply(_previous: TvSnapshot, _current: TvSnapshot, _alpha: float) -> void:
	frames += 1


func set_cab(_course_id: StringName, _cab: TvCab) -> void:
	pass


func set_view(_view: StringName) -> void:
	pass


func steer_view(_turn_deg: Vector2, _zoom: float, _move_m: Vector3) -> void:
	pass


func look_from(_east_m: float, _north_m: float, _height_m: float, _azimuth_deg: float, _pitch_deg: float) -> void:
	pass


func camera_point() -> Vector3:
	return Vector3.ZERO


func set_quality(_level: int) -> void:
	pass


func set_picture(_scale: float, _brightness: float) -> void:
	pass


func set_work(_task: StringName) -> void:
	pass


func show_attachment(_kind: StringName, _drop: float) -> void:
	pass


func show_hall(_place: StringName) -> void:
	pass


func start_walk(_from_course: StringName, _to_course: StringName) -> PackedFloat64Array:
	return PackedFloat64Array()


func start_stroll(_stuck: int) -> bool:
	return false


func stroll(_move: Vector2, _turn: Vector2, _run: bool, _delta: float) -> TvStroll:
	return TvStroll.new()


func stroll_act(_action: StringName, _door: int) -> void:
	pass


func mark_place(_place: StringName, _shown: bool) -> void:
	pass


func walk_to(_distance_m: float) -> void:
	pass


func set_fleet_number(_number: int) -> void:
	pass


func fleet_number(_course_id: StringName) -> int:
	return 0


func mirror() -> Texture2D:
	return null


func stats() -> Dictionary:
	return {"frame_ms": 0.0, "triangles": 0, "draw_calls": 0, "texture_bytes": 0}
