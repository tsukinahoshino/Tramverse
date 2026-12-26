class_name TvSnapshot
extends RefCounted
## Unveränderliches Bild der Simulation nach einem Tick. Einzige Verbindung von der Simulation zur Darstellung.

var tick: int
## Betriebstag (YYYY-MM-DD) und Sekunde seit seinem Beginn.
var service_date: String
var service_second: float
var vehicles: Array[TvVehicleState] = []
## Fahrzeug des Spielers als Index in vehicles, -1 ohne Übernahme.
var player := -1
## Gezeigter Begriff jedes veränderlichen Signalkopfs: "Signal/Kopf" -> Begriff. Immer vollständig, damit bei
## niedriger Bildrate nichts verloren geht. Dasselbe Dictionary, solange sich nichts ändert: is_same() genügt.
var aspects: Dictionary[StringName, String] = {}
## Lage jeder Weiche: Weiche -> left, straight oder right. Ebenfalls dasselbe Dictionary bis zur nächsten Änderung.
var switch_sides: Dictionary[StringName, StringName] = {}
## Zustand der Schienen: dry, rain oder snow. Bestimmt die Haftung und das Wetterbild.
var rail := &"dry"
## Was vor dem Spieler liegt, null ohne Übernahme.
var guidance: TvGuidance
## clear, cloudy, rain, snow oder fog.
var weather := &"clear"
## Querverkehr je gesteuerter Kreuzung wie in TvSignalApi.road_states().
var road_states: Dictionary[StringName, StringName] = {}
## Straßenverkehr: je Teilnehmer AGENT_STRIDE Werte: Art (0 Auto, 1 Bus, 2 Fußgänger, 3 Transporter, 4 Lkw, 5 Rettungswagen, 6 Feuerwehr,
## 7 Polizei), Ost, Nord, Höhe, Azimut, Farbwahl, Lichter (Summe aus LIGHT_…), Neigung zur Seite in Grad.
var agents := PackedFloat64Array()
## Wartende je Bahnsteig, nur wo jemand wartet.
var waiting: Dictionary[StringName, int] = {}

## Nächste Abfahrten je Bahnsteig: [Linie, Ziel, Planzeit in s, Verspätung in s, fällt aus]. Dasselbe Dictionary bis zur nächsten Änderung.
var departures: Dictionary[StringName, Array] = {}

const AGENT_STRIDE := 8
const LIGHT_BLUE := 1
const LIGHT_BRAKE := 2
const LIGHT_LEFT := 4
const LIGHT_RIGHT := 8
