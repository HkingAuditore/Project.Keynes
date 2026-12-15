extends SceneTree

## Windowed Mobile renderer, e.g. --rendering-method mobile --rendering-driver vulkan.
## Exercise the real startup path with asymmetric cutouts and a delayed first draw.
const Diagnostics = preload("res://scripts/diagnostics/session_diagnostics.gd")
const WebAutotest = preload("res://scripts/game/web_autotest.gd")
const LIGHTING_TEXTURES := [
	"visual_horizon_tiles", "visual_horizon_dir0_tiles", "visual_horizon_dir1_tiles",
	"visual_gi_sky_tiles", "visual_gi_occluder_tiles", "bounce_lut", "world_lighting_tex",
]

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "mobile" \
			or RenderingServer.get_rendering_device() == null:
		push_error("A window and the Mobile renderer are required to test map draw submission.")
		quit(1)
		return
	DCFeatureFlags._mobile_tier_sim = 1
	Diagnostics.begin_session("user://mobile_map_first_draw_test.json")
	var settings := root.get_node("GameSettings")
	var applied: Dictionary = settings.update({
		"window_mode": "windowed", "resolution_width": 900, "resolution_height": 2000,
		"ui_scale_percent": 100, "ui_layout_mode": "fill", "ui_layout_scale": 100,
		"render_quality": "low", "graphics_custom": true, "map_render_scale": 100,
		"fog_render_scale": 50, "water_detail": 0, "vegetation_detail": 0, "weather_detail": 0,
		"cloud_shadow": false, "frame_rate_limit": 30, "autosave_enabled": false, "reduce_motion": false,
	}, false)
	_check(applied.ok, "test settings apply without saving")
	settings.ui_scaling().set_qa_override({
		"profile": "mobile", "orientation": "portrait", "layout": "fill", "dpi": 560,
		"safe_area": Rect2i(0, 55, 900, 1914),
	})
	var config := WebAutotest.build_config({"seed": 20260718, "width": 60, "height": 40})
	config.country.foreign_count = 3
	var flow := root.get_node("GameFlow")
	var start: Dictionary = flow.begin_new_game(config)
	_check(start.ok, "new game starts")
	while current_scene == null and flow._transition_active:
		await process_frame
	var game := current_scene as PlayerGame
	if game == null:
		quit(1)
		return
	game._world_clock.pause(true)
	game._renderer._land_base_cache.enabled = false
	var view := game.get_node("MapViewport")
	view.set_render_scale(65)
	var host := game._runtime_host
	while not host.is_runtime_ready_for_ticks() and host.last_world_generation_error.is_empty():
		await process_frame
	_check(host.is_runtime_ready_for_ticks(), "new game publishes the map")
	if host.is_runtime_ready_for_ticks():
		await _check_first_draw(game)
		_check_lighting(game._renderer, false)
		for quality in ["medium", "high", "low"]:
			# Keep the same resolution and frame cap while changing only the graphics tier.
			var changed: Dictionary = settings.update({"render_quality": quality, "graphics_custom": true}, false)
			_check(changed.ok, "%s quality is applied" % quality)
			await RenderingServer.frame_post_draw
			_check_lighting(game._renderer, quality != "low")
			_check(_badge_drawable(game.get_node("%EraIndicator")), "%s quality retains the HUD badge" % quality)
		await _check_badge_reload(game)
		await _check_label_updates(game)
	var closed := await host.close_world()
	_check(closed.ok, "session closes")
	game.queue_free()
	await process_frame
	UITokens.release_cached_fonts()
	print("[mobile-first-draw] failures=", _failures)
	quit(int(_failures > 0))


func _check_first_draw(game: PlayerGame) -> void:
	var view := game.get_node("MapViewport")
	var labels := game.get_node("SettlementLabelViewport") as SubViewport
	var world := view.get_node("WorldRoot")
	var hud := game.get_node("UI/UIRoot") as Control
	var loading := hud.get_node("ModalLayer/WorldLoadingOverlay") as WorldLoadingOverlay
	var badge := game.get_node("%EraIndicator") as EraIndicator
	_check(hud.size.y < loading.get_viewport_rect().size.y, "fixture has a safe-area inset")
	_check(loading._percent_label.text == "98%" and loading.modulate.a == 1.0, "observe opaque 98% handoff")
	_check(world.covered_by_ui(), "loading backdrop covers the entire window")
	_check(hud.get_global_rect().encloses(loading._card.get_global_rect()), "loading card stays inside the safe area")
	_check(view.draw_count == 0, "no map draw during opaque handoff")
	view.draw_enabled = false
	await RenderingServer.frame_pre_draw
	_check(labels.render_target_update_mode == SubViewport.UPDATE_DISABLED, "labels skip the hidden map")
	_check(badge.icon_origin().texture != null and badge.get_node("Badge/Shadow").texture != null,
		"the HUD receives both badge textures while loading")
	_check(badge.is_visible_in_tree() and not _badge_drawable(badge), "opaque 98% culls the two badge materials")
	for frame in range(60):
		await RenderingServer.frame_pre_draw
		_check(_badge_drawable(badge) == (not world.covered_by_ui()), "badge follows the first translucent draw")
		if not loading.visible:
			break
	_check(not loading.visible and not world.covered_by_ui(), "loading finishes without waiting for a map draw")
	_check(Diagnostics.current_session().state == Diagnostics.STATE_CREATING_MAP,
		"a delayed draw cannot be reported as a successful first frame")
	view.draw_enabled = true
	await RenderingServer.frame_pre_draw
	_check(Diagnostics.current_session().stage == "first_map_draw", "first draw attempt is recorded before submission")
	_check(labels.render_target_update_mode == SubViewport.UPDATE_ONCE, "labels resume with the map")
	await RenderingServer.frame_post_draw
	_check(view.draw_count == 1 and game._camera.drawn_frame.valid, "the first submitted map frame was presented")
	_check(Diagnostics.current_session().stage == "first_frame_ok", "first post-draw marks the session running")


func _badge_drawable(badge: EraIndicator) -> bool:
	return badge.is_visible_in_tree() and (badge.visibility_layer & root.canvas_cull_mask) != 0


func _check_badge_reload(game: PlayerGame) -> void:
	var ui := game._ui_manager
	var loading := ui._loading_overlay
	var badge := ui._era_indicator
	var initial_layer := badge.visibility_layer
	badge.visibility_layer = 5
	ui.show_loading("正在重试")
	ui._queue_era_indicator_refresh()
	await create_timer(0.12).timeout
	await RenderingServer.frame_pre_draw
	_check(not ui._era_refresh_queued and not _badge_drawable(badge), "queued refresh respects the opaque cover")
	loading.modulate.a = 0.8
	await RenderingServer.frame_pre_draw
	_check(_badge_drawable(badge) and badge.visibility_layer == 5, "partial opacity restores the previous mask")
	loading.modulate.a = 1.0
	loading.offset_left += 12.0
	await RenderingServer.frame_pre_draw
	_check(_badge_drawable(badge), "an uncovered strip keeps the badge drawable")
	loading.offset_left -= 12.0
	ui.show_loading("正在重试")
	await RenderingServer.frame_pre_draw
	_check(not _badge_drawable(badge), "repeated loading restores culling")
	badge.hide()
	loading.hide()
	await RenderingServer.frame_pre_draw
	_check(not badge.visible and badge.visibility_layer == 5, "closing the cover preserves independent HUD visibility")
	badge.visibility_layer = initial_layer
	badge.show()
	var hit := badge.get_node("Hit") as Button
	hit.grab_focus()
	_check(hit.has_focus() and _badge_drawable(badge), "badge focus works after a retry")
	hit.release_focus()


func _check_label_updates(game: PlayerGame) -> void:
	var view := game.get_node("MapViewport") as SubViewport
	var labels := game.get_node("SettlementLabelViewport") as SubViewport
	var layer := game._runtime_host.settlement_label_layer()
	var camera := game._camera
	game._world_clock.pause(true)
	for frame in range(15):
		await RenderingServer.frame_post_draw
	for frame in range(3):
		await RenderingServer.frame_pre_draw
		_check(labels.render_target_update_mode == SubViewport.UPDATE_DISABLED, "stationary labels reuse the last texture")
	var original := view.canvas_transform
	var zoom := camera._maximum_zoom() if camera.zoom.x < camera._maximum_zoom() else camera._minimum_zoom()
	camera.restore_view_state(camera.position + Vector2(36, 0), zoom)
	await RenderingServer.frame_pre_draw
	_check(labels.render_target_update_mode == SubViewport.UPDATE_ONCE and labels.canvas_transform != original \
		and labels.canvas_transform == view.canvas_transform, "moving and zooming refresh labels on the same frame")
	layer.mark_visibility_dirty()
	await RenderingServer.frame_pre_draw
	_check(labels.render_target_update_mode == SubViewport.UPDATE_ONCE, "vision updates refresh stationary labels")
	var target := layer._slot_cell[0] if not layer._slot_cell.is_empty() else -1
	_check(layer._settlements.has(target), "fixture has a visible named settlement")
	if not layer._settlements.has(target):
		return
	layer.set_fog_enabled(false)
	for cell in [target, -1]:
		# Observe the regular label before Godot advances its tween, even on a slow frame.
		var slot_fades: Array[Tween] = []
		layer.presentation_changed.connect(func() -> void:
			slot_fades.assign(layer._slot_tweens.values()), CONNECT_ONE_SHOT)
		layer.set_hover_cell(cell)
		_check(layer._hover_tween != null and layer._hover_tween.is_valid(), "hover starts a fade")
		await RenderingServer.frame_pre_draw
		_check(labels.render_target_update_mode == SubViewport.UPDATE_ONCE, "hover updates immediately")
		_check(not slot_fades.is_empty(), "the regular label also fades when hover changes")
		# The regular label can outlast the hover fade. The hover reference is cleared
		# only after the final rise offset has been applied in the next process frame.
		for frame in range(60):
			if layer._hover_tween == null and layer._slot_tweens.is_empty():
				break
			await RenderingServer.frame_pre_draw
			_check(labels.render_target_update_mode == SubViewport.UPDATE_ONCE, "active label fades refresh their texture")
		_check(layer._hover_tween == null and layer._slot_tweens.is_empty(), "label fades finish within the frame budget")
		_check(layer._hover_label.visible == (cell >= 0), "hover fade reaches its final visibility")
		_check(layer._slot_cell.has(target) == (cell < 0), "regular label yields to hover and returns on exit")
		await RenderingServer.frame_pre_draw
		_check(labels.render_target_update_mode == SubViewport.UPDATE_DISABLED, "first idle frame skips the label draw")


func _check_lighting(renderer: HexRenderer, lighting: bool) -> void:
	# The retired water node is hidden and queued for deletion during a tier change.
	for quad: MeshInstance2D in [renderer._world_quad, renderer._water_quad]:
		_check(quad != null and quad.is_visible_in_tree(), "both active map passes are visible")
		if quad == null:
			continue
		var material := quad.material as ShaderMaterial
		var textures: Array[String] = []
		for uniform in material.shader.get_shader_uniform_list():
			if uniform.type == TYPE_OBJECT:
				textures.append(uniform.name)
		_check("visual_map_index_tiles" in textures and "visual_warp_tiles" in textures,
			"%s retains tiled map inputs" % quad.name)
		for name in LIGHTING_TEXTURES:
			_check((name in textures) == lighting, "%s %s enabled=%s" % [quad.name, name, lighting])
		print("[mobile-first-draw] quad=", quad.name, " lighting=", lighting, " textures=", textures.size())


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("[mobile-first-draw] " + message)
