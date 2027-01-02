class_name TvMenu
extends CanvasLayer
## Startmenü mit allen Spielmodi, Pausemenü, Fahrtabschluss, Einstellungen, Stadtpakete, Hinweise und Lizenzen.
## Jede Fahrt wird als Sitzung beschrieben: mode, course, date, second und je nach Modus trip, level, traffic oder passengers.

signal start_pressed(session: Dictionary)
signal resume_pressed
signal restart_pressed
signal quit_pressed
signal settings_changed
signal view_pressed
## Andere Stadt laden, danach then zeigen (leer: Startseite).
signal city_pressed(package_id: String, then: Callable)

const SettingsPage := preload("res://app/settings_page.gd")
const PackagePage := preload("res://app/package_page.gd")
const UpdatePage := preload("res://app/update_page.gd")

const WEATHER_NAMES := ["Klar", "Wolken", "Regen", "Schnee", "Nebel", "Frost"]
const PASSENGER_NAMES := ["Keine", "Normal", "Viele"]
const WEEKDAYS := ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
## Dienste der Karriere. Uhrzeit, Richtung und Bedingungen sind Spielinhalt, keine Dienstpläne des Betriebs.
## at: die erste Fahrt ab dieser Sekunde, way: Fahrtrichtung in alphabetischer Folge der Ziele.
const CAREER: Array[Dictionary] = [
	{"id": "einweisung", "title": "Einweisung", "text": "Eine Fahrt am Vormittag bei klarer Sicht, ohne andere Bahnen.", "at": 36000, "way": 0, "weather": &"clear", "traffic": false, "passengers": 1},
	{"id": "berufsverkehr", "title": "Berufsverkehr", "text": "Frühspitze mit vielen Fahrgästen und Gegenverkehr.", "at": 25200, "way": 1, "weather": &"cloudy", "traffic": true, "passengers": 2},
	{"id": "regentag", "title": "Regentag", "text": "Nasse Schienen, längere Bremswege, Sander bereit halten.", "at": 50400, "way": 0, "weather": &"rain", "traffic": true, "passengers": 1},
	{"id": "nebelabend", "title": "Nebelabend", "text": "Sichtweite unter 100 m: auf Sicht fahren.", "at": 61200, "way": 1, "weather": &"fog", "traffic": true, "passengers": 1},
	{"id": "winterfrueh", "title": "Wintermorgen", "text": "Schnee auf den Schienen, die erste Fahrt vor Tagesanbruch.", "at": 0, "way": 0, "weather": &"snow", "traffic": true, "passengers": 1}]
const OWN_SCROLL := &"own_scroll"
## Ab so vielen Punkten ist der nächste Dienst frei.
const CAREER_PASS := 60

var settings: TvSettings
var timetable: TvTimetableApi
## Betriebstage mit Fahrplan und der für Fahrten ohne Wahl.
var days := PackedStringArray()
var day := ""
var dusk_s := 16 * 3600
var package := {}
var packages: TvPackageApi
var updater: TvUpdater
var _package_page: PackagePage
var licenses := ""
## Angaben aus dem Paket für die Hinweise: city, lines, timetable_by, flat, assumed_buildings, signals, unconfirmed_signals, masts, roads.
var facts := {}
## Arbeitswagen aller Städte: id, name, home, guest, package, designation, tasks, from.
var works: Array = []
var shifts := TvShiftPages.new(self)
## Dienst der Karriere -> bester Punktestand.
var scores := {}
var _shade := ColorRect.new()
var _center := MarginContainer.new()
var _paused := false
var _pause_mode := &"free"
var _inner := false
## Was die Zurück-Taste auf der gezeigten Seite tut, ungültig: nichts. _page() setzt es zurück.
var leave := Callable()
var _at_start := false
var _free_course := 0
var _car := ""       # Kennung des gewählten Wagens
var _number := 0     # seine gewünschte Wagennummer, 0 für irgendeine
var _work_car := ""   # Kennung des gewählten Arbeitswagens
var _work_task := &""
var _tt_day := ""
var _tt_line := ""
var _tt_way := ""
var _tt_course := ""
var _tt_trip := &""
var _tt_call := 0
var _level := 0


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_shade.color = Color(0.06, 0.05, 0.08, 0.62)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.theme = TvLook.theme()
	for side: String in ["left", "right", "top", "bottom"]:
		_center.add_theme_constant_override("margin_" + side, 22)
	add_child(_center)


## Neue Stadt: Was für die alte gewählt war, gilt nicht mehr.
func enter_city(entry: Dictionary) -> void:
	package = entry
	_free_course = 0
	_car = ""
	_number = 0
	_tt_day = ""
	_tt_line = ""
	_tt_way = ""
	_tt_course = ""
	_tt_trip = &""


## Heutige Städte, dazu das laufende Paket, wenn es keine ist.
func _cities() -> Array:
	return packages.installed().filter(func(entry: Dictionary) -> bool: return entry.epoch == "heute" and not entry.fictional or entry.package_id == package.get("package_id", ""))


## Reihe zum Wechseln der Stadt. then: Seite, die danach wieder erscheint.
func _city_row(then: Callable) -> Control:
	var cities := _cities()
	if cities.size() < 2:
		return null
	var at := -1
	for i in cities.size():
		if cities[i].package_id == package.get("package_id", ""):
			at = i
	var row := TvLook.choice(cities.map(func(entry: Dictionary) -> String: return entry.city), at, func(i: int) -> void:
		if i != at:
			city_pressed.emit(cities[i].package_id, then))
	row.name = "Stadtwahl"
	for button: Button in row.get_children():
		button.add_theme_font_size_override("font_size", 17)
		button.custom_minimum_size = Vector2(0, 50)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return row


func _page(title: String, subtitle: String, columns: Array[Control], header: Control = null) -> void:
	for child in _center.get_children():
		_center.remove_child(child)
		child.queue_free()
	var panel := PanelContainer.new()
	var body := VBoxContainer.new()
	panel.add_child(body)
	body.add_child(TvLook.label(title, 30))
	if subtitle != "":
		body.add_child(TvLook.label(subtitle, 17, TvLook.SOFT))
	if header:
		body.add_child(header)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 22)
	body.add_child(row)
	for column in columns:
		# Spalten mit eigenem Rollbereich füllen die Höhe selbst.
		if column.has_meta(OWN_SCROLL):
			column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			column.size_flags_vertical = Control.SIZE_EXPAND_FILL
			row.add_child(column)
			continue
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(column)
		row.add_child(scroll)
	_center.add_child(panel)
	_inner = false
	leave = Callable()
	_at_start = false
	visible = true


func _column(parts: Array) -> VBoxContainer:
	var made := VBoxContainer.new()
	for part: Control in parts:
		made.add_child(part)
	return made


func _heading(content: String) -> Label:
	return TvLook.label(content, 17, TvLook.SOFT)


func _note(content: String) -> Label:
	return TvLook.label(content, 16, TvLook.SOFT)


## Seite eines Spielmodus mit „Zurück“ als letztem Knopf der ersten Spalte. Eine Spalte ist eine Liste oder ein
## fertiges Control. again: die Seite selbst, wenn darauf die Stadt wählbar ist.
func _mode_page(title: String, subtitle: String, columns: Array, again := Callable()) -> void:
	if columns[0] is Array:
		columns[0].append(TvLook.button("Zurück", show_start))
	else:
		columns[0].add_child(TvLook.button("Zurück", show_start))
	var made: Array[Control] = []
	for column: Variant in columns:
		made.append(_column(column) if column is Array else column)
	_shade.color.a = 1.0
	_page(title, subtitle, made, _city_row(again) if again.is_valid() else null)
	_inner = true


func show_start() -> void:
	_paused = false
	_shade.color.a = 1.0
	var modes := func(entries: Array) -> VBoxContainer:
		var made := VBoxContainer.new()
		for entry: Array in entries:
			var button := TvLook.button("%s\n%s" % [entry[0], entry[1]], entry[2], entry.size() > 3)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.add_theme_font_size_override("font_size", 18)
			button.custom_minimum_size = Vector2(0, 66)
			made.add_child(button)
		return made
	var first: VBoxContainer = modes.call([["Freie Fahrt", "Ohne Zeiten, wann und wie du willst", show_free, true], ["Abfahrtstafeln", "Fünf Städte offline", _show_board], ["Fahrplan", "Linie und Kurs nach Zeit", show_timetable],
		["Karriere", "Dienste mit Punkten", show_career], ["Historisch", "Frühere Netze", show_historic]])
	var second: VBoxContainer = modes.call([["Schichtdienst", "Aufrüsten, fahren, abgelöst werden", show_shift], ["Arbeitswagen", _works_hint(), show_works],
		["Erkundung", "Freie Kamera über der Stadt", show_explore], ["Städte", "Laden, Größe wählen, entfernen", show_packages]])
	var update := TvLook.button("Updates", show_updates)
	if updater and updater.offer:
		update = TvLook.button("Update auf %s" % updater.offer.version, show_updates, true)
	var third := _column([TvLook.button("Einstellungen", _show_settings), update, TvLook.button("Hinweise und Lizenzen", _show_info), _note(_notice())])
	_page("Tramverse", "In welcher Stadt möchtest du fahren?", [first, second, third], _city_row(Callable()))
	_at_start = true
	leave = _close_app


## Meldet der Updater etwas Neues, zeigt es die Startseite.
func update_found() -> void:
	if _at_start and visible and updater.state in [TvUpdater.State.FOUND, TvUpdater.State.READY]:
		show_start()


func _works_hint() -> String:
	return "%d Wagen aus allen Städten" % works.size() if not works.is_empty() else "In diesem Paket keine"


## „Linie 6“ oder „Linien 91, 92 und 96“, leer ohne Fahrplan.
func _lines() -> String:
	var lines: Array = Array(facts.get("lines", PackedStringArray()))
	if lines.size() < 2:
		return "Linie %s" % lines[0] if lines.size() == 1 else ""
	return "Linien %s und %s" % [", ".join(lines.slice(0, -1)), lines[-1]]


func _notice() -> String:
	var assumed: bool = facts.get("assumed_buildings", true)
	var roads: bool = facts.get("roads", false)
	var out := "Version %s. " % ProjectSettings.get_setting("application/config/version")
	out += "Gleislage, Weichen, %sHaltestellen folgen OpenStreetMap, %s. " % ["Straßen und " if roads else "und ", ("Boden und Grundrisse amtlichen Karten" if assumed else "Gebäude und Luftbild amtlichen Geodaten")]
	out += "Fahrzeug, Fahrerstand, Fassaden, %sFahrdraht, %sVerkehr, Töne, Kennlinien und Geschwindigkeiten sind Platzhalter oder Annahmen. " % ["Gebäudehöhen, " if assumed else "", "" if roads else "Straßenverlauf, "]
	out += "Höhen fehlen, das Gelände ist eben. " if facts.get("flat", true) else "Das Gelände folgt dem amtlichen Höhenmodell, Brücken sind vereinfacht. "
	if facts.get("unconfirmed_signals", 0) > 0:
		out += "Signale stehen nach OpenStreetMap und sind vor Ort nicht bestätigt, Zuordnung und Schaltzeiten sind angenommen."
	elif facts.get("signals", 0) == 0:
		out += "Signalstandorte sind nicht belegt, deshalb gibt es keine sichtbaren Signale; die Sicherung läuft unsichtbar mit."
	if facts.get("masts", 0) > 0:
		out += " %d Fahrleitungsmasten stehen nach OpenStreetMap, vor Ort nicht bestätigt, alle übrigen nach Regel." % facts.masts
	if _lines() != "":
		out += " Fahrzeiten der %s: %s. Die Umläufe sind daraus abgeleitet, die eingesetzten Fahrzeuge nicht belegt." % [_lines(), facts.timetable_by]
	return out


func _clock(second: int) -> String:
	@warning_ignore("integer_division")
	var minutes := second / 60 % 1440
	@warning_ignore("integer_division")
	return "%02d:%02d" % [minutes / 60, minutes % 60]


func _date(date: String) -> String:
	if date.length() < 10:
		return date
	var weekday: int = Time.get_datetime_dict_from_datetime_string(date, true).weekday
	return "%s, %s.%s.%s" % [WEEKDAYS[weekday], date.substr(8, 2), date.substr(5, 2), date.substr(0, 4)]


## Sekunde des Betriebstags zur gewählten Tageszeit.
func start_second() -> int:
	return [39600, dusk_s, 79200][settings.daytime]


func _change(action: Callable) -> void:
	action.call()
	settings.save_file()
	settings_changed.emit()


## Bedingungen einer Fahrt. daytime und traffic schalten die passenden Felder ein, car die Wahl des Fahrgastwagens.
func _conditions(daytime: bool, traffic: bool, switches: bool, weather := true, car := switches) -> Array:
	var out := []
	if car and shifts.pool.size() > 1:
		out += [_heading("Wagen"), car_picker("Wie eingeteilt")]
	if weather:
		out += [_heading("Wetter"), TvLook.choice(WEATHER_NAMES, TvSettings.WEATHERS.find(settings.weather), func(i: int) -> void: _change(func() -> void: settings.weather = TvSettings.WEATHERS[i]), 3)]
	if daytime:
		out += [_heading("Tageszeit"), TvLook.choice(["Tag", "Dämmerung", "Nacht"], settings.daytime, func(i: int) -> void: _change(func() -> void: settings.daytime = i))]
	if traffic:
		out += [_heading("KI-Bahnen und Straßenverkehr"), TvLook.choice(["Aus", "An"], int(settings.traffic), func(i: int) -> void: _change(func() -> void: settings.traffic = i == 1)),
			_heading("Fahrgäste"), TvLook.choice(PASSENGER_NAMES, settings.passengers, func(i: int) -> void: _change(func() -> void: settings.passengers = i))]
	if car:
		out += [_heading("Türen nach der Freigabe"), _door_choice()]
	if switches:
		out += [_heading("Weichen"), TvLook.choice(["Von Hand", "Nach Fahrweg"], int(settings.auto_switches), func(i: int) -> void: _change(func() -> void: settings.auto_switches = i == 1))]
	return out


## Auswahl der Fahrgastwagen und darunter ihrer Wagennummer. automatic: Text für den Eintrag ohne eigene Wahl.
func car_picker(automatic: String, chosen := Callable()) -> Control:
	var both := VBoxContainer.new()
	both.add_theme_constant_override("separation", 8)
	var picker := OptionButton.new()
	var numbers := OptionButton.new()
	picker.name = "Wagenwahl"
	numbers.name = "Nummernwahl"
	for choice: OptionButton in [picker, numbers]:
		choice.custom_minimum_size = Vector2(0, 54)
		choice.add_theme_font_size_override("font_size", 18)
		both.add_child(choice)
	picker.add_item(automatic)
	var list := func() -> void:
		numbers.clear()
		numbers.add_item("Beliebige Wagennummer", 0)
		for number: int in _numbers_of(_car):
			var given: String = _parts_of(_car).get("names", {}).get(number, "")
			numbers.add_item("Wagen %d%s" % [number, " „%s“" % given if given != "" else ""], number)
			if number == _number:
				numbers.select(numbers.item_count - 1)
		numbers.visible = numbers.item_count > 2
	for i in shifts.pool.size():
		picker.add_item(shifts.pool[i][1])
		if shifts.pool[i][0] == _car:
			picker.select(i + 1)
	picker.item_selected.connect(func(i: int) -> void:
		_car = shifts.pool[i - 1][0] if i > 0 else ""
		_number = 0
		list.call()
		if chosen.is_valid():
			chosen.call())
	numbers.item_selected.connect(func(i: int) -> void:
		_number = numbers.get_item_id(i)
		if chosen.is_valid():
			chosen.call())
	list.call()
	return both


func _parts_of(car: String) -> Dictionary:
	for entry: Array in shifts.pool:
		if entry[0] == car:
			return entry[2] if entry.size() > 2 else {}
	return {}


func _numbers_of(car: String) -> Array:
	return _parts_of(car).get("numbers", [])


func _door_choice() -> Control:
	return TvLook.choice(["Fahrgäste drücken", "Alle öffnen"], int(not settings.doors_by_passengers), func(i: int) -> void: _change(func() -> void: settings.doors_by_passengers = i == 0))


# --- Sitzungen ---------------------------------------------------------------------------------------------------------

func free_session(course: String, mode := &"free") -> Dictionary:
	return {"mode": mode, "course": course, "date": day, "second": start_second(), "vehicle": own_car(), "number": own_number()}


## Gewählter Wagen, leer für den, den die Simulation einteilt.
func own_car() -> String:
	return _car if shifts.pool.any(func(entry: Array) -> bool: return entry[0] == _car) else ""


## Gewünschte Nummer dieses Wagens, 0 für irgendeine.
func own_number() -> int:
	return _number if _numbers_of(own_car()).has(_number) else 0


func trip_session(trip: TvTrip, date: String, mode := &"timetable", call_index := 0) -> Dictionary:
	return {"mode": mode, "course": String(trip.course_id), "trip": trip.trip_id, "call": call_index, "date": date, "second": maxi(0, trip.departures[call_index] - (TvShift.PLATFORM_LEAD_S if call_index == 0 else 60)),
		"vehicle": own_car() if mode == &"timetable" else "", "number": own_number() if mode == &"timetable" else 0}


## Wo ein Dienst beginnen darf: am ersten Halt der Fahrt, unterwegs nur am Hauptbahnhof und am Betriebshof. Halte derselben Station zählen einmal.
static func takeovers(trip: TvTrip) -> PackedInt32Array:
	var out := PackedInt32Array([0])
	for i in range(1, trip.names.size() - 1):
		for place: String in ["Hauptbahnhof", "Betriebshof"]:
			if trip.names[i].contains(place) and not out.has(i) and not Array(out).any(func(k: int) -> bool: return trip.names[k].contains(place)):
				out.append(i)
	return out


## Leer, wenn am Bezugstag keine passende Fahrt fährt.
func career_session(level: Dictionary) -> Dictionary:
	timetable.open_day(day)
	var trips := _main_line(timetable.trips())
	var ways := _destinations(trips)
	if ways.is_empty():
		return {}
	var way: String = ways[int(level.way) % ways.size()]
	for trip in trips:
		if trip.destination == way and trip.start_s >= level.at:
			var session := trip_session(trip, day, &"career")
			session.merge({"level": level.id, "weather": level.weather, "traffic": level.traffic, "passengers": level.passengers}, true)
			return session
	return {}


## Fahrten der Linie mit den meisten Fahrten zu ihren zwei häufigsten Zielen. Nachtfahrten und Kurzläufer bleiben weg.
static func _main_line(trips: Array[TvTrip]) -> Array[TvTrip]:
	var top := func(names: Array, count: int) -> Array:
		var often := {}
		for name: String in names:
			often[name] = often.get(name, 0) + 1
		var order := often.keys()
		order.sort_custom(func(a: String, b: String) -> bool: return often[a] > often[b] or often[a] == often[b] and a < b)
		return order.slice(0, count)
	var line: Array = top.call(trips.map(func(t: TvTrip) -> String: return t.line), 1)
	var of_line := trips.filter(func(t: TvTrip) -> bool: return line.has(t.line))
	var ways: Array = top.call(of_line.map(func(t: TvTrip) -> String: return t.destination), 2)
	return of_line.filter(func(t: TvTrip) -> bool: return ways.has(t.destination))


static func _destinations(trips: Array[TvTrip]) -> PackedStringArray:
	var out := PackedStringArray()
	for trip in trips:
		if not out.has(trip.destination):
			out.append(trip.destination)
	out.sort()
	return out


# --- Modi ----------------------------------------------------------------------------------------------------------------

func show_free() -> void:
	var courses := timetable.free_courses()
	var routes := VBoxContainer.new()
	var group := ButtonGroup.new()
	_free_course = clampi(_free_course, 0, maxi(courses.size() - 1, 0))
	timetable.open_day(day)
	for entry in _ways():
		var i: int = entry[0]
		var made := TvLook.button(entry[1], func() -> void: _free_course = i)
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = i == _free_course
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		made.add_theme_font_size_override("font_size", 18)
		made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		routes.add_child(made)
	# Nur die Fahrwege rollen, „Losfahren“ bleibt auch bei vielen Linien sichtbar.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	routes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(routes)
	var picker := _column([_heading("Fahrweg"), scroll, TvLook.button("Losfahren", func() -> void: start_pressed.emit(free_session(courses[_free_course])), true)])
	picker.set_meta(OWN_SCROLL, true)
	_mode_page("Freie Fahrt", "Kein Fahrplan. Betriebstag für den Verkehr: %s" % _date(day), [picker, _conditions(true, true, true)], show_free)
	if group.get_pressed_button():
		_reveal(scroll, group.get_pressed_button())


func show_timetable() -> void:
	if _tt_day == "" or not days.has(_tt_day):
		_tt_day = day
	timetable.open_day(_tt_day)
	var trips := timetable.trips()
	if trips.is_empty():
		_mode_page("Fahrplan", _date(_tt_day), [[_note("Für diesen Tag enthält das Paket keinen Fahrplan.")]], show_timetable)
		return
	var lines := PackedStringArray()
	for trip in trips:
		if not lines.has(trip.line):
			lines.append(trip.line)
	lines.sort()
	if not lines.has(_tt_line):
		_tt_line = lines[0]
	trips = trips.filter(func(t: TvTrip) -> bool: return t.line == _tt_line)
	var ways := _destinations(trips)
	if not ways.has(_tt_way):       # Vorgabe: die Richtung mit den meisten Fahrten, nicht eine verkürzte
		var count := func(way: String) -> int: return trips.filter(func(t: TvTrip) -> bool: return t.destination == way).size()
		_tt_way = Array(ways).reduce(func(a: String, b: String) -> String: return b if count.call(b) > count.call(a) else a)
	var courses := PackedStringArray([""])
	for trip in trips:
		if trip.destination == _tt_way and not courses.has(String(trip.course_id)):
			courses.append(String(trip.course_id))
	courses.sort()
	if not courses.has(_tt_course):
		_tt_course = ""
	var shown: Array[TvTrip] = []
	for trip in trips:
		if trip.destination == _tt_way and (_tt_course == "" or String(trip.course_id) == _tt_course):
			shown.append(trip)
	var chosen: TvTrip = null
	for trip in shown:
		if trip.trip_id == _tt_trip:
			chosen = trip
	if chosen == null:
		# Vorgabe: die nächste Fahrt ab der jetzigen Uhrzeit, sonst die erste.
		var now := Time.get_time_dict_from_system()
		var second: int = now.hour * 3600 + now.minute * 60
		chosen = shown[0]
		for trip in shown:
			if trip.start_s >= second:
				chosen = trip
				break
	_tt_trip = chosen.trip_id

	var steps := HBoxContainer.new()
	var at := days.find(_tt_day)
	for step: Array in [["‹", -1], ["", 0], ["›", 1]]:
		if step[1] == 0:
			var label := TvLook.label(_date(_tt_day), 19)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			steps.add_child(label)
		else:
			var button := TvLook.button(step[0], func() -> void:
				_tt_day = days[clampi(at + step[1], 0, days.size() - 1)]
				_tt_trip = &""
				show_timetable())
			button.custom_minimum_size = Vector2(56, 48)
			button.disabled = at + step[1] < 0 or at + step[1] >= days.size()
			steps.add_child(button)
	var choice := TvLook.choice(Array(ways).map(func(w: String) -> String: return "› " + w), ways.find(_tt_way), func(i: int) -> void:
		_tt_way = ways[i]
		_tt_trip = &""
		show_timetable(), 2 if ways.size() > 2 else 0)
	for button: Button in choice.get_children():
		button.add_theme_font_size_override("font_size", 16)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.custom_minimum_size = Vector2(0, 48)
	var course_choice := OptionButton.new()
	for course in courses:
		course_choice.add_item("Alle Kurse" if course == "" else timetable.course_title(course))
	course_choice.selected = courses.find(_tt_course)
	course_choice.custom_minimum_size = Vector2(0, 48)
	course_choice.item_selected.connect(func(i: int) -> void:
		_tt_course = courses[i]
		_tt_trip = &""
		show_timetable())

	var selection := HBoxContainer.new()
	if lines.size() > 1:
		var line_choice := OptionButton.new()
		for number in lines:
			line_choice.add_item("Linie %s" % number)
		line_choice.selected = lines.find(_tt_line)
		line_choice.custom_minimum_size = Vector2(0, 48)
		line_choice.item_selected.connect(func(i: int) -> void:
			_tt_line = lines[i]
			_tt_way = ""
			_tt_course = ""
			_tt_trip = &""
			show_timetable())
		selection.add_child(line_choice)
	course_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection.add_child(course_choice)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var group := ButtonGroup.new()
	var pressed: Button = null
	for trip in shown:
		var made := TvLook.button("%s · %s" % [_clock(trip.start_s), timetable.course_title(trip.course_id)], func() -> void:
			_tt_trip = trip.trip_id
			show_timetable())
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = trip.trip_id == _tt_trip
		made.custom_minimum_size = Vector2(0, 46)
		made.add_theme_font_size_override("font_size", 18)
		if made.button_pressed:
			pressed = made
		list.add_child(made)

	var from := takeovers(chosen)
	if not from.has(_tt_call):
		_tt_call = 0
	var stops: Array = [_heading("Fahrplan: %s › %s" % [chosen.names[0], chosen.destination])]
	for i in chosen.names.size():
		var time := chosen.departures[i] if i < chosen.names.size() - 1 else chosen.arrivals[i]
		stops.append(TvLook.label("%s  %s" % [_clock(time), chosen.names[i]], 17))
	for trip in trips:
		if trip.course_id == chosen.course_id and trip.start_s >= chosen.end_s:
			stops.append(_note("Danach %s nach %s" % [_clock(trip.start_s), trip.destination]))
			break
	# Nur die Halte rollen, „Dienst beginnen“ bleibt sichtbar.
	var way := ScrollContainer.new()
	way.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	way.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var halts := _column(stops)
	halts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	way.add_child(halts)
	var parts: Array = [way]
	if from.size() > 1:
		var labels := Array(from).map(func(k: int) -> String: return "%s %s" % [_clock(chosen.departures[k]), chosen.names[k]])
		var takeover := TvLook.choice(labels, from.find(_tt_call), func(i: int) -> void: _tt_call = from[i], 1)
		takeover.name = "Übernahme"
		for button: Button in takeover.get_children():
			button.add_theme_font_size_override("font_size", 16)
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.custom_minimum_size = Vector2(0, 44)
		parts += [_heading("Übernahme"), takeover]
	parts.append(TvLook.button("Dienst beginnen", func() -> void: start_pressed.emit(trip_session(chosen, _tt_day, &"timetable", _tt_call)), true))
	var plan := _column(parts)
	plan.set_meta(OWN_SCROLL, true)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var picker := _column([steps, choice, selection, scroll])
	picker.set_meta(OWN_SCROLL, true)
	_mode_page("Fahrplan – Linie %s" % _tt_line, "Zeiten: %s. Kurse sind daraus abgeleitet, Fahrzeug und Umläufe nicht belegt." % facts.timetable_by,
		[picker, plan, _conditions(false, true, true)], show_timetable)
	if pressed:
		_reveal(scroll, pressed)


## Rollt die gewählte Fahrt in die Mitte, sobald die Liste ihre Größe hat.
func _reveal(scroll: ScrollContainer, button: Button) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(button) and is_instance_valid(scroll):
		scroll.scroll_vertical = int(button.position.y - (scroll.size.y - button.size.y) / 2.0)


## Stufe ist offen, wenn die vorige genug Punkte hat.
func _open_level(i: int) -> bool:
	return i == 0 or int(scores.get(CAREER[i - 1].id, -1)) >= CAREER_PASS


func show_career() -> void:
	var list := VBoxContainer.new()
	var group := ButtonGroup.new()
	while _level > 0 and not _open_level(_level):
		_level -= 1
	for i in CAREER.size():
		var level: Dictionary = CAREER[i]
		var state := "Bestwert %d" % scores[level.id] if scores.has(level.id) else ("offen" if _open_level(i) else "gesperrt")
		var made := TvLook.button("%d. %s · %s" % [i + 1, level.title, state], func() -> void:
			_level = i
			show_career())
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = i == _level
		made.disabled = not _open_level(i)
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		made.add_theme_font_size_override("font_size", 18)
		list.add_child(made)
	var level: Dictionary = CAREER[_level]
	var session := career_session(level)
	var details: Array = [TvLook.label(level.title, 24), TvLook.label(level.text, 18)]
	if session.is_empty():
		details.append(_note("Am Bezugstag fährt dafür keine passende Fahrt."))
	else:
		var trip := timetable.trip(session.trip)
		details.append(_note("%s, Linie %s um %s: %s › %s\nWetter: %s · Fahrgäste: %s · Verkehr: %s" % [_date(day), trip.line, _clock(trip.start_s), trip.names[0], trip.destination,
			WEATHER_NAMES[TvSettings.WEATHERS.find(level.weather)], PASSENGER_NAMES[level.passengers], "an" if level.traffic else "aus"]))
		details.append(TvLook.button("Dienst beginnen", func() -> void: start_pressed.emit(session), true))
	details.append(_note("Ab %d Punkten ist der nächste Dienst offen. Punkte und Bedingungen sind Spielregeln, keine Dienstvorschrift." % CAREER_PASS))
	var line := "" if session.is_empty() else " der Linie %s" % timetable.trip(session.trip).line
	_mode_page("Karriere", "Dienste nach echten Fahrzeiten%s" % line, [[list], details])


func show_historic() -> void:
	var found: Array = []
	for entry in packages.installed():
		# Ein erfundenes Testfeld ist keine historische Epoche.
		if entry.epoch != "heute" and not entry.fictional:
			found.append(entry)
	var parts: Array = [TvLook.label("Ein Stadtpaket ist genau eine Stadt in genau einer Epoche. Alte und heutige Strecken und Fahrzeuge werden nie gemischt.", 19)]
	if found.is_empty():
		parts.append(TvLook.label("Ein historisches Paket ist noch nicht vorhanden.", 21))
		parts.append(_note("Es braucht belegte Gleise, Haltestellen, Signale und Fahrzeuge zu einem Stichtag. Nichts davon wird erfunden oder aus dem heutigen Netz abgeleitet. Liegt ein geprüftes Paket vor, lässt es sich unter „Städte“ laden und wählen."))
	else:
		for entry: Dictionary in found:
			parts.append(TvLook.label("%s (%s)" % [entry.title, entry.epoch], 21))
		parts.append(_note("Ausgewählt wird unter „Städte“."))
	_mode_page("Historisch", "", [parts])


func show_shift() -> void:
	shifts.show_choice()


## Kurze Abfahrtkontrolle am Startpunkt eines Fahrwegs, ohne Dienst.
func start_inspection() -> void:
	var session := free_session(timetable.free_courses()[0], &"depot")
	session.merge({"traffic": false, "passengers": 0}, true)
	start_pressed.emit(session)


## Härtegrad. shift: für den Schichtdienst, sonst für alle anderen Modi.
func realism(shift := true) -> Array:
	return [_heading("Totmann" if shift else "Totmann auch außerhalb des Schichtdiensts"),
		TvLook.choice(["Aus", "An"], int(settings.realistic_shift if shift else settings.realistic), func(i: int) -> void: _change(func() -> void:
			if shift:
				settings.realistic_shift = i == 1
			else:
				settings.realistic = i == 1)),
		_heading("Türen nach der Freigabe"), _door_choice(),
		_heading("Totmann bedienen"), TvLook.choice(["Halten", "Antippen"], int(settings.deadman_pulse), func(i: int) -> void: _change(func() -> void: settings.deadman_pulse = i == 1)),
		_heading("Störungen, Pannen, Krankmeldungen"), TvLook.choice(["Keine", "Normal", "Viele"], settings.trouble, func(i: int) -> void: _change(func() -> void: settings.trouble = i))]


func show_works() -> void:
	if works.is_empty():
		_mode_page("Arbeitswagen", "", [[TvLook.label("Kein Stadtpaket enthält einen Arbeitswagen.", 19)]])
		return
	var here: Array = works.filter(func(entry: Dictionary) -> bool: return entry.package == package.package_id)
	var chosen := here.filter(func(entry: Dictionary) -> bool: return entry.id == _work_car)
	if chosen.is_empty():
		chosen = here
	if chosen.is_empty():
		_mode_page("Arbeitswagen", "", [_work_list(""), [_note("Für %s ist kein Arbeitswagen belegt. Ein Wagen aus einer anderen Stadt lädt deren Netz." % package.city)]])
		return
	var car: Dictionary = chosen[0]
	_work_car = car.id
	var tasks: Array = car.tasks
	if not tasks.has(_work_task):
		_work_task = tasks[0]
	var cars := _work_list(_work_car)

	var ways := _ways()
	var way := OptionButton.new()
	for entry: Array in ways:
		way.add_item(entry[1])
		if entry[0] == _free_course:
			way.selected = way.item_count - 1
	if way.selected < 0:
		way.selected = 0
	way.custom_minimum_size = Vector2(0, 48)
	way.clip_text = true
	way.item_selected.connect(func(i: int) -> void: _free_course = ways[i][0])
	var row: Array = TvWorkOrder.TASKS[_work_task]
	var job := [_heading("Auftrag"),
		TvLook.choice(tasks.map(func(t: StringName) -> String: return TvWorkOrder.TASKS[t][0]), tasks.find(_work_task), func(i: int) -> void:
			_work_task = tasks[i]
			show_works(), 1 if tasks.size() > 2 else 0),
		TvLook.label("%d m mit %d bis %d km/h. %s" % [roundi(row[4]), roundi(row[2]), roundi(row[3]), row[5]], 17), _heading("Fahrweg"), way,
		TvLook.button("Losfahren", func() -> void: start_pressed.emit(work_session(car, _work_task, timetable.free_courses()[ways[way.selected][0]])), true)]
	var info := [TvLook.label("%s%s. %s." % [car.name, ", Baujahr " + str(car.from) if car.from else "", car.designation], 18)]
	if car.guest:
		info.append(TvLook.label("Dieser Wagen gehört nach %s und fuhr hier nie. Er ist als Gast dabei, weil es für seine Stadt noch kein Gleisnetz im Spiel gibt." % car.home, 17, TvLook.SOFT))
	info.append(_note("Wagen, Nummer und Verwendung sind belegt. Aussehen, Geräte und Kennlinien sind Platzhalter, Aufträge und Tempobereiche eine Spielregel."))
	_mode_page("Arbeitswagen", "Ein Wagen aus einer anderen Stadt lädt deren Netz.", [cars, _column(job), _column(info + (_conditions(true, false, true, _work_task != &"snow_clearing", false)))])
	var scroll: ScrollContainer = cars.get_node("Liste")
	for button: Button in scroll.get_child(0).get_children().filter(func(node: Node) -> bool: return node is Button and node.button_pressed):
		_reveal(scroll, button)


## Alle Arbeitswagen, nach Städten geordnet. Einer aus einer anderen Stadt wechselt dorthin.
func _work_list(chosen: String) -> VBoxContainer:
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var group := ButtonGroup.new()
	var home := ""
	for entry: Dictionary in works:
		if entry.home != home:
			home = entry.home
			list.add_child(_heading(home))
		var made := TvLook.button(entry.name, func() -> void:
			_work_car = entry.id
			if entry.package == package.package_id:
				show_works()
			else:
				city_pressed.emit(entry.package, show_works))
		made.toggle_mode = true
		made.button_group = group
		made.button_pressed = entry.id == chosen
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		made.add_theme_font_size_override("font_size", 17)
		made.custom_minimum_size = Vector2(0, 50)
		list.add_child(made)
	var scroll := ScrollContainer.new()
	scroll.name = "Liste"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var cars := _column([scroll])
	cars.set_meta(OWN_SCROLL, true)
	return cars


## Fahrwege der freien Fahrt ohne Doppelte, als [Nummer in free_courses(), Beschriftung].
func _ways() -> Array:
	var courses := timetable.free_courses()
	timetable.open_day(day)
	var seen := {}
	var out := []
	for i in courses.size():
		var trip := timetable.trip(StringName(courses[i]))
		# Mehrere Linien können denselben Weg zum selben Ziel haben.
		var way := "%s>%s" % [trip.platform_ids, trip.destination] if trip else courses[i]
		if not seen.has(way):
			seen[way] = true
			out.append([i, "%s › %s" % [trip.names[0], trip.destination] if trip and trip.names.size() > 1 else timetable.course_title(courses[i])])
	return out


func work_session(car: Dictionary, task: StringName, course: String) -> Dictionary:
	var session := free_session(course, &"works")
	session.merge({"vehicle": car.id, "task": task, "guest": car.home if car.guest else "", "passengers": 0}, true)
	if task == &"snow_clearing":
		session.weather = &"snow"
	return session


func show_explore() -> void:
	_mode_page("Erkundung", "Freie Kamera über der Stadt",
		[[TvLook.label("Die Bahnen nach Fahrplan, Straßenverkehr und Fahrgäste laufen weiter, ohne dass du ein Fahrzeug führst.", 19),
			_note("Ziehen dreht den Blick. Mausrad oder zwei Finger bewegen die Kamera vor, zurück und seitwärts."),
			TvLook.button("Erkunden", func() -> void: start_pressed.emit({"mode": &"explore", "course": "", "date": day, "second": start_second()}), true)],
		_conditions(true, true, false)], show_explore)


func show_packages() -> void:
	_package_page = PackagePage.new()
	_package_page.build(packages, settings, package.get("package_id", ""))
	_package_page.chosen.connect(func(id: String) -> void: city_pressed.emit(id, Callable()))
	_shade.color.a = 1.0
	var side := _column([_package_page.sidebar])
	if package:
		side.add_child(TvLook.button("Zurück", show_start))
	else:      # erster Start ohne Stadt
		side.add_child(TvLook.button("Updates", show_updates))
	_page("Städte" if package else "Willkommen bei Tramverse", "Du entscheidest, was auf deinem Gerät liegt. Geladene Städte laufen ohne Netz und ohne Konto.", [_package_page, side])
	_inner = not package.is_empty()
	leave = _close_app


func _close_app() -> void:
	get_tree().quit()


## Auf das Fenster gezogene Stadtdateien.
func open_files(paths: PackedStringArray) -> void:
	if _paused or not visible or packages == null:
		return
	show_packages()
	_package_page.open_files(paths)


func show_updates() -> void:
	var page := UpdatePage.new()
	page.build(updater, settings)
	_shade.color.a = 1.0
	_page("Updates", "Neue Fassungen von Tramverse kommen über HTTPS von GitHub.", [page, _column([TvLook.button("Zurück", _back)])])
	_inner = true


# --- Pause, Abschluss, Einstellungen --------------------------------------------------------------------------------------

func show_pause(mode := &"free") -> void:
	_paused = true
	_pause_mode = mode
	_shade.color.a = 0.62
	var left: Array = [TvLook.button("Weiter", func() -> void: resume_pressed.emit(), true)]
	if mode != &"explore":
		left.append(TvLook.button("Kamera wechseln", func() -> void: view_pressed.emit()))
	left.append_array([TvLook.button("Neu beginnen", func() -> void: restart_pressed.emit()), TvLook.button("Zum Startmenü", func() -> void: quit_pressed.emit()),
		TvLook.button("Einstellungen", _show_settings), TvLook.button("Hinweise und Lizenzen", _show_info)])
	# Im Karrieredienst gehört das Wetter zum Dienst und lässt sich nicht ändern.
	var middle := _conditions(false, false, mode != &"explore", mode != &"career")
	var page := SettingsPage.new(settings, _change)
	_page("Pause", package.get("title", ""), [_column(left), _column(middle), _column(page.sound() + page.picture())])
	leave = func() -> void: resume_pressed.emit()


const CODES := {&"speed": "Geschwindigkeit", &"signal": "Halt zeigendes Signal", &"route": "Fahrweg ohne Freigabe", &"collision": "Zusammenstoß", &"derailment": "Entgleisung",
	&"distance": "Abstand", &"early": "Zu früh abgefahren", &"doors": "Türen zu früh geschlossen", &"missed": "Haltestelle ausgelassen", &"deadman": "Zwangsbremsung durch den Totmann",
	&"ramp": "Rampe nicht angelegt", &"traffic": "Unfall im Straßenverkehr", &"siren": "Einsatzfahrzeug behindert", &"person": "Personenunfall"}


## Verstöße oder Hinweise gezählt, zum Beispiel „Abstand (2)“.
static func tally(codes: Array) -> String:
	var count := {}
	for code: String in codes:
		count[code] = count.get(code, 0) + 1
	var out := PackedStringArray()
	for code: String in count:
		out.append("%s (%d)" % [CODES.get(StringName(code), code), count[code]])
	return ", ".join(out) if not out.is_empty() else "keine"


## Fahrtabschluss aus TvSimulationApi.trip_report().
func show_report(report: Dictionary, can_continue: bool, mode: StringName, derailed := false, title := "") -> void:
	_paused = true
	_shade.color.a = 0.75
	@warning_ignore("integer_division")
	var delay := func(s: int) -> String: return "%s%d:%02d" % ["+" if s > 0 else "−" if s < 0 else "±", absi(s) / 60, absi(s) % 60]
	var result: Array = [TvLook.label("%d von 100 Punkten" % report.score, 34),
		TvLook.label("Halte: %d bedient, %d ausgelassen" % [report.served, report.missed], 19),
		TvLook.label("Mittlere Abweichung vom Haltepunkt: %s m" % String.num(report.offset_m, 1).replace(".", ","), 19),
		TvLook.label("Verspätung am Ziel: %s, höchstens %s" % [delay.call(report.delay_s), delay.call(report.max_delay_s)], 19),
		TvLook.label("Verstöße: %s" % tally(report.violations), 19), TvLook.label("Hinweise: %s" % tally(report.warnings), 19),
		_note("Grenzwerte und Punkte sind eine Spielregel, keine Dienstvorschrift.")]
	var buttons: Array = []
	if can_continue:
		buttons.append(TvLook.button("Weiterfahren", func() -> void: resume_pressed.emit(), true))
	buttons.append(TvLook.button("Fahrt wiederholen", func() -> void: restart_pressed.emit(), not can_continue))
	if mode == &"career":
		buttons.append(TvLook.button("Zur Karriere", func() -> void:
			quit_pressed.emit()
			show_career()))
	buttons.append(TvLook.button("Zum Startmenü", func() -> void: quit_pressed.emit()))
	_page(title if title != "" else "Fahrzeug entgleist" if derailed else "Fahrtabschluss – Linie %s › %s" % [report.line, report.destination], "", [_column(result), _column(buttons)])
	leave = func() -> void: (resume_pressed if can_continue else quit_pressed).emit()


## Schwarz, danach blendet die Seite langsam auf.
func fade_in() -> void:
	_shade.color.a = 1.0
	_center.modulate.a = 0.0
	create_tween().tween_property(_center, "modulate:a", 1.0, 2.0)


## Abschluss eines Arbeitsauftrags. work aus TvWorkOrder.report(), report aus der Simulation.
func show_work_report(work: Dictionary, report: Dictionary, can_continue: bool) -> void:
	_paused = true
	_shade.color.a = 0.75
	var broken: int = report.get("violations", []).filter(func(code: StringName) -> bool: return code != &"missed").size()
	var result: Array = [TvLook.label("Auftrag erledigt" if work.finished else "Auftrag nicht fertig", 34),
		TvLook.label("%d von %d m bearbeitet" % [roundi(work.covered_m), roundi(work.target_m)], 19),
		TvLook.label("%s wegen zu hohem Tempo unterbrochen: %d-mal" % [work.tool, work.lifted], 19), TvLook.label("Verstöße: %d" % broken, 19),
		_note("Aufträge und Tempobereiche sind eine Spielregel, keine Dienstvorschrift.")]
	if work.passed + work.missed > 0:
		result.insert(3, TvLook.label("Übungen des Fahrlehrerpults: %d bestanden, %d nicht" % [work.passed, work.missed], 19))
	var buttons: Array = []
	if can_continue:
		buttons.append(TvLook.button("Weiterarbeiten", func() -> void: resume_pressed.emit(), true))
	buttons.append(TvLook.button("Auftrag wiederholen", func() -> void: restart_pressed.emit(), not can_continue))
	buttons.append(TvLook.button("Zum Startmenü", func() -> void: quit_pressed.emit()))
	_page(work.title, "", [_column(result), _column(buttons)])
	leave = func() -> void: (resume_pressed if can_continue else quit_pressed).emit()


func _back() -> void:
	if package.is_empty():
		show_packages()
		return
	if _paused:
		show_pause(_pause_mode)
	else:
		show_start()


func _show_settings() -> void:
	var page := SettingsPage.new(settings, _change)
	_page("Einstellungen", "Alles gilt sofort und bleibt gespeichert.", [_column(page.picture() + [TvLook.button("Zurück", _back, true)]), _column(page.frames() + page.sound()),
		_column(page.controls() + realism(false))])
	_inner = true


func _show_info() -> void:
	var keys := "Tastatur: W/S Fahrhebel, Rücktaste Gefahrbremse, Leertaste Klingel, X Sand, T/G Türen, R/F Fahrtrichtung, P Feststellbremse, Pfeile Weiche, C Kamera, Q Totmann, B Batterie, J Fahrerstand, V vordere Tür, O Innenlicht, 1 bis 5 Handlungen links im Bild, E Gerät am Arbeitswagen, Esc Pause. Blick: ziehen, zoomen mit zwei Fingern oder Mausrad."
	_page("Hinweise und Lizenzen", "", [_column([TvLook.label(_notice(), 18), TvLook.label(keys, 18, TvLook.SOFT), TvLook.button("Zurück", _back, true)]), _column([TvLook.label(licenses, 16, TvLook.SOFT)])])
	_inner = true


func show_loading(text: String) -> void:
	_shade.color.a = 1.0
	_page("Tramverse", package.get("title", ""), [_column([TvLook.label(text, 24)])])


func show_error(text: String) -> void:
	_shade.color.a = 1.0
	var parts: Array = [TvLook.label(text, 22)]
	if timetable != null:
		parts.append(TvLook.button("Zum Startmenü", func() -> void: quit_pressed.emit()))
	if packages != null:      # beschädigte Stadt neu laden oder entfernen
		parts.append(TvLook.button("Städte verwalten", show_packages))
	_page("Das hat nicht geklappt", "", [_column(parts)])
	if timetable != null:
		leave = func() -> void: quit_pressed.emit()
	elif packages != null:
		leave = show_packages


## Die App wurde beim letzten Mal beendet, während diese Stadt geladen wurde. Nicht gleich wieder hineinlaufen, sondern fragen.
func show_rescue(entry: Dictionary) -> void:
	_shade.color.a = 1.0
	var again := func() -> void: city_pressed.emit(entry.package_id, Callable())
	var parts: Array = [TvLook.label("Beim letzten Mal wurde Tramverse beendet, während %s geladen wurde." % entry.city, 22),
		_note("Ist das schon öfter passiert, hilft meist die niedrige Grafik oder eine andere Stadt. Unter „Städte verwalten“ lässt sich die Stadt auch kleiner oder neu laden."),
		TvLook.button("Noch einmal laden", again, true)]
	if settings.quality > 0:
		parts.append(TvLook.button("Mit niedriger Grafik laden", func() -> void:
			settings.quality = 0
			settings.save_file()
			again.call()))
	parts.append(TvLook.button("Städte verwalten", show_packages))
	_page("Willkommen zurück", "", [_column(parts)])
	leave = _close_app


## Zurück-Taste oder Wischen vom Rand: Unterseite verlassen, Pause beenden oder auf der Startseite die App schließen. Alle anderen
## Seiten bleiben stehen. Ein versehentlicher Wisch beim Laden oder mitten im Dienst darf die App nicht beenden.
func go_back() -> void:
	if _inner:
		_back()
	elif leave.is_valid():
		leave.call()


func _show_board() -> void:
	var board := preload("res://app/board.gd").new()
	_page("Abfahrtstafeln", "Offline · Sollzeiten", [board, board.results])
	_inner = true
	board.setup(_back)
