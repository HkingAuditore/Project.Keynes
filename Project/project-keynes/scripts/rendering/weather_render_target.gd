extends RefCounted

## Half-resolution SubViewport target for WeatherLayer's full-screen overlay quad.
## Mirrors FogRenderTarget: 1/4 fragment area on mobile and Web with linear
## upsampling, premultiplied alpha blit, 15 Hz idle redraw throttling, and
## overscan buffer reuse during panning.
const IDLE_REDRAW_INTERVAL := 1.0 / 15.0
const OVERSCAN_RATIO := 0.125
const SIZE_DEADBAND_PX := 8
const ZOOM_REANCHOR_TOLERANCE := 0.03
const DEFAULT_MOBILE_SCALE_PERCENT := 50

var viewport: SubViewport
var blit: Sprite2D
var elapsed := 0.0
var dirty := true
var _layer: CanvasItem
var _mesh: MeshInstance2D
var _percent := 100
var _connected := false
var _has_rendered := false
var _was_drawn := false
var _rendered_scale := Vector2.ZERO


func build(layer: CanvasItem, mesh: MeshInstance2D, percent: int = DEFAULT_MOBILE_SCALE_PERCENT) -> void:
	if layer == null or mesh == null:
		return
	_layer = layer
	_mesh = mesh
	_percent = clampi(percent, 25, 100)
	if _percent >= 100:
		drop()
		return
	dirty = true
	_has_rendered = false
	_was_drawn = false
	_rendered_scale = Vector2.ZERO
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
	_has_rendered = false
	_was_drawn = false
	_rendered_scale = Vector2.ZERO
	dirty = true
	elapsed = 0.0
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


func advance(delta: float) -> void:
	if viewport != null:
		elapsed += maxf(delta, 0.0)


func mark_dirty() -> void:
	dirty = true


func _sync() -> void:
	if not is_instance_valid(_layer) or not is_instance_valid(viewport) or not is_instance_valid(blit):
		if _connected and RenderingServer.frame_pre_draw.is_connected(_sync):
			RenderingServer.frame_pre_draw.disconnect(_sync)
		_connected = false
		return
	var drawn := _layer.is_visible_in_tree() and is_instance_valid(_mesh) and _mesh.visible
	blit.visible = drawn
	if not drawn:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_was_drawn = false
		_has_rendered = false
		return
	if not _was_drawn:
		_was_drawn = true
		dirty = true
		_has_rendered = false
	var time_due := elapsed >= IDLE_REDRAW_INTERVAL
	var force_redraw := dirty or not _has_rendered or time_due
	var time_only := time_due and not dirty and _has_rendered
	var reanchored := _sync_transform(force_redraw)
	if not force_redraw and not reanchored:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if time_only:
		elapsed = fmod(elapsed, IDLE_REDRAW_INTERVAL)
	else:
		elapsed = 0.0
	dirty = false
	_has_rendered = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _sync_transform(force_reanchor: bool) -> bool:
	var vp := _layer.get_viewport()
	if vp == null:
		return false
	var view := vp.get_visible_rect()
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return false
	var fraction := float(_percent) / 100.0
	var physical_size := view.size * vp.get_stretch_transform().get_scale().abs()
	var overscan_scale := 1.0 + 2.0 * OVERSCAN_RATIO
	var target_size := Vector2i((physical_size * fraction * overscan_scale).round()).max(Vector2i(2, 2))
	var size_changed := viewport.size.x <= 2 or viewport.size.y <= 2 \
		or absi(viewport.size.x - target_size.x) >= SIZE_DEADBAND_PX \
		or absi(viewport.size.y - target_size.y) >= SIZE_DEADBAND_PX
	var need_reanchor := force_reanchor or not _has_rendered or size_changed \
		or _camera_left_buffer(vp.canvas_transform, view)
	if not need_reanchor:
		return false
	if size_changed:
		viewport.size = target_size
	else:
		target_size = viewport.size
	var margin := view.size * OVERSCAN_RATIO
	var overscan_view := Rect2(view.position - margin, view.size + margin * 2.0)
	var scale := Vector2(target_size) / overscan_view.size
	var downsample := Transform2D(Vector2(scale.x, 0.0), Vector2(0.0, scale.y), -overscan_view.position * scale)
	var canvas := downsample * vp.canvas_transform
	if viewport.canvas_transform != canvas:
		viewport.canvas_transform = canvas
	var blit_transform := canvas.affine_inverse()
	if blit.transform != blit_transform:
		blit.transform = blit_transform
	_rendered_scale = vp.canvas_transform.get_scale().abs()
	return true


func _camera_left_buffer(vp_canvas: Transform2D, view: Rect2) -> bool:
	if is_zero_approx(vp_canvas.determinant()):
		return true
	var cur_scale := vp_canvas.get_scale().abs()
	if _rendered_scale.x <= 0.0 or _rendered_scale.y <= 0.0:
		return true
	if absf(cur_scale.x - _rendered_scale.x) / _rendered_scale.x > ZOOM_REANCHOR_TOLERANCE \
			or absf(cur_scale.y - _rendered_scale.y) / _rendered_scale.y > ZOOM_REANCHOR_TOLERANCE:
		return true
	var current_to_buffer := viewport.canvas_transform * vp_canvas.affine_inverse()
	var needed_buffer := current_to_buffer * view
	var safe_buffer := Rect2(Vector2.ONE, Vector2(viewport.size) - Vector2(2.0, 2.0))
	return not safe_buffer.encloses(needed_buffer)
