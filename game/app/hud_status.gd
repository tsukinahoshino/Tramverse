extends "res://core/touch/touch_widget.gd"
## Unter „Nächster Halt“: was die Weiterfahrt sichert, das nächste Signal und die Fahrgäste.

const EFFECTS := {"stop": "Halt", "proceed": "Fahrt", "proceed_straight": "Fahrt geradeaus", "proceed_left": "Fahrt links",
	"proceed_right": "Fahrt rechts", "proceed_limited": "Fahrt beschränkt", "expect_stop": "Halt erwarten", "expect_proceed": "Fahrt erwarten",
	"expect_limited": "Fahrt erwarten", "depart": "Abfahren", "close_doors": "Türen schließen", "switch_straight": "Weiche gerade",
	"switch_left": "Weiche links", "switch_right": "Weiche rechts"}
const REASONS := {&"section": "eingleisiger Abschnitt belegt", &"switch": "Weiche belegt", &"crossing": "Kreuzung noch nicht frei", &"vehicle": "Fahrzeug voraus",
	&"signal": "Signal zeigt Halt"}
const CLAIMS := {&"fictional": "frei erfunden", &"unconfirmed": "Standort unbestätigt"}

var _lines: Array[Array] = []


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func show_guidance(guidance: TvGuidance, passengers: bool) -> void:
	var lines: Array[Array] = []
	if guidance:
		var signal_ahead := guidance.signal_ahead
		var visible_stop := signal_ahead != null and signal_ahead.effects.has("stop")
		if guidance.hold_m >= 0.0 and guidance.hold_m < 150.0:
			var text_of := "Halt in %d m: %s" % [maxi(0, roundi(guidance.hold_m)), REASONS.get(guidance.hold_reason, "Fahrweg gesperrt")]
			# Ohne sichtbares Signal sichert die Simulation unsichtbar. Das ist eine Hilfe des Spiels, keine Anlage.
			if not visible_stop and guidance.hold_reason != &"vehicle":
				text_of += " (Simulationshilfe)"
			lines.append([text_of, AMBER])
		if signal_ahead != null and signal_ahead.distance_m < 150.0:
			var words := PackedStringArray()
			for effect in signal_ahead.effects:
				if EFFECTS.has(effect):
					words.append(EFFECTS[effect])
			var shown := "Signal in %d m: %s" % [maxi(0, roundi(signal_ahead.distance_m)), ", ".join(words)]
			if not signal_ahead.aspects.is_empty():
				shown += " (%s)" % ", ".join(signal_ahead.aspects)
			if CLAIMS.has(signal_ahead.position_claim):
				shown += " · " + CLAIMS[signal_ahead.position_claim]
			lines.append([shown, RED if visible_stop else GREEN])
		if passengers and guidance.capacity > 0:
			var shown := "Fahrgäste %d von %d" % [guidance.on_board, guidance.capacity]
			if guidance.stop_name != "":
				shown += " · warten: %d" % guidance.waiting
			if guidance.boarding:
				shown += " · Fahrgastwechsel"
			lines.append([shown, TEXT])
	if lines != _lines:
		_lines = lines
		visible = not lines.is_empty()
		queue_redraw()


func rows() -> int:
	return _lines.size()


func _draw() -> void:
	if _lines.is_empty():
		return
	var row := size.x * 0.066
	plate(Rect2(Vector2.ZERO, Vector2(size.x, row * _lines.size() + row * 0.45)), PANEL, LINE, 12.0, 2.0)
	for i in _lines.size():
		fitted(Vector2(row * 0.55, row * (i + 0.72)), _lines[i][0], row * 0.60, size.x - row * 1.1, _lines[i][1])
