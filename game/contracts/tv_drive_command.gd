class_name TvDriveCommand
extends RefCounted
## Einheitliche Befehle an ein Fahrzeug. Fahrerstände übersetzen ihre Bedienelemente mit apply() hierher.

## Angeforderte Zugkraft und Bremskraft, je 0 bis 1.
var drive := 0.0
var brake := 0.0
var emergency_brake := false
## Feststellbremse (Federspeicher) von Hand einlegen.
var parking_brake := false
var deadman := true
## 1 vorwärts, 0 aus, -1 rückwärts.
var reverser := 1
var bell := false
var sanding := false
var doors_release := false
var doors_close := false
var indicator_left := false
var indicator_right := false
var hazard := false
var pantograph := true
var headlight := false
var wiper := false
## Batterie und Fahrerstand sind die beiden ersten Schritte beim Aufrüsten. Ohne sie läuft im Wagen nichts.
var battery := true
var cab_key := true
## Kurzer Impuls: öffnet oder schließt nur die vordere Tür.
var door_front := false
var interior_light := true
## Ab 1.7.0: heizt das Schleifstück und trägt Enteisungsmittel auf den Fahrdraht auf.
var deicing := false
## Gewünschte Weichenlage: left, straight, right oder leer.
var switch_request := &""


func copy() -> TvDriveCommand:
	var out := TvDriveCommand.new()
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out.set(property.name, get(property.name))
	return out


## Wendet eine Funktion aus contracts/catalogs/cab-functions.json an. false bei unbekannter Funktion.
func apply(function_id: StringName, value: float) -> bool:
	match function_id:
		&"drive-brake":
			drive = clampf(value, 0.0, 1.0)
			brake = clampf(-value, 0.0, 1.0)
		&"drive":
			drive = clampf(value, 0.0, 1.0)
		&"brake":
			brake = clampf(value, 0.0, 1.0)
		&"reverser":
			reverser = signi(roundi(value))
		&"switch-left":
			switch_request = &"left" if value > 0.5 else &""
		&"switch-straight":
			switch_request = &"straight" if value > 0.5 else &""
		&"switch-right":
			switch_request = &"right" if value > 0.5 else &""
		&"emergency-brake", &"parking-brake", &"deadman", &"bell", &"sanding", &"doors-release", &"doors-close", &"indicator-left", \
		&"indicator-right", &"hazard", &"pantograph", &"headlight", &"wiper", \
		&"battery", &"cab-key", &"door-front", &"interior-light", &"deicing":
			set(String(function_id).replace("-", "_"), value > 0.5)
		_:
			return false
	return true
