class_name TvTrackPosition
extends RefCounted
## Ort auf dem Netz: Segment, Stelle und Blickrichtung. Unabhängig von Weltkoordinaten.

var segment: int
var offset_m: float
## true, wenn die Fahrzeugspitze zum to_node des Segments zeigt.
var facing_forward: bool


func _init(p_segment := 0, p_offset_m := 0.0, p_facing_forward := true) -> void:
	segment = p_segment
	offset_m = p_offset_m
	facing_forward = p_facing_forward
