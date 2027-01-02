class_name TvHud
extends CanvasLayer
## Pause, Kamerawahl, Sicherung, Fahrgäste, Kontrollliste und kurze Meldungen über der Fahrt.

signal pause_pressed
signal view_pressed
signal checked
signal tool_pressed
signal device_pressed
signal action_chosen(action: StringName, value: int)

const Push := preload("res://core/touch/push.gd")
const Status := preload("res://app/hud_status.gd")
const Checklist := preload("res://app/checklist.gd")
const ActionPanel := preload("res://app/action_panel.gd")
const WorkPanel := preload("res://app/work_panel.gd")
const VIEW_NAMES := {&"cab": "Fahrerstand", &"passenger": "Fahrgastraum", &"chase": "Außen", &"free": "Frei"}
const SIDES := {&"left": "links", &"straight": "geradeaus", &"right": "rechts"}
const REFUSED := {&"none": "Keine Weiche in Reichweite", &"side": "Diese Lage gibt es hier nicht", &"occupied": "Weiche ist belegt", &"locked": "Weiche ist verschlossen", &"damaged": "Weiche ist beschädigt"}
const WARNINGS := {&"speed": "Zu schnell", &"early": "Zu früh abgefahren", &"doors": "Türen während des Fahrgastwechsels geschlossen", &"distance": "Abstand halten", &"deadman": "Zwangsbremsung: Totmann losgelassen", &"siren": "Einsatzfahrzeug mit Blaulicht: Platz machen"}
const VIOLATIONS := {&"speed": "Verstoß: Höchstgeschwindigkeit deutlich überschritten", &"signal": "Verstoß: Halt zeigendes Signal überfahren",
	&"route": "Verstoß: Fahrweg ohne Freigabe befahren", &"collision": "Zusammenstoß", &"derailment": "Entgleist: zu schnell im Bogen oder zu harter Aufprall", &"missed": "Verstoß: Haltestelle ausgelassen", &"ramp": "Verstoß: Rampe wurde gebraucht, aber nicht angelegt",
	&"traffic": "Unfall mit einem Fahrzeug", &"person": "Personenunfall"}
const HINTS := {&"explore": "Ziehen dreht den Blick · Mausrad oder zwei Finger bewegen die Kamera"}

var status := Status.new()
var checklist: Checklist
var work: WorkPanel
var actions := ActionPanel.new()
var _root := Control.new()
var _pause := Push.new()
var _view := Push.new()
var _device := Push.new()
var _notice := Label.new()
## Siehe TvMenu.facts.
var facts := {}:
	set(value):
		facts = value
		_write_notice()
## Heimatstadt eines Arbeitswagens, der nicht hierher gehört, sonst leer.
var guest := "":
	set(value):
		guest = value
		_write_notice()
		_arrange()
var _toast := Label.new()
var _clock := Label.new()
var _toast_until := 0.0
var _scale := 1.0
var _mode := &"free"


func _write_notice() -> void:
	_notice.text = ("" if guest == "" else "GAST aus %s: fuhr in dieser Stadt nie\n" % guest) + "PLATZHALTER: Fahrzeug, %sFahrdraht · Tempo angenommen%s\nMasten, Borde, %sGrün, Fassadenart: frei gesetzt" % [
		"Gebäude, " if facts.get("assumed_buildings", true) else "", " · Gelände eben" if facts.get("flat", true) else "", "Haltestellen, " if facts.get("assumed_buildings", true) else ""]


func _init() -> void:
	layer = 6
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	for pair: Array in [[_pause, "pause", pause_pressed], [_view, "camera", view_pressed], [_device, "ibis", device_pressed]]:
		var push: Push = pair[0]
		push.symbol = pair[1]
		push.color = TvLook.ACCENT
		push.value_changed.connect(func(value: float) -> void:
			if value > 0.5:
				pair[2].emit())
		_root.add_child(push)
	_device.visible = false
	_root.add_child(status)
	_root.add_child(actions)
	actions.chosen.connect(func(action: StringName, value: int) -> void: action_chosen.emit(action, value))
	_write_notice()
	for label: Label in [_notice, _clock]:
		label.add_theme_color_override("font_color", Color(1, 1, 1, 0.72))
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		label.add_theme_constant_override("outline_size", 4)
		_root.add_child(label)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.visible = false
	_toast.add_theme_stylebox_override("normal", TvLook.box(Color(0.10, 0.09, 0.13, 0.86), Color(TvLook.ACCENT, 0.7), 14, 18))
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.visible = false
	_root.add_child(_toast)
	_root.resized.connect(_arrange)


## Auftrag eines Arbeitswagens anzeigen.
func set_work(order: TvWorkOrder) -> void:
	work = WorkPanel.new()
	work.order = order
	work.toggled.connect(func() -> void: tool_pressed.emit())
	_root.add_child(work)
	_arrange()


## mode: free, timetable, career, depot, works, shift, hall oder explore.
func set_mode(mode: StringName) -> void:
	_mode = mode
	_clock.visible = mode == &"explore"
	_view.visible = mode != &"explore" and mode != &"hall"
	_notice.visible = mode != &"hall"
	actions.visible = mode != &"hall" and mode != &"explore"
	if mode == &"depot" and checklist == null:
		checklist = Checklist.new()
		checklist.completed.connect(func() -> void: checked.emit())
		_root.add_child(checklist)
	if HINTS.has(mode):
		toast(HINTS[mode], 6.0)
	_arrange()


## Knopf für das IBIS am PC.
func offer_device(offered: bool) -> void:
	_device.visible = offered
	_device.tooltip_text = "IBIS · Taste K"
	_arrange()


func set_layout(scale_factor: float) -> void:
	_scale = scale_factor
	_arrange()


func _arrange() -> void:
	var area := Rect2(Vector2.ZERO, _root.size).grow(-16.0)
	if OS.has_feature("mobile") and is_inside_tree():
		var pixels := Rect2(DisplayServer.get_display_safe_area())
		area = area.intersection((get_viewport().get_screen_transform().affine_inverse() * pixels).grow(-16.0))
	var u := Push.unit(area.size, _scale)
	_pause.size = Vector2.ONE * 80.0 * u
	_pause.position = Vector2(area.end.x - 80.0 * u, area.position.y)
	_view.size = Vector2(80.0, 80.0) * u
	_view.position = _pause.position - Vector2(90.0 * u, 0)
	_device.size = _view.size
	_device.position = _pause.position - Vector2((180.0 if _view.visible else 90.0) * u, 0)
	_notice.add_theme_font_size_override("font_size", roundi(13.0 * clampf(u, 0.8, 1.2)))
	_notice.reset_size()
	_notice.position = Vector2(area.end.x - _notice.size.x, area.position.y + 84.0 * u)
	# Gleich unter „Nächster Halt“ des Fahrerstands, das 330 x 112 Einheiten belegt.
	status.position = area.position + Vector2(0, 118.0 * u)
	status.size = Vector2(330.0, 90.0) * u
	status.queue_redraw()
	_clock.add_theme_font_size_override("font_size", roundi(22.0 * clampf(u, 0.75, 1.2)))
	_clock.position = area.position
	if checklist:
		checklist.size = Vector2(560.0, 150.0) * u
		checklist.position = Vector2(area.get_center().x - checklist.size.x / 2.0, area.position.y)
		checklist.queue_redraw()
	if work:
		# Unter „Nächster Halt“ und der Sicherung. Oben in der Mitte steht die Weichenanzeige.
		work.size = Vector2(330.0, 116.0) * u
		work.position = area.position + Vector2(0, 236.0 * u)
		work.queue_redraw()
	actions.position = area.position + Vector2(0, 236.0 * u)
	actions.set_unit(u)
	_toast.add_theme_font_size_override("font_size", roundi(20.0 * clampf(u, 0.75, 1.2)))
	_place_toast()


func _place_toast() -> void:
	_toast.reset_size()
	_toast.position = Vector2((_root.size.x - _toast.size.x) / 2.0, _root.size.y * 0.30)


## Jedes Bild: Sicherung, Fahrgäste, Uhr und Kontrollliste.
func show_frame(picture: TvSnapshot, passengers: bool) -> void:
	# In der Halle gelten Signale, Trenner und Fahrgäste des Streckengleises nicht.
	status.show_guidance(null if _mode == &"hall" else picture.guidance, passengers, picture.service_second)
	if checklist and picture.player >= 0:
		checklist.show_state(picture.vehicles[picture.player])
	if actions.visible and picture.player >= 0:
		actions.show_state(picture.vehicles[picture.player], picture.guidance.on_board if picture.guidance else 0, picture.guidance)
	if work and picture.player >= 0:
		work.show_state(picture.vehicles[picture.player])
	if _clock.visible:
		var minutes := floori(picture.service_second / 60.0) % 1440
		@warning_ignore("integer_division")
		_clock.text = "%02d:%02d" % [minutes / 60, minutes % 60]


func show_view(view: StringName) -> void:
	toast("Kamera: " + VIEW_NAMES.get(view, ""), 1.4)


func toast(content: String, seconds := 3.0) -> void:
	_toast.text = content
	_toast.visible = true
	_toast_until = Time.get_ticks_msec() / 1000.0 + seconds
	_place_toast()


func _process(_delta: float) -> void:
	if _toast.visible and Time.get_ticks_msec() / 1000.0 > _toast_until:
		_toast.visible = false


## Ereignisse der Simulation in Worte fassen.
func tell(kind: StringName, data: Dictionary) -> void:
	match kind:
		&"stop_arrival":
			var off: float = data.offset_m
			toast("%s: Halt %s" % [data.name, "genau am Haltepunkt" if absf(off) < 0.5 else "%s m %s" % [String.num(absf(off), 1).replace(".", ","), "vor dem Haltepunkt" if off > 0.0 else "hinter dem Haltepunkt"]], 4.0)
		&"stop_missed":
			toast("%s ohne Halt durchfahren" % data.name, 4.0)
		&"switch_set":
			toast("Weiche liegt %s" % SIDES.get(data.side, ""))
		&"switch_refused":
			toast(REFUSED.get(data.reason, "Weiche lässt sich nicht stellen"))
		&"switch_trailed":
			toast("Weiche aufgefahren: Die Zungen liegen jetzt %s" % SIDES.get(data.side, ""), 4.0)
		&"switch_damaged":
			toast("Verschlossene Weiche aufgefahren und beschädigt", 5.0)
		&"impact":
			toast("Aufprall mit %d km/h" % roundi(data.speed_mps * 3.6), 5.0)
		&"track_end":
			toast("Ende des abgebildeten Gleisnetzes. Fahrtrichtung wechseln und zurückfahren.", 5.0)
		&"deadman":
			toast("Totmann! Hebel, Pedal oder Taste Q halten" if data.code == &"release" else "Zwangsbremsung bis zum Halt", 2.5)
		&"fault":
			var entry: Dictionary = TvFault.CATALOG[data.id]
			actions.known[data.id] = true
			toast("Störung: %s%s. %s" % [entry.label, " (Tür %d)" % (data.part + 1) if data.id in [&"door-jam", &"door-sensor"] else "", entry.effect], 6.0)
		&"ramp":
			actions.ramp = data.code == &"asked"
			toast({&"asked": "Jemand braucht die Rampe. Tür 2 offen lassen und Rampe anlegen.", &"busy": "Rampe wird angelegt …", &"done": "Rampe ist wieder verstaut."}[data.code], 5.0)
		&"coupling":
			toast({&"ready": "Kupplungen ausgefahren. Langsam %s an den anderen Wagen heran, höchstens 5 km/h." % ("vorwärts" if data.get("ahead", true) else "rückwärts"), &"closed": "Bugklappen geschlossen",
				&"brake": "Zum Trennen erst die Feststellbremse anziehen", &"moving": "Kuppeln und Trennen nur im Stand", &"doors": "Erst die Türen schließen", &"alone": "Kein passender Wagen in der Nähe",
				&"coupled": "Angekuppelt. Der hintere Wagen fährt mit.", &"uncoupled": "Getrennt. Der hintere Wagen bleibt abgestellt stehen.", &"changed": "Wagen gewechselt. Zum Fahren Feststellbremse lösen."}[data.code], 5.0)
		&"cleared":
			toast("Alle sind ausgestiegen", 3.0)
		&"crash":
			actions.trouble = true
			toast("Zusammenstoß mit %d km/h. Anhalten und Leitstelle rufen." % roundi(data.speed_mps * 3.6), 7.0)
		&"siren":
			toast(WARNINGS[&"siren"], 4.0)
		&"helped":
			actions.called = data.code == &"called"
			if data.code == &"done":
				actions.trouble = false
			toast({&"called": "Leitstelle: Hilfe ist unterwegs, etwa eine Minute.", &"done": "Leitstelle: Strecke ist frei. Du kannst weiterfahren.", &"nothing": "Leitstelle: Hier liegt nichts vor. Gute Fahrt."}[data.code], 6.0)
		&"warning":
			toast(WARNINGS.get(data.code, "Hinweis"), 3.0)
		&"violation":
			toast(VIOLATIONS.get(data.code, "Verstoß"), 4.0)
