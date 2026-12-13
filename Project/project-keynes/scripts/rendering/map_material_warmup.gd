extends RefCounted

# Desktop GL links programs on first use. Exercise the actual loaded materials
# in an isolated viewport, without drawing the world or publishing a map frame.
static func prepare(host: HexRenderer, world: WorldData) -> void:
	if OS.has_feature("mobile") or OS.has_feature("web") or DisplayServer.get_name() == "headless" or world == null:
		return
	var layers: Array[MeshInstance2D] = [host._world_quad]
	if host._weather_layer is WeatherLayer:
		layers.append(host._weather_layer._overlay_quad)
	if host._fog_layer != null:
		layers.append(host._fog_layer._mesh_inst)
	var view := SubViewport.new()
	view.name = "MapMaterialWarmup"
	view.size = Vector2i(4, 4)
	view.disable_3d = true
	view.gui_disable_input = true
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(view)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(4, 4)
	for layer in layers:
		if not is_instance_valid(layer) or not layer.material is ShaderMaterial or layer.mesh == null:
			continue
		var sample := MeshInstance2D.new()
		sample.mesh = mesh
		sample.position = Vector2(2, 2)
		sample.material = layer.material
		view.add_child(sample)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await host.get_tree().process_frame
		if not is_instance_valid(view):
			return
		if not view.is_inside_tree() or host._world != world:
			break
		view.remove_child(sample)
		sample.free()
	view.queue_free()
