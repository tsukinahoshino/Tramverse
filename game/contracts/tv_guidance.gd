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
## Abstand zum Haltepunkt der Sicherung, -1 ohne. hold_reason: signal, section, switch, crossing, road oder vehicle.
var hold_m := -1.0
var hold_reason: StringName
## Nächstes Signal mit Fahrt- oder Haltbegriff, null wenn keins in Reichweite ist.
var signal_ahead: TvSignalView
## Nächste Sicherung ohne Signal am Gleis: road (Ampel) oder section, leer ohne. guard_open: Der Weg ist frei.
var guard_kind: StringName
var guard_m := 0.0
var guard_open := false
## Anmeldung an Ampeln: stored (gespeichert, „A“), open (Fahrt) oder leer.
var priority: StringName
## Abstand zum nächsten Streckentrenner, -1 ohne Tafel in Sicht.
var insulator_m := -1.0
## Fahrt laut Fahrplan, line leer bei freier Fahrt. call_index ist der nächste Halt darin.
var trip_id: StringName
var line := ""
var call_index := 0
var delay_s := 0
## Planzeiten des nächsten Halts in Sekunden des Betriebstags, -1 ohne.
var arrival_s := -1
var departure_s := -1
## Fahrgäste an Bord, Platz im Fahrzeug und Wartende am nächsten Halt. boarding, solange Fahrgäste wechseln.
var on_board := 0
var capacity := 0
var waiting := 0
var boarding := false
## Ab 1.13.0. Was beim Kuppeln gerade geht: uncouple (Zug trennen), prepare (Klappen öffnen), retract (Klappen schließen) oder leer.
var coupling: StringName
## Kurs des abgestellten Wagens, zu dem der Fahrer hinübergehen kann, sonst leer.
var walk: StringName
