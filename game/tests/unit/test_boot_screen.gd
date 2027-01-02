extends "res://addons/gut/test.gd"

func test_native_splash_uses_the_app_icon() -> void:
	assert_eq(ProjectSettings.get_setting("application/boot_splash/image"), ProjectSettings.get_setting("application/config/icon"))
	assert_eq(ProjectSettings.get_setting("application/boot_splash/minimum_display_time"), 0)
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://app/boot.tscn")


func test_boot_scene_has_real_loading_indicator() -> void:
	var boot := preload("res://app/boot.tscn").instantiate()
	var bar := boot.get_node("LoadingBar") as ProgressBar
	assert_not_null(bar)
	assert_true(bar.indeterminate)
	assert_false(bar.show_percentage)
	assert_not_null((boot.get_node("Icon") as TextureRect).texture)
	assert_false(boot.get_node("Retry").visible)
	boot.free()
