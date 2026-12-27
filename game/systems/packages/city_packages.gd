extends TvPackageApi
## Stadtpakete: geladene unter user://packages/<Paket>/, in Entwicklung und Tests auch mitgelieferte unter res://packages/<Paket>/.
##
## Die App bringt keine Stadt mit. Eine Stadt kommt als Archiv .tvpaket aus dem Netz oder aus einer Datei, Aufbau siehe
## tools/tramverse/catalog.py. Geholt wird nur, was der vorhandenen Fassung fehlt. Downloads landen zuerst in user://downloads/<Paket>/ und werden erst nach vollständiger Prüfung
## übernommen. Vor jedem Einbinden prüft der TvPackageVerifier Signatur und Prüfsummen.

const Downloader := preload("res://systems/packages/downloader.gd")
const ReleaseSource := preload("res://systems/packages/release_source.gd")

const BUNDLED := "res://packages"
const LIST := "res://packages/pakete.txt"
const INSTALLED := "user://packages"
const DOWNLOADS := "user://downloads"
const PUBLIC_KEY := "res://core/paket-schluessel.pub"
const COPY_BLOCK := 1 << 20
const MAGIC := "TVPAKET1"
const HEAD := 16
## So viel vom Anfang eines Archivs reicht üblicherweise für Manifest und Signatur.
const HEAD_GUESS := 1 << 16
## So viel Platz soll nach dem Laden frei bleiben.
const SPACE_LEFT := 50 << 20
## Vormerkung zum Entfernen beim nächsten Start.
const REMOVE_LATER := ".entfernen"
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
## Wartende Downloads: [Kennung, Adresse, Umfang]
var _queue: Array[Array] = []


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
		var shipped := _shipped(id)
		var local := _manifest(installed_root.path_join(id))
		var newer := not local.is_empty() and (shipped.is_empty() or TvPackageVerifier.older(shipped.version, local.version))
		var manifest := local if newer else shipped
		var folder := (installed_root if newer else bundled_root).path_join(id)
		if manifest.is_empty():
			continue
		out.append({"package_id": manifest.package_id, "version": manifest.version, "title": manifest.title, "city": manifest.city.name, "epoch": manifest.epoch.label,
			"bytes": _bytes(manifest, folder), "extra_bytes": _extra(manifest), "full": _is_full(manifest, folder), "content": content_key(manifest, platform()), "fictional": manifest.city.fictional, "attribution": manifest.attribution,
			"source": "geladen" if newer else "mitgeliefert"})
	return out


## Dateien des Pakets für diese Plattform in der Reihenfolge des Archivs: erst das Nötige, dann das Weglassbare.
static func _ordered(manifest: Dictionary, system: String) -> Array:
	var files: Array = manifest.files.filter(func(f: Dictionary) -> bool: return f.platform in ["all", system])
	return files.filter(func(f: Dictionary) -> bool: return not f.has("part")) + files.filter(func(f: Dictionary) -> bool: return f.has("part"))


## Kennzahl über den Inhalt, gleich wie content() in tools/tramverse/catalog.py.
static func content_key(manifest: Dictionary, system: String) -> String:
	var lines: Array = _ordered(manifest, system).map(func(f: Dictionary) -> String: return "%s %s\n" % [f.path, f.sha256])
	lines.sort()
	return "".join(lines).sha256_text()


static func _sum(files: Array) -> int:
	return files.reduce(func(total: int, f: Dictionary) -> int: return total + int(f.bytes), 0)


static func _bytes(manifest: Dictionary, folder: String) -> int:
	return _sum(_ordered(manifest, platform()).filter(func(f: Dictionary) -> bool: return not f.has("part") or FileAccess.file_exists(folder.path_join(f.path))))


## Größe des Teils, den man weglassen kann.
static func _extra(manifest: Dictionary) -> int:
	return _sum(_ordered(manifest, platform()).filter(func(f: Dictionary) -> bool: return f.has("part")))


static func _is_full(manifest: Dictionary, folder: String) -> bool:
	return _ordered(manifest, platform()).all(func(f: Dictionary) -> bool: return not f.has("part") or FileAccess.file_exists(folder.path_join(f.path)))


## Unterordner, leer wenn es den Ordner nicht gibt.
static func _folders(folder: String) -> PackedStringArray:
	return DirAccess.get_directories_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray()


static func _manifest(folder: String) -> Dictionary:
	var path := folder.path_join("manifest.json")
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary and data.has("package_id") and data.has("version") else {}


## Das mitgelieferte Paket, aber nur wenn es vollständig ist. Eine Hülle ohne Daten darf keinen Download verdecken.
func _shipped(package_id: String) -> Dictionary:
	var folder := bundled_root.path_join(package_id)
	var manifest := _manifest(folder)
	if manifest.is_empty() or not FileAccess.file_exists(folder.path_join("manifest.sig")):
		return {}
	for entry: Dictionary in manifest.files:
		if entry.platform in ["all", platform()] and not entry.has("part") and not FileAccess.file_exists(folder.path_join(entry.path)):
			return {}
	return manifest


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
	var shipped := _shipped(package_id)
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

## Freier Speicher dort, wo die Städte liegen, in Bytes.
func free_bytes() -> int:
	DirAccess.make_dir_recursive_absolute(installed_root)
	var folder := DirAccess.open(installed_root)
	return folder.get_space_left() if folder else 0


func fetch_catalog(url: String) -> void:
	if _busy():
		catalog_received.emit([] as Array[Dictionary], "Es läuft schon ein Download")
		return
	var job := Downloader.new()
	_start(job, _catalog.bind(job, url, installed(), platform()))


func install(package_id: StringName, source_url: String, full := true) -> void:
	if not _valid_id(package_id):
		finished.emit(package_id, "Ungültige Paketkennung")
		return
	if package_id == _loading or _queue.any(func(entry: Array) -> bool: return entry[0] == package_id):
		return
	_queue.append([package_id, source_url, full])
	_next()


func install_file(path: String) -> void:
	_queue.append([&"", path, true])
	_next()


## Beginnt mit dem nächsten wartenden Download, wenn gerade keiner läuft.
func _next() -> void:
	if _queue.is_empty() or _busy():
		return
	var entry: Array = _queue.pop_front()
	var key := _key()
	if key == null:
		finished.emit(entry[0], "Der Prüfschlüssel der App fehlt")
		return
	_loading = entry[0] if entry[0] != &"" else &"datei"
	var present := {}
	for item in installed():
		present[item.package_id] = item.version
	var job := Downloader.new()
	_start(job, _download.bind(job, String(entry[0]), entry[1], entry[2], key, platform(), present))


func _busy() -> bool:
	return _thread != null


func _start(job: Downloader, work: Callable) -> void:
	_job = job
	_thread = Thread.new()
	_thread.start(work)


func cancel(package_id: StringName) -> void:
	for entry in _queue.duplicate():
		if entry[0] == package_id or package_id == &"":
			_queue.erase(entry)
	if _job and (package_id == _loading or package_id == &""):
		_job.cancelled = true


func loading() -> StringName:
	return _loading


func waiting() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in _queue:
		out.append(entry[0])
	return out


## Wartet, bis ein laufender Download beendet ist. Nur für Tests und beim Beenden.
func wait() -> void:
	if _thread:
		_thread.wait_to_finish()
		_thread = null


## Läuft im Faden. Ohne url zählt das Verzeichnis der offiziellen Veröffentlichungen.
func _catalog(job: Downloader, url: String, present: Array[Dictionary], system: String) -> void:
	var out: Array[Dictionary] = []
	var answer := job.fetch(url) if url != "" else ReleaseSource.city_catalog(job)
	var base: String = answer.get("url", url)
	var error: String = answer.error
	if error == "":
		var data: Variant = JSON.parse_string((answer.data as PackedByteArray).get_string_from_utf8())
		if not data is Dictionary or data.get("format") != "tramverse.catalog" or not data.get("packages") is Array:
			error = "Das ist kein Tramverse-Paketverzeichnis"
		else:
			for item: Variant in data.packages:
				if not item is Dictionary or not _valid_id(String(item.get("package_id", ""))) or not item.get("archives") is Dictionary or not item.archives.get(system) is Dictionary:
					continue
				var id := String(item.package_id)
				var file: Dictionary = item.archives[system]
				var needs: Variant = item.get("compatibility")
				var problem := TvPackageVerifier.compatible(needs) if needs is Dictionary else "Angaben zur Verträglichkeit fehlen"
				var had: Array = present.filter(func(entry: Dictionary) -> bool: return entry.package_id == id)
				out.append({"package_id": id, "version": String(item.get("version", "")), "title": String(item.get("title", id)),
					"city": String(item.get("city", "")), "epoch": String(item.get("epoch", "")), "bytes": int(file.get("bytes", 0)), "base_bytes": int(file.get("base_bytes", 0)),
					"url": Downloader.resolve(base, String(file.get("url", ""))), "content": String(file.get("content", "")),
					"installed": had[0].version if had else "", "current": not had.is_empty() and had[0].content == file.get("content", ""),
					"partial_bytes": partial_bytes(id), "problem": problem})
	_report_catalog.call_deferred(out, error)


func _report_catalog(entries: Array[Dictionary], error: String) -> void:
	_finish_thread()
	catalog_received.emit(entries, error)
	_next()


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
func _download(job: Downloader, package_id: String, source: String, full: bool, key: CryptoKey, system: String, present: Dictionary) -> void:
	var result := _fetch_package(job, package_id, source, full, key, system, present)
	_report.call_deferred(result[0], result[1])


## Anfang eines Archivs: {manifest, raw, signature, error}
func _read_head(job: Downloader, source: String, remote: bool, key: CryptoKey) -> Dictionary:
	var read := func(count: int) -> Dictionary:
		if remote:
			return job.fetch(source, count)
		var file := FileAccess.open(source, FileAccess.READ)
		return {"data": file.get_buffer(count), "error": ""} if file else {"data": PackedByteArray(), "error": "Die Datei lässt sich nicht öffnen"}
	var answer: Dictionary = read.call(HEAD_GUESS)
	if answer.error != "":
		return answer
	var head: PackedByteArray = answer.data
	if head.size() < HEAD or head.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		return {"error": "Das ist kein Tramverse-Stadtpaket"}
	var manifest_end := HEAD + head.decode_u32(8)
	var end := manifest_end + head.decode_u32(12)
	if end > Downloader.SMALL_LIMIT:
		return {"error": "Das ist kein Tramverse-Stadtpaket"}
	if head.size() < end:
		answer = read.call(end)
		if answer.error != "":
			return answer
		head = answer.data
		if head.size() < end:
			return {"error": "Das Stadtpaket ist unvollständig"}
	var raw := head.slice(HEAD, manifest_end)
	var signature := head.slice(manifest_end, end)
	if not TvPackageVerifier.signed(raw, signature, key):
		return {"error": "Signatur ist ungültig, das Paket stammt nicht vom Herausgeber dieser App"}
	var manifest: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not manifest is Dictionary or manifest.get("format") != "tramverse.package-manifest":
		return {"error": "Manifest hat ein unbekanntes Format"}
	return {"manifest": manifest, "raw": raw, "signature": signature, "end": end, "error": ""}


## Ergebnis: [Paketkennung, Fehlertext]
func _fetch_package(job: Downloader, package_id: String, source: String, full: bool, key: CryptoKey, system: String, present: Dictionary) -> Array:
	var remote := source.begins_with("http://") or source.begins_with("https://")
	var head := _read_head(job, source, remote, key)
	if head.error != "":
		return [package_id, head.error]
	var manifest: Dictionary = head.manifest
	if package_id == "":
		package_id = manifest.package_id
		if not _valid_id(package_id):
			return ["", "Ungültige Paketkennung"]
	elif manifest.package_id != package_id:
		return [package_id, "Unter dieser Adresse liegt ein anderes Paket (%s)" % manifest.package_id]
	return [package_id, _fetch_files(job, package_id, source, remote, head, full, key, system, present.get(package_id, ""))]


func _fetch_files(job: Downloader, package_id: String, source: String, remote: bool, head: Dictionary, full: bool, key: CryptoKey, system: String, present: String) -> String:
	var manifest: Dictionary = head.manifest
	var mismatch := TvPackageVerifier.compatible(manifest.compatibility)
	if mismatch != "":
		return mismatch
	if present != "" and TvPackageVerifier.older(manifest.version, present):
		return "Version %s ist älter als die vorhandene %s" % [manifest.version, present]
	var folder := downloads_root.path_join(package_id)
	var wanted: Array[Dictionary] = []
	var offset: int = head.end
	for entry: Dictionary in _ordered(manifest, system):
		if not Downloader.safe_path(entry.path):
			return "Unzulässiger Dateiname im Manifest: %s" % entry.path
		if full or not entry.has("part"):
			wanted.append({"path": entry.path, "target": folder.path_join(entry.path), "bytes": int(entry.bytes), "sha256": entry.sha256, "offset": offset})
		offset += int(entry.bytes)
	if not remote and FileAccess.get_size(source) != offset:
		return "Die Datei ist unvollständig oder gehört zu einem anderen Gerät (Android oder Windows)"
	_prune(folder, wanted)
	var total := _sum(wanted)
	var ready := _reuse(package_id, wanted)
	var missing := wanted.filter(func(piece: Dictionary) -> bool: return not ready.has(piece.path))
	var space := free_bytes()
	if space > 0 and _sum(missing) + SPACE_LEFT > space:
		return "Zu wenig Speicherplatz: %d MB nötig, %d MB frei" % [ceili((_sum(missing) + SPACE_LEFT) / 1e6), floori(space / 1e6)]
	# Zusammenhängende Stücke kommen in einem Zug.
	var runs: Array[Array] = []
	for piece: Dictionary in missing:
		if runs.is_empty() or runs[-1][-1].offset + runs[-1][-1].bytes != piece.offset:
			runs.append([])
		runs[-1].append(piece)
	var done := total - _sum(missing)
	var last := [0]
	for run: Array in runs:
		var before := done
		var got := func(bytes: int) -> void:
			var now := Time.get_ticks_msec()
			if now - last[0] > 100:
				last[0] = now
				_report_progress.call_deferred(package_id, before + bytes, total)
		var problem := job.stream(source, run, got) if remote else _extract(job, source, run, got)
		if problem != "":
			return problem
		done += _sum(run)
		_report_progress.call_deferred(package_id, done, total)
	for pair: Array in [["manifest.json", head.raw], ["manifest.sig", head.signature]]:
		var file := FileAccess.open(folder.path_join(pair[0]), FileAccess.WRITE)
		if file == null:
			return "Zielordner ist nicht beschreibbar"
		file.store_buffer(pair[1])
		file.close()
	var problem := TvPackageVerifier.verify(folder, key, system)
	if problem != "":
		return problem
	FileAccess.open(downloads_root.path_join(package_id + ".bereit"), FileAccess.WRITE).store_string(manifest.version)
	_report_progress.call_deferred(package_id, total, total)
	return ""


## Was schon da ist: fertige Dateien eines angefangenen Downloads und unveränderte aus der installierten Fassung.
func _reuse(package_id: String, wanted: Array[Dictionary]) -> Dictionary:
	var ready := {}
	var old := installed_root.path_join(package_id)
	var had := {}
	for entry: Dictionary in _manifest(old).get("files", []):
		had[entry.path] = entry.sha256
	for piece in wanted:
		if FileAccess.file_exists(piece.target) and Downloader.matches(piece.target, piece.sha256):
			ready[piece.path] = true
		elif had.get(piece.path, "") == piece.sha256 and _copy(old.path_join(piece.path), piece.target) == "" and Downloader.matches(piece.target, piece.sha256):
			ready[piece.path] = true
	return ready


## Holt Stücke aus einem Archiv auf dem Gerät.
func _extract(job: Downloader, source: String, pieces: Array, got: Callable) -> String:
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		return "Die Datei lässt sich nicht öffnen"
	var done := 0
	for piece: Dictionary in pieces:
		DirAccess.make_dir_recursive_absolute(String(piece.target).get_base_dir())
		var target := FileAccess.open(piece.target, FileAccess.WRITE)
		if target == null:
			return "Zielordner ist nicht beschreibbar"
		file.seek(piece.offset)
		var left: int = piece.bytes
		while left > 0:
			if job.cancelled:
				return "Angehalten"
			var block := file.get_buffer(mini(left, COPY_BLOCK))
			if block.is_empty():
				return "Die Datei ist unvollständig"
			target.store_buffer(block)
			if target.get_error() != OK:
				return "Zu wenig Speicherplatz"
			left -= block.size()
			done += block.size()
			got.call(done)
		target.close()
		if not Downloader.matches(piece.target, piece.sha256):
			DirAccess.remove_absolute(piece.target)
			return "Die Prüfsumme stimmt nicht, die Datei ist beschädigt"
	return ""


## Entfernt aus dem Zwischenordner, was nicht zu dieser Fassung gehört, sonst lehnt die Prüfung sie ab.
func _prune(folder: String, wanted: Array[Dictionary]) -> void:
	var keep := {}
	for piece in wanted:
		keep[piece.target] = true
		keep[piece.target + ".part"] = true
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
	_next()


## Fertig geprüfte Downloads übernehmen. Ein eingebundenes Paket wird erst beim nächsten Start ersetzt.
func _apply_pending() -> void:
	if not DirAccess.dir_exists_absolute(downloads_root):
		return
	for name in DirAccess.get_files_at(downloads_root):
		if name.ends_with(REMOVE_LATER):
			var gone := name.trim_suffix(REMOVE_LATER)
			if _valid_id(gone) and not _mounted.has(StringName(gone)) and StringName(gone) != _loading:
				remove(gone)
			continue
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


func removed_at_restart(package_id: StringName) -> bool:
	return _mounted.has(package_id) and FileAccess.file_exists(downloads_root.path_join(String(package_id) + REMOVE_LATER))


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
		for entry: Dictionary in _ordered(_manifest(folder), platform()):
			if entry.role == TvPackageVerifier.ROLE_ASSETS:
				# Das scharfe Luftbild ersetzt das grobe. Der Verifier lässt dabei nur Dateien dieser Stadt zu.
				if entry.has("part") and not FileAccess.file_exists(folder.path_join(entry.path)):
					continue
				if not ProjectSettings.load_resource_pack(folder.path_join(entry.path), entry.has("part")):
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
	var manifest := _shipped(package_id)
	if _current(package_id):
		return ""
	if manifest.is_empty():
		return "Paket ist nicht vorhanden"
	_clear(to)
	var files: Array = manifest.files.filter(func(f: Dictionary) -> bool: return f.platform in ["all", platform()])
	var total := int(manifest.sizes["%s_bytes" % platform()])
	var done := 0
	for entry: Dictionary in files:
		if entry.has("part") and not FileAccess.file_exists(from.path_join(entry.path)):
			continue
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
	if not _valid_id(package_id):
		return ERR_INVALID_PARAMETER
	if _mounted.has(package_id) and package_id != _loading:
		DirAccess.make_dir_recursive_absolute(downloads_root)
		FileAccess.open(downloads_root.path_join(String(package_id) + REMOVE_LATER), FileAccess.WRITE).store_string("")
	if _mounted.has(package_id) or package_id == _loading:
		return ERR_BUSY
	for folder: String in [installed_root.path_join(package_id), downloads_root.path_join(package_id)]:
		_clear(folder)
		DirAccess.remove_absolute(folder)
	for ending: String in [".bereit", REMOVE_LATER]:
		if FileAccess.file_exists(downloads_root.path_join(String(package_id) + ending)):
			DirAccess.remove_absolute(downloads_root.path_join(String(package_id) + ending))
	return OK
