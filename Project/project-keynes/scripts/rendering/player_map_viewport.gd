extends SubViewport

## WorldRoot is rendered here. The single player camera and input stay on the
## window. Its CanvasLayer composites the last texture under the native-size UI.
const DrawnFrame := preload("res://scripts/rendering/map_drawn_frame.gd")
const MapPostProcess := preload("res://scripts/rendering/map_post_process.gd")
const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
signal map_view_drawn(day: int)

@export var bloom_strength := MapPostProcess.DEFAULT_STRENGTH
@export var bloom_threshold := MapPostProcess.DEFAULT_THRESHOLDS.x
@export var bloom_full_threshold := MapPostProcess.DEFAULT_THRESHOLDS.y
@export var bloom_radius_scale := MapPostProcess.DEFAULT_RADIUS_SCALE

## 移动端物理分辨率封顶：避免 1080p+/2K/3K 手机在 75%~100% 清晰度下硬跑 260万~460万像素，
## 把移动端 100% 清晰度控制在等效 1600×900（长边 ≤ 1600px，面积 ≤ 1.44M px）以内。
const MOBILE_MAX_LONG_EDGE_PX := 1600.0
const MOBILE_MAX_PIXELS := 1600.0 * 900.0
## 桌面端超 2K/4K 物理分辨率封顶：2K（2560×1440）及以下保持 100% 原生无损；
## 4K 等超高分屏把地图视口封顶至等效 2K（长边 ≤ 2560px，面积 ≤ 3.69M px），
## 避免 28 个地图叠加层在 789 万像素下吃满 GPU，而主窗口 UI 与标签仍保持 100% 原生 4K。
const DESKTOP_MAX_LONG_EDGE_PX := 2560.0
const DESKTOP_MAX_PIXELS := 2560.0 * 1440.0

var draw_enabled := true
var draw_count := 0
var _frame := DrawnFrame.new()
var _source: Viewport
var _output: TextureRect
var _map: MapData
var _camera: MapCamera
var _drawing := false
var _probe_base: Node2D
var _bloom := MapPostProcess.new()
var _bloom_quality := 0
var _render_scale_percent := 100
var _mobile_scaling := false
@onready var _world_root = $WorldRoot


func _enter_tree() -> void:
	# Set the transform and visibility before nested terrain and fog prepare their draws.
	if DisplayServer.get_name() == "headless":
		return
	_source = get_parent().get_viewport()
	RenderingServer.frame_pre_draw.connect(_prepare_draw)
	RenderingServer.frame_post_draw.connect(_finish_draw)


func configure(output: TextureRect, camera: MapCamera) -> void:
	_output = output
	_camera = camera
	# Apply camera motion, then copy its transform before world layers cull.
	camera.process_priority = -2
	process_priority = -1
	output.hide()
	if _source != null:
		output.texture = get_texture()


func set_bloom_quality(quality: int, mobile: bool, web: bool) -> void:
	_bloom_quality = MapPostProcess.quality_for(quality, mobile, web)
	if _bloom_quality == 0:
		_bloom.stop()


func apply_render_scale(renderer: HexRenderer, percent: int, mobile: bool, msaa: Viewport.MSAA) -> void:
	# 移动端整张地图共用同一分辨率，避免多嵌套一层 TerrainViewport 和全屏拷贝。
	# 桌面只缩放地形，两个路径都让主窗口 UI 保持原生分辨率。
	var mobile_changed := _mobile_scaling != mobile
	_mobile_scaling = mobile
	set_render_scale(percent if mobile else 100)
	if mobile_changed and _source != null:
		_sync_view_geometry(_source.get_visible_rect().size)
	renderer.set_terrain_render_scale(100 if mobile else percent, msaa)


static func compute_target_pixels(view_size: Vector2, stretch_scale: Vector2,
		render_scale_percent: int, mobile: bool) -> Vector2i:
	var physical := view_size * stretch_scale.abs()
	var max_long_edge := MOBILE_MAX_LONG_EDGE_PX if mobile else DESKTOP_MAX_LONG_EDGE_PX
	var max_pixels := MOBILE_MAX_PIXELS if mobile else DESKTOP_MAX_PIXELS
	var cap_scale := 1.0
	var max_edge := maxf(physical.x, physical.y)
	if max_edge > max_long_edge:
		cap_scale = minf(cap_scale, max_long_edge / max_edge)
	var area := physical.x * physical.y
	if area > max_pixels:
		cap_scale = minf(cap_scale, sqrt(max_pixels / area))
	physical *= cap_scale
	var scale_ratio := float(clampi(render_scale_percent, 50, 100)) / 100.0
	return Vector2i((physical * scale_ratio).round()).max(Vector2i(2, 2))


func set_render_scale(percent: int) -> void:
	var clamped := clampi(percent, 50, 100)
	if clamped == _render_scale_percent:
		return
	_render_scale_percent = clamped
	if _source != null:
		_sync_view_geometry(_source.get_visible_rect().size)


func bind_map(map: MapData, initial_day: int) -> void:
	reset()
	if DisplayServer.get_name() == "headless":
		return
	_map = map
	if SessionDiagnosticsScript.render_mode in [1, 2, 3]:
		# 只让选中的地表穿过地图视口。根窗口的 HUD 和合成仍走正式路径。
		canvas_cull_mask = SessionDiagnosticsScript.TERRAIN_LAYER
		_world_root.visibility_layer |= canvas_cull_mask
		_world_root.get_node("HexRenderer").visibility_layer |= canvas_cull_mask
		if SessionDiagnosticsScript.render_mode <= 2:
			_probe_base = Node2D.new()
			_probe_base.visibility_layer = canvas_cull_mask
			_probe_base.z_index = -1
			_probe_base.draw.connect(_draw_probe_base)
			_world_root.add_child(_probe_base)
	_frame.attach(map)
	_camera.drawn_frame = _frame
	_frame.received_day = initial_day
	_frame.staged_day = initial_day
	_frame.stage_vision(map.vision_revision, map.visible_arr, map.explored_arr)


func _draw_probe_base() -> void:
	var radius: float = _world_root.get_node("HexRenderer").hex_size
	var period := HexUtils.wrap_period_x(_map.width, radius)
	var sea := Color("#37638a")
	var height := (_map.height * 1.5 + 2.0) * radius
	_probe_base.draw_rect(Rect2(-period * 1.5, -radius, period * 4.0, height), sea)
	if SessionDiagnosticsScript.render_mode != 1:
		return
	var points := PackedVector2Array()
	points.resize(6)
	for index in _map.cell_count():
		var cell := _map.cell_at(index)
		var center := HexUtils.cube_to_world(cell.q, cell.r, radius)
		var water := index < _map.is_water_arr.size() and _map.is_water_arr[index] != 0
		var color := Color("#46779d") if water else Color("#8ba366")
		for offset in [-period, 0.0, period]:
			var origin := center + Vector2(offset, 0.0)
			for corner in 6:
				points[corner] = origin + Vector2.UP.rotated(corner * TAU / 6.0) * radius * 0.98
			_probe_base.draw_colored_polygon(points, color)


func receive_day(day: int) -> void:
	if _map != null:
		_frame.received_day = day

func stage_map(day: int) -> void:
	if _map != null:
		if day >= 0:
			_frame.staged_day = day
		_frame.stage_vision(_map.vision_revision, _map.visible_arr, _map.explored_arr)

func _process(_delta: float) -> void:
	if _source != null and _map != null and draw_enabled:
		_camera.force_update_scroll()
		_sync_view_geometry(_source.get_visible_rect().size)

func _sync_view_geometry(view_size: Vector2) -> void:
	if view_size.x <= 0 or view_size.y <= 0:
		return
	canvas_transform = _source.canvas_transform
	var pixels := compute_target_pixels(
		view_size, _source.get_stretch_transform().get_scale(), _render_scale_percent, _mobile_scaling)
	if size != pixels:
		size = pixels
	var logical := Vector2i(view_size.round())
	if size_2d_override != logical:
		size_2d_override = logical

func reset() -> void:
	if is_instance_valid(_probe_base):
		_probe_base.hide()
		_probe_base.queue_free()
		_probe_base = null
	if _map != null:
		_frame.detach(_map)
		_map = null
	if is_instance_valid(_camera):
		_camera.drawn_frame = null
	_frame = DrawnFrame.new()
	_drawing = false
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_bloom.stop()
	if is_instance_valid(_output):
		_output.hide()


func _prepare_draw() -> void:
	_drawing = false
	if not is_instance_valid(_output):
		return
	var uncovered: bool = not _world_root.update_draw_coverage()
	_output.visible = uncovered and _frame.valid
	_world_root.visible = _map != null and uncovered and draw_enabled
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	if not _world_root.visible or not DisplayServer.window_can_draw(get_window().get_window_id()):
		_bloom.stop()
		return
	var view_size := _source.get_visible_rect().size
	if view_size.x <= 0 or view_size.y <= 0:
		_bloom.stop()
		return
	_sync_view_geometry(view_size)
	msaa_2d = _source.msaa_2d
	use_hdr_2d = _source.use_hdr_2d
	canvas_item_default_texture_filter = _source.canvas_item_default_texture_filter
	canvas_item_default_texture_repeat = _source.canvas_item_default_texture_repeat
	render_target_update_mode = SubViewport.UPDATE_ONCE
	if _bloom_quality > 0 and bloom_strength > 0.0 and not use_hdr_2d:
		_bloom.set_parameters(bloom_strength, Vector2(bloom_threshold, bloom_full_threshold), bloom_radius_scale)
		_bloom.prepare(self, _bloom_quality)
	else:
		_bloom.stop()
	# The root samples this update in the same render pass, including on the first frame.
	_output.show()
	if not _frame.valid:
		_record_first_map_draw()
	_frame.submit(canvas_transform, view_size)
	_drawing = true


func _record_first_map_draw() -> void:
	var detail := {"size": str(size), "render_scale": _render_scale_percent}
	if OS.has_feature("render_probe"):
		var renderer := _world_root.get_node("HexRenderer") as HexRenderer
		detail["render_probe"] = SessionDiagnosticsScript.render_mode
		detail["split"] = renderer._split_active()
		detail["water_quad"] = is_instance_valid(renderer._water_quad)
		detail["fog"] = renderer.is_fog_of_war_enabled()
		print("[render-probe] first_map_draw ", detail)
	var device := RenderingServer.get_rendering_device()
	if device != null:
		detail["textures_per_stage"] = device.limit_get(RenderingDevice.LIMIT_MAX_TEXTURES_PER_SHADER_STAGE)
		detail["samplers_per_stage"] = device.limit_get(RenderingDevice.LIMIT_MAX_SAMPLERS_PER_SHADER_STAGE)
	SessionDiagnosticsScript.record_breadcrumb("first_map_draw", detail)


func _finish_draw() -> void:
	if not _drawing:
		return
	_drawing = false
	if not DisplayServer.window_can_draw(get_window().get_window_id()):
		return
	draw_count += 1
	var first_draw := not _frame.valid
	if _frame.present():
		if first_draw:
			if OS.has_feature("render_probe"):
				print("[render-probe] first_frame_ok mode=", SessionDiagnosticsScript.render_mode)
			SessionDiagnosticsScript.mark_running("first_frame_ok")
		map_view_drawn.emit(_frame.day)


func _exit_tree() -> void:
	if _source != null:
		RenderingServer.frame_pre_draw.disconnect(_prepare_draw)
		RenderingServer.frame_post_draw.disconnect(_finish_draw)
	reset()
