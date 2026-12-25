class_name TvTrackObject
extends RefCounted
## Etwas am Gleis voraus, siehe TvTrackApi.objects_ahead().

## stop (Halteplatz eines Bahnsteigs), facing (Weiche gegen die Spitze), trailing (Weiche stumpf), speed (Tempowechsel) oder end (Netzende).
var kind: StringName
## Bahnsteig oder Weiche, sonst leer.
var id: StringName
var distance_m: float
## Bei speed die neue Geschwindigkeit in km/h.
var value := 0.0
## Bei trailing die Seite, von der das Fahrzeug kommt.
var side: StringName


func _init(p_kind: StringName, p_id: StringName, p_distance_m: float, p_value := 0.0, p_side := &"") -> void:
	kind = p_kind
	id = p_id
	distance_m = p_distance_m
	value = p_value
	side = p_side
