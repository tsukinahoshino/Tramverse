extends TvPackageApi
## Mitgelieferte Stadtpakete. Sie liegen unter res://packages/<Paket>/ und werden beim ersten Start nach user://packages/ kopiert,
## weil SQLite und Godots Pack-Lader echte Dateien brauchen. Vor jedem Einbinden prüft der TvPackageVerifier Signatur und Prüfsummen.
## Herunterladen und Entfernen folgen mit dem Paket-Manager in Phase 2.

const BUNDLED := "res://packages"
const LIST := "res://packages/pakete.txt"
const INSTALLED := "user://packages"
const PUBLIC_KEY := "res://core/paket-schluessel.pub"
const COPY_BLOCK := 1 << 20

var _mounted := &""


static func platform() -> String:
	return "android" if OS.has_feature("android") else "windows"


func installed() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Die Liste gilt zusätzlich, falls sich der Ordner in einem Export nicht auflisten lässt.
	var ids := DirAccess.get_directories_at(BUNDLED)
	for id in FileAccess.get_file_as_string(LIST).split("\n", false) if FileAccess.file_exists(LIST) else PackedStringArray():
		if not ids.has(id):
			ids.append(id)
	for id in ids:
		var manifest := _manifest(BUNDLED.path_join(id))
		if manifest.is_empty():
			continue
		out.append({"package_id": manifest.package_id, "version": manifest.version, "title": manifest.title, "city": manifest.city.name, "epoch": manifest.epoch.label,
			"bytes": int(manifest.sizes["%s_bytes" % platform()]), "fictional": manifest.city.fictional, "attribution": manifest.attribution})
	return out


static func _manifest(folder: String) -> Dictionary:
	var path := folder.path_join("manifest.json")
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


func install(package_id: StringName, _source_url: String) -> void:
	finished.emit(package_id, "Herunterladen folgt in Phase 2")


func cancel(_package_id: StringName) -> void:
	pass


func verify(package_id: StringName) -> String:
	var key := CryptoKey.new()
	if key.load_from_string(FileAccess.get_file_as_string(PUBLIC_KEY), true) != OK:
		return "Der Prüfschlüssel der App fehlt"
	return TvPackageVerifier.verify(INSTALLED.path_join(package_id), key, platform())


func mount(package_id: StringName) -> TvCityPackage:
	if _mounted != &"" and _mounted != package_id:
		push_error("Je Programmstart lässt sich nur ein Paket einbinden")
		return null
	var problem := _unpack(package_id)
	if problem == "":
		problem = verify(package_id)
	if problem != "":
		push_error("%s: %s" % [package_id, problem])
		finished.emit(package_id, problem)
		return null
	var folder := INSTALLED.path_join(package_id)
	if _mounted == &"":
		for entry: Dictionary in _manifest(folder).files:
			if entry.role == TvPackageVerifier.ROLE_ASSETS and entry.platform == platform():
				if not ProjectSettings.load_resource_pack(folder.path_join(entry.path), false):
					finished.emit(package_id, "%s lässt sich nicht einbinden" % entry.path)
					return null
	var city := TvCityPackage.new()
	if city.open(folder, "res://city/%s/" % package_id) != OK:
		finished.emit(package_id, "Datenbank lässt sich nicht öffnen")
		return null
	_mounted = package_id
	finished.emit(package_id, "")
	return city


## Kopiert, was fehlt oder in anderer Fassung daliegt. Dateien der anderen Plattform bleiben weg.
func _unpack(package_id: StringName) -> String:
	var from := BUNDLED.path_join(package_id)
	var to := INSTALLED.path_join(package_id)
	var manifest := _manifest(from)
	if manifest.is_empty():
		return "Paket ist nicht vorhanden"
	if FileAccess.file_exists(to.path_join("manifest.sig")) and FileAccess.get_file_as_bytes(to.path_join("manifest.sig")) == FileAccess.get_file_as_bytes(from.path_join("manifest.sig")):
		# Ein früherer Windows-Checkout konnte das signierte Manifest mit CRLF kopieren.
		# Nur die identisch signierte Fassung auffrischen. mount prüft sie danach.
		var local := to.path_join("manifest.json")
		var bundled := from.path_join("manifest.json")
		if not FileAccess.file_exists(local) or FileAccess.get_file_as_bytes(local) != FileAccess.get_file_as_bytes(bundled):
			return _copy(bundled, local)
		return ""
	_clear(to)
	var files: Array = manifest.files.filter(func(f: Dictionary) -> bool: return f.platform in ["all", platform()])
	var total := int(manifest.sizes["%s_bytes" % platform()])
	var done := 0
	for entry: Dictionary in files:
		var problem := _copy(from.path_join(entry.path), to.path_join(entry.path))
		if problem != "":
			return problem
		done += int(entry.bytes)
		progress.emit(package_id, done, total)
	# Die Signatur kommt zuletzt: Bricht das Kopieren ab, beginnt der nächste Start von vorn.
	for name: String in ["manifest.json", "manifest.sig"]:
		var problem := _copy(from.path_join(name), to.path_join(name))
		if problem != "":
			return problem
	return ""


static func _copy(from: String, to: String) -> String:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	var source := FileAccess.open(from, FileAccess.READ)
	var target := FileAccess.open(to, FileAccess.WRITE)
	if source == null or target == null:
		return "%s lässt sich nicht kopieren" % from.get_file()
	while source.get_position() < source.get_length():
		target.store_buffer(source.get_buffer(COPY_BLOCK))
	target.close()
	return "" if target.get_error() in [OK, ERR_FILE_EOF] or FileAccess.get_size(to) == source.get_length() else "Zu wenig Speicherplatz"


static func _clear(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder):
		_clear(folder.path_join(name))
		DirAccess.remove_absolute(folder.path_join(name))


func remove(package_id: StringName) -> Error:
	if package_id == _mounted:
		return ERR_BUSY
	_clear(INSTALLED.path_join(package_id))
	return OK
