class_name TvTrip
extends RefCounted
## Eine Fahrt mit ihren Halten, für die Wahl im Menü, die Fahrplananzeige und den Verkehr.

var trip_id: StringName
var course_id: StringName
## Liniennummer, leer bei freien Fahrten.
var line := ""
var destination := ""
## Fahrweg und seine Liniennummer, auch bei freien Fahrten.
var pattern_id := &""
var pattern_line := ""
## Beginn und Ende in Sekunden des Betriebstags, -1 bei freien Fahrten.
var start_s := -1
var end_s := -1
var platform_ids: Array[StringName] = []
var names := PackedStringArray()
## Ankunft und Abfahrt je Halt, -1 bei freien Fahrten.
var arrivals := PackedInt32Array()
var departures := PackedInt32Array()
