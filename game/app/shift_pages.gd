class_name TvShiftPages
extends RefCounted
## Seiten des Schichtdiensts im Menü: Dienst wählen, Dienstplan, Mängelbuch, Endhalt, Übergabe und Abrechnung.

const SAVE_FILE := "user://schicht.json"
const STARTS := [["Früh", 5 * 3600], ["Vormittag", 9 * 3600], ["Nachmittag", 14 * 3600], ["Abend", 19 * 3600]]

var shift: TvShift
## Fahrgastwagen des Pakets, siehe TvShift.pool. main.gd füllt ihn.
var pool: Array = []
## Fester Zufall für Prüfungen, -1 würfelt.
var seed_value := -1
var _menu: TvMenu
var _start := 1
var _line := ""


func _init(menu: TvMenu) -> void:
	_menu = menu


static func clock(second: int) -> String:
	@warning_ignore("integer_division")
	return "%02d:%02d" % [second / 3600 % 24, second / 60 % 60]


func _lines() -> PackedStringArray:
	_menu.timetable.open_day(_menu.day)
	var out := PackedStringArray()
	for trip in _menu.timetable.trips():
		if not out.has(trip.line):
			out.append(trip.line)
	out.sort()
	return out


func show_choice() -> void:
	var settings := _menu.settings
	var lines := _lines()
	if lines.is_empty() or pool.is_empty():
		_menu._mode_page("Schichtdienst", "", [[_menu._note("Ohne Fahrplan am Bezugstag gibt es keinen Dienst."), TvLook.button("Nur Abfahrtkontrolle", _menu.start_inspection)]], show_choice)
		return
	if not lines.has(_line):
		_line = lines[0]
	var left: Array = []
	var saved := read()
	if saved:
		left.append(TvLook.button("Dienst fortsetzen: Linie %s, Fahrt %d von %d" % [saved.line, saved.index + 1, saved.trip_ids.size()], func() -> void:
			shift = saved
			show_plan(), true))
	if lines.size() > 1:
		left.append_array([_menu._heading("Linie"), TvLook.choice(Array(lines), lines.find(_line), func(i: int) -> void: _line = lines[i], 4)])
	left.append_array([_menu._heading("Dienstbeginn"), TvLook.choice(STARTS.map(func(row: Array) -> String: return row[0]), _start, func(i: int) -> void: _start = i, 2),
		_menu._heading("Dienstlänge"), TvLook.choice(TvShift.LENGTH_NAMES, settings.shift_length, func(i: int) -> void: _menu._change(func() -> void: settings.shift_length = i)),
		_menu._note("Kurz: zwei Fahrten. Mittel: etwa zwei Stunden. Voll: bis acht Stunden mit Pause. An jedem Endhalt wird gespeichert."),
		TvLook.button("Dienst antreten", new_shift, not saved), TvLook.button("Nur Abfahrtkontrolle", _menu.start_inspection)])
	_menu._mode_page("Schichtdienst", "Wagen aufrüsten, fahren, abgelöst werden", [left, _menu.realism() + _menu._conditions(false, true, true, true, false) + [_menu._heading("Türen nach der Freigabe"), _menu._door_choice()]], show_choice)


func new_shift() -> void:
	var lines := _lines()
	if not lines.has(_line):
		_line = lines[0] if not lines.is_empty() else ""
	var made := TvShift.new()
	var start: int = STARTS[_start][1]
	var chance := seed_value if seed_value >= 0 else int(Time.get_unix_time_from_system()) * 7 + Time.get_ticks_msec()
	var trips := _menu.timetable.trips()
	var plan := func(from_s: int) -> bool: return made.plan(_menu.day, trips, _line, from_s, _menu.settings.shift_length, _menu.settings.trouble, pool, chance)
	if not plan.call(start) and not plan.call(0):
		show_choice()
		return
	shift = made
	write()
	show_plan()


func _trip(id: StringName) -> TvTrip:
	_menu.timetable.open_day(shift.date)
	return _menu.timetable.trip(id)


func show_plan() -> void:
	var list: Array = [TvLook.label("%s · Linie %s" % [_menu._date(shift.date), shift.line], 21)]
	for i in shift.trip_ids.size():
		var trip := _trip(shift.trip_ids[i])
		list.append(TvLook.label("%s  %s %s › %s" % [clock(trip.start_s), "✓" if i < shift.index else " ", trip.names[0], trip.destination], 17, TvLook.SOFT if i < shift.index else TvLook.INK))
	var last := _trip(shift.trip_ids[-1])
	list.append(TvLook.label("Ablösung um %s: %s" % [clock(last.end_s), last.names[-1]], 18))
	var fresh := shift.index == 0
	# Wer in der Halle beginnt, erfährt seinen Wagen erst von der Leitstelle
	var waiting := fresh and shift.starts_in_hall
	var info: Array = [TvLook.label("Dein Wagen: Die Leitstelle teilt ihn dir zu." if waiting else "%s, %s" % [shift.vehicle_name, shift.car_title()], 21)]
	if not waiting:
		info.append(_menu._note("Von der Leitstelle zugeteilt. Die Wagennummer %s." % ("steht in der Wagenparkliste" if shift.real_number else "ist eine Spielnummer")))
	if shift.sick > 0:
		info.append(TvLook.label("%d %s heute krankgemeldet. %s" % [shift.sick, "Person ist" if shift.sick == 1 else "Personen sind", "Es fallen %d Fahrten aus, an den Halten warten mehr Leute." % shift.cancelled.size() if not shift.cancelled.is_empty() else "Alle Fahrten sind trotzdem besetzt."], 18))
	else:
		info.append(TvLook.label("Alle Dienste sind besetzt.", 18))
	if fresh and shift.starts_in_hall:
		info.append(TvLook.label("Dienstbeginn %s auf dem Betriebshof. Dort ruft dich die Leitstelle an. Danach machst du den Rundgang und rüstest auf." % clock(shift.clock), 18))
		info.append(TvLook.button("Auf den Hof", func() -> void: _menu.start_pressed.emit(hall_session()), true))
	elif fresh:
		var told := shift.faults.slice(0, 1)
		info.append(TvLook.label("Du übernimmst den Wagen am Halt %s. %s" % [_trip(shift.trip_id()).names[0], "Übergabezettel: %s." % TvFault.CATALOG[told[0].id].label if not told.is_empty() else "Übergabezettel: keine Mängel."], 18))
		info.append(TvLook.button("Wagen übernehmen", func() -> void:
			if not told.is_empty():
				shift.report(told[0].id, &"relief")
			shift.leave()
			start_trip(), true))
	else:
		info.append(TvLook.button("Nächste Fahrt um %s" % clock(_trip(shift.trip_id()).start_s), start_trip, true))
	info.append(_menu._note("Fahrten und Zeiten stehen im Fahrplan. Dienstzuschnitt, Krankmeldungen, Wagen und Mängel sind Spielregel."))
	_menu._mode_page("Dienstplan", "Dienst %s" % TvShift.LENGTH_NAMES[shift.length].to_lower(), [list, info])


static func _duration(seconds: int) -> String:
	@warning_ignore("integer_division")
	return "%d:%02d min" % [seconds / 60, seconds % 60]


func hall_session() -> Dictionary:
	var trip := _trip(shift.trip_id())
	return {"mode": &"hall", "course": String(trip.course_id), "trip": trip.trip_id, "date": shift.date, "second": maxi(shift.clock, 0), "vehicle": String(shift.vehicle), "traffic": false, "passengers": 0}


func trip_session() -> Dictionary:
	var trip := _trip(shift.trip_id())
	var out := _menu.trip_session(trip, shift.date, &"shift")
	out.merge({"second": maxi(shift.start_second(trip), 0), "vehicle": String(shift.vehicle), "passengers": minf(_menu.settings.passengers * (1.5 if not shift.cancelled.is_empty() else 1.0), 3.0)}, true)
	return out


func start_trip() -> void:
	write()
	_menu.start_pressed.emit(trip_session())


## Drei Ziele der Linie für die Anzeige, das richtige zuerst.
func signs() -> PackedStringArray:
	var out := PackedStringArray([_trip(shift.trip_id()).destination])
	for trip in _menu.timetable.trips():
		if not out.has(trip.destination) and out.size() < 3:
			out.append(trip.destination)
	for name: String in ["Betriebsfahrt", "Nicht einsteigen"]:
		if out.size() < 3:
			out.append(name)
	return out


## Was die Leitstelle zum Dienstbeginn sagt. track: Nummer des Gleises in der Halle, leer ohne.
func call_text(track: String) -> String:
	var trip := _trip(shift.trip_id())
	@warning_ignore("integer_division")
	var hour := shift.clock / 3600 % 24
	var greeting := "Guten Morgen" if hour >= 3 and hour < 10 else "Guten Tag" if hour >= 10 and hour < 18 else "Guten Abend"
	var where := "" if track == "" else " auf Gleis %s" % track
	var car := "%s, %s%s" % [shift.vehicle_name, shift.car_title(), where]
	var opening := "%s, hier ist die Leitstelle. Dein Wagen ist heute: %s." % [greeting, car] if shift.swaps == 0 else "Hier ist die Leitstelle. Dann nimm diesen: %s." % car
	return "%s\nLinie %s, Abfahrt %s ab %s nach %s." % [opening, shift.line, clock(trip.start_s), trip.names[0], trip.destination]


## Mängelbuch nach dem Aufrüsten.
func show_book() -> void:
	var parts: Array = []
	var open := shift.open_reports()
	for fault: TvFault in open:
		var entry: Dictionary = TvFault.CATALOG[fault.id]
		@warning_ignore("integer_division")
		var minutes: int = TvShift.REPAIR_S[fault.id] / 60
		parts.append(TvLook.label(entry.label + (" (Tür %d)" % (fault.part + 1) if fault.id in [&"door-jam", &"door-sensor"] else ""), 21))
		parts.append(_menu._note(entry.effect + (" Damit darf der Wagen nicht ausfahren." if entry.unfit else " Damit darfst du fahren.")))
		var made := TvLook.button("Werkstatt: %d min" % minutes, func() -> void:
			shift.repair(fault.id)
			show_book())
		made.name = "Reparatur_%s" % fault.id
		parts.append(made)
	if open.is_empty():
		parts.append(TvLook.label("Keine offenen Mängel." if shift.repaired.is_empty() else "Alle gemeldeten Mängel sind behoben.", 21))
	var trip := _trip(shift.trip_id())
	var late := shift.clock - trip.start_s
	var timing := ", das sind schon %d min Verspätung" % ceili(late / 60.0) if late > 0 else ", noch %s bis zur Abfahrt" % _duration(-late)
	var right: Array = [TvLook.label("Es ist %s. Deine erste Fahrt beginnt um %s%s." % [clock(shift.clock), clock(trip.start_s), timing], 19)]
	var go := TvLook.button("Ausfahrt", func() -> void:
		shift.leave()
		start_trip(), true)
	go.name = "Ausfahrt"
	go.disabled = not shift.may_leave()
	right.append(go)
	if pool.size() > 0:
		@warning_ignore("integer_division")
		right.append(TvLook.button("Anderen Wagen nehmen: %d min" % (TvShift.SWAP_S / 60), func() -> void:
			shift.swap_vehicle()
			_menu.start_pressed.emit(hall_session())))
	_menu._page("Mängelbuch", "%s, %s" % [shift.vehicle_name, shift.car_title()], [_menu._column(parts), _menu._column(right)])


## Nach einer Fahrt: Bericht, Zusatzfahrt oder nächste Fahrt.
func show_between(report: Dictionary) -> void:
	write()
	var left: Array = [TvLook.label("%d von 100 Punkten" % report.get("score", 0), 30), TvLook.label("Halte: %d bedient, %d ausgelassen" % [report.get("served", 0), report.get("missed", 0)], 19),
		TvLook.label("Verstöße: %s" % _menu.tally(report.get("violations", [])), 19), TvLook.label("Hinweise: %s" % _menu.tally(report.get("warnings", [])), 19)]
	var right: Array = []
	var trip := _trip(shift.trip_id())
	@warning_ignore("integer_division")
	var wait := (trip.start_s - shift.clock) / 60
	right.append(TvLook.label("Nächste Fahrt um %s: %s › %s" % [clock(trip.start_s), trip.names[0], trip.destination], 21))
	if wait >= 25:
		right.append(TvLook.label("Bis dahin hast du %d min Pause." % wait, 18))
	elif wait > 3:
		right.append(_menu._note("Dazwischen liegen %d min außerhalb des abgebildeten Netzes. Die Uhr springt weiter." % wait))
	right.append(TvLook.button("Weiter", start_trip, true))
	if _break_s() >= 120:
		right.append(TvLook.button("%s machen" % ("Pause" if _break_s() >= 600 else "Kurze Pause"), show_break.bind(report)))
	right.append(TvLook.button("Bei der Leitstelle nachfragen", show_inquiry.bind(report)))
	right.append(TvLook.button("Dienst unterbrechen, Stand ist gespeichert", func() -> void: _menu.quit_pressed.emit()))
	_menu._page("Endhalt", "Fahrt %d von %d geschafft" % [shift.index, shift.trip_ids.size()], [_menu._column(left), _menu._column(right)])
	_menu.leave = func() -> void: _menu.quit_pressed.emit()      # der Stand ist gespeichert


## Zeit für eine Pause am Endhalt: bis der Wagen wieder am Bahnsteig stehen muss.
func _break_s() -> int:
	return maxi(_trip(shift.trip_id()).start_s - TvShift.PLATFORM_LEAD_S - shift.clock, 0)


## Pause am Endhalt. Die Uhr läuft bis kurz vor die Abfahrt, das ist Spielregel.
func show_break(report: Dictionary) -> void:
	var seconds := _break_s()
	shift.clock += seconds
	write()
	@warning_ignore("integer_division")
	var minutes := seconds / 60
	_menu._page("Pause", "Bis %s" % clock(shift.clock), [_menu._column([
		TvLook.label("Du hast %d min Pause gemacht." % minutes, 24),
		TvLook.label("Um %s ist Abfahrt nach %s." % [clock(_trip(shift.trip_id()).start_s), _trip(shift.trip_id()).destination], 19),
		TvLook.button("Weiter zur Abfahrt", start_trip, true),
		TvLook.button("Bei der Leitstelle nachfragen", show_inquiry.bind(report)),
		TvLook.button("Zurück", show_between.bind(report))])])
	_menu.leave = show_between.bind(report)


## Was die Leitstelle auf Nachfrage weiß: Plan, Krankmeldungen, der Wagen und die Ablösung.
func service_news() -> PackedStringArray:
	var trip := _trip(shift.trip_id())
	var out := PackedStringArray()
	var slack := trip.start_s - shift.clock
	if slack >= 0:
		out.append("Du liegst im Plan. Abfahrt um %s nach %s." % [clock(trip.start_s), trip.destination])
	else:
		out.append("Du bist %d min hinter dem Plan. Fahr los, sobald alle drin sind." % ceili(-slack / 60.0))
	if not shift.cancelled.is_empty():
		out.append("Heute sind Leute krank, %d Fahrten fallen aus. Rechne mit vollen Bahnsteigen." % shift.cancelled.size())
	elif shift.sick > 0:
		out.append("Es gibt Krankmeldungen, aber alle Fahrten sind besetzt.")
	else:
		out.append("Alle Dienste sind besetzt.")
	var open := shift.reported.keys().filter(func(id: StringName) -> bool: return shift.find(id) != null)
	if open.is_empty():
		out.append("Zu deinem Wagen liegt nichts vor.")
	else:
		out.append("Zu deinem Wagen ist noch offen: %s." % ", ".join(open.map(func(id: StringName) -> String: return TvFault.CATALOG[id].label)))
	var left := shift.trip_ids.size() - shift.index
	out.append("%s bis zur Ablösung um %s." % ["Noch eine Fahrt" if left == 1 else "Noch %d Fahrten" % left, clock(_trip(shift.trip_ids[-1]).end_s)])
	if shift.relief_late_s > 0:
		@warning_ignore("integer_division")
		out.append("Deine Ablösung kommt %d min später." % (shift.relief_late_s / 60))
	return out


func show_inquiry(report: Dictionary) -> void:
	var parts: Array = [TvLook.label("„Leitstelle, ich höre.“", 22)]
	for line in service_news():
		parts.append(TvLook.label(line, 19))
	parts.append(TvLook.button("Zurück", show_between.bind(report), true))
	_menu._page("Leitstelle", "Nachfrage am Endhalt", [_menu._column(parts)])
	_menu.leave = show_between.bind(report)


## Die Leitstelle bittet um eine Zusatzfahrt.
func show_extra(done: Callable) -> void:
	var trip := _trip(shift.extra)
	_menu._page("Leitstelle", "Personalausfall", [_menu._column([
		TvLook.label("Für die Fahrt um %s nach %s fehlt heute jemand. Kannst du sie noch übernehmen?" % [clock(trip.start_s), trip.destination], 22),
		TvLook.button("Ja, ich fahre", func() -> void:
			shift.answer_extra(true)
			done.call(), true),
		TvLook.button("Nein, Dienstschluss", func() -> void:
			shift.answer_extra(false)
			done.call())])])


## Übergabe an die Ablösung.
func show_relief() -> void:
	var told := {}
	var left: Array = [TvLook.label("Welche Mängel nennst du deiner Ablösung?", 21)]
	var names: Array = [&"door-jam", &"door-sensor", &"bell-out", &"flat-wheel", &"motor-out", &"brake-weak", &"pantograph-worn", &"headlight-out"]
	for fault in shift.faults:
		if not names.has(fault.id):
			names.append(fault.id)
	for id: StringName in names:
		var known := shift.reported.has(id) and shift.find(id) != null
		if known:
			told[id] = true
		var made := CheckBox.new()
		made.text = TvFault.CATALOG[id].label
		made.name = "Mangel_%s" % id
		made.button_pressed = known
		made.add_theme_font_size_override("font_size", 19)
		made.toggled.connect(func(on: bool) -> void:
			if on:
				told[id] = true
			else:
				told.erase(id))
		left.append(made)
	var right: Array = []
	if shift.relief_late_s > 0:
		@warning_ignore("integer_division")
		right.append(TvLook.label("Deine Ablösung springt für eine kranke Person ein und kommt %d min später. Du wartest am Wagen." % (shift.relief_late_s / 60), 19))
	else:
		right.append(TvLook.label("Die Ablösung steht am Bahnsteig.", 19))
	var go := TvLook.button("Wagen übergeben und aussteigen", func() -> void:
		shift.clock += shift.relief_late_s
		shift.hand_over(told.keys())
		show_result(), true)
	go.name = "Uebergeben"
	right.append(go)
	_menu._page("Schichtablösung", "%s, %s" % [shift.vehicle_name, shift.car_title()], [_menu._column(left), _menu._column(right)])


## Panne oder schwerer Unfall: Die Fahrt endet hier.
func show_stranded(text: String) -> void:
	write()
	var parts: Array = [TvLook.label(text, 21)]
	if shift.done():
		parts.append(TvLook.button("Zur Abrechnung", show_result, true))
	else:
		var trip := _trip(shift.trip_id())
		parts.append(TvLook.label("Zur nächsten Fahrt um %s steht ein Ersatzwagen bereit: %s, %s." % [clock(trip.start_s), shift.vehicle_name, shift.car_title()], 19))
		parts.append(TvLook.button("Mit dem Ersatzwagen weiter", start_trip, true))
		parts.append(TvLook.button("Dienst unterbrechen, Stand ist gespeichert", func() -> void: _menu.quit_pressed.emit()))
	_menu._page("Fahrt beendet", "", [_menu._column(parts)])


func show_result() -> void:
	var sum := shift.result()
	remove()
	var left: Array = [TvLook.label("%d von 100 Punkten" % sum.score, 34)]
	for row: Array in sum.lines:
		left.append(TvLook.label("%s   %s%d" % [row[0], "+" if row[1] > 0 and row != sum.lines[0] else "", row[1]], 19))
	var right: Array = [TvLook.label("Fahrten: %d, davon vorzeitig beendet: %d" % [sum.trips, sum.broken_down], 19)]
	if not shift.reported.is_empty():
		right.append(TvLook.label("Gemeldet: %s" % ", ".join(shift.reported.keys().map(func(id: StringName) -> String: return TvFault.CATALOG[id].label)), 18))
	if not shift.missed.is_empty():
		right.append(TvLook.label("Übersehen: %s" % ", ".join(shift.missed.map(func(id: StringName) -> String: return TvFault.CATALOG[id].label)), 18, TvLook.ACCENT))
	right.append_array([_menu._note("Punkte sind Spielregel."), TvLook.button("Neuer Dienst", func() -> void:
		_menu.quit_pressed.emit()
		show_choice(), true), TvLook.button("Zum Startmenü", func() -> void: _menu.quit_pressed.emit())])
	_menu._page("Feierabend um %s" % clock(shift.clock), "Linie %s" % shift.line, [_menu._column(left), _menu._column(right)])
	_menu.leave = func() -> void: _menu.quit_pressed.emit()


# --- Spielstand ----------------------------------------------------------------------------------------------------------

func write() -> void:
	if not shift:
		return
	var state := shift.save()
	state.package = _menu.package.get("package_id", "")
	var problem := TvSafeFile.write(SAVE_FILE, JSON.stringify(state))
	if problem != OK:
		push_error("Spielstand nicht gespeichert (%s), der vorige bleibt" % error_string(problem))


func read() -> TvShift:
	var state := TvSafeFile.read_json(SAVE_FILE)
	if not TvSafeFile.fits(state, {"package": ""}) or state.package != _menu.package.get("package_id", ""):
		return null
	var out := TvShift.restore(state, _menu.timetable, pool)
	return out if out and not out.done() else null


func remove() -> void:
	TvSafeFile.remove(SAVE_FILE)
