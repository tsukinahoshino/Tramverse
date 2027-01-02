extends VBoxContainer
## Handlungen außerhalb des Pults, solange sie gebraucht werden: Rampe, Tür absperren, Leitstelle, Fahrgäste aussteigen lassen.
## Tasten 1 bis 5 lösen sie von oben nach unten aus.

signal chosen(action: StringName, value: int)

const BYPASS := {&"door-jam": "Tür %d absperren", &"door-sensor": "Tür %d absperren", &"motor-out": "Motorgruppe abtrennen", &"converter-out": "Umrichter zurücksetzen"}

## Störungen, von denen der Spieler weiß.
var known := {}
## Rampe angefragt, Zusammenstoß oder Panne, Leitstelle schon gerufen.
var ramp := false
var trouble := false
var called := false
## Eigene Einträge des Schichtdiensts: [Handlung, Beschriftung].
var extra: Array = []
var _shown := []
var _unit := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = TvLook.theme()
	add_theme_constant_override("separation", 8)


func set_unit(u: float) -> void:
	_unit = u
	_shown = []


const COUPLING := {&"uncouple": "Wagen trennen", &"prepare": "Kupplung vorbereiten", &"retract": "Kupplung einklappen"}


func show_state(state: TvVehicleState, on_board: int, guidance: TvGuidance = null) -> void:
	var wanted := []
	var standing := absf(state.speed_mps) < 0.05
	if ramp and standing and state.doors_released:
		wanted.append([&"ramp", 0, "Rampe anlegen"])
	var serious := trouble or state.derailed or state.damage > 0.3
	for i in state.faults.size():
		var fault := state.faults[i]
		if known.has(fault.id) and not fault.bypassed:
			if TvFault.CATALOG[fault.id].bypass and standing:
				var text: String = BYPASS[fault.id]
				wanted.append([&"bypass", i, text % (fault.part + 1) if text.contains("%d") else text])
			serious = serious or TvFault.CATALOG[fault.id].unfit or fault.id == &"battery-weak"
	if serious and standing:
		if on_board > 0 and state.doors_released:
			wanted.append([&"clear_train", 0, "Alle aussteigen lassen"])
		if not called:
			wanted.append([&"call_control", 0, "Leitstelle rufen"])
	if guidance and standing and COUPLING.has(guidance.coupling):
		wanted.append([&"couple", 0, COUPLING[guidance.coupling]])
	if guidance and standing and guidance.walk != &"":
		wanted.append([&"walk", 0, "Zum anderen Wagen gehen"])
	for entry: Array in extra:
		wanted.append([entry[0], 0, entry[1]])
	if wanted == _shown:
		return
	_shown = wanted
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for i in mini(wanted.size(), 5):
		var row: Array = wanted[i]
		var made := TvLook.button("%d  %s" % [i + 1, row[2]] if not OS.has_feature("mobile") else row[2], func() -> void: chosen.emit(row[0], row[1]))
		made.name = "Handlung_%s" % row[0]
		made.alignment = HORIZONTAL_ALIGNMENT_LEFT
		made.focus_mode = Control.FOCUS_NONE
		made.custom_minimum_size = Vector2(330.0, 50.0) * _unit
		made.add_theme_font_size_override("font_size", roundi(19.0 * clampf(_unit, 0.75, 1.2)))
		made.add_theme_stylebox_override("normal", TvLook.box(Color(0.12, 0.10, 0.15, 0.86), Color(TvLook.ACCENT, 0.75), 12, 14))
		add_child(made)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var i: int = event.physical_keycode - KEY_1
		if i >= 0 and i < _shown.size() and i < 5:
			chosen.emit(_shown[i][0], _shown[i][1])
			get_viewport().set_input_as_handled()
