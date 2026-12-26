extends RefCounted
## Zusammenstöße der Bahnen mit Straßenfahrzeugen und mit Bahnen auf kreuzenden Gleisen. Der Stoß tauscht Impuls entlang der
## Berührungsnormalen aus; die Bahn kann sich nur längs ihres Gleises bewegen, das Auto rutscht und dreht sich frei. Rückprall, Reibung und
## Fahrzeugmaße sind Annahmen. Verformung wird nicht gerechnet.

const HALF_TRAM_M := 1.25
## Bahnen gegen Bahnen rechnen schmaler, damit Nachbargleise mit engem Abstand nicht als Berührung gelten.
const HALF_CLASH_M := 1.12
const PIECE_M := 4.0
const RESTITUTION := 0.12
const SLIDE_MPS2 := 6.0
const ROLL_MAX_DEG := 14.0


class Wreck:
	var position := Vector2.ZERO
	var height := 0.0
	var velocity := Vector2.ZERO
	var heading := 0.0         # Azimut in Radiant
	var spin := 0.0
	var roll := 0.0
	var age_s := 0.0


## Ein gerades Stück Bahn. first und last: Hier endet das Fahrzeug, nur dort gibt es Stirnflächen.
class Piece:
	var middle: Vector2
	var along: Vector2
	var half: float
	var height := 0.0
	var first := false
	var last := false


## Stücke einer Bahn. along zeigt in Richtung wachsender Meter des Segments.
static func pieces(track: TvTrackApi, occupied: PackedFloat64Array, front: TvTrackPosition) -> Array[Piece]:
	var out: Array[Piece] = []
	var ends: Array[Vector2] = []
	for i in range(0, occupied.size(), 3):
		var from := occupied[i + 1]
		var to := occupied[i + 2]
		var count := maxi(1, ceili((to - from) / PIECE_M))
		var before := Vector2.ZERO
		for k in count + 1:
			var spot := track.sample(PackedFloat64Array([occupied[i], lerpf(from, to, float(k) / count)]))
			var here := Vector2(spot[0], spot[1])
			if k > 0 and here.distance_to(before) > 0.05:
				var piece := Piece.new()
				piece.middle = (here + before) / 2.0
				piece.half = here.distance_to(before) / 2.0
				piece.height = spot[2]
				piece.along = (here - before).normalized()
				out.append(piece)
			if k == 0 or k == count:
				ends.append(here)
			before = here
	# Fahrzeugenden sind die Punkte, die nur einmal vorkommen.
	for end in ends:
		if ends.filter(func(e: Vector2) -> bool: return e.distance_to(end) < 0.2).size() > 1:
			continue
		for piece in out:
			if (piece.middle - piece.along * piece.half).distance_to(end) < 0.1:
				piece.first = true
			if (piece.middle + piece.along * piece.half).distance_to(end) < 0.1:
				piece.last = true
	# Alle Stücke in Fahrtrichtung der Spitze ausrichten: along folgt dem Zug von hinten nach vorn.
	var tip := track.sample(PackedFloat64Array([front.segment, front.offset_m]))
	var a := deg_to_rad(tip[3])
	var way := Vector2(sin(a), cos(a)) * (1.0 if front.facing_forward else -1.0)
	var at := Vector2(tip[0], tip[1])
	var left: Array[Piece] = out.duplicate()
	while not left.is_empty():
		var best := left[0]
		for piece in left:
			if piece.middle.distance_to(at) < best.middle.distance_to(at):
				best = piece
		if best.along.dot(way) < 0.0:
			best.along = -best.along
			var swap := best.first
			best.first = best.last
			best.last = swap
		way = best.along
		at = best.middle - best.along * best.half
		left.erase(best)
	return out


## Berührung zweier Rechtecke: [Normale von der Bahn weg, Tiefe], leer ohne Berührung.
static func touch(piece: Piece, half_wide: float, middle: Vector2, along: Vector2, half_long: float, half_broad: float) -> Array:
	var gap := middle - piece.middle
	if gap.length() > piece.half + half_long + half_wide + half_broad:
		return []
	var side := Vector2(piece.along.y, -piece.along.x)
	var broad := Vector2(along.y, -along.x)
	var best := INF
	var normal := Vector2.ZERO
	for i in 4:
		var axis: Vector2 = [piece.along, side, along, broad][i]
		var reach := piece.half * absf(piece.along.dot(axis)) + half_wide * absf(side.dot(axis)) + half_long * absf(along.dot(axis)) + half_broad * absf(broad.dot(axis))
		var depth := reach - absf(gap.dot(axis))
		if depth <= 0.0:
			return []
		var way := axis if gap.dot(axis) >= 0.0 else -axis
		# Zwischen zwei Stücken derselben Bahn gibt es keine Stirnfläche.
		var head := way.dot(piece.along)
		if head > 0.7 and not piece.last or head < -0.7 and not piece.first:
			continue
		if depth < best:
			best = depth
			normal = way
	return [normal, best] if best < INF else []


## Stoß einer Bahn mit einem Straßenfahrzeug. Gibt [Änderung des Bahntempos längs along, Aufprallgeschwindigkeit] zurück.
static func hit(wreck: Wreck, mass: float, half_long: float, half_broad: float, piece: Piece, normal: Vector2, tram_speed: float, tram_mass: float) -> Array:
	var along := Vector2(sin(wreck.heading), cos(wreck.heading))
	var broad := Vector2(along.y, -along.x)
	# Berührpunkt: die Stelle des Autos, die der Bahn am nächsten liegt.
	var towards := piece.middle - wreck.position
	var spot := along * clampf(towards.dot(along), -half_long, half_long) + broad * clampf(towards.dot(broad), -half_broad, half_broad)
	# Azimut dreht rechtsherum: Drehung um spin bewegt den Punkt (x, y) um spin * (y, -x).
	var closing := piece.along.dot(normal) * tram_speed - (wreck.velocity + Vector2(spot.y, -spot.x) * wreck.spin).dot(normal)
	if closing <= 0.0:
		return [0.0, 0.0]
	var inertia := mass * (half_long * half_long + half_broad * half_broad) / 3.0
	var arm := Vector2(spot.y, -spot.x).dot(normal)
	var share := piece.along.dot(normal)
	var push := (1.0 + (RESTITUTION if closing > 1.0 else 0.0)) * closing / (1.0 / mass + arm * arm / inertia + share * share / tram_mass)
	wreck.velocity += normal * push / mass
	wreck.spin += push * arm / inertia
	if closing > 3.0:
		wreck.roll = clampf(wreck.roll + signf(normal.dot(broad)) * closing * 0.6, -ROLL_MAX_DEG, ROLL_MAX_DEG)
	return [-push * share / tram_mass, closing]


## Rutschen bis zum Stillstand.
static func slide(wreck: Wreck, delta_s: float) -> void:
	wreck.position += wreck.velocity * delta_s
	wreck.heading += wreck.spin * delta_s
	wreck.velocity = wreck.velocity.move_toward(Vector2.ZERO, SLIDE_MPS2 * delta_s)
	wreck.spin = move_toward(wreck.spin, 0.0, 3.0 * delta_s)
	wreck.roll = move_toward(wreck.roll, 0.0, 8.0 * delta_s)


## Stoß zweier Bahnen auf verschiedenen Gleisen: [Änderung a, Änderung b, Aufprall], leer ohne Annäherung.
static func clash(a: Piece, a_speed: float, a_mass: float, b: Piece, b_speed: float, b_mass: float, normal: Vector2) -> Array:
	var mine := a.along.dot(normal)
	var theirs := b.along.dot(normal)
	var closing := mine * a_speed - theirs * b_speed
	if closing <= 0.05:
		return []
	var push := (1.0 + (RESTITUTION if closing > 1.0 else 0.0)) * closing / (mine * mine / a_mass + theirs * theirs / b_mass)
	return [-push * mine / a_mass, push * theirs / b_mass, closing]
