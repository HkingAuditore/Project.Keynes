extends SceneTree

## Verifies Option A ocean-current smoothing:
##   1. C++ `smooth_flow_tex` & GDScript fallback produce low-res, hex-continuous,
##      cylindrically-wrapped RG8 flowmaps with 128 == exact 0.0 and coastal extrapolation.
##   2. Invalid inputs to `smooth_flow_tex` are cleanly refused (fallback=true).
##   3. Authoritative hex current columns remain strictly unmodified.
##   4. On a real GPU driver, `water_flow_surface_ex` has no discontinuity across
##      the old `WATER_FLOW_ZERO = 0.006` edge or zero-crossing reversal, and
##      decoupled `refract_n_xy` removes discrete wave-mark spikes from refraction.

const FlowBaker = preload("res://scripts/rendering/bakers/ocean_flow_texture_baker.gd")
const PhysicalSolveBaker = preload("res://scripts/rendering/bakers/physical_solve_baker.gd")
const Table = preload("res://scripts/rendering/render_data_table.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_flowmap_baker_and_gates()
	var can_read_pixels := DisplayServer.get_name() != "headless"
	if can_read_pixels:
		await _check_shader_continuity_gpu()
	else:
		print("[ocean_current_flow_smooth_test] headless: GPU pixel continuity check skipped")
	print("ocean current flow smooth: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_flowmap_baker_and_gates() -> void:
	var map_w := 16
	var map_h := 12
	var hex_size := 22.0
	var map := MapData.new(map_w, map_h)
	for row in range(map_h):
		for col in range(map_w):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new()
			cell.q = cube.x
			cell.r = cube.y
			cell.s = cube.z
			# Layout:
			#   col 0..3 & 12..15 : strong eastward current across the wrap seam
			#   col 4..7          : strong northward current (90-deg turn)
			#   col 8..10         : strong westward current (opposing shear)
			#   col 11            : land coast (col 10 is ocean right next to coast)
			#   row 9..11, col 11 : land with an inland lake at (col 11, row 6)
			if col == 11:
				if row == 6:
					cell.terrain = TerrainType.TERRAIN.LAKE
				else:
					cell.terrain = TerrainType.TERRAIN.PLAIN
				cell.ocean_current = Vector2.ZERO
			elif col <= 3 or col >= 12:
				cell.terrain = TerrainType.TERRAIN.OCEAN
				cell.ocean_current = Vector2(0.60, 0.0)
			elif col <= 7:
				cell.terrain = TerrainType.TERRAIN.OCEAN
				cell.ocean_current = Vector2(0.0, -0.60)
			else:
				cell.terrain = TerrainType.TERRAIN.OCEAN
				cell.ocean_current = Vector2(-0.55, 0.0)
			map.set_cell(cell)
	map.rebuild_soa_from_cells()

	var orig_x := map.ocean_current_x_arr.duplicate()
	var orig_y := map.ocean_current_y_arr.duplicate()

	var world := WorldData.new()
	world.world_bounds = MapBaker.compute_world_bounds(map_w, map_h, hex_size)
	world.wrap_period_x = HexUtils.wrap_period_x(map_w, hex_size)
	world.derived_size = Vector2i(512, 384)
	world.hm_size = world.derived_size

	var baker := MapBaker.new()
	baker._last_bake_map = map
	var ext := NativeWorld.create()
	_expect(ext != null and ext.bind_map_data(map), "native world binds smooth-flow test map")
	if ext == null:
		return
	baker.set_world_ext(ext)

	# 1) Gate refusal checks (must refuse malformed inputs with fallback=true).
	var o2i: PackedInt32Array = FlowBaker.build_offset_to_index(map)
	var flow_size: Vector2i = FlowBaker.resolve_flow_size(world.derived_size)
	_expect(flow_size == Vector2i(128, 96), "derived 512x384 resolves to 128x96 smooth flowmap (got %s)" % str(flow_size))

	var bad_missing: Dictionary = ext.run_ocean_field_rasterize({"mode": "smooth_flow_tex"})
	_expect(bool(bad_missing.get("fallback", false)), "smooth_flow_tex refuses missing required knobs")

	var bad_dims: Dictionary = PhysicalSolveBaker.run_ocean_flow_tex_smooth_native(
		baker, map, world, hex_size, Vector2i(0, 96), o2i)
	_expect(bool(bad_dims.get("fallback", false)), "smooth_flow_tex refuses zero width")

	var bad_huge: Dictionary = ext.run_ocean_field_rasterize({
		"mode": "smooth_flow_tex",
		"n_cells": map.cell_count(),
		"map_w": map_w, "map_h": map_h, "hex_size": hex_size,
		"world_origin_x": world.world_bounds.position.x,
		"world_origin_y": world.world_bounds.position.y,
		"world_size_x": world.world_bounds.size.x,
		"world_size_y": world.world_bounds.size.y,
		"flow_w": 8192, "flow_h": 96,
		"neighbor_indices": map.neighbor_indices_packed(),
		"offset_to_index": o2i,
	})
	_expect(bool(bad_huge.get("fallback", false)), "smooth_flow_tex refuses oversized dimensions")

	var bad_o2i: Dictionary = PhysicalSolveBaker.run_ocean_flow_tex_smooth_native(
		baker, map, world, hex_size, flow_size, PackedInt32Array([0, 1]))
	_expect(bool(bad_o2i.get("fallback", false)), "smooth_flow_tex refuses mismatched offset_to_index")

	var nan_x := map.ocean_current_x_arr.duplicate()
	nan_x[0] = NAN
	var bad_nan: Dictionary = ext.run_ocean_field_rasterize({
		"mode": "smooth_flow_tex",
		"n_cells": map.cell_count(),
		"map_w": map_w, "map_h": map_h, "hex_size": hex_size,
		"world_origin_x": world.world_bounds.position.x,
		"world_origin_y": world.world_bounds.position.y,
		"world_size_x": world.world_bounds.size.x,
		"world_size_y": world.world_bounds.size.y,
		"flow_w": flow_size.x, "flow_h": flow_size.y,
		"neighbor_indices": map.neighbor_indices_packed(),
		"offset_to_index": o2i,
		"physics_read_view": {"ocean_current_x": nan_x, "ocean_current_y": map.ocean_current_y_arr},
	})
	_expect(bool(bad_nan.get("fallback", false)), "smooth_flow_tex refuses non-finite physics_read_view")

	# 2) Valid C++ smooth build vs GDScript fallback parity.
	var native_res: Dictionary = PhysicalSolveBaker.run_ocean_flow_tex_smooth_native(
		baker, map, world, hex_size, flow_size, o2i)
	_expect(not bool(native_res.get("fallback", true)),
		"C++ smooth_flow_tex succeeds (reason=%s)" % str(native_res.get("reason", "")))
	print("[ocean_current_flow_smooth_test] C++ smooth_flow_tex %dx%d elapsed=%.3f ms" % [
		flow_size.x, flow_size.y, float(native_res.get("elapsed_ms", -1.0))])
	var cpp_bytes: PackedByteArray = native_res.get("flow_bytes", PackedByteArray())
	var gd_bytes: PackedByteArray = FlowBaker.build_smooth_flow_from_hex_gdscript(
		baker, map, world, hex_size, flow_size, 2, 2, 2, o2i)
	_expect(cpp_bytes.size() == flow_size.x * flow_size.y * 2 and gd_bytes.size() == cpp_bytes.size(),
		"C++ and GDScript smooth flow buffers share exact byte size")

	var max_byte_diff := 0
	for i in range(mini(cpp_bytes.size(), gd_bytes.size())):
		max_byte_diff = maxi(max_byte_diff, absi(int(cpp_bytes[i]) - int(gd_bytes[i])))
	_expect(max_byte_diff <= 1,
		"C++ and GDScript smooth flowmaps match within 1 LSB (max_diff=%d)" % max_byte_diff)

	# 3) Authoritative simulation state untouched.
	_expect(map.ocean_current_x_arr == orig_x and map.ocean_current_y_arr == orig_y,
		"smooth flowmap build does not mutate authoritative ocean current columns")

	# 4) Continuity across shear edges, wrap seam, and coastal extrapolation.
	var max_step := 0.0
	for y in range(flow_size.y):
		for x in range(flow_size.x - 1):
			var a := _decode_flow(cpp_bytes, y * flow_size.x + x)
			var b := _decode_flow(cpp_bytes, y * flow_size.x + x + 1)
			max_step = maxf(max_step, a.distance_to(b))
	_expect(max_step < 0.20,
		"adjacent horizontal flow texels transition smoothly across 90/180-deg shears (max_step=%.4f)" % max_step)

	# Seam periodicity: compare wx=0 vs wx=wrap_period_x on middle row.
	var mid_y: int = flow_size.y / 2
	var seam_a := _sample_world_bilinear(cpp_bytes, flow_size, world.world_bounds,
		Vector2(0.0, world.world_bounds.position.y + (float(mid_y) + 0.5) * world.world_bounds.size.y / float(flow_size.y)))
	var seam_b := _sample_world_bilinear(cpp_bytes, flow_size, world.world_bounds,
		Vector2(world.wrap_period_x, world.world_bounds.position.y + (float(mid_y) + 0.5) * world.world_bounds.size.y / float(flow_size.y)))
	_expect(seam_a.distance_to(seam_b) <= 0.02 and seam_a.x > 0.35,
		"cylindrical wrap seam is continuous and preserves eastward flow (a=%s b=%s)" % [seam_a, seam_b])

	# Coastal extrapolation: ocean cell (col=10, row=3) borders land col=11; its flow should stay strong westward.
	var coast_cube := HexUtils.offset_to_cube(10, 3)
	var coast_wp := HexUtils.cube_to_world(coast_cube.x, coast_cube.y, hex_size)
	var coast_flow := _sample_world_bilinear(cpp_bytes, flow_size, world.world_bounds, coast_wp)
	_expect(coast_flow.x < -0.30,
		"coastal water cell retains strong current without land pull-to-zero (coast_flow=%s)" % coast_flow)

	# 5) Texture publish updates world.ocean_current_flow_tex in-place at low res.
	FlowBaker.update_ocean_current_flow_texture(baker, world)
	_expect(world.ocean_current_flow_tex != null
		and world.ocean_current_flow_tex.get_size() == Vector2(flow_size),
		"update_ocean_current_flow_texture publishes %s ImageTexture" % str(flow_size))
	var first_tex := world.ocean_current_flow_tex
	FlowBaker.update_ocean_current_flow_texture(baker, world)
	_expect(world.ocean_current_flow_tex == first_tex,
		"subsequent updates reuse the same ImageTexture in-place")

	# 6) Calm map encodes exact zero (byte 128).
	var calm_map := MapData.new(4, 4)
	for r in range(4):
		for c in range(4):
			var cb := HexUtils.offset_to_cube(c, r)
			var cell := HexCell.new()
			cell.q = cb.x
			cell.r = cb.y
			cell.s = cb.z
			cell.terrain = TerrainType.TERRAIN.OCEAN
			cell.ocean_current = Vector2.ZERO
			calm_map.set_cell(cell)
	calm_map.rebuild_soa_from_cells()
	var calm_world := WorldData.new()
	calm_world.world_bounds = MapBaker.compute_world_bounds(4, 4, hex_size)
	calm_world.wrap_period_x = HexUtils.wrap_period_x(4, hex_size)
	calm_world.derived_size = Vector2i(128, 128)
	var calm_bytes := FlowBaker.build_smooth_flow_from_hex_gdscript(
		null, calm_map, calm_world, hex_size, Vector2i(32, 32))
	var all_128 := true
	for b in calm_bytes:
		if b != 128:
			all_128 = false
			break
	_expect(all_128 and not calm_bytes.is_empty(), "calm ocean encodes exact byte 128 (zero drift bias)")

	# 7) Buffer fallback path (when map is absent): produces smooth low-res RG8 without crashing.
	var fallback_world := WorldData.new()
	fallback_world.derived_size = Vector2i(32, 24)
	fallback_world.ocean_current_buffer = PackedByteArray()
	fallback_world.ocean_current_buffer.resize(32 * 24 * 2)
	for py in range(24):
		for px in range(32):
			var idx := (py * 32 + px) * 2
			fallback_world.ocean_current_buffer[idx] = 200 if px < 16 else 56
			fallback_world.ocean_current_buffer[idx + 1] = 128
	var buf_bytes := FlowBaker.build_smooth_flow_from_buffer_gdscript(
		fallback_world.ocean_current_buffer, Vector2i(32, 24), Vector2i(16, 12), Rect2(), 0.0, 2)
	_expect(buf_bytes.size() == 16 * 12 * 2, "buffer fallback produces expected low-res RG8 byte size")
	var mid_left := _decode_flow(buf_bytes, 6 * 16 + 7)
	var mid_right := _decode_flow(buf_bytes, 6 * 16 + 8)
	_expect(mid_left.distance_to(mid_right) < 0.45,
		"buffer fallback blurs opposing step smoothly across seam (step=%.4f)" % mid_left.distance_to(mid_right))


func _check_shader_continuity_gpu() -> void:
	# Render a horizontal sweep of ocean current from (-0.08, 0) through (0, 0) to (+0.08, 0),
	# crossing both the old WATER_FLOW_ZERO=0.006 cliff and zero-velocity reversal.
	# output_mode:
	#   0 = refract_n with spatial sweep (wp = UV * 256)
	#   1 = full n.xy with spatial sweep (wp = UV * 256)
	#   2 = refract_n with constant flow=0 baseline (wp = UV * 256)
	#   3 = refract_n with FIXED wp.x=128 (pure flow-sensitivity check; any jump is pure flow discontinuity)
	var shader := Shader.new()
	var source := FileAccess.get_file_as_string("res://shaders/world_map.gdshader")
	shader.code = source.get_slice("void fragment()", 0) + """
uniform float test_time;
uniform int output_mode;
void fragment() {
	float fx = (output_mode == 2) ? 0.0 : mix(-0.08, 0.08, UV.x);
	vec2 wp = (output_mode == 3) ? vec2(128.0, UV.y * 64.0) : (UV * 256.0);
	float h = 0.0;
	vec2 refract_n = vec2(0.0);
	vec3 n = water_flow_surface_ex(wp, test_time, vec2(fx, 0.0), 1.0, 0.78, 0.5, 1.0, h, refract_n);
	vec2 out_xy = (output_mode == 1) ? n.xy : refract_n;
	COLOR = vec4(out_xy * 0.45 + 0.5, h * 0.45 + 0.5, 1.0);
}"""
	var view := Table.new()
	view.configure(root, Vector2i(256, 64), shader)
	view.material.set_shader_parameter("water_flow_drift_base", 70.5)
	view.material.set_shader_parameter("water_flow_drift_current", 271.0)
	view.material.set_shader_parameter("water_flow_advection", 2.28)
	view.material.set_shader_parameter("water_ripple_scale", 0.491)
	view.material.set_shader_parameter("test_time", 3.2)

	view.material.set_shader_parameter("output_mode", 0)
	view.refresh()
	await RenderingServer.frame_post_draw
	var refract_img := view.get_texture().get_image()

	view.material.set_shader_parameter("output_mode", 1)
	view.refresh()
	await RenderingServer.frame_post_draw
	var full_img := view.get_texture().get_image()

	view.material.set_shader_parameter("output_mode", 2)
	view.refresh()
	await RenderingServer.frame_post_draw
	var base_img := view.get_texture().get_image()

	view.material.set_shader_parameter("output_mode", 3)
	view.refresh()
	await RenderingServer.frame_post_draw
	var pure_flow_img := view.get_texture().get_image()

	var max_refract_dx := 0.0
	var max_full_dx := 0.0
	var max_base_dx := 0.0
	var seam_refract_dx := 0.0
	var seam_base_dx := 0.0
	var max_pure_flow_dx := 0.0
	var seam_pure_flow_dx := 0.0
	for y in range(4, 60, 2):
		for x in range(2, 253):
			var ra := refract_img.get_pixel(x, y)
			var rb := refract_img.get_pixel(x + 1, y)
			var rdx := Vector2(ra.r - rb.r, ra.g - rb.g).length()
			max_refract_dx = maxf(max_refract_dx, rdx)

			var ba := base_img.get_pixel(x, y)
			var bb := base_img.get_pixel(x + 1, y)
			var bdx := Vector2(ba.r - bb.r, ba.g - bb.g).length()
			max_base_dx = maxf(max_base_dx, bdx)

			var pa := pure_flow_img.get_pixel(x, y)
			var pb := pure_flow_img.get_pixel(x + 1, y)
			var pdx := Vector2(pa.r - pb.r, pa.g - pb.g).length()
			max_pure_flow_dx = maxf(max_pure_flow_dx, pdx)

			# x in 108..148 spans flow.x in [-0.012, +0.012], including old 0.006 cliff & 0 crossing.
			if x >= 108 and x <= 148:
				seam_refract_dx = maxf(seam_refract_dx, rdx)
				seam_base_dx = maxf(seam_base_dx, bdx)
				seam_pure_flow_dx = maxf(seam_pure_flow_dx, pdx)

			var fa := full_img.get_pixel(x, y)
			var fb := full_img.get_pixel(x + 1, y)
			max_full_dx = maxf(max_full_dx, Vector2(fa.r - fb.r, fa.g - fb.g).length())

	print("[ocean_current_flow_smooth_test] GPU dx: seam_refract=%.4f seam_base=%.4f pure_flow_seam=%.4f pure_flow_max=%.4f full_max=%.4f" % [
		seam_refract_dx, seam_base_dx, seam_pure_flow_dx, max_pure_flow_dx, max_full_dx])
	_expect(seam_pure_flow_dx < 0.012 and max_pure_flow_dx < 0.015,
		"pure flow sweep across old 0.006 cliff & zero-crossing has no hard jump (seam=%.4f max=%.4f)"
			% [seam_pure_flow_dx, max_pure_flow_dx])
	_expect(seam_refract_dx <= seam_base_dx + 0.025,
		"spatial refraction slope near zero-crossing stays near constant-flow baseline (seam=%.4f base=%.4f)"
			% [seam_refract_dx, seam_base_dx])
	_expect(max_refract_dx <= max_full_dx + 0.001,
		"decoupled refraction slope is at least as smooth as full surface normal (refract=%.4f full=%.4f)"
			% [max_refract_dx, max_full_dx])
	view.free()


func _decode_flow(bytes: PackedByteArray, idx: int) -> Vector2:
	return Vector2(
		clampf((float(bytes[idx * 2]) - 128.0) / 127.0, -1.0, 1.0),
		clampf((float(bytes[idx * 2 + 1]) - 128.0) / 127.0, -1.0, 1.0)
	)


func _sample_world_bilinear(bytes: PackedByteArray, size: Vector2i, bounds: Rect2, wp: Vector2) -> Vector2:
	var u: float = (wp.x - bounds.position.x) / bounds.size.x
	var v: float = (wp.y - bounds.position.y) / bounds.size.y
	var fx: float = clampf(u * float(size.x) - 0.5, 0.0, float(size.x - 1))
	var fy: float = clampf(v * float(size.y) - 0.5, 0.0, float(size.y - 1))
	var x0: int = int(floor(fx))
	var y0: int = int(floor(fy))
	var x1: int = mini(x0 + 1, size.x - 1)
	var y1: int = mini(y0 + 1, size.y - 1)
	var tx: float = fx - float(x0)
	var ty: float = fy - float(y0)
	var a := _decode_flow(bytes, y0 * size.x + x0)
	var b := _decode_flow(bytes, y0 * size.x + x1)
	var c := _decode_flow(bytes, y1 * size.x + x0)
	var d := _decode_flow(bytes, y1 * size.x + x1)
	return a.lerp(b, tx).lerp(c.lerp(d, tx), ty)


func _expect(ok: bool, description: String) -> bool:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[FAIL] " + description)
	return ok
