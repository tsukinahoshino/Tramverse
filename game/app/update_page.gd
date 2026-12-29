extends VBoxContainer
## Seite „Updates“: Stand der App, Suche auf GitHub, Laden und Installieren.

var _updater: TvUpdater
var _box := VBoxContainer.new()
var _bar: ProgressBar


func build(updater: TvUpdater, settings: TvSettings) -> void:
	_updater = updater
	add_child(TvLook.label("Installiert: Version %s" % updater.version, 21))
	add_child(_box)
	add_child(TvLook.label("Beim Start nach Updates suchen", 17, TvLook.SOFT))
	add_child(TvLook.choice(["Aus", "An"], int(settings.auto_update), func(i: int) -> void:
		settings.auto_update = i == 1
		settings.save_file()))
	add_child(TvLook.label("Die App fragt dafür beim Start, höchstens alle 15 Minuten, über HTTPS bei GitHub nach und lädt eine neue Fassung gleich herunter, auch im Mobilfunknetz. Sie überträgt keine Angaben über dich. Installiert wird nur, wenn du es auslöst. Städte, Einstellungen und Spielstände bleiben erhalten.", 16, TvLook.SOFT))
	updater.changed.connect(_fill)
	_fill()


func _exit_tree() -> void:
	if _updater and _updater.changed.is_connected(_fill):
		_updater.changed.disconnect(_fill)


func _fill() -> void:
	if _updater.state == TvUpdater.State.LOADING and _bar:
		_bar.value = float(_updater.done) / maxi(_updater.offer.file.bytes, 1)
		return
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_bar = null
	var parts: Array[Control] = []
	var name_of := "Version %s" % _updater.offer.get("version", "")
	match _updater.state:
		TvUpdater.State.IDLE:
			parts = [TvLook.button("Jetzt nach Updates suchen", _updater.check, true)]
		TvUpdater.State.CHECKING:
			parts = [TvLook.label("Suche läuft …", 19)]
		TvUpdater.State.CURRENT:
			parts = [TvLook.label("Du hast die neueste Version.", 19, TvLook.ACCENT), TvLook.button("Noch einmal suchen", _updater.check)]
		TvUpdater.State.FOUND:
			parts = [TvLook.label("%s ist verfügbar." % name_of, 21, TvLook.ACCENT)]
			if _updater.offer.file.is_empty():
				parts.append(TvLook.button("Seite im Browser öffnen", func() -> void: OS.shell_open(_updater.offer.page), true))
			else:
				parts.append(TvLook.button("Laden (%s)" % TvLook.megabytes(_updater.offer.file.bytes), _updater.load_file, true))
				parts.append(TvLook.button("Was ist neu?", func() -> void: OS.shell_open(_updater.offer.page)))
		TvUpdater.State.LOADING:
			_bar = ProgressBar.new()
			_bar.max_value = 1.0
			_bar.custom_minimum_size = Vector2(0, 28)
			parts = [TvLook.label("%s wird geladen …" % name_of, 19), _bar, TvLook.button("Anhalten", _updater.cancel)]
		TvUpdater.State.READY:
			parts = [TvLook.label("%s ist geladen und geprüft." % name_of, 21, TvLook.ACCENT), TvLook.button("Jetzt installieren", _updater.install, true),
				TvLook.label("Android fragt beim ersten Mal, ob Tramverse Apps installieren darf." if OS.has_feature("android") else "Das Setup öffnet sich, Tramverse beendet sich dafür.", 16, TvLook.SOFT)]
		TvUpdater.State.FAILED:
			parts = [TvLook.button("Noch einmal versuchen", _updater.check, true)]
	if _updater.message != "":
		parts.append(TvLook.label(_updater.message, 17, TvLook.SOFT))
	for part in parts:
		_box.add_child(part)
