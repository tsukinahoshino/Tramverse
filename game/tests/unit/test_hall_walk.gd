extends "res://addons/gut/test.gd"
## Gang durch die Abstellhalle: Jeder Weg beginnt, wo der vorige endet, führt um Wagen und Möbel herum und ruckt nicht.

const Hall := preload("res://systems/rendering/depot_hall.gd")
const Walk := preload("res://systems/rendering/walk.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")
const PLACES: Array[StringName] = [&"", &"front", &"doors", &"running-gear", &"roof", &"interior", &"cab"]
const SEAT := Vector3(0, 1.95, 1.38)

var _cars: Array[Dictionary] = []


func before_all() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../vehicles-src")
	for id in DirAccess.get_directories_at(folder):
		var path := folder.path_join(id + "/vehicle.json")
		if FileAccess.file_exists(path):
			_cars.append(JSON.parse_string(FileAccess.get_file_as_string(path)))
	assert_gt(_cars.size(), 15, "Alle Wagen der Flotte")


func _hall(profile: Dictionary) -> Hall:
	var hall := Hall.new()
	add_child_autofree(hall)
	hall.build(profile, 1.435, Surfaces.new())
	return hall


func _room(profile: Dictionary) -> Vector3:
	return Vector3(-0.30, 1.98, profile.bodies[0].length_m.value * 0.76)


func _stand(hall: Hall, profile: Dictionary, place: StringName) -> Vector3:
	return SEAT if place == &"cab" else _room(profile) if place == &"interior" else hall.spot(place).origin


func test_every_way_joins_its_places() -> void:
	for profile in _cars:
		var hall := _hall(profile)
		for i in PLACES.size() - 1:
			var way := hall.way(PLACES[i], PLACES[i + 1], SEAT, _room(profile))
			var points: PackedVector3Array = way.points
			var told := "%s: %s nach %s" % [profile.id, PLACES[i], PLACES[i + 1]]
			if PLACES[i] != &"":
				assert_lt(points[0].distance_to(_stand(hall, profile, PLACES[i])), 0.01, told + ", Anfang")
			assert_lt(points[-1].distance_to(_stand(hall, profile, PLACES[i + 1])), 0.01, told + ", Ende")
			var through: bool = PLACES[i + 1] in [&"interior", &"cab"]
			assert_eq(way.dark.x >= 0, through, told + ": dunkel nur an einer Tür")


func test_nobody_walks_through_the_car_or_the_furniture() -> void:
	for profile in _cars:
		var hall := _hall(profile)
		var side: float = profile.width_m.value / 2.0
		var length: float = profile.length_m.value
		for i in PLACES.size() - 1:
			var walk := Walk.new(hall.way(PLACES[i], PLACES[i + 1], SEAT, _room(profile)).points)
			var inside: bool = PLACES[i + 1] in [&"interior", &"cab"]
			var hit := ""
			var d := 0.0
			while d < walk.length():
				var at := walk.point(d)
				if not inside and absf(at.x) < side + 0.2 and at.z > -0.3 and at.z < length and at.y < 3.6:
					hit = "im Wagen bei %s" % at
				if at.x > 4.45 and at.z < 6.9 - Hall.ROOM_AHEAD_M:
					hit = "in Werkbank oder Schrank bei %s" % at
				if at.x < -5.9 and at.z > 2.2 - Hall.ROOM_AHEAD_M:
					hit = "in den Sandkisten bei %s" % at
				if at.x > Hall.RIGHT_M - 0.3 or at.x < Hall.LEFT_M + 0.3 or at.z < 0.3 - Hall.ROOM_AHEAD_M or at.z > length + Hall.ROOM_BEHIND_M - 0.3:
					hit = "in der Wand bei %s" % at
				d += 0.05
			assert_eq(hit, "", "%s: %s nach %s" % [profile.id, PLACES[i], PLACES[i + 1]])


func test_the_walk_never_jerks() -> void:
	var hall := _hall(_cars[0])
	for i in PLACES.size() - 1:
		var way := hall.way(PLACES[i], PLACES[i + 1], SEAT, _room(_cars[0]))
		var goal := hall.spot(PLACES[i + 1]).basis if PLACES[i + 1] not in [&"interior", &"cab"] else Basis.IDENTITY
		var walk := Walk.new(way.points, hall.spot(PLACES[i]).basis if PLACES[i] not in [&"", &"interior"] else null, goal)
		var before := walk.eyes(0.0)
		var d := 0.02
		while d < walk.length():
			var now := walk.eyes(d)
			if now.origin.distance_to(before.origin) > 0.05 or now.basis.get_rotation_quaternion().angle_to(before.basis.get_rotation_quaternion()) > deg_to_rad(4.0):
				fail_test("Ruck bei %.2f m von %s nach %s" % [d, PLACES[i], PLACES[i + 1]])
				break
			before = now
			d += 0.02
		var last := walk.eyes(walk.length())
		assert_lt(last.origin.distance_to(way.points[-1]), 0.01, "Am Ziel steht der Fahrer still")
		assert_lt(rad_to_deg(last.basis.get_rotation_quaternion().angle_to(goal.get_rotation_quaternion())), 1.0, "%s: Der Blick ist am Ziel" % PLACES[i + 1])


func test_steps_follow_the_ground() -> void:
	var flat := Walk.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -7.2)]))
	assert_almost_eq(flat._between(7.2, flat._steps), 10.0, 0.01, "72 cm je Schritt")
	var stairs := Walk.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 3.29, -2.94)]))
	assert_almost_eq(stairs._between(stairs.length(), stairs._steps), 14.0, 0.01, "ein Schritt je Stufe")
	assert_gt(stairs.length(), 7.0, "Treppen dauern länger als ihr Grundriss")
	assert_false(Walk.new(PackedVector3Array([Vector3.ONE, Vector3.ONE])).is_valid())
