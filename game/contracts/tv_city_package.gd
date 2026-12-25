class_name TvCityPackage
extends RefCounted
## Geöffnetes Stadtpaket. Feste Daten liest jedes System hier selbst, beschrieben sind sie in
## contracts/sql/network.sql und contracts/schemas. Die Schnittstellen der Systeme übergeben nur,
## was sich im Betrieb ändert oder gerechnet wird. Der Paket-Manager liefert es aus TvPackageApi.mount().

## Geprüfter Ordner mit network.sqlite, vehicles/ und cabs/. Leer beim Start mit Platzhaltern.
var folder := ""
## Wurzel der eingebundenen Assets, zum Beispiel res://city/brandenburg-havel-current/.
var asset_root := ""

var _database: RefCounted


## Öffnet den Ordner eines geprüften und eingebundenen Pakets. Braucht die C++-Bibliothek tram_core.
func open(p_folder: String, p_asset_root: String) -> Error:
	folder = p_folder
	asset_root = p_asset_root
	if not ClassDB.class_exists(&"TvDatabase"):
		return ERR_UNAVAILABLE
	var database: RefCounted = ClassDB.instantiate(&"TvDatabase")
	var error: Error = database.open(folder.path_join("network.sqlite"))
	_database = database if error == OK else null
	return error


## Alle Zeilen einer Abfrage, je Zeile ein Dictionary mit den Spaltennamen. arguments füllt die Fragezeichen.
## Auch aus dem Ladethread erlaubt.
func rows(sql: String, arguments := []) -> Array[Dictionary]:
	if _database == null:
		return []
	return _database.rows(sql, arguments)


## Kennungen aller Fahrzeuge im Paket.
func vehicle_ids() -> PackedStringArray:
	var out := PackedStringArray()
	if folder != "":
		for file in DirAccess.get_files_at(folder.path_join("vehicles")):
			out.append(file.get_basename())
	return out


## Fahrzeugprofil nach vehicle.schema.json, leer bei unbekannter Kennung.
func vehicle(id: StringName) -> Dictionary:
	return _profile("vehicles", id)


## Fahrerstand nach cab.schema.json, leer bei unbekannter Kennung.
func cab(id: StringName) -> Dictionary:
	return _profile("cabs", id)


func _profile(kind: String, id: StringName) -> Dictionary:
	var path := folder.path_join("%s/%s.json" % [kind, id])
	if folder == "" or not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))
