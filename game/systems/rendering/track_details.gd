extends RefCounted
## Schienen, Fahrleitungsmasten mit Laternen, Bordsteine und Haltestellendächer entlang des Gleisgraphen, als MultiMesh
## je Rasterfeld. Kartierte Masten (Tabelle mast, ab Vertrag 1.6.0) stehen, wo das Paket sie nennt. Alles andere ist
## Darstellung nach Regeln: Wo Masten, Borde und Dächer dort in Wirklichkeit stehen, ist nicht belegt.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Kit := preload("res://systems/rendering/overhead_kit.gd")
const StopView := preload("res://systems/rendering/stop_view.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

const CELL_M := 128.0
const HASH_M := 8.0
const MAST_EVERY_M := 30.0
const MAST_OUT_M := 2.7
## Näher an einem kartierten Mast steht kein Mast nach Regel.
const OWN_REACH_M := 20.0
const NEAR_OF := {"mast_far": "mast", "own_far": "own_near"}
const KERB_OUT_M := 1.35
const PLATFORM_EDGE_M := 1.25
## Abstand des Geländers hinter der Bahnsteigkante, hinter Unterstand und Papierkorb.
const RAILING_BEHIND_M := 2.45
## Schotterbett auf besonderem Bahnkörper: halbe Breite und Höhe über der Achse. Die Oberfläche kennt OSM dort meist nicht.
const BED_HALF_M := 1.42
const BED_LIFT_M := 0.017
const STEEL_BRIGHT := Color(0.74, 0.74, 0.76)
const STEEL_WORN := Color(0.52, 0.50, 0.48)
const RUST := Color(0.23, 0.17, 0.13)
const GROOVE := Color(0.11, 0.09, 0.08)

var _track: TvTrackApi
var _map: TvMapApi
var _world: Node3D
## Gleisachsen in einem Raster: Feld -> Punkte (Ost, Nord)
var _axes := {}
var _houses := {}
var _platform_points := {}
var _masts := {}
var _own_masts := {}
var _own: Array[Dictionary] = []          # Netze der kartierten Masten: near, far, at
var _hung := {}             # Segment -> Meter der Signale über dem Gleis
var _crossed := {}          # Segment -> [von, bis] der Straßen- und Fußgängerquerungen
var _instances := {}        # [Art, Feld] -> Array[Transform3D]
var _kits := {}             # [Art, Feld] -> MeshTools, durchgehende Profile
var _groups := {}           # Art -> Array[GeometryInstance3D]
var _gauge := 1.435
var _ballast := {}          # Segmente mit Schotterbett
var _brandenburg := false
## Haltestellen mit Mast, für stop_view.gd.
var stop_places: Array[StopView.Place] = []


func build(city: TvCityPackage, track: TvTrackApi, map: TvMapApi, world: Node3D, surfaces: Surfaces) -> void:
	_track = track
	_map = map
	_world = world
	_brandenburg = StopView.is_brandenburg(city)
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
	var platforms := city.rows("SELECT p.id, p.side, p.travel, p.height_mm, p.stop_segment, p.stop_at_m, s.segment_id, s.from_m, s.to_m FROM platform p JOIN platform_span s ON s.platform_id = p.id ORDER BY p.id, s.seq")
	_index_platforms(platforms)
	for row in segments:
		if row.track_body != "street" and row.surface in ["unknown", "ballast"]:
			_ballast[row.id] = true
	_rails(segments)
	_mapped_masts(city)
	for row in city.rows("SELECT segment_id, at_m FROM signal WHERE side = 'above' ORDER BY id"):
		_hung.get_or_add(row.segment_id, []).append(row.at_m)
	for row in segments:
		var index := track.segment_index(row.id)
		if wired.has(row.id):
			_mast_row(index, row.id)
		if (row.track_body == "separate" or row.surface == "grass") and not row.surface in ["paving", "concrete"]:
			_kerb_row(index, row.id)
		if _ballast.has(row.id):
			_bed_row(index, row.id)
			_fasteners(index, row.id)
	_stops(platforms)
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


const SEAL := Color(0.035, 0.033, 0.032, 0.0)
## Profil ab der Fahrkante (x = 0), nach außen positiv: Kopf, Rille und Leitlippe. [von, bis, Normale, Farbe]
const RAIL := [[Vector2(-0.052, 0.012), Vector2(-0.052, 0.036), Vector2(-1, 0), RUST], [Vector2(-0.052, 0.036), Vector2(-0.036, 0.036), Vector2(0, 1), STEEL_WORN],
	[Vector2(-0.036, 0.036), Vector2(-0.036, 0.024), Vector2(1, 0), RUST], [Vector2(-0.036, 0.024), Vector2(0.0, 0.024), Vector2(0, 1), GROOVE],
	[Vector2(0.0, 0.024), Vector2(0.0, 0.040), Vector2(-1, 0), STEEL_WORN], [Vector2(0.0, 0.040), Vector2(0.056, 0.040), Vector2(0, 1), STEEL_BRIGHT],
	[Vector2(0.056, 0.040), Vector2(0.056, 0.012), Vector2(1, 0), RUST],
	# Vergussfuge beidseits der Schiene, knapp über Belag und Plattenfugen
	[Vector2(-0.090, 0.0155), Vector2(-0.052, 0.0155), Vector2(0, 1), SEAL], [Vector2(0.056, 0.0155), Vector2(0.094, 0.0155), Vector2(0, 1), SEAL]]
## Vignolschiene im Schotter: Kopf ohne Rille, darunter der Schienenfuß.
const RAIL_OPEN := [[Vector2(0.0, 0.020), Vector2(0.0, 0.040), Vector2(-1, 0), STEEL_WORN], [Vector2(0.0, 0.040), Vector2(0.050, 0.040), Vector2(0, 1), STEEL_BRIGHT],
	[Vector2(0.050, 0.040), Vector2(0.067, 0.036), Vector2(0.2, 1), STEEL_WORN], [Vector2(0.067, 0.036), Vector2(0.067, 0.020), Vector2(1, 0), RUST],
	[Vector2(-0.030, 0.0185), Vector2(0.0, 0.024), Vector2(-0.2, 1), RUST], [Vector2(0.067, 0.024), Vector2(0.096, 0.0185), Vector2(0.2, 1), RUST]]
## Schwellenabstand wie in trackbed.gdshader.
const SLEEPER_M := 0.65
const CLIP := Color(0.25, 0.20, 0.165, 0.0)
const CLIP_HEAD := Color(0.36, 0.31, 0.27, 0.0)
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


## Zwei Schienen je Segment als durchgehendes Profil: im Schotter offen, sonst und auf Querungen mit Rille.
func _rails(segments: Array[Dictionary]) -> void:
	for row in segments:
		var segment := _track.segment_index(row.id)
		var metres := _stations(segment)
		var spine := _spine(_sample(segment, metres), metres.size())
		for i in metres.size() - 1:
			var profile: Array = RAIL_OPEN if _ballast.has(row.id) and not _on_crossing(row.id, metres[i], metres[i + 1]) else RAIL
			for side: float in [1.0, -1.0]:
				_sweep("rail", spine[i], spine[i + 1], side * _gauge / 2.0, side, profile, metres[i], metres[i + 1])


func _on_crossing(id: String, from: float, to: float) -> bool:
	return _crossed.get(id, []).any(func(span: Array) -> bool: return to > span[0] - 0.3 and from < span[1] + 0.3)


## Rippenplatten und Klemmen auf jeder Schwelle, eine Einheit je Schwelle.
func _fasteners(segment: int, id: String) -> void:
	var metres := PackedFloat64Array()
	for i in int(_track.segment_length_m(segment) / SLEEPER_M):
		var at := (i + 0.5) * SLEEPER_M
		if not _on_crossing(id, at, at):
			metres.append(at)
	if metres.is_empty():
		return
	var rows := _sample(segment, metres)
	for i in metres.size():
		var k := i * TvTrackApi.SAMPLE_STRIDE
		var right := -_left(rows[k + 3])
		var x := Vector3(right.x, 0, -right.y)
		var at := _map.to_world(rows[k], rows[k + 1], rows[k + 2])
		_add("clip", at, Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), at))


func _clip_mesh(material: Material) -> ArrayMesh:
	var kit := MeshTools.new()
	for side: float in [-1.0, 1.0]:
		var rail := side * (_gauge / 2.0 + 0.033)
		kit.box(Vector3(rail, 0.0195, 0), Vector3(0.30, 0.007, 0.15), CLIP)
		for beside: float in [-0.088, 0.088]:
			kit.box(Vector3(rail + beside, 0.027, 0), Vector3(0.040, 0.012, 0.075), CLIP)
			kit.rod(Vector3(rail + beside, 0.030, 0), Vector3(rail + beside, 0.042, 0), 0.013, CLIP_HEAD, 6)
	return kit.build(material)


## Schotter mit Schwellen, außer auf Querungen. Nur Darstellung, die Bauart ist nicht belegt.
func _bed_row(segment: int, id: String) -> void:
	var metres := _stations(segment)
	var spine := _spine(_sample(segment, metres), metres.size())
	for i in metres.size() - 1:
		var from := metres[i]
		var to := metres[i + 1]
		if not _on_crossing(id, from, to):
			_sweep("bed", spine[i], spine[i + 1], 0.0, 1.0, BED, from, to)


## Kartierte Masten mit ihren Auslegern und Querseilen. Ältere Pakete haben die Tabelle nicht.
func _mapped_masts(city: TvCityPackage) -> void:
	if city.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'mast'").is_empty():
		return
	var carried := {}
	for row in city.rows("SELECT t.mast_id, t.segment_id, t.at_m, (SELECT o.wire_height_m FROM overhead o WHERE o.segment_id = t.segment_id AND o.kind != 'none' LIMIT 1) AS wire_m FROM mast_track t ORDER BY t.mast_id, t.seq"):
		var spot := _sample(_track.segment_index(row.segment_id), PackedFloat64Array([row.at_m]))
		carried.get_or_add(row.mast_id, []).append(_world_point(Vector2(spot[0], spot[1]), spot[2] + (Kit.WIRE_M if row.wire_m == null else float(row.wire_m))))
	var rows := {}
	for row in city.rows("SELECT * FROM mast ORDER BY id"):
		rows[row.id] = row
	for id: String in rows:
		var row: Dictionary = rows[id]
		var place := Vector2(row.east_m, row.north_m)
		_file(_masts, place)
		_file(_own_masts, place)
		var foot := _world_point(place, row.height_m)
		var top: float = Kit.TOP_M if row.top_m == null else row.top_m
		var wires: Array = carried[id]
		var x := Vector3(wires[0].x - foot.x, 0, wires[0].z - foot.z).normalized()
		var basis := Basis(x, Vector3.UP, x.cross(Vector3.UP))
		var kits: Array[MeshTools] = [MeshTools.new(), MeshTools.new()]
		var light := 0.0
		for i in 2:
			Kit.mast(kits[i], row.shape, top, i == 0)
			if row.partner_id == null:
				var reach := PackedFloat64Array()
				for wire: Vector3 in wires:
					reach.append((wire - foot).dot(x))
				Kit.bracket(kits[i], row.shape, top, reach, wires[0].y - foot.y, i == 0)
			if row.lamp != "none":
				light = Kit.lamp(kits[i], row.shape, top, 1.0 if row.lamp == "track" else -1.0, i == 0)
		if row.weights == 1:
			Kit.weights(kits[0], row.shape, top, wires[0].y - foot.y)
		if row.lamp != "none":
			_add("pool", foot, Transform3D(Basis.IDENTITY, foot + x * light + Vector3(0, 0.07, 0)))
		_own.append({"near": kits[0], "far": kits[1], "at": Transform3D(basis, foot), "number": row.number, "face": Kit.radius(row.shape, top, 1.75)})
		# Das Querseil baut der Mast mit der kleineren Kennung.
		if row.partner_id != null and id < row.partner_id:
			var other: Dictionary = rows[row.partner_id]
			var far := _world_point(Vector2(other.east_m, other.north_m), other.height_m)
			var lines := PackedVector3Array()
			for wire: Vector3 in wires:
				lines.append(wire - foot)
			var ropes: Array[MeshTools] = [MeshTools.new(), MeshTools.new()]
			for i in 2:
				Kit.cross_span(ropes[i], Vector3.ZERO, far - foot, top, Kit.TOP_M if other.top_m == null else other.top_m, Kit.radius(row.shape, top, top * 0.9), lines, i == 0)
			_own.append({"near": ropes[0], "far": ropes[1], "at": Transform3D(Basis.IDENTITY, foot), "number": null, "face": 0.0})


## Masten nach Regel neben dem Gleis, möglichst rechts, nie zwischen zwei Gleisen, in einem Haus oder auf einem Bahnsteig.
## Hängt ein Signal über dem Gleis, steht der Mast möglichst dort und trägt es mit.
func _mast_row(segment: int, id: String) -> void:
	var length := _track.segment_length_m(segment)
	var stations: Array = _hung.get(id, []).duplicate()
	var at := minf(10.0, length / 2.0)
	while at < length:
		stations.append(at)
		at += MAST_EVERY_M
	for metre: float in stations:
		var row := _sample(segment, PackedFloat64Array([metre]))
		var axis := Vector2(row[0], row[1])
		var right := -_left(row[3])
		for side: float in [1.0, -1.0]:
			var spot := axis + right * side * MAST_OUT_M
			if not clear_of_track(spot, MAST_OUT_M - 0.45) or in_house(spot, 0.4) or not clear_of_platforms(spot, 1.6):
				continue
			if _near(_masts, spot, 14.0) or _near(_own_masts, spot, OWN_REACH_M):
				break
			_file(_masts, spot)
			var toward := right * -side
			var x := Vector3(toward.x, 0, -toward.y)
			var basis := Basis(x, Vector3.UP, x.cross(Vector3.UP))
			var foot := _world_point(spot, row[2])
			_add("mast", foot, Transform3D(basis, foot))
			_add("mast_far", foot, Transform3D(basis, foot))
			_add("pool", foot, Transform3D(Basis.IDENTITY, foot + x * -1.79 + Vector3(0, 0.07, 0)))
			break


static func _mast_mesh(material: Material, fine: bool) -> ArrayMesh:
	var kit := MeshTools.new()
	Kit.mast(kit, "tube", Kit.TOP_M, fine)
	Kit.bracket(kit, "tube", Kit.TOP_M, PackedFloat64Array([MAST_OUT_M]), Kit.WIRE_M, fine)
	Kit.lamp(kit, "tube", Kit.TOP_M, -1.0, fine)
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


## Haltestellen: Leitstreifen auf ganzer Länge, Unterstand in der Mitte, Mast am Haltepunkt, Anzeige dazwischen. Teile, für die kein Platz ist, fallen weg.
func _stops(platforms: Array[Dictionary]) -> void:
	var done := {}
	for row in platforms:
		var segment := _track.segment_index(row.segment_id)
		var height: float = 0.2 if row.height_mm == null else row.height_mm / 1000.0
		_guide(segment, row, height)
		_railing(segment, row, height)
		if done.has(row.id):
			if row.segment_id == row.stop_segment and not done[row.id].has("mast"):
				_mast_at_stop(row, segment, height, done[row.id])
			continue
		var parts := {}
		done[row.id] = parts
		var place := StopView.Place.new()
		place.id = StringName(row.id)
		parts.place = place
		for share: float in [0.5, 0.3, 0.75]:
			var foot: Variant = _stand_at(segment, lerpf(row.from_m, row.to_m, share), row, 1.45, height, 0.8)
			if foot != null:
				# Welche der beiden Brandenburger Bauarten wo steht, ist angenommen.
				var kind: String = "shelter" if not _brandenburg else "shelter_bb_dark" if String(row.id).hash() % 2 == 0 else "shelter_bb"
				_add(kind, foot.origin, foot)
				_add(kind + "_glass", foot.origin, foot)
				place.shelter = foot
				place.has_shelter = true
				parts.share = share
				break
		var middle: float = lerpf(row.from_m, row.to_m, parts.get("share", 0.5))
		for away: float in [4.6, -4.6, 7.0, -7.0]:
			var spot := middle + away
			var foot: Variant = _stand_at(segment, spot, row, 1.55, height, 0.2) if spot > row.from_m and spot < row.to_m else null
			if foot != null:
				_add("board", foot.origin, foot)
				place.board = foot
				parts.board = true
				break
		if not parts.has("board"):
			place.board = Transform3D(Basis.IDENTITY, Vector3(0, -500, 0))
		if row.segment_id == row.stop_segment:
			_mast_at_stop(row, segment, height, parts)
	for id: String in done:
		if done[id].has("mast"):
			stop_places.append(done[id].place)


func _mast_at_stop(row: Dictionary, segment: int, height: float, parts: Dictionary) -> void:
	var back := 1.0 if row.travel == "backward" else -1.0
	for away: float in [0.6, 1.8, 3.5, 6.0]:
		for out_m: float in [0.55, 1.1]:
			var at: float = row.stop_at_m + back * away
			var foot: Variant = _stand_at(segment, clampf(at, row.from_m, row.to_m), row, out_m, height, 0.1, 1.55)
			if foot != null and (not parts.place.has_shelter or foot.origin.distance_to(parts.place.shelter.origin) > 3.2) and foot.origin.distance_to(parts.place.board.origin) > 1.6:
				_add("stop_mast_bb" if _brandenburg else "stop_mast", foot.origin, foot)
				parts.place.mast = foot
				parts.mast = true
				return


## Standplatz auf einem Bahnsteig, x zum Gleis. null, wenn dort ein Haus oder ein Gleis im Weg ist.
func _stand_at(segment: int, metre: float, row: Dictionary, behind_m: float, height: float, margin: float, clear_m := 2.0) -> Variant:
	var here := _sample(segment, PackedFloat64Array([metre]))
	var out := _left(here[3]) * _platform_side(row)
	var spot := Vector2(here[0], here[1]) + out * (PLATFORM_EDGE_M + behind_m)
	if in_house(spot, margin) or not clear_of_track(spot, clear_m):
		return null
	var x := Vector3(-out.x, 0, out.y)          # zum Gleis
	return Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), _world_point(spot, here[2] + height))


func _guide(segment: int, row: Dictionary, height: float) -> void:
	var side := -_platform_side(row)
	var count := maxi(1, ceili((row.to_m - row.from_m) / 2.5))
	var metres := PackedFloat64Array()
	for i in count + 1:
		metres.append(lerpf(row.from_m, row.to_m, float(i) / count))
	var spine := _spine(_sample(segment, metres), metres.size())
	for i in count:
		_sweep("guide", spine[i], spine[i + 1], 0.0, side, StopView.guide_profile(PLATFORM_EDGE_M, height), metres[i], metres[i + 1])


## Geländerfelder von 2 m hinter dem Bahnsteig. Wo ein Haus, ein Gleis oder ein Überweg im Weg ist, bleibt eine Lücke.
func _railing(segment: int, row: Dictionary, height: float) -> void:
	var count := floori((row.to_m - row.from_m) / StopView.RAILING_M)
	var last: Variant = null
	for i in count:
		var metre: float = row.from_m + (i + 0.5) * StopView.RAILING_M
		var foot: Variant = null
		if not _crossed.get(segment, []).any(func(span: Array) -> bool: return metre > span[0] - 1.5 and metre < span[1] + 1.5):
			foot = _stand_at(segment, metre, row, RAILING_BEHIND_M, height, 0.2)
		if foot != null:
			_add("railing", foot.origin, foot)
		elif last != null:
			_add("railing_end", last.origin, _railing_end(last, row))
		last = foot
	if last != null:
		_add("railing_end", last.origin, _railing_end(last, row))


## Der Schlusspfosten gehört ans Ende in Fahrtrichtung des Segments, egal auf welcher Seite der Bahnsteig liegt.
func _railing_end(foot: Transform3D, row: Dictionary) -> Transform3D:
	return foot if _platform_side(row) > 0.0 else foot * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)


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
	var strips := {"rail": steel, "kerb": furniture, "guide": furniture, "bed": surfaces.trackbed()}
	for key: Array in _kits:
		var strip := MeshInstance3D.new()
		strip.mesh = _kits[key].build(strips[key[0]])
		strip.position = Vector3((key[1].x + 0.5) * CELL_M, 0, (key[1].y + 0.5) * CELL_M)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(strip)
		_groups.get_or_add(key[0], []).append(strip)
	_kits.clear()
	var meshes := {"mast": _mast_mesh(furniture, true), "mast_far": _mast_mesh(furniture, false), "clip": _clip_mesh(furniture), "shelter": StopView.shelter_mesh(furniture), "shelter_glass": StopView.glass_mesh(glass), "stop_mast": StopView.mast_mesh(furniture), "board": StopView.board_mesh(furniture, _brandenburg), "pool": pool,
		"railing": StopView.railing_mesh(furniture), "railing_end": StopView.railing_end_mesh(furniture)}
	if _brandenburg:
		meshes.merge({"stop_mast_bb": StopView.bb_mast_mesh(furniture),
			"shelter_bb": StopView.bb_shelter_mesh(furniture, false), "shelter_bb_glass": StopView.bb_glass_mesh(glass, false),
			"shelter_bb_dark": StopView.bb_shelter_mesh(furniture, true), "shelter_bb_dark_glass": StopView.bb_glass_mesh(glass, true)})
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
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind in ["mast", "mast_far", "shelter", "shelter_bb", "shelter_bb_dark", "stop_mast", "stop_mast_bb", "board"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(node)
		_groups.get_or_add(kind, []).append(node)
	_instances.clear()
	for item in _own:
		for part: String in ["near", "far"]:
			var node := MeshInstance3D.new()
			node.mesh = item[part].build(furniture)
			node.transform = item.at
			_world.add_child(node)
			_groups.get_or_add("own_" + part, []).append(node)
		if item.number != null:
			for turn: float in [0.0, PI]:      # lesbar aus beiden Fahrtrichtungen
				var plate := Label3D.new()
				plate.text = item.number
				plate.font_size = 40
				plate.pixel_size = 0.0022
				plate.modulate = Color(0.05, 0.05, 0.05)
				plate.outline_modulate = Color(0.90, 0.90, 0.88)
				plate.outline_size = 14
				plate.transform = item.at * Transform3D(Basis(Vector3.UP, turn), Vector3(0, 1.75, 0)) * Transform3D(Basis.IDENTITY, Vector3(0, 0, item.face + 0.004))
				plate.visibility_range_end = 30.0
				_world.add_child(plate)
	_own.clear()


## Sichtweiten je Grafikstufe. Die flachen Schienenstreifen der Kacheln bleiben dahinter stehen.
func set_quality(level: int) -> void:
	var ranges := {"rail": [0.0, 200.0, 320.0, 500.0], "bed": [0.0, 200.0, 320.0, 500.0], "clip": [0.0, 0.0, 100.0, 130.0], "mast": [0.0, 100.0, 150.0, 220.0],
		"mast_far": [220.0, 350.0, 500.0, 800.0], "own_near": [30.0, 50.0, 90.0, 140.0], "own_far": [220.0, 350.0, 500.0, 800.0], "kerb": [0.0, 160.0, 250.0, 400.0], "stop_mast": [160.0, 250.0, 400.0, 600.0], "board": [160.0, 250.0, 400.0, 600.0], "guide": [60.0, 110.0, 180.0, 260.0], "shelter": [220.0, 320.0, 450.0, 700.0], "shelter_glass": [120.0, 200.0, 300.0, 500.0], "pool": [120.0, 220.0, 320.0, 500.0], "railing": [90.0, 160.0, 260.0, 400.0],
		"railing_end": [90.0, 160.0, 260.0, 400.0]}
	for kind: String in ["shelter_bb", "shelter_bb_dark"]:
		ranges[kind] = ranges.shelter
		ranges[kind + "_glass"] = ranges.shelter_glass
	ranges["stop_mast_bb"] = ranges.stop_mast
	for kind: String in _groups:
		var reach: float = ranges[kind][level]
		for node: GeometryInstance3D in _groups[kind]:
			node.visible = reach > 0.0
			node.visibility_range_end = reach
			# Die sparsame Fassung beginnt, wo die genaue aufhört.
			if NEAR_OF.has(kind):
				node.visibility_range_begin = ranges[NEAR_OF[kind]][level]
