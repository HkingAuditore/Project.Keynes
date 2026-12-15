extends RefCounted

## Mobile segmented view shell for IdeologyWorkspace.
## On wide desktop screens both columns remain side by side.
## On mobile/narrow viewports (< 780px or MOBILE_HIERARCHICAL), shows a
## two-segment switcher ("已装槽位" / "理念收藏") so each pane gets full width.

const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const MOBILE_SPLIT_BREAKPOINT := 780.0


static func ensure_built(host) -> void:
	if host == null or host._state.mobile_segment_bar != null or host._root == null:
		return
	var bar := UIControlParts.h_box_container()
	bar.name = "MobileSegmentBar"
	bar.visible = false
	bar.add_theme_constant_override("separation", 8)
	var slots_btn := UIControlParts.button()
	slots_btn.name = "SlotsSegmentButton"
	slots_btn.text = "已装槽位"
	slots_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slots_btn.theme_type_variation = &"PKPrimaryButton"
	slots_btn.pressed.connect(func() -> void:
		set_mobile_pane(host, "slots"))
	bar.add_child(slots_btn)
	var collection_btn := UIControlParts.button()
	collection_btn.name = "CollectionSegmentButton"
	collection_btn.text = "理念收藏"
	collection_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collection_btn.theme_type_variation = &"PKIconButton"
	collection_btn.pressed.connect(func() -> void:
		set_mobile_pane(host, "collection"))
	bar.add_child(collection_btn)
	var body_index: int = host._body.get_index() if host._body != null else host._root.get_child_count()
	host._root.add_child(bar)
	host._root.move_child(bar, body_index)
	host._state.mobile_segment_bar = bar
	host._state.mobile_slots_button = slots_btn
	host._state.mobile_collection_button = collection_btn


static func is_mobile_mode(host) -> bool:
	if host == null:
		return false
	var width: float = host.size.x
	if width <= 0.0 and host.is_inside_tree():
		width = ViewportProfile.safe_size_for(host).x
	if width > 0.0 and width < MOBILE_SPLIT_BREAKPOINT:
		return true
	return ViewportProfile.is_mobile_hierarchical(host)


static func set_mobile_pane(host, pane: String) -> void:
	if host == null:
		return
	if pane != "slots" and pane != "collection":
		return
	host._state.mobile_pane = pane
	apply_layout(host)


static func apply_layout(host) -> void:
	if host == null or host._body == null:
		return
	ensure_built(host)
	var mobile := is_mobile_mode(host)
	var tight := mobile or TouchUI.is_touch()
	ViewportProfile.apply_compact_stylebox_margins(host, &"panel", tight, 8.0, 6.0, 8.0, 8.0)
	if host._root != null:
		host._root.add_theme_constant_override(&"separation", 4 if tight else 8)
	if host._state.mobile_segment_bar != null:
		host._state.mobile_segment_bar.visible = mobile
		var min_h := maxf(34.0, TouchUI.min_units())
		if host._state.mobile_slots_button != null:
			host._state.mobile_slots_button.custom_minimum_size.y = min_h
		if host._state.mobile_collection_button != null:
			host._state.mobile_collection_button.custom_minimum_size.y = min_h
	var narrow_top: bool = mobile or (host.size.x > 0.0 and host.size.x < 680.0)
	if host._state.top_title != null:
		var identity := host._state.top_title.get_parent() as Control
		if identity != null:
			identity.visible = not narrow_top
	if host._point_scroll != null and narrow_top:
		host._point_scroll.custom_minimum_size = Vector2(160.0, 44.0)
	if host._offer_button != null and narrow_top:
		host._offer_button.custom_minimum_size = Vector2(120.0, maxf(36.0, TouchUI.min_units()))
	if not mobile:
		if host._state.slot_column != null:
			host._state.slot_column.visible = true
		if host._state.collection_column != null:
			host._state.collection_column.visible = true
		return
	var pane: String = String(host._state.mobile_pane)
	if pane != "slots" and pane != "collection":
		pane = "slots"
		host._state.mobile_pane = pane
	var show_slots := pane == "slots"
	if host._state.slot_column != null:
		host._state.slot_column.visible = show_slots
		host._state.slot_column.custom_minimum_size.x = 0.0
		host._state.slot_column.size_flags_stretch_ratio = 1.0
	if host._state.collection_column != null:
		host._state.collection_column.visible = not show_slots
		host._state.collection_column.custom_minimum_size.x = 0.0
		host._state.collection_column.size_flags_stretch_ratio = 1.0
	if host._state.mobile_slots_button != null:
		host._state.mobile_slots_button.theme_type_variation = (
			&"PKPrimaryButton" if show_slots else &"PKIconButton")
	if host._state.mobile_collection_button != null:
		host._state.mobile_collection_button.theme_type_variation = (
			&"PKPrimaryButton" if not show_slots else &"PKIconButton")


static func update_counts(host, equipped_count: int, slots_capacity: int, known_count: int) -> void:
	if host == null:
		return
	if host._state.mobile_slots_button != null:
		host._state.mobile_slots_button.text = "已装槽位 (%d/%d)" % [equipped_count, slots_capacity]
	if host._state.mobile_collection_button != null:
		host._state.mobile_collection_button.text = "理念收藏 (%d)" % known_count
