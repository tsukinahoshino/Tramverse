extends Control
## Das native Startbild zeigt bereits das Tramverse-Symbol. Danach lädt diese
## Szene das eigentliche Menü und stellt nur solange einen laufenden Balken dar.

const MAIN_SCENE := "res://app/main.tscn"

var _loader := Thread.new()
@onready var _bar: ProgressBar = $LoadingBar
@onready var _status: Label = $Status
@onready var _retry: Button = $Retry


func _ready() -> void:
	set_process(false)
	_retry.pressed.connect(_start)
	# Den ersten Frame zeichnen lassen, bevor Ressourcen angefordert werden.
	await get_tree().process_frame
	_start()


func _start() -> void:
	if _loader.is_started():
		return
	_retry.hide()
	_status.text = "Tramverse wird geladen …"
	_bar.indeterminate = true
	_bar.value = 0.0
	# Eigener Thread statt ResourceLoader.load_threaded_request: der Worker-Pool
	# kann auf Zweikern-Geräten blockieren (siehe AGENTS.md).
	var error := _loader.start(_load_main)
	if error == OK:
		set_process(true)
	else:
		# Falls kein Thread gestartet werden kann, bleibt der normale Start möglich.
		_finish(ResourceLoader.load(MAIN_SCENE, "PackedScene") as PackedScene)


static func _load_main() -> PackedScene:
	return ResourceLoader.load(MAIN_SCENE, "PackedScene") as PackedScene


func _process(_delta: float) -> void:
	if _loader.is_started() and not _loader.is_alive():
		var scene := _loader.wait_to_finish() as PackedScene
		set_process(false)
		_finish(scene)


func _finish(scene: PackedScene) -> void:
	_bar.indeterminate = false
	if scene != null:
		_bar.value = 100.0
		if get_tree().change_scene_to_packed(scene) == OK:
			return
	_bar.value = 0.0
	_status.text = "Tramverse konnte nicht gestartet werden."
	_retry.show()


func _exit_tree() -> void:
	if _loader.is_started():
		_loader.wait_to_finish()
