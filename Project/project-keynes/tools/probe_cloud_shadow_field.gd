extends SceneTree

## 云影场回归探针：在恒定天气下驱动零 RT 原生 CloudShadowField（NativeCloudShadowField），
## 统计三件事，并验证直射（cloud_shadow.gdshaderinc）与整屏合成（cloud_shadow_composite.gdshader）路径：
##
##   1. ==1.0 的 texel 比例 —— 云心"铁板"程度。
##   2. 东西 wrap 接缝与相邻列梯度 —— 周期连续性。
##   3. 原生平流步进耗时（30 步预热 + 120 步采样）。
##
## 必须用图形渲染跑（direct/composite shader 读回在 headless dummy 渲染器下全 0）：
##   godot --path Project/project-keynes --rendering-driver opengl3 \
##     --resolution 320x200 --script res://tools/probe_cloud_shadow_field.gd
##
## 环境变量（排查用）：PK_NO_WRAP / PK_TILE_REPEAT

const OUT_DIR := "res://tmp/cloud_tex_dump"
const MAP_W := 80
const MAP_H := 60
const HEX_SIZE := 22.0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	var world := WorldData.new()
	var no_wrap := OS.has_environment("PK_NO_WRAP")
	var period := 0.0 if no_wrap else HexUtils.wrap_period_x(MAP_W, HEX_SIZE)
	var bounds: Rect2 = DCSurfaceBaker.compute_world_bounds(MAP_W, MAP_H, HEX_SIZE)
	world.world_bounds = bounds
	world.wrap_period_x = period
	world.lut_dims = Vector2i(MAP_W, MAP_H)
	world.enum_atlas_tex = _flat_tex(32, 32, Color(0, 0, 0, 1))
	world.weather_lut_tex = _flat_tex(MAP_W, MAP_H, Color(0.0, 0.0, 0.92, 0.0))
	world.weather_lut_prev_tex = world.weather_lut_tex
	world.weather_lut_update_usec = 1234

	var map := MapData.new(MAP_W, MAP_H)
	for row in range(MAP_H):
		for col in range(MAP_W):
			var cube := HexUtils.offset_to_cube(col, row)
			map.set_cell(HexCell.new(cube.x, cube.y))
	map._build_indices()
	var cell_count := MAP_W * MAP_H
	map.wind_x_arr = PackedFloat32Array()
	map.wind_y_arr = PackedFloat32Array()
	map.wind_speed_arr = PackedFloat32Array()
	map.wind_x_arr.resize(cell_count)
	map.wind_y_arr.resize(cell_count)
	map.wind_speed_arr.resize(cell_count)
	map.wind_x_arr.fill(1.0)
	map.wind_y_arr.fill(0.0)
	map.wind_speed_arr.fill(4.0)

	var field := CloudShadowField.new()
	root.add_child(field)
	field.wind_lut_changed.connect(func(_a, _b, _c): pass)
	field.configure(bounds, world, map, null, period, 2, "", false, HEX_SIZE * 2.0)
	# 默认使用游戏的材质。只在比较不同平铺设置时注入临时值。
	if OS.has_environment("PK_TILE_REPEAT"):
		MaterialSyncHub.push_param(&"cloud_shadow_field", &"cloud_shadow_tile_repeat",
			float(OS.get_environment("PK_TILE_REPEAT")))
	if no_wrap:
		print("[probe] wrap disabled")
	for i in range(6):
		field.set_world_time(float(i) * 0.05)
		await process_frame
		await RenderingServer.frame_post_draw

	print("[probe] has_weather=%s native=%s field=%s steps=%d" % [
		field.has_weather_source(), field._native_configured,
		field.get_quality_resolution(), field.get_step_count()])
	var size := field.get_quality_resolution()
	print("[probe] period=%.2f bounds=%s field=%s" % [period, bounds, size])
	var image: Image = field.get_field_texture().get_image()
	if image == null:
		printerr("[probe] field image null")
		quit(2)
		return
	image.save_png(OUT_DIR + "/field_uniform_weather.png")
	_stats(image, "uniform")
	print("[probe] cpu_step_ms=%s" % _step_ms(field))
	var direct_ok := await _check_include(image)
	var composite_ok := await _check_composite(image)
	print("[probe] png -> %s/field_uniform_weather.png" % OUT_DIR)
	quit(0 if direct_ok and composite_ok else 1)


func _fold_col(w: int) -> int:
	return int(round(44.0 / (HexUtils.wrap_period_x(MAP_W, HEX_SIZE) + 88.0) * float(w)))


func _fold_col2(w: int) -> int:
	var period := HexUtils.wrap_period_x(MAP_W, HEX_SIZE)
	return int(round((44.0 + period) / (period + 88.0) * float(w)))


## cloud_shadow.gdshaderinc 的 PK_CLOUD_SHADOW_DIRECT 分支只有桌面高档的
## world_map/水面程序会编；这里单独编一次，防止软膝改动只在一半程序里生效。
func _check_include(field_image: Image) -> bool:
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
#define PK_CLOUD_SHADOW_DIRECT
#include "res://shaders/include/cloud_shadow.gdshaderinc"
void fragment() {
	COLOR = vec4(vec3(cloud_shadow_direct_visibility(UV, 1.0)), 1.0);
}
"""
	var viewport := SubViewport.new()
	viewport.size = Vector2i(8, 8)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rect := ColorRect.new()
	rect.size = Vector2(8, 8)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("cloud_shadow_tex", ImageTexture.create_from_image(field_image))
	material.set_shader_parameter("cloud_shadow_field_bound", true)
	material.set_shader_parameter("cloud_shadow_strength", 1.0)
	rect.material = material
	viewport.add_child(rect)
	return await _check_strength_response(viewport, material, "direct")



## 原生零 RT 云影场单步耗时：预热 30 步再采 120 步，取平均/p95/最大（ms）。
func _step_ms(field: CloudShadowField) -> String:
	var t := field._world_time
	for i in range(30):
		t += 0.016
		field.set_world_time(t)
		field._step_field_now(0.016, 0.016)
	var samples := PackedFloat32Array()
	for i in range(120):
		t += 0.016
		field.set_world_time(t)
		var t0 := Time.get_ticks_usec()
		field._step_field_now(0.016, 0.016)
		samples.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	samples.sort()
	var total := 0.0
	for v in samples:
		total += v
	return "avg=%.4f p95=%.4f max=%.4f" % [
		total / float(samples.size()), samples[int(samples.size() * 0.95)], samples[samples.size() - 1]]


func _check_composite(field_image: Image) -> bool:
	var shader := ResourceLoader.load(CloudShadowField.COMPOSITE_SHADER_PATH,
		"Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if shader == null:
		print("[probe] composite shader load FAILED")
		return false
	var viewport := SubViewport.new()
	viewport.size = Vector2i(16, 16)
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var background := ColorRect.new()
	background.color = Color.WHITE
	background.size = Vector2(16, 16)
	viewport.add_child(background)
	var rect := ColorRect.new()
	rect.color = Color.WHITE
	rect.size = Vector2(16, 16)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("cloud_shadow_tex", ImageTexture.create_from_image(field_image))
	material.set_shader_parameter("cloud_shadow_strength", 1.0)
	rect.material = material
	viewport.add_child(rect)
	return await _check_strength_response(viewport, material, "composite")


func _check_strength_response(viewport: SubViewport, material: ShaderMaterial, label: String) -> bool:
	var center := viewport.size / 2
	for i in range(3):
		await process_frame
		await RenderingServer.frame_post_draw
	var shaded := viewport.get_texture().get_image().get_pixelv(center).r
	material.set_shader_parameter("cloud_shadow_strength", 0.0)
	await process_frame
	await RenderingServer.frame_post_draw
	var unshaded := viewport.get_texture().get_image().get_pixelv(center).r
	viewport.queue_free()
	var ok := unshaded >= 0.99 and shaded < unshaded - 0.02
	print("[probe] %s strength 0 -> 1: %.4f -> %.4f (%s)" % [
		label, unshaded, shaded, "PASS" if ok else "FAIL"])
	return ok


func _flat_tex(w: int, h: int, color: Color) -> ImageTexture:
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func _stats(image: Image, tag: String) -> void:
	var w := image.get_width()
	var h := image.get_height()
	var data := image.get_data()
	var stride := maxi(data.size() / maxi(w * h, 1), 1)
	var counts := PackedInt32Array()
	counts.resize(16)
	var sum := 0.0
	var max_col_step := 0.0
	var max_row_step := 0.0
	var col_step_sum := 0.0
	var row_step_sum := 0.0
	for y in range(h):
		for x in range(w):
			var v := float(data[(y * w + x) * stride]) / 255.0
			sum += v
			counts[mini(int(v * 16.0), 15)] += 1
			if x + 1 < w:
				var dx := absf(float(data[(y * w + x + 1) * stride]) / 255.0 - v)
				col_step_sum += dx
				max_col_step = maxf(max_col_step, dx)
			if y + 1 < h:
				var dy := absf(float(data[((y + 1) * w + x) * stride]) / 255.0 - v)
				row_step_sum += dy
				max_row_step = maxf(max_row_step, dy)
	var n := float(w * h)
	var sat_hi := 0
	var sat_lo := 0
	var mid := 0
	for i in range(16):
		if i >= 15:
			sat_hi += counts[i]
		elif i == 0:
			sat_lo += counts[i]
		else:
			mid += counts[i]
	print("[probe] %s mean=%.4f  ==1.0:%.2f%%  ==0.0:%.2f%%  middle:%.2f%%" % [
		tag, sum / n, 100.0 * float(sat_hi) / n, 100.0 * float(sat_lo) / n,
		100.0 * float(mid) / n])
	print("[probe] %s hist16=%s" % [tag, counts])
	print("[probe] %s |dx|avg=%.4f max=%.4f |dy|avg=%.4f max=%.4f" % [
		tag, col_step_sum / (float(w - 1) * float(h)), max_col_step,
		row_step_sum / (float(h - 1) * float(w)), max_row_step])
	# 东西 wrap 接缝：最后一列与第一列的内容应当是相邻采样
	var wrap_dx := 0.0
	var wrap_dy := 0.0
	for y in range(h):
		wrap_dx += absf(float(data[(y * w + 0) * stride]) - float(data[(y * w + w - 1) * stride])) / 255.0
	for x in range(w):
		wrap_dy += absf(float(data[((h - 1) * w + x) * stride]) - float(data[(0 * w + x) * stride])) / 255.0
	print("[probe] %s wrap_dx=%.4f wrap_dy=%.4f" % [
		tag, wrap_dx / float(h), wrap_dy / float(w)])
