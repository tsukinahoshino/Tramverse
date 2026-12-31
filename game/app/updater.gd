class_name TvUpdater
extends RefCounted
## Sucht über HTTPS auf GitHub nach einer neueren App, lädt sie und übergibt sie dem Installationsprogramm des Systems.
##
## Angenommen wird nur, was im signierten Verzeichnis der Veröffentlichung steht und dessen SHA-256 stimmt. Die Suche beim Start
## lädt eine neue Fassung gleich mit. Installiert wird nie von selbst: Unter Windows öffnet sich das Setup, unter Android die Nachfrage des Systems.

signal changed()
## Das Installationsprogramm läuft, die App soll sich beenden.
signal closing()

const Downloader := preload("res://systems/packages/downloader.gd")
const ReleaseSource := preload("res://systems/packages/release_source.gd")
const PUBLIC_KEY := "res://core/paket-schluessel.pub"
const FOLDER := "user://update"
## Von selbst wird höchstens alle 15 Minuten gefragt.
const PAUSE_S := 15 * 60
const UNINSTALLER := "Deinstallieren.exe"

enum State { IDLE, CHECKING, CURRENT, FOUND, LOADING, READY, FAILED }

var settings: TvSettings
var state := State.IDLE
## Gefundene Fassung: version, page, file {url, bytes, sha256}
var offer := {}
var message := ""
var done := 0

## Für Tests: andere Adresse, anderer Schlüssel, anderer Ordner, ohne Zwang zu HTTPS.
var list_url := ReleaseSource.LIST
var public_key_path := PUBLIC_KEY
var folder := FOLDER
var https_only := true
var version := ReleaseSource.app_version()
var kind := own_kind()

var _thread: Thread
var _job: Downloader
var _by_itself := false       # Die laufende Suche kam vom Start, ein Fund wird gleich geladen.


## Welche Datei zu dieser Installation gehört, leer wenn es keine gibt.
static func own_kind() -> String:
	if OS.has_feature("android"):
		return "android-arm64"
	if OS.has_feature("windows") and not OS.has_feature("editor"):
		return "windows-x64-setup" if FileAccess.file_exists(OS.get_executable_path().get_base_dir().path_join(UNINSTALLER)) else "windows-x64-msi"
	return ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _thread:
		_job.cancelled = true
		_thread.wait_to_finish()


## Beim Start: nur wenn eingeschaltet und die letzte Nachfrage lange genug her ist.
func check_now_and_then() -> void:
	var now := int(Time.get_unix_time_from_system())
	if settings.auto_update and kind != "" and absi(now - settings.update_checked) > PAUSE_S:
		check()
		_by_itself = true


func check() -> void:
	if _thread:
		return
	_by_itself = false
	state = State.CHECKING
	message = ""
	offer = {}
	_start(_look)


func load_file() -> void:
	if _thread or offer.is_empty() or offer.file.is_empty():
		return
	_clean(path().get_file())
	state = State.LOADING
	done = 0
	message = ""
	_start(_load)


func cancel() -> void:
	if _job:
		_job.cancelled = true


## Pfad der geladenen Datei.
func path() -> String:
	return folder.path_join(String(offer.file.url).get_file())


## Öffnet das Installationsprogramm. Die Datei wird davor noch einmal geprüft.
func install() -> void:
	if state != State.READY:
		return
	if not Downloader.matches(path(), offer.file.sha256):
		DirAccess.remove_absolute(path())
		_fail("Die geladene Datei ist beschädigt. Bitte noch einmal laden.")
		return
	var error := OS.shell_open(ProjectSettings.globalize_path(path()))
	if error != OK:
		OS.shell_open(offer.page)
		_fail("Das Installationsprogramm ließ sich nicht öffnen. Im Browser liegt dieselbe Fassung zum Herunterladen.")
		return
	if OS.has_feature("windows"):
		closing.emit()


func _start(work: Callable) -> void:
	_job = Downloader.new()
	_job.https_only = https_only
	_thread = Thread.new()
	_thread.start(work.bind(_job))
	changed.emit()


func _join() -> void:
	if _thread:
		_thread.wait_to_finish()
	_thread = null
	_job = null


func _fail(text: String) -> void:
	state = State.FAILED
	message = text
	changed.emit()


## Läuft im Faden.
func _look(job: Downloader) -> void:
	_looked.call_deferred(_find(job))


## {error} oder {} ohne neuere Fassung oder das Angebot.
func _find(job: Downloader) -> Dictionary:
	var answer := job.fetch(list_url)
	if answer.error != "":
		return {"error": answer.error}
	var list := (answer.data as PackedByteArray).get_string_from_utf8()
	var json := JSON.new()
	if json.parse(list) != OK or not json.data is Array:
		return {"error": "Die Antwort von GitHub ist unvollständig oder keine Liste der Veröffentlichungen"}
	for release in ReleaseSource.releases(list):
		if not ReleaseSource.newer(release.version, version):
			return {}
		if release.signature == "":
			continue
		var catalog := job.fetch(release.catalog)
		var signature := job.fetch(release.signature)
		if catalog.error != "" or signature.error != "":
			return {"error": catalog.error if catalog.error != "" else signature.error}
		var key := CryptoKey.new()
		if key.load_from_string(FileAccess.get_file_as_string(public_key_path), true) != OK:
			return {"error": "Der Prüfschlüssel der App fehlt"}
		if not TvPackageVerifier.signed(catalog.data, signature.data, key):
			return {"error": "Das Verzeichnis auf GitHub trägt keine gültige Signatur, das Update wird nicht angeboten"}
		var data: Variant = JSON.parse_string((catalog.data as PackedByteArray).get_string_from_utf8())
		if not data is Dictionary or not data.get("app") is Dictionary or not data.app.get("files") is Dictionary:
			continue
		# Die Angabe im signierten Teil zählt, nicht der Name der Veröffentlichung.
		var found := String(data.app.get("version", ""))
		if not ReleaseSource.newer(found, version):
			continue
		var file: Dictionary = data.app.files.get(kind, {})
		if not file.is_empty():
			file = {"url": Downloader.resolve(release.catalog, String(file.url)), "bytes": int(file.bytes), "sha256": String(file.sha256)}
			if not Downloader.safe_path(String(file.url).get_file()):
				return {"error": "Unzulässiger Dateiname im Verzeichnis"}
		return {"version": found, "page": release.page, "file": file}
	return {}


func _looked(result: Dictionary) -> void:
	_join()
	if result.has("error"):
		_fail(result.error)
		return
	settings.update_checked = int(Time.get_unix_time_from_system())
	settings.save_file()
	offer = result
	if offer.is_empty():
		state = State.CURRENT
		_clean()
	else:
		state = State.READY if not offer.file.is_empty() and Downloader.matches(path(), offer.file.sha256) else State.FOUND
	changed.emit()
	if _by_itself and state == State.FOUND:
		load_file()


## Läuft im Faden.
func _load(job: Downloader) -> void:
	var last := [0]
	DirAccess.make_dir_recursive_absolute(folder)
	var target := DirAccess.open(folder)
	var space := target.get_space_left() if target else 0
	if space > 0 and space < int(offer.file.bytes) * 2:
		_loaded.call_deferred("Zu wenig Speicherplatz: %d MB nötig, %d MB frei" % [ceili(offer.file.bytes * 2 / 1e6), floori(space / 1e6)])
		return
	_loaded.call_deferred(job.file(offer.file.url, path(), offer.file.bytes, offer.file.sha256, func(bytes: int) -> void:
		var now := Time.get_ticks_msec()
		if now - last[0] > 100:
			last[0] = now
			_moved.call_deferred(bytes)))


func _moved(bytes: int) -> void:
	done = bytes
	changed.emit()


func _loaded(error: String) -> void:
	_join()
	if error == "Angehalten":
		state = State.FOUND
		message = "Angehalten. Beim nächsten Mal geht es an dieser Stelle weiter."
		changed.emit()
	elif error != "":
		_fail(error)
	else:
		state = State.READY
		changed.emit()


## Räumt ältere Installationsdateien weg, die angefangene Datei keep bleibt.
func _clean(keep := "") -> void:
	if DirAccess.dir_exists_absolute(folder):
		for name in DirAccess.get_files_at(folder):
			if keep == "" or not name.begins_with(keep):
				DirAccess.remove_absolute(folder.path_join(name))
