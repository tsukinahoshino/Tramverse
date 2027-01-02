class_name ModelVehicle
extends RefCounted
## Baut aus einer GLB-Datei die Fahrzeugszene, die das Profil beschreibt. Aufbau und Knotennamen der Datei: docs/fahrzeugmodelle.md.
##
## In der Datei zeigt die Front nach +z und der Ursprung liegt in Fahrzeugmitte. Hier gilt wie im ganzen Spiel: x rechts, y über
## Schienenoberkante, z ab Fahrzeugspitze nach hinten. Die halbe Drehung steckt danach in den Netzen, kein Knoten ist gedreht.
## Farben wandern in die Eckpunkte. So teilen sich alle Fahrzeuge die Materialien des Pakets und kommen mit wenigen Zeichenaufrufen aus.
## Lagen im Modell und im Profil müssen übereinstimmen, sonst bricht der Bau ab.

const TOLERANCE_M := 0.02
## Drehbolzen der Kupplung vor der Kuppelebene, derselbe Wert wie in game/systems/vehicles/articulation.gd.
const COUPLER_M := 0.96
const LINING := Color("dcd9d6")
const CAB_LINING := Color("4a4650")
## Helle Verkleidung, wenn der Fahrerplatz eigens gebaut ist. Auch diese Farbe kennt der Shader der App als Fahrerraum ohne Nachtlicht.
const CAB_LINING_LIGHT := Color("c9c8c4")
const CAB_M := 2.0
## Rückseite der Fahrerraumwand, wenn der Fahrerplatz eigens gebaut ist, ab Fahrzeugnase.
const CAB_WALL_M := CombinoErfurtCab.REAR_Z + 0.04
## Lichtleiste einer Tür: Breite und Zahl der Stufen, mit denen sie der Wölbung folgt.
const STRIP_M := 0.030
## Höhen der Lichtleiste als Anteil des Türblatts, unterer und oberer Teil. Zweiteilig wie beim 48T in Brandenburg (Video von 2026).
const STRIP_ROWS: Array[float] = [0.30, 0.36, 0.42, 0.48, 0.53, 0.56, 0.65, 0.74, 0.82, 0.90]
const STRIP_LOWER := 5
## Taster neben der Leiste: Abstand zur Leiste und Höhe wie oben.
const PUSH_AWAY_M := 0.125
const PUSH_ROW := 0.50
const STRIP_FRAME_M := 0.058
const STRIP_FRAME := Color("101214")
## Überlappung der beiden Balghälften hinter der Gelenkmitte. Schließt den Spalt, der sich im Bogen außen öffnet.
const BELLOWS_OVERLAP_M := 0.13
## Name in der Datei -> Material des Pakets. Lichter leuchten in der Farbe des Pakets, alles andere behält seine Farbe.
const MATERIALS := {"Lack_": "lack", "Glas_": "glas", "Innenraum_": "innen", "Gummi_": "farbe", "Metall_": "farbe", "Dach_": "farbe", "Fahrwerk_": "farbe",
	"Lampenglas_": "farbe", "Licht_Weiss": "licht-weiss", "Licht_Rot": "licht-rot", "Licht_Orange": "licht-gelb", "Licht_Innen": "licht-innen", "LED_": "anzeige", "LED_Gruen": "anzeige-gruen", "LED_Weiss": "anzeige-weiss"}
## Das Pult liefert die Fahrerstandsszene. Vom Fahrerplatz der Datei bleiben Boden, Sitz und Rückwand.
const CAB_PARTS := ["Innenraum_", "Lack_Hellgrau", "Glas_"]

## Fahrerplatz aus der Modelldatei. Ohne ihn baut build_assets.gd einen eigenen.
var own_cockpit := true
var _profile: Dictionary
var _material: Callable
var _attach: Callable
var _fail: Callable
var _root: Node3D
var _model: Node
var _length: float
var _nodes := {}


## Sammelt Dreiecke je Material in den Achsen des Spiels.
class Builder:
	var surfaces := {}

	func add(material: String, points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, color: Color) -> void:
		var into: Dictionary = surfaces.get_or_add(material, {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()})
		var number := {}
		for index in indices:
			if not number.has(index):
				number[index] = into.v.size()
				into.v.append(points[index])
				into.n.append(normals[index])
				into.c.append(color)
			into.i.append(number[index])

	## Mit vereinfachten Stufen für die Ferne, die Godot selbst auswählt.
	func build(materials: Callable) -> ArrayMesh:
		var mesh := ImporterMesh.new()
		for material: String in surfaces:
			var from: Dictionary = surfaces[material]
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = from.v
			arrays[Mesh.ARRAY_NORMAL] = from.n
			arrays[Mesh.ARRAY_COLOR] = from.c
			arrays[Mesh.ARRAY_INDEX] = from.i
			mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, materials.call(material), material)
		mesh.generate_lods(25.0, 60.0, [])
		return mesh.get_mesh()


## attach(root, path, node) hängt einen Knoten samt Zwischenknoten ein, fail(text) meldet einen Fehler. Gibt bei Fehlern null zurück.
func build(profile: Dictionary, file_path: String, material: Callable, attach: Callable, fail: Callable) -> Node3D:
	_profile = profile
	_material = material
	_attach = attach
	_length = profile.length_m.value
	var problems := [0]
	_fail = func(text: String) -> void:
		problems[0] += 1
		fail.call("%s: Modell passt nicht zum Profil: %s" % [profile.id, text])
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(file_path, state) != OK:
		_fail.call("%s ist nicht lesbar" % file_path.get_file())
		return null
	_model = document.generate_scene(state)
	_collect(_model, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, _length / 2.0)))
	_root = Node3D.new()
	_root.name = "Vehicle"
	var bodies: Array = profile.bodies
	var bogies: Array = profile.bogies
	if _named("Wagon_").size() != bodies.size() or _named("Bogie_").size() != bogies.size():
		_fail.call("%d Wagenkästen und %d Fahrwerke statt %d und %d" % [_named("Wagon_").size(), _named("Bogie_").size(), bodies.size(), bogies.size()])
	else:
		var front := 0.0
		for i in bodies.size():
			_body(i, front)
			front += bodies[i].length_m.value
		for i in bogies.size():
			_bogie(i)
	_model.free()
	if problems[0] > 0:
		_root.free()
		return null
	return _root


## Lage aller Knoten in den Achsen des Spiels, ab Fahrzeugspitze.
func _collect(node: Node, to: Transform3D) -> void:
	var here := to * (node as Node3D).transform if node is Node3D else to
	_nodes[String(node.name)] = [node, here]
	for child in node.get_children():
		_collect(child, here)


func _named(prefix: String) -> Array:
	var out := _nodes.keys().filter(func(name: String) -> bool: return name.begins_with(prefix))
	out.sort()
	return out


## Alle Knoten mit diesem Namensanfang, die am Wagenkasten hängen.
func _parts(wagon: String, prefix: String) -> Array:
	return _named(prefix).filter(func(name: String) -> bool: return (_nodes[wagon][0] as Node).is_ancestor_of(_nodes[name][0]))


func _place(name: String) -> Vector3:
	return _nodes[name][1].origin


func _check(what: String, found: float, wanted: float) -> void:
	if absf(found - wanted) > TOLERANCE_M:
		_fail.call("%s liegt bei %.3f m statt %.3f m" % [what, found, wanted])


## Übernimmt das Netz eines Knotens. Danach liegt origin im Nullpunkt. lining zieht Außenhaut, Fensterdichtungen und Faltenbalg innen aus: "hell" wie im Fahrgastraum, "eigen" in der Farbe der Haut.
## keep(Schwerpunkt) wählt Dreiecke aus, only Materialien nach Namensanfang.
func _take(into: Builder, name: String, origin: Vector3, lining := "", only := [], keep := Callable(), pose := Transform3D.IDENTITY) -> void:
	var node := _nodes[name][0] as MeshInstance3D
	if node == null:
		return
	var to: Transform3D = Transform3D(Basis.IDENTITY, -origin) * pose * (_nodes[name][1] as Transform3D)
	for i in node.mesh.get_surface_count():
		var look := node.mesh.surface_get_material(i) as BaseMaterial3D
		var label := look.resource_name if look else ""
		if only and not only.any(func(prefix: String) -> bool: return label.begins_with(prefix)):
			continue
		var material := ""
		for prefix: String in MATERIALS:
			if label.begins_with(prefix):
				material = MATERIALS[prefix]
		if material == "":
			_fail.call("%s nutzt das unbekannte Material „%s“" % [name, label])
			continue
		var arrays := node.mesh.surface_get_arrays(i)
		var points: PackedVector3Array = to * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var normals: PackedVector3Array = Transform3D(to.basis, Vector3.ZERO) * (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if not own_cockpit and (label.begins_with("Innenraum_Stange") or label.begins_with("Innenraum_Entwerter")):
			_behind_wall(points, indices, origin.z)
		if keep.is_valid():
			var kept := PackedInt32Array()
			for t in range(0, indices.size(), 3):
				if keep.call((points[indices[t]] + points[indices[t + 1]] + points[indices[t + 2]]) / 3.0):
					kept.append_array(indices.slice(t, t + 3))
			indices = kept
		var plain := material in ["lack", "farbe", "innen"]
		into.add(material, points, normals, indices, look.albedo_color if plain else Color.WHITE)
		if lining and (material == "lack" or label.begins_with("Dach_") or label.begins_with("Gummi_")):
			_line(into, points, normals, indices, origin.z, LINING if lining == "hell" and not label.begins_with("Gummi_") else look.albedo_color)


## Rückt Haltestange und Entwerter der vordersten Tür hinter die Wand des eigens gebauten Fahrerraums, Deckenstangen enden an ihr.
func _behind_wall(points: PackedVector3Array, indices: PackedInt32Array, front: float) -> void:
	var nose := _nose(front)
	if nose < 0.0:
		return
	var was := points.duplicate()
	for t in range(0, indices.size(), 3):
		var depths := [was[indices[t]].z, was[indices[t + 1]].z, was[indices[t + 2]].z]
		var upright: bool = depths.max() - depths.min() < 0.25
		for k in 3:
			var short: float = CAB_WALL_M - (front + depths[k] - nose)
			if short > 0.0:
				points[indices[t + k]].z = depths[k] + (0.17 if upright else short)


## Lage der Fahrzeugnase, wenn der Wagenkasten bei front einen Wagen anführt, sonst -1.
func _nose(front: float) -> float:
	if front == 0.0:
		return 0.0
	var unit := _length / float(_profile.get("coupling", {}).get("count", 1))
	return front + COUPLER_M / 2.0 if absf(fmod(front + 0.01, unit) - 0.01) < 0.02 else -1.0


## Dieselben Flächen von innen, denn Rückseiten zeichnet Godot nicht. Der Fahrerraum bleibt dunkel, damit sich nichts in der Scheibe spiegelt.
func _line(into: Builder, points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, front: float, color: Color) -> void:
	var inward := normals.duplicate()
	for i in inward.size():
		inward[i] = -inward[i]
	points = points.duplicate()
	for edge in _cab_edges():
		indices = _cut(points, inward, indices, edge - front)
	var light := PackedInt32Array()
	var dark := PackedInt32Array()
	for t in range(0, indices.size(), 3):
		var z := front + (points[indices[t]].z + points[indices[t + 1]].z + points[indices[t + 2]].z) / 3.0
		(dark if _in_cab(z) else light).append_array([indices[t], indices[t + 2], indices[t + 1]])
	into.add("innen", points, inward, light, color)
	into.add("innen", points, inward, dark, CAB_LINING if own_cockpit else CAB_LINING_LIGHT)


## Grenzen zwischen Fahrerraum und Fahrgastraum, Tiefe ab Fahrzeugnase, passend zu _in_cab().
func _cab_edges() -> Array[float]:
	var out: Array[float] = []
	for cab: Dictionary in _profile.cabs:
		out.append(CAB_M if cab.position == "front" else _length - CAB_M)
	var count := int(_profile.get("coupling", {}).get("count", 1))
	for k in range(1, count):
		out.append(_length / count * k + CAB_M + COUPLER_M / 2.0)
	return out


## Teilt Dreiecke an der Ebene z = at, sonst verläuft die Farbgrenze im Zickzack. points und normals wachsen um die Schnittpunkte.
static func _cut(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, at: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in range(0, indices.size(), 3):
		var depth := Vector3(points[indices[t]].z, points[indices[t + 1]].z, points[indices[t + 2]].z)
		if depth[depth.min_axis_index()] > at - 0.001 or depth[depth.max_axis_index()] < at + 0.001:
			out.append_array([indices[t], indices[t + 1], indices[t + 2]])
			continue
		var halves := [PackedInt32Array(), PackedInt32Array()]
		for k in 3:
			var a := indices[t + k]
			var b := indices[t + (k + 1) % 3]
			var side := int(depth[k] > at)
			halves[side].append(a)
			if side == int(depth[(k + 1) % 3] > at):
				continue
			var w := (at - points[a].z) / (points[b].z - points[a].z)
			for half: PackedInt32Array in halves:
				half.append(points.size())
			points.append(points[a].lerp(points[b], w))
			normals.append(normals[a].lerp(normals[b], w).normalized())
		for half: PackedInt32Array in halves:
			for k in range(1, half.size() - 1):
				out.append_array([half[0], half[k], half[k + 1]])
	return out


func _in_cab(z: float) -> bool:
	if _profile.cabs.any(func(cab: Dictionary) -> bool: return z < CAB_M if cab.position == "front" else z > _length - CAB_M):
		return true
	# Im gekuppelten Zug hat jeder Wagen vorn einen Fahrerraum, seine Nase liegt hinter der Kuppelebene.
	var unit := _length / float(_profile.get("coupling", {}).get("count", 1))
	return z > unit and fmod(z, unit) < CAB_M + COUPLER_M / 2.0


func _mesh(kit: Builder) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = kit.build(_material)
	return part


func _body(i: int, front: float) -> void:
	var body: Dictionary = _profile.bodies[i]
	var wagon := "Wagon_%02d" % (i + 1)
	var path: String = _profile.visual.body_nodes[body.id]
	var origin := Vector3(0, 0, front)
	var length: float = body.length_m.value
	# An einer Kupplung reicht der Kasten im Profil bis zur Kuppelebene, sein Nullpunkt im Modell liegt an der Stirn dahinter.
	if i == 0 or not _coupled(i - 1):
		_check("Gelenk von " + wagon, _place(wagon).z, front + (length if i == 0 else 0.0))
	elif _place(wagon).z < front or _place(wagon).z > front + COUPLER_M:
		_fail.call("%s beginnt bei %.3f m, die Kuppelebene liegt bei %.3f m" % [wagon, _place(wagon).z, front])
	var node := Node3D.new()
	node.position = origin
	_attach.call(_root, path, node)
	var kit := Builder.new()
	_take(kit, wagon, origin, "hell")
	if _profile.visual.get("part_nodes", {}).has("pantographs"):
		for name: String in _parts(wagon, "Pantograph_Base"):
			_take(kit, name, origin)
	for name: String in _parts(wagon, "Zierde_"):
		_take(kit, name, origin)
	for name: String in _parts(wagon, "Cockpit_") if own_cockpit else []:
		_take(kit, name, origin, "", CAB_PARTS)
	# Wagennummer und Name als eigene Knoten: Die App schreibt jedem Wagen seine Nummer, den Namen trägt nur der getaufte.
	var plates: Array = _profile.visual.get("part_nodes", {}).get("fleet_numbers", [])
	for row: Array in plates:
		for target: String in row:
			if target.get_base_dir() == path:
				_plate(_parts(wagon, "Nummer_"), target, origin)
	for entry: Dictionary in _profile.get("operation", {}).get("fleet_names", []):
		if entry.node.get_base_dir() == path:
			_plate(_parts(wagon, "Wagenname_"), entry.node, origin, false)
	var flaps := _parts(wagon, "Flap_")
	for name: String in _parts(wagon, "Coupler_"):
		var bolt := _place(name)
		var behind := bolt.z > front + length / 2.0
		var joined := _coupled(i) if behind else i > 0 and _coupled(i - 1)
		if not joined and flaps.is_empty():
			_take(kit, name, origin)
			continue
		# Eigener Knoten im Drehbolzen: Die App blendet ihn ein und schwenkt ihn zum Nachbarwagen.
		if joined:
			_check("Drehbolzen von " + name, bolt.z, front + length - COUPLER_M if behind else front + COUPLER_M)
		var swing := Builder.new()
		_take(swing, name, bolt)
		var coupler := _mesh(swing)
		coupler.position = bolt - origin
		_attach.call(_root, path + ("/KupplungHinten" if behind else "/KupplungVorne"), coupler)
	for name: String in flaps:
		# Bugklappe, geschlossen. Ihr Drehpunkt liegt an der Oberkante.
		var hinge := _place(name)
		var skirt := Builder.new()
		_take(skirt, name, hinge, "eigen")
		var flap := _mesh(skirt)
		flap.position = hinge - origin
		_attach.call(_root, path + ("/BugklappeHinten" if hinge.z > front + length / 2.0 else "/BugklappeVorne"), flap)
	for name in _named("Bellows_"):
		var at := _place(name).z
		if absf(at - front) < TOLERANCE_M:
			_take(kit, name, origin, "eigen", [], func(p: Vector3) -> bool: return p.z > -BELLOWS_OVERLAP_M)
		elif absf(at - front - length) < TOLERANCE_M:
			# Etwas schmaler, damit die Hälften in der Überlappung nicht flimmern
			var slim := Transform3D(Basis.from_scale(Vector3(0.992, 0.996, 1.0)), Vector3.ZERO)
			_take(kit, name, origin, "eigen", [], func(p: Vector3) -> bool: return p.z < length + BELLOWS_OVERLAP_M, slim)
	var shell := _mesh(kit)
	_attach.call(_root, path + "/Kasten", shell)
	var half: float = _profile.width_m.value / 2.0
	var box := shell.mesh.get_aabb()
	if box.position.x < -half - TOLERANCE_M or box.end.x > half + TOLERANCE_M:
		_fail.call("%s ist breiter als %.2f m" % [wagon, half * 2.0])
	_doors(wagon, body, origin)
	_lights(wagon, path, origin)
	_pantographs(wagon, body, origin)


func _plate(names: Array, target: String, origin: Vector3, shown := true) -> void:
	if names.size() != 1:
		_fail.call("%s braucht genau ein Schild im Modell, gefunden %d" % [target, names.size()])
		return
	var kit := Builder.new()
	_take(kit, names[0], origin)
	var plate := _mesh(kit)
	plate.visible = shown
	_attach.call(_root, target, plate)


## Sitzt zwischen Kasten i und dem nächsten eine Kupplung?
func _coupled(i: int) -> bool:
	return i < _profile.joints.size() and _profile.joints[i].kind == "coupler"


## Türblätter nach Lage und Seite zuordnen, das vordere zuerst.
func _doors(wagon: String, body: Dictionary, origin: Vector3) -> void:
	var free := _parts(wagon, "Door_")
	for door: Dictionary in _profile.doors:
		if door.body_id != body.id:
			continue
		var side := 1.0 if door.side == "right" else -1.0
		var leaves := []
		for name: String in free:
			var box: AABB = _nodes[name][1] * (_nodes[name][0] as MeshInstance3D).get_aabb()
			if signf(box.get_center().x) == side and absf(box.get_center().z - door.offset_m.value) < door.width_m.value / 2.0:
				leaves.append([box, name])
		leaves.sort_custom(func(a: Array, b: Array) -> bool: return a[0].position.z < b[0].position.z)
		var paths: Array = _profile.visual.get("part_nodes", {}).get("doors", {}).get(door.id, [])
		if leaves.is_empty() or paths and paths.size() != leaves.size():
			_fail.call("Tür %s hat %d Blätter statt %d" % [door.id, leaves.size(), maxi(1, paths.size())])
			continue
		_check("Mitte der Tür " + door.id, (leaves[0][0].position.z + leaves[-1][0].end.z) / 2.0, door.offset_m.value)
		_check("Breite der Tür " + door.id, leaves[-1][0].end.z - leaves[0][0].position.z, door.width_m.value)
		for i in leaves.size():
			free.erase(leaves[i][1])
			var kit := Builder.new()
			var at := _place(leaves[i][1])
			_take(kit, leaves[i][1], at, "eigen")
			var part := _mesh(kit)
			var path: String = paths[i] if paths else "%s/Tuer_%s_%d" % [_profile.visual.body_nodes[body.id], door.id, i + 1]
			var lamps: Array = _profile.visual.get("part_nodes", {}).get("door_lights", {}).get(door.id, []).filter(func(item: String) -> bool: return item.begins_with(path + "/"))
			if lamps:
				# Schließkante: beim vorderen von zwei Blättern hinten, sonst vorn. Die schwarze Fassung gehört zum Türblatt.
				# Mit durchgehender Leiste sitzt sie an einer Einzeltür hinten und der Taster vorn, so zeigt es die Aufnahme des Tw 442.
				var shape := part.mesh
				var whole: bool = _profile.visual.get("door_light_form", "split") == "single"
				var at_rear := i == 0 if leaves.size() > 1 else whole
				var rows := _edge(shape, side, at_rear)
				_ribbon(kit, "farbe", rows, side, 0.004, STRIP_FRAME_M, STRIP_FRAME)
				var light := Builder.new()
				var spot := _push_spot(shape, side, at_rear != whole)
				if spot != Vector3.INF:
					_disc(kit, "farbe", spot, side, 0.004, 0.0, 0.066, STRIP_FRAME)
					_disc(kit, "farbe", spot, side, 0.010, 0.036, 0.052, Color("8d9091") if not whole else Color("e0b400"))
					_disc(kit, "farbe", spot, side, 0.012, 0.0, 0.036, Color("c98312") if not whole else Color("1f8a4c"))
					for k in 6:
						var turn := TAU * k / 6.0
						_disc(light, "licht-gruen", spot + Vector3(0, sin(turn), cos(turn)) * 0.044, side, 0.013, 0.0, 0.0055, Color.WHITE, 4)
				part.free()
				part = _mesh(kit)
				if rows.size() == STRIP_ROWS.size() and not whole:
					_ribbon(light, "licht-gruen", rows.slice(0, STRIP_LOWER), side, 0.008, STRIP_M, Color.WHITE)
					_ribbon(light, "licht-gruen", rows.slice(STRIP_LOWER), side, 0.008, STRIP_M, Color.WHITE)
				else:
					_ribbon(light, "licht-gruen", rows, side, 0.008, STRIP_M, Color.WHITE)
				part.position = at - origin
				_attach.call(_root, path, part)
				var lamp := _mesh(light)
				lamp.visible = false
				_attach.call(_root, lamps[0], lamp)
				continue
			part.position = at - origin
			_attach.call(_root, path, part)
	if free:
		_fail.call("Türblätter ohne Tür im Profil: %s" % ", ".join(free))


## Außenfläche eines Türblatts entlang der Schließkante, von unten nach oben. Lage und Form folgen dem 48T in Brandenburg, bei den übrigen Wagen sind sie angenommen.
func _edge(leaf: Mesh, side: float, at_rear: bool) -> Array[Vector3]:
	var box := leaf.get_aabb()
	var middle := box.end.z - STRIP_FRAME_M / 2.0 if at_rear else box.position.z + STRIP_FRAME_M / 2.0
	var faces := leaf.get_faces()
	var rows: Array[Vector3] = []
	for share in STRIP_ROWS:
		var y := box.position.y + box.size.y * share
		var out := -INF
		for t in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(side * 3.0, y, middle), Vector3(-side, 0, 0), faces[t], faces[t + 1], faces[t + 2])
			if hit != null:
				out = maxf(out, (hit as Vector3).x * side)
		if out > -INF:
			rows.append(Vector3(side * out, y, middle))
	if rows.size() < 2:
		_fail.call("Für die Türleuchte fehlt das Türblatt")
	return rows


## Mitte des Tasters auf der Außenfläche des Türblatts, INF wenn dort nichts ist.
func _push_spot(leaf: Mesh, side: float, at_rear: bool) -> Vector3:
	var box := leaf.get_aabb()
	var away := STRIP_FRAME_M / 2.0 + PUSH_AWAY_M
	var z := box.end.z - away if at_rear else box.position.z + away
	var y := box.position.y + box.size.y * PUSH_ROW
	var faces := leaf.get_faces()
	var out := -INF
	for t in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(side * 3.0, y, z), Vector3(-side, 0, 0), faces[t], faces[t + 1], faces[t + 2])
		if hit != null:
			out = maxf(out, (hit as Vector3).x * side)
	return Vector3(side * out, y, z) if out > -INF else Vector3.INF


## Kreisscheibe oder Ring auf der Wagenseite.
static func _disc(kit: Builder, material: String, middle: Vector3, side: float, raised: float, inner: float, outer: float, color: Color, corners := 16) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in corners:
		var turn := TAU * i / corners
		for radius: float in [inner, outer]:
			points.append(middle + Vector3(side * raised, sin(turn) * radius, cos(turn) * radius))
			normals.append(Vector3(side, 0, 0))
	for i in corners:
		var a := i * 2
		var b := (i + 1) % corners * 2
		var quad := [a, a + 1, b + 1] if inner == 0.0 else [a, a + 1, b + 1, a, b + 1, b]
		if side < 0.0:
			for k in range(0, quad.size(), 3):
				var swap: int = quad[k + 1]
				quad[k + 1] = quad[k + 2]
				quad[k + 2] = swap
		indices.append_array(quad)
	kit.add(material, points, normals, indices, color)


## Senkrechtes Band auf den Punkten von _edge(), um raised abgehoben.
static func _ribbon(kit: Builder, material: String, rows: Array[Vector3], side: float, raised: float, width: float, color: Color) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for row in rows:
		for z: float in [-width / 2.0, width / 2.0]:
			points.append(row + Vector3(side * raised, 0, z))
			normals.append(Vector3(side, 0, 0))
	for i in rows.size() - 1:
		var a := i * 2
		indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2] if side > 0.0 else [a, a + 2, a + 1, a + 1, a + 2, a + 3])
	kit.add(material, points, normals, indices, color)


## Leuchten sind anfangs aus, die Darstellung schaltet sie nach dem Zustand des Fahrzeugs.
func _lights(wagon: String, path: String, origin: Vector3) -> void:
	var parts: Dictionary = _profile.visual.get("part_nodes", {})
	for pair: Array in [["headlights", "Light_Front"], ["taillights", "Light_Rear"], ["brakelights", "Light_Brake"], ["indicators_left", "Light_Blinker_L"],
			["indicators_right", "Light_Blinker_R"]]:
		for item: String in parts.get(pair[0], []):
			if not item.begins_with(path + "/"):
				continue
			var found := _parts(wagon, pair[1])
			if found.is_empty():
				_fail.call("%s hat kein %s für %s" % [wagon, pair[1], item])
				continue
			var kit := Builder.new()
			for name: String in found:
				_take(kit, name, origin)
			var part := _mesh(kit)
			part.visible = false
			_attach.call(_root, item, part)


## Gehobene und abgesenkte Stellung als eigene Netze. Die Datei liefert eine Stellung, die andere folgt aus den Gelenken.
func _pantographs(wagon: String, body: Dictionary, origin: Vector3) -> void:
	var parts: Dictionary = _profile.visual.get("part_nodes", {})
	var path: String = _profile.visual.body_nodes[body.id] + "/"
	for item: String in parts.get("pantograph_raised", []) + parts.get("pantograph_lowered", []):
		if item.begins_with(path) and _parts(wagon, "Pantograph_Base").is_empty():
			_fail.call("%s hat kein Pantograph_Base für %s" % [wagon, item])
	var bases := _parts(wagon, "Pantograph_Base")
	var arms: Array = parts.get("pantographs", []).filter(func(items: Array) -> bool: return items[0].begins_with(path))
	if parts.has("pantographs") and arms.size() != bases.size():
		_fail.call("%s hat %d Stromabnehmer statt %d" % [wagon, bases.size(), arms.size()])
		return
	for base: String in bases:
		var number := base.trim_prefix("Pantograph_Base")
		if not _profile.pantographs.any(func(entry: Dictionary) -> bool: return absf(entry.offset_m.value - _place(base).z) < TOLERANCE_M):
			_fail.call("Stromabnehmer bei %.3f m fehlt im Profil" % _place(base).z)
		var foot := _place("Pantograph_LowerArm" + number)
		var knee := _place("Pantograph_UpperArm" + number)
		var head := _place("Pantograph_Head" + number)
		if arms:
			# Abgesenkt und beweglich: Jeder Knoten liegt in seinem unteren Gelenk, die App rechnet daraus jede Stellung.
			# Scherenstromabnehmer: Die vordere Hälfte ist das Spiegelbild der hinteren, der Kopf steigt senkrecht.
			var scissor := _nodes.has("Pantograph_FrontLowerArm" + number)
			var low := foot + (Vector3(0, 0.10, head.z - foot.z) if scissor else Vector3(0, 0.045, -0.28))
			var folded := _knee(foot, low, knee.distance_to(foot), head.distance_to(knee))
			var items: Array = arms[bases.find(base)]
			for piece: Array in [["Pantograph_LowerArm", foot, _swing(foot, knee, foot, folded)], ["Pantograph_UpperArm", folded, _swing(knee, head, folded, low)],
					["Pantograph_Head", low, Transform3D(Basis.IDENTITY, low - head)]]:
				var kit := Builder.new()
				_take(kit, piece[0] + number, piece[1], "", [], Callable(), piece[2])
				var part := _mesh(kit)
				part.position = piece[1] - origin
				_attach.call(_root, items[["Pantograph_LowerArm", "Pantograph_UpperArm", "Pantograph_Head"].find(piece[0])], part)
			if scissor:
				var centre := _place(base).z
				var flip := func(p: Vector3) -> Vector3: return Vector3(p.x, p.y, 2.0 * centre - p.z)
				for piece: Array in [["Pantograph_FrontLowerArm", 0, foot, _swing(flip.call(foot), flip.call(knee), flip.call(foot), flip.call(folded))],
						["Pantograph_FrontUpperArm", 1, folded, _swing(flip.call(knee), flip.call(head), flip.call(folded), flip.call(low))]]:
					var at: Vector3 = flip.call(piece[2])
					var kit := Builder.new()
					_take(kit, piece[0] + number, at, "", [], Callable(), piece[3])
					var part := _mesh(kit)
					part.position = at - origin
					_attach.call(_root, items[piece[1]] + "Vorn", part)
			continue
		for state: Array in [["pantograph_raised", Vector3(0, 5.40, foot.z + 0.20)], ["pantograph_lowered", foot + Vector3(0, 0.045, -0.28)]]:
			var target: Vector3 = state[1]
			var bend := _knee(foot, target, knee.distance_to(foot), head.distance_to(knee))
			var items: Array = parts.get(state[0], []).filter(func(item: String) -> bool: return item.begins_with(path))
			# Mehrere Stromabnehmer auf einem Wagenkasten: jeder bekommt einen eigenen Knoten, der vordere den ersten.
			if bases.size() > 1:
				items = [items[bases.find(base)]] if items.size() == bases.size() else []
				if items.is_empty():
					_fail.call("%s hat %d Stromabnehmer, das Profil nennt eine andere Zahl" % [wagon, bases.size()])
			for item: String in items:
				var kit := Builder.new()
				_take(kit, base, origin)
				_take(kit, "Pantograph_LowerArm" + number, origin, "", [], Callable(), _swing(foot, knee, foot, bend))
				_take(kit, "Pantograph_UpperArm" + number, origin, "", [], Callable(), _swing(knee, head, bend, target))
				_take(kit, "Pantograph_Head" + number, origin, "", [], Callable(), Transform3D(Basis.IDENTITY, target - head))
				var part := _mesh(kit)
				part.visible = state[0] == "pantograph_raised"
				_attach.call(_root, item, part)


## Knie eines Einholm-Stromabnehmers aus den Längen beider Arme. Es zeigt nach hinten.
func _knee(foot: Vector3, head: Vector3, lower: float, upper: float) -> Vector3:
	var chord := head - foot
	var along := (lower * lower - upper * upper + chord.length_squared()) / (2.0 * chord.length())
	var height := lower * lower - along * along
	if height <= 0.0:
		_fail.call("Stromabnehmer erreicht seine Stellung nicht")
		return foot.lerp(head, 0.5)
	var way := chord.normalized()
	return foot + way * along + Vector3(0, -way.z, way.y) * sqrt(height)


## Drehung um x und Verschiebung, die die Strecke from_a, from_b auf to_a, to_b legt.
func _swing(from_a: Vector3, from_b: Vector3, to_a: Vector3, to_b: Vector3) -> Transform3D:
	var was := from_b - from_a
	var now := to_b - to_a
	var turn := Basis(Vector3.RIGHT, atan2(was.z, was.y) * -1.0 + atan2(now.z, now.y))
	return Transform3D(turn, to_a - turn * from_a)


## Ursprung in Schienenhöhe mittig zwischen den Radsätzen. Die beiden Räder einer Achse werden ein Radsatz, der um seine x-Achse dreht.
func _bogie(i: int) -> void:
	var bogie: Dictionary = _profile.bogies[i]
	var name := "Bogie_%02d" % (i + 1)
	var path: String = _profile.visual.bogie_nodes[bogie.id]
	var origin := Vector3(0, 0, _place(name).z)
	_check(name, origin.z, bogie.offset_m.value)
	var node := Node3D.new()
	node.position = origin
	_attach.call(_root, path, node)
	var frame := Builder.new()
	_take(frame, name, origin)
	_attach.call(_root, path + "/Rahmen", _mesh(frame))
	var axles := {}
	for wheel: String in _parts(name, "Wheel_"):
		axles.get_or_add(snappedf(_place(wheel).z, 0.001), []).append(wheel)
	var order := axles.keys()
	order.sort()
	var paths: Array = _profile.visual.get("part_nodes", {}).get("wheelsets", {}).get(bogie.id, [])
	if order.is_empty() or paths and paths.size() != order.size():
		_fail.call("%s hat %d Achsen statt %d" % [name, order.size(), paths.size()])
		return
	_check("Achsstand von " + name, order[-1] - order[0], bogie.wheelbase_m.value)
	for k in order.size():
		var wheels: Array = axles[order[k]]
		var at := Vector3(0, _place(wheels[0]).y, order[k])
		_check("Radachse von " + name, at.y, bogie.wheel_diameter_mm.value / 2000.0)
		if _profile.gauge_mm.value:
			_check("Spurweite von " + name, absf(_place(wheels[0]).x - _place(wheels[-1]).x), _profile.gauge_mm.value / 1000.0)
		var kit := Builder.new()
		for wheel: String in wheels:
			_take(kit, wheel, at)
		var part := _mesh(kit)
		part.position = at - origin
		_attach.call(_root, paths[k] if paths else "%s/Achse%d" % [path, k + 1], part)
