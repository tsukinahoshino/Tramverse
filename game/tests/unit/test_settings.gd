extends GutTest
## Einstellungen: Vorgaben, Speichern und die Übernahme der alten Datei.

const Page := preload("res://app/settings_page.gd")

var _before := ""


func before_all() -> void:
	_before = FileAccess.get_file_as_string(TvSettings.PATH)


func before_each() -> void:
	_write("")


func after_all() -> void:
	_write(_before)


func _write(content: String) -> void:
	var file := FileAccess.open(TvSettings.PATH, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func test_defaults_on_a_pc() -> void:
	var settings := TvSettings.new()
	settings.load_file()
	assert_eq(settings.max_fps, 60)
	assert_eq([settings.volume, settings.brightness, settings.render_scale, settings.look_speed], [1.0, 1.0, 1.0, 1.0])


func test_values_survive_a_restart() -> void:
	var settings := TvSettings.new()
	settings.max_fps = 0
	settings.volume = 0.35
	settings.brightness = 1.4
	settings.vsync = false
	settings.fullscreen = true
	settings.save_file()
	var again := TvSettings.new()
	again.load_file()
	assert_eq(again.max_fps, 0, "ohne Grenze bleibt ohne Grenze")
	assert_almost_eq(again.volume, 0.35, 0.001)
	assert_almost_eq(again.brightness, 1.4, 0.001)
	assert_false(again.vsync)
	assert_true(again.fullscreen)


func test_old_file_and_wrong_values() -> void:
	_write("[anzeige]\n\nton=false\nbildrate=5000\n")
	var settings := TvSettings.new()
	settings.load_file()
	assert_eq(settings.volume, 0.0, "Ton aus bis rc3 heißt stumm")
	assert_eq(settings.max_fps, TvSettings.FPS_HIGH)


func test_page_changes_the_frame_rate() -> void:
	var settings := TvSettings.new()
	var page := Page.new(settings, func(action: Callable) -> void: action.call())
	var parts: Array = page.frames()
	for part: Control in parts:
		add_child_autofree(part)
	var slider: HSlider = parts[2]
	slider.value = 97
	assert_eq(settings.max_fps, 97, "jeder Wert ist wählbar")
	(parts[1].get_child(4) as Button).pressed.emit()
	assert_eq(settings.max_fps, 0)
	assert_string_contains((parts[0] as Label).text, "ohne Grenze")
	(parts[1].get_child(1) as Button).pressed.emit()
	assert_eq(settings.max_fps, 120)
	assert_eq(slider.value, 120.0)
