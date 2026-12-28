extends VBoxContainer
## Seite „Städte“: aussuchen, in welcher Größe welche Stadt auf dem Gerät liegt, laden, aktualisieren, prüfen, entfernen.

## Ein vorhandenes Paket soll geladen werden.
signal chosen(package_id: String)

const NONE := 0
const COMPACT := 1
const FULL := 2

var sidebar := VBoxContainer.new()
var _packages: TvPackageApi
var _settings: TvSettings
var _active := ""
var _list := VBoxContainer.new()
var _message := TvLook.label("", 18, TvLook.ACCENT)
var _sum := TvLook.label("", 17, TvLook.SOFT)
var _go: Button
var _again: Button
var _entries: Array[Dictionary] = []
## Gewünschte Größe je Stadt. Fehlt sie, gilt die vorhandene.
var _wish := {}
## Fehlgeschlagene Downloads mit ihrem Grund, bis zum nächsten Versuch.
var _failed := {}
var _bars := {}
var _confirm := &""


func build(packages: TvPackageApi, settings: TvSettings, active: String) -> void:
	_packages = packages
	_settings = settings
	_active = active
	for pair: Array in [[packages.progress, _on_progress], [packages.finished, _on_finished], [packages.catalog_received, _on_catalog]]:
		(pair[0] as Signal).connect(pair[1])
	add_child(_list)
	_again = TvLook.button("Neu starten" if TvLook.can_restart() else "Tramverse schließen", TvLook.restart.bind(self))
	_again.visible = false
	_go = TvLook.button("Auswahl laden", _load, true)
	for part: Control in [_go, _sum, _message, _again]:
		sidebar.add_child(part)
	sidebar.add_child(TvLook.button("Stadtdatei öffnen (.tvpaket)", _pick))
	sidebar.add_child(TvLook.label("Kompakt zeigt den Boden mit grobem Luftbild, Voll mit scharfem. Gleise, Häuser, Wagen und Fahrplan sind gleich.", 15, TvLook.SOFT))
	var address := LineEdit.new()
	address.text = settings.catalog_url
	address.placeholder_text = "leer: offizielle Städte von GitHub"
	address.custom_minimum_size = Vector2(0, 48)
	var refresh := TvLook.button("Liste neu laden", func() -> void:
		_settings.catalog_url = address.text.strip_edges()
		_settings.save_file()
		_fetch())
	for part: Control in [TvLook.label("Eigenes Verzeichnis (Adresse)", 15, TvLook.SOFT), address, refresh]:
		sidebar.add_child(part)
	_fill()
	_fetch.call_deferred()


func _exit_tree() -> void:
	if _packages:
		for pair: Array in [[_packages.progress, _on_progress], [_packages.finished, _on_finished], [_packages.catalog_received, _on_catalog]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])


func _fetch() -> void:
	if _packages.loading() == &"":
		_message.text = "Liste der Städte wird geladen …"
		_packages.fetch_catalog(_settings.catalog_url)


func _row(buttons: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	for button: Button in buttons:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 46)
		button.add_theme_font_size_override("font_size", 17)
		row.add_child(button)
	return row


static func _empty(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _present() -> Dictionary:
	var out := {}
	for entry in _packages.installed():
		out[entry.package_id] = entry
	return out


func _offer(id: String) -> Dictionary:
	for entry in _entries:
		if entry.package_id == id:
			return entry
	return {}


static func _size_of(had: Dictionary) -> int:
	return NONE if had.is_empty() else FULL if had.full else COMPACT


## Was für eine Stadt zu laden ist, in Bytes. -1: nichts zu tun.
func _todo(offer: Dictionary, had: Dictionary) -> int:
	var wish: int = _wish.get(offer.package_id, _size_of(had))
	if offer.problem != "" or wish == NONE or _packages.waits_for_restart(StringName(offer.package_id)):
		return -1
	var extra: int = offer.bytes - offer.base_bytes
	var full := wish == FULL or extra == 0
	if had.is_empty() or not offer.current:
		return offer.bytes if full else offer.base_bytes
	if full == had.full:
		return -1
	return extra if full else 0


func _fill() -> void:
	_empty(_list)
	_bars.clear()
	var present := _present()
	var ids: Array = present.keys()
	for entry in _entries:
		if not ids.has(entry.package_id):
			ids.append(entry.package_id)
	ids.sort()
	if ids.is_empty():
		_list.add_child(TvLook.label("Noch keine Stadt auf diesem Gerät. Suche dir aus, welche du laden möchtest.", 19))
	for id: String in ids:
		_city(id, present.get(id, {}), _offer(id))
	_total(present)


func _city(id: String, had: Dictionary, offer: Dictionary) -> void:
	var name_of := StringName(id)
	var shown: Dictionary = had if had else offer
	_list.add_child(TvLook.label(shown.city if shown.epoch == "heute" else shown.title, 21))
	var states := PackedStringArray()
	if had:
		states.append("%s auf dem Gerät" % TvLook.megabytes(had.bytes))
		if had.extra_bytes > 0:
			states.append("Voll" if had.full else "Kompakt")
		if id == _active:
			states.append("aktiv")
		if had.source == "mitgeliefert":
			states.append("mitgeliefert")
		if had.fictional:
			states.append("frei erfunden")
		if _packages.waits_for_restart(name_of):
			states.append("neue Fassung gilt ab dem nächsten Start")
		elif _packages.removed_at_restart(name_of):
			states.append("wird beim nächsten Start entfernt")
		elif offer and offer.problem == "" and not offer.current:
			states.append("Aktualisierung verfügbar")
	else:
		states.append("nicht geladen")
		if offer.partial_bytes > 0:
			states.append("%s schon da" % TvLook.megabytes(offer.partial_bytes))
	if offer and offer.problem != "":
		states.append(offer.problem)
	_list.add_child(TvLook.label(" · ".join(states), 15, TvLook.SOFT))
	if _packages.loading() == name_of:
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.custom_minimum_size = Vector2(0, 24)
		_bars[name_of] = bar
		_list.add_child(bar)
		_list.add_child(_row([TvLook.button("Anhalten", func() -> void: _packages.cancel(name_of))]))
		return
	if _packages.waiting().has(name_of):
		_list.add_child(_row([TvLook.button("Wartet · aus der Reihe nehmen", func() -> void:
			_packages.cancel(name_of)
			_fill())]))
		return
	if _failed.has(id):
		_list.add_child(TvLook.label(_failed[id], 15, TvLook.ACCENT))
		if offer and offer.problem == "":
			_list.add_child(_row([TvLook.button("Erneut versuchen", _retry.bind(offer, had))]))
	if offer and offer.problem == "":
		var names := ["Kompakt %s" % TvLook.megabytes(offer.base_bytes), "Voll %s" % TvLook.megabytes(offer.bytes)] if offer.bytes > offer.base_bytes else ["Laden %s" % TvLook.megabytes(offer.bytes)]
		if had.is_empty():
			names.push_front("Nicht laden")
		var first := NONE if had.is_empty() else COMPACT
		var pick := TvLook.choice(names, mini(_wish.get(id, _size_of(had)) - first, names.size() - 1), func(i: int) -> void:
			_wish[id] = i + first
			_total(_present()))
		for button: Button in pick.get_children():
			button.custom_minimum_size = Vector2(0, 46)
			button.add_theme_font_size_override("font_size", 17)
		_list.add_child(pick)
	if had.is_empty():
		return
	var buttons := []
	if id != _active:
		buttons.append(TvLook.button("Hier fahren", func() -> void: chosen.emit(id), _active == ""))
	buttons.append(TvLook.button("Prüfen", func() -> void:
		var problem := _packages.verify(name_of)
		_message.text = "%s: Signatur und Prüfsummen stimmen." % had.city if problem == "" else "%s: %s" % [had.city, problem]))
	if had.source == "geladen":
		buttons.append(TvLook.button("Wirklich entfernen" if _confirm == name_of else "Entfernen", _remove.bind(name_of, had.city)))
	_list.add_child(_row(buttons))


func _retry(offer: Dictionary, had: Dictionary) -> void:
	var wish: int = _wish.get(offer.package_id, _size_of(had))
	_failed.erase(offer.package_id)
	_packages.install(StringName(offer.package_id), offer.url, wish == FULL or offer.bytes == offer.base_bytes)
	_message.text = "Wird noch einmal versucht."
	_fill()


func _remove(id: StringName, city: String) -> void:
	if _confirm != id:
		_confirm = id
		_fill()
		return
	_confirm = &""
	_wish.erase(String(id))
	var error := _packages.remove(id)
	_message.text = "%s ist entfernt." % city if error == OK else "%s wird beim nächsten Start entfernt." % city if _packages.removed_at_restart(id) else "Entfernen geht gerade nicht."
	if _settings.package == String(id):
		_settings.package = ""
		_settings.save_file()
	for entry in _entries:
		if error == OK and entry.package_id == String(id):
			entry.current = false
			entry.installed = ""
	_fill()


func _total(present: Dictionary) -> void:
	var bytes := 0
	var count := 0
	for offer in _entries:
		var need := _todo(offer, present.get(offer.package_id, {}))
		if need >= 0 and not _packages.waiting().has(StringName(offer.package_id)) and _packages.loading() != StringName(offer.package_id):
			bytes += maxi(need - int(offer.partial_bytes), 0)
			count += 1
	_go.disabled = count == 0
	_go.text = "Auswahl laden (%s)" % TvLook.megabytes(bytes) if count > 0 else "Auswahl laden"
	var space := _packages.free_bytes()
	_sum.text = "%s Speicher frei" % TvLook.megabytes(space) if space > 0 else ""
	if space > 0 and bytes > space:
		_sum.text += ". Das reicht nicht für die Auswahl."


func _load() -> void:
	var present := _present()
	for offer in _entries:
		if _todo(offer, present.get(offer.package_id, {})) >= 0:
			var wish: int = _wish.get(offer.package_id, _size_of(present.get(offer.package_id, {})))
			_packages.install(StringName(offer.package_id), offer.url, wish == FULL or offer.bytes == offer.base_bytes)
	_message.text = "Wird geladen. Du kannst die Seite verlassen, der Download läuft weiter."
	_fill()


## Archiv vom Gerät wählen, zum Beispiel aus dem Ordner Downloads.
func _pick() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_message.text = "Dieses System bietet keine Dateiauswahl an."
		return
	# Android kennt die Endung nicht und würde die Dateien sonst ausgrauen.
	var filters := PackedStringArray() if OS.has_feature("android") else PackedStringArray(["*.tvpaket;Tramverse-Stadt"])
	DisplayServer.file_dialog_show("Stadtdatei öffnen", OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILES, filters,
		func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
			if ok:
				open_files(paths))


func open_files(paths: PackedStringArray) -> void:
	for path in paths:
		_packages.install_file(path)
	_message.text = "Stadtdatei wird geprüft und übernommen …"
	_fill()


func _on_progress(package_id: StringName, done: int, total: int) -> void:
	if _bars.has(package_id):
		_bars[package_id].value = float(done) / maxi(total, 1)


func _on_finished(package_id: StringName, error: String) -> void:
	var present := _present()
	var had: Dictionary = present.get(String(package_id), {})
	for entry in _entries:
		if entry.package_id == String(package_id):
			entry.partial_bytes = 0 if error == "" else _packages.partial_bytes(entry.package_id)
			entry.current = not had.is_empty() and had.content == entry.content
	if error != "" and error != "Angehalten" and package_id != &"":
		_failed[String(package_id)] = error
	else:
		_failed.erase(String(package_id))
	if error == "":
		_wish.erase(String(package_id))
		_message.text = "%s ist geladen und geprüft." % had.get("city", package_id)
		if _packages.waits_for_restart(package_id):
			_message.text += " Die neue Fassung gilt ab dem nächsten Start."
			_again.visible = true
	else:
		_message.text = "%s: %s" % [had.get("city", _offer(String(package_id)).get("city", package_id)), error] if package_id != &"" else error
	# Der nächste wartende Download beginnt erst nach diesem Signal.
	_fill.call_deferred()


func _on_catalog(entries: Array[Dictionary], error: String) -> void:
	# Eine gescheiterte Abfrage leert die vorhandene Liste nicht.
	if error == "" or not entries.is_empty():
		_entries = entries
	_message.text = error if error != "" else "Das Verzeichnis ist leer." if entries.is_empty() else ""
	_fill()
