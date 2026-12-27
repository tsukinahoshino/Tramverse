extends RefCounted
## Ersetzt die Materialien aus den Stadtpaketen durch die Shader der App. Erkannt wird am Dateinamen des Materials,
## den tools/godot/build_assets.gd vergibt. Die Pakete selbst bleiben reine Daten.

const TEXTURES := "res://systems/rendering/materials/textures/"
const SHADERS := "res://systems/rendering/shaders/"
const GROUND := ["asphalt", "kopfstein", "gehweg", "beton", "schotter", "rasen"]

var _made := {}
var _cache := {}       # [Pfad des Originals, Stadt?] -> Ersatz oder null
var _strips: Array[StandardMaterial3D] = []       # Deckenleuchten
var _night := 0.0
var _power := 1.0


func shader(name: String) -> ShaderMaterial:
	if not _made.has(name):
		var material := ShaderMaterial.new()
		material.shader = load(SHADERS + name + ".gdshader")
		_made[name] = material
	return _made[name]


## Fotos liegen als .webp vor (photo_textures.py), Gerechnetes als .png (make_textures.py).
static func texture(name: String) -> Texture2D:
	var path := TEXTURES + name
	return load(path + (".webp" if ResourceLoader.exists(path + ".webp") else ".png"))


## Schotterbett mit Schwellen für track_details.gd.
func trackbed() -> ShaderMaterial:
	return _with_textures("trackbed", ["schotter", "beton"])


## Bäume, Sträucher und Gras. picture: Blattwerk mit Deckkraft.
func foliage(picture: String, sway_m: float) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = load(SHADERS + "foliage.gdshader")
	made.set_shader_parameter("picture", texture(picture))
	made.set_shader_parameter("sway_m", sway_m)
	return made


func bark() -> ShaderMaterial:
	return _with_textures("bark", ["rinde"])


func _with_textures(name: String, materials: Array) -> ShaderMaterial:
	var made := shader(name)
	for material: String in materials:
		made.set_shader_parameter(material + "_farbe", texture(material + "_farbe"))
		made.set_shader_parameter(material + "_relief", texture(material + "_relief"))
	return made


## Alle Netze unter root. weathered: Stadtkacheln mit Wetter, sonst Fahrzeuge und Fahrerstände.
func adopt(root: Node, weathered: bool) -> void:
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.append(root)
	for node: MeshInstance3D in nodes:
		if node.mesh == null:
			continue
		for i in node.mesh.get_surface_count():
			var original := node.mesh.surface_get_material(i)
			if original == null:
				continue
			var key := [original.resource_path, weathered]
			if original.resource_path == "":
				continue
			if not _cache.has(key):
				_cache[key] = _city(original) if weathered else _vehicle(original)
			if _cache[key]:
				node.set_surface_override_material(i, _cache[key])


func _city(original: Material) -> Material:
	var name := original.resource_path.get_file().get_basename()
	match name:
		"belag":
			return _with_textures("ground", GROUND)
		"wand":
			return _with_textures("facade", ["putz", "klinker", "platte"])
		"farbe":
			return shader("paint")
		"schiene":
			return shader("rail")
		"fahrdraht":
			if original is StandardMaterial3D:
				shader("wire").set_shader_parameter("cross_section", (original as StandardMaterial3D).albedo_texture)
				return shader("wire")
	if not name.begins_with("luftbild") or not original is StandardMaterial3D:
		return null
	var photo := original as StandardMaterial3D
	var made := ShaderMaterial.new()
	made.shader = load(SHADERS + "photo.gdshader")
	made.set_shader_parameter("photo", photo.albedo_texture)
	for name_of: String in ["asphalt", "rasen"]:
		made.set_shader_parameter(name_of + "_farbe", texture(name_of + "_farbe"))
		made.set_shader_parameter(name_of + "_relief", texture(name_of + "_relief"))
	return made


func _vehicle(original: Material) -> Material:
	if not original is StandardMaterial3D:
		return null
	var name := original.resource_path.get_file().get_basename()
	if name == "innen":      # nur der Fahrgastraum, das Pult nutzt "farbe" und bleibt dunkel
		return shader("interior")
	if not name in ["lack", "glas", "farbe", "licht-innen"]:
		return null
	var made := original.duplicate() as StandardMaterial3D
	match name:
		"lack":
			made.roughness = 0.24
			made.metallic_specular = 0.6
			made.clearcoat_enabled = true
			made.clearcoat = 0.6
			made.clearcoat_roughness = 0.06
		"glas":
			made.albedo_color = Color(0.07, 0.10, 0.12, 0.24)
			made.roughness = 0.015
			made.metallic = 0.15
			made.metallic_specular = 0.9
		"farbe":
			made.roughness = 0.62
			made.metallic_specular = 0.22
		"licht-innen":
			_strips.append(made)
			_light(made)
	return made


## Nachts strahlen die Deckenleuchten der Wagen heller. Den Fahrgastraum regelt sein Shader über tv_night.
func set_night(night: float) -> void:
	_night = night
	for material in _strips:
		_light(material)


## Fällt der Strom aus, brennt im Fahrgastraum nur noch das Notlicht. share: 1 volles Licht.
func set_power(share: float) -> void:
	if share == _power:
		return
	_power = share
	shader("interior").set_shader_parameter("power", share)
	set_night(_night)


## Auch Wagen, die erst nachts dazukommen, brauchen den Stand der Dunkelheit.
func _light(material: StandardMaterial3D) -> void:
	material.emission_energy_multiplier = lerpf(0.6, 1.5, _night) * _power
