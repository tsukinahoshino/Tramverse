class_name TvDuty
extends RefCounted
## Auftrag eines Kurses zu einem Zeitpunkt.

var trip_id: StringName
var destination: String
## Fahrweg als Segmentindizes in der Reihenfolge der Fahrt.
var route: PackedInt32Array
## Je Segment des Fahrwegs 1, wenn es zum to_node hin befahren wird, sonst 0.
var route_forward: PackedByteArray
var next_platform_id: StringName
## Stelle des nächsten Halts in der Fahrt.
var call_index := 0
## true, wenn der nächste Halt der letzte der Fahrt ist.
var final := false
## -1 bei freier Fahrt ohne Fahrplanzeit.
var arrival_s: int
var departure_s: int
