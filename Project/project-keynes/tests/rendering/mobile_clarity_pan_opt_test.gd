extends SceneTree

## Verify mobile clarity cap, fog overscan pan reuse, and mobile Bloom disable.
const PlayerMapViewport := preload("res://scripts/rendering/player_map_viewport.gd")
const FogRenderTarget := preload("res://scripts/rendering/fog_render_target.gd")
const MapPostProcess := preload("res://scripts/rendering/map_post_process.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_mobile_resolution_cap()
	_check_mobile_bloom_disabled()
	await _check_fog_overscan_pan_reuse()
	print("mobile clarity pan opt: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_mobile_resolution_cap() -> void:
	# Desktop 2K remains uncapped; 4K is capped to equivalent 2K pixel budget.
	var desktop_2k := PlayerMapViewport.compute_target_pixels(
		Vector2(2560, 1440), Vector2.ONE, 100, false)
	_expect("desktop 2K 100% stays uncapped", desktop_2k == Vector2i(2560, 1440))
	var desktop_4k := PlayerMapViewport.compute_target_pixels(
		Vector2(3840, 2054), Vector2.ONE, 100, false)
	_expect("desktop 4K 100% caps to equivalent 2K budget",
		maxi(desktop_4k.x, desktop_4k.y) <= int(PlayerMapViewport.DESKTOP_MAX_LONG_EDGE_PX)
		and desktop_4k.x * desktop_4k.y <= int(PlayerMapViewport.DESKTOP_MAX_PIXELS) + 4096)

	# 1080p phone (2400x1080) capped to 1600x720 at 100%, 800x360 at 50%.
	var phone_100 := PlayerMapViewport.compute_target_pixels(
		Vector2(1200, 540), Vector2(2.0, 2.0), 100, true)
	_expect("mobile 2400x1080 100% caps long edge to 1600",
		phone_100 == Vector2i(1600, 720))
	var phone_50 := PlayerMapViewport.compute_target_pixels(
		Vector2(1200, 540), Vector2(2.0, 2.0), 50, true)
	_expect("mobile 2400x1080 50% scales down proportionally",
		phone_50 == Vector2i(800, 360))

	# 2K phone (3200x1440) capped to 1600x720 at 100%.
	var phone_2k := PlayerMapViewport.compute_target_pixels(
		Vector2(1600, 720), Vector2(2.0, 2.0), 100, true)
	_expect("mobile 3200x1440 100% caps long edge to 1600",
		phone_2k == Vector2i(1600, 720))

	# Portrait phone (900x2000) caps long edge to 1600.
	var portrait := PlayerMapViewport.compute_target_pixels(
		Vector2(450, 1000), Vector2(2.0, 2.0), 100, true)
	_expect("mobile portrait 900x2000 caps long edge to 1600",
		portrait == Vector2i(720, 1600))

	# Tablet (2048x1536) caps area <= 1600*900.
	var tablet := PlayerMapViewport.compute_target_pixels(
		Vector2(1024, 768), Vector2(2.0, 2.0), 100, true)
	_expect("mobile tablet 2048x1536 caps pixel area within budget",
		tablet.x * tablet.y <= int(PlayerMapViewport.MOBILE_MAX_PIXELS) + 4096
		and maxi(tablet.x, tablet.y) <= int(PlayerMapViewport.MOBILE_MAX_LONG_EDGE_PX))

	# Small mobile screen (1280x720) is not shrunk.
	var small := PlayerMapViewport.compute_target_pixels(
		Vector2(1280, 720), Vector2.ONE, 100, true)
	_expect("mobile 1280x720 stays untouched at 100%", small == Vector2i(1280, 720))


func _check_mobile_bloom_disabled() -> void:
	for quality in 3:
		_expect("mobile disables BackBufferCopy Bloom at tier %d" % quality,
			MapPostProcess.quality_for(quality, true, false) == 0
			and MapPostProcess.quality_for(quality, true, true) == 0)
	_expect("desktop high still enables wide Bloom",
		MapPostProcess.quality_for(2, false, false) == 2)
	_expect("pc-web high keeps standard Bloom",
		MapPostProcess.quality_for(2, false, true) == 1)


func _check_fog_overscan_pan_reuse() -> void:
	var host_vp := SubViewport.new()
	host_vp.disable_3d = true
	host_vp.size = Vector2i(800, 400)
	host_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(host_vp)

	var layer := Node2D.new()
	host_vp.add_child(layer)
	var mesh := MeshInstance2D.new()
	var target := FogRenderTarget.new()
	target.build(layer, mesh)
	var world := WorldData.new()
	world.fog_texture_revision = 1

	host_vp.canvas_transform = Transform2D(0.0, Vector2(1.0, 1.0), 0.0, Vector2(-100.0, -50.0))
	_expect("first fog draw is required", target.needs_draw(layer, 50, world))
	var anchored_canvas := target.viewport.canvas_transform
	var anchored_blit := target.blit.transform

	# Pan by 40px (< 12.5% of 800 = 100px): must reuse cached fog without redraw.
	host_vp.canvas_transform = Transform2D(0.0, Vector2(1.0, 1.0), 0.0, Vector2(-140.0, -70.0))
	_expect("small pan inside overscan skips fog redraw",
		not target.needs_draw(layer, 50, world))
	_expect("pan reuse keeps anchored buffer and blit transforms",
		target.viewport.canvas_transform == anchored_canvas
		and target.blit.transform == anchored_blit)

	# Verify screen rect is still enclosed by the anchored blit projection.
	var blit_to_screen := host_vp.canvas_transform * target.blit.transform
	var projected := blit_to_screen * Rect2(Vector2.ZERO, Vector2(target.viewport.size))
	_expect("reused overscan blit encloses visible viewport",
		projected.encloses(host_vp.get_visible_rect()))

	# Pan by 160px (> 100px overscan margin): must reanchor and redraw.
	host_vp.canvas_transform = Transform2D(0.0, Vector2(1.0, 1.0), 0.0, Vector2(-260.0, -50.0))
	_expect("large pan leaving overscan triggers fog redraw",
		target.needs_draw(layer, 50, world))
	_expect("reanchor updates buffer transform",
		target.viewport.canvas_transform != anchored_canvas)

	# Zoom change > 3% triggers redraw.
	host_vp.canvas_transform = Transform2D(0.0, Vector2(1.10, 1.10), 0.0, Vector2(-260.0, -50.0))
	_expect("zoom change > 3% triggers fog redraw",
		target.needs_draw(layer, 50, world))

	# Stationary frame within IDLE_REDRAW_INTERVAL skips redraw.
	target.elapsed = FogRenderTarget.IDLE_REDRAW_INTERVAL * 0.5
	_expect("stationary frame before idle interval skips redraw",
		not target.needs_draw(layer, 50, world))

	# Idle interval due triggers redraw.
	target.elapsed = FogRenderTarget.IDLE_REDRAW_INTERVAL + 0.005
	_expect("idle interval due triggers redraw",
		target.needs_draw(layer, 50, world))

	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	target.elapsed = 0.08
	_expect("mobile idle fog reuses the cached texture at 80 ms", not target.needs_draw(layer, 50, world))
	target.elapsed = 0.101
	_expect("mobile idle fog refreshes at 100 ms", target.needs_draw(layer, 50, world))

	# Vision revision bump triggers immediate redraw.
	world.fog_texture_revision = 2
	_expect("fog mask revision change triggers immediate redraw",
		target.needs_draw(layer, 50, world))

	Engine.remove_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META)
	target.drop(layer, mesh)
	host_vp.queue_free()
	await process_frame


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
		push_error(label)
