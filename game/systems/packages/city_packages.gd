extends TvPackageApi
## Stadtpakete: mitgelieferte unter res://packages/<Paket>/ und geladene unter user://packages/<Paket>/.
##
## Mitgelieferte werden beim ersten Einbinden nach user://packages/ kopiert, weil SQLite und Godots Pack-Lader echte
## Dateien brauchen. Downloads landen zuerst in user://downloads/<Paket>/ und werden erst nach vollständiger Prüfung
## übernommen. Vor jedem Einbinden prüft der TvPackageVerifier Signatur und Prüfsummen.

const Downloader := preload("res://systems/packages/downloader.gd")

const BUNDLED := "res://packages"
const LIST := "res://packages/pakete.txt"
const INSTALLED := "user://packages"
const DOWNLOADS := "user://downloads"
const PUBLIC_KEY := "res://core/paket-schluessel.pub"
const COPY_BLOCK := 1 << 20
const ID := "^[a-z0-9]+(-[a-z0-9]+)*$"

## Für Tests: anderer Ablageort und anderer Schlüssel als die der App.
var bundled_root := BUNDLED
var installed_root := INSTALLED
var downloads_root := DOWNLOADS
var public_key_path := PUBLIC_KEY

## Seit dem Programmstart eingebundene Pakete. Godot kann ein Asset-Pack nicht wieder lösen, jedes hat aber eigene Pfade.
var _mounted: Dictionary[StringName, bool] = {}
var _thread: Thread
var _job: Downloader
var _loading := &""
var _pending_applied := false


static func platform() -> String:
	return "android" if OS.has_feature("android") else "windows"


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _thread:
		_job.cancelled = true
		_thread.wait_to_finish()


func installed() -> Array[Dictionary]:
	_apply_pending()
	var ids := _folders(bundled_root)
	# Die Liste gilt zusätzlich, falls sich der Ordner in einem Export nicht auflisten lässt.
	if bundled_root == BUNDLED and FileAccess.file_exists(LIST):
		for id in FileAccess.get_file_as_string(LIST).split("\n", false):
			if not ids.has(id):
				ids.append(id)
	for id in _folders(installed_root):
		if not ids.has(id):
			ids.append(id)
	ids.sort()
	var out: Array[Dictionary] = []
	for id in ids:
		var shipped := _manifest(bundled_root.path_join(id))
		var local := _manifest(installed_root.path_join(id))
		var newer := not local.is_empty() and (shipped.is_empty() or TvPackageVerifier.older(shipped.version, local.version))
		var manifest := local if newer else shipped
		if manifest.is_empty():
			continue
		out.append({"package_id": manifest.package_id, "version": manifest.version, "title": manifest.title, "city": manifest.city.name, "epoch": manifest.epoch.label,
			"bytes": int(manifest.sizes["%s_bytes" % platform()]), "fictional": manifest.city.fictional, "attribution": manifest.attribution,
			"source": "geladen" if newer else "mitgeliefert"})
	return out


## Unterordner, leer wenn es den Ordner nicht gibt.
static func _folders(folder: String) -> PackedStringArray:
	return DirAccess.get_directories_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray()


static func _manifest(folder: String) -> Dictionary:
	var path := folder.path_join("manifest.json")
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary and data.has("package_id") and data.has("version") else {}


## Fahrzeugprofile eines Pakets, ohne es einzubinden.
func vehicles(package_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var folder := (installed_root if _current(package_id) else bundled_root).path_join(package_id)
	for entry: Dictionary in _manifest(folder).get("files", []):
		if (entry.path as String).begins_with("vehicles/") and (entry.path as String).ends_with(".json"):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(entry.path)))
			if data is Dictionary:
				out.append(data)
	return out


## Wahr, wenn das Paket im Datenordner gilt: Es ist neuer als das mitgelieferte oder dieselbe Fassung.
## Nach einem Update der App liegt dort noch das alte Paket, bis die Stadt geöffnet wird.
func _current(package_id: StringName) -> bool:
	var from := bundled_root.path_join(package_id)
	var to := installed_root.path_join(package_id)
	var shipped := _manifest(from)
	var local := _manifest(to)
	if local.is_empty() or shipped.is_empty():
		return not local.is_empty()
	return TvPackageVerifier.older(shipped.version, local.version) or (local.version == shipped.version
		and FileAccess.get_file_as_bytes(to.path_join("manifest.sig")) == FileAccess.get_file_as_bytes(from.path_join("manifest.sig")))


func _key() -> CryptoKey:
	var key := CryptoKey.new()
	return key if key.load_from_string(FileAccess.get_file_as_string(public_key_path), true) == OK else null


static func _valid_id(package_id: String) -> bool:
	return RegEx.create_from_string(ID).search(package_id) != null


# --- Herunterladen -----------------------------------------------------------------------------------------------------

func fetch_catalog(url: String) -> void:
	if _busy():
		catalog_received.emit([] as Array[Dictionary], "Es läuft schon ein Download")
		return
	var known := {}
	for entry in installed():
		known[entry.package_id] = entry.version
	var job := Downloader.new()
	_start(job, _catalog.bind(job, url, known, platform()))


func install(package_id: StringName, source_url: String) -> void:
	if not _valid_id(package_id):
		finished.emit(package_id, "Ungültige Paketkennung")
		return
	if _busy():
		finished.emit(package_id, "Es läuft schon ein Download")
		return
	var key := _key()
	if key == null:
		finished.emit(package_id, "Der Prüfschlüssel der App fehlt")
		return
	var present := ""
	for entry in installed():
		if entry.package_id == package_id:
			present = entry.version
	_loading = package_id
	var base := source_url if source_url.ends_with("/") else source_url + "/"
	var job := Downloader.new()
	_start(job, _download.bind(job, String(package_id), base, key, platform(), present))


func _busy() -> bool:
	if _thread and not _thread.is_alive():
		_thread.wait_to_finish()
		_thread = null
	return _thread != null


func _start(job: Downloader, work: Callable) -> void:
	_job = job
	_thread = Thread.new()
	_thread.start(work)


func cancel(package_id: StringName) -> void:
	if _job and (package_id == _loading or package_id == &""):
		_job.cancelled = true


func loading() -> StringName:
	return _loading


## Wartet, bis ein laufender Download beendet ist. Nur für Tests und beim Beenden.
func wait() -> void:
	if _thread:
		_thread.wait_to_finish()
		_thread = null


## Läuft im Faden.
func _catalog(job: Downloader, url: String, known: Dictionary, system: String) -> void:
	var out: Array[Dictionary] = []
	var answer := job.fetch(url)
	var error: String = answer.error
	if error == "":
		var data: Variant = JSON.parse_string((answer.data as PackedByteArray).get_string_from_utf8())
		if not data is Dictionary or data.get("format") != "tramverse.catalog" or not data.get("packages") is Array:
			error = "Das ist kein Tramverse-Paketverzeichnis"
		else:
			for item: Variant in data.packages:
				if not item is Dictionary or not _valid_id(String(item.get("package_id", ""))):
					continue
				var id := String(item.package_id)
				var needs: Variant = item.get("compatibility")
				var problem := TvPackageVerifier.compatible(needs) if needs is Dictionary else "Angaben zur Verträglichkeit fehlen"
				var sizes: Variant = item.get("sizes", {})
				out.append({"package_id": id, "version": String(item.get("version", "")), "title": String(item.get("title", id)),
					"city": String(item.get("city", "")), "epoch": String(item.get("epoch", "")),
					"bytes": int(sizes.get("%s_bytes" % system, 0)) if sizes is Dictionary else 0,
					"base_url": Downloader.resolve(url, String(item.get("base_url", ""))), "installed": known.get(id, ""),
					"partial_bytes": partial_bytes(id), "problem": problem})
	_report_catalog.call_deferred(out, error)


func _report_catalog(entries: Array[Dictionary], error: String) -> void:
	_finish_thread()
	catalog_received.emit(entries, error)


## Bereits geladene Bytes eines angefangenen Downloads.
func partial_bytes(package_id: String) -> int:
	var total := 0
	var folder := downloads_root.path_join(package_id)
	for path in _files(folder):
		if not path.get_file().begins_with("manifest."):
			var file := FileAccess.open(path, FileAccess.READ)
			total += file.get_length() if file else 0
	return total


## Läuft im Faden.
func _download(job: Downloader, package_id: String, base: String, key: CryptoKey, system: String, present: String) -> void:
	var error := _fetch_package(job, package_id, base, key, system, present)
	_report.call_deferred(package_id, error)


func _fetch_package(job: Downloader, package_id: String, base: String, key: CryptoKey, system: String, present: String) -> String:
	var manifest_answer := job.fetch(base + "manifest.json")
	if manifest_answer.error != "":
		return manifest_answer.error
	var signature_answer := job.fetch(base + "manifest.sig")
	if signature_answer.error != "":
		return signature_answer.error
	var raw: PackedByteArray = manifest_answer.data
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(raw)
	if not Crypto.new().verify(HashingContext.HASH_SHA256, context.finish(), signature_answer.data, key):
		return "Signatur ist ungültig, das Paket stammt nicht vom Herausgeber dieser App"
	var manifest: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not manifest is Dictionary or manifest.get("format") != "tramverse.package-manifest":
		return "Manifest hat ein unbekanntes Format"
	if manifest.package_id != package_id:
		return "Unter dieser Adresse liegt ein anderes Paket (%s)" % manifest.package_id
	var mismatch := TvPackageVerifier.compatible(manifest.compatibility)
	if mismatch != "":
		return mismatch
	if present != "" and TvPackageVerifier.older(manifest.version, present):
		return "Version %s ist älter als die vorhandene %s" % [manifest.version, present]
	var folder := downloads_root.path_join(package_id)
	var wanted: Array = manifest.files.filter(func(f: Dictionary) -> bool: return f.platform in ["all", system])
	var total := 0
	for entry: Dictionary in wanted:
		if not Downloader.safe_path(entry.path):
			return "Unzulässiger Dateiname im Manifest: %s" % entry.path
		total += int(entry.bytes)
	_prune(folder, wanted)
	var done := 0
	var last := [0]
	for entry: Dictionary in wanted:
		var before := done
		var problem := job.file(base + entry.path, folder.path_join(entry.path), int(entry.bytes), entry.sha256, func(bytes: int) -> void:
			var now := Time.get_ticks_msec()
			if now - last[0] > 100:
				last[0] = now
				_report_progress.call_deferred(package_id, before + bytes, total))
		if problem != "":
			return problem
		done += int(entry.bytes)
		_report_progress.call_deferred(package_id, done, total)
	for pair: Array in [["manifest.json", raw], ["manifest.sig", signature_answer.data]]:
		var file := FileAccess.open(folder.path_join(pair[0]), FileAccess.WRITE)
		if file == null:
			return "Zielordner ist nicht beschreibbar"
		file.store_buffer(pair[1])
		file.close()
	var problem := TvPackageVerifier.verify(folder, key, system)
	if problem != "":
		return problem
	FileAccess.open(downloads_root.path_join(package_id + ".bereit"), FileAccess.WRITE).store_string(manifest.version)
	return ""


## Entfernt aus dem Zwischenordner, was nicht zu dieser Fassung gehört, sonst lehnt die Prüfung sie ab.
func _prune(folder: String, wanted: Array) -> void:
	var keep := {}
	for entry: Dictionary in wanted:
		keep[folder.path_join(entry.path)] = true
		keep[folder.path_join(entry.path) + ".part"] = true
	for path in _files(folder):
		if not keep.has(path):
			DirAccess.remove_absolute(path)


static func _files(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(folder):
		return out
	for name in DirAccess.get_files_at(folder):
		out.append(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder):
		out.append_array(_files(folder.path_join(name)))
	return out


func _report_progress(package_id: String, done: int, total: int) -> void:
	progress.emit(StringName(package_id), done, total)


func _finish_thread() -> void:
	if _thread:
		_thread.wait_to_finish()
		_thread = null
	_job = null


func _report(package_id: String, error: String) -> void:
	_finish_thread()
	_loading = &""
	if error == "":
		_apply_pending()
	finished.emit(StringName(package_id), error)


## Fertig geprüfte Downloads übernehmen. Ein eingebundenes Paket wird erst beim nächsten Start ersetzt.
func _apply_pending() -> void:
	if not DirAccess.dir_exists_absolute(downloads_root):
		return
	for name in DirAccess.get_files_at(downloads_root):
		if not name.ends_with(".bereit"):
			continue
		var id := name.trim_suffix(".bereit")
		if not _valid_id(id) or _mounted.has(StringName(id)) or StringName(id) == _loading:
			continue
		var from := downloads_root.path_join(id)
		var to := installed_root.path_join(id)
		if DirAccess.dir_exists_absolute(from):
			_clear(to)
			DirAccess.remove_absolute(to)
			DirAccess.make_dir_recursive_absolute(installed_root)
			DirAccess.rename_absolute(from, to)
		DirAccess.remove_absolute(downloads_root.path_join(name))


## true, wenn eine neue Fassung bereitliegt und auf den nächsten Start wartet.
func waits_for_restart(package_id: StringName) -> bool:
	return _mounted.has(package_id) and FileAccess.file_exists(downloads_root.path_join(String(package_id) + ".bereit"))


# --- Prüfen, Einbinden, Entfernen ---------------------------------------------------------------------------------------

func verify(package_id: StringName) -> String:
	var key := _key()
	if key == null:
		return "Der Prüfschlüssel der App fehlt"
	var problem := _unpack(package_id)
	return problem if problem != "" else TvPackageVerifier.verify(installed_root.path_join(package_id), key, platform())


func mount(package_id: StringName) -> TvCityPackage:
	_apply_pending()
	var problem := verify(package_id)
	if problem != "":
		push_error("%s: %s" % [package_id, problem])
		finished.emit(package_id, problem)
		return null
	var folder := installed_root.path_join(package_id)
	if not _mounted.has(package_id):
		for entry: Dictionary in _manifest(folder).files:
			if entry.role == TvPackageVerifier.ROLE_ASSETS and entry.platform == platform():
				if not ProjectSettings.load_resource_pack(folder.path_join(entry.path), false):
					finished.emit(package_id, "%s lässt sich nicht einbinden" % entry.path)
					return null
		_mounted[package_id] = true
	var city := TvCityPackage.new()
	if city.open(folder, "res://city/%s/" % package_id) != OK:
		finished.emit(package_id, "Datenbank lässt sich nicht öffnen")
		return null
	finished.emit(package_id, "")
	return city


## Kopiert das mitgelieferte Paket, wenn es fehlt, neuer ist oder in anderer Fassung daliegt. Geladene, neuere Fassungen
## bleiben. Dateien der anderen Plattform bleiben weg.
func _unpack(package_id: StringName) -> String:
	var from := bundled_root.path_join(package_id)
	var to := installed_root.path_join(package_id)
	var manifest := _manifest(from)
	if _current(package_id):
		return ""
	if manifest.is_empty():
		return "Paket ist nicht vorhanden"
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
	if _mounted.has(package_id) or package_id == _loading:
		return ERR_BUSY
	if not _valid_id(package_id):
		return ERR_INVALID_PARAMETER
	for folder: String in [installed_root.path_join(package_id), downloads_root.path_join(package_id)]:
		_clear(folder)
		DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(downloads_root.path_join(String(package_id) + ".bereit"))
	return OK
