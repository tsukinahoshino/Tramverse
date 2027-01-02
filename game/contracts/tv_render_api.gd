@abstract
class_name TvRenderApi
extends RefCounted
## Darstellung aus Snapshots. Liest die Simulation nie direkt. Fahrzeugszenen, Signalbilder und Standorte kommen
## aus dem Stadtpaket. Lieferant: Agent A.

## world ist derselbe Knoten wie bei der Kartenverwaltung.
@abstract func setup(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D) -> Error
## alpha 0 bis 1 zwischen den beiden letzten Ticks.
@abstract func apply(previous: TvSnapshot, current: TvSnapshot, alpha: float) -> void
## Hängt den Fahrerstand an das Fahrzeug des Kurses und stellt die Kamera hinein. null löst ihn wieder.
@abstract func set_cab(course_id: StringName, cab: TvCab) -> void
## Kamera umstellen: cab, passenger, chase oder free.
@abstract func set_view(view: StringName) -> void
## Blick drehen (rechts, oben) in Grad, Abstand mit zoom vervielfachen, freie Kamera in Metern verschieben (rechts, oben, zurück).
@abstract func steer_view(turn_deg: Vector2, zoom: float, move_m: Vector3) -> void
## Freie Kamera an eine Stelle in Paketkoordinaten setzen, Blick nach Azimut und Höhenwinkel.
@abstract func look_from(east_m: float, north_m: float, height_m: float, azimuth_deg: float, pitch_deg: float) -> void
## Standort der Kamera in Paketkoordinaten: x = Ost, y = Nord, z = Höhe.
@abstract func camera_point() -> Vector3
## 0 niedrig, 1 mittel, 2 hoch, 3 ultra.
@abstract func set_quality(level: int) -> void
## Ab Vertrag 1.6.0. scale: Anteil der Auflösung der 3D-Ansicht, 0,5 bis 1. brightness: Belichtung, 1 ist normal.
@abstract func set_picture(scale: float, brightness: float) -> void
## Gerät eines Arbeitswagens am Fahrzeug des Spielers zeigen und hören: Aufgabe wie work.tasks im Fahrzeugprofil, leer schaltet ab.
@abstract func set_work(task: StringName) -> void
## Ab Vertrag 1.9.0: Anbaugerät am Wagen des Spielers zeigen, kind wie work.attachments im Fahrzeugprofil, drop 0 gehoben bis 1 gesenkt. Leer nimmt es ab.
@abstract func show_attachment(kind: StringName, drop: float) -> void
## Hallenkulisse um den Wagen des Spielers. Sie ist erfunden und zeigt nur Wagen und Halle. place: cab, front, doors, running-gear, roof
## oder interior stellt die Kamera, leer blendet die Halle wieder aus.
@abstract func show_hall(place: StringName) -> void
## Ab 1.13.0. Weg des Fahrers vom Fahrerstand eines Wagens in den eines anderen: [Länge, Stelle der ersten Tür, Stelle der zweiten Tür] in m, leer wenn einer fehlt.
@abstract func start_walk(from_course: StringName, to_course: StringName) -> PackedFloat64Array
## Ab 1.16.0, statt walk_hall() aus 1.15.0. Stellt den Spieler zu Fuß an den Eingang der Halle, die Kamera ist sein Blick. Vorher show_hall().
## stuck: Nummer der Tür, die klemmt, -1 ohne. false ohne Halle.
@abstract func start_stroll(stuck: int) -> bool
## Ein Schritt: move rechts und vorwärts bis Länge 1, turn Blick nach rechts und oben in Grad.
@abstract func stroll(move: Vector2, turn: Vector2, run: bool, delta: float) -> TvStroll
## Führt action aus TvStroll aus, dazu crouch: hinhocken oder aufstehen. Ab 1.16.1 inside: ohne Weg über den Hof gleich hinter der Tür stehen, etwa beim Wagentausch. sit beendet den Gang, danach stellt show_hall() die Kamera.
@abstract func stroll_act(action: StringName, door: int) -> void
## Zeigt am Boden, wo diese Stelle zu prüfen ist.
@abstract func mark_place(place: StringName, shown: bool) -> void
## Kamera an diese Stelle des Wegs von start_walk(), mit Gehbewegung. Negativ beendet den Gang.
@abstract func walk_to(distance_m: float) -> void
## Ab 1.16.0. Wagennummer des Spielerwagens, 0 überlässt die Wahl der Darstellung. Gilt, wenn seine Bauart diese Nummer hat.
@abstract func set_fleet_number(number: int) -> void
## Nummer des vorderen Wagens der Bahn dieses Kurses, 0 ohne.
@abstract func fleet_number(course_id: StringName) -> int
## Außenspiegel am Halt: Blick an den Türen des Spielers entlang nach hinten. null, solange er nicht gebraucht wird oder die Grafikstufe ihn auslässt.
@abstract func mirror() -> Texture2D
## Messwerte des letzten Bilds: frame_ms, triangles, draw_calls, texture_bytes.
@abstract func stats() -> Dictionary
