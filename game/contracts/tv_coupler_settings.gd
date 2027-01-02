class_name TvCouplerSettings
extends Resource
## Kuppeln, Trennen und Umsteigen beim Combino. Die Werte stehen in res://contracts/kupplung.tres und lassen sich dort im Inspektor ändern.
## Alle sind Spielregeln oder aus Fotos geschätzt, keine Herstellerangaben.

const PATH := "res://contracts/kupplung.tres"

@export_group("Bugklappe")
## So weit klappt die Schürze unter der Nase nach innen weg, in Grad.
@export_range(0.0, 180.0, 1.0) var flap_angle_deg := 100.0
## Drehachse am Drehpunkt der Klappe: x quer, z längs zum Wagen.
@export var flap_axis := Vector3.RIGHT
## Dauer der Bewegung in Sekunden.
@export_range(0.1, 10.0, 0.1) var flap_s := 2.0
@export_group("Kuppeln")
## Bis zu dieser Geschwindigkeit (m/s) kuppelt der Zug bei Berührung.
@export_range(0.2, 3.0, 0.1) var contact_mps := 1.5
## So weit voraus oder zurück wird ein abgestellter Wagen zum Kuppeln gesucht, in m.
@export_range(5.0, 120.0, 5.0) var prepare_m := 60.0
@export_group("Umsteigen")
@export_range(0.5, 4.0, 0.1) var walk_mps := 1.9
## So weit entfernt darf der andere Wagen stehen, in m.
@export_range(10.0, 200.0, 5.0) var walk_reach_m := 90.0


static func load_or_default() -> TvCouplerSettings:
	var found := load(PATH) as TvCouplerSettings if ResourceLoader.exists(PATH) else null
	return found if found else TvCouplerSettings.new()
