class_name TvHallPanel
extends Control
## Halle: Rundgang mit Beobachtungen, danach Aufrüsten Schritt für Schritt. Beim Rundgang läuft der Spieler selbst, das Feld zeigt, was es
## dort zu sehen gibt, wo er gerade steht.

## Diese Stelle hat er jetzt angesehen.
signal place_seen(place: StringName)
signal finished
## Der Anruf der Leitstelle ist zu Ende, der Wagen ist zugeteilt.
signal answered
## Bedienelement, das am Pult hervorzuheben ist. Leer: keines.
signal control_wanted(function: StringName, label: String)
## Knopf im Feld: Der Fahrerstand soll das Element selbst betätigen.
signal operate_wanted(function: StringName)
signal ibis_wanted

const Prep := preload("res://app/prep_check.gd")
const PLACE_KEYS := "Beobachtung antippen, wenn sie ein Mangel ist"
## Was an jeder Stelle zu tun ist, solange sie offen ist.
const TASKS := {&"front": "Stell dich vor den Wagen.", &"doors": "Öffne eine Wagentür und sieh sie dir an.", &"running-gear": "Hock dich neben ein Fahrwerk.",
	&"roof": "Steig auf den Dachstand.", &"interior": "Steig ein und geh durch den Wagen."}

var shift: TvShift
var prep := Prep.new()
## Ziele zur Auswahl beim Einstellen der Anzeige, das erste ist richtig.
var signs: PackedStringArray = []
## Gesetzt, wenn sich der Fahrer selbst anmeldet. Dann schließt die Anmeldung den letzten Schritt ab.
var ibis: TvIbis
## Wo der Spieler gerade steht, was er schon angesehen und was er dort als Mangel angetippt hat.
var _here := &""
var _seen: Array[StringName] = []
var _marked := {}
var _seated := false
var _panel := PanelContainer.new()
var _body := VBoxContainer.new()
var _scale := 1.0
var _clock: Label
var _started := 0
var _note := ""
var _wanted: Array = []
## Anruf der Leitstelle: was sie sagt, leer danach. Solange _ringing, ist noch nicht abgenommen.
var _call := ""
var _ringing := false
## Zugeteilter Wagen, steht über dem Rundgang.
var _car := ""


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = TvLook.theme()
	_panel.add_child(_body)
	add_child(_panel)
	resized.connect(_arrange)
	prep.advanced.connect(func(_step: int) -> void:
		_note = ""
		_show())


func begin(p_shift: TvShift, p_signs: PackedStringArray) -> void:
	shift = p_shift
	signs = p_signs
	_started = shift.clock
	_show()


func set_layout(scale_factor: float) -> void:
	_scale = scale_factor
	_arrange()


func walking() -> bool:
	return not _seated


## Namen der Stellen, die noch niemand angesehen hat.
func missing() -> PackedStringArray:
	var out := PackedStringArray()
	for row: Array in TvShift.PLACES:
		if not _seen.has(row[0]):
			out.append(row[1])
	return out


## Jeden Schritt: Wo steht der Spieler?
func show_stroll(view: TvStroll) -> void:
	if _seated or calling() or view.place == _here:
		return
	_here = view.place
	if _here != &"" and not _seen.has(_here):
		_seen.append(_here)
		place_seen.emit(_here)
	_show()


## Die Leitstelle ruft an. text: was sie sagt, car: Zeile für den zugeteilten Wagen.
func ring(text: String, car: String) -> void:
	_call = text
	_car = car
	_ringing = true
	_show()


func calling() -> bool:
	return _call != ""


## Abnehmen, beim zweiten Mal auflegen.
func answer() -> void:
	if _call == "":
		return
	if _ringing:
		_ringing = false
		_show()
		return
	_call = ""
	_show()
	answered.emit()


## Zahlentaste: Beobachtung an dieser Stelle als Mangel an- oder abwählen, beim Anruf abnehmen und auflegen.
func toggle(number: int) -> void:
	if calling():
		answer()
		return
	var made := _body.find_child("Beobachtung%d" % number, false, false) as Button
	if made:
		made.button_pressed = not made.button_pressed


## Der Spieler sitzt: Was er gesehen und angetippt hat, zählt jetzt, und das Aufrüsten beginnt.
func sit_down() -> void:
	for row: Array in TvShift.PLACES:
		if _seen.has(row[0]):
			shift.inspect(row[0], _marked.get(row[0], {}).keys())
	_call = ""
	_seated = true
	_show()


func _arrange() -> void:
	var u := clampf(_scale * size.y / 720.0, 0.62, 1.5)
	_panel.scale = Vector2.ONE * minf(u, 1.0)
	var width := 440.0 if walking() else 392.0
	_panel.custom_minimum_size = Vector2(width, 0)
	# Umbrochene Texte rechnen ihre Höhe aus ihrer Breite. Ohne sie wäre das Feld für ein Bild meterhoch und läge über den Bedienflächen.
	var inside := width - _panel.get_theme_stylebox("panel").get_minimum_size().x
	for child: Control in _body.get_children():
		child.size.x = inside
		child.update_minimum_size()
	_panel.reset_size()
	var s := _panel.scale.x
	# Rundgang rechts, beim Aufrüsten links oben: Dort ist das Pult frei.
	_panel.position = Vector2(size.x - (width + 28.0) * s - 16.0, 104.0 * s + 16.0) if walking() else Vector2(16, 16)


func _clear() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


func _head(title: String) -> void:
	_body.add_child(TvLook.label(title, 23))
	_clock = TvLook.label("", 16, TvLook.SOFT)
	_body.add_child(_clock)
	_tell_time()


func _tell_time() -> void:
	if _clock == null or shift == null:
		return
	@warning_ignore("integer_division")
	var text := func(s: int) -> String: return "%02d:%02d" % [s / 3600 % 24, s / 60 % 60]
	var leave: int = _started + TvShift.LEAD_S - 180
	# Die Zeit für angesehene Stellen bucht sit_down(), die Uhr zeigt sie schon
	var now: int = shift.clock + (0 if _seated else _seen.size() * TvShift.INSPECT_S)
	_clock.text = "Es ist %s · Ausfahrt %s%s" % [text.call(now), text.call(leave), "" if now <= leave else " · verspätet"]


func _show() -> void:
	_clear()
	if calling():
		_show_call()
	elif walking():
		_show_place()
	elif not prep.finished():
		_show_step()
	_arrange()


func _show_call() -> void:
	_head("Leitstelle")
	_body.add_child(TvLook.label("Die Leitstelle ruft an." if _ringing else _call, 22 if _ringing else 18))
	var take := TvLook.button("Annehmen" if _ringing else "Verstanden", answer, true)
	take.name = "Anruf"
	take.focus_mode = Control.FOCUS_NONE
	take.custom_minimum_size = Vector2(0, 58)
	_body.add_child(take)
	if not OS.has_feature("mobile"):
		_body.add_child(TvLook.label("Oder Zahlentaste 1", 15, TvLook.SOFT))


func _show_place() -> void:
	if _here == &"":
		_head("Rundgang %d/%d" % [_seen.size(), TvShift.PLACES.size()])
		if _car != "":
			_body.add_child(TvLook.label(_car, 18, TvLook.ACCENT))
		for row: Array in TvShift.PLACES:
			var done := _seen.has(row[0])
			_body.add_child(TvLook.label("✓  %s" % row[1] if done else "○  %s: %s" % [row[1], TASKS[row[0]]], 17, TvLook.SOFT if done else TvLook.INK))
		if _seen.size() == TvShift.PLACES.size():
			_body.add_child(TvLook.label("Alles angesehen. Setz dich auf den Fahrersitz.", 18, TvLook.ACCENT))
		return
	var row: Array = TvShift.PLACES.filter(func(entry: Array) -> bool: return entry[0] == _here)[0]
	_head("%s (%d/%d)" % [row[1], _seen.size(), TvShift.PLACES.size()])
	_body.add_child(TvLook.label(PLACE_KEYS if OS.has_feature("mobile") else PLACE_KEYS + " oder Zahlentaste drücken", 16, TvLook.SOFT))
	var marked: Dictionary = _marked.get_or_add(_here, {})
	var seen := shift.observations(row[0])
	for i in seen.size():
		var made := Button.new()
		var text: String = seen[i][0] if OS.has_feature("mobile") else "%d  %s" % [i + 1, seen[i][0]]
		made.text = ("MANGEL: " if marked.has(i) else "") + text
		made.name = "Beobachtung%d" % i
		made.toggle_mode = true
		made.button_pressed = marked.has(i)
		made.focus_mode = Control.FOCUS_NONE
		made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		made.custom_minimum_size = Vector2(0, 58)
		made.add_theme_font_size_override("font_size", 18)
		made.toggled.connect(func(on: bool) -> void:
			made.text = ("MANGEL: " if on else "") + text
			if on:
				marked[i] = true
			else:
				marked.erase(i))
		_body.add_child(made)


func _show_step() -> void:
	var step: Array = TvShift.STEPS[prep.step]
	_head("Aufrüsten %d/%d" % [prep.step + 1, TvShift.STEPS.size()])
	var bar := ProgressBar.new()
	bar.max_value = TvShift.STEPS.size()
	bar.value = prep.step
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	bar.add_theme_stylebox_override("background", TvLook.box(Color(1, 1, 1, 0.12), Color.TRANSPARENT, 4, 1))
	bar.add_theme_stylebox_override("fill", TvLook.box(TvLook.ACCENT, Color.TRANSPARENT, 4, 1))
	_body.add_child(bar)
	_body.add_child(TvLook.label(step[1], 21))
	if step[0] == &"sign" and ibis:
		_body.add_child(TvLook.label("Am IBIS im Pult mit Linie und Kurs vom Dienstzettel anmelden.", 17, TvLook.SOFT))
		var open := TvLook.button("IBIS öffnen", func() -> void: ibis_wanted.emit(), true)
		open.custom_minimum_size = Vector2(0, 46)
		open.add_theme_font_size_override("font_size", 18)
		_body.add_child(open)
	elif step[0] == &"sign":
		var order := Array(signs)
		order.sort()
		for name: String in order:
			var made := TvLook.button("%s %s" % [shift.line, name], func() -> void:
				if name == signs[0]:
					prep.confirm_sign()
					if prep.finished():
						finished.emit()
				else:
					_note = "Falsches Ziel. Im Dienstplan steht: %s" % signs[0]
					_show())
			made.name = "Ziel_%s" % name.validate_node_name()
			made.custom_minimum_size = Vector2(0, 46)
			made.add_theme_font_size_override("font_size", 18)
			_body.add_child(made)
	else:
		if not _wanted.is_empty():
			var function: StringName = _wanted[0]
			var act := TvLook.button(_wanted[1], func() -> void: operate_wanted.emit(function), true)
			act.name = "Betaetigen"
			act.custom_minimum_size = Vector2(0, 46)
			act.add_theme_font_size_override("font_size", 18)
			_body.add_child(act)
			_body.add_child(TvLook.label("Oder am Pult: Das Bedienelement blinkt.", 15, TvLook.SOFT))
		var report := TvLook.button("Geht nicht: Mangel melden", complain)
		report.name = "Mangel"
		report.custom_minimum_size = Vector2(0, 46)
		report.add_theme_font_size_override("font_size", 18)
		_body.add_child(report)
	if _note != "":
		_body.add_child(TvLook.label(_note, 16, TvLook.ACCENT))


## Zeigt am Pult und im Feld, was als Nächstes zu bedienen ist.
func _point() -> void:
	var next: Array = prep.wanted()
	if next == _wanted:
		return
	_wanted = next
	control_wanted.emit(next[0] if not next.is_empty() else &"", next[1] if not next.is_empty() else "")
	if not prep.finished():
		_show()


## Meldet den jetzigen Schritt. Fehlt wirklich etwas, geht es mit dem nächsten weiter.
func complain() -> void:
	var step := prep.step
	if shift.complain(step):
		prep.skip()
		_note = "Eingetragen. Weiter mit dem nächsten Schritt."
	else:
		_note = "Die Werkstatt findet nichts. Das hat zwei Minuten gekostet."
	_show()


## Jedes Bild: Zustand des Wagens und die Uhr der Schicht.
func show_state(state: TvVehicleState, delta: float) -> void:
	if not walking():
		if ibis and prep.current() == &"sign" and ibis.logged_in():
			prep.confirm_sign()
			finished.emit()
			return
		prep.watch(state, delta)
		_point()
	if _clock:
		_tell_time()
	# Umbrochene Zeilen kennen ihre Höhe erst, wenn die Breite steht.
	if absf(_panel.size.y - _panel.get_combined_minimum_size().y) > 1.0:
		_arrange()
