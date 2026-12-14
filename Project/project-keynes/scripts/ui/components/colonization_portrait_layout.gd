extends RefCounted

## Applies portrait bottom-half docking for ColonizationPlannerPanel so the top
## half of the viewport remains an interactive map during expedition planning.

const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")


static func apply_portrait_if_needed(host, viewport_size: Vector2, touch: bool) -> bool:
	if not ViewportProfile.is_portrait_size(viewport_size):
		return false
	host.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var picking_map := touch and bool(host._target_picking or host._source_picking)
	var body := host.get_node("%Body") as BoxContainer
	var footer := host.get_node_or_null("Margin/Root/Footer") as Control
	body.visible = not picking_map
	if footer != null:
		footer.visible = not picking_map
	if picking_map and host._state.source_filter_scroll != null:
		host._state.source_filter_scroll.visible = false
	var w := maxf(280.0, viewport_size.x - 16.0)
	var h := 118.0 if picking_map else maxf(240.0, roundf(viewport_size.y * 0.52) - 8.0)
	var top_y := (116.0 if picking_map else (viewport_size.y - h - 8.0))
	host.position = Vector2(8.0, top_y)
	host.size = Vector2(w, h)
	body.vertical = w < 640.0
	host._state.population_label.visible = false
	host._apply_narrow_density(w < 680.0 or picking_map)
	if picking_map:
		var tools := host.get_node_or_null("%Tools") as Control
		if tools != null:
			tools.visible = false
	var list_pane := host.get_node("%ListPane") as Control
	var preview_scroll := host.get_node("%PreviewScroll") as Control
	list_pane.size_flags_stretch_ratio = 0.44
	preview_scroll.size_flags_stretch_ratio = 0.56
	host.TargetProspect.paint(host)
	return true
