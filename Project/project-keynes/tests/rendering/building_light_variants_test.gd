extends SceneTree

var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var layer := BuildingVisualLayer.new()
	root.add_child(layer)
	var shadow := layer._shadow_material.shader
	var materials := [layer._body_material, layer._decal_material, layer._macro_material]
	var original := []
	for mat in materials:
		original.append(mat.shader.code)
		mat.set_shader_parameter("visual_quality", 2)
	layer._set_shared_building_variant(true)
	for mat in materials:
		check(mat.shader.code.begins_with("#define PK_BUILDING_SHARED_ONLY\n"), "shared source")
		check(not mat.shader.get_shader_uniform_list().is_empty(), "valid program")
		check(mat.get_shader_parameter("visual_quality") == 2, "preserve material settings")
	var active := layer._body_material.shader
	layer._set_shared_building_variant(true)
	check(layer._body_material.shader == active, "unchanged lighting reuses the program")
	layer._set_shared_building_variant(false)
	for i in materials.size():
		check(materials[i].shader.code == original[i], "restore local horizon without lighting")
	check(layer._shadow_material.shader == shadow, "leave projected shadow alone")
	layer.free()
	print("building light variants: ", "FAIL" if failed else "PASS")
	quit(int(failed))

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)
