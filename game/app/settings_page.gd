extends RefCounted
## Einstellungsseite: Bild, Bildrate, Ton und Bedienung. Jede Änderung gilt sofort und wird gespeichert.

const QUALITY_NAMES := ["Niedrig", "Mittel", "Hoch", "Ultra"]
## Vorschläge für die höchste Bildrate, 0 ist ohne Grenze. Der Regler darunter lässt jeden Wert zu.
const FPS_PC := [60, 120, 144, 240, 0]
const FPS_MOBILE := [30, 60, 0]

var settings: TvSettings
var change: Callable


func _init(for_settings: TvSettings, on_change: Callable) -> void:
	settings = for_settings
	change = on_change


func picture() -> Array:
	var out := [_heading("Grafik"), TvLook.choice(QUALITY_NAMES, settings.quality, func(i: int) -> void: change.call(func() -> void: settings.quality = i), 2)]
	out.append_array(_slider("Auflösung der 3D-Ansicht", 0.5, 1.0, 0.05, settings.render_scale, _percent, func(value: float) -> void: settings.render_scale = value))
	out.append_array(_slider("Helligkeit", 0.5, 2.0, 0.05, settings.brightness, _percent, func(value: float) -> void: settings.brightness = value))
	if not OS.has_feature("mobile"):
		out.append_array([_heading("Anzeige"), TvLook.choice(["Fenster", "Vollbild"], int(settings.fullscreen), func(i: int) -> void: change.call(func() -> void: settings.fullscreen = i == 1))])
	return out


func frames() -> Array:
	var mobile := OS.has_feature("mobile")
	var offers: Array = FPS_MOBILE if mobile else FPS_PC
	var names := offers.map(func(fps: int) -> String: return "Ohne" if fps == 0 else str(fps))
	var row := TvLook.choice(names, offers.find(settings.max_fps), func(_i: int) -> void: pass)
	var free := _slider("Höchste Bildrate", TvSettings.FPS_LOW, TvSettings.FPS_HIGH, 1.0, settings.max_fps if settings.max_fps > 0 else TvSettings.FPS_HIGH, func(value: float) -> String:
		return "ohne Grenze" if settings.max_fps == 0 else "%d FPS" % value, func(value: float) -> void: settings.max_fps = int(value))
	var slider: HSlider = free[1]
	var buttons := row.get_children()
	for i in buttons.size():
		(buttons[i] as Button).pressed.connect(func() -> void:
			var fps: int = offers[i]
			slider.set_value_no_signal(fps if fps > 0 else TvSettings.FPS_HIGH)
			change.call(func() -> void: settings.max_fps = fps)
			(free[0] as Label).text = _title("Höchste Bildrate", "ohne Grenze" if fps == 0 else "%d FPS" % fps))
	slider.value_changed.connect(func(value: float) -> void:      # kein Vorschlag passt mehr zum freien Wert
		for i in buttons.size():
			(buttons[i] as Button).set_pressed_no_signal(offers[i] == int(value)))
	var out := [free[0], row, slider]
	if not mobile:
		out.append_array([_heading("An den Bildschirm anpassen (VSync)"), TvLook.choice(["Aus", "An"], int(settings.vsync), func(i: int) -> void: change.call(func() -> void: settings.vsync = i == 1)),
			_note("VSync vermeidet zerrissene Bilder, begrenzt aber auf die Bildrate des Monitors.")])
	out.append_array([_heading("Bildrate anzeigen"), TvLook.choice(["Aus", "An"], int(settings.show_fps), func(i: int) -> void: change.call(func() -> void: settings.show_fps = i == 1))])
	return out


func sound() -> Array:
	return _slider("Lautstärke", 0.0, 1.0, 0.05, settings.volume, func(value: float) -> String: return "aus" if value <= 0.0 else _percent(value), func(value: float) -> void: settings.volume = value)


func controls() -> Array:
	var out := _slider("Größe der Bedienflächen", 0.7, 1.4, 0.05, settings.control_scale, _percent, func(value: float) -> void: settings.control_scale = value)
	out.append_array(_slider("Tempo beim Umsehen", 0.3, 2.5, 0.1, settings.look_speed, _percent, func(value: float) -> void: settings.look_speed = value))
	out.append_array([_heading("Fahrhebel"), TvLook.choice(["Links", "Rechts"], 0 if settings.lever_left else 1, func(i: int) -> void: change.call(func() -> void: settings.lever_left = i == 0))])
	if not OS.has_feature("mobile"):
		out.append_array([_heading("IBIS im Fahrerstand"), TvLook.choice(["Selbst anmelden", "Vorkonfiguriert"], int(not settings.ibis_manual), func(i: int) -> void: change.call(func() -> void: settings.ibis_manual = i == 0)),
			_note("Selbst anmelden: Linie und Kurs stehen auf dem Dienstzettel. Gilt ab der nächsten Fahrt.")])
	return out


## Überschrift mit Wert und Regler. show macht aus dem Wert einen Text, put schreibt ihn in die Einstellungen.
func _slider(title: String, low: float, high: float, step: float, value: float, show: Callable, put: Callable) -> Array:
	var head := _heading(_title(title, show.call(value)))
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 40)
	slider.value_changed.connect(func(now: float) -> void:
		change.call(put.bind(now))
		head.text = _title(title, show.call(now)))
	return [head, slider]


static func _title(title: String, value: String) -> String:
	return "%s: %s" % [title, value]


static func _percent(value: float) -> String:
	return "%d %%" % roundi(value * 100.0)


static func _heading(content: String) -> Label:
	return TvLook.label(content, 17, TvLook.SOFT)


static func _note(content: String) -> Label:
	return TvLook.label(content, 16, TvLook.SOFT)
