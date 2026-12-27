@abstract
class_name TvTimetableApi
extends RefCounted
## Betriebstage, Kurse und Aufträge. Lieferant: Agent E.

@abstract func setup(city: TvCityPackage, track: TvTrackApi) -> Error
## Öffnet einen Betriebstag (YYYY-MM-DD) und nennt seine Kurse. Fährt an dem Tag nichts, sind es die freien Fahrten.
@abstract func open_day(service_date: String) -> PackedStringArray
## Jeder Fahrweg als freie Fahrt ohne Zeiten, Kennung "frei/<Fahrweg>", an jedem Tag.
@abstract func free_courses() -> PackedStringArray
## Tage von from bis to (YYYY-MM-DD, einschließlich), an denen Kurse fahren.
@abstract func service_days(from: String, to: String) -> PackedStringArray
## Fahrten des geöffneten Tages nach Abfahrt, ohne freie Fahrten.
@abstract func trips() -> Array[TvTrip]
## null, wenn es die Fahrt am geöffneten Tag nicht gibt.
@abstract func trip(trip_id: StringName) -> TvTrip
## Setzt einen Kurs auf eine seiner Fahrten, ohne call_index auf deren Anfang. Sonst beginnt der Dienst an diesem Halt, der letzte zählt nicht.
@abstract func select(course_id: StringName, trip_id: StringName, call_index := 0) -> bool
## Stellt einen freien Kurs auf den Fahrweg einer anderen freien Fahrt um, ab der Stelle place des Wagens. false, wenn dieser Fahrweg hier nicht
## in Fahrtrichtung weiterführt oder kein Halt mehr folgt. only_check ändert nichts.
@abstract func reroute(course_id: StringName, trip_id: StringName, place: TvTrackPosition, only_check := false) -> bool
@abstract func course_title(course_id: StringName) -> String
## Auftrag nach dem Stand des Kurses. Ohne Wahl beginnt er mit der ersten Fahrt, die nach service_second noch läuft.
## null, wenn der Kurs nichts mehr zu tun hat.
@abstract func duty(course_id: StringName, service_second: int) -> TvDuty
@abstract func report_call(course_id: StringName, platform_id: StringName, service_second: int, departing: bool) -> void
## Verspätung in Sekunden, negativ bei Verfrühung.
@abstract func delay_s(course_id: StringName) -> int
## Gemeldete Halte und Verspätungen für den Spielstand, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
