extends TvMapApi
## Platzhalter: keine Kacheln, fester Weltursprung.


func setup(_city: TvCityPackage, _track: TvTrackApi, _world: Node3D) -> Error:
	return OK


func set_focus(_at: TvTrackPosition, _speed_mps: float) -> void:
	pass


func set_focus_point(_east_m: float, _north_m: float) -> void:
	pass


func update(_budget_usec: int) -> int:
	return 0


func is_ready() -> bool:
	return true


func to_world(east_m: float, north_m: float, height_m: float) -> Vector3:
	return Vector3(east_m, height_m, -north_m)
