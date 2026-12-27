extends GutTest
## Bausatz der Fahrleitung: Flächen zeigen nach außen, Ausleger trägt den Draht, Mastspitze stimmt.

const MeshTools := preload("res://systems/rendering/mesh_tools.gd")
const Kit := preload("res://systems/rendering/overhead_kit.gd")


func _arrays(kit: MeshTools) -> Array:
	return kit.build(StandardMaterial3D.new()).surface_get_arrays(0)


## Zahl der Dreiecke, deren Umlauf nicht zur Normalen passt. Godot sieht Vorderseiten im Uhrzeigersinn.
func _turned_wrong(kit: MeshTools) -> int:
	var arrays := _arrays(kit)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var wrong := 0
	for i in range(0, index.size(), 3):
		var face := (at[index[i + 2]] - at[index[i]]).cross(at[index[i + 1]] - at[index[i]])
		if face.length() > 1e-9 and face.dot(normal[index[i]] + normal[index[i + 1]] + normal[index[i + 2]]) < 0.0:
			wrong += 1
	return wrong


func test_faces_point_outwards() -> void:
	for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3(0.3, -0.8, 0.5)]:
		var kit := MeshTools.new()
		kit.turned(Vector3.ZERO, axis, PackedVector2Array([Vector2(0, 0), Vector2(0, 0.2), Vector2(1, 0.1), Vector2(1, 0)]), Color.WHITE)
		kit.tube(PackedVector3Array([Vector3.ZERO, axis, axis + Vector3(1, 0, 0)]), 0.05, Color.WHITE)
		assert_eq(_turned_wrong(kit), 0, "Umlauf bei Achse %s" % axis)


func test_mast_reaches_its_top() -> void:
	for shape: String in ["tube", "polygon", "spun_concrete", "unknown"]:
		for fine: bool in [true, false]:
			var kit := MeshTools.new()
			Kit.mast(kit, shape, 8.5, fine)
			var box := kit.build(StandardMaterial3D.new()).get_aabb()
			assert_almost_eq(box.end.y, 8.5, 0.06, "%s, Höhe" % shape)
			assert_lt(box.position.y, -0.2, "%s steht im Boden" % shape)


func test_bracket_holds_both_wires() -> void:
	var kit := MeshTools.new()
	Kit.bracket(kit, "tube", 7.6, PackedFloat64Array([2.7, 5.9]), 5.5, true)
	var at: PackedVector3Array = _arrays(kit)[Mesh.ARRAY_VERTEX]
	for wire: float in [2.7, 5.9]:
		assert_true(Array(at).any(func(p: Vector3) -> bool: return Vector2(p.x - wire, p.y - 5.5).length() < 0.05), "Draht bei %.1f m" % wire)
	assert_false(Array(at).any(func(p: Vector3) -> bool: return p.x > 1.7 and p.y < 5.45), "nichts ragt unter den Fahrdraht")
