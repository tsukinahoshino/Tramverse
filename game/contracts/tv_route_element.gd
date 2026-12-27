class_name TvRouteElement
extends RefCounted
## Etwas auf dem Weg, das ein Kurs erst befahren darf, wenn es ihm gehört: Weiche, Gleiskreuzung oder eingleisiger
## Abschnitt. Dazu Übergänge mit Ampel, die er erst befahren darf, wenn der Querverkehr steht.

var id: StringName
## switch, crossing, section oder road.
var kind: StringName
## Bis hierher darf die Wagenspitze fahren, solange das Element nicht dem Kurs gehört. Negativ, wenn sie schon darin steht.
var from_m := 0.0
## Ende des Elements entlang des Wegs.
var to_m := 0.0
## Bei section der Einfahrtsknoten, bei road die Steuerung. Übergänge derselben Steuerung öffnen gemeinsam.
var entry: StringName
## Bei Weichen der Zweig, über den der Weg führt.
var side: StringName
## true, wenn die Weiche gegen die Spitze befahren wird.
var facing := false
## Bei road: Die Steuerung hat Signale am Gleis.
var signalled := false
## Bei road: ab diesem Abstand meldet sich ein Kurs mit IBIS voran, 0 ohne Voranmeldung.
var announce_m := 0.0
