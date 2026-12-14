extends RefCounted

## Handles MapCamera viewport-resize and portrait/landscape rotation transitions.
## Keeps `_fit_floor_zoom` accurate in both directions (raising when aspect tightens
## in portrait, relaxing when rotating back to landscape) while preserving the
## player's world focal point.


static func on_viewport_size_changed(camera) -> void:
	if camera == null:
		return
	var focal_world: Vector2 = camera.position
	sync_view_scale_compensation(camera)
	refresh_cover_floor(camera)
	camera._enforce_zoom_bounds()
	camera.position = focal_world
	camera._clamp_position()
	camera._emit_view_changed_if_needed(true)


static func refresh_cover_floor(camera) -> void:
	if camera._fit_floor_zoom <= 0.0 or camera._world_bounds.size == Vector2.ZERO:
		return
	var prev_floor: float = camera._fit_floor_zoom
	var was_pinned: bool = absf(camera.zoom.x - prev_floor) <= 0.002 \
		and absf(camera._target_zoom.x - prev_floor) <= 0.002
	var floor_zoom: float = clampf(camera._cover_zoom(), camera.zoom_min, camera._maximum_zoom())
	if is_equal_approx(floor_zoom, prev_floor):
		return
	camera._fit_floor_zoom = floor_zoom
	var target_zoom: float = float(camera.zoom.x)
	if target_zoom < floor_zoom:
		target_zoom = floor_zoom
	elif was_pinned and floor_zoom < target_zoom:
		target_zoom = maxf(floor_zoom, camera._minimum_zoom())
	else:
		return
	camera.zoom = Vector2(target_zoom, target_zoom)
	camera._target_zoom = camera.zoom
	camera._emit_zoom_changed_if_needed()


static func sync_view_scale_compensation(camera) -> void:
	if camera == null or not camera.is_inside_tree():
		return
	var settings: Node = camera.get_node_or_null("/root/GameSettings")
	if settings == null or not settings.has_method("ui_scaling"):
		return
	var scaling = settings.call("ui_scaling")
	if scaling == null or not scaling.has_method("is_touch_profile"):
		return
	if not bool(scaling.call("is_touch_profile")):
		return
	if not scaling.has_method("total_scale"):
		return
	var total_scale := float(scaling.call("total_scale"))
	if total_scale > 0.01:
		camera.set_view_scale_compensation(total_scale)
