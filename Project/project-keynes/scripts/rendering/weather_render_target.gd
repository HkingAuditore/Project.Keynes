extends RefCounted

## Half-resolution SubViewport target for WeatherLayer's full-screen overlay quad.
## Mirrors FogRenderTarget + TerrainRenderScale: 1/4 fragment area on mobile with
## linear upsampling, premultiplied alpha blit, and resize deadband.
const SIZE_DEADBAND_PX := 8
const DEFAULT_MOBILE_SCALE_PERCENT := 50

var viewport: SubViewport
var blit: Sprite2D
var _layer: CanvasItem
var _mesh: MeshInstance2D
var _percent := 100
var _connected := false


func build(layer: CanvasItem, mesh: MeshInstance2D, percent: int = DEFAULT_MOBILE_SCALE_PERCENT) -> void:
	if layer == null or mesh == null:
		return
	_layer = layer
	_mesh = mesh
	_percent = clampi(percent, 25, 100)
	if _percent >= 100:
		drop()
		return
	if viewport == null:
		viewport = SubViewport.new()
		viewport.name = "WeatherHalfRes"
		viewport.transparent_bg = true
		viewport.disable_3d = true
		viewport.gui_disable_input = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		viewport.size = Vector2i(2, 2)
		layer.add_child(viewport)
		if mesh.get_parent() == null:
			viewport.add_child(mesh)
		else:
			mesh.reparent(viewport, false)

		blit = Sprite2D.new()
		blit.name = "WeatherBlit"
		blit.centered = false
		blit.texture = viewport.get_texture()
		blit.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var blit_material := CanvasItemMaterial.new()
		blit_material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		blit.material = blit_material
		blit.top_level = true
		blit.z_as_relative = false
		blit.z_index = layer.z_index
		blit.visible = false
		layer.add_child(blit)
	if not _connected:
		RenderingServer.frame_pre_draw.connect(_sync)
		_connected = true
	_sync()


func drop() -> void:
	if _connected and RenderingServer.frame_pre_draw.is_connected(_sync):
		RenderingServer.frame_pre_draw.disconnect(_sync)
	_connected = false
	if viewport == null:
		return
	if is_instance_valid(_mesh) and is_instance_valid(_layer):
		_mesh.reparent(_layer, false)
	if is_instance_valid(blit):
		if blit.get_parent() != null:
			blit.get_parent().remove_child(blit)
		blit.queue_free()
	if is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if viewport.get_parent() != null:
			viewport.get_parent().remove_child(viewport)
		viewport.queue_free()
	blit = null
	viewport = null


func _sync() -> void:
	if not is_instance_valid(_layer) or not is_instance_valid(viewport) or not is_instance_valid(blit):
		if _connected and RenderingServer.frame_pre_draw.is_connected(_sync):
			RenderingServer.frame_pre_draw.disconnect(_sync)
		_connected = false
		return
	var drawn := _layer.is_visible_in_tree() and is_instance_valid(_mesh) and _mesh.visible
	blit.visible = drawn
	var mode := SubViewport.UPDATE_ALWAYS if drawn else SubViewport.UPDATE_DISABLED
	if viewport.render_target_update_mode != mode:
		viewport.render_target_update_mode = mode
	if not drawn:
		return
	var vp := _layer.get_viewport()
	if vp == null:
		return
	var view := vp.get_visible_rect()
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	var fraction := float(_percent) / 100.0
	var physical_size := view.size * vp.get_stretch_transform().get_scale().abs()
	var target_size := Vector2i(physical_size * fraction).max(Vector2i(2, 2))
	if viewport.size != target_size:
		var dx: int = absi(viewport.size.x - target_size.x)
		var dy: int = absi(viewport.size.y - target_size.y)
		if dx >= SIZE_DEADBAND_PX or dy >= SIZE_DEADBAND_PX or viewport.size.x <= 2:
			viewport.size = target_size
		else:
			target_size = viewport.size
	var scale := Vector2(target_size) / view.size
	var downsample := Transform2D(Vector2(scale.x, 0.0), Vector2(0.0, scale.y), -view.position * scale)
	var canvas := downsample * vp.canvas_transform
	if viewport.canvas_transform != canvas:
		viewport.canvas_transform = canvas
	var blit_transform := canvas.affine_inverse()
	if blit.transform != blit_transform:
		blit.transform = blit_transform
