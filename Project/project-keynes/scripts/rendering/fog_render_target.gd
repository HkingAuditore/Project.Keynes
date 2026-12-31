extends RefCounted

## Scaled fog keeps its last texture until the animation, camera or published mask needs a draw.
## Renders with a small overscan margin so panning within the margin reuses the cached texture
## instead of forcing a full-screen redraw every frame.
const IDLE_REDRAW_INTERVAL := 1.0 / 15.0
const MOBILE_REDRAW_INTERVAL := 1.0 / 10.0
const OVERSCAN_RATIO := 0.125
const SIZE_DEADBAND_PX := 8
const ZOOM_REANCHOR_TOLERANCE := 0.03

var viewport: SubViewport
var blit: Sprite2D
var elapsed := 0.0
var dirty := true
var _revision := -1
var _has_rendered := false
var _rendered_scale := Vector2.ZERO


func build(layer: CanvasItem, mesh: MeshInstance2D) -> void:
	if viewport != null:
		return
	viewport = SubViewport.new()
	viewport.name = "FogHalfRes"
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.gui_disable_input = true
	viewport.size = Vector2i(2, 2)
	layer.add_child(viewport)
	if mesh.get_parent() == null:
		viewport.add_child(mesh)
	else:
		mesh.reparent(viewport, false)
	# 上采样用 Sprite2D 而不是 TextureRect：Control 的 transform 不是可写属性
	# （只能改 position/scale/size，且受 anchors 约束），而 Sprite2D 直接吃
	# canvas 变换的逆，能精确铺满屏幕。
	# 它留在主画布（canvas 0）里才能参与 z_index 排序：迷雾要在世界之上、UI 之下；
	# 换 CanvasLayer 会跳出画布 0，反而盖住 HUD。
	blit = Sprite2D.new()
	blit.name = "FogBlit"
	blit.centered = false
	blit.texture = viewport.get_texture()
	blit.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# [fog-premultiply 2026-11-21 / _commit_a] SubViewport 是 transparent_bg=true：
	# 雾 shader 写 `vec4(col, alpha)`，混合进全透明目标时已经写成 `rgb * alpha`
	# （预乘），纹理里存的就是预乘色。再用默认 blend_mix 上屏，RGB 会**再乘一次**
	# alpha ⇒ 半透明雾整体偏暗，雾越薄越暗（<100% 档实测亮度比 ~0.75）。
	# 与 scripts/rendering/terrain_render_scale.gd:70-72 的同类 blit 同一口径。
	# 100% 档没有 blit，所以这条只在 _effective_render_scale() < 100 时生效。
	var blit_material := CanvasItemMaterial.new()
	blit_material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	blit.material = blit_material
	blit.top_level = true
	blit.z_as_relative = false
	blit.z_index = 12
	blit.visible = false
	layer.add_child(blit)


func drop(layer: CanvasItem, mesh: MeshInstance2D) -> void:
	if viewport == null:
		return
	mesh.reparent(layer, false)
	layer.remove_child(blit)
	blit.queue_free()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	layer.remove_child(viewport)
	viewport.queue_free()
	blit = null
	viewport = null
	_has_rendered = false
	_rendered_scale = Vector2.ZERO


func sync_visibility(layer: CanvasItem, percent: int) -> void:
	if viewport == null:
		return
	var drawn := layer.is_visible_in_tree()
	blit.visible = drawn
	# Render on the first frame after activation. A viewport that waits for a
	# visible consumer can leave the newly switched fog blank for one frame.
	dirty = true
	_has_rendered = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if drawn else SubViewport.UPDATE_DISABLED
	if drawn:
		_sync_transform(layer, percent, true)


func needs_draw(layer: CanvasItem, percent: int, world: WorldData) -> bool:
	var revision := world.fog_texture_revision if world != null else -1
	var interval := MOBILE_REDRAW_INTERVAL if DCFeatureFlags.is_limited_render_platform() else IDLE_REDRAW_INTERVAL
	var time_due := elapsed >= interval
	# A texture can receive a new visibility mask without changing object identity.
	# Standalone callers without a publisher keep drawing their external inputs.
	var force_redraw := dirty or not _has_rendered or revision != _revision or world == null or time_due
	var time_only := time_due and not dirty and _has_rendered and revision == _revision and world != null
	var reanchored := _sync_transform(layer, percent, force_redraw)
	if not force_redraw and not reanchored:
		return false
	if time_only:
		elapsed = fmod(elapsed, interval)
	else:
		elapsed = 0.0
	dirty = false
	_has_rendered = true
	_revision = revision
	return true


## Scale the transform by the actual target dimensions to preserve alignment and
## screen-space effects at odd window sizes. When panning stays inside the cached
## overscan buffer, keep the existing buffer transform and let FogBlit pan in world space.
func _sync_transform(layer: CanvasItem, percent: int, force_reanchor: bool) -> bool:
	if viewport == null or blit == null:
		return false
	var vp := layer.get_viewport()
	if vp == null:
		return false
	var view := vp.get_visible_rect()
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return false
	var fraction := float(percent) / 100.0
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
