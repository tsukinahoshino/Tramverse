extends RefCounted
## Himmel, Sonne und Mond, Dunst, Bildwirkung, Niederschlag und die globalen Wetterwerte der Shader, aus Betriebstag,
## Uhrzeit und Wetter. Sonnenstand nach TvSun, die Farben sind abgestimmt, nicht gemessen.

## Bewölkung, Sonnenanteil, Streulicht, Graustufe, Dunst je Meter, Nässe, Schnee
const WEATHER := {
	&"clear": [0.16, 1.0, 1.0, 0.0, 0.0011, 0.0, 0.0],
	&"cloudy": [0.72, 0.32, 1.10, 0.55, 0.0008, 0.0, 0.0],
	&"rain": [1.0, 0.06, 0.95, 0.85, 0.0032, 1.0, 0.0],
	&"snow": [1.0, 0.10, 1.10, 0.70, 0.0048, 0.2, 1.0],
	&"frost": [0.22, 0.90, 1.08, 0.12, 0.0014, 0.0, 0.0],
	&"fog": [0.80, 0.14, 1.05, 0.90, 0.020, 0.35, 0.0]}
const MOON_AZIMUTH := 140.0
const MOON_ELEVATION := 34.0

var night := 0.0
## Helligkeit laut Einstellungen, 1 ist normal.
var brightness := 1.0:
	set(value):
		brightness = value
		_environment.tonemap_exposure = _exposure * brightness
var sun_elevation := 30.0

var _world: Node3D
var _sun: DirectionalLight3D
var _environment := Environment.new()
var _sky := ShaderMaterial.new()
var _lat := 52.41
var _lon := 12.55
var _date := ""
var _second := -1000.0
var _weather := &""
var _quality := 1
var _exposure := 1.0
var _drops: CPUParticles3D
var _drop_look: StandardMaterial3D


func setup(world: Node3D, origin_east_m: float, origin_north_m: float) -> void:
	_world = world
	var place := TvSun.place(origin_east_m, origin_north_m)
	_lat = place.x
	_lon = place.y
	_sun = DirectionalLight3D.new()
	_sun.shadow_bias = 0.05
	_sun.shadow_normal_bias = 1.2
	world.add_child(_sun)
	_sky.shader = load("res://systems/rendering/shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_environment.ambient_light_sky_contribution = 0.6
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.tonemap_white = 6.0
	_environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_environment.glow_intensity = 0.5
	_environment.glow_bloom = 0.0
	_environment.glow_hdr_threshold = 1.05
	_environment.fog_enabled = true
	_environment.ssao_radius = 1.2
	_environment.ssao_intensity = 1.7
	var holder := WorldEnvironment.new()
	holder.environment = _environment
	world.add_child(holder)
	update("2026-06-21", 12.0 * 3600.0, &"clear", true)


func environment() -> Environment:
	return _environment


## Neu gerechnet wird nur, wenn sich Tag oder Wetter ändern oder die Sonne merklich weitergewandert ist.
func update(date: String, second: float, weather: StringName, force := false) -> void:
	if date == "":
		date = _date
	if not force and date == _date and weather == _weather and absf(second - _second) < 30.0:
		return
	var new_weather := weather != _weather
	_date = date
	_second = second
	_weather = weather
	var look: Array = WEATHER.get(weather, WEATHER[&"clear"])
	var grey: float = look[3]
	var sun := TvSun.position(date, second, _lat, _lon)
	sun_elevation = sun.x
	var day := smoothstep(-3.0, 9.0, sun.x)
	var dusk := (1.0 - smoothstep(1.0, 9.0, sun.x)) * smoothstep(-8.0, -1.0, sun.x)
	night = 1.0 - smoothstep(-5.0, 2.5, sun.x)
	var to_sun := _direction(sun.y, sun.x)

	# Sonne am Tag, Mond in der Nacht; dazwischen ist es kurz ohne gerichtetes Licht.
	var sun_energy: float = 2.3 * smoothstep(-1.0, 11.0, sun.x) * look[1]
	var moon := smoothstep(-4.0, -8.0, sun.x) * (1.0 - grey * 0.75)
	if moon > 0.0:
		_point(_direction(MOON_AZIMUTH, MOON_ELEVATION))
		_sun.light_color = Color(0.55, 0.66, 0.92)
		_sun.light_energy = 0.14 * moon
	else:
		_point(to_sun)
		_sun.light_color = Color(1.0, 0.56, 0.30).lerp(Color(1.0, 0.945, 0.865), smoothstep(-2.0, 25.0, sun.x))
		_sun.light_energy = sun_energy
	_shadows()

	var zenith := Color(0.006, 0.010, 0.028).lerp(Color(0.17, 0.39, 0.84), day).lerp(Color(0.19, 0.25, 0.46), dusk * 0.75)
	var horizon := Color(0.040, 0.050, 0.080).lerp(Color(0.72, 0.79, 0.86), day).lerp(Color(0.93, 0.57, 0.36), dusk * (1.0 - grey))
	var light := lerpf(0.09, 1.0, day)
	zenith = zenith.lerp(Color(0.48, 0.52, 0.58) * light, grey)
	horizon = horizon.lerp(Color(0.66, 0.69, 0.72) * light, grey)
	var cloud := Color(1.0, 0.99, 0.97).lerp(Color(1.0, 0.66, 0.45), dusk * 0.8) * lerpf(0.10, 1.0, day)
	cloud = cloud.lerp(Color(0.60, 0.63, 0.67) * light, grey)
	_sky.set_shader_parameter("zenith", zenith)
	_sky.set_shader_parameter("horizon", horizon)
	_sky.set_shader_parameter("below", Color(0.36, 0.39, 0.33) * lerpf(0.08, 1.0, day))
	_sky.set_shader_parameter("sun_direction", to_sun)
	_sky.set_shader_parameter("sun_colour", Color(1.0, 0.62, 0.34).lerp(Color(1.0, 0.95, 0.86), smoothstep(0.0, 20.0, sun.x)))
	_sky.set_shader_parameter("sun_strength", (1.0 - grey) * smoothstep(-2.0, 1.0, sun.x))
	_sky.set_shader_parameter("moon_direction", _direction(MOON_AZIMUTH, MOON_ELEVATION))
	_sky.set_shader_parameter("moon_strength", night * (1.0 - grey))
	_sky.set_shader_parameter("cloudiness", look[0])
	_sky.set_shader_parameter("cloud_colour", cloud)
	# Sterne erst, wenn der Himmel wirklich dunkel ist.
	_sky.set_shader_parameter("stars", (1.0 - smoothstep(-11.0, -6.0, sun.x)) * (1.0 - look[0]) * (1.0 - grey))
	_sky.set_shader_parameter("drift", fmod(second / 900.0, 100.0))

	var ambient := Color(0.23, 0.27, 0.38).lerp(Color(0.82, 0.85, 0.89), day).lerp(Color(0.72, 0.62, 0.66), dusk * 0.6)
	_environment.ambient_light_color = ambient.lerp(Color(0.78, 0.80, 0.84) * lerpf(0.25, 1.0, day), grey)
	_environment.ambient_light_energy = 0.85 * lerpf(1.0, 1.45, grey * day) * look[2]
	# In der Dämmerung nimmt der Dunst auch Himmelsblau an, sonst liegt ein oranger Schleier über allem.
	_environment.fog_light_color = horizon.lerp(zenith, 0.45 * dusk * (1.0 - grey))
	_environment.fog_light_energy = 1.0
	_environment.fog_density = look[4]
	_environment.fog_aerial_perspective = 0.0 if grey > 0.5 else 0.75
	_environment.fog_sky_affect = 0.95 if weather == &"fog" else (0.35 if grey > 0.6 else 0.0)
	_exposure = lerpf(1.45, 1.22, day)
	_environment.tonemap_exposure = _exposure * brightness

	RenderingServer.global_shader_parameter_set(&"tv_night", night)
	RenderingServer.global_shader_parameter_set(&"tv_wetness", look[5])
	RenderingServer.global_shader_parameter_set(&"tv_snow", look[6])
	RenderingServer.global_shader_parameter_set(&"tv_frost", 1.0 if weather == &"frost" else 0.0)
	if new_weather:
		_precipitation()


## Azimut und Höhe in eine Richtung in Godot-Koordinaten (x Ost, y oben, z Süd).
static func _direction(azimuth_deg: float, elevation_deg: float) -> Vector3:
	var a := deg_to_rad(azimuth_deg)
	var e := deg_to_rad(elevation_deg)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


func _point(from: Vector3) -> void:
	_sun.basis = Basis.looking_at(-from, Vector3.UP if absf(from.y) < 0.99 else Vector3.RIGHT)


func _shadows() -> void:
	# Im OpenGL-Renderer zeichnet Godot ein schattenwerfendes Licht in einem zweiten Durchgang dazu; die Szene
	# wird dadurch deutlich heller als unter Vulkan. Deshalb dort ohne Schatten.
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_sun.shadow_enabled = _quality > 0 and not compatibility and _sun.light_energy > 0.05
	_sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_ORTHOGONAL,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][_quality]
	_sun.directional_shadow_max_distance = [40.0, 70.0, 130.0, 220.0][_quality]
	_sun.shadow_blur = 1.0


func set_quality(level: int) -> void:
	_quality = level
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 4096][level], true)
	_environment.glow_enabled = level >= 1
	_environment.ssao_enabled = level >= 2      # der Mobile-Renderer kann kein SSAO und ignoriert das
	_environment.ssil_enabled = level >= 3 and RenderingServer.get_current_rendering_method() == "forward_plus"
	if _world:
		update(_date, _second, _weather, true)
		_precipitation()


func _precipitation() -> void:
	if _drops:
		_drops.queue_free()
		_drops = null
	if _weather != &"rain" and _weather != &"snow":
		return
	var snow := _weather == &"snow"
	_drops = CPUParticles3D.new()
	_drops.amount = [300, 600, 1100, 2000][_quality]
	_drops.lifetime = 4.0 if snow else 0.9
	_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_drops.emission_box_extents = Vector3(16, 1, 16)
	_drops.direction = Vector3.DOWN
	_drops.spread = 12.0 if snow else 3.0
	_drops.gravity = Vector3.ZERO
	_drops.initial_velocity_min = 2.0 if snow else 13.0
	_drops.initial_velocity_max = 3.0 if snow else 16.0
	_drops.local_coords = false
	var flake := BoxMesh.new()
	flake.size = Vector3(0.035, 0.035, 0.035) if snow else Vector3(0.008, 0.42, 0.008)
	_drop_look = StandardMaterial3D.new()
	_drop_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_look.albedo_color = Color(1, 1, 1, 0.9) if snow else Color(0.80, 0.86, 0.95, 0.30)
	_drop_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = _drop_look
	_drops.mesh = flake
	_world.add_child(_drops)


## Der Niederschlag folgt der Kamera. Aus dem Fahrerstand fällt er erst vor der Scheibe, im Fahrgastraum gar nicht.
func follow(camera: Camera3D, view: StringName) -> void:
	if _drops == null:
		return
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	_drops.global_position = camera.global_position + ahead.normalized() * (18.0 if view == &"cab" else 5.0) + Vector3(0, 7, 0)
	_drops.visible = view != &"passenger"
	# Ohne eigenes Licht wären Flocken und Tropfen nachts grell.
	var bright := lerpf(1.0, 0.28, night)
	var colour := Color(bright, bright, bright, 0.9) if _weather == &"snow" else Color(0.80 * bright, 0.86 * bright, 0.95 * bright, 0.30)
	if _drop_look and _drop_look.albedo_color != colour:
		_drop_look.albedo_color = colour
