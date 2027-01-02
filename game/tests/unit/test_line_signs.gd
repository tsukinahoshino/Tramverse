extends "res://addons/gut/test.gd"

const Signs := preload("res://systems/rendering/line_signs.gd")

func test_display_colors_follow_vehicle_material() -> void:
	assert_eq(Signs.display_color("anzeige-weiss"), Color(0.95, 0.98, 1.0))
	assert_eq(Signs.display_color("anzeige-gruen"), Color(0.55, 1.0, 0.2))
	assert_eq(Signs.display_color("anzeige"), Color(1.0, 0.62, 0.08))

func test_destination_updates_keep_surface_color() -> void:
	var model := Node3D.new()
	add_child_autofree(model)
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0.0, 0.0), Vector3(0.5, 0.0, 0.0), Vector3(0.5, 0.2, 0.0)])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "anzeige-weiss")
	var part := MeshInstance3D.new()
	part.mesh = mesh
	model.add_child(part)
	var signs := Signs.new()
	var fields := signs.fields(model)
	assert_eq(fields.size(), 1)
	if fields.is_empty():
		return
	signs.show(fields, "96", "Campus Jungfernsee")
	var label: Label3D = fields[0][3]
	assert_true(label.visible)
	assert_eq(label.modulate, Signs.WHITE)
	assert_eq(label.text, "96  Campus Jungfernsee")
	signs.show(fields, "", "")
	assert_false(label.visible)
