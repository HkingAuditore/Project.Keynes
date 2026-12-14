extends RefCounted

## Responsive sizing, scroll-fitting, whole-card tap, and map-locate pill helper
## for NarrativeEventDialog.

const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuard = preload("res://scripts/ui/components/touch_tap_guard.gd")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")


static func apply_sheet_bounds(host) -> Vector2:
	var view := ViewportProfile.safe_size_for(host)
	if host.size.x > 1.0 and host.size.y > 1.0:
		view = Vector2(minf(view.x, host.size.x), minf(view.y, host.size.y))
	if view.x <= 1.0 or view.y <= 1.0:
		view = Vector2(1280.0, 720.0)
	var portrait := view.y > view.x
	var sheet_w := minf(740.0, maxf(300.0, view.x - 24.0))
	var max_sheet_h := 760.0 if portrait else 500.0
	var sheet_h := minf(max_sheet_h, maxf(240.0, view.y - (48.0 if portrait else 24.0)))
	if host._main_sheet != null:
		host._main_sheet.custom_minimum_size = Vector2(sheet_w, sheet_h)
		host._main_sheet.pivot_offset = host._main_sheet.size * 0.5
	if host._art_clip != null:
		host._art_clip.custom_minimum_size.x = 0.0
	if host._title_label != null:
		host._title_label.add_theme_font_size_override("font_size", 24 if view.x < 680.0 or view.y < 500.0 else 34)
	if host._emblem_badge != null:
		var badge_px := 36.0 if view.y < 500.0 else 54.0
		host._emblem_badge.custom_minimum_size = Vector2(badge_px, badge_px)
	return view


static func fit_content_scroll(host) -> void:
	if host == null or host._content_scroll == null or host._content_col == null or host._art_clip == null:
		return
	if not host.is_inside_tree():
		return
	var view := apply_sheet_bounds(host)
	var view_h := view.y
	if view_h <= 1.0:
		return
	var margin_y := 24.0 if view_h < 520.0 else 48.0
	if view_h < 460.0:
		host._art_clip.visible = false
		host._art_clip.custom_minimum_size.y = 0.0
	else:
		host._art_clip.visible = true
		host._art_clip.custom_minimum_size.y = 84.0 if view_h < 560.0 else 134.0
	host._content_scroll.custom_minimum_size.y = 0.0
	if _content_fits(host, view_h, margin_y):
		host._content_scroll.custom_minimum_size.y = host._content_col.get_combined_minimum_size().y
		return
	if host._art_clip.visible and host._art_clip.custom_minimum_size.y > 84.0:
		host._art_clip.custom_minimum_size.y = 84.0
		host._content_scroll.custom_minimum_size.y = 0.0
		if _content_fits(host, view_h, margin_y):
			host._content_scroll.custom_minimum_size.y = host._content_col.get_combined_minimum_size().y
			return
	if host._art_clip.visible and view_h < 620.0:
		host._art_clip.visible = false
		host._art_clip.custom_minimum_size.y = 0.0
		if _content_fits(host, view_h, margin_y):
			host._content_scroll.custom_minimum_size.y = host._content_col.get_combined_minimum_size().y
			return
	var chrome := _chrome_height(host)
	var avail := maxf(100.0, view_h - margin_y - chrome)
	host._content_scroll.custom_minimum_size.y = avail
	TouchUI.widen_scrollbars(host)


static func _content_fits(host, view_h: float, margin_y: float) -> bool:
	var natural: float = host._content_col.get_combined_minimum_size().y
	return natural <= view_h - margin_y - _chrome_height(host)


static func _chrome_height(host) -> float:
	var saved: Vector2 = host._main_sheet.custom_minimum_size
	host._main_sheet.custom_minimum_size = Vector2(saved.x, 0.0)
	var sheet_min: float = host._main_sheet.get_combined_minimum_size().y
	host._main_sheet.custom_minimum_size = saved
	return maxf(0.0, sheet_min)


static func bind_whole_card_tap(card: PanelContainer, choose_btn: Button,
		normal_paper: StyleBoxTexture, hover_paper: StyleBoxTexture) -> void:
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var guard := TouchTapGuard.new()
	card.gui_input.connect(func(event: InputEvent) -> void:
		if choose_btn == null or not is_instance_valid(choose_btn) or choose_btn.disabled:
			return
		if guard.process_tap(event):
			choose_btn.pressed.emit()
			card.accept_event()
	)
	card.mouse_entered.connect(func() -> void:
		if is_instance_valid(choose_btn) and not choose_btn.disabled:
			card.add_theme_stylebox_override("panel", hover_paper))
	card.mouse_exited.connect(func() -> void:
		card.add_theme_stylebox_override("panel", normal_paper))


static func enter_locate_mode(host) -> void:
	if host == null or not host.is_inside_tree():
		return
	var host_ref: WeakRef = weakref(host)
	var center := host.get_node_or_null("Center") as Control
	if host._backdrop != null:
		host._backdrop.visible = false
	if center != null:
		center.visible = false
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill: Control = host._locate_pill
	if pill == null or not is_instance_valid(pill):
		var layer := ViewportProfile.modal_host_for(host)
		if layer == null:
			layer = host.get_parent()
		if layer == null:
			return
		pill = MapWorkModePillScene.instantiate() as Control
		pill.name = "NarrativeLocatePill"
		layer.add_child(pill)
		host._locate_pill = pill
	pill.call("present", {
		"id": &"narrative_locate",
		"icon_key": &"system.target",
		"prompt": "正在查看事件地点 · %s" % String(host._title_label.text if host._title_label != null else "事件"),
		"return_label": "回到事件",
		"show_cancel": false,
		"on_return": func() -> void:
			var target = host_ref.get_ref()
			if target != null and is_instance_valid(target):
				exit_locate_mode(target),
	})


static func exit_locate_mode(host) -> void:
	if host == null:
		return
	if host._locate_pill != null and is_instance_valid(host._locate_pill):
		host._locate_pill.call("dismiss", &"narrative_locate")
	if host._backdrop != null:
		host._backdrop.visible = true
	var center := host.get_node_or_null("Center") as Control
	if center != null:
		center.visible = true
	host.mouse_filter = Control.MOUSE_FILTER_STOP
	if host.visible:
		host.call_deferred("_layout_sheet")
