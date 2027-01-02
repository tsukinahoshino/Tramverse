class_name TvSettings
extends RefCounted
## Einstellungen des Spielers, bleiben zwischen den Starts erhalten.

const PATH := "user://einstellungen.cfg"
const WEATHERS: Array[StringName] = [&"clear", &"cloudy", &"rain", &"snow", &"fog", &"frost"]
const QUALITIES := 4
## Kleinste und größte wählbare Bildrate. Ohne Grenze steht max_fps auf 0.
const FPS_LOW := 24
const FPS_HIGH := 360

var weather := &"clear"
## Uhrzeit für Fahrten ohne Fahrplan: 0 Tag, 1 Dämmerung, 2 Nacht.
var daytime := 0
## KI-Straßenbahnen und Straßenverkehr.
var traffic := true
## Fahrgäste: 0 keine, 1 normal, 2 viele.
var passengers := 1
var auto_switches := false
## Am PC: Linie und Kurs selbst am IBIS eingeben. Am Handy ist das Gerät immer vorkonfiguriert, siehe ibis_by_hand().
var ibis_manual := true
## Totmann auch außerhalb des Schichtdiensts. Im Schichtdienst gilt er, solange realistic_shift an ist.
var realistic := false
var realistic_shift := true
## Nach der Freigabe drücken Fahrgäste an den Türen, die sie brauchen. false: Die Freigabe öffnet alle Türen.
var doors_by_passengers := true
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
## Lautstärke 0 bis 1.
var volume := 1.0
## Höchste Bildrate, 0 ohne Grenze.
var max_fps := default_fps()
var vsync := true
var show_fps := false
var fullscreen := false
## Anteil der vollen Auflösung für die 3D-Ansicht, Schrift und Bedienflächen bleiben scharf.
var render_scale := 1.0
var brightness := 1.0
var look_speed := 1.0
## Gewähltes Stadtpaket, leer für das erste vorhandene.
var package := ""
## Adresse eines eigenen Paketverzeichnisses, leer für die offiziellen Städte.
var catalog_url := ""
## Beim Start auf GitHub nach einer neueren App fragen, und wann das zuletzt gelang (Unix-Zeit).
var auto_update := true
var update_checked := 0


static func default_fps() -> int:
	return 30 if OS.has_feature("mobile") else 60


static func default_quality() -> int:
	return 1 if OS.has_feature("mobile") else 2


func load_file() -> void:
	var file := TvSafeFile.read_config(PATH)
	if file == null:
		return
	weather = StringName(TvSafeFile.take(file, "fahrt", "wetter", weather))
	if not WEATHERS.has(weather):
		weather = &"clear"
	daytime = clampi(TvSafeFile.take(file, "fahrt", "uhrzeit", daytime), 0, 2)
	traffic = TvSafeFile.take(file, "fahrt", "verkehr", traffic)
	passengers = clampi(TvSafeFile.take(file, "fahrt", "fahrgaeste", passengers), 0, 2)
	auto_switches = TvSafeFile.take(file, "fahrt", "weichen_automatisch", auto_switches)
	ibis_manual = TvSafeFile.take(file, "fahrt", "ibis_eingeben", ibis_manual)
	realistic = TvSafeFile.take(file, "dienst", "realistisch", realistic)
	realistic_shift = TvSafeFile.take(file, "dienst", "realistisch_schicht", realistic_shift)
	doors_by_passengers = TvSafeFile.take(file, "dienst", "tueren_einzeln", doors_by_passengers)
	deadman_pulse = TvSafeFile.take(file, "dienst", "totmann_tippen", deadman_pulse)
	shift_length = clampi(TvSafeFile.take(file, "dienst", "laenge", shift_length), 0, 2)
	trouble = clampi(TvSafeFile.take(file, "dienst", "stoerungen", trouble), 0, 2)
	control_scale = clampf(TvSafeFile.take(file, "anzeige", "groesse", control_scale), 0.7, 1.4)
	lever_left = TvSafeFile.take(file, "anzeige", "hebel_links", lever_left)
	quality = clampi(TvSafeFile.take(file, "anzeige", "grafik", quality), 0, QUALITIES - 1)
	# Bis rc3 gab es nur Ton an oder aus.
	volume = clampf(TvSafeFile.take(file, "anzeige", "lautstaerke", 1.0 if TvSafeFile.take(file, "anzeige", "ton", true) else 0.0), 0.0, 1.0)
	max_fps = TvSafeFile.take(file, "anzeige", "bildrate", max_fps)
	if max_fps != 0:
		max_fps = clampi(max_fps, FPS_LOW, FPS_HIGH)
	vsync = TvSafeFile.take(file, "anzeige", "vsync", vsync)
	show_fps = TvSafeFile.take(file, "anzeige", "bildrate_zeigen", show_fps)
	fullscreen = TvSafeFile.take(file, "anzeige", "vollbild", fullscreen)
	render_scale = clampf(TvSafeFile.take(file, "anzeige", "aufloesung", render_scale), 0.5, 1.0)
	brightness = clampf(TvSafeFile.take(file, "anzeige", "helligkeit", brightness), 0.5, 2.0)
	look_speed = clampf(TvSafeFile.take(file, "anzeige", "umsehen", look_speed), 0.3, 2.5)
	package = TvSafeFile.take(file, "pakete", "aktiv", package)
	catalog_url = TvSafeFile.take(file, "pakete", "verzeichnis", catalog_url)
	auto_update = TvSafeFile.take(file, "update", "automatisch", auto_update)
	update_checked = TvSafeFile.take(file, "update", "zuletzt", update_checked)


func save_file() -> void:
	var file := ConfigFile.new()
	file.set_value("fahrt", "wetter", String(weather))
	file.set_value("fahrt", "uhrzeit", daytime)
	file.set_value("fahrt", "verkehr", traffic)
	file.set_value("fahrt", "fahrgaeste", passengers)
	file.set_value("fahrt", "weichen_automatisch", auto_switches)
	file.set_value("fahrt", "ibis_eingeben", ibis_manual)
	file.set_value("dienst", "realistisch", realistic)
	file.set_value("dienst", "realistisch_schicht", realistic_shift)
	file.set_value("dienst", "totmann_tippen", deadman_pulse)
	file.set_value("dienst", "tueren_einzeln", doors_by_passengers)
	file.set_value("dienst", "laenge", shift_length)
	file.set_value("dienst", "stoerungen", trouble)
	file.set_value("anzeige", "groesse", control_scale)
	file.set_value("anzeige", "hebel_links", lever_left)
	file.set_value("anzeige", "grafik", quality)
	file.set_value("anzeige", "lautstaerke", volume)
	file.set_value("anzeige", "bildrate", max_fps)
	file.set_value("anzeige", "vsync", vsync)
	file.set_value("anzeige", "bildrate_zeigen", show_fps)
	file.set_value("anzeige", "vollbild", fullscreen)
	file.set_value("anzeige", "aufloesung", render_scale)
	file.set_value("anzeige", "helligkeit", brightness)
	file.set_value("anzeige", "umsehen", look_speed)
	file.set_value("pakete", "aktiv", package)
	file.set_value("pakete", "verzeichnis", catalog_url)
	file.set_value("update", "automatisch", auto_update)
	file.set_value("update", "zuletzt", update_checked)
	var problem := TvSafeFile.write(PATH, file.encode_to_text())
	if problem != OK:
		push_error("Einstellungen nicht gespeichert (%s), die vorigen bleiben" % error_string(problem))


## Regeln für den Wagen des Spielers im gewählten Modus.
func rules(mode: StringName) -> TvOperationRules:
	# In der Halle gehört die Probe des Totmanns immer zum Aufrüsten, auch wenn er unterwegs ausgeschaltet ist.
	if mode != &"hall" and not (realistic_shift if mode == &"shift" else realistic):
		return TvOperationRules.new(&"off", doors_by_passengers)
	return TvOperationRules.new(&"pulse" if deadman_pulse else &"hold", doors_by_passengers)


func ibis_by_hand() -> bool:
	return ibis_manual and not OS.has_feature("mobile")


## Bedienflächen sollen auf jedem Gerät etwa gleich groß in der Hand liegen. Bezug ist ein Telefon mit 68 mm Bildhöhe.
static func device_scale() -> float:
	if not OS.has_feature("mobile"):
		return 0.86
	var dpi := maxf(DisplayServer.screen_get_dpi(), 96.0)
	var size := DisplayServer.window_get_size()
	return clampf(68.0 / (minf(size.x, size.y) / dpi * 25.4), 0.62, 1.12)
