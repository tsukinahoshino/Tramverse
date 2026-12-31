class_name TvSafeFile
extends RefCounted
## Speichert so, dass immer eine vollständige Fassung bleibt: erst daneben schreiben und prüfen, dann umbenennen.
## Die vorige Fassung bleibt als <Datei>.alt liegen und gilt, wenn die neue fehlt oder unlesbar ist.

const NEW := ".neu"
const OLD := ".alt"


## Bei einem Fehler bleibt das bisher Gespeicherte unverändert.
static func write(path: String, text: String) -> Error:
	var data := text.to_utf8_buffer()
	var file := FileAccess.open(path + NEW, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(data)
	file.flush()
	var problem := file.get_error()
	file.close()
	if problem != OK or FileAccess.get_size(path + NEW) != data.size():
		DirAccess.remove_absolute(path + NEW)
		return ERR_FILE_CANT_WRITE
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + OLD):
			DirAccess.remove_absolute(path + OLD)
		problem = DirAccess.rename_absolute(path, path + OLD)
		if problem != OK:
			return problem
	problem = DirAccess.rename_absolute(path + NEW, path)
	if problem != OK and FileAccess.file_exists(path + OLD):
		DirAccess.rename_absolute(path + OLD, path)
	return problem


## Gespeicherter Stand als Dictionary, leer wenn weder die Datei noch ihre vorige Fassung lesbar ist.
static func read_json(path: String) -> Dictionary:
	for candidate: String in [path, path + OLD]:
		if not FileAccess.file_exists(candidate):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(candidate)) == OK and json.data is Dictionary:
			return json.data
	return {}


## Wie read_json für Dateien von ConfigFile. null, wenn nichts Lesbares da ist.
static func read_config(path: String) -> ConfigFile:
	for candidate: String in [path, path + OLD]:
		if not FileAccess.file_exists(candidate):
			continue
		var text := FileAccess.get_file_as_string(candidate)
		var file := ConfigFile.new()
		if not text.strip_edges().is_empty() and file.parse(text) == OK:
			return file
	return null


## Entfernt alle Fassungen. Die Datei selbst zuletzt, damit nach einem Abbruch keine ältere wieder auftaucht.
static func remove(path: String) -> void:
	for candidate: String in [path + NEW, path + OLD, path]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)
