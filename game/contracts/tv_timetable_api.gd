@abstract
class_name TvTimetableApi
extends RefCounted
## Betriebstage, Kurse und Aufträge. Lieferant: Agent E.

@abstract func setup(city: TvCityPackage, track: TvTrackApi) -> Error
## Öffnet einen Betriebstag (YYYY-MM-DD) und nennt seine Kurse.
@abstract func open_day(service_date: String) -> PackedStringArray
## Pakete ohne Fahrplan bieten ihre Fahrwege als freie Fahrten an, Kennung "frei/<Fahrweg>".
@abstract func course_title(course_id: StringName) -> String
## null, wenn der Kurs zu dieser Zeit nichts zu tun hat.
@abstract func duty(course_id: StringName, service_second: int) -> TvDuty
@abstract func report_call(course_id: StringName, platform_id: StringName, service_second: int, departing: bool) -> void
## Verspätung in Sekunden, negativ bei Verfrühung.
@abstract func delay_s(course_id: StringName) -> int
## Gemeldete Halte und Verspätungen für den Spielstand, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
