extends TvPackageApi
## Platzhalter: kein Paket installiert.


func installed() -> Array[Dictionary]:
	return []


func fetch_catalog(_url: String) -> void:
	catalog_received.emit([] as Array[Dictionary], "Platzhalter lädt keine Pakete")


func install(package_id: StringName, _source_url: String, _full := true) -> void:
	finished.emit(package_id, "Platzhalter lädt keine Pakete")


func install_file(_path: String) -> void:
	finished.emit(&"", "Platzhalter lädt keine Pakete")


func waiting() -> Array[StringName]:
	return []


func free_bytes() -> int:
	return 0


func waits_for_restart(_package_id: StringName) -> bool:
	return false


func removed_at_restart(_package_id: StringName) -> bool:
	return false


func cancel(_package_id: StringName) -> void:
	pass


func loading() -> StringName:
	return &""


func partial_bytes(_package_id: String) -> int:
	return 0


func vehicles(_package_id: StringName) -> Array[Dictionary]:
	return []


func verify(_package_id: StringName) -> String:
	return "Platzhalter kennt keine Pakete"


func mount(_package_id: StringName) -> TvCityPackage:
	return null


func remove(_package_id: StringName) -> Error:
	return ERR_DOES_NOT_EXIST
