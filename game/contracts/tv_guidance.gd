class_name TvGuidance
extends RefCounted
## Was vor dem Fahrzeug des Spielers liegt. Teil des Snapshots.

var destination := ""
var limit_kmh := 0.0
## Nächste niedrigere Geschwindigkeit und ihr Abstand, 0 wenn keine in Sichtweite ist.
var next_limit_kmh := 0.0
var next_limit_m := 0.0
var stop_id: StringName
var stop_name := ""
## Abstand der Wagenspitze zum Halteplatz, negativ wenn er überfahren ist.
var stop_m := 0.0
## true, solange das Fahrzeug am Halteplatz steht oder ihn noch nicht verlassen hat.
var at_stop := false
## Nächste Weiche gegen die Spitze, null wenn keine in Reichweite ist.
var switch_ahead: TvSwitchView
