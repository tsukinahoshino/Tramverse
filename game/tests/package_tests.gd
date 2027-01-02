extends SceneTree
## Lädt, prüft, nutzt und entfernt ein Paket über den echten Paketverwalter. Den Server dazu startet
## tests/test_paketmanager.py, das auch die beschädigten Fassungen bereitstellt.
##
## godot --headless --path game --script res://tests/package_tests.gd -- <Abschnitt> <Basisadresse> <Arbeitsordner> <Prüfschlüssel>
## Abschnitte: laden, zentral und update (brauchen den Server), datei, offline und entfernen (ohne Server).

const PACKAGES := preload("res://systems/packages/city_packages.gd")
const ID := &"testfeld-synthetic"

var _packages: TvPackageApi
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FEHLER  ", what)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var base := args[1]
	var work := args[2]
	var made := PACKAGES.new()
	made.bundled_root = work.path_join("mitgeliefert")
	made.installed_root = work.path_join("installiert")
	made.downloads_root = work.path_join("downloads")
	made.public_key_path = args[3]
	_packages = made
	match args[0]:
		"laden":
			await _load(base)
		"datei":
			await _file(base)
		"zentral":
			await _central(base, work)
		"update":
			await _update(base, work, args[3])
		"offline":
			await _offline()
		"entfernen":
			_remove()
			_updated(work.path_join("fassungen"))
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


## Ein Ladevorgang bis zum Ende: [Fehlertext, gemeldete Stände]
func _install(url: String, id := ID, cancel_midway := false, full := true) -> Array:
	var seen: Array[Vector2i] = []
	var watch := func(_id: StringName, done: int, total: int) -> void:
		seen.append(Vector2i(done, total))
		if cancel_midway and done > 0 and done < total:
			_packages.cancel(id)
	_packages.progress.connect(watch)
	_packages.install.call_deferred(id, url, full)
	var result: Array = await _packages.finished
	_packages.progress.disconnect(watch)
	return [result[1], seen]


func _catalog(url: String) -> Array:
	_packages.fetch_catalog.call_deferred(url)
	return await _packages.catalog_received


func _load(base: String) -> void:
	_check(_packages.installed().is_empty(), "am Anfang ist nichts installiert")

	var answer: Array = await _catalog(base + "ok/verzeichnis.json")
	var entries: Array = answer[0]
	_check(answer[1] == "" and entries.size() == 1, "Verzeichnis mit einem Paket: %s" % [answer])
	if entries.size() != 1:
		return
	var entry: Dictionary = entries[0]
	_check(entry.package_id == String(ID) and entry.version == "0.2.0" and entry.problem == "" and entry.installed == "" and entry.bytes > 0,
		"Angaben im Verzeichnis: %s" % entry)
	var good: String = entry.url
	var name_of := good.get_file()
	_check(entry.base_bytes > 0 and entry.base_bytes <= entry.bytes and not entry.current, "Größen und Stand im Verzeichnis: %s" % entry)

	var broken: Array = await _install(base + "broken/" + name_of)
	_check("Prüfsumme" in broken[0], "veränderte Datei wird abgelehnt: %s" % broken[0])
	_check(_packages.installed().is_empty(), "nach der Ablehnung ist nichts installiert")
	_packages.remove(ID)

	var forged: Array = await _install(base + "forged/" + name_of)
	_check("Signatur" in forged[0], "verändertes Manifest wird abgelehnt: %s" % forged[0])
	_check(_packages.partial_bytes(String(ID)) == 0, "bei falscher Signatur wird keine Datei geladen")

	var stopped: Array = await _install(base + "slow/" + name_of, ID, true)
	var part := _packages.partial_bytes(String(ID))
	_check(stopped[0] == "Angehalten", "Anhalten meldet sich: %s" % stopped[0])
	_check(part > 0 and part < entry.bytes, "ein Teil liegt bereit: %d von %d Bytes" % [part, entry.bytes])
	_check(_packages.installed().is_empty(), "ein angefangener Download gilt nicht als installiert")

	var resumed: Array = await _install(good)
	var seen: Array = resumed[1]
	_check(resumed[0] == "", "Fortsetzen klappt: %s" % resumed[0])
	_check(not seen.is_empty() and seen[-1].x == seen[-1].y and seen[-1].y == entry.bytes, "Fortschritt endet bei der Gesamtgröße: %s" % [seen])
	_check(_packages.partial_bytes(String(ID)) == 0, "keine Reste nach dem Übernehmen")
	var now: Array = _packages.installed()
	_check(now.size() == 1 and now[0].source == "geladen" and now[0].version == "0.2.0", "installiert als geladen: %s" % [now])
	_check(_packages.verify(ID) == "", "Prüfung nach dem Laden: %s" % _packages.verify(ID))

	_check(now[0].content == entry.content, "Kennzahl des Inhalts stimmt mit dem Verzeichnis überein: %s, %s" % [now[0].content, entry.content])

	# Zwei Bestellungen auf einmal: Die zweite wartet und kommt danach dran.
	var seen_ids := []
	var note := func(id: StringName, _error: String) -> void: seen_ids.append(id)
	_packages.finished.connect(note)
	_packages.install(ID, good)
	_packages.install(&"noch-eine-stadt", good)
	_check(_packages.loading() == ID and _packages.waiting() == ([&"noch-eine-stadt"] as Array[StringName]), "die zweite Bestellung wartet: %s" % [_packages.waiting()])
	while seen_ids.size() < 2:
		await process_frame
	_packages.finished.disconnect(note)
	_check(seen_ids == [ID, &"noch-eine-stadt"], "Reihenfolge der Bestellungen: %s" % [seen_ids])
	_check(_packages.free_bytes() > 0, "freier Speicher ist bekannt")

	var older: Array = await _install(base + "old/" + name_of.replace("0.2.0", "0.1.0"))
	_check("älter" in older[0], "ältere Version wird abgelehnt: %s" % older[0])
	var other: Array = await _install(good, &"brandenburg-havel-current")
	_check("anderes Paket" in other[0], "falsche Kennung wird abgelehnt: %s" % other[0])

	var again: Array = await _catalog(base + "ok/verzeichnis.json")
	_check(again[0].size() == 1 and again[0][0].installed == "0.2.0" and again[0][0].current, "Verzeichnis kennt die installierte Version: %s" % [again])
	made_wait()


## Archiv vom Gerät: gutes, beschädigtes, für die andere Plattform und keines.
func _file(folder: String) -> void:
	_packages.remove(ID)
	var take := func(name: String) -> Array:
		_packages.install_file.call_deferred(folder.path_join(name))
		return await _packages.finished
	for pair: Array in [["kaputt.tvpaket", "Prüfsumme"], ["halb.tvpaket", "unvollständig"], ["android.tvpaket", "anderen Gerät"], ["text.tvpaket", "kein Tramverse"], ["gibt-es-nicht.tvpaket", "nicht öffnen"]]:
		var bad: Array = await take.call(pair[0])
		_check(pair[1] in bad[1], "%s wird abgelehnt: %s" % [pair[0], bad[1]])
	_check(_packages.installed().is_empty(), "nach den Ablehnungen ist nichts installiert")
	var good: Array = await take.call("gut.tvpaket")
	_check(good[0] == ID and good[1] == "", "Datei übernommen: %s" % [good])
	_check(_packages.verify(ID) == "", "Prüfung danach: %s" % _packages.verify(ID))
	made_wait()


## Suche nach einer neuen App gegen einen nachgestellten GitHub-Server.
func _update(base: String, work: String, key: String) -> void:
	var settings := TvSettings.new()
	var make := func(list: String) -> TvUpdater:
		var made := TvUpdater.new()
		made.settings = settings
		made.list_url = base + list
		made.public_key_path = key
		made.folder = work.path_join("update")
		made.version = "0.1.0-rc5"
		made.kind = "windows-x64-setup"
		made.https_only = false
		return made
	var until := func(updater: TvUpdater, busy: TvUpdater.State) -> void:
		while updater.state == busy:
			await process_frame
	var look := func(list: String) -> TvUpdater:
		var made: TvUpdater = make.call(list)
		made.check()
		await until.call(made, TvUpdater.State.CHECKING)
		return made
	var found: TvUpdater = await look.call("neu.json")
	_check(found.state == TvUpdater.State.FOUND and found.offer.version == "99.0.0", "neue Fassung gefunden: %s %s" % [found.offer, found.message])
	found.load_file()
	await until.call(found, TvUpdater.State.LOADING)
	_check(found.state == TvUpdater.State.READY and FileAccess.file_exists(found.path()), "geladen und geprüft: %s" % found.message)
	var again: TvUpdater = await look.call("neu.json")
	_check(again.state == TvUpdater.State.READY, "beim nächsten Mal liegt sie schon bereit")
	var file := FileAccess.open(again.path(), FileAccess.WRITE)
	file.store_string("verändert")
	file.close()
	again.install()
	_check(again.state == TvUpdater.State.FAILED and "beschädigt" in again.message, "veränderte Datei wird nicht geöffnet: %s" % again.message)
	var wrong: TvUpdater = await look.call("falsche-summe.json")
	wrong.load_file()
	await until.call(wrong, TvUpdater.State.LOADING)
	_check(wrong.state == TvUpdater.State.FAILED and "Prüfsumme" in wrong.message, "falsche Prüfsumme: %s" % wrong.message)
	var forged: TvUpdater = await look.call("gefaelscht.json")
	_check(forged.state == TvUpdater.State.FAILED and "Signatur" in forged.message, "fremde Signatur: %s" % forged.message)
	for name: String in ["alt.json", "leer.json", "ohne.json", "daten.json"]:
		var none: TvUpdater = await look.call(name)
		_check(none.state == TvUpdater.State.CURRENT, "%s: kein Update, %s" % [name, none.message])
	var gone: TvUpdater = await look.call("fehlt.json")
	_check(gone.state == TvUpdater.State.FAILED and "404" in gone.message, "fehlende Liste: %s" % gone.message)
	DirAccess.remove_absolute(found.path())
	settings.update_checked = 0
	var itself: TvUpdater = make.call("neu.json")
	itself.check_now_and_then()
	await until.call(itself, TvUpdater.State.CHECKING)
	await until.call(itself, TvUpdater.State.LOADING)
	_check(itself.state == TvUpdater.State.READY, "beim Start gefunden und gleich geladen: %s" % itself.message)
	var secure: TvUpdater = make.call("neu.json")
	secure.https_only = true
	secure.check()
	await until.call(secure, TvUpdater.State.CHECKING)
	_check(secure.state == TvUpdater.State.FAILED and "HTTPS" in secure.message, "ohne HTTPS wird nichts geladen: %s" % secure.message)


## Das offizielle Stadtverzeichnis: Signatur, gemerkte Fassung, neuere Stadt, gescheitertes Übernehmen.
func _central(base: String, work: String) -> void:
	var made := _packages as PACKAGES
	made.official_https = false
	made.catalog_cache = work.path_join("gemerkt/stadtverzeichnis.json")
	var look := func(name: String) -> Array:
		made.official_url = base + "daten/" + name
		return await _catalog("")

	var forged: Array = await look.call("fremd.json")
	_check(forged[0].is_empty() and "Signatur" in forged[1], "fremde Signatur ohne gemerkte Liste: %s" % [forged])
	_check(not FileAccess.file_exists(made.catalog_cache), "Ungeprüftes wird nicht gemerkt")

	var first: Array = await look.call("stadtverzeichnis.json")
	_check(first[1] == "" and first[0].size() == 1 and first[0][0].version == "0.2.0", "signiertes Verzeichnis: %s" % [first])
	if first[0].size() != 1:
		return
	var old_url: String = first[0][0].url
	_check(FileAccess.file_exists(made.catalog_cache), "die geprüfte Liste wird gemerkt")
	_check((await _install(old_url))[0] == "", "Laden aus der Städteablage")

	var newer: Array = await look.call("neu.json")
	_check(newer[1] == "" and newer[0].size() == 1, "ergänztes Verzeichnis: %s" % [newer])
	var entry: Dictionary = newer[0][0]
	_check(entry.version == "0.3.0" and entry.problem == "" and entry.installed == "0.2.0" and not entry.current,
		"neuere Stadt unabhängig von der App-Version, unpassende 9.0.0 übergangen: %s" % [entry])
	var kept := FileAccess.get_file_as_bytes(made.catalog_cache)

	for pair: Array in [["fremd.json", "Signatur"], ["halb.json", "kein Tramverse"], ["veraendert.json", "Signatur"], ["ohne-signatur.json", "Verzeichnis"], ["fehlt.json", "noch keine Städte"]]:
		var bad: Array = await look.call(pair[0])
		_check(bad[0].size() == 1 and bad[0][0].version == "0.3.0" and pair[1] in bad[1] and "zuletzt geladene" in bad[1], "%s: die gemerkte Liste bleibt: %s" % [pair[0], bad[1]])
		_check(FileAccess.get_file_as_bytes(made.catalog_cache) == kept, "%s überschreibt die gemerkte Liste nicht" % pair[0])
	made.official_url = "http://127.0.0.1:1/stadtverzeichnis.json"
	var offline: Array = await _catalog("")
	_check(offline[0].size() == 1 and "zuletzt geladene" in offline[1], "ohne Netz gilt die gemerkte Liste: %s" % [offline])
	made.official_https = true
	var plain: Array = await look.call("neu.json")
	_check("HTTPS" in plain[1], "das offizielle Verzeichnis nur über HTTPS: %s" % plain[1])
	made.official_https = false

	# Die Seite „Städte“: Ein Fehler leert die Liste nicht, ein gescheiterter Download bietet den nächsten Versuch an.
	var page: VBoxContainer = load("res://app/package_page.gd").new()
	page.set("_packages", _packages)
	page.set("_settings", TvSettings.new())
	page.set("_go", Button.new())
	page.call("_on_catalog", newer[0], "")
	page.call("_on_catalog", [] as Array[Dictionary], "Keine Verbindung")
	_check(page.get("_entries").size() == 1, "die Liste auf der Seite bleibt")
	page.call("_on_finished", ID, "Der Download ist unvollständig")
	await process_frame
	_check(_buttons(page.get("_list")).has("Erneut versuchen"), "nach einem Fehler gibt es „Erneut versuchen“: %s" % [_buttons(page.get("_list"))])
	(page.get("_go") as Button).free()
	# Ohne build() hängen auch diese beiden Beschriftungen noch an keinem Elternknoten.
	(page.get("_message") as Label).free()
	(page.get("_sum") as Label).free()
	page.sidebar.free()
	(page.get("_list") as Node).free()
	page.free()

	var both := JSON.parse_string((Marshalls.base64_to_raw(JSON.parse_string(kept.get_string_from_utf8()).catalog)).get_string_from_utf8()) as Dictionary
	for system: String in ["android", "windows"]:
		var chosen := PACKAGES._entries(both.packages, [] as Array[Dictionary], system, base)
		_check(chosen.size() == 1 and ("-%s-" % system) in chosen[0].url and chosen[0].version == "0.3.0", "%s bekommt sein Archiv: %s" % [system, chosen])

	# Die Sicherung lässt sich nicht anlegen: Der Tausch scheitert, die alte Fassung bleibt benutzbar.
	var block := made.downloads_root.path_join(String(ID) + ".alt")
	FileAccess.open(block, FileAccess.WRITE).store_string("im Weg")
	var failed: Array = await _install(entry.url)
	_check("nicht übernehmen" in failed[0], "gescheitertes Übernehmen wird gemeldet: %s" % failed[0])
	_check(FileAccess.get_file_as_string(block) == "im Weg", "Die Datei am Sicherungspfad bleibt unangetastet")
	_check(_packages.installed()[0].version == "0.2.0" and _packages.verify(ID) == "", "die bisherige Fassung bleibt ganz")
	DirAccess.remove_absolute(block)
	# Auch beim Tausch selbst darf eine vorhandene Sicherung nicht verschwinden.
	DirAccess.make_dir_absolute(block)
	var marker := block.path_join("belegt.txt")
	FileAccess.open(marker, FileAccess.WRITE).store_string("Sicherung")
	_check(not made._swap(String(ID)) and FileAccess.get_file_as_string(marker) == "Sicherung", "Der Tausch lässt einen belegten Sicherungsordner stehen")
	DirAccess.remove_absolute(marker)
	DirAccess.remove_absolute(block)
	var again: Array = await _install(entry.url)
	_check(again[0] == "" and _packages.installed()[0].version == "0.3.0" and _packages.verify(ID) == "", "der nächste Versuch klappt: %s" % again[0])
	_check(not DirAccess.dir_exists_absolute(block), "keine Sicherung bleibt liegen")

	var older: Array = await look.call("stadtverzeichnis.json")
	_check(older[0][0].current, "eine neuere vorhandene Fassung ist kein Update: %s" % [older[0][0]])

	# Ein beschädigter Download aus einem früheren Programmlauf ersetzt nichts.
	var pending := made.downloads_root.path_join(ID)
	DirAccess.make_dir_recursive_absolute(pending)
	DirAccess.copy_absolute(made.installed_root.path_join(ID).path_join("manifest.json"), pending.path_join("manifest.json"))
	FileAccess.open(made.downloads_root.path_join(String(ID) + ".bereit"), FileAccess.WRITE).store_string("0.3.0")
	_check(_packages.installed()[0].version == "0.3.0" and _packages.verify(ID) == "", "beschädigter Download wird verworfen: %s" % _packages.verify(ID))
	_check(not DirAccess.dir_exists_absolute(pending), "und weggeräumt")

	# Abbruch mitten im Tausch: Die gesicherte Fassung kommt beim nächsten Start zurück.
	DirAccess.rename_absolute(made.installed_root.path_join(ID), block)
	_check(_packages.installed().size() == 1 and _packages.verify(ID) == "", "nach dem Abbruch ist die Stadt wieder da")
	made_wait()


static func _buttons(node: Node) -> Array:
	var out := [(node as Button).text] if node is Button else []
	for child in node.get_children():
		out.append_array(_buttons(child))
	return out


func made_wait() -> void:
	(_packages as Object).call("wait")


## Ohne Server: auflisten, einbinden, alle Systeme öffnen und ein paar Ticks rechnen.
func _offline() -> void:
	_shell()
	var found := _packages.installed()
	_check(found.size() == 1 and found[0].package_id == String(ID), "offline gelistet: %s" % [found])
	var city := _packages.mount(ID)
	_check(city != null, "offline eingebunden")
	if city == null:
		return
	var systems := TvComposition.new()
	systems.packages = _packages
	var world := Node3D.new()
	root.add_child(world)
	var error := systems.open(city, world)
	_check(error == OK, "alle Systeme öffnen das geladene Paket: %s" % error_string(error))
	if error == OK:
		for i in 30:
			systems.simulation.tick()
		_check(systems.simulation.snapshot().tick > 0, "die Simulation läuft")
	_check(_packages.remove(ID) == ERR_BUSY, "ein eingebundenes Paket lässt sich nicht entfernen")
	await process_frame
	world.queue_free()
	await process_frame


## rc5.2 brachte versehentlich nur die Beschreibungen der Städte mit. So eine Hülle darf einen Download weder verdecken noch löschen.
func _shell() -> void:
	var made := _packages as PACKAGES
	var from := made.installed_root.path_join(ID)
	var to := made.bundled_root.path_join(ID)
	DirAccess.make_dir_recursive_absolute(to)
	DirAccess.copy_absolute(from.path_join("manifest.json"), to.path_join("manifest.json"))
	_check(made.verify(ID) == "", "Hülle ohne Signatur stört nicht: %s" % made.verify(ID))
	DirAccess.copy_absolute(from.path_join("manifest.sig"), to.path_join("manifest.sig"))
	_check(made.verify(ID) == "", "Hülle ohne Daten stört nicht: %s" % made.verify(ID))
	var listed := made.installed()
	_check(listed.size() == 1 and listed[0].source == "geladen", "die geladene Stadt bleibt in der Liste: %s" % [listed])
	for name: String in ["manifest.json", "manifest.sig"]:
		DirAccess.remove_absolute(to.path_join(name))
	DirAccess.remove_absolute(to)


func _remove() -> void:
	_check(_packages.remove(ID) == OK, "Entfernen")
	_check(_packages.installed().is_empty(), "danach ist nichts mehr installiert")
	_check(_packages.verify(ID) != "", "Prüfung schlägt nach dem Entfernen fehl")


## Nach einem Update der App liegt im Datenordner noch die alte Fassung. Die Wagenliste muss trotzdem die neue zeigen.
func _updated(work: String) -> void:
	var made := PACKAGES.new()
	made.bundled_root = work.path_join("app")
	made.installed_root = work.path_join("daten")
	var put := func(root: String, version: String, signature: String, car: String) -> void:
		var folder := root.path_join(ID)
		DirAccess.make_dir_recursive_absolute(folder.path_join("vehicles"))
		FileAccess.open(folder.path_join("manifest.json"), FileAccess.WRITE).store_string(JSON.stringify(
			{"package_id": ID, "version": version, "title": "Testfeld", "city": {"name": "Testfeld", "fictional": true}, "epoch": {"label": "heute"}, "attribution": [], "compatibility": {},
				"sizes": {"android_bytes": 1, "windows_bytes": 1}, "files": [{"path": "vehicles/%s.json" % car, "role": "vehicle", "platform": "all", "bytes": 1, "sha256": ""}]}))
		FileAccess.open(folder.path_join("manifest.sig"), FileAccess.WRITE).store_string(signature)
		FileAccess.open(folder.path_join("vehicles/%s.json" % car), FileAccess.WRITE).store_string(JSON.stringify({"id": car, "type_name": car}))
	var shown := func() -> String: return ",".join(made.vehicles(ID).map(func(v: Dictionary) -> String: return v.id))
	put.call(made.bundled_root, "0.2.0", "neu", "vh-neu")
	_check(shown.call() == "vh-neu", "ohne Kopie zählt das mitgelieferte Paket: %s" % shown.call())
	put.call(made.installed_root, "0.2.0", "alt", "vh-alt")
	_check(shown.call() == "vh-neu", "gleiche Version, andere Signatur: Es zählt das mitgelieferte Paket: %s" % shown.call())
	put.call(made.installed_root, "0.3.0", "alt", "vh-alt")
	_check(shown.call() == "vh-alt", "eine neuere geladene Fassung gilt: %s" % shown.call())
