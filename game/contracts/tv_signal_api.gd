@abstract
class_name TvSignalApi
extends RefCounted
## Signale, Weichenlagen und Sicherung eingleisiger Abschnitte. Lieferant: Agent D.

@warning_ignore("unused_signal")
signal aspect_changed(signal_id: StringName, head_id: StringName, aspect: String)
@warning_ignore("unused_signal")
signal switch_changed(switch_id: StringName, side: StringName)
## Ein Fahrzeug hat eine falsch liegende Weiche stumpf befahren und die Zungen umgestellt (Auffahren).
## forced ist true, wenn die Weiche verschlossen war: Dann ist sie beschädigt und lässt sich nicht mehr stellen.
@warning_ignore("unused_signal")
signal switch_trailed(switch_id: StringName, side: StringName, course_id: StringName, forced: bool)

@abstract func setup(city: TvCityPackage, track: TvTrackApi) -> Error
@abstract func tick(delta_s: float) -> void
## Gezeigter Begriff jedes veränderlichen Signalkopfs, wie in TvSnapshot.aspects. Neues Dictionary nur bei Änderung.
@abstract func aspects() -> Dictionary[StringName, String]
## Signale in Blickrichtung, nächstes zuerst.
@abstract func ahead(from: TvTrackPosition, distance_m: float) -> Array[TvSignalView]
## Lage jeder Weiche, wie in TvSnapshot.switch_sides. Neues Dictionary nur bei Änderung.
@abstract func switch_sides() -> Dictionary[StringName, StringName]
## Mögliche Lagen, jetzige Lage und ob sie sich gerade stellen lässt. null bei unbekannter Weiche. distance_m und wanted bleiben leer.
@abstract func switch_view(switch_id: StringName) -> TvSwitchView
## false, wenn die Weiche belegt, verschlossen oder nicht stellbar ist.
@abstract func request_switch(switch_id: StringName, side: StringName, course_id: StringName) -> bool
## Belegung melden, occupied wie in TvVehicleState. Die Simulation ruft das für jedes Fahrzeug in jedem Tick auf.
## Ein leeres occupied meldet das Fahrzeug ab: Reservierungen und Anmeldungen verfallen.
@abstract func report_vehicle(course_id: StringName, front: TvTrackPosition, occupied: PackedFloat64Array) -> void
## Darf der Kurs in den eingleisigen Abschnitt einfahren? Gilt auch ohne sichtbares Signal.
@abstract func may_enter(section_id: StringName, course_id: StringName) -> bool
## Setzt Anmeldungen, Reservierungen, Abfertigung und Ampeltakt für einen neuen Betriebsbeginn zurück.
@abstract func reset(service_second: float) -> void
## Weichen, Gleiskreuzungen, eingleisige Abschnitte und Übergänge mit Ampel vor der Wagenspitze, nächstes zuerst. Weichen gegen die Spitze
## führen nach sides weiter.
@abstract func elements_ahead(from: TvTrackPosition, distance_m: float, sides: Dictionary[StringName, StringName]) -> Array[TvRouteElement]
## Reserviert alle Elemente für den Kurs oder keins. entries nennt je Abschnitt den Einfahrtsknoten. Folgefahrten derselben
## Richtung teilen sich einen Abschnitt, solange niemand aus der Gegenrichtung wartet. Abgelehnte Anfragen für Abschnitte
## werden in ihrer Reihenfolge vorgemerkt. Für einen Übergang mit Ampel ist der Aufruf die Anmeldung, true heißt freie Fahrt.
@abstract func reserve(course_id: StringName, ids: Array[StringName], entries: Dictionary) -> bool
## Gibt Reservierungen und Anmeldungen an Übergängen und Signalen zurück, die der Kurs nicht mehr braucht. Befahrene Elemente werden von selbst frei, wenn er sie verlassen hat.
@abstract func release(course_id: StringName, ids: Array[StringName]) -> void
## true, wenn das Element dem Kurs gehört.
@abstract func holds(course_id: StringName, id: StringName) -> bool
## Ein anderer Kurs, dem das Element gehört, sonst leer.
@abstract func holder(course_id: StringName, id: StringName) -> StringName
## Meldet den Kurs bei der Steuerung eines Signals an, bis er daran vorbei ist oder release() es zurücknimmt.
## turn (left, right, straight) wählt das passende Fahrsignal, doors_open lässt das T-Feld leuchten.
@abstract func request_signal(signal_id: StringName, course_id: StringName, turn := &"", doors_open := false) -> void
## Die Abfahrtszeit am Bahnsteig ist erreicht: Abfahrtsignale dort zeigen „Abfahrt“, bis der Kurs losgefahren ist.
@abstract func report_departure(platform_id: StringName, course_id: StringName) -> void
## Querverkehr je gesteuertem Übergang: go, amber oder stop. Neues Dictionary nur bei Änderung.
@abstract func road_states() -> Dictionary[StringName, StringName]
## Belegungen, Anforderungen und Weichenlagen für den Spielstand, nur Werte, die JSON kennt.
@abstract func save_state() -> Dictionary
@abstract func load_state(state: Dictionary) -> Error
