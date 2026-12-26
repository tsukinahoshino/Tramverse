class_name TvOperationRules
extends RefCounted
## Wie streng Totmann und Türen gelten. KI-Bahnen und einfache Modi fahren mit den Vorgaben.

## off: ohne Wirkung. hold: Während der Fahrt muss der Totmann gehalten sein. pulse: Er muss immer wieder kurz angetippt werden.
var deadman := &"off"
## true: Freigegebene Türen öffnen einzeln, wenn jemand den Türtaster drückt. false: Alle öffnen und schließen zugleich.
var single_doors := false
## Probe in der Halle: Der Totmann wirkt auch im Stand, sobald er einmal gehalten wurde.
var standing_test := false


func _init(p_deadman := &"off", p_single_doors := false) -> void:
	deadman = p_deadman
	single_doors = p_single_doors


func save() -> Dictionary:
	return {"deadman": deadman, "single_doors": single_doors, "standing_test": standing_test}


static func restore(state: Dictionary) -> TvOperationRules:
	var out := TvOperationRules.new(StringName(state.get("deadman", "off")), state.get("single_doors", false))
	out.standing_test = state.get("standing_test", false)
	return out
