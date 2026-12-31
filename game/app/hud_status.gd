extends "res://core/touch/touch_widget.gd"
## Unter „Nächster Halt“: was die Weiterfahrt sichert, das nächste Signal als Bild und Text und die Fahrgäste.
## Das Bild richtet sich nach der Wirkung, denn Signalnamen hängen am Regelwerk der Epoche.

const EFFECTS := {"stop": "Halt", "proceed": "Fahrt", "proceed_straight": "Fahrt geradeaus", "proceed_left": "Fahrt links",
	"proceed_right": "Fahrt rechts", "proceed_limited": "Fahrt beschränkt", "expect_stop": "Halt erwarten", "expect_proceed": "Fahrt erwarten",
	"expect_limited": "Fahrt erwarten", "depart": "Abfahren", "close_doors": "Türen schließen", "switch_straight": "Weiche gerade",
	"switch_left": "Weiche links", "switch_right": "Weiche rechts"}
const REASONS := {&"section": "eingleisiger Abschnitt belegt", &"switch": "Weiche belegt", &"crossing": "Kreuzung noch nicht frei", &"vehicle": "Fahrzeug voraus",
	&"signal": "Signal zeigt Halt"}
const CLAIMS := {&"fictional": "frei erfunden", &"unconfirmed": "unbestätigt"}
const GUARDS := {&"road": "Ampel", &"section": "Eingleisiger Abschnitt"}
## So weit voraus nennt die Anzeige den nächsten Streckentrenner.
const INSULATOR_M := 60.0
## Leuchtbilder als Linien in einem Feld von -1 bis 1, y nach unten.
const BAR := {"stop": [Vector2(-0.6, 0), Vector2(0.6, 0)], "proceed": [Vector2(0, 0.6), Vector2(0, -0.6)],
	"proceed_right": [Vector2(-0.42, 0.42), Vector2(0.42, -0.42)], "proceed_left": [Vector2(0.42, 0.42), Vector2(-0.42, -0.42)]}

## [Text, Farbe, Wirkung fürs Bild oder leer]
var _lines: Array[Array] = []


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func show_guidance(guidance: TvGuidance, passengers: bool, second := -1.0) -> void:
	var lines: Array[Array] = []
	if guidance:
		var signal_ahead := guidance.signal_ahead
		var visible_stop := signal_ahead != null and signal_ahead.effects.has("stop")
		# Ein sichtbares Haltsignal nennt schon die Zeile darunter.
		if visible_stop and guidance.hold_reason == &"signal":
			pass
		elif guidance.hold_m >= 0.0 and guidance.hold_m < 150.0:
			var text_of := "Ampel in %d m: Halt" % maxi(0, roundi(guidance.hold_m)) if guidance.hold_reason == &"road" else "Halt in %d m: %s" % [maxi(0, roundi(guidance.hold_m)), REASONS.get(guidance.hold_reason, "Fahrweg gesperrt")]
			# Ohne sichtbares Signal sichert die Simulation unsichtbar. Das ist eine Hilfe des Spiels, keine Anlage.
			if not visible_stop and guidance.hold_reason != &"vehicle":
				text_of += " (Simulationshilfe)"
			if guidance.hold_reason == &"road" and guidance.priority == &"stored":
				text_of += " · A: angemeldet"
			lines.append([text_of, AMBER, "stop" if guidance.hold_reason in [&"road", &"section"] and not visible_stop else ""])
		elif guidance.guard_kind != &"" and guidance.guard_open and guidance.guard_m < 150.0:
			lines.append(["%s in %d m: Fahrt (Simulationshilfe)" % [GUARDS[guidance.guard_kind], roundi(guidance.guard_m)], GREEN, "proceed"])
		if signal_ahead != null and signal_ahead.distance_m < 150.0:
			var words := PackedStringArray()
			for effect in signal_ahead.effects:
				if EFFECTS.has(effect):
					words.append(EFFECTS[effect])
			var lit := Array(signal_ahead.aspects).filter(func(code: String) -> bool: return code != "dunkel")
			var name := "Signal" if lit.is_empty() else ", ".join(PackedStringArray(lit))
			var shown := "%s in %d m: %s" % [name, maxi(0, roundi(signal_ahead.distance_m)), ", ".join(words)]
			if CLAIMS.has(signal_ahead.position_claim):
				shown += " · " + CLAIMS[signal_ahead.position_claim]
			lines.append([shown, RED if visible_stop else AMBER if signal_ahead.effects.has("expect_stop") else GREEN, _main_effect(signal_ahead.effects)])
		if guidance.insulator_m >= 0.0 and guidance.insulator_m < INSULATOR_M:
			lines.append(["Trenner in %d m: Fahrstrom kurz aus" % roundi(guidance.insulator_m), TEXT, ""])
		if second >= 0.0 and guidance.at_stop and guidance.departure_s >= 0 and not guidance.stop_name.is_empty():
			var left := guidance.departure_s - floori(second)
			if left > 0:
				@warning_ignore("integer_division")
				lines.append(["Abfahrt in %d:%02d" % [left / 60, left % 60], GREEN, ""])
		if passengers and guidance.capacity > 0:
			var shown := "Fahrgäste %d von %d" % [guidance.on_board, guidance.capacity]
			if guidance.stop_name != "":
				shown += " · warten: %d" % guidance.waiting
			if guidance.boarding:
				shown += " · Fahrgastwechsel"
			lines.append([shown, TEXT, ""])
	if lines != _lines:
		_lines = lines
		visible = not lines.is_empty()
		queue_redraw()


## Die Wirkung, die über Halt oder Fahrt entscheidet.
func _main_effect(effects: PackedStringArray) -> String:
	for effect in effects:
		if effect == "stop" or effect == "expect_stop" or effect.begins_with("proceed"):
			return effect
	return ""


func rows() -> int:
	return _lines.size()


func _draw() -> void:
	if _lines.is_empty():
		return
	var row := size.x * 0.075
	plate(Rect2(Vector2.ZERO, Vector2(size.x, row * _lines.size() + row * 0.45)), PANEL, LINE, 12.0, 2.0)
	for i in _lines.size():
		var left := row * 0.55
		if _lines[i][2] != "":
			_glyph(Vector2(row * 1.0, row * (i + 0.72)), row * 0.42, _lines[i][2])
			left = row * 1.65
		fitted(Vector2(left, row * (i + 0.72)), _lines[i][0], row * 0.60, size.x - left - row * 0.55, _lines[i][1])


func _glyph(at: Vector2, half: float, effect: String) -> void:
	draw_rect(Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0), Color.BLACK)
	if effect == "expect_stop":
		draw_circle(at, half * 0.3, Color.WHITE)
		return
	var bar: Array = BAR.get(effect, BAR["proceed"])
	draw_line(at + bar[0] * half, at + bar[1] * half, Color.WHITE, half * 0.3, true)
