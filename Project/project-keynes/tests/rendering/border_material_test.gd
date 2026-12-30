extends SceneTree

# Verify the same uniform filter and material bindings used by Material Studio.
func _initialize() -> void:
	var borders := DataOverlayDistrictBorders.new()
	borders._ensure_nodes()
	var highlight := preload("res://scripts/rendering/district_surface.gd").new()
	var country := MaterialSyncHub.create_runtime_material(&"country_border")
	_check_material(&"country_border", country,
		[&"border_width_scale", &"border_min_px", &"border_max_px", &"outline_ratio"],
		[&"border_world_width", &"thematic_overlay"])
	_check_material(&"district_border", borders._shader_mat,
		[&"seam_width_scale", &"bevel_width_scale", &"foreign_width_scale"],
		[&"seam_world_width", &"bevel_world_width"])
	_check_material(&"district_surface", highlight.mat, [&"district_rim_scale"],
		[&"opacity", &"fill_alpha", &"shadow"])
	borders.free()
	highlight.free()
	print("Border material failures: ", failures)
	quit(int(failures > 0))


var failures := 0


func _check_material(id: StringName, mat: ShaderMaterial, controls: Array, dynamic: Array) -> void:
	var editable := []
	for info in mat.shader.get_shader_uniform_list():
		if MaterialCatalog.is_authoring_uniform(id, info.name, info.type):
			editable.append(StringName(info.name))
	for key in dynamic + [&"hex_size", &"warp_scale", &"warp_tiled", &"border_field"]:
		if key in editable:
			push_error("Runtime parameter exposed: %s/%s" % [id, key])
			failures += 1
	for key in controls:
		var original = mat.get_shader_parameter(key)
		if key not in editable or original == null:
			push_error("Missing border control: %s/%s" % [id, key])
			failures += 1
			continue
		var changed := float(original) * 0.9
		MaterialSyncHub.push_param(id, key, changed)
		if not is_equal_approx(mat.get_shader_parameter(key), changed):
			push_error("Live update failed: %s/%s" % [id, key])
			failures += 1
		MaterialSyncHub.push_param(id, key, original)
