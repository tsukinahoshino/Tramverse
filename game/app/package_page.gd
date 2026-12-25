extends VBoxContainer
## Seite „Stadtpakete“: vorhandene prüfen, wählen und entfernen; aus einem Verzeichnis laden, fortsetzen und aktualisieren.

var sidebar := VBoxContainer.new()
var _packages: TvPackageApi
var _settings: TvSettings
var _active := ""
var _installed := VBoxContainer.new()
var _catalog := VBoxContainer.new()
var _message := TvLook.label("", 18, TvLook.ACCENT)
var _entries: Array[Dictionary] = []
var _bars := {}
var _confirm := &""


func build(packages: TvPackageApi, settings: TvSettings, active: String) -> void:
	_packages = packages
	_settings = settings
	_active = active
	for pair: Array in [[packages.progress, _on_progress], [packages.finished, _on_finished], [packages.catalog_received, _on_catalog]]:
		(pair[0] as Signal).connect(pair[1])
	add_child(TvLook.label("Vorhanden", 17, TvLook.SOFT))
	add_child(_installed)
	add_child(_message)
	var address := LineEdit.new()
	address.text = settings.catalog_url
	address.placeholder_text = "https://…/verzeichnis.json"
	address.custom_minimum_size = Vector2(0, 48)
	var load_button := TvLook.button("Verzeichnis laden", func() -> void:
		_settings.catalog_url = address.text.strip_edges()
		_settings.save_file()
		if _settings.catalog_url == "":
			_message.text = "Bitte zuerst die Adresse eintragen."
			return
		_message.text = "Verzeichnis wird geladen …"
		_packages.fetch_catalog(_settings.catalog_url))
	for part: Control in [TvLook.label("Paketverzeichnis", 17, TvLook.SOFT), address, load_button, _catalog,
			TvLook.label("Angenommen werden nur Pakete, die mit dem Schlüssel dieser App signiert sind. Ein Verzeichnis erzeugt tools/tv.py catalog.", 15, TvLook.SOFT)]:
		sidebar.add_child(part)
	_fill()


func _exit_tree() -> void:
	if _packages:
		for pair: Array in [[_packages.progress, _on_progress], [_packages.finished, _on_finished], [_packages.catalog_received, _on_catalog]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])


static func _size(bytes: int) -> String:
	return "%s MB" % String.num(bytes / 1e6, 1).replace(".", ",")


func _row(buttons: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	for button: Button in buttons:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 46)
		button.add_theme_font_size_override("font_size", 18)
		row.add_child(button)
	return row


static func _empty(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _fill() -> void:
	_empty(_installed)
	var chosen := _settings.package if _settings.package != "" else _active
	for entry in _packages.installed():
		var id := StringName(entry.package_id)
		var states := PackedStringArray(["Version %s" % entry.version, entry.epoch, _size(entry.bytes), entry.source])
		if entry.package_id == _active:
			states.append("aktiv")
		elif entry.package_id == chosen:
			states.append("ab dem nächsten Start")
		if entry.fictional:
			states.append("frei erfunden")
		_installed.add_child(TvLook.label(entry.title, 20))
		_installed.add_child(TvLook.label(" · ".join(states), 15, TvLook.SOFT))
		var buttons := [TvLook.button("Prüfen", func() -> void:
			var problem := _packages.verify(id)
			_message.text = "%s: Signatur und Prüfsummen stimmen." % id if problem == "" else "%s: %s" % [id, problem])]
		if entry.package_id != chosen:
			buttons.append(TvLook.button("Wählen", func() -> void:
				_settings.package = String(id)
				_settings.save_file()
				_message.text = "Wird beim nächsten Start der App verwendet."
				_fill()))
		if entry.source == "geladen" and entry.package_id != _active:
			buttons.append(TvLook.button("Wirklich entfernen" if _confirm == id else "Entfernen", func() -> void:
				if _confirm != id:
					_confirm = id
					_fill()
					return
				_confirm = &""
				var error := _packages.remove(id)
				_message.text = "Entfernt." if error == OK else "Entfernen nicht möglich: %s" % error_string(error)
				if error == OK and _settings.package == String(id):
					_settings.package = ""
					_settings.save_file()
				_fill()))
		_installed.add_child(_row(buttons))
	_fill_catalog()


func _fill_catalog() -> void:
	_empty(_catalog)
	_bars.clear()
	var present := {}
	for entry in _packages.installed():
		present[entry.package_id] = entry.version
	for entry in _entries:
		var id := StringName(entry.package_id)
		var version: String = present.get(entry.package_id, "")
		_catalog.add_child(TvLook.label(entry.title, 19))
		_catalog.add_child(TvLook.label("Version %s · %s · %s" % [entry.version, entry.epoch, _size(entry.bytes)], 15, TvLook.SOFT))
		if entry.problem != "":
			_catalog.add_child(TvLook.label(entry.problem, 15, TvLook.SOFT))
			continue
		if _packages.loading() == id:
			var bar := ProgressBar.new()
			bar.max_value = 1.0
			bar.custom_minimum_size = Vector2(0, 24)
			_bars[id] = bar
			_catalog.add_child(bar)
			_catalog.add_child(_row([TvLook.button("Anhalten", func() -> void: _packages.cancel(id))]))
			continue
		if version != "" and not TvPackageVerifier.older(version, entry.version):
			_catalog.add_child(TvLook.label("Installiert und aktuell.", 15, TvLook.SOFT))
			continue
		var caption := "Aktualisieren" if version != "" else "Laden"
		if entry.partial_bytes > 0:
			caption = "Fortsetzen (%s geladen)" % _size(entry.partial_bytes)
		var url: String = entry.base_url
		_catalog.add_child(_row([TvLook.button(caption, func() -> void:
			_message.text = "Download läuft …"
			_packages.install(id, url)
			_fill_catalog())]))


func _on_progress(package_id: StringName, done: int, total: int) -> void:
	if _bars.has(package_id):
		_bars[package_id].value = float(done) / maxi(total, 1)


func _on_finished(package_id: StringName, error: String) -> void:
	_message.text = "%s ist geladen und geprüft. Er läuft ohne Netz." % package_id if error == "" else "%s: %s" % [package_id, error]
	for entry in _entries:
		if entry.package_id == String(package_id):
			entry.partial_bytes = 0 if error == "" else _packages.partial_bytes(entry.package_id)
	_fill()


func _on_catalog(entries: Array[Dictionary], error: String) -> void:
	_entries = entries
	_message.text = error if error != "" else ("Das Verzeichnis ist leer." if entries.is_empty() else "")
	_fill_catalog()
