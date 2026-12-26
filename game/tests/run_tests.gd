extends SceneTree
## Prüft Schnittstellen, Takt und Paketsicherheit in der echten Engine.
##
## godot --headless --path game --script res://tests/run_tests.gd -- <Paketordner> <public.pem>

static var apis: Dictionary[StringName, GDScript] = {
	&"rendering": TvRenderApi, &"vehicles": TvVehicleApi, &"track": TvTrackApi, &"signals": TvSignalApi,
	&"timetable": TvTimetableApi, &"simulation": TvSimulationApi, &"map": TvMapApi, &"packages": TvPackageApi,
}

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_contracts()
	_cab_functions()
	_faults()
	_loop()
	_versions()
	_kernel()
	_database()
	var args := OS.get_cmdline_user_args()
	if args.size() == 2:
		_package(args[0], args[1])
	print("%d Prüfungen, %d Fehler" % [_checks, _failures])
	quit(1 if _failures else 0)


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FEHLER  ", text)


func _contracts() -> void:
	for system in apis:
		_check(apis[system].is_abstract(), "%s: Schnittstelle ist abstrakt" % system)
		var implementation := TvComposition.IMPLEMENTATIONS[system]
		_check(implementation.can_instantiate(), "%s: Umsetzung erfüllt alle Methoden" % system)
		var parent := implementation.get_base_script()
		while parent != null and parent != apis[system]:
			parent = parent.get_base_script()
		_check(parent == apis[system], "%s: Umsetzung erbt von der Schnittstelle" % system)
		_check((load("res://systems/%s/%s_stub.gd" % [system, system]) as GDScript).can_instantiate(), "%s: Platzhalter erfüllt alle Methoden" % system)


func _cab_functions() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../contracts/catalogs/cab-functions.json")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var command := TvDriveCommand.new()
	for function: Dictionary in catalog.functions:
		_check(command.apply(function.id, 1.0), "Funktion %s kommt im Befehl an" % function.id)
	command.apply(&"drive-brake", -0.5)
	_check(command.drive == 0.0 and command.brake == 0.5, "Bremsseite des Fahrhebels löst Zugkraft auf")
	_check(not command.apply(&"gibt-es-nicht", 1.0), "Unbekannte Funktion wird abgelehnt")


func _faults() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../contracts/catalogs/faults.json")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(catalog.faults.size() == TvFault.CATALOG.size(), "TvFault kennt genau die Störungen des Katalogs")
	for entry: Dictionary in catalog.faults:
		var here: Dictionary = TvFault.CATALOG.get(StringName(entry.id), {})
		_check(not here.is_empty() and ["label", "place", "sign", "effect", "bypass", "unfit"].all(func(key: String) -> bool: return str(here[key]) == str(entry[key])), "Störung %s steht gleich in Katalog und Spiel" % entry.id)


## Der Takt mit lauter Platzhaltern. Die fertigen Systeme prüft drive_tests.gd.
func _loop() -> void:
	var stubs := {}
	for system in apis:
		stubs[system] = load("res://systems/%s/%s_stub.gd" % [system, system])
	var systems := TvComposition.new(stubs)
	var root_node := Node3D.new()
	_check(systems.open(TvCityPackage.new(), root_node) == OK, "Alle Systeme starten mit Platzhaltern")
	systems.simulation.start("2026-06-01", 18000)
	var before := systems.simulation.snapshot()
	for i in 600:
		systems.simulation.tick()
	var after := systems.simulation.snapshot()
	_check(after.tick == 600 and is_equal_approx(after.service_second, 18010.0), "600 Ticks sind 10 Sekunden")
	# 10 s mit 1 m/s² aus dem Stand: 50 m
	_check(absf(after.vehicles[0].front.offset_m - 50.0) < 0.1, "Platzhalter fährt 50 m in 10 s")
	_check(before.vehicles[0].front.offset_m == 0.0, "Alter Snapshot bleibt unverändert")
	_check(after.vehicles[0].occupied.size() == 3 and is_equal_approx(after.vehicles[0].occupied[2] - after.vehicles[0].occupied[1], 30.0), "Snapshot nennt das belegte Gleis")
	_check(is_same(before.aspects, after.aspects), "Signalstand bleibt dasselbe Dictionary, solange sich nichts ändert")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(systems.simulation.save_state()))
	systems.simulation.tick()
	_check(systems.simulation.load_state(saved) == OK and systems.simulation.snapshot().tick == 600, "Spielstand übersteht JSON")
	root_node.free()


func _versions() -> void:
	var app: String = ProjectSettings.get_setting("application/config/version")
	var fits := {"contract": "1.4.0", "app_min": app, "app_max_exclusive": null, "godot": "4.8"}
	_check(TvPackageVerifier.compatible(fits) == "", "Passende Versionen werden angenommen")
	for change: Array in [["contract", "2.0.0"], ["app_min", "0.10.0"], ["app_max_exclusive", app], ["godot", "4.99"]]:
		var other := fits.duplicate()
		other[change[0]] = change[1]
		_check(TvPackageVerifier.compatible(other) != "", "%s = %s wird abgelehnt" % change)


## C++-Kern gegen das GDScript-Gegenstück und gegen die Knoten des Netzes.
func _kernel() -> void:
	if not ClassDB.class_exists(&"TvTrackKernel"):
		print("tram_core ist nicht gebaut, C++-Prüfungen übersprungen")
		return
	var kernel: Object = ClassDB.instantiate(&"TvTrackKernel")
	_check(kernel.load_network("res://gibt-es-nicht.sqlite") != OK, "C++-Kern meldet eine fehlende Datenbank")
	_check(kernel.load_network("res://tests/data/network.sqlite") == OK, "C++-Kern lädt network.sqlite")
	var reference := TvTrackReference.new()
	reference.load_json("res://tests/data/track.json")
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var positions := PackedFloat64Array()
	for i in 5000:
		var segment := random.randi_range(0, kernel.segment_count() - 1)
		positions.append_array([segment, random.randf() * kernel.segment_length_m(segment)])
	var fast: PackedFloat64Array = kernel.sample(positions)
	var plain := reference.sample(positions)
	var worst := 0.0
	for i in fast.size():
		worst = maxf(worst, absf(fast[i] - plain[i]))
	_check(fast.size() == 5000 * TvTrackApi.SAMPLE_STRIDE and worst < 1e-6, "C++ und GDScript rechnen gleich, Abweichung %s" % worst)
	var track: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/track.json"))
	var nodes := {}
	for node: Dictionary in track.nodes:
		nodes[node.id] = Vector3(node.position[0], node.position[1], node.position[2])
	for segment: Dictionary in track.segments:
		var index: int = kernel.segment_index(segment.id)
		var end: PackedFloat64Array = kernel.sample(PackedFloat64Array([index, kernel.segment_length_m(index)]))
		_check(nodes[segment.to_node].distance_to(Vector3(end[0], end[1], end[2])) < 0.001, "%s endet am Knoten" % segment.id)


## Lesezugriff für alle Systeme: Typen, Fragezeichen, Schreibschutz.
func _database() -> void:
	var city := TvCityPackage.new()
	if not ClassDB.class_exists(&"TvDatabase"):
		_check(city.open("res://tests/data", "") == ERR_UNAVAILABLE, "Ohne tram_core lässt sich kein Paket öffnen")
		return
	_check(city.open("res://gibt-es-nicht", "") == ERR_CANT_OPEN, "Fehlende Datenbank wird gemeldet")
	_check(city.rows("SELECT 1").is_empty(), "Ohne Datenbank gibt es keine Zeilen")
	_check(city.open("res://tests/data", "") == OK, "Datenbank öffnet")
	var signals := city.rows("SELECT id, at_m, value_kmh, controller_id FROM signal WHERE segment_id = ? AND applies_to = ? ORDER BY at_m", [&"sg-s-1", "forward"])
	_check(signals.size() == 6 and signals[0].id == "sl-g4-west" and signals[0].value_kmh == 40.0, "Abfrage mit Fragezeichen liefert die Signale eines Segments")
	_check(signals[0].at_m is float and signals[0].controller_id == null and signals[0].id is String, "Zahlen, Texte und NULL behalten ihren Typ")
	_check(city.rows("SELECT idx FROM segment WHERE id = ?", ["sg-s-1"])[0].idx is int, "Ganze Zahlen bleiben ganz")
	var parallel := []
	var task := WorkerThreadPool.add_task(func() -> void: parallel.append(city.rows("SELECT id FROM segment").size()))
	var here := city.rows("SELECT id FROM segment").size()
	WorkerThreadPool.wait_for_task_completion(task)
	_check(parallel == [here] and here > 0, "Abfragen aus zwei Threads stören sich nicht")
	Engine.print_error_messages = false
	_check(city.rows("DELETE FROM segment").is_empty() and city.rows("SELECT id FROM segment").size() == here, "Schreiben ist gesperrt")
	_check(city.rows("SELECT gibt_es_nicht FROM segment").is_empty(), "Fehlerhafte Abfrage liefert nichts")
	_check(city.rows("SELECT id FROM segment WHERE id = ?").is_empty(), "Fehlender Wert für ein Fragezeichen wird gemeldet")
	Engine.print_error_messages = true


func _package(folder: String, key_path: String) -> void:
	var key := CryptoKey.new()
	key.load(key_path, true)
	_check(TvPackageVerifier.verify(folder, key, "android") == "", "Unverändertes Paket wird angenommen")
	var stranger := Crypto.new().generate_rsa(2048)
	_check(TvPackageVerifier.verify(folder, stranger, "android") != "", "Fremder Schlüssel wird abgelehnt")
	for attack: Array in [
		["Gekipptes Bit in der Datenbank", func(at: String) -> void: _flip(at.path_join("network.sqlite"), 5000)],
		["Geändertes Manifest", func(at: String) -> void: _flip(at.path_join("manifest.json"), 40)],
		["Zusätzliche Datei", func(at: String) -> void: FileAccess.open(at.path_join("extra.gd"), FileAccess.WRITE).store_string("x")],
		["Fehlende Datei", func(at: String) -> void: DirAccess.remove_absolute(at.path_join("vehicles/vh-testbahn.json"))],
	]:
		var copy := OS.get_temp_dir().path_join("tramverse-angriff")
		_copy(folder, copy)
		attack[1].call(copy)
		_check(TvPackageVerifier.verify(copy, key, "android") != "", "%s wird abgelehnt" % attack[0])
		_remove(copy)

	var victim := "res://tests/opfer.txt"
	var source := FileAccess.open("user://opfer.txt", FileAccess.WRITE)
	source.store_string("gekapert")
	source.close()
	var prefix := "city/testfeld-synthetic/"
	var foreign := _pack("fremd.pck", func(packer: PCKPacker) -> void: packer.add_file(victim, "user://opfer.txt"))
	var removal := _pack("entfernen.pck", func(packer: PCKPacker) -> void: packer.add_file_removal(victim))
	var script := _pack("skript.pck", func(packer: PCKPacker) -> void: packer.add_file("res://" + prefix + "a.gd", "user://opfer.txt"))
	_check(TvPackIndex.check(foreign, prefix) != "", "Pack mit fremdem Pfad wird abgelehnt")
	_check(TvPackIndex.check(removal, prefix) != "", "Pack, das Dateien entfernt, wird abgelehnt")
	_check(TvPackIndex.check(script, prefix) != "", "Pack mit Skript wird abgelehnt")

	# replace_files = false allein reicht nicht. In einem exportierten Release-Build von Godot 4.8 entfernt
	# ein Pack trotzdem Dateien der App. Im Projektordner ist das nicht zu sehen, dort liegt die Datei auf der Platte.
	var original := FileAccess.get_file_as_string(victim)
	ProjectSettings.load_resource_pack(foreign, false)
	_check(FileAccess.get_file_as_string(victim) == original, "replace_files = false verhindert das Überschreiben")

	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("manifest.json")))
	for entry: Dictionary in manifest.files:
		if entry.role == TvPackageVerifier.ROLE_ASSETS and entry.platform == "android":
			var assets := folder.path_join(entry.path)
			_check(TvPackIndex.check(assets, prefix) == "", "%s besteht die Vorprüfung" % entry.path)
			_check(ProjectSettings.load_resource_pack(assets, false), "%s lässt sich einbinden" % entry.path)
	var mesh := load("res://" + prefix + "chunks/ch-2001-23200/blocks.res") as ArrayMesh
	_check(mesh != null and mesh.get_surface_count() == 1, "Blockmodell lädt aus dem Paket")
	_check(mesh != null and AABB(Vector3(0, 0, -250), Vector3(250, 50, 250)).grow(30).encloses(mesh.get_aabb()), "Blockmodell liegt in seiner Kachel")
	var occluder := load("res://" + prefix + "chunks/ch-2001-23200/occluder.res") as ArrayOccluder3D
	_check(occluder != null and occluder.indices.size() > 0, "Verdeckungskörper lädt aus dem Paket")
	var scene := load("res://" + prefix + "vehicles/vh-testbahn/model.scn") as PackedScene
	var vehicle := scene.instantiate()
	_check(vehicle.has_node("BodyA") and vehicle.has_node("BogieD4"), "Fahrzeugszene hat die Knoten aus dem Profil")
	vehicle.free()
	var threaded := "res://" + prefix + "clusters/cl-500-5800/far.res"
	ResourceLoader.load_threaded_request(threaded, "ArrayMesh")
	_check(ResourceLoader.load_threaded_get(threaded) is ArrayMesh, "Fernansicht lädt im Hintergrund")

	var city := TvCityPackage.new()
	var opened := city.open(folder, "res://" + prefix)
	_check(city.vehicle(&"vh-testbahn").bodies.size() == 3 and city.cab(&"cb-testbahn-a").vehicle_id == "vh-testbahn", "Fahrzeug und Fahrerstand kommen aus dem Paket")
	_check(city.vehicle(&"vh-gibt-es-nicht").is_empty(), "Unbekanntes Fahrzeug bleibt leer")
	if opened == OK:
		var effects := {}
		for type in city.rows("SELECT code, effect, asset_path FROM signal_type"):
			effects[type.code] = type.effect
			_check(load(city.asset_root + type.asset_path) is Mesh, "Signalbild %s liegt im Paket" % type.code)
		_check(effects.values().has("stop") and effects.values().has("switch_right_locked"), "Wirkung der Signale steht im Paket")


func _pack(name: String, fill: Callable) -> String:
	var path := ProjectSettings.globalize_path("user://" + name)
	var packer := PCKPacker.new()
	packer.pck_start(path)
	fill.call(packer)
	packer.flush()
	return path


func _flip(path: String, at: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	file.seek(at)
	var value := file.get_8()
	file.seek(at)
	file.store_8(value ^ 1)


func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for name in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(name), to.path_join(name))
	for name in DirAccess.get_directories_at(from):
		_copy(from.path_join(name), to.path_join(name))


func _remove(folder: String) -> void:
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder):
		_remove(folder.path_join(name))
	DirAccess.remove_absolute(folder)
