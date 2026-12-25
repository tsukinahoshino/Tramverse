class_name TvSettings
extends RefCounted
## Einstellungen des Spielers, bleiben zwischen den Starts erhalten.

const PATH := "user://einstellungen.cfg"

var rail := &"dry"
var load_share := 0.3
var auto_switches := false
var control_scale := 1.0
var lever_left := false
var quality := 1
var sound := true


func load_file() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	rail = StringName(file.get_value("fahrt", "schienen", rail))
	load_share = clampf(file.get_value("fahrt", "beladung", load_share), 0.0, 1.0)
	auto_switches = file.get_value("fahrt", "weichen_automatisch", auto_switches)
	control_scale = clampf(file.get_value("anzeige", "groesse", control_scale), 0.7, 1.4)
	lever_left = file.get_value("anzeige", "hebel_links", lever_left)
	quality = clampi(file.get_value("anzeige", "grafik", quality), 0, 2)
	sound = file.get_value("anzeige", "ton", sound)


func save_file() -> void:
	var file := ConfigFile.new()
	file.set_value("fahrt", "schienen", String(rail))
	file.set_value("fahrt", "beladung", load_share)
	file.set_value("fahrt", "weichen_automatisch", auto_switches)
	file.set_value("anzeige", "groesse", control_scale)
	file.set_value("anzeige", "hebel_links", lever_left)
	file.set_value("anzeige", "grafik", quality)
	file.set_value("anzeige", "ton", sound)
	file.save(PATH)


## Bedienflächen sollen auf jedem Gerät etwa gleich groß in der Hand liegen. Bezug ist ein Telefon mit 68 mm Bildhöhe.
static func device_scale() -> float:
	if not OS.has_feature("mobile"):
		return 0.86
	var dpi := maxf(DisplayServer.screen_get_dpi(), 96.0)
	var size := DisplayServer.window_get_size()
	return clampf(68.0 / (minf(size.x, size.y) / dpi * 25.4), 0.62, 1.12)
