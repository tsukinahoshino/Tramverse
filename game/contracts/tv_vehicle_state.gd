class_name TvVehicleState
extends RefCounted
## Zustand eines Fahrzeugs nach einem Tick. SI-Einheiten.

var course_id: StringName
var vehicle_id: StringName
var front: TvTrackPosition
## Stellen aller Drehgestelle in der Reihenfolge des Profils, abwechselnd Segmentindex und Meter, passend für
## TvTrackApi.sample(). Nur das Fahrzeug weiß, über welchen Weichenzweig sein hinterer Teil läuft.
var bogies: PackedFloat64Array
## Belegtes Gleis von der Spitze bis zum Schluss, je Abschnitt Segmentindex, von Meter, bis Meter.
var occupied: PackedFloat64Array
## Lage aller Wagenkästen und danach aller Drehgestelle in Profilreihenfolge, je FRAME_STRIDE Werte: vorderer Punkt
## (Ost, Nord, Höhe), hinterer Punkt (Ost, Nord, Höhe) auf Schienenhöhe, Querneigung in Grad (nach rechts geneigt positiv).
## Beim Kasten sind das seine beiden Enden, beim Drehgestell der vordere und der hintere Radsatz.
var frames: PackedFloat64Array
## Bewegung der Aufbauten in der Federung, gleiche Reihenfolge wie frames, je SWAY_STRIDE Werte: Höhe vorn und hinten, Versatz nach
## rechts vorn und hinten in m, Wanken in Grad (nach rechts positiv). Kommt zu frames dazu, leer heißt keine Bewegung.
var sway: PackedFloat64Array
## Geschwindigkeit in Blickrichtung, negativ bei Rückwärtsfahrt.
var speed_mps := 0.0
var acceleration_mps2 := 0.0
var traction_n := 0.0
## Summe aller Bremskräfte. Die vier Anteile darunter gehören dazu.
var brake_n := 0.0
var brake_electric_n := 0.0
var brake_friction_n := 0.0
var brake_magnetic_n := 0.0
var brake_parking_n := 0.0
var line_voltage_v := 0.0
var line_current_a := 0.0
## true, solange eine Tür nicht verriegelt ist.
var doors_open := false
var doors_released := false
## 0 zu bis 1 ganz offen, die am weitesten offene Tür. doors nennt jede Tür in der Reihenfolge des Profils.
var door_opening := 0.0
var doors: PackedFloat64Array
## Der Warnton vor dem Schließen läuft, oder eine Tür geht zu.
var doors_closing := false
## Ab 1.7.0: Leuchte je Tür, Werte DOOR_…, Reihenfolge wie doors.
var door_lights: PackedByteArray
## Batteriespannung in V, 0 ausgeschaltet. ready: Batterie, Fahrerstand und Umrichter sind an, der Wagen kann fahren.
var battery_v := 24.0
var ready := true
## Totmann: Der Warnton läuft, die Zwangsbremsung läuft.
var deadman_warning := false
var deadman_braking := false
## Störungen, die Liste wird nie verändert, sondern ersetzt. damage: Schaden durch Aufprall, 0 bis 1.
var faults: Array[TvFault] = []
var damage := 0.0
var wheel_slip := false
## Unausgeglichene Querbeschleunigung, nach rechts positiv, und Entlastung der inneren Schiene (ab 1 hebt das Rad ab).
var lateral_mps2 := 0.0
var unloading := 0.0
## Schläge der Radsätze an Weichenzungen, Herzstücken und Kreuzungen seit dem Einsetzen. Steigt der Wert, gab es gerade einen.
## knock_force: Stärke des letzten Schlags, 0 bis 1.
var knocks := 0
var knock_force := 0.0
## Entgleist: Das Fahrzeug rutscht bis zum Stand und fährt nicht mehr.
var derailed := false
## Geschwindigkeit eines Aufpralls in diesem Tick, sonst 0.
var impact_mps := 0.0
## Fahrtrichtung des Umrichters: 1 vorwärts, 0 aus, -1 rückwärts.
var reverser := 1
## Haltestellenbremse hält das Fahrzeug, Federspeicher ist eingelegt, Gefahrbremsung läuft.
var stop_brake := false
var parking_brake := false
var emergency_brake := false
var bell := false
var sanding := false
var indicator_left := false
var indicator_right := false
var headlight := false
var interior_light := true
var wiper := false
var pantograph := true
## Ab 1.7.0. pantograph_lift: 0 abgesenkt bis 1 am Fahrdraht. wire_contact: Strom fließt. wire_frozen: Es ist Frost. wire_ice: Eis am Fahrdraht über dem Wagen, 0 bis 1.
## deicing: Die Enteisung ist an. deicing_warmth: 0 kalt bis 1 warm.
var pantograph_lift := 1.0
var wire_contact := true
var wire_frozen := false
var wire_ice := 0.0
var deicing := false
var deicing_warmth := 0.0
## Gefahrener Weg seit dem Einsetzen, Rückwärtsfahrt zählt zurück. Daraus dreht die Darstellung die Räder.
var travelled_m := 0.0
var mass_kg := 0.0
## Ab 1.13.0: so viele Wagen sind gekuppelt, 0 wenn sich die Bauart nicht kuppeln lässt. flaps: Bugklappen von vorn nach hinten, zwei je
## Wagen, 0 geschlossen bis 1 offen. Erst bei ganz offener Klappe ist die Kupplung zu sehen.
var units := 0
var flaps := PackedFloat64Array()
## Detailstufe der Simulation: 0 voll, 1 vereinfacht, 2 nur Fahrplan.
var tier := 0

const FRAME_STRIDE := 7
const SWAY_STRIDE := 5
## Dunkel: keine Freigabe. Freigegeben oder offen. Schließt. Geschlossen, nachdem sie offen war.
const DOOR_DARK := 0
const DOOR_FREE := 1
const DOOR_CLOSING := 2
const DOOR_SHUT := 3


## Unabhängige Kopie für einen Snapshot.
func copy() -> TvVehicleState:
	var other := TvVehicleState.new()
	for property: StringName in _fields():
		other.set(property, get(property))
	other.front = TvTrackPosition.new(front.segment, front.offset_m, front.facing_forward)
	return other


static var _names: Array[StringName] = []


func _fields() -> Array[StringName]:
	if _names.is_empty():
		for property in get_property_list():
			if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name != "_names":
				_names.append(property.name)
	return _names
