extends RefCounted
## Bausatz der Fahrleitung: Masten, Ausleger, Querseile, Leuchten und Gewichte. Nullpunkt ist der Mastfuß auf Höhe der
## Schienenoberkante, +x zeigt zum Gleis, z läuft am Gleis entlang. Maße sind angenommen, solange das Paket keine nennt.
## fine = false baut dieselbe Form sparsam für die Ferne.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")

const TOP_M := 7.6
const WIRE_M := 5.5
## So hoch über dem Fahrdraht setzt das Rohr des Auslegers an.
const TUBE_M := 0.62
const STEEL := Color(0.45, 0.47, 0.48, 0.0)
const DARK := Color(0.16, 0.17, 0.18, 0.0)
const CONCRETE := Color(0.58, 0.565, 0.535, 0.0)
const PORCELAIN := Color(0.33, 0.40, 0.45, 0.0)
const FIBRE := Color(0.62, 0.59, 0.47, 0.0)
const ROPE := Color(0.24, 0.25, 0.25, 0.0)
const COPPER := Color(0.42, 0.29, 0.19, 0.0)
const LENS := Color(1.0, 0.84, 0.58, 0.5)


## Halbmesser des Mastes in der Höhe y.
static func radius(shape: String, top: float, y: float) -> float:
	match shape:
		"polygon":
			return lerpf(0.150, 0.082, clampf(y / top, 0.0, 1.0))
		"spun_concrete":
			return lerpf(0.210, 0.130, clampf(y / top, 0.0, 1.0))
	return 0.137 if y < top * 0.46 else 0.110 if y < top * 0.78 else 0.084


static func mast(kit: MeshTools, shape: String, top: float, fine: bool) -> void:
	var up := Vector3.UP
	match shape:
		"polygon":
			kit.turned(Vector3(0, -0.3, 0), up * top, PackedVector2Array([Vector2(0, 0.150), Vector2(top + 0.3, 0.082), Vector2(top + 0.33, 0.045), Vector2(top + 0.33, 0.0)]), STEEL, 12 if fine else 6)
			if fine:
				kit.box(Vector3(0, 0.015, 0), Vector3(0.44, 0.03, 0.44), STEEL)
				for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					kit.rod(Vector3(corner.x * 0.175, 0.03, corner.y * 0.175), Vector3(corner.x * 0.175, 0.085, corner.y * 0.175), 0.016, DARK, 6)
		"spun_concrete":
			kit.turned(Vector3(0, -0.4, 0), up * top, PackedVector2Array([Vector2(0, 0.215), Vector2(top + 0.4, 0.130), Vector2(top + 0.42, 0.110), Vector2(top + 0.42, 0.0)]), CONCRETE, 16 if fine else 7)
		_:
			var a := top * 0.46 + 0.3
			var b := top * 0.78 + 0.3
			if not fine:
				kit.turned(Vector3(0, -0.3, 0), up * top, PackedVector2Array([Vector2(0, 0.137), Vector2(a, 0.137), Vector2(a, 0.110), Vector2(b, 0.110), Vector2(b, 0.084), Vector2(top + 0.3, 0.084)]), STEEL, 6)
				return
			kit.turned(Vector3(0, -0.3, 0), up * top, PackedVector2Array([Vector2(0, 0.137), Vector2(a, 0.137), Vector2(a + 0.09, 0.110), Vector2(b, 0.110), Vector2(b + 0.08, 0.084),
				Vector2(top + 0.3, 0.084), Vector2(top + 0.33, 0.060), Vector2(top + 0.335, 0.0)]), STEEL, 14)
			kit.turned(Vector3(0, -0.3, 0), up, PackedVector2Array([Vector2(0, 0.34), Vector2(0.33, 0.34), Vector2(0.35, 0.31), Vector2(0.35, 0.137)]), CONCRETE, 16)
			kit.turned(Vector3(0, 0.05, 0), up, PackedVector2Array([Vector2(0, 0.180), Vector2(0.02, 0.180), Vector2(0.09, 0.140)]), STEEL, 14)
	if fine and shape != "spun_concrete":
		kit.box(Vector3(-radius(shape, top, 0.85) + 0.004, 0.85, 0), Vector3(0.02, 0.32, 0.115), STEEL)      # Revisionsklappe
		var r := radius(shape, top, 0.2)
		kit.tube(PackedVector3Array([Vector3(0.05, 0.24, -r + 0.01), Vector3(0.07, 0.25, -r - 0.05), Vector3(0.08, 0.10, -r - 0.07), Vector3(0.08, -0.05, -r - 0.07)]), 0.009, COPPER, 5)


static func _collar(kit: MeshTools, r: float, y: float, toward: Vector3) -> Vector3:
	kit.turned(Vector3(0, y - 0.045, 0), Vector3(0, y + 0.045, 0), PackedVector2Array([Vector2(0, r), Vector2(0, r + 0.014), Vector2(0.09, r + 0.014), Vector2(0.09, r)]), DARK, 12)
	kit.box(Vector3(0, y, 0) + toward * (r + 0.03), Vector3(0.08, 0.075, 0.05), DARK, Basis(toward, Vector3.UP, toward.cross(Vector3.UP)))
	return Vector3(0, y, 0) + toward * (r + 0.05)


## Isolator mit Schirmen von a nach b.
static func insulator(kit: MeshTools, a: Vector3, b: Vector3, r: float, sheds: int) -> void:
	var length := a.distance_to(b)
	var profile := PackedVector2Array([Vector2(0, 0.022), Vector2(0.05, 0.022), Vector2(0.05, 0.014)])
	var step := (length - 0.10) / sheds
	for i in sheds:
		var at := 0.05 + step * i
		profile.append_array([Vector2(at + step * 0.25, 0.014), Vector2(at + step * 0.45, r), Vector2(at + step * 0.85, 0.014)])
	profile.append_array([Vector2(length - 0.05, 0.022), Vector2(length, 0.022)])
	kit.turned(a, b, profile, PORCELAIN, 9)


## Ausleger mit Zugseil über ein oder mehrere Gleise. reach: Abstände Mast zu Fahrdraht in m, wire: Höhe des Fahrdrahts über dem Mastfuß.
static func bracket(kit: MeshTools, shape: String, top: float, reach: PackedFloat64Array, wire: float, fine: bool) -> void:
	var far := reach[0]
	for metre in reach:
		far = maxf(far, metre)
	var tube_y := minf(wire + TUBE_M, top - 0.35)
	var head_y := minf(tube_y + 0.95 + 0.06 * maxf(0.0, far - 3.0), top - 0.10)
	var tip := Vector3(far + 0.35, tube_y + 0.06, 0)
	if not fine:
		kit.rod(Vector3(0, tube_y, 0), tip, 0.036, STEEL, 4)
		kit.rod(Vector3(0, head_y, 0), Vector3(tip.x * 0.72, tube_y + 0.07, 0), 0.010, ROPE, 3)
		return
	var foot := _collar(kit, radius(shape, top, tube_y), tube_y, Vector3.RIGHT)
	var head := _collar(kit, radius(shape, top, head_y), head_y, Vector3.RIGHT)
	var along := (tip - foot).normalized()
	insulator(kit, foot, foot + along * 0.42, 0.058, 6)
	var thick := 0.0275 if far < 5.0 else 0.034
	var length := foot.distance_to(tip)
	kit.turned(foot + along * 0.42, tip, PackedVector2Array([Vector2(0, 0.0), Vector2(0, thick + 0.007), Vector2(0.02, thick), Vector2(length - 0.42, thick), Vector2(length - 0.42, 0.0)]), FIBRE, 10)
	var on := func(x: float) -> Vector3: return foot + along * ((x - foot.x) / along.x)
	var eye: Vector3 = on.call(tip.x * 0.72) + Vector3(0, thick + 0.02, 0)
	kit.turned(eye - Vector3(0.035, thick + 0.02, 0), eye + Vector3(0.035, -thick - 0.02, 0), PackedVector2Array([Vector2(0, thick), Vector2(0, thick + 0.010), Vector2(0.07, thick + 0.010), Vector2(0.07, thick)]), DARK, 10)
	var pull := (eye - head).normalized()
	kit.rod(head, head + pull * 0.30, 0.010, STEEL, 5)
	insulator(kit, head + pull * 0.30, head + pull * 0.70, 0.040, 5)
	kit.rod(head + pull * 0.70, eye, 0.0075, ROPE, 4)
	for metre in reach:
		var line := Vector3(metre, wire, 0)
		var above: Vector3 = on.call(metre)
		hanger(kit, above - Vector3(0, thick, 0), line, Vector3.BACK)
		# Der Seitenhalter hängt zum Mast hin, damit er bei zwei Gleisen nicht am zweiten Draht vorbeimuss.
		var hold: Vector3 = on.call(maxf(metre - 0.72, foot.x + 0.5))
		var knee := Vector3(hold.x, wire + 0.27, 0)
		kit.rod(hold, knee, 0.013, STEEL, 6)
		steady(kit, knee, line)


## Aufhängung an einem Punkt über dem Draht: Rolle und zwei schräge Seile am Gleis entlang.
static func hanger(kit: MeshTools, above: Vector3, wire: Vector3, along: Vector3) -> void:
	var roll := above - Vector3(0, 0.05, 0)
	var across := along.cross(Vector3.UP)
	kit.rod(roll - across * 0.016, roll + across * 0.016, 0.030, STEEL, 8)
	for side: float in [-1.0, 1.0]:
		var clamp_at := wire + along * side * 0.75
		kit.rod(roll + along * side * 0.028, clamp_at + Vector3(0, 0.03, 0), 0.0045, ROPE, 3)
		kit.rod(clamp_at - Vector3(0, 0.005, 0), clamp_at + Vector3(0, 0.045, 0), 0.011, DARK, 4)


## Gebogener Seitenhalter vom Knie zum Draht.
static func steady(kit: MeshTools, knee: Vector3, wire: Vector3) -> void:
	var flat := Vector3(knee.x - wire.x, 0, knee.z - wire.z)
	var length := flat.length()
	var toward := flat / length
	var rise := knee.y - wire.y
	kit.tube(PackedVector3Array([knee, wire + toward * length * 0.76 + Vector3(0, rise + 0.035, 0), wire + toward * length * 0.42 + Vector3(0, rise - 0.02, 0),
		wire + toward * 0.10 + Vector3(0, 0.07, 0), wire + Vector3(0, 0.025, 0)]), 0.0105, STEEL, 5)


## Quertragwerk zwischen zwei Masten: Tragseil mit Durchhang und Richtseil, daran die Fahrdrähte. a und b: Mastfüße, wires: Lage der Drähte.
static func cross_span(kit: MeshTools, a: Vector3, b: Vector3, top_a: float, top_b: float, r: float, wires: PackedVector3Array, fine: bool) -> void:
	var way := Vector3(b.x - a.x, 0, b.z - a.z)
	var span := way.length()
	way /= span
	var along := way.cross(Vector3.UP)
	var wire_y := 0.0
	for wire in wires:
		wire_y = maxf(wire_y, wire.y)
	var high_a := a.y + top_a - 0.45
	var high_b := b.y + top_b - 0.45
	var carry := func(x: float) -> Vector3:
		var f := x / span
		return Vector3(a.x, 0, a.z) + way * x + Vector3(0, lerpf(high_a, high_b, f) - 1.4 * f * (1.0 - f), 0)
	var guide := func(x: float) -> Vector3: return Vector3(a.x, 0, a.z) + way * x + Vector3(0, wire_y + 0.42 - 0.08 * (x / span) * (1.0 - x / span), 0)
	for rope: Callable in [carry, guide]:
		var points := PackedVector3Array()
		var steps := 14 if fine else 6
		for i in steps + 1:
			points.append(rope.call(lerpf(r + 0.05, span - r - 0.05, float(i) / steps)))
		kit.tube(points, 0.008 if fine else 0.012, ROPE, 4 if fine else 3)
		if fine:
			for x: float in [r + 0.35, span - r - 0.77]:
				insulator(kit, rope.call(x), rope.call(x + 0.42), 0.040, 5)
	if not fine:
		return
	for i in wires.size():
		var x := (wires[i] - Vector3(a.x, 0, a.z)).dot(way)
		var low: Vector3 = guide.call(x)
		kit.rod(carry.call(x), low, 0.0045, ROPE, 3)
		hanger(kit, low, wires[i], along)
		var hold: Vector3 = guide.call(x + (0.7 if i % 2 else -0.7))
		var knee := Vector3(hold.x, wires[i].y + 0.27, hold.z)
		kit.rod(hold, knee, 0.012, STEEL, 5)
		steady(kit, knee, wires[i])


## Gebogener Lampenarm. side: +1 zum Gleis, -1 vom Gleis weg. Ergebnis: Abstand der Leuchte vom Mast in x.
static func lamp(kit: MeshTools, shape: String, top: float, side: float, fine: bool) -> float:
	var y := top - 0.42
	var out := 1.5
	var r := radius(shape, top, y)
	var points := PackedVector3Array()
	var steps := 8 if fine else 3
	for i in steps + 1:
		var a := PI / 2.0 * i / steps
		points.append(Vector3(side * (r * 0.6 + (out - r * 0.6) * (1.0 - cos(a))), y + 0.55 * sin(a), 0))
	kit.tube(points, 0.027, STEEL, 7 if fine else 4)
	var end := points[points.size() - 1]
	kit.box(end + Vector3(side * 0.26, 0, 0), Vector3(0.62, 0.075, 0.25), STEEL)
	kit.box(end + Vector3(side * 0.29, -0.040, 0), Vector3(0.42, 0.016, 0.19), LENS)
	if fine:
		kit.turned(Vector3(0, y - 0.09, 0), Vector3.UP * (y + 1.0), PackedVector2Array([Vector2(0, r), Vector2(0, r + 0.011), Vector2(0.18, r + 0.011), Vector2(0.18, r)]), STEEL, 12)
	return side * (out + 0.29)


## Abspannung mit Gewichten neben dem Mast.
static func weights(kit: MeshTools, shape: String, top: float, wire: float) -> void:
	var y := wire + 0.45
	var r := radius(shape, top, y)
	var x := -r - 0.22
	for height: float in [y, 1.0]:
		_collar(kit, radius(shape, top, height), height, Vector3.LEFT)
	for wheel: Vector2 in [Vector2(-0.03, 0.24), Vector2(0.03, 0.13)]:
		kit.turned(Vector3(x + wheel.x - 0.012, y, 0), Vector3(x + wheel.x + 1.0, y, 0), PackedVector2Array([Vector2(0, 0.0), Vector2(0, wheel.y), Vector2(0.008, wheel.y - 0.014), Vector2(0.016, wheel.y - 0.014), Vector2(0.024, wheel.y), Vector2(0.024, 0.0)]), STEEL, 18)
	kit.rod(Vector3(-r, y, 0), Vector3(x - 0.06, y, 0), 0.018, DARK, 7)
	kit.rod(Vector3(x - 0.03, y, -0.23), Vector3(x - 0.03, 2.4, -0.23), 0.006, ROPE, 4)
	for i in 9:
		kit.turned(Vector3(x - 0.03, 1.55 + i * 0.085, -0.23), Vector3(x - 0.03, 9.0, -0.23), PackedVector2Array([Vector2(0, 0.0), Vector2(0, 0.155), Vector2(0.004, 0.165), Vector2(0.072, 0.165), Vector2(0.076, 0.155), Vector2(0.076, 0.0)]), CONCRETE, 14)
	for side: float in [-0.2, 0.2]:
		kit.rod(Vector3(x - 0.03, 0.35, -0.23 + side), Vector3(x - 0.03, 3.3, -0.23 + side), 0.012, STEEL, 5)
	for height: float in [0.40, 3.25]:
		kit.box(Vector3(x - 0.03, height, -0.23), Vector3(0.05, 0.04, 0.46), STEEL)
		kit.rod(Vector3(x - 0.03, height, -0.23), Vector3(0, height, 0), 0.016, STEEL, 5)
