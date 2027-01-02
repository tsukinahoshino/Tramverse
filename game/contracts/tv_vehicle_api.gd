@abstract
class_name TvVehicleApi
extends RefCounted
## Fahrdynamik, Bremsen, Gelenke und Fahrerstände. Lieferant: Agent B.

@abstract func setup(city: TvCityPackage, track: TvTrackApi, signals: TvSignalApi) -> Error
## Gibt eine Fahrzeugnummer ab 0 zurück oder -1, wenn das Paket das Fahrzeug nicht kennt.
@abstract func spawn(vehicle_id: StringName, course_id: StringName, front: TvTrackPosition) -> int
@abstract func despawn(handle: int) -> void
@abstract func set_command(handle: int, command: TvDriveCommand) -> void
## 0 voll, 1 vereinfacht, 2 nur Fahrplan.
@abstract func set_tier(handle: int, tier: int) -> void
## Schienenzustand für alle Fahrzeuge: dry, rain oder snow.
@abstract func set_rail(condition: StringName) -> void
## Ab 1.7.0. Frost: Am Fahrdraht liegt streckenweise Eis, das den Strom kurz unterbricht.
@abstract func set_frost(on: bool) -> void
## Beladung von 0 (leer) bis 1 (zulässige Gesamtmasse).
@abstract func set_load(handle: int, share: float) -> void
## Totmann und Türen eines Fahrzeugs, ohne Aufruf die einfachen Vorgaben.
@abstract func set_rules(handle: int, rules: TvOperationRules) -> void
## Ein Fahrgast drückt den Türtaster oder steht in der Lichtschranke. Wirkt nur bei freigegebenen Türen, door zählt wie im Profil.
@abstract func request_door(handle: int, door: int) -> void
## Setzt alle Störungen eines Fahrzeugs neu.
@abstract func set_faults(handle: int, faults: Array[TvFault]) -> void
## Stoß von außen, zum Beispiel durch ein Auto: Änderung der Geschwindigkeit in Blickrichtung und Aufprallgeschwindigkeit in m/s.
@abstract func strike(handle: int, change_mps: float, impact_mps: float) -> void
## Ab 1.13.0. Nächster stehender, kuppelbarer Wagen derselben Bauart auf dem eigenen Gleis: [Fahrzeugnummer, steht voraus, Lücke in m], sonst leer.
@abstract func neighbour(handle: int) -> Array
## Öffnet oder schließt die Bugklappe an der Front oder am Heck. Zwischen gekuppelten Wagen bleiben die Klappen offen.
@abstract func set_flap(handle: int, rear: bool, open: bool) -> void
## Kuppelt mit dem Nachbarn, wenn sich zwei ausgefahrene Kupplungen langsam berühren. Der Zug behält handle. Gibt die verschwundene Nummer zurück oder -1.
@abstract func couple(handle: int) -> int
## Trennt einen stehenden Zug. Der vordere Wagen behält handle, der hintere bekommt die zurückgegebene Nummer und den Kurs course_id, -1 wenn es nicht geht.
@abstract func uncouple(handle: int, course_id: StringName) -> int
## Gibt einem Fahrzeug einen anderen Kurs, zum Beispiel wenn der Fahrer den Wagen wechselt.
@abstract func assign(handle: int, course_id: StringName) -> void
@abstract func tick(delta_s: float) -> void
@abstract func state(handle: int) -> TvVehicleState
## Fahrerstand für den Spieler, end_index zählt die Fahrerstände im Profil. null, wenn es ihn nicht gibt.
@abstract func create_cab(handle: int, end_index: int) -> TvCab
## Zustand aller Fahrzeuge für den Spielstand, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
