extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Real campaign publications with the postwar fixture's two staged border strips.
## Exercise the coordinate picker and dossier route, not OS mouse dispatch.
const Campaign := preload("res://tests/runtime/military_postwar_scenario.gd")
const Routes := preload("res://scripts/ui/game_ui/selected_cell_routes.gd")
# player_game.tscn: UI/UIRoot (23_theme) -> PanelLayer -> CountryPanel.
# The panel scene supplies the scrim, PKCountryShell and PKCountryPage itself.
const SESSION_THEME := preload("res://assets/themes/player_session_theme.tres")
const PANEL := preload("res://scenes/ui/country_panel.tscn")
const SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(1942, 873)]
const ZOOMS := [0.25, 0.8, 1.8]


class DossierShell:
	const COUNTRY_DIRTY_MILITARY := preload("res://scripts/ui/game_ui/world_panel_routes.gd").COUNTRY_DIRTY_MILITARY
	var _country_view_model := CountryViewModel.new()
	var _player_controller: PlayerController
	var _country_panel: CountryPanel
	var _right_panel := Control.new()

	func open_country_section(section: String) -> void:
		_country_panel.show_section(section, _country_view_model.build(section))

	func _military_dossier_payload(_kind: String, _id: int, _cell: int) -> Dictionary:
		# A read-only fallback must never satisfy a player route.
		return {}


var _surface := SubViewport.new()
var _terrain := HexRenderer.new()
var _shell := DossierShell.new()
var _output := ""
var _cases: Array[Dictionary] = []
var _routes_checked := 0


func _run() -> void:
	_output = ProjectSettings.globalize_path("res://../../tmp/military_ui").simplify_path().path_join(
		"live_front_%d_%d" % [Time.get_unix_time_from_system(), OS.get_process_id()])
	_surface.size = SIZES[0]
	_surface.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_surface)
	_surface.add_child(_terrain)
	var graphics := DisplayServer.get_name() != "headless" and not RenderingServer.get_video_adapter_name().is_empty()
	_expect("graphics device required", graphics)
	if graphics:
		var created := DirAccess.make_dir_recursive_absolute(_output)
		_expect("capture directory: " + _output, created == OK)
		if created == OK:
			await _campaign()
	_shell._right_panel.free()
	_surface.free()
	_expect("12 empty-front maps + 3 logistics maps + 30 distinct front routes", _cases.size() == 15 and _routes_checked == 30)
	if graphics and DirAccess.dir_exists_absolute(_output):
		var report := FileAccess.open(_output.path_join("report.json"), FileAccess.WRITE)
		_expect("write live QA report", report != null)
		if report != null:
			report.store_string(JSON.stringify({"seed": SEED, "renderer": RenderingServer.get_video_adapter_name(),
				"scenario": "postwar border fixture / live publications / coordinate picks / player_session_theme / CountryPanel",
				"cases": _cases, "routes": _routes_checked, "failures": _failures}, "  "))
			report.close()
	_finish()


func _campaign() -> void:
	var clock := WorldClock.new()
	clock.auto_start = false
	_surface.add_child(clock)
	clock.set_process(false)
	var host := _create_host()
	host.runtime_economy_auto_pod_active = true
	_surface.add_child(host)
	host.configure(_terrain, null, clock)
	var configured := host.configure_session({"kind": "new_game", "config": _background_config().to_dictionary()})
	_expect("new game configures", configured.get("ok", false))
	if configured.get("ok", false):
		await host.generate_world()
		var layers := host.military_map_layers as MilitaryMapLayers
		_expect("terrain and military layers installed", host.is_runtime_ready_for_ticks() and layers != null)
		if host.is_runtime_ready_for_ticks() and layers != null:
			await _inspect_days(host, clock, layers)
	_expect("world closes", (await host.close_world()).get("ok", false))


func _inspect_days(host: WorldRuntimeHost, clock: WorldClock, layers: MilitaryMapLayers) -> void:
	var scenario := Campaign.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		_expect("campaign ready", false)
		return
	var overlay := CanvasLayer.new()
	_surface.add_child(overlay)
	var ui_root := Control.new()
	ui_root.name = "UIRoot"
	ui_root.theme = SESSION_THEME
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(ui_root)
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panels := Control.new()
	panels.name = "PanelLayer"
	panels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(panels)
	panels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell._player_controller = scenario.player
	_shell._country_view_model.set_context(host.get_generator(), host.current_map())
	var panel := PANEL.instantiate() as CountryPanel
	panels.add_child(panel)
	_shell._country_panel = panel
	panel.set_player_controller(scenario.player)
	panel.set_country_view_model(_shell._country_view_model)
	var capital := host.current_map().cell_at(scenario._capital)
	var center := HexUtils.cube_to_world(capital.q, capital.r, host.hex_size)
	# The fixture explicitly admits one day at a time. At >=4x the map
	# presentation can lag the commit, making the picker reject its pixels.
	clock.set_speed(1.0)
	for day in range(1, 21):
		scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("D%d committed boundary" % day, false)
			return
		scenario.collect_day(day, MAX_SLICES_PER_DAY)
		if day not in [13, 18, 19, 20]:
			continue
		_expect("D%d vision matches the displayed map" % day, VisionSolver.displayed_fields_current(host.current_map()))
		var snap: Dictionary = scenario._military.country_snapshot(scenario._player)
		_expect("D%d two fronts" % day, snap.published_day == day and snap.fronts.size() == 2)
		if day == 13:
			layers.set_process(false)
			layers.configure(host.current_map(), host.world_data(), null, clock, host)
			for size in SIZES:
				for mode in ZOOMS.size():
					await _capture_map(layers, snap, center, size, mode)
		else:
			layers.set_layer_visibility(&"logistics", true)
			await _capture_map(layers, snap, center, SIZES[0], 1)


func _capture_map(layers: MilitaryMapLayers, snap: Dictionary, center: Vector2, size: Vector2i, mode: int) -> void:
	var zoom: float = ZOOMS[mode]
	var day: int = snap.published_day
	var tag := "D%d_%dx%d_lod%d" % [day, size.x, size.y, mode]
	_surface.size = size
	_surface.canvas_transform = Transform2D(0, Vector2.ONE * zoom, 0, Vector2(size) * 0.5 - center * zoom)
	_terrain.set_camera_zoom(zoom)
	_terrain.set_camera_view(Rect2(center - Vector2(size) * 0.5 / zoom, Vector2(size) / zoom), center, zoom)
	layers.token_layer.set_zoom_override_for_tests(zoom)
	layers.token_layer.set_lod_override_for_tests(mode)
	layers.poll_snapshot()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := _surface.get_texture().get_image()
	if image == null or image.get_size() != size:
		_expect(tag + " full-size readback", false)
		return
	_expect(tag + " save map", image.save_png(_output.path_join(tag + ".png")) == OK)
	if day != 13:
		_check_supply_pairs(tag, layers, snap)
	var seen := {}
	var kind := "front" if day == 13 else "supply_front"
	for item in layers.strategy_layer.labels:
		if item.flag or item.pick.kind != kind:
			continue
		var world: Vector2 = _surface.canvas_transform.affine_inverse() * item.rect.get_center()
		var hit := layers.pick_at_world(world)
		if hit != item.pick:
			_expect(tag + " label center hit", false)
			continue
		var sector := _shell._player_controller.military_front_sector(hit.edge)
		var front := int(sector.get("front_id", 0))
		var war := int(sector.get("war_id", 0))
		_expect(tag + " published sector", sector.get("published_day") == day
			and sector.get("published_revision") == snap.published_revision and not seen.has(front)
			and (item.title == "战线 #%d" % front or item.title.begins_with("战线 #%d　" % front)
				or item.title.begins_with("战线 #%d · " % front)))
		seen[front] = war
		if day == 13:
			var pin := Vector2i(item.rect.position.round())
			var paper := image.get_pixelv(pin + Vector2i(23, 16)).get_luminance()
			var left := image.get_pixelv(pin + Vector2i(12, 16)).get_luminance()
			var right := image.get_pixelv(pin + Vector2i(34, 16)).get_luminance()
			print(tag, " front=", front, " pin=", pin, " breach contrast=", paper - maxf(left, right))
			_expect(tag + " empty ramparts", item.uncovered and item.level == 2 and paper > maxf(left, right) + 0.3)
		else:
			_expect(tag + " outage until delivery", not item.uncovered and item.supply_badge == (0 if day == 20 else 2))
		await _inspect_route(tag, hit, war, front, snap)
	_expect(tag + " both conflict identities", seen.size() == 2)
	for row in snap.fronts:
		_expect(tag + " match war and staffing", seen.get(row.front_id) == row.war_id and row.assigned_corps == (0 if day == 13 else 1))
		if day != 13:
			_expect(tag + " actual ration flow", row.supply_flow.size() == 1)
			if row.supply_flow.size() == 1:
				var food: Dictionary = row.supply_flow[0]
				_expect(tag + " delivered quantity", food.daily_need > 0
					and food.fulfilled == (food.daily_need if day == 20 else 0)
					and (food.local_orders > 0) == (day == 19))
	_cases.append({"map": tag + ".png", "day": day, "revision": snap.published_revision, "zoom": zoom,
		"front_to_war": seen, "layouts_total": layers.strategy_layer.layouts,
		"font_measurements_total": layers.strategy_layer.text_measures})


func _inspect_route(tag: String, hit: Dictionary, war: int, front: int, snap: Dictionary) -> void:
	var panel := _shell._country_panel
	var workspace = panel._military_workspace
	var opened := Routes.open_military_dossier(_shell, hit.kind, hit.edge)
	_expect(tag + " dossier route", opened and workspace.visible and workspace.is_visible_in_tree()
		and panel.is_panel_open() and panel.current_section() == "military")
	if not opened:
		return
	# CountryPanel.show_section uses UIAnimation.crossfade. Observe its actual
	# completion rather than capturing a partially transparent first frame.
	await _panel_transition(panel)
	await process_frame
	await RenderingServer.frame_post_draw
	var heading: Label = workspace._war_cards[0].get_node("Box/Header/Title")
	_expect(tag + " session paper and heading", is_equal_approx(panel.modulate.a, 1.0)
		and panel.size.is_equal_approx(Vector2(_surface.size))
		and panel._dialog.get_theme_stylebox("panel") == SESSION_THEME.get_stylebox("panel", "PKCountryShell")
		and panel._page_surface.get_theme_stylebox("panel") == SESSION_THEME.get_stylebox("panel", "PKCountryPage")
		and heading.get_theme_color("font_color") == SESSION_THEME.get_color("font_color", "PKDossierHeading"))
	var page: Dictionary = workspace._vm.snapshot()
	_expect(tag + " same country publication", page.get("published_day") == snap.published_day
		and page.get("published_revision") == snap.published_revision and page.get("country") == snap.country)
	if hit.kind == "front":
		var command = workspace._front_command
		# live03: both destinations read “战线指挥”; only the quote differed.
		_check_target(tag + " front heading", workspace._viewport, command._heading)
		_expect(tag + " identity without quote", not command._front.visible
			and command._heading.text.begins_with("战线 #%d · " % front)
			and command._heading.tooltip_text == "战线 " + command._front.get_item_text(command._front.selected))
		_check_target(tag, workspace._viewport, command._orders)
		# The D13 cold open must expose the action as well as the header.
		_expect(tag + " deployment available", command._assign.is_visible_in_tree() and not command._assign.disabled)
		_check_target(tag + " deployment", workspace._viewport, command._assign)
		_expect(tag + " command destination", workspace._chapter == "war" and workspace._selected_war == war
			and command._id(command._front) == front and command.is_visible_in_tree())
	else:
		_check_target(tag, workspace._viewport, workspace._reserve._fronts)
		var detail: String = workspace._reserve._detail.text
		match snap.published_day:
			18: _expect(tag + " funding gap", "采购资金不足" in detail and not "运力不足" in detail)
			19: _expect(tag + " ordered, not delivered", "就地订单" in detail and not "采购资金不足" in detail)
			20: _expect(tag + " delivered", not "就地订单" in detail and not "采购资金不足" in detail)
		_expect(tag + " supply destination", workspace._chapter == "armies" and workspace._reserve._selected() == front
			and workspace._reserve.is_visible_in_tree())
	var image := _surface.get_texture().get_image()
	_expect(tag + " dossier image", image != null and image.get_size() == _surface.size
		and image.save_png(_output.path_join("%s_front%d.png" % [tag, front])) == OK)
	_routes_checked += 1
	panel.close_panel()
	await _panel_transition(panel)
	_expect(tag + " map exposed after closing dossier", not panel.visible)


func _panel_transition(panel: CountryPanel) -> void:
	if panel.has_meta("_ui_active_tween"):
		var transition: Tween = panel.get_meta("_ui_active_tween")
		await transition.finished


func _check_target(tag: String, scroll: ScrollContainer, target: Control) -> void:
	var bounds := target.get_global_rect()
	var clip := scroll.get_global_rect().intersection(Rect2(Vector2.ZERO, Vector2(_surface.size)))
	print(tag, " target=", bounds, " clip=", clip, " scroll_y=", scroll.scroll_vertical)
	_expect(tag + " focused control inside scroll view", target.is_visible_in_tree() and bounds.has_area()
		and clip.encloses(bounds))


# live03 D19: the nearest front was wrong for BOTH corps despite correct picks.
func _check_supply_pairs(tag: String, layers: MilitaryMapLayers, snap: Dictionary) -> void:
	var fronts := {}
	var groups := {}
	for item in layers.strategy_layer.labels:
		if item.pick.kind == "supply_front":
			var sector := _shell._player_controller.military_front_sector(item.pick.edge)
			fronts[sector.get("front_id", 0)] = item.rect.get_center()
		elif item.pick.kind == "supply_corps":
			groups[item.pick.id] = item
	_expect(tag + " two visible corps and fronts", groups.size() == 2 and fronts.size() == 2)
	for group in snap.corps:
		if not groups.has(group.id) or not fronts.has(group.front_id):
			_expect(tag + " missing published pair", false)
			continue
		var item: Dictionary = groups[group.id]
		var center: Vector2 = item.rect.get_center()
		var world := _surface.canvas_transform.affine_inverse() * center
		_expect(tag + " independent corps pick", layers.pick_at_world(world) == item.pick)
		for other in fronts:
			if other != group.front_id:
				_expect(tag + " nearest label matches published posting %d" % group.id,
					center.distance_squared_to(fronts[group.front_id]) < center.distance_squared_to(fronts[other]))
