extends "res://addons/gut/test.gd"
## Was nach einem Fehler erhalten bleiben muss: gespeicherte Stände, die installierte Stadt und ein gültiger Fahrplanstand.

const CityPackages := preload("res://systems/packages/city_packages.gd")
const Downloader := preload("res://systems/packages/downloader.gd")
const Field := preload("res://tests/unit/field.gd")
const FOLDER := "user://gut-sicher"
const ID := "gut-stadt"


func before_each() -> void:
	_wipe(FOLDER)
	DirAccess.make_dir_recursive_absolute(FOLDER)


func after_all() -> void:
	_wipe(FOLDER)


func _wipe(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name in DirAccess.get_directories_at(folder):
		_wipe(folder.path_join(name))
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_saving_keeps_the_previous_version() -> void:
	var path := FOLDER.path_join("stand.json")
	assert_eq(TvSafeFile.write(path, '{"fahrt": 1}'), OK)
	assert_eq(TvSafeFile.write(path, '{"fahrt": 2}'), OK)
	assert_eq(TvSafeFile.read_json(path).fahrt, 2.0)
	_write(path, '{"fahrt": ')
	assert_eq(TvSafeFile.read_json(path).fahrt, 1.0, "abgeschnittene Datei")
	DirAccess.remove_absolute(path)
	assert_eq(TvSafeFile.read_json(path).fahrt, 1.0, "Abbruch zwischen den Umbenennungen")
	TvSafeFile.remove(path)
	assert_eq(TvSafeFile.read_json(path), {})


func test_failed_save_leaves_the_file_alone() -> void:
	var path := FOLDER.path_join("stand.json")
	assert_eq(TvSafeFile.write(path, '{"fahrt": 1}'), OK)
	DirAccess.make_dir_recursive_absolute(path + TvSafeFile.NEW)      # hier lässt sich nichts schreiben
	assert_ne(TvSafeFile.write(path, '{"fahrt": 2}'), OK)
	assert_eq(FileAccess.get_file_as_string(path), '{"fahrt": 1}')


func test_config_falls_back_to_the_previous_version() -> void:
	var path := FOLDER.path_join("punkte.cfg")
	for points: int in [70, 90]:
		var file := ConfigFile.new()
		file.set_value("punkte", "a", points)
		assert_eq(TvSafeFile.write(path, file.encode_to_text()), OK)
	assert_eq(TvSafeFile.read_config(path).get_value("punkte", "a"), 90)
	_write(path, "")
	assert_eq(TvSafeFile.read_config(path).get_value("punkte", "a"), 70)


## Eine installierte Stadt und ein vorgemerkter Download, dessen Manifest nicht signiert ist.
func _pending(key_path: String) -> CityPackages:
	var packages := CityPackages.new()
	packages.installed_root = FOLDER.path_join("installiert")
	packages.downloads_root = FOLDER.path_join("downloads")
	packages.public_key_path = key_path
	_write(packages.installed_root.path_join(ID).path_join("stand"), "alt")
	_write(packages.downloads_root.path_join(ID).path_join("stand"), "neu")
	_write(packages.downloads_root.path_join(ID).path_join("manifest.json"), "{}")
	_write(packages.downloads_root.path_join(ID).path_join("manifest.sig"), "keine Signatur")
	_write(packages.downloads_root.path_join(ID + ".bereit"), "2.0.0")
	return packages


func test_without_the_key_nothing_replaces_the_installed_city() -> void:
	for checked: bool in [false, true]:
		var packages := _pending(FOLDER.path_join("fehlt.pub"))
		if checked:
			packages._checked[ID] = true
		var problems: Dictionary = packages._apply_pending()
		assert_string_contains(problems.get(ID, ""), "Prüfschlüssel")
		assert_eq(FileAccess.get_file_as_string(packages.installed_root.path_join(ID).path_join("stand")), "alt")
		assert_true(FileAccess.file_exists(packages.downloads_root.path_join(ID + ".bereit")), "der Download wartet")


func test_a_bad_signature_never_replaces_the_installed_city() -> void:
	var key_path := FOLDER.path_join("key.pub")
	_write(key_path, Crypto.new().generate_rsa(2048).save_to_string(true))
	var packages := _pending(key_path)
	var problems: Dictionary = packages._apply_pending()
	assert_string_contains(problems.get(ID, ""), "beschädigt")
	assert_eq(FileAccess.get_file_as_string(packages.installed_root.path_join(ID).path_join("stand")), "alt")


func test_impossible_timetable_progress_is_refused() -> void:
	var timetable: TvTimetableApi = Field.new().systems.timetable
	timetable.open_day("2026-06-02")
	var good := timetable.save_state()
	for progress: Variant in [[999, 0], [-1, 0], [0, 999], [0.5, 0], [0], "x"]:
		assert_eq(timetable.load_state({"progress": {"co-1": progress}, "delay": {"co-1": 5}}), ERR_INVALID_DATA, str(progress))
	assert_eq(timetable.load_state({}), ERR_INVALID_DATA)
	assert_eq(timetable.save_state(), good, "nichts übernommen")


## Antwortet einmal mit reply und schließt. Ergebnis von job.fetch().
func _fetch(reply: String) -> Dictionary:
	var server := TCPServer.new()
	assert_eq(server.listen(0, "127.0.0.1"), OK)
	var job := Downloader.new()
	job.https_only = false
	var thread := Thread.new()
	thread.start(job.fetch.bind("http://127.0.0.1:%d/x" % server.get_local_port()))
	var peer: StreamPeerTCP = null
	while thread.is_alive():
		if peer == null and server.is_connection_available():
			peer = server.take_connection()
		elif peer and peer.get_available_bytes() > 0:
			peer.get_data(peer.get_available_bytes())
			peer.put_data(reply.to_utf8_buffer())
			peer.disconnect_from_host()
			peer = null
		OS.delay_msec(5)
	var answer: Dictionary = thread.wait_to_finish()
	server.stop()
	return answer


func test_a_cut_off_answer_is_an_error() -> void:
	assert_eq(_fetch("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]").error, "")
	assert_ne(_fetch("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n[{").error, "")
	assert_ne(_fetch("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n10\r\n[{").error, "")
	assert_engine_error("STATUS_BODY")      # die Meldung der Engine zum abgebrochenen Stück


## Jede Stelle, an der die App beim Austauschen einer Stadt enden kann. Danach muss eine ganze Fassung an ihrem Platz liegen.
func test_an_exchange_can_stop_anywhere() -> void:
	var key_path := FOLDER.path_join("key.pub")
	_write(key_path, Crypto.new().generate_rsa(2048).save_to_string(true))
	var stand := func(folder: String) -> String: return FileAccess.get_file_as_string(folder.path_join("stand")) if FileAccess.file_exists(folder.path_join("stand")) else ""
	for step: int in 4:
		_wipe(FOLDER.path_join("installiert"))
		_wipe(FOLDER.path_join("downloads"))
		var packages := _pending(key_path)
		packages._checked[ID] = true
		var installed := packages.installed_root.path_join(ID)
		var download := packages.downloads_root.path_join(ID)
		var backup := packages.downloads_root.path_join(ID + CityPackages.BACKUP)
		if step >= 1:      # die alte Fassung liegt schon beiseite
			assert_eq(DirAccess.rename_absolute(installed, backup), OK)
		if step >= 2:      # die neue liegt schon an ihrem Platz
			assert_eq(DirAccess.rename_absolute(download, installed), OK)
		if step >= 3:      # die alte ist halb weggeräumt
			DirAccess.remove_absolute(backup.path_join("stand"))
		assert_eq(packages._apply_pending(), {}, "Abbruch nach Schritt %d" % step)
		assert_eq(stand.call(installed), "neu", "Abbruch nach Schritt %d" % step)
		assert_false(DirAccess.dir_exists_absolute(backup) or FileAccess.file_exists(download + ".bereit"), "nichts bleibt liegen")
