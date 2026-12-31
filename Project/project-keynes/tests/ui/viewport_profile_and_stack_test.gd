extends SceneTree

## Unit + refusal tests (AGENTS.md Rule 6) for responsive UI foundation:
## ViewportProfile, UIScreenStack, TouchTapGuard, MobileDrillStack,
## MobileDirectoryDrawer, and MapWorkModePill.

const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const UIScreenStackScript = preload("res://scripts/ui/ui_screen_stack.gd")
const TouchTapGuardScript = preload("res://scripts/ui/components/touch_tap_guard.gd")
const PortraitBottomSheetScript = preload("res://scripts/ui/components/mobile/portrait_bottom_sheet.gd")
const GameSettingsScript = preload("res://scripts/game/game_settings_service.gd")
const PortraitDockScript = preload("res://scripts/ui/components/map_overlay_portrait_dock.gd")
const MapOverlayToolbarScene = preload("res://scenes/ui/map_overlay_toolbar.tscn")
const DrillHeaderScene = preload("res://scenes/ui/mobile/mobile_drill_header.tscn")
const DrawerScene = preload("res://scenes/ui/mobile/mobile_directory_drawer.tscn")
const WorkPillScene = preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures.append(label)
		push_error("  [FAIL] %s" % label)


func _run() -> void:
	_test_viewport_profile()
	_test_orientation_settings_and_sheet()
	_test_ui_screen_stack()
	_test_touch_tap_guard()
	await _test_mobile_drill_stack()
	await _test_mobile_directory_drawer()
	await _test_map_overlay_portrait_dock_categories()
	await _test_map_work_mode_pill()
	await _test_ui_animation_container_guard()
	print("viewport_profile_and_stack_test: %d failures" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _test_viewport_profile() -> void:
	var ultra: Dictionary = ViewportProfileScript.from_size(Vector2(2560, 1440), false, "auto")
	_expect("2560x1440 desktop is ULTRAWIDE / REGULAR / DESKTOP_MULTI_PANE",
		ultra.width_tier == ViewportProfileScript.WidthTier.ULTRAWIDE
		and ultra.height_tier == ViewportProfileScript.HeightTier.REGULAR
		and not bool(ultra.hierarchical))
	_expect("ultrawide max content width caps at 1360",
		is_equal_approx(ViewportProfileScript.max_content_width(ultra), 1360.0))

	var hd: Dictionary = ViewportProfileScript.from_size(Vector2(1280, 720), false, "auto")
	_expect("1280x720 desktop is WIDE / SHORT / DESKTOP_MULTI_PANE",
		hd.width_tier == ViewportProfileScript.WidthTier.WIDE
		and hd.height_tier == ViewportProfileScript.HeightTier.SHORT
		and not bool(hd.hierarchical))

	var narrow_pc: Dictionary = ViewportProfileScript.from_size(Vector2(853, 480), false, "auto")
	_expect("853x480 desktop auto-switches to MOBILE_HIERARCHICAL",
		narrow_pc.width_tier == ViewportProfileScript.WidthTier.NARROW
		and narrow_pc.height_tier == ViewportProfileScript.HeightTier.CRAMPED
		and bool(narrow_pc.hierarchical))

	var wide_phone: Dictionary = ViewportProfileScript.from_size(Vector2(1600, 720), true, "auto")
	_expect("1600x720 touch stays WIDE / DESKTOP_MULTI_PANE with compact_chrome=true",
		wide_phone.width_tier == ViewportProfileScript.WidthTier.WIDE
		and bool(wide_phone.is_touch) and not bool(wide_phone.hierarchical)
		and bool(wide_phone.compact_chrome))

	var force_hier: Dictionary = ViewportProfileScript.from_size(Vector2(1920, 1080), false, "hierarchical")
	_expect("shell_pref=hierarchical forces hierarchical on 1080p desktop",
		bool(force_hier.hierarchical))

	var split_ok: Dictionary = ViewportProfileScript.from_size(Vector2(853, 480), false, "split")
	_expect("shell_pref=split allows desktop split at 853px", not bool(split_ok.hierarchical))

	# Refusal tests
	var split_refused: Dictionary = ViewportProfileScript.from_size(Vector2(640, 360), false, "split")
	_expect("REFUSE split shell below MIN_SPLIT_SAFE_WIDTH (640x360)",
		bool(split_refused.hierarchical))
	for portrait_sz in [Vector2(720, 1600), Vector2(800, 1600), Vector2(960, 1600)]:
		var p_split: Dictionary = ViewportProfileScript.from_size(portrait_sz, true, "split")
		_expect("REFUSE split shell in portrait viewport (%dx%d)" % [int(portrait_sz.x), int(portrait_sz.y)],
			bool(p_split.portrait) and bool(p_split.hierarchical))

	var zero_size: Dictionary = ViewportProfileScript.from_size(Vector2(-50, 0), false, "auto")
	_expect("REFUSE non-positive viewport dimensions safely",
		float(zero_size.width) >= 1.0 and float(zero_size.height) >= 1.0
		and bool(zero_size.hierarchical))

	var bad_pref: Dictionary = ViewportProfileScript.from_size(Vector2(1280, 720), false, "invalid_shell_mode")
	_expect("REFUSE unknown shell_preference and fall back to auto",
		not bool(bad_pref.hierarchical))

	var portrait_phone: Dictionary = ViewportProfileScript.from_size(Vector2(720, 1480), true, "auto")
	_expect("720x1480 touch is PORTRAIT / NARROW / REGULAR / MOBILE_HIERARCHICAL",
		bool(portrait_phone.portrait)
		and portrait_phone.orientation == ViewportProfileScript.Orientation.PORTRAIT
		and portrait_phone.width_tier == ViewportProfileScript.WidthTier.NARROW
		and portrait_phone.height_tier == ViewportProfileScript.HeightTier.REGULAR
		and bool(portrait_phone.hierarchical)
		and not bool(portrait_phone.portrait_narrow))

	var narrow_portrait: Dictionary = ViewportProfileScript.from_size(Vector2(540, 960), true, "auto")
	_expect("540x960 touch sets portrait_narrow=true",
		bool(narrow_portrait.portrait) and bool(narrow_portrait.portrait_narrow))

	var tablet_portrait: Dictionary = ViewportProfileScript.from_size(Vector2(900, 1200), true, "auto")
	_expect("900x1200 touch is PORTRAIT / MEDIUM / REGULAR",
		bool(tablet_portrait.portrait)
		and tablet_portrait.width_tier == ViewportProfileScript.WidthTier.MEDIUM
		and tablet_portrait.height_tier == ViewportProfileScript.HeightTier.REGULAR)


func _test_orientation_settings_and_sheet() -> void:
	# GameSettings screen_orientation allowlist + refusal tests
	_expect("normalize_screen_orientation accepts auto/landscape/portrait",
		GameSettingsScript.normalize_screen_orientation("auto") == "auto"
		and GameSettingsScript.normalize_screen_orientation("LANDSCAPE") == "landscape"
		and GameSettingsScript.normalize_screen_orientation(" portrait ") == "portrait")
	_expect("REFUSE null/empty/invalid screen_orientation back to auto",
		GameSettingsScript.normalize_screen_orientation(null) == "auto"
		and GameSettingsScript.normalize_screen_orientation("") == "auto"
		and GameSettingsScript.normalize_screen_orientation("upside_down") == "auto")
	_expect("display_orientation_for maps all three modes accurately",
		GameSettingsScript.display_orientation_for("auto") == DisplayServer.SCREEN_SENSOR
		and GameSettingsScript.display_orientation_for("landscape") == DisplayServer.SCREEN_SENSOR_LANDSCAPE
		and GameSettingsScript.display_orientation_for("portrait") == DisplayServer.SCREEN_SENSOR_PORTRAIT)

	# GameSettings portrait_panel_default allowlist + refusal tests
	_expect("normalize_portrait_panel_default accepts split/full/half",
		GameSettingsScript.normalize_portrait_panel_default("split") == "split"
		and GameSettingsScript.normalize_portrait_panel_default(" FULL ") == "full"
		and GameSettingsScript.normalize_portrait_panel_default("Half") == "half")
	_expect("REFUSE null/empty/invalid/non-string portrait_panel_default back to split",
		GameSettingsScript.normalize_portrait_panel_default(null) == "split"
		and GameSettingsScript.normalize_portrait_panel_default("") == "split"
		and GameSettingsScript.normalize_portrait_panel_default(123) == "split"
		and GameSettingsScript.normalize_portrait_panel_default("quarter") == "split")
	_expect("country/inspector defaults map accurately for split/full/half",
		GameSettingsScript.country_panel_default_expanded("split")
		and GameSettingsScript.inspector_panel_default_detent("split") == &"half"
		and GameSettingsScript.country_panel_default_expanded("full")
		and GameSettingsScript.inspector_panel_default_detent("full") == &"full"
		and not GameSettingsScript.country_panel_default_expanded("half")
		and GameSettingsScript.inspector_panel_default_detent("half") == &"half")

	# PortraitBottomSheet geometry & refusal tests
	var sheet = PortraitBottomSheetScript.new()
	_expect("REFUSE invalid detent id on set_detent",
		not sheet.set_detent(&"invalid_detent") and not sheet.set_detent("") and not sheet.set_detent(null))
	_expect("REFUSE non-positive host size on compute_sheet_rect",
		PortraitBottomSheetScript.compute_sheet_rect(Vector2(0, 1000), 108.0, &"half") == Rect2()
		and PortraitBottomSheetScript.compute_sheet_rect(Vector2(-10, -20), 108.0, &"half") == Rect2())
	var half_rect: Rect2 = PortraitBottomSheetScript.compute_sheet_rect(Vector2(720, 1480), 108.0, &"half")
	_expect("half detent sits cleanly below top bar and inside 720x1480 host",
		half_rect.position.y >= 116.0 and half_rect.end.y <= 1473.0
		and absf(half_rect.size.y - 1480.0 * 0.48) <= 2.0)
	var full_rect: Rect2 = PortraitBottomSheetScript.compute_sheet_rect(Vector2(720, 1480), 108.0, &"full")
	_expect("full detent respects top bar clearance",
		full_rect.position.y >= 115.0 and full_rect.size.y > half_rect.size.y)
	_expect("REFUSE NaN drag delta without corrupting detent",
		PortraitBottomSheetScript.snap_detent_for_drag(&"half", NAN, 1480.0) == &"half")
	_expect("upward drag snaps half -> full; downward snaps half -> peek",
		PortraitBottomSheetScript.snap_detent_for_drag(&"half", -120.0, 1480.0) == &"full"
		and PortraitBottomSheetScript.snap_detent_for_drag(&"half", 120.0, 1480.0) == &"peek")


func _test_ui_screen_stack() -> void:
	var stack = UIScreenStackScript.new()
	var order: Array[String] = []
	var modal_open := [true]
	var subview_open := [true]
	var ws_open := [true]

	# Refusal tests: bad registrations
	_expect("REFUSE empty layer id registration",
		not stack.register(&"", 100, func() -> bool: return true, func() -> void: pass))
	_expect("REFUSE invalid is_active callable",
		not stack.register(&"bad1", 100, Callable(), func() -> void: pass))
	_expect("REFUSE invalid dismiss callable",
		not stack.register(&"bad2", 100, func() -> bool: return true, Callable()))
	_expect("REFUSE touch on unregistered id", not stack.touch(&"ghost"))
	_expect("REFUSE dismiss_top on empty stack", not stack.dismiss_top())
	_expect("stack remains empty after refused registrations", stack.entry_count() == 0)

	# Valid layered registration + LIFO priority
	_expect("register workspace layer", stack.register(&"ws", UIScreenStackScript.LAYER_WORKSPACE,
		func() -> bool: return ws_open[0],
		func() -> bool: ws_open[0] = false; order.append("ws"); return true))
	_expect("register subview layer", stack.register(&"sub", UIScreenStackScript.LAYER_SUBVIEW,
		func() -> bool: return subview_open[0],
		func() -> bool: subview_open[0] = false; order.append("sub"); return true))
	_expect("register modal layer", stack.register(&"modal", UIScreenStackScript.LAYER_MODAL,
		func() -> bool: return modal_open[0],
		func() -> bool: modal_open[0] = false; order.append("modal"); return true))

	_expect("top active is modal", stack.top_active_id() == &"modal")
	_expect("first dismiss pops modal", stack.dismiss_top())
	_expect("second dismiss pops subview", stack.dismiss_top())
	_expect("third dismiss pops workspace", stack.dismiss_top())
	_expect("REFUSE fourth dismiss when all inactive", not stack.dismiss_top())
	_expect("dismiss order respected layer priority", order == ["modal", "sub", "ws"])

	# Same-frame Android go_back deduplication guard
	UIScreenStackScript.reset_go_back_guard()
	_expect("consume_go_back accepts first call on frame 42",
		UIScreenStackScript.consume_go_back(42))
	_expect("REFUSE duplicate consume_go_back on same frame 42",
		not UIScreenStackScript.consume_go_back(42))
	_expect("consume_go_back accepts next frame 43",
		UIScreenStackScript.consume_go_back(43))
	UIScreenStackScript.reset_go_back_guard()


func _test_touch_tap_guard() -> void:
	var guard = TouchTapGuardScript.new(12.0)
	# Valid tap
	_expect("valid tap press+release fires",
		not guard.process_tap(_mb(MOUSE_BUTTON_LEFT, true, Vector2(100, 100)))
		and guard.process_tap(_mb(MOUSE_BUTTON_LEFT, false, Vector2(104, 103))))

	# Refusal: right mouse click
	_expect("REFUSE right mouse button tap",
		not guard.process_tap(_mb(MOUSE_BUTTON_RIGHT, true, Vector2(50, 50)))
		and not guard.process_tap(_mb(MOUSE_BUTTON_RIGHT, false, Vector2(50, 50))))

	# Refusal: drag exceeds threshold
	guard.process_tap(_mb(MOUSE_BUTTON_LEFT, true, Vector2(100, 100)))
	guard.process_tap(_mm(Vector2(100, 130)))
	_expect("REFUSE tap after vertical scroll drag",
		not guard.process_tap(_mb(MOUSE_BUTTON_LEFT, false, Vector2(100, 130))))

	# Refusal: mismatched pointer_id
	guard.begin(Vector2(10, 10), 1)
	_expect("REFUSE release from mismatched pointer_id",
		not guard.end_tap(Vector2(10, 10), 2))
	guard.cancel()

	# Axis lock: vertical drag yields AXIS_VERTICAL and refuses horizontal slider lock
	guard.process_axis_slider(_mb(MOUSE_BUTTON_LEFT, true, Vector2(50, 50)))
	var v_axis: int = guard.process_axis_slider(_mm(Vector2(52, 72)))
	_expect("vertical drag locks AXIS_VERTICAL",
		v_axis == TouchTapGuardScript.AXIS_VERTICAL)
	var after_wobble: int = guard.process_axis_slider(_mm(Vector2(95, 74)))
	_expect("REFUSE switching to horizontal after vertical scroll lock",
		after_wobble == TouchTapGuardScript.AXIS_VERTICAL)
	guard.process_axis_slider(_mb(MOUSE_BUTTON_LEFT, false, Vector2(95, 74)))

	# Horizontal drag locks AXIS_HORIZONTAL
	guard.process_axis_slider(_mb(MOUSE_BUTTON_LEFT, true, Vector2(50, 50)))
	var h_axis: int = guard.process_axis_slider(_mm(Vector2(76, 53)))
	_expect("horizontal drag locks AXIS_HORIZONTAL",
		h_axis == TouchTapGuardScript.AXIS_HORIZONTAL)
	guard.process_axis_slider(_mb(MOUSE_BUTTON_LEFT, false, Vector2(76, 53)))


func _test_mobile_drill_stack() -> void:
	var header := DrillHeaderScene.instantiate() as Control
	var scroll := ScrollContainer.new()
	root.add_child(header)
	root.add_child(scroll)
	await process_frame

	_expect("REFUSE empty root id on MobileDrillStack",
		not bool(header.call("set_root", &"", "空")))
	_expect("set_root succeeds with valid id",
		bool(header.call("set_root", &"l1", "孟菲斯")))
	_expect("REFUSE pop_level at root depth",
		not bool(header.call("pop_level", scroll)))
	_expect("REFUSE push_level with empty id",
		not bool(header.call("push_level", &"", "无效", {}, scroll)))

	_expect("push L2 succeeds",
		bool(header.call("push_level", &"l2_pop", "人口", {}, scroll)))
	_expect("push L3 succeeds",
		bool(header.call("push_level", &"l3_cohort", "农民", {}, scroll)))
	_expect("depth is 3 and breadcrumb shows last 2 segments",
		int(header.call("depth")) == 3
		and String(header.call("breadcrumb_text")) == "人口 › 农民")
	_expect("pop returns to L2",
		bool(header.call("pop_level", scroll)) and int(header.call("depth")) == 2)
	_expect("pop returns to L1",
		bool(header.call("pop_level", scroll)) and int(header.call("depth")) == 1)
	_expect("REFUSE pop past L1", not bool(header.call("pop_level", scroll)))

	header.queue_free()
	scroll.queue_free()
	await process_frame


func _test_mobile_directory_drawer() -> void:
	var drawer := DrawerScene.instantiate() as Control
	root.add_child(drawer)
	await process_frame

	_expect("REFUSE opening drawer with empty items",
		not bool(drawer.call("open_items", "目录", [])) and not bool(drawer.call("is_open")))
	_expect("REFUSE opening drawer with only invalid items",
		not bool(drawer.call("open_items", "目录", [{"id": &"", "label": "缺ID"}, "bad"]))
		and not bool(drawer.call("is_open")))

	var picked: Array = []
	drawer.item_selected.connect(func(id: StringName, _item: Dictionary) -> void: picked.append(id))
	var opened := bool(drawer.call("open_items", "国家事务", [
		{"id": &"economy", "label": "经济", "disabled": false},
		{"id": &"locked", "label": "未开放", "disabled": true},
	], &"economy", "left"))
	await process_frame
	_expect("drawer opens with valid items", opened and bool(drawer.call("is_open")))
	var items_box := drawer.get_node("%Items") as VBoxContainer
	var disabled_row := items_box.get_child(1) as Button
	_expect("REFUSE interaction on disabled drawer item",
		disabled_row != null and disabled_row.disabled)
	var valid_row := items_box.get_child(0) as Button
	valid_row.pressed.emit()
	_expect("selecting enabled drawer item emits id and closes drawer",
		picked == [&"economy"] and not bool(drawer.call("is_open")))

	# >= 8 action items auto-switches to 2-column compact grid
	var many_items: Array = [{"id": &"__hdr__", "label": "图层", "section_header": true}]
	for idx in range(8):
		many_items.append({"id": StringName("item_%d" % idx), "label": "项 %d" % idx})
	var opened_grid := bool(drawer.call("open_items", "地图图层", many_items, &"item_0", "left"))
	await process_frame
	var grid_node := items_box.get_child(1) as GridContainer if items_box.get_child_count() >= 2 else null
	_expect("drawer switches to 2-column grid for >= 8 items",
		opened_grid and grid_node != null and grid_node.columns == 2 and grid_node.get_child_count() == 8)

	drawer.queue_free()
	await process_frame


func _test_map_overlay_portrait_dock_categories() -> void:
	var toolbar := MapOverlayToolbarScene.instantiate() as Control
	root.add_child(toolbar)
	await process_frame

	var geo_items: Array = PortraitDockScript.build_drawer_items(toolbar, toolbar.Category.GEOGRAPHY)
	var geo_cats: Dictionary = {}
	var geo_actions := 0
	var has_suitability := false
	for raw in geo_items:
		var item := raw as Dictionary
		if not bool(item.get("section_header", false)):
			geo_actions += 1
			geo_cats[int(item.get("category", -1))] = true
			has_suitability = has_suitability or item.get("request", {}).get("mode") == OverlayMode.MODE.COLONIZATION_SUITABILITY
	_expect("GEOGRAPHY drawer includes settlement suitability and excludes TAX",
		geo_actions == 9 and has_suitability and geo_cats.size() == 1 and geo_cats.has(toolbar.Category.GEOGRAPHY))

	var tax_items: Array = PortraitDockScript.build_drawer_items(toolbar, toolbar.Category.TAX)
	var tax_cats: Dictionary = {}
	var tax_actions := 0
	for raw in tax_items:
		var item := raw as Dictionary
		if not bool(item.get("section_header", false)):
			tax_actions += 1
			tax_cats[int(item.get("category", -1))] = true
	_expect("TAX drawer contains only TAX items (6 modes, no GEOGRAPHY)",
		tax_actions == 6 and tax_cats.size() == 1 and tax_cats.has(toolbar.Category.TAX))

	var all_items: Array = PortraitDockScript.build_drawer_items(toolbar, toolbar.Category.NONE)
	var all_cats: Dictionary = {}
	var has_res_dir := false
	var has_bio_dir := false
	for raw in all_items:
		var item := raw as Dictionary
		var id := StringName(item.get("id", &""))
		if id == &"__cat_res__":
			has_res_dir = true
		elif id == &"__cat_bio__":
			has_bio_dir = true
		elif not bool(item.get("section_header", false)):
			all_cats[int(item.get("category", -1))] = true
	_expect("NONE (portrait FAB) drawer includes directory entries + GEOGRAPHY + TAX",
		has_res_dir and has_bio_dir
		and all_cats.has(toolbar.Category.GEOGRAPHY)
		and all_cats.has(toolbar.Category.TAX))

	var bad_items: Array = PortraitDockScript.build_drawer_items(toolbar, -99)
	_expect("REFUSE unknown overlay category without merging GEOGRAPHY/TAX",
		bad_items.is_empty())

	toolbar.queue_free()
	await process_frame


func _test_map_work_mode_pill() -> void:
	var pill := WorkPillScene.instantiate() as Control
	root.add_child(pill)
	await process_frame

	_expect("REFUSE pill present with empty id",
		not bool(pill.call("present", {"id": &"", "prompt": "测试"}))
		and not bool(pill.call("is_active")))
	_expect("REFUSE pill present with blank prompt",
		not bool(pill.call("present", {"id": &"pick", "prompt": "   "}))
		and not bool(pill.call("is_active")))

	var returned := [0]
	_expect("pill presents valid work mode",
		bool(pill.call("present", {
			"id": &"colonization_pick",
			"prompt": "点击地图选点",
			"return_label": "回到派遣",
			"on_return": func() -> void: returned[0] += 1,
		})) and bool(pill.call("is_active", &"colonization_pick")))
	pill.call("dismiss", &"wrong_owner")
	_expect("REFUSE dismiss from mismatched mode id",
		bool(pill.call("is_active", &"colonization_pick")))
	pill.call("dismiss", &"colonization_pick")
	_expect("matching dismiss hides pill", not bool(pill.call("is_active")))

	pill.queue_free()
	await process_frame


func _test_ui_animation_container_guard() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	host.visible = false
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var child := PanelContainer.new()
	child.custom_minimum_size = Vector2(360, 420)
	center.add_child(child)
	host.add_child(center)
	root.add_child(host)
	await process_frame
	# Show and immediately call fade_slide_in BEFORE CenterContainer sorts (the exact PauseMenu race).
	host.visible = true
	UIAnimation.fade_slide_in(child, Vector2(0.0, -10.0), 0.08)
	await create_timer(0.14).timeout
	_expect("REFUSE caching _ui_rest_position on Container child",
		not child.has_meta("_ui_rest_position"))
	var rect := child.get_global_rect()
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	_expect("Container child stays centered after fade_slide_in (%s)" % rect,
		absf(cx - 640.0) <= 2.0 and absf(cy - 360.0) <= 2.0)
	UIAnimation.reject_shake(child, 6.0, 0.08)
	await create_timer(0.12).timeout
	_expect("Container child stays centered after reject_shake",
		not child.has_meta("_ui_rest_position")
		and absf((child.get_global_rect().position.x + child.size.x * 0.5) - 640.0) <= 2.0)
	host.queue_free()
	await process_frame


func _mb(btn: MouseButton, pressed: bool, pos: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	return e


func _mm(pos: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	return e
