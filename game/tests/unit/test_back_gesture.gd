extends GutTest
## Zurück-Taste und Wischen vom Rand: Nur die Startseite schließt die App, und auch die erst, wenn sie zu sehen ist.

var _menu: TvMenu
var _heard: Array[String] = []


func before_each() -> void:
	_heard.clear()
	_menu = TvMenu.new()
	_menu.settings = TvSettings.new()
	_menu.packages = preload("res://systems/packages/packages_stub.gd").new()
	_menu.resume_pressed.connect(func() -> void: _heard.append("weiter"))
	_menu.quit_pressed.connect(func() -> void: _heard.append("startmenü"))
	_menu.city_pressed.connect(func(id: String, _then: Callable) -> void: _heard.append("stadt " + id))
	add_child_autofree(_menu)


func _closes() -> bool:
	return _menu.leave.is_valid() and _menu.leave.get_method() == &"_close_app"


func test_only_the_start_page_closes_the_app() -> void:
	_menu.show_start()
	assert_true(_closes())
	_menu.show_loading("Strecke wird geladen …")
	assert_false(_closes(), "beim Laden")
	_menu.go_back()
	assert_eq(_heard, [])
	assert_true(_menu.visible)


func test_pause_and_reports() -> void:
	_menu.show_pause()
	_menu.go_back()
	assert_eq(_heard, ["weiter"])
	var report := {"score": 50, "served": 1, "missed": 0, "offset_m": 0.5, "delay_s": 0, "max_delay_s": 0, "violations": [], "warnings": [], "line": "1", "destination": "Ziel"}
	_menu.show_report(report, false, &"free", true)
	_menu.go_back()
	assert_eq(_heard, ["weiter", "startmenü"], "ein entgleister Wagen fährt nicht weiter")
	_menu.show_report(report, true, &"free")
	_menu.go_back()
	assert_eq(_heard, ["weiter", "startmenü", "weiter"])


## Seiten des Diensts zwischen Halle und Ablösung setzen nichts: Der Wisch darf keinen Dienst beenden.
func test_a_plain_page_stays() -> void:
	_menu.show_start()
	_menu._page("Mängelbuch", "", [_menu._column([])] as Array[Control])
	_menu.go_back()
	assert_eq(_heard, [])
	assert_true(_menu.visible)


func test_after_an_interrupted_start_the_player_decides() -> void:
	_menu.settings.quality = 2
	_menu.show_rescue({"package_id": "gut-stadt", "city": "Stadt"})
	assert_eq(_heard, [], "nichts lädt von selbst")
	var buttons := _menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text.begins_with("Noch einmal"))
	buttons[0].pressed.emit()
	assert_eq(_heard, ["stadt gut-stadt"])
