extends TvMapApi
## Lädt die Kacheln, die laut Sichtbarkeitstabelle vom Gleis aus zu sehen sind, im Hintergrund und hängt sie im Zeitbudget ein.
##
## Geladen wird in einem eigenen Faden, nicht über ResourceLoader.load_threaded_request(). Dessen Aufträge belegen den gemeinsamen
## Arbeitervorrat und warten dabei auf den Hauptfaden. Übersetzt der gerade Shader, wartet er seinerseits auf den Vorrat. Auf Geräten mit
## zwei Kernen bleibt Godot 4.8 dann stehen.

const CHUNK_M := 250.0
## Kacheln bleiben noch so lange stehen, wenn sie aus der Sicht fallen. Das verhindert Laden und Entladen im Wechsel.
const KEEP_S := 4.0
const KINDS := ["terrain", "track", "street", "buildings"]


## Ladefaden mit eigener Warteschlange. Er hält keinen Verweis auf die Kartenverwaltung, sonst würde die nie freigegeben.
class Loader:
	var _thread := Thread.new()
	var _mutex := Mutex.new()
	var _wake := Semaphore.new()
	var _queue: Array[String] = []
	## Was noch gebraucht wird. Nur das hebt der Faden auf, alles andere ginge nie wieder aus dem Speicher.
	var _wanted := {}
	var _loaded := {}
	var _busy := ""
	var _stop := false

	func start() -> Error:
		return _thread.start(_run)

	func _run() -> void:
		while true:
			_wake.wait()
			_mutex.lock()
			var path: String = "" if _queue.is_empty() else _queue.pop_front()
			var stop := _stop
			_busy = path
			_mutex.unlock()
			if stop:
				return
			if path == "":
				continue
			var made: Resource = load(path)
			_mutex.lock()
			if _wanted.has(path):
				_loaded[path] = made
			_busy = ""
			_mutex.unlock()
			made = null

	func request(path: String) -> void:
		_mutex.lock()
		_wanted[path] = true
		if path != _busy and not _queue.has(path) and not _loaded.has(path):
			_queue.append(path)
			_wake.post()
		_mutex.unlock()

	## Geladene Datei oder null, solange sie noch unterwegs ist.
	func result(path: String) -> Resource:
		_mutex.lock()
		var made: Resource = _loaded.get(path)
		_mutex.unlock()
		return made

	## Abgeholt oder nicht mehr gebraucht, auch wenn die Datei noch wartet oder gerade gelesen wird.
	func forget(path: String) -> void:
		_mutex.lock()
		_wanted.erase(path)
		_loaded.erase(path)
		_queue.erase(path)
		_mutex.unlock()

	func close() -> void:
		if not _thread.is_started():
			return
		_mutex.lock()
		_stop = true
		_mutex.unlock()
		_wake.post()
		while _thread.is_alive():      # er kann noch auf den Renderer warten
			RenderingServer.force_sync()
			OS.delay_usec(200)
		_thread.wait_to_finish()


class Tile:
	var id: StringName
	var lod := -1
	var root: Node3D
	## Aufträge der gewünschten Stufe: Pfad -> geladen oder null.
	var pending := {}
	var wanted := -1
	var unseen_since := 0.0


var _city: TvCityPackage
var _track: TvTrackApi
var _world: Node3D
var _origin := Vector2.ZERO
var _assets := {}
var _tiles: Dictionary[StringName, Tile] = {}
var _spans := {}
## [Mitte der Sichtzone, Kennung], erst für set_focus_point berechnet.
var _zones: Array[Array] = []
var _row := -1
var _seen := {}
var _first_done := false
var _loader := Loader.new()


func setup(city: TvCityPackage, track: TvTrackApi, world: Node3D) -> Error:
	_city = city
	_track = track
	_world = world
	for row in city.rows("SELECT value FROM package WHERE key = 'spatial'"):
		var origin: Dictionary = JSON.parse_string(row.value).origin
		_origin = Vector2(origin.easting_m, origin.northing_m)
	for row in city.rows("SELECT a.chunk_id, a.kind, a.lod, a.path FROM chunk_asset a ORDER BY a.chunk_id, a.seq"):
		if row.kind in KINDS:
			_assets.get_or_add(StringName(row.chunk_id), {}).get_or_add(row.lod, []).append(row.path)
	for row in city.rows("SELECT v.id, s.idx, v.from_m, v.to_m FROM visibility v JOIN segment s ON s.id = v.segment_id ORDER BY s.idx, v.from_m"):
		_spans.get_or_add(row.idx, []).append([row.from_m, row.to_m, row.id])
	return _loader.start()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_loader.close()


func to_world(east_m: float, north_m: float, height_m: float) -> Vector3:
	return Vector3(east_m, height_m, -north_m)


func set_focus(at: TvTrackPosition, _speed_mps: float) -> void:
	for span: Array in _spans.get(at.segment, []):
		if at.offset_m >= span[0] and at.offset_m <= span[1]:
			_choose(span[2])
			return


func set_focus_point(east_m: float, north_m: float) -> void:
	if _zones.is_empty():
		for segment: int in _spans:
			for span: Array in _spans[segment]:
				var row := _track.sample(PackedFloat64Array([segment, (span[0] + span[1]) / 2.0]))
				_zones.append([Vector2(row[0], row[1]), span[2]])
	var here := Vector2(east_m, north_m)
	var best := INF
	var chosen := -1
	for zone in _zones:
		var away := here.distance_squared_to(zone[0])
		if away < best:
			best = away
			chosen = zone[1]
	if chosen >= 0:
		_choose(chosen)


func _choose(zone: int) -> void:
	if zone != _row:
		_row = zone
		_look(_city.rows("SELECT chunk_id, lod FROM visibility_chunk WHERE visibility_id = ?", [_row]))


func _look(rows: Array[Dictionary]) -> void:
	_seen.clear()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.lod < b.lod)      # die Nähe zuerst
	for row in rows:
		var id := StringName(row.chunk_id)
		_seen[id] = row.lod
		var tile: Tile = _tiles.get(id)
		if tile == null:
			tile = Tile.new()
			tile.id = id
			_tiles[id] = tile
		tile.unseen_since = 0.0
		if tile.wanted != row.lod:
			tile.wanted = row.lod
			_drop_pending(tile)
			if tile.lod != tile.wanted:
				for path: String in _assets.get(id, {}).get(row.lod, []):
					tile.pending[path] = null
					_loader.request(_city.asset_root + path)


func update(budget_usec: int) -> int:
	var began := Time.get_ticks_usec()
	var open := 0
	for tile: Tile in _tiles.values():
		if not _seen.has(tile.id):
			if tile.unseen_since == 0.0:
				tile.unseen_since = began / 1e6
			elif began / 1e6 - tile.unseen_since > KEEP_S:
				_release(tile)
			continue
		if tile.lod == tile.wanted:
			continue
		var ready := true
		for path: String in tile.pending:
			if tile.pending[path] == null:
				tile.pending[path] = _loader.result(_city.asset_root + path)
				if tile.pending[path] == null:
					ready = false
		if not ready:
			open += 1
			continue
		if Time.get_ticks_usec() - began > budget_usec:
			open += 1
			continue
		_show(tile)
	_first_done = _first_done or open == 0 and not _tiles.is_empty()
	return open


func _show(tile: Tile) -> void:
	var root := Node3D.new()
	root.name = String(tile.id)
	var parts := String(tile.id).split("-")
	root.position = to_world(parts[1].to_float() * CHUNK_M - _origin.x, parts[2].to_float() * CHUNK_M - _origin.y, 0.0)
	for path: String in tile.pending:
		var part := MeshInstance3D.new()
		part.mesh = tile.pending[path]
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tile.wanted == 0 and path.contains("gebaeude") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(part)
	if tile.root:
		tile.root.queue_free()
	tile.root = root
	tile.lod = tile.wanted
	_drop_pending(tile)
	_world.add_child(root)
	chunk_ready.emit(tile.id, tile.lod, root)


## Aufträge der Kachel sind erledigt oder überholt: Die Stufe hat gewechselt oder die Kachel ist schon wieder aus der Sicht.
func _drop_pending(tile: Tile) -> void:
	for path: String in tile.pending:
		_loader.forget(_city.asset_root + path)
	tile.pending.clear()


func _release(tile: Tile) -> void:
	_drop_pending(tile)
	if tile.root:
		tile.root.queue_free()
		chunk_released.emit(tile.id)
	_tiles.erase(tile.id)


func is_ready() -> bool:
	return _first_done
