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
## Gerät eines Arbeitswagens am Fahrzeug des Spielers zeigen und hören: Aufgabe wie work.tasks im Fahrzeugprofil, leer schaltet ab.
@abstract func set_work(task: StringName) -> void
## Messwerte des letzten Bilds: frame_ms, triangles, draw_calls, texture_bytes.
@abstract func stats() -> Dictionary
