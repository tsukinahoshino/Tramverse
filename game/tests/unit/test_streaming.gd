extends GutTest
## Kacheln im Hintergrund: Was überholt ist, bevor es fertig geladen ist, darf nicht im Speicher liegen bleiben. In schneller Fahrt
## passiert das ständig, und in einem langen Dienst wüchse der Bedarf sonst, bis Android die App beendet.

const Streaming := preload("res://systems/map/chunk_streaming.gd")
const FOLDER := "user://gut-kacheln/"


## Stadt mit wenigen Kacheln in zwei Stufen, ohne Datenbank.
class SmallCity extends TvCityPackage:
	var assets: Array[Dictionary] = []

	func rows(sql: String, _arguments := []) -> Array[Dictionary]:
		return assets if sql.contains("chunk_asset") else [] as Array[Dictionary]


var _world: Node3D
var _map: Streaming


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for i in 3:
		for lod in 2:
			assert_eq(ResourceSaver.save(BoxMesh.new(), FOLDER + _file(i, lod)), OK)


func after_all() -> void:
	for name in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER + name)
	DirAccess.remove_absolute(FOLDER)


func before_each() -> void:
	_world = add_child_autofree(Node3D.new())
	var city := SmallCity.new()
	city.asset_root = FOLDER
	for i in 3:
		for lod in 2:
			city.assets.append({"chunk_id": "cl-%d-0" % i, "kind": "terrain", "lod": lod, "path": _file(i, lod)})
	_map = Streaming.new()
	assert_eq(_map.setup(city, null, _world), OK)


func after_each() -> void:
	_map = null


static func _file(i: int, lod: int) -> String:
	return "k%d-%d.res" % [i, lod]


func _see(lods: Array) -> void:
	var rows: Array[Dictionary] = []
	for i in lods.size():
		if lods[i] >= 0:
			rows.append({"chunk_id": "cl-%d-0" % i, "lod": lods[i]})
	_map._look(rows)


func _finish() -> void:
	for i in 400:
		if _map.update(100000) == 0 and _map._loader._queue.is_empty() and _map._loader._busy == "":
			return
		await wait_process_frames(1)
	fail_test("Kacheln werden nicht fertig")


func test_overtaken_tiles_leave_the_memory() -> void:
	for round in 60:
		_see([round % 2, (round + 1) % 2, round % 3 - 1])
		if round % 7 == 0:
			await wait_process_frames(1)
	await _finish()
	assert_eq(_map._loader._loaded, {}, "nichts bleibt beim Ladefaden liegen")
	assert_eq(_map._loader._wanted, {})
	assert_eq(_map._tiles[&"cl-0-0"].lod, 1)
	assert_eq(_map._tiles[&"cl-1-0"].lod, 0)


func test_a_tile_out_of_sight_is_released_while_loading() -> void:
	_see([0, 0, 0])
	_see([-1, -1, -1])
	for tile: Object in _map._tiles.values():
		tile.unseen_since = -60.0      # vor langer Zeit aus der Sicht gefallen
	await _finish()
	assert_eq(_map._tiles.size(), 0)
	assert_eq(_map._loader._loaded, {})
	_see([0, -1, -1])
	await _finish()
	assert_eq(_map._tiles[&"cl-0-0"].lod, 0, "danach lädt sie wieder")
	assert_eq(_world.get_child_count(), 1)
