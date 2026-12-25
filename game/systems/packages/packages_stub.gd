extends TvPackageApi
## Platzhalter: kein Paket installiert.


func installed() -> Array[Dictionary]:
	return []


func install(package_id: StringName, _source_url: String) -> void:
	finished.emit(package_id, "Platzhalter lädt keine Pakete")


func cancel(_package_id: StringName) -> void:
	pass


func verify(_package_id: StringName) -> String:
	return "Platzhalter kennt keine Pakete"


func mount(_package_id: StringName) -> TvCityPackage:
	return null


func remove(_package_id: StringName) -> Error:
	return ERR_DOES_NOT_EXIST
