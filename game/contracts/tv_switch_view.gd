class_name TvSwitchView
extends RefCounted
## Eine Weiche, wie die Oberfläche sie anzeigt.

var switch_id: StringName
var distance_m := 0.0
## Mögliche Lagen von links nach rechts.
var sides: Array[StringName] = []
var side: StringName
var settable := false
## Warum sie sich nicht stellen lässt: occupied, locked, damaged oder leer.
var reason: StringName
## Lage nach dem Fahrweg des Kurses, leer ohne Vorgabe.
var wanted: StringName
