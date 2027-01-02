extends GutTest
## Beschädigte Dateien: Jeder gespeicherte Wert wird einzeln entfernt oder durch Unsinn ersetzt. Die App muss trotzdem starten und
## darf keinen Fehler melden. Im fertigen Bau fehlen viele Prüfungen von GDScript, aus einer Meldung kann dort ein Absturz werden.

const CityPackages := preload("res://systems/packages/city_packages.gd")
const Field := preload("res://tests/unit/field.gd")
const FOLDER := "user://gut-beschaedigt"
const ID := "gut-stadt"
const JUNK: Array = [null, true, 0, -1, 7, 1e18, NAN, INF, "", "x", "../..", [], [null], [[]], {}, {"x": null}]

var _kept := {}


func before_all() -> void:
	for path: String in [TvSettings.PATH, TvShiftPages.SAVE_FILE]:
		_kept[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null


func after_all() -> void:
	for path: String in _kept:
		TvSafeFile.remove(path)
		if _kept[path] != null:
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(_kept[path])
	CityPackages._clear(FOLDER)
	DirAccess.remove_absolute(FOLDER)


func _store(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Alle Fassungen von value, in denen genau eine Stelle fehlt oder einen anderen Inhalt hat.
static func spoiled(value: Variant) -> Array:
	var out := []
	if value is Dictionary:
		for key: Variant in value:
			var without: Dictionary = value.duplicate(true)
			without.erase(key)
			out.append(without)
			for other: Variant in JUNK + spoiled(value[key]):
				var changed: Dictionary = value.duplicate(true)
				changed[key] = other
				out.append(changed)
	elif value is Array:
		for i in mini(value.size(), 2):
			for other: Variant in JUNK + spoiled(value[i]):
				var changed: Array = value.duplicate(true)
				changed[i] = other
				out.append(changed)
	return out


func test_patterns() -> void:
	assert_true(TvSafeFile.fits({"a": 1, "b": [2.5], "c": &"x"}, {"a": 0, "b": [0.0], "c": ""}))
	assert_true(TvSafeFile.fits({"a": null}, {"a": null}), "null im Muster lässt alles zu")
	for bad: Variant in [null, 1, {}, {"a": "1"}, {"a": NAN}, {"a": INF}, {"a": [1]}]:
		assert_false(TvSafeFile.fits(bad, {"a": 0}), str(bad))
	assert_false(TvSafeFile.fits([1, "x"], [0]))
	assert_false(TvSafeFile.fits(0, false))


func test_settings_survive_every_wrong_value() -> void:
	var good := ConfigFile.new()
	TvSafeFile.remove(TvSettings.PATH)
	TvSettings.new().save_file()
	good.load(TvSettings.PATH)
	var tried := 0
	for section in good.get_sections():
		for key in good.get_section_keys(section):
			for other: Variant in JUNK:
				var file := ConfigFile.new()
				file.parse(good.encode_to_text())
				file.set_value(section, key, other)
				_store(TvSettings.PATH, file.encode_to_text())
				var settings := TvSettings.new()
				settings.load_file()
				tried += 1
				for number: float in [settings.brightness, settings.volume, settings.render_scale, settings.control_scale, settings.look_speed]:
					if not is_finite(number) or number < 0.0 or number > 2.5:
						fail_test("%s/%s = %s ergibt %s" % [section, key, other, number])
				if not settings.quality in range(TvSettings.QUALITIES) or not settings.daytime in range(3) or not settings.passengers in range(3) or not settings.trouble in range(3) or not settings.shift_length in range(3):
					fail_test("%s/%s = %s" % [section, key, other])
	gut.p("%d Fassungen" % tried)
	assert_gt(tried, 300)
	TvSafeFile.remove(TvSettings.PATH)


func test_broken_text_falls_back_to_the_previous_version() -> void:
	TvSafeFile.remove(TvSettings.PATH)
	var settings := TvSettings.new()
	settings.volume = 0.25
	settings.save_file()
	settings.save_file()      # jetzt gibt es auch eine vorige Fassung
	var text := FileAccess.get_file_as_string(TvSettings.PATH)
	for broken: String in ["", "[anzeige", "\n\n", "{}", "[anzeige]\nlautstaerke="]:
		_store(TvSettings.PATH, broken)
		var again := TvSettings.new()
		again.load_file()
		assert_almost_eq(again.volume, 0.25, 0.001, broken.c_escape())
	var zeros := FileAccess.open(TvSettings.PATH, FileAccess.WRITE)      # so sehen Dateien nach einem Stromausfall aus
	zeros.store_buffer(_zeros(text.length()))
	zeros.close()
	var after := TvSettings.new()
	after.load_file()
	assert_almost_eq(after.volume, 0.25, 0.001, "nur Nullbytes")
	TvSafeFile.remove(TvSettings.PATH)
	_drop_engine_errors()


static func _zeros(count: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(count)
	return out


## Die Engine meldet unlesbaren Text selbst. Das ist hier erwartet.
func _drop_engine_errors() -> void:
	for error in get_errors():
		if error.error_type != Logger.ERROR_TYPE_SCRIPT:
			error.handled = true


## Ein Dienst mit Mängeln, Bericht, ausgefallener und zusätzlicher Fahrt.
func _shift(timetable: TvTimetableApi, pool: Array) -> TvShift:
	timetable.open_day("2026-06-02")
	var trips := timetable.trips()
	var shift := TvShift.new()
	assert_true(shift.plan("2026-06-02", trips, trips[0].line, 0, 0, 2, pool, 4))
	shift.faults = [TvFault.new(&"door-jam", 1), TvFault.new(&"bell-out")]
	shift.reported = {&"bell-out": &"hall"}
	shift.missed = [&"door-jam"]
	shift.repaired = [&"sand-empty"]
	shift.cancelled = [trips[0].trip_id]
	shift.extra = trips[0].trip_id
	shift.reports = [{"score": 80, "violations": [&"speed"], "warnings": []}]
	return shift


func test_a_spoiled_shift_is_refused_or_works() -> void:
	var field := Field.new()
	var timetable: TvTimetableApi = field.systems.timetable
	var pool := [["vh-a", "Wagen A", {"doors": 4, "driven": [0, 2], "faults": [&"door-jam", &"bell-out"], "numbers": [101, 102]}]]
	var shift := _shift(timetable, pool)
	var good: Dictionary = JSON.parse_string(JSON.stringify(shift.save()))
	var again := TvShift.restore(good, timetable, pool)
	assert_not_null(again, "der unveränderte Stand gilt")
	assert_eq(JSON.parse_string(JSON.stringify(again.save())), good, "und kommt unverändert zurück")
	var refused := 0
	var all := spoiled(good)
	for state: Dictionary in all:
		var made := TvShift.restore(state, timetable, pool)
		if made == null:
			refused += 1
			continue
		# Was angenommen wird, muss bis zur Abrechnung halten.
		made.result()
		made.observations(&"doors")
		made.trip_id()
		for id: StringName in made.reported.keys() + made.missed:
			assert_has(TvFault.CATALOG, id)
		TvShift.LENGTH_NAMES[made.length].to_lower()
		if not made.done():
			made.hand_over([&"door-jam"])
			made.finish_trip({"score": 50}, null, made.clock + 60)
	gut.p("%d Fassungen, %d abgelehnt" % [all.size(), refused])
	assert_gt(all.size(), 500)
	assert_gt(refused, 200)


func test_a_spoiled_manifest_never_stops_the_list() -> void:
	var packages := CityPackages.new()
	packages.installed_root = FOLDER.path_join("installiert")
	packages.bundled_root = FOLDER.path_join("mitgeliefert")
	packages.downloads_root = FOLDER.path_join("downloads")
	var good := {"format": "tramverse.package-manifest", "package_id": ID, "version": "1.0.0", "title": "Stadt", "city": {"name": "Stadt", "fictional": false}, "epoch": {"label": "heute"},
		"attribution": ["Quelle"], "compatibility": {"contract": "1.0.0", "app_min": "0.1.0", "app_max_exclusive": null, "godot": "4.8"}, "sizes": {"android_bytes": 1, "windows_bytes": 1},
		"files": [{"path": "vehicles/vh-a.json", "role": "vehicle", "platform": "all", "bytes": 2, "sha256": "00"}]}
	var profile := {"id": "vh-a", "type_name": "Wagen", "build_years": {"from": "1990", "to": null}, "work": {"home": "Stadt", "designation": "Turmwagen", "tasks": ["snow_clearing"]}}
	var folder := packages.installed_root.path_join(ID)
	_store(folder.path_join("vehicles/vh-a.json"), JSON.stringify(profile))
	var shown := 0
	var all := [good] + spoiled(good)
	for manifest: Dictionary in all:
		_store(folder.path_join("manifest.json"), JSON.stringify(manifest))
		var found := packages.installed()
		shown += found.size()
		packages.vehicles(ID)
	assert_gt(shown, 20, "harmlose Änderungen zeigt die Liste trotzdem, geprüft wird beim Öffnen")
	assert_lt(shown, all.size())
	_store(folder.path_join("manifest.json"), JSON.stringify(good))
	assert_eq(packages.vehicles(ID).size(), 1)
	for spoiled_profile: Dictionary in spoiled(profile):
		_store(folder.path_join("vehicles/vh-a.json"), JSON.stringify(spoiled_profile))
		for entry in packages.vehicles(ID):
			assert_true(not entry.has("work") or entry.work.tasks is Array)
	_drop_engine_errors()


## Ein eigenes Stadtverzeichnis ist nicht signiert und kann alles enthalten.
func test_a_foreign_catalog_cannot_break_the_list() -> void:
	var entry := {"package_id": ID, "version": "1.0.0", "title": "Stadt", "city": "Stadt", "epoch": "heute",
		"compatibility": {"contract": "1.0.0", "app_min": "0.1.0", "app_max_exclusive": null, "godot": "4.8"},
		"archives": {"windows": {"url": "a.tvpaket", "bytes": 5, "base_bytes": 3, "content": "00"}}}
	var made := CityPackages._entries([entry], [], "windows", "https://example.org/liste.json")
	assert_eq(made.size(), 1)
	assert_eq(made[0].problem, "")
	for other: Dictionary in spoiled(entry):
		for found in CityPackages._entries([other, null, 5, []], [], "windows", "https://example.org/liste.json"):
			assert_typeof(found.bytes, TYPE_INT)
			assert_typeof(found.title, TYPE_STRING)
