extends SceneTree
## Schreibt je Fahrzeug der Fuhrparkliste eine Platzhalter-Szene.
##   godot --headless --path game --script res://fleet/build_placeholders.gd

const LIST := "res://fleet/vehicles_potsdam.json"
const TARGET := "res://fleet/potsdam"


func _init() -> void:
	var fleet := TramVehicleProfile.load_fleet(LIST)
	var failed := fleet.is_empty()
	for profile in fleet:
		var root := TramPlaceholderBuilder.build(profile)
		_name_parts(root)
		var scene := PackedScene.new()
		var error := scene.pack(root)
		if error == OK:
			error = _save(scene, "%s/%s.tscn" % [TARGET, profile.id])
		if error != OK:
			printerr("%s: %s" % [profile.id, error_string(error)])
			failed = true
		root.free()
	print("%d Szenen geschrieben" % fleet.size())
	quit(1 if failed else 0)


## Godot gibt jedem Knoten beim Speichern eine Zufallsnummer. Ohne sie ergibt derselbe Fuhrpark dieselbe Datei.
func _save(scene: PackedScene, path: String) -> Error:
	var error := ResourceSaver.save(scene, path)
	if error != OK:
		return error
	var text := RegEx.create_from_string(" unique_id=\\d+").sub(FileAccess.get_file_as_string(path), "", true)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	return OK


## Feste Kennungen, damit derselbe Fuhrpark dieselben Dateien ergibt.
func _name_parts(root: Node) -> void:
	var number := 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		number += 1
		var mesh := (node as MeshInstance3D).mesh as PrimitiveMesh
		mesh.resource_scene_unique_id = "netz%d" % number
		mesh.material.resource_scene_unique_id = "farbe%d" % number
