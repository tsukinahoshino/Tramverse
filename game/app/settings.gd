class_name TvSettings
extends RefCounted
## Einstellungen des Spielers, bleiben zwischen den Starts erhalten.

const PATH := "user://einstellungen.cfg"
const WEATHERS: Array[StringName] = [&"clear", &"cloudy", &"rain", &"snow", &"fog"]
const QUALITIES := 4

var weather := &"clear"
## Uhrzeit für Fahrten ohne Fahrplan: 0 Tag, 1 Dämmerung, 2 Nacht.
var daytime := 0
## KI-Straßenbahnen und Straßenverkehr.
var traffic := true
## Fahrgäste: 0 keine, 1 normal, 2 viele.
var passengers := 1
var auto_switches := false
## Totmann und Einzeltüren auch außerhalb des Schichtdiensts. Im Schichtdienst gelten sie immer, solange realistic_shift an ist.
var realistic := false
var realistic_shift := true
## Totmann: false halten, true alle 20 Sekunden antippen.
var deadman_pulse := false
## Dienstlänge: 0 kurz, 1 etwa zwei Stunden, 2 bis acht Stunden.
var shift_length := 0
## Störungen, Pannen und Fahrfehler anderer: 0 keine, 1 normal, 2 viele.
var trouble := 1
var control_scale := 1.0
var lever_left := false
## 0 niedrig, 1 mittel, 2 hoch, 3 ultra.
var quality := default_quality()
var sound := true
## Gewähltes Stadtpaket, leer für das erste vorhandene.
var package := ""
## Adresse des Paketverzeichnisses für Downloads, leer ohne Downloads.
var catalog_url := ""


static func default_quality() -> int:
	return 1 if OS.has_feature("mobile") else 2


func load_file() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	weather = StringName(file.get_value("fahrt", "wetter", weather))
	if not WEATHERS.has(weather):
		weather = &"clear"
	daytime = clampi(file.get_value("fahrt", "uhrzeit", daytime), 0, 2)
	traffic = file.get_value("fahrt", "verkehr", traffic)
	passengers = clampi(file.get_value("fahrt", "fahrgaeste", passengers), 0, 2)
	auto_switches = file.get_value("fahrt", "weichen_automatisch", auto_switches)
	realistic = file.get_value("dienst", "realistisch", realistic)
	realistic_shift = file.get_value("dienst", "realistisch_schicht", realistic_shift)
	deadman_pulse = file.get_value("dienst", "totmann_tippen", deadman_pulse)
	shift_length = clampi(file.get_value("dienst", "laenge", shift_length), 0, 2)
	trouble = clampi(file.get_value("dienst", "stoerungen", trouble), 0, 2)
	control_scale = clampf(file.get_value("anzeige", "groesse", control_scale), 0.7, 1.4)
	lever_left = file.get_value("anzeige", "hebel_links", lever_left)
	quality = clampi(file.get_value("anzeige", "grafik", quality), 0, QUALITIES - 1)
	sound = file.get_value("anzeige", "ton", sound)
	package = file.get_value("pakete", "aktiv", package)
	catalog_url = file.get_value("pakete", "verzeichnis", catalog_url)


func save_file() -> void:
	var file := ConfigFile.new()
	file.set_value("fahrt", "wetter", String(weather))
	file.set_value("fahrt", "uhrzeit", daytime)
	file.set_value("fahrt", "verkehr", traffic)
	file.set_value("fahrt", "fahrgaeste", passengers)
	file.set_value("fahrt", "weichen_automatisch", auto_switches)
	file.set_value("dienst", "realistisch", realistic)
	file.set_value("dienst", "realistisch_schicht", realistic_shift)
	file.set_value("dienst", "totmann_tippen", deadman_pulse)
	file.set_value("dienst", "laenge", shift_length)
	file.set_value("dienst", "stoerungen", trouble)
	file.set_value("anzeige", "groesse", control_scale)
	file.set_value("anzeige", "hebel_links", lever_left)
	file.set_value("anzeige", "grafik", quality)
	file.set_value("anzeige", "ton", sound)
	file.set_value("pakete", "aktiv", package)
	file.set_value("pakete", "verzeichnis", catalog_url)
	file.save(PATH)


## Regeln für den Wagen des Spielers im gewählten Modus.
func rules(mode: StringName) -> TvOperationRules:
	if not (realistic_shift if mode == &"shift" or mode == &"hall" else realistic):
		return TvOperationRules.new()
	return TvOperationRules.new(&"pulse" if deadman_pulse else &"hold", true)


## Bedienflächen sollen auf jedem Gerät etwa gleich groß in der Hand liegen. Bezug ist ein Telefon mit 68 mm Bildhöhe.
static func device_scale() -> float:
	if not OS.has_feature("mobile"):
		return 0.86
	var dpi := maxf(DisplayServer.screen_get_dpi(), 96.0)
	var size := DisplayServer.window_get_size()
	return clampf(68.0 / (minf(size.x, size.y) / dpi * 25.4), 0.62, 1.12)
