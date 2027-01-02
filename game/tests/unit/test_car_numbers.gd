extends "res://addons/gut/test.gd"
## Echte Wagennummern: Zuteilung ohne Doppelte und Ziffern an der richtigen Stelle.

const CarNumbers := preload("res://systems/rendering/car_numbers.gd")


class City:
	extends TvCityPackage
	var cars := {}

	func vehicle(id: StringName) -> Dictionary:
		return cars[String(id)]

	func vehicle_ids() -> PackedStringArray:
		return PackedStringArray(cars.keys())


func _profile(id: String, numbers: Array, rows: Array, unit := "") -> Dictionary:
	var out := {"id": id, "visual": {"part_nodes": {"fleet_numbers": rows}}, "operation": {"fleet_numbers": {"value": numbers}} if not numbers.is_empty() else {}}
	if unit != "":
		out.coupling = {"unit": unit, "count": rows.size()}
	return out


func _numbers() -> CarNumbers:
	var city := City.new()
	city.cars = {"vh-a": _profile("vh-a", [110.0, 111.0, 112.0, 113.0], [["A/Nr_110"]], "vh-a"), "vh-zug": _profile("vh-zug", [], [["A/Nr_110"], ["B/Nr_111"]], "vh-a")}
	var out := CarNumbers.new()
	out.setup(city)
	return out


func test_nobody_shares_a_number() -> void:
	var numbers := _numbers()
	var city: City = numbers._city
	var taken := []
	for i in 4:
		var got := numbers.choose(city.cars["vh-a"], "kurs-%d" % i, 0, taken)
		assert_eq(got.size(), 1)
		assert_has([110, 111, 112, 113], got[0])
		assert_does_not_have(taken, got[0])
		taken.append_array(got)
	assert_eq(numbers.choose(city.cars["vh-a"], "fünfter", 0, taken), PackedInt32Array([0]), "mehr Wagen gibt es nicht")
	assert_eq(numbers.choose(city.cars["vh-a"], "eigener", 112, []), PackedInt32Array([112]))
	assert_eq(numbers.choose(city.cars["vh-a"], "kurs-1", 0, []), numbers.choose(city.cars["vh-a"], "kurs-1", 0, []), "gleicher Kurs, gleicher Wagen")


func test_a_train_takes_two_numbers_of_its_cars() -> void:
	var numbers := _numbers()
	var got := numbers.choose((numbers._city as City).cars["vh-zug"], "zug", 113, [110])
	assert_eq(got.size(), 2)
	assert_eq(got[0], 113)
	assert_has([111, 112], got[1])


## Ein Schild vorn und an beiden Seiten, leicht gewölbt: Die neue Nummer sitzt an denselben Stellen, gleich hoch und auf der Fläche.
func test_digits_keep_place_height_and_curve() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	for face: Vector3 in [Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT]:
		var right := Vector3.UP.cross(face)
		for p: Vector3 in CarNumbers._glyphs("110")[0]:
			var s: float = p.x * 0.5
			v.append(right * s + Vector3.UP * (0.8 + p.y * 0.5) + face * (1.0 - 0.6 * s * s))
			n.append(face)
			c.append(Color.BLACK if face == Vector3.FORWARD else Color.WHITE)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	var index := PackedInt32Array()
	var size: int = CarNumbers._glyphs("110")[0].size()
	for k in 3:
		for i: int in CarNumbers._glyphs("110")[2]:
			index.append(k * size + i)
	arrays[Mesh.ARRAY_INDEX] = index
	var old := ArrayMesh.new()
	old.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var made := CarNumbers._written(old, "110", "113")
	assert_almost_eq(made.get_aabb().position.y, old.get_aabb().position.y, 0.01)
	assert_almost_eq(made.get_aabb().size.y, old.get_aabb().size.y, 0.02)
	var faces := {}
	var painted: PackedColorArray = made.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var points: PackedVector3Array = made.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in points.size():
		var p := points[i]
		var face := Vector3.FORWARD if p.z < -0.8 else Vector3(signf(p.x), 0, 0)
		faces[face] = true
		assert_eq(painted[i], Color.BLACK if face == Vector3.FORWARD else Color.WHITE, "Farbe je Seite")
		var s := p.dot(Vector3.UP.cross(face))
		assert_almost_eq(p.dot(face), 1.0 - 0.6 * s * s, 0.004)
	assert_eq(faces.size(), 3, "vorn, links und rechts")
	var box := made.get_aabb()
	assert_almost_eq(box.position.x, -1.0, 0.01)
	assert_almost_eq(box.end.x, 1.0, 0.01)
