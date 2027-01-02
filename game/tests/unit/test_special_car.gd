extends "res://addons/gut/test.gd"
## Sonderwagen (operation.assignment = special) bekommt im Schichtdienst nur, wer sie ausdrücklich wählt.


func test_special_car_only_on_request() -> void:
	var shift := TvShift.new()
	shift.pool = [["vh-linie", "Linienwagen", {"numbers": [5, 6], "special": false}], ["vh-museum", "Museumswagen", {"numbers": [1], "special": true}]]
	for i in 60:
		shift._assign()
		assert_eq(shift.vehicle, &"vh-linie")
	shift.choose(&"vh-museum")
	assert_eq(shift.vehicle, &"vh-museum")
	assert_eq(shift.car_number, 1)


func test_profile_field_reaches_the_pool() -> void:
	var profile := {"bogies": [{"powered": true}], "doors": [], "operation": {"assignment": "special", "failures": ["door-jam"]}}
	assert_true(TvShift.parts_of(profile).special)
	profile.operation.erase("assignment")
	assert_false(TvShift.parts_of(profile).special)
