extends SceneTree
## Prüft Gleisgraph, Weichen, Gelenkkinematik, Fahrdynamik, Halte, Spielstand und Bedienflächen in der echten Engine.
##
## godot --headless --path game --script res://tests/drive_tests.gd [-- <Datei für Messwerte.json>]
## Das Testfeld (tests/data) ist erfunden und hat Steigungen, eine Rückfallweiche und eine verschlossene Weiche.
## Der Ring in Brandenburg kommt aus dem beigelegten Paket.

const FIELD := "res://tests/data"
const CITY := "res://packages/brandenburg-havel-current"
## Profil aus der Fahrzeugsammlung. Es läuft hier auch ohne Stadtpaket mit passender Spurweite.
const TRAMLINK := "res://../vehicles-src/tramlink-potsdam/vehicle.json"
const TICK := TvSimulationApi.TICK_S
## BOStrab Anlage 2: Tabelle 2 (alle Bremsen) und Tabelle 1 (eine Bremse ausgefallen), Bremswege in m über km/h.
const EMERGENCY_M := {20: 9.0, 30: 17.0, 40: 27.0, 50: 39.0, 60: 54.0, 70: 69.0}
const ONE_FAILED_M := {20: 20.0, 30: 40.0, 40: 65.0, 50: 94.0, 60: 131.0, 70: 177.0, 80: 230.0}

const Path := preload("res://systems/vehicles/vehicle_path.gd")
const Articulation := preload("res://systems/vehicles/articulation.gd")
const Dynamics := preload("res://systems/vehicles/drive_dynamics.gd")
const Ride := preload("res://systems/vehicles/ride.gd")

var _checks := 0
var _failures := 0
var _measured := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_graph()
	_switches()
	_kinematics_field()
	_dynamics()
	_hill()
	_suspension()
	_too_fast()
	_collisions()
	if FileAccess.file_exists(TRAMLINK):
		_seven_parts(JSON.parse_string(FileAccess.get_file_as_string(TRAMLINK)))
	_work_cars()
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(CITY)):
		_ring(&"frei/pt-ring-uhrzeigersinn")
		_ring(&"frei/pt-ring-gegen-uhrzeigersinn")
	else:
		print("Paket brandenburg-havel-current fehlt, Prüfungen am echten Gleis übersprungen")
	await _touch()
	var args := OS.get_cmdline_user_args()
	if args.size() == 1:
		FileAccess.open(args[0], FileAccess.WRITE).store_string(JSON.stringify(_measured, " "))
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FEHLER  ", text)


func _open(folder: String) -> TvComposition:
	var city := TvCityPackage.new()
	_check(city.open(folder, "") == OK, "%s öffnet" % folder)
	var systems := TvComposition.new({&"map": load("res://systems/map/map_stub.gd"), &"rendering": load("res://systems/rendering/rendering_stub.gd")})
	_check(systems.open(city, null) == OK, "%s: Systeme starten" % folder)
	return systems


# --- Gleisgraph -----------------------------------------------------------------

func _graph() -> void:
	var systems := _open(FIELD)
	var track := systems.track
	var none: Dictionary[StringName, StringName] = {}
	var spot := TvTrackPosition.new(track.segment_index(&"sg-s-1"), 100.0, true)
	var moved := track.advance(spot, 50.0, none)
	_check(moved.segment == spot.segment and is_equal_approx(moved.offset_m, 150.0), "advance fährt innerhalb eines Segments")
	var open: Dictionary[StringName, StringName] = {&"sw-w": &"left"}
	var away := track.advance(spot, 450.0, open)
	var back := track.advance(away, -450.0, open)
	_check(away.segment != spot.segment and back.segment == spot.segment and absf(back.offset_m - 100.0) < 1e-6 and back.facing_forward, "450 m vor und zurück über eine Weiche führt an den Anfang")
	# Gegen die Spitze bestimmt die Weichenlage den Weg.
	var before := TvTrackPosition.new(track.segment_index(&"sg-n-1"), track.segment_length_m(track.segment_index(&"sg-n-1")) - 5.0, true)
	for pair: Array in [[&"straight", &"sg-n-2"], [&"right", &"sg-depot"]]:
		var sides: Dictionary[StringName, StringName] = {&"sw-d": pair[0]}
		_check(track.segment_id(track.advance(before, 10.0, sides).segment) == pair[1], "Weiche %s führt nach %s" % pair)
	# Stumpf kommt man immer zur Spitze.
	var branch := TvTrackPosition.new(track.segment_index(&"sg-depot"), 5.0, false)
	var wrong: Dictionary[StringName, StringName] = {&"sw-d": &"straight"}
	_check(track.segment_id(track.advance(branch, 10.0, wrong).segment) == &"sg-n-1", "Stumpf befahren führt jeder Zweig zur Spitze")
	var end := track.advance(TvTrackPosition.new(track.segment_index(&"sg-depot"), 5.0, true), 1000.0, none)
	_check(is_equal_approx(end.offset_m, track.segment_length_m(end.segment)), "Am Netzende bleibt die Position stehen")
	# Was voraus liegt, muss an derselben Stelle liegen, die advance erreicht.
	var ahead := track.objects_ahead(spot, 900.0, systems.signals.switch_sides())
	_check(ahead.size() > 4, "Voraus liegen Halte, Weichen und Tempowechsel")
	for i in range(1, ahead.size()):
		_check(ahead[i].distance_m >= ahead[i - 1].distance_m, "Objekte voraus sind nach Entfernung sortiert")
	for row in TvCityPackageRows.stops(FIELD):
		for item in ahead:
			if item.kind == &"stop" and item.id == StringName(row.id):
				var at := track.advance(spot, item.distance_m, systems.signals.switch_sides())
				_check(track.segment_id(at.segment) == row.stop_segment and absf(at.offset_m - row.stop_at_m) < 1e-6, "Halteplatz %s liegt genau dort" % row.id)
	_check(track.speed_limit_kmh(spot) == 40.0, "Zulässige Geschwindigkeit kommt aus dem Netz")
	# Steigung: Die Höhe folgt der Neigung.
	var e1 := track.segment_index(&"sg-e-1")
	var h := track.sample(PackedFloat64Array([e1, 50.0, e1, 120.0]))
	_check(absf((h[9] - h[2]) - 70.0 * 0.020) < 1e-9 and absf(h[4] - 20.0) < 1e-9, "20 Promille auf 70 m ergeben 1,4 m")


class TvCityPackageRows:
	static func stops(folder: String) -> Array[Dictionary]:
		var city := TvCityPackage.new()
		city.open(folder, "")
		return city.rows("SELECT id, stop_segment, stop_at_m FROM platform")


# --- Weichen --------------------------------------------------------------------

func _switches() -> void:
	var systems := _open(FIELD)
	var signals := systems.signals
	var track := systems.track
	var events := []
	signals.switch_trailed.connect(func(id: StringName, side: StringName, _course: StringName, forced: bool) -> void: events.append([id, side, forced]))
	_check(signals.switch_sides()[&"sw-w"] == &"right" and signals.switch_sides()[&"sw-d"] == &"straight", "Weichen beginnen in Grundstellung")
	var before := signals.switch_sides()
	_check(signals.request_switch(&"sw-w", &"left", &"k1") and signals.switch_sides()[&"sw-w"] == &"left", "Freie Weiche lässt sich stellen")
	_check(before[&"sw-w"] == &"right", "Alte Snapshots behalten ihre Weichenlage")
	_check(not signals.request_switch(&"sw-w", &"straight", &"k1"), "Unbekannte Lage wird abgelehnt")
	_check(not signals.request_switch(&"sw-d", &"right", &"k1") and signals.switch_view(&"sw-d").reason == &"locked", "Verschlossene Weiche lässt sich nicht stellen")
	# Belegt: Ein Fahrzeug steht 2 m vor der Spitze.
	var tip := track.segment_index(&"sg-e-1")
	signals.report_vehicle(&"k1", null, PackedFloat64Array([tip, 2.0, 30.0]))
	_check(not signals.request_switch(&"sw-w", &"right", &"k1") and signals.switch_view(&"sw-w").reason == &"occupied", "Belegte Weiche lässt sich nicht stellen")
	signals.report_vehicle(&"k1", null, PackedFloat64Array([tip, 8.0, 36.0]))
	_check(signals.request_switch(&"sw-w", &"right", &"k1"), "Nach dem Räumen lässt sie sich wieder stellen")
	# Auffahren: Aus dem linken Zweig sg-s-2 zur Spitze, die Weiche liegt rechts.
	var from := track.segment_index(&"sg-s-2")
	var length := track.segment_length_m(from)
	signals.report_vehicle(&"k1", null, PackedFloat64Array([from, length - 4.0, length - 1.0]))
	_check(events.is_empty(), "Vor der Weiche passiert nichts")
	signals.report_vehicle(&"k1", null, PackedFloat64Array([tip, 0.0, 1.0, from, length - 4.0, length]))
	_check(events == [[&"sw-w", &"left", false]] and signals.switch_sides()[&"sw-w"] == &"left", "Stumpf befahren stellt die Räder die Weiche um")
	signals.report_vehicle(&"k1", null, PackedFloat64Array([tip, 0.0, 2.0, from, length - 3.0, length]))
	_check(events.size() == 1, "Auffahren wird einmal gemeldet")
	signals.report_vehicle(&"k1", null, PackedFloat64Array([tip, 5.0, 9.0]))
	_check(signals.switch_sides()[&"sw-w"] == &"right", "Rückfallweiche fällt nach dem Räumen in die Grundstellung")
	# Verschlossene Weiche aus dem Abstellgleis.
	var depot := track.segment_index(&"sg-depot")
	var main := track.segment_index(&"sg-n-1")
	var end := track.segment_length_m(main)
	signals.report_vehicle(&"k1", null, PackedFloat64Array([main, end - 1.0, end, depot, 0.0, 3.0]))
	_check(events.size() == 2 and events[1] == [&"sw-d", &"right", true] and signals.switch_view(&"sw-d").reason == &"damaged", "Auffahren einer verschlossenen Weiche beschädigt sie")
	_check(signals.may_enter(&"ss-1" if false else _section(), &"k1") and true, "Freier Abschnitt lässt sich befahren")
	signals.report_vehicle(&"k2", null, PackedFloat64Array([tip, 5.0, 9.0]))
	_check(not signals.may_enter(_section(), &"k1"), "Belegter eingleisiger Abschnitt sperrt den Gegenkurs")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(signals.save_state()))
	var other := _open(FIELD).signals
	_check(other.load_state(saved) == OK and other.switch_sides() == signals.switch_sides() and other.switch_view(&"sw-d").reason == &"damaged", "Weichenlagen überstehen den Spielstand")


func _section() -> StringName:
	var city := TvCityPackage.new()
	city.open(FIELD, "")
	return StringName(city.rows("SELECT id FROM single_track_section LIMIT 1")[0].id)


# --- Gelenkkinematik ------------------------------------------------------------

## Prüft eine Lage: Radsätze auf der Achse, Achsstand, Gelenke geschlossen, Kastenlängen, Drehzapfen in der Kastenachse.
func _pose_error(profile: Dictionary, track: TvTrackApi, state: TvVehicleState) -> float:
	var f := state.frames
	var worst := 0.0
	var point := func(i: int, k: int) -> PackedFloat64Array: return f.slice(i * 7 + k, i * 7 + k + 3)
	var gap := func(p: PackedFloat64Array, q: PackedFloat64Array) -> float: return sqrt((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 + (p[2] - q[2]) ** 2)
	var bodies: int = profile.bodies.size()
	for i in bodies:
		worst = maxf(worst, absf(gap.call(point.call(i, 0), point.call(i, 3)) - profile.bodies[i].length_m.value))
		if i > 0 and profile.joints[i - 1].kind == "coupler":
			# Gekuppelte Wagen: Die Drehbolzen behalten ihren Abstand, die Kästen dürfen sich im Bogen gegeneinander versetzen.
			var bolts := []
			for side: Array in [[i - 1, 1.0 - Articulation.COUPLER_M / profile.bodies[i - 1].length_m.value], [i, Articulation.COUPLER_M / profile.bodies[i].length_m.value]]:
				var p: PackedFloat64Array = point.call(side[0], 0)
				var q: PackedFloat64Array = point.call(side[0], 3)
				bolts.append(PackedFloat64Array([p[0] + (q[0] - p[0]) * side[1], p[1] + (q[1] - p[1]) * side[1], p[2] + (q[2] - p[2]) * side[1]]))
			worst = maxf(worst, absf(gap.call(bolts[0], bolts[1]) - 2.0 * Articulation.COUPLER_M))
		elif i > 0:
			worst = maxf(worst, gap.call(point.call(i - 1, 3), point.call(i, 0)))
	var begin := {}
	var at := 0.0
	for i in bodies:
		begin[profile.bodies[i].id] = [i, at]
		at += profile.bodies[i].length_m.value
	for i in profile.bogies.size():
		var bogie: Dictionary = profile.bogies[i]
		var front: PackedFloat64Array = point.call(bodies + i, 0)
		var rear: PackedFloat64Array = point.call(bodies + i, 3)
		# Ein einzelner Radsatz richtet sich nach einem kurzen Stück Gleis.
		var wheelbase := maxf(bogie.wheelbase_m.value, 2.0 * Articulation.SINGLE_AXLE_M)
		worst = maxf(worst, absf(gap.call(front, rear) - wheelbase))
		var body: Array = begin[bogie.body_id]
		var share: float = (bogie.offset_m.value - body[1]) / profile.bodies[body[0]].length_m.value
		var a: PackedFloat64Array = point.call(body[0], 0)
		var b: PackedFloat64Array = point.call(body[0], 3)
		var pivot := PackedFloat64Array([a[0] + (b[0] - a[0]) * share, a[1] + (b[1] - a[1]) * share, a[2] + (b[2] - a[2]) * share])
		var middle := PackedFloat64Array([(front[0] + rear[0]) / 2.0, (front[1] + rear[1]) / 2.0, (front[2] + rear[2]) / 2.0])
		worst = maxf(worst, gap.call(pivot, middle))
		# Drehzapfen laut bogies liegt im Bogen höchstens um den Pfeil neben der Achse.
		var axis := track.sample(PackedFloat64Array([state.bogies[i * 2], state.bogies[i * 2 + 1]]))
		var arrow := gap.call(middle, axis.slice(0, 3)) as float
		_check(arrow < wheelbase ** 2 / 8.0 / 14.0, "Drehzapfen %s liegt am Gleis (%.4f m)" % [bogie.id, arrow])
	return worst


func _angle(p: PackedFloat64Array, i: int, k: int) -> float:
	var a := Vector2(p[i * 7] - p[i * 7 + 3], p[i * 7 + 1] - p[i * 7 + 4])
	var b := Vector2(p[k * 7] - p[k * 7 + 3], p[k * 7 + 1] - p[k * 7 + 4])
	return absf(rad_to_deg(a.angle_to(b)))


func _kinematics_field() -> void:
	var systems := _open(FIELD)
	var handle := systems.vehicles.spawn(&"vh-testbahn", &"k1", TvTrackPosition.new(systems.track.segment_index(&"sg-s-1"), 60.0, true))
	_check(handle == 0, "Testbahn (Jakobsdrehgestelle) lässt sich einsetzen")
	var profile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIELD + "/vehicles/vh-testbahn.json"))
	var command := TvDriveCommand.new()
	systems.vehicles.set_command(handle, command)
	var worst := 0.0
	var climbed := 0.0
	for i in 60 * 240:
		var now := systems.vehicles.state(handle)
		command.drive = 0.5 if now.speed_mps < 6.0 else 0.0
		command.brake = 0.4 if now.speed_mps > 6.6 else 0.0
		systems.vehicles.tick(TICK)
		systems.signals.report_vehicle(&"k1", now.front, now.occupied)
		if i % 10 == 0:
			worst = maxf(worst, _pose_error(profile, systems.track, now))
			climbed = maxf(climbed, now.frames[2])
	_check(worst < 1e-6, "Gelenke bleiben auf %s m geschlossen, mit Steigung und Bögen" % String.num_scientific(worst))
	_check(climbed > 1.0, "Die Testbahn ist dabei über die Steigung gefahren (%.2f m)" % climbed)
	_measured["gelenkfehler_testbahn_m"] = worst


## Sieben Wagenkästen auf vier Fahrwerken, drei Kästen hängen frei zwischen ihren Nachbarn. Dazu die Bremswege dieses Profils.
func _seven_parts(profile: Dictionary) -> void:
	var systems := _open(FIELD)
	var path := Path.new(systems.track, TvTrackPosition.new(systems.track.segment_index(&"sg-s-1"), 60.0, true))
	var joints := Articulation.new(profile, systems.track)
	var state := TvVehicleState.new()
	var length: float = profile.length_m.value
	var sides := systems.signals.switch_sides()
	var worst := 0.0
	var bend := 0.0
	var front := 0.0
	_check(path.reach_rear(-length, sides), "Die Tramlink passt auf das Startgleis")
	while front < 1500.0 and path.reach_front(front, sides):
		state.frames = joints.solve(path, front)
		var pivots := joints.pivots(front)
		state.bogies.resize(pivots.size() * 2)
		for i in pivots.size():
			path.locate(pivots[i], state.bogies, i * 2)
		worst = maxf(worst, _pose_error(profile, systems.track, state))
		for k in profile.bodies.size() - 1:
			bend = maxf(bend, _angle(state.frames, k, k + 1))
		front += 0.25
	_check(front > 900.0, "Die Tramlink fährt durch das Testfeld (%.0f m)" % front)
	_check(worst < 1e-6, "Sieben Teile: Gelenke bleiben auf %s m geschlossen" % String.num_scientific(worst))
	_check(bend > 3.0 and bend < 45.0, "Sieben Teile: größter Knick an einem Gelenk %.1f Grad" % bend)
	_measured["gelenkfehler_tramlink_m"] = worst
	_measured["groesster_knick_tramlink_grad"] = bend
	for kmh: int in EMERGENCY_M:
		var way := _stop_distance(profile, kmh, &"dry")
		_measured["tramlink_gefahrbremsweg_%d_m" % kmh] = way
		_check(way <= EMERGENCY_M[kmh], "Tramlink: Gefahrbremsung aus %d km/h: %.1f m, erlaubt %.0f m" % [kmh, way, EMERGENCY_M[kmh]])
	for kind: String in ["electrodynamic", "friction", "magnetic_track"]:
		for kmh: int in ONE_FAILED_M:
			if kmh > profile.max_speed_kmh.value:
				continue
			var way := _stop_distance(_without(profile, kind), kmh, &"dry")
			_check(way <= ONE_FAILED_M[kmh], "Tramlink ohne %s aus %d km/h: %.1f m, erlaubt %.0f m" % [kind, kmh, way, ONE_FAILED_M[kmh]])


## Doppeltraktion: Im geraden Gleis steht der zweite Wagen genau so da wie der erste allein, im Bogen knicken die Wagen an der Kupplung, und der
## Zug beschleunigt wie ein einzelner Wagen, weil sich Masse und Zugkraft gleichermaßen verdoppeln.
func _coupled_train(folder: String, pair: String, single: String) -> void:
	var load_profile := func(name: String) -> Dictionary: return JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(name).path_join("vehicle.json")))
	var both: Dictionary = load_profile.call(pair)
	var one: Dictionary = load_profile.call(single)
	var systems := _open(FIELD)
	var path := Path.new(systems.track, TvTrackPosition.new(systems.track.segment_index(&"sg-s-1"), 60.0, true))
	var joints := Articulation.new(both, systems.track)
	var sides := systems.signals.switch_sides()
	path.reach_rear(-both.length_m.value, sides)
	var at: int = both.bodies.size() / 2
	var bend := 0.0
	var front := 0.0
	while front < 1200.0 and path.reach_front(front, sides):
		bend = maxf(bend, _angle(joints.solve(path, front), at - 1, at))
		front += 0.5
	_check(bend > 5.0 and bend < 45.0, "%s: größter Knick an der Kupplung %.1f Grad" % [pair, bend])
	var speeds := []
	for profile: Dictionary in [one, both]:
		var d := Dynamics.new(profile, 600.0)
		d.start_rolling(1.0)
		var command := TvDriveCommand.new()
		command.drive = 1.0
		command.reverser = 1
		var flat := PackedFloat64Array()
		flat.resize(profile.bogies.size())
		for i in 60 * 15:
			d.step(command, flat, flat, TICK)
		speeds.append(d.speed * 3.6)
	_check(speeds[0] > 20.0 and absf(speeds[0] - speeds[1]) < 1.5, "%s: nach 15 s %.1f km/h, der Wagen allein %.1f km/h" % [pair, speeds[1], speeds[0]])


## Alle Wagen aus vehicles-src: durch das Testfeld geschoben, Gelenke geschlossen, Bremswege wie bei den übrigen Fahrzeugen.
func _work_cars() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../vehicles-src")
	var sides := {}
	var seen := 0
	for name in DirAccess.get_directories_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
		if not FileAccess.file_exists(folder.path_join(name).path_join("vehicle.json")):
			continue
		var profile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(name).path_join("vehicle.json")))
		seen += 1
		var systems := _open(FIELD)
		sides = systems.signals.switch_sides()
		var path := Path.new(systems.track, TvTrackPosition.new(systems.track.segment_index(&"sg-s-1"), 60.0, true))
		var joints := Articulation.new(profile, systems.track)
		var state := TvVehicleState.new()
		var worst := 0.0
		var front := 0.0
		_check(path.reach_rear(-profile.length_m.value, sides), "%s passt auf das Startgleis" % name)
		while front < 1200.0 and path.reach_front(front, sides):
			state.frames = joints.solve(path, front)
			var pivots := joints.pivots(front)
			state.bogies.resize(pivots.size() * 2)
			for i in pivots.size():
				path.locate(pivots[i], state.bogies, i * 2)
			worst = maxf(worst, _pose_error(profile, systems.track, state))
			front += 0.5
		_check(front > 900.0 and worst < 1e-6, "%s: %.0f m durch das Testfeld, Gelenke auf %s m geschlossen" % [name, front, String.num_scientific(worst)])
		for kmh: int in EMERGENCY_M:
			if kmh <= profile.max_speed_kmh.value:
				var way := _stop_distance(profile, kmh, &"dry")
				_check(way <= EMERGENCY_M[kmh], "%s: Gefahrbremsung aus %d km/h: %.1f m, erlaubt %.0f m" % [name, kmh, way, EMERGENCY_M[kmh]])
	_coupled_train(folder, "combino-advanced3-doppel-erfurt", "combino-advanced3-erfurt")
	_coupled_train(folder, "combino-classic-doppel-erfurt", "combino-classic-erfurt")
	print("%d Wagen geprüft" % seen)


# --- Fahrdynamik ----------------------------------------------------------------

func _profile() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(CITY + "/vehicles/vh-skoda-48t.json"))


func _stop_distance(profile: Dictionary, kmh: float, rail: StringName, service := false) -> float:
	var d := Dynamics.new(profile, 600.0)
	d.rail = rail
	d.start_rolling(kmh / 3.6)
	var command := TvDriveCommand.new()
	command.emergency_brake = not service
	command.brake = 1.0 if service else 0.0
	var flat := PackedFloat64Array()
	flat.resize(profile.bogies.size())
	var way := 0.0
	for i in 60 * 200:
		way += d.step(command, flat, flat, TICK)
		if d.speed == 0.0:
			return way
	return INF


func _field_profile() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIELD + "/vehicles/vh-testbahn.json"))


## Weiche: Jeder Radsatz schlägt einmal an der Zunge und einmal am Herzstück. Das Ruckeln ist kurz und wächst mit dem Tempo.
func _turnout(profile: Dictionary) -> void:
	var count: int = profile.bogies.size()
	var none := PackedFloat64Array()
	none.resize(count)
	var moved := []
	for speed: float in [3.0, 8.0]:
		var ride := Ride.new(profile)
		var smooth := Ride.new(profile)
		var most := Vector2.ZERO
		var after := 0.0
		for i in int(90.0 / speed / TICK):
			var at := PackedFloat64Array()
			for bogie: Dictionary in profile.bogies:
				var front: float = i * speed * TICK - bogie.offset_m.value
				at.append_array([0.0 if front < 10.0 else 1.0, front if front < 10.0 else front - 10.0])
			ride.step(speed, 0.0, at, none, none, TICK, {Vector2i(0, 1): 1}, {1: [12.0]})
			smooth.step(speed, 0.0, at, none, none, TICK)
			var apart := Vector2(absf(ride.sway[0] - smooth.sway[0]), absf(ride.sway[2] - smooth.sway[2]))
			most = most.max(apart)
			after = apart.length()
		_check(ride.knocks == count * 4, "%.0f km/h: %d Schläge, zwei Radsätze je Fahrwerk an Zunge und Herzstück" % [speed * 3.6, ride.knocks])
		_check(smooth.knocks == 0 and after < 0.0004, "%.0f km/h: Danach beruhigt sich der Aufbau (%.2f mm)" % [speed * 3.6, after * 1000.0])
		moved.append(most * 1000.0)
	_check(moved[1].x > 2.0 and moved[1].x < 12.0 and moved[1].y > 1.0 and moved[1].y < 15.0, "Bei 29 km/h ruckelt die Weiche um %.1f mm senkrecht und %.1f mm seitlich" % [moved[1].x, moved[1].y])
	_check(moved[0].x < moved[1].x and moved[0].y < moved[1].y, "Bei 11 km/h ist es weniger: %.1f und %.1f mm" % [moved[0].x, moved[0].y])


## Federung: Endlagen gegen die Handrechnung, Gelenke geschlossen, Ruhe im Stand.
func _suspension() -> void:
	var profile := _field_profile()
	var count: int = profile.bogies.size()
	var bodies: int = profile.bodies.size()
	var none := PackedFloat64Array()
	none.resize(count)
	var at := PackedFloat64Array()
	at.resize(count * 2)
	var still := Ride.new(profile)
	for i in 600:
		still.step(0.0, 0.0, at, none, none, TICK)
	_check(Array(still.sway).all(func(v: float) -> bool: return absf(v) < 1e-9), "Im Stand bewegt sich der Aufbau nicht")
	# Linksbogen, Radius 100 m, 10 m/s: 1 m/s² nach rechts.
	var bend := none.duplicate()
	bend.fill(0.01)
	var ride := Ride.new(profile)
	for i in 1200:
		ride.step(10.0, 0.0, at, bend, none, TICK)
	var lean := rad_to_deg(Ride.SOFTNESS * 1.0 / Ride.GRAVITY)
	_check(absf(ride.lateral_mps2 - 1.0) < 1e-9 and absf(ride.sway[4] - lean) < 0.01, "Im Linksbogen wankt der Aufbau %.2f Grad nach rechts, gerechnet %.2f" % [ride.sway[4], lean])
	# Richtig überhöht hebt sich die Querkraft auf.
	var canted := none.duplicate()
	canted.fill(-rad_to_deg(asin(1.0 / Ride.GRAVITY)))
	var level := Ride.new(profile)
	for i in 1200:
		level.step(10.0, 0.0, at, bend, canted, TICK)
	_check(absf(level.lateral_mps2) < 1e-9 and absf(level.sway[4]) < 1e-6, "Passende Überhöhung hebt die Querkraft auf")
	var braking := Ride.new(profile)
	for i in 1200:
		braking.step(10.0, -1.2, at, none, none, TICK)
	var last: int = (bodies - 1) * TvVehicleState.SWAY_STRIDE
	_turnout(profile)
	_check(braking.sway[0] < 0.0 and braking.sway[last + 1] > 0.0, "Beim Bremsen taucht die Front ein (%.1f mm) und das Heck steigt" % (braking.sway[0] * 1000.0))
	for i in bodies - 1:
		var k := i * TvVehicleState.SWAY_STRIDE
		_check(absf(braking.sway[k + 1] - braking.sway[k + 5]) < 1e-12, "Am Gelenk %d bleiben die Kästen auf einer Höhe" % (i + 1))


## Entgleisen im Bogen: Grenze gegen die Handrechnung am Kippmoment, darunter bleibt alles auf dem Gleis.
func _too_fast() -> void:
	var profile := _field_profile()
	var base: float = profile.gauge_mm.value / 1000.0 + Ride.RAIL_HEAD_M
	var radius := 25.0
	var edge := sqrt(Ride.GRAVITY * base / 2.0 / Ride.CENTRE_M * radius)
	_measured["kippgrenze_r25_kmh"] = edge * 3.6
	var none := PackedFloat64Array()
	none.resize(profile.bogies.size())
	var at := PackedFloat64Array()
	at.resize(profile.bogies.size() * 2)
	var bend := none.duplicate()
	bend.fill(1.0 / radius)
	for pair: Array in [[0.97, false], [1.03, true]]:
		var ride := Ride.new(profile)
		for i in 120:
			ride.step(edge * pair[0], 0.0, at, bend, none, TICK)
		_check(ride.derailed == pair[1], "Radius 25 m, %.0f km/h: %s" % [edge * pair[0] * 3.6, "entgleist" if pair[1] else "bleibt im Gleis"])
	_check(0.65 * Ride.CENTRE_M / (Ride.GRAVITY * base / 2.0) < 0.25, "Bei zulässiger Geschwindigkeit bleibt mehr als drei Viertel Sicherheit")
	# Entgleist rutscht das Fahrzeug aus und fährt nicht mehr an.
	var d := Dynamics.new(profile, 600.0)
	d.start_rolling(10.0)
	d.derailed = true
	var go := TvDriveCommand.new()
	go.drive = 1.0
	var way := 0.0
	for i in 600:
		way += d.step(go, none, none, TICK)
	_check(d.speed == 0.0 and way > 8.0 and way < 100.0 / 2.0 / (Dynamics.DERAILED_FRICTION * Dynamics.GRAVITY) * 1.4, "Entgleist rutscht das Fahrzeug %.1f m und bleibt stehen" % way)
	_check(Dynamics.new(profile, 600.0).derailed == false and d.save().derailed, "Der Spielstand merkt sich das Entgleisen")


## Aufprall: Impulserhaltung, kein Durchfahren, Fahrt gegen ein stehendes und gegen ein entgegenkommendes Fahrzeug, Gleisende.
func _collisions() -> void:
	for pair: Array in [["auf ein stehendes", 5.0, 0.0, true], ["auf ein langsameres", 5.0, 2.0, true], ["gegen ein entgegenkommendes", 3.0, 2.0, false]]:
		var systems := _open(FIELD)
		var vehicles: Object = systems.vehicles
		var length: float = _field_profile().length_m.value
		var line: int = systems.track.segment_index(&"sg-s-1")
		var none: Dictionary[StringName, StringName] = systems.signals.switch_sides()
		var rear := TvTrackPosition.new(line, length + 5.0, true)
		var ahead: TvTrackPosition = systems.track.advance(rear, length + 10.0 if pair[3] else 10.0, none)
		if not pair[3]:
			ahead = TvTrackPosition.new(ahead.segment, ahead.offset_m, false)
		var a: int = vehicles.spawn(&"vh-testbahn", &"k1", rear)
		var b: int = vehicles.spawn(&"vh-testbahn", &"k2", ahead)
		_check(a >= 0 and b >= 0, "Beide Bahnen stehen im Gleis")
		if a < 0 or b < 0:
			continue
		for item: Array in [[a, pair[1]], [b, pair[2]]]:
			if item[1] > 0.0:
				vehicles._cars[item[0]].dynamics.start_rolling(item[1])
		var hit := 0.0
		var lost := 0.0
		var worst := 0.0
		var side := 1.0 if pair[3] else -1.0
		var momentum := func() -> float:
			var first: Object = vehicles._cars[a].dynamics
			var second: Object = vehicles._cars[b].dynamics
			return first.mass_kg * first.speed + side * second.mass_kg * second.speed
		for i in 60 * 6:
			# Impuls vor und nach dem Aufprall allein, ohne Fahrwiderstand.
			for car: Object in vehicles._cars.values():
				car.impact = 0.0
				vehicles._move(car, TICK)
				vehicles._settle(car)
			var before: float = momentum.call()
			vehicles._impacts()
			if vehicles._cars[a].impact > hit:
				hit = vehicles._cars[a].impact
				lost = absf(momentum.call() - before) / absf(before)
			var front: TvTrackPosition = vehicles.state(a).front
			var occupied: PackedFloat64Array = vehicles.state(b).occupied
			for k in range(0, occupied.size(), 3):
				if int(occupied[k]) == front.segment and front.offset_m > occupied[k + 1] and front.offset_m < occupied[k + 2]:
					worst = maxf(worst, minf(front.offset_m - occupied[k + 1], occupied[k + 2] - front.offset_m))
		var closing: float = pair[1] - side * pair[2]
		_check(hit > closing * 0.8 and hit <= closing + 0.01, "Aufprall %s Fahrzeug mit %.1f m/s" % [pair[0], hit])
		_check(lost < 1e-9, "Der Impuls bleibt beim Aufprall erhalten (%s)" % String.num_scientific(lost))
		_check(worst < 0.05, "Die Bahnen fahren nicht ineinander (%.3f m)" % worst)
	# Zu schnell aufs Gleisende.
	var systems := _open(FIELD)
	var depot: int = systems.track.segment_index(&"sg-depot")
	var spot := TvTrackPosition.new(depot, systems.track.segment_length_m(depot) - 4.0, true)
	var handle: int = systems.vehicles.spawn(&"vh-testbahn", &"k1", spot)
	_check(handle >= 0, "Bahn steht vor dem Gleisende")
	if handle >= 0:
		systems.vehicles._cars[handle].dynamics.start_rolling(3.0)
		var impact := 0.0
		for i in 120:
			systems.vehicles.tick(TICK)
			impact = maxf(impact, systems.vehicles.state(handle).impact_mps)
		_check(impact > 2.5 and systems.vehicles.state(handle).speed_mps == 0.0 and not systems.vehicles.state(handle).derailed, "Am Gleisende prallt sie mit %.1f m/s auf und steht" % impact)


func _without(profile: Dictionary, kind: String) -> Dictionary:
	var other := profile.duplicate(true)
	for brake: Dictionary in other.brakes:
		if brake.kind == kind:
			brake.effort.points = brake.effort.points.map(func(p: Array) -> Array: return [p[0], 0.0])
	return other


func _dynamics() -> void:
	if not FileAccess.file_exists(CITY + "/vehicles/vh-skoda-48t.json"):
		return
	var profile := _profile()
	for kmh: int in EMERGENCY_M:
		var way := _stop_distance(profile, kmh, &"dry")
		_measured["gefahrbremsweg_%d_m" % kmh] = way
		_check(way <= EMERGENCY_M[kmh], "Gefahrbremsung aus %d km/h: %.1f m, erlaubt %.0f m" % [kmh, way, EMERGENCY_M[kmh]])
	for kind: String in ["electrodynamic", "friction", "magnetic_track"]:
		var other := _without(profile, kind)
		for kmh: int in ONE_FAILED_M:
			var way := _stop_distance(other, kmh, &"dry")
			_check(way <= ONE_FAILED_M[kmh], "Ohne %s aus %d km/h: %.1f m, erlaubt %.0f m" % [kind, kmh, way, ONE_FAILED_M[kmh]])
	var ways := [&"dry", &"rain", &"snow"].map(func(r: StringName) -> float: return _stop_distance(profile, 50.0, r, true))
	_measured["betriebsbremsweg_50"] = ways
	_check(ways[0] <= ways[1] + 0.01 and ways[1] < ways[2], "Betriebsbremsweg wächst mit schlechter Haftung: %s" % [ways])
	var emergency := [&"dry", &"rain", &"snow"].map(func(r: StringName) -> float: return _stop_distance(profile, 50.0, r))
	_measured["gefahrbremsweg_50_wetter"] = emergency
	_check(emergency[0] < emergency[1] and emergency[1] < emergency[2], "Gefahrbremsweg wächst mit Regen und Schnee: %s" % [emergency])

	var d := Dynamics.new(profile, 600.0)
	var command := TvDriveCommand.new()
	var flat := PackedFloat64Array([0.0, 0.0, 0.0])
	command.drive = 1.0
	var time := 0.0
	var marks := {}
	var jerk := 0.0
	var before := 0.0
	while time < 90.0:
		d.step(command, flat, flat, TICK)
		time += TICK
		if d.speed > 0.5:      # davor überlagert sich das Lösen der Haltestellenbremse
			jerk = maxf(jerk, (d.acceleration - before) / TICK)
		before = d.acceleration
		for kmh: float in [20.0, 40.0, 60.0]:
			if not marks.has(kmh) and d.speed * 3.6 >= kmh:
				marks[kmh] = time
	_measured["beschleunigung_s"] = marks
	_measured["endgeschwindigkeit_kmh"] = d.speed * 3.6
	_check(d.speed * 3.6 <= 80.0 and d.speed * 3.6 > 75.0, "Die Höchstgeschwindigkeit begrenzt der Umrichter (%.1f km/h)" % (d.speed * 3.6))
	_check(marks.has(60.0) and jerk <= 1.2 * 1.05, "Ruck bleibt unter 1,2 m/s³ (%.2f)" % jerk)
	_check(d.line_voltage < 600.0 and d.line_current > 0.0, "Beim Fahren fließt Strom und die Spannung sinkt")
	command.drive = 0.0
	var rolled := d.speed
	for i in 600:
		d.step(command, flat, flat, TICK)
	_check(d.speed < rolled and d.speed > rolled - 1.5, "Ausrollen: Der Laufwiderstand bremst sanft")
	_measured["ausrollen_10_s_mps"] = [rolled, d.speed]
	var bend := PackedFloat64Array([0.04, 0.04, 0.04])
	var straight := Dynamics.new(profile, 600.0)
	var curve := Dynamics.new(profile, 600.0)
	for item: Dynamics in [straight, curve]:
		item.start_rolling(5.0)
		for i in 300:
			item.step(command, flat, bend if item == curve else flat, TICK)
	_check(curve.speed < straight.speed - 0.3, "Im 25-m-Bogen bremst der Bogenwiderstand")
	_measured["bogen_25_m_mps"] = [straight.speed, curve.speed]
	command.brake = 0.5
	d.step(command, flat, flat, TICK)
	for i in 60:
		d.step(command, flat, flat, TICK)
	_check(d.electric > 10000.0 and d.line_current < 0.0, "Die elektrische Bremse speist zurück")
	_interlocks(profile)
	_slip(profile)


func _interlocks(profile: Dictionary) -> void:
	var d := Dynamics.new(profile, 600.0)
	var command := TvDriveCommand.new()
	var flat := PackedFloat64Array([0.0, 0.0, 0.0])
	var run := func(seconds: float) -> void:
		for i in roundi(seconds / TICK):
			d.step(command, flat, flat, TICK)
	command.doors_release = true
	run.call(0.2)
	command.doors_release = false
	run.call(2.0)
	_check(d.door_opening == 1.0 and d.stop_brake, "Türen öffnen im Stand, die Haltestellenbremse hält")
	command.drive = 1.0
	run.call(3.0)
	_check(d.speed == 0.0, "Mit offenen Türen fährt das Fahrzeug nicht an")
	command.drive = 0.0
	command.doors_close = true
	run.call(4.0)
	command.doors_close = false
	_check(d.door_opening == 0.0 and d.doors_locked(), "Türen schließen nach dem Warnton")
	command.drive = 0.6
	run.call(4.0)
	_check(d.speed > 1.0 and not d.stop_brake, "Danach löst die Haltestellenbremse und das Fahrzeug fährt")
	command.doors_release = true
	run.call(0.2)
	command.doors_release = false
	_check(not d.doors_released, "Während der Fahrt lassen sich Türen nicht freigeben")
	command.reverser = -1
	run.call(1.0)
	_check(d.reverser == 1 and d.traction <= 1.0, "Der Richtungswähler wirkt erst im Stand, die Zugkraft fällt weg")
	command.reverser = 1
	command.drive = 0.0
	command.parking_brake = true
	run.call(20.0)
	_check(d.speed == 0.0 and d.parking > 40000.0, "Die Federspeicherbremse bringt das Fahrzeug zum Stehen und hält es")
	command.drive = 1.0
	run.call(3.0)
	_check(d.speed == 0.0, "Mit eingelegter Feststellbremse gibt es keine Zugkraft")
	command.parking_brake = false
	command.reverser = -1
	run.call(6.0)
	_check(d.speed < -1.0, "Rückwärts fahren geht nach dem Umstellen im Stand")
	command.emergency_brake = true
	run.call(0.1)
	command.emergency_brake = false
	command.drive = 0.0
	run.call(5.0)
	_check(d.speed == 0.0, "Eine Gefahrbremsung läuft bis zum Stillstand durch")
	command.reverser = 0
	run.call(3.0)
	_check(d.parking > 40000.0, "Ohne Fahrtrichtung legt sich der Federspeicher ein")


func _slip(profile: Dictionary) -> void:
	var flat := PackedFloat64Array([0.0, 0.0, 0.0])
	var command := TvDriveCommand.new()
	command.drive = 1.0
	var out := {}
	for rail: StringName in [&"dry", &"snow"]:
		var d := Dynamics.new(profile, 600.0)
		d.rail = rail
		var slipped := 0
		for i in 600:
			d.step(command, flat, flat, TICK)
			slipped += int(d.slipping)
		out[rail] = [d.speed, slipped]
	_check(out[&"dry"][1] == 0, "Auf trockener Schiene schleudert volles Anfahren nicht")
	_check(out[&"snow"][1] > 10 and out[&"snow"][0] < out[&"dry"][0], "Auf Schnee drehen die Räder durch und das Fahrzeug bleibt langsamer")
	var sanded := Dynamics.new(profile, 600.0)
	sanded.rail = &"snow"
	command.sanding = true
	for i in 600:
		sanded.step(command, flat, flat, TICK)
	_check(sanded.speed > out[&"snow"][0], "Sand hilft beim Anfahren auf Schnee")
	_measured["anfahren_10_s_mps"] = {"trocken": out[&"dry"][0], "schnee": out[&"snow"][0], "schnee_mit_sand": sanded.speed}


func _hill() -> void:
	if not FileAccess.file_exists(CITY + "/vehicles/vh-skoda-48t.json"):
		return
	var profile := _profile()
	var up := PackedFloat64Array([0.06, 0.06, 0.06])
	var flat := PackedFloat64Array([0.0, 0.0, 0.0])
	var d := Dynamics.new(profile, 600.0)
	d.set_load(1.0)
	var command := TvDriveCommand.new()
	for i in 600:
		d.step(command, up, flat, TICK)
	_check(d.speed == 0.0 and d.travelled == 0.0, "Voll beladen hält die Haltestellenbremse auf 60 Promille")
	command.drive = 1.0
	var lowest := 0.0
	for i in 600:
		d.step(command, up, flat, TICK)
		lowest = minf(lowest, d.travelled)
	_check(lowest > -0.02 and d.speed > 1.0, "Anfahren am Berg ohne Zurückrollen (%.3f m)" % lowest)
	_measured["anfahren_60_promille_mps"] = d.speed
	var down := PackedFloat64Array([-0.06, -0.06, -0.06])
	var free := Dynamics.new(profile, 600.0)
	free.start_rolling(3.0)
	command.drive = 0.0
	for i in 300:
		free.step(command, down, flat, TICK)
	_measured["gefaelle_60_promille_mps"] = free.speed
	_check(free.speed > 5.0, "Im Gefälle nimmt das Fahrzeug ungebremst Fahrt auf")
	command.parking_brake = true
	for i in 1800:
		free.step(command, down, flat, TICK)
	_check(free.speed == 0.0, "Die Feststellbremse hält auch auf 60 Promille")


# --- Fahrt auf dem echten Ring ----------------------------------------------------

func _ring(course: StringName) -> void:
	var systems := _open(CITY)
	var profile := _profile()
	_check(systems.simulation.start("2026-12-25", 36000) == OK, "Freie Fahrten stehen bereit")
	var calls := []
	systems.simulation.message.connect(func(kind: StringName, data: Dictionary) -> void:
		if kind in [&"stop_arrival", &"stop_departure", &"stop_missed", &"track_end", &"switch_damaged"]:
			calls.append([kind, data.get("name", ""), data.get("offset_m", 0.0)]))
	systems.simulation.set_auto_switches(true)
	var handle := systems.simulation.take_control(course, &"vh-skoda-48t")
	_check(handle >= 0, "%s: Fahrzeug steht am ersten Halt" % course)
	var command := TvDriveCommand.new()
	systems.simulation.player_command(command)
	var driver := Autopilot.new()
	var worst := 0.0
	var swing := [0.0, 0.0, 0.0]
	var bend := [0.0, 0.0]
	var over := 0.0
	var lateral := 0.0
	var lift := 0.0
	var sway := [0.0, 0.0]
	var saved := {}
	var i := 0
	while i < 60 * 1200 and calls.filter(func(c: Array) -> bool: return c[0] == &"stop_arrival").size() < 9:
		systems.simulation.tick()
		var now := systems.vehicles.state(handle)
		var picture := systems.simulation.snapshot()
		driver.drive(command, now, picture.guidance)
		lateral = maxf(lateral, absf(now.lateral_mps2))
		lift = maxf(lift, now.unloading)
		sway = [maxf(sway[0], absf(now.sway[4])), maxf(sway[1], absf(now.sway[0]))]
		if i % 15 == 0:
			worst = maxf(worst, _pose_error(profile, systems.track, now))
			for k in 3:
				swing[k] = maxf(swing[k], _angle(now.frames, k, 3 + k))
			for k in 2:
				bend[k] = maxf(bend[k], _angle(now.frames, k, k + 1))
			over = maxf(over, now.speed_mps * 3.6 - picture.guidance.limit_kmh)
		if i == 60 * 100:
			saved = JSON.parse_string(JSON.stringify(systems.simulation.save_state()))
		i += 1
	var arrivals := calls.filter(func(c: Array) -> bool: return c[0] == &"stop_arrival")
	_check(arrivals.size() == 9 and arrivals[0][1] == "Hauptbahnhof" and arrivals[-1][1] == "Hauptbahnhof", "%s: alle 9 Halte in %d s" % [course, i / 60.0])
	_check(calls.filter(func(c: Array) -> bool: return c[0] in [&"stop_missed", &"track_end", &"switch_damaged"]).is_empty(), "%s: kein Halt verpasst" % course)
	_check(worst < 1e-6, "%s: Gelenke und Achsen auf %s m genau" % [course, String.num_scientific(worst)])
	_check(over < 2.0, "%s: zulässige Geschwindigkeit eingehalten (%.1f km/h darüber)" % [course, over])
	_check(lift < 0.4 and not systems.vehicles.state(handle).derailed, "%s: bei zulässiger Fahrt höchstens %.2f m/s² quer, %.0f %% der Kippgrenze" % [course, lateral, lift * 100.0])
	var knocks := systems.vehicles.state(handle).knocks
	_check(knocks > 0 and knocks % (profile.bogies.size() * 2) == 0, "%s: %d Schläge an Weichen und Kreuzungen, jeder Radsatz an jeder Stelle einmal" % [course, knocks])
	_measured["%s/weichenschlaege" % course] = knocks
	_check(sway[0] > 0.2 and sway[0] < 5.0 and sway[1] < 0.03, "%s: Aufbau wankt höchstens %.1f Grad und federt %.0f mm" % [course, sway[0], sway[1] * 1000.0])
	_measured[String(course)] = {"dauer_s": i / 60.0, "quer_mps2": lateral, "kippgrenze_anteil": lift, "wanken_grad": sway[0], "federn_mm": sway[1] * 1000.0, "gelenkfehler_m": worst, "ausdrehwinkel_grad": swing, "gelenkwinkel_grad": bend, "halte": arrivals.map(func(c: Array) -> Array: return [c[1], c[2]])}
	# Spielstand: Zwei Fahrten aus demselben Stand mit denselben Befehlen bleiben gleich.
	var a := _open(CITY)
	var b := _open(CITY)
	for one: TvComposition in [a, b]:
		_check(one.simulation.load_state(saved) == OK, "Spielstand lädt")
	var same := TvDriveCommand.new()
	same.drive = 0.5
	for one: TvComposition in [a, b]:
		one.simulation.player_command(same)
		for k in 600:
			one.simulation.tick()
	var x := a.simulation.snapshot().vehicles[0]
	var y := b.simulation.snapshot().vehicles[0]
	_check(x.frames == y.frames and x.speed_mps == y.speed_mps and x.speed_mps > 0.5, "Geladene Spielstände laufen gleich weiter")


## Einfacher Regler für die Tests: hält Tempo, bremst zum Halteplatz, bedient die Türen.
class Autopilot:
	var phase := "stand"
	var wait := 0.0

	func drive(command: TvDriveCommand, now: TvVehicleState, view: TvGuidance) -> void:
		command.doors_release = false
		command.doors_close = false
		match phase:
			"stand":
				command.drive = 0.0
				command.brake = 0.5
				wait += TICK
				command.doors_release = wait > 0.5 and wait < 1.0
				command.doors_close = wait > 4.0
				if wait > 8.0 and not now.doors_open:
					phase = "leave"
			"leave":
				command.brake = 0.0
				command.drive = 0.7
				if now.speed_mps > 2.0:
					phase = "run"
			"run":
				var allowed := view.limit_kmh / 3.6
				if view.next_limit_kmh > 0.0:
					allowed = minf(allowed, sqrt((view.next_limit_kmh / 3.6) ** 2 + 1.6 * maxf(view.next_limit_m - 3.0, 0.0)))
				if view.stop_name != "":
					allowed = minf(allowed, sqrt(1.4 * maxf(view.stop_m, 0.0)))
				if view.hold_m >= 0.0:
					allowed = minf(allowed, sqrt(1.4 * maxf(view.hold_m - 2.0, 0.0)))
				var gap := allowed - 0.3 - now.speed_mps
				command.drive = clampf(gap * 0.8, 0.0, 1.0)
				command.brake = clampf(-gap * 0.9, 0.0, 1.0)
				if view.at_stop:
					phase = "stand"
					wait = 0.0


# --- Bedienung mit zwei Fingern -------------------------------------------------

func _touch() -> void:
	root.size = Vector2i(1280, 720)
	var cab: TvCab = load("res://systems/vehicles/cab_view.gd").new()
	var profile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../vehicles-src/skoda-48t/cab.json" if FileAccess.file_exists("res://../vehicles-src/skoda-48t/cab.json") else CITY + "/cabs/cb-skoda-48t-a.json"))
	var vehicle: Dictionary = _profile() if FileAccess.file_exists(CITY + "/vehicles/vh-skoda-48t.json") else JSON.parse_string(FileAccess.get_file_as_string(FIELD + "/vehicles/vh-testbahn.json"))
	cab.build(profile, vehicle, "res://gibt-es-nicht/")
	root.add_child(cab)
	var told: Array[TvDriveCommand] = []
	cab.command_changed.connect(func(command: TvDriveCommand) -> void: told.append(command))
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(960, 720), Vector2i(1024, 600)]:
		root.size = size
		root.content_scale_size = Vector2i.ZERO
		for left: bool in [false, true]:
			for wanted: float in [0.7, 1.0, 1.6]:
				cab.set_layout(wanted, left)
				await process_frame
				await process_frame
				_overlaps(cab, size, left)
	root.size = Vector2i(1280, 720)
	cab.set_layout(1.0, false)
	await process_frame
	await process_frame
	var lever: Control = _find(cab, "fahrbremshebel")
	var bell: Control = _find(cab, "glocke")
	var a := lever.get_global_rect().get_center()
	var b := bell.get_global_rect().get_center()
	_finger(0, a, true)
	_drag(0, a, a - Vector2(0, 90))
	_finger(1, b, true)
	await process_frame
	_check(not told.is_empty(), "Der Fahrerstand meldet Befehle")
	var got := told[-1]
	_check(got.drive > 0.3 and got.bell, "Hebel und Klingel gleichzeitig mit zwei Fingern (%.2f)" % got.drive)
	_drag(0, a - Vector2(0, 90), a + Vector2(0, 120))
	await process_frame
	_check(got.brake > 0.4 and got.drive == 0.0 and got.bell, "Hebel nach unten bremst, die Klingel bleibt gedrückt")
	_finger(1, b, false)
	await create_timer(0.3).timeout
	_check(not got.bell and got.brake > 0.4, "Klingel loslassen lässt den Hebel stehen")
	# Antippen kürzer als ein Bild: Der Druck muss trotzdem ankommen.
	var open: Control = _find(cab, "tueren-frei")
	_finger(1, open.get_global_rect().get_center(), true)
	_finger(1, open.get_global_rect().get_center(), false)
	_check(got.doors_release, "Sehr kurzes Antippen geht nicht verloren")
	await create_timer(0.3).timeout
	_check(not got.doors_release, "Danach ist der Taster wieder frei")
	_finger(0, a + Vector2(0, 120), false)
	await process_frame
	_check(got.brake > 0.4, "Der Hebel bleibt stehen, wo er losgelassen wird")
	var stop: Control = _find(cab, "gefahrbremse")
	_finger(2, stop.get_global_rect().get_center(), true)
	_finger(2, stop.get_global_rect().get_center(), false)
	await process_frame
	_check(got.emergency_brake, "Gefahrbremse rastet ein")
	for pair: Array in [[KEY_W, true], [KEY_SPACE, true]]:
		var key := InputEventKey.new()
		key.physical_keycode = pair[0]
		key.pressed = pair[1]
		root.push_input(key)
	await process_frame
	_check(got.bell, "Die Leertaste klingelt")
	cab.queue_free()


func _finger(index: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	root.push_input(event, true)


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	for i in range(1, 9):
		var event := InputEventScreenDrag.new()
		event.index = index
		event.position = from.lerp(to, i / 8.0)
		event.relative = (to - from) / 8.0
		root.push_input(event, true)


func _find(cab: Node, id: String) -> Control:
	return cab.find_child(id, true, false) as Control


## Keine Bedienfläche darf eine andere überdecken oder aus dem Bild ragen.
func _overlaps(cab: Node, size: Vector2i, left: bool) -> void:
	var shown: Array[Control] = []
	for child in _find(cab, "glocke").get_parent().get_children():
		if child is Control and (child.visible or child.has_signal("side_requested")):
			shown.append(child)
	var screen := Rect2(Vector2.ZERO, _find(cab, "glocke").get_parent().size)
	for i in shown.size():
		var one := shown[i].get_global_rect()
		_check(screen.grow(0.5).encloses(one), "%s: %s liegt im Bild (%s in %s)" % [size, shown[i].name, one, screen])
		for k in range(i + 1, shown.size()):
			_check(not one.grow(-0.5).intersects(shown[k].get_global_rect()), "%s, Hebel %s: %s und %s überdecken sich nicht" % [size, "links" if left else "rechts", shown[i].name, shown[k].name])
