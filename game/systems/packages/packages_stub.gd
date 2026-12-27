extends TvPackageApi
## Platzhalter: kein Paket installiert.


func installed() -> Array[Dictionary]:
	return []


func fetch_catalog(_url: String) -> void:
	catalog_received.emit([] as Array[Dictionary], "Platzhalter lädt keine Pakete")


func install(package_id: StringName, _source_url: String) -> void:
	finished.emit(package_id, "Platzhalter lädt keine Pakete")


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
