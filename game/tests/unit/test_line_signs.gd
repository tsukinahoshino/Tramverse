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


## Auf einer gewölbten Front liegt jedes Wort an der Scheibe an, ohne den ebenen schwarzen Kasten davor.
func test_words_follow_a_curved_front() -> void:
	var model := Node3D.new()
	add_child_autofree(model)
	var points := PackedVector3Array()
	for i in 20:
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]:
			var x := -0.5 + 0.05 * (i + corner.x)
			points.append(Vector3(x, 2.5 + 0.14 * corner.y, -(1.0 - 0.4 * x * x)))        # vorn ist -z
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "anzeige-weiss")
	var body := PackedVector3Array([Vector3(0, 0, 10), Vector3(0.1, 0, 10), Vector3(0, 0.1, 10)])
	arrays[Mesh.ARRAY_VERTEX] = body
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	model.add_child(part)
	var signs := Signs.new()
	var fields := signs.fields(model)
	assert_eq(fields.size(), 1)
	var label: Label3D = fields[0][3]
	assert_almost_eq(float(label.get_meta(&"bend")), 0.4, 0.01)
	assert_false((label.get_child(0) as MeshInstance3D).visible, "kein ebener Kasten")
	signs.show(fields, "4", "Markendorf Ort")
	var words := label.find_children("Wort_*", "Label3D", false, false)
	assert_eq(words.map(func(word: Label3D) -> String: return word.text), ["4", "Markendorf", "Ort"])
	for word: Label3D in words:
		var at := word.global_position
		assert_almost_eq(at.z, -(1.0 - 0.4 * at.x * at.x) - 0.012, 0.005, "%s liegt an" % word.text)
		assert_gt(word.global_basis.z.dot(Vector3(at.x, 0, -1)), 0.9, "%s schaut nach außen" % word.text)
	signs.show(fields, "3", "Neuberesinchen")
	assert_eq(label.find_children("Wort_*", "Label3D", false, false).size(), 2, "alte Wörter sind weg")
	signs.dark(fields)
	assert_eq(label.find_children("Wort_*", "Label3D", false, false).size(), 0, "abgestellt bleibt nichts stehen")
