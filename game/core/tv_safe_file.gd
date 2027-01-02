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
		if not text.strip_edges().is_empty() and file.parse(text) == OK and not file.get_sections().is_empty():
			return file
	return null


## Entfernt alle Fassungen. Die Datei selbst zuletzt, damit nach einem Abbruch keine ältere wieder auftaucht.
static func remove(path: String) -> void:
	for candidate: String in [path + NEW, path + OLD, path]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)


## Hat value die Form von pattern? Ein Dictionary braucht alle Schlüssel des Musters, bei einem Feld gilt dessen erster Eintrag für
## jeden Eintrag. Zahlen sind ganz oder gebrochen, nie NAN oder INF. null im Muster lässt alles zu.
##
## Ein falscher Typ bräche das Laden mitten in der Funktion ab. Im fertigen Bau prüft GDScript das nicht einmal mehr.
static func fits(value: Variant, pattern: Variant) -> bool:
	match typeof(pattern):
		TYPE_NIL:
			return true
		TYPE_INT, TYPE_FLOAT:
			return value is int or value is float and is_finite(value)
		TYPE_STRING, TYPE_STRING_NAME:
			return value is String or value is StringName
		TYPE_DICTIONARY:
			return value is Dictionary and pattern.keys().all(func(key: Variant) -> bool: return value.has(key) and fits(value[key], pattern[key]))
		TYPE_ARRAY:
			return value is Array and (pattern.is_empty() or value.all(func(entry: Variant) -> bool: return fits(entry, pattern[0])))
	return typeof(value) == typeof(pattern)


## Wert aus einer Datei, wenn er zur Art von fallback passt, sonst fallback.
static func take(file: ConfigFile, section: String, key: String, fallback: Variant) -> Variant:
	var value: Variant = file.get_value(section, key, fallback)
	return value if fits(value, fallback) else fallback
