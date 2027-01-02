extends "res://addons/gut/test.gd"
## Selbst durch die Halle laufen: Jede Stelle des Rundgangs ist zu Fuß erreichbar, niemand geht durch Wagen, Wände und geschlossene Türen.
## Geprüft werden die erfundene Halle mit allen Wagen und die Hallen nach dem Original mit den Wagen ihrer Stadt.

const Hall := preload("res://systems/rendering/depot_hall.gd")
const Walk := preload("res://systems/rendering/walk.gd")
const Surfaces := preload("res://systems/rendering/surfaces.gd")

var _cars: Array[Dictionary] = []
## Je Stadt mit Betriebshof: [Name, depot.json, Profile]. Von Potsdam fehlt das Quellpaket, solange niemand es importiert hat.
var _depots: Array[Array] = []


func before_all() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../vehicles-src")
	for id in DirAccess.get_directories_at(folder):
		var path := folder.path_join(id + "/vehicle.json")
		if FileAccess.file_exists(path):
			_cars.append(JSON.parse_string(FileAccess.get_file_as_string(path)))
	assert_gt(_cars.size(), 15, "Alle Wagen der Flotte")
	var sources := folder.path_join("../packages-src")
	for city in DirAccess.get_directories_at(sources):
		var path := sources.path_join(city + "/depot.json")
		if not FileAccess.file_exists(path):
			continue
		var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("../configs/import/%s.json" % city)))
		var cars: Array[Dictionary] = []
		for name: String in config.vehicles:
			cars.append(JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(name + "/vehicle.json"))))
		_depots.append([city, JSON.parse_string(FileAccess.get_file_as_string(path)), cars])
	assert_gt(_depots.size(), 3, "Hallen nach dem Original")


func _hall(profile: Dictionary) -> Hall:
	var hall := Hall.new()
	add_child_autofree(hall)
	hall.build(profile, 1.435, Surfaces.new())
	return hall


func _real_hall(depot: Array, profile: Dictionary) -> Hall:
	var hall := Hall.new()
	add_child_autofree(hall)
	var others: Array[Dictionary] = []
	others.assign(depot[2].filter(func(car: Dictionary) -> bool: return not car.has("work")))
	hall.build(profile, 1.0, Surfaces.new(), depot[1], 1.0, others)
	return hall


## Steuert den Fußgänger auf kürzestem Weg zu einem Punkt, wie es ein Spieler mit W und der Maus täte. Gibt zurück, woran es scheitert.
func _steer(stroll: Hall.Stroll, goal: Vector3, near := 0.22, run := false) -> String:
	var still := 0
	for i in 4000:
		var to := Vector2(goal.x - stroll.feet.x, goal.z - stroll.feet.z)
		if to.length() < near:
			return ""
		var turn := wrapf(atan2(-to.x, -to.y) - stroll.yaw, -PI, PI)
		var from := stroll.feet
		stroll.step(Vector2(0, clampf(to.length(), 0.25, 1.0)), Vector2(-rad_to_deg(clampf(turn, -0.3, 0.3)), 0), run, 1.0 / 60.0)
		var wrong := _wrong(stroll)
		if wrong != "":
			return wrong
		if from.distance_to(stroll.feet) > 0.35:
			return "Sprung von %s nach %s" % [from, stroll.feet]
		still = still + 1 if from.distance_to(stroll.feet) < 0.001 else 0
		if still > 60:
			return "bleibt bei %s (%s) hängen, Ziel %s" % [stroll.feet, stroll.area, goal]
	return "kommt nicht an, steht bei %s" % stroll.feet


## Steckt jemand in Wagen, Wand oder Stütze, oder schwebt er?
func _wrong(stroll: Hall.Stroll) -> String:
	var at := Vector2(stroll.feet.x, stroll.feet.z)
	match stroll.area:
		&"ground":
			for block in stroll.blocks:
				if block.grow(-0.02).has_point(at):
					return "steckt bei %s in %s" % [at, block]
			var on_yard := stroll.yard_out != Vector2.ZERO and (at - stroll.door_at).dot(stroll.yard_out) > -0.6 and stroll.yard.grow(0.01).has_point(at)
			if not on_yard and (at.x < stroll.span.x or at.x > stroll.span.y or at.y < stroll.front.x + stroll.front.y * at.x or at.y > stroll.back.x + stroll.back.y * at.x):
				return "steht bei %s in der Wand" % at
			if stroll.feet.y != 0.0:
				return "schwebt bei %s" % stroll.feet
		&"deck":
			if absf(stroll.feet.y - stroll.deck_m) > 0.01:
				return "schwebt neben dem Dachstand"
		&"car":
			if absf(at.x) > stroll.car_half_m + 0.4:
				return "steht neben dem Wagen in der Luft"
	return ""


## Der ganze Rundgang von Hand: Hallentür, Front, Tür auf, Hocke am Fahrwerk, Dachstand, Einsteigen, Fahrersitz.
func _round(hall: Hall, profile: Dictionary) -> String:
	var stroll := hall.stroller(PackedFloat32Array([0.36]))
	if stroll.has_gate:
		var yard := stroll.yard_out != Vector2.ZERO
		if yard:
			if (Vector2(stroll.feet.x, stroll.feet.z) - stroll.door_at).dot(stroll.yard_out) < 8.0:
				return "kommt nicht auf dem Hof an"
			if not stroll.action().is_empty():
				return "bekommt die Tür schon von weitem angeboten"
			var step := stroll.door_at + stroll.yard_out * 1.2
			var before := _steer(stroll, Vector3(step.x, 0, step.y))
			if before != "":
				return "Hof: " + before
			stroll.yaw = atan2(stroll.yard_out.x, stroll.yard_out.y)
		for i in 240:
			stroll.step(Vector2(0, 1), Vector2.ZERO, false, 1.0 / 60.0)
		if yard and (Vector2(stroll.feet.x, stroll.feet.z) - stroll.door_at).dot(stroll.yard_out) < 0.2:
			return "geht durch die geschlossene Hallentür"
		if not yard and (stroll.feet - hall._entry[0] * Vector3(1, 0, 1)).length() > Hall.Stroll.GATE_M:
			return "geht durch die geschlossene Hallentür"
		if stroll.action() != [&"gate", -1]:
			return "bekommt die Hallentür nicht angeboten"
		stroll.use_gate()
		for i in 80:
			stroll.step(Vector2.ZERO, Vector2.ZERO, false, 1.0 / 60.0)
	var wrong := _steer(stroll, hall._entry[1])
	if wrong != "":
		return "Eingang: " + wrong
	wrong = _steer(stroll, hall.spot(&"front").origin)
	if wrong != "" or stroll.place() != &"front":
		return "Front: %s %s" % [wrong, stroll.place()]
	var side: float = profile.width_m.value / 2.0
	var aisle := side + 0.75
	var door := Vector3(aisle, 0, hall._door_m(1))
	for goal: Vector3 in [Vector3(aisle + 0.3, 0, -0.9), door]:
		wrong = _steer(stroll, goal)
		if wrong != "":
			return "Türen: " + wrong
	stroll.yaw = PI / 2.0
	stroll.step(Vector2.ZERO, Vector2.ZERO, false, 1.0 / 60.0)
	var next := stroll.action()
	if next.is_empty() or next[0] != &"open":
		return "bekommt an der Tür %s angeboten" % [next]
	stroll.use_door(next[1])
	for i in 100:
		stroll.step(Vector2.ZERO, Vector2.ZERO, false, 1.0 / 60.0)
	if stroll.doors[next[1]].open < 1.0 or stroll.place() != &"doors" or stroll.action() != [&"close", next[1]]:
		return "die Tür geht nicht auf"
	stroll.use_door(next[1])
	wrong = _steer(stroll, Vector3(aisle, 0, hall._bogies[0]))
	if wrong != "" or stroll.place() == &"running-gear":
		return "Fahrwerk: %s %s" % [wrong, stroll.place()]
	stroll.crouched = true
	if stroll.place() != &"running-gear":
		return "Fahrwerk lässt sich in der Hocke nicht prüfen"
	stroll.crouched = false
	var along := signf(hall._steps[1].z - hall._steps[0].z)
	var clear := Vector3(hall._edge - 0.45, 0, hall._steps[0].z - 1.0 * along)
	for goal: Vector3 in [clear, hall._steps[0] - Vector3(0, 0, 0.8 * along), hall._steps[0] + Vector3(0, 0, 0.1 * along), hall._steps[1] + Vector3(0, 0, 0.35 * along)]:
		wrong = _steer(stroll, goal)
		if wrong != "":
			return "Treppe: " + wrong
	if stroll.place() != &"roof":
		return "steht oben, aber nicht auf dem Dachstand (%s)" % stroll.area
	var deck: Rect2 = stroll.decks[0]
	wrong = _steer(stroll, Vector3(deck.get_center().x, 0, clampf(hall._steps[1].z + 0.35 * along, deck.position.y + 0.05, deck.end.y - 0.05)))
	if wrong == "":
		wrong = _steer(stroll, Vector3(deck.get_center().x, 0, deck.end.y - 0.1 if along > 0.0 else deck.position.y + 0.1))
	if wrong != "":
		return "Dachstand: " + wrong
	for goal: Vector3 in [Vector3(deck.get_center().x, 0, clampf(hall._steps[1].z + 0.35 * along, deck.position.y + 0.05, deck.end.y - 0.05)), hall._steps[1] + Vector3(0, 0, 0.35 * along), hall._steps[0] - Vector3(0, 0, 0.9 * along), clear]:
		wrong = _steer(stroll, goal)
		if wrong != "":
			return "hinunter: " + wrong
	var first := hall._door_m(0)
	wrong = _steer(stroll, Vector3(aisle, 0, first))
	if wrong != "":
		return "vordere Tür: " + wrong
	wrong = _steer(stroll, Vector3(0, 0, first))
	if wrong == "":
		return "steigt durch die geschlossene Tür ein"
	stroll.yaw = PI / 2.0
	stroll.use_door(stroll.action()[1])
	for i in 100:
		stroll.step(Vector2.ZERO, Vector2.ZERO, false, 1.0 / 60.0)
	wrong = _steer(stroll, Vector3(0, 0, first))
	if wrong != "" or stroll.area != &"car" or absf(stroll.feet.y - stroll.floor_m(stroll.feet.z)) > 0.01:
		return "Einsteigen: %s %s" % [wrong, stroll.feet]
	wrong = _steer(stroll, Vector3(0, 0, stroll.aisle.y - 0.3))
	if wrong != "" or stroll.place() != &"interior":
		return "Innenraum: " + wrong
	wrong = _steer(stroll, Vector3(0, 0, stroll.aisle.x + 0.3))
	if wrong != "" or stroll.action() != [&"sit", -1]:
		return "Fahrersitz: %s %s" % [wrong, stroll.action()]
	return ""


func test_the_whole_round_on_foot() -> void:
	for profile in _cars:
		assert_eq(_round(_hall(profile), profile), "", profile.id)


## Blindes Herumlaufen mit Rennen, Türen und Hocke bringt niemanden in eine Wand, in einen Wagen oder in die Luft.
func test_nobody_gets_stuck_in_anything() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var halls := [_hall(_cars[0])]
	for depot in _depots:
		halls.append(_real_hall(depot, depot[2][0]))
	for hall: Hall in halls:
		var stroll := hall.stroller(PackedFloat32Array([0.36]), 1)
		stroll.use_gate()
		var wrong := ""
		var been := {}
		for i in 400:
			var move := Vector2(random.randf_range(-0.6, 0.6), random.randf_range(-0.2, 1.0))
			var turn := Vector2(random.randf_range(-2.5, 2.5), random.randf_range(-1.0, 1.0))
			if i % 7 == 0:
				stroll.crouched = not stroll.crouched and stroll.area == &"ground"
			var next := stroll.action()
			if not next.is_empty() and next[1] >= 0:
				stroll.use_door(next[1])
			# irgendwo neu anfangen, damit alles einmal dran ist. Wo ein Hof ist, vorher auch dort.
			if i % 40 == 0 and (not stroll.has_gate or i > 0 and stroll.yard_out != Vector2.ZERO):
				var near := Vector3(stroll.car_half_m + 0.8, 0, random.randf_range(0.0, 9.0)) if i % 80 == 0 else hall._steps[0] - Vector3(0, 0, 0.6 * signf(hall._steps[1].z - hall._steps[0].z))
				stroll.place_at(near, Vector3(0, 0, near.z) if i % 80 == 0 else hall._steps[1] * Vector3(1, 0, 1))
			for k in 45:
				stroll.step(move, turn, i % 3 == 0, random.randf_range(0.004, 0.07))
				been[stroll.area] = true
				if wrong == "":
					wrong = _wrong(stroll)
		assert_eq(wrong, "", "Halle %s" % hall)
		assert_gt(been.size(), 2, "war auch auf der Treppe oder im Wagen: %s" % [been.keys()])


func test_steps_follow_the_ground() -> void:
	var flat := Walk.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -7.2)]))
	assert_almost_eq(flat._between(7.2, flat._steps), 10.0, 0.01, "72 cm je Schritt")
	var stairs := Walk.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 3.29, -2.94)]))
	assert_almost_eq(stairs._between(stairs.length(), stairs._steps), 14.0, 0.01, "ein Schritt je Stufe")
	assert_gt(stairs.length(), 7.0, "Treppen dauern länger als ihr Grundriss")
	assert_false(Walk.new(PackedVector3Array([Vector3.ONE, Vector3.ONE])).is_valid())


# --- Hallen nach dem Original ---

func test_the_whole_round_on_foot_in_the_real_halls() -> void:
	for depot in _depots:
		for profile: Dictionary in depot[2]:
			assert_eq(_round(_real_hall(depot, profile), profile), "", "%s, %s" % [depot[0], profile.id])


func test_the_stand_and_the_neighbours_have_room() -> void:
	for depot in _depots:
		for profile: Dictionary in depot[2]:
			var hall := _real_hall(depot, profile)
			var told := "%s, %s" % [depot[0], profile.id]
			assert_gt(hall.neighbours.size(), 1, told + ": Es stehen Wagen daneben")
			for car in hall.neighbours:
				var x: float = car.at.x - hall.original.position.x
				assert_true(Array(hall.original.tracks).any(func(track: float) -> bool: return absf(track - x) < 0.01), told + ": Jeder steht auf einem Gleis")
			var solids := hall.original.solids
			for i in solids.size():
				var stand := AABB(Vector3(hall._edge, 0.0, hall._deck_span.x), Vector3(hall._far_edge - hall._edge, hall._deck_high, hall._deck_span.y - hall._deck_span.x))
				var moved := AABB(solids[i].position + hall.original.position, solids[i].size)
				if hall.original.gallery.is_empty():
					assert_false(stand.intersects(moved), "%s: Der Dachstand steht in %s" % [told, moved])
				for k in i:
					if solids[i].size.z > 8.0 and solids[k].size.z > 8.0:
						assert_false(solids[i].intersects(solids[k]), "%s: Zwei Wagen stehen ineinander, %s und %s" % [told, solids[i], solids[k]])
