class_name Saloon
extends RefCounted
## Fahrgastraum eines fertig gebauten Wagens: sucht den freien Standpunkt der Fahrgastkamera und Löcher in der Verkleidung.
## Beides geschieht mit Strahlen gegen die gezeichneten Dreiecke. Rückseiten zeichnet Godot nicht, wer auf eine blickt, sieht hindurch.

## Augen eines stehenden Fahrgasts über dem Boden. Im Hochflurwagen enden die Fenster tiefer, dort darf er kleiner sein.
const EYE_M := 1.62
const EYES_M: Array[float] = [1.62, 1.50, 1.38]
## Schritt der Bodenhöhen im Gang und Ende des Fahrerraums. Davor stehen Podest und Sitz des Fahrers, dort gilt die erste Höhe danach.
const STEP_M := 0.1
const CAB_END_M := 2.4
## So nah darf dem Auge nichts kommen. Mehr Platz als ROOM_M zählt nicht.
const NEAR_M := 0.30
const ROOM_M := 0.62
const RAYS := 420
## Bevorzugte Stelle im ersten Kasten, Anteil seiner Länge: Von hier sind Türen, Sitze und das Fahrerhaus zu sehen.
const WANTED := 0.76
## Löcher unter dieser Größe, in Strahlen je Standpunkt, sind Nähte zwischen zwei Blechen.
const SEAM_RAYS := 2

## Die Verkleidung liegt genau auf der Außenhaut und schaut in die Gegenrichtung, ein Strahl träfe zufällig eine von beiden. Deshalb
## stehen gegensinnige Flächen in verschiedenen Listen.
const SPLIT := Vector3(0.31, 0.62, 0.72)
var _faces := {"hin": PackedVector3Array(), "her": PackedVector3Array(), "glas": PackedVector3Array()}
var _shape := {}
var _all := TriangleMesh.new()
var _ways := PackedVector3Array()
## Erstes Dreieck der Scheiben in _all.
var _panes_from := 0


func _init(vehicle: Node3D) -> void:
	_gather(vehicle, Transform3D.IDENTITY)
	var all := PackedVector3Array()
	for kind: String in _faces:
		if _faces[kind].is_empty():
			continue
		_shape[kind] = TriangleMesh.new()
		_shape[kind].create_from_faces(_faces[kind])
		all.append_array(_faces[kind])
	_all.create_from_faces(all)
	_panes_from = (all.size() - _faces["glas"].size()) / 3
	for i in RAYS:      # gleichmäßig über die Kugel verteilt
		var up := 1.0 - 2.0 * (i + 0.5) / RAYS
		var turn := PI * (3.0 - sqrt(5.0)) * i
		_ways.append(Vector3(cos(turn) * sqrt(1.0 - up * up), up, sin(turn) * sqrt(1.0 - up * up)))


func _gather(node: Node, to: Transform3D) -> void:
	if node is Node3D:
		if not (node as Node3D).visible:
			return
		to = to * (node as Node3D).transform
	var part := node as MeshInstance3D
	if part and part.mesh:
		for i in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = to * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var look := part.mesh.surface_get_material(i) as BaseMaterial3D
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(0, indices.size(), 3):
				var corners := PackedVector3Array([points[indices[t]], points[indices[t + 1]], points[indices[t + 2]]])
				var kind := "glas" if look and look.cull_mode == BaseMaterial3D.CULL_DISABLED else "hin" if _facing(corners, 0).dot(SPLIT) > 0.0 else "her"
				_faces[kind].append_array(corners)
	for child in node.get_children():
		_gather(child, to)


## Höhe des Bodens unter diesem Punkt des Gangs, -1 ohne Boden.
func floor_m(x: float, z: float) -> float:
	var hit := _all.intersect_ray(Vector3(x, 1.25, z), Vector3.DOWN)
	return -1.0 if hit.is_empty() else (hit.position as Vector3).y


## Bodenhöhen in der Gangmitte ab der Nase, alle STEP_M. Wo kein Boden ist, gilt der davor.
func aisle(length: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in int(length / STEP_M) + 1:
		var high := floor_m(0.0, maxf(k * STEP_M, CAB_END_M))
		out.append(high if high > 0.2 else out[-1] if k else 0.0)
	return out


## Abstand zum nächsten Teil ringsum und Anteil der Scheiben, die ein etwa waagerechter Blick zuerst trifft.
func _around(at: Vector3) -> Vector2:
	var near := ROOM_M
	var panes := 0
	var level := 0
	for way in _ways:
		var hit := _all.intersect_ray(at, way)
		if not hit.is_empty():
			near = minf(near, at.distance_to(hit.position))
		if absf(way.y) < 0.2:
			level += 1
			panes += int(not hit.is_empty() and hit.face_index >= _panes_from)
	return Vector2(near, float(panes) / level)


## Freier Platz im Gang des ersten Kastens, INF ohne. Steht jemand zwischen Haltegriffen, füllt sonst ein Griff das halbe Bild. from: Rückwand des Fahrerraums.
func eye(from: float, length: float) -> Vector3:
	var best := Vector3.INF
	var most := -INF
	var lowest := INF
	var spots := []
	for k in range(int((from + 0.5) / 0.1), int((length - 0.5) / 0.1)):
		for x: float in [0.0, -0.1, 0.1]:
			var ground := floor_m(x, k * 0.1)
			if ground > 0.2:
				lowest = minf(lowest, ground)
				spots.append(Vector3(x, ground, k * 0.1))
	for spot: Vector3 in spots:
		if spot.y > lowest + 0.62:      # eine Sitzfläche, kein Boden
			continue
		for high in EYES_M:
			var at := spot + Vector3(0, high, 0)
			var found := _around(at)
			if found.x < NEAR_M:
				continue
			var worth := found.x + found.y - 0.05 * absf(at.z - length * WANTED) - 0.05 * absf(at.x) - 0.3 * (EYE_M - high)
			if worth > most:
				most = worth
				best = at
	return best


## Blickt vom Gang aus in alle Richtungen und meldet, wo keine Vorderseite im Weg steht: [Auge, Treffer der Rückseite oder Ferne].
func holes(from: float, to: float) -> Array:
	var out := []
	var z := from + 0.3
	while z < to - 0.3:
		var ground := floor_m(0.0, z)
		var at := Vector3(0.0, (ground if ground > 0.2 else 0.36) + EYE_M, z)
		var found := []
		for way in _ways:
			var seen := _seen(at, way)
			if seen != Vector3.INF:
				found.append([at, seen])
		if found.size() > SEAM_RAYS:
			out.append_array(found)
		z += 0.45
	return out


## INF, wenn der Strahl zuerst auf eine gezeichnete Fläche trifft, sonst die Stelle, durch die man hindurchsieht.
func _seen(at: Vector3, way: Vector3) -> Vector3:
	var near := INF
	var front := INF
	for kind: String in _shape:
		var hit: Dictionary = _shape[kind].intersect_ray(at, way)
		if hit.is_empty():
			continue
		var far := at.distance_to(hit.position)
		near = minf(near, far)
		var faces: PackedVector3Array = _faces[kind]
		if kind == "glas" or _facing(faces, hit.face_index * 3).dot(way) < 0.0:      # Scheiben haben zwei Vorderseiten
			front = minf(front, far)
	return Vector3.INF if front < near + 0.005 else at + way * minf(near, 9.0)


## Blickrichtung der Vorderseite, nicht normiert. Godots Vorderseite läuft im Uhrzeigersinn.
static func _facing(faces: PackedVector3Array, i: int) -> Vector3:
	return (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i])
