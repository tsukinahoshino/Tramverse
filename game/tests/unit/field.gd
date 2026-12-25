extends RefCounted
## Das erfundene Testfeld mit allen Systemen außer Karte und Darstellung. Jeder Test bekommt ein frisches.

const FOLDER := "res://tests/data"

var city := TvCityPackage.new()
var systems: TvComposition


func _init() -> void:
	var error := city.open(FOLDER, "")
	assert(error == OK)
	systems = TvComposition.new({&"map": load("res://systems/map/map_stub.gd"), &"rendering": load("res://systems/rendering/rendering_stub.gd")})
	error = systems.open(city, null)
	assert(error == OK)
