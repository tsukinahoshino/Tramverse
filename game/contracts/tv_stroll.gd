class_name TvStroll
extends RefCounted
## Ab 1.16.0. Der Spieler zu Fuß in der Halle, wie ihn TvRenderApi.stroll() nach jedem Schritt meldet.

## Stelle des Rundgangs, an der er steht: front, doors, running-gear, roof, interior. Leer dazwischen.
var place := &""
## Was die Handlungstaste jetzt täte: gate (Hallentür öffnen), open oder close (Wagentür), sit (auf den Fahrersitz). Leer ohne.
var action := &""
## Nummer der Tür für open und close.
var door := -1
var crouched := false
## Gegangene Schritte seit dem Anfang, für Geräusche.
var steps := 0
