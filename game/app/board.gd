extends VBoxContainer
## Offline-Sollzeiten. Die freie Fahrt verwendet weiterhin nur geprüfte Gleiswege.

const CITIES := ["Brandenburg an der Havel", "Potsdam", "Cottbus", "Frankfurt (Oder)", "Erfurt"]
const IDS := ["brandenburg-havel", "potsdam", "cottbus", "frankfurt-oder", "erfurt"]
const DAY := 86400
const PAGE := 8

var results := VBoxContainer.new()
var _stations := VBoxContainer.new()
var _search := LineEdit.new()
var _city := {}
var _station := -1
var _start := 0
var _page := 0
var _rows := []


func setup(back: Callable) -> void:
	add_child(TvLook.button("Zurück", back, true))
	var cities := OptionButton.new()
	for city: String in CITIES:
		cities.add_item(city)
	cities.custom_minimum_size.y = 62
	cities.item_selected.connect(_load_city)
	add_child(cities)
	_search.placeholder_text = "Haltestelle suchen"
	_search.clear_button_enabled = true
	_search.custom_minimum_size.y = 62
	_search.text_changed.connect(_filter)
	add_child(_search)
	add_child(_stations)
	_load_city(0)


func _clear(box: Control) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _load_city(index: int) -> void:
	_clear(results)
	_clear(_stations)
	_station = -1
	_search.clear()
	_city = {}
	var path := "res://app/boards/%s-current.json" % IDS[index]
	if FileAccess.file_exists(path):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and not data.get("names", []).is_empty():
			_city = data
	if _city.is_empty():
		results.add_child(TvLook.label("Hier ist kein Fahrplan verfügbar."))
		return
	_start = _within_feed(Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system()))
	_filter("")


func _within_feed(value: int) -> int:
	var first := Time.get_unix_time_from_datetime_string(_city.meta.valid_from)
	var last := Time.get_unix_time_from_datetime_string(_city.meta.valid_to)
	return clampi(value, first, last + DAY - 1)


func _filter(term: String) -> void:
	_clear(_stations)
	if _city.is_empty():
		return
	var first := -1
	var query := term.strip_edges()
	if query.to_lower() == "hbf":
		query = "Bahnhof" if _city.meta.package_id == "frankfurt-oder-current" else "Hauptbahnhof"
	for i in _city.names.size():
		var title: String = _city.names[i]
		if title.findn(query) < 0:
			continue
		if first < 0:
			first = i
		var button := TvLook.button(title.split(", ", true, 1)[-1], _select.bind(i))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_stations.add_child(button)
	_select(first)


func _select(index: int) -> void:
	_station = index
	_page = 0
	_rows.clear()
	if index < 0:
		_clear(results)
		results.add_child(TvLook.label("Keine passende Haltestelle"))
		return
	var midnight := _start - _start % DAY
	var active := {}
	var calls: Array = JSON.parse_string(_city.departures[index])
	for call: Array in calls:
		var seconds := int(call[0])
		var shift := ceili(float(_start - midnight - seconds) / DAY)
		var service_day := midnight + shift * DAY
		if not active.has(service_day):
			var date := Time.get_date_string_from_unix_time(service_day)
			var flags := []
			for dates: Array in _city.dates:
				flags.append(date in dates)
			active[service_day] = flags
		if active[service_day][int(call[1])]:
			_rows.append([service_day + seconds, int(call[2]), int(call[3])])
	_rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_draw_page()


func _shift(seconds: int) -> void:
	_start = _within_feed(_start + seconds)
	_select(_station)


func _turn(step: int) -> void:
	_page += step
	_draw_page()


func _draw_page() -> void:
	_clear(results)
	results.add_child(TvLook.label(_city.names[_station], 27, TvLook.ACCENT))
	var nav := HBoxContainer.new()
	results.add_child(nav)
	for step: int in [-DAY, DAY, -3600, 3600]:
		var title := ("− " if step < 0 else "+ ") + ("Tag" if absi(step) == DAY else "1 h")
		var button := TvLook.button(title, _shift.bind(step))
		button.disabled = _within_feed(_start + step) != _start + step
		nav.add_child(button)
	results.add_child(TvLook.label("Ab " + Time.get_datetime_string_from_unix_time(_start, true).left(16) + " · 24 Stunden", 20))
	if _rows.is_empty():
		results.add_child(TvLook.label("Keine Abfahrten in diesem Zeitraum."))
	if _rows.size() > PAGE:
		var pages := HBoxContainer.new()
		results.add_child(pages)
		var prev := TvLook.button("Früher", _turn.bind(-1))
		var next := TvLook.button("Später", _turn.bind(1))
		prev.disabled = _page == 0
		next.disabled = (_page + 1) * PAGE >= _rows.size()
		pages.add_child(prev)
		pages.add_child(next)
	for i in range(_page * PAGE, mini((_page + 1) * PAGE, _rows.size())):
		var row: Array = _rows[i]
		var dest: Array = _city.destinations[row[1]]
		var clock := Time.get_time_string_from_unix_time(row[0])
		if clock.ends_with(":00"):
			clock = clock.left(5)
		if int(row[0]) / DAY > _start / DAY:
			clock += " (+1)"
		var text := "%s%s    %s  ›  %s" % ["ca. " if row[2] else "", clock, dest[0], dest[1]]
		if dest[2]:
			text += " · Steig " + str(dest[2])
		if dest[3] != "0":
			text += " · telefonisch anmelden" if dest[3] == "2" else " · nach Absprache"
		results.add_child(TvLook.label(text))
	var m: Dictionary = _city.meta
	results.add_child(TvLook.label("%s – %s · %s · %s · GTFS gefiltert und umgerechnet\n%s\nhttps://creativecommons.org/licenses/by/4.0/" % [m.valid_from, m.valid_to, m.publisher, m.license, m.source], 17, TvLook.SOFT))
