extends SceneTree
## Baut die Assets, die sich aus den Vertragsdaten allein ergeben, und packt sie in Godot-Packs:
## Gelände als Fläche, Gebäude als Blockmodell, Verdeckungskörper, Fernansicht, Platzhalter für Fahrzeuge, Fahrerstände und Signalbilder.
## Liegt zu einem Fahrzeug ein Modell unter <Paketquelle>/geometry/, tritt es an die Stelle des Platzhalters.
## Dateien unter <Paketquelle>/assets/ kommen dazu oder ersetzen Gebautes mit gleichem Pfad.
##
## godot --headless --path <Kopie dieses Ordners> --script res://build_assets.gd -- <Paketquelle> <Ziel.pck> <android|windows>
## Gebaut wird unter res://city/<Paket>/, damit Verweise zwischen den Dateien schon die Pfade der App tragen. tools/tv.py legt die Kopie an.
## Neben Ziel.pck entsteht je Fernansicht-Feld ein Pack Ziel.<Feld>.pck und mit dem scharfen Luftbild Ziel.<Feld>-luftbild.pck.
## Letzteres darf fehlen, dann zeigt der Boden das grobe Bild der Fernansicht.

const CHUNK := 250.0

## Material -> Eigenschaften. Farben stehen in den Eckpunkten, damit viele Teile mit einem Zeichenaufruf auskommen.
const LIGHTS := {"licht-weiss": Color(1.0, 0.97, 0.88), "licht-rot": Color(1.0, 0.12, 0.10), "licht-gelb": Color(1.0, 0.62, 0.10), "anzeige": Color(1.0, 0.62, 0.10), "licht-gruen": Color(0.25, 0.95, 0.45), "licht-blau": Color(0.25, 0.55, 1.0), "licht-innen": Color(1.0, 0.98, 0.94), "anzeige-gruen": Color(0.55, 1.0, 0.2), "anzeige-weiss": Color(0.95, 0.98, 1.0)}
const GRAIN_M := 2.5
## So weit ist der Fahrerplatz durch die Scheiben zu sehen.
const SEAT_REACH_M := 90.0
const SHARP := "res://scharf"
const PHOTO_PX := {"luftbild": 896, "luftbild-fern": 256}

var _source: String
var _work: String
var _prefix: String
## Fassungen, die nur mit dem scharfen Luftbild gelten: Pfad im Paket -> gebaute Datei. Sie ersetzen beim Einbinden die einfachen.
var _sharp := {}
var _compression := Image.COMPRESS_ETC2
var _shared := {}
var _failed := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_source = args[0]
	_compression = Image.COMPRESS_S3TC if args[2] == "windows" else Image.COMPRESS_ETC2
	var package := _read("package.json")
	var city := _read("city.json")
	_prefix = "city/%s/" % package.package_id
	_work = "res://" + _prefix
	var origin := package.spatial.origin as Dictionary
	var by_chunk := {}
	for building: Dictionary in city.buildings:
		by_chunk.get_or_add(building.chunk_id, []).append(building)
	for chunk: Dictionary in city.chunks:
		_chunk(chunk, by_chunk.get(chunk.id, []), _corner(chunk.id, origin))
	for cluster: Dictionary in city.clusters:
		if _from_geometry(cluster.asset):
			continue
		var all := []
		for id: String in cluster.chunk_ids:
			all.append_array(by_chunk.get(id, []))
		_save(_blocks(all, _corner(cluster.chunk_ids[0], origin)) if all else _ground(), cluster.asset.path)
	for prototype: Dictionary in city.prototypes:
		var box := BoxMesh.new()
		box.size = Vector3(0.2, 7.0, 0.2)
		_save(box, prototype.path)
	for path: String in _signal_paths():
		var plate := BoxMesh.new()
		plate.size = Vector3(0.3, 0.3, 0.05)
		_save(plate, path)
	var cabs := {}
	for name in DirAccess.get_files_at(_source.path_join("cabs")):
		var cab := _read("cabs/" + name)
		cabs[cab.id] = cab
	for name in DirAccess.get_files_at(_source.path_join("vehicles")):
		_vehicle(_read("vehicles/" + name), cabs)
	_overlay(_source.path_join("assets"), "")
	_verify(city)
	for path in _list(_work, ""):
		if path.get_extension() in ["scn", "res"]:
			_reject_scripts(load(_work.path_join(path)), path)
	if not _failed:
		_pack(args[1], city)
	quit(1 if _failed else 0)


func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(_source.path_join(path)))


func _fail(text: String) -> void:
	printerr(text)
	_failed = true


## Speichert bytegleich bei gleichem Inhalt. Godot würfelt sonst je Bau neue Kennungen,
## dann müsste ein Update jede Datei neu laden.
func _save(resource: Resource, path: String, folder := "") -> void:
	var target := (_work if folder == "" else folder).path_join(path)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var nested := {}
	_collect(resource, nested)
	for part: Resource in nested:
		part.resource_scene_unique_id = "r%d" % nested[part]
	# Für Windows bleiben Texturen unverpackt: Das Setup packt sie dann um ein Fünftel kleiner als schon verdichtete Dateien.
	var plain := resource is ImageTexture and _compression == Image.COMPRESS_S3TC
	if ResourceSaver.save(resource, target, ResourceSaver.FLAG_NONE if plain else ResourceSaver.FLAG_COMPRESS) != OK:
		_fail("%s nicht gespeichert" % path)
	resource.take_over_path(target)
	ResourceSaver.set_uid(target, ResourceUID.create_id_for_path("res://" + _prefix + path))


## Südwestecke einer Kachel in Paketkoordinaten.
func _corner(id: String, origin: Dictionary) -> Vector2:
	var parts := id.split("-")
	return Vector2(parts[1].to_float() * CHUNK - origin.easting_m, parts[2].to_float() * CHUNK - origin.northing_m)


## Ein Mesh je benutztem Signalbegriff, die Vorderseite zeigt nach +z. Dieselbe Regel steht in tools/tramverse/contracts.py.
func _signal_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for placement: Dictionary in _read("signals.json").placements:
		for head: Dictionary in placement.heads:
			for code: String in head.aspects:
				var slug := code.to_lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss").replace(" ", "-")
				if not out.has("signals/%s.res" % slug):
					out.append("signals/%s.res" % slug)
	return out


func _chunk(chunk: Dictionary, buildings: Array, corner: Vector2) -> void:
	for asset: Dictionary in chunk.assets:
		if _from_geometry(asset):
			continue
		match asset.kind:
			"terrain":
				_save(_ground(), asset.path)
			"buildings", "far":
				_save(_blocks(buildings, corner), asset.path)
			"occluder":
				var occluder := ArrayOccluder3D.new()
				var arrays := _blocks(buildings, corner).surface_get_arrays(0)
				occluder.set_arrays(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX])
				_save(occluder, asset.path)


## Liegt unter <Paketquelle>/geometry/ ein Netz zu diesem Asset (vom Geodaten-Import), wird es statt der Blockform gebaut.
## Aufbau der Datei siehe tools/tramverse/geoimport/mesh.py.
func _from_geometry(asset: Dictionary) -> bool:
	var file_path := _source.path_join("geometry").path_join(asset.path + ".tvm")
	if not FileAccess.file_exists(file_path):
		return false
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null or file.get_buffer(4).get_string_from_ascii() != "TVM2":
		_fail("%s ist kein TVM2-Netz" % asset.path)
		return true
	var head: Variant = JSON.parse_string(file.get_buffer(file.get_32()).get_string_from_utf8())
	if not head is Dictionary or head.get("surfaces", []).is_empty():
		_fail("%s: TVM2-Netz hat keinen gültigen Kopf" % asset.path)
		return true
	var mesh := ArrayMesh.new()
	var positions := PackedVector3Array()
	var solid := PackedInt32Array()
	for surface: Dictionary in head.surfaces:
		var count := int(surface.vertices)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(count * 12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = file.get_buffer(count * 12).to_vector3_array()
		if surface.uv:
			arrays[Mesh.ARRAY_TEX_UV] = file.get_buffer(count * 8).to_vector2_array()
		var bytes := file.get_buffer(count * 4)
		var indices := file.get_buffer(int(surface.indices) * 4).to_int32_array()
		if arrays[Mesh.ARRAY_NORMAL].size() != count or bytes.size() != count * 4 or indices.size() != int(surface.indices) or count == 0 or indices.size() % 3 != 0:
			_fail("%s: TVM2-Netz hat die falsche Länge" % asset.path)
			return true
		for index in indices:
			if index < 0 or index >= count:
				_fail("%s: Index außerhalb des Netzes" % asset.path)
				return true
		var colors := PackedColorArray()
		colors.resize(count)
		for i in count:
			colors[i] = Color8(bytes[i * 4], bytes[i * 4 + 1], bytes[i * 4 + 2])
		arrays[Mesh.ARRAY_COLOR] = colors
		if surface.material == "belag":
			arrays[Mesh.ARRAY_TEX_UV] = _planar(arrays[Mesh.ARRAY_VERTEX])
		elif surface.material.begins_with("luftbild:"):
			arrays[Mesh.ARRAY_TEX_UV2] = _planar(arrays[Mesh.ARRAY_VERTEX])
		arrays[Mesh.ARRAY_INDEX] = indices
		for index in indices:
			solid.append(index + positions.size())
		positions.append_array(arrays[Mesh.ARRAY_VERTEX])
		if asset.kind != "occluder":
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, _material(surface.material))
	if file.get_position() != file.get_length():
		_fail("%s: TVM2-Netz hat die falsche Länge" % asset.path)
		return true
	if asset.kind == "occluder":
		var occluder := ArrayOccluder3D.new()
		occluder.set_arrays(positions, solid)
		_save(occluder, asset.path)
	else:
		_save(mesh, asset.path)
	return true


## Texturkoordinaten für die Körnung aus der Lage in Metern.
func _planar(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(Vector2(p.x, p.z) / GRAIN_M)
	return out


## Gemeinsame Materialien liegen einmal unter materials/, Luftbilder bei ihrer Kachel.
func _material(name: String) -> Material:
	if _shared.has(name):
		return _shared[name]
	var made := StandardMaterial3D.new()
	made.vertex_color_use_as_albedo = true
	made.vertex_color_is_srgb = true
	made.roughness = 0.95
	made.metallic_specular = 0.0      # sonst spiegelt matter Boden im flachen Blickwinkel den Himmel und wird fast weiß
	var path := "materials/%s.res" % name
	if LIGHTS.has(name):
		made.albedo_color = LIGHTS[name]
		made.vertex_color_use_as_albedo = false
		made.emission_enabled = true
		made.emission = LIGHTS[name]
		made.emission_energy_multiplier = 0.6 if name == "licht-innen" else 2.0
	elif name == "schiene":
		made.metallic = 0.75
		made.roughness = 0.38
		made.metallic_specular = 0.5
	elif name == "innen":          # Innenraum: etwas Eigenlicht, denn indirektes Licht wird nicht gerechnet
		made.emission_enabled = true
		made.emission = Color(0.16, 0.16, 0.17)
	elif name == "lack":
		made.roughness = 0.35
		made.metallic_specular = 0.5
	elif name == "glas":
		made.vertex_color_use_as_albedo = false
		made.albedo_color = Color(0.10, 0.13, 0.15, 0.32)
		made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		made.cull_mode = BaseMaterial3D.CULL_DISABLED
		made.roughness = 0.08
		made.metallic_specular = 0.6
	elif name == "fahrdraht":      # dünner als ein Bildpunkt: Die Textur blendet ihn mit der Entfernung aus, statt ihn in Striche zu zerlegen
		made.vertex_color_use_as_albedo = false
		made.albedo_color = Color(0.10, 0.10, 0.11)
		made.albedo_texture = _wire()
		made.texture_repeat = false
		made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		made.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif name == "chrom":
		made.metallic = 0.85
		made.roughness = 0.26
		made.metallic_specular = 0.5
	elif name == "pult-glanz":     # lackierte Platten, Ringe und Griffe im Fahrerstand
		made.roughness = 0.30
		made.metallic_specular = 0.45
	elif name in ["pult-erfurt", "tacho-erfurt"]:    # Beschriftung und Muster, gezeichnet von pult_erfurt.py
		made.albedo_texture = _sheet("pult_erfurt")
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		made.roughness = 0.58
		made.metallic_specular = 0.25
		if name == "tacho-erfurt":     # schwach beleuchtet, damit die Skala nachts zu lesen ist
			made.emission_enabled = true
			made.emission_texture = made.albedo_texture
			made.emission_energy_multiplier = 0.45
	elif name == "zeiger":
		made.emission_enabled = true
		made.emission = Color(0.92, 0.91, 0.87)
		made.emission_energy_multiplier = 0.35
	elif name == "stoff-erfurt":
		made.albedo_texture = _sheet("pult_erfurt")
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	elif name == "belag":
		made.albedo_texture = _grain()
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	elif name == "wand":
		made.albedo_texture = _texture(_placeholder_facade(), "materials/platzhalterfassade.res")
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	elif name.contains(":"):
		var chunk := name.get_slice(":", 1)
		var kind := name.get_slice(":", 0)
		if not PHOTO_PX.has(kind):
			_fail("%s: unbekanntes Luftbild" % name)
			return made
		made.albedo_texture = _photo(chunk, "luftbild-fern")
		made.vertex_color_use_as_albedo = false
		made.texture_repeat = false
		made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		made.roughness = 1.0
		made.albedo_color = Color(0.90, 0.90, 0.90)
		if kind == "luftbild":          # Aus der Nähe ist das Luftbild unscharf. Eine feine Körnung zeigt die eigene Bewegung.
			made.detail_enabled = true
			made.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
			made.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
			made.detail_albedo = _grain()
		path = "chunks/%s/%s-material.res" % [chunk, kind]
		if kind == "luftbild":
			var sharp := made.duplicate() as StandardMaterial3D
			sharp.albedo_texture = _photo(chunk, kind)
			_save(sharp, path, SHARP)
			_sharp[path] = SHARP.path_join(path)
	elif name != "farbe":
		_fail("Unbekanntes Material %s" % name)
	_shared[name] = made
	_save(made, path)
	return made


func _photo(chunk: String, kind: String) -> Texture2D:
	var path := "chunks/%s/%s.res" % [chunk, kind]
	if not _shared.has(path):
		var picture := Image.load_from_file(_source.path_join("geometry/chunks/%s/luftbild.jpg" % chunk))
		if picture == null:
			_fail("%s: Luftbild fehlt" % path)
			return null
		var pixels := mini(PHOTO_PX[kind], picture.get_width())      # abseits der Gleise ist die Vorlage schon kleiner
		if picture.get_width() != pixels:
			picture.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
		_shared[path] = _texture(picture, path)
	return _shared[path]


## Bildbogen neben diesem Skript, einmal im Paket.
func _sheet(name: String) -> Texture2D:
	if not _shared.has("bogen:" + name):
		var picture := Image.load_from_file(ProjectSettings.globalize_path("res://%s.webp" % name))
		if picture == null:
			_fail("Bildbogen %s fehlt" % name)
			return null
		_shared["bogen:" + name] = _texture(picture, "materials/%s-bild.res" % name.replace("_", "-"))
	return _shared["bogen:" + name]


func _texture(picture: Image, path: String) -> Texture2D:
	picture.convert(Image.FORMAT_RGB8)
	picture.generate_mipmaps()
	if picture.compress(_compression, Image.COMPRESS_SOURCE_SRGB) != OK:
		_fail("%s lässt sich nicht verdichten" % path)
	var made := ImageTexture.create_from_image(picture)
	_save(made, path)
	return made


## Kachelbare graue Körnung, gerechnet, kein Foto.
func _grain() -> Texture2D:
	if _shared.has("koernung"):
		return _shared["koernung"]
	var size := 128
	var random := RandomNumberGenerator.new()
	random.seed = 48
	var field := PackedFloat32Array()
	for i in size * size:
		field.append(random.randf())
	var smooth := field.duplicate()
	for pass_no in 2:
		var source := smooth.duplicate()
		for y in size:
			for x in size:
				smooth[y * size + x] = (source[y * size + x] * 2.0 + source[y * size + (x + 1) % size] + source[y * size + (x + size - 1) % size]
					+ source[((y + 1) % size) * size + x] + source[((y + size - 1) % size) * size + x]) / 6.0
	var picture := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var value := clampf(0.94 + (smooth[y * size + x] - 0.5) * 0.50 + (field[y * size + x] - 0.5) * 0.08, 0.0, 1.0)
			picture.set_pixel(x, y, Color(value, value, value))
	_shared["koernung"] = _texture(picture, "materials/koernung.res")
	return _shared["koernung"]


## Querschnitt des Fahrdrahts: in der Mitte deckend, außen durchsichtig. Das Band ist 15 cm breit, der gezeichnete Draht 2,4 cm.
func _wire() -> Texture2D:
	var size := 32
	var picture := Image.create(size, 4, false, Image.FORMAT_RGBA8)
	for x in size:
		var away := absf(x + 0.5 - size / 2.0) / size * 15.0
		for y in 4:
			picture.set_pixel(x, y, Color(1, 1, 1, clampf((1.2 - away) / 0.47 + 0.5, 0.0, 1.0)))
	picture.generate_mipmaps()
	var made := ImageTexture.create_from_image(picture)
	_save(made, "materials/fahrdraht-querschnitt.res")
	return made


## Ein Fensterfeld, 3 × 3 m. Frei erfunden, damit Größen erkennbar sind. Keine echte Fassade.
func _placeholder_facade() -> Image:
	var picture := Image.create(128, 128, false, Image.FORMAT_RGB8)
	picture.fill(Color(1, 1, 1))
	picture.fill_rect(Rect2i(0, 122, 128, 6), Color(0.86, 0.86, 0.86))
	picture.fill_rect(Rect2i(38, 28, 52, 68), Color(0.93, 0.92, 0.90))
	picture.fill_rect(Rect2i(42, 32, 44, 60), Color(0.36, 0.41, 0.47))
	picture.fill_rect(Rect2i(62, 32, 4, 60), Color(0.90, 0.89, 0.87))
	picture.fill_rect(Rect2i(42, 50, 44, 3), Color(0.90, 0.89, 0.87))
	return picture


func _ground() -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(CHUNK, 0, 0), Vector3(CHUNK, 0, -CHUNK), Vector3(0, 0, -CHUNK)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


## LoD1: Grundriss mal Höhe. Eckpunkte relativ zur Kachelecke, x = Ost, y = Höhe, z = -Nord.
func _blocks(buildings: Array, corner: Vector2) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for building: Dictionary in buildings:
		var ring := PackedVector2Array()
		for point: Array in building.footprint:
			ring.append(Vector2(point[0], point[1]) - corner)
		var low: float = building.ground_height_m
		var high: float = low + building.lod1.height_m
		for i in ring.size():
			var p := ring[i]
			var q := ring[(i + 1) % ring.size()]
			var normal := Vector3(q.y - p.y, 0, q.x - p.x).normalized()
			var first := vertices.size()
			vertices.append_array([Vector3(p.x, low, -p.y), Vector3(p.x, high, -p.y), Vector3(q.x, high, -q.y), Vector3(q.x, low, -q.y)])
			normals.append_array([normal, normal, normal, normal])
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
		var roof := vertices.size()
		for p in ring:
			vertices.append(Vector3(p.x, high, -p.y))
			normals.append(Vector3.UP)
		var triangles := Geometry2D.triangulate_polygon(ring)
		if triangles.is_empty():
			_fail("%s: Grundriss lässt sich nicht zerlegen" % building.id)
		for t in range(0, triangles.size(), 3):
			var a := triangles[t]
			var b := triangles[t + 1]
			var c := triangles[t + 2]
			if (ring[b] - ring[a]).cross(ring[c] - ring[a]) > 0.0:
				var swap := b
				b = c
				c = swap
			indices.append_array([roof + a, roof + b, roof + c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _vehicle(vehicle: Dictionary, cabs: Dictionary) -> void:
	var model := _source.path_join("geometry").path_join(vehicle.visual.scene.get_basename() + ".glb")
	var builders := {}      # Fahrerstand -> Bauer
	for entry: Dictionary in vehicle.cabs:
		var cab: Dictionary = cabs[entry.cab_id]
		var builder := _desk(cab)
		builder.fit(vehicle.doors.filter(func(door: Dictionary) -> bool: return door.body_id == vehicle.bodies[0].id))
		builders[entry.cab_id] = builder
	var scene: Node3D
	if FileAccess.file_exists(model):
		var made := ModelVehicle.new()
		made.own_cockpit = not builders.values().any(func(builder: PlaceholderCab) -> bool: return builder is CombinoErfurtCab)
		scene = made.build(vehicle, model, _material, _attach, _fail)
	else:
		scene = PlaceholderVehicle.new().build(vehicle, _material, _attach)
	var walls := {}      # Fahrerstand -> Innenkontur, gemessen, solange das Modell noch da ist
	if scene:
		for entry: Dictionary in vehicle.cabs:
			walls[entry.cab_id] = PlaceholderCab.outline(scene, cabs[entry.cab_id].eye.position_m[2] - 0.70)
			if builders[entry.cab_id] is CombinoErfurtCab and entry.position == "front":
				# Sitz, Wände und Gehäuse gehören zum Wagen. Die App blendet das Gehäuse aus, sobald der Fahrerstand eingehängt ist.
				var place := builders[entry.cab_id] as CombinoErfurtCab
				var body: String = vehicle.visual.body_nodes[vehicle.bodies[0].id]
				var seat := place.surroundings(_material, walls[entry.cab_id], PlaceholderCab.windscreen(scene))
				var outside := place.from_outside(_material, walls[entry.cab_id])
				_attach(scene, body + "/Fahrerplatz", seat)
				_attach(scene, body + "/PultAussen", outside)
				_further_seats(scene, vehicle, seat, outside)
		_look_inside(scene, vehicle, FileAccess.file_exists(model))
		_scene(scene, vehicle.visual.scene)
	for entry: Dictionary in vehicle.cabs:
		var cab: Dictionary = cabs[entry.cab_id]
		_scene(builders[entry.cab_id].build(cab, _material, _attach, walls.get(entry.cab_id, PackedVector2Array())), cab.scene)


## Standpunkt der Fahrgastkamera als Knoten „Fahrgastblick“ im ersten Kasten, daran die Bodenhöhen im Gang alle 0,1 m. Ein Modell, durch dessen Verkleidung man nach draußen
## sieht, bricht den Bau ab.
func _look_inside(scene: Node3D, vehicle: Dictionary, whole: bool) -> void:
	var saloon := Saloon.new(scene)
	var eye := saloon.eye(ModelVehicle.CAB_M, vehicle.bodies[0].length_m.value)
	if eye != Vector3.INF:
		var place := Marker3D.new()
		place.position = eye
		place.set_meta(&"boden", saloon.aisle(vehicle.length_m.value))
		_attach(scene, String(vehicle.visual.body_nodes[vehicle.bodies[0].id]) + "/Fahrgastblick", place)
	if not whole:
		return
	var count: int = vehicle.get("coupling", {}).get("count", 1)
	var unit: float = vehicle.length_m.value / count
	for k in count:      # zwischen zwei gekuppelten Wagen ist draußen
		var holes := saloon.holes(unit * k + ModelVehicle.CAB_M + ModelVehicle.COUPLER_M / 2.0, unit * (k + 1) - 1.0 - ModelVehicle.COUPLER_M / 2.0)
		if holes:
			_fail("%s: Verkleidung innen nicht dicht, %d Blicke aus dem Gang gehen ins Freie, zum Beispiel von %s nach %s" % [vehicle.id, holes.size(), holes[0][0], holes[0][1]])


## Auch der Fahrerplatz der hinteren Wagen eines gekuppelten Zugs ist eingerichtet. Ihr Kasten beginnt hinter der Kuppelebene.
func _further_seats(scene: Node3D, vehicle: Dictionary, seat: MeshInstance3D, outside: MeshInstance3D) -> void:
	for part: MeshInstance3D in [seat, outside]:
		part.visibility_range_end = SEAT_REACH_M
	var count: int = vehicle.get("coupling", {}).get("count", 1)
	var of_unit: int = vehicle.bodies.size() / count
	var nose := func(body: int) -> float: return (scene.get_node(vehicle.visual.body_nodes[vehicle.bodies[body].id] + "/Kasten") as MeshInstance3D).get_aabb().position.z
	for unit in range(1, count):
		var into: String = vehicle.visual.body_nodes[vehicle.bodies[unit * of_unit].id]
		var behind := Vector3(0, 0, nose.call(unit * of_unit) - nose.call(0))
		for part: MeshInstance3D in [seat, outside]:
			var copy := part.duplicate() as MeshInstance3D
			copy.position += behind
			_attach(scene, into + "/" + part.name, copy)


func _desk(cab: Dictionary) -> PlaceholderCab:
	match cab.get("desk", "standard"):
		"forcity_plus":
			return ForcityCab.new()
		"combino_erfurt":
			return CombinoErfurtCab.new()
	if String(cab.get("vehicle_id", "")).begins_with("vh-tramlink"):
		return TramlinkCab.new()
	if cab.get("vehicle_id", "") in ["vh-combino-potsdam", "vh-combino-xl-potsdam"]:
		return CombinoPotsdamCab.new()
	return PlaceholderCab.new()


func _attach(root: Node, path: String, node: Node) -> void:
	var parent := root
	var names := path.split("/")
	for i in names.size() - 1:
		if not parent.has_node(names[i]):
			var group := Node3D.new()
			group.name = names[i]
			parent.add_child(group)
			group.owner = root
		parent = parent.get_node(names[i])
	node.name = names[-1]
	parent.add_child(node)
	node.owner = root


func _scene(root: Node, path: String) -> void:
	var scene := PackedScene.new()
	scene.pack(root)
	# Knotennummern sind zufällig und über die Skript-API nicht setzbar, deshalb hier im gespeicherten Bündel.
	var bundle: Dictionary = scene.get("_bundled")
	var number := {}
	for id: int in bundle.node_ids:
		number[id] = number.size() + 1
	var renumber := func(ids: PackedInt32Array) -> PackedInt32Array:
		return PackedInt32Array(Array(ids).map(func(id: int) -> int: return number.get(id, id)))
	bundle.node_ids = renumber.call(bundle.node_ids)
	bundle.id_paths = Array(bundle.id_paths).map(renumber)
	scene.set("_bundled", bundle)
	_save(scene, path)
	root.free()


## Der Index muss zu den Dateien passen, denn die Budgetprüfung rechnet nur mit dem Index.
func _verify(city: Dictionary) -> void:
	for chunk: Dictionary in city.chunks:
		for asset: Dictionary in chunk.assets:
			_measure(asset)
		for group: Dictionary in chunk.instances:
			var file := FileAccess.open(_work.path_join(group.path), FileAccess.READ)
			if file == null or file.get_length() != int(group.count) * 48:
				_fail("%s fehlt oder passt nicht zu %d Instanzen" % [group.path, group.count])
	for cluster: Dictionary in city.clusters:
		_measure(cluster.asset)
	for path in _signal_paths():
		if not load(_work.path_join(path)) is Mesh:
			_fail("%s fehlt oder ist kein Mesh" % path)
	for name in DirAccess.get_files_at(_source.path_join("vehicles")):
		var vehicle := _read("vehicles/" + name)
		var names: Array = vehicle.visual.body_nodes.values() + vehicle.visual.bogie_nodes.values()
		for group: Variant in vehicle.visual.get("part_nodes", {}).values():
			for item: Variant in (group.values() if group is Dictionary else [group]):
				for path: Variant in item:
					names.append_array(path if path is Array else [path])
		_nodes(vehicle.visual.scene, names)
	for name in DirAccess.get_files_at(_source.path_join("cabs")):
		var cab := _read("cabs/" + name)
		_nodes(cab.scene, (cab.controls + cab.instruments).map(func(item: Dictionary) -> String: return item.node))


func _measure(asset: Dictionary) -> void:
	var resource := load(_work.path_join(asset.path))
	var triangles := 0
	var surfaces := 0
	if resource is Mesh:
		surfaces = resource.get_surface_count()
		for i in surfaces:
			var arrays: Array = resource.surface_get_arrays(i)
			var used: int = arrays[Mesh.ARRAY_INDEX].size() if arrays[Mesh.ARRAY_INDEX] else arrays[Mesh.ARRAY_VERTEX].size()
			@warning_ignore("integer_division")
			triangles += used / 3
	elif resource is ArrayOccluder3D:
		@warning_ignore("integer_division")
		triangles = resource.indices.size() / 3
	else:
		_fail("%s fehlt oder ist weder Mesh noch Verdeckungskörper" % asset.path)
		return
	if triangles != int(asset.triangles) or surfaces != int(asset.surfaces):
		_fail("%s hat %d Dreiecke und %d Flächen, im Index stehen %d und %d" % [asset.path, triangles, surfaces, asset.triangles, asset.surfaces])


func _nodes(path: String, names: Array) -> void:
	var scene := load(_work.path_join(path)) as PackedScene
	if scene == null:
		_fail("%s fehlt" % path)
		return
	var root := scene.instantiate()
	for name: String in names:
		if not root.has_node(name):
			_fail("%s: Knoten %s fehlt" % [path, name])
	root.free()


func _overlay(folder: String, prefix: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for path in _list(folder, prefix):
		DirAccess.make_dir_recursive_absolute(_work.path_join(path).get_base_dir())
		DirAccess.copy_absolute(folder.path_join(path), _work.path_join(path))


## Pakete enthalten nur Daten. Ein Skript in einer Szene oder Ressource bricht den Bau ab.
func _reject_scripts(resource: Resource, path: String) -> void:
	if resource == null:
		_fail("%s lässt sich nicht laden" % path)
		return
	var nested := {}
	_collect(resource, nested)
	for part: Resource in nested:
		if part is Script or part.get_script() != null:
			_fail("%s enthält ein Skript" % path)


## Sammelt eine Ressource und alles, was in ihr gespeichert ist, in fester Reihenfolge.
func _collect(value: Variant, found: Dictionary) -> void:
	if value is Resource:
		if found.has(value):
			return
		found[value] = found.size()
		for property: Dictionary in value.get_property_list():
			if property.usage & PROPERTY_USAGE_STORAGE:
				_collect(value.get(property.name), found)
	elif value is Array:
		for item: Variant in value:
			_collect(item, found)
	elif value is Dictionary:
		for key: Variant in value:
			_collect(value[key], found)


func _list(folder: String, prefix: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var names := DirAccess.get_files_at(folder.path_join(prefix))
	names.sort()
	for name in names:
		out.append(prefix.path_join(name))
	var folders := DirAccess.get_directories_at(folder.path_join(prefix))
	folders.sort()
	for name in folders:
		out.append_array(_list(folder, prefix.path_join(name)))
	return out


## Ein Pack je Fernansicht-Feld (1 km²), alles Gemeinsame ins Hauptpack. So lädt ein Update nur geänderte Felder.
## Das scharfe Luftbild liegt daneben in eigenen Packs, weil es über die Hälfte der Größe ausmacht.
func _pack(target: String, city: Dictionary) -> void:
	var field := {}
	for cluster: Dictionary in city.clusters:
		field["clusters/" + cluster.id] = cluster.id
		for id: String in cluster.chunk_ids:
			field["chunks/" + id] = cluster.id
	var groups := {"": []}
	for path in _list(_work, ""):
		var id: String = field.get("/".join(path.split("/").slice(0, 2)), "")
		groups.get_or_add(id + "-luftbild" if path.get_file() == "luftbild.res" else id, []).append([path, _work.path_join(path)])
	for path: String in _sharp:
		groups.get_or_add(field.get("/".join(path.split("/").slice(0, 2)), "") + "-luftbild", []).append([path, _sharp[path]])
	for id: String in groups:
		var file := target if id == "" else "%s.%s.pck" % [target.get_basename(), id.trim_prefix("-")]
		var packer := PCKPacker.new()
		if packer.pck_start(file) != OK:
			_fail("%s nicht anlegbar" % file.get_file())
			continue
		for pair: Array in groups[id]:
			if packer.add_file("res://" + _prefix + pair[0], pair[1]) != OK:
				_fail("%s nicht gepackt" % pair[0])
		if packer.flush() != OK:
			_fail("%s nicht geschrieben" % file.get_file())
