extends SceneTree
## Gegenstück zu tests/test_stress.py: Ein Prozess arbeitet und wird mittendrin abgeschossen, der nächste prüft, was übrig ist.
##
## godot --headless --path game --script res://tests/kill_tests.gd -- <Abschnitt> …
## speichern                                    schreibt ohne Pause Einstellungen und Dienst, je Runde eine Zeile mit ihrer Nummer
## gespeichert <Nummer>                         lesbar und höchstens eine Runde weiter als die letzte fertige?
## einspielen <Ordner> <Prüfschlüssel> <Datei>  übernimmt eine Stadtdatei
## eingespielt <Ordner> <Prüfschlüssel>         eine ganze, geprüfte Fassung muss da sein, ihre Nummer steht in der Ausgabe

const PACKAGES := preload("res://systems/packages/city_packages.gd")
const ID := &"testfeld-synthetic"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	match args[0]:
		"speichern":
			_save_forever()
		"gespeichert":
			_end(_saved(int(args[1])))
		"einspielen":
			var packages := _packages(args[1], args[2])
			packages.installed()
			print("los")
			packages.install_file.call_deferred(args[3])
			var result: Array = await packages.finished
			_end(result[1])
		"eingespielt":
			var packages := _packages(args[1], args[2])
			var found := packages.installed()
			if found.size() != 1:
				_end("%d Fassungen vorhanden" % found.size())
				return
			print("Fassung %s" % found[0].version)
			_end(packages.verify(ID) if packages.mount(ID) == null else "")


func _end(problem: String) -> void:
	print("FEHLER %s" % problem if problem != "" else "in Ordnung")
	quit(1 if problem != "" else 0)


func _packages(work: String, key: String) -> PACKAGES:
	var made := PACKAGES.new()
	made.bundled_root = work.path_join("mitgeliefert")
	made.installed_root = work.path_join("installiert")
	made.downloads_root = work.path_join("downloads")
	made.public_key_path = key
	return made


## Jede Runde hat eine andere Länge, damit ein halb geschriebener Stand auffällt.
static func _text(n: int) -> String:
	return "%d-%s" % [n, "ä".repeat(n * 37 % 9000)]


func _save_forever() -> void:
	var settings := TvSettings.new()
	var n := 0
	while true:
		n += 1
		settings.update_checked = n
		settings.catalog_url = _text(n)
		settings.save_file()
		TvSafeFile.write(TvShiftPages.SAVE_FILE, JSON.stringify({"n": n, "text": _text(n)}))
		print(n)


func _saved(last: int) -> String:
	var settings := TvSettings.new()
	settings.load_file()
	if not settings.update_checked in [last, last + 1] or settings.catalog_url != _text(settings.update_checked):
		return "Einstellungen aus Runde %d statt %d" % [settings.update_checked, last]
	var state := TvSafeFile.read_json(TvShiftPages.SAVE_FILE)
	if not int(state.get("n", -1)) in [last, last + 1] or state.text != _text(int(state.n)):
		return "Dienst aus Runde %s statt %d" % [state.get("n"), last]
	return ""
