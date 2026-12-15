extends Node2D

## Only solid UI backdrops explicitly registered by the player scene can hide the map.
var backdrops: Array[ColorRect] = []
var _loading: ColorRect
var _badge: CanvasItem
var _saved_badge_layer := 0


func bind_loading_backdrop(loading: ColorRect, badge: CanvasItem) -> void:
	_restore_badge_layer()
	backdrops.erase(_loading)
	_loading = loading
	_badge = badge
	# 仅加载页遮住时代徽章，年报等后注册的背景只控制地图。
	backdrops.push_front(loading)


func register_backdrop(backdrop: Control) -> void:
	if backdrop is ColorRect and not backdrops.has(backdrop):
		backdrops.append(backdrop)


func covered_by_ui() -> bool:
	return _covering_backdrop() != null


func update_draw_coverage() -> bool:
	var cover := _covering_backdrop()
	if cover != null and cover == _loading and is_instance_valid(_badge):
		# 只剔除绘制，徽章仍接收纹理和排队的刷新。首次半透明帧即可复用画布命令。
		if _badge.visibility_layer != 0:
			_saved_badge_layer = _badge.visibility_layer
			_badge.visibility_layer = 0
	elif _saved_badge_layer != 0:
		_restore_badge_layer()
	return cover != null


func _restore_badge_layer() -> void:
	if _saved_badge_layer != 0 and is_instance_valid(_badge) and _badge.visibility_layer == 0:
		_badge.visibility_layer = _saved_badge_layer
	_saved_badge_layer = 0


func _exit_tree() -> void:
	_restore_badge_layer()


func _covering_backdrop() -> ColorRect:
	for backdrop in backdrops:
		if is_instance_valid(backdrop) and backdrop.is_visible_in_tree() and _covers_viewport(backdrop):
			return backdrop
	return null


func _covers_viewport(backdrop: ColorRect) -> bool:
	var canvas_layer := backdrop.get_canvas_layer_node()
	if canvas_layer != null and not canvas_layer.visible:
		return false
	if backdrop.color.a < 1.0 or backdrop.self_modulate.a < 1.0 or backdrop.material != null:
		return false
	var view := backdrop.get_viewport_rect()
	var mask := backdrop.get_viewport().canvas_cull_mask
	var item: CanvasItem = backdrop
	while item != null:
		if item.modulate.a < 1.0 or (item.visibility_layer & mask) == 0:
			return false
		if item == backdrop or (item is Control and item.clip_contents):
			var control := item as Control
			var to_screen := item.get_global_transform_with_canvas()
			if to_screen.x.y != 0.0 or to_screen.y.x != 0.0 or not (
					to_screen * Rect2(Vector2.ZERO, control.size)).encloses(view):
				return false
		item = item.get_parent() as CanvasItem
	return true
