extends RefCounted
## Schienen, Fahrleitungsmasten mit Laternen, Bordsteine und Haltestellendächer entlang des Gleisgraphen, als MultiMesh
## je Rasterfeld. Alles ist Darstellung nach Regeln: Wo Masten, Borde und Dächer in Wirklichkeit stehen, ist nicht belegt.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const CELL_M := 128.0
const HASH_M := 8.0
const MAST_EVERY_M := 30.0
const MAST_OUT_M := 2.7
const KERB_OUT_M := 1.35
const PLATFORM_EDGE_M := 1.25
## Schotterbett auf besonderem Bahnkörper: halbe Breite und Höhe über der Achse. Die Oberfläche kennt OSM dort meist nicht.
const BED_HALF_M := 1.42
const BED_LIFT_M := 0.017
const STEEL_BRIGHT := Color(0.74, 0.74, 0.76)
const STEEL_WORN := Color(0.52, 0.50, 0.48)
const RUST := Color(0.23, 0.17, 0.13)
const GROOVE := Color(0.11, 0.09, 0.08)
const MAST_GREY := Color(0.30, 0.33, 0.35, 0.0)
const BULB := Color(1.0, 0.84, 0.58, 0.5)

var _track: TvTrackApi
var _map: TvMapApi
var _world: Node3D
## Gleisachsen in einem Raster: Feld -> Punkte (Ost, Nord)
var _axes := {}
var _houses := {}
var _platform_points := {}
var _masts := {}
var _crossed := {}          # Segment -> [von, bis] der Straßen- und Fußgängerquerungen
var _instances := {}        # [Art, Feld] -> Array[Transform3D]
var _kits := {}             # [Art, Feld] -> MeshTools, durchgehende Profile
var _groups := {}           # Art -> Array[GeometryInstance3D]
var _gauge := 1.435


func build(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D, surfaces: Surfaces) -> void:
	_track = track
	_map = map
	_world = world
	for row in city.rows("SELECT gauge_mm FROM track_info"):
		_gauge = row.gauge_mm / 1000.0
	var segments := city.rows("SELECT id, track_body, surface FROM segment ORDER BY idx")
	var wired := {}
	for row in city.rows("SELECT DISTINCT segment_id FROM overhead WHERE kind != 'none'"):
		wired[row.segment_id] = true
	for row in city.rows("SELECT t.segment_id, t.from_m, t.to_m FROM crossing_track t JOIN crossing c ON c.id = t.crossing_id WHERE c.kind IN ('road', 'pedestrian')"):
		_crossed.get_or_add(row.segment_id, []).append([row.from_m, row.to_m])
	_index_axes()
	_index_houses(city)
	var platforms := city.rows("SELECT p.id, p.side, p.travel, s.segment_id, s.from_m, s.to_m FROM platform p JOIN platform_span s ON s.platform_id = p.id ORDER BY p.id, s.seq")
	_index_platforms(platforms)
	_rails()
	for row in segments:
		var index := track.segment_index(row.id)
		if wired.has(row.id):
			_mast_row(index)
		if row.track_body == "separate" or row.surface == "grass":
			_kerb_row(index, row.id)
		if row.track_body != "street" and row.surface in ["unknown", "ballast"]:
			_bed_row(index, row.id)
	_shelters(platforms)
	_commit(surfaces)


## Kein Gleis näher als reach (Meter) an diesem Punkt.
func clear_of_track(at: Vector2, reach: float) -> bool:
	return _near(_axes, at, reach) == false


func track_within(at: Vector2, reach: float) -> bool:
	return _near(_axes, at, reach)


## Achspunkte (Ost, Nord) in diesem Rechteck, etwa einer je Meter Gleis.
func axes_in(area: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var first := Vector2i((area.position / HASH_M).floor())
	var last := Vector2i((area.end / HASH_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for point: Vector2 in _axes.get(Vector2i(x, y), []):
				if area.has_point(point):
					out.append(point)
	return out


func clear_of_platforms(at: Vector2, reach: float) -> bool:
	return not _near(_platform_points, at, reach)


## Liegt der Punkt in einem Haus oder näher als margin an dessen Wand?
func in_house(at: Vector2, margin := 0.0) -> bool:
	for offset: Vector2 in [Vector2.ZERO, Vector2(margin, 0), Vector2(-margin, 0), Vector2(0, margin), Vector2(0, -margin)]:
		var point := at + offset
		for ring: PackedVector2Array in _houses.get(Vector2i((point / 16.0).floor()), []):
			if Geometry2D.is_point_in_polygon(point, ring):
				return true
		if margin == 0.0:
			break
	return false


static func _near(grid: Dictionary, at: Vector2, reach: float) -> bool:
	var key := Vector2i((at / HASH_M).floor())
	var span := ceili(reach / HASH_M)
	for dx in range(-span, span + 1):
		for dy in range(-span, span + 1):
			for point: Vector2 in grid.get(key + Vector2i(dx, dy), []):
				if point.distance_squared_to(at) < reach * reach:
					return true
	return false


static func _file(grid: Dictionary, at: Vector2, size := HASH_M) -> void:
	grid.get_or_add(Vector2i((at / size).floor()), []).append(at)


func _sample(segment: int, metres: PackedFloat64Array) -> PackedFloat64Array:
	var query := PackedFloat64Array()
	for metre in metres:
		query.append_array([segment, metre])
	return _track.sample(query)


func _index_axes() -> void:
	for segment in _track.segment_count():
		var length := _track.segment_length_m(segment)
		var metres := PackedFloat64Array()
		for i in ceili(length) + 1:
			metres.append(minf(i, length))
		var rows := _sample(segment, metres)
		for i in metres.size():
			_file(_axes, Vector2(rows[i * TvTrackApi.SAMPLE_STRIDE], rows[i * TvTrackApi.SAMPLE_STRIDE + 1]))


func _index_houses(city: TvCityPackage) -> void:
	for row in city.rows("SELECT footprint FROM building"):
		var ring := PackedVector2Array()
		for point: Array in JSON.parse_string(row.footprint):
			ring.append(Vector2(point[0], point[1]))
		var box := Rect2(ring[0], Vector2.ZERO)
		for point in ring:
			box = box.expand(point)
		var first := Vector2i((box.position / 16.0).floor())
		var last := Vector2i((box.end / 16.0).floor())
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				_houses.get_or_add(Vector2i(x, y), []).append(ring)


## Links von der Fahrt eines Segments (positive Richtung) in Ost/Nord.
static func _left(azimuth_deg: float) -> Vector2:
	var a := deg_to_rad(azimuth_deg)
	return Vector2(-cos(a), sin(a))


## Seite eines Bahnsteigs relativ zum Segment: +1 links, -1 rechts.
static func _platform_side(row: Dictionary) -> float:
	var side := 1.0 if row.side == "left" else -1.0
	return -side if row.travel == "backward" else side


func _index_platforms(platforms: Array[Dictionary]) -> void:
	for row in platforms:
		var segment := _track.segment_index(row.segment_id)
		var metres := PackedFloat64Array()
		var count := maxi(1, ceili((row.to_m - row.from_m) / 1.0))
		for i in count + 1:
			metres.append(lerpf(row.from_m, row.to_m, float(i) / count))
		var rows := _sample(segment, metres)
		for i in metres.size():
			var k := i * TvTrackApi.SAMPLE_STRIDE
			var here := Vector2(rows[k], rows[k + 1])
			var out := _left(rows[k + 3]) * _platform_side(row)
			for reach: float in [PLATFORM_EDGE_M + 0.3, PLATFORM_EDGE_M + 1.4]:
				_file(_platform_points, here + out * reach)


func _add(kind: String, at: Vector3, transform: Transform3D) -> void:
	_instances.get_or_add([kind, Vector2i((Vector2(at.x, at.z) / CELL_M).floor())], []).append(transform)


func _world_point(at: Vector2, height: float) -> Vector3:
	return _map.to_world(at.x, at.y, height)


## Stützstellen: in engen Bögen dichter, damit die Sehnen höchstens 4 mm abweichen.
func _stations(segment: int) -> PackedFloat64Array:
	var length := _track.segment_length_m(segment)
	var metres := PackedFloat64Array([0.0])
	var at := 0.0
	while at < length - 0.001:
		var bend := absf(_sample(segment, PackedFloat64Array([minf(at + 0.5, length)]))[5])
		var step := 6.0 if bend < 0.0001 else clampf(sqrt(8.0 * 0.004 / bend), 0.6, 6.0)
		at = minf(at + step, length)
		metres.append(at)
	return metres


## Profil ab der Fahrkante (x = 0), nach außen positiv: Kopf, Rille und Leitlippe. [von, bis, Normale, Farbe]
const RAIL := [[Vector2(-0.052, 0.012), Vector2(-0.052, 0.036), Vector2(-1, 0), RUST], [Vector2(-0.052, 0.036), Vector2(-0.036, 0.036), Vector2(0, 1), STEEL_WORN],
	[Vector2(-0.036, 0.036), Vector2(-0.036, 0.024), Vector2(1, 0), RUST], [Vector2(-0.036, 0.024), Vector2(0.0, 0.024), Vector2(0, 1), GROOVE],
	[Vector2(0.0, 0.024), Vector2(0.0, 0.040), Vector2(-1, 0), STEEL_WORN], [Vector2(0.0, 0.040), Vector2(0.056, 0.040), Vector2(0, 1), STEEL_BRIGHT],
	[Vector2(0.056, 0.040), Vector2(0.056, 0.012), Vector2(1, 0), RUST]]
const KERB_GREY := Color(0.47, 0.465, 0.45, 0.0)
const KERB := [[Vector2(-0.075, 0.0), Vector2(-0.075, 0.10), Vector2(-1, 0), KERB_GREY], [Vector2(-0.075, 0.10), Vector2(0.075, 0.10), Vector2(0, 1), KERB_GREY],
	[Vector2(0.075, 0.10), Vector2(0.075, 0.0), Vector2(1, 0), KERB_GREY]]
const BED := [[Vector2(-BED_HALF_M, BED_LIFT_M), Vector2(BED_HALF_M, BED_LIFT_M), Vector2(0, 1), Color.WHITE]]


## Lage und Richtung nach rechts an jeder Stützstelle: [Punkt, rechts] in Weltkoordinaten.
func _spine(rows: PackedFloat64Array, count: int) -> Array[Array]:
	var out: Array[Array] = []
	for i in count:
		var k := i * TvTrackApi.SAMPLE_STRIDE
		var right := -_left(rows[k + 3])
		out.append([_map.to_world(rows[k], rows[k + 1], rows[k + 2]), Vector3(right.x, 0, -right.y)])
	return out


## Ein Stück Profil zwischen zwei Stützstellen. Nachbarstücke teilen sich die Kanten, deshalb bleibt es im Bogen geschlossen.
## UV: quer in m ab der Profilmitte, längs in m ab Segmentanfang.
func _sweep(kind: String, a: Array, b: Array, offset: float, mirror: float, profile: Array, from_m: float, to_m: float) -> void:
	var cell := Vector2i((Vector2(a[0].x, a[0].z) / CELL_M).floor())
	var centre := Vector3((cell.x + 0.5) * CELL_M, 0, (cell.y + 0.5) * CELL_M)
	var kit: MeshTools = _kits.get_or_add([kind, cell], MeshTools.new())
	for part: Array in profile:
		var p: Vector2 = part[0]
		var q: Vector2 = part[1]
		var points: Array[Vector3] = []
		for corner: Array in [[a, p], [a, q], [b, q], [b, p]]:
			points.append(corner[0][0] - centre + corner[0][1] * (offset + corner[1].x * mirror) + Vector3(0, corner[1].y, 0))
		var normal: Vector3 = (a[1] * part[2].x * mirror + Vector3(0, part[2].y, 0)).normalized()
		kit.triangle(points[0], points[1], points[2], normal, part[3], PackedVector2Array([Vector2(p.x, from_m), Vector2(q.x, from_m), Vector2(q.x, to_m)]))
		kit.triangle(points[0], points[2], points[3], normal, part[3], PackedVector2Array([Vector2(p.x, from_m), Vector2(q.x, to_m), Vector2(p.x, to_m)]))


## Zwei Schienen je Segment als durchgehendes Rillenprofil.
func _rails() -> void:
	for segment in _track.segment_count():
		var metres := _stations(segment)
		var spine := _spine(_sample(segment, metres), metres.size())
		for i in metres.size() - 1:
			for side: float in [1.0, -1.0]:
				_sweep("rail", spine[i], spine[i + 1], side * _gauge / 2.0, side, RAIL, metres[i], metres[i + 1])


## Schotter mit Schwellen, außer auf Querungen. Nur Darstellung, die Bauart ist nicht belegt.
func _bed_row(segment: int, id: String) -> void:
	var metres := _stations(segment)
	var spine := _spine(_sample(segment, metres), metres.size())
	for i in metres.size() - 1:
		var from := metres[i]
		var to := metres[i + 1]
		if not _crossed.get(id, []).any(func(span: Array) -> bool: return to > span[0] - 0.3 and from < span[1] + 0.3):
			_sweep("bed", spine[i], spine[i + 1], 0.0, 1.0, BED, from, to)


## Masten neben dem Gleis, möglichst rechts, nie zwischen zwei Gleisen, in einem Haus oder auf einem Bahnsteig.
func _mast_row(segment: int) -> void:
	var length := _track.segment_length_m(segment)
	var at := minf(10.0, length / 2.0)
	while at < length:
		var row := _sample(segment, PackedFloat64Array([at]))
		var axis := Vector2(row[0], row[1])
		var right := -_left(row[3])
		for side: float in [1.0, -1.0]:
			var spot := axis + right * side * MAST_OUT_M
			if not clear_of_track(spot, MAST_OUT_M - 0.45) or in_house(spot, 0.4) or not clear_of_platforms(spot, 1.6):
				continue
			if _near(_masts, spot, 14.0):
				break
			_file(_masts, spot)
			var toward := right * -side
			var x := Vector3(toward.x, 0, -toward.y)
			var basis := Basis(x, Vector3.UP, x.cross(Vector3.UP))
			var foot := _world_point(spot, row[2])
			_add("mast", foot, Transform3D(basis, foot))
			_add("pool", foot, Transform3D(Basis.IDENTITY, foot + x * -1.05 + Vector3(0, 0.07, 0)))
			break
		at += MAST_EVERY_M


static func _mast_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	kit.rod(Vector3.ZERO, Vector3(0, 6.4, 0), 0.09, MAST_GREY, 8)
	kit.rod(Vector3(0, 5.80, 0), Vector3(MAST_OUT_M, 5.80, 0), 0.032, MAST_GREY)
	kit.rod(Vector3(0, 6.32, 0), Vector3(MAST_OUT_M * 0.72, 5.82, 0), 0.010, MAST_GREY, 4)
	kit.rod(Vector3(MAST_OUT_M, 5.80, 0), Vector3(MAST_OUT_M, 5.52, 0), 0.010, MAST_GREY, 4)
	kit.rod(Vector3(0, 5.15, 0), Vector3(-0.9, 5.36, 0), 0.028, MAST_GREY)
	kit.box(Vector3(-1.05, 5.34, 0), Vector3(0.46, 0.11, 0.20), MAST_GREY)
	kit.box(Vector3(-1.05, 5.27, 0), Vector3(0.34, 0.035, 0.15), BULB)
	return kit.build(material)


## Bordstein am Rand eines besonderen Bahnkörpers, nicht zwischen den Gleisen, an Bahnsteigen oder Querungen.
func _kerb_row(segment: int, id: String) -> void:
	var metres := _stations(segment)
	var rows := _sample(segment, metres)
	var spine := _spine(rows, metres.size())
	for i in metres.size() - 1:
		var mid_m := (metres[i] + metres[i + 1]) / 2.0
		if _crossed.get(id, []).any(func(span: Array) -> bool: return mid_m > span[0] - 0.5 and mid_m < span[1] + 0.5):
			continue
		var k := i * TvTrackApi.SAMPLE_STRIDE
		var next := k + TvTrackApi.SAMPLE_STRIDE
		var a2 := Vector2(rows[k], rows[k + 1])
		var b2 := Vector2(rows[next], rows[next + 1])
		var across := -_left(rows[k + 3])
		for side: float in [-1.0, 1.0]:
			var axis := (a2 + b2) / 2.0
			var middle := axis + across * side * KERB_OUT_M
			# Liegt 90 cm weiter außen schon das nächste Gleis, ist dort die Mitte zwischen zwei Gleisen.
			if track_within(middle, 1.2) or track_within(axis + across * side * (KERB_OUT_M + 0.9), 1.2) \
					or not clear_of_platforms(middle, 1.2) or in_house(middle):
				continue
			_sweep("kerb", spine[i], spine[i + 1], side * KERB_OUT_M, 1.0, KERB, metres[i], metres[i + 1])


## Ein Unterstand mit Haltestellenschild je Bahnsteig, hinter der Kante, offen zum Gleis.
func _shelters(platforms: Array[Dictionary]) -> void:
	var done := {}
	for row in platforms:
		if done.has(row.id):
			continue
		var segment := _track.segment_index(row.segment_id)
		for share: float in [0.5, 0.3, 0.75]:
			var spot_row := _sample(segment, PackedFloat64Array([lerpf(row.from_m, row.to_m, share)]))
			var out := _left(spot_row[3]) * _platform_side(row)
			var spot := Vector2(spot_row[0], spot_row[1]) + out * (PLATFORM_EDGE_M + 1.45)
			if in_house(spot, 0.8) or not clear_of_track(spot, 2.0):
				continue
			var x := Vector3(-out.x, 0, out.y)          # zum Gleis
			var basis := Basis(x, Vector3.UP, x.cross(Vector3.UP))
			var foot := _world_point(spot, spot_row[2] + 0.2)
			_add("shelter", foot, Transform3D(basis, foot))
			_add("shelter_glass", foot, Transform3D(basis, foot))
			done[row.id] = true
			break


static func _shelter_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	var frame := Color(0.22, 0.24, 0.27, 0.0)
	var roof := Color(0.36, 0.38, 0.40, 0.0)
	kit.box(Vector3(-0.05, 2.45, 0), Vector3(1.55, 0.09, 4.2), roof)
	for z: float in [-2.0, 0.0, 2.0]:
		kit.rod(Vector3(-0.72, 0, z), Vector3(-0.72, 2.42, z), 0.035, frame)
	for z: float in [-2.0, 2.0]:
		kit.rod(Vector3(0.58, 0, z), Vector3(0.58, 2.42, z), 0.035, frame)
	kit.box(Vector3(-0.45, 0.46, 0.3), Vector3(0.34, 0.06, 2.4), Color(0.45, 0.30, 0.18, 0.0))
	for z: float in [-0.7, 1.3]:
		kit.box(Vector3(-0.45, 0.22, z), Vector3(0.05, 0.44, 0.05), frame)
	# Haltestellenschild (Zeichen 224): gelbe Scheibe mit grünem Rand und grünem H, zum ankommenden Fahrer gedreht
	var post := Vector3(0.65, 0, 2.55)
	kit.rod(post, post + Vector3(0, 2.75, 0), 0.04, frame)
	var centre := post + Vector3(0, 3.0, 0)
	kit.rod(centre + Vector3(0, 0, -0.018), centre + Vector3(0, 0, 0.018), 0.30, Color(0.10, 0.45, 0.24, 0.0), 20)
	kit.rod(centre + Vector3(0, 0, -0.022), centre + Vector3(0, 0, 0.022), 0.255, Color(0.96, 0.80, 0.08, 0.0), 20)
	for face: float in [-1.0, 1.0]:
		var at := centre + Vector3(0, 0, face * 0.024)
		var green := Color(0.06, 0.40, 0.20, 0.0)
		kit.box(at + Vector3(-0.085, 0, 0), Vector3(0.05, 0.30, 0.004), green)
		kit.box(at + Vector3(0.085, 0, 0), Vector3(0.05, 0.30, 0.004), green)
		kit.box(at, Vector3(0.17, 0.05, 0.004), green)
	return kit.build(material)


static func _glass_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	kit.quad(Vector3(-0.72, 0.25, -2.0), Vector3(-0.72, 0.25, 2.0), Vector3(-0.72, 2.3, 2.0), Vector3(-0.72, 2.3, -2.0), Vector3(1, 0, 0), Color(0.5, 0.62, 0.66, 0.22))
	for z: float in [-2.0, 2.0]:
		kit.quad(Vector3(-0.72, 0.25, z), Vector3(0.1, 0.25, z), Vector3(0.1, 2.3, z), Vector3(-0.72, 2.3, z), Vector3(0, 0, -signf(z)), Color(0.5, 0.62, 0.66, 0.22))
	return kit.build(material)


func _commit(surfaces: Surfaces) -> void:
	var furniture := surfaces.shader("furniture")
	var steel := surfaces.shader("rail")
	var glass := StandardMaterial3D.new()
	glass.vertex_color_use_as_albedo = true
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.roughness = 0.03
	glass.metallic_specular = 0.9
	var pool := QuadMesh.new()
	pool.size = Vector2(11.0, 11.0)
	pool.orientation = PlaneMesh.FACE_Y
	pool.material = surfaces.shader("pool")
	var strips := {"rail": steel, "kerb": furniture, "bed": surfaces.trackbed()}
	for key: Array in _kits:
		var strip := MeshInstance3D.new()
		strip.mesh = _kits[key].build(strips[key[0]])
		strip.position = Vector3((key[1].x + 0.5) * CELL_M, 0, (key[1].y + 0.5) * CELL_M)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(strip)
		_groups.get_or_add(key[0], []).append(strip)
	_kits.clear()
	var meshes := {"mast": _mast_mesh(furniture), "shelter": _shelter_mesh(furniture), "shelter_glass": _glass_mesh(glass), "pool": pool}
	for key: Array in _instances:
		var kind: String = key[0]
		var cell: Vector2i = key[1]
		var centre := Vector3((cell.x + 0.5) * CELL_M, 0, (cell.y + 0.5) * CELL_M)
		var list: Array = _instances[key]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = meshes[kind]
		multi.instance_count = list.size()
		for i in list.size():
			var transform: Transform3D = list[i]
			transform.origin -= centre
			multi.set_instance_transform(i, transform)
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		node.position = centre
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind in ["mast", "shelter"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(node)
		_groups.get_or_add(kind, []).append(node)
	_instances.clear()


## Sichtweiten je Grafikstufe. Die flachen Schienenstreifen der Kacheln bleiben dahinter stehen.
func set_quality(level: int) -> void:
	var ranges := {"rail": [0.0, 200.0, 320.0, 500.0], "bed": [0.0, 200.0, 320.0, 500.0], "mast": [220.0, 350.0, 500.0, 800.0],
		"kerb": [0.0, 160.0, 250.0, 400.0], "shelter": [220.0, 320.0, 450.0, 700.0], "shelter_glass": [120.0, 200.0, 300.0, 500.0], "pool": [120.0, 220.0, 320.0, 500.0]}
	for kind: String in _groups:
		var reach: float = ranges[kind][level]
		for node: GeometryInstance3D in _groups[kind]:
			node.visible = reach > 0.0
			node.visibility_range_end = reach
