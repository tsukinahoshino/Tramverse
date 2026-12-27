class_name TramVehicleProfile
extends Resource
## Lesbare Sicht auf ein Fahrzeug, entweder aus dem Fahrzeugprofil eines Pakets oder aus der Fuhrparkliste game/fleet/vehicles_*.json.
## Maßgeblich bleiben die Dateien. Alle Lagen zählen in Metern ab der Fahrzeugspitze. estimated nennt jeden Wert, der nicht belegt ist.

const CATEGORIES: Array[StringName] = [&"passenger", &"service", &"special", &"historical"]
## Aufgabe im Fahrzeugprofil -> Merkmal in equipment
const EQUIPMENT := {&"snow_clearing": &"snowplow", &"rail_grinding": &"rail_grinder", &"wire_inspection": &"catenary_observation", &"driver_training": &"driving_school"}

@export var id := &""
@export var type_name := ""
@export var category := &"passenger"
@export var fleet_numbers := PackedStringArray()
@export var gauge_mm := 0
## 0 heißt unbekannt.
@export var length_m := 0.0
@export var width_m := 0.0
@export var height_m := 0.0
@export var mass_empty_kg := 0.0
@export var seated := 0
@export var standing := 0
@export var max_speed_kmh := 0.0
@export var power_kw := 0.0
@export var service_deceleration_mps2 := 0.0
@export var emergency_deceleration_mps2 := 0.0
@export var bidirectional := false
## Länge jedes Wagenteils von vorn nach hinten.
@export var body_lengths_m := PackedFloat32Array()
## Lage der Gelenke, eines weniger als Wagenteile.
@export var joint_offsets_m := PackedFloat32Array()
@export var bogie_offsets_m := PackedFloat32Array()
@export var bogie_wheelbases_m := PackedFloat32Array()
@export var bogie_powered: Array[bool] = []
@export var pantograph_offsets_m := PackedFloat32Array()
## Je Tür offset_m, width_m und side (right, left).
@export var doors: Array[Dictionary] = []
## snowplow, rail_grinder, catenary_observation, driving_school, two_way_shunter
@export var equipment: Array[StringName] = []
@export var estimated := PackedStringArray()


func has_equipment(flag: StringName) -> bool:
	return equipment.has(flag)


func is_estimated(field: String) -> bool:
	return estimated.has(field)


## Aus vehicle.json eines Pakets. Ob ein Wert belegt ist, steht dort in den Nachweisen und bleibt hier leer.
static func from_vehicle(data: Dictionary) -> TramVehicleProfile:
	var out := TramVehicleProfile.new()
	out.id = StringName(data.id)
	out.type_name = String(data.type_name).trim_suffix(" (Platzhalter)")
	out.category = &"service" if data.has("work") else &"passenger"
	out.gauge_mm = int(data.gauge_mm.value)
	for field in ["length_m", "width_m", "height_m", "mass_empty_kg", "max_speed_kmh"]:
		out.set(field, _number(data[field]))
	out.seated = int(_number(data.capacity.seated))
	out.standing = int(_number(data.capacity.standing))
	out.power_kw = _number(data.traction.power_continuous_kw)
	out.service_deceleration_mps2 = _number(data.brake_control.service_deceleration_mps2)
	out.emergency_deceleration_mps2 = _number(data.brake_control.emergency_wheel_deceleration_mps2)
	out._place(data.bodies, data.bogies, data.pantographs, data.doors)
	if data.has("work"):
		out.fleet_numbers = PackedStringArray([data.work.fleet_number])
		for task: String in data.work.tasks:
			if EQUIPMENT.has(StringName(task)):
				out.equipment.append(EQUIPMENT[StringName(task)])
	else:
		for number in data.get("operation", {}).get("fleet_numbers", {}).get("value", []):
			out.fleet_numbers.append(str(int(number)))
	return out


## Aus einem Eintrag der Fuhrparkliste.
static func from_entry(entry: Dictionary) -> TramVehicleProfile:
	var out := TramVehicleProfile.new()
	out.id = StringName(entry.id)
	out.type_name = entry.type_name
	out.category = StringName(entry.category)
	out.fleet_numbers = PackedStringArray(entry.fleet_numbers)
	out.gauge_mm = int(entry.gauge_mm)
	out.bidirectional = entry.bidirectional
	for field in ["length_m", "width_m", "height_m", "mass_empty_kg", "max_speed_kmh", "power_kw", "service_deceleration_mps2", "emergency_deceleration_mps2", "seated", "standing"]:
		var item: Dictionary = entry[field]
		out.set(field, _number(item))
		if item.estimated:
			out.estimated.append(field)
	out._place(entry.bodies, entry.bogies, entry.pantographs, entry.doors)
	for part in ["bodies", "bogies", "pantographs", "doors"]:
		if entry[part].any(func(item: Dictionary) -> bool: return item.values().any(func(value: Variant) -> bool: return value is Dictionary and value.estimated)):
			out.estimated.append(part)
	for flag: String in entry.equipment:
		if entry.equipment[flag]:
			out.equipment.append(StringName(flag))
	return out


## Alle Fahrzeuge einer Fuhrparkliste, leer bei einem Lesefehler.
static func load_fleet(path: String) -> Array[TramVehicleProfile]:
	var out: Array[TramVehicleProfile] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and data.get("format") == "tramverse.fleet":
		for entry: Dictionary in data.vehicles:
			out.append(from_entry(entry))
	return out


func _place(bodies: Array, bogies: Array, bars: Array, openings: Array) -> void:
	var at := 0.0
	for i in bodies.size():
		body_lengths_m.append(_number(bodies[i].length_m))
		at += _number(bodies[i].length_m)
		if i < bodies.size() - 1:
			joint_offsets_m.append(at)
	for bogie: Dictionary in bogies:
		bogie_offsets_m.append(_number(bogie.offset_m))
		bogie_wheelbases_m.append(_number(bogie.wheelbase_m))
		bogie_powered.append(bogie.powered)
	for bar: Dictionary in bars:
		pantograph_offsets_m.append(_number(bar.offset_m))
	for door: Dictionary in openings:
		doors.append({"offset_m": _number(door.offset_m), "width_m": _number(door.width_m), "side": StringName(door.side)})


static func _number(item: Dictionary) -> float:
	return 0.0 if item.value == null else float(item.value)
