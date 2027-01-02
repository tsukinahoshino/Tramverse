extends GutTest
## Fahrgastkamera: Sie steht dort, wo der Wagen es sagt, und ohne Angabe in der Gangmitte.

const Cameras := preload("res://systems/rendering/cameras.gd")


func test_stands_where_the_car_says() -> void:
	var cameras: Node3D = add_child_autofree(Cameras.new())
	var body: Node3D = add_child_autofree(Node3D.new())
	var old: Transform3D = cameras.inside(&"passenger", body, 10.0)
	assert_eq(old.origin, Vector3(0.0, 1.98, 7.6), "älteres Paket ohne Knoten")
	var place := Marker3D.new()
	place.name = "Fahrgastblick"
	place.position = Vector3(0.1, 2.28, 6.4)
	body.add_child(place)
	assert_eq(cameras.inside(&"passenger", body, 10.0).origin, place.position)
	assert_ne(cameras.inside(&"cab", body, 10.0).origin, place.position, "der Fahrerplatz bleibt, wo er ist")
