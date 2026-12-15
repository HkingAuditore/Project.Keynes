extends SceneTree

const MapDrawVisibility := preload("res://scripts/rendering/map_draw_visibility.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var parent := Node2D.new()
	root.add_child(parent)
	var backdrop := ColorRect.new()
	backdrop.position = Vector2.ZERO
	backdrop.size = root.get_visible_rect().size
	parent.add_child(backdrop)
	var visibility := MapDrawVisibility.new()
	root.add_child(visibility)
	var solid_fills_view := visibility._covers_viewport(backdrop)
	backdrop.color.a = 0.5
	var transparent_is_rejected := not visibility._covers_viewport(backdrop)
	backdrop.color.a = 1.0
	var badge := Control.new()
	parent.add_child(badge)
	badge.visibility_layer = 5
	visibility.bind_loading_backdrop(backdrop, badge)
	var diagnostics_only := visibility.covered_by_ui() and badge.visibility_layer == 5
	var culled := visibility.update_draw_coverage() and badge.visibility_layer == 0
	backdrop.visibility_layer = 0
	var hidden_cover := not visibility.update_draw_coverage() and badge.visibility_layer == 5
	var annual := ColorRect.new()
	annual.size = backdrop.size
	parent.add_child(annual)
	visibility.register_backdrop(annual)
	var annual_only := visibility.update_draw_coverage() and badge.visibility_layer == 5
	backdrop.visibility_layer = 1
	var overlap := visibility.update_draw_coverage() and badge.visibility_layer == 0
	backdrop.hide()
	var released := visibility.update_draw_coverage() and badge.visibility_layer == 5
	badge.visibility_layer = 0
	backdrop.show()
	visibility.update_draw_coverage()
	backdrop.hide()
	visibility.update_draw_coverage()
	var custom_mask_preserved := badge.visibility_layer == 0
	visibility.queue_free()
	parent.queue_free()
	var ok := solid_fills_view and transparent_is_rejected and diagnostics_only and culled and hidden_cover \
		and annual_only and overlap and released and custom_mask_preserved
	print("map draw visibility: ", ok)
	quit(0 if ok else 1)
